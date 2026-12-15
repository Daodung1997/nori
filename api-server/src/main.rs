use std::env;

use nori_api_server::{build_app, init_state_with_db_url};
use tracing_subscriber::{layer::SubscriberExt, util::SubscriberInitExt};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let _ = dotenvy::dotenv();

    tracing_subscriber::registry()
        .with(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "nori_api_server=info,tower_http=info".into()),
        )
        .with(tracing_subscriber::fmt::layer())
        .init();

    let db_url = env::var("DATABASE_URL")
        .map_err(|_| "DATABASE_URL environment variable must be set (PostgreSQL / Neon URL)")?;
    let jwt_secret = env::var("JWT_SECRET").unwrap_or_else(|_| {
        tracing::warn!(
            "SECURITY WARNING: JWT_SECRET not set — using local development fallback key. Always set a strong 32+ byte JWT_SECRET in production!"
        );
        "nori-v02-super-secret-jwt-key".to_string()
    });
    if jwt_secret.len() < 24 {
        tracing::warn!("SECURITY WARNING: JWT_SECRET is shorter than 24 characters.");
    }
    let raw_today = env::var("NORI_DEMO_TODAY").unwrap_or_else(|_| "LIVE".to_string());
    let pin_fixed = env::var("NORI_PIN_DEMO_TODAY")
        .map(|v| v == "1" || v.eq_ignore_ascii_case("true"))
        .unwrap_or(false);
    let demo_today = if raw_today.trim() == "2026-12-07" && !pin_fixed {
        "LIVE".to_string()
    } else {
        raw_today
    };
    let host = env::var("HOST").unwrap_or_else(|_| "0.0.0.0".to_string());
    let port = env::var("PORT").unwrap_or_else(|_| "8088".to_string());

    let state = init_state_with_db_url(&db_url, jwt_secret, demo_today)
        .await
        .map_err(|e| format!("Failed to initialize PostgreSQL database state: {:?}", e))?;

    let app = build_app(state);
    let addr = format!("{}:{}", host, port);
    let listener = tokio::net::TcpListener::bind(&addr).await?;
    tracing::info!("NORI v0.2 Rust API Server listening on http://{}", addr);
    axum::serve(listener, app).await?;

    Ok(())
}
