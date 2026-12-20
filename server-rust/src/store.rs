use std::collections::{HashMap, HashSet, VecDeque};
use std::sync::Arc;

use chrono::{DateTime, Datelike, Utc};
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
/// Upper bound for the admin account list. The admin screen is a review tool,
/// not an export: 500 rows is far more than one screen and keeps the response
/// small even when the store has seen thousands of devices.
pub const MAX_ADMIN_USERS: usize = 500;
/// The admin chart shows a fortnight; both series are zero-filled so the client
/// can draw a line without inventing missing days.
pub const ADMIN_SERIES_DAYS: i64 = 14;
/// Token accounting is in-memory only and bounded: a month of heavy use is
/// roughly this many calls, and the dashboard never reads more than 14 days.
/// Older rows are dropped oldest-first rather than growing the process.
pub const MAX_USAGE_RECORDS: usize = 50_000;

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

/// What one successful translation used, as reported by the provider.
///
/// Tokens are factual: they come from the provider's `usage` block. `cost_usd`
/// is an estimate priced from operator-configured rates, and is `0.0` when no
/// rate is configured (or the provider sent no usage).
///
/// Kept in the in-memory ring only. Usage resets on restart and is not written
/// to MongoDB: the numbers describe recent traffic on this process, and a
/// growing collection would duplicate what the provider dashboard already has.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UsageRecord {
    pub email: String,
    pub device_id: String,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub total_tokens: u64,
    pub cost_usd: f64,
    pub timestamp: String,
}

/// Sums one account's (or the whole store's) usage.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
struct UsageTotals {
    input_tokens: u64,
    output_tokens: u64,
    total_tokens: u64,
    cost_usd: f64,
}

impl UsageTotals {
    fn add(&mut self, record: &UsageRecord) {
        self.input_tokens += record.input_tokens;
        self.output_tokens += record.output_tokens;
        self.total_tokens += record.total_tokens;
        self.cost_usd += record.cost_usd;
    }
}

/// One row of the admin account list.
///
/// The server has no user table: an account exists because the store has seen
/// it in history, an incident, a notification or a ban. Rows are keyed by email
/// (or by device id when an incident has no verified email), which is why the
/// same person's activity from several sources lands on one line.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct AdminUser {
    /// Empty for a device-only identity (an incident before sign-in).
    pub email: String,
    #[serde(default)]
    pub device_id: String,
    /// Device model when an incident reported one, else the email or device id.
    #[serde(default)]
    pub name: String,
    /// The provider's profile picture, empty when none was ever seen. Google
    /// sends it with every verified ID token, so it is captured on any request
    /// and kept out of the token itself.
    #[serde(default)]
    pub avatar: String,
    /// RFC 3339 timestamp of the newest activity the store holds. Empty when no
    /// source carried a timestamp.
    #[serde(default)]
    pub last_seen: String,
    #[serde(default)]
    pub translations: u64,
    #[serde(default)]
    pub incidents: u64,
    /// Provider-reported tokens for this account, zero when unknown.
    #[serde(default)]
    pub input_tokens: u64,
    #[serde(default)]
    pub output_tokens: u64,
    /// Estimated USD; 0.0 when no price is configured or no usage was reported.
    #[serde(default)]
    pub cost_usd: f64,
    #[serde(default)]
    pub is_banned: bool,
    #[serde(default)]
    pub is_admin: bool,
}

/// One day of the admin chart.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct DailyActivity {
    /// `YYYY-MM-DD`, UTC.
    pub date: String,
    #[serde(default)]
    pub translations: u64,
    #[serde(default)]
    pub incidents: u64,
    #[serde(default)]
    pub input_tokens: u64,
    #[serde(default)]
    pub output_tokens: u64,
    #[serde(default)]
    pub cost_usd: f64,
}

/// Totals for the admin dashboard.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct AdminStats {
    /// Distinct accounts/devices derived from stored activity.
    pub users: u64,
    pub translations: u64,
    pub incidents: u64,
    pub active_bans: u64,
    pub notifications: u64,
    /// Provider-reported tokens across the retained usage ring.
    #[serde(default)]
    pub input_tokens: u64,
    #[serde(default)]
    pub output_tokens: u64,
    #[serde(default)]
    pub total_tokens: u64,
    /// Estimated USD; 0.0 when no rate is configured or no usage was reported.
    #[serde(default)]
    pub cost_usd: f64,
    pub generated_at: String,
    /// Last 14 days, oldest first, zero-filled.
    pub series: Vec<DailyActivity>,
}

/// One column of the usage chart: a stretch of time and what was spent in it.
#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct UsageBucket {
    /// `2026-12-20T14:00`, `2026-12-20` or `2026-12`, depending on the bucket.
    pub label: String,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub total_tokens: u64,
    pub cost_usd: f64,
    pub translations: u64,
}

/// A zero-filled window of usage, oldest first, plus its totals.
#[derive(Debug, Clone, Serialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct UsageSeries {
    pub bucket: String,
    pub series: Vec<UsageBucket>,
    pub input_tokens: u64,
    pub output_tokens: u64,
    pub total_tokens: u64,
    pub cost_usd: f64,
    pub translations: u64,
}

/// Mutable accumulator used while deriving [`AdminUser`] rows.
struct UserRow {
    email: String,
    device_id: String,
    name: String,
    avatar: String,
    last_seen: String,
    translations: u64,
    incidents: u64,
}

#[derive(Default)]
struct Inner {
    /// Per-account history, newest first, capped so memory stays bounded.
    history: HashMap<String, Vec<HistoryEntry>>,
    bans: HashMap<String, Ban>,
    warnings: HashMap<String, Warning>,
    notifications: Vec<Notification>,
    incidents: Vec<Incident>,
    /// Successful translations, newest last. Bounded ring, in-memory only.
    usage: VecDeque<UsageRecord>,
    /// Apple `sub` → account identity (an email, or `apple:<sub>` when Apple
    /// withholds the address). Apple sends no email on repeat sign-ins, so the
    /// first verified address has to be remembered or the account would split.
    apple_identities: HashMap<String, String>,
    /// Lowercase email → the provider profile last seen for it. Google ships
    /// the picture only inside the ID token, so it has to be kept here to be
    /// shown later, when no token is at hand.
    profiles: HashMap<String, Profile>,
}

