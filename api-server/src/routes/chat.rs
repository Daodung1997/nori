use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        Path, Query, State,
    },
    http::{header::AUTHORIZATION, HeaderMap},
    response::IntoResponse,
    routing::get,
    Json, Router,
};
use chrono::Utc;
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};
use uuid::Uuid;

use crate::{
    auth_guard::{verify_active_jwt, AuthUser, Claims},
    domain::translation::{
        detect_source_lang, ensure_viewport_translations, is_placeholder_translation,
        strip_placeholder_prefix,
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
        .route("/chat/rooms/{id}/read", axum::routing::post(mark_chat_room_read))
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
    booking_no: &str,
    cus_label: &str,
    drv_label: &str,
    is_bu: bool,
) -> String {
    let bu_tag = if is_bu { " (BU)" } else { "" };
    let prefix = if booking_no.is_empty() {
        String::new()
    } else {
        format!("#{} · ", booking_no)
    };

    match room_type {
        "CUS_ADMIN" => {
            if viewer_role == "R01" {
                format!("{}{} (1-1 KH)", prefix, cus_label)
            } else {
                format!("{}Điều phối NORI (1-1)", prefix)
            }
        }
        "DRV_ADMIN" => {
            if viewer_role == "R01" {
                format!("{}{} (1-1 TX)", prefix, drv_label)
            } else {
                format!("{}Điều phối NORI (1-1)", prefix)
            }
        }
        _ => match viewer_role {
            "R01" => format!("{}{} & {}{}", prefix, cus_label, drv_label, bu_tag),
            "R02" => format!("{}{} & Admin{}", prefix, cus_label, bu_tag),
            _ => format!("{}{} & Admin{}", prefix, drv_label, bu_tag),
        },
    }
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
                    "SELECT b.id, b.booking_no, b.passenger_name, b.requester_account_id,
                            b.is_substitute_bu, COALESCE(v.plate_no, '') AS plate_no
                     FROM bookings b
                     LEFT JOIN vehicles v ON v.id = b.vehicle_id
                     LEFT JOIN chat_rooms cr ON cr.booking_id = b.id AND cr.room_type = 'TRIP_GROUP'
                     WHERE b.driver_id = ?
                       AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
                       AND cr.id IS NULL",
                )
                .bind(did)
                .fetch_all(pool)
                .await?;

                for tr in trip_rows {
                    let bid: String = tr.get("id");
                    let rm_id = format!("ROOM-TRIP-{}", bid.strip_prefix("BK-").unwrap_or(&bid));
                    let bno: String = tr.get("booking_no");
                    let pax: String = tr.get("passenger_name");
                    let req_acc: Option<String> = tr.get("requester_account_id");
                    let tplate: String = tr.get("plate_no");
                    let is_bu: i64 = tr.get("is_substitute_bu");
                    let ttitle = format!("{} · {} & {}", bno, pax, dname);
                    crate::db::query(
                        "INSERT INTO chat_rooms (id, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, is_substitute_bu)
                         VALUES (?, 'TRIP_GROUP', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT (id) DO NOTHING",
                    )
                    .bind(&rm_id)
                    .bind(&bid)
                    .bind(req_acc)
                    .bind(did)
                    .bind(&pax)
                    .bind(&dname)
                    .bind(&bno)
                    .bind(&tplate)
                    .bind(&ttitle)
                    .bind(&ttitle)
                    .bind(&ttitle)
                    .bind(is_bu)
                    .execute(pool)
                    .await?;
                }
            }
        }
        "R03" | "R04" | "R05" => {
            let acc_row = crate::db::query(
                "SELECT a.full_name, a.customer_profile_id, COALESCE(cp.name, 'Khách hàng cá nhân') AS cp_name
                 FROM accounts a
                 LEFT JOIN customer_profiles cp ON cp.id = a.customer_profile_id
                 WHERE a.id = ?",
            )
            .bind(&claims.sub)
            .fetch_optional(pool)
            .await?;

            if let Some(ar) = acc_row {
                let cname: String = ar.get("full_name");
                let cprof: Option<String> = ar.get("customer_profile_id");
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

                let trip_rows = crate::db::query(
                    "SELECT b.id, b.booking_no, b.passenger_name, b.requester_account_id, b.driver_id,
                            b.is_substitute_bu, COALESCE(v.plate_no, '') AS plate_no,
                            COALESCE(da.full_name, '') AS drv_name
                     FROM bookings b
                     LEFT JOIN vehicles v ON v.id = b.vehicle_id
                     LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                     LEFT JOIN accounts da ON da.id = dp.account_id
                     LEFT JOIN chat_rooms cr ON cr.booking_id = b.id AND cr.room_type = 'TRIP_GROUP'
                     WHERE b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
                       AND cr.id IS NULL
                       AND (b.requester_account_id = ? OR (? != '' AND b.customer_profile_id = ?))",
                )
                .bind(&claims.sub)
                .bind(cprof.as_deref().unwrap_or(""))
                .bind(cprof.as_deref().unwrap_or(""))
                .fetch_all(pool)
                .await?;

                for tr in trip_rows {
                    let bid: String = tr.get("id");
                    let rm_id = format!("ROOM-TRIP-{}", bid.strip_prefix("BK-").unwrap_or(&bid));
                    let bno: String = tr.get("booking_no");
                    let pax: String = tr.get("passenger_name");
                    let req_acc: Option<String> = tr.get("requester_account_id");
                    let did: Option<String> = tr.get("driver_id");
                    let dname: String = tr.get("drv_name");
                    let tplate: String = tr.get("plate_no");
                    let is_bu: i64 = tr.get("is_substitute_bu");
                    let ttitle = if dname.is_empty() {
                        format!("{} · {}", bno, pax)
                    } else {
                        format!("{} · {} & {}", bno, pax, dname)
                    };
                    crate::db::query(
                        "INSERT INTO chat_rooms (id, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, is_substitute_bu)
                         VALUES (?, 'TRIP_GROUP', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                         ON CONFLICT (id) DO NOTHING",
                    )
                    .bind(&rm_id)
                    .bind(&bid)
                    .bind(req_acc.or_else(|| Some(claims.sub.clone())))
                    .bind(did)
                    .bind(&pax)
                    .bind(&dname)
                    .bind(&bno)
                    .bind(&tplate)
                    .bind(&ttitle)
                    .bind(&ttitle)
                    .bind(&ttitle)
                    .bind(is_bu)
                    .execute(pool)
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
            let cprof = auth.0.customer_profile_id.clone().unwrap_or_default();
            let is_r03 = if auth.0.role == "R03" { 1_i64 } else { 0_i64 };
            let row = crate::db::query(
                "SELECT COALESCE(SUM(r.unread_cus), 0)::BIGINT AS total_unread,
                        COUNT(*) FILTER (WHERE r.unread_cus > 0)::BIGINT AS room_cnt
                 FROM chat_rooms r
                 LEFT JOIN bookings b ON b.id = r.booking_id
                 LEFT JOIN accounts a ON a.id = r.customer_account_id
                 WHERE r.room_type != 'DRV_ADMIN'
                   AND (
                       r.customer_account_id = ?
                       OR (? != '' AND (b.customer_profile_id = ? OR (? = 1 AND a.customer_profile_id = ?)))
                   )",
            )
            .bind(&auth.0.sub)
            .bind(&cprof)
            .bind(&cprof)
            .bind(is_r03)
            .bind(&cprof)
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
    for r in rows {
        let rtype: String = r.get("room_type");
        if !rtype_filter.is_empty() && rtype != rtype_filter {
            continue;
        }
        let cus_acc: Option<String> = r.get("customer_account_id");
        let drv_id: Option<String> = r.get("driver_id");
        let booking_cprof: Option<String> = r.get("booking_cprof");
        let room_cus_cprof: Option<String> = r.get("room_cus_cprof");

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
                let is_direct_owner = cus_acc.as_deref() == Some(auth.0.sub.as_str());
                let same_company = auth.0.customer_profile_id.is_some()
                    && (auth.0.customer_profile_id == booking_cprof
                        || (auth.0.role == "R03" && auth.0.customer_profile_id == room_cus_cprof));
                if !is_direct_owner && !same_company {
                    continue;
                }
            }
            _ => {}
        }

        let rid: String = r.get("id");
        let bno: String = r.get("booking_no_label");
        let clabel: String = r.get("customer_label");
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
        if let Some(suffix) = room_id.strip_prefix("ROOM-TRIP-") {
            let candidate_bid = if suffix.starts_with("BK-") {
                suffix.to_string()
            } else {
                format!("BK-{}", suffix)
            };
            if let Some(existing_rm) = crate::db::query_scalar::<_, String>(
                "SELECT id FROM chat_rooms WHERE booking_id = ? AND room_type = 'TRIP_GROUP' ORDER BY updated_at DESC LIMIT 1",
            )
            .bind(&candidate_bid)
            .fetch_optional(pool)
            .await?
            {
                effective_room_id = existing_rm;
            } else if let Some(bk) = crate::db::query(
                "SELECT b.id, b.booking_no, b.passenger_name, b.requester_account_id, b.driver_id,
                        b.is_substitute_bu, COALESCE(v.plate_no, '') AS plate_no,
                        COALESCE(da.full_name, '') AS drv_name
                 FROM bookings b
                 LEFT JOIN vehicles v ON v.id = b.vehicle_id
                 LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 WHERE b.id = ? LIMIT 1",
            )
            .bind(&candidate_bid)
            .fetch_optional(pool)
            .await?
            {
                let bid: String = bk.get("id");
                let bno: String = bk.get("booking_no");
                let pax: String = bk.get("passenger_name");
                let req_acc: Option<String> = bk.get("requester_account_id");
                let did: Option<String> = bk.get("driver_id");
                let dname: String = bk.get("drv_name");
                let tplate: String = bk.get("plate_no");
                let is_bu: i64 = bk.get("is_substitute_bu");
                let ttitle = if dname.is_empty() {
                    format!("{} · {}", bno, pax)
                } else {
                    format!("{} · {} & {}", bno, pax, dname)
                };
                crate::db::query(
                    "INSERT INTO chat_rooms (id, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, is_substitute_bu)
                     VALUES (?, 'TRIP_GROUP', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                     ON CONFLICT (id) DO NOTHING",
                )
                .bind(&effective_room_id)
                .bind(&bid)
                .bind(req_acc)
                .bind(did)
                .bind(&pax)
                .bind(&dname)
                .bind(&bno)
                .bind(&tplate)
                .bind(&ttitle)
                .bind(&ttitle)
                .bind(&ttitle)
                .bind(is_bu)
                .execute(pool)
                .await?;
            }
        }
    }

    let room = crate::db::query(
        "SELECT r.room_type, r.customer_account_id, r.driver_id,
                b.customer_profile_id AS booking_cprof, a.customer_profile_id AS room_cus_cprof
         FROM chat_rooms r
         LEFT JOIN bookings b ON b.id = r.booking_id
         LEFT JOIN accounts a ON a.id = r.customer_account_id
         WHERE r.id = ?",
    )
    .bind(&effective_room_id)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| ApiError::not_found("Chat room not found"))?;

    let rtype: String = room.get("room_type");
    let room_cus_acc: Option<String> = room.get("customer_account_id");
    let room_drv_id: Option<String> = room.get("driver_id");
    let booking_cprof: Option<String> = room.get("booking_cprof");
    let room_cus_cprof: Option<String> = room.get("room_cus_cprof");

    match claims.role.as_str() {
        "R01" => Ok((effective_room_id, rtype)),
        "R02" => {
            if rtype == "CUS_ADMIN" || room_drv_id != claims.driver_id {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
            Ok((effective_room_id, rtype))
        }
        "R03" | "R04" | "R05" => {
            if rtype == "DRV_ADMIN" {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
            let is_direct_owner = room_cus_acc.as_deref() == Some(claims.sub.as_str());
            let same_company = claims.customer_profile_id.is_some()
                && (claims.customer_profile_id == booking_cprof
                    || (claims.role == "R03" && claims.customer_profile_id == room_cus_cprof));
            if !is_direct_owner && !same_company {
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

    let list = rows
        .into_iter()
        .map(|r| {
            let mid: String = r.get("id");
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
pub struct WsAuthQuery {
    pub token: Option<String>,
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
                            WsEvent::NotificationCreated { .. } => claims.role == "R01",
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
                            _ => true,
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
