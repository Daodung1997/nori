use std::{collections::HashMap, env};

use axum::{
    body::{Body, Bytes},
    extract::{DefaultBodyLimit, Multipart, Path, Query, State},
    http::{
        header::{
            ACCESS_CONTROL_ALLOW_ORIGIN, CACHE_CONTROL, CONTENT_SECURITY_POLICY, CONTENT_TYPE,
            HOST, X_CONTENT_TYPE_OPTIONS,
        },
        HeaderMap, StatusCode,
    },
    response::Response,
    routing::{delete, get, post},
    Json, Router,
};
use base64::Engine as _;
use serde::{Deserialize, Serialize};
use sqlx::Row;
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    domain::{
        email_templates::send_and_log_email,
        s3_storage::{try_convert_heic_to_jpeg_preview, ChatS3Config},
        validation::{
            ensure_account_unique, ensure_driver_license, hash_password, normalize_email,
            normalize_phone, parse_date, resolve_branch_id, validate_date_range,
            validate_password_level1,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/drivers", get(list_drivers).post(create_driver))
        .route(
            "/drivers/avatar-upload",
            post(upload_driver_avatar).layer(DefaultBodyLimit::max(16 * 1024 * 1024)),
        )
        .route("/drivers/avatars/{file_name}", get(serve_driver_avatar))
        .route("/drivers/leaves", get(list_monthly_leaves))
        .route("/drivers/leaves/batch-delete", post(batch_remove_leaves_global))
        .route("/drivers/{id}", get(get_driver).put(update_driver))
        .route("/drivers/{id}/leaves", post(add_driver_leave))
        .route(
            "/drivers/{id}/leaves/batch-delete",
            post(batch_remove_driver_leaves),
        )
        .route(
            "/drivers/{id}/leaves/{leave_id}",
            delete(remove_driver_leave),
        )
}

#[derive(Deserialize)]
pub struct DriverQuery {
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub license_class: Option<String>,
    pub lang: Option<String>,
    pub status: Option<String>, // on | off | pool
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize, Clone)]
pub struct DriverLeaveItemDto {
    pub id: String,
    pub driver_id: String,
    pub driver_name: String,
    pub driver_phone: String,
    pub branch: String,
    pub from: String,
    pub to: String,
    pub session: String,
    #[serde(rename = "type")]
    pub leave_type: String,
    pub note: String,
    pub days_count: i64,
    pub is_now: bool,
    pub is_past: bool,
    pub diff_days: i64,
    pub is_alert_3d: bool,
}

#[derive(Serialize)]
pub struct DriverItemDto {
    pub id: String,
    pub account_id: String,
    pub name: String,
    pub full_name: String,
    pub phone: String,
    pub email: String,
    pub branch: String,
    pub branch_id: String,
    pub license: String,
    pub license_class: String,
    pub langs: Vec<String>,
    #[serde(rename = "appLang")]
    pub app_lang: String,
    #[serde(rename = "defaultVeh")]
    pub default_veh: String,
    pub default_vehicle_plate: Option<String>,
    pub default_vehicle_model: Option<String>,
    pub default_vehicle_seats: Option<i64>,
    pub today_vehicle_id: Option<String>,
    pub today_vehicle_plate: Option<String>,
    pub today_vehicle_model: Option<String>,
    pub avatar_url: String,
    #[serde(rename = "avatarUrl")]
    pub avatar_url_camel: String,
    pub rating: String,
    pub status: String,
    pub active_leave: Option<DriverLeaveItemDto>,
    pub upcoming_leaves: Vec<DriverLeaveItemDto>,
    pub leaves: Vec<DriverLeaveItemDto>,
}

fn build_leave_item(
    today_str: &str,
    lid: String,
    did: String,
    dname: String,
    dphone: String,
    bcode: String,
    from_str: String,
    to_str: String,
    sess: String,
    ltype: String,
    note: String,
) -> DriverLeaveItemDto {
    let today_dt = parse_date(today_str).ok();
    let from_dt = parse_date(&from_str).ok();
    let to_dt = parse_date(&to_str).ok().or(from_dt);

    let days_count = match (from_dt, to_dt) {
        (Some(a), Some(b)) => ((b - a).num_days() + 1).max(1),
        _ => 1,
    };
    let diff_days = match (today_dt, from_dt) {
        (Some(t), Some(f)) => (f - t).num_days(),
        _ => 99,
    };
    let is_now = today_str >= from_str.as_str() && today_str <= to_str.as_str();
    let is_past = to_str.as_str() < today_str;
    let is_alert_3d = !is_past && !is_now && (0..=3).contains(&diff_days);

    DriverLeaveItemDto {
        id: lid,
        driver_id: did,
        driver_name: dname,
        driver_phone: dphone,
        branch: bcode,
        from: from_str,
        to: to_str,
        session: sess.to_lowercase(),
        leave_type: ltype.to_lowercase(),
        note,
        days_count,
        is_now,
        is_past,
        diff_days,
        is_alert_3d,
    }
}

fn map_driver_row_to_dto(
    r: sqlx::postgres::PgRow,
    leaves: Vec<DriverLeaveItemDto>,
    today_bk_veh: Option<(String, String, String)>,
) -> DriverItemDto {
    let did: String = r.get("id");
    let dname: String = r.get("full_name");
    let dphone = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone"));
    let bcode = r
        .get::<Option<String>, _>("branch_code")
        .unwrap_or_else(|| "HN".to_string());

    let csv: String = r.get("spoken_langs_csv");
    let langs: Vec<String> = csv
        .split(',')
        .map(|s| s.trim().to_uppercase())
        .filter(|s| !s.is_empty())
        .collect();

    let active_leave = leaves.iter().find(|l| l.is_now).cloned();
    let upcoming_leaves: Vec<DriverLeaveItemDto> = leaves
        .iter()
        .filter(|l| !l.is_past)
        .cloned()
        .collect();

    let def_veh_id: Option<String> = r.get("default_vehicle_id");
    let def_plate: Option<String> = r.get("default_vehicle_plate");
    let def_model: Option<String> = r.get("default_vehicle_model");

    let (today_vid, today_plate, today_model) = if let Some((tv_id, tv_plate, tv_model)) = today_bk_veh {
        (Some(tv_id), Some(tv_plate), Some(tv_model))
    } else {
        (def_veh_id.clone(), def_plate.clone(), def_model.clone())
    };

    let lic: String = r.get("license_class");
    let rating_num: f64 = r.get("rating");
    let avatar_url = r.try_get::<String, _>("avatar_url").unwrap_or_default();

    DriverItemDto {
        id: did,
        account_id: r.get("account_id"),
        name: dname.clone(),
        full_name: dname,
        phone: dphone,
        email: r.get("email"),
        branch: bcode,
        branch_id: r.get("branch_id"),
        license: lic.clone(),
        license_class: lic,
        langs,
        app_lang: r.get("ui_lang"),
        default_veh: def_veh_id.unwrap_or_default(),
        default_vehicle_plate: def_plate,
        default_vehicle_model: def_model,
        default_vehicle_seats: r.get("default_vehicle_seats"),
        today_vehicle_id: today_vid,
        today_vehicle_plate: today_plate,
        today_vehicle_model: today_model,
        avatar_url: avatar_url.clone(),
        avatar_url_camel: avatar_url,
        rating: format!("{:.1}", rating_num),
        status: r.get::<String, _>("status").to_lowercase(),
        active_leave,
        upcoming_leaves,
        leaves,
    }
}

