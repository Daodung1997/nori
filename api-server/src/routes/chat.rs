use axum::{
    body::{Body, Bytes},
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        DefaultBodyLimit, Multipart, Path, Query, State,
    },
    http::{
        header::{
            AUTHORIZATION, CACHE_CONTROL, CONTENT_DISPOSITION, CONTENT_SECURITY_POLICY,
            CONTENT_TYPE, X_CONTENT_TYPE_OPTIONS,
        },
        HeaderMap, StatusCode,
    },
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use base64::Engine as _;
use chrono::Utc;
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};
use uuid::Uuid;

use crate::{
    auth_guard::{verify_active_jwt, AuthUser, Claims},
    domain::{
        s3_storage::{
            cleanup_expired_chat_attachments, compute_chat_file_expires_at,
            try_convert_heic_to_jpeg_preview, validate_and_classify_chat_file, ChatS3Config,
        },
        translation::{
            detect_source_lang, ensure_viewport_translations, is_placeholder_translation,
            strip_placeholder_prefix,
        },
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/chat/rooms", get(list_chat_rooms))
        .route("/chat/unread-count", get(get_chat_unread_count))
        .route(
            "/chat/rooms/{id}/messages",
            get(get_room_messages).post(send_room_message),
        )
        .route(
            "/chat/rooms/{id}/attachments",
            post(upload_room_attachment).layer(DefaultBodyLimit::max(38 * 1024 * 1024)),
        )
        .route("/chat/rooms/{id}/read", post(mark_chat_room_read))
        .route(
            "/chat/attachments/{att_id}/download",
            get(download_chat_attachment),
        )
        .route(
            "/chat/attachments/{att_id}/preview",
            get(preview_chat_attachment),
        )
        .route(
            "/chat/attachments/cleanup-expired",
            post(trigger_cleanup_expired_attachments),
        )
        .route("/chat/storage-status", get(get_chat_storage_status))
        .route("/ws/chat", get(ws_chat_handler))
}

pub fn parse_chat_utc(iso_ts: &str) -> Option<chrono::DateTime<Utc>> {
    let s = iso_ts.trim();
    if s.is_empty() {
        return None;
    }
    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(s) {
        return Some(dt.with_timezone(&Utc));
    }
    if let Ok(ndt) = chrono::NaiveDateTime::parse_from_str(s, "%Y-%m-%d %H:%M:%S") {
        return Some(ndt.and_utc());
    }
    if let Ok(ndt) = chrono::NaiveDateTime::parse_from_str(s, "%Y-%m-%dT%H:%M:%S") {
        return Some(ndt.and_utc());
    }
    None
}

pub fn format_vn_hhmm(iso_ts: &str) -> String {
    if let Some(utc_dt) = parse_chat_utc(iso_ts) {
        let vn = utc_dt + chrono::Duration::hours(7);
        let vn_date = vn.format("%Y-%m-%d").to_string();
        let today_vn = crate::state::live_vietnam_today_iso();
        if vn_date == today_vn {
            return vn.format("%H:%M").to_string();
        }
        return vn.format("%d/%m %H:%M").to_string();
    }
    if iso_ts.len() >= 16 && (iso_ts.contains('T') || iso_ts.as_bytes().get(10) == Some(&b' ')) {
        iso_ts[11..16].to_string()
    } else {
        iso_ts.to_string()
    }
}

#[derive(Deserialize)]
pub struct ChatRoomsQuery {
    pub room_type: Option<String>, // all | trip_group | cus_admin | drv_admin
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize)]
pub struct ChatRoomDto {
    pub id: String,
    pub room_type: String,
    pub booking_id: Option<String>,
    pub booking_no: String,
    pub customer_account_id: Option<String>,
    pub driver_id: Option<String>,
    pub perspective_title: String,
    pub title_vi: String,
    pub title_ja: String,
    pub title_en: String,
    pub sub_vi: String,
    pub sub_ja: String,
    pub sub_en: String,
    pub customer_label: String,
    pub driver_label: String,
    pub plate_no_label: String,
    pub is_substitute_bu: bool,
    pub unread_count: i64,
    pub last_message_vi: String,
    pub last_message_ja: String,
    pub last_message_en: String,
    pub last_message_time: String,
}

fn build_perspective_title(
    viewer_role: &str,
    room_type: &str,
    _booking_no: &str,
    cus_label: &str,
    drv_label: &str,
    is_bu: bool,
) -> String {
    let bu_tag = if is_bu { " (BU)" } else { "" };

    match room_type {
        "CUS_ADMIN" => {
            if viewer_role == "R01" {
                format!("{} (Admin · KH)", cus_label)
            } else {
                "Điều phối NORI (Admin · KH)".to_string()
            }
        }
        "DRV_ADMIN" => {
            if viewer_role == "R01" {
                format!("TX {} (Admin · Lái xe)", drv_label)
            } else {
                "Điều phối NORI (Admin · Lái xe)".to_string()
            }
        }
        _ => match viewer_role {
            "R01" => format!("{} · TX {} · Admin{}", cus_label, drv_label, bu_tag),
            "R02" => format!("KH {} · TX {} · Admin{}", cus_label, drv_label, bu_tag),
            _ => format!("TX {} · Admin · {}{}", drv_label, cus_label, bu_tag),
        },
    }
}

/// Resolves or creates the single canonical 3-party (`TRIP_GROUP`: `Lái xe · Admin · Tài khoản KH`) room
/// keyed strictly by `(customer_account_id, driver_id)` so multiple trips between the same
/// logged-in customer account and driver ALWAYS share 1 clean conversation room.
pub async fn upsert_three_party_chat_room(
    pool: &PgPool,
    booking_id: Option<&str>,
    customer_account_id: Option<&str>,
    passenger_fallback: &str,
    driver_id: Option<&str>,
    vehicle_id: Option<&str>,
    is_bu: bool,
) -> Result<Option<String>, ApiError> {
    let Some(did) = driver_id.map(str::trim).filter(|s| !s.is_empty()) else {
        return Ok(None);
    };

    let mut eff_cus_acc: Option<String> = customer_account_id
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToOwned::to_owned);
    let mut is_walk_in = false;
    let mut eff_pax_name = passenger_fallback.trim().to_string();
    let mut eff_veh_id: Option<String> = vehicle_id
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToOwned::to_owned);

    if let Some(bid) = booking_id.map(str::trim).filter(|s| !s.is_empty()) {
        if let Some(bk) = crate::db::query(
            "SELECT requester_account_id, is_walk_in, passenger_name, vehicle_id, contract_id
             FROM bookings WHERE id = ? LIMIT 1",
        )
        .bind(bid)
        .fetch_optional(pool)
        .await?
        {
            is_walk_in = bk.get::<i64, _>("is_walk_in") != 0;
            if eff_cus_acc.is_none() {
                eff_cus_acc = bk
                    .get::<Option<String>, _>("requester_account_id")
                    .filter(|s| !s.trim().is_empty());
            }
            if eff_pax_name.is_empty() {
                eff_pax_name = bk.get::<String, _>("passenger_name");
            }
            if eff_veh_id.is_none() {
                eff_veh_id = bk
                    .get::<Option<String>, _>("vehicle_id")
                    .filter(|s| !s.trim().is_empty());
            }
            if eff_cus_acc.is_none() && !is_walk_in {
                if let Some(cid) = bk
                    .get::<Option<String>, _>("contract_id")
                    .filter(|s| !s.trim().is_empty())
                {
                    eff_cus_acc = crate::db::query_scalar(
                        "SELECT caa.account_id
                         FROM contract_assigned_accounts caa
                         JOIN accounts a ON a.id = caa.account_id
                         WHERE caa.contract_id = ?
                           AND LOWER(TRIM(a.full_name)) = LOWER(TRIM(?))
                         LIMIT 1",
                    )
                    .bind(&cid)
                    .bind(&eff_pax_name)
                    .fetch_optional(pool)
                    .await?;
                }
            }
        }
    }

    if is_walk_in {
        return Ok(None);
    }

    let drv_info = crate::db::query(
        "SELECT a.full_name, COALESCE(v.plate_no, '') AS plate_no
         FROM driver_profiles d
         JOIN accounts a ON a.id = d.account_id
         LEFT JOIN vehicles v ON v.id = COALESCE(d.today_vehicle_id, d.default_vehicle_id)
         WHERE d.id = ? LIMIT 1",
    )
    .bind(did)
    .fetch_optional(pool)
    .await?;

    let drv_name = drv_info
        .as_ref()
        .map(|r| r.get::<String, _>("full_name"))
        .unwrap_or_else(|| did.to_string());
    let mut plate = if let Some(ref vid) = eff_veh_id {
        crate::db::query_scalar("SELECT plate_no FROM vehicles WHERE id = ? LIMIT 1")
            .bind(vid)
            .fetch_optional(pool)
            .await?
            .unwrap_or_default()
    } else {
        String::new()
    };
    if plate.is_empty() {
        plate = drv_info
            .as_ref()
            .map(|r| r.get::<String, _>("plate_no"))
            .unwrap_or_default();
    }

    let cus_label = if let Some(ref acc_id) = eff_cus_acc {
        crate::db::query_scalar::<_, String>(
            "SELECT full_name FROM accounts WHERE id = ? LIMIT 1",
        )
        .bind(acc_id)
        .fetch_optional(pool)
        .await?
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| {
            if eff_pax_name.is_empty() {
                acc_id.clone()
            } else {
                eff_pax_name.clone()
            }
        })
    } else if !eff_pax_name.is_empty() {
        eff_pax_name.clone()
    } else {
        return Ok(None);
    };

    let existing_id: Option<String> = if let Some(ref acc_id) = eff_cus_acc {
        crate::db::query_scalar(
            "SELECT r.id
             FROM chat_rooms r
             WHERE r.room_type = 'TRIP_GROUP'
               AND r.customer_account_id = ?
               AND r.driver_id = ?
             ORDER BY CASE
                        WHEN r.id = 'ROOM-TRIP-101' THEN 0
                        WHEN r.id LIKE 'ROOM-3P-%' THEN 1
                        ELSE 2
                      END ASC,
                      (SELECT COUNT(*) FROM chat_messages m WHERE m.room_id = r.id) DESC,
                      r.id ASC
             LIMIT 1",
        )
        .bind(acc_id)
        .bind(did)
        .fetch_optional(pool)
        .await?
    } else {
        crate::db::query_scalar(
            "SELECT r.id
             FROM chat_rooms r
             WHERE r.room_type = 'TRIP_GROUP'
               AND r.customer_account_id IS NULL
               AND r.driver_id = ?
               AND LOWER(TRIM(r.customer_label)) = LOWER(TRIM(?))
             ORDER BY CASE WHEN r.id = 'ROOM-TRIP-105' THEN 0 ELSE 1 END ASC, r.id ASC
             LIMIT 1",
        )
        .bind(did)
        .bind(&cus_label)
        .fetch_optional(pool)
        .await?
    };

    let canonical_id = existing_id.unwrap_or_else(|| {
        if let Some(ref acc_id) = eff_cus_acc {
            if acc_id == "U-C01" && did == "D01" {
                "ROOM-TRIP-101".to_string()
            } else {
                format!("ROOM-3P-{}-{}", acc_id, did)
            }
        } else if booking_id == Some("BK-105") {
            "ROOM-TRIP-105".to_string()
        } else {
            let slug: String = cus_label
                .chars()
                .filter(|c| c.is_ascii_alphanumeric())
                .take(12)
                .collect();
            format!("ROOM-3P-GUEST-{}-{}", slug.to_uppercase(), did)
        }
    });

    let title_vi = format!("{} · TX {} · Admin", cus_label, drv_name);
    let title_ja = format!("{} · 運転手 {} · Admin", cus_label, drv_name);
    let title_en = format!("{} · Driver {} · Admin", cus_label, drv_name);
    let sub_vi = if plate.is_empty() {
        "Nhóm 3 bên (KH · Lái xe · Admin)".to_string()
    } else {
        format!("Nhóm 3 bên · Xe {}", plate)
    };
    let sub_ja = if plate.is_empty() {
        "3者グループ（顧客・運転手・管理者）".to_string()
    } else {
        format!("3者グループ · 車両 {}", plate)
    };
    let sub_en = if plate.is_empty() {
        "3-Party Group (Customer · Driver · Admin)".to_string()
    } else {
        format!("3-Party Group · Vehicle {}", plate)
    };

    crate::db::query(
        "INSERT INTO chat_rooms (
            id, room_type, booking_id, customer_account_id, driver_id,
            customer_label, driver_label, booking_no_label, plate_no_label,
            title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu
         ) VALUES (?, 'TRIP_GROUP', ?, ?, ?, ?, ?, '', ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (id) DO UPDATE SET
            booking_id = COALESCE(EXCLUDED.booking_id, chat_rooms.booking_id),
            customer_account_id = COALESCE(EXCLUDED.customer_account_id, chat_rooms.customer_account_id),
            driver_id = EXCLUDED.driver_id,
            customer_label = EXCLUDED.customer_label,
            driver_label = EXCLUDED.driver_label,
            booking_no_label = '',
            plate_no_label = CASE WHEN EXCLUDED.plate_no_label != '' THEN EXCLUDED.plate_no_label ELSE chat_rooms.plate_no_label END,
            title_vi = EXCLUDED.title_vi,
            title_ja = EXCLUDED.title_ja,
            title_en = EXCLUDED.title_en,
            sub_vi = EXCLUDED.sub_vi,
            sub_ja = EXCLUDED.sub_ja,
            sub_en = EXCLUDED.sub_en,
            is_substitute_bu = EXCLUDED.is_substitute_bu",
    )
    .bind(&canonical_id)
    .bind(booking_id)
    .bind(&eff_cus_acc)
    .bind(did)
    .bind(&cus_label)
    .bind(&drv_name)
    .bind(&plate)
    .bind(&title_vi)
    .bind(&title_ja)
    .bind(&title_en)
    .bind(&sub_vi)
    .bind(&sub_ja)
    .bind(&sub_en)
    .bind(if is_bu { 1_i64 } else { 0_i64 })
    .execute(pool)
    .await?;

    Ok(Some(canonical_id))
}

