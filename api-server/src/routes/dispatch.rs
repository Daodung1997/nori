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
        conflict_snapshot::DispatchConflictSnapshot,
        email_templates::send_and_log_email,
        validation::{
            check_booking_conflicts, dates_between, detect_passenger_conflict_with_cal_exclusion,
            ensure_driver_license, next_booking_no, parse_date, parse_hhmm, resolve_branch_id,
            validate_date_range, validate_within_contract, BookingConflictParams,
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
        .route("/dispatch/fleet-map", get(get_dispatch_fleet_map))
        .route("/dispatch/reconcile-overdue", post(reconcile_overdue_bookings))
        .route("/vehicles/{id}/gps", post(report_vehicle_gps))
        .route("/dispatch/form-options", get(get_dispatch_form_options))
        .route("/dispatch/select-options", get(get_dispatch_select_options))
        .route("/bookings", post(create_booking))
        .route("/bookings/batch-delete", post(batch_cancel_bookings))
        .route("/bookings/customer-request", post(customer_request_booking))
        .route(
            "/bookings/{id}",
            get(get_booking).put(update_booking).delete(cancel_booking),
        )
        .route("/bookings/{id}/resolve-status", post(resolve_booking_status))
        .route(
            "/bookings/{id}/send-confirmation-email",
            post(send_confirmation_email),
        )
        .route("/bookings/{id}/remind-substitute", post(remind_substitute))
        .route("/monthly-off", get(list_monthly_off).post(report_monthly_off))
        .route("/monthly-off/{id}", delete(cancel_monthly_off))
        .route("/customer/live-schedule", get(get_customer_live_schedule))
        .route("/driver/trips", get(get_driver_schedule_and_history))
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
    pub overdue_count: i64,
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
    pub driver_checked_in: bool,
    #[serde(rename = "driverCheckedIn")]
    pub driver_checked_in_camel: bool,
    pub driver_checkin_time: Option<String>,
    #[serde(rename = "driverCheckinTime")]
    pub driver_checkin_time_camel: Option<String>,
    pub driver_checkin_app_address: String,
    pub driver_checkin_vehicle_address: String,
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
    pub pickup_text: String,
    pub pickup_lat: Option<f64>,
    pub pickup_lng: Option<f64>,
    pub dropoff_text: String,
    pub dropoff_lat: Option<f64>,
    pub dropoff_lng: Option<f64>,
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
    pub is_overdue: bool,
    pub overdue_kind: String,
    pub dispatch_note: String,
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
    let (bk_kpi_row, over_km_today) = tokio::try_join!(
        crate::db::query(
            "SELECT
                COUNT(*) FILTER (
                    WHERE NOT (b.end_date < ? OR b.start_date > ?)
                      AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                      AND NOT (
                          b.rental_type = 'FIXED'
                          AND EXISTS (
                              SELECT 1 FROM monthly_off_schedules mo
                              WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ?
                          )
                      )
                ) AS active_trips,
                COUNT(*) FILTER (
                    WHERE NOT (b.end_date < ? OR b.start_date > ?)
                      AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                      AND b.rental_type = 'FIXED'
                      AND EXISTS (
                          SELECT 1 FROM monthly_off_schedules mo
                          WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ?
                      )
                ) AS monthly_off_count,
                COUNT(*) FILTER (WHERE b.status = 'DRAFT') AS draft_count,
                COUNT(*) FILTER (WHERE b.status = 'NEED_SUB') AS need_sub_count,
                COUNT(*) FILTER (WHERE b.status = 'PENDING_CORP') AS pending_corp_count,
                COUNT(*) FILTER (
                    WHERE b.end_date < ?
                      AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB', 'PENDING_CORP')
                      AND UPPER(b.trip_step) != 'DONE'
                      AND NOT (
                          b.rental_type = 'FIXED'
                          AND EXISTS (
                              SELECT 1 FROM monthly_off_schedules mo
                              WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = b.end_date
                          )
                      )
                ) AS overdue_count
             FROM bookings b
             LEFT JOIN branches br ON br.id = b.branch_id
             WHERE (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))",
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
        .fetch_one(&state.db),
        crate::db::query_scalar::<_, i64>(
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
        .fetch_one(&state.db),
    )?;

    let active_trips: i64 = bk_kpi_row.get("active_trips");
    let monthly_off_count: i64 = bk_kpi_row.get("monthly_off_count");
    let draft_count: i64 = bk_kpi_row.get("draft_count");
    let need_sub_count: i64 = bk_kpi_row.get("need_sub_count");
    let pending_corp_count: i64 = bk_kpi_row.get("pending_corp_count");
    let overdue_count: i64 = bk_kpi_row.get("overdue_count");

    Ok(DispatchKpiDto {
        active_trips,
        confirmed_count: active_trips + monthly_off_count,
        draft_count,
        need_sub_count,
        pending_corp_count,
        monthly_off_count,
        over_km_today,
        overdue_count,
    })
}

fn classify_overdue_booking(
    end_date: &str,
    status: &str,
    trip_step: &str,
    is_monthly_off: bool,
    reference_date: &str,
) -> (bool, String) {
    if is_monthly_off {
        return (false, String::new());
    }
    let st_up = status.trim().to_uppercase();
    let step_up = trip_step.trim().to_uppercase();
    if matches!(st_up.as_str(), "DRAFT" | "REJECTED" | "CANCELLED" | "COMPLETED")
        || step_up == "DONE"
    {
        return (false, String::new());
    }
    if end_date < reference_date {
        let kind = match st_up.as_str() {
            "PENDING_CORP" => "EXPIRED_PENDING_CORP",
            "NEED_SUB" => "OVERDUE_NEED_SUB",
            _ => match step_up.as_str() {
                "ONBOARD" => "UNFINISHED_ONBOARD",
                "PICKUP" => "UNFINISHED_PICKUP",
                _ => "UNPICKED_WAITING",
            },
        };
        return (true, kind.to_string());
    }
    (false, String::new())
}

fn push_booking_filters<'a>(
    qb: &mut QueryBuilder<'a, Postgres>,
    is_draft_tab: bool,
    target_date: &'a str,
    branch_filter: Option<&'a str>,
    filter_type: Option<&'a str>,
    search_kw: Option<&'a str>,
) {
    let is_overdue_filter = filter_type
        .map(|ft| ft.eq_ignore_ascii_case("overdue"))
        .unwrap_or(false);

    if is_draft_tab {
        qb.push(" WHERE b.status = 'DRAFT'");
    } else if is_overdue_filter {
        qb.push(" WHERE b.end_date < ")
            .push_bind(target_date)
            .push(" AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB', 'PENDING_CORP') AND UPPER(b.trip_step) != 'DONE' AND NOT (b.rental_type = 'FIXED' AND EXISTS (SELECT 1 FROM monthly_off_schedules mo_ov WHERE mo_ov.vehicle_id = b.vehicle_id AND mo_ov.off_date = b.end_date))");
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
            "not_checked_in" => {
                qb.push(
                    " AND b.driver_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM driver_checkins dci WHERE dci.driver_id = b.driver_id AND dci.checkin_date = ",
                )
                .push_bind(target_date)
                .push(")");
            }
            "checked_in" => {
                qb.push(
                    " AND b.driver_id IS NOT NULL AND EXISTS (SELECT 1 FROM driver_checkins dci WHERE dci.driver_id = b.driver_id AND dci.checkin_date = ",
                )
                .push_bind(target_date)
                .push(")");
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

fn row_to_booking_dto(
    r: sqlx::postgres::PgRow,
    multi_leg: bool,
    reference_date: &str,
) -> BookingDto {
    let bno: String = r.get("booking_no");
    let rtype: String = r.get("rental_type");
    let ui_type = map_ui_rental_type(&rtype);
    let is_walk_in = r.get::<i64, _>("is_walk_in") != 0;
    let pname: String = r.get("passenger_name");
    let gphone = crate::domain::crypto_vault::decrypt_phone(
        &r.try_get::<String, _>("resolved_guest_phone")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| r.get("guest_phone")),
    );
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
    let trip_step: String = r.get("trip_step");
    let (is_overdue, overdue_kind) =
        classify_overdue_booking(&edate, &status, &trip_step, is_moff, reference_date);
    let dispatch_note: String = r.try_get("dispatch_note").unwrap_or_default();
    let pay: String = r.get("payment_type");
    let cash: i64 = r.get("cash_amount_vnd");
    let flight: String = r.get("flight_info");
    let route_vi_val: String = r.get("route_vi");
    let (pickup_text, pickup_lat, pickup_lng, dropoff_text, dropoff_lat, dropoff_lng) =
        extract_or_derive_pickup_dropoff(&r, &route_vi_val);
    let maps: String = r.get("maps_url");
    let msent = r.get::<i64, _>("mail_sent") != 0;
    let drv_ci_time: Option<String> = r
        .try_get::<Option<String>, _>("driver_checkin_time")
        .ok()
        .flatten()
        .filter(|s| !s.trim().is_empty());
    let drv_checked_in = drv_ci_time.is_some();
    let drv_ci_app_addr: String = r
        .try_get::<Option<String>, _>("driver_checkin_app_address")
        .ok()
        .flatten()
        .unwrap_or_default();
    let drv_ci_veh_addr: String = r
        .try_get::<Option<String>, _>("driver_checkin_vehicle_address")
        .ok()
        .flatten()
        .unwrap_or_default();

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
        driver_phone: crate::domain::crypto_vault::decrypt_opt_phone(r.get("driver_phone")),
        driver_on_leave: r.get::<i64, _>("drv_leave_cnt") > 0,
        driver_checked_in: drv_checked_in,
        driver_checked_in_camel: drv_checked_in,
        driver_checkin_time: drv_ci_time.clone(),
        driver_checkin_time_camel: drv_ci_time,
        driver_checkin_app_address: drv_ci_app_addr,
        driver_checkin_vehicle_address: drv_ci_veh_addr,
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
        trip_step,
        payment_type: pay.clone(),
        payment_type_camel: pay.to_lowercase(),
        cash_amount_vnd: cash,
        cash_amount_camel: cash,
        flight_info: flight.clone(),
        flight_info_camel: flight,
        route_vi: route_vi_val,
        route_ja: r.get("route_ja"),
        route_en: r.get("route_en"),
        pickup_text,
        pickup_lat,
        pickup_lng,
        dropoff_text,
        dropoff_lat,
        dropoff_lng,
        maps_url: maps.clone(),
        maps_url_camel: maps,
        driver_notes_vi: r.get("driver_notes_vi"),
        driver_notes_ja: r.get("driver_notes_ja"),
        driver_notes_en: r.get("driver_notes_en"),
        mail_sent: msent,
        mail_sent_camel: msent,
        gps_service_km: r.get("gps_service_km"),
        is_overdue,
        overdue_kind,
        dispatch_note,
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
                COALESCE(NULLIF(b.guest_phone, ''), NULLIF(ra.phone, ''), NULLIF(c.phone, ''), '') AS resolved_guest_phone,
                COALESCE(c.driver_notes_vi, '') AS driver_notes_vi,
                COALESCE(c.driver_notes_ja, '') AS driver_notes_ja,
                COALESCE(c.driver_notes_en, '') AS driver_notes_en,
                v.plate_no, v.model_name AS vehicle_model,
                da.full_name AS driver_name, da.phone AS driver_phone,
                (SELECT dci.checkin_time FROM driver_checkins dci WHERE dci.driver_id = b.driver_id AND dci.checkin_date = ? ORDER BY dci.checkin_time DESC LIMIT 1) AS driver_checkin_time,
                (SELECT dci.app_address FROM driver_checkins dci WHERE dci.driver_id = b.driver_id AND dci.checkin_date = ? ORDER BY dci.checkin_time DESC LIMIT 1) AS driver_checkin_app_address,
                (SELECT dci.vehicle_address FROM driver_checkins dci WHERE dci.driver_id = b.driver_id AND dci.checkin_date = ? ORDER BY dci.checkin_time DESC LIMIT 1) AS driver_checkin_vehicle_address,
                (SELECT mo.id FROM monthly_off_schedules mo WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = ? LIMIT 1) AS moff_id,
                (SELECT COUNT(*) FROM driver_leave_periods dl WHERE dl.driver_id = b.driver_id AND NOT (dl.to_date < ? OR dl.from_date > ?)) AS drv_leave_cnt,
                (SELECT COUNT(*) FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = b.vehicle_id AND NOT (vm.to_date < ? OR vm.from_date > ?)) AS veh_maint_cnt
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN accounts ra ON ra.id = b.requester_account_id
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
            row_to_booking_dto(r, multi_v || multi_d, target_date)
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
                dci_lat.checkin_time AS driver_checkin_time,
                dci_lat.app_address AS driver_checkin_app_address,
                dci_lat.vehicle_address AS driver_checkin_vehicle_address,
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
         LEFT JOIN accounts da ON da.id = dp.account_id
         LEFT JOIN LATERAL (
             SELECT dci.checkin_time, dci.app_address, dci.vehicle_address
             FROM driver_checkins dci
             WHERE dci.driver_id = b.driver_id AND dci.checkin_date = ")
        .push_bind(target_date)
        .push(" ORDER BY dci.checkin_time DESC LIMIT 1
         ) dci_lat ON TRUE");

    push_booking_filters(
        &mut list_qb,
        is_draft_tab,
        target_date,
        branch_filter,
        filter_type,
        search_kw,
    );

    if is_draft_tab {
        list_qb.push(" ORDER BY REPLACE(b.created_at, 'T', ' ') DESC, LENGTH(b.id) DESC, b.id DESC");
    } else {
        list_qb.push(" ORDER BY REPLACE(b.created_at, 'T', ' ') DESC, b.start_time DESC, b.booking_no DESC");
    }
    list_qb
        .push(" LIMIT ")
        .push_bind(per_page)
        .push(" OFFSET ")
        .push_bind(offset);

    let (total, rows) = tokio::try_join!(
        count_qb.build_query_scalar::<i64>().fetch_one(&state.db),
        list_qb.build().fetch_all(&state.db),
    )?;
    let items: Vec<BookingDto> = rows
        .into_iter()
        .map(|r| {
            let legs: i64 = r.get("same_veh_legs");
            let rtype: String = r.get("rental_type");
            let moff_id: Option<String> = r.get("moff_id");
            let is_moff = rtype == "FIXED" && moff_id.is_some();
            row_to_booking_dto(r, !is_draft_tab && !is_moff && legs > 1, target_date)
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
    let today_iso = state.active_today_iso().await;
    let date = q
        .date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&today_iso)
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

    let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(&state, &date, &date).await;

    let (kpi, (items, total)) = tokio::try_join!(
        compute_dispatch_kpi(&state, &date, branch_filter),
        query_paginated_bookings(
            &state,
            false,
            &date,
            branch_filter,
            filter_type,
            search_kw,
            page,
            per_page,
        ),
    )?;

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
    let today_iso = state.active_today_iso().await;
    let date = q
        .date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&today_iso)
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

    let (kpi, (items, total)) = tokio::try_join!(
        compute_dispatch_kpi(&state, &date, branch_filter),
        query_paginated_bookings(
            &state,
            true,
            &date,
            branch_filter,
            filter_type,
            search_kw,
            page,
            per_page,
        ),
    )?;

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
    pub mode: Option<String>, // "vehicle" | "driver" | "customer"
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

/// SCR_WEB_004 Tab 3 (30-Day Vehicle Grid), Tab 4 (30-Day Driver Grid) & Tab 5 (30-Day Customer Grid) — SQL Paginated Rows
async fn get_dispatch_matrix(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MatrixQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    let start_str = q
        .from_date
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| format!("{}-01", &today_iso[..7]));
    let kpi_date = q
        .date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&today_iso);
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

    let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(&state, &start_str, &end_str).await;

    let kpi = compute_dispatch_kpi(&state, kpi_date, branch_filter).await?;

    let day_list: Vec<String> = dates_between(start_dt, end_dt)
        .into_iter()
        .map(|d| d.format("%Y-%m-%d").to_string())
        .collect();

    if mode.eq_ignore_ascii_case("customer") {
        fn push_customer_matrix_filters<'a>(
            qb: &mut QueryBuilder<'a, Postgres>,
            branch_filter: Option<&'a str>,
            search_kw: Option<&'a str>,
            start_str: &'a str,
            end_str: &'a str,
        ) {
            if let Some(br) = branch_filter {
                qb.push(
                    " AND (EXISTS (
                        SELECT 1 FROM bookings b_br
                        LEFT JOIN branches br1 ON br1.id = b_br.branch_id
                        WHERE b_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br1.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(b_br.branch_id) = UPPER(")
                .push_bind(br)
                .push(
                    "))
                    ) OR EXISTS (
                        SELECT 1 FROM accounts a_br
                        LEFT JOIN branches br2 ON br2.id = a_br.branch_id
                        WHERE a_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br2.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(a_br.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push(
                    "))
                    ) OR EXISTS (
                        SELECT 1 FROM contracts ct_br
                        LEFT JOIN vehicles v_br ON v_br.id = ct_br.paired_vehicle_id
                        LEFT JOIN branches br3 ON br3.id = v_br.branch_id
                        WHERE ct_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br3.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(v_br.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push("))))");
            }
            if let Some(kw) = search_kw {
                let pat = format!("%{}%", kw.to_lowercase());
                let (kw_bidx, kw_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(kw);
                qb.push(" AND (LOWER(c.name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(c.code) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(c.id) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.phone, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR c.phone_bidx = ")
                    .push_bind(kw_bidx)
                    .push(" OR c.phone_last4_bidx = ")
                    .push_bind(kw_l4)
                    .push(" OR LOWER(COALESCE(c.contact_info, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(
                        " OR EXISTS (
                            SELECT 1 FROM bookings b_kw
                            LEFT JOIN vehicles v_kw ON v_kw.id = b_kw.vehicle_id
                            LEFT JOIN driver_profiles dp_kw ON dp_kw.id = b_kw.driver_id
                            LEFT JOIN accounts da_kw ON da_kw.id = dp_kw.account_id
                            WHERE b_kw.customer_profile_id = c.id
                              AND b_kw.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                              AND NOT (b_kw.end_date < ",
                    )
                    .push_bind(start_str)
                    .push(" OR b_kw.start_date > ")
                    .push_bind(end_str)
                    .push(") AND (LOWER(b_kw.booking_no) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(b_kw.passenger_name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(v_kw.plate_no, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(da_kw.full_name, '')) LIKE ")
                    .push_bind(pat)
                    .push(")))");
            }
        }

        let mut count_qb: QueryBuilder<Postgres> =
            QueryBuilder::new("SELECT COUNT(*) FROM customer_profiles c WHERE 1=1");
        push_customer_matrix_filters(
            &mut count_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT c.id, c.profile_type, c.code, c.name, COALESCE(c.phone, '') AS phone,
                    COALESCE(
                        (SELECT br.code FROM contracts ct0
                         JOIN vehicles v0 ON v0.id = ct0.paired_vehicle_id
                         JOIN branches br ON br.id = v0.branch_id
                         WHERE ct0.customer_profile_id = c.id LIMIT 1),
                        (SELECT br.code FROM accounts a0
                         JOIN branches br ON br.id = a0.branch_id
                         WHERE a0.customer_profile_id = c.id LIMIT 1),
                        (SELECT br.code FROM bookings b0
                         JOIN branches br ON br.id = b0.branch_id
                         WHERE b0.customer_profile_id = c.id
                         ORDER BY b0.start_date DESC LIMIT 1),
                        'HN'
                    ) AS branch_code
             FROM customer_profiles c
             WHERE 1=1",
        );
        push_customer_matrix_filters(
            &mut list_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        list_qb
            .push(
                " ORDER BY
                    CASE WHEN EXISTS (
                        SELECT 1 FROM bookings b_ord
                        WHERE b_ord.customer_profile_id = c.id
                          AND b_ord.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                          AND NOT (b_ord.end_date < ",
            )
            .push_bind(&start_str)
            .push(" OR b_ord.start_date > ")
            .push_bind(&end_str)
            .push(
                ")
                    ) THEN 0 ELSE 1 END ASC,
                    CASE WHEN UPPER(c.profile_type) = 'CORP' THEN 0 ELSE 1 END ASC,
                    REPLACE(c.created_at, 'T', ' ') DESC,
                    LENGTH(c.id) DESC,
                    c.id DESC
                  LIMIT ",
            )
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let customers = list_qb.build().fetch_all(&state.db).await?;
        let cus_ids: Vec<String> = customers.iter().map(|r| r.get::<String, _>("id")).collect();

        let ct_rows = if cus_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT ct.id, ct.customer_profile_id, ct.rental_model, ct.paired_vehicle_id, ct.paired_driver_id,
                        v.plate_no AS paired_plate, da.full_name AS paired_driver
                 FROM contracts ct
                 LEFT JOIN vehicles v ON v.id = ct.paired_vehicle_id
                 LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 WHERE ct.customer_profile_id = ANY($1)
                 ORDER BY CASE UPPER(ct.rental_model) WHEN 'FIXED' THEN 0 WHEN 'SHARED' THEN 1 ELSE 2 END, ct.id ASC",
            )
            .bind(&cus_ids)
            .fetch_all(&state.db)
            .await?
        };

        let bk_rows = if cus_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT b.id, b.booking_no, b.customer_profile_id, b.contract_id, b.passenger_name,
                        b.rental_type, b.status, COALESCE(b.trip_step, 'WAITING') AS trip_step,
                        b.color_state, b.mail_sent,
                        b.start_date, b.end_date, b.start_time, b.end_time, b.vehicle_id,
                        v.plate_no, da.full_name AS driver_name
                 FROM bookings b
                 LEFT JOIN vehicles v ON v.id = b.vehicle_id
                 LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 LEFT JOIN branches br ON br.id = b.branch_id
                 WHERE b.customer_profile_id = ANY($1)
                   AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                   AND NOT (b.end_date < $2 OR b.start_date > $3)
                   AND ($4::text IS NULL OR UPPER(COALESCE(br.code, '')) = UPPER($4) OR UPPER(b.branch_id) = UPPER($4))
                 ORDER BY b.start_time ASC, b.booking_no ASC",
            )
            .bind(&cus_ids)
            .bind(&start_str)
            .bind(&end_str)
            .bind(branch_filter)
            .fetch_all(&state.db)
            .await?
        };

        let mut all_contract_ids = Vec::new();
        let mut all_fixed_veh_ids = Vec::new();
        for ct in &ct_rows {
            all_contract_ids.push(ct.get::<String, _>("id"));
            if ct
                .get::<String, _>("rental_model")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = ct.get::<Option<String>, _>("paired_vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }
        for bk in &bk_rows {
            if let Some(cid) = bk.get::<Option<String>, _>("contract_id") {
                all_contract_ids.push(cid);
            }
            if bk
                .get::<String, _>("rental_type")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = bk.get::<Option<String>, _>("vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }

        let mo_rows = if all_contract_ids.is_empty() && all_fixed_veh_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT contract_id, vehicle_id, off_date
                 FROM monthly_off_schedules
                 WHERE off_date >= $1 AND off_date <= $2
                   AND (contract_id = ANY($3) OR vehicle_id = ANY($4))",
            )
            .bind(&start_str)
            .bind(&end_str)
            .bind(&all_contract_ids)
            .bind(&all_fixed_veh_ids)
            .fetch_all(&state.db)
            .await?
        };

        let mut rows_json = Vec::with_capacity(customers.len());
        for cus in customers {
            let cid: String = cus.get("id");
            let ptype_raw: String = cus.get("profile_type");
            let ptype = if ptype_raw.eq_ignore_ascii_case("CORP") {
                "corp"
            } else {
                "individual"
            };
            let code: String = cus.get("code");
            let cname: String = cus.get("name");
            let phone = crate::domain::crypto_vault::decrypt_phone(&cus.get::<String, _>("phone"));
            let branch_code: String = cus
                .get::<Option<String>, _>("branch_code")
                .unwrap_or_else(|| "HN".to_string());

            let cus_cts: Vec<&sqlx::postgres::PgRow> = ct_rows
                .iter()
                .filter(|r| r.get::<String, _>("customer_profile_id") == cid)
                .collect();
            let primary_ct = cus_cts.first().copied();
            let rental_model = primary_ct
                .map(|r| map_ui_rental_type(&r.get::<String, _>("rental_model")))
                .unwrap_or_else(|| "spot".to_string());
            let paired_vehicle_id = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .unwrap_or_default();
            let paired_driver_id = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver_id"))
                .unwrap_or_default();
            let paired_plate = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_plate"))
                .unwrap_or_default();
            let paired_driver = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver"))
                .unwrap_or_default();

            let cus_contract_ids: Vec<String> = cus_cts
                .iter()
                .map(|r| r.get::<String, _>("id"))
                .collect();
            let cus_fixed_vehs: Vec<String> = cus_cts
                .iter()
                .filter(|r| {
                    r.get::<String, _>("rental_model")
                        .eq_ignore_ascii_case("FIXED")
                })
                .filter_map(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .collect();

            let cus_bks: Vec<&sqlx::postgres::PgRow> = bk_rows
                .iter()
                .filter(|r| {
                    r.get::<Option<String>, _>("customer_profile_id")
                        .as_deref()
                        == Some(cid.as_str())
                })
                .collect();

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let is_cus_moff = mo_rows.iter().any(|mo| {
                    if mo.get::<String, _>("off_date") != *day {
                        return false;
                    }
                    let mo_cid: Option<String> = mo.get("contract_id");
                    let mo_vid: String = mo.get("vehicle_id");
                    mo_cid
                        .as_ref()
                        .is_some_and(|mc| cus_contract_ids.contains(mc))
                        || cus_fixed_vehs.contains(&mo_vid)
                });

                let mut day_trips = Vec::new();
                for bk in &cus_bks {
                    let bs: String = bk.get("start_date");
                    let be: String = bk.get("end_date");
                    if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                        continue;
                    }
                    let rtype: String = bk.get("rental_type");
                    let vid: Option<String> = bk.get("vehicle_id");
                    if rtype.eq_ignore_ascii_case("FIXED") {
                        let veh_is_off = vid.as_ref().is_some_and(|v_id| {
                            mo_rows.iter().any(|mo| {
                                mo.get::<String, _>("off_date") == *day
                                    && mo.get::<String, _>("vehicle_id") == *v_id
                            })
                        });
                        if veh_is_off {
                            continue;
                        }
                    }
                    day_trips.push(serde_json::json!({
                        "id": bk.get::<String, _>("id"),
                        "bookingNo": bk.get::<String, _>("booking_no"),
                        "passenger": bk.get::<String, _>("passenger_name"),
                        "type": map_ui_rental_type(&rtype),
                        "status": bk.get::<String, _>("status").to_lowercase(),
                        "tripStep": bk.get::<String, _>("trip_step").to_lowercase(),
                        "colorState": bk.get::<String, _>("color_state").to_lowercase(),
                        "mailSent": bk.get::<i64, _>("mail_sent") != 0,
                        "startDate": bk.get::<String, _>("start_date"),
                        "endDate": bk.get::<String, _>("end_date"),
                        "start": bk.get::<String, _>("start_time"),
                        "end": bk.get::<String, _>("end_time"),
                        "driverName": bk.get::<Option<String>, _>("driver_name").unwrap_or_default(),
                        "vehiclePlate": bk.get::<Option<String>, _>("plate_no").unwrap_or_default(),
                    }));
                }

                let cell_state = if let Some(first) = day_trips.first() {
                    first["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_cus_moff {
                    "MONTHLY_OFF".to_string()
                } else {
                    "EMPTY".to_string()
                };

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "monthlyOff": is_cus_moff,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": cid,
                "customer_id": cid,
                "name": cname,
                "customer_name": cname,
                "customerCode": code,
                "customer_code": code,
                "profileType": ptype,
                "profile_type": ptype_raw,
                "rentalModel": rental_model,
                "branch": branch_code,
                "phone": phone,
                "pairedVehicleId": paired_vehicle_id,
                "pairedDriverId": paired_driver_id,
                "pairedPlate": paired_plate,
                "pairedDriver": paired_driver,
                "monthTripCount": cus_bks.len(),
                "cells": cells,
            }));
        }

        return Ok(api_ok(serde_json::json!({
            "mode": "customer",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })));
    }

    if mode.eq_ignore_ascii_case("customer_account") || mode.eq_ignore_ascii_case("account") {
        fn push_customer_account_matrix_filters<'a>(
            qb: &mut QueryBuilder<'a, Postgres>,
            branch_filter: Option<&'a str>,
            search_kw: Option<&'a str>,
            start_str: &'a str,
            end_str: &'a str,
        ) {
            if let Some(br) = branch_filter {
                qb.push(
                    " AND (
                        UPPER(COALESCE(br_a.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(a.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push(
                    ") OR EXISTS (
                        SELECT 1 FROM bookings b_br
                        LEFT JOIN branches br1 ON br1.id = b_br.branch_id
                        WHERE (b_br.requester_account_id = a.id OR (c.id IS NOT NULL AND b_br.customer_profile_id = c.id))
                          AND (UPPER(COALESCE(br1.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(b_br.branch_id) = UPPER(")
                .push_bind(br)
                .push(
                    "))
                    ) OR (c.id IS NOT NULL AND EXISTS (
                        SELECT 1 FROM contracts ct_br
                        LEFT JOIN vehicles v_br ON v_br.id = ct_br.paired_vehicle_id
                        LEFT JOIN branches br3 ON br3.id = v_br.branch_id
                        WHERE ct_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br3.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(v_br.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push(")))))");
            }
            if let Some(kw) = search_kw {
                let pat = format!("%{}%", kw.to_lowercase());
                let (kw_bidx, kw_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(kw);
                qb.push(" AND (LOWER(a.full_name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(a.id) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(a.phone, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR a.phone_bidx = ")
                    .push_bind(kw_bidx.clone())
                    .push(" OR a.phone_last4_bidx = ")
                    .push_bind(kw_l4.clone())
                    .push(" OR LOWER(COALESCE(a.email, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(a.dept_vi, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(a.role) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.name, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.code, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.id, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.phone, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR c.phone_bidx = ")
                    .push_bind(kw_bidx)
                    .push(" OR c.phone_last4_bidx = ")
                    .push_bind(kw_l4)
                    .push(
                        " OR EXISTS (
                            SELECT 1 FROM bookings b_kw
                            LEFT JOIN vehicles v_kw ON v_kw.id = b_kw.vehicle_id
                            LEFT JOIN driver_profiles dp_kw ON dp_kw.id = b_kw.driver_id
                            LEFT JOIN accounts da_kw ON da_kw.id = dp_kw.account_id
                            WHERE (b_kw.requester_account_id = a.id OR (c.id IS NOT NULL AND b_kw.customer_profile_id = c.id AND LOWER(b_kw.passenger_name) = LOWER(a.full_name)))
                              AND b_kw.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                              AND NOT (b_kw.end_date < ",
                    )
                    .push_bind(start_str)
                    .push(" OR b_kw.start_date > ")
                    .push_bind(end_str)
                    .push(") AND (LOWER(b_kw.booking_no) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(b_kw.passenger_name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(v_kw.plate_no, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(da_kw.full_name, '')) LIKE ")
                    .push_bind(pat)
                    .push(")))");
            }
        }

        let mut count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT COUNT(*)
             FROM accounts a
             LEFT JOIN customer_profiles c ON c.id = a.customer_profile_id
             LEFT JOIN branches br_a ON br_a.id = a.branch_id
             WHERE a.role IN ('R03', 'R04', 'R05')
               AND UPPER(a.status) != 'LOCKED'",
        );
        push_customer_account_matrix_filters(
            &mut count_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT a.id AS account_id,
                    a.role AS account_role,
                    a.status AS account_status,
                    a.full_name,
                    COALESCE(a.phone, '') AS phone,
                    COALESCE(a.email, '') AS email,
                    COALESCE(a.dept_vi, '') AS dept_vi,
                    a.customer_profile_id,
                    COALESCE(c.profile_type, 'INDIVIDUAL') AS profile_type,
                    COALESCE(c.code, '') AS customer_code,
                    COALESCE(c.name, a.full_name) AS customer_name,
                    COALESCE(
                        br_a.code,
                        (SELECT br.code FROM contracts ct0
                         JOIN vehicles v0 ON v0.id = ct0.paired_vehicle_id
                         JOIN branches br ON br.id = v0.branch_id
                         WHERE c.id IS NOT NULL AND ct0.customer_profile_id = c.id LIMIT 1),
                        (SELECT br.code FROM bookings b0
                         JOIN branches br ON br.id = b0.branch_id
                         WHERE b0.requester_account_id = a.id OR (c.id IS NOT NULL AND b0.customer_profile_id = c.id)
                         ORDER BY b0.start_date DESC LIMIT 1),
                        'HN'
                    ) AS branch_code,
                    COUNT(*) OVER (PARTITION BY COALESCE(c.id, 'ORPHAN:' || a.id)) AS group_account_count,
                    ROW_NUMBER() OVER (
                        PARTITION BY COALESCE(c.id, 'ORPHAN:' || a.id)
                        ORDER BY
                            CASE a.role WHEN 'R03' THEN 0 WHEN 'R04' THEN 1 ELSE 2 END ASC,
                            CASE WHEN EXISTS (
                                SELECT 1 FROM bookings b_acc
                                WHERE b_acc.requester_account_id = a.id
                                  AND b_acc.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                                  AND NOT (b_acc.end_date < ",
        );
        list_qb
            .push_bind(&start_str)
            .push(" OR b_acc.start_date > ")
            .push_bind(&end_str)
            .push(
                ")
                            ) THEN 0 ELSE 1 END ASC,
                            CASE WHEN UPPER(a.status) = 'ACTIVE' THEN 0 ELSE 1 END ASC,
                            LOWER(a.full_name) ASC,
                            a.id ASC
                    ) AS group_index
             FROM accounts a
             LEFT JOIN customer_profiles c ON c.id = a.customer_profile_id
             LEFT JOIN branches br_a ON br_a.id = a.branch_id
             WHERE a.role IN ('R03', 'R04', 'R05')
               AND UPPER(a.status) != 'LOCKED'",
            );
        push_customer_account_matrix_filters(
            &mut list_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        // Strictly sort by Parent Customer Group keys FIRST so all accounts of the same customer
        // always stack contiguously top-to-bottom, then order accounts within each customer group.
        list_qb
            .push(
                " ORDER BY
                    CASE WHEN EXISTS (
                        SELECT 1 FROM bookings b_ord
                        WHERE (
                            (c.id IS NOT NULL AND b_ord.customer_profile_id = c.id)
                            OR (c.id IS NULL AND b_ord.requester_account_id = a.id)
                        )
                          AND b_ord.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                          AND NOT (b_ord.end_date < ",
            )
            .push_bind(&start_str)
            .push(" OR b_ord.start_date > ")
            .push_bind(&end_str)
            .push(
                ")
                    ) THEN 0 ELSE 1 END ASC,
                    CASE
                        WHEN UPPER(COALESCE(c.profile_type, '')) = 'CORP' THEN 0
                        WHEN c.id IS NOT NULL THEN 1
                        ELSE 2
                    END ASC,
                    group_account_count DESC,
                    UPPER(COALESCE(c.code, '')) ASC,
                    COALESCE(c.id, 'ORPHAN:' || a.id) ASC,
                    group_index ASC
                  LIMIT ",
            )
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let accounts = list_qb.build().fetch_all(&state.db).await?;
        let acc_ids: Vec<String> = accounts
            .iter()
            .map(|r| r.get::<String, _>("account_id"))
            .collect();
        let mut cus_ids: Vec<String> = accounts
            .iter()
            .filter_map(|r| r.get::<Option<String>, _>("customer_profile_id"))
            .collect();
        cus_ids.sort();
        cus_ids.dedup();

        let (colleague_rows, ct_rows, bk_rows) = if accounts.is_empty() {
            (Vec::new(), Vec::new(), Vec::new())
        } else {
            tokio::try_join!(
                async {
                    if cus_ids.is_empty() {
                        Ok::<Vec<sqlx::postgres::PgRow>, sqlx::Error>(Vec::new())
                    } else {
                        sqlx::query(
                            "SELECT id, customer_profile_id, LOWER(TRIM(full_name)) AS low_name
                             FROM accounts
                             WHERE customer_profile_id = ANY($1)
                               AND role IN ('R03', 'R04', 'R05')
                               AND UPPER(status) != 'LOCKED'",
                        )
                        .bind(&cus_ids)
                        .fetch_all(&state.db)
                        .await
                    }
                },
                async {
                    if cus_ids.is_empty() {
                        Ok::<Vec<sqlx::postgres::PgRow>, sqlx::Error>(Vec::new())
                    } else {
                        sqlx::query(
                            "SELECT ct.id, ct.customer_profile_id, ct.rental_model,
                                    ct.paired_vehicle_id, ct.paired_driver_id,
                                    v.plate_no AS paired_plate, da.full_name AS paired_driver,
                                    COALESCE(
                                        (SELECT ARRAY_AGG(caa.account_id)
                                         FROM contract_assigned_accounts caa
                                         WHERE caa.contract_id = ct.id),
                                        ARRAY[]::text[]
                                    ) AS assigned_accounts
                             FROM contracts ct
                             LEFT JOIN vehicles v ON v.id = ct.paired_vehicle_id
                             LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
                             LEFT JOIN accounts da ON da.id = dp.account_id
                             WHERE ct.customer_profile_id = ANY($1)
                             ORDER BY CASE UPPER(ct.rental_model) WHEN 'FIXED' THEN 0 WHEN 'SHARED' THEN 1 ELSE 2 END, ct.id ASC",
                        )
                        .bind(&cus_ids)
                        .fetch_all(&state.db)
                        .await
                    }
                },
                sqlx::query(
                    "SELECT b.id, b.booking_no, b.customer_profile_id, b.requester_account_id,
                            b.contract_id, b.passenger_name, b.rental_type, b.status,
                            COALESCE(b.trip_step, 'WAITING') AS trip_step,
                            b.color_state, b.mail_sent, b.start_date, b.end_date,
                            b.start_time, b.end_time, b.vehicle_id,
                            v.plate_no, da.full_name AS driver_name
                     FROM bookings b
                     LEFT JOIN vehicles v ON v.id = b.vehicle_id
                     LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                     LEFT JOIN accounts da ON da.id = dp.account_id
                     LEFT JOIN branches br ON br.id = b.branch_id
                     WHERE (b.requester_account_id = ANY($1) OR b.customer_profile_id = ANY($2))
                       AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                       AND NOT (b.end_date < $3 OR b.start_date > $4)
                       AND ($5::text IS NULL OR UPPER(COALESCE(br.code, '')) = UPPER($5) OR UPPER(b.branch_id) = UPPER($5))
                     ORDER BY b.start_time ASC, b.booking_no ASC",
                )
                .bind(&acc_ids)
                .bind(&cus_ids)
                .bind(&start_str)
                .bind(&end_str)
                .bind(branch_filter)
                .fetch_all(&state.db),
            )?
        };

        let mut all_contract_ids = Vec::new();
        let mut all_fixed_veh_ids = Vec::new();
        for ct in &ct_rows {
            all_contract_ids.push(ct.get::<String, _>("id"));
            if ct
                .get::<String, _>("rental_model")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = ct.get::<Option<String>, _>("paired_vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }
        for bk in &bk_rows {
            if let Some(cid) = bk.get::<Option<String>, _>("contract_id") {
                all_contract_ids.push(cid);
            }
            if bk
                .get::<String, _>("rental_type")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = bk.get::<Option<String>, _>("vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }

        let mo_rows = if all_contract_ids.is_empty() && all_fixed_veh_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT contract_id, vehicle_id, off_date
                 FROM monthly_off_schedules
                 WHERE off_date >= $1 AND off_date <= $2
                   AND (contract_id = ANY($3) OR vehicle_id = ANY($4))",
            )
            .bind(&start_str)
            .bind(&end_str)
            .bind(&all_contract_ids)
            .bind(&all_fixed_veh_ids)
            .fetch_all(&state.db)
            .await?
        };

        let mut rows_json = Vec::with_capacity(accounts.len());
        for acc in accounts {
            let aid: String = acc.get("account_id");
            let role: String = acc.get("account_role");
            let status_raw: String = acc.get("account_status");
            let full_name: String = acc.get("full_name");
            let acc_name_low = full_name.trim().to_lowercase();
            let phone = crate::domain::crypto_vault::decrypt_phone(&acc.get::<String, _>("phone"));
            let email: String = acc.get("email");
            let dept: String = acc.get("dept_vi");
            let cpid_opt: Option<String> = acc.get("customer_profile_id");
            let ptype_raw: String = acc.get("profile_type");
            let ptype = if ptype_raw.eq_ignore_ascii_case("CORP") {
                "corp"
            } else {
                "individual"
            };
            let ccode: String = acc.get("customer_code");
            let cname: String = acc.get("customer_name");
            let branch_code: String = acc
                .get::<Option<String>, _>("branch_code")
                .unwrap_or_else(|| "HN".to_string());
            let group_account_count: i64 = acc.get("group_account_count");
            let group_index: i64 = acc.get("group_index");
            let group_key = cpid_opt
                .clone()
                .unwrap_or_else(|| format!("ORPHAN:{aid}"));

            let other_colleague_names: std::collections::HashSet<String> = if ptype == "corp" {
                if let Some(ref cpid) = cpid_opt {
                    colleague_rows
                        .iter()
                        .filter(|r| {
                            r.get::<Option<String>, _>("customer_profile_id").as_deref()
                                == Some(cpid.as_str())
                                && r.get::<String, _>("id") != aid
                        })
                        .map(|r| r.get::<String, _>("low_name"))
                        .filter(|s| !s.is_empty() && *s != acc_name_low)
                        .collect()
                } else {
                    std::collections::HashSet::new()
                }
            } else {
                std::collections::HashSet::new()
            };

            let cus_cts: Vec<&sqlx::postgres::PgRow> = if let Some(ref cpid) = cpid_opt {
                ct_rows
                    .iter()
                    .filter(|r| r.get::<String, _>("customer_profile_id") == *cpid)
                    .collect()
            } else {
                Vec::new()
            };

            let personal_cts: Vec<&sqlx::postgres::PgRow> = cus_cts
                .iter()
                .copied()
                .filter(|r| {
                    if ptype == "individual" {
                        return true;
                    }
                    let assigned: Vec<String> = r.get("assigned_accounts");
                    assigned.iter().any(|x| x == &aid)
                })
                .collect();

            let shared_ct = cus_cts.iter().copied().find(|r| {
                r.get::<String, _>("rental_model")
                    .eq_ignore_ascii_case("SHARED")
            });
            let primary_personal_ct = personal_cts.first().copied();

            let rental_model = if let Some(pct) = primary_personal_ct {
                map_ui_rental_type(&pct.get::<String, _>("rental_model"))
            } else if shared_ct.is_some() {
                "shared".to_string()
            } else if !cus_cts.is_empty() {
                "spot".to_string()
            } else {
                "spot".to_string()
            };

            let paired_vehicle_id = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .unwrap_or_default();
            let paired_driver_id = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver_id"))
                .unwrap_or_default();
            let paired_plate = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_plate"))
                .unwrap_or_default();
            let paired_driver = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver"))
                .unwrap_or_default();

            let personal_contract_ids: Vec<String> = personal_cts
                .iter()
                .map(|r| r.get::<String, _>("id"))
                .collect();
            let personal_fixed_vehs: Vec<String> = personal_cts
                .iter()
                .filter(|r| {
                    r.get::<String, _>("rental_model")
                        .eq_ignore_ascii_case("FIXED")
                })
                .filter_map(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .collect();

            let group_trip_count = if let Some(ref cpid) = cpid_opt {
                bk_rows
                    .iter()
                    .filter(|r| {
                        r.get::<Option<String>, _>("customer_profile_id").as_deref()
                            == Some(cpid.as_str())
                    })
                    .count()
            } else {
                bk_rows
                    .iter()
                    .filter(|r| {
                        r.get::<Option<String>, _>("requester_account_id").as_deref()
                            == Some(aid.as_str())
                    })
                    .count()
            };

            let acc_bks: Vec<&sqlx::postgres::PgRow> = bk_rows
                .iter()
                .filter(|bk| {
                    let req_uid = bk
                        .get::<Option<String>, _>("requester_account_id")
                        .unwrap_or_default();
                    let req_uid_trim = req_uid.trim();
                    let bk_pax_low = bk
                        .get::<String, _>("passenger_name")
                        .trim()
                        .to_lowercase();
                    let is_other_colleague =
                        !bk_pax_low.is_empty() && other_colleague_names.contains(&bk_pax_low);

                    if !req_uid_trim.is_empty() {
                        return req_uid_trim == aid && !is_other_colleague;
                    }

                    let same_cprof = cpid_opt.is_some()
                        && bk.get::<Option<String>, _>("customer_profile_id") == cpid_opt;
                    if !same_cprof || is_other_colleague {
                        return false;
                    }
                    if ptype == "individual" {
                        return true;
                    }
                    if !acc_name_low.is_empty() && bk_pax_low == acc_name_low {
                        return true;
                    }
                    let bk_ct = bk
                        .get::<Option<String>, _>("contract_id")
                        .unwrap_or_default();
                    !bk_ct.is_empty()
                        && personal_contract_ids.contains(&bk_ct)
                        && (bk_pax_low.is_empty()
                            || (!acc_name_low.is_empty() && bk_pax_low.contains(&acc_name_low)))
                })
                .collect();

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let is_acc_moff = mo_rows.iter().any(|mo| {
                    if mo.get::<String, _>("off_date") != *day {
                        return false;
                    }
                    let mo_cid: Option<String> = mo.get("contract_id");
                    let mo_vid: String = mo.get("vehicle_id");
                    mo_cid
                        .as_ref()
                        .is_some_and(|mc| personal_contract_ids.contains(mc))
                        || personal_fixed_vehs.contains(&mo_vid)
                });

                let mut day_trips = Vec::new();
                for bk in &acc_bks {
                    let bs: String = bk.get("start_date");
                    let be: String = bk.get("end_date");
                    if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                        continue;
                    }
                    let rtype: String = bk.get("rental_type");
                    let vid: Option<String> = bk.get("vehicle_id");
                    if rtype.eq_ignore_ascii_case("FIXED") {
                        let veh_is_off = vid.as_ref().is_some_and(|v_id| {
                            mo_rows.iter().any(|mo| {
                                mo.get::<String, _>("off_date") == *day
                                    && mo.get::<String, _>("vehicle_id") == *v_id
                            })
                        });
                        if veh_is_off {
                            continue;
                        }
                    }
                    day_trips.push(serde_json::json!({
                        "id": bk.get::<String, _>("id"),
                        "bookingNo": bk.get::<String, _>("booking_no"),
                        "passenger": bk.get::<String, _>("passenger_name"),
                        "type": map_ui_rental_type(&rtype),
                        "status": bk.get::<String, _>("status").to_lowercase(),
                        "tripStep": bk.get::<String, _>("trip_step").to_lowercase(),
                        "colorState": bk.get::<String, _>("color_state").to_lowercase(),
                        "mailSent": bk.get::<i64, _>("mail_sent") != 0,
                        "startDate": bk.get::<String, _>("start_date"),
                        "endDate": bk.get::<String, _>("end_date"),
                        "start": bk.get::<String, _>("start_time"),
                        "end": bk.get::<String, _>("end_time"),
                        "driverName": bk.get::<Option<String>, _>("driver_name").unwrap_or_default(),
                        "vehiclePlate": bk.get::<Option<String>, _>("plate_no").unwrap_or_default(),
                    }));
                }

                let cell_state = if let Some(first) = day_trips.first() {
                    first["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_acc_moff {
                    "MONTHLY_OFF".to_string()
                } else {
                    "EMPTY".to_string()
                };

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "monthlyOff": is_acc_moff,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": aid,
                "account_id": aid,
                "name": full_name,
                "accountRole": role,
                "accountStatus": status_raw.to_lowercase(),
                "dept": dept,
                "phone": phone,
                "email": email,
                "customerProfileId": cpid_opt,
                "customer_id": cpid_opt,
                "customer_name": cname,
                "customerCode": ccode,
                "customer_code": ccode,
                "profileType": ptype,
                "profile_type": ptype_raw,
                "rentalModel": rental_model,
                "branch": branch_code,
                "pairedVehicleId": paired_vehicle_id,
                "pairedDriverId": paired_driver_id,
                "pairedPlate": paired_plate,
                "pairedDriver": paired_driver,
                "monthTripCount": acc_bks.len(),
                "groupKey": group_key,
                "groupAccountCount": group_account_count,
                "groupIndex": group_index,
                "groupTripCount": group_trip_count,
                "cells": cells,
            }));
        }

        return Ok(api_ok(serde_json::json!({
            "mode": "customer_account",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })));
    }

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
        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT d.*, a.full_name, a.phone, br.code AS branch_code, v.plate_no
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
            .push(" ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC LIMIT ")
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let (total, drivers) = tokio::try_join!(
            count_qb.build_query_scalar::<i64>().fetch_one(&state.db),
            list_qb.build().fetch_all(&state.db),
        )?;

        let drv_ids: Vec<String> = drivers.iter().map(|r| r.get::<String, _>("id")).collect();
        let (all_leaves, all_bks, all_moffs, all_ci_rows) = if drv_ids.is_empty() {
            (Vec::new(), Vec::new(), Vec::new(), Vec::new())
        } else {
            tokio::try_join!(
                sqlx::query(
                    "SELECT driver_id, leave_type, session, from_date, to_date
                     FROM driver_leave_periods
                     WHERE driver_id = ANY($1) AND NOT (to_date < $2 OR from_date > $3)",
                )
                .bind(&drv_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT b.id, b.booking_no, b.driver_id, b.passenger_name, b.rental_type, b.status,
                            COALESCE(b.trip_step, 'WAITING') AS trip_step,
                            b.color_state, b.mail_sent, b.start_date, b.end_date,
                            b.start_time, b.end_time, b.vehicle_id,
                            v.plate_no
                     FROM bookings b
                     LEFT JOIN vehicles v ON v.id = b.vehicle_id
                     WHERE b.driver_id = ANY($1)
                       AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                       AND NOT (b.end_date < $2 OR b.start_date > $3)
                     ORDER BY b.start_time ASC, b.booking_no ASC",
                )
                .bind(&drv_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT driver_id, vehicle_id, off_date
                     FROM monthly_off_schedules
                     WHERE off_date >= $1 AND off_date <= $2",
                )
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT driver_id, checkin_date, checkin_time, app_address, vehicle_address
                     FROM driver_checkins
                     WHERE driver_id = ANY($1) AND ((checkin_date >= $2 AND checkin_date <= $3) OR checkin_date = $4)
                     ORDER BY checkin_time ASC",
                )
                .bind(&drv_ids)
                .bind(&start_str)
                .bind(&end_str)
                .bind(kpi_date)
                .fetch_all(&state.db),
            )?
        };

        let mut leaves_by_drv: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for lv in all_leaves {
            let did: String = lv.get("driver_id");
            leaves_by_drv.entry(did).or_default().push(lv);
        }

        let mut bks_by_drv: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for bk in all_bks {
            if let Some(did) = bk.get::<Option<String>, _>("driver_id") {
                bks_by_drv.entry(did).or_default().push(bk);
            }
        }

        let mut drv_moff_set: std::collections::HashSet<(String, String)> =
            std::collections::HashSet::new();
        let mut veh_moff_set: std::collections::HashSet<(String, String)> =
            std::collections::HashSet::new();
        for mo in all_moffs {
            let od: String = mo.get("off_date");
            if let Some(did) = mo.get::<Option<String>, _>("driver_id") {
                drv_moff_set.insert((did, od.clone()));
            }
            if let Some(vid) = mo.get::<Option<String>, _>("vehicle_id") {
                veh_moff_set.insert((vid, od));
            }
        }

        let mut ci_by_drv_date: HashMap<(String, String), (String, String, String)> =
            HashMap::new();
        for cr in all_ci_rows {
            ci_by_drv_date.insert(
                (cr.get("driver_id"), cr.get("checkin_date")),
                (
                    cr.get("checkin_time"),
                    cr.get("app_address"),
                    cr.get("vehicle_address"),
                ),
            );
        }

        let mut rows_json = Vec::with_capacity(drivers.len());
        for drv in drivers {
            let did: String = drv.get("id");
            let langs_csv: String = drv.get("spoken_langs_csv");
            let langs: Vec<String> = langs_csv
                .split(',')
                .map(|s| s.trim().to_uppercase())
                .filter(|s| !s.is_empty())
                .collect();

            let leaves = leaves_by_drv.get(&did);
            let bks = bks_by_drv.get(&did);
            let today_ci = ci_by_drv_date
                .get(&(did.clone(), kpi_date.to_string()))
                .cloned();

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let leave_hit = leaves.and_then(|lvs| {
                    lvs.iter().find(|lv| {
                        let f: String = lv.get("from_date");
                        let t: String = lv.get("to_date");
                        day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                    })
                });

                let mut day_trips = Vec::new();
                if let Some(drv_bks) = bks {
                    for bk in drv_bks {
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
                        day_trips.push(serde_json::json!({
                            "id": bk.get::<String, _>("id"),
                            "bookingNo": bk.get::<String, _>("booking_no"),
                            "passenger": bk.get::<String, _>("passenger_name"),
                            "type": map_ui_rental_type(&rtype),
                            "status": bk.get::<String, _>("status").to_lowercase(),
                            "tripStep": bk.get::<String, _>("trip_step").to_lowercase(),
                            "colorState": bk.get::<String, _>("color_state").to_lowercase(),
                            "mailSent": bk.get::<i64, _>("mail_sent") != 0,
                            "startDate": bk.get::<String, _>("start_date"),
                            "endDate": bk.get::<String, _>("end_date"),
                            "start": bk.get::<String, _>("start_time"),
                            "end": bk.get::<String, _>("end_time"),
                            "vehiclePlate": bk.get::<Option<String>, _>("plate_no").unwrap_or_default(),
                        }));
                    }
                }

                let is_moff = drv_moff_set.contains(&(did.clone(), day.clone()));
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

                let day_ci = ci_by_drv_date.get(&(did.clone(), day.clone()));
                let uncheckin_alert = !day_trips.is_empty()
                    && day_ci.is_none()
                    && day.as_str() <= today_iso.as_str();

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "checked_in": day_ci.is_some(),
                    "checkin_time": day_ci.map(|c| c.0.clone()),
                    "checkin_app_address": day_ci.map(|c| c.1.clone()).unwrap_or_default(),
                    "checkin_vehicle_address": day_ci.map(|c| c.2.clone()).unwrap_or_default(),
                    "uncheckin_alert": uncheckin_alert,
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
                "phone": crate::domain::crypto_vault::decrypt_phone(&drv.get::<String, _>("phone")),
                "license": drv.get::<String, _>("license_class"),
                "license_class": drv.get::<String, _>("license_class"),
                "langs": langs,
                "branch": drv.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                "defaultVehicleId": drv.get::<Option<String>, _>("default_vehicle_id"),
                "default_vehicle_id": drv.get::<Option<String>, _>("default_vehicle_id"),
                "default_plate": drv.get::<Option<String>, _>("plate_no"),
                "gps_lat": drv.get::<f64, _>("gps_lat"),
                "gps_lng": drv.get::<f64, _>("gps_lng"),
                "gps_address": drv.get::<String, _>("gps_address"),
                "checked_in_today": today_ci.is_some(),
                "checkin_time_today": today_ci.as_ref().map(|c| c.0.clone()),
                "checkin_app_address_today": today_ci.as_ref().map(|c| c.1.clone()).unwrap_or_default(),
                "checkin_vehicle_address_today": today_ci.as_ref().map(|c| c.2.clone()).unwrap_or_default(),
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

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT sub.* FROM (
                SELECT DISTINCT ON (v.id) v.id, v.plate_no, v.model_name, v.seats, v.min_license, v.idle_days, v.created_at,
                       br.code AS branch_code, d.id AS paired_driver_id, a.full_name AS paired_driver_name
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
            .push(" ORDER BY v.id ASC) sub ORDER BY REPLACE(sub.created_at, 'T', ' ') DESC, LENGTH(sub.id) DESC, sub.id DESC LIMIT ")
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let (total, vehicles) = tokio::try_join!(
            count_qb.build_query_scalar::<i64>().fetch_one(&state.db),
            list_qb.build().fetch_all(&state.db),
        )?;

        let veh_ids: Vec<String> = vehicles.iter().map(|r| r.get::<String, _>("id")).collect();
        let (all_maints, all_moffs, all_bks) = if veh_ids.is_empty() {
            (Vec::new(), Vec::new(), Vec::new())
        } else {
            tokio::try_join!(
                sqlx::query(
                    "SELECT vehicle_id, maint_type, from_date, to_date
                     FROM vehicle_maintenance_periods
                     WHERE vehicle_id = ANY($1) AND NOT (to_date < $2 OR from_date > $3)",
                )
                .bind(&veh_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT vehicle_id, off_date
                     FROM monthly_off_schedules
                     WHERE vehicle_id = ANY($1) AND off_date >= $2 AND off_date <= $3",
                )
                .bind(&veh_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT b.id, b.booking_no, b.vehicle_id, b.passenger_name, b.rental_type, b.status,
                            COALESCE(b.trip_step, 'WAITING') AS trip_step,
                            b.color_state, b.mail_sent, b.start_date, b.end_date,
                            b.start_time, b.end_time,
                            da.full_name AS driver_name
                     FROM bookings b
                     LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                     LEFT JOIN accounts da ON da.id = dp.account_id
                     WHERE b.vehicle_id = ANY($1)
                       AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                       AND NOT (b.end_date < $2 OR b.start_date > $3)
                     ORDER BY b.start_time ASC, b.booking_no ASC",
                )
                .bind(&veh_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
            )?
        };

        let mut maints_by_veh: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for m in all_maints {
            let vid: String = m.get("vehicle_id");
            maints_by_veh.entry(vid).or_default().push(m);
        }

        let mut veh_moff_set: std::collections::HashSet<(String, String)> =
            std::collections::HashSet::new();
        for mo in all_moffs {
            let vid: String = mo.get("vehicle_id");
            let od: String = mo.get("off_date");
            veh_moff_set.insert((vid, od));
        }

        let mut bks_by_veh: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for bk in all_bks {
            if let Some(vid) = bk.get::<Option<String>, _>("vehicle_id") {
                bks_by_veh.entry(vid).or_default().push(bk);
            }
        }

        let mut rows_json = Vec::with_capacity(vehicles.len());
        for veh in vehicles {
            let vid: String = veh.get("id");
            let maints = maints_by_veh.get(&vid);
            let bks = bks_by_veh.get(&vid);

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let maint_hit = maints.and_then(|ms| {
                    ms.iter().find(|m| {
                        let f: String = m.get("from_date");
                        let t: String = m.get("to_date");
                        day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                    })
                });
                let is_moff = veh_moff_set.contains(&(vid.clone(), day.clone()));

                let day_trips: Vec<serde_json::Value> = bks
                    .map(|list| {
                        list.iter()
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
                                    "tripStep": bk.get::<String, _>("trip_step").to_lowercase(),
                                    "colorState": bk.get::<String, _>("color_state").to_lowercase(),
                                    "mailSent": bk.get::<i64, _>("mail_sent") != 0,
                                    "startDate": bk.get::<String, _>("start_date"),
                                    "endDate": bk.get::<String, _>("end_date"),
                                    "start": bk.get::<String, _>("start_time"),
                                    "end": bk.get::<String, _>("end_time"),
                                    "driverName": bk.get::<Option<String>, _>("driver_name").unwrap_or_default(),
                                })
                            })
                            .collect()
                    })
                    .unwrap_or_default();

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
                "pairedDriverId": veh.get::<Option<String>, _>("paired_driver_id"),
                "paired_driver_id": veh.get::<Option<String>, _>("paired_driver_id"),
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
    let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(&state, sd, ed).await;

    let mut qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "SELECT sub.* FROM (
            SELECT DISTINCT ON (v.id) v.id, v.branch_id, v.created_at, b.code AS branch_code,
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
    qb.push(" ORDER BY v.id ASC, d.id ASC) sub ORDER BY REPLACE(sub.created_at, 'T', ' ') DESC, LENGTH(sub.id) DESC, sub.id DESC");

    let (vehicles, conflict_snap) = tokio::try_join!(
        async {
            qb.build()
                .fetch_all(&state.db)
                .await
                .map_err(ApiError::from)
        },
        DispatchConflictSnapshot::load(&state.db, sd, ed, st, et, None),
    )?;
    let mut available = Vec::new();

    for v in vehicles {
        let vid: String = v.get("id");
        if conflict_snap
            .check_resource_conflict(Some(&vid), None, None)
            .is_none()
        {
            let has_moff = conflict_snap.vehicle_has_monthly_off(&vid);
            let has_fixed_ct = conflict_snap.vehicle_has_any_fixed_contract(&vid);
            let paired_driver_id: Option<String> = v.get("paired_driver_id");
            let drv_on_leave = paired_driver_id
                .as_deref()
                .map(|did| conflict_snap.driver_has_any_leave_in_window(did))
                .unwrap_or(false);
            let same_day_trips = conflict_snap.vehicle_same_day_trips(&vid);

            let langs_csv = v
                .get::<Option<String>, _>("paired_driver_langs")
                .unwrap_or_default();
            let paired_langs: Vec<String> = langs_csv
                .split(',')
                .map(|s| s.trim().to_uppercase())
                .filter(|s| !s.is_empty())
                .collect();

            let source = if has_moff {
                "MONTHLY_OFF_POOL"
            } else if !has_fixed_ct && same_day_trips.is_empty() {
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
                "has_mo_pool": has_moff,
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
    pub exclude_calendar_id: Option<String>,
    pub include_driver_id: Option<String>,
    pub include_vehicle_id: Option<String>,
    pub customer_profile_id: Option<String>,
    pub requester_account_id: Option<String>,
    pub passenger_name: Option<String>,
    pub is_walk_in: Option<bool>,
    pub guest_phone: Option<String>,
    pub target_dates: Option<String>,
}

/// SCR_WEB_004 Modal — Lightweight lookup options dynamically computed for the modal's date/time slot
async fn get_dispatch_form_options(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DispatchFormOptionsQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    let sd = q
        .start_date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&today_iso);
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
    let excl_cal = q
        .exclude_calendar_id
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
         ORDER BY REPLACE(p.created_at, 'T', ' ') DESC, LENGTH(p.id) DESC, p.id DESC",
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
         ORDER BY REPLACE(a.created_at, 'T', ' ') DESC, LENGTH(a.id) DESC, a.id DESC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "name": r.get::<String, _>("full_name"),
            "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
            "dept_vi": r.get::<String, _>("dept_vi"),
            "dept_ja": r.get::<String, _>("dept_ja"),
            "dept_en": r.get::<String, _>("dept_en"),
            "companyCode": r.get::<String, _>("company_code"),
            "customerProfileId": r.get::<String, _>("customer_profile_id"),
        })
    })
    .collect();

    let valid_window = ed >= sd
        && match (parse_hhmm(st), parse_hhmm(et)) {
            (Ok(s), Ok(e)) => e > s,
            _ => false,
        };
    let (driver_rows, vehicle_rows, conflict_snap_opt) = tokio::try_join!(
        async {
            crate::db::query(
                "SELECT d.id, d.license_class, d.spoken_langs_csv, d.default_vehicle_id,
                        a.full_name, br.code AS branch_code, v.plate_no AS default_plate
                 FROM driver_profiles d
                 JOIN accounts a ON a.id = d.account_id
                 LEFT JOIN branches br ON br.id = d.branch_id
                 LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
                 WHERE a.status = 'ACTIVE'
                 ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC",
            )
            .fetch_all(&state.db)
            .await
            .map_err(ApiError::from)
        },
        async {
            crate::db::query(
                "SELECT v.id, v.plate_no, v.model_name, v.seats, v.min_license, br.code AS branch_code
                 FROM vehicles v
                 JOIN branches br ON br.id = v.branch_id
                 WHERE br.status = 'ACTIVE'
                 ORDER BY REPLACE(v.created_at, 'T', ' ') DESC, LENGTH(v.id) DESC, v.id DESC",
            )
            .fetch_all(&state.db)
            .await
            .map_err(ApiError::from)
        },
        async {
            if valid_window {
                DispatchConflictSnapshot::load(&state.db, sd, ed, st, et, excl)
                    .await
                    .map(|mut s| {
                        s.filter_window_dates(q.target_dates.as_deref());
                        Some(s)
                    })
            } else if ed >= sd {
                DispatchConflictSnapshot::load(&state.db, sd, ed, "00:00", "23:59", excl)
                    .await
                    .map(|mut s| {
                        s.filter_window_dates(q.target_dates.as_deref());
                        Some(s)
                    })
            } else {
                Ok(None)
            }
        }
    )?;

    let mut available_drivers = Vec::new();
    for dr in driver_rows {
        let did: String = dr.get("id");
        let is_included = inc_drv == Some(did.as_str());
        if !valid_window && ed >= sd {
            let has_all_leave = conflict_snap_opt
                .as_ref()
                .map(|s| s.driver_has_any_leave_in_window(&did))
                .unwrap_or(false);
            if has_all_leave && !is_included {
                continue;
            }
        }
        let conflict_detail = if valid_window {
            conflict_snap_opt.as_ref().and_then(|s| {
                s.check_resource_conflict(None, Some(&did), q.customer_profile_id.as_deref())
            })
        } else {
            None
        };
        let has_conflict = conflict_detail.is_some();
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
            "conflictReason": conflict_detail.unwrap_or_default(),
        }));
    }

    let mut available_vehicles = Vec::new();
    for vr in vehicle_rows {
        let vid: String = vr.get("id");
        let is_included = inc_veh == Some(vid.as_str());
        let conflict_detail = if valid_window {
            conflict_snap_opt.as_ref().and_then(|s| {
                s.check_resource_conflict(Some(&vid), None, q.customer_profile_id.as_deref())
            })
        } else {
            None
        };
        let ok = conflict_detail.is_none();
        if !ok && !is_included {
            continue;
        }
        let has_moff = conflict_snap_opt
            .as_ref()
            .map(|s| s.vehicle_has_monthly_off(&vid))
            .unwrap_or(false);
        available_vehicles.push(serde_json::json!({
            "id": vid,
            "plate": vr.get::<String, _>("plate_no"),
            "model": vr.get::<String, _>("model_name"),
            "seats": vr.get::<i64, _>("seats"),
            "minLicense": vr.get::<String, _>("min_license"),
            "branch": vr.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
            "hasMonthlyOff": has_moff,
            "hasConflict": !ok,
            "conflictReason": conflict_detail.unwrap_or_default(),
        }));
    }

    let passenger_conflict = if valid_window {
        let explicit_dates: Vec<&str> = q
            .target_dates
            .as_deref()
            .unwrap_or("")
            .split(',')
            .map(str::trim)
            .filter(|s| s.len() == 10)
            .collect();
        let found_pc = if !explicit_dates.is_empty() {
            let mut hit = None;
            for d_str in explicit_dates {
                if let Ok(Some(pc)) = detect_passenger_conflict_with_cal_exclusion(
                    &state.db,
                    q.customer_profile_id.as_deref(),
                    q.requester_account_id.as_deref(),
                    q.passenger_name.as_deref(),
                    q.is_walk_in.unwrap_or(false),
                    q.guest_phone.as_deref(),
                    d_str,
                    d_str,
                    st,
                    et,
                    excl,
                    excl_cal,
                )
                .await
                {
                    hit = Some(pc);
                    break;
                }
            }
            hit
        } else {
            detect_passenger_conflict_with_cal_exclusion(
                &state.db,
                q.customer_profile_id.as_deref(),
                q.requester_account_id.as_deref(),
                q.passenger_name.as_deref(),
                q.is_walk_in.unwrap_or(false),
                q.guest_phone.as_deref(),
                sd,
                ed,
                st,
                et,
                excl,
                excl_cal,
            )
            .await
            .ok()
            .flatten()
        };
        found_pc.map(|pc| {
            serde_json::json!({
                "booking_no": pc.booking_no,
                "date": pc.date,
                "start_time": pc.start_time,
                "end_time": pc.end_time,
                "passenger_name": pc.passenger_name,
                "status": pc.status,
            })
        })
    } else {
        None
    };

    Ok(api_ok(serde_json::json!({
        "corp_profiles": corp_profiles,
        "ind_profiles": ind_profiles,
        "corp_members": corp_members,
        "available_drivers": available_drivers,
        "available_vehicles": available_vehicles,
        "passenger_conflict": passenger_conflict
    })))
}

#[derive(Deserialize)]
pub struct DispatchSelectOptionsQuery {
    pub kind: String, // customer | member | driver | vehicle
    pub page: Option<i64>,
    pub per_page: Option<i64>,
    pub q: Option<String>,
    pub customer_profile_id: Option<String>,
    pub company_code: Option<String>,
    pub start_date: Option<String>,
    pub end_date: Option<String>,
    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub exclude_booking_id: Option<String>,
    pub include_driver_id: Option<String>,
    pub include_vehicle_id: Option<String>,
    pub ensure_value: Option<String>,
    pub target_dates: Option<String>,
}

async fn get_dispatch_select_options(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DispatchSelectOptionsQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(30).clamp(1, 100);
    let offset = (page - 1) * per_page;
    let kw = q.q.as_deref().unwrap_or("").trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let ensure_val = q
        .ensure_value
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let today_iso = state.today_iso();
    let sd = q
        .start_date
        .as_deref()
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso);
    let ed = q
        .end_date
        .as_deref()
        .filter(|s| !s.is_empty())
        .unwrap_or(sd);
    let st = q
        .start_time
        .as_deref()
        .filter(|s| !s.is_empty())
        .unwrap_or("07:30");
    let et = q
        .end_time
        .as_deref()
        .filter(|s| !s.is_empty())
        .unwrap_or("17:30");
    let excl = q
        .exclude_booking_id
        .as_deref()
        .filter(|s| !s.trim().is_empty());
    let valid_window = ed >= sd
        && match (parse_hhmm(st), parse_hhmm(et)) {
            (Ok(s), Ok(e)) => e > s,
            _ => false,
        };

    match q.kind.trim().to_lowercase().as_str() {
        "customer" => {
            let (kw_bidx, kw_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);
            let where_sql = "
                FROM customer_profiles p
                WHERE (? = ''
                       OR LOWER(p.code) LIKE ?
                       OR LOWER(p.name) LIKE ?
                       OR LOWER(p.phone) LIKE ?
                       OR p.phone_bidx = ?
                       OR p.phone_last4_bidx = ?
                       OR LOWER(p.email) LIKE ?
                       OR LOWER(p.address) LIKE ?
                       OR LOWER(p.id) LIKE ?)
            ";
            let total: i64 = crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
                .bind(&kw)
                .bind(&kw_like)
                .bind(&kw_like)
                .bind(&kw_like)
                .bind(&kw_bidx)
                .bind(&kw_l4)
                .bind(&kw_like)
                .bind(&kw_like)
                .bind(&kw_like)
                .fetch_one(&state.db)
                .await?;

            let rows = crate::db::query(&format!(
                "SELECT p.id, p.profile_type, p.code, p.name, p.phone,
                        (SELECT a.id FROM accounts a WHERE a.customer_profile_id = p.id ORDER BY a.role ASC LIMIT 1) AS primary_user_id
                 {}
                 ORDER BY REPLACE(p.created_at, 'T', ' ') DESC, LENGTH(p.id) DESC, p.id DESC
                 LIMIT ? OFFSET ?",
                where_sql
            ))
            .bind(&kw)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_bidx)
            .bind(&kw_l4)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(per_page)
            .bind(offset)
            .fetch_all(&state.db)
            .await?;

            let map_prof = |r: sqlx::postgres::PgRow| -> serde_json::Value {
                let ptype: String = r.get("profile_type");
                let pid: String = r.get("id");
                serde_json::json!({
                    "value": format!("PROF:{}", pid),
                    "id": pid,
                    "code": r.get::<String, _>("code"),
                    "name": r.get::<String, _>("name"),
                    "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                    "type": if ptype == "CORP" { "corp" } else { "individual" },
                    "primaryUserId": r.get::<Option<String>, _>("primary_user_id").unwrap_or_default(),
                })
            };

            let items: Vec<serde_json::Value> = rows.into_iter().map(map_prof).collect();
            let mut pinned: Option<serde_json::Value> = None;
            if let Some(ev) = ensure_val {
                let raw_pid = ev.strip_prefix("PROF:").unwrap_or(ev);
                if raw_pid != "WALKIN"
                    && !items
                        .iter()
                        .any(|it| it.get("id").and_then(|v| v.as_str()) == Some(raw_pid))
                {
                    if let Some(pr) = crate::db::query(
                        "SELECT p.id, p.profile_type, p.code, p.name, p.phone,
                                (SELECT a.id FROM accounts a WHERE a.customer_profile_id = p.id ORDER BY a.role ASC LIMIT 1) AS primary_user_id
                         FROM customer_profiles p
                         WHERE p.id = ? OR UPPER(p.code) = UPPER(?)
                         LIMIT 1",
                    )
                    .bind(raw_pid)
                    .bind(raw_pid)
                    .fetch_optional(&state.db)
                    .await?
                    {
                        pinned = Some(map_prof(pr));
                    }
                }
            }

            Ok(api_ok(serde_json::json!({
                "items": items,
                "total": total,
                "page": page,
                "per_page": per_page,
                "pinned": pinned,
            })))
        }
        "member" => {
            let cprof_filter = q.customer_profile_id.unwrap_or_default().trim().to_string();
            let ccode_filter = q.company_code.unwrap_or_default().trim().to_uppercase();
            let (kw_bidx, kw_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);
            let where_sql = "
                FROM accounts a
                JOIN customer_profiles p ON p.id = a.customer_profile_id
                WHERE p.profile_type = 'CORP'
                  AND a.role IN ('R03', 'R04')
                  AND a.status = 'ACTIVE'
                  AND (? = '' OR p.id = ?)
                  AND (? = '' OR UPPER(p.code) = ?)
                  AND (? = ''
                       OR LOWER(a.full_name) LIKE ?
                       OR LOWER(a.phone) LIKE ?
                       OR a.phone_bidx = ?
                       OR a.phone_last4_bidx = ?
                       OR LOWER(a.email) LIKE ?
                       OR LOWER(COALESCE(a.dept_vi, '')) LIKE ?
                       OR LOWER(a.id) LIKE ?
                       OR LOWER(p.code) LIKE ?)
            ";
            let total: i64 = crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
                .bind(&cprof_filter)
                .bind(&cprof_filter)
                .bind(&ccode_filter)
                .bind(&ccode_filter)
                .bind(&kw)
                .bind(&kw_like)
                .bind(&kw_like)
                .bind(&kw_bidx)
                .bind(&kw_l4)
                .bind(&kw_like)
                .bind(&kw_like)
                .bind(&kw_like)
                .bind(&kw_like)
                .fetch_one(&state.db)
                .await?;

            let rows = crate::db::query(&format!(
                "SELECT a.id, a.full_name, a.phone, a.email,
                        COALESCE(a.dept_vi, '') AS dept_vi,
                        COALESCE(a.dept_ja, '') AS dept_ja,
                        COALESCE(a.dept_en, '') AS dept_en,
                        p.code AS company_code, p.id AS customer_profile_id
                 {}
                 ORDER BY REPLACE(a.created_at, 'T', ' ') DESC, LENGTH(a.id) DESC, a.id DESC
                 LIMIT ? OFFSET ?",
                where_sql
            ))
            .bind(&cprof_filter)
            .bind(&cprof_filter)
            .bind(&ccode_filter)
            .bind(&ccode_filter)
            .bind(&kw)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_bidx)
            .bind(&kw_l4)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(per_page)
            .bind(offset)
            .fetch_all(&state.db)
            .await?;

            let map_mem = |r: sqlx::postgres::PgRow| -> serde_json::Value {
                serde_json::json!({
                    "id": r.get::<String, _>("id"),
                    "name": r.get::<String, _>("full_name"),
                    "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                    "email": r.get::<String, _>("email"),
                    "dept_vi": r.get::<String, _>("dept_vi"),
                    "dept_ja": r.get::<String, _>("dept_ja"),
                    "dept_en": r.get::<String, _>("dept_en"),
                    "companyCode": r.get::<String, _>("company_code"),
                    "customerProfileId": r.get::<String, _>("customer_profile_id"),
                })
            };

            let items: Vec<serde_json::Value> = rows.into_iter().map(map_mem).collect();
            let mut pinned: Option<serde_json::Value> = None;
            if let Some(ev) = ensure_val {
                if !items
                    .iter()
                    .any(|it| it.get("id").and_then(|v| v.as_str()) == Some(ev))
                {
                    if let Some(mr) = crate::db::query(
                        "SELECT a.id, a.full_name, a.phone, a.email,
                                COALESCE(a.dept_vi, '') AS dept_vi,
                                COALESCE(a.dept_ja, '') AS dept_ja,
                                COALESCE(a.dept_en, '') AS dept_en,
                                p.code AS company_code, p.id AS customer_profile_id
                         FROM accounts a
                         JOIN customer_profiles p ON p.id = a.customer_profile_id
                         WHERE a.id = ? LIMIT 1",
                    )
                    .bind(ev)
                    .fetch_optional(&state.db)
                    .await?
                    {
                        pinned = Some(map_mem(mr));
                    }
                }
            }

            Ok(api_ok(serde_json::json!({
                "items": items,
                "total": total,
                "page": page,
                "per_page": per_page,
                "pinned": pinned,
            })))
        }
        "driver" => {
            let opt_cprof = q
                .customer_profile_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let inc_drv = q
                .include_driver_id
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .or(ensure_val)
                .unwrap_or("");
            let (kw_bidx, kw_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);
            let where_sql = "
                FROM driver_profiles d
                JOIN accounts a ON a.id = d.account_id
                LEFT JOIN branches br ON br.id = d.branch_id
                LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
                WHERE (a.status = 'ACTIVE' OR d.id = ?)
                  AND (? = ''
                       OR LOWER(a.full_name) LIKE ?
                       OR LOWER(d.id) LIKE ?
                       OR LOWER(a.phone) LIKE ?
                       OR a.phone_bidx = ?
                       OR a.phone_last4_bidx = ?
                       OR LOWER(d.license_class) LIKE ?
                       OR LOWER(d.spoken_langs_csv) LIKE ?
                       OR LOWER(COALESCE(v.plate_no, '')) LIKE ?
                       OR LOWER(COALESCE(br.code, '')) LIKE ?)
            ";

            let rows_sql = format!(
                "SELECT d.id, d.license_class, d.spoken_langs_csv, d.default_vehicle_id,
                        a.full_name, a.phone, br.code AS branch_code, v.plate_no AS default_plate,
                        COUNT(*) OVER() AS total_count
                 {}
                 ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC
                 LIMIT ? OFFSET ?",
                where_sql
            );

            let (rows, conflict_snap_opt) = tokio::try_join!(
                async {
                    crate::db::query(&rows_sql)
                        .bind(inc_drv)
                        .bind(&kw)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(&kw_bidx)
                        .bind(&kw_l4)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(per_page)
                        .bind(offset)
                        .fetch_all(&state.db)
                        .await
                        .map_err(ApiError::from)
                },
                async {
                    if valid_window {
                        DispatchConflictSnapshot::load(&state.db, sd, ed, st, et, excl)
                            .await
                            .map(|mut s| {
                                s.filter_window_dates(q.target_dates.as_deref());
                                Some(s)
                            })
                    } else {
                        Ok(None)
                    }
                }
            )?;

            let total: i64 = if let Some(first) = rows.first() {
                first.get("total_count")
            } else if offset == 0 {
                0
            } else {
                crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
                    .bind(inc_drv)
                    .bind(&kw)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .bind(&kw_bidx)
                    .bind(&kw_l4)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .fetch_one(&state.db)
                    .await?
            };

            let map_drv_row = |dr: sqlx::postgres::PgRow| -> serde_json::Value {
                let did: String = dr.get("id");
                let conflict_detail = conflict_snap_opt.as_ref().and_then(|snap| {
                    snap.check_resource_conflict(None, Some(&did), opt_cprof)
                });
                let csv: String = dr.get("spoken_langs_csv");
                let langs: Vec<String> = csv
                    .split(',')
                    .map(|s| s.trim().to_uppercase())
                    .filter(|s| !s.is_empty())
                    .collect();
                serde_json::json!({
                    "id": did,
                    "name": dr.get::<String, _>("full_name"),
                    "phone": crate::domain::crypto_vault::decrypt_phone(&dr.get::<String, _>("phone")),
                    "license": dr.get::<String, _>("license_class"),
                    "langs": langs,
                    "branch": dr.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                    "defaultVeh": dr.get::<Option<String>, _>("default_vehicle_id").unwrap_or_default(),
                    "defaultPlate": dr.get::<Option<String>, _>("default_plate").unwrap_or_default(),
                    "hasConflict": conflict_detail.is_some(),
                    "conflictReason": conflict_detail.unwrap_or_default(),
                })
            };

            let items: Vec<serde_json::Value> = rows.into_iter().map(&map_drv_row).collect();
            let mut pinned: Option<serde_json::Value> = None;
            if let Some(ev) = ensure_val {
                if !items
                    .iter()
                    .any(|it| it.get("id").and_then(|v| v.as_str()) == Some(ev))
                {
                    if let Some(dr) = crate::db::query(
                        "SELECT d.id, d.license_class, d.spoken_langs_csv, d.default_vehicle_id,
                                a.full_name, a.phone, br.code AS branch_code, v.plate_no AS default_plate
                         FROM driver_profiles d
                         JOIN accounts a ON a.id = d.account_id
                         LEFT JOIN branches br ON br.id = d.branch_id
                         LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
                         WHERE d.id = ? LIMIT 1",
                    )
                    .bind(ev)
                    .fetch_optional(&state.db)
                    .await?
                    {
                        pinned = Some(map_drv_row(dr));
                    }
                }
            }

            Ok(api_ok(serde_json::json!({
                "items": items,
                "total": total,
                "page": page,
                "per_page": per_page,
                "pinned": pinned,
            })))
        }
        "vehicle" => {
            let opt_cprof = q
                .customer_profile_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let inc_veh = q
                .include_vehicle_id
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .or(ensure_val)
                .unwrap_or("");
            let where_sql = "
                FROM vehicles v
                JOIN branches br ON br.id = v.branch_id
                WHERE (br.status = 'ACTIVE' OR v.id = ?)
                  AND (? = ''
                       OR LOWER(v.plate_no) LIKE ?
                       OR LOWER(v.model_name) LIKE ?
                       OR LOWER(v.id) LIKE ?
                       OR LOWER(v.min_license) LIKE ?
                       OR LOWER(br.code) LIKE ?)
            ";

            let rows_sql = format!(
                "SELECT v.id, v.plate_no, v.model_name, v.seats, v.min_license, br.code AS branch_code,
                        COALESCE(v.inspection_expiry_date, '') AS inspection_expiry_date,
                        COUNT(*) OVER() AS total_count
                 {}
                 ORDER BY REPLACE(v.created_at, 'T', ' ') DESC, LENGTH(v.id) DESC, v.id DESC
                 LIMIT ? OFFSET ?",
                where_sql
            );

            let (rows, conflict_snap_opt, active_today_iso) = tokio::try_join!(
                async {
                    crate::db::query(&rows_sql)
                        .bind(inc_veh)
                        .bind(&kw)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(&kw_like)
                        .bind(per_page)
                        .bind(offset)
                        .fetch_all(&state.db)
                        .await
                        .map_err(ApiError::from)
                },
                async {
                    if valid_window {
                        DispatchConflictSnapshot::load(&state.db, sd, ed, st, et, excl)
                            .await
                            .map(|mut s| {
                                s.filter_window_dates(q.target_dates.as_deref());
                                Some(s)
                            })
                    } else if ed >= sd {
                        DispatchConflictSnapshot::load(&state.db, sd, ed, "00:00", "23:59", excl)
                            .await
                            .map(|mut s| {
                                s.filter_window_dates(q.target_dates.as_deref());
                                Some(s)
                            })
                    } else {
                        Ok(None)
                    }
                },
                async { Ok(state.active_today_iso().await) }
            )?;

            let total: i64 = if let Some(first) = rows.first() {
                first.get("total_count")
            } else if offset == 0 {
                0
            } else {
                crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
                    .bind(inc_veh)
                    .bind(&kw)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .bind(&kw_like)
                    .fetch_one(&state.db)
                    .await?
            };

            let map_veh_row = |vr: sqlx::postgres::PgRow| -> serde_json::Value {
                let vid: String = vr.get("id");
                let insp_exp: String = vr.get("inspection_expiry_date");
                let (insp_days_left, insp_status) =
                    crate::routes::vehicles::compute_inspection_status(&insp_exp, &active_today_iso);
                let conflict_detail = if valid_window {
                    conflict_snap_opt.as_ref().and_then(|snap| {
                        snap.check_resource_conflict(Some(&vid), None, opt_cprof)
                    })
                } else {
                    None
                };
                let has_moff = conflict_snap_opt
                    .as_ref()
                    .map(|snap| snap.vehicle_has_monthly_off(&vid))
                    .unwrap_or(false);
                serde_json::json!({
                    "id": vid,
                    "plate": vr.get::<String, _>("plate_no"),
                    "model": vr.get::<String, _>("model_name"),
                    "seats": vr.get::<i64, _>("seats"),
                    "minLicense": vr.get::<String, _>("min_license"),
                    "branch": vr.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                    "inspectionExpiryDate": insp_exp,
                    "inspectionDaysLeft": insp_days_left,
                    "inspectionStatus": insp_status,
                    "hasMonthlyOff": has_moff,
                    "hasConflict": conflict_detail.is_some(),
                    "conflictReason": conflict_detail.unwrap_or_default(),
                })
            };

            let items: Vec<serde_json::Value> = rows.into_iter().map(&map_veh_row).collect();
            let mut pinned: Option<serde_json::Value> = None;
            if let Some(ev) = ensure_val {
                if !items
                    .iter()
                    .any(|it| it.get("id").and_then(|v| v.as_str()) == Some(ev))
                {
                    if let Some(vr) = crate::db::query(
                        "SELECT v.id, v.plate_no, v.model_name, v.seats, v.min_license, br.code AS branch_code,
                                COALESCE(v.inspection_expiry_date, '') AS inspection_expiry_date
                         FROM vehicles v
                         LEFT JOIN branches br ON br.id = v.branch_id
                         WHERE v.id = ? LIMIT 1",
                    )
                    .bind(ev)
                    .fetch_optional(&state.db)
                    .await?
                    {
                        pinned = Some(map_veh_row(vr));
                    }
                }
            }

            Ok(api_ok(serde_json::json!({
                "items": items,
                "total": total,
                "page": page,
                "per_page": per_page,
                "pinned": pinned,
            })))
        }
        _ => Err(ApiError::bad_request("MSG-COM-E01")),
    }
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
                COALESCE(NULLIF(b.guest_phone, ''), NULLIF(ra.phone, ''), NULLIF(c.phone, ''), '') AS resolved_guest_phone,
                ct.id AS contract_code, ct.name AS contract_name,
                ct.start_date AS contract_start, ct.end_date AS contract_end,
                ct.rental_model AS contract_model
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN accounts ra ON ra.id = b.requester_account_id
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
    let route_vi_val: String = r.get("route_vi");
    let (pickup_text, pickup_lat, pickup_lng, dropoff_text, dropoff_lat, dropoff_lng) =
        extract_or_derive_pickup_dropoff(&r, &route_vi_val);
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
        "guest_phone": crate::domain::crypto_vault::decrypt_phone(
            &r.try_get::<String, _>("resolved_guest_phone")
                .unwrap_or_else(|_| r.get::<String, _>("guest_phone")),
        ),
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
        "route_vi": route_vi_val,
        "route_ja": r.get::<String, _>("route_ja"),
        "route_en": r.get::<String, _>("route_en"),
        "pickup_text": pickup_text,
        "pickup_lat": pickup_lat,
        "pickup_lng": pickup_lng,
        "dropoff_text": dropoff_text,
        "dropoff_lat": dropoff_lat,
        "dropoff_lng": dropoff_lng,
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
    pub pickup_text: Option<String>,
    pub pickup_lat: Option<f64>,
    pub pickup_lng: Option<f64>,
    pub dropoff_text: Option<String>,
    pub dropoff_lat: Option<f64>,
    pub dropoff_lng: Option<f64>,
    pub route_vi: Option<String>,
    pub maps_url: Option<String>,
    pub target_dates: Option<Vec<String>>,
    pub source_calendar_id: Option<String>,
}

async fn resolve_account_for_customer_passenger(
    pool: &sqlx::PgPool,
    customer_profile_id: Option<&str>,
    passenger_name: &str,
) -> Option<String> {
    let cprof = customer_profile_id.map(str::trim).filter(|s| !s.is_empty())?;
    let pax_clean = passenger_name.trim();
    crate::db::query_scalar::<_, String>(
        "SELECT a.id
         FROM accounts a
         JOIN customer_profiles cp ON cp.id = a.customer_profile_id
         WHERE a.customer_profile_id = ?
           AND a.status = 'ACTIVE'
           AND (
               (? != '' AND LOWER(TRIM(a.full_name)) = LOWER(?))
               OR cp.profile_type = 'INDIVIDUAL'
           )
         ORDER BY CASE WHEN ? != '' AND LOWER(TRIM(a.full_name)) = LOWER(?) THEN 0 ELSE 1 END ASC,
                  a.role ASC,
                  a.id ASC
         LIMIT 1",
    )
    .bind(cprof)
    .bind(pax_clean)
    .bind(pax_clean)
    .bind(pax_clean)
    .bind(pax_clean)
    .fetch_optional(pool)
    .await
    .ok()
    .flatten()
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
    let _ = booking_no;
    let _ = crate::routes::chat::upsert_three_party_chat_room(
        &state.db,
        Some(booking_id),
        requester_account_id,
        passenger_name,
        driver_id,
        vehicle_id,
        is_bu,
    )
    .await?;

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

    // Optional explicit weekday-filtered schedule dates (e.g. T2–T6, T2–T7, Cả tuần, Đến cuối tháng)
    let mut explicit_day_windows: Vec<(String, String, chrono::NaiveDate, chrono::NaiveDate)> = Vec::new();
    if let Some(ref raw_dates) = req.target_dates {
        let mut uniq: Vec<String> = Vec::new();
        for raw_d in raw_dates {
            let clean = raw_d.trim();
            if clean.is_empty() {
                continue;
            }
            if !uniq.iter().any(|x| x == clean) {
                uniq.push(clean.to_string());
            }
        }
        uniq.sort();
        if uniq.len() > 120 {
            return Err(ApiError::bad_request_detail(
                "MSG-COM-E02",
                "Số ngày tạo lịch hàng loạt tối đa 120 ngày mỗi lần.",
            ));
        }
        for d in uniq {
            let (dt_s, dt_e) = validate_date_range(&d, &d)?;
            explicit_day_windows.push((d.clone(), d, dt_s, dt_e));
        }
    }
    let effective_windows: Vec<(String, String, chrono::NaiveDate, chrono::NaiveDate)> =
        if !explicit_day_windows.is_empty() {
            explicit_day_windows
        } else {
            vec![(sd.to_string(), ed.to_string(), sd_dt, ed_dt)]
        };

    let _mutation_guard = state.schedule_mutation_lock.lock().await;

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
            for (_, _, w_sd_dt, w_ed_dt) in &effective_windows {
                validate_within_contract(*w_sd_dt, &c_start, &c_end, chk_wdays)?;
                validate_within_contract(*w_ed_dt, &c_start, &c_end, chk_wdays)?;
            }
        }
    }

    let vid = req.vehicle_id.as_deref().filter(|s| !s.trim().is_empty());
    let did = req.driver_id.as_deref().filter(|s| !s.trim().is_empty());
    let resolved_req_acc_owned = if req.is_walk_in {
        None
    } else if let Some(explicit_acc) = req
        .requester_account_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        Some(explicit_acc.to_string())
    } else {
        resolve_account_for_customer_passenger(
            &state.db,
            req.customer_profile_id.as_deref(),
            req.passenger_name.trim(),
        )
        .await
    };
    let req_acc = resolved_req_acc_owned.as_deref();
    let src_cal_id = req
        .source_calendar_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    let (status, color_state, msg_code) = if req.save_as_draft {
        for (w_sd, w_ed, _, _) in &effective_windows {
            check_booking_conflicts(
                &state.db,
                &BookingConflictParams {
                    vehicle_id: None,
                    driver_id: None,
                    customer_profile_id: req.customer_profile_id.as_deref(),
                    requester_account_id: req_acc,
                    passenger_name: Some(req.passenger_name.trim()),
                    is_walk_in: req.is_walk_in,
                    guest_phone: req.guest_phone.as_deref(),
                    contract_id: req.contract_id.as_deref(),
                    rental_type: Some(rtype_norm),
                    start_date: w_sd,
                    end_date: w_ed,
                    start_time: req.start_time.trim(),
                    end_time: req.end_time.trim(),
                    exclude_booking_id: None,
                    exclude_calendar_id: src_cal_id,
                },
            )
            .await?;
        }
        ("DRAFT", "YELLOW", "MSG-WEB-S04")
    } else {
        if vid.is_none() || did.is_none() {
            return Err(ApiError::bad_request_detail(
                "MSG-COM-E01",
                "driver_id and vehicle_id are required to confirm dispatch",
            ));
        }
        for (w_sd, w_ed, _, _) in &effective_windows {
            check_booking_conflicts(
                &state.db,
                &BookingConflictParams {
                    vehicle_id: vid,
                    driver_id: did,
                    customer_profile_id: req.customer_profile_id.as_deref(),
                    requester_account_id: req_acc,
                    passenger_name: Some(req.passenger_name.trim()),
                    is_walk_in: req.is_walk_in,
                    guest_phone: req.guest_phone.as_deref(),
                    contract_id: req.contract_id.as_deref(),
                    rental_type: Some(rtype_norm),
                    start_date: w_sd,
                    end_date: w_ed,
                    start_time: req.start_time.trim(),
                    end_time: req.end_time.trim(),
                    exclude_booking_id: None,
                    exclude_calendar_id: src_cal_id,
                },
            )
            .await?;
        }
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
    let branch_id = resolve_branch_id(&state.db, req.branch_id.as_deref()).await?;
    let rtype = rtype_norm;
    let pickup_txt = req.pickup_text.as_deref().unwrap_or("").trim().to_string();
    let dropoff_txt = req.dropoff_text.as_deref().unwrap_or("").trim().to_string();
    let p_lat = req.pickup_lat.filter(|v| v.is_finite());
    let p_lng = req.pickup_lng.filter(|v| v.is_finite());
    let d_lat = req.dropoff_lat.filter(|v| v.is_finite());
    let d_lng = req.dropoff_lng.filter(|v| v.is_finite());

    let composed_route = if !pickup_txt.is_empty() && !dropoff_txt.is_empty() {
        format!("{} → {}", pickup_txt, dropoff_txt)
    } else if !pickup_txt.is_empty() {
        pickup_txt.clone()
    } else if !dropoff_txt.is_empty() {
        dropoff_txt.clone()
    } else {
        req.route_vi.as_deref().unwrap_or("").trim().to_string()
    };
    let route = composed_route.as_str();
    let (final_pickup_txt, final_dropoff_txt) = if pickup_txt.is_empty() && dropoff_txt.is_empty() && !route.is_empty() {
        let stops = split_multi_stop_route(route);
        let p = stops.first().cloned().unwrap_or_default();
        let d = if stops.len() > 1 { stops[1..].join(" → ") } else { String::new() };
        (p, d)
    } else {
        (pickup_txt, dropoff_txt)
    };

    let glang = match req.guest_lang.as_deref().map(|s| s.trim().to_lowercase()).as_deref() {
        Some("ja") => "ja",
        Some("en") => "en",
        _ => "vi",
    };

    let effective_maps_url = build_maps_url_for_pickup_dropoff(
        req.maps_url.as_deref(),
        &final_pickup_txt,
        p_lat,
        p_lng,
        &final_dropoff_txt,
        d_lat,
        d_lng,
        route,
    );
    let (url_orig, url_dest) = parse_origin_dest_coords_from_maps_url(&effective_maps_url);
    let final_p_lat = p_lat.or_else(|| url_orig.map(|c| c.0));
    let final_p_lng = p_lng.or_else(|| url_orig.map(|c| c.1));
    let final_d_lat = d_lat.or_else(|| url_dest.map(|c| c.0));
    let final_d_lng = d_lng.or_else(|| url_dest.map(|c| c.1));

    let mut effective_guest_phone = req.guest_phone.as_deref().unwrap_or("").trim().to_string();
    if effective_guest_phone.is_empty() {
        if let Some(acc_id) = req_acc {
            if let Ok(Some(p)) = crate::db::query_scalar::<_, String>(
                "SELECT COALESCE(phone, '') FROM accounts WHERE id = ?",
            )
            .bind(acc_id)
            .fetch_optional(&state.db)
            .await
            {
                if !p.trim().is_empty() {
                    effective_guest_phone = p.trim().to_string();
                }
            }
        }
    }
    if effective_guest_phone.is_empty() {
        if let Some(cp_id) = req.customer_profile_id.as_deref().filter(|s| !s.is_empty()) {
            if let Ok(Some(p)) = crate::db::query_scalar::<_, String>(
                "SELECT COALESCE(phone, '') FROM customer_profiles WHERE id = ?",
            )
            .bind(cp_id)
            .fetch_optional(&state.db)
            .await
            {
                if !p.trim().is_empty() {
                    effective_guest_phone = p.trim().to_string();
                }
            }
        }
    }
    effective_guest_phone = crate::domain::crypto_vault::encrypt_phone(&effective_guest_phone)?;

    let mut created_ids = Vec::with_capacity(effective_windows.len());
    let mut created_nos = Vec::with_capacity(effective_windows.len());

    for (w_sd, w_ed, _, _) in &effective_windows {
        let booking_no = next_booking_no(&state.db, prefix, w_sd).await?;
        let id = format!("BK-{}", Uuid::new_v4());

        crate::db::query(
            "INSERT INTO bookings (
                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                start_date, end_date, start_time, end_time, requested_seats,
                driver_id, vehicle_id, is_substitute_bu, color_state, status, trip_step,
                payment_type, cash_amount_vnd, flight_info,
                pickup_text, pickup_lat, pickup_lng, dropoff_text, dropoff_lat, dropoff_lng,
                route_vi, route_ja, route_en, maps_url
             ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'WAITING', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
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
        .bind(&effective_guest_phone)
        .bind(req.guest_email.as_deref().unwrap_or(""))
        .bind(glang)
        .bind(w_sd)
        .bind(w_ed)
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
        .bind(&final_pickup_txt)
        .bind(final_p_lat)
        .bind(final_p_lng)
        .bind(&final_dropoff_txt)
        .bind(final_d_lat)
        .bind(final_d_lng)
        .bind(route)
        .bind(route)
        .bind(route)
        .bind(&effective_maps_url)
        .execute(&state.db)
        .await?;

        // Link source_calendar_id (or any matching unlinked customer_calendar_schedules on this date/time)
        // so converting/dispatching a customer's plan never leaves an unlinked duplicate schedule!
        if let Some(cal_id) = src_cal_id {
            let _ = crate::db::query(
                "UPDATE customer_calendar_schedules
                 SET linked_booking_id = ?,
                     assigned_driver_id = COALESCE(?, assigned_driver_id),
                     assigned_vehicle_id = COALESCE(?, assigned_vehicle_id)
                 WHERE id = ?
                   AND schedule_date BETWEEN ? AND ?",
            )
            .bind(&id)
            .bind(did)
            .bind(vid)
            .bind(cal_id)
            .bind(w_sd)
            .bind(w_ed)
            .execute(&state.db)
            .await;
        }
        if !req.is_walk_in {
            let cprof_clean = req.customer_profile_id.as_deref().unwrap_or("").trim();
            let pax_clean = req.passenger_name.trim();
            let _ = crate::db::query(
                "UPDATE customer_calendar_schedules
                 SET linked_booking_id = ?,
                     assigned_driver_id = COALESCE(?, assigned_driver_id),
                     assigned_vehicle_id = COALESCE(?, assigned_vehicle_id)
                 WHERE linked_booking_id IS NULL
                   AND status != 'CANCELLED'
                   AND schedule_date BETWEEN ? AND ?
                   AND start_time < ?
                   AND end_time > ?
                   AND (
                       (? IS NOT NULL AND owner_account_id = ?)
                       OR (? != '' AND customer_profile_id = ? AND LOWER(TRIM(passenger_name)) = LOWER(?))
                   )",
            )
            .bind(&id)
            .bind(did)
            .bind(vid)
            .bind(w_sd)
            .bind(w_ed)
            .bind(req.end_time.trim())
            .bind(req.start_time.trim())
            .bind(req_acc)
            .bind(req_acc)
            .bind(cprof_clean)
            .bind(cprof_clean)
            .bind(pax_clean)
            .execute(&state.db)
            .await;
        }

        created_ids.push(id);
        created_nos.push(booking_no);
    }

    let first_id = created_ids.first().cloned().unwrap_or_default();
    let first_no = created_nos.first().cloned().unwrap_or_default();

    if status == "CONFIRMED" && !first_id.is_empty() {
        ensure_trip_chat_room(
            &state,
            &first_id,
            &first_no,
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
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });
    if status != "DRAFT" && !first_id.is_empty() {
        notify_booking_lifecycle_event(
            &state,
            &first_id,
            if req.is_substitute_bu { "SUB_ASSIGNED" } else { "NEW_TRIP" },
            None,
            false,
        )
        .await;
    }

    Ok(api_ok_msg(
        msg_code,
        serde_json::json!({
            "id": first_id,
            "booking_no": first_no,
            "status": status,
            "created_count": created_ids.len(),
            "booking_ids": created_ids,
            "booking_nos": created_nos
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
    let _mutation_guard = state.schedule_mutation_lock.lock().await;
    let existing = crate::db::query(
        "SELECT booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, status, is_substitute_bu, route_vi, route_ja, route_en, guest_lang,
                guest_phone, driver_id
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
    let orig_driver_id: Option<String> = existing.get("driver_id");
    let orig_is_bu: bool = existing.get::<i64, _>("is_substitute_bu") != 0;
    let orig_route_vi: String = existing.get("route_vi");
    let orig_route_ja: String = existing.get("route_ja");
    let orig_route_en: String = existing.get("route_en");
    let orig_guest_lang: String = existing.get("guest_lang");
    let orig_guest_phone = crate::domain::crypto_vault::decrypt_phone(
        &existing.get::<String, _>("guest_phone"),
    );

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
    let mut eff_req_acc_id = if req.is_walk_in {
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
    if !req.is_walk_in && eff_req_acc_id.is_none() {
        eff_req_acc_id = resolve_account_for_customer_passenger(
            &state.db,
            eff_customer_id.as_deref(),
            req.passenger_name.trim(),
        )
        .await;
    }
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
    let eff_is_bu = req.is_substitute_bu
        || orig_status == "NEED_SUB"
        || (orig_is_bu && orig_status == "SUB_ASSIGNED");

    let eff_guest_phone_ref = req
        .guest_phone
        .as_deref()
        .unwrap_or(orig_guest_phone.as_str());

    let (status, color_state, msg_code) = if req.save_as_draft {
        check_booking_conflicts(
            &state.db,
            &BookingConflictParams {
                vehicle_id: None,
                driver_id: None,
                customer_profile_id: eff_customer_id.as_deref(),
                requester_account_id: eff_req_acc_id.as_deref(),
                passenger_name: Some(req.passenger_name.trim()),
                is_walk_in: req.is_walk_in,
                guest_phone: Some(eff_guest_phone_ref),
                contract_id: eff_contract_id.as_deref(),
                rental_type: Some(eff_rental_type),
                start_date: sd,
                end_date: ed,
                start_time: req.start_time.trim(),
                end_time: req.end_time.trim(),
                exclude_booking_id: Some(&id),
                exclude_calendar_id: None,
            },
        )
        .await?;
        ("DRAFT", "YELLOW", "MSG-WEB-S04")
    } else {
        if orig_status != "PENDING_CORP" && (vid.is_none() || did.is_none()) {
            return Err(ApiError::bad_request_detail(
                "MSG-COM-E01",
                "driver_id and vehicle_id are required to confirm dispatch",
            ));
        }
        check_booking_conflicts(
            &state.db,
            &BookingConflictParams {
                vehicle_id: vid,
                driver_id: did,
                customer_profile_id: eff_customer_id.as_deref(),
                requester_account_id: eff_req_acc_id.as_deref(),
                passenger_name: Some(req.passenger_name.trim()),
                is_walk_in: req.is_walk_in,
                guest_phone: Some(eff_guest_phone_ref),
                contract_id: eff_contract_id.as_deref(),
                rental_type: Some(eff_rental_type),
                start_date: sd,
                end_date: ed,
                start_time: req.start_time.trim(),
                end_time: req.end_time.trim(),
                exclude_booking_id: Some(&id),
                exclude_calendar_id: None,
            },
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
            "PENDING_CORP" if vid.is_none() || did.is_none() => "PENDING_CORP",
            "COMPLETED" => "COMPLETED",
            "IN_PROGRESS" => "IN_PROGRESS",
            _ => if eff_is_bu { "SUB_ASSIGNED" } else { "CONFIRMED" },
        };
        (st, col, "MSG-WEB-S01")
    };

    let has_explicit_endpoints = req.pickup_text.is_some() || req.dropoff_text.is_some();
    let pickup_txt = req.pickup_text.as_deref().unwrap_or("").trim().to_string();
    let dropoff_txt = req.dropoff_text.as_deref().unwrap_or("").trim().to_string();
    let p_lat = req.pickup_lat.filter(|v| v.is_finite());
    let p_lng = req.pickup_lng.filter(|v| v.is_finite());
    let d_lat = req.dropoff_lat.filter(|v| v.is_finite());
    let d_lng = req.dropoff_lng.filter(|v| v.is_finite());

    let composed_route = if has_explicit_endpoints {
        if !pickup_txt.is_empty() && !dropoff_txt.is_empty() {
            format!("{} → {}", pickup_txt, dropoff_txt)
        } else if !pickup_txt.is_empty() {
            pickup_txt.clone()
        } else {
            dropoff_txt.clone()
        }
    } else {
        req.route_vi.as_deref().unwrap_or(&orig_route_vi).trim().to_string()
    };
    let route_vi = composed_route.as_str();
    let (final_pickup_txt, final_dropoff_txt) = if !has_explicit_endpoints && !route_vi.is_empty() {
        let stops = split_multi_stop_route(route_vi);
        let p = stops.first().cloned().unwrap_or_default();
        let d = if stops.len() > 1 { stops[1..].join(" → ") } else { String::new() };
        (p, d)
    } else {
        (pickup_txt, dropoff_txt)
    };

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

    let effective_maps_url = build_maps_url_for_pickup_dropoff(
        req.maps_url.as_deref(),
        &final_pickup_txt,
        p_lat,
        p_lng,
        &final_dropoff_txt,
        d_lat,
        d_lng,
        route_vi,
    );
    let (url_orig, url_dest) = parse_origin_dest_coords_from_maps_url(&effective_maps_url);
    let final_p_lat = p_lat.or_else(|| url_orig.map(|c| c.0));
    let final_p_lng = p_lng.or_else(|| url_orig.map(|c| c.1));
    let final_d_lat = d_lat.or_else(|| url_dest.map(|c| c.0));
    let final_d_lng = d_lng.or_else(|| url_dest.map(|c| c.1));

    let enc_opt_guest_phone = match req.guest_phone.as_deref() {
        Some(gp) => Some(crate::domain::crypto_vault::encrypt_phone(gp)?),
        None => None,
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
             pickup_text = ?, pickup_lat = ?, pickup_lng = ?,
             dropoff_text = ?, dropoff_lat = ?, dropoff_lng = ?,
             route_vi = ?, route_ja = ?, route_en = ?, maps_url = ?
         WHERE id = ?",
    )
    .bind(&eff_branch_id)
    .bind(&eff_contract_id)
    .bind(&eff_customer_id)
    .bind(&eff_req_acc_id)
    .bind(eff_rental_type)
    .bind(if req.is_walk_in { 1 } else { 0 })
    .bind(enc_opt_guest_phone.as_deref())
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
    .bind(&final_pickup_txt)
    .bind(final_p_lat)
    .bind(final_p_lng)
    .bind(&final_dropoff_txt)
    .bind(final_d_lat)
    .bind(final_d_lng)
    .bind(route_vi)
    .bind(route_ja)
    .bind(route_en)
    .bind(&effective_maps_url)
    .bind(&id)
    .execute(&state.db)
    .await?;

    // Reverse-sync any linked customer_calendar_schedules entry so Customer Calendar & Dispatch Board never drift!
    let cal_synced = crate::db::query(
        "UPDATE customer_calendar_schedules
         SET schedule_date = ?, start_time = ?, end_time = ?,
             assigned_driver_id = ?, assigned_vehicle_id = ?,
             route_text = CASE WHEN ? != '' THEN ? ELSE route_text END,
             maps_url = CASE WHEN ? != '' THEN ? ELSE maps_url END,
             updated_at = TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US')
         WHERE linked_booking_id = ? AND status != 'CANCELLED'",
    )
    .bind(sd)
    .bind(req.start_time.trim())
    .bind(req.end_time.trim())
    .bind(did)
    .bind(vid)
    .bind(route_vi)
    .bind(route_vi)
    .bind(&effective_maps_url)
    .bind(&effective_maps_url)
    .bind(&id)
    .execute(&state.db)
    .await?;
    if cal_synced.rows_affected() > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "calendar_schedules".to_string(),
        });
    }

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
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });
    let upd_kind = if matches!(status, "DRAFT" | "PENDING_CORP") {
        "DRAFT_SAVED"
    } else if (status == "SUB_ASSIGNED" && orig_status != "SUB_ASSIGNED") || orig_status == "NEED_SUB" {
        "SUB_ASSIGNED"
    } else if matches!(orig_status.as_str(), "DRAFT" | "PENDING_CORP")
        && matches!(status, "CONFIRMED" | "SUB_ASSIGNED")
    {
        "NEW_TRIP"
    } else if orig_driver_id.as_deref() != did && did.is_some() {
        "NEW_TRIP"
    } else {
        "TRIP_UPDATED"
    };
    let prev_removed_driver = match (orig_driver_id.as_deref(), did) {
        (Some(old_d), Some(new_d)) if !old_d.is_empty() && old_d != new_d => Some(old_d),
        (Some(old_d), None) if !old_d.is_empty() => Some(old_d),
        _ => None,
    };
    if upd_kind != "DRAFT_SAVED" || prev_removed_driver.is_some() {
        notify_booking_lifecycle_event(&state, &id, upd_kind, prev_removed_driver, false).await;
    }

    Ok(api_ok_msg(
        msg_code,
        serde_json::json!({
            "id": id,
            "booking_no": booking_no,
            "status": status
        }),
    ))
}

#[derive(Deserialize)]
pub struct BatchCancelBookingsReq {
    pub ids: Vec<String>,
}

#[derive(Deserialize, Default)]
pub struct CancelBookingQuery {
    pub cell_date: Option<String>,
}

async fn exec_cancel_booking_by_id(state: &AppState, id: &str) -> Result<u64, ApiError> {
    let cur_row = crate::db::query(
        "SELECT status, COALESCE(trip_step, 'WAITING') AS trip_step FROM bookings WHERE id = ?",
    )
    .bind(id)
    .fetch_optional(&state.db)
    .await?;
    let Some(cur_row) = cur_row else {
        return Ok(0);
    };
    let cur_status: String = cur_row.get("status");
    let cur_step: String = cur_row.get("trip_step");
    if cur_status.eq_ignore_ascii_case("COMPLETED")
        || cur_step.eq_ignore_ascii_case("DONE")
        || cur_step.eq_ignore_ascii_case("ONBOARD")
    {
        return Err(ApiError::conflict(
            "MSG-WEB-E01",
            "Chuyến xe đang phục vụ khách trên xe hoặc đã hoàn thành, không thể xóa lịch điều phối.",
        ));
    }

    notify_booking_lifecycle_event(state, id, "TRIP_CANCELLED", None, false).await;
    // Reverse-sync linked customer calendar schedule to CANCELLED before deleting/cancelling booking
    let cal_cancelled = crate::db::query(
        "UPDATE customer_calendar_schedules
         SET status = 'CANCELLED',
             updated_at = TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS.US')
         WHERE linked_booking_id = ? AND status != 'CANCELLED'",
    )
    .bind(id)
    .execute(&state.db)
    .await?;
    if cal_cancelled.rows_affected() > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "calendar_schedules".to_string(),
        });
    }
    let res = if cur_status.eq_ignore_ascii_case("DRAFT") {
        crate::db::query("DELETE FROM bookings WHERE id = ?")
            .bind(id)
            .execute(&state.db)
            .await?
    } else {
        crate::db::query("UPDATE bookings SET status = 'CANCELLED' WHERE id = ?")
            .bind(id)
            .execute(&state.db)
            .await?
    };
    Ok(res.rows_affected())
}

async fn cancel_booking(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Query(q): Query<CancelBookingQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    if let Some(cell_iso) = q.cell_date.as_deref().map(str::trim).filter(|s| s.len() == 10) {
        if let Some(row) = crate::db::query(
            "SELECT status, COALESCE(trip_step, 'WAITING') AS trip_step, start_date, end_date, rental_type, contract_id
             FROM bookings WHERE id = ? LIMIT 1",
        )
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        {
            let st: String = row.get("status");
            let step: String = row.get("trip_step");
            if st.eq_ignore_ascii_case("COMPLETED")
                || step.eq_ignore_ascii_case("DONE")
                || step.eq_ignore_ascii_case("ONBOARD")
            {
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    "Chuyến xe đang phục vụ khách trên xe hoặc đã hoàn thành, không thể xóa lịch điều phối.",
                ));
            }
            let bs: String = row.get("start_date");
            let be: String = row.get("end_date");
            if bs < be && cell_iso >= bs.as_str() && cell_iso <= be.as_str() {
                if let (Ok(sd_dt), Ok(ed_dt), Ok(cd_dt)) = (
                    chrono::NaiveDate::parse_from_str(&bs, "%Y-%m-%d"),
                    chrono::NaiveDate::parse_from_str(&be, "%Y-%m-%d"),
                    chrono::NaiveDate::parse_from_str(cell_iso, "%Y-%m-%d"),
                ) {
                    if cd_dt == sd_dt {
                        let next_iso = (sd_dt + chrono::Duration::days(1))
                            .format("%Y-%m-%d")
                            .to_string();
                        crate::db::query("UPDATE bookings SET start_date = ? WHERE id = ?")
                            .bind(&next_iso)
                            .bind(&id)
                            .execute(&state.db)
                            .await?;
                        let _ = state.ws_tx.send(WsEvent::StateSynced {
                            collection: "bookings".to_string(),
                        });
                        return Ok(api_ok_msg(
                            "MSG-COM-S01",
                            serde_json::json!({ "id": id, "status": "TRIMMED_START", "removed_date": cell_iso }),
                        ));
                    } else if cd_dt == ed_dt {
                        let prev_iso = (ed_dt - chrono::Duration::days(1))
                            .format("%Y-%m-%d")
                            .to_string();
                        crate::db::query("UPDATE bookings SET end_date = ? WHERE id = ?")
                            .bind(&prev_iso)
                            .bind(&id)
                            .execute(&state.db)
                            .await?;
                        let _ = state.ws_tx.send(WsEvent::StateSynced {
                            collection: "bookings".to_string(),
                        });
                        return Ok(api_ok_msg(
                            "MSG-COM-S01",
                            serde_json::json!({ "id": id, "status": "TRIMMED_END", "removed_date": cell_iso }),
                        ));
                    } else {
                        let prev_iso = (cd_dt - chrono::Duration::days(1))
                            .format("%Y-%m-%d")
                            .to_string();
                        let next_iso = (cd_dt + chrono::Duration::days(1))
                            .format("%Y-%m-%d")
                            .to_string();
                        let rtype: String = row.get("rental_type");
                        let cid_opt: Option<String> = row.get("contract_id");
                        let prefix = if rtype.eq_ignore_ascii_case("FIXED") && cid_opt.is_some() {
                            "CT"
                        } else {
                            "BK"
                        };
                        let tail_no = next_booking_no(&state.db, prefix, &next_iso).await?;
                        let tail_id = format!("BK-{}", Uuid::new_v4());

                        crate::db::query("UPDATE bookings SET end_date = ? WHERE id = ?")
                            .bind(&prev_iso)
                            .bind(&id)
                            .execute(&state.db)
                            .await?;
                        crate::db::query(
                            "INSERT INTO bookings (
                                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                                start_date, end_date, start_time, end_time, requested_seats,
                                driver_id, vehicle_id, is_substitute_bu, color_state, status, trip_step,
                                payment_type, cash_amount_vnd, flight_info,
                                pickup_text, pickup_lat, pickup_lng, dropoff_text, dropoff_lat, dropoff_lng,
                                route_vi, route_ja, route_en, maps_url
                             )
                             SELECT ?, ?, branch_id, contract_id, customer_profile_id, requester_account_id,
                                    rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                                    ?, ?, start_time, end_time, requested_seats,
                                    driver_id, vehicle_id, is_substitute_bu, color_state, status, trip_step,
                                    payment_type, cash_amount_vnd, flight_info,
                                    pickup_text, pickup_lat, pickup_lng, dropoff_text, dropoff_lat, dropoff_lng,
                                    route_vi, route_ja, route_en, maps_url
                             FROM bookings WHERE id = ?",
                        )
                        .bind(&tail_id)
                        .bind(&tail_no)
                        .bind(&next_iso)
                        .bind(&be)
                        .bind(&id)
                        .execute(&state.db)
                        .await?;

                        let _ = state.ws_tx.send(WsEvent::StateSynced {
                            collection: "bookings".to_string(),
                        });
                        return Ok(api_ok_msg(
                            "MSG-COM-S01",
                            serde_json::json!({ "id": id, "tail_id": tail_id, "status": "SPLIT_DAY", "removed_date": cell_iso }),
                        ));
                    }
                }
            }
        }
    }

    exec_cancel_booking_by_id(&state, &id).await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "id": id, "status": "CANCELLED" }),
    ))
}

async fn batch_cancel_bookings(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<BatchCancelBookingsReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let mut ids: Vec<String> = Vec::new();
    for raw in req.ids {
        let s = raw.trim().to_string();
        if !s.is_empty() && !ids.contains(&s) {
            ids.push(s);
        }
    }
    if ids.is_empty() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E02",
            "Danh sách đơn cần xóa không được để trống.",
        ));
    }
    let mut deleted_ids = Vec::with_capacity(ids.len());
    let _mutation_guard = state.schedule_mutation_lock.lock().await;
    for id in &ids {
        if exec_cancel_booking_by_id(&state, id).await? > 0 {
            deleted_ids.push(id.clone());
        }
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
            "deleted_count": deleted_ids.len(),
            "deleted_ids": deleted_ids,
        }),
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
    pub maps_url: Option<String>,
    pub pickup_text: Option<String>,
    pub pickup_lat: Option<f64>,
    pub pickup_lng: Option<f64>,
    pub dropoff_text: Option<String>,
    pub dropoff_lat: Option<f64>,
    pub dropoff_lng: Option<f64>,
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

    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    let acc = crate::db::query(
        "SELECT full_name, phone, email, ui_lang, customer_profile_id FROM accounts WHERE id = ?",
    )
    .bind(&auth.0.sub)
    .fetch_one(&state.db)
    .await?;

    let fname: String = acc.get("full_name");
    let raw_acc_phone: String = acc.get("phone");
    let phone = crate::domain::crypto_vault::decrypt_phone(&raw_acc_phone);
    let enc_acc_phone = crate::domain::crypto_vault::encrypt_phone(&phone)?;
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

    let is_r04 = auth.0.role == "R04";
    let status = if is_r04 { "PENDING_CORP" } else { "DRAFT" };
    let rtype = if auth.0.role == "R05" {
        "SPOT"
    } else {
        "SHARED"
    };

    check_booking_conflicts(
        &state.db,
        &BookingConflictParams {
            vehicle_id: None,
            driver_id: None,
            customer_profile_id: cprof.as_deref(),
            requester_account_id: Some(&auth.0.sub),
            passenger_name: Some(passenger),
            is_walk_in: false,
            guest_phone: Some(&phone),
            contract_id: req.contract_id.as_deref().filter(|s| !s.is_empty()),
            rental_type: Some(rtype),
            start_date: sd,
            end_date: ed,
            start_time: req.start_time.trim(),
            end_time: req.end_time.trim(),
            exclude_booking_id: None,
            exclude_calendar_id: None,
        },
    )
    .await?;

    let booking_no = next_booking_no(&state.db, "BK", sd).await?;
    let id = format!("BK-{}", Uuid::new_v4());
    let branch_id = resolve_branch_id(&state.db, None).await?;
    let clean_route = req.route_vi.trim();
    let stops = split_multi_stop_route(clean_route);
    let cus_pickup_txt = req
        .pickup_text
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| stops.first().cloned().unwrap_or_default());
    let cus_dropoff_txt = req
        .dropoff_text
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| {
            if stops.len() > 1 {
                stops[1..].join(" → ")
            } else {
                String::new()
            }
        });

    let effective_maps_url = resolve_or_generate_multi_stop_maps_url(
        req.maps_url.as_deref(),
        clean_route,
    );
    let (url_orig, url_dest) = parse_origin_dest_coords_from_maps_url(&effective_maps_url);
    let cus_p_lat = req
        .pickup_lat
        .filter(|v| v.is_finite())
        .or_else(|| url_orig.map(|c| c.0))
        .or_else(|| match_landmark_coord(&cus_pickup_txt).map(|m| m.0 .0));
    let cus_p_lng = req
        .pickup_lng
        .filter(|v| v.is_finite())
        .or_else(|| url_orig.map(|c| c.1))
        .or_else(|| match_landmark_coord(&cus_pickup_txt).map(|m| m.0 .1));
    let cus_d_lat = req
        .dropoff_lat
        .filter(|v| v.is_finite())
        .or_else(|| url_dest.map(|c| c.0))
        .or_else(|| match_landmark_coord(&cus_dropoff_txt).map(|m| m.0 .0));
    let cus_d_lng = req
        .dropoff_lng
        .filter(|v| v.is_finite())
        .or_else(|| url_dest.map(|c| c.1))
        .or_else(|| match_landmark_coord(&cus_dropoff_txt).map(|m| m.0 .1));

    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            purpose, start_date, end_date, start_time, end_time, requested_seats,
            color_state, status, trip_step, payment_type, flight_info,
            pickup_text, pickup_lat, pickup_lng, dropoff_text, dropoff_lat, dropoff_lng,
            route_vi, route_ja, route_en, maps_url, from_customer_request
         ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'YELLOW', ?, 'WAITING', 'INVOICE', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)",
    )
    .bind(&id)
    .bind(&booking_no)
    .bind(&branch_id)
    .bind(req.contract_id.as_deref().filter(|s| !s.is_empty()))
    .bind(&cprof)
    .bind(&auth.0.sub)
    .bind(rtype)
    .bind(passenger)
    .bind(&enc_acc_phone)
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
    .bind(&cus_pickup_txt)
    .bind(cus_p_lat)
    .bind(cus_p_lng)
    .bind(&cus_dropoff_txt)
    .bind(cus_d_lat)
    .bind(cus_d_lng)
    .bind(clean_route)
    .bind(clean_route)
    .bind(clean_route)
    .bind(&effective_maps_url)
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
    } else {
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!("Đơn xe chung chờ Quản lý KH duyệt ({})", booking_no);
        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'CORP_PENDING', ?, ?, ?, ?, ?, ?, '/dispatch', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("企業内承認待ちリクエスト（{}）", booking_no))
        .bind(format!("Shared booking awaiting Corp Manager approval ({})", booking_no))
        .bind(format!("{} — {} ({})", passenger, sd, req.route_vi.trim()))
        .bind(format!("{} — {}", passenger, sd))
        .bind(format!("{} — {}", passenger, sd))
        .bind(format!("CORP_PEND:{}", id))
        .execute(&state.db)
        .await?;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "CORP_PENDING".to_string(),
            title_vi,
        });

        if let Some(ref corp_id) = cprof {
            let mgr_rows = crate::db::query(
                "SELECT id FROM accounts WHERE customer_profile_id = ? AND role = 'R03' AND status = 'ACTIVE'",
            )
            .bind(corp_id)
            .fetch_all(&state.db)
            .await
            .unwrap_or_default();

            for mr in mgr_rows {
                let mgr_id: String = mr.get("id");
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: Some(&mgr_id),
                        target_customer_profile_id: None,
                        target_driver_id: None,
                        notif_kind: "CORP_APPROVAL_REQ",
                        severity: "WARNING",
                        booking_id: Some(&id),
                        booking_no: &booking_no,
                        title_vi: format!("📝 Yêu cầu xe chung chờ phê duyệt (#{})", booking_no),
                        title_ja: format!("📝 共有車両リクエスト承認待ち（#{}）", booking_no),
                        title_en: format!("📝 Shared car request awaiting approval (#{})", booking_no),
                        body_vi: format!(
                            "{} · {} ({}–{}) · {}",
                            passenger,
                            sd,
                            req.start_time.trim(),
                            req.end_time.trim(),
                            req.route_vi.trim()
                        ),
                        body_ja: format!(
                            "{} · {}（{}–{}）· {}",
                            passenger,
                            sd,
                            req.start_time.trim(),
                            req.end_time.trim(),
                            req.route_vi.trim()
                        ),
                        body_en: format!(
                            "{} · {} ({}–{}) · {}",
                            passenger,
                            sd,
                            req.start_time.trim(),
                            req.end_time.trim(),
                            req.route_vi.trim()
                        ),
                    },
                )
                .await;
            }
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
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
    let dphone = crate::domain::crypto_vault::decrypt_phone(
        &row.get::<Option<String>, _>("driver_phone").unwrap_or_default(),
    );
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
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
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
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<serde_json::Value>>>, ApiError> {
    let rows = match auth.0.role.as_str() {
        "R01" => {
            crate::db::query(
                "SELECT m.*, v.plate_no, v.model_name
                 FROM monthly_off_schedules m
                 JOIN vehicles v ON v.id = m.vehicle_id
                 ORDER BY REPLACE(m.created_at, 'T', ' ') DESC, m.off_date DESC, LENGTH(m.id) DESC, m.id DESC",
            )
            .fetch_all(&state.db)
            .await?
        }
        "R02" => {
            let did = auth.0.driver_id.clone().unwrap_or_default();
            crate::db::query(
                "SELECT m.*, v.plate_no, v.model_name
                 FROM monthly_off_schedules m
                 JOIN vehicles v ON v.id = m.vehicle_id
                 WHERE m.driver_id = ?
                    OR m.vehicle_id IN (
                        SELECT COALESCE(default_vehicle_id, '') FROM driver_profiles WHERE id = ?
                        UNION
                        SELECT COALESCE(today_vehicle_id, '') FROM driver_profiles WHERE id = ?
                    )
                 ORDER BY REPLACE(m.created_at, 'T', ' ') DESC, m.off_date DESC, LENGTH(m.id) DESC, m.id DESC",
            )
            .bind(&did)
            .bind(&did)
            .bind(&did)
            .fetch_all(&state.db)
            .await?
        }
        "R03" | "R04" | "R05" => {
            let cprof = auth.0.customer_profile_id.clone().unwrap_or_default();
            crate::db::query(
                "SELECT m.*, v.plate_no, v.model_name
                 FROM monthly_off_schedules m
                 JOIN vehicles v ON v.id = m.vehicle_id
                 LEFT JOIN contracts ct ON ct.id = m.contract_id
                 WHERE (? != '' AND ct.customer_profile_id = ?)
                    OR m.reported_by_account_id = ?
                 ORDER BY REPLACE(m.created_at, 'T', ' ') DESC, m.off_date DESC, LENGTH(m.id) DESC, m.id DESC",
            )
            .bind(&cprof)
            .bind(&cprof)
            .bind(&auth.0.sub)
            .fetch_all(&state.db)
            .await?
        }
        _ => return Err(ApiError::forbidden("MSG-AUTH-E99")),
    }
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

    let today_iso = state.active_today_iso().await;
    if req.off_date.trim() >= today_iso.as_str() {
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

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "MONTHLY_OFF".to_string(),
            title_vi,
        });
    }

    let resolved_drv_id: Option<String> = match eff_did.clone().filter(|s| !s.trim().is_empty()) {
        Some(d) => Some(d),
        None => crate::db::query_scalar(
            "SELECT id FROM driver_profiles WHERE COALESCE(today_vehicle_id, default_vehicle_id) = ? LIMIT 1",
        )
        .bind(&eff_vid)
        .fetch_optional(&state.db)
        .await
        .ok()
        .flatten(),
    };
    if let Some(ref drv_id) = resolved_drv_id {
        crate::routes::notifications::push_app_notification(
            &state,
            crate::routes::notifications::NewAppNotifParams {
                custom_id: None,
                target_role: "DRIVER",
                target_account_id: None,
                target_customer_profile_id: None,
                target_driver_id: Some(drv_id),
                notif_kind: "MONTHLY_OFF",
                severity: "INFO",
                booking_id: None,
                booking_no: "",
                title_vi: format!("🏖️ Khách xe tháng báo nghỉ ({})", req.off_date.trim()),
                title_ja: format!("🏖️ 月極顧客運休連絡（{}）", req.off_date.trim()),
                title_en: format!("🏖️ Monthly customer day-off ({})", req.off_date.trim()),
                body_vi: format!(
                    "Xe {} tạm nghỉ tuyến cố định ngày {} và mở vào Quỹ xe trống • {}",
                    plate,
                    req.off_date.trim(),
                    note
                ),
                body_ja: format!(
                    "車両 {} は {} 固定運行休止となり空き車両プールに開放されました • {}",
                    plate,
                    req.off_date.trim(),
                    note
                ),
                body_en: format!(
                    "Vehicle {} is off fixed duty on {} and added to Available Pool • {}",
                    plate,
                    req.off_date.trim(),
                    note
                ),
            },
        )
        .await;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "monthlyOffPool".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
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
    let row = crate::db::query(
        "SELECT m.reported_by_account_id, m.vehicle_id, m.driver_id, m.off_date,
                ct.customer_profile_id, COALESCE(v.plate_no, m.vehicle_id) AS plate_no
         FROM monthly_off_schedules m
         LEFT JOIN contracts ct ON ct.id = m.contract_id
         LEFT JOIN vehicles v ON v.id = m.vehicle_id
         WHERE m.id = ?",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Monthly-off schedule not found"))?;

    if auth.0.role != "R01" {
        auth.require_customer()?;
        let reporter: Option<String> = row.get("reported_by_account_id");
        let cprof: Option<String> = row.get("customer_profile_id");
        let owns = reporter.as_deref() == Some(auth.0.sub.as_str())
            || (auth.0.customer_profile_id.is_some() && cprof == auth.0.customer_profile_id);
        if !owns {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
    }

    let vid: String = row.get("vehicle_id");
    let off_date: String = row.get("off_date");
    let plate: String = row.get("plate_no");
    let did_opt: Option<String> = row.get("driver_id");

    let resolved_drv_id: Option<String> = match did_opt.filter(|s| !s.trim().is_empty()) {
        Some(d) => Some(d),
        None => crate::db::query_scalar(
            "SELECT id FROM driver_profiles WHERE COALESCE(today_vehicle_id, default_vehicle_id) = ? LIMIT 1",
        )
        .bind(&vid)
        .fetch_optional(&state.db)
        .await
        .ok()
        .flatten(),
    };

    // Guard against restoring a fixed car on an off_date where it has already been dispatched as a pool/spot/BU car
    let pool_busy = crate::db::query(
        "SELECT booking_no, start_time, end_time
         FROM bookings
         WHERE status IN ('CONFIRMED', 'SUB_ASSIGNED')
           AND (rental_type != 'FIXED' OR is_substitute_bu != 0)
           AND start_date <= ? AND end_date >= ?
           AND (vehicle_id = ? OR (? IS NOT NULL AND driver_id = ?))
         LIMIT 1",
    )
    .bind(&off_date)
    .bind(&off_date)
    .bind(&vid)
    .bind(resolved_drv_id.as_deref())
    .bind(resolved_drv_id.as_deref())
    .fetch_optional(&state.db)
    .await?;
    if let Some(busy) = pool_busy {
        let bno: String = busy.get("booking_no");
        let bst: String = busy.get("start_time");
        let bet: String = busy.get("end_time");
        return Err(ApiError::conflict(
            "MSG-WEB-E01",
            format!(
                "Không thể hủy báo nghỉ: Xe {} đã được điều phối cho chuyến #{} ({}–{}) ngày {}",
                plate, bno, bst, bet, off_date
            ),
        ));
    }

    crate::db::query("DELETE FROM monthly_off_schedules WHERE id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    if let Some(ref drv_id) = resolved_drv_id {
        crate::routes::notifications::push_app_notification(
            &state,
            crate::routes::notifications::NewAppNotifParams {
                custom_id: None,
                target_role: "DRIVER",
                target_account_id: None,
                target_customer_profile_id: None,
                target_driver_id: Some(drv_id),
                notif_kind: "TRIP_UPDATED",
                severity: "INFO",
                booking_id: None,
                booking_no: "",
                title_vi: format!("↩️ Khách hủy báo nghỉ ({})", off_date),
                title_ja: format!("↩️ 月極運休キャンセル（{}）", off_date),
                title_en: format!("↩️ Monthly day-off cancelled ({})", off_date),
                body_vi: format!(
                    "Xe {} khôi phục lịch chạy tuyến cố định ngày {}.",
                    plate, off_date
                ),
                body_ja: format!(
                    "車両 {} は {} の固定運行スケジュールに戻りました。",
                    plate, off_date
                ),
                body_en: format!(
                    "Vehicle {} restored to fixed schedule on {}.",
                    plate, off_date
                ),
            },
        )
        .await;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "monthlyOffPool".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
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
    let today_iso = state.active_today_iso().await;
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
         ORDER BY CASE WHEN ? BETWEEN b.start_date AND b.end_date THEN 0
                       WHEN b.start_date > ? THEN 1
                       ELSE 2 END ASC,
                  b.start_date ASC, b.start_time ASC",
    )
    .bind(&cprof)
    .bind(&today_iso)
    .bind(&today_iso)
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
            "driver_phone": crate::domain::crypto_vault::decrypt_opt_phone(r.get::<Option<String>, _>("driver_phone")),
        })
    })
    .collect::<Vec<_>>();

    let monthly_offs = crate::db::query(
        "SELECT m.id, m.off_date, m.vehicle_id, m.note_vi
         FROM monthly_off_schedules m
         JOIN contracts c ON c.id = m.contract_id
         WHERE c.customer_profile_id = ?
         ORDER BY REPLACE(m.created_at, 'T', ' ') DESC, m.off_date DESC, LENGTH(m.id) DESC, m.id DESC",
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

#[derive(Deserialize)]
pub struct DriverScheduleQuery {
    pub scope: Option<String>, // all | today | upcoming | history
    pub date: Option<String>,
}

async fn ensure_driver_assigned_vehicle(
    pool: &sqlx::PgPool,
    driver_id: &str,
    vehicle_id: &str,
) -> Result<(), ApiError> {
    let owns: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM vehicles v
         WHERE v.id = ?
           AND (
               EXISTS (
                   SELECT 1 FROM driver_profiles dp
                   WHERE dp.id = ? AND (dp.default_vehicle_id = v.id OR dp.today_vehicle_id = v.id)
               )
               OR EXISTS (
                   SELECT 1 FROM bookings bk
                   WHERE bk.driver_id = ? AND bk.vehicle_id = v.id AND bk.status NOT IN ('CANCELLED', 'REJECTED')
               )
           )",
    )
    .bind(vehicle_id)
    .bind(driver_id)
    .bind(driver_id)
    .fetch_one(pool)
    .await?;
    if owns == 0 {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    Ok(())
}

/// SCR_DRV_004 & SCR_DRV_005 — Strictly Isolated Driver Schedule & History (`today` / `upcoming` / `history` / `all`)
async fn get_driver_schedule_and_history(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DriverScheduleQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let driver_id = auth.require_driver()?.to_string();
    let today_iso = q
        .date
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(state.active_today_iso().await);
    let scope = q
        .scope
        .unwrap_or_else(|| "all".to_string())
        .trim()
        .to_lowercase();

    let rows = crate::db::query(
        "SELECT b.id, b.booking_no, b.contract_id, b.start_date, b.end_date, b.start_time, b.end_time,
                b.passenger_name, b.is_walk_in,
                COALESCE(NULLIF(b.guest_phone, ''), NULLIF(ra.phone, ''), NULLIF(c.phone, ''), '') AS guest_phone,
                b.rental_type,
                b.status, b.trip_step, b.payment_type, b.cash_amount_vnd,
                b.flight_info, b.maps_url,
                b.route_vi, b.route_ja, b.route_en, b.gps_service_km,
                COALESCE(b.odo_start_km, 0) AS odo_start_km,
                COALESCE(b.odo_end_km, 0) AS odo_end_km,
                COALESCE(b.actual_pickup_time, '') AS actual_pickup_time,
                COALESCE(b.actual_dropoff_time, '') AS actual_dropoff_time,
                COALESCE(b.actual_pickup_location, '') AS actual_pickup_location,
                COALESCE(b.actual_dropoff_location, '') AS actual_dropoff_location,
                COALESCE(b.parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                COALESCE(b.acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                COALESCE(b.vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd,
                b.vehicle_id, COALESCE(v.plate_no, '') AS plate_no, COALESCE(v.model_name, '') AS model_name,
                COALESCE(c.name, ct.name, '') AS customer_name,
                COALESCE(ct.daily_km_limit, 100) AS limit_km
         FROM bookings b
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN contracts ct ON ct.id = b.contract_id
         LEFT JOIN customer_profiles c ON c.id = COALESCE(b.customer_profile_id, ct.customer_profile_id)
         LEFT JOIN accounts ra ON ra.id = b.requester_account_id
         WHERE b.driver_id = ?
           AND b.status NOT IN ('DRAFT', 'PENDING_CORP', 'REJECTED', 'CANCELLED')
           AND NOT (
               b.rental_type = 'FIXED'
               AND EXISTS (
                   SELECT 1 FROM monthly_off_schedules mo
                   WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = b.start_date
               )
           )
         ORDER BY b.start_date DESC, b.start_time ASC",
    )
    .bind(&driver_id)
    .fetch_all(&state.db)
    .await?;

    let mut today_items = Vec::new();
    let mut upcoming_items = Vec::new();
    let mut history_items = Vec::new();

    for r in rows {
        let sdate: String = r.get("start_date");
        let edate: String = r.get("end_date");
        let tstep = r.get::<String, _>("trip_step").to_lowercase();
        let odo_s: i64 = r.get("odo_start_km");
        let odo_e: i64 = r.get("odo_end_km");
        let eff_km = if odo_s > 0 && odo_e >= odo_s && odo_e > 0 {
            (odo_e - odo_s) as f64
        } else {
            r.get::<f64, _>("gps_service_km")
        };
        let gp_plain = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("guest_phone"));
        let item = serde_json::json!({
            "id": r.get::<String, _>("id"),
            "booking_no": r.get::<String, _>("booking_no"),
            "contract_id": r.get::<Option<String>, _>("contract_id"),
            "start_date": sdate,
            "end_date": edate,
            "start_time": r.get::<String, _>("start_time"),
            "end_time": r.get::<String, _>("end_time"),
            "passenger_name": r.get::<String, _>("passenger_name"),
            "customer_name": r.get::<String, _>("customer_name"),
            "is_walk_in": r.get::<i64, _>("is_walk_in") != 0,
            "guest_phone": gp_plain,
            "guestPhone": gp_plain,
            "rental_type": r.get::<String, _>("rental_type").to_lowercase(),
            "status": r.get::<String, _>("status").to_lowercase(),
            "trip_step": tstep,
            "payment_type": r.get::<String, _>("payment_type").to_lowercase(),
            "cash_amount_vnd": r.get::<i64, _>("cash_amount_vnd"),
            "flight_info": r.get::<String, _>("flight_info"),
            "maps_url": r.get::<String, _>("maps_url"),
            "route_vi": r.get::<String, _>("route_vi"),
            "route_ja": r.get::<String, _>("route_ja"),
            "route_en": r.get::<String, _>("route_en"),
            "gps_service_km": eff_km,
            "odo_start_km": odo_s,
            "odo_end_km": odo_e,
            "odoStartKm": odo_s,
            "odoEndKm": odo_e,
            "actual_pickup_time": r.get::<String, _>("actual_pickup_time"),
            "actual_dropoff_time": r.get::<String, _>("actual_dropoff_time"),
            "actual_pickup_location": r.get::<String, _>("actual_pickup_location"),
            "actual_dropoff_location": r.get::<String, _>("actual_dropoff_location"),
            "parking_toll_fee_vnd": r.get::<i64, _>("parking_toll_fee_vnd"),
            "acv_airport_fee_vnd": r.get::<i64, _>("acv_airport_fee_vnd"),
            "vetc_ex_vat_vnd": r.get::<i64, _>("vetc_ex_vat_vnd"),
            "limit_km": r.get::<i64, _>("limit_km"),
            "vehicle_id": r.get::<Option<String>, _>("vehicle_id"),
            "plate_no": r.get::<String, _>("plate_no"),
            "model_name": r.get::<String, _>("model_name"),
        });

        let is_today = sdate <= today_iso && edate >= today_iso;
        if is_today {
            today_items.push(item.clone());
            if tstep == "done" {
                history_items.push(item);
            }
        } else if sdate > today_iso {
            upcoming_items.push(item);
        } else {
            history_items.push(item);
        }
    }

    upcoming_items.sort_by(|a, b| {
        let da = a["start_date"].as_str().unwrap_or("");
        let db = b["start_date"].as_str().unwrap_or("");
        da.cmp(db).then_with(|| {
            a["start_time"]
                .as_str()
                .unwrap_or("")
                .cmp(b["start_time"].as_str().unwrap_or(""))
        })
    });

    Ok(api_ok(match scope.as_str() {
        "today" => serde_json::json!({ "driver_id": driver_id, "today": today_iso, "items": today_items }),
        "upcoming" => serde_json::json!({ "driver_id": driver_id, "today": today_iso, "items": upcoming_items }),
        "history" => serde_json::json!({ "driver_id": driver_id, "today": today_iso, "items": history_items }),
        _ => serde_json::json!({
            "driver_id": driver_id,
            "today": today_iso,
            "today_trips": today_items,
            "upcoming_trips": upcoming_items,
            "history_trips": history_items,
        }),
    }))
}

/// SCR_DRV_004 — Driver Today's Shifts & Multi-leg `+` Trips with Customer Driver Notes
async fn get_driver_today_trips(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DriverTodayQuery>,
) -> Result<Json<SuccessEnvelope<Vec<BookingDto>>>, ApiError> {
    let driver_id = auth.require_driver()?.to_string();
    let today_iso = state.active_today_iso().await;
    let date = q.date.filter(|s| !s.trim().is_empty()).unwrap_or(today_iso);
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
    pub odo_km: Option<i64>,
    pub actual_time: Option<String>,
    pub location_text: Option<String>,
    pub parking_toll_fee_vnd: Option<i64>,
    pub acv_airport_fee_vnd: Option<i64>,
    pub vetc_ex_vat_vnd: Option<i64>,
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
        "SELECT b.booking_no, b.passenger_name, b.trip_step, b.driver_id, b.vehicle_id,
                b.contract_id, b.customer_profile_id, b.start_date, b.gps_service_km,
                b.route_vi,
                COALESCE(b.odo_start_km, 0) AS odo_start_km,
                COALESCE(b.odo_end_km, 0) AS odo_end_km,
                COALESCE(v.plate_no, '') AS plate_no,
                COALESCE(v.current_odo_km, 0) AS veh_odo_km
         FROM bookings b
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         WHERE b.id = ?",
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

    // Enforce strict sequential 1-step forward progression:
    // WAITING (0) -> PICKUP (1) -> ONBOARD (2) -> DONE (3)
    if next_ord != cur_ord + 1 {
        return Err(ApiError::bad_request("MSG-DRV-E01"));
    }

    let route_vi: String = row.get("route_vi");
    let route_stops: Vec<&str> = route_vi
        .split('→')
        .flat_map(|s| s.split("->"))
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .collect();
    let default_pickup_loc = route_stops.first().copied().unwrap_or("Điểm đón khách");
    let default_dropoff_loc = if route_stops.len() >= 2 {
        route_stops.last().copied().unwrap_or("Điểm kết thúc")
    } else {
        route_vi.trim()
    };

    let vn_now_hhmm = (chrono::Utc::now() + chrono::Duration::hours(7))
        .format("%H:%M")
        .to_string();
    let resolved_time = req
        .actual_time
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&vn_now_hhmm)
        .to_string();

    let prev_odo_start: i64 = row.get("odo_start_km");
    let veh_odo: i64 = row.get("veh_odo_km");
    let mut km_val = req
        .gps_service_km
        .unwrap_or_else(|| row.get::<f64, _>("gps_service_km"));

    if target_step == "ONBOARD" {
        let pickup_odo = req.odo_km.unwrap_or(0).max(0);
        let eff_pickup_odo = if pickup_odo > 0 {
            pickup_odo
        } else if prev_odo_start > 0 {
            prev_odo_start
        } else {
            veh_odo
        };
        let pickup_loc = req
            .location_text
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(default_pickup_loc);

        crate::db::query(
            "UPDATE bookings
             SET trip_step = ?, gps_service_km = ?,
                 actual_pickup_time = ?, actual_pickup_location = ?, odo_start_km = ?
             WHERE id = ?",
        )
        .bind(&target_step)
        .bind(km_val)
        .bind(&resolved_time)
        .bind(pickup_loc)
        .bind(eff_pickup_odo)
        .bind(&booking_id)
        .execute(&state.db)
        .await?;

        if eff_pickup_odo > 0 {
            if let Some(vid) = row.get::<Option<String>, _>("vehicle_id") {
                let _ = crate::db::query(
                    "UPDATE vehicles SET current_odo_km = GREATEST(current_odo_km, ?) WHERE id = ?",
                )
                .bind(eff_pickup_odo)
                .bind(&vid)
                .execute(&state.db)
                .await;
            }
        }
    } else if target_step == "DONE" {
        let start_odo = if prev_odo_start > 0 { prev_odo_start } else { veh_odo };
        let raw_end_odo = req.odo_km.unwrap_or(0).max(0);
        if raw_end_odo > 0 && start_odo > 0 && raw_end_odo < start_odo {
            return Err(ApiError::bad_request("MSG-DRV-E01"));
        }
        let eff_end_odo = if raw_end_odo > 0 {
            raw_end_odo
        } else if start_odo > 0 && km_val > 0.0 {
            start_odo + (km_val.round() as i64)
        } else {
            0
        };
        if eff_end_odo > 0 && start_odo > 0 && eff_end_odo >= start_odo {
            km_val = (eff_end_odo - start_odo) as f64;
        }
        let dropoff_loc = req
            .location_text
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(default_dropoff_loc);
        let p_fee = req.parking_toll_fee_vnd.unwrap_or(0).max(0);
        let a_fee = req.acv_airport_fee_vnd.unwrap_or(0).max(0);
        let v_fee = req.vetc_ex_vat_vnd.unwrap_or(0).max(0);

        crate::db::query(
            "UPDATE bookings
             SET trip_step = ?, gps_service_km = ?,
                 odo_start_km = CASE WHEN COALESCE(odo_start_km, 0) > 0 THEN odo_start_km ELSE ? END,
                 odo_end_km = ?, actual_dropoff_time = ?, actual_dropoff_location = ?,
                 parking_toll_fee_vnd = CASE WHEN ? > 0 THEN ? ELSE COALESCE(parking_toll_fee_vnd, 0) END,
                 acv_airport_fee_vnd = CASE WHEN ? > 0 THEN ? ELSE COALESCE(acv_airport_fee_vnd, 0) END,
                 vetc_ex_vat_vnd = CASE WHEN ? > 0 THEN ? ELSE COALESCE(vetc_ex_vat_vnd, 0) END
             WHERE id = ?",
        )
        .bind(&target_step)
        .bind(km_val)
        .bind(start_odo)
        .bind(eff_end_odo)
        .bind(&resolved_time)
        .bind(dropoff_loc)
        .bind(p_fee)
        .bind(p_fee)
        .bind(a_fee)
        .bind(a_fee)
        .bind(v_fee)
        .bind(v_fee)
        .bind(&booking_id)
        .execute(&state.db)
        .await?;

        if eff_end_odo > 0 {
            if let Some(vid) = row.get::<Option<String>, _>("vehicle_id") {
                let _ = crate::db::query(
                    "UPDATE vehicles SET current_odo_km = GREATEST(current_odo_km, ?) WHERE id = ?",
                )
                .bind(eff_end_odo)
                .bind(&vid)
                .execute(&state.db)
                .await;
            }
        }
    } else {
        crate::db::query("UPDATE bookings SET trip_step = ?, gps_service_km = ? WHERE id = ?")
            .bind(&target_step)
            .bind(km_val)
            .bind(&booking_id)
            .execute(&state.db)
            .await?;
    }

    let mut msg_code = "MSG-DRV-S01";
    let mut daily_total_km = km_val;
    let mut excess_km = 0.0_f64;

    if target_step == "DONE" {
        if let Some(vid) = row.get::<Option<String>, _>("vehicle_id") {
            let sdate: String = row.get("start_date");
            let cid: Option<String> = row.get("contract_id");
            let cprof: Option<String> = row.get("customer_profile_id");

            let sum_km: f64 = crate::db::query_scalar(
                "SELECT CAST(COALESCE(SUM(
                    CASE
                        WHEN COALESCE(odo_end_km, 0) >= COALESCE(odo_start_km, 0)
                             AND COALESCE(odo_end_km, 0) > 0
                             AND COALESCE(odo_start_km, 0) > 0
                          THEN CAST(odo_end_km - odo_start_km AS DOUBLE PRECISION)
                        WHEN trip_step = 'DONE'
                          THEN COALESCE(gps_service_km, 0.0)
                        ELSE 0.0
                    END
                 ), 0.0) AS DOUBLE PRECISION)
                 FROM bookings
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

    if matches!(target_step.as_str(), "ONBOARD" | "DONE") {
        if let Some(vid) = row.get::<Option<String>, _>("vehicle_id") {
            let sdate: String = row.get("start_date");
            let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(
                &state.db,
                &vid,
                &sdate,
                &driver_id,
            )
            .await;
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });
    if matches!(target_step.as_str(), "ONBOARD" | "DONE") {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "billingReports".to_string(),
        });
    }
    if target_step == "DONE" {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "mileageLogs".to_string(),
        });
    }

    if matches!(target_step.as_str(), "PICKUP" | "ONBOARD" | "DONE") {
        let bno: String = row.get("booking_no");
        let pname: String = row.get("passenger_name");
        let plate: String = row.get("plate_no");
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let (ntype, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, troute, rkey) =
            if target_step == "DONE" && excess_km > 0.0 {
                (
                    "OVER_KM",
                    format!("⚠️ Chuyến #{} hoàn thành — Vượt +{:.1} km", bno, excess_km),
                    format!("⚠️ 運行 #{} 完了 — 超過 +{:.1} km", bno, excess_km),
                    format!("⚠️ Trip #{} completed — Over +{:.1} km", bno, excess_km),
                    format!("Xe {} · Khách {} · Tổng {:.1} km ngày", plate, pname, daily_total_km),
                    format!("車両 {} · {} · 本日合計 {:.1} km", plate, pname, daily_total_km),
                    format!("Vehicle {} · {} · Daily total {:.1} km", plate, pname, daily_total_km),
                    "/mileage",
                    format!("STEP_DONE_OVER:{}", booking_id),
                )
            } else if target_step == "DONE" {
                (
                    "TRIP_STATUS",
                    format!("✅ Tài xế hoàn thành chuyến #{} ({})", bno, plate),
                    format!("✅ 運行完了 #{}（{}）", bno, plate),
                    format!("✅ Trip #{} completed ({})", bno, plate),
                    format!("Khách {} · Quãng đường GPS {:.1} km", pname, km_val),
                    format!("{} · GPS走行 {:.1} km", pname, km_val),
                    format!("{} · GPS distance {:.1} km", pname, km_val),
                    "/dispatch",
                    format!("STEP_DONE:{}", booking_id),
                )
            } else if target_step == "ONBOARD" {
                (
                    "TRIP_STATUS",
                    format!("🟢 Khách {} đã lên xe #{} ({})", pname, bno, plate),
                    format!("🟢 {}様が乗車しました #{}（{}）", pname, bno, plate),
                    format!("🟢 Passenger {} on board #{} ({})", pname, bno, plate),
                    format!("Đã xác nhận đón khách & ghi nhận ODO bắt đầu chuyến #{}", bno),
                    format!("乗車確認および開始ODOを記録しました（#{}）", bno),
                    format!("Confirmed pickup & recorded start ODO (#{})", bno),
                    "/dispatch",
                    format!("STEP_ONBOARD:{}", booking_id),
                )
            } else {
                (
                    "TRIP_STATUS",
                    format!("🚘 Tài xế xuất phát đón khách #{} ({})", bno, plate),
                    format!("🚘 迎車出発 #{}（{}）", bno, plate),
                    format!("🚘 Driver departed for pickup #{} ({})", bno, plate),
                    format!("Đang di chuyển tới điểm đón khách {}", pname),
                    format!("{}様の迎車地点へ向かっています", pname),
                    format!("Heading to pickup for {}", pname),
                    "/dispatch",
                    format!("STEP_PICKUP:{}", booking_id),
                )
            };

        let _ = crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(ntype)
        .bind(&title_vi)
        .bind(&title_ja)
        .bind(&title_en)
        .bind(&desc_vi)
        .bind(&desc_ja)
        .bind(&desc_en)
        .bind(troute)
        .bind(&rkey)
        .execute(&state.db)
        .await;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: ntype.to_string(),
            title_vi,
        });
    }

    let step_notif_kind = match target_step.as_str() {
        "PICKUP" => Some("DRIVER_APPROACHING"),
        "ONBOARD" => Some("PASSENGER_ONBOARD"),
        "DONE" => Some("TRIP_COMPLETED"),
        _ => None,
    };
    if let Some(nk) = step_notif_kind {
        notify_booking_lifecycle_event(&state, &booking_id, nk, None, false).await;
    }

    // Auto-sync Morning No-Show Baseline & Alerts when driver starts moving / advances trip step
    if target_step != "WAITING" {
        let _ = crate::db::query(
            "UPDATE morning_route_baselines SET has_moved = 1 WHERE booking_id = ?",
        )
        .bind(&booking_id)
        .execute(&state.db)
        .await;

        if let Ok(resolved) = crate::db::query(
            "UPDATE morning_noshow_alerts
             SET is_read = 1,
                 call_status = 'CALLED',
                 operator_note = CASE
                     WHEN COALESCE(operator_note, '') = '' THEN 'Tự động đóng cảnh báo: Tài xế đã bấm xuất phát đón khách trên App'
                     ELSE operator_note
                 END
             WHERE booking_id = ? AND call_status != 'CALLED'",
        )
        .bind(&booking_id)
        .execute(&state.db)
        .await
        {
            if resolved.rows_affected() > 0 {
                let _ = state.ws_tx.send(WsEvent::StateSynced {
                    collection: "morning_alerts".to_string(),
                });
            }
        }
    }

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
    let driver_id = auth.require_driver()?.to_string();
    ensure_driver_assigned_vehicle(&state.db, &driver_id, req.vehicle_id.trim()).await?;
    let spd = req.speed_kmh.unwrap_or(0.0);

    crate::db::query("UPDATE vehicles SET gps_lat = ?, gps_lng = ?, gps_speed_kmh = ? WHERE id = ?")
        .bind(req.lat)
        .bind(req.lng)
        .bind(spd)
        .bind(&req.vehicle_id)
        .execute(&state.db)
        .await?;

    let gps_addr = crate::routes::operations::describe_vietnam_gps(req.lat, req.lng);
    let now_vn = (chrono::Utc::now() + chrono::Duration::hours(7))
        .format("%Y-%m-%d %H:%M:%S")
        .to_string();
    let _ = crate::db::query(
        "UPDATE driver_profiles SET gps_lat = ?, gps_lng = ?, gps_address = ?, gps_updated_at = ? WHERE id = ?",
    )
    .bind(req.lat)
    .bind(req.lng)
    .bind(&gps_addr)
    .bind(&now_vn)
    .bind(&driver_id)
    .execute(&state.db)
    .await;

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
    check_and_notify_gps_proximity(&state, &req.vehicle_id, req.lat, req.lng).await;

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
    let _mutation_guard = state.schedule_mutation_lock.lock().await;
    let target_vid = req
        .today_vehicle_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());

    if let Some(vid) = target_vid {
        let today_iso = state.active_today_iso().await;
        let veh_row = crate::db::query(
            "SELECT id, plate_no, min_license, COALESCE(inspection_expiry_date, '') AS inspection_expiry_date
             FROM vehicles WHERE id = ? LIMIT 1",
        )
        .bind(vid)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;

        let drv_row = crate::db::query(
            "SELECT license_class, default_vehicle_id FROM driver_profiles WHERE id = ? LIMIT 1",
        )
        .bind(&driver_id)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Driver not found"))?;

        let d_lic: String = drv_row.get("license_class");
        let d_def_veh: Option<String> = drv_row.get("default_vehicle_id");
        let v_min: String = veh_row.get("min_license");
        let plate: String = veh_row.get("plate_no");
        let insp_exp: String = veh_row.get("inspection_expiry_date");
        ensure_driver_license(&d_lic, &v_min)?;

        if !insp_exp.is_empty() && insp_exp.as_str() < today_iso.as_str() {
            return Err(ApiError::conflict(
                "MSG-WEB-E01",
                format!("Xe {} đã hết hạn đăng kiểm ({}).", plate, insp_exp),
            ));
        }

        let on_maint: Option<String> = crate::db::query_scalar(
            "SELECT maint_type FROM vehicle_maintenance_periods
             WHERE vehicle_id = ? AND ? BETWEEN from_date AND to_date LIMIT 1",
        )
        .bind(vid)
        .bind(&today_iso)
        .fetch_optional(&state.db)
        .await?;
        if let Some(mt) = on_maint {
            return Err(ApiError::conflict(
                "MSG-WEB-E01",
                format!("Xe {} đang trong kỳ bảo dưỡng ({}).", plate, mt),
            ));
        }

        // Reject swapping into a vehicle actively serving another driver's confirmed trip today
        if d_def_veh.as_deref() != Some(vid) {
            let other_trip: Option<String> = crate::db::query_scalar(
                "SELECT booking_no FROM bookings
                 WHERE vehicle_id = ?
                   AND COALESCE(driver_id, '') != ?
                   AND status IN ('CONFIRMED', 'SUB_ASSIGNED')
                   AND trip_step != 'DONE'
                   AND ? BETWEEN start_date AND COALESCE(NULLIF(end_date, ''), start_date)
                 LIMIT 1",
            )
            .bind(vid)
            .bind(&driver_id)
            .bind(&today_iso)
            .fetch_optional(&state.db)
            .await?;
            if let Some(bno) = other_trip {
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    format!("Xe {} đang được phân công chạy chuyến #{} của tài xế khác hôm nay.", plate, bno),
                ));
            }
        }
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
    let driver_id = auth.require_driver()?.to_string();
    ensure_driver_assigned_vehicle(&state.db, &driver_id, req.vehicle_id.trim()).await?;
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
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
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

