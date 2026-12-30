use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::{Duration as StdDuration, Instant};

use axum::{
    extract::{Path, Query, State},
    routing::{get, patch, post},
    Json, Router,
};
use chrono::Duration;
use rand::Rng;
use serde::{Deserialize, Serialize};
use sqlx::Row;

static LEGACY_NOTIF_ROUTES_MIGRATED: AtomicBool = AtomicBool::new(false);
static LAST_NOTIF_3DAY_SYNC_AT: Mutex<Option<Instant>> = Mutex::new(None);

use crate::{
    auth_guard::AuthUser,
    domain::{
        email_templates::{
            load_smtp_settings, normalize_tls_mode, resend_logged_email,
            reset_smtp_settings_to_env, send_and_log_email, SmtpSettingsConfig,
        },
        validation::{normalize_email, parse_date},
    },
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/notifications", get(list_notifications))
        .route("/notifications/{id}/read", patch(mark_notification_read))
        .route("/notifications/read-all", post(mark_all_notifications_read))
        .route("/app-notifications", get(list_app_notifications))
        .route("/app-notifications/{id}/read", patch(mark_app_notification_read))
        .route("/app-notifications/read-all", post(mark_all_app_notifications_read))
        .route("/emails/outbox", get(list_email_outbox))
        .route("/emails/outbox/paged", get(list_email_outbox_paged))
        .route("/emails/outbox/{id}/resend", post(resend_email_outbox_item))
        .route(
            "/emails/smtp-settings",
            get(get_smtp_settings).put(update_smtp_settings),
        )
        .route(
            "/emails/smtp-settings/reset-env",
            post(reset_smtp_settings_env),
        )
        .route("/emails/test", post(send_test_email))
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
    pub read_at: Option<String>,
    pub read_time_vn: Option<String>,
    pub created_at: String,
}

fn format_notif_vn_time(iso_ts: &str) -> String {
    if let Ok(dt) = chrono::DateTime::parse_from_rfc3339(iso_ts) {
        return (dt.with_timezone(&chrono::Utc) + Duration::hours(7))
            .format("%H:%M")
            .to_string();
    }
    if iso_ts.len() >= 16 && (iso_ts.contains('T') || iso_ts.contains(' ')) {
        iso_ts[11..16].to_string()
    } else {
        iso_ts.to_string()
    }
}

