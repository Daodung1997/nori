use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::{Duration as StdDuration, Instant};

use axum::{
    extract::{Path, Query, State},
    routing::{get, post, put},
    Json, Router,
};
use chrono::{Datelike, Duration, NaiveDate};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};
use uuid::Uuid;

static WEEKLY_CALENDAR_SEED_READY: AtomicBool = AtomicBool::new(false);
static LAST_CALENDAR_READ_HEAL_AT: Mutex<Option<Instant>> = Mutex::new(None);

use crate::{
    auth_guard::{AuthUser, Claims},
    domain::validation::{next_booking_no, parse_date, parse_hhmm, validate_within_contract},
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/calendar-schedules",
            get(list_calendar_schedules).post(create_calendar_schedules),
        )
        .route("/calendar-schedules/copy-week", post(copy_week_schedules))
        .route(
            "/calendar-schedules/{id}",
            put(update_calendar_schedule).delete(delete_calendar_schedule),
        )
}

#[derive(Debug, Clone, Serialize)]
pub struct AssignedDriverInfoDto {
    pub driver_id: Option<String>,
    pub driver_name: String,
    pub driver_phone: String,
    pub driver_avatar_url: String,
    pub vehicle_id: Option<String>,
    pub plate_no: String,
    pub vehicle_model: String,
    pub contract_id: Option<String>,
}

/// Sanitized (privacy-preserving) busy time interval on the customer's assigned driver / vehicle
/// so Customer App can perform instant client-side anti-overlap validation and render busy blocks
/// without leaking other passengers' names or itineraries.
#[derive(Debug, Clone, Serialize)]
pub struct DriverBusySlotDto {
    pub date: String,
    pub start_time: String,
    pub end_time: String,
    pub slot_kind: String, // OWN_TRIP | OTHER_TRIP | DRIVER_LEAVE | VEHICLE_MAINT
    pub booking_id: Option<String>,
    pub booking_no: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct CalendarScheduleDto {
    pub id: String,
    pub owner_account_id: String,
    pub customer_profile_id: Option<String>,
    pub company_name: String,
    pub contract_id: Option<String>,
    pub assigned_driver_id: Option<String>,
    pub driver_name: String,
    pub driver_phone: String,
    pub driver_avatar_url: String,
    pub assigned_driver_name: String,
    pub assigned_driver_phone: String,
    pub assigned_vehicle_id: Option<String>,
    pub plate_no: String,
    pub passenger_name: String,
    pub passenger_phone: String,
    pub dept_name: String,
    pub schedule_date: String,
    pub start_time: String,
    pub end_time: String,
    pub title: String,
    pub route_text: String,
    pub maps_url: String,
    pub note: String,
    pub color_tag: String,
    pub repeat_group_id: String,
    pub status: String,
    pub linked_booking_id: Option<String>,
    pub linked_booking_no: Option<String>,
    pub linked_trip_step: Option<String>,
    pub linked_actual_pickup_time: String,
    pub linked_actual_dropoff_time: String,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Deserialize)]
pub struct CalendarQuery {
    pub from: Option<String>,
    pub to: Option<String>,
    pub from_date: Option<String>,
    pub to_date: Option<String>,
    pub driver_id: Option<String>,
    pub q: Option<String>,
}

fn parse_valid_hhmm(raw: &str) -> Result<String, ApiError> {
    let trimmed = raw.trim();
    let Some((h_str, m_str)) = trimmed.split_once(':') else {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Định dạng giờ không hợp lệ (cần HH:MM).",
        ));
    };
    let h: u32 = h_str
        .parse()
        .map_err(|_| ApiError::bad_request("MSG-COM-E01"))?;
    let m: u32 = m_str
        .parse()
        .map_err(|_| ApiError::bad_request("MSG-COM-E01"))?;
    if h > 23 || m > 59 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    Ok(format!("{:02}:{:02}", h, m))
}

fn parse_valid_iso_date(raw: &str) -> Result<NaiveDate, ApiError> {
    NaiveDate::parse_from_str(raw.trim(), "%Y-%m-%d")
        .map_err(|_| ApiError::bad_request_detail("MSG-COM-E01", "Ngày không đúng định dạng YYYY-MM-DD."))
}

fn normalize_color_tag(raw: Option<&str>) -> &'static str {
    match raw.unwrap_or("BLUE").trim().to_uppercase().as_str() {
        "EMERALD" | "GREEN" => "EMERALD",
        "AMBER" | "ORANGE" | "YELLOW" => "AMBER",
        "VIOLET" | "PURPLE" => "VIOLET",
        "ROSE" | "RED" => "ROSE",
        _ => "BLUE",
    }
}

fn build_auto_maps_url(route_text: &str) -> String {
    let base_part = route_text
        .split('(')
        .next()
        .unwrap_or(route_text)
        .trim();
    let stops: Vec<&str> = base_part
        .split("->")
        .flat_map(|s| s.split('→'))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .collect();
    if stops.is_empty() {
        return String::new();
    }
    let encode = |s: &str| -> String {
        let mut out = String::new();
        for b in s.as_bytes() {
            if b.is_ascii_alphanumeric() || matches!(*b, b'-' | b'_' | b'.') {
                out.push(*b as char);
            } else if *b == b' ' {
                out.push('+');
            } else {
                out.push_str(&format!("%{:02X}", b));
            }
        }
        out
    };
    if stops.len() == 1 {
        format!(
            "https://www.google.com/maps/search/?api=1&query={}",
            encode(stops[0])
        )
    } else {
        let origin = encode(stops[0]);
        let dest = encode(stops[stops.len() - 1]);
        if stops.len() > 2 {
            let wp: Vec<String> = stops[1..stops.len() - 1].iter().map(|s| encode(s)).collect();
            format!(
                "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&waypoints={}&travelmode=driving",
                origin,
                dest,
                wp.join("%7C")
            )
        } else {
            format!(
                "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&travelmode=driving",
                origin, dest
            )
        }
    }
}

/// Resolves the assigned driver & vehicle for a specific customer account:
/// 1. Direct contract assignment (`contract_assigned_accounts` -> `contracts.paired_driver_id`)
/// 2. Most recent active confirmed booking of this account (`bookings.requester_account_id`)
/// 3. Active contract of the account's company with a `paired_driver_id`
pub async fn resolve_assigned_driver_for_account(
    pool: &PgPool,
    account_id: &str,
    customer_profile_id: Option<&str>,
) -> Result<AssignedDriverInfoDto, ApiError> {
    // 1. Direct contract assignment
    if let Some(r) = crate::db::query(
        "SELECT ct.id AS contract_id, ct.paired_driver_id AS driver_id, ct.paired_vehicle_id AS vehicle_id,
                COALESCE(da.full_name, '') AS driver_name, COALESCE(da.phone, '') AS driver_phone,
                COALESCE(dp.avatar_url, '') AS driver_avatar_url,
                COALESCE(v.plate_no, '') AS plate_no, COALESCE(v.model_name, '') AS vehicle_model
         FROM contract_assigned_accounts caa
         JOIN contracts ct ON ct.id = caa.contract_id
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.today_vehicle_id, dp.default_vehicle_id)
         WHERE caa.account_id = ? AND ct.paired_driver_id IS NOT NULL
         ORDER BY ct.id ASC LIMIT 1",
    )
    .bind(account_id)
    .fetch_optional(pool)
    .await?
    {
        return Ok(AssignedDriverInfoDto {
            driver_id: r.get("driver_id"),
            driver_name: r.get("driver_name"),
            driver_phone: crate::domain::crypto_vault::decrypt_phone(
                &r.get::<String, _>("driver_phone"),
            ),
            driver_avatar_url: r.get("driver_avatar_url"),
            vehicle_id: r.get("vehicle_id"),
            plate_no: r.get("plate_no"),
            vehicle_model: r.get("vehicle_model"),
            contract_id: r.get("contract_id"),
        });
    }

    // 2. Most recent active booking created for/by this user
    if let Some(r) = crate::db::query(
        "SELECT b.contract_id, b.driver_id, b.vehicle_id,
                COALESCE(da.full_name, '') AS driver_name, COALESCE(da.phone, '') AS driver_phone,
                COALESCE(dp.avatar_url, '') AS driver_avatar_url,
                COALESCE(v.plate_no, '') AS plate_no, COALESCE(v.model_name, '') AS vehicle_model
         FROM bookings b
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         LEFT JOIN vehicles v ON v.id = COALESCE(b.vehicle_id, dp.today_vehicle_id, dp.default_vehicle_id)
         WHERE b.requester_account_id = ?
           AND b.driver_id IS NOT NULL
           AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
         ORDER BY b.start_date DESC, b.id DESC LIMIT 1",
    )
    .bind(account_id)
    .fetch_optional(pool)
    .await?
    {
        return Ok(AssignedDriverInfoDto {
            driver_id: r.get("driver_id"),
            driver_name: r.get("driver_name"),
            driver_phone: crate::domain::crypto_vault::decrypt_phone(
                &r.get::<String, _>("driver_phone"),
            ),
            driver_avatar_url: r.get("driver_avatar_url"),
            vehicle_id: r.get("vehicle_id"),
            plate_no: r.get("plate_no"),
            vehicle_model: r.get("vehicle_model"),
            contract_id: r.get("contract_id"),
        });
    }

    // 3. Company paired contract fallback
    if let Some(cprof) = customer_profile_id.filter(|s| !s.trim().is_empty()) {
        if let Some(r) = crate::db::query(
            "SELECT ct.id AS contract_id, ct.paired_driver_id AS driver_id, ct.paired_vehicle_id AS vehicle_id,
                    COALESCE(da.full_name, '') AS driver_name, COALESCE(da.phone, '') AS driver_phone,
                    COALESCE(dp.avatar_url, '') AS driver_avatar_url,
                    COALESCE(v.plate_no, '') AS plate_no, COALESCE(v.model_name, '') AS vehicle_model
             FROM contracts ct
             LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
             LEFT JOIN accounts da ON da.id = dp.account_id
             LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.today_vehicle_id, dp.default_vehicle_id)
             WHERE ct.customer_profile_id = ? AND ct.paired_driver_id IS NOT NULL
             ORDER BY CASE WHEN ct.approver_account_id = ? THEN 0 WHEN ct.rental_model = 'FIXED' THEN 1 ELSE 2 END ASC,
                      ct.id ASC
             LIMIT 1",
        )
        .bind(cprof)
        .bind(account_id)
        .fetch_optional(pool)
        .await?
        {
            return Ok(AssignedDriverInfoDto {
                driver_id: r.get("driver_id"),
                driver_name: r.get("driver_name"),
                driver_phone: crate::domain::crypto_vault::decrypt_phone(
                    &r.get::<String, _>("driver_phone"),
                ),
                driver_avatar_url: r.get("driver_avatar_url"),
                vehicle_id: r.get("vehicle_id"),
                plate_no: r.get("plate_no"),
                vehicle_model: r.get("vehicle_model"),
                contract_id: r.get("contract_id"),
            });
        }
    }

    Ok(AssignedDriverInfoDto {
        driver_id: None,
        driver_name: String::new(),
        driver_phone: String::new(),
        driver_avatar_url: String::new(),
        vehicle_id: None,
        plate_no: String::new(),
        vehicle_model: String::new(),
        contract_id: None,
    })
}

