use std::env;

/// Provider defaults for deploy.com (OpenAI-compatible endpoint).
pub const DEFAULT_API_BASE: &str = "https://api-cdn.deploy.com/api/v1";
pub const DEFAULT_MODEL: &str = "deepseek-ai/deepseek-v4.1-flash-1017";
pub const DEFAULT_MEDIA_MODEL: &str = "zai-org/glm-5.3-flash";
pub const DEFAULT_REASONING_EFFORT: &str = "none";

/// Bundle id of the iOS/macOS app. Apple puts it in the identity token's
/// `aud`, so it is the value the token must be minted for.
pub const DEFAULT_APPLE_CLIENT_ID: &str = "top.clearn.slowglot";

/// Runtime configuration, read once from the environment at startup.
///
/// The API starts even without a provider key; translation calls then fail with
/// a readable message instead of taking the server down.
#[derive(Debug, Clone)]
pub struct Config {
    pub port: u16,
    pub is_dev: bool,
    pub bypass_auth: bool,
    pub admin_emails: Vec<String>,
    pub allowed_origins: Vec<String>,
    pub google_client_id: Option<String>,
    /// Expected `aud` of an Apple identity token (the app's bundle id).
    pub apple_client_id: String,
    /// HS256 key for server-issued session tokens.
    ///
    /// Read from `SESSION_SECRET`. When it is unset a random key is generated
    /// at startup, which keeps the server working without shipping a shared
    /// development secret — at the cost of invalidating every session on
    /// restart (logged as a warning).
    pub session_secret: String,
    /// True when [`Config::session_secret`] was generated, not configured.
    pub session_secret_is_ephemeral: bool,
    pub api_key: Option<String>,
    /// Full chat-completions URL, e.g.
    /// `https://api-cdn.deploy.com/api/v1/chat/completions`.
    pub api_url: String,
    pub model: String,
    /// Reserved for image/video work; the translation path never uses it.
    pub media_model: String,
    pub reasoning_effort: &'static str,
    pub mongo_uri: Option<String>,
    /// USD per million input (prompt) tokens. `0.0` means "no price
    /// configured", which is why cost is reported as unknown instead of `0`.
    pub input_usd_per_mtok: f64,
    /// USD per million output (completion) tokens. `0.0` means unconfigured.
    pub output_usd_per_mtok: f64,
}

impl Config {
    pub fn from_env() -> Self {
        let node_env = env::var("NODE_ENV").unwrap_or_default();
        let is_dev = node_env == "development";
        let bypass_auth = env::var("BYPASS_AUTH")
            .map(|v| v == "true")
            .unwrap_or(false)
            || is_dev;

        let admin_emails = env::var("ADMIN_EMAILS")
            .unwrap_or_default()
            .split(',')
            .map(|e| e.trim().to_lowercase())
            .filter(|e| !e.is_empty())
            .collect();

        let allowed_origins = env::var("ALLOWED_ORIGINS")
            .unwrap_or_default()
            .split(',')
            .map(|o| o.trim().to_string())
            .filter(|o| !o.is_empty())
            .collect();

        let base = non_empty(env::var("DEPLOY_API_BASE").ok())
            .unwrap_or_else(|| DEFAULT_API_BASE.to_string());
        let api_url = format!("{}/chat/completions", base.trim_end_matches('/'));

        let (session_secret, session_secret_is_ephemeral) =
            match non_empty(env::var("SESSION_SECRET").ok()) {
                Some(secret) => (secret, false),
                None => (random_secret(), true),
            };

        Self {
            port: env::var("PORT")
                .ok()
                .and_then(|p| p.parse().ok())
                .unwrap_or(3214),
            is_dev,
            bypass_auth,
            admin_emails,
            allowed_origins,
            google_client_id: non_empty(env::var("GOOGLE_CLIENT_ID").ok()),
            apple_client_id: non_empty(env::var("APPLE_CLIENT_ID").ok())
                .unwrap_or_else(|| DEFAULT_APPLE_CLIENT_ID.to_string()),
            session_secret,
            session_secret_is_ephemeral,
            api_key: non_empty(env::var("DEPLOY_API_KEY").ok()),
            api_url,
            model: non_empty(env::var("DEPLOY_MODEL").ok())
                .unwrap_or_else(|| DEFAULT_MODEL.to_string()),
            media_model: non_empty(env::var("DEPLOY_MEDIA_MODEL").ok())
                .unwrap_or_else(|| DEFAULT_MEDIA_MODEL.to_string()),
            reasoning_effort: match env::var("DEPLOY_REASONING_EFFORT").as_deref() {
                Ok("high") => "high",
                Ok("low") => "low",
                Ok("medium") => "medium",
                _ => DEFAULT_REASONING_EFFORT,
            },
            mongo_uri: non_empty(env::var("MONGO_URI").ok()),
            // Prices are optional: token counts come from the provider and are
            // always factual, while money is an estimate at list prices. Without
            // rates the API omits `costUsd` rather than claiming a call was free.
            input_usd_per_mtok: price_from_env("DEPLOY_INPUT_USD_PER_MTOK"),
            output_usd_per_mtok: price_from_env("DEPLOY_OUTPUT_USD_PER_MTOK"),
        }
    }