async fn sync_upcoming_3day_alerts(state: &AppState) -> Result<(), ApiError> {
    if !state.is_test_schema {
        let should_run = LAST_NOTIF_3DAY_SYNC_AT
            .lock()
            .ok()
            .map(|mut guard| {
                let expired = guard
                    .map(|t| t.elapsed() >= StdDuration::from_secs(60))
                    .unwrap_or(true);
                if expired {
                    *guard = Some(Instant::now());
                }
                expired
            })
            .unwrap_or(true);
        if !should_run {
            return Ok(());
        }
    }

    if !LEGACY_NOTIF_ROUTES_MIGRATED.load(Ordering::Relaxed) {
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
        if !state.is_test_schema {
            LEGACY_NOTIF_ROUTES_MIGRATED.store(true, Ordering::Relaxed);
        }
    }

    let today_iso = state.active_today_iso().await;
    let Ok(today) = parse_date(&today_iso) else {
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
         WHERE NOT (l.to_date < ? OR l.from_date > ?)
           AND NOT EXISTS (SELECT 1 FROM web_notifications wn WHERE wn.ref_key = 'LEAVE:' || l.id)",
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
         WHERE NOT (m.to_date < ? OR m.from_date > ?)
           AND NOT EXISTS (SELECT 1 FROM web_notifications wn WHERE wn.ref_key = 'MAINT:' || m.id)",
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
         WHERE m.off_date >= ?
           AND NOT EXISTS (SELECT 1 FROM web_notifications wn WHERE wn.ref_key = 'MOFF:' || m.vehicle_id || ':' || m.off_date)",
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
        "SELECT b.id, b.booking_no, b.passenger_name, b.start_date, b.start_time, b.end_time, b.route_vi
         FROM bookings b
         WHERE b.from_customer_request = 1 AND b.status = 'DRAFT'
           AND NOT EXISTS (SELECT 1 FROM web_notifications wn WHERE wn.ref_key = 'CUS_REQ:' || b.id)",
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
    let filter_read: i64 = match filter.as_str() {
        "unread" => 0,
        "read" => 1,
        _ => -1,
    };

    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(20).clamp(1, 100);
    let offset = (page - 1) * per_page;

    let (counts_row, rows) = tokio::try_join!(
        crate::db::query(
            "SELECT COUNT(*) AS total_all,
                    COUNT(*) FILTER (WHERE is_read = 0) AS unread_total
             FROM web_notifications
             WHERE target_route != ''",
        )
        .fetch_one(&state.db),
        crate::db::query(
            "SELECT id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en,
                    target_route, is_read, read_at, created_at
             FROM web_notifications
             WHERE target_route != ''
               AND (? = -1 OR is_read = ?)
             ORDER BY is_read ASC, created_at DESC, id DESC
             LIMIT ? OFFSET ?",
        )
        .bind(filter_read)
        .bind(filter_read)
        .bind(per_page)
        .bind(offset)
        .fetch_all(&state.db),
    )?;

    let total_all: i64 = counts_row.get("total_all");
    let unread_total: i64 = counts_row.get("unread_total");

    let items: Vec<WebNotificationDto> = rows
        .into_iter()
        .map(|r| {
            let rat: Option<String> = r.try_get("read_at").ok().flatten();
            WebNotificationDto {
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
                read_time_vn: rat.as_deref().map(format_notif_vn_time),
                read_at: rat,
                created_at: r.get("created_at"),
            }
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
    let now_str = chrono::Utc::now().to_rfc3339();
    let read_time_vn = format_notif_vn_time(&now_str);
    crate::db::query(
        "UPDATE web_notifications SET is_read = 1, read_at = COALESCE(read_at, ?) WHERE id = ? OR ref_key = ?",
    )
    .bind(&now_str)
    .bind(&id)
    .bind(&id)
    .execute(&state.db)
    .await?;
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "notifReadIds".to_string(),
    });
    Ok(api_ok_msg(
        "MSG-NOTIF-S01",
        serde_json::json!({
            "id": id,
            "is_read": true,
            "read_at": now_str,
            "read_time_vn": read_time_vn
        }),
    ))
}

async fn mark_all_notifications_read(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let now_str = chrono::Utc::now().to_rfc3339();
    let updated = crate::db::query(
        "UPDATE web_notifications SET is_read = 1, read_at = COALESCE(read_at, ?) WHERE is_read = 0",
    )
    .bind(&now_str)
    .execute(&state.db)
    .await?
    .rows_affected();
    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "notifReadIds".to_string(),
    });
    let marked_read_count = updated;
    Ok(api_ok_msg(
        "MSG-NOTIF-S01",
        serde_json::json!({ "marked_read_count": marked_read_count, "read_at": now_str }),
    ))
}

#[derive(Serialize, Clone)]
pub struct AppNotificationDto {
    pub id: String,
    pub target_role: String,
    pub target_account_id: Option<String>,
    pub target_customer_profile_id: Option<String>,
    pub target_driver_id: Option<String>,
    pub notif_kind: String,
    pub severity: String,
    pub booking_id: Option<String>,
    pub booking_no: String,
    pub title_vi: String,
    pub title_ja: String,
    pub title_en: String,
    pub body_vi: String,
    pub body_ja: String,
    pub body_en: String,
    pub is_read: bool,
    pub read_at: Option<String>,
    pub read_time_vn: Option<String>,
    pub created_at: String,
}

