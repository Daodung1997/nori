use std::collections::HashMap;

use axum::{
    extract::{Path, Query, State},
    routing::{delete, get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sqlx::{Postgres, QueryBuilder, Row};

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, ApiError, SuccessEnvelope},
    state::AppState,
};

pub mod fleet_geo;
pub mod matrix;
pub mod mobile_driver;
pub mod mutations;
pub mod options;

pub use fleet_geo::*;
pub use matrix::*;
pub use mobile_driver::*;
pub use mutations::*;
pub use options::*;

use fleet_geo::{get_dispatch_fleet_map, report_vehicle_gps};
use matrix::get_dispatch_matrix;
use mobile_driver::{
    advance_driver_trip_step, driver_confirm_odo, driver_simulate_km, driver_swap_today_vehicle,
    get_customer_live_schedule, get_driver_schedule_and_history, get_driver_today_trips,
    push_driver_gps, reconcile_overdue_bookings, resolve_booking_status,
};
use mutations::{
    batch_cancel_bookings, cancel_booking, cancel_monthly_off, create_booking,
    customer_request_booking, list_monthly_off, remind_substitute, report_monthly_off,
    send_confirmation_email, update_booking,
};
use options::{find_available_vehicles, get_dispatch_form_options, get_dispatch_select_options};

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
    pub substitute_kind: String,
    pub fixed_vehicle_id: Option<String>,
    pub fixed_vehicle_plate: Option<String>,
    pub fixed_driver_id: Option<String>,
    pub fixed_driver_name: Option<String>,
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

    let raw_is_bu = r.get::<i64, _>("is_substitute_bu") != 0;
    let fixed_vehicle_id: Option<String> = r
        .try_get::<Option<String>, _>("fixed_vehicle_id")
        .ok()
        .flatten();
    let fixed_vehicle_plate: Option<String> = r
        .try_get::<Option<String>, _>("fixed_vehicle_plate")
        .ok()
        .flatten();
    let fixed_driver_id: Option<String> = r
        .try_get::<Option<String>, _>("fixed_driver_id")
        .ok()
        .flatten();
    let fixed_driver_name: Option<String> = r
        .try_get::<Option<String>, _>("fixed_driver_name")
        .ok()
        .flatten();
    let ct_model: Option<String> = r
        .try_get::<Option<String>, _>("contract_model")
        .ok()
        .flatten();
    let (eff_is_bu, sub_kind) =
        crate::routes::dispatch_series::evaluate_fixed_contract_substitution(
            &rtype,
            ct_model.as_deref(),
            fixed_vehicle_id.as_deref(),
            fixed_driver_id.as_deref(),
            vid.as_deref(),
            did.as_deref(),
            raw_is_bu,
            &status,
        );
    let eff_ui_status = if eff_is_bu && status.eq_ignore_ascii_case("CONFIRMED") {
        "sub_assigned".to_string()
    } else {
        status.to_lowercase()
    };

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
        is_substitute_bu: eff_is_bu,
        substitute_kind: sub_kind,
        fixed_vehicle_id,
        fixed_vehicle_plate,
        fixed_driver_id,
        fixed_driver_name,
        is_multi_leg: multi_leg,
        is_monthly_off: is_moff,
        monthly_off_id: moff_id,
        color_state: col.clone(),
        color_state_camel: col.to_lowercase(),
        ui_status: eff_ui_status,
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
                ct_ref.rental_model AS contract_model,
                ct_ref.paired_vehicle_id AS fixed_vehicle_id,
                ct_ref.paired_driver_id AS fixed_driver_id,
                cv_ref.plate_no AS fixed_vehicle_plate,
                cda_ref.full_name AS fixed_driver_name,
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
         LEFT JOIN contracts ct_ref ON ct_ref.id = b.contract_id
         LEFT JOIN vehicles cv_ref ON cv_ref.id = ct_ref.paired_vehicle_id
         LEFT JOIN driver_profiles cdp_ref ON cdp_ref.id = ct_ref.paired_driver_id
         LEFT JOIN accounts cda_ref ON cda_ref.id = cdp_ref.account_id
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
                ct_ref.rental_model AS contract_model,
                ct_ref.paired_vehicle_id AS fixed_vehicle_id,
                ct_ref.paired_driver_id AS fixed_driver_id,
                cv_ref.plate_no AS fixed_vehicle_plate,
                cda_ref.full_name AS fixed_driver_name,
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
         LEFT JOIN contracts ct_ref ON ct_ref.id = b.contract_id
         LEFT JOIN vehicles cv_ref ON cv_ref.id = ct_ref.paired_vehicle_id
         LEFT JOIN driver_profiles cdp_ref ON cdp_ref.id = ct_ref.paired_driver_id
         LEFT JOIN accounts cda_ref ON cda_ref.id = cdp_ref.account_id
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
                ct.rental_model AS contract_model,
                ct.paired_vehicle_id AS fixed_vehicle_id,
                ct.paired_driver_id AS fixed_driver_id,
                cv.plate_no AS fixed_vehicle_plate,
                cda.full_name AS fixed_driver_name
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN customer_profiles c ON c.id = b.customer_profile_id
         LEFT JOIN accounts ra ON ra.id = b.requester_account_id
         LEFT JOIN contracts ct ON ct.id = b.contract_id
         LEFT JOIN vehicles cv ON cv.id = ct.paired_vehicle_id
         LEFT JOIN driver_profiles cdp ON cdp.id = ct.paired_driver_id
         LEFT JOIN accounts cda ON cda.id = cdp.account_id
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
    let cur_did: Option<String> = r.get("driver_id");
    let cur_vid: Option<String> = r.get("vehicle_id");
    let fixed_vid: Option<String> = r.get("fixed_vehicle_id");
    let fixed_did: Option<String> = r.get("fixed_driver_id");
    let ct_model: Option<String> = r.get("contract_model");
    let raw_status: String = r.get("status");
    let (detail_is_sub, detail_sub_kind) =
        crate::routes::dispatch_series::evaluate_fixed_contract_substitution(
            &rtype,
            ct_model.as_deref(),
            fixed_vid.as_deref(),
            fixed_did.as_deref(),
            cur_vid.as_deref(),
            cur_did.as_deref(),
            r.get::<i64, _>("is_substitute_bu") != 0,
            &raw_status,
        );
    let (pickup_text, pickup_lat, pickup_lng, dropoff_text, dropoff_lat, dropoff_lng) =
        extract_or_derive_pickup_dropoff(&r, &route_vi_val);
    Ok(api_ok(serde_json::json!({
        "id": r.get::<String, _>("id"),
        "booking_no": r.get::<String, _>("booking_no"),
        "branch": r.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
        "branch_id": r.get::<String, _>("branch_id"),
        "contract_id": r.get::<Option<String>, _>("contract_id"),
        "contract_name": r.get::<Option<String>, _>("contract_name"),
        "contract_code": r.get::<Option<String>, _>("contract_code"),
        "contract_start": r.get::<Option<String>, _>("contract_start"),
        "contract_end": r.get::<Option<String>, _>("contract_end"),
        "contract_model": ct_model,
        "fixed_vehicle_id": fixed_vid,
        "fixed_vehicle_plate": r.get::<Option<String>, _>("fixed_vehicle_plate"),
        "fixed_driver_id": fixed_did,
        "fixed_driver_name": r.get::<Option<String>, _>("fixed_driver_name"),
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
        "driver_id": cur_did,
        "vehicle_id": cur_vid,
        "is_substitute_bu": detail_is_sub,
        "substitute_kind": detail_sub_kind,
        "color_state": r.get::<String, _>("color_state").to_lowercase(),
        "status": raw_status.to_lowercase(),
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
