use std::collections::HashMap;

use axum::{
    extract::{Path, Query, State},
    routing::{delete, get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sqlx::{Postgres, QueryBuilder, Row};
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    domain::{
        email_templates::send_and_log_email,
        validation::{
            check_dispatch_conflicts, dates_between, next_booking_no, parse_date,
            resolve_branch_id, validate_date_range, validate_within_contract,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/dispatch/board", get(get_dispatch_board))
        .route("/dispatch/drafts", get(get_dispatch_drafts))
        .route("/dispatch/matrix", get(get_dispatch_matrix))
        .route("/dispatch/available-vehicles", get(find_available_vehicles))
        .route("/dispatch/form-options", get(get_dispatch_form_options))
        .route("/bookings", post(create_booking))
        .route("/bookings/customer-request", post(customer_request_booking))
        .route(
            "/bookings/{id}",
            get(get_booking).put(update_booking).delete(cancel_booking),
        )
        .route(
            "/bookings/{id}/send-confirmation-email",
            post(send_confirmation_email),
        )
        .route("/bookings/{id}/remind-substitute", post(remind_substitute))
        .route("/monthly-off", get(list_monthly_off).post(report_monthly_off))
        .route("/monthly-off/{id}", delete(cancel_monthly_off))
        .route("/customer/live-schedule", get(get_customer_live_schedule))
        .route("/driver/trips/today", get(get_driver_today_trips))
        .route("/driver/trips/{id}/step", post(advance_driver_trip_step))
        .route("/driver/gps", post(push_driver_gps))
        .route("/driver/vehicle-swap", post(driver_swap_today_vehicle))
        .route("/driver/odo", post(driver_confirm_odo))
        .route("/driver/simulate-km", post(driver_simulate_km))
}

#[derive(Deserialize)]
pub struct BoardQuery {
    pub date: Option<String>,
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub filter_type: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize, Clone)]
pub struct DispatchKpiDto {
    pub active_trips: i64,
    pub confirmed_count: i64,
    pub draft_count: i64,
    pub need_sub_count: i64,
    pub pending_corp_count: i64,
    pub monthly_off_count: i64,
    pub over_km_today: i64,
}

#[derive(Serialize, Clone)]
pub struct BookingDto {
    pub id: String,
    pub booking_no: String,
    #[serde(rename = "bookingNo")]
    pub booking_no_camel: String,
    pub branch: String,
    pub branch_id: String,
    pub branch_name_vi: String,
    pub branch_name_ja: String,
    pub branch_name_en: String,
    pub contract_id: Option<String>,
    pub customer_profile_id: Option<String>,
    pub requester_account_id: Option<String>,
    pub customer_name: Option<String>,
    pub rental_type: String,
    #[serde(rename = "type")]
    pub ui_type: String,
    pub is_walk_in: bool,
    #[serde(rename = "isWalkIn")]
    pub is_walk_in_camel: bool,
    pub passenger_name: String,
    pub passenger: String,
    pub guest_phone: String,
    #[serde(rename = "guestPhone")]
    pub guest_phone_camel: String,
    pub guest_email: String,
    #[serde(rename = "guestEmail")]
    pub guest_email_camel: String,
    pub guest_lang: String,
    #[serde(rename = "guestLang")]
    pub guest_lang_camel: String,
    pub start_date: String,
    pub date: String,
    pub end_date: String,
    #[serde(rename = "endDate")]
    pub end_date_camel: String,
    pub start_time: String,
    pub start: String,
    pub end_time: String,
    pub end: String,
    pub requested_seats: i64,
    pub driver_id: Option<String>,
    #[serde(rename = "driverId")]
    pub driver_id_camel: String,
    pub driver_name: Option<String>,
    pub driver_phone: Option<String>,
    pub driver_on_leave: bool,
    pub vehicle_id: Option<String>,
    #[serde(rename = "vehicleId")]
    pub vehicle_id_camel: String,
    pub plate_no: Option<String>,
    pub vehicle_model: Option<String>,
    pub vehicle_on_maint: bool,
    pub is_substitute_bu: bool,
    pub is_multi_leg: bool,
    pub is_monthly_off: bool,
    pub monthly_off_id: Option<String>,
    pub color_state: String,
    #[serde(rename = "colorState")]
    pub color_state_camel: String,
    pub status: String,
    pub ui_status: String,
    pub trip_step: String,
    pub payment_type: String,
    #[serde(rename = "paymentType")]
    pub payment_type_camel: String,
    pub cash_amount_vnd: i64,
    #[serde(rename = "cashAmount")]
    pub cash_amount_camel: i64,
    pub flight_info: String,
    #[serde(rename = "flightInfo")]
    pub flight_info_camel: String,
    pub route_vi: String,
    pub route_ja: String,
    pub route_en: String,
    pub maps_url: String,
    #[serde(rename = "mapsUrl")]
    pub maps_url_camel: String,
    pub driver_notes_vi: String,
    pub driver_notes_ja: String,
    pub driver_notes_en: String,
    pub mail_sent: bool,
    #[serde(rename = "mailSent")]
    pub mail_sent_camel: bool,
    pub gps_service_km: f64,
}

fn norm_maint_kind(raw: &str) -> String {
    match raw.to_uppercase().as_str() {
        "REGISTRY" => "Registry".to_string(),
        "REPAINT" => "Repaint".to_string(),
        _ => "Repair".to_string(),
    }
}

fn map_ui_rental_type(raw: &str) -> String {
    match raw.to_uppercase().as_str() {
        "FIXED" => "fixed".to_string(),
        "SHARED" => "shared".to_string(),
        _ => "spot".to_string(),
    }
}

async fn compute_dispatch_kpi(
    state: &AppState,
    target_date: &str,
    branch_filter: Option<&str>,
) -> Result<DispatchKpiDto, ApiError> {
    let active_trips: i64 = crate::db::query_scalar(
        "SELECT COUNT(*)
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         WHERE NOT (b.end_date < ? OR b.start_date > ?)
           AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
           AND NOT (
               b.rental_type = 'FIXED'
               AND EXISTS (
                   SELECT 1 FROM monthly_off_schedules mo
                   WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ?
               )
           )
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))",
    )
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_one(&state.db)
    .await?;

    let monthly_off_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*)
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         WHERE NOT (b.end_date < ? OR b.start_date > ?)
           AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
           AND b.rental_type = 'FIXED'
           AND EXISTS (
               SELECT 1 FROM monthly_off_schedules mo
               WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ?
           )
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))",
    )
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_one(&state.db)
    .await?;

    let draft_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*)
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         WHERE b.status = 'DRAFT'
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))",
    )
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_one(&state.db)
    .await?;

    let need_sub_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*)
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         WHERE b.status = 'NEED_SUB'
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))",
    )
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_one(&state.db)
    .await?;

    let pending_corp_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*)
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         WHERE b.status = 'PENDING_CORP'
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))",
    )
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_one(&state.db)
    .await?;

    let over_km_today: i64 = crate::db::query_scalar(
        "SELECT COUNT(*)
         FROM daily_mileage_settlements m
         JOIN vehicles v ON v.id = m.vehicle_id
         LEFT JOIN branches br ON br.id = v.branch_id
         WHERE m.service_date = ? AND m.excess_km > 0.0
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(v.branch_id) = UPPER(?))",
    )
    .bind(target_date)
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_one(&state.db)
    .await?;

    Ok(DispatchKpiDto {
        active_trips,
        confirmed_count: active_trips + monthly_off_count,
        draft_count,
        need_sub_count,
        pending_corp_count,
        monthly_off_count,
        over_km_today,
    })
}

fn push_booking_filters<'a>(
    qb: &mut QueryBuilder<'a, Postgres>,
    is_draft_tab: bool,
    target_date: &'a str,
    branch_filter: Option<&'a str>,
    filter_type: Option<&'a str>,
    search_kw: Option<&'a str>,
) {
    if is_draft_tab {
        qb.push(" WHERE b.status = 'DRAFT'");
    } else {
        qb.push(" WHERE NOT (b.end_date < ")
            .push_bind(target_date)
            .push(" OR b.start_date > ")
            .push_bind(target_date)
            .push(") AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')");
    }

    if let Some(br) = branch_filter {
        qb.push(" AND (UPPER(br.code) = UPPER(")
            .push_bind(br)
            .push(") OR UPPER(b.branch_id) = UPPER(")
            .push_bind(br)
            .push("))");
    }

    if let Some(ft) = filter_type {
        match ft.to_lowercase().as_str() {
            "fixed" => {
                qb.push(" AND UPPER(b.rental_type) = 'FIXED' AND b.is_walk_in = 0");
            }
            "shared" => {
                qb.push(" AND UPPER(b.rental_type) = 'SHARED'");
            }
            "spot" => {
                qb.push(" AND (UPPER(b.rental_type) IN ('SPOT', 'WALKIN') OR b.is_walk_in = 1)");
            }
            "c_green" => {
                qb.push(" AND UPPER(b.color_state) = 'GREEN' AND b.status != 'NEED_SUB'");
            }
            "c_yellow" => {
                qb.push(
                    " AND (UPPER(b.color_state) = 'YELLOW' OR b.status IN ('NEED_SUB', 'PENDING_CORP'))",
                );
            }
            "c_keep" => {
                qb.push(" AND UPPER(b.color_state) = 'KEEP'");
            }
            _ => {}
        }
    }

    if let Some(kw) = search_kw {
        let like_pat = format!("%{}%", kw.to_lowercase());
        qb.push(" AND (LOWER(b.booking_no) LIKE ")
            .push_bind(like_pat.clone())
            .push(" OR LOWER(b.id) LIKE ")
            .push_bind(like_pat.clone())
            .push(" OR LOWER(b.passenger_name) LIKE ")
            .push_bind(like_pat.clone())
            .push(" OR LOWER(COALESCE(c.name, '')) LIKE ")
            .push_bind(like_pat.clone())
            .push(" OR LOWER(COALESCE(da.full_name, '')) LIKE ")
            .push_bind(like_pat.clone())
            .push(" OR LOWER(COALESCE(v.plate_no, '')) LIKE ")
            .push_bind(like_pat.clone())
            .push(" OR LOWER(COALESCE(b.route_vi, '')) LIKE ")
            .push_bind(like_pat)
            .push(")");
    }
}

fn row_to_booking_dto(r: sqlx::postgres::PgRow, multi_leg: bool) -> BookingDto {
    let bno: String = r.get("booking_no");
    let rtype: String = r.get("rental_type");
    let ui_type = map_ui_rental_type(&rtype);
    let is_walk_in = r.get::<i64, _>("is_walk_in") != 0;
    let pname: String = r.get("passenger_name");
    let gphone: String = r.get("guest_phone");
    let gemail: String = r.get("guest_email");
    let glang: String = r.get("guest_lang");
    let sdate: String = r.get("start_date");
    let edate: String = r.get("end_date");
    let stime: String = r.get("start_time");
    let etime: String = r.get("end_time");
    let did: Option<String> = r.get("driver_id");
    let vid: Option<String> = r.get("vehicle_id");
    let moff_id: Option<String> = r.get("moff_id");
    let is_moff = ui_type == "fixed" && moff_id.is_some();
    let col: String = r.get("color_state");
    let status: String = r.get("status");
    let pay: String = r.get("payment_type");
    let cash: i64 = r.get("cash_amount_vnd");
    let flight: String = r.get("flight_info");
    let maps: String = r.get("maps_url");
    let msent = r.get::<i64, _>("mail_sent") != 0;

    BookingDto {
        id: r.get("id"),
        booking_no: bno.clone(),
        booking_no_camel: bno,
        branch: r
            .get::<Option<String>, _>("branch_code")
            .unwrap_or_else(|| "HN".to_string()),
        branch_id: r.get("branch_id"),
        branch_name_vi: r
            .get::<Option<String>, _>("branch_name_vi")
            .unwrap_or_default(),
        branch_name_ja: r
            .get::<Option<String>, _>("branch_name_ja")
            .unwrap_or_default(),
        branch_name_en: r
            .get::<Option<String>, _>("branch_name_en")
            .unwrap_or_default(),
        contract_id: r.get("contract_id"),
        customer_profile_id: r.get("customer_profile_id"),
        requester_account_id: r.get("requester_account_id"),
        customer_name: r.get("customer_name"),
        rental_type: rtype,
        ui_type,
        is_walk_in,
        is_walk_in_camel: is_walk_in,
        passenger_name: pname.clone(),
        passenger: pname,
        guest_phone: gphone.clone(),
        guest_phone_camel: gphone,
        guest_email: gemail.clone(),
        guest_email_camel: gemail,
        guest_lang: glang.clone(),
        guest_lang_camel: glang,
        start_date: sdate.clone(),
        date: sdate,
        end_date: edate.clone(),
        end_date_camel: edate,
        start_time: stime.clone(),
        start: stime,
        end_time: etime.clone(),
        end: etime,
        requested_seats: r.get("requested_seats"),
        driver_id: did.clone(),
        driver_id_camel: did.unwrap_or_default(),
        driver_name: r.get("driver_name"),
        driver_phone: r.get("driver_phone"),
        driver_on_leave: r.get::<i64, _>("drv_leave_cnt") > 0,
        vehicle_id: vid.clone(),
        vehicle_id_camel: vid.unwrap_or_default(),
        plate_no: r.get("plate_no"),
        vehicle_model: r.get("vehicle_model"),
        vehicle_on_maint: r.get::<i64, _>("veh_maint_cnt") > 0,
        is_substitute_bu: r.get::<i64, _>("is_substitute_bu") != 0,
        is_multi_leg: multi_leg,
        is_monthly_off: is_moff,
        monthly_off_id: moff_id,
        color_state: col.clone(),
        color_state_camel: col.to_lowercase(),
        ui_status: status.to_lowercase(),
        status,
        trip_step: r.get("trip_step"),
        payment_type: pay.clone(),
        payment_type_camel: pay.to_lowercase(),
        cash_amount_vnd: cash,
        cash_amount_camel: cash,
        flight_info: flight.clone(),
        flight_info_camel: flight,
        route_vi: r.get("route_vi"),
        route_ja: r.get("route_ja"),
        route_en: r.get("route_en"),
        maps_url: maps.clone(),
        maps_url_camel: maps,
        driver_notes_vi: r.get("driver_notes_vi"),
        driver_notes_ja: r.get("driver_notes_ja"),
        driver_notes_en: r.get("driver_notes_en"),
        mail_sent: msent,
        mail_sent_camel: msent,
        gps_service_km: r.get("gps_service_km"),
    }
}

