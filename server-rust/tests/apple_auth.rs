//! Contract tests for Sign in with Apple and server-issued sessions.
//!
//! The server trades a verified Apple identity token for its own 30-day HS256
//! session. Apple hands a native app no refresh token, so the session is what
//! the client keeps in the Keychain and sends as `Authorization: Bearer …`.
//!
//! No test touches the network: `build_from_config_with_apple_key` injects a
//! throwaway P-256 key (the one in `tests/fixtures/`) in place of Apple's live
//! JWKS, and the session secret is fixed by the test config.

use std::sync::Arc;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use chrono::{DateTime, Utc};
use contextual_translator_api::{
    build_from_config_with_apple_key, build_router, config::Config, AppState,
};
use http_body_util::BodyExt;
use jsonwebtoken::{encode, Algorithm, EncodingKey, Header};
use serde_json::{json, Value};
use tower::ServiceExt;

const PRIVATE_PEM: &str = include_str!("fixtures/apple_ec_private.pem");
const PUBLIC_JSON: &str = include_str!("fixtures/apple_ec_public.json");
const APPLE_ISSUER: &str = "https://appleid.apple.com";
const SESSION_SECRET: &str = "contract-test-session-secret";
const ADMIN_EMAIL: &str = "ceo@example.com";

fn fixture() -> (String, String, String) {
    let value: Value = serde_json::from_str(PUBLIC_JSON).unwrap();
    (
        value["kid"].as_str().unwrap().to_string(),
        value["x"].as_str().unwrap().to_string(),
        value["y"].as_str().unwrap().to_string(),
    )
}

fn test_config() -> Config {
    Config {
        port: 0,
        is_dev: false,
        // Bypass must be off here: these tests prove that the session really
        // authorizes a route rather than being waved through.
        bypass_auth: false,
        admin_emails: vec![ADMIN_EMAIL.to_string()],
        allowed_origins: vec![],
        google_client_id: None,
        apple_client_id: "top.clearn.slowglot".to_string(),
        session_secret: SESSION_SECRET.to_string(),
        session_secret_is_ephemeral: false,
        api_key: None,
        api_url: "http://127.0.0.1:9/chat/completions".to_string(),
        model: "deepseek-ai/deepseek-v4.1-flash-1017".to_string(),
        media_model: "zai-org/glm-5.3-flash".to_string(),
        reasoning_effort: "none",
        mongo_uri: None,
        input_usd_per_mtok: 0.0,
        output_usd_per_mtok: 0.0,
    }
}

async fn state() -> Arc<AppState> {
    let (kid, x, y) = fixture();
    build_from_config_with_apple_key(test_config(), &kid, &x, &y).await
}

/// A signed Apple identity token. `expires_in` is relative to now, so a
/// negative value produces an expired token.
fn apple_token(sub: &str, email: Option<&str>, expires_in: i64) -> String {
    let (kid, _, _) = fixture();
    let now = Utc::now().timestamp();
    let mut claims = json!({
        "iss": APPLE_ISSUER,
        "aud": "top.clearn.slowglot",
        "sub": sub,
        "iat": now,
        "exp": now + expires_in,
    });
    if let Some(email) = email {
        claims["email"] = json!(email);
    }
    let mut header = Header::new(Algorithm::ES256);
    header.kid = Some(kid);
    let key = EncodingKey::from_ec_pem(PRIVATE_PEM.as_bytes()).unwrap();
    encode(&header, &claims, &key).unwrap()
}

/// A session token minted outside the server, for the negative cases.
fn session_token(expires_in: i64, secret: &str) -> String {
    let now = Utc::now().timestamp();
    let claims = json!({
        "sub": "contract@example.com",
        "email": "contract@example.com",
        "name": "Contract",
        "iss": "slowglot",
        "aud": "slowglot-client",
        "iat": now,
        "exp": now + expires_in,
    });
    encode(
        &Header::new(Algorithm::HS256),
        &claims,
        &EncodingKey::from_secret(secret.as_bytes()),
    )
    .unwrap()
}

async fn read(response: axum::response::Response) -> (StatusCode, Value) {
    let status = response.status();
    let bytes = response.into_body().collect().await.unwrap().to_bytes();
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
    )
}

async fn exchange(state: &Arc<AppState>, body: Value) -> (StatusCode, Value) {
    let request = Request::builder()
        .method("POST")
        .uri("/api/auth/apple")
        .header("content-type", "application/json")
        .body(Body::from(body.to_string()))
        .unwrap();
    read(build_router(state.clone()).oneshot(request).await.unwrap()).await
}

/// GET with an optional bearer token. No token at all is a plain anonymous
/// request, which is what a client does before signing in.
async fn get(state: &Arc<AppState>, path: &str, token: Option<&str>) -> (StatusCode, Value) {
    let mut builder = Request::builder()
        .uri(path)
        .header("x-device-id", "apple-test-device");
    if let Some(token) = token {
        builder = builder.header("authorization", format!("Bearer {token}"));
    }
    read(
        build_router(state.clone())
            .oneshot(builder.body(Body::empty()).unwrap())
            .await
            .unwrap(),
    )
    .await
}