/// Seeds realistic personal weekly calendar itineraries once (when table is empty) for demo accounts
/// so both Customer App and Driver App immediately showcase weekly planning + strict per-user privacy.
async fn ensure_initial_weekly_calendar_seed(
    pool: &PgPool,
    today_iso: &str,
    use_process_cache: bool,
) -> Result<(), ApiError> {
    if use_process_cache && WEEKLY_CALENDAR_SEED_READY.load(Ordering::Relaxed) {
        return Ok(());
    }
    let total_existing: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM customer_calendar_schedules")
            .fetch_one(pool)
            .await?;
    if total_existing > 0 {
        if use_process_cache {
            WEEKLY_CALENDAR_SEED_READY.store(true, Ordering::Relaxed);
        }
        return Ok(());
    }

    let Ok(today_d) = NaiveDate::parse_from_str(today_iso, "%Y-%m-%d") else {
        return Ok(());
    };
    let days_from_mon = i64::from(today_d.weekday().num_days_from_monday());
    let monday = today_d - Duration::days(days_from_mon);

    // Check U-C01 (Tanaka Kenji, CP-01, Driver D01) & U-C02 (Nguyen Hoang Nam, CP-01, Driver D02)
    let u1_exists: Option<String> =
        crate::db::query_scalar("SELECT id FROM accounts WHERE id = 'U-C01'")
            .fetch_optional(pool)
            .await?;
    if u1_exists.is_some() {
        let tanaka_week = [
            (0_i64, "07:30", "11:45", "Đi nhà máy KCN Thăng Long", "Myrcella Đào Tấn -> KCN Thăng Long", "Họp giao ban sản xuất đầu tuần", "BLUE"),
            (0_i64, "14:00", "17:30", "Làm việc tại Lotte Center", "KCN Thăng Long -> Lotte Center Hà Nội -> Đào Tấn", "Gặp đối tác cung ứng linh kiện", "EMERALD"),
            (1_i64, "07:30", "17:00", "Trực điều hành Nhà máy Thăng Long", "Myrcella Đào Tấn -> KCN Thăng Long -> Đào Tấn", "Lịch cố định Thứ 3", "BLUE"),
            (2_i64, "08:00", "12:00", "Khảo sát KCN Yên Phong Bắc Ninh", "Myrcella Đào Tấn -> KCN Yên Phong (Bắc Ninh)", "Kiểm tra kho ngoại quan", "VIOLET"),
            (3_i64, "07:30", "17:00", "Nhà máy KCN Thăng Long", "Myrcella Đào Tấn -> KCN Thăng Long -> Đào Tấn", "Đón đúng 07:25 trước sảnh", "BLUE"),
            (4_i64, "08:30", "16:30", "Tổng kết tuần tại VP & Nhà máy", "Myrcella Đào Tấn -> KCN Thăng Long -> Keangnam -> Đào Tấn", "Chiều ghé Keangnam 45 phút", "AMBER"),
        ];
        for (idx, (offset, st, et, title, route, note, color)) in tanaka_week.into_iter().enumerate() {
            let dt = (monday + Duration::days(offset)).format("%Y-%m-%d").to_string();
            let maps = build_auto_maps_url(route);
            let id = format!("CAL-SEED-UC01-{:02}", idx + 1);
            crate::db::query(
                "INSERT INTO customer_calendar_schedules (
                    id, owner_account_id, customer_profile_id, contract_id, assigned_driver_id, assigned_vehicle_id,
                    passenger_name, passenger_phone, dept_name, schedule_date, start_time, end_time,
                    title, route_text, maps_url, note, color_tag, repeat_group_id, status
                 )
                 VALUES (?, 'U-C01', 'CP-01', 'C01', 'D01', 'V01', 'Tanaka Kenji', '0901234567', 'Ban Giám đốc', ?, ?, ?, ?, ?, ?, ?, ?, 'GRP-UC01-W1', 'PLANNED')
                 ON CONFLICT (id) DO NOTHING",
            )
            .bind(&id)
            .bind(&dt)
            .bind(st)
            .bind(et)
            .bind(title)
            .bind(route)
            .bind(&maps)
            .bind(note)
            .bind(color)
            .execute(pool)
            .await?;
        }
    }

    let u2_exists: Option<String> =
        crate::db::query_scalar("SELECT id FROM accounts WHERE id = 'U-C02'")
            .fetch_optional(pool)
            .await?;
    if u2_exists.is_some() {
        let nam_week = [
            (0_i64, "08:30", "12:00", "Gặp khách hàng KCN Đồng Văn III", "VP Kim Mã -> KCN Đồng Văn III (Hà Nam)", "Mang theo tài liệu mẫu", "EMERALD"),
            (2_i64, "09:00", "15:30", "Làm việc tại Khu CNC Hòa Lạc", "VP Kim Mã -> Khu Công nghệ cao Hòa Lạc -> VP Kim Mã", "Lịch cá nhân Phòng Kinh doanh", "AMBER"),
            (4_i64, "13:30", "17:30", "Họp đối tác KCN Thăng Long II", "VP Kim Mã -> KCN Thăng Long II (Hưng Yên)", "Đón tại sảnh tòa nhà Kim Mã", "VIOLET"),
        ];
        for (idx, (offset, st, et, title, route, note, color)) in nam_week.into_iter().enumerate() {
            let dt = (monday + Duration::days(offset)).format("%Y-%m-%d").to_string();
            let maps = build_auto_maps_url(route);
            let id = format!("CAL-SEED-UC02-{:02}", idx + 1);
            crate::db::query(
                "INSERT INTO customer_calendar_schedules (
                    id, owner_account_id, customer_profile_id, contract_id, assigned_driver_id, assigned_vehicle_id,
                    passenger_name, passenger_phone, dept_name, schedule_date, start_time, end_time,
                    title, route_text, maps_url, note, color_tag, repeat_group_id, status
                 )
                 VALUES (?, 'U-C02', 'CP-01', 'C02', 'D02', 'V02', 'Nguyễn Hoàng Nam', '0905556677', 'Phòng Kinh doanh', ?, ?, ?, ?, ?, ?, ?, ?, 'GRP-UC02-W1', 'PLANNED')
                 ON CONFLICT (id) DO NOTHING",
            )
            .bind(&id)
            .bind(&dt)
            .bind(st)
            .bind(et)
            .bind(title)
            .bind(route)
            .bind(&maps)
            .bind(note)
            .bind(color)
            .execute(pool)
            .await?;
        }
    }

    Ok(())
}

async fn query_schedules_for_claims(
    pool: &PgPool,
    claims: &Claims,
    from_opt: Option<&str>,
    to_opt: Option<&str>,
    driver_filter: Option<&str>,
    keyword_opt: Option<&str>,
) -> Result<Vec<CalendarScheduleDto>, ApiError> {
    let from_iso = from_opt.map(str::trim).unwrap_or("");
    let to_iso = to_opt.map(str::trim).unwrap_or("");
    let kw = keyword_opt.map(str::trim).unwrap_or("").to_lowercase();

    let select_cols = "SELECT s.*,
                        COALESCE(cp.name, '') AS company_name,
                        COALESCE(NULLIF(bda.full_name, ''), da.full_name, '') AS eff_driver_name,
                        COALESCE(NULLIF(bda.phone, ''), da.phone, '') AS eff_driver_phone,
                        COALESCE(NULLIF(bdp.avatar_url, ''), dp.avatar_url, '') AS eff_driver_avatar_url,
                        COALESCE(NULLIF(bv.plate_no, ''), v.plate_no, '') AS eff_plate_no,
                        bk.id AS linked_booking_id,
                        bk.booking_no AS linked_booking_no,
                        bk.status AS linked_booking_status,
                        bk.trip_step AS linked_trip_step,
                        bk.driver_id AS linked_driver_id,
                        COALESCE(bk.actual_pickup_time, '') AS linked_actual_pickup_time,
                        COALESCE(bk.actual_dropoff_time, '') AS linked_actual_dropoff_time
                 FROM customer_calendar_schedules s
                 LEFT JOIN customer_profiles cp ON cp.id = s.customer_profile_id
                 LEFT JOIN driver_profiles dp ON dp.id = s.assigned_driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 LEFT JOIN vehicles v ON v.id = COALESCE(s.assigned_vehicle_id, dp.today_vehicle_id, dp.default_vehicle_id)
                 LEFT JOIN LATERAL (
                     SELECT b.id, b.booking_no, b.status, b.trip_step, b.driver_id, b.vehicle_id,
                            b.actual_pickup_time, b.actual_dropoff_time
                     FROM bookings b
                     WHERE b.status NOT IN ('CANCELLED', 'REJECTED')
                       AND (
                           (s.linked_booking_id IS NOT NULL AND b.id = s.linked_booking_id)
                           OR (
                               s.schedule_date BETWEEN b.start_date AND COALESCE(NULLIF(b.end_date, ''), b.start_date)
                               AND b.start_time < s.end_time
                               AND b.end_time > s.start_time
                               AND (
                                   s.assigned_driver_id IS NULL
                                   OR b.driver_id IS NULL
                                   OR b.driver_id = s.assigned_driver_id
                               )
                               AND (
                                   b.requester_account_id = s.owner_account_id
                                   OR (
                                       s.customer_profile_id IS NOT NULL
                                       AND b.customer_profile_id = s.customer_profile_id
                                       AND LOWER(TRIM(b.passenger_name)) = LOWER(TRIM(s.passenger_name))
                                   )
                               )
                           )
                       )
                     ORDER BY CASE
                                  WHEN s.linked_booking_id IS NOT NULL AND b.id = s.linked_booking_id THEN 0
                                  WHEN b.start_time = s.start_time THEN 1
                                  WHEN b.requester_account_id = s.owner_account_id THEN 2
                                  ELSE 3
                              END ASC,
                              b.created_at DESC
                     LIMIT 1
                 ) bk ON TRUE
                 LEFT JOIN driver_profiles bdp ON bdp.id = bk.driver_id
                 LEFT JOIN accounts bda ON bda.id = bdp.account_id
                 LEFT JOIN vehicles bv ON bv.id = bk.vehicle_id";

    let rows = match claims.role.as_str() {
        "R01" => {
            let drv_f = driver_filter.map(str::trim).unwrap_or("");
            crate::db::query(&format!(
                "{} WHERE s.status != 'CANCELLED'
                   AND (? = '' OR s.schedule_date >= ?)
                   AND (? = '' OR s.schedule_date <= ?)
                   AND (? = '' OR s.assigned_driver_id = ? OR bk.driver_id = ?)
                 ORDER BY s.schedule_date ASC, s.start_time ASC, s.id ASC",
                select_cols
            ))
            .bind(from_iso)
            .bind(from_iso)
            .bind(to_iso)
            .bind(to_iso)
            .bind(drv_f)
            .bind(drv_f)
            .bind(drv_f)
            .fetch_all(pool)
            .await?
        }
        "R02" => {
            let did = claims.driver_id.as_deref().unwrap_or("__NONE__");
            crate::db::query(&format!(
                "{} WHERE s.status != 'CANCELLED'
                   AND (s.assigned_driver_id = ? OR bk.driver_id = ?)
                   AND (? = '' OR s.schedule_date >= ?)
                   AND (? = '' OR s.schedule_date <= ?)
                 ORDER BY s.schedule_date ASC, s.start_time ASC, s.id ASC",
                select_cols
            ))
            .bind(did)
            .bind(did)
            .bind(from_iso)
            .bind(from_iso)
            .bind(to_iso)
            .bind(to_iso)
            .fetch_all(pool)
            .await?
        }
        // R03, R04, R05: STRICT PER-USER ISOLATION — even users in the same company ONLY see their own schedule!
        _ => {
            crate::db::query(&format!(
                "{} WHERE s.status != 'CANCELLED'
                   AND s.owner_account_id = ?
                   AND (? = '' OR s.schedule_date >= ?)
                   AND (? = '' OR s.schedule_date <= ?)
                 ORDER BY s.schedule_date ASC, s.start_time ASC, s.id ASC",
                select_cols
            ))
            .bind(&claims.sub)
            .bind(from_iso)
            .bind(from_iso)
            .bind(to_iso)
            .bind(to_iso)
            .fetch_all(pool)
            .await?
        }
    };

    let mut out = Vec::with_capacity(rows.len());
    for r in rows {
        let raw_status: String = r.get("status");
        let assigned_driver_id: Option<String> = r.get("assigned_driver_id");
        let linked_booking_id: Option<String> = r.get("linked_booking_id");
        let linked_booking_no: Option<String> = r.get("linked_booking_no");
        let linked_booking_status: Option<String> = r.get("linked_booking_status");
        let linked_trip_step: Option<String> = r.get("linked_trip_step");
        let linked_driver_id: Option<String> = r.get("linked_driver_id");

        let effective_status = if raw_status.eq_ignore_ascii_case("CANCELLED") {
            "CANCELLED".to_string()
        } else if let Some(ref b_st) = linked_booking_status {
            let st_up = b_st.trim().to_uppercase();
            let step_low = linked_trip_step
                .as_deref()
                .unwrap_or("")
                .trim()
                .to_lowercase();
            if step_low == "done" || st_up == "COMPLETED" {
                "COMPLETED".to_string()
            } else if matches!(step_low.as_str(), "picking" | "arrived" | "onboard") {
                "IN_PROGRESS".to_string()
            } else if st_up == "NEED_SUB" {
                "NEED_SUB".to_string()
            } else if matches!(st_up.as_str(), "DRAFT" | "UNASSIGNED" | "PENDING_CORP")
                || linked_driver_id
                    .as_deref()
                    .map(str::trim)
                    .unwrap_or("")
                    .is_empty()
            {
                "AWAITING_DISPATCH".to_string()
            } else {
                "DISPATCHED".to_string()
            }
        } else if assigned_driver_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .is_some()
        {
            "DRIVER_SYNCED".to_string()
        } else {
            "AWAITING_DISPATCH".to_string()
        };

        let driver_name: String = r.get("eff_driver_name");
        let driver_phone = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("eff_driver_phone"));
        let driver_avatar_url: String = r.try_get("eff_driver_avatar_url").unwrap_or_default();
        let plate_no: String = r.get("eff_plate_no");
        let title: String = r.get("title");
        let route_text: String = r.get("route_text");
        let passenger_name: String = r.get("passenger_name");
        let company_name: String = r.get("company_name");

        if !kw.is_empty() {
            let hay = format!(
                "{} {} {} {} {} {}",
                title.to_lowercase(),
                route_text.to_lowercase(),
                passenger_name.to_lowercase(),
                company_name.to_lowercase(),
                driver_name.to_lowercase(),
                plate_no.to_lowercase()
            );
            if !hay.contains(&kw) {
                continue;
            }
        }

        let eff_assigned_drv = linked_driver_id
            .filter(|s| !s.trim().is_empty())
            .or(assigned_driver_id);

        out.push(CalendarScheduleDto {
            id: r.get("id"),
            owner_account_id: r.get("owner_account_id"),
            customer_profile_id: r.get("customer_profile_id"),
            company_name,
            contract_id: r.get("contract_id"),
            assigned_driver_id: eff_assigned_drv,
            assigned_driver_name: driver_name.clone(),
            assigned_driver_phone: driver_phone.clone(),
            driver_name,
            driver_phone,
            driver_avatar_url,
            assigned_vehicle_id: r.get("assigned_vehicle_id"),
            plate_no,
            passenger_name,
            passenger_phone: crate::domain::crypto_vault::decrypt_phone(
                &r.get::<String, _>("passenger_phone"),
            ),
            dept_name: r.get("dept_name"),
            schedule_date: r.get("schedule_date"),
            start_time: r.get("start_time"),
            end_time: r.get("end_time"),
            title,
            route_text,
            maps_url: r.get("maps_url"),
            note: r.get("note"),
            color_tag: r.get("color_tag"),
            repeat_group_id: r.get("repeat_group_id"),
            status: effective_status,
            linked_booking_id,
            linked_booking_no,
            linked_trip_step,
            linked_actual_pickup_time: r
                .try_get::<String, _>("linked_actual_pickup_time")
                .unwrap_or_default(),
            linked_actual_dropoff_time: r
                .try_get::<String, _>("linked_actual_dropoff_time")
                .unwrap_or_default(),
            created_at: r.get("created_at"),
            updated_at: r.get("updated_at"),
        });
    }

    Ok(out)
}