async fn query_bookings_for_date(
    state: &AppState,
    target_date: &str,
    branch_filter: Option<&str>,
) -> Result<Vec<BookingDto>, ApiError> {
    let rows = crate::db::query(
        "SELECT b.*, br.code AS branch_code,
                br.name_vi AS branch_name_vi, br.name_ja AS branch_name_ja, br.name_en AS branch_name_en,
                c.name AS customer_name,
                COALESCE(c.driver_notes_vi, '') AS driver_notes_vi,
                COALESCE(c.driver_notes_ja, '') AS driver_notes_ja,
                COALESCE(c.driver_notes_en, '') AS driver_notes_en,
                v.plate_no, v.model_name AS vehicle_model,
                da.full_name AS driver_name, da.phone AS driver_phone,
                (SELECT mo.id FROM monthly_off_schedules mo WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ? LIMIT 1) AS moff_id,
                (SELECT COUNT(*) FROM driver_leave_periods dl WHERE dl.driver_id = b.driver_id AND NOT (dl.to_date < ? OR dl.from_date > ?)) AS drv_leave_cnt,
                (SELECT COUNT(*) FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = b.vehicle_id AND NOT (vm.to_date < ? OR vm.from_date > ?)) AS veh_maint_cnt
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE NOT (b.end_date < ? OR b.start_date > ?)
           AND b.status NOT IN ('DRAFT', 'PENDING_CORP', 'REJECTED', 'CANCELLED')
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))
         ORDER BY b.start_time ASC, b.booking_no ASC",
    )
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .bind(target_date)
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_all(&state.db)
    .await?;

    let mut veh_counts: HashMap<String, usize> = HashMap::new();
    let mut drv_counts: HashMap<String, usize> = HashMap::new();
    for r in &rows {
        let rtype: String = r.get("rental_type");
        let moff: Option<String> = r.get("moff_id");
        if rtype == "FIXED" && moff.is_some() {
            continue;
        }
        if let Some(vid) = r.get::<Option<String>, _>("vehicle_id") {
            *veh_counts.entry(vid).or_insert(0) += 1;
        }
        if let Some(did) = r.get::<Option<String>, _>("driver_id") {
            *drv_counts.entry(did).or_insert(0) += 1;
        }
    }

    let list = rows
        .into_iter()
        .map(|r| {
            let vid: Option<String> = r.get("vehicle_id");
            let did: Option<String> = r.get("driver_id");
            let multi_v = vid
                .as_ref()
                .and_then(|v| veh_counts.get(v))
                .copied()
                .unwrap_or(0)
                > 1;
            let multi_d = did
                .as_ref()
                .and_then(|d| drv_counts.get(d))
                .copied()
                .unwrap_or(0)
                > 1;
            row_to_booking_dto(r, multi_v || multi_d)
        })
        .collect();

    Ok(list)
}

async fn query_paginated_bookings(
    state: &AppState,
    is_draft_tab: bool,
    target_date: &str,
    branch_filter: Option<&str>,
    filter_type: Option<&str>,
    search_kw: Option<&str>,
    page: i64,
    per_page: i64,
) -> Result<(Vec<BookingDto>, i64), ApiError> {
    let mut count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT COUNT(*)
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id",
    );
    push_booking_filters(
        &mut count_qb,
        is_draft_tab,
        target_date,
        branch_filter,
        filter_type,
        search_kw,
    );
    let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;

    let offset = (page - 1) * per_page;
    let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT b.*, br.code AS branch_code,
                br.name_vi AS branch_name_vi, br.name_ja AS branch_name_ja, br.name_en AS branch_name_en,
                c.name AS customer_name,
                COALESCE(c.driver_notes_vi, '') AS driver_notes_vi,
                COALESCE(c.driver_notes_ja, '') AS driver_notes_ja,
                COALESCE(c.driver_notes_en, '') AS driver_notes_en,
                v.plate_no, v.model_name AS vehicle_model,
                da.full_name AS driver_name, da.phone AS driver_phone,
                (SELECT mo.id FROM monthly_off_schedules mo WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ",
    );
    list_qb
        .push_bind(target_date)
        .push(" LIMIT 1) AS moff_id, (SELECT COUNT(*) FROM driver_leave_periods dl WHERE dl.driver_id = b.driver_id AND NOT (dl.to_date < ")
        .push_bind(target_date)
        .push(" OR dl.from_date > ")
        .push_bind(target_date)
        .push(")) AS drv_leave_cnt, (SELECT COUNT(*) FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = b.vehicle_id AND NOT (vm.to_date < ")
        .push_bind(target_date)
        .push(" OR vm.from_date > ")
        .push_bind(target_date)
        .push(")) AS veh_maint_cnt, (SELECT COUNT(*) FROM bookings b2 WHERE b2.vehicle_id = b.vehicle_id AND b2.vehicle_id IS NOT NULL AND NOT (b2.end_date < ")
        .push_bind(target_date)
        .push(" OR b2.start_date > ")
        .push_bind(target_date)
        .push(") AND b2.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED') AND NOT (b2.rental_type = 'FIXED' AND EXISTS (SELECT 1 FROM monthly_off_schedules mo2 WHERE mo2.vehicle_id = b2.vehicle_id AND mo2.off_date = ")
        .push_bind(target_date)
        .push("))) AS same_veh_legs FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id");

    push_booking_filters(
        &mut list_qb,
        is_draft_tab,
        target_date,
        branch_filter,
        filter_type,
        search_kw,
    );

    if is_draft_tab {
        list_qb.push(" ORDER BY b.start_date ASC, b.start_time ASC, b.booking_no ASC");
    } else {
        list_qb.push(" ORDER BY b.start_time ASC, b.booking_no ASC");
    }
    list_qb
        .push(" LIMIT ")
        .push_bind(per_page)
        .push(" OFFSET ")
        .push_bind(offset);

    let rows = list_qb.build().fetch_all(&state.db).await?;
    let items: Vec<BookingDto> = rows
        .into_iter()
        .map(|r| {
            let legs: i64 = r.get("same_veh_legs");
            let rtype: String = r.get("rental_type");
            let moff_id: Option<String> = r.get("moff_id");
            let is_moff = rtype == "FIXED" && moff_id.is_some();
            row_to_booking_dto(r, !is_draft_tab && !is_moff && legs > 1)
        })
        .collect();

    Ok((items, total))
}