/// A provider profile as last reported. Only what the admin list and the
/// account row need: a display name and a picture URL.
#[derive(Debug, Clone, Default)]
pub struct Profile {
    pub name: String,
    pub avatar: String,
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

/// Parses the timestamp formats the store and the client actually write:
/// RFC 3339 (`...Z`, `...+03:00`) and a bare `YYYY-MM-DDTHH:MM:SS` without a
/// zone, which MongoDB imports from the Node era contain.
fn parse_timestamp(raw: &str) -> Option<DateTime<Utc>> {
    let raw = raw.trim();
    if raw.is_empty() {
        return None;
    }
    if let Ok(when) = DateTime::parse_from_rfc3339(raw) {
        return Some(when.with_timezone(&Utc));
    }
    chrono::NaiveDateTime::parse_from_str(raw, "%Y-%m-%dT%H:%M:%S%.f")
        .ok()
        .map(|naive| naive.and_utc())
}

fn email_key(email: &str) -> String {
    format!("email:{}", email.trim().to_lowercase())
}

fn device_key(device_id: &str) -> String {
    format!("device:{}", device_id.trim())
}

/// Keeps the newest timestamp on a row, tolerating unparseable values without
/// letting them win over a real one.
fn touch(row: &mut UserRow, at: &str) {
    let at = at.trim();
    if at.is_empty() {
        return;
    }
    let newer = match (parse_timestamp(&row.last_seen), parse_timestamp(at)) {
        (Some(current), Some(candidate)) => candidate > current,
        (None, Some(_)) => true,
        (Some(_), None) => false,
        (None, None) => row.last_seen.is_empty() || at > row.last_seen.as_str(),
    };
    if newer {
        row.last_seen = at.to_string();
    }
}

fn row_for<'a>(
    rows: &'a mut HashMap<String, UserRow>,
    key: String,
    email: &str,
    device_id: &str,
) -> &'a mut UserRow {
    rows.entry(key).or_insert_with(|| UserRow {
        email: email.trim().to_string(),
        device_id: device_id.trim().to_string(),
        name: String::new(),
        avatar: String::new(),
        last_seen: String::new(),
        translations: 0,
        incidents: 0,
    })
}

/// Usage totals keyed by the same lowercase email key rows use. Records with no
/// email (none today, but the ring accepts them) cannot be attributed to an
/// account and are only counted in the dashboard totals.
fn usage_by_email(inner: &Inner) -> HashMap<String, UsageTotals> {
    let mut totals: HashMap<String, UsageTotals> = HashMap::new();
    for record in &inner.usage {
        if record.email.trim().is_empty() {
            continue;
        }
        totals
            .entry(email_key(&record.email))
            .or_default()
            .add(record);
    }
    totals
}