/// Deduplicates existing `chat_rooms` in PostgreSQL so each `(customer_account_id, driver_id)` pair
/// has at most ONE `TRIP_GROUP` room, each `customer_account_id` has ONE `CUS_ADMIN` room,
/// and each `driver_id` has ONE `DRV_ADMIN` room — preserving 100% of chat messages & attachments.
pub async fn consolidate_chat_rooms_by_participants(pool: &PgPool) -> Result<(), ApiError> {
    let _ = sqlx::query(
        "UPDATE chat_rooms r
         SET customer_account_id = NULL
         FROM bookings b, accounts a
         WHERE r.room_type = 'TRIP_GROUP'
           AND r.booking_id = b.id
           AND b.requester_account_id IS NULL
           AND r.customer_account_id = a.id
           AND LOWER(TRIM(r.customer_label)) != ''
           AND LOWER(TRIM(r.customer_label)) != LOWER(TRIM(a.full_name))",
    )
    .execute(pool)
    .await;

    let _ = sqlx::query(
        "UPDATE chat_rooms r
         SET customer_account_id = b.requester_account_id
         FROM bookings b
         WHERE r.room_type = 'TRIP_GROUP'
           AND r.customer_account_id IS NULL
           AND r.booking_id = b.id
           AND COALESCE(b.requester_account_id, '') != ''",
    )
    .execute(pool)
    .await;

    let dup_pairs = sqlx::query(
        "SELECT customer_account_id, driver_id
         FROM chat_rooms
         WHERE room_type = 'TRIP_GROUP'
           AND COALESCE(customer_account_id, '') != ''
           AND COALESCE(driver_id, '') != ''
         GROUP BY customer_account_id, driver_id
         HAVING COUNT(*) > 1",
    )
    .fetch_all(pool)
    .await?;

    for pair in dup_pairs {
        let cus_acc: String = pair.get("customer_account_id");
        let drv_id: String = pair.get("driver_id");
        let cand_rows = sqlx::query(
            "SELECT r.id, r.unread_admin, r.unread_drv, r.unread_cus
             FROM chat_rooms r
             WHERE r.room_type = 'TRIP_GROUP'
               AND r.customer_account_id = $1
               AND r.driver_id = $2
             ORDER BY CASE
                        WHEN r.id = 'ROOM-TRIP-101' THEN 0
                        WHEN r.id LIKE 'ROOM-3P-%' THEN 1
                        ELSE 2
                      END ASC,
                      (SELECT COUNT(*) FROM chat_messages m WHERE m.room_id = r.id) DESC,
                      r.id ASC",
        )
        .bind(&cus_acc)
        .bind(&drv_id)
        .fetch_all(pool)
        .await?;

        if cand_rows.len() <= 1 {
            continue;
        }
        let keep_id: String = cand_rows[0].get("id");
        let mut sum_adm: i64 = cand_rows[0].get("unread_admin");
        let mut sum_drv: i64 = cand_rows[0].get("unread_drv");
        let mut sum_cus: i64 = cand_rows[0].get("unread_cus");
        for dup in cand_rows.iter().skip(1) {
            let dup_id: String = dup.get("id");
            sum_adm += dup.get::<i64, _>("unread_admin");
            sum_drv += dup.get::<i64, _>("unread_drv");
            sum_cus += dup.get::<i64, _>("unread_cus");
            let _ = sqlx::query("UPDATE chat_messages SET room_id = $1 WHERE room_id = $2")
                .bind(&keep_id)
                .bind(&dup_id)
                .execute(pool)
                .await;
            let _ = sqlx::query("UPDATE chat_attachments SET room_id = $1 WHERE room_id = $2")
                .bind(&keep_id)
                .bind(&dup_id)
                .execute(pool)
                .await;
            let _ = sqlx::query("DELETE FROM chat_rooms WHERE id = $1")
                .bind(&dup_id)
                .execute(pool)
                .await;
        }
        let _ = sqlx::query(
            "UPDATE chat_rooms SET unread_admin = $1, unread_drv = $2, unread_cus = $3 WHERE id = $4",
        )
        .bind(sum_adm)
        .bind(sum_drv)
        .bind(sum_cus)
        .bind(&keep_id)
        .execute(pool)
        .await;
    }

    let dup_cus_adm = sqlx::query(
        "SELECT customer_account_id FROM chat_rooms
         WHERE room_type = 'CUS_ADMIN' AND COALESCE(customer_account_id, '') != ''
         GROUP BY customer_account_id HAVING COUNT(*) > 1",
    )
    .fetch_all(pool)
    .await?;
    for row in dup_cus_adm {
        let cid: String = row.get("customer_account_id");
        let ids: Vec<String> = sqlx::query_scalar(
            "SELECT id FROM chat_rooms WHERE room_type = 'CUS_ADMIN' AND customer_account_id = $1
             ORDER BY CASE WHEN id = 'ROOM-CUS-ADMIN' THEN 0 ELSE 1 END ASC, id ASC",
        )
        .bind(&cid)
        .fetch_all(pool)
        .await?;
        if let Some((keep, rest)) = ids.split_first() {
            for dup in rest {
                let _ = sqlx::query("UPDATE chat_messages SET room_id = $1 WHERE room_id = $2")
                    .bind(keep)
                    .bind(dup)
                    .execute(pool)
                    .await;
                let _ = sqlx::query("UPDATE chat_attachments SET room_id = $1 WHERE room_id = $2")
                    .bind(keep)
                    .bind(dup)
                    .execute(pool)
                    .await;
                let _ = sqlx::query("DELETE FROM chat_rooms WHERE id = $1")
                    .bind(dup)
                    .execute(pool)
                    .await;
            }
        }
    }

    let dup_drv_adm = sqlx::query(
        "SELECT driver_id FROM chat_rooms
         WHERE room_type = 'DRV_ADMIN' AND COALESCE(driver_id, '') != ''
         GROUP BY driver_id HAVING COUNT(*) > 1",
    )
    .fetch_all(pool)
    .await?;
    for row in dup_drv_adm {
        let did: String = row.get("driver_id");
        let ids: Vec<String> = sqlx::query_scalar(
            "SELECT id FROM chat_rooms WHERE room_type = 'DRV_ADMIN' AND driver_id = $1
             ORDER BY CASE WHEN id = 'ROOM-DRV-ADMIN' THEN 0 ELSE 1 END ASC, id ASC",
        )
        .bind(&did)
        .fetch_all(pool)
        .await?;
        if let Some((keep, rest)) = ids.split_first() {
            for dup in rest {
                let _ = sqlx::query("UPDATE chat_messages SET room_id = $1 WHERE room_id = $2")
                    .bind(keep)
                    .bind(dup)
                    .execute(pool)
                    .await;
                let _ = sqlx::query("UPDATE chat_attachments SET room_id = $1 WHERE room_id = $2")
                    .bind(keep)
                    .bind(dup)
                    .execute(pool)
                    .await;
                let _ = sqlx::query("DELETE FROM chat_rooms WHERE id = $1")
                    .bind(dup)
                    .execute(pool)
                    .await;
            }
        }
    }

    let _ = sqlx::query(
        "UPDATE chat_rooms r
         SET customer_label = COALESCE(
                 NULLIF((SELECT a.full_name FROM accounts a WHERE a.id = r.customer_account_id LIMIT 1), ''),
                 r.customer_label
             ),
             driver_label = COALESCE(
                 NULLIF((SELECT da.full_name FROM driver_profiles dp JOIN accounts da ON da.id = dp.account_id WHERE dp.id = r.driver_id LIMIT 1), ''),
                 r.driver_label
             ),
             booking_no_label = ''
         WHERE r.room_type = 'TRIP_GROUP'",
    )
    .execute(pool)
    .await;

    let _ = sqlx::query(
        "UPDATE chat_rooms
         SET title_vi = customer_label || ' · TX ' || driver_label || ' · Admin',
             title_ja = customer_label || ' · 運転手 ' || driver_label || ' · Admin',
             title_en = customer_label || ' · Driver ' || driver_label || ' · Admin',
             sub_vi = CASE WHEN plate_no_label != '' THEN 'Nhóm 3 bên · Xe ' || plate_no_label ELSE 'Nhóm 3 bên (KH · Lái xe · Admin)' END,
             sub_ja = CASE WHEN plate_no_label != '' THEN '3者グループ · 車両 ' || plate_no_label ELSE '3者グループ（顧客・運転手・管理者）' END,
             sub_en = CASE WHEN plate_no_label != '' THEN '3-Party Group · Vehicle ' || plate_no_label ELSE '3-Party Group (Customer · Driver · Admin)' END
         WHERE room_type = 'TRIP_GROUP' AND customer_label != '' AND driver_label != ''",
    )
    .execute(pool)
    .await;

    let _ = sqlx::query("UPDATE chat_rooms SET booking_no_label = '' WHERE room_type IN ('CUS_ADMIN', 'DRV_ADMIN')")
        .execute(pool)
        .await;

    Ok(())
}

