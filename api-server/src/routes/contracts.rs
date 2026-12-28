use axum::{
    extract::{Path, Query, State},
    routing::{get, post},
    Json, Router,
};
use chrono::{Duration, NaiveDate};
use serde::{Deserialize, Serialize};
use sqlx::Row;
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    domain::validation::{
        check_booking_conflicts, check_fixed_contract_pair_conflicts, dates_between,
        detect_passenger_conflict, ensure_driver_license, next_booking_no, parse_date, parse_hhmm,
        resolve_branch_id, validate_date_range, weekday_code, BookingConflictParams,
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/contracts", get(list_contracts).post(create_contract))
        .route("/contracts/form-options", get(get_contract_form_options))
        .route("/contracts/{id}", get(get_contract).put(update_contract))
        .route("/contracts/{id}/clone", post(clone_contract))
        .route(
            "/contracts/{id}/generate-monthly-bookings",
            post(generate_monthly_bookings),
        )
}

#[derive(Deserialize)]
pub struct ContractListQuery {
    pub profile_type: Option<String>, // corp | individual
    pub rental_model: Option<String>, // fixed | shared | spot
    pub status: Option<String>,       // active | expiring | expired | spot
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize)]
pub struct AssignedUserMini {
    pub id: String,
    pub name: String,
}

#[derive(Serialize)]
pub struct ContractDto {
    pub id: String,
    pub customer_profile_id: String,
    pub customer_code: String,
    pub customer_name: String,
    pub customer_type: String,
    pub name: String,
    pub model: String,
    pub rental_model: String,
    pub start_date: String,
    pub end_date: String,
    pub state_code: String,
    pub days_remaining: Option<i64>,
    pub operating_weekdays: Vec<String>,
    pub fixed_start_time: String,
    pub fixed_end_time: String,
    pub target_dept: String,
    pub approver_account_id: Option<String>,
    pub approver_name: Option<String>,
    pub paired_driver_id: Option<String>,
    pub paired_driver_name: Option<String>,
    pub paired_vehicle_id: Option<String>,
    pub paired_vehicle_plate: Option<String>,
    pub km_calc_mode: String,
    pub daily_km_limit: i64,
    pub monthly_km_limit: i64,
    pub excess_km_rate_vnd: i64,
    pub cca_no: String,
    pub cutoff_start_day: i64,
    pub cutoff_end_day: i64,
    pub base_monthly_fee_vnd: i64,
    pub overtime_hourly_rate_vnd: i64,
    pub weekend_start_time: String,
    pub weekend_end_time: String,
    pub sunday_holiday_extra_km: i64,
    pub sunday_sub_day_rate_vnd: i64,
    pub national_holiday_rate_vnd: i64,
    pub overnight_rate_vnd: i64,
    pub vat_percent: f64,
    pub contract_note: String,
    pub assigned_account_ids: Vec<String>,
    pub assigned_users: Vec<AssignedUserMini>,
    pub active_staff_count: i64,
}

async fn hydrate_contract(
    state: &AppState,
    r: sqlx::postgres::PgRow,
    today: NaiveDate,
) -> Result<ContractDto, ApiError> {
    let cid: String = r.get("id");
    let rmodel: String = r.get("rental_model");
    let sdate: String = r.get("start_date");
    let edate: String = r.get("end_date");
    let cprof_id: String = r.get("customer_profile_id");

    let (state_code, days_rem) = if rmodel.eq_ignore_ascii_case("SPOT") {
        ("spot".to_string(), None)
    } else if let Ok(sd) = parse_date(&sdate) {
        if today < sd {
            ("upcoming".to_string(), None)
        } else if let Ok(ed) = parse_date(&edate) {
            let diff = (ed - today).num_days();
            if diff < 0 {
                ("expired".to_string(), Some(diff))
            } else if diff <= 30 {
                ("expiring".to_string(), Some(diff))
            } else {
                ("active".to_string(), Some(diff))
            }
        } else {
            ("active".to_string(), None)
        }
    } else {
        ("active".to_string(), None)
    };

    let assigned_rows = crate::db::query(
        "SELECT a.id, a.full_name FROM contract_assigned_accounts ca
         JOIN accounts a ON a.id = ca.account_id
         WHERE ca.contract_id = ?",
    )
    .bind(&cid)
    .fetch_all(&state.db)
    .await?;

    let mut assigned_ids = Vec::new();
    let mut assigned_users = Vec::new();
    for ar in assigned_rows {
        let uid: String = ar.get("id");
        let uname: String = ar.get("full_name");
        assigned_ids.push(uid.clone());
        assigned_users.push(AssignedUserMini { id: uid, name: uname });
    }

    let active_staff_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM accounts WHERE customer_profile_id = ? AND status = 'ACTIVE'",
    )
    .bind(&cprof_id)
    .fetch_one(&state.db)
    .await?;

    let weekdays: Vec<String> = r
        .get::<String, _>("operating_weekdays_csv")
        .split(',')
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty())
        .collect();

    let ptype: String = r.get("customer_profile_type");
    let ctype = if ptype == "INDIVIDUAL" { "individual" } else { "corp" }.to_string();

    Ok(ContractDto {
        id: cid,
        customer_profile_id: cprof_id,
        customer_code: r.get("customer_code"),
        customer_name: r.get("customer_name"),
        customer_type: ctype,
        name: r.get("name"),
        model: rmodel.to_lowercase(),
        rental_model: rmodel,
        start_date: sdate,
        end_date: edate,
        state_code,
        days_remaining: days_rem,
        operating_weekdays: weekdays,
        fixed_start_time: r.get("fixed_start_time"),
        fixed_end_time: r.get("fixed_end_time"),
        target_dept: r.get("target_dept"),
        approver_account_id: r.get("approver_account_id"),
        approver_name: r.get("approver_name"),
        paired_driver_id: r.get("paired_driver_id"),
        paired_driver_name: r.get("paired_driver_name"),
        paired_vehicle_id: r.get("paired_vehicle_id"),
        paired_vehicle_plate: r.get("paired_vehicle_plate"),
        km_calc_mode: r.get("km_calc_mode"),
        daily_km_limit: r.get("daily_km_limit"),
        monthly_km_limit: r.get("monthly_km_limit"),
        excess_km_rate_vnd: r.get("excess_km_rate_vnd"),
        cca_no: r.try_get::<String, _>("cca_no").unwrap_or_default(),
        cutoff_start_day: r.try_get::<i64, _>("cutoff_start_day").unwrap_or(1),
        cutoff_end_day: r.try_get::<i64, _>("cutoff_end_day").unwrap_or(31),
        base_monthly_fee_vnd: r.try_get::<i64, _>("base_monthly_fee_vnd").unwrap_or(34500000),
        overtime_hourly_rate_vnd: r.try_get::<i64, _>("overtime_hourly_rate_vnd").unwrap_or(94000),
        weekend_start_time: r.try_get::<String, _>("weekend_start_time").unwrap_or_else(|_| "08:00".to_string()),
        weekend_end_time: r.try_get::<String, _>("weekend_end_time").unwrap_or_else(|_| "17:00".to_string()),
        sunday_holiday_extra_km: r.try_get::<i64, _>("sunday_holiday_extra_km").unwrap_or(100),
        sunday_sub_day_rate_vnd: r.try_get::<i64, _>("sunday_sub_day_rate_vnd").unwrap_or(1470000),
        national_holiday_rate_vnd: r.try_get::<i64, _>("national_holiday_rate_vnd").unwrap_or(1920000),
        overnight_rate_vnd: r.try_get::<i64, _>("overnight_rate_vnd").unwrap_or(520000),
        vat_percent: r.try_get::<f64, _>("vat_percent").unwrap_or(8.0),
        contract_note: r.get("contract_note"),
        assigned_account_ids: assigned_ids,
        assigned_users,
        active_staff_count,
    })
}

