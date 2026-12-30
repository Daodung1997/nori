use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};

use axum::{
    extract::{Path, Query, State},
    routing::{delete, get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sqlx::Row;
use uuid::Uuid;

static VEHICLE_INSPECTION_DEFAULTS_READY: AtomicBool = AtomicBool::new(false);

use crate::{
    auth_guard::AuthUser,
    domain::validation::{resolve_branch_id, suggested_min_license, validate_date_range},
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/vehicles", get(list_vehicles).post(create_vehicle))
        .route("/vehicles/obd-telemetry", post(ingest_obd_telemetry))
        .route("/vehicles/{id}", get(get_vehicle).put(update_vehicle))
        .route("/vehicles/{id}/maintenance", post(add_maintenance))
        .route(
            "/vehicles/{id}/maintenance/{maint_id}",
            delete(remove_maintenance),
        )
        .route("/vehicles/{id}/warmup", post(schedule_warmup))
        .route(
            "/vehicles/{id}/renew-inspection",
            post(renew_vehicle_inspection),
        )
}

#[derive(Deserialize)]
pub struct VehicleQuery {
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub status: Option<String>, // ready | maint | idle | spare
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize, Clone)]
pub struct MaintPeriodItem {
    pub id: String,
    #[serde(rename = "type")]
    pub maint_kind: String,
    pub maint_type: String,
    pub from: String,
    pub to: String,
    pub note: String,
}

#[derive(Serialize)]
pub struct VehicleItemDto {
    pub id: String,
    pub branch: String,
    pub branch_id: String,
    pub plate: String,
    pub plate_no: String,
    pub model: String,
    pub model_name: String,
    pub seats: i64,
    #[serde(rename = "minLicense")]
    pub min_license: String,
    pub color_vi: String,
    pub color_ja: String,
    pub color_en: String,
    pub odo: i64,
    pub current_odo_km: i64,
    #[serde(rename = "idleDays")]
    pub idle_days: i64,
    pub needs_warmup: bool,
    pub paired_driver_id: Option<String>,
    pub paired_driver_name: Option<String>,
    pub paired_driver_phone: Option<String>,
    pub inspection_expiry_date: String,
    pub inspection_days_left: Option<i64>,
    pub inspection_status: String,
    pub gps_provider: String,
    pub gps_device_id: String,
    pub gps_sim_note: String,
    pub routing_profile: String,
    pub allow_toll_highway: bool,
    pub fuel_type: String,
    pub fuel_norm_l_per_100km: f64,
    pub fuel_price_ex_vat_vnd: i64,
    pub last_gps_source: String,
    pub last_gps_at: String,
    pub gps_linkage_status: String,
    pub active_maint: Option<MaintPeriodItem>,
    pub next_maint: Option<MaintPeriodItem>,
    #[serde(rename = "maintPeriods")]
    pub maint_periods: Vec<MaintPeriodItem>,
}

pub fn suggested_routing_profile(seats: i64, model_name: &str) -> &'static str {
    if seats >= 29 {
        return "COACH_29_45";
    }
    if seats >= 12 {
        return "MINIBUS_16";
    }
    let m_up = model_name.to_uppercase();
    let is_high_clearance = [
        "SUV", "CROSS", "CX-5", "CX5", "CX-8", "CR-V", "CRV", "TUCSON", "SANTAFE",
        "FORTUNER", "EVEREST", "INNOVA", "CARNIVAL", "XPANDER", "VELOZ", "LAND CRUISER",
    ]
    .iter()
    .any(|kw| m_up.contains(kw));
    if seats <= 5 && !is_high_clearance {
        "CAR_LOW_SEDAN"
    } else {
        "CAR_SUV_MPV"
    }
}

pub fn normalize_gps_provider(raw: Option<&str>) -> String {
    match raw.unwrap_or("APP_ONLY").trim().to_uppercase().as_str() {
        "VIETMAP_MOTRAK" => "VIETMAP_MOTRAK".to_string(),
        "BINH_ANH_BAGPS" => "BINH_ANH_BAGPS".to_string(),
        "VIETTEL_VTRACKING" => "VIETTEL_VTRACKING".to_string(),
        "OTHER_OBD" => "OTHER_OBD".to_string(),
        _ => "APP_ONLY".to_string(),
    }
}

pub fn normalize_routing_profile(raw: Option<&str>, seats: i64, model_name: &str) -> String {
    match raw.unwrap_or("").trim().to_uppercase().as_str() {
        "CAR_LOW_SEDAN" => "CAR_LOW_SEDAN".to_string(),
        "CAR_SUV_MPV" => "CAR_SUV_MPV".to_string(),
        "MINIBUS_16" => "MINIBUS_16".to_string(),
        "COACH_29_45" => "COACH_29_45".to_string(),
        _ => suggested_routing_profile(seats, model_name).to_string(),
    }
}

pub fn compute_gps_linkage_status(
    gps_provider: &str,
    gps_device_id: &str,
    last_gps_source: &str,
) -> &'static str {
    if gps_provider.trim().eq_ignore_ascii_case("APP_ONLY") || gps_provider.trim().is_empty() {
        "APP_GPS"
    } else if gps_device_id.trim().is_empty() {
        "OBD_MISSING_ID"
    } else if last_gps_source.trim().eq_ignore_ascii_case("OBD_BLACKBOX") {
        "OBD_LIVE"
    } else {
        "OBD_PENDING"
    }
}

pub fn compute_inspection_status(expiry_iso: &str, today_iso: &str) -> (Option<i64>, String) {
    let exp_trim = expiry_iso.trim();
    if exp_trim.is_empty() {
        return (None, "UNSET".to_string());
    }
    let Ok(exp_d) = chrono::NaiveDate::parse_from_str(exp_trim, "%Y-%m-%d") else {
        return (None, "UNSET".to_string());
    };
    let Ok(today_d) = chrono::NaiveDate::parse_from_str(today_iso.trim(), "%Y-%m-%d") else {
        return (None, "UNSET".to_string());
    };
    let days_left = (exp_d - today_d).num_days();
    let status = if days_left <= 0 {
        "DUE"
    } else if days_left <= 30 {
        "EXPIRING_SOON"
    } else {
        "VALID"
    };
    (Some(days_left), status.to_string())
}

