use axum::{
    extract::State,
    routing::{get, patch, post},
    Json, Router,
};
use chrono::{Duration, Utc};
use rand::Rng;
use serde::{Deserialize, Serialize};
use sqlx::Row;
use uuid::Uuid;

use crate::{
    auth_guard::{issue_jwt, verify_jwt, AuthUser},
    domain::{
        email_templates::{load_smtp_settings, send_and_log_email},
        validation::{
            ensure_account_unique, hash_password, normalize_email, normalize_phone,
            validate_password_level1, verify_password,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::AppState,
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/auth/web/login", post(web_login))
        .route("/auth/customer/login", post(customer_login))
        .route("/auth/customer/register", post(customer_register))
        .route("/auth/driver/login", post(driver_login))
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
    pub status: String,
}

#[derive(Serialize)]
pub struct LoginResponse {
    pub token: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub biometric_token: Option<String>,
    pub account: AccountDto,
}

fn constant_time_eq_otp(a: &str, b: &str) -> bool {
    let ab = a.as_bytes();
    let bb = b.as_bytes();
    if ab.len() != bb.len() {
        return false;
    }
    let mut diff = 0u8;
    for (x, y) in ab.iter().zip(bb.iter()) {
        diff |= x ^ y;
    }
    diff == 0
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
                ui_lang, face_id_enabled, status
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
    let token = issue_jwt(
        &state.jwt_secret,
        state.jwt_expires_hours,
        &id,
        &role,
        &ui_lang,
        None,
        None,
    )?;

    Ok(api_ok(LoginResponse {
        token,
        biometric_token: None,
        account: AccountDto {
            id,
            role,
            login_id: row.get("login_id"),
            phone: row.get("phone"),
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
            status,
        },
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

    let row = crate::db::query(
        "SELECT id, role, login_id, phone, email, password_hash, full_name, branch_id, customer_profile_id,
                COALESCE(dept_vi, '') AS dept_vi, COALESCE(dept_ja, '') AS dept_ja, COALESCE(dept_en, '') AS dept_en,
                ui_lang, face_id_enabled, status
         FROM accounts
         WHERE role IN ('R03', 'R04', 'R05')
           AND (phone = ? OR LOWER(email) = LOWER(?))",
    )
    .bind(ident)
    .bind(ident)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;

    let status: String = row.get("status");
    if status == "PENDING" {
        return Err(ApiError::forbidden("MSG-AUTH-E03"));
    }
    if status != "ACTIVE" {
        return Err(ApiError::unauthorized("MSG-AUTH-E01"));
    }

    let id: String = row.get("id");
    let face_enabled = row.get::<i64, _>("face_id_enabled") != 0;
    if req.use_face_id {
        let bio_tok = req
            .biometric_token
            .as_deref()
            .filter(|t| !t.is_empty())
            .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;
        let bio_claims = verify_jwt(&state.jwt_secret, bio_tok)
            .map_err(|_| ApiError::unauthorized("MSG-AUTH-E01"))?;
        if !face_enabled || bio_claims.sub != id {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    } else {
        let pw = req.password.as_deref().unwrap_or("");
        let pw_hash: String = row.get("password_hash");
        if !verify_account_password(pw, &pw_hash) {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    }
    state.rate_limiter.clear(&rate_key);

    let role: String = row.get("role");
    let ui_lang: String = row.get("ui_lang");
    let cprof: Option<String> = row.get("customer_profile_id");
    let token = issue_jwt(
        &state.jwt_secret,
        state.jwt_expires_hours,
        &id,
        &role,
        &ui_lang,
        cprof.clone(),
        None,
    )?;
    let biometric_token = if face_enabled {
        issue_jwt(
            &state.jwt_secret,
            24 * 30,
            &id,
            &role,
            &ui_lang,
            cprof.clone(),
            None,
        )
        .ok()
    } else {
        None
    };

    Ok(api_ok(LoginResponse {
        token,
        biometric_token,
        account: AccountDto {
            id,
            role,
            login_id: row.get("login_id"),
            phone: row.get("phone"),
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
            status,
        },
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

    let row = crate::db::query(
        "SELECT a.id, a.role, a.login_id, a.phone, a.email, a.password_hash, a.full_name,
                COALESCE(a.dept_vi, '') AS dept_vi, COALESCE(a.dept_ja, '') AS dept_ja, COALESCE(a.dept_en, '') AS dept_en,
                a.branch_id, a.ui_lang, a.face_id_enabled, a.status, d.id AS driver_id
         FROM accounts a
         JOIN driver_profiles d ON d.account_id = a.id
         WHERE a.role = 'R02'
           AND (a.phone = ? OR LOWER(a.email) = LOWER(?))",
    )
    .bind(ident)
    .bind(ident)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;

    let status: String = row.get("status");
    if status != "ACTIVE" {
        return Err(ApiError::unauthorized("MSG-AUTH-E01"));
    }

    let id: String = row.get("id");
    let face_enabled = row.get::<i64, _>("face_id_enabled") != 0;
    if req.use_face_id {
        let bio_tok = req
            .biometric_token
            .as_deref()
            .filter(|t| !t.is_empty())
            .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E01"))?;
        let bio_claims = verify_jwt(&state.jwt_secret, bio_tok)
            .map_err(|_| ApiError::unauthorized("MSG-AUTH-E01"))?;
        if !face_enabled || bio_claims.sub != id {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    } else {
        let pw = req.password.as_deref().unwrap_or("");
        let pw_hash: String = row.get("password_hash");
        if !verify_account_password(pw, &pw_hash) {
            return Err(ApiError::unauthorized("MSG-AUTH-E01"));
        }
    }
    state.rate_limiter.clear(&rate_key);

    let role: String = row.get("role");
    let ui_lang: String = row.get("ui_lang");
    let driver_id: String = row.get("driver_id");
    let token = issue_jwt(
        &state.jwt_secret,
        state.jwt_expires_hours,
        &id,
        &role,
        &ui_lang,
        None,
        Some(driver_id.clone()),
    )?;
    let biometric_token = if face_enabled {
        issue_jwt(
            &state.jwt_secret,
            24 * 30,
            &id,
            &role,
            &ui_lang,
            None,
            Some(driver_id.clone()),
        )
        .ok()
    } else {
        None
    };

    Ok(api_ok(LoginResponse {
        token,
        biometric_token,
        account: AccountDto {
            id,
            role,
            login_id: row.get("login_id"),
            phone: row.get("phone"),
            email: row.get("email"),
            full_name: row.get("full_name"),
            branch_id: row.get("branch_id"),
            customer_profile_id: None,
            driver_id: Some(driver_id),
            dept_vi: row.get("dept_vi"),
            dept_ja: row.get("dept_ja"),
            dept_en: row.get("dept_en"),
            ui_lang,
            face_id_enabled: face_enabled,
            status,
        },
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
    Json(req): Json<CustomerRegisterReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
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
    let acc_id = format!("ACC-{}", Uuid::new_v4());

    if req.register_type.eq_ignore_ascii_case("CORPORATE") {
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
            "INSERT INTO accounts (id, role, phone, email, password_hash, full_name, customer_profile_id, dept_vi, dept_ja, dept_en, ui_lang, status)
             VALUES (?, 'R04', ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING')",
        )
        .bind(&acc_id)
        .bind(&phone)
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

        let req_id = format!("MBR-{}", Uuid::new_v4());
        crate::db::query(
            "INSERT INTO corporate_member_requests (id, customer_profile_id, account_id, company_code, full_name, phone, email, dept_vi, status)
             VALUES (?, ?, ?, UPPER(?), ?, ?, ?, ?, 'PENDING')",
        )
        .bind(&req_id)
        .bind(&corp_id)
        .bind(&acc_id)
        .bind(comp_code)
        .bind(req.full_name.trim())
        .bind(&phone)
        .bind(&email)
        .bind(dept)
        .execute(&state.db)
        .await?;

        Ok(api_ok_msg(
            "MSG-AUTH-S02",
            serde_json::json!({
                "account_id": acc_id,
                "member_request_id": req_id,
                "status": "PENDING"
            }),
        ))
    } else {
        let prof_id = format!("CUS-{}", Uuid::new_v4());
        let prof_code = format!("IND-{}", &Uuid::new_v4().to_string()[..6].to_uppercase());
        crate::db::query(
            "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, email)
             VALUES (?, 'INDIVIDUAL', ?, ?, ?, ?, ?)",
        )
        .bind(&prof_id)
        .bind(&prof_code)
        .bind(req.full_name.trim())
        .bind(req.full_name.trim())
        .bind(&phone)
        .bind(&email)
        .execute(&state.db)
        .await?;

        crate::db::query(
            "INSERT INTO accounts (id, role, phone, email, password_hash, full_name, customer_profile_id, ui_lang, status)
             VALUES (?, 'R05', ?, ?, ?, ?, ?, ?, 'ACTIVE')",
        )
        .bind(&acc_id)
        .bind(&phone)
        .bind(&email)
        .bind(&pw_hash)
        .bind(req.full_name.trim())
        .bind(&prof_id)
        .bind(lang)
        .execute(&state.db)
        .await?;

        send_and_log_email(
            &state.db,
            "EML_AUTH_002",
            &email,
            lang,
            &acc_id,
            &[("full_name", req.full_name.trim()), ("email", &email)],
        )
        .await?;

        Ok(api_ok_msg(
            "MSG-AUTH-S01",
            serde_json::json!({
                "account_id": acc_id,
                "customer_profile_id": prof_id,
                "status": "ACTIVE"
            }),
        ))
    }
}

#[derive(Deserialize)]
pub struct OtpRequestPayload {
    pub email: String,
    pub purpose: Option<String>, // "RESET_PW" or "CHANGE_PW"
    pub ui_lang: Option<String>,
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

    let acc = crate::db::query("SELECT id, full_name, ui_lang FROM accounts WHERE LOWER(email) = LOWER(?)")
        .bind(&email)
        .fetch_optional(&state.db)
        .await?
        .ok_or_else(|| ApiError::bad_request("MSG-AUTH-E01"))?;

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
    .bind(&otp_code)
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

    // Security: Never expose OTP in HTTP responses when real SMTP delivery is enabled
    // unless NORI_EXPOSE_DEV_OTP=true is explicitly set for local automated QA.
    let smtp_cfg = load_smtp_settings(&state.db).await?;
    let expose_dev_otp = std::env::var("NORI_EXPOSE_DEV_OTP")
        .map(|v| v.eq_ignore_ascii_case("true") || v == "1")
        .unwrap_or(false)
        || !smtp_cfg.enabled
        || smtp_cfg.smtp_host.trim().is_empty();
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
    Json(req): Json<ResetPasswordReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let email = normalize_email(&req.email)?;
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

    if !constant_time_eq_otp(req.otp_code.trim(), &expected_code) {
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

    let msg_code = if purpose == "CHANGE_PW" {
        "MSG-AUTH-S05"
    } else {
        "MSG-AUTH-S04"
    };
    Ok(api_ok_msg(msg_code, serde_json::json!({ "email": email })))
}

async fn get_me(
    State(state): State<AppState>,
    AuthUser(claims): AuthUser,
) -> Result<Json<SuccessEnvelope<AccountDto>>, ApiError> {
    let row = crate::db::query(
        "SELECT a.id, a.role, a.login_id, a.phone, a.email, a.full_name, a.branch_id,
                COALESCE(a.dept_vi, '') AS dept_vi, COALESCE(a.dept_ja, '') AS dept_ja, COALESCE(a.dept_en, '') AS dept_en,
                a.customer_profile_id, a.ui_lang, a.face_id_enabled, a.status, d.id AS driver_id
         FROM accounts a
         LEFT JOIN driver_profiles d ON d.account_id = a.id
         WHERE a.id = ?",
    )
    .bind(&claims.sub)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

    Ok(api_ok(AccountDto {
        id: row.get("id"),
        role: row.get("role"),
        login_id: row.get("login_id"),
        phone: row.get("phone"),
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
        status: row.get("status"),
    }))
}

#[derive(Deserialize)]
pub struct UpdateSettingsReq {
    pub ui_lang: Option<String>,
    pub face_id_enabled: Option<bool>,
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
    if let Some(face) = req.face_id_enabled {
        crate::db::query("UPDATE accounts SET face_id_enabled = ? WHERE id = ?")
            .bind(if face { 1 } else { 0 })
            .bind(&claims.sub)
            .execute(&state.db)
            .await?;
    }
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "account_id": claims.sub }),
    ))
}