async fn list_contracts(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<ContractListQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let scoped_cprof = if auth.0.role == "R01" {
        String::new()
    } else if matches!(auth.0.role.as_str(), "R03" | "R04" | "R05") {
        auth.0.customer_profile_id.clone().unwrap_or_else(|| "__NONE__".to_string())
    } else {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    };
    let today_iso = state.active_today_iso().await;
    let today = parse_date(&today_iso).unwrap_or_else(|_| {
        NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid fallback date")
    });
    let today_str = today.format("%Y-%m-%d").to_string();
    let plus_30_str = (today + Duration::days(30)).format("%Y-%m-%d").to_string();

    let ptype_filter = match q.profile_type.as_deref().unwrap_or("").trim().to_lowercase().as_str() {
        "corp" => "CORP".to_string(),
        "individual" => "INDIVIDUAL".to_string(),
        _ => String::new(),
    };
    let model_filter = q.rental_model.unwrap_or_default().trim().to_uppercase();
    let st_filter = q.status.unwrap_or_default().trim().to_lowercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);

    let where_sql = "
        FROM contracts ct
        JOIN customer_profiles c ON c.id = ct.customer_profile_id
        LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
        LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
        LEFT JOIN accounts da ON da.id = dp.account_id
        LEFT JOIN accounts ap ON ap.id = ct.approver_account_id
        WHERE (? = '' OR ct.customer_profile_id = ?)
          AND (? = '' OR c.profile_type = ?)
          AND (? = '' OR UPPER(ct.rental_model) = ?)
          AND (
              ? = ''
              OR (? = 'spot' AND UPPER(ct.rental_model) = 'SPOT')
              OR (? = 'expired' AND UPPER(ct.rental_model) != 'SPOT' AND ct.end_date != '' AND ct.end_date < ?)
              OR (? = 'expiring' AND UPPER(ct.rental_model) != 'SPOT' AND ct.end_date >= ? AND ct.end_date <= ?)
              OR (? = 'active' AND UPPER(ct.rental_model) != 'SPOT' AND (ct.end_date = '' OR ct.end_date > ?))
          )
          AND (
              ? = ''
              OR LOWER(ct.id) LIKE ?
              OR LOWER(ct.name) LIKE ?
              OR LOWER(c.code) LIKE ?
              OR LOWER(c.name) LIKE ?
              OR LOWER(COALESCE(v.plate_no, '')) LIKE ?
              OR LOWER(COALESCE(da.full_name, '')) LIKE ?
          )
    ";

    let total: i64 = crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
        .bind(&scoped_cprof)
        .bind(&scoped_cprof)
        .bind(&ptype_filter)
        .bind(&ptype_filter)
        .bind(&model_filter)
        .bind(&model_filter)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(&today_str)
        .bind(&st_filter)
        .bind(&today_str)
        .bind(&plus_30_str)
        .bind(&st_filter)
        .bind(&plus_30_str)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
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
        "SELECT ct.*, c.name AS customer_name, c.code AS customer_code, c.profile_type AS customer_profile_type,
                v.plate_no AS paired_vehicle_plate,
                da.full_name AS paired_driver_name,
                ap.full_name AS approver_name
         {}
         ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC
         LIMIT ? OFFSET ?",
        where_sql
    ))
    .bind(&scoped_cprof)
    .bind(&scoped_cprof)
    .bind(&ptype_filter)
    .bind(&ptype_filter)
    .bind(&model_filter)
    .bind(&model_filter)
    .bind(&st_filter)
    .bind(&st_filter)
    .bind(&st_filter)
    .bind(&today_str)
    .bind(&st_filter)
    .bind(&today_str)
    .bind(&plus_30_str)
    .bind(&st_filter)
    .bind(&plus_30_str)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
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
        items.push(hydrate_contract(&state, r, today).await?);
    }

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