async fn is_fixed_booking_suspended_on_day(
    pool: &PgPool,
    rental_type: &str,
    is_substitute_bu: i64,
    vehicle_id: Option<&str>,
    driver_id: Option<&str>,
    day_str: &str,
) -> Result<bool, ApiError> {
    if !rental_type.eq_ignore_ascii_case("FIXED") || is_substitute_bu != 0 {
        return Ok(false);
    }
    let vid = vehicle_id.map(str::trim).filter(|s| !s.is_empty());
    let did = driver_id.map(str::trim).filter(|s| !s.is_empty());
    if vid.is_none() && did.is_none() {
        return Ok(false);
    }
    let hit: Option<String> = crate::db::query_scalar(
        "SELECT id FROM monthly_off_schedules
         WHERE off_date = ?
           AND ((? IS NOT NULL AND vehicle_id = ?) OR (? IS NOT NULL AND driver_id = ?))
         LIMIT 1",
    )
    .bind(day_str)
    .bind(vid)
    .bind(vid)
    .bind(did)
    .bind(did)
    .fetch_optional(pool)
    .await?;
    Ok(hit.is_some())
}

fn split_calendar_route_pickup_dropoff(route_text: &str) -> (String, String) {
    let base = route_text.split('(').next().unwrap_or(route_text).trim();
    let stops: Vec<&str> = base
        .split("->")
        .flat_map(|s| s.split('→'))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .collect();
    if stops.is_empty() {
        (route_text.trim().to_string(), String::new())
    } else if stops.len() == 1 {
        (stops[0].to_string(), String::new())
    } else {
        (stops[0].to_string(), stops[1..].join(" → "))
    }
}

/// Validates that a customer calendar schedule does NOT collide with:
/// 1) The customer's own calendar schedules or operational bookings
/// 2) The assigned driver's / vehicle's active operational bookings or other customers' calendar schedules
/// 3) Another customer's dedicated FIXED contract pair (unless Monthly-Off is reported)
#[allow(clippy::too_many_arguments)]
async fn validate_calendar_slot_conflicts(
    pool: &PgPool,
    owner_account_id: &str,
    customer_profile_id: Option<&str>,
    contract_id: Option<&str>,
    assigned_driver_id: Option<&str>,
    assigned_vehicle_id: Option<&str>,
    dt: &str,
    start_time: &str,
    end_time: &str,
    exclude_cal_id: Option<&str>,
    exclude_booking_id: Option<&str>,
) -> Result<(), ApiError> {
    let excl_cal = exclude_cal_id.unwrap_or("");
    let excl_bk = exclude_booking_id.unwrap_or("");
    let req_smin = parse_hhmm(start_time)?;
    let req_emin = parse_hhmm(end_time)?;
    if req_emin - req_smin < 15 {
        return Err(ApiError::bad_request_detail(
            "MSG-WEB-E05",
            "Thời lượng lịch trình tối thiểu phải từ 15 phút trở lên.",
        ));
    }

    let buffer_min: i32 = crate::db::query_scalar::<_, String>(
        "SELECT config_value FROM system_configs WHERE config_key = 'turnaround_buffer_minutes'",
    )
    .fetch_optional(pool)
    .await?
    .and_then(|v| v.parse::<i32>().ok())
    .unwrap_or(0)
    .max(0);

    // 1. Self overlap in customer_calendar_schedules
    let self_cal = crate::db::query(
        "SELECT start_time, end_time, title
         FROM customer_calendar_schedules
         WHERE owner_account_id = ?
           AND schedule_date = ?
           AND id != ?
           AND status != 'CANCELLED'
           AND start_time < ?
           AND end_time > ?
         LIMIT 1",
    )
    .bind(owner_account_id)
    .bind(dt)
    .bind(excl_cal)
    .bind(end_time)
    .bind(start_time)
    .fetch_optional(pool)
    .await?;

    if let Some(ov) = self_cal {
        return Err(ApiError::conflict(
            "MSG-CUS-E01",
            format!(
                "Ngày {} bị trùng khung giờ với lịch đã lưu ({}–{} · {}).",
                dt,
                ov.get::<String, _>("start_time"),
                ov.get::<String, _>("end_time"),
                ov.get::<String, _>("title")
            ),
        ));
    }

    // 2. Self overlap in operational bookings (including Admin/Contract trips where requester_account_id was omitted)
    let owner_meta = crate::db::query(
        "SELECT COALESCE(a.full_name, '') AS full_name,
                COALESCE(a.customer_profile_id, '') AS acc_cprof_id,
                COALESCE(cp.profile_type, '') AS profile_type
         FROM accounts a
         LEFT JOIN customer_profiles cp ON cp.id = a.customer_profile_id
         WHERE a.id = ?
         LIMIT 1",
    )
    .bind(owner_account_id)
    .fetch_optional(pool)
    .await?;

    let owner_name_low = owner_meta
        .as_ref()
        .map(|r| r.get::<String, _>("full_name").trim().to_lowercase())
        .unwrap_or_default();
    let eff_cprof = customer_profile_id
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .or_else(|| {
            owner_meta
                .as_ref()
                .map(|r| r.get::<String, _>("acc_cprof_id"))
                .filter(|s| !s.trim().is_empty())
        })
        .unwrap_or_default();
    let is_ind_owner = owner_meta
        .as_ref()
        .map(|r| r.get::<String, _>("profile_type").eq_ignore_ascii_case("INDIVIDUAL"))
        .unwrap_or(false);

    let self_bks = crate::db::query(
        "SELECT id, booking_no, start_time, end_time, rental_type, is_substitute_bu, vehicle_id, driver_id
         FROM bookings
         WHERE id != ?
           AND status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB', 'DRAFT', 'PENDING_CORP')
           AND ? BETWEEN start_date AND COALESCE(NULLIF(end_date, ''), start_date)
           AND start_time < ?
           AND end_time > ?
           AND (
               requester_account_id = ?
               OR (? != '' AND customer_profile_id = ? AND ? != '' AND LOWER(TRIM(passenger_name)) = ?)
               OR (? = 1 AND ? != '' AND customer_profile_id = ?)
           )",
    )
    .bind(excl_bk)
    .bind(dt)
    .bind(end_time)
    .bind(start_time)
    .bind(owner_account_id)
    .bind(&eff_cprof)
    .bind(&eff_cprof)
    .bind(&owner_name_low)
    .bind(&owner_name_low)
    .bind(if is_ind_owner { 1_i64 } else { 0_i64 })
    .bind(&eff_cprof)
    .bind(&eff_cprof)
    .fetch_all(pool)
    .await?;

    for sb in self_bks {
        let rtype: String = sb.get("rental_type");
        let is_bu: i64 = sb.get("is_substitute_bu");
        let b_vid: Option<String> = sb.get("vehicle_id");
        let b_did: Option<String> = sb.get("driver_id");
        if is_fixed_booking_suspended_on_day(
            pool,
            &rtype,
            is_bu,
            b_vid.as_deref(),
            b_did.as_deref(),
            dt,
        )
        .await?
        {
            continue;
        }
        let bno: String = sb.get("booking_no");
        let bst: String = sb.get("start_time");
        let bet: String = sb.get("end_time");
        return Err(ApiError::conflict(
            "MSG-CUS-E01",
            format!(
                "Ngày {} bị trùng khung giờ với chuyến đi đã xếp #{} ({}–{}).",
                dt, bno, bst, bet
            ),
        ));
    }

    let did = assigned_driver_id.map(str::trim).filter(|s| !s.is_empty());
    let vid = assigned_vehicle_id.map(str::trim).filter(|s| !s.is_empty());

    // 3. Assigned Driver / Vehicle conflict check across bookings, other customers' calendar plans, and FIXED contracts
    if did.is_some() || vid.is_some() {
        let drv_bks = crate::db::query(
            "SELECT id, booking_no, passenger_name, start_time, end_time, rental_type,
                    is_substitute_bu, vehicle_id, driver_id
             FROM bookings
             WHERE id != ?
               AND status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB')
               AND ? BETWEEN start_date AND COALESCE(NULLIF(end_date, ''), start_date)
               AND (
                 (? IS NOT NULL AND driver_id = ?)
                 OR (? IS NOT NULL AND vehicle_id = ?)
               )",
        )
        .bind(excl_bk)
        .bind(dt)
        .bind(did)
        .bind(did)
        .bind(vid)
        .bind(vid)
        .fetch_all(pool)
        .await?;

        for dbk in drv_bks {
            let rtype: String = dbk.get("rental_type");
            let is_bu: i64 = dbk.get("is_substitute_bu");
            let b_vid: Option<String> = dbk.get("vehicle_id");
            let b_did: Option<String> = dbk.get("driver_id");
            if is_fixed_booking_suspended_on_day(
                pool,
                &rtype,
                is_bu,
                b_vid.as_deref(),
                b_did.as_deref(),
                dt,
            )
            .await?
            {
                continue;
            }
            let bst: String = dbk.get("start_time");
            let bet: String = dbk.get("end_time");
            let b_smin = parse_hhmm(&bst).unwrap_or(0);
            let b_emin = parse_hhmm(&bet).unwrap_or(24 * 60);
            if !(req_smin < (b_emin + buffer_min) && (req_emin + buffer_min) > b_smin) {
                continue;
            }
            let bno: String = dbk.get("booking_no");
            return Err(ApiError::conflict(
                "MSG-CUS-E01",
                format!(
                    "Ngày {} tài xế/xe đảm nhận đã kín lịch chuyến #{} ({}–{}). Vui lòng chọn khung giờ khác hoặc liên hệ Điều phối.",
                    dt, bno, bst, bet
                ),
            ));
        }

        let other_cals = crate::db::query(
            "SELECT start_time, end_time
             FROM customer_calendar_schedules
             WHERE id != ?
               AND status != 'CANCELLED'
               AND schedule_date = ?
               AND (
                 (? IS NOT NULL AND assigned_driver_id = ?)
                 OR (? IS NOT NULL AND assigned_vehicle_id = ?)
               )",
        )
        .bind(excl_cal)
        .bind(dt)
        .bind(did)
        .bind(did)
        .bind(vid)
        .bind(vid)
        .fetch_all(pool)
        .await?;

        for oc in other_cals {
            let ost: String = oc.get("start_time");
            let oet: String = oc.get("end_time");
            let o_smin = parse_hhmm(&ost).unwrap_or(0);
            let o_emin = parse_hhmm(&oet).unwrap_or(24 * 60);
            if req_smin < (o_emin + buffer_min) && (req_emin + buffer_min) > o_smin {
                return Err(ApiError::conflict(
                    "MSG-CUS-E01",
                    format!(
                        "Ngày {} tài xế/xe đảm nhận đã có lịch phục vụ trong khung giờ {}–{}.",
                        dt, ost, oet
                    ),
                ));
            }
        }

        if let Ok(day_date) = parse_date(dt) {
            let cprof_clean = customer_profile_id.map(str::trim).filter(|s| !s.is_empty());
            let cid_clean = contract_id.map(str::trim).filter(|s| !s.is_empty());
            let fixed_cts = crate::db::query(
                "SELECT ct.id, ct.customer_profile_id, ct.name, ct.start_date, ct.end_date,
                        ct.operating_weekdays_csv, ct.fixed_start_time, ct.fixed_end_time,
                        ct.paired_driver_id, COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vehicle_id
                 FROM contracts ct
                 LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
                 WHERE ct.rental_model = 'FIXED'
                   AND ? BETWEEN ct.start_date AND ct.end_date
                   AND (
                     (? IS NOT NULL AND ct.paired_driver_id = ?)
                     OR (? IS NOT NULL AND COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) = ?)
                   )",
            )
            .bind(dt)
            .bind(did)
            .bind(did)
            .bind(vid)
            .bind(vid)
            .fetch_all(pool)
            .await?;

            for ct in fixed_cts {
                let ct_id: String = ct.get("id");
                let ct_cp: String = ct.get("customer_profile_id");
                if cid_clean == Some(ct_id.as_str())
                    || (cprof_clean.is_some() && cprof_clean == Some(ct_cp.as_str()))
                {
                    continue;
                }
                let ct_sd: String = ct.get("start_date");
                let ct_ed: String = ct.get("end_date");
                let ct_wdays: String = ct.get("operating_weekdays_csv");
                if validate_within_contract(day_date, &ct_sd, &ct_ed, Some(&ct_wdays)).is_err() {
                    continue;
                }
                let fst: String = ct.get("fixed_start_time");
                let fet: String = ct.get("fixed_end_time");
                let fst_min = parse_hhmm(&fst).unwrap_or(0);
                let fet_min = parse_hhmm(&fet).unwrap_or(24 * 60);
                if !(req_smin < fet_min && req_emin > fst_min) {
                    continue;
                }
                let ct_did: Option<String> = ct.get("paired_driver_id");
                let ct_vid: Option<String> = ct.get("eff_vehicle_id");
                let moff: Option<String> = crate::db::query_scalar(
                    "SELECT id FROM monthly_off_schedules
                     WHERE off_date = ?
                       AND (contract_id = ? OR (? IS NOT NULL AND vehicle_id = ?) OR (? IS NOT NULL AND driver_id = ?))
                     LIMIT 1",
                )
                .bind(dt)
                .bind(&ct_id)
                .bind(ct_vid.as_deref())
                .bind(ct_vid.as_deref())
                .bind(ct_did.as_deref())
                .bind(ct_did.as_deref())
                .fetch_optional(pool)
                .await?;
                if moff.is_some() {
                    continue;
                }
                return Err(ApiError::conflict(
                    "MSG-CUS-E01",
                    format!(
                        "Ngày {} tài xế/xe đang chuyên trách hợp đồng cố định #{} ({}–{}).",
                        dt, ct_id, fst, fet
                    ),
                ));
            }
        }
    }

    Ok(())
}