#[tokio::test]
async fn apple_sign_in_issues_a_session_that_authorizes_protected_routes() {
    let state = state().await;
    let token = apple_token(
        "001234.abcdef.0001",
        Some("relay@privaterelay.appleid.com"),
        3600,
    );

    // Before signing in, the protected route is closed.
    let (status, _) = get(&state, "/api/ban/status", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, body) = exchange(
        &state,
        json!({ "identityToken": token, "name": "Ada Lovelace" }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["email"], "relay@privaterelay.appleid.com");
    assert_eq!(body["name"], "Ada Lovelace");

    let session = body["token"].as_str().unwrap();
    // HS256, three segments, and nothing Apple-shaped in it.
    assert_eq!(session.split('.').count(), 3);

    let (status, banned) = get(&state, "/api/ban/status", Some(session)).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(banned["banned"], false);

    // 30 days, as documented.
    let expires_at: DateTime<Utc> = body["expiresAt"].as_str().unwrap().parse().unwrap();
    let days = (expires_at - Utc::now()).num_days();
    assert!((29..=30).contains(&days), "session lives {days} days");
}

#[tokio::test]
async fn a_session_for_an_admin_email_reaches_admin_routes() {
    let state = state().await;
    let token = apple_token("001234.admin", Some(ADMIN_EMAIL), 3600);
    let (status, body) = exchange(&state, json!({ "identityToken": token })).await;
    assert_eq!(status, StatusCode::OK);

    let session = body["token"].as_str().unwrap();
    // No name in the request: the address's local part is the display name.
    assert_eq!(body["name"], "ceo");

    let (status, stats) = get(&state, "/api/admin/stats", Some(session)).await;
    assert_eq!(status, StatusCode::OK);
    assert!(stats["users"].is_number());
}

#[tokio::test]
async fn a_tampered_session_is_rejected() {
    let state = state().await;
    let token = apple_token("001234.tamper", Some("tamper@example.com"), 3600);
    let (_, body) = exchange(&state, json!({ "identityToken": token })).await;
    let session = body["token"].as_str().unwrap().to_string();

    let mut parts: Vec<String> = session.split('.').map(str::to_string).collect();
    let first = parts[2].remove(0);
    parts[2].insert(0, if first == 'A' { 'B' } else { 'A' });
    let tampered = parts.join(".");

    let (status, body) = get(&state, "/api/ban/status", Some(&tampered)).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert!(
        body["error"].as_str().unwrap().contains("session"),
        "got: {body}"
    );
}

#[tokio::test]
async fn an_expired_session_is_rejected() {
    let state = state().await;
    let expired = session_token(-3_600, SESSION_SECRET);

    let (status, body) = get(&state, "/api/ban/status", Some(&expired)).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert!(
        body["error"].as_str().unwrap().contains("expired"),
        "got: {body}"
    );
}

#[tokio::test]
async fn a_session_signed_with_another_secret_is_rejected() {
    let state = state().await;
    let foreign = session_token(3_600, "not-the-server-secret");

    let (status, _) = get(&state, "/api/ban/status", Some(&foreign)).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn an_apple_identity_token_is_not_accepted_as_a_bearer_token() {
    let state = state().await;
    let apple = apple_token("001234.direct", Some("direct@example.com"), 3600);

    // The exchange endpoint is the only place an Apple token is accepted.
    let (status, body) = get(&state, "/api/ban/status", Some(&apple)).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert!(
        body["error"].as_str().unwrap().contains("Invalid"),
        "got: {body}"
    );
}

#[tokio::test]
async fn email_less_repeat_sign_in_reuses_the_stored_identity() {
    let state = state().await;
    let sub = "001234.repeat.0001";

    let (status, first) = exchange(
        &state,
        json!({
            "identityToken": apple_token(sub, Some("Repeat@Example.com"), 3600),
            "name": "Repeat User"
        }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    // Addresses are normalised, so the account key is stable.
    assert_eq!(first["email"], "repeat@example.com");

    // Apple sends no address after the first authorisation.
    let (status, second) = exchange(
        &state,
        json!({ "identityToken": apple_token(sub, None, 3600) }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(second["email"], "repeat@example.com");
    // No name in the request, no address in the token: the stored identity
    // still provides the local part.
    assert_eq!(second["name"], "repeat");
}

#[tokio::test]
async fn an_email_less_first_sign_in_gets_a_synthetic_identity() {
    let state = state().await;
    let sub = "001234.synthetic";
    let (status, body) = exchange(
        &state,
        json!({ "identityToken": apple_token(sub, None, 3600) }),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["email"], format!("apple:{sub}"));
    assert_eq!(body["name"], "Apple ID");
}

#[tokio::test]
async fn a_bad_apple_token_is_401_with_a_readable_error() {
    let state = state().await;

    // Signed by our key, but minted for a different app.
    let now = Utc::now().timestamp();
    let wrong_audience = {
        let (kid, _, _) = fixture();
        let mut header = Header::new(Algorithm::ES256);
        header.kid = Some(kid);
        let claims = json!({
            "iss": APPLE_ISSUER,
            "aud": "com.example.other",
            "sub": "001234.wrong",
            "iat": now,
            "exp": now + 3600,
        });
        encode(
            &header,
            &claims,
            &EncodingKey::from_ec_pem(PRIVATE_PEM.as_bytes()).unwrap(),
        )
        .unwrap()
    };

    let (status, body) = exchange(&state, json!({ "identityToken": wrong_audience })).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert!(
        body["error"].as_str().unwrap().contains("different app"),
        "got: {body}"
    );

    // And the obvious failures never reach the store.
    let (status, body) = exchange(&state, json!({ "identityToken": "not-a-jwt" })).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert!(body["error"].is_string());

    let (status, body) = exchange(&state, json!({ "identityToken": "   " })).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(body["error"], "identityToken is required");
}
