use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::{
    body::Body,
    extract::State,
    http::{header, Request, StatusCode},
    middleware::Next,
    response::{IntoResponse, Response},
};
use chrono::{Duration as ChronoDuration, TimeZone, Utc};
use jsonwebtoken::{
    decode, decode_header, encode, Algorithm, DecodingKey, EncodingKey, Header, Validation,
};
use serde::{Deserialize, Serialize};
use tokio::sync::RwLock;

use crate::config::Config;
use crate::error::ApiError;
use crate::AppState;

const GOOGLE_CERTS_URL: &str = "https://www.googleapis.com/oauth2/v3/certs";
const APPLE_JWKS_URL: &str = "https://appleid.apple.com/auth/keys";

/// The only issuer accepted in an Apple identity token.
pub const APPLE_ISSUER: &str = "https://appleid.apple.com";
/// Session tokens are minted and consumed by this server only.
pub const SESSION_ISSUER: &str = "slowglot";
pub const SESSION_AUDIENCE: &str = "slowglot-client";
/// Apple hands the app no refresh token, so a session has to be long enough to
/// outlive a normal installation. 30 days: the app can always trade a fresh
/// Apple token for a new session before that.
pub const SESSION_LIFETIME_DAYS: i64 = 30;

#[derive(Debug, Clone)]
#[allow(dead_code)] // full Google profile is kept for parity with the JS user object
pub struct User {
    pub sub: String,
    pub email: String,
    pub name: String,
    pub avatar: String,
    pub is_admin: bool,
    pub device_id: String,
}

#[derive(Debug, Deserialize)]
#[allow(dead_code)] // `aud` and `exp` must round-trip so jsonwebtoken can validate them
struct Claims {
    sub: String,
    email: Option<String>,
    name: Option<String>,
    picture: Option<String>,
    aud: Option<String>,
    #[serde(default)]
    exp: Option<i64>,
}

#[derive(Debug, Deserialize)]
struct Jwks {
    keys: Vec<Jwk>,
}

#[derive(Debug, Deserialize, Clone)]
struct Jwk {
    kid: Option<String>,
    n: String,
    e: String,
}

/// One EC P-256 key from `https://appleid.apple.com/auth/keys`.
///
/// The other published fields (`kty`, `crv`, `alg`, `use`) are not read: Apple
/// only publishes ES256 signing keys, and the caller pins the algorithm.
#[derive(Debug, Deserialize, Clone)]
struct AppleJwk {
    kid: Option<String>,
    x: String,
    y: String,
}

#[derive(Debug, Deserialize)]
struct AppleJwks {
    keys: Vec<AppleJwk>,
}

/// Apple's signing keys, cached for an hour.
///
/// Same shape as [`CertCache`] except that the key format is EC, and that a
/// missing key id forces one refresh even inside the cache window: Apple
/// rotates keys without notice, and a token signed by the new key would
/// otherwise be rejected for up to an hour.
pub struct AppleKeys {
    keys: RwLock<HashMap<String, AppleJwk>>,
    fetched_at: RwLock<Option<Instant>>,
    http: reqwest::Client,
    /// Test seam. When present the cache is never consulted and no network
    /// request is made, which is what lets the contract tests sign their own
    /// tokens. Production never sets it.
    injected: Option<AppleJwk>,
}

impl AppleKeys {
    pub fn new(http: reqwest::Client) -> Self {
        Self {
            keys: RwLock::new(HashMap::new()),
            fetched_at: RwLock::new(None),
            http,
            injected: None,
        }
    }

    /// A cache that trusts exactly one fixed key. Used by tests, where a live
    /// call to Apple would make the suite depend on the network.
    pub fn with_key(http: reqwest::Client, kid: &str, x: &str, y: &str) -> Self {
        Self {
            keys: RwLock::new(HashMap::new()),
            fetched_at: RwLock::new(None),
            http,
            injected: Some(AppleJwk {
                kid: Some(kid.to_string()),
                x: x.to_string(),
                y: y.to_string(),
            }),
        }
    }

