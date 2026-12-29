use axum::{
    extract::{Path, Query, State},
    http::{header, StatusCode},
    response::IntoResponse,
    routing::{get, patch, post},
    Json, Router,
};
use chrono::Utc;
use serde::{Deserialize, Serialize};
use sqlx::Row;

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/mileage/settlements", get(list_settlements))
        .route("/mileage/settlements/{id}/adjust", patch(adjust_gps_mileage))
        .route("/mileage/settlements/{id}/settle", post(finalize_settlement))
        .route("/mileage/export.csv", get(export_settlements_csv))
}

#[derive(Deserialize)]
pub struct MileageQuery {
    pub filter: Option<String>, // over | within
    pub date: Option<String>,
    pub year_month: Option<String>,
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize)]
pub struct MileageSettlementDto {
    pub id: String,
    pub service_date: String,
    pub vehicle_id: String,
    pub plate_no: String,
    pub driver_id: String,
    pub driver_name: String,
    pub contract_id: Option<String>,
    pub customer_profile_id: Option<String>,
    pub customer_name: String,
    pub gps_km: f64,
    pub adjusted_km: Option<f64>,
    pub effective_km: f64,
    pub adjust_reason: String,
    pub daily_limit_km: i64,
    pub over_rate_vnd: i64,
    pub excess_km: f64,
    pub excess_fee_vnd: i64,
    pub is_settled: bool,
    pub settled_at: Option<String>,
}