async fn hydrate_driver_item(
    state: &AppState,
    r: sqlx::postgres::PgRow,
) -> Result<DriverItemDto, ApiError> {
    let did: String = r.get("id");
    let dname: String = r.get("full_name");
    let dphone = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone"));
    let bcode = r
        .get::<Option<String>, _>("branch_code")
        .unwrap_or_else(|| "HN".to_string());
    let today_iso = state.today_iso();
    let today = &today_iso;

    let (leave_rows, today_bk_veh_row) = tokio::try_join!(
        crate::db::query(
            "SELECT id, from_date, to_date, session, leave_type, note
             FROM driver_leave_periods
             WHERE driver_id = ?
             ORDER BY REPLACE(created_at, 'T', ' ') DESC, from_date DESC, LENGTH(id) DESC, id DESC",
        )
        .bind(&did)
        .fetch_all(&state.db),
        crate::db::query(
            "SELECT v.id, v.plate_no, v.model_name
             FROM bookings bk
             JOIN vehicles v ON v.id = bk.vehicle_id
             WHERE bk.driver_id = ?
               AND bk.status IN ('CONFIRMED', 'SUB_ASSIGNED')
               AND ? BETWEEN bk.start_date AND bk.end_date
             ORDER BY bk.start_time ASC LIMIT 1",
        )
        .bind(&did)
        .bind(today)
        .fetch_optional(&state.db),
    )?;

    let leaves: Vec<DriverLeaveItemDto> = leave_rows
        .into_iter()
        .map(|lv| {
            build_leave_item(
                today,
                lv.get("id"),
                did.clone(),
                dname.clone(),
                dphone.clone(),
                bcode.clone(),
                lv.get("from_date"),
                lv.get("to_date"),
                lv.get("session"),
                lv.get("leave_type"),
                lv.get("note"),
            )
        })
        .collect();

    let today_bk_veh = today_bk_veh_row.map(|tv| {
        (
            tv.get::<String, _>("id"),
            tv.get::<String, _>("plate_no"),
            tv.get::<String, _>("model_name"),
        )
    });

    Ok(map_driver_row_to_dto(r, leaves, today_bk_veh))
}

async fn list_drivers(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<DriverQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let scoped_driver_id = if auth.0.role == "R01" {
        String::new()
    } else if auth.0.role == "R02" {
        auth.0
            .driver_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "__NONE__".to_string())
    } else {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    };
    let br_filter = q
        .branch
        .or(q.branch_id)
        .unwrap_or_default()
        .trim()
        .to_uppercase();
    let lic_filter = q.license_class.unwrap_or_default().trim().to_uppercase();
    let lang_filter = q.lang.unwrap_or_default().trim().to_uppercase();
    let lang_like = format!("%{}%", lang_filter);
    let st_filter = q.status.unwrap_or_default().trim().to_lowercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let (kw_phone_bidx, kw_phone_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);
    let today_iso = state.today_iso();
    let today = &today_iso;

    let where_sql = "
        FROM driver_profiles d
        JOIN accounts a ON a.id = d.account_id
        LEFT JOIN branches b ON b.id = d.branch_id
        LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
        WHERE (? = '' OR d.id = ?)
          AND (? = '' OR UPPER(b.code) = ? OR UPPER(d.branch_id) = ?)
          AND (? = '' OR UPPER(d.license_class) = ?)
          AND (? = '' OR UPPER(d.spoken_langs_csv) LIKE ?)
          AND (? = ''
               OR LOWER(a.full_name) LIKE ?
               OR LOWER(a.phone) LIKE ?
               OR a.phone_bidx = ?
               OR a.phone_last4_bidx = ?
               OR LOWER(a.email) LIKE ?
               OR LOWER(COALESCE(v.plate_no, '')) LIKE ?)
          AND (
               ? = ''
               OR (? = 'on' AND NOT EXISTS (
                   SELECT 1 FROM driver_leave_periods lv
                   WHERE lv.driver_id = d.id AND ? BETWEEN lv.from_date AND lv.to_date
               ))
               OR (? = 'off' AND EXISTS (
                   SELECT 1 FROM driver_leave_periods lv
                   WHERE lv.driver_id = d.id AND ? BETWEEN lv.from_date AND lv.to_date
               ))
               OR (? = 'pool' AND (d.default_vehicle_id IS NULL OR d.default_vehicle_id = ''))
          )
    ";

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let (total, rows) = tokio::try_join!(
        crate::db::query_scalar::<_, i64>(&format!("SELECT COUNT(DISTINCT d.id) {}", where_sql))
            .bind(&scoped_driver_id)
            .bind(&scoped_driver_id)
            .bind(&br_filter)
            .bind(&br_filter)
            .bind(&br_filter)
            .bind(&lic_filter)
            .bind(&lic_filter)
            .bind(&lang_filter)
            .bind(&lang_like)
            .bind(&kw)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&kw_phone_bidx)
            .bind(&kw_phone_l4)
            .bind(&kw_like)
            .bind(&kw_like)
            .bind(&st_filter)
            .bind(&st_filter)
            .bind(today)
            .bind(&st_filter)
            .bind(today)
            .bind(&st_filter)
            .fetch_one(&state.db),
        crate::db::query(&format!(
            "SELECT d.id, d.account_id, d.branch_id, d.license_class, d.spoken_langs_csv,
                    d.default_vehicle_id, COALESCE(d.avatar_url, '') AS avatar_url, d.rating,
                    a.full_name, a.phone, a.email, a.ui_lang, a.status,
                    b.code AS branch_code,
                    v.plate_no AS default_vehicle_plate,
                    v.model_name AS default_vehicle_model,
                    v.seats AS default_vehicle_seats
             {}
             ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC
             LIMIT ? OFFSET ?",
            where_sql
        ))
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&lic_filter)
        .bind(&lic_filter)
        .bind(&lang_filter)
        .bind(&lang_like)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_phone_bidx)
        .bind(&kw_phone_l4)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(per_page)
        .bind(offset)
        .fetch_all(&state.db),
    )?;

    let drv_ids: Vec<String> = rows.iter().map(|r| r.get::<String, _>("id")).collect();
    let (all_leave_rows, all_today_veh_rows) = if drv_ids.is_empty() {
        (Vec::new(), Vec::new())
    } else {
        tokio::try_join!(
            sqlx::query(
                "SELECT id, driver_id, from_date, to_date, session, leave_type, note
                 FROM driver_leave_periods
                 WHERE driver_id = ANY($1)
                 ORDER BY REPLACE(created_at, 'T', ' ') DESC, from_date DESC, LENGTH(id) DESC, id DESC",
            )
            .bind(&drv_ids)
            .fetch_all(&state.db),
            sqlx::query(
                "SELECT DISTINCT ON (bk.driver_id) bk.driver_id, v.id, v.plate_no, v.model_name
                 FROM bookings bk
                 JOIN vehicles v ON v.id = bk.vehicle_id
                 WHERE bk.driver_id = ANY($1)
                   AND bk.status IN ('CONFIRMED', 'SUB_ASSIGNED')
                   AND $2 BETWEEN bk.start_date AND bk.end_date
                 ORDER BY bk.driver_id, bk.start_time ASC",
            )
            .bind(&drv_ids)
            .bind(today)
            .fetch_all(&state.db),
        )?
    };

    let mut drv_meta: HashMap<String, (String, String, String)> = HashMap::new();
    for r in &rows {
        drv_meta.insert(
            r.get("id"),
            (
                r.get("full_name"),
                crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("phone")),
                r.get::<Option<String>, _>("branch_code")
                    .unwrap_or_else(|| "HN".to_string()),
            ),
        );
    }

    let mut leaves_by_drv: HashMap<String, Vec<DriverLeaveItemDto>> = HashMap::new();
    for lv in all_leave_rows {
        let did: String = lv.get("driver_id");
        let (dname, dphone, bcode) = drv_meta
            .get(&did)
            .cloned()
            .unwrap_or_else(|| (String::new(), String::new(), "HN".to_string()));
        leaves_by_drv.entry(did.clone()).or_default().push(build_leave_item(
            today,
            lv.get("id"),
            did,
            dname,
            dphone,
            bcode,
            lv.get("from_date"),
            lv.get("to_date"),
            lv.get("session"),
            lv.get("leave_type"),
            lv.get("note"),
        ));
    }

    let mut today_veh_by_drv: HashMap<String, (String, String, String)> = HashMap::new();
    for tv in all_today_veh_rows {
        today_veh_by_drv.insert(
            tv.get("driver_id"),
            (tv.get("id"), tv.get("plate_no"), tv.get("model_name")),
        );
    }

    let mut items = Vec::with_capacity(rows.len());
    for r in rows {
        let did: String = r.get("id");
        let leaves = leaves_by_drv.remove(&did).unwrap_or_default();
        let tv = today_veh_by_drv.remove(&did);
        items.push(map_driver_row_to_dto(r, leaves, tv));
    }

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

