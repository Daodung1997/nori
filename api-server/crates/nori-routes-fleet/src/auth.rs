use axum::{
    extract::State,
    http::{header::AUTHORIZATION, HeaderMap},
    routing::{get, patch, post},
    Json, Router,
};
use chrono::{Duration, Utc};
use rand::Rng;
use serde::{Deserialize, Serialize};
use sqlx::Row;
use uuid::Uuid;

use crate::{
    auth_guard::{
        current_vietnam_day_iso, extract_client_ip, generate_refresh_token_pair,
        hash_refresh_token, issue_access_jwt_with_fp, issue_biometric_jwt,
        next_vietnam_midnight_utc, parse_utc_timestamp_flexible, password_fingerprint,
        verify_active_jwt, verify_jwt, AuthUser,
    },
    domain::{
        compact_ids::{
            next_account_id_for_role, next_compact_entity_id, next_individual_customer_code,
        },
        crypto_vault::{
            decrypt_phone, encrypt_phone, hash_otp_code, phone_blind_index,
            phone_last4_blind_index, verify_otp_code,
        },
        email_templates::send_and_log_email,
        validation::{
            ensure_account_unique, hash_password, normalize_email, normalize_phone,
            validate_password_level1, verify_password,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/auth/web/login", post(web_login))
        .route("/auth/customer/login", post(customer_login))
        .route("/auth/customer/register", post(customer_register))
        .route("/auth/driver/login", post(driver_login))
        .route("/auth/refresh", post(refresh_access_token))
        .route("/auth/logout", post(logout_session))
        .route("/auth/otp/request", post(request_otp))
        .route("/auth/password/reset", post(reset_password_with_otp))
        .route("/auth/me", get(get_me))
        .route("/auth/settings", patch(update_settings))
}

#[derive(Serialize)]
pub struct AccountDto {
    pub id: String,
    pub role: String,
    pub login_id: Option<String>,
    pub phone: String,
    pub email: String,
    pub full_name: String,
    pub branch_id: Option<String>,
    pub customer_profile_id: Option<String>,
    pub driver_id: Option<String>,
    pub dept_vi: String,
    pub dept_ja: String,
    pub dept_en: String,
    pub ui_lang: String,
    pub face_id_enabled: bool,
    pub senior_ui_mode: bool,
    pub status: String,
}

#[derive(Serialize)]
pub struct LoginResponse {
    pub token: String,
    pub refresh_token: String,
    pub expires_in: i64,
    pub login_day_vn: String,
    pub daily_expires_at: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub biometric_token: Option<String>,
    pub account: AccountDto,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub driver_profile: Option<serde_json::Value>,
}

async fn create_refresh_token_record(
    pool: &sqlx::PgPool,
    account_id: &str,
    family_id: &str,
    expires_days: i64,
) -> Result<(String, String, String, String), ApiError> {
    let (raw_refresh, token_hash) = generate_refresh_token_pair();
    let rt_id = format!("RT-{}", Uuid::new_v4());
    let now = Utc::now();
    let login_day_vn = current_vietnam_day_iso(now);
    // Strict Daily Re-Login Boundary: refresh token family is valid for unlimited rotations
    // within the current Vietnam calendar day (expiring at 00:00:00+07:00 next day).
    let daily_ceiling = next_vietnam_midnight_utc(now);
    let max_window = now + Duration::days(expires_days.max(1));
    let expires_at = std::cmp::min(max_window, daily_ceiling).to_rfc3339();
    crate::db::query(
        "INSERT INTO refresh_tokens (id, account_id, token_hash, family_id, expires_at, login_day_vn)
         VALUES (?, ?, ?, ?, ?, ?)",
    )
    .bind(&rt_id)
    .bind(account_id)
    .bind(&token_hash)
    .bind(family_id)
    .bind(&expires_at)
    .bind(&login_day_vn)
    .execute(pool)
    .await?;
    Ok((raw_refresh, rt_id, login_day_vn, expires_at))
}

#[derive(Deserialize)]
pub struct WebLoginReq {
    pub login_id: String,
    pub password: String,
}

fn verify_account_password(pw: &str, pw_hash: &str) -> bool {
    if verify_password(pw, pw_hash) {
        return true;
    }
    // Compatibility for quick-fill demo chips ("Nori2026") while factory demo password ("Nori@2026") is still unchanged
    if pw == "Nori2026" && verify_password("Nori@2026", pw_hash) {
        return true;
    }
    false
}

/// SCR_WEB_001 — Strict Web Admin Login (Only R01 allowed via login_id)
async fn web_login(
    State(state): State<AppState>,
    Json(req): Json<WebLoginReq>,
) -> Result<Json<SuccessEnvelope<LoginResponse>>, ApiError> {
    if req.login_id.trim().is_empty() || req.password.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let rate_key = format!("web_login:{}", req.login_id.trim().to_uppercase());
    if !state
        .rate_limiter
        .check_and_increment(&rate_key, 10, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-AUTH-E01",
            "Too many failed login attempts. Please wait 60 seconds.",
        ));
    }

    let row = crate::db::query(
        "SELECT id, role, login_id, phone, email, password_hash, full_name, branch_id, customer_profile_id,
                COALESCE(dept_vi, '') AS dept_vi, COALESCE(dept_ja, '') AS dept_ja, COALESCE(dept_en, '') AS dept_en,
                ui_lang, face_id_enabled, COALESCE(senior_ui_mode, 0) AS senior_ui_mode, status
         FROM accounts
         WHERE role = 'R01' AND UPPER(login_id) = UPPER(?)",
    )
    .bind(req.login_id.trim())
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;

    let status: String = row.get("status");
    if status != "ACTIVE" {
        return Err(ApiError::unauthorized("MSG-AUTH-E01"));
    }

    let pw_hash: String = row.get("password_hash");
    if !verify_account_password(&req.password, &pw_hash) {
        return Err(ApiError::unauthorized("MSG-AUTH-E01"));
    }
    state.rate_limiter.clear(&rate_key);

    let id: String = row.get("id");
    let role: String = row.get("role");
    let ui_lang: String = row.get("ui_lang");
    let token = issue_access_jwt_with_fp(
        &state.jwt_secret,
        state.jwt_access_expires_minutes,
        &id,
        &role,
        &ui_lang,
        None,
        None,
        &pw_hash,
    )?;
    let family_id = format!("FAM-{}", Uuid::new_v4());
    let (refresh_token, _, login_day_vn, daily_expires_at) =
        create_refresh_token_record(&state.db, &id, &family_id, state.jwt_refresh_expires_days)
            .await?;
    let plain_phone = decrypt_phone(&row.get::<String, _>("phone"));

    Ok(api_ok(LoginResponse {
        token,
        refresh_token,
        expires_in: state.jwt_access_expires_minutes * 60,
        login_day_vn,
        daily_expires_at,
        biometric_token: None,
        account: AccountDto {
            id,
            role,
            login_id: row.get("login_id"),
            phone: plain_phone,
            email: row.get("email"),
            full_name: row.get("full_name"),
            branch_id: row.get("branch_id"),
            customer_profile_id: row.get("customer_profile_id"),
            driver_id: None,
            dept_vi: row.get("dept_vi"),
            dept_ja: row.get("dept_ja"),
            dept_en: row.get("dept_en"),
            ui_lang,
            face_id_enabled: row.get::<i64, _>("face_id_enabled") != 0,
            senior_ui_mode: row.get::<i64, _>("senior_ui_mode") != 0,
            status,
        },
        driver_profile: None,
    }))
}

