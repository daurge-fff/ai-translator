//! Binary entry point. All wiring lives in the library crate so the router can
//! be tested in-process (`tests/contract.rs`).

use contextual_translator_api::{build_from_config, build_router, config::Config};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let _ = dotenvy::dotenv();
    init_tracing();

    let config = Config::from_env();
    let state = build_from_config(config).await;
    let app = build_router(state.clone());

    let addr = std::net::SocketAddr::from(([0, 0, 0, 0], state.config.port));
    tracing::info!("Contextual Translator API listening on {addr}");
    tracing::info!(
        "   DeepSeek key: {} | auth bypass: {} | MongoDB: {}",
        if state.config.deepseek_api_key.is_some() {
            "ok"
        } else {
            "missing"
        },
        if state.config.bypass_auth {
            "on"
        } else {
            "off"
        },
        if state.config.mongo_uri.is_some() {
            "configured"
        } else {
            "not set"
        },
    );

    let listener = tokio::net::TcpListener::bind(addr).await?;
    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<std::net::SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown_signal())
    .await?;

    Ok(())
}

fn init_tracing() {
    let filter = tracing_subscriber::EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| tracing_subscriber::EnvFilter::new("info,tower_http=warn"));
    tracing_subscriber::fmt().with_env_filter(filter).init();
}

async fn shutdown_signal() {
    let ctrl_c = async {
        let _ = tokio::signal::ctrl_c().await;
    };

    #[cfg(unix)]
    let terminate = async {
        if let Ok(mut signal) =
            tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        {
            signal.recv().await;
        }
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }

    tracing::info!("shutdown signal received");
}
