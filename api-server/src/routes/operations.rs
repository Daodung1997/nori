use std::collections::{HashMap, HashSet};
use std::sync::Mutex;

static LAST_OPS_ENSURED_KEY: Mutex<String> = Mutex::new(String::new());
static ENSURED_BASELINE_DATES: Mutex<Option<HashSet<String>>> = Mutex::new(None);

pub fn invalidate_operations_cache() {
    if let Ok(mut g) = LAST_OPS_ENSURED_KEY.lock() {
        g.clear();
    }
    if let Ok(mut g) = ENSURED_BASELINE_DATES.lock() {
        *g = None;
    }
}

async fn ensure_operational_checkins_and_morning_alerts_cached(
    state: &AppState,
    today_iso: &str,
) -> Result<(), ApiError> {
    if state.is_test_schema {
        return ensure_operational_checkins_and_morning_alerts(&state.db, today_iso).await;
    }
    let vn_now = chrono::Utc::now() + chrono::Duration::hours(7);
    let vn_hour: u32 = vn_now.format("%H").to_string().parse().unwrap_or(8);
    let cache_key = format!("{}:{}:{}", today_iso, vn_hour >= 5, vn_hour >= 6);
    if LAST_OPS_ENSURED_KEY
        .lock()
        .map(|g| *g == cache_key)
        .unwrap_or(false)
    {
        return Ok(());
    }
    ensure_operational_checkins_and_morning_alerts(&state.db, today_iso).await?;
    if let Ok(mut g) = LAST_OPS_ENSURED_KEY.lock() {
        *g = cache_key;
    }
    if let Ok(mut g) = ENSURED_BASELINE_DATES.lock() {
        g.get_or_insert_with(HashSet::new)
            .insert(today_iso.to_string());
    }
    Ok(())
}

use axum::{
    extract::{Path, Query, State},
    routing::{get, patch, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Postgres, QueryBuilder, Row};
use tokio::sync::broadcast;
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    domain::validation::{dates_between, parse_date, parse_hhmm},
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    routes::dispatch::extract_or_derive_pickup_dropoff,
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/driver/check-in", post(driver_check_in))
        .route("/driver/check-ins", get(get_driver_check_ins))
        .route("/check-ins", get(list_admin_check_ins))
        .route(
            "/dispatch/available-drivers-matrix",
            get(get_available_drivers_matrix),
        )
        .route(
            "/dispatch/available-vehicles-matrix",
            get(get_available_vehicles_matrix),
        )
        .route("/morning-alerts", get(list_morning_alerts))
        .route("/morning-alerts/run-scan", post(trigger_morning_scan))
        .route("/morning-alerts/read-all", post(mark_all_morning_alerts_read))
        .route("/morning-alerts/{id}/read", patch(mark_morning_alert_read))
        .route(
            "/morning-alerts/{id}/call-action",
            post(record_morning_alert_call_action),
        )
}

const VN_LANDMARKS: &[((f64, f64), &str)] = &[
    ((21.2187, 105.8042), "Sân bay Nội Bài T2"),
    ((21.2985, 105.6512), "KCN Thăng Long III (Vĩnh Phúc)"),
    ((20.9235, 106.0512), "KCN Thăng Long II (Hưng Yên)"),
    ((21.1186, 105.7812), "KCN Thăng Long (Đông Anh)"),
    ((21.0321, 105.8126), "Lotte Center Hà Nội · Ba Đình"),
    ((21.0315, 105.8138), "Vinhomes Metropolis Liễu Giai"),
    ((21.0342, 105.8112), "Đào Tấn · Ba Đình"),
    ((21.0357, 105.8095), "Linh Lang · Ba Đình"),
    ((21.0313, 105.8194), "Kim Mã · Ba Đình"),
    ((21.0185, 105.8427), "Trần Nhân Tông · Hai Bà Trưng"),
    ((21.0114, 105.8492), "Bà Triệu · Hai Bà Trưng"),
    ((21.0285, 105.8542), "Trung tâm Hoàn Kiếm · Hà Nội"),
    ((21.0662, 105.8215), "Tây Hồ · Ciputra"),
    ((21.0168, 105.7838), "Keangnam · Phạm Hùng"),
    ((21.0195, 105.7783), "Mỹ Đình · Nam Từ Liêm"),
    ((21.0308, 105.7828), "Duy Tân · Cầu Giấy"),
    ((21.0079, 105.7998), "Trần Duy Hưng · Trung Hòa"),
    ((21.0198, 105.8091), "Nguyễn Chí Thanh · Đống Đa"),
    ((21.0028, 105.8152), "Royal City · Thanh Xuân"),
    ((20.9845, 105.7695), "Tố Hữu · Hà Đông"),
    ((21.0272, 105.8992), "AEON Mall · Long Biên"),
    ((21.1842, 105.7584), "KCN Quang Minh · Mê Linh"),
    ((21.0067, 105.5339), "KCNC Hòa Lạc"),
    ((21.1982, 105.9615), "KCN Yên Phong · Bắc Ninh"),
    ((21.0885, 105.9682), "KCN VSIP · Bắc Ninh"),
    ((21.1578, 106.1322), "KCN Quế Võ · Bắc Ninh"),
    ((20.9125, 106.6710), "KCN VSIP · Hải Phòng"),
    ((20.8672, 106.5825), "KCN Tràng Duệ · Hải Phòng"),
    ((20.9102, 106.5784), "KCN Nomura · Hải Phòng"),
    ((20.8354, 106.7621), "KCN Đình Vũ · Hải Phòng"),
    ((20.8615, 106.6835), "Trung tâm Ngô Quyền · Hải Phòng"),
];

pub fn haversine_km(lat1: f64, lng1: f64, lat2: f64, lng2: f64) -> f64 {
    let r = 6371.0_f64;
    let d_lat = (lat2 - lat1).to_radians();
    let d_lng = (lng2 - lng1).to_radians();
    let a = (d_lat / 2.0).sin().powi(2)
        + lat1.to_radians().cos() * lat2.to_radians().cos() * (d_lng / 2.0).sin().powi(2);
    let c = 2.0 * a.sqrt().atan2((1.0 - a).max(0.0).sqrt());
    r * c
}

pub fn estimate_road_distance_and_eta(lat1: f64, lng1: f64, lat2: f64, lng2: f64) -> (f64, i64) {
    let straight_km = haversine_km(lat1, lng1, lat2, lng2);
    let road_km = ((straight_km * 1.32) * 10.0).round() / 10.0;
    let eta_mins = ((road_km / 32.0) * 60.0).ceil().max(5.0) as i64;
    (road_km.max(0.1), eta_mins)
}

pub fn describe_vietnam_gps(lat: f64, lng: f64) -> String {
    let mut best_name = "Khu vực vận hành miền Bắc";
    let mut best_dist = f64::MAX;
    for ((lm_lat, lm_lng), label) in VN_LANDMARKS {
        let d = haversine_km(lat, lng, *lm_lat, *lm_lng);
        if d < best_dist {
            best_dist = d;
            best_name = label;
        }
    }
    if best_dist <= 1.2 {
        format!("{} ({:.5}, {:.5})", best_name, lat, lng)
    } else if best_dist <= 18.0 {
        format!("Gần {} (~{:.1}km · {:.5}, {:.5})", best_name, best_dist, lat, lng)
    } else {
        format!("GPS {:.5}, {:.5}", lat, lng)
    }
}

fn live_vietnam_now_parts(state: &AppState) -> (String, String, String) {
    let vn = chrono::Utc::now() + chrono::Duration::hours(7);
    let date = if state.is_live_today_mode() {
        vn.format("%Y-%m-%d").to_string()
    } else {
        state.today_iso()
    };
    let time = vn.format("%H:%M:%S").to_string();
    let dt = format!("{} {}", date, time);
    (date, time, dt)
}

fn live_vietnam_timestamp_str() -> String {
    (chrono::Utc::now() + chrono::Duration::hours(7))
        .format("%Y-%m-%d %H:%M:%S")
        .to_string()
}

#[derive(Serialize, Clone)]
pub struct DriverCheckInDto {
    pub id: String,
    pub driver_id: String,
    pub account_id: String,
    pub driver_name: String,
    pub driver_phone: String,
    pub branch: String,
    pub branch_id: String,
    pub vehicle_id: Option<String>,
    pub plate_no: String,
    pub checkin_date: String,
    pub checkin_time: String,
    pub checkin_datetime: String,
    pub app_lat: f64,
    pub app_lng: f64,
    pub app_address: String,
    pub vehicle_lat: f64,
    pub vehicle_lng: f64,
    pub vehicle_address: String,
    pub distance_app_to_vehicle_m: i64,
    pub note: String,
}

fn row_to_checkin_dto(r: &sqlx::postgres::PgRow) -> DriverCheckInDto {
    DriverCheckInDto {
        id: r.get("id"),
        driver_id: r.get("driver_id"),
        account_id: r.get("account_id"),
        driver_name: r.get("driver_name"),
        driver_phone: crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("driver_phone")),
        branch: r
            .try_get::<Option<String>, _>("branch_code")
            .ok()
            .flatten()
            .unwrap_or_else(|| "HN".to_string()),
        branch_id: r.get("branch_id"),
        vehicle_id: r.get("vehicle_id"),
        plate_no: r.get("plate_no"),
        checkin_date: r.get("checkin_date"),
        checkin_time: r.get("checkin_time"),
        checkin_datetime: r.get("checkin_datetime"),
        app_lat: r.get("app_lat"),
        app_lng: r.get("app_lng"),
        app_address: r.get("app_address"),
        vehicle_lat: r.get("vehicle_lat"),
        vehicle_lng: r.get("vehicle_lng"),
        vehicle_address: r.get("vehicle_address"),
        distance_app_to_vehicle_m: r.get("distance_app_to_vehicle_m"),
        note: r.get("note"),
    }
}

#[derive(Deserialize)]
pub struct DriverCheckInReq {
    pub app_lat: Option<f64>,
    pub app_lng: Option<f64>,
    pub app_address: Option<String>,
    pub vehicle_id: Option<String>,
    pub driver_id: Option<String>,
    pub note: Option<String>,
}

/// POST /api/v1/driver/check-in — Driver App daily shift check-in recording employee, YYYY-MM-DD, HH:MM:SS, App GPS, and Vehicle GPS
async fn driver_check_in(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<DriverCheckInReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let _ = state.active_today_iso().await;
    let target_driver_id = if auth.0.role == "R01" {
        req.driver_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?
            .to_string()
    } else {
        auth.require_driver()?.to_string()
    };

    let drv_row = crate::db::query(
        "SELECT d.id, d.account_id, d.branch_id, d.default_vehicle_id, d.today_vehicle_id,
                d.gps_lat AS drv_gps_lat, d.gps_lng AS drv_gps_lng,
                a.full_name, a.phone, COALESCE(br.code, 'HN') AS branch_code
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN branches br ON br.id = d.branch_id
         WHERE d.id = ?",
    )
    .bind(&target_driver_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Driver not found"))?;

    let (checkin_date, checkin_time, checkin_datetime) = live_vietnam_now_parts(&state);
    let account_id: String = drv_row.get("account_id");
    let driver_name: String = drv_row.get("full_name");
    let driver_phone_plain = crate::domain::crypto_vault::decrypt_phone(&drv_row.get::<String, _>("phone"));
    let driver_phone_enc = crate::domain::crypto_vault::encrypt_phone(&driver_phone_plain)?;
    let branch_id: String = drv_row.get("branch_id");
    let branch_code: String = drv_row.get("branch_code");

    // Resolve active vehicle: explicit vehicle_id -> today's scheduled booking vehicle -> today_vehicle_id -> default_vehicle_id
    let mut resolved_vid: Option<String> = req
        .vehicle_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string);

    if resolved_vid.is_none() {
        resolved_vid = crate::db::query_scalar(
            "SELECT vehicle_id
             FROM bookings
             WHERE driver_id = ?
               AND vehicle_id IS NOT NULL
               AND NOT (end_date < ? OR start_date > ?)
               AND status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
             ORDER BY start_time ASC
             LIMIT 1",
        )
        .bind(&target_driver_id)
        .bind(&checkin_date)
        .bind(&checkin_date)
        .fetch_optional(&state.db)
        .await?
        .flatten();
    }
    if resolved_vid.is_none() {
        resolved_vid = drv_row
            .get::<Option<String>, _>("today_vehicle_id")
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                drv_row
                    .get::<Option<String>, _>("default_vehicle_id")
                    .filter(|s| !s.trim().is_empty())
            });
    }

    let default_branch_pt = if branch_code.eq_ignore_ascii_case("HP") {
        (20.8615, 106.6835)
    } else {
        (21.0285, 105.8542)
    };

    let (vehicle_id, plate_no, vehicle_lat, vehicle_lng) = if let Some(ref vid) = resolved_vid {
        if let Some(vr) = crate::db::query(
            "SELECT id, plate_no, gps_lat, gps_lng FROM vehicles WHERE id = ?",
        )
        .bind(vid)
        .fetch_optional(&state.db)
        .await?
        {
            (
                Some(vr.get::<String, _>("id")),
                vr.get::<String, _>("plate_no"),
                vr.get::<f64, _>("gps_lat"),
                vr.get::<f64, _>("gps_lng"),
            )
        } else {
            (None, "Chưa gán xe".to_string(), default_branch_pt.0, default_branch_pt.1)
        }
    } else {
        (None, "Chưa gán xe".to_string(), default_branch_pt.0, default_branch_pt.1)
    };

    let app_lat = req
        .app_lat
        .filter(|v| (-90.0..=90.0).contains(v) && v.abs() > 0.001)
        .unwrap_or(vehicle_lat);
    let app_lng = req
        .app_lng
        .filter(|v| (-180.0..=180.0).contains(v) && v.abs() > 0.001)
        .unwrap_or(vehicle_lng);

    let app_address = req
        .app_address
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .unwrap_or_else(|| describe_vietnam_gps(app_lat, app_lng));
    let vehicle_address = describe_vietnam_gps(vehicle_lat, vehicle_lng);
    let dist_m = (haversine_km(app_lat, app_lng, vehicle_lat, vehicle_lng) * 1000.0).round() as i64;
    let note = req.note.as_deref().unwrap_or("").trim().to_string();

    let short_hex = Uuid::new_v4().simple().to_string()[..8].to_uppercase();
    let ci_id = format!("CHK-{}-{}", checkin_date.replace('-', ""), short_hex);

    crate::db::query(
        "INSERT INTO driver_checkins (
            id, driver_id, account_id, driver_name, driver_phone, branch_id,
            vehicle_id, plate_no, checkin_date, checkin_time, checkin_datetime,
            app_lat, app_lng, app_address, vehicle_lat, vehicle_lng, vehicle_address,
            distance_app_to_vehicle_m, note
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&ci_id)
    .bind(&target_driver_id)
    .bind(&account_id)
    .bind(&driver_name)
    .bind(&driver_phone_enc)
    .bind(&branch_id)
    .bind(&vehicle_id)
    .bind(&plate_no)
    .bind(&checkin_date)
    .bind(&checkin_time)
    .bind(&checkin_datetime)
    .bind(app_lat)
    .bind(app_lng)
    .bind(&app_address)
    .bind(vehicle_lat)
    .bind(vehicle_lng)
    .bind(&vehicle_address)
    .bind(dist_m)
    .bind(&note)
    .execute(&state.db)
    .await?;

    crate::db::query(
        "UPDATE driver_profiles
         SET gps_lat = ?, gps_lng = ?, gps_address = ?, gps_updated_at = ?
         WHERE id = ?",
    )
    .bind(app_lat)
    .bind(app_lng)
    .bind(&app_address)
    .bind(&checkin_datetime)
    .bind(&target_driver_id)
    .execute(&state.db)
    .await?;

    crate::db::query(
        "UPDATE morning_noshow_alerts
         SET driver_checked_in = 1, driver_checkin_time = ?
         WHERE alert_date = ? AND driver_id = ?",
    )
    .bind(&checkin_time)
    .bind(&checkin_date)
    .bind(&target_driver_id)
    .execute(&state.db)
    .await?;

    let dto = DriverCheckInDto {
        id: ci_id,
        driver_id: target_driver_id,
        account_id,
        driver_name,
        driver_phone: driver_phone_plain,
        branch: branch_code,
        branch_id,
        vehicle_id,
        plate_no,
        checkin_date,
        checkin_time,
        checkin_datetime,
        app_lat,
        app_lng,
        app_address,
        vehicle_lat,
        vehicle_lng,
        vehicle_address,
        distance_app_to_vehicle_m: dist_m,
        note,
    };

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "checkins".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "checked_in": true,
            "checkin": dto,
        }),
    ))
}