async fn get_driver(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<DriverItemDto>>, ApiError> {
    if auth.0.role == "R02" {
        if auth.0.driver_id.as_deref() != Some(id.as_str()) {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
    } else if auth.0.role != "R01" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    let r = crate::db::query(
        "SELECT d.id, d.account_id, d.branch_id, d.license_class, d.spoken_langs_csv,
                d.default_vehicle_id, COALESCE(d.avatar_url, '') AS avatar_url, d.rating,
                a.full_name, a.phone, a.email, a.ui_lang, a.status,
                b.code AS branch_code,
                v.plate_no AS default_vehicle_plate,
                v.model_name AS default_vehicle_model,
                v.seats AS default_vehicle_seats
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN branches b ON b.id = d.branch_id
         LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
         WHERE d.id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Driver not found"))?;

    Ok(api_ok(hydrate_driver_item(&state, r).await?))
}

#[derive(Deserialize)]
pub struct LeaveMonthQuery {
    pub year_month: Option<String>,
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

async fn list_monthly_leaves(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<LeaveMonthQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let scoped_driver_id = if auth.0.role == "R01" {
        String::new()
    } else if auth.0.role == "R02" {
        auth.0
            .driver_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "__NONE__".to_string())
    } else {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    };
    let today_iso = state.active_today_iso().await;
    let ym = q.year_month.unwrap_or_else(|| today_iso[..7].to_string());
    let from_prefix = format!("{}-01", ym);
    let to_prefix = format!("{}-31", ym);
    let br_filter = q
        .branch
        .or(q.branch_id)
        .unwrap_or_default()
        .trim()
        .to_uppercase();
    let kw = q.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let (kw_phone_bidx, kw_phone_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(&kw);

    let where_sql = "
        FROM driver_leave_periods l
        JOIN driver_profiles d ON d.id = l.driver_id
        JOIN accounts a ON a.id = d.account_id
        LEFT JOIN branches b ON b.id = d.branch_id
        WHERE (? = '' OR l.driver_id = ?)
          AND NOT (l.to_date < ? OR l.from_date > ?)
          AND (? = '' OR UPPER(b.code) = ? OR UPPER(d.branch_id) = ?)
          AND (? = ''
               OR LOWER(a.full_name) LIKE ?
               OR LOWER(a.phone) LIKE ?
               OR a.phone_bidx = ?
               OR a.phone_last4_bidx = ?
               OR LOWER(l.note) LIKE ?)
    ";

    let total: i64 = crate::db::query_scalar(&format!("SELECT COUNT(*) {}", where_sql))
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&from_prefix)
        .bind(&to_prefix)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_phone_bidx)
        .bind(&kw_phone_l4)
        .bind(&kw_like)
        .fetch_one(&state.db)
        .await?;

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let rows = crate::db::query(&format!(
        "SELECT l.id, l.driver_id, a.full_name AS driver_name, a.phone AS driver_phone,
                COALESCE(b.code, 'HN') AS branch_code,
                l.from_date, l.to_date, l.session, l.leave_type, l.note
         {}
         ORDER BY REPLACE(l.created_at, 'T', ' ') DESC, l.from_date DESC, LENGTH(l.id) DESC, l.id DESC
         LIMIT ? OFFSET ?",
        where_sql
    ))
    .bind(&scoped_driver_id)
    .bind(&scoped_driver_id)
    .bind(&from_prefix)
    .bind(&to_prefix)
    .bind(&br_filter)
    .bind(&br_filter)
    .bind(&br_filter)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_phone_bidx)
    .bind(&kw_phone_l4)
    .bind(&kw_like)
    .bind(per_page)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let items: Vec<DriverLeaveItemDto> = rows
        .into_iter()
        .map(|lv| {
            build_leave_item(
                &today_iso,
                lv.get("id"),
                lv.get("driver_id"),
                lv.get("driver_name"),
                crate::domain::crypto_vault::decrypt_phone(&lv.get::<String, _>("driver_phone")),
                lv.get("branch_code"),
                lv.get("from_date"),
                lv.get("to_date"),
                lv.get("session"),
                lv.get("leave_type"),
                lv.get("note"),
            )
        })
        .collect();

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page
    })))
}

#[derive(Deserialize)]
pub struct UpsertDriverReq {
    pub full_name: String,
    pub phone: String,
    pub email: String,
    pub password: Option<String>,
    pub branch_id: String,
    pub license_class: String,
    pub spoken_langs: Vec<String>,
    pub ui_lang: Option<String>,
    pub default_vehicle_id: Option<String>,
    pub avatar_url: Option<String>,
    pub status: Option<String>,
}

