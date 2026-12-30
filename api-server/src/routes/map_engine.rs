use std::{
    collections::HashMap,
    sync::{OnceLock, RwLock},
    time::{Duration, Instant},
};

use axum::{
    body::Bytes,
    extract::{Path, Query, State},
    http::{header, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    routes::operations::estimate_road_distance_and_eta,
    state::{AppState, WsEvent},
};

/// Option 1: Free OpenStreetMap + OSRM / Valhalla (Default 0 VND/month)
pub const MODE_LEGACY_OSM_OSRM: &str = "LEGACY_OSM_OSRM";
/// Option 2: 100% Vietmap Platform API (Tiles + VN Address + 24/7 Car Routing, 100% VND VAT invoice)
pub const MODE_PURE_VIETMAP: &str = "PURE_VIETMAP";
/// Option 3: Vietmap (Tiles + Address + Off-Peak Routing) + Standard Google Maps Traffic Routing during Peak Hours
pub const MODE_HYBRID_VIETMAP_GOOGLE_PEAK: &str = "HYBRID_VIETMAP_GOOGLE_PEAK";

pub fn normalize_engine_mode(raw: &str) -> Option<&'static str> {
    match raw.trim().to_uppercase().as_str() {
        MODE_LEGACY_OSM_OSRM => Some(MODE_LEGACY_OSM_OSRM),
        MODE_PURE_VIETMAP => Some(MODE_PURE_VIETMAP),
        MODE_HYBRID_VIETMAP_GOOGLE_PEAK | "HYBRID_SMART_PA3" => {
            Some(MODE_HYBRID_VIETMAP_GOOGLE_PEAK)
        }
        _ => None,
    }
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/map-engine/settings",
            get(get_map_engine_settings).put(update_map_engine_settings),
        )
        .route("/map-engine/client-config", get(get_client_config))
        .route("/map-engine/tiles/{z}/{x}/{y}", get(proxy_map_tile))
        .route("/map-engine/places/search", get(search_places_gateway))
        .route("/map-engine/places/reverse", get(reverse_place_gateway))
        .route("/map-engine/route", post(compute_unified_route))
        .route("/map-engine/test-route", post(test_evaluate_route))
}

// ---------------------------------------------------------------------------
// Shared In-Memory Caches (Cross-Client Route Cache 5m + Place/Tile Cache 24h)
// ---------------------------------------------------------------------------

struct TimedEntry<T> {
    val: T,
    inserted_at: Instant,
}

static ROUTE_CACHE: OnceLock<RwLock<HashMap<String, TimedEntry<UnifiedRoutePlanDto>>>> =
    OnceLock::new();
static PLACE_SEARCH_CACHE: OnceLock<RwLock<HashMap<String, TimedEntry<Vec<MapPlaceItemDto>>>>> =
    OnceLock::new();
static PLACE_REVERSE_CACHE: OnceLock<RwLock<HashMap<String, TimedEntry<MapReversePlaceDto>>>> =
    OnceLock::new();
static TILE_PNG_CACHE: OnceLock<RwLock<HashMap<String, TimedEntry<Bytes>>>> = OnceLock::new();

fn clear_route_and_tile_caches() {
    if let Some(lock) = ROUTE_CACHE.get() {
        if let Ok(mut map) = lock.write() {
            map.clear();
        }
    }
    if let Some(lock) = TILE_PNG_CACHE.get() {
        if let Ok(mut map) = lock.write() {
            map.clear();
        }
    }
}

fn shared_http_client() -> &'static reqwest::Client {
    static CLIENT: OnceLock<reqwest::Client> = OnceLock::new();
    CLIENT.get_or_init(|| {
        reqwest::Client::builder()
            .timeout(Duration::from_millis(4500))
            .user_agent("NoriFleetControl/1.0 (+https://nori-car.vn)")
            .build()
            .expect("reqwest client build")
    })
}

// ---------------------------------------------------------------------------
// DTOs
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Serialize)]
pub struct MapEngineSettingsDto {
    pub engine_mode: String,
    pub gps_source_mode: String,
    pub obd_provider: String,
    pub peak_hours_csv: String,
    pub route_cache_ttl_minutes: i64,
    pub morning_scan_window_minutes: i64,
    pub morning_scan_min_move_meters: i64,
    pub auto_fallback_osm: bool,
    pub demo_peak_traffic_simulation: bool,
    pub has_vietmap_key: bool,
    pub has_google_maps_key: bool,
    pub vietmap_api_key_masked: String,
    pub google_maps_api_key_masked: String,
    pub active_fleet_vehicle_count: i64,
    pub obd_linked_vehicle_count: i64,
    pub is_peak_hour_now_vn: bool,
}

#[derive(Debug, Clone, Serialize)]
pub struct MapEngineClientConfigDto {
    pub engine_mode: String,
    pub gps_source_mode: String,
    pub is_peak_hour_now_vn: bool,
    pub peak_hours_csv: String,
    pub use_vietmap_tiles: bool,
    pub use_vietmap_places: bool,
    pub demo_peak_traffic_simulation: bool,
    pub traffic_aware_active: bool,
    pub mode_badge_vi: String,
    pub mode_badge_ja: String,
    pub mode_badge_en: String,
    pub attribution: String,
}

