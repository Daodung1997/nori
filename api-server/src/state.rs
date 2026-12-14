use std::{
    collections::HashMap,
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};

use serde::{Deserialize, Serialize};
use sqlx::PgPool;
use tokio::sync::broadcast;

use crate::domain::translation::TranslationAdapter;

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
        created_at: String,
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
    StateSynced {
        collection: String,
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
    pub ws_tx: broadcast::Sender<WsEvent>,
    pub translator: Arc<dyn TranslationAdapter>,
    pub rate_limiter: AuthRateLimiter,
}