#[derive(Deserialize)]
pub struct AppLoginReq {
    pub identifier: String, // phone or email
    pub password: Option<String>,
    #[serde(default)]
    pub use_face_id: bool,
    pub biometric_token: Option<String>,
}

/// SCR_CUS_001 — Strict Customer App Login (Only R03, R04, R05 allowed)
async fn customer_login(
    State(state): State<AppState>,
    Json(req): Json<AppLoginReq>,
) -> Result<Json<SuccessEnvelope<LoginResponse>>, ApiError> {
    let ident = req.identifier.trim();
    if ident.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let rate_key = format!("cus_login:{}", ident.to_lowercase());
    if !state
        .rate_limiter
        .check_and_increment(&rate_key, 10, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-AUTH-E01",
            "Too many failed login attempts. Please wait 60 seconds.",
        ));
    }

    let norm_phone = if ident.contains('@') {
        ident.to_string()
    } else {
        ident.chars().filter(|c| c.is_ascii_digit()).collect::<String>()
    };
    let login_phone_bidx = if ident.contains('@') {
        String::new()
    } else {
        phone_blind_index(&norm_phone)
    };

    let row = crate::db::query(
        "SELECT id, role, login_id, phone, email, password_hash, full_name, branch_id, customer_profile_id,
                COALESCE(dept_vi, '') AS dept_vi, COALESCE(dept_ja, '') AS dept_ja, COALESCE(dept_en, '') AS dept_en,
                ui_lang, face_id_enabled, COALESCE(senior_ui_mode, 0) AS senior_ui_mode, status
         FROM accounts
         WHERE role IN ('R03', 'R04', 'R05')
           AND ((? != '' AND phone_bidx = ?) OR phone = ? OR LOWER(email) = LOWER(?))",
    )
    .bind(&login_phone_bidx)
    .bind(&login_phone_bidx)
    .bind(&norm_phone)
    .bind(ident)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;

    let status: String = row.get("status");
    if status == "PENDING" {
        return Err(ApiError::forbidden("MSG-AUTH-E03"));
    }
    if status != "ACTIVE" {
        return Err(ApiError {
            status: axum::http::StatusCode::FORBIDDEN,
            code: "MSG-AUTH-E01",
            detail: Some("ACCOUNT_LOCKED".to_string()),
        });
    }

    let id: String = row.get("id");
    let pw_hash: String = row.get("password_hash");
    let face_enabled = row.get::<i64, _>("face_id_enabled") != 0;
    if req.use_face_id {
        let bio_tok = req
            .biometric_token
            .as_deref()
            .filter(|t| !t.is_empty())
            .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;
        let bio_claims = verify_jwt(&state.jwt_secret, bio_tok)
            .map_err(|_| ApiError::unauthorized("MSG-AUTH-E01"))?;
        let is_bio_token = match bio_claims.token_use.as_deref() {
            Some("biometric") => true,
            None => true,
            _ => false,
        };
        let expected_fp = password_fingerprint(&pw_hash);
        let fp_ok = match bio_claims.pwd_fp.as_deref() {
            Some(fp) => fp == expected_fp,
            None => true,
        };
        if !face_enabled || bio_claims.sub != id || !is_bio_token || !fp_ok {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    } else {
        let pw = req.password.as_deref().unwrap_or("");
        if !verify_account_password(pw, &pw_hash) {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    }
    state.rate_limiter.clear(&rate_key);

    let role: String = row.get("role");
    let ui_lang: String = row.get("ui_lang");
    let cprof: Option<String> = row.get("customer_profile_id");
    let token = issue_access_jwt_with_fp(
        &state.jwt_secret,
        state.jwt_access_expires_minutes,
        &id,
        &role,
        &ui_lang,
        cprof.clone(),
        None,
        &pw_hash,
    )?;
    let family_id = format!("FAM-{}", Uuid::new_v4());
    let (refresh_token, _, login_day_vn, daily_expires_at) =
        create_refresh_token_record(&state.db, &id, &family_id, state.jwt_refresh_expires_days)
            .await?;
    let biometric_token = if face_enabled {
        issue_biometric_jwt(
            &state.jwt_secret,
            24 * 30,
            &id,
            &role,
            &ui_lang,
            cprof.clone(),
            None,
            &pw_hash,
        )
        .ok()
    } else {
        None
    };
    let plain_phone = decrypt_phone(&row.get::<String, _>("phone"));

    Ok(api_ok(LoginResponse {
        token,
        refresh_token,
        expires_in: state.jwt_access_expires_minutes * 60,
        login_day_vn,
        daily_expires_at,
        biometric_token,
        account: AccountDto {
            id,
            role,
            login_id: row.get("login_id"),
            phone: plain_phone,
            email: row.get("email"),
            full_name: row.get("full_name"),
            branch_id: row.get("branch_id"),
            customer_profile_id: cprof,
            driver_id: None,
            dept_vi: row.get("dept_vi"),
            dept_ja: row.get("dept_ja"),
            dept_en: row.get("dept_en"),
            ui_lang,
            face_id_enabled: face_enabled,
            senior_ui_mode: row.get::<i64, _>("senior_ui_mode") != 0,
            status,
        },
        driver_profile: None,
    }))
}

/// SCR_DRV_001 — Strict Driver App Login (Only R02 allowed; no self-registration exists)
async fn driver_login(
    State(state): State<AppState>,
    Json(req): Json<AppLoginReq>,
) -> Result<Json<SuccessEnvelope<LoginResponse>>, ApiError> {
    let ident = req.identifier.trim();
    if ident.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let rate_key = format!("drv_login:{}", ident.to_lowercase());
    if !state
        .rate_limiter
        .check_and_increment(&rate_key, 10, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-AUTH-E01",
            "Too many failed login attempts. Please wait 60 seconds.",
        ));
    }

    let norm_phone = if ident.contains('@') {
        ident.to_string()
    } else {
        ident.chars().filter(|c| c.is_ascii_digit()).collect::<String>()
    };
    let login_phone_bidx = if ident.contains('@') {
        String::new()
    } else {
        phone_blind_index(&norm_phone)
    };

    let row = crate::db::query(
        "SELECT a.id, a.role, a.login_id, a.phone, a.email, a.password_hash, a.full_name,
                COALESCE(a.dept_vi, '') AS dept_vi, COALESCE(a.dept_ja, '') AS dept_ja, COALESCE(a.dept_en, '') AS dept_en,
                COALESCE(d.branch_id, a.branch_id) AS branch_id, a.ui_lang, a.face_id_enabled,
                COALESCE(a.senior_ui_mode, 0) AS senior_ui_mode, a.status,
                d.id AS driver_id, d.license_class, d.spoken_langs_csv,
                d.default_vehicle_id, d.today_vehicle_id, d.rating,
                COALESCE(d.exp_vi, '') AS exp_vi, COALESCE(d.exp_ja, '') AS exp_ja, COALESCE(d.exp_en, '') AS exp_en,
                COALESCE(br.code, 'HN') AS branch_code
         FROM accounts a
         JOIN driver_profiles d ON d.account_id = a.id
         LEFT JOIN branches br ON br.id = COALESCE(d.branch_id, a.branch_id)
         WHERE a.role = 'R02'
           AND ((? != '' AND a.phone_bidx = ?) OR a.phone = ? OR LOWER(a.email) = LOWER(?))",
    )
    .bind(&login_phone_bidx)
    .bind(&login_phone_bidx)
    .bind(&norm_phone)
    .bind(ident)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;

    let status: String = row.get("status");
    if status != "ACTIVE" {
        return Err(ApiError {
            status: axum::http::StatusCode::FORBIDDEN,
            code: "MSG-AUTH-E01",
            detail: Some("ACCOUNT_LOCKED".to_string()),
        });
    }

    let id: String = row.get("id");
    let pw_hash: String = row.get("password_hash");
    let face_enabled = row.get::<i64, _>("face_id_enabled") != 0;
    if req.use_face_id {
        let bio_tok = req
            .biometric_token
            .as_deref()
            .filter(|t| !t.is_empty())
            .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;
        let bio_claims = verify_jwt(&state.jwt_secret, bio_tok)
            .map_err(|_| ApiError::unauthorized("MSG-AUTH-E01"))?;
        let is_bio_token = match bio_claims.token_use.as_deref() {
            Some("biometric") => true,
            None => true,
            _ => false,
        };
        let expected_fp = password_fingerprint(&pw_hash);
        let fp_ok = match bio_claims.pwd_fp.as_deref() {
            Some(fp) => fp == expected_fp,
            None => true,
        };
        if !face_enabled || bio_claims.sub != id || !is_bio_token || !fp_ok {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    } else {
        let pw = req.password.as_deref().unwrap_or("");
        if !verify_account_password(pw, &pw_hash) {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    }
    state.rate_limiter.clear(&rate_key);

    let role: String = row.get("role");
    let ui_lang: String = row.get("ui_lang");
    let driver_id: String = row.get("driver_id");
    let token = issue_access_jwt_with_fp(
        &state.jwt_secret,
        state.jwt_access_expires_minutes,
        &id,
        &role,
        &ui_lang,
        None,
        Some(driver_id.clone()),
        &pw_hash,
    )?;
    let family_id = format!("FAM-{}", Uuid::new_v4());
    let (refresh_token, _, login_day_vn, daily_expires_at) =
        create_refresh_token_record(&state.db, &id, &family_id, state.jwt_refresh_expires_days)
            .await?;
    let biometric_token = if face_enabled {
        issue_biometric_jwt(
            &state.jwt_secret,
            24 * 30,
            &id,
            &role,
            &ui_lang,
            None,
            Some(driver_id.clone()),
            &pw_hash,
        )
        .ok()
    } else {
        None
    };

    let full_name: String = row.get("full_name");
    let phone = decrypt_phone(&row.get::<String, _>("phone"));
    let email: String = row.get("email");
    let branch_code: String = row.get("branch_code");
    let license_class: String = row.get("license_class");
    let langs: Vec<String> = row
        .get::<String, _>("spoken_langs_csv")
        .split(',')
        .map(|s| s.trim().to_uppercase())
        .filter(|s| !s.is_empty())
        .collect();
    let def_veh = row
        .get::<Option<String>, _>("default_vehicle_id")
        .unwrap_or_default();
    let today_veh = row
        .get::<Option<String>, _>("today_vehicle_id")
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| def_veh.clone());
    let rating_str = format!("{:.1}", row.get::<f64, _>("rating"));
    let drv_profile_json = serde_json::json!({
        "id": driver_id,
        "name": full_name,
        "license": license_class,
        "langs": if langs.is_empty() { vec!["VI".to_string()] } else { langs },
        "branch": branch_code,
        "phone": phone,
        "email": email,
        "rating": rating_str,
        "appLang": ui_lang,
        "faceIdEnabled": face_enabled,
        "defaultVeh": def_veh,
        "todayVeh": today_veh,
        "exp_vi": row.get::<String, _>("exp_vi"),
        "exp_ja": row.get::<String, _>("exp_ja"),
        "exp_en": row.get::<String, _>("exp_en"),
    });

    Ok(api_ok(LoginResponse {
        token,
        refresh_token,
        expires_in: state.jwt_access_expires_minutes * 60,
        login_day_vn,
        daily_expires_at,
        biometric_token,
        account: AccountDto {
            id,
            role,
            login_id: row.get("login_id"),
            phone,
            email,
            full_name,
            branch_id: row.get("branch_id"),
            customer_profile_id: None,
            driver_id: Some(driver_id),
            dept_vi: row.get("dept_vi"),
            dept_ja: row.get("dept_ja"),
            dept_en: row.get("dept_en"),
            ui_lang,
            face_id_enabled: face_enabled,
            senior_ui_mode: row.get::<i64, _>("senior_ui_mode") != 0,
            status,
        },
        driver_profile: Some(drv_profile_json),
    }))
}