async fn ensure_vehicle_inspection_defaults(
    pool: &sqlx::PgPool,
    today_iso: &str,
    use_process_cache: bool,
) -> Result<(), ApiError> {
    if use_process_cache && VEHICLE_INSPECTION_DEFAULTS_READY.load(Ordering::Relaxed) {
        return Ok(());
    }
    let Ok(today_d) = chrono::NaiveDate::parse_from_str(today_iso.trim(), "%Y-%m-%d") else {
        return Ok(());
    };
    let unset_rows = crate::db::query(
        "SELECT id FROM vehicles WHERE COALESCE(inspection_expiry_date, '') = '' ORDER BY id ASC",
    )
    .fetch_all(pool)
    .await?;
    if unset_rows.is_empty() {
        if use_process_cache {
            VEHICLE_INSPECTION_DEFAULTS_READY.store(true, Ordering::Relaxed);
        }
        return Ok(());
    }
    for r in unset_rows {
        let vid: String = r.get("id");
        let num_seed: i64 = vid
            .chars()
            .filter(|c| c.is_ascii_digit())
            .collect::<String>()
            .parse()
            .unwrap_or(1);
        let offset_days: i64 = match vid.as_str() {
            "V09" => -4, // Quá hạn đăng kiểm 4 ngày (Đánh đỏ)
            "V15" => 0,  // Đến hạn đăng kiểm hôm nay (Đánh đỏ)
            "V03" => 8,  // Còn 8 ngày (Cảnh báo trước 1 tháng)
            "V12" => 17, // Còn 17 ngày (Cảnh báo trước 1 tháng)
            "V18" => 26, // Còn 26 ngày (Cảnh báo trước 1 tháng)
            _ => 75 + ((num_seed * 29) % 260),
        };
        let exp_iso = (today_d + chrono::Duration::days(offset_days))
            .format("%Y-%m-%d")
            .to_string();
        crate::db::query(
            "UPDATE vehicles SET inspection_expiry_date = ? WHERE id = ? AND COALESCE(inspection_expiry_date, '') = ''",
        )
        .bind(&exp_iso)
        .bind(&vid)
        .execute(pool)
        .await?;
    }
    if use_process_cache {
        VEHICLE_INSPECTION_DEFAULTS_READY.store(true, Ordering::Relaxed);
    }
    Ok(())
}

fn norm_maint_kind(raw: &str) -> String {
    match raw.to_uppercase().as_str() {
        "REGISTRY" => "Registry".to_string(),
        "REPAINT" => "Repaint".to_string(),
        _ => "Repair".to_string(),
    }
}

fn map_vehicle_row_to_dto(
    r: sqlx::postgres::PgRow,
    maints: Vec<MaintPeriodItem>,
    today: &str,
    idle_threshold: i64,
) -> VehicleItemDto {
    let vid: String = r.get("id");
    let active_maint = maints
        .iter()
        .find(|m| today >= m.from.as_str() && today <= m.to.as_str())
        .cloned();
    let next_maint = maints
        .iter()
        .find(|m| m.to.as_str() >= today)
        .cloned();

    let plate: String = r.get("plate_no");
    let model: String = r.get("model_name");
    let seats: i64 = r.get("seats");
    let odo: i64 = r.get("current_odo_km");
    let idle_days: i64 = r.get("idle_days");
    let inspection_expiry_date: String = r
        .try_get::<String, _>("inspection_expiry_date")
        .unwrap_or_default();
    let (inspection_days_left, inspection_status) =
        compute_inspection_status(&inspection_expiry_date, today);

    let gps_provider = normalize_gps_provider(
        r.try_get::<String, _>("gps_provider")
            .ok()
            .as_deref(),
    );
    let gps_device_id: String = r
        .try_get::<String, _>("gps_device_id")
        .unwrap_or_default()
        .trim()
        .to_string();
    let gps_sim_note: String = r
        .try_get::<String, _>("gps_sim_note")
        .unwrap_or_default();
    let raw_rp = r.try_get::<String, _>("routing_profile").unwrap_or_default();
    let routing_profile = if raw_rp.trim().is_empty()
        || (raw_rp == "CAR_SUV_MPV" && (seats <= 5 || seats >= 12))
    {
        suggested_routing_profile(seats, &model).to_string()
    } else {
        normalize_routing_profile(Some(&raw_rp), seats, &model)
    };
    let allow_toll_highway = r
        .try_get::<i64, _>("allow_toll_highway")
        .unwrap_or(1)
        != 0;
    let raw_ft = r
        .try_get::<String, _>("fuel_type")
        .unwrap_or_else(|_| "GASOLINE".to_string());
    let fuel_type = if raw_ft.trim().eq_ignore_ascii_case("DIESEL") {
        "DIESEL".to_string()
    } else {
        "GASOLINE".to_string()
    };
    let default_norm = if seats >= 29 {
        22.0
    } else if seats >= 12 {
        14.5
    } else if seats <= 5 {
        9.5
    } else {
        13.0
    };
    let raw_norm = r.try_get::<f64, _>("fuel_norm_l_per_100km").unwrap_or(0.0);
    let fuel_norm_l_per_100km = if raw_norm > 0.0 { raw_norm } else { default_norm };
    let raw_fprice = r.try_get::<i64, _>("fuel_price_ex_vat_vnd").unwrap_or(0);
    let fuel_price_ex_vat_vnd = if raw_fprice > 0 {
        raw_fprice
    } else if fuel_type == "DIESEL" {
        17850
    } else {
        20843
    };
    let last_gps_source: String = r
        .try_get::<String, _>("last_gps_source")
        .unwrap_or_else(|_| "APP_GPS".to_string());
    let last_gps_at: String = r
        .try_get::<String, _>("last_gps_at")
        .unwrap_or_default();
    let gps_linkage_status =
        compute_gps_linkage_status(&gps_provider, &gps_device_id, &last_gps_source).to_string();

    VehicleItemDto {
        id: vid,
        branch: r.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
        branch_id: r.get("branch_id"),
        plate: plate.clone(),
        plate_no: plate,
        model: model.clone(),
        model_name: model,
        seats,
        min_license: r.get("min_license"),
        color_vi: r.get("color_vi"),
        color_ja: r.get("color_ja"),
        color_en: r.get("color_en"),
        odo,
        current_odo_km: odo,
        idle_days,
        needs_warmup: idle_days >= idle_threshold && active_maint.is_none(),
        paired_driver_id: r.get("paired_driver_id"),
        paired_driver_name: r.get("paired_driver_name"),
        paired_driver_phone: crate::domain::crypto_vault::decrypt_opt_phone(
            r.get("paired_driver_phone"),
        ),
        inspection_expiry_date,
        inspection_days_left,
        inspection_status,
        gps_provider,
        gps_device_id,
        gps_sim_note,
        routing_profile,
        allow_toll_highway,
        fuel_type,
        fuel_norm_l_per_100km,
        fuel_price_ex_vat_vnd,
        last_gps_source,
        last_gps_at,
        gps_linkage_status,
        active_maint,
        next_maint,
        maint_periods: maints,
    }
}

async fn hydrate_vehicle_item(
    state: &AppState,
    r: sqlx::postgres::PgRow,
    idle_threshold: i64,
) -> Result<VehicleItemDto, ApiError> {
    let vid: String = r.get("id");
    let today_iso = state.today_iso();

    let maints: Vec<MaintPeriodItem> = crate::db::query(
        "SELECT id, maint_type, from_date, to_date, note
         FROM vehicle_maintenance_periods
         WHERE vehicle_id = ?
         ORDER BY REPLACE(created_at, 'T', ' ') DESC, from_date DESC, LENGTH(id) DESC, id DESC",
    )
    .bind(&vid)
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|m| {
        let mt: String = m.get("maint_type");
        MaintPeriodItem {
            id: m.get("id"),
            maint_kind: norm_maint_kind(&mt),
            maint_type: mt,
            from: m.get("from_date"),
            to: m.get("to_date"),
            note: m.get("note"),
        }
    })
    .collect();

    Ok(map_vehicle_row_to_dto(r, maints, &today_iso, idle_threshold))
}

