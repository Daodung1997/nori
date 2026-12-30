use axum::{
    extract::{Path, Query, State},
    routing::{get, post},
    Json, Router,
};
use chrono::{NaiveDate, Utc};
use serde::{Deserialize, Serialize};
use sqlx::Row;
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    domain::{
        compact_ids::{
            next_account_id_for_role, next_compact_entity_id, next_individual_customer_code,
        },
        email_templates::send_and_log_email,
        validation::{
            check_booking_conflicts, ensure_account_unique, hash_password, normalize_email,
            normalize_phone, parse_date, resolve_branch_id, validate_password_level1,
            BookingConflictParams,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/customers", get(list_customers).post(create_customer))
        .route("/customers/{id}", get(get_customer_detail).put(update_customer))
        .route(
            "/accounts/customers",
            get(list_customer_accounts).post(create_customer_account),
        )
        .route(
            "/accounts/customers/{id}",
            get(get_customer_account).patch(update_customer_account),
        )
        .route(
            "/accounts/admins",
            get(list_admin_accounts).post(create_admin_account),
        )
        .route(
            "/accounts/admins/{id}",
            get(get_admin_account).patch(update_admin_account),
        )
        .route("/corporate/approvals", get(list_corporate_approvals))
        .route(
            "/corporate/member-requests/{id}/review",
            post(review_member_request),
        )
        .route(
            "/corporate/booking-requests/{id}/review",
            post(review_booking_request),
        )
}

#[derive(Deserialize)]
pub struct CustomerListQuery {
    pub profile_type: Option<String>, // corp | individual
    pub rental_model: Option<String>, // fixed | shared | spot
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize)]
pub struct CustomerProfileDto {
    pub id: String,
    pub profile_type: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub code: String,
    pub name: String,
    pub contact_info: String,
    pub phone: String,
    pub email: String,
    pub address: String,
    pub general_note: String,
    pub driver_notes_vi: String,
    pub driver_notes_ja: String,
    pub driver_notes_en: String,
    pub contract_count: i64,
    pub account_count: i64,
    pub has_expiring: bool,
    pub has_expired: bool,
}

fn compute_contract_state(
    rental_model: &str,
    start_date: &str,
    end_date: &str,
    today: NaiveDate,
) -> (&'static str, Option<i64>) {
    if rental_model.eq_ignore_ascii_case("SPOT") {
        return ("spot", None);
    }
    if let Ok(sd) = parse_date(start_date) {
        if today < sd {
            return ("upcoming", None);
        }
    }
    if end_date.trim().is_empty() {
        return ("active", None);
    }
    if let Ok(ed) = parse_date(end_date) {
        let diff = (ed - today).num_days();
        if diff < 0 {
            return ("expired", Some(diff));
        }
        if diff <= 30 {
            return ("expiring", Some(diff));
        }
        return ("active", Some(diff));
    }
    ("active", None)
}

async fn list_customers(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<CustomerListQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let ptype_filter = match q.profile_type.as_deref().unwrap_or("").trim().to_lowercase().as_str() {
        "corp" => "CORP".to_string(),
        "individual" => "INDIVIDUAL".to_string(),
        _ => String::new(),
    };
    let model_filter = q.rental_model.unwrap_or_default().trim().to_uppercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let today_iso = state.active_today_iso().await;
    let today = parse_date(&today_iso).unwrap_or_else(|_| {
        NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid date")
    });

    let where_sql = "
        FROM customer_profiles c
        WHERE (? = '' OR c.profile_type = ?)
          AND (
              ? = ''
              OR EXISTS (
                  SELECT 1 FROM contracts ct
                  WHERE ct.customer_profile_id = c.id AND UPPER(ct.rental_model) = ?
              )
              OR (? = 'SPOT' AND c.profile_type = 'INDIVIDUAL' AND NOT EXISTS (
                  SELECT 1 FROM contracts ct WHERE ct.customer_profile_id = c.id
              ))
          )
          AND (
              ? = ''
              OR LOWER(c.code) LIKE ?
              OR LOWER(c.name) LIKE ?
              OR LOWER(c.contact_info) LIKE ?
              OR LOWER(c.phone) LIKE ?
              OR c.phone_bidx = ?
              OR c.phone_last4_bidx = ?
              OR LOWER(c.email) LIKE ?
              OR LOWER(c.address) LIKE ?
              OR EXISTS (
                  SELECT 1 FROM accounts a
                  WHERE a.customer_profile_id = c.id
                    AND (LOWER(a.full_name) LIKE ? OR LOWER(a.phone) LIKE ? OR a.phone_bidx = ? OR a.phone_last4_bidx = ?)
              )
          )
    ";

    let (kw_phone_bidx, kw_phone_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let (total, rows) = tokio::try_join!(
        crate::db::query_scalar::<_, i64>(&format!("SELECT COUNT(*) {}", where_sql))
            .bind(&ptype_filter)
            .bind(&ptype_filter)
            .bind(&model_filter)
            .bind(&model_filter)
            .bind(&model_filter)
            .bind(&kw)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_phone_bidx)
            .bind(&kw_phone_l4)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_phone_bidx)
            .bind(&kw_phone_l4)
            .fetch_one(&state.db),
        crate::db::query(&format!(
            "SELECT c.*,
                    (SELECT COUNT(*) FROM contracts ct WHERE ct.customer_profile_id = c.id) AS contract_count,
                    (SELECT COUNT(*) FROM accounts a WHERE a.customer_profile_id = c.id) AS account_count,
                    (SELECT a.phone FROM accounts a WHERE a.customer_profile_id = c.id ORDER BY a.role ASC LIMIT 1) AS first_acc_phone,
                    (SELECT a.email FROM accounts a WHERE a.customer_profile_id = c.id ORDER BY a.role ASC LIMIT 1) AS first_acc_email
             {}
             ORDER BY REPLACE(c.created_at, 'T', ' ') DESC, LENGTH(c.id) DESC, c.id DESC
             LIMIT ? OFFSET ?",
            where_sql
        ))
        .bind(&ptype_filter)
        .bind(&ptype_filter)
        .bind(&model_filter)
        .bind(&model_filter)
        .bind(&model_filter)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_phone_bidx)
        .bind(&kw_phone_l4)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_phone_bidx)
        .bind(&kw_phone_l4)
        .bind(per_page)
        .bind(offset)
        .fetch_all(&state.db),
    )?;

    let cprof_ids: Vec<String> = rows.iter().map(|r| r.get::<String, _>("id")).collect();
    let all_ct_dates = if cprof_ids.is_empty() {
        Vec::new()
    } else {
        sqlx::query(
            "SELECT customer_profile_id, rental_model, start_date, end_date
             FROM contracts
             WHERE customer_profile_id = ANY($1)",
        )
        .bind(&cprof_ids)
        .fetch_all(&state.db)
        .await?
    };

    let mut ct_flags_by_cprof: std::collections::HashMap<String, (bool, bool)> =
        std::collections::HashMap::new();
    for ct in all_ct_dates {
        let cpid: String = ct.get("customer_profile_id");
        let (st_code, _) = compute_contract_state(
            &ct.get::<String, _>("rental_model"),
            &ct.get::<String, _>("start_date"),
            &ct.get::<String, _>("end_date"),
            today,
        );
        let entry = ct_flags_by_cprof.entry(cpid).or_insert((false, false));
        if st_code == "expiring" {
            entry.0 = true;
        } else if st_code == "expired" {
            entry.1 = true;
        }
    }

    let mut items = Vec::with_capacity(rows.len());
    for r in rows {
        let cid: String = r.get("id");
        let ptype: String = r.get("profile_type");
        let kind = if ptype == "INDIVIDUAL" { "individual" } else { "corp" }.to_string();
        let (has_expiring, has_expired) = ct_flags_by_cprof.get(&cid).copied().unwrap_or((false, false));

        let raw_phone = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone"));
        let raw_email: String = r.get("email");
        let phone = if !raw_phone.is_empty() {
            raw_phone
        } else {
            r.get::<Option<String>, _>("first_acc_phone")
                .map(|p| crate::domain::crypto_vault::decrypt_phone(&p))
                .unwrap_or_default()
        };
        let email = if !raw_email.is_empty() {
            raw_email
        } else {
            r.get::<Option<String>, _>("first_acc_email").unwrap_or_default()
        };

        items.push(CustomerProfileDto {
            id: cid,
            profile_type: ptype,
            kind,
            code: r.get("code"),
            name: r.get("name"),
            contact_info: r.get("contact_info"),
            phone,
            email,
            address: r.get("address"),
            general_note: r.get("general_note"),
            driver_notes_vi: r.get("driver_notes_vi"),
            driver_notes_ja: r.get("driver_notes_ja"),
            driver_notes_en: r.get("driver_notes_en"),
            contract_count: r.get("contract_count"),
            account_count: r.get("account_count"),
            has_expiring,
            has_expired,
        });
    }

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

#[derive(Deserialize)]
pub struct CustomerDetailQuery {
    pub contracts_page: Option<i64>,
    pub contracts_per_page: Option<i64>,
    pub accounts_page: Option<i64>,
    pub accounts_per_page: Option<i64>,
}