/// Ensures every authenticated Driver (R02) and Customer (R03/R04/R05) has:
/// 1. Their dedicated 1-1 Admin support room (`DRV_ADMIN` / `CUS_ADMIN`)
/// 2. Deterministic `TRIP_GROUP` rooms (`ROOM-TRIP-<suffix>`) for all their active confirmed/sub_assigned trips
pub async fn ensure_role_default_chat_rooms(pool: &PgPool, claims: &Claims) -> Result<(), ApiError> {
    match claims.role.as_str() {
        "R02" => {
            let Some(ref did) = claims.driver_id else {
                return Ok(());
            };
            let drv_row = crate::db::query(
                "SELECT a.full_name, d.license_class, COALESCE(b.name_vi, 'NORI') AS br_vi,
                        COALESCE(b.name_ja, 'NORI') AS br_ja, COALESCE(b.name_en, 'NORI') AS br_en,
                        COALESCE(v.plate_no, '') AS plate_no
                 FROM driver_profiles d
                 JOIN accounts a ON a.id = d.account_id
                 LEFT JOIN branches b ON b.id = d.branch_id
                 LEFT JOIN vehicles v ON v.id = COALESCE(d.today_vehicle_id, d.default_vehicle_id)
                 WHERE d.id = ?",
            )
            .bind(did)
            .fetch_optional(pool)
            .await?;

            if let Some(dr) = drv_row {
                let dname: String = dr.get("full_name");
                let lic: String = dr.get("license_class");
                let plate: String = dr.get("plate_no");
                let admin_rm_id = if did == "D01" {
                    "ROOM-DRV-ADMIN".to_string()
                } else {
                    format!("ROOM-DRV-ADMIN-{}", did)
                };
                let title = if plate.is_empty() {
                    dname.clone()
                } else {
                    format!("{} ({})", dname, plate)
                };
                let sub_vi = format!("{} · Bằng {}", dr.get::<String, _>("br_vi"), lic);
                let sub_ja = format!("{} · 免許 {}", dr.get::<String, _>("br_ja"), lic);
                let sub_en = format!("{} · License {}", dr.get::<String, _>("br_en"), lic);

                let exists_drv_adm: Option<String> = crate::db::query_scalar(
                    "SELECT id FROM chat_rooms WHERE room_type = 'DRV_ADMIN' AND driver_id = ? LIMIT 1",
                )
                .bind(did)
                .fetch_optional(pool)
                .await?;

                if exists_drv_adm.is_none() {
                    crate::db::query(
                        "INSERT INTO chat_rooms (id, room_type, driver_id, driver_label, plate_no_label, title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en)
                         VALUES (?, 'DRV_ADMIN', ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT (id) DO NOTHING",
                    )
                    .bind(&admin_rm_id)
                    .bind(did)
                    .bind(&dname)
                    .bind(&plate)
                    .bind(&title)
                    .bind(&title)
                    .bind(&title)
                    .bind(&sub_vi)
                    .bind(&sub_ja)
                    .bind(&sub_en)
                    .execute(pool)
                    .await?;
                }

                let trip_rows = crate::db::query(
                    "SELECT DISTINCT ON (COALESCE(NULLIF(b.requester_account_id, ''), LOWER(TRIM(b.passenger_name))))
                            b.id, b.passenger_name, b.requester_account_id, b.vehicle_id, b.is_substitute_bu
                     FROM bookings b
                     WHERE b.driver_id = ?
                       AND b.is_walk_in = 0
                       AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
                     ORDER BY COALESCE(NULLIF(b.requester_account_id, ''), LOWER(TRIM(b.passenger_name))),
                              b.start_date DESC, b.start_time DESC",
                )
                .bind(did)
                .fetch_all(pool)
                .await?;

                for tr in trip_rows {
                    let bid: String = tr.get("id");
                    let pax: String = tr.get("passenger_name");
                    let req_acc: Option<String> = tr.get("requester_account_id");
                    let vid: Option<String> = tr.get("vehicle_id");
                    let is_bu = tr.get::<i64, _>("is_substitute_bu") != 0;
                    let _ = upsert_three_party_chat_room(
                        pool,
                        Some(&bid),
                        req_acc.as_deref(),
                        &pax,
                        Some(did),
                        vid.as_deref(),
                        is_bu,
                    )
                    .await?;
                }
            }
        }
        "R03" | "R04" | "R05" => {
            let acc_row = crate::db::query(
                "SELECT a.full_name, COALESCE(cp.name, 'Khách hàng cá nhân') AS cp_name
                 FROM accounts a
                 LEFT JOIN customer_profiles cp ON cp.id = a.customer_profile_id
                 WHERE a.id = ?",
            )
            .bind(&claims.sub)
            .fetch_optional(pool)
            .await?;

            if let Some(ar) = acc_row {
                let cname: String = ar.get("full_name");
                let cp_name: String = ar.get("cp_name");
                let exists_cus_adm: Option<String> = crate::db::query_scalar(
                    "SELECT id FROM chat_rooms WHERE room_type = 'CUS_ADMIN' AND customer_account_id = ? LIMIT 1",
                )
                .bind(&claims.sub)
                .fetch_optional(pool)
                .await?;

                if exists_cus_adm.is_none() {
                    let admin_rm_id = if claims.sub == "U-C01" {
                        "ROOM-CUS-ADMIN".to_string()
                    } else {
                        format!("ROOM-CUS-ADMIN-{}", claims.sub)
                    };
                    let title = format!("{} ({})", cname, cp_name);
                    crate::db::query(
                        "INSERT INTO chat_rooms (id, room_type, customer_account_id, customer_label, title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en)
                         VALUES (?, 'CUS_ADMIN', ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT (id) DO NOTHING",
                    )
                    .bind(&admin_rm_id)
                    .bind(&claims.sub)
                    .bind(&cname)
                    .bind(&title)
                    .bind(&title)
                    .bind(&title)
                    .bind(&cp_name)
                    .bind(&cp_name)
                    .bind(&cp_name)
                    .execute(pool)
                    .await?;
                }

                // Strictly ONLY trips belonging to this logged-in customer account (1 room per distinct driver_id!)
                let trip_rows = crate::db::query(
                    "SELECT DISTINCT ON (b.driver_id)
                            b.id, b.passenger_name, b.driver_id, b.vehicle_id, b.is_substitute_bu
                     FROM bookings b
                     WHERE b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
                       AND COALESCE(b.driver_id, '') != ''
                       AND (
                           b.requester_account_id = ?
                           OR (
                               COALESCE(b.requester_account_id, '') = ''
                               AND LOWER(TRIM(b.passenger_name)) = LOWER(TRIM(?))
                               AND b.contract_id IN (
                                   SELECT contract_id FROM contract_assigned_accounts WHERE account_id = ?
                               )
                           )
                       )
                     ORDER BY b.driver_id, b.start_date DESC, b.start_time DESC",
                )
                .bind(&claims.sub)
                .bind(&cname)
                .bind(&claims.sub)
                .fetch_all(pool)
                .await?;

                for tr in trip_rows {
                    let bid: String = tr.get("id");
                    let pax: String = tr.get("passenger_name");
                    let did: Option<String> = tr.get("driver_id");
                    let vid: Option<String> = tr.get("vehicle_id");
                    let is_bu = tr.get::<i64, _>("is_substitute_bu") != 0;
                    let _ = upsert_three_party_chat_room(
                        pool,
                        Some(&bid),
                        Some(&claims.sub),
                        &pax,
                        did.as_deref(),
                        vid.as_deref(),
                        is_bu,
                    )
                    .await?;
                }
            }
        }
        _ => {}
    }
    Ok(())
}

async fn get_chat_unread_count(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let (unread_count, unread_rooms): (i64, i64) = match auth.0.role.as_str() {
        "R01" => {
            let row = crate::db::query(
                "SELECT COALESCE(SUM(unread_admin), 0)::BIGINT AS total_unread,
                        COUNT(*) FILTER (WHERE unread_admin > 0)::BIGINT AS room_cnt
                 FROM chat_rooms",
            )
            .fetch_one(&state.db)
            .await?;
            (row.get("total_unread"), row.get("room_cnt"))
        }
        "R02" => {
            if let Some(ref did) = auth.0.driver_id {
                let row = crate::db::query(
                    "SELECT COALESCE(SUM(unread_drv), 0)::BIGINT AS total_unread,
                            COUNT(*) FILTER (WHERE unread_drv > 0)::BIGINT AS room_cnt
                     FROM chat_rooms
                     WHERE room_type != 'CUS_ADMIN' AND driver_id = ?",
                )
                .bind(did)
                .fetch_one(&state.db)
                .await?;
                (row.get("total_unread"), row.get("room_cnt"))
            } else {
                (0, 0)
            }
        }
        _ => {
            let row = crate::db::query(
                "SELECT COALESCE(SUM(r.unread_cus), 0)::BIGINT AS total_unread,
                        COUNT(*) FILTER (WHERE r.unread_cus > 0)::BIGINT AS room_cnt
                 FROM chat_rooms r
                 WHERE r.room_type != 'DRV_ADMIN'
                   AND r.customer_account_id = ?",
            )
            .bind(&auth.0.sub)
            .fetch_one(&state.db)
            .await?;
            (row.get("total_unread"), row.get("room_cnt"))
        }
    };

    Ok(api_ok(serde_json::json!({
        "unread_count": unread_count,
        "unread_rooms": unread_rooms,
    })))
}

async fn list_chat_rooms(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<ChatRoomsQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    ensure_role_default_chat_rooms(&state.db, &auth.0).await?;

    let rtype_filter = match q.room_type.as_deref().unwrap_or("all").trim().to_uppercase().as_str() {
        "TRIP_GROUP" => "TRIP_GROUP".to_string(),
        "CUS_ADMIN" => "CUS_ADMIN".to_string(),
        "DRV_ADMIN" => "DRV_ADMIN".to_string(),
        _ => String::new(),
    };
    let kw = q.q.unwrap_or_default().trim().to_lowercase();

    let rows = crate::db::query(
        "SELECT r.*,
                b.customer_profile_id AS booking_cprof,
                a.customer_profile_id AS room_cus_cprof,
                lm.id AS lm_id,
                lm.orig_lang AS lm_orig_lang,
                lm.orig_text AS lm_orig_text,
                lm.created_at AS lm_created_at,
                lm.tr_vi AS lm_tr_vi,
                lm.tr_ja AS lm_tr_ja,
                lm.tr_en AS lm_tr_en
         FROM chat_rooms r
         LEFT JOIN bookings b ON b.id = r.booking_id
         LEFT JOIN accounts a ON a.id = r.customer_account_id
         LEFT JOIN (
             SELECT DISTINCT ON (m.room_id)
                    m.room_id,
                    m.id,
                    m.orig_lang,
                    m.orig_text,
                    m.created_at,
                    t_vi.translated_text AS tr_vi,
                    t_ja.translated_text AS tr_ja,
                    t_en.translated_text AS tr_en,
                    CASE
                      WHEN m.created_at ~ '^\\d{4}-\\d{2}-\\d{2}T' THEN m.created_at::timestamptz
                      WHEN m.created_at ~ '^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}' THEN (m.created_at || 'Z')::timestamptz
                      ELSE TIMESTAMPTZ '1970-01-01T00:00:00Z'
                    END AS sort_ts
             FROM chat_messages m
             LEFT JOIN chat_message_translations t_vi ON t_vi.message_id = m.id AND t_vi.lang = 'vi'
             LEFT JOIN chat_message_translations t_ja ON t_ja.message_id = m.id AND t_ja.lang = 'ja'
             LEFT JOIN chat_message_translations t_en ON t_en.message_id = m.id AND t_en.lang = 'en'
             ORDER BY m.room_id, sort_ts DESC, m.id DESC
         ) lm ON lm.room_id = r.id
         ORDER BY COALESCE(
             lm.sort_ts,
             CASE
               WHEN r.updated_at ~ '^\\d{4}-\\d{2}-\\d{2}T' THEN r.updated_at::timestamptz
               WHEN r.updated_at ~ '^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}' THEN (r.updated_at || 'Z')::timestamptz
               ELSE TIMESTAMPTZ '1970-01-01T00:00:00Z'
             END
         ) DESC, r.id ASC",
    )
    .fetch_all(&state.db)
    .await?;

    let mut filtered = Vec::new();
    let mut seen_group_keys = std::collections::HashSet::new();
    for r in rows {
        let rtype: String = r.get("room_type");
        if !rtype_filter.is_empty() && rtype != rtype_filter {
            continue;
        }
        let cus_acc: Option<String> = r.get("customer_account_id");
        let drv_id: Option<String> = r.get("driver_id");

        match auth.0.role.as_str() {
            "R02" => {
                if rtype == "CUS_ADMIN" || drv_id != auth.0.driver_id {
                    continue;
                }
            }
            "R03" | "R04" | "R05" => {
                if rtype == "DRV_ADMIN" {
                    continue;
                }
                if cus_acc.as_deref() != Some(auth.0.sub.as_str()) {
                    continue;
                }
            }
            _ => {}
        }

        let rid: String = r.get("id");
        let bno: String = r.get("booking_no_label");
        let clabel: String = r.get("customer_label");
        let dedup_key = match rtype.as_str() {
            "CUS_ADMIN" => format!(
                "CUS_ADMIN:{}",
                cus_acc.as_deref().unwrap_or(clabel.trim())
            ),
            "DRV_ADMIN" => format!(
                "DRV_ADMIN:{}",
                drv_id.as_deref().unwrap_or_default()
            ),
            _ => format!(
                "TRIP_GROUP:{}:{}",
                cus_acc
                    .as_deref()
                    .filter(|s| !s.is_empty())
                    .unwrap_or(clabel.trim()),
                drv_id.as_deref().unwrap_or_default()
            ),
        };
        if !seen_group_keys.insert(dedup_key) {
            continue;
        }
        let dlabel: String = r.get("driver_label");
        let is_bu = r.get::<i64, _>("is_substitute_bu") != 0;
        let unread = match auth.0.role.as_str() {
            "R01" => r.get("unread_admin"),
            "R02" => r.get("unread_drv"),
            _ => r.get("unread_cus"),
        };

        let ptitle = build_perspective_title(&auth.0.role, &rtype, &bno, &clabel, &dlabel, is_bu);
        let tvi = {
            let s: String = r.get("title_vi");
            if s.is_empty() { ptitle.clone() } else { s }
        };
        let tja = {
            let s: String = r.get("title_ja");
            if s.is_empty() { tvi.clone() } else { s }
        };
        let ten = {
            let s: String = r.get("title_en");
            if s.is_empty() { tvi.clone() } else { s }
        };
        let svi: String = r.get("sub_vi");
        let sja = {
            let s: String = r.get("sub_ja");
            if s.is_empty() { svi.clone() } else { s }
        };
        let sen = {
            let s: String = r.get("sub_en");
            if s.is_empty() { svi.clone() } else { s }
        };

        let lm_id: Option<String> = r.get("lm_id");
        let (mut lvi, mut lja, mut len, mut ltime) =
            ("—".to_string(), "—".to_string(), "—".to_string(), String::new());
        if lm_id.is_some() {
            let olang: String = r.get::<Option<String>, _>("lm_orig_lang").unwrap_or_default();
            let otext: String = r.get::<Option<String>, _>("lm_orig_text").unwrap_or_default();
            let cat: String = r.get::<Option<String>, _>("lm_created_at").unwrap_or_default();
            let tr_vi: Option<String> = r.get("lm_tr_vi");
            let tr_ja: Option<String> = r.get("lm_tr_ja");
            let tr_en: Option<String> = r.get("lm_tr_en");
            ltime = format_vn_hhmm(&cat);
            let clean_opt = |opt: Option<String>| -> Option<String> {
                opt.filter(|s| !s.trim().is_empty() && !is_placeholder_translation(s))
            };
            let real_olang = detect_source_lang(&otext, &olang);
            lvi = if real_olang == "vi" {
                strip_placeholder_prefix(&otext)
            } else {
                clean_opt(tr_vi)
                    .unwrap_or_else(|| state.translator.translate(&otext, real_olang, "vi"))
            };
            lja = if real_olang == "ja" {
                strip_placeholder_prefix(&otext)
            } else {
                clean_opt(tr_ja)
                    .unwrap_or_else(|| state.translator.translate(&otext, real_olang, "ja"))
            };
            len = if real_olang == "en" {
                strip_placeholder_prefix(&otext)
            } else {
                clean_opt(tr_en)
                    .unwrap_or_else(|| state.translator.translate(&otext, real_olang, "en"))
            };
        }

        if !kw.is_empty() {
            let hay = format!("{} {} {} {} {} {} {} {}", bno, tvi, tja, ten, svi, lvi, lja, len)
                .to_lowercase();
            if !hay.contains(&kw) {
                continue;
            }
        }

        filtered.push(ChatRoomDto {
            id: rid,
            room_type: rtype,
            booking_id: r.get("booking_id"),
            booking_no: bno,
            customer_account_id: cus_acc,
            driver_id: drv_id,
            perspective_title: ptitle,
            title_vi: tvi,
            title_ja: tja,
            title_en: ten,
            sub_vi: svi,
            sub_ja: sja,
            sub_en: sen,
            customer_label: clabel,
            driver_label: dlabel,
            plate_no_label: r.get("plate_no_label"),
            is_substitute_bu: is_bu,
            unread_count: unread,
            last_message_vi: lvi,
            last_message_ja: lja,
            last_message_en: len,
            last_message_time: ltime,
        });
    }

    if let Some(p) = q.page {
        let total = filtered.len() as i64;
        let page = p.max(1);
        let per_page = q.per_page.unwrap_or(20).clamp(1, 100);
        let start = ((page - 1) * per_page) as usize;
        let items: Vec<ChatRoomDto> = filtered
            .into_iter()
            .skip(start)
            .take(per_page as usize)
            .collect();
        return Ok(api_ok(serde_json::json!({
            "items": items,
            "total": total,
            "page": page,
            "per_page": per_page
        })));
    }

    Ok(api_ok(serde_json::to_value(filtered).unwrap_or_default()))
}

#[derive(Deserialize)]
pub struct ViewportQuery {
    pub lang: Option<String>,
    pub limit: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ChatAttachmentDto {
    pub id: String,
    pub file_name: String,
    pub file_ext: String,
    pub content_type: String,
    pub category: String,
    pub size_bytes: i64,
    pub storage_backend: String,
    pub s3_bucket: String,
    pub s3_key: String,
    pub download_path: String,
    pub preview_path: Option<String>,
    pub is_heic: bool,
    pub is_expired_deleted: bool,
    pub expires_at: String,
}

pub async fn load_room_attachments_map(
    pool: &PgPool,
    room_id: Option<&str>,
) -> Result<std::collections::HashMap<String, ChatAttachmentDto>, ApiError> {
    let rows = if let Some(rid) = room_id {
        crate::db::query(
            "SELECT id, message_id, file_name, file_ext, content_type, category, size_bytes,
                    storage_backend, s3_bucket, s3_key, preview_s3_key, is_heic, is_expired_deleted, expires_at
             FROM chat_attachments
             WHERE room_id = ? AND message_id IS NOT NULL",
        )
        .bind(rid)
        .fetch_all(pool)
        .await?
    } else {
        crate::db::query(
            "SELECT id, message_id, file_name, file_ext, content_type, category, size_bytes,
                    storage_backend, s3_bucket, s3_key, preview_s3_key, is_heic, is_expired_deleted, expires_at
             FROM chat_attachments
             WHERE message_id IS NOT NULL",
        )
        .fetch_all(pool)
        .await?
    };

    let mut map = std::collections::HashMap::with_capacity(rows.len());
    for r in rows {
        let Some(mid) = r.get::<Option<String>, _>("message_id") else {
            continue;
        };
        let aid: String = r.get("id");
        let cat: String = r.get("category");
        let is_heic = r.get::<i64, _>("is_heic") != 0;
        let is_del = r.get::<i64, _>("is_expired_deleted") != 0;
        let prev_key: String = r.get("preview_s3_key");
        let preview_path = if !is_del && (cat == "IMAGE" && (!is_heic || !prev_key.is_empty())) {
            Some(format!("/chat/attachments/{}/preview", aid))
        } else {
            None
        };
        map.insert(
            mid,
            ChatAttachmentDto {
                download_path: format!("/chat/attachments/{}/download", aid),
                preview_path,
                id: aid,
                file_name: r.get("file_name"),
                file_ext: r.get("file_ext"),
                content_type: r.get("content_type"),
                category: cat,
                size_bytes: r.get("size_bytes"),
                storage_backend: r.get("storage_backend"),
                s3_bucket: r.get("s3_bucket"),
                s3_key: r.get("s3_key"),
                is_heic,
                is_expired_deleted: is_del,
                expires_at: r.get("expires_at"),
            },
        );
    }
    Ok(map)
}

#[derive(Serialize)]
pub struct ChatMessageDto {
    pub id: String,
    pub room_id: String,
    pub sender_account_id: Option<String>,
    pub sender_role: String,
    pub sender_name: String,
    pub is_own_message: bool,
    pub orig_lang: String,
    pub orig_text: String,
    pub display_text: String,
    pub translations: std::collections::HashMap<String, String>,
    pub attachment: Option<ChatAttachmentDto>,
    pub time: String,
    pub created_at: String,
    pub read_by_admin_at: Option<String>,
    pub read_by_admin_time: Option<String>,
    pub read_by_cus_at: Option<String>,
    pub read_by_cus_time: Option<String>,
    pub read_by_drv_at: Option<String>,
    pub read_by_drv_time: Option<String>,
}

/// Verifies room existence (auto-creating deterministic `ROOM-TRIP-*` rooms for valid bookings if needed),
/// resolves canonical room ID so all 3 parties always share 1 room per booking,
/// and enforces strict horizontal tenant/driver isolation (prevents IDOR).
async fn authorize_room_access(
    pool: &PgPool,
    claims: &Claims,
    room_id: &str,
) -> Result<(String, String), ApiError> {
    ensure_role_default_chat_rooms(pool, claims).await?;

    let mut effective_room_id = room_id.to_string();
    let direct_hit: Option<String> =
        crate::db::query_scalar("SELECT id FROM chat_rooms WHERE id = ? LIMIT 1")
            .bind(&effective_room_id)
            .fetch_optional(pool)
            .await?;

    if direct_hit.is_none() {
        if let Some(rest) = room_id.strip_prefix("ROOM-3P-") {
            if let Some((cus_acc_part, drv_id_part)) = rest.rsplit_once('-') {
                if !cus_acc_part.is_empty() && !drv_id_part.is_empty() {
                    if let Some(resolved) = upsert_three_party_chat_room(
                        pool,
                        None,
                        Some(cus_acc_part),
                        "",
                        Some(drv_id_part),
                        None,
                        false,
                    )
                    .await?
                    {
                        effective_room_id = resolved;
                    }
                }
            }
        } else if let Some(suffix) = room_id.strip_prefix("ROOM-TRIP-") {
            let candidate_bid = if suffix.starts_with("BK-") {
                suffix.to_string()
            } else {
                format!("BK-{}", suffix)
            };
            if let Some(bk) = crate::db::query(
                "SELECT b.id, b.passenger_name, b.requester_account_id, b.driver_id,
                        b.vehicle_id, b.is_substitute_bu
                 FROM bookings b
                 WHERE b.id = ? LIMIT 1",
            )
            .bind(&candidate_bid)
            .fetch_optional(pool)
            .await?
            {
                let bid: String = bk.get("id");
                let pax: String = bk.get("passenger_name");
                let req_acc: Option<String> = bk.get("requester_account_id");
                let did: Option<String> = bk.get("driver_id");
                let vid: Option<String> = bk.get("vehicle_id");
                let is_bu = bk.get::<i64, _>("is_substitute_bu") != 0;
                if let Some(resolved) = upsert_three_party_chat_room(
                    pool,
                    Some(&bid),
                    req_acc.as_deref(),
                    &pax,
                    did.as_deref(),
                    vid.as_deref(),
                    is_bu,
                )
                .await?
                {
                    effective_room_id = resolved;
                }
            }
        }
    }

    let room = crate::db::query(
        "SELECT r.room_type, r.customer_account_id, r.driver_id
         FROM chat_rooms r
         WHERE r.id = ?",
    )
    .bind(&effective_room_id)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| ApiError::not_found("Chat room not found"))?;

    let rtype: String = room.get("room_type");
    let room_cus_acc: Option<String> = room.get("customer_account_id");
    let room_drv_id: Option<String> = room.get("driver_id");

    match claims.role.as_str() {
        "R01" => Ok((effective_room_id, rtype)),
        "R02" => {
            if rtype == "CUS_ADMIN" || room_drv_id != claims.driver_id {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
            Ok((effective_room_id, rtype))
        }
        "R03" | "R04" | "R05" => {
            if rtype == "DRV_ADMIN" || room_cus_acc.as_deref() != Some(claims.sub.as_str()) {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
            Ok((effective_room_id, rtype))
        }
        _ => Err(ApiError::forbidden("MSG-AUTH-E99")),
    }
}

async fn mark_room_messages_read(
    state: &AppState,
    room_id: &str,
    claims: &Claims,
) -> Result<(String, String), ApiError> {
    let now_str = Utc::now().to_rfc3339();
    let read_time_vn = format_vn_hhmm(&now_str);
    let (room_sql, msg_sql, reader_role) = match claims.role.as_str() {
        "R01" => (
            "UPDATE chat_rooms SET unread_admin = 0 WHERE id = ? AND unread_admin > 0",
            "UPDATE chat_messages SET read_by_admin_at = ? WHERE room_id = ? AND read_by_admin_at IS NULL AND sender_role != 'ADMIN'",
            "ADMIN",
        ),
        "R02" => (
            "UPDATE chat_rooms SET unread_drv = 0 WHERE id = ? AND unread_drv > 0",
            "UPDATE chat_messages SET read_by_drv_at = ? WHERE room_id = ? AND read_by_drv_at IS NULL AND sender_role != 'DRV'",
            "DRV",
        ),
        _ => (
            "UPDATE chat_rooms SET unread_cus = 0 WHERE id = ? AND unread_cus > 0",
            "UPDATE chat_messages SET read_by_cus_at = ? WHERE room_id = ? AND read_by_cus_at IS NULL AND sender_role != 'CUS'",
            "CUS",
        ),
    };
    crate::db::query(room_sql)
        .bind(room_id)
        .execute(&state.db)
        .await?;
    let updated_msgs = crate::db::query(msg_sql)
        .bind(&now_str)
        .bind(room_id)
        .execute(&state.db)
        .await?
        .rows_affected();

    if updated_msgs > 0 {
        let reader_name: String = crate::db::query_scalar("SELECT full_name FROM accounts WHERE id = ?")
            .bind(&claims.sub)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or_else(|| reader_role.to_string());
        let _ = state.ws_tx.send(WsEvent::ChatRoomRead {
            room_id: room_id.to_string(),
            reader_role: reader_role.to_string(),
            reader_name,
            read_at: now_str.clone(),
            read_time_vn: read_time_vn.clone(),
        });
    }
    Ok((now_str, read_time_vn))
}

async fn mark_chat_room_read(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(room_id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let (canonical_room_id, _) = authorize_room_access(&state.db, &auth.0, &room_id).await?;
    let (read_at, read_time_vn) =
        mark_room_messages_read(&state, &canonical_room_id, &auth.0).await?;
    Ok(api_ok(serde_json::json!({
        "room_id": canonical_room_id,
        "read": true,
        "read_at": read_at,
        "read_time_vn": read_time_vn
    })))
}

async fn get_room_messages(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(room_id): Path<String>,
    Query(q): Query<ViewportQuery>,
) -> Result<Json<SuccessEnvelope<Vec<ChatMessageDto>>>, ApiError> {
    let (room_id, _) = authorize_room_access(&state.db, &auth.0, &room_id).await?;
    let _ = mark_room_messages_read(&state, &room_id, &auth.0).await?;

    let viewer_lang = q
        .lang
        .unwrap_or_else(|| auth.0.ui_lang.clone())
        .to_lowercase();
    let limit = q.limit.unwrap_or(50).clamp(1, 200);

    let rows = crate::db::query(
        "SELECT id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at,
                read_by_admin_at, read_by_cus_at, read_by_drv_at
         FROM (
            SELECT id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at,
                   read_by_admin_at, read_by_cus_at, read_by_drv_at,
                   CASE
                     WHEN created_at ~ '^\\d{4}-\\d{2}-\\d{2}T' THEN created_at::timestamptz
                     WHEN created_at ~ '^\\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}' THEN (created_at || 'Z')::timestamptz
                     ELSE TIMESTAMPTZ '1970-01-01T00:00:00Z'
                   END AS sort_ts
            FROM chat_messages WHERE room_id = ? ORDER BY sort_ts DESC, id DESC LIMIT ?
         ) sub
         ORDER BY sub.sort_ts ASC, sub.id ASC",
    )
    .bind(&room_id)
    .bind(limit)
    .fetch_all(&state.db)
    .await?;

    let tuples: Vec<(String, String, String)> = rows
        .iter()
        .map(|r| {
            (
                r.get::<String, _>("id"),
                r.get::<String, _>("orig_lang"),
                r.get::<String, _>("orig_text"),
            )
        })
        .collect();

    let mut trans_map = ensure_viewport_translations(
        &state.db,
        state.translator.as_ref(),
        &tuples,
        &viewer_lang,
    )
    .await?;
    let mut att_map = load_room_attachments_map(&state.db, Some(&room_id)).await?;

    let list = rows
        .into_iter()
        .map(|r| {
            let mid: String = r.get("id");
            let attachment = att_map.remove(&mid);
            let sender_acc: Option<String> = r.get("sender_account_id");
            let srole: String = r.get("sender_role");
            let is_own = sender_acc.as_deref() == Some(auth.0.sub.as_str())
                || (auth.0.role == "R01" && srole == "ADMIN");
            let orig_text: String = r.get("orig_text");
            let raw_orig_lang: String = r.get("orig_lang");
            let orig_lang = detect_source_lang(&orig_text, &raw_orig_lang).to_string();
            let mut tmap = trans_map.remove(&mid).unwrap_or_default();
            tmap.entry(orig_lang.clone()).or_insert_with(|| orig_text.clone());
            for tl in ["vi", "ja", "en"] {
                if !tmap.contains_key(tl) {
                    tmap.insert(tl.to_string(), state.translator.translate(&orig_text, &orig_lang, tl));
                }
            }
            let display_text = if is_own {
                orig_text.clone()
            } else {
                tmap.get(&viewer_lang)
                    .cloned()
                    .unwrap_or_else(|| orig_text.clone())
            };
            let cat: String = r.get("created_at");
            let hhmm = format_vn_hhmm(&cat);
            let r_adm: Option<String> = r.get("read_by_admin_at");
            let r_cus: Option<String> = r.get("read_by_cus_at");
            let r_drv: Option<String> = r.get("read_by_drv_at");

            ChatMessageDto {
                id: mid,
                room_id: r.get("room_id"),
                sender_account_id: sender_acc,
                sender_role: srole,
                sender_name: r.get("sender_name"),
                is_own_message: is_own,
                orig_lang,
                orig_text,
                display_text,
                translations: tmap,
                attachment,
                time: hhmm,
                created_at: cat,
                read_by_admin_time: r_adm.as_deref().map(format_vn_hhmm),
                read_by_admin_at: r_adm,
                read_by_cus_time: r_cus.as_deref().map(format_vn_hhmm),
                read_by_cus_at: r_cus,
                read_by_drv_time: r_drv.as_deref().map(format_vn_hhmm),
                read_by_drv_at: r_drv,
            }
        })
        .collect();

    Ok(api_ok(list))
}

#[derive(Deserialize)]
pub struct SendMessageReq {
    pub text: String,
    pub orig_lang: Option<String>,
}

async fn send_room_message(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(room_id): Path<String>,
    Json(req): Json<SendMessageReq>,
) -> Result<Json<SuccessEnvelope<ChatMessageDto>>, ApiError> {
    let trimmed = req.text.trim();
    if trimmed.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let (room_id, room_type) = authorize_room_access(&state.db, &auth.0, &room_id).await?;

    let sender_name: String =
        crate::db::query_scalar("SELECT full_name FROM accounts WHERE id = ?")
            .bind(&auth.0.sub)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or_else(|| "NORI User".to_string());

    let sender_role = match auth.0.role.as_str() {
        "R01" => "ADMIN",
        "R02" => "DRV",
        _ => "CUS",
    };

    let fallback_lang = match req
        .orig_lang
        .as_deref()
        .unwrap_or(&auth.0.ui_lang)
        .to_lowercase()
        .as_str()
    {
        "ja" => "ja",
        "en" => "en",
        _ => "vi",
    };
    let orig_lang = detect_source_lang(trimmed, fallback_lang);

    let msg_id = format!("MSG-{}", Uuid::new_v4());
    let now_str = Utc::now().to_rfc3339();
    let hhmm = format_vn_hhmm(&now_str);

    let init_adm_read = if sender_role == "ADMIN" { Some(now_str.clone()) } else { None };
    let init_cus_read = if sender_role == "CUS" { Some(now_str.clone()) } else { None };
    let init_drv_read = if sender_role == "DRV" { Some(now_str.clone()) } else { None };

    crate::db::query(
        "INSERT INTO chat_messages (
            id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at,
            read_by_admin_at, read_by_cus_at, read_by_drv_at
         )
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&msg_id)
    .bind(&room_id)
    .bind(&auth.0.sub)
    .bind(sender_role)
    .bind(&sender_name)
    .bind(orig_lang)
    .bind(trimmed)
    .bind(&now_str)
    .bind(&init_adm_read)
    .bind(&init_cus_read)
    .bind(&init_drv_read)
    .execute(&state.db)
    .await?;

    let mut translations = std::collections::HashMap::new();
    translations.insert(orig_lang.to_string(), trimmed.to_string());
    let targets: Vec<&'static str> = ["vi", "ja", "en"]
        .into_iter()
        .filter(|t| *t != orig_lang)
        .collect();
    let translated_pairs = futures_util::future::join_all(targets.into_iter().map(|target| {
        let translator = state.translator.clone();
        async move {
            let tr = translator.translate_async(trimmed, orig_lang, target).await;
            (target, tr)
        }
    }))
    .await;

    for (target, tr) in translated_pairs {
        crate::db::query(
            "INSERT INTO chat_message_translations (message_id, lang, translated_text)
             VALUES (?, ?, ?)
             ON CONFLICT (message_id, lang) DO UPDATE SET translated_text = EXCLUDED.translated_text",
        )
        .bind(&msg_id)
        .bind(target)
        .bind(&tr)
        .execute(&state.db)
        .await?;
        translations.insert(target.to_string(), tr);
    }

    match sender_role {
        "ADMIN" => {
            crate::db::query(
                "UPDATE chat_rooms
                 SET updated_at = ?,
                     unread_admin = 0,
                     unread_drv = CASE WHEN room_type IN ('TRIP_GROUP', 'DRV_ADMIN') AND driver_id IS NOT NULL THEN unread_drv + 1 ELSE unread_drv END,
                     unread_cus = CASE WHEN room_type IN ('TRIP_GROUP', 'CUS_ADMIN') THEN unread_cus + 1 ELSE unread_cus END
                 WHERE id = ?",
            )
            .bind(&now_str)
            .bind(&room_id)
            .execute(&state.db)
            .await?;
        }
        "DRV" => {
            crate::db::query(
                "UPDATE chat_rooms
                 SET updated_at = ?,
                     unread_drv = 0,
                     unread_admin = unread_admin + 1,
                     unread_cus = CASE WHEN room_type = 'TRIP_GROUP' THEN unread_cus + 1 ELSE unread_cus END
                 WHERE id = ?",
            )
            .bind(&now_str)
            .bind(&room_id)
            .execute(&state.db)
            .await?;
        }
        _ => {
            let _ = room_type;
            crate::db::query(
                "UPDATE chat_rooms
                 SET updated_at = ?,
                     unread_cus = 0,
                     unread_admin = unread_admin + 1,
                     unread_drv = CASE WHEN room_type = 'TRIP_GROUP' AND driver_id IS NOT NULL THEN unread_drv + 1 ELSE unread_drv END
                 WHERE id = ?",
            )
            .bind(&now_str)
            .bind(&room_id)
            .execute(&state.db)
            .await?;
        }
    }

    let _ = state.ws_tx.send(WsEvent::ChatMessage {
        room_id: room_id.clone(),
        message_id: msg_id.clone(),
        sender_role: sender_role.to_string(),
        sender_name: sender_name.clone(),
        orig_lang: orig_lang.to_string(),
        orig_text: trimmed.to_string(),
        translations: serde_json::to_value(&translations).unwrap_or_default(),
        attachment: None,
        created_at: now_str.clone(),
    });

    Ok(api_ok_msg(
        "MSG-CHAT-S01",
        ChatMessageDto {
            id: msg_id,
            room_id,
            sender_account_id: Some(auth.0.sub),
            sender_role: sender_role.to_string(),
            sender_name,
            is_own_message: true,
            orig_lang: orig_lang.to_string(),
            orig_text: trimmed.to_string(),
            display_text: trimmed.to_string(),
            translations,
            attachment: None,
            time: hhmm,
            created_at: now_str,
            read_by_admin_time: init_adm_read.as_deref().map(format_vn_hhmm),
            read_by_admin_at: init_adm_read,
            read_by_cus_time: init_cus_read.as_deref().map(format_vn_hhmm),
            read_by_cus_at: init_cus_read,
            read_by_drv_time: init_drv_read.as_deref().map(format_vn_hhmm),
            read_by_drv_at: init_drv_read,
        },
    ))
}

#[derive(Deserialize)]
struct Base64AttachmentUploadReq {
    file_name: String,
    content_type: Option<String>,
    data_base64: String,
    caption: Option<String>,
    orig_lang: Option<String>,
    /// Optional ISO RFC3339 override for deterministic 2-month retention tests (R01 Admin only)
    expires_at_override: Option<String>,
}

async fn upload_room_attachment(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(room_id): Path<String>,
    headers: HeaderMap,
    req: axum::extract::Request,
) -> Result<Json<SuccessEnvelope<ChatMessageDto>>, ApiError> {
    let (room_id, _room_type) = authorize_room_access(&state.db, &auth.0, &room_id).await?;

    let ct_header = headers
        .get(CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_ascii_lowercase();

    let (raw_file_name, declared_mime, file_bytes, caption_opt, orig_lang_opt, expires_override) =
        if ct_header.starts_with("multipart/form-data") {
            use axum::extract::FromRequest;
            let mut mp = Multipart::from_request(req, &state)
                .await
                .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?;

            let mut fname = String::new();
            let mut fmime: Option<String> = None;
            let mut fbytes: Vec<u8> = Vec::new();
            let mut cap: Option<String> = None;
            let mut olang: Option<String> = None;
            let mut exp_ov: Option<String> = None;

            while let Some(field) = mp
                .next_field()
                .await
                .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?
            {
                let name = field.name().unwrap_or("").to_string();
                match name.as_str() {
                    "file" => {
                        fname = field.file_name().unwrap_or("attachment").to_string();
                        fmime = field.content_type().map(|s| s.to_string());
                        let b: Bytes = field
                            .bytes()
                            .await
                            .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?;
                        fbytes = b.to_vec();
                    }
                    "caption" | "text" => {
                        if let Ok(txt) = field.text().await {
                            cap = Some(txt);
                        }
                    }
                    "orig_lang" => {
                        if let Ok(txt) = field.text().await {
                            olang = Some(txt);
                        }
                    }
                    "expires_at_override" => {
                        if let Ok(txt) = field.text().await {
                            exp_ov = Some(txt);
                        }
                    }
                    _ => {}
                }
            }
            (fname, fmime, fbytes, cap, olang, exp_ov)
        } else {
            use axum::extract::FromRequest;
            let Json(body) = Json::<Base64AttachmentUploadReq>::from_request(req, &state)
                .await
                .map_err(|e| ApiError::bad_request_detail("MSG-COM-E01", e.to_string()))?;
            let raw_b64 = body
                .data_base64
                .split_once(',')
                .map(|(_, b64)| b64)
                .unwrap_or(body.data_base64.as_str())
                .trim();
            let decoded = base64::engine::general_purpose::STANDARD
                .decode(raw_b64)
                .map_err(|_| {
                    ApiError::bad_request_detail("MSG-COM-E01", "Dữ liệu tệp Base64 không hợp lệ.")
                })?;
            (
                body.file_name,
                body.content_type,
                decoded,
                body.caption,
                body.orig_lang,
                body.expires_at_override,
            )
        };

    let classified =
        validate_and_classify_chat_file(&raw_file_name, declared_mime.as_deref(), &file_bytes)?;
    let s3_cfg = ChatS3Config::from_env();
    let att_id = format!("ATT-{}", Uuid::new_v4());
    let s3_key = s3_cfg.build_object_key(&room_id, &att_id, &classified.sanitized_name);

    let storage_backend = s3_cfg
        .put_object(&s3_key, &classified.content_type, &file_bytes)
        .await?;

    let mut preview_s3_key = String::new();
    if classified.is_heic {
        if let Some(jpeg_bytes) = try_convert_heic_to_jpeg_preview(&file_bytes).await {
            let prev_key = format!("{}_preview.jpg", s3_key);
            if s3_cfg
                .put_object(&prev_key, "image/jpeg", &jpeg_bytes)
                .await
                .is_ok()
            {
                preview_s3_key = prev_key;
            }
        }
    }

    let sender_name: String =
        crate::db::query_scalar("SELECT full_name FROM accounts WHERE id = ?")
            .bind(&auth.0.sub)
            .fetch_optional(&state.db)
            .await?
            .unwrap_or_else(|| "NORI User".to_string());

    let sender_role = match auth.0.role.as_str() {
        "R01" => "ADMIN",
        "R02" => "DRV",
        _ => "CUS",
    };

    let fallback_lang = match orig_lang_opt
        .as_deref()
        .unwrap_or(&auth.0.ui_lang)
        .to_lowercase()
        .as_str()
    {
        "ja" => "ja",
        "en" => "en",
        _ => "vi",
    };

    let custom_caption = caption_opt
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("");

    let (auto_vi, auto_ja, auto_en) = match classified.category {
        "IMAGE" => (
            format!("📷 Đã gửi ảnh: {}", classified.sanitized_name),
            format!("📷 画像を送信: {}", classified.sanitized_name),
            format!("📷 Sent image: {}", classified.sanitized_name),
        ),
        "EXCEL" => (
            format!("📊 Đã gửi file Excel: {}", classified.sanitized_name),
            format!("📊 Excelファイルを送信: {}", classified.sanitized_name),
            format!("📊 Sent Excel file: {}", classified.sanitized_name),
        ),
        "WORD" => (
            format!("📝 Đã gửi file Word: {}", classified.sanitized_name),
            format!("📝 Wordファイルを送信: {}", classified.sanitized_name),
            format!("📝 Sent Word file: {}", classified.sanitized_name),
        ),
        _ => (
            format!("📕 Đã gửi file PDF: {}", classified.sanitized_name),
            format!("📕 PDFファイルを送信: {}", classified.sanitized_name),
            format!("📕 Sent PDF file: {}", classified.sanitized_name),
        ),
    };

    let (msg_text, orig_lang, translations) = if !custom_caption.is_empty() {
        let detected = detect_source_lang(custom_caption, fallback_lang);
        let mut tmap = std::collections::HashMap::new();
        tmap.insert(detected.to_string(), custom_caption.to_string());
        for target in ["vi", "ja", "en"] {
            if target != detected {
                let tr = state
                    .translator
                    .translate_async(custom_caption, detected, target)
                    .await;
                tmap.insert(target.to_string(), tr);
            }
        }
        (custom_caption.to_string(), detected.to_string(), tmap)
    } else {
        let mut tmap = std::collections::HashMap::new();
        tmap.insert("vi".to_string(), auto_vi.clone());
        tmap.insert("ja".to_string(), auto_ja.clone());
        tmap.insert("en".to_string(), auto_en.clone());
        let orig = match fallback_lang {
            "ja" => auto_ja,
            "en" => auto_en,
            _ => auto_vi,
        };
        (orig, fallback_lang.to_string(), tmap)
    };

    let now = Utc::now();
    let now_str = now.to_rfc3339();
    let hhmm = format_vn_hhmm(&now_str);
    let expires_at = if auth.0.role == "R01" {
        expires_override
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| compute_chat_file_expires_at(now, s3_cfg.retention_days))
    } else {
        compute_chat_file_expires_at(now, s3_cfg.retention_days)
    };

    let msg_id = format!("MSG-{}", Uuid::new_v4());
    let init_adm_read = if sender_role == "ADMIN" { Some(now_str.clone()) } else { None };
    let init_cus_read = if sender_role == "CUS" { Some(now_str.clone()) } else { None };
    let init_drv_read = if sender_role == "DRV" { Some(now_str.clone()) } else { None };

    crate::db::query(
        "INSERT INTO chat_messages (
            id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at,
            read_by_admin_at, read_by_cus_at, read_by_drv_at
         )
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&msg_id)
    .bind(&room_id)
    .bind(&auth.0.sub)
    .bind(sender_role)
    .bind(&sender_name)
    .bind(&orig_lang)
    .bind(&msg_text)
    .bind(&now_str)
    .bind(&init_adm_read)
    .bind(&init_cus_read)
    .bind(&init_drv_read)
    .execute(&state.db)
    .await?;

    for (tl, tr_txt) in &translations {
        if tl != &orig_lang {
            crate::db::query(
                "INSERT INTO chat_message_translations (message_id, lang, translated_text)
                 VALUES (?, ?, ?)
                 ON CONFLICT (message_id, lang) DO UPDATE SET translated_text = EXCLUDED.translated_text",
            )
            .bind(&msg_id)
            .bind(tl)
            .bind(tr_txt)
            .execute(&state.db)
            .await?;
        }
    }

    let size_bytes = file_bytes.len() as i64;
    crate::db::query(
        "INSERT INTO chat_attachments (
            id, message_id, room_id, uploader_account_id, file_name, file_ext, content_type,
            category, size_bytes, storage_backend, s3_bucket, s3_key, preview_s3_key,
            is_heic, is_expired_deleted, expires_at, created_at
         )
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?)",
    )
    .bind(&att_id)
    .bind(&msg_id)
    .bind(&room_id)
    .bind(&auth.0.sub)
    .bind(&classified.sanitized_name)
    .bind(&classified.ext)
    .bind(&classified.content_type)
    .bind(classified.category)
    .bind(size_bytes)
    .bind(storage_backend)
    .bind(&s3_cfg.bucket)
    .bind(&s3_key)
    .bind(&preview_s3_key)
    .bind(if classified.is_heic { 1_i64 } else { 0_i64 })
    .bind(&expires_at)
    .bind(&now_str)
    .execute(&state.db)
    .await?;

    match sender_role {
        "ADMIN" => {
            crate::db::query(
                "UPDATE chat_rooms
                 SET updated_at = ?,
                     unread_admin = 0,
                     unread_drv = CASE WHEN room_type IN ('TRIP_GROUP', 'DRV_ADMIN') AND driver_id IS NOT NULL THEN unread_drv + 1 ELSE unread_drv END,
                     unread_cus = CASE WHEN room_type IN ('TRIP_GROUP', 'CUS_ADMIN') THEN unread_cus + 1 ELSE unread_cus END
                 WHERE id = ?",
            )
            .bind(&now_str)
            .bind(&room_id)
            .execute(&state.db)
            .await?;
        }
        "DRV" => {
            crate::db::query(
                "UPDATE chat_rooms
                 SET updated_at = ?,
                     unread_drv = 0,
                     unread_admin = unread_admin + 1,
                     unread_cus = CASE WHEN room_type = 'TRIP_GROUP' THEN unread_cus + 1 ELSE unread_cus END
                 WHERE id = ?",
            )
            .bind(&now_str)
            .bind(&room_id)
            .execute(&state.db)
            .await?;
        }
        _ => {
            crate::db::query(
                "UPDATE chat_rooms
                 SET updated_at = ?,
                     unread_cus = 0,
                     unread_admin = unread_admin + 1,
                     unread_drv = CASE WHEN room_type = 'TRIP_GROUP' AND driver_id IS NOT NULL THEN unread_drv + 1 ELSE unread_drv END
                 WHERE id = ?",
            )
            .bind(&now_str)
            .bind(&room_id)
            .execute(&state.db)
            .await?;
        }
    }

    let preview_path = if classified.category == "IMAGE" && (!classified.is_heic || !preview_s3_key.is_empty()) {
        Some(format!("/chat/attachments/{}/preview", att_id))
    } else {
        None
    };

    let att_dto = ChatAttachmentDto {
        download_path: format!("/chat/attachments/{}/download", att_id),
        preview_path,
        id: att_id,
        file_name: classified.sanitized_name,
        file_ext: classified.ext,
        content_type: classified.content_type,
        category: classified.category.to_string(),
        size_bytes,
        storage_backend: storage_backend.to_string(),
        s3_bucket: s3_cfg.bucket,
        s3_key,
        is_heic: classified.is_heic,
        is_expired_deleted: false,
        expires_at,
    };

    let _ = state.ws_tx.send(WsEvent::ChatMessage {
        room_id: room_id.clone(),
        message_id: msg_id.clone(),
        sender_role: sender_role.to_string(),
        sender_name: sender_name.clone(),
        orig_lang: orig_lang.clone(),
        orig_text: msg_text.clone(),
        translations: serde_json::to_value(&translations).unwrap_or_default(),
        attachment: serde_json::to_value(&att_dto).ok(),
        created_at: now_str.clone(),
    });
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "chatMessages".to_string(),
    });

    Ok(api_ok_msg(
        "MSG-CHAT-S01",
        ChatMessageDto {
            id: msg_id,
            room_id,
            sender_account_id: Some(auth.0.sub),
            sender_role: sender_role.to_string(),
            sender_name,
            is_own_message: true,
            orig_lang,
            orig_text: msg_text.clone(),
            display_text: msg_text,
            translations,
            attachment: Some(att_dto),
            time: hhmm,
            created_at: now_str,
            read_by_admin_time: init_adm_read.as_deref().map(format_vn_hhmm),
            read_by_admin_at: init_adm_read,
            read_by_cus_time: init_cus_read.as_deref().map(format_vn_hhmm),
            read_by_cus_at: init_cus_read,
            read_by_drv_time: init_drv_read.as_deref().map(format_vn_hhmm),
            read_by_drv_at: init_drv_read,
        },
    ))
}