#[derive(Deserialize)]
pub struct CustomerRegisterReq {
    pub register_type: String, // "INDIVIDUAL" (R05) or "CORPORATE" (R04)
    pub full_name: String,
    pub phone: String,
    pub email: String,
    pub password: String,
    pub confirm_password: String,
    pub company_code: Option<String>,
    pub department: Option<String>,
    pub ui_lang: Option<String>,
}

/// SCR_CUS_002 (Individual R05) & SCR_CUS_003 (Corporate Member R04 Pending R03 Approval)
async fn customer_register(
    State(state): State<AppState>,
    headers: HeaderMap,
    Json(req): Json<CustomerRegisterReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let client_ip = extract_client_ip(&headers);
    let reg_rate_key = format!("cus_reg:{}", client_ip);
    if !state
        .rate_limiter
        .check_and_increment(&reg_rate_key, 20, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-AUTH-E01",
            "Too many registration attempts. Please wait 60 seconds.",
        ));
    }

    if req.full_name.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    if req.password != req.confirm_password {
        return Err(ApiError::bad_request("MSG-COM-E02"));
    }
    validate_password_level1(&req.password)?;
    let phone = normalize_phone(&req.phone)?;
    let email = normalize_email(&req.email)?;
    ensure_account_unique(&state.db, None, &phone, &email, None).await?;

    let lang = match req.ui_lang.as_deref() {
        Some("ja") => "ja",
        Some("en") => "en",
        _ => "vi",
    };
    let pw_hash = hash_password(&req.password)?;
    let enc_phone = encrypt_phone(&phone)?;
    let p_bidx = phone_blind_index(&phone);
    let p_l4_bidx = phone_last4_blind_index(&phone);

    if req.register_type.eq_ignore_ascii_case("CORPORATE") {
        let acc_id = next_account_id_for_role(&state.db, "R04").await?;
        let comp_code = req
            .company_code
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?;

        let corp_id: String = crate::db::query_scalar(
            "SELECT id FROM customer_profiles WHERE profile_type = 'CORP' AND UPPER(code) = UPPER(?)",
        )
        .bind(comp_code)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::bad_request("MSG-AUTH-E02"))?;

        let dept = req.department.as_deref().unwrap_or("").trim();
        crate::db::query(
            "INSERT INTO accounts (id, role, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, customer_profile_id, dept_vi, dept_ja, dept_en, ui_lang, status)
             VALUES (?, 'R04', ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING')",
        )
        .bind(&acc_id)
        .bind(&enc_phone)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(&email)
        .bind(&pw_hash)
        .bind(req.full_name.trim())
        .bind(&corp_id)
        .bind(dept)
        .bind(dept)
        .bind(dept)
        .bind(lang)
        .execute(&state.db)
        .await?;

        let req_id =
            next_compact_entity_id(&state.db, "corporate_member_requests", "MBR-", 2).await?;
        let comp_upper = comp_code.trim().to_uppercase();
        crate::db::query(
            "INSERT INTO corporate_member_requests (id, customer_profile_id, account_id, company_code, full_name, phone, email, dept_vi, status)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'PENDING')",
        )
        .bind(&req_id)
        .bind(&corp_id)
        .bind(&acc_id)
        .bind(&comp_upper)
        .bind(req.full_name.trim())
        .bind(&enc_phone)
        .bind(&email)
        .bind(dept)
        .execute(&state.db)
        .await?;

        // Notify Corporate Manager (R03) on Customer App + Web Admin Notification Bell in realtime
        let mgr_ids: Vec<String> = crate::db::query_scalar(
            "SELECT id FROM accounts WHERE customer_profile_id = ? AND role = 'R03' AND status = 'ACTIVE'",
        )
        .bind(&corp_id)
        .fetch_all(&state.db)
        .await
        .unwrap_or_default();
        let now_iso = Utc::now().to_rfc3339();
        for mid in mgr_ids {
            let nid = format!("AN-{}", Uuid::new_v4());
            let title_vi = format!("👤 Yêu cầu duyệt tài khoản mới ({})", req.full_name.trim());
            let title_ja = format!("👤 新規社員アカウント承認待ち（{}）", req.full_name.trim());
            let title_en = format!("👤 New member signup awaiting approval ({})", req.full_name.trim());
            let body_txt = format!(
                "{} · {} · {}",
                comp_upper,
                if dept.is_empty() { "Nhân viên" } else { dept },
                phone
            );
            let _ = crate::db::query(
                "INSERT INTO app_notifications (
                    id, target_role, target_account_id, target_customer_profile_id,
                    notif_kind, severity, booking_id, booking_no,
                    title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, created_at
                 ) VALUES (?, 'CUSTOMER', ?, ?, 'CORP_APPROVAL_REQ', 'WARNING', '', ?, ?, ?, ?, ?, ?, ?, 0, ?)",
            )
            .bind(&nid)
            .bind(&mid)
            .bind(&corp_id)
            .bind(&req_id)
            .bind(&title_vi)
            .bind(&title_ja)
            .bind(&title_en)
            .bind(&body_txt)
            .bind(&body_txt)
            .bind(&body_txt)
            .bind(&now_iso)
            .execute(&state.db)
            .await;
            let _ = state.ws_tx.send(WsEvent::AppNotification {
                id: nid,
                target_role: "CUSTOMER".to_string(),
                target_account_id: Some(mid),
                target_customer_profile_id: Some(corp_id.clone()),
                target_driver_id: None,
                notif_kind: "CORP_APPROVAL_REQ".to_string(),
                severity: "WARNING".to_string(),
                booking_id: None,
                booking_no: req_id.clone(),
                title_vi,
                title_ja,
                title_en,
                body_vi: body_txt.clone(),
                body_ja: body_txt.clone(),
                body_en: body_txt,
                created_at: now_iso.clone(),
            });
        }

        let reg_note = format!("{} / {}", phone, email);
        let mail = send_and_log_email(
            &state.db,
            "EML_CORP_001",
            &email,
            lang,
            &req_id,
            &[
                ("full_name", req.full_name.trim()),
                ("company_code", &comp_upper),
                ("decision", "PENDING"),
                ("note", &reg_note),
            ],
        )
        .await?;

        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "memberRequests".to_string(),
        });
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "users".to_string(),
        });

        let web_ntf_id = format!("WN-{}", Uuid::new_v4());
        let web_ntf_title_vi = format!(
            "Tài khoản nhân viên mới chờ duyệt: {} ({})",
            req.full_name.trim(),
            comp_upper
        );
        let web_ntf_title_ja = format!(
            "新規社員アカウント承認待ち: {} ({})",
            req.full_name.trim(),
            comp_upper
        );
        let web_ntf_title_en = format!(
            "New employee account pending approval: {} ({})",
            req.full_name.trim(),
            comp_upper
        );
        let web_ntf_desc = format!(
            "{} · {} · SĐT {} · {}",
            comp_upper,
            if dept.is_empty() { "Nhân viên" } else { dept },
            phone,
            email
        );
        let _ = crate::db::query(
            "INSERT INTO web_notifications (
                id, notif_type, title_vi, title_ja, title_en,
                desc_vi, desc_ja, desc_en, target_route, ref_key, is_read
             ) VALUES (?, 'CORP_PENDING', ?, ?, ?, ?, ?, ?, '/customer-accounts?status=pending', ?, 0)
             ON CONFLICT (ref_key) DO UPDATE SET is_read = 0, title_vi = EXCLUDED.title_vi",
        )
        .bind(&web_ntf_id)
        .bind(&web_ntf_title_vi)
        .bind(&web_ntf_title_ja)
        .bind(&web_ntf_title_en)
        .bind(&web_ntf_desc)
        .bind(&web_ntf_desc)
        .bind(&web_ntf_desc)
        .bind(format!("CORP_REG:{}", acc_id))
        .execute(&state.db)
        .await;
        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "CORP_PENDING".to_string(),
            title_vi: web_ntf_title_vi,
        });

        Ok(api_ok_msg(
            "MSG-AUTH-S02",
            serde_json::json!({
                "account_id": acc_id,
                "member_request_id": req_id,
                "status": "PENDING",
                "email_sent": true,
                "email_delivery_status": mail.delivery_status,
                "recipient_email": email
            }),
        ))
    } else {
        let acc_id = next_account_id_for_role(&state.db, "R05").await?;
        let prof_id = next_compact_entity_id(&state.db, "customer_profiles", "CP-", 2).await?;
        let prof_code = next_individual_customer_code(&state.db).await?;
        crate::db::query(
            "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, phone_bidx, phone_last4_bidx, email)
             VALUES (?, 'INDIVIDUAL', ?, ?, ?, ?, NULLIF(?, ''), NULLIF(?, ''), ?)",
        )
        .bind(&prof_id)
        .bind(&prof_code)
        .bind(req.full_name.trim())
        .bind(req.full_name.trim())
        .bind(&enc_phone)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(&email)
        .execute(&state.db)
        .await?;

        crate::db::query(
            "INSERT INTO accounts (id, role, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, customer_profile_id, ui_lang, status)
             VALUES (?, 'R05', ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, 'ACTIVE')",
        )
        .bind(&acc_id)
        .bind(&enc_phone)
        .bind(&p_bidx)
        .bind(&p_l4_bidx)
        .bind(&email)
        .bind(&pw_hash)
        .bind(req.full_name.trim())
        .bind(&prof_id)
        .bind(lang)
        .execute(&state.db)
        .await?;

        let mail = send_and_log_email(
            &state.db,
            "EML_AUTH_002",
            &email,
            lang,
            &acc_id,
            &[
                ("full_name", req.full_name.trim()),
                ("phone", &phone),
                ("email", &email),
            ],
        )
        .await?;

        Ok(api_ok_msg(
            "MSG-AUTH-S01",
            serde_json::json!({
                "account_id": acc_id,
                "customer_profile_id": prof_id,
                "status": "ACTIVE",
                "email_sent": true,
                "email_delivery_status": mail.delivery_status,
                "recipient_email": email
            }),
        ))
    }
}

