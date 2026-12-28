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
    pub auto_fallback_osm: bool,
    pub has_vietmap_key: bool,
    pub has_google_maps_key: bool,
    pub vietmap_api_key_masked: String,
    pub google_maps_api_key_masked: String,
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
    pub auto_fallback_osm: Option<bool>,
    /// Pass `Some("")` to clear, `Some("•••...")` or `None` to keep existing, or a new key to update.
    pub vietmap_api_key: Option<String>,
    pub google_maps_api_key: Option<String>,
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

    let vietmap_key = map
        .get("map_engine_vietmap_api_key")
        .cloned()
        .or_else(|| std::env::var("VIETMAP_API_KEY").ok())
        .unwrap_or_default()
        .trim()
        .to_string();
    let google_key = map
        .get("map_engine_google_maps_api_key")
        .or_else(|| map.get("map_engine_google_routes_api_key"))
        .cloned()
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

/// Standard Google Maps Traffic-Aware Routing (`TRAFFIC_AWARE` Essentials SKU — $5/1,000 req, 10,000 free/month).
/// Explicitly omits `TRAFFIC_AWARE_OPTIMAL` and `TRAFFIC_ON_POLYLINE` so Routes Pro ($10/1,000) is NEVER billed.
async fn query_google_standard_traffic_route(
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
        "routingPreference": "TRAFFIC_AWARE",
        "routeModifiers": { "avoidTolls": avoid_tolls }
    });
    let resp = client
        .post("https://routes.googleapis.com/directions/v2:computeRoutes")
        .header("X-Goog-Api-Key", api_key)
        .header(
            "X-Goog-FieldMask",
            "routes.distanceMeters,routes.duration,routes.staticDuration",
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
    let parse_sec =
        |s: Option<&str>| -> Option<f64> { s?.trim_end_matches('s').parse::<f64>().ok() };
    let traffic_sec = parse_sec(r0["duration"].as_str())?;
    let static_sec = parse_sec(r0["staticDuration"].as_str()).unwrap_or(traffic_sec);

    let km = ((dist_m / 1000.0) * 10.0).round() / 10.0;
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

/// POST /api/v1/map-engine/test-route — Executes the currently configured Map Engine (Option 1, Option 2, or Option 3)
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

    // OPTION 1: OSM + OSRM (Free)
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
            is_peak_trigger: false,
            distance_km: km,
            static_duration_minutes: mins,
            traffic_duration_minutes: mins,
            congestion_delay_minutes: 0,
            traffic_level: "UNMETERED_FREE_OSM".to_string(),
            applied_routing_profile: resolved_profile,
            allow_toll_highway: allow_toll,
            estimated_call_cost_vnd: 0,
            diagnostic_note: "Option 1 (OSM + OSRM): Định tuyến đường bộ ô tô miễn phí 0 VNĐ/tháng.".to_string(),
        }));
    }

    // OPTION 3: VIETMAP + GOOGLE GIỜ CAO ĐIỂM (Standard TRAFFIC_AWARE during peak windows)
    let trigger_google_peak = raw.dto.engine_mode == MODE_HYBRID_VIETMAP_GOOGLE_PEAK
        && req.force_peak_hour.unwrap_or(raw.dto.is_peak_hour_now_vn);

    if trigger_google_peak {
        if let Some((km, static_m, traffic_m, level)) = query_google_standard_traffic_route(
            &client,
            &raw.google_key,
            olat,
            olng,
            dlat,
            dlng,
            avoid_tolls,
        )
        .await
        {
            return Ok(api_ok(RouteEvaluationResultDto {
                active_engine_mode: MODE_HYBRID_VIETMAP_GOOGLE_PEAK.to_string(),
                resolved_provider: "GOOGLE_MAPS_TRAFFIC_STANDARD".to_string(),
                fallback_used: false,
                is_peak_trigger: true,
                distance_km: km,
                static_duration_minutes: static_m,
                traffic_duration_minutes: traffic_m,
                congestion_delay_minutes: (traffic_m - static_m).max(0),
                traffic_level: level,
                applied_routing_profile: resolved_profile.clone(),
                allow_toll_highway: allow_toll,
                estimated_call_cost_vnd: 128,
                diagnostic_note: format!(
                    "Option 3 (Vietmap + Google Giờ cao điểm · Profile {} · ETC={}): Đang trong khung giờ cao điểm -> Kích hoạt Google Maps Traffic tiêu chuẩn (~128 đ/req, miễn phí 10.000 req/tháng đầu).",
                    resolved_profile, allow_toll
                ),
            }));
        }
    }

    // OPTION 2 (100% Vietmap) OR Off-Peak in OPTION 3
    if let Some((vm_km, vm_min)) =
        query_vietmap_route(&client, &raw.vietmap_key, olat, olng, dlat, dlng, avoid_tolls).await
    {
        let mode_label = if raw.dto.engine_mode == MODE_PURE_VIETMAP {
            "Option 2 (100% Vietmap)"
        } else {
            "Option 3 (Vietmap ngoài giờ cao điểm)"
        };
        return Ok(api_ok(RouteEvaluationResultDto {
            active_engine_mode: raw.dto.engine_mode.clone(),
            resolved_provider: "VIETMAP_CAR_ROUTING".to_string(),
            fallback_used: false,
            is_peak_trigger: trigger_google_peak,
            distance_km: vm_km,
            static_duration_minutes: vm_min,
            traffic_duration_minutes: vm_min,
            congestion_delay_minutes: 0,
            traffic_level: "NORMAL".to_string(),
            applied_routing_profile: resolved_profile.clone(),
            allow_toll_highway: allow_toll,
            estimated_call_cost_vnd: 43,
            diagnostic_note: format!(
                "{} · Profile {} · ETC={}: Đã định tuyến bằng Vietmap Car Routing (~42,5 đ/trans, có hóa đơn VAT).",
                mode_label, resolved_profile, allow_toll
            ),
        }));
    }

    // Safe automatic fallback to OSRM when commercial API keys are not yet configured
    let (fb_km, fb_min) =
        if let Some((osrm_km, osrm_min)) = query_osrm_public_route(&client, olat, olng, dlat, dlng).await {
            (osrm_km, osrm_min)
        } else {
            estimate_road_distance_and_eta(olat, olng, dlat, dlng)
        };

    Ok(api_ok(RouteEvaluationResultDto {
        active_engine_mode: raw.dto.engine_mode.clone(),
        resolved_provider: "SAFE_FALLBACK_OSRM".to_string(),
        fallback_used: true,
        is_peak_trigger: trigger_google_peak,
        distance_km: fb_km,
        static_duration_minutes: fb_min,
        traffic_duration_minutes: fb_min,
        congestion_delay_minutes: 0,
        traffic_level: "FALLBACK_AWAITING_API_KEYS".to_string(),
        applied_routing_profile: resolved_profile.clone(),
        allow_toll_highway: allow_toll,
        estimated_call_cost_vnd: 0,
        diagnostic_note: format!(
            "Đang chọn {} (Profile {} · ETC={}) nhưng chưa điền API Key -> Hệ thống tự động Fallback an toàn về OSM + OSRM (0 đ) để không gián đoạn vận hành.",
            raw.dto.engine_mode, resolved_profile, allow_toll
        ),
    }))
}

#[cfg(test)]
mod tests {
    use super::{
        check_is_within_peak_hours, normalize_engine_mode, MODE_HYBRID_VIETMAP_GOOGLE_PEAK,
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
}
