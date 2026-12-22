use axum::{
    extract::{Path, Query, State},
    routing::{get, post, put},
    Json, Router,
};
use chrono::{Datelike, Duration, NaiveDate};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};
use uuid::Uuid;

use crate::{
    auth_guard::{AuthUser, Claims},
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
    pub vehicle_id: Option<String>,
    pub plate_no: String,
    pub vehicle_model: String,
    pub contract_id: Option<String>,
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
            driver_phone: r.get("driver_phone"),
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
            driver_phone: r.get("driver_phone"),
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
                driver_phone: r.get("driver_phone"),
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
        vehicle_id: None,
        plate_no: String::new(),
        vehicle_model: String::new(),
        contract_id: None,
    })
}

/// Seeds realistic personal weekly calendar itineraries once (when table is empty) for demo accounts
/// so both Customer App and Driver App immediately showcase weekly planning + strict per-user privacy.
async fn ensure_initial_weekly_calendar_seed(pool: &PgPool, today_iso: &str) -> Result<(), ApiError> {
    let total_existing: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM customer_calendar_schedules")
            .fetch_one(pool)
            .await?;
    if total_existing > 0 {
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
                        COALESCE(NULLIF(bv.plate_no, ''), v.plate_no, '') AS eff_plate_no,
                        bk.id AS linked_booking_id,
                        bk.booking_no AS linked_booking_no,
                        bk.status AS linked_booking_status,
                        bk.trip_step AS linked_trip_step,
                        bk.driver_id AS linked_driver_id
                 FROM customer_calendar_schedules s
                 LEFT JOIN customer_profiles cp ON cp.id = s.customer_profile_id
                 LEFT JOIN driver_profiles dp ON dp.id = s.assigned_driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 LEFT JOIN vehicles v ON v.id = COALESCE(s.assigned_vehicle_id, dp.today_vehicle_id, dp.default_vehicle_id)
                 LEFT JOIN LATERAL (
                     SELECT b.id, b.booking_no, b.status, b.trip_step, b.driver_id, b.vehicle_id
                     FROM bookings b
                     WHERE b.status NOT IN ('CANCELLED', 'REJECTED')
                       AND s.schedule_date BETWEEN b.start_date AND COALESCE(NULLIF(b.end_date, ''), b.start_date)
                       AND b.start_time < s.end_time
                       AND b.end_time > s.start_time
                       AND (
                           b.start_time = s.start_time
                           OR LOWER(REPLACE(TRIM(b.route_vi), '→', '->')) = LOWER(REPLACE(TRIM(s.route_text), '→', '->'))
                       )
                       AND (
                           b.requester_account_id = s.owner_account_id
                           OR (
                               s.customer_profile_id IS NOT NULL
                               AND b.customer_profile_id = s.customer_profile_id
                               AND LOWER(b.passenger_name) = LOWER(s.passenger_name)
                           )
                       )
                     ORDER BY CASE WHEN b.requester_account_id = s.owner_account_id THEN 0 ELSE 1 END ASC,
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
        let driver_phone: String = r.get("eff_driver_phone");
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
            assigned_vehicle_id: r.get("assigned_vehicle_id"),
            plate_no,
            passenger_name,
            passenger_phone: r.get("passenger_phone"),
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
            created_at: r.get("created_at"),
            updated_at: r.get("updated_at"),
        });
    }

    Ok(out)
}

