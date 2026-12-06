use std::sync::Arc;

use axum::{
    extract::{Path, Query, State},
    http::StatusCode,
    response::IntoResponse,
    Extension, Json,
};
use serde::Deserialize;
use serde_json::{json, Value};

use crate::auth::{require_admin, User};
use crate::deepseek::{predict_next_words, translate, TranslateRequest};
use crate::error::{ApiError, ApiResult};
use crate::store::{now_iso, Ban, Warning};
use crate::AppState;

// ── Health ──────────────────────────────────────────────────────────────────

pub async fn health(State(state): State<Arc<AppState>>) -> Json<Value> {
    Json(json!({
        "status": "ok",
        "timestamp": now_iso(),
        "service": "Contextual Translator API",
        "bypassAuth": state.config.bypass_auth,
        "store": state.store.status().await,
    }))
}

// ── Config ──────────────────────────────────────────────────────────────────

pub async fn config() -> Json<Value> {
    Json(json!({
        "version": "1.0.0",
        "defaultTemperature": 0.3,
        "maxTokens": 2048,
        "presetContexts": [
            { "id": "1", "title": "Американцу в Slack", "context": "Разговорный формат, США, дружелюбный деловой тон" },
            { "id": "2", "title": "Домашка по UK English", "context": "Британский английский, академический академический стиль" },
            { "id": "3", "title": "Официальная деловая переписка", "context": "Строгий бизнес-стиль, вежливое обращение" },
            { "id": "4", "title": "Разговорный сленг", "context": "Неформальное общение, молодежный сленг" }
        ],
        "systemPromptOverride": Value::Null,
        "reduceTransparencySupported": true,
    }))
}

// ── Translate ───────────────────────────────────────────────────────────────

pub async fn translate_route(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Json(request): Json<TranslateRequest>,
) -> ApiResult<Json<Value>> {
    // Bans block translation only; admin pages stay reachable.
    if let Some(ban) = state.store.active_ban(&user.email, &user.device_id).await {
        return Err(ApiError::new(
            StatusCode::FORBIDDEN,
            json!({
                "error": "Access denied: account is banned",
                "reason": ban.reason,
                "warningMessage": ban.warning_message,
                "expiresAt": ban.expires_at,
            }),
        ));
    }

    let text = request.source_text();
    if text.trim().is_empty() {
        return Err(ApiError::bad_request("sourceText is required"));
    }

    let source_lang = request.source_lang();
    let target_lang = request.target_lang();
    let context = request.user_context();

    let translation = translate(&state.http, &state.config, &request).await?;

    Ok(Json(json!({
        "translation": translation,
        "sourceText": text,
        "sourceLang": source_lang,
        "targetLang": target_lang,
        "contextUsed": context,
        "timestamp": now_iso(),
    })))
}

#[derive(Debug, Deserialize)]
pub struct PredictRequest {
    #[serde(rename = "currentText", alias = "current_text")]
    pub current_text: Option<String>,
    #[serde(rename = "userContext", alias = "user_context")]
    pub user_context: Option<String>,
    #[serde(rename = "targetLang", alias = "target_lang")]
    pub target_lang: Option<String>,
}

pub async fn predict_route(
    State(state): State<Arc<AppState>>,
    Extension(_user): Extension<User>,
    Json(request): Json<PredictRequest>,
) -> Json<Value> {
    let completion = predict_next_words(
        &state.http,
        &state.config,
        request.current_text.as_deref().unwrap_or(""),
        request.user_context.as_deref().unwrap_or(""),
        request.target_lang.as_deref().unwrap_or("English"),
    )
    .await;

    Json(json!({ "completion": completion }))
}

// ── Ban status ──────────────────────────────────────────────────────────────

