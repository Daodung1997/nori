use std::collections::HashSet;

use axum::{
    extract::{Path, State},
    routing::post,
    Json, Router,
};
use chrono::{Datelike, NaiveDate, Weekday};
use serde::{Deserialize, Serialize};
use sqlx::Row;

use crate::{
    auth_guard::AuthUser,
    domain::validation::{
        check_booking_conflicts, dates_between, parse_date, parse_hhmm, BookingConflictParams,
    },
    error::{api_ok, ApiError, SuccessEnvelope},
    routes::dispatch::{resolve_or_generate_multi_stop_maps_url, split_multi_stop_route},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new().route("/bookings/{id}/series-update", post(series_update_booking))
}

fn norm_id(raw: Option<&str>) -> Option<&str> {
    raw.map(str::trim).filter(|s| !s.is_empty())
}

/// Evaluates whether a booking assigned to `(vehicle_id, driver_id)` differs from
/// its `FIXED` contract's committed `(fixed_vehicle_id, fixed_driver_id)`.
///
/// Returns `(is_substitute_bu, substitute_kind)` where `substitute_kind` is:
/// - `"BOTH"` when both vehicle and driver differ from the contract's fixed pair
/// - `"VEHICLE"` when only the vehicle differs
/// - `"DRIVER"` when only the driver differs
/// - `""` when not substituted (or non-FIXED contract without an explicit BU flag)
pub fn evaluate_fixed_contract_substitution(
    rental_type: &str,
    contract_model: Option<&str>,
    fixed_vehicle_id: Option<&str>,
    fixed_driver_id: Option<&str>,
    vehicle_id: Option<&str>,
    driver_id: Option<&str>,
    raw_is_bu: bool,
    raw_status: &str,
) -> (bool, String) {
    let is_fixed = rental_type.trim().eq_ignore_ascii_case("FIXED")
        || contract_model
            .map(|m| m.trim().eq_ignore_ascii_case("FIXED"))
            .unwrap_or(false);
    let f_vid = norm_id(fixed_vehicle_id);
    let f_did = norm_id(fixed_driver_id);
    let vid = norm_id(vehicle_id);
    let did = norm_id(driver_id);

    if is_fixed && (f_vid.is_some() || f_did.is_some()) {
        let veh_diff = f_vid.is_some() && vid.is_some() && f_vid != vid;
        let drv_diff = f_did.is_some() && did.is_some() && f_did != did;
        if veh_diff && drv_diff {
            return (true, "BOTH".to_string());
        }
        if veh_diff {
            return (true, "VEHICLE".to_string());
        }
        if drv_diff {
            return (true, "DRIVER".to_string());
        }
        if vid.is_some() && did.is_some() {
            // Operator restored the exact fixed pair of the contract -> no longer BU!
            return (false, String::new());
        }
    }

    let fallback_bu = raw_is_bu || raw_status.trim().eq_ignore_ascii_case("SUB_ASSIGNED");
    (fallback_bu, String::new())
}

fn weekday_code_lower(d: NaiveDate) -> &'static str {
    match d.weekday() {
        Weekday::Mon => "mon",
        Weekday::Tue => "tue",
        Weekday::Wed => "wed",
        Weekday::Thu => "thu",
        Weekday::Fri => "fri",
        Weekday::Sat => "sat",
        Weekday::Sun => "sun",
    }
}

fn default_strict_policy() -> String {
    "STRICT".to_string()
}

#[derive(Debug, Deserialize)]
pub struct SeriesUpdateBookingReq {
    /// `"SINGLE"` | `"RANGE"` | `"FOLLOWING"`
    pub scope: String,
    pub range_from: Option<String>,
    pub range_to: Option<String>,
    pub target_dates: Option<Vec<String>>,
    pub weekdays: Option<Vec<String>>,
    #[serde(default = "default_strict_policy")]
    pub conflict_policy: String,
    /// Selective dirty-field groups: `"time"` | `"driver"` | `"vehicle"` | `"passenger"` | `"route"` | `"color_state"` | `"payment"`
    #[serde(default)]
    pub changed_fields: Vec<String>,
    #[serde(default)]
    pub update_contract_defaults: bool,

    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub driver_id: Option<String>,
    pub vehicle_id: Option<String>,
    pub passenger_name: Option<String>,
    pub requester_account_id: Option<String>,
    pub route_vi: Option<String>,
    pub maps_url: Option<String>,
    pub color_state: Option<String>,
    pub payment_type: Option<String>,
    pub cash_amount_vnd: Option<i64>,
}