async fn resolve_attachment_claims(
    state: &AppState,
    headers: &HeaderMap,
    q: &WsAuthQuery,
) -> Result<Claims, ApiError> {
    let bearer_tok = headers
        .get(AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.strip_prefix("Bearer "));
    let tok = q
        .token
        .as_deref()
        .filter(|t| !t.trim().is_empty())
        .or(bearer_tok)
        .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;
    verify_active_jwt(&state.db, &state.jwt_secret, tok).await
}

async fn download_chat_attachment(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(att_id): Path<String>,
    Query(q): Query<WsAuthQuery>,
) -> Result<Response, ApiError> {
    let claims = resolve_attachment_claims(&state, &headers, &q).await?;
    let row = crate::db::query(
        "SELECT room_id, file_name, content_type, category, storage_backend, s3_key, is_expired_deleted, expires_at
         FROM chat_attachments WHERE id = ? LIMIT 1",
    )
    .bind(&att_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Chat attachment not found"))?;

    let room_id: String = row.get("room_id");
    let _ = authorize_room_access(&state.db, &claims, &room_id).await?;

    let is_del = row.get::<i64, _>("is_expired_deleted") != 0;
    let expires_at: String = row.get("expires_at");
    if is_del
        || chrono::DateTime::parse_from_rfc3339(&expires_at)
            .map(|dt| dt.with_timezone(&Utc) <= Utc::now())
            .unwrap_or(false)
    {
        let _ = cleanup_expired_chat_attachments(&state.db).await;
        return Err(ApiError::not_found(
            "Tệp đính kèm đã quá hạn 2 tháng lưu trữ và đã được xóa tự động khỏi S3.",
        ));
    }

    let backend: String = row.get("storage_backend");
    let s3_key: String = row.get("s3_key");
    let content_type: String = row.get("content_type");
    let file_name: String = row.get("file_name");
    let category: String = row.get("category");

    let cfg = ChatS3Config::from_env();
    let bytes = cfg.get_object(&backend, &s3_key).await?;
    let force_download = q
        .download
        .as_deref()
        .map(|v| matches!(v.trim(), "1" | "true" | "yes"))
        .unwrap_or(false);
    let disposition_kind = if !force_download && (category == "IMAGE" || category == "PDF") {
        "inline"
    } else {
        "attachment"
    };
    let ascii_fallback: String = file_name
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_' | ' ' | '(' | ')') {
                c
            } else {
                '_'
            }
        })
        .collect();
    let utf8_encoded: String = file_name
        .as_bytes()
        .iter()
        .map(|b| {
            if b.is_ascii_alphanumeric() || matches!(*b, b'.' | b'-' | b'_') {
                (*b as char).to_string()
            } else {
                format!("%{:02X}", b)
            }
        })
        .collect();
    let disp = format!(
        "{}; filename=\"{}\"; filename*=UTF-8''{}",
        disposition_kind,
        if ascii_fallback.trim().is_empty() {
            "attachment"
        } else {
            ascii_fallback.trim()
        },
        utf8_encoded
    );

    Response::builder()
        .status(StatusCode::OK)
        .header(CONTENT_TYPE, content_type)
        .header(CONTENT_DISPOSITION, disp)
        .header(CACHE_CONTROL, "private, max-age=3600")
        .header(X_CONTENT_TYPE_OPTIONS, "nosniff")
        .header(
            CONTENT_SECURITY_POLICY,
            "default-src 'none'; img-src 'self' data:; style-src 'unsafe-inline'; sandbox",
        )
        .body(Body::from(bytes))
        .map_err(ApiError::internal)
}