pub async fn ban_status(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> Json<Value> {
    match state.store.active_ban(&user.email, &user.device_id).await {
        None => Json(json!({ "banned": false })),
        Some(ban) => Json(json!({
            "banned": true,
            "reason": ban.reason,
            "warningMessage": ban.warning_message,
            "expiresAt": ban.expires_at,
        })),
    }
}

// ── Admin: incidents & access control ───────────────────────────────────────

pub async fn admin_incidents(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    let incidents = state.store.incidents().await;
    Ok(Json(json!({ "incidents": incidents })))
}

pub async fn admin_access_control(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    Ok(Json(state.store.access_control().await))
}

#[derive(Debug, Deserialize)]
pub struct AddBanRequest {
    pub value: String,
    #[serde(rename = "type")]
    pub kind: String,
    #[serde(default)]
    pub reason: String,
    #[serde(rename = "warningMessage", default)]
    pub warning_message: String,
    #[serde(rename = "expiresAt")]
    pub expires_at: Option<String>,
}

pub async fn admin_add_ban(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Json(request): Json<AddBanRequest>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    if request.value.trim().is_empty() {
        return Err(ApiError::bad_request("value and type are required"));
    }

    let ban = Ban {
        value: request.value.clone(),
        kind: request.kind.clone(),
        reason: request.reason.clone(),
        warning_message: request.warning_message.clone(),
        banned_at: now_iso(),
        banned_by: user.email.clone(),
        expires_at: request.expires_at.clone(),
    };
    state.store.add_ban(ban.clone()).await;

    if !request.warning_message.trim().is_empty() {
        state
            .store
            .add_warning(Warning {
                value: request.value,
                kind: request.kind,
                message: request.warning_message,
                created_at: now_iso(),
                expires_at: request.expires_at,
                dismissed: false,
            })
            .await;
    }

    Ok(Json(json!({ "success": true, "ban": ban })))
}

pub async fn admin_remove_ban(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Path((kind, value)): Path<(String, String)>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    state.store.remove_ban(&kind, &value).await;
    Ok(Json(json!({ "success": true })))
}

#[derive(Debug, Deserialize)]
pub struct BanCheckQuery {
    pub email: Option<String>,
    #[serde(rename = "deviceId")]
    pub device_id: Option<String>,
    pub ip: Option<String>,
}

pub async fn admin_ban_check(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Query(query): Query<BanCheckQuery>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;

    let mut banned = false;
    if let Some(email) = &query.email {
        if let Some(ban) = state.store.get_ban("user", &email.to_lowercase()).await {
            banned = ban.is_active();
        }
    }
    if !banned {
        if let Some(device) = &query.device_id {
            if let Some(ban) = state.store.get_ban("device", device).await {
                banned = ban.is_active();
            }
        }
    }
    if !banned {
        if let Some(ip) = &query.ip {
            if let Some(ban) = state.store.get_ban("ip", ip).await {
                banned = ban.is_active();
            }
        }
    }

    Ok(Json(json!({ "banned": banned })))
}

#[derive(Debug, Deserialize)]
pub struct WarningQuery {
    pub email: Option<String>,
    #[serde(rename = "deviceId")]
    pub device_id: Option<String>,
}

pub async fn admin_warnings(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Query(query): Query<WarningQuery>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    let warnings = state
        .store
        .active_warnings(query.email.as_deref(), query.device_id.as_deref())
        .await;
    Ok(Json(json!({ "warnings": warnings })))
}

#[derive(Debug, Deserialize)]
pub struct DismissWarningRequest {
    pub value: String,
    #[serde(rename = "type")]
    pub kind: String,
}

pub async fn admin_dismiss_warning(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Json(request): Json<DismissWarningRequest>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    state
        .store
        .dismiss_warning(&request.kind, &request.value)
        .await;
    Ok(Json(json!({ "success": true })))
}

// ── Notifications ───────────────────────────────────────────────────────────

pub async fn notifications_list(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> Json<Value> {
    let notifications = state
        .store
        .notifications_for(&user.email, &user.device_id)
        .await;
    Json(json!({ "notifications": notifications }))
}

pub async fn notifications_mark_read(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Path(id): Path<String>,
) -> Json<Value> {
    state.store.mark_notification_read(&id, &user.email).await;
    Json(json!({ "success": true }))
}

#[derive(Debug, Deserialize)]
pub struct SendNotificationRequest {
    pub title: String,
    pub body: String,
    #[serde(rename = "targetEmail")]
    pub target_email: Option<String>,
    #[serde(rename = "targetDeviceId")]
    pub target_device_id: Option<String>,
}

pub async fn notifications_send(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Json(request): Json<SendNotificationRequest>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    if request.title.trim().is_empty() || request.body.trim().is_empty() {
        return Err(ApiError::bad_request("title and body are required"));
    }

    let notification = crate::store::Notification {
        id: crate::store::new_id(),
        title: request.title,
        body: request.body,
        target_email: request.target_email.filter(|v| !v.trim().is_empty()),
        target_device_id: request.target_device_id.filter(|v| !v.trim().is_empty()),
        created_at: now_iso(),
        read_by: Vec::new(),
        sent_by: user.email,
    };
    state.store.add_notification(notification.clone()).await;

    Ok(Json(
        json!({ "success": true, "notification": notification }),
    ))
}

pub async fn notifications_all(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    let notifications = state.store.all_notifications().await;
    Ok(Json(json!({ "notifications": notifications })))
}

pub async fn notifications_delete(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Path(id): Path<String>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    state.store.delete_notification(&id).await;
    Ok(Json(json!({ "success": true })))
}

// ── Fallback ────────────────────────────────────────────────────────────────

pub async fn not_found() -> impl IntoResponse {
    (StatusCode::NOT_FOUND, Json(json!({ "error": "Not found" })))
}
