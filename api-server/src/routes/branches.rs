use axum::{
    extract::{Path, Query, State},
    routing::{get, patch},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sqlx::Row;

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/branches", get(list_branches).post(create_branch))
        .route("/branches/{id}", get(get_branch).put(update_branch))
        .route("/branches/{id}/status", patch(toggle_branch_status))
}

#[derive(Deserialize)]
pub struct BranchQuery {
    pub active_only: Option<bool>,
    pub status: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize)]
pub struct BranchDto {
    pub id: String,
    pub code: String,
    pub name_vi: String,
    pub name_ja: String,
    pub name_en: String,
    pub region_vi: String,
    pub region_ja: String,
    pub region_en: String,
    pub address: String,
    pub manager: String,
    pub manager_name: String,
    pub phone: String,
    pub status: String,
    pub vehicle_count: i64,
    pub driver_count: i64,
}

async fn list_branches(
    State(state): State<AppState>,
    _auth: AuthUser,
    Query(q): Query<BranchQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let active_only = q.active_only.unwrap_or(false);
    let status_filter = if active_only {
        "ACTIVE".to_string()
    } else {
        match q.status.as_deref().unwrap_or("").trim().to_uppercase().as_str() {
            "ACTIVE" => "ACTIVE".to_string(),
            "INACTIVE" => "INACTIVE".to_string(),
            _ => String::new(),
        }
    };
    let kw = q.q.as_deref().unwrap_or("").trim().to_lowercase();
    let kw_like = format!("%{}%", kw);

    let active_count: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM branches WHERE status = 'ACTIVE'")
            .fetch_one(&state.db)
            .await?;

    let total: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM branches b
         WHERE (? = '' OR b.status = ?)
           AND (? = ''
                OR LOWER(b.code) LIKE ?
                OR LOWER(b.name_vi) LIKE ?
                OR LOWER(b.name_ja) LIKE ?
                OR LOWER(b.name_en) LIKE ?
                OR LOWER(b.region_vi) LIKE ?
                OR LOWER(b.manager_name) LIKE ?
                OR LOWER(b.address) LIKE ?
                OR LOWER(b.phone) LIKE ?)",
    )
    .bind(&status_filter)
    .bind(&status_filter)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .fetch_one(&state.db)
    .await?;

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(if active_only { 100 } else { 10 }).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let rows = crate::db::query(
        "SELECT b.*,
                (SELECT COUNT(*) FROM vehicles v WHERE v.branch_id = b.id) AS vehicle_count,
                (SELECT COUNT(*) FROM driver_profiles d WHERE d.branch_id = b.id) AS driver_count
         FROM branches b
         WHERE (? = '' OR b.status = ?)
           AND (? = ''
                OR LOWER(b.code) LIKE ?
                OR LOWER(b.name_vi) LIKE ?
                OR LOWER(b.name_ja) LIKE ?
                OR LOWER(b.name_en) LIKE ?
                OR LOWER(b.region_vi) LIKE ?
                OR LOWER(b.manager_name) LIKE ?
                OR LOWER(b.address) LIKE ?
                OR LOWER(b.phone) LIKE ?)
         ORDER BY REPLACE(b.created_at, 'T', ' ') DESC, LENGTH(b.id) DESC, b.id DESC
         LIMIT ? OFFSET ?",
    )
    .bind(&status_filter)
    .bind(&status_filter)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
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

    let items: Vec<BranchDto> = rows
        .into_iter()
        .map(|r| {
            let mgr: String = r.get("manager_name");
            let st: String = r.get("status");
            BranchDto {
                id: r.get("id"),
                code: r.get("code"),
                name_vi: r.get("name_vi"),
                name_ja: r.get("name_ja"),
                name_en: r.get("name_en"),
                region_vi: r.get("region_vi"),
                region_ja: r.get("region_ja"),
                region_en: r.get("region_en"),
                address: r.get("address"),
                manager: mgr.clone(),
                manager_name: mgr,
                phone: crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                status: st.to_lowercase(),
                vehicle_count: r.get("vehicle_count"),
                driver_count: r.get("driver_count"),
            }
        })
        .collect();

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "active_count": active_count,
        "page": page,
        "per_page": per_page
    })))
}

async fn get_branch(
    State(state): State<AppState>,
    _auth: AuthUser,
    Path(id_or_code): Path<String>,
) -> Result<Json<SuccessEnvelope<BranchDto>>, ApiError> {
    let key = id_or_code.trim();
    let r = crate::db::query(
        "SELECT b.*,
                (SELECT COUNT(*) FROM vehicles v WHERE v.branch_id = b.id) AS vehicle_count,
                (SELECT COUNT(*) FROM driver_profiles d WHERE d.branch_id = b.id) AS driver_count
         FROM branches b
         WHERE b.id = ? OR UPPER(b.code) = UPPER(?)
         LIMIT 1",
    )
    .bind(key)
    .bind(key)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Branch not found"))?;

    let mgr: String = r.get("manager_name");
    let st: String = r.get("status");
    Ok(api_ok(BranchDto {
        id: r.get("id"),
        code: r.get("code"),
        name_vi: r.get("name_vi"),
        name_ja: r.get("name_ja"),
        name_en: r.get("name_en"),
        region_vi: r.get("region_vi"),
        region_ja: r.get("region_ja"),
        region_en: r.get("region_en"),
        address: r.get("address"),
        manager: mgr.clone(),
        manager_name: mgr,
        phone: crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
        status: st.to_lowercase(),
        vehicle_count: r.get("vehicle_count"),
        driver_count: r.get("driver_count"),
    }))
}