// ============================================================================
// SCR_WEB_004 Tab 6 — Live Fleet Map & End-of-Day Unfinished Trip Reconciliation
// ============================================================================

#[derive(Deserialize)]
pub struct FleetMapQuery {
    pub date: Option<String>,
    pub branch: Option<String>,
    pub status_filter: Option<String>,
    pub q: Option<String>,
}

#[derive(Serialize, Clone)]
pub struct FleetMapSummaryDto {
    pub total_vehicles: i64,
    pub on_trip_count: i64,
    pub pickup_count: i64,
    pub waiting_count: i64,
    pub completed_today_count: i64,
    pub idle_count: i64,
    pub overdue_count: i64,
    pub need_sub_count: i64,
    pub monthly_off_count: i64,
    pub maintenance_count: i64,
}

#[derive(Serialize, Clone)]
pub struct FleetActiveTripDto {
    pub booking_id: String,
    pub booking_no: String,
    pub passenger: String,
    pub customer_name: String,
    pub rental_type: String,
    pub start_date: String,
    pub end_date: String,
    pub start_time: String,
    pub end_time: String,
    pub status: String,
    pub trip_step: String,
    pub is_overdue: bool,
    pub overdue_kind: String,
    pub route_vi: String,
    pub route_ja: String,
    pub route_en: String,
    pub maps_url: String,
    pub gps_service_km: f64,
    pub pickup_lat: f64,
    pub pickup_lng: f64,
    pub dropoff_lat: f64,
    pub dropoff_lng: f64,
    pub route_polyline: Vec<[f64; 2]>,
}

