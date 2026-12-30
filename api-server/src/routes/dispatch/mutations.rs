use axum::{
    extract::{Path, Query, State},
    Json,
};
use serde::Deserialize;
use sqlx::Row;
use uuid::Uuid;

use super::{
    fleet_geo::{build_maps_url_for_pickup_dropoff, notify_booking_lifecycle_event},
    match_landmark_coord, parse_origin_dest_coords_from_maps_url,
    resolve_or_generate_multi_stop_maps_url, split_multi_stop_route,
};
use crate::{
    auth_guard::AuthUser,
    domain::{
        email_templates::send_and_log_email,
        validation::{
            check_booking_conflicts, next_booking_no, parse_date, resolve_branch_id,
            validate_date_range, validate_within_contract, BookingConflictParams,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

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
pub(super) async fn create_booking(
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
pub(super) async fn update_booking(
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

    let mut ct_fixed_vid: Option<String> = None;
    let mut ct_fixed_did: Option<String> = None;
    let mut ct_model_opt: Option<String> = None;
    if let Some(ref cid) = eff_contract_id {
        let ct = crate::db::query(
            "SELECT start_date, end_date, operating_weekdays_csv, rental_model, paired_vehicle_id, paired_driver_id
             FROM contracts WHERE id = ?",
        )
        .bind(cid)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Contract not found"))?;
        let c_start: String = ct.get("start_date");
        let c_end: String = ct.get("end_date");
        let wdays: String = ct.get("operating_weekdays_csv");
        ct_model_opt = Some(ct.get::<String, _>("rental_model"));
        ct_fixed_vid = ct.get("paired_vehicle_id");
        ct_fixed_did = ct.get("paired_driver_id");
        let chk_wdays = if eff_rental_type == "FIXED" { Some(wdays.as_str()) } else { None };
        validate_within_contract(sd_dt, &c_start, &c_end, chk_wdays)?;
        validate_within_contract(ed_dt, &c_start, &c_end, chk_wdays)?;
    }

    let vid = req.vehicle_id.as_deref().filter(|s| !s.trim().is_empty());
    let did = req.driver_id.as_deref().filter(|s| !s.trim().is_empty());
    let (auto_fixed_bu, _) =
        crate::routes::dispatch_series::evaluate_fixed_contract_substitution(
            eff_rental_type,
            ct_model_opt.as_deref(),
            ct_fixed_vid.as_deref(),
            ct_fixed_did.as_deref(),
            vid,
            did,
            req.is_substitute_bu || orig_status == "NEED_SUB" || orig_is_bu,
            &orig_status,
        );
    let eff_is_bu = auto_fixed_bu;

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

pub(super) async fn cancel_booking(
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

pub(super) async fn batch_cancel_bookings(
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
pub(super) async fn customer_request_booking(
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
pub(super) async fn send_confirmation_email(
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

pub(super) async fn remind_substitute(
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

pub(super) async fn list_monthly_off(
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
pub(super) async fn report_monthly_off(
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

pub(super) async fn cancel_monthly_off(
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
