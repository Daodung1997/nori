use axum::{
    extract::FromRequestParts,
    http::{header::AUTHORIZATION, request::Parts},
};
use chrono::{Duration, Utc};
use jsonwebtoken::{decode, encode, DecodingKey, EncodingKey, Header, Validation};
use serde::{Deserialize, Serialize};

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

        let claims = verify_jwt(&state.jwt_secret, token)?;
        Ok(AuthUser(claims))
    }
}
