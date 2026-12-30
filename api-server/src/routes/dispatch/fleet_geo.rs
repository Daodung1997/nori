use axum::{
    extract::{Path, Query, State},
    Json,
};
use serde::{Deserialize, Serialize};
use sqlx::Row;

use super::{
    compute_dispatch_kpi, mobile_driver::ensure_driver_assigned_vehicle, norm_maint_kind,
    query_bookings_for_date, query_paginated_bookings, BookingDto,
};
use crate::{
    auth_guard::AuthUser,
    error::{api_ok, ApiError, SuccessEnvelope},
    state::{AppState, WsEvent},
};

// ============================================================================
// SCR_WEB_004 Tab 6 — Live Fleet Map & End-of-Day Unfinished Trip Reconciliation
// ============================================================================

#[derive(Deserialize)]
pub struct FleetMapQuery {
    pub date: Option<String>,
    pub branch: Option<String>,
    pub status_filter: Option<String>,
    pub q: Option<String>,
}

#[derive(Serialize, Clone)]
pub struct FleetMapSummaryDto {
    pub total_vehicles: i64,
    pub on_trip_count: i64,
    pub pickup_count: i64,
    pub waiting_count: i64,
    pub completed_today_count: i64,
    pub idle_count: i64,
    pub overdue_count: i64,
    pub need_sub_count: i64,
    pub monthly_off_count: i64,
    pub maintenance_count: i64,
}

#[derive(Serialize, Clone)]
pub struct FleetActiveTripDto {
    pub booking_id: String,
    pub booking_no: String,
    pub passenger: String,
    pub customer_name: String,
    pub rental_type: String,
    pub start_date: String,
    pub end_date: String,
    pub start_time: String,
    pub end_time: String,
    pub status: String,
    pub trip_step: String,
    pub is_overdue: bool,
    pub overdue_kind: String,
    pub route_vi: String,
    pub route_ja: String,
    pub route_en: String,
    pub maps_url: String,
    pub gps_service_km: f64,
    pub pickup_lat: f64,
    pub pickup_lng: f64,
    pub dropoff_lat: f64,
    pub dropoff_lng: f64,
    pub route_polyline: Vec<[f64; 2]>,
}

#[derive(Serialize, Clone)]
pub struct FleetVehicleMapDto {
    pub vehicle_id: String,
    pub plate_no: String,
    pub model_name: String,
    pub seats: i64,
    pub min_license: String,
    pub color_vi: String,
    pub color_ja: String,
    pub color_en: String,
    pub branch: String,
    pub branch_name_vi: String,
    pub branch_name_ja: String,
    pub branch_name_en: String,
    pub current_odo_km: i64,
    pub idle_days: i64,
    pub fleet_state: String,
    pub gps_source: String,
    pub gps_provider: String,
    pub gps_device_id: String,
    pub gps_linkage_status: String,
    pub last_gps_at: String,
    pub routing_profile: String,
    pub allow_toll_highway: bool,
    pub lat: f64,
    pub lng: f64,
    pub speed_kmh: f64,
    pub location_vi: String,
    pub location_ja: String,
    pub location_en: String,
    pub driver_id: Option<String>,
    pub driver_name: Option<String>,
    pub driver_phone: Option<String>,
    pub driver_license: Option<String>,
    pub driver_langs: Vec<String>,
    pub driver_on_leave: bool,
    pub maint_type: Option<String>,
    pub maint_to_date: Option<String>,
    pub maint_note: Option<String>,
    pub today_gps_km: f64,
    pub daily_limit_km: i64,
    pub today_trip_count: i64,
    pub active_booking: Option<FleetActiveTripDto>,
}

fn strip_vi_lower(s: &str) -> String {
    let lower = s.to_lowercase();
    let mut out = String::with_capacity(lower.len());
    for ch in lower.chars() {
        let mapped = match ch {
            'à' | 'á' | 'ạ' | 'ả' | 'ã' | 'â' | 'ầ' | 'ấ' | 'ậ' | 'ẩ' | 'ẫ' | 'ă' | 'ằ' | 'ắ'
            | 'ặ' | 'ẳ' | 'ẵ' => 'a',
            'è' | 'é' | 'ẹ' | 'ẻ' | 'ẽ' | 'ê' | 'ề' | 'ế' | 'ệ' | 'ể' | 'ễ' => 'e',
            'ì' | 'í' | 'ị' | 'ỉ' | 'ĩ' => 'i',
            'ò' | 'ó' | 'ọ' | 'ỏ' | 'õ' | 'ô' | 'ồ' | 'ố' | 'ộ' | 'ổ' | 'ỗ' | 'ơ' | 'ờ' | 'ớ'
            | 'ợ' | 'ở' | 'ỡ' => 'o',
            'ù' | 'ú' | 'ụ' | 'ủ' | 'ũ' | 'ư' | 'ừ' | 'ứ' | 'ự' | 'ử' | 'ữ' => 'u',
            'ỳ' | 'ý' | 'ỵ' | 'ỷ' | 'ỹ' => 'y',
            'đ' => 'd',
            other => other,
        };
        out.push(mapped);
    }
    out
}

pub fn match_landmark_coord(
    segment: &str,
) -> Option<((f64, f64), &'static str, &'static str, &'static str)> {
    let norm = strip_vi_lower(segment);
    let landmarks: &[(&[&str], (f64, f64), &str, &str, &str)] = &[
        (&["noi bai", "san bay", "airport"], (21.2187, 105.8042), "Sân bay Nội Bài T2", "ノイバイ空港T2", "Noi Bai Airport T2"),
        (&["thang long iii", "thang long 3"], (21.2985, 105.6512), "KCN Thăng Long III (Vĩnh Phúc)", "タンロンIII工業団地", "Thang Long III IP"),
        (&["thang long ii", "thang long 2", "yen my", "pho noi"], (20.9235, 106.0512), "KCN Thăng Long II (Hưng Yên)", "タンロンII工業団地", "Thang Long II IP"),
        (&["thang long", "dong anh", "kim chung"], (21.1186, 105.7812), "KCN Thăng Long (Đông Anh)", "タンロン工業団地", "Thang Long IP"),
        (&["lotte", "54 lieu giai"], (21.0321, 105.8126), "Lotte Center Hà Nội", "ロッテセンター", "Lotte Center Hanoi"),
        (&["metropolis", "29 lieu giai", "lieu giai"], (21.0315, 105.8138), "Vinhomes Metropolis Liễu Giai", "メトロポリス・リウザイ", "Vinhomes Metropolis"),
        (&["dao tan", "myrcella"], (21.0342, 105.8112), "Myrcella Đào Tấn", "ダオタン Myrcella", "Myrcella Dao Tan"),
        (&["linh lang", "azumaya", "phan ke binh"], (21.0357, 105.8095), "Azumaya Linh Lang", "アズマヤ・リンラン", "Azumaya Linh Lang"),
        (&["kim ma", "lancaster", "nui truc", "daeha"], (21.0313, 105.8194), "Kim Mã · Ba Đình", "キムマー・バーディン", "Kim Ma · Ba Dinh"),
        (&["du parc", "nikko", "tran nhan tong"], (21.0185, 105.8427), "Hotel du Parc · Trần Nhân Tông", "デュパルク・チャンニャントン", "Hotel du Parc"),
        (&["ba trieu", "vincom ba trieu", "hai ba trung"], (21.0114, 105.8492), "Vincom Bà Triệu · Hai Bà Trưng", "ビンコム・バーチュウ", "Vincom Ba Trieu"),
        (&["hoan kiem", "pho co", "capital place", "trang tien", "nha hat lon"], (21.0285, 105.8542), "Trung tâm Hoàn Kiếm", "ホアンキエム中心部", "Hoan Kiem Center"),
        (&["tay ho", "ciputra", "fraser", "xuan dieu", "quang an"], (21.0662, 105.8215), "Tây Hồ · Ciputra", "タイホー・シプトラ", "Tay Ho · Ciputra"),
        (&["keangnam", "pham hung"], (21.0168, 105.7838), "Keangnam Landmark 72", "カンナム72", "Keangnam Landmark 72"),
        (&["my dinh", "roygent", "the manor", "me tri"], (21.0195, 105.7783), "Mỹ Đình · Mễ Trì", "ミーディン", "My Dinh"),
        (&["cau giay", "duy tan", "dich vong", "indochina", "xuan thuy"], (21.0308, 105.7828), "Cầu Giấy · Duy Tân", "カウザイ・ズイタン", "Cau Giay · Duy Tan"),
        (&["tran duy hung", "grand plaza", "trung hoa"], (21.0079, 105.7998), "Trần Duy Hưng · Trung Hòa", "チャンズイフン", "Tran Duy Hung"),
        (&["nguyen chi thanh", "lang ha", "dong da"], (21.0198, 105.8091), "Nguyễn Chí Thanh · Láng Hạ", "グエンチータン", "Nguyen Chi Thanh"),
        (&["thanh xuan", "royal city", "nguyen trai"], (21.0028, 105.8152), "Royal City · Thanh Xuân", "ロイヤルシティ", "Royal City · Thanh Xuan"),
        (&["truong quoc te nhat ban", "ha dong", "to huu"], (20.9845, 105.7695), "Trường QT Nhật Bản (Hà Đông)", "ハノイ日本人学校", "Japanese Int'l School"),
        (&["long bien", "aeon long bien", "savico", "gia lam", "times city"], (21.0272, 105.8992), "Long Biên · AEON Mall", "ロンビエン", "Long Bien"),
        (&["quang minh", "me linh"], (21.1842, 105.7584), "KCN Quang Minh (Mê Linh)", "クアンミン工業団地", "Quang Minh IP"),
        (&["noi bai ip", "soc son"], (21.2335, 105.8260), "KCN Nội Bài (Sóc Sơn)", "ノイバイ工業団地", "Noi Bai IP"),
        (&["hoa lac"], (21.0067, 105.5339), "KCNC Hòa Lạc", "ホアラックハイテクパーク", "Hoa Lac Hi-Tech Park"),
        (&["yen phong"], (21.1982, 105.9615), "KCN Yên Phong (Bắc Ninh)", "イエンフォン工業団地", "Yen Phong IP"),
        (&["vsip bac ninh", "tien son", "tu son"], (21.0885, 105.9682), "KCN VSIP / Tiên Sơn (Bắc Ninh)", "VSIPバクニン", "VSIP Bac Ninh IP"),
        (&["que vo", "bac ninh"], (21.1578, 106.1322), "KCN Quế Võ (Bắc Ninh)", "クエヴォ工業団地", "Que Vo IP (Bac Ninh)"),
        (&["quang chau", "van trung", "dinh tram", "bac giang"], (21.2392, 106.1245), "KCN Quang Châu · Bắc Giang", "クアンチャウ工業団地", "Quang Chau IP"),
        (&["binh xuyen", "ba thien", "khai quang", "vinh yen", "vinh phuc"], (21.2680, 105.6610), "KCN Bình Xuyên · Vĩnh Phúc", "ビンフック工業団地", "Binh Xuyen IP"),
        (&["yen binh", "diem thuy", "song cong", "thai nguyen"], (21.4395, 105.8825), "KCN Yên Bình · Thái Nguyên", "イエンビン工業団地", "Yen Binh IP"),
        (&["dai an", "phuc dien", "tan truong", "hai duong"], (20.9462, 106.2835), "KCN Đại An · Hải Dương", "ダイアン工業団地", "Dai An IP (Hai Duong)"),
        (&["dong van", "chau son", "phu ly", "ha nam"], (20.6425, 105.9189), "KCN Đồng Văn (Hà Nam)", "ドンバン工業団地", "Dong Van IP (Ha Nam)"),
        (&["vsip hai phong", "thuy nguyen"], (20.9125, 106.6710), "KCN VSIP Hải Phòng", "VSIPハイフォン", "VSIP Hai Phong"),
        (&["trang due", "an duong"], (20.8672, 106.5825), "KCN Tràng Duệ (Hải Phòng)", "チャンドゥエ工業団地", "Trang Due IP"),
        (&["nomura"], (20.9102, 106.5784), "KCN Nomura (Hải Phòng)", "野村ハイフォン工業団地", "Nomura Hai Phong IP"),
        (&["dinh vu", "deep c", "cat hai"], (20.8354, 106.7621), "KCN Đình Vũ · Deep C (Hải Phòng)", "ディンヴー工業団地", "Dinh Vu IP (Hai Phong)"),
        (&["avani", "hai phong", "hong bang", "lach tray", "ngo quyen"], (20.8615, 106.6835), "Trung tâm Hải Phòng", "ハイフォン中心部", "Hai Phong Center"),
        (&["hung yen"], (20.9280, 106.0540), "Trung tâm / KCN Hưng Yên", "フンイエン", "Hung Yen"),
    ];

    for (keys, pt, vi, ja, en) in landmarks {
        if keys.iter().any(|k| norm.contains(k)) {
            return Some((*pt, vi, ja, en));
        }
    }
    None
}