async fn preview_chat_attachment(
    State(state): State<AppState>,
    headers: HeaderMap,
    Path(att_id): Path<String>,
    Query(q): Query<WsAuthQuery>,
) -> Result<Response, ApiError> {
    let claims = resolve_attachment_claims(&state, &headers, &q).await?;
    let row = crate::db::query(
        "SELECT room_id, file_name, content_type, storage_backend, s3_key, preview_s3_key, is_heic, is_expired_deleted
         FROM chat_attachments WHERE id = ? LIMIT 1",
    )
    .bind(&att_id)
    .fetch_optional(&state.db)
    .await?
    .ok_or_else(|| ApiError::not_found("Chat attachment not found"))?;

    let room_id: String = row.get("room_id");
    let _ = authorize_room_access(&state.db, &claims, &room_id).await?;

    if row.get::<i64, _>("is_expired_deleted") != 0 {
        return Err(ApiError::not_found("Attachment expired after 2 months"));
    }

    let backend: String = row.get("storage_backend");
    let s3_key: String = row.get("s3_key");
    let prev_key: String = row.get("preview_s3_key");
    let is_heic = row.get::<i64, _>("is_heic") != 0;
    let content_type: String = row.get("content_type");
    let cfg = ChatS3Config::from_env();

    let (target_key, out_ct) = if is_heic && !prev_key.is_empty() {
        (prev_key, "image/jpeg".to_string())
    } else {
        (s3_key, content_type)
    };

    let bytes = cfg.get_object(&backend, &target_key).await?;
    Response::builder()
        .status(StatusCode::OK)
        .header(CONTENT_TYPE, out_ct)
        .header(CACHE_CONTROL, "private, max-age=86400")
        .header(X_CONTENT_TYPE_OPTIONS, "nosniff")
        .header(
            CONTENT_SECURITY_POLICY,
            "default-src 'none'; img-src 'self' data:; style-src 'unsafe-inline'; sandbox",
        )
        .body(Body::from(bytes))
        .map_err(ApiError::internal)
}