    async fn key_for(&self, kid: Option<&str>) -> Option<AppleJwk> {
        if let Some(key) = &self.injected {
            return Some(key.clone());
        }

        let fresh = {
            let fetched_at = self.fetched_at.read().await;
            fetched_at
                .map(|t| t.elapsed() < Duration::from_secs(3600))
                .unwrap_or(false)
        };

        if !fresh {
            if let Err(err) = self.refresh().await {
                tracing::warn!("auth: could not refresh Apple JWKS: {err}");
            }
        }

        if let Some(key) = self.lookup(kid).await {
            return Some(key);
        }

        // Still inside the hour, but the key id is unknown: Apple rotated.
        if fresh {
            if let Err(err) = self.refresh().await {
                tracing::warn!("auth: could not refresh Apple JWKS after a key miss: {err}");
            }
            return self.lookup(kid).await;
        }

        None
    }

    async fn lookup(&self, kid: Option<&str>) -> Option<AppleJwk> {
        let keys = self.keys.read().await;
        match kid {
            Some(kid) => keys.get(kid).cloned(),
            // No kid in the header: only usable when there is exactly one key.
            None if keys.len() == 1 => keys.values().next().cloned(),
            None => None,
        }
    }

    async fn refresh(&self) -> Result<(), reqwest::Error> {
        let response = self.http.get(APPLE_JWKS_URL).send().await?;
        let jwks: AppleJwks = response.json().await?;
        let mut keys = self.keys.write().await;
        keys.clear();
        for key in jwks.keys {
            if let Some(kid) = key.kid.clone() {
                keys.insert(kid, key);
            }
        }
        *self.fetched_at.write().await = Some(Instant::now());
        Ok(())
    }
}

/// Google publishes rotating JWKS. Cache them for an hour so normal traffic
/// costs zero extra round trips, and refresh on a cache miss.
pub struct CertCache {
    keys: RwLock<HashMap<String, Jwk>>,
    fetched_at: RwLock<Option<Instant>>,
    http: reqwest::Client,
}

impl CertCache {
    pub fn new(http: reqwest::Client) -> Self {
        Self {
            keys: RwLock::new(HashMap::new()),
            fetched_at: RwLock::new(None),
            http,
        }
    }

    async fn key_for(&self, kid: Option<&str>) -> Option<Jwk> {
        let fresh = {
            let fetched_at = self.fetched_at.read().await;
            fetched_at
                .map(|t| t.elapsed() < Duration::from_secs(3600))
                .unwrap_or(false)
        };

        if !fresh {
            if let Err(err) = self.refresh().await {
                tracing::warn!("auth: could not refresh Google JWKS: {err}");
            }
        }

        let keys = self.keys.read().await;
        match kid {
            Some(kid) => keys.get(kid).cloned(),
            // No kid in the header: only usable when there is exactly one key.
            None if keys.len() == 1 => keys.values().next().cloned(),
            None => None,
        }
    }

    async fn refresh(&self) -> Result<(), reqwest::Error> {
        let response = self.http.get(GOOGLE_CERTS_URL).send().await?;
        let jwks: Jwks = response.json().await?;
        let mut keys = self.keys.write().await;
        keys.clear();
        for key in jwks.keys {
            if let Some(kid) = key.kid.clone() {
                keys.insert(kid, key);
            }
        }
        *self.fetched_at.write().await = Some(Instant::now());
        Ok(())
    }
}

fn bypass_user(state: &AppState) -> User {
    User {
        sub: "mock-google-sub-12345".to_string(),
        email: state.config.bypass_email(),
        name: "Demo Admin User".to_string(),
        avatar: "https://lh3.googleusercontent.com/a/default-user".to_string(),
        is_admin: true,
        device_id: "dev-device-local-uuid".to_string(),
    }
}