fn clean_route_stop_segment(raw: &str) -> String {
    let trimmed = raw.trim();
    if let Some(open_idx) = trimmed.rfind('(') {
        if trimmed.ends_with(')') && open_idx >= 3 {
            let inside = strip_vi_lower(&trimmed[open_idx + 1..trimmed.len() - 1]);
            // Keep geographic province hints in parentheses, strip trip purpose notes
            let is_geo_hint = [
                "ha noi", "hai phong", "bac ninh", "hung yen", "vinh phuc", "ha nam",
                "hai duong", "bac giang", "thai nguyen", "quang ninh", "dong anh",
                "ha dong", "soc son", "me linh",
            ]
            .iter()
            .any(|g| inside.contains(g));
            if !is_geo_hint {
                return trimmed[..open_idx].trim().to_string();
            }
        }
    }
    trimmed.to_string()
}

pub fn split_multi_stop_route(route_text: &str) -> Vec<String> {
    let protected = route_text
        .replace("Hi-Tech", "Hi__HYPHEN__Tech")
        .replace("hi-tech", "hi__HYPHEN__tech")
        .replace("HI-TECH", "HI__HYPHEN__TECH");
    let normalized = protected
        .replace("->", "→")
        .replace("=>", "→")
        .replace("↔", "→")
        .replace('—', "→")
        .replace('–', "→")
        .replace('-', "→")
        .replace(';', "→");
    normalized
        .split('→')
        .map(|s| clean_route_stop_segment(&s.replace("__HYPHEN__", "-")))
        .filter(|s| !s.is_empty())
        .collect()
}

fn url_encode_query_value(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len() * 2);
    for b in raw.as_bytes() {
        match *b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' | b',' => {
                out.push(*b as char);
            }
            b' ' => out.push('+'),
            other => {
                out.push('%');
                out.push_str(&format!("{:02X}", other));
            }
        }
    }
    out
}

fn encode_stop_for_google_maps(stop: &str) -> String {
    // 1. Explicit coordinate pair "21.0321, 105.8126"
    let parts: Vec<&str> = stop.split(',').collect();
    if parts.len() == 2 {
        if let (Ok(lat), Ok(lng)) = (parts[0].trim().parse::<f64>(), parts[1].trim().parse::<f64>()) {
            if (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) {
                return format!("{:.5},{:.5}", lat, lng);
            }
        }
    }
    // 2. Known Northern Vietnam KCN / Landmark / District coordinate
    if let Some(((lat, lng), _, _, _)) = match_landmark_coord(stop) {
        return format!("{:.5},{:.5}", lat, lng);
    }
    // 3. Arbitrary street/building text -> encode full Vietnamese address query
    let norm = strip_vi_lower(stop);
    let with_country = if norm.contains("viet nam") || norm.contains("vietnam") {
        stop.to_string()
    } else {
        format!("{}, Việt Nam", stop)
    };
    url_encode_query_value(&with_country)
}

pub fn resolve_or_generate_multi_stop_maps_url(
    raw_maps_url: Option<&str>,
    route_text: &str,
) -> String {
    if let Some(existing) = raw_maps_url.map(str::trim).filter(|u| {
        !u.is_empty() && (u.starts_with("http://") || u.starts_with("https://"))
    }) {
        return existing.to_string();
    }
    let stops = split_multi_stop_route(route_text);
    if stops.is_empty() {
        return String::new();
    }
    if stops.len() == 1 {
        let q = encode_stop_for_google_maps(&stops[0]);
        return format!("https://www.google.com/maps/search/?api=1&query={}", q);
    }
    let origin = encode_stop_for_google_maps(&stops[0]);
    let dest = encode_stop_for_google_maps(&stops[stops.len() - 1]);
    if stops.len() == 2 {
        return format!(
            "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&travelmode=driving",
            origin, dest
        );
    }
    let waypoints = stops[1..stops.len() - 1]
        .iter()
        .map(|s| encode_stop_for_google_maps(s))
        .collect::<Vec<_>>()
        .join("%7C");
    format!(
        "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&waypoints={}&travelmode=driving",
        origin, dest, waypoints
    )
}

pub fn parse_coord_pair_token(raw: &str) -> Option<(f64, f64)> {
    let cleaned = raw.trim().replace("%2C", ",").replace("%2c", ",");
    let mut parts = cleaned.split(',');
    let lat = parts.next()?.trim().parse::<f64>().ok()?;
    let lng = parts.next()?.trim().parse::<f64>().ok()?;
    if parts.next().is_none() && (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) {
        Some((lat, lng))
    } else {
        None
    }
}

pub fn parse_origin_dest_coords_from_maps_url(
    maps_url: &str,
) -> (Option<(f64, f64)>, Option<(f64, f64)>) {
    let clean = maps_url.trim();
    if clean.is_empty() {
        return (None, None);
    }
    let mut origin_pt: Option<(f64, f64)> = None;
    let mut dest_pt: Option<(f64, f64)> = None;

    if let Some(q_idx) = clean.find('?') {
        let qs = &clean[q_idx + 1..];
        for kv in qs.split('&') {
            if let Some((k, v)) = kv.split_once('=') {
                match k {
                    "origin" => {
                        origin_pt = parse_coord_pair_token(v);
                    }
                    "destination" => {
                        dest_pt = parse_coord_pair_token(v);
                    }
                    "query" | "q" if origin_pt.is_none() => {
                        origin_pt = parse_coord_pair_token(v);
                    }
                    _ => {}
                }
            }
        }
    }
    (origin_pt, dest_pt)
}