async fn trigger_cleanup_expired_attachments(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let cfg = ChatS3Config::from_env();
    let purged = cleanup_expired_chat_attachments(&state.db).await?;
    if purged > 0 {
        let _ = state.ws_tx.send(WsEvent::StateSynced {
            collection: "chatMessages".to_string(),
        });
    }
    Ok(api_ok(serde_json::json!({
        "purged_count": purged,
        "retention_days": cfg.retention_days,
        "storage_backend": cfg.storage_backend_name(),
        "s3_bucket": cfg.bucket,
    })))
}

async fn get_chat_storage_status(
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let cfg = ChatS3Config::from_env();
    let is_admin = auth.0.role == "R01";
    Ok(api_ok(serde_json::json!({
        "storage_backend": cfg.storage_backend_name(),
        "remote_s3_configured": cfg.is_remote_s3_configured(),
        "s3_bucket": if is_admin { Some(cfg.bucket) } else { None },
        "s3_region": if is_admin { Some(cfg.region) } else { None },
        "retention_days": cfg.retention_days,
        "allowed_formats": ["xlsx", "xls", "csv", "docx", "doc", "pdf", "jpg", "jpeg", "png", "webp", "gif", "heic", "heif"],
        "max_size_mb": 25
    })))
}

#[derive(Deserialize)]
pub struct WsAuthQuery {
    pub token: Option<String>,
    pub download: Option<String>,
}