#[derive(Deserialize)]
pub struct OtpRequestPayload {
    pub email: String,
    pub purpose: Option<String>, // "RESET_PW" or "CHANGE_PW"
    pub ui_lang: Option<String>,
    pub app_scope: Option<String>, // Optional: "DRIVER" (R02) or "CUSTOMER" (R03/R04/R05)
}

/// BR-AUTH-01 Commercial Email OTP Policy:
/// 6 digits, 5-min TTL, 60s cooldown, invalidates previous active OTPs, dispatches single-lang EML_AUTH_001
async fn request_otp(
    State(state): State<AppState>,
    Json(req): Json<OtpRequestPayload>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let email = normalize_email(&req.email)?;
    let otp_rate_key = format!("otp_req:{}", email);
    if !state
        .rate_limiter
        .check_and_increment(&otp_rate_key, 8, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-AUTH-E04",
            "Too many OTP requests. Please wait 60 seconds.",
        ));
    }

    let purpose = match req.purpose.as_deref() {
        Some("CHANGE_PW") => "CHANGE_PW",
        _ => "RESET_PW",
    };

    let acc = crate::db::query(
        "SELECT id, role, status, full_name, ui_lang FROM accounts WHERE LOWER(email) = LOWER(?)",
    )
    .bind(&email)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::bad_request("MSG-AUTH-E01"))?;

    let acc_role: String = acc.get("role");
    let acc_status: String = acc.get("status");
    if let Some(scope) = req.app_scope.as_deref().map(|s| s.trim().to_uppercase()) {
        if scope == "DRIVER" && acc_role != "R02" {
            return Err(ApiError::bad_request_detail(
                "MSG-AUTH-E01",
                "DRIVER_EMAIL_NOT_FOUND",
            ));
        }
        if scope == "CUSTOMER" && !matches!(acc_role.as_str(), "R03" | "R04" | "R05") {
            return Err(ApiError::bad_request_detail(
                "MSG-AUTH-E01",
                "CUSTOMER_EMAIL_NOT_FOUND",
            ));
        }
    }
    if acc_status == "PENDING" {
        return Err(ApiError::forbidden("MSG-AUTH-E03"));
    }
    if acc_status != "ACTIVE" {
        return Err(ApiError {
            status: axum::http::StatusCode::FORBIDDEN,
            code: "MSG-AUTH-E01",
            detail: Some("ACCOUNT_LOCKED".to_string()),
        });
    }

    let now = Utc::now();
    // Enforce 60s cooldown if an active OTP was just issued
    let recent_cooldown: Option<String> = crate::db::query_scalar(
        "SELECT cooldown_until FROM otp_verifications
         WHERE LOWER(email) = LOWER(?) AND purpose = ? AND is_invalidated = 0 AND consumed_at IS NULL
         ORDER BY created_at DESC LIMIT 1",
    )
    .bind(&email)
    .bind(purpose)
    .fetch_optional(&state.db)
    .await?;

    if let Some(cd_str) = recent_cooldown {
        if let Ok(cd_dt) = chrono::DateTime::parse_from_rfc3339(&cd_str) {
            if now < cd_dt.with_timezone(&Utc) {
                return Err(ApiError::bad_request_detail(
                    "MSG-AUTH-E04",
                    "OTP resend cooldown (60s) active",
                ));
            }
        }
    }

    // Invalidate all previous unconsumed OTPs for this email & purpose
    crate::db::query(
        "UPDATE otp_verifications SET is_invalidated = 1
         WHERE LOWER(email) = LOWER(?) AND purpose = ? AND consumed_at IS NULL",
    )
    .bind(&email)
    .bind(purpose)
    .execute(&state.db)
    .await?;

    let expire_mins: i64 = crate::db::query_scalar::<_, String>(
        "SELECT config_value FROM system_configs WHERE config_key = 'otp_expire_minutes'",
    )
    .fetch_optional(&state.db)
    .await?
    .and_then(|v| v.parse().ok())
    .unwrap_or(5);

    let cooldown_secs: i64 = crate::db::query_scalar::<_, String>(
        "SELECT config_value FROM system_configs WHERE config_key = 'otp_cooldown_seconds'",
    )
    .fetch_optional(&state.db)
    .await?
    .and_then(|v| v.parse().ok())
    .unwrap_or(60);

    let otp_num: u32 = rand::thread_rng().gen_range(100_000..1_000_000);
    let otp_code = format!("{:06}", otp_num);
    let otp_code_hashed = hash_otp_code(&otp_code);
    let otp_id = format!("OTP-{}", Uuid::new_v4());
    let expires_at = (now + Duration::minutes(expire_mins)).to_rfc3339();
    let cooldown_until = (now + Duration::seconds(cooldown_secs)).to_rfc3339();

    crate::db::query(
        "INSERT INTO otp_verifications (id, email, purpose, otp_code, attempt_count, is_invalidated, expires_at, cooldown_until)
         VALUES (?, ?, ?, ?, 0, 0, ?, ?)",
    )
    .bind(&otp_id)
    .bind(&email)
    .bind(purpose)
    .bind(&otp_code_hashed)
    .bind(&expires_at)
    .bind(&cooldown_until)
    .execute(&state.db)
    .await?;

    let acc_id: String = acc.get("id");
    let full_name: String = acc.get("full_name");
    let acc_lang: String = acc.get("ui_lang");
    let email_lang = req.ui_lang.as_deref().unwrap_or(&acc_lang);
    let exp_str = expire_mins.to_string();

    send_and_log_email(
        &state.db,
        "EML_AUTH_001",
        &email,
        email_lang,
        &acc_id,
        &[
            ("full_name", &full_name),
            ("otp_code", &otp_code),
            ("expire_minutes", &exp_str),
        ],
    )
    .await?;

    // Security: NEVER expose plaintext OTP in production HTTP responses even if SMTP is disabled or hits quota!
    // Only expose `dev_otp_preview` / `otp_preview` in isolated integration test schemas or when NORI_EXPOSE_DEV_OTP=true.
    let expose_dev_otp = state.is_test_schema
        || std::env::var("NORI_EXPOSE_DEV_OTP")
            .map(|v| v.eq_ignore_ascii_case("true") || v == "1")
            .unwrap_or(false);
    let preview_val = if expose_dev_otp {
        serde_json::Value::String(otp_code)
    } else {
        serde_json::Value::Null
    };

    Ok(api_ok_msg(
        "MSG-AUTH-S03",
        serde_json::json!({
            "email": email,
            "expires_in_minutes": expire_mins,
            "cooldown_seconds": cooldown_secs,
            "dev_otp_preview": preview_val,
            "otp_preview": preview_val
        }),
    ))
}

