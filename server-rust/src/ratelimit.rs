use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use axum::{
    body::Body,
    extract::State,
    http::{Request, StatusCode},
    middleware::Next,
    response::{IntoResponse, Response},
    Json,
};
use serde_json::json;
use std::collections::HashMap;

use crate::AppState;
const WINDOW: Duration = Duration::from_secs(15 * 60);
const MAX_REQUESTS: u32 = 200;

#[derive(Default)]
pub struct RateLimiter {
    buckets: Mutex<HashMap<String, Bucket>>,
}

struct Bucket {
    count: u32,
    window_start: Instant,
}

impl RateLimiter {
    /// Returns `true` when the request is allowed.
    fn check(&self, key: &str) -> bool {
        let mut buckets = match self.buckets.lock() {
            Ok(buckets) => buckets,
            Err(poisoned) => poisoned.into_inner(),
        };

        // Opportunistic cleanup so the map cannot grow without bound.
        if buckets.len() > 10_000 {
            buckets.retain(|_, bucket| bucket.window_start.elapsed() < WINDOW);
        }

        let bucket = buckets.entry(key.to_string()).or_insert_with(|| Bucket {
            count: 0,
            window_start: Instant::now(),
        });

        if bucket.window_start.elapsed() >= WINDOW {
            bucket.count = 0;
            bucket.window_start = Instant::now();
        }

        if bucket.count >= MAX_REQUESTS {
            return false;
        }
        bucket.count += 1;
        true
    }
}

fn client_key(request: &Request<Body>) -> String {
    // Mirrors Express `trust proxy` behaviour: the first X-Forwarded-For hop
    // wins, falling back to a stable placeholder shared by direct callers.
    if let Some(forwarded) = request
        .headers()
        .get("x-forwarded-for")
        .and_then(|v| v.to_str().ok())
    {
        if let Some(first) = forwarded.split(',').next() {
            let first = first.trim();
            if !first.is_empty() {
                return first.to_string();
            }
        }
    }

    request
        .extensions()
        .get::<axum::extract::ConnectInfo<std::net::SocketAddr>>()
        .map(|info| info.0.ip().to_string())
        .unwrap_or_else(|| "direct".to_string())
}

pub async fn rate_limit(
    State(state): State<Arc<AppState>>,
    request: Request<Body>,
    next: Next,
) -> Response {
    let key = client_key(&request);
    if state.rate_limiter.check(&key) {
        return next.run(request).await;
    }

    (
        StatusCode::TOO_MANY_REQUESTS,
        Json(json!({ "error": "Too many requests, please try again later." })),
    )
        .into_response()
}