/// SCR_WEB_009-1 — Flat 3-Block Customer Detail with 2 independent SQL pagination controls (accepts ID or Code)
async fn get_customer_detail(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id_or_code): Path<String>,
    Query(q): Query<CustomerDetailQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let row = crate::db::query(
        "SELECT c.*,
                (SELECT COUNT(*) FROM contracts ct WHERE ct.customer_profile_id = c.id) AS contract_count,
                (SELECT COUNT(*) FROM accounts a WHERE a.customer_profile_id = c.id) AS account_count,
                (SELECT a.phone FROM accounts a WHERE a.customer_profile_id = c.id ORDER BY a.role ASC LIMIT 1) AS first_acc_phone,
                (SELECT a.email FROM accounts a WHERE a.customer_profile_id = c.id ORDER BY a.role ASC LIMIT 1) AS first_acc_email,
                (SELECT a.id FROM accounts a WHERE a.customer_profile_id = c.id ORDER BY a.role ASC LIMIT 1) AS primary_user_id
         FROM customer_profiles c
         WHERE c.id = ? OR UPPER(c.code) = UPPER(?)
         LIMIT 1",
    )
    .bind(&id_or_code)
    .bind(&id_or_code)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Customer profile not found"))?;

    let today_iso = state.active_today_iso().await;
    let today = parse_date(&today_iso).unwrap_or_else(|_| {
        NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid date")
    });

    let prof_id: String = row.get("id");
    let ptype: String = row.get("profile_type");
    let kind = if ptype == "INDIVIDUAL" { "individual" } else { "corp" }.to_string();
    let raw_phone = crate::domain::crypto_vault::decrypt_phone(&row.get::<String, _>("phone"));
    let raw_email: String = row.get("email");
    let phone = if !raw_phone.is_empty() {
        raw_phone
    } else {
        row.get::<Option<String>, _>("first_acc_phone")
            .map(|p| crate::domain::crypto_vault::decrypt_phone(&p))
            .unwrap_or_default()
    };
    let email = if !raw_email.is_empty() {
        raw_email
    } else {
        row.get::<Option<String>, _>("first_acc_email").unwrap_or_default()
    };
    let contract_count: i64 = row.get("contract_count");
    let account_count: i64 = row.get("account_count");
    let active_staff_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM accounts WHERE customer_profile_id = ? AND status = 'ACTIVE'",
    )
    .bind(&prof_id)
    .fetch_one(&state.db)
    .await?;

    let c_page = q.contracts_page.unwrap_or(1).max(1);
    let c_per = q.contracts_per_page.unwrap_or(10).clamp(1, 100);
    let c_offset = (c_page - 1) * c_per;

    let ct_rows = crate::db::query(
        "SELECT ct.*,
                v.plate_no,
                da.full_name AS driver_name,
                ap.full_name AS approver_name
         FROM contracts ct
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
         LEFT JOIN accounts da ON da.id = dp.account_id
         LEFT JOIN accounts ap ON ap.id = ct.approver_account_id
         WHERE ct.customer_profile_id = ?
         ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC LIMIT ? OFFSET ?",
    )
    .bind(&prof_id)
    .bind(c_per)
    .bind(c_offset)
    .fetch_all(&state.db)
    .await?;

    let mut contracts = Vec::new();
    for r in ct_rows {
        let cid: String = r.get("id");
        let rmodel: String = r.get("rental_model");
        let sdate: String = r.get("start_date");
        let edate: String = r.get("end_date");
        let (state_code, days_left) = compute_contract_state(&rmodel, &sdate, &edate, today);

        let weekdays: Vec<String> = r
            .get::<String, _>("operating_weekdays_csv")
            .split(',')
            .map(|s| s.trim().to_lowercase())
            .filter(|s| !s.is_empty())
            .collect();

        let assigned_users: Vec<serde_json::Value> = crate::db::query(
            "SELECT a.id, a.full_name FROM contract_assigned_accounts ca
             JOIN accounts a ON a.id = ca.account_id
             WHERE ca.contract_id = ?",
        )
        .bind(&cid)
        .fetch_all(&state.db)
        .await?
        .into_iter()
        .map(|u| {
            serde_json::json!({
                "id": u.get::<String, _>("id"),
                "name": u.get::<String, _>("full_name"),
            })
        })
        .collect();

        let fixed_route: String = r
            .try_get::<String, _>("fixed_schedule_vi")
            .unwrap_or_default();
        let raw_maps: String = r
            .try_get::<String, _>("fixed_maps_url")
            .unwrap_or_default();
        let eff_maps = if !raw_maps.trim().is_empty() {
            raw_maps.trim().to_string()
        } else if !fixed_route.trim().is_empty() {
            crate::routes::dispatch::resolve_or_generate_multi_stop_maps_url(None, &fixed_route)
        } else {
            String::new()
        };

        contracts.push(serde_json::json!({
            "id": cid,
            "name": r.get::<String, _>("name"),
            "model": rmodel.to_lowercase(),
            "rental_model": rmodel,
            "start_date": sdate,
            "end_date": edate,
            "weekdays": weekdays,
            "fixed_start_time": r.get::<String, _>("fixed_start_time"),
            "fixed_end_time": r.get::<String, _>("fixed_end_time"),
            "default_route": fixed_route,
            "default_maps_url": eff_maps,
            "daily_km_limit": r.get::<i64, _>("daily_km_limit"),
            "excess_km_rate_vnd": r.get::<i64, _>("excess_km_rate_vnd"),
            "contract_note": r.get::<String, _>("contract_note"),
            "plate_no": r.get::<Option<String>, _>("plate_no"),
            "driver_name": r.get::<Option<String>, _>("driver_name"),
            "approver_name": r.get::<Option<String>, _>("approver_name"),
            "assigned_users": assigned_users,
            "active_staff_count": active_staff_count,
            "state_code": state_code,
            "days_left": days_left,
        }));
    }

    let a_page = q.accounts_page.unwrap_or(1).max(1);
    let a_per = q.accounts_per_page.unwrap_or(10).clamp(1, 100);
    let a_offset = (a_page - 1) * a_per;

    let acc_rows = crate::db::query(
        "SELECT id, role, full_name, phone, email, dept_vi, dept_ja, dept_en, ui_lang, status
         FROM accounts
         WHERE customer_profile_id = ?
         ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC LIMIT ? OFFSET ?",
    )
    .bind(&prof_id)
    .bind(a_per)
    .bind(a_offset)
    .fetch_all(&state.db)
    .await?;

    let mut accounts = Vec::new();
    for r in acc_rows {
        let uid: String = r.get("id");
        let st_upper: String = r.get("status");
        let linked: Vec<serde_json::Value> = crate::db::query(
            "SELECT ct.id, ct.rental_model FROM contracts ct
             WHERE ct.customer_profile_id = ?
               AND (
                   (ct.rental_model = 'SHARED' AND (ct.approver_account_id = ? OR ? = 'ACTIVE'))
                   OR EXISTS (SELECT 1 FROM contract_assigned_accounts ca WHERE ca.contract_id = ct.id AND ca.account_id = ?)
               )
             ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC",
        )
        .bind(&prof_id)
        .bind(&uid)
        .bind(&st_upper)
        .bind(&uid)
        .fetch_all(&state.db)
        .await?
        .into_iter()
        .map(|lc| {
            serde_json::json!({
                "id": lc.get::<String, _>("id"),
                "model": lc.get::<String, _>("rental_model").to_lowercase(),
            })
        })
        .collect();

        accounts.push(serde_json::json!({
            "id": uid,
            "role": r.get::<String, _>("role"),
            "name": r.get::<String, _>("full_name"),
            "full_name": r.get::<String, _>("full_name"),
            "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
            "email": r.get::<String, _>("email"),
            "dept_vi": r.get::<String, _>("dept_vi"),
            "dept_ja": r.get::<String, _>("dept_ja"),
            "dept_en": r.get::<String, _>("dept_en"),
            "ui_lang": r.get::<String, _>("ui_lang"),
            "status": st_upper.to_lowercase(),
            "linked_contracts": linked,
        }));
    }

    let approver_accounts: Vec<serde_json::Value> = crate::db::query(
        "SELECT id, full_name, phone, email, COALESCE(dept_vi, '') AS dept_vi, status
         FROM accounts
         WHERE customer_profile_id = ? AND role = 'R03' AND status != 'LOCKED'
         ORDER BY CASE WHEN status = 'ACTIVE' THEN 0 ELSE 1 END ASC,
                  REPLACE(created_at, 'T', ' ') ASC, id ASC",
    )
    .bind(&prof_id)
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|ar| {
        serde_json::json!({
            "id": ar.get::<String, _>("id"),
            "name": ar.get::<String, _>("full_name"),
            "phone": crate::domain::crypto_vault::decrypt_phone(&ar.get::<String, _>("phone")),
            "email": ar.get::<String, _>("email"),
            "dept_vi": ar.get::<String, _>("dept_vi"),
            "status": ar.get::<String, _>("status").to_lowercase(),
        })
    })
    .collect();

    Ok(api_ok(serde_json::json!({
        "approver_accounts": approver_accounts,
        "profile": {
            "id": prof_id,
            "profile_type": ptype,
            "type": kind,
            "code": row.get::<String, _>("code"),
            "name": row.get::<String, _>("name"),
            "contact_info": row.get::<String, _>("contact_info"),
            "phone": phone,
            "email": email,
            "address": row.get::<String, _>("address"),
            "general_note": row.get::<String, _>("general_note"),
            "driver_notes_vi": row.get::<String, _>("driver_notes_vi"),
            "driver_notes_ja": row.get::<String, _>("driver_notes_ja"),
            "driver_notes_en": row.get::<String, _>("driver_notes_en"),
            "primary_user_id": row.get::<Option<String>, _>("primary_user_id"),
            "contract_count": contract_count,
            "account_count": account_count,
            "active_staff_count": active_staff_count,
        },
        "contracts_block": {
            "page": c_page,
            "per_page": c_per,
            "total": contract_count,
            "items": contracts
        },
        "accounts_block": {
            "page": a_page,
            "per_page": a_per,
            "total": account_count,
            "items": accounts
        }
    })))
}

#[derive(Deserialize)]
pub struct UpsertCustomerReq {
    pub profile_type: String,
    pub code: String,
    pub name: String,
    pub contact_info: Option<String>,
    pub phone: Option<String>,
    pub email: Option<String>,
    pub address: Option<String>,
    pub general_note: Option<String>,
    pub driver_notes_vi: Option<String>,
    pub driver_notes_ja: Option<String>,
    pub driver_notes_en: Option<String>,
    #[serde(default)]
    pub create_individual_account: bool,
    #[serde(default)]
    pub manager_full_name: Option<String>,
    #[serde(default)]
    pub manager_dept_vi: Option<String>,
    #[serde(default)]
    pub skip_initial_corp_manager: bool,
    pub initial_password: Option<String>,
    pub ui_lang: Option<String>,
}

