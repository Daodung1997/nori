use axum::{extract::{Query, State}, Json};
use chrono::{Datelike, Duration, NaiveDate, Weekday};
use sqlx::{PgPool, Row};
use std::collections::HashMap;
use uuid::Uuid;

use super::*;
use crate::{
    auth_guard::AuthUser, domain::validation::parse_hhmm,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope}, state::{AppState, WsEvent},
};

pub fn decorate_bu_swap_note(
    raw_note: &str,
    is_sub_veh: bool,
    is_sub_drv: bool,
    eff_plate: &str,
    eff_drv_name: &str,
) -> String {
    let trimmed = raw_note.trim();
    if !is_sub_veh && !is_sub_drv {
        return trimmed.to_string();
    }
    let marker = if is_sub_veh && is_sub_drv {
        format!("[BU xe & lái thay: {} · {}]", eff_plate, eff_drv_name)
    } else if is_sub_veh {
        format!("[BU xe thay: {}]", eff_plate)
    } else {
        format!("[Lái thay: {}]", eff_drv_name)
    };
    if trimmed.is_empty() {
        marker
    } else if trimmed.contains("BU") || trimmed.contains("Lái thay") || trimmed.contains(eff_plate) {
        trimmed.to_string()
    } else {
        format!("{} · {}", marker, trimmed)
    }
}

pub fn recompute_deadhead_gaps_by_vehicle(activity_days: &mut [DailyActivityRowDto]) {
    for d in activity_days.iter_mut() {
        d.next_day_deadhead_gap_km = None;
        d.odo_gap_warning = None;
    }
    let mut prev_idx_by_veh: HashMap<String, usize> = HashMap::new();
    for idx in 0..activity_days.len() {
        let os = activity_days[idx].odo_start_km;
        let oe = activity_days[idx].odo_end_km;
        if os <= 0 || oe <= 0 {
            continue;
        }
        let vkey = if activity_days[idx].vehicle_id.trim().is_empty() {
            "__DEFAULT__".to_string()
        } else {
            activity_days[idx].vehicle_id.trim().to_string()
        };
        if let Some(prev_idx) = prev_idx_by_veh.insert(vkey, idx) {
            let gap = os - activity_days[prev_idx].odo_end_km;
            activity_days[prev_idx].next_day_deadhead_gap_km = Some(gap);
            if gap < 0 {
                activity_days[prev_idx].odo_gap_warning = Some(format!(
                    "Lùi công-tơ-mét ({} km): ODO đầu ngày tiếp theo nhỏ hơn ODO cuối ngày này!",
                    gap
                ));
            } else if gap > 40 {
                activity_days[prev_idx].odo_gap_warning = Some(format!(
                    "Chênh ODO qua đêm cao (+{} km ngoài giờ phục vụ khách)",
                    gap
                ));
            }
        }
    }
}