fn device_id_from<B>(request: &Request<B>) -> String {
    request
        .headers()
        .get("x-device-id")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("dev-device-local-uuid")
        .to_string()
}

/// Verifies the bearer token and injects a [`User`] into request extensions.
///
/// Behaviour matches `server/src/middleware/auth.js`, plus server sessions:
///  * `BYPASS_AUTH=true` or `NODE_ENV=development` → mock admin user;
///  * `mock-token` / `demo-*` accepted while bypassing;
///  * an HS256 token is a server session and is verified with `SESSION_SECRET`;
///  * otherwise the RS256 token is verified against Google's JWKS.
///
/// An Apple identity token (ES256) is not accepted here at all: it only works
/// at `POST /api/auth/apple`, which trades it for a session.
pub async fn require_auth(
    State(state): State<Arc<AppState>>,
    mut request: Request<Body>,
    next: Next,
) -> Response {
    let device_id = device_id_from(&request);
    let auth_header = request
        .headers()
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .map(|v| v.to_string());

    let user = match auth_header.as_deref() {
        None => {
            if state.config.bypass_auth {
                User {
                    device_id,
                    ..bypass_user(&state)
                }
            } else {
                return ApiError::unauthorized("Missing or invalid Authorization header")
                    .into_response();
            }
        }
        Some(value) => {
            let Some(token) = value.strip_prefix("Bearer ") else {
                return ApiError::unauthorized("Missing or invalid Authorization header")
                    .into_response();
            };

            let is_mock = token == "mock-token" || token.starts_with("demo-");
            if state.config.bypass_auth && is_mock {
                User {
                    device_id,
                    ..bypass_user(&state)
                }
            } else {
                // A session token is HS256 and a Google ID token is RS256, so
                // the algorithm decides which verifier runs. A bad HS256 token
                // never becomes a user; it is reported as a bad session rather
                // than being retried as a Google token, which is what
                // `Google ID Token: unexpected algorithm` used to produce.
                match check_session_token(&state.config, token) {
                    SessionCheck::Valid(claims) => user_from_session(&state, claims, &device_id),
                    SessionCheck::Invalid(err) => {
                        if state.config.bypass_auth {
                            tracing::warn!(
                                "auth: session rejected ({err}), continuing because bypass is on"
                            );
                            User {
                                device_id,
                                ..bypass_user(&state)
                            }
                        } else {
                            return ApiError::unauthorized(format!(
                                "Invalid or expired session token: {err}"
                            ))
                            .into_response();
                        }
                    }
                    SessionCheck::NotASession => {
                        match verify_google_token(&state, token, &device_id).await {
                            Ok(user) => user,
                            Err(err) => {
                                if state.config.bypass_auth {
                                    tracing::warn!(
                                        "auth: token rejected ({err}), continuing because bypass is on"
                                    );
                                    User {
                                        device_id,
                                        ..bypass_user(&state)
                                    }
                                } else {
                                    return ApiError::unauthorized(format!(
                                        "Invalid Google ID Token: {err}"
                                    ))
                                    .into_response();
                                }
                            }
                        }
                    }
                }
            }
        }
    };

    if user.is_admin {
        tracing::info!("[AUTH] email={} isAdmin=true", user.email);
    }
    // The picture lives in the Google ID token only, so this request is the
    // only chance to keep it: by the time the admin list renders, no token is
    // at hand. The store returns immediately when nothing changed.
    if !user.email.is_empty() && !user.avatar.is_empty() {
        state
            .store
            .touch_profile(&user.email, &user.name, &user.avatar)
            .await;
    }
    request.extensions_mut().insert(user);
    next.run(request).await
}

