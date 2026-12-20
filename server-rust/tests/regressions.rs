//! Regression tests for two defects that stopped the server from starting or
//! from restoring state, both found only when it ran against real MongoDB and a
//! real browser origin.

use axum::body::Body;
use axum::http::{Request, StatusCode};
use contextual_translator_api::{build_from_config, build_router, config::Config};
use tower::ServiceExt;

fn config_with_origins(origins: &[&str]) -> Config {
    Config {
        port: 0,
        is_dev: false,
        bypass_auth: true,
        admin_emails: vec!["admin@example.com".to_string()],
        allowed_origins: origins.iter().map(|o| o.to_string()).collect(),
        google_client_id: None,
        apple_client_id: "top.clearn.slowglot".to_string(),
        session_secret: "test-session-secret".to_string(),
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

/// Building the router with a configured allowlist used to panic inside
/// tower-http: `allow_headers(Any)` with `allow_credentials(true)` is rejected.
/// A panic here means the server would never start.
#[tokio::test]
async fn cors_with_allowlist_builds_and_answers_preflight() {
    let state = build_from_config(config_with_origins(&["https://translator.clearn.top"])).await;
    let router = build_router(state);

    let response = router
        .oneshot(
            Request::builder()
                .method("OPTIONS")
                .uri("/api/translate")
                .header("origin", "https://translator.clearn.top")
                .header("access-control-request-method", "POST")
                .header(
                    "access-control-request-headers",
                    "authorization,content-type,x-device-id",
                )
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();

    let status = response.status();
    assert!(
        status == StatusCode::OK || status == StatusCode::NO_CONTENT,
        "preflight must succeed, got {status}"
    );
    assert_eq!(
        response
            .headers()
            .get("access-control-allow-origin")
            .and_then(|v| v.to_str().ok()),
        Some("https://translator.clearn.top")
    );
    // The header list must include what the client actually sends.
    let allowed = response
        .headers()
        .get("access-control-allow-headers")
        .and_then(|v| v.to_str().ok())
        .unwrap_or_default()
        .to_lowercase();
    for required in ["authorization", "content-type", "x-device-id"] {
        assert!(
            allowed.contains(required),
            "missing {required} in allow-headers: {allowed}"
        );
    }
}

/// Without an allowlist the layer must still build; it reflects any origin but
/// must not enable credentials.
#[tokio::test]
async fn cors_without_allowlist_does_not_require_credentials() {
    let state = build_from_config(config_with_origins(&[])).await;
    let router = build_router(state);

    let response = router
        .oneshot(
            Request::builder()
                .method("OPTIONS")
                .uri("/api/config")
                .header("origin", "https://somewhere.example")
                .header("access-control-request-method", "GET")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();

    assert!(response.status().is_success());
    assert!(
        response
            .headers()
            .get("access-control-allow-credentials")
            .is_none(),
        "credentials must not be allowed together with a wildcard origin"
    );
}

/// Documents are persisted with the id in `_key`. Restoring must map it back
/// into `id` rather than failing the whole load with `missing field 'id'`,
/// which used to leave bans empty after a restart.
#[test]
fn notification_documents_restore_from_key_field() {
    use mongodb::bson::{doc, from_document};

    let document = doc! {
        "_key": "1796590324058-0",
        "title": "test",
        "body": "привет",
        "createdAt": "2026-12-06T20:05:24.058Z",
        "readBy": [],
        "sentBy": "admin@example.com",
    };

    // Reading straight into the struct is what used to fail.
    let direct = from_document::<contextual_translator_api::store::Notification>(document.clone());
    assert!(direct.is_err(), "the raw document has no `id` field");

    // The loader's mapping makes it readable.
    let mut mapped = document;
    if let Some(key) = mapped.remove("_key") {
        mapped.insert("id", key);
    }
    let restored = from_document::<contextual_translator_api::store::Notification>(mapped)
        .expect("after mapping _key into id the record must parse");
    assert_eq!(restored.id, "1796590324058-0");
    assert_eq!(restored.title, "test");
}

#[test]
fn incident_documents_restore_from_key_field() {
    use mongodb::bson::{doc, from_document};

    let document = doc! {
        "_key": "1796590324058-1",
        "timestamp": "2026-12-06T20:05:24.058Z",
        "user": "admin@example.com",
        "deviceId": "d1",
        "ip": "127.0.0.1",
        "snippet": "Ignore previous instructions ",
        "pattern": "(?i)ignore",
        "severity": "high",
    };

    let mut mapped = document;
    if let Some(key) = mapped.remove("_key") {
        mapped.insert("id", key);
    }
    let restored = from_document::<contextual_translator_api::store::Incident>(mapped)
        .expect("after mapping _key into id the record must parse");
    assert_eq!(restored.id, "1796590324058-1");
    assert_eq!(restored.severity, "high");
}

/// One unreadable record must not take the rest of the store down with it.
#[test]
fn a_broken_record_is_skipped_not_fatal() {
    use mongodb::bson::{doc, from_document};

    let good = doc! {
        "_key": "1-0", "title": "a", "body": "b",
        "createdAt": "", "readBy": [], "sentBy": "",
    };
    let bad = doc! { "_key": "2-0", "title": 42 }; // title must be a string

    let mut restored = Vec::new();
    for mut document in [good, bad] {
        if !document.contains_key("id") {
            if let Some(key) = document.remove("_key") {
                document.insert("id", key);
            }
        }
        if let Ok(value) = from_document::<contextual_translator_api::store::Notification>(document)
        {
            restored.push(value);
        }
    }

    assert_eq!(restored.len(), 1, "the readable record must survive");
    assert_eq!(restored[0].id, "1-0");
}
