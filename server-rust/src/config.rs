use std::env;

/// Runtime configuration, read once from the environment at startup.
///
/// Mirrors `server/src` behaviour: everything is optional except nothing —
/// the API starts even without a DeepSeek key, it just fails translation calls.
#[derive(Debug, Clone)]
pub struct Config {
    pub port: u16,
    pub is_dev: bool,
    pub bypass_auth: bool,
    pub admin_emails: Vec<String>,
    pub allowed_origins: Vec<String>,
    pub google_client_id: Option<String>,
    pub deepseek_api_key: Option<String>,
    pub deepseek_url: String,
    pub mongo_uri: Option<String>,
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

        let base = env::var("DEEPSEEK_BASE_URL")
            .ok()
            .filter(|v| !v.trim().is_empty())
            .unwrap_or_else(|| "https://api.deepseek.com".to_string());
        let deepseek_url = format!("{}/chat/completions", base.trim_end_matches('/'));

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
            deepseek_api_key: non_empty(env::var("DEEPSEEK_API_KEY").ok()),
            deepseek_url,
            mongo_uri: non_empty(env::var("MONGO_URI").ok()),
        }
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
}

fn non_empty(value: Option<String>) -> Option<String> {
    value.filter(|v| !v.trim().is_empty())
}
