use std::collections::{HashMap, HashSet};

use axum::{
    extract::{Path, Query, State},
    routing::{get, post},
    Json, Router,
};
use chrono::{Datelike, Duration, NaiveDate};
use serde::{Deserialize, Serialize};
use sqlx::{Postgres, QueryBuilder, Row};
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    domain::{
        conflict_snapshot::DispatchConflictSnapshot,
        validation::{
            check_booking_conflicts, check_fixed_contract_pair_conflicts, dates_between,
            ensure_driver_license, next_booking_nos_batch, parse_date, parse_hhmm,
            resolve_branch_id, validate_date_range, weekday_code, BookingConflictParams,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/contracts", get(list_contracts).post(create_contract))
        .route("/contracts/form-options", get(get_contract_form_options))
        .route("/contracts/{id}", get(get_contract).put(update_contract))
        .route(
            "/contracts/{id}/fuel-revisions/{effective_month}",
            axum::routing::delete(delete_contract_fuel_revision),
        )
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

#[derive(Serialize, Deserialize, Clone)]
pub struct ContractFuelRevisionDto {
    pub id: String,
    pub contract_id: String,
    pub effective_month: String,
    pub fuel_norm_l_per_100km: f64,
    pub fuel_price_mode: String,
    pub fixed_fuel_price_ex_vat_vnd: i64,
    pub note: String,
    pub updated_at: String,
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
    pub default_route: String,
    pub default_maps_url: String,
    pub fixed_schedule_vi: String,
    pub fixed_maps_url: String,
    pub target_dept: String,
    pub approver_account_id: Option<String>,
    pub approver_name: Option<String>,
    pub paired_driver_id: Option<String>,
    pub paired_driver_name: Option<String>,
    pub paired_vehicle_id: Option<String>,
    pub paired_vehicle_plate: Option<String>,
    pub paired_vehicle_fuel_type: String,
    pub paired_vehicle_suggested_norm: f64,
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
    pub fuel_norm_l_per_100km: f64,
    pub fuel_price_mode: String,
    pub fixed_fuel_price_ex_vat_vnd: i64,
    pub fuel_terms_note: String,
    pub fuel_revisions: Vec<ContractFuelRevisionDto>,
    pub contract_note: String,
    pub assigned_account_ids: Vec<String>,
    pub assigned_users: Vec<AssignedUserMini>,
    pub active_staff_count: i64,
}

const CONTRACT_CT_COLS: &str = "ct.id, ct.customer_profile_id, ct.name, ct.rental_model, \
    ct.start_date, ct.end_date, ct.auto_renew, ct.operating_weekdays_csv, \
    ct.fixed_start_time, ct.fixed_end_time, \
    ct.fixed_schedule_vi, ct.fixed_schedule_ja, ct.fixed_schedule_en, ct.fixed_maps_url, \
    ct.target_dept, ct.approver_account_id, ct.paired_driver_id, ct.paired_vehicle_id, \
    ct.km_calc_mode, ct.daily_km_limit, ct.monthly_km_limit, ct.excess_km_rate_vnd, \
    ct.cca_no, ct.cutoff_start_day, ct.cutoff_end_day, ct.base_monthly_fee_vnd, \
    ct.overtime_hourly_rate_vnd, ct.weekend_start_time, ct.weekend_end_time, \
    ct.sunday_holiday_extra_km, ct.sunday_sub_day_rate_vnd, ct.national_holiday_rate_vnd, \
    ct.overnight_rate_vnd, ct.vat_percent, \
    ct.fuel_norm_l_per_100km, ct.fuel_price_mode, ct.fixed_fuel_price_ex_vat_vnd, ct.fuel_terms_note, \
    ct.contract_note, ct.created_at, ct.updated_at";

async fn hydrate_contracts_batch(
    state: &AppState,
    rows: Vec<sqlx::postgres::PgRow>,
    today: NaiveDate,
) -> Result<Vec<ContractDto>, ApiError> {
    if rows.is_empty() {
        return Ok(Vec::new());
    }

    let contract_ids: Vec<String> = rows.iter().map(|r| r.get::<String, _>("id")).collect();
    let mut cprof_ids: Vec<String> = rows
        .iter()
        .map(|r| r.get::<String, _>("customer_profile_id"))
        .collect();
    cprof_ids.sort();
    cprof_ids.dedup();

    let (assigned_rows, staff_count_rows, rev_rows) = tokio::try_join!(
        sqlx::query(
            "SELECT ca.contract_id, a.id, a.full_name
             FROM contract_assigned_accounts ca
             JOIN accounts a ON a.id = ca.account_id
             WHERE ca.contract_id = ANY($1)
             ORDER BY ca.contract_id ASC, a.id ASC",
        )
        .bind(&contract_ids)
        .fetch_all(&state.db),
        sqlx::query(
            "SELECT customer_profile_id, COUNT(*)::bigint AS cnt
             FROM accounts
             WHERE customer_profile_id = ANY($1) AND status = 'ACTIVE'
             GROUP BY customer_profile_id",
        )
        .bind(&cprof_ids)
        .fetch_all(&state.db),
        sqlx::query(
            "SELECT id, contract_id, effective_month, fuel_norm_l_per_100km,
                    fuel_price_mode, fixed_fuel_price_ex_vat_vnd, note, updated_at
             FROM contract_fuel_term_revisions
             WHERE contract_id = ANY($1)
             ORDER BY contract_id ASC, effective_month DESC, id DESC",
        )
        .bind(&contract_ids)
        .fetch_all(&state.db),
    )?;

    let mut assigned_by_ct: HashMap<String, (Vec<String>, Vec<AssignedUserMini>)> = HashMap::new();
    for ar in assigned_rows {
        let cid: String = ar.get("contract_id");
        let uid: String = ar.get("id");
        let uname: String = ar.get("full_name");
        let entry = assigned_by_ct.entry(cid).or_default();
        entry.0.push(uid.clone());
        entry.1.push(AssignedUserMini { id: uid, name: uname });
    }

    let mut staff_cnt_by_cprof: HashMap<String, i64> = HashMap::new();
    for sr in staff_count_rows {
        if let Some(cpid) = sr.get::<Option<String>, _>("customer_profile_id") {
            staff_cnt_by_cprof.insert(cpid, sr.get("cnt"));
        }
    }

    let mut revs_by_ct: HashMap<String, Vec<ContractFuelRevisionDto>> = HashMap::new();
    for rv in rev_rows {
        let cid: String = rv.get("contract_id");
        revs_by_ct
            .entry(cid.clone())
            .or_default()
            .push(ContractFuelRevisionDto {
                id: rv.get("id"),
                contract_id: cid,
                effective_month: rv.get("effective_month"),
                fuel_norm_l_per_100km: rv.get("fuel_norm_l_per_100km"),
                fuel_price_mode: normalize_fuel_price_mode(
                    rv.try_get::<String, _>("fuel_price_mode").ok().as_deref(),
                ),
                fixed_fuel_price_ex_vat_vnd: rv.get("fixed_fuel_price_ex_vat_vnd"),
                note: rv.get("note"),
                updated_at: rv.get("updated_at"),
            });
    }

    let mut out = Vec::with_capacity(rows.len());
    for r in rows {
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

        let (assigned_ids, assigned_users) = assigned_by_ct.remove(&cid).unwrap_or_default();
        let active_staff_count = staff_cnt_by_cprof.get(&cprof_id).copied().unwrap_or(0);
        let fuel_revisions = revs_by_ct.remove(&cid).unwrap_or_default();

        let weekdays: Vec<String> = r
            .get::<String, _>("operating_weekdays_csv")
            .split(',')
            .map(|s| s.trim().to_lowercase())
            .filter(|s| !s.is_empty())
            .collect();

        let ptype: String = r.get("customer_profile_type");
        let ctype = if ptype == "INDIVIDUAL" {
            "individual"
        } else {
            "corp"
        }
        .to_string();

        let raw_vft: String = r
            .try_get::<String, _>("paired_vehicle_fuel_type")
            .unwrap_or_else(|_| "GASOLINE".to_string());
        let paired_vehicle_fuel_type = if raw_vft.trim().eq_ignore_ascii_case("DIESEL") {
            "DIESEL".to_string()
        } else {
            "GASOLINE".to_string()
        };
        let v_seats: i64 = r.try_get::<i64, _>("paired_vehicle_seats").unwrap_or(7);
        let fallback_v_norm = if v_seats >= 29 {
            22.0
        } else if v_seats >= 12 {
            14.5
        } else if v_seats <= 5 {
            9.5
        } else {
            13.0
        };
        let raw_v_sug = r
            .try_get::<f64, _>("paired_vehicle_suggested_norm")
            .unwrap_or(0.0);
        let paired_vehicle_suggested_norm = if raw_v_sug > 0.0 {
            raw_v_sug
        } else {
            fallback_v_norm
        };
        let raw_ct_norm = r.try_get::<f64, _>("fuel_norm_l_per_100km").unwrap_or(0.0);
        let fuel_norm_l_per_100km = if raw_ct_norm > 0.0 {
            raw_ct_norm
        } else {
            paired_vehicle_suggested_norm
        };
        let fuel_price_mode = normalize_fuel_price_mode(
            r.try_get::<String, _>("fuel_price_mode").ok().as_deref(),
        );
        let fixed_fuel_price_ex_vat_vnd = r
            .try_get::<i64, _>("fixed_fuel_price_ex_vat_vnd")
            .unwrap_or(0)
            .max(0);
        let fuel_terms_note = r
            .try_get::<String, _>("fuel_terms_note")
            .unwrap_or_default();

        let km_calc_mode_str: String = r.get("km_calc_mode");
        let daily_km_lim: i64 = r.get("daily_km_limit");
        let raw_monthly_km_lim: i64 = r.get("monthly_km_limit");
        let weekdays_csv_raw: String = r.get("operating_weekdays_csv");
        let eff_monthly_km_lim = compute_contract_monthly_km_quota(
            &rmodel,
            &km_calc_mode_str,
            daily_km_lim,
            raw_monthly_km_lim,
            &weekdays_csv_raw,
        );

        let fixed_schedule_vi: String = r
            .try_get::<String, _>("fixed_schedule_vi")
            .unwrap_or_default();
        let raw_fixed_maps_url: String = r
            .try_get::<String, _>("fixed_maps_url")
            .unwrap_or_default();
        let eff_fixed_maps_url = if !raw_fixed_maps_url.trim().is_empty() {
            raw_fixed_maps_url.trim().to_string()
        } else if !fixed_schedule_vi.trim().is_empty() {
            crate::routes::dispatch::resolve_or_generate_multi_stop_maps_url(
                None,
                &fixed_schedule_vi,
            )
        } else {
            String::new()
        };

        out.push(ContractDto {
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
            default_route: fixed_schedule_vi.clone(),
            default_maps_url: eff_fixed_maps_url.clone(),
            fixed_schedule_vi,
            fixed_maps_url: eff_fixed_maps_url,
            target_dept: r.get("target_dept"),
            approver_account_id: r.get("approver_account_id"),
            approver_name: r.get("approver_name"),
            paired_driver_id: r.get("paired_driver_id"),
            paired_driver_name: r.get("paired_driver_name"),
            paired_vehicle_id: r.get("paired_vehicle_id"),
            paired_vehicle_plate: r.get("paired_vehicle_plate"),
            paired_vehicle_fuel_type,
            paired_vehicle_suggested_norm,
            km_calc_mode: km_calc_mode_str,
            daily_km_limit: daily_km_lim,
            monthly_km_limit: eff_monthly_km_lim,
            excess_km_rate_vnd: r.get("excess_km_rate_vnd"),
            cca_no: r.try_get::<String, _>("cca_no").unwrap_or_default(),
            cutoff_start_day: r.try_get::<i64, _>("cutoff_start_day").unwrap_or(1),
            cutoff_end_day: r.try_get::<i64, _>("cutoff_end_day").unwrap_or(31),
            base_monthly_fee_vnd: r
                .try_get::<i64, _>("base_monthly_fee_vnd")
                .unwrap_or(34500000),
            overtime_hourly_rate_vnd: r
                .try_get::<i64, _>("overtime_hourly_rate_vnd")
                .unwrap_or(94000),
            weekend_start_time: r
                .try_get::<String, _>("weekend_start_time")
                .unwrap_or_else(|_| "08:00".to_string()),
            weekend_end_time: r
                .try_get::<String, _>("weekend_end_time")
                .unwrap_or_else(|_| "17:00".to_string()),
            sunday_holiday_extra_km: r
                .try_get::<i64, _>("sunday_holiday_extra_km")
                .unwrap_or(100),
            sunday_sub_day_rate_vnd: r
                .try_get::<i64, _>("sunday_sub_day_rate_vnd")
                .unwrap_or(1470000),
            national_holiday_rate_vnd: r
                .try_get::<i64, _>("national_holiday_rate_vnd")
                .unwrap_or(1920000),
            overnight_rate_vnd: r
                .try_get::<i64, _>("overnight_rate_vnd")
                .unwrap_or(520000),
            vat_percent: r.try_get::<f64, _>("vat_percent").unwrap_or(8.0),
            fuel_norm_l_per_100km,
            fuel_price_mode,
            fixed_fuel_price_ex_vat_vnd,
            fuel_terms_note,
            fuel_revisions,
            contract_note: r.get("contract_note"),
            assigned_account_ids: assigned_ids,
            assigned_users,
            active_staff_count,
        });
    }

    Ok(out)
}

async fn hydrate_contract(
    state: &AppState,
    r: sqlx::postgres::PgRow,
    today: NaiveDate,
) -> Result<ContractDto, ApiError> {
    let mut list = hydrate_contracts_batch(state, vec![r], today).await?;
    list.pop()
        .ok_or_else(|| ApiError::not_found("Contract not found"))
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

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let (total, rows) = tokio::try_join!(
        crate::db::query_scalar::<_, i64>(&format!("SELECT COUNT(*) {}", where_sql))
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
            .fetch_one(&state.db),
        crate::db::query(&format!(
            "SELECT {}, c.name AS customer_name, c.code AS customer_code, c.profile_type AS customer_profile_type,
                    v.plate_no AS paired_vehicle_plate,
                    COALESCE(v.fuel_type, 'GASOLINE') AS paired_vehicle_fuel_type,
                    COALESCE(v.fuel_norm_l_per_100km, 0.0) AS paired_vehicle_suggested_norm,
                    COALESCE(v.seats, 7) AS paired_vehicle_seats,
                    da.full_name AS paired_driver_name,
                    ap.full_name AS approver_name
             {}
             ORDER BY REPLACE(ct.created_at, 'T', ' ') DESC, LENGTH(ct.id) DESC, ct.id DESC
             LIMIT ? OFFSET ?",
            CONTRACT_CT_COLS,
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
        .fetch_all(&state.db),
    )?;

    let items = hydrate_contracts_batch(&state, rows, today).await?;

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
    let r = crate::db::query(&format!(
        "SELECT {}, c.name AS customer_name, c.code AS customer_code, c.profile_type AS customer_profile_type,
                v.plate_no AS paired_vehicle_plate,
                COALESCE(v.fuel_type, 'GASOLINE') AS paired_vehicle_fuel_type,
                COALESCE(v.fuel_norm_l_per_100km, 0.0) AS paired_vehicle_suggested_norm,
                COALESCE(v.seats, 7) AS paired_vehicle_seats,
                da.full_name AS paired_driver_name,
                ap.full_name AS approver_name
         FROM contracts ct
         JOIN customer_profiles c ON c.id = ct.customer_profile_id
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
         LEFT JOIN accounts da ON da.id = dp.account_id
         LEFT JOIN accounts ap ON ap.id = ct.approver_account_id
         WHERE ct.id = ? LIMIT 1",
        CONTRACT_CT_COLS
    ))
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
                v.plate_no, v.model_name, COALESCE(v.seats, 7) AS vehicle_seats,
                COALESCE(v.fuel_type, 'GASOLINE') AS vehicle_fuel_type,
                COALESCE(v.fuel_norm_l_per_100km, 0.0) AS vehicle_suggested_norm
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
         ORDER BY CASE WHEN COALESCE(d.default_vehicle_id, '') != '' THEN 0 ELSE 1 END ASC,
                  REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC",
    )
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|r| {
        let seats: i64 = r.get("vehicle_seats");
        let raw_ft: String = r.get("vehicle_fuel_type");
        let v_ft = if raw_ft.trim().eq_ignore_ascii_case("DIESEL") {
            "DIESEL"
        } else {
            "GASOLINE"
        };
        let raw_sug: f64 = r.get("vehicle_suggested_norm");
        let sug_norm = if raw_sug > 0.0 {
            raw_sug
        } else if seats >= 29 {
            22.0
        } else if seats >= 12 {
            14.5
        } else if seats <= 5 {
            9.5
        } else {
            13.0
        };
        serde_json::json!({
            "id": r.get::<String, _>("id"),
            "name": r.get::<String, _>("full_name"),
            "license": r.get::<String, _>("license_class"),
            "defaultVeh": r.get::<Option<String>, _>("default_vehicle_id").unwrap_or_default(),
            "plate": r.get::<Option<String>, _>("plate_no").unwrap_or_default(),
            "vehicleModel": r.get::<Option<String>, _>("model_name").unwrap_or_default(),
            "vehicleSeats": seats,
            "vehicleFuelType": v_ft,
            "vehicleSuggestedNorm": sug_norm,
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
            "phone": crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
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

    let latest_fp_row = crate::db::query(
        "SELECT billing_month, gasoline_price_ex_vat_vnd, diesel_price_ex_vat_vnd
         FROM monthly_fuel_prices
         ORDER BY billing_month DESC
         LIMIT 1",
    )
    .fetch_optional(&state.db)
    .await
    .ok()
    .flatten();

    let latest_monthly_fuel_price = if let Some(fp) = latest_fp_row {
        serde_json::json!({
            "billing_month": fp.get::<String, _>("billing_month"),
            "gasoline_price_ex_vat_vnd": fp.get::<i64, _>("gasoline_price_ex_vat_vnd"),
            "diesel_price_ex_vat_vnd": fp.get::<i64, _>("diesel_price_ex_vat_vnd"),
        })
    } else {
        serde_json::json!({
            "billing_month": "2026-12",
            "gasoline_price_ex_vat_vnd": 20843,
            "diesel_price_ex_vat_vnd": 17850,
        })
    };

    let today_iso = state.active_today_iso().await;
    Ok(api_ok(serde_json::json!({
        "today": today_iso,
        "profiles": profiles,
        "drivers": drivers,
        "users": users,
        "fixed_contracts": fixed_contracts,
        "latest_monthly_fuel_price": latest_monthly_fuel_price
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
    pub default_route: Option<String>,
    pub fixed_schedule_vi: Option<String>,
    pub default_maps_url: Option<String>,
    pub fixed_maps_url: Option<String>,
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
    pub fuel_norm_l_per_100km: Option<f64>,
    pub fuel_price_mode: Option<String>,
    pub fixed_fuel_price_ex_vat_vnd: Option<i64>,
    pub fuel_terms_note: Option<String>,
    pub effective_from_month: Option<String>,
    pub contract_note: Option<String>,
    pub assigned_account_ids: Option<Vec<String>>,
}

pub fn normalize_fuel_price_mode(raw: Option<&str>) -> String {
    match raw.unwrap_or("MONTHLY_TABLE").trim().to_uppercase().as_str() {
        "CONTRACT_FIXED" | "FIXED" => "CONTRACT_FIXED".to_string(),
        _ => "MONTHLY_TABLE".to_string(),
    }
}

pub fn sanitize_and_resolve_contract_route_and_maps(
    raw_route: Option<&str>,
    raw_maps_url: Option<&str>,
) -> Result<(String, String), ApiError> {
    let route: String = raw_route
        .unwrap_or("")
        .trim()
        .chars()
        .take(255)
        .collect();
    let maps_raw: String = raw_maps_url
        .unwrap_or("")
        .trim()
        .chars()
        .take(500)
        .collect();
    if !maps_raw.is_empty()
        && !maps_raw.starts_with("http://")
        && !maps_raw.starts_with("https://")
    {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Link Google Maps lộ trình phải bắt đầu bằng http:// hoặc https://",
        ));
    }
    let resolved_maps = if !maps_raw.is_empty() {
        maps_raw
    } else if !route.is_empty() {
        crate::routes::dispatch::resolve_or_generate_multi_stop_maps_url(None, &route)
    } else {
        String::new()
    };
    Ok((route, resolved_maps))
}

pub fn normalize_year_month(raw: Option<&str>, fallback: &str) -> String {
    if let Some(s) = raw.map(str::trim).filter(|v| v.len() >= 7) {
        let ym = &s[..7];
        let bytes = ym.as_bytes();
        if bytes.len() == 7
            && bytes[0..4].iter().all(|b| b.is_ascii_digit())
            && bytes[4] == b'-'
            && bytes[5..7].iter().all(|b| b.is_ascii_digit())
        {
            if let Ok(m) = ym[5..7].parse::<u32>() {
                if (1..=12).contains(&m) {
                    return ym.to_string();
                }
            }
        }
    }
    if fallback.len() >= 7 {
        fallback[..7].to_string()
    } else {
        "2026-12".to_string()
    }
}

async fn resolve_vehicle_suggested_norm(
    pool: &sqlx::PgPool,
    driver_id: Option<&str>,
    vehicle_id: Option<&str>,
) -> f64 {
    let eff_vid: Option<String> = if let Some(vid) = vehicle_id.filter(|s| !s.trim().is_empty()) {
        Some(vid.trim().to_string())
    } else if let Some(did) = driver_id.filter(|s| !s.trim().is_empty()) {
        crate::db::query_scalar("SELECT default_vehicle_id FROM driver_profiles WHERE id = ?")
            .bind(did)
            .fetch_optional(pool)
            .await
            .ok()
            .flatten()
    } else {
        None
    };

    if let Some(vid) = eff_vid {
        if let Ok(Some(row)) = crate::db::query(
            "SELECT COALESCE(fuel_norm_l_per_100km, 0.0) AS norm, COALESCE(seats, 7) AS seats
             FROM vehicles WHERE id = ? LIMIT 1",
        )
        .bind(&vid)
        .fetch_optional(pool)
        .await
        {
            let norm: f64 = row.get("norm");
            if norm > 0.0 {
                return norm;
            }
            let seats: i64 = row.get("seats");
            return if seats >= 29 {
                22.0
            } else if seats >= 12 {
                14.5
            } else if seats <= 5 {
                9.5
            } else {
                13.0
            };
        }
    }
    13.0
}

pub async fn upsert_contract_fuel_revision(
    pool: &sqlx::PgPool,
    contract_id: &str,
    effective_month: &str,
    fuel_norm: f64,
    fuel_price_mode: &str,
    fixed_price: i64,
    note: &str,
) -> Result<(), ApiError> {
    let rev_id = format!("CFR-{}-{}", contract_id, effective_month.replace('-', ""));
    crate::db::query(
        "INSERT INTO contract_fuel_term_revisions (
            id, contract_id, effective_month, fuel_norm_l_per_100km,
            fuel_price_mode, fixed_fuel_price_ex_vat_vnd, note, updated_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'))
         ON CONFLICT (contract_id, effective_month) DO UPDATE SET
            fuel_norm_l_per_100km = EXCLUDED.fuel_norm_l_per_100km,
            fuel_price_mode = EXCLUDED.fuel_price_mode,
            fixed_fuel_price_ex_vat_vnd = EXCLUDED.fixed_fuel_price_ex_vat_vnd,
            note = EXCLUDED.note,
            updated_at = EXCLUDED.updated_at",
    )
    .bind(&rev_id)
    .bind(contract_id)
    .bind(effective_month)
    .bind(fuel_norm)
    .bind(fuel_price_mode)
    .bind(fixed_price.max(0))
    .bind(note)
    .execute(pool)
    .await?;
    Ok(())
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

pub fn compute_contract_monthly_km_quota(
    rental_model: &str,
    km_calc_mode: &str,
    daily_km_limit: i64,
    raw_monthly_limit: i64,
    weekdays_csv: &str,
) -> i64 {
    let is_spot = rental_model.trim().eq_ignore_ascii_case("SPOT");
    let is_pool = km_calc_mode.trim().eq_ignore_ascii_case("MONTHLY_POOL");
    if is_spot {
        if is_pool && raw_monthly_limit > 0 {
            raw_monthly_limit
        } else {
            0
        }
    } else if is_pool && raw_monthly_limit > 0 {
        raw_monthly_limit
    } else if raw_monthly_limit > 0 && raw_monthly_limit != 2600 {
        raw_monthly_limit
    } else {
        daily_km_limit.max(1) * standard_working_days_for_weekdays(weekdays_csv)
    }
}

pub async fn sync_contract_billing_terms_row(pool: &sqlx::PgPool, contract_id: &str) {
    let Ok(hydrated) = crate::routes::billing_reports::ensure_contract_terms_hydrated_for_month(
        pool,
        contract_id,
        "2026-12",
    )
    .await
    else {
        return;
    };
    let _ = crate::db::query(
        "UPDATE contract_billing_terms
         SET cca_no = ?, cutoff_start_day = ?, cutoff_end_day = ?, schedule_label = ?,
             base_monthly_fee_vnd = ?, monthly_km_quota = ?, sunday_holiday_extra_km = ?,
             fuel_type = ?, fuel_norm_l_per_100km = ?, fuel_price_ex_vat_vnd = ?,
             weekday_start_time = ?, weekday_end_time = ?, weekend_start_time = ?, weekend_end_time = ?,
             overtime_hourly_rate_vnd = ?, excess_km_rate_vnd = ?, sunday_sub_day_rate_vnd = ?,
             national_holiday_rate_vnd = ?, overnight_rate_vnd = ?, vat_percent = ?,
             updated_at = TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
         WHERE contract_id = ?",
    )
    .bind(&hydrated.cca_no)
    .bind(hydrated.cutoff_start_day)
    .bind(hydrated.cutoff_end_day)
    .bind(&hydrated.schedule_label)
    .bind(hydrated.base_monthly_fee_vnd)
    .bind(hydrated.monthly_km_quota)
    .bind(hydrated.sunday_holiday_extra_km)
    .bind(&hydrated.fuel_type)
    .bind(hydrated.fuel_norm_l_per_100km)
    .bind(hydrated.fuel_price_ex_vat_vnd)
    .bind(&hydrated.weekday_start_time)
    .bind(&hydrated.weekday_end_time)
    .bind(&hydrated.weekend_start_time)
    .bind(&hydrated.weekend_end_time)
    .bind(hydrated.overtime_hourly_rate_vnd)
    .bind(hydrated.excess_km_rate_vnd)
    .bind(hydrated.sunday_sub_day_rate_vnd)
    .bind(hydrated.national_holiday_rate_vnd)
    .bind(hydrated.overnight_rate_vnd)
    .bind(hydrated.vat_percent)
    .bind(contract_id)
    .execute(pool)
    .await;
}

async fn resolve_effective_vehicle_for_pair(
    pool: &sqlx::PgPool,
    driver_id: Option<&str>,
    vehicle_id: Option<&str>,
) -> Option<String> {
    if let Some(v) = vehicle_id.map(str::trim).filter(|s| !s.is_empty()) {
        return Some(v.to_string());
    }
    if let Some(d) = driver_id.map(str::trim).filter(|s| !s.is_empty()) {
        return crate::db::query_scalar::<_, Option<String>>(
            "SELECT default_vehicle_id FROM driver_profiles WHERE id = ?",
        )
        .bind(d)
        .fetch_optional(pool)
        .await
        .ok()
        .flatten()
        .flatten()
        .filter(|s| !s.trim().is_empty());
    }
    None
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
    let eff_paired_driver = req
        .paired_driver_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let eff_paired_vehicle = resolve_effective_vehicle_for_pair(
        &state.db,
        eff_paired_driver.as_deref(),
        req.paired_vehicle_id.as_deref(),
    )
    .await;
    validate_contract_pair(
        &state,
        eff_paired_driver.as_deref(),
        eff_paired_vehicle.as_deref(),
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
        Some("DAILY") => "DAILY",
        _ => {
            if model == "SPOT" {
                "DAILY"
            } else {
                "MONTHLY_POOL"
            }
        }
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
            eff_paired_driver.as_deref(),
            eff_paired_vehicle.as_deref(),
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
    let monthly_lim = if model == "SPOT" && !kmode.eq_ignore_ascii_case("MONTHLY_POOL") {
        0
    } else {
        req.monthly_km_limit
            .filter(|m| *m > 0)
            .unwrap_or(daily_lim * std_days)
    };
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
    let suggested_veh_norm = resolve_vehicle_suggested_norm(
        &state.db,
        req.paired_driver_id.as_deref(),
        req.paired_vehicle_id.as_deref(),
    )
    .await;
    let fuel_norm = req
        .fuel_norm_l_per_100km
        .filter(|v| *v > 0.0)
        .unwrap_or(suggested_veh_norm);
    let fuel_mode = normalize_fuel_price_mode(req.fuel_price_mode.as_deref());
    let fixed_fprice = if fuel_mode == "CONTRACT_FIXED" {
        req.fixed_fuel_price_ex_vat_vnd.unwrap_or(0).max(0)
    } else {
        0
    };
    let fuel_note = req.fuel_terms_note.as_deref().unwrap_or("").trim().to_string();
    let eff_ym = normalize_year_month(req.effective_from_month.as_deref(), &req.start_date);
    let (default_route, default_maps_url) = sanitize_and_resolve_contract_route_and_maps(
        req.default_route.as_deref().or(req.fixed_schedule_vi.as_deref()),
        req.default_maps_url.as_deref().or(req.fixed_maps_url.as_deref()),
    )?;

    crate::db::query(
        "INSERT INTO contracts (
            id, customer_profile_id, name, rental_model, start_date, end_date,
            operating_weekdays_csv, fixed_start_time, fixed_end_time,
            fixed_schedule_vi, fixed_schedule_ja, fixed_schedule_en, fixed_maps_url,
            target_dept, approver_account_id, paired_driver_id, paired_vehicle_id,
            km_calc_mode, daily_km_limit, monthly_km_limit, excess_km_rate_vnd,
            cca_no, cutoff_start_day, cutoff_end_day, base_monthly_fee_vnd,
            overtime_hourly_rate_vnd, weekend_start_time, weekend_end_time,
            sunday_holiday_extra_km, sunday_sub_day_rate_vnd, national_holiday_rate_vnd,
            overnight_rate_vnd, vat_percent,
            fuel_norm_l_per_100km, fuel_price_mode, fixed_fuel_price_ex_vat_vnd, fuel_terms_note,
            contract_note
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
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
    .bind(&default_route)
    .bind(&default_route)
    .bind(&default_route)
    .bind(&default_maps_url)
    .bind(req.target_dept.as_deref().unwrap_or(""))
    .bind(req.approver_account_id.as_deref().filter(|s| !s.is_empty()))
    .bind(eff_paired_driver.as_deref())
    .bind(eff_paired_vehicle.as_deref())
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
    .bind(fuel_norm)
    .bind(&fuel_mode)
    .bind(fixed_fprice)
    .bind(&fuel_note)
    .bind(req.contract_note.as_deref().unwrap_or(""))
    .execute(&state.db)
    .await?;

    upsert_contract_fuel_revision(
        &state.db,
        &id,
        &eff_ym,
        fuel_norm,
        &fuel_mode,
        fixed_fprice,
        &fuel_note,
    )
    .await?;
    sync_contract_billing_terms_row(&state.db, &id).await;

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
        state.invalidate_fixed_months_cache();
        let today_iso = state.active_today_iso().await;
        let today = parse_date(&today_iso).unwrap_or_else(|_| {
            NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid fallback date")
        });
        let ct_start = parse_date(&req.start_date)?;
        let anchor = if ct_start > today { ct_start } else { today };
        let ym1 = anchor.format("%Y-%m").to_string();
        generated_nos = generate_monthly_bookings_internal(&state, &id, &ym1, None, true).await?;
        target_ym = ym1.clone();
        if let Some(ym2) = next_year_month(&ym1) {
            if let Ok(mut m2_nos) =
                generate_monthly_bookings_internal(&state, &id, &ym2, None, true).await
            {
                if !m2_nos.is_empty() {
                    target_ym = format!("{} → {}", ym1, ym2);
                    generated_nos.append(&mut m2_nos);
                }
            }
        }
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
    let eff_paired_driver = req
        .paired_driver_id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string);
    let eff_paired_vehicle = resolve_effective_vehicle_for_pair(
        &state.db,
        eff_paired_driver.as_deref(),
        req.paired_vehicle_id.as_deref(),
    )
    .await;
    validate_contract_pair(
        &state,
        eff_paired_driver.as_deref(),
        eff_paired_vehicle.as_deref(),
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

    let cur_ct = crate::db::query(&format!(
        "SELECT {} FROM contracts ct WHERE ct.id = ?",
        CONTRACT_CT_COLS
    ))
        .bind(&id)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::not_found("Contract not found"))?;

    let prev_driver = cur_ct
        .try_get::<Option<String>, _>("paired_driver_id")
        .ok()
        .flatten()
        .unwrap_or_default();
    let prev_vehicle = cur_ct
        .try_get::<Option<String>, _>("paired_vehicle_id")
        .ok()
        .flatten()
        .unwrap_or_default();
    let next_driver = eff_paired_driver.as_deref().unwrap_or("");
    let next_vehicle = eff_paired_vehicle.as_deref().unwrap_or("");
    let schedule_or_pair_changed = prev_driver != next_driver
        || (!next_vehicle.is_empty() && prev_vehicle != next_vehicle)
        || cur_ct.get::<String, _>("rental_model").to_uppercase() != model
        || cur_ct.get::<String, _>("start_date") != req.start_date
        || cur_ct.get::<String, _>("end_date") != req.end_date
        || cur_ct.get::<String, _>("operating_weekdays_csv").to_lowercase() != days_csv
        || cur_ct.get::<String, _>("fixed_start_time") != fst
        || cur_ct.get::<String, _>("fixed_end_time") != fet;

    if matches!(model, "FIXED" | "SHARED") && schedule_or_pair_changed {
        check_fixed_contract_pair_conflicts(
            &state.db,
            eff_paired_driver.as_deref(),
            eff_paired_vehicle.as_deref(),
            &req.start_date,
            &req.end_date,
            &days_csv,
            fst,
            fet,
            Some(&id),
        )
        .await?;
    }

    let daily_lim = req
        .daily_km_limit
        .unwrap_or_else(|| cur_ct.get::<i64, _>("daily_km_limit"))
        .max(1);
    let std_days = standard_working_days_for_weekdays(&days_csv);
    let kmode = req
        .km_calc_mode
        .as_deref()
        .unwrap_or_else(|| {
            if model == "SPOT" {
                "DAILY"
            } else if req.monthly_km_limit.is_some() {
                "MONTHLY_POOL"
            } else {
                "DAILY"
            }
        });
    let monthly_lim = if model == "SPOT" && !kmode.eq_ignore_ascii_case("MONTHLY_POOL") {
        0
    } else {
        req.monthly_km_limit
            .filter(|m| *m > 0)
            .unwrap_or(daily_lim * std_days)
    };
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

    let prev_fuel_norm = cur_ct
        .try_get::<f64, _>("fuel_norm_l_per_100km")
        .unwrap_or(0.0);
    let prev_fuel_mode = normalize_fuel_price_mode(
        cur_ct.try_get::<String, _>("fuel_price_mode").ok().as_deref(),
    );
    let prev_fixed_fprice = cur_ct
        .try_get::<i64, _>("fixed_fuel_price_ex_vat_vnd")
        .unwrap_or(0)
        .max(0);
    let prev_fuel_note = cur_ct
        .try_get::<String, _>("fuel_terms_note")
        .unwrap_or_default();

    let fallback_norm = if prev_fuel_norm > 0.0 {
        prev_fuel_norm
    } else {
        resolve_vehicle_suggested_norm(
            &state.db,
            req.paired_driver_id.as_deref(),
            req.paired_vehicle_id.as_deref(),
        )
        .await
    };
    let fuel_norm = req
        .fuel_norm_l_per_100km
        .filter(|v| *v > 0.0)
        .unwrap_or(fallback_norm);
    let fuel_mode = req
        .fuel_price_mode
        .as_deref()
        .map(|s| normalize_fuel_price_mode(Some(s)))
        .unwrap_or_else(|| prev_fuel_mode.clone());
    let fixed_fprice = if fuel_mode == "CONTRACT_FIXED" {
        req.fixed_fuel_price_ex_vat_vnd
            .unwrap_or(prev_fixed_fprice)
            .max(0)
    } else {
        0
    };
    let fuel_note = req
        .fuel_terms_note
        .as_deref()
        .map(str::trim)
        .map(str::to_string)
        .unwrap_or_else(|| prev_fuel_note.clone());

    let prev_fixed_route: String = cur_ct
        .try_get::<String, _>("fixed_schedule_vi")
        .unwrap_or_default();
    let prev_fixed_maps: String = cur_ct
        .try_get::<String, _>("fixed_maps_url")
        .unwrap_or_default();
    let (next_default_route, next_default_maps_url) = if req.default_route.is_some()
        || req.fixed_schedule_vi.is_some()
        || req.default_maps_url.is_some()
        || req.fixed_maps_url.is_some()
    {
        sanitize_and_resolve_contract_route_and_maps(
            req.default_route
                .as_deref()
                .or(req.fixed_schedule_vi.as_deref())
                .or(Some(prev_fixed_route.as_str())),
            req.default_maps_url
                .as_deref()
                .or(req.fixed_maps_url.as_deref()),
        )?
    } else {
        sanitize_and_resolve_contract_route_and_maps(
            Some(prev_fixed_route.as_str()),
            Some(prev_fixed_maps.as_str()),
        )?
    };

    crate::db::query(
        "UPDATE contracts
         SET customer_profile_id = ?, name = ?, rental_model = ?, start_date = ?, end_date = ?,
             operating_weekdays_csv = ?, fixed_start_time = ?, fixed_end_time = ?,
             fixed_schedule_vi = ?, fixed_schedule_ja = ?, fixed_schedule_en = ?, fixed_maps_url = ?,
             target_dept = ?,
             approver_account_id = ?, paired_driver_id = ?, paired_vehicle_id = ?, km_calc_mode = ?,
             daily_km_limit = ?, monthly_km_limit = ?, excess_km_rate_vnd = ?,
             cca_no = ?, cutoff_start_day = ?, cutoff_end_day = ?, base_monthly_fee_vnd = ?,
             overtime_hourly_rate_vnd = ?, weekend_start_time = ?, weekend_end_time = ?,
             sunday_holiday_extra_km = ?, sunday_sub_day_rate_vnd = ?, national_holiday_rate_vnd = ?,
             overnight_rate_vnd = ?, vat_percent = ?,
             fuel_norm_l_per_100km = ?, fuel_price_mode = ?, fixed_fuel_price_ex_vat_vnd = ?, fuel_terms_note = ?,
             contract_note = ?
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
    .bind(&next_default_route)
    .bind(&next_default_route)
    .bind(&next_default_route)
    .bind(&next_default_maps_url)
    .bind(req.target_dept.as_deref().unwrap_or(""))
    .bind(req.approver_account_id.as_deref().filter(|s| !s.is_empty()))
    .bind(eff_paired_driver.as_deref())
    .bind(eff_paired_vehicle.as_deref())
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
    .bind(fuel_norm)
    .bind(&fuel_mode)
    .bind(fixed_fprice)
    .bind(&fuel_note)
    .bind(req.contract_note.as_deref().unwrap_or(""))
    .bind(&id)
    .execute(&state.db)
    .await?;

    let fuel_terms_changed = (fuel_norm - prev_fuel_norm).abs() > 1e-6
        || fuel_mode != prev_fuel_mode
        || fixed_fprice != prev_fixed_fprice
        || fuel_note != prev_fuel_note;
    let existing_rev_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM contract_fuel_term_revisions WHERE contract_id = ?",
    )
    .bind(&id)
    .fetch_one(&state.db)
    .await
    .unwrap_or(0);

    if fuel_terms_changed || req.effective_from_month.is_some() || existing_rev_count == 0 {
        let today_iso = state.active_today_iso().await;
        let default_ym = if existing_rev_count == 0 {
            &req.start_date
        } else {
            &today_iso
        };
        let eff_ym = normalize_year_month(req.effective_from_month.as_deref(), default_ym);
        upsert_contract_fuel_revision(
            &state.db,
            &id,
            &eff_ym,
            fuel_norm,
            &fuel_mode,
            fixed_fprice,
            &fuel_note,
        )
        .await?;
    }

    // Ensure & sync contract_billing_terms immediately so any open billing report reflects the updated Contract Master!
    sync_contract_billing_terms_row(&state.db, &id).await;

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

    if model == "FIXED" {
        state.invalidate_fixed_months_cache();
        if !next_default_route.is_empty()
            && (next_default_route != prev_fixed_route || next_default_maps_url != prev_fixed_maps)
        {
            let today_iso = state.active_today_iso().await;
            let _ = crate::db::query(
                "UPDATE bookings
                 SET route_vi = ?, route_ja = ?, route_en = ?, maps_url = ?
                 WHERE contract_id = ?
                   AND trip_step = 'WAITING'
                   AND start_date >= ?
                   AND (
                       COALESCE(BTRIM(route_vi), '') = ''
                       OR route_vi = 'Tuyến cố định theo Hợp đồng tháng'
                       OR route_vi = ?
                   )",
            )
            .bind(&next_default_route)
            .bind(&next_default_route)
            .bind(&next_default_route)
            .bind(&next_default_maps_url)
            .bind(&id)
            .bind(&today_iso)
            .bind(&prev_fixed_route)
            .execute(&state.db)
            .await;
            let _ = state.ws_tx.send(WsEvent::StateSynced {
                collection: "bookings".to_string(),
            });
        }
        let _ = sync_and_promote_fixed_contract_bookings(&state, &id).await;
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
    let src = crate::db::query(&format!(
        "SELECT {} FROM contracts ct WHERE ct.id = ?",
        CONTRACT_CT_COLS
    ))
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

    let src_fuel_norm = src
        .try_get::<f64, _>("fuel_norm_l_per_100km")
        .unwrap_or(13.0)
        .max(1.0);
    let src_fuel_mode = normalize_fuel_price_mode(
        src.try_get::<String, _>("fuel_price_mode").ok().as_deref(),
    );
    let src_fixed_fprice = src
        .try_get::<i64, _>("fixed_fuel_price_ex_vat_vnd")
        .unwrap_or(0)
        .max(0);
    let src_fuel_note = src
        .try_get::<String, _>("fuel_terms_note")
        .unwrap_or_default();
    let src_fixed_route = src
        .try_get::<String, _>("fixed_schedule_vi")
        .unwrap_or_default();
    let src_fixed_maps = src
        .try_get::<String, _>("fixed_maps_url")
        .unwrap_or_default();

    crate::db::query(
        "INSERT INTO contracts (
            id, customer_profile_id, name, rental_model, start_date, end_date,
            operating_weekdays_csv, fixed_start_time, fixed_end_time,
            fixed_schedule_vi, fixed_schedule_ja, fixed_schedule_en, fixed_maps_url,
            target_dept, approver_account_id, paired_driver_id, paired_vehicle_id,
            km_calc_mode, daily_km_limit, monthly_km_limit, excess_km_rate_vnd,
            cca_no, cutoff_start_day, cutoff_end_day, base_monthly_fee_vnd,
            overtime_hourly_rate_vnd, weekend_start_time, weekend_end_time,
            sunday_holiday_extra_km, sunday_sub_day_rate_vnd, national_holiday_rate_vnd,
            overnight_rate_vnd, vat_percent,
            fuel_norm_l_per_100km, fuel_price_mode, fixed_fuel_price_ex_vat_vnd, fuel_terms_note,
            contract_note
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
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
    .bind(&src_fixed_route)
    .bind(&src_fixed_route)
    .bind(&src_fixed_route)
    .bind(&src_fixed_maps)
    .bind(src.get::<String, _>("target_dept"))
    .bind(src.get::<Option<String>, _>("approver_account_id"))
    .bind(req.paired_driver_id)
    .bind(req.paired_vehicle_id)
    .bind(src.get::<String, _>("km_calc_mode"))
    .bind(src.get::<i64, _>("daily_km_limit"))
    .bind(src.get::<i64, _>("monthly_km_limit"))
    .bind(src.get::<i64, _>("excess_km_rate_vnd"))
    .bind(format!("CCA-{}", new_id))
    .bind(src.try_get::<i64, _>("cutoff_start_day").unwrap_or(1))
    .bind(src.try_get::<i64, _>("cutoff_end_day").unwrap_or(31))
    .bind(src.try_get::<i64, _>("base_monthly_fee_vnd").unwrap_or(34500000))
    .bind(src.try_get::<i64, _>("overtime_hourly_rate_vnd").unwrap_or(94000))
    .bind(src.try_get::<String, _>("weekend_start_time").unwrap_or_else(|_| "08:00".to_string()))
    .bind(src.try_get::<String, _>("weekend_end_time").unwrap_or_else(|_| "17:00".to_string()))
    .bind(src.try_get::<i64, _>("sunday_holiday_extra_km").unwrap_or(100))
    .bind(src.try_get::<i64, _>("sunday_sub_day_rate_vnd").unwrap_or(1470000))
    .bind(src.try_get::<i64, _>("national_holiday_rate_vnd").unwrap_or(1920000))
    .bind(src.try_get::<i64, _>("overnight_rate_vnd").unwrap_or(520000))
    .bind(src.try_get::<f64, _>("vat_percent").unwrap_or(8.0))
    .bind(src_fuel_norm)
    .bind(&src_fuel_mode)
    .bind(src_fixed_fprice)
    .bind(&src_fuel_note)
    .bind(src.get::<String, _>("contract_note"))
    .execute(&state.db)
    .await?;

    let clone_eff_ym = normalize_year_month(None, &sd);
    upsert_contract_fuel_revision(
        &state.db,
        &new_id,
        &clone_eff_ym,
        src_fuel_norm,
        &src_fuel_mode,
        src_fixed_fprice,
        &src_fuel_note,
    )
    .await?;
    sync_contract_billing_terms_row(&state.db, &new_id).await;

    let mut generated_nos: Vec<String> = Vec::new();
    let mut target_ym = String::new();
    if src_model.eq_ignore_ascii_case("FIXED") {
        state.invalidate_fixed_months_cache();
        let today_iso = state.active_today_iso().await;
        let today = parse_date(&today_iso).unwrap_or_else(|_| {
            NaiveDate::from_ymd_opt(2026, 12, 7).expect("valid fallback date")
        });
        let ct_start = parse_date(&sd)?;
        let anchor = if ct_start > today { ct_start } else { today };
        let ym1 = anchor.format("%Y-%m").to_string();
        generated_nos =
            generate_monthly_bookings_internal(&state, &new_id, &ym1, None, true).await?;
        target_ym = ym1.clone();
        if let Some(ym2) = next_year_month(&ym1) {
            if let Ok(mut m2_nos) =
                generate_monthly_bookings_internal(&state, &new_id, &ym2, None, true).await
            {
                if !m2_nos.is_empty() {
                    target_ym = format!("{} → {}", ym1, ym2);
                    generated_nos.append(&mut m2_nos);
                }
            }
        }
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

async fn delete_contract_fuel_revision(
    State(state): State<AppState>,
    auth: AuthUser,
    Path((id, effective_month)): Path<(String, String)>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let total_revs: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM contract_fuel_term_revisions WHERE contract_id = ?",
    )
    .bind(&id)
    .fetch_one(&state.db)
    .await?;
    if total_revs <= 1 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Hợp đồng phải giữ lại ít nhất 1 mốc hiệu lực định mức nhiên liệu gốc.",
        ));
    }

    crate::db::query(
        "DELETE FROM contract_fuel_term_revisions WHERE contract_id = ? AND effective_month = ?",
    )
    .bind(&id)
    .bind(effective_month.trim())
    .execute(&state.db)
    .await?;

    // Sync contracts row to the latest remaining revision
    if let Some(latest) = crate::db::query(
        "SELECT fuel_norm_l_per_100km, fuel_price_mode, fixed_fuel_price_ex_vat_vnd, note
         FROM contract_fuel_term_revisions
         WHERE contract_id = ?
         ORDER BY effective_month DESC
         LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    {
        let _ = crate::db::query(
            "UPDATE contracts
             SET fuel_norm_l_per_100km = ?, fuel_price_mode = ?, fixed_fuel_price_ex_vat_vnd = ?, fuel_terms_note = ?
             WHERE id = ?",
        )
        .bind(latest.get::<f64, _>("fuel_norm_l_per_100km"))
        .bind(latest.get::<String, _>("fuel_price_mode"))
        .bind(latest.get::<i64, _>("fixed_fuel_price_ex_vat_vnd"))
        .bind(latest.get::<String, _>("note"))
        .bind(&id)
        .execute(&state.db)
        .await;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "customers".to_string(),
    });

    Ok(api_ok(serde_json::json!({
        "contract_id": id,
        "deleted_effective_month": effective_month.trim()
    })))
}

pub fn next_year_month(ym: &str) -> Option<String> {
    let parts: Vec<&str> = ym.trim().split('-').collect();
    if parts.len() != 2 {
        return None;
    }
    let y: i32 = parts[0].parse().ok()?;
    let m: u32 = parts[1].parse().ok()?;
    if !(1..=12).contains(&m) {
        return None;
    }
    let (ny, nm) = if m == 12 { (y + 1, 1) } else { (y, m + 1) };
    Some(format!("{:04}-{:02}", ny, nm))
}

/// Returns up to 6 `YYYY-MM` months overlapping `[from_date..to_date]` that are `>= min_ym`.
pub fn year_months_overlapping_window(from_date: &str, to_date: &str, min_ym: &str) -> Vec<String> {
    let Ok(sd) = parse_date(from_date) else {
        return Vec::new();
    };
    let ed = parse_date(to_date).unwrap_or(sd);
    if ed < sd {
        return Vec::new();
    }
    let start_ym = format!("{:04}-{:02}", sd.year(), sd.month());
    let end_ym = format!("{:04}-{:02}", ed.year(), ed.month());
    let mut cur = if !min_ym.is_empty() && start_ym.as_str() < min_ym {
        min_ym.to_string()
    } else {
        start_ym
    };
    let mut out = Vec::new();
    while cur <= end_ym && out.len() < 6 {
        out.push(cur.clone());
        let Some(nx) = next_year_month(&cur) else {
            break;
        };
        cur = nx;
    }
    out
}

/// Ensures every active/upcoming `FIXED` contract overlapping `[from_date..to_date]` (for months `>= today_ym`)
/// has its monthly weekday bookings generated. Uses `state.ensured_fixed_months` for 0-query O(1) cache hits!
pub async fn ensure_fixed_contracts_for_window(
    state: &AppState,
    from_date: &str,
    to_date: &str,
) -> Result<usize, ApiError> {
    let today_iso = state.today_iso();
    let today_ym = if today_iso.len() >= 7 {
        &today_iso[..7]
    } else {
        "2026-12"
    };
    let candidate_months = year_months_overlapping_window(from_date, to_date, today_ym);
    if candidate_months.is_empty() {
        return Ok(0);
    }

    let missing_months: Vec<String> = {
        let Ok(guard) = state.ensured_fixed_months.lock() else {
            return Ok(0);
        };
        candidate_months
            .into_iter()
            .filter(|ym| !guard.contains(ym))
            .collect()
    };
    if missing_months.is_empty() {
        return Ok(0);
    }

    let mut total_generated = 0_usize;
    for ym in missing_months {
        let parts: Vec<&str> = ym.split('-').collect();
        if parts.len() != 2 {
            continue;
        }
        let Ok(y) = parts[0].parse::<i32>() else { continue };
        let Ok(m) = parts[1].parse::<u32>() else { continue };
        let Some(m_start) = NaiveDate::from_ymd_opt(y, m, 1) else { continue };
        let Some(nx_start) = (if m == 12 {
            NaiveDate::from_ymd_opt(y + 1, 1, 1)
        } else {
            NaiveDate::from_ymd_opt(y, m + 1, 1)
        }) else {
            continue;
        };
        let m_end = nx_start.pred_opt().unwrap_or(m_start);
        let m_start_iso = m_start.format("%Y-%m-%d").to_string();
        let m_end_iso = m_end.format("%Y-%m-%d").to_string();

        let contract_ids: Vec<String> = crate::db::query_scalar(
            "SELECT id FROM contracts
             WHERE rental_model = 'FIXED'
               AND start_date <= ?
               AND (end_date = '' OR end_date >= ?)
             ORDER BY id ASC",
        )
        .bind(&m_end_iso)
        .bind(&m_start_iso)
        .fetch_all(&state.db)
        .await?;

        let mut all_ok = true;
        for cid in contract_ids {
            match generate_monthly_bookings_internal(state, &cid, &ym, None, true).await {
                Ok(nos) => total_generated += nos.len(),
                Err(_) => all_ok = false,
            }
        }

        if all_ok {
            if let Ok(mut guard) = state.ensured_fixed_months.lock() {
                guard.insert(ym);
            }
        }
    }

    Ok(total_generated)
}

/// Ensures rolling 2-month schedules (`today_ym` and `next_month(today_ym)`, plus upcoming `FIXED` contracts
/// starting in the next month) are generated on server boot and daily/monthly rollover.
pub async fn ensure_fixed_contracts_rolling_2m(
    state: &AppState,
    today_iso: &str,
) -> Result<usize, ApiError> {
    let Ok(today) = parse_date(today_iso) else {
        return Ok(0);
    };
    let horizon = (today + Duration::days(40)).format("%Y-%m-%d").to_string();
    ensure_fixed_contracts_for_window(state, today_iso, &horizon).await
}

async fn generate_monthly_bookings_internal(
    state: &AppState,
    contract_id: &str,
    year_month: &str,
    route_vi: Option<String>,
    allow_empty_if_out_of_range: bool,
) -> Result<Vec<String>, ApiError> {
    let ct = crate::db::query(&format!(
        "SELECT {}, c.name AS customer_name, c.phone AS customer_phone, c.email AS customer_email,
                COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vehicle_id,
                v.branch_id AS vehicle_branch_id, v.seats AS vehicle_seats
         FROM contracts ct
         JOIN customer_profiles c ON c.id = ct.customer_profile_id
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
         WHERE ct.id = ?",
        CONTRACT_CT_COLS
    ))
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
    let eff_start_iso = eff_start.format("%Y-%m-%d").to_string();
    let eff_end_iso = eff_end.format("%Y-%m-%d").to_string();

    let days_csv: String = ct.get("operating_weekdays_csv");
    let allowed: Vec<String> = days_csv
        .split(',')
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty())
        .collect();

    let candidate_days: Vec<(NaiveDate, String)> = dates_between(eff_start, eff_end)
        .into_iter()
        .filter(|d| allowed.is_empty() || allowed.iter().any(|w| w == weekday_code(*d)))
        .map(|d| (d, d.format("%Y-%m-%d").to_string()))
        .collect();
    if candidate_days.is_empty() {
        return Ok(Vec::new());
    }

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
    let cphone = crate::domain::crypto_vault::decrypt_phone(&ct.get::<String, _>("customer_phone"));
    let cemail: String = ct.get("customer_email");
    let rmodel: String = ct.get("rental_model");
    let fixed_route_vi: String = ct.get("fixed_schedule_vi");
    let fixed_maps_raw: String = ct
        .try_get::<String, _>("fixed_maps_url")
        .unwrap_or_default();
    let has_custom_route_override = route_vi.as_ref().map(|s| !s.trim().is_empty()).unwrap_or(false);
    let route = route_vi
        .filter(|s| !s.trim().is_empty())
        .or_else(|| {
            if fixed_route_vi.trim().is_empty() {
                None
            } else {
                Some(fixed_route_vi.clone())
            }
        })
        .unwrap_or_else(|| "Tuyến cố định theo Hợp đồng tháng".to_string());
    let eff_maps_url = if has_custom_route_override {
        crate::routes::dispatch::resolve_or_generate_multi_stop_maps_url(None, &route)
    } else if !fixed_maps_raw.trim().is_empty() {
        fixed_maps_raw.trim().to_string()
    } else if !fixed_route_vi.trim().is_empty() {
        crate::routes::dispatch::resolve_or_generate_multi_stop_maps_url(None, &route)
    } else {
        String::new()
    };

    // Resolve primary assigned account for this contract (if any) so generated trips bind accurately
    let primary_acc_direct = crate::db::query(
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
    let primary_acc = match primary_acc_direct {
        Some(r) => Some(r),
        None => {
            crate::db::query(
                "SELECT a.id, a.full_name, a.phone, a.email, a.ui_lang
                 FROM accounts a
                 JOIN customer_profiles cp ON cp.id = a.customer_profile_id
                 WHERE a.customer_profile_id = ?
                   AND a.status = 'ACTIVE'
                   AND (cp.profile_type = 'INDIVIDUAL' OR LOWER(TRIM(a.full_name)) = LOWER(TRIM(?)))
                 ORDER BY a.role ASC, a.id ASC
                 LIMIT 1",
            )
            .bind(&cprof_id)
            .bind(&cname)
            .fetch_optional(&state.db)
            .await?
        }
    };
    let assigned_acc_id = primary_acc
        .as_ref()
        .map(|r| r.get::<String, _>("id"));
    let eff_passenger = primary_acc
        .as_ref()
        .map(|r| r.get::<String, _>("full_name"))
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| cname.clone());
    let eff_phone_plain = primary_acc
        .as_ref()
        .map(|r| crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")))
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| cphone.clone());
    let eff_phone = crate::domain::crypto_vault::encrypt_phone(&eff_phone_plain)?;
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
    let eff_pax_low = eff_passenger.trim().to_lowercase();
    let req_acc_ref = assigned_acc_id.as_deref().unwrap_or("");

    // Batch-load existing contract trips, passenger busy trips/calendars, and driver/vehicle conflict snapshot in 1 wave!
    let (existing_ct_rows, pax_bk_rows, pax_cal_rows, mut conflict_snap_opt) = tokio::try_join!(
        async {
            crate::db::query(
                "SELECT start_date, COALESCE(NULLIF(end_date, ''), start_date) AS end_date
                 FROM bookings
                 WHERE contract_id = ?
                   AND NOT (COALESCE(NULLIF(end_date, ''), start_date) < ? OR start_date > ?)
                   AND status NOT IN ('CANCELLED', 'REJECTED')",
            )
            .bind(contract_id)
            .bind(&eff_start_iso)
            .bind(&eff_end_iso)
            .fetch_all(&state.db)
            .await
            .map_err(ApiError::from)
        },
        async {
            crate::db::query(
                "SELECT start_date, COALESCE(NULLIF(end_date, ''), start_date) AS end_date
                 FROM bookings
                 WHERE status NOT IN ('CANCELLED', 'REJECTED')
                   AND NOT (COALESCE(NULLIF(end_date, ''), start_date) < ? OR start_date > ?)
                   AND start_time < ? AND end_time > ?
                   AND (
                       (? != '' AND requester_account_id = ?)
                       OR (customer_profile_id = ? AND LOWER(TRIM(passenger_name)) = ?)
                   )",
            )
            .bind(&eff_start_iso)
            .bind(&eff_end_iso)
            .bind(&et_time)
            .bind(&st_time)
            .bind(req_acc_ref)
            .bind(req_acc_ref)
            .bind(&cprof_id)
            .bind(&eff_pax_low)
            .fetch_all(&state.db)
            .await
            .map_err(ApiError::from)
        },
        async {
            crate::db::query(
                "SELECT schedule_date
                 FROM customer_calendar_schedules
                 WHERE status != 'CANCELLED'
                   AND schedule_date >= ? AND schedule_date <= ?
                   AND start_time < ? AND end_time > ?
                   AND (
                       (? != '' AND owner_account_id = ?)
                       OR (customer_profile_id = ? AND LOWER(TRIM(passenger_name)) = ?)
                   )",
            )
            .bind(&eff_start_iso)
            .bind(&eff_end_iso)
            .bind(&et_time)
            .bind(&st_time)
            .bind(req_acc_ref)
            .bind(req_acc_ref)
            .bind(&cprof_id)
            .bind(&eff_pax_low)
            .fetch_all(&state.db)
            .await
            .map_err(ApiError::from)
        },
        async {
            if vid.is_some() && did.is_some() {
                DispatchConflictSnapshot::load(
                    &state.db,
                    &eff_start_iso,
                    &eff_end_iso,
                    &st_time,
                    &et_time,
                    None,
                )
                .await
                .map(Some)
            } else {
                Ok(None)
            }
        }
    )?;

    let mut covered_dates: HashSet<String> = HashSet::new();
    for r in existing_ct_rows {
        let s: String = r.get("start_date");
        let e: String = r.get("end_date");
        for (_, d_iso) in &candidate_days {
            if d_iso.as_str() >= s.as_str() && d_iso.as_str() <= e.as_str() {
                covered_dates.insert(d_iso.clone());
            }
        }
    }

    let mut pax_busy_dates: HashSet<String> = HashSet::new();
    for r in pax_bk_rows {
        let s: String = r.get("start_date");
        let e: String = r.get("end_date");
        for (_, d_iso) in &candidate_days {
            if d_iso.as_str() >= s.as_str() && d_iso.as_str() <= e.as_str() {
                pax_busy_dates.insert(d_iso.clone());
            }
        }
    }
    for r in pax_cal_rows {
        pax_busy_dates.insert(r.get::<String, _>("schedule_date"));
    }

    let mut planned_rows: Vec<(String, &'static str, &'static str)> = Vec::new();
    for (day, day_str) in candidate_days {
        if covered_dates.contains(&day_str) || pax_busy_dates.contains(&day_str) {
            continue;
        }
        let (status, color) = if let Some(ref mut snap) = conflict_snap_opt {
            match snap.check_resource_conflict_on_single_day(
                day,
                &day_str,
                vid.as_deref(),
                did.as_deref(),
                Some(&cprof_id),
            ) {
                None => ("CONFIRMED", "GREEN"),
                Some(ref detail)
                    if detail.contains("bảo dưỡng") || detail.contains("nghỉ phép") =>
                {
                    ("NEED_SUB", "YELLOW")
                }
                Some(_) => continue,
            }
        } else {
            ("DRAFT", "YELLOW")
        };
        planned_rows.push((day_str, status, color));
    }

    if planned_rows.is_empty() {
        return Ok(Vec::new());
    }

    let generated_nos =
        next_booking_nos_batch(&state.db, "CT", &eff_start_iso, planned_rows.len()).await?;

    let mut qb: QueryBuilder<Postgres> = QueryBuilder::new(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats,
            driver_id, vehicle_id, color_state, status, trip_step, payment_type,
            route_vi, route_ja, route_en, maps_url
         ) ",
    );
    qb.push_values(
        planned_rows.iter().zip(generated_nos.iter()),
        |mut b, ((day_str, status, color), bno)| {
            b.push_bind(format!("BK-{}", Uuid::new_v4()))
                .push_bind(bno)
                .push_bind(&branch_id)
                .push_bind(contract_id)
                .push_bind(&cprof_id)
                .push_bind(&assigned_acc_id)
                .push_bind(&rmodel)
                .push_bind(0_i64)
                .push_bind(&eff_passenger)
                .push_bind(&eff_phone)
                .push_bind(&eff_email)
                .push_bind(&eff_lang)
                .push_bind(day_str)
                .push_bind(day_str)
                .push_bind(&st_time)
                .push_bind(&et_time)
                .push_bind(seats)
                .push_bind(&did)
                .push_bind(&vid)
                .push_bind(*color)
                .push_bind(*status)
                .push_bind("WAITING")
                .push_bind("INVOICE")
                .push_bind(&route)
                .push_bind(&route)
                .push_bind(&route)
                .push_bind(&eff_maps_url);
        },
    );
    qb.build().execute(&state.db).await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "bookings".to_string(),
    });

    Ok(generated_nos)
}

/// Promotes DRAFT / WAITING monthly bookings of a FIXED contract once a valid driver & vehicle pair is assigned,
/// and generates any missing monthly weekday bookings for the contract's active/upcoming anchor month.
pub async fn sync_and_promote_fixed_contract_bookings(
    state: &AppState,
    contract_id: &str,
) -> Result<usize, ApiError> {
    let Some(ct) = crate::db::query(
        "SELECT ct.id, ct.customer_profile_id, ct.rental_model, ct.start_date, ct.end_date,
                ct.fixed_start_time, ct.fixed_end_time, ct.paired_driver_id,
                COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vehicle_id
         FROM contracts ct
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         WHERE ct.id = ? LIMIT 1",
    )
    .bind(contract_id)
    .fetch_optional(&state.db)
    .await?
    else {
        return Ok(0);
    };

    let rmodel: String = ct.get("rental_model");
    if !rmodel.eq_ignore_ascii_case("FIXED") {
        return Ok(0);
    }

    let cprof_id: String = ct.get("customer_profile_id");
    let fst: String = ct.get("fixed_start_time");
    let fet: String = ct.get("fixed_end_time");
    let did: Option<String> = ct
        .get::<Option<String>, _>("paired_driver_id")
        .filter(|s| !s.trim().is_empty());
    let vid: Option<String> = ct
        .get::<Option<String>, _>("eff_vehicle_id")
        .filter(|s| !s.trim().is_empty());

    let today_iso = state.active_today_iso().await;
    let mut updated_cnt = 0_usize;

    if let (Some(ref d_str), Some(ref v_str)) = (&did, &vid) {
        let pending_bks = crate::db::query(
            "SELECT id, start_date, end_date, status
             FROM bookings
             WHERE contract_id = ?
               AND trip_step = 'WAITING'
               AND start_date >= ?
               AND (
                   status = 'DRAFT'
                   OR COALESCE(vehicle_id, '') != ?
                   OR COALESCE(driver_id, '') != ?
                   OR start_time != ?
                   OR end_time != ?
               )
             ORDER BY start_date ASC",
        )
        .bind(contract_id)
        .bind(&today_iso)
        .bind(v_str)
        .bind(d_str)
        .bind(&fst)
        .bind(&fet)
        .fetch_all(&state.db)
        .await?;

        for bk in pending_bks {
            let bid: String = bk.get("id");
            let b_sd: String = bk.get("start_date");
            let b_ed: String = bk.get("end_date");
            let chk = check_booking_conflicts(
                &state.db,
                &BookingConflictParams {
                    vehicle_id: Some(v_str.as_str()),
                    driver_id: Some(d_str.as_str()),
                    customer_profile_id: Some(&cprof_id),
                    requester_account_id: None,
                    passenger_name: None,
                    is_walk_in: false,
                    guest_phone: None,
                    contract_id: Some(contract_id),
                    rental_type: Some("FIXED"),
                    start_date: &b_sd,
                    end_date: &b_ed,
                    start_time: &fst,
                    end_time: &fet,
                    exclude_booking_id: Some(&bid),
                    exclude_calendar_id: None,
                },
            )
            .await;

            let (next_status, next_color) = match chk {
                Ok(()) => ("CONFIRMED", "GREEN"),
                Err(ref e)
                    if e.detail
                        .as_deref()
                        .map(|d| d.contains("bảo dưỡng") || d.contains("nghỉ phép"))
                        .unwrap_or(false) =>
                {
                    ("NEED_SUB", "YELLOW")
                }
                Err(_) => continue,
            };

            crate::db::query(
                "UPDATE bookings
                 SET driver_id = ?, vehicle_id = ?, start_time = ?, end_time = ?,
                     status = ?, color_state = ?
                 WHERE id = ?",
            )
            .bind(d_str)
            .bind(v_str)
            .bind(&fst)
            .bind(&fet)
            .bind(next_status)
            .bind(next_color)
            .bind(&bid)
            .execute(&state.db)
            .await?;
            updated_cnt += 1;
        }
    }

    let sdate: String = ct.get("start_date");
    let edate: String = ct.get("end_date");
    if !edate.trim().is_empty() {
        let _ = crate::db::query(
            "UPDATE bookings
             SET status = 'CANCELLED'
             WHERE contract_id = ?
               AND rental_type = 'FIXED'
               AND trip_step = 'WAITING'
               AND start_date >= ?
               AND (start_date < ? OR start_date > ?)",
        )
        .bind(contract_id)
        .bind(&today_iso)
        .bind(&sdate)
        .bind(&edate)
        .execute(&state.db)
        .await;
    }

    if let (Ok(today), Ok(ct_start)) = (parse_date(&today_iso), parse_date(&sdate)) {
        let anchor = if ct_start > today { ct_start } else { today };
        let ym1 = anchor.format("%Y-%m").to_string();
        if let Ok(gen_nos) =
            generate_monthly_bookings_internal(state, contract_id, &ym1, None, true).await
        {
            updated_cnt += gen_nos.len();
        }
        if let Some(ym2) = next_year_month(&ym1) {
            if let Ok(gen_nos_2) =
                generate_monthly_bookings_internal(state, contract_id, &ym2, None, true).await
            {
                updated_cnt += gen_nos_2.len();
            }
        }
    }

    if updated_cnt > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });
    }
    Ok(updated_cnt)
}

/// Repairs any existing FIXED contracts that have paired driver & vehicle but orphaned DRAFT bookings (such as C34).
pub async fn heal_orphaned_fixed_contract_drafts(pool: &sqlx::PgPool) -> Result<(), ApiError> {
    let rows = crate::db::query(
        "SELECT DISTINCT ct.id, ct.paired_driver_id,
                COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vid,
                ct.fixed_start_time, ct.fixed_end_time
         FROM contracts ct
         JOIN bookings b ON b.contract_id = ct.id
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         WHERE ct.rental_model = 'FIXED'
           AND COALESCE(ct.paired_driver_id, '') != ''
           AND COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id, '') != ''
           AND b.status = 'DRAFT'
           AND b.trip_step = 'WAITING'",
    )
    .fetch_all(pool)
    .await?;

    for r in rows {
        let cid: String = r.get("id");
        let did: String = r.get("paired_driver_id");
        let vid: String = r.get("eff_vid");
        let fst: String = r.get("fixed_start_time");
        let fet: String = r.get("fixed_end_time");
        let _ = crate::db::query(
            "UPDATE bookings b
             SET driver_id = ?, vehicle_id = ?, start_time = ?, end_time = ?,
                 status = 'CONFIRMED', color_state = 'GREEN'
             WHERE b.contract_id = ?
               AND b.status = 'DRAFT'
               AND b.trip_step = 'WAITING'
               AND NOT EXISTS (
                   SELECT 1 FROM bookings o
                   WHERE o.id != b.id
                     AND o.status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB')
                     AND NOT (o.end_date < b.start_date OR o.start_date > b.end_date)
                     AND (o.vehicle_id = ? OR o.driver_id = ?)
                     AND o.start_time < ? AND o.end_time > ?
               )",
        )
        .bind(&did)
        .bind(&vid)
        .bind(&fst)
        .bind(&fet)
        .bind(&cid)
        .bind(&vid)
        .bind(&did)
        .bind(&fet)
        .bind(&fst)
        .execute(pool)
        .await;
    }
    Ok(())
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

#[cfg(test)]
mod tests {
    use super::sanitize_and_resolve_contract_route_and_maps;

    #[test]
    fn contract_expected_route_auto_generates_maps_url_and_validates_scheme() {
        // Empty expected route and maps URL remain empty (optional on Contract Master)
        let (r0, m0) = sanitize_and_resolve_contract_route_and_maps(None, None).unwrap();
        assert_eq!(r0, "");
        assert_eq!(m0, "");

        // Entering an expected multi-stop route without a custom link auto-generates Google Maps Directions URL
        let (r1, m1) = sanitize_and_resolve_contract_route_and_maps(
            Some("Lotte Center -> KCN Thăng Long"),
            Some(""),
        )
        .unwrap();
        assert_eq!(r1, "Lotte Center -> KCN Thăng Long");
        assert!(m1.starts_with("https://www.google.com/maps/dir/?api=1&origin="));
        assert!(m1.contains("&destination="));

        // Explicit valid https:// Google Maps link is preserved
        let custom_link = "https://maps.google.com/?q=21.11860,105.78120";
        let (r2, m2) = sanitize_and_resolve_contract_route_and_maps(
            Some("Đào Tấn -> KCN Thăng Long"),
            Some(custom_link),
        )
        .unwrap();
        assert_eq!(r2, "Đào Tấn -> KCN Thăng Long");
        assert_eq!(m2, custom_link);

        // Non-http(s) scheme is strictly rejected
        assert!(sanitize_and_resolve_contract_route_and_maps(
            Some("A -> B"),
            Some("javascript:alert(1)"),
        )
        .is_err());
    }
}