#[derive(Deserialize)]
pub struct DriverCheckInHistoryQuery {
    pub limit: Option<i64>,
}

/// GET /api/v1/driver/check-ins — Logged-in driver's today check-in status & recent history
async fn get_driver_check_ins(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DriverCheckInHistoryQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let driver_id = auth.require_driver()?.to_string();
    let today_iso = state.active_today_iso().await;
    let limit = q.limit.unwrap_or(20).clamp(1, 100);

    let rows = crate::db::query(
        "SELECT dci.*, br.code AS branch_code
         FROM driver_checkins dci
         LEFT JOIN branches br ON br.id = dci.branch_id
         WHERE dci.driver_id = ?
         ORDER BY dci.checkin_date DESC, dci.checkin_time DESC, dci.created_at DESC
         LIMIT ?",
    )
    .bind(&driver_id)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let history: Vec<DriverCheckInDto> = rows.iter().map(row_to_checkin_dto).collect();
    let today_checkin = history
        .iter()
        .find(|c| c.checkin_date == today_iso)
        .cloned();

    Ok(api_ok(serde_json::json!({
        "today_date": today_iso,
        "checked_in_today": today_checkin.is_some(),
        "today_checkin": today_checkin,
        "history": history,
    })))
}

#[derive(Deserialize)]
pub struct AdminCheckInsQuery {
    pub date: Option<String>,
    pub from_date: Option<String>,
    pub to_date: Option<String>,
    pub branch: Option<String>,
    pub status: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

/// GET /api/v1/check-ins — Web Admin Check-In Roster (highlighting un-checked-in drivers) + Paginated Check-In Audit History
async fn list_admin_check_ins(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<AdminCheckInsQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    ensure_operational_checkins_and_morning_alerts_cached(&state, &today_iso).await?;

    let target_date = q
        .date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();
    let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(
        &state,
        &target_date,
        &target_date,
    )
    .await;
    let branch_filter = q
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));
    let status_filter = q
        .status
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("all")
        .to_lowercase();
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(30).clamp(1, 200);
    let offset = (page - 1) * per_page;

    // 1. Build full driver check-in roster on `target_date`
    let mut drv_qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT d.id, d.account_id, d.branch_id, d.license_class, d.spoken_langs_csv,
                d.gps_lat, d.gps_lng, d.gps_address, d.gps_updated_at,
                a.full_name, a.phone, a.email, COALESCE(br.code, 'HN') AS branch_code,
                COALESCE(v.plate_no, '') AS default_plate, COALESCE(v.model_name, '') AS vehicle_model,
                COALESCE(v.gps_lat, d.gps_lat) AS veh_gps_lat, COALESCE(v.gps_lng, d.gps_lng) AS veh_gps_lng
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN branches br ON br.id = d.branch_id
         LEFT JOIN vehicles v ON v.id = COALESCE(d.today_vehicle_id, d.default_vehicle_id)
         WHERE a.status = 'ACTIVE'",
    );
    if let Some(br) = branch_filter {
        drv_qb
            .push(" AND (UPPER(br.code) = UPPER(")
            .push_bind(br)
            .push(") OR UPPER(d.branch_id) = UPPER(")
            .push_bind(br)
            .push("))");
    }
    if let Some(kw) = search_kw {
        let pat = format!("%{}%", kw.to_lowercase());
        drv_qb
            .push(" AND (LOWER(a.full_name) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(a.phone) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(d.id) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(COALESCE(v.plate_no, '')) LIKE ")
            .push_bind(pat)
            .push(")");
    }
    drv_qb.push(" ORDER BY a.full_name ASC");

    let from_d = q
        .from_date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let to_d = q
        .to_date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    fn push_history_filters<'a>(
        qb: &mut QueryBuilder<'a, Postgres>,
        target_date: &'a str,
        from_d: Option<&'a str>,
        to_d: Option<&'a str>,
        branch_filter: Option<&'a str>,
        search_kw: Option<&'a str>,
    ) {
        if from_d.is_some() || to_d.is_some() {
            if let Some(fd) = from_d {
                qb.push(" AND dci.checkin_date >= ").push_bind(fd);
            }
            if let Some(td) = to_d {
                qb.push(" AND dci.checkin_date <= ").push_bind(td);
            }
        } else {
            qb.push(" AND dci.checkin_date <= ").push_bind(target_date);
        }
        if let Some(br) = branch_filter {
            qb.push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(dci.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            qb.push(" AND (LOWER(dci.driver_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(dci.driver_phone) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(dci.driver_id) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(dci.plate_no) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(dci.app_address) LIKE ")
                .push_bind(pat)
                .push(")");
        }
    }

    let mut h_count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT COUNT(*)
         FROM driver_checkins dci
         LEFT JOIN branches br ON br.id = dci.branch_id
         WHERE 1=1",
    );
    push_history_filters(
        &mut h_count_qb,
        &target_date,
        from_d,
        to_d,
        branch_filter,
        search_kw,
    );

    let mut h_list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT dci.*, br.code AS branch_code
         FROM driver_checkins dci
         LEFT JOIN branches br ON br.id = dci.branch_id
         WHERE 1=1",
    );
    push_history_filters(
        &mut h_list_qb,
        &target_date,
        from_d,
        to_d,
        branch_filter,
        search_kw,
    );
    h_list_qb
        .push(" ORDER BY dci.checkin_date DESC, dci.checkin_time DESC, dci.created_at DESC LIMIT ")
        .push_bind(per_page)
        .push(" OFFSET ")
        .push_bind(offset);

    let (drv_rows, day_ci_rows, day_bks, leave_vec, history_total, history_rows) = tokio::try_join!(
        drv_qb.build().fetch_all(&state.db),
        crate::db::query(
            "SELECT dci.*, br.code AS branch_code
             FROM driver_checkins dci
             LEFT JOIN branches br ON br.id = dci.branch_id
             WHERE dci.checkin_date = ?
             ORDER BY dci.checkin_time ASC",
        )
        .bind(&target_date)
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT b.driver_id, b.booking_no, b.start_time, b.end_time, b.passenger_name,
                    b.route_vi, COALESCE(v.plate_no, '') AS plate_no
             FROM bookings b
             LEFT JOIN vehicles v ON v.id = b.vehicle_id
             WHERE b.driver_id IS NOT NULL
               AND NOT (b.end_date < ? OR b.start_date > ?)
               AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
             ORDER BY b.start_time ASC",
        )
        .bind(&target_date)
        .bind(&target_date)
        .fetch_all(&state.db),
        crate::db::query_scalar::<_, String>(
            "SELECT driver_id FROM driver_leave_periods WHERE NOT (to_date < ? OR from_date > ?)",
        )
        .bind(&target_date)
        .bind(&target_date)
        .fetch_all(&state.db),
        h_count_qb.build_query_scalar::<i64>().fetch_one(&state.db),
        h_list_qb.build().fetch_all(&state.db),
    )?;

    let mut latest_ci_map: HashMap<String, DriverCheckInDto> = HashMap::new();
    let mut ci_count_map: HashMap<String, usize> = HashMap::new();
    for r in &day_ci_rows {
        let dto = row_to_checkin_dto(r);
        *ci_count_map.entry(dto.driver_id.clone()).or_insert(0) += 1;
        latest_ci_map.insert(dto.driver_id.clone(), dto);
    }

    let mut drv_trips_map: HashMap<String, Vec<serde_json::Value>> = HashMap::new();
    for bk in day_bks {
        let did: String = bk.get("driver_id");
        drv_trips_map
            .entry(did)
            .or_default()
            .push(serde_json::json!({
                "booking_no": bk.get::<String, _>("booking_no"),
                "start_time": bk.get::<String, _>("start_time"),
                "end_time": bk.get::<String, _>("end_time"),
                "passenger_name": bk.get::<String, _>("passenger_name"),
                "route_vi": bk.get::<String, _>("route_vi"),
                "plate_no": bk.get::<String, _>("plate_no"),
            }));
    }

    let leave_ids: HashSet<String> = leave_vec.into_iter().collect();

    let mut total_drivers = 0_i64;
    let mut checked_in_count = 0_i64;
    let mut not_checked_in_count = 0_i64;
    let mut scheduled_today_count = 0_i64;
    let mut scheduled_not_checked_in_count = 0_i64;
    let mut far_from_vehicle_count = 0_i64;

    let mut roster_items: Vec<(i32, String, serde_json::Value)> = Vec::new();
    for dr in drv_rows {
        let did: String = dr.get("id");
        let name: String = dr.get("full_name");
        let ci = latest_ci_map.get(&did).cloned();
        let is_checked_in = ci.is_some();
        let is_far_from_vehicle = ci
            .as_ref()
            .map(|c| c.distance_app_to_vehicle_m > 500)
            .unwrap_or(false);
        let on_leave = leave_ids.contains(&did);
        let trips = drv_trips_map.remove(&did).unwrap_or_default();
        let has_trip = !trips.is_empty();

        total_drivers += 1;
        if is_checked_in {
            checked_in_count += 1;
            if is_far_from_vehicle {
                far_from_vehicle_count += 1;
            }
        } else {
            not_checked_in_count += 1;
        }
        if has_trip {
            scheduled_today_count += 1;
            if !is_checked_in {
                scheduled_not_checked_in_count += 1;
            }
        }

        let include_in_roster = match status_filter.as_str() {
            "checked_in" => is_checked_in,
            "not_checked_in" => !is_checked_in,
            "scheduled_not_checked_in" => has_trip && !is_checked_in,
            "far_from_vehicle" => is_far_from_vehicle,
            _ => true,
        };
        if !include_in_roster {
            continue;
        }

        let gps_lat: f64 = dr.get("gps_lat");
        let gps_lng: f64 = dr.get("gps_lng");
        let raw_gps_addr: String = dr.get("gps_address");
        let gps_address = if raw_gps_addr.trim().is_empty() {
            describe_vietnam_gps(gps_lat, gps_lng)
        } else {
            raw_gps_addr
        };
        let veh_lat: f64 = dr.get("veh_gps_lat");
        let veh_lng: f64 = dr.get("veh_gps_lng");

        let priority = if has_trip && !is_checked_in {
            0 // Highest alert: Scheduled trip today & NOT checked in!
        } else if !is_checked_in && !on_leave {
            1 // Available driver NOT checked in
        } else if !is_checked_in {
            2 // On leave & not checked in
        } else {
            3 // Checked in
        };

        let first_trip = trips.first().cloned();
        roster_items.push((
            priority,
            name.clone(),
            serde_json::json!({
                "driver_id": did,
                "driver_name": name,
                "driver_phone": crate::domain::crypto_vault::decrypt_phone(&dr.get::<String, _>("phone")),
                "email": dr.get::<String, _>("email"),
                "branch": dr.get::<String, _>("branch_code"),
                "license_class": dr.get::<String, _>("license_class"),
                "default_plate": dr.get::<String, _>("default_plate"),
                "vehicle_model": dr.get::<String, _>("vehicle_model"),
                "gps_lat": gps_lat,
                "gps_lng": gps_lng,
                "gps_address": gps_address,
                "vehicle_gps_lat": veh_lat,
                "vehicle_gps_lng": veh_lng,
                "vehicle_gps_address": describe_vietnam_gps(veh_lat, veh_lng),
                "on_leave": on_leave,
                "has_trip_today": has_trip,
                "trip_count_today": trips.len(),
                "first_trip_time": first_trip.as_ref().and_then(|t| t["start_time"].as_str()),
                "first_booking_no": first_trip.as_ref().and_then(|t| t["booking_no"].as_str()),
                "first_route": first_trip.as_ref().and_then(|t| t["route_vi"].as_str()),
                "trips_today": trips,
                "checked_in": is_checked_in,
                "checkin_count_today": ci_count_map.get(&did).copied().unwrap_or(0),
                "checkin": ci,
            }),
        ));
    }

    roster_items.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.cmp(&b.1)));
    let roster: Vec<serde_json::Value> = roster_items.into_iter().map(|(_, _, v)| v).collect();
    let history_items: Vec<DriverCheckInDto> = history_rows.iter().map(row_to_checkin_dto).collect();

    Ok(api_ok(serde_json::json!({
        "date": target_date,
        "summary": {
            "total_drivers": total_drivers,
            "checked_in_count": checked_in_count,
            "not_checked_in_count": not_checked_in_count,
            "scheduled_today_count": scheduled_today_count,
            "scheduled_not_checked_in_count": scheduled_not_checked_in_count,
            "far_from_vehicle_count": far_from_vehicle_count,
        },
        "roster": roster,
        "history": {
            "items": history_items,
            "total": history_total,
            "page": page,
            "per_page": per_page,
        }
    })))
}