async fn verify_google_token(
    state: &AppState,
    token: &str,
    device_id: &str,
) -> Result<User, String> {
    let header = decode_header(token).map_err(|e| e.to_string())?;
    if header.alg != Algorithm::RS256 {
        return Err(format!("unexpected algorithm {:?}", header.alg));
    }

    let jwk = state
        .certs
        .key_for(header.kid.as_deref())
        .await
        .ok_or_else(|| "no matching Google signing key".to_string())?;

    let key = DecodingKey::from_rsa_components(&jwk.n, &jwk.e).map_err(|e| e.to_string())?;
    let mut validation = Validation::new(Algorithm::RS256);
    validation.validate_exp = true;
    // Google issues ID tokens with either spelling of the issuer. Pinning it
    // stops a token minted for another OIDC provider from being accepted just
    // because it happens to be signed by a key with a matching key id.
    validation.set_issuer(&["https://accounts.google.com", "accounts.google.com"]);
    if let Some(client_id) = &state.config.google_client_id {
        validation.set_audience(&[client_id]);
    } else {
        // No client id configured: still verify signature and expiry.
        validation.validate_aud = false;
    }

    let data = decode::<Claims>(token, &key, &validation).map_err(|e| e.to_string())?;
    let claims = data.claims;
    let email = claims.email.clone().unwrap_or_default();
    let is_admin = state.config.is_admin(&email);

    Ok(User {
        sub: claims.sub,
        email: email.clone(),
        name: claims.name.unwrap_or(email),
        avatar: claims.picture.unwrap_or_default(),
        is_admin,
        device_id: device_id.to_string(),
    })
}

// ── Sign in with Apple ──────────────────────────────────────────────────────

/// The claims this server reads from an Apple identity token.
///
/// `email` is absent on repeat sign-ins (Apple only returns the address once,
/// and only if the user agreed to share it), which is why the `sub` mapping in
/// the store exists. `is_private_email` arrives as a boolean in newer tokens
/// and as the string `"true"` in older ones.
#[derive(Debug, Deserialize)]
pub struct AppleClaims {
    pub sub: String,
    #[serde(default)]
    pub email: Option<String>,
    #[serde(default)]
    pub is_private_email: Option<serde_json::Value>,
    #[serde(default)]
    pub aud: Option<String>,
    #[serde(default)]
    pub exp: Option<i64>,
}

impl AppleClaims {
    /// True when Apple generated a private-relay address for this user. The
    /// address is still a real, stable identity; this flag is informational.
    pub fn is_private_email(&self) -> bool {
        match &self.is_private_email {
            Some(serde_json::Value::Bool(flag)) => *flag,
            Some(serde_json::Value::String(text)) => text.eq_ignore_ascii_case("true"),
            _ => false,
        }
    }

    /// The address to use as the account identity, normalised, or `None` when
    /// Apple withheld it.
    pub fn account_email(&self) -> Option<String> {
        self.email
            .as_deref()
            .map(str::trim)
            .filter(|email| !email.is_empty())
            .map(|email| email.to_lowercase())
    }
}

/// Verifies an Apple identity token: ES256 signature against Apple's JWKS,
/// issuer, audience (`APPLE_CLIENT_ID`) and expiry.
///
/// This is only ever called by the exchange endpoint. An Apple identity token
/// is deliberately **not** accepted as an API bearer token: [`require_auth`]
/// only knows HS256 sessions and Google's RS256 tokens.
pub async fn verify_apple_identity_token(
    state: &AppState,
    token: &str,
) -> Result<AppleClaims, String> {
    let header = decode_header(token).map_err(|_| "the token is not a valid JWT".to_string())?;
    if header.alg != Algorithm::ES256 {
        return Err(format!(
            "unexpected algorithm {:?}, expected ES256",
            header.alg
        ));
    }

    let jwk = state
        .apple_keys
        .key_for(header.kid.as_deref())
        .await
        .ok_or_else(|| "no matching Apple signing key".to_string())?;

    let key = DecodingKey::from_ec_components(&jwk.x, &jwk.y)
        .map_err(|_| "the Apple signing key is malformed".to_string())?;

    let mut validation = Validation::new(Algorithm::ES256);
    validation.validate_exp = true;
    validation.set_issuer(&[APPLE_ISSUER]);
    validation.set_audience(&[state.config.apple_client_id.as_str()]);

    let data =
        decode::<AppleClaims>(token, &key, &validation).map_err(|error| apple_error(&error))?;

    if data.claims.sub.trim().is_empty() {
        return Err("the Apple identity token has no subject".to_string());
    }

    Ok(data.claims)
}