async fn list_vehicles(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(query): Query<VehicleQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let scoped_driver_id = if auth.0.role == "R01" {
        String::new()
    } else if auth.0.role == "R02" {
        auth.0
            .driver_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "__NONE__".to_string())
    } else {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    };
    let idle_threshold: i64 = crate::db::query_scalar::<_, String>(
        "SELECT config_value FROM system_configs WHERE config_key = 'vehicle_idle_threshold_days'",
    )
    .fetch_optional(&state.db)
    .await?
    .and_then(|s| s.parse().ok())
    .unwrap_or(5);

    let br_filter = query
        .branch
        .or(query.branch_id)
        .unwrap_or_default()
        .trim()
        .to_uppercase();
    let st_filter = query.status.unwrap_or_default().trim().to_lowercase();
    let kw = query.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let today_iso = state.today_iso();
    let today = &today_iso;
    ensure_vehicle_inspection_defaults(&state.db, today, !state.is_test_schema).await?;
    let plus_30d_iso = chrono::NaiveDate::parse_from_str(today, "%Y-%m-%d")
        .map(|d| (d + chrono::Duration::days(30)).format("%Y-%m-%d").to_string())
        .unwrap_or_else(|_| today.clone());

    let where_sql = "
        FROM vehicles v
        LEFT JOIN branches b ON b.id = v.branch_id
        LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
        LEFT JOIN accounts a ON a.id = d.account_id
        WHERE (
               ? = ''
               OR v.id IN (
                   SELECT COALESCE(dp_s.default_vehicle_id, '') FROM driver_profiles dp_s WHERE dp_s.id = ?
                   UNION
                   SELECT COALESCE(dp_s.today_vehicle_id, '') FROM driver_profiles dp_s WHERE dp_s.id = ?
                   UNION
                   SELECT COALESCE(bk_s.vehicle_id, '') FROM bookings bk_s WHERE bk_s.driver_id = ?
               )
          )
          AND (? = '' OR UPPER(b.code) = ? OR UPPER(v.branch_id) = ?)
          AND (? = ''
               OR LOWER(v.plate_no) LIKE ?
               OR LOWER(v.model_name) LIKE ?
               OR LOWER(COALESCE(a.full_name, '')) LIKE ?
               OR LOWER(COALESCE(v.gps_device_id, '')) LIKE ?)
          AND (
               ? = ''
               OR (? = 'ready' AND NOT EXISTS (
                   SELECT 1 FROM vehicle_maintenance_periods mp
                   WHERE mp.vehicle_id = v.id AND ? BETWEEN mp.from_date AND mp.to_date
               ))
               OR (? = 'maint' AND EXISTS (
                   SELECT 1 FROM vehicle_maintenance_periods mp
                   WHERE mp.vehicle_id = v.id AND ? BETWEEN mp.from_date AND mp.to_date
               ))
               OR (? = 'idle' AND v.idle_days >= ?)
               OR (? = 'spare' AND d.id IS NULL)
               OR (? = 'inspection_due' AND COALESCE(v.inspection_expiry_date, '') != '' AND v.inspection_expiry_date <= ?)
               OR (? = 'inspection_soon' AND COALESCE(v.inspection_expiry_date, '') > ? AND v.inspection_expiry_date <= ?)
               OR (? = 'inspection_alert' AND COALESCE(v.inspection_expiry_date, '') != '' AND v.inspection_expiry_date <= ?)
               OR (? = 'obd_linked' AND COALESCE(v.gps_provider, 'APP_ONLY') != 'APP_ONLY' AND COALESCE(BTRIM(v.gps_device_id), '') != '')
               OR (? = 'obd_pending' AND COALESCE(v.gps_provider, 'APP_ONLY') != 'APP_ONLY' AND COALESCE(v.last_gps_source, '') != 'OBD_BLACKBOX')
               OR (? = 'app_gps' AND COALESCE(v.gps_provider, 'APP_ONLY') = 'APP_ONLY')
          )
    ";

    let page = query.page.unwrap_or(1).max(1);
    let per_page = query.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let (total, rows, idle_rows_opt, insp_rows) = tokio::try_join!(
        crate::db::query_scalar::<_, i64>(&format!("SELECT COUNT(DISTINCT v.id) {}", where_sql))
            .bind(&scoped_driver_id)
            .bind(&scoped_driver_id)
            .bind(&scoped_driver_id)
            .bind(&scoped_driver_id)
            .bind(&br_filter)
            .bind(&br_filter)
            .bind(&br_filter)
            .bind(&kw)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&st_filter)
            .bind(&st_filter)
            .bind(today)
            .bind(&st_filter)
            .bind(today)
            .bind(&st_filter)
            .bind(idle_threshold)
            .bind(&st_filter)
            .bind(&st_filter)
            .bind(today)
            .bind(&st_filter)
            .bind(today)
            .bind(&plus_30d_iso)
            .bind(&st_filter)
            .bind(&plus_30d_iso)
            .bind(&st_filter)
            .bind(&st_filter)
            .bind(&st_filter)
            .fetch_one(&state.db),
        crate::db::query(&format!(
            "SELECT sub.* FROM (
                SELECT DISTINCT ON (v.id) v.*, b.code AS branch_code,
                       d.id AS paired_driver_id, a.full_name AS paired_driver_name, a.phone AS paired_driver_phone
                {}
                ORDER BY v.id ASC
             ) sub
             ORDER BY
                CASE
                  WHEN COALESCE(sub.inspection_expiry_date, '') != '' AND sub.inspection_expiry_date <= ? THEN 0
                  WHEN COALESCE(sub.inspection_expiry_date, '') > ? AND sub.inspection_expiry_date <= ? THEN 1
                  ELSE 2
                END ASC,
                CASE WHEN COALESCE(sub.inspection_expiry_date, '') != '' AND sub.inspection_expiry_date <= ? THEN sub.inspection_expiry_date END ASC,
                REPLACE(sub.created_at, 'T', ' ') DESC, LENGTH(sub.id) DESC, sub.id DESC
             LIMIT ? OFFSET ?",
            where_sql
        ))
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(idle_threshold)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(today)
        .bind(&plus_30d_iso)
        .bind(&st_filter)
        .bind(&plus_30d_iso)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(today)
        .bind(today)
        .bind(&plus_30d_iso)
        .bind(&plus_30d_iso)
        .bind(per_page)
        .bind(offset)
        .fetch_all(&state.db),
        async {
            if auth.0.role == "R01" {
                crate::db::query(
                    "SELECT v.id, v.plate_no, v.model_name, v.idle_days
                     FROM vehicles v
                     WHERE v.idle_days >= ?
                       AND NOT EXISTS (
                           SELECT 1 FROM vehicle_maintenance_periods mp
                           WHERE mp.vehicle_id = v.id AND ? BETWEEN mp.from_date AND mp.to_date
                       )
                     ORDER BY v.idle_days DESC",
                )
                .bind(idle_threshold)
                .bind(today)
                .fetch_all(&state.db)
                .await
            } else {
                Ok(Vec::new())
            }
        },
        async {
            if auth.0.role == "R01" {
                crate::db::query(
                    "SELECT v.id, v.plate_no, v.model_name, v.inspection_expiry_date,
                            COALESCE(b.code, 'HN') AS branch_code,
                            EXISTS (
                                SELECT 1 FROM web_notifications wn
                                WHERE wn.ref_key = ('VEH_INSP_30D:' || v.id || ':' || v.inspection_expiry_date)
                            ) AS notif_exists
                     FROM vehicles v
                     LEFT JOIN branches b ON b.id = v.branch_id
                     WHERE COALESCE(v.inspection_expiry_date, '') != ''
                       AND v.inspection_expiry_date <= ?
                       AND (? = '' OR UPPER(b.code) = ? OR UPPER(v.branch_id) = ?)
                     ORDER BY v.inspection_expiry_date ASC, v.id ASC",
                )
                .bind(&plus_30d_iso)
                .bind(&br_filter)
                .bind(&br_filter)
                .bind(&br_filter)
                .fetch_all(&state.db)
                .await
            } else {
                Ok(Vec::new())
            }
        }
    )?;

    let veh_ids: Vec<String> = rows.iter().map(|r| r.get::<String, _>("id")).collect();
    let mut maints_by_veh: HashMap<String, Vec<MaintPeriodItem>> = HashMap::new();
    if !veh_ids.is_empty() {
        let all_maints = sqlx::query(
            "SELECT id, vehicle_id, maint_type, from_date, to_date, note
             FROM vehicle_maintenance_periods
             WHERE vehicle_id = ANY($1)
             ORDER BY REPLACE(created_at, 'T', ' ') DESC, from_date DESC, LENGTH(id) DESC, id DESC",
        )
        .bind(&veh_ids)
        .fetch_all(&state.db)
        .await?;

        for m in all_maints {
            let vid: String = m.get("vehicle_id");
            let mt: String = m.get("maint_type");
            maints_by_veh.entry(vid).or_default().push(MaintPeriodItem {
                id: m.get("id"),
                maint_kind: norm_maint_kind(&mt),
                maint_type: mt,
                from: m.get("from_date"),
                to: m.get("to_date"),
                note: m.get("note"),
            });
        }
    }

    let mut items = Vec::with_capacity(rows.len());
    for r in rows {
        let vid: String = r.get("id");
        let maints = maints_by_veh.remove(&vid).unwrap_or_default();
        items.push(map_vehicle_row_to_dto(r, maints, today, idle_threshold));
    }

    let idle_vehicles: Vec<serde_json::Value> = idle_rows_opt
        .into_iter()
        .map(|ir| {
            serde_json::json!({
                "id": ir.get::<String, _>("id"),
                "plate": ir.get::<String, _>("plate_no"),
                "model": ir.get::<String, _>("model_name"),
                "idleDays": ir.get::<i64, _>("idle_days"),
            })
        })
        .collect();

    let (inspection_alerts, inspection_due_count, inspection_soon_count) = if auth.0.role == "R01" {
        let mut alerts_out = Vec::with_capacity(insp_rows.len());
        let mut due_cnt = 0_i64;
        let mut soon_cnt = 0_i64;
        for ir in insp_rows {
            let vid: String = ir.get("id");
            let plate: String = ir.get("plate_no");
            let model: String = ir.get("model_name");
            let exp: String = ir.get("inspection_expiry_date");
            let br_code: String = ir.get("branch_code");
            let notif_exists: bool = ir.try_get("notif_exists").unwrap_or(false);
            let (days_left_opt, st) = compute_inspection_status(&exp, today);
            let days_left = days_left_opt.unwrap_or(0);
            if st == "DUE" {
                due_cnt += 1;
            } else if st == "EXPIRING_SOON" {
                soon_cnt += 1;
            }
            if !notif_exists {
                let ref_key = format!("VEH_INSP_30D:{}:{}", vid, exp);
                let (title_vi, title_ja, title_en) = if days_left <= 0 {
                    (
                        format!("🚨 Xe {} ({}) đã đến hạn đăng kiểm ({})", plate, model, exp),
                        format!("🚨 車両 {} ({}) 車検期限到来 ({})", plate, model, exp),
                        format!("🚨 Vehicle {} ({}) inspection due ({})", plate, model, exp),
                    )
                } else {
                    (
                        format!(
                            "⚠️ Xe {} ({}) sắp hết hạn đăng kiểm sau {} ngày ({})",
                            plate, model, days_left, exp
                        ),
                        format!(
                            "⚠️ 車両 {} ({}) 車検満了まで残り{}日 ({})",
                            plate, model, days_left, exp
                        ),
                        format!(
                            "⚠️ Vehicle {} ({}) inspection expires in {} days ({})",
                            plate, model, days_left, exp
                        ),
                    )
                };
                let _ = crate::db::query(
                    "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
                     VALUES (?, 'INSPECTION_EXPIRY', ?, ?, ?, ?, ?, ?, '/vehicles', ?)
                     ON CONFLICT (ref_key) DO NOTHING",
                )
                .bind(format!("NTF-{}", Uuid::new_v4()))
                .bind(&title_vi)
                .bind(&title_ja)
                .bind(&title_en)
                .bind(format!("Chi nhánh {} · Hạn đăng kiểm: {}", br_code, exp))
                .bind(format!("拠点 {} · 車検満了日: {}", br_code, exp))
                .bind(format!("Branch {} · Inspection expiry: {}", br_code, exp))
                .bind(&ref_key)
                .execute(&state.db)
                .await;
            }

            alerts_out.push(serde_json::json!({
                "id": vid,
                "plate": plate,
                "model": model,
                "branch": br_code,
                "inspection_expiry_date": exp,
                "inspection_days_left": days_left,
                "inspection_status": st,
            }));
        }
        (alerts_out, due_cnt, soon_cnt)
    } else {
        (Vec::new(), 0_i64, 0_i64)
    };

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page,
        "idle_vehicles": idle_vehicles,
        "inspection_alerts": inspection_alerts,
        "inspection_due_count": inspection_due_count,
        "inspection_soon_count": inspection_soon_count
    })))
}

