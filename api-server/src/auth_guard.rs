use axum::{
    extract::FromRequestParts,
    http::{header::AUTHORIZATION, request::Parts},
};
use chrono::{Duration, Utc};
use jsonwebtoken::{decode, encode, DecodingKey, EncodingKey, Header, Validation};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};

use crate::{error::ApiError, state::AppState};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Claims {
    pub sub: String,
    pub role: String,
    pub ui_lang: String,
    pub customer_profile_id: Option<String>,
    pub driver_id: Option<String>,
    pub exp: usize,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub token_use: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pwd_fp: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub login_day: Option<String>,
}

/// Computes a 16-hex-char SHA-256 fingerprint of an account's underlying Argon2 `password_hash`
/// (unwrapping at-rest AES-256-GCM ciphertext first) so changing/resetting a password immediately
/// invalidates all in-flight access & biometric JWTs while at-rest DB encryption migration stays transparent.
pub fn password_fingerprint(password_hash: &str) -> String {
    let unwrapped = crate::domain::crypto_vault::decrypt_secret(password_hash);
    let full = hash_refresh_token(&unwrapped);
    full[..16].to_string()
}

/// Returns the calendar day in Vietnam (`UTC+7`) as `YYYY-MM-DD`.
pub fn current_vietnam_day_iso(now_utc: chrono::DateTime<Utc>) -> String {
    (now_utc + Duration::hours(7)).format("%Y-%m-%d").to_string()
}

/// Returns the UTC timestamp corresponding to the next Vietnam midnight (`00:00:00+07:00`),
/// enforcing the strict once-per-day re-login boundary.
pub fn next_vietnam_midnight_utc(now_utc: chrono::DateTime<Utc>) -> chrono::DateTime<Utc> {
    let vn_now = now_utc + Duration::hours(7);
    let next_vn_date = vn_now
        .date_naive()
        .succ_opt()
        .unwrap_or_else(|| vn_now.date_naive());
    let next_vn_midnight = next_vn_date
        .and_hms_opt(0, 0, 0)
        .expect("valid midnight timestamp");
    chrono::DateTime::<Utc>::from_naive_utc_and_offset(next_vn_midnight, Utc) - Duration::hours(7)
}

/// Parses either RFC3339 or PostgreSQL `YYYY-MM-DD HH24:MI:SS` UTC timestamps.
pub fn parse_utc_timestamp_flexible(raw: &str) -> Option<chrono::DateTime<Utc>> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(trimmed) {
        return Some(dt.with_timezone(&Utc));
    }
    if let Ok(naive) = chrono::NaiveDateTime::parse_from_str(trimmed, "%Y-%m-%d %H:%M:%S") {
        return Some(chrono::DateTime::<Utc>::from_naive_utc_and_offset(
            naive, Utc,
        ));
    }
    None
}

/// Extracts best-effort client IP from `X-Forwarded-For` / `X-Real-IP` headers for rate limiting.
pub fn extract_client_ip(headers: &axum::http::HeaderMap) -> String {
    if let Some(xff) = headers.get("x-forwarded-for").and_then(|v| v.to_str().ok()) {
        if let Some(first) = xff.split(',').next() {
            let trimmed = first.trim();
            if !trimmed.is_empty() && trimmed.len() <= 64 {
                return trimmed.to_string();
            }
        }
    }
    if let Some(xri) = headers.get("x-real-ip").and_then(|v| v.to_str().ok()) {
        let trimmed = xri.trim();
        if !trimmed.is_empty() && trimmed.len() <= 64 {
            return trimmed.to_string();
        }
    }
    "direct".to_string()
}

#[allow(clippy::too_many_arguments)]
fn encode_jwt_claims(
    secret: &str,
    expires_minutes: i64,
    account_id: &str,
    role: &str,
    ui_lang: &str,
    customer_profile_id: Option<String>,
    driver_id: Option<String>,
    token_use: &str,
    pwd_fp: Option<String>,
    login_day: Option<String>,
) -> Result<String, ApiError> {
    let now = Utc::now();
    let candidate_exp = now + Duration::minutes(expires_minutes);
    let effective_exp = if token_use == "access" {
        std::cmp::min(candidate_exp, next_vietnam_midnight_utc(now))
    } else {
        candidate_exp
    };
    let exp = effective_exp.timestamp().max(0) as usize;
    let claims = Claims {
        sub: account_id.to_string(),
        role: role.to_string(),
        ui_lang: ui_lang.to_string(),
        customer_profile_id,
        driver_id,
        exp,
        token_use: Some(token_use.to_string()),
        pwd_fp,
        login_day,
    };
    encode(
        &Header::default(),
        &claims,
        &EncodingKey::from_secret(secret.as_bytes()),
    )
    .map_err(ApiError::internal)
}