/// Synchronizes a `customer_calendar_schedules` record into an operational `bookings` trip
/// (plus its 3-party `TRIP_GROUP` chat room when `CONFIRMED`) so Driver App's `Hôm nay` & `Sắp tới`
/// tabs and Web Admin's Dispatch Board immediately reflect the trip in 1:1 lockstep.
#[allow(clippy::too_many_arguments)]
async fn upsert_operational_booking_for_calendar(
    pool: &PgPool,
    cal_id: &str,
    existing_booking_id: Option<&str>,
    owner_account_id: &str,
    customer_profile_id: Option<&str>,
    contract_id: Option<&str>,
    assigned_driver_id: Option<&str>,
    assigned_vehicle_id: Option<&str>,
    passenger_name: &str,
    passenger_phone: &str,
    dt: &str,
    start_time: &str,
    end_time: &str,
    title: &str,
    route_text: &str,
    maps_url: &str,
    note: &str,
) -> Result<String, ApiError> {
    let acc_meta = crate::db::query(
        "SELECT COALESCE(branch_id, 'BR-01') AS branch_id,
                COALESCE(email, '') AS email,
                COALESCE(ui_lang, 'vi') AS ui_lang
         FROM accounts WHERE id = ? LIMIT 1",
    )
    .bind(owner_account_id)
    .fetch_optional(pool)
    .await?;

    let (branch_id, guest_email, guest_lang) = if let Some(ar) = acc_meta {
        let gl = match ar.get::<String, _>("ui_lang").trim().to_lowercase().as_str() {
            "ja" => "ja".to_string(),
            "en" => "en".to_string(),
            _ => "vi".to_string(),
        };
        (
            ar.get::<String, _>("branch_id"),
            ar.get::<String, _>("email"),
            gl,
        )
    } else {
        ("BR-01".to_string(), String::new(), "vi".to_string())
    };

    let cid = contract_id.map(str::trim).filter(|s| !s.is_empty());
    let cprof = customer_profile_id.map(str::trim).filter(|s| !s.is_empty());
    let did = assigned_driver_id.map(str::trim).filter(|s| !s.is_empty());
    let mut vid_owned = assigned_vehicle_id
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    if vid_owned.is_none() {
        if let Some(d) = did {
            vid_owned = crate::db::query_scalar(
                "SELECT COALESCE(today_vehicle_id, default_vehicle_id) FROM driver_profiles WHERE id = ?",
            )
            .bind(d)
            .fetch_optional(pool)
            .await?
            .flatten()
            .filter(|s: &String| !s.trim().is_empty());
        }
    }
    let vid = vid_owned.as_deref();

    let rental_type: String = if let Some(c) = cid {
        crate::db::query_scalar("SELECT rental_model FROM contracts WHERE id = ?")
            .bind(c)
            .fetch_optional(pool)
            .await?
            .map(|m: String| {
                let up = m.trim().to_uppercase();
                if matches!(up.as_str(), "FIXED" | "SHARED" | "SPOT") {
                    up
                } else {
                    "SPOT".to_string()
                }
            })
            .unwrap_or_else(|| "SPOT".to_string())
    } else {
        "SPOT".to_string()
    };

    let requested_seats: i64 = if let Some(v) = vid {
        crate::db::query_scalar("SELECT seats FROM vehicles WHERE id = ?")
            .bind(v)
            .fetch_optional(pool)
            .await?
            .unwrap_or(5)
    } else {
        5
    };

    let req_smin = parse_hhmm(start_time).unwrap_or(0);
    let req_emin = parse_hhmm(end_time).unwrap_or(24 * 60);

    let (status, color_state) = if let (Some(d), Some(v)) = (did, vid) {
        let on_maint: Option<String> = crate::db::query_scalar(
            "SELECT id FROM vehicle_maintenance_periods
             WHERE vehicle_id = ? AND ? BETWEEN from_date AND to_date LIMIT 1",
        )
        .bind(v)
        .bind(dt)
        .fetch_optional(pool)
        .await?;

        let insp_expired: Option<String> = crate::db::query_scalar(
            "SELECT id FROM vehicles
             WHERE id = ? AND COALESCE(inspection_expiry_date, '') != '' AND inspection_expiry_date < ?
             LIMIT 1",
        )
        .bind(v)
        .bind(dt)
        .fetch_optional(pool)
        .await?;

        let leaves = crate::db::query(
            "SELECT session FROM driver_leave_periods
             WHERE driver_id = ? AND ? BETWEEN from_date AND to_date",
        )
        .bind(d)
        .bind(dt)
        .fetch_all(pool)
        .await?;
        let mut on_leave = false;
        for lr in leaves {
            let sess: String = lr.get("session");
            let (ls, le) = match sess.as_str() {
                "AM" => (0, 12 * 60),
                "PM" => (12 * 60, 24 * 60),
                _ => (0, 24 * 60),
            };
            if req_smin < le && req_emin > ls {
                on_leave = true;
                break;
            }
        }

        if on_maint.is_some() || insp_expired.is_some() || on_leave {
            ("NEED_SUB", "YELLOW")
        } else {
            ("CONFIRMED", "GREEN")
        }
    } else {
        ("DRAFT", "YELLOW")
    };

    let (pickup_text, dropoff_text) = split_calendar_route_pickup_dropoff(route_text);
    let dispatch_note = if note.trim().is_empty() {
        title.trim().to_string()
    } else if title.trim().is_empty() || title.trim() == route_text.trim() {
        note.trim().to_string()
    } else {
        format!("{} — {}", title.trim(), note.trim())
    };

    let mut target_bk_id: Option<(String, String)> = None;
    if let Some(ebid) = existing_booking_id.map(str::trim).filter(|s| !s.is_empty()) {
        if let Some(r) = crate::db::query(
            "SELECT id, booking_no FROM bookings WHERE id = ? AND status NOT IN ('CANCELLED', 'REJECTED') LIMIT 1",
        )
        .bind(ebid)
        .fetch_optional(pool)
        .await?
        {
            target_bk_id = Some((r.get("id"), r.get("booking_no")));
        }
    }

    let enc_pax_phone = crate::domain::crypto_vault::encrypt_phone(passenger_phone.trim())?;
    let (bk_id, bk_no) = if let Some((bid, bno)) = target_bk_id {
        crate::db::query(
            "UPDATE bookings
             SET contract_id = ?, customer_profile_id = ?, rental_type = ?,
                 passenger_name = ?, guest_phone = ?, start_date = ?, end_date = ?,
                 start_time = ?, end_time = ?, requested_seats = ?,
                 driver_id = ?, vehicle_id = ?, color_state = ?, status = ?,
                 pickup_text = ?, dropoff_text = ?, route_vi = ?, route_ja = ?, route_en = ?,
                 maps_url = ?, dispatch_note = ?
             WHERE id = ?",
        )
        .bind(cid)
        .bind(cprof)
        .bind(&rental_type)
        .bind(passenger_name.trim())
        .bind(&enc_pax_phone)
        .bind(dt)
        .bind(dt)
        .bind(start_time)
        .bind(end_time)
        .bind(requested_seats)
        .bind(did)
        .bind(vid)
        .bind(color_state)
        .bind(status)
        .bind(&pickup_text)
        .bind(&dropoff_text)
        .bind(route_text.trim())
        .bind(route_text.trim())
        .bind(route_text.trim())
        .bind(maps_url.trim())
        .bind(&dispatch_note)
        .bind(&bid)
        .execute(pool)
        .await?;
        (bid, bno)
    } else {
        let prefix = if rental_type == "FIXED" && cid.is_some() {
            "CT"
        } else {
            "BK"
        };
        let bno = next_booking_no(pool, prefix, dt).await?;
        let bid = format!("BK-{}", Uuid::new_v4());
        crate::db::query(
            "INSERT INTO bookings (
                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                start_date, end_date, start_time, end_time, requested_seats,
                driver_id, vehicle_id, is_substitute_bu, color_state, status, trip_step,
                payment_type, cash_amount_vnd, flight_info,
                pickup_text, dropoff_text, route_vi, route_ja, route_en, maps_url, dispatch_note
             ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, 'WAITING', 'INVOICE', 0, '', ?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(&bid)
        .bind(&bno)
        .bind(&branch_id)
        .bind(cid)
        .bind(cprof)
        .bind(owner_account_id)
        .bind(&rental_type)
        .bind(passenger_name.trim())
        .bind(&enc_pax_phone)
        .bind(&guest_email)
        .bind(&guest_lang)
        .bind(dt)
        .bind(dt)
        .bind(start_time)
        .bind(end_time)
        .bind(requested_seats)
        .bind(did)
        .bind(vid)
        .bind(color_state)
        .bind(status)
        .bind(&pickup_text)
        .bind(&dropoff_text)
        .bind(route_text.trim())
        .bind(route_text.trim())
        .bind(route_text.trim())
        .bind(maps_url.trim())
        .bind(&dispatch_note)
        .execute(pool)
        .await?;

        crate::db::query(
            "UPDATE customer_calendar_schedules SET linked_booking_id = ? WHERE id = ?",
        )
        .bind(&bid)
        .bind(cal_id)
        .execute(pool)
        .await?;

        (bid, bno)
    };

    if status == "CONFIRMED" {
        if let Some(d) = did {
            let _ = &bk_no;
            let _ = crate::routes::chat::upsert_three_party_chat_room(
                pool,
                Some(&bk_id),
                Some(owner_account_id),
                passenger_name.trim(),
                Some(d),
                vid,
                false,
            )
            .await;
        }
    }

    Ok(bk_id)
}

/// Links unlinked calendar items to matching existing bookings and (in live mode) materializes
/// any unlinked user-created calendar schedules (`id NOT LIKE 'CAL-SEED-%'`) from `today_iso` onward
/// into operational `bookings` so Driver App's `Hôm nay` tab never misses customer-created trips.
pub async fn heal_unlinked_calendar_schedules(
    pool: &PgPool,
    today_iso: &str,
    materialize_unlinked_user_schedules: bool,
) -> Result<bool, ApiError> {
    let mut changed = false;

    // 0a. Backfill missing requester_account_id on non-walk-in bookings so customer ownership is always explicit
    let backfilled = crate::db::query(
        "UPDATE bookings b
         SET requester_account_id = sub.acc_id
         FROM (
             SELECT b2.id AS bk_id,
                    (
                        SELECT a.id
                        FROM accounts a
                        JOIN customer_profiles cp ON cp.id = a.customer_profile_id
                        WHERE a.customer_profile_id = b2.customer_profile_id
                          AND a.status = 'ACTIVE'
                          AND (
                              LOWER(TRIM(a.full_name)) = LOWER(TRIM(b2.passenger_name))
                              OR cp.profile_type = 'INDIVIDUAL'
                          )
                        ORDER BY CASE WHEN LOWER(TRIM(a.full_name)) = LOWER(TRIM(b2.passenger_name)) THEN 0 ELSE 1 END ASC,
                                 a.role ASC,
                                 a.id ASC
                        LIMIT 1
                    ) AS acc_id
             FROM bookings b2
             WHERE b2.requester_account_id IS NULL
               AND b2.is_walk_in = 0
               AND b2.customer_profile_id IS NOT NULL
               AND b2.status NOT IN ('CANCELLED', 'REJECTED')
         ) sub
         WHERE b.id = sub.bk_id
           AND sub.acc_id IS NOT NULL",
    )
    .execute(pool)
    .await?;
    if backfilled.rows_affected() > 0 {
        changed = true;
    }

    // 0b. Heal redundant overlapping duplicate bookings on the same date for the same customer account / vehicle
    //     (e.g. live seed BK-LIVE-* colliding with an existing Fixed Contract or Customer Calendar booking)
    if materialize_unlinked_user_schedules {
        // Case 1: If D01's 3-leg demo (`BK-LIVE-<ymd>-D01-T2`) is active on V01 today, cancel any overlapping
        //         single-block morning CT-* booking on V01 (`07:30-11:30` / `07:30-17:30`) so V01's legs & ODO stay strictly 1:1
        let d01_dup_cancelled = crate::db::query(
            "UPDATE bookings b
             SET status = 'CANCELLED'
             WHERE b.vehicle_id = 'V01'
               AND b.start_date = ?
               AND b.id NOT LIKE 'BK-LIVE-%'
               AND b.status NOT IN ('CANCELLED', 'REJECTED')
               AND EXISTS (
                   SELECT 1 FROM bookings lv
                   WHERE lv.vehicle_id = 'V01'
                     AND lv.start_date = b.start_date
                     AND lv.id LIKE 'BK-LIVE-%'
                     AND lv.status NOT IN ('CANCELLED', 'REJECTED')
                     AND lv.start_time < b.end_time
                     AND lv.end_time > b.start_time
               )
               AND EXISTS (
                   SELECT 1 FROM bookings t2
                   WHERE t2.vehicle_id = 'V01'
                     AND t2.start_date = b.start_date
                     AND t2.id LIKE 'BK-LIVE-%-D01-T2'
                     AND t2.status NOT IN ('CANCELLED', 'REJECTED')
               )",
        )
        .bind(today_iso)
        .execute(pool)
        .await?;
        if d01_dup_cancelled.rows_affected() > 0 {
            changed = true;
            let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(
                pool, "V01", today_iso, "D01",
            )
            .await;
            let _ = crate::db::query(
                "UPDATE vehicles
                 SET current_odo_km = COALESCE(
                     (SELECT MAX(odo_end_km) FROM bookings WHERE vehicle_id = 'V01' AND status NOT IN ('CANCELLED', 'REJECTED') AND COALESCE(odo_end_km, 0) > 0),
                     45246
                 )
                 WHERE id = 'V01'",
            )
            .execute(pool)
            .await;
        }

        // Case 2: For any non-V01 passenger/account, if a generic BK-LIVE-* demo row overlaps a real contract/customer booking,
        //         cancel the redundant BK-LIVE-* duplicate
        let live_dup_cancelled = crate::db::query(
            "UPDATE bookings lv
             SET status = 'CANCELLED'
             WHERE lv.id LIKE 'BK-LIVE-%'
               AND COALESCE(lv.vehicle_id, '') != 'V01'
               AND lv.start_date >= ?
               AND lv.status NOT IN ('CANCELLED', 'REJECTED')
               AND EXISTS (
                   SELECT 1 FROM bookings real_b
                   WHERE real_b.id != lv.id
                     AND real_b.id NOT LIKE 'BK-LIVE-%'
                     AND real_b.status NOT IN ('CANCELLED', 'REJECTED')
                     AND lv.start_date BETWEEN real_b.start_date AND COALESCE(NULLIF(real_b.end_date, ''), real_b.start_date)
                     AND lv.start_time < real_b.end_time
                     AND lv.end_time > real_b.start_time
                     AND (
                         (lv.requester_account_id IS NOT NULL AND lv.requester_account_id = real_b.requester_account_id)
                         OR LOWER(TRIM(lv.passenger_name)) = LOWER(TRIM(real_b.passenger_name))
                         OR (lv.driver_id IS NOT NULL AND lv.driver_id = real_b.driver_id)
                         OR (lv.vehicle_id IS NOT NULL AND lv.vehicle_id = real_b.vehicle_id)
                     )
               )",
        )
        .bind(today_iso)
        .execute(pool)
        .await?;
        if live_dup_cancelled.rows_affected() > 0 {
            changed = true;
        }

        // Clear any linked_booking_id pointing to a CANCELLED booking so Step 1 re-links cleanly to the surviving trip
        let _ = crate::db::query(
            "UPDATE customer_calendar_schedules s
             SET linked_booking_id = NULL
             FROM bookings b
             WHERE s.linked_booking_id = b.id
               AND b.status IN ('CANCELLED', 'REJECTED')",
        )
        .execute(pool)
        .await;
    }

    // 0. Clear any mismatched CAL-SEED-* link where passenger_name or assigned_driver_id differed
    let _ = crate::db::query(
        "UPDATE customer_calendar_schedules s
         SET linked_booking_id = NULL
         FROM bookings b
         WHERE s.linked_booking_id = b.id
           AND s.id LIKE 'CAL-SEED-%'
           AND (
               LOWER(b.passenger_name) != LOWER(s.passenger_name)
               OR (s.assigned_driver_id IS NOT NULL AND b.driver_id IS NOT NULL AND b.driver_id != s.assigned_driver_id)
           )",
    )
    .execute(pool)
    .await;

    // 1. Link any unlinked schedule that already matches an active booking of the same passenger & driver
    let linked_res = crate::db::query(
        "UPDATE customer_calendar_schedules s
         SET linked_booking_id = sub.bk_id
         FROM (
             SELECT s2.id AS cal_id,
                    (
                        SELECT b.id
                        FROM bookings b
                        WHERE b.status NOT IN ('CANCELLED', 'REJECTED')
                          AND s2.schedule_date BETWEEN b.start_date AND COALESCE(NULLIF(b.end_date, ''), b.start_date)
                          AND b.start_time < s2.end_time
                          AND b.end_time > s2.start_time
                          AND LOWER(b.passenger_name) = LOWER(s2.passenger_name)
                          AND (
                              s2.assigned_driver_id IS NULL
                              OR b.driver_id IS NULL
                              OR b.driver_id = s2.assigned_driver_id
                          )
                          AND (
                              b.requester_account_id = s2.owner_account_id
                              OR (
                                  s2.customer_profile_id IS NOT NULL
                                  AND b.customer_profile_id = s2.customer_profile_id
                              )
                          )
                        ORDER BY CASE WHEN b.start_time = s2.start_time THEN 0 ELSE 1 END ASC,
                                 CASE WHEN b.requester_account_id = s2.owner_account_id THEN 0 ELSE 1 END ASC,
                                 b.created_at DESC
                        LIMIT 1
                    ) AS bk_id
             FROM customer_calendar_schedules s2
             WHERE s2.linked_booking_id IS NULL
               AND s2.status != 'CANCELLED'
         ) sub
         WHERE s.id = sub.cal_id
           AND sub.bk_id IS NOT NULL",
    )
    .execute(pool)
    .await?;
    if linked_res.rows_affected() > 0 {
        changed = true;
    }

    if !materialize_unlinked_user_schedules {
        return Ok(changed);
    }

    // 2. Materialize any remaining unlinked user-created schedules (from today onward) into operational bookings
    let unlinked_rows = crate::db::query(
        "SELECT id, owner_account_id, customer_profile_id, contract_id, assigned_driver_id, assigned_vehicle_id,
                passenger_name, passenger_phone, schedule_date, start_time, end_time, title, route_text, maps_url, note
         FROM customer_calendar_schedules
         WHERE linked_booking_id IS NULL
           AND status != 'CANCELLED'
           AND id NOT LIKE 'CAL-SEED-%'
           AND schedule_date >= ?
         ORDER BY schedule_date ASC, start_time ASC",
    )
    .bind(today_iso)
    .fetch_all(pool)
    .await?;

    for r in unlinked_rows {
        let cal_id: String = r.get("id");
        let owner_id: String = r.get("owner_account_id");
        let cprof: Option<String> = r.get("customer_profile_id");
        let cid: Option<String> = r.get("contract_id");
        let did: Option<String> = r.get("assigned_driver_id");
        let vid: Option<String> = r.get("assigned_vehicle_id");
        let pax_name: String = r.get("passenger_name");
        let pax_phone: String = r.get("passenger_phone");
        let dt: String = r.get("schedule_date");
        let st: String = r.get("start_time");
        let et: String = r.get("end_time");
        let title: String = r.get("title");
        let route: String = r.get("route_text");
        let maps: String = r.get("maps_url");
        let note: String = r.get("note");

        if validate_calendar_slot_conflicts(
            pool,
            &owner_id,
            cprof.as_deref(),
            cid.as_deref(),
            did.as_deref(),
            vid.as_deref(),
            &dt,
            &st,
            &et,
            Some(&cal_id),
            None,
        )
        .await
        .is_ok()
        {
            if upsert_operational_booking_for_calendar(
                pool,
                &cal_id,
                None,
                &owner_id,
                cprof.as_deref(),
                cid.as_deref(),
                did.as_deref(),
                vid.as_deref(),
                &pax_name,
                &pax_phone,
                &dt,
                &st,
                &et,
                &title,
                &route,
                &maps,
                &note,
            )
            .await
            .is_ok()
            {
                changed = true;
            }
        }
    }

    Ok(changed)
}

async fn query_driver_busy_slots_for_customer(
    pool: &PgPool,
    owner_account_id: &str,
    assigned: &AssignedDriverInfoDto,
    today_iso: &str,
    from_opt: Option<&str>,
    to_opt: Option<&str>,
) -> Result<Vec<DriverBusySlotDto>, ApiError> {
    let did = assigned.driver_id.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let vid = assigned.vehicle_id.as_deref().map(str::trim).filter(|s| !s.is_empty());
    if did.is_none() && vid.is_none() {
        return Ok(Vec::new());
    }

    let base_d = parse_date(today_iso).unwrap_or_else(|_| NaiveDate::from_ymd_opt(2026, 12, 7).unwrap());
    let default_from = (base_d - Duration::days(7)).format("%Y-%m-%d").to_string();
    let default_to = (base_d + Duration::days(35)).format("%Y-%m-%d").to_string();
    let win_from = from_opt.filter(|s| !s.trim().is_empty()).unwrap_or(&default_from);
    let win_to = to_opt.filter(|s| !s.trim().is_empty()).unwrap_or(&default_to);

    let Ok(sd) = parse_date(win_from) else {
        return Ok(Vec::new());
    };
    let Ok(ed) = parse_date(win_to) else {
        return Ok(Vec::new());
    };

    let mut slots = Vec::new();

    // Batch-load bookings, other unlinked calendars, driver leaves, vehicle maints, and monthly-offs in 1 parallel wave!
    let (bk_rows, other_cals, leaves, maints, moff_rows) = tokio::try_join!(
        crate::db::query(
            "SELECT id, booking_no, requester_account_id, rental_type, is_substitute_bu,
                    vehicle_id, driver_id, start_date, end_date, start_time, end_time
             FROM bookings
             WHERE status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB')
               AND NOT (COALESCE(NULLIF(end_date, ''), start_date) < ? OR start_date > ?)
               AND (
                 (? IS NOT NULL AND driver_id = ?)
                 OR (? IS NOT NULL AND vehicle_id = ?)
               )
             ORDER BY start_date ASC, start_time ASC",
        )
        .bind(win_from)
        .bind(win_to)
        .bind(did)
        .bind(did)
        .bind(vid)
        .bind(vid)
        .fetch_all(pool),
        crate::db::query(
            "SELECT schedule_date, start_time, end_time
             FROM customer_calendar_schedules
             WHERE status != 'CANCELLED'
               AND owner_account_id != ?
               AND linked_booking_id IS NULL
               AND schedule_date >= ?
               AND schedule_date <= ?
               AND (
                 (? IS NOT NULL AND assigned_driver_id = ?)
                 OR (? IS NOT NULL AND assigned_vehicle_id = ?)
               )",
        )
        .bind(owner_account_id)
        .bind(win_from)
        .bind(win_to)
        .bind(did)
        .bind(did)
        .bind(vid)
        .bind(vid)
        .fetch_all(pool),
        async {
            if let Some(d) = did {
                crate::db::query(
                    "SELECT session, from_date, to_date
                     FROM driver_leave_periods
                     WHERE driver_id = ? AND NOT (to_date < ? OR from_date > ?)",
                )
                .bind(d)
                .bind(win_from)
                .bind(win_to)
                .fetch_all(pool)
                .await
            } else {
                Ok(Vec::new())
            }
        },
        async {
            if let Some(v) = vid {
                crate::db::query(
                    "SELECT maint_type, from_date, to_date
                     FROM vehicle_maintenance_periods
                     WHERE vehicle_id = ? AND NOT (to_date < ? OR from_date > ?)",
                )
                .bind(v)
                .bind(win_from)
                .bind(win_to)
                .fetch_all(pool)
                .await
            } else {
                Ok(Vec::new())
            }
        },
        crate::db::query(
            "SELECT vehicle_id, driver_id, off_date
             FROM monthly_off_schedules
             WHERE off_date >= ? AND off_date <= ?",
        )
        .bind(win_from)
        .bind(win_to)
        .fetch_all(pool),
    )?;

    let mut moff_veh_dates: HashSet<(String, String)> = HashSet::new();
    let mut moff_drv_dates: HashSet<(String, String)> = HashSet::new();
    for mo in moff_rows {
        let od: String = mo.get("off_date");
        if let Some(mv) = mo.get::<Option<String>, _>("vehicle_id") {
            if !mv.is_empty() {
                moff_veh_dates.insert((mv, od.clone()));
            }
        }
        if let Some(md) = mo.get::<Option<String>, _>("driver_id") {
            if !md.is_empty() {
                moff_drv_dates.insert((md, od));
            }
        }
    }

    for r in bk_rows {
        let bid: String = r.get("id");
        let bno: String = r.get("booking_no");
        let req_acc: Option<String> = r.get("requester_account_id");
        let rtype: String = r.get("rental_type");
        let is_bu: i64 = r.get("is_substitute_bu");
        let b_vid: Option<String> = r.get("vehicle_id");
        let b_did: Option<String> = r.get("driver_id");
        let b_sd_str: String = r.get("start_date");
        let b_ed_raw: String = r.get("end_date");
        let b_ed_str = if b_ed_raw.trim().is_empty() {
            b_sd_str.as_str()
        } else {
            b_ed_raw.as_str()
        };
        let Ok(b_sd) = parse_date(&b_sd_str) else { continue };
        let Ok(b_ed) = parse_date(b_ed_str) else { continue };
        let st: String = r.get("start_time");
        let et: String = r.get("end_time");
        let is_own = req_acc.as_deref() == Some(owner_account_id);

        let mut cur = b_sd.max(sd);
        let lim = b_ed.min(ed);
        while cur <= lim {
            let d_iso = cur.format("%Y-%m-%d").to_string();
            let suspended = rtype.eq_ignore_ascii_case("FIXED")
                && is_bu == 0
                && (b_vid
                    .as_ref()
                    .is_some_and(|v| moff_veh_dates.contains(&(v.clone(), d_iso.clone())))
                    || b_did
                        .as_ref()
                        .is_some_and(|d| moff_drv_dates.contains(&(d.clone(), d_iso.clone()))));
            if !suspended {
                slots.push(DriverBusySlotDto {
                    date: d_iso,
                    start_time: st.clone(),
                    end_time: et.clone(),
                    slot_kind: if is_own { "OWN_TRIP" } else { "OTHER_TRIP" }.to_string(),
                    booking_id: Some(bid.clone()),
                    booking_no: bno.clone(),
                });
            }
            let Some(nx) = cur.succ_opt() else { break };
            cur = nx;
        }
    }

    for oc in other_cals {
        slots.push(DriverBusySlotDto {
            date: oc.get("schedule_date"),
            start_time: oc.get("start_time"),
            end_time: oc.get("end_time"),
            slot_kind: "OTHER_TRIP".to_string(),
            booking_id: None,
            booking_no: String::new(),
        });
    }

    for lv in leaves {
        let sess: String = lv.get("session");
        let (st, et) = match sess.as_str() {
            "AM" => ("00:00", "12:00"),
            "PM" => ("12:00", "23:59"),
            _ => ("00:00", "23:59"),
        };
        let Ok(lsd) = parse_date(&lv.get::<String, _>("from_date")) else { continue };
        let Ok(led) = parse_date(&lv.get::<String, _>("to_date")) else { continue };
        let mut cur = lsd.max(sd);
        let lim = led.min(ed);
        while cur <= lim {
            slots.push(DriverBusySlotDto {
                date: cur.format("%Y-%m-%d").to_string(),
                start_time: st.to_string(),
                end_time: et.to_string(),
                slot_kind: "DRIVER_LEAVE".to_string(),
                booking_id: None,
                booking_no: sess.clone(),
            });
            let Some(nx) = cur.succ_opt() else { break };
            cur = nx;
        }
    }

    for mt in maints {
        let mtype: String = mt.get("maint_type");
        let Ok(msd) = parse_date(&mt.get::<String, _>("from_date")) else { continue };
        let Ok(med) = parse_date(&mt.get::<String, _>("to_date")) else { continue };
        let mut cur = msd.max(sd);
        let lim = med.min(ed);
        while cur <= lim {
            slots.push(DriverBusySlotDto {
                date: cur.format("%Y-%m-%d").to_string(),
                start_time: "00:00".to_string(),
                end_time: "23:59".to_string(),
                slot_kind: "VEHICLE_MAINT".to_string(),
                booking_id: None,
                booking_no: mtype.clone(),
            });
            let Some(nx) = cur.succ_opt() else { break };
            cur = nx;
        }
    }

    Ok(slots)
}

async fn list_calendar_schedules(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<CalendarQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let today_iso = state.active_today_iso().await;
    ensure_initial_weekly_calendar_seed(&state.db, &today_iso, !state.is_test_schema).await?;
    let should_heal = state.is_test_schema
        || LAST_CALENDAR_READ_HEAL_AT
            .lock()
            .ok()
            .map(|mut guard| {
                let expired = guard
                    .map(|t| t.elapsed() >= StdDuration::from_secs(90))
                    .unwrap_or(true);
                if expired {
                    *guard = Some(Instant::now());
                }
                expired
            })
            .unwrap_or(false);
    if should_heal {
        let _ = heal_unlinked_calendar_schedules(&state.db, &today_iso, !state.is_test_schema).await?;
    }

    let eff_from = q.from.as_deref().or(q.from_date.as_deref());
    let eff_to = q.to.as_deref().or(q.to_date.as_deref());
    if let Some(f) = eff_from {
        let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(
            &state,
            f,
            eff_to.unwrap_or(f),
        )
        .await;
    }

    let items = query_schedules_for_claims(
        &state.db,
        &auth.0,
        eff_from,
        eff_to,
        q.driver_id.as_deref(),
        q.q.as_deref(),
    )
    .await?;

    let (assigned_driver, driver_busy_slots) = if matches!(auth.0.role.as_str(), "R03" | "R04" | "R05") {
        let drv = resolve_assigned_driver_for_account(
            &state.db,
            &auth.0.sub,
            auth.0.customer_profile_id.as_deref(),
        )
        .await?;
        let busy = query_driver_busy_slots_for_customer(
            &state.db,
            &auth.0.sub,
            &drv,
            &today_iso,
            eff_from,
            eff_to,
        )
        .await?;
        (Some(drv), busy)
    } else {
        (None, Vec::new())
    };

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": items.len(),
        "assigned_driver": assigned_driver,
        "driver_busy_slots": driver_busy_slots,
    })))
}

