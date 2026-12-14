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
    let exp = (Utc::now() + Duration::hours(expires_hours)).timestamp() as usize;
    let claims = Claims {
        sub: account_id.to_string(),
        role: role.to_string(),
        ui_lang: ui_lang.to_string(),
        customer_profile_id,
        driver_id,
        exp,
    };
    encode(
        &Header::default(),
        &claims,
        &EncodingKey::from_secret(secret.as_bytes()),
    )
    .map_err(ApiError::internal)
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
    let row = crate::db::query(
        "SELECT a.role, a.status, a.ui_lang, a.customer_profile_id, d.id AS driver_id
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
        });
        assert!(r04.require_customer().is_ok());
        let err = r04.require_corp_manager().unwrap_err();
        assert_eq!(err.code, "MSG-CUS-E01");
    }
}