#[derive(Serialize, Clone)]
pub struct FleetVehicleMapDto {
    pub vehicle_id: String,
    pub plate_no: String,
    pub model_name: String,
    pub seats: i64,
    pub min_license: String,
    pub color_vi: String,
    pub color_ja: String,
    pub color_en: String,
    pub branch: String,
    pub branch_name_vi: String,
    pub branch_name_ja: String,
    pub branch_name_en: String,
    pub current_odo_km: i64,
    pub idle_days: i64,
    pub fleet_state: String,
    pub gps_source: String,
    pub gps_provider: String,
    pub gps_device_id: String,
    pub gps_linkage_status: String,
    pub last_gps_at: String,
    pub routing_profile: String,
    pub allow_toll_highway: bool,
    pub lat: f64,
    pub lng: f64,
    pub speed_kmh: f64,
    pub location_vi: String,
    pub location_ja: String,
    pub location_en: String,
    pub driver_id: Option<String>,
    pub driver_name: Option<String>,
    pub driver_phone: Option<String>,
    pub driver_license: Option<String>,
    pub driver_langs: Vec<String>,
    pub driver_on_leave: bool,
    pub maint_type: Option<String>,
    pub maint_to_date: Option<String>,
    pub maint_note: Option<String>,
    pub today_gps_km: f64,
    pub daily_limit_km: i64,
    pub today_trip_count: i64,
    pub active_booking: Option<FleetActiveTripDto>,
}