#[derive(Deserialize)]
pub struct CreateCalendarScheduleReq {
    pub schedule_date: Option<String>,
    pub dates: Option<Vec<String>>,
    pub start_time: String,
    pub end_time: String,
    pub title: Option<String>,
    pub route_text: String,
    pub maps_url: Option<String>,
    pub note: Option<String>,
    pub color_tag: Option<String>,
}

async fn create_calendar_schedules(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<CreateCalendarScheduleReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if auth.0.role == "R02" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }

    let start_time = parse_valid_hhmm(&req.start_time)?;
    let end_time = parse_valid_hhmm(&req.end_time)?;
    if start_time >= end_time {
        return Err(ApiError::bad_request("MSG-WEB-E05"));
    }

    let route_clean = req.route_text.trim();
    if route_clean.len() < 2 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Vui lòng nhập địa điểm / lộ trình đi lại.",
        ));
    }

    let mut target_dates: Vec<String> = Vec::new();
    if let Some(ref list) = req.dates {
        for raw_d in list {
            let d = parse_valid_iso_date(raw_d)?;
            let iso = d.format("%Y-%m-%d").to_string();
            if !target_dates.contains(&iso) {
                target_dates.push(iso);
            }
        }
    }
    if target_dates.is_empty() {
        if let Some(ref single) = req.schedule_date {
            let d = parse_valid_iso_date(single)?;
            target_dates.push(d.format("%Y-%m-%d").to_string());
        }
    }
    target_dates.sort();

    if target_dates.is_empty() || target_dates.len() > 31 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Vui lòng chọn từ 1 đến 31 ngày cần lên lịch.",
        ));
    }

    // Serialize schedule & booking mutations atomically so double-submit or concurrent clients can never create overlapping rows
    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    let acc_row = crate::db::query(
        "SELECT full_name, phone, dept_vi, customer_profile_id FROM accounts WHERE id = ? LIMIT 1",
    )
    .bind(&auth.0.sub)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

    let pax_name: String = acc_row.get("full_name");
    let pax_phone = crate::domain::crypto_vault::encrypt_phone(&acc_row.get::<String, _>("phone"))?;
    let dept_name: String = acc_row.get("dept_vi");
    let cprof: Option<String> = acc_row.get("customer_profile_id");

    let assigned =
        resolve_assigned_driver_for_account(&state.db, &auth.0.sub, cprof.as_deref()).await?;

    let today_iso = state.active_today_iso().await;
    let _ = heal_unlinked_calendar_schedules(&state.db, &today_iso, false).await;

    // Strict multi-layer conflict validation across customer, assigned driver/vehicle, and dedicated FIXED contracts
    for dt in &target_dates {
        validate_calendar_slot_conflicts(
            &state.db,
            &auth.0.sub,
            cprof.as_deref(),
            assigned.contract_id.as_deref(),
            assigned.driver_id.as_deref(),
            assigned.vehicle_id.as_deref(),
            dt,
            &start_time,
            &end_time,
            None,
            None,
        )
        .await?;
    }

    let title_clean = req
        .title
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .unwrap_or_else(|| {
            route_clean
                .chars()
                .take(60)
                .collect::<String>()
        });

    let maps_url = req
        .maps_url
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .unwrap_or_else(|| build_auto_maps_url(route_clean));

    let note_clean = req.note.as_deref().map(str::trim).unwrap_or("");
    let color_tag = normalize_color_tag(req.color_tag.as_deref());
    let repeat_group_id = if target_dates.len() > 1 {
        format!("GRP-{}", Uuid::new_v4())
    } else {
        String::new()
    };

    let mut created_ids = Vec::with_capacity(target_dates.len());
    for dt in &target_dates {
        let cal_id = format!("CAL-{}", Uuid::new_v4());
        crate::db::query(
            "INSERT INTO customer_calendar_schedules (
                id, owner_account_id, customer_profile_id, contract_id, assigned_driver_id, assigned_vehicle_id,
                passenger_name, passenger_phone, dept_name, schedule_date, start_time, end_time,
                title, route_text, maps_url, note, color_tag, repeat_group_id, status
             )
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PLANNED')",
        )
        .bind(&cal_id)
        .bind(&auth.0.sub)
        .bind(&cprof)
        .bind(&assigned.contract_id)
        .bind(&assigned.driver_id)
        .bind(&assigned.vehicle_id)
        .bind(&pax_name)
        .bind(&pax_phone)
        .bind(&dept_name)
        .bind(dt)
        .bind(&start_time)
        .bind(&end_time)
        .bind(&title_clean)
        .bind(route_clean)
        .bind(&maps_url)
        .bind(note_clean)
        .bind(color_tag)
        .bind(&repeat_group_id)
        .execute(&state.db)
        .await?;

        let bk_id = upsert_operational_booking_for_calendar(
            &state.db,
            &cal_id,
            None,
            &auth.0.sub,
            cprof.as_deref(),
            assigned.contract_id.as_deref(),
            assigned.driver_id.as_deref(),
            assigned.vehicle_id.as_deref(),
            &pax_name,
            &pax_phone,
            dt,
            &start_time,
            &end_time,
            &title_clean,
            route_clean,
            &maps_url,
            note_clean,
        )
        .await?;
        let _ = bk_id;
        created_ids.push(cal_id);
    }

    if let Some(ref did) = assigned.driver_id {
        let date_summary = if target_dates.len() == 1 {
            target_dates[0].clone()
        } else {
            format!(
                "{} → {} ({} ngày)",
                target_dates.first().cloned().unwrap_or_default(),
                target_dates.last().cloned().unwrap_or_default(),
                target_dates.len()
            )
        };
        crate::routes::notifications::push_app_notification(
            &state,
            crate::routes::notifications::NewAppNotifParams {
                custom_id: None,
                target_role: "DRIVER",
                target_account_id: None,
                target_customer_profile_id: None,
                target_driver_id: Some(did),
                notif_kind: "ASSIGNED",
                severity: "INFO",
                booking_id: None,
                booking_no: "",
                title_vi: format!("📅 Khách {} vừa lên lịch đi mới", pax_name),
                title_ja: format!("📅 {}様が新しい移動予定を登録しました", pax_name),
                title_en: format!("📅 {} saved a new trip schedule", pax_name),
                body_vi: format!(
                    "{} · {}–{} · {} ({})",
                    date_summary, start_time, end_time, title_clean, route_clean
                ),
                body_ja: format!(
                    "{} · {}–{} · {} ({})",
                    date_summary, start_time, end_time, title_clean, route_clean
                ),
                body_en: format!(
                    "{} · {}–{} · {} ({})",
                    date_summary, start_time, end_time, title_clean, route_clean
                ),
            },
        )
        .await;
    }

    // Notify Web Admin / Operators (R01) immediately via web_notifications + realtime WebSocket toast
    if auth.0.role != "R01" {
        let first_date = target_dates.first().cloned().unwrap_or_default();
        let date_summary = if target_dates.len() == 1 {
            first_date.clone()
        } else {
            format!(
                "{} → {} ({} ngày)",
                first_date,
                target_dates.last().cloned().unwrap_or_default(),
                target_dates.len()
            )
        };
        let has_drv = assigned.driver_id.is_some();
        let title_vi = if has_drv {
            format!("📅 Khách {} vừa lên lịch đi mới ({})", pax_name, date_summary)
        } else {
            format!("⏳ Khách {} lên lịch mới chờ xếp xe ({})", pax_name, date_summary)
        };
        let title_ja = if has_drv {
            format!("📅 {}様が移動予定を登録しました（{}）", pax_name, date_summary)
        } else {
            format!("⏳ {}様が新規予定を登録・配車待ち（{}）", pax_name, date_summary)
        };
        let title_en = if has_drv {
            format!("📅 {} added a new trip schedule ({})", pax_name, date_summary)
        } else {
            format!("⏳ {} added a schedule awaiting dispatch ({})", pax_name, date_summary)
        };
        let drv_note_vi = if has_drv {
            format!("Đã đồng bộ TX {}", assigned.driver_name)
        } else {
            "Chưa có TX cố định — bấm để tạo lệnh điều phối".to_string()
        };
        let drv_note_ja = if has_drv {
            format!("担当運転手 {} へ連携済", assigned.driver_name)
        } else {
            "担当未定 — 配車登録を行ってください".to_string()
        };
        let drv_note_en = if has_drv {
            format!("Synced to driver {}", assigned.driver_name)
        } else {
            "Unassigned — click to convert to dispatch".to_string()
        };
        let desc_vi = format!("{}–{} · {} ({})", start_time, end_time, route_clean, drv_note_vi);
        let desc_ja = format!("{}–{} · {} ({})", start_time, end_time, route_clean, drv_note_ja);
        let desc_en = format!("{}–{} · {} ({})", start_time, end_time, route_clean, drv_note_en);
        let target_route = format!("/dispatch?view=cus_calendar&date={}", first_date);
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let ref_key = ntf_id.clone();

        let _ = crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'CUSTOMER_CALENDAR', ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(&title_ja)
        .bind(&title_en)
        .bind(&desc_vi)
        .bind(&desc_ja)
        .bind(&desc_en)
        .bind(&target_route)
        .bind(&ref_key)
        .execute(&state.db)
        .await;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "CUSTOMER_CALENDAR".to_string(),
            title_vi,
        });
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "created_ids": created_ids,
            "created_count": created_ids.len(),
            "dates": target_dates,
            "assigned_driver_id": assigned.driver_id,
            "assigned_driver_name": assigned.driver_name,
        }),
    ))
}

