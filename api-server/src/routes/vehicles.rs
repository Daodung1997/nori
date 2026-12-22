use axum::{
    extract::{Path, Query, State},
    routing::{delete, get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sqlx::Row;
use uuid::Uuid;

use crate::{
    auth_guard::AuthUser,
    domain::validation::{resolve_branch_id, suggested_min_license, validate_date_range},
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/vehicles", get(list_vehicles).post(create_vehicle))
        .route("/vehicles/{id}", get(get_vehicle).put(update_vehicle))
        .route("/vehicles/{id}/maintenance", post(add_maintenance))
        .route(
            "/vehicles/{id}/maintenance/{maint_id}",
            delete(remove_maintenance),
        )
        .route("/vehicles/{id}/warmup", post(schedule_warmup))
        .route(
            "/vehicles/{id}/renew-inspection",
            post(renew_vehicle_inspection),
        )
}

#[derive(Deserialize)]
pub struct VehicleQuery {
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub status: Option<String>, // ready | maint | idle | spare
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize, Clone)]
pub struct MaintPeriodItem {
    pub id: String,
    #[serde(rename = "type")]
    pub maint_kind: String,
    pub maint_type: String,
    pub from: String,
    pub to: String,
    pub note: String,
}

#[derive(Serialize)]
pub struct VehicleItemDto {
    pub id: String,
    pub branch: String,
    pub branch_id: String,
    pub plate: String,
    pub plate_no: String,
    pub model: String,
    pub model_name: String,
    pub seats: i64,
    #[serde(rename = "minLicense")]
    pub min_license: String,
    pub color_vi: String,
    pub color_ja: String,
    pub color_en: String,
    pub odo: i64,
    pub current_odo_km: i64,
    #[serde(rename = "idleDays")]
    pub idle_days: i64,
    pub needs_warmup: bool,
    pub paired_driver_id: Option<String>,
    pub paired_driver_name: Option<String>,
    pub paired_driver_phone: Option<String>,
    pub inspection_expiry_date: String,
    pub inspection_days_left: Option<i64>,
    pub inspection_status: String,
    pub active_maint: Option<MaintPeriodItem>,
    pub next_maint: Option<MaintPeriodItem>,
    #[serde(rename = "maintPeriods")]
    pub maint_periods: Vec<MaintPeriodItem>,
}

pub fn compute_inspection_status(expiry_iso: &str, today_iso: &str) -> (Option<i64>, String) {
    let exp_trim = expiry_iso.trim();
    if exp_trim.is_empty() {
        return (None, "UNSET".to_string());
    }
    let Ok(exp_d) = chrono::NaiveDate::parse_from_str(exp_trim, "%Y-%m-%d") else {
        return (None, "UNSET".to_string());
    };
    let Ok(today_d) = chrono::NaiveDate::parse_from_str(today_iso.trim(), "%Y-%m-%d") else {
        return (None, "UNSET".to_string());
    };
    let days_left = (exp_d - today_d).num_days();
    let status = if days_left <= 0 {
        "DUE"
    } else if days_left <= 30 {
        "EXPIRING_SOON"
    } else {
        "VALID"
    };
    (Some(days_left), status.to_string())
}

async fn ensure_vehicle_inspection_defaults(
    pool: &sqlx::PgPool,
    today_iso: &str,
) -> Result<(), ApiError> {
    let Ok(today_d) = chrono::NaiveDate::parse_from_str(today_iso.trim(), "%Y-%m-%d") else {
        return Ok(());
    };
    let unset_rows = crate::db::query(
        "SELECT id FROM vehicles WHERE COALESCE(inspection_expiry_date, '') = '' ORDER BY id ASC",
    )
    .fetch_all(pool)
    .await?;
    if unset_rows.is_empty() {
        return Ok(());
    }
    for r in unset_rows {
        let vid: String = r.get("id");
        let num_seed: i64 = vid
            .chars()
            .filter(|c| c.is_ascii_digit())
            .collect::<String>()
            .parse()
            .unwrap_or(1);
        let offset_days: i64 = match vid.as_str() {
            "V09" => -4, // Quá hạn đăng kiểm 4 ngày (Đánh đỏ)
            "V15" => 0,  // Đến hạn đăng kiểm hôm nay (Đánh đỏ)
            "V03" => 8,  // Còn 8 ngày (Cảnh báo trước 1 tháng)
            "V12" => 17, // Còn 17 ngày (Cảnh báo trước 1 tháng)
            "V18" => 26, // Còn 26 ngày (Cảnh báo trước 1 tháng)
            _ => 75 + ((num_seed * 29) % 260),
        };
        let exp_iso = (today_d + chrono::Duration::days(offset_days))
            .format("%Y-%m-%d")
            .to_string();
        crate::db::query(
            "UPDATE vehicles SET inspection_expiry_date = ? WHERE id = ? AND COALESCE(inspection_expiry_date, '') = ''",
        )
        .bind(&exp_iso)
        .bind(&vid)
        .execute(pool)
        .await?;
    }
    Ok(())
}

fn norm_maint_kind(raw: &str) -> String {
    match raw.to_uppercase().as_str() {
        "REGISTRY" => "Registry".to_string(),
        "REPAINT" => "Repaint".to_string(),
        _ => "Repair".to_string(),
    }
}

async fn hydrate_vehicle_item(
    state: &AppState,
    r: sqlx::postgres::PgRow,
    idle_threshold: i64,
) -> Result<VehicleItemDto, ApiError> {
    let vid: String = r.get("id");
    let today_iso = state.today_iso();
    let today = &today_iso;

    let maints: Vec<MaintPeriodItem> = crate::db::query(
        "SELECT id, maint_type, from_date, to_date, note
         FROM vehicle_maintenance_periods
         WHERE vehicle_id = ?
         ORDER BY REPLACE(created_at, 'T', ' ') DESC, from_date DESC, LENGTH(id) DESC, id DESC",
    )
    .bind(&vid)
    .fetch_all(&state.db)
    .await?
    .into_iter()
    .map(|m| {
        let mt: String = m.get("maint_type");
        MaintPeriodItem {
            id: m.get("id"),
            maint_kind: norm_maint_kind(&mt),
            maint_type: mt,
            from: m.get("from_date"),
            to: m.get("to_date"),
            note: m.get("note"),
        }
    })
    .collect();

    let active_maint = maints
        .iter()
        .find(|m| today.as_str() >= m.from.as_str() && today.as_str() <= m.to.as_str())
        .cloned();
    let next_maint = maints
        .iter()
        .find(|m| m.to.as_str() >= today.as_str())
        .cloned();

    let plate: String = r.get("plate_no");
    let model: String = r.get("model_name");
    let odo: i64 = r.get("current_odo_km");
    let idle_days: i64 = r.get("idle_days");
    let inspection_expiry_date: String = r
        .try_get::<String, _>("inspection_expiry_date")
        .unwrap_or_default();
    let (inspection_days_left, inspection_status) =
        compute_inspection_status(&inspection_expiry_date, today);

    Ok(VehicleItemDto {
        id: vid,
        branch: r.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
        branch_id: r.get("branch_id"),
        plate: plate.clone(),
        plate_no: plate,
        model: model.clone(),
        model_name: model,
        seats: r.get("seats"),
        min_license: r.get("min_license"),
        color_vi: r.get("color_vi"),
        color_ja: r.get("color_ja"),
        color_en: r.get("color_en"),
        odo,
        current_odo_km: odo,
        idle_days,
        needs_warmup: idle_days >= idle_threshold && active_maint.is_none(),
        paired_driver_id: r.get("paired_driver_id"),
        paired_driver_name: r.get("paired_driver_name"),
        paired_driver_phone: r.get("paired_driver_phone"),
        inspection_expiry_date,
        inspection_days_left,
        inspection_status,
        active_maint,
        next_maint,
        maint_periods: maints,
    })
}

async fn list_vehicles(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(query): Query<VehicleQuery>,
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
    let idle_threshold: i64 = crate::db::query_scalar::<_, String>(
        "SELECT config_value FROM system_configs WHERE config_key = 'vehicle_idle_threshold_days'",
    )
    .fetch_optional(&state.db)
    .await?
    .and_then(|s| s.parse().ok())
    .unwrap_or(5);

    let br_filter = query
        .branch
        .or(query.branch_id)
        .unwrap_or_default()
        .trim()
        .to_uppercase();
    let st_filter = query.status.unwrap_or_default().trim().to_lowercase();
    let kw = query.q.unwrap_or_default().trim().to_lowercase();
    let kw_like = format!("%{}%", kw);
    let today_iso = state.today_iso();
    let today = &today_iso;
    ensure_vehicle_inspection_defaults(&state.db, today).await?;
    let plus_30d_iso = chrono::NaiveDate::parse_from_str(today, "%Y-%m-%d")
        .map(|d| (d + chrono::Duration::days(30)).format("%Y-%m-%d").to_string())
        .unwrap_or_else(|_| today.clone());

    let where_sql = "
        FROM vehicles v
        LEFT JOIN branches b ON b.id = v.branch_id
        LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
        LEFT JOIN accounts a ON a.id = d.account_id
        WHERE (
               ? = ''
               OR v.id IN (
                   SELECT COALESCE(dp_s.default_vehicle_id, '') FROM driver_profiles dp_s WHERE dp_s.id = ?
                   UNION
                   SELECT COALESCE(dp_s.today_vehicle_id, '') FROM driver_profiles dp_s WHERE dp_s.id = ?
                   UNION
                   SELECT COALESCE(bk_s.vehicle_id, '') FROM bookings bk_s WHERE bk_s.driver_id = ?
               )
          )
          AND (? = '' OR UPPER(b.code) = ? OR UPPER(v.branch_id) = ?)
          AND (? = ''
               OR LOWER(v.plate_no) LIKE ?
               OR LOWER(v.model_name) LIKE ?
               OR LOWER(COALESCE(a.full_name, '')) LIKE ?)
          AND (
               ? = ''
               OR (? = 'ready' AND NOT EXISTS (
                   SELECT 1 FROM vehicle_maintenance_periods mp
                   WHERE mp.vehicle_id = v.id AND ? BETWEEN mp.from_date AND mp.to_date
               ))
               OR (? = 'maint' AND EXISTS (
                   SELECT 1 FROM vehicle_maintenance_periods mp
                   WHERE mp.vehicle_id = v.id AND ? BETWEEN mp.from_date AND mp.to_date
               ))
               OR (? = 'idle' AND v.idle_days >= ?)
               OR (? = 'spare' AND d.id IS NULL)
               OR (? = 'inspection_due' AND COALESCE(v.inspection_expiry_date, '') != '' AND v.inspection_expiry_date <= ?)
               OR (? = 'inspection_soon' AND COALESCE(v.inspection_expiry_date, '') > ? AND v.inspection_expiry_date <= ?)
               OR (? = 'inspection_alert' AND COALESCE(v.inspection_expiry_date, '') != '' AND v.inspection_expiry_date <= ?)
          )
    ";

    let total: i64 = crate::db::query_scalar(&format!("SELECT COUNT(DISTINCT v.id) {}", where_sql))
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&scoped_driver_id)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&kw)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&kw_like)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(idle_threshold)
        .bind(&st_filter)
        .bind(&st_filter)
        .bind(today)
        .bind(&st_filter)
        .bind(today)
        .bind(&plus_30d_iso)
        .bind(&st_filter)
        .bind(&plus_30d_iso)
        .fetch_one(&state.db)
        .await?;

    let page = query.page.unwrap_or(1).max(1);
    let per_page = query.per_page.unwrap_or(10).clamp(1, 200);
    let offset = (page - 1) * per_page;

    let rows = crate::db::query(&format!(
        "SELECT sub.* FROM (
            SELECT DISTINCT ON (v.id) v.*, b.code AS branch_code,
                   d.id AS paired_driver_id, a.full_name AS paired_driver_name, a.phone AS paired_driver_phone
            {}
            ORDER BY v.id ASC
         ) sub
         ORDER BY
            CASE
              WHEN COALESCE(sub.inspection_expiry_date, '') != '' AND sub.inspection_expiry_date <= ? THEN 0
              WHEN COALESCE(sub.inspection_expiry_date, '') > ? AND sub.inspection_expiry_date <= ? THEN 1
              ELSE 2
            END ASC,
            CASE WHEN COALESCE(sub.inspection_expiry_date, '') != '' AND sub.inspection_expiry_date <= ? THEN sub.inspection_expiry_date END ASC,
            REPLACE(sub.created_at, 'T', ' ') DESC, LENGTH(sub.id) DESC, sub.id DESC
         LIMIT ? OFFSET ?",
        where_sql
    ))
    .bind(&scoped_driver_id)
    .bind(&scoped_driver_id)
    .bind(&scoped_driver_id)
    .bind(&scoped_driver_id)
    .bind(&br_filter)
    .bind(&br_filter)
    .bind(&br_filter)
    .bind(&kw)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&kw_like)
    .bind(&st_filter)
    .bind(&st_filter)
    .bind(today)
    .bind(&st_filter)
    .bind(today)
    .bind(&st_filter)
    .bind(idle_threshold)
    .bind(&st_filter)
    .bind(&st_filter)
    .bind(today)
    .bind(&st_filter)
    .bind(today)
    .bind(&plus_30d_iso)
    .bind(&st_filter)
    .bind(&plus_30d_iso)
    .bind(today)
    .bind(today)
    .bind(&plus_30d_iso)
    .bind(&plus_30d_iso)
    .bind(per_page)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let mut items = Vec::new();
    for r in rows {
        items.push(hydrate_vehicle_item(&state, r, idle_threshold).await?);
    }

    let idle_vehicles: Vec<serde_json::Value> = if auth.0.role == "R01" {
        let idle_rows = crate::db::query(
            "SELECT v.id, v.plate_no, v.model_name, v.idle_days
             FROM vehicles v
             WHERE v.idle_days >= ?
               AND NOT EXISTS (
                   SELECT 1 FROM vehicle_maintenance_periods mp
                   WHERE mp.vehicle_id = v.id AND ? BETWEEN mp.from_date AND mp.to_date
               )
             ORDER BY v.idle_days DESC",
        )
        .bind(idle_threshold)
        .bind(today)
        .fetch_all(&state.db)
        .await?;

        idle_rows
            .into_iter()
            .map(|ir| {
                serde_json::json!({
                    "id": ir.get::<String, _>("id"),
                    "plate": ir.get::<String, _>("plate_no"),
                    "model": ir.get::<String, _>("model_name"),
                    "idleDays": ir.get::<i64, _>("idle_days"),
                })
            })
            .collect()
    } else {
        Vec::new()
    };

    let (inspection_alerts, inspection_due_count, inspection_soon_count) = if auth.0.role == "R01" {
        let insp_rows = crate::db::query(
            "SELECT v.id, v.plate_no, v.model_name, v.inspection_expiry_date, COALESCE(b.code, 'HN') AS branch_code
             FROM vehicles v
             LEFT JOIN branches b ON b.id = v.branch_id
             WHERE COALESCE(v.inspection_expiry_date, '') != ''
               AND v.inspection_expiry_date <= ?
               AND (? = '' OR UPPER(b.code) = ? OR UPPER(v.branch_id) = ?)
             ORDER BY v.inspection_expiry_date ASC, v.id ASC",
        )
        .bind(&plus_30d_iso)
        .bind(&br_filter)
        .bind(&br_filter)
        .bind(&br_filter)
        .fetch_all(&state.db)
        .await?;

        let mut alerts_out = Vec::new();
        let mut due_cnt = 0_i64;
        let mut soon_cnt = 0_i64;
        for ir in insp_rows {
            let vid: String = ir.get("id");
            let plate: String = ir.get("plate_no");
            let model: String = ir.get("model_name");
            let exp: String = ir.get("inspection_expiry_date");
            let br_code: String = ir.get("branch_code");
            let (days_left_opt, st) = compute_inspection_status(&exp, today);
            let days_left = days_left_opt.unwrap_or(0);
            if st == "DUE" {
                due_cnt += 1;
            } else if st == "EXPIRING_SOON" {
                soon_cnt += 1;
            }
            let ref_key = format!("VEH_INSP_30D:{}:{}", vid, exp);
            let (title_vi, title_ja, title_en) = if days_left <= 0 {
                (
                    format!("🚨 Xe {} ({}) đã đến hạn đăng kiểm ({})", plate, model, exp),
                    format!("🚨 車両 {} ({}) 車検期限到来 ({})", plate, model, exp),
                    format!("🚨 Vehicle {} ({}) inspection due ({})", plate, model, exp),
                )
            } else {
                (
                    format!(
                        "⚠️ Xe {} ({}) sắp hết hạn đăng kiểm sau {} ngày ({})",
                        plate, model, days_left, exp
                    ),
                    format!(
                        "⚠️ 車両 {} ({}) 車検満了まで残り{}日 ({})",
                        plate, model, days_left, exp
                    ),
                    format!(
                        "⚠️ Vehicle {} ({}) inspection expires in {} days ({})",
                        plate, model, days_left, exp
                    ),
                )
            };
            let _ = crate::db::query(
                "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
                 VALUES (?, 'INSPECTION_EXPIRY', ?, ?, ?, ?, ?, ?, '/vehicles', ?)
                 ON CONFLICT (ref_key) DO NOTHING",
            )
            .bind(format!("NTF-{}", Uuid::new_v4()))
            .bind(&title_vi)
            .bind(&title_ja)
            .bind(&title_en)
            .bind(format!("Chi nhánh {} · Hạn đăng kiểm: {}", br_code, exp))
            .bind(format!("拠点 {} · 車検満了日: {}", br_code, exp))
            .bind(format!("Branch {} · Inspection expiry: {}", br_code, exp))
            .bind(&ref_key)
            .execute(&state.db)
            .await;

            alerts_out.push(serde_json::json!({
                "id": vid,
                "plate": plate,
                "model": model,
                "branch": br_code,
                "inspection_expiry_date": exp,
                "inspection_days_left": days_left,
                "inspection_status": st,
            }));
        }
        (alerts_out, due_cnt, soon_cnt)
    } else {
        (Vec::new(), 0_i64, 0_i64)
    };

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page,
        "idle_vehicles": idle_vehicles,
        "inspection_alerts": inspection_alerts,
        "inspection_due_count": inspection_due_count,
        "inspection_soon_count": inspection_soon_count
    })))
}