fn strip_vi_lower(s: &str) -> String {
    let lower = s.to_lowercase();
    let mut out = String::with_capacity(lower.len());
    for ch in lower.chars() {
        let mapped = match ch {
            'à' | 'á' | 'ạ' | 'ả' | 'ã' | 'â' | 'ầ' | 'ấ' | 'ậ' | 'ẩ' | 'ẫ' | 'ă' | 'ằ' | 'ắ'
            | 'ặ' | 'ẳ' | 'ẵ' => 'a',
            'è' | 'é' | 'ẹ' | 'ẻ' | 'ẽ' | 'ê' | 'ề' | 'ế' | 'ệ' | 'ể' | 'ễ' => 'e',
            'ì' | 'í' | 'ị' | 'ỉ' | 'ĩ' => 'i',
            'ò' | 'ó' | 'ọ' | 'ỏ' | 'õ' | 'ô' | 'ồ' | 'ố' | 'ộ' | 'ổ' | 'ỗ' | 'ơ' | 'ờ' | 'ớ'
            | 'ợ' | 'ở' | 'ỡ' => 'o',
            'ù' | 'ú' | 'ụ' | 'ủ' | 'ũ' | 'ư' | 'ừ' | 'ứ' | 'ự' | 'ử' | 'ữ' => 'u',
            'ỳ' | 'ý' | 'ỵ' | 'ỷ' | 'ỹ' => 'y',
            'đ' => 'd',
            other => other,
        };
        out.push(mapped);
    }
    out
}

