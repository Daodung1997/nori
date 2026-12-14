use axum::{
    extract::{Path, Query, State},
    routing::{get, patch, post},
    Json, Router,
};
use chrono::Duration;
use serde::{Deserialize, Serialize};
use sqlx::Row;

use crate::{
    auth_guard::AuthUser,
    domain::validation::parse_date,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/notifications", get(list_notifications))
        .route("/notifications/{id}/read", patch(mark_notification_read))
        .route("/notifications/read-all", post(mark_all_notifications_read))
        .route("/emails/outbox", get(list_email_outbox))
}

#[derive(Deserialize)]
pub struct NotifQuery {
    pub filter: Option<String>, // all | unread | read
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

#[derive(Serialize)]
pub struct WebNotificationDto {
    pub id: String,
    pub notif_type: String,
    pub title_vi: String,
    pub title_ja: String,
    pub title_en: String,
    pub desc_vi: String,
    pub desc_ja: String,
    pub desc_en: String,
    pub target_route: String,
    pub is_read: bool,
    pub created_at: String,
}

async fn sync_upcoming_3day_alerts(state: &AppState) -> Result<(), ApiError> {
    crate::db::query(
        "UPDATE web_notifications
         SET target_route = REPLACE(
             REPLACE(
                 REPLACE(target_route, '/scr_web_004', '/dispatch'),
                 '/scr_web_006', '/vehicles'
             ),
             '/scr_web_007', '/drivers'
         )
         WHERE target_route LIKE '/scr_web_%'",
    )
    .execute(&state.db)
    .await?;

    let Ok(today) = parse_date(&state.demo_today) else {
        return Ok(());
    };
    let horizon = (today + Duration::days(3)).format("%Y-%m-%d").to_string();
    let today_str = today.format("%Y-%m-%d").to_string();

    // 1. Driver leaves within [today, today + 3 days]
    let leaves = crate::db::query(
        "SELECT l.id, l.from_date, l.to_date, l.session, a.full_name
         FROM driver_leave_periods l
         JOIN driver_profiles d ON d.id = l.driver_id
         JOIN accounts a ON a.id = d.account_id
         WHERE NOT (l.to_date < ? OR l.from_date > ?)",
    )
    .bind(&today_str)
    .bind(&horizon)
    .fetch_all(&state.db)
    .await?;

    for lv in leaves {
        let lid: String = lv.get("id");
        let ref_key = format!("LEAVE:{}", lid);
        let dname: String = lv.get("full_name");
        let fd: String = lv.get("from_date");
        let td: String = lv.get("to_date");
        let sess: String = lv.get("session");
        let nid = format!("NTF-LV-{}", lid);

        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'DRIVER_LEAVE', ?, ?, ?, ?, ?, ?, '/drivers?tab=leave', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&nid)
        .bind(format!("Tài xế {} có lịch nghỉ ({})", dname, fd))
        .bind(format!("運転手 {} 休暇予定（{}）", dname, fd))
        .bind(format!("Driver {} scheduled leave ({})", dname, fd))
        .bind(format!("{} → {} · Ca {} — kiểm tra chuyến cần đổi BU.", fd, td, sess))
        .bind(format!("{}〜{} · 区分 {} — BU手配をご確認ください。", fd, td, sess))
        .bind(format!("{} -> {} · Session {} — check BU trips.", fd, td, sess))
        .bind(&ref_key)
        .execute(&state.db)
        .await?;
    }

    // 2. Vehicle maintenance periods within [today, today + 3 days]
    let maints = crate::db::query(
        "SELECT m.id, m.maint_type, m.from_date, m.to_date, v.plate_no
         FROM vehicle_maintenance_periods m
         JOIN vehicles v ON v.id = m.vehicle_id
         WHERE NOT (m.to_date < ? OR m.from_date > ?)",
    )
    .bind(&today_str)
    .bind(&horizon)
    .fetch_all(&state.db)
    .await?;

