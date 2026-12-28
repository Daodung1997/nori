use std::{collections::HashMap, time::Duration};

use axum::{
    extract::State,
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

pub const MODE_LEGACY_OSM_OSRM: &str = "LEGACY_OSM_OSRM";
pub const MODE_HYBRID_SMART_PA3: &str = "HYBRID_SMART_PA3";

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/map-engine/settings",
            get(get_map_engine_settings).put(update_map_engine_settings),
        )
        .route("/map-engine/test-route", post(test_evaluate_route))
}

#[derive(Debug, Clone, Serialize)]
pub struct MapEngineSettingsDto {
    pub engine_mode: String,
    pub gps_source_mode: String,
    pub obd_provider: String,
    pub peak_hours_csv: String,
    pub route_cache_ttl_minutes: i64,
    pub morning_scan_window_minutes: i64,
    pub morning_scan_min_move_meters: i64,
    pub tomtom_flood_scan_interval_minutes: i64,
    pub auto_fallback_osm: bool,
    pub has_vietmap_key: bool,
    pub has_google_routes_key: bool,
    pub has_tomtom_key: bool,
    pub vietmap_api_key_masked: String,
    pub google_routes_api_key_masked: String,
    pub tomtom_api_key_masked: String,
    pub active_fleet_vehicle_count: i64,
    pub obd_linked_vehicle_count: i64,
    pub is_peak_hour_now_vn: bool,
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
    pub tomtom_flood_scan_interval_minutes: Option<i64>,
    pub auto_fallback_osm: Option<bool>,
    /// Pass `Some("")` to clear, `Some("***...")` or `None` to leave unchanged, or a new key to update.
    pub vietmap_api_key: Option<String>,
    pub google_routes_api_key: Option<String>,
    pub tomtom_api_key: Option<String>,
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
    crate::db::query(
        "INSERT INTO system_configs (config_key, config_value, description)
         VALUES (?, ?, ?)
         ON CONFLICT (config_key) DO UPDATE SET config_value = EXCLUDED.config_value, description = EXCLUDED.description",
    )
    .bind(key)
    .bind(val)
    .bind(desc)
    .execute(pool)
    .await?;
    Ok(())
}

struct RawMapConfigs {
    dto: MapEngineSettingsDto,
    vietmap_key: String,
    google_key: String,
    tomtom_key: String,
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
        .map(|s| s.trim().to_uppercase())
        .unwrap_or_else(|| MODE_LEGACY_OSM_OSRM.to_string());
    let engine_mode = if raw_mode == MODE_HYBRID_SMART_PA3 {
        MODE_HYBRID_SMART_PA3.to_string()
    } else {
        MODE_LEGACY_OSM_OSRM.to_string()
    };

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

    let tomtom_flood_scan_interval_minutes = map
        .get("map_engine_tomtom_interval_min")
        .and_then(|v| v.parse::<i64>().ok())
        .unwrap_or(5)
        .clamp(2, 60);

    let auto_fallback_osm = map
        .get("map_engine_auto_fallback_osm")
        .map(|v| !matches!(v.trim().to_lowercase().as_str(), "0" | "false" | "no"))
        .unwrap_or(true);

    let vietmap_key = map
        .get("map_engine_vietmap_api_key")
        .cloned()
        .or_else(|| std::env::var("VIETMAP_API_KEY").ok())
        .unwrap_or_default()
        .trim()
        .to_string();
    let google_key = map
        .get("map_engine_google_routes_api_key")
        .cloned()
        .or_else(|| std::env::var("GOOGLE_ROUTES_API_KEY").ok())
        .unwrap_or_default()
        .trim()
        .to_string();
    let tomtom_key = map
        .get("map_engine_tomtom_api_key")
        .cloned()
        .or_else(|| std::env::var("TOMTOM_TRAFFIC_API_KEY").ok())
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
        tomtom_flood_scan_interval_minutes,
        auto_fallback_osm,
        has_vietmap_key: !vietmap_key.is_empty(),
        has_google_routes_key: !google_key.is_empty(),
        has_tomtom_key: !tomtom_key.is_empty(),
        vietmap_api_key_masked: if is_admin {
            mask_api_key(&vietmap_key)
        } else {
            String::new()
        },
        google_routes_api_key_masked: if is_admin {
            mask_api_key(&google_key)
        } else {
            String::new()
        },
        tomtom_api_key_masked: if is_admin {
            mask_api_key(&tomtom_key)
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
        tomtom_key,
    })
}