#[derive(Deserialize)]
pub struct UpdateCalendarScheduleReq {
    pub schedule_date: String,
    pub start_time: String,
    pub end_time: String,
    pub title: Option<String>,
    pub route_text: String,
    pub maps_url: Option<String>,
    pub note: Option<String>,
    pub color_tag: Option<String>,
    pub assigned_driver_id: Option<String>,
    pub assigned_vehicle_id: Option<String>,
}

async fn update_calendar_schedule(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpdateCalendarScheduleReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let existing = crate::db::query(
        "SELECT owner_account_id, customer_profile_id, contract_id, assigned_driver_id, assigned_vehicle_id,
                linked_booking_id, passenger_name, passenger_phone
         FROM customer_calendar_schedules WHERE id = ? AND status != 'CANCELLED' LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Schedule item not found"))?;

    let owner_id: String = existing.get("owner_account_id");
    if auth.0.role != "R01" && owner_id != auth.0.sub {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }

    let dt = parse_valid_iso_date(&req.schedule_date)?
        .format("%Y-%m-%d")
        .to_string();
    let start_time = parse_valid_hhmm(&req.start_time)?;
    let end_time = parse_valid_hhmm(&req.end_time)?;
    if start_time >= end_time {
        return Err(ApiError::bad_request("MSG-WEB-E05"));
    }

    let route_clean = req.route_text.trim();
    if route_clean.len() < 2 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    let existing_linked_bk: Option<String> = existing.get("linked_booking_id");
    if let Some(ref lbid) = existing_linked_bk {
        if let Some(b_step) = crate::db::query_scalar::<_, String>(
            "SELECT trip_step FROM bookings WHERE id = ? AND status NOT IN ('CANCELLED', 'REJECTED') LIMIT 1",
        )
        .bind(lbid)
        .fetch_optional(&state.db)
        .await?
        {
            if matches!(b_step.trim().to_uppercase().as_str(), "ONBOARD" | "DONE")
                && auth.0.role != "R01"
            {
                return Err(ApiError::conflict(
                    "MSG-CUS-E01",
                    "Chuyến đi đang thực hiện hoặc đã hoàn thành nên không thể chỉnh sửa giờ.",
                ));
            }
        }
    }

    let next_drv = if auth.0.role == "R01" && req.assigned_driver_id.is_some() {
        req.assigned_driver_id
    } else {
        existing.get("assigned_driver_id")
    };
    let next_veh = if auth.0.role == "R01" && req.assigned_vehicle_id.is_some() {
        req.assigned_vehicle_id
    } else {
        existing.get("assigned_vehicle_id")
    };

    let cprof: Option<String> = existing.get("customer_profile_id");
    let cid: Option<String> = existing.get("contract_id");

    validate_calendar_slot_conflicts(
        &state.db,
        &owner_id,
        cprof.as_deref(),
        cid.as_deref(),
        next_drv.as_deref(),
        next_veh.as_deref(),
        &dt,
        &start_time,
        &end_time,
        Some(&id),
        existing_linked_bk.as_deref(),
    )
    .await?;

    let title_clean = req
        .title
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .unwrap_or_else(|| route_clean.chars().take(60).collect());
    let maps_url = req
        .maps_url
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(|s| s.to_string())
        .unwrap_or_else(|| build_auto_maps_url(route_clean));
    let note_clean = req.note.as_deref().map(str::trim).unwrap_or("");
    let color_tag = normalize_color_tag(req.color_tag.as_deref());

    let pax_name: String = existing.get("passenger_name");
    let pax_phone: String = existing.get("passenger_phone");

    crate::db::query(
        "UPDATE customer_calendar_schedules
         SET schedule_date = ?, start_time = ?, end_time = ?, title = ?, route_text = ?,
             maps_url = ?, note = ?, color_tag = ?, assigned_driver_id = ?, assigned_vehicle_id = ?,
             updated_at = TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US')
         WHERE id = ?",
    )
    .bind(&dt)
    .bind(&start_time)
    .bind(&end_time)
    .bind(&title_clean)
    .bind(route_clean)
    .bind(&maps_url)
    .bind(note_clean)
    .bind(color_tag)
    .bind(&next_drv)
    .bind(&next_veh)
    .bind(&id)
    .execute(&state.db)
    .await?;

    let _ = upsert_operational_booking_for_calendar(
        &state.db,
        &id,
        existing_linked_bk.as_deref(),
        &owner_id,
        cprof.as_deref(),
        cid.as_deref(),
        next_drv.as_deref(),
        next_veh.as_deref(),
        &pax_name,
        &pax_phone,
        &dt,
        &start_time,
        &end_time,
        &title_clean,
        route_clean,
        &maps_url,
        note_clean,
    )
    .await?;

    if auth.0.role != "R01" {
        if let Some(ref did) = next_drv {
            if !did.trim().is_empty() {
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(did),
                        notif_kind: "TRIP_UPDATED",
                        severity: "INFO",
                        booking_id: None,
                        booking_no: "",
                        title_vi: format!("✏️ Khách {} vừa cập nhật lịch đi", pax_name),
                        title_ja: format!("✏️ {}様が移動予定を更新しました", pax_name),
                        title_en: format!("✏️ {} updated a trip schedule", pax_name),
                        body_vi: format!("{} · {}–{} · {} ({})", dt, start_time, end_time, title_clean, route_clean),
                        body_ja: format!("{} · {}–{} · {} ({})", dt, start_time, end_time, title_clean, route_clean),
                        body_en: format!("{} · {}–{} · {} ({})", dt, start_time, end_time, title_clean, route_clean),
                    },
                )
                .await;
            }
        }

        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!("✏️ Khách {} cập nhật lịch đi ({})", pax_name, dt);
        let desc = format!("{}–{} · {} ({})", start_time, end_time, title_clean, route_clean);
        let target_route = format!("/dispatch?view=cus_calendar&date={}", dt);
        let _ = crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'CUSTOMER_CALENDAR', ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("✏️ {}様が移動予定を更新（{}）", pax_name, dt))
        .bind(format!("✏️ {} updated trip schedule ({})", pax_name, dt))
        .bind(&desc)
        .bind(&desc)
        .bind(&desc)
        .bind(&target_route)
        .bind(&ntf_id)
        .execute(&state.db)
        .await;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "CUSTOMER_CALENDAR".to_string(),
            title_vi,
        });
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