    for m in maints {
        let mid: String = m.get("id");
        let ref_key = format!("MAINT:{}", mid);
        let plate: String = m.get("plate_no");
        let mtype: String = m.get("maint_type");
        let fd: String = m.get("from_date");
        let td: String = m.get("to_date");
        let nid = format!("NTF-MT-{}", mid);

        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'VEHICLE_MAINT', ?, ?, ?, ?, ?, ?, '/vehicles', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&nid)
        .bind(format!("Xe {} lịch {} ({} → {})", plate, mtype, fd, td))
        .bind(format!("車両 {} 整備ロック {}（{}〜{}）", plate, mtype, fd, td))
        .bind(format!("Vehicle {} {} ({} -> {})", plate, mtype, fd, td))
        .bind("Xe bị khóa kỹ thuật trên bảng điều phối.")
        .bind("配車ボードで技術ロック中です。")
        .bind("Technically locked on dispatch board.")
        .bind(&ref_key)
        .execute(&state.db)
        .await?;
    }

    // 3. Monthly-off schedules >= today
    let moffs = crate::db::query(
        "SELECT m.id, m.off_date, m.vehicle_id, v.plate_no, COALESCE(c.name, 'Khách tháng') AS cus_name
         FROM monthly_off_schedules m
         JOIN vehicles v ON v.id = m.vehicle_id
         LEFT JOIN contracts ct ON ct.id = m.contract_id
         LEFT JOIN customer_profiles c ON c.id = ct.customer_profile_id
         WHERE m.off_date >= ?",
    )
    .bind(&today_str)
    .fetch_all(&state.db)
    .await?;

    for mo in moffs {
        let moid: String = mo.get("id");
        let odate: String = mo.get("off_date");
        let vid: String = mo.get("vehicle_id");
        let plate: String = mo.get("plate_no");
        let cname: String = mo.get("cus_name");
        let ref_key = format!("MOFF:{}:{}", vid, odate);
        let nid = format!("NTF-MO-{}", moid);

        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'MONTHLY_OFF', ?, ?, ?, ?, ?, ?, ?, ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&nid)
        .bind(format!("Xe tháng {} báo nghỉ ({})", plate, odate))
        .bind(format!("月極車両 {} 運休連絡（{}）", plate, odate))
        .bind(format!("Monthly car {} off ({})", plate, odate))
        .bind(format!("{} — mở vào Quỹ xe trống ngày {}", cname, odate))
        .bind(format!("{} — {} 空車プール開放", cname, odate))
        .bind(format!("{} — released to available pool on {}", cname, odate))
        .bind(format!("/dispatch?view=avail&date={}", odate))
        .bind(&ref_key)
        .execute(&state.db)
        .await?;
    }

    // 4. Customer booking requests awaiting dispatch
    let reqs = crate::db::query(
        "SELECT id, booking_no, passenger_name, start_date, start_time, end_time, route_vi
         FROM bookings WHERE from_customer_request = 1 AND status = 'DRAFT'",
    )
    .fetch_all(&state.db)
    .await?;

    for rq in reqs {
        let bid: String = rq.get("id");
        let bno: String = rq.get("booking_no");
        let pname: String = rq.get("passenger_name");
        let sdate: String = rq.get("start_date");
        let stime: String = rq.get("start_time");
        let etime: String = rq.get("end_time");
        let route: String = rq.get("route_vi");
        let ref_key = format!("CUS_REQ:{}", bid);
        let nid = format!("NTF-REQ-{}", bid);

        crate::db::query(
            "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key)
             VALUES (?, 'NEW_BOOKING', ?, ?, ?, ?, ?, ?, '/dispatch?view=draft', ?)
             ON CONFLICT DO NOTHING",
        )
        .bind(&nid)
        .bind(format!("Yêu cầu đặt xe mới ({})", bno))
        .bind(format!("新規配車リクエスト（{}）", bno))
        .bind(format!("New booking request ({})", bno))
        .bind(format!("{} · {} {}–{} · {}", pname, sdate, stime, etime, route))
        .bind(format!("{} · {} {}–{}", pname, sdate, stime, etime))
        .bind(format!("{} · {} {}–{}", pname, sdate, stime, etime))
        .bind(&ref_key)
        .execute(&state.db)
        .await?;
    }

    Ok(())
}