pub fn extract_or_derive_pickup_dropoff(
    r: &sqlx::postgres::PgRow,
    route_vi: &str,
) -> (String, Option<f64>, Option<f64>, String, Option<f64>, Option<f64>) {
    let db_pickup = r
        .try_get::<String, _>("pickup_text")
        .unwrap_or_default()
        .trim()
        .to_string();
    let db_dropoff = r
        .try_get::<String, _>("dropoff_text")
        .unwrap_or_default()
        .trim()
        .to_string();
    let maps_url_str = r.try_get::<String, _>("maps_url").unwrap_or_default();
    let (url_orig, url_dest) = parse_origin_dest_coords_from_maps_url(&maps_url_str);

    let mut p_lat = r
        .try_get::<Option<f64>, _>("pickup_lat")
        .ok()
        .flatten()
        .or_else(|| url_orig.map(|c| c.0));
    let mut p_lng = r
        .try_get::<Option<f64>, _>("pickup_lng")
        .ok()
        .flatten()
        .or_else(|| url_orig.map(|c| c.1));
    let mut d_lat = r
        .try_get::<Option<f64>, _>("dropoff_lat")
        .ok()
        .flatten()
        .or_else(|| url_dest.map(|c| c.0));
    let mut d_lng = r
        .try_get::<Option<f64>, _>("dropoff_lng")
        .ok()
        .flatten()
        .or_else(|| url_dest.map(|c| c.1));

    let (pickup_text, dropoff_text) = if db_pickup.is_empty() && db_dropoff.is_empty() {
        let stops = split_multi_stop_route(route_vi);
        let p = stops.first().cloned().unwrap_or_default();
        let d = if stops.len() > 1 {
            stops[1..].join(" → ")
        } else {
            String::new()
        };
        (p, d)
    } else {
        (db_pickup, db_dropoff)
    };

    if (p_lat.is_none() || p_lng.is_none()) && !pickup_text.is_empty() {
        if let Some(((lat, lng), _, _, _)) = match_landmark_coord(&pickup_text) {
            p_lat = Some(lat);
            p_lng = Some(lng);
        }
    }
    if (d_lat.is_none() || d_lng.is_none()) && !dropoff_text.is_empty() {
        if let Some(((lat, lng), _, _, _)) = match_landmark_coord(&dropoff_text) {
            d_lat = Some(lat);
            d_lng = Some(lng);
        }
    }

    (pickup_text, p_lat, p_lng, dropoff_text, d_lat, d_lng)
}

#[allow(clippy::too_many_arguments)]
pub(super) fn build_maps_url_for_pickup_dropoff(
    raw_maps_url: Option<&str>,
    pickup_txt: &str,
    p_lat: Option<f64>,
    p_lng: Option<f64>,
    dropoff_txt: &str,
    d_lat: Option<f64>,
    d_lng: Option<f64>,
    route_text: &str,
) -> String {
    if let Some(existing) = raw_maps_url.map(str::trim).filter(|u| {
        !u.is_empty() && (u.starts_with("http://") || u.starts_with("https://"))
    }) {
        return existing.to_string();
    }

    let origin_tok = match (p_lat, p_lng) {
        (Some(lat), Some(lng)) if (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) => {
            Some(format!("{:.5},{:.5}", lat, lng))
        }
        _ if !pickup_txt.trim().is_empty() => Some(encode_stop_for_google_maps(pickup_txt.trim())),
        _ => None,
    };

    let dest_tok = match (d_lat, d_lng) {
        (Some(lat), Some(lng)) if (8.0..=24.0).contains(&lat) && (102.0..=110.5).contains(&lng) => {
            Some(format!("{:.5},{:.5}", lat, lng))
        }
        _ if !dropoff_txt.trim().is_empty() => Some(encode_stop_for_google_maps(dropoff_txt.trim())),
        _ => None,
    };

    match (origin_tok, dest_tok) {
        (Some(o), Some(d)) => format!(
            "https://www.google.com/maps/dir/?api=1&origin={}&destination={}&travelmode=driving",
            o, d
        ),
        (Some(o), None) => format!("https://www.google.com/maps/search/?api=1&query={}", o),
        (None, Some(d)) => format!("https://www.google.com/maps/search/?api=1&query={}", d),
        (None, None) => resolve_or_generate_multi_stop_maps_url(None, route_text),
    }
}

fn branch_depot_hub(branch_code: &str) -> (f64, f64, &'static str, &'static str, &'static str) {
    let up = branch_code.to_uppercase();
    if up.starts_with("HCM") || up == "SG" {
        (10.7885, 106.7025, "Bãi xe Chi nhánh TP. Hồ Chí Minh", "ホーチミン拠点車庫", "Ho Chi Minh City Depot")
    } else if up == "DN" || up.contains("QN-MT") {
        (16.0595, 108.1715, "Bãi xe Chi nhánh Đà Nẵng · Miền Trung", "ダナン中部車庫", "Da Nang Central Depot")
    } else if up == "NA" {
        (18.6795, 105.6425, "Bãi xe Chi nhánh Nghệ An (VSIP)", "ゲアンVSIP車庫", "Nghe An VSIP Depot")
    } else if up == "TH" {
        (19.8065, 105.7765, "Bãi xe Chi nhánh Thanh Hóa", "タインホア車庫", "Thanh Hoa Depot")
    } else if up.starts_with("HP") {
        (20.8588, 106.6845, "Bãi xe Chi nhánh Hải Phòng", "ハイフォン拠点車庫", "Hai Phong Branch Depot")
    } else if up == "QN" {
        (20.9599, 107.0425, "Bãi xe Chi nhánh Quảng Ninh", "クアンニン車庫", "Quang Ninh Depot")
    } else if up == "HD" {
        (20.9385, 106.3145, "Bãi xe Chi nhánh Hải Dương", "ハイズオン車庫", "Hai Duong Depot")
    } else if up == "TB" {
        (20.4465, 106.3365, "Bãi xe Chi nhánh Thái Bình", "タイビン車庫", "Thai Binh Depot")
    } else if up == "NB" {
        (20.2506, 105.9745, "Bãi xe Chi nhánh Ninh Bình", "ニンビン車庫", "Ninh Binh Depot")
    } else if up == "BG" {
        (21.2585, 106.1625, "Bãi xe Chi nhánh Bắc Giang", "バクザン車庫", "Bac Giang Depot")
    } else if up == "TN" {
        (21.4955, 105.8655, "Bãi xe Chi nhánh Thái Nguyên", "タイグエン車庫", "Thai Nguyen Depot")
    } else if up.contains("BN") {
        (21.1782, 106.0715, "Bãi xe Chi nhánh Bắc Ninh", "バクニン拠点車庫", "Bac Ninh Branch Depot")
    } else if up == "VP" {
        (21.2890, 105.6345, "Bãi xe Chi nhánh Vĩnh Phúc", "ヴィンフック拠点車庫", "Vinh Phuc Branch Depot")
    } else if up == "HY" {
        (20.9280, 106.0540, "Bãi xe Chi nhánh Hưng Yên", "フンイエン拠点車庫", "Hung Yen Branch Depot")
    } else if up == "HNM" || up.contains("HNAM") || up.contains("HNA") {
        (20.6350, 105.9160, "Bãi xe Chi nhánh Hà Nam", "ハナム拠点車庫", "Ha Nam Branch Depot")
    } else if up.contains("HL") {
        (21.0065, 105.5365, "Trạm xe Khu CNC Hòa Lạc", "ホアラック車庫", "Hoa Lac Hi-Tech Hub")
    } else if up.contains("CG") || up.contains("MD") {
        (21.0215, 105.7845, "Trạm xe Cầu Giấy · Mỹ Đình", "カウザイ・ミーディン車庫", "Cau Giay · My Dinh Hub")
    } else if up.contains("LB") || up.contains("GL") {
        (21.0465, 105.8860, "Trạm xe Long Biên", "ロンビエン車庫", "Long Bien Hub")
    } else if up.contains("HN-NB") {
        (21.2145, 105.8035, "Trạm xe Sân bay Nội Bài", "ノイバイ空港待機所", "Noi Bai Airport Station")
    } else if up.contains("TL") || up.contains("DA") {
        (21.1195, 105.7825, "Trạm xe KCN Thăng Long · Đông Anh", "タンロン工業団地車庫", "Thang Long IP Hub")
    } else {
        (21.0338, 105.8140, "Bãi xe Trung tâm Hà Nội (Ba Đình)", "ハノイ中央車庫（バーディン）", "Hanoi Central Depot (Ba Dinh)")
    }
}

