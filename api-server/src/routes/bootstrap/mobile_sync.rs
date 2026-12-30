use std::collections::HashMap;

use axum::{
    extract::{Query, State},
    Json,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::Row;

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, ApiError, SuccessEnvelope},
    state::AppState,
};

#[derive(Deserialize)]
pub struct MobileScreenSyncQuery {
    pub screen: Option<String>,
    pub collection: Option<String>,
}

fn resolve_mobile_sync_collections(
    screen: Option<&str>,
    collection: Option<&str>,
) -> std::collections::HashSet<&'static str> {
    let mut cols = std::collections::HashSet::new();
    if let Some(col) = collection.map(str::trim).filter(|s| !s.is_empty()) {
        match col {
            "bookings" => {
                cols.extend(["bookings", "vehicles", "drivers", "appNotifications"]);
            }
            "mileageLogs" => {
                cols.extend(["mileageLogs", "bookings"]);
            }
            "vehicles" => {
                cols.insert("vehicles");
            }
            "drivers" => {
                cols.extend(["drivers", "bookings"]);
            }
            "monthlyOffPool" => {
                cols.extend(["monthlyOffPool", "bookings"]);
            }
            "memberRequests" | "users" => {
                cols.extend(["memberRequests", "users"]);
            }
            "contracts" | "customers" => {
                cols.extend(["contracts", "customerProfiles"]);
            }
            "subReminders" => {
                cols.insert("subReminders");
            }
            "chat" | "chatRooms" | "chatMessages" => {
                cols.extend(["chatRooms", "chatMessages"]);
            }
            "notifications" | "appNotifications" | "notifReadIds" => {
                cols.insert("appNotifications");
            }
            _ => {}
        }
        if !cols.is_empty() {
            return cols;
        }
    }

    match screen.map(|s| s.trim().to_lowercase()).as_deref() {
        Some("cus_home" | "scr_cus_005") => {
            cols.extend([
                "bookings",
                "vehicles",
                "drivers",
                "contracts",
                "monthlyOffPool",
                "memberRequests",
                "subReminders",
                "appNotifications",
            ]);
        }
        Some("cus_booking" | "scr_cus_006") => {
            cols.extend(["bookings", "contracts", "vehicles", "drivers"]);
        }
        Some("cus_history" | "scr_cus_007") => {
            cols.extend(["bookings", "mileageLogs", "contracts", "vehicles", "drivers"]);
        }
        Some("cus_approvals" | "scr_cus_008") => {
            cols.extend(["memberRequests", "bookings", "users", "contracts"]);
        }
        Some("cus_chat" | "scr_cus_009") => {
            cols.extend(["chatRooms", "chatMessages", "bookings"]);
        }
        Some("cus_settings" | "scr_cus_010") => {
            cols.extend(["users", "customerProfiles"]);
        }
        Some("cus_notifications" | "drv_notifications") => {
            cols.insert("appNotifications");
        }
        Some("drv_home" | "scr_drv_004") => {
            cols.extend(["drivers", "bookings", "vehicles", "contracts", "appNotifications"]);
        }
        Some("drv_mileage" | "scr_drv_005") => {
            cols.extend(["bookings", "mileageLogs", "vehicles", "contracts"]);
        }
        Some("drv_chat" | "scr_drv_006") => {
            cols.extend(["chatRooms", "chatMessages", "bookings"]);
        }
        Some("drv_settings" | "scr_drv_007") => {
            cols.insert("drivers");
        }
        Some("drv_all" | "drv_bootstrap") => {
            cols.extend([
                "drivers",
                "bookings",
                "vehicles",
                "contracts",
                "mileageLogs",
                "chatRooms",
                "chatMessages",
                "appNotifications",
            ]);
        }
        _ => {
            cols.extend([
                "bookings",
                "vehicles",
                "drivers",
                "contracts",
                "mileageLogs",
                "appNotifications",
            ]);
        }
    }
    cols
}

/// GET /api/v1/mobile/screen-sync?screen=...&collection=...
/// Fast, zero-N+1, SQL-tenant-scoped per-page & realtime delta endpoint for Customer App & Driver App.
pub(super) async fn get_mobile_screen_sync(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MobileScreenSyncQuery>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    let val = build_mobile_screen_sync_payload(&state, &auth.0, q).await?;
    Ok(api_ok(val))
}