fn extract_contact_person_name(contact_info: &str) -> Option<String> {
    let raw = contact_info.trim();
    if raw.is_empty() {
        return None;
    }
    let first_seg = raw
        .split(['·', '|', '/', ';'])
        .next()
        .unwrap_or("")
        .trim();
    let cleaned: String = first_seg
        .chars()
        .filter(|c| !c.is_ascii_digit())
        .collect::<String>()
        .trim_matches(|c: char| c.is_whitespace() || c == '-' || c == ':' || c == ',')
        .trim()
        .to_string();
    if cleaned.chars().count() >= 2 && !cleaned.contains('@') {
        Some(cleaned)
    } else {
        None
    }
}

fn extract_phone_candidate_from_text(text: &str) -> Option<String> {
    let mut run = String::new();
    for ch in text.chars() {
        if ch.is_ascii_digit() {
            run.push(ch);
        } else if (ch == ' ' || ch == '-' || ch == '.') && !run.is_empty() {
            continue;
        } else {
            if (9..=11).contains(&run.len()) && run.starts_with('0') {
                return Some(run);
            }
            run.clear();
        }
    }
    if (9..=11).contains(&run.len()) && run.starts_with('0') {
        Some(run)
    } else {
        None
    }
}

async fn resolve_or_generate_corp_manager_phone(
    pool: &sqlx::PgPool,
    explicit_phone: Option<&str>,
    contact_info: Option<&str>,
) -> Result<String, ApiError> {
    if let Some(p) = explicit_phone.map(str::trim).filter(|s| !s.is_empty()) {
        return normalize_phone(p);
    }
    if let Some(cand) = contact_info.and_then(extract_phone_candidate_from_text) {
        if let Ok(norm) = normalize_phone(&cand) {
            let bidx = crate::domain::crypto_vault::phone_blind_index(&norm);
            let exists: Option<String> = crate::db::query_scalar(
                "SELECT id FROM accounts WHERE ((? != '' AND phone_bidx = ?) OR phone = ?) LIMIT 1",
            )
            .bind(&bidx)
            .bind(&bidx)
            .bind(&norm)
            .fetch_optional(pool)
            .await?;
            if exists.is_none() {
                return Ok(norm);
            }
        }
    }
    let base_count: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM accounts")
        .fetch_one(pool)
        .await
        .unwrap_or(100);
    for step in 0..10_000_i64 {
        let num = 98_100_000_i64 + ((base_count + step) % 899_999);
        let candidate = format!("0{}", num);
        let bidx = crate::domain::crypto_vault::phone_blind_index(&candidate);
        let exists: Option<String> = crate::db::query_scalar(
            "SELECT id FROM accounts WHERE ((? != '' AND phone_bidx = ?) OR phone = ?) LIMIT 1",
        )
        .bind(&bidx)
        .bind(&bidx)
        .bind(&candidate)
        .fetch_optional(pool)
        .await?;
        if exists.is_none() {
            return Ok(candidate);
        }
    }
    Err(ApiError::bad_request("MSG-COM-E04"))
}

async fn resolve_or_generate_corp_manager_email(
    pool: &sqlx::PgPool,
    corp_code: &str,
    explicit_email: Option<&str>,
) -> Result<String, ApiError> {
    if let Some(e) = explicit_email.map(str::trim).filter(|s| !s.is_empty()) {
        return normalize_email(e);
    }
    let mut slug: String = corp_code
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() {
                c.to_ascii_lowercase()
            } else {
                '-'
            }
        })
        .collect();
    while slug.contains("--") {
        slug = slug.replace("--", "-");
    }
    let slug = slug.trim_matches('-');
    let safe_slug = if slug.is_empty() { "corp" } else { slug };
    for idx in 0..1_000_u32 {
        let candidate = if idx == 0 {
            format!("manager.{}@corp.nori-car.vn", safe_slug)
        } else {
            format!("manager.{}.{}@corp.nori-car.vn", safe_slug, idx + 1)
        };
        let exists: Option<String> =
            crate::db::query_scalar("SELECT id FROM accounts WHERE LOWER(email) = ? LIMIT 1")
                .bind(&candidate)
                .fetch_optional(pool)
                .await?;
        if exists.is_none() {
            return Ok(candidate);
        }
    }
    Err(ApiError::bad_request("MSG-COM-E03"))
}

async fn create_customer(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertCustomerReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if req.name.trim().is_empty() || req.code.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let ptype = if req.profile_type.eq_ignore_ascii_case("INDIVIDUAL") {
        "INDIVIDUAL"
    } else {
        "CORP"
    };
    let code = if ptype == "INDIVIDUAL"
        && (req.code.trim().is_empty()
            || (req.code.trim().to_uppercase().starts_with("IND-")
                && req.code.trim().len() >= 9))
    {
        next_individual_customer_code(&state.db).await?
    } else {
        req.code.trim().to_uppercase()
    };
    let code_clash: Option<String> =
        crate::db::query_scalar("SELECT id FROM customer_profiles WHERE UPPER(code) = ? LIMIT 1")
            .bind(&code)
            .fetch_optional(&state.db)
            .await?;
    if code_clash.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E08", "Duplicate customer code"));
    }
    let prof_id = next_compact_entity_id(&state.db, "customer_profiles", "CP-", 2).await?;
    let dn_vi = req.driver_notes_vi.as_deref().unwrap_or("");
    let dn_ja = req.driver_notes_ja.as_deref().unwrap_or(dn_vi);
    let dn_en = req.driver_notes_en.as_deref().unwrap_or(dn_vi);

    let mut created_acc_id: Option<String> = None;
    let mut created_acc_role: Option<String> = None;
    let mut created_acc_name: Option<String> = None;
    let mut created_acc_phone: Option<String> = None;
    let mut email_delivery_status: Option<String> = None;
    let mut recipient_email_out: Option<String> = None;

    if ptype == "INDIVIDUAL" && req.create_individual_account {
        let phone = normalize_phone(req.phone.as_deref().unwrap_or(""))?;
        let email = normalize_email(req.email.as_deref().unwrap_or(""))?;
        let init_pw = match req.initial_password.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            Some(custom) => custom.to_string(),
            None => crate::domain::validation::generate_initial_password(),
        };
        validate_password_level1(&init_pw)?;
        ensure_account_unique(&state.db, None, &phone, &email, None).await?;
        let enc_phone = crate::domain::crypto_vault::encrypt_phone(&phone)?;
        let p_bidx = crate::domain::crypto_vault::phone_blind_index(&phone);
        let p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(&phone);

        crate::db::query(
            "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, phone_bidx, phone_last4_bidx, email, address, general_note, driver_notes_vi, driver_notes_ja, driver_notes_en)
             VALUES (?, ?, ?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?)",
        )
        .bind(&prof_id)
        .bind(ptype)
        .bind(&code)
        .bind(req.name.trim())
        .bind(req.contact_info.as_deref().unwrap_or(req.name.trim()))
        .bind(&enc_phone)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(&email)
        .bind(req.address.as_deref().unwrap_or(""))
        .bind(req.general_note.as_deref().unwrap_or(""))
        .bind(dn_vi)
        .bind(dn_ja)
        .bind(dn_en)
        .execute(&state.db)
        .await?;

        let acc_id = next_account_id_for_role(&state.db, "R05").await?;
        let pw_hash = hash_password(&init_pw)?;
        let lang = match req.ui_lang.as_deref() {
            Some("ja") => "ja",
            Some("en") => "en",
            _ => "vi",
        };

        crate::db::query(
            "INSERT INTO accounts (id, role, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, customer_profile_id, dept_vi, dept_ja, dept_en, ui_lang, status)
             VALUES (?, 'R05', ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, 'Khách hàng cá nhân', '個人顧客', 'Individual Customer', ?, 'ACTIVE')",
        )
        .bind(&acc_id)
        .bind(&enc_phone)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(&email)
        .bind(&pw_hash)
        .bind(req.name.trim())
        .bind(&prof_id)
        .bind(lang)
        .execute(&state.db)
        .await?;

        let login_key = format!("{} / {}", phone, email);
        let mail = send_and_log_email(
            &state.db,
            "EML_AUTH_003",
            &email,
            lang,
            &acc_id,
            &[
                ("full_name", req.name.trim()),
                ("login_key", &login_key),
                ("temp_password", &init_pw),
            ],
        )
        .await?;

        email_delivery_status = Some(mail.delivery_status);
        recipient_email_out = Some(email);
        created_acc_id = Some(acc_id);
        created_acc_role = Some("R05".to_string());
        created_acc_name = Some(req.name.trim().to_string());
        created_acc_phone = Some(phone);
    } else if ptype == "CORP" && !req.skip_initial_corp_manager {
        let mgr_name = req
            .manager_full_name
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToOwned::to_owned)
            .or_else(|| req.contact_info.as_deref().and_then(extract_contact_person_name))
            .unwrap_or_else(|| format!("Quản lý {}", req.name.trim()));
        let custom_dept = req
            .manager_dept_vi
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let (dept_vi, dept_ja, dept_en) = match custom_dept {
            Some(d) => (d, d, d),
            None => (
                "Phòng Hành chính - Quản lý",
                "総務・車両管理担当",
                "Admin & Fleet Manager",
            ),
        };
        let phone = resolve_or_generate_corp_manager_phone(
            &state.db,
            req.phone.as_deref(),
            req.contact_info.as_deref(),
        )
        .await?;
        let email = resolve_or_generate_corp_manager_email(
            &state.db,
            &code,
            req.email.as_deref(),
        )
        .await?;
        let init_pw = match req.initial_password.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            Some(custom) => custom.to_string(),
            None => crate::domain::validation::generate_initial_password(),
        };
        validate_password_level1(&init_pw)?;
        ensure_account_unique(&state.db, None, &phone, &email, None).await?;

        let stored_contact = match req.contact_info.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
            Some(c) => c.to_string(),
            None => format!("{} · {}", mgr_name, phone),
        };
        let enc_phone = crate::domain::crypto_vault::encrypt_phone(&phone)?;
        let p_bidx = crate::domain::crypto_vault::phone_blind_index(&phone);
        let p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(&phone);

        crate::db::query(
            "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, phone_bidx, phone_last4_bidx, email, address, general_note, driver_notes_vi, driver_notes_ja, driver_notes_en)
             VALUES (?, ?, ?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?)",
        )
        .bind(&prof_id)
        .bind(ptype)
        .bind(&code)
        .bind(req.name.trim())
        .bind(&stored_contact)
        .bind(&enc_phone)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(&email)
        .bind(req.address.as_deref().unwrap_or(""))
        .bind(req.general_note.as_deref().unwrap_or(""))
        .bind(dn_vi)
        .bind(dn_ja)
        .bind(dn_en)
        .execute(&state.db)
        .await?;

        let acc_id = next_account_id_for_role(&state.db, "R03").await?;
        let pw_hash = hash_password(&init_pw)?;
        let lang = match req.ui_lang.as_deref() {
            Some("ja") => "ja",
            Some("en") => "en",
            _ => "vi",
        };

        crate::db::query(
            "INSERT INTO accounts (id, role, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, customer_profile_id, dept_vi, dept_ja, dept_en, ui_lang, status)
             VALUES (?, 'R03', ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE')",
        )
        .bind(&acc_id)
        .bind(&enc_phone)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(&email)
        .bind(&pw_hash)
        .bind(&mgr_name)
        .bind(&prof_id)
        .bind(dept_vi)
        .bind(dept_ja)
        .bind(dept_en)
        .bind(lang)
        .execute(&state.db)
        .await?;

        let has_explicit_email = req
            .email
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .is_some();
        if has_explicit_email {
            let login_key = format!("{} / {}", phone, email);
            let mail = send_and_log_email(
                &state.db,
                "EML_AUTH_003",
                &email,
                lang,
                &acc_id,
                &[
                    ("full_name", &mgr_name),
                    ("login_key", &login_key),
                    ("temp_password", &init_pw),
                ],
            )
            .await?;
            email_delivery_status = Some(mail.delivery_status);
        }

        recipient_email_out = Some(email);
        created_acc_id = Some(acc_id);
        created_acc_role = Some("R03".to_string());
        created_acc_name = Some(mgr_name);
        created_acc_phone = Some(phone);
    } else {
        let raw_ph = req.phone.as_deref().unwrap_or("").trim();
        let enc_ph = crate::domain::crypto_vault::encrypt_phone(raw_ph)?;
        let p_bidx = crate::domain::crypto_vault::phone_blind_index(raw_ph);
        let p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(raw_ph);
        crate::db::query(
            "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, phone_bidx, phone_last4_bidx, email, address, general_note, driver_notes_vi, driver_notes_ja, driver_notes_en)
             VALUES (?, ?, ?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?)",
        )
        .bind(&prof_id)
        .bind(ptype)
        .bind(&code)
        .bind(req.name.trim())
        .bind(req.contact_info.as_deref().unwrap_or(""))
        .bind(&enc_ph)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(req.email.as_deref().unwrap_or(""))
        .bind(req.address.as_deref().unwrap_or(""))
        .bind(req.general_note.as_deref().unwrap_or(""))
        .bind(dn_vi)
        .bind(dn_ja)
        .bind(dn_en)
        .execute(&state.db)
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customerProfiles".to_string(),
    });
    if created_acc_id.is_some() {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "users".to_string(),
        });
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "customer_profile_id": prof_id,
            "code": code,
            "created_account_id": created_acc_id,
            "created_account_role": created_acc_role,
            "created_account_name": created_acc_name,
            "created_account_phone": created_acc_phone,
            "email_delivery_status": email_delivery_status,
            "recipient_email": recipient_email_out
        }),
    ))
}