pub(crate) fn match_landmark_coord(
    segment: &str,
) -> Option<((f64, f64), &'static str, &'static str, &'static str)> {
    let norm = strip_vi_lower(segment);
    let landmarks: &[(&[&str], (f64, f64), &str, &str, &str)] = &[
        (&["noi bai", "san bay", "airport"], (21.2187, 105.8042), "Sân bay Nội Bài T2", "ノイバイ空港T2", "Noi Bai Airport T2"),
        (&["thang long iii", "thang long 3"], (21.2985, 105.6512), "KCN Thăng Long III (Vĩnh Phúc)", "タンロンIII工業団地", "Thang Long III IP"),
        (&["thang long ii", "thang long 2", "yen my", "pho noi"], (20.9235, 106.0512), "KCN Thăng Long II (Hưng Yên)", "タンロンII工業団地", "Thang Long II IP"),
        (&["thang long", "dong anh", "kim chung"], (21.1186, 105.7812), "KCN Thăng Long (Đông Anh)", "タンロン工業団地", "Thang Long IP"),
        (&["lotte", "54 lieu giai"], (21.0321, 105.8126), "Lotte Center Hà Nội", "ロッテセンター", "Lotte Center Hanoi"),
        (&["metropolis", "29 lieu giai", "lieu giai"], (21.0315, 105.8138), "Vinhomes Metropolis Liễu Giai", "メトロポリス・リウザイ", "Vinhomes Metropolis"),
        (&["dao tan", "myrcella"], (21.0342, 105.8112), "Myrcella Đào Tấn", "ダオタン Myrcella", "Myrcella Dao Tan"),
        (&["linh lang", "azumaya", "phan ke binh"], (21.0357, 105.8095), "Azumaya Linh Lang", "アズマヤ・リンラン", "Azumaya Linh Lang"),
        (&["kim ma", "lancaster", "nui truc", "daeha"], (21.0313, 105.8194), "Kim Mã · Ba Đình", "キムマー・バーディン", "Kim Ma · Ba Dinh"),
        (&["du parc", "nikko", "tran nhan tong"], (21.0185, 105.8427), "Hotel du Parc · Trần Nhân Tông", "デュパルク・チャンニャントン", "Hotel du Parc"),
        (&["ba trieu", "vincom ba trieu", "hai ba trung"], (21.0114, 105.8492), "Vincom Bà Triệu · Hai Bà Trưng", "ビンコム・バーチュウ", "Vincom Ba Trieu"),
        (&["hoan kiem", "pho co", "capital place", "trang tien", "nha hat lon"], (21.0285, 105.8542), "Trung tâm Hoàn Kiếm", "ホアンキエム中心部", "Hoan Kiem Center"),
        (&["tay ho", "ciputra", "fraser", "xuan dieu", "quang an"], (21.0662, 105.8215), "Tây Hồ · Ciputra", "タイホー・シプトラ", "Tay Ho · Ciputra"),
        (&["keangnam", "pham hung"], (21.0168, 105.7838), "Keangnam Landmark 72", "カンナム72", "Keangnam Landmark 72"),
        (&["my dinh", "roygent", "the manor", "me tri"], (21.0195, 105.7783), "Mỹ Đình · Mễ Trì", "ミーディン", "My Dinh"),
        (&["cau giay", "duy tan", "dich vong", "indochina", "xuan thuy"], (21.0308, 105.7828), "Cầu Giấy · Duy Tân", "カウザイ・ズイタン", "Cau Giay · Duy Tan"),
        (&["tran duy hung", "grand plaza", "trung hoa"], (21.0079, 105.7998), "Trần Duy Hưng · Trung Hòa", "チャンズイフン", "Tran Duy Hung"),
        (&["nguyen chi thanh", "lang ha", "dong da"], (21.0198, 105.8091), "Nguyễn Chí Thanh · Láng Hạ", "グエンチータン", "Nguyen Chi Thanh"),
        (&["thanh xuan", "royal city", "nguyen trai"], (21.0028, 105.8152), "Royal City · Thanh Xuân", "ロイヤルシティ", "Royal City · Thanh Xuan"),
        (&["truong quoc te nhat ban", "ha dong", "to huu"], (20.9845, 105.7695), "Trường QT Nhật Bản (Hà Đông)", "ハノイ日本人学校", "Japanese Int'l School"),
        (&["long bien", "aeon long bien", "savico", "gia lam", "times city"], (21.0272, 105.8992), "Long Biên · AEON Mall", "ロンビエン", "Long Bien"),
        (&["quang minh", "me linh"], (21.1842, 105.7584), "KCN Quang Minh (Mê Linh)", "クアンミン工業団地", "Quang Minh IP"),
        (&["noi bai ip", "soc son"], (21.2335, 105.8260), "KCN Nội Bài (Sóc Sơn)", "ノイバイ工業団地", "Noi Bai IP"),
        (&["hoa lac"], (21.0067, 105.5339), "KCNC Hòa Lạc", "ホアラックハイテクパーク", "Hoa Lac Hi-Tech Park"),
        (&["yen phong"], (21.1982, 105.9615), "KCN Yên Phong (Bắc Ninh)", "イエンフォン工業団地", "Yen Phong IP"),
        (&["vsip bac ninh", "tien son", "tu son"], (21.0885, 105.9682), "KCN VSIP / Tiên Sơn (Bắc Ninh)", "VSIPバクニン", "VSIP Bac Ninh IP"),
        (&["que vo", "bac ninh"], (21.1578, 106.1322), "KCN Quế Võ (Bắc Ninh)", "クエヴォ工業団地", "Que Vo IP (Bac Ninh)"),
        (&["quang chau", "van trung", "dinh tram", "bac giang"], (21.2392, 106.1245), "KCN Quang Châu · Bắc Giang", "クアンチャウ工業団地", "Quang Chau IP"),
        (&["binh xuyen", "ba thien", "khai quang", "vinh yen", "vinh phuc"], (21.2680, 105.6610), "KCN Bình Xuyên · Vĩnh Phúc", "ビンフック工業団地", "Binh Xuyen IP"),
        (&["yen binh", "diem thuy", "song cong", "thai nguyen"], (21.4395, 105.8825), "KCN Yên Bình · Thái Nguyên", "イエンビン工業団地", "Yen Binh IP"),
        (&["dai an", "phuc dien", "tan truong", "hai duong"], (20.9462, 106.2835), "KCN Đại An · Hải Dương", "ダイアン工業団地", "Dai An IP (Hai Duong)"),
        (&["dong van", "chau son", "phu ly", "ha nam"], (20.6425, 105.9189), "KCN Đồng Văn (Hà Nam)", "ドンバン工業団地", "Dong Van IP (Ha Nam)"),
        (&["vsip hai phong", "thuy nguyen"], (20.9125, 106.6710), "KCN VSIP Hải Phòng", "VSIPハイフォン", "VSIP Hai Phong"),
        (&["trang due", "an duong"], (20.8672, 106.5825), "KCN Tràng Duệ (Hải Phòng)", "チャンドゥエ工業団地", "Trang Due IP"),
        (&["nomura"], (20.9102, 106.5784), "KCN Nomura (Hải Phòng)", "野村ハイフォン工業団地", "Nomura Hai Phong IP"),
        (&["dinh vu", "deep c", "cat hai"], (20.8354, 106.7621), "KCN Đình Vũ · Deep C (Hải Phòng)", "ディンヴー工業団地", "Dinh Vu IP (Hai Phong)"),
        (&["avani", "hai phong", "hong bang", "lach tray", "ngo quyen"], (20.8615, 106.6835), "Trung tâm Hải Phòng", "ハイフォン中心部", "Hai Phong Center"),
        (&["hung yen"], (20.9280, 106.0540), "Trung tâm / KCN Hưng Yên", "フンイエン", "Hung Yen"),
    ];

    for (keys, pt, vi, ja, en) in landmarks {
        if keys.iter().any(|k| norm.contains(k)) {
            return Some((*pt, vi, ja, en));
        }
    }
    None
}

