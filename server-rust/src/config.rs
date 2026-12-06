use std::env;

/// Provider defaults for deploy.com (OpenAI-compatible endpoint).
pub const DEFAULT_API_BASE: &str = "https://api-cdn.deploy.com/api/v1";
pub const DEFAULT_MODEL: &str = "deepseek-ai/deepseek-v4.1-flash-1017";
pub const DEFAULT_MEDIA_MODEL: &str = "zai-org/glm-5.3-flash";
pub const DEFAULT_REASONING_EFFORT: &str = "none";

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
    pub api_key: Option<String>,
    /// Full chat-completions URL, e.g.
    /// `https://api-cdn.deploy.com/api/v1/chat/completions`.
    pub api_url: String,
    pub model: String,
    /// Reserved for image/video work; the translation path never uses it.
    pub media_model: String,
    pub reasoning_effort: &'static str,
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

        let base = non_empty(env::var("DEPLOY_API_BASE").ok())
            .unwrap_or_else(|| DEFAULT_API_BASE.to_string());
        let api_url = format!("{}/chat/completions", base.trim_end_matches('/'));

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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn api_url_has_no_double_slash() {
        let base = "https://api-cdn.deploy.com/api/v1/";
        let url = format!("{}/chat/completions", base.trim_end_matches('/'));
        assert_eq!(
            url,
            "https://api-cdn.deploy.com/api/v1/chat/completions"
        );
    }

    #[test]
    fn defaults_point_at_deploy() {
        assert!(DEFAULT_API_BASE.starts_with("https://api-cdn.deploy.com"));
        assert_eq!(DEFAULT_MODEL, "deepseek-ai/deepseek-v4.1-flash-1017");
        assert_eq!(DEFAULT_REASONING_EFFORT, "none");
    }
}
