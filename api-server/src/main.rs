use std::env;

use nori_api_server::{build_app, init_state_with_sqlite_url};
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

    // Ensure local ./data folder exists for default sqlite://data/nori.db
    std::fs::create_dir_all("data")?;

    let db_url = env::var("DATABASE_URL")
        .unwrap_or_else(|_| "sqlite://data/nori.db?mode=rwc".to_string());
    let jwt_secret = env::var("JWT_SECRET")
        .unwrap_or_else(|_| "nori-v02-super-secret-jwt-key".to_string());
    let demo_today = env::var("NORI_DEMO_TODAY").unwrap_or_else(|_| "2026-12-07".to_string());
    let host = env::var("HOST").unwrap_or_else(|_| "0.0.0.0".to_string());
    let port = env::var("PORT").unwrap_or_else(|_| "8088".to_string());

    let state = init_state_with_sqlite_url(&db_url, jwt_secret, demo_today)
        .await
        .map_err(|e| format!("Failed to initialize database state: {:?}", e))?;

    let app = build_app(state);
    let addr = format!("{}:{}", host, port);
    let listener = tokio::net::TcpListener::bind(&addr).await?;
    tracing::info!("NORI v0.2 Rust API Server listening on http://{}", addr);
    axum::serve(listener, app).await?;

    Ok(())
}