fn clean_route_stop_segment(raw: &str) -> String {
    let trimmed = raw.trim();
    if let Some(open_idx) = trimmed.rfind('(') {
        if trimmed.ends_with(')') && open_idx >= 3 {
            let inside = strip_vi_lower(&trimmed[open_idx + 1..trimmed.len() - 1]);
            // Keep geographic province hints in parentheses, strip trip purpose notes
            let is_geo_hint = [
                "ha noi", "hai phong", "bac ninh", "hung yen", "vinh phuc", "ha nam",
                "hai duong", "bac giang", "thai nguyen", "quang ninh", "dong anh",
                "ha dong", "soc son", "me linh",
            ]
            .iter()
            .any(|g| inside.contains(g));
            if !is_geo_hint {
                return trimmed[..open_idx].trim().to_string();
            }
        }
    }
    trimmed.to_string()
}

pub fn split_multi_stop_route(route_text: &str) -> Vec<String> {
    let protected = route_text
        .replace("Hi-Tech", "Hi__HYPHEN__Tech")
        .replace("hi-tech", "hi__HYPHEN__tech")
        .replace("HI-TECH", "HI__HYPHEN__TECH");
    let normalized = protected
        .replace("->", "→")
        .replace("=>", "→")
        .replace("↔", "→")
        .replace('—', "→")
        .replace('–', "→")
        .replace('-', "→")
        .replace(';', "→");
    normalized
        .split('→')
        .map(|s| clean_route_stop_segment(&s.replace("__HYPHEN__", "-")))
        .filter(|s| !s.is_empty())
        .collect()
}

fn url_encode_query_value(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len() * 2);
    for b in raw.as_bytes() {
        match *b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' | b',' => {
                out.push(*b as char);
            }
            b' ' => out.push('+'),
            other => {
                out.push('%');
                out.push_str(&format!("{:02X}", other));
            }
        }
    }
    out
}

fn encode_stop_for_google_maps(stop: &str) -> String {
    // 1. Explicit coordinate pair "21.0321, 105.8126"
    let parts: Vec<&str> = stop.split(',').collect();
    if parts.len() == 2 {
        if let (Ok(lat), Ok(lng)) = (parts[0].trim().parse::<f64>(), parts[1].trim().parse::<f64>()) {
            if (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) {
                return format!("{:.5},{:.5}", lat, lng);
            }
        }
    }
    // 2. Known Northern Vietnam KCN / Landmark / District coordinate
    if let Some(((lat, lng), _, _, _)) = match_landmark_coord(stop) {
        return format!("{:.5},{:.5}", lat, lng);
    }
    // 3. Arbitrary street/building text -> encode full Vietnamese address query
    let norm = strip_vi_lower(stop);
    let with_country = if norm.contains("viet nam") || norm.contains("vietnam") {
        stop.to_string()
    } else {
        format!("{}, Việt Nam", stop)
    };
    url_encode_query_value(&with_country)
}

pub fn resolve_or_generate_multi_stop_maps_url(
    raw_maps_url: Option<&str>,
    route_text: &str,
) -> String {
    if let Some(existing) = raw_maps_url.map(str::trim).filter(|u| {
        !u.is_empty() && (u.starts_with("http://") || u.starts_with("https://"))
    }) {
        return existing.to_string();
    }
    let stops = split_multi_stop_route(route_text);
    if stops.is_empty() {
        return String::new();
    }
    if stops.len() == 1 {
        let q = encode_stop_for_google_maps(&stops[0]);
        return format!("https://www.google.com/maps/search/?api=1&query={}", q);
    }
    let origin = encode_stop_for_google_maps(&stops[0]);
    let dest = encode_stop_for_google_maps(&stops[stops.len() - 1]);
    if stops.len() == 2 {
        return format!(
            "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&travelmode=driving",
            origin, dest
        );
    }
    let waypoints = stops[1..stops.len() - 1]
        .iter()
        .map(|s| encode_stop_for_google_maps(s))
        .collect::<Vec<_>>()
        .join("%7C");
    format!(
        "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&waypoints={}&travelmode=driving",
        origin, dest, waypoints
    )
}

pub(crate) fn parse_coord_pair_token(raw: &str) -> Option<(f64, f64)> {
    let cleaned = raw.trim().replace("%2C", ",").replace("%2c", ",");
    let mut parts = cleaned.split(',');
    let lat = parts.next()?.trim().parse::<f64>().ok()?;
    let lng = parts.next()?.trim().parse::<f64>().ok()?;
    if parts.next().is_none() && (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) {
        Some((lat, lng))
    } else {
        None
    }
}

pub(crate) fn parse_origin_dest_coords_from_maps_url(
    maps_url: &str,
) -> (Option<(f64, f64)>, Option<(f64, f64)>) {
    let clean = maps_url.trim();
    if clean.is_empty() {
        return (None, None);
    }
    let mut origin_pt: Option<(f64, f64)> = None;
    let mut dest_pt: Option<(f64, f64)> = None;

    if let Some(q_idx) = clean.find('?') {
        let qs = &clean[q_idx + 1..];
        for kv in qs.split('&') {
            if let Some((k, v)) = kv.split_once('=') {
                match k {
                    "origin" => {
                        origin_pt = parse_coord_pair_token(v);
                    }
                    "destination" => {
                        dest_pt = parse_coord_pair_token(v);
                    }
                    "query" | "q" if origin_pt.is_none() => {
                        origin_pt = parse_coord_pair_token(v);
                    }
                    _ => {}
                }
            }
        }
    }
    (origin_pt, dest_pt)
}

pub(crate) fn extract_or_derive_pickup_dropoff(
    r: &sqlx::postgres::PgRow,
    route_vi: &str,
) -> (String, Option<f64>, Option<f64>, String, Option<f64>, Option<f64>) {
    let db_pickup = r
        .try_get::<String, _>("pickup_text")
        .unwrap_or_default()
        .trim()
        .to_string();
    let db_dropoff = r
        .try_get::<String, _>("dropoff_text")
        .unwrap_or_default()
        .trim()
        .to_string();
    let maps_url_str = r.try_get::<String, _>("maps_url").unwrap_or_default();
    let (url_orig, url_dest) = parse_origin_dest_coords_from_maps_url(&maps_url_str);

    let mut p_lat = r
        .try_get::<Option<f64>, _>("pickup_lat")
        .ok()
        .flatten()
        .or_else(|| url_orig.map(|c| c.0));
    let mut p_lng = r
        .try_get::<Option<f64>, _>("pickup_lng")
        .ok()
        .flatten()
        .or_else(|| url_orig.map(|c| c.1));
    let mut d_lat = r
        .try_get::<Option<f64>, _>("dropoff_lat")
        .ok()
        .flatten()
        .or_else(|| url_dest.map(|c| c.0));
    let mut d_lng = r
        .try_get::<Option<f64>, _>("dropoff_lng")
        .ok()
        .flatten()
        .or_else(|| url_dest.map(|c| c.1));

    let (pickup_text, dropoff_text) = if db_pickup.is_empty() && db_dropoff.is_empty() {
        let stops = split_multi_stop_route(route_vi);
        let p = stops.first().cloned().unwrap_or_default();
        let d = if stops.len() > 1 {
            stops[1..].join(" → ")
        } else {
            String::new()
        };
        (p, d)
    } else {
        (db_pickup, db_dropoff)
    };

    if (p_lat.is_none() || p_lng.is_none()) && !pickup_text.is_empty() {
        if let Some(((lat, lng), _, _, _)) = match_landmark_coord(&pickup_text) {
            p_lat = Some(lat);
            p_lng = Some(lng);
        }
    }
    if (d_lat.is_none() || d_lng.is_none()) && !dropoff_text.is_empty() {
        if let Some(((lat, lng), _, _, _)) = match_landmark_coord(&dropoff_text) {
            d_lat = Some(lat);
            d_lng = Some(lng);
        }
    }

    (pickup_text, p_lat, p_lng, dropoff_text, d_lat, d_lng)
}

#[allow(clippy::too_many_arguments)]
fn build_maps_url_for_pickup_dropoff(
    raw_maps_url: Option<&str>,
    pickup_txt: &str,
    p_lat: Option<f64>,
    p_lng: Option<f64>,
    dropoff_txt: &str,
    d_lat: Option<f64>,
    d_lng: Option<f64>,
    route_text: &str,
) -> String {
    if let Some(existing) = raw_maps_url.map(str::trim).filter(|u| {
        !u.is_empty() && (u.starts_with("http://") || u.starts_with("https://"))
    }) {
        return existing.to_string();
    }

    let origin_tok = match (p_lat, p_lng) {
        (Some(lat), Some(lng)) if (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) => {
            Some(format!("{:.5},{:.5}", lat, lng))
        }
        _ if !pickup_txt.trim().is_empty() => Some(encode_stop_for_google_maps(pickup_txt.trim())),
        _ => None,
    };

    let dest_tok = match (d_lat, d_lng) {
        (Some(lat), Some(lng)) if (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) => {
            Some(format!("{:.5},{:.5}", lat, lng))
        }
        _ if !dropoff_txt.trim().is_empty() => Some(encode_stop_for_google_maps(dropoff_txt.trim())),
        _ => None,
    };

    match (origin_tok, dest_tok) {
        (Some(o), Some(d)) => format!(
            "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&travelmode=driving",
            o, d
        ),
        (Some(o), None) => format!("https://www.google.com/maps/search/?api=1&query={}", o),
        (None, Some(d)) => format!("https://www.google.com/maps/search/?api=1&query={}", d),
        (None, None) => resolve_or_generate_multi_stop_maps_url(None, route_text),
    }
}