#[derive(Deserialize)]
pub struct ResetPasswordReq {
    pub email: String,
    pub otp_code: String,
    pub new_password: String,
    pub confirm_password: String,
    pub purpose: Option<String>,
}

/// Verifies OTP (5-min expiry + auto-invalidation after 5 failed attempts) & updates password
async fn reset_password_with_otp(
    State(state): State<AppState>,
    headers: HeaderMap,
    Json(req): Json<ResetPasswordReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let email = normalize_email(&req.email)?;
    let client_ip = extract_client_ip(&headers);
    let reset_email_key = format!("pw_reset_email:{}", email);
    let reset_ip_key = format!("pw_reset_ip:{}", client_ip);
    if !state
        .rate_limiter
        .check_and_increment(&reset_email_key, 15, std::time::Duration::from_secs(60))
        || !state
            .rate_limiter
            .check_and_increment(&reset_ip_key, 30, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-AUTH-E04",
            "Too many password reset attempts. Please wait 60 seconds.",
        ));
    }

    if req.new_password != req.confirm_password {
        return Err(ApiError::bad_request("MSG-COM-E02"));
    }
    validate_password_level1(&req.new_password)?;

    let purpose = match req.purpose.as_deref() {
        Some("CHANGE_PW") => "CHANGE_PW",
        _ => "RESET_PW",
    };

    let otp_opt = crate::db::query(
        "SELECT id, otp_code, attempt_count, is_invalidated, expires_at
         FROM otp_verifications
         WHERE LOWER(email) = LOWER(?) AND purpose = ? AND consumed_at IS NULL
         ORDER BY created_at DESC LIMIT 1",
    )
    .bind(&email)
    .bind(purpose)
    .fetch_optional(&state.db)
    .await?;

    let now_str = Utc::now().to_rfc3339();
    let Some(otp_row) = otp_opt else {
        return Err(ApiError::bad_request("MSG-AUTH-E04"));
    };

    let otp_id: String = otp_row.get("id");
    let is_inv: i64 = otp_row.get("is_invalidated");
    let attempts: i64 = otp_row.get("attempt_count");
    let expires_at_str: String = otp_row.get("expires_at");
    let expected_code: String = otp_row.get("otp_code");

    if is_inv != 0 || attempts >= 5 {
        return Err(ApiError::bad_request("MSG-AUTH-E04"));
    }

    if let Ok(exp_dt) = chrono::DateTime::parse_from_rfc3339(&expires_at_str) {
        if Utc::now() > exp_dt.with_timezone(&Utc) {
            crate::db::query("UPDATE otp_verifications SET is_invalidated = 1 WHERE id = ?")
                .bind(&otp_id)
                .execute(&state.db)
                .await?;
            return Err(ApiError::bad_request("MSG-AUTH-E04"));
        }
    }

    if !verify_otp_code(req.otp_code.trim(), &expected_code) {
        crate::db::query(
            "UPDATE otp_verifications
             SET attempt_count = attempt_count + 1,
                 is_invalidated = CASE WHEN attempt_count + 1 >= 5 THEN 1 ELSE is_invalidated END
             WHERE id = ?",
        )
        .bind(&otp_id)
        .execute(&state.db)
        .await?;
        return Err(ApiError::bad_request("MSG-AUTH-E04"));
    }

    let consumed = crate::db::query(
        "UPDATE otp_verifications
         SET consumed_at = ?
         WHERE id = ? AND consumed_at IS NULL AND is_invalidated = 0 AND attempt_count < 5",
    )
    .bind(&now_str)
    .bind(&otp_id)
    .execute(&state.db)
    .await?
    .rows_affected();
    if consumed == 0 {
        return Err(ApiError::bad_request("MSG-AUTH-E04"));
    }

    let new_hash = hash_password(&req.new_password)?;
    crate::db::query("UPDATE accounts SET password_hash = ?, updated_at = ? WHERE LOWER(email) = LOWER(?)")
        .bind(&new_hash)
        .bind(&now_str)
        .bind(&email)
        .execute(&state.db)
        .await?;

    // Security: immediately revoke all active refresh tokens across devices upon password reset/change
    crate::db::query(
        "UPDATE refresh_tokens
         SET revoked_at = ?
         WHERE account_id IN (SELECT id FROM accounts WHERE LOWER(email) = LOWER(?))
           AND revoked_at IS NULL",
    )
    .bind(&now_str)
    .bind(&email)
    .execute(&state.db)
    .await?;

    let msg_code = if purpose == "CHANGE_PW" {
        "MSG-AUTH-S05"
    } else {
        "MSG-AUTH-S04"
    };

    if purpose == "CHANGE_PW" {
        if let Some(acc_row) = crate::db::query(
            "SELECT a.id, a.role, a.ui_lang, a.customer_profile_id, a.status, d.id AS driver_id
             FROM accounts a
             LEFT JOIN driver_profiles d ON d.account_id = a.id
             WHERE LOWER(a.email) = LOWER(?)",
        )
        .bind(&email)
        .fetch_optional(&state.db)
        .await?
        {
            let status: String = acc_row.get("status");
            if status == "ACTIVE" {
                let acc_id: String = acc_row.get("id");
                let role: String = acc_row.get("role");
                let ui_lang: String = acc_row.get("ui_lang");
                let cprof: Option<String> = acc_row.get("customer_profile_id");
                let drv_id: Option<String> = acc_row.get("driver_id");
                let fresh_tok = issue_access_jwt_with_fp(
                    &state.jwt_secret,
                    state.jwt_access_expires_minutes,
                    &acc_id,
                    &role,
                    &ui_lang,
                    cprof,
                    drv_id,
                    &new_hash,
                )?;
                let fam = format!("FAM-{}", Uuid::new_v4());
                let (fresh_rt, _, login_day_vn, daily_expires_at) = create_refresh_token_record(
                    &state.db,
                    &acc_id,
                    &fam,
                    state.jwt_refresh_expires_days,
                )
                .await?;
                return Ok(api_ok_msg(
                    msg_code,
                    serde_json::json!({
                        "email": email,
                        "token": fresh_tok,
                        "refresh_token": fresh_rt,
                        "expires_in": state.jwt_access_expires_minutes * 60,
                        "login_day_vn": login_day_vn,
                        "daily_expires_at": daily_expires_at
                    }),
                ));
            }
        }
    }

    Ok(api_ok_msg(msg_code, serde_json::json!({ "email": email })))
}