pub struct NewAppNotifParams<'a> {
    pub custom_id: Option<&'a str>,
    pub target_role: &'a str, // "CUSTOMER" | "DRIVER"
    pub target_account_id: Option<&'a str>,
    pub target_customer_profile_id: Option<&'a str>,
    pub target_driver_id: Option<&'a str>,
    pub notif_kind: &'a str,  // "NEW_TRIP" | "TRIP_UPDATED" | "DRIVER_APPROACHING" | "PASSENGER_ONBOARD" | "TRIP_COMPLETED" | "TRIP_CANCELLED" | "SUB_ASSIGNED"
    pub severity: &'a str,    // "INFO" | "SUCCESS" | "WARNING" | "ERROR"
    pub booking_id: Option<&'a str>,
    pub booking_no: &'a str,
    pub title_vi: String,
    pub title_ja: String,
    pub title_en: String,
    pub body_vi: String,
    pub body_ja: String,
    pub body_en: String,
}

/// Inserts a targeted mobile notification into `app_notifications` and broadcasts `WsEvent::AppNotification` in realtime.
/// When `custom_id` is passed (e.g., `AN-NEAR-<booking_id>`), `ON CONFLICT DO NOTHING` prevents duplicate spam!
pub async fn push_app_notification(state: &AppState, p: NewAppNotifParams<'_>) {
    let id = p
        .custom_id
        .map(ToString::to_string)
        .unwrap_or_else(|| format!("AN-{}", uuid::Uuid::new_v4()));
    let now_iso = chrono::Utc::now().format("%Y-%m-%dT%H:%M:%SZ").to_string();

    let res = crate::db::query(
        "INSERT INTO app_notifications (
            id, target_role, target_account_id, target_customer_profile_id, target_driver_id,
            notif_kind, severity, booking_id, booking_no,
            title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, created_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?)
         ON CONFLICT DO NOTHING",
    )
    .bind(&id)
    .bind(p.target_role)
    .bind(p.target_account_id)
    .bind(p.target_customer_profile_id)
    .bind(p.target_driver_id)
    .bind(p.notif_kind)
    .bind(p.severity)
    .bind(p.booking_id)
    .bind(p.booking_no)
    .bind(&p.title_vi)
    .bind(&p.title_ja)
    .bind(&p.title_en)
    .bind(&p.body_vi)
    .bind(&p.body_ja)
    .bind(&p.body_en)
    .bind(&now_iso)
    .execute(&state.db)
    .await;

    if let Ok(done) = res {
        if done.rows_affected() > 0 {
            let _ = state.ws_tx.send(WsEvent::AppNotification {
                id,
                target_role: p.target_role.to_string(),
                target_account_id: p.target_account_id.map(ToString::to_string),
                target_customer_profile_id: p.target_customer_profile_id.map(ToString::to_string),
                target_driver_id: p.target_driver_id.map(ToString::to_string),
                notif_kind: p.notif_kind.to_string(),
                severity: p.severity.to_string(),
                booking_id: p.booking_id.map(ToString::to_string),
                booking_no: p.booking_no.to_string(),
                title_vi: p.title_vi,
                title_ja: p.title_ja,
                title_en: p.title_en,
                body_vi: p.body_vi,
                body_ja: p.body_ja,
                body_en: p.body_en,
                created_at: now_iso,
            });
        }
    }
}