fn resolve_route_endpoints_and_corridor(
    route_vi: &str,
    branch_code: &str,
) -> ((f64, f64), (f64, f64), Vec<[f64; 2]>) {
    let parts: Vec<&str> = route_vi
        .split(['→', '↔', '-'])
        .map(str::trim)
        .filter(|s| !s.is_empty() && *s != ">")
        .collect();

    let mut pts: Vec<(f64, f64)> = Vec::new();
    for p in &parts {
        if let Some((coord, _, _, _)) = match_landmark_coord(p) {
            pts.push(coord);
        }
    }
    if pts.len() < 2 {
        if let Some((coord, _, _, _)) = match_landmark_coord(route_vi) {
            if pts.first().copied() != Some(coord) {
                pts.push(coord);
            }
        }
    }

    let hub = branch_depot_hub(branch_code);
    let default_dest = if branch_code.to_uppercase().contains("HP") {
        (20.8354, 106.7621)
    } else {
        (21.1186, 105.7812)
    };

    let pickup = pts.first().copied().unwrap_or((hub.0, hub.1));
    let dropoff = if pts.len() >= 2 {
        *pts.last().unwrap()
    } else if (pickup.0 - default_dest.0).abs() + (pickup.1 - default_dest.1).abs() > 0.02 {
        default_dest
    } else {
        (21.0285, 105.8542)
    };

    let mut poly: Vec<[f64; 2]> = vec![[pickup.0, pickup.1]];
    if (dropoff.1 - pickup.1).abs() > 0.18 && (dropoff.1 > 106.0 || pickup.1 > 106.0) {
        // East corridor: Vành đai 2 -> Cầu Vĩnh Tuy -> Cổ Linh -> QL1A/CT.04 (Bắc Ninh / Hải Phòng)
        let eastbound = dropoff.1 > pickup.1;
        let mut wps = vec![
            [21.0125, 105.8485],
            [21.0038, 105.8752], // Cầu Vĩnh Tuy
            [21.0245, 105.9015], // Nút giao Cổ Linh
        ];
        if dropoff.0 > 21.10 || pickup.0 > 21.10 {
            wps.push([21.0690, 105.9465]); // Cao tốc Hà Nội – Bắc Ninh (CT.01)
            wps.push([21.1320, 106.0350]); // TP. Bắc Ninh
            wps.push([21.1558, 106.1025]); // QL18 Quế Võ
        } else {
            wps.push([20.9850, 105.9680]); // Cao tốc Hà Nội – Hải Phòng (CT.04)
            wps.push([20.9210, 106.2850]);
            wps.push([20.8580, 106.6150]);
        }
        if !eastbound {
            wps.reverse();
        }
        poly.extend(wps);
    } else if (pickup.1 - dropoff.1).abs() > 0.16 && (dropoff.1 < 105.68 || pickup.1 < 105.68) {
        // West corridor: Đại lộ Thăng Long -> Hòa Lạc
        let westbound = dropoff.1 < pickup.1;
        let mut wps = vec![
            [21.0072, 105.7885], // Nút giao BigC Thăng Long
            [21.0046, 105.7248], // An Khánh Km9+600
            [20.9992, 105.6380], // Quốc Oai
            [20.9985, 105.5580], // Nút giao Hòa Lạc
        ];
        if !westbound {
            wps.reverse();
        }
        poly.extend(wps);
    } else if pickup.0 < 21.07 && dropoff.0 > 21.10 {
        // Northbound: Đường Võ Chí Công (west of Hồ Tây) -> Cầu Nhật Tân -> Võ Nguyên Giáp / Võ Văn Kiệt
        poly.push([21.0412, 105.8056]);
        poly.push([21.0565, 105.8058]);
        poly.push([21.0712, 105.8115]); // Võ Chí Công – Xuân La
        poly.push([21.0935, 105.8216]); // Cầu Nhật Tân
        poly.push([21.1145, 105.8148]);
        if dropoff.0 > 21.18 {
            poly.push([21.1685, 105.8068]); // Võ Nguyên Giáp -> Nội Bài
        }
    } else if pickup.0 > 21.10 && dropoff.0 < 21.07 {
        // Southbound from Nội Bài / Đông Anh -> Cầu Nhật Tân -> Võ Chí Công
        if pickup.0 > 21.18 {
            poly.push([21.1685, 105.8068]);
        }
        poly.push([21.1145, 105.8148]);
        poly.push([21.0935, 105.8216]);
        poly.push([21.0712, 105.8115]);
        poly.push([21.0565, 105.8058]);
        poly.push([21.0412, 105.8056]);
    } else if pickup.0 - dropoff.0 > 0.20 || dropoff.0 - pickup.0 > 0.20 {
        // South corridor: Pháp Vân – Cầu Giẽ (Hà Nam / Ninh Bình)
        let southbound = dropoff.0 < pickup.0;
        let mut wps = vec![
            [20.9715, 105.8455], // Nút giao Pháp Vân
            [20.8480, 105.8825], // Thường Tín
            [20.7150, 105.9080], // Phú Xuyên
        ];
        if !southbound {
            wps.reverse();
        }
        poly.extend(wps);
    } else {
        // Inner-city arterial road bend (Kim Mã – Nguyễn Chí Thanh – Vành đai 2/3)
        poly.push([
            pickup.0 + (dropoff.0 - pickup.0) * 0.35,
            pickup.1 + (dropoff.1 - pickup.1) * 0.18,
        ]);
        poly.push([
            pickup.0 + (dropoff.0 - pickup.0) * 0.70,
            pickup.1 + (dropoff.1 - pickup.1) * 0.82,
        ]);
    }
    poly.push([dropoff.0, dropoff.1]);

    (pickup, dropoff, poly)
}

fn interpolate_polyline(poly: &[[f64; 2]], t: f64) -> (f64, f64) {
    if poly.is_empty() {
        return (21.0338, 105.8140);
    }
    if poly.len() == 1 {
        return (poly[0][0], poly[0][1]);
    }
    let clamped = t.clamp(0.0, 1.0);
    let scaled = clamped * ((poly.len() - 1) as f64);
    let idx = (scaled.floor() as usize).min(poly.len() - 2);
    let frac = scaled - (idx as f64);
    let a = poly[idx];
    let b = poly[idx + 1];
    (a[0] + (b[0] - a[0]) * frac, a[1] + (b[1] - a[1]) * frac)
}