async fn get_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<VehicleItemDto>>, ApiError> {
    if auth.0.role == "R02" {
        let did = auth.0.driver_id.as_deref().unwrap_or("");
        let owns: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM vehicles v
             WHERE v.id = ?
               AND (
                   EXISTS (SELECT 1 FROM driver_profiles dp WHERE dp.id = ? AND (dp.default_vehicle_id = v.id OR dp.today_vehicle_id = v.id))
                   OR EXISTS (SELECT 1 FROM bookings bk WHERE bk.driver_id = ? AND bk.vehicle_id = v.id)
               )",
        )
        .bind(&id)
        .bind(did)
        .bind(did)
        .fetch_one(&state.db)
        .await?;
        if owns == 0 {
            return Err(ApiError::forbidden("MSG-AUTH-E99"));
        }
    } else if auth.0.role != "R01" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    let row = crate::db::query(
        "SELECT v.*, b.code AS branch_code,
                d.id AS paired_driver_id, a.full_name AS paired_driver_name, a.phone AS paired_driver_phone
         FROM vehicles v
         LEFT JOIN branches b ON b.id = v.branch_id
         LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
         LEFT JOIN accounts a ON a.id = d.account_id
         WHERE v.id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;

    Ok(api_ok(hydrate_vehicle_item(&state, row, 5).await?))
}

