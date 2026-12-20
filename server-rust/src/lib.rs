//! Contextual Translator API — Rust/axum rewrite of `server/`.
//!
//! Drop-in replacement for the Node/Express backend: same routes, same JSON
//! shapes, same auth bypass rules. The Flutter client needs no changes.

pub mod auth;
pub mod config;
pub mod error;
pub mod injection;
pub mod provider;
pub mod ratelimit;
pub mod routes;
pub mod store;
pub mod validate;

use std::sync::Arc;
use std::time::Duration;

use axum::{
    extract::DefaultBodyLimit,
    http::{header, HeaderName, HeaderValue, Method},
    middleware,
    routing::{delete, get, post},
    Router,
};
use tower_http::cors::{Any, CorsLayer};
use tower_http::trace::TraceLayer;

use crate::auth::{AppleKeys, CertCache};
use crate::config::Config;
use crate::ratelimit::RateLimiter;

pub struct AppState {
    pub config: Config,
    pub store: Arc<store::Store>,
    pub http: reqwest::Client,
    pub certs: CertCache,
    /// Apple's ES256 signing keys, cached for an hour. Separate from `certs`
    /// because the key format and the issuer differ.
    pub apple_keys: AppleKeys,
    pub rate_limiter: RateLimiter,
}

/// Builds the fully wired application state and router.
///
/// Config is passed in explicitly (instead of read from the environment here)
/// so tests can spin up isolated instances without touching process globals.
pub async fn build_from_config(config: Config) -> Arc<AppState> {
    build_with_apple_key(config, None).await
}

/// Like [`build_from_config`], but Apple identity tokens are checked against
/// one fixed EC key instead of `https://appleid.apple.com/auth/keys`.
///
/// This exists for tests: the suite signs its own ES256 tokens with a
/// throwaway P-256 key, and no test should depend on Apple being reachable.
/// Production callers use [`build_from_config`].
pub async fn build_from_config_with_apple_key(
    config: Config,
    kid: &str,
    x: &str,
    y: &str,
) -> Arc<AppState> {
    build_with_apple_key(
        config,
        Some((kid.to_string(), x.to_string(), y.to_string())),
    )
    .await
}

async fn build_with_apple_key(
    config: Config,
    apple_key: Option<(String, String, String)>,
) -> Arc<AppState> {
    let http = reqwest::Client::builder()
        .timeout(Duration::from_secs(35))
        .user_agent("contextual-translator-api/2.0")
        .build()
        .expect("reqwest client");

    let store = store::Store::connect(&config).await;

    let apple_keys = match apple_key {
        Some((kid, x, y)) => AppleKeys::with_key(http.clone(), &kid, &x, &y),
        None => AppleKeys::new(http.clone()),
    };

    if config.session_secret_is_ephemeral {
        tracing::warn!(
            "auth: SESSION_SECRET is not set; a random session key was generated, \
             so every session will be invalid after a restart"
        );
    }

    Arc::new(AppState {
        certs: CertCache::new(http.clone()),
        apple_keys,
        store,
        http,
        rate_limiter: RateLimiter::default(),
        config,
    })
}