/// SCR_WEB_004 Tab 1 — Paginated Daily Schedule with SQL Filtering, Search, and 5 Live KPIs
async fn get_dispatch_board(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<BoardQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let date = q
        .date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&state.demo_today)
        .to_string();
    let branch_filter = q
        .branch
        .as_deref()
        .or(q.branch_id.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let filter_type = q
        .filter_type
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(50).clamp(1, 200);

    let kpi = compute_dispatch_kpi(&state, &date, branch_filter).await?;
    let (items, total) = query_paginated_bookings(
        &state,
        false,
        &date,
        branch_filter,
        filter_type,
        search_kw,
        page,
        per_page,
    )
    .await?;

    Ok(api_ok(serde_json::json!({
        "date": date,
        "kpi": kpi,
        "items": items,
        "daily_trips": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

/// SCR_WEB_004 Tab 2 — Paginated Drafts Queue with SQL Filtering & Search
async fn get_dispatch_drafts(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<BoardQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let date = q
        .date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&state.demo_today)
        .to_string();
    let branch_filter = q
        .branch
        .as_deref()
        .or(q.branch_id.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let filter_type = q
        .filter_type
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);

    let kpi = compute_dispatch_kpi(&state, &date, branch_filter).await?;
    let (items, total) = query_paginated_bookings(
        &state,
        true,
        &date,
        branch_filter,
        filter_type,
        search_kw,
        page,
        per_page,
    )
    .await?;

    Ok(api_ok(serde_json::json!({
        "date": date,
        "kpi": kpi,
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

#[derive(Deserialize)]
pub struct MatrixQuery {
    pub from_date: Option<String>,
    pub date: Option<String>,
    pub days: Option<i64>,
    pub mode: Option<String>, // "vehicle" | "driver"
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

/// SCR_WEB_004 Tab 3 (30-Day Vehicle Grid) & Tab 4 (30-Day Driver Grid) — SQL Paginated Rows
async fn get_dispatch_matrix(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MatrixQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let start_str = q
        .from_date
        .unwrap_or_else(|| "2026-12-01".to_string());
    let kpi_date = q
        .date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&state.demo_today);
    let start_dt = parse_date(&start_str)?;
    let num_days = q.days.unwrap_or(30).clamp(1, 31);
    let end_dt = start_dt + chrono::Duration::days(num_days - 1);
    let end_str = end_dt.format("%Y-%m-%d").to_string();
    let mode = q.mode.unwrap_or_else(|| "vehicle".to_string());
    let branch_filter = q
        .branch
        .as_deref()
        .or(q.branch_id.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 100);
    let offset = (page - 1) * per_page;

    let kpi = compute_dispatch_kpi(&state, kpi_date, branch_filter).await?;

    let day_list: Vec<String> = dates_between(start_dt, end_dt)
        .into_iter()
        .map(|d| d.format("%Y-%m-%d").to_string())
        .collect();

    if mode.eq_ignore_ascii_case("driver") {
        let mut count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT COUNT(*)
             FROM driver_profiles d
             JOIN accounts a ON a.id = d.account_id
             LEFT JOIN branches br ON br.id = d.branch_id
             LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
             WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            count_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(d.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            count_qb
                .push(" AND (LOWER(a.full_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(d.id) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(v.plate_no, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }
        let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT d.id, d.license_class, d.spoken_langs_csv, a.full_name, br.code AS branch_code, v.plate_no
             FROM driver_profiles d
             JOIN accounts a ON a.id = d.account_id
             LEFT JOIN branches br ON br.id = d.branch_id
             LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
             WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            list_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(d.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            list_qb
                .push(" AND (LOWER(a.full_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(d.id) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(v.plate_no, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }
        list_qb
            .push(" ORDER BY d.id ASC LIMIT ")
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let drivers = list_qb.build().fetch_all(&state.db).await?;
        let mut rows_json = Vec::new();

        for drv in drivers {
            let did: String = drv.get("id");
            let langs_csv: String = drv.get("spoken_langs_csv");
            let langs: Vec<String> = langs_csv
                .split(',')
                .map(|s| s.trim().to_uppercase())
                .filter(|s| !s.is_empty())
                .collect();

            let leaves = crate::db::query(
                "SELECT leave_type, session, from_date, to_date
                 FROM driver_leave_periods
                 WHERE driver_id = ? AND NOT (to_date < ? OR from_date > ?)",
            )
            .bind(&did)
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db)
            .await?;

            let bks = crate::db::query(
                "SELECT b.id, b.booking_no, b.passenger_name, b.rental_type, b.status,
                        b.color_state, b.mail_sent, b.start_date, b.end_date, b.vehicle_id,
                        v.plate_no
                 FROM bookings b
                 LEFT JOIN vehicles v ON v.id = b.vehicle_id
                 WHERE b.driver_id = ?
                   AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                   AND NOT (b.end_date < ? OR b.start_date > ?)
                 ORDER BY b.start_time ASC, b.booking_no ASC",
            )
            .bind(&did)
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db)
            .await?;

            let moffs: Vec<String> = crate::db::query_scalar(
                "SELECT off_date FROM monthly_off_schedules
                 WHERE driver_id = ? AND off_date >= ? AND off_date <= ?",
            )
            .bind(&did)
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db)
            .await?;

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let leave_hit = leaves.iter().find(|lv| {
                    let f: String = lv.get("from_date");
                    let t: String = lv.get("to_date");
                    day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                });

                let mut day_trips = Vec::new();
                for bk in &bks {
                    let bs: String = bk.get("start_date");
                    let be: String = bk.get("end_date");
                    if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                        continue;
                    }
                    let rtype: String = bk.get("rental_type");
                    let vid: Option<String> = bk.get("vehicle_id");
                    if rtype == "FIXED" {
                        if let Some(ref v_id) = vid {
                            let v_moff: i64 = crate::db::query_scalar(
                                "SELECT COUNT(*) FROM monthly_off_schedules WHERE vehicle_id = ? AND off_date = ?",
                            )
                            .bind(v_id)
                            .bind(day)
                            .fetch_one(&state.db)
                            .await?;
                            if v_moff > 0 {
                                continue;
                            }
                        }
                    }
                    day_trips.push(serde_json::json!({
                        "id": bk.get::<String, _>("id"),
                        "bookingNo": bk.get::<String, _>("booking_no"),
                        "passenger": bk.get::<String, _>("passenger_name"),
                        "type": map_ui_rental_type(&rtype),
                        "status": bk.get::<String, _>("status").to_lowercase(),
                        "colorState": bk.get::<String, _>("color_state").to_lowercase(),
                        "mailSent": bk.get::<i64, _>("mail_sent") != 0,
                        "vehiclePlate": bk.get::<Option<String>, _>("plate_no").unwrap_or_default(),
                    }));
                }

                let is_moff = moffs.iter().any(|d| d == day);
                let cell_state = if leave_hit.is_some() {
                    "LEAVE".to_string()
                } else if let Some(first) = day_trips.first() {
                    first["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_moff {
                    "MONTHLY_OFF".to_string()
                } else {
                    "EMPTY".to_string()
                };

                let leave_json = leave_hit.map(|lv| {
                    serde_json::json!({
                        "type": lv.get::<String, _>("leave_type").to_lowercase(),
                        "session": lv.get::<String, _>("session").to_lowercase(),
                    })
                });

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "leave": leave_json,
                    "monthlyOff": is_moff,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": did,
                "driver_id": did,
                "name": drv.get::<String, _>("full_name"),
                "driver_name": drv.get::<String, _>("full_name"),
                "license": drv.get::<String, _>("license_class"),
                "license_class": drv.get::<String, _>("license_class"),
                "langs": langs,
                "branch": drv.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                "default_plate": drv.get::<Option<String>, _>("plate_no"),
                "cells": cells
            }));
        }

        Ok(api_ok(serde_json::json!({
            "mode": "driver",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })))
    } else {
        let mut count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT COUNT(DISTINCT v.id)
             FROM vehicles v
             LEFT JOIN branches br ON br.id = v.branch_id
             LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
             LEFT JOIN accounts a ON a.id = d.account_id
             WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            count_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(v.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            count_qb
                .push(" AND (LOWER(v.plate_no) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(v.model_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(a.full_name, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }
        let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT DISTINCT ON (v.id) v.id, v.plate_no, v.model_name, v.seats, v.min_license, v.idle_days,
                    br.code AS branch_code, a.full_name AS paired_driver_name
             FROM vehicles v
             LEFT JOIN branches br ON br.id = v.branch_id
             LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
             LEFT JOIN accounts a ON a.id = d.account_id
             WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            list_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(v.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            list_qb
                .push(" AND (LOWER(v.plate_no) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(v.model_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(a.full_name, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }
        list_qb
            .push(" ORDER BY v.id ASC LIMIT ")
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let vehicles = list_qb.build().fetch_all(&state.db).await?;
        let mut rows_json = Vec::new();

        for veh in vehicles {
            let vid: String = veh.get("id");
            let maints = crate::db::query(
                "SELECT maint_type, from_date, to_date
                 FROM vehicle_maintenance_periods
                 WHERE vehicle_id = ? AND NOT (to_date < ? OR from_date > ?)",
            )
            .bind(&vid)
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db)
            .await?;

            let moffs: Vec<String> = crate::db::query_scalar(
                "SELECT off_date FROM monthly_off_schedules
                 WHERE vehicle_id = ? AND off_date >= ? AND off_date <= ?",
            )
            .bind(&vid)
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db)
            .await?;

            let bks = crate::db::query(
                "SELECT b.id, b.booking_no, b.passenger_name, b.rental_type, b.status,
                        b.color_state, b.mail_sent, b.start_date, b.end_date,
                        da.full_name AS driver_name
                 FROM bookings b
                 LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 WHERE b.vehicle_id = ?
                   AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                   AND NOT (b.end_date < ? OR b.start_date > ?)
                 ORDER BY b.start_time ASC, b.booking_no ASC",
            )
            .bind(&vid)
            .bind(&start_str)
            .bind(&end_str)
            .fetch_all(&state.db)
            .await?;

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let maint_hit = maints.iter().find(|m| {
                    let f: String = m.get("from_date");
                    let t: String = m.get("to_date");
                    day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                });
                let is_moff = moffs.iter().any(|d| d == day);

                let day_trips: Vec<serde_json::Value> = bks
                    .iter()
                    .filter(|bk| {
                        let bs: String = bk.get("start_date");
                        let be: String = bk.get("end_date");
                        if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                            return false;
                        }
                        let rtype: String = bk.get("rental_type");
                        if rtype == "FIXED" && is_moff {
                            return false;
                        }
                        true
                    })
                    .map(|bk| {
                        let rtype: String = bk.get("rental_type");
                        serde_json::json!({
                            "id": bk.get::<String, _>("id"),
                            "bookingNo": bk.get::<String, _>("booking_no"),
                            "passenger": bk.get::<String, _>("passenger_name"),
                            "type": map_ui_rental_type(&rtype),
                            "status": bk.get::<String, _>("status").to_lowercase(),
                            "colorState": bk.get::<String, _>("color_state").to_lowercase(),
                            "mailSent": bk.get::<i64, _>("mail_sent") != 0,
                            "driverName": bk.get::<Option<String>, _>("driver_name").unwrap_or_default(),
                        })
                    })
                    .collect();

                let cell_state = if maint_hit.is_some() {
                    "RED".to_string()
                } else if !day_trips.is_empty() {
                    day_trips[0]["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_moff {
                    "MONTHLY_OFF".to_string()
                } else {
                    "EMPTY".to_string()
                };

                let maint_json = maint_hit.map(|m| {
                    let mt: String = m.get("maint_type");
                    serde_json::json!({
                        "type": norm_maint_kind(&mt),
                        "from": m.get::<String, _>("from_date"),
                        "to": m.get::<String, _>("to_date"),
                    })
                });

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "maint": maint_json,
                    "monthlyOff": is_moff,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": vid,
                "vehicle_id": vid,
                "plate": veh.get::<String, _>("plate_no"),
                "plate_no": veh.get::<String, _>("plate_no"),
                "model": veh.get::<String, _>("model_name"),
                "model_name": veh.get::<String, _>("model_name"),
                "seats": veh.get::<i64, _>("seats"),
                "minLicense": veh.get::<String, _>("min_license"),
                "min_license": veh.get::<String, _>("min_license"),
                "idleDays": veh.get::<i64, _>("idle_days"),
                "branch": veh.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                "paired_driver_name": veh.get::<Option<String>, _>("paired_driver_name"),
                "cells": cells
            }));
        }

        Ok(api_ok(serde_json::json!({
            "mode": "vehicle",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })))
    }
}

#[derive(Deserialize)]
pub struct AvailableVehiclesQuery {
    pub start_date: String,
    pub end_date: Option<String>,
    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub min_seats: Option<i64>,
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

/// SCR_WEB_004 Tab 5 & BR-POOL-01 — Available Vehicle Search including Monthly-Off Pool cars
async fn find_available_vehicles(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<AvailableVehiclesQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let sd = q.start_date.trim();
    let ed = q.end_date.as_deref().unwrap_or(sd).trim();
    let st = q.start_time.as_deref().unwrap_or("07:30");
    let et = q.end_time.as_deref().unwrap_or("17:30");
    let min_seats = q.min_seats.unwrap_or(0);
    let branch_filter = q
        .branch
        .as_deref()
        .or(q.branch_id.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    validate_date_range(sd, ed)?;

    let mut qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT DISTINCT ON (v.id) v.id, v.branch_id, b.code AS branch_code,
                b.name_vi AS branch_name_vi, b.name_ja AS branch_name_ja, b.name_en AS branch_name_en,
                v.plate_no, v.model_name, v.seats, v.min_license,
                d.id AS paired_driver_id, d.license_class AS paired_driver_license,
                d.spoken_langs_csv AS paired_driver_langs, a.full_name AS paired_driver_name
         FROM vehicles v
         JOIN branches b ON b.id = v.branch_id
         LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
         LEFT JOIN accounts a ON a.id = d.account_id
         WHERE b.status = 'ACTIVE' AND v.seats >= ",
    );
    qb.push_bind(min_seats);
    if let Some(br) = branch_filter {
        qb.push(" AND (UPPER(b.code) = UPPER(")
            .push_bind(br)
            .push(") OR UPPER(v.branch_id) = UPPER(")
            .push_bind(br)
            .push("))");
    }
    if let Some(kw) = search_kw {
        let pat = format!("%{}%", kw.to_lowercase());
        qb.push(" AND (LOWER(v.plate_no) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(v.model_name) LIKE ")
            .push_bind(pat.clone())
            .push(" OR LOWER(COALESCE(a.full_name, '')) LIKE ")
            .push_bind(pat)
            .push(")");
    }
    qb.push(" ORDER BY v.id ASC, d.id ASC");

    let vehicles = qb.build().fetch_all(&state.db).await?;
    let mut available = Vec::new();

    for v in vehicles {
        let vid: String = v.get("id");
        if check_dispatch_conflicts(&state.db, Some(&vid), None, sd, ed, st, et, None)
            .await
            .is_ok()
        {
            let moff_cnt: i64 = crate::db::query_scalar(
                "SELECT COUNT(*) FROM monthly_off_schedules
                 WHERE vehicle_id = ? AND off_date >= ? AND off_date <= ?",
            )
            .bind(&vid)
            .bind(sd)
            .bind(ed)
            .fetch_one(&state.db)
            .await?;

            let fixed_ct: Option<String> = crate::db::query_scalar(
                "SELECT id FROM contracts WHERE paired_vehicle_id = ? AND rental_model = 'FIXED' LIMIT 1",
            )
            .bind(&vid)
            .fetch_optional(&state.db)
            .await?;

            let paired_driver_id: Option<String> = v.get("paired_driver_id");
            let drv_on_leave = if let Some(ref did) = paired_driver_id {
                let cnt: i64 = crate::db::query_scalar(
                    "SELECT COUNT(*) FROM driver_leave_periods
                     WHERE driver_id = ? AND NOT (to_date < ? OR from_date > ?)",
                )
                .bind(did)
                .bind(sd)
                .bind(ed)
                .fetch_one(&state.db)
                .await?;
                cnt > 0
            } else {
                false
            };

            let same_day_trips: Vec<serde_json::Value> = crate::db::query(
                "SELECT id, booking_no, start_time, end_time, rental_type, start_date
                 FROM bookings
                 WHERE vehicle_id = ?
                   AND status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                   AND NOT (end_date < ? OR start_date > ?)
                 ORDER BY start_time ASC",
            )
            .bind(&vid)
            .bind(sd)
            .bind(ed)
            .fetch_all(&state.db)
            .await?
            .into_iter()
            .filter(|bk| {
                let rtype: String = bk.get("rental_type");
                !(rtype == "FIXED" && moff_cnt > 0)
            })
            .map(|bk| {
                serde_json::json!({
                    "id": bk.get::<String, _>("id"),
                    "booking_no": bk.get::<String, _>("booking_no"),
                    "start": bk.get::<String, _>("start_time"),
                    "end": bk.get::<String, _>("end_time"),
                })
            })
            .collect();

            let langs_csv = v
                .get::<Option<String>, _>("paired_driver_langs")
                .unwrap_or_default();
            let paired_langs: Vec<String> = langs_csv
                .split(',')
                .map(|s| s.trim().to_uppercase())
                .filter(|s| !s.is_empty())
                .collect();

            let source = if moff_cnt > 0 {
                "MONTHLY_OFF_POOL"
            } else if fixed_ct.is_none() && same_day_trips.is_empty() {
                "FREE_FLEET"
            } else {
                "FREE_TIME_SLOT"
            };

            available.push(serde_json::json!({
                "vehicle_id": vid,
                "branch": v.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                "branch_id": v.get::<String, _>("branch_id"),
                "branch_name_vi": v.get::<Option<String>, _>("branch_name_vi").unwrap_or_default(),
                "branch_name_ja": v.get::<Option<String>, _>("branch_name_ja").unwrap_or_default(),
                "branch_name_en": v.get::<Option<String>, _>("branch_name_en").unwrap_or_default(),
                "plate_no": v.get::<String, _>("plate_no"),
                "model_name": v.get::<String, _>("model_name"),
                "seats": v.get::<i64, _>("seats"),
                "min_license": v.get::<String, _>("min_license"),
                "paired_driver_id": paired_driver_id,
                "paired_driver_name": v.get::<Option<String>, _>("paired_driver_name"),
                "paired_driver_license": v.get::<Option<String>, _>("paired_driver_license"),
                "paired_driver_langs": paired_langs,
                "drv_on_leave": drv_on_leave,
                "has_mo_pool": moff_cnt > 0,
                "same_day_trips": same_day_trips,
                "availability_source": source
            }));
        }
    }

    if let Some(raw_page) = q.page {
        let page = raw_page.max(1);
        let per_page = q.per_page.unwrap_or(10).clamp(1, 100);
        let total = available.len() as i64;
        let start = ((page - 1) * per_page) as usize;
        let items: Vec<serde_json::Value> = available
            .into_iter()
            .skip(start)
            .take(per_page as usize)
            .collect();
        let kpi = compute_dispatch_kpi(&state, sd, branch_filter).await?;
        Ok(api_ok(serde_json::json!({
            "kpi": kpi,
            "items": items,
            "total": total,
            "page": page,
            "per_page": per_page
        })))
    } else {
        Ok(api_ok(serde_json::Value::Array(available)))
    }
}

#[derive(Deserialize)]
pub struct DispatchFormOptionsQuery {
    pub start_date: Option<String>,
    pub end_date: Option<String>,
    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub exclude_booking_id: Option<String>,
    pub include_driver_id: Option<String>,
    pub include_vehicle_id: Option<String>,
}

/// SCR_WEB_004 Modal — Lightweight lookup options dynamically computed for the modal's date/time slot
async fn get_dispatch_form_options(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DispatchFormOptionsQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let sd = q
        .start_date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&state.demo_today);
    let ed = q
        .end_date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(sd);
    let st = q
        .start_time
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("08:00");
    let et = q
        .end_time
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or("17:00");
    let excl = q
        .exclude_booking_id
        .as_deref()
        .filter(|s| !s.trim().is_empty());
    let inc_drv = q
        .include_driver_id
        .as_deref()
        .filter(|s| !s.trim().is_empty());
    let inc_veh = q
        .include_vehicle_id
        .as_deref()
        .filter(|s| !s.trim().is_empty());

    let profiles = crate::db::query(
        "SELECT p.id, p.profile_type, p.code, p.name,
                (SELECT a.id FROM accounts a WHERE a.customer_profile_id = p.id ORDER BY a.role ASC LIMIT 1) AS primary_user_id
         FROM customer_profiles p
         ORDER BY p.name ASC",
    )
    .fetch_all(&state.db)
    .await?;

    let mut corp_profiles = Vec::new();
    let mut ind_profiles = Vec::new();
    for p in profiles {
        let ptype: String = p.get("profile_type");
        let item = serde_json::json!({
            "id": p.get::<String, _>("id"),
            "code": p.get::<String, _>("code"),
            "name": p.get::<String, _>("name"),
            "type": if ptype == "CORP" { "corp" } else { "individual" },
            "primaryUserId": p.get::<Option<String>, _>("primary_user_id").unwrap_or_default(),
        });
        if ptype == "CORP" {
            corp_profiles.push(item);
        } else {
            ind_profiles.push(item);
        }
    }

    let corp_members: Vec<serde_json::Value> = crate::db::query(
        "SELECT a.id, a.full_name, a.phone,
                COALESCE(a.dept_vi, '') AS dept_vi,
                COALESCE(a.dept_ja, '') AS dept_ja,
                COALESCE(a.dept_en, '') AS dept_en,
                p.code AS company_code, p.id AS customer_profile_id
         FROM accounts a
         JOIN customer_profiles p ON p.id = a.customer_profile_id
         WHERE p.profile_type = 'CORP' AND a.role IN ('R03', 'R04') AND a.status = 'ACTIVE'
         ORDER BY a.full_name ASC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "name": r.get::<String, _>("full_name"),
            "phone": r.get::<String, _>("phone"),
            "dept_vi": r.get::<String, _>("dept_vi"),
            "dept_ja": r.get::<String, _>("dept_ja"),
            "dept_en": r.get::<String, _>("dept_en"),
            "companyCode": r.get::<String, _>("company_code"),
            "customerProfileId": r.get::<String, _>("customer_profile_id"),
        })
    })
    .collect();

    let driver_rows = crate::db::query(
        "SELECT d.id, d.license_class, d.spoken_langs_csv, d.default_vehicle_id,
                a.full_name, br.code AS branch_code, v.plate_no AS default_plate
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN branches br ON br.id = d.branch_id
         LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
         WHERE a.status = 'ACTIVE'
         ORDER BY d.id ASC",
    )
    .fetch_all(&state.db)
    .await?;

    let valid_window = ed >= sd && et > st;
    let mut available_drivers = Vec::new();
    for dr in driver_rows {
        let did: String = dr.get("id");
        let is_included = inc_drv == Some(did.as_str());
        let leave_cnt: i64 = if ed >= sd && !valid_window {
            crate::db::query_scalar(
                "SELECT COUNT(*) FROM driver_leave_periods
                 WHERE driver_id = ? AND session = 'ALL' AND NOT (to_date < ? OR from_date > ?)",
            )
            .bind(&did)
            .bind(sd)
            .bind(ed)
            .fetch_one(&state.db)
            .await?
        } else {
            0
        };
        if leave_cnt > 0 && !is_included {
            continue;
        }
        let has_conflict = if valid_window {
            check_dispatch_conflicts(&state.db, None, Some(&did), sd, ed, st, et, excl)
                .await
                .is_err()
        } else {
            false
        };
        let csv: String = dr.get("spoken_langs_csv");
        let langs: Vec<String> = csv
            .split(',')
            .map(|s| s.trim().to_uppercase())
            .filter(|s| !s.is_empty())
            .collect();
        available_drivers.push(serde_json::json!({
            "id": did,
            "name": dr.get::<String, _>("full_name"),
            "license": dr.get::<String, _>("license_class"),
            "langs": langs,
            "branch": dr.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
            "defaultVeh": dr.get::<Option<String>, _>("default_vehicle_id").unwrap_or_default(),
            "defaultPlate": dr.get::<Option<String>, _>("default_plate").unwrap_or_default(),
            "hasConflict": has_conflict,
        }));
    }

    let vehicle_rows = crate::db::query(
        "SELECT v.id, v.plate_no, v.model_name, v.seats, v.min_license, br.code AS branch_code
         FROM vehicles v
         JOIN branches br ON br.id = v.branch_id
         WHERE br.status = 'ACTIVE'
         ORDER BY v.id ASC",
    )
    .fetch_all(&state.db)
    .await?;

    let mut available_vehicles = Vec::new();
    for vr in vehicle_rows {
        let vid: String = vr.get("id");
        let is_included = inc_veh == Some(vid.as_str());
        let ok = if valid_window {
            check_dispatch_conflicts(&state.db, Some(&vid), None, sd, ed, st, et, excl)
                .await
                .is_ok()
        } else {
            true
        };
        if !ok && !is_included {
            continue;
        }
        let moff_cnt: i64 = if ed >= sd {
            crate::db::query_scalar(
                "SELECT COUNT(*) FROM monthly_off_schedules
                 WHERE vehicle_id = ? AND off_date >= ? AND off_date <= ?",
            )
            .bind(&vid)
            .bind(sd)
            .bind(ed)
            .fetch_one(&state.db)
            .await?
        } else {
            0
        };
        available_vehicles.push(serde_json::json!({
            "id": vid,
            "plate": vr.get::<String, _>("plate_no"),
            "model": vr.get::<String, _>("model_name"),
            "seats": vr.get::<i64, _>("seats"),
            "minLicense": vr.get::<String, _>("min_license"),
            "branch": vr.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
            "hasMonthlyOff": moff_cnt > 0,
            "hasConflict": !ok,
        }));
    }

    Ok(api_ok(serde_json::json!({
        "corp_profiles": corp_profiles,
        "ind_profiles": ind_profiles,
        "corp_members": corp_members,
        "available_drivers": available_drivers,
        "available_vehicles": available_vehicles
    })))
}

/// SCR_WEB_004 Modal — Single Booking Detail for Edit
async fn get_booking(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let r = crate::db::query(
        "SELECT b.*, br.code AS branch_code,
                c.name AS customer_name, c.code AS customer_code,
                ct.id AS contract_code, ct.name AS contract_name,
                ct.start_date AS contract_start, ct.end_date AS contract_end,
                ct.rental_model AS contract_model
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN contracts ct ON ct.id = b.contract_id
         WHERE b.id = ? OR b.booking_no = ?",
    )
    .bind(&id)
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Booking not found"))?;

    match auth.0.role.as_str() {
        "R01" => {}
        "R02" => {
            let row_did: Option<String> = r.get("driver_id");
            if row_did != auth.0.driver_id {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
        }
        "R03" | "R04" | "R05" => {
            let row_cprof: Option<String> = r.get("customer_profile_id");
            let row_req: Option<String> = r.get("requester_account_id");
            let owns = (auth.0.customer_profile_id.is_some() && row_cprof == auth.0.customer_profile_id)
                || row_req.as_deref() == Some(auth.0.sub.as_str());
            if !owns {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
        }
        _ => return Err(ApiError::forbidden("MSG-AUTH-E99")),
    }

    let rtype: String = r.get("rental_type");
    Ok(api_ok(serde_json::json!({
        "id": r.get::<String, _>("id"),
        "booking_no": r.get::<String, _>("booking_no"),
        "branch": r.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
        "branch_id": r.get::<String, _>("branch_id"),
        "contract_id": r.get::<Option<String>, _>("contract_id"),
        "contract_code": r.get::<Option<String>, _>("contract_code"),
        "contract_name": r.get::<Option<String>, _>("contract_name"),
        "contract_start": r.get::<Option<String>, _>("contract_start"),
        "contract_end": r.get::<Option<String>, _>("contract_end"),
        "contract_model": r.get::<Option<String>, _>("contract_model"),
        "customer_profile_id": r.get::<Option<String>, _>("customer_profile_id"),
        "customer_name": r.get::<Option<String>, _>("customer_name"),
        "customer_code": r.get::<Option<String>, _>("customer_code"),
        "requester_account_id": r.get::<Option<String>, _>("requester_account_id"),
        "rental_type": rtype,
        "type": map_ui_rental_type(&rtype),
        "is_walk_in": r.get::<i64, _>("is_walk_in") != 0,
        "passenger_name": r.get::<String, _>("passenger_name"),
        "guest_phone": r.get::<String, _>("guest_phone"),
        "guest_email": r.get::<String, _>("guest_email"),
        "guest_lang": r.get::<String, _>("guest_lang"),
        "start_date": r.get::<String, _>("start_date"),
        "end_date": r.get::<String, _>("end_date"),
        "start_time": r.get::<String, _>("start_time"),
        "end_time": r.get::<String, _>("end_time"),
        "requested_seats": r.get::<i64, _>("requested_seats"),
        "driver_id": r.get::<Option<String>, _>("driver_id"),
        "vehicle_id": r.get::<Option<String>, _>("vehicle_id"),
        "is_substitute_bu": r.get::<i64, _>("is_substitute_bu") != 0,
        "color_state": r.get::<String, _>("color_state").to_lowercase(),
        "status": r.get::<String, _>("status").to_lowercase(),
        "payment_type": r.get::<String, _>("payment_type").to_lowercase(),
        "cash_amount_vnd": r.get::<i64, _>("cash_amount_vnd"),
        "flight_info": r.get::<String, _>("flight_info"),
        "route_vi": r.get::<String, _>("route_vi"),
        "route_ja": r.get::<String, _>("route_ja"),
        "route_en": r.get::<String, _>("route_en"),
        "maps_url": r.get::<String, _>("maps_url"),
        "mail_sent": r.get::<i64, _>("mail_sent") != 0,
    })))
}

#[derive(Deserialize)]
pub struct UpsertBookingReq {
    pub branch_id: Option<String>,
    pub contract_id: Option<String>,
    pub customer_profile_id: Option<String>,
    pub requester_account_id: Option<String>,
    pub rental_type: Option<String>, // FIXED | SHARED | SPOT | WALKIN
    #[serde(default)]
    pub is_walk_in: bool,
    pub passenger_name: String,
    pub guest_phone: Option<String>,
    pub guest_email: Option<String>,
    pub guest_lang: Option<String>,
    pub start_date: String,
    pub end_date: Option<String>,
    pub start_time: String,
    pub end_time: String,
    pub requested_seats: Option<i64>,
    pub driver_id: Option<String>,
    pub vehicle_id: Option<String>,
    #[serde(default)]
    pub is_substitute_bu: bool,
    pub color_state: Option<String>, // GREEN | YELLOW | KEEP
    #[serde(default)]
    pub save_as_draft: bool,
    pub payment_type: Option<String>, // INVOICE | CASH
    pub cash_amount_vnd: Option<i64>,
    pub flight_info: Option<String>,
    pub route_vi: Option<String>,
    pub maps_url: Option<String>,
}

async fn ensure_trip_chat_room(
    state: &AppState,
    booking_id: &str,
    booking_no: &str,
    passenger_name: &str,
    requester_account_id: Option<&str>,
    driver_id: Option<&str>,
    vehicle_id: Option<&str>,
    is_bu: bool,
) -> Result<(), ApiError> {
    let existing: Option<String> = crate::db::query_scalar(
        "SELECT id FROM chat_rooms WHERE booking_id = ? AND room_type = 'TRIP_GROUP' LIMIT 1",
    )
    .bind(booking_id)
    .fetch_optional(&state.db)
    .await?;

    let drv_name: String = if let Some(did) = driver_id {
        crate::db::query_scalar(
            "SELECT a.full_name FROM driver_profiles d JOIN accounts a ON a.id = d.account_id WHERE d.id = ?",
        )
        .bind(did)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_default()
    } else {
        String::new()
    };

    let plate: String = if let Some(vid) = vehicle_id {
        crate::db::query_scalar("SELECT plate_no FROM vehicles WHERE id = ?")
            .bind(vid)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or_default()
    } else {
        String::new()
    };

    if let Some(rm_id) = existing {
        crate::db::query(
            "UPDATE chat_rooms
             SET customer_account_id = ?, customer_label = ?, driver_id = ?, driver_label = ?, plate_no_label = ?, is_substitute_bu = ?
             WHERE id = ?",
        )
        .bind(requester_account_id)
        .bind(passenger_name)
        .bind(driver_id)
        .bind(&drv_name)
        .bind(&plate)
        .bind(if is_bu { 1 } else { 0 })
        .bind(&rm_id)
        .execute(&state.db)
        .await?;
    } else {
        let rm_id = format!(
            "ROOM-TRIP-{}",
            booking_id.strip_prefix("BK-").unwrap_or(booking_id)
        );
        crate::db::query(
            "INSERT INTO chat_rooms (
                id, room_type, booking_id, customer_account_id, driver_id,
                customer_label, driver_label, booking_no_label, plate_no_label, is_substitute_bu
             ) VALUES (?, 'TRIP_GROUP', ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT (id) DO UPDATE SET
                booking_id = EXCLUDED.booking_id,
                customer_account_id = EXCLUDED.customer_account_id,
                driver_id = EXCLUDED.driver_id,
                customer_label = EXCLUDED.customer_label,
                driver_label = EXCLUDED.driver_label,
                booking_no_label = EXCLUDED.booking_no_label,
                plate_no_label = EXCLUDED.plate_no_label,
                is_substitute_bu = EXCLUDED.is_substitute_bu",
        )
        .bind(&rm_id)
        .bind(booking_id)
        .bind(requester_account_id)
        .bind(driver_id)
        .bind(passenger_name)
        .bind(&drv_name)
        .bind(booking_no)
        .bind(&plate)
        .bind(if is_bu { 1 } else { 0 })
        .execute(&state.db)
        .await?;
    }

    Ok(())
}

/// SCR_WEB_004 — Create new Booking (either Draft `MSG-WEB-S04` or Confirmed `MSG-WEB-S01`)
async fn create_booking(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertBookingReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if !req.save_as_draft && req.passenger_name.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let sd = req.start_date.trim();
    let ed = req.end_date.as_deref().unwrap_or(sd).trim();
    let (sd_dt, ed_dt) = validate_date_range(sd, ed)?;

    let payment_type = match req.payment_type.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
        Some("CASH") => "CASH",
        _ => "INVOICE",
    };
    let cash_amt = req.cash_amount_vnd.unwrap_or(0);
    if !req.save_as_draft && payment_type == "CASH" && cash_amt <= 0 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "cash_amount_vnd must be > 0 for CASH trips",
        ));
    }

    let rtype_norm = match req.rental_type.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
        Some("FIXED") => "FIXED",
        Some("SHARED") => "SHARED",
        Some("WALKIN") => "WALKIN",
        Some("SPOT") => "SPOT",
        _ => if req.is_walk_in { "WALKIN" } else { "SPOT" },
    };

    if let Some(ref cid) = req.contract_id {
        if !cid.trim().is_empty() {
            let ct = crate::db::query("SELECT start_date, end_date, operating_weekdays_csv FROM contracts WHERE id = ?")
                .bind(cid)
                .fetch_optional(&state.db)
                .await?
                .ok_or_else(|| ApiError::not_found("Contract not found"))?;
            let c_start: String = ct.get("start_date");
            let c_end: String = ct.get("end_date");
            let wdays: String = ct.get("operating_weekdays_csv");
            let chk_wdays = if rtype_norm == "FIXED" { Some(wdays.as_str()) } else { None };
            validate_within_contract(sd_dt, &c_start, &c_end, chk_wdays)?;
            validate_within_contract(ed_dt, &c_start, &c_end, chk_wdays)?;
        }
    }

    let vid = req.vehicle_id.as_deref().filter(|s| !s.trim().is_empty());
    let did = req.driver_id.as_deref().filter(|s| !s.trim().is_empty());
    let req_acc = if req.is_walk_in {
        None
    } else {
        req.requester_account_id
            .as_deref()
            .filter(|s| !s.trim().is_empty())
    };

    let (status, color_state, msg_code) = if req.save_as_draft {
        ("DRAFT", "YELLOW", "MSG-WEB-S04")
    } else {
        check_dispatch_conflicts(
            &state.db,
            vid,
            did,
            sd,
            ed,
            &req.start_time,
            &req.end_time,
            None,
        )
        .await?;
        let def_color = if vid.is_some() && did.is_some() {
            "GREEN"
        } else {
            "YELLOW"
        };
        let col = match req.color_state.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
            Some("GREEN") => "GREEN",
            Some("YELLOW") => "YELLOW",
            Some("KEEP") => "KEEP",
            _ => def_color,
        };
        ("CONFIRMED", col, "MSG-WEB-S01")
    };

    let prefix = if rtype_norm == "FIXED" && req.contract_id.is_some() {
        "CT"
    } else {
        "BK"
    };
    let booking_no = next_booking_no(&state.db, prefix, sd).await?;
    let id = format!("BK-{}", Uuid::new_v4());
    let branch_id = resolve_branch_id(&state.db, req.branch_id.as_deref()).await?;
    let rtype = rtype_norm;
    let route = req.route_vi.as_deref().unwrap_or("");
    let glang = match req.guest_lang.as_deref().map(|s| s.trim().to_lowercase()).as_deref() {
        Some("ja") => "ja",
        Some("en") => "en",
        _ => "vi",
    };

    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats,
            driver_id, vehicle_id, is_substitute_bu, color_state, status, trip_step,
            payment_type, cash_amount_vnd, flight_info, route_vi, route_ja, route_en, maps_url
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'WAITING', ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&booking_no)
    .bind(&branch_id)
    .bind(req.contract_id.as_deref().filter(|s| !s.is_empty()))
    .bind(req.customer_profile_id.as_deref().filter(|s| !s.is_empty()))
    .bind(req_acc)
    .bind(rtype)
    .bind(if req.is_walk_in { 1 } else { 0 })
    .bind(req.passenger_name.trim())
    .bind(req.guest_phone.as_deref().unwrap_or(""))
    .bind(req.guest_email.as_deref().unwrap_or(""))
    .bind(glang)
    .bind(sd)
    .bind(ed)
    .bind(req.start_time.trim())
    .bind(req.end_time.trim())
    .bind(req.requested_seats.unwrap_or(7))
    .bind(did)
    .bind(vid)
    .bind(if req.is_substitute_bu { 1 } else { 0 })
    .bind(color_state)
    .bind(status)
    .bind(payment_type)
    .bind(cash_amt)
    .bind(req.flight_info.as_deref().unwrap_or(""))
    .bind(route)
    .bind(route)
    .bind(route)
    .bind(req.maps_url.as_deref().unwrap_or(""))
    .execute(&state.db)
    .await?;

    if status == "CONFIRMED" {
        ensure_trip_chat_room(
            &state,
            &id,
            &booking_no,
            req.passenger_name.trim(),
            req_acc,
            did,
            vid,
            req.is_substitute_bu,
        )
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });

    Ok(api_ok_msg(
        msg_code,
        serde_json::json!({
            "id": id,
            "booking_no": booking_no,
            "status": status
        }),
    ))
}