pub(super) async fn build_mobile_screen_sync_payload(
    state: &AppState,
    claims: &crate::auth_guard::Claims,
    q: MobileScreenSyncQuery,
) -> Result<Value, ApiError> {
    let role = claims.role.as_str();
    let is_drv = role == "R02";
    let is_cus = matches!(role, "R03" | "R04" | "R05");
    if !is_drv && !is_cus && role != "R01" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }

    let today_iso = state.active_today_iso().await;
    let cols = resolve_mobile_sync_collections(q.screen.as_deref(), q.collection.as_deref());
    if !state.is_test_schema && cols.contains("bookings") {
        let _ = crate::routes::calendar::heal_unlinked_calendar_schedules(&state.db, &today_iso, true).await;
    }

    if cols.contains("chatRooms") || cols.contains("chatMessages") {
        crate::routes::chat::ensure_role_default_chat_rooms(&state.db, claims).await?;
    }

    let br_rows = crate::db::query("SELECT id, code FROM branches")
        .fetch_all(&state.db)
        .await?;
    let mut br_id_to_code: HashMap<String, String> = HashMap::new();
    for r in br_rows {
        br_id_to_code.insert(r.get("id"), r.get("code"));
    }

    let did = claims.driver_id.as_deref().unwrap_or("");
    let cprof = claims.customer_profile_id.as_deref().unwrap_or("");
    let acc_id = claims.sub.as_str();

    let mut payload = serde_json::Map::new();
    payload.insert("today".to_string(), json!(today_iso));
    payload.insert(
        "screen".to_string(),
        json!(q.screen.clone().unwrap_or_default()),
    );
    payload.insert(
        "syncedCollections".to_string(),
        json!(cols.iter().copied().collect::<Vec<_>>()),
    );

    // 1. Bookings (SQL-scoped directly to driver_id or customer_profile_id / requester_account_id)
    if cols.contains("bookings") {
        let bk_rows = if is_drv {
            crate::db::query(
                "SELECT b.*,
                        COALESCE(NULLIF(b.guest_phone, ''), NULLIF(a.phone, ''), NULLIF(cp.phone, ''), '') AS resolved_passenger_phone,
                        COALESCE(NULLIF(a.ui_lang, ''), NULLIF(b.guest_lang, ''), 'vi') AS resolved_passenger_lang,
                        COALESCE(a.dept_vi, '') AS dept_name,
                        COALESCE(ct.daily_km_limit, 100) AS ct_limit_km,
                        COALESCE(cbt.overtime_hourly_rate_vnd, 94000) AS ct_ot_rate_vnd,
                        (SELECT COUNT(*) FROM monthly_off_schedules mo
                         WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = b.start_date AND b.rental_type = 'FIXED') AS moff_cnt
                 FROM bookings b
                 LEFT JOIN accounts a ON a.id = b.requester_account_id
                 LEFT JOIN contracts ct ON ct.id = b.contract_id
                 LEFT JOIN contract_billing_terms cbt ON cbt.contract_id = b.contract_id
                 LEFT JOIN customer_profiles cp ON cp.id = COALESCE(b.customer_profile_id, ct.customer_profile_id)
                 WHERE (b.status != 'CANCELLED' OR b.start_date >= TO_CHAR((CURRENT_DATE - INTERVAL '30 days'), 'YYYY-MM-DD')) AND b.driver_id = ?
                 ORDER BY
                   CASE WHEN ? BETWEEN b.start_date AND b.end_date THEN 0 WHEN b.start_date > ? THEN 1 ELSE 2 END ASC,
                   CASE WHEN b.start_date > ? THEN b.start_date END ASC,
                   b.start_date DESC, b.start_time ASC, REPLACE(b.created_at, 'T', ' ') DESC, LENGTH(b.id) DESC, b.id DESC",
            )
            .bind(did)
            .bind(&today_iso)
            .bind(&today_iso)
            .bind(&today_iso)
            .fetch_all(&state.db)
            .await?
        } else if is_cus {
            crate::db::query(
                "SELECT b.*,
                        COALESCE(NULLIF(b.guest_phone, ''), NULLIF(a.phone, ''), NULLIF(cp.phone, ''), '') AS resolved_passenger_phone,
                        COALESCE(NULLIF(a.ui_lang, ''), NULLIF(b.guest_lang, ''), 'vi') AS resolved_passenger_lang,
                        COALESCE(a.dept_vi, '') AS dept_name,
                        COALESCE(ct.daily_km_limit, 100) AS ct_limit_km,
                        COALESCE(cbt.overtime_hourly_rate_vnd, 94000) AS ct_ot_rate_vnd,
                        (SELECT COUNT(*) FROM monthly_off_schedules mo
                         WHERE mo.vehicle_id = b.vehicle_id AND mo.off_date = b.start_date AND b.rental_type = 'FIXED') AS moff_cnt
                 FROM bookings b
                 LEFT JOIN accounts a ON a.id = b.requester_account_id
                 LEFT JOIN contracts ct ON ct.id = b.contract_id
                 LEFT JOIN contract_billing_terms cbt ON cbt.contract_id = b.contract_id
                 LEFT JOIN customer_profiles cp ON cp.id = COALESCE(b.customer_profile_id, ct.customer_profile_id)
                 WHERE (b.status != 'CANCELLED' OR b.start_date >= TO_CHAR((CURRENT_DATE - INTERVAL '30 days'), 'YYYY-MM-DD'))
                   AND (
                       (
                           b.requester_account_id = ?
                           AND NOT EXISTS (
                               SELECT 1 FROM accounts a_other
                               WHERE a_other.id != ?
                                 AND COALESCE(a_other.customer_profile_id, '') != ''
                                 AND a_other.customer_profile_id = COALESCE(b.customer_profile_id, ct.customer_profile_id, '')
                                 AND LOWER(TRIM(a_other.full_name)) = LOWER(TRIM(b.passenger_name))
                           )
                       )
                       OR (
                           COALESCE(b.requester_account_id, '') = ''
                           AND b.contract_id IN (
                               SELECT contract_id FROM contract_assigned_accounts WHERE account_id = ?
                           )
                           AND (
                               COALESCE(TRIM(b.passenger_name), '') = ''
                               OR LOWER(TRIM(b.passenger_name)) = LOWER(TRIM(COALESCE((SELECT full_name FROM accounts WHERE id = ? LIMIT 1), '')))
                           )
                       )
                       OR (
                           ? = 'R03'
                           AND b.status = 'PENDING_CORP'
                           AND ? != ''
                           AND COALESCE(b.customer_profile_id, ct.customer_profile_id, '') = ?
                       )
                   )
                 ORDER BY
                   CASE WHEN ? BETWEEN b.start_date AND b.end_date THEN 0 WHEN b.start_date > ? THEN 1 ELSE 2 END ASC,
                   CASE WHEN b.start_date > ? THEN b.start_date END ASC,
                   b.start_date DESC, b.start_time ASC, REPLACE(b.created_at, 'T', ' ') DESC, LENGTH(b.id) DESC, b.id DESC",
            )
            .bind(acc_id)
            .bind(acc_id)
            .bind(acc_id)
            .bind(acc_id)
            .bind(role)
            .bind(cprof)
            .bind(cprof)
            .bind(&today_iso)
            .bind(&today_iso)
            .bind(&today_iso)
            .fetch_all(&state.db)
            .await?
        } else {
            Vec::new()
        };

        let mut bookings = Vec::with_capacity(bk_rows.len());
        for r in bk_rows {
            let bid: String = r.get("branch_id");
            let bcode = br_id_to_code
                .get(&bid)
                .cloned()
                .unwrap_or_else(|| "HN".to_string());
            let ptype = r.get::<String, _>("payment_type").to_lowercase();
            let cash_amt: i64 = r.get("cash_amount_vnd");
            let (pnote_vi, pnote_ja, pnote_en) = if ptype == "cash" && cash_amt > 0 {
                (
                    format!("Thu tiền mặt: {} ₫", cash_amt),
                    format!("現金精算: {} VND", cash_amt),
                    format!("Cash: {} VND", cash_amt),
                )
            } else {
                (
                    "Công nợ".to_string(),
                    "請求書払い".to_string(),
                    "Corporate Invoice".to_string(),
                )
            };
            let rtype = match r.get::<String, _>("rental_type").as_str() {
                "FIXED" => "fixed",
                "SHARED" => "shared",
                _ => "spot",
            };
            let dept = r.get::<String, _>("dept_name");
            let dept_label = if dept.is_empty() {
                "Lịch điều xe".to_string()
            } else {
                dept
            };
            let route_vi_val: String = r.get("route_vi");
            let raw_maps: String = r.get("maps_url");
            let eff_maps = if raw_maps.trim().is_empty()
                || raw_maps.starts_with("https://maps.google.com/?q=")
            {
                crate::routes::dispatch::resolve_or_generate_multi_stop_maps_url(
                    None,
                    &route_vi_val,
                )
            } else {
                raw_maps
            };
            let (p_txt, p_lat, p_lng, d_txt, d_lat, d_lng) =
                crate::routes::dispatch::extract_or_derive_pickup_dropoff(&r, &route_vi_val);

            bookings.push(json!({
                "id": r.get::<String, _>("id"),
                "bookingNo": r.get::<String, _>("booking_no"),
                "date": r.get::<String, _>("start_date"),
                "endDate": r.get::<String, _>("end_date"),
                "start": r.get::<String, _>("start_time"),
                "end": r.get::<String, _>("end_time"),
                "cusId": r.get::<Option<String>, _>("contract_id").unwrap_or_default(),
                "cusProfileId": r.get::<Option<String>, _>("customer_profile_id"),
                "userId": r.get::<Option<String>, _>("requester_account_id"),
                "isWalkIn": r.get::<i64, _>("is_walk_in") != 0,
                "guestPhone": crate::domain::crypto_vault::decrypt_phone(
                    &r.try_get::<String, _>("resolved_passenger_phone")
                        .unwrap_or_else(|_| r.get::<String, _>("guest_phone")),
                ),
                "guestEmail": r.get::<String, _>("guest_email"),
                "guestLang": r.try_get::<String, _>("resolved_passenger_lang").unwrap_or_else(|_| r.get::<String, _>("guest_lang")),
                "passenger": r.get::<String, _>("passenger_name"),
                "dept_vi": dept_label,
                "dept_ja": dept_label,
                "dept_en": dept_label,
                "branch": bcode,
                "type": rtype,
                "vehicleId": r.get::<Option<String>, _>("vehicle_id").unwrap_or_default(),
                "driverId": r.get::<Option<String>, _>("driver_id").unwrap_or_default(),
                "reqCarSeats": r.get::<i64, _>("requested_seats"),
                "route_vi": route_vi_val,
                "route_ja": r.get::<String, _>("route_ja"),
                "route_en": r.get::<String, _>("route_en"),
                "pickupText": p_txt,
                "pickupLat": p_lat,
                "pickupLng": p_lng,
                "dropoffText": d_txt,
                "dropoffLat": d_lat,
                "dropoffLng": d_lng,
                "mapsUrl": eff_maps,
                "flightInfo": r.get::<String, _>("flight_info"),
                "paymentType": ptype,
                "cashAmount": cash_amt,
                "paymentNote_vi": pnote_vi,
                "paymentNote_ja": pnote_ja,
                "paymentNote_en": pnote_en,
                "reqLang": r.try_get::<String, _>("resolved_passenger_lang").unwrap_or_else(|_| r.get::<String, _>("guest_lang")).to_uppercase(),
                "colorState": r.get::<String, _>("color_state").to_lowercase(),
                "mailSent": r.get::<i64, _>("mail_sent") != 0,
                "monthlyOff": r.get::<i64, _>("moff_cnt") > 0,
                "kmToday": r.get::<f64, _>("gps_service_km"),
                "limitKm": r.get::<i64, _>("ct_limit_km"),
                "overtimeRateVnd": r.try_get::<i64, _>("ct_ot_rate_vnd").unwrap_or(94000),
                "status": r.get::<String, _>("status").to_lowercase(),
                "tripStep": r.get::<String, _>("trip_step").to_lowercase(),
                "actualPickupTime": r.try_get::<String, _>("actual_pickup_time").unwrap_or_default(),
                "actualDropoffTime": r.try_get::<String, _>("actual_dropoff_time").unwrap_or_default(),
                "actualPickupLocation": r.try_get::<String, _>("actual_pickup_location").unwrap_or_default(),
                "actualDropoffLocation": r.try_get::<String, _>("actual_dropoff_location").unwrap_or_default(),
                "odoStartKm": r.try_get::<i64, _>("odo_start_km").unwrap_or(0),
                "odoEndKm": r.try_get::<i64, _>("odo_end_km").unwrap_or(0),
                "parkingTollFeeVnd": r.try_get::<i64, _>("parking_toll_fee_vnd").unwrap_or(0),
                "acvAirportFeeVnd": r.try_get::<i64, _>("acv_airport_fee_vnd").unwrap_or(0),
                "vetcExVatVnd": r.try_get::<i64, _>("vetc_ex_vat_vnd").unwrap_or(0),
                "fromCustomerRequest": r.get::<i64, _>("from_customer_request") != 0,
            }));
        }
        payload.insert("bookings".to_string(), json!(bookings));
    }

    // 2. Vehicles (Batched maintenance periods — ZERO N+1, strictly scoped for R02)
    if cols.contains("vehicles") {
        let veh_rows = if is_drv {
            crate::db::query(
                "SELECT * FROM vehicles v
                 WHERE v.id IN (
                     SELECT COALESCE(default_vehicle_id, '') FROM driver_profiles WHERE id = ?
                     UNION
                     SELECT COALESCE(today_vehicle_id, '') FROM driver_profiles WHERE id = ?
                     UNION
                     SELECT COALESCE(vehicle_id, '') FROM bookings WHERE driver_id = ?
                     UNION
                     SELECT COALESCE(vehicle_id, '') FROM daily_mileage_settlements WHERE driver_id = ?
                     UNION
                     SELECT COALESCE(paired_vehicle_id, '') FROM contracts WHERE paired_driver_id = ?
                 )
                 ORDER BY REPLACE(v.created_at, 'T', ' ') DESC, LENGTH(v.id) DESC, v.id DESC",
            )
            .bind(did)
            .bind(did)
            .bind(did)
            .bind(did)
            .bind(did)
            .fetch_all(&state.db)
            .await?
        } else {
            crate::db::query(
                "SELECT * FROM vehicles ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
            )
                .fetch_all(&state.db)
                .await?
        };

        let maint_rows = crate::db::query(
            "SELECT id, vehicle_id, maint_type, from_date, to_date, note
             FROM vehicle_maintenance_periods ORDER BY from_date ASC",
        )
        .fetch_all(&state.db)
        .await?;
        let mut maint_by_vid: HashMap<String, Vec<(String, String, String, Value)>> = HashMap::new();
        for m in maint_rows {
            let vid: String = m.get("vehicle_id");
            let mtype: String = m.get("maint_type");
            let cap_t = match mtype.as_str() {
                "REGISTRY" => "Registry",
                "REPAINT" => "Repaint",
                _ => "Repair",
            };
            let fd: String = m.get("from_date");
            let td: String = m.get("to_date");
            let obj = json!({
                "id": m.get::<String, _>("id"),
                "from": fd,
                "to": td,
                "type": cap_t,
                "note": m.get::<String, _>("note"),
            });
            maint_by_vid
                .entry(vid)
                .or_default()
                .push((fd, td, cap_t.to_string(), obj));
        }

        let mut vehicles = Vec::with_capacity(veh_rows.len());
        for r in veh_rows {
            let vid: String = r.get("id");
            let bid: String = r.get("branch_id");
            let bcode = br_id_to_code
                .get(&bid)
                .cloned()
                .unwrap_or_else(|| "HN".to_string());
            let mut active_maint = String::new();
            let mut mlist = Vec::new();
            if let Some(items) = maint_by_vid.remove(&vid) {
                for (fd, td, cap_t, obj) in items {
                    if today_iso >= fd && today_iso <= td {
                        active_maint = cap_t;
                    }
                    mlist.push(obj);
                }
            }
            vehicles.push(json!({
                "id": vid,
                "plate": r.get::<String, _>("plate_no"),
                "model": r.get::<String, _>("model_name"),
                "seats": r.get::<i64, _>("seats"),
                "minLicense": r.get::<String, _>("min_license"),
                "branch": bcode,
                "odo": r.get::<i64, _>("current_odo_km"),
                "idleDays": r.get::<i64, _>("idle_days"),
                "maint": active_maint,
                "maintPeriods": mlist,
                "color_vi": r.get::<String, _>("color_vi"),
                "color_ja": r.get::<String, _>("color_ja"),
                "color_en": r.get::<String, _>("color_en"),
                "fuelType": r.try_get::<String, _>("fuel_type").unwrap_or_else(|_| "GASOLINE".to_string()),
                "gpsLat": r.get::<f64, _>("gps_lat"),
                "gpsLng": r.get::<f64, _>("gps_lng"),
                "gpsSpeedKmh": r.get::<f64, _>("gps_speed_kmh"),
            }));
        }
        payload.insert("vehicles".to_string(), json!(vehicles));
    }

    // 3. Drivers (Strictly ONLY own driver row for R02; batched leaves — ZERO N+1)
    if cols.contains("drivers") {
        let drv_rows = if is_drv {
            crate::db::query(
                "SELECT d.*, a.full_name, a.phone, a.email, a.ui_lang, a.face_id_enabled
                 FROM driver_profiles d
                 JOIN accounts a ON a.id = d.account_id
                 WHERE d.id = ?
                 LIMIT 1",
            )
            .bind(did)
            .fetch_all(&state.db)
            .await?
        } else {
            crate::db::query(
                "SELECT d.*, a.full_name, a.phone, a.email, a.ui_lang, a.face_id_enabled
                 FROM driver_profiles d
                 JOIN accounts a ON a.id = d.account_id
                 ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC",
            )
            .fetch_all(&state.db)
            .await?
        };

        let lv_rows = if is_drv {
            crate::db::query(
                "SELECT id, driver_id, from_date, to_date, session, leave_type, note
                 FROM driver_leave_periods WHERE driver_id = ? ORDER BY from_date ASC",
            )
            .bind(did)
            .fetch_all(&state.db)
            .await?
        } else {
            crate::db::query(
                "SELECT id, driver_id, from_date, to_date, session, leave_type, note
                 FROM driver_leave_periods ORDER BY from_date ASC",
            )
            .fetch_all(&state.db)
            .await?
        };
        let mut leaves_by_drv: HashMap<String, Vec<Value>> = HashMap::new();
        for lv in lv_rows {
            let d_id: String = lv.get("driver_id");
            leaves_by_drv.entry(d_id).or_default().push(json!({
                "id": lv.get::<String, _>("id"),
                "from": lv.get::<String, _>("from_date"),
                "to": lv.get::<String, _>("to_date"),
                "session": lv.get::<String, _>("session").to_lowercase(),
                "type": lv.get::<String, _>("leave_type").to_lowercase(),
                "note": lv.get::<String, _>("note"),
            }));
        }

        let mut drivers = Vec::with_capacity(drv_rows.len());
        for r in drv_rows {
            let row_did: String = r.get("id");
            let bid: String = r.get("branch_id");
            let bcode = br_id_to_code
                .get(&bid)
                .cloned()
                .unwrap_or_else(|| "HN".to_string());
            let langs: Vec<String> = r
                .get::<String, _>("spoken_langs_csv")
                .split(',')
                .map(|s| s.trim().to_uppercase())
                .filter(|s| !s.is_empty())
                .collect();
            let def_veh = r
                .get::<Option<String>, _>("default_vehicle_id")
                .unwrap_or_default();
            let mut today_veh = r
                .get::<Option<String>, _>("today_vehicle_id")
                .filter(|s| !s.is_empty())
                .unwrap_or_else(|| def_veh.clone());
            if today_veh.is_empty() {
                if let Some(bks) = payload.get("bookings").and_then(Value::as_array) {
                    for b in bks {
                        let b_drv = b["driverId"].as_str().unwrap_or("");
                        let b_st = b["status"].as_str().unwrap_or("");
                        let b_sd = b["date"].as_str().unwrap_or("");
                        let b_ed = b["endDate"].as_str().filter(|s| !s.is_empty()).unwrap_or(b_sd);
                        let b_vid = b["vehicleId"].as_str().unwrap_or("");
                        if b_drv == row_did
                            && !b_vid.is_empty()
                            && matches!(b_st, "confirmed" | "sub_assigned")
                            && today_iso.as_str() >= b_sd
                            && today_iso.as_str() <= b_ed
                        {
                            today_veh = b_vid.to_string();
                            break;
                        }
                    }
                }
            }
            let leaves = leaves_by_drv.remove(&row_did).unwrap_or_default();
            let avatar_url = r.try_get::<String, _>("avatar_url").unwrap_or_default();
            drivers.push(json!({
                "id": row_did,
                "name": r.get::<String, _>("full_name"),
                "license": r.get::<String, _>("license_class"),
                "langs": langs,
                "branch": bcode,
                "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                "email": r.get::<String, _>("email"),
                "rating": format!("{:.1}", r.get::<f64, _>("rating")),
                "appLang": r.get::<String, _>("ui_lang"),
                "faceIdEnabled": r.get::<i64, _>("face_id_enabled") != 0,
                "defaultVeh": def_veh,
                "todayVeh": today_veh,
                "avatar_url": avatar_url,
                "avatarUrl": avatar_url,
                "leaves": leaves,
                "exp_vi": r.get::<String, _>("exp_vi"),
                "exp_ja": r.get::<String, _>("exp_ja"),
                "exp_en": r.get::<String, _>("exp_en"),
            }));
        }
        payload.insert("drivers".to_string(), json!(drivers));
    }

    // 4. Contracts (SQL-scoped to customer_profile_id for R03..R05 or served contracts for R02)
    if cols.contains("contracts") {
        let ct_rows = if is_drv {
            crate::db::query(
                "SELECT ct.*, c.code AS company_code, c.driver_notes_vi, c.driver_notes_ja, c.driver_notes_en,
                        ap.full_name AS approver_name
                 FROM contracts ct
                 JOIN customer_profiles c ON c.id = ct.customer_profile_id
                 LEFT JOIN accounts ap ON ap.id = ct.approver_account_id
                 WHERE ct.paired_driver_id = ?
                    OR ct.id IN (SELECT COALESCE(contract_id, '') FROM bookings WHERE driver_id = ?)
                    OR ct.id IN (SELECT COALESCE(contract_id, '') FROM daily_mileage_settlements WHERE driver_id = ?)
                 ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC",
            )
            .bind(did)
            .bind(did)
            .bind(did)
            .fetch_all(&state.db)
            .await?
        } else {
            crate::db::query(
                "SELECT ct.*, c.code AS company_code, c.driver_notes_vi, c.driver_notes_ja, c.driver_notes_en,
                        ap.full_name AS approver_name
                 FROM contracts ct
                 JOIN customer_profiles c ON c.id = ct.customer_profile_id
                 LEFT JOIN accounts ap ON ap.id = ct.approver_account_id
                 WHERE ? != '' AND ct.customer_profile_id = ?
                 ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC",
            )
            .bind(cprof)
            .bind(cprof)
            .fetch_all(&state.db)
            .await?
        };

        let assigned_rows =
            crate::db::query("SELECT contract_id, account_id FROM contract_assigned_accounts")
                .fetch_all(&state.db)
                .await?;
        let mut assigned_by_ct: HashMap<String, Vec<String>> = HashMap::new();
        for ar in assigned_rows {
            assigned_by_ct
                .entry(ar.get("contract_id"))
                .or_default()
                .push(ar.get("account_id"));
        }

        let mut contracts = Vec::with_capacity(ct_rows.len());
        for r in ct_rows {
            let cid: String = r.get("id");
            let model = r.get::<String, _>("rental_model").to_lowercase();
            let (m_vi, m_ja, m_en) = match model.as_str() {
                "shared" => (
                    "Thuê tháng · Xe chung phòng ban",
                    "月極・部署共有",
                    "Monthly · Shared Car",
                ),
                "spot" => ("Thuê theo chuyến", "スポット利用", "Per-Trip Rental"),
                _ => (
                    "Thuê tháng · Xe riêng cố định",
                    "月極・専属固定",
                    "Monthly · Dedicated Car",
                ),
            };
            let assigned = assigned_by_ct.remove(&cid).unwrap_or_default();
            let weekdays: Vec<String> = r
                .get::<String, _>("operating_weekdays_csv")
                .split(',')
                .map(|w| w.trim().to_lowercase())
                .filter(|w| !w.is_empty())
                .collect();
            contracts.push(json!({
                "id": cid,
                "cusProfileId": r.get::<String, _>("customer_profile_id"),
                "code": r.get::<String, _>("company_code"),
                "name": r.get::<String, _>("name"),
                "model": model,
                "contractStart": r.get::<String, _>("start_date"),
                "contractEnd": r.get::<String, _>("end_date"),
                "autoRenew": r.get::<i64, _>("auto_renew") != 0,
                "weekdays": weekdays,
                "fixedStart": r.get::<String, _>("fixed_start_time"),
                "fixedEnd": r.get::<String, _>("fixed_end_time"),
                "model_vi": m_vi,
                "model_ja": m_ja,
                "model_en": m_en,
                "fixedSchedule_vi": r.get::<String, _>("fixed_schedule_vi"),
                "fixedSchedule_ja": r.get::<String, _>("fixed_schedule_ja"),
                "fixedSchedule_en": r.get::<String, _>("fixed_schedule_en"),
                "pairDriver": r.get::<Option<String>, _>("paired_driver_id").unwrap_or_default(),
                "pairVehicle": r.get::<Option<String>, _>("paired_vehicle_id").unwrap_or_default(),
                "assignedUserIds": assigned,
                "approverId": r.get::<Option<String>, _>("approver_account_id").unwrap_or_default(),
                "approver": r.get::<Option<String>, _>("approver_name").unwrap_or_default(),
                "limitKm": r.get::<i64, _>("daily_km_limit"),
                "overRate": r.get::<i64, _>("excess_km_rate_vnd"),
                "contractNote": r.get::<String, _>("contract_note"),
                "notes_vi": r.get::<String, _>("driver_notes_vi"),
                "notes_ja": r.get::<String, _>("driver_notes_ja"),
                "notes_en": r.get::<String, _>("driver_notes_en"),
            }));
        }
        payload.insert("contracts".to_string(), json!(contracts));
    }

    // 5. Mileage Logs (SQL-scoped strictly to driver_id, R03/R05 profile, or R04 personally assigned contracts)
    if cols.contains("mileageLogs") {
        let ml_rows = if is_drv {
            crate::db::query(
                "SELECT * FROM daily_mileage_settlements
                 WHERE driver_id = ?
                 ORDER BY CASE WHEN service_date = ? THEN 0 ELSE 1 END ASC, service_date DESC",
            )
            .bind(did)
            .bind(&today_iso)
            .fetch_all(&state.db)
            .await?
        } else if role == "R03" || role == "R05" {
            crate::db::query(
                "SELECT m.* FROM daily_mileage_settlements m
                 LEFT JOIN contracts ct ON ct.id = m.contract_id
                 WHERE ? != '' AND COALESCE(m.customer_profile_id, ct.customer_profile_id, '') = ?
                 ORDER BY CASE WHEN m.service_date = ? THEN 0 ELSE 1 END ASC, m.service_date DESC",
            )
            .bind(cprof)
            .bind(cprof)
            .bind(&today_iso)
            .fetch_all(&state.db)
            .await?
        } else {
            crate::db::query(
                "SELECT m.* FROM daily_mileage_settlements m
                 WHERE m.contract_id IN (
                     SELECT contract_id FROM contract_assigned_accounts WHERE account_id = ?
                 )
                 ORDER BY CASE WHEN m.service_date = ? THEN 0 ELSE 1 END ASC, m.service_date DESC",
            )
            .bind(acc_id)
            .bind(&today_iso)
            .fetch_all(&state.db)
            .await?
        };
        let mileage_logs: Vec<Value> = ml_rows
            .into_iter()
            .map(|r| {
                let gps: f64 = r.get("gps_km");
                let eff = r.get::<Option<f64>, _>("adjusted_km").unwrap_or(gps);
                json!({
                    "id": r.get::<String, _>("id"),
                    "date": r.get::<String, _>("service_date"),
                    "vehicleId": r.get::<String, _>("vehicle_id"),
                    "driverId": r.get::<String, _>("driver_id"),
                    "cusId": r.get::<Option<String>, _>("contract_id").unwrap_or_default(),
                    "cusProfileId": r.get::<Option<String>, _>("customer_profile_id"),
                    "gpsKm": eff,
                    "limitKm": r.get::<i64, _>("daily_limit_km"),
                    "overRate": r.get::<i64, _>("over_rate_vnd"),
                    "settled": r.get::<i64, _>("is_settled") != 0,
                    "adjustNote": r.get::<String, _>("adjust_reason"),
                })
            })
            .collect();
        payload.insert("mileageLogs".to_string(), json!(mileage_logs));
    }

    // 6. Monthly-Off Pool & Sub Reminders (Customer Home)
    if cols.contains("monthlyOffPool") && is_cus {
        let moff_rows = crate::db::query(
            "SELECT m.*, ct.customer_profile_id AS ct_cprof, COALESCE(c.name, 'Monthly Client') AS cus_name
             FROM monthly_off_schedules m
             LEFT JOIN contracts ct ON ct.id = m.contract_id
             LEFT JOIN customer_profiles c ON c.id = ct.customer_profile_id
             WHERE (? != '' AND ct.customer_profile_id = ?) OR m.reported_by_account_id = ?
             ORDER BY REPLACE(m.created_at, 'T', ' ') DESC, m.off_date DESC",
        )
        .bind(cprof)
        .bind(cprof)
        .bind(acc_id)
        .fetch_all(&state.db)
        .await?;
        let monthly_off_pool: Vec<Value> = moff_rows
            .into_iter()
            .map(|r| {
                json!({
                    "id": r.get::<String, _>("id"),
                    "contractId": r.get::<Option<String>, _>("contract_id"),
                    "cusProfileId": r.get::<Option<String>, _>("ct_cprof"),
                    "date": r.get::<String, _>("off_date"),
                    "cusName": r.get::<String, _>("cus_name"),
                    "vehicleId": r.get::<String, _>("vehicle_id"),
                    "driverId": r.get::<Option<String>, _>("driver_id").unwrap_or_default(),
                    "note_vi": r.get::<String, _>("note_vi"),
                    "note_ja": r.get::<String, _>("note_ja"),
                    "note_en": r.get::<String, _>("note_en"),
                })
            })
            .collect();
        payload.insert("monthlyOffPool".to_string(), json!(monthly_off_pool));
    }

    if cols.contains("subReminders") && is_cus {
        let sr_rows = crate::db::query(
            "SELECT sr.* FROM sub_reminders sr
             JOIN bookings b ON b.id = sr.booking_id
             WHERE (? != '' AND b.customer_profile_id = ?) OR b.requester_account_id = ?
             ORDER BY sr.created_at DESC",
        )
        .bind(cprof)
        .bind(cprof)
        .bind(acc_id)
        .fetch_all(&state.db)
        .await?;
        let sub_reminders: Vec<Value> = sr_rows
            .into_iter()
            .map(|r| {
                json!({
                    "id": r.get::<String, _>("id"),
                    "bookingId": r.get::<String, _>("booking_id"),
                    "bookingNo": r.get::<String, _>("booking_no"),
                    "passenger": r.get::<String, _>("passenger"),
                    "date": r.get::<String, _>("service_date"),
                    "start": r.get::<String, _>("start_time"),
                    "end": r.get::<String, _>("end_time"),
                    "sentAt": r.get::<String, _>("sent_at"),
                })
            })
            .collect();
        payload.insert("subReminders".to_string(), json!(sub_reminders));
    }

    // 7. Corporate Member Requests, Users & Customer Profiles (Approvals & Settings)
    if (cols.contains("customerProfiles") || cols.contains("users") || cols.contains("memberRequests")) && is_cus {
        let mut comp_code = String::new();
        if !cprof.is_empty() {
            if let Some(cp_row) = crate::db::query("SELECT * FROM customer_profiles WHERE id = ? LIMIT 1")
                .bind(cprof)
                .fetch_optional(&state.db)
                .await?
            {
                comp_code = cp_row.get("code");
                if cols.contains("customerProfiles") {
                    let ptype = cp_row.get::<String, _>("profile_type").to_lowercase();
                    payload.insert(
                        "customerProfiles".to_string(),
                        json!([json!({
                            "id": cp_row.get::<String, _>("id"),
                            "type": ptype,
                            "code": comp_code,
                            "name": cp_row.get::<String, _>("name"),
                            "contact": cp_row.get::<String, _>("contact_info"),
                            "address": cp_row.get::<String, _>("address"),
                            "note": cp_row.get::<String, _>("general_note"),
                            "primaryUserId": acc_id,
                        })]),
                    );
                }
            }
        }
        if cols.contains("users") {
            let acc_rows = if role == "R05" || cprof.is_empty() {
                crate::db::query("SELECT * FROM accounts WHERE id = ? LIMIT 1")
                    .bind(acc_id)
                    .fetch_all(&state.db)
                    .await?
            } else {
                crate::db::query(
                    "SELECT * FROM accounts
                     WHERE id = ? OR (customer_profile_id = ? AND role IN ('R03', 'R04', 'R05'))
                     ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
                )
                .bind(acc_id)
                .bind(cprof)
                .fetch_all(&state.db)
                .await?
            };
            let users: Vec<Value> = acc_rows
                .into_iter()
                .map(|r| {
                    let r_role: String = r.get("role");
                    let group = if r_role == "R05" { "spot" } else { "corp" };
                    let bcode = r
                        .get::<Option<String>, _>("branch_id")
                        .and_then(|bid| br_id_to_code.get(&bid).cloned())
                        .unwrap_or_else(|| "HN".to_string());
                    json!({
                        "id": r.get::<String, _>("id"),
                        "cusProfileId": r.get::<Option<String>, _>("customer_profile_id"),
                        "group": group,
                        "role": r_role,
                        "loginId": r.get::<Option<String>, _>("login_id").unwrap_or_default(),
                        "name": r.get::<String, _>("full_name"),
                        "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                        "email": r.get::<String, _>("email"),
                        "branch": bcode,
                        "companyCode": comp_code,
                        "dept_vi": r.get::<String, _>("dept_vi"),
                        "dept_ja": r.get::<String, _>("dept_ja"),
                        "dept_en": r.get::<String, _>("dept_en"),
                        "lang": r.get::<String, _>("ui_lang"),
                        "faceId": r.get::<i64, _>("face_id_enabled") != 0,
                        "status": r.get::<String, _>("status").to_lowercase(),
                    })
                })
                .collect();
            payload.insert("users".to_string(), json!(users));
        }
        if cols.contains("memberRequests") {
            let mr_rows = if matches!(role, "R03" | "R04") && (!cprof.is_empty() || !comp_code.is_empty()) {
                crate::db::query(
                    "SELECT * FROM corporate_member_requests
                     WHERE (? != '' AND customer_profile_id = ?)
                        OR (? != '' AND UPPER(company_code) = UPPER(?))
                     ORDER BY created_at DESC",
                )
                .bind(cprof)
                .bind(cprof)
                .bind(&comp_code)
                .bind(&comp_code)
                .fetch_all(&state.db)
                .await?
            } else {
                Vec::new()
            };
            let member_requests: Vec<Value> = mr_rows
                .into_iter()
                .map(|r| {
                    let d = r.get::<String, _>("dept_vi");
                    json!({
                        "id": r.get::<String, _>("id"),
                        "companyCode": r.get::<String, _>("company_code"),
                        "name": r.get::<String, _>("full_name"),
                        "dept_vi": d,
                        "dept_ja": d,
                        "dept_en": d,
                        "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                        "email": r.get::<String, _>("email"),
                        "createdAt": r.get::<String, _>("created_at"),
                        "status": r.get::<String, _>("status").to_lowercase(),
                    })
                })
                .collect();
            payload.insert("memberRequests".to_string(), json!(member_requests));
        }
    }

    // 8. Chat Rooms & Messages (SQL-scoped strictly to authorized rooms)
    if cols.contains("chatRooms") || cols.contains("chatMessages") {
        let rm_rows = if is_drv {
            crate::db::query(
                "SELECT * FROM chat_rooms
                 WHERE room_type != 'CUS_ADMIN' AND driver_id = ?
                 ORDER BY updated_at DESC, id ASC",
            )
            .bind(did)
            .fetch_all(&state.db)
            .await?
        } else {
            crate::db::query(
                "SELECT r.* FROM chat_rooms r
                 WHERE r.room_type != 'DRV_ADMIN'
                   AND r.customer_account_id = ?
                 ORDER BY r.updated_at DESC, r.id ASC",
            )
            .bind(acc_id)
            .fetch_all(&state.db)
            .await?
        };

        let mut allowed_room_ids = std::collections::HashSet::new();
        let chat_rooms: Vec<Value> = rm_rows
            .into_iter()
            .map(|r| {
                let rid: String = r.get("id");
                allowed_room_ids.insert(rid.clone());
                let bno: String = r.get("booking_no_label");
                let clbl: String = r.get("customer_label");
                let dlbl: String = r.get("driver_label");
                let fallback_title = if !bno.is_empty() && !dlbl.is_empty() {
                    format!("{} · {} & {}", bno, clbl, dlbl)
                } else if !clbl.is_empty() {
                    clbl.clone()
                } else {
                    dlbl.clone()
                };
                let tvi = {
                    let s: String = r.get("title_vi");
                    if s.is_empty() { fallback_title } else { s }
                };
                let tja = {
                    let s: String = r.get("title_ja");
                    if s.is_empty() { tvi.clone() } else { s }
                };
                let ten = {
                    let s: String = r.get("title_en");
                    if s.is_empty() { tvi.clone() } else { s }
                };
                let svi: String = r.get("sub_vi");
                let sja = {
                    let s: String = r.get("sub_ja");
                    if s.is_empty() { svi.clone() } else { s }
                };
                let sen = {
                    let s: String = r.get("sub_en");
                    if s.is_empty() { svi.clone() } else { s }
                };
                json!({
                    "id": rid,
                    "type": r.get::<String, _>("room_type").to_lowercase(),
                    "bookingId": r.get::<Option<String>, _>("booking_id"),
                    "customerAccountId": r.get::<Option<String>, _>("customer_account_id"),
                    "driverId": r.get::<Option<String>, _>("driver_id"),
                    "customerLabel": clbl,
                    "driverLabel": dlbl,
                    "plateNoLabel": r.get::<String, _>("plate_no_label"),
                    "unreadAdmin": r.get::<i64, _>("unread_admin"),
                    "unreadDrv": r.get::<i64, _>("unread_drv"),
                    "unreadCus": r.get::<i64, _>("unread_cus"),
                    "bookingNo": bno,
                    "title_vi": tvi,
                    "title_ja": tja,
                    "title_en": ten,
                    "sub_vi": svi,
                    "sub_ja": sja,
                    "sub_en": sen,
                })
            })
            .collect();
        payload.insert("chatRooms".to_string(), json!(chat_rooms));

        if cols.contains("chatMessages") {
            let cm_rows = if is_drv {
                crate::db::query(
                    "SELECT m.id, m.room_id, m.sender_role, m.sender_name, m.orig_lang, m.orig_text, m.created_at,
                            m.read_by_admin_at, m.read_by_cus_at, m.read_by_drv_at,
                            t_vi.translated_text AS tr_vi,
                            t_ja.translated_text AS tr_ja,
                            t_en.translated_text AS tr_en
                     FROM chat_messages m
                     JOIN chat_rooms r ON r.id = m.room_id
                     LEFT JOIN chat_message_translations t_vi ON t_vi.message_id = m.id AND t_vi.lang = 'vi'
                     LEFT JOIN chat_message_translations t_ja ON t_ja.message_id = m.id AND t_ja.lang = 'ja'
                     LEFT JOIN chat_message_translations t_en ON t_en.message_id = m.id AND t_en.lang = 'en'
                     WHERE r.room_type != 'CUS_ADMIN' AND r.driver_id = ?
                     ORDER BY CASE
                                WHEN m.created_at ~ '^\\d{4}-\\d{2}-\\d{2}T' THEN m.created_at::timestamptz
                                WHEN m.created_at ~ '^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}' THEN (m.created_at || 'Z')::timestamptz
                                ELSE TIMESTAMPTZ '1970-01-01T00:00:00Z'
                              END ASC, m.id ASC",
                )
                .bind(did)
                .fetch_all(&state.db)
                .await?
            } else {
                crate::db::query(
                    "SELECT m.id, m.room_id, m.sender_role, m.sender_name, m.orig_lang, m.orig_text, m.created_at,
                            m.read_by_admin_at, m.read_by_cus_at, m.read_by_drv_at,
                            t_vi.translated_text AS tr_vi,
                            t_ja.translated_text AS tr_ja,
                            t_en.translated_text AS tr_en
                     FROM chat_messages m
                     JOIN chat_rooms r ON r.id = m.room_id
                     LEFT JOIN chat_message_translations t_vi ON t_vi.message_id = m.id AND t_vi.lang = 'vi'
                     LEFT JOIN chat_message_translations t_ja ON t_ja.message_id = m.id AND t_ja.lang = 'ja'
                     LEFT JOIN chat_message_translations t_en ON t_en.message_id = m.id AND t_en.lang = 'en'
                     WHERE r.room_type != 'DRV_ADMIN'
                       AND r.customer_account_id = ?
                     ORDER BY CASE
                                WHEN m.created_at ~ '^\\d{4}-\\d{2}-\\d{2}T' THEN m.created_at::timestamptz
                                WHEN m.created_at ~ '^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}' THEN (m.created_at || 'Z')::timestamptz
                                ELSE TIMESTAMPTZ '1970-01-01T00:00:00Z'
                              END ASC, m.id ASC",
                )
                .bind(acc_id)
                .fetch_all(&state.db)
                .await?
            };

            let fmt_opt_vn = |opt: Option<String>| -> Option<String> {
                opt.map(|ts| crate::routes::chat::format_vn_hhmm(&ts))
            };
            let mut att_map_sync =
                crate::routes::chat::load_room_attachments_map(&state.db, None).await?;

            let mut chat_messages = Vec::with_capacity(cm_rows.len());
            for r in cm_rows {
                let rid: String = r.get("room_id");
                if !allowed_room_ids.contains(&rid) {
                    continue;
                }
                let mid_val: String = r.get("id");
                let att_val = att_map_sync
                    .remove(&mid_val)
                    .and_then(|a| serde_json::to_value(a).ok());
                let olang: String = r.get("orig_lang");
                let otext: String = r.get("orig_text");
                let created_at: String = r.get("created_at");
                let hhmm = crate::routes::chat::format_vn_hhmm(&created_at);
                let tr_vi: Option<String> = r.get("tr_vi");
                let tr_ja: Option<String> = r.get("tr_ja");
                let tr_en: Option<String> = r.get("tr_en");
                let real_olang =
                    crate::domain::translation::detect_source_lang(&otext, &olang).to_string();
                let clean_tr = |opt: Option<String>| -> Option<String> {
                    opt.filter(|s| {
                        !s.trim().is_empty()
                            && !crate::domain::translation::is_placeholder_translation(s)
                    })
                };
                let vi = if real_olang == "vi" {
                    otext.clone()
                } else {
                    clean_tr(tr_vi).unwrap_or_else(|| {
                        state.translator.translate(&otext, &real_olang, "vi")
                    })
                };
                let ja = if real_olang == "ja" {
                    otext.clone()
                } else {
                    clean_tr(tr_ja).unwrap_or_else(|| {
                        state.translator.translate(&otext, &real_olang, "ja")
                    })
                };
                let en = if real_olang == "en" {
                    otext.clone()
                } else {
                    clean_tr(tr_en).unwrap_or_else(|| {
                        state.translator.translate(&otext, &real_olang, "en")
                    })
                };
                chat_messages.push(json!({
                    "id": mid_val,
                    "roomId": rid,
                    "sender": r.get::<String, _>("sender_role").to_lowercase(),
                    "senderName": r.get::<String, _>("sender_name"),
                    "origLang": real_olang,
                    "origText": otext,
                    "createdAt": created_at,
                    "time": hhmm,
                    "vi": vi,
                    "ja": ja,
                    "en": en,
                    "attachment": att_val,
                    "readByAdminTime": fmt_opt_vn(r.try_get::<Option<String>, _>("read_by_admin_at").ok().flatten()),
                    "readByCusTime": fmt_opt_vn(r.try_get::<Option<String>, _>("read_by_cus_at").ok().flatten()),
                    "readByDrvTime": fmt_opt_vn(r.try_get::<Option<String>, _>("read_by_drv_at").ok().flatten()),
                }));
            }
            payload.insert("chatMessages".to_string(), json!(chat_messages));
        }
    }

    // 9. App Notifications (SQL-scoped strictly to caller's role & ID)
    if cols.contains("appNotifications") {
        let notif_rows = if is_drv {
            crate::db::query(
                "SELECT id, target_role, target_account_id, target_customer_profile_id, target_driver_id,
                        notif_kind, severity, booking_id, booking_no,
                        title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, read_at, created_at
                 FROM app_notifications
                 WHERE target_role = 'DRIVER' AND target_driver_id = ?
                 ORDER BY created_at DESC LIMIT 40",
            )
            .bind(did)
            .fetch_all(&state.db)
            .await?
        } else {
            let is_mgr = if role == "R03" { 1_i64 } else { 0_i64 };
            crate::db::query(
                "SELECT id, target_role, target_account_id, target_customer_profile_id, target_driver_id,
                        notif_kind, severity, booking_id, booking_no,
                        title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, read_at, created_at
                 FROM app_notifications
                 WHERE target_role = 'CUSTOMER'
                   AND (
                       target_account_id = ?
                       OR (? != '' AND target_customer_profile_id = ? AND (target_account_id IS NULL OR ? = 1))
                   )
                 ORDER BY created_at DESC LIMIT 40",
            )
            .bind(acc_id)
            .bind(cprof)
            .bind(cprof)
            .bind(is_mgr)
            .fetch_all(&state.db)
            .await?
        };
        let app_notifications: Vec<Value> = notif_rows
            .into_iter()
            .map(|r| {
                let rat: Option<String> = r.try_get("read_at").ok().flatten();
                let rtime_vn = rat.as_deref().map(|ts| {
                    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(ts) {
                        (dt.with_timezone(&chrono::Utc) + chrono::Duration::hours(7))
                            .format("%H:%M")
                            .to_string()
                    } else if ts.len() >= 16 && ts.contains('T') {
                        ts[11..16].to_string()
                    } else {
                        ts.to_string()
                    }
                });
                json!({
                    "id": r.get::<String, _>("id"),
                    "targetRole": r.get::<String, _>("target_role"),
                    "targetAccountId": r.get::<Option<String>, _>("target_account_id"),
                    "targetCustomerProfileId": r.get::<Option<String>, _>("target_customer_profile_id"),
                    "targetDriverId": r.get::<Option<String>, _>("target_driver_id"),
                    "kind": r.get::<String, _>("notif_kind"),
                    "severity": r.get::<String, _>("severity"),
                    "bookingId": r.get::<Option<String>, _>("booking_id"),
                    "bookingNo": r.get::<String, _>("booking_no"),
                    "title_vi": r.get::<String, _>("title_vi"),
                    "title_ja": r.get::<String, _>("title_ja"),
                    "title_en": r.get::<String, _>("title_en"),
                    "body_vi": r.get::<String, _>("body_vi"),
                    "body_ja": r.get::<String, _>("body_ja"),
                    "body_en": r.get::<String, _>("body_en"),
                    "isRead": r.get::<i64, _>("is_read") != 0,
                    "readAt": rat,
                    "readTimeVn": rtime_vn,
                    "createdAt": r.get::<String, _>("created_at"),
                })
            })
            .collect();
        payload.insert("appNotifications".to_string(), json!(app_notifications));
    }

    Ok(Value::Object(payload))
}