async fn list_notifications(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<NotifQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    sync_upcoming_3day_alerts(&state).await?;

    let filter = q.filter.unwrap_or_else(|| "all".to_string()).to_lowercase();
    let total_all: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM web_notifications WHERE target_route != ''",
    )
    .fetch_one(&state.db)
    .await?;
    let unread_total: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM web_notifications WHERE target_route != '' AND is_read = 0",
    )
    .fetch_one(&state.db)
    .await?;

    let filter_read: i64 = match filter.as_str() {
        "unread" => 0,
        "read" => 1,
        _ => -1,
    };

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(20).clamp(1, 100);
    let offset = (page - 1) * per_page;

    let rows = crate::db::query(
        "SELECT * FROM web_notifications
         WHERE target_route != ''
           AND (? = -1 OR is_read = ?)
         ORDER BY is_read ASC, created_at DESC, id DESC
         LIMIT ? OFFSET ?",
    )
    .bind(filter_read)
    .bind(filter_read)
    .bind(per_page)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let items: Vec<WebNotificationDto> = rows
        .into_iter()
        .map(|r| WebNotificationDto {
            id: r.get("id"),
            notif_type: r.get("notif_type"),
            title_vi: r.get("title_vi"),
            title_ja: r.get("title_ja"),
            title_en: r.get("title_en"),
            desc_vi: r.get("desc_vi"),
            desc_ja: r.get("desc_ja"),
            desc_en: r.get("desc_en"),
            target_route: r.get("target_route"),
            is_read: r.get::<i64, _>("is_read") != 0,
            created_at: r.get("created_at"),
        })
        .collect();

    Ok(api_ok(serde_json::json!({
        "unread_count": unread_total,
        "total_all": total_all,
        "read_count": (total_all - unread_total).max(0),
        "page": page,
        "per_page": per_page,
        "items": items
    })))
}

async fn mark_notification_read(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    crate::db::query("UPDATE web_notifications SET is_read = 1 WHERE id = ? OR ref_key = ?")
        .bind(&id)
        .bind(&id)
        .execute(&state.db)
        .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "notifReadIds".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-NOTIF-S01",
        serde_json::json!({ "id": id, "is_read": true }),
    ))
}

async fn mark_all_notifications_read(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let updated = crate::db::query("UPDATE web_notifications SET is_read = 1 WHERE is_read = 0")
        .execute(&state.db)
        .await?
        .rows_affected();
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "notifReadIds".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-NOTIF-S01",
        serde_json::json!({ "marked_read_count": updated }),
    ))
}

async fn list_email_outbox(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<serde_json::Value>>>, ApiError> {
    auth.require_admin()?;
    let rows = crate::db::query("SELECT * FROM email_outbox_logs ORDER BY created_at DESC LIMIT 50")
        .fetch_all(&state.db)
        .await?
        .into_iter()
        .map(|r| {
            serde_json::json!({
                "id": r.get::<String, _>("id"),
                "template_id": r.get::<String, _>("template_id"),
                "recipient_email": r.get::<String, _>("recipient_email"),
                "lang": r.get::<String, _>("lang"),
                "subject": r.get::<String, _>("subject"),
                "body": r.get::<String, _>("body"),
                "related_entity_id": r.get::<String, _>("related_entity_id"),
                "created_at": r.get::<String, _>("created_at"),
            })
        })
        .collect();
    Ok(api_ok(rows))
}