async fn list_app_notifications(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let rows = match auth.0.role.as_str() {
        "R02" => {
            let did = auth.0.driver_id.clone().unwrap_or_default();
            crate::db::query(
                "SELECT id, target_role, target_account_id, target_customer_profile_id, target_driver_id,
                        notif_kind, severity, booking_id, booking_no,
                        title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, read_at, created_at
                 FROM app_notifications
                 WHERE target_role = 'DRIVER' AND target_driver_id = ?
                 ORDER BY created_at DESC LIMIT 40",
            )
            .bind(&did)
            .fetch_all(&state.db)
            .await?
        }
        "R03" | "R04" | "R05" => {
            let acc_id = auth.0.sub.clone();
            let cprof = auth.0.customer_profile_id.clone().unwrap_or_default();
            let is_mgr = auth.0.role == "R03";
            crate::db::query(
                "SELECT id, target_role, target_account_id, target_customer_profile_id, target_driver_id,
                        notif_kind, severity, booking_id, booking_no,
                        title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, read_at, created_at
                 FROM app_notifications
                 WHERE target_role = 'CUSTOMER'
                   AND (
                       target_account_id = ?
                       OR (? != '' AND target_customer_profile_id = ? AND (target_account_id IS NULL OR ? = 1))
                   )
                 ORDER BY created_at DESC LIMIT 40",
            )
            .bind(&acc_id)
            .bind(&cprof)
            .bind(&cprof)
            .bind(if is_mgr { 1_i64 } else { 0_i64 })
            .fetch_all(&state.db)
            .await?
        }
        _ => {
            crate::db::query(
                "SELECT id, target_role, target_account_id, target_customer_profile_id, target_driver_id,
                        notif_kind, severity, booking_id, booking_no,
                        title_vi, title_ja, title_en, body_vi, body_ja, body_en, is_read, read_at, created_at
                 FROM app_notifications ORDER BY created_at DESC LIMIT 50",
            )
            .fetch_all(&state.db)
            .await?
        }
    };

    let items: Vec<AppNotificationDto> = rows
        .into_iter()
        .map(|r| {
            let rat: Option<String> = r.try_get("read_at").ok().flatten();
            AppNotificationDto {
                id: r.get("id"),
                target_role: r.get("target_role"),
                target_account_id: r.get("target_account_id"),
                target_customer_profile_id: r.get("target_customer_profile_id"),
                target_driver_id: r.get("target_driver_id"),
                notif_kind: r.get("notif_kind"),
                severity: r.get("severity"),
                booking_id: r.get("booking_id"),
                booking_no: r.get("booking_no"),
                title_vi: r.get("title_vi"),
                title_ja: r.get("title_ja"),
                title_en: r.get("title_en"),
                body_vi: r.get("body_vi"),
                body_ja: r.get("body_ja"),
                body_en: r.get("body_en"),
                is_read: r.get::<i64, _>("is_read") != 0,
                read_time_vn: rat.as_deref().map(format_notif_vn_time),
                read_at: rat,
                created_at: r.get("created_at"),
            }
        })
        .collect();
    let unread_count = items.iter().filter(|i| !i.is_read).count();

    Ok(api_ok(serde_json::json!({
        "unread_count": unread_count,
        "items": items
    })))
}

async fn mark_app_notification_read(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let now_str = chrono::Utc::now().to_rfc3339();
    let read_time_vn = format_notif_vn_time(&now_str);
    match auth.0.role.as_str() {
        "R02" => {
            let did = auth.0.driver_id.unwrap_or_default();
            crate::db::query(
                "UPDATE app_notifications
                 SET is_read = 1, read_at = COALESCE(read_at, ?)
                 WHERE id = ? AND target_role = 'DRIVER' AND target_driver_id = ?",
            )
            .bind(&now_str)
            .bind(&id)
            .bind(&did)
            .execute(&state.db)
            .await?;
        }
        "R03" | "R04" | "R05" => {
            let acc_id = auth.0.sub;
            let cprof = auth.0.customer_profile_id.unwrap_or_default();
            crate::db::query(
                "UPDATE app_notifications
                 SET is_read = 1, read_at = COALESCE(read_at, ?)
                 WHERE id = ? AND target_role = 'CUSTOMER'
                   AND (target_account_id = ? OR (? != '' AND target_customer_profile_id = ?))",
            )
            .bind(&now_str)
            .bind(&id)
            .bind(&acc_id)
            .bind(&cprof)
            .bind(&cprof)
            .execute(&state.db)
            .await?;
        }
        "R01" => {
            crate::db::query(
                "UPDATE app_notifications SET is_read = 1, read_at = COALESCE(read_at, ?) WHERE id = ?",
            )
            .bind(&now_str)
            .bind(&id)
            .execute(&state.db)
            .await?;
        }
        _ => return Err(ApiError::forbidden("MSG-AUTH-E99")),
    }
    Ok(api_ok(serde_json::json!({
        "id": id,
        "is_read": true,
        "read_at": now_str,
        "read_time_vn": read_time_vn
    })))
}