/// SCR_WEB_004 — Update booking or promote DRAFT -> CONFIRMED (preserving exact booking_no!)
async fn update_booking(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpsertBookingReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let existing = crate::db::query(
        "SELECT booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, status, is_substitute_bu, route_vi, route_ja, route_en, guest_lang
         FROM bookings WHERE id = ?",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Booking not found"))?;

    let booking_no: String = existing.get("booking_no");
    let orig_branch_id: String = existing.get("branch_id");
    let orig_contract_id: Option<String> = existing.get("contract_id");
    let orig_customer_id: Option<String> = existing.get("customer_profile_id");
    let orig_req_acc_id: Option<String> = existing.get("requester_account_id");
    let orig_rental_type: String = existing.get("rental_type");
    let orig_status: String = existing.get("status");
    let orig_is_bu: bool = existing.get::<i64, _>("is_substitute_bu") != 0;
    let orig_route_vi: String = existing.get("route_vi");
    let orig_route_ja: String = existing.get("route_ja");
    let orig_route_en: String = existing.get("route_en");
    let orig_guest_lang: String = existing.get("guest_lang");

    let eff_contract_id = if req.is_walk_in {
        None
    } else if orig_contract_id.is_some() {
        orig_contract_id
    } else {
        req.contract_id.filter(|s| !s.is_empty())
    };
    let eff_customer_id = if req.is_walk_in {
        None
    } else if eff_contract_id.is_some() && orig_customer_id.is_some() {
        orig_customer_id.clone()
    } else {
        req.customer_profile_id.filter(|s| !s.is_empty())
    };
    let eff_req_acc_id = if req.is_walk_in {
        None
    } else if let Some(raw_acc) = req.requester_account_id {
        if raw_acc.trim().is_empty() {
            None
        } else {
            Some(raw_acc)
        }
    } else if eff_customer_id == orig_customer_id {
        orig_req_acc_id
    } else {
        None
    };
    let eff_branch_id = if let Some(ref b_raw) = req.branch_id {
        if !b_raw.trim().is_empty() {
            resolve_branch_id(&state.db, Some(b_raw)).await?
        } else {
            orig_branch_id
        }
    } else {
        orig_branch_id
    };

    let eff_rental_type = if req.is_walk_in {
        "WALKIN"
    } else {
        match req.rental_type.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
            Some("FIXED") => "FIXED",
            Some("SHARED") => "SHARED",
            Some("SPOT") => "SPOT",
            Some("WALKIN") => "WALKIN",
            _ => orig_rental_type.as_str(),
        }
    };

    let sd = req.start_date.trim();
    let ed = req.end_date.as_deref().unwrap_or(sd).trim();
    let (sd_dt, ed_dt) = validate_date_range(sd, ed)?;

    if let Some(ref cid) = eff_contract_id {
        let ct = crate::db::query("SELECT start_date, end_date, operating_weekdays_csv FROM contracts WHERE id = ?")
            .bind(cid)
            .fetch_optional(&state.db)
            .await?
            .ok_or_else(|| ApiError::not_found("Contract not found"))?;
        let c_start: String = ct.get("start_date");
        let c_end: String = ct.get("end_date");
        let wdays: String = ct.get("operating_weekdays_csv");
        let chk_wdays = if eff_rental_type == "FIXED" { Some(wdays.as_str()) } else { None };
        validate_within_contract(sd_dt, &c_start, &c_end, chk_wdays)?;
        validate_within_contract(ed_dt, &c_start, &c_end, chk_wdays)?;
    }

    let vid = req.vehicle_id.as_deref().filter(|s| !s.trim().is_empty());
    let did = req.driver_id.as_deref().filter(|s| !s.trim().is_empty());
    let eff_is_bu = req.is_substitute_bu || (orig_is_bu && orig_status == "SUB_ASSIGNED");

    let (status, color_state, msg_code) = if req.save_as_draft {
        ("DRAFT", "YELLOW", "MSG-WEB-S04")
    } else {
        check_dispatch_conflicts(
            &state.db,
            vid,
            did,
            sd,
            ed,
            &req.start_time,
            &req.end_time,
            Some(&id),
        )
        .await?;
        let def_color = if vid.is_some() && did.is_some() {
            "GREEN"
        } else {
            "YELLOW"
        };
        let col = match req.color_state.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
            Some("GREEN") => "GREEN",
            Some("YELLOW") => "YELLOW",
            Some("KEEP") => "KEEP",
            _ => def_color,
        };
        let st = match orig_status.as_str() {
            "PENDING_CORP" => "PENDING_CORP",
            "COMPLETED" => "COMPLETED",
            "IN_PROGRESS" => "IN_PROGRESS",
            _ => if eff_is_bu { "SUB_ASSIGNED" } else { "CONFIRMED" },
        };
        (st, col, "MSG-WEB-S01")
    };

    let route_vi = req.route_vi.as_deref().unwrap_or(&orig_route_vi);
    let (route_ja, route_en) = if route_vi == orig_route_vi {
        (orig_route_ja.as_str(), orig_route_en.as_str())
    } else {
        (route_vi, route_vi)
    };
    let payment_type = match req.payment_type.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
        Some("CASH") => "CASH",
        _ => "INVOICE",
    };
    let eff_guest_lang = match req.guest_lang.as_deref().map(|s| s.trim().to_lowercase()).as_deref() {
        Some("ja") => "ja",
        Some("en") => "en",
        Some("vi") => "vi",
        _ => orig_guest_lang.as_str(),
    };

    crate::db::query(
        "UPDATE bookings
         SET branch_id = ?, contract_id = ?, customer_profile_id = ?, requester_account_id = ?,
             rental_type = ?, is_walk_in = ?, guest_phone = COALESCE(?, guest_phone), guest_email = COALESCE(?, guest_email),
             guest_lang = ?, passenger_name = ?,
             start_date = ?, end_date = ?, start_time = ?, end_time = ?,
             requested_seats = ?, driver_id = ?, vehicle_id = ?,
             is_substitute_bu = ?, color_state = ?, status = ?,
             payment_type = ?, cash_amount_vnd = ?, flight_info = ?,
             route_vi = ?, route_ja = ?, route_en = ?, maps_url = ?
         WHERE id = ?",
    )
    .bind(&eff_branch_id)
    .bind(&eff_contract_id)
    .bind(&eff_customer_id)
    .bind(&eff_req_acc_id)
    .bind(eff_rental_type)
    .bind(if req.is_walk_in { 1 } else { 0 })
    .bind(req.guest_phone.as_deref())
    .bind(req.guest_email.as_deref())
    .bind(eff_guest_lang)
    .bind(req.passenger_name.trim())
    .bind(sd)
    .bind(ed)
    .bind(req.start_time.trim())
    .bind(req.end_time.trim())
    .bind(req.requested_seats.unwrap_or(7))
    .bind(did)
    .bind(vid)
    .bind(if eff_is_bu { 1 } else { 0 })
    .bind(color_state)
    .bind(status)
    .bind(payment_type)
    .bind(req.cash_amount_vnd.unwrap_or(0))
    .bind(req.flight_info.as_deref().unwrap_or(""))
    .bind(route_vi)
    .bind(route_ja)
    .bind(route_en)
    .bind(req.maps_url.as_deref().unwrap_or(""))
    .bind(&id)
    .execute(&state.db)
    .await?;

    if matches!(status, "CONFIRMED" | "SUB_ASSIGNED") {
        ensure_trip_chat_room(
            &state,
            &id,
            &booking_no,
            req.passenger_name.trim(),
            eff_req_acc_id.as_deref(),
            did,
            vid,
            eff_is_bu,
        )
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });

    Ok(api_ok_msg(
        msg_code,
        serde_json::json!({
            "id": id,
            "booking_no": booking_no,
            "status": status
        }),
    ))
}