#[derive(Debug, Deserialize)]
pub struct UpdateMapEngineSettingsReq {
    pub engine_mode: String,
    pub gps_source_mode: Option<String>,
    pub obd_provider: Option<String>,
    pub peak_hours_csv: Option<String>,
    pub route_cache_ttl_minutes: Option<i64>,
    pub morning_scan_window_minutes: Option<i64>,
    pub morning_scan_min_move_meters: Option<i64>,
    pub auto_fallback_osm: Option<bool>,
    pub demo_peak_traffic_simulation: Option<bool>,
    pub vietmap_api_key: Option<String>,
    pub google_maps_api_key: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct MapPlaceItemDto {
    pub name: String,
    pub subtitle: String,
    pub lat: f64,
    pub lng: f64,
    pub provider: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct MapReversePlaceDto {
    pub label: String,
    pub full_address: String,
    pub lat: f64,
    pub lng: f64,
    pub provider: String,
}

#[derive(Debug, Deserialize)]
pub struct PlaceSearchQuery {
    pub q: Option<String>,
    pub limit: Option<usize>,
}

#[derive(Debug, Deserialize)]
pub struct PlaceReverseQuery {
    pub lat: f64,
    pub lng: f64,
    pub lang: Option<String>,
}

#[derive(Debug, Clone, Deserialize, Serialize)]
pub struct LatLngStopDto {
    pub lat: f64,
    pub lng: f64,
}

#[derive(Debug, Deserialize, Default)]
pub struct ComputeUnifiedRouteReq {
    pub stops: Option<Vec<LatLngStopDto>>,
    pub origin_lat: Option<f64>,
    pub origin_lng: Option<f64>,
    pub dest_lat: Option<f64>,
    pub dest_lng: Option<f64>,
    pub vehicle_id: Option<String>,
    pub routing_profile: Option<String>,
    pub allow_toll_highway: Option<bool>,
    pub force_peak_hour: Option<bool>,
}

#[derive(Debug, Clone, Serialize)]
pub struct UnifiedRouteOptionDto {
    pub polyline: Vec<[f64; 2]>,
    pub distance_km: f64,
    pub static_duration_minutes: i64,
    pub traffic_duration_minutes: i64,
    pub congestion_delay_minutes: i64,
    pub traffic_level: String,
    pub via_summary: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct UnifiedRoutePlanDto {
    pub engine_mode: String,
    pub provider_used: String,
    pub fallback_used: bool,
    pub is_peak_active: bool,
    pub is_simulated_traffic: bool,
    pub applied_routing_profile: String,
    pub allow_toll_highway: bool,
    pub estimated_call_cost_vnd: i64,
    pub attribution: String,
    pub primary: UnifiedRouteOptionDto,
    pub alternative: Option<UnifiedRouteOptionDto>,
}

#[derive(Debug, Deserialize, Default)]
pub struct TestEvaluateRouteReq {
    pub origin_lat: Option<f64>,
    pub origin_lng: Option<f64>,
    pub dest_lat: Option<f64>,
    pub dest_lng: Option<f64>,
    pub force_peak_hour: Option<bool>,
    pub vehicle_id: Option<String>,
    pub routing_profile: Option<String>,
    pub allow_toll_highway: Option<bool>,
}

#[derive(Debug, Serialize)]
pub struct RouteEvaluationResultDto {
    pub active_engine_mode: String,
    pub resolved_provider: String,
    pub fallback_used: bool,
    pub is_peak_trigger: bool,
    pub is_simulated_traffic: bool,
    pub distance_km: f64,
    pub static_duration_minutes: i64,
    pub traffic_duration_minutes: i64,
    pub congestion_delay_minutes: i64,
    pub traffic_level: String,
    pub applied_routing_profile: String,
    pub allow_toll_highway: bool,
    pub estimated_call_cost_vnd: i64,
    pub diagnostic_note: String,
}

// ---------------------------------------------------------------------------
// Helpers: Polyline Decoder, Peak Hours, Config Loading
// ---------------------------------------------------------------------------

pub fn decode_encoded_polyline(encoded: &str, precision_exp: u32) -> Vec<[f64; 2]> {
    let bytes = encoded.as_bytes();
    let len = bytes.len();
    let factor = 10_f64.powi(precision_exp as i32);
    let mut index = 0usize;
    let mut lat: i64 = 0;
    let mut lng: i64 = 0;
    let mut coords = Vec::new();

    while index < len {
        let mut shift = 0u32;
        let mut result: i64 = 0;
        loop {
            if index >= len {
                return coords;
            }
            let b = (bytes[index] as i64) - 63;
            index += 1;
            result |= (b & 0x1f) << shift;
            shift += 5;
            if b < 0x20 || shift > 60 {
                break;
            }
        }
        let dlat = if (result & 1) != 0 {
            !(result >> 1)
        } else {
            result >> 1
        };
        lat += dlat;

        shift = 0;
        result = 0;
        loop {
            if index >= len {
                return coords;
            }
            let b = (bytes[index] as i64) - 63;
            index += 1;
            result |= (b & 0x1f) << shift;
            shift += 5;
            if b < 0x20 || shift > 60 {
                break;
            }
        }
        let dlng = if (result & 1) != 0 {
            !(result >> 1)
        } else {
            result >> 1
        };
        lng += dlng;

        let f_lat = (lat as f64) / factor;
        let f_lng = (lng as f64) / factor;
        if (-90.0..=90.0).contains(&f_lat) && (-180.0..=180.0).contains(&f_lng) {
            coords.push([f_lat, f_lng]);
        }
    }
    coords
}

fn mask_api_key(raw: &str) -> String {
    let t = raw.trim();
    if t.is_empty() {
        return String::new();
    }
    let chars: Vec<char> = t.chars().collect();
    if chars.len() <= 8 {
        return "••••••••".to_string();
    }
    let head: String = chars[..4].iter().collect();
    let tail: String = chars[chars.len() - 4..].iter().collect();
    format!("{}••••••••{}", head, tail)
}

fn parse_hhmm_minutes(s: &str) -> Option<u32> {
    let parts: Vec<&str> = s.trim().split(':').collect();
    if parts.len() != 2 {
        return None;
    }
    let h: u32 = parts[0].parse().ok()?;
    let m: u32 = parts[1].parse().ok()?;
    if h > 23 || m > 59 {
        return None;
    }
    Some(h * 60 + m)
}

pub fn check_is_within_peak_hours(peak_csv: &str, vn_minutes_of_day: u32) -> bool {
    for seg in peak_csv.split(',') {
        let trimmed = seg.trim();
        if let Some((start_s, end_s)) = trimmed.split_once('-') {
            if let (Some(st), Some(en)) = (parse_hhmm_minutes(start_s), parse_hhmm_minutes(end_s)) {
                if st <= en {
                    if vn_minutes_of_day >= st && vn_minutes_of_day <= en {
                        return true;
                    }
                } else if vn_minutes_of_day >= st || vn_minutes_of_day <= en {
                    return true;
                }
            }
        }
    }
    false
}

fn current_vn_minutes_of_day() -> u32 {
    let vn = chrono::Utc::now() + chrono::Duration::hours(7);
    let h: u32 = vn.format("%H").to_string().parse().unwrap_or(8);
    let m: u32 = vn.format("%M").to_string().parse().unwrap_or(0);
    h * 60 + m
}

async fn upsert_cfg(pool: &PgPool, key: &str, val: &str, desc: &str) -> Result<(), ApiError> {
    let stored_val = if crate::domain::crypto_vault::is_secret_system_config_key(key) {
        crate::domain::crypto_vault::encrypt_secret(val)?
    } else {
        val.to_string()
    };
    crate::db::query(
        "INSERT INTO system_configs (config_key, config_value, description)
         VALUES (?, ?, ?)
         ON CONFLICT (config_key) DO UPDATE SET config_value = EXCLUDED.config_value, description = EXCLUDED.description",
    )
    .bind(key)
    .bind(&stored_val)
    .bind(desc)
    .execute(pool)
    .await?;
    Ok(())
}

struct RawMapConfigs {
    dto: MapEngineSettingsDto,
    vietmap_key: String,
    google_key: String,
}

async fn load_raw_map_configs(pool: &PgPool, is_admin: bool) -> Result<RawMapConfigs, ApiError> {
    let rows = crate::db::query(
        "SELECT config_key, config_value FROM system_configs WHERE config_key LIKE 'map_engine_%'",
    )
    .fetch_all(pool)
    .await?;

    let mut map: HashMap<String, String> = HashMap::new();
    for r in rows {
        map.insert(
            r.get::<String, _>("config_key"),
            r.get::<String, _>("config_value"),
        );
    }

    let veh_count: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM vehicles")
        .fetch_one(pool)
        .await
        .unwrap_or(30);

    let obd_linked_count: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM vehicles
         WHERE COALESCE(gps_provider, 'APP_ONLY') != 'APP_ONLY'
           AND COALESCE(BTRIM(gps_device_id), '') != ''",
    )
    .fetch_one(pool)
    .await
    .unwrap_or(0);

    let raw_mode = map
        .get("map_engine_mode")
        .map(|s| s.as_str())
        .unwrap_or(MODE_LEGACY_OSM_OSRM);
    let engine_mode = normalize_engine_mode(raw_mode)
        .unwrap_or(MODE_LEGACY_OSM_OSRM)
        .to_string();

    let gps_source_mode = map
        .get("map_engine_gps_source")
        .map(|s| s.trim().to_uppercase())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "APP_DEVICE_GPS".to_string());

    let obd_provider = map
        .get("map_engine_obd_provider")
        .map(|s| s.trim().to_uppercase())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "NONE".to_string());

    let peak_hours_csv = map
        .get("map_engine_peak_hours_csv")
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "06:30-09:00,16:30-19:30".to_string());

    let route_cache_ttl_minutes = map
        .get("map_engine_cache_ttl_min")
        .and_then(|v| v.parse::<i64>().ok())
        .unwrap_or(5)
        .clamp(1, 60);

    let morning_scan_window_minutes = map
        .get("map_engine_morning_window_min")
        .and_then(|v| v.parse::<i64>().ok())
        .unwrap_or(90)
        .clamp(15, 240);

    let morning_scan_min_move_meters = map
        .get("map_engine_morning_min_move_m")
        .and_then(|v| v.parse::<i64>().ok())
        .unwrap_or(200)
        .clamp(50, 2000);

    let auto_fallback_osm = map
        .get("map_engine_auto_fallback_osm")
        .map(|v| !matches!(v.trim().to_lowercase().as_str(), "0" | "false" | "no"))
        .unwrap_or(true);

    let demo_peak_traffic_simulation = map
        .get("map_engine_demo_peak_sim")
        .map(|v| matches!(v.trim().to_lowercase().as_str(), "1" | "true" | "yes"))
        .unwrap_or(false);

    let vietmap_key = map
        .get("map_engine_vietmap_api_key")
        .map(|s| crate::domain::crypto_vault::decrypt_secret(s))
        .filter(|s| !s.trim().is_empty())
        .or_else(|| std::env::var("VIETMAP_API_KEY").ok())
        .unwrap_or_default()
        .trim()
        .to_string();
    let google_key = map
        .get("map_engine_google_maps_api_key")
        .or_else(|| map.get("map_engine_google_routes_api_key"))
        .map(|s| crate::domain::crypto_vault::decrypt_secret(s))
        .filter(|s| !s.trim().is_empty())
        .or_else(|| std::env::var("GOOGLE_MAPS_API_KEY").ok())
        .unwrap_or_default()
        .trim()
        .to_string();

    let is_peak = check_is_within_peak_hours(&peak_hours_csv, current_vn_minutes_of_day());

    let dto = MapEngineSettingsDto {
        engine_mode,
        gps_source_mode,
        obd_provider,
        peak_hours_csv,
        route_cache_ttl_minutes,
        morning_scan_window_minutes,
        morning_scan_min_move_meters,
        auto_fallback_osm,
        demo_peak_traffic_simulation,
        has_vietmap_key: !vietmap_key.is_empty(),
        has_google_maps_key: !google_key.is_empty(),
        vietmap_api_key_masked: if is_admin {
            mask_api_key(&vietmap_key)
        } else {
            String::new()
        },
        google_maps_api_key_masked: if is_admin {
            mask_api_key(&google_key)
        } else {
            String::new()
        },
        active_fleet_vehicle_count: veh_count.max(1),
        obd_linked_vehicle_count: obd_linked_count.max(0),
        is_peak_hour_now_vn: is_peak,
    };

    Ok(RawMapConfigs {
        dto,
        vietmap_key,
        google_key,
    })
}