async fn mark_all_app_notifications_read(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let now_str = chrono::Utc::now().to_rfc3339();
    let affected = match auth.0.role.as_str() {
        "R02" => {
            let did = auth.0.driver_id.unwrap_or_default();
            crate::db::query(
                "UPDATE app_notifications SET is_read = 1, read_at = COALESCE(read_at, ?) WHERE target_role = 'DRIVER' AND target_driver_id = ? AND is_read = 0",
            )
            .bind(&now_str)
            .bind(&did)
            .execute(&state.db)
            .await?
            .rows_affected()
        }
        "R03" | "R04" | "R05" => {
            let acc_id = auth.0.sub;
            let cprof = auth.0.customer_profile_id.unwrap_or_default();
            crate::db::query(
                "UPDATE app_notifications SET is_read = 1, read_at = COALESCE(read_at, ?)
                 WHERE target_role = 'CUSTOMER'
                   AND (target_account_id = ? OR (? != '' AND target_customer_profile_id = ?))
                   AND is_read = 0",
            )
            .bind(&now_str)
            .bind(&acc_id)
            .bind(&cprof)
            .bind(&cprof)
            .execute(&state.db)
            .await?
            .rows_affected()
        }
        _ => 0,
    };
    Ok(api_ok(serde_json::json!({ "marked_read_count": affected, "read_at": now_str })))
}

fn map_email_outbox_row(r: &sqlx::postgres::PgRow) -> serde_json::Value {
    serde_json::json!({
        "id": r.get::<String, _>("id"),
        "template_id": r.get::<String, _>("template_id"),
        "recipient_email": r.get::<String, _>("recipient_email"),
        "lang": r.get::<String, _>("lang"),
        "subject": r.get::<String, _>("subject"),
        "body": r.get::<String, _>("body"),
        "related_entity_id": r.get::<String, _>("related_entity_id"),
        "delivery_status": r.try_get::<String, _>("delivery_status").unwrap_or_else(|_| "LOGGED_ONLY".to_string()),
        "smtp_target": r.try_get::<String, _>("smtp_target").unwrap_or_default(),
        "delivery_error": r.try_get::<String, _>("delivery_error").unwrap_or_default(),
        "created_at": r.get::<String, _>("created_at"),
    })
}

fn mask_smtp_settings_dto(cfg: &SmtpSettingsConfig) -> serde_json::Value {
    let has_password = !cfg.smtp_password.is_empty();
    serde_json::json!({
        "enabled": cfg.enabled,
        "provider_preset": cfg.provider_preset,
        "smtp_host": cfg.smtp_host,
        "smtp_port": cfg.smtp_port,
        "tls_mode": cfg.tls_mode,
        "smtp_username": cfg.smtp_username,
        "has_password": has_password,
        "smtp_password_masked": if has_password { "••••••••••••" } else { "" },
        "from_name": cfg.from_name,
        "from_email": cfg.from_email,
        "mailpit_web_url": cfg.mailpit_web_url,
        "config_source": cfg.config_source,
        "updated_at": cfg.updated_at,
    })
}