async fn update_customer(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpsertCustomerReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if req.name.trim().is_empty() || req.code.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let code = req.code.trim().to_uppercase();
    let code_clash: Option<String> = crate::db::query_scalar(
        "SELECT id FROM customer_profiles WHERE UPPER(code) = ? AND id != ? LIMIT 1",
    )
    .bind(&code)
    .bind(&id)
    .fetch_optional(&state.db)
    .await?;
    if code_clash.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E08", "Duplicate customer code"));
    }

    let existing = crate::db::query(
        "SELECT profile_type, phone, email, driver_notes_vi, driver_notes_ja, driver_notes_en
         FROM customer_profiles WHERE id = ?",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Customer profile not found"))?;

    let ptype: String = existing.get("profile_type");
    let cur_phone = crate::domain::crypto_vault::decrypt_phone(&existing.get::<String, _>("phone"));
    let cur_email: String = existing.get("email");
    let cur_dn_vi: String = existing.get("driver_notes_vi");
    let cur_dn_ja: String = existing.get("driver_notes_ja");
    let cur_dn_en: String = existing.get("driver_notes_en");

    let eff_phone = match req.phone.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(p) => normalize_phone(p)?,
        None => cur_phone,
    };
    let enc_eff_phone = crate::domain::crypto_vault::encrypt_phone(&eff_phone)?;
    let eff_p_bidx = crate::domain::crypto_vault::phone_blind_index(&eff_phone);
    let eff_p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(&eff_phone);
    let eff_email = match req.email.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(e) => normalize_email(e)?,
        None => cur_email,
    };

    let dn_vi = req.driver_notes_vi.as_deref().unwrap_or(&cur_dn_vi);
    let dn_ja = req
        .driver_notes_ja
        .as_deref()
        .unwrap_or(if dn_vi == cur_dn_vi { &cur_dn_ja } else { dn_vi });
    let dn_en = req
        .driver_notes_en
        .as_deref()
        .unwrap_or(if dn_vi == cur_dn_vi { &cur_dn_en } else { dn_vi });

    if ptype == "INDIVIDUAL" {
        if let Some(acc_id) = crate::db::query_scalar::<_, String>(
            "SELECT id FROM accounts WHERE customer_profile_id = ? AND role = 'R05' LIMIT 1",
        )
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        {
            if !eff_phone.is_empty() && !eff_email.is_empty() {
                ensure_account_unique(&state.db, None, &eff_phone, &eff_email, Some(&acc_id))
                    .await?;
                crate::db::query(
                    "UPDATE accounts SET full_name = ?, phone = ?, phone_bidx = NULLIF(?, ''), phone_last4_bidx = NULLIF(?, ''), email = ? WHERE id = ?",
                )
                .bind(req.name.trim())
                .bind(&enc_eff_phone)
                .bind(&eff_p_bidx)
                .bind(&eff_p_l4_bidx)
                .bind(&eff_email)
                .bind(&acc_id)
                .execute(&state.db)
                .await?;
            }
        }
    }

    crate::db::query(
        "UPDATE customer_profiles
         SET code = ?, name = ?, contact_info = ?, phone = ?, phone_bidx = NULLIF(?, ''), phone_last4_bidx = NULLIF(?, ''), email = ?, address = ?,
             general_note = ?, driver_notes_vi = ?, driver_notes_ja = ?, driver_notes_en = ?
         WHERE id = ?",
    )
    .bind(&code)
    .bind(req.name.trim())
    .bind(req.contact_info.as_deref().unwrap_or(""))
    .bind(&enc_eff_phone)
    .bind(&eff_p_bidx)
    .bind(&eff_p_l4_bidx)
    .bind(&eff_email)
    .bind(req.address.as_deref().unwrap_or(""))
    .bind(req.general_note.as_deref().unwrap_or(""))
    .bind(dn_vi)
    .bind(dn_ja)
    .bind(dn_en)
    .bind(&id)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customerProfiles".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