#[derive(Debug, Serialize)]
pub struct SkippedSeriesConflictDto {
    pub date: String,
    pub booking_no: String,
    pub reason: String,
}

pub fn resolve_series_date_window(
    scope: &str,
    anchor_date: &str,
    contract_end_date: Option<&str>,
    range_from: Option<&str>,
    range_to: Option<&str>,
    target_dates: Option<&[String]>,
    weekdays: Option<&[String]>,
) -> Result<(String, String, Option<HashSet<String>>), ApiError> {
    let scope_up = scope.trim().to_uppercase();
    match scope_up.as_str() {
        "SINGLE" => {
            let _ = parse_date(anchor_date)?;
            let mut set = HashSet::with_capacity(1);
            set.insert(anchor_date.to_string());
            Ok((
                anchor_date.to_string(),
                anchor_date.to_string(),
                Some(set),
            ))
        }
        "RANGE" => {
            if let Some(explicit) = target_dates {
                let mut valid = Vec::with_capacity(explicit.len());
                for raw in explicit {
                    let s = raw.trim();
                    if !s.is_empty() {
                        let _ = parse_date(s)?;
                        valid.push(s.to_string());
                    }
                }
                valid.sort();
                valid.dedup();
                if valid.is_empty() {
                    return Err(ApiError::bad_request_detail(
                        "MSG-COM-E01",
                        "Chưa chọn ngày nào trong phạm vi cập nhật hàng loạt",
                    ));
                }
                let first = valid.first().cloned().unwrap_or_default();
                let last = valid.last().cloned().unwrap_or_default();
                let set: HashSet<String> = valid.into_iter().collect();
                return Ok((first, last, Some(set)));
            }

            let rf = range_from.unwrap_or(anchor_date).trim();
            let rt = range_to.unwrap_or(rf).trim();
            let d_from = parse_date(rf)?;
            let d_to = parse_date(rt)?;
            if d_to < d_from {
                return Err(ApiError::bad_request("MSG-WEB-E05"));
            }
            if (d_to - d_from).num_days() > 370 {
                return Err(ApiError::bad_request_detail(
                    "MSG-COM-E01",
                    "Khoảng ngày sửa hàng loạt tối đa 12 tháng",
                ));
            }
            let wd_filter: Option<HashSet<String>> = weekdays.map(|w| {
                w.iter()
                    .map(|x| x.trim().to_lowercase())
                    .filter(|x| !x.is_empty())
                    .collect()
            });
            let mut matched = HashSet::new();
            for d in dates_between(d_from, d_to) {
                if let Some(ref wf) = wd_filter {
                    if !wf.is_empty() && !wf.contains(weekday_code_lower(d)) {
                        continue;
                    }
                }
                matched.insert(d.format("%Y-%m-%d").to_string());
            }
            if matched.is_empty() {
                return Err(ApiError::bad_request_detail(
                    "MSG-COM-E01",
                    "Không có ngày nào khớp bộ lọc Thứ trong khoảng đã chọn",
                ));
            }
            Ok((
                d_from.format("%Y-%m-%d").to_string(),
                d_to.format("%Y-%m-%d").to_string(),
                Some(matched),
            ))
        }
        "FOLLOWING" => {
            let d_anchor = parse_date(anchor_date)?;
            let fallback_end = (d_anchor + chrono::Duration::days(180))
                .format("%Y-%m-%d")
                .to_string();
            let end_raw = contract_end_date
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(fallback_end.as_str());
            let d_end = parse_date(end_raw).unwrap_or(d_anchor + chrono::Duration::days(180));
            let eff_end = if d_end < d_anchor { d_anchor } else { d_end };
            Ok((
                d_anchor.format("%Y-%m-%d").to_string(),
                eff_end.format("%Y-%m-%d").to_string(),
                None,
            ))
        }
        _ => Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Invalid series edit scope (expected SINGLE, RANGE, or FOLLOWING)",
        )),
    }
}