async fn list_email_outbox(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<serde_json::Value>>>, ApiError> {
    auth.require_admin()?;
    let rows = crate::db::query("SELECT * FROM email_outbox_logs ORDER BY created_at DESC LIMIT 50")
        .fetch_all(&state.db)
        .await?
        .iter()
        .map(map_email_outbox_row)
        .collect();
    Ok(api_ok(rows))
}

#[derive(Deserialize)]
pub struct EmailOutboxPagedQuery {
    pub q: Option<String>,
    pub template_id: Option<String>,
    pub delivery_status: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

async fn list_email_outbox_paged(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(query): Query<EmailOutboxPagedQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;

    let q_kw = query.q.unwrap_or_default().trim().to_lowercase();
    let q_like = format!("%{}%", q_kw);
    let tpl = query.template_id.unwrap_or_default().trim().to_uppercase();
    let status = query
        .delivery_status
        .unwrap_or_default()
        .trim()
        .to_uppercase();

    let page = query.page.unwrap_or(1).max(1);
    let per_page = query.per_page.unwrap_or(15).clamp(1, 100);
    let offset = (page - 1) * per_page;

    let total: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM email_outbox_logs
         WHERE (? = '' OR LOWER(recipient_email) LIKE ? OR LOWER(subject) LIKE ? OR LOWER(related_entity_id) LIKE ?)
           AND (? = '' OR template_id = ?)
           AND (? = '' OR delivery_status = ?)",
    )
    .bind(&q_kw)
    .bind(&q_like)
    .bind(&q_like)
    .bind(&q_like)
    .bind(&tpl)
    .bind(&tpl)
    .bind(&status)
    .bind(&status)
    .fetch_one(&state.db)
    .await?;

    let rows = crate::db::query(
        "SELECT * FROM email_outbox_logs
         WHERE (? = '' OR LOWER(recipient_email) LIKE ? OR LOWER(subject) LIKE ? OR LOWER(related_entity_id) LIKE ?)
           AND (? = '' OR template_id = ?)
           AND (? = '' OR delivery_status = ?)
         ORDER BY created_at DESC, id DESC
         LIMIT ? OFFSET ?",
    )
    .bind(&q_kw)
    .bind(&q_like)
    .bind(&q_like)
    .bind(&q_like)
    .bind(&tpl)
    .bind(&tpl)
    .bind(&status)
    .bind(&status)
    .bind(per_page)
    .bind(offset)
    .fetch_all(&state.db)
    .await?;

    let items: Vec<serde_json::Value> = rows.iter().map(map_email_outbox_row).collect();

    let total_all: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM email_outbox_logs")
        .fetch_one(&state.db)
        .await?;
    let sent_smtp_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM email_outbox_logs WHERE delivery_status = 'SENT_SMTP'",
    )
    .fetch_one(&state.db)
    .await?;
    let failed_smtp_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM email_outbox_logs WHERE delivery_status = 'FAILED_SMTP'",
    )
    .fetch_one(&state.db)
    .await?;
    let logged_only_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM email_outbox_logs WHERE delivery_status = 'LOGGED_ONLY'",
    )
    .fetch_one(&state.db)
    .await?;

    Ok(api_ok(serde_json::json!({
        "total": total,
        "page": page,
        "per_page": per_page,
        "summary": {
            "total_all": total_all,
            "sent_smtp_count": sent_smtp_count,
            "failed_smtp_count": failed_smtp_count,
            "logged_only_count": logged_only_count,
        },
        "items": items,
    })))
}

async fn resend_email_outbox_item(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(id): Path<String>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let res = resend_logged_email(&state.db, &id).await?;
    Ok(api_ok_msg("MSG-COM-S01", res))
}

async fn get_smtp_settings(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let cfg = load_smtp_settings(&state.db).await?;
    Ok(api_ok(mask_smtp_settings_dto(&cfg)))
}

#[derive(Deserialize)]
pub struct UpdateSmtpSettingsReq {
    pub enabled: bool,
    pub provider_preset: String,
    pub smtp_host: String,
    pub smtp_port: u16,
    pub tls_mode: String,
    pub smtp_username: Option<String>,
    pub smtp_password: Option<String>,
    pub keep_existing_password: Option<bool>,
    pub from_name: String,
    pub from_email: String,
    pub mailpit_web_url: Option<String>,
}