#[derive(Deserialize, Default)]
pub struct DeleteCalendarQuery {
    pub scope: Option<String>, // "single" (default) | "series"
}

async fn delete_calendar_schedule(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Query(q): Query<DeleteCalendarQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let existing = crate::db::query(
        "SELECT owner_account_id, COALESCE(repeat_group_id, '') AS repeat_group_id,
                passenger_name, assigned_driver_id, schedule_date, start_time, end_time, title
         FROM customer_calendar_schedules WHERE id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Schedule item not found"))?;

    let owner_id: String = existing.get("owner_account_id");
    let repeat_group_id: String = existing.get("repeat_group_id");
    let pax_name: String = existing.get("passenger_name");
    let assigned_drv: Option<String> = existing.get("assigned_driver_id");
    let sdate: String = existing.get("schedule_date");
    let stime: String = existing.get("start_time");
    let etime: String = existing.get("end_time");
    let stitle: String = existing.get("title");
    if auth.0.role != "R01" && owner_id != auth.0.sub {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }

    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    let delete_series = q
        .scope
        .as_deref()
        .map(|s| s.trim().eq_ignore_ascii_case("series"))
        .unwrap_or(false)
        && !repeat_group_id.trim().is_empty();

    let linked_bk_ids: Vec<String> = if delete_series {
        crate::db::query_scalar(
            "SELECT linked_booking_id FROM customer_calendar_schedules
             WHERE owner_account_id = ? AND repeat_group_id = ? AND linked_booking_id IS NOT NULL",
        )
        .bind(&owner_id)
        .bind(&repeat_group_id)
        .fetch_all(&state.db)
        .await?
    } else {
        crate::db::query_scalar(
            "SELECT linked_booking_id FROM customer_calendar_schedules
             WHERE id = ? AND linked_booking_id IS NOT NULL",
        )
        .bind(&id)
        .fetch_all(&state.db)
        .await?
    };

    for lbid in &linked_bk_ids {
        if let Some(step) = crate::db::query_scalar::<_, String>(
            "SELECT trip_step FROM bookings WHERE id = ? AND status NOT IN ('CANCELLED', 'REJECTED') LIMIT 1",
        )
        .bind(lbid)
        .fetch_optional(&state.db)
        .await?
        {
            if matches!(step.trim().to_uppercase().as_str(), "ONBOARD" | "DONE")
                && auth.0.role != "R01"
            {
                return Err(ApiError::conflict(
                    "MSG-CUS-E01",
                    "Chuyến đi đang thực hiện hoặc đã hoàn thành nên không thể hủy.",
                ));
            }
        }
    }

    let res = if delete_series {
        crate::db::query(
            "DELETE FROM customer_calendar_schedules WHERE owner_account_id = ? AND repeat_group_id = ?",
        )
        .bind(&owner_id)
        .bind(&repeat_group_id)
        .execute(&state.db)
        .await?
    } else {
        crate::db::query("DELETE FROM customer_calendar_schedules WHERE id = ?")
            .bind(&id)
            .execute(&state.db)
            .await?
    };

    for lbid in &linked_bk_ids {
        // Cancel unstarted/picking operational bookings created for this calendar item
        // (preserve static demo seed IDs BK-101..BK-105 and BK-LIVE-*)
        if !lbid.starts_with("BK-LIVE-")
            && !matches!(
                lbid.as_str(),
                "BK-101" | "BK-102" | "BK-103" | "BK-104" | "BK-105"
            )
        {
            let _ = crate::db::query(
                "UPDATE bookings SET status = 'CANCELLED'
                 WHERE id = ? AND trip_step NOT IN ('ONBOARD', 'DONE')",
            )
            .bind(lbid)
            .execute(&state.db)
            .await;
        }
    }

    if auth.0.role != "R01" && res.rows_affected() > 0 {
        if let Some(ref did) = assigned_drv {
            if !did.trim().is_empty() {
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(did),
                        notif_kind: "TRIP_CANCELLED",
                        severity: "WARNING",
                        booking_id: None,
                        booking_no: "",
                        title_vi: format!("🗑️ Khách {} đã hủy lịch đi ({})", pax_name, sdate),
                        title_ja: format!("🗑️ {}様が移動予定をキャンセル（{}）", pax_name, sdate),
                        title_en: format!("🗑️ {} cancelled trip schedule ({})", pax_name, sdate),
                        body_vi: format!("{}–{} · {}", stime, etime, stitle),
                        body_ja: format!("{}–{} · {}", stime, etime, stitle),
                        body_en: format!("{}–{} · {}", stime, etime, stitle),
                    },
                )
                .await;
            }
        }
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!("🗑️ Khách {} đã hủy lịch đi ({})", pax_name, sdate);
        let desc = format!("{}–{} · {}", stime, etime, stitle);
        let target_route = format!("/dispatch?view=cus_calendar&date={}", sdate);
        let _ = crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'CUSTOMER_CALENDAR', ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("🗑️ {}様が移動予定を削除（{}）", pax_name, sdate))
        .bind(format!("🗑️ {} deleted trip schedule ({})", pax_name, sdate))
        .bind(&desc)
        .bind(&desc)
        .bind(&desc)
        .bind(&target_route)
        .bind(&ntf_id)
        .execute(&state.db)
        .await;
        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "CUSTOMER_CALENDAR".to_string(),
            title_vi,
        });
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "deleted": id,
            "scope": if delete_series { "series" } else { "single" },
            "deleted_count": res.rows_affected(),
        }),
    ))
}