/// Validates and sanitizes an optional Driver ID card portrait (`avatar_url`):
/// - `None` -> `Ok(None)` (caller omitted field; preserve existing DB value on update)
/// - `Some("")` -> `Ok(Some(""))` (caller explicitly cleared the ID photo)
/// - `Some(url_or_data)` -> allows S3-backed `/api/v1/drivers/avatars/...`, `/drivers/avatars/...`,
///   `http(s)://...`, `/releases/...`, or raster `data:image/(jpeg|jpg|png|webp);base64,...` up to 450 KB,
///   blocking SVG (`image/svg+xml`) and `javascript:` URIs.
pub fn sanitize_driver_avatar_url(raw: Option<&str>) -> Result<Option<String>, ApiError> {
    let Some(val) = raw else {
        return Ok(None);
    };
    let trimmed = val.trim();
    if trimmed.is_empty() {
        return Ok(Some(String::new()));
    }
    if trimmed.len() > 450_000 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Ảnh thẻ tài xế vượt quá dung lượng cho phép (tối đa ~330 KB sau nén).",
        ));
    }
    let lower = trimmed.to_ascii_lowercase();
    let is_safe_raster_data = (lower.starts_with("data:image/jpeg;base64,")
        || lower.starts_with("data:image/jpg;base64,")
        || lower.starts_with("data:image/png;base64,")
        || lower.starts_with("data:image/webp;base64,"))
        && !lower.contains("<svg")
        && !lower.contains("javascript:");
    let is_safe_http_or_rel = (lower.starts_with("https://")
        || lower.starts_with("http://")
        || lower.starts_with("/api/v1/drivers/avatars/")
        || lower.starts_with("/drivers/avatars/")
        || lower.starts_with("/releases/"))
        && !lower.contains("javascript:")
        && !lower.contains("<svg");
    if !is_safe_raster_data && !is_safe_http_or_rel {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Định dạng ảnh thẻ không hợp lệ (chỉ chấp nhận JPG, PNG hoặc WEBP).",
        ));
    }
    Ok(Some(trimmed.to_string()))
}

const MAX_DRIVER_AVATAR_UPLOAD_BYTES: usize = 12 * 1024 * 1024;

#[derive(Deserialize, Default)]
struct AvatarUploadQuery {
    driver_id: Option<String>,
}

#[derive(Deserialize)]
struct Base64AvatarUploadReq {
    file_name: Option<String>,
    content_type: Option<String>,
    data_base64: String,
    driver_id: Option<String>,
}

#[derive(Serialize, Clone)]
pub struct DriverAvatarUploadRes {
    pub avatar_url: String,
    pub avatar_path: String,
    pub file_name: String,
    pub s3_uri: String,
    pub s3_bucket: String,
    pub s3_key: String,
    pub storage_backend: String,
    pub content_type: String,
    pub size_bytes: i64,
}

pub fn is_safe_driver_avatar_filename(file_name: &str) -> bool {
    let trimmed = file_name.trim();
    if !trimmed.starts_with("DRVAV-") || trimmed.len() > 96 {
        return false;
    }
    if trimmed.contains('/') || trimmed.contains('\\') || trimmed.contains("..") {
        return false;
    }
    let Some((stem, ext)) = trimmed.rsplit_once('.') else {
        return false;
    };
    let ext_low = ext.to_ascii_lowercase();
    if !matches!(ext_low.as_str(), "jpg" | "jpeg" | "png" | "webp") {
        return false;
    }
    stem.len() > 6
        && stem
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || c == '-' || c == '_')
}

fn extract_s3_avatar_key_from_url(url: &str) -> Option<String> {
    let trimmed = url.trim();
    for marker in ["/api/v1/drivers/avatars/", "/drivers/avatars/"] {
        if let Some(idx) = trimmed.find(marker) {
            let fname = trimmed[idx + marker.len()..]
                .split(['?', '#'])
                .next()
                .unwrap_or("")
                .trim();
            if is_safe_driver_avatar_filename(fname) {
                return Some(format!("driver-avatars/{}", fname));
            }
        }
    }
    None
}

fn extract_request_public_origin(headers: &HeaderMap) -> Option<String> {
    if let Ok(explicit) = env::var("PUBLIC_API_ORIGIN") {
        let clean = explicit.trim().trim_end_matches('/');
        if clean.starts_with("http://") || clean.starts_with("https://") {
            return Some(clean.to_string());
        }
    }
    let host = headers
        .get("x-forwarded-host")
        .or_else(|| headers.get(HOST))
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.split(',').next())
        .map(str::trim)
        .filter(|s| !s.is_empty())?;
    let forwarded_proto = headers
        .get("x-forwarded-proto")
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.split(',').next())
        .map(str::trim)
        .filter(|s| matches!(*s, "http" | "https"));
    let scheme = forwarded_proto.unwrap_or_else(|| {
        if host.starts_with("localhost") || host.starts_with("127.0.0.1") {
            "http"
        } else {
            "https"
        }
    });
    Some(format!("{}://{}", scheme, host))
}

fn classify_and_validate_avatar_bytes(
    raw_name: &str,
    declared_mime: Option<&str>,
    bytes: &[u8],
) -> Result<(&'static str, &'static str, bool), ApiError> {
    if bytes.is_empty() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Tệp ảnh thẻ tải lên đang trống (0 byte).",
        ));
    }
    if bytes.len() > MAX_DRIVER_AVATAR_UPLOAD_BYTES {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Tệp ảnh gốc vượt quá giới hạn 12 MB.",
        ));
    }

    let head_ascii = String::from_utf8_lossy(&bytes[..bytes.len().min(256)]).to_ascii_lowercase();
    let mime_low = declared_mime
        .unwrap_or("")
        .split(';')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();
    if mime_low.contains("svg") || head_ascii.contains("<svg") || head_ascii.contains("<!doctype html") {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Không chấp nhận tệp SVG/HTML làm ảnh thẻ (chỉ hỗ trợ JPG, PNG, WEBP).",
        ));
    }

    // 1. Magic-byte inspection
    if bytes.len() >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF {
        return Ok(("jpg", "image/jpeg", false));
    }
    if bytes.len() >= 8 && &bytes[0..8] == b"\x89PNG\r\n\x1a\n" {
        return Ok(("png", "image/png", false));
    }
    if bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        return Ok(("webp", "image/webp", false));
    }
    if bytes.len() >= 12 && &bytes[4..8] == b"ftyp" {
        let brand = &bytes[8..12];
        if matches!(
            brand,
            b"heic" | b"heix" | b"hevc" | b"hevx" | b"mif1" | b"msf1" | b"heim" | b"heis"
        ) {
            return Ok(("jpg", "image/jpeg", true));
        }
    }

    // 2. Declared raster MIME / extension fallback (blocks non-raster extensions)
    let lower_name = raw_name.trim().to_ascii_lowercase();
    if mime_low == "image/jpeg"
        || mime_low == "image/jpg"
        || lower_name.ends_with(".jpg")
        || lower_name.ends_with(".jpeg")
    {
        return Ok(("jpg", "image/jpeg", false));
    }
    if mime_low == "image/png" || lower_name.ends_with(".png") {
        return Ok(("png", "image/png", false));
    }
    if mime_low == "image/webp" || lower_name.ends_with(".webp") {
        return Ok(("webp", "image/webp", false));
    }

    Err(ApiError::bad_request_detail(
        "MSG-COM-E01",
        "Định dạng ảnh thẻ không hợp lệ (chỉ hỗ trợ JPG, PNG hoặc WEBP).",
    ))
}