async fn get_contract(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<ContractDto>>, ApiError> {
    let today_iso = state.active_today_iso().await;
    let today = parse_date(&today_iso).unwrap_or_else(|_| {
        NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid fallback date")
    });
    let r = crate::db::query(
        "SELECT ct.*, c.name AS customer_name, c.code AS customer_code, c.profile_type AS customer_profile_type,
                v.plate_no AS paired_vehicle_plate,
                da.full_name AS paired_driver_name,
                ap.full_name AS approver_name
         FROM contracts ct
         JOIN customer_profiles c ON c.id = ct.customer_profile_id
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
         LEFT JOIN accounts da ON da.id = dp.account_id
         LEFT JOIN accounts ap ON ap.id = ct.approver_account_id
         WHERE ct.id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Contract not found"))?;

    if auth.0.role != "R01" {
        let row_cprof: String = r.get("customer_profile_id");
        if auth.0.customer_profile_id.as_deref() != Some(row_cprof.as_str()) {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
    }

    Ok(api_ok(hydrate_contract(&state, r, today).await?))
}

/// Lightweight form options endpoint exclusively for SCR_WEB_011 Contract Create/Edit Form
async fn get_contract_form_options(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;

    let profiles: Vec<serde_json::Value> = crate::db::query(
        "SELECT c.id, c.code, c.name, c.profile_type,
                (SELECT a.id FROM accounts a WHERE a.customer_profile_id = c.id ORDER BY a.role ASC LIMIT 1) AS primary_user_id
         FROM customer_profiles c
         ORDER BY REPLACE(c.created_at, 'T', ' ') DESC, LENGTH(c.id) DESC, c.id DESC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        let pt: String = r.get("profile_type");
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "code": r.get::<String, _>("code"),
            "name": r.get::<String, _>("name"),
            "type": if pt == "INDIVIDUAL" { "individual" } else { "corp" },
            "primaryUserId": r.get::<Option<String>, _>("primary_user_id").unwrap_or_default(),
        })
    })
    .collect();

    let drivers: Vec<serde_json::Value> = crate::db::query(
        "SELECT d.id, d.license_class, d.default_vehicle_id, a.full_name,
                v.plate_no, v.model_name
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
         ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "name": r.get::<String, _>("full_name"),
            "license": r.get::<String, _>("license_class"),
            "defaultVeh": r.get::<Option<String>, _>("default_vehicle_id").unwrap_or_default(),
            "plate": r.get::<Option<String>, _>("plate_no").unwrap_or_default(),
            "vehicleModel": r.get::<Option<String>, _>("model_name").unwrap_or_default(),
        })
    })
    .collect();

    let users: Vec<serde_json::Value> = crate::db::query(
        "SELECT a.id, a.role, a.full_name, a.phone, a.dept_vi, a.dept_ja, a.dept_en, COALESCE(c.code, '') AS company_code
         FROM accounts a
         LEFT JOIN customer_profiles c ON c.id = a.customer_profile_id
         WHERE a.role IN ('R03', 'R04', 'R05') AND a.status = 'ACTIVE'
         ORDER BY REPLACE(a.created_at, 'T', ' ') DESC, LENGTH(a.id) DESC, a.id DESC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "role": r.get::<String, _>("role"),
            "name": r.get::<String, _>("full_name"),
            "phone": r.get::<String, _>("phone"),
            "dept_vi": r.get::<String, _>("dept_vi"),
            "dept_ja": r.get::<String, _>("dept_ja"),
            "dept_en": r.get::<String, _>("dept_en"),
            "companyCode": r.get::<String, _>("company_code"),
        })
    })
    .collect();

    let fixed_contracts: Vec<serde_json::Value> = crate::db::query(
        "SELECT ct.id, ct.name, ct.start_date, ct.end_date, ct.operating_weekdays_csv,
                ct.fixed_start_time, ct.fixed_end_time,
                COALESCE(ct.paired_driver_id, '') AS paired_driver_id,
                COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id, '') AS eff_vehicle_id
         FROM contracts ct
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         WHERE ct.rental_model = 'FIXED'
         ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        let days: Vec<String> = r
            .get::<String, _>("operating_weekdays_csv")
            .split(',')
            .map(|s| s.trim().to_lowercase())
            .filter(|s| !s.is_empty())
            .collect();
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "name": r.get::<String, _>("name"),
            "start_date": r.get::<String, _>("start_date"),
            "end_date": r.get::<String, _>("end_date"),
            "weekdays": days,
            "fixed_start_time": r.get::<String, _>("fixed_start_time"),
            "fixed_end_time": r.get::<String, _>("fixed_end_time"),
            "paired_driver_id": r.get::<String, _>("paired_driver_id"),
            "eff_vehicle_id": r.get::<String, _>("eff_vehicle_id"),
        })
    })
    .collect();

    let today_iso = state.active_today_iso().await;
    Ok(api_ok(serde_json::json!({
        "today": today_iso,
        "profiles": profiles,
        "drivers": drivers,
        "users": users,
        "fixed_contracts": fixed_contracts
    })))
}

#[derive(Deserialize)]
pub struct UpsertContractReq {
    pub customer_profile_id: String,
    pub name: String,
    pub rental_model: String,
    pub start_date: String,
    pub end_date: String,
    pub operating_weekdays: Option<Vec<String>>,
    pub fixed_start_time: Option<String>,
    pub fixed_end_time: Option<String>,
    pub target_dept: Option<String>,
    pub approver_account_id: Option<String>,
    pub paired_driver_id: Option<String>,
    pub paired_vehicle_id: Option<String>,
    pub km_calc_mode: Option<String>,
    pub daily_km_limit: Option<i64>,
    pub monthly_km_limit: Option<i64>,
    pub excess_km_rate_vnd: Option<i64>,
    pub cca_no: Option<String>,
    pub cutoff_start_day: Option<i64>,
    pub cutoff_end_day: Option<i64>,
    pub base_monthly_fee_vnd: Option<i64>,
    pub overtime_hourly_rate_vnd: Option<i64>,
    pub weekend_start_time: Option<String>,
    pub weekend_end_time: Option<String>,
    pub sunday_holiday_extra_km: Option<i64>,
    pub sunday_sub_day_rate_vnd: Option<i64>,
    pub national_holiday_rate_vnd: Option<i64>,
    pub overnight_rate_vnd: Option<i64>,
    pub vat_percent: Option<f64>,
    pub contract_note: Option<String>,
    pub assigned_account_ids: Option<Vec<String>>,
}