#[derive(Deserialize)]
pub struct AvailableDriversMatrixQuery {
    pub from_date: Option<String>,
    pub days: Option<i64>,
    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub branch: Option<String>,
    pub min_seats: Option<i64>,
    pub license_class: Option<String>,
    pub checkin_filter: Option<String>,
    pub view_scale: Option<String>,
    pub only_free: Option<bool>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

/// GET /api/v1/dispatch/available-drivers-matrix — 30-Day Grid of Available Drivers with GPS, Check-In Status & Click-to-View Phone
async fn get_available_drivers_matrix(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<AvailableDriversMatrixQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    ensure_operational_checkins_and_morning_alerts_cached(&state, &today_iso).await?;

    let start_str = q
        .from_date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();
    let start_dt = parse_date(&start_str)?;
    let view_scale = q
        .view_scale
        .as_deref()
        .map(str::trim)
        .unwrap_or("month")
        .to_lowercase();
    let num_days = q.days.unwrap_or(if view_scale == "day" { 1 } else { 30 }).clamp(1, 31);
    let end_dt = start_dt + chrono::Duration::days(num_days - 1);
    let end_str = end_dt.format("%Y-%m-%d").to_string();
    let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(&state, &start_str, &end_str).await;

    let req_st_mins = q
        .start_time
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .and_then(|s| parse_hhmm(s).ok());
    let req_et_mins = q
        .end_time
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .and_then(|s| parse_hhmm(s).ok());

    let branch_filter = q
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));
    let lic_filter = q
        .license_class
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));
    let checkin_filter = q
        .checkin_filter
        .as_deref()
        .map(str::trim)
        .unwrap_or("all")
        .to_lowercase();
    let only_free = q.only_free.unwrap_or(true);
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(15).clamp(1, 100);

    let day_list: Vec<String> = dates_between(start_dt, end_dt)
        .into_iter()
        .map(|d| d.format("%Y-%m-%d").to_string())
        .collect();

    let mut qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT d.id, d.account_id, d.branch_id, d.license_class, d.spoken_langs_csv,
                d.default_vehicle_id, d.today_vehicle_id, d.rating,
                d.gps_lat, d.gps_lng, d.gps_address, d.gps_updated_at, d.created_at,
                a.full_name, a.phone, a.email,
                COALESCE(br.code, 'HN') AS branch_code, COALESCE(br.name_vi, 'Hà Nội') AS branch_name_vi,
                v.plate_no AS default_plate, v.model_name AS vehicle_model, v.seats AS vehicle_seats,
                COALESCE(v.gps_lat, d.gps_lat) AS veh_gps_lat, COALESCE(v.gps_lng, d.gps_lng) AS veh_gps_lng
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN branches br ON br.id = d.branch_id
         LEFT JOIN vehicles v ON v.id = COALESCE(d.today_vehicle_id, d.default_vehicle_id)
         WHERE a.status = 'ACTIVE'",
    );
    if let Some(br) = branch_filter {
        qb.push(" AND (UPPER(br.code) = UPPER(")
            .push_bind(br)
            .push(") OR UPPER(d.branch_id) = UPPER(")
            .push_bind(br)
            .push("))");
    }
    if let Some(lic) = lic_filter {
        qb.push(" AND UPPER(d.license_class) = UPPER(")
            .push_bind(lic)
            .push(")");
    }
    if let Some(ms) = q.min_seats.filter(|&x| x > 0) {
        if ms >= 29 {
            qb.push(" AND (COALESCE(v.seats, 0) >= 29 OR UPPER(d.license_class) IN ('D2', 'E'))");
        } else if ms >= 10 {
            qb.push(" AND (COALESCE(v.seats, 0) >= 10 OR UPPER(d.license_class) IN ('D', 'D2', 'E'))");
        } else {
            qb.push(" AND (COALESCE(v.seats, 4) >= ")
                .push_bind(ms)
                .push(" OR UPPER(d.license_class) IN ('B2', 'C', 'D', 'D2', 'E'))");
        }
    }
    if let Some(kw) = search_kw {
        let pat = format!("%{}%", kw.to_lowercase());
        qb.push(" AND (LOWER(a.full_name) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(a.phone) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(d.id) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(COALESCE(v.plate_no, '')) LIKE ")
            .push_bind(pat)
            .push(")");
    }
    qb.push(" ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC");
    let (drv_rows, ci_rows, bk_rows, leave_rows, moff_rows) = tokio::try_join!(
        qb.build().fetch_all(&state.db),
        crate::db::query(
            "SELECT dci.*, br.code AS branch_code
             FROM driver_checkins dci
             LEFT JOIN branches br ON br.id = dci.branch_id
             WHERE (dci.checkin_date >= ? AND dci.checkin_date <= ?) OR dci.checkin_date = ?
             ORDER BY dci.checkin_time ASC",
        )
        .bind(&start_str)
        .bind(&end_str)
        .bind(&today_iso)
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT b.id, b.booking_no, b.driver_id, b.vehicle_id, b.passenger_name,
                    b.rental_type, b.status, b.start_date, b.end_date, b.start_time, b.end_time,
                    b.route_vi, COALESCE(v.plate_no, '') AS plate_no
             FROM bookings b
             LEFT JOIN vehicles v ON v.id = b.vehicle_id
             WHERE b.driver_id IS NOT NULL
               AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
               AND NOT (b.end_date < ? OR b.start_date > ?)
             ORDER BY b.start_time ASC, b.booking_no ASC",
        )
        .bind(&start_str)
        .bind(&end_str)
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT driver_id, leave_type, session, from_date, to_date, note
             FROM driver_leave_periods
             WHERE NOT (to_date < ? OR from_date > ?)",
        )
        .bind(&start_str)
        .bind(&end_str)
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT driver_id, vehicle_id, off_date
             FROM monthly_off_schedules
             WHERE off_date >= ? AND off_date <= ?",
        )
        .bind(&start_str)
        .bind(&end_str)
        .fetch_all(&state.db),
    )?;

    let mut ci_map: HashMap<(String, String), DriverCheckInDto> = HashMap::new();
    for r in &ci_rows {
        let dto = row_to_checkin_dto(r);
        ci_map.insert((dto.driver_id.clone(), dto.checkin_date.clone()), dto);
    }

    let mut bks_by_drv: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for bk in bk_rows {
        if let Some(did) = bk.get::<Option<String>, _>("driver_id") {
            bks_by_drv.entry(did).or_default().push(bk);
        }
    }

    let mut leaves_by_drv: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for lv in leave_rows {
        let did: String = lv.get("driver_id");
        leaves_by_drv.entry(did).or_default().push(lv);
    }

    let mut drv_moff_set: HashSet<(String, String)> = HashSet::new();
    let mut veh_moff_set: HashSet<(String, String)> = HashSet::new();
    for mo in moff_rows {
        let od: String = mo.get("off_date");
        if let Some(did) = mo.get::<Option<String>, _>("driver_id") {
            drv_moff_set.insert((did, od.clone()));
        }
        if let Some(vid) = mo.get::<Option<String>, _>("vehicle_id") {
            veh_moff_set.insert((vid, od));
        }
    }

    let mut free_on_focus_count = 0_i64;
    let mut checked_in_focus_count = 0_i64;
    let mut not_checked_in_focus_count = 0_i64;
    let mut matched_rows: Vec<serde_json::Value> = Vec::new();

    for dr in drv_rows {
        let did: String = dr.get("id");
        let focus_ci = ci_map
            .get(&(did.clone(), start_str.clone()))
            .or_else(|| ci_map.get(&(did.clone(), today_iso.clone())))
            .cloned();
        let is_checked_in = focus_ci.is_some();

        match checkin_filter.as_str() {
            "checked_in" if !is_checked_in => continue,
            "not_checked_in" if is_checked_in => continue,
            _ => {}
        }

        let drv_bks = bks_by_drv.get(&did);
        let drv_leaves = leaves_by_drv.get(&did);

        let mut free_days_count = 0_i64;
        let mut partial_free_days_count = 0_i64;
        let mut busy_days_count = 0_i64;
        let mut leave_days_count = 0_i64;
        let mut is_free_on_start_date = false;

        let mut cells = Vec::with_capacity(day_list.len());
        for day in &day_list {
            let leave_hit = drv_leaves.and_then(|lvs| {
                lvs.iter().find(|lv| {
                    let f: String = lv.get("from_date");
                    let t: String = lv.get("to_date");
                    day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                })
            });

            let mut day_trips = Vec::new();
            let mut busy_slots = Vec::new();
            let mut has_slot_conflict = false;

            if let Some(bks) = drv_bks {
                for bk in bks {
                    let bs: String = bk.get("start_date");
                    let be: String = bk.get("end_date");
                    if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                        continue;
                    }
                    let rtype: String = bk.get("rental_type");
                    let vid: Option<String> = bk.get("vehicle_id");
                    if rtype == "FIXED" {
                        if let Some(ref v_id) = vid {
                            if veh_moff_set.contains(&(v_id.clone(), day.clone())) {
                                continue;
                            }
                        }
                    }
                    let st_s: String = bk.get("start_time");
                    let et_s: String = bk.get("end_time");
                    busy_slots.push(format!("{}-{}", st_s, et_s));

                    if let (Some(req_s), Some(req_e)) = (req_st_mins, req_et_mins) {
                        let bk_s = parse_hhmm(&st_s).unwrap_or(0);
                        let bk_e = parse_hhmm(&et_s).unwrap_or(1440);
                        // Overlap with 30-min buffer
                        if req_s < bk_e + 30 && req_e + 30 > bk_s {
                            has_slot_conflict = true;
                        }
                    } else if rtype == "FIXED" {
                        has_slot_conflict = true;
                    }

                    day_trips.push(serde_json::json!({
                        "id": bk.get::<String, _>("id"),
                        "booking_no": bk.get::<String, _>("booking_no"),
                        "passenger": bk.get::<String, _>("passenger_name"),
                        "start": st_s,
                        "end": et_s,
                        "rental_type": rtype,
                        "plate_no": bk.get::<String, _>("plate_no"),
                        "route_vi": bk.get::<String, _>("route_vi"),
                    }));
                }
            }

            let is_moff = drv_moff_set.contains(&(did.clone(), day.clone()));
            let day_ci = ci_map.get(&(did.clone(), day.clone()));

            let (state_str, is_free_day) = if leave_hit.is_some() {
                leave_days_count += 1;
                ("LEAVE", false)
            } else if day_trips.is_empty() {
                free_days_count += 1;
                if is_moff {
                    ("MONTHLY_OFF_FREE", true)
                } else {
                    ("FREE", true)
                }
            } else if !has_slot_conflict {
                partial_free_days_count += 1;
                ("FREE_SLOT", true)
            } else {
                busy_days_count += 1;
                ("BUSY", false)
            };

            if day == &start_str && is_free_day {
                is_free_on_start_date = true;
            }

            let leave_json = leave_hit.map(|lv| {
                serde_json::json!({
                    "type": lv.get::<String, _>("leave_type"),
                    "session": lv.get::<String, _>("session"),
                    "note": lv.get::<String, _>("note"),
                })
            });

            cells.push(serde_json::json!({
                "date": day,
                "state": state_str,
                "is_free": is_free_day,
                "checked_in": day_ci.is_some(),
                "checkin_time": day_ci.map(|c| c.checkin_time.clone()),
                "checkin_app_address": day_ci.map(|c| c.app_address.clone()).unwrap_or_default(),
                "checkin_vehicle_address": day_ci.map(|c| c.vehicle_address.clone()).unwrap_or_default(),
                "trip_count": day_trips.len(),
                "busy_slots": busy_slots,
                "trips": day_trips,
                "leave": leave_json,
            }));
        }

        let total_avail_days = free_days_count + partial_free_days_count;
        if only_free {
            if view_scale == "day" {
                if !is_free_on_start_date {
                    continue;
                }
            } else if total_avail_days == 0 {
                continue;
            }
        }

        if is_free_on_start_date {
            free_on_focus_count += 1;
        }
        if is_checked_in {
            checked_in_focus_count += 1;
        } else {
            not_checked_in_focus_count += 1;
        }

        let langs: Vec<String> = dr
            .get::<String, _>("spoken_langs_csv")
            .split(',')
            .map(|s| s.trim().to_uppercase())
            .filter(|s| !s.is_empty())
            .collect();

        let gps_lat: f64 = focus_ci
            .as_ref()
            .map(|c| c.app_lat)
            .unwrap_or_else(|| dr.get("gps_lat"));
        let gps_lng: f64 = focus_ci
            .as_ref()
            .map(|c| c.app_lng)
            .unwrap_or_else(|| dr.get("gps_lng"));
        let raw_addr: String = dr.get("gps_address");
        let gps_address = focus_ci
            .as_ref()
            .map(|c| c.app_address.clone())
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                if raw_addr.trim().is_empty() {
                    None
                } else {
                    Some(raw_addr)
                }
            })
            .unwrap_or_else(|| describe_vietnam_gps(gps_lat, gps_lng));

        let veh_lat: f64 = dr.get("veh_gps_lat");
        let veh_lng: f64 = dr.get("veh_gps_lng");
        let veh_address = focus_ci
            .as_ref()
            .map(|c| c.vehicle_address.clone())
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| describe_vietnam_gps(veh_lat, veh_lng));

        matched_rows.push(serde_json::json!({
            "id": did,
            "driver_id": did,
            "name": dr.get::<String, _>("full_name"),
            "driver_name": dr.get::<String, _>("full_name"),
            "phone": crate::domain::crypto_vault::decrypt_phone(&dr.get::<String, _>("phone")),
            "email": dr.get::<String, _>("email"),
            "license_class": dr.get::<String, _>("license_class"),
            "langs": langs,
            "branch": dr.get::<String, _>("branch_code"),
            "branch_name_vi": dr.get::<String, _>("branch_name_vi"),
            "default_vehicle_id": dr.get::<Option<String>, _>("today_vehicle_id").or_else(|| dr.get::<Option<String>, _>("default_vehicle_id")),
            "default_plate": dr.get::<Option<String>, _>("default_plate").unwrap_or_default(),
            "vehicle_model": dr.get::<Option<String>, _>("vehicle_model").unwrap_or_default(),
            "vehicle_seats": dr.get::<Option<i64>, _>("vehicle_seats").unwrap_or(0),
            "gps_lat": gps_lat,
            "gps_lng": gps_lng,
            "gps_address": gps_address,
            "gps_updated_at": dr.get::<String, _>("gps_updated_at"),
            "vehicle_gps_lat": veh_lat,
            "vehicle_gps_lng": veh_lng,
            "vehicle_gps_address": veh_address,
            "checked_in": is_checked_in,
            "checked_in_today": is_checked_in,
            "checkin_date": focus_ci.as_ref().map(|c| c.checkin_date.clone()),
            "checkin_time": focus_ci.as_ref().map(|c| c.checkin_time.clone()),
            "checkin_app_address": focus_ci.as_ref().map(|c| c.app_address.clone()).unwrap_or_default(),
            "checkin_vehicle_address": focus_ci.as_ref().map(|c| c.vehicle_address.clone()).unwrap_or_default(),
            "is_free_on_start_date": is_free_on_start_date,
            "free_days_count": free_days_count,
            "partial_free_days_count": partial_free_days_count,
            "total_available_days": total_avail_days,
            "busy_days_count": busy_days_count,
            "leave_days_count": leave_days_count,
            "cells": cells,
        }));
    }

    let total = matched_rows.len() as i64;
    let start_idx = ((page - 1) * per_page) as usize;
    let paged_items: Vec<serde_json::Value> = matched_rows
        .into_iter()
        .skip(start_idx)
        .take(per_page as usize)
        .collect();

    Ok(api_ok(serde_json::json!({
        "from_date": start_str,
        "to_date": end_str,
        "dates": day_list,
        "summary": {
            "total_available_drivers": total,
            "free_on_start_date_count": free_on_focus_count,
            "checked_in_count": checked_in_focus_count,
            "not_checked_in_count": not_checked_in_focus_count,
        },
        "items": paged_items,
        "rows": paged_items,
        "total": total,
        "page": page,
        "per_page": per_page,
    })))
}