async fn list_settlements(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MileageQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let today_iso = state.active_today_iso().await;
    let exact_date = q
        .date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("")
        .to_string();
    let ym_prefix = if !exact_date.is_empty() {
        exact_date
    } else {
        q.year_month
            .as_deref()
            .filter(|s| !s.trim().is_empty())
            .map(|ym| format!("{}%", ym.trim()))
            .unwrap_or_default()
    };
    let br_filter = q
        .branch
        .or(q.branch_id)
        .unwrap_or_default()
        .trim()
        .to_uppercase();
    let mode_filter = q.filter.unwrap_or_default().trim().to_lowercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);

    let role_drv = if auth.0.role == "R02" {
        auth.0
            .driver_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "__NONE__".to_string())
    } else {
        String::new()
    };
    let role_cprof = if matches!(auth.0.role.as_str(), "R03" | "R04" | "R05") {
        auth.0
            .customer_profile_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "__NONE__".to_string())
    } else if !matches!(auth.0.role.as_str(), "R01" | "R02") {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    } else {
        String::new()
    };

    let where_sql = "
        FROM daily_mileage_settlements m
        JOIN vehicles v ON v.id = m.vehicle_id
        LEFT JOIN branches b ON b.id = v.branch_id
        JOIN driver_profiles dp ON dp.id = m.driver_id
        JOIN accounts da ON da.id = dp.account_id
        LEFT JOIN contracts ct ON ct.id = m.contract_id
        LEFT JOIN customer_profiles c ON c.id = COALESCE(m.customer_profile_id, ct.customer_profile_id)
        WHERE (? = '' OR m.service_date LIKE ?)
          AND (? = '' OR UPPER(COALESCE(b.code, '')) = ? OR UPPER(v.branch_id) = ?)
          AND (? = '' OR m.driver_id = ?)
          AND (? = '' OR COALESCE(m.customer_profile_id, ct.customer_profile_id, '') = ?)
          AND (
              ? = ''
              OR (? = 'over' AND m.excess_km > 0)
              OR (? IN ('within', 'ok') AND m.excess_km <= 0)
          )
          AND (
              ? = ''
              OR LOWER(v.plate_no) LIKE ?
              OR LOWER(da.full_name) LIKE ?
              OR LOWER(COALESCE(c.name, ct.name, '')) LIKE ?
          )
    ";

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let (summary_row, total, rows) = tokio::try_join!(
        crate::db::query(&format!(
            "SELECT COUNT(*) AS cnt,
                    CAST(COALESCE(SUM(CASE WHEN m.excess_km > 0 THEN 1 ELSE 0 END), 0) AS BIGINT) AS over_cnt,
                    CAST(COALESCE(SUM(COALESCE(m.adjusted_km, m.gps_km)), 0.0) AS DOUBLE PRECISION) AS sum_km,
                    CAST(COALESCE(SUM(m.excess_km), 0.0) AS DOUBLE PRECISION) AS sum_excess,
                    CAST(COALESCE(SUM(m.excess_fee_vnd), 0) AS BIGINT) AS sum_fee
             {}",
            where_sql
        ))
        .bind(&ym_prefix)
        .bind(&ym_prefix)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&role_drv)
        .bind(&role_drv)
        .bind(&role_cprof)
        .bind(&role_cprof)
        .bind("")
        .bind("")
        .bind("")
        .bind("")
        .bind("")
        .bind("")
        .bind("")
        .fetch_one(&state.db),
        crate::db::query_scalar::<_, i64>(&format!("SELECT COUNT(*) {}", where_sql))
            .bind(&ym_prefix)
            .bind(&ym_prefix)
            .bind(&br_filter)
            .bind(&br_filter)
            .bind(&br_filter)
            .bind(&role_drv)
            .bind(&role_drv)
            .bind(&role_cprof)
            .bind(&role_cprof)
            .bind(&mode_filter)
            .bind(&mode_filter)
            .bind(&mode_filter)
            .bind(&kw)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .fetch_one(&state.db),
        crate::db::query(&format!(
            "SELECT m.*, v.plate_no, da.full_name AS driver_name,
                    COALESCE(ct.name, c.name, 'Spot / Walk-in') AS display_customer_name
             {}
             ORDER BY CASE WHEN m.service_date = ? THEN 0 ELSE 1 END ASC, m.service_date DESC, REPLACE(m.created_at, 'T', ' ') DESC, LENGTH(m.id) DESC, m.id DESC
             LIMIT ? OFFSET ?",
            where_sql
        ))
        .bind(&ym_prefix)
        .bind(&ym_prefix)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&role_drv)
        .bind(&role_drv)
        .bind(&role_cprof)
        .bind(&role_cprof)
        .bind(&mode_filter)
        .bind(&mode_filter)
        .bind(&mode_filter)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&today_iso)
        .bind(per_page)
        .bind(offset)
        .fetch_all(&state.db),
    )?;

    let all_records: i64 = summary_row.get("cnt");
    let over_cnt: i64 = summary_row.get("over_cnt");
    let sum_km: f64 = summary_row.get("sum_km");
    let sum_excess: f64 = summary_row.get("sum_excess");
    let sum_fee: i64 = summary_row.get("sum_fee");

    let items: Vec<MileageSettlementDto> = rows
        .into_iter()
        .map(|r| {
            let gps_km: f64 = r.get("gps_km");
            let adj_km: Option<f64> = r.get("adjusted_km");
            MileageSettlementDto {
                id: r.get("id"),
                service_date: r.get("service_date"),
                vehicle_id: r.get("vehicle_id"),
                plate_no: r.get("plate_no"),
                driver_id: r.get("driver_id"),
                driver_name: r.get("driver_name"),
                contract_id: r.get("contract_id"),
                customer_profile_id: r.get("customer_profile_id"),
                customer_name: r.get("display_customer_name"),
                gps_km,
                adjusted_km: adj_km,
                effective_km: adj_km.unwrap_or(gps_km),
                adjust_reason: r.get("adjust_reason"),
                daily_limit_km: r.get("daily_limit_km"),
                over_rate_vnd: r.get("over_rate_vnd"),
                excess_km: r.get("excess_km"),
                excess_fee_vnd: r.get("excess_fee_vnd"),
                is_settled: r.get::<i64, _>("is_settled") != 0,
                settled_at: r.get("settled_at"),
            }
        })
        .collect();

    Ok(api_ok(serde_json::json!({
        "summary": {
            "total_records": all_records,
            "over_count": over_cnt,
            "total_effective_km": (sum_km * 10.0).round() / 10.0,
            "total_excess_km": (sum_excess * 10.0).round() / 10.0,
            "total_excess_fee_vnd": sum_fee
        },
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

#[derive(Deserialize)]
pub struct AdjustMileageReq {
    pub adjusted_km: f64,
    pub adjust_reason: String,
}

async fn adjust_gps_mileage(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<AdjustMileageReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if req.adjust_reason.trim().is_empty() || req.adjusted_km < 0.0 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let row = crate::db::query(
        "SELECT daily_limit_km, over_rate_vnd, is_settled FROM daily_mileage_settlements WHERE id = ?",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Settlement record not found"))?;

    if row.get::<i64, _>("is_settled") != 0 {
        return Err(ApiError::conflict(
            "MSG-WEB-E01",
            "Settlement is already finalized and locked",
        ));
    }

    let limit: i64 = row.get("daily_limit_km");
    let rate: i64 = row.get("over_rate_vnd");
    let excess_km = (req.adjusted_km - limit as f64).max(0.0);
    let excess_fee = (excess_km * rate as f64).round() as i64;

    crate::db::query(
        "UPDATE daily_mileage_settlements
         SET adjusted_km = ?, adjust_reason = ?, excess_km = ?, excess_fee_vnd = ?
         WHERE id = ?",
    )
    .bind(req.adjusted_km)
    .bind(req.adjust_reason.trim())
    .bind(excess_km)
    .bind(excess_fee)
    .bind(&id)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mileageLogs".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "id": id,
            "adjusted_km": req.adjusted_km,
            "excess_km": excess_km,
            "excess_fee_vnd": excess_fee
        }),
    ))
}

async fn finalize_settlement(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let now_str = Utc::now().to_rfc3339();
    crate::db::query(
        "UPDATE daily_mileage_settlements SET is_settled = 1, settled_at = ? WHERE id = ?",
    )
    .bind(&now_str)
    .bind(&id)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mileageLogs".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-WEB-S03",
        serde_json::json!({ "id": id, "is_settled": true, "settled_at": now_str }),
    ))
}