#[derive(Deserialize)]
pub struct RefreshTokenReq {
    pub refresh_token: String,
}

/// OAuth 2.0 / RFC 9700 Rotating Refresh Token Exchange:
/// - Verifies SHA-256 hash of opaque `rt_<64 hex>` refresh token
/// - Detects replay of an already-rotated token and immediately revokes the entire `family_id`
/// - Verifies account is still `ACTIVE` in PostgreSQL
/// - Atomically rotates to a fresh `refresh_token` and issues a short-lived Access JWT
async fn refresh_access_token(
    State(state): State<AppState>,
    Json(req): Json<RefreshTokenReq>,
) -> Result<Json<SuccessEnvelope<LoginResponse>>, ApiError> {
    let raw = req.refresh_token.trim();
    if raw.is_empty() || !raw.starts_with("rt_") || raw.len() < 32 {
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    }

    let token_hash = hash_refresh_token(raw);
    let rate_key = format!("refresh:{}", &token_hash[..16]);
    if !state
        .rate_limiter
        .check_and_increment(&rate_key, 30, std::time::Duration::from_secs(60))
    {
        return Err(ApiError::too_many_requests(
            "MSG-AUTH-E99",
            "Too many token refresh attempts. Please wait 60 seconds.",
        ));
    }

    let rt_row = crate::db::query(
        "SELECT id, account_id, family_id, expires_at, revoked_at, replaced_by_id,
                COALESCE(login_day_vn, '') AS login_day_vn, COALESCE(created_at, '') AS created_at
         FROM refresh_tokens
         WHERE token_hash = ?",
    )
    .bind(&token_hash)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

    let rt_id: String = rt_row.get("id");
    let account_id: String = rt_row.get("account_id");
    let family_id: String = rt_row.get("family_id");
    let expires_at_str: String = rt_row.get("expires_at");
    let revoked_at: Option<String> = rt_row.get("revoked_at");
    let replaced_by_id: Option<String> = rt_row.get("replaced_by_id");
    let stored_login_day_vn: String = rt_row.get("login_day_vn");
    let created_at_str: String = rt_row.get("created_at");

    let now = Utc::now();
    let now_str = now.to_rfc3339();
    let today_vn = current_vietnam_day_iso(now);
    let daily_ceiling = next_vietnam_midnight_utc(now);

    if revoked_at.is_some() || replaced_by_id.is_some() {
        crate::db::query(
            "UPDATE refresh_tokens
             SET revoked_at = ?
             WHERE family_id = ? AND revoked_at IS NULL",
        )
        .bind(&now_str)
        .bind(&family_id)
        .execute(&state.db)
        .await?;
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    }

    let parsed_exp_utc = chrono::DateTime::parse_from_rfc3339(&expires_at_str)
        .ok()
        .map(|dt| dt.with_timezone(&Utc));
    let resolved_token_day = if !stored_login_day_vn.trim().is_empty() {
        Some(stored_login_day_vn.trim().to_string())
    } else {
        parse_utc_timestamp_flexible(&created_at_str).map(current_vietnam_day_iso)
    };
    let is_cross_day = resolved_token_day
        .as_deref()
        .map(|day| day != today_vn)
        .unwrap_or(false);

    let Some(exp_utc) = parsed_exp_utc else {
        crate::db::query(
            "UPDATE refresh_tokens SET revoked_at = ? WHERE family_id = ? AND revoked_at IS NULL",
        )
        .bind(&now_str)
        .bind(&family_id)
        .execute(&state.db)
        .await?;
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    };

    if now >= exp_utc || is_cross_day {
        crate::db::query(
            "UPDATE refresh_tokens SET revoked_at = ? WHERE family_id = ? AND revoked_at IS NULL",
        )
        .bind(&now_str)
        .bind(&family_id)
        .execute(&state.db)
        .await?;
        return Err(ApiError {
            status: axum::http::StatusCode::UNAUTHORIZED,
            code: "MSG-AUTH-E99",
            detail: Some("DAILY_RELOGIN_REQUIRED".to_string()),
        });
    }

    let acc_row = crate::db::query(
        "SELECT a.id, a.role, a.login_id, a.phone, a.email, a.password_hash, a.full_name, a.branch_id,
                COALESCE(a.dept_vi, '') AS dept_vi, COALESCE(a.dept_ja, '') AS dept_ja, COALESCE(a.dept_en, '') AS dept_en,
                a.customer_profile_id, a.ui_lang, a.face_id_enabled,
                COALESCE(a.senior_ui_mode, 0) AS senior_ui_mode, a.status, d.id AS driver_id
         FROM accounts a
         LEFT JOIN driver_profiles d ON d.account_id = a.id
         WHERE a.id = ?",
    )
    .bind(&account_id)
    .fetch_optional(&state.db)
    .await?;

    let Some(row) = acc_row else {
        crate::db::query(
            "UPDATE refresh_tokens SET revoked_at = ? WHERE family_id = ? AND revoked_at IS NULL",
        )
        .bind(&now_str)
        .bind(&family_id)
        .execute(&state.db)
        .await?;
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    };

    let status: String = row.get("status");
    if status != "ACTIVE" {
        crate::db::query(
            "UPDATE refresh_tokens SET revoked_at = ? WHERE family_id = ? AND revoked_at IS NULL",
        )
        .bind(&now_str)
        .bind(&family_id)
        .execute(&state.db)
        .await?;
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    }

    let (new_raw_refresh, new_hash) = generate_refresh_token_pair();
    let new_rt_id = format!("RT-{}", Uuid::new_v4());
    // Preserve the session family's daily midnight ceiling (never push past 00:00:00+07:00)
    let inherited_expires_at = std::cmp::min(exp_utc, daily_ceiling).to_rfc3339();

    let claimed = crate::db::query(
        "UPDATE refresh_tokens
         SET revoked_at = ?, replaced_by_id = ?
         WHERE id = ? AND revoked_at IS NULL",
    )
    .bind(&now_str)
    .bind(&new_rt_id)
    .bind(&rt_id)
    .execute(&state.db)
    .await?
    .rows_affected();

    if claimed == 0 {
        crate::db::query(
            "UPDATE refresh_tokens SET revoked_at = ? WHERE family_id = ? AND revoked_at IS NULL",
        )
        .bind(&now_str)
        .bind(&family_id)
        .execute(&state.db)
        .await?;
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    }

    crate::db::query(
        "INSERT INTO refresh_tokens (id, account_id, token_hash, family_id, expires_at, login_day_vn)
         VALUES (?, ?, ?, ?, ?, ?)",
    )
    .bind(&new_rt_id)
    .bind(&account_id)
    .bind(&new_hash)
    .bind(&family_id)
    .bind(&inherited_expires_at)
    .bind(&today_vn)
    .execute(&state.db)
    .await?;

    let role: String = row.get("role");
    let ui_lang: String = row.get("ui_lang");
    let pw_hash: String = row.get("password_hash");
    let customer_profile_id: Option<String> = row.get("customer_profile_id");
    let driver_id: Option<String> = row.get("driver_id");

    let token = issue_access_jwt_with_fp(
        &state.jwt_secret,
        state.jwt_access_expires_minutes,
        &account_id,
        &role,
        &ui_lang,
        customer_profile_id.clone(),
        driver_id.clone(),
        &pw_hash,
    )?;

    let plain_phone = decrypt_phone(&row.get::<String, _>("phone"));

    Ok(api_ok(LoginResponse {
        token,
        refresh_token: new_raw_refresh,
        expires_in: state.jwt_access_expires_minutes * 60,
        login_day_vn: today_vn,
        daily_expires_at: inherited_expires_at,
        biometric_token: None,
        account: AccountDto {
            id: row.get("id"),
            role,
            login_id: row.get("login_id"),
            phone: plain_phone,
            email: row.get("email"),
            full_name: row.get("full_name"),
            branch_id: row.get("branch_id"),
            customer_profile_id,
            driver_id,
            dept_vi: row.get("dept_vi"),
            dept_ja: row.get("dept_ja"),
            dept_en: row.get("dept_en"),
            ui_lang,
            face_id_enabled: row.get::<i64, _>("face_id_enabled") != 0,
            senior_ui_mode: row.get::<i64, _>("senior_ui_mode") != 0,
            status,
        },
        driver_profile: None,
    }))
}