pub fn standard_working_days_for_weekdays(days_csv: &str) -> i64 {
    let lower = days_csv.to_lowercase();
    if lower.contains("sun") {
        30
    } else if lower.contains("sat") {
        26
    } else {
        22
    }
}

async fn validate_contract_pair(
    state: &AppState,
    driver_id: Option<&str>,
    vehicle_id: Option<&str>,
) -> Result<(), ApiError> {
    if let (Some(did), Some(vid)) = (driver_id, vehicle_id) {
        if !did.is_empty() && !vid.is_empty() {
            let dcls: Option<String> =
                crate::db::query_scalar("SELECT license_class FROM driver_profiles WHERE id = ?")
                    .bind(did)
                    .fetch_optional(&state.db)
                    .await?;
            let vmin: Option<String> =
                crate::db::query_scalar("SELECT min_license FROM vehicles WHERE id = ?")
                    .bind(vid)
                    .fetch_optional(&state.db)
                    .await?;
            if let (Some(d), Some(v)) = (dcls, vmin) {
                ensure_driver_license(&d, &v)?;
            }
        }
    }
    Ok(())
}

async fn create_contract(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertContractReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    if req.name.trim().is_empty() || req.customer_profile_id.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    validate_date_range(&req.start_date, &req.end_date)?;
    validate_contract_pair(
        &state,
        req.paired_driver_id.as_deref(),
        req.paired_vehicle_id.as_deref(),
    )
    .await?;

    let id = crate::domain::compact_ids::next_compact_entity_id(&state.db, "contracts", "C", 2).await?;
    let model = match req.rental_model.trim().to_uppercase().as_str() {
        "SHARED" => "SHARED",
        "SPOT" => "SPOT",
        _ => "FIXED",
    };
    let kmode = match req.km_calc_mode.as_deref() {
        Some("MONTHLY_POOL") => "MONTHLY_POOL",
        _ => "DAILY",
    };
    let days_csv = req
        .operating_weekdays
        .unwrap_or_else(|| {
            vec![
                "mon".into(),
                "tue".into(),
                "wed".into(),
                "thu".into(),
                "fri".into(),
            ]
        })
        .join(",")
        .to_lowercase();
    let fst = req.fixed_start_time.as_deref().unwrap_or("07:30");
    let fet = req.fixed_end_time.as_deref().unwrap_or("17:30");
    if parse_hhmm(fet)? <= parse_hhmm(fst)? {
        return Err(ApiError::bad_request_detail(
            "MSG-WEB-E05",
            "fixed_end_time must be after fixed_start_time",
        ));
    }
    if matches!(model, "FIXED" | "SHARED") {
        check_fixed_contract_pair_conflicts(
            &state.db,
            req.paired_driver_id.as_deref(),
            req.paired_vehicle_id.as_deref(),
            &req.start_date,
            &req.end_date,
            &days_csv,
            fst,
            fet,
            None,
        )
        .await?;
    }

    let daily_lim = req.daily_km_limit.unwrap_or(100).max(1);
    let std_days = standard_working_days_for_weekdays(&days_csv);
    let monthly_lim = req
        .monthly_km_limit
        .filter(|m| *m > 0)
        .unwrap_or(daily_lim * std_days);
    let excess_rate = req.excess_km_rate_vnd.unwrap_or(12000).max(0);
    let cca_no = req
        .cca_no
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| format!("CCA-{}", id));
    let cutoff_s = req.cutoff_start_day.unwrap_or(1).clamp(1, 28);
    let cutoff_e = req.cutoff_end_day.unwrap_or(31).clamp(1, 31);
    let base_fee = req.base_monthly_fee_vnd.unwrap_or(34500000).max(0);
    let ot_rate = req.overtime_hourly_rate_vnd.unwrap_or(94000).max(0);
    let wes = req.weekend_start_time.as_deref().unwrap_or("08:00").trim();
    let wee = req.weekend_end_time.as_deref().unwrap_or("17:00").trim();
    let sun_extra_km = req.sunday_holiday_extra_km.unwrap_or(100).max(0);
    let sun_rate = req.sunday_sub_day_rate_vnd.unwrap_or(1470000).max(0);
    let nat_rate = req.national_holiday_rate_vnd.unwrap_or(1920000).max(0);
    let ovn_rate = req.overnight_rate_vnd.unwrap_or(520000).max(0);
    let vat_pct = req.vat_percent.unwrap_or(8.0).clamp(0.0, 25.0);

    crate::db::query(
        "INSERT INTO contracts (
            id, customer_profile_id, name, rental_model, start_date, end_date,
            operating_weekdays_csv, fixed_start_time, fixed_end_time, target_dept,
            approver_account_id, paired_driver_id, paired_vehicle_id,
            km_calc_mode, daily_km_limit, monthly_km_limit, excess_km_rate_vnd,
            cca_no, cutoff_start_day, cutoff_end_day, base_monthly_fee_vnd,
            overtime_hourly_rate_vnd, weekend_start_time, weekend_end_time,
            sunday_holiday_extra_km, sunday_sub_day_rate_vnd, national_holiday_rate_vnd,
            overnight_rate_vnd, vat_percent, contract_note
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&req.customer_profile_id)
    .bind(req.name.trim())
    .bind(model)
    .bind(&req.start_date)
    .bind(&req.end_date)
    .bind(&days_csv)
    .bind(fst)
    .bind(fet)
    .bind(req.target_dept.as_deref().unwrap_or(""))
    .bind(req.approver_account_id.as_deref().filter(|s| !s.is_empty()))
    .bind(req.paired_driver_id.as_deref().filter(|s| !s.is_empty()))
    .bind(req.paired_vehicle_id.as_deref().filter(|s| !s.is_empty()))
    .bind(kmode)
    .bind(daily_lim)
    .bind(monthly_lim)
    .bind(excess_rate)
    .bind(&cca_no)
    .bind(cutoff_s)
    .bind(cutoff_e)
    .bind(base_fee)
    .bind(ot_rate)
    .bind(if wes.is_empty() { "08:00" } else { wes })
    .bind(if wee.is_empty() { "17:00" } else { wee })
    .bind(sun_extra_km)
    .bind(sun_rate)
    .bind(nat_rate)
    .bind(ovn_rate)
    .bind(vat_pct)
    .bind(req.contract_note.as_deref().unwrap_or(""))
    .execute(&state.db)
    .await?;

    if let Some(accs) = req.assigned_account_ids {
        for aid in accs {
            crate::db::query(
                "INSERT INTO contract_assigned_accounts (contract_id, account_id) VALUES (?, ?) ON CONFLICT DO NOTHING",
            )
            .bind(&id)
            .bind(aid)
            .execute(&state.db)
            .await?;
        }
    }

    let mut generated_nos: Vec<String> = Vec::new();
    let mut target_ym = String::new();
    if model == "FIXED" {
        let today_iso = state.active_today_iso().await;
        let today = parse_date(&today_iso).unwrap_or_else(|_| {
            NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid fallback date")
        });
        let ct_start = parse_date(&req.start_date)?;
        let anchor = if ct_start > today { ct_start } else { today };
        target_ym = anchor.format("%Y-%m").to_string();
        generated_nos = generate_monthly_bookings_internal(
            &state,
            &id,
            &target_ym,
            None,
            true,
        )
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customers".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "contract_id": id,
            "generated_count": generated_nos.len(),
            "generated_month": target_ym,
            "booking_nos": generated_nos
        }),
    ))
}

