use std::collections::HashMap;

use axum::{
    extract::{Path, State},
    http::HeaderMap,
    Json,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::Row;
use uuid::Uuid;

use super::build_full_snapshot;
use crate::{
    auth_guard::{extract_client_ip, AuthUser},
    domain::validation::{hash_password, normalize_email, normalize_phone},
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    seed::reset_and_reseed,
    state::{AppState, WsEvent},
};

/// POST /api/v1/demo/reset — Resets & reseeds relational DB (Strictly R01 Admin only)
pub(super) async fn post_demo_reset(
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
pub(super) async fn post_demo_reset_operational(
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

/// POST /api/v1/demo/seed-special-cases — Non-destructively seeds Page-1 showcase cases
/// (Monthly-Off, Driver Leave All/AM/PM, Maintenance Repair/Registry, NEED_SUB, Inspection Expiry, Warmup)
pub(super) async fn post_seed_special_cases(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Value>>, ApiError> {
    auth.require_admin()?;
    let _mutation_guard = state.schedule_mutation_lock.lock().await;
    let today_iso = state.active_today_iso().await;
    let summary =
        crate::seed_operational::ensure_dispatch_special_cases_showcase(&state.db, &today_iso)
            .await?;
    state.invalidate_fixed_months_cache();
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });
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
pub(super) async fn post_validate_unique(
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
pub(super) async fn put_sync_collection(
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

pub(super) async fn delete_branch(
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
pub(super) struct BatchDeleteReq {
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

pub(super) async fn delete_vehicle(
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

pub(super) async fn batch_delete_vehicles(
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

pub(super) async fn delete_driver(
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

pub(super) async fn batch_delete_drivers(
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

pub(super) async fn delete_customer(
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

pub(super) async fn batch_delete_customers(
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

pub(super) async fn delete_contract(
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

pub(super) async fn delete_account(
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
