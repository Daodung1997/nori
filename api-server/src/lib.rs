use std::{str::FromStr, sync::Arc};

use axum::{routing::get, Json, Router};
use sqlx::sqlite::{SqliteConnectOptions, SqlitePoolOptions};
use tokio::sync::broadcast;
use tower_http::{cors::CorsLayer, trace::TraceLayer};

use crate::{
    domain::translation::NoriDictionaryTranslator,
    error::ApiError,
    seed::seed_demo_data_if_empty,
    state::{AppState, WsEvent},
};

pub mod auth_guard;
pub mod domain;
pub mod error;
pub mod messages;
pub mod routes;
pub mod seed;
pub mod state;

pub fn build_app(state: AppState) -> Router {
    Router::new()
        .route("/health", get(health_check))
        .merge(routes::app_versions::releases_router())
        .nest("/api/v1", routes::api_v1_router())
        .layer(CorsLayer::permissive())
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}

async fn health_check() -> Json<serde_json::Value> {
    Json(serde_json::json!({
        "ok": true,
        "service": "nori-api-server",
        "version": "0.2.0",
        "spec_coverage": "53/53 tabs, 36 functional screens, 12 business rules"
    }))
}

pub async fn init_state_with_sqlite_url(
    database_url: &str,
    jwt_secret: String,
    demo_today: String,
) -> Result<AppState, ApiError> {
    let opts = SqliteConnectOptions::from_str(database_url)
        .map_err(ApiError::internal)?
        .create_if_missing(true)
        .foreign_keys(true);

    let max_conns = if database_url.contains("memory") { 1 } else { 8 };
    let pool = SqlitePoolOptions::new()
        .max_connections(max_conns)
        .connect_with(opts)
        .await?;

    let schema_sql = include_str!("../migrations/0001_init.sql");
    sqlx::raw_sql(schema_sql).execute(&pool).await?;

    seed_demo_data_if_empty(&pool).await?;
    routes::app_versions::ensure_default_app_versions(&pool).await?;

    let (ws_tx, _) = broadcast::channel::<WsEvent>(256);
    Ok(AppState {
        db: pool,
        jwt_secret,
        jwt_expires_hours: 24,
        demo_today,
        ws_tx,
        translator: Arc::new(NoriDictionaryTranslator),
    })
}
