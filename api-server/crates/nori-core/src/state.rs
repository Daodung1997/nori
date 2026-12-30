use std::{
    collections::{HashMap, HashSet},
    future::Future,
    pin::Pin,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

use serde::{Deserialize, Serialize};
use sqlx::PgPool;
use tokio::sync::broadcast;

use crate::domain::translation::TranslationAdapter;

pub const CLEAN_OPERATIONAL_SEED_KEY: &str = "operational_seed_mode";
pub const CLEAN_OPERATIONAL_SEED_VAL: &str = "CLEAN_V2";

/// Checks whether the database has been switched to the clean operational seed flow (`CLEAN_V2`).
pub async fn is_clean_operational_seed_active(pool: &PgPool) -> bool {
    crate::db::query_scalar::<_, String>(
        "SELECT config_value FROM system_configs WHERE config_key = ?",
    )
    .bind(CLEAN_OPERATIONAL_SEED_KEY)
    .fetch_optional(pool)
    .await
    .ok()
    .flatten()
    .map(|v| v.trim() == CLEAN_OPERATIONAL_SEED_VAL)
    .unwrap_or(false)
}

pub trait DayRolloverHook: Send + Sync {
    fn on_new_live_day<'a>(
        &'a self,
        state: &'a AppState,
        today: &'a str,
        is_clean_seed: bool,
    ) -> Pin<Box<dyn Future<Output = ()> + Send + 'a>>;
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "event", content = "payload")]
pub enum WsEvent {
    ChatMessage {
        room_id: String,
        message_id: String,
        sender_role: String,
        sender_name: String,
        orig_lang: String,
        orig_text: String,
        translations: serde_json::Value,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        attachment: Option<serde_json::Value>,
        created_at: String,
    },
    ChatRoomRead {
        room_id: String,
        reader_role: String,
        reader_name: String,
        read_at: String,
        read_time_vn: String,
    },
    GpsUpdated {
        vehicle_id: String,
        plate_no: String,
        lat: f64,
        lng: f64,
        speed_kmh: f64,
    },
    NotificationCreated {
        notif_type: String,
        title_vi: String,
    },
    AppNotification {
        id: String,
        target_role: String,
        target_account_id: Option<String>,
        target_customer_profile_id: Option<String>,
        target_driver_id: Option<String>,
        notif_kind: String,
        severity: String,
        booking_id: Option<String>,
        booking_no: String,
        title_vi: String,
        title_ja: String,
        title_en: String,
        body_vi: String,
        body_ja: String,
        body_en: String,
        created_at: String,
    },
    StateSynced {
        collection: String,
    },
    MorningAlertCreated {
        alert_id: String,
        alert_date: String,
        check_slot: String,
        booking_no: String,
        driver_name: String,
        driver_phone: String,
        plate_no: String,
        pickup_time: String,
        pickup_address: String,
        distance_km: f64,
        eta_minutes: i64,
        severity: String,
    },
    DatabaseReset {
        today: String,
    },
}

/// Sliding-window in-memory rate limiter for authentication & OTP endpoints
#[derive(Clone, Default)]
pub struct AuthRateLimiter {
    buckets: Arc<Mutex<HashMap<String, (u32, Instant)>>>,
}

impl AuthRateLimiter {
    /// Returns `true` if allowed, `false` if the key has exceeded `max_attempts` within `window`.
    pub fn check_and_increment(&self, key: &str, max_attempts: u32, window: Duration) -> bool {
        let Ok(mut map) = self.buckets.lock() else {
            return true;
        };
        let now = Instant::now();
        if map.len() > 4096 {
            map.retain(|_, (_, started)| now.duration_since(*started) < window);
        }
        let entry = map.entry(key.to_string()).or_insert((0, now));
        if now.duration_since(entry.1) >= window {
            *entry = (1, now);
            return true;
        }
        if entry.0 >= max_attempts {
            return false;
        }
        entry.0 += 1;
        true
    }

    pub fn clear(&self, key: &str) {
        if let Ok(mut map) = self.buckets.lock() {
            map.remove(key);
        }
    }
}

#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
    pub jwt_secret: String,
    pub jwt_expires_hours: i64,
    pub jwt_access_expires_minutes: i64,
    pub jwt_refresh_expires_days: i64,
    pub demo_today: String,
    pub is_test_schema: bool,
    pub last_live_seeded_date: Arc<Mutex<String>>,
    pub ensured_fixed_months: Arc<Mutex<HashSet<String>>>,
    pub schedule_mutation_lock: Arc<tokio::sync::Mutex<()>>,
    pub ws_tx: broadcast::Sender<WsEvent>,
    pub translator: Arc<dyn TranslationAdapter>,
    pub rate_limiter: AuthRateLimiter,
    pub day_rollover_hook: Option<Arc<dyn DayRolloverHook>>,
}

/// Returns the current calendar date in Vietnam timezone (`UTC+7`, `Asia/Ho_Chi_Minh`) as `YYYY-MM-DD`.
pub fn live_vietnam_today_iso() -> String {
    (chrono::Utc::now() + chrono::Duration::hours(7))
        .format("%Y-%m-%d")
        .to_string()
}

impl AppState {
    /// True when the server runs in dynamic real-date mode (`NORI_DEMO_TODAY` unset, empty, or `"LIVE"`).
    pub fn is_live_today_mode(&self) -> bool {
        let trimmed = self.demo_today.trim();
        trimmed.is_empty() || trimmed.eq_ignore_ascii_case("LIVE")
    }

    /// Synchronous current operational date (`YYYY-MM-DD`): dynamic Vietnam `UTC+7` date in live mode,
    /// or the fixed date string when pinned (e.g., deterministic integration tests).
    pub fn today_iso(&self) -> String {
        if self.is_live_today_mode() {
            live_vietnam_today_iso()
        } else {
            self.demo_today.clone()
        }
    }

    /// Returns `today_iso()` and transparently ensures operational demo trips are seeded once per new live calendar day.
    pub async fn active_today_iso(&self) -> String {
        let today = self.today_iso();
        if self.is_live_today_mode() {
            let needs_seed = self
                .last_live_seeded_date
                .lock()
                .map(|g| *g != today)
                .unwrap_or(false);
            if needs_seed {
                let is_clean =
                    !self.is_test_schema && is_clean_operational_seed_active(&self.db).await;
                let seed_ok = if is_clean {
                    true
                } else {
                    crate::seed_extended::ensure_live_today_operational_data(&self.db, &today)
                        .await
                        .is_ok()
                };
                if seed_ok {
                    if let Ok(mut g) = self.last_live_seeded_date.lock() {
                        *g = today.clone();
                    }
                    self.invalidate_fixed_months_cache();
                    if let Some(ref hook) = self.day_rollover_hook {
                        hook.on_new_live_day(self, &today, is_clean).await;
                    }
                }
            }
        }
        today
    }

    /// Clears the in-memory `YYYY-MM` cache of auto-generated `FIXED` contract months
    /// whenever a `FIXED` contract is created, edited, cloned, or deleted.
    pub fn invalidate_fixed_months_cache(&self) {
        if let Ok(mut set) = self.ensured_fixed_months.lock() {
            set.clear();
        }
    }
}
