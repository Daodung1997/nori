use std::{str::FromStr, sync::Arc};

use axum::{routing::get, Json, Router};
use sqlx::postgres::{PgConnectOptions, PgPoolOptions};
use tokio::sync::broadcast;
use tower_http::{cors::CorsLayer, trace::TraceLayer};

use crate::{
    domain::translation::NoriDictionaryTranslator,
    error::ApiError,
    seed::seed_demo_data_if_empty,
    state::{AppState, WsEvent},
};

pub mod auth_guard;
pub mod db;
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
        "database": "postgresql (Neon Lakebase Postgres)",
        "spec_coverage": "53/53 tabs, 36 functional screens, 12 business rules"
    }))
}

pub async fn init_state_with_db_url(
    database_url: &str,
    jwt_secret: String,
    demo_today: String,
) -> Result<AppState, ApiError> {
    init_state_with_schema(database_url, None, jwt_secret, demo_today).await
}

pub async fn init_state_with_schema(
    database_url: &str,
    isolated_schema: Option<String>,
    jwt_secret: String,
    demo_today: String,
) -> Result<AppState, ApiError> {
    // Statement cache capacity 0 ensures 100% compatibility with Neon PgBouncer (-pooler)
    let mut opts = PgConnectOptions::from_str(database_url)
        .map_err(ApiError::internal)?
        .statement_cache_capacity(0);

    if let Some(ref schema_name) = isolated_schema {
        let bootstrap_pool = PgPoolOptions::new()
            .max_connections(1)
            .connect_with(opts.clone())
            .await?;
        let create_schema_sql = format!("CREATE SCHEMA IF NOT EXISTS \"{}\"", schema_name);
        sqlx::raw_sql(&create_schema_sql)
            .execute(&bootstrap_pool)
            .await?;
        bootstrap_pool.close().await;
        opts = opts.options([("search_path", schema_name.as_str())]);
    }

    let max_conns = if isolated_schema.is_some() { 2 } else { 10 };
    let pool = PgPoolOptions::new()
        .max_connections(max_conns)
        .connect_with(opts)
        .await?;

    let schema_sql = include_str!("../migrations_postgres/0001_init_postgres.sql");
    sqlx::raw_sql(schema_sql).execute(&pool).await?;

    seed_demo_data_if_empty(&pool).await?;
    routes::app_versions::ensure_default_app_versions(&pool, isolated_schema.is_none()).await?;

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

pub async fn drop_isolated_schema(database_url: &str, schema_name: &str) -> Result<(), ApiError> {
    let opts = PgConnectOptions::from_str(database_url)
        .map_err(ApiError::internal)?
        .statement_cache_capacity(0);
    let pool = PgPoolOptions::new()
        .max_connections(1)
        .connect_with(opts)
        .await?;
    let drop_sql = format!("DROP SCHEMA IF EXISTS \"{}\" CASCADE", schema_name);
    sqlx::raw_sql(&drop_sql).execute(&pool).await?;
    pool.close().await;
    Ok(())
}