fn build_client_config_dto(raw: &RawMapConfigs) -> MapEngineClientConfigDto {
    let mode = raw.dto.engine_mode.as_str();
    let is_vietmap_mode = mode == MODE_PURE_VIETMAP || mode == MODE_HYBRID_VIETMAP_GOOGLE_PEAK;
    let use_vm_tiles = is_vietmap_mode && !raw.vietmap_key.is_empty();
    let use_vm_places = is_vietmap_mode && !raw.vietmap_key.is_empty();
    let traffic_active = mode == MODE_HYBRID_VIETMAP_GOOGLE_PEAK
        && (raw.dto.is_peak_hour_now_vn || raw.dto.demo_peak_traffic_simulation)
        && (!raw.google_key.is_empty() || raw.dto.demo_peak_traffic_simulation);

    let (b_vi, b_ja, b_en, attr) = match mode {
        MODE_PURE_VIETMAP => (
            "🗺️ Option 2: 100% Vietmap".to_string(),
            "🗺️ Option 2: 100% Vietmap".to_string(),
            "🗺️ Option 2: 100% Vietmap".to_string(),
            if use_vm_tiles {
                "© Vietmap Platform".to_string()
            } else {
                "© Vietmap (Fallback OpenStreetMap)".to_string()
            },
        ),
        MODE_HYBRID_VIETMAP_GOOGLE_PEAK => {
            if traffic_active {
                (
                    if raw.google_key.is_empty() && raw.dto.demo_peak_traffic_simulation {
                        "🚦 Option 3: Giờ cao điểm · Google Traffic (Demo)".to_string()
                    } else {
                        "🚦 Option 3: Giờ cao điểm · Google Traffic".to_string()
                    },
                    "🚦 Option 3: ピーク時 · Google渋滞計算".to_string(),
                    "🚦 Option 3: Rush Hour · Google Traffic".to_string(),
                    "© Vietmap · 🚦 Google Traffic".to_string(),
                )
            } else {
                (
                    "🌤️ Option 3: Vietmap (Ngoài giờ cao điểm)".to_string(),
                    "🌤️ Option 3: Vietmap（オフピーク）".to_string(),
                    "🌤️ Option 3: Vietmap (Off-Peak)".to_string(),
                    "© Vietmap · Google Peak Ready".to_string(),
                )
            }
        }
        _ => (
            "🟢 Option 1: OSM + OSRM".to_string(),
            "🟢 Option 1: OSM + OSRM".to_string(),
            "🟢 Option 1: OSM + OSRM".to_string(),
            "© OpenStreetMap · Valhalla · OSRM".to_string(),
        ),
    };

    MapEngineClientConfigDto {
        engine_mode: raw.dto.engine_mode.clone(),
        gps_source_mode: raw.dto.gps_source_mode.clone(),
        is_peak_hour_now_vn: raw.dto.is_peak_hour_now_vn,
        peak_hours_csv: raw.dto.peak_hours_csv.clone(),
        use_vietmap_tiles: use_vm_tiles,
        use_vietmap_places: use_vm_places,
        demo_peak_traffic_simulation: raw.dto.demo_peak_traffic_simulation,
        traffic_aware_active: traffic_active,
        mode_badge_vi: b_vi,
        mode_badge_ja: b_ja,
        mode_badge_en: b_en,
        attribution: attr,
    }
}

pub async fn load_public_client_config(pool: &PgPool) -> Result<MapEngineClientConfigDto, ApiError> {
    let raw = load_raw_map_configs(pool, false).await?;
    Ok(build_client_config_dto(&raw))
}

// ---------------------------------------------------------------------------
// Endpoints: Settings & Client Config & Tile Proxy
// ---------------------------------------------------------------------------

async fn get_map_engine_settings(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<MapEngineSettingsDto>>, ApiError> {
    let is_admin = auth.0.role == "R01";
    let cfg = load_raw_map_configs(&state.db, is_admin).await?;
    Ok(api_ok(cfg.dto))
}

async fn get_client_config(
    State(state): State<AppState>,
) -> Result<Json<SuccessEnvelope<MapEngineClientConfigDto>>, ApiError> {
    let dto = load_public_client_config(&state.db).await?;
    Ok(api_ok(dto))
}

async fn update_map_engine_settings(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpdateMapEngineSettingsReq>,
) -> Result<Json<SuccessEnvelope<MapEngineSettingsDto>>, ApiError> {
    auth.require_admin()?;

    let norm_mode =
        normalize_engine_mode(&req.engine_mode).ok_or_else(|| ApiError::bad_request("MSG-COM-E01"))?;

    upsert_cfg(
        &state.db,
        "map_engine_mode",
        norm_mode,
        "Active Map & Routing Mode (LEGACY_OSM_OSRM | PURE_VIETMAP | HYBRID_VIETMAP_GOOGLE_PEAK)",
    )
    .await?;

    if let Some(ref gps_src) = req.gps_source_mode {
        let norm_gps = match gps_src.trim().to_uppercase().as_str() {
            "OBD_BLACKBOX_HYBRID" => "OBD_BLACKBOX_HYBRID",
            _ => "APP_DEVICE_GPS",
        };
        upsert_cfg(
            &state.db,
            "map_engine_gps_source",
            norm_gps,
            "Vehicle live GPS telemetry source (APP_DEVICE_GPS | OBD_BLACKBOX_HYBRID)",
        )
        .await?;
    }

    if let Some(ref obd) = req.obd_provider {
        upsert_cfg(
            &state.db,
            "map_engine_obd_provider",
            &obd.trim().to_uppercase(),
            "Configured OBD / Government GPS Blackbox provider",
        )
        .await?;
    }

    if let Some(ref peak) = req.peak_hours_csv {
        let clean_peak = if peak.trim().is_empty() {
            "06:30-09:00,16:30-19:30"
        } else {
            peak.trim()
        };
        upsert_cfg(
            &state.db,
            "map_engine_peak_hours_csv",
            clean_peak,
            "Vietnam peak traffic windows triggering Google Maps Traffic Routing in Option 3",
        )
        .await?;
    }

    if let Some(ttl) = req.route_cache_ttl_minutes {
        upsert_cfg(
            &state.db,
            "map_engine_cache_ttl_min",
            &ttl.clamp(1, 60).to_string(),
            "Route cache TTL in minutes to prevent duplicate billing calls",
        )
        .await?;
    }

    if let Some(win) = req.morning_scan_window_minutes {
        upsert_cfg(
            &state.db,
            "map_engine_morning_window_min",
            &win.clamp(15, 240).to_string(),
            "Pre-pickup time window (minutes) eligible for morning ETA scan",
        )
        .await?;
    }

    if let Some(mv) = req.morning_scan_min_move_meters {
        upsert_cfg(
            &state.db,
            "map_engine_morning_min_move_m",
            &mv.clamp(50, 2000).to_string(),
            "Minimum GPS displacement (meters) required before re-calling paid routing API",
        )
        .await?;
    }

    if let Some(fb) = req.auto_fallback_osm {
        upsert_cfg(
            &state.db,
            "map_engine_auto_fallback_osm",
            if fb { "1" } else { "0" },
            "Automatically fall back to free OSRM/OpenStreetMap when commercial keys are unset or rate-limited",
        )
        .await?;
    }

    if let Some(sim) = req.demo_peak_traffic_simulation {
        upsert_cfg(
            &state.db,
            "map_engine_demo_peak_sim",
            if sim { "1" } else { "0" },
            "Enable visual peak-hour traffic delay simulation in Option 3 when Google Maps key is not yet entered",
        )
        .await?;
    }

    if let Some(ref vm_key) = req.vietmap_api_key {
        if !vm_key.contains('•') {
            upsert_cfg(
                &state.db,
                "map_engine_vietmap_api_key",
                vm_key.trim(),
                "Vietmap Platform API Key (Tilemap, Autocomplete, Car Routing)",
            )
            .await?;
        }
    }

    if let Some(ref gg_key) = req.google_maps_api_key {
        if !gg_key.contains('•') {
            upsert_cfg(
                &state.db,
                "map_engine_google_maps_api_key",
                gg_key.trim(),
                "Google Maps Standard Traffic Routing API Key (TRAFFIC_AWARE Essentials SKU, Peak Hours)",
            )
            .await?;
        }
    }

    clear_route_and_tile_caches();

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mapEngineSettings".to_string(),
    });

    let updated = load_raw_map_configs(&state.db, true).await?;
    Ok(api_ok_msg("MSG-COM-S01", updated.dto))
}

