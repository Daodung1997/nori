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
    domain::translation::ensure_viewport_translations,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/chat/rooms", get(list_chat_rooms))
        .route(
            "/chat/rooms/{id}/messages",
            get(get_room_messages).post(send_room_message),
        )
        .route("/ws/chat", get(ws_chat_handler))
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
                     WHERE b.driver_id = ? AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED')",
                )
                .bind(did)
                .fetch_all(pool)
                .await?;

                for tr in trip_rows {
                    let bid: String = tr.get("id");
                    let has_rm: Option<String> = crate::db::query_scalar(
                        "SELECT id FROM chat_rooms WHERE booking_id = ? AND room_type = 'TRIP_GROUP' LIMIT 1",
                    )
                    .bind(&bid)
                    .fetch_optional(pool)
                    .await?;
                    if has_rm.is_none() {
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
                     WHERE b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
                       AND (b.requester_account_id = ? OR (? != '' AND b.customer_profile_id = ?))",
                )
                .bind(&claims.sub)
                .bind(cprof.as_deref().unwrap_or(""))
                .bind(cprof.as_deref().unwrap_or(""))
                .fetch_all(pool)
                .await?;

                for tr in trip_rows {
                    let bid: String = tr.get("id");
                    let has_rm: Option<String> = crate::db::query_scalar(
                        "SELECT id FROM chat_rooms WHERE booking_id = ? AND room_type = 'TRIP_GROUP' LIMIT 1",
                    )
                    .bind(&bid)
                    .fetch_optional(pool)
                    .await?;
                    if has_rm.is_none() {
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
        }
        _ => {}
    }
    Ok(())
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
        "SELECT r.*, b.customer_profile_id AS booking_cprof, a.customer_profile_id AS room_cus_cprof
         FROM chat_rooms r
         LEFT JOIN bookings b ON b.id = r.booking_id
         LEFT JOIN accounts a ON a.id = r.customer_account_id
         ORDER BY r.updated_at DESC, r.id ASC",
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

        let last_msg = crate::db::query(
            "SELECT id, orig_lang, orig_text, created_at FROM chat_messages
             WHERE room_id = ? ORDER BY created_at DESC, id DESC LIMIT 1",
        )
        .bind(&rid)
        .fetch_optional(&state.db)
        .await?;

        let (mut lvi, mut lja, mut len, mut ltime) =
            ("—".to_string(), "—".to_string(), "—".to_string(), String::new());
        if let Some(lm) = last_msg {
            let mid: String = lm.get("id");
            let olang: String = lm.get("orig_lang");
            let otext: String = lm.get("orig_text");
            let cat: String = lm.get("created_at");
            ltime = if cat.len() >= 16 && cat.contains('T') {
                cat[11..16].to_string()
            } else {
                cat
            };
            lvi = if olang == "vi" {
                otext.clone()
            } else {
                crate::db::query_scalar(
                    "SELECT translated_text FROM chat_message_translations WHERE message_id = ? AND lang = 'vi'",
                )
                .bind(&mid)
                .fetch_optional(&state.db)
                .await?
                .unwrap_or_else(|| state.translator.translate(&otext, &olang, "vi"))
            };
            lja = if olang == "ja" {
                otext.clone()
            } else {
                crate::db::query_scalar(
                    "SELECT translated_text FROM chat_message_translations WHERE message_id = ? AND lang = 'ja'",
                )
                .bind(&mid)
                .fetch_optional(&state.db)
                .await?
                .unwrap_or_else(|| state.translator.translate(&otext, &olang, "ja"))
            };
            len = if olang == "en" {
                otext
            } else {
                crate::db::query_scalar(
                    "SELECT translated_text FROM chat_message_translations WHERE message_id = ? AND lang = 'en'",
                )
                .bind(&mid)
                .fetch_optional(&state.db)
                .await?
                .unwrap_or_else(|| state.translator.translate(&lvi, "vi", "en"))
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
}

/// Verifies room existence AND enforces strict horizontal tenant/driver isolation (prevents IDOR).
async fn authorize_room_access(
    pool: &PgPool,
    claims: &Claims,
    room_id: &str,
) -> Result<String, ApiError> {
    ensure_role_default_chat_rooms(pool, claims).await?;
    let room = crate::db::query(
        "SELECT r.room_type, r.customer_account_id, r.driver_id,
                b.customer_profile_id AS booking_cprof, a.customer_profile_id AS room_cus_cprof
         FROM chat_rooms r
         LEFT JOIN bookings b ON b.id = r.booking_id
         LEFT JOIN accounts a ON a.id = r.customer_account_id
         WHERE r.id = ?",
    )
    .bind(room_id)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| ApiError::not_found("Chat room not found"))?;

    let rtype: String = room.get("room_type");
    let room_cus_acc: Option<String> = room.get("customer_account_id");
    let room_drv_id: Option<String> = room.get("driver_id");
    let booking_cprof: Option<String> = room.get("booking_cprof");
    let room_cus_cprof: Option<String> = room.get("room_cus_cprof");

    match claims.role.as_str() {
        "R01" => Ok(rtype),
        "R02" => {
            if rtype == "CUS_ADMIN" || room_drv_id != claims.driver_id {
                return Err(ApiError::forbidden("MSG-AUTH-E99"));
            }
            Ok(rtype)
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
            Ok(rtype)
        }
        _ => Err(ApiError::forbidden("MSG-AUTH-E99")),
    }
}

async fn get_room_messages(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(room_id): Path<String>,
    Query(q): Query<ViewportQuery>,
) -> Result<Json<SuccessEnvelope<Vec<ChatMessageDto>>>, ApiError> {
    let _ = authorize_room_access(&state.db, &auth.0, &room_id).await?;

    let viewer_lang = q
        .lang
        .unwrap_or_else(|| auth.0.ui_lang.clone())
        .to_lowercase();
    let limit = q.limit.unwrap_or(50).clamp(1, 200);

    let rows = crate::db::query(
        "SELECT id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at
         FROM (
            SELECT * FROM chat_messages WHERE room_id = ? ORDER BY created_at DESC, id DESC LIMIT ?
         ) sub
         ORDER BY created_at ASC, id ASC",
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
            let orig_lang: String = r.get("orig_lang");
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
            let hhmm = if cat.len() >= 16 && cat.contains('T') {
                cat[11..16].to_string()
            } else {
                cat.clone()
            };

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

    let _ = authorize_room_access(&state.db, &auth.0, &room_id).await?;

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

    let orig_lang = match req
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

    let msg_id = format!("MSG-{}", Uuid::new_v4());
    let now_str = Utc::now().to_rfc3339();
    let hhmm = if now_str.len() >= 16 && now_str.contains('T') {
        now_str[11..16].to_string()
    } else {
        now_str.clone()
    };

    crate::db::query(
        "INSERT INTO chat_messages (id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(&msg_id)
    .bind(&room_id)
    .bind(&auth.0.sub)
    .bind(sender_role)
    .bind(&sender_name)
    .bind(orig_lang)
    .bind(trimmed)
    .bind(&now_str)
    .execute(&state.db)
    .await?;

    let mut translations = std::collections::HashMap::new();
    translations.insert(orig_lang.to_string(), trimmed.to_string());
    for target in ["vi", "ja", "en"] {
        if target != orig_lang {
            let tr = state.translator.translate(trimmed, orig_lang, target);
            crate::db::query(
                "INSERT INTO chat_message_translations (message_id, lang, translated_text) VALUES (?, ?, ?)",
            )
            .bind(&msg_id)
            .bind(target)
            .bind(&tr)
            .execute(&state.db)
            .await?;
            translations.insert(target.to_string(), tr);
        }
    }

    crate::db::query("UPDATE chat_rooms SET updated_at = ? WHERE id = ?")
        .bind(&now_str)
        .bind(&room_id)
        .execute(&state.db)
        .await?;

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
    while let Ok(evt) = rx.recv().await {
        let allowed = match &evt {
            WsEvent::ChatMessage { room_id, .. } => {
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
                        // Corporate R03 / R04: match direct account OR company profile when account wasn't isolated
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
}