async fn cancel_booking(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let cur_status: Option<String> =
        crate::db::query_scalar("SELECT status FROM bookings WHERE id = ?")
            .bind(&id)
            .fetch_optional(&state.db)
            .await?;
    if cur_status.as_deref() == Some("DRAFT") {
        crate::db::query("DELETE FROM bookings WHERE id = ?")
            .bind(&id)
            .execute(&state.db)
            .await?;
    } else {
        crate::db::query("UPDATE bookings SET status = 'CANCELLED' WHERE id = ?")
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "id": id, "status": "CANCELLED" }),
    ))
}

#[derive(Deserialize)]
pub struct CustomerBookingReq {
    pub contract_id: Option<String>,
    pub passenger_name: Option<String>,
    pub start_date: String,
    pub end_date: Option<String>,
    pub start_time: String,
    pub end_time: String,
    pub requested_seats: Option<i64>,
    pub flight_info: Option<String>,
    pub route_vi: String,
    pub purpose: Option<String>,
}

/// SCR_CUS_006 — Unified Customer Booking Request Form:
/// R04 -> `PENDING_CORP` (`MSG-CUS-S02`); R03 / R05 -> `DRAFT` + Web Notification (`MSG-CUS-S01`)
async fn customer_request_booking(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<CustomerBookingReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_customer()?;
    if req.route_vi.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let sd = req.start_date.trim();
    let ed = req.end_date.as_deref().unwrap_or(sd).trim();
    let (sd_dt, ed_dt) = validate_date_range(sd, ed)?;

    let acc = crate::db::query(
        "SELECT full_name, phone, email, ui_lang, customer_profile_id FROM accounts WHERE id = ?",
    )
    .bind(&auth.0.sub)
    .fetch_one(&state.db)
    .await?;

    let fname: String = acc.get("full_name");
    let phone: String = acc.get("phone");
    let email: String = acc.get("email");
    let lang: String = acc.get("ui_lang");
    let cprof: Option<String> = acc.get("customer_profile_id");

    if let Some(ref cid) = req.contract_id {
        if !cid.is_empty() {
            let ct = crate::db::query("SELECT customer_profile_id, start_date, end_date FROM contracts WHERE id = ?")
                .bind(cid)
                .fetch_optional(&state.db)
                .await?
                .ok_or_else(|| ApiError::not_found("Contract not found"))?;
            let ct_cprof: String = ct.get("customer_profile_id");
            if cprof.as_deref() != Some(ct_cprof.as_str()) {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
            let cs: String = ct.get("start_date");
            let ce: String = ct.get("end_date");
            validate_within_contract(sd_dt, &cs, &ce, None)?;
            validate_within_contract(ed_dt, &cs, &ce, None)?;
        }
    }
    let passenger = req
        .passenger_name
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&fname);

    let booking_no = next_booking_no(&state.db, "BK", sd).await?;
    let id = format!("BK-{}", Uuid::new_v4());
    let branch_id = resolve_branch_id(&state.db, None).await?;
    let is_r04 = auth.0.role == "R04";
    let status = if is_r04 { "PENDING_CORP" } else { "DRAFT" };
    let rtype = if auth.0.role == "R05" {
        "SPOT"
    } else {
        "SHARED"
    };

    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            purpose, start_date, end_date, start_time, end_time, requested_seats,
            color_state, status, trip_step, payment_type, flight_info, route_vi, route_ja, route_en, from_customer_request
         ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'YELLOW', ?, 'WAITING', 'INVOICE', ?, ?, ?, ?, 1)",
    )
    .bind(&id)
    .bind(&booking_no)
    .bind(&branch_id)
    .bind(req.contract_id.as_deref().filter(|s| !s.is_empty()))
    .bind(&cprof)
    .bind(&auth.0.sub)
    .bind(rtype)
    .bind(passenger)
    .bind(&phone)
    .bind(&email)
    .bind(&lang)
    .bind(req.purpose.as_deref().unwrap_or(""))
    .bind(sd)
    .bind(ed)
    .bind(req.start_time.trim())
    .bind(req.end_time.trim())
    .bind(req.requested_seats.unwrap_or(7))
    .bind(status)
    .bind(req.flight_info.as_deref().unwrap_or(""))
    .bind(req.route_vi.trim())
    .bind(req.route_vi.trim())
    .bind(req.route_vi.trim())
    .execute(&state.db)
    .await?;

    if !is_r04 {
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!("Yêu cầu đặt xe mới chờ xếp xe ({})", booking_no);
        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'NEW_BOOKING', ?, ?, ?, ?, ?, ?, '/dispatch?view=draft', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("新規配車リクエスト（{}）", booking_no))
        .bind(format!("New booking request ({})", booking_no))
        .bind(format!("{} — {} ({})", passenger, sd, req.route_vi.trim()))
        .bind(format!("{} — {}", passenger, sd))
        .bind(format!("{} — {}", passenger, sd))
        .bind(format!("CUS_REQ:{}", id))
        .execute(&state.db)
        .await?;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "NEW_BOOKING".to_string(),
            title_vi,
        });
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });

    let msg_code = if is_r04 { "MSG-CUS-S02" } else { "MSG-CUS-S01" };
    Ok(api_ok_msg(
        msg_code,
        serde_json::json!({
            "id": id,
            "booking_no": booking_no,
            "status": status
        }),
    ))
}