/// GET /api/v1/map-engine/tiles/{z}/{x}/{y} — 24h Cached Vietmap Tile Proxy with automatic OSM fallback
async fn proxy_map_tile(
    State(state): State<AppState>,
    Path((z, x, y_raw)): Path<(u32, u32, String)>,
) -> Result<Response, ApiError> {
    let y_str = y_raw.trim_end_matches(".png");
    let y: u32 = y_str
        .parse()
        .map_err(|_| ApiError::bad_request("MSG-COM-E01"))?;
    if z > 19 {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let max_coord = 1_u32.checked_shl(z).unwrap_or(1);
    let wrapped_x = x % max_coord;
    if y >= max_coord {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let raw = load_raw_map_configs(&state.db, false).await?;
    let use_vm = (raw.dto.engine_mode == MODE_PURE_VIETMAP
        || raw.dto.engine_mode == MODE_HYBRID_VIETMAP_GOOGLE_PEAK)
        && !raw.vietmap_key.is_empty();

    let cache_key = format!(
        "{}:{}/{}/{}",
        if use_vm { "vm" } else { "osm" },
        z,
        wrapped_x,
        y
    );

    let tile_cache = TILE_PNG_CACHE.get_or_init(|| RwLock::new(HashMap::new()));
    if let Ok(guard) = tile_cache.read() {
        if let Some(hit) = guard.get(&cache_key) {
            if hit.inserted_at.elapsed() < Duration::from_secs(86400) {
                return Ok((
                    StatusCode::OK,
                    [
                        (header::CONTENT_TYPE, "image/png"),
                        (header::CACHE_CONTROL, "public, max-age=86400"),
                    ],
                    hit.val.clone(),
                )
                    .into_response());
            }
        }
    }

    let client = shared_http_client();
    let mut bytes_opt: Option<Bytes> = None;

    if use_vm {
        let vm_url = format!(
            "https://maps.vietmap.vn/api/tm/{}/{}/{}@2x.png?apikey={}",
            z, wrapped_x, y, raw.vietmap_key
        );
        if let Ok(resp) = client.get(&vm_url).send().await {
            if resp.status().is_success() {
                if let Ok(b) = resp.bytes().await {
                    if !b.is_empty() {
                        bytes_opt = Some(b);
                    }
                }
            }
        }
    }

    if bytes_opt.is_none() {
        let osm_url = format!(
            "https://tile.openstreetmap.de/{}/{}/{}.png",
            z, wrapped_x, y
        );
        if let Ok(resp) = client.get(&osm_url).send().await {
            if resp.status().is_success() {
                if let Ok(b) = resp.bytes().await {
                    if !b.is_empty() {
                        bytes_opt = Some(b);
                    }
                }
            }
        }
    }

    let Some(png_bytes) = bytes_opt else {
        return Ok(StatusCode::NOT_FOUND.into_response());
    };

    if let Ok(mut guard) = tile_cache.write() {
        if guard.len() >= 1536 {
            guard.retain(|_, v| v.inserted_at.elapsed() < Duration::from_secs(43200));
            if guard.len() >= 1536 {
                guard.clear();
            }
        }
        guard.insert(
            cache_key,
            TimedEntry {
                val: png_bytes.clone(),
                inserted_at: Instant::now(),
            },
        );
    }

    Ok((
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, "image/png"),
            (header::CACHE_CONTROL, "public, max-age=86400"),
        ],
        png_bytes,
    )
        .into_response())
}

// ---------------------------------------------------------------------------
// Endpoints: Places Autocomplete & Reverse Geocoding Gateway (24h Cached)
// ---------------------------------------------------------------------------