#[derive(Deserialize, Default)]
pub struct LogoutReq {
    pub refresh_token: Option<String>,
    #[serde(default)]
    pub all_devices: bool,
}

async fn logout_session(
    State(state): State<AppState>,
    headers: HeaderMap,
    body: Option<Json<LogoutReq>>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let req = body.map(|Json(b)| b).unwrap_or_default();
    let now_str = Utc::now().to_rfc3339();
    let mut revoked_sessions: u64 = 0;

    if let Some(raw) = req
        .refresh_token
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        let token_hash = hash_refresh_token(raw);
        if let Some(rt_row) = crate::db::query(
            "SELECT account_id, family_id FROM refresh_tokens WHERE token_hash = ?",
        )
        .bind(&token_hash)
        .fetch_optional(&state.db)
        .await?
        {
            let account_id: String = rt_row.get("account_id");
            let family_id: String = rt_row.get("family_id");
            if req.all_devices {
                revoked_sessions += crate::db::query(
                    "UPDATE refresh_tokens SET revoked_at = ? WHERE account_id = ? AND revoked_at IS NULL",
                )
                .bind(&now_str)
                .bind(&account_id)
                .execute(&state.db)
                .await?
                .rows_affected();
            } else {
                revoked_sessions += crate::db::query(
                    "UPDATE refresh_tokens SET revoked_at = ? WHERE family_id = ? AND revoked_at IS NULL",
                )
                .bind(&now_str)
                .bind(&family_id)
                .execute(&state.db)
                .await?
                .rows_affected();
            }
        }
    }

    if req.all_devices {
        if let Some(bearer) = headers
            .get(AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .and_then(|s| s.strip_prefix("Bearer "))
        {
            if let Ok(claims) = verify_active_jwt(&state.db, &state.jwt_secret, bearer).await {
                revoked_sessions += crate::db::query(
                    "UPDATE refresh_tokens SET revoked_at = ? WHERE account_id = ? AND revoked_at IS NULL",
                )
                .bind(&now_str)
                .bind(&claims.sub)
                .execute(&state.db)
                .await?
                .rows_affected();
            }
        }
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "logged_out": true,
            "revoked_sessions": revoked_sessions,
        }),
    ))
}