/// SCR_WEB_004 `[M]` — Dispatches single-language confirmation email & sets `mail_sent = 1`
async fn send_confirmation_email(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let row = crate::db::query(
        "SELECT b.*, a.email AS req_email, a.ui_lang AS req_lang,
                cp.email AS profile_email,
                v.plate_no, v.model_name, da.full_name AS driver_name, da.phone AS driver_phone
         FROM bookings b
         LEFT JOIN accounts a ON a.id = b.requester_account_id
         LEFT JOIN customer_profiles cp ON cp.id = b.customer_profile_id
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE b.id = ?",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Booking not found"))?;

    let mut fallback_acct_email = String::new();
    let mut fallback_acct_lang = String::new();
    if let Some(cp_id) = row
        .get::<Option<String>, _>("customer_profile_id")
        .filter(|s| !s.trim().is_empty())
    {
        if let Some(acc_row) = crate::db::query(
            "SELECT email, ui_lang FROM accounts
             WHERE customer_profile_id = ? AND TRIM(email) != '' AND status = 'ACTIVE'
             ORDER BY role ASC LIMIT 1",
        )
        .bind(&cp_id)
        .fetch_optional(&state.db)
        .await?
        {
            fallback_acct_email = acc_row.get("email");
            fallback_acct_lang = acc_row.get("ui_lang");
        }
    }

    let email = row
        .get::<Option<String>, _>("req_email")
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            let g: String = row.get("guest_email");
            if g.trim().is_empty() { None } else { Some(g) }
        })
        .or_else(|| {
            row.get::<Option<String>, _>("profile_email")
                .filter(|s| !s.trim().is_empty())
        })
        .unwrap_or(fallback_acct_email);
    if email.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E04"));
    }

    let lang = row
        .get::<Option<String>, _>("req_lang")
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            if fallback_acct_lang.trim().is_empty() {
                None
            } else {
                Some(fallback_acct_lang)
            }
        })
        .unwrap_or_else(|| row.get("guest_lang"));
    let rtype: String = row.get("rental_type");
    let is_bu = row.get::<i64, _>("is_substitute_bu") != 0;
    let template_id = if rtype == "FIXED" && is_bu {
        "EML_DISP_002"
    } else {
        "EML_DISP_001"
    };

    let bno: String = row.get("booking_no");
    let pname: String = row.get("passenger_name");
    let sdate: String = row.get("start_date");
    let time_slot = format!(
        "{} - {}",
        row.get::<String, _>("start_time"),
        row.get::<String, _>("end_time")
    );
    let veh_info = format!(
        "{} ({})",
        row.get::<Option<String>, _>("plate_no").unwrap_or_default(),
        row.get::<Option<String>, _>("model_name").unwrap_or_default()
    );
    let dname = row.get::<Option<String>, _>("driver_name").unwrap_or_default();
    let dphone = row.get::<Option<String>, _>("driver_phone").unwrap_or_default();
    let route: String = row.get("route_vi");

    let rendered = send_and_log_email(
        &state.db,
        template_id,
        &email,
        &lang,
        &id,
        &[
            ("passenger_name", &pname),
            ("booking_no", &bno),
            ("start_date", &sdate),
            ("time_slot", &time_slot),
            ("vehicle_info", &veh_info),
            ("driver_name", &dname),
            ("driver_phone", &dphone),
            ("route", &route),
        ],
    )
    .await?;

    if rendered.delivery_status == "FAILED_SMTP" {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E04",
            &rendered.delivery_error,
        ));
    }

    crate::db::query("UPDATE bookings SET mail_sent = 1, color_state = 'GREEN' WHERE id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-WEB-S02",
        serde_json::json!({
            "booking_id": id,
            "template_id": rendered.template_id,
            "lang": rendered.lang,
            "recipient": email,
            "delivery_status": rendered.delivery_status,
            "mail_sent": true
        }),
    ))
}