#[derive(Deserialize)]
pub struct AvailableVehiclesMatrixQuery {
    pub from_date: Option<String>,
    pub days: Option<i64>,
    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub branch: Option<String>,
    pub min_seats: Option<i64>,
    pub license_class: Option<String>,
    pub checkin_filter: Option<String>,
    pub view_scale: Option<String>,
    pub only_free: Option<bool>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

/// GET /api/v1/dispatch/available-vehicles-matrix — Unified Day Hourly (00:00–23:00) & 30-Day Grid of Available Vehicles
async fn get_available_vehicles_matrix(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<AvailableVehiclesMatrixQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    ensure_operational_checkins_and_morning_alerts_cached(&state, &today_iso).await?;

    let start_str = q
        .from_date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();
    let start_dt = parse_date(&start_str)?;
    let view_scale = q
        .view_scale
        .as_deref()
        .map(str::trim)
        .unwrap_or("month")
        .to_lowercase();
    let num_days = q
        .days
        .unwrap_or(if view_scale == "day" { 1 } else { 30 })
        .clamp(1, 31);
    let end_dt = start_dt + chrono::Duration::days(num_days - 1);
    let end_str = end_dt.format("%Y-%m-%d").to_string();
    let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(&state, &start_str, &end_str).await;

    let req_st_mins = q
        .start_time
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .and_then(|s| parse_hhmm(s).ok());
    let req_et_mins = q
        .end_time
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .and_then(|s| parse_hhmm(s).ok());

    let branch_filter = q
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));
    let min_seats = q.min_seats.unwrap_or(0).max(0);
    let lic_filter = q
        .license_class
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));
    let checkin_filter = q
        .checkin_filter
        .as_deref()
        .map(str::trim)
        .unwrap_or("all")
        .to_lowercase();
    let only_free = q.only_free.unwrap_or(true);
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(15).clamp(1, 100);

    let day_list: Vec<String> = dates_between(start_dt, end_dt)
        .into_iter()
        .map(|d| d.format("%Y-%m-%d").to_string())
        .collect();

    let mut qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT sub.* FROM (
            SELECT DISTINCT ON (v.id)
                   v.id, v.branch_id, v.created_at, v.plate_no, v.model_name, v.seats, v.min_license,
                   COALESCE(v.gps_lat, d.gps_lat, 21.0321) AS gps_lat, COALESCE(v.gps_lng, d.gps_lng, 105.8126) AS gps_lng,
                   COALESCE(d.gps_address, '') AS gps_address,
                   COALESCE(v.inspection_expiry_date, '') AS inspection_expiry_date,
                   COALESCE(br.code, 'HN') AS branch_code, COALESCE(br.name_vi, 'Hà Nội') AS branch_name_vi,
                   d.id AS paired_driver_id, d.license_class AS paired_driver_license,
                   COALESCE(d.spoken_langs_csv, '') AS paired_driver_langs,
                   COALESCE(a.full_name, '') AS paired_driver_name,
                   COALESCE(a.phone, '') AS paired_driver_phone
            FROM vehicles v
            JOIN branches br ON br.id = v.branch_id
            LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
            LEFT JOIN accounts a ON a.id = d.account_id
            WHERE br.status = 'ACTIVE' AND v.seats >= ",
    );
    qb.push_bind(min_seats);
    if let Some(br) = branch_filter {
        qb.push(" AND (UPPER(br.code) = UPPER(")
            .push_bind(br)
            .push(") OR UPPER(v.branch_id) = UPPER(")
            .push_bind(br)
            .push("))");
    }
    if let Some(lic) = lic_filter {
        qb.push(" AND (UPPER(v.min_license) = UPPER(")
            .push_bind(lic)
            .push(") OR UPPER(COALESCE(d.license_class, '')) = UPPER(")
            .push_bind(lic)
            .push("))");
    }
    if let Some(kw) = search_kw {
        let pat = format!("%{}%", kw.to_lowercase());
        qb.push(" AND (LOWER(v.plate_no) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(v.model_name) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(v.id) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(COALESCE(a.full_name, '')) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(COALESCE(a.phone, '')) LIKE ")
            .push_bind(pat)
            .push(")");
    }
    qb.push(" ORDER BY v.id ASC, d.id ASC) sub ORDER BY REPLACE(sub.created_at, 'T', ' ') DESC, LENGTH(sub.id) DESC, sub.id DESC");
    let (veh_rows, fixed_ct_rows, ci_rows, bk_rows, maint_rows, leave_rows, moff_rows) =
        tokio::try_join!(
            qb.build().fetch_all(&state.db),
            crate::db::query(
                "SELECT paired_vehicle_id FROM contracts WHERE rental_model = 'FIXED' AND paired_vehicle_id IS NOT NULL",
            )
            .fetch_all(&state.db),
            crate::db::query(
                "SELECT dci.*, br.code AS branch_code
                 FROM driver_checkins dci
                 LEFT JOIN branches br ON br.id = dci.branch_id
                 WHERE (dci.checkin_date >= ? AND dci.checkin_date <= ?) OR dci.checkin_date = ?
                 ORDER BY dci.checkin_time ASC",
            )
            .bind(&start_str)
            .bind(&end_str)
            .bind(&today_iso)
            .fetch_all(&state.db),
            crate::db::query(
                "SELECT b.id, b.booking_no, b.vehicle_id, b.driver_id, b.passenger_name,
                        b.rental_type, b.status, b.start_date, b.end_date, b.start_time, b.end_time,
                        b.route_vi, COALESCE(a.full_name, '') AS driver_name
                 FROM bookings b
                 LEFT JOIN driver_profiles d ON d.id = b.driver_id
                 LEFT JOIN accounts a ON a.id = d.account_id
                 WHERE b.vehicle_id IS NOT NULL
                   AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                   AND NOT (b.end_date < ? OR b.start_date > ?)
                 ORDER BY b.start_time ASC, b.booking_no ASC",
            )
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db),
            crate::db::query(
                "SELECT vehicle_id, maint_type, from_date, to_date, note
                 FROM vehicle_maintenance_periods
                 WHERE NOT (to_date < ? OR from_date > ?)",
            )
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db),
            crate::db::query(
                "SELECT driver_id, from_date, to_date
                 FROM driver_leave_periods
                 WHERE NOT (to_date < ? OR from_date > ?)",
            )
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db),
            crate::db::query(
                "SELECT vehicle_id, off_date
                 FROM monthly_off_schedules
                 WHERE vehicle_id IS NOT NULL AND off_date >= ? AND off_date <= ?",
            )
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db),
        )?;

    let mut fixed_veh_set: HashSet<String> = HashSet::new();
    for r in fixed_ct_rows {
        if let Some(vid) = r.get::<Option<String>, _>("paired_vehicle_id") {
            fixed_veh_set.insert(vid);
        }
    }

    let mut ci_by_drv: HashMap<(String, String), DriverCheckInDto> = HashMap::new();
    let mut ci_by_veh: HashMap<(String, String), DriverCheckInDto> = HashMap::new();
    for r in &ci_rows {
        let dto = row_to_checkin_dto(r);
        ci_by_drv.insert((dto.driver_id.clone(), dto.checkin_date.clone()), dto.clone());
        if let Some(ref vid) = dto.vehicle_id {
            ci_by_veh.insert((vid.clone(), dto.checkin_date.clone()), dto);
        }
    }

    let mut bks_by_veh: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for bk in bk_rows {
        if let Some(vid) = bk.get::<Option<String>, _>("vehicle_id") {
            bks_by_veh.entry(vid).or_default().push(bk);
        }
    }

    let mut maints_by_veh: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for m in maint_rows {
        let vid: String = m.get("vehicle_id");
        maints_by_veh.entry(vid).or_default().push(m);
    }

    let mut leaves_by_drv: HashMap<String, Vec<(String, String)>> = HashMap::new();
    for lv in leave_rows {
        let did: String = lv.get("driver_id");
        let f: String = lv.get("from_date");
        let t: String = lv.get("to_date");
        leaves_by_drv.entry(did).or_default().push((f, t));
    }
    let mut veh_moff_set: HashSet<(String, String)> = HashSet::new();
    for mo in moff_rows {
        if let Some(vid) = mo.get::<Option<String>, _>("vehicle_id") {
            let od: String = mo.get("off_date");
            veh_moff_set.insert((vid, od));
        }
    }

    let soon_limit = (parse_date(&today_iso).unwrap_or(start_dt) + chrono::Duration::days(30))
        .format("%Y-%m-%d")
        .to_string();

    let mut free_on_focus_count = 0_i64;
    let mut checked_in_focus_count = 0_i64;
    let mut not_checked_in_focus_count = 0_i64;
    let mut matched_rows: Vec<serde_json::Value> = Vec::new();

    for vr in veh_rows {
        let vid: String = vr.get("id");
        let paired_driver_id: Option<String> = vr.get("paired_driver_id");
        let focus_ci = paired_driver_id
            .as_ref()
            .and_then(|did| {
                ci_by_drv
                    .get(&(did.clone(), start_str.clone()))
                    .or_else(|| ci_by_drv.get(&(did.clone(), today_iso.clone())))
            })
            .or_else(|| {
                ci_by_veh
                    .get(&(vid.clone(), start_str.clone()))
                    .or_else(|| ci_by_veh.get(&(vid.clone(), today_iso.clone())))
            })
            .cloned();
        let is_checked_in = focus_ci.is_some();

        match checkin_filter.as_str() {
            "checked_in" if !is_checked_in => continue,
            "not_checked_in" if is_checked_in => continue,
            _ => {}
        }

        let drv_on_leave_focus = paired_driver_id
            .as_ref()
            .and_then(|did| leaves_by_drv.get(did))
            .map(|lvs| {
                lvs.iter()
                    .any(|(f, t)| start_str.as_str() >= f.as_str() && start_str.as_str() <= t.as_str())
            })
            .unwrap_or(false);

        let veh_bks = bks_by_veh.get(&vid);
        let veh_maints = maints_by_veh.get(&vid);
        let has_fixed_ct = fixed_veh_set.contains(&vid);

        let mut free_days_count = 0_i64;
        let mut partial_free_days_count = 0_i64;
        let mut maint_days_count = 0_i64;
        let mut busy_days_count = 0_i64;
        let mut is_free_on_start_date = false;
        let mut focus_state = "FREE";
        let mut focus_has_mo = false;

        let mut cells = Vec::with_capacity(day_list.len());
        for day in &day_list {
            let maint_hit = veh_maints.and_then(|ms| {
                ms.iter().find(|m| {
                    let f: String = m.get("from_date");
                    let t: String = m.get("to_date");
                    day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                })
            });

            let is_moff = veh_moff_set.contains(&(vid.clone(), day.clone()));
            let mut day_trips = Vec::new();
            let mut busy_slots = Vec::new();
            let mut has_slot_conflict = false;

            if let Some(bks) = veh_bks {
                for bk in bks {
                    let bs: String = bk.get("start_date");
                    let be: String = bk.get("end_date");
                    if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                        continue;
                    }
                    let rtype: String = bk.get("rental_type");
                    if rtype == "FIXED" && is_moff {
                        continue;
                    }
                    let st_s: String = bk.get("start_time");
                    let et_s: String = bk.get("end_time");
                    busy_slots.push(format!("{}-{}", st_s, et_s));

                    if let (Some(req_s), Some(req_e)) = (req_st_mins, req_et_mins) {
                        let bk_s = parse_hhmm(&st_s).unwrap_or(0);
                        let bk_e = parse_hhmm(&et_s).unwrap_or(1440);
                        if req_s < bk_e + 30 && req_e + 30 > bk_s {
                            has_slot_conflict = true;
                        }
                    } else if rtype == "FIXED" {
                        has_slot_conflict = true;
                    }

                    day_trips.push(serde_json::json!({
                        "id": bk.get::<String, _>("id"),
                        "booking_no": bk.get::<String, _>("booking_no"),
                        "passenger": bk.get::<String, _>("passenger_name"),
                        "start": st_s,
                        "end": et_s,
                        "rental_type": rtype,
                        "driver_name": bk.get::<String, _>("driver_name"),
                        "route_vi": bk.get::<String, _>("route_vi"),
                    }));
                }
            }

            // Dedicated FIXED contract vehicle without explicit booking row on a future day is busy unless Monthly Off is reported
            let fixed_implicit_busy = has_fixed_ct && day_trips.is_empty() && !is_moff;

            let (state_str, is_free_day) = if maint_hit.is_some() {
                maint_days_count += 1;
                ("MAINT", false)
            } else if day_trips.is_empty() && !fixed_implicit_busy {
                free_days_count += 1;
                if is_moff {
                    ("MONTHLY_OFF_FREE", true)
                } else {
                    ("FREE", true)
                }
            } else if !day_trips.is_empty() && !has_slot_conflict {
                partial_free_days_count += 1;
                ("FREE_SLOT", true)
            } else {
                busy_days_count += 1;
                ("BUSY", false)
            };

            if day == &start_str {
                focus_state = state_str;
                focus_has_mo = is_moff;
                if is_free_day {
                    is_free_on_start_date = true;
                }
            }

            let maint_json = maint_hit.map(|m| {
                serde_json::json!({
                    "type": m.get::<String, _>("maint_type"),
                    "from": m.get::<String, _>("from_date"),
                    "to": m.get::<String, _>("to_date"),
                    "note": m.get::<String, _>("note"),
                })
            });

            cells.push(serde_json::json!({
                "date": day,
                "state": state_str,
                "is_free": is_free_day,
                "has_mo_pool": is_moff,
                "trip_count": day_trips.len(),
                "busy_slots": busy_slots,
                "trips": day_trips,
                "maint": maint_json,
            }));
        }

        let total_avail_days = free_days_count + partial_free_days_count;
        if only_free {
            if view_scale == "day" {
                if !is_free_on_start_date {
                    continue;
                }
            } else if total_avail_days == 0 {
                continue;
            }
        }

        if is_free_on_start_date {
            free_on_focus_count += 1;
        }
        if is_checked_in {
            checked_in_focus_count += 1;
        } else {
            not_checked_in_focus_count += 1;
        }

        let langs: Vec<String> = vr
            .get::<String, _>("paired_driver_langs")
            .split(',')
            .map(|s| s.trim().to_uppercase())
            .filter(|s| !s.is_empty())
            .collect();

        let gps_lat: f64 = focus_ci
            .as_ref()
            .map(|c| c.vehicle_lat)
            .unwrap_or_else(|| vr.get("gps_lat"));
        let gps_lng: f64 = focus_ci
            .as_ref()
            .map(|c| c.vehicle_lng)
            .unwrap_or_else(|| vr.get("gps_lng"));
        let raw_addr: String = vr.get("gps_address");
        let gps_address = focus_ci
            .as_ref()
            .map(|c| c.vehicle_address.clone())
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                if raw_addr.trim().is_empty() {
                    None
                } else {
                    Some(raw_addr)
                }
            })
            .unwrap_or_else(|| describe_vietnam_gps(gps_lat, gps_lng));

        let insp_exp: String = vr.get("inspection_expiry_date");
        let insp_status = if insp_exp.is_empty() {
            "OK"
        } else if insp_exp <= today_iso {
            "DUE"
        } else if insp_exp <= soon_limit {
            "EXPIRING_SOON"
        } else {
            "OK"
        };

        let paired_name: String = vr.get("paired_driver_name");
        let paired_phone = crate::domain::crypto_vault::decrypt_phone(&vr.get::<String, _>("paired_driver_phone"));

        matched_rows.push(serde_json::json!({
            "id": vid,
            "vehicle_id": vid,
            "plate_no": vr.get::<String, _>("plate_no"),
            "model_name": vr.get::<String, _>("model_name"),
            "seats": vr.get::<i64, _>("seats"),
            "min_license": vr.get::<String, _>("min_license"),
            "branch": vr.get::<String, _>("branch_code"),
            "branch_name_vi": vr.get::<String, _>("branch_name_vi"),
            "gps_lat": gps_lat,
            "gps_lng": gps_lng,
            "gps_address": gps_address,
            "inspection_expiry_date": insp_exp,
            "inspection_status": insp_status,
            "paired_driver_id": paired_driver_id,
            "paired_driver_name": if paired_name.is_empty() { None } else { Some(paired_name) },
            "paired_driver_phone": paired_phone,
            "paired_driver_license": vr.get::<Option<String>, _>("paired_driver_license"),
            "paired_driver_langs": langs,
            "drv_on_leave": drv_on_leave_focus,
            "has_mo_pool": focus_has_mo,
            "focus_state": focus_state,
            "checked_in": is_checked_in,
            "checkin_time": focus_ci.as_ref().map(|c| c.checkin_time.clone()),
            "is_free_on_start_date": is_free_on_start_date,
            "free_days_count": free_days_count,
            "partial_free_days_count": partial_free_days_count,
            "total_available_days": total_avail_days,
            "maint_days_count": maint_days_count,
            "busy_days_count": busy_days_count,
            "cells": cells,
        }));
    }

    let total = matched_rows.len() as i64;
    let start_idx = ((page - 1) * per_page) as usize;
    let paged_items: Vec<serde_json::Value> = matched_rows
        .into_iter()
        .skip(start_idx)
        .take(per_page as usize)
        .collect();

    Ok(api_ok(serde_json::json!({
        "from_date": start_str,
        "to_date": end_str,
        "dates": day_list,
        "summary": {
            "total_available_vehicles": total,
            "free_on_start_date_count": free_on_focus_count,
            "checked_in_count": checked_in_focus_count,
            "not_checked_in_count": not_checked_in_focus_count,
        },
        "items": paged_items,
        "rows": paged_items,
        "total": total,
        "page": page,
        "per_page": per_page,
    })))
}

