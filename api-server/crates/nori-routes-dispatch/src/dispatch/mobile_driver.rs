use axum::{
    extract::{Path, Query, State},
    Json,
};
use serde::Deserialize;
use sqlx::Row;
use uuid::Uuid;

use super::{
    fleet_geo::{check_and_notify_gps_proximity, notify_booking_lifecycle_event},
    query_bookings_for_date, BookingDto,
};
use crate::{
    auth_guard::AuthUser,
    domain::validation::{ensure_driver_license, parse_date, validate_date_range},
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

/// SCR_CUS_005 — Customer Live GPS & Monthly Schedule
pub(super) async fn get_customer_live_schedule(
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

pub(super) async fn ensure_driver_assigned_vehicle(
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
pub(super) async fn get_driver_schedule_and_history(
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
pub(super) async fn get_driver_today_trips(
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

pub(super) fn is_valid_driver_step_transition(cur_step: &str, target_step: &str, odo_start_km: i64) -> bool {
    let cur_ord = step_order(cur_step);
    let next_ord = step_order(target_step);
    if cur_ord < 0 || next_ord < 0 {
        return false;
    }
    // Normal forward 1-step progression: WAITING (0) -> PICKUP (1) -> ONBOARD (2) -> DONE (3)
    if next_ord == cur_ord + 1 {
        return true;
    }
    // Allow pausing/reverting PICKUP (1) -> WAITING (0) ("Nghỉ chờ") ONLY before passenger boards (`odo_start_km <= 0`)
    if cur_ord == 1 && next_ord == 0 && odo_start_km <= 0 {
        return true;
    }
    false
}

/// SCR_DRV_004 & BR-KM-01 — Strictly 1-Way 3-Step Trip Progression (`WAITING -> PICKUP -> ONBOARD -> DONE`)
/// Reaching `DONE` stops service GPS measurement and auto-syncs `daily_mileage_settlements`!
pub(super) async fn advance_driver_trip_step(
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
    let prev_odo_start_check: i64 = row.get("odo_start_km");

    // Enforce sequential 1-step forward progression:
    // WAITING (0) -> PICKUP (1) -> ONBOARD (2) -> DONE (3),
    // plus explicit pause back to WAITING (0) from PICKUP (1) before passenger boards (`odo_start_km <= 0`).
    if !is_valid_driver_step_transition(&cur_step, &target_step, prev_odo_start_check) {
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

pub(super) async fn push_driver_gps(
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

pub(super) async fn driver_swap_today_vehicle(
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

pub(super) async fn driver_confirm_odo(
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

pub(super) async fn driver_simulate_km(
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
pub(super) async fn resolve_booking_status(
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
pub(super) async fn reconcile_overdue_bookings(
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