#[derive(Deserialize)]
pub struct UpsertVehicleReq {
    pub branch_id: String,
    pub plate_no: String,
    pub model_name: String,
    pub seats: i64,
    pub min_license: Option<String>,
    pub color_vi: Option<String>,
    pub current_odo_km: Option<i64>,
    pub inspection_expiry_date: Option<String>,
}

fn normalize_optional_iso_date(raw: Option<&str>) -> Result<String, ApiError> {
    let Some(val) = raw.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(String::new());
    };
    chrono::NaiveDate::parse_from_str(val, "%Y-%m-%d")
        .map(|d| d.format("%Y-%m-%d").to_string())
        .map_err(|_| ApiError::bad_request("MSG-COM-E01"))
}

async fn create_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertVehicleReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let plate = req.plate_no.trim().to_uppercase();
    if plate.is_empty() || req.model_name.trim().is_empty() || req.seats <= 0 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let inspection_expiry = normalize_optional_iso_date(req.inspection_expiry_date.as_deref())?;

    let dup: Option<String> =
        crate::db::query_scalar("SELECT id FROM vehicles WHERE UPPER(plate_no) = ? LIMIT 1")
            .bind(&plate)
            .fetch_optional(&state.db)
            .await?;
    if dup.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E03", "Duplicate plate_no"));
    }

    let min_lic = req
        .min_license
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(|s| s.trim().to_uppercase())
        .unwrap_or_else(|| suggested_min_license(req.seats).to_string());
    let color = req.color_vi.as_deref().unwrap_or("");
    let id = crate::domain::compact_ids::next_compact_entity_id(&state.db, "vehicles", "V", 2).await?;
    let branch_id = resolve_branch_id(&state.db, Some(&req.branch_id)).await?;

    crate::db::query(
        "INSERT INTO vehicles (id, branch_id, plate_no, model_name, seats, min_license, color_vi, color_ja, color_en, current_odo_km, last_active_date, inspection_expiry_date)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&branch_id)
    .bind(&plate)
    .bind(req.model_name.trim())
    .bind(req.seats)
    .bind(&min_lic)
    .bind(color)
    .bind(color)
    .bind(color)
    .bind(req.current_odo_km.unwrap_or(0))
    .bind(state.today_iso())
    .bind(&inspection_expiry)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "id": id,
            "plate_no": plate,
            "min_license": min_lic,
            "inspection_expiry_date": inspection_expiry
        }),
    ))
}

