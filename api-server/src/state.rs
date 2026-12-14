use std::sync::Arc;

use serde::{Deserialize, Serialize};
use sqlx::SqlitePool;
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

#[derive(Clone)]
pub struct AppState {
    pub db: SqlitePool,
    pub jwt_secret: String,
    pub jwt_expires_hours: i64,
    pub demo_today: String,
    pub ws_tx: broadcast::Sender<WsEvent>,
    pub translator: Arc<dyn TranslationAdapter>,
}