async fn get_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<VehicleItemDto>>, ApiError> {
    if auth.0.role == "R02" {
        let did = auth.0.driver_id.as_deref().unwrap_or("");
        let owns: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM vehicles v
             WHERE v.id = ?
               AND (
                   EXISTS (SELECT 1 FROM driver_profiles dp WHERE dp.id = ? AND (dp.default_vehicle_id = v.id OR dp.today_vehicle_id = v.id))
                   OR EXISTS (SELECT 1 FROM bookings bk WHERE bk.driver_id = ? AND bk.vehicle_id = v.id)
               )",
        )
        .bind(&id)
        .bind(did)
        .bind(did)
        .fetch_one(&state.db)
        .await?;
        if owns == 0 {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
    } else if auth.0.role != "R01" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    let row = crate::db::query(
        "SELECT v.*, b.code AS branch_code,
                d.id AS paired_driver_id, a.full_name AS paired_driver_name, a.phone AS paired_driver_phone
         FROM vehicles v
         LEFT JOIN branches b ON b.id = v.branch_id
         LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
         LEFT JOIN accounts a ON a.id = d.account_id
         WHERE v.id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;

    Ok(api_ok(hydrate_vehicle_item(&state, row, 5).await?))
}

#[derive(Deserialize)]
pub struct UpsertVehicleReq {
    pub branch_id: String,
    pub plate_no: String,
    pub model_name: String,
    pub seats: i64,
    pub min_license: Option<String>,
    pub color_vi: Option<String>,
    pub current_odo_km: Option<i64>,
    pub inspection_expiry_date: Option<String>,
    pub gps_provider: Option<String>,
    pub gps_device_id: Option<String>,
    pub gps_sim_note: Option<String>,
    pub routing_profile: Option<String>,
    pub allow_toll_highway: Option<bool>,
    pub fuel_type: Option<String>,
    pub fuel_norm_l_per_100km: Option<f64>,
    pub fuel_price_ex_vat_vnd: Option<i64>,
}

#[derive(Deserialize)]
pub struct ObdTelemetryIngestReq {
    pub gps_device_id: Option<String>,
    pub plate_no: Option<String>,
    pub provider: Option<String>,
    pub lat: f64,
    pub lng: f64,
    pub speed_kmh: Option<f64>,
    pub current_odo_km: Option<i64>,
}

fn normalize_optional_iso_date(raw: Option<&str>) -> Result<String, ApiError> {
    let Some(val) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(String::new());
    };
    chrono::NaiveDate::parse_from_str(val, "%Y-%m-%d")
        .map(|d| d.format("%Y-%m-%d").to_string())
        .map_err(|_| ApiError::bad_request("MSG-COM-E01"))
}