#[derive(Deserialize)]
pub struct CusAccQuery {
    pub profile_type: Option<String>, // corp | individual
    pub company_code: Option<String>,
    pub role: Option<String>,
    pub status: Option<String>, // active | pending | locked
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

async fn list_customer_accounts(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<CusAccQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let ptype_filter = match q.profile_type.as_deref().unwrap_or("").trim().to_lowercase().as_str() {
        "corp" => "CORP".to_string(),
        "individual" => "INDIVIDUAL".to_string(),
        _ => String::new(),
    };
    let ccode_filter = q.company_code.unwrap_or_default().trim().to_uppercase();
    let role_filter = q.role.unwrap_or_default().trim().to_uppercase();
    let st_filter = q.status.unwrap_or_default().trim().to_uppercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let (kw_phone_bidx, kw_phone_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);

    let where_sql = "
        FROM accounts a
        LEFT JOIN customer_profiles c ON c.id = a.customer_profile_id
        WHERE a.role IN ('R03', 'R04', 'R05')
          AND (? = '' OR COALESCE(c.profile_type, CASE WHEN a.role = 'R05' THEN 'INDIVIDUAL' ELSE 'CORP' END) = ?)
          AND (? = '' OR UPPER(COALESCE(c.code, '')) = ?)
          AND (? = '' OR a.role = ?)
          AND (? = '' OR UPPER(a.status) = ?)
          AND (? = ''
               OR LOWER(a.full_name) LIKE ?
               OR LOWER(a.phone) LIKE ?
               OR a.phone_bidx = ?
               OR a.phone_last4_bidx = ?
               OR LOWER(a.email) LIKE ?
               OR LOWER(COALESCE(c.code, '')) LIKE ?
               OR LOWER(COALESCE(c.name, '')) LIKE ?
               OR LOWER(a.dept_vi) LIKE ?)
    ";

    let total: i64 = crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
        .bind(&ptype_filter)
        .bind(&ptype_filter)
        .bind(&ccode_filter)
        .bind(&ccode_filter)
        .bind(&role_filter)
        .bind(&role_filter)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_phone_bidx)
        .bind(&kw_phone_l4)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .fetch_one(&state.db)
        .await?;

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let rows = crate::db::query(&format!(
        "SELECT a.id, a.role, a.full_name, a.phone, a.email, a.customer_profile_id,
                a.dept_vi, a.dept_ja, a.dept_en, a.ui_lang, a.status,
                c.name AS customer_name, c.code AS customer_code, c.profile_type
         {}
         ORDER BY REPLACE(a.created_at, 'T', ' ') DESC, LENGTH(a.id) DESC, a.id DESC
         LIMIT ? OFFSET ?",
        where_sql
    ))
    .bind(&ptype_filter)
    .bind(&ptype_filter)
    .bind(&ccode_filter)
    .bind(&ccode_filter)
    .bind(&role_filter)
    .bind(&role_filter)
    .bind(&st_filter)
    .bind(&st_filter)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_phone_bidx)
    .bind(&kw_phone_l4)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(per_page)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let mut items = Vec::new();
    for r in rows {
        let uid: String = r.get("id");
        let role: String = r.get("role");
        let st_upper: String = r.get("status");
        let cprof_id: Option<String> = r.get("customer_profile_id");
        let ptype = r
            .get::<Option<String>, _>("profile_type")
            .unwrap_or_else(|| if role == "R05" { "INDIVIDUAL".into() } else { "CORP".into() });
        let pkind = if ptype == "INDIVIDUAL" { "individual" } else { "corp" };

        let linked_contracts: Vec<serde_json::Value> = if let Some(ref cpid) = cprof_id {
            crate::db::query(
                "SELECT ct.id, ct.rental_model FROM contracts ct
                 WHERE ct.customer_profile_id = ?
                   AND (
                       (ct.rental_model = 'SHARED' AND (ct.approver_account_id = ? OR ? = 'ACTIVE'))
                       OR EXISTS (SELECT 1 FROM contract_assigned_accounts ca WHERE ca.contract_id = ct.id AND ca.account_id = ?)
                   )
                 ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC",
            )
            .bind(cpid)
            .bind(&uid)
            .bind(&st_upper)
            .bind(&uid)
            .fetch_all(&state.db)
            .await?
            .into_iter()
            .map(|lc| {
                serde_json::json!({
                    "id": lc.get::<String, _>("id"),
                    "model": lc.get::<String, _>("rental_model").to_lowercase(),
                })
            })
            .collect()
        } else {
            Vec::new()
        };

        items.push(serde_json::json!({
            "id": uid,
            "role": role,
            "name": r.get::<String, _>("full_name"),
            "full_name": r.get::<String, _>("full_name"),
            "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
            "email": r.get::<String, _>("email"),
            "customer_profile_id": cprof_id,
            "customer_name": r.get::<Option<String>, _>("customer_name"),
            "customer_code": r.get::<Option<String>, _>("customer_code"),
            "profile_type": pkind,
            "dept_vi": r.get::<String, _>("dept_vi"),
            "dept_ja": r.get::<String, _>("dept_ja"),
            "dept_en": r.get::<String, _>("dept_en"),
            "ui_lang": r.get::<String, _>("ui_lang"),
            "status": st_upper.to_lowercase(),
            "linked_contracts": linked_contracts,
        }));
    }

    let corp_companies: Vec<serde_json::Value> = crate::db::query(
        "SELECT id, code, name FROM customer_profiles
         WHERE profile_type = 'CORP'
         ORDER BY REPLACE(created_at, 'T', ' ') DESC, LENGTH(id) DESC, id DESC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|c| {
        serde_json::json!({
            "id": c.get::<String, _>("id"),
            "code": c.get::<String, _>("code"),
            "name": c.get::<String, _>("name"),
        })
    })
    .collect();

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page,
        "corp_companies": corp_companies
    })))
}

async fn get_customer_account(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let r = crate::db::query(
        "SELECT a.id, a.role, a.full_name, a.phone, a.email, a.customer_profile_id,
                a.dept_vi, a.dept_ja, a.dept_en, a.ui_lang, a.status,
                c.code AS customer_code, c.name AS customer_name, c.profile_type,
                c.address, c.general_note, c.driver_notes_vi
         FROM accounts a
         LEFT JOIN customer_profiles c ON c.id = a.customer_profile_id
         WHERE a.id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Customer account not found"))?;

    Ok(api_ok(serde_json::json!({
        "id": r.get::<String, _>("id"),
        "role": r.get::<String, _>("role"),
        "full_name": r.get::<String, _>("full_name"),
        "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
        "email": r.get::<String, _>("email"),
        "customer_profile_id": r.get::<Option<String>, _>("customer_profile_id"),
        "customer_code": r.get::<Option<String>, _>("customer_code").unwrap_or_default(),
        "customer_name": r.get::<Option<String>, _>("customer_name").unwrap_or_default(),
        "profile_type": r.get::<Option<String>, _>("profile_type").unwrap_or_default(),
        "dept_vi": r.get::<String, _>("dept_vi"),
        "address": r.get::<Option<String>, _>("address").unwrap_or_default(),
        "general_note": r.get::<Option<String>, _>("general_note").unwrap_or_default(),
        "driver_notes_vi": r.get::<Option<String>, _>("driver_notes_vi").unwrap_or_default(),
        "status": r.get::<String, _>("status").to_lowercase(),
    })))
}

#[derive(Deserialize)]
pub struct CreateCusAccReq {
    pub role: String,
    pub customer_profile_id: String,
    pub full_name: String,
    pub phone: String,
    pub email: String,
    #[serde(default)]
    pub password: Option<String>,
    pub dept_vi: Option<String>,
    pub ui_lang: Option<String>,
}

async fn create_customer_account(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<CreateCusAccReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let role = match req.role.as_str() {
        "R03" => "R03",
        "R04" => "R04",
        _ => "R05",
    };
    let init_pw = match req.password.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(custom) => custom.to_string(),
        None => crate::domain::validation::generate_initial_password(),
    };
    validate_password_level1(&init_pw)?;
    let phone = normalize_phone(&req.phone)?;
    let email = normalize_email(&req.email)?;
    ensure_account_unique(&state.db, None, &phone, &email, None).await?;

    let id = next_account_id_for_role(&state.db, role).await?;
    let pw_hash = hash_password(&init_pw)?;
    let lang = match req.ui_lang.as_deref() {
        Some("ja") => "ja",
        Some("en") => "en",
        _ => "vi",
    };
    let dept = req.dept_vi.as_deref().unwrap_or("");
    let enc_phone = crate::domain::crypto_vault::encrypt_phone(&phone)?;
    let p_bidx = crate::domain::crypto_vault::phone_blind_index(&phone);
    let p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(&phone);

    crate::db::query(
        "INSERT INTO accounts (id, role, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, customer_profile_id, dept_vi, dept_ja, dept_en, ui_lang, status)
         VALUES (?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?, ?, ?, 'ACTIVE')",
    )
    .bind(&id)
    .bind(role)
    .bind(&enc_phone)
    .bind(&p_bidx)
    .bind(&p_l4_bidx)
    .bind(&email)
    .bind(&pw_hash)
    .bind(req.full_name.trim())
    .bind(&req.customer_profile_id)
    .bind(dept)
    .bind(dept)
    .bind(dept)
    .bind(lang)
    .execute(&state.db)
    .await?;

    let login_key = format!("{} / {}", phone, email);
    let mail = send_and_log_email(
        &state.db,
        "EML_AUTH_003",
        &email,
        lang,
        &id,
        &[
            ("full_name", req.full_name.trim()),
            ("login_key", &login_key),
            ("temp_password", &init_pw),
        ],
    )
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "users".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "account_id": id,
            "email_delivery_status": mail.delivery_status,
            "recipient_email": email
        }),
    ))
}

#[derive(Deserialize)]
pub struct PatchAccReq {
    pub full_name: Option<String>,
    pub login_id: Option<String>,
    pub phone: Option<String>,
    pub email: Option<String>,
    pub branch_id: Option<String>,
    pub customer_profile_id: Option<String>,
    pub dept_vi: Option<String>,
    pub admin_title: Option<String>,
    pub ui_lang: Option<String>,
    pub status: Option<String>,
    pub role: Option<String>,
    pub password: Option<String>,
}

