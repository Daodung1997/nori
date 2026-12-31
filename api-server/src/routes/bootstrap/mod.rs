use std::collections::{HashMap, HashSet};
use std::sync::Mutex;
use std::time::{Duration as StdDuration, Instant};

static LAST_BOOTSTRAP_HEAL_AT: Mutex<Option<Instant>> = Mutex::new(None);

use axum::{
    extract::State,
    routing::{delete, get, post, put},
    Json, Router,
};
use serde_json::{json, Value};
use sqlx::Row;

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, ApiError, SuccessEnvelope},
    state::AppState,
};

pub mod mobile_sync;
pub mod sync_admin;

pub use mobile_sync::*;
pub use sync_admin::*;

use mobile_sync::{build_mobile_screen_sync_payload, get_mobile_screen_sync};
use sync_admin::{
    batch_delete_customers, batch_delete_drivers, batch_delete_vehicles, delete_account,
    delete_branch, delete_contract, delete_customer, delete_driver, delete_vehicle,
    post_demo_reset, post_demo_reset_operational, post_seed_special_cases, post_validate_unique,
    put_sync_collection,
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/bootstrap", get(get_bootstrap_snapshot))
        .route("/mobile/screen-sync", get(get_mobile_screen_sync))
        .route("/demo/reset", post(post_demo_reset))
        .route("/demo/reset-operational", post(post_demo_reset_operational))
        .route("/demo/seed-special-cases", post(post_seed_special_cases))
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

        let avatar_url = r.try_get::<String, _>("avatar_url").unwrap_or_default();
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
            "avatar_url": avatar_url,
            "avatarUrl": avatar_url,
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