async fn persist_daily_report_internal(
    pool: &PgPool,
    mut req: UpsertDailyActivityReq,
) -> Result<String, ApiError> {
    let report_date = req.report_date.trim().to_string();
    let vehicle_id = req.vehicle_id.trim().to_string();
    if report_date.is_empty() || vehicle_id.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    // Resolve contract_id automatically when omitted:
    // 1) Active / completed booking on `(report_date, vehicle_id)` (handles BU substitute vehicles accurately!),
    // 2) Fallback to `contracts.paired_vehicle_id = vehicle_id` (excluding contracts on Monthly-Off that day).
    if req.contract_id.as_deref().map(str::trim).unwrap_or("").is_empty() {
        let bk_ct: Option<String> = crate::db::query_scalar(
            "SELECT b.contract_id
             FROM bookings b
             WHERE b.start_date = ?
               AND b.vehicle_id = ?
               AND b.contract_id IS NOT NULL
               AND b.contract_id != ''
               AND b.status NOT IN ('CANCELLED', 'REJECTED', 'DRAFT')
             ORDER BY CASE WHEN b.driver_id = COALESCE(?, '') THEN 0 ELSE 1 END ASC,
                      CASE WHEN b.trip_step = 'DONE' THEN 0 ELSE 1 END ASC,
                      b.start_time ASC
             LIMIT 1",
        )
        .bind(&report_date)
        .bind(&vehicle_id)
        .bind(req.driver_id.as_deref())
        .fetch_optional(pool)
        .await?
        .flatten();

        if bk_ct.is_some() {
            req.contract_id = bk_ct;
        } else {
            let paired_ct: Option<String> = crate::db::query_scalar(
                "SELECT ct.id
                 FROM contracts ct
                 WHERE ct.paired_vehicle_id = ?
                   AND NOT EXISTS (
                       SELECT 1 FROM monthly_off_schedules mo
                       WHERE mo.contract_id = ct.id AND mo.off_date = ?
                   )
                 ORDER BY CASE WHEN ct.rental_model = 'FIXED' THEN 0 ELSE 1 END ASC
                 LIMIT 1",
            )
            .bind(&vehicle_id)
            .bind(&report_date)
            .fetch_optional(pool)
            .await?;
            req.contract_id = paired_ct;
        }
    }

    let existing_id: Option<String> = crate::db::query_scalar(
        "SELECT id FROM driver_daily_working_reports WHERE report_date = ? AND vehicle_id = ?",
    )
    .bind(&report_date)
    .bind(&vehicle_id)
    .fetch_optional(pool)
    .await?;

    let report_id = existing_id.unwrap_or_else(|| {
        format!(
            "DWR-{}",
            Uuid::new_v4().simple().to_string()[..10].to_uppercase()
        )
    });

    // Derive day-level ODO & working hours from legs if legs are supplied and top-level values omitted
    let mut odo_s = req.odo_start_km.unwrap_or(0);
    let mut odo_e = req.odo_end_km.unwrap_or(0);
    let mut ws = req.work_start_time.unwrap_or_default().trim().to_string();
    let mut we = req.work_end_time.unwrap_or_default().trim().to_string();
    let mut leg_parking_sum = 0_i64;
    let mut leg_acv_sum = 0_i64;
    let mut leg_vetc_sum = 0_i64;
    let mut leg_dist_sum = 0_i64;
    let mut has_legs = false;

    if let Some(ref legs) = req.legs {
        if !legs.is_empty() {
            has_legs = true;
            leg_dist_sum = legs
                .iter()
                .map(|l| {
                    if l.odo_start_km > 0 && l.odo_end_km >= l.odo_start_km {
                        l.odo_end_km - l.odo_start_km
                    } else {
                        0
                    }
                })
                .sum();
            let min_leg_odo = legs
                .iter()
                .map(|l| l.odo_start_km)
                .filter(|v| *v > 0)
                .min()
                .unwrap_or(0);
            let max_leg_odo = legs
                .iter()
                .map(|l| l.odo_end_km)
                .filter(|v| *v > 0)
                .max()
                .unwrap_or(0);
            if odo_s <= 0 || (min_leg_odo > 0 && min_leg_odo < odo_s) {
                odo_s = min_leg_odo;
            }
            if odo_e <= 0 || max_leg_odo > odo_e {
                odo_e = max_leg_odo;
            }
            let earliest_leg_start = legs
                .iter()
                .filter_map(|l| parse_hhmm(l.start_time.trim()).ok().map(|m| (m, l.start_time.trim().to_string())))
                .min_by_key(|(m, _)| *m)
                .map(|(_, s)| s);
            let latest_leg_end = legs
                .iter()
                .filter_map(|l| parse_hhmm(l.end_time.trim()).ok().map(|m| (m, l.end_time.trim().to_string())))
                .max_by_key(|(m, _)| *m)
                .map(|(_, s)| s);
            if let Some(es) = earliest_leg_start {
                ws = es;
            }
            if let Some(le) = latest_leg_end {
                we = le;
            }
            leg_parking_sum = legs
                .iter()
                .map(|l| l.parking_toll_fee_vnd.unwrap_or(0).max(0))
                .sum();
            leg_acv_sum = legs
                .iter()
                .map(|l| l.acv_airport_fee_vnd.unwrap_or(0).max(0))
                .sum();
            leg_vetc_sum = legs
                .iter()
                .map(|l| l.vetc_ex_vat_vnd.unwrap_or(0).max(0))
                .sum();
        }
    }

    let dist = if has_legs {
        leg_dist_sum
    } else if odo_s > 0 && odo_e >= odo_s {
        odo_e - odo_s
    } else {
        0
    };
    let parking_fee = if has_legs && leg_parking_sum > 0 {
        leg_parking_sum
    } else {
        req.parking_bridge_fee_vnd.unwrap_or(leg_parking_sum).max(0)
    };
    let acv_fee = if has_legs && leg_acv_sum > 0 {
        leg_acv_sum
    } else {
        req.acv_airport_fee_vnd.unwrap_or(leg_acv_sum).max(0)
    };
    let vetc_fee = if has_legs && leg_vetc_sum > 0 {
        leg_vetc_sum
    } else {
        req.vetc_ex_vat_vnd.unwrap_or(leg_vetc_sum).max(0)
    };
    let chk_map = req.checklist.unwrap_or_else(default_all_passed_checklist_map);
    let chk_json = serde_json::to_string(&chk_map).unwrap_or_else(|_| "{}".into());

    let drv_name = if let Some(n) = req.driver_name.filter(|s| !s.trim().is_empty()) {
        n.trim().to_string()
    } else if let Some(ref did) = req.driver_id {
        crate::db::query_scalar(
            "SELECT a.full_name FROM driver_profiles dp JOIN accounts a ON a.id = dp.account_id WHERE dp.id = ?",
        )
        .bind(did)
        .fetch_optional(pool)
        .await?
        .unwrap_or_default()
    } else {
        String::new()
    };

    crate::db::query(
        "INSERT INTO driver_daily_working_reports (
            id, report_date, contract_id, vehicle_id, driver_id, driver_name_snapshot,
            rental_pay_mode, day_kind, work_start_time, work_end_time,
            odo_start_km, odo_end_km, distance_km,
            parking_bridge_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd,
            overnight_count, ac_extra_hours, holiday_day_count, sunday_sub_day_count,
            refuel_odo_km, refuel_station, fuel_gasoline_liters, fuel_diesel_liters,
            checklist_json, driver_signed, operator_signed, passenger_signed_name, status, note,
            updated_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'))
         ON CONFLICT (report_date, vehicle_id) DO UPDATE SET
            contract_id = COALESCE(EXCLUDED.contract_id, driver_daily_working_reports.contract_id),
            driver_id = COALESCE(EXCLUDED.driver_id, driver_daily_working_reports.driver_id),
            driver_name_snapshot = CASE WHEN EXCLUDED.driver_name_snapshot != '' THEN EXCLUDED.driver_name_snapshot ELSE driver_daily_working_reports.driver_name_snapshot END,
            rental_pay_mode = EXCLUDED.rental_pay_mode,
            day_kind = EXCLUDED.day_kind,
            work_start_time = EXCLUDED.work_start_time,
            work_end_time = EXCLUDED.work_end_time,
            odo_start_km = EXCLUDED.odo_start_km,
            odo_end_km = EXCLUDED.odo_end_km,
            distance_km = EXCLUDED.distance_km,
            parking_bridge_fee_vnd = EXCLUDED.parking_bridge_fee_vnd,
            acv_airport_fee_vnd = EXCLUDED.acv_airport_fee_vnd,
            vetc_ex_vat_vnd = EXCLUDED.vetc_ex_vat_vnd,
            overnight_count = EXCLUDED.overnight_count,
            ac_extra_hours = EXCLUDED.ac_extra_hours,
            holiday_day_count = EXCLUDED.holiday_day_count,
            sunday_sub_day_count = EXCLUDED.sunday_sub_day_count,
            refuel_odo_km = EXCLUDED.refuel_odo_km,
            refuel_station = EXCLUDED.refuel_station,
            fuel_gasoline_liters = EXCLUDED.fuel_gasoline_liters,
            fuel_diesel_liters = EXCLUDED.fuel_diesel_liters,
            checklist_json = EXCLUDED.checklist_json,
            driver_signed = EXCLUDED.driver_signed,
            operator_signed = EXCLUDED.operator_signed,
            passenger_signed_name = EXCLUDED.passenger_signed_name,
            status = EXCLUDED.status,
            note = EXCLUDED.note,
            updated_at = TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')",
    )
    .bind(&report_id)
    .bind(&report_date)
    .bind(req.contract_id.as_deref().filter(|s| !s.trim().is_empty()))
    .bind(&vehicle_id)
    .bind(req.driver_id.as_deref().filter(|s| !s.trim().is_empty()))
    .bind(&drv_name)
    .bind(req.rental_pay_mode.as_deref().unwrap_or("MONTHLY"))
    .bind(req.day_kind.as_deref().unwrap_or("WEEKDAY"))
    .bind(&ws)
    .bind(&we)
    .bind(odo_s)
    .bind(odo_e)
    .bind(dist)
    .bind(parking_fee)
    .bind(acv_fee)
    .bind(vetc_fee)
    .bind(req.overnight_count.unwrap_or(0.0).max(0.0))
    .bind(req.ac_extra_hours.unwrap_or(0.0).max(0.0))
    .bind(req.holiday_day_count.unwrap_or(0.0).max(0.0))
    .bind(req.sunday_sub_day_count.unwrap_or(0.0).max(0.0))
    .bind(req.refuel_odo_km.unwrap_or(0).max(0))
    .bind(req.refuel_station.as_deref().unwrap_or(""))
    .bind(req.fuel_gasoline_liters.unwrap_or(0.0).max(0.0))
    .bind(req.fuel_diesel_liters.unwrap_or(0.0).max(0.0))
    .bind(&chk_json)
    .bind(if req.driver_signed.unwrap_or(true) { 1_i64 } else { 0_i64 })
    .bind(if req.operator_signed.unwrap_or(false) { 1_i64 } else { 0_i64 })
    .bind(req.passenger_signed_name.as_deref().unwrap_or(""))
    .bind(req.status.as_deref().unwrap_or("SUBMITTED"))
    .bind(req.note.as_deref().unwrap_or(""))
    .execute(pool)
    .await?;

    let saved_id: String = crate::db::query_scalar(
        "SELECT id FROM driver_daily_working_reports WHERE report_date = ? AND vehicle_id = ?",
    )
    .bind(&report_date)
    .bind(&vehicle_id)
    .fetch_one(pool)
    .await?;

    if let Some(legs) = req.legs {
        crate::db::query("DELETE FROM driver_trip_leg_logs WHERE daily_report_id = ?")
            .bind(&saved_id)
            .execute(pool)
            .await?;

        for (idx, leg) in legs.into_iter().enumerate() {
            let seq = leg.leg_seq.unwrap_or((idx + 1) as i64);
            let leg_id = format!(
                "LEG-{}",
                Uuid::new_v4().simple().to_string()[..10].to_uppercase()
            );
            let l_dist = if leg.odo_start_km > 0 && leg.odo_end_km >= leg.odo_start_km {
                leg.odo_end_km - leg.odo_start_km
            } else {
                0
            };
            crate::db::query(
                "INSERT INTO driver_trip_leg_logs (
                    id, daily_report_id, leg_seq, booking_id, from_place, to_place,
                    start_time, end_time, odo_start_km, odo_end_km, distance_km,
                    parking_toll_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd, passenger_signature, note
                 ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            )
            .bind(&leg_id)
            .bind(&saved_id)
            .bind(seq)
            .bind(leg.booking_id.as_deref().filter(|s| !s.trim().is_empty()))
            .bind(leg.from_place.trim())
            .bind(leg.to_place.trim())
            .bind(leg.start_time.trim())
            .bind(leg.end_time.trim())
            .bind(leg.odo_start_km)
            .bind(leg.odo_end_km)
            .bind(l_dist)
            .bind(leg.parking_toll_fee_vnd.unwrap_or(0).max(0))
            .bind(leg.acv_airport_fee_vnd.unwrap_or(0).max(0))
            .bind(leg.vetc_ex_vat_vnd.unwrap_or(0).max(0))
            .bind(leg.passenger_signature.as_deref().unwrap_or(""))
            .bind(leg.note.as_deref().unwrap_or(""))
            .execute(pool)
            .await?;
        }
    }

    if odo_e > 0 {
        let _ = crate::db::query(
            "UPDATE vehicles SET current_odo_km = GREATEST(current_odo_km, ?) WHERE id = ?",
        )
        .bind(odo_e)
        .bind(&vehicle_id)
        .execute(pool)
        .await;
    }

    // Keep `daily_mileage_settlements` 100% synchronized with the reported daily ODO distance
    if dist > 0 {
        let resolved_drv = if let Some(d) = req.driver_id.as_deref().filter(|s| !s.trim().is_empty()) {
            d.to_string()
        } else {
            crate::db::query_scalar::<_, String>(
                "SELECT id FROM driver_profiles WHERE today_vehicle_id = ? OR default_vehicle_id = ? LIMIT 1",
            )
            .bind(&vehicle_id)
            .bind(&vehicle_id)
            .fetch_optional(pool)
            .await?
            .unwrap_or_else(|| "D01".to_string())
        };

        let ct_meta = crate::db::query(
            "SELECT id, customer_profile_id, daily_km_limit, excess_km_rate_vnd
             FROM contracts
             WHERE id = COALESCE(?, '') OR paired_vehicle_id = ?
             ORDER BY CASE WHEN id = COALESCE(?, '') THEN 0 ELSE 1 END ASC
             LIMIT 1",
        )
        .bind(req.contract_id.as_deref())
        .bind(&vehicle_id)
        .bind(req.contract_id.as_deref())
        .fetch_optional(pool)
        .await?;

        let (ct_id_opt, cprof_opt, daily_limit, over_rate) = if let Some(cm) = ct_meta {
            (
                Some(cm.get::<String, _>("id")),
                Some(cm.get::<String, _>("customer_profile_id")),
                cm.get::<i64, _>("daily_km_limit").max(1),
                cm.get::<i64, _>("excess_km_rate_vnd").max(0),
            )
        } else {
            (req.contract_id.clone(), None, 100_i64, 15000_i64)
        };

        let dist_f = dist as f64;
        let ex_km = (dist_f - daily_limit as f64).max(0.0);
        let ex_fee = (ex_km * over_rate as f64).round() as i64;
        let reason_txt = format!("Theo ODO báo cáo chuyến/ngày ({} → {} = {} km)", odo_s, odo_e, dist);
        let mil_id = format!(
            "MIL-{}",
            Uuid::new_v4().simple().to_string()[..10].to_uppercase()
        );

        let _ = crate::db::query(
            "INSERT INTO daily_mileage_settlements (
                id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id,
                gps_km, adjusted_km, adjust_reason, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled
             ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
             ON CONFLICT (service_date, vehicle_id) DO UPDATE SET
                gps_km = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN EXCLUDED.gps_km ELSE daily_mileage_settlements.gps_km END,
                adjusted_km = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN EXCLUDED.adjusted_km ELSE daily_mileage_settlements.adjusted_km END,
                adjust_reason = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN EXCLUDED.adjust_reason ELSE daily_mileage_settlements.adjust_reason END,
                excess_km = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN EXCLUDED.excess_km ELSE daily_mileage_settlements.excess_km END,
                excess_fee_vnd = CASE WHEN daily_mileage_settlements.is_settled = 0 THEN EXCLUDED.excess_fee_vnd ELSE daily_mileage_settlements.excess_fee_vnd END",
        )
        .bind(&mil_id)
        .bind(&report_date)
        .bind(&vehicle_id)
        .bind(&resolved_drv)
        .bind(ct_id_opt)
        .bind(cprof_opt)
        .bind(dist_f)
        .bind(dist_f)
        .bind(&reason_txt)
        .bind(daily_limit)
        .bind(over_rate)
        .bind(ex_km)
        .bind(ex_fee)
        .execute(pool)
        .await;
    }

    Ok(saved_id)
}

pub(super) async fn upsert_daily_activity_row(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertDailyActivityReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let saved_id = persist_daily_report_internal(&state.db, req).await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mileageLogs".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "report_id": saved_id }),
    ))
}