async fn update_customer_account(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<PatchAccReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let cur = crate::db::query("SELECT phone, email FROM accounts WHERE id = ?")
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Customer account not found"))?;
    let next_phone = match req.phone.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(ph) => normalize_phone(ph)?,
        None => crate::domain::crypto_vault::decrypt_phone(&cur.get::<String, _>("phone")),
    };
    let next_email = match req.email.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(em) => normalize_email(em)?,
        None => cur.get::<String, _>("email"),
    };
    ensure_account_unique(&state.db, None, &next_phone, &next_email, Some(&id)).await?;

    if let Some(ref pw) = req.password {
        if !pw.is_empty() {
            validate_password_level1(pw)?;
        }
    }

    if let Some(ref fname) = req.full_name {
        crate::db::query("UPDATE accounts SET full_name = ? WHERE id = ?")
            .bind(fname.trim())
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    let enc_next_phone = crate::domain::crypto_vault::encrypt_phone(&next_phone)?;
    let next_p_bidx = crate::domain::crypto_vault::phone_blind_index(&next_phone);
    let next_p_l4 = crate::domain::crypto_vault::phone_last4_blind_index(&next_phone);
    crate::db::query("UPDATE accounts SET phone = ?, phone_bidx = NULLIF(?, ''), phone_last4_bidx = NULLIF(?, ''), email = ? WHERE id = ?")
        .bind(&enc_next_phone)
        .bind(&next_p_bidx)
        .bind(&next_p_l4)
        .bind(&next_email)
        .bind(&id)
        .execute(&state.db)
        .await?;
    if let Some(ref cpid) = req.customer_profile_id {
        if !cpid.trim().is_empty() {
            crate::db::query("UPDATE accounts SET customer_profile_id = ? WHERE id = ?")
                .bind(cpid.trim())
                .bind(&id)
                .execute(&state.db)
                .await?;
        }
    }
    if let Some(ref dept) = req.dept_vi {
        crate::db::query("UPDATE accounts SET dept_vi = ?, dept_ja = ?, dept_en = ? WHERE id = ?")
            .bind(dept.trim())
            .bind(dept.trim())
            .bind(dept.trim())
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    if let Some(ref ul) = req.ui_lang {
        let norm_lang = match ul.trim().to_lowercase().as_str() {
            "ja" => "ja",
            "en" => "en",
            _ => "vi",
        };
        crate::db::query("UPDATE accounts SET ui_lang = ? WHERE id = ?")
            .bind(norm_lang)
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    if let Some(ref st) = req.status {
        let norm_st = match st.trim().to_uppercase().as_str() {
            "PENDING" | "PENDING_CORP" => "PENDING",
            "LOCKED" => "LOCKED",
            _ => "ACTIVE",
        };
        crate::db::query("UPDATE accounts SET status = ? WHERE id = ?")
            .bind(norm_st)
            .bind(&id)
            .execute(&state.db)
            .await?;

        // Keep corporate_member_requests & web_notifications in sync when Web Admin activates or locks a pending employee account
        if norm_st == "ACTIVE" || norm_st == "LOCKED" {
            let _ = crate::db::query(
                "UPDATE web_notifications SET is_read = 1 WHERE ref_key = ?",
            )
            .bind(format!("CORP_REG:{}", id))
            .execute(&state.db)
            .await;
            let mr_status = if norm_st == "ACTIVE" { "APPROVED" } else { "REJECTED" };
            let now_iso = Utc::now().to_rfc3339();
            let affected = crate::db::query(
                "UPDATE corporate_member_requests
                 SET status = ?, reviewed_by_account_id = ?, reviewed_at = ?
                 WHERE account_id = ? AND status = 'PENDING'",
            )
            .bind(mr_status)
            .bind(&auth.0.sub)
            .bind(&now_iso)
            .bind(&id)
            .execute(&state.db)
            .await?
            .rows_affected();
            if affected > 0 {
                if let Some(mr) = crate::db::query(
                    "SELECT m.id, m.full_name, m.company_code, a.ui_lang
                     FROM corporate_member_requests m
                     JOIN accounts a ON a.id = m.account_id
                     WHERE m.account_id = ?
                     ORDER BY m.reviewed_at DESC NULLS LAST
                     LIMIT 1",
                )
                .bind(&id)
                .fetch_optional(&state.db)
                .await?
                {
                    let req_id: String = mr.get("id");
                    let fname: String = mr.get("full_name");
                    let ccode: String = mr.get("company_code");
                    let mlang: String = mr.get("ui_lang");
                    let note = if mr_status == "APPROVED" {
                        "Account activated by Administrator"
                    } else {
                        "Account locked by Administrator"
                    };
                    let _ = send_and_log_email(
                        &state.db,
                        "EML_CORP_001",
                        &next_email,
                        &mlang,
                        &req_id,
                        &[
                            ("full_name", &fname),
                            ("company_code", &ccode),
                            ("decision", mr_status),
                            ("note", note),
                        ],
                    )
                    .await;
                }
                let _ = state.ws_tx.send(WsEvent::StateSynced {
                    collection: "memberRequests".to_string(),
                });
            }
        }
    }
    if let Some(ref r) = req.role {
        if matches!(r.as_str(), "R03" | "R04" | "R05") {
            crate::db::query("UPDATE accounts SET role = ? WHERE id = ?")
                .bind(r)
                .bind(&id)
                .execute(&state.db)
                .await?;
        }
    }
    if let Some(ref pw) = req.password {
        if !pw.is_empty() {
            let h = hash_password(pw)?;
            crate::db::query("UPDATE accounts SET password_hash = ? WHERE id = ?")
                .bind(&h)
                .bind(&id)
                .execute(&state.db)
                .await?;
        }
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "users".to_string(),
    });
    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

#[derive(Deserialize)]
pub struct AdminAccQuery {
    pub status: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

async fn list_admin_accounts(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<AdminAccQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let st_filter = q.status.unwrap_or_default().trim().to_uppercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let (kw_phone_bidx, kw_phone_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);

    let where_sql = "
        FROM accounts a
        LEFT JOIN branches b ON b.id = a.branch_id
        WHERE a.role = 'R01'
          AND (? = '' OR UPPER(a.status) = ?)
          AND (? = ''
               OR LOWER(COALESCE(a.login_id, '')) LIKE ?
               OR LOWER(a.full_name) LIKE ?
               OR LOWER(a.phone) LIKE ?
               OR a.phone_bidx = ?
               OR a.phone_last4_bidx = ?
               OR LOWER(a.email) LIKE ?
               OR LOWER(a.dept_vi) LIKE ?)
    ";

    let total: i64 = crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_phone_bidx)
        .bind(&kw_phone_l4)
        .bind(&kw_like)
        .bind(&kw_like)
        .fetch_one(&state.db)
        .await?;

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let rows = crate::db::query(&format!(
        "SELECT a.id, a.login_id, a.full_name, a.phone, a.email, a.branch_id,
                COALESCE(b.code, 'HN') AS branch_code,
                a.admin_title, a.dept_vi, a.dept_ja, a.dept_en, a.ui_lang, a.status
         {}
         ORDER BY REPLACE(a.created_at, 'T', ' ') DESC, LENGTH(a.id) DESC, a.id DESC
         LIMIT ? OFFSET ?",
        where_sql
    ))
    .bind(&st_filter)
    .bind(&st_filter)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_phone_bidx)
    .bind(&kw_phone_l4)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(per_page)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let items: Vec<serde_json::Value> = rows
        .into_iter()
        .map(|r| {
            let lid = r.get::<Option<String>, _>("login_id").unwrap_or_default();
            serde_json::json!({
                "id": r.get::<String, _>("id"),
                "loginId": lid,
                "login_id": lid,
                "name": r.get::<String, _>("full_name"),
                "full_name": r.get::<String, _>("full_name"),
                "role": "R01",
                "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                "email": r.get::<String, _>("email"),
                "branch": r.get::<String, _>("branch_code"),
                "branch_id": r.get::<Option<String>, _>("branch_id"),
                "admin_title": r.get::<String, _>("admin_title"),
                "dept_vi": r.get::<String, _>("dept_vi"),
                "dept_ja": r.get::<String, _>("dept_ja"),
                "dept_en": r.get::<String, _>("dept_en"),
                "ui_lang": r.get::<String, _>("ui_lang"),
                "status": r.get::<String, _>("status").to_lowercase(),
            })
        })
        .collect();

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

async fn get_admin_account(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let r = crate::db::query(
        "SELECT id, login_id, full_name, phone, email, branch_id, admin_title, dept_vi, ui_lang, status
         FROM accounts WHERE id = ? AND role = 'R01' LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Admin account not found"))?;

    Ok(api_ok(serde_json::json!({
        "id": r.get::<String, _>("id"),
        "login_id": r.get::<Option<String>, _>("login_id").unwrap_or_default(),
        "full_name": r.get::<String, _>("full_name"),
        "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
        "email": r.get::<String, _>("email"),
        "branch_id": r.get::<Option<String>, _>("branch_id"),
        "admin_title": r.get::<String, _>("admin_title"),
        "dept_vi": r.get::<String, _>("dept_vi"),
        "ui_lang": r.get::<String, _>("ui_lang"),
        "status": r.get::<String, _>("status").to_lowercase(),
    })))
}

#[derive(Deserialize)]
pub struct CreateAdminReq {
    pub login_id: String,
    pub full_name: String,
    pub phone: String,
    pub email: String,
    #[serde(default)]
    pub password: Option<String>,
    pub branch_id: Option<String>,
    pub admin_title: Option<String>,
    pub dept_vi: Option<String>,
}

async fn create_admin_account(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<CreateAdminReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let lid = req.login_id.trim().to_uppercase();
    if lid.is_empty() || req.full_name.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let init_pw = match req.password.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(custom) => custom.to_string(),
        None => crate::domain::validation::generate_initial_password(),
    };
    validate_password_level1(&init_pw)?;
    let phone = normalize_phone(&req.phone)?;
    let email = normalize_email(&req.email)?;
    ensure_account_unique(&state.db, Some(&lid), &phone, &email, None).await?;

    let id = next_account_id_for_role(&state.db, "R01").await?;
    let pw_hash = hash_password(&init_pw)?;
    let branch_id = resolve_branch_id(&state.db, req.branch_id.as_deref()).await?;
    let dept = req.dept_vi.as_deref().unwrap_or("");
    let enc_phone = crate::domain::crypto_vault::encrypt_phone(&phone)?;
    let p_bidx = crate::domain::crypto_vault::phone_blind_index(&phone);
    let p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(&phone);

    crate::db::query(
        "INSERT INTO accounts (id, role, login_id, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, branch_id, admin_title, dept_vi, dept_ja, dept_en, ui_lang, status)
         VALUES (?, 'R01', ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?, ?, ?, 'vi', 'ACTIVE')",
    )
    .bind(&id)
    .bind(&lid)
    .bind(&enc_phone)
    .bind(&p_bidx)
    .bind(&p_l4_bidx)
    .bind(&email)
    .bind(&pw_hash)
    .bind(req.full_name.trim())
    .bind(&branch_id)
    .bind(req.admin_title.as_deref().unwrap_or(""))
    .bind(dept)
    .bind(dept)
    .bind(dept)
    .execute(&state.db)
    .await?;

    let mail = send_and_log_email(
        &state.db,
        "EML_AUTH_003",
        &email,
        "vi",
        &id,
        &[
            ("full_name", req.full_name.trim()),
            ("login_key", &lid),
            ("temp_password", &init_pw),
        ],
    )
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "users".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "account_id": id,
            "login_id": lid,
            "email_delivery_status": mail.delivery_status,
            "recipient_email": email
        }),
    ))
}

