use axum::{
    extract::{Query, State},
    Json,
};
use serde::Deserialize;
use sqlx::{Postgres, QueryBuilder, Row};

use super::{compute_dispatch_kpi, resolve_or_generate_multi_stop_maps_url};
use crate::{
    auth_guard::AuthUser,
    domain::{
        conflict_snapshot::DispatchConflictSnapshot,
        validation::{
            detect_customer_monthly_off_conflict, detect_passenger_conflict_with_cal_exclusion,
            parse_hhmm, validate_date_range, PassengerConflictInfo,
        },
    },
    error::{api_ok, ApiError, SuccessEnvelope},
    state::AppState,
};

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
pub(super) async fn find_available_vehicles(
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
pub(super) async fn get_dispatch_form_options(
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
            for d_str in explicit_dates.iter().copied() {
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
            if hit.is_none() && !q.is_walk_in.unwrap_or(false) {
                for d_str in explicit_dates.iter().copied() {
                    if let Ok(Some(moff)) = detect_customer_monthly_off_conflict(
                        &state.db,
                        None,
                        q.customer_profile_id.as_deref(),
                        q.requester_account_id.as_deref(),
                        d_str,
                        d_str,
                    )
                    .await
                    {
                        hit = Some(PassengerConflictInfo {
                            booking_no: format!("MOFF:{}", moff.contract_id),
                            date: moff.date,
                            start_time: "00:00".to_string(),
                            end_time: "23:59".to_string(),
                            passenger_name: moff.customer_name,
                            status: "MONTHLY_OFF".to_string(),
                        });
                        break;
                    }
                }
            }
            hit
        } else {
            let mut hit = detect_passenger_conflict_with_cal_exclusion(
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
            .flatten();
            if hit.is_none() && !q.is_walk_in.unwrap_or(false) {
                if let Ok(Some(moff)) = detect_customer_monthly_off_conflict(
                    &state.db,
                    None,
                    q.customer_profile_id.as_deref(),
                    q.requester_account_id.as_deref(),
                    sd,
                    ed,
                )
                .await
                {
                    hit = Some(PassengerConflictInfo {
                        booking_no: format!("MOFF:{}", moff.contract_id),
                        date: moff.date,
                        start_time: "00:00".to_string(),
                        end_time: "23:59".to_string(),
                        passenger_name: moff.customer_name,
                        status: "MONTHLY_OFF".to_string(),
                    });
                }
            }
            hit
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

    let (contract_default_route, contract_default_maps_url) =
        if let Some(cpid) = q.customer_profile_id.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            let req_acc = q.requester_account_id.as_deref().map(str::trim).unwrap_or("");
            let ct_hit = crate::db::query(
                "SELECT ct.fixed_schedule_vi, ct.fixed_maps_url
                 FROM contracts ct
                 WHERE ct.customer_profile_id = ?
                   AND COALESCE(BTRIM(ct.fixed_schedule_vi), '') != ''
                 ORDER BY
                   CASE
                     WHEN ? != '' AND EXISTS (
                         SELECT 1 FROM contract_assigned_accounts ca
                         WHERE ca.contract_id = ct.id AND ca.account_id = ?
                     ) THEN 0
                     ELSE 1
                   END ASC,
                   REPLACE(ct.created_at, 'T', ' ') DESC,
                   LENGTH(ct.id) DESC,
                   ct.id DESC
                 LIMIT 1",
            )
            .bind(cpid)
            .bind(req_acc)
            .bind(req_acc)
            .fetch_optional(&state.db)
            .await
            .ok()
            .flatten();

            if let Some(r) = ct_hit {
                let rt: String = r.try_get::<String, _>("fixed_schedule_vi").unwrap_or_default();
                let mp_raw: String = r.try_get::<String, _>("fixed_maps_url").unwrap_or_default();
                let mp = resolve_or_generate_multi_stop_maps_url(Some(mp_raw.as_str()), &rt);
                (rt, mp)
            } else {
                (String::new(), String::new())
            }
        } else {
            (String::new(), String::new())
        };

    Ok(api_ok(serde_json::json!({
        "corp_profiles": corp_profiles,
        "ind_profiles": ind_profiles,
        "corp_members": corp_members,
        "available_drivers": available_drivers,
        "available_vehicles": available_vehicles,
        "passenger_conflict": passenger_conflict,
        "contract_default_route": contract_default_route,
        "contract_default_maps_url": contract_default_maps_url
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

pub(super) async fn get_dispatch_select_options(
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