    /// Estimated cost of one call, or `None` when no rate is configured.
    pub fn cost_usd(&self, input_tokens: u64, output_tokens: u64) -> Option<f64> {
        estimate_cost_usd(
            input_tokens,
            output_tokens,
            self.input_usd_per_mtok,
            self.output_usd_per_mtok,
        )
    }

    pub fn is_admin(&self, email: &str) -> bool {
        let email = email.to_lowercase();
        self.admin_emails.iter().any(|e| e == &email)
    }

    /// Mailbox advertised to clients that authenticate in bypass mode.
    pub fn bypass_email(&self) -> String {
        self.admin_emails
            .first()
            .cloned()
            .unwrap_or_else(|| "admin@example.com".to_string())
    }

    /// HMAC key for session tokens. Kept as bytes so no copy of the secret is
    /// made per request.
    pub fn session_key(&self) -> &[u8] {
        self.session_secret.as_bytes()
    }
}

fn non_empty(value: Option<String>) -> Option<String> {
    value.filter(|v| !v.trim().is_empty())
}

/// 32 random bytes, hex encoded.
///
/// `/dev/urandom` is the one entropy source every target this server runs on
/// already has (Linux container, macOS dev machine), so generating a session
/// key needs no extra crate. If it cannot be read the process still starts
/// with a value mixed from the clock and the pid: weak, but never a shared
/// hardcoded secret, and the startup warning still tells the operator to set
/// `SESSION_SECRET`.
fn random_secret() -> String {
    let mut bytes = [0u8; 32];

    #[cfg(unix)]
    {
        use std::io::Read;
        if let Ok(mut source) = std::fs::File::open("/dev/urandom") {
            if source.read_exact(&mut bytes).is_ok() {
                return hex(&bytes);
            }
        }
        tracing::warn!(
            "config: /dev/urandom unreadable, session secret falls back to clock entropy"
        );
    }

    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|elapsed| elapsed.as_nanos())
        .unwrap_or(0);
    let mut state = now ^ ((std::process::id() as u128) << 64);
    for slot in bytes.iter_mut() {
        state = state
            .wrapping_mul(6_364_136_223_846_793_005)
            .wrapping_add(1_442_695_040_888_963_407);
        *slot = (state >> 64) as u8;
    }
    hex(&bytes)
}

fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        out.push(DIGITS[(byte >> 4) as usize] as char);
        out.push(DIGITS[(byte & 0x0f) as usize] as char);
    }
    out
}

/// Reads a per-million-token price. A missing or malformed value is `0.0`:
/// a typo must not take the server down, and "unknown" is already the default.
fn price_from_env(name: &str) -> f64 {
    env::var(name)
        .ok()
        .and_then(|value| value.trim().parse::<f64>().ok())
        .filter(|value| value.is_finite() && *value >= 0.0)
        .unwrap_or(0.0)
}

/// Money for one call, priced per million tokens.
///
/// Returns `None` when both rates are zero, so a caller can tell "free" from
/// "price unknown". At least one non-zero rate is enough to produce an estimate.
pub fn estimate_cost_usd(
    input_tokens: u64,
    output_tokens: u64,
    input_usd_per_mtok: f64,
    output_usd_per_mtok: f64,
) -> Option<f64> {
    if input_usd_per_mtok <= 0.0 && output_usd_per_mtok <= 0.0 {
        return None;
    }
    const PER_MILLION: f64 = 1_000_000.0;
    let input = input_tokens as f64 / PER_MILLION * input_usd_per_mtok;
    let output = output_tokens as f64 / PER_MILLION * output_usd_per_mtok;
    Some(input + output)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn api_url_has_no_double_slash() {
        let base = "https://api-cdn.deploy.com/api/v1/";
        let url = format!("{}/chat/completions", base.trim_end_matches('/'));
        assert_eq!(url, "https://api-cdn.deploy.com/api/v1/chat/completions");
    }

    #[test]
    fn defaults_point_at_deploy() {
        assert!(DEFAULT_API_BASE.starts_with("https://api-cdn.deploy.com"));
        assert_eq!(DEFAULT_MODEL, "deepseek-ai/deepseek-v4.1-flash-1017");
        assert_eq!(DEFAULT_REASONING_EFFORT, "none");
    }

    #[test]
    fn cost_is_unknown_without_rates() {
        assert_eq!(estimate_cost_usd(1000, 200, 0.0, 0.0), None);
    }

    #[test]
    fn cost_uses_each_rate_per_million_tokens() {
        // 1M input at $2.50 plus 0.5M output at $10.00 = $7.50, and a zero rate
        // on one side still leaves the other side billable.
        let cost = estimate_cost_usd(1_000_000, 500_000, 2.5, 10.0).unwrap();
        assert!((cost - 7.5).abs() < f64::EPSILON * 7.5);

        let input_only = estimate_cost_usd(1_000_000, 1_000_000, 2.5, 0.0).unwrap();
        assert!((input_only - 2.5).abs() < 1e-12);
    }

    #[test]
    fn generated_session_secret_is_32_random_bytes_of_hex() {
        let secret = random_secret();
        assert_eq!(secret.len(), 64, "32 bytes must encode to 64 hex chars");
        assert!(secret.chars().all(|c| c.is_ascii_hexdigit()));
        assert_ne!(secret, random_secret(), "two generated secrets must differ");
    }

    #[test]
    fn apple_client_id_defaults_to_the_app_bundle() {
        assert_eq!(DEFAULT_APPLE_CLIENT_ID, "top.clearn.slowglot");
    }
}