async fn export_settlements_csv(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MileageQuery>,
) -> Result<impl IntoResponse, ApiError> {
    auth.require_admin()?;
    let ym = q.year_month.unwrap_or_default().trim().to_string();
    let ym_prefix = if ym.is_empty() {
        String::new()
    } else {
        format!("{}%", ym)
    };
    let br_filter = q
        .branch_id
        .or(q.branch)
        .unwrap_or_default()
        .trim()
        .to_uppercase();
    let mode_filter = q.filter.unwrap_or_default().trim().to_lowercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);

    let rows = crate::db::query(
        "SELECT m.service_date, v.plate_no, da.full_name AS driver_name,
                COALESCE(c.name, ct.name, 'Spot/Walk-in') AS customer_name,
                m.gps_km, m.adjusted_km, m.daily_limit_km, m.excess_km, m.excess_fee_vnd, m.is_settled
         FROM daily_mileage_settlements m
         JOIN vehicles v ON v.id = m.vehicle_id
         LEFT JOIN branches b ON b.id = v.branch_id
         JOIN driver_profiles dp ON dp.id = m.driver_id
         JOIN accounts da ON da.id = dp.account_id
         LEFT JOIN contracts ct ON ct.id = m.contract_id
         LEFT JOIN customer_profiles c ON c.id = COALESCE(m.customer_profile_id, ct.customer_profile_id)
         WHERE (? = '' OR m.service_date LIKE ?)
           AND (? = '' OR UPPER(COALESCE(b.code, '')) = ? OR UPPER(v.branch_id) = ?)
           AND (
               ? = ''
               OR (? = 'over' AND m.excess_km > 0)
               OR (? IN ('within', 'ok') AND m.excess_km <= 0)
               OR (? = 'pending' AND m.is_settled = 0)
               OR (? IN ('confirmed', 'settled') AND m.is_settled = 1)
           )
           AND (
               ? = ''
               OR LOWER(v.plate_no) LIKE ?
               OR LOWER(da.full_name) LIKE ?
               OR LOWER(COALESCE(c.name, ct.name, '')) LIKE ?
           )
         ORDER BY m.service_date DESC",
    )
    .bind(&ym_prefix)
    .bind(&ym_prefix)
    .bind(&br_filter)
    .bind(&br_filter)
    .bind(&br_filter)
    .bind(&mode_filter)
    .bind(&mode_filter)
    .bind(&mode_filter)
    .bind(&mode_filter)
    .bind(&mode_filter)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .fetch_all(&state.db)
    .await?;

    let mut csv = String::from("\u{FEFF}ServiceDate,PlateNo,Driver,Customer,GpsKm,AdjustedKm,LimitKm,ExcessKm,ExcessFeeVND,Settled\n");
    for r in rows {
        let adj = r
            .get::<Option<f64>, _>("adjusted_km")
            .map(|v| format!("{:.1}", v))
            .unwrap_or_default();
        csv.push_str(&format!(
            "{},{},\"{}\",\"{}\",{:.1},{},{},{:.1},{},{}\n",
            r.get::<String, _>("service_date"),
            r.get::<String, _>("plate_no"),
            r.get::<String, _>("driver_name"),
            r.get::<String, _>("customer_name"),
            r.get::<f64, _>("gps_km"),
            adj,
            r.get::<i64, _>("daily_limit_km"),
            r.get::<f64, _>("excess_km"),
            r.get::<i64, _>("excess_fee_vnd"),
            if r.get::<i64, _>("is_settled") != 0 {
                "YES"
            } else {
                "NO"
            }
        ));
    }

    Ok((
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, "text/csv; charset=utf-8"),
            (
                header::CONTENT_DISPOSITION,
                "attachment; filename=\"nori_mileage_settlements.csv\"",
            ),
        ],
        csv,
    ))
}