async fn list_calendar_schedules(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<CalendarQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let today_iso = state.today_iso();
    ensure_initial_weekly_calendar_seed(&state.db, &today_iso).await?;

    let eff_from = q.from.as_deref().or(q.from_date.as_deref());
    let eff_to = q.to.as_deref().or(q.to_date.as_deref());

    let items = query_schedules_for_claims(
        &state.db,
        &auth.0,
        eff_from,
        eff_to,
        q.driver_id.as_deref(),
        q.q.as_deref(),
    )
    .await?;

    let assigned_driver = if matches!(auth.0.role.as_str(), "R03" | "R04" | "R05") {
        Some(
            resolve_assigned_driver_for_account(
                &state.db,
                &auth.0.sub,
                auth.0.customer_profile_id.as_deref(),
            )
            .await?,
        )
    } else {
        None
    };

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": items.len(),
        "assigned_driver": assigned_driver,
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

    // Check overlap strictly against THIS user's own calendar schedules
    for dt in &target_dates {
        let hit = crate::db::query(
            "SELECT start_time, end_time, title
             FROM customer_calendar_schedules
             WHERE owner_account_id = ?
               AND schedule_date = ?
               AND status != 'CANCELLED'
               AND start_time < ?
               AND end_time > ?
             LIMIT 1",
        )
        .bind(&auth.0.sub)
        .bind(dt)
        .bind(&end_time)
        .bind(&start_time)
        .fetch_optional(&state.db)
        .await?;

        if let Some(ov) = hit {
            let ost: String = ov.get("start_time");
            let oet: String = ov.get("end_time");
            let otitle: String = ov.get("title");
            return Err(ApiError::conflict(
                "MSG-CUS-E01",
                format!(
                    "Ngày {} bị trùng khung giờ với lịch đã lưu ({}–{} · {}).",
                    dt, ost, oet, otitle
                ),
            ));
        }
    }

    let acc_row = crate::db::query(
        "SELECT full_name, phone, dept_vi, customer_profile_id FROM accounts WHERE id = ? LIMIT 1",
    )
    .bind(&auth.0.sub)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

    let pax_name: String = acc_row.get("full_name");
    let pax_phone: String = acc_row.get("phone");
    let dept_name: String = acc_row.get("dept_vi");
    let cprof: Option<String> = acc_row.get("customer_profile_id");

    let assigned =
        resolve_assigned_driver_for_account(&state.db, &auth.0.sub, cprof.as_deref()).await?;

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
        "SELECT owner_account_id, assigned_driver_id, assigned_vehicle_id, passenger_name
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

    let overlap = crate::db::query(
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
    .bind(&owner_id)
    .bind(&dt)
    .bind(&id)
    .bind(&end_time)
    .bind(&start_time)
    .fetch_optional(&state.db)
    .await?;

    if let Some(ov) = overlap {
        return Err(ApiError::conflict(
            "MSG-CUS-E01",
            format!(
                "Trùng khung giờ với lịch đã có ({}–{} · {}).",
                ov.get::<String, _>("start_time"),
                ov.get::<String, _>("end_time"),
                ov.get::<String, _>("title")
            ),
        ));
    }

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

    let pax_name: String = existing.get("passenger_name");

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

    let delete_series = q
        .scope
        .as_deref()
        .map(|s| s.trim().eq_ignore_ascii_case("series"))
        .unwrap_or(false)
        && !repeat_group_id.trim().is_empty();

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

        let ov: Option<String> = crate::db::query_scalar(
            "SELECT id FROM customer_calendar_schedules
             WHERE owner_account_id = ?
               AND schedule_date = ?
               AND status != 'CANCELLED'
               AND start_time < ?
               AND end_time > ?
             LIMIT 1",
        )
        .bind(&auth.0.sub)
        .bind(&new_date)
        .bind(&et)
        .bind(&st)
        .fetch_optional(&state.db)
        .await?;

        if ov.is_some() {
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
        .bind(r.get::<Option<String>, _>("customer_profile_id"))
        .bind(r.get::<Option<String>, _>("contract_id"))
        .bind(r.get::<Option<String>, _>("assigned_driver_id"))
        .bind(r.get::<Option<String>, _>("assigned_vehicle_id"))
        .bind(r.get::<String, _>("passenger_name"))
        .bind(r.get::<String, _>("passenger_phone"))
        .bind(r.get::<String, _>("dept_name"))
        .bind(&new_date)
        .bind(&st)
        .bind(&et)
        .bind(r.get::<String, _>("title"))
        .bind(r.get::<String, _>("route_text"))
        .bind(r.get::<String, _>("maps_url"))
        .bind(r.get::<String, _>("note"))
        .bind(r.get::<String, _>("color_tag"))
        .bind(&grp_id)
        .execute(&state.db)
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