/// Core 00:00 Daily Baseline Scanner — Scans every scheduled vehicle's GPS distance & ETA to its nearest/first appointment of `target_date`.
pub async fn run_morning_baseline_00h_scan(
    pool: &PgPool,
    target_date: &str,
    force_overwrite: bool,
) -> Result<usize, ApiError> {
    let rows = crate::db::query(
        "SELECT b.*, COALESCE(br.code, 'HN') AS branch_code,
                COALESCE(c.name, '') AS customer_name,
                v.plate_no, v.gps_lat AS veh_gps_lat, v.gps_lng AS veh_gps_lng,
                COALESCE(da.full_name, '') AS driver_name, COALESCE(da.phone, '') AS driver_phone
         FROM bookings b
         JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE NOT (b.end_date < ? OR b.start_date > ?)
           AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB')
           AND NOT (
               b.rental_type = 'FIXED'
               AND EXISTS (
                   SELECT 1 FROM monthly_off_schedules mo
                   WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ?
               )
           )
         ORDER BY b.start_time ASC, b.booking_no ASC",
    )
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .fetch_all(pool)
    .await?;

    let mut seen_vehicles: HashSet<String> = HashSet::new();
    let mut scanned_count = 0_usize;
    let scanned_ts = format!("{} 00:00:05", target_date);

    for r in rows {
        let vid: String = r.get("vehicle_id");
        // Keep only the first/nearest appointment of each assigned vehicle on `target_date`
        if !seen_vehicles.insert(vid.clone()) {
            continue;
        }

        let bid: String = r.get("id");
        let bno: String = r.get("booking_no");
        let branch_id: String = r.get("branch_id");
        let branch_code: String = r.get("branch_code");
        let did: Option<String> = r.get("driver_id");
        let drv_name: String = r.get("driver_name");
        let drv_phone: String = r.get("driver_phone");
        let plate_no: String = r.get("plate_no");
        let passenger_name: String = r.get("passenger_name");
        let pickup_time: String = r.get("start_time");
        let route_vi: String = r.get("route_vi");

        let (pickup_text, p_lat_opt, p_lng_opt, _, _, _) =
            extract_or_derive_pickup_dropoff(&r, &route_vi);
        let default_pickup = if branch_code.eq_ignore_ascii_case("HP") {
            (20.8672, 106.5825)
        } else {
            (21.0321, 105.8126)
        };
        let pickup_lat = p_lat_opt.unwrap_or(default_pickup.0);
        let pickup_lng = p_lng_opt.unwrap_or(default_pickup.1);
        let pickup_addr = if pickup_text.trim().is_empty() {
            describe_vietnam_gps(pickup_lat, pickup_lng)
        } else {
            pickup_text
        };

        let mut veh_lat: f64 = r.get("veh_gps_lat");
        let mut veh_lng: f64 = r.get("veh_gps_lng");
        // Ensure realistic non-zero parking separation if vehicle happens to sit at exact pickup coordinate
        if haversine_km(veh_lat, veh_lng, pickup_lat, pickup_lng) < 0.3 {
            veh_lat -= 0.042;
            veh_lng += 0.035;
        }
        let veh_addr = describe_vietnam_gps(veh_lat, veh_lng);
        let (dist_km, eta_mins) =
            estimate_road_distance_and_eta(veh_lat, veh_lng, pickup_lat, pickup_lng);

        let base_id = format!(
            "MBL-{}-{}",
            target_date.replace('-', ""),
            &Uuid::new_v4().simple().to_string()[..8].to_uppercase()
        );

        if force_overwrite {
            crate::db::query(
                "INSERT INTO morning_route_baselines (
                    id, alert_date, booking_id, booking_no, branch_id, driver_id, driver_name, driver_phone,
                    vehicle_id, plate_no, passenger_name, pickup_time, pickup_address, pickup_lat, pickup_lng,
                    baseline_vehicle_lat, baseline_vehicle_lng, baseline_vehicle_address,
                    baseline_distance_km, baseline_eta_minutes,
                    latest_vehicle_lat, latest_vehicle_lng, latest_vehicle_address,
                    latest_distance_km, latest_eta_minutes, has_moved, scanned_at_00h, last_checked_at
                 ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
                 ON CONFLICT (alert_date, booking_id) DO UPDATE SET
                    driver_id = EXCLUDED.driver_id,
                    driver_name = EXCLUDED.driver_name,
                    driver_phone = EXCLUDED.driver_phone,
                    vehicle_id = EXCLUDED.vehicle_id,
                    plate_no = EXCLUDED.plate_no,
                    pickup_time = EXCLUDED.pickup_time,
                    pickup_address = EXCLUDED.pickup_address,
                    pickup_lat = EXCLUDED.pickup_lat,
                    pickup_lng = EXCLUDED.pickup_lng,
                    baseline_vehicle_lat = EXCLUDED.baseline_vehicle_lat,
                    baseline_vehicle_lng = EXCLUDED.baseline_vehicle_lng,
                    baseline_vehicle_address = EXCLUDED.baseline_vehicle_address,
                    baseline_distance_km = EXCLUDED.baseline_distance_km,
                    baseline_eta_minutes = EXCLUDED.baseline_eta_minutes,
                    latest_vehicle_lat = EXCLUDED.latest_vehicle_lat,
                    latest_vehicle_lng = EXCLUDED.latest_vehicle_lng,
                    latest_vehicle_address = EXCLUDED.latest_vehicle_address,
                    latest_distance_km = EXCLUDED.latest_distance_km,
                    latest_eta_minutes = EXCLUDED.latest_eta_minutes,
                    last_checked_at = EXCLUDED.last_checked_at",
            )
            .bind(&base_id)
            .bind(target_date)
            .bind(&bid)
            .bind(&bno)
            .bind(&branch_id)
            .bind(&did)
            .bind(&drv_name)
            .bind(&drv_phone)
            .bind(&vid)
            .bind(&plate_no)
            .bind(&passenger_name)
            .bind(&pickup_time)
            .bind(&pickup_addr)
            .bind(pickup_lat)
            .bind(pickup_lng)
            .bind(veh_lat)
            .bind(veh_lng)
            .bind(&veh_addr)
            .bind(dist_km)
            .bind(eta_mins)
            .bind(veh_lat)
            .bind(veh_lng)
            .bind(&veh_addr)
            .bind(dist_km)
            .bind(eta_mins)
            .bind(&scanned_ts)
            .bind(&scanned_ts)
            .execute(pool)
            .await?;
        } else {
            crate::db::query(
                "INSERT INTO morning_route_baselines (
                    id, alert_date, booking_id, booking_no, branch_id, driver_id, driver_name, driver_phone,
                    vehicle_id, plate_no, passenger_name, pickup_time, pickup_address, pickup_lat, pickup_lng,
                    baseline_vehicle_lat, baseline_vehicle_lng, baseline_vehicle_address,
                    baseline_distance_km, baseline_eta_minutes,
                    latest_vehicle_lat, latest_vehicle_lng, latest_vehicle_address,
                    latest_distance_km, latest_eta_minutes, has_moved, scanned_at_00h, last_checked_at
                 ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)
                 ON CONFLICT (alert_date, booking_id) DO NOTHING",
            )
            .bind(&base_id)
            .bind(target_date)
            .bind(&bid)
            .bind(&bno)
            .bind(&branch_id)
            .bind(&did)
            .bind(&drv_name)
            .bind(&drv_phone)
            .bind(&vid)
            .bind(&plate_no)
            .bind(&passenger_name)
            .bind(&pickup_time)
            .bind(&pickup_addr)
            .bind(pickup_lat)
            .bind(pickup_lng)
            .bind(veh_lat)
            .bind(veh_lng)
            .bind(&veh_addr)
            .bind(dist_km)
            .bind(eta_mins)
            .bind(veh_lat)
            .bind(veh_lng)
            .bind(&veh_addr)
            .bind(dist_km)
            .bind(eta_mins)
            .bind(&scanned_ts)
            .bind(&scanned_ts)
            .execute(pool)
            .await?;
        }

        scanned_count += 1;
    }

    Ok(scanned_count)
}