pub fn issue_jwt_minutes(
    secret: &str,
    expires_minutes: i64,
    account_id: &str,
    role: &str,
    ui_lang: &str,
    customer_profile_id: Option<String>,
    driver_id: Option<String>,
) -> Result<String, ApiError> {
    let today_vn = current_vietnam_day_iso(Utc::now());
    encode_jwt_claims(
        secret,
        expires_minutes,
        account_id,
        role,
        ui_lang,
        customer_profile_id,
        driver_id,
        "access",
        None,
        Some(today_vn),
    )
}

#[allow(clippy::too_many_arguments)]
pub fn issue_access_jwt_with_fp(
    secret: &str,
    expires_minutes: i64,
    account_id: &str,
    role: &str,
    ui_lang: &str,
    customer_profile_id: Option<String>,
    driver_id: Option<String>,
    password_hash: &str,
) -> Result<String, ApiError> {
    let today_vn = current_vietnam_day_iso(Utc::now());
    encode_jwt_claims(
        secret,
        expires_minutes,
        account_id,
        role,
        ui_lang,
        customer_profile_id,
        driver_id,
        "access",
        Some(password_fingerprint(password_hash)),
        Some(today_vn),
    )
}

#[allow(clippy::too_many_arguments)]
pub fn issue_biometric_jwt(
    secret: &str,
    expires_hours: i64,
    account_id: &str,
    role: &str,
    ui_lang: &str,
    customer_profile_id: Option<String>,
    driver_id: Option<String>,
    password_hash: &str,
) -> Result<String, ApiError> {
    encode_jwt_claims(
        secret,
        expires_hours * 60,
        account_id,
        role,
        ui_lang,
        customer_profile_id,
        driver_id,
        "biometric",
        Some(password_fingerprint(password_hash)),
        None,
    )
}

pub fn issue_jwt(
    secret: &str,
    expires_hours: i64,
    account_id: &str,
    role: &str,
    ui_lang: &str,
    customer_profile_id: Option<String>,
    driver_id: Option<String>,
) -> Result<String, ApiError> {
    issue_jwt_minutes(
        secret,
        expires_hours * 60,
        account_id,
        role,
        ui_lang,
        customer_profile_id,
        driver_id,
    )
}

/// Computes deterministic lowercase SHA-256 hex digest of an opaque refresh token.
pub fn hash_refresh_token(raw_token: &str) -> String {
    use sha2::{Digest, Sha256};
    let digest = Sha256::digest(raw_token.trim().as_bytes());
    let mut hex = String::with_capacity(64);
    for byte in digest {
        use std::fmt::Write;
        let _ = write!(&mut hex, "{:02x}", byte);
    }
    hex
}

/// Generates a cryptographically random 256-bit refresh token (`rt_<64 hex chars>`)
/// and its SHA-256 hex hash (only the hash is persisted in PostgreSQL).
pub fn generate_refresh_token_pair() -> (String, String) {
    use rand::RngCore;
    let mut bytes = [0u8; 32];
    rand::thread_rng().fill_bytes(&mut bytes);
    let mut raw = String::with_capacity(67);
    raw.push_str("rt_");
    for byte in bytes {
        use std::fmt::Write;
        let _ = write!(&mut raw, "{:02x}", byte);
    }
    let hash = hash_refresh_token(&raw);
    (raw, hash)
}

pub fn verify_jwt(secret: &str, token: &str) -> Result<Claims, ApiError> {
    decode::<Claims>(
        token,
        &DecodingKey::from_secret(secret.as_bytes()),
        &Validation::default(),
    )
    .map(|data| data.claims)
    .map_err(|_| ApiError::unauthorized("MSG-AUTH-E99"))
}

#[derive(Debug, Clone)]
pub struct AuthUser(pub Claims);