async fn update_contract(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpsertContractReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    validate_date_range(&req.start_date, &req.end_date)?;
    validate_contract_pair(
        &state,
        req.paired_driver_id.as_deref(),
        req.paired_vehicle_id.as_deref(),
    )
    .await?;

    let model = match req.rental_model.trim().to_uppercase().as_str() {
        "SHARED" => "SHARED",
        "SPOT" => "SPOT",
        _ => "FIXED",
    };

    let days_csv = req
        .operating_weekdays
        .unwrap_or_else(|| {
            vec![
                "mon".into(),
                "tue".into(),
                "wed".into(),
                "thu".into(),
                "fri".into(),
            ]
        })
        .join(",")
        .to_lowercase();
    let fst = req.fixed_start_time.as_deref().unwrap_or("07:30");
    let fet = req.fixed_end_time.as_deref().unwrap_or("17:30");
    if parse_hhmm(fet)? <= parse_hhmm(fst)? {
        return Err(ApiError::bad_request_detail(
            "MSG-WEB-E05",
            "fixed_end_time must be after fixed_start_time",
        ));
    }
    if matches!(model, "FIXED" | "SHARED") {
        check_fixed_contract_pair_conflicts(
            &state.db,
            req.paired_driver_id.as_deref(),
            req.paired_vehicle_id.as_deref(),
            &req.start_date,
            &req.end_date,
            &days_csv,
            fst,
            fet,
            Some(&id),
        )
        .await?;
    }

    let cur_ct = crate::db::query("SELECT * FROM contracts WHERE id = ?")
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Contract not found"))?;

    let daily_lim = req
        .daily_km_limit
        .unwrap_or_else(|| cur_ct.get::<i64, _>("daily_km_limit"))
        .max(1);
    let std_days = standard_working_days_for_weekdays(&days_csv);
    let monthly_lim = req
        .monthly_km_limit
        .filter(|m| *m > 0)
        .unwrap_or(daily_lim * std_days);
    let kmode = req
        .km_calc_mode
        .as_deref()
        .unwrap_or_else(|| {
            if req.monthly_km_limit.is_some() {
                "MONTHLY_POOL"
            } else {
                "DAILY"
            }
        });
    let excess_rate = req
        .excess_km_rate_vnd
        .unwrap_or_else(|| cur_ct.get::<i64, _>("excess_km_rate_vnd"))
        .max(0);
    let cur_cca = cur_ct.try_get::<String, _>("cca_no").unwrap_or_default();
    let cca_no = req
        .cca_no
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .unwrap_or_else(|| {
            if cur_cca.trim().is_empty() {
                format!("CCA-{}", id)
            } else {
                cur_cca
            }
        });
    let cutoff_s = req
        .cutoff_start_day
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("cutoff_start_day").unwrap_or(1))
        .clamp(1, 28);
    let cutoff_e = req
        .cutoff_end_day
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("cutoff_end_day").unwrap_or(31))
        .clamp(1, 31);
    let base_fee = req
        .base_monthly_fee_vnd
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("base_monthly_fee_vnd").unwrap_or(34500000))
        .max(0);
    let ot_rate = req
        .overtime_hourly_rate_vnd
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("overtime_hourly_rate_vnd").unwrap_or(94000))
        .max(0);
    let wes = req
        .weekend_start_time
        .unwrap_or_else(|| cur_ct.try_get::<String, _>("weekend_start_time").unwrap_or_else(|_| "08:00".to_string()));
    let wee = req
        .weekend_end_time
        .unwrap_or_else(|| cur_ct.try_get::<String, _>("weekend_end_time").unwrap_or_else(|_| "17:00".to_string()));
    let sun_extra_km = req
        .sunday_holiday_extra_km
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("sunday_holiday_extra_km").unwrap_or(100))
        .max(0);
    let sun_rate = req
        .sunday_sub_day_rate_vnd
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("sunday_sub_day_rate_vnd").unwrap_or(1470000))
        .max(0);
    let nat_rate = req
        .national_holiday_rate_vnd
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("national_holiday_rate_vnd").unwrap_or(1920000))
        .max(0);
    let ovn_rate = req
        .overnight_rate_vnd
        .unwrap_or_else(|| cur_ct.try_get::<i64, _>("overnight_rate_vnd").unwrap_or(520000))
        .max(0);
    let vat_pct = req
        .vat_percent
        .unwrap_or_else(|| cur_ct.try_get::<f64, _>("vat_percent").unwrap_or(8.0))
        .clamp(0.0, 25.0);

    crate::db::query(
        "UPDATE contracts
         SET customer_profile_id = ?, name = ?, rental_model = ?, start_date = ?, end_date = ?,
             operating_weekdays_csv = ?, fixed_start_time = ?, fixed_end_time = ?, target_dept = ?,
             approver_account_id = ?, paired_driver_id = ?, paired_vehicle_id = ?, km_calc_mode = ?,
             daily_km_limit = ?, monthly_km_limit = ?, excess_km_rate_vnd = ?,
             cca_no = ?, cutoff_start_day = ?, cutoff_end_day = ?, base_monthly_fee_vnd = ?,
             overtime_hourly_rate_vnd = ?, weekend_start_time = ?, weekend_end_time = ?,
             sunday_holiday_extra_km = ?, sunday_sub_day_rate_vnd = ?, national_holiday_rate_vnd = ?,
             overnight_rate_vnd = ?, vat_percent = ?, contract_note = ?
         WHERE id = ?",
    )
    .bind(&req.customer_profile_id)
    .bind(req.name.trim())
    .bind(model)
    .bind(&req.start_date)
    .bind(&req.end_date)
    .bind(&days_csv)
    .bind(fst)
    .bind(fet)
    .bind(req.target_dept.as_deref().unwrap_or(""))
    .bind(req.approver_account_id.as_deref().filter(|s| !s.is_empty()))
    .bind(req.paired_driver_id.as_deref().filter(|s| !s.is_empty()))
    .bind(req.paired_vehicle_id.as_deref().filter(|s| !s.is_empty()))
    .bind(kmode)
    .bind(daily_lim)
    .bind(monthly_lim)
    .bind(excess_rate)
    .bind(&cca_no)
    .bind(cutoff_s)
    .bind(cutoff_e)
    .bind(base_fee)
    .bind(ot_rate)
    .bind(wes.trim())
    .bind(wee.trim())
    .bind(sun_extra_km)
    .bind(sun_rate)
    .bind(nat_rate)
    .bind(ovn_rate)
    .bind(vat_pct)
    .bind(req.contract_note.as_deref().unwrap_or(""))
    .bind(&id)
    .execute(&state.db)
    .await?;

    // Sync contract_billing_terms immediately so any open billing report reflects the updated Contract Master!
    let _ = crate::db::query(
        "UPDATE contract_billing_terms
         SET cca_no = ?, cutoff_start_day = ?, cutoff_end_day = ?,
             base_monthly_fee_vnd = ?, monthly_km_quota = ?, sunday_holiday_extra_km = ?,
             weekday_start_time = ?, weekday_end_time = ?, weekend_start_time = ?, weekend_end_time = ?,
             overtime_hourly_rate_vnd = ?, excess_km_rate_vnd = ?, sunday_sub_day_rate_vnd = ?,
             national_holiday_rate_vnd = ?, overnight_rate_vnd = ?, vat_percent = ?,
             updated_at = TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
         WHERE contract_id = ?",
    )
    .bind(&cca_no)
    .bind(cutoff_s)
    .bind(cutoff_e)
    .bind(base_fee)
    .bind(monthly_lim)
    .bind(sun_extra_km)
    .bind(fst)
    .bind(fet)
    .bind(wes.trim())
    .bind(wee.trim())
    .bind(ot_rate)
    .bind(excess_rate)
    .bind(sun_rate)
    .bind(nat_rate)
    .bind(ovn_rate)
    .bind(vat_pct)
    .bind(&id)
    .execute(&state.db)
    .await;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });

    if let Some(accs) = req.assigned_account_ids {
        crate::db::query("DELETE FROM contract_assigned_accounts WHERE contract_id = ?")
            .bind(&id)
            .execute(&state.db)
            .await?;
        for aid in accs {
            crate::db::query(
                "INSERT INTO contract_assigned_accounts (contract_id, account_id) VALUES (?, ?) ON CONFLICT DO NOTHING",
            )
            .bind(&id)
            .bind(aid)
            .execute(&state.db)
            .await?;
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customers".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "contract_id": id }),
    ))
}