pub(super) async fn sync_period_from_dispatch(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<SyncFromDispatchReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let terms = ensure_contract_terms_hydrated(&state.db, req.contract_id.trim()).await?;
    let (p_start, p_end, _) = resolve_billing_period(
        req.billing_month.trim(),
        terms.cutoff_start_day,
        terms.cutoff_end_day,
    );
    let p_start_iso = p_start.format("%Y-%m-%d").to_string();
    let p_end_iso = p_end.format("%Y-%m-%d").to_string();

    if terms.vehicle_id.is_empty() {
        return Ok(api_ok(serde_json::json!({ "synced_days": 0 })));
    }

    let veh_odo: i64 = crate::db::query_scalar("SELECT current_odo_km FROM vehicles WHERE id = ?")
        .bind(&terms.vehicle_id)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or(30000);

    let bookings = crate::db::query(
        "SELECT id, start_date, start_time, end_time, route_vi, passenger_name, gps_service_km, driver_id,
                COALESCE(NULLIF(vehicle_id, ''), ?) AS eff_vehicle_id,
                COALESCE(actual_pickup_time, '') AS actual_pickup_time,
                COALESCE(actual_dropoff_time, '') AS actual_dropoff_time,
                COALESCE(actual_pickup_location, '') AS actual_pickup_location,
                COALESCE(actual_dropoff_location, '') AS actual_dropoff_location,
                COALESCE(odo_start_km, 0) AS odo_start_km,
                COALESCE(odo_end_km, 0) AS odo_end_km,
                COALESCE(parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                COALESCE(acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                COALESCE(vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd
         FROM bookings
         WHERE (
             contract_id = ?
             OR (
                 contract_id IS NULL
                 AND vehicle_id = ?
                 AND NOT EXISTS (
                     SELECT 1 FROM monthly_off_schedules mo
                     WHERE mo.contract_id = ? AND mo.off_date = bookings.start_date
                 )
             )
         )
           AND start_date >= ? AND start_date <= ?
           AND status NOT IN ('CANCELLED', 'REJECTED', 'DRAFT')
         ORDER BY start_date ASC, start_time ASC",
    )
    .bind(&terms.vehicle_id)
    .bind(&terms.contract_id)
    .bind(&terms.vehicle_id)
    .bind(&terms.contract_id)
    .bind(&p_start_iso)
    .bind(&p_end_iso)
    .fetch_all(&state.db)
    .await?;

    let mut by_date: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for b in bookings {
        let sd: String = b.get("start_date");
        by_date.entry(sd).or_default().push(b);
    }

    let mut sorted_dates: Vec<String> = by_date.keys().cloned().collect();
    sorted_dates.sort();

    let mut running_odo = (veh_odo - (sorted_dates.len() as i64 * 55)).max(1000);
    let mut synced_days = 0_i64;

    for dt in sorted_dates {
        let day_bks = by_date.remove(&dt).unwrap_or_default();
        if day_bks.is_empty() {
            continue;
        }
        let day_veh_id: String = day_bks
            .first()
            .map(|b| b.get::<String, _>("eff_vehicle_id"))
            .filter(|v| !v.trim().is_empty())
            .unwrap_or_else(|| terms.vehicle_id.clone());

        let already: Option<String> = crate::db::query_scalar(
            "SELECT id FROM driver_daily_working_reports WHERE report_date = ? AND vehicle_id = ?",
        )
        .bind(&dt)
        .bind(&day_veh_id)
        .fetch_optional(&state.db)
        .await?;
        if already.is_some() {
            continue;
        }

        let first_start: String = day_bks.first().unwrap().get("start_time");
        let last_end: String = day_bks.last().unwrap().get("end_time");
        let pax_name: String = day_bks.first().unwrap().get("passenger_name");
        let drv_id: Option<String> = day_bks.first().unwrap().get("driver_id");

        let mut legs_in = Vec::new();
        let mut day_odo_start = i64::MAX;
        let mut day_odo_end = 0_i64;
        for (i, bk) in day_bks.iter().enumerate() {
            let r_vi: String = bk.get("route_vi");
            let parts: Vec<&str> = r_vi
                .split("→")
                .flat_map(|s| s.split("->"))
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .collect();
            let act_p_loc: String = bk.get("actual_pickup_location");
            let act_d_loc: String = bk.get("actual_dropoff_location");
            let from_p = if !act_p_loc.trim().is_empty() {
                act_p_loc
            } else {
                parts.first().copied().unwrap_or("Điểm đón").to_string()
            };
            let to_p = if !act_d_loc.trim().is_empty() {
                act_d_loc
            } else if parts.len() >= 2 {
                parts.last().copied().unwrap_or("Điểm trả").to_string()
            } else {
                r_vi.clone()
            };
            let act_st: String = bk.get("actual_pickup_time");
            let act_et: String = bk.get("actual_dropoff_time");
            let eff_st = if !act_st.trim().is_empty() { act_st } else { bk.get("start_time") };
            let eff_et = if !act_et.trim().is_empty() { act_et } else { bk.get("end_time") };
            let rec_os: i64 = bk.get("odo_start_km");
            let rec_oe: i64 = bk.get("odo_end_km");
            let gps_km: f64 = bk.get("gps_service_km");
            let step_km = (gps_km.round() as i64).max(18);
            let (ls, le) = if rec_os > 0 && rec_oe >= rec_os {
                running_odo = rec_oe;
                (rec_os, rec_oe)
            } else {
                let s = running_odo;
                let e = s + step_km;
                running_odo = e;
                (s, e)
            };
            if ls < day_odo_start {
                day_odo_start = ls;
            }
            if le > day_odo_end {
                day_odo_end = le;
            }
            legs_in.push(UpsertTripLegInput {
                leg_seq: Some((i + 1) as i64),
                booking_id: Some(bk.get("id")),
                from_place: from_p,
                to_place: to_p,
                start_time: eff_st,
                end_time: eff_et,
                odo_start_km: ls,
                odo_end_km: le,
                parking_toll_fee_vnd: Some(bk.get("parking_toll_fee_vnd")),
                acv_airport_fee_vnd: Some(bk.get("acv_airport_fee_vnd")),
                vetc_ex_vat_vnd: Some(bk.get("vetc_ex_vat_vnd")),
                passenger_signature: Some(pax_name.clone()),
                note: Some("Đồng bộ tự động từ Lịch điều phối & ODO thực tế".to_string()),
            });
        }
        if day_odo_start == i64::MAX {
            day_odo_start = running_odo;
        }
        if day_odo_end < day_odo_start {
            day_odo_end = running_odo;
        }
        running_odo = day_odo_end + 6; // realistic depot turnaround deadhead km

        let parsed_d = NaiveDate::parse_from_str(&dt, "%Y-%m-%d").ok();
        let is_sun = parsed_d.map(|d| d.weekday() == Weekday::Sun).unwrap_or(false);

        persist_daily_report_internal(
            &state.db,
            UpsertDailyActivityReq {
                contract_id: Some(terms.contract_id.clone()),
                vehicle_id: day_veh_id,
                driver_id: drv_id.or_else(|| Some(terms.driver_id.clone())),
                driver_name: None,
                report_date: dt,
                rental_pay_mode: Some("MONTHLY".to_string()),
                day_kind: Some(if is_sun { "SUNDAY" } else { "WEEKDAY" }.to_string()),
                work_start_time: Some(first_start),
                work_end_time: Some(last_end),
                odo_start_km: Some(day_odo_start),
                odo_end_km: Some(day_odo_end),
                parking_bridge_fee_vnd: Some(0),
                acv_airport_fee_vnd: Some(0),
                vetc_ex_vat_vnd: Some(0),
                overnight_count: Some(0.0),
                ac_extra_hours: Some(0.0),
                holiday_day_count: Some(0.0),
                sunday_sub_day_count: Some(if is_sun { 1.0 } else { 0.0 }),
                refuel_odo_km: Some(0),
                refuel_station: Some(String::new()),
                fuel_gasoline_liters: Some(0.0),
                fuel_diesel_liters: Some(0.0),
                checklist: Some(default_all_passed_checklist_map()),
                driver_signed: Some(true),
                operator_signed: Some(false),
                passenger_signed_name: Some(pax_name),
                status: Some("SUBMITTED".to_string()),
                note: Some("Tự động tổng hợp từ dữ liệu chuyến chạy & GPS".to_string()),
                legs: Some(legs_in),
            },
        )
        .await?;
        synced_days += 1;
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "synced_days": synced_days }),
    ))
}

pub(super) async fn create_vetc_transaction(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<CreateVetcTxReq>,
) -> Result<Json<SuccessEnvelope<VetcTransactionDto>>, ApiError> {
    auth.require_admin()?;
    let vid = req.vehicle_id.trim().to_string();
    let tx_date = req.tx_date.trim().to_string();
    if vid.is_empty() || tx_date.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let plate_no: String = crate::db::query_scalar("SELECT plate_no FROM vehicles WHERE id = ?")
        .bind(&vid)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_default();
    let plate_tag = format!(
        "{}V",
        plate_no
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .collect::<String>()
            .to_uppercase()
    );

    let ex_vat = req.amount_ex_vat_vnd.max(0);
    let vat = req.vat_vnd.unwrap_or_else(|| ((ex_vat as f64) * 0.08).round() as i64);
    let inc_vat = ex_vat + vat;
    let time_part = req.tx_time.unwrap_or_else(|| "08:30:00".to_string());
    let tx_datetime = format!("{} {}", tx_date, time_part);
    let id = format!(
        "VETC-{}",
        Uuid::new_v4().simple().to_string()[..8].to_uppercase()
    );
    let ticket_code = req
        .ticket_code
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "3062990123".to_string());
    let station_name = req
        .station_name
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "Trạm thu phí ETC Cao tốc".to_string());

    crate::db::query(
        "INSERT INTO vetc_transactions (id, vehicle_id, tx_date, tx_datetime, ticket_code, plate_tag, station_name, amount_ex_vat_vnd, vat_vnd, amount_inc_vat_vnd)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&vid)
    .bind(&tx_date)
    .bind(&tx_datetime)
    .bind(&ticket_code)
    .bind(&plate_tag)
    .bind(&station_name)
    .bind(ex_vat)
    .bind(vat)
    .bind(inc_vat)
    .execute(&state.db)
    .await?;

    // Sync day's VETC sum onto driver_daily_working_reports if row exists
    let day_sum: i64 = crate::db::query_scalar(
        "SELECT CAST(COALESCE(SUM(amount_ex_vat_vnd), 0) AS BIGINT) FROM vetc_transactions WHERE vehicle_id = ? AND tx_date = ?",
    )
    .bind(&vid)
    .bind(&tx_date)
    .fetch_one(&state.db)
    .await
    .unwrap_or(ex_vat);

    let _ = crate::db::query(
        "UPDATE driver_daily_working_reports SET vetc_ex_vat_vnd = ? WHERE vehicle_id = ? AND report_date = ?",
    )
    .bind(day_sum)
    .bind(&vid)
    .bind(&tx_date)
    .execute(&state.db)
    .await;

    Ok(api_ok_msg(
        "MSG-COM-S01",
        VetcTransactionDto {
            id,
            vehicle_id: vid,
            tx_date,
            tx_datetime,
            ticket_code,
            plate_tag,
            station_name,
            amount_ex_vat_vnd: ex_vat,
            vat_vnd: vat,
            amount_inc_vat_vnd: inc_vat,
        },
    ))
}