#[derive(Deserialize)]
pub struct CopyWeekReq {
    pub source_week_start: String, // YYYY-MM-DD (Monday of source week)
    pub target_week_start: String, // YYYY-MM-DD (Monday of target week)
}

async fn copy_week_schedules(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<CopyWeekReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if auth.0.role == "R02" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    let src_start = parse_valid_iso_date(&req.source_week_start)?;
    let tgt_start = parse_valid_iso_date(&req.target_week_start)?;
    let src_end = src_start + Duration::days(6);

    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    let src_rows = crate::db::query(
        "SELECT * FROM customer_calendar_schedules
         WHERE owner_account_id = ?
           AND status != 'CANCELLED'
           AND schedule_date >= ?
           AND schedule_date <= ?
         ORDER BY schedule_date ASC, start_time ASC",
    )
    .bind(&auth.0.sub)
    .bind(src_start.format("%Y-%m-%d").to_string())
    .bind(src_end.format("%Y-%m-%d").to_string())
    .fetch_all(&state.db)
    .await?;

    let mut copied = 0usize;
    let grp_id = format!("GRP-{}", Uuid::new_v4());
    for r in src_rows {
        let sdate_str: String = r.get("schedule_date");
        let Ok(sd) = NaiveDate::parse_from_str(&sdate_str, "%Y-%m-%d") else {
            continue;
        };
        let day_offset = (sd - src_start).num_days();
        let new_date = (tgt_start + Duration::days(day_offset))
            .format("%Y-%m-%d")
            .to_string();
        let st: String = r.get("start_time");
        let et: String = r.get("end_time");

        let cprof_r: Option<String> = r.get("customer_profile_id");
        let cid_r: Option<String> = r.get("contract_id");
        let did_r: Option<String> = r.get("assigned_driver_id");
        let vid_r: Option<String> = r.get("assigned_vehicle_id");
        let pax_name_r: String = r.get("passenger_name");
        let pax_phone_r: String = r.get("passenger_phone");
        let dept_r: String = r.get("dept_name");
        let title_r: String = r.get("title");
        let route_r: String = r.get("route_text");
        let maps_r: String = r.get("maps_url");
        let note_r: String = r.get("note");
        let color_r: String = r.get("color_tag");

        if validate_calendar_slot_conflicts(
            &state.db,
            &auth.0.sub,
            cprof_r.as_deref(),
            cid_r.as_deref(),
            did_r.as_deref(),
            vid_r.as_deref(),
            &new_date,
            &st,
            &et,
            None,
            None,
        )
        .await
        .is_err()
        {
            continue;
        }

        let new_id = format!("CAL-{}", Uuid::new_v4());
        crate::db::query(
            "INSERT INTO customer_calendar_schedules (
                id, owner_account_id, customer_profile_id, contract_id, assigned_driver_id, assigned_vehicle_id,
                passenger_name, passenger_phone, dept_name, schedule_date, start_time, end_time,
                title, route_text, maps_url, note, color_tag, repeat_group_id, status
             )
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PLANNED')",
        )
        .bind(&new_id)
        .bind(&auth.0.sub)
        .bind(&cprof_r)
        .bind(&cid_r)
        .bind(&did_r)
        .bind(&vid_r)
        .bind(&pax_name_r)
        .bind(&pax_phone_r)
        .bind(&dept_r)
        .bind(&new_date)
        .bind(&st)
        .bind(&et)
        .bind(&title_r)
        .bind(&route_r)
        .bind(&maps_r)
        .bind(&note_r)
        .bind(&color_r)
        .bind(&grp_id)
        .execute(&state.db)
        .await?;

        let _ = upsert_operational_booking_for_calendar(
            &state.db,
            &new_id,
            None,
            &auth.0.sub,
            cprof_r.as_deref(),
            cid_r.as_deref(),
            did_r.as_deref(),
            vid_r.as_deref(),
            &pax_name_r,
            &pax_phone_r,
            &new_date,
            &st,
            &et,
            &title_r,
            &route_r,
            &maps_r,
            &note_r,
        )
        .await?;
        copied += 1;
    }

    if copied > 0 {
        if auth.0.role != "R01" {
            let pax_name: String = crate::db::query_scalar("SELECT full_name FROM accounts WHERE id = ?")
                .bind(&auth.0.sub)
                .fetch_optional(&state.db)
                .await?
                .unwrap_or_else(|| "Khách hàng".to_string());
            let assigned = resolve_assigned_driver_for_account(
                &state.db,
                &auth.0.sub,
                auth.0.customer_profile_id.as_deref(),
            )
            .await?;
            let tgt_str = tgt_start.format("%Y-%m-%d").to_string();
            if let Some(ref did) = assigned.driver_id {
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(did),
                        notif_kind: "ASSIGNED",
                        severity: "INFO",
                        booking_id: None,
                        booking_no: "",
                        title_vi: format!("📋 Khách {} vừa lên {} lịch tuần mới", pax_name, copied),
                        title_ja: format!("📋 {}様が週間予定 {} 件を登録しました", pax_name, copied),
                        title_en: format!("📋 {} scheduled {} weekly trips", pax_name, copied),
                        body_vi: format!("Tuần bắt đầu từ {}", tgt_str),
                        body_ja: format!("{} 週の予定", tgt_str),
                        body_en: format!("Week starting {}", tgt_str),
                    },
                )
                .await;
            }
            let ntf_id = format!("NTF-{}", Uuid::new_v4());
            let title_vi = format!("📋 Khách {} vừa sao chép {} lịch tuần ({})", pax_name, copied, tgt_str);
            let desc = format!("Tuần từ {} ({} lịch di chuyển)", tgt_str, copied);
            let target_route = format!("/dispatch?view=cus_calendar&date={}", tgt_str);
            let _ = crate::db::query(
                "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
                 VALUES (?, 'CUSTOMER_CALENDAR', ?, ?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT DO NOTHING",
            )
            .bind(&ntf_id)
            .bind(&title_vi)
            .bind(format!("📋 {}様が週間予定 {} 件を登録（{}）", pax_name, copied, tgt_str))
            .bind(format!("📋 {} copied {} weekly schedules ({})", pax_name, copied, tgt_str))
            .bind(&desc)
            .bind(&desc)
            .bind(&desc)
            .bind(&target_route)
            .bind(&grp_id)
            .execute(&state.db)
            .await;
            let _ = state.ws_tx.send(WsEvent::NotificationCreated {
                notif_type: "CUSTOMER_CALENDAR".to_string(),
                title_vi,
            });
        }
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "calendar_schedules".to_string(),
        });
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "copied_count": copied }),
    ))
}