async fn update_vehicle(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    Json(req): Json<UpsertVehicleReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let plate = req.plate_no.trim().to_uppercase();
    let dup: Option<String> = crate::db::query_scalar(
        "SELECT id FROM vehicles WHERE UPPER(plate_no) = ? AND id != ? LIMIT 1",
    )
    .bind(&plate)
    .bind(&id)
    .fetch_optional(&state.db)
    .await?;
    if dup.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E03", "Duplicate plate_no"));
    }

    let min_lic = req
        .min_license
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .map(|s| s.trim().to_uppercase())
        .unwrap_or_else(|| suggested_min_license(req.seats).to_string());
    let color = req.color_vi.as_deref().unwrap_or("");
    let branch_id = resolve_branch_id(&state.db, Some(&req.branch_id)).await?;

    if let Some(ref raw_exp) = req.inspection_expiry_date {
        let inspection_expiry = normalize_optional_iso_date(Some(raw_exp.as_str()))?;
        crate::db::query(
            "UPDATE vehicles
             SET branch_id = ?, plate_no = ?, model_name = ?, seats = ?, min_license = ?,
                 color_vi = ?, color_ja = ?, color_en = ?, current_odo_km = ?, inspection_expiry_date = ?
             WHERE id = ?",
        )
        .bind(&branch_id)
        .bind(&plate)
        .bind(req.model_name.trim())
        .bind(req.seats)
        .bind(&min_lic)
        .bind(color)
        .bind(color)
        .bind(color)
        .bind(req.current_odo_km.unwrap_or(0))
        .bind(&inspection_expiry)
        .bind(&id)
        .execute(&state.db)
        .await?;
    } else {
        crate::db::query(
            "UPDATE vehicles
             SET branch_id = ?, plate_no = ?, model_name = ?, seats = ?, min_license = ?,
                 color_vi = ?, color_ja = ?, color_en = ?, current_odo_km = ?
             WHERE id = ?",
        )
        .bind(&branch_id)
        .bind(&plate)
        .bind(req.model_name.trim())
        .bind(req.seats)
        .bind(&min_lic)
        .bind(color)
        .bind(color)
        .bind(color)
        .bind(req.current_odo_km.unwrap_or(0))
        .bind(&id)
        .execute(&state.db)
        .await?;
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
}