fn apple_error(error: &jsonwebtoken::errors::Error) -> String {
    use jsonwebtoken::errors::ErrorKind;
    let message = match error.kind() {
        ErrorKind::ExpiredSignature => "the Apple identity token has expired",
        ErrorKind::InvalidAudience => {
            "the Apple identity token was issued for a different app (check APPLE_CLIENT_ID)"
        }
        ErrorKind::InvalidIssuer => "the Apple identity token was not issued by Apple",
        ErrorKind::InvalidSignature => "the Apple identity token signature is invalid",
        ErrorKind::InvalidAlgorithm => "the Apple identity token uses an unsupported algorithm",
        ErrorKind::MissingRequiredClaim(_) => {
            "the Apple identity token is missing a required claim"
        }
        _ => "the Apple identity token is invalid or expired",
    };
    message.to_string()
}

// ── Server sessions ─────────────────────────────────────────────────────────

/// What a session token carries.
///
/// `sub` is the stable server identity: the account email, or `apple:<sub>`
/// when Apple withheld the address. `is_admin` is deliberately **not** in the
/// token; it is derived from `ADMIN_EMAILS` on every request, so removing an
/// admin takes effect immediately instead of after 30 days.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SessionClaims {
    pub sub: String,
    #[serde(default)]
    pub email: String,
    #[serde(default)]
    pub name: String,
    pub iss: String,
    pub aud: String,
    pub exp: i64,
    pub iat: i64,
}

pub struct IssuedSession {
    pub token: String,
    pub claims: SessionClaims,
}

/// Mints a 30-day HS256 session for a verified Apple user.
pub fn issue_session(config: &Config, identity: &str, name: &str) -> Result<IssuedSession, String> {
    let now = Utc::now();
    let expires = now + ChronoDuration::days(SESSION_LIFETIME_DAYS);
    let claims = SessionClaims {
        sub: identity.to_string(),
        email: identity.to_string(),
        name: name.to_string(),
        iss: SESSION_ISSUER.to_string(),
        aud: SESSION_AUDIENCE.to_string(),
        exp: expires.timestamp(),
        iat: now.timestamp(),
    };
    let token = encode(
        &Header::new(Algorithm::HS256),
        &claims,
        &EncodingKey::from_secret(config.session_key()),
    )
    .map_err(|_| "could not sign the session token".to_string())?;
    Ok(IssuedSession { token, claims })
}

/// RFC 3339 with milliseconds, matching every other timestamp the API emits.
pub fn session_expires_at(claims: &SessionClaims) -> String {
    Utc.timestamp_opt(claims.exp, 0)
        .single()
        .unwrap_or_else(Utc::now)
        .to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
}

/// Result of looking at a bearer token that might be a session.
pub enum SessionCheck {
    /// The header is not HS256, so this is not a session token.
    NotASession,
    Valid(SessionClaims),
    Invalid(String),
}