async fn create_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertVehicleReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let plate = req.plate_no.trim().to_uppercase();
    if plate.is_empty() || req.model_name.trim().is_empty() || req.seats <= 0 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let inspection_expiry = normalize_optional_iso_date(req.inspection_expiry_date.as_deref())?;

    let dup: Option<String> =
        crate::db::query_scalar("SELECT id FROM vehicles WHERE UPPER(plate_no) = ? LIMIT 1")
            .bind(&plate)
            .fetch_optional(&state.db)
            .await?;
    if dup.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E03", "Duplicate plate_no"));
    }

    let min_lic = req
        .min_license
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(|s| s.trim().to_uppercase())
        .unwrap_or_else(|| suggested_min_license(req.seats).to_string());
    let color = req.color_vi.as_deref().unwrap_or("");
    let gps_provider = normalize_gps_provider(req.gps_provider.as_deref());
    let gps_device_id = if gps_provider == "APP_ONLY" {
        String::new()
    } else {
        req.gps_device_id
            .as_deref()
            .unwrap_or("")
            .trim()
            .to_uppercase()
    };
    if gps_provider != "APP_ONLY" && gps_device_id.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E02"));
    }
    if !gps_device_id.is_empty() {
        let dup_imei: Option<String> = crate::db::query_scalar(
            "SELECT id FROM vehicles WHERE UPPER(BTRIM(gps_device_id)) = UPPER(?) LIMIT 1",
        )
        .bind(&gps_device_id)
        .fetch_optional(&state.db)
        .await?;
        if dup_imei.is_some() {
            return Err(ApiError::conflict("MSG-WEB-E03", "Duplicate gps_device_id"));
        }
    }
    let gps_sim_note = if gps_provider == "APP_ONLY" {
        String::new()
    } else {
        req.gps_sim_note.as_deref().unwrap_or("").trim().to_string()
    };
    let routing_profile =
        normalize_routing_profile(req.routing_profile.as_deref(), req.seats, req.model_name.trim());
    let allow_toll: i64 = if req.allow_toll_highway.unwrap_or(true) { 1 } else { 0 };
    let fuel_type = if req
        .fuel_type
        .as_deref()
        .unwrap_or("GASOLINE")
        .trim()
        .eq_ignore_ascii_case("DIESEL")
    {
        "DIESEL".to_string()
    } else {
        "GASOLINE".to_string()
    };
    let default_norm = if req.seats >= 29 {
        22.0
    } else if req.seats >= 12 {
        14.5
    } else if req.seats <= 5 {
        9.5
    } else {
        13.0
    };
    let fuel_norm = req
        .fuel_norm_l_per_100km
        .filter(|v| *v > 0.0)
        .unwrap_or(default_norm);
    let fuel_price = req
        .fuel_price_ex_vat_vnd
        .filter(|v| *v > 0)
        .unwrap_or(if fuel_type == "DIESEL" { 17850 } else { 20843 });
    let id = crate::domain::compact_ids::next_compact_entity_id(&state.db, "vehicles", "V", 2).await?;
    let branch_id = resolve_branch_id(&state.db, Some(&req.branch_id)).await?;

    crate::db::query(
        "INSERT INTO vehicles (
            id, branch_id, plate_no, model_name, seats, min_license,
            color_vi, color_ja, color_en, current_odo_km, last_active_date, inspection_expiry_date,
            gps_provider, gps_device_id, gps_sim_note, routing_profile, allow_toll_highway,
            fuel_type, fuel_norm_l_per_100km, fuel_price_ex_vat_vnd
         )
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&branch_id)
    .bind(&plate)
    .bind(req.model_name.trim())
    .bind(req.seats)
    .bind(&min_lic)
    .bind(color)
    .bind(color)
    .bind(color)
    .bind(req.current_odo_km.unwrap_or(0))
    .bind(state.today_iso())
    .bind(&inspection_expiry)
    .bind(&gps_provider)
    .bind(&gps_device_id)
    .bind(&gps_sim_note)
    .bind(&routing_profile)
    .bind(allow_toll)
    .bind(&fuel_type)
    .bind(fuel_norm)
    .bind(fuel_price)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "id": id,
            "plate_no": plate,
            "min_license": min_lic,
            "inspection_expiry_date": inspection_expiry,
            "gps_provider": gps_provider,
            "gps_device_id": gps_device_id,
            "routing_profile": routing_profile,
            "allow_toll_highway": allow_toll != 0,
            "fuel_type": fuel_type,
            "fuel_norm_l_per_100km": fuel_norm,
            "fuel_price_ex_vat_vnd": fuel_price
        }),
    ))
}