fn branch_depot_hub(branch_code: &str) -> (f64, f64, &'static str, &'static str, &'static str) {
    let up = branch_code.to_uppercase();
    if up.starts_with("HCM") || up == "SG" {
        (10.7885, 106.7025, "Bãi xe Chi nhánh TP. Hồ Chí Minh", "ホーチミン拠点車庫", "Ho Chi Minh City Depot")
    } else if up == "DN" || up.contains("QN-MT") {
        (16.0595, 108.1715, "Bãi xe Chi nhánh Đà Nẵng · Miền Trung", "ダナン中部車庫", "Da Nang Central Depot")
    } else if up == "NA" {
        (18.6795, 105.6425, "Bãi xe Chi nhánh Nghệ An (VSIP)", "ゲアンVSIP車庫", "Nghe An VSIP Depot")
    } else if up == "TH" {
        (19.8065, 105.7765, "Bãi xe Chi nhánh Thanh Hóa", "タインホア車庫", "Thanh Hoa Depot")
    } else if up.starts_with("HP") {
        (20.8588, 106.6845, "Bãi xe Chi nhánh Hải Phòng", "ハイフォン拠点車庫", "Hai Phong Branch Depot")
    } else if up == "QN" {
        (20.9599, 107.0425, "Bãi xe Chi nhánh Quảng Ninh", "クアンニン車庫", "Quang Ninh Depot")
    } else if up == "HD" {
        (20.9385, 106.3145, "Bãi xe Chi nhánh Hải Dương", "ハイズオン車庫", "Hai Duong Depot")
    } else if up == "TB" {
        (20.4465, 106.3365, "Bãi xe Chi nhánh Thái Bình", "タイビン車庫", "Thai Binh Depot")
    } else if up == "NB" {
        (20.2506, 105.9745, "Bãi xe Chi nhánh Ninh Bình", "ニンビン車庫", "Ninh Binh Depot")
    } else if up == "BG" {
        (21.2585, 106.1625, "Bãi xe Chi nhánh Bắc Giang", "バクザン車庫", "Bac Giang Depot")
    } else if up == "TN" {
        (21.4955, 105.8655, "Bãi xe Chi nhánh Thái Nguyên", "タイグエン車庫", "Thai Nguyen Depot")
    } else if up.contains("BN") {
        (21.1782, 106.0715, "Bãi xe Chi nhánh Bắc Ninh", "バクニン拠点車庫", "Bac Ninh Branch Depot")
    } else if up == "VP" {
        (21.2890, 105.6345, "Bãi xe Chi nhánh Vĩnh Phúc", "ヴィンフック拠点車庫", "Vinh Phuc Branch Depot")
    } else if up == "HY" {
        (20.9280, 106.0540, "Bãi xe Chi nhánh Hưng Yên", "フンイエン拠点車庫", "Hung Yen Branch Depot")
    } else if up == "HNM" || up.contains("HNAM") || up.contains("HNA") {
        (20.6350, 105.9160, "Bãi xe Chi nhánh Hà Nam", "ハナム拠点車庫", "Ha Nam Branch Depot")
    } else if up.contains("HL") {
        (21.0065, 105.5365, "Trạm xe Khu CNC Hòa Lạc", "ホアラック車庫", "Hoa Lac Hi-Tech Hub")
    } else if up.contains("CG") || up.contains("MD") {
        (21.0215, 105.7845, "Trạm xe Cầu Giấy · Mỹ Đình", "カウザイ・ミーディン車庫", "Cau Giay · My Dinh Hub")
    } else if up.contains("LB") || up.contains("GL") {
        (21.0465, 105.8860, "Trạm xe Long Biên", "ロンビエン車庫", "Long Bien Hub")
    } else if up.contains("HN-NB") {
        (21.2145, 105.8035, "Trạm xe Sân bay Nội Bài", "ノイバイ空港待機所", "Noi Bai Airport Station")
    } else if up.contains("TL") || up.contains("DA") {
        (21.1195, 105.7825, "Trạm xe KCN Thăng Long · Đông Anh", "タンロン工業団地車庫", "Thang Long IP Hub")
    } else {
        (21.0338, 105.8140, "Bãi xe Trung tâm Hà Nội (Ba Đình)", "ハノイ中央車庫（バーディン）", "Hanoi Central Depot (Ba Dinh)")
    }
}

fn resolve_route_endpoints_and_corridor(
    route_vi: &str,
    branch_code: &str,
) -> ((f64, f64), (f64, f64), Vec<[f64; 2]>) {
    let parts: Vec<&str> = route_vi
        .split(['→', '↔', '-'])
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != ">")
        .collect();

    let mut pts: Vec<(f64, f64)> = Vec::new();
    for p in &parts {
        if let Some((coord, _, _, _)) = match_landmark_coord(p) {
            pts.push(coord);
        }
    }
    if pts.len() < 2 {
        if let Some((coord, _, _, _)) = match_landmark_coord(route_vi) {
            if pts.first().copied() != Some(coord) {
                pts.push(coord);
            }
        }
    }

    let hub = branch_depot_hub(branch_code);
    let default_dest = if branch_code.to_uppercase().contains("HP") {
        (20.8354, 106.7621)
    } else {
        (21.1186, 105.7812)
    };

    let pickup = pts.first().copied().unwrap_or((hub.0, hub.1));
    let dropoff = if pts.len() >= 2 {
        *pts.last().unwrap()
    } else if (pickup.0 - default_dest.0).abs() + (pickup.1 - default_dest.1).abs() > 0.02 {
        default_dest
    } else {
        (21.0285, 105.8542)
    };

    let mut poly: Vec<[f64; 2]> = vec![[pickup.0, pickup.1]];
    if (dropoff.1 - pickup.1).abs() > 0.18 && (dropoff.1 > 106.0 || pickup.1 > 106.0) {
        // East corridor: Vành đai 2 -> Cầu Vĩnh Tuy -> Cổ Linh -> QL1A/CT.04 (Bắc Ninh / Hải Phòng)
        let eastbound = dropoff.1 > pickup.1;
        let mut wps = vec![
            [21.0125, 105.8485],
            [21.0038, 105.8752], // Cầu Vĩnh Tuy
            [21.0245, 105.9015], // Nút giao Cổ Linh
        ];
        if dropoff.0 > 21.10 || pickup.0 > 21.10 {
            wps.push([21.0690, 105.9465]); // Cao tốc Hà Nội – Bắc Ninh (CT.01)
            wps.push([21.1320, 106.0350]); // TP. Bắc Ninh
            wps.push([21.1558, 106.1025]); // QL18 Quế Võ
        } else {
            wps.push([20.9850, 105.9680]); // Cao tốc Hà Nội – Hải Phòng (CT.04)
            wps.push([20.9210, 106.2850]);
            wps.push([20.8580, 106.6150]);
        }
        if !eastbound {
            wps.reverse();
        }
        poly.extend(wps);
    } else if (pickup.1 - dropoff.1).abs() > 0.16 && (dropoff.1 < 105.68 || pickup.1 < 105.68) {
        // West corridor: Đại lộ Thăng Long -> Hòa Lạc
        let westbound = dropoff.1 < pickup.1;
        let mut wps = vec![
            [21.0072, 105.7885], // Nút giao BigC Thăng Long
            [21.0046, 105.7248], // An Khánh Km9+600
            [20.9992, 105.6380], // Quốc Oai
            [20.9985, 105.5580], // Nút giao Hòa Lạc
        ];
        if !westbound {
            wps.reverse();
        }
        poly.extend(wps);
    } else if pickup.0 < 21.07 && dropoff.0 > 21.10 {
        // Northbound: Đường Võ Chí Công (west of Hồ Tây) -> Cầu Nhật Tân -> Võ Nguyên Giáp / Võ Văn Kiệt
        poly.push([21.0412, 105.8056]);
        poly.push([21.0565, 105.8058]);
        poly.push([21.0712, 105.8115]); // Võ Chí Công – Xuân La
        poly.push([21.0935, 105.8216]); // Cầu Nhật Tân
        poly.push([21.1145, 105.8148]);
        if dropoff.0 > 21.18 {
            poly.push([21.1685, 105.8068]); // Võ Nguyên Giáp -> Nội Bài
        }
    } else if pickup.0 > 21.10 && dropoff.0 < 21.07 {
        // Southbound from Nội Bài / Đông Anh -> Cầu Nhật Tân -> Võ Chí Công
        if pickup.0 > 21.18 {
            poly.push([21.1685, 105.8068]);
        }
        poly.push([21.1145, 105.8148]);
        poly.push([21.0935, 105.8216]);
        poly.push([21.0712, 105.8115]);
        poly.push([21.0565, 105.8058]);
        poly.push([21.0412, 105.8056]);
    } else if pickup.0 - dropoff.0 > 0.20 || dropoff.0 - pickup.0 > 0.20 {
        // South corridor: Pháp Vân – Cầu Giẽ (Hà Nam / Ninh Bình)
        let southbound = dropoff.0 < pickup.0;
        let mut wps = vec![
            [20.9715, 105.8455], // Nút giao Pháp Vân
            [20.8480, 105.8825], // Thường Tín
            [20.7150, 105.9080], // Phú Xuyên
        ];
        if !southbound {
            wps.reverse();
        }
        poly.extend(wps);
    } else {
        // Inner-city arterial road bend (Kim Mã – Nguyễn Chí Thanh – Vành đai 2/3)
        poly.push([
            pickup.0 + (dropoff.0 - pickup.0) * 0.35,
            pickup.1 + (dropoff.1 - pickup.1) * 0.18,
        ]);
        poly.push([
            pickup.0 + (dropoff.0 - pickup.0) * 0.70,
            pickup.1 + (dropoff.1 - pickup.1) * 0.82,
        ]);
    }
    poly.push([dropoff.0, dropoff.1]);

    (pickup, dropoff, poly)
}

fn interpolate_polyline(poly: &[[f64; 2]], t: f64) -> (f64, f64) {
    if poly.is_empty() {
        return (21.0338, 105.8140);
    }
    if poly.len() == 1 {
        return (poly[0][0], poly[0][1]);
    }
    let clamped = t.clamp(0.0, 1.0);
    let scaled = clamped * ((poly.len() - 1) as f64);
    let idx = (scaled.floor() as usize).min(poly.len() - 2);
    let frac = scaled - (idx as f64);
    let a = poly[idx];
    let b = poly[idx + 1];
    (a[0] + (b[0] - a[0]) * frac, a[1] + (b[1] - a[1]) * frac)
}

/// SCR_WEB_004 Tab 6 — Live Fleet Map, Vehicle Operational States & Overdue Trips
async fn get_dispatch_fleet_map(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<FleetMapQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    let target_date = q
        .date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();
    let branch_filter = q
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let status_filter = q
        .status_filter
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());

    let kpi = compute_dispatch_kpi(&state, &target_date, branch_filter).await?;

    // 1. Fetch all fleet vehicles (optionally filtered by branch)
    let veh_rows = crate::db::query(
        "SELECT v.*, br.code AS branch_code,
                br.name_vi AS branch_name_vi, br.name_ja AS branch_name_ja, br.name_en AS branch_name_en,
                dp.id AS paired_driver_id, dp.license_class AS paired_driver_license,
                da.full_name AS paired_driver_name, da.phone AS paired_driver_phone,
                COALESCE(dp.spoken_langs_csv, '') AS paired_driver_langs,
                (SELECT COUNT(*) FROM driver_leave_periods lv WHERE lv.driver_id = dp.id AND NOT (lv.to_date < ? OR lv.from_date > ?)) AS drv_leave_cnt,
                (SELECT vm.maint_type FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = v.id AND NOT (vm.to_date < ? OR vm.from_date > ?) LIMIT 1) AS active_maint_type,
                (SELECT vm.to_date FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = v.id AND NOT (vm.to_date < ? OR vm.from_date > ?) LIMIT 1) AS active_maint_to,
                (SELECT vm.note FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = v.id AND NOT (vm.to_date < ? OR vm.from_date > ?) LIMIT 1) AS active_maint_note,
                (SELECT COUNT(*) FROM monthly_off_schedules mo WHERE mo.vehicle_id = v.id AND mo.off_date = ?) AS mo_cnt,
                CAST(COALESCE((SELECT m.gps_km FROM daily_mileage_settlements m WHERE m.vehicle_id = v.id AND m.service_date = ? LIMIT 1), 0.0) AS DOUBLE PRECISION) AS settled_gps_km,
                CAST(COALESCE((SELECT c.daily_km_limit FROM contracts c WHERE c.paired_vehicle_id = v.id LIMIT 1), 100) AS BIGINT) AS contract_limit_km
         FROM vehicles v
         LEFT JOIN branches br ON br.id = v.branch_id
         LEFT JOIN LATERAL (
             SELECT dp2.id, dp2.account_id, dp2.license_class, dp2.spoken_langs_csv
             FROM driver_profiles dp2
             WHERE COALESCE(NULLIF(dp2.today_vehicle_id, ''), dp2.default_vehicle_id) = v.id
             ORDER BY CASE WHEN dp2.today_vehicle_id = v.id THEN 0 ELSE 1 END, dp2.id ASC
             LIMIT 1
         ) dp ON TRUE
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(v.branch_id) = UPPER(?))
         ORDER BY v.id ASC",
    )
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_all(&state.db)
    .await?;

    // 2. Fetch today's active bookings
    let today_bookings = query_bookings_for_date(&state, &target_date, branch_filter).await?;

    // 3. Fetch all overdue unfinished past bookings (end_date < target_date & trip_step != 'DONE')
    let (overdue_trips, _) = query_paginated_bookings(
        &state,
        false,
        &target_date,
        branch_filter,
        Some("overdue"),
        None,
        1,
        200,
    )
    .await?;

    let mut summary = FleetMapSummaryDto {
        total_vehicles: 0,
        on_trip_count: 0,
        pickup_count: 0,
        waiting_count: 0,
        completed_today_count: 0,
        idle_count: 0,
        overdue_count: 0,
        need_sub_count: 0,
        monthly_off_count: 0,
        maintenance_count: 0,
    };

    let mut all_vehicles: Vec<FleetVehicleMapDto> = Vec::with_capacity(veh_rows.len());

    for (idx, vr) in veh_rows.into_iter().enumerate() {
        let vid: String = vr.get("id");
        let plate: String = vr.get("plate_no");
        let model: String = vr.get("model_name");
        let bcode: String = vr
            .get::<Option<String>, _>("branch_code")
            .unwrap_or_else(|| "HN".to_string());
        let maint_type: Option<String> = vr.get("active_maint_type");
        let maint_to: Option<String> = vr.get("active_maint_to");
        let maint_note: Option<String> = vr.get("active_maint_note");
        let has_mo = vr.get::<i64, _>("mo_cnt") > 0;
        let raw_lat: f64 = vr.get("gps_lat");
        let raw_lng: f64 = vr.get("gps_lng");
        let raw_spd: f64 = vr.get("gps_speed_kmh");
        let settled_km: f64 = vr.get("settled_gps_km");
        let limit_km: i64 = vr.get("contract_limit_km");

        let veh_today_trips: Vec<&BookingDto> = today_bookings
            .iter()
            .filter(|b| b.vehicle_id.as_deref() == Some(vid.as_str()) && !b.is_monthly_off)
            .collect();
        let veh_overdue_trip: Option<&BookingDto> = overdue_trips
            .iter()
            .find(|b| b.vehicle_id.as_deref() == Some(vid.as_str()));

        // Pick primary active trip for this vehicle (priority: ONBOARD > PICKUP > NEED_SUB > Overdue > WAITING > DONE)
        let chosen_booking: Option<&BookingDto> = veh_today_trips
            .iter()
            .copied()
            .find(|b| b.trip_step.eq_ignore_ascii_case("ONBOARD"))
            .or_else(|| {
                veh_today_trips
                    .iter()
                    .copied()
                    .find(|b| b.trip_step.eq_ignore_ascii_case("PICKUP"))
            })
            .or_else(|| {
                veh_today_trips
                    .iter()
                    .copied()
                    .find(|b| b.status.eq_ignore_ascii_case("NEED_SUB"))
            })
            .or(veh_overdue_trip)
            .or_else(|| {
                veh_today_trips
                    .iter()
                    .copied()
                    .find(|b| b.trip_step.eq_ignore_ascii_case("WAITING"))
            })
            .or_else(|| veh_today_trips.first().copied());

        let today_booking_km: f64 = veh_today_trips.iter().map(|b| b.gps_service_km).sum();
        let effective_today_km = settled_km.max(today_booking_km);

        // Deterministic circular spread offset around depots so parked fleet markers don't overlap 100%
        let angle = (idx as f64) * 2.39996;
        let radius = 0.0045 + ((idx % 5) as f64) * 0.0022;
        let jitter_lat = angle.sin() * radius;
        let jitter_lng = angle.cos() * radius;
        let has_custom_telemetry =
            (raw_lat - 21.0285).abs() > 0.0008 || (raw_lng - 105.8542).abs() > 0.0008;

        let (fleet_state, lat, lng, speed_kmh, loc_vi, loc_ja, loc_en, active_dto) =
            if maint_type.is_some() {
                let hub = branch_depot_hub(&bcode);
                (
                    "maintenance".to_string(),
                    hub.0 + jitter_lat * 0.6,
                    hub.1 + jitter_lng * 0.6,
                    0.0,
                    format!("Xưởng kỹ thuật · {}", hub.2),
                    format!("整備工場 · {}", hub.3),
                    format!("Service Workshop · {}", hub.4),
                    None,
                )
            } else if let Some(bk) = chosen_booking {
                let (pickup, dropoff, poly) =
                    resolve_route_endpoints_and_corridor(&bk.route_vi, &bk.branch);
                let step_up = bk.trip_step.to_uppercase();
                let st_up = bk.status.to_uppercase();

                let (state_code, pos, spd, l_vi, l_ja, l_en) = if bk.is_overdue {
                    let frac = if step_up == "ONBOARD" { 0.68 } else { 0.05 };
                    let p = interpolate_polyline(&poly, frac);
                    (
                        "overdue",
                        p,
                        0.0,
                        format!("⏰ Treo ca quá hạn ({}) · {}", bk.end_date, bk.route_vi),
                        format!("⏰ 未完了超過（{}）· {}", bk.end_date, bk.route_ja),
                        format!("⏰ Overdue Unclosed ({}) · {}", bk.end_date, bk.route_en),
                    )
                } else if st_up == "NEED_SUB" {
                    (
                        "need_sub",
                        (pickup.0 + jitter_lat * 0.3, pickup.1 + jitter_lng * 0.3),
                        0.0,
                        format!("Chờ gán xe thay thế (BU) · {}", bk.route_vi),
                        format!("代替車両手配待ち · {}", bk.route_ja),
                        format!("Awaiting Substitute (BU) · {}", bk.route_en),
                    )
                } else if step_up == "ONBOARD" {
                    let frac = 0.42 + ((idx % 4) as f64) * 0.11;
                    let p = if has_custom_telemetry && raw_spd > 0.0 {
                        (raw_lat, raw_lng)
                    } else {
                        interpolate_polyline(&poly, frac)
                    };
                    let s = if raw_spd > 1.0 {
                        raw_spd
                    } else {
                        42.0 + ((idx % 5) as f64) * 4.5
                    };
                    (
                        "on_trip",
                        p,
                        s,
                        format!("Đang chở khách · {}", bk.route_vi),
                        format!("乗客輸送中 · {}", bk.route_ja),
                        format!("Passenger Onboard · {}", bk.route_en),
                    )
                } else if step_up == "PICKUP" {
                    let p = (pickup.0 - 0.0075 + jitter_lat * 0.2, pickup.1 - 0.0068 + jitter_lng * 0.2);
                    let s = if raw_spd > 1.0 { raw_spd } else { 28.0 + ((idx % 3) as f64) * 3.0 };
                    (
                        "pickup",
                        p,
                        s,
                        format!("Đang tới điểm đón · {}", bk.passenger),
                        format!("迎車地点へ移動中 · {}", bk.passenger),
                        format!("Approaching Pickup · {}", bk.passenger),
                    )
                } else if step_up == "DONE" {
                    (
                        "completed_today",
                        (dropoff.0 + jitter_lat * 0.25, dropoff.1 + jitter_lng * 0.25),
                        0.0,
                        format!("Đã hoàn thành ca · {}", bk.route_vi),
                        format!("本日運行完了 · {}", bk.route_ja),
                        format!("Shift Completed · {}", bk.route_en),
                    )
                } else {
                    (
                        "waiting",
                        (pickup.0 + jitter_lat * 0.25, pickup.1 + jitter_lng * 0.25),
                        0.0,
                        format!("Chờ xuất phát ({}) · {}", bk.start_time, bk.route_vi),
                        format!("出発待機（{}）· {}", bk.start_time, bk.route_ja),
                        format!("Ready for Shift ({}) · {}", bk.start_time, bk.route_en),
                    )
                };

                let trip_dto = FleetActiveTripDto {
                    booking_id: bk.id.clone(),
                    booking_no: bk.booking_no.clone(),
                    passenger: bk.passenger.clone(),
                    customer_name: bk.customer_name.clone().unwrap_or_default(),
                    rental_type: bk.ui_type.clone(),
                    start_date: bk.start_date.clone(),
                    end_date: bk.end_date.clone(),
                    start_time: bk.start_time.clone(),
                    end_time: bk.end_time.clone(),
                    status: bk.status.clone(),
                    trip_step: bk.trip_step.clone(),
                    is_overdue: bk.is_overdue,
                    overdue_kind: bk.overdue_kind.clone(),
                    route_vi: bk.route_vi.clone(),
                    route_ja: bk.route_ja.clone(),
                    route_en: bk.route_en.clone(),
                    maps_url: bk.maps_url.clone(),
                    gps_service_km: bk.gps_service_km,
                    pickup_lat: pickup.0,
                    pickup_lng: pickup.1,
                    dropoff_lat: dropoff.0,
                    dropoff_lng: dropoff.1,
                    route_polyline: poly,
                };

                (
                    state_code.to_string(),
                    pos.0,
                    pos.1,
                    spd,
                    l_vi,
                    l_ja,
                    l_en,
                    Some(trip_dto),
                )
            } else if has_mo {
                let hub = branch_depot_hub(&bcode);
                (
                    "monthly_off".to_string(),
                    hub.0 + jitter_lat,
                    hub.1 + jitter_lng,
                    0.0,
                    format!("Khách nghỉ tháng (Sẵn sàng điều tạm) · {}", hub.2),
                    format!("月極運休（臨時配車可）· {}", hub.3),
                    format!("Monthly Off Pool (Ready) · {}", hub.4),
                    None,
                )
            } else {
                let hub = branch_depot_hub(&bcode);
                let pos = if has_custom_telemetry {
                    (raw_lat + jitter_lat * 0.25, raw_lng + jitter_lng * 0.25)
                } else {
                    (hub.0 + jitter_lat, hub.1 + jitter_lng)
                };
                (
                    "idle".to_string(),
                    pos.0,
                    pos.1,
                    0.0,
                    hub.2.to_string(),
                    hub.3.to_string(),
                    hub.4.to_string(),
                    None,
                )
            };

        let eff_drv_id = active_dto
            .as_ref()
            .and_then(|_| chosen_booking.and_then(|b| b.driver_id.clone()))
            .or_else(|| vr.get::<Option<String>, _>("paired_driver_id"));
        let eff_drv_name = chosen_booking
            .and_then(|b| b.driver_name.clone())
            .or_else(|| vr.get::<Option<String>, _>("paired_driver_name"));
        let eff_drv_phone = chosen_booking
            .and_then(|b| b.driver_phone.clone())
            .or_else(|| {
                crate::domain::crypto_vault::decrypt_opt_phone(
                    vr.get::<Option<String>, _>("paired_driver_phone"),
                )
            });
        let langs_raw: String = vr.get("paired_driver_langs");
        let langs: Vec<String> = langs_raw
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string)
            .collect();

        let gps_provider = crate::routes::vehicles::normalize_gps_provider(
            vr.try_get::<String, _>("gps_provider").ok().as_deref(),
        );
        let gps_device_id: String = vr
            .try_get::<String, _>("gps_device_id")
            .unwrap_or_default()
            .trim()
            .to_string();
        let last_gps_src_db: String = vr
            .try_get::<String, _>("last_gps_source")
            .unwrap_or_else(|_| "APP_GPS".to_string());
        let last_gps_at: String = vr.try_get::<String, _>("last_gps_at").unwrap_or_default();
        let gps_linkage_status = crate::routes::vehicles::compute_gps_linkage_status(
            &gps_provider,
            &gps_device_id,
            &last_gps_src_db,
        )
        .to_string();
        let seats_val: i64 = vr.get("seats");
        let raw_rp: String = vr.try_get::<String, _>("routing_profile").unwrap_or_default();
        let routing_profile = if raw_rp.trim().is_empty()
            || (raw_rp == "CAR_SUV_MPV" && (seats_val <= 5 || seats_val >= 12))
        {
            crate::routes::vehicles::suggested_routing_profile(seats_val, &model).to_string()
        } else {
            crate::routes::vehicles::normalize_routing_profile(Some(&raw_rp), seats_val, &model)
        };
        let allow_toll_highway = vr.try_get::<i64, _>("allow_toll_highway").unwrap_or(1) != 0;

        let gps_source = if gps_linkage_status == "OBD_LIVE" {
            "OBD_BLACKBOX".to_string()
        } else if has_custom_telemetry {
            "DEVICE_GPS".to_string()
        } else {
            "ROUTE_SCHEDULE_SYNC".to_string()
        };

        all_vehicles.push(FleetVehicleMapDto {
            vehicle_id: vid,
            plate_no: plate,
            model_name: model,
            seats: seats_val,
            min_license: vr.get("min_license"),
            color_vi: vr.get("color_vi"),
            color_ja: vr.get("color_ja"),
            color_en: vr.get("color_en"),
            branch: bcode,
            branch_name_vi: vr.get::<Option<String>, _>("branch_name_vi").unwrap_or_default(),
            branch_name_ja: vr.get::<Option<String>, _>("branch_name_ja").unwrap_or_default(),
            branch_name_en: vr.get::<Option<String>, _>("branch_name_en").unwrap_or_default(),
            current_odo_km: vr.get("current_odo_km"),
            idle_days: vr.get("idle_days"),
            fleet_state,
            gps_source,
            gps_provider,
            gps_device_id,
            gps_linkage_status,
            last_gps_at,
            routing_profile,
            allow_toll_highway,
            lat,
            lng,
            speed_kmh,
            location_vi: loc_vi,
            location_ja: loc_ja,
            location_en: loc_en,
            driver_id: eff_drv_id,
            driver_name: eff_drv_name,
            driver_phone: eff_drv_phone,
            driver_license: vr.get("paired_driver_license"),
            driver_langs: langs,
            driver_on_leave: vr.get::<i64, _>("drv_leave_cnt") > 0,
            maint_type: maint_type.as_deref().map(norm_maint_kind),
            maint_to_date: maint_to,
            maint_note,
            today_gps_km: effective_today_km,
            daily_limit_km: limit_km,
            today_trip_count: veh_today_trips.len() as i64,
            active_booking: active_dto,
        });
    }

    // 1. Apply search_kw first so chip summary counts always match the searched/branch-filtered dataset!
    let search_matched_vehicles: Vec<FleetVehicleMapDto> = all_vehicles
        .into_iter()
        .filter(|v| {
            if let Some(kw) = search_kw {
                let needle = kw.to_lowercase();
                let hay = format!(
                    "{} {} {} {} {} {} {}",
                    v.plate_no,
                    v.model_name,
                    v.branch,
                    v.driver_name.as_deref().unwrap_or(""),
                    v.location_vi,
                    v.active_booking
                        .as_ref()
                        .map(|b| b.booking_no.as_str())
                        .unwrap_or(""),
                    v.active_booking
                        .as_ref()
                        .map(|b| b.passenger.as_str())
                        .unwrap_or(""),
                )
                .to_lowercase();
                if !hay.contains(&needle) {
                    return false;
                }
            }
            true
        })
        .collect();

    for v in &search_matched_vehicles {
        summary.total_vehicles += 1;
        match v.fleet_state.as_str() {
            "on_trip" => summary.on_trip_count += 1,
            "pickup" => summary.pickup_count += 1,
            "waiting" => summary.waiting_count += 1,
            "completed_today" => summary.completed_today_count += 1,
            "overdue" => summary.overdue_count += 1,
            "need_sub" => summary.need_sub_count += 1,
            "monthly_off" => summary.monthly_off_count += 1,
            "maintenance" => summary.maintenance_count += 1,
            _ => summary.idle_count += 1,
        }
    }

    // 2. Apply status_filter chip selection
    let filtered_vehicles: Vec<FleetVehicleMapDto> = search_matched_vehicles
        .into_iter()
        .filter(|v| {
            if let Some(sf) = status_filter {
                let matched = match sf.to_lowercase().as_str() {
                    "moving" => matches!(v.fleet_state.as_str(), "on_trip" | "pickup"),
                    "on_trip" => v.fleet_state == "on_trip",
                    "pickup" => v.fleet_state == "pickup",
                    "waiting" => matches!(v.fleet_state.as_str(), "waiting" | "completed_today"),
                    "idle" => matches!(v.fleet_state.as_str(), "idle" | "monthly_off"),
                    "overdue" => matches!(v.fleet_state.as_str(), "overdue" | "need_sub"),
                    "maintenance" => v.fleet_state == "maintenance",
                    other => v.fleet_state == other,
                };
                if !matched {
                    return false;
                }
            }
            true
        })
        .collect();

    let map_engine_cfg = crate::routes::map_engine::load_public_client_config(&state.db)
        .await
        .ok();

    Ok(api_ok(serde_json::json!({
        "date": target_date,
        "kpi": kpi,
        "summary": summary,
        "map_engine": map_engine_cfg,
        "vehicles": filtered_vehicles,
        "overdue_trips": overdue_trips,
    })))
}