async fn ws_chat_handler(
    ws: WebSocketUpgrade,
    headers: HeaderMap,
    State(state): State<AppState>,
    Query(q): Query<WsAuthQuery>,
) -> Result<impl IntoResponse, ApiError> {
    let bearer_tok = headers
        .get(AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|s| s.strip_prefix("Bearer "));
    let tok = q
        .token
        .as_deref()
        .filter(|t| !t.trim().is_empty())
        .or(bearer_tok)
        .ok_or_else(|| ApiError::unauthorized("MSG-AUTH-E99"))?;
    let claims = verify_active_jwt(&state.db, &state.jwt_secret, tok).await?;
    Ok(ws.on_upgrade(move |socket| handle_ws_socket(socket, state, claims)))
}

/// Scopes realtime `GpsUpdated` WebSocket frames so non-admin roles only receive telemetry
/// for vehicles tied to their own driver profile or active customer bookings/contracts.
async fn authorize_ws_gps_event(pool: &PgPool, claims: &Claims, vehicle_id: &str) -> bool {
    match claims.role.as_str() {
        "R01" => true,
        "R02" => {
            let Some(ref did) = claims.driver_id else {
                return false;
            };
            let cnt: i64 = crate::db::query_scalar(
                "SELECT COUNT(*) FROM vehicles v
                 WHERE v.id = ?
                   AND (
                       EXISTS (SELECT 1 FROM driver_profiles dp WHERE dp.id = ? AND (dp.default_vehicle_id = v.id OR dp.today_vehicle_id = v.id))
                       OR EXISTS (SELECT 1 FROM bookings bk WHERE bk.driver_id = ? AND bk.vehicle_id = v.id)
                   )",
            )
            .bind(vehicle_id)
            .bind(did)
            .bind(did)
            .fetch_one(pool)
            .await
            .unwrap_or(0);
            cnt > 0
        }
        "R03" | "R04" | "R05" => {
            let cprof = claims.customer_profile_id.as_deref().unwrap_or("");
            let cnt: i64 = crate::db::query_scalar(
                "SELECT COUNT(*) FROM bookings bk
                 WHERE bk.vehicle_id = ?
                   AND bk.status NOT IN ('CANCELLED', 'REJECTED')
                   AND (
                       bk.requester_account_id = ?
                       OR (? != '' AND bk.customer_profile_id = ?)
                   )",
            )
            .bind(vehicle_id)
            .bind(&claims.sub)
            .bind(cprof)
            .bind(cprof)
            .fetch_one(pool)
            .await
            .unwrap_or(0);
            cnt > 0
        }
        _ => false,
    }
}