/// Verifies an HS256 session token, or reports that the token is not one.
///
/// The algorithm check comes first and is what keeps a Google token from being
/// read as a session: Google signs RS256, and HS256 verification of an RS256
/// token cannot succeed. A token whose header claims HS256 but fails the
/// signature, audience, issuer or expiry is [`SessionCheck::Invalid`] — never a
/// user.
pub fn check_session_token(config: &Config, token: &str) -> SessionCheck {
    let header = match decode_header(token) {
        Ok(header) => header,
        // Not even a JWT: let the Google path produce its usual error.
        Err(_) => return SessionCheck::NotASession,
    };
    if header.alg != Algorithm::HS256 {
        return SessionCheck::NotASession;
    }

    let mut validation = Validation::new(Algorithm::HS256);
    validation.validate_exp = true;
    validation.set_issuer(&[SESSION_ISSUER]);
    validation.set_audience(&[SESSION_AUDIENCE]);

    match decode::<SessionClaims>(
        token,
        &DecodingKey::from_secret(config.session_key()),
        &validation,
    ) {
        Ok(data) => SessionCheck::Valid(data.claims),
        Err(error) => SessionCheck::Invalid(session_error(&error)),
    }
}

fn session_error(error: &jsonwebtoken::errors::Error) -> String {
    use jsonwebtoken::errors::ErrorKind;
    let message = match error.kind() {
        ErrorKind::ExpiredSignature => "the session has expired, sign in again",
        ErrorKind::InvalidSignature => "the session signature is invalid",
        ErrorKind::InvalidAudience | ErrorKind::InvalidIssuer => {
            "the session was not issued by this server"
        }
        _ => "the session token is invalid",
    };
    message.to_string()
}

fn user_from_session(state: &AppState, claims: SessionClaims, device_id: &str) -> User {
    // Admin rights follow `ADMIN_EMAILS`, never the token, so a removed admin
    // loses access on the next request rather than 30 days later.
    let is_admin = state.config.is_admin(&claims.email);
    User {
        sub: claims.sub,
        email: claims.email,
        name: claims.name,
        avatar: String::new(),
        is_admin,
        device_id: device_id.to_string(),
    }
}

/// Convenience guard for admin-only routes.
pub fn require_admin(user: Option<&User>) -> Result<(), ApiError> {
    match user {
        Some(user) if user.is_admin => Ok(()),
        Some(user) => {
            tracing::warn!("[ADMIN] blocked non-admin: {}", user.email);
            Err(ApiError::new(
                StatusCode::FORBIDDEN,
                serde_json::json!({ "error": "Access denied: Admin rights required" }),
            ))
        }
        None => Err(ApiError::new(
            StatusCode::FORBIDDEN,
            serde_json::json!({ "error": "Access denied: Admin rights required" }),
        )),
    }
}

#[cfg(test)]
mod tests {
    //! Apple token verification is tested against a P-256 key that lives in
    //! `tests/fixtures/`, so the suite never talks to Apple. The same key is
    //! used by the contract tests for `POST /api/auth/apple`.

    use super::*;
    use crate::config::{DEFAULT_APPLE_CLIENT_ID, DEFAULT_MEDIA_MODEL, DEFAULT_MODEL};

    const PRIVATE_PEM: &str = include_str!("../tests/fixtures/apple_ec_private.pem");
    const PUBLIC_JSON: &str = include_str!("../tests/fixtures/apple_ec_public.json");

    struct Fixture {
        kid: String,
        x: String,
        y: String,
    }

    fn fixture() -> Fixture {
        let value: serde_json::Value = serde_json::from_str(PUBLIC_JSON).expect("fixture json");
        Fixture {
            kid: value["kid"].as_str().unwrap().to_string(),
            x: value["x"].as_str().unwrap().to_string(),
            y: value["y"].as_str().unwrap().to_string(),
        }
    }

    fn test_config() -> Config {
        Config {
            port: 0,
            is_dev: false,
            bypass_auth: false,
            admin_emails: Vec::new(),
            allowed_origins: Vec::new(),
            google_client_id: None,
            apple_client_id: DEFAULT_APPLE_CLIENT_ID.to_string(),
            session_secret: "unit-test-session-secret".to_string(),
            session_secret_is_ephemeral: false,
            api_key: None,
            api_url: "http://127.0.0.1:9/chat/completions".to_string(),
            model: DEFAULT_MODEL.to_string(),
            media_model: DEFAULT_MEDIA_MODEL.to_string(),
            reasoning_effort: "none",
            mongo_uri: None,
            input_usd_per_mtok: 0.0,
            output_usd_per_mtok: 0.0,
        }
    }