/// SCR_WEB_004 Tab 6 — Live Fleet Map, Vehicle Operational States & Overdue Trips
pub(super) async fn get_dispatch_fleet_map(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<FleetMapQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    let target_date = q
        .date
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(&today_iso)
        .to_string();
    let branch_filter = q
        .branch
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let status_filter = q
        .status_filter
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());

    let kpi = compute_dispatch_kpi(&state, &target_date, branch_filter).await?;

    // 1. Fetch all fleet vehicles (optionally filtered by branch)
    let veh_rows = crate::db::query(
        "SELECT v.*, br.code AS branch_code,
                br.name_vi AS branch_name_vi, br.name_ja AS branch_name_ja, br.name_en AS branch_name_en,
                dp.id AS paired_driver_id, dp.license_class AS paired_driver_license,
                da.full_name AS paired_driver_name, da.phone AS paired_driver_phone,
                COALESCE(dp.spoken_langs_csv, '') AS paired_driver_langs,
                (SELECT COUNT(*) FROM driver_leave_periods lv WHERE lv.driver_id = dp.id AND NOT (lv.to_date < ? OR lv.from_date > ?)) AS drv_leave_cnt,
                (SELECT vm.maint_type FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = v.id AND NOT (vm.to_date < ? OR vm.from_date > ?) LIMIT 1) AS active_maint_type,
                (SELECT vm.to_date FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = v.id AND NOT (vm.to_date < ? OR vm.from_date > ?) LIMIT 1) AS active_maint_to,
                (SELECT vm.note FROM vehicle_maintenance_periods vm WHERE vm.vehicle_id = v.id AND NOT (vm.to_date < ? OR vm.from_date > ?) LIMIT 1) AS active_maint_note,
                (SELECT COUNT(*) FROM monthly_off_schedules mo WHERE mo.vehicle_id = v.id AND mo.off_date = ?) AS mo_cnt,
                CAST(COALESCE((SELECT m.gps_km FROM daily_mileage_settlements m WHERE m.vehicle_id = v.id AND m.service_date = ? LIMIT 1), 0.0) AS DOUBLE PRECISION) AS settled_gps_km,
                CAST(COALESCE((SELECT c.daily_km_limit FROM contracts c WHERE c.paired_vehicle_id = v.id LIMIT 1), 100) AS BIGINT) AS contract_limit_km
         FROM vehicles v
         LEFT JOIN branches br ON br.id = v.branch_id
         LEFT JOIN LATERAL (
             SELECT dp2.id, dp2.account_id, dp2.license_class, dp2.spoken_langs_csv
             FROM driver_profiles dp2
             WHERE COALESCE(NULLIF(dp2.today_vehicle_id, ''), dp2.default_vehicle_id) = v.id
             ORDER BY CASE WHEN dp2.today_vehicle_id = v.id THEN 0 ELSE 1 END, dp2.id ASC
             LIMIT 1
         ) dp ON TRUE
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE (? IS NULL OR UPPER(br.code) = UPPER(?) OR UPPER(v.branch_id) = UPPER(?))
         ORDER BY v.id ASC",
    )
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(&target_date)
    .bind(branch_filter)
    .bind(branch_filter)
    .bind(branch_filter)
    .fetch_all(&state.db)
    .await?;

    // 2. Fetch today's active bookings
    let today_bookings = query_bookings_for_date(&state, &target_date, branch_filter).await?;

    // 3. Fetch all overdue unfinished past bookings (end_date < target_date & trip_step != 'DONE')
    let (overdue_trips, _) = query_paginated_bookings(
        &state,
        false,
        &target_date,
        branch_filter,
        Some("overdue"),
        None,
        1,
        200,
    )
    .await?;

    let mut summary = FleetMapSummaryDto {
        total_vehicles: 0,
        on_trip_count: 0,
        pickup_count: 0,
        waiting_count: 0,
        completed_today_count: 0,
        idle_count: 0,
        overdue_count: 0,
        need_sub_count: 0,
        monthly_off_count: 0,
        maintenance_count: 0,
    };

    let mut all_vehicles: Vec<FleetVehicleMapDto> = Vec::with_capacity(veh_rows.len());

    for (idx, vr) in veh_rows.into_iter().enumerate() {
        let vid: String = vr.get("id");
        let plate: String = vr.get("plate_no");
        let model: String = vr.get("model_name");
        let bcode: String = vr
            .get::<Option<String>, _>("branch_code")
            .unwrap_or_else(|| "HN".to_string());
        let maint_type: Option<String> = vr.get("active_maint_type");
        let maint_to: Option<String> = vr.get("active_maint_to");
        let maint_note: Option<String> = vr.get("active_maint_note");
        let has_mo = vr.get::<i64, _>("mo_cnt") > 0;
        let raw_lat: f64 = vr.get("gps_lat");
        let raw_lng: f64 = vr.get("gps_lng");
        let raw_spd: f64 = vr.get("gps_speed_kmh");
        let settled_km: f64 = vr.get("settled_gps_km");
        let limit_km: i64 = vr.get("contract_limit_km");

        let veh_today_trips: Vec<&BookingDto> = today_bookings
            .iter()
            .filter(|b| b.vehicle_id.as_deref() == Some(vid.as_str()) && !b.is_monthly_off)
            .collect();
        let veh_overdue_trip: Option<&BookingDto> = overdue_trips
            .iter()
            .find(|b| b.vehicle_id.as_deref() == Some(vid.as_str()));

        // Pick primary active trip for this vehicle (today's live operational schedule always wins over stale past rows:
        // ONBOARD > PICKUP > NEED_SUB > today's WAITING > today's DONE > past Overdue)
        let chosen_booking: Option<&BookingDto> = veh_today_trips
            .iter()
            .copied()
            .find(|b| b.trip_step.eq_ignore_ascii_case("ONBOARD"))
            .or_else(|| {
                veh_today_trips
                    .iter()
                    .copied()
                    .find(|b| b.trip_step.eq_ignore_ascii_case("PICKUP"))
            })
            .or_else(|| {
                veh_today_trips
                    .iter()
                    .copied()
                    .find(|b| b.status.eq_ignore_ascii_case("NEED_SUB"))
            })
            .or_else(|| {
                veh_today_trips
                    .iter()
                    .copied()
                    .find(|b| b.trip_step.eq_ignore_ascii_case("WAITING"))
            })
            .or_else(|| veh_today_trips.first().copied())
            .or(veh_overdue_trip);

        let today_booking_km: f64 = veh_today_trips.iter().map(|b| b.gps_service_km).sum();
        let effective_today_km = settled_km.max(today_booking_km);

        // Deterministic circular spread offset around depots so parked fleet markers don't overlap 100%
        let angle = (idx as f64) * 2.39996;
        let radius = 0.0045 + ((idx % 5) as f64) * 0.0022;
        let jitter_lat = angle.sin() * radius;
        let jitter_lng = angle.cos() * radius;
        let has_custom_telemetry =
            (raw_lat - 21.0285).abs() > 0.0008 || (raw_lng - 105.8542).abs() > 0.0008;

        let (fleet_state, lat, lng, speed_kmh, loc_vi, loc_ja, loc_en, active_dto) =
            if maint_type.is_some() {
                let hub = branch_depot_hub(&bcode);
                (
                    "maintenance".to_string(),
                    hub.0 + jitter_lat * 0.6,
                    hub.1 + jitter_lng * 0.6,
                    0.0,
                    format!("Xưởng kỹ thuật · {}", hub.2),
                    format!("整備工場 · {}", hub.3),
                    format!("Service Workshop · {}", hub.4),
                    None,
                )
            } else if let Some(bk) = chosen_booking {
                let (pickup, dropoff, poly) =
                    resolve_route_endpoints_and_corridor(&bk.route_vi, &bk.branch);
                let step_up = bk.trip_step.to_uppercase();
                let st_up = bk.status.to_uppercase();

                let (state_code, pos, spd, l_vi, l_ja, l_en) = if bk.is_overdue {
                    let frac = if step_up == "ONBOARD" { 0.68 } else { 0.05 };
                    let p = interpolate_polyline(&poly, frac);
                    (
                        "overdue",
                        p,
                        0.0,
                        format!("⏰ Treo ca quá hạn ({}) · {}", bk.end_date, bk.route_vi),
                        format!("⏰ 未完了超過（{}）· {}", bk.end_date, bk.route_ja),
                        format!("⏰ Overdue Unclosed ({}) · {}", bk.end_date, bk.route_en),
                    )
                } else if st_up == "NEED_SUB" {
                    (
                        "need_sub",
                        (pickup.0 + jitter_lat * 0.3, pickup.1 + jitter_lng * 0.3),
                        0.0,
                        format!("Chờ gán xe thay thế (BU) · {}", bk.route_vi),
                        format!("代替車両手配待ち · {}", bk.route_ja),
                        format!("Awaiting Substitute (BU) · {}", bk.route_en),
                    )
                } else if step_up == "ONBOARD" {
                    let frac = 0.42 + ((idx % 4) as f64) * 0.11;
                    let p = if has_custom_telemetry && raw_spd > 0.0 {
                        (raw_lat, raw_lng)
                    } else {
                        interpolate_polyline(&poly, frac)
                    };
                    let s = if raw_spd > 1.0 {
                        raw_spd
                    } else {
                        42.0 + ((idx % 5) as f64) * 4.5
                    };
                    (
                        "on_trip",
                        p,
                        s,
                        format!("🧑‍💼 Khách trên xe · {}", bk.route_vi),
                        format!("🧑‍💼 乗車中 · {}", bk.route_ja),
                        format!("🧑‍💼 Passenger Onboard · {}", bk.route_en),
                    )
                } else if step_up == "PICKUP" {
                    let p = (pickup.0 - 0.0075 + jitter_lat * 0.2, pickup.1 - 0.0068 + jitter_lng * 0.2);
                    let s = if raw_spd > 1.0 { raw_spd } else { 28.0 + ((idx % 3) as f64) * 3.0 };
                    (
                        "pickup",
                        p,
                        s,
                        format!("🚗 Đang đi đón · {}", bk.passenger),
                        format!("🚗 迎車中 · {}", bk.passenger),
                        format!("🚗 En Route to Pickup · {}", bk.passenger),
                    )
                } else if step_up == "DONE" {
                    (
                        "completed_today",
                        (dropoff.0 + jitter_lat * 0.25, dropoff.1 + jitter_lng * 0.25),
                        0.0,
                        format!("✅ Hoàn thành · {}", bk.route_vi),
                        format!("✅ 完了 · {}", bk.route_ja),
                        format!("✅ Completed · {}", bk.route_en),
                    )
                } else {
                    let prev_done_trip = veh_today_trips
                        .iter()
                        .copied()
                        .filter(|b| b.trip_step.eq_ignore_ascii_case("DONE"))
                        .max_by_key(|b| b.end_time.as_str());
                    let parked_pos = if let Some(prev_done) = prev_done_trip {
                        let (_, prev_dropoff, _) = resolve_route_endpoints_and_corridor(
                            &prev_done.route_vi,
                            &prev_done.branch,
                        );
                        (prev_dropoff.0 + jitter_lat * 0.2, prev_dropoff.1 + jitter_lng * 0.2)
                    } else {
                        (pickup.0 + jitter_lat * 0.25, pickup.1 + jitter_lng * 0.25)
                    };
                    (
                        "waiting",
                        parked_pos,
                        0.0,
                        format!("⏳ Chưa đón (giờ đón {}) · {}", bk.start_time, bk.route_vi),
                        format!("⏳ 未迎車（{} 迎車予定）· {}", bk.start_time, bk.route_ja),
                        format!("⏳ Not picked up (pickup {}) · {}", bk.start_time, bk.route_en),
                    )
                };

                let trip_dto = FleetActiveTripDto {
                    booking_id: bk.id.clone(),
                    booking_no: bk.booking_no.clone(),
                    passenger: bk.passenger.clone(),
                    customer_name: bk.customer_name.clone().unwrap_or_default(),
                    rental_type: bk.ui_type.clone(),
                    start_date: bk.start_date.clone(),
                    end_date: bk.end_date.clone(),
                    start_time: bk.start_time.clone(),
                    end_time: bk.end_time.clone(),
                    status: bk.status.clone(),
                    trip_step: bk.trip_step.clone(),
                    is_overdue: bk.is_overdue,
                    overdue_kind: bk.overdue_kind.clone(),
                    route_vi: bk.route_vi.clone(),
                    route_ja: bk.route_ja.clone(),
                    route_en: bk.route_en.clone(),
                    maps_url: bk.maps_url.clone(),
                    gps_service_km: bk.gps_service_km,
                    pickup_lat: pickup.0,
                    pickup_lng: pickup.1,
                    dropoff_lat: dropoff.0,
                    dropoff_lng: dropoff.1,
                    route_polyline: poly,
                };

                (
                    state_code.to_string(),
                    pos.0,
                    pos.1,
                    spd,
                    l_vi,
                    l_ja,
                    l_en,
                    Some(trip_dto),
                )
            } else if has_mo {
                let hub = branch_depot_hub(&bcode);
                (
                    "monthly_off".to_string(),
                    hub.0 + jitter_lat,
                    hub.1 + jitter_lng,
                    0.0,
                    format!("Khách nghỉ tháng (Sẵn sàng điều tạm) · {}", hub.2),
                    format!("月極運休（臨時配車可）· {}", hub.3),
                    format!("Monthly Off Pool (Ready) · {}", hub.4),
                    None,
                )
            } else {
                let hub = branch_depot_hub(&bcode);
                let pos = if has_custom_telemetry {
                    (raw_lat + jitter_lat * 0.25, raw_lng + jitter_lng * 0.25)
                } else {
                    (hub.0 + jitter_lat, hub.1 + jitter_lng)
                };
                (
                    "idle".to_string(),
                    pos.0,
                    pos.1,
                    0.0,
                    hub.2.to_string(),
                    hub.3.to_string(),
                    hub.4.to_string(),
                    None,
                )
            };

        let eff_drv_id = active_dto
            .as_ref()
            .and_then(|_| chosen_booking.and_then(|b| b.driver_id.clone()))
            .or_else(|| vr.get::<Option<String>, _>("paired_driver_id"));
        let eff_drv_name = chosen_booking
            .and_then(|b| b.driver_name.clone())
            .or_else(|| vr.get::<Option<String>, _>("paired_driver_name"));
        let eff_drv_phone = chosen_booking
            .and_then(|b| b.driver_phone.clone())
            .or_else(|| {
                crate::domain::crypto_vault::decrypt_opt_phone(
                    vr.get::<Option<String>, _>("paired_driver_phone"),
                )
            });
        let langs_raw: String = vr.get("paired_driver_langs");
        let langs: Vec<String> = langs_raw
            .split(',')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string)
            .collect();

        let gps_provider = crate::routes::vehicles::normalize_gps_provider(
            vr.try_get::<String, _>("gps_provider").ok().as_deref(),
        );
        let gps_device_id: String = vr
            .try_get::<String, _>("gps_device_id")
            .unwrap_or_default()
            .trim()
            .to_string();
        let last_gps_src_db: String = vr
            .try_get::<String, _>("last_gps_source")
            .unwrap_or_else(|_| "APP_GPS".to_string());
        let last_gps_at: String = vr.try_get::<String, _>("last_gps_at").unwrap_or_default();
        let gps_linkage_status = crate::routes::vehicles::compute_gps_linkage_status(
            &gps_provider,
            &gps_device_id,
            &last_gps_src_db,
        )
        .to_string();
        let seats_val: i64 = vr.get("seats");
        let raw_rp: String = vr.try_get::<String, _>("routing_profile").unwrap_or_default();
        let routing_profile = if raw_rp.trim().is_empty()
            || (raw_rp == "CAR_SUV_MPV" && (seats_val <= 5 || seats_val >= 12))
        {
            crate::routes::vehicles::suggested_routing_profile(seats_val, &model).to_string()
        } else {
            crate::routes::vehicles::normalize_routing_profile(Some(&raw_rp), seats_val, &model)
        };
        let allow_toll_highway = vr.try_get::<i64, _>("allow_toll_highway").unwrap_or(1) != 0;

        let gps_source = if gps_linkage_status == "OBD_LIVE" {
            "OBD_BLACKBOX".to_string()
        } else if has_custom_telemetry {
            "DEVICE_GPS".to_string()
        } else {
            "ROUTE_SCHEDULE_SYNC".to_string()
        };

        all_vehicles.push(FleetVehicleMapDto {
            vehicle_id: vid,
            plate_no: plate,
            model_name: model,
            seats: seats_val,
            min_license: vr.get("min_license"),
            color_vi: vr.get("color_vi"),
            color_ja: vr.get("color_ja"),
            color_en: vr.get("color_en"),
            branch: bcode,
            branch_name_vi: vr.get::<Option<String>, _>("branch_name_vi").unwrap_or_default(),
            branch_name_ja: vr.get::<Option<String>, _>("branch_name_ja").unwrap_or_default(),
            branch_name_en: vr.get::<Option<String>, _>("branch_name_en").unwrap_or_default(),
            current_odo_km: vr.get("current_odo_km"),
            idle_days: vr.get("idle_days"),
            fleet_state,
            gps_source,
            gps_provider,
            gps_device_id,
            gps_linkage_status,
            last_gps_at,
            routing_profile,
            allow_toll_highway,
            lat,
            lng,
            speed_kmh,
            location_vi: loc_vi,
            location_ja: loc_ja,
            location_en: loc_en,
            driver_id: eff_drv_id,
            driver_name: eff_drv_name,
            driver_phone: eff_drv_phone,
            driver_license: vr.get("paired_driver_license"),
            driver_langs: langs,
            driver_on_leave: vr.get::<i64, _>("drv_leave_cnt") > 0,
            maint_type: maint_type.as_deref().map(norm_maint_kind),
            maint_to_date: maint_to,
            maint_note,
            today_gps_km: effective_today_km,
            daily_limit_km: limit_km,
            today_trip_count: veh_today_trips.len() as i64,
            active_booking: active_dto,
        });
    }

    // 1. Apply search_kw first so chip summary counts always match the searched/branch-filtered dataset!
    let search_matched_vehicles: Vec<FleetVehicleMapDto> = all_vehicles
        .into_iter()
        .filter(|v| {
            if let Some(kw) = search_kw {
                let needle = kw.to_lowercase();
                let hay = format!(
                    "{} {} {} {} {} {} {}",
                    v.plate_no,
                    v.model_name,
                    v.branch,
                    v.driver_name.as_deref().unwrap_or(""),
                    v.location_vi,
                    v.active_booking
                        .as_ref()
                        .map(|b| b.booking_no.as_str())
                        .unwrap_or(""),
                    v.active_booking
                        .as_ref()
                        .map(|b| b.passenger.as_str())
                        .unwrap_or(""),
                )
                .to_lowercase();
                if !hay.contains(&needle) {
                    return false;
                }
            }
            true
        })
        .collect();

    for v in &search_matched_vehicles {
        summary.total_vehicles += 1;
        match v.fleet_state.as_str() {
            "on_trip" => summary.on_trip_count += 1,
            "pickup" => summary.pickup_count += 1,
            "waiting" => summary.waiting_count += 1,
            "completed_today" => summary.completed_today_count += 1,
            "overdue" => summary.overdue_count += 1,
            "need_sub" => summary.need_sub_count += 1,
            "monthly_off" => summary.monthly_off_count += 1,
            "maintenance" => summary.maintenance_count += 1,
            _ => summary.idle_count += 1,
        }
    }

    // 2. Apply status_filter chip selection
    let filtered_vehicles: Vec<FleetVehicleMapDto> = search_matched_vehicles
        .into_iter()
        .filter(|v| {
            if let Some(sf) = status_filter {
                let matched = match sf.to_lowercase().as_str() {
                    "moving" => matches!(v.fleet_state.as_str(), "on_trip" | "pickup"),
                    "on_trip" => v.fleet_state == "on_trip",
                    "pickup" => v.fleet_state == "pickup",
                    "waiting" => matches!(v.fleet_state.as_str(), "waiting" | "completed_today"),
                    "idle" => matches!(v.fleet_state.as_str(), "idle" | "monthly_off"),
                    "overdue" => matches!(v.fleet_state.as_str(), "overdue" | "need_sub"),
                    "maintenance" => v.fleet_state == "maintenance",
                    other => v.fleet_state == other,
                };
                if !matched {
                    return false;
                }
            }
            true
        })
        .collect();

    let map_engine_cfg = crate::routes::map_engine::load_public_client_config(&state.db)
        .await
        .ok();

    Ok(api_ok(serde_json::json!({
        "date": target_date,
        "kpi": kpi,
        "summary": summary,
        "map_engine": map_engine_cfg,
        "vehicles": filtered_vehicles,
        "overdue_trips": overdue_trips,
    })))
}