/// Derives account rows from everything the store already holds.
///
/// Read-only: it walks history, usage, incidents, notifications and bans under
/// one read lock and never writes anything back. Ban-only identities are
/// included so an operator can see and lift a ban that was added before any
/// activity was recorded; IP bans are counted in `admin_stats` but have no row
/// because the row shape has no IP column.
fn collect_rows(inner: &Inner) -> HashMap<String, UserRow> {
    let mut rows: HashMap<String, UserRow> = HashMap::new();

    // History: the only source that can count translations. One account may
    // have rows on several devices but history is stored per email, so the row
    // starts without a device id and an incident can fill it in.
    for (email, entries) in &inner.history {
        if email.trim().is_empty() {
            continue;
        }
        let row = row_for(&mut rows, email_key(email), email, "");
        row.translations += entries.len() as u64;
        for entry in entries {
            touch(row, &entry.created_at);
        }
    }

    // Usage carries the verified email even when the client has not synced
    // history yet, so an account that translated gets a row immediately. Rows
    // are still keyed by email, never by device: usage is billed to an account.
    for record in &inner.usage {
        if record.email.trim().is_empty() {
            continue;
        }
        let row = row_for(
            &mut rows,
            email_key(&record.email),
            &record.email,
            &record.device_id,
        );
        if row.device_id.is_empty() && !record.device_id.trim().is_empty() {
            row.device_id = record.device_id.trim().to_string();
        }
        touch(row, &record.timestamp);
    }

    // Incidents carry the strongest identity: verified email plus device model.
    for incident in &inner.incidents {
        let (key, email, device) = if !incident.user.trim().is_empty() {
            (
                email_key(&incident.user),
                incident.user.as_str(),
                incident.device_id.as_str(),
            )
        } else if !incident.device_id.trim().is_empty() {
            (
                device_key(&incident.device_id),
                "",
                incident.device_id.as_str(),
            )
        } else {
            // Nothing identifies the caller; do not invent a row.
            continue;
        };

        let row = row_for(&mut rows, key, email, device);
        row.incidents += 1;
        if row.device_id.is_empty() && !device.trim().is_empty() {
            row.device_id = device.trim().to_string();
        }
        if row.name.is_empty() && !incident.device_model.trim().is_empty() {
            row.name = incident.device_model.trim().to_string();
        }
        touch(row, &incident.timestamp);
    }

    for notification in &inner.notifications {
        if let Some(email) = notification
            .target_email
            .as_deref()
            .filter(|e| !e.trim().is_empty())
        {
            let row = row_for(&mut rows, email_key(email), email, "");
            touch(row, &notification.created_at);
        }
        if let Some(device) = notification
            .target_device_id
            .as_deref()
            .filter(|d| !d.trim().is_empty())
        {
            // Prefer an existing email row that already knows this device, so
            // a device-targeted message does not create a duplicate identity.
            let existing_key = rows
                .iter()
                .find(|(_, row)| row.device_id == device.trim())
                .map(|(key, _)| key.clone());
            match existing_key {
                Some(key) => {
                    if let Some(row) = rows.get_mut(&key) {
                        touch(row, &notification.created_at);
                    }
                }
                None => {
                    let row = row_for(&mut rows, device_key(device), "", device);
                    touch(row, &notification.created_at);
                }
            }
        }
        if !notification.sent_by.trim().is_empty() {
            // Admins are accounts too; `sentBy` is the only trace of an account
            // that never translated from its own device.
            let row = row_for(
                &mut rows,
                email_key(&notification.sent_by),
                &notification.sent_by,
                "",
            );
            touch(row, &notification.created_at);
        }
    }

    // Bans can outlive the activity that caused them, so they create rows too.
    for ban in inner.bans.values().filter(|ban| ban.is_active()) {
        match ban.kind.as_str() {
            "user" if !ban.value.trim().is_empty() => {
                let key = email_key(&ban.value);
                if !rows.contains_key(&key) {
                    let row = row_for(&mut rows, key, &ban.value, "");
                    touch(row, &ban.banned_at);
                }
            }
            "device"
                if !ban.value.trim().is_empty()
                    && !rows
                        .values()
                        .any(|row| row.device_id == ban.value.trim()) =>
            {
                let row = row_for(&mut rows, device_key(&ban.value), "", &ban.value);
                touch(row, &ban.banned_at);
            }
            _ => {}
        }
    }

    rows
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

    // ── Apple identities ────────────────────────────────────────────────────

    /// The account identity already stored for an Apple `sub`, if any.
    ///
    /// `None` on the first sign-in, and on every sign-in where Apple withheld
    /// the address. The caller then picks the synthetic `apple:<sub>` identity
    /// and stores it, so the next email-less sign-in lands on the same account.
    pub async fn apple_identity(&self, sub: &str) -> Option<String> {
        self.inner.read().await.apple_identities.get(sub).cloned()
    }

    /// Writes the mapping through to MongoDB (collection `apple_identities`)
    /// so it survives a restart. Re-signing in with the same address is a
    /// replace, not a second row.
    pub async fn remember_apple_identity(&self, sub: &str, identity: &str) {
        {
            let mut inner = self.inner.write().await;
            inner
                .apple_identities
                .insert(sub.to_string(), identity.to_string());
        }
        if let Some(mongo) = &self.mongo {
            let document = doc! {
                "_key": sub,
                "sub": sub,
                "identity": identity,
                "updatedAt": now_iso(),
            };
            if let Err(err) = mongo
                .db
                .collection::<Document>("apple_identities")
                .replace_one(doc! { "_key": sub }, document)
                .upsert(true)
                .await
            {
                tracing::error!("store: apple identity persist failed: {err}");
            }
        }
    }

    /// Remembers the provider profile for an account. Called from the auth
    /// middleware, so the picture from a Google ID token survives the request
    /// that carried it. Unchanged profiles return before touching MongoDB.
    pub async fn touch_profile(&self, email: &str, name: &str, avatar: &str) {
        let email = email.trim();
        if email.is_empty() || (name.trim().is_empty() && avatar.trim().is_empty()) {
            return;
        }
        let key = email_key(email);
        let profile = Profile {
            name: name.trim().to_string(),
            avatar: avatar.trim().to_string(),
        };
        {
            let mut inner = self.inner.write().await;
            match inner.profiles.get(&key) {
                Some(existing)
                    if existing.avatar == profile.avatar && existing.name == profile.name =>
                {
                    return;
                }
                _ => {}
            }
            inner.profiles.insert(key.clone(), profile.clone());
        }
        if let Some(mongo) = &self.mongo {
            let document = doc! {
                "_key": &key,
                "email": email,
                "name": &profile.name,
                "avatar": &profile.avatar,
                "updatedAt": now_iso(),
            };
            if let Err(err) = mongo
                .db
                .collection::<Document>("profiles")
                .replace_one(doc! { "_key": &key }, document)
                .upsert(true)
                .await
            {
                tracing::error!("store: profile persist failed: {err}");
            }
        }
    }

    /// The provider profile last seen for an account, if any.
    pub async fn profile(&self, email: &str) -> Option<Profile> {
        let key = email_key(email);
        self.inner.read().await.profiles.get(&key).cloned()
    }

    // ── Usage accounting ────────────────────────────────────────────────────

    /// Appends one successful translation to the bounded usage ring.
    ///
    /// Deliberately memory-only and under the same store lock as everything
    /// else: no new MongoDB collection, no write amplification on the hot path.
    /// The oldest record is dropped past [`MAX_USAGE_RECORDS`].
    pub async fn record_usage(&self, record: UsageRecord) {
        let mut inner = self.inner.write().await;
        inner.usage.push_back(record);
        while inner.usage.len() > MAX_USAGE_RECORDS {
            inner.usage.pop_front();
        }
    }

    /// Number of retained usage records. Exposed for health/debugging and tests.
    pub async fn usage_count(&self) -> usize {
        self.inner.read().await.usage.len()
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
            "usageRecords": inner.usage.len(),
            "appleIdentities": inner.apple_identities.len(),
            "profiles": inner.profiles.len(),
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

    /// True when `email`/`device_id` may see `notification`: a nil target is
    /// global, a set target must match the caller's verified identity.
    /// Shared by list, single delete and bulk delete so the three cannot drift.
    pub fn notification_visible_to(
        notification: &Notification,
        email: &str,
        device_id: &str,
    ) -> bool {
        let email_ok = notification
            .target_email
            .as_deref()
            .map(|target| target == email)
            .unwrap_or(true);
        let device_ok = notification
            .target_device_id
            .as_deref()
            .map(|target| target == device_id)
            .unwrap_or(true);
        email_ok && device_ok
    }

    /// Raw notifications visible to a given user, annotated with `isRead`.
    pub async fn notifications_for(&self, email: &str, device_id: &str) -> Vec<serde_json::Value> {
        let inner = self.inner.read().await;
        inner
            .notifications
            .iter()
            .filter(|n| Self::notification_visible_to(n, email, device_id))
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

    /// Whether one notification exists and is visible to the caller.
    pub async fn notification_visible(&self, id: &str, email: &str, device_id: &str) -> bool {
        let inner = self.inner.read().await;
        inner
            .notifications
            .iter()
            .find(|n| n.id == id)
            .map(|n| Self::notification_visible_to(n, email, device_id))
            .unwrap_or(false)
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

    /// Removes one notification. Returns whether it existed, so the route can
    /// report `deleted: 1` instead of a bare success.
    pub async fn delete_notification(&self, id: &str) -> bool {
        let removed = {
            let mut inner = self.inner.write().await;
            let before = inner.notifications.len();
            inner.notifications.retain(|n| n.id != id);
            inner.notifications.len() != before
        };
        if let Some(mongo) = &self.mongo {
            let _ = mongo
                .db
                .collection::<Document>("notifications")
                .delete_one(doc! { "_key": id })
                .await;
        }
        removed
    }

    /// Deletes the notifications the caller may see.
    ///
    /// `ids = None` means "everything visible" (the inbox's delete-all);
    /// `Some(ids)` deletes only the visible subset of that selection, so a
    /// request naming somebody else's notification removes nothing it should
    /// not. Admins may delete any notification, matching the old behaviour.
    /// Returns the number actually removed.
    pub async fn delete_visible_notifications(
        &self,
        ids: Option<&[String]>,
        email: &str,
        device_id: &str,
        is_admin: bool,
    ) -> u64 {
        let removed: Vec<String> = {
            let mut inner = self.inner.write().await;
            let mut removed = Vec::new();
            inner.notifications.retain(|notification| {
                let selected = match ids {
                    None => true,
                    Some(ids) => ids.iter().any(|id| id == &notification.id),
                };
                let visible = is_admin
                    || Self::notification_visible_to(notification, email, device_id);
                if selected && visible {
                    removed.push(notification.id.clone());
                    false
                } else {
                    true
                }
            });
            removed
        };

        if let Some(mongo) = &self.mongo {
            if !removed.is_empty() {
                let _ = mongo
                    .db
                    .collection::<Document>("notifications")
                    .delete_many(doc! { "_key": { "$in": &removed } })
                    .await;
            }
        }

        removed.len() as u64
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

    /// Removes an incident for good. The operator explicitly asked for this,
    /// unlike `dismiss_incident`, which keeps the evidence.
    pub async fn delete_incident(&self, id: &str) -> bool {
        let removed = {
            let mut inner = self.inner.write().await;
            let before = inner.incidents.len();
            inner.incidents.retain(|incident| incident.id != id);
            inner.incidents.len() != before
        };
        if removed {
            if let Some(mongo) = &self.mongo {
                let _ = mongo
                    .db
                    .collection::<Document>("incidents")
                    .delete_one(doc! { "_key": id })
                    .await;
            }
        }
        removed
    }

    /// Removes the selected incidents in one pass and returns how many were
    /// actually present.
    pub async fn delete_incidents(&self, ids: &[String]) -> usize {
        if ids.is_empty() {
            return 0;
        }
        let wanted: std::collections::HashSet<&str> = ids.iter().map(String::as_str).collect();
        let removed = {
            let mut inner = self.inner.write().await;
            let before = inner.incidents.len();
            inner
                .incidents
                .retain(|incident| !wanted.contains(incident.id.as_str()));
            before - inner.incidents.len()
        };
        if removed > 0 {
            if let Some(mongo) = &self.mongo {
                let keys: Vec<&str> = ids.iter().map(String::as_str).collect();
                let _ = mongo
                    .db
                    .collection::<Document>("incidents")
                    .delete_many(doc! { "_key": { "$in": keys } })
                    .await;
            }
        }
        removed
    }

    /// Clears the incident log. Returns how many rows were removed.
    pub async fn clear_incidents(&self) -> usize {
        let removed = {
            let mut inner = self.inner.write().await;
            let count = inner.incidents.len();
            inner.incidents.clear();
            count
        };
        if removed > 0 {
            if let Some(mongo) = &self.mongo {
                let _ = mongo
                    .db
                    .collection::<Document>("incidents")
                    .delete_many(doc! {})
                    .await;
            }
        }
        removed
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

    // ── Admin read models ───────────────────────────────────────────────────

    /// Accounts and devices the store has seen, newest activity first.
    ///
    /// `query` is a case-insensitive substring over email, device id and the
    /// display name (device model). `cap` bounds the response; pass
    /// [`MAX_ADMIN_USERS`] from the route.
    pub async fn admin_users<F>(&self, query: Option<&str>, cap: usize, is_admin: F) -> Vec<AdminUser>
    where
        F: Fn(&str) -> bool,
    {
        let inner = self.inner.read().await;
        let mut rows = collect_rows(&inner);
        let usage_by_user = usage_by_email(&inner);

        // Names and pictures come from the auth middleware, not from history:
        // a row that has activity gets the face the provider reported.
        for (key, profile) in &inner.profiles {
            if let Some(row) = rows.get_mut(key) {
                if !profile.avatar.is_empty() {
                    row.avatar = profile.avatar.clone();
                }
                if row.name.is_empty() && !profile.name.is_empty() {
                    row.name = profile.name.clone();
                }
            }
        }

        // Active bans, evaluated the same way the translator evaluates them.
        let mut banned_emails: HashSet<String> = HashSet::new();
        let mut banned_devices: HashSet<String> = HashSet::new();
        for ban in inner.bans.values().filter(|ban| ban.is_active()) {
            match ban.kind.as_str() {
                "user" => {
                    banned_emails.insert(ban.value.trim().to_lowercase());
                }
                "device" => {
                    banned_devices.insert(ban.value.trim().to_string());
                }
                _ => {}
            }
        }

        let needle = query
            .map(|value| value.trim().to_lowercase())
            .filter(|value| !value.is_empty());

        let mut users: Vec<AdminUser> = rows
            .into_values()
            .filter(|row| !row.email.is_empty() || !row.device_id.is_empty())
            .filter(|row| match &needle {
                None => true,
                Some(needle) => {
                    row.email.to_lowercase().contains(needle)
                        || row.device_id.to_lowercase().contains(needle)
                        || row.name.to_lowercase().contains(needle)
                }
            })
            .map(|row| {
                let is_banned = (!row.email.is_empty()
                    && banned_emails.contains(&row.email.to_lowercase()))
                    || (!row.device_id.is_empty() && banned_devices.contains(&row.device_id));
                let name = if !row.name.is_empty() {
                    row.name.clone()
                } else if !row.email.is_empty() {
                    row.email.clone()
                } else {
                    row.device_id.clone()
                };
                // Device-only identities never produced usage: usage rows are
                // keyed by email, so they show zeros rather than a guess.
                let usage = if row.email.is_empty() {
                    UsageTotals::default()
                } else {
                    usage_by_user
                        .get(&email_key(&row.email))
                        .copied()
                        .unwrap_or_default()
                };
                AdminUser {
                    is_admin: !row.email.is_empty() && is_admin(&row.email),
                    email: row.email,
                    device_id: row.device_id,
                    name,
                    avatar: row.avatar,
                    last_seen: row.last_seen,
                    translations: row.translations,
                    incidents: row.incidents,
                    input_tokens: usage.input_tokens,
                    output_tokens: usage.output_tokens,
                    cost_usd: usage.cost_usd,
                    is_banned,
                }
            })
            .collect();

        // Newest first. Unparseable timestamps sort after real ones; the email
        // tiebreak keeps the order stable between identical timestamps.
        users.sort_by(|left, right| {
            let ordering = match (
                parse_timestamp(&left.last_seen),
                parse_timestamp(&right.last_seen),
            ) {
                (Some(a), Some(b)) => b.cmp(&a),
                (Some(_), None) => std::cmp::Ordering::Less,
                (None, Some(_)) => std::cmp::Ordering::Greater,
                (None, None) => right.last_seen.cmp(&left.last_seen),
            };
            ordering.then_with(|| left.email.cmp(&right.email))
        });
        users.truncate(cap);
        users
    }

    /// Store-derived totals for the admin dashboard.
    /// Usage grouped by hour, day or month, zero-filled across the window and
    /// optionally narrowed to one account.
    ///
    /// The ring is memory-only and holds the most recent translations, so this
    /// answers "what has been happening" rather than "what will I be billed".
    pub async fn usage_series(
        &self,
        bucket: &str,
        limit: usize,
        email: Option<&str>,
        anchor: Option<chrono::NaiveDate>,
    ) -> UsageSeries {
        let inner = self.inner.read().await;
        let now = Utc::now();
        let bucket = match bucket {
            "hour" | "month" => bucket,
            _ => "day",
        };
        let email = email.map(|value| value.trim().to_lowercase()).filter(|value| !value.is_empty());

        // With an anchor the window is a calendar unit — a day of hours, a month
        // of days, a year of months — so an operator can look at the day a bill
        // arrived instead of only at the last N of anything.
        let (labels, format): (Vec<String>, &str) = match (bucket, anchor) {
            ("hour", Some(day)) => (
                (0..24)
                    .map(|hour| format!("{}T{:02}:00", day.format("%Y-%m-%d"), hour))
                    .collect(),
                "%Y-%m-%dT%H:00",
            ),
            ("hour", None) => (
                (0..limit)
                    .rev()
                    .map(|offset| {
                        (now - chrono::Duration::hours(offset as i64))
                            .format("%Y-%m-%dT%H:00")
                            .to_string()
                    })
                    .collect(),
                "%Y-%m-%dT%H:00",
            ),
            ("month", Some(day)) => (
                (0..12)
                    .map(|month| format!("{}-{:02}", day.format("%Y"), month + 1))
                    .collect(),
                "%Y-%m",
            ),
            ("month", None) => (
                (0..limit)
                    .rev()
                    .map(|offset| {
                        let months = (now.year() * 12 + now.month0() as i32) - offset as i32;
                        format!("{:04}-{:02}", months.div_euclid(12), months.rem_euclid(12) + 1)
                    })
                    .collect(),
                "%Y-%m",
            ),
            ("day", Some(day)) => {
                let first = day.with_day(1).unwrap_or(day);
                let length = if day.month() == 12 {
                    chrono::NaiveDate::from_ymd_opt(day.year() + 1, 1, 1)
                } else {
                    chrono::NaiveDate::from_ymd_opt(day.year(), day.month() + 1, 1)
                }
                .and_then(|next| (next - first).num_days().try_into().ok())
                .unwrap_or(28i64);
                (
                    (0..length)
                        .map(|offset| {
                            (first + chrono::Duration::days(offset))
                                .format("%Y-%m-%d")
                                .to_string()
                        })
                        .collect(),
                    "%Y-%m-%d",
                )
            }
            _ => (
                (0..limit)
                    .rev()
                    .map(|offset| {
                        (now - chrono::Duration::days(offset as i64))
                            .format("%Y-%m-%d")
                            .to_string()
                    })
                    .collect(),
                "%Y-%m-%d",
            ),
        };

        let mut columns: Vec<UsageBucket> = labels
            .iter()
            .map(|label| UsageBucket {
                label: label.clone(),
                input_tokens: 0,
                output_tokens: 0,
                total_tokens: 0,
                cost_usd: 0.0,
                translations: 0,
            })
            .collect();
        let index: HashMap<&str, usize> = labels
            .iter()
            .enumerate()
            .map(|(position, label)| (label.as_str(), position))
            .collect();

        for record in &inner.usage {
            if let Some(email) = &email {
                if record.email.trim().to_lowercase() != *email {
                    continue;
                }
            }
            let Some(when) = parse_timestamp(&record.timestamp) else {
                continue;
            };
            let label = when.format(format).to_string();
            let Some(&position) = index.get(label.as_str()) else {
                continue;
            };
            let column = &mut columns[position];
            column.input_tokens += record.input_tokens;
            column.output_tokens += record.output_tokens;
            column.total_tokens += record.total_tokens;
            column.cost_usd += record.cost_usd;
            column.translations += 1;
        }

        UsageSeries {
            bucket: bucket.to_string(),
            input_tokens: columns.iter().map(|column| column.input_tokens).sum(),
            output_tokens: columns.iter().map(|column| column.output_tokens).sum(),
            total_tokens: columns.iter().map(|column| column.total_tokens).sum(),
            cost_usd: columns.iter().map(|column| column.cost_usd).sum(),
            translations: columns.iter().map(|column| column.translations).sum(),
            series: columns,
        }
    }

    pub async fn admin_stats(&self) -> AdminStats {
        let inner = self.inner.read().await;
        let rows = collect_rows(&inner);

        let translations = inner
            .history
            .values()
            .map(|entries| entries.len() as u64)
            .sum::<u64>();
        let incidents = inner.incidents.len() as u64;
        let active_bans = inner
            .bans
            .values()
            .filter(|ban| ban.is_active())
            .count() as u64;

        let today = Utc::now().date_naive();
        let mut series: Vec<DailyActivity> = (0..ADMIN_SERIES_DAYS)
            .rev()
            .map(|offset| DailyActivity {
                date: (today - chrono::Duration::days(offset))
                    .format("%Y-%m-%d")
                    .to_string(),
                translations: 0,
                incidents: 0,
                input_tokens: 0,
                output_tokens: 0,
                cost_usd: 0.0,
            })
            .collect();
        let index: HashMap<String, usize> = series
            .iter()
            .enumerate()
            .map(|(position, day)| (day.date.clone(), position))
            .collect();

        let bucket = |timestamp: &str| -> Option<usize> {
            let parsed = parse_timestamp(timestamp)?;
            index.get(&parsed.format("%Y-%m-%d").to_string()).copied()
        };

        for entries in inner.history.values() {
            for entry in entries {
                if let Some(position) = bucket(&entry.created_at) {
                    series[position].translations += 1;
                }
            }
        }
        for incident in &inner.incidents {
            if let Some(position) = bucket(&incident.timestamp) {
                series[position].incidents += 1;
            }
        }

        // Usage totals come from the retained ring, not from history: a
        // translation is billed once even if the client never saves it.
        let mut usage = UsageTotals::default();
        for record in &inner.usage {
            usage.add(record);
            if let Some(position) = bucket(&record.timestamp) {
                series[position].input_tokens += record.input_tokens;
                series[position].output_tokens += record.output_tokens;
                series[position].cost_usd += record.cost_usd;
            }
        }

        AdminStats {
            users: rows
                .values()
                .filter(|row| !row.email.is_empty() || !row.device_id.is_empty())
                .count() as u64,
            translations,
            incidents,
            active_bans,
            notifications: inner.notifications.len() as u64,
            input_tokens: usage.input_tokens,
            output_tokens: usage.output_tokens,
            total_tokens: usage.total_tokens,
            cost_usd: usage.cost_usd,
            generated_at: now_iso(),
            series,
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
        let identity_docs: Vec<Document> = mongo
            .db
            .collection::<Document>("apple_identities")
            .find(doc! {})
            .await?
            .try_collect()
            .await?;

        let profile_docs: Vec<Document> = mongo
            .db
            .collection::<Document>("profiles")
            .find(doc! {})
            .await?
            .try_collect()
            .await?;

        // Tolerant on purpose: one malformed row must not stop bans and
        // notifications from coming back after a restart.
        let apple_identities: Vec<(String, String)> = identity_docs
            .into_iter()
            .filter_map(|document| {
                let sub = document
                    .get_str("sub")
                    .ok()
                    .or_else(|| document.get_str("_key").ok())?
                    .to_string();
                let identity = document.get_str("identity").ok()?.to_string();
                if sub.is_empty() || identity.is_empty() {
                    return None;
                }
                Some((sub, identity))
            })
            .collect();

        let profiles: Vec<(String, Profile)> = profile_docs
            .into_iter()
            .filter_map(|document| {
                let key = document
                    .get_str("_key")
                    .ok()
                    .or_else(|| document.get_str("email").ok())?
                    .to_lowercase();
                if key.is_empty() {
                    return None;
                }
                Some((
                    key,
                    Profile {
                        name: document.get_str("name").unwrap_or_default().to_string(),
                        avatar: document.get_str("avatar").unwrap_or_default().to_string(),
                    },
                ))
            })
            .collect();

        let mut inner = self.inner.write().await;
        for ban in bans {
            inner.bans.insert(ban_key(&ban.kind, &ban.value), ban);
        }
        for warning in warnings {
            inner
                .warnings
                .insert(ban_key(&warning.kind, &warning.value), warning);
        }
        for (sub, identity) in apple_identities {
            inner.apple_identities.insert(sub, identity);
        }
        for (key, profile) in profiles {
            inner.profiles.insert(key, profile);
        }
        inner.notifications = notifications;
        inner.incidents = incidents;

        tracing::info!(
            "store: loaded {} bans, {} warnings, {} notifications, {} incidents, {} apple identities, {} profiles",
            inner.bans.len(),
            inner.warnings.len(),
            inner.notifications.len(),
            inner.incidents.len(),
            inner.apple_identities.len(),
            inner.profiles.len()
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

#[cfg(test)]
mod tests {
    use super::*;

    fn config() -> Config {
        Config {
            port: 0,
            is_dev: false,
            bypass_auth: true,
            admin_emails: vec!["admin@example.com".to_string()],
            allowed_origins: vec![],
            google_client_id: None,
            apple_client_id: crate::config::DEFAULT_APPLE_CLIENT_ID.to_string(),
            session_secret: "store-test-secret".to_string(),
            session_secret_is_ephemeral: false,
            api_key: None,
            api_url: "http://127.0.0.1:9/chat/completions".to_string(),
            model: "test".to_string(),
            media_model: "test".to_string(),
            reasoning_effort: "none",
            mongo_uri: None,
            input_usd_per_mtok: 0.0,
            output_usd_per_mtok: 0.0,
        }
    }

    fn history(id: &str, created_at: &str) -> HistoryEntry {
        HistoryEntry {
            id: id.to_string(),
            source_text: "s".to_string(),
            translated_text: "t".to_string(),
            source_lang: "ru".to_string(),
            target_lang: "en".to_string(),
            user_context: String::new(),
            created_at: created_at.to_string(),
        }
    }

    fn incident(user: &str, device: &str, at: &str, model: &str) -> Incident {
        Incident {
            id: new_id(),
            timestamp: at.to_string(),
            user: user.to_string(),
            device_id: device.to_string(),
            ip: "127.0.0.1".to_string(),
            snippet: "x".to_string(),
            pattern: "p".to_string(),
            severity: "low".to_string(),
            device_model: model.to_string(),
            os_version: String::new(),
            app_version: String::new(),
            score: 0,
            family: "unknown".to_string(),
            dismissed: false,
        }
    }

    fn notification(id: &str, email: Option<&str>, device: Option<&str>, at: &str) -> Notification {
        Notification {
            id: id.to_string(),
            title: "t".to_string(),
            body: "b".to_string(),
            target_email: email.map(|e| e.to_string()),
            target_device_id: device.map(|d| d.to_string()),
            created_at: at.to_string(),
            read_by: Vec::new(),
            sent_by: String::new(),
        }
    }

    #[tokio::test]
    async fn a_verified_profile_supplies_the_face_and_the_name() {
        let store = Store::connect(&config()).await;
        // Activity is what puts an account in the list; the profile only
        // decorates the row.
        store
            .put_history("user@example.com", history("a", "2026-12-01T10:00:00.000Z"))
            .await;
        store
            .touch_profile(
                "User@Example.com",
                "Ada Lovelace",
                "https://lh3.googleusercontent.com/a/ada",
            )
            .await;

        let users = store.admin_users(None, MAX_ADMIN_USERS, |_| false).await;
        assert_eq!(users.len(), 1);
        assert_eq!(users[0].avatar, "https://lh3.googleusercontent.com/a/ada");
        assert_eq!(users[0].name, "Ada Lovelace");

        // A second report of the same profile is a no-op and must not disturb
        // the stored row.
        store
            .touch_profile(
                "user@example.com",
                "Ada Lovelace",
                "https://lh3.googleusercontent.com/a/ada",
            )
            .await;
        let again = store.admin_users(None, MAX_ADMIN_USERS, |_| false).await;
        assert_eq!(again[0].avatar, "https://lh3.googleusercontent.com/a/ada");
    }

    #[tokio::test]
    async fn usage_series_buckets_by_hour_and_account() {
        let store = Store::connect(&config()).await;
        let now = Utc::now();
        let at = |offset_hours: i64| {
            (now - chrono::Duration::hours(offset_hours))
                .format("%Y-%m-%dT%H:%M:%S.000Z")
                .to_string()
        };
        for (email, hours, tokens) in [
            ("ada@example.com", 0i64, 100u64),
            ("ada@example.com", 1, 50),
            ("grace@example.com", 2, 30),
        ] {
            store
                .record_usage(UsageRecord {
                    email: email.to_string(),
                    device_id: "dev".to_string(),
                    input_tokens: tokens,
                    output_tokens: tokens / 2,
                    total_tokens: tokens + tokens / 2,
                    cost_usd: 0.0,
                    timestamp: at(hours),
                })
                .await;
        }

        let all = store.usage_series("hour", 4, None, None).await;
        assert_eq!(all.series.len(), 4);
        assert_eq!(all.translations, 3);
        assert_eq!(all.total_tokens, 270);

        let ada = store.usage_series("hour", 4, Some("ADA@example.com"), None).await;
        assert_eq!(ada.translations, 2);
        assert_eq!(ada.input_tokens, 150);

        // Months and days share the same aggregation.
        assert_eq!(store.usage_series("day", 7, None, None).await.translations, 3);
        assert_eq!(store.usage_series("month", 12, None, None).await.translations, 3);
    }

    #[tokio::test]
    async fn admin_users_merges_sources_into_one_row() {
        let store = Store::connect(&config()).await;
        store
            .put_history("user@example.com", history("a", "2026-12-01T10:00:00.000Z"))
            .await;
        store
            .put_history("user@example.com", history("b", "2026-12-05T10:00:00.000Z"))
            .await;
        store
            .add_incident(incident(
                "user@example.com",
                "dev-1",
                "2026-12-06T10:00:00.000Z",
                "Pixel 8",
            ))
            .await;
        store
            .add_ban(Ban {
                value: "user@example.com".to_string(),
                kind: "user".to_string(),
                reason: "spam".to_string(),
                warning_message: String::new(),
                banned_at: "2026-12-06T11:00:00.000Z".to_string(),
                banned_by: "admin@example.com".to_string(),
                expires_at: None,
            })
            .await;

        let users = store
            .admin_users(None, MAX_ADMIN_USERS, |email| email == "admin@example.com")
            .await;
        assert_eq!(users.len(), 1);
        let row = &users[0];
        assert_eq!(row.email, "user@example.com");
        assert_eq!(row.device_id, "dev-1");
        assert_eq!(row.name, "Pixel 8");
        assert_eq!(row.translations, 2);
        assert_eq!(row.incidents, 1);
        assert!(row.is_banned);
        assert!(!row.is_admin);
        assert_eq!(row.last_seen, "2026-12-06T10:00:00.000Z");

        // Filtering and the cap apply after derivation.
        assert_eq!(
            store
                .admin_users(Some("pixel"), MAX_ADMIN_USERS, |_| false)
                .await
                .len(),
            1
        );
        assert!(store
            .admin_users(Some("nobody"), MAX_ADMIN_USERS, |_| false)
            .await
            .is_empty());
        assert!(store
            .admin_users(None, 0, |_| false)
            .await
            .is_empty());
    }

    #[tokio::test]
    async fn admin_users_does_not_invent_rows_for_empty_identity() {
        let store = Store::connect(&config()).await;
        store.add_incident(incident("", "", "2026-12-06T10:00:00.000Z", "")).await;
        store
            .add_notification(notification("n1", None, None, "2026-12-06T10:00:00.000Z"))
            .await;

        assert!(store
            .admin_users(None, MAX_ADMIN_USERS, |_| false)
            .await
            .is_empty());
    }

    #[tokio::test]
    async fn admin_stats_counts_only_stored_data() {
        let store = Store::connect(&config()).await;
        let stats = store.admin_stats().await;
        assert_eq!(stats.users, 0);
        assert_eq!(stats.translations, 0);
        assert_eq!(stats.incidents, 0);
        assert_eq!(stats.active_bans, 0);
        assert_eq!(stats.notifications, 0);
        assert_eq!(stats.input_tokens, 0);
        assert_eq!(stats.output_tokens, 0);
        assert_eq!(stats.total_tokens, 0);
        assert_eq!(stats.cost_usd, 0.0);
        assert_eq!(stats.series.len(), ADMIN_SERIES_DAYS as usize);
        assert!(stats.series.iter().all(|day| day.translations == 0
            && day.incidents == 0
            && day.input_tokens == 0
            && day.output_tokens == 0
            && day.cost_usd == 0.0));

        let today = now_iso();
        store
            .put_history("user@example.com", history("a", &today))
            .await;
        store.add_incident(incident("user@example.com", "d", &today, "")).await;
        store
            .add_notification(notification("n1", Some("user@example.com"), None, &today))
            .await;
        store
            .add_ban(Ban {
                value: "user@example.com".to_string(),
                kind: "user".to_string(),
                reason: String::new(),
                warning_message: String::new(),
                banned_at: today.clone(),
                banned_by: String::new(),
                expires_at: None,
            })
            .await;
        store
            .add_ban(Ban {
                value: "old@example.com".to_string(),
                kind: "user".to_string(),
                reason: String::new(),
                warning_message: String::new(),
                banned_at: today.clone(),
                banned_by: String::new(),
                expires_at: Some("2020-01-01T00:00:00.000Z".to_string()),
            })
            .await;

        let stats = store.admin_stats().await;
        assert_eq!(stats.users, 1, "one identity has activity; the expired ban adds no row");
        assert_eq!(stats.translations, 1);
        assert_eq!(stats.incidents, 1);
        assert_eq!(stats.active_bans, 1);
        assert_eq!(stats.notifications, 1);
        let last = stats.series.last().unwrap();
        assert_eq!(last.translations, 1);
        assert_eq!(last.incidents, 1);
    }

    #[tokio::test]
    async fn deleting_only_sees_what_the_caller_may_see() {
        let store = Store::connect(&config()).await;
        store
            .add_notification(notification("global", None, None, "2026-12-06T10:00:00.000Z"))
            .await;
        store
            .add_notification(notification(
                "owner",
                Some("me@example.com"),
                None,
                "2026-12-06T10:00:00.000Z",
            ))
            .await;
        store
            .add_notification(notification(
                "device",
                None,
                Some("dev-1"),
                "2026-12-06T10:00:00.000Z",
            ))
            .await;
        store
            .add_notification(notification(
                "foreign",
                Some("other@example.com"),
                None,
                "2026-12-06T10:00:00.000Z",
            ))
            .await;

        // The owner may delete their own and the global one, not the foreign.
        let removed = store
            .delete_visible_notifications(
                Some(&["owner".to_string(), "foreign".to_string()]),
                "me@example.com",
                "dev-1",
                false,
            )
            .await;
        assert_eq!(removed, 1);
        let left = store.all_notifications().await;
        assert!(left.iter().any(|n| n.id == "foreign"));
        assert!(!left.iter().any(|n| n.id == "owner"));

        // Delete-all for a normal user keeps the foreign row.
        assert_eq!(
            store
                .delete_visible_notifications(None, "me@example.com", "dev-1", false)
                .await,
            2
        );
        assert_eq!(store.all_notifications().await.len(), 1);

        // Admins clear everything.
        assert_eq!(
            store
                .delete_visible_notifications(None, "admin@example.com", "d", true)
                .await,
            1
        );
        assert!(store.all_notifications().await.is_empty());
    }

    fn usage(email: &str, input: u64, output: u64, cost: f64, at: &str) -> UsageRecord {
        UsageRecord {
            email: email.to_string(),
            device_id: "dev-1".to_string(),
            input_tokens: input,
            output_tokens: output,
            total_tokens: input + output,
            cost_usd: cost,
            timestamp: at.to_string(),
        }
    }

    #[tokio::test]
    async fn usage_totals_series_and_per_user_aggregation() {
        let store = Store::connect(&config()).await;
        let today = now_iso();
        let yesterday = (Utc::now() - chrono::Duration::days(1))
            .to_rfc3339_opts(chrono::SecondsFormat::Millis, true);

        store
            .record_usage(usage("a@example.com", 100, 20, 0.001, &today))
            .await;
        store
            .record_usage(usage("a@example.com", 50, 5, 0.0005, &today))
            .await;
        store
            .record_usage(usage("b@example.com", 10, 2, 0.0001, &yesterday))
            .await;

        let stats = store.admin_stats().await;
        assert_eq!(stats.input_tokens, 160);
        assert_eq!(stats.output_tokens, 27);
        assert_eq!(stats.total_tokens, 187);
        assert!((stats.cost_usd - 0.0016).abs() < 1e-12);
        // Usage names real accounts even before history has been synced.
        assert_eq!(stats.users, 2);

        // Series: today holds a's two calls, yesterday holds b's one.
        let last = stats.series.last().unwrap();
        assert_eq!(last.input_tokens, 150);
        assert_eq!(last.output_tokens, 25);
        assert!((last.cost_usd - 0.0015).abs() < 1e-12);
        let penultimate = &stats.series[stats.series.len() - 2];
        assert_eq!(penultimate.input_tokens, 10);
        assert_eq!(penultimate.output_tokens, 2);
        assert_eq!(stats.series[0].input_tokens, 0, "old days stay zero-filled");

        let users = store.admin_users(None, MAX_ADMIN_USERS, |_| false).await;
        let a = users
            .iter()
            .find(|row| row.email == "a@example.com")
            .expect("account a");
        assert_eq!(a.input_tokens, 150);
        assert_eq!(a.output_tokens, 25);
        assert!((a.cost_usd - 0.0015).abs() < 1e-12);
        assert_eq!(a.device_id, "dev-1");
        let b = users
            .iter()
            .find(|row| row.email == "b@example.com")
            .expect("account b");
        assert_eq!(b.input_tokens, 10);
        assert_eq!(b.output_tokens, 2);
    }

    #[tokio::test]
    async fn usage_ring_keeps_the_newest_records_only() {
        let store = Store::connect(&config()).await;
        let at = now_iso();
        for _ in 0..MAX_USAGE_RECORDS + 5 {
            store
                .record_usage(usage("a@example.com", 1, 0, 0.0, &at))
                .await;
        }

        assert_eq!(store.usage_count().await, MAX_USAGE_RECORDS);
        // The oldest five fell off the front, so exactly the cap remains.
        assert_eq!(
            store.admin_stats().await.input_tokens,
            MAX_USAGE_RECORDS as u64
        );
    }
}