    async fn state() -> Arc<AppState> {
        let fixture = fixture();
        crate::build_from_config_with_apple_key(test_config(), &fixture.kid, &fixture.x, &fixture.y)
            .await
    }

    fn sign(claims: serde_json::Value) -> String {
        let mut header = Header::new(Algorithm::ES256);
        header.kid = Some(fixture().kid);
        let key = EncodingKey::from_ec_pem(PRIVATE_PEM.as_bytes()).expect("EC private key");
        encode(&header, &claims, &key).expect("sign")
    }

    fn claims(audience: &str, issuer: &str, expires_in: i64) -> serde_json::Value {
        let now = Utc::now().timestamp();
        serde_json::json!({
            "iss": issuer,
            "aud": audience,
            "sub": "001234.abcdef.0001",
            "email": "relay@privaterelay.appleid.com",
            "is_private_email": "true",
            "iat": now,
            "exp": now + expires_in,
        })
    }

    #[tokio::test]
    async fn valid_apple_token_is_accepted() {
        let state = state().await;
        let token = sign(claims(DEFAULT_APPLE_CLIENT_ID, APPLE_ISSUER, 3600));
        let parsed = verify_apple_identity_token(&state, &token).await.unwrap();

        assert_eq!(parsed.sub, "001234.abcdef.0001");
        assert_eq!(
            parsed.account_email().as_deref(),
            Some("relay@privaterelay.appleid.com")
        );
        assert!(parsed.is_private_email());
    }

    #[tokio::test]
    async fn apple_token_for_another_app_is_rejected() {
        let state = state().await;
        let token = sign(claims("com.example.other", APPLE_ISSUER, 3600));
        let error = verify_apple_identity_token(&state, &token)
            .await
            .unwrap_err();
        assert!(error.contains("different app"), "got: {error}");
    }

    #[tokio::test]
    async fn apple_token_from_another_issuer_is_rejected() {
        let state = state().await;
        let token = sign(claims(
            DEFAULT_APPLE_CLIENT_ID,
            "https://accounts.google.com",
            3600,
        ));
        let error = verify_apple_identity_token(&state, &token)
            .await
            .unwrap_err();
        assert!(error.contains("not issued by Apple"), "got: {error}");
    }

    #[tokio::test]
    async fn expired_apple_token_is_rejected() {
        let state = state().await;
        let token = sign(claims(DEFAULT_APPLE_CLIENT_ID, APPLE_ISSUER, -3600));
        let error = verify_apple_identity_token(&state, &token)
            .await
            .unwrap_err();
        assert!(error.contains("has expired"), "got: {error}");
    }

    #[tokio::test]
    async fn tampered_apple_token_is_rejected() {
        let state = state().await;
        let token = sign(claims(DEFAULT_APPLE_CLIENT_ID, APPLE_ISSUER, 3600));

        // Flip a byte of the signature: the payload still parses, so only the
        // signature check can catch this.
        let mut parts: Vec<String> = token.split('.').map(str::to_string).collect();
        let signature = &mut parts[2];
        let first = signature.remove(0);
        let replacement = if first == 'A' { 'B' } else { 'A' };
        signature.insert(0, replacement);
        let tampered = parts.join(".");

        let error = verify_apple_identity_token(&state, &tampered)
            .await
            .unwrap_err();
        assert!(error.contains("signature"), "got: {error}");
    }