#[derive(Deserialize, Default)]
pub struct RenewInspectionReq {
    pub next_expiry_date: Option<String>,
    pub add_months: Option<i64>,
}

async fn renew_vehicle_inspection(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
    body: Option<Json<RenewInspectionReq>>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let req = body.map(|b| b.0).unwrap_or_default();
    let cur_row = crate::db::query(
        "SELECT plate_no, COALESCE(inspection_expiry_date, '') AS inspection_expiry_date FROM vehicles WHERE id = ? LIMIT 1",
    )
    .bind(&id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Vehicle not found"))?;

    let today_iso = state.active_today_iso().await;
    let cur_exp: String = cur_row.get("inspection_expiry_date");
    let next_exp = if let Some(ref custom) = req.next_expiry_date.as_ref().filter(|s| !s.trim().is_empty()) {
        normalize_optional_iso_date(Some(custom.as_str()))?
    } else {
        let months = req.add_months.unwrap_or(12).clamp(1, 36);
        let today_d = chrono::NaiveDate::parse_from_str(&today_iso, "%Y-%m-%d")
            .unwrap_or_else(|_| chrono::Utc::now().date_naive());
        let base_d = chrono::NaiveDate::parse_from_str(cur_exp.trim(), "%Y-%m-%d")
            .ok()
            .filter(|d| *d > today_d)
            .unwrap_or(today_d);
        (base_d + chrono::Duration::days(months * 30 + (months / 2)))
            .format("%Y-%m-%d")
            .to_string()
    };

    crate::db::query("UPDATE vehicles SET inspection_expiry_date = ? WHERE id = ?")
        .bind(&next_exp)
        .bind(&id)
        .execute(&state.db)
        .await?;

    // Clear stale inspection alerts for this vehicle
    let ref_prefix = format!("VEH_INSP_30D:{}:%", id);
    let _ = crate::db::query("DELETE FROM web_notifications WHERE ref_key LIKE ?")
        .bind(&ref_prefix)
        .execute(&state.db)
        .await;

    let (days_left, insp_status) = compute_inspection_status(&next_exp, &today_iso);
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "notifications".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "id": id,
            "plate_no": cur_row.get::<String, _>("plate_no"),
            "previous_expiry_date": cur_exp,
            "inspection_expiry_date": next_exp,
            "inspection_days_left": days_left,
            "inspection_status": insp_status,
        }),
    ))
}