#[derive(Deserialize)]
pub struct UpsertBranchReq {
    pub code: String,
    pub name_vi: String,
    pub name_ja: Option<String>,
    pub name_en: Option<String>,
    pub region_vi: Option<String>,
    pub address: Option<String>,
    pub manager_name: Option<String>,
    pub phone: Option<String>,
    pub status: Option<String>,
}

async fn create_branch(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertBranchReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let code = req.code.trim().to_uppercase();
    if code.is_empty() || req.name_vi.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let dup: Option<String> =
        crate::db::query_scalar("SELECT id FROM branches WHERE UPPER(code) = ? LIMIT 1")
            .bind(&code)
            .fetch_optional(&state.db)
            .await?;
    if dup.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E08", "Duplicate branch code"));
    }

    let id =
        crate::domain::compact_ids::next_compact_entity_id(&state.db, "branches", "BR-", 2).await?;
    let name_vi = req.name_vi.trim();
    let name_ja = req.name_ja.as_deref().filter(|s| !s.trim().is_empty()).unwrap_or(name_vi);
    let name_en = req.name_en.as_deref().filter(|s| !s.trim().is_empty()).unwrap_or(name_vi);
    let region = req.region_vi.as_deref().unwrap_or("");
    let status = match req.status.as_deref().map(|s| s.to_uppercase()).as_deref() {
        Some("INACTIVE") => "INACTIVE",
        _ => "ACTIVE",
    };

    crate::db::query(
        "INSERT INTO branches (id, code, name_vi, name_ja, name_en, region_vi, region_ja, region_en, address, manager_name, phone, status)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&code)
    .bind(name_vi)
    .bind(name_ja)
    .bind(name_en)
    .bind(region)
    .bind(region)
    .bind(region)
    .bind(req.address.as_deref().unwrap_or(""))
    .bind(req.manager_name.as_deref().unwrap_or(""))
    .bind(req.phone.as_deref().unwrap_or(""))
    .bind(status)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "branches".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-WEB-S05",
        serde_json::json!({ "id": id, "code": code }),
    ))
}

async fn update_branch(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpsertBranchReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let code = req.code.trim().to_uppercase();
    let dup: Option<String> =
        crate::db::query_scalar("SELECT id FROM branches WHERE UPPER(code) = ? AND id != ? LIMIT 1")
            .bind(&code)
            .bind(&id)
            .fetch_optional(&state.db)
            .await?;
    if dup.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E08", "Duplicate branch code"));
    }

    let name_vi = req.name_vi.trim();
    let name_ja = req.name_ja.as_deref().filter(|s| !s.trim().is_empty()).unwrap_or(name_vi);
    let name_en = req.name_en.as_deref().filter(|s| !s.trim().is_empty()).unwrap_or(name_vi);
    let region = req.region_vi.as_deref().unwrap_or("");
    let status = match req.status.as_deref().map(|s| s.to_uppercase()).as_deref() {
        Some("INACTIVE") => "INACTIVE",
        _ => "ACTIVE",
    };

    crate::db::query(
        "UPDATE branches
         SET code = ?, name_vi = ?, name_ja = ?, name_en = ?,
             region_vi = ?, region_ja = ?, region_en = ?,
             address = ?, manager_name = ?, phone = ?, status = ?
         WHERE id = ?",
    )
    .bind(&code)
    .bind(name_vi)
    .bind(name_ja)
    .bind(name_en)
    .bind(region)
    .bind(region)
    .bind(region)
    .bind(req.address.as_deref().unwrap_or(""))
    .bind(req.manager_name.as_deref().unwrap_or(""))
    .bind(req.phone.as_deref().unwrap_or(""))
    .bind(status)
    .bind(&id)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "branches".to_string(),
    });

    Ok(api_ok_msg("MSG-WEB-S05", serde_json::json!({ "id": id })))
}

#[derive(Deserialize)]
pub struct ToggleStatusReq {
    pub status: String,
}

async fn toggle_branch_status(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<ToggleStatusReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let status = if req.status.eq_ignore_ascii_case("INACTIVE") {
        "INACTIVE"
    } else {
        "ACTIVE"
    };
    crate::db::query("UPDATE branches SET status = ? WHERE id = ?")
        .bind(status)
        .bind(&id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "branches".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-WEB-S05",
        serde_json::json!({ "id": id, "status": status }),
    ))
}
