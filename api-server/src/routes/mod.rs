use axum::{
    extract::State,
    routing::get,
    Json, Router,
};
use serde::Deserialize;
use sqlx::Row;

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::AppState,
};

pub use nori_routes_dispatch::{
    billing_reports, billing_reports_views, calendar, contracts, dispatch, dispatch_series,
    map_engine, operations,
};
pub use nori_routes_fleet::{
    app_versions, auth, branches, chat, drivers, mileage, notifications, vehicles,
};

pub mod bootstrap;
pub mod customers;
pub mod daily_report_ocr;
pub mod daily_report_voice;

pub fn api_v1_router() -> Router<AppState> {
    Router::new()
        .route("/configs", get(list_configs).put(update_config))
        .merge(bootstrap::router())
        .merge(auth::router())
        .merge(branches::router())
        .merge(vehicles::router())
        .merge(drivers::router())
        .merge(customers::router())
        .merge(contracts::router())
        .merge(dispatch::router())
        .merge(dispatch_series::router())
        .merge(mileage::router())
        .merge(calendar::router())
        .merge(chat::router())
        .merge(notifications::router())
        .merge(operations::router())
        .merge(map_engine::router())
        .merge(billing_reports::router())
        .merge(daily_report_ocr::router())
        .merge(daily_report_voice::router())
        .merge(app_versions::router())
}

async fn list_configs(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<serde_json::Value>>>, ApiError> {
    auth.require_admin()?;
    let rows = crate::db::query("SELECT config_key, config_value, description FROM system_configs ORDER BY config_key ASC")
        .fetch_all(&state.db)
        .await?
        .into_iter()
        .map(|r| {
            let k: String = r.get("config_key");
            let v: String = r.get("config_value");
            let safe_v = if k.contains("api_key") || k.contains("secret") || k.contains("password") {
                if v.trim().is_empty() {
                    String::new()
                } else {
                    "********".to_string()
                }
            } else {
                v
            };
            serde_json::json!({
                "key": k,
                "value": safe_v,
                "description": r.get::<String, _>("description"),
            })
        })
        .collect();
    Ok(api_ok(rows))
}

#[derive(Deserialize)]
pub struct UpdateConfigReq {
    pub key: String,
    pub value: String,
}

async fn update_config(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpdateConfigReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("UPDATE system_configs SET config_value = ? WHERE config_key = ?")
        .bind(req.value.trim())
        .bind(req.key.trim())
        .execute(&state.db)
        .await?;
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "key": req.key, "value": req.value }),
    ))
}