/// Blocks SSRF / internal network probing via Admin SMTP host configuration (e.g. AWS/GCP/Render
/// cloud metadata `169.254.169.254`, link-local/ULA IPv6, arbitrary URL/control characters, or
/// private RFC1918 subnets unless `MAILPIT` local dev or `NORI_ALLOW_PRIVATE_SMTP=true`).
pub fn validate_safe_smtp_host(host: &str, preset: &str) -> Result<(), ApiError> {
    let trimmed = host.trim();
    if trimmed.is_empty() || trimmed.len() > 253 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E04",
            "Invalid SMTP host length",
        ));
    }
    if !trimmed
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | ':' | '[' | ']'))
    {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E04",
            "Invalid characters in SMTP host",
        ));
    }

    let lower = trimmed
        .trim_start_matches('[')
        .trim_end_matches(']')
        .to_ascii_lowercase();

    // Always block cloud instance metadata & wildcard/unspecified addresses
    let blocked_exact = [
        "0.0.0.0",
        "::",
        "metadata.google.internal",
        "metadata.goog",
        "metadata",
        "169.254.169.254",
        "100.100.100.200",
        "fd00:ec2::254",
    ];
    if blocked_exact.contains(&lower.as_str())
        || lower.starts_with("169.254.")
        || lower.starts_with("fe80:")
        || lower.starts_with("fc00:")
        || lower.starts_with("fd00:")
        || lower.ends_with(".internal")
    {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E04",
            "SMTP host targets a restricted internal or cloud metadata address",
        ));
    }

    let allow_private = std::env::var("NORI_ALLOW_PRIVATE_SMTP")
        .map(|v| v == "1" || v.eq_ignore_ascii_case("true"))
        .unwrap_or(false);
    let is_loopback = lower == "localhost"
        || lower == "::1"
        || lower.starts_with("127.")
        || lower.ends_with(".localhost");

    if is_loopback {
        if preset != "MAILPIT" && !allow_private {
            return Err(ApiError::bad_request_detail(
                "MSG-COM-E04",
                "Loopback SMTP host is only permitted for local MAILPIT preset",
            ));
        }
        return Ok(());
    }

    if !allow_private {
        if let Ok(ip) = lower.parse::<std::net::IpAddr>() {
            let is_restricted_ip = match ip {
                std::net::IpAddr::V4(v4) => {
                    v4.is_private()
                        || v4.is_loopback()
                        || v4.is_link_local()
                        || v4.is_broadcast()
                        || v4.is_unspecified()
                        || v4.octets()[0] == 0
                }
                std::net::IpAddr::V6(v6) => {
                    v6.is_loopback()
                        || v6.is_unspecified()
                        || (v6.segments()[0] & 0xfe00) == 0xfc00
                        || (v6.segments()[0] & 0xffc0) == 0xfe80
                }
            };
            if is_restricted_ip {
                return Err(ApiError::bad_request_detail(
                    "MSG-COM-E04",
                    "Private or reserved IP address is not allowed for SMTP host",
                ));
            }
        }
    }

    Ok(())
}

async fn update_smtp_settings(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpdateSmtpSettingsReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;

    let clean_from_email = normalize_email(&req.from_email)?;
    let clean_host = req.smtp_host.trim().to_string();
    let preset = req.provider_preset.trim().to_uppercase();
    if req.enabled && clean_host.is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    if req.smtp_port == 0 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    if !clean_host.is_empty() {
        validate_safe_smtp_host(&clean_host, &preset)?;
    }

    let current = load_smtp_settings(&state.db).await?;
    let incoming_pw = req.smtp_password.unwrap_or_default();
    let keep_pw = req.keep_existing_password.unwrap_or(true);
    let final_password = if !incoming_pw.is_empty() && incoming_pw != "••••••••••••" {
        incoming_pw
    } else if keep_pw {
        current.smtp_password
    } else {
        String::new()
    };
    let encrypted_final_password = crate::domain::crypto_vault::encrypt_secret(&final_password)?;

    let tls_mode = normalize_tls_mode(&req.tls_mode);
    let clean_username = req.smtp_username.unwrap_or_default().trim().to_string();
    let clean_from_name = if req.from_name.trim().is_empty() {
        "NORI Control".to_string()
    } else {
        req.from_name.trim().to_string()
    };
    let clean_mailpit_url = req.mailpit_web_url.unwrap_or_default().trim().to_string();
    if !clean_mailpit_url.is_empty()
        && !clean_mailpit_url.starts_with("http://")
        && !clean_mailpit_url.starts_with("https://")
    {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E04",
            "Mailpit Web URL must start with http:// or https://",
        ));
    }

    crate::db::query(
        "INSERT INTO smtp_settings (
            id, enabled, provider_preset, smtp_host, smtp_port, tls_mode,
            smtp_username, smtp_password, from_name, from_email, mailpit_web_url, config_source, updated_at
         ) VALUES ('DEFAULT', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'ADMIN_UI', TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'))
         ON CONFLICT (id) DO UPDATE SET
            enabled = EXCLUDED.enabled,
            provider_preset = EXCLUDED.provider_preset,
            smtp_host = EXCLUDED.smtp_host,
            smtp_port = EXCLUDED.smtp_port,
            tls_mode = EXCLUDED.tls_mode,
            smtp_username = EXCLUDED.smtp_username,
            smtp_password = EXCLUDED.smtp_password,
            from_name = EXCLUDED.from_name,
            from_email = EXCLUDED.from_email,
            mailpit_web_url = EXCLUDED.mailpit_web_url,
            config_source = 'ADMIN_UI',
            updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')",
    )
    .bind(if req.enabled { 1_i64 } else { 0_i64 })
    .bind(&preset)
    .bind(&clean_host)
    .bind(req.smtp_port as i64)
    .bind(tls_mode)
    .bind(&clean_username)
    .bind(&encrypted_final_password)
    .bind(&clean_from_name)
    .bind(&clean_from_email)
    .bind(&clean_mailpit_url)
    .execute(&state.db)
    .await?;

    let updated = load_smtp_settings(&state.db).await?;
    Ok(api_ok_msg("MSG-COM-S01", mask_smtp_settings_dto(&updated)))
}