async fn upsert_mileage_settlement_for_booking(
    state: &AppState,
    vehicle_id: &str,
    driver_id: Option<&str>,
    contract_id: Option<&str>,
    customer_profile_id: Option<&str>,
    service_date: &str,
) -> Result<f64, ApiError> {
    let sum_km: f64 = crate::db::query_scalar(
        "SELECT CAST(COALESCE(SUM(gps_service_km), 0.0) AS DOUBLE PRECISION)
         FROM bookings
         WHERE vehicle_id = ? AND start_date = ? AND status IN ('CONFIRMED', 'SUB_ASSIGNED')",
    )
    .bind(vehicle_id)
    .bind(service_date)
    .fetch_one(&state.db)
    .await?;

    let (daily_limit, over_rate) = if let Some(c_id) = contract_id {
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

    let excess_km = (sum_km - daily_limit as f64).max(0.0);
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
    .bind(service_date)
    .bind(vehicle_id)
    .bind(driver_id)
    .bind(contract_id)
    .bind(customer_profile_id)
    .bind(sum_km)
    .bind(daily_limit)
    .bind(over_rate)
    .bind(excess_km)
    .bind(excess_fee)
    .execute(&state.db)
    .await?;

    Ok(sum_km)
}

#[derive(Deserialize)]
pub struct ResolveBookingStatusReq {
    pub action: String, // COMPLETE | NO_SHOW_CANCEL | EXTEND_DATE
    pub gps_service_km: Option<f64>,
    pub new_end_date: Option<String>,
    pub note: Option<String>,
}

/// Admin endpoint to reconcile unfinished/overdue or active bookings:
/// - `COMPLETE`: Forces `trip_step = 'DONE'`, records GPS Km, and settles `daily_mileage_settlements`.
/// - `NO_SHOW_CANCEL`: Marks `status = 'CANCELLED'` when passenger never boarded / trip unpicked at EOD.
/// - `EXTEND_DATE`: Extends `end_date` for multi-day / overnight overtime trips.
async fn resolve_booking_status(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(booking_id): Path<String>,
    Json(req): Json<ResolveBookingStatusReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;

    let row = crate::db::query(
        "SELECT id, start_date, end_date, status, trip_step, vehicle_id, driver_id,
                contract_id, customer_profile_id, gps_service_km, dispatch_note
         FROM bookings WHERE id = ?",
    )
    .bind(&booking_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Booking not found"))?;

    let start_date: String = row.get("start_date");
    let orig_status: String = row.get("status");
    let orig_step: String = row.get("trip_step");
    let orig_note: String = row.get("dispatch_note");
    let custom_note = req.note.as_deref().map(str::trim).unwrap_or("");
    let action_up = req.action.trim().to_uppercase();
    let mut new_status = orig_status.clone();
    let mut new_trip_step = orig_step.clone();

    match action_up.as_str() {
        "COMPLETE" => {
            new_trip_step = "DONE".to_string();
            if matches!(orig_status.as_str(), "NEED_SUB" | "PENDING_CORP") {
                new_status = "CONFIRMED".to_string();
            }
            let cur_km: f64 = row.get("gps_service_km");
            let final_km = req.gps_service_km.unwrap_or(cur_km).max(0.0);
            let audit = if custom_note.is_empty() {
                "[Admin chốt hoàn thành ca]".to_string()
            } else {
                format!("[Admin chốt hoàn thành ca] {}", custom_note)
            };
            let merged_note = if orig_note.trim().is_empty() {
                audit
            } else {
                format!("{} | {}", orig_note.trim(), audit)
            };

            crate::db::query(
                "UPDATE bookings
                 SET trip_step = 'DONE',
                     status = CASE WHEN status IN ('NEED_SUB', 'PENDING_CORP') THEN 'CONFIRMED' ELSE status END,
                     gps_service_km = ?,
                     dispatch_note = ?
                 WHERE id = ?",
            )
            .bind(final_km)
            .bind(&merged_note)
            .bind(&booking_id)
            .execute(&state.db)
            .await?;

            if let Some(vid) = row.get::<Option<String>, _>("vehicle_id") {
                let did: Option<String> = row.get("driver_id");
                let cid: Option<String> = row.get("contract_id");
                let cprof: Option<String> = row.get("customer_profile_id");
                upsert_mileage_settlement_for_booking(
                    &state,
                    &vid,
                    did.as_deref(),
                    cid.as_deref(),
                    cprof.as_deref(),
                    &start_date,
                )
                .await?;
            }
        }
        "NO_SHOW_CANCEL" => {
            new_status = "CANCELLED".to_string();
            let audit = if custom_note.is_empty() {
                "[Chốt cuối ngày: Hủy do hết ngày chưa đón khách / Khách không đi]".to_string()
            } else {
                format!("[Chốt cuối ngày: Hủy / No-Show] {}", custom_note)
            };
            let merged_note = if orig_note.trim().is_empty() {
                audit
            } else {
                format!("{} | {}", orig_note.trim(), audit)
            };

            crate::db::query(
                "UPDATE bookings SET status = 'CANCELLED', dispatch_note = ? WHERE id = ?",
            )
            .bind(&merged_note)
            .bind(&booking_id)
            .execute(&state.db)
            .await?;
        }
        "EXTEND_DATE" => {
            let today_iso = state.active_today_iso().await;
            let next_end = req
                .new_end_date
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(&today_iso);
            let _ = parse_date(next_end)?;
            validate_date_range(&start_date, next_end)?;

            let audit = if custom_note.is_empty() {
                format!("[Gia hạn chuyến qua ngày đến {}]", next_end)
            } else {
                format!("[Gia hạn đến {}] {}", next_end, custom_note)
            };
            let merged_note = if orig_note.trim().is_empty() {
                audit
            } else {
                format!("{} | {}", orig_note.trim(), audit)
            };

            crate::db::query(
                "UPDATE bookings SET end_date = ?, dispatch_note = ? WHERE id = ?",
            )
            .bind(next_end)
            .bind(&merged_note)
            .bind(&booking_id)
            .execute(&state.db)
            .await?;
        }
        _ => return Err(ApiError::bad_request("MSG-COM-E01")),
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar_schedules".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mileageLogs".to_string(),
    });
    let reconcile_kind = match action_up.as_str() {
        "COMPLETE" => "TRIP_COMPLETED",
        "NO_SHOW_CANCEL" => "TRIP_CANCELLED",
        _ => "TRIP_UPDATED",
    };
    notify_booking_lifecycle_event(&state, &booking_id, reconcile_kind, None, true).await;

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "booking_id": booking_id,
            "resolved_action": action_up,
            "new_status": new_status,
            "new_trip_step": new_trip_step,
        }),
    ))
}

#[derive(Deserialize)]
pub struct BatchReconcileOverdueReq {
    pub date: Option<String>,
    pub branch: Option<String>,
    pub mode: Option<String>, // AUTO_SMART | COMPLETE_IN_PROGRESS | CANCEL_UNPICKED
}

/// Batch End-of-Day Reconciliation for all overdue trips (`end_date < date` and `trip_step != 'DONE'`):
/// - `ONBOARD` / `PICKUP` trips -> auto-closed to `DONE` and settled into `daily_mileage_settlements`.
/// - `WAITING` / `PENDING_CORP` / `NEED_SUB` unpicked trips -> auto-closed to `CANCELLED` (No-Show / Expired).
async fn reconcile_overdue_bookings(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<BatchReconcileOverdueReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    let ref_date = req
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
        .filter(|s| !s.is_empty());
    let mode = req
        .mode
        .as_deref()
        .unwrap_or("AUTO_SMART")
        .trim()
        .to_uppercase();

    let rows = crate::db::query(
        "SELECT b.id, b.start_date, b.status, b.trip_step, b.vehicle_id, b.driver_id,
                b.contract_id, b.customer_profile_id, b.dispatch_note
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         WHERE b.end_date < ?
           AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB', 'PENDING_CORP')
           AND UPPER(b.trip_step) != 'DONE'
           AND NOT (
               b.rental_type = 'FIXED'
               AND EXISTS (
                   SELECT 1 FROM monthly_off_schedules mo
                   WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = b.end_date
               )
           )
           AND (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(b.branch_id) = UPPER(?))",
    )
    .bind(&ref_date)
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_all(&state.db)
    .await?;

    let mut completed_count = 0_i64;
    let mut cancelled_count = 0_i64;

    for r in rows {
        let bid: String = r.get("id");
        let sdate: String = r.get("start_date");
        let status: String = r.get("status");
        let step: String = r.get("trip_step");
        let orig_note: String = r.get("dispatch_note");

        let is_in_progress = matches!(status.to_uppercase().as_str(), "CONFIRMED" | "SUB_ASSIGNED")
            && matches!(step.to_uppercase().as_str(), "ONBOARD" | "PICKUP");

        if is_in_progress && (mode == "AUTO_SMART" || mode == "COMPLETE_IN_PROGRESS") {
            let note = if orig_note.trim().is_empty() {
                "[Chốt ca cuối ngày tự động: Hoàn thành chuyến đã đón khách]".to_string()
            } else {
                format!("{} | [Chốt ca cuối ngày tự động: Hoàn thành]", orig_note.trim())
            };
            crate::db::query("UPDATE bookings SET trip_step = 'DONE', dispatch_note = ? WHERE id = ?")
                .bind(&note)
                .bind(&bid)
                .execute(&state.db)
                .await?;
            if let Some(vid) = r.get::<Option<String>, _>("vehicle_id") {
                let did: Option<String> = r.get("driver_id");
                let cid: Option<String> = r.get("contract_id");
                let cprof: Option<String> = r.get("customer_profile_id");
                upsert_mileage_settlement_for_booking(
                    &state,
                    &vid,
                    did.as_deref(),
                    cid.as_deref(),
                    cprof.as_deref(),
                    &sdate,
                )
                .await?;
            }
            completed_count += 1;
        } else if !is_in_progress && (mode == "AUTO_SMART" || mode == "CANCEL_UNPICKED") {
            let note = if orig_note.trim().is_empty() {
                "[Chốt ca cuối ngày tự động: Hủy chuyến hết ngày chưa đón khách / No-Show]".to_string()
            } else {
                format!("{} | [Chốt ca cuối ngày tự động: Hủy No-Show]", orig_note.trim())
            };
            crate::db::query("UPDATE bookings SET status = 'CANCELLED', dispatch_note = ? WHERE id = ?")
                .bind(&note)
                .bind(&bid)
                .execute(&state.db)
                .await?;
            notify_booking_lifecycle_event(&state, &bid, "TRIP_CANCELLED", None, true).await;
            cancelled_count += 1;
        }
    }

    if completed_count + cancelled_count > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "mileageLogs".to_string(),
        });
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "reference_date": ref_date,
            "completed_count": completed_count,
            "cancelled_no_show_count": cancelled_count,
            "total_reconciled": completed_count + cancelled_count,
        }),
    ))
}

#[derive(Deserialize)]
pub struct ReportVehicleGpsReq {
    pub lat: f64,
    pub lng: f64,
    pub speed_kmh: Option<f64>,
}

/// Live GPS Telemetry push endpoint (`POST /api/v1/vehicles/{id}/gps`) for Driver App (R02) or Admin/Tracker (R01).
async fn report_vehicle_gps(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(vehicle_id): Path<String>,
    Json(req): Json<ReportVehicleGpsReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if auth.0.role != "R01" && auth.0.role != "R02" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    if auth.0.role == "R02" {
        let driver_id = auth.require_driver()?;
        ensure_driver_assigned_vehicle(&state.db, driver_id, &vehicle_id).await?;
    }
    if !(-90.0..=90.0).contains(&req.lat) || !(-180.0..=180.0).contains(&req.lng) {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let spd = req.speed_kmh.unwrap_or(0.0).clamp(0.0, 180.0);
    let updated = crate::db::query(
        "UPDATE vehicles
         SET gps_lat = ?, gps_lng = ?, gps_speed_kmh = ?,
             last_gps_source = 'APP_GPS',
             last_gps_at = TO_CHAR(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD HH24:MI:SS'),
             updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')
         WHERE id = ?",
    )
    .bind(req.lat)
    .bind(req.lng)
    .bind(spd)
    .bind(&vehicle_id)
    .execute(&state.db)
    .await?;

    if updated.rows_affected() == 0 {
        return Err(ApiError::not_found("Vehicle not found"));
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    check_and_notify_gps_proximity(&state, &vehicle_id, req.lat, req.lng).await;

    Ok(api_ok(serde_json::json!({
        "vehicle_id": vehicle_id,
        "lat": req.lat,
        "lng": req.lng,
        "speed_kmh": spd,
        "gps_source": "DEVICE_GPS"
    })))
}

fn haversine_km(lat1: f64, lng1: f64, lat2: f64, lng2: f64) -> f64 {
    let r = 6371.0_f64;
    let d_lat = (lat2 - lat1).to_radians();
    let d_lng = (lng2 - lng1).to_radians();
    let a = (d_lat / 2.0).sin().powi(2)
        + lat1.to_radians().cos() * lat2.to_radians().cos() * (d_lng / 2.0).sin().powi(2);
    2.0 * r * a.sqrt().atan2((1.0 - a).max(0.0).sqrt())
}

/// Checks if a vehicle reporting live GPS is within 1.6 km of an active `WAITING` / `PICKUP` trip's pickup point,
/// and sends a one-time realtime proximity alert (`DRIVER_APPROACHING`) to both Customer & Driver.
async fn check_and_notify_gps_proximity(state: &AppState, vehicle_id: &str, lat: f64, lng: f64) {
    let today_iso = state.today_iso();
    let Ok(rows) = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.customer_profile_id, b.requester_account_id,
                b.driver_id, b.route_vi, b.route_ja, b.route_en,
                COALESCE(br.code, 'HN') AS branch_code,
                COALESCE(v.plate_no, '') AS plate_no,
                COALESCE(da.full_name, 'Tài xế NORI') AS driver_name
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE b.vehicle_id = ?
           AND ? BETWEEN b.start_date AND b.end_date
           AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
           AND UPPER(b.trip_step) IN ('WAITING', 'PICKUP')",
    )
    .bind(vehicle_id)
    .bind(&today_iso)
    .fetch_all(&state.db)
    .await
    else {
        return;
    };

    for r in rows {
        let bid: String = r.get("id");
        let bno: String = r.get("booking_no");
        let passenger: String = r.get("passenger_name");
        let cprof: Option<String> = r.get("customer_profile_id");
        let req_acc: Option<String> = r.get("requester_account_id");
        let did: Option<String> = r.get("driver_id");
        let route_vi: String = r.get("route_vi");
        let route_ja: String = r.get("route_ja");
        let route_en: String = r.get("route_en");
        let bcode: String = r.get("branch_code");
        let plate: String = r.get("plate_no");
        let dname: String = r.get("driver_name");

        let (pickup, _, _) = resolve_route_endpoints_and_corridor(&route_vi, &bcode);
        let dist_km = haversine_km(lat, lng, pickup.0, pickup.1);
        if dist_km <= 1.6 {
            let eta_min = ((dist_km / 0.45).round() as i64).clamp(1, 5);
            let cus_dedup_id = format!("AN-GPS-NEAR-CUS-{}", bid);
            if cprof.is_some() || req_acc.is_some() {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: Some(&cus_dedup_id),
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "DRIVER_APPROACHING",
                        severity: "WARNING",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("📍 Xe sắp tới điểm đón (~{} phút · #{})", eta_min, bno),
                        title_ja: format!("📍 まもなく迎車地点に到着（約{}分・#{}）", eta_min, bno),
                        title_en: format!("📍 Vehicle arriving at pickup (~{} min · #{})", eta_min, bno),
                        body_vi: format!(
                            "Xe {} (Tài xế {}) còn cách điểm đón {:.1} km. Lộ trình: {}.",
                            plate, dname, dist_km, route_vi
                        ),
                        body_ja: format!(
                            "車両 {}（{}）は迎車地点まで残り {:.1} km です。行程: {}。",
                            plate, dname, dist_km, route_ja
                        ),
                        body_en: format!(
                            "Vehicle {} (Driver {}) is {:.1} km from pickup. Route: {}.",
                            plate, dname, dist_km, route_en
                        ),
                    },
                )
                .await;
            }

            if let Some(ref drv_id) = did {
                let drv_dedup_id = format!("AN-GPS-NEAR-DRV-{}", bid);
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: Some(&drv_dedup_id),
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: "DRIVER_APPROACHING",
                        severity: "INFO",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("📍 Sắp đến điểm đón khách ({:.1} km · #{})", dist_km, bno),
                        title_ja: format!("📍 迎車地点まで残り {:.1} km（#{}）", dist_km, bno),
                        title_en: format!("📍 Approaching passenger pickup ({:.1} km · #{})", dist_km, bno),
                        body_vi: format!("Khách: {} · Chuẩn bị dừng đón an toàn ({})", passenger, route_vi),
                        body_ja: format!("乗客: {} · 安全に停車して迎車準備をお願いします（{}）", passenger, route_ja),
                        body_en: format!("Passenger: {} · Prepare for safe pickup ({})", passenger, route_en),
                    },
                )
                .await;
            }
        }
    }
}

/// Emits trilingual realtime `AppNotification` records to Customer App and/or Driver App
/// for dispatch creation, assignment, route/time updates, approaching pickup, onboard, completion, and cancellation.
async fn notify_booking_lifecycle_event(
    state: &AppState,
    booking_id: &str,
    event_kind: &str,
    removed_prev_driver_id: Option<&str>,
    also_notify_driver_on_complete: bool,
) {
    let Ok(Some(r)) = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.customer_profile_id, b.requester_account_id,
                b.driver_id, b.vehicle_id, b.start_date, b.end_date, b.start_time, b.end_time,
                b.status, b.route_vi, b.route_ja, b.route_en, b.gps_service_km,
                COALESCE(v.plate_no, 'Chờ gán xe') AS plate_no,
                COALESCE(da.full_name, 'Chờ phân công') AS driver_name,
                COALESCE(da.phone, '') AS driver_phone
         FROM bookings b
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE b.id = ?",
    )
    .bind(booking_id)
    .fetch_optional(&state.db)
    .await
    else {
        return;
    };

    let bno: String = r.get("booking_no");
    let passenger: String = r.get("passenger_name");
    let cprof: Option<String> = r.get("customer_profile_id");
    let req_acc: Option<String> = r.get("requester_account_id");
    let did: Option<String> = r.get("driver_id");
    let sdate: String = r.get("start_date");
    let st: String = r.get("start_time");
    let et: String = r.get("end_time");
    let route_vi: String = r.get("route_vi");
    let route_ja: String = r.get("route_ja");
    let route_en: String = r.get("route_en");
    let gps_km: f64 = r.get("gps_service_km");
    let plate: String = r.get("plate_no");
    let dname: String = r.get("driver_name");
    let dphone = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("driver_phone"));

    if let Some(prev_drv) = removed_prev_driver_id {
        crate::routes::notifications::push_app_notification(
            state,
            crate::routes::notifications::NewAppNotifParams {
                custom_id: None,
                target_role: "DRIVER",
                target_account_id: None,
                target_customer_profile_id: None,
                target_driver_id: Some(prev_drv),
                notif_kind: "TRIP_CANCELLED",
                severity: "WARNING",
                booking_id: Some(booking_id),
                booking_no: &bno,
                title_vi: format!("🔄 Điều chuyển ca chạy #{}", bno),
                title_ja: format!("🔄 配車担当変更 #{}", bno),
                title_en: format!("🔄 Shift reassigned #{}", bno),
                body_vi: format!("Chuyến {} ({} {}–{}) đã được điều phối sang tài xế khác.", passenger, sdate, st, et),
                body_ja: format!("{}様（{} {}–{}）の運行は別ドライバーへ変更されました。", passenger, sdate, st, et),
                body_en: format!("Trip for {} ({} {}–{}) has been reassigned to another driver.", passenger, sdate, st, et),
            },
        )
        .await;
    }

    let has_customer_target = cprof.is_some() || req_acc.is_some();

    match event_kind {
        "NEW_TRIP" | "SUB_ASSIGNED" => {
            let is_bu = event_kind == "SUB_ASSIGNED";
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: event_kind,
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: if is_bu {
                            format!("🔄 Đã bố trí xe thay thế BU (#{})", bno)
                        } else {
                            format!("🚗 Chuyến xe mới được điều phối (#{})", bno)
                        },
                        title_ja: if is_bu {
                            format!("🔄 代替車両（BU）手配完了（#{}）", bno)
                        } else {
                            format!("🚗 新規配車が確定しました（#{}）", bno)
                        },
                        title_en: if is_bu {
                            format!("🔄 Substitute vehicle (BU) assigned (#{})", bno)
                        } else {
                            format!("🚗 New trip dispatched (#{})", bno)
                        },
                        body_vi: format!(
                            "{} · {} ({}–{}) · {} | Xe {} · TX {}",
                            passenger, sdate, st, et, route_vi, plate, dname
                        ),
                        body_ja: format!(
                            "{} · {} ({}–{}) · {} | 車両 {} · {}",
                            passenger, sdate, st, et, route_ja, plate, dname
                        ),
                        body_en: format!(
                            "{} · {} ({}–{}) · {} | Car {} · Driver {}",
                            passenger, sdate, st, et, route_en, plate, dname
                        ),
                    },
                )
                .await;
            }
            if let Some(ref drv_id) = did {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: event_kind,
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🆕 Chuyến chạy mới được phân công (#{})", bno),
                        title_ja: format!("🆕 新しい運行シフトが割り当てられました（#{}）", bno),
                        title_en: format!("🆕 New driving shift assigned (#{})", bno),
                        body_vi: format!(
                            "Khách: {} · {} ({}–{}) · Xe {} · Lộ trình: {}",
                            passenger, sdate, st, et, plate, route_vi
                        ),
                        body_ja: format!(
                            "乗客: {} · {} ({}–{}) · 車両 {} · 行程: {}",
                            passenger, sdate, st, et, plate, route_ja
                        ),
                        body_en: format!(
                            "Passenger: {} · {} ({}–{}) · Car {} · Route: {}",
                            passenger, sdate, st, et, plate, route_en
                        ),
                    },
                )
                .await;
            }
        }
        "TRIP_UPDATED" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "TRIP_UPDATED",
                        severity: "INFO",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🔔 Cập nhật lịch trình chuyến #{}", bno),
                        title_ja: format!("🔔 配車スケジュール更新 #{}", bno),
                        title_en: format!("🔔 Trip schedule updated #{}", bno),
                        body_vi: format!(
                            "{} · {} ({}–{}) · {} | Xe {} · TX {}",
                            passenger, sdate, st, et, route_vi, plate, dname
                        ),
                        body_ja: format!(
                            "{} · {} ({}–{}) · {} | 車両 {} · {}",
                            passenger, sdate, st, et, route_ja, plate, dname
                        ),
                        body_en: format!(
                            "{} · {} ({}–{}) · {} | Car {} · Driver {}",
                            passenger, sdate, st, et, route_en, plate, dname
                        ),
                    },
                )
                .await;
            }
            if let Some(ref drv_id) = did {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: "TRIP_UPDATED",
                        severity: "INFO",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🔔 Cập nhật thông tin ca chạy #{}", bno),
                        title_ja: format!("🔔 運行シフト情報更新 #{}", bno),
                        title_en: format!("🔔 Shift details updated #{}", bno),
                        body_vi: format!("Khách: {} · {} ({}–{}) · {}", passenger, sdate, st, et, route_vi),
                        body_ja: format!("乗客: {} · {} ({}–{}) · {}", passenger, sdate, st, et, route_ja),
                        body_en: format!("Passenger: {} · {} ({}–{}) · {}", passenger, sdate, st, et, route_en),
                    },
                )
                .await;
            }
        }
        "DRIVER_APPROACHING" => {
            if has_customer_target {
                let phone_part = if dphone.is_empty() {
                    String::new()
                } else {
                    format!(" · {}", dphone)
                };
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "DRIVER_APPROACHING",
                        severity: "WARNING",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("📍 Tài xế đang tới điểm đón (#{})", bno),
                        title_ja: format!("📍 ドライバーが迎車地点へ向かっています（#{}）", bno),
                        title_en: format!("📍 Driver is heading to pickup (#{})", bno),
                        body_vi: format!(
                            "Tài xế {} (Xe {}{}) đang di chuyển tới đón bạn · {}.",
                            dname, plate, phone_part, route_vi
                        ),
                        body_ja: format!(
                            "ドライバー {}（車両 {}{}）が迎車地点へ移動中です · {}。",
                            dname, plate, phone_part, route_ja
                        ),
                        body_en: format!(
                            "Driver {} (Vehicle {}{}) is on the way to pick you up · {}.",
                            dname, plate, phone_part, route_en
                        ),
                    },
                )
                .await;
            }
        }
        "PASSENGER_ONBOARD" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "PASSENGER_ONBOARD",
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🟢 Khách đã lên xe — Bắt đầu hành trình (#{})", bno),
                        title_ja: format!("🟢 ご乗車確認 — 運行開始（#{}）", bno),
                        title_en: format!("🟢 Passenger onboard — Trip started (#{})", bno),
                        body_vi: format!("Xe {} ({}) đang phục vụ lộ trình {}.", plate, dname, route_vi),
                        body_ja: format!("車両 {}（{}）にて {} を運行中です。", plate, dname, route_ja),
                        body_en: format!("Vehicle {} ({}) is en route: {}.", plate, dname, route_en),
                    },
                )
                .await;
            }
        }
        "TRIP_COMPLETED" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "TRIP_COMPLETED",
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("✅ Hoàn thành chuyến xe #{}", bno),
                        title_ja: format!("✅ 運行完了のお知らせ #{}", bno),
                        title_en: format!("✅ Trip completed #{}", bno),
                        body_vi: format!("Chuyến {} ({}) đã hoàn thành · Quãng đường GPS: {:.1} km.", bno, route_vi, gps_km),
                        body_ja: format!("運行 {}（{}）が完了しました · 走行距離: {:.1} km。", bno, route_ja, gps_km),
                        body_en: format!("Trip {} ({}) completed · GPS distance: {:.1} km.", bno, route_en, gps_km),
                    },
                )
                .await;
            }
            if also_notify_driver_on_complete {
                if let Some(ref drv_id) = did {
                    crate::routes::notifications::push_app_notification(
                        state,
                        crate::routes::notifications::NewAppNotifParams {
                            custom_id: None,
                            target_role: "DRIVER",
                            target_account_id: None,
                            target_customer_profile_id: None,
                            target_driver_id: Some(drv_id),
                            notif_kind: "TRIP_COMPLETED",
                            severity: "SUCCESS",
                            booking_id: Some(booking_id),
                            booking_no: &bno,
                            title_vi: format!("✅ Admin đã chốt hoàn thành ca #{}", bno),
                            title_ja: format!("✅ 管理者が運行完了を確定しました #{}", bno),
                            title_en: format!("✅ Admin finalized shift completion #{}", bno),
                            body_vi: format!("{} · {} · {:.1} km đã được đối soát.", passenger, route_vi, gps_km),
                            body_ja: format!("{} · {} · {:.1} km が精算記録されました。", passenger, route_ja, gps_km),
                            body_en: format!("{} · {} · {:.1} km settled.", passenger, route_en, gps_km),
                        },
                    )
                    .await;
                }
            }
        }
        "TRIP_CANCELLED" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "TRIP_CANCELLED",
                        severity: "ERROR",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("❌ Chuyến xe #{} đã bị hủy", bno),
                        title_ja: format!("❌ 配車キャンセルのお知らせ（#{}）", bno),
                        title_en: format!("❌ Trip #{} has been cancelled", bno),
                        body_vi: format!("Chuyến {} ngày {} ({}–{}) tuyến {} đã bị hủy.", passenger, sdate, st, et, route_vi),
                        body_ja: format!("{}様 {}（{}–{}）{} の配車はキャンセルされました。", passenger, sdate, st, et, route_ja),
                        body_en: format!("Trip for {} on {} ({}–{}) · {} was cancelled.", passenger, sdate, st, et, route_en),
                    },
                )
                .await;
            }
            if let Some(ref drv_id) = did {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: "TRIP_CANCELLED",
                        severity: "ERROR",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("❌ Hủy ca chạy #{}", bno),
                        title_ja: format!("❌ 運行シフトキャンセル（#{}）", bno),
                        title_en: format!("❌ Shift #{} cancelled", bno),
                        body_vi: format!("Điều phối đã hủy chuyến đón {} ngày {} ({}–{}) · {}.", passenger, sdate, st, et, route_vi),
                        body_ja: format!("{}様 {}（{}–{}）{} の運行はキャンセルされました。", passenger, sdate, st, et, route_ja),
                        body_en: format!("Dispatch cancelled shift for {} on {} ({}–{}) · {}.", passenger, sdate, st, et, route_en),
                    },
                )
                .await;
            }
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn multi_stop_route_parser_splits_stops_and_strips_purpose_notes_only() {
        let stops = split_multi_stop_route(
            "Lotte Center -> KCN Yên Phong (Bắc Ninh) - 18 Tam Trinh → KCNC Hòa Lạc Hi-Tech (Họp đối tác)",
        );
        assert_eq!(
            stops,
            vec![
                "Lotte Center",
                "KCN Yên Phong (Bắc Ninh)",
                "18 Tam Trinh",
                "KCNC Hòa Lạc Hi-Tech",
            ]
        );
    }

    #[test]
    fn auto_generates_multi_stop_google_maps_directions_url_when_missing() {
        let preserved = resolve_or_generate_multi_stop_maps_url(
            Some("https://maps.google.com/?q=Custom"),
            "Lotte -> KCN Thăng Long",
        );
        assert_eq!(preserved, "https://maps.google.com/?q=Custom");

        let generated = resolve_or_generate_multi_stop_maps_url(
            None,
            "Lotte Center → 18 Tam Trinh, Hoàng Mai → Keangnam → KCN Thăng Long (Họp khách)",
        );
        assert!(generated.starts_with("https://www.google.com/maps/dir/?api=1&origin=21.03210,105.81260"));
        assert!(generated.contains("&destination=21.11860,105.78120"));
        assert!(generated.contains("&waypoints="));
        assert!(generated.contains("18+Tam+Trinh"));
        assert!(generated.contains("21.01680,105.78380"));
    }
}