impl AuthUser {
    pub fn require_admin(&self) -> Result<(), ApiError> {
        if self.0.role != "R01" {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
        Ok(())
    }

    pub fn require_driver(&self) -> Result<&str, ApiError> {
        if self.0.role != "R02" {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
        self.0
            .driver_id
            .as_deref()
            .ok_or_else(|| ApiError::forbidden("MSG-AUTH-E99"))
    }

    pub fn require_customer(&self) -> Result<(), ApiError> {
        if !matches!(self.0.role.as_str(), "R03" | "R04" | "R05") {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
        Ok(())
    }

    pub fn require_corp_manager(&self) -> Result<&str, ApiError> {
        if self.0.role != "R03" {
            return Err(ApiError::forbidden("MSG-CUS-E01"));
        }
        self.0
            .customer_profile_id
            .as_deref()
            .ok_or_else(|| ApiError::forbidden("MSG-CUS-E01"))
    }
}

/// Validates JWT signature/expiry AND verifies against PostgreSQL that the account still exists,
/// has `status = 'ACTIVE'`, and synchronizes live `role`, `customer_profile_id`, and `driver_id`
/// (ensuring instant token revocation when an account is locked, rejected, demoted, or deleted).
pub async fn verify_active_jwt(
    pool: &PgPool,
    secret: &str,
    token: &str,
) -> Result<Claims, ApiError> {
    let mut claims = verify_jwt(secret, token)?;
    // Security: Biometric FaceID enrollment tokens MUST NEVER be accepted as API or WebSocket Bearer tokens!
    if claims.token_use.as_deref() == Some("biometric") {
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    }
    // Daily Re-Login Security Boundary: reject any access token minted on a previous Vietnam calendar day
    if let Some(ref token_day) = claims.login_day {
        let today_vn = current_vietnam_day_iso(Utc::now());
        if token_day != &today_vn {
            return Err(ApiError::unauthorized("MSG-AUTH-E99"));
        }
    }

    let row = crate::db::query(
        "SELECT a.role, a.status, a.ui_lang, a.customer_profile_id, a.password_hash, d.id AS driver_id
         FROM accounts a
         LEFT JOIN driver_profiles d ON d.account_id = a.id
         WHERE a.id = ?",
    )
    .bind(&claims.sub)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

    let status: String = row.get("status");
    if status != "ACTIVE" {
        return Err(ApiError::unauthorized("MSG-AUTH-E99"));
    }

    // Security: If the token includes a password hash fingerprint, verify the password has not changed since issuance
    if let Some(ref token_fp) = claims.pwd_fp {
        let current_hash: String = row.get("password_hash");
        if token_fp != &password_fingerprint(&current_hash) {
            return Err(ApiError::unauthorized("MSG-AUTH-E99"));
        }
    }

    claims.role = row.get("role");
    claims.ui_lang = row.get("ui_lang");
    claims.customer_profile_id = row.get("customer_profile_id");
    claims.driver_id = row.get("driver_id");
    Ok(claims)
}

impl FromRequestParts<AppState> for AuthUser {
    type Rejection = ApiError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        let auth_header = parts
            .headers
            .get(AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

        let token = auth_header
            .strip_prefix("Bearer ")
            .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;

        let claims = verify_active_jwt(&state.db, &state.jwt_secret, token).await?;
        Ok(AuthUser(claims))
    }
}

#[cfg(test)]
mod tests {
    use super::{issue_jwt, verify_jwt, AuthUser, Claims};
    use axum::http::StatusCode;

    #[test]
    fn jwt_issue_and_verify_roundtrip() {
        let secret = "unit-test-secret";
        let tok = issue_jwt(
            secret,
            24,
            "ACC-ADMIN-01",
            "R01",
            "vi",
            None,
            None,
        )
        .expect("issue jwt");
        let claims = verify_jwt(secret, &tok).expect("verify jwt");
        assert_eq!(claims.sub, "ACC-ADMIN-01");
        assert_eq!(claims.role, "R01");
        assert_eq!(claims.ui_lang, "vi");

        // Wrong secret fails with 401 MSG-AUTH-E99
        let err = verify_jwt("wrong-secret", &tok).unwrap_err();
        assert_eq!(err.status, StatusCode::UNAUTHORIZED);
        assert_eq!(err.code, "MSG-AUTH-E99");

        // Expired token fails with 401
        let expired = issue_jwt(secret, -2, "ACC-ADMIN-01", "R01", "vi", None, None).unwrap();
        assert!(verify_jwt(secret, &expired).is_err());
    }

    #[test]
    fn role_guards_enforce_r01_to_r05_boundaries() {
        let admin = AuthUser(Claims {
            sub: "A1".into(),
            role: "R01".into(),
            ui_lang: "vi".into(),
            customer_profile_id: None,
            driver_id: None,
            exp: 9_999_999_999,
            token_use: Some("access".into()),
            pwd_fp: None,
            login_day: None,
        });
        assert!(admin.require_admin().is_ok());
        assert!(admin.require_driver().is_err());
        assert!(admin.require_customer().is_err());

        let drv = AuthUser(Claims {
            sub: "D1".into(),
            role: "R02".into(),
            ui_lang: "vi".into(),
            customer_profile_id: None,
            driver_id: Some("D01".into()),
            exp: 9_999_999_999,
            token_use: Some("access".into()),
            pwd_fp: None,
            login_day: None,
        });
        assert_eq!(drv.require_driver().unwrap(), "D01");
        assert!(drv.require_admin().is_err());

        let r03 = AuthUser(Claims {
            sub: "C1".into(),
            role: "R03".into(),
            ui_lang: "ja".into(),
            customer_profile_id: Some("CORP-01".into()),
            driver_id: None,
            exp: 9_999_999_999,
            token_use: Some("access".into()),
            pwd_fp: None,
            login_day: None,
        });
        assert!(r03.require_customer().is_ok());
        assert_eq!(r03.require_corp_manager().unwrap(), "CORP-01");

        let r04 = AuthUser(Claims {
            sub: "C2".into(),
            role: "R04".into(),
            ui_lang: "vi".into(),
            customer_profile_id: Some("CORP-01".into()),
            driver_id: None,
            exp: 9_999_999_999,
            token_use: Some("access".into()),
            pwd_fp: None,
            login_day: None,
        });
        assert!(r04.require_customer().is_ok());
        let err = r04.require_corp_manager().unwrap_err();
        assert_eq!(err.code, "MSG-CUS-E01");
    }

    #[test]
    fn biometric_and_access_tokens_separate_token_use_and_pwd_fingerprint() {
        let secret = "unit-test-secret";
        let pw_hash_v1 = "$argon2id$v=19$m=19456,t=2,p=1$hash_v1";
        let pw_hash_v2 = "$argon2id$v=19$m=19456,t=2,p=1$hash_v2";

        let access = super::issue_access_jwt_with_fp(
            secret,
            60,
            "ACC-1",
            "R05",
            "vi",
            Some("CP-1".into()),
            None,
            pw_hash_v1,
        )
        .unwrap();
        let bio = super::issue_biometric_jwt(
            secret,
            24 * 30,
            "ACC-1",
            "R05",
            "vi",
            Some("CP-1".into()),
            None,
            pw_hash_v1,
        )
        .unwrap();

        let access_claims = verify_jwt(secret, &access).unwrap();
        let bio_claims = verify_jwt(secret, &bio).unwrap();
        assert_eq!(access_claims.token_use.as_deref(), Some("access"));
        assert_eq!(bio_claims.token_use.as_deref(), Some("biometric"));
        assert_eq!(
            access_claims.pwd_fp.as_deref(),
            Some(super::password_fingerprint(pw_hash_v1).as_str())
        );
        assert_ne!(
            access_claims.pwd_fp.as_deref(),
            Some(super::password_fingerprint(pw_hash_v2).as_str())
        );
    }

    #[test]
    fn refresh_token_pair_generates_unique_256bit_tokens_and_sha256_hash() {
        let (raw1, hash1) = super::generate_refresh_token_pair();
        let (raw2, hash2) = super::generate_refresh_token_pair();
        assert!(raw1.starts_with("rt_"));
        assert_eq!(raw1.len(), 67);
        assert_eq!(hash1.len(), 64);
        assert_ne!(raw1, raw2);
        assert_ne!(hash1, hash2);
        assert_eq!(super::hash_refresh_token(&raw1), hash1);
        assert_ne!(raw1, hash1);
    }

    #[test]
    fn daily_vietnam_midnight_boundary_and_encrypted_password_fp_hold() {
        // 2026-12-30T16:59:59Z == 2026-12-30T23:59:59+07:00
        let before_vn_midnight = chrono::DateTime::parse_from_rfc3339("2026-12-30T16:59:59Z")
            .unwrap()
            .with_timezone(&chrono::Utc);
        assert_eq!(
            super::current_vietnam_day_iso(before_vn_midnight),
            "2026-12-30"
        );
        let ceiling = super::next_vietnam_midnight_utc(before_vn_midnight);
        assert_eq!(ceiling.to_rfc3339(), "2026-12-30T17:00:00+00:00");

        // 2026-12-30T17:00:00Z == 2026-12-31T00:00:00+07:00 (new Vietnam day!)
        let after_vn_midnight = chrono::DateTime::parse_from_rfc3339("2026-12-30T17:00:00Z")
            .unwrap()
            .with_timezone(&chrono::Utc);
        assert_eq!(
            super::current_vietnam_day_iso(after_vn_midnight),
            "2026-12-31"
        );
        assert_eq!(
            super::next_vietnam_midnight_utc(after_vn_midnight).to_rfc3339(),
            "2026-12-31T17:00:00+00:00"
        );

        // Encrypting an Argon2 hash at rest preserves its exact 16-char password_fingerprint
        let raw_argon = "$argon2id$v=19$m=19456,t=2,p=1$demo_salt$demo_digest";
        let enc_argon = crate::domain::crypto_vault::encrypt_secret(raw_argon).unwrap();
        assert_ne!(raw_argon, enc_argon);
        assert_eq!(
            super::password_fingerprint(raw_argon),
            super::password_fingerprint(&enc_argon)
        );

        // Peppered + AES-256-GCM encrypted password hash verifies cleanly
        let pep_enc = crate::domain::validation::hash_password("Nori@2026").unwrap();
        assert!(pep_enc.starts_with("enc:v1:"));
        assert!(crate::domain::validation::verify_password(
            "Nori@2026",
            &pep_enc
        ));
        assert!(!crate::domain::validation::verify_password(
            "Wrong@2026",
            &pep_enc
        ));
    }
}