async fn update_admin_account(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<PatchAccReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let cur = crate::db::query(
        "SELECT login_id, phone, email, status FROM accounts WHERE id = ? AND role = 'R01'",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Admin account not found"))?;

    let next_lid = req
        .login_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_uppercase)
        .or_else(|| cur.get::<Option<String>, _>("login_id"));
    let next_phone = match req.phone.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(ph) => normalize_phone(ph)?,
        None => crate::domain::crypto_vault::decrypt_phone(&cur.get::<String, _>("phone")),
    };
    let next_email = match req.email.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(em) => normalize_email(em)?,
        None => cur.get::<String, _>("email"),
    };
    ensure_account_unique(&state.db, next_lid.as_deref(), &next_phone, &next_email, Some(&id))
        .await?;

    if let Some(ref pw) = req.password {
        if !pw.is_empty() {
            validate_password_level1(pw)?;
        }
    }

    if let Some(ref st) = req.status {
        let norm_st = match st.trim().to_uppercase().as_str() {
            "LOCKED" => "LOCKED",
            _ => "ACTIVE",
        };
        if norm_st == "LOCKED" {
            if id == auth.0.sub {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
            let active_admins: i64 = crate::db::query_scalar(
                "SELECT COUNT(*) FROM accounts WHERE role = 'R01' AND status = 'ACTIVE' AND id != ?",
            )
            .bind(&id)
            .fetch_one(&state.db)
            .await?;
            if active_admins == 0 {
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    "Cannot lock the last active administrator account",
                ));
            }
        }
        crate::db::query("UPDATE accounts SET status = ? WHERE id = ? AND role = 'R01'")
            .bind(norm_st)
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    if let Some(ref fname) = req.full_name {
        crate::db::query("UPDATE accounts SET full_name = ? WHERE id = ? AND role = 'R01'")
            .bind(fname.trim())
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    if let Some(ref lid) = next_lid {
        crate::db::query("UPDATE accounts SET login_id = ? WHERE id = ? AND role = 'R01'")
            .bind(lid)
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    let enc_next_phone = crate::domain::crypto_vault::encrypt_phone(&next_phone)?;
    let next_p_bidx = crate::domain::crypto_vault::phone_blind_index(&next_phone);
    let next_p_l4 = crate::domain::crypto_vault::phone_last4_blind_index(&next_phone);
    crate::db::query("UPDATE accounts SET phone = ?, phone_bidx = NULLIF(?, ''), phone_last4_bidx = NULLIF(?, ''), email = ? WHERE id = ? AND role = 'R01'")
        .bind(&enc_next_phone)
        .bind(&next_p_bidx)
        .bind(&next_p_l4)
        .bind(&next_email)
        .bind(&id)
        .execute(&state.db)
        .await?;
    if let Some(ref bid) = req.branch_id {
        if !bid.trim().is_empty() {
            let resolved = resolve_branch_id(&state.db, Some(bid)).await?;
            crate::db::query("UPDATE accounts SET branch_id = ? WHERE id = ? AND role = 'R01'")
                .bind(&resolved)
                .bind(&id)
                .execute(&state.db)
                .await?;
        }
    }
    if let Some(ref dept) = req.dept_vi {
        crate::db::query("UPDATE accounts SET dept_vi = ?, dept_ja = ?, dept_en = ? WHERE id = ? AND role = 'R01'")
            .bind(dept.trim())
            .bind(dept.trim())
            .bind(dept.trim())
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    if let Some(ref atitle) = req.admin_title {
        crate::db::query("UPDATE accounts SET admin_title = ? WHERE id = ? AND role = 'R01'")
            .bind(atitle.trim())
            .bind(&id)
            .execute(&state.db)
            .await?;
    }
    if let Some(ref pw) = req.password {
        if !pw.is_empty() {
            let h = hash_password(pw)?;
            crate::db::query("UPDATE accounts SET password_hash = ? WHERE id = ? AND role = 'R01'")
                .bind(&h)
                .bind(&id)
                .execute(&state.db)
                .await?;
        }
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "users".to_string(),
    });
    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

async fn list_corporate_approvals(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_customer()?;
    let corp_id = auth.0.customer_profile_id.clone().unwrap_or_default();
    let is_manager = auth.0.role == "R03";

    let member_requests: Vec<serde_json::Value> = if is_manager {
        crate::db::query(
            "SELECT id, account_id, company_code, full_name, phone, email, dept_vi, status, reject_reason, created_at
             FROM corporate_member_requests WHERE customer_profile_id = ? ORDER BY created_at DESC",
        )
        .bind(&corp_id)
        .fetch_all(&state.db)
        .await?
        .into_iter()
        .map(|r| {
            serde_json::json!({
                "id": r.get::<String, _>("id"),
                "account_id": r.get::<String, _>("account_id"),
                "company_code": r.get::<String, _>("company_code"),
                "full_name": r.get::<String, _>("full_name"),
                "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                "email": r.get::<String, _>("email"),
                "dept_vi": r.get::<String, _>("dept_vi"),
                "status": r.get::<String, _>("status"),
                "reject_reason": r.get::<String, _>("reject_reason"),
                "created_at": r.get::<String, _>("created_at"),
            })
        })
        .collect()
    } else {
        Vec::new()
    };

    let booking_requests: Vec<serde_json::Value> = crate::db::query(
        "SELECT id, booking_no, passenger_name, start_date, end_date, start_time, end_time,
                requested_seats, route_vi, status, reject_reason
         FROM bookings
         WHERE customer_profile_id = ?
           AND (? = 1 OR requester_account_id = ?)
           AND status IN ('PENDING_CORP', 'DRAFT', 'CONFIRMED', 'REJECTED')
         ORDER BY created_at DESC",
    )
    .bind(&corp_id)
    .bind(if is_manager { 1 } else { 0 })
    .bind(&auth.0.sub)
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "booking_no": r.get::<String, _>("booking_no"),
            "passenger_name": r.get::<String, _>("passenger_name"),
            "start_date": r.get::<String, _>("start_date"),
            "end_date": r.get::<String, _>("end_date"),
            "start_time": r.get::<String, _>("start_time"),
            "end_time": r.get::<String, _>("end_time"),
            "requested_seats": r.get::<i64, _>("requested_seats"),
            "route_vi": r.get::<String, _>("route_vi"),
            "status": r.get::<String, _>("status"),
            "reject_reason": r.get::<String, _>("reject_reason"),
        })
    })
    .collect();

    Ok(api_ok(serde_json::json!({
        "can_approve": is_manager,
        "member_requests": member_requests,
        "booking_requests": booking_requests
    })))
}

#[derive(Deserialize)]
pub struct ReviewReq {
    pub decision: String,
    pub reason: Option<String>,
}

async fn review_member_request(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(req_id): Path<String>,
    Json(body): Json<ReviewReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let manager_corp_id = auth.require_corp_manager()?.to_string();
    let manager_comp_code: String = crate::db::query_scalar(
        "SELECT COALESCE(code, '') FROM customer_profiles WHERE id = ? LIMIT 1",
    )
    .bind(&manager_corp_id)
    .fetch_optional(&state.db)
    .await?
    .unwrap_or_default();

    let row = crate::db::query(
        "SELECT m.*, COALESCE(a.id, '') AS joined_acc_id, COALESCE(a.ui_lang, 'vi') AS ui_lang
         FROM corporate_member_requests m
         LEFT JOIN accounts a ON a.id = m.account_id
         WHERE m.id = ?
           AND (
               m.customer_profile_id = ?
               OR (? != '' AND UPPER(m.company_code) = UPPER(?))
           )",
    )
    .bind(&req_id)
    .bind(&manager_corp_id)
    .bind(&manager_comp_code)
    .bind(&manager_comp_code)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Member request not found"))?;

    let raw_acc_id: String = row.try_get::<String, _>("account_id").unwrap_or_default();
    let joined_acc_id: String = row.get("joined_acc_id");
    let email: String = row.get("email");
    let raw_phone: String = row.get("phone");
    let dec_phone = crate::domain::crypto_vault::decrypt_phone(&raw_phone);
    let phone_bidx = crate::domain::crypto_vault::phone_blind_index(&dec_phone);
    let acc_id = if !joined_acc_id.is_empty() {
        joined_acc_id
    } else if !raw_acc_id.is_empty() {
        raw_acc_id
    } else {
        crate::db::query_scalar::<_, String>(
            "SELECT id FROM accounts
             WHERE (? != '' AND phone_bidx = ?) OR LOWER(email) = LOWER(?)
             LIMIT 1",
        )
        .bind(&phone_bidx)
        .bind(&phone_bidx)
        .bind(&email)
        .fetch_optional(&state.db)
        .await?
        .unwrap_or_default()
    };
    let fname: String = row.get("full_name");
    let comp_code: String = row.get("company_code");
    let lang: String = row.get("ui_lang");
    let approve = body.decision.eq_ignore_ascii_case("APPROVE");
    let now_str = Utc::now().to_rfc3339();
    let reason = body.reason.as_deref().unwrap_or("");

    if approve {
        crate::db::query(
            "UPDATE corporate_member_requests
             SET status = 'APPROVED',
                 customer_profile_id = COALESCE(NULLIF(customer_profile_id, ''), ?),
                 reviewed_by_account_id = ?,
                 reviewed_at = ?
             WHERE id = ?",
        )
        .bind(&manager_corp_id)
        .bind(&auth.0.sub)
        .bind(&now_str)
        .bind(&req_id)
        .execute(&state.db)
        .await?;

        if !acc_id.is_empty() {
            crate::db::query(
                "UPDATE accounts
                 SET status = 'ACTIVE',
                     customer_profile_id = COALESCE(NULLIF(customer_profile_id, ''), ?)
                 WHERE id = ?",
            )
            .bind(&manager_corp_id)
            .bind(&acc_id)
            .execute(&state.db)
            .await?;
            let _ = crate::db::query("UPDATE web_notifications SET is_read = 1 WHERE ref_key = ?")
                .bind(format!("CORP_REG:{}", acc_id))
                .execute(&state.db)
                .await;
        }

        send_and_log_email(
            &state.db,
            "EML_CORP_001",
            &email,
            &lang,
            &req_id,
            &[
                ("full_name", &fname),
                ("company_code", &comp_code),
                ("decision", "APPROVED"),
                ("note", "Account activated"),
            ],
        )
        .await?;

        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "memberRequests".to_string(),
        });
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "users".to_string(),
        });

        Ok(api_ok_msg(
            "MSG-CUS-S05",
            serde_json::json!({ "member_request_id": req_id, "account_status": "ACTIVE" }),
        ))
    } else {
        crate::db::query(
            "UPDATE corporate_member_requests
             SET status = 'REJECTED', reviewed_by_account_id = ?, reject_reason = ?, reviewed_at = ?
             WHERE id = ?",
        )
        .bind(&auth.0.sub)
        .bind(reason)
        .bind(&now_str)
        .bind(&req_id)
        .execute(&state.db)
        .await?;

        if !acc_id.is_empty() {
            crate::db::query("UPDATE accounts SET status = 'LOCKED' WHERE id = ?")
                .bind(&acc_id)
                .execute(&state.db)
                .await?;
            let _ = crate::db::query("UPDATE web_notifications SET is_read = 1 WHERE ref_key = ?")
                .bind(format!("CORP_REG:{}", acc_id))
                .execute(&state.db)
                .await;
        }

        send_and_log_email(
            &state.db,
            "EML_CORP_001",
            &email,
            &lang,
            &req_id,
            &[
                ("full_name", &fname),
                ("company_code", &comp_code),
                ("decision", "REJECTED"),
                ("note", reason),
            ],
        )
        .await?;

        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "memberRequests".to_string(),
        });
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "users".to_string(),
        });

        Ok(api_ok_msg(
            "MSG-CUS-S07",
            serde_json::json!({ "member_request_id": req_id, "account_status": "LOCKED" }),
        ))
    }
}