pub fn build_router(state: Arc<AppState>) -> Router {
    let protected_api = Router::new()
        .route("/translate", post(routes::translate_route))
        .route("/translate/predict", post(routes::predict_route))
        .route("/config", get(routes::config))
        .route("/ban/status", get(routes::ban_status))
        .route("/auth/me", get(routes::me))
        .route(
            "/history",
            get(routes::history_list)
                .post(routes::history_put)
                .delete(routes::history_delete_many),
        )
        .route("/history/{id}", delete(routes::history_delete))
        .route("/admin/incidents", get(routes::admin_incidents).delete(routes::admin_clear_incidents))
        .route(
            "/admin/incidents/delete",
            post(routes::admin_delete_incidents),
        )
        .route(
            "/admin/incidents/{id}",
            delete(routes::admin_delete_incident),
        )
        .route(
            "/admin/incidents/{id}/dismiss",
            post(routes::admin_dismiss_incident),
        )
        .route("/admin/access-control", get(routes::admin_access_control))
        .route("/admin/users", get(routes::admin_users))
        .route("/admin/stats", get(routes::admin_stats))
        .route("/admin/usage", get(routes::admin_usage))
        .route("/admin/bans", post(routes::admin_add_ban))
        .route(
            "/admin/bans/{kind}/{value}",
            delete(routes::admin_remove_ban),
        )
        .route("/admin/bans/check", get(routes::admin_ban_check))
        .route("/admin/warnings", get(routes::admin_warnings))
        .route(
            "/admin/warnings/dismiss",
            post(routes::admin_dismiss_warning),
        )
        .route(
            "/notifications",
            get(routes::notifications_list).delete(routes::notifications_delete_all),
        )
        .route("/notifications/all", get(routes::notifications_all))
        .route("/notifications/send", post(routes::notifications_send))
        .route(
            "/notifications/delete",
            post(routes::notifications_delete_many),
        )
        .route(
            "/notifications/{id}/read",
            post(routes::notifications_mark_read),
        )
        .route("/notifications/{id}", delete(routes::notifications_delete))
        // Layers wrap from the inside out: injection runs after auth so an
        // incident record can carry the verified user, matching Node's order.
        // The body limit sits innermost so the injector can still read the
        // bytes it needs to inspect before the JSON extractor enforces it.
        .layer(DefaultBodyLimit::max(validate::MAX_BODY_BYTES))
        .layer(middleware::from_fn_with_state(
            state.clone(),
            injection::injection_filter,
        ))
        .layer(middleware::from_fn_with_state(
            state.clone(),
            auth::require_auth,
        ));

    // Sign in with Apple is how a caller *gets* a session, so it cannot sit
    // behind `require_auth`. It gets the global rate limiter (applied to the
    // whole router below) and the same body limit as the rest of the API, but
    // not the injection filter: there is no prompt here to protect.
    // `layer` wraps only the routes registered before it, so merging this
    // router afterwards leaves the protected routes authenticated.
    let public_api = Router::new()
        .route("/auth/apple", post(routes::apple_sign_in))
        .layer(DefaultBodyLimit::max(validate::MAX_BODY_BYTES));

    let api = protected_api.merge(public_api);

    Router::new()
        .route("/health", get(routes::health))
        .route("/api/health", get(routes::health))
        .nest("/api", api)
        .fallback(routes::not_found)
        .layer(middleware::from_fn_with_state(
            state.clone(),
            ratelimit::rate_limit,
        ))
        .layer(cors_layer(&state.config))
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

/// CORS for the Flutter client and the admin web surface.
///
/// tower-http panics on `allow_headers(Any)` combined with
/// `allow_credentials(true)`, and a panic at startup means a restart loop with
/// an opaque exit code. The lists are explicit so the configuration is valid by
/// construction and still covers every header the client sends.
fn cors_layer(config: &Config) -> CorsLayer {
    let common = CorsLayer::new()
        .allow_methods([
            Method::GET,
            Method::POST,
            Method::PUT,
            Method::PATCH,
            Method::DELETE,
            Method::OPTIONS,
        ])
        .allow_headers([
            header::AUTHORIZATION,
            header::CONTENT_TYPE,
            header::ACCEPT,
            header::ORIGIN,
            HeaderName::from_static("x-device-id"),
        ]);

    if config.allowed_origins.is_empty() {
        // No allowlist configured: reflect any origin, but without credentials,
        // because `Any` origin plus credentials is a security hole.
        return common.allow_origin(Any);
    }

    let origins = config
        .allowed_origins
        .iter()
        .filter_map(|origin| origin.parse::<HeaderValue>().ok())
        .collect::<Vec<_>>();

    common.allow_origin(origins).allow_credentials(true)
}
