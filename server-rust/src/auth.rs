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
use jsonwebtoken::{decode, decode_header, Algorithm, DecodingKey, Validation};
use serde::Deserialize;
use tokio::sync::RwLock;

use crate::error::ApiError;
use crate::AppState;

const GOOGLE_CERTS_URL: &str = "https://www.googleapis.com/oauth2/v3/certs";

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

/// Verifies a Google ID token and injects a [`User`] into request extensions.
///
/// Behaviour matches `server/src/middleware/auth.js`:
///  * `BYPASS_AUTH=true` or `NODE_ENV=development` → mock admin user;
///  * `mock-token` / `demo-*` accepted while bypassing;
///  * otherwise the RS256 token is verified against Google's JWKS.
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
    };

    if user.is_admin {
        tracing::info!("[AUTH] email={} isAdmin=true", user.email);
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