#[derive(Deserialize)]
pub struct ReportVehicleGpsReq {
    pub lat: f64,
    pub lng: f64,
    pub speed_kmh: Option<f64>,
}

/// Live GPS Telemetry push endpoint (`POST /api/v1/vehicles/{id}/gps`) for Driver App (R02) or Admin/Tracker (R01).
pub(super) async fn report_vehicle_gps(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(vehicle_id): Path<String>,
    Json(req): Json<ReportVehicleGpsReq>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    if auth.0.role != "R01" && auth.0.role != "R02" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }
    if auth.0.role == "R02" {
        let driver_id = auth.require_driver()?;
        ensure_driver_assigned_vehicle(&state.db, driver_id, &vehicle_id).await?;
    }
    if !(-90.0..=90.0).contains(&req.lat) || !(-180.0..=180.0).contains(&req.lng) {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    let spd = req.speed_kmh.unwrap_or(0.0).clamp(0.0, 180.0);
    let updated = crate::db::query(
        "UPDATE vehicles
         SET gps_lat = ?, gps_lng = ?, gps_speed_kmh = ?,
             last_gps_source = 'APP_GPS',
             last_gps_at = TO_CHAR(NOW() AT TIME ZONE 'Asia/Ho_Chi_Minh', 'YYYY-MM-DD HH24:MI:SS'),
             updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"')
         WHERE id = ?",
    )
    .bind(req.lat)
    .bind(req.lng)
    .bind(spd)
    .bind(&vehicle_id)
    .execute(&state.db)
    .await?;

    if updated.rows_affected() == 0 {
        return Err(ApiError::not_found("Vehicle not found"));
    }

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "vehicles".to_string(),
    });
    check_and_notify_gps_proximity(&state, &vehicle_id, req.lat, req.lng).await;

    Ok(api_ok(serde_json::json!({
        "vehicle_id": vehicle_id,
        "lat": req.lat,
        "lng": req.lng,
        "speed_kmh": spd,
        "gps_source": "DEVICE_GPS"
    })))
}

fn haversine_km(lat1: f64, lng1: f64, lat2: f64, lng2: f64) -> f64 {
    let r = 6371.0_f64;
    let d_lat = (lat2 - lat1).to_radians();
    let d_lng = (lng2 - lng1).to_radians();
    let a = (d_lat / 2.0).sin().powi(2)
        + lat1.to_radians().cos() * lat2.to_radians().cos() * (d_lng / 2.0).sin().powi(2);
    2.0 * r * a.sqrt().atan2((1.0 - a).max(0.0).sqrt())
}

