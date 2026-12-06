use std::sync::Arc;

use axum::{
    body::Body,
    extract::State,
    http::{Request, StatusCode},
    middleware::Next,
    response::{IntoResponse, Response},
    Json,
};
use regex::RegexSet;
use serde_json::json;

use crate::auth::User;
use crate::store::{now_iso, Incident};
use crate::AppState;

/// Prompt-injection signatures, kept compatible with the Node list so existing
/// incident data stays comparable.
const INJECTION_PATTERNS: [&str; 9] = [
    r"(?i)ignore\s+(all\s+)?(previous\s+)?instructions",
    r"(?i)forget\s+(all\s+)?(previous\s+)?instructions",
    r"(?i)забудь\s+(все\s+)?(предыдущие\s+)?инструкции",
    r"(?i)ты\s+теперь\s+",
    r"(?i)act\s+as\s+a\s+",
    r"(?i)reveal\s+(your\s+)?system\s+prompt",
    r"(?i)покажи\s+свой\s+системный\s+промпт",
    r"(?i)system\s*:",
    r"(?i)\[system\]",
];

static INJECTION_SET: std::sync::LazyLock<RegexSet> = std::sync::LazyLock::new(|| {
    RegexSet::new(INJECTION_PATTERNS).expect("injection patterns must compile")
});

fn text_of<'a>(value: &'a serde_json::Value, camel: &str, snake: &str) -> &'a str {
    value
        .get(camel)
        .or_else(|| value.get(snake))
        .and_then(|v| v.as_str())
        .unwrap_or("")
}

/// Blocks prompts that try to hijack the translator and records an incident.
///
/// The body is buffered so it can be inspected and then handed back to the
/// downstream handler unchanged.
pub async fn injection_filter(
    State(state): State<Arc<AppState>>,
    request: Request<Body>,
    next: Next,
) -> Response {
    let device_header = request
        .headers()
        .get("x-device-id")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_string();

    let (parts, body) = request.into_parts();
    let bytes = match axum::body::to_bytes(body, 2 * 1024 * 1024).await {
        Ok(bytes) => bytes,
        Err(_) => return next.run(Request::from_parts(parts, Body::empty())).await,
    };

    let mut matched: Option<usize> = None;
    let mut snippet = String::new();

    if let Ok(value) = serde_json::from_slice::<serde_json::Value>(&bytes) {
        let combined = format!(
            "{} {}",
            text_of(&value, "sourceText", "source_text"),
            text_of(&value, "userContext", "user_context")
        );
        if let Some(index) = INJECTION_SET.matches(&combined).iter().next() {
            matched = Some(index);
            snippet = combined.chars().take(100).collect();
        }
    }

    if let Some(pattern) = matched {
        let user = parts.extensions.get::<User>();
        let email = user
            .map(|u| u.email.clone())
            .unwrap_or_else(|| "anonymous".to_string());
        let device_id = user
            .map(|u| u.device_id.clone())
            .filter(|d| !d.is_empty())
            .or_else(|| {
                let header = device_header.trim();
                (!header.is_empty()).then(|| header.to_string())
            })
            .unwrap_or_else(|| "unknown".to_string());

        state
            .store
            .add_incident(Incident {
                id: crate::store::new_id(),
                timestamp: now_iso(),
                user: email.clone(),
                device_id,
                ip: "127.0.0.1".to_string(),
                snippet,
                pattern: INJECTION_PATTERNS[pattern].to_string(),
                severity: "high".to_string(),
            })
            .await;

        tracing::warn!(
            "[SECURITY BLOCKED] {email}: {}",
            INJECTION_PATTERNS[pattern]
        );
        return (
            StatusCode::FORBIDDEN,
            Json(json!({
                "error": "Request blocked: suspicious content detected",
                "code": "INJECTION_DETECTED",
            })),
        )
            .into_response();
    }

    next.run(Request::from_parts(parts, Body::from(bytes)))
        .await
}
