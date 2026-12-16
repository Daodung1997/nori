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
    pub active_maint: Option<MaintPeriodItem>,
    pub next_maint: Option<MaintPeriodItem>,
    #[serde(rename = "maintPeriods")]
    pub maint_periods: Vec<MaintPeriodItem>,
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
    let scoped_driver_id = if auth.0.role == "R02" {
        auth.0
            .driver_id
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "__NONE__".to_string())
    } else {
        String::new()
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
         ORDER BY REPLACE(sub.created_at, 'T', ' ') DESC, LENGTH(sub.id) DESC, sub.id DESC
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

    Ok(api_ok(serde_json::json!({
        "items": items,
        "total": total,
        "page": page,
        "per_page": per_page,
        "idle_vehicles": idle_vehicles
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
        "INSERT INTO vehicles (id, branch_id, plate_no, model_name, seats, min_license, color_vi, color_ja, color_en, current_odo_km, last_active_date)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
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
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({ "id": id, "plate_no": plate, "min_license": min_lic }),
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

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });

    Ok(api_ok_msg("MSG-COM-S01", serde_json::json!({ "id": id })))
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
