use std::collections::{HashMap, HashSet};
use std::sync::Mutex;
use std::time::{Duration as StdDuration, Instant};

static LAST_BOOTSTRAP_HEAL_AT: Mutex<Option<Instant>> = Mutex::new(None);

use axum::{
    extract::{Path, Query, State},
    http::HeaderMap,
    routing::{delete, get, post, put},
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::Row;
use uuid::Uuid;

use crate::{
    auth_guard::{extract_client_ip, AuthUser},
    domain::validation::{hash_password, normalize_email, normalize_phone},
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    seed::reset_and_reseed,
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/bootstrap", get(get_bootstrap_snapshot))
        .route("/mobile/screen-sync", get(get_mobile_screen_sync))
        .route("/demo/reset", post(post_demo_reset))
        .route("/demo/reset-operational", post(post_demo_reset_operational))
        .route("/validate/unique", post(post_validate_unique))
        .route("/sync/{collection}", put(put_sync_collection))
        .route("/branches/{id}", delete(delete_branch))
        .route("/vehicles/batch-delete", post(batch_delete_vehicles))
        .route("/vehicles/{id}", delete(delete_vehicle))
        .route("/drivers/batch-delete", post(batch_delete_drivers))
        .route("/drivers/{id}", delete(delete_driver))
        .route("/customers/batch-delete", post(batch_delete_customers))
        .route("/customers/{id}", delete(delete_customer))
        .route("/contracts/{id}", delete(delete_contract))
        .route("/accounts/customers/{id}", delete(delete_account))
        .route("/accounts/admins/{id}", delete(delete_account))
}

async fn build_full_snapshot(state: &AppState) -> Result<Value, ApiError> {
    let today_iso = state.active_today_iso().await;
    if !state.is_test_schema {
        let should_heal = LAST_BOOTSTRAP_HEAL_AT
            .lock()
            .ok()
            .map(|mut guard| {
                let expired = guard
                    .map(|t| t.elapsed() >= StdDuration::from_secs(120))
                    .unwrap_or(true);
                if expired {
                    *guard = Some(Instant::now());
                }
                expired
            })
            .unwrap_or(false);
        if should_heal {
            let _ = crate::routes::calendar::heal_unlinked_calendar_schedules(&state.db, &today_iso, true).await;
        }
    }

    // Wave 1: Execute core master & child relation queries concurrently (ZERO N+1 loops!)
    let (
        branch_rows,
        cprof_rows,
        acc_rows,
        veh_rows,
        maint_rows,
        drv_rows,
        leave_rows,
        ct_rows,
        assigned_rows,
    ) = tokio::try_join!(
        crate::db::query(
            "SELECT * FROM branches ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT * FROM customer_profiles ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT * FROM accounts WHERE role IN ('R01', 'R03', 'R04', 'R05') ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT * FROM vehicles ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT id, vehicle_id, maint_type, from_date, to_date, note
             FROM vehicle_maintenance_periods ORDER BY from_date ASC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT d.*, a.full_name, a.phone, a.email, a.ui_lang, a.face_id_enabled
             FROM driver_profiles d
             JOIN accounts a ON a.id = d.account_id
             ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT id, driver_id, from_date, to_date, session, leave_type, note
             FROM driver_leave_periods ORDER BY from_date ASC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT ct.*, c.code AS company_code, c.driver_notes_vi, c.driver_notes_ja, c.driver_notes_en,
                    ap.full_name AS approver_name
             FROM contracts ct
             JOIN customer_profiles c ON c.id = ct.customer_profile_id
             LEFT JOIN accounts ap ON ap.id = ct.approver_account_id
             ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC",
        )
        .fetch_all(&state.db),
        crate::db::query("SELECT contract_id, account_id FROM contract_assigned_accounts")
            .fetch_all(&state.db),
    )?;

    // Wave 2: Execute transactional & realtime collections concurrently
    let (
        bk_rows,
        moff_rows,
        mr_rows,
        ml_rows,
        rm_rows,
        cm_rows,
        sr_rows,
        notif_read_ids,
        app_notif_rows,
    ) = tokio::try_join!(
        crate::db::query(
            "SELECT b.*,
                    COALESCE(NULLIF(b.guest_phone, ''), NULLIF(a_req.phone, ''), NULLIF(cp_req.phone, ''), '') AS resolved_passenger_phone,
                    COALESCE(NULLIF(a_req.ui_lang, ''), NULLIF(b.guest_lang, ''), 'vi') AS resolved_passenger_lang,
                    COALESCE(a_req.dept_vi, '') AS dept_name,
                    COALESCE(ct.daily_km_limit, 100) AS ct_limit_km,
                    COALESCE(cbt.overtime_hourly_rate_vnd, 94000) AS ct_ot_rate_vnd
             FROM bookings b
             LEFT JOIN contracts ct ON ct.id = b.contract_id
             LEFT JOIN contract_billing_terms cbt ON cbt.contract_id = b.contract_id
             LEFT JOIN accounts a_req ON a_req.id = b.requester_account_id
             LEFT JOIN customer_profiles cp_req ON cp_req.id = COALESCE(b.customer_profile_id, ct.customer_profile_id)
             WHERE (b.status != 'CANCELLED' OR b.start_date >= TO_CHAR((CURRENT_DATE - INTERVAL '30 days'), 'YYYY-MM-DD'))
             ORDER BY
               CASE
                 WHEN ? BETWEEN b.start_date AND b.end_date THEN 0
                 WHEN b.start_date > ? THEN 1
                 ELSE 2
               END ASC,
               CASE WHEN b.start_date > ? THEN b.start_date END ASC,
               b.start_date DESC,
               b.start_time ASC,
               REPLACE(b.created_at, 'T', ' ') DESC,
               LENGTH(b.id) DESC,
               b.id DESC",
        )
        .bind(&today_iso)
        .bind(&today_iso)
        .bind(&today_iso)
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT m.*, ct.customer_profile_id AS ct_cprof, COALESCE(c.name, 'Monthly Client') AS cus_name
             FROM monthly_off_schedules m
             LEFT JOIN contracts ct ON ct.id = m.contract_id
             LEFT JOIN customer_profiles c ON c.id = ct.customer_profile_id
             ORDER BY REPLACE(m.created_at, 'T', ' ') DESC, m.off_date DESC",
        )
        .fetch_all(&state.db),
        crate::db::query("SELECT * FROM corporate_member_requests ORDER BY created_at DESC")
            .fetch_all(&state.db),
        crate::db::query(
            "SELECT * FROM daily_mileage_settlements
             ORDER BY CASE WHEN service_date = ? THEN 0 ELSE 1 END ASC, service_date DESC",
        )
        .bind(&today_iso)
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT * FROM chat_rooms ORDER BY REPLACE(updated_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT sub.id, sub.room_id, sub.sender_role, sub.sender_name, sub.orig_lang, sub.orig_text, sub.created_at,
                    sub.read_by_admin_at, sub.read_by_cus_at, sub.read_by_drv_at,
                    t_vi.translated_text AS tr_vi,
                    t_ja.translated_text AS tr_ja,
                    t_en.translated_text AS tr_en
             FROM (
                 SELECT m.id, m.room_id, m.sender_role, m.sender_name, m.orig_lang, m.orig_text, m.created_at,
                        m.read_by_admin_at, m.read_by_cus_at, m.read_by_drv_at,
                        ROW_NUMBER() OVER (PARTITION BY m.room_id ORDER BY m.created_at DESC, m.id DESC) AS rn
                 FROM chat_messages m
             ) sub
             LEFT JOIN chat_message_translations t_vi ON t_vi.message_id = sub.id AND t_vi.lang = 'vi'
             LEFT JOIN chat_message_translations t_ja ON t_ja.message_id = sub.id AND t_ja.lang = 'ja'
             LEFT JOIN chat_message_translations t_en ON t_en.message_id = sub.id AND t_en.lang = 'en'
             WHERE sub.rn <= 60
             ORDER BY sub.created_at ASC, sub.id ASC",
        )
        .fetch_all(&state.db),
        crate::db::query("SELECT * FROM sub_reminders ORDER BY created_at DESC")
            .fetch_all(&state.db),
        crate::db::query_scalar::<_, String>(
            "SELECT COALESCE(ref_key, id) FROM web_notifications WHERE is_read = 1",
        )
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT id, target_role, target_account_id, target_customer_profile_id, target_driver_id,
                    notif_kind, severity, booking_id, booking_no,
                    title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, read_at, created_at
             FROM app_notifications
             ORDER BY created_at DESC LIMIT 120",
        )
        .fetch_all(&state.db),
    )?;

    // 1. Branches
    let mut br_id_to_code: HashMap<String, String> = HashMap::new();
    let mut branches = Vec::with_capacity(branch_rows.len());
    for r in branch_rows {
        let id: String = r.get("id");
        let code: String = r.get("code");
        br_id_to_code.insert(id.clone(), code.clone());
        branches.push(json!({
            "id": id,
            "code": code,
            "name_vi": r.get::<String, _>("name_vi"),
            "name_ja": r.get::<String, _>("name_ja"),
            "name_en": r.get::<String, _>("name_en"),
            "region_vi": r.get::<String, _>("region_vi"),
            "region_ja": r.get::<String, _>("region_ja"),
            "region_en": r.get::<String, _>("region_en"),
            "address": r.get::<String, _>("address"),
            "manager": r.get::<String, _>("manager_name"),
            "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
            "status": r.get::<String, _>("status").to_lowercase(),
        }));
    }

    // Build primary_uid lookup map from accounts in O(1) memory (zero N+1 queries)
    let mut primary_uid_by_cprof: HashMap<String, String> = HashMap::new();
    for r in &acc_rows {
        if let Some(cpid) = r.get::<Option<String>, _>("customer_profile_id") {
            primary_uid_by_cprof
                .entry(cpid)
                .or_insert_with(|| r.get::<String, _>("id"));
        }
    }

    // 2. Customer Profiles
    let mut cprof_id_to_code: HashMap<String, String> = HashMap::new();
    let mut customer_profiles = Vec::with_capacity(cprof_rows.len());
    for r in cprof_rows {
        let id: String = r.get("id");
        let code: String = r.get("code");
        let ptype = r.get::<String, _>("profile_type").to_lowercase();
        cprof_id_to_code.insert(id.clone(), code.clone());
        let primary_uid = if ptype == "individual" {
            primary_uid_by_cprof.get(&id).cloned()
        } else {
            None
        };
        customer_profiles.push(json!({
            "id": id,
            "type": ptype,
            "code": code,
            "name": r.get::<String, _>("name"),
            "contact": r.get::<String, _>("contact_info"),
            "address": r.get::<String, _>("address"),
            "note": r.get::<String, _>("general_note"),
            "primaryUserId": primary_uid,
            "status": "active",
            "driverNotes_vi": r.get::<String, _>("driver_notes_vi"),
            "driverNotes_ja": r.get::<String, _>("driver_notes_ja"),
            "driverNotes_en": r.get::<String, _>("driver_notes_en"),
        }));
    }

    // 3. Vehicles + Batched Maintenance Periods
    let mut maint_by_vid: HashMap<String, Vec<(String, String, &'static str, Value)>> =
        HashMap::new();
    for m in maint_rows {
        let vid: String = m.get("vehicle_id");
        let raw_t: String = m.get("maint_type");
        let cap_t = match raw_t.as_str() {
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
            .push((fd, td, cap_t, obj));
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
                    active_maint = cap_t.to_string();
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

    // Track first active today vehicle per driver from bookings (for pool drivers whose default_vehicle_id is empty)
    let mut today_bk_veh_by_drv: HashMap<String, String> = HashMap::new();
    for r in &bk_rows {
        let st = r.get::<String, _>("status");
        if st == "CONFIRMED" || st == "SUB_ASSIGNED" {
            let sd: String = r.get("start_date");
            let ed: String = r.get("end_date");
            if today_iso >= sd && today_iso <= ed {
                if let (Some(did), Some(vid)) = (
                    r.get::<Option<String>, _>("driver_id").filter(|s| !s.is_empty()),
                    r.get::<Option<String>, _>("vehicle_id").filter(|s| !s.is_empty()),
                ) {
                    today_bk_veh_by_drv.entry(did).or_insert(vid);
                }
            }
        }
    }

    // 4. Drivers + Batched Leave Periods
    let mut leaves_by_drv: HashMap<String, Vec<Value>> = HashMap::new();
    for lv in leave_rows {
        let did: String = lv.get("driver_id");
        leaves_by_drv.entry(did).or_default().push(json!({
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
        let did: String = r.get("id");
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
        let leaves = leaves_by_drv.remove(&did).unwrap_or_default();
        let def_veh = r
            .get::<Option<String>, _>("default_vehicle_id")
            .unwrap_or_default();
        let today_veh = r
            .get::<Option<String>, _>("today_vehicle_id")
            .filter(|s| !s.is_empty())
            .or_else(|| today_bk_veh_by_drv.get(&did).cloned())
            .unwrap_or_else(|| def_veh.clone());

        drivers.push(json!({
            "id": did,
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
            "leaves": leaves,
            "exp_vi": r.get::<String, _>("exp_vi"),
            "exp_ja": r.get::<String, _>("exp_ja"),
            "exp_en": r.get::<String, _>("exp_en"),
        }));
    }

    // 5. Users (R01, R03, R04, R05)
    let mut users = Vec::with_capacity(acc_rows.len());
    for r in acc_rows {
        let role: String = r.get("role");
        let group = match role.as_str() {
            "R01" => "staff",
            "R05" => "spot",
            _ => "corp",
        };
        let bcode = r
            .get::<Option<String>, _>("branch_id")
            .and_then(|bid| br_id_to_code.get(&bid).cloned())
            .unwrap_or_else(|| "HN".to_string());
        let comp_code = r
            .get::<Option<String>, _>("customer_profile_id")
            .and_then(|cid| cprof_id_to_code.get(&cid).cloned())
            .unwrap_or_default();

        users.push(json!({
            "id": r.get::<String, _>("id"),
            "cusProfileId": r.get::<Option<String>, _>("customer_profile_id"),
            "group": group,
            "role": role,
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
        }));
    }

    // 6. Contracts (`customers` key in NoriDatabase / `contracts` in Flutter)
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

    // 7. Bookings (O(1) Monthly-Off lookup from preloaded moff_rows)
    let mut moff_veh_dates: HashSet<(String, String)> = HashSet::with_capacity(moff_rows.len());
    for mo in &moff_rows {
        let vid: String = mo.get("vehicle_id");
        let od: String = mo.get("off_date");
        if !vid.is_empty() && !od.is_empty() {
            moff_veh_dates.insert((vid, od));
        }
    }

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
            crate::routes::dispatch::resolve_or_generate_multi_stop_maps_url(None, &route_vi_val)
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
            "monthlyOff": rtype == "fixed" && r.get::<Option<String>, _>("vehicle_id").is_some_and(|vid| {
                moff_veh_dates.contains(&(vid, r.get::<String, _>("start_date")))
            }),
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

    // 8. Monthly Off Pool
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

    // 9. Member Requests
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

    // 10. Mileage Logs (prioritize TODAY first, then newest service_date)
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

    // 11. Chat Rooms & Chat Messages
    let chat_rooms: Vec<Value> = rm_rows
        .into_iter()
        .map(|r| {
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
                if s.is_empty() { fallback_title.clone() } else { s }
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
                "id": r.get::<String, _>("id"),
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

    let mut att_map_boot =
        crate::routes::chat::load_room_attachments_map(&state.db, None).await?;
    let mut chat_messages = Vec::with_capacity(cm_rows.len());
    for r in cm_rows {
        let mid: String = r.get("id");
        let att_val = att_map_boot
            .remove(&mid)
            .and_then(|a| serde_json::to_value(a).ok());
        let olang: String = r.get("orig_lang");
        let otext: String = r.get("orig_text");
        let created_at: String = r.get("created_at");
        let hhmm = crate::routes::chat::format_vn_hhmm(&created_at);

        let tr_vi: Option<String> = r.get("tr_vi");
        let tr_ja: Option<String> = r.get("tr_ja");
        let tr_en: Option<String> = r.get("tr_en");
        let real_olang = crate::domain::translation::detect_source_lang(&otext, &olang).to_string();
        let clean_tr = |opt: Option<String>| -> Option<String> {
            opt.filter(|s| !s.trim().is_empty() && !crate::domain::translation::is_placeholder_translation(s))
        };

        let vi = if real_olang == "vi" {
            otext.clone()
        } else {
            clean_tr(tr_vi).unwrap_or_else(|| state.translator.translate(&otext, &real_olang, "vi"))
        };
        let ja = if real_olang == "ja" {
            otext.clone()
        } else {
            clean_tr(tr_ja).unwrap_or_else(|| state.translator.translate(&otext, &real_olang, "ja"))
        };
        let en = if real_olang == "en" {
            otext.clone()
        } else {
            clean_tr(tr_en).unwrap_or_else(|| state.translator.translate(&otext, &real_olang, "en"))
        };

        let fmt_opt_vn = |opt: Option<String>| -> Option<String> {
            opt.map(|ts| crate::routes::chat::format_vn_hhmm(&ts))
        };
        let r_adm = fmt_opt_vn(r.try_get::<Option<String>, _>("read_by_admin_at").ok().flatten());
        let r_cus = fmt_opt_vn(r.try_get::<Option<String>, _>("read_by_cus_at").ok().flatten());
        let r_drv = fmt_opt_vn(r.try_get::<Option<String>, _>("read_by_drv_at").ok().flatten());

        chat_messages.push(json!({
            "id": mid,
            "roomId": r.get::<String, _>("room_id"),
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
            "readByAdminTime": r_adm,
            "readByCusTime": r_cus,
            "readByDrvTime": r_drv,
        }));
    }

    // 12. Sub Reminders & Read Notifications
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

    let app_notifications: Vec<Value> = app_notif_rows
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

    Ok(json!({
        "today": today_iso,
        "branches": branches,
        "profiles": {
            "cus": { "name": "Tanaka Kenji", "role": "R04", "email": "tanaka@sakura-vn.co.jp", "phone": "0901234567", "lang": "ja", "faceId": true },
            "mgr": { "name": "Phạm Thu Hà", "role": "R03", "email": "ha.pham@sakura-vn.co.jp", "phone": "0908889999", "lang": "vi", "faceId": true },
            "drv": { "name": "Nguyễn Văn Hùng", "role": "R02", "email": "hung.driver@nori-car.vn", "phone": "0912345678", "lang": "vi", "faceId": true },
            "web": { "name": "Lê Hải Nam", "role": "R01", "email": "admin@nori-car.vn", "staffId": "ADMIN-01", "lang": "vi", "faceId": false }
        },
        "vehicles": vehicles,
        "drivers": drivers,
        "customerProfiles": customer_profiles,
        "users": users,
        "customers": contracts,
        "contracts": contracts,
        "bookings": bookings,
        "monthlyOffPool": monthly_off_pool,
        "memberRequests": member_requests,
        "mileageLogs": mileage_logs,
        "chatRooms": chat_rooms,
        "chatMessages": chat_messages,
        "notifReadIds": notif_read_ids,
        "appNotifications": app_notifications,
        "subReminders": sub_reminders,
    }))
}

fn filter_snapshot_for_claims(mut snap: Value, claims: &crate::auth_guard::Claims) -> Value {
    if claims.role == "R01" {
        return snap;
    }
    let Some(obj) = snap.as_object_mut() else {
        return snap;
    };

    if claims.role == "R02" {
        let did = claims.driver_id.as_deref().unwrap_or("");
        let mut allowed_vehicles = std::collections::HashSet::new();
        let mut allowed_contracts = std::collections::HashSet::new();
        let mut allowed_cus_profiles = std::collections::HashSet::new();

        // 1. Strictly retain ONLY the logged-in driver's own profile
        if let Some(arr) = obj.get_mut("drivers").and_then(Value::as_array_mut) {
            arr.retain(|d| {
                let keep = !did.is_empty() && d["id"].as_str() == Some(did);
                if keep {
                    if let Some(dv) = d["defaultVeh"].as_str().filter(|s| !s.is_empty()) {
                        allowed_vehicles.insert(dv.to_string());
                    }
                    if let Some(tv) = d["todayVeh"].as_str().filter(|s| !s.is_empty()) {
                        allowed_vehicles.insert(tv.to_string());
                    }
                }
                keep
            });
        }

        // 2. Strictly retain ONLY bookings assigned to this driver
        if let Some(arr) = obj.get_mut("bookings").and_then(Value::as_array_mut) {
            arr.retain(|b| {
                let keep = !did.is_empty() && b["driverId"].as_str() == Some(did);
                if keep {
                    if let Some(vid) = b["vehicleId"].as_str().filter(|s| !s.is_empty()) {
                        allowed_vehicles.insert(vid.to_string());
                    }
                    if let Some(cid) = b["cusId"].as_str().filter(|s| !s.is_empty()) {
                        allowed_contracts.insert(cid.to_string());
                    }
                    if let Some(cpid) = b["cusProfileId"].as_str().filter(|s| !s.is_empty()) {
                        allowed_cus_profiles.insert(cpid.to_string());
                    }
                }
                keep
            });
        }

        // 3. Strictly retain ONLY mileage logs belonging to this driver
        if let Some(arr) = obj.get_mut("mileageLogs").and_then(Value::as_array_mut) {
            arr.retain(|m| {
                let keep = !did.is_empty() && m["driverId"].as_str() == Some(did);
                if keep {
                    if let Some(vid) = m["vehicleId"].as_str().filter(|s| !s.is_empty()) {
                        allowed_vehicles.insert(vid.to_string());
                    }
                    if let Some(cid) = m["cusId"].as_str().filter(|s| !s.is_empty()) {
                        allowed_contracts.insert(cid.to_string());
                    }
                    if let Some(cpid) = m["cusProfileId"].as_str().filter(|s| !s.is_empty()) {
                        allowed_cus_profiles.insert(cpid.to_string());
                    }
                }
                keep
            });
        }

        // 4. Retain ONLY contracts & customer profiles served by this driver
        for key in ["contracts", "customers"] {
            if let Some(arr) = obj.get_mut(key).and_then(Value::as_array_mut) {
                arr.retain(|ct| {
                    let cid = ct["id"].as_str().unwrap_or("");
                    let paired = !did.is_empty() && ct["pairDriver"].as_str() == Some(did);
                    let keep = paired || allowed_contracts.contains(cid);
                    if keep {
                        if let Some(pv) = ct["pairVehicle"].as_str().filter(|s| !s.is_empty()) {
                            allowed_vehicles.insert(pv.to_string());
                        }
                        if let Some(cpid) = ct["cusProfileId"].as_str().filter(|s| !s.is_empty()) {
                            allowed_cus_profiles.insert(cpid.to_string());
                        }
                    }
                    keep
                });
            }
        }
        if let Some(arr) = obj.get_mut("customerProfiles").and_then(Value::as_array_mut) {
            arr.retain(|cp| {
                cp["id"]
                    .as_str()
                    .map(|id| allowed_cus_profiles.contains(id))
                    .unwrap_or(false)
            });
        }

        // 5. Retain ONLY vehicles assigned to / driven by this driver
        if let Some(arr) = obj.get_mut("vehicles").and_then(Value::as_array_mut) {
            arr.retain(|v| {
                v["id"]
                    .as_str()
                    .map(|vid| allowed_vehicles.contains(vid))
                    .unwrap_or(false)
            });
        }

        // 6. Retain ONLY monthly-off schedules relevant to this driver/vehicle
        if let Some(arr) = obj.get_mut("monthlyOffPool").and_then(Value::as_array_mut) {
            arr.retain(|mo| {
                (!did.is_empty() && mo["driverId"].as_str() == Some(did))
                    || mo["vehicleId"]
                        .as_str()
                        .map(|vid| allowed_vehicles.contains(vid))
                        .unwrap_or(false)
            });
        }

        // 7. Strictly retain ONLY chat rooms & messages for this driver
        let mut allowed_rooms = std::collections::HashSet::new();
        if let Some(arr) = obj.get_mut("chatRooms").and_then(Value::as_array_mut) {
            arr.retain(|r| {
                let keep = !did.is_empty()
                    && r["type"].as_str() != Some("cus_admin")
                    && r["driverId"].as_str() == Some(did);
                if keep {
                    if let Some(id) = r["id"].as_str() {
                        allowed_rooms.insert(id.to_string());
                    }
                }
                keep
            });
        }
        if let Some(arr) = obj.get_mut("chatMessages").and_then(Value::as_array_mut) {
            arr.retain(|m| {
                m["roomId"]
                    .as_str()
                    .map(|rid| allowed_rooms.contains(rid))
                    .unwrap_or(false)
            });
        }

        // 8. Clear all non-driver collections & demo cross-account profile map
        obj.insert("users".to_string(), json!([]));
        obj.insert("memberRequests".to_string(), json!([]));
        obj.insert("subReminders".to_string(), json!([]));
        obj.insert("notifReadIds".to_string(), json!([]));
        obj.insert("profiles".to_string(), json!({}));

        if let Some(arr) = obj.get_mut("appNotifications").and_then(Value::as_array_mut) {
            arr.retain(|n| {
                !did.is_empty()
                    && n["targetRole"].as_str() == Some("DRIVER")
                    && n["targetDriverId"].as_str() == Some(did)
            });
        }
        return snap;
    }

    // Customer roles: R03, R04, R05 — isolate strictly to own customer_profile_id / account_id
    let cprof = claims.customer_profile_id.as_deref().unwrap_or("");
    let acc_id = claims.sub.as_str();
    let mut own_comp_code = String::new();
    if let Some(arr) = obj.get_mut("customerProfiles").and_then(Value::as_array_mut) {
        arr.retain(|cp| {
            let keep = !cprof.is_empty() && cp["id"].as_str() == Some(cprof);
            if keep {
                own_comp_code = cp["code"].as_str().unwrap_or("").to_string();
            }
            keep
        });
    }
    let mut curr_acc_name_low = String::new();
    let mut other_colleague_names = std::collections::HashSet::new();
    if let Some(arr) = obj.get_mut("users").and_then(Value::as_array_mut) {
        arr.retain(|u| {
            let uid = u["id"].as_str().unwrap_or("");
            let uname_low = u["name"].as_str().unwrap_or("").trim().to_lowercase();
            if uid == acc_id {
                curr_acc_name_low = uname_low;
                return true;
            }
            let same_corp = claims.role != "R05"
                && !cprof.is_empty()
                && u["cusProfileId"].as_str() == Some(cprof);
            if same_corp && !uname_low.is_empty() {
                other_colleague_names.insert(uname_low);
            }
            same_corp
        });
    }
    let mut own_contract_ids = std::collections::HashSet::new();
    let mut personal_assigned_contract_ids = std::collections::HashSet::new();
    for key in ["contracts", "customers"] {
        if let Some(arr) = obj.get_mut(key).and_then(Value::as_array_mut) {
            arr.retain(|ct| {
                let keep = !cprof.is_empty() && ct["cusProfileId"].as_str() == Some(cprof);
                if keep {
                    if let Some(cid) = ct["id"].as_str() {
                        own_contract_ids.insert(cid.to_string());
                        let explicitly_assigned = ct["assignedUserIds"]
                            .as_array()
                            .map(|ids| ids.iter().any(|x| x.as_str() == Some(acc_id)))
                            .unwrap_or(false);
                        if explicitly_assigned {
                            personal_assigned_contract_ids.insert(cid.to_string());
                        }
                    }
                }
                keep
            });
        }
    }
    // Strict per-account schedule privacy within the same company:
    // - Operational trips belong ONLY to `acc_id` (and must not carry another colleague's registered name).
    // - Corporate Manager (`R03`) additionally receives `pending_corp` requests of their company strictly for Tab Duyệt.
    let mut own_booking_ids = std::collections::HashSet::new();
    if let Some(arr) = obj.get_mut("bookings").and_then(Value::as_array_mut) {
        arr.retain(|b| {
            let b_user = b["userId"].as_str().unwrap_or("").trim();
            let b_ct = b["cusId"].as_str().unwrap_or("").trim();
            let b_pax_low = b["passenger"].as_str().unwrap_or("").trim().to_lowercase();
            let is_other_colleague = !b_pax_low.is_empty() && other_colleague_names.contains(&b_pax_low);

            let is_own_personal = if !b_user.is_empty() {
                b_user == acc_id && !is_other_colleague
            } else {
                !b_ct.is_empty()
                    && personal_assigned_contract_ids.contains(b_ct)
                    && !is_other_colleague
                    && (b_pax_low.is_empty()
                        || (!curr_acc_name_low.is_empty() && b_pax_low.contains(&curr_acc_name_low)))
            };
            if is_own_personal {
                if let Some(bid) = b["id"].as_str() {
                    own_booking_ids.insert(bid.to_string());
                }
                return true;
            }
            let is_r03_approval_item = claims.role == "R03"
                && b["status"].as_str() == Some("pending_corp")
                && !cprof.is_empty()
                && (b["cusProfileId"].as_str() == Some(cprof)
                    || (!b_ct.is_empty() && own_contract_ids.contains(b_ct)));
            is_r03_approval_item
        });
    }
    if let Some(arr) = obj.get_mut("mileageLogs").and_then(Value::as_array_mut) {
        arr.retain(|m| {
            if claims.role == "R03" || claims.role == "R05" {
                (!cprof.is_empty() && m["cusProfileId"].as_str() == Some(cprof))
                    || m["cusId"]
                        .as_str()
                        .map(|cid| !cid.is_empty() && own_contract_ids.contains(cid))
                        .unwrap_or(false)
            } else {
                // Corporate staff R04 ONLY receives settlement logs of contracts personally assigned to them
                m["cusId"]
                    .as_str()
                    .map(|cid| !cid.is_empty() && personal_assigned_contract_ids.contains(cid))
                    .unwrap_or(false)
            }
        });
    }
    if let Some(arr) = obj.get_mut("monthlyOffPool").and_then(Value::as_array_mut) {
        arr.retain(|mo| {
            (!cprof.is_empty() && mo["cusProfileId"].as_str() == Some(cprof))
                || mo["contractId"]
                    .as_str()
                    .map(|cid| own_contract_ids.contains(cid))
                    .unwrap_or(false)
        });
    }
    if claims.role == "R05" || own_comp_code.is_empty() {
        obj.insert("memberRequests".to_string(), json!([]));
    } else if let Some(arr) = obj.get_mut("memberRequests").and_then(Value::as_array_mut) {
        arr.retain(|mr| {
            mr["companyCode"]
                .as_str()
                .map(|cc| cc.eq_ignore_ascii_case(&own_comp_code))
                .unwrap_or(false)
        });
    }

    let mut allowed_rooms = std::collections::HashSet::new();
    if let Some(arr) = obj.get_mut("chatRooms").and_then(Value::as_array_mut) {
        arr.retain(|r| {
            if r["type"].as_str() == Some("drv_admin") {
                return false;
            }
            let direct = r["customerAccountId"].as_str() == Some(acc_id);
            let via_bk = r["bookingId"]
                .as_str()
                .map(|bid| own_booking_ids.contains(bid))
                .unwrap_or(false);
            let keep = direct || via_bk;
            if keep {
                if let Some(rid) = r["id"].as_str() {
                    allowed_rooms.insert(rid.to_string());
                }
            }
            keep
        });
    }
    if let Some(arr) = obj.get_mut("chatMessages").and_then(Value::as_array_mut) {
        arr.retain(|m| {
            m["roomId"]
                .as_str()
                .map(|rid| allowed_rooms.contains(rid))
                .unwrap_or(false)
        });
    }
    if let Some(arr) = obj.get_mut("appNotifications").and_then(Value::as_array_mut) {
        let is_mgr = claims.role == "R03";
        arr.retain(|n| {
            if n["targetRole"].as_str() != Some("CUSTOMER") {
                return false;
            }
            if n["targetAccountId"].as_str() == Some(acc_id) {
                return true;
            }
            !cprof.is_empty()
                && n["targetCustomerProfileId"].as_str() == Some(cprof)
                && (n["targetAccountId"].is_null() || is_mgr)
        });
    }
    snap
}

/// GET /api/v1/bootstrap — Unified live relational snapshot (Authenticated & tenant-scoped by role)
async fn get_bootstrap_snapshot(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    if auth.0.role == "R02" {
        let drv_snap = build_mobile_screen_sync_payload(
            &state,
            &auth.0,
            MobileScreenSyncQuery {
                screen: Some("drv_all".to_string()),
                collection: None,
            },
        )
        .await?;
        return Ok(api_ok(drv_snap));
    }
    crate::routes::chat::ensure_role_default_chat_rooms(&state.db, &auth.0).await?;
    let snap = build_full_snapshot(&state).await?;
    Ok(api_ok(filter_snapshot_for_claims(snap, &auth.0)))
}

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
async fn get_mobile_screen_sync(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MobileScreenSyncQuery>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    let val = build_mobile_screen_sync_payload(&state, &auth.0, q).await?;
    Ok(api_ok(val))
}

async fn build_mobile_screen_sync_payload(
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

/// POST /api/v1/demo/reset — Resets & reseeds relational DB (Strictly R01 Admin only)
async fn post_demo_reset(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    if std::env::var("NORI_DISABLE_DEMO_RESET")
        .map(|v| v.eq_ignore_ascii_case("true") || v == "1")
        .unwrap_or(false)
    {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    let today_iso = state.today_iso();
    if !state.is_test_schema {
        let _ = crate::seed_operational::reset_operational_keep_masters_and_seed(&state, &today_iso).await?;
        let snap = build_full_snapshot(&state).await?;
        return Ok(api_ok(snap));
    }
    let _ = crate::db::query("DELETE FROM app_notifications")
        .execute(&state.db)
        .await;
    reset_and_reseed(&state.db).await?;
    state.invalidate_fixed_months_cache();
    crate::routes::operations::invalidate_operations_cache();
    crate::routes::billing_reports_views::invalidate_billing_seed_cache();
    if state.is_live_today_mode() {
        let _ = crate::seed_extended::ensure_live_today_operational_data(&state.db, &today_iso).await;
    }
    let _ = crate::routes::contracts::ensure_fixed_contracts_rolling_2m(&state, &today_iso).await;
    let _ = state.ws_tx.send(WsEvent::DatabaseReset {
        today: today_iso,
    });
    let snap = build_full_snapshot(&state).await?;
    Ok(api_ok(snap))
}

/// POST /api/v1/demo/reset-operational — Resets ONLY operational/transactional tables while preserving
/// Master accounts, customer profiles, driver profiles, and vehicles, then seeds clean operational data.
async fn post_demo_reset_operational(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    if std::env::var("NORI_DISABLE_DEMO_RESET")
        .map(|v| v.eq_ignore_ascii_case("true") || v == "1")
        .unwrap_or(false)
    {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    let today_iso = state.today_iso();
    let summary =
        crate::seed_operational::reset_operational_keep_masters_and_seed(&state, &today_iso)
            .await?;
    Ok(api_ok_msg("MSG-COM-S01", summary))
}

#[derive(Deserialize)]
pub struct ValidateUniqueReq {
    pub login_id: Option<String>,
    pub phone: Option<String>,
    pub email: Option<String>,
    pub plate_no: Option<String>,
    pub gps_device_id: Option<String>,
    pub branch_code: Option<String>,
    pub company_code: Option<String>,
    pub exclude_account_id: Option<String>,
    pub exclude_driver_id: Option<String>,
    pub exclude_vehicle_id: Option<String>,
    pub exclude_branch_id: Option<String>,
}

/// POST /api/v1/validate/unique — Real-time live SQL uniqueness & foreign-code validator for forms
async fn post_validate_unique(
    State(state): State<AppState>,
    headers: HeaderMap,
    Json(req): Json<ValidateUniqueReq>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    let client_ip = extract_client_ip(&headers);
    let rate_key = format!("val_uniq:{}", client_ip);
    if !state
        .rate_limiter
        .check_and_increment(&rate_key, 120, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-COM-E01",
            "Too many validation requests. Please wait 60 seconds.",
        ));
    }

    let mut errors: HashMap<&'static str, &'static str> = HashMap::new();

    // Resolve exclude_account_id if exclude_driver_id was passed
    let mut excl_acc = req.exclude_account_id.unwrap_or_default();
    if excl_acc.is_empty() {
        if let Some(ref did) = req.exclude_driver_id {
            if !did.is_empty() {
                excl_acc = crate::db::query_scalar("SELECT account_id FROM driver_profiles WHERE id = ?")
                    .bind(did)
                    .fetch_optional(&state.db)
                    .await?
                    .unwrap_or_default();
            }
        }
    }

    if let Some(ref lid) = req.login_id {
        let clean = lid.trim();
        if !clean.is_empty() {
            let hit: Option<String> = crate::db::query_scalar(
                "SELECT id FROM accounts WHERE UPPER(login_id) = UPPER(?) AND id != ? LIMIT 1",
            )
            .bind(clean)
            .bind(&excl_acc)
            .fetch_optional(&state.db)
            .await?;
            if hit.is_some() {
                errors.insert("login_id", "MSG-WEB-E07");
            }
        }
    }

    if let Some(ref ph) = req.phone {
        if !ph.trim().is_empty() {
            match normalize_phone(ph) {
                Ok(np) => {
                    let bidx = crate::domain::crypto_vault::phone_blind_index(&np);
                    let hit: Option<String> = crate::db::query_scalar(
                        "SELECT id FROM accounts WHERE ((? != '' AND phone_bidx = ?) OR phone = ?) AND id != ? LIMIT 1",
                    )
                    .bind(&bidx)
                    .bind(&bidx)
                    .bind(&np)
                    .bind(&excl_acc)
                    .fetch_optional(&state.db)
                    .await?;
                    if hit.is_some() {
                        errors.insert("phone", "MSG-WEB-E04");
                    }
                }
                Err(_) => {
                    errors.insert("phone", "MSG-COM-E04");
                }
            }
        }
    }

    if let Some(ref em) = req.email {
        if !em.trim().is_empty() {
            match normalize_email(em) {
                Ok(ne) => {
                    let hit: Option<String> = crate::db::query_scalar(
                        "SELECT id FROM accounts WHERE LOWER(email) = LOWER(?) AND id != ? LIMIT 1",
                    )
                    .bind(&ne)
                    .bind(&excl_acc)
                    .fetch_optional(&state.db)
                    .await?;
                    if hit.is_some() {
                        errors.insert("email", "MSG-WEB-E06");
                    }
                }
                Err(_) => {
                    errors.insert("email", "MSG-COM-E03");
                }
            }
        }
    }

    let excl_veh = req.exclude_vehicle_id.unwrap_or_default();

    if let Some(ref plate) = req.plate_no {
        let clean = plate.trim();
        if !clean.is_empty() {
            let hit: Option<String> = crate::db::query_scalar(
                "SELECT id FROM vehicles WHERE UPPER(plate_no) = UPPER(?) AND id != ? LIMIT 1",
            )
            .bind(clean)
            .bind(&excl_veh)
            .fetch_optional(&state.db)
            .await?;
            if hit.is_some() {
                errors.insert("plate_no", "MSG-WEB-E03");
            }
        }
    }

    if let Some(ref imei) = req.gps_device_id {
        let clean = imei.trim();
        if !clean.is_empty() {
            let hit: Option<String> = crate::db::query_scalar(
                "SELECT id FROM vehicles WHERE UPPER(BTRIM(gps_device_id)) = UPPER(?) AND id != ? LIMIT 1",
            )
            .bind(clean)
            .bind(&excl_veh)
            .fetch_optional(&state.db)
            .await?;
            if hit.is_some() {
                errors.insert("gps_device_id", "MSG-WEB-E03");
            }
        }
    }

    if let Some(ref bcode) = req.branch_code {
        let clean = bcode.trim();
        if !clean.is_empty() {
            let excl_b = req.exclude_branch_id.unwrap_or_default();
            let hit: Option<String> = crate::db::query_scalar(
                "SELECT id FROM branches WHERE UPPER(code) = UPPER(?) AND id != ? LIMIT 1",
            )
            .bind(clean)
            .bind(&excl_b)
            .fetch_optional(&state.db)
            .await?;
            if hit.is_some() {
                errors.insert("branch_code", "MSG-WEB-E08");
            }
        }
    }

    if let Some(ref ccode) = req.company_code {
        let clean = ccode.trim();
        if !clean.is_empty() {
            let hit: Option<String> = crate::db::query_scalar(
                "SELECT id FROM customer_profiles WHERE profile_type = 'CORP' AND UPPER(code) = UPPER(?) LIMIT 1",
            )
            .bind(clean)
            .fetch_optional(&state.db)
            .await?;
            if hit.is_none() {
                errors.insert("company_code", "MSG-AUTH-E02");
            }
        }
    }

    Ok(api_ok(json!({
        "valid": errors.is_empty(),
        "errors": errors,
    })))
}

/// PUT /api/v1/sync/{collection} — Persists admin reactive store collection updates (Strictly R01 Admin only)
async fn put_sync_collection(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(collection): Path<String>,
    Json(items): Json<Value>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    let br_rows = crate::db::query("SELECT id, code FROM branches")
        .fetch_all(&state.db)
        .await?;
    let mut code_to_br: HashMap<String, String> = HashMap::new();
    for r in br_rows {
        code_to_br.insert(r.get("code"), r.get("id"));
    }
    let resolve_br = |code: &str| -> String {
        code_to_br
            .get(code)
            .cloned()
            .unwrap_or_else(|| "BR-01".to_string())
    };

    match collection.as_str() {
        "branches" => {
            if let Some(arr) = items.as_array() {
                for b in arr {
                    let id = b["id"].as_str().unwrap_or("");
                    let code = b["code"].as_str().unwrap_or("");
                    if id.is_empty() || code.is_empty() {
                        continue;
                    }
                    let st = if b["status"].as_str() == Some("inactive") {
                        "INACTIVE"
                    } else {
                        "ACTIVE"
                    };
                    crate::db::query(
                        "INSERT INTO branches (id, code, name_vi, name_ja, name_en, region_vi, region_ja, region_en, address, manager_name, phone, status)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            code = excluded.code, name_vi = excluded.name_vi, name_ja = excluded.name_ja, name_en = excluded.name_en,
                            region_vi = excluded.region_vi, region_ja = excluded.region_ja, region_en = excluded.region_en,
                            address = excluded.address, manager_name = excluded.manager_name, phone = excluded.phone, status = excluded.status",
                    )
                    .bind(id)
                    .bind(code)
                    .bind(b["name_vi"].as_str().unwrap_or(code))
                    .bind(b["name_ja"].as_str().unwrap_or(code))
                    .bind(b["name_en"].as_str().unwrap_or(code))
                    .bind(b["region_vi"].as_str().unwrap_or(""))
                    .bind(b["region_ja"].as_str().unwrap_or(""))
                    .bind(b["region_en"].as_str().unwrap_or(""))
                    .bind(b["address"].as_str().unwrap_or(""))
                    .bind(b["manager"].as_str().unwrap_or(""))
                    .bind(b["phone"].as_str().unwrap_or(""))
                    .bind(st)
                    .execute(&state.db)
                    .await?;
                }
            }
        }
        "vehicles" => {
            if let Some(arr) = items.as_array() {
                let mut keep_ids = Vec::new();
                for v in arr {
                    let id = v["id"].as_str().unwrap_or("");
                    let plate = v["plate"].as_str().unwrap_or("");
                    if id.is_empty() || plate.is_empty() {
                        continue;
                    }
                    keep_ids.push(id.to_string());
                    let br_id = resolve_br(v["branch"].as_str().unwrap_or("HN"));
                    crate::db::query(
                        "INSERT INTO vehicles (id, branch_id, plate_no, model_name, seats, min_license, color_vi, color_ja, color_en, current_odo_km, idle_days)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            branch_id = excluded.branch_id, plate_no = excluded.plate_no, model_name = excluded.model_name,
                            seats = excluded.seats, min_license = excluded.min_license,
                            color_vi = excluded.color_vi, color_ja = excluded.color_ja, color_en = excluded.color_en,
                            current_odo_km = excluded.current_odo_km, idle_days = excluded.idle_days",
                    )
                    .bind(id)
                    .bind(&br_id)
                    .bind(plate)
                    .bind(v["model"].as_str().unwrap_or(""))
                    .bind(v["seats"].as_i64().unwrap_or(7))
                    .bind(v["minLicense"].as_str().unwrap_or("B2"))
                    .bind(v["color_vi"].as_str().unwrap_or(""))
                    .bind(v["color_ja"].as_str().unwrap_or(""))
                    .bind(v["color_en"].as_str().unwrap_or(""))
                    .bind(v["odo"].as_i64().unwrap_or(0))
                    .bind(v["idleDays"].as_i64().unwrap_or(0))
                    .execute(&state.db)
                    .await?;

                    crate::db::query("DELETE FROM vehicle_maintenance_periods WHERE vehicle_id = ?")
                        .bind(id)
                        .execute(&state.db)
                        .await?;
                    if let Some(mps) = v["maintPeriods"].as_array() {
                        for m in mps {
                            let mid = m["id"]
                                .as_str()
                                .map(String::from)
                                .unwrap_or_else(|| format!("MT-{}", Uuid::new_v4()));
                            let mtype = match m["type"].as_str().unwrap_or("Repair") {
                                "Registry" | "REGISTRY" => "REGISTRY",
                                "Repaint" | "REPAINT" => "REPAINT",
                                _ => "REPAIR",
                            };
                            crate::db::query(
                                "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
                                 VALUES (?, ?, ?, ?, ?, ?)",
                            )
                            .bind(&mid)
                            .bind(id)
                            .bind(mtype)
                            .bind(m["from"].as_str().unwrap_or(&today_iso))
                            .bind(m["to"].as_str().unwrap_or(&today_iso))
                            .bind(m["note"].as_str().unwrap_or(""))
                            .execute(&state.db)
                            .await?;
                        }
                    }
                }
                let existing_vids: Vec<String> =
                    crate::db::query_scalar("SELECT id FROM vehicles")
                        .fetch_all(&state.db)
                        .await?;
                for evid in existing_vids {
                    if !keep_ids.contains(&evid) {
                        crate::db::query("UPDATE bookings SET vehicle_id = NULL WHERE vehicle_id = ?")
                            .bind(&evid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE contracts SET paired_vehicle_id = NULL WHERE paired_vehicle_id = ?")
                            .bind(&evid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE driver_profiles SET default_vehicle_id = NULL WHERE default_vehicle_id = ?")
                            .bind(&evid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE driver_profiles SET today_vehicle_id = NULL WHERE today_vehicle_id = ?")
                            .bind(&evid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM daily_mileage_settlements WHERE vehicle_id = ?")
                            .bind(&evid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM vehicles WHERE id = ?")
                            .bind(&evid)
                            .execute(&state.db)
                            .await?;
                    }
                }
            }
        }
        "drivers" => {
            if let Some(arr) = items.as_array() {
                let default_pw = hash_password("Nori@2026")?;
                for d in arr {
                    let did = d["id"].as_str().unwrap_or("");
                    if did.is_empty() {
                        continue;
                    }
                    let br_id = resolve_br(d["branch"].as_str().unwrap_or("HN"));
                    let existing_acc: Option<String> = crate::db::query_scalar(
                        "SELECT account_id FROM driver_profiles WHERE id = ?",
                    )
                    .bind(did)
                    .fetch_optional(&state.db)
                    .await?;

                    let raw_dphone = d["phone"].as_str().unwrap_or("");
                    let enc_dphone = crate::domain::crypto_vault::encrypt_phone(raw_dphone)?;
                    let d_bidx = crate::domain::crypto_vault::phone_blind_index(raw_dphone);
                    let d_l4 = crate::domain::crypto_vault::phone_last4_blind_index(raw_dphone);
                    let acc_id = if let Some(aid) = existing_acc {
                        crate::db::query(
                            "UPDATE accounts SET full_name = ?, phone = ?, phone_bidx = NULLIF(?, ''), phone_last4_bidx = NULLIF(?, ''), email = ?, branch_id = ?, ui_lang = ? WHERE id = ?",
                        )
                        .bind(d["name"].as_str().unwrap_or(""))
                        .bind(&enc_dphone)
                        .bind(&d_bidx)
                        .bind(&d_l4)
                        .bind(d["email"].as_str().unwrap_or(""))
                        .bind(&br_id)
                        .bind(d["appLang"].as_str().unwrap_or("vi"))
                        .bind(&aid)
                        .execute(&state.db)
                        .await?;
                        aid
                    } else {
                        let aid = format!("DRV-ACC-{}", did);
                        crate::db::query(
                            "INSERT INTO accounts (id, role, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, branch_id, ui_lang, status)
                             VALUES (?, 'R02', ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, 'ACTIVE')
                             ON CONFLICT DO NOTHING",
                        )
                        .bind(&aid)
                        .bind(&enc_dphone)
                        .bind(&d_bidx)
                        .bind(&d_l4)
                        .bind(d["email"].as_str().unwrap_or(""))
                        .bind(&default_pw)
                        .bind(d["name"].as_str().unwrap_or(""))
                        .bind(&br_id)
                        .bind(d["appLang"].as_str().unwrap_or("vi"))
                        .execute(&state.db)
                        .await?;
                        aid
                    };

                    let langs_csv = d["langs"]
                        .as_array()
                        .map(|a| {
                            a.iter()
                                .filter_map(|x| x.as_str())
                                .collect::<Vec<_>>()
                                .join(",")
                        })
                        .unwrap_or_else(|| "VI".to_string());
                    let def_veh = d["defaultVeh"].as_str().filter(|s| !s.is_empty());
                    let today_veh = d["todayVeh"].as_str().filter(|s| !s.is_empty());

                    crate::db::query(
                        "INSERT INTO driver_profiles (id, account_id, branch_id, license_class, spoken_langs_csv, default_vehicle_id, today_vehicle_id, exp_vi, exp_ja, exp_en)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            branch_id = excluded.branch_id, license_class = excluded.license_class,
                            spoken_langs_csv = excluded.spoken_langs_csv, default_vehicle_id = excluded.default_vehicle_id,
                            today_vehicle_id = excluded.today_vehicle_id",
                    )
                    .bind(did)
                    .bind(&acc_id)
                    .bind(&br_id)
                    .bind(d["license"].as_str().unwrap_or("B2"))
                    .bind(&langs_csv)
                    .bind(def_veh)
                    .bind(today_veh)
                    .bind(d["exp_vi"].as_str().unwrap_or(""))
                    .bind(d["exp_ja"].as_str().unwrap_or(""))
                    .bind(d["exp_en"].as_str().unwrap_or(""))
                    .execute(&state.db)
                    .await?;

                    crate::db::query("DELETE FROM driver_leave_periods WHERE driver_id = ?")
                        .bind(did)
                        .execute(&state.db)
                        .await?;
                    if let Some(lvs) = d["leaves"].as_array() {
                        for lv in lvs {
                            let lid = lv["id"]
                                .as_str()
                                .map(String::from)
                                .unwrap_or_else(|| format!("LV-{}", Uuid::new_v4()));
                            crate::db::query(
                                "INSERT INTO driver_leave_periods (id, driver_id, from_date, to_date, session, leave_type, note)
                                 VALUES (?, ?, ?, ?, ?, ?, ?)",
                            )
                            .bind(&lid)
                            .bind(did)
                            .bind(lv["from"].as_str().unwrap_or(&today_iso))
                            .bind(lv["to"].as_str().unwrap_or(&today_iso))
                            .bind(lv["session"].as_str().unwrap_or("all").to_uppercase())
                            .bind(lv["type"].as_str().unwrap_or("annual").to_uppercase())
                            .bind(lv["note"].as_str().unwrap_or(""))
                            .execute(&state.db)
                            .await?;
                        }
                    }
                }
                let keep_dids: Vec<String> = arr
                    .iter()
                    .filter_map(|d| d["id"].as_str().map(String::from))
                    .collect();
                let existing_dids: Vec<(String, String)> =
                    crate::db::query_as("SELECT id, account_id FROM driver_profiles")
                        .fetch_all(&state.db)
                        .await?;
                for (edid, eaid) in existing_dids {
                    if !keep_dids.contains(&edid) {
                        crate::db::query("UPDATE bookings SET driver_id = NULL WHERE driver_id = ?")
                            .bind(&edid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE contracts SET paired_driver_id = NULL WHERE paired_driver_id = ?")
                            .bind(&edid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE chat_rooms SET driver_id = NULL WHERE driver_id = ?")
                            .bind(&edid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM daily_mileage_settlements WHERE driver_id = ?")
                            .bind(&edid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM driver_profiles WHERE id = ?")
                            .bind(&edid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE chat_messages SET sender_account_id = NULL WHERE sender_account_id = ?")
                            .bind(&eaid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM accounts WHERE id = ?")
                            .bind(&eaid)
                            .execute(&state.db)
                            .await?;
                    }
                }
            }
        }
        "customerProfiles" => {
            if let Some(arr) = items.as_array() {
                let mut keep_cpids = Vec::new();
                for cp in arr {
                    let id = cp["id"].as_str().unwrap_or("");
                    let code = cp["code"].as_str().unwrap_or("");
                    if id.is_empty() || code.is_empty() {
                        continue;
                    }
                    keep_cpids.push(id.to_string());
                    let ptype = if cp["type"].as_str() == Some("individual") {
                        "INDIVIDUAL"
                    } else {
                        "CORP"
                    };
                    crate::db::query(
                        "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, address, general_note, driver_notes_vi, driver_notes_ja, driver_notes_en)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            code = excluded.code, name = excluded.name, contact_info = excluded.contact_info,
                            address = excluded.address, general_note = excluded.general_note,
                            driver_notes_vi = excluded.driver_notes_vi, driver_notes_ja = excluded.driver_notes_ja, driver_notes_en = excluded.driver_notes_en",
                    )
                    .bind(id)
                    .bind(ptype)
                    .bind(code)
                    .bind(cp["name"].as_str().unwrap_or(""))
                    .bind(cp["contact"].as_str().unwrap_or(""))
                    .bind(cp["address"].as_str().unwrap_or(""))
                    .bind(cp["note"].as_str().unwrap_or(""))
                    .bind(cp["driverNotes_vi"].as_str().unwrap_or(""))
                    .bind(cp["driverNotes_ja"].as_str().unwrap_or(""))
                    .bind(cp["driverNotes_en"].as_str().unwrap_or(""))
                    .execute(&state.db)
                    .await?;
                }
                let existing_cpids: Vec<String> =
                    crate::db::query_scalar("SELECT id FROM customer_profiles")
                        .fetch_all(&state.db)
                        .await?;
                for ecpid in existing_cpids {
                    if !keep_cpids.contains(&ecpid) {
                        crate::db::query("UPDATE bookings SET contract_id = NULL, customer_profile_id = NULL WHERE customer_profile_id = ?")
                            .bind(&ecpid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE daily_mileage_settlements SET contract_id = NULL, customer_profile_id = NULL WHERE customer_profile_id = ?")
                            .bind(&ecpid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE accounts SET customer_profile_id = NULL WHERE customer_profile_id = ?")
                            .bind(&ecpid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM contracts WHERE customer_profile_id = ?")
                            .bind(&ecpid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM customer_profiles WHERE id = ?")
                            .bind(&ecpid)
                            .execute(&state.db)
                            .await?;
                    }
                }
            }
        }
        "users" => {
            if let Some(arr) = items.as_array() {
                let default_pw = hash_password("Nori@2026")?;
                for u in arr {
                    let id = u["id"].as_str().unwrap_or("");
                    if id.is_empty() {
                        continue;
                    }
                    let role = u["role"].as_str().unwrap_or("R04");
                    let lid = u["loginId"].as_str().filter(|s| !s.trim().is_empty());
                    let br_id = resolve_br(u["branch"].as_str().unwrap_or("HN"));
                    let comp_code = u["companyCode"].as_str().unwrap_or("");
                    let cprof_id: Option<String> = if !comp_code.is_empty() {
                        crate::db::query_scalar(
                            "SELECT id FROM customer_profiles WHERE UPPER(code) = UPPER(?)",
                        )
                        .bind(comp_code)
                        .fetch_optional(&state.db)
                        .await?
                    } else {
                        None
                    };
                    let pw_hash = if let Some(raw_pw) = u["password"].as_str().filter(|s| !s.is_empty()) {
                        hash_password(raw_pw).unwrap_or_else(|_| default_pw.clone())
                    } else {
                        crate::db::query_scalar::<_, String>("SELECT password_hash FROM accounts WHERE id = ?")
                            .bind(id)
                            .fetch_optional(&state.db)
                            .await?
                            .unwrap_or_else(|| default_pw.clone())
                    };
                    let st = u["status"].as_str().unwrap_or("active").to_uppercase();
                    let raw_uphone = u["phone"].as_str().unwrap_or("");
                    let enc_uphone = crate::domain::crypto_vault::encrypt_phone(raw_uphone)?;
                    let u_bidx = crate::domain::crypto_vault::phone_blind_index(raw_uphone);
                    let u_l4 = crate::domain::crypto_vault::phone_last4_blind_index(raw_uphone);

                    crate::db::query(
                        "INSERT INTO accounts (id, role, login_id, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, branch_id, customer_profile_id, dept_vi, dept_ja, dept_en, status)
                         VALUES (?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            role = excluded.role, login_id = excluded.login_id, phone = excluded.phone,
                            phone_bidx = excluded.phone_bidx, phone_last4_bidx = excluded.phone_last4_bidx,
                            email = excluded.email,
                            password_hash = excluded.password_hash, full_name = excluded.full_name, branch_id = excluded.branch_id,
                            customer_profile_id = excluded.customer_profile_id, dept_vi = excluded.dept_vi, status = excluded.status",
                    )
                    .bind(id)
                    .bind(role)
                    .bind(lid)
                    .bind(&enc_uphone)
                    .bind(&u_bidx)
                    .bind(&u_l4)
                    .bind(u["email"].as_str().unwrap_or(""))
                    .bind(&pw_hash)
                    .bind(u["name"].as_str().unwrap_or(""))
                    .bind(&br_id)
                    .bind(&cprof_id)
                    .bind(u["dept_vi"].as_str().unwrap_or(""))
                    .bind(u["dept_ja"].as_str().unwrap_or(""))
                    .bind(u["dept_en"].as_str().unwrap_or(""))
                    .bind(&st)
                    .execute(&state.db)
                    .await?;
                }
                let keep_uids: Vec<String> = arr
                    .iter()
                    .filter_map(|u| u["id"].as_str().map(String::from))
                    .collect();
                let existing_uids: Vec<String> = crate::db::query_scalar(
                    "SELECT id FROM accounts WHERE role IN ('R01', 'R03', 'R04', 'R05')",
                )
                .fetch_all(&state.db)
                .await?;
                for euid in existing_uids {
                    if !keep_uids.contains(&euid) {
                        crate::db::query("UPDATE bookings SET requester_account_id = NULL WHERE requester_account_id = ?")
                            .bind(&euid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE contracts SET approver_account_id = NULL WHERE approver_account_id = ?")
                            .bind(&euid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE chat_rooms SET customer_account_id = NULL WHERE customer_account_id = ?")
                            .bind(&euid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE chat_messages SET sender_account_id = NULL WHERE sender_account_id = ?")
                            .bind(&euid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM accounts WHERE id = ?")
                            .bind(&euid)
                            .execute(&state.db)
                            .await?;
                    }
                }
            }
        }
        "customers" => {
            if let Some(arr) = items.as_array() {
                let mut keep_cids = Vec::new();
                for c in arr {
                    let id = c["id"].as_str().unwrap_or("");
                    if id.is_empty() {
                        continue;
                    }
                    keep_cids.push(id.to_string());
                    let code = c["code"].as_str().unwrap_or("");
                    let cprof_id: Option<String> = if let Some(pid) = c["cusProfileId"].as_str().filter(|s| !s.is_empty()) {
                        Some(pid.to_string())
                    } else {
                        crate::db::query_scalar("SELECT id FROM customer_profiles WHERE UPPER(code) = UPPER(?)")
                            .bind(code)
                            .fetch_optional(&state.db)
                            .await?
                    };
                    let Some(cprof_id) = cprof_id else { continue };
                    let model = c["model"].as_str().unwrap_or("fixed").to_uppercase();
                    let wdays = c["weekdays"]
                        .as_array()
                        .map(|a| a.iter().filter_map(|x| x.as_str()).collect::<Vec<_>>().join(","))
                        .unwrap_or_else(|| "mon,tue,wed,thu,fri".to_string());
                    let pdrv = c["pairDriver"].as_str().filter(|s| !s.is_empty());
                    let pveh: Option<String> = if let Some(pv) = c["pairVehicle"].as_str().filter(|s| !s.is_empty()) {
                        Some(pv.to_string())
                    } else if let Some(did) = pdrv {
                        crate::db::query_scalar("SELECT default_vehicle_id FROM driver_profiles WHERE id = ?")
                            .bind(did)
                            .fetch_optional(&state.db)
                            .await?
                            .flatten()
                    } else {
                        None
                    };

                    crate::db::query(
                        "INSERT INTO contracts (id, customer_profile_id, name, rental_model, start_date, end_date, auto_renew, operating_weekdays_csv, fixed_start_time, fixed_end_time, fixed_schedule_vi, fixed_schedule_ja, fixed_schedule_en, approver_account_id, paired_driver_id, paired_vehicle_id, daily_km_limit, excess_km_rate_vnd, contract_note)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            customer_profile_id = excluded.customer_profile_id, name = excluded.name, rental_model = excluded.rental_model,
                            start_date = excluded.start_date, end_date = excluded.end_date, auto_renew = excluded.auto_renew,
                            operating_weekdays_csv = excluded.operating_weekdays_csv, fixed_start_time = excluded.fixed_start_time,
                            fixed_end_time = excluded.fixed_end_time, paired_driver_id = excluded.paired_driver_id,
                            paired_vehicle_id = excluded.paired_vehicle_id, daily_km_limit = excluded.daily_km_limit,
                            excess_km_rate_vnd = excluded.excess_km_rate_vnd, contract_note = excluded.contract_note",
                    )
                    .bind(id)
                    .bind(&cprof_id)
                    .bind(c["name"].as_str().unwrap_or(""))
                    .bind(&model)
                    .bind(c["contractStart"].as_str().unwrap_or(""))
                    .bind(c["contractEnd"].as_str().unwrap_or(""))
                    .bind(if c["autoRenew"].as_bool().unwrap_or(false) { 1 } else { 0 })
                    .bind(&wdays)
                    .bind(c["fixedStart"].as_str().unwrap_or("07:30"))
                    .bind(c["fixedEnd"].as_str().unwrap_or("17:30"))
                    .bind(c["fixedSchedule_vi"].as_str().unwrap_or(""))
                    .bind(c["fixedSchedule_ja"].as_str().unwrap_or(""))
                    .bind(c["fixedSchedule_en"].as_str().unwrap_or(""))
                    .bind(c["approverId"].as_str().filter(|s| !s.is_empty()))
                    .bind(pdrv)
                    .bind(&pveh)
                    .bind(c["limitKm"].as_i64().unwrap_or(100))
                    .bind(c["overRate"].as_i64().unwrap_or(12000))
                    .bind(c["contractNote"].as_str().unwrap_or(""))
                    .execute(&state.db)
                    .await?;
                }
                let existing_cids: Vec<String> =
                    crate::db::query_scalar("SELECT id FROM contracts")
                        .fetch_all(&state.db)
                        .await?;
                for ecid in existing_cids {
                    if !keep_cids.contains(&ecid) {
                        crate::db::query("UPDATE bookings SET contract_id = NULL WHERE contract_id = ?")
                            .bind(&ecid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("UPDATE daily_mileage_settlements SET contract_id = NULL WHERE contract_id = ?")
                            .bind(&ecid)
                            .execute(&state.db)
                            .await?;
                        crate::db::query("DELETE FROM contracts WHERE id = ?")
                            .bind(&ecid)
                            .execute(&state.db)
                            .await?;
                    }
                }
            }
        }
        "bookings" => {
            if let Some(arr) = items.as_array() {
                let mut keep_bids = Vec::new();
                for b in arr {
                    let id = b["id"].as_str().unwrap_or("");
                    let bno = b["bookingNo"].as_str().unwrap_or("");
                    if id.is_empty() || bno.is_empty() {
                        continue;
                    }
                    keep_bids.push(id.to_string());
                    let br_id = resolve_br(b["branch"].as_str().unwrap_or("HN"));
                    let rtype = match b["type"].as_str().unwrap_or("spot") {
                        "fixed" => "FIXED",
                        "shared" => "SHARED",
                        _ => "SPOT",
                    };
                    let st = match b["status"].as_str().unwrap_or("confirmed") {
                        "draft" | "unassigned" => "DRAFT",
                        "pending_corp" => "PENDING_CORP",
                        "need_sub" => "NEED_SUB",
                        "sub_assigned" => "SUB_ASSIGNED",
                        "rejected" => "REJECTED",
                        "cancelled" => "CANCELLED",
                        _ => "CONFIRMED",
                    };
                    let color = match b["colorState"].as_str().unwrap_or("green") {
                        "yellow" => "YELLOW",
                        "keep" => "KEEP",
                        _ => "GREEN",
                    };
                    let tstep = b["tripStep"].as_str().unwrap_or("waiting").to_uppercase();
                    let ptype = b["paymentType"].as_str().unwrap_or("invoice").to_uppercase();

                    crate::db::query(
                        "INSERT INTO bookings (
                            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                            rental_type, is_walk_in, passenger_name, guest_phone, guest_email,
                            dept_name, start_date, end_date, start_time, end_time, requested_seats,
                            driver_id, vehicle_id, color_state, status, trip_step,
                            payment_type, cash_amount_vnd, flight_info, route_vi, route_ja, route_en,
                            maps_url, mail_sent, from_customer_request, gps_service_km
                         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            branch_id = excluded.branch_id, passenger_name = excluded.passenger_name,
                            start_date = excluded.start_date, end_date = excluded.end_date,
                            start_time = excluded.start_time, end_time = excluded.end_time,
                            driver_id = excluded.driver_id, vehicle_id = excluded.vehicle_id,
                            color_state = excluded.color_state, status = excluded.status, trip_step = excluded.trip_step,
                            payment_type = excluded.payment_type, cash_amount_vnd = excluded.cash_amount_vnd,
                            flight_info = excluded.flight_info, route_vi = excluded.route_vi,
                            maps_url = excluded.maps_url, mail_sent = excluded.mail_sent,
                            gps_service_km = excluded.gps_service_km",
                    )
                    .bind(id)
                    .bind(bno)
                    .bind(&br_id)
                    .bind(b["cusId"].as_str().filter(|s| !s.is_empty()))
                    .bind(b["cusProfileId"].as_str().filter(|s| !s.is_empty()))
                    .bind(b["userId"].as_str().filter(|s| !s.is_empty()))
                    .bind(rtype)
                    .bind(if b["isWalkIn"].as_bool().unwrap_or(false) { 1 } else { 0 })
                    .bind(b["passenger"].as_str().unwrap_or(""))
                    .bind(b["guestPhone"].as_str().unwrap_or(""))
                    .bind(b["guestEmail"].as_str().unwrap_or(""))
                    .bind(b["dept_vi"].as_str().unwrap_or(""))
                    .bind(b["date"].as_str().unwrap_or(&today_iso))
                    .bind(b["endDate"].as_str().unwrap_or(&today_iso))
                    .bind(b["start"].as_str().unwrap_or("08:00"))
                    .bind(b["end"].as_str().unwrap_or("17:00"))
                    .bind(b["reqCarSeats"].as_i64().unwrap_or(7))
                    .bind(b["driverId"].as_str().filter(|s| !s.is_empty()))
                    .bind(b["vehicleId"].as_str().filter(|s| !s.is_empty()))
                    .bind(color)
                    .bind(st)
                    .bind(&tstep)
                    .bind(&ptype)
                    .bind(b["cashAmount"].as_i64().unwrap_or(0))
                    .bind(b["flightInfo"].as_str().unwrap_or(""))
                    .bind(b["route_vi"].as_str().unwrap_or(""))
                    .bind(b["route_ja"].as_str().unwrap_or(""))
                    .bind(b["route_en"].as_str().unwrap_or(""))
                    .bind(b["mapsUrl"].as_str().unwrap_or(""))
                    .bind(if b["mailSent"].as_bool().unwrap_or(false) { 1 } else { 0 })
                    .bind(if b["fromCustomerRequest"].as_bool().unwrap_or(false) { 1 } else { 0 })
                    .bind(b["kmToday"].as_f64().unwrap_or(0.0))
                    .execute(&state.db)
                    .await?;
                }
                let existing_bids: Vec<(String, String)> = crate::db::query_as(
                    "SELECT id, status FROM bookings WHERE status != 'CANCELLED'",
                )
                .fetch_all(&state.db)
                .await?;
                for (ebid, est) in existing_bids {
                    if !keep_bids.contains(&ebid) {
                        if est == "DRAFT" {
                            crate::db::query("DELETE FROM bookings WHERE id = ?")
                                .bind(&ebid)
                                .execute(&state.db)
                                .await?;
                        } else {
                            crate::db::query("UPDATE bookings SET status = 'CANCELLED' WHERE id = ?")
                                .bind(&ebid)
                                .execute(&state.db)
                                .await?;
                        }
                    }
                }
            }
        }
        "mileageLogs" => {
            if let Some(arr) = items.as_array() {
                for m in arr {
                    let id = m["id"].as_str().unwrap_or("");
                    if id.is_empty() {
                        continue;
                    }
                    let gps_km = m["gpsKm"].as_f64().unwrap_or(0.0);
                    let limit = m["limitKm"].as_i64().unwrap_or(100);
                    let rate = m["overRate"].as_i64().unwrap_or(15000);
                    let excess = (gps_km - limit as f64).max(0.0);
                    let fee = (excess * rate as f64).round() as i64;
                    crate::db::query(
                        "INSERT INTO daily_mileage_settlements (id, service_date, vehicle_id, driver_id, contract_id, gps_km, adjust_reason, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET
                            gps_km = excluded.gps_km, adjust_reason = excluded.adjust_reason,
                            excess_km = excluded.excess_km, excess_fee_vnd = excluded.excess_fee_vnd,
                            is_settled = excluded.is_settled",
                    )
                    .bind(id)
                    .bind(m["date"].as_str().unwrap_or(&today_iso))
                    .bind(m["vehicleId"].as_str().unwrap_or("V01"))
                    .bind(m["driverId"].as_str().unwrap_or("D01"))
                    .bind(m["cusId"].as_str().filter(|s| !s.is_empty()))
                    .bind(gps_km)
                    .bind(m["adjustNote"].as_str().unwrap_or(""))
                    .bind(limit)
                    .bind(rate)
                    .bind(excess)
                    .bind(fee)
                    .bind(if m["settled"].as_bool().unwrap_or(false) { 1 } else { 0 })
                    .execute(&state.db)
                    .await?;
                }
            }
        }
        "monthlyOffPool" => {
            if let Some(arr) = items.as_array() {
                crate::db::query("DELETE FROM monthly_off_schedules")
                    .execute(&state.db)
                    .await?;
                for m in arr {
                    let id = m["id"]
                        .as_str()
                        .map(String::from)
                        .unwrap_or_else(|| format!("MO-{}", Uuid::new_v4()));
                    let vid = m["vehicleId"].as_str().unwrap_or("");
                    if vid.is_empty() {
                        continue;
                    }
                    crate::db::query(
                        "INSERT INTO monthly_off_schedules (id, vehicle_id, driver_id, off_date, note_vi, note_ja, note_en)
                         VALUES (?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT (vehicle_id, off_date) DO UPDATE SET
                           driver_id = EXCLUDED.driver_id,
                           note_vi = EXCLUDED.note_vi,
                           note_ja = EXCLUDED.note_ja,
                           note_en = EXCLUDED.note_en",
                    )
                    .bind(&id)
                    .bind(vid)
                    .bind(m["driverId"].as_str().filter(|s| !s.is_empty()))
                    .bind(m["date"].as_str().unwrap_or(&today_iso))
                    .bind(m["note_vi"].as_str().unwrap_or(""))
                    .bind(m["note_ja"].as_str().unwrap_or(""))
                    .bind(m["note_en"].as_str().unwrap_or(""))
                    .execute(&state.db)
                    .await?;
                }
            }
        }
        "chatMessages" => {
            if let Some(arr) = items.as_array() {
                for cm in arr {
                    let id = cm["id"].as_str().unwrap_or("");
                    let room_id = cm["roomId"].as_str().unwrap_or("");
                    if id.is_empty() || room_id.is_empty() {
                        continue;
                    }
                    let olang = cm["origLang"].as_str().unwrap_or("vi");
                    let otext = cm[olang]
                        .as_str()
                        .or_else(|| cm["vi"].as_str())
                        .unwrap_or("");
                    let srole = cm["sender"].as_str().unwrap_or("admin").to_uppercase();
                    crate::db::query(
                        "INSERT INTO chat_messages (id, room_id, sender_role, sender_name, orig_lang, orig_text, created_at)
                         VALUES (?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT DO NOTHING",
                    )
                    .bind(id)
                    .bind(room_id)
                    .bind(&srole)
                    .bind(&srole)
                    .bind(olang)
                    .bind(otext)
                    .bind(cm["time"].as_str().unwrap_or("08:00"))
                    .execute(&state.db)
                    .await?;

                    for l in ["vi", "ja", "en"] {
                        if let Some(txt) = cm[l].as_str() {
                            crate::db::query(
                                "INSERT INTO chat_message_translations (message_id, lang, translated_text) VALUES (?, ?, ?)
                                 ON CONFLICT (message_id, lang) DO UPDATE SET translated_text = EXCLUDED.translated_text",
                            )
                            .bind(id)
                            .bind(l)
                            .bind(txt)
                            .execute(&state.db)
                            .await?;
                        }
                    }
                }
            }
        }
        "memberRequests" => {
            if let Some(arr) = items.as_array() {
                for mr in arr {
                    let id = mr["id"].as_str().unwrap_or("");
                    if id.is_empty() {
                        continue;
                    }
                    let ccode = mr["companyCode"].as_str().unwrap_or("SAKURA-VN");
                    let cprof_id: Option<String> = crate::db::query_scalar(
                        "SELECT id FROM customer_profiles WHERE UPPER(code) = UPPER(?) LIMIT 1",
                    )
                    .bind(ccode)
                    .fetch_optional(&state.db)
                    .await?;
                    let Some(cprof_id) = cprof_id else { continue };
                    let phone = mr["phone"].as_str().unwrap_or("");
                    let mr_bidx = crate::domain::crypto_vault::phone_blind_index(phone);
                    let enc_mr_phone = crate::domain::crypto_vault::encrypt_phone(phone)?;
                    let acc_id: Option<String> = crate::db::query_scalar(
                        "SELECT id FROM accounts WHERE ((? != '' AND phone_bidx = ?) OR phone = ?) LIMIT 1",
                    )
                    .bind(&mr_bidx)
                    .bind(&mr_bidx)
                    .bind(phone)
                    .fetch_optional(&state.db)
                    .await?;
                    let st = mr["status"].as_str().unwrap_or("pending").to_uppercase();
                    crate::db::query(
                        "INSERT INTO corporate_member_requests (id, customer_profile_id, account_id, company_code, full_name, phone, email, dept_vi, status)
                         VALUES (?, ?, ?, UPPER(?), ?, ?, ?, ?, ?)
                         ON CONFLICT(id) DO UPDATE SET status = excluded.status, dept_vi = excluded.dept_vi",
                    )
                    .bind(id)
                    .bind(&cprof_id)
                    .bind(&acc_id)
                    .bind(ccode)
                    .bind(mr["name"].as_str().unwrap_or(""))
                    .bind(&enc_mr_phone)
                    .bind(mr["email"].as_str().unwrap_or(""))
                    .bind(mr["dept_vi"].as_str().unwrap_or(""))
                    .bind(&st)
                    .execute(&state.db)
                    .await?;
                }
            }
        }
        "subReminders" => {
            if let Some(arr) = items.as_array() {
                crate::db::query("DELETE FROM sub_reminders")
                    .execute(&state.db)
                    .await?;
                for sr in arr {
                    let id = sr["id"]
                        .as_str()
                        .map(String::from)
                        .unwrap_or_else(|| format!("REM-{}", Uuid::new_v4()));
                    let bid = sr["bookingId"].as_str().unwrap_or("");
                    if bid.is_empty() {
                        continue;
                    }
                    crate::db::query(
                        "INSERT INTO sub_reminders (id, booking_id, booking_no, passenger, service_date, start_time, end_time, sent_at)
                         VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT (id) DO UPDATE SET
                           booking_id = EXCLUDED.booking_id,
                           booking_no = EXCLUDED.booking_no,
                           passenger = EXCLUDED.passenger,
                           service_date = EXCLUDED.service_date,
                           start_time = EXCLUDED.start_time,
                           end_time = EXCLUDED.end_time,
                           sent_at = EXCLUDED.sent_at",
                    )
                    .bind(&id)
                    .bind(bid)
                    .bind(sr["bookingNo"].as_str().unwrap_or(bid))
                    .bind(sr["passenger"].as_str().unwrap_or(""))
                    .bind(sr["date"].as_str().unwrap_or(&today_iso))
                    .bind(sr["start"].as_str().unwrap_or(""))
                    .bind(sr["end"].as_str().unwrap_or(""))
                    .bind(sr["sentAt"].as_str().unwrap_or(""))
                    .execute(&state.db)
                    .await?;
                }
            }
        }
        "notifReadIds" => {
            if let Some(arr) = items.as_array() {
                if arr.is_empty() {
                    crate::db::query("UPDATE web_notifications SET is_read = 0")
                        .execute(&state.db)
                        .await?;
                } else {
                    for val in arr {
                        let Some(nid) = val.as_str().filter(|s| !s.trim().is_empty()) else {
                            continue;
                        };
                        let updated = crate::db::query(
                            "UPDATE web_notifications SET is_read = 1 WHERE id = ? OR ref_key = ?",
                        )
                        .bind(nid)
                        .bind(nid)
                        .execute(&state.db)
                        .await?
                        .rows_affected();
                        if updated == 0 {
                            crate::db::query(
                                "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, is_read, ref_key)
                                 VALUES (?, 'DRIVER_LEAVE', ?, ?, ?, 1, ?)
                                 ON CONFLICT DO NOTHING",
                            )
                            .bind(nid)
                            .bind(nid)
                            .bind(nid)
                            .bind(nid)
                            .bind(nid)
                            .execute(&state.db)
                            .await?;
                        }
                    }
                }
            }
        }
        _ => {}
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: collection.clone(),
    });

    Ok(api_ok(json!({ "synced": collection })))
}

async fn delete_branch(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("UPDATE branches SET status = 'INACTIVE' WHERE id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "branches".to_string(),
    });
    Ok(api_ok_msg("MSG-WEB-S05", json!({ "id": id })))
}

#[derive(Deserialize)]
struct BatchDeleteReq {
    ids: Vec<String>,
}

fn sanitize_batch_ids(raw: Vec<String>) -> Result<Vec<String>, ApiError> {
    let mut cleaned: Vec<String> = Vec::new();
    for item in raw {
        let s = item.trim().to_string();
        if !s.is_empty() && !cleaned.contains(&s) {
            cleaned.push(s);
        }
    }
    if cleaned.is_empty() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E02",
            "Danh sách bản ghi cần xóa không được để trống.",
        ));
    }
    Ok(cleaned)
}

async fn exec_delete_vehicle_by_id(state: &AppState, id: &str) -> Result<u64, ApiError> {
    crate::db::query("UPDATE bookings SET vehicle_id = NULL WHERE vehicle_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE contracts SET paired_vehicle_id = NULL WHERE paired_vehicle_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE driver_profiles SET default_vehicle_id = NULL WHERE default_vehicle_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE driver_profiles SET today_vehicle_id = NULL WHERE today_vehicle_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("DELETE FROM daily_mileage_settlements WHERE vehicle_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    let res = crate::db::query("DELETE FROM vehicles WHERE id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    Ok(res.rows_affected())
}

async fn delete_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    exec_delete_vehicle_by_id(&state, &id).await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    Ok(api_ok_msg("MSG-COM-S01", json!({ "deleted": id })))
}

async fn batch_delete_vehicles(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<BatchDeleteReq>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    let ids = sanitize_batch_ids(req.ids)?;
    let mut deleted_ids = Vec::with_capacity(ids.len());
    for id in &ids {
        if exec_delete_vehicle_by_id(&state, id).await? > 0 {
            deleted_ids.push(id.clone());
        }
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        json!({
            "deleted_count": deleted_ids.len(),
            "deleted_ids": deleted_ids,
        }),
    ))
}

async fn exec_delete_driver_by_id(state: &AppState, id: &str) -> Result<u64, ApiError> {
    let acc_id: Option<String> =
        crate::db::query_scalar("SELECT account_id FROM driver_profiles WHERE id = ?")
            .bind(id)
            .fetch_optional(&state.db)
            .await?;
    crate::db::query("UPDATE bookings SET driver_id = NULL WHERE driver_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE contracts SET paired_driver_id = NULL WHERE paired_driver_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE chat_rooms SET driver_id = NULL WHERE driver_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("DELETE FROM daily_mileage_settlements WHERE driver_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    let res = crate::db::query("DELETE FROM driver_profiles WHERE id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    if let Some(aid) = acc_id {
        crate::db::query("UPDATE chat_messages SET sender_account_id = NULL WHERE sender_account_id = ?")
            .bind(&aid)
            .execute(&state.db)
            .await?;
        crate::db::query("DELETE FROM accounts WHERE id = ?")
            .bind(aid)
            .execute(&state.db)
            .await?;
    }
    Ok(res.rows_affected())
}

async fn delete_driver(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    exec_delete_driver_by_id(&state, &id).await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });
    Ok(api_ok_msg("MSG-COM-S01", json!({ "deleted": id })))
}

async fn batch_delete_drivers(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<BatchDeleteReq>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    let ids = sanitize_batch_ids(req.ids)?;
    let mut deleted_ids = Vec::with_capacity(ids.len());
    for id in &ids {
        if exec_delete_driver_by_id(&state, id).await? > 0 {
            deleted_ids.push(id.clone());
        }
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        json!({
            "deleted_count": deleted_ids.len(),
            "deleted_ids": deleted_ids,
        }),
    ))
}

async fn exec_delete_customer_by_id(state: &AppState, id: &str) -> Result<u64, ApiError> {
    crate::db::query("UPDATE bookings SET contract_id = NULL, customer_profile_id = NULL WHERE customer_profile_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE daily_mileage_settlements SET contract_id = NULL, customer_profile_id = NULL WHERE customer_profile_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE accounts SET customer_profile_id = NULL WHERE customer_profile_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    crate::db::query("DELETE FROM contracts WHERE customer_profile_id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    let res = crate::db::query("DELETE FROM customer_profiles WHERE id = ?")
        .bind(id)
        .execute(&state.db)
        .await?;
    Ok(res.rows_affected())
}

async fn delete_customer(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    exec_delete_customer_by_id(&state, &id).await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customerProfiles".to_string(),
    });
    Ok(api_ok_msg("MSG-COM-S01", json!({ "deleted": id })))
}

async fn batch_delete_customers(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<BatchDeleteReq>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    let ids = sanitize_batch_ids(req.ids)?;
    let mut deleted_ids = Vec::with_capacity(ids.len());
    for id in &ids {
        if exec_delete_customer_by_id(&state, id).await? > 0 {
            deleted_ids.push(id.clone());
        }
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customerProfiles".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        json!({
            "deleted_count": deleted_ids.len(),
            "deleted_ids": deleted_ids,
        }),
    ))
}

async fn delete_contract(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("UPDATE bookings SET contract_id = NULL WHERE contract_id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE daily_mileage_settlements SET contract_id = NULL WHERE contract_id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    crate::db::query("DELETE FROM contracts WHERE id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    state.invalidate_fixed_months_cache();
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customers".to_string(),
    });
    Ok(api_ok_msg("MSG-COM-S01", json!({ "deleted": id })))
}

async fn delete_account(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    // Security: Prevent self-deletion and prevent locking out the last active R01 Admin
    if id == auth.0.sub {
        return Err(ApiError::bad_request_detail(
            "MSG-AUTH-E99",
            "Cannot delete your own currently active administrator account.",
        ));
    }
    let target_role: Option<String> =
        crate::db::query_scalar("SELECT role FROM accounts WHERE id = ?")
            .bind(&id)
            .fetch_optional(&state.db)
            .await?;
    if target_role.as_deref() == Some("R01") {
        let active_admins: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM accounts WHERE role = 'R01' AND status = 'ACTIVE' AND id != ?",
        )
        .bind(&id)
        .fetch_one(&state.db)
        .await?;
        if active_admins < 1 {
            return Err(ApiError::bad_request_detail(
                "MSG-AUTH-E99",
                "Cannot delete the last active system administrator.",
            ));
        }
    }
    crate::db::query("UPDATE bookings SET requester_account_id = NULL WHERE requester_account_id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE contracts SET approver_account_id = NULL WHERE approver_account_id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE chat_rooms SET customer_account_id = NULL WHERE customer_account_id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    crate::db::query("UPDATE chat_messages SET sender_account_id = NULL WHERE sender_account_id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    crate::db::query("DELETE FROM accounts WHERE id = ?")
        .bind(&id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "users".to_string(),
    });
    Ok(api_ok_msg("MSG-COM-S01", json!({ "deleted": id })))
}