async fn handle_ws_socket(mut socket: WebSocket, state: AppState, claims: Claims) {
    let mut rx = state.ws_tx.subscribe();
    let mut ping_interval = tokio::time::interval(std::time::Duration::from_secs(25));
    // Skip immediate first tick
    ping_interval.tick().await;

    loop {
        tokio::select! {
            recv_res = rx.recv() => {
                match recv_res {
                    Ok(evt) => {
                        let allowed = match &evt {
                            WsEvent::ChatMessage { room_id, .. } | WsEvent::ChatRoomRead { room_id, .. } => {
                                authorize_room_access(&state.db, &claims, room_id)
                                    .await
                                    .is_ok()
                            }
                            WsEvent::NotificationCreated { .. } | WsEvent::MorningAlertCreated { .. } => {
                                claims.role == "R01"
                            }
                            WsEvent::GpsUpdated { vehicle_id, .. } => {
                                authorize_ws_gps_event(&state.db, &claims, vehicle_id).await
                            }
                            WsEvent::AppNotification {
                                target_role,
                                target_account_id,
                                target_customer_profile_id,
                                target_driver_id,
                                ..
                            } => match claims.role.as_str() {
                                "R01" => true,
                                "R02" => {
                                    target_role == "DRIVER"
                                        && target_driver_id.is_some()
                                        && target_driver_id == &claims.driver_id
                                }
                                "R03" | "R04" | "R05" => {
                                    if target_role != "CUSTOMER" {
                                        false
                                    } else if target_account_id.as_deref() == Some(claims.sub.as_str()) {
                                        true
                                    } else if claims.role == "R05" {
                                        target_customer_profile_id.is_some()
                                            && target_customer_profile_id == &claims.customer_profile_id
                                    } else {
                                        (target_account_id.is_none() || claims.role == "R03")
                                            && target_customer_profile_id.is_some()
                                            && target_customer_profile_id == &claims.customer_profile_id
                                    }
                                }
                                _ => false,
                            },
                            WsEvent::StateSynced { .. } | WsEvent::DatabaseReset { .. } => true,
                        };
                        if !allowed {
                            continue;
                        }
                        if let Ok(json_txt) = serde_json::to_string(&evt) {
                            if socket.send(Message::Text(json_txt.into())).await.is_err() {
                                break;
                            }
                        }
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => {
                        let catchup = WsEvent::StateSynced {
                            collection: "all".to_string(),
                        };
                        if let Ok(json_txt) = serde_json::to_string(&catchup) {
                            if socket.send(Message::Text(json_txt.into())).await.is_err() {
                                break;
                            }
                        }
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
                }
            }
            _ = ping_interval.tick() => {
                if socket.send(Message::Ping(Vec::new().into())).await.is_err() {
                    break;
                }
            }
            incoming = socket.recv() => {
                match incoming {
                    Some(Ok(Message::Ping(payload))) => {
                        if socket.send(Message::Pong(payload)).await.is_err() {
                            break;
                        }
                    }
                    Some(Ok(Message::Text(txt))) => {
                        if txt.trim().eq_ignore_ascii_case("ping")
                            && socket.send(Message::Text("{\"event\":\"Pong\"}".into())).await.is_err()
                        {
                            break;
                        }
                    }
                    Some(Ok(Message::Close(_))) | None | Some(Err(_)) => break,
                    _ => {}
                }
            }
        }
    }
}