#[derive(Deserialize)]
pub struct AddMaintReq {
    pub maint_type: String,
    pub from_date: String,
    pub to_date: String,
    pub note: Option<String>,
}

async fn add_maintenance(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(vehicle_id): Path<String>,
    Json(req): Json<AddMaintReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    validate_date_range(&req.from_date, &req.to_date)?;
    let mtype = match req.maint_type.trim().to_uppercase().as_str() {
        "REGISTRY" => "REGISTRY",
        "REPAINT" => "REPAINT",
        _ => "REPAIR",
    };

    let id = format!("MNT-{}", Uuid::new_v4());
    crate::db::query(
        "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
         VALUES (?, ?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&vehicle_id)
    .bind(mtype)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .bind(req.note.as_deref().unwrap_or(""))
    .execute(&state.db)
    .await?;

    let impacted_rows = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.start_date, b.start_time, b.end_time,
                b.route_vi, b.customer_profile_id, b.requester_account_id, b.driver_id,
                COALESCE(v.plate_no, '') AS plate_no
         FROM bookings b
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         WHERE b.vehicle_id = ?
           AND b.status = 'CONFIRMED'
           AND NOT (b.end_date < ? OR b.start_date > ?)",
    )
    .bind(&vehicle_id)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .fetch_all(&state.db)
    .await?;

    let affected = crate::db::query(
        "UPDATE bookings
         SET status = 'NEED_SUB', color_state = 'YELLOW', is_substitute_bu = 1
         WHERE vehicle_id = ?
           AND status = 'CONFIRMED'
           AND NOT (end_date < ? OR start_date > ?)",
    )
    .bind(&vehicle_id)
    .bind(&req.from_date)
    .bind(&req.to_date)
    .execute(&state.db)
    .await?
    .rows_affected();

    if affected > 0 {
        let plate_lbl: String = impacted_rows
            .first()
            .map(|r| r.get::<String, _>("plate_no"))
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| vehicle_id.clone());
        let ntf_id = format!("NTF-{}", Uuid::new_v4());
        let title_vi = format!(
            "⚠️ Xe {} bảo dưỡng — {} chuyến cần xe thay thế BU",
            plate_lbl, affected
        );
        let _ = crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'VEHICLE_MAINT', ?, ?, ?, ?, ?, ?, '/dispatch', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&ntf_id)
        .bind(&title_vi)
        .bind(format!("⚠️ 車両 {} 整備ロック — {}件のBU手配が必要", plate_lbl, affected))
        .bind(format!("⚠️ Vehicle {} maintenance — {} trips need BU", plate_lbl, affected))
        .bind(format!("{} → {} · Loại {}", req.from_date, req.to_date, mtype))
        .bind(format!("{} → {} · {}", req.from_date, req.to_date, mtype))
        .bind(format!("{} -> {} · {}", req.from_date, req.to_date, mtype))
        .bind(format!("MAINT_BU:{}", id))
        .execute(&state.db)
        .await;

        let _ = state.ws_tx.send(WsEvent::NotificationCreated {
            notif_type: "VEHICLE_MAINT".to_string(),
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
            let drv_id: Option<String> = r.get("driver_id");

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
                        title_vi: format!("⚠️ Đang bố trí xe thay thế BU (#{})", bno),
                        title_ja: format!("⚠️ 代替車両（BU）を手配中です（#{}）", bno),
                        title_en: format!("⚠️ Arranging substitute vehicle BU (#{})", bno),
                        body_vi: format!(
                            "Xe {} vào lịch bảo dưỡng ({}). Điều phối NORI đang xếp xe thay thế cho chuyến {} ({}–{}) · {}.",
                            plate_lbl, mtype, sdate, st, et, rvi
                        ),
                        body_ja: format!(
                            "車両 {} が整備対象となりました。{}（{}–{}）· {} の代替車両を手配中です。",
                            plate_lbl, sdate, st, et, rvi
                        ),
                        body_en: format!(
                            "Vehicle {} scheduled for maintenance. NORI Dispatch is assigning a substitute for {} ({}–{}) · {}.",
                            plate_lbl, sdate, st, et, rvi
                        ),
                    },
                )
                .await;
            }
            if let Some(ref did) = drv_id {
                crate::routes::notifications::push_app_notification(
                    &state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(did),
                        notif_kind: "NEED_SUB",
                        severity: "WARNING",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("⚠️ Xe {} khóa bảo dưỡng — Chờ đổi xe BU (#{})", plate_lbl, bno),
                        title_ja: format!("⚠️ 車両 {} 整備ロック — BU手配待ち（#{}）", plate_lbl, bno),
                        title_en: format!("⚠️ Vehicle {} in maintenance — Awaiting BU (#{})", plate_lbl, bno),
                        body_vi: format!(
                            "Chuyến đón {} ngày {} ({}–{}) đang chờ Điều phối gán xe thay thế.",
                            pname, sdate, st, et
                        ),
                        body_ja: format!(
                            "{}様 {}（{}–{}）の運行は代替車両割当待ちです。",
                            pname, sdate, st, et
                        ),
                        body_en: format!(
                            "Trip for {} on {} ({}–{}) is awaiting substitute vehicle assignment.",
                            pname, sdate, st, et
                        ),
                    },
                )
                .await;
            }
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    if affected > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "bookings".to_string(),
        });
    }

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "maintenance_id": id,
            "affected_bookings_flagged_need_sub": affected
        }),
    ))
}