async fn store_driver_avatar_bytes_on_s3(
    raw_name: &str,
    declared_mime: Option<&str>,
    bytes: &[u8],
    public_origin: Option<&str>,
) -> Result<DriverAvatarUploadRes, ApiError> {
    let (ext, content_type, is_heic) =
        classify_and_validate_avatar_bytes(raw_name, declared_mime, bytes)?;
    let final_bytes: Vec<u8> = if is_heic {
        try_convert_heic_to_jpeg_preview(bytes)
            .await
            .ok_or_else(|| {
                ApiError::bad_request_detail(
                    "MSG-COM-E01",
                    "Vui lòng chọn ảnh thẻ định dạng JPG, PNG hoặc WEBP.",
                )
            })?
    } else {
        bytes.to_vec()
    };

    let file_name = format!("DRVAV-{}.{}", Uuid::new_v4(), ext);
    let s3_key = format!("driver-avatars/{}", file_name);
    let s3_cfg = ChatS3Config::from_env();
    let storage_backend = s3_cfg
        .put_object(&s3_key, content_type, &final_bytes)
        .await?;

    let avatar_path = format!("/api/v1/drivers/avatars/{}", file_name);
    let avatar_url = match public_origin.filter(|o| !o.trim().is_empty()) {
        Some(origin) => format!("{}{}", origin.trim_end_matches('/'), avatar_path),
        None => avatar_path.clone(),
    };
    let s3_uri = format!("s3://{}/{}", s3_cfg.bucket, s3_key);

    Ok(DriverAvatarUploadRes {
        avatar_url,
        avatar_path,
        file_name,
        s3_uri,
        s3_bucket: s3_cfg.bucket,
        s3_key,
        storage_backend: storage_backend.to_string(),
        content_type: content_type.to_string(),
        size_bytes: final_bytes.len() as i64,
    })
}

async fn resolve_or_promote_driver_avatar_to_s3(
    raw: Option<&str>,
    public_origin: Option<&str>,
) -> Result<Option<String>, ApiError> {
    let sanitized = sanitize_driver_avatar_url(raw)?;
    let Some(val) = sanitized else {
        return Ok(None);
    };
    if val.is_empty() {
        return Ok(Some(String::new()));
    }
    if val.to_ascii_lowercase().starts_with("data:image/") {
        if let Some((meta, b64)) = val.split_once(',') {
            let mime = meta
                .strip_prefix("data:")
                .and_then(|m| m.split(';').next())
                .unwrap_or("image/jpeg");
            let cleaned_b64: String = b64.chars().filter(|c| !c.is_whitespace()).collect();
            let decoded = base64::engine::general_purpose::STANDARD
                .decode(cleaned_b64)
                .map_err(|_| {
                    ApiError::bad_request_detail("MSG-COM-E01", "Dữ liệu ảnh Base64 không hợp lệ.")
                })?;
            let uploaded = store_driver_avatar_bytes_on_s3(
                "driver-avatar.jpg",
                Some(mime),
                &decoded,
                public_origin,
            )
            .await?;
            return Ok(Some(uploaded.avatar_url));
        }
    }
    Ok(Some(val))
}