async fn search_places_gateway(
    State(state): State<AppState>,
    _auth: AuthUser,
    Query(query): Query<PlaceSearchQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    let q_clean = query.q.unwrap_or_default().trim().to_string();
    let limit = query.limit.unwrap_or(7).clamp(1, 12);
    if q_clean.chars().count() < 2 {
        return Ok(api_ok(serde_json::json!({ "items": [] })));
    }

    let raw = load_raw_map_configs(&state.db, false).await?;
    let use_vm = (raw.dto.engine_mode == MODE_PURE_VIETMAP
        || raw.dto.engine_mode == MODE_HYBRID_VIETMAP_GOOGLE_PEAK)
        && !raw.vietmap_key.is_empty();

    let cache_key = format!(
        "{}:{}:{}",
        if use_vm { "vm" } else { "osm" },
        limit,
        q_clean.to_lowercase()
    );
    let cache = PLACE_SEARCH_CACHE.get_or_init(|| RwLock::new(HashMap::new()));
    if let Ok(guard) = cache.read() {
        if let Some(hit) = guard.get(&cache_key) {
            if hit.inserted_at.elapsed() < Duration::from_secs(86400) {
                return Ok(api_ok(serde_json::json!({
                    "provider": if use_vm { "VIETMAP" } else { "NOMINATIM" },
                    "items": hit.val
                })));
            }
        }
    }

    let client = shared_http_client();
    let mut results: Vec<MapPlaceItemDto> = Vec::new();

    if use_vm {
        let auto_url = format!(
            "https://maps.vietmap.vn/api/autocomplete/v3?apikey={}&text={}",
            raw.vietmap_key,
            urlencoding_simple(&q_clean)
        );
        if let Ok(resp) = client.get(&auto_url).send().await {
            if resp.status().is_success() {
                if let Ok(arr) = resp.json::<serde_json::Value>().await {
                    if let Some(items) = arr.as_array() {
                        for item in items.iter().take(limit.min(5)) {
                            let ref_id = item["ref_id"].as_str().unwrap_or("").trim();
                            let name = item["name"]
                                .as_str()
                                .or_else(|| item["display"].as_str())
                                .unwrap_or(&q_clean)
                                .trim()
                                .to_string();
                            let subtitle = item["address"]
                                .as_str()
                                .or_else(|| item["display"].as_str())
                                .unwrap_or("")
                                .trim()
                                .to_string();
                            if ref_id.is_empty() {
                                continue;
                            }
                            let place_url = format!(
                                "https://maps.vietmap.vn/api/place/v3?apikey={}&refid={}",
                                raw.vietmap_key,
                                urlencoding_simple(ref_id)
                            );
                            if let Ok(p_resp) = client.get(&place_url).send().await {
                                if let Ok(p_val) = p_resp.json::<serde_json::Value>().await {
                                    if let (Some(lat), Some(lng)) =
                                        (p_val["lat"].as_f64(), p_val["lng"].as_f64())
                                    {
                                        if (8.0..=23.6).contains(&lat)
                                            && (102.0..=110.5).contains(&lng)
                                        {
                                            results.push(MapPlaceItemDto {
                                                name,
                                                subtitle,
                                                lat,
                                                lng,
                                                provider: "VIETMAP".to_string(),
                                            });
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if results.is_empty() {
        let nom_url = format!(
            "https://nominatim.openstreetmap.org/search?format=jsonv2&countrycodes=vn&addressdetails=1&limit={}&accept-language=vi&q={}",
            limit,
            urlencoding_simple(&format!("{}, Việt Nam", q_clean))
        );
        if let Ok(resp) = client.get(&nom_url).send().await {
            if resp.status().is_success() {
                if let Ok(val) = resp.json::<serde_json::Value>().await {
                    if let Some(arr) = val.as_array() {
                        for r in arr.iter().take(limit) {
                            let lat = r["lat"].as_str().and_then(|s| s.parse::<f64>().ok());
                            let lng = r["lon"].as_str().and_then(|s| s.parse::<f64>().ok());
                            let disp = r["display_name"].as_str().unwrap_or("").trim();
                            if let (Some(la), Some(ln)) = (lat, lng) {
                                if !disp.is_empty()
                                    && (8.0..=23.6).contains(&la)
                                    && (102.0..=110.5).contains(&ln)
                                {
                                    let parts: Vec<&str> = disp
                                        .split(',')
                                        .map(str::trim)
                                        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("việt nam"))
                                        .collect();
                                    let name = if parts.len() >= 2 {
                                        format!("{}, {}", parts[0], parts[1])
                                    } else {
                                        parts.first().copied().unwrap_or(&q_clean).to_string()
                                    };
                                    let subtitle = if parts.len() > 2 {
                                        parts[2..parts.len().min(5)].join(", ")
                                    } else {
                                        disp.to_string()
                                    };
                                    results.push(MapPlaceItemDto {
                                        name,
                                        subtitle,
                                        lat: la,
                                        lng: ln,
                                        provider: "NOMINATIM".to_string(),
                                    });
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    if !results.is_empty() {
        if let Ok(mut guard) = cache.write() {
            if guard.len() >= 2048 {
                guard.clear();
            }
            guard.insert(
                cache_key,
                TimedEntry {
                    val: results.clone(),
                    inserted_at: Instant::now(),
                },
            );
        }
    }

    let prov = results
        .first()
        .map(|i| i.provider.as_str())
        .unwrap_or("NOMINATIM");
    Ok(api_ok(serde_json::json!({
        "provider": prov,
        "items": results
    })))
}

async fn reverse_place_gateway(
    State(state): State<AppState>,
    _auth: AuthUser,
    Query(q): Query<PlaceReverseQuery>,
) -> Result<Json<SuccessEnvelope<MapReversePlaceDto>>, ApiError> {
    if !(-90.0..=90.0).contains(&q.lat) || !(-180.0..=180.0).contains(&q.lng) {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let lang = q.lang.unwrap_or_else(|| "vi".to_string());
    let raw = load_raw_map_configs(&state.db, false).await?;
    let use_vm = (raw.dto.engine_mode == MODE_PURE_VIETMAP
        || raw.dto.engine_mode == MODE_HYBRID_VIETMAP_GOOGLE_PEAK)
        && !raw.vietmap_key.is_empty();

    let cache_key = format!(
        "{}:{}:{:.4},{:.4}",
        if use_vm { "vm" } else { "osm" },
        lang,
        q.lat,
        q.lng
    );
    let cache = PLACE_REVERSE_CACHE.get_or_init(|| RwLock::new(HashMap::new()));
    if let Ok(guard) = cache.read() {
        if let Some(hit) = guard.get(&cache_key) {
            if hit.inserted_at.elapsed() < Duration::from_secs(86400) {
                return Ok(api_ok(hit.val.clone()));
            }
        }
    }

    let client = shared_http_client();
    let mut found: Option<MapReversePlaceDto> = None;

    if use_vm {
        let vm_url = format!(
            "https://maps.vietmap.vn/api/reverse/v3?apikey={}&lng={:.6}&lat={:.6}",
            raw.vietmap_key, q.lng, q.lat
        );
        if let Ok(resp) = client.get(&vm_url).send().await {
            if resp.status().is_success() {
                if let Ok(val) = resp.json::<serde_json::Value>().await {
                    let first = val.as_array().and_then(|a| a.first()).unwrap_or(&val);
                    let display = first["display"]
                        .as_str()
                        .or_else(|| first["address"].as_str())
                        .unwrap_or("")
                        .trim();
                    let short = first["name"]
                        .as_str()
                        .filter(|s| !s.trim().is_empty())
                        .unwrap_or(display)
                        .trim();
                    if !display.is_empty() {
                        found = Some(MapReversePlaceDto {
                            label: short.to_string(),
                            full_address: display.to_string(),
                            lat: q.lat,
                            lng: q.lng,
                            provider: "VIETMAP".to_string(),
                        });
                    }
                }
            }
        }
    }

    if found.is_none() {
        let accept = match lang.as_str() {
            "ja" => "ja,vi,en",
            "en" => "en,vi",
            _ => "vi,en",
        };
        let nom_url = format!(
            "https://nominatim.openstreetmap.org/reverse?format=jsonv2&accept-language={}&lat={:.6}&lon={:.6}",
            accept, q.lat, q.lng
        );
        if let Ok(resp) = client.get(&nom_url).send().await {
            if resp.status().is_success() {
                if let Ok(val) = resp.json::<serde_json::Value>().await {
                    let disp = val["display_name"].as_str().unwrap_or("").trim();
                    if !disp.is_empty() {
                        let parts: Vec<&str> = disp
                            .split(',')
                            .map(str::trim)
                            .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("việt nam"))
                            .collect();
                        let label = parts[..parts.len().min(3)].join(", ");
                        found = Some(MapReversePlaceDto {
                            label,
                            full_address: disp.to_string(),
                            lat: q.lat,
                            lng: q.lng,
                            provider: "NOMINATIM".to_string(),
                        });
                    }
                }
            }
        }
    }

    let result = found.unwrap_or_else(|| MapReversePlaceDto {
        label: format!("{:.5}, {:.5}", q.lat, q.lng),
        full_address: format!("{:.5}, {:.5}", q.lat, q.lng),
        lat: q.lat,
        lng: q.lng,
        provider: "COORDINATE_FALLBACK".to_string(),
    });

    if let Ok(mut guard) = cache.write() {
        if guard.len() >= 2048 {
            guard.clear();
        }
        guard.insert(
            cache_key,
            TimedEntry {
                val: result.clone(),
                inserted_at: Instant::now(),
            },
        );
    }

    Ok(api_ok(result))
}

fn urlencoding_simple(s: &str) -> String {
    let mut out = String::with_capacity(s.len() * 2);
    for b in s.as_bytes() {
        match *b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(*b as char);
            }
            b' ' => out.push_str("%20"),
            other => out.push_str(&format!("%{:02X}", other)),
        }
    }
    out
}

// ---------------------------------------------------------------------------
// Unified Multi-Mode Car Routing Engine (Shared 5-Min Cache + Polyline + Demo Sim)
// ---------------------------------------------------------------------------

async fn query_osrm_full_routes(
    client: &reqwest::Client,
    stops: &[LatLngStopDto],
) -> Vec<UnifiedRouteOptionDto> {
    if stops.len() < 2 {
        return Vec::new();
    }
    let coord_str = stops
        .iter()
        .map(|p| format!("{:.5},{:.5}", p.lng, p.lat))
        .collect::<Vec<_>>()
        .join(";");
    let bases = [
        "https://router.project-osrm.org/route/v1/driving",
        "https://routing.openstreetmap.de/routed-car/route/v1/driving",
    ];

    for base in bases {
        let url = format!(
            "{}/{}?alternatives=true&steps=true&overview=full&geometries=geojson",
            base, coord_str
        );
        let Ok(resp) = client.get(&url).send().await else {
            continue;
        };
        if !resp.status().is_success() {
            continue;
        }
        let Ok(val) = resp.json::<serde_json::Value>().await else {
            continue;
        };
        let Some(routes) = val.get("routes").and_then(|v| v.as_array()) else {
            continue;
        };
        let mut parsed = Vec::new();
        for r in routes.iter().take(2) {
            let Some(dist_m) = r["distance"].as_f64() else {
                continue;
            };
            let Some(dur_s) = r["duration"].as_f64() else {
                continue;
            };
            let mut poly = Vec::new();
            if let Some(coords) = r["geometry"]["coordinates"].as_array() {
                for c in coords {
                    if let (Some(lng), Some(lat)) = (
                        c.get(0).and_then(|v| v.as_f64()),
                        c.get(1).and_then(|v| v.as_f64()),
                    ) {
                        poly.push([lat, lng]);
                    }
                }
            }
            if poly.len() < 2 {
                poly = stops.iter().map(|s| [s.lat, s.lng]).collect();
            }
            let summary = extract_osrm_road_summary(r);
            let km = ((dist_m / 1000.0) * 10.0).round().max(1.0) / 10.0;
            let mins = (dur_s / 60.0).ceil().max(3.0) as i64;
            parsed.push(UnifiedRouteOptionDto {
                polyline: poly,
                distance_km: km,
                static_duration_minutes: mins,
                traffic_duration_minutes: mins,
                congestion_delay_minutes: 0,
                traffic_level: "NORMAL".to_string(),
                via_summary: summary,
            });
        }
        if !parsed.is_empty() {
            return parsed;
        }
    }
    Vec::new()
}

fn extract_osrm_road_summary(route_val: &serde_json::Value) -> String {
    let mut names: Vec<String> = Vec::new();
    if let Some(legs) = route_val["legs"].as_array() {
        for leg in legs {
            if let Some(steps) = leg["steps"].as_array() {
                for st in steps {
                    let nm = st["name"].as_str().unwrap_or("").trim();
                    if nm.len() >= 3 && !names.iter().any(|x| x.eq_ignore_ascii_case(nm)) {
                        names.push(nm.to_string());
                        if names.len() >= 3 {
                            break;
                        }
                    }
                }
            }
        }
    }
    if names.is_empty() {
        let s = route_val["legs"]
            .as_array()
            .and_then(|l| l.first())
            .and_then(|l| l["summary"].as_str())
            .unwrap_or("")
            .trim();
        if !s.is_empty() {
            return s.to_string();
        }
        "Lộ trình đường bộ ô tô".to_string()
    } else {
        names.join(" · ")
    }
}

async fn query_vietmap_full_routes(
    client: &reqwest::Client,
    api_key: &str,
    stops: &[LatLngStopDto],
    avoid_tolls: bool,
) -> Vec<UnifiedRouteOptionDto> {
    if api_key.is_empty() || stops.len() < 2 {
        return Vec::new();
    }
    let pts_query = stops
        .iter()
        .map(|p| format!("point={:.5},{:.5}", p.lat, p.lng))
        .collect::<Vec<_>>()
        .join("&");
    let toll_param = if avoid_tolls { "&avoid=toll" } else { "" };
    let url = format!(
        "https://maps.vietmap.vn/api/route?api-version=1.1&apikey={}&{}&vehicle=car&points_encoded=true{}",
        api_key, pts_query, toll_param
    );
    let Ok(resp) = client.get(&url).send().await else {
        return Vec::new();
    };
    if !resp.status().is_success() {
        return Vec::new();
    }
    let Ok(val) = resp.json::<serde_json::Value>().await else {
        return Vec::new();
    };
    let Some(paths) = val.get("paths").and_then(|v| v.as_array()) else {
        return Vec::new();
    };

    let mut out = Vec::new();
    for p in paths.iter().take(2) {
        let Some(dist_m) = p["distance"].as_f64() else {
            continue;
        };
        let Some(time_ms) = p["time"].as_f64() else {
            continue;
        };
        let mut poly = if let Some(enc) = p["points"].as_str() {
            decode_encoded_polyline(enc, 5)
        } else {
            Vec::new()
        };
        if poly.len() < 2 {
            poly = stops.iter().map(|s| [s.lat, s.lng]).collect();
        }
        let mut street_names = Vec::new();
        if let Some(instrs) = p["instructions"].as_array() {
            for ins in instrs {
                let st_name = ins["street_name"].as_str().unwrap_or("").trim();
                if st_name.len() >= 3
                    && !street_names
                        .iter()
                        .any(|x: &String| x.eq_ignore_ascii_case(st_name))
                {
                    street_names.push(st_name.to_string());
                    if street_names.len() >= 3 {
                        break;
                    }
                }
            }
        }
        let km = ((dist_m / 1000.0) * 10.0).round().max(1.0) / 10.0;
        let mins = (time_ms / 60000.0).ceil().max(3.0) as i64;
        out.push(UnifiedRouteOptionDto {
            polyline: poly,
            distance_km: km,
            static_duration_minutes: mins,
            traffic_duration_minutes: mins,
            congestion_delay_minutes: 0,
            traffic_level: "NORMAL".to_string(),
            via_summary: if street_names.is_empty() {
                "Lộ trình ô tô Vietmap".to_string()
            } else {
                street_names.join(" · ")
            },
        });
    }
    out
}

/// Standard Google Maps Traffic-Aware Routing (`TRAFFIC_AWARE` Essentials SKU — $5/1k, 10,000 free/month).
/// Never requests `TRAFFIC_AWARE_OPTIMAL` or `TRAFFIC_ON_POLYLINE` so Routes Pro is never billed.
async fn query_google_standard_traffic_full_routes(
    client: &reqwest::Client,
    api_key: &str,
    stops: &[LatLngStopDto],
    avoid_tolls: bool,
) -> Vec<UnifiedRouteOptionDto> {
    if api_key.is_empty() || stops.len() < 2 {
        return Vec::new();
    }
    let origin = stops.first().unwrap();
    let dest = stops.last().unwrap();
    let intermediates: Vec<serde_json::Value> = if stops.len() > 2 {
        stops[1..stops.len() - 1]
            .iter()
            .map(|w| {
                serde_json::json!({
                    "location": { "latLng": { "latitude": w.lat, "longitude": w.lng } }
                })
            })
            .collect()
    } else {
        Vec::new()
    };

    let mut body = serde_json::json!({
        "origin": { "location": { "latLng": { "latitude": origin.lat, "longitude": origin.lng } } },
        "destination": { "location": { "latLng": { "latitude": dest.lat, "longitude": dest.lng } } },
        "travelMode": "DRIVE",
        "routingPreference": "TRAFFIC_AWARE",
        "computeAlternativeRoutes": intermediates.is_empty(),
        "routeModifiers": { "avoidTolls": avoid_tolls }
    });
    if !intermediates.is_empty() {
        body["intermediates"] = serde_json::Value::Array(intermediates);
    }

    let Ok(resp) = client
        .post("https://routes.googleapis.com/directions/v2:computeRoutes")
        .header("X-Goog-Api-Key", api_key)
        .header(
            "X-Goog-FieldMask",
            "routes.distanceMeters,routes.duration,routes.staticDuration,routes.description,routes.polyline.encodedPolyline",
        )
        .json(&body)
        .send()
        .await
    else {
        return Vec::new();
    };
    if !resp.status().is_success() {
        return Vec::new();
    }
    let Ok(val) = resp.json::<serde_json::Value>().await else {
        return Vec::new();
    };
    let Some(routes) = val.get("routes").and_then(|v| v.as_array()) else {
        return Vec::new();
    };

    let parse_sec =
        |s: Option<&str>| -> Option<f64> { s?.trim_end_matches('s').parse::<f64>().ok() };
    let mut out = Vec::new();
    for r in routes.iter().take(2) {
        let Some(dist_m) = r["distanceMeters"].as_f64() else {
            continue;
        };
        let Some(traffic_sec) = parse_sec(r["duration"].as_str()) else {
            continue;
        };
        let static_sec = parse_sec(r["staticDuration"].as_str()).unwrap_or(traffic_sec);
        let mut poly = r["polyline"]["encodedPolyline"]
            .as_str()
            .map(|enc| decode_encoded_polyline(enc, 5))
            .unwrap_or_default();
        if poly.len() < 2 {
            poly = stops.iter().map(|s| [s.lat, s.lng]).collect();
        }
        let km = ((dist_m / 1000.0) * 10.0).round().max(1.0) / 10.0;
        let static_min = (static_sec / 60.0).ceil().max(3.0) as i64;
        let traffic_min = (traffic_sec / 60.0).ceil().max(3.0) as i64;
        let delay = (traffic_min - static_min).max(0);
        let level = if delay >= 10 {
            "TRAFFIC_JAM"
        } else if delay >= 4 {
            "SLOW"
        } else {
            "NORMAL"
        }
        .to_string();
        let desc = r["description"]
            .as_str()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or("Lộ trình Google Traffic giờ cao điểm")
            .to_string();
        out.push(UnifiedRouteOptionDto {
            polyline: poly,
            distance_km: km,
            static_duration_minutes: static_min,
            traffic_duration_minutes: traffic_min,
            congestion_delay_minutes: delay,
            traffic_level: level,
            via_summary: desc,
        });
    }
    out
}

/// Applies realistic Hanoi / Industrial Park peak-hour congestion delay onto real road geometry
/// ONLY when Admin explicitly turns on `demo_peak_traffic_simulation` in `/map-settings` while Google key is unset.
pub fn apply_demo_peak_traffic_simulation(mut routes: Vec<UnifiedRouteOptionDto>) -> Vec<UnifiedRouteOptionDto> {
    for (idx, r) in routes.iter_mut().enumerate() {
        let base = r.static_duration_minutes.max(5);
        // Primary route experiences realistic rush-hour arterial delay (+35%..+45%, min +6m, max +18m);
        // secondary detour has lighter delay (+4..8m) so operators & customers can compare both visually.
        let delay = if idx == 0 {
            ((base as f64 * 0.42).round() as i64).clamp(7, 18)
        } else {
            ((base as f64 * 0.22).round() as i64).clamp(4, 9)
        };
        r.congestion_delay_minutes = delay;
        r.traffic_duration_minutes = base + delay;
        r.traffic_level = if delay >= 10 {
            "TRAFFIC_JAM".to_string()
        } else {
            "SLOW".to_string()
        };
    }
    routes
}

fn synthesize_fallback_route_option(stops: &[LatLngStopDto]) -> UnifiedRouteOptionDto {
    let mut total_km = 0.0;
    let mut poly = Vec::with_capacity(stops.len());
    for (i, s) in stops.iter().enumerate() {
        poly.push([s.lat, s.lng]);
        if i > 0 {
            let (seg_km, _) =
                estimate_road_distance_and_eta(stops[i - 1].lat, stops[i - 1].lng, s.lat, s.lng);
            total_km += seg_km;
        }
    }
    let km = (total_km.max(0.8) * 10.0).round() / 10.0;
    let mins = ((km / 30.0) * 60.0).ceil().max(4.0) as i64;
    UnifiedRouteOptionDto {
        polyline: poly,
        distance_km: km,
        static_duration_minutes: mins,
        traffic_duration_minutes: mins,
        congestion_delay_minutes: 0,
        traffic_level: "NORMAL".to_string(),
        via_summary: "Tuyến đường bộ ước lượng".to_string(),
    }
}

pub async fn compute_route_plan_internal(
    pool: &PgPool,
    req: ComputeUnifiedRouteReq,
) -> Result<UnifiedRoutePlanDto, ApiError> {
    let raw = load_raw_map_configs(pool, false).await?;

    let stops: Vec<LatLngStopDto> = if let Some(list) = req.stops.filter(|l| l.len() >= 2) {
        list
    } else {
        vec![
            LatLngStopDto {
                lat: req.origin_lat.unwrap_or(21.0342),
                lng: req.origin_lng.unwrap_or(105.8112),
            },
            LatLngStopDto {
                lat: req.dest_lat.unwrap_or(21.1186),
                lng: req.dest_lng.unwrap_or(105.7812),
            },
        ]
    };

    for s in &stops {
        if !(-90.0..=90.0).contains(&s.lat) || !(-180.0..=180.0).contains(&s.lng) {
            return Err(ApiError::bad_request("MSG-COM-E01"));
        }
    }

    let mut resolved_profile = req
        .routing_profile
        .clone()
        .unwrap_or_else(|| "CAR_SUV_MPV".to_string());
    let mut allow_toll = req.allow_toll_highway.unwrap_or(true);
    if let Some(ref vid) = req.vehicle_id {
        if !vid.trim().is_empty() {
            if let Ok(Some(vrow)) = crate::db::query(
                "SELECT seats, model_name, COALESCE(routing_profile, '') AS routing_profile, COALESCE(allow_toll_highway, 1) AS allow_toll_highway
                 FROM vehicles WHERE id = ? LIMIT 1",
            )
            .bind(vid.trim())
            .fetch_optional(pool)
            .await
            {
                let seats: i64 = vrow.get("seats");
                let model: String = vrow.get("model_name");
                let db_rp: String = vrow.get("routing_profile");
                if req.routing_profile.is_none() {
                    resolved_profile =
                        crate::routes::vehicles::normalize_routing_profile(Some(&db_rp), seats, &model);
                }
                if req.allow_toll_highway.is_none() {
                    allow_toll = vrow.get::<i64, _>("allow_toll_highway") != 0;
                }
            }
        }
    }
    let avoid_tolls = !allow_toll;

    let is_peak_trigger = raw.dto.engine_mode == MODE_HYBRID_VIETMAP_GOOGLE_PEAK
        && req
            .force_peak_hour
            .unwrap_or(raw.dto.is_peak_hour_now_vn || raw.dto.demo_peak_traffic_simulation);

    let stops_sig = stops
        .iter()
        .map(|p| format!("{:.4},{:.4}", p.lat, p.lng))
        .collect::<Vec<_>>()
        .join(";");
    let cache_key = format!(
        "{}|pk={}|sim={}|vm={}|gg={}|rp={}|toll={}|{}",
        raw.dto.engine_mode,
        is_peak_trigger,
        raw.dto.demo_peak_traffic_simulation,
        !raw.vietmap_key.is_empty(),
        !raw.google_key.is_empty(),
        resolved_profile,
        allow_toll,
        stops_sig
    );

    let ttl = Duration::from_secs((raw.dto.route_cache_ttl_minutes.max(1) as u64) * 60);
    let r_cache = ROUTE_CACHE.get_or_init(|| RwLock::new(HashMap::new()));
    if let Ok(guard) = r_cache.read() {
        if let Some(hit) = guard.get(&cache_key) {
            if hit.inserted_at.elapsed() < ttl {
                return Ok(hit.val.clone());
            }
        }
    }

    let client = shared_http_client();
    let client_cfg = build_client_config_dto(&raw);

    let plan = if raw.dto.engine_mode == MODE_LEGACY_OSM_OSRM {
        let mut osrm = query_osrm_full_routes(client, &stops).await;
        let provider = if osrm.is_empty() {
            osrm.push(synthesize_fallback_route_option(&stops));
            "HAVERSINE_ROAD_ESTIMATE"
        } else {
            "OSRM_PUBLIC_OSM"
        };
        let primary = osrm.remove(0);
        let alternative = osrm.into_iter().next();
        UnifiedRoutePlanDto {
            engine_mode: MODE_LEGACY_OSM_OSRM.to_string(),
            provider_used: provider.to_string(),
            fallback_used: false,
            is_peak_active: false,
            is_simulated_traffic: false,
            applied_routing_profile: resolved_profile,
            allow_toll_highway: allow_toll,
            estimated_call_cost_vnd: 0,
            attribution: client_cfg.attribution,
            primary,
            alternative,
        }
    } else {
        let mut resolved_routes: Vec<UnifiedRouteOptionDto> = Vec::new();
        let mut provider_used = String::new();
        let mut fallback_used = false;
        let mut is_sim = false;
        let mut cost_vnd = 0_i64;

        // 1. In Option 3 during Peak Hour, try live Google Standard Traffic first
        if is_peak_trigger && !raw.google_key.is_empty() {
            let gg = query_google_standard_traffic_full_routes(
                client,
                &raw.google_key,
                &stops,
                avoid_tolls,
            )
            .await;
            if !gg.is_empty() {
                resolved_routes = gg;
                provider_used = "GOOGLE_MAPS_TRAFFIC_STANDARD".to_string();
                cost_vnd = 128;
            }
        }

        // 2. Next, try Vietmap Car Routing (primary for Option 2 24/7 & Option 3 off-peak)
        if resolved_routes.is_empty() && !raw.vietmap_key.is_empty() {
            let vm =
                query_vietmap_full_routes(client, &raw.vietmap_key, &stops, avoid_tolls).await;
            if !vm.is_empty() {
                resolved_routes = vm;
                provider_used = "VIETMAP_CAR_ROUTING".to_string();
                cost_vnd = 43;
            }
        }

        // 3. Fallback to OSRM real road geometry when commercial keys are unset or unreachable
        if resolved_routes.is_empty() {
            fallback_used = true;
            resolved_routes = query_osrm_full_routes(client, &stops).await;
            if resolved_routes.is_empty() {
                resolved_routes.push(synthesize_fallback_route_option(&stops));
            }
            provider_used = "SAFE_FALLBACK_OSRM".to_string();
            cost_vnd = 0;
        }

        // 4. Optional Customer Demo Peak-Hour Traffic Simulation (only when Option 3 + demo toggle ON + no live Google key)
        if is_peak_trigger && raw.google_key.is_empty() && raw.dto.demo_peak_traffic_simulation {
            resolved_routes = apply_demo_peak_traffic_simulation(resolved_routes);
            provider_used = "DEMO_PEAK_TRAFFIC_SIM".to_string();
            is_sim = true;
        }

        let primary = resolved_routes.remove(0);
        let alternative = resolved_routes.into_iter().next();

        UnifiedRoutePlanDto {
            engine_mode: raw.dto.engine_mode.clone(),
            provider_used,
            fallback_used,
            is_peak_active: is_peak_trigger,
            is_simulated_traffic: is_sim,
            applied_routing_profile: resolved_profile,
            allow_toll_highway: allow_toll,
            estimated_call_cost_vnd: cost_vnd,
            attribution: client_cfg.attribution,
            primary,
            alternative,
        }
    };

    if let Ok(mut guard) = r_cache.write() {
        if guard.len() >= 1024 {
            guard.retain(|_, v| v.inserted_at.elapsed() < ttl);
            if guard.len() >= 1024 {
                guard.clear();
            }
        }
        guard.insert(
            cache_key,
            TimedEntry {
                val: plan.clone(),
                inserted_at: Instant::now(),
            },
        );
    }

    Ok(plan)
}

/// POST /api/v1/map-engine/route — Unified dual-route endpoint for Web Admin, Customer App & Driver App
async fn compute_unified_route(
    State(state): State<AppState>,
    _auth: AuthUser,
    Json(req): Json<ComputeUnifiedRouteReq>,
) -> Result<Json<SuccessEnvelope<UnifiedRoutePlanDto>>, ApiError> {
    let plan = compute_route_plan_internal(&state.db, req).await?;
    Ok(api_ok(plan))
}

/// POST /api/v1/map-engine/test-route — Admin diagnostic route evaluator in `/map-settings`
async fn test_evaluate_route(
    State(state): State<AppState>,
    _auth: AuthUser,
    body: Option<Json<TestEvaluateRouteReq>>,
) -> Result<Json<SuccessEnvelope<RouteEvaluationResultDto>>, ApiError> {
    let req = body.map(|Json(b)| b).unwrap_or_default();
    let plan = compute_route_plan_internal(
        &state.db,
        ComputeUnifiedRouteReq {
            stops: None,
            origin_lat: req.origin_lat,
            origin_lng: req.origin_lng,
            dest_lat: req.dest_lat,
            dest_lng: req.dest_lng,
            vehicle_id: req.vehicle_id,
            routing_profile: req.routing_profile,
            allow_toll_highway: req.allow_toll_highway,
            force_peak_hour: req.force_peak_hour,
        },
    )
    .await?;

    let note = match plan.provider_used.as_str() {
        "GOOGLE_MAPS_TRAFFIC_STANDARD" => format!(
            "Option 3 (Vietmap + Google Giờ cao điểm · {} · ETC={}): Đã kích hoạt Google Maps Traffic tiêu chuẩn (~128 đ/req, miễn phí 10.000 req/tháng đầu).",
            plan.applied_routing_profile, plan.allow_toll_highway
        ),
        "VIETMAP_CAR_ROUTING" => format!(
            "{} · {} · ETC={}: Đã định tuyến bằng Vietmap Car Routing (~42,5 đ/trans, có hóa đơn VAT).",
            plan.engine_mode, plan.applied_routing_profile, plan.allow_toll_highway
        ),
        "DEMO_PEAK_TRAFFIC_SIM" => format!(
            "Option 3 (Chế độ Demo Khách hàng · {} · ETC={}): Đang mô phỏng trực quan độ trễ kẹt xe giờ cao điểm (+{} phút) trên tuyến đường bộ thực tế.",
            plan.applied_routing_profile, plan.allow_toll_highway, plan.primary.congestion_delay_minutes
        ),
        "OSRM_PUBLIC_OSM" | "HAVERSINE_ROAD_ESTIMATE" => {
            "Option 1 (OSM + OSRM): Định tuyến đường bộ ô tô miễn phí 0 VNĐ/tháng.".to_string()
        }
        _ => format!(
            "Đang chọn {} ({} · ETC={}) nhưng chưa điền API Key -> Hệ thống tự động Fallback an toàn về OSM + OSRM (0 đ).",
            plan.engine_mode, plan.applied_routing_profile, plan.allow_toll_highway
        ),
    };

    Ok(api_ok(RouteEvaluationResultDto {
        active_engine_mode: plan.engine_mode,
        resolved_provider: plan.provider_used,
        fallback_used: plan.fallback_used,
        is_peak_trigger: plan.is_peak_active,
        is_simulated_traffic: plan.is_simulated_traffic,
        distance_km: plan.primary.distance_km,
        static_duration_minutes: plan.primary.static_duration_minutes,
        traffic_duration_minutes: plan.primary.traffic_duration_minutes,
        congestion_delay_minutes: plan.primary.congestion_delay_minutes,
        traffic_level: plan.primary.traffic_level,
        applied_routing_profile: plan.applied_routing_profile,
        allow_toll_highway: plan.allow_toll_highway,
        estimated_call_cost_vnd: plan.estimated_call_cost_vnd,
        diagnostic_note: note,
    }))
}

/// Used by `operations.rs` 15-minute morning no-show scan with movement guardrail (`>= 200m` default).
pub async fn estimate_morning_scan_distance_and_eta(
    pool: &PgPool,
    vehicle_id: &str,
    prev_lat: f64,
    prev_lng: f64,
    prev_dist_km: f64,
    prev_eta_mins: i64,
    cur_lat: f64,
    cur_lng: f64,
    pickup_lat: f64,
    pickup_lng: f64,
    mins_until_pickup: i64,
) -> (f64, i64) {
    let Ok(raw) = load_raw_map_configs(pool, false).await else {
        return estimate_road_distance_and_eta(cur_lat, cur_lng, pickup_lat, pickup_lng);
    };

    // Movement guardrail: if the parked vehicle moved less than `morning_scan_min_move_meters` (default 200m),
    // reuse the previous ETA so parked fleet vehicles cost 0 commercial API requests!
    let d_lat = (cur_lat - prev_lat).to_radians();
    let d_lng = (cur_lng - prev_lng).to_radians();
    let a = (d_lat / 2.0).sin().powi(2)
        + prev_lat.to_radians().cos() * cur_lat.to_radians().cos() * (d_lng / 2.0).sin().powi(2);
    let moved_meters = 2.0 * 6_371_000.0 * a.sqrt().atan2((1.0 - a).max(0.0).sqrt());

    if prev_dist_km > 0.0
        && prev_eta_mins > 0
        && moved_meters < (raw.dto.morning_scan_min_move_meters as f64)
    {
        return (prev_dist_km, prev_eta_mins);
    }

    // Only invoke live routing gateway when inside `morning_scan_window_minutes` before pickup
    if raw.dto.engine_mode == MODE_LEGACY_OSM_OSRM
        || mins_until_pickup > raw.dto.morning_scan_window_minutes
        || mins_until_pickup < -30
    {
        return estimate_road_distance_and_eta(cur_lat, cur_lng, pickup_lat, pickup_lng);
    }

    if let Ok(plan) = compute_route_plan_internal(
        pool,
        ComputeUnifiedRouteReq {
            stops: None,
            origin_lat: Some(cur_lat),
            origin_lng: Some(cur_lng),
            dest_lat: Some(pickup_lat),
            dest_lng: Some(pickup_lng),
            vehicle_id: if vehicle_id.is_empty() {
                None
            } else {
                Some(vehicle_id.to_string())
            },
            routing_profile: None,
            allow_toll_highway: None,
            force_peak_hour: None,
        },
    )
    .await
    {
        return (
            plan.primary.distance_km,
            plan.primary.traffic_duration_minutes,
        );
    }

    estimate_road_distance_and_eta(cur_lat, cur_lng, pickup_lat, pickup_lng)
}

#[cfg(test)]
mod tests {
    use super::{
        apply_demo_peak_traffic_simulation, check_is_within_peak_hours, decode_encoded_polyline,
        normalize_engine_mode, UnifiedRouteOptionDto, MODE_HYBRID_VIETMAP_GOOGLE_PEAK,
        MODE_LEGACY_OSM_OSRM, MODE_PURE_VIETMAP,
    };

    #[test]
    fn three_engine_modes_and_peak_hour_parser_work() {
        assert_eq!(
            normalize_engine_mode("LEGACY_OSM_OSRM"),
            Some(MODE_LEGACY_OSM_OSRM)
        );
        assert_eq!(
            normalize_engine_mode("PURE_VIETMAP"),
            Some(MODE_PURE_VIETMAP)
        );
        assert_eq!(
            normalize_engine_mode("HYBRID_VIETMAP_GOOGLE_PEAK"),
            Some(MODE_HYBRID_VIETMAP_GOOGLE_PEAK)
        );
        assert_eq!(
            normalize_engine_mode("HYBRID_SMART_PA3"),
            Some(MODE_HYBRID_VIETMAP_GOOGLE_PEAK)
        );
        assert_eq!(normalize_engine_mode("INVALID_MODE"), None);

        let csv = "06:30-09:00, 16:30-19:30";
        assert!(!check_is_within_peak_hours(csv, 6 * 60 + 15));
        assert!(check_is_within_peak_hours(csv, 7 * 60 + 45));
        assert!(!check_is_within_peak_hours(csv, 11 * 60));
        assert!(check_is_within_peak_hours(csv, 17 * 60 + 30));
        assert!(!check_is_within_peak_hours(csv, 21 * 60));
    }

    #[test]
    fn encoded_polyline_decoder_handles_standard_precision5() {
        // Standard Google Polyline test vector: (38.5, -120.2) -> (40.7, -120.95) -> (43.252, -126.453)
        let pts = decode_encoded_polyline("_p~iF~ps|U_ulLnnqC_mqNvxq`@", 5);
        assert_eq!(pts.len(), 3);
        assert!((pts[0][0] - 38.5).abs() < 1e-4);
        assert!((pts[0][1] - (-120.2)).abs() < 1e-4);
        assert!((pts[2][0] - 43.252).abs() < 1e-4);
        assert!((pts[2][1] - (-126.453)).abs() < 1e-4);
    }

    #[test]
    fn demo_peak_traffic_simulation_computes_realistic_rush_hour_delay() {
        let sample = vec![
            UnifiedRouteOptionDto {
                polyline: vec![[21.0342, 105.8112], [21.1186, 105.7812]],
                distance_km: 14.3,
                static_duration_minutes: 24,
                traffic_duration_minutes: 24,
                congestion_delay_minutes: 0,
                traffic_level: "NORMAL".to_string(),
                via_summary: "Võ Chí Công · Cầu Nhật Tân".to_string(),
            },
            UnifiedRouteOptionDto {
                polyline: vec![[21.0342, 105.8112], [21.1186, 105.7812]],
                distance_km: 15.8,
                static_duration_minutes: 27,
                traffic_duration_minutes: 27,
                congestion_delay_minutes: 0,
                traffic_level: "NORMAL".to_string(),
                via_summary: "Phạm Văn Đồng · Cầu Thăng Long".to_string(),
            },
        ];
        let sim = apply_demo_peak_traffic_simulation(sample);
        assert_eq!(sim.len(), 2);
        assert!(sim[0].congestion_delay_minutes >= 7);
        assert_eq!(
            sim[0].traffic_duration_minutes,
            24 + sim[0].congestion_delay_minutes
        );
        assert_eq!(sim[0].traffic_level, "TRAFFIC_JAM");
        assert!(sim[1].congestion_delay_minutes >= 4);
    }
}