async fn remove_maintenance(
    State(state): State<AppState>,
    auth: AuthUser,
    Path((vehicle_id, maint_id)): Path<(String, String)>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("DELETE FROM vehicle_maintenance_periods WHERE id = ? AND vehicle_id = ?")
        .bind(&maint_id)
        .bind(&vehicle_id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "deleted": maint_id }),
    ))
}

#[derive(Deserialize)]
pub struct ScheduleWarmupReq {
    pub scheduled_date: String,
    pub note: Option<String>,
}

async fn schedule_warmup(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(vehicle_id): Path<String>,
    Json(req): Json<ScheduleWarmupReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let id = format!("WRM-{}", Uuid::new_v4());
    crate::db::query(
        "INSERT INTO vehicle_warmup_schedules (id, vehicle_id, scheduled_date, created_by_account_id, note)
         VALUES (?, ?, ?, ?, ?)",
    )
    .bind(&id)
    .bind(&vehicle_id)
    .bind(req.scheduled_date.trim())
    .bind(&auth.0.sub)
    .bind(req.note.as_deref().unwrap_or("Nổ máy bảo quản ắc-quy 15 phút tại bãi"))
    .execute(&state.db)
    .await?;

    crate::db::query("UPDATE vehicles SET idle_days = 0, last_active_date = ? WHERE id = ?")
        .bind(req.scheduled_date.trim())
        .bind(&vehicle_id)
        .execute(&state.db)
        .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "warmup_id": id, "vehicle_id": vehicle_id }),
    ))
}
