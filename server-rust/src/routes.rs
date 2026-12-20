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
use crate::error::{ApiError, ApiResult};
use crate::provider::{predict_next_words, translate, TranslateRequest};
use crate::store::{now_iso, Ban, HistoryEntry, UsageRecord, Warning, MAX_ADMIN_USERS};
use crate::validate::{
    check_text, MAX_HISTORY_TEXT_CHARS, MAX_LANGUAGE_TAG_CHARS, MAX_SOURCE_TEXT_CHARS,
    MAX_USER_CONTEXT_CHARS,
};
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
            { "id": "1", "title": "To an American in Slack", "context": "Casual format, US, friendly business tone" },
            { "id": "2", "title": "UK English homework", "context": "British English, academic style" },
            { "id": "3", "title": "Formal business email", "context": "Strict business tone, formal address" },
            { "id": "4", "title": "Everyday slang", "context": "Informal, colloquial, youth slang" }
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
    // Size and control-character checks run before the ban lookup and the
    // provider call: an oversized body should not cost a model call, and a NUL
    // should not reach the prompt at all.
    check_text(
        "sourceText",
        &request.source_text(),
        MAX_SOURCE_TEXT_CHARS,
        true,
    )?;
    check_text(
        "userContext",
        &request.user_context(),
        MAX_USER_CONTEXT_CHARS,
        true,
    )?;
    check_text(
        "sourceLang",
        &request.source_lang(),
        MAX_LANGUAGE_TAG_CHARS,
        false,
    )?;
    check_text(
        "targetLang",
        &request.target_lang(),
        MAX_LANGUAGE_TAG_CHARS,
        false,
    )?;
    check_text(
        "regionalVariant",
        &request.regional_variant(),
        MAX_LANGUAGE_TAG_CHARS,
        false,
    )?;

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

    // Usage is recorded for every successful call, including the zero-usage
    // case: the row is the audit trail, the numbers inside it are what the
    // provider reported (or nothing).
    let usage = translation.usage.unwrap_or_default();
    state
        .store
        .record_usage(UsageRecord {
            email: user.email.clone(),
            device_id: user.device_id.clone(),
            input_tokens: usage.input_tokens,
            output_tokens: usage.output_tokens,
            total_tokens: usage.total_tokens,
            cost_usd: translation.cost_usd.unwrap_or(0.0),
            timestamp: now_iso(),
        })
        .await;

    // The old fields stay byte-identical; `usage`/`costUsd` are additive and
    // omitted when the provider reported nothing, so an old client keeps
    // decoding the same response.
    let mut body = json!({
        "translation": translation.text,
        "sourceText": text,
        "sourceLang": source_lang,
        "targetLang": target_lang,
        "contextUsed": context,
        "timestamp": now_iso(),
    });
    if let Some(usage) = translation.usage {
        body["usage"] = json!({
            "inputTokens": usage.input_tokens,
            "outputTokens": usage.output_tokens,
            "totalTokens": usage.total_tokens,
        });
        // Cost is an estimate, so it only appears when a price is configured.
        if let Some(cost_usd) = translation.cost_usd {
            body["costUsd"] = json!(cost_usd);
        }
    }

    Ok(Json(body))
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
) -> ApiResult<Json<Value>> {
    let current_text = request.current_text.as_deref().unwrap_or("");
    let user_context = request.user_context.as_deref().unwrap_or("");
    let target_lang = request.target_lang.as_deref().unwrap_or("English");

    check_text("currentText", current_text, MAX_SOURCE_TEXT_CHARS, true)?;
    check_text(
        "userContext",
        user_context,
        MAX_USER_CONTEXT_CHARS,
        true,
    )?;
    check_text("targetLang", target_lang, MAX_LANGUAGE_TAG_CHARS, false)?;

    let completion = predict_next_words(
        &state.http,
        &state.config,
        current_text,
        user_context,
        target_lang,
    )
    .await;

    Ok(Json(json!({ "completion": completion })))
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


// ── History ─────────────────────────────────────────────────────────────────

/// Sync payload. The client sends the whole row so a translation made offline
/// can be stored later without a second round trip to fetch it again.
#[derive(Debug, Deserialize)]
pub struct HistoryWrite {
    pub id: String,
    #[serde(rename = "sourceText")]
    pub source_text: String,
    #[serde(rename = "translatedText")]
    pub translated_text: String,
    #[serde(rename = "sourceLang")]
    pub source_lang: String,
    #[serde(rename = "targetLang")]
    pub target_lang: String,
    #[serde(rename = "userContext", default)]
    pub user_context: String,
    #[serde(rename = "createdAt", default)]
    pub created_at: Option<String>,
}

pub async fn history_list(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> Json<Value> {
    let entries = state.store.ensure_history_loaded(&user.email).await;
    Json(json!({ "entries": entries }))
}

pub async fn history_put(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Json(payload): Json<HistoryWrite>,
) -> ApiResult<Json<Value>> {
    if payload.id.trim().is_empty() {
        return Err(ApiError::bad_request("id is required"));
    }
    check_text("id", &payload.id, 128, false)?;
    check_text(
        "sourceText",
        &payload.source_text,
        MAX_SOURCE_TEXT_CHARS,
        true,
    )?;
    check_text(
        "translatedText",
        &payload.translated_text,
        MAX_HISTORY_TEXT_CHARS,
        true,
    )?;
    check_text(
        "userContext",
        &payload.user_context,
        MAX_USER_CONTEXT_CHARS,
        true,
    )?;
    check_text(
        "sourceLang",
        &payload.source_lang,
        MAX_LANGUAGE_TAG_CHARS,
        false,
    )?;
    check_text(
        "targetLang",
        &payload.target_lang,
        MAX_LANGUAGE_TAG_CHARS,
        false,
    )?;
    if let Some(created_at) = payload.created_at.as_deref() {
        check_text("createdAt", created_at, 64, false)?;
    }
    if payload.source_text.trim().is_empty() || payload.translated_text.trim().is_empty() {
        return Err(ApiError::bad_request("sourceText and translatedText are required"));
    }

    let entry = HistoryEntry {
        id: payload.id,
        source_text: payload.source_text,
        translated_text: payload.translated_text,
        source_lang: payload.source_lang,
        target_lang: payload.target_lang,
        user_context: payload.user_context,
        created_at: payload.created_at.unwrap_or_else(now_iso),
    };
    state.store.put_history(&user.email, entry.clone()).await;
    Ok(Json(json!({ "success": true, "entry": entry })))
}

pub async fn history_delete(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Path(id): Path<String>,
) -> Json<Value> {
    let removed = state.store.delete_history(&user.email, &id).await;
    Json(json!({ "success": true, "removed": removed }))
}

#[derive(Debug, Deserialize)]
pub struct HistoryBulkDelete {
    #[serde(default)]
    pub ids: Vec<String>,
    /// `true` clears the account's whole history, which is what the "delete all"
    /// confirmation promises.
    #[serde(default)]
    pub all: bool,
}

pub async fn history_delete_many(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Json(payload): Json<HistoryBulkDelete>,
) -> Json<Value> {
    let removed = if payload.all {
        state.store.clear_history(&user.email).await
    } else {
        state.store.delete_history_many(&user.email, &payload.ids).await
    };
    Json(json!({ "success": true, "removed": removed }))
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

pub async fn admin_dismiss_incident(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Path(id): Path<String>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    let found = state.store.dismiss_incident(&id).await;
    Ok(Json(json!({ "success": true, "found": found })))
}

pub async fn admin_access_control(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    Ok(Json(state.store.access_control().await))
}

#[derive(Debug, Deserialize, Default)]
pub struct AdminUsersQuery {
    /// Case-insensitive substring over email, device id and display name.
    pub query: Option<String>,
}

/// Accounts and devices the store has seen. Admin only.
///
/// Derived from history, incidents, notifications and bans; nothing is invented
/// and the backend holds no separate user table to keep in sync.
pub async fn admin_users(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Query(query): Query<AdminUsersQuery>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    let users = state
        .store
        .admin_users(query.query.as_deref(), MAX_ADMIN_USERS, |email| {
            state.config.is_admin(email)
        })
        .await;
    Ok(Json(json!({ "users": users, "count": users.len() })))
}

/// Dashboard totals plus a zero-filled 14-day series. Admin only. Every number
/// comes from the store.
pub async fn admin_stats(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> ApiResult<Json<Value>> {
    require_admin(Some(&user))?;
    let stats = state.store.admin_stats().await;
    Ok(Json(
        serde_json::to_value(stats).unwrap_or_else(|_| json!({})),
    ))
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

/// Deletes one notification.
///
/// Admins may delete any row (the pre-existing behaviour). A normal user may
/// delete only a notification visible to them, which is the same rule the list
/// endpoint already applies. A foreign id is a 403 rather than a silent success,
/// so the client can tell the difference between "gone" and "not yours".
pub async fn notifications_delete(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Path(id): Path<String>,
) -> ApiResult<Json<Value>> {
    let visible = user.is_admin
        || state
            .store
            .notification_visible(&id, &user.email, &user.device_id)
            .await;
    if !visible {
        return Err(ApiError::new(
            StatusCode::FORBIDDEN,
            json!({ "error": "Access denied: notification is not visible to this account" }),
        ));
    }

    let deleted = state.store.delete_notification(&id).await;
    Ok(Json(json!({
        "success": true,
        "deleted": if deleted { 1 } else { 0 },
    })))
}

/// Delete-all for the inbox: every notification visible to the caller. Admins
/// clear the whole collection, matching the old admin-only endpoint's reach.
pub async fn notifications_delete_all(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
) -> ApiResult<Json<Value>> {
    let deleted = state
        .store
        .delete_visible_notifications(None, &user.email, &user.device_id, user.is_admin)
        .await;
    Ok(Json(json!({ "success": true, "deleted": deleted })))
}

#[derive(Debug, Deserialize, Default)]
pub struct NotificationBulkDelete {
    #[serde(default)]
    pub ids: Vec<String>,
}

/// Deletes the visible subset of `ids`. Ids the caller cannot see are ignored
/// (they are not deleted and not reported), which is what a multi-select inbox
/// needs when the list and the server disagree by one refresh.
pub async fn notifications_delete_many(
    State(state): State<Arc<AppState>>,
    Extension(user): Extension<User>,
    Json(payload): Json<NotificationBulkDelete>,
) -> ApiResult<Json<Value>> {
    const MAX_BULK_IDS: usize = 500;
    if payload.ids.len() > MAX_BULK_IDS {
        return Err(ApiError::bad_request(format!(
            "ids contains {} entries, maximum {MAX_BULK_IDS}",
            payload.ids.len()
        )));
    }

    let deleted = state
        .store
        .delete_visible_notifications(
            Some(&payload.ids),
            &user.email,
            &user.device_id,
            user.is_admin,
        )
        .await;
    Ok(Json(json!({ "success": true, "deleted": deleted })))
}

// ── Fallback ────────────────────────────────────────────────────────────────

pub async fn not_found() -> impl IntoResponse {
    (StatusCode::NOT_FOUND, Json(json!({ "error": "Not found" })))
}