async fn update_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpsertVehicleReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let plate = req.plate_no.trim().to_uppercase();
    let dup: Option<String> = crate::db::query_scalar(
        "SELECT id FROM vehicles WHERE UPPER(plate_no) = ? AND id != ? LIMIT 1",
    )
    .bind(&plate)
    .bind(&id)
    .fetch_optional(&state.db)
    .await?;
    if dup.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E03", "Duplicate plate_no"));
    }

    let min_lic = req
        .min_license
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(|s| s.trim().to_uppercase())
        .unwrap_or_else(|| suggested_min_license(req.seats).to_string());
    let color = req.color_vi.as_deref().unwrap_or("");
    let branch_id = resolve_branch_id(&state.db, Some(&req.branch_id)).await?;

    let existing_row = crate::db::query(
        "SELECT COALESCE(inspection_expiry_date, '') AS inspection_expiry_date,
                COALESCE(gps_provider, 'APP_ONLY') AS gps_provider,
                COALESCE(gps_device_id, '') AS gps_device_id,
                COALESCE(gps_sim_note, '') AS gps_sim_note,
                COALESCE(routing_profile, '') AS routing_profile,
                COALESCE(allow_toll_highway, 1) AS allow_toll_highway,
                COALESCE(fuel_type, 'GASOLINE') AS fuel_type,
                COALESCE(fuel_norm_l_per_100km, 13.0) AS fuel_norm_l_per_100km,
                COALESCE(fuel_price_ex_vat_vnd, 20843) AS fuel_price_ex_vat_vnd
         FROM vehicles WHERE id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;

    let inspection_expiry = if let Some(ref raw_exp) = req.inspection_expiry_date {
        normalize_optional_iso_date(Some(raw_exp.as_str()))?
    } else {
        existing_row.get::<String, _>("inspection_expiry_date")
    };

    let gps_provider = if req.gps_provider.is_some() {
        normalize_gps_provider(req.gps_provider.as_deref())
    } else {
        normalize_gps_provider(Some(&existing_row.get::<String, _>("gps_provider")))
    };

    let gps_device_id = if gps_provider == "APP_ONLY" {
        String::new()
    } else if let Some(ref raw_dev) = req.gps_device_id {
        raw_dev.trim().to_uppercase()
    } else {
        existing_row
            .get::<String, _>("gps_device_id")
            .trim()
            .to_uppercase()
    };

    if gps_provider != "APP_ONLY" && gps_device_id.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E02"));
    }
    if !gps_device_id.is_empty() {
        let dup_imei: Option<String> = crate::db::query_scalar(
            "SELECT id FROM vehicles WHERE UPPER(BTRIM(gps_device_id)) = UPPER(?) AND id != ? LIMIT 1",
        )
        .bind(&gps_device_id)
        .bind(&id)
        .fetch_optional(&state.db)
        .await?;
        if dup_imei.is_some() {
            return Err(ApiError::conflict("MSG-WEB-E03", "Duplicate gps_device_id"));
        }
    }

    let gps_sim_note = if gps_provider == "APP_ONLY" {
        String::new()
    } else if let Some(ref raw_sim) = req.gps_sim_note {
        raw_sim.trim().to_string()
    } else {
        existing_row.get::<String, _>("gps_sim_note")
    };

    let routing_profile = if req.routing_profile.is_some() {
        normalize_routing_profile(req.routing_profile.as_deref(), req.seats, req.model_name.trim())
    } else {
        let cur_rp = existing_row.get::<String, _>("routing_profile");
        normalize_routing_profile(Some(&cur_rp), req.seats, req.model_name.trim())
    };

    let allow_toll: i64 = match req.allow_toll_highway {
        Some(b) => if b { 1 } else { 0 },
        None => existing_row.get::<i64, _>("allow_toll_highway"),
    };
    let fuel_type = if let Some(ref ft) = req.fuel_type {
        if ft.trim().eq_ignore_ascii_case("DIESEL") {
            "DIESEL".to_string()
        } else {
            "GASOLINE".to_string()
        }
    } else {
        let cur_ft = existing_row.get::<String, _>("fuel_type");
        if cur_ft.trim().eq_ignore_ascii_case("DIESEL") {
            "DIESEL".to_string()
        } else {
            "GASOLINE".to_string()
        }
    };
    let fuel_norm = req
        .fuel_norm_l_per_100km
        .filter(|v| *v > 0.0)
        .unwrap_or_else(|| existing_row.get::<f64, _>("fuel_norm_l_per_100km").max(1.0));
    let fuel_price = req
        .fuel_price_ex_vat_vnd
        .filter(|v| *v >= 0)
        .unwrap_or_else(|| existing_row.get::<i64, _>("fuel_price_ex_vat_vnd").max(0));

    crate::db::query(
        "UPDATE vehicles
         SET branch_id = ?, plate_no = ?, model_name = ?, seats = ?, min_license = ?,
             color_vi = ?, color_ja = ?, color_en = ?, current_odo_km = ?, inspection_expiry_date = ?,
             gps_provider = ?, gps_device_id = ?, gps_sim_note = ?, routing_profile = ?, allow_toll_highway = ?,
             fuel_type = ?, fuel_norm_l_per_100km = ?, fuel_price_ex_vat_vnd = ?,
             last_gps_source = CASE WHEN ? = 'APP_ONLY' THEN 'APP_GPS' ELSE last_gps_source END
         WHERE id = ?",
    )
    .bind(&branch_id)
    .bind(&plate)
    .bind(req.model_name.trim())
    .bind(req.seats)
    .bind(&min_lic)
    .bind(color)
    .bind(color)
    .bind(color)
    .bind(req.current_odo_km.unwrap_or(0))
    .bind(&inspection_expiry)
    .bind(&gps_provider)
    .bind(&gps_device_id)
    .bind(&gps_sim_note)
    .bind(&routing_profile)
    .bind(allow_toll)
    .bind(&fuel_type)
    .bind(fuel_norm)
    .bind(fuel_price)
    .bind(&gps_provider)
    .bind(&id)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

#[derive(Deserialize, Default)]
pub struct RenewInspectionReq {
    pub next_expiry_date: Option<String>,
    pub add_months: Option<i64>,
}