async fn reset_smtp_settings_env(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let updated = reset_smtp_settings_to_env(&state.db).await?;
    Ok(api_ok_msg("MSG-COM-S01", mask_smtp_settings_dto(&updated)))
}

#[derive(Deserialize)]
pub struct SendTestEmailReq {
    pub recipient_email: String,
    pub lang: Option<String>,
    pub template_id: Option<String>,
}

async fn send_test_email(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<SendTestEmailReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let clean_recipient = normalize_email(&req.recipient_email)?;
    let lang = req.lang.unwrap_or_else(|| "vi".to_string());
    let tpl_choice = req
        .template_id
        .unwrap_or_else(|| "EML_AUTH_001".to_string())
        .trim()
        .to_uppercase();

    let otp_sample = format!("{:06}", rand::thread_rng().gen_range(100_000..999_999));
    let template_static: &'static str = match tpl_choice.as_str() {
        "EML_AUTH_002" => "EML_AUTH_002",
        "EML_AUTH_003" => "EML_AUTH_003",
        "EML_CORP_001" => "EML_CORP_001",
        "EML_CORP_002" => "EML_CORP_002",
        "EML_DISP_001" => "EML_DISP_001",
        "EML_DISP_002" => "EML_DISP_002",
        _ => "EML_AUTH_001",
    };

    let today_iso = state.today_iso();
    let vars = [
        ("full_name", "NORI Test Recipient"),
        ("passenger_name", "NORI Test Passenger"),
        ("otp_code", otp_sample.as_str()),
        ("expire_minutes", "5"),
        ("email", clean_recipient.as_str()),
        ("login_key", "ADMIN-TEST"),
        ("temp_password", "Nori@2026"),
        ("company_code", "SAKURA-VN"),
        ("decision", "APPROVED"),
        ("note", "SMTP Connectivity Test"),
        ("booking_no", "TEST-SMTP-001"),
        ("start_date", today_iso.as_str()),
        ("time_slot", "08:00–17:00"),
        ("vehicle_info", "29LD-321.10 (7 chỗ)"),
        ("driver_name", "Nguyễn Văn Hùng"),
        ("driver_phone", "0912345678"),
        ("route", "Linh Lang → KCN Thăng Long"),
    ];

    let rendered = send_and_log_email(
        &state.db,
        template_static,
        &clean_recipient,
        &lang,
        "SMTP-TEST",
        &vars,
    )
    .await?;

    Ok(api_ok_msg(
        "MSG-COM-S01",
        serde_json::json!({
            "log_id": rendered.log_id,
            "template_id": rendered.template_id,
            "recipient_email": clean_recipient,
            "lang": rendered.lang,
            "subject": rendered.subject,
            "otp_sample": if template_static == "EML_AUTH_001" { Some(otp_sample) } else { None },
            "delivery_status": rendered.delivery_status,
            "smtp_target": rendered.smtp_target,
            "delivery_error": rendered.delivery_error,
        }),
    ))
}