/// Core 05:00+ Every-15-Minute Movement Check — Alerts Operator if driving time from assigned vehicle to first appointment has NOT changed.
pub async fn run_morning_15m_movement_check(
    pool: &PgPool,
    ws_tx: Option<&broadcast::Sender<WsEvent>>,
    target_date: &str,
    slot_hhmm: &str,
) -> Result<usize, ApiError> {
    // Ensure 00:00 baseline exists first
    run_morning_baseline_00h_scan(pool, target_date, false).await?;

    let rows = crate::db::query(
        "SELECT mb.*, b.status AS bk_status, b.trip_step,
                COALESCE(c.name, '') AS customer_name,
                v.gps_lat AS live_veh_lat, v.gps_lng AS live_veh_lng, v.plate_no AS live_plate_no,
                COALESCE(da.full_name, mb.driver_name) AS live_driver_name,
                COALESCE(da.phone, mb.driver_phone) AS live_driver_phone,
                b.driver_id AS live_driver_id,
                (SELECT dci.checkin_time FROM driver_checkins dci
                 WHERE dci.driver_id = COALESCE(b.driver_id, mb.driver_id)
                   AND dci.checkin_date = mb.alert_date
                 ORDER BY dci.checkin_time DESC LIMIT 1) AS driver_checkin_time
         FROM morning_route_baselines mb
         JOIN bookings b ON b.id = mb.booking_id
         JOIN vehicles v ON v.id = mb.vehicle_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN driver_profiles dp ON dp.id = COALESCE(b.driver_id, mb.driver_id)
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE mb.alert_date = ?
         ORDER BY mb.pickup_time ASC",
    )
    .bind(target_date)
    .fetch_all(pool)
    .await?;

    let now_ts = live_vietnam_timestamp_str();
    let slot_mins = parse_hhmm(slot_hhmm).unwrap_or(5 * 60);
    let mut triggered_alerts = 0_usize;

    for r in rows {
        let mbl_id: String = r.get("id");
        let bk_id: String = r.get("booking_id");
        let bk_no: String = r.get("booking_no");
        let bk_status: String = r.get("bk_status");
        let trip_step: String = r.get("trip_step");
        if matches!(bk_status.as_str(), "CANCELLED" | "REJECTED" | "DRAFT") {
            continue;
        }

        let base_lat: f64 = r.get("baseline_vehicle_lat");
        let base_lng: f64 = r.get("baseline_vehicle_lng");
        let base_dist_km: f64 = r.get("baseline_distance_km");
        let base_eta_mins: i64 = r.get("baseline_eta_minutes");
        let pickup_lat: f64 = r.get("pickup_lat");
        let pickup_lng: f64 = r.get("pickup_lng");
        let pickup_time: String = r.get("pickup_time");
        let pickup_address: String = r.get("pickup_address");

        let mut cur_lat: f64 = r.get("live_veh_lat");
        let mut cur_lng: f64 = r.get("live_veh_lng");
        if haversine_km(cur_lat, cur_lng, pickup_lat, pickup_lng) < 0.3
            && haversine_km(base_lat, base_lng, pickup_lat, pickup_lng) >= 0.3
            && trip_step.eq_ignore_ascii_case("WAITING")
        {
            cur_lat = base_lat;
            cur_lng = base_lng;
        }
        let cur_veh_addr = describe_vietnam_gps(cur_lat, cur_lng);
        let prev_lat: f64 = r.try_get("latest_vehicle_lat").unwrap_or(base_lat);
        let prev_lng: f64 = r.try_get("latest_vehicle_lng").unwrap_or(base_lng);
        let prev_dist_km: f64 = r.try_get("latest_distance_km").unwrap_or(base_dist_km);
        let prev_eta_mins: i64 = r.try_get("latest_eta_minutes").unwrap_or(base_eta_mins);
        let veh_id_ref: String = r.try_get("vehicle_id").unwrap_or_default();
        let pickup_mins_est = parse_hhmm(&pickup_time).unwrap_or(7 * 60 + 30);
        let mins_until_pickup_est = i64::from(pickup_mins_est) - i64::from(slot_mins);

        let (cur_dist_km, cur_eta_mins) =
            crate::routes::map_engine::estimate_morning_scan_distance_and_eta(
                pool,
                &veh_id_ref,
                prev_lat,
                prev_lng,
                prev_dist_km,
                prev_eta_mins,
                cur_lat,
                cur_lng,
                pickup_lat,
                pickup_lng,
                mins_until_pickup_est,
            )
            .await;

        let moved_dist_km = haversine_km(base_lat, base_lng, cur_lat, cur_lng);
        let trip_started = !trip_step.eq_ignore_ascii_case("WAITING");
        let eta_improved = cur_eta_mins <= base_eta_mins - 2 || moved_dist_km >= 0.35;
        let has_moved = trip_started || eta_improved;

        crate::db::query(
            "UPDATE morning_route_baselines
             SET latest_vehicle_lat = ?, latest_vehicle_lng = ?, latest_vehicle_address = ?,
                 latest_distance_km = ?, latest_eta_minutes = ?, has_moved = ?, last_checked_at = ?
             WHERE id = ?",
        )
        .bind(cur_lat)
        .bind(cur_lng)
        .bind(&cur_veh_addr)
        .bind(cur_dist_km)
        .bind(cur_eta_mins)
        .bind(if has_moved { 1_i64 } else { 0_i64 })
        .bind(&now_ts)
        .bind(&mbl_id)
        .execute(pool)
        .await?;

        if has_moved {
            continue;
        }

        // Only alert for morning appointments (before 12:30) where ETA from assigned vehicle to first pickup has NOT changed
        let pickup_mins = parse_hhmm(&pickup_time).unwrap_or(7 * 60 + 30);
        if pickup_mins > 12 * 60 + 30 {
            continue;
        }

        let drv_ci_time: Option<String> = r.get("driver_checkin_time");
        let drv_checked_in = if drv_ci_time.is_some() { 1_i64 } else { 0_i64 };
        let mins_until_pickup = i64::from(pickup_mins - slot_mins);
        let severity = if mins_until_pickup <= cur_eta_mins + 30 || drv_checked_in == 0 {
            "CRITICAL"
        } else {
            "WARNING"
        };

        let driver_id: Option<String> = r
            .get::<Option<String>, _>("live_driver_id")
            .or_else(|| r.get("driver_id"));
        let driver_name: String = r.get("live_driver_name");
        let driver_phone_plain = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("live_driver_phone"));
        let driver_phone = crate::domain::crypto_vault::encrypt_phone(&driver_phone_plain)?;
        let plate_no: String = r.get("live_plate_no");
        let branch_id: String = r.get("branch_id");
        let vehicle_id: String = r.get("vehicle_id");
        let passenger_name: String = r.get("passenger_name");
        let customer_name: String = r.get("customer_name");
        let base_veh_addr: String = r.get("baseline_vehicle_address");

        let existing = crate::db::query(
            "SELECT id, is_read, call_status, check_count, severity
             FROM morning_noshow_alerts
             WHERE alert_date = ? AND booking_id = ?",
        )
        .bind(target_date)
        .bind(&bk_id)
        .fetch_optional(pool)
        .await?;

        let alert_id = if let Some(ex) = existing {
            let aid: String = ex.get("id");
            let prev_is_read: i64 = ex.get("is_read");
            let call_st: String = ex.get("call_status");
            let prev_severity: String = ex.get("severity");
            let next_cnt: i64 = ex.get::<i64, _>("check_count") + 1;
            crate::db::query(
                "UPDATE morning_noshow_alerts
                 SET last_check_slot = ?, check_count = ?, driver_id = ?, driver_name = ?, driver_phone = ?,
                     driver_checked_in = ?, driver_checkin_time = ?, current_vehicle_lat = ?, current_vehicle_lng = ?,
                     current_vehicle_address = ?, current_distance_km = ?, current_eta_minutes = ?,
                     severity = ?, updated_at = ?
                 WHERE id = ?",
            )
            .bind(slot_hhmm)
            .bind(next_cnt)
            .bind(&driver_id)
            .bind(&driver_name)
            .bind(&driver_phone)
            .bind(drv_checked_in)
            .bind(&drv_ci_time)
            .bind(cur_lat)
            .bind(cur_lng)
            .bind(&cur_veh_addr)
            .bind(cur_dist_km)
            .bind(cur_eta_mins)
            .bind(severity)
            .bind(&now_ts)
            .bind(&aid)
            .execute(pool)
            .await?;

            if call_st == "PENDING" {
                triggered_alerts += 1;
                // Avoid re-popping toasts every 15 minutes for the exact same unmoved booking:
                // only re-broadcast popup event when severity escalates to CRITICAL or once per hour while still unread.
                let escalated_to_critical = prev_severity != "CRITICAL" && severity == "CRITICAL";
                let hourly_unread_reminder = prev_is_read == 0 && next_cnt % 4 == 1;
                if escalated_to_critical || hourly_unread_reminder {
                    if let Some(tx) = ws_tx {
                        let _ = tx.send(WsEvent::MorningAlertCreated {
                            alert_id: aid.clone(),
                            alert_date: target_date.to_string(),
                            check_slot: slot_hhmm.to_string(),
                            booking_no: bk_no.clone(),
                            driver_name: driver_name.clone(),
                            driver_phone: driver_phone_plain.clone(),
                            plate_no: plate_no.clone(),
                            pickup_time: pickup_time.clone(),
                            pickup_address: pickup_address.clone(),
                            distance_km: cur_dist_km,
                            eta_minutes: cur_eta_mins,
                            severity: severity.to_string(),
                        });
                    }
                }
            }
            aid
        } else {
            let aid = format!(
                "MNA-{}-{}",
                target_date.replace('-', ""),
                &Uuid::new_v4().simple().to_string()[..8].to_uppercase()
            );
            crate::db::query(
                "INSERT INTO morning_noshow_alerts (
                    id, alert_date, first_triggered_slot, last_check_slot, check_count,
                    booking_id, booking_no, branch_id, driver_id, driver_name, driver_phone,
                    driver_checked_in, driver_checkin_time, vehicle_id, plate_no,
                    passenger_name, customer_name, pickup_time, pickup_address, pickup_lat, pickup_lng,
                    baseline_vehicle_lat, baseline_vehicle_lng, baseline_vehicle_address,
                    current_vehicle_lat, current_vehicle_lng, current_vehicle_address,
                    baseline_distance_km, current_distance_km, baseline_eta_minutes, current_eta_minutes,
                    severity, is_read, call_status
                 ) VALUES (?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 'PENDING')",
            )
            .bind(&aid)
            .bind(target_date)
            .bind(slot_hhmm)
            .bind(slot_hhmm)
            .bind(&bk_id)
            .bind(&bk_no)
            .bind(&branch_id)
            .bind(&driver_id)
            .bind(&driver_name)
            .bind(&driver_phone)
            .bind(drv_checked_in)
            .bind(&drv_ci_time)
            .bind(&vehicle_id)
            .bind(&plate_no)
            .bind(&passenger_name)
            .bind(&customer_name)
            .bind(&pickup_time)
            .bind(&pickup_address)
            .bind(pickup_lat)
            .bind(pickup_lng)
            .bind(base_lat)
            .bind(base_lng)
            .bind(&base_veh_addr)
            .bind(cur_lat)
            .bind(cur_lng)
            .bind(&cur_veh_addr)
            .bind(base_dist_km)
            .bind(cur_dist_km)
            .bind(base_eta_mins)
            .bind(cur_eta_mins)
            .bind(severity)
            .execute(pool)
            .await?;

            triggered_alerts += 1;
            if let Some(tx) = ws_tx {
                let _ = tx.send(WsEvent::MorningAlertCreated {
                    alert_id: aid.clone(),
                    alert_date: target_date.to_string(),
                    check_slot: slot_hhmm.to_string(),
                    booking_no: bk_no,
                    driver_name,
                    driver_phone: driver_phone_plain,
                    plate_no,
                    pickup_time,
                    pickup_address,
                    distance_km: cur_dist_km,
                    eta_minutes: cur_eta_mins,
                    severity: severity.to_string(),
                });
            }
            aid
        };
        let _ = alert_id;
    }

    if triggered_alerts > 0 {
        if let Some(tx) = ws_tx {
            let _ = tx.send(WsEvent::StateSynced {
                collection: "morning_alerts".to_string(),
            });
        }
    }

    Ok(triggered_alerts)
}