async fn renew_vehicle_inspection(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    body: Option<Json<RenewInspectionReq>>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let req = body.map(|b| b.0).unwrap_or_default();
    let cur_row = crate::db::query(
        "SELECT plate_no, COALESCE(inspection_expiry_date, '') AS inspection_expiry_date FROM vehicles WHERE id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;

    let today_iso = state.active_today_iso().await;
    let cur_exp: String = cur_row.get("inspection_expiry_date");
    let next_exp = if let Some(ref custom) = req.next_expiry_date.as_ref().filter(|s| !s.trim().is_empty()) {
        normalize_optional_iso_date(Some(custom.as_str()))?
    } else {
        let months = req.add_months.unwrap_or(12).clamp(1, 36);
        let today_d = chrono::NaiveDate::parse_from_str(&today_iso, "%Y-%m-%d")
            .unwrap_or_else(|_| chrono::Utc::now().date_naive());
        let base_d = chrono::NaiveDate::parse_from_str(cur_exp.trim(), "%Y-%m-%d")
            .ok()
            .filter(|d| *d > today_d)
            .unwrap_or(today_d);
        (base_d + chrono::Duration::days(months * 30 + (months / 2)))
            .format("%Y-%m-%d")
            .to_string()
    };

    crate::db::query("UPDATE vehicles SET inspection_expiry_date = ? WHERE id = ?")
        .bind(&next_exp)
        .bind(&id)
        .execute(&state.db)
        .await?;

    // Clear stale inspection alerts for this vehicle
    let ref_prefix = format!("VEH_INSP_30D:{}:%", id);
    let _ = crate::db::query("DELETE FROM web_notifications WHERE ref_key LIKE ?")
        .bind(&ref_prefix)
        .execute(&state.db)
        .await;

    let (days_left, insp_status) = compute_inspection_status(&next_exp, &today_iso);
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "notifications".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "id": id,
            "plate_no": cur_row.get::<String, _>("plate_no"),
            "previous_expiry_date": cur_exp,
            "inspection_expiry_date": next_exp,
            "inspection_days_left": days_left,
            "inspection_status": insp_status,
        }),
    ))
}

#[derive(Deserialize)]
pub struct AddMaintReq {
    pub maint_type: String,
    pub from_date: String,
    pub to_date: String,
    pub note: Option<String>,
}

async fn add_maintenance(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(vehicle_id): Path<String>,
    Json(req): Json<AddMaintReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    validate_date_range(&req.from_date, &req.to_date)?;
    let mtype = match req.maint_type.trim().to_uppercase().as_str() {
        "REGISTRY" => "REGISTRY",
        "REPAINT" => "REPAINT",
        _ => "REPAIR",
    };

    let id = format!("MNT-{}", Uuid::new_v4());
    crate::db::query(
        "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
         VALUES (?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&vehicle_id)
    .bind(mtype)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .bind(req.note.as_deref().unwrap_or(""))
    .execute(&state.db)
    .await?;

    let impacted_rows = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.start_date, b.start_time, b.end_time,
                b.route_vi, b.customer_profile_id, b.requester_account_id, b.driver_id,
                COALESCE(v.plate_no, '') AS plate_no
         FROM bookings b
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         WHERE b.vehicle_id = ?
           AND b.status = 'CONFIRMED'
           AND NOT (b.end_date < ? OR b.start_date > ?)",
    )
    .bind(&vehicle_id)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .fetch_all(&state.db)
    .await?;

    let affected = crate::db::query(
        "UPDATE bookings
         SET status = 'NEED_SUB', color_state = 'YELLOW', is_substitute_bu = 1
         WHERE vehicle_id = ?
           AND status = 'CONFIRMED'
           AND NOT (end_date < ? OR start_date > ?)",
    )
    .bind(&vehicle_id)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .execute(&state.db)
    .await?
    .rows_affected();

    if affected > 0 {
        let plate_lbl: String = impacted_rows
            .first()
            .map(|r| r.get::<String, _>("plate_no"))
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| vehicle_id.clone());
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!(
            "⚠️ Xe {} bảo dưỡng — {} chuyến cần xe thay thế BU",
            plate_lbl, affected
        );
        let _ = crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'VEHICLE_MAINT', ?, ?, ?, ?, ?, ?, '/dispatch', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("⚠️ 車両 {} 整備ロック — {}件のBU手配が必要", plate_lbl, affected))
        .bind(format!("⚠️ Vehicle {} maintenance — {} trips need BU", plate_lbl, affected))
        .bind(format!("{} → {} · Loại {}", req.from_date, req.to_date, mtype))
        .bind(format!("{} → {} · {}", req.from_date, req.to_date, mtype))
        .bind(format!("{} -> {} · {}", req.from_date, req.to_date, mtype))
        .bind(format!("MAINT_BU:{}", id))
        .execute(&state.db)
        .await;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "VEHICLE_MAINT".to_string(),
            title_vi,
        });

        for r in &impacted_rows {
            let bid: String = r.get("id");
            let bno: String = r.get("booking_no");
            let pname: String = r.get("passenger_name");
            let sdate: String = r.get("start_date");
            let st: String = r.get("start_time");
            let et: String = r.get("end_time");
            let rvi: String = r.get("route_vi");
            let cprof: Option<String> = r.get("customer_profile_id");
            let req_acc: Option<String> = r.get("requester_account_id");
            let drv_id: Option<String> = r.get("driver_id");

            if cprof.is_some() || req_acc.is_some() {
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "NEED_SUB",
                        severity: "WARNING",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("⚠️ Đang bố trí xe thay thế BU (#{})", bno),
                        title_ja: format!("⚠️ 代替車両（BU）を手配中です（#{}）", bno),
                        title_en: format!("⚠️ Arranging substitute vehicle BU (#{})", bno),
                        body_vi: format!(
                            "Xe {} vào lịch bảo dưỡng ({}). Điều phối NORI đang xếp xe thay thế cho chuyến {} ({}–{}) · {}.",
                            plate_lbl, mtype, sdate, st, et, rvi
                        ),
                        body_ja: format!(
                            "車両 {} が整備対象となりました。{}（{}–{}）· {} の代替車両を手配中です。",
                            plate_lbl, sdate, st, et, rvi
                        ),
                        body_en: format!(
                            "Vehicle {} scheduled for maintenance. NORI Dispatch is assigning a substitute for {} ({}–{}) · {}.",
                            plate_lbl, sdate, st, et, rvi
                        ),
                    },
                )
                .await;
            }
            if let Some(ref did) = drv_id {
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(did),
                        notif_kind: "NEED_SUB",
                        severity: "WARNING",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("⚠️ Xe {} khóa bảo dưỡng — Chờ đổi xe BU (#{})", plate_lbl, bno),
                        title_ja: format!("⚠️ 車両 {} 整備ロック — BU手配待ち（#{}）", plate_lbl, bno),
                        title_en: format!("⚠️ Vehicle {} in maintenance — Awaiting BU (#{})", plate_lbl, bno),
                        body_vi: format!(
                            "Chuyến đón {} ngày {} ({}–{}) đang chờ Điều phối gán xe thay thế.",
                            pname, sdate, st, et
                        ),
                        body_ja: format!(
                            "{}様 {}（{}–{}）の運行は代替車両割当待ちです。",
                            pname, sdate, st, et
                        ),
                        body_en: format!(
                            "Trip for {} on {} ({}–{}) is awaiting substitute vehicle assignment.",
                            pname, sdate, st, et
                        ),
                    },
                )
                .await;
            }
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    if affected > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "maintenance_id": id,
            "affected_bookings_flagged_need_sub": affected
        }),
    ))
}

async fn remove_maintenance(
    State(state): State<AppState>,
    auth: AuthUser,
    Path((vehicle_id, maint_id)): Path<(String, String)>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("DELETE FROM vehicle_maintenance_periods WHERE id = ? AND vehicle_id = ?")
        .bind(&maint_id)
        .bind(&vehicle_id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "deleted": maint_id }),
    ))
}