async fn upload_driver_avatar(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<AvatarUploadQuery>,
    headers: HeaderMap,
    req: axum::extract::Request,
) -> Result<Json<SuccessEnvelope<DriverAvatarUploadRes>>, ApiError> {
    auth.require_admin()?;
    let public_origin = extract_request_public_origin(&headers);
    let ct_header = headers
        .get(CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_ascii_lowercase();

    let (raw_file_name, declared_mime, file_bytes, body_driver_id) =
        if ct_header.starts_with("multipart/form-data") {
            use axum::extract::FromRequest;
            let mut mp = Multipart::from_request(req, &state)
                .await
                .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?;
            let mut fname = String::from("driver-avatar.jpg");
            let mut fmime: Option<String> = None;
            let mut fbytes: Vec<u8> = Vec::new();
            let mut drv_id_opt: Option<String> = None;

            while let Some(field) = mp
                .next_field()
                .await
                .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?
            {
                match field.name().unwrap_or("") {
                    "file" => {
                        if let Some(n) = field.file_name() {
                            fname = n.to_string();
                        }
                        fmime = field.content_type().map(|s| s.to_string());
                        let b: Bytes = field
                            .bytes()
                            .await
                            .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?;
                        fbytes = b.to_vec();
                    }
                    "driver_id" => {
                        if let Ok(txt) = field.text().await {
                            let t = txt.trim().to_string();
                            if !t.is_empty() {
                                drv_id_opt = Some(t);
                            }
                        }
                    }
                    _ => {}
                }
            }
            (fname, fmime, fbytes, drv_id_opt)
        } else {
            use axum::extract::FromRequest;
            let Json(body) = Json::<Base64AvatarUploadReq>::from_request(req, &state)
                .await
                .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?;
            let raw_b64 = body
                .data_base64
                .split_once(',')
                .map(|(_, b64)| b64)
                .unwrap_or(body.data_base64.as_str())
                .trim();
            let cleaned: String = raw_b64.chars().filter(|c| !c.is_whitespace()).collect();
            let decoded = base64::engine::general_purpose::STANDARD
                .decode(cleaned)
                .map_err(|_| {
                    ApiError::bad_request_detail("MSG-COM-E01", "Dữ liệu tệp Base64 không hợp lệ.")
                })?;
            (
                body.file_name.unwrap_or_else(|| "driver-avatar.jpg".to_string()),
                body.content_type,
                decoded,
                body.driver_id,
            )
        };

    let uploaded = store_driver_avatar_bytes_on_s3(
        &raw_file_name,
        declared_mime.as_deref(),
        &file_bytes,
        public_origin.as_deref(),
    )
    .await?;

    // If uploading directly for an existing driver profile, persist the S3 link immediately
    // and clean up any superseded S3 avatar object so the change is never lost!
    if let Some(target_drv_id) = body_driver_id
        .or(q.driver_id)
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
    {
        let prev_avatar: Option<String> = crate::db::query_scalar(
            "SELECT COALESCE(avatar_url, '') FROM driver_profiles WHERE id = ?",
        )
        .bind(&target_drv_id)
        .fetch_optional(&state.db)
        .await?;

        if prev_avatar.is_some() {
            crate::db::query("UPDATE driver_profiles SET avatar_url = ? WHERE id = ?")
                .bind(&uploaded.avatar_url)
                .bind(&target_drv_id)
                .execute(&state.db)
                .await?;

            if let Some(old_key) = prev_avatar
                .as_deref()
                .and_then(extract_s3_avatar_key_from_url)
                .filter(|k| k != &uploaded.s3_key)
            {
                let cfg = ChatS3Config::from_env();
                let _ = cfg.delete_object(cfg.storage_backend_name(), &old_key).await;
            }

            let _ = state.ws_tx.send(WsEvent::StateSynced {
                collection: "drivers".to_string(),
            });
        }
    }

    Ok(api_ok(uploaded))
}

async fn serve_driver_avatar(Path(file_name): Path<String>) -> Result<Response, ApiError> {
    let clean_name = file_name.trim();
    if !is_safe_driver_avatar_filename(clean_name) {
        return Err(ApiError::not_found("Driver avatar not found"));
    }
    let s3_key = format!("driver-avatars/{}", clean_name);
    let cfg = ChatS3Config::from_env();
    let bytes = if cfg.is_remote_s3_configured() {
        match cfg.get_object("S3", &s3_key).await {
            Ok(b) => b,
            Err(_) => cfg.get_object("S3_LOCAL_COMPAT", &s3_key).await?,
        }
    } else {
        cfg.get_object("S3_LOCAL_COMPAT", &s3_key).await?
    };

    let content_type = if clean_name.to_ascii_lowercase().ends_with(".png") {
        "image/png"
    } else if clean_name.to_ascii_lowercase().ends_with(".webp") {
        "image/webp"
    } else {
        "image/jpeg"
    };

    Response::builder()
        .status(StatusCode::OK)
        .header(CONTENT_TYPE, content_type)
        .header(CACHE_CONTROL, "public, max-age=31536000, immutable")
        .header(X_CONTENT_TYPE_OPTIONS, "nosniff")
        .header(CONTENT_SECURITY_POLICY, "default-src 'none'; sandbox")
        .header("Cross-Origin-Resource-Policy", "cross-origin")
        .header(ACCESS_CONTROL_ALLOW_ORIGIN, "*")
        .body(Body::from(bytes))
        .map_err(ApiError::internal)
}

async fn create_driver(
    State(state): State<AppState>,
    auth: AuthUser,
    headers: HeaderMap,
    Json(req): Json<UpsertDriverReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let public_origin = extract_request_public_origin(&headers);
    if req.full_name.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let phone = normalize_phone(&req.phone)?;
    let email = normalize_email(&req.email)?;
    ensure_account_unique(&state.db, None, &phone, &email, None).await?;

    let init_pw = match req.password.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        Some(custom) => custom.to_string(),
        None => crate::domain::validation::generate_initial_password(),
    };
    validate_password_level1(&init_pw)?;
    let pw_hash = hash_password(&init_pw)?;

    let lic = req.license_class.trim().to_uppercase();
    if let Some(ref vid) = req.default_vehicle_id {
        if !vid.trim().is_empty() {
            let vmin: Option<String> =
                crate::db::query_scalar("SELECT min_license FROM vehicles WHERE id = ?")
                    .bind(vid)
                    .fetch_optional(&state.db)
                    .await?;
            if let Some(vm) = vmin {
                ensure_driver_license(&lic, &vm)?;
            }
        }
    }

    let acc_id = crate::domain::compact_ids::next_account_id_for_role(&state.db, "R02").await?;
    let drv_id =
        crate::domain::compact_ids::next_compact_entity_id(&state.db, "driver_profiles", "D", 2)
            .await?;
    let branch_id = resolve_branch_id(&state.db, Some(&req.branch_id)).await?;
    let ui_lang = match req.ui_lang.as_deref() {
        Some("ja") => "ja",
        Some("en") => "en",
        _ => "vi",
    };
    let langs_csv = if req.spoken_langs.is_empty() {
        "VI".to_string()
    } else {
        req.spoken_langs.join(",").to_uppercase()
    };

    let enc_phone = crate::domain::crypto_vault::encrypt_phone(&phone)?;
    let p_bidx = crate::domain::crypto_vault::phone_blind_index(&phone);
    let p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(&phone);

    crate::db::query(
        "INSERT INTO accounts (id, role, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name, branch_id, ui_lang, status)
         VALUES (?, 'R02', ?, NULLIF(?, ''), NULLIF(?, ''), ?, ?, ?, ?, ?, 'ACTIVE')",
    )
    .bind(&acc_id)
    .bind(&enc_phone)
    .bind(&p_bidx)
    .bind(&p_l4_bidx)
    .bind(&email)
    .bind(&pw_hash)
    .bind(req.full_name.trim())
    .bind(&branch_id)
    .bind(ui_lang)
    .execute(&state.db)
    .await?;

    let avatar_url =
        resolve_or_promote_driver_avatar_to_s3(req.avatar_url.as_deref(), public_origin.as_deref())
            .await?
            .unwrap_or_default();

    crate::db::query(
        "INSERT INTO driver_profiles (id, account_id, branch_id, license_class, spoken_langs_csv, default_vehicle_id, avatar_url)
         VALUES (?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&drv_id)
    .bind(&acc_id)
    .bind(&branch_id)
    .bind(&lic)
    .bind(&langs_csv)
    .bind(req.default_vehicle_id.as_deref().filter(|s| !s.trim().is_empty()))
    .bind(&avatar_url)
    .execute(&state.db)
    .await?;

    let login_key = format!("{} / {}", phone, email);
    let mail = send_and_log_email(
        &state.db,
        "EML_AUTH_003",
        &email,
        ui_lang,
        &acc_id,
        &[
            ("full_name", req.full_name.trim()),
            ("login_key", &login_key),
            ("temp_password", &init_pw),
        ],
    )
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "driver_id": drv_id,
            "account_id": acc_id,
            "email_delivery_status": mail.delivery_status,
            "recipient_email": email
        }),
    ))
}