pub(super) async fn get_driver_daily_working_report(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DriverReportQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let today_iso = state.active_today_iso().await;
    let target_date = q
        .date
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| today_iso.clone());

    let driver_id = auth
        .0
        .driver_id
        .clone()
        .unwrap_or_else(|| "D01".to_string());

    let resolved_veh: String = if let Some(v) = q.vehicle_id.filter(|s| !s.trim().is_empty()) {
        v
    } else {
        crate::db::query_scalar(
            "SELECT COALESCE(today_vehicle_id, default_vehicle_id, '') FROM driver_profiles WHERE id = ?",
        )
        .bind(&driver_id)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_default()
    };

    let veh_fuel_type: String = crate::db::query_scalar(
        "SELECT COALESCE(fuel_type, 'GASOLINE') FROM vehicles WHERE id = ?",
    )
    .bind(&resolved_veh)
    .fetch_optional(&state.db)
    .await?
    .unwrap_or_else(|| "GASOLINE".to_string());
    let is_read_only = target_date.as_str() < today_iso.as_str();

    let rep_opt = crate::db::query(
        "SELECT * FROM driver_daily_working_reports WHERE report_date = ? AND vehicle_id = ?",
    )
    .bind(&target_date)
    .bind(&resolved_veh)
    .fetch_optional(&state.db)
    .await?;

    if let Some(r) = rep_opt {
        let rid: String = r.get("id");
        let leg_rows = crate::db::query(
            "SELECT * FROM driver_trip_leg_logs WHERE daily_report_id = ? ORDER BY leg_seq ASC",
        )
        .bind(&rid)
        .fetch_all(&state.db)
        .await?;
        let legs: Vec<TripLegLogDto> = leg_rows
            .into_iter()
            .map(|lr| TripLegLogDto {
                id: lr.get("id"),
                leg_seq: lr.get("leg_seq"),
                booking_id: lr.get("booking_id"),
                from_place: lr.get("from_place"),
                to_place: lr.get("to_place"),
                start_time: lr.get("start_time"),
                end_time: lr.get("end_time"),
                odo_start_km: lr.get("odo_start_km"),
                odo_end_km: lr.get("odo_end_km"),
                distance_km: lr.get("distance_km"),
                parking_toll_fee_vnd: lr.get("parking_toll_fee_vnd"),
                acv_airport_fee_vnd: lr.try_get("acv_airport_fee_vnd").unwrap_or(0),
                vetc_ex_vat_vnd: lr.try_get("vetc_ex_vat_vnd").unwrap_or(0),
                passenger_signature: lr.get("passenger_signature"),
                note: lr.get("note"),
                sub_account_id: None,
                sub_account_name: None,
            })
            .collect();
        let chk = parse_checklist_json(&r.get::<String, _>("checklist_json"));
        let gas_l: f64 = r.get("fuel_gasoline_liters");
        let die_l: f64 = r.get("fuel_diesel_liters");
        let active_fuel = if die_l > 0.0 && gas_l <= 0.0 {
            "DIESEL"
        } else if gas_l > 0.0 {
            "GASOLINE"
        } else {
            veh_fuel_type.as_str()
        };
        let eff_dist = if !legs.is_empty() {
            legs.iter()
                .map(|l| {
                    if l.odo_start_km > 0 && l.odo_end_km >= l.odo_start_km {
                        l.odo_end_km - l.odo_start_km
                    } else {
                        l.distance_km.max(0)
                    }
                })
                .sum::<i64>()
        } else {
            r.get::<i64, _>("distance_km")
        };
        return Ok(api_ok(serde_json::json!({
            "exists": true,
            "read_only": is_read_only,
            "vehicle_fuel_type": veh_fuel_type,
            "active_fuel_type": active_fuel,
            "report_id": rid,
            "report_date": target_date,
            "vehicle_id": resolved_veh,
            "work_start_time": r.get::<String, _>("work_start_time"),
            "work_end_time": r.get::<String, _>("work_end_time"),
            "odo_start_km": r.get::<i64, _>("odo_start_km"),
            "odo_end_km": r.get::<i64, _>("odo_end_km"),
            "distance_km": eff_dist,
            "parking_bridge_fee_vnd": r.get::<i64, _>("parking_bridge_fee_vnd"),
            "acv_airport_fee_vnd": r.get::<i64, _>("acv_airport_fee_vnd"),
            "vetc_ex_vat_vnd": r.get::<i64, _>("vetc_ex_vat_vnd"),
            "refuel_odo_km": r.get::<i64, _>("refuel_odo_km"),
            "refuel_station": r.get::<String, _>("refuel_station"),
            "fuel_gasoline_liters": gas_l,
            "fuel_diesel_liters": die_l,
            "passenger_signed_name": r.get::<String, _>("passenger_signed_name"),
            "status": r.get::<String, _>("status"),
            "note": r.get::<String, _>("note"),
            "checklist": chk,
            "legs": legs,
        })));
    }

    // Fallback: build preview legs from any bookings recorded on (resolved_veh, target_date)
    let bk_rows = crate::db::query(
        "SELECT id, start_time, end_time, route_vi, passenger_name, gps_service_km,
                COALESCE(actual_pickup_time, '') AS actual_pickup_time,
                COALESCE(actual_dropoff_time, '') AS actual_dropoff_time,
                COALESCE(actual_pickup_location, '') AS actual_pickup_location,
                COALESCE(actual_dropoff_location, '') AS actual_dropoff_location,
                COALESCE(odo_start_km, 0) AS odo_start_km,
                COALESCE(odo_end_km, 0) AS odo_end_km,
                COALESCE(parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                COALESCE(acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                COALESCE(vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd
         FROM bookings
         WHERE vehicle_id = ?
           AND start_date = ?
           AND status NOT IN ('CANCELLED', 'REJECTED')
           AND (trip_step IN ('ONBOARD', 'DONE') OR COALESCE(odo_start_km, 0) > 0 OR COALESCE(odo_end_km, 0) > 0)
         ORDER BY start_time ASC",
    )
    .bind(&resolved_veh)
    .bind(&target_date)
    .fetch_all(&state.db)
    .await?;

    let mut fallback_legs: Vec<TripLegLogDto> = Vec::new();
    for (i, b) in bk_rows.into_iter().enumerate() {
        let r_vi: String = b.get("route_vi");
        let parts: Vec<&str> = r_vi
            .split('→')
            .flat_map(|s| s.split("->"))
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        let p_loc: String = b.get("actual_pickup_location");
        let d_loc: String = b.get("actual_dropoff_location");
        let p_time: String = b.get("actual_pickup_time");
        let d_time: String = b.get("actual_dropoff_time");
        let os: i64 = b.get("odo_start_km");
        let oe: i64 = b.get("odo_end_km");
        let eff_oe = if os > 0 && oe >= os && oe > 0 { oe } else { os };
        let dist = if os > 0 && eff_oe >= os { eff_oe - os } else { 0 };
        fallback_legs.push(TripLegLogDto {
            id: format!("BKLEG-{}", i + 1),
            leg_seq: (i + 1) as i64,
            booking_id: Some(b.get("id")),
            from_place: if !p_loc.trim().is_empty() {
                p_loc
            } else {
                parts.first().copied().unwrap_or("Điểm đón").to_string()
            },
            to_place: if !d_loc.trim().is_empty() {
                d_loc
            } else {
                parts.last().copied().unwrap_or("Điểm đến").to_string()
            },
            start_time: if !p_time.trim().is_empty() { p_time } else { b.get("start_time") },
            end_time: if !d_time.trim().is_empty() { d_time } else { b.get("end_time") },
            odo_start_km: os,
            odo_end_km: eff_oe,
            distance_km: dist,
            parking_toll_fee_vnd: b.get("parking_toll_fee_vnd"),
            acv_airport_fee_vnd: b.get("acv_airport_fee_vnd"),
            vetc_ex_vat_vnd: b.get("vetc_ex_vat_vnd"),
            passenger_signature: b.get("passenger_name"),
            note: String::new(),
            sub_account_id: None,
            sub_account_name: None,
        });
    }

    Ok(api_ok(serde_json::json!({
        "exists": false,
        "read_only": is_read_only,
        "vehicle_fuel_type": veh_fuel_type,
        "active_fuel_type": veh_fuel_type,
        "report_date": target_date,
        "vehicle_id": resolved_veh,
        "checklist": default_all_passed_checklist_map(),
        "legs": fallback_legs,
    })))
}

pub(super) async fn submit_driver_daily_working_report(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(mut req): Json<UpsertDailyActivityReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if !matches!(auth.0.role.as_str(), "R01" | "R02") {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    let today_iso = state.active_today_iso().await;
    if auth.0.role == "R02" && req.report_date.trim() < today_iso.as_str() {
        return Err(ApiError::conflict(
            "MSG-DRV-E01",
            "Phiếu báo cáo của ngày đã qua chỉ được phép xem lại, không thể chỉnh sửa.",
        ));
    }
    if req.driver_id.is_none() {
        req.driver_id = auth.0.driver_id.clone();
    }

    let saved_id = persist_daily_report_internal(&state.db, req).await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mileageLogs".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "report_id": saved_id }),
    ))
}

pub(super) async fn get_driver_daily_working_reports_history(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let driver_id = auth
        .0
        .driver_id
        .clone()
        .unwrap_or_else(|| "D01".to_string());
    let today_iso = state.active_today_iso().await;

    let rows = crate::db::query(
        "SELECT r.*, COALESCE(v.plate_no, r.vehicle_id) AS plate_no,
                COALESCE(v.fuel_type, 'GASOLINE') AS vehicle_fuel_type,
                CAST(COALESCE((SELECT COUNT(*) FROM driver_trip_leg_logs l WHERE l.daily_report_id = r.id), 0) AS BIGINT) AS leg_count,
                CAST(COALESCE((SELECT SUM(CASE WHEN l.odo_start_km > 0 AND l.odo_end_km >= l.odo_start_km THEN l.odo_end_km - l.odo_start_km ELSE GREATEST(l.distance_km, 0) END) FROM driver_trip_leg_logs l WHERE l.daily_report_id = r.id), -1) AS BIGINT) AS leg_dist_sum
         FROM driver_daily_working_reports r
         LEFT JOIN vehicles v ON v.id = r.vehicle_id
         WHERE r.driver_id = ?
         ORDER BY r.report_date DESC
         LIMIT 30",
    )
    .bind(&driver_id)
    .fetch_all(&state.db)
    .await?;

    let mut out = Vec::with_capacity(rows.len());
    for r in rows {
        let dt: String = r.get("report_date");
        let chk = parse_checklist_json(&r.get::<String, _>("checklist_json"));
        let passed = chk.values().filter(|v| **v).count();
        let gas_l: f64 = r.get("fuel_gasoline_liters");
        let die_l: f64 = r.get("fuel_diesel_liters");
        let leg_cnt: i64 = r.get("leg_count");
        let leg_sum: i64 = r.get("leg_dist_sum");
        let eff_dist = if leg_cnt > 0 && leg_sum >= 0 {
            leg_sum
        } else {
            r.get::<i64, _>("distance_km")
        };
        out.push(serde_json::json!({
            "report_id": r.get::<String, _>("id"),
            "report_date": dt.clone(),
            "read_only": dt.as_str() < today_iso.as_str(),
            "vehicle_id": r.get::<String, _>("vehicle_id"),
            "plate_no": r.get::<String, _>("plate_no"),
            "vehicle_fuel_type": r.get::<String, _>("vehicle_fuel_type"),
            "work_start_time": r.get::<String, _>("work_start_time"),
            "work_end_time": r.get::<String, _>("work_end_time"),
            "odo_start_km": r.get::<i64, _>("odo_start_km"),
            "odo_end_km": r.get::<i64, _>("odo_end_km"),
            "distance_km": eff_dist,
            "leg_count": r.get::<i64, _>("leg_count"),
            "parking_bridge_fee_vnd": r.get::<i64, _>("parking_bridge_fee_vnd"),
            "acv_airport_fee_vnd": r.get::<i64, _>("acv_airport_fee_vnd"),
            "vetc_ex_vat_vnd": r.get::<i64, _>("vetc_ex_vat_vnd"),
            "refuel_odo_km": r.get::<i64, _>("refuel_odo_km"),
            "refuel_station": r.get::<String, _>("refuel_station"),
            "fuel_gasoline_liters": gas_l,
            "fuel_diesel_liters": die_l,
            "checklist_passed_count": passed,
            "status": r.get::<String, _>("status"),
        }));
    }

    Ok(api_ok(serde_json::json!({ "items": out })))
}

pub(super) async fn list_recent_daily_working_reports(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<serde_json::Value>>>, ApiError> {
    auth.require_admin()?;
    let rows = crate::db::query(
        "SELECT r.id, r.report_date, r.contract_id, r.vehicle_id, r.driver_id,
                r.driver_name_snapshot, r.work_start_time, r.work_end_time,
                r.odo_start_km, r.odo_end_km, r.distance_km,
                r.parking_bridge_fee_vnd, r.acv_airport_fee_vnd, r.vetc_ex_vat_vnd,
                r.refuel_odo_km, r.refuel_station, r.fuel_gasoline_liters, r.fuel_diesel_liters,
                r.operator_signed, r.status, r.updated_at,
                COALESCE(v.plate_no, r.vehicle_id) AS plate_no,
                COALESCE(ct.id, (SELECT c2.id FROM contracts c2 WHERE c2.paired_vehicle_id = r.vehicle_id LIMIT 1), '') AS resolved_contract_id,
                COALESCE(ct.customer_profile_id, '') AS customer_profile_id,
                COALESCE(cp.name, ct.name, '') AS customer_name,
                COALESCE(cbt.cutoff_start_day, 1) AS cutoff_start_day,
                COALESCE(cbt.cutoff_end_day, 31) AS cutoff_end_day,
                CAST(COALESCE((SELECT COUNT(*) FROM driver_trip_leg_logs l WHERE l.daily_report_id = r.id), 0) AS BIGINT) AS leg_count
         FROM driver_daily_working_reports r
         LEFT JOIN vehicles v ON v.id = r.vehicle_id
         LEFT JOIN contracts ct ON ct.id = r.contract_id
         LEFT JOIN customer_profiles cp ON cp.id = ct.customer_profile_id
         LEFT JOIN contract_billing_terms cbt ON cbt.contract_id = COALESCE(ct.id, (SELECT c3.id FROM contracts c3 WHERE c3.paired_vehicle_id = r.vehicle_id LIMIT 1))
         WHERE r.contract_id IS DISTINCT FROM 'C-M30-25' OR r.report_date >= '2026-12-20'
         ORDER BY r.report_date DESC, r.updated_at DESC
         LIMIT 25",
    )
    .fetch_all(&state.db)
    .await?;

    let mut out = Vec::with_capacity(rows.len());
    for r in rows {
        let dt: String = r.get("report_date");
        let cutoff_s: i64 = r.get("cutoff_start_day");
        let cutoff_e: i64 = r.get("cutoff_end_day");
        let target_billing_month = if let Ok(nd) = NaiveDate::parse_from_str(&dt, "%Y-%m-%d") {
            if cutoff_s > 1 && (nd.day() as i64) > cutoff_e {
                let (ny, nm) = if nd.month() == 12 {
                    (nd.year() + 1, 1)
                } else {
                    (nd.year(), nd.month() + 1)
                };
                format!("{:04}-{:02}", ny, nm)
            } else {
                format!("{:04}-{:02}", nd.year(), nd.month())
            }
        } else {
            dt.chars().take(7).collect()
        };

        out.push(serde_json::json!({
            "report_id": r.get::<String, _>("id"),
            "report_date": dt,
            "billing_month": target_billing_month,
            "contract_id": r.get::<String, _>("resolved_contract_id"),
            "customer_profile_id": r.get::<String, _>("customer_profile_id"),
            "customer_name": r.get::<String, _>("customer_name"),
            "driver_id": r.get::<Option<String>, _>("driver_id").unwrap_or_default(),
            "vehicle_id": r.get::<String, _>("vehicle_id"),
            "plate_no": r.get::<String, _>("plate_no"),
            "driver_name": r.get::<String, _>("driver_name_snapshot"),
            "work_start_time": r.get::<String, _>("work_start_time"),
            "work_end_time": r.get::<String, _>("work_end_time"),
            "odo_start_km": r.get::<i64, _>("odo_start_km"),
            "odo_end_km": r.get::<i64, _>("odo_end_km"),
            "distance_km": r.get::<i64, _>("distance_km"),
            "leg_count": r.get::<i64, _>("leg_count"),
            "parking_bridge_fee_vnd": r.get::<i64, _>("parking_bridge_fee_vnd"),
            "acv_airport_fee_vnd": r.get::<i64, _>("acv_airport_fee_vnd"),
            "vetc_ex_vat_vnd": r.get::<i64, _>("vetc_ex_vat_vnd"),
            "refuel_odo_km": r.get::<i64, _>("refuel_odo_km"),
            "refuel_station": r.get::<String, _>("refuel_station"),
            "fuel_gasoline_liters": r.get::<f64, _>("fuel_gasoline_liters"),
            "fuel_diesel_liters": r.get::<f64, _>("fuel_diesel_liters"),
            "operator_signed": r.get::<i64, _>("operator_signed") != 0,
            "status": r.get::<String, _>("status"),
        }));
    }

    Ok(api_ok(out))
}

pub async fn sync_vehicle_day_report_from_bookings(
    pool: &PgPool,
    vehicle_id: &str,
    date_iso: &str,
    fallback_driver_id: &str,
) -> Result<(), ApiError> {
    let bks = crate::db::query(
        "SELECT id, contract_id, driver_id, passenger_name, start_time, end_time, route_vi,
                trip_step, gps_service_km,
                COALESCE(actual_pickup_time, '') AS actual_pickup_time,
                COALESCE(actual_dropoff_time, '') AS actual_dropoff_time,
                COALESCE(actual_pickup_location, '') AS actual_pickup_location,
                COALESCE(actual_dropoff_location, '') AS actual_dropoff_location,
                COALESCE(odo_start_km, 0) AS odo_start_km,
                COALESCE(odo_end_km, 0) AS odo_end_km,
                COALESCE(parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                COALESCE(acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                COALESCE(vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd
         FROM bookings
         WHERE vehicle_id = ?
           AND start_date = ?
           AND status NOT IN ('CANCELLED', 'REJECTED')
           AND (trip_step IN ('ONBOARD', 'DONE') OR COALESCE(odo_start_km, 0) > 0)
         ORDER BY start_time ASC, id ASC",
    )
    .bind(vehicle_id)
    .bind(date_iso)
    .fetch_all(pool)
    .await?;

    if bks.is_empty() {
        return Ok(());
    }

    let existing = crate::db::query(
        "SELECT * FROM driver_daily_working_reports WHERE report_date = ? AND vehicle_id = ?",
    )
    .bind(date_iso)
    .bind(vehicle_id)
    .fetch_optional(pool)
    .await?;

    let mut legs_in: Vec<UpsertTripLegInput> = Vec::with_capacity(bks.len());
    let mut first_ct: Option<String> = None;
    let mut first_drv: Option<String> = None;
    let mut first_pax = String::new();
    let mut sum_trip_km = 0_i64;
    let mut min_odo_start = i64::MAX;
    let mut max_odo_end = 0_i64;

    for (idx, b) in bks.iter().enumerate() {
        if first_ct.is_none() {
            first_ct = b.get("contract_id");
        }
        if first_drv.is_none() {
            first_drv = b.get("driver_id");
        }
        if first_pax.is_empty() {
            first_pax = b.get("passenger_name");
        }
        let r_vi: String = b.get("route_vi");
        let stops: Vec<&str> = r_vi
            .split('→')
            .flat_map(|s| s.split("->"))
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        let p_loc: String = b.get("actual_pickup_location");
        let d_loc: String = b.get("actual_dropoff_location");
        let p_time: String = b.get("actual_pickup_time");
        let d_time: String = b.get("actual_dropoff_time");
        let os: i64 = b.get("odo_start_km");
        let oe: i64 = b.get("odo_end_km");
        let eff_oe = if oe >= os && oe > 0 { oe } else { os };
        if os > 0 && os < min_odo_start {
            min_odo_start = os;
        }
        if eff_oe > max_odo_end {
            max_odo_end = eff_oe;
        }
        sum_trip_km += (eff_oe - os).max(0);

        legs_in.push(UpsertTripLegInput {
            leg_seq: Some((idx + 1) as i64),
            booking_id: Some(b.get("id")),
            from_place: if !p_loc.trim().is_empty() {
                p_loc
            } else {
                stops.first().copied().unwrap_or("Điểm đón").to_string()
            },
            to_place: if !d_loc.trim().is_empty() {
                d_loc
            } else {
                stops.last().copied().unwrap_or("Điểm đến").to_string()
            },
            start_time: if !p_time.trim().is_empty() {
                p_time
            } else {
                b.get("start_time")
            },
            end_time: if !d_time.trim().is_empty() {
                d_time
            } else {
                b.get("end_time")
            },
            odo_start_km: os,
            odo_end_km: eff_oe,
            parking_toll_fee_vnd: Some(b.get("parking_toll_fee_vnd")),
            acv_airport_fee_vnd: Some(b.get("acv_airport_fee_vnd")),
            vetc_ex_vat_vnd: Some(b.get("vetc_ex_vat_vnd")),
            passenger_signature: Some(b.get("passenger_name")),
            note: Some(String::new()),
        });
    }

    let day_os = if min_odo_start == i64::MAX { 0 } else { min_odo_start };
    let day_oe = if max_odo_end >= day_os && max_odo_end > 0 {
        max_odo_end
    } else {
        day_os + sum_trip_km
    };

    let (
        rental_mode,
        day_kind,
        overnight,
        ac_hrs,
        hol_cnt,
        sun_cnt,
        refuel_odo,
        refuel_st,
        gas_l,
        die_l,
        chk_map,
        op_signed,
        status_str,
        note_str,
    ) = if let Some(ex) = existing {
        (
            ex.get::<String, _>("rental_pay_mode"),
            ex.get::<String, _>("day_kind"),
            ex.get::<f64, _>("overnight_count"),
            ex.get::<f64, _>("ac_extra_hours"),
            ex.get::<f64, _>("holiday_day_count"),
            ex.get::<f64, _>("sunday_sub_day_count"),
            ex.get::<i64, _>("refuel_odo_km"),
            ex.get::<String, _>("refuel_station"),
            ex.get::<f64, _>("fuel_gasoline_liters"),
            ex.get::<f64, _>("fuel_diesel_liters"),
            parse_checklist_json(&ex.get::<String, _>("checklist_json")),
            ex.get::<i64, _>("operator_signed") != 0,
            ex.get::<String, _>("status"),
            ex.get::<String, _>("note"),
        )
    } else {
        let is_sun = NaiveDate::parse_from_str(date_iso, "%Y-%m-%d")
            .map(|d| d.weekday() == Weekday::Sun)
            .unwrap_or(false);
        (
            "MONTHLY".to_string(),
            if is_sun { "SUNDAY".to_string() } else { "WEEKDAY".to_string() },
            0.0,
            0.0,
            0.0,
            if is_sun { 1.0 } else { 0.0 },
            0,
            String::new(),
            0.0,
            0.0,
            default_all_passed_checklist_map(),
            false,
            "SUBMITTED".to_string(),
            String::new(),
        )
    };

    let ws_first = legs_in.first().map(|l| l.start_time.clone());
    let we_last = legs_in.last().map(|l| l.end_time.clone());

    persist_daily_report_internal(
        pool,
        UpsertDailyActivityReq {
            contract_id: first_ct,
            vehicle_id: vehicle_id.to_string(),
            driver_id: first_drv.or_else(|| Some(fallback_driver_id.to_string())),
            driver_name: None,
            report_date: date_iso.to_string(),
            rental_pay_mode: Some(rental_mode),
            day_kind: Some(day_kind),
            work_start_time: ws_first,
            work_end_time: we_last,
            odo_start_km: Some(day_os),
            odo_end_km: Some(day_oe),
            parking_bridge_fee_vnd: None,
            acv_airport_fee_vnd: None,
            vetc_ex_vat_vnd: None,
            overnight_count: Some(overnight),
            ac_extra_hours: Some(ac_hrs),
            holiday_day_count: Some(hol_cnt),
            sunday_sub_day_count: Some(sun_cnt),
            refuel_odo_km: Some(refuel_odo),
            refuel_station: Some(refuel_st),
            fuel_gasoline_liters: Some(gas_l),
            fuel_diesel_liters: Some(die_l),
            checklist: Some(chk_map),
            driver_signed: Some(true),
            operator_signed: Some(op_signed),
            passenger_signed_name: Some(first_pax),
            status: Some(status_str),
            note: Some(note_str),
            legs: Some(legs_in),
        },
    )
    .await?;

    Ok(())
}

pub async fn ensure_nguyen_van_hung_multi_trip_demo(
    pool: &PgPool,
    today_iso: &str,
) -> Result<(), ApiError> {
    let Ok(today_dt) = NaiveDate::parse_from_str(today_iso, "%Y-%m-%d") else {
        return Ok(());
    };
    let ymd = today_dt.format("%Y%m%d").to_string();
    let ymd6 = today_dt.format("%y%m%d").to_string();

    let _ = crate::db::query(
        "UPDATE vehicles SET fuel_type = 'GASOLINE' WHERE id = 'V01'",
    )
    .execute(pool)
    .await;

    // 1. Seed 7 Historical Past Days (today - 7 .. today - 1) for Nguyễn Văn Hùng (D01 / V01 / C01)
    // Seamless chained ODOs: 44,724 -> 44,792 -> 44,846 -> 44,918 -> 44,982 -> 45,068 -> 45,126 -> 45,200
    type PastTripSpec<'a> = (
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        &'a str,
        i64,
        i64,
        i64,
        i64,
        i64,
    );
    type PastDayPlan<'a> = (i64, &'a [PastTripSpec<'a>], Option<(i64, &'a str, f64)>);

    let past_days: &[PastDayPlan<'_>] = &[
        (
            7,
            &[
                (
                    "T1", "08:00", "09:10", "07:58", "09:04",
                    "Myrcella Đào Tấn → KCN Thăng Long",
                    "ダオタン Myrcella → タンロン工業団地",
                    "Myrcella Dao Tan → Thang Long IP",
                    "Myrcella Đào Tấn, Ba Đình", "Cổng A KCN Thăng Long",
                    44724, 44758, 0, 0, 0,
                ),
                (
                    "T2", "16:00", "17:15", "16:03", "17:08",
                    "KCN Thăng Long → Myrcella Đào Tấn",
                    "タンロン工業団地 → ダオタン Myrcella",
                    "Thang Long IP → Myrcella Dao Tan",
                    "Cổng A KCN Thăng Long", "Myrcella Đào Tấn, Ba Đình",
                    44758, 44792, 0, 0, 0,
                ),
            ],
            None,
        ),
        (
            6,
            &[
                (
                    "T1", "08:05", "09:00", "08:02", "08:55",
                    "Myrcella Đào Tấn → KCN Thăng Long",
                    "ダオタン Myrcella → タンロン工業団地",
                    "Myrcella Dao Tan → Thang Long IP",
                    "Myrcella Đào Tấn, Ba Đình", "Cổng A KCN Thăng Long",
                    44792, 44819, 0, 0, 0,
                ),
                (
                    "T2", "16:30", "17:25", "16:31", "17:22",
                    "KCN Thăng Long → Myrcella Đào Tấn",
                    "タンロン工業団地 → ダオタン Myrcella",
                    "Thang Long IP → Myrcella Dao Tan",
                    "Cổng A KCN Thăng Long", "Myrcella Đào Tấn, Ba Đình",
                    44819, 44846, 0, 0, 0,
                ),
            ],
            None,
        ),
        (
            5,
            &[
                (
                    "T1", "08:00", "09:00", "07:59", "08:52",
                    "Myrcella Đào Tấn → KCN Thăng Long",
                    "ダオタン Myrcella → タンロン工業団地",
                    "Myrcella Dao Tan → Thang Long IP",
                    "Myrcella Đào Tấn, Ba Đình", "Cổng A KCN Thăng Long",
                    44846, 44870, 0, 0, 0,
                ),
                (
                    "T2", "11:00", "12:00", "11:02", "11:54",
                    "KCN Thăng Long → Keangnam Phạm Hùng",
                    "タンロン工業団地 → 京南ランドマーク",
                    "Thang Long IP → Keangnam Landmark",
                    "Cổng A KCN Thăng Long", "Keangnam Landmark 72, Cầu Giấy",
                    44870, 44892, 20000, 0, 0,
                ),
                (
                    "T3", "15:30", "16:40", "15:33", "16:35",
                    "Keangnam Phạm Hùng → Myrcella Đào Tấn",
                    "京南ランドマーク → ダオタン Myrcella",
                    "Keangnam Landmark → Myrcella Dao Tan",
                    "Keangnam Landmark 72, Cầu Giấy", "Myrcella Đào Tấn, Ba Đình",
                    44892, 44918, 0, 0, 0,
                ),
            ],
            Some((44895, "Petrolimex KCN Thăng Long", 39.0)),
        ),
        (
            4,
            &[
                (
                    "T1", "08:00", "09:15", "08:01", "09:09",
                    "Myrcella Đào Tấn → KCN Thăng Long",
                    "ダオタン Myrcella → タンロン工業団地",
                    "Myrcella Dao Tan → Thang Long IP",
                    "Myrcella Đào Tấn, Ba Đình", "Cổng A KCN Thăng Long",
                    44918, 44950, 0, 0, 0,
                ),
                (
                    "T2", "16:15", "17:30", "16:14", "17:21",
                    "KCN Thăng Long → Myrcella Đào Tấn",
                    "タンロン工業団地 → ダオタン Myrcella",
                    "Thang Long IP → Myrcella Dao Tan",
                    "Cổng A KCN Thăng Long", "Myrcella Đào Tấn, Ba Đình",
                    44950, 44982, 0, 0, 0,
                ),
            ],
            None,
        ),
        (
            3,
            &[
                (
                    "T1", "07:45", "09:00", "07:44", "08:50",
                    "Myrcella Đào Tấn → KCN Thăng Long",
                    "ダオタン Myrcella → タンロン工業団地",
                    "Myrcella Dao Tan → Thang Long IP",
                    "Myrcella Đào Tấn, Ba Đình", "Cổng A KCN Thăng Long",
                    44982, 45010, 0, 0, 0,
                ),
                (
                    "T2", "10:30", "11:45", "10:28", "11:36",
                    "KCN Thăng Long → KCN Thăng Long II Hưng Yên",
                    "タンロン工業団地 → 第2タンロン工業団地",
                    "Thang Long IP → Thang Long II IP",
                    "Cổng A KCN Thăng Long", "KCN Thăng Long II, Yên Mỹ, Hưng Yên",
                    45010, 45042, 0, 0, 32407,
                ),
                (
                    "T3", "15:45", "17:10", "15:47", "17:02",
                    "KCN Thăng Long II → Myrcella Đào Tấn",
                    "第2タンロン工業団地 → ダオタン Myrcella",
                    "Thang Long II IP → Myrcella Dao Tan",
                    "KCN Thăng Long II, Yên Mỹ, Hưng Yên", "Myrcella Đào Tấn, Ba Đình",
                    45042, 45068, 0, 0, 0,
                ),
            ],
            None,
        ),
        (
            2,
            &[
                (
                    "T1", "08:00", "09:05", "08:00", "08:58",
                    "Myrcella Đào Tấn → KCN Thăng Long",
                    "ダオタン Myrcella → タンロン工業団地",
                    "Myrcella Dao Tan → Thang Long IP",
                    "Myrcella Đào Tấn, Ba Đình", "Cổng A KCN Thăng Long",
                    45068, 45097, 0, 0, 0,
                ),
                (
                    "T2", "16:10", "17:15", "16:12", "17:09",
                    "KCN Thăng Long → Myrcella Đào Tấn",
                    "タンロン工業団地 → ダオタン Myrcella",
                    "Thang Long IP → Myrcella Dao Tan",
                    "Cổng A KCN Thăng Long", "Myrcella Đào Tấn, Ba Đình",
                    45097, 45126, 0, 0, 0,
                ),
            ],
            Some((45100, "Petrolimex Đào Tấn, Ba Đình", 41.0)),
        ),
        (
            1,
            &[
                (
                    "T1", "08:00", "09:00", "07:58", "08:51",
                    "Myrcella Đào Tấn → KCN Thăng Long",
                    "ダオタン Myrcella → タンロン工業団地",
                    "Myrcella Dao Tan → Thang Long IP",
                    "Myrcella Đào Tấn, Ba Đình", "Cổng A KCN Thăng Long",
                    45126, 45150, 0, 0, 0,
                ),
                (
                    "T2", "10:15", "11:30", "10:16", "11:20",
                    "KCN Thăng Long → Sun Red River Hoàn Kiếm",
                    "タンロン工業団地 → サンレッドリバービル",
                    "Thang Long IP → Sun Red River Bldg",
                    "Cổng A KCN Thăng Long", "23 Phan Chu Trinh, Hoàn Kiếm",
                    45150, 45176, 30000, 0, 0,
                ),
                (
                    "T3", "15:30", "16:45", "15:32", "16:38",
                    "Sun Red River Hoàn Kiếm → Myrcella Đào Tấn",
                    "サンレッドリバー → ダオタン Myrcella",
                    "Sun Red River Bldg → Myrcella Dao Tan",
                    "23 Phan Chu Trinh, Hoàn Kiếm", "Myrcella Đào Tấn, Ba Đình",
                    45176, 45200, 0, 0, 0,
                ),
            ],
            None,
        ),
    ];

    let d7_marker = format!(
        "BK-LIVE-{}-D01-T1",
        (today_dt - Duration::days(7)).format("%Y%m%d")
    );
    let past_already_seeded: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM bookings WHERE id = ?")
            .bind(&d7_marker)
            .fetch_one(pool)
            .await
            .unwrap_or(0);

    if past_already_seeded == 0 {
        for (days_ago, day_trips, refuel_opt) in past_days {
            let p_dt = today_dt - Duration::days(*days_ago);
            let p_iso = p_dt.format("%Y-%m-%d").to_string();
            let p_ymd = p_dt.format("%Y%m%d").to_string();
            let p_ymd6 = p_dt.format("%y%m%d").to_string();

            // Remove generic un-ODO'd single 62km placeholder booking on V01 for this past day if present
            let legacy_b01 = format!("BK-LIVE-{}-01", p_ymd);
            let _ = crate::db::query(
                "DELETE FROM bookings WHERE id = ? AND vehicle_id = 'V01' AND COALESCE(odo_start_km, 0) = 0",
            )
            .bind(&legacy_b01)
            .execute(pool)
            .await;

            for (idx, (tag, st, et, ap_t, ad_t, r_vi, r_ja, r_en, p_loc, d_loc, os, oe, p_fee, acv_fee, vetc_fee)) in
                day_trips.iter().enumerate()
            {
                let bid = format!("BK-LIVE-{}-D01-{}", p_ymd, tag);
                let bno = format!("CT-{}-D{}", p_ymd6, idx + 1);
                let km = (*oe - *os) as f64;
                crate::db::query(
                    "INSERT INTO bookings (
                        id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                        rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                        start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
                        color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
                        route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km,
                        actual_pickup_time, actual_dropoff_time, actual_pickup_location, actual_dropoff_location,
                        odo_start_km, odo_end_km, parking_toll_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd
                     ) VALUES (
                        ?, ?, 'BR-01', 'C01', 'CP-01', 'U-C01',
                        'FIXED', 0, 'Tanaka Kenji', '0901234567', 'tanaka@sakura-vn.co.jp', 'ja',
                        ?, ?, ?, ?, 5, 'D01', 'V01',
                        'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '',
                        ?, ?, ?, 'https://maps.google.com/?q=KCN+Thang+Long+Hanoi', 1, ?,
                        ?, ?, ?, ?,
                        ?, ?, ?, ?, ?
                     ) ON CONFLICT (id) DO NOTHING",
                )
                .bind(&bid)
                .bind(&bno)
                .bind(&p_iso)
                .bind(&p_iso)
                .bind(st)
                .bind(et)
                .bind(r_vi)
                .bind(r_ja)
                .bind(r_en)
                .bind(km)
                .bind(ap_t)
                .bind(ad_t)
                .bind(p_loc)
                .bind(d_loc)
                .bind(os)
                .bind(oe)
                .bind(p_fee)
                .bind(acv_fee)
                .bind(vetc_fee)
                .execute(pool)
                .await?;
            }

            let _ = sync_vehicle_day_report_from_bookings(pool, "V01", &p_iso, "D01").await;
            if let Some((r_odo, r_station, gas_l)) = refuel_opt {
                let _ = crate::db::query(
                    "UPDATE driver_daily_working_reports
                     SET refuel_odo_km = ?, refuel_station = ?, fuel_gasoline_liters = ?, fuel_diesel_liters = 0.0, status = 'APPROVED'
                     WHERE report_date = ? AND vehicle_id = 'V01'",
                )
                .bind(r_odo)
                .bind(r_station)
                .bind(gas_l)
                .bind(&p_iso)
                .execute(pool)
                .await;
            } else {
                let _ = crate::db::query(
                    "UPDATE driver_daily_working_reports SET status = 'APPROVED' WHERE report_date = ? AND vehicle_id = 'V01'",
                )
                .bind(&p_iso)
                .execute(pool)
                .await;
            }
        }
    }

    // Backfill any stored daily report whose distance_km drifted from SUM(leg.odo_end_km - leg.odo_start_km)
    let _ = crate::db::query(
        "UPDATE driver_daily_working_reports r
         SET distance_km = sub.leg_sum
         FROM (
             SELECT daily_report_id,
                    CAST(SUM(CASE WHEN odo_start_km > 0 AND odo_end_km >= odo_start_km THEN odo_end_km - odo_start_km ELSE GREATEST(distance_km, 0) END) AS BIGINT) AS leg_sum
             FROM driver_trip_leg_logs
             GROUP BY daily_report_id
         ) sub
         WHERE r.id = sub.daily_report_id
           AND r.distance_km != sub.leg_sum",
    )
    .execute(pool)
    .await;

    let t2_id = format!("BK-LIVE-{}-D01-T2", ymd);
    let already_seeded: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM bookings WHERE id = ?")
            .bind(&t2_id)
            .fetch_one(pool)
            .await
            .unwrap_or(0);
    if already_seeded > 0 {
        let _ = crate::db::query(
            "UPDATE bookings
             SET actual_pickup_time = '10:00', actual_dropoff_time = '11:45'
             WHERE id = ? AND COALESCE(actual_dropoff_time, '') IN ('', '10:48')",
        )
        .bind(&t2_id)
        .execute(pool)
        .await;
        let _ = crate::routes::calendar::heal_unlinked_calendar_schedules(pool, today_iso, true).await;
        let _ = sync_vehicle_day_report_from_bookings(pool, "V01", today_iso, "D01").await;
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
        return Ok(());
    }

    // Cancel any unstarted overlapping fixed-contract placeholder on V01 today before seeding D01's 3 multi-trip legs
    let _ = crate::db::query(
        "UPDATE bookings
         SET status = 'CANCELLED'
         WHERE vehicle_id = 'V01'
           AND start_date = ?
           AND id NOT LIKE 'BK-LIVE-%'
           AND trip_step = 'WAITING'
           AND start_time < '15:15'
           AND end_time > '08:00'",
    )
    .bind(today_iso)
    .execute(pool)
    .await;

    // 2. Upgrade Today's BK-LIVE-<ymd>-01 to Trip 1 (08:00-09:00, DONE: ODO 45,200 -> 45,224 = 24 km)
    let b01_id = format!("BK-LIVE-{}-01", ymd);
    crate::db::query(
        "UPDATE bookings
         SET start_time = '08:00', end_time = '09:00', trip_step = 'DONE', gps_service_km = 24.0,
             actual_pickup_time = '08:02', actual_dropoff_time = '08:54',
             actual_pickup_location = 'Myrcella Đào Tấn, Ba Đình',
             actual_dropoff_location = 'Cổng A KCN Thăng Long',
             odo_start_km = 45200, odo_end_km = 45224
         WHERE id = ?",
    )
    .bind(&b01_id)
    .execute(pool)
    .await?;

    // 3. Insert Today's Trip 2 (10:00-11:15, DONE: ODO 45,224 -> 45,246 = 22 km, ACV 15,000 đ)
    let t2_no = format!("CT-{}-11", ymd6);
    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
            color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
            route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km,
            actual_pickup_time, actual_dropoff_time, actual_pickup_location, actual_dropoff_location,
            odo_start_km, odo_end_km, acv_airport_fee_vnd
         ) VALUES (
            ?, ?, 'BR-01', 'C01', 'CP-01', 'U-C01',
            'FIXED', 0, 'Tanaka Kenji', '0901234567', 'tanaka@sakura-vn.co.jp', 'ja',
            ?, ?, '10:00', '11:15', 5, 'D01', 'V01',
            'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '✈️ Tiễn chuyên gia Sakura ra Nội Bài T2',
            'KCN Thăng Long → Sân bay Nội Bài T2',
            'タンロン工業団地 → ノイバイ国際空港T2',
            'Thang Long IP → Noi Bai International Airport T2',
            'https://maps.google.com/?q=Noi+Bai+International+Airport+T2', 1, 22.0,
            '10:00', '11:45', 'Cổng A KCN Thăng Long', 'Sảnh đi Nhà ga T2 Nội Bài',
            45224, 45246, 15000
         ) ON CONFLICT (id) DO NOTHING",
    )
    .bind(&t2_id)
    .bind(&t2_no)
    .bind(today_iso)
    .bind(today_iso)
    .execute(pool)
    .await?;

    // 4. Insert Today's Trip 3 (14:00-15:15, PICKUP: Ready for 1-tap Pickup ODO 45,246 -> Dropoff ODO 45,274!)
    let t3_id = format!("BK-LIVE-{}-D01-T3", ymd);
    let t3_no = format!("CT-{}-12", ymd6);
    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
            color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
            route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km
         ) VALUES (
            ?, ?, 'BR-01', 'C01', 'CP-01', 'U-C01',
            'FIXED', 0, 'Tanaka Kenji', '0901234567', 'tanaka@sakura-vn.co.jp', 'ja',
            ?, ?, '14:00', '15:15', 5, 'D01', 'V01',
            'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0, '',
            'Sân bay Nội Bài T2 → Lotte Center Đào Tấn',
            'ノイバイ国際空港T2 → ロッテセンター・ダオタン',
            'Noi Bai Airport T2 → Lotte Center Dao Tan',
            'https://maps.google.com/?q=Lotte+Center+Hanoi', 1, 28.0
         ) ON CONFLICT (id) DO NOTHING",
    )
    .bind(&t3_id)
    .bind(&t3_no)
    .bind(today_iso)
    .bind(today_iso)
    .execute(pool)
    .await?;

    // Sync today's report from Trip 1 & Trip 2, and record Gasoline refueling (38.5 L at ODO 45,225 km)
    let _ = sync_vehicle_day_report_from_bookings(pool, "V01", today_iso, "D01").await;
    let _ = crate::db::query(
        "UPDATE driver_daily_working_reports
         SET refuel_odo_km = 45225,
             refuel_station = 'Petrolimex Võ Văn Kiệt (Nội Bài)',
             fuel_gasoline_liters = 38.5,
             fuel_diesel_liters = 0.0
         WHERE report_date = ? AND vehicle_id = 'V01'",
    )
    .bind(today_iso)
    .execute(pool)
    .await;

    let _ = crate::db::query(
        "UPDATE vehicles
         SET current_odo_km = COALESCE(
             (SELECT MAX(odo_end_km) FROM bookings WHERE vehicle_id = 'V01' AND COALESCE(odo_end_km, 0) > 0),
             45246
         )
         WHERE id = 'V01'",
    )
    .execute(pool)
    .await;

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn yomiuri_shimbun_dec_2026_payment_request_matches_real_excel_to_the_exact_vnd() {
        let terms = ContractBillingTermsDto {
            contract_id: "C-M30-25".into(),
            customer_profile_id: "CP-YOMIURI".into(),
            contract_name: "YOMIURI SHIMBUN".into(),
            customer_name: "YOMIURI SHIMBUN".into(),
            rental_model: "FIXED".into(),
            vehicle_id: "V-29E44032".into(),
            plate_no: "29E-440.32".into(),
            vehicle_model: "MITSUBISHI XPANDER".into(),
            driver_id: "D01".into(),
            driver_name: "Nguyễn Phong Phú".into(),
            cca_no: "M30-25".into(),
            cutoff_start_day: 24,
            cutoff_end_day: 23,
            schedule_label: "Hà Nội - Hà Nội".into(),
            base_monthly_fee_vnd: 34_500_000,
            daily_km_limit: 100,
            monthly_km_quota: 2200,
            sunday_holiday_extra_km: 100,
            fuel_type: "GASOLINE".into(),
            fuel_norm_l_per_100km: 13.0,
            fuel_price_ex_vat_vnd: 20_843,
            fuel_price_mode: "MONTHLY_TABLE".into(),
            fixed_fuel_price_ex_vat_vnd: 0,
            fuel_price_effective_month: "2026-12".into(),
            fuel_norm_effective_month: "2025-11".into(),
            fuel_terms_note: String::new(),
            weekday_start_time: "08:00".into(),
            weekday_end_time: "20:00".into(),
            weekend_start_time: "08:00".into(),
            weekend_end_time: "17:00".into(),
            overtime_hourly_rate_vnd: 94_000,
            excess_km_rate_vnd: 9_400,
            sunday_sub_day_rate_vnd: 1_470_000,
            national_holiday_rate_vnd: 1_920_000,
            overnight_rate_vnd: 520_000,
            vat_percent: 8.0,
            vendor_company_en: "LOGITEM VIETNAM NORTH SERVICE CO., LTD".into(),
            vendor_company_vi: "CÔNG TY TNHH DỊCH VỤ LOGITEM VIỆT NAM MIỀN BẮC".into(),
            vendor_address: "".into(),
            vendor_tel_fax: "".into(),
            chief_accountant_name: "N.P.Mai".into(),
            author_name: "N.D.Linh".into(),
        };

        let sample_rows: &[(&str, &str, i64, i64, i64, i64)] = &[
            ("08:00", "20:00", 19930, 19975, 0, 0),
            ("08:00", "20:00", 19985, 20035, 0, 0),
            ("08:00", "20:00", 20038, 20065, 0, 0),
            ("08:00", "20:00", 20070, 20114, 0, 0),
            ("08:00", "20:30", 20125, 20160, 0, 0),
            ("08:00", "20:00", 20168, 20222, 0, 0),
            ("08:00", "20:30", 20228, 20291, 0, 0),
            ("07:00", "20:00", 20300, 20343, 0, 0),
            ("08:15", "19:20", 20358, 20406, 0, 0),
            ("07:00", "20:15", 20414, 20457, 0, 0),
            ("08:00", "22:45", 20472, 20520, 0, 0),
            ("08:00", "19:45", 20535, 20603, 0, 0),
            ("08:00", "20:00", 20619, 20653, 0, 0),
            ("06:30", "20:00", 20657, 20722, 0, 0),
            ("08:00", "20:05", 20730, 20843, 9000, 0),
            ("08:00", "20:00", 20843, 20843, 0, 0),
            ("08:00", "20:00", 20848, 20867, 0, 0),
            ("08:00", "20:00", 20871, 20929, 0, 0),
            ("08:00", "22:00", 20937, 21033, 17000, 0),
            ("08:00", "20:20", 21049, 21105, 0, 0),
            ("08:00", "23:26", 21121, 21151, 0, 0),
            ("08:00", "20:30", 21159, 21212, 0, 64815),
            ("07:00", "21:00", 21228, 21296, 0, 0),
            ("08:00", "20:00", 21312, 21352, 0, 0),
            ("08:00", "20:15", 21368, 21413, 0, 0),
        ];

        let days: Vec<DailyActivityRowDto> = sample_rows
            .iter()
            .map(|(ws, we, os, oe, acv, vetc)| {
                let ot = compute_daily_overtime_minutes(ws, we, "WEEKDAY", "08:00", "20:00", "08:00", "17:00");
                DailyActivityRowDto {
                    report_id: Some("DWR".into()),
                    date_iso: "2026-12-01".into(),
                    date_dmy: "1/12/2026".into(),
                    weekday_short: "Tue".into(),
                    is_sunday_calendar: false,
                    day_kind: "WEEKDAY".into(),
                    rental_pay_mode: "MONTHLY".into(),
                    driver_id: "D01".into(),
                    driver_name: "Nguyễn Phong Phú".into(),
                    vehicle_id: "V-29E44032".into(),
                    plate_no: "29E-440.32".into(),
                    vehicle_model: "MITSUBISHI XPANDER".into(),
                    is_substitute_vehicle: false,
                    is_substitute_driver: false,
                    work_start_time: (*ws).into(),
                    work_end_time: (*we).into(),
                    overtime_minutes: ot,
                    overtime_hms: format_minutes_hms(ot),
                    overtime_hours_decimal: round_2(ot as f64 / 60.0),
                    odo_start_km: *os,
                    odo_end_km: *oe,
                    distance_km: oe - os,
                    next_day_deadhead_gap_km: None,
                    odo_gap_warning: None,
                    parking_bridge_fee_vnd: 0,
                    acv_airport_fee_vnd: *acv,
                    vetc_ex_vat_vnd: *vetc,
                    overnight_count: 0.0,
                    ac_extra_hours: 0.0,
                    holiday_day_count: 0.0,
                    sunday_sub_day_count: 0.0,
                    refuel_odo_km: 0,
                    refuel_station: String::new(),
                    fuel_gasoline_liters: 0.0,
                    fuel_diesel_liters: 0.0,
                    checklist: default_all_passed_checklist_map(),
                    checklist_passed_count: 16,
                    driver_signed: true,
                    operator_signed: true,
                    passenger_signed_name: String::new(),
                    status: "APPROVED".into(),
                    note: String::new(),
                    legs: Vec::new(),
                }
            })
            .collect();

        let calc = compute_statement_totals(
            "2026-12",
            "Dec-2026",
            "2026-11-24",
            "2026-12-23",
            &terms,
            &days,
        );

        assert_eq!(calc.total_actual_km, 1245);
        assert_eq!(calc.total_overtime_hms, "16:06:00");
        assert_eq!(calc.total_overtime_hours, 16.10);
        assert_eq!(calc.fuel_consumption_liters, 286.0);
        assert_eq!(calc.fuel_charge_vnd, 5_961_098);
        assert_eq!(calc.overtime_charge_vnd, 1_513_400);
        assert_eq!(calc.total_vetc_ex_vat_vnd, 64_815);
        assert_eq!(calc.subtotal_a_vnd, 42_039_313);
        assert_eq!(calc.vat_amount_vnd, 3_363_145);
        assert_eq!(calc.subtotal_b_vnd, 45_402_458);
        assert_eq!(calc.bridge_parking_acv_reimburse_vnd, 26_000);
        assert_eq!(calc.grand_total_vnd, 45_428_458);
    }

    #[test]
    fn monthly_fuel_price_table_resolves_exact_period_without_mutating_past_months() {
        use crate::routes::billing_reports_views::{
            resolve_fuel_price_from_table, MonthlyFuelPriceDto,
        };

        let table_desc = vec![
            MonthlyFuelPriceDto {
                billing_month: "2027-01".into(),
                gasoline_price_ex_vat_vnd: 21_500,
                diesel_price_ex_vat_vnd: 18_400,
                retail_gasoline_inc_vat_vnd: 23_220,
                retail_diesel_inc_vat_vnd: 19_872,
                vat_percent: 8.0,
                note: "Kỳ 01/2027".into(),
                updated_at: "2027-01-01".into(),
            },
            MonthlyFuelPriceDto {
                billing_month: "2026-12".into(),
                gasoline_price_ex_vat_vnd: 20_843,
                diesel_price_ex_vat_vnd: 17_850,
                retail_gasoline_inc_vat_vnd: 22_510,
                retail_diesel_inc_vat_vnd: 19_278,
                vat_percent: 8.0,
                note: "Kỳ 12/2026".into(),
                updated_at: "2026-12-23".into(),
            },
            MonthlyFuelPriceDto {
                billing_month: "2026-11".into(),
                gasoline_price_ex_vat_vnd: 20_657,
                diesel_price_ex_vat_vnd: 17_731,
                retail_gasoline_inc_vat_vnd: 22_310,
                retail_diesel_inc_vat_vnd: 19_150,
                vat_percent: 8.0,
                note: "Kỳ 11/2026".into(),
                updated_at: "2026-11-23".into(),
            },
        ];

        // Closed Dec-2026 stays strictly 20,843 VND/L even after Jan-2027 is added at 21,500 VND/L!
        assert_eq!(
            resolve_fuel_price_from_table(&table_desc, "2026-12", "GASOLINE"),
            (20_843, "2026-12".to_string())
        );
        assert_eq!(
            resolve_fuel_price_from_table(&table_desc, "2026-11", "GASOLINE"),
            (20_657, "2026-11".to_string())
        );
        assert_eq!(
            resolve_fuel_price_from_table(&table_desc, "2027-01", "GASOLINE"),
            (21_500, "2027-01".to_string())
        );
        assert_eq!(
            resolve_fuel_price_from_table(&table_desc, "2027-02", "DIESEL"),
            (18_400, "2027-01".to_string())
        );
    }

    #[test]
    fn bu_substitute_vehicle_swap_and_km_contract_quota_are_accurate() {
        use crate::routes::contracts::compute_contract_monthly_km_quota;

        // 1. Verify Km contract quota computation across FIXED, SHARED (including 2,600 km!), and SPOT
        assert_eq!(
            compute_contract_monthly_km_quota("FIXED", "MONTHLY_POOL", 100, 2200, "mon,tue,wed,thu,fri"),
            2200
        );
        assert_eq!(
            compute_contract_monthly_km_quota("SHARED", "MONTHLY_POOL", 100, 2600, "mon,tue,wed,thu,fri,sat"),
            2600
        );
        assert_eq!(
            compute_contract_monthly_km_quota("FIXED", "MONTHLY_POOL", 110, 2860, "mon,tue,wed,thu,fri,sat"),
            2860
        );
        assert_eq!(
            compute_contract_monthly_km_quota("SPOT", "DAILY", 150, 2600, "mon,tue,wed,thu,fri,sat,sun"),
            0
        );

        // 2. Verify 1-day BU vehicle swap (V01 ODO 44,958->45,016 -> BU V08 ODO 8,400->8,464 -> V01 ODO 45,020->45,078)
        // produces ZERO false ODO rollback warnings while summing 58 + 64 + 58 = 180 km!
        let mk_day = |dt: &str, vid: &str, plate: &str, did: &str, os: i64, oe: i64, sub_v: bool| {
            DailyActivityRowDto {
                report_id: Some(format!("DWR-{}", dt)),
                date_iso: dt.into(),
                date_dmy: dt.into(),
                weekday_short: "Wed".into(),
                is_sunday_calendar: false,
                day_kind: "WEEKDAY".into(),
                rental_pay_mode: "MONTHLY".into(),
                driver_id: did.into(),
                driver_name: did.into(),
                vehicle_id: vid.into(),
                plate_no: plate.into(),
                vehicle_model: "Camry / Innova".into(),
                is_substitute_vehicle: sub_v,
                is_substitute_driver: sub_v,
                work_start_time: "07:30".into(),
                work_end_time: "17:30".into(),
                overtime_minutes: 0,
                overtime_hms: "0:00:00".into(),
                overtime_hours_decimal: 0.0,
                odo_start_km: os,
                odo_end_km: oe,
                distance_km: oe - os,
                next_day_deadhead_gap_km: None,
                odo_gap_warning: None,
                parking_bridge_fee_vnd: 0,
                acv_airport_fee_vnd: 0,
                vetc_ex_vat_vnd: 0,
                overnight_count: 0.0,
                ac_extra_hours: 0.0,
                holiday_day_count: 0.0,
                sunday_sub_day_count: 0.0,
                refuel_odo_km: 0,
                refuel_station: String::new(),
                fuel_gasoline_liters: 0.0,
                fuel_diesel_liters: 0.0,
                checklist: default_all_passed_checklist_map(),
                checklist_passed_count: 16,
                driver_signed: true,
                operator_signed: true,
                passenger_signed_name: "Tanaka Kenji".into(),
                status: "APPROVED".into(),
                note: String::new(),
                legs: Vec::new(),
            }
        };

        let mut days = vec![
            mk_day("2026-12-23", "V01", "29LD-321.10", "D01", 44958, 45016, false),
            mk_day("2026-12-24", "V08", "29K-034.07", "D08", 8400, 8464, true),
            mk_day("2026-12-25", "V01", "29LD-321.10", "D01", 45020, 45078, false),
        ];
        recompute_deadhead_gaps_by_vehicle(&mut days);

        assert_eq!(days[0].next_day_deadhead_gap_km, Some(4)); // 45020 - 45016 = +4 km across the BU day!
        assert!(days[0].odo_gap_warning.is_none());
        assert_eq!(days[1].next_day_deadhead_gap_km, None); // Single BU day on V08
        assert!(days[1].odo_gap_warning.is_none());
        assert!(days[2].odo_gap_warning.is_none());
    }
}