/// GET /api/v1/map-engine/settings
async fn get_map_engine_settings(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<MapEngineSettingsDto>>, ApiError> {
    let is_admin = auth.0.role == "R01";
    let cfg = load_raw_map_configs(&state.db, is_admin).await?;
    Ok(api_ok(cfg.dto))
}

/// PUT /api/v1/map-engine/settings
async fn update_map_engine_settings(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpdateMapEngineSettingsReq>,
) -> Result<Json<SuccessEnvelope<MapEngineSettingsDto>>, ApiError> {
    auth.require_admin()?;

    let norm_mode = match req.engine_mode.trim().to_uppercase().as_str() {
        MODE_HYBRID_SMART_PA3 => MODE_HYBRID_SMART_PA3,
        MODE_LEGACY_OSM_OSRM => MODE_LEGACY_OSM_OSRM,
        _ => return Err(ApiError::bad_request("MSG-COM-E01")),
    };

    upsert_cfg(
        &state.db,
        "map_engine_mode",
        norm_mode,
        "Active Map, GPS & Traffic Routing Mode (LEGACY_OSM_OSRM | HYBRID_SMART_PA3)",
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
            "Vietnam peak traffic windows triggering Google Routes TRAFFIC_AWARE_OPTIMAL",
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
            "Pre-pickup time window (minutes) eligible for live traffic ETA scan",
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

    if let Some(tt_int) = req.tomtom_flood_scan_interval_minutes {
        upsert_cfg(
            &state.db,
            "map_engine_tomtom_interval_min",
            &tt_int.clamp(2, 60).to_string(),
            "TomTom regional bbox scan interval (minutes) for flood and road-closure alerts",
        )
        .await?;
    }

    if let Some(fb) = req.auto_fallback_osm {
        upsert_cfg(
            &state.db,
            "map_engine_auto_fallback_osm",
            if fb { "1" } else { "0" },
            "Automatically fall back to free OSRM/Valhalla when commercial keys are unset or rate-limited",
        )
        .await?;
    }

    if let Some(ref vm_key) = req.vietmap_api_key {
        if !vm_key.contains('•') {
            upsert_cfg(
                &state.db,
                "map_engine_vietmap_api_key",
                vm_key.trim(),
                "Vietmap Platform API Key (Tilemap, Autocomplete, Off-Peak Car Routing)",
            )
            .await?;
        }
    }

    if let Some(ref gg_key) = req.google_routes_api_key {
        if !gg_key.contains('•') {
            upsert_cfg(
                &state.db,
                "map_engine_google_routes_api_key",
                gg_key.trim(),
                "Google Maps Platform Routes API v2 Key (TRAFFIC_AWARE_OPTIMAL & TRAFFIC_ON_POLYLINE)",
            )
            .await?;
        }
    }

    if let Some(ref tt_key) = req.tomtom_api_key {
        if !tt_key.contains('•') {
            upsert_cfg(
                &state.db,
                "map_engine_tomtom_api_key",
                tt_key.trim(),
                "TomTom Traffic Incidents API v5 Key (Automated Flooding & Road Closure detection)",
            )
            .await?;
        }
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "mapEngineSettings".to_string(),
    });

    let updated = load_raw_map_configs(&state.db, true).await?;
    Ok(api_ok_msg("MSG-COM-S01", updated.dto))
}

#[derive(Debug, Deserialize, Default)]
pub struct TestEvaluateRouteReq {
    pub origin_lat: Option<f64>,
    pub origin_lng: Option<f64>,
    pub dest_lat: Option<f64>,
    pub dest_lng: Option<f64>,
    pub force_peak_or_rain: Option<bool>,
    pub vehicle_id: Option<String>,
    pub routing_profile: Option<String>,
    pub allow_toll_highway: Option<bool>,
}

#[derive(Debug, Serialize)]
pub struct TrafficIncidentAlertDto {
    pub category_code: i64,
    pub category_name: String,
    pub description: String,
    pub severity: String,
}

#[derive(Debug, Serialize)]
pub struct RouteEvaluationResultDto {
    pub active_engine_mode: String,
    pub resolved_provider: String,
    pub fallback_used: bool,
    pub is_peak_or_hazard_trigger: bool,
    pub distance_km: f64,
    pub static_duration_minutes: i64,
    pub traffic_duration_minutes: i64,
    pub congestion_delay_minutes: i64,
    pub traffic_level: String,
    pub flood_or_closure_alerts: Vec<TrafficIncidentAlertDto>,
    pub applied_routing_profile: String,
    pub allow_toll_highway: bool,
    pub estimated_call_cost_vnd: i64,
    pub diagnostic_note: String,
}

async fn query_osrm_public_route(
    client: &reqwest::Client,
    olat: f64,
    olng: f64,
    dlat: f64,
    dlng: f64,
) -> Option<(f64, i64)> {
    let url = format!(
        "https://router.project-osrm.org/route/v1/driving/{:.5},{:.5};{:.5},{:.5}?overview=false",
        olng, olat, dlng, dlat
    );
    let resp = client.get(&url).send().await.ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let val: serde_json::Value = resp.json().await.ok()?;
    let route0 = val.get("routes")?.as_array()?.first()?;
    let dist_m = route0.get("distance")?.as_f64()?;
    let dur_s = route0.get("duration")?.as_f64()?;
    let km = ((dist_m / 1000.0) * 10.0).round() / 10.0;
    let mins = (dur_s / 60.0).ceil().max(3.0) as i64;
    Some((km.max(0.1), mins))
}

async fn query_tomtom_incidents_bbox(
    client: &reqwest::Client,
    api_key: &str,
    olat: f64,
    olng: f64,
    dlat: f64,
    dlng: f64,
) -> Vec<TrafficIncidentAlertDto> {
    if api_key.is_empty() {
        return Vec::new();
    }
    let min_lng = olng.min(dlng) - 0.04;
    let min_lat = olat.min(dlat) - 0.04;
    let max_lng = olng.max(dlng) + 0.04;
    let max_lat = olat.max(dlat) + 0.04;
    let fields = "{incidents{properties{iconCategory,magnitudeOfDelay,events{description}}}}";
    let url = format!(
        "https://api.tomtom.com/traffic/services/5/incidentDetails?key={}&bbox={:.4},{:.4},{:.4},{:.4}&fields={}&language=vi-VN&timeValidityFilter=present",
        api_key, min_lng, min_lat, max_lng, max_lat, fields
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
    let Some(arr) = val.get("incidents").and_then(|v| v.as_array()) else {
        return Vec::new();
    };

    let mut out = Vec::new();
    for item in arr.iter().take(8) {
        let props = &item["properties"];
        let cat = props["iconCategory"].as_i64().unwrap_or(0);
        // Focus on Flooding (11), Rain Hazard (10), Road Closed (8), Accident (1), Major Jam (6)
        if !matches!(cat, 1 | 6 | 8 | 10 | 11) {
            continue;
        }
        let cat_name = match cat {
            11 => "FLOODING (Ngập úng mặt đường)",
            10 => "WEATHER_RAIN (Mưa lớn giảm tầm nhìn / nguy cơ ngập)",
            8 => "ROAD_CLOSED (Đóng đường / Cấm ô tô)",
            1 => "ACCIDENT (Tai nạn giao thông)",
            _ => "TRAFFIC_JAM (Ùn tắc kéo dài)",
        }
        .to_string();
        let desc = props["events"]
            .as_array()
            .and_then(|ev| ev.first())
            .and_then(|e| e["description"].as_str())
            .unwrap_or("Phát hiện sự cố tự động từ TomTom Traffic API")
            .to_string();
        let sev = if matches!(cat, 8 | 11) {
            "CRITICAL"
        } else {
            "WARNING"
        }
        .to_string();
        out.push(TrafficIncidentAlertDto {
            category_code: cat,
            category_name: cat_name,
            description: desc,
            severity: sev,
        });
    }
    out
}

async fn query_google_routes_v2(
    client: &reqwest::Client,
    api_key: &str,
    olat: f64,
    olng: f64,
    dlat: f64,
    dlng: f64,
    avoid_tolls: bool,
) -> Option<(f64, i64, i64, String)> {
    if api_key.is_empty() {
        return None;
    }
    let body = serde_json::json!({
        "origin": { "location": { "latLng": { "latitude": olat, "longitude": olng } } },
        "destination": { "location": { "latLng": { "latitude": dlat, "longitude": dlng } } },
        "travelMode": "DRIVE",
        "routingPreference": "TRAFFIC_AWARE_OPTIMAL",
        "routeModifiers": { "avoidTolls": avoid_tolls },
        "computeAlternativeRoutes": true,
        "extraComputations": ["TRAFFIC_ON_POLYLINE"]
    });
    let resp = client
        .post("https://routes.googleapis.com/directions/v2:computeRoutes")
        .header("X-Goog-Api-Key", api_key)
        .header(
            "X-Goog-FieldMask",
            "routes.distanceMeters,routes.duration,routes.staticDuration,routes.travelAdvisory.speedReadingIntervals",
        )
        .json(&body)
        .send()
        .await
        .ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let val: serde_json::Value = resp.json().await.ok()?;
    let r0 = val.get("routes")?.as_array()?.first()?;
    let dist_m = r0["distanceMeters"].as_f64()?;
    let parse_sec = |s: Option<&str>| -> Option<f64> {
        s?.trim_end_matches('s').parse::<f64>().ok()
    };
    let traffic_sec = parse_sec(r0["duration"].as_str())?;
    let static_sec = parse_sec(r0["staticDuration"].as_str()).unwrap_or(traffic_sec);

    let mut has_jam = false;
    let mut has_slow = false;
    if let Some(intervals) = r0["travelAdvisory"]["speedReadingIntervals"].as_array() {
        for iv in intervals {
            match iv["speed"].as_str().unwrap_or("NORMAL") {
                "TRAFFIC_JAM" => has_jam = true,
                "SLOW" => has_slow = true,
                _ => {}
            }
        }
    }
    let level = if has_jam {
        "TRAFFIC_JAM"
    } else if has_slow {
        "SLOW"
    } else {
        "NORMAL"
    }
    .to_string();

    let km = ((dist_m / 1000.0) * 10.0).round() / 10.0;
    let static_min = (static_sec / 60.0).ceil().max(3.0) as i64;
    let traffic_min = (traffic_sec / 60.0).ceil().max(3.0) as i64;
    Some((km.max(0.1), static_min, traffic_min, level))
}

async fn query_vietmap_route(
    client: &reqwest::Client,
    api_key: &str,
    olat: f64,
    olng: f64,
    dlat: f64,
    dlng: f64,
    avoid_tolls: bool,
) -> Option<(f64, i64)> {
    if api_key.is_empty() {
        return None;
    }
    let toll_param = if avoid_tolls { "&avoid=toll" } else { "" };
    let url = format!(
        "https://maps.vietmap.vn/api/route?api-version=1.1&apikey={}&point={:.5},{:.5}&point={:.5},{:.5}&vehicle=car{}",
        api_key, olat, olng, dlat, dlng, toll_param
    );
    let resp = client.get(&url).send().await.ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let val: serde_json::Value = resp.json().await.ok()?;
    let p0 = val.get("paths")?.as_array()?.first()?;
    let dist_m = p0["distance"].as_f64()?;
    let time_ms = p0["time"].as_f64()?;
    let km = ((dist_m / 1000.0) * 10.0).round() / 10.0;
    let mins = (time_ms / 60000.0).ceil().max(3.0) as i64;
    Some((km.max(0.1), mins))
}

/// POST /api/v1/map-engine/test-route — Executes the currently configured Map & Traffic Engine pipeline
async fn test_evaluate_route(
    State(state): State<AppState>,
    auth: AuthUser,
    body: Option<Json<TestEvaluateRouteReq>>,
) -> Result<Json<SuccessEnvelope<RouteEvaluationResultDto>>, ApiError> {
    let is_admin = auth.0.role == "R01";
    let raw = load_raw_map_configs(&state.db, is_admin).await?;
    let req = body.map(|Json(b)| b).unwrap_or_default();

    // Default test corridor: Đào Tấn (Ba Đình) -> KCN Thăng Long (Đông Anh)
    let olat = req.origin_lat.unwrap_or(21.0342);
    let olng = req.origin_lng.unwrap_or(105.8112);
    let dlat = req.dest_lat.unwrap_or(21.1186);
    let dlng = req.dest_lng.unwrap_or(105.7812);

    // Resolve vehicle-specific routing profile & highway/ETC preference if vehicle_id is provided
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
            .fetch_optional(&state.db)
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

    let client = reqwest::Client::builder()
        .timeout(Duration::from_millis(4200))
        .user_agent("NoriFleetControl/1.0")
        .build()
        .map_err(ApiError::internal)?;

    if raw.dto.engine_mode == MODE_LEGACY_OSM_OSRM {
        let (km, mins, provider) =
            if let Some((osrm_km, osrm_min)) = query_osrm_public_route(&client, olat, olng, dlat, dlng).await {
                (osrm_km, osrm_min, "OSRM_PUBLIC_OSM")
            } else {
                let (fb_km, fb_min) = estimate_road_distance_and_eta(olat, olng, dlat, dlng);
                (fb_km, fb_min, "HAVERSINE_ROAD_ESTIMATE")
            };

        return Ok(api_ok(RouteEvaluationResultDto {
            active_engine_mode: MODE_LEGACY_OSM_OSRM.to_string(),
            resolved_provider: provider.to_string(),
            fallback_used: false,
            is_peak_or_hazard_trigger: false,
            distance_km: km,
            static_duration_minutes: mins,
            traffic_duration_minutes: mins,
            congestion_delay_minutes: 0,
            traffic_level: "UNMETERED_FREE_OSM".to_string(),
            flood_or_closure_alerts: Vec::new(),
            applied_routing_profile: resolved_profile,
            allow_toll_highway: allow_toll,
            estimated_call_cost_vnd: 0,
            diagnostic_note: "Đang chạy Option 1 (Mặc định hiện tại): Bản đồ OpenStreetMap + OSRM miễn phí 0 đ/tháng (không tính hệ số kẹt xe / ngập thời gian thực).".to_string(),
        }));
    }

    // Option 2: HYBRID_SMART_PA3 (Vietmap + Google Routes v2 Pro + TomTom Traffic/Flood Incidents)
    let incidents =
        query_tomtom_incidents_bbox(&client, &raw.tomtom_key, olat, olng, dlat, dlng).await;
    let has_critical_flood_or_closure = incidents
        .iter()
        .any(|i| matches!(i.category_code, 8 | 10 | 11));
    let trigger_google_traffic = req
        .force_peak_or_rain
        .unwrap_or(raw.dto.is_peak_hour_now_vn || has_critical_flood_or_closure);

    if trigger_google_traffic {
        if let Some((km, static_m, traffic_m, level)) =
            query_google_routes_v2(&client, &raw.google_key, olat, olng, dlat, dlng, avoid_tolls).await
        {
            return Ok(api_ok(RouteEvaluationResultDto {
                active_engine_mode: MODE_HYBRID_SMART_PA3.to_string(),
                resolved_provider: "GOOGLE_ROUTES_V2_PRO".to_string(),
                fallback_used: false,
                is_peak_or_hazard_trigger: true,
                distance_km: km,
                static_duration_minutes: static_m,
                traffic_duration_minutes: traffic_m,
                congestion_delay_minutes: (traffic_m - static_m).max(0),
                traffic_level: level,
                flood_or_closure_alerts: incidents,
                applied_routing_profile: resolved_profile.clone(),
                allow_toll_highway: allow_toll,
                estimated_call_cost_vnd: 255,
                diagnostic_note: format!(
                    "Option 2 (Hybrid PA3 — Giờ cao điểm / Có cảnh báo mưa ngập · Profile {} · ETC={}): Đã kích hoạt Google Routes API v2 (TRAFFIC_AWARE_OPTIMAL) kết hợp TomTom Incidents.",
                    resolved_profile, allow_toll
                ),
            }));
        }
    }

    if let Some((vm_km, vm_min)) =
        query_vietmap_route(&client, &raw.vietmap_key, olat, olng, dlat, dlng, avoid_tolls).await
    {
        return Ok(api_ok(RouteEvaluationResultDto {
            active_engine_mode: MODE_HYBRID_SMART_PA3.to_string(),
            resolved_provider: "VIETMAP_CAR_ROUTING".to_string(),
            fallback_used: false,
            is_peak_or_hazard_trigger: trigger_google_traffic,
            distance_km: vm_km,
            static_duration_minutes: vm_min,
            traffic_duration_minutes: vm_min,
            congestion_delay_minutes: 0,
            traffic_level: "NORMAL".to_string(),
            flood_or_closure_alerts: incidents,
            applied_routing_profile: resolved_profile.clone(),
            allow_toll_highway: allow_toll,
            estimated_call_cost_vnd: 43,
            diagnostic_note: format!(
                "Option 2 (Hybrid PA3 — Khung giờ thông thoáng · Profile {} · ETC={}): Đã định tuyến bằng Vietmap Car Routing (~42.5 đ/trans) + TomTom Incidents.",
                resolved_profile, allow_toll
            ),
        }));
    }

    // Graceful fallback to OSRM when commercial API keys have not been entered yet
    let (fb_km, fb_min) =
        if let Some((osrm_km, osrm_min)) = query_osrm_public_route(&client, olat, olng, dlat, dlng).await {
            (osrm_km, osrm_min)
        } else {
            estimate_road_distance_and_eta(olat, olng, dlat, dlng)
        };

    Ok(api_ok(RouteEvaluationResultDto {
        active_engine_mode: MODE_HYBRID_SMART_PA3.to_string(),
        resolved_provider: "HYBRID_SAFE_FALLBACK_OSRM".to_string(),
        fallback_used: true,
        is_peak_or_hazard_trigger: trigger_google_traffic,
        distance_km: fb_km,
        static_duration_minutes: fb_min,
        traffic_duration_minutes: fb_min,
        congestion_delay_minutes: 0,
        traffic_level: "FALLBACK_AWAITING_API_KEYS".to_string(),
        flood_or_closure_alerts: incidents,
        applied_routing_profile: resolved_profile.clone(),
        allow_toll_highway: allow_toll,
        estimated_call_cost_vnd: 0,
        diagnostic_note: format!(
            "Đã bật Option 2 (Hybrid PA3 · Profile {} · ETC={}) nhưng chưa điền API Key -> Hệ thống tự động Fallback an toàn về OSRM (0 đ).",
            resolved_profile, allow_toll
        ),
    }))
}

#[cfg(test)]
mod tests {
    use super::check_is_within_peak_hours;

    #[test]
    fn peak_hour_window_parser_works_accurately() {
        let csv = "06:30-09:00, 16:30-19:30";
        assert!(!check_is_within_peak_hours(csv, 6 * 60 + 15)); // 06:15 -> false
        assert!(check_is_within_peak_hours(csv, 7 * 60 + 45));  // 07:45 -> true
        assert!(!check_is_within_peak_hours(csv, 11 * 60));     // 11:00 -> false
        assert!(check_is_within_peak_hours(csv, 17 * 60 + 30)); // 17:30 -> true
        assert!(!check_is_within_peak_hours(csv, 21 * 60));     // 21:00 -> false
    }
}