async fn update_driver(
    State(state): State<AppState>,
    auth: AuthUser,
    headers: HeaderMap,
    Path(driver_id): Path<String>,
    Json(req): Json<UpsertDriverReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let public_origin = extract_request_public_origin(&headers);
    let prev_row = crate::db::query(
        "SELECT account_id, COALESCE(avatar_url, '') AS avatar_url FROM driver_profiles WHERE id = ?",
    )
    .bind(&driver_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Driver not found"))?;
    let acc_id: String = prev_row.get("account_id");
    let prev_avatar_url: String = prev_row.get("avatar_url");

    let phone = normalize_phone(&req.phone)?;
    let email = normalize_email(&req.email)?;
    ensure_account_unique(&state.db, None, &phone, &email, Some(&acc_id)).await?;

    let lic = req.license_class.trim().to_uppercase();
    if let Some(ref vid) = req.default_vehicle_id {
        if !vid.trim().is_empty() {
            let vmin: Option<String> =
                crate::db::query_scalar("SELECT min_license FROM vehicles WHERE id = ?")
                    .bind(vid)
                    .fetch_optional(&state.db)
                    .await?;
            if let Some(vm) = vmin {
                ensure_driver_license(&lic, &vm)?;
            }
        }
    }

    let cur_status: String =
        crate::db::query_scalar("SELECT status FROM accounts WHERE id = ?")
            .bind(&acc_id)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or_else(|| "ACTIVE".to_string());
    let status = match req.status.as_deref().map(|s| s.trim().to_uppercase()).as_deref() {
        Some("LOCKED") => "LOCKED",
        Some("ACTIVE") => "ACTIVE",
        _ => cur_status.as_str(),
    };
    let branch_id = resolve_branch_id(&state.db, Some(&req.branch_id)).await?;
    let ui_lang = match req.ui_lang.as_deref() {
        Some("ja") => "ja",
        Some("en") => "en",
        _ => "vi",
    };

    let enc_phone = crate::domain::crypto_vault::encrypt_phone(&phone)?;
    let p_bidx = crate::domain::crypto_vault::phone_blind_index(&phone);
    let p_l4_bidx = crate::domain::crypto_vault::phone_last4_blind_index(&phone);

    crate::db::query(
        "UPDATE accounts SET full_name = ?, phone = ?, phone_bidx = NULLIF(?, ''), phone_last4_bidx = NULLIF(?, ''), email = ?, branch_id = ?, ui_lang = ?, status = ? WHERE id = ?",
    )
    .bind(req.full_name.trim())
    .bind(&enc_phone)
    .bind(&p_bidx)
    .bind(&p_l4_bidx)
    .bind(&email)
    .bind(&branch_id)
    .bind(ui_lang)
    .bind(status)
    .bind(&acc_id)
    .execute(&state.db)
    .await?;

    if let Some(ref pw) = req.password {
        if !pw.is_empty() {
            validate_password_level1(pw)?;
            let h = hash_password(pw)?;
            crate::db::query("UPDATE accounts SET password_hash = ? WHERE id = ?")
                .bind(&h)
                .bind(&acc_id)
                .execute(&state.db)
                .await?;
        }
    }

    let sanitized_avatar_opt =
        resolve_or_promote_driver_avatar_to_s3(req.avatar_url.as_deref(), public_origin.as_deref())
            .await?;
    let langs_csv = req.spoken_langs.join(",").to_uppercase();
    crate::db::query(
        "UPDATE driver_profiles
         SET branch_id = ?, license_class = ?, spoken_langs_csv = ?, default_vehicle_id = ?,
             avatar_url = COALESCE(?, avatar_url)
         WHERE id = ?",
    )
    .bind(&branch_id)
    .bind(&lic)
    .bind(&langs_csv)
    .bind(req.default_vehicle_id.as_deref().filter(|s| !s.trim().is_empty()))
    .bind(sanitized_avatar_opt.as_deref())
    .bind(&driver_id)
    .execute(&state.db)
    .await?;

    if let Some(ref next_av) = sanitized_avatar_opt {
        if let Some(old_key) = extract_s3_avatar_key_from_url(&prev_avatar_url) {
            let next_key = extract_s3_avatar_key_from_url(next_av);
            if next_key.as_deref() != Some(old_key.as_str()) {
                let cfg = ChatS3Config::from_env();
                let _ = cfg.delete_object(cfg.storage_backend_name(), &old_key).await;
            }
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "driver_id": driver_id }),
    ))
}

#[derive(Deserialize)]
pub struct AddLeaveReq {
    pub from_date: String,
    pub to_date: String,
    pub session: Option<String>,
    pub leave_type: Option<String>,
    pub note: Option<String>,
}

async fn add_driver_leave(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(driver_id): Path<String>,
    Json(req): Json<AddLeaveReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    validate_date_range(&req.from_date, &req.to_date)?;
    let session = match req.session.as_deref().map(|s| s.to_uppercase()).as_deref() {
        Some("AM") => "AM",
        Some("PM") => "PM",
        _ => "ALL",
    };
    let ltype = match req.leave_type.as_deref().map(|s| s.to_uppercase()).as_deref() {
        Some("SICK") => "SICK",
        Some("PERSONAL") => "PERSONAL",
        Some("COMP") => "COMP",
        _ => "ANNUAL",
    };

    let id = format!("LV-{}", Uuid::new_v4());
    crate::db::query(
        "INSERT INTO driver_leave_periods (id, driver_id, from_date, to_date, session, leave_type, note)
         VALUES (?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&driver_id)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .bind(session)
    .bind(ltype)
    .bind(req.note.as_deref().unwrap_or(""))
    .execute(&state.db)
    .await?;

    let impacted_rows = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.start_date, b.start_time, b.end_time,
                b.route_vi, b.customer_profile_id, b.requester_account_id,
                COALESCE(da.full_name, '') AS driver_name
         FROM bookings b
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE b.driver_id = ?
           AND b.status = 'CONFIRMED'
           AND NOT (b.end_date < ? OR b.start_date > ?)",
    )
    .bind(&driver_id)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .fetch_all(&state.db)
    .await?;

    let affected = crate::db::query(
        "UPDATE bookings
         SET status = 'NEED_SUB', color_state = 'YELLOW', is_substitute_bu = 1
         WHERE driver_id = ?
           AND status = 'CONFIRMED'
           AND NOT (end_date < ? OR start_date > ?)",
    )
    .bind(&driver_id)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .execute(&state.db)
    .await?
    .rows_affected();

    if affected > 0 {
        let dname_lbl: String = impacted_rows
            .first()
            .map(|r| r.get::<String, _>("driver_name"))
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| driver_id.clone());
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!(
            "⚠️ Tài xế {} nghỉ phép — {} chuyến cần tài xế BU",
            dname_lbl, affected
        );
        let _ = crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'DRIVER_LEAVE', ?, ?, ?, ?, ?, ?, '/dispatch', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("⚠️ 運転手 {} 休暇 — {}件の代替手配が必要", dname_lbl, affected))
        .bind(format!("⚠️ Driver {} on leave — {} trips need BU", dname_lbl, affected))
        .bind(format!("{} → {} · Ca {}", req.from_date, req.to_date, session))
        .bind(format!("{} → {} · {}", req.from_date, req.to_date, session))
        .bind(format!("{} -> {} · {}", req.from_date, req.to_date, session))
        .bind(format!("LEAVE_BU:{}", id))
        .execute(&state.db)
        .await;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "DRIVER_LEAVE".to_string(),
            title_vi,
        });

        for r in &impacted_rows {
            let bid: String = r.get("id");
            let bno: String = r.get("booking_no");
            let pname: String = r.get("passenger_name");
            let sdate: String = r.get("start_date");
            let st: String = r.get("start_time");
            let et: String = r.get("end_time");
            let rvi: String = r.get("route_vi");
            let cprof: Option<String> = r.get("customer_profile_id");
            let req_acc: Option<String> = r.get("requester_account_id");

            if cprof.is_some() || req_acc.is_some() {
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "NEED_SUB",
                        severity: "WARNING",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("⚠️ Đang bố trí tài xế thay thế BU (#{})", bno),
                        title_ja: format!("⚠️ 代替ドライバー（BU）を手配中です（#{}）", bno),
                        title_en: format!("⚠️ Arranging substitute driver BU (#{})", bno),
                        body_vi: format!(
                            "Tài xế {} có lịch nghỉ phép. Điều phối NORI đang bố trí tài xế thay thế cho chuyến {} ({}–{}) · {}.",
                            dname_lbl, sdate, st, et, rvi
                        ),
                        body_ja: format!(
                            "担当運転手 {} の休暇に伴い、{}（{}–{}）· {} の代替ドライバーを手配中です。",
                            dname_lbl, sdate, st, et, rvi
                        ),
                        body_en: format!(
                            "Driver {} is on scheduled leave. NORI Dispatch is assigning a substitute for {} ({}–{}) · {}.",
                            dname_lbl, sdate, st, et, rvi
                        ),
                    },
                )
                .await;
            }

            crate::routes::notifications::push_app_notification(
                &state,
                crate::routes::notifications::NewAppNotifParams {
                    custom_id: None,
                    target_role: "DRIVER",
                    target_account_id: None,
                    target_customer_profile_id: None,
                    target_driver_id: Some(&driver_id),
                    notif_kind: "NEED_SUB",
                    severity: "INFO",
                    booking_id: Some(&bid),
                    booking_no: &bno,
                    title_vi: format!("📋 Đã ghi nhận nghỉ phép — Chờ bàn giao ca #{}", bno),
                    title_ja: format!("📋 休暇登録完了 — シフト引継待ち（#{}）", bno),
                    title_en: format!("📋 Leave recorded — Awaiting shift handover (#{})", bno),
                    body_vi: format!(
                        "Ca đón {} ngày {} ({}–{}) đã chuyển sang danh sách chờ Điều phối gán tài xế BU.",
                        pname, sdate, st, et
                    ),
                    body_ja: format!(
                        "{}様 {}（{}–{}）の運行は代替ドライバー割当待ちに移行しました。",
                        pname, sdate, st, et
                    ),
                    body_en: format!(
                        "Shift for {} on {} ({}–{}) is queued for BU substitute assignment.",
                        pname, sdate, st, et
                    ),
                },
            )
            .await;
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });
    if affected > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "leave_id": id,
            "affected_bookings_flagged_need_sub": affected
        }),
    ))
}