async fn remind_substitute(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_customer()?;
    let bk = crate::db::query(
        "SELECT booking_no, passenger_name, start_date, start_time, end_time, customer_profile_id, requester_account_id
         FROM bookings WHERE id = ?",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Booking not found"))?;

    let bk_cprof: Option<String> = bk.get("customer_profile_id");
    let bk_req_acc: Option<String> = bk.get("requester_account_id");
    let owns = bk_req_acc.as_deref() == Some(auth.0.sub.as_str())
        || (auth.0.customer_profile_id.is_some() && bk_cprof == auth.0.customer_profile_id);
    if !owns {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }

    let bno: String = bk.get("booking_no");
    let pax: String = bk.get("passenger_name");
    let sdate: String = bk.get("start_date");
    let stime: String = bk.get("start_time");
    let etime: String = bk.get("end_time");
    let now_hhmm = chrono::Utc::now().format("%H:%M").to_string();

    let sr_id = format!("SR-{}", Uuid::new_v4());
    crate::db::query(
        "INSERT INTO sub_reminders (id, booking_id, booking_no, passenger, service_date, start_time, end_time, sent_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&sr_id)
    .bind(&id)
    .bind(&bno)
    .bind(&pax)
    .bind(&sdate)
    .bind(&stime)
    .bind(&etime)
    .bind(&now_hhmm)
    .execute(&state.db)
    .await?;

    let ntf_id = format!("NTF-{}", Uuid::new_v4());
    let title_vi = format!("Khách nhắc bố trí xe thay thế BU ({})", bno);
    crate::db::query(
        "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route)
         VALUES (?, 'SUB_REMINDER', ?, ?, ?, 'Khách hàng gửi nhắc nhở trên App.', '顧客アプリより代車手配リマインド。', 'Customer sent BU reminder from App.', '/dispatch')",
    )
    .bind(&ntf_id)
    .bind(&title_vi)
    .bind(format!("代車（BU）手配リマインド（{}）", bno))
    .bind(format!("Substitute (BU) reminder ({})", bno))
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::NotificationCreated {
        notif_type: "SUB_REMINDER".to_string(),
        title_vi: title_vi.clone(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "subReminders".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-CUS-S04",
        serde_json::json!({ "booking_id": id, "notification_id": ntf_id }),
    ))
}

async fn list_monthly_off(
    State(state): State<AppState>,
    _auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<serde_json::Value>>>, ApiError> {
    let rows = crate::db::query(
        "SELECT m.*, v.plate_no, v.model_name
         FROM monthly_off_schedules m
         JOIN vehicles v ON v.id = m.vehicle_id
         ORDER BY m.off_date ASC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "contract_id": r.get::<Option<String>, _>("contract_id"),
            "vehicle_id": r.get::<String, _>("vehicle_id"),
            "driver_id": r.get::<Option<String>, _>("driver_id"),
            "plate_no": r.get::<String, _>("plate_no"),
            "model_name": r.get::<String, _>("model_name"),
            "off_date": r.get::<String, _>("off_date"),
            "note_vi": r.get::<String, _>("note_vi"),
        })
    })
    .collect();

    Ok(api_ok(rows))
}

#[derive(Deserialize)]
pub struct ReportMonthlyOffReq {
    pub contract_id: Option<String>,
    pub vehicle_id: Option<String>,
    pub off_date: String,
    pub note_vi: Option<String>,
}

/// SCR_CUS_005 & SCR_WEB_004 — Reports Monthly-Off date, releasing vehicle into Available Pool (`BR-POOL-01`)
async fn report_monthly_off(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<ReportMonthlyOffReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if auth.0.role != "R01" {
        auth.require_customer()?;
    }
    let off_dt = parse_date(&req.off_date)?;

    let (eff_vid, eff_did, eff_cid) = if let Some(ref cid) = req.contract_id {
        if !cid.trim().is_empty() {
            let ct = crate::db::query(
                "SELECT customer_profile_id, start_date, end_date, operating_weekdays_csv, paired_vehicle_id, paired_driver_id
                 FROM contracts WHERE id = ?",
            )
            .bind(cid)
            .fetch_optional(&state.db)
            .await?
            .ok_or_else(|| ApiError::not_found("Contract not found"))?;

            if auth.0.role != "R01" {
                let ct_cprof: String = ct.get("customer_profile_id");
                if auth.0.customer_profile_id.as_deref() != Some(ct_cprof.as_str()) {
                    return Err(ApiError::forbidden("MSG-AUTH-E99"));
                }
            }

            let cs: String = ct.get("start_date");
            let ce: String = ct.get("end_date");
            let wdays: String = ct.get("operating_weekdays_csv");
            // Admin on Web can mark off any day within contract range; customer enforces weekdays
            let check_wdays = if auth.0.role == "R01" {
                None
            } else {
                Some(wdays.as_str())
            };
            validate_within_contract(off_dt, &cs, &ce, check_wdays)?;

            let vid = req
                .vehicle_id
                .clone()
                .filter(|s| !s.trim().is_empty())
                .or_else(|| ct.get("paired_vehicle_id"))
                .ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?;
            let did: Option<String> = ct.get("paired_driver_id");
            (vid, did, Some(cid.clone()))
        } else {
            let vid = req
                .vehicle_id
                .clone()
                .filter(|s| !s.trim().is_empty())
                .ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?;
            (vid, None, None)
        }
    } else {
        let vid = req
            .vehicle_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?;
        (vid, None, None)
    };

    let plate: String = crate::db::query_scalar("SELECT plate_no FROM vehicles WHERE id = ?")
        .bind(&eff_vid)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_else(|| eff_vid.clone());

    let id = format!("MOFF-{}", Uuid::new_v4());
    let note = req
        .note_vi
        .as_deref()
        .unwrap_or("Báo nghỉ xe tháng — mở vào Quỹ xe trống");

    crate::db::query(
        "INSERT INTO monthly_off_schedules (
            id, contract_id, vehicle_id, driver_id, off_date, reported_by_account_id, note_vi, note_ja, note_en
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (vehicle_id, off_date) DO UPDATE SET
            contract_id = EXCLUDED.contract_id,
            driver_id = EXCLUDED.driver_id,
            reported_by_account_id = EXCLUDED.reported_by_account_id,
            note_vi = EXCLUDED.note_vi,
            note_ja = EXCLUDED.note_ja,
            note_en = EXCLUDED.note_en",
    )
    .bind(&id)
    .bind(&eff_cid)
    .bind(&eff_vid)
    .bind(&eff_did)
    .bind(req.off_date.trim())
    .bind(&auth.0.sub)
    .bind(note)
    .bind(note)
    .bind(note)
    .execute(&state.db)
    .await?;

    if req.off_date.trim() >= state.demo_today.as_str() {
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!("Xe tháng báo nghỉ {} ({})", req.off_date.trim(), plate);
        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'MONTHLY_OFF', ?, ?, ?, ?, ?, ?, '/dispatch?view=avail', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("月極車両運休 {}（{}）", req.off_date.trim(), plate))
        .bind(format!("Monthly-off {} ({})", req.off_date.trim(), plate))
        .bind(note)
        .bind(note)
        .bind(note)
        .bind(format!("MOFF:{}:{}", eff_vid, req.off_date.trim()))
        .execute(&state.db)
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "monthlyOffPool".to_string(),
    });

    let msg_code = if auth.0.role == "R01" {
        "MSG-WEB-S09"
    } else {
        "MSG-CUS-S03"
    };
    Ok(api_ok_msg(
        msg_code,
        serde_json::json!({
            "id": id,
            "vehicle_id": eff_vid,
            "plate_no": plate,
            "off_date": req.off_date.trim()
        }),
    ))
}

async fn cancel_monthly_off(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if auth.0.role != "R01" {
        auth.require_customer()?;
        let row = crate::db::query(
            "SELECT m.reported_by_account_id, ct.customer_profile_id
             FROM monthly_off_schedules m
             LEFT JOIN contracts ct ON ct.id = m.contract_id
             WHERE m.id = ?",
        )
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Monthly-off schedule not found"))?;

        let reporter: Option<String> = row.get("reported_by_account_id");
        let cprof: Option<String> = row.get("customer_profile_id");
        let owns = reporter.as_deref() == Some(auth.0.sub.as_str())
            || (auth.0.customer_profile_id.is_some() && cprof == auth.0.customer_profile_id);
        if !owns {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
    }
    crate::db::query("DELETE FROM monthly_off_schedules WHERE id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "monthlyOffPool".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-WEB-S09",
        serde_json::json!({ "deleted": id }),
    ))
}

/// SCR_CUS_005 — Customer Live GPS & Monthly Schedule
async fn get_customer_live_schedule(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_customer()?;
    let cprof = auth.0.customer_profile_id.clone().unwrap_or_default();

    let trips = crate::db::query(
        "SELECT b.id, b.booking_no, b.start_date, b.start_time, b.end_time, b.status, b.trip_step,
                b.route_vi, b.is_substitute_bu, v.plate_no, v.model_name, v.gps_lat, v.gps_lng,
                da.full_name AS driver_name, da.phone AS driver_phone
         FROM bookings b
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE b.customer_profile_id = ?
         ORDER BY b.start_date DESC, b.start_time ASC",
    )
    .bind(&cprof)
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "booking_no": r.get::<String, _>("booking_no"),
            "start_date": r.get::<String, _>("start_date"),
            "start_time": r.get::<String, _>("start_time"),
            "end_time": r.get::<String, _>("end_time"),
            "status": r.get::<String, _>("status"),
            "trip_step": r.get::<String, _>("trip_step"),
            "route_vi": r.get::<String, _>("route_vi"),
            "is_substitute_bu": r.get::<i64, _>("is_substitute_bu") != 0,
            "plate_no": r.get::<Option<String>, _>("plate_no"),
            "model_name": r.get::<Option<String>, _>("model_name"),
            "gps_lat": r.get::<Option<f64>, _>("gps_lat"),
            "gps_lng": r.get::<Option<f64>, _>("gps_lng"),
            "driver_name": r.get::<Option<String>, _>("driver_name"),
            "driver_phone": r.get::<Option<String>, _>("driver_phone"),
        })
    })
    .collect::<Vec<_>>();

    let monthly_offs = crate::db::query(
        "SELECT m.id, m.off_date, m.vehicle_id, m.note_vi
         FROM monthly_off_schedules m
         JOIN contracts c ON c.id = m.contract_id
         WHERE c.customer_profile_id = ?
         ORDER BY m.off_date ASC",
    )
    .bind(&cprof)
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "off_date": r.get::<String, _>("off_date"),
            "vehicle_id": r.get::<String, _>("vehicle_id"),
            "note_vi": r.get::<String, _>("note_vi"),
        })
    })
    .collect::<Vec<_>>();

    Ok(api_ok(serde_json::json!({
        "trips": trips,
        "monthly_off_dates": monthly_offs
    })))
}