async fn series_update_booking(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<SeriesUpdateBookingReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;

    // Read anchor booking & contract metadata before acquiring schedule_mutation_lock so
    // rolling FIXED window generation can run safely without lock recursion.
    let anchor = crate::db::query(
        "SELECT b.id, b.booking_no, b.contract_id, b.customer_profile_id, b.requester_account_id,
                b.rental_type, b.is_walk_in, b.passenger_name, b.guest_phone,
                b.start_date, b.end_date, b.start_time, b.end_time,
                b.driver_id, b.vehicle_id, b.color_state, b.status,
                COALESCE(b.trip_step, 'WAITING') AS trip_step,
                b.payment_type, b.cash_amount_vnd,
                b.route_vi, b.route_ja, b.route_en, b.maps_url,
                ct.rental_model AS contract_model,
                ct.start_date AS contract_start,
                ct.end_date AS contract_end,
                ct.paired_vehicle_id AS fixed_vehicle_id,
                ct.paired_driver_id AS fixed_driver_id
         FROM bookings b
         LEFT JOIN contracts ct ON ct.id = b.contract_id
         WHERE b.id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Booking not found"))?;

    let anchor_date: String = anchor.get("start_date");
    let anchor_start_time: String = anchor.get("start_time");
    let contract_id: Option<String> = anchor.get("contract_id");
    let contract_model: Option<String> = anchor.get("contract_model");
    let contract_start: Option<String> = anchor.get("contract_start");
    let contract_end: Option<String> = anchor.get("contract_end");

    let (win_from, win_to, allowed_dates) = resolve_series_date_window(
        &req.scope,
        &anchor_date,
        contract_end.as_deref(),
        req.range_from.as_deref(),
        req.range_to.as_deref(),
        req.target_dates.as_deref(),
        req.weekdays.as_deref(),
    )?;

    if let (Some(cs), Some(ce)) = (contract_start.as_deref(), contract_end.as_deref()) {
        if !cs.is_empty() && !ce.is_empty() && (win_from.as_str() < cs || win_to.as_str() > ce) {
            return Err(ApiError::bad_request_detail(
                "MSG-CUS-E02",
                format!("Phạm vi ngày nằm ngoài hiệu lực hợp đồng ({} → {})", cs, ce),
            ));
        }
    }

    if contract_model
        .as_deref()
        .map(|m| m.eq_ignore_ascii_case("FIXED"))
        .unwrap_or(false)
    {
        let _ =
            crate::routes::contracts::ensure_fixed_contracts_for_window(&state, &win_from, &win_to)
                .await;
    }

    let changed_set: HashSet<String> = req
        .changed_fields
        .iter()
        .map(|f| f.trim().to_lowercase())
        .filter(|f| !f.is_empty())
        .collect();
    let patch_all = changed_set.is_empty();
    let has_field = |name: &str| patch_all || changed_set.contains(name);

    if has_field("time") {
        let st = req
            .start_time
            .as_deref()
            .unwrap_or(anchor_start_time.as_str())
            .trim();
        let et = req
            .end_time
            .as_deref()
            .unwrap_or_else(|| anchor.get::<&str, _>("end_time"))
            .trim();
        if parse_hhmm(et)? <= parse_hhmm(st)? {
            return Err(ApiError::bad_request_detail(
                "MSG-WEB-E05",
                "end_time must be after start_time",
            ));
        }
    }

    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    let mut fixed_vid_opt: Option<String> = anchor.get("fixed_vehicle_id");
    let mut fixed_did_opt: Option<String> = anchor.get("fixed_driver_id");

    // If operator chose "FOLLOWING" + "update_contract_defaults", update contract's fixed defaults first
    // so subsequent BU comparison immediately treats a newly promoted fixed pair as standard CONFIRMED.
    if req.scope.trim().eq_ignore_ascii_case("FOLLOWING") && req.update_contract_defaults {
        if contract_id.is_some() {
            if has_field("driver") {
                fixed_did_opt = req
                    .driver_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string);
            }
            if has_field("vehicle") {
                fixed_vid_opt = req
                    .vehicle_id
                    .as_deref()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_string);
            }
        }
    }

    let series_rows = if let Some(ref cid) = contract_id {
        crate::db::query(
            "SELECT id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                    rental_type, is_walk_in, passenger_name, guest_phone,
                    start_date, end_date, start_time, end_time,
                    driver_id, vehicle_id, is_substitute_bu, color_state, status,
                    COALESCE(trip_step, 'WAITING') AS trip_step,
                    COALESCE(odo_start_km, 0) AS odo_start_km,
                    payment_type, cash_amount_vnd,
                    route_vi, route_ja, route_en, maps_url, mail_sent
             FROM bookings
             WHERE contract_id = ?
               AND start_date >= ?
               AND start_date <= ?
               AND status NOT IN ('CANCELLED', 'REJECTED')
             ORDER BY start_date ASC, start_time ASC, id ASC",
        )
        .bind(cid)
        .bind(&win_from)
        .bind(&win_to)
        .fetch_all(&state.db)
        .await?
    } else {
        let cprof: Option<String> = anchor.get("customer_profile_id");
        let racc: Option<String> = anchor.get("requester_account_id");
        crate::db::query(
            "SELECT id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                    rental_type, is_walk_in, passenger_name, guest_phone,
                    start_date, end_date, start_time, end_time,
                    driver_id, vehicle_id, is_substitute_bu, color_state, status,
                    COALESCE(trip_step, 'WAITING') AS trip_step,
                    COALESCE(odo_start_km, 0) AS odo_start_km,
                    payment_type, cash_amount_vnd,
                    route_vi, route_ja, route_en, maps_url, mail_sent
             FROM bookings
             WHERE COALESCE(customer_profile_id, '') = COALESCE(?, '')
               AND COALESCE(requester_account_id, '') = COALESCE(?, '')
               AND start_date >= ?
               AND start_date <= ?
               AND status NOT IN ('CANCELLED', 'REJECTED')
             ORDER BY start_date ASC, start_time ASC, id ASC",
        )
        .bind(cprof)
        .bind(racc)
        .bind(&win_from)
        .bind(&win_to)
        .fetch_all(&state.db)
        .await?
    };

    // Count how many bookings exist per date so multi-leg days don't collapse onto identical start_time when patching time
    let mut count_by_date: std::collections::HashMap<String, usize> =
        std::collections::HashMap::new();
    for r in &series_rows {
        let d: String = r.get("start_date");
        *count_by_date.entry(d).or_insert(0) += 1;
    }

    let skip_conflicts = req
        .conflict_policy
        .trim()
        .eq_ignore_ascii_case("SKIP_CONFLICTS");
    let mut skipped_completed_dates: Vec<String> = Vec::new();
    let mut skipped_conflicts: Vec<SkippedSeriesConflictDto> = Vec::new();

    struct PendingRowPatch {
        id: String,
        start_date: String,
        start_time: String,
        end_time: String,
        driver_id: Option<String>,
        vehicle_id: Option<String>,
        passenger_name: String,
        requester_account_id: Option<String>,
        color_state: String,
        status: String,
        is_substitute_bu: i64,
        payment_type: String,
        cash_amount_vnd: i64,
        pickup_txt: String,
        dropoff_txt: String,
        route_vi: String,
        route_ja: String,
        route_en: String,
        maps_url: String,
        mail_sent: i64,
    }

    let mut ready_patches: Vec<PendingRowPatch> = Vec::new();

    for r in series_rows {
        let rid: String = r.get("id");
        let sdate: String = r.get("start_date");
        let edate: String = r.get("end_date");
        let bno: String = r.get("booking_no");
        let r_start_time: String = r.get("start_time");

        if req.scope.trim().eq_ignore_ascii_case("SINGLE") && rid != id {
            continue;
        }
        if let Some(ref set) = allowed_dates {
            if !set.contains(&sdate) {
                continue;
            }
        }
        // If patching time on a multi-trip day, only target the slot matching the anchor's start_time
        if has_field("time")
            && rid != id
            && count_by_date.get(&sdate).copied().unwrap_or(1) > 1
            && r_start_time != anchor_start_time
        {
            continue;
        }

        let step_up = r.get::<String, _>("trip_step").trim().to_uppercase();
        let odo_start: i64 = r.get("odo_start_km");
        let cur_status: String = r.get("status");
        if matches!(step_up.as_str(), "ONBOARD" | "DONE")
            || odo_start > 0
            || cur_status.eq_ignore_ascii_case("COMPLETED")
        {
            skipped_completed_dates.push(sdate);
            continue;
        }

        let cur_end_time: String = r.get("end_time");
        let cur_did: Option<String> = r.get("driver_id");
        let cur_vid: Option<String> = r.get("vehicle_id");
        let cur_pax: String = r.get("passenger_name");
        let cur_req_acc: Option<String> = r.get("requester_account_id");
        let cur_col: String = r.get("color_state");
        let cur_pay: String = r.get("payment_type");
        let cur_cash: i64 = r.get("cash_amount_vnd");
        let cur_route_vi: String = r.get("route_vi");
        let cur_route_ja: String = r.get("route_ja");
        let cur_route_en: String = r.get("route_en");
        let cur_maps: String = r.get("maps_url");
        let cur_mail_sent: i64 = r.get("mail_sent");
        let cur_is_bu = r.get::<i64, _>("is_substitute_bu") != 0;
        let rtype: String = r.get("rental_type");
        let is_walk_in = r.get::<i64, _>("is_walk_in") != 0;
        let cprof_id: Option<String> = r.get("customer_profile_id");
        let dec_gphone =
            crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("guest_phone"));

        let next_start = if has_field("time") {
            req.start_time
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(&r_start_time)
                .to_string()
        } else {
            r_start_time.clone()
        };
        let next_end = if has_field("time") {
            req.end_time
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(&cur_end_time)
                .to_string()
        } else {
            cur_end_time.clone()
        };

        let next_did = if has_field("driver") {
            req.driver_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
        } else {
            cur_did.clone()
        };
        let next_vid = if has_field("vehicle") {
            req.vehicle_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
        } else {
            cur_vid.clone()
        };

        if cur_status != "DRAFT"
            && cur_status != "PENDING_CORP"
            && (next_did.is_none() || next_vid.is_none())
        {
            return Err(ApiError::bad_request_detail(
                "MSG-COM-E01",
                "Cần chọn đủ Tài xế và Xe sử dụng cho các chuyến điều phối",
            ));
        }

        let next_pax = if has_field("passenger") {
            req.passenger_name
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .unwrap_or(&cur_pax)
                .to_string()
        } else {
            cur_pax.clone()
        };
        let next_req_acc = if has_field("passenger") && req.requester_account_id.is_some() {
            req.requester_account_id
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_string)
        } else {
            cur_req_acc.clone()
        };

        // 4-Layer conflict validation on this day's booking
        if cur_status != "DRAFT" {
            if let Err(err) = check_booking_conflicts(
                &state.db,
                &BookingConflictParams {
                    vehicle_id: next_vid.as_deref(),
                    driver_id: next_did.as_deref(),
                    customer_profile_id: cprof_id.as_deref(),
                    requester_account_id: next_req_acc.as_deref(),
                    passenger_name: Some(next_pax.as_str()),
                    is_walk_in,
                    guest_phone: Some(dec_gphone.as_str()),
                    contract_id: contract_id.as_deref(),
                    rental_type: Some(rtype.as_str()),
                    start_date: &sdate,
                    end_date: &edate,
                    start_time: &next_start,
                    end_time: &next_end,
                    exclude_booking_id: Some(&rid),
                    exclude_calendar_id: None,
                },
            )
            .await
            {
                let reason = err
                    .detail
                    .clone()
                    .unwrap_or_else(|| format!("Xung đột lịch ({})", err.code));
                if skip_conflicts {
                    skipped_conflicts.push(SkippedSeriesConflictDto {
                        date: sdate,
                        booking_no: bno,
                        reason,
                    });
                    continue;
                } else {
                    return Err(ApiError {
                        status: err.status,
                        code: err.code,
                        detail: Some(format!("Ngày {} ({}): {}", sdate, bno, reason)),
                    });
                }
            }
        }

        let next_col = if has_field("color_state") {
            match req
                .color_state
                .as_deref()
                .map(|s| s.trim().to_uppercase())
                .as_deref()
            {
                Some("GREEN") => "GREEN".to_string(),
                Some("YELLOW") => "YELLOW".to_string(),
                Some("KEEP") => "KEEP".to_string(),
                _ => cur_col.clone(),
            }
        } else {
            cur_col.clone()
        };

        let (next_pay, next_cash) = if has_field("payment") {
            let p = match req
                .payment_type
                .as_deref()
                .map(|s| s.trim().to_uppercase())
                .as_deref()
            {
                Some("CASH") => "CASH".to_string(),
                _ => "INVOICE".to_string(),
            };
            let c = if p == "CASH" {
                req.cash_amount_vnd.unwrap_or(cur_cash).max(0)
            } else {
                0
            };
            (p, c)
        } else {
            (cur_pay.clone(), cur_cash)
        };

        let (next_route_vi, next_route_ja, next_route_en, next_maps, pickup_txt, dropoff_txt) =
            if has_field("route") {
                let rv = req
                    .route_vi
                    .as_deref()
                    .map(str::trim)
                    .unwrap_or(&cur_route_vi)
                    .to_string();
                let (rj, re) = if rv == cur_route_vi {
                    (cur_route_ja.clone(), cur_route_en.clone())
                } else {
                    (rv.clone(), rv.clone())
                };
                let stops = split_multi_stop_route(&rv);
                let p = stops.first().cloned().unwrap_or_default();
                let d = if stops.len() > 1 {
                    stops[1..].join(" → ")
                } else {
                    String::new()
                };
                let m = resolve_or_generate_multi_stop_maps_url(req.maps_url.as_deref(), &rv);
                (rv, rj, re, m, p, d)
            } else {
                let stops = split_multi_stop_route(&cur_route_vi);
                let p = stops.first().cloned().unwrap_or_default();
                let d = if stops.len() > 1 {
                    stops[1..].join(" → ")
                } else {
                    String::new()
                };
                (
                    cur_route_vi.clone(),
                    cur_route_ja.clone(),
                    cur_route_en.clone(),
                    cur_maps.clone(),
                    p,
                    d,
                )
            };

        let (eff_is_bu, _) = evaluate_fixed_contract_substitution(
            &rtype,
            contract_model.as_deref(),
            fixed_vid_opt.as_deref(),
            fixed_did_opt.as_deref(),
            next_vid.as_deref(),
            next_did.as_deref(),
            cur_is_bu,
            &cur_status,
        );

        let next_status = match cur_status.as_str() {
            "DRAFT" => "DRAFT".to_string(),
            "PENDING_CORP" if next_vid.is_none() || next_did.is_none() => {
                "PENDING_CORP".to_string()
            }
            _ => {
                if eff_is_bu {
                    "SUB_ASSIGNED".to_string()
                } else {
                    "CONFIRMED".to_string()
                }
            }
        };

        let pair_changed = next_vid != cur_vid || next_did != cur_did;
        let next_mail_sent = if eff_is_bu && pair_changed {
            0
        } else {
            cur_mail_sent
        };

        ready_patches.push(PendingRowPatch {
            id: rid,
            start_date: sdate,
            start_time: next_start,
            end_time: next_end,
            driver_id: next_did,
            vehicle_id: next_vid,
            passenger_name: next_pax,
            requester_account_id: next_req_acc,
            color_state: next_col,
            status: next_status,
            is_substitute_bu: if eff_is_bu { 1 } else { 0 },
            payment_type: next_pay,
            cash_amount_vnd: next_cash,
            pickup_txt,
            dropoff_txt,
            route_vi: next_route_vi,
            route_ja: next_route_ja,
            route_en: next_route_en,
            maps_url: next_maps,
            mail_sent: next_mail_sent,
        });
    }

    let mut tx = state.db.begin().await?;
    let mut updated_dates: Vec<String> = Vec::with_capacity(ready_patches.len());

    for p in &ready_patches {
        sqlx::query(
            "UPDATE bookings
             SET start_time = $1,
                 end_time = $2,
                 driver_id = $3,
                 vehicle_id = $4,
                 passenger_name = $5,
                 requester_account_id = $6,
                 color_state = $7,
                 status = $8,
                 is_substitute_bu = $9,
                 payment_type = $10,
                 cash_amount_vnd = $11,
                 pickup_text = CASE WHEN $12 != '' THEN $12 ELSE pickup_text END,
                 dropoff_text = CASE WHEN $13 != '' THEN $13 ELSE dropoff_text END,
                 route_vi = $14,
                 route_ja = $15,
                 route_en = $16,
                 maps_url = $17,
                 mail_sent = $18
             WHERE id = $19",
        )
        .bind(&p.start_time)
        .bind(&p.end_time)
        .bind(&p.driver_id)
        .bind(&p.vehicle_id)
        .bind(&p.passenger_name)
        .bind(&p.requester_account_id)
        .bind(&p.color_state)
        .bind(&p.status)
        .bind(p.is_substitute_bu)
        .bind(&p.payment_type)
        .bind(p.cash_amount_vnd)
        .bind(&p.pickup_txt)
        .bind(&p.dropoff_txt)
        .bind(&p.route_vi)
        .bind(&p.route_ja)
        .bind(&p.route_en)
        .bind(&p.maps_url)
        .bind(p.mail_sent)
        .bind(&p.id)
        .execute(&mut *tx)
        .await?;

        // Keep 1:1 linked customer_calendar_schedules synchronized
        let _ = sqlx::query(
            "UPDATE customer_calendar_schedules
             SET start_time = $1,
                 end_time = $2,
                 route_text = $3,
                 maps_url = $4,
                 assigned_driver_id = COALESCE($5, assigned_driver_id),
                 assigned_vehicle_id = COALESCE($6, assigned_vehicle_id)
             WHERE linked_booking_id = $7",
        )
        .bind(&p.start_time)
        .bind(&p.end_time)
        .bind(&p.route_vi)
        .bind(&p.maps_url)
        .bind(&p.driver_id)
        .bind(&p.vehicle_id)
        .bind(&p.id)
        .execute(&mut *tx)
        .await;

        updated_dates.push(p.start_date.clone());
    }

    if req.scope.trim().eq_ignore_ascii_case("FOLLOWING") && req.update_contract_defaults {
        if let Some(ref cid) = contract_id {
            if has_field("time") {
                if let (Some(st), Some(et)) = (req.start_time.as_deref(), req.end_time.as_deref())
                {
                    let _ = sqlx::query(
                        "UPDATE contracts SET fixed_start_time = $1, fixed_end_time = $2 WHERE id = $3",
                    )
                    .bind(st.trim())
                    .bind(et.trim())
                    .bind(cid)
                    .execute(&mut *tx)
                    .await;
                }
            }
            if has_field("route") {
                if let Some(rv) = req.route_vi.as_deref() {
                    let clean_rv = rv.trim();
                    let clean_maps =
                        resolve_or_generate_multi_stop_maps_url(req.maps_url.as_deref(), clean_rv);
                    let _ = sqlx::query(
                        "UPDATE contracts
                         SET fixed_schedule_vi = $1,
                             fixed_schedule_ja = $1,
                             fixed_schedule_en = $1,
                             fixed_maps_url = $2
                         WHERE id = $3",
                    )
                    .bind(clean_rv)
                    .bind(&clean_maps)
                    .bind(cid)
                    .execute(&mut *tx)
                    .await;
                }
            }
            if has_field("driver") || has_field("vehicle") {
                let _ = sqlx::query(
                    "UPDATE contracts
                     SET paired_driver_id = $1,
                         paired_vehicle_id = $2
                     WHERE id = $3",
                )
                .bind(&fixed_did_opt)
                .bind(&fixed_vid_opt)
                .bind(cid)
                .execute(&mut *tx)
                .await;
            }
        }
    }

    tx.commit().await?;
    updated_dates.sort();
    updated_dates.dedup();
    skipped_completed_dates.sort();
    skipped_completed_dates.dedup();

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "calendar".to_string(),
    });
    if req.update_contract_defaults {
        state.invalidate_fixed_months_cache();
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "contracts".to_string(),
        });
    }

    Ok(api_ok(serde_json::json!({
        "anchor_id": id,
        "scope": req.scope.to_uppercase(),
        "updated_count": ready_patches.len(),
        "updated_dates": updated_dates,
        "skipped_completed_dates": skipped_completed_dates,
        "skipped_conflicts": skipped_conflicts,
    })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fixed_contract_substitution_detects_vehicle_driver_and_restoration() {
        // Matches fixed pair -> standard CONFIRMED (not BU)
        assert_eq!(
            evaluate_fixed_contract_substitution(
                "FIXED",
                Some("FIXED"),
                Some("V01"),
                Some("D01"),
                Some("V01"),
                Some("D01"),
                true,
                "SUB_ASSIGNED",
            ),
            (false, String::new())
        );

        // Changed vehicle only -> VEHICLE BU
        assert_eq!(
            evaluate_fixed_contract_substitution(
                "FIXED",
                Some("FIXED"),
                Some("V01"),
                Some("D01"),
                Some("V02"),
                Some("D01"),
                false,
                "CONFIRMED",
            ),
            (true, "VEHICLE".to_string())
        );

        // Changed driver only -> DRIVER BU
        assert_eq!(
            evaluate_fixed_contract_substitution(
                "FIXED",
                Some("FIXED"),
                Some("V01"),
                Some("D01"),
                Some("V01"),
                Some("D02"),
                false,
                "CONFIRMED",
            ),
            (true, "DRIVER".to_string())
        );

        // Changed both -> BOTH BU
        assert_eq!(
            evaluate_fixed_contract_substitution(
                "FIXED",
                Some("FIXED"),
                Some("V01"),
                Some("D01"),
                Some("V02"),
                Some("D02"),
                false,
                "CONFIRMED",
            ),
            (true, "BOTH".to_string())
        );

        // Non-FIXED contract (SHARED) does not trigger false-positive BU override
        assert_eq!(
            evaluate_fixed_contract_substitution(
                "SHARED",
                Some("SHARED"),
                Some("V02"),
                Some("D02"),
                Some("V03"),
                Some("D03"),
                false,
                "CONFIRMED",
            ),
            (false, String::new())
        );
    }

    #[test]
    fn series_date_window_resolves_single_range_weekdays_and_following() {
        let (f1, t1, s1) = resolve_series_date_window(
            "SINGLE",
            "2027-01-05",
            Some("2027-12-31"),
            None,
            None,
            None,
            None,
        )
        .unwrap();
        assert_eq!((f1.as_str(), t1.as_str()), ("2027-01-05", "2027-01-05"));
        assert_eq!(s1.unwrap().len(), 1);

        // 2027-01-04 (Mon) .. 2027-01-10 (Sun) filtered to Mon..Fri => 5 days
        let wds = vec![
            "mon".to_string(),
            "tue".to_string(),
            "wed".to_string(),
            "thu".to_string(),
            "fri".to_string(),
        ];
        let (f2, t2, s2) = resolve_series_date_window(
            "RANGE",
            "2027-01-04",
            Some("2027-12-31"),
            Some("2027-01-04"),
            Some("2027-01-10"),
            None,
            Some(&wds),
        )
        .unwrap();
        assert_eq!((f2.as_str(), t2.as_str()), ("2027-01-04", "2027-01-10"));
        let set2 = s2.unwrap();
        assert_eq!(set2.len(), 5);
        assert!(!set2.contains("2027-01-09")); // Saturday excluded
        assert!(!set2.contains("2027-01-10")); // Sunday excluded

        let (f3, t3, s3) = resolve_series_date_window(
            "FOLLOWING",
            "2027-01-15",
            Some("2027-03-31"),
            None,
            None,
            None,
            None,
        )
        .unwrap();
        assert_eq!((f3.as_str(), t3.as_str()), ("2027-01-15", "2027-03-31"));
        assert!(s3.is_none());
    }
}