#[derive(Deserialize)]
pub struct CloneContractReq {
    pub new_name: Option<String>,
    pub start_date: Option<String>,
    pub end_date: Option<String>,
    pub paired_vehicle_id: Option<String>,
    pub paired_driver_id: Option<String>,
}

async fn clone_contract(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<CloneContractReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let src = crate::db::query("SELECT * FROM contracts WHERE id = ?")
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Source contract not found"))?;

    let new_id =
        crate::domain::compact_ids::next_compact_entity_id(&state.db, "contracts", "C", 2).await?;
    let src_name: String = src.get("name");
    let new_name = req
        .new_name
        .unwrap_or_else(|| format!("{} (Bản sao)", src_name));
    let sd = req.start_date.unwrap_or_else(|| src.get("start_date"));
    let ed = req.end_date.unwrap_or_else(|| src.get("end_date"));
    validate_date_range(&sd, &ed)?;
    validate_contract_pair(
        &state,
        req.paired_driver_id.as_deref(),
        req.paired_vehicle_id.as_deref(),
    )
    .await?;

    let src_model: String = src.get("rental_model");
    let src_days_csv: String = src.get("operating_weekdays_csv");
    let src_fst: String = src.get("fixed_start_time");
    let src_fet: String = src.get("fixed_end_time");
    if matches!(src_model.trim().to_uppercase().as_str(), "FIXED" | "SHARED") {
        check_fixed_contract_pair_conflicts(
            &state.db,
            req.paired_driver_id.as_deref(),
            req.paired_vehicle_id.as_deref(),
            &sd,
            &ed,
            &src_days_csv,
            &src_fst,
            &src_fet,
            None,
        )
        .await?;
    }

    crate::db::query(
        "INSERT INTO contracts (
            id, customer_profile_id, name, rental_model, start_date, end_date,
            operating_weekdays_csv, fixed_start_time, fixed_end_time, target_dept,
            approver_account_id, paired_driver_id, paired_vehicle_id,
            km_calc_mode, daily_km_limit, monthly_km_limit, excess_km_rate_vnd, contract_note
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&new_id)
    .bind(src.get::<String, _>("customer_profile_id"))
    .bind(&new_name)
    .bind(&src_model)
    .bind(&sd)
    .bind(&ed)
    .bind(&src_days_csv)
    .bind(&src_fst)
    .bind(&src_fet)
    .bind(src.get::<String, _>("target_dept"))
    .bind(src.get::<Option<String>, _>("approver_account_id"))
    .bind(req.paired_driver_id)
    .bind(req.paired_vehicle_id)
    .bind(src.get::<String, _>("km_calc_mode"))
    .bind(src.get::<i64, _>("daily_km_limit"))
    .bind(src.get::<i64, _>("monthly_km_limit"))
    .bind(src.get::<i64, _>("excess_km_rate_vnd"))
    .bind(src.get::<String, _>("contract_note"))
    .execute(&state.db)
    .await?;

    let mut generated_nos: Vec<String> = Vec::new();
    let mut target_ym = String::new();
    if src_model.eq_ignore_ascii_case("FIXED") {
        let today_iso = state.active_today_iso().await;
        let today = parse_date(&today_iso).unwrap_or_else(|_| {
            NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid fallback date")
        });
        let ct_start = parse_date(&sd)?;
        let anchor = if ct_start > today { ct_start } else { today };
        target_ym = anchor.format("%Y-%m").to_string();
        generated_nos = generate_monthly_bookings_internal(
            &state,
            &new_id,
            &target_ym,
            None,
            true,
        )
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customers".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-WEB-S08",
        serde_json::json!({
            "cloned_from": id,
            "contract_id": new_id,
            "generated_count": generated_nos.len(),
            "generated_month": target_ym,
            "booking_nos": generated_nos
        }),
    ))
}