    #[tokio::test]
    async fn an_rs256_token_is_not_an_apple_token() {
        // A Google ID token must not be accepted by the Apple verifier either.
        // The header below is `{"alg":"RS256","kid":"k"}`.
        let state = state().await;
        let token = sign(claims(DEFAULT_APPLE_CLIENT_ID, APPLE_ISSUER, 3600));
        let mut parts: Vec<&str> = token.split('.').collect();
        parts[0] = "eyJhbGciOiJSUzI1NiIsImtpZCI6ImsifQ";
        let error = verify_apple_identity_token(&state, &parts.join("."))
            .await
            .unwrap_err();
        assert!(error.contains("unexpected algorithm"), "got: {error}");
    }

    // ── Sessions ────────────────────────────────────────────────────────────

    fn session_token(config: &Config, expires_in: i64, audience: &str) -> String {
        let now = Utc::now().timestamp();
        let claims = SessionClaims {
            sub: "person@example.com".to_string(),
            email: "person@example.com".to_string(),
            name: "Person".to_string(),
            iss: SESSION_ISSUER.to_string(),
            aud: audience.to_string(),
            exp: now + expires_in,
            iat: now,
        };
        encode(
            &Header::new(Algorithm::HS256),
            &claims,
            &EncodingKey::from_secret(config.session_key()),
        )
        .unwrap()
    }

    #[tokio::test]
    async fn issued_session_is_valid_for_thirty_days() {
        let config = test_config();
        let issued = issue_session(&config, "person@example.com", "Person").unwrap();

        let SessionCheck::Valid(claims) = check_session_token(&config, &issued.token) else {
            panic!("a freshly issued session must verify");
        };
        assert_eq!(claims.email, "person@example.com");
        assert_eq!(claims.iss, SESSION_ISSUER);
        assert_eq!(claims.aud, SESSION_AUDIENCE);
        assert_eq!(claims.exp - claims.iat, SESSION_LIFETIME_DAYS * 86_400);
        // 30 days from now, to the day.
        let days = (claims.exp - Utc::now().timestamp()) as f64 / 86_400.0;
        assert!((days - 30.0).abs() < 1.0, "expires in {days} days");
        assert!(session_expires_at(&claims).ends_with('Z'));
    }

    #[tokio::test]
    async fn expired_session_is_invalid() {
        let config = test_config();
        let token = session_token(&config, -3600, SESSION_AUDIENCE);
        match check_session_token(&config, &token) {
            SessionCheck::Invalid(error) => assert!(error.contains("expired"), "got: {error}"),
            _ => panic!("an expired session must not verify"),
        }
    }

    #[tokio::test]
    async fn session_signed_with_another_secret_is_invalid() {
        let config = test_config();
        let mut other = test_config();
        other.session_secret = "a-different-secret".to_string();
        let token = session_token(&other, 3600, SESSION_AUDIENCE);

        match check_session_token(&config, &token) {
            SessionCheck::Invalid(error) => assert!(error.contains("signature"), "got: {error}"),
            _ => panic!("a foreign signature must not verify"),
        }
    }

    #[tokio::test]
    async fn session_for_another_audience_is_invalid() {
        let config = test_config();
        let token = session_token(&config, 3600, "some-other-client");
        assert!(matches!(
            check_session_token(&config, &token),
            SessionCheck::Invalid(_)
        ));
    }

    #[tokio::test]
    async fn an_rs256_token_is_not_a_session() {
        // The middleware relies on this: a Google ID token must fall through to
        // the Google verifier instead of being read as a session.
        let config = test_config();
        let token = sign(claims(DEFAULT_APPLE_CLIENT_ID, APPLE_ISSUER, 3600));
        assert!(matches!(
            check_session_token(&config, &token),
            SessionCheck::NotASession
        ));
    }

    #[tokio::test]
    async fn garbage_is_not_a_session() {
        let config = test_config();
        assert!(matches!(
            check_session_token(&config, "not-a-jwt"),
            SessionCheck::NotASession
        ));
    }
}