#[derive(Deserialize)]
pub struct BatchDeleteLeavesReq {
    pub ids: Vec<String>,
}

async fn remove_driver_leave(
    State(state): State<AppState>,
    auth: AuthUser,
    Path((driver_id, leave_id)): Path<(String, String)>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("DELETE FROM driver_leave_periods WHERE id = ? AND driver_id = ?")
        .bind(&leave_id)
        .bind(&driver_id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "deleted": leave_id }),
    ))
}

async fn batch_remove_driver_leaves(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(driver_id): Path<String>,
    Json(req): Json<BatchDeleteLeavesReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let mut ids: Vec<String> = Vec::new();
    for raw in req.ids {
        let s = raw.trim().to_string();
        if !s.is_empty() && !ids.contains(&s) {
            ids.push(s);
        }
    }
    if ids.is_empty() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E02",
            "Danh sách kỳ nghỉ cần xóa không được để trống.",
        ));
    }
    let mut deleted_ids = Vec::with_capacity(ids.len());
    for lid in &ids {
        let res = crate::db::query("DELETE FROM driver_leave_periods WHERE id = ? AND driver_id = ?")
            .bind(lid)
            .bind(&driver_id)
            .execute(&state.db)
            .await?;
        if res.rows_affected() > 0 {
            deleted_ids.push(lid.clone());
        }
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "deleted_count": deleted_ids.len(),
            "deleted_ids": deleted_ids,
        }),
    ))
}

async fn batch_remove_leaves_global(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<BatchDeleteLeavesReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let mut ids: Vec<String> = Vec::new();
    for raw in req.ids {
        let s = raw.trim().to_string();
        if !s.is_empty() && !ids.contains(&s) {
            ids.push(s);
        }
    }
    if ids.is_empty() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E02",
            "Danh sách kỳ nghỉ cần xóa không được để trống.",
        ));
    }
    let mut deleted_ids = Vec::with_capacity(ids.len());
    for lid in &ids {
        let res = crate::db::query("DELETE FROM driver_leave_periods WHERE id = ?")
            .bind(lid)
            .execute(&state.db)
            .await?;
        if res.rows_affected() > 0 {
            deleted_ids.push(lid.clone());
        }
    }
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "drivers".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "deleted_count": deleted_ids.len(),
            "deleted_ids": deleted_ids,
        }),
    ))
}

#[cfg(test)]
mod tests {
    use super::{is_safe_driver_avatar_filename, sanitize_driver_avatar_url};

    #[test]
    fn driver_avatar_url_allows_safe_raster_and_blocks_svg_or_oversized() {
        assert_eq!(sanitize_driver_avatar_url(None).unwrap(), None);
        assert_eq!(
            sanitize_driver_avatar_url(Some("   ")).unwrap(),
            Some(String::new())
        );
        let s3_rel = "/api/v1/drivers/avatars/DRVAV-550e8400-e29b-41d4-a716-446655440000.jpg";
        assert_eq!(
            sanitize_driver_avatar_url(Some(s3_rel)).unwrap(),
            Some(s3_rel.to_string())
        );
        assert!(is_safe_driver_avatar_filename(
            "DRVAV-550e8400-e29b-41d4-a716-446655440000.jpg"
        ));
        assert!(!is_safe_driver_avatar_filename("../DRVAV-evil.jpg"));
        assert!(!is_safe_driver_avatar_filename("DRVAV-evil.svg"));
        let sample_jpeg = "data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/";
        assert_eq!(
            sanitize_driver_avatar_url(Some(sample_jpeg)).unwrap(),
            Some(sample_jpeg.to_string())
        );
        let sample_png = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAUA";
        assert_eq!(
            sanitize_driver_avatar_url(Some(sample_png)).unwrap(),
            Some(sample_png.to_string())
        );
        // Reject SVG XSS vector and javascript: URIs
        assert!(sanitize_driver_avatar_url(Some("data:image/svg+xml;base64,PHN2Zz4=")).is_err());
        assert!(sanitize_driver_avatar_url(Some("javascript:alert(1)")).is_err());
        // Reject payloads over 450 KB
        let huge = format!("data:image/jpeg;base64,{}", "A".repeat(450_010));
        assert!(sanitize_driver_avatar_url(Some(&huge)).is_err());
    }
}