#[derive(Deserialize)]
pub struct GenerateMonthlyReq {
    pub year_month: String,
    pub route_vi: Option<String>,
}

async fn generate_monthly_bookings_internal(
    state: &AppState,
    contract_id: &str,
    year_month: &str,
    route_vi: Option<String>,
    allow_empty_if_out_of_range: bool,
) -> Result<Vec<String>, ApiError> {
    let ct = crate::db::query(
        "SELECT ct.*, c.name AS customer_name, c.phone AS customer_phone, c.email AS customer_email,
                COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vehicle_id,
                v.branch_id AS vehicle_branch_id, v.seats AS vehicle_seats
         FROM contracts ct
         JOIN customer_profiles c ON c.id = ct.customer_profile_id
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
         WHERE ct.id = ?",
    )
    .bind(contract_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Contract not found"))?;

    let parts: Vec<&str> = year_month.trim().split('-').collect();
    if parts.len() != 2 {
        return Err(ApiError::bad_request_detail("MSG-COM-E01", "Expected YYYY-MM"));
    }
    let year: i32 = parts[0].parse().map_err(|_| ApiError::bad_request("MSG-COM-E01"))?;
    let month: u32 = parts[1].parse().map_err(|_| ApiError::bad_request("MSG-COM-E01"))?;
    let month_start =
        NaiveDate::from_ymd_opt(year, month, 1).ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?;
    let next_month = if month == 12 {
        NaiveDate::from_ymd_opt(year + 1, 1, 1)
    } else {
        NaiveDate::from_ymd_opt(year, month + 1, 1)
    }
    .ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?;
    let month_end = next_month.pred_opt().unwrap_or(month_start);

    let ct_start = parse_date(&ct.get::<String, _>("start_date"))?;
    let ct_end = parse_date(&ct.get::<String, _>("end_date"))?;

    let eff_start = month_start.max(ct_start);
    let eff_end = month_end.min(ct_end);
    if eff_end < eff_start {
        if allow_empty_if_out_of_range {
            return Ok(Vec::new());
        }
        return Err(ApiError::bad_request("MSG-CUS-E02"));
    }

    let days_csv: String = ct.get("operating_weekdays_csv");
    let allowed: Vec<String> = days_csv
        .split(',')
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty())
        .collect();

    let branch_id = match ct.get::<Option<String>, _>("vehicle_branch_id") {
        Some(bid) => bid,
        None => resolve_branch_id(&state.db, None).await?,
    };
    let seats = ct.get::<Option<i64>, _>("vehicle_seats").unwrap_or(7);
    let vid: Option<String> = ct.get("eff_vehicle_id");
    let did: Option<String> = ct.get("paired_driver_id");
    let st_time: String = ct.get("fixed_start_time");
    let et_time: String = ct.get("fixed_end_time");
    let cprof_id: String = ct.get("customer_profile_id");
    let cname: String = ct.get("customer_name");
    let cphone: String = ct.get("customer_phone");
    let cemail: String = ct.get("customer_email");
    let rmodel: String = ct.get("rental_model");
    let fixed_route_vi: String = ct.get("fixed_schedule_vi");
    let route = route_vi
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            if fixed_route_vi.trim().is_empty() {
                None
            } else {
                Some(fixed_route_vi)
            }
        })
        .unwrap_or_else(|| "Tuyến cố định theo Hợp đồng tháng".to_string());

    // Resolve primary assigned account for this contract (if any) so generated trips bind accurately
    let primary_acc = crate::db::query(
        "SELECT a.id, a.full_name, a.phone, a.email, a.ui_lang
         FROM contract_assigned_accounts ca
         JOIN accounts a ON a.id = ca.account_id
         WHERE ca.contract_id = ?
         ORDER BY a.role DESC, a.id ASC
         LIMIT 1",
    )
    .bind(contract_id)
    .fetch_optional(&state.db)
    .await?;
    let assigned_acc_id = primary_acc
        .as_ref()
        .map(|r| r.get::<String, _>("id"));
    let eff_passenger = primary_acc
        .as_ref()
        .map(|r| r.get::<String, _>("full_name"))
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| cname.clone());
    let eff_phone = primary_acc
        .as_ref()
        .map(|r| r.get::<String, _>("phone"))
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| cphone.clone());
    let eff_email = primary_acc
        .as_ref()
        .map(|r| r.get::<String, _>("email"))
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| cemail.clone());
    let eff_lang = primary_acc
        .as_ref()
        .map(|r| r.get::<String, _>("ui_lang"))
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "vi".to_string());

    let mut generated_nos = Vec::new();
    for day in dates_between(eff_start, eff_end) {
        if !allowed.is_empty() && !allowed.iter().any(|w| w == weekday_code(day)) {
            continue;
        }
        let day_str = day.format("%Y-%m-%d").to_string();

        // 1. Skip if this contract already has an active/pending booking covering day_str
        let exists: Option<String> = crate::db::query_scalar(
            "SELECT id FROM bookings
             WHERE contract_id = ?
               AND start_date <= ? AND end_date >= ?
               AND status NOT IN ('CANCELLED', 'REJECTED')
             LIMIT 1",
        )
        .bind(contract_id)
        .bind(&day_str)
        .bind(&day_str)
        .fetch_optional(&state.db)
        .await?;
        if exists.is_some() {
            continue;
        }

        // 2. Skip if the passenger/assigned account already has an overlapping trip on day_str
        let p_conflict = detect_passenger_conflict(
            &state.db,
            Some(&cprof_id),
            assigned_acc_id.as_deref(),
            Some(&eff_passenger),
            false,
            Some(&eff_phone),
            &day_str,
            &day_str,
            &st_time,
            &et_time,
            None,
        )
        .await?;
        if p_conflict.is_some() {
            continue;
        }

        // 3. Determine whether vehicle/driver already has an overlapping trip vs maintenance/leave
        let (status, color) = if vid.is_some() && did.is_some() {
            let full_chk = check_booking_conflicts(
                &state.db,
                &BookingConflictParams {
                    vehicle_id: vid.as_deref(),
                    driver_id: did.as_deref(),
                    customer_profile_id: Some(&cprof_id),
                    requester_account_id: None,
                    passenger_name: None,
                    is_walk_in: false,
                    guest_phone: None,
                    contract_id: Some(contract_id),
                    rental_type: Some(&rmodel),
                    start_date: &day_str,
                    end_date: &day_str,
                    start_time: &st_time,
                    end_time: &et_time,
                    exclude_booking_id: None,
                },
            )
            .await;

            match full_chk {
                Ok(()) => ("CONFIRMED", "GREEN"),
                Err(ref e)
                    if e.detail
                        .as_deref()
                        .map(|d| d.contains("bảo dưỡng") || d.contains("nghỉ phép"))
                        .unwrap_or(false) =>
                {
                    ("NEED_SUB", "YELLOW")
                }
                Err(_) => {
                    // Vehicle or driver already has an overlapping trip on this date/time -> skip duplicate!
                    continue;
                }
            }
        } else {
            ("DRAFT", "YELLOW")
        };

        let bno = next_booking_no(&state.db, "CT", &day_str).await?;
        let bid = format!("BK-{}", Uuid::new_v4());

        crate::db::query(
            "INSERT INTO bookings (
                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                start_date, end_date, start_time, end_time, requested_seats,
                driver_id, vehicle_id, color_state, status, trip_step, payment_type,
                route_vi, route_ja, route_en
             ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'WAITING', 'INVOICE', ?, ?, ?)",
        )
        .bind(&bid)
        .bind(&bno)
        .bind(&branch_id)
        .bind(contract_id)
        .bind(&cprof_id)
        .bind(&assigned_acc_id)
        .bind(&rmodel)
        .bind(&eff_passenger)
        .bind(&eff_phone)
        .bind(&eff_email)
        .bind(&eff_lang)
        .bind(&day_str)
        .bind(&day_str)
        .bind(&st_time)
        .bind(&et_time)
        .bind(seats)
        .bind(&did)
        .bind(&vid)
        .bind(color)
        .bind(status)
        .bind(&route)
        .bind(&route)
        .bind(&route)
        .execute(&state.db)
        .await?;

        generated_nos.push(bno);
    }

    if !generated_nos.is_empty() {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });
    }

    Ok(generated_nos)
}

async fn generate_monthly_bookings(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(contract_id): Path<String>,
    Json(req): Json<GenerateMonthlyReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let generated_nos = generate_monthly_bookings_internal(
        &state,
        &contract_id,
        &req.year_month,
        req.route_vi,
        false,
    )
    .await?;

    Ok(api_ok_msg(
        "MSG-WEB-S07",
        serde_json::json!({
            "contract_id": contract_id,
            "generated_count": generated_nos.len(),
            "booking_nos": generated_nos
        }),
    ))
}