/// Ensures realistic initial check-in records (leaving some scheduled drivers UN-CHECKED-IN so visual alerts shine)
/// and today's 00:00 baseline + 05:00+ morning alerts exist idempotently.
pub async fn ensure_operational_checkins_and_morning_alerts(
    pool: &PgPool,
    today_iso: &str,
) -> Result<(), ApiError> {
    // 1. Seed sample driver GPS coordinates if still at exact factory default
    let drv_rows = crate::db::query(
        "SELECT d.id, d.account_id, d.branch_id, d.default_vehicle_id, d.today_vehicle_id,
                d.gps_address, a.full_name, a.phone, COALESCE(br.code, 'HN') AS branch_code
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN branches br ON br.id = d.branch_id
         WHERE a.status = 'ACTIVE'
         ORDER BY d.id ASC",
    )
    .fetch_all(pool)
    .await?;

    let sample_pts_hn: &[(f64, f64)] = &[
        (21.0321, 105.8126),
        (21.0168, 105.7838),
        (21.0308, 105.7828),
        (21.0662, 105.8215),
        (21.0114, 105.8492),
        (21.0272, 105.8992),
        (21.0028, 105.8152),
        (21.1186, 105.7812),
    ];
    let sample_pts_hp: &[(f64, f64)] = &[
        (20.8615, 106.6835),
        (20.8672, 106.5825),
        (20.9102, 106.5784),
    ];

    for (idx, dr) in drv_rows.iter().enumerate() {
        let cur_addr: String = dr.get("gps_address");
        if cur_addr.trim().is_empty() {
            let did: String = dr.get("id");
            let br_code: String = dr.get("branch_code");
            let (lat, lng) = if br_code.eq_ignore_ascii_case("HP") {
                sample_pts_hp[idx % sample_pts_hp.len()]
            } else {
                sample_pts_hn[idx % sample_pts_hn.len()]
            };
            let addr = describe_vietnam_gps(lat, lng);
            let ts = format!("{} 06:{:02}:10", today_iso, 15 + (idx % 40));
            let _ = crate::db::query(
                "UPDATE driver_profiles SET gps_lat = ?, gps_lng = ?, gps_address = ?, gps_updated_at = ? WHERE id = ?",
            )
            .bind(lat)
            .bind(lng)
            .bind(&addr)
            .bind(&ts)
            .bind(&did)
            .execute(pool)
            .await;
        }
    }

    let vn_now = chrono::Utc::now() + chrono::Duration::hours(7);
    let vn_hour: u32 = vn_now.format("%H").to_string().parse().unwrap_or(8);
    let vn_min: u32 = vn_now.format("%M").to_string().parse().unwrap_or(0);

    // 2. Seed sample check-ins for ~half of drivers on `today_iso` only during active daytime hours (>= 06:00) when 0 check-ins exist
    let existing_ci_today: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM driver_checkins WHERE checkin_date = ?",
    )
    .bind(today_iso)
    .fetch_one(pool)
    .await?;

    if existing_ci_today == 0 && !drv_rows.is_empty() && vn_hour >= 6 {
        for (idx, dr) in drv_rows.iter().enumerate() {
            // Leave every odd-indexed driver UN-CHECKED-IN so operator clearly sees both Checked-In and 🚨 CHƯA CHECK-IN!
            if idx % 2 == 1 {
                continue;
            }
            let did: String = dr.get("id");
            let acc_id: String = dr.get("account_id");
            let br_id: String = dr.get("branch_id");
            let br_code: String = dr.get("branch_code");
            let name: String = dr.get("full_name");
            let phone: String = dr.get("phone");
            let vid: Option<String> = dr
                .get::<Option<String>, _>("today_vehicle_id")
                .or_else(|| dr.get("default_vehicle_id"));

            let (pt_lat, pt_lng) = if br_code.eq_ignore_ascii_case("HP") {
                sample_pts_hp[idx % sample_pts_hp.len()]
            } else {
                sample_pts_hn[idx % sample_pts_hn.len()]
            };

            let (plate_no, v_lat, v_lng) = if let Some(ref v_id) = vid {
                if let Some(vr) = crate::db::query(
                    "SELECT plate_no, gps_lat, gps_lng FROM vehicles WHERE id = ?",
                )
                .bind(v_id)
                .fetch_optional(pool)
                .await?
                {
                    (
                        vr.get::<String, _>("plate_no"),
                        vr.get::<f64, _>("gps_lat"),
                        vr.get::<f64, _>("gps_lng"),
                    )
                } else {
                    ("30K-000.00".to_string(), pt_lat, pt_lng)
                }
            } else {
                ("Chưa gán xe".to_string(), pt_lat, pt_lng)
            };

            let app_lat = v_lat + 0.0003;
            let app_lng = v_lng - 0.0002;
            let app_addr = describe_vietnam_gps(app_lat, app_lng);
            let veh_addr = describe_vietnam_gps(v_lat, v_lng);
            let dist_m = (haversine_km(app_lat, app_lng, v_lat, v_lng) * 1000.0).round() as i64;
            let ci_time = format!("06:{:02}:{:02}", 18 + (idx * 5) % 35, 11 + (idx * 7) % 45);
            let ci_dt = format!("{} {}", today_iso, ci_time);
            let ci_id = format!("CHK-{}-SEED{:02}", today_iso.replace('-', ""), idx + 1);

            let _ = crate::db::query(
                "INSERT INTO driver_checkins (
                    id, driver_id, account_id, driver_name, driver_phone, branch_id,
                    vehicle_id, plate_no, checkin_date, checkin_time, checkin_datetime,
                    app_lat, app_lng, app_address, vehicle_lat, vehicle_lng, vehicle_address,
                    distance_app_to_vehicle_m, note
                 ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT (id) DO NOTHING",
            )
            .bind(&ci_id)
            .bind(&did)
            .bind(&acc_id)
            .bind(&name)
            .bind(&phone)
            .bind(&br_id)
            .bind(&vid)
            .bind(&plate_no)
            .bind(today_iso)
            .bind(&ci_time)
            .bind(&ci_dt)
            .bind(app_lat)
            .bind(app_lng)
            .bind(&app_addr)
            .bind(v_lat)
            .bind(v_lng)
            .bind(&veh_addr)
            .bind(dist_m)
            .bind("Check-in nhận ca buổi sáng trên App Tài xế")
            .execute(pool)
            .await;
        }
    }

    // 3. Ensure 00:00 baseline exists for `today_iso`, and if already >= 05:00 AM run the current 15-minute bucket check
    let base_cnt: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM morning_route_baselines WHERE alert_date = ?",
    )
    .bind(today_iso)
    .fetch_one(pool)
    .await?;

    if base_cnt == 0 {
        let _ = run_morning_baseline_00h_scan(pool, today_iso, false).await?;
        if vn_hour >= 5 {
            let bucket_slot = format!("{:02}:{:02}", vn_hour.min(11), (vn_min / 15) * 15);
            let _ = run_morning_15m_movement_check(pool, None, today_iso, &bucket_slot).await?;
        }
    }

    Ok(())
}

async fn read_scheduler_config(pool: &PgPool, key: &str) -> String {
    crate::db::query_scalar("SELECT config_value FROM system_configs WHERE config_key = ?")
        .bind(key)
        .fetch_optional(pool)
        .await
        .ok()
        .flatten()
        .unwrap_or_default()
}

async fn write_scheduler_config(pool: &PgPool, key: &str, val: &str, desc: &str) {
    let _ = crate::db::query(
        "INSERT INTO system_configs (config_key, config_value, description)
         VALUES (?, ?, ?)
         ON CONFLICT (config_key) DO UPDATE SET config_value = EXCLUDED.config_value",
    )
    .bind(key)
    .bind(val)
    .bind(desc)
    .execute(pool)
    .await;
}

/// Spawns the automatic background scheduler ticking every 20s in Vietnam timezone (`UTC+7`)
/// with state persisted in PostgreSQL (`system_configs`) so restarts or sleep/wake never miss a slot:
/// - At `00:00` daily: scans all scheduled vehicles to their nearest appointment (`run_morning_baseline_00h_scan`).
/// - Starting at `05:00` AM, every 15-minute bucket (`05:00`, `05:15`, `05:30`, `05:45`, ...):
///   checks whether driving time (`ETA`) from assigned vehicle to first appointment has changed;
///   if unchanged, pushes `MorningAlertCreated` + `morning_alerts` sync to Operator!
pub fn spawn_morning_noshow_scheduler(state: AppState) {
    tokio::spawn(async move {
        let mut last_00h_date =
            read_scheduler_config(&state.db, "morning_last_00h_scan_date").await;
        let mut last_15m_key =
            read_scheduler_config(&state.db, "morning_last_15m_slot_key").await;
        let mut interval = tokio::time::interval(std::time::Duration::from_secs(20));

        loop {
            interval.tick().await;
            let vn_now = chrono::Utc::now() + chrono::Duration::hours(7);
            let vn_date = if state.is_live_today_mode() {
                vn_now.format("%Y-%m-%d").to_string()
            } else {
                state.today_iso()
            };
            let hour: u32 = vn_now.format("%H").to_string().parse().unwrap_or(0);
            let minute: u32 = vn_now.format("%M").to_string().parse().unwrap_or(0);

            // 1. Daily 00:00 Baseline Scan (triggers at 00:00:xx on new date, or catches up immediately on boot)
            if last_00h_date != vn_date {
                let _ = state.active_today_iso().await;
                let force_00h = hour == 0 && minute < 10;
                if run_morning_baseline_00h_scan(&state.db, &vn_date, force_00h)
                    .await
                    .is_ok()
                {
                    let _ =
                        ensure_operational_checkins_and_morning_alerts(&state.db, &vn_date).await;
                    last_00h_date = vn_date.clone();
                    write_scheduler_config(
                        &state.db,
                        "morning_last_00h_scan_date",
                        &last_00h_date,
                        "Last Vietnam date scanned at 00:00 for vehicle-to-first-pickup baseline",
                    )
                    .await;
                }
            }

            // 2. Every 15-minute bucket starting from 05:00 AM (05:00, 05:15, 05:30, 05:45, ...)
            if hour >= 5 {
                let bucket_min = (minute / 15) * 15;
                let slot_hhmm = format!("{:02}:{:02}", hour, bucket_min);
                let slot_key = format!("{} {}", vn_date, slot_hhmm);
                if last_15m_key != slot_key {
                    if run_morning_15m_movement_check(
                        &state.db,
                        Some(&state.ws_tx),
                        &vn_date,
                        &slot_hhmm,
                    )
                    .await
                    .is_ok()
                    {
                        last_15m_key = slot_key;
                        write_scheduler_config(
                            &state.db,
                            "morning_last_15m_slot_key",
                            &last_15m_key,
                            "Last 15-minute morning check slot (YYYY-MM-DD HH:MM) executed from 05:00 AM",
                        )
                        .await;
                    }
                }
            }
        }
    });
}

#[derive(Deserialize)]
pub struct MorningAlertsQuery {
    pub date: Option<String>,
    pub branch: Option<String>,
    pub status: Option<String>,
    pub q: Option<String>,
}