#[derive(Deserialize)]
pub struct ScheduleWarmupReq {
    pub scheduled_date: String,
    pub note: Option<String>,
}

async fn schedule_warmup(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(vehicle_id): Path<String>,
    Json(req): Json<ScheduleWarmupReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let id = format!("WRM-{}", Uuid::new_v4());
    crate::db::query(
        "INSERT INTO vehicle_warmup_schedules (id, vehicle_id, scheduled_date, created_by_account_id, note)
         VALUES (?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&vehicle_id)
    .bind(req.scheduled_date.trim())
    .bind(&auth.0.sub)
    .bind(req.note.as_deref().unwrap_or("Nổ máy bảo quản ắc-quy 15 phút tại bãi"))
    .execute(&state.db)
    .await?;

    crate::db::query("UPDATE vehicles SET idle_days = 0, last_active_date = ? WHERE id = ?")
        .bind(req.scheduled_date.trim())
        .bind(&vehicle_id)
        .execute(&state.db)
        .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "warmup_id": id, "vehicle_id": vehicle_id }),
    ))
}

/// POST /api/v1/vehicles/obd-telemetry — Ingests real-time GPS & ODO telemetry from linked Vehicle OBD Blackboxes
/// (Vietmap Motrak, Bình Anh BA GPS, Viettel vTracking, etc.), matching primarily by `gps_device_id` (IMEI)
/// and secondarily by normalized alphanumeric `plate_no`.
async fn ingest_obd_telemetry(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<ObdTelemetryIngestReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if !(-90.0..=90.0).contains(&req.lat) || !(-180.0..=180.0).contains(&req.lng) {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let dev_id = req
        .gps_device_id
        .as_deref()
        .unwrap_or("")
        .trim()
        .to_uppercase();
    let norm_plate: String = req
        .plate_no
        .as_deref()
        .unwrap_or("")
        .chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .collect::<String>()
        .to_uppercase();

    if dev_id.is_empty() && norm_plate.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E02"));
    }

    let matched_row = if !dev_id.is_empty() {
        crate::db::query(
            "SELECT id, plate_no, current_odo_km, COALESCE(gps_provider, 'APP_ONLY') AS gps_provider
             FROM vehicles
             WHERE UPPER(BTRIM(gps_device_id)) = UPPER(?)
             LIMIT 1",
        )
        .bind(&dev_id)
        .fetch_optional(&state.db)
        .await?
    } else {
        None
    };

    let matched_row = match matched_row {
        Some(r) => r,
        None if !norm_plate.is_empty() => crate::db::query(
            "SELECT id, plate_no, current_odo_km, COALESCE(gps_provider, 'APP_ONLY') AS gps_provider
             FROM vehicles
             WHERE REGEXP_REPLACE(UPPER(plate_no), '[^A-Z0-9]', '', 'g') = ?
             LIMIT 1",
        )
        .bind(&norm_plate)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("No vehicle linked to gps_device_id or plate_no"))?,
        None => {
            return Err(ApiError::not_found(
                "No vehicle linked to provided gps_device_id",
            ))
        }
    };

    let vid: String = matched_row.get("id");
    let plate_no: String = matched_row.get("plate_no");
    let cur_odo: i64 = matched_row.get("current_odo_km");
    let cur_provider: String = matched_row.get("gps_provider");
    let next_odo = req
        .current_odo_km
        .map(|o| o.max(cur_odo))
        .unwrap_or(cur_odo);
    let spd = req.speed_kmh.unwrap_or(0.0).clamp(0.0, 180.0);
    let next_provider = if let Some(ref p) = req.provider {
        let np = normalize_gps_provider(Some(p.as_str()));
        if np != "APP_ONLY" {
            np
        } else if cur_provider != "APP_ONLY" {
            cur_provider
        } else {
            "OTHER_OBD".to_string()
        }
    } else if cur_provider != "APP_ONLY" {
        cur_provider
    } else {
        "OTHER_OBD".to_string()
    };

    crate::db::query(
        "UPDATE vehicles
         SET gps_lat = ?, gps_lng = ?, gps_speed_kmh = ?, current_odo_km = ?,
             gps_provider = ?,
             gps_device_id = CASE WHEN COALESCE(BTRIM(gps_device_id), '') = '' AND ? != '' THEN ? ELSE gps_device_id END,
             last_gps_source = 'OBD_BLACKBOX',
             last_gps_at = TO_CHAR(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD HH24:MI:SS'),
             updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')
         WHERE id = ?",
    )
    .bind(req.lat)
    .bind(req.lng)
    .bind(spd)
    .bind(next_odo)
    .bind(&next_provider)
    .bind(&dev_id)
    .bind(&dev_id)
    .bind(&vid)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::GpsUpdated {
        vehicle_id: vid.clone(),
        plate_no: plate_no.clone(),
        lat: req.lat,
        lng: req.lng,
        speed_kmh: spd,
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "vehicle_id": vid,
            "plate_no": plate_no,
            "gps_provider": next_provider,
            "gps_source": "OBD_BLACKBOX",
            "gps_linkage_status": "OBD_LIVE",
            "lat": req.lat,
            "lng": req.lng,
            "speed_kmh": spd,
            "current_odo_km": next_odo
        }),
    ))
}

#[cfg(test)]
mod tests {
    use super::{
        compute_gps_linkage_status, normalize_gps_provider, suggested_routing_profile,
    };

    #[test]
    fn vehicle_routing_profile_and_obd_linkage_rules_work() {
        assert_eq!(
            suggested_routing_profile(4, "Toyota Camry 2.5Q"),
            "CAR_LOW_SEDAN"
        );
        assert_eq!(
            suggested_routing_profile(5, "Toyota Corolla Cross"),
            "CAR_SUV_MPV"
        );
        assert_eq!(
            suggested_routing_profile(7, "Toyota Innova Cross"),
            "CAR_SUV_MPV"
        );
        assert_eq!(
            suggested_routing_profile(16, "Ford Transit Luxury"),
            "MINIBUS_16"
        );
        assert_eq!(
            suggested_routing_profile(29, "Hyundai County 29"),
            "COACH_29_45"
        );

        assert_eq!(normalize_gps_provider(None), "APP_ONLY");
        assert_eq!(
            normalize_gps_provider(Some("vietmap_motrak")),
            "VIETMAP_MOTRAK"
        );
        assert_eq!(
            compute_gps_linkage_status("APP_ONLY", "", "APP_GPS"),
            "APP_GPS"
        );
        assert_eq!(
            compute_gps_linkage_status("VIETMAP_MOTRAK", "867123059912345", "APP_GPS"),
            "OBD_PENDING"
        );
        assert_eq!(
            compute_gps_linkage_status("VIETMAP_MOTRAK", "867123059912345", "OBD_BLACKBOX"),
            "OBD_LIVE"
        );
    }
}