async fn review_booking_request(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(booking_id): Path<String>,
    Json(body): Json<ReviewReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let manager_corp_id = auth.require_corp_manager()?.to_string();
    let _mutation_guard = state.schedule_mutation_lock.lock().await;

    let row = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.guest_phone, b.guest_email, b.guest_lang,
                b.start_date, b.end_date, b.start_time, b.end_time, b.route_vi,
                b.requester_account_id, b.contract_id, b.rental_type, b.vehicle_id, b.driver_id,
                a.email AS req_email, a.ui_lang AS req_lang, cp.email AS profile_email
         FROM bookings b
         LEFT JOIN contracts ct ON ct.id = b.contract_id
         LEFT JOIN accounts a ON a.id = b.requester_account_id
         LEFT JOIN customer_profiles cp ON cp.id = COALESCE(NULLIF(b.customer_profile_id, ''), ct.customer_profile_id)
         WHERE b.id = ?
           AND COALESCE(NULLIF(b.customer_profile_id, ''), ct.customer_profile_id, '') = ?
           AND b.status = 'PENDING_CORP'",
    )
    .bind(&booking_id)
    .bind(&manager_corp_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Pending corporate booking not found"))?;

    let bno: String = row.get("booking_no");
    let pname: String = row.get("passenger_name");
    let gphone = crate::domain::crypto_vault::decrypt_phone(&row.get::<String, _>("guest_phone"));
    let sdate: String = row.get("start_date");
    let edate: String = row.get("end_date");
    let stime: String = row.get("start_time");
    let etime: String = row.get("end_time");
    let rvi: String = row.get("route_vi");
    let req_acc_id: Option<String> = row.get("requester_account_id");
    let contract_id: Option<String> = row.get("contract_id");
    let rental_type: String = row.get("rental_type");
    let vid: Option<String> = row.get("vehicle_id");
    let did: Option<String> = row.get("driver_id");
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
        .unwrap_or_default();
    let lang = row
        .get::<Option<String>, _>("req_lang")
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| row.get("guest_lang"));
    let approve = body.decision.eq_ignore_ascii_case("APPROVE");
    let reason = body.reason.as_deref().unwrap_or("");

    if approve {
        check_booking_conflicts(
            &state.db,
            &BookingConflictParams {
                vehicle_id: vid.as_deref(),
                driver_id: did.as_deref(),
                customer_profile_id: Some(&manager_corp_id),
                requester_account_id: req_acc_id.as_deref(),
                passenger_name: Some(&pname),
                is_walk_in: false,
                guest_phone: Some(&gphone),
                contract_id: contract_id.as_deref(),
                rental_type: Some(&rental_type),
                start_date: &sdate,
                end_date: &edate,
                start_time: &stime,
                end_time: &etime,
                exclude_booking_id: Some(&booking_id),
                exclude_calendar_id: None,
            },
        )
        .await?;

        crate::db::query(
            "UPDATE bookings
             SET status = 'DRAFT',
                 customer_profile_id = COALESCE(NULLIF(customer_profile_id, ''), ?)
             WHERE id = ?",
        )
        .bind(&manager_corp_id)
        .bind(&booking_id)
        .execute(&state.db)
        .await?;

        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!("Đơn DN đã duyệt chờ xếp xe ({})", bno);
        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'NEW_BOOKING', ?, ?, ?, ?, ?, ?, '/dispatch?view=draft', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("企業承認済リクエスト（{}）", bno))
        .bind(format!("Corp-approved booking awaiting dispatch ({})", bno))
        .bind(format!("{} — ngày {}", pname, sdate))
        .bind(format!("{} — {}", pname, sdate))
        .bind(format!("{} — {}", pname, sdate))
        .bind(format!("CORP_APPR:{}", booking_id))
        .execute(&state.db)
        .await?;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "NEW_BOOKING".to_string(),
            title_vi,
        });

        if let Some(ref target_acc) = req_acc_id {
            crate::routes::notifications::push_app_notification(
                &state,
                crate::routes::notifications::NewAppNotifParams {
                    custom_id: None,
                    target_role: "CUSTOMER",
                    target_account_id: Some(target_acc),
                    target_customer_profile_id: None,
                    target_driver_id: None,
                    notif_kind: "CORP_APPROVED",
                    severity: "SUCCESS",
                    booking_id: Some(&booking_id),
                    booking_no: &bno,
                    title_vi: format!("✅ Quản lý đã phê duyệt yêu cầu xe (#{})", bno),
                    title_ja: format!("✅ 共有車両リクエストが承認されました（#{}）", bno),
                    title_en: format!("✅ Corporate manager approved your request (#{})", bno),
                    body_vi: format!(
                        "Chuyến {} ({}–{}) · {} đã chuyển tới Điều phối NORI để xếp xe.",
                        sdate, stime, etime, rvi
                    ),
                    body_ja: format!(
                        "{}（{}–{}）· {} はNORI配車担当へ転送されました。",
                        sdate, stime, etime, rvi
                    ),
                    body_en: format!(
                        "Trip on {} ({}–{}) · {} has been forwarded to NORI Dispatch.",
                        sdate, stime, etime, rvi
                    ),
                },
            )
            .await;
        }

        send_and_log_email(
            &state.db,
            "EML_CORP_002",
            &email,
            &lang,
            &booking_id,
            &[
                ("full_name", &pname),
                ("booking_no", &bno),
                ("start_date", &sdate),
                ("decision", "APPROVED"),
                ("note", "Forwarded to Dispatch"),
            ],
        )
        .await?;

        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });

        Ok(api_ok_msg(
            "MSG-CUS-S06",
            serde_json::json!({ "booking_id": booking_id, "booking_no": bno, "status": "DRAFT" }),
        ))
    } else {
        crate::db::query(
            "UPDATE bookings
             SET status = 'REJECTED',
                 reject_reason = ?,
                 customer_profile_id = COALESCE(NULLIF(customer_profile_id, ''), ?)
             WHERE id = ?",
        )
        .bind(reason)
        .bind(&manager_corp_id)
        .bind(&booking_id)
        .execute(&state.db)
        .await?;

        let _ = crate::db::query(
            "UPDATE customer_calendar_schedules
             SET status = 'CANCELLED'
             WHERE linked_booking_id = ?",
        )
        .bind(&booking_id)
        .execute(&state.db)
        .await;

        if let Some(ref target_acc) = req_acc_id {
            let reason_lbl = if reason.trim().is_empty() {
                "Không có ghi chú"
            } else {
                reason.trim()
            };
            crate::routes::notifications::push_app_notification(
                &state,
                crate::routes::notifications::NewAppNotifParams {
                    custom_id: None,
                    target_role: "CUSTOMER",
                    target_account_id: Some(target_acc),
                    target_customer_profile_id: None,
                    target_driver_id: None,
                    notif_kind: "TRIP_CANCELLED",
                    severity: "ERROR",
                    booking_id: Some(&booking_id),
                    booking_no: &bno,
                    title_vi: format!("❌ Quản lý từ chối yêu cầu xe (#{})", bno),
                    title_ja: format!("❌ 車両リクエストが却下されました（#{}）", bno),
                    title_en: format!("❌ Corporate manager rejected request (#{})", bno),
                    body_vi: format!(
                        "Ngày {} ({}–{}) · {} | Lý do: {}",
                        sdate, stime, etime, rvi, reason_lbl
                    ),
                    body_ja: format!(
                        "{}（{}–{}）· {} | 理由: {}",
                        sdate, stime, etime, rvi, reason_lbl
                    ),
                    body_en: format!(
                        "{} ({}–{}) · {} | Reason: {}",
                        sdate, stime, etime, rvi, reason_lbl
                    ),
                },
            )
            .await;
        }

        send_and_log_email(
            &state.db,
            "EML_CORP_002",
            &email,
            &lang,
            &booking_id,
            &[
                ("full_name", &pname),
                ("booking_no", &bno),
                ("start_date", &sdate),
                ("decision", "REJECTED"),
                ("note", reason),
            ],
        )
        .await?;

        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });

        Ok(api_ok_msg(
            "MSG-CUS-S07",
            serde_json::json!({ "booking_id": booking_id, "status": "REJECTED" }),
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::{extract_contact_person_name, extract_phone_candidate_from_text};

    #[test]
    fn extracts_corporate_contact_name_and_phone_for_initial_r03_manager() {
        assert_eq!(
            extract_contact_person_name("Nguyễn Văn A · 0901234567"),
            Some("Nguyễn Văn A".to_string())
        );
        assert_eq!(
            extract_contact_person_name("Trần Minh Tuấn - 0987 654 321"),
            Some("Trần Minh Tuấn".to_string())
        );
        assert_eq!(extract_contact_person_name(""), None);
        assert_eq!(
            extract_phone_candidate_from_text("Nguyễn Văn A · 0901234567"),
            Some("0901234567".to_string())
        );
        assert_eq!(
            extract_phone_candidate_from_text("Tel: 0987-654-321 (ext 12)"),
            Some("0987654321".to_string())
        );
    }
}