/// GET /api/v1/morning-alerts — Dedicated Operator Morning No-Show Alert Screen (filterable by date)
async fn list_morning_alerts(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MorningAlertsQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    ensure_operational_checkins_and_morning_alerts_cached(&state, &today_iso).await?;

    let target_date = q
        .date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();

    // If operator inspects another date that already has bookings, ensure its 00:00 baseline is computed
    if target_date <= today_iso {
        let already_ensured = !state.is_test_schema
            && ENSURED_BASELINE_DATES
                .lock()
                .ok()
                .and_then(|g| g.as_ref().map(|s| s.contains(&target_date)))
                .unwrap_or(false);
        if !already_ensured {
            let cnt: i64 = crate::db::query_scalar(
                "SELECT COUNT(*) FROM morning_route_baselines WHERE alert_date = ?",
            )
            .bind(&target_date)
            .fetch_one(&state.db)
            .await?;
            if cnt == 0 {
                let _ = run_morning_baseline_00h_scan(&state.db, &target_date, false).await?;
            }
            if !state.is_test_schema {
                if let Ok(mut g) = ENSURED_BASELINE_DATES.lock() {
                    g.get_or_insert_with(HashSet::new)
                        .insert(target_date.clone());
                }
            }
        }
    }

    let branch_filter = q
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));
    let status_filter = q
        .status
        .as_deref()
        .map(str::trim)
        .unwrap_or("all")
        .to_lowercase();
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());

    // Fetch alerts for `target_date`
    let mut al_qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT ma.*, COALESCE(br.code, 'HN') AS branch_code
         FROM morning_noshow_alerts ma
         LEFT JOIN branches br ON br.id = ma.branch_id
         WHERE ma.alert_date = ",
    );
    al_qb.push_bind(&target_date);
    if let Some(br) = branch_filter {
        al_qb
            .push(" AND (UPPER(br.code) = UPPER(")
            .push_bind(br)
            .push(") OR UPPER(ma.branch_id) = UPPER(")
            .push_bind(br)
            .push("))");
    }
    if let Some(kw) = search_kw {
        let pat = format!("%{}%", kw.to_lowercase());
        al_qb
            .push(" AND (LOWER(ma.driver_name) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(ma.driver_phone) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(ma.plate_no) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(ma.booking_no) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(ma.passenger_name) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(ma.pickup_address) LIKE ")
            .push_bind(pat)
            .push(")");
    }
    al_qb.push(" ORDER BY ma.is_read ASC, CASE WHEN ma.call_status = 'PENDING' THEN 0 ELSE 1 END ASC, ma.pickup_time ASC");

    // Fetch 00:00 baseline rows for `target_date`
    let mut bl_qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT mb.*, COALESCE(br.code, 'HN') AS branch_code
         FROM morning_route_baselines mb
         LEFT JOIN branches br ON br.id = mb.branch_id
         WHERE mb.alert_date = ",
    );
    bl_qb.push_bind(&target_date);
    if let Some(br) = branch_filter {
        bl_qb
            .push(" AND (UPPER(br.code) = UPPER(")
            .push_bind(br)
            .push(") OR UPPER(mb.branch_id) = UPPER(")
            .push_bind(br)
            .push("))");
    }
    bl_qb.push(" ORDER BY mb.pickup_time ASC");

    let (today_kpi_row, all_alert_rows, bl_rows) = tokio::try_join!(
        crate::db::query(
            "SELECT
                COUNT(*) FILTER (WHERE is_read = 0) AS unread_total_today,
                COUNT(*) FILTER (WHERE call_status = 'PENDING') AS pending_call_today
             FROM morning_noshow_alerts
             WHERE alert_date = ?",
        )
        .bind(&today_iso)
        .fetch_one(&state.db),
        al_qb.build().fetch_all(&state.db),
        bl_qb.build().fetch_all(&state.db),
    )?;

    let unread_total_today: i64 = today_kpi_row.get("unread_total_today");
    let pending_call_today: i64 = today_kpi_row.get("pending_call_today");

    let mut alert_total = 0_i64;
    let mut unread_count = 0_i64;
    let mut pending_call_count = 0_i64;
    let mut called_confirmed_count = 0_i64;
    let mut need_sub_count = 0_i64;
    let mut alerts_json = Vec::new();

    for r in all_alert_rows {
        let is_read = r.get::<i64, _>("is_read") != 0;
        let call_status: String = r.get("call_status");

        alert_total += 1;
        if !is_read {
            unread_count += 1;
        }
        match call_status.as_str() {
            "CALLED_CONFIRMED" => called_confirmed_count += 1,
            "NO_ANSWER_NEED_SUB" => need_sub_count += 1,
            _ => pending_call_count += 1,
        }

        let include = match status_filter.as_str() {
            "unread" => !is_read,
            "pending_call" => call_status == "PENDING",
            "resolved" => call_status != "PENDING",
            _ => true,
        };
        if !include {
            continue;
        }

        alerts_json.push(serde_json::json!({
            "id": r.get::<String, _>("id"),
            "alert_date": r.get::<String, _>("alert_date"),
            "first_triggered_slot": r.get::<String, _>("first_triggered_slot"),
            "last_check_slot": r.get::<String, _>("last_check_slot"),
            "check_count": r.get::<i64, _>("check_count"),
            "booking_id": r.get::<String, _>("booking_id"),
            "booking_no": r.get::<String, _>("booking_no"),
            "branch": r.get::<String, _>("branch_code"),
            "driver_id": r.get::<Option<String>, _>("driver_id"),
            "driver_name": r.get::<String, _>("driver_name"),
            "driver_phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("driver_phone")),
            "driver_checked_in": r.get::<i64, _>("driver_checked_in") != 0,
            "driver_checkin_time": r.get::<Option<String>, _>("driver_checkin_time"),
            "vehicle_id": r.get::<String, _>("vehicle_id"),
            "plate_no": r.get::<String, _>("plate_no"),
            "passenger_name": r.get::<String, _>("passenger_name"),
            "customer_name": r.get::<String, _>("customer_name"),
            "pickup_time": r.get::<String, _>("pickup_time"),
            "pickup_address": r.get::<String, _>("pickup_address"),
            "pickup_lat": r.get::<f64, _>("pickup_lat"),
            "pickup_lng": r.get::<f64, _>("pickup_lng"),
            "baseline_vehicle_lat": r.get::<f64, _>("baseline_vehicle_lat"),
            "baseline_vehicle_lng": r.get::<f64, _>("baseline_vehicle_lng"),
            "baseline_vehicle_address": r.get::<String, _>("baseline_vehicle_address"),
            "current_vehicle_lat": r.get::<f64, _>("current_vehicle_lat"),
            "current_vehicle_lng": r.get::<f64, _>("current_vehicle_lng"),
            "current_vehicle_address": r.get::<String, _>("current_vehicle_address"),
            "baseline_distance_km": r.get::<f64, _>("baseline_distance_km"),
            "current_distance_km": r.get::<f64, _>("current_distance_km"),
            "baseline_eta_minutes": r.get::<i64, _>("baseline_eta_minutes"),
            "current_eta_minutes": r.get::<i64, _>("current_eta_minutes"),
            "eta_delta_minutes": r.get::<i64, _>("current_eta_minutes") - r.get::<i64, _>("baseline_eta_minutes"),
            "severity": r.get::<String, _>("severity"),
            "is_read": is_read,
            "read_at": r.get::<Option<String>, _>("read_at"),
            "read_by_name": r.get::<String, _>("read_by_name"),
            "call_status": call_status,
            "called_at": r.get::<Option<String>, _>("called_at"),
            "called_by_name": r.get::<String, _>("called_by_name"),
            "operator_note": r.get::<String, _>("operator_note"),
            "created_at": r.get::<String, _>("created_at"),
            "updated_at": r.get::<String, _>("updated_at"),
        }));
    }

    let baseline_total = bl_rows.len() as i64;
    let moved_on_time_count = bl_rows
        .iter()
        .filter(|r| r.get::<i64, _>("has_moved") != 0)
        .count() as i64;

    let baselines_json: Vec<serde_json::Value> = bl_rows
        .into_iter()
        .map(|r| {
            serde_json::json!({
                "id": r.get::<String, _>("id"),
                "alert_date": r.get::<String, _>("alert_date"),
                "booking_id": r.get::<String, _>("booking_id"),
                "booking_no": r.get::<String, _>("booking_no"),
                "branch": r.get::<String, _>("branch_code"),
                "driver_id": r.get::<Option<String>, _>("driver_id"),
                "driver_name": r.get::<String, _>("driver_name"),
                "driver_phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("driver_phone")),
                "vehicle_id": r.get::<String, _>("vehicle_id"),
                "plate_no": r.get::<String, _>("plate_no"),
                "passenger_name": r.get::<String, _>("passenger_name"),
                "pickup_time": r.get::<String, _>("pickup_time"),
                "pickup_address": r.get::<String, _>("pickup_address"),
                "pickup_lat": r.get::<f64, _>("pickup_lat"),
                "pickup_lng": r.get::<f64, _>("pickup_lng"),
                "baseline_vehicle_lat": r.get::<f64, _>("baseline_vehicle_lat"),
                "baseline_vehicle_lng": r.get::<f64, _>("baseline_vehicle_lng"),
                "baseline_vehicle_address": r.get::<String, _>("baseline_vehicle_address"),
                "baseline_distance_km": r.get::<f64, _>("baseline_distance_km"),
                "baseline_eta_minutes": r.get::<i64, _>("baseline_eta_minutes"),
                "latest_vehicle_lat": r.get::<f64, _>("latest_vehicle_lat"),
                "latest_vehicle_lng": r.get::<f64, _>("latest_vehicle_lng"),
                "latest_vehicle_address": r.get::<String, _>("latest_vehicle_address"),
                "latest_distance_km": r.get::<f64, _>("latest_distance_km"),
                "latest_eta_minutes": r.get::<i64, _>("latest_eta_minutes"),
                "has_moved": r.get::<i64, _>("has_moved") != 0,
                "scanned_at_00h": r.get::<String, _>("scanned_at_00h"),
                "last_checked_at": r.get::<String, _>("last_checked_at"),
            })
        })
        .collect();

    Ok(api_ok(serde_json::json!({
        "date": target_date,
        "today_date": today_iso,
        "unread_total_today": unread_total_today,
        "pending_call_today": pending_call_today,
        "summary": {
            "baseline_total": baseline_total,
            "moved_on_time_count": moved_on_time_count,
            "alert_total": alert_total,
            "unread_count": unread_count,
            "pending_call_count": pending_call_count,
            "called_confirmed_count": called_confirmed_count,
            "need_sub_count": need_sub_count,
        },
        "alerts": alerts_json,
        "baselines": baselines_json,
    })))
}

#[derive(Deserialize, Default)]
pub struct TriggerMorningScanReq {
    pub date: Option<String>,
    pub mode: Option<String>,
    pub slot_time: Option<String>,
}

/// POST /api/v1/morning-alerts/run-scan — Manual trigger for 00:00 baseline scan and/or 15-minute movement check
async fn trigger_morning_scan(
    State(state): State<AppState>,
    auth: AuthUser,
    body: Option<Json<TriggerMorningScanReq>>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let req = body.map(|Json(b)| b).unwrap_or_default();
    let today_iso = state.active_today_iso().await;
    let target_date = req
        .date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();
    let mode = req
        .mode
        .as_deref()
        .map(str::trim)
        .unwrap_or("both")
        .to_lowercase();

    let vn_now = chrono::Utc::now() + chrono::Duration::hours(7);
    let slot_hhmm = req
        .slot_time
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .unwrap_or_else(|| vn_now.format("%H:%M").to_string());

    let mut scanned = 0_usize;
    let mut alerts_triggered = 0_usize;

    if mode == "baseline_00h" || mode == "both" {
        scanned = run_morning_baseline_00h_scan(&state.db, &target_date, mode == "baseline_00h").await?;
    }
    if mode == "check_15m" || mode == "both" {
        alerts_triggered = run_morning_15m_movement_check(
            &state.db,
            Some(&state.ws_tx),
            &target_date,
            &slot_hhmm,
        )
        .await?;
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "date": target_date,
            "slot_time": slot_hhmm,
            "scanned_vehicles_00h": scanned,
            "alerts_triggered": alerts_triggered,
        }),
    ))
}

/// PATCH /api/v1/morning-alerts/{id}/read — Operator marks morning alert as read before calling driver
async fn mark_morning_alert_read(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let op_name: String = crate::db::query_scalar("SELECT full_name FROM accounts WHERE id = ?")
        .bind(&auth.0.sub)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_else(|| "Operator NORI".to_string());
    let now_vn = live_vietnam_timestamp_str();

    let affected = crate::db::query(
        "UPDATE morning_noshow_alerts
         SET is_read = 1, read_at = COALESCE(read_at, ?), read_by_name = CASE WHEN read_by_name = '' THEN ? ELSE read_by_name END, updated_at = ?
         WHERE id = ?",
    )
    .bind(&now_vn)
    .bind(&op_name)
    .bind(&now_vn)
    .bind(id.trim())
    .execute(&state.db)
    .await?
    .rows_affected();

    if affected == 0 {
        return Err(ApiError::not_found("Morning alert not found"));
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "morning_alerts".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "id": id.trim(),
            "is_read": true,
            "read_at": now_vn,
            "read_by_name": op_name,
        }),
    ))
}

#[derive(Deserialize, Default)]
pub struct MarkAllMorningAlertsReadReq {
    pub date: Option<String>,
    pub branch: Option<String>,
}

/// POST /api/v1/morning-alerts/read-all — Batch mark all unread morning alerts on target date as read (large fleet UX)
async fn mark_all_morning_alerts_read(
    State(state): State<AppState>,
    auth: AuthUser,
    body: Option<Json<MarkAllMorningAlertsReadReq>>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let req = body.map(|Json(b)| b).unwrap_or_default();
    let today_iso = state.active_today_iso().await;
    let target_date = req
        .date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();
    let branch_filter = req
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));

    let op_name: String = crate::db::query_scalar("SELECT full_name FROM accounts WHERE id = ?")
        .bind(&auth.0.sub)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_else(|| "Operator NORI".to_string());
    let now_vn = live_vietnam_timestamp_str();

    let affected = if let Some(br) = branch_filter {
        crate::db::query(
            "UPDATE morning_noshow_alerts
             SET is_read = 1,
                 read_at = COALESCE(read_at, ?),
                 read_by_name = CASE WHEN read_by_name = '' THEN ? ELSE read_by_name END,
                 updated_at = ?
             WHERE alert_date = ? AND is_read = 0
               AND (UPPER(branch_id) = UPPER(?) OR branch_id IN (SELECT id FROM branches WHERE UPPER(code) = UPPER(?)))",
        )
        .bind(&now_vn)
        .bind(&op_name)
        .bind(&now_vn)
        .bind(&target_date)
        .bind(br)
        .bind(br)
        .execute(&state.db)
        .await?
        .rows_affected()
    } else {
        crate::db::query(
            "UPDATE morning_noshow_alerts
             SET is_read = 1,
                 read_at = COALESCE(read_at, ?),
                 read_by_name = CASE WHEN read_by_name = '' THEN ? ELSE read_by_name END,
                 updated_at = ?
             WHERE alert_date = ? AND is_read = 0",
        )
        .bind(&now_vn)
        .bind(&op_name)
        .bind(&now_vn)
        .bind(&target_date)
        .execute(&state.db)
        .await?
        .rows_affected()
    };

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "morning_alerts".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "date": target_date,
            "marked_count": affected,
            "read_at": now_vn,
            "read_by_name": op_name,
        }),
    ))
}

#[derive(Deserialize)]
pub struct MorningAlertCallActionReq {
    pub call_status: String,
    pub operator_note: Option<String>,
}

/// POST /api/v1/morning-alerts/{id}/call-action — Operator records outcome after calling driver to prevent oversleeping / dispatch substitute BU
async fn record_morning_alert_call_action(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<MorningAlertCallActionReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let norm_status = match req.call_status.trim().to_uppercase().as_str() {
        "CALLED_CONFIRMED" => "CALLED_CONFIRMED",
        "NO_ANSWER_NEED_SUB" => "NO_ANSWER_NEED_SUB",
        "PENDING" => "PENDING",
        _ => return Err(ApiError::bad_request("MSG-COM-E01")),
    };

    let op_name: String = crate::db::query_scalar("SELECT full_name FROM accounts WHERE id = ?")
        .bind(&auth.0.sub)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_else(|| "Operator NORI".to_string());
    let now_vn = live_vietnam_timestamp_str();
    let note = req.operator_note.as_deref().unwrap_or("").trim().to_string();

    let alert_row = crate::db::query(
        "SELECT booking_id FROM morning_noshow_alerts WHERE id = ?",
    )
    .bind(id.trim())
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Morning alert not found"))?;
    let booking_id: String = alert_row.get("booking_id");

    crate::db::query(
        "UPDATE morning_noshow_alerts
         SET is_read = 1,
             read_at = COALESCE(read_at, ?),
             read_by_name = CASE WHEN read_by_name = '' THEN ? ELSE read_by_name END,
             call_status = ?,
             called_at = ?,
             called_by_name = ?,
             operator_note = ?,
             updated_at = ?
         WHERE id = ?",
    )
    .bind(&now_vn)
    .bind(&op_name)
    .bind(norm_status)
    .bind(&now_vn)
    .bind(&op_name)
    .bind(&note)
    .bind(&now_vn)
    .bind(id.trim())
    .execute(&state.db)
    .await?;

    if norm_status == "NO_ANSWER_NEED_SUB" {
        let sub_note = if note.is_empty() {
            format!("[Cảnh báo sáng {}] Gọi TX không nghe máy -> Chuyển chờ xe BU thay thế", &now_vn[11..16])
        } else {
            format!("[Cảnh báo sáng] {}", note)
        };
        crate::db::query(
            "UPDATE bookings
             SET status = 'NEED_SUB', color_state = 'YELLOW', dispatch_note = ?
             WHERE id = ? AND status NOT IN ('CANCELLED', 'REJECTED')",
        )
        .bind(&sub_note)
        .bind(&booking_id)
        .execute(&state.db)
        .await?;

        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "morning_alerts".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "id": id.trim(),
            "booking_id": booking_id,
            "call_status": norm_status,
            "called_at": now_vn,
            "called_by_name": op_name,
            "operator_note": note,
        }),
    ))
}