/// Checks if a vehicle reporting live GPS is within 1.6 km of an active `WAITING` / `PICKUP` trip's pickup point,
/// and sends a one-time realtime proximity alert (`DRIVER_APPROACHING`) to both Customer & Driver.
pub(super) async fn check_and_notify_gps_proximity(state: &AppState, vehicle_id: &str, lat: f64, lng: f64) {
    let today_iso = state.today_iso();
    let Ok(rows) = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.customer_profile_id, b.requester_account_id,
                b.driver_id, b.route_vi, b.route_ja, b.route_en,
                COALESCE(br.code, 'HN') AS branch_code,
                COALESCE(v.plate_no, '') AS plate_no,
                COALESCE(da.full_name, 'Tài xế NORI') AS driver_name
         FROM bookings b
         LEFT JOIN branches br ON br.id = b.branch_id
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE b.vehicle_id = ?
           AND ? BETWEEN b.start_date AND b.end_date
           AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED')
           AND UPPER(b.trip_step) IN ('WAITING', 'PICKUP')",
    )
    .bind(vehicle_id)
    .bind(&today_iso)
    .fetch_all(&state.db)
    .await
    else {
        return;
    };

    for r in rows {
        let bid: String = r.get("id");
        let bno: String = r.get("booking_no");
        let passenger: String = r.get("passenger_name");
        let cprof: Option<String> = r.get("customer_profile_id");
        let req_acc: Option<String> = r.get("requester_account_id");
        let did: Option<String> = r.get("driver_id");
        let route_vi: String = r.get("route_vi");
        let route_ja: String = r.get("route_ja");
        let route_en: String = r.get("route_en");
        let bcode: String = r.get("branch_code");
        let plate: String = r.get("plate_no");
        let dname: String = r.get("driver_name");

        let (pickup, _, _) = resolve_route_endpoints_and_corridor(&route_vi, &bcode);
        let dist_km = haversine_km(lat, lng, pickup.0, pickup.1);
        if dist_km <= 1.6 {
            let eta_min = ((dist_km / 0.45).round() as i64).clamp(1, 5);
            let cus_dedup_id = format!("AN-GPS-NEAR-CUS-{}", bid);
            if cprof.is_some() || req_acc.is_some() {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: Some(&cus_dedup_id),
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "DRIVER_APPROACHING",
                        severity: "WARNING",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("📍 Xe sắp tới điểm đón (~{} phút · #{})", eta_min, bno),
                        title_ja: format!("📍 まもなく迎車地点に到着（約{}分・#{}）", eta_min, bno),
                        title_en: format!("📍 Vehicle arriving at pickup (~{} min · #{})", eta_min, bno),
                        body_vi: format!(
                            "Xe {} (Tài xế {}) còn cách điểm đón {:.1} km. Lộ trình: {}.",
                            plate, dname, dist_km, route_vi
                        ),
                        body_ja: format!(
                            "車両 {}（{}）は迎車地点まで残り {:.1} km です。行程: {}。",
                            plate, dname, dist_km, route_ja
                        ),
                        body_en: format!(
                            "Vehicle {} (Driver {}) is {:.1} km from pickup. Route: {}.",
                            plate, dname, dist_km, route_en
                        ),
                    },
                )
                .await;
            }

            if let Some(ref drv_id) = did {
                let drv_dedup_id = format!("AN-GPS-NEAR-DRV-{}", bid);
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: Some(&drv_dedup_id),
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: "DRIVER_APPROACHING",
                        severity: "INFO",
                        booking_id: Some(&bid),
                        booking_no: &bno,
                        title_vi: format!("📍 Sắp đến điểm đón khách ({:.1} km · #{})", dist_km, bno),
                        title_ja: format!("📍 迎車地点まで残り {:.1} km（#{}）", dist_km, bno),
                        title_en: format!("📍 Approaching passenger pickup ({:.1} km · #{})", dist_km, bno),
                        body_vi: format!("Khách: {} · Chuẩn bị dừng đón an toàn ({})", passenger, route_vi),
                        body_ja: format!("乗客: {} · 安全に停車して迎車準備をお願いします（{}）", passenger, route_ja),
                        body_en: format!("Passenger: {} · Prepare for safe pickup ({})", passenger, route_en),
                    },
                )
                .await;
            }
        }
    }
}