async fn get_me(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
) -> Result<Json<SuccessEnvelope<AccountDto>>, ApiError> {
    let row = crate::db::query(
        "SELECT a.id, a.role, a.login_id, a.phone, a.email, a.full_name, a.branch_id,
                COALESCE(a.dept_vi, '') AS dept_vi, COALESCE(a.dept_ja, '') AS dept_ja, COALESCE(a.dept_en, '') AS dept_en,
                a.customer_profile_id, a.ui_lang, a.face_id_enabled,
                COALESCE(a.senior_ui_mode, 0) AS senior_ui_mode, a.status, d.id AS driver_id
         FROM accounts a
         LEFT JOIN driver_profiles d ON d.account_id = a.id
         WHERE a.id = ?",
    )
    .bind(&claims.sub)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

    let plain_phone = decrypt_phone(&row.get::<String, _>("phone"));

    Ok(api_ok(AccountDto {
        id: row.get("id"),
        role: row.get("role"),
        login_id: row.get("login_id"),
        phone: plain_phone,
        email: row.get("email"),
        full_name: row.get("full_name"),
        branch_id: row.get("branch_id"),
        customer_profile_id: row.get("customer_profile_id"),
        driver_id: row.get("driver_id"),
        dept_vi: row.get("dept_vi"),
        dept_ja: row.get("dept_ja"),
        dept_en: row.get("dept_en"),
        ui_lang: row.get("ui_lang"),
        face_id_enabled: row.get::<i64, _>("face_id_enabled") != 0,
        senior_ui_mode: row.get::<i64, _>("senior_ui_mode") != 0,
        status: row.get("status"),
    }))
}

#[derive(Deserialize)]
pub struct UpdateSettingsReq {
    pub ui_lang: Option<String>,
    pub face_id_enabled: Option<bool>,
    pub senior_ui_mode: Option<bool>,
    pub email: Option<String>,
}

async fn update_settings(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
    Json(req): Json<UpdateSettingsReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if let Some(ref raw_email) = req.email {
        if !raw_email.trim().is_empty() {
            let email = normalize_email(raw_email)?;
            let cur_phone: String = crate::db::query_scalar("SELECT phone FROM accounts WHERE id = ?")
                .bind(&claims.sub)
                .fetch_optional(&state.db)
                .await?
                .map(|p: String| decrypt_phone(&p))
                .unwrap_or_default();
            ensure_account_unique(&state.db, None, &cur_phone, &email, Some(&claims.sub)).await?;
            crate::db::query("UPDATE accounts SET email = ? WHERE id = ?")
                .bind(&email)
                .bind(&claims.sub)
                .execute(&state.db)
                .await?;
        }
    }
    if let Some(ref lang) = req.ui_lang {
        let norm = match lang.as_str() {
            "ja" => "ja",
            "en" => "en",
            _ => "vi",
        };
        crate::db::query("UPDATE accounts SET ui_lang = ? WHERE id = ?")
            .bind(norm)
            .bind(&claims.sub)
            .execute(&state.db)
            .await?;
    }
    let mut enrolled_biometric_token: Option<String> = None;
    if let Some(face) = req.face_id_enabled {
        crate::db::query("UPDATE accounts SET face_id_enabled = ? WHERE id = ?")
            .bind(if face { 1 } else { 0 })
            .bind(&claims.sub)
            .execute(&state.db)
            .await?;
        if face {
            let cur_pw_hash: String =
                crate::db::query_scalar("SELECT password_hash FROM accounts WHERE id = ?")
                    .bind(&claims.sub)
                    .fetch_optional(&state.db)
                    .await?
                    .unwrap_or_default();
            enrolled_biometric_token = issue_biometric_jwt(
                &state.jwt_secret,
                24 * 30,
                &claims.sub,
                &claims.role,
                &claims.ui_lang,
                claims.customer_profile_id.clone(),
                claims.driver_id.clone(),
                &cur_pw_hash,
            )
            .ok();
        }
    }
    if let Some(senior) = req.senior_ui_mode {
        crate::db::query("UPDATE accounts SET senior_ui_mode = ? WHERE id = ?")
            .bind(if senior { 1 } else { 0 })
            .bind(&claims.sub)
            .execute(&state.db)
            .await?;
    }
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "account_id": claims.sub,
            "biometric_token": enrolled_biometric_token,
            "senior_ui_mode": req.senior_ui_mode,
        }),
    ))
}