#[derive(Deserialize)]
pub struct DriverTodayQuery {
    pub date: Option<String>,
}

/// SCR_DRV_004 — Driver Today's Shifts & Multi-leg `+` Trips with Customer Driver Notes
async fn get_driver_today_trips(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DriverTodayQuery>,
) -> Result<Json<SuccessEnvelope<Vec<BookingDto>>>, ApiError> {
    let driver_id = auth.require_driver()?.to_string();
    let date = q.date.unwrap_or_else(|| state.demo_today.clone());
    let all = query_bookings_for_date(&state, &date, None).await?;
    let mine: Vec<BookingDto> = all
        .into_iter()
        .filter(|b| b.driver_id.as_deref() == Some(driver_id.as_str()) && !b.is_monthly_off)
        .collect();
    Ok(api_ok(mine))
}

#[derive(Deserialize)]
pub struct AdvanceStepReq {
    pub next_step: String, // PICKUP | ONBOARD | DONE
    pub gps_service_km: Option<f64>,
}

fn step_order(step: &str) -> i32 {
    match step.trim().to_uppercase().as_str() {
        "WAITING" => 0,
        "PICKUP" => 1,
        "ONBOARD" => 2,
        "DONE" => 3,
        _ => -1,
    }
}

/// SCR_DRV_004 & BR-KM-01 — Strictly 1-Way 3-Step Trip Progression (`WAITING -> PICKUP -> ONBOARD -> DONE`)
/// Reaching `DONE` stops service GPS measurement and auto-syncs `daily_mileage_settlements`!
async fn advance_driver_trip_step(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(booking_id): Path<String>,
    Json(req): Json<AdvanceStepReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let driver_id = auth.require_driver()?.to_string();

    let row = crate::db::query(
        "SELECT trip_step, driver_id, vehicle_id, contract_id, customer_profile_id, start_date, gps_service_km
         FROM bookings WHERE id = ?",
    )
    .bind(&booking_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Trip not found"))?;

    let assigned_drv: Option<String> = row.get("driver_id");
    if assigned_drv.as_deref() != Some(driver_id.as_str()) {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }

    let cur_step: String = row.get("trip_step");
    let target_step = req.next_step.trim().to_uppercase();
    let cur_ord = step_order(&cur_step);
    let next_ord = step_order(&target_step);

    if next_ord != cur_ord + 1 {
        return Err(ApiError::bad_request("MSG-DRV-E01"));
    }

    let km_val = req
        .gps_service_km
        .unwrap_or_else(|| row.get::<f64, _>("gps_service_km"));

    crate::db::query("UPDATE bookings SET trip_step = ?, gps_service_km = ? WHERE id = ?")
        .bind(&target_step)
        .bind(km_val)
        .bind(&booking_id)
        .execute(&state.db)
        .await?;

    let mut msg_code = "MSG-DRV-S01";
    let mut daily_total_km = km_val;
    let mut excess_km = 0.0_f64;

    if target_step == "DONE" {
        if let Some(vid) = row.get::<Option<String>, _>("vehicle_id") {
            let sdate: String = row.get("start_date");
            let cid: Option<String> = row.get("contract_id");
            let cprof: Option<String> = row.get("customer_profile_id");

            let sum_km: f64 = crate::db::query_scalar(
                "SELECT CAST(COALESCE(SUM(gps_service_km), 0.0) AS DOUBLE PRECISION) FROM bookings
                 WHERE vehicle_id = ? AND start_date = ? AND status IN ('CONFIRMED', 'SUB_ASSIGNED')",
            )
            .bind(&vid)
            .bind(&sdate)
            .fetch_one(&state.db)
            .await?;
            daily_total_km = sum_km;

            let (daily_limit, over_rate) = if let Some(ref c_id) = cid {
                crate::db::query_as::<_, (i64, i64)>(
                    "SELECT daily_km_limit, excess_km_rate_vnd FROM contracts WHERE id = ?",
                )
                .bind(c_id)
                .fetch_optional(&state.db)
                .await?
                .unwrap_or((100, 12000))
            } else {
                (100, 12000)
            };

            excess_km = (sum_km - daily_limit as f64).max(0.0);
            let excess_fee = (excess_km * over_rate as f64).round() as i64;
            if excess_km > 0.0 {
                msg_code = "MSG-DRV-W01";
            }

            let mil_id = format!("MIL-{}", Uuid::new_v4());
            crate::db::query(
                "INSERT INTO daily_mileage_settlements (
                    id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id,
                    gps_km, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled
                 ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
                 ON CONFLICT(service_date, vehicle_id) DO UPDATE SET
                    gps_km = excluded.gps_km,
                    excess_km = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN excluded.excess_km ELSE daily_mileage_settlements.excess_km END,
                    excess_fee_vnd = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN excluded.excess_fee_vnd ELSE daily_mileage_settlements.excess_fee_vnd END",
            )
            .bind(&mil_id)
            .bind(&sdate)
            .bind(&vid)
            .bind(&driver_id)
            .bind(&cid)
            .bind(&cprof)
            .bind(sum_km)
            .bind(daily_limit)
            .bind(over_rate)
            .bind(excess_km)
            .bind(excess_fee)
            .execute(&state.db)
            .await?;
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });

    Ok(api_ok_msg(
        msg_code,
        serde_json::json!({
            "booking_id": booking_id,
            "trip_step": target_step,
            "daily_total_gps_km": daily_total_km,
            "excess_km": excess_km
        }),
    ))
}

#[derive(Deserialize)]
pub struct GpsTelemetryReq {
    pub vehicle_id: String,
    pub lat: f64,
    pub lng: f64,
    pub speed_kmh: Option<f64>,
}

async fn push_driver_gps(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<GpsTelemetryReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let _ = auth.require_driver()?;
    let spd = req.speed_kmh.unwrap_or(0.0);

    crate::db::query("UPDATE vehicles SET gps_lat = ?, gps_lng = ?, gps_speed_kmh = ? WHERE id = ?")
        .bind(req.lat)
        .bind(req.lng)
        .bind(spd)
        .bind(&req.vehicle_id)
        .execute(&state.db)
        .await?;

    let plate: String = crate::db::query_scalar("SELECT plate_no FROM vehicles WHERE id = ?")
        .bind(&req.vehicle_id)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_default();

    let _ = state.ws_tx.send(WsEvent::GpsUpdated {
        vehicle_id: req.vehicle_id.clone(),
        plate_no: plate,
        lat: req.lat,
        lng: req.lng,
        speed_kmh: spd,
    });

    Ok(api_ok(serde_json::json!({ "synced": true })))
}

#[derive(Deserialize)]
pub struct DriverVehicleSwapReq {
    pub today_vehicle_id: Option<String>,
}

async fn driver_swap_today_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<DriverVehicleSwapReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let driver_id = auth.require_driver()?.to_string();
    let target_vid = req
        .today_vehicle_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    if let Some(vid) = target_vid {
        let _exists: String = crate::db::query_scalar("SELECT id FROM vehicles WHERE id = ?")
            .bind(vid)
            .fetch_optional(&state.db)
            .await?
            .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;
    }

    crate::db::query("UPDATE driver_profiles SET today_vehicle_id = ? WHERE id = ?")
        .bind(target_vid)
        .bind(&driver_id)
        .execute(&state.db)
        .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "driver_id": driver_id,
            "today_vehicle_id": target_vid
        }),
    ))
}

#[derive(Deserialize)]
pub struct DriverConfirmOdoReq {
    pub vehicle_id: String,
    pub end_odo_km: i64,
}

async fn driver_confirm_odo(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<DriverConfirmOdoReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let _driver_id = auth.require_driver()?;
    let cur_odo: i64 = crate::db::query_scalar("SELECT current_odo_km FROM vehicles WHERE id = ?")
        .bind(req.vehicle_id.trim())
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;

    if req.end_odo_km < cur_odo {
        return Err(ApiError::bad_request("MSG-DRV-E01"));
    }

    crate::db::query("UPDATE vehicles SET current_odo_km = ?, idle_days = 0 WHERE id = ?")
        .bind(req.end_odo_km)
        .bind(req.vehicle_id.trim())
        .execute(&state.db)
        .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "vehicle_id": req.vehicle_id.trim(),
            "current_odo_km": req.end_odo_km
        }),
    ))
}

#[derive(Deserialize)]
pub struct DriverSimulateKmReq {
    pub booking_id: Option<String>,
    pub delta_km: Option<f64>,
}

async fn driver_simulate_km(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<DriverSimulateKmReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let driver_id = auth.require_driver()?.to_string();
    let delta = req.delta_km.unwrap_or(15.0).clamp(0.1, 500.0);

    let bk_row = if let Some(ref bid) = req.booking_id.as_deref().filter(|s| !s.trim().is_empty()) {
        crate::db::query(
            "SELECT id, vehicle_id, contract_id, customer_profile_id, start_date, gps_service_km
             FROM bookings WHERE id = ? AND driver_id = ?",
        )
        .bind(bid)
        .bind(&driver_id)
        .fetch_optional(&state.db)
        .await?
    } else {
        crate::db::query(
            "SELECT id, vehicle_id, contract_id, customer_profile_id, start_date, gps_service_km
             FROM bookings
             WHERE driver_id = ? AND status IN ('CONFIRMED', 'SUB_ASSIGNED')
             ORDER BY CASE WHEN trip_step = 'ONBOARD' THEN 0 WHEN trip_step = 'PICKUP' THEN 1 ELSE 2 END, start_date DESC
             LIMIT 1",
        )
        .bind(&driver_id)
        .fetch_optional(&state.db)
        .await?
    }
    .ok_or_else(|| ApiError::not_found("Active driver trip not found"))?;

    let bid: String = bk_row.get("id");
    let new_trip_km = bk_row.get::<f64, _>("gps_service_km") + delta;
    crate::db::query("UPDATE bookings SET gps_service_km = ? WHERE id = ?")
        .bind(new_trip_km)
        .bind(&bid)
        .execute(&state.db)
        .await?;

    let mut daily_total_km = new_trip_km;
    let mut excess_km = 0.0_f64;

    if let Some(vid) = bk_row.get::<Option<String>, _>("vehicle_id") {
        let sdate: String = bk_row.get("start_date");
        let cid: Option<String> = bk_row.get("contract_id");
        let cprof: Option<String> = bk_row.get("customer_profile_id");

        let sum_km: f64 = crate::db::query_scalar(
            "SELECT CAST(COALESCE(SUM(gps_service_km), 0.0) AS DOUBLE PRECISION) FROM bookings
             WHERE vehicle_id = ? AND start_date = ? AND status IN ('CONFIRMED', 'SUB_ASSIGNED')",
        )
        .bind(&vid)
        .bind(&sdate)
        .fetch_one(&state.db)
        .await?;
        daily_total_km = sum_km;

        let (daily_limit, over_rate) = if let Some(ref c_id) = cid {
            crate::db::query_as::<_, (i64, i64)>(
                "SELECT daily_km_limit, excess_km_rate_vnd FROM contracts WHERE id = ?",
            )
            .bind(c_id)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or((100, 12000))
        } else {
            (100, 12000)
        };

        excess_km = (sum_km - daily_limit as f64).max(0.0);
        let excess_fee = (excess_km * over_rate as f64).round() as i64;
        let mil_id = format!("MIL-{}", Uuid::new_v4());

        crate::db::query(
            "INSERT INTO daily_mileage_settlements (
                id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id,
                gps_km, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled
             ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
             ON CONFLICT(service_date, vehicle_id) DO UPDATE SET
                gps_km = excluded.gps_km,
                excess_km = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN excluded.excess_km ELSE daily_mileage_settlements.excess_km END,
                excess_fee_vnd = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN excluded.excess_fee_vnd ELSE daily_mileage_settlements.excess_fee_vnd END",
        )
        .bind(&mil_id)
        .bind(&sdate)
        .bind(&vid)
        .bind(&driver_id)
        .bind(&cid)
        .bind(&cprof)
        .bind(sum_km)
        .bind(daily_limit)
        .bind(over_rate)
        .bind(excess_km)
        .bind(excess_fee)
        .execute(&state.db)
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mileageLogs".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });

    Ok(api_ok_msg(
        if excess_km > 0.0 { "MSG-DRV-W01" } else { "MSG-DRV-S01" },
        serde_json::json!({
            "booking_id": bid,
            "trip_gps_km": new_trip_km,
            "daily_total_gps_km": daily_total_km,
            "excess_km": excess_km
        }),
    ))
}
