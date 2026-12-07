use std::collections::HashMap;
use std::sync::Arc;

use chrono::{DateTime, Utc};
use mongodb::bson::{doc, Document};
use mongodb::{Client, Database};
use serde::{Deserialize, Serialize};
use tokio::sync::RwLock;

use crate::config::Config;

const MAX_NOTIFICATIONS: usize = 200;
const MAX_INCIDENTS: usize = 100;
/// Ten thousand translations per account is years of normal use and keeps the
/// in-memory copy small; older rows stay in MongoDB.
const MAX_HISTORY: usize = 10_000;

/// A ban entry. `type` is one of `user`, `device`, `ip`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Ban {
    pub value: String,
    #[serde(rename = "type")]
    pub kind: String,
    #[serde(default)]
    pub reason: String,
    #[serde(rename = "warningMessage", default)]
    pub warning_message: String,
    #[serde(rename = "bannedAt", default)]
    pub banned_at: String,
    #[serde(rename = "bannedBy", default)]
    pub banned_by: String,
    #[serde(rename = "expiresAt")]
    pub expires_at: Option<String>,
}

impl Ban {
    pub fn is_active(&self) -> bool {
        expires_at_is_active(self.expires_at.as_deref())
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Warning {
    pub value: String,
    #[serde(rename = "type")]
    pub kind: String,
    #[serde(default)]
    pub message: String,
    #[serde(rename = "createdAt", default)]
    pub created_at: String,
    #[serde(rename = "expiresAt")]
    pub expires_at: Option<String>,
    #[serde(default)]
    pub dismissed: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Notification {
    pub id: String,
    pub title: String,
    pub body: String,
    #[serde(rename = "targetEmail")]
    pub target_email: Option<String>,
    #[serde(rename = "targetDeviceId")]
    pub target_device_id: Option<String>,
    #[serde(rename = "createdAt", default)]
    pub created_at: String,
    #[serde(rename = "readBy", default)]
    pub read_by: Vec<String>,
    #[serde(rename = "sentBy", default)]
    pub sent_by: String,
}

/// One translation the user asked for. Kept so history follows an account to a
/// new device, which is what people expect from a translator they sign into.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct HistoryEntry {
    /// Client-generated UUID. Collisions across devices are impossible, and the
    /// client can show an entry before the server acknowledges it.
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
    #[serde(rename = "createdAt")]
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Incident {
    pub id: String,
    pub timestamp: String,
    pub user: String,
    #[serde(rename = "deviceId")]
    pub device_id: String,
    pub ip: String,
    pub snippet: String,
    /// Why it was blocked: the family and the pattern that matched.
    pub pattern: String,
    pub severity: String,
    /// Client-reported context, shown in the admin list so an operator can tell
    /// a phone from a script without opening another tool.
    #[serde(rename = "deviceModel", default)]
    pub device_model: String,
    #[serde(rename = "osVersion", default)]
    pub os_version: String,
    #[serde(rename = "appVersion", default)]
    pub app_version: String,
    /// 0–100 from the detector. Sortable, and it explains the severity.
    #[serde(default)]
    pub score: i64,
    #[serde(default)]
    pub family: String,
    /// Set by an admin when the record has been reviewed.
    #[serde(default)]
    pub dismissed: bool,
}

#[derive(Default)]
struct Inner {
    /// Per-account history, newest first, capped so memory stays bounded.
    history: HashMap<String, Vec<HistoryEntry>>,
    bans: HashMap<String, Ban>,
    warnings: HashMap<String, Warning>,
    notifications: Vec<Notification>,
    incidents: Vec<Incident>,
}

/// Durable store: reads are served from memory, every mutation is also
/// written through to MongoDB when it is configured.
///
/// If MongoDB is unreachable the store degrades to memory-only, exactly like
/// the Node implementation.
pub struct Store {
    inner: RwLock<Inner>,
    mongo: Option<Mongo>,
}

struct Mongo {
    db: Database,
}

fn ban_key(kind: &str, value: &str) -> String {
    if kind == "user" {
        format!("user:{}", value.to_lowercase())
    } else {
        format!("{}:{}", kind, value)
    }
}

fn expires_at_is_active(expires_at: Option<&str>) -> bool {
    match expires_at {
        None => true,
        Some(raw) if raw.trim().is_empty() => true,
        Some(raw) => {
            // Accept both RFC 3339 (`...Z`, `...+03:00`) and bare local
            // timestamps, matching what `new Date(x)` accepts in the Node
            // version. An unparseable value counts as "no expiry".
            if let Ok(when) = DateTime::parse_from_rfc3339(raw) {
                return when.with_timezone(&Utc) > Utc::now();
            }
            if let Ok(naive) = chrono::NaiveDateTime::parse_from_str(raw, "%Y-%m-%dT%H:%M:%S%.f") {
                return naive.and_utc() > Utc::now();
            }
            true
        }
    }
}

pub fn now_iso() -> String {
    Utc::now().to_rfc3339_opts(chrono::SecondsFormat::Millis, true)
}

static ID_COUNTER: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// Monotonic, collision-free id.
///
/// The Node version used `Date.now()`, so two notifications (or two blocked
/// prompts) created within the same millisecond shared an id — which made
/// "mark as read" hit the wrong record. A sequence suffix fixes that while
/// keeping the value a plain string the client already treats as opaque.
pub fn new_id() -> String {
    let sequence = ID_COUNTER.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    format!("{}-{}", Utc::now().timestamp_millis(), sequence)
}

impl Store {
    pub async fn connect(config: &Config) -> Arc<Self> {
        let mongo = match &config.mongo_uri {
            None => {
                tracing::info!("store: in-memory only (no MONGO_URI)");
                None
            }
            Some(uri) => match connect_mongo(uri).await {
                Ok(m) => {
                    tracing::info!("store: MongoDB persistence enabled");
                    Some(m)
                }
                Err(err) => {
                    tracing::warn!("store: MongoDB unavailable, falling back to memory: {err}");
                    None
                }
            },
        };

        let store = Arc::new(Self {
            inner: RwLock::new(Inner::default()),
            mongo,
        });

        if store.mongo.is_some() {
            if let Err(err) = store.load_from_mongo().await {
                tracing::warn!("store: failed to load from MongoDB: {err}");
            }
        }

        store
    }

    pub fn mongo_enabled(&self) -> bool {
        self.mongo.is_some()
    }

    pub async fn status(&self) -> serde_json::Value {
        let inner = self.inner.read().await;
        serde_json::json!({
            "mongoEnabled": self.mongo.is_some(),
            "ready": self.mongo.is_some(),
            "bans": inner.bans.len(),
            "warnings": inner.warnings.len(),
            "notifications": inner.notifications.len(),
            "incidents": inner.incidents.len(),
        })
    }

    // ── Bans ────────────────────────────────────────────────────────────────

    /// Ban lookup used by the translator and ban-status route.
    pub async fn active_ban(&self, email: &str, device_id: &str) -> Option<Ban> {
        let inner = self.inner.read().await;
        let by_user = inner.bans.get(&ban_key("user", email));
        let by_device = inner.bans.get(&ban_key("device", device_id));
        by_user
            .filter(|b| b.is_active())
            .or_else(|| by_device.filter(|b| b.is_active()))
            .cloned()
    }

    pub async fn get_ban(&self, kind: &str, value: &str) -> Option<Ban> {
        let inner = self.inner.read().await;
        inner.bans.get(&ban_key(kind, value)).cloned()
    }

    /// Active bans grouped by type, shaped as `{ value: ban }` maps so the
    /// Flutter admin screen can iterate them directly.
    pub async fn access_control(&self) -> serde_json::Value {
        let inner = self.inner.read().await;
        let mut users: HashMap<String, Ban> = HashMap::new();
        let mut devices: HashMap<String, Ban> = HashMap::new();
        let mut ips: HashMap<String, Ban> = HashMap::new();

        for ban in inner.bans.values() {
            if !ban.is_active() {
                continue;
            }
            match ban.kind.as_str() {
                "user" => {
                    users.insert(ban.value.clone(), ban.clone());
                }
                "device" => {
                    devices.insert(ban.value.clone(), ban.clone());
                }
                _ => {
                    ips.insert(ban.value.clone(), ban.clone());
                }
            }
        }

        serde_json::json!({
            "bannedUsers": users,
            "bannedDevices": devices,
            "bannedIPs": ips,
        })
    }

    pub async fn add_ban(&self, ban: Ban) {
        let key = ban_key(&ban.kind, &ban.value);
        {
            let mut inner = self.inner.write().await;
            inner.bans.insert(key.clone(), ban.clone());
        }
        if let Some(mongo) = &self.mongo {
            let collection = mongo.db.collection::<Document>("bans");
            let document = doc! {
                "_key": &key,
                "value": &ban.value,
                "type": &ban.kind,
                "reason": &ban.reason,
                "warningMessage": &ban.warning_message,
                "bannedAt": &ban.banned_at,
                "bannedBy": &ban.banned_by,
                "expiresAt": ban.expires_at.clone(),
            };
            if let Err(err) = collection
                .replace_one(doc! { "_key": &key }, document)
                .upsert(true)
                .await
            {
                tracing::error!("store: add_ban persist failed: {err}");
            }
        }
    }

    pub async fn remove_ban(&self, kind: &str, value: &str) {
        let key = ban_key(kind, value);
        {
            let mut inner = self.inner.write().await;
            inner.bans.remove(&key);
            inner.warnings.remove(&key);
        }
        if let Some(mongo) = &self.mongo {
            let _ = mongo
                .db
                .collection::<Document>("bans")
                .delete_one(doc! { "_key": &key })
                .await;
            let _ = mongo
                .db
                .collection::<Document>("warnings")
                .delete_one(doc! { "_key": &key })
                .await;
        }
    }

    // ── Warnings ────────────────────────────────────────────────────────────

    pub async fn add_warning(&self, warning: Warning) {
        let key = ban_key(&warning.kind, &warning.value);
        {
            let mut inner = self.inner.write().await;
            inner.warnings.insert(key.clone(), warning.clone());
        }
        if let Some(mongo) = &self.mongo {
            let document = doc! {
                "_key": &key,
                "value": &warning.value,
                "type": &warning.kind,
                "message": &warning.message,
                "createdAt": &warning.created_at,
                "expiresAt": warning.expires_at.clone(),
                "dismissed": false,
            };
            if let Err(err) = mongo
                .db
                .collection::<Document>("warnings")
                .replace_one(doc! { "_key": &key }, document)
                .upsert(true)
                .await
            {
                tracing::error!("store: add_warning persist failed: {err}");
            }
        }
    }

    pub async fn dismiss_warning(&self, kind: &str, value: &str) {
        let key = ban_key(kind, value);
        {
            let mut inner = self.inner.write().await;
            if let Some(entry) = inner.warnings.get_mut(&key) {
                entry.dismissed = true;
            }
        }
        if let Some(mongo) = &self.mongo {
            let _ = mongo
                .db
                .collection::<Document>("warnings")
                .update_one(
                    doc! { "_key": &key },
                    doc! { "$set": { "dismissed": true } },
                )
                .await;
        }
    }

    /// Warnings still in force for the given user/device.
    pub async fn active_warnings(
        &self,
        email: Option<&str>,
        device_id: Option<&str>,
    ) -> Vec<Warning> {
        let inner = self.inner.read().await;
        let email = email.map(|e| e.to_lowercase());
        inner
            .warnings
            .values()
            .filter(|warning| {
                !warning.dismissed && expires_at_is_active(warning.expires_at.as_deref())
            })
            .filter(|warning| match warning.kind.as_str() {
                "user" => email
                    .as_deref()
                    .map(|e| warning.value.to_lowercase() == e)
                    .unwrap_or(false),
                "device" => device_id.map(|d| warning.value == d).unwrap_or(false),
                _ => false,
            })
            .cloned()
            .collect()
    }

    /// Raw notifications visible to a given user, annotated with `isRead`.
    pub async fn notifications_for(&self, email: &str, device_id: &str) -> Vec<serde_json::Value> {
        let inner = self.inner.read().await;
        inner
            .notifications
            .iter()
            .filter(|n| match &n.target_email {
                Some(target) => target == email,
                None => true,
            })
            .filter(|n| match &n.target_device_id {
                Some(target) => target == device_id,
                None => true,
            })
            .map(|n| {
                let mut value = serde_json::to_value(n).unwrap_or_else(|_| serde_json::json!({}));
                let read = n.read_by.iter().any(|e| e == email);
                if let Some(map) = value.as_object_mut() {
                    map.insert("isRead".to_string(), serde_json::Value::Bool(read));
                }
                value
            })
            .collect()
    }

    pub async fn all_notifications(&self) -> Vec<Notification> {
        self.inner.read().await.notifications.clone()
    }

    pub async fn add_notification(&self, notification: Notification) {
        {
            let mut inner = self.inner.write().await;
            inner.notifications.insert(0, notification.clone());
            if inner.notifications.len() > MAX_NOTIFICATIONS {
                inner.notifications.truncate(MAX_NOTIFICATIONS);
            }
        }
        if let Some(mongo) = &self.mongo {
            let document = doc! {
                "_key": &notification.id,
                "title": &notification.title,
                "body": &notification.body,
                "targetEmail": notification.target_email.clone(),
                "targetDeviceId": notification.target_device_id.clone(),
                "createdAt": &notification.created_at,
                "readBy": notification.read_by.clone(),
                "sentBy": &notification.sent_by,
            };
            if let Err(err) = mongo
                .db
                .collection::<Document>("notifications")
                .insert_one(document)
                .await
            {
                tracing::error!("store: add_notification persist failed: {err}");
            }
        }
    }

    pub async fn delete_notification(&self, id: &str) {
        {
            let mut inner = self.inner.write().await;
            inner.notifications.retain(|n| n.id != id);
        }
        if let Some(mongo) = &self.mongo {
            let _ = mongo
                .db
                .collection::<Document>("notifications")
                .delete_one(doc! { "_key": id })
                .await;
        }
    }

    pub async fn mark_notification_read(&self, id: &str, email: &str) {
        {
            let mut inner = self.inner.write().await;
            if let Some(notification) = inner.notifications.iter_mut().find(|n| n.id == id) {
                if !notification.read_by.iter().any(|e| e == email) {
                    notification.read_by.push(email.to_string());
                }
            }
        }
        if let Some(mongo) = &self.mongo {
            let _ = mongo
                .db
                .collection::<Document>("notifications")
                .update_one(
                    doc! { "_key": id },
                    doc! { "$addToSet": { "readBy": email } },
                )
                .await;
        }
    }

    /// Marks an incident reviewed. The record stays, because deleting evidence
    /// of an attempt is not the same as deciding it is handled.
    pub async fn dismiss_incident(&self, id: &str) -> bool {
        let found = {
            let mut inner = self.inner.write().await;
            match inner.incidents.iter_mut().find(|i| i.id == id) {
                Some(incident) => {
                    incident.dismissed = true;
                    true
                }
                None => false,
            }
        };
        if found {
            if let Some(mongo) = &self.mongo {
                let _ = mongo
                    .db
                    .collection::<Document>("incidents")
                    .update_one(doc! { "_key": id }, doc! { "$set": { "dismissed": true } })
                    .await;
            }
        }
        found
    }

    // ── History ─────────────────────────────────────────────────────────────

    /// Newest first. Scoped to the account email, which is the identity the
    /// Google token proves.
    pub async fn history_for(&self, email: &str) -> Vec<HistoryEntry> {
        let inner = self.inner.read().await;
        inner.history.get(email).cloned().unwrap_or_default()
    }

    /// Inserts or replaces an entry with the same id, so a client that retries a
    /// failed save does not create a duplicate row.
    pub async fn put_history(&self, email: &str, entry: HistoryEntry) {
        {
            let mut inner = self.inner.write().await;
            let list = inner.history.entry(email.to_string()).or_default();
            if let Some(existing) = list.iter_mut().find(|e| e.id == entry.id) {
                *existing = entry.clone();
            } else {
                list.insert(0, entry.clone());
                if list.len() > MAX_HISTORY {
                    list.truncate(MAX_HISTORY);
                }
            }
        }
        if let Some(mongo) = &self.mongo {
            let document = doc! {
                "_key": format!("{}:{}", email.to_lowercase(), entry.id),
                "email": email.to_lowercase(),
                "id": &entry.id,
                "sourceText": &entry.source_text,
                "translatedText": &entry.translated_text,
                "sourceLang": &entry.source_lang,
                "targetLang": &entry.target_lang,
                "userContext": &entry.user_context,
                "createdAt": &entry.created_at,
            };
            if let Err(err) = mongo
                .db
                .collection::<Document>("history")
                .replace_one(
                    doc! { "_key": format!("{}:{}", email.to_lowercase(), entry.id) },
                    document,
                )
                .upsert(true)
                .await
            {
                tracing::error!("store: put_history persist failed: {err}");
            }
        }
    }

    /// Removes one entry. Returns whether anything was there, so the client can
    /// tell a real delete from a typo.
    pub async fn delete_history(&self, email: &str, id: &str) -> bool {
        let removed = {
            let mut inner = self.inner.write().await;
            match inner.history.get_mut(email) {
                Some(list) => {
                    let before = list.len();
                    list.retain(|e| e.id != id);
                    list.len() != before
                }
                None => false,
            }
        };
        if let Some(mongo) = &self.mongo {
            let _ = mongo
                .db
                .collection::<Document>("history")
                .delete_one(doc! { "_key": format!("{}:{}", email.to_lowercase(), id) })
                .await;
        }
        removed
    }

    /// A few at a time: the selection in the history list can be long, and one
    /// query per id would be worse than one delete with a list.
    pub async fn delete_history_many(&self, email: &str, ids: &[String]) -> u64 {
        if ids.is_empty() {
            return 0;
        }
        let removed = {
            let mut inner = self.inner.write().await;
            match inner.history.get_mut(email) {
                Some(list) => {
                    let before = list.len();
                    list.retain(|e| !ids.iter().any(|id| id == &e.id));
                    (before - list.len()) as u64
                }
                None => 0,
            }
        };
        if let Some(mongo) = &self.mongo {
            let keys: Vec<String> = ids
                .iter()
                .map(|id| format!("{}:{}", email.to_lowercase(), id))
                .collect();
            let _ = mongo
                .db
                .collection::<Document>("history")
                .delete_many(doc! { "_key": { "$in": keys } })
                .await;
        }
        removed
    }

    /// Loads one account's history from MongoDB on first use, newest first.
    /// Returns the rows that are now in memory.
    pub async fn ensure_history_loaded(&self, email: &str) -> Vec<HistoryEntry> {
        let key = email.to_string();
        {
            let inner = self.inner.read().await;
            if let Some(list) = inner.history.get(&key) {
                return list.clone();
            }
        }

        let Some(mongo) = &self.mongo else {
            let mut inner = self.inner.write().await;
            inner.history.insert(key, Vec::new());
            return Vec::new();
        };

        let docs: Vec<Document> = match mongo
            .db
            .collection::<Document>("history")
            .find(doc! { "email": email.to_lowercase() })
            .sort(doc! { "createdAt": -1 })
            .limit(MAX_HISTORY as i64)
            .await
        {
            Ok(cursor) => cursor.try_collect().await.unwrap_or_default(),
            Err(err) => {
                tracing::warn!("store: history load failed: {err}");
                Vec::new()
            }
        };

        let entries: Vec<HistoryEntry> = docs
            .into_iter()
            .filter_map(|document| match mongodb::bson::from_document::<HistoryEntry>(document) {
                Ok(value) => Some(value),
                Err(err) => {
                    tracing::warn!("store: skipping unreadable history row: {err}");
                    None
                }
            })
            .collect();

        let mut inner = self.inner.write().await;
        inner.history.insert(key, entries.clone());
        entries
    }

    /// Everything for one account. Used by "delete all" and by account deletion.
    pub async fn clear_history(&self, email: &str) -> u64 {
        let removed = {
            let mut inner = self.inner.write().await;
            inner
                .history
                .remove(email)
                .map(|list| list.len() as u64)
                .unwrap_or(0)
        };
        if let Some(mongo) = &self.mongo {
            let _ = mongo
                .db
                .collection::<Document>("history")
                .delete_many(doc! { "email": email.to_lowercase() })
                .await;
        }
        removed
    }

    // ── Incidents ───────────────────────────────────────────────────────────

    pub async fn incidents(&self) -> Vec<Incident> {
        self.inner.read().await.incidents.clone()
    }

    pub async fn add_incident(&self, incident: Incident) {
        {
            let mut inner = self.inner.write().await;
            inner.incidents.insert(0, incident.clone());
            if inner.incidents.len() > MAX_INCIDENTS {
                inner.incidents.truncate(MAX_INCIDENTS);
            }
        }
        if let Some(mongo) = &self.mongo {
            let document = doc! {
                "_key": &incident.id,
                "timestamp": &incident.timestamp,
                "user": &incident.user,
                "deviceId": &incident.device_id,
                "ip": &incident.ip,
                "snippet": &incident.snippet,
                "pattern": &incident.pattern,
                "severity": &incident.severity,
                "deviceModel": &incident.device_model,
                "osVersion": &incident.os_version,
                "appVersion": &incident.app_version,
                "score": incident.score,
                "family": &incident.family,
                "dismissed": incident.dismissed,
            };
            if let Err(err) = mongo
                .db
                .collection::<Document>("incidents")
                .insert_one(document)
                .await
            {
                tracing::error!("store: add_incident persist failed: {err}");
            }
        }
    }

    // ── Mongo bootstrap ─────────────────────────────────────────────────────

    async fn load_from_mongo(&self) -> mongodb::error::Result<()> {
        let Some(mongo) = &self.mongo else {
            return Ok(());
        };

        let bans: Vec<Ban> = mongo
            .db
            .collection::<Ban>("bans")
            .find(doc! {})
            .await?
            .try_collect()
            .await?;

        let warnings: Vec<Warning> = mongo
            .db
            .collection::<Warning>("warnings")
            .find(doc! {})
            .await?
            .try_collect()
            .await?;

        // Notifications and incidents are written with their id in `_key`,
        // not in `id`. Reading them straight into the struct failed the whole
        // load with `missing field 'id'`, which meant bans never came back
        // after a restart. Read documents and map `_key` into `id`, skipping
        // anything unreadable instead of failing the entire restore.
        let notification_docs: Vec<Document> = mongo
            .db
            .collection::<Document>("notifications")
            .find(doc! {})
            .sort(doc! { "createdAt": -1 })
            .limit(MAX_NOTIFICATIONS as i64)
            .await?
            .try_collect()
            .await?;

        let notifications: Vec<Notification> = notification_docs
            .into_iter()
            .filter_map(|mut document| {
                if !document.contains_key("id") {
                    if let Some(key) = document.remove("_key") {
                        document.insert("id", key);
                    }
                }
                match mongodb::bson::from_document::<Notification>(document) {
                    Ok(value) => Some(value),
                    Err(err) => {
                        tracing::warn!("store: skipping unreadable notification: {err}");
                        None
                    }
                }
            })
            .collect();

        let incident_docs: Vec<Document> = mongo
            .db
            .collection::<Document>("incidents")
            .find(doc! {})
            .sort(doc! { "timestamp": -1 })
            .limit(MAX_INCIDENTS as i64)
            .await?
            .try_collect()
            .await?;

        let incidents: Vec<Incident> = incident_docs
            .into_iter()
            .filter_map(|mut document| {
                if !document.contains_key("id") {
                    if let Some(key) = document.remove("_key") {
                        document.insert("id", key);
                    }
                }
                match mongodb::bson::from_document::<Incident>(document) {
                    Ok(value) => Some(value),
                    Err(err) => {
                        tracing::warn!("store: skipping unreadable incident: {err}");
                        None
                    }
                }
            })
            .collect();

        // History is read per account on demand: loading every user's rows at
        // startup would grow with the user base, and no request needs them all.
        let mut inner = self.inner.write().await;
        for ban in bans {
            inner.bans.insert(ban_key(&ban.kind, &ban.value), ban);
        }
        for warning in warnings {
            inner
                .warnings
                .insert(ban_key(&warning.kind, &warning.value), warning);
        }
        inner.notifications = notifications;
        inner.incidents = incidents;

        tracing::info!(
            "store: loaded {} bans, {} warnings, {} notifications, {} incidents",
            inner.bans.len(),
            inner.warnings.len(),
            inner.notifications.len(),
            inner.incidents.len()
        );

        Ok(())
    }
}

use futures_util::TryStreamExt;

async fn connect_mongo(uri: &str) -> Result<Mongo, mongodb::error::Error> {
    let client = Client::with_uri_str(uri).await?;
    let db = match client.default_database() {
        Some(db) => db,
        None => client.database("translator"),
    };
    // Probe the connection so a bad URI fails at startup, not on first write.
    db.run_command(doc! { "ping": 1 }).await?;
    Ok(Mongo { db })
}
