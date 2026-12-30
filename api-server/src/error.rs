use axum::{
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde::Serialize;

use crate::messages::{lookup_message, LocalizedText};

#[derive(Debug)]
pub struct ApiError {
    pub status: StatusCode,
    pub code: &'static str,
    pub detail: Option<String>,
}

impl ApiError {
    pub fn bad_request(code: &'static str) -> Self {
        Self {
            status: StatusCode::BAD_REQUEST,
            code,
            detail: None,
        }
    }

    pub fn bad_request_detail(code: &'static str, detail: impl Into<String>) -> Self {
        Self {
            status: StatusCode::BAD_REQUEST,
            code,
            detail: Some(detail.into()),
        }
    }

    pub fn conflict(code: &'static str, detail: impl Into<String>) -> Self {
        Self {
            status: StatusCode::CONFLICT,
            code,
            detail: Some(detail.into()),
        }
    }

    pub fn unauthorized(code: &'static str) -> Self {
        Self {
            status: StatusCode::UNAUTHORIZED,
            code,
            detail: None,
        }
    }

    pub fn forbidden(code: &'static str) -> Self {
        Self {
            status: StatusCode::FORBIDDEN,
            code,
            detail: None,
        }
    }

    pub fn too_many_requests(code: &'static str, detail: impl Into<String>) -> Self {
        Self {
            status: StatusCode::TOO_MANY_REQUESTS,
            code,
            detail: Some(detail.into()),
        }
    }

    pub fn not_found(detail: impl Into<String>) -> Self {
        Self {
            status: StatusCode::NOT_FOUND,
            code: "MSG-COM-E01",
            detail: Some(detail.into()),
        }
    }

    pub fn internal(err: impl std::fmt::Display) -> Self {
        tracing::error!("Internal API error: {}", err);
        Self {
            status: StatusCode::INTERNAL_SERVER_ERROR,
            code: "MSG-SYS-ERR",
            detail: None,
        }
    }
}

impl From<sqlx::Error> for ApiError {
    fn from(err: sqlx::Error) -> Self {
        let msg = err.to_string();
        if msg.contains("accounts.phone")
            || msg.contains("accounts_phone_key")
            || msg.contains("idx_accounts_phone_bidx_unique")
        {
            return Self::conflict("MSG-WEB-E04", "Duplicate phone across accounts");
        }
        if msg.contains("accounts.email") || msg.contains("accounts_email_key") {
            return Self::conflict("MSG-WEB-E06", "Duplicate email across accounts");
        }
        if msg.contains("accounts.login_id") || msg.contains("accounts_login_id_key") {
            return Self::conflict("MSG-WEB-E07", "Duplicate login_id");
        }
        if msg.contains("vehicles.plate_no") || msg.contains("vehicles_plate_no_key") {
            return Self::conflict("MSG-WEB-E03", "Duplicate plate_no");
        }
        if msg.contains("branches.code")
            || msg.contains("branches_code_key")
            || msg.contains("customer_profiles_code_key")
        {
            return Self::conflict("MSG-WEB-E08", "Duplicate branch or customer code");
        }
        Self::internal(err)
    }
}

#[derive(Serialize)]
pub struct ErrorEnvelope {
    pub ok: bool,
    pub code: &'static str,
    pub msg_type: &'static str,
    pub message: LocalizedText,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub detail: Option<String>,
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let spec = lookup_message(self.code);
        let body = ErrorEnvelope {
            ok: false,
            code: spec.code,
            msg_type: spec.msg_type,
            message: spec.text,
            detail: self.detail,
        };
        (self.status, Json(body)).into_response()
    }
}

#[derive(Serialize)]
pub struct SuccessEnvelope<T: Serialize> {
    pub ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub code: Option<&'static str>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub message: Option<LocalizedText>,
    pub data: T,
}

pub fn api_ok<T: Serialize>(data: T) -> Json<SuccessEnvelope<T>> {
    Json(SuccessEnvelope {
        ok: true,
        code: None,
        message: None,
        data,
    })
}

pub fn api_ok_msg<T: Serialize>(code: &'static str, data: T) -> Json<SuccessEnvelope<T>> {
    let spec = lookup_message(code);
    Json(SuccessEnvelope {
        ok: true,
        code: Some(spec.code),
        message: Some(spec.text),
        data,
    })
}

#[cfg(test)]
mod tests {
    use super::{api_ok, api_ok_msg, ApiError};
    use crate::messages::lookup_message;
    use axum::{http::StatusCode, response::IntoResponse};

    #[test]
    fn message_catalog_returns_trilingual_entries_for_all_domains() {
        for code in [
            "MSG-COM-S01",
            "MSG-COM-E01",
            "MSG-AUTH-E01",
            "MSG-AUTH-E04",
            "MSG-AUTH-E05",
            "MSG-WEB-E01",
            "MSG-WEB-E02",
            "MSG-CUS-E01",
            "MSG-DRV-E01",
            "MSG-DRV-W01",
        ] {
            let entry = lookup_message(code);
            assert_eq!(entry.code, code);
            assert!(!entry.text.vi.is_empty());
            assert!(!entry.text.ja.is_empty());
            assert!(!entry.text.en.is_empty());
        }
    }

    #[test]
    fn api_error_and_success_envelopes_format_consistently() {
        let ok_res = api_ok(serde_json::json!({ "count": 3 }));
        assert!(ok_res.0.ok);
        assert!(ok_res.0.code.is_none());

        let ok_msg = api_ok_msg("MSG-COM-S01", true);
        assert!(ok_msg.0.ok);
        assert_eq!(ok_msg.0.code, Some("MSG-COM-S01"));

        let resp = ApiError::conflict("MSG-WEB-E01", "Time overlap").into_response();
        assert_eq!(resp.status(), StatusCode::CONFLICT);
    }
}