/// Emits trilingual realtime `AppNotification` records to Customer App and/or Driver App
/// for dispatch creation, assignment, route/time updates, approaching pickup, onboard, completion, and cancellation.
pub(super) async fn notify_booking_lifecycle_event(
    state: &AppState,
    booking_id: &str,
    event_kind: &str,
    removed_prev_driver_id: Option<&str>,
    also_notify_driver_on_complete: bool,
) {
    let Ok(Some(r)) = crate::db::query(
        "SELECT b.id, b.booking_no, b.passenger_name, b.customer_profile_id, b.requester_account_id,
                b.driver_id, b.vehicle_id, b.start_date, b.end_date, b.start_time, b.end_time,
                b.status, b.route_vi, b.route_ja, b.route_en, b.gps_service_km,
                COALESCE(v.plate_no, 'Chờ gán xe') AS plate_no,
                COALESCE(da.full_name, 'Chờ phân công') AS driver_name,
                COALESCE(da.phone, '') AS driver_phone
         FROM bookings b
         LEFT JOIN vehicles v ON v.id = b.vehicle_id
         LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE b.id = ?",
    )
    .bind(booking_id)
    .fetch_optional(&state.db)
    .await
    else {
        return;
    };

    let bno: String = r.get("booking_no");
    let passenger: String = r.get("passenger_name");
    let cprof: Option<String> = r.get("customer_profile_id");
    let req_acc: Option<String> = r.get("requester_account_id");
    let did: Option<String> = r.get("driver_id");
    let sdate: String = r.get("start_date");
    let st: String = r.get("start_time");
    let et: String = r.get("end_time");
    let route_vi: String = r.get("route_vi");
    let route_ja: String = r.get("route_ja");
    let route_en: String = r.get("route_en");
    let gps_km: f64 = r.get("gps_service_km");
    let plate: String = r.get("plate_no");
    let dname: String = r.get("driver_name");
    let dphone = crate::domain::crypto_vault::decrypt_phone(&r.get::<String, _>("driver_phone"));

    if let Some(prev_drv) = removed_prev_driver_id {
        crate::routes::notifications::push_app_notification(
            state,
            crate::routes::notifications::NewAppNotifParams {
                custom_id: None,
                target_role: "DRIVER",
                target_account_id: None,
                target_customer_profile_id: None,
                target_driver_id: Some(prev_drv),
                notif_kind: "TRIP_CANCELLED",
                severity: "WARNING",
                booking_id: Some(booking_id),
                booking_no: &bno,
                title_vi: format!("🔄 Điều chuyển ca chạy #{}", bno),
                title_ja: format!("🔄 配車担当変更 #{}", bno),
                title_en: format!("🔄 Shift reassigned #{}", bno),
                body_vi: format!("Chuyến {} ({} {}–{}) đã được điều phối sang tài xế khác.", passenger, sdate, st, et),
                body_ja: format!("{}様（{} {}–{}）の運行は別ドライバーへ変更されました。", passenger, sdate, st, et),
                body_en: format!("Trip for {} ({} {}–{}) has been reassigned to another driver.", passenger, sdate, st, et),
            },
        )
        .await;
    }

    let has_customer_target = cprof.is_some() || req_acc.is_some();

    match event_kind {
        "NEW_TRIP" | "SUB_ASSIGNED" => {
            let is_bu = event_kind == "SUB_ASSIGNED";
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: event_kind,
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: if is_bu {
                            format!("🔄 Đã bố trí xe thay thế BU (#{})", bno)
                        } else {
                            format!("🚗 Chuyến xe mới được điều phối (#{})", bno)
                        },
                        title_ja: if is_bu {
                            format!("🔄 代替車両（BU）手配完了（#{}）", bno)
                        } else {
                            format!("🚗 新規配車が確定しました（#{}）", bno)
                        },
                        title_en: if is_bu {
                            format!("🔄 Substitute vehicle (BU) assigned (#{})", bno)
                        } else {
                            format!("🚗 New trip dispatched (#{})", bno)
                        },
                        body_vi: format!(
                            "{} · {} ({}–{}) · {} | Xe {} · TX {}",
                            passenger, sdate, st, et, route_vi, plate, dname
                        ),
                        body_ja: format!(
                            "{} · {} ({}–{}) · {} | 車両 {} · {}",
                            passenger, sdate, st, et, route_ja, plate, dname
                        ),
                        body_en: format!(
                            "{} · {} ({}–{}) · {} | Car {} · Driver {}",
                            passenger, sdate, st, et, route_en, plate, dname
                        ),
                    },
                )
                .await;
            }
            if let Some(ref drv_id) = did {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: event_kind,
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🆕 Chuyến chạy mới được phân công (#{})", bno),
                        title_ja: format!("🆕 新しい運行シフトが割り当てられました（#{}）", bno),
                        title_en: format!("🆕 New driving shift assigned (#{})", bno),
                        body_vi: format!(
                            "Khách: {} · {} ({}–{}) · Xe {} · Lộ trình: {}",
                            passenger, sdate, st, et, plate, route_vi
                        ),
                        body_ja: format!(
                            "乗客: {} · {} ({}–{}) · 車両 {} · 行程: {}",
                            passenger, sdate, st, et, plate, route_ja
                        ),
                        body_en: format!(
                            "Passenger: {} · {} ({}–{}) · Car {} · Route: {}",
                            passenger, sdate, st, et, plate, route_en
                        ),
                    },
                )
                .await;
            }
        }
        "TRIP_UPDATED" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "TRIP_UPDATED",
                        severity: "INFO",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🔔 Cập nhật lịch trình chuyến #{}", bno),
                        title_ja: format!("🔔 配車スケジュール更新 #{}", bno),
                        title_en: format!("🔔 Trip schedule updated #{}", bno),
                        body_vi: format!(
                            "{} · {} ({}–{}) · {} | Xe {} · TX {}",
                            passenger, sdate, st, et, route_vi, plate, dname
                        ),
                        body_ja: format!(
                            "{} · {} ({}–{}) · {} | 車両 {} · {}",
                            passenger, sdate, st, et, route_ja, plate, dname
                        ),
                        body_en: format!(
                            "{} · {} ({}–{}) · {} | Car {} · Driver {}",
                            passenger, sdate, st, et, route_en, plate, dname
                        ),
                    },
                )
                .await;
            }
            if let Some(ref drv_id) = did {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: "TRIP_UPDATED",
                        severity: "INFO",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🔔 Cập nhật thông tin ca chạy #{}", bno),
                        title_ja: format!("🔔 運行シフト情報更新 #{}", bno),
                        title_en: format!("🔔 Shift details updated #{}", bno),
                        body_vi: format!("Khách: {} · {} ({}–{}) · {}", passenger, sdate, st, et, route_vi),
                        body_ja: format!("乗客: {} · {} ({}–{}) · {}", passenger, sdate, st, et, route_ja),
                        body_en: format!("Passenger: {} · {} ({}–{}) · {}", passenger, sdate, st, et, route_en),
                    },
                )
                .await;
            }
        }
        "DRIVER_APPROACHING" => {
            if has_customer_target {
                let phone_part = if dphone.is_empty() {
                    String::new()
                } else {
                    format!(" · {}", dphone)
                };
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "DRIVER_APPROACHING",
                        severity: "WARNING",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("📍 Tài xế đang tới điểm đón (#{})", bno),
                        title_ja: format!("📍 ドライバーが迎車地点へ向かっています（#{}）", bno),
                        title_en: format!("📍 Driver is heading to pickup (#{})", bno),
                        body_vi: format!(
                            "Tài xế {} (Xe {}{}) đang di chuyển tới đón bạn · {}.",
                            dname, plate, phone_part, route_vi
                        ),
                        body_ja: format!(
                            "ドライバー {}（車両 {}{}）が迎車地点へ移動中です · {}。",
                            dname, plate, phone_part, route_ja
                        ),
                        body_en: format!(
                            "Driver {} (Vehicle {}{}) is on the way to pick you up · {}.",
                            dname, plate, phone_part, route_en
                        ),
                    },
                )
                .await;
            }
        }
        "PASSENGER_ONBOARD" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "PASSENGER_ONBOARD",
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("🟢 Khách đã lên xe — Bắt đầu hành trình (#{})", bno),
                        title_ja: format!("🟢 ご乗車確認 — 運行開始（#{}）", bno),
                        title_en: format!("🟢 Passenger onboard — Trip started (#{})", bno),
                        body_vi: format!("Xe {} ({}) đang phục vụ lộ trình {}.", plate, dname, route_vi),
                        body_ja: format!("車両 {}（{}）にて {} を運行中です。", plate, dname, route_ja),
                        body_en: format!("Vehicle {} ({}) is en route: {}.", plate, dname, route_en),
                    },
                )
                .await;
            }
        }
        "TRIP_COMPLETED" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "TRIP_COMPLETED",
                        severity: "SUCCESS",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("✅ Hoàn thành chuyến xe #{}", bno),
                        title_ja: format!("✅ 運行完了のお知らせ #{}", bno),
                        title_en: format!("✅ Trip completed #{}", bno),
                        body_vi: format!("Chuyến {} ({}) đã hoàn thành · Quãng đường GPS: {:.1} km.", bno, route_vi, gps_km),
                        body_ja: format!("運行 {}（{}）が完了しました · 走行距離: {:.1} km。", bno, route_ja, gps_km),
                        body_en: format!("Trip {} ({}) completed · GPS distance: {:.1} km.", bno, route_en, gps_km),
                    },
                )
                .await;
            }
            if also_notify_driver_on_complete {
                if let Some(ref drv_id) = did {
                    crate::routes::notifications::push_app_notification(
                        state,
                        crate::routes::notifications::NewAppNotifParams {
                            custom_id: None,
                            target_role: "DRIVER",
                            target_account_id: None,
                            target_customer_profile_id: None,
                            target_driver_id: Some(drv_id),
                            notif_kind: "TRIP_COMPLETED",
                            severity: "SUCCESS",
                            booking_id: Some(booking_id),
                            booking_no: &bno,
                            title_vi: format!("✅ Admin đã chốt hoàn thành ca #{}", bno),
                            title_ja: format!("✅ 管理者が運行完了を確定しました #{}", bno),
                            title_en: format!("✅ Admin finalized shift completion #{}", bno),
                            body_vi: format!("{} · {} · {:.1} km đã được đối soát.", passenger, route_vi, gps_km),
                            body_ja: format!("{} · {} · {:.1} km が精算記録されました。", passenger, route_ja, gps_km),
                            body_en: format!("{} · {} · {:.1} km settled.", passenger, route_en, gps_km),
                        },
                    )
                    .await;
                }
            }
        }
        "TRIP_CANCELLED" => {
            if has_customer_target {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "CUSTOMER",
                        target_account_id: req_acc.as_deref(),
                        target_customer_profile_id: cprof.as_deref(),
                        target_driver_id: None,
                        notif_kind: "TRIP_CANCELLED",
                        severity: "ERROR",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("❌ Chuyến xe #{} đã bị hủy", bno),
                        title_ja: format!("❌ 配車キャンセルのお知らせ（#{}）", bno),
                        title_en: format!("❌ Trip #{} has been cancelled", bno),
                        body_vi: format!("Chuyến {} ngày {} ({}–{}) tuyến {} đã bị hủy.", passenger, sdate, st, et, route_vi),
                        body_ja: format!("{}様 {}（{}–{}）{} の配車はキャンセルされました。", passenger, sdate, st, et, route_ja),
                        body_en: format!("Trip for {} on {} ({}–{}) · {} was cancelled.", passenger, sdate, st, et, route_en),
                    },
                )
                .await;
            }
            if let Some(ref drv_id) = did {
                crate::routes::notifications::push_app_notification(
                    state,
                    crate::routes::notifications::NewAppNotifParams {
                        custom_id: None,
                        target_role: "DRIVER",
                        target_account_id: None,
                        target_customer_profile_id: None,
                        target_driver_id: Some(drv_id),
                        notif_kind: "TRIP_CANCELLED",
                        severity: "ERROR",
                        booking_id: Some(booking_id),
                        booking_no: &bno,
                        title_vi: format!("❌ Hủy ca chạy #{}", bno),
                        title_ja: format!("❌ 運行シフトキャンセル（#{}）", bno),
                        title_en: format!("❌ Shift #{} cancelled", bno),
                        body_vi: format!("Điều phối đã hủy chuyến đón {} ngày {} ({}–{}) · {}.", passenger, sdate, st, et, route_vi),
                        body_ja: format!("{}様 {}（{}–{}）{} の運行はキャンセルされました。", passenger, sdate, st, et, route_ja),
                        body_en: format!("Dispatch cancelled shift for {} on {} ({}–{}) · {}.", passenger, sdate, st, et, route_en),
                    },
                )
                .await;
            }
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::super::mobile_driver::is_valid_driver_step_transition;
    use super::*;

    #[test]
    fn multi_stop_route_parser_splits_stops_and_strips_purpose_notes_only() {
        let stops = split_multi_stop_route(
            "Lotte Center -> KCN Yên Phong (Bắc Ninh) - 18 Tam Trinh → KCNC Hòa Lạc Hi-Tech (Họp đối tác)",
        );
        assert_eq!(
            stops,
            vec![
                "Lotte Center",
                "KCN Yên Phong (Bắc Ninh)",
                "18 Tam Trinh",
                "KCNC Hòa Lạc Hi-Tech",
            ]
        );
    }

    #[test]
    fn auto_generates_multi_stop_google_maps_directions_url_when_missing() {
        let preserved = resolve_or_generate_multi_stop_maps_url(
            Some("https://maps.google.com/?q=Custom"),
            "Lotte -> KCN Thăng Long",
        );
        assert_eq!(preserved, "https://maps.google.com/?q=Custom");

        let generated = resolve_or_generate_multi_stop_maps_url(
            None,
            "Lotte Center → 18 Tam Trinh, Hoàng Mai → Keangnam → KCN Thăng Long (Họp khách)",
        );
        assert!(generated.starts_with("https://www.google.com/maps/dir/?api=1&origin=21.03210,105.81260"));
        assert!(generated.contains("&destination=21.11860,105.78120"));
        assert!(generated.contains("&waypoints="));
        assert!(generated.contains("18+Tam+Trinh"));
        assert!(generated.contains("21.01680,105.78380"));
    }

    #[test]
    fn driver_trip_step_allows_pickup_pause_to_waiting_only_before_onboard() {
        assert!(is_valid_driver_step_transition("WAITING", "PICKUP", 0));
        assert!(is_valid_driver_step_transition("PICKUP", "ONBOARD", 0));
        assert!(is_valid_driver_step_transition("ONBOARD", "DONE", 45200));

        // Driver may revert PICKUP -> WAITING ("Nghỉ chờ") before passenger boards (`odo_start_km == 0`)
        assert!(is_valid_driver_step_transition("PICKUP", "WAITING", 0));
        // Blocked once passenger ODO is recorded or once ONBOARD / DONE
        assert!(!is_valid_driver_step_transition("PICKUP", "WAITING", 45200));
        assert!(!is_valid_driver_step_transition("ONBOARD", "PICKUP", 45200));
        assert!(!is_valid_driver_step_transition("ONBOARD", "WAITING", 45200));
        assert!(!is_valid_driver_step_transition("DONE", "ONBOARD", 45240));
        assert!(!is_valid_driver_step_transition("WAITING", "ONBOARD", 0));
    }
}
