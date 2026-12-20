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

use crate::auth::CertCache;
use crate::config::Config;
use crate::ratelimit::RateLimiter;

pub struct AppState {
    pub config: Config,
    pub store: Arc<store::Store>,
    pub http: reqwest::Client,
    pub certs: CertCache,
    pub rate_limiter: RateLimiter,
}

/// Builds the fully wired application state and router.
///
/// Config is passed in explicitly (instead of read from the environment here)
/// so tests can spin up isolated instances without touching process globals.
pub async fn build_from_config(config: Config) -> Arc<AppState> {
    let http = reqwest::Client::builder()
        .timeout(Duration::from_secs(35))
        .user_agent("contextual-translator-api/2.0")
        .build()
        .expect("reqwest client");

    let store = store::Store::connect(&config).await;

    Arc::new(AppState {
        certs: CertCache::new(http.clone()),
        store,
        http,
        rate_limiter: RateLimiter::default(),
        config,
    })
}

pub fn build_router(state: Arc<AppState>) -> Router {
    let api = Router::new()
        .route("/translate", post(routes::translate_route))
        .route("/translate/predict", post(routes::predict_route))
        .route("/config", get(routes::config))
        .route("/ban/status", get(routes::ban_status))
        .route(
            "/history",
            get(routes::history_list)
                .post(routes::history_put)
                .delete(routes::history_delete_many),
        )
        .route("/history/{id}", delete(routes::history_delete))
        .route("/admin/incidents", get(routes::admin_incidents))
        .route(
            "/admin/incidents/{id}/dismiss",
            post(routes::admin_dismiss_incident),
        )
        .route("/admin/access-control", get(routes::admin_access_control))
        .route("/admin/users", get(routes::admin_users))
        .route("/admin/stats", get(routes::admin_stats))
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
