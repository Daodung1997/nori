use std::time::Duration;

use axum::{
    extract::{DefaultBodyLimit, State},
    routing::post,
    Json, Router,
};
use base64::{engine::general_purpose::STANDARD as BASE64_STD, Engine as _};
use serde::{Deserialize, Serialize};

use crate::{
    auth_guard::AuthUser,
    error::{api_ok, ApiError, SuccessEnvelope},
    routes::daily_report_ocr::{
        extract_json_object_slice, load_driver_daily_ocr_context, load_ocr_runtime_config,
        normalize_fee_vnd, normalize_hhmm_token, ocr_http_client, strip_data_url_prefix,
    },
    state::AppState,
};

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/driver/daily-working-report/voice-parse",
            post(voice_parse_daily_working_report),
        )
        .layer(DefaultBodyLimit::max(12 * 1024 * 1024))
}

#[derive(Debug, Clone, Deserialize)]
pub struct VoiceParseDailyReportReq {
    pub transcript: Option<String>,
    pub audio_base64: Option<String>,
    pub audio_mime_type: Option<String>,
    pub lang: Option<String>,
    pub vehicle_id: Option<String>,
    pub report_date: Option<String>,
    pub fallback_odo_km: Option<i64>,
    pub target_field: Option<String>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct VoiceParseDailyReportRes {
    pub engine_used: String,
    pub engine_label_vi: String,
    pub transcript: String,
    pub has_any_field: bool,
    pub single_field_value: Option<String>,
    pub from_place: Option<String>,
    pub to_place: Option<String>,
    pub start_time: Option<String>,
    pub end_time: Option<String>,
    pub odo_start_km: Option<i64>,
    pub odo_end_km: Option<i64>,
    pub parking_toll_fee_vnd: Option<i64>,
    pub acv_airport_fee_vnd: Option<i64>,
    pub vetc_ex_vat_vnd: Option<i64>,
    pub fuel_type: Option<String>,
    pub fuel_liters: Option<f64>,
    pub refuel_odo_km: Option<i64>,
    pub refuel_station: Option<String>,
    pub note: Option<String>,
    pub warnings_vi: Vec<String>,
}

impl VoiceParseDailyReportRes {
    pub fn recompute_has_any_field(&mut self) {
        self.has_any_field = self
            .single_field_value
            .as_deref()
            .is_some_and(|s| !s.trim().is_empty())
            || self.from_place.as_deref().is_some_and(|s| !s.trim().is_empty())
            || self.to_place.as_deref().is_some_and(|s| !s.trim().is_empty())
            || self.start_time.is_some()
            || self.end_time.is_some()
            || self.odo_start_km.is_some_and(|v| v > 0)
            || self.odo_end_km.is_some_and(|v| v > 0)
            || self.parking_toll_fee_vnd.is_some_and(|v| v > 0)
            || self.acv_airport_fee_vnd.is_some_and(|v| v > 0)
            || self.vetc_ex_vat_vnd.is_some_and(|v| v > 0)
            || self.fuel_type.is_some()
            || self.fuel_liters.is_some_and(|v| v > 0.0)
            || self.refuel_odo_km.is_some_and(|v| v > 0)
            || self
                .refuel_station
                .as_deref()
                .is_some_and(|s| !s.trim().is_empty());
    }
}

fn detect_audio_mime(bytes: &[u8], hint: Option<&str>) -> &'static str {
    if bytes.len() >= 4 && &bytes[0..4] == b"\x1A\x45\xDF\xA3" {
        return "audio/webm";
    }
    if bytes.len() >= 4 && &bytes[0..4] == b"OggS" {
        return "audio/ogg";
    }
    if bytes.len() >= 12 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WAVE" {
        return "audio/wav";
    }
    if bytes.len() >= 8 && &bytes[4..8] == b"ftyp" {
        return "audio/mp4";
    }
    if bytes.starts_with(b"ID3") || (bytes.len() >= 2 && bytes[0] == 0xFF && (bytes[1] & 0xE0) == 0xE0) {
        return "audio/mpeg";
    }
    if let Some(h) = hint {
        let low = h.to_lowercase();
        if low.contains("mp4") || low.contains("m4a") || low.contains("aac") {
            return "audio/mp4";
        }
        if low.contains("ogg") || low.contains("opus") {
            return "audio/ogg";
        }
        if low.contains("wav") {
            return "audio/wav";
        }
        if low.contains("mp3") || low.contains("mpeg") {
            return "audio/mpeg";
        }
    }
    "audio/webm"
}

#[derive(Debug, Default, Deserialize)]
struct GeminiVoiceJson {
    #[serde(default)]
    transcript: String,
    single_field_value: Option<String>,
    from_place: Option<String>,
    to_place: Option<String>,
    start_time: Option<String>,
    end_time: Option<String>,
    odo_start_km: Option<i64>,
    odo_end_km: Option<i64>,
    parking_toll_fee_vnd: Option<i64>,
    acv_airport_fee_vnd: Option<i64>,
    vetc_ex_vat_vnd: Option<i64>,
    fuel_type: Option<String>,
    fuel_liters: Option<f64>,
    refuel_odo_km: Option<i64>,
    refuel_station: Option<String>,
    note: Option<String>,
}

fn build_voice_parse_prompt(target_field: &str, lang: &str, context_block: &str, hint_transcript: &str) -> String {
    let hint_line = if hint_transcript.trim().is_empty() {
        String::new()
    } else {
        format!(
            "\nBrowser preliminary STT draft (may contain homophone errors or dot-separated numbers like '45.200'): \"{}\"\n",
            hint_transcript.trim()
        )
    };
    format!(
        r#"You are an expert Vietnamese/Japanese/English automotive fleet voice assistant for NORI Partner drivers filling their "Daily Working Report / Báo cáo công việc hàng ngày".
Primary spoken language: {lang}. Target extraction mode: "{target_field}".
{context_block}{hint_line}
Understand natural, colloquial Vietnamese driver speech even without strict keywords:
- Route examples: "Từ Đào Tấn đến KCN Thăng Long", "Đón khách ở 96 Tô Ngọc Vân trả ở 23 Phan Chu Trinh", "Chạy Lotte lên sân bay Nội Bài T2", "Sân bay Nội Bài về khách sạn Pan Pacific".
- Time examples: "7 giờ rưỡi đến 11 giờ", "8 kém 15 đi 5 giờ chiều về" -> start_time="07:45", end_time="17:00".
- Odometer examples: "km đầu 45.200 km cuối 45.262", "đồng hồ bốn vạn rưỡi hai trăm lên bốn lăm nghìn hai sáu hai", "từ cây số 19930 đến 19943" -> odo_start_km=19930, odo_end_km=19943.
- Fee examples: "vé cầu phà ba chục / 30 nghìn / 30k" -> parking_toll_fee_vnd=30000; "sân bay 15 nghìn / acv 15k" -> acv_airport_fee_vnd=15000; "cao tốc / vetc 65 nghìn" -> vetc_ex_vat_vnd=65000.
- Fuel examples: "đổ 38 phẩy 5 lít xăng ở Petrolimex Cầu Giấy lúc km 45250" -> fuel_liters=38.5, fuel_type="GASOLINE", refuel_station="Petrolimex Cầu Giấy", refuel_odo_km=45250.
- If `target_field` is NOT "full_leg" (e.g. "place", "time_hm", "odometer_km", "currency_vnd", "liters_decimal", "free_text"), also output the exact normalized value for that single field in `single_field_value` (e.g. "07:45", "45200", "30000", "38.5", or clean place name).

Output STRICT JSON (no markdown fences):
{{
  "transcript": "clean verbatim transcript of what the driver said",
  "single_field_value": null,
  "from_place": null,
  "to_place": null,
  "start_time": null,
  "end_time": null,
  "odo_start_km": null,
  "odo_end_km": null,
  "parking_toll_fee_vnd": null,
  "acv_airport_fee_vnd": null,
  "vetc_ex_vat_vnd": null,
  "fuel_type": null,
  "fuel_liters": null,
  "refuel_odo_km": null,
  "refuel_station": null,
  "note": null
}}"#
    )
}

async fn try_gemini_voice_parse(
    api_key: &str,
    audio_payload: Option<(&str, &str)>,
    transcript_hint: &str,
    target_field: &str,
    lang: &str,
    context_block: &str,
) -> Result<VoiceParseDailyReportRes, String> {
    let client = ocr_http_client();
    let prompt = build_voice_parse_prompt(target_field, lang, context_block, transcript_hint);
    let models = ["gemini-2.5-flash", "gemini-2.5-flash-lite", "gemini-2.0-flash"];

    for (m_idx, model) in models.iter().enumerate() {
        let url = format!(
            "https://generativelanguage.googleapis.com/v1beta/models/{}:generateContent?key={}",
            model, api_key
        );

        let mut parts = vec![serde_json::json!({ "text": prompt })];
        if let Some((mime, b64)) = audio_payload {
            parts.push(serde_json::json!({
                "inline_data": {
                    "mime_type": mime,
                    "data": b64
                }
            }));
        }

        let body = serde_json::json!({
            "contents": [{ "parts": parts }],
            "generationConfig": {
                "temperature": 0.05,
                "responseMimeType": "application/json"
            }
        });

        let resp = match client.post(&url).json(&body).send().await {
            Ok(r) => r,
            Err(e) => {
                tracing::warn!("Gemini Voice ({}) request error: {}", model, e);
                continue;
            }
        };
        if !resp.status().is_success() {
            let status = resp.status();
            let err_txt = resp.text().await.unwrap_or_default();
            tracing::warn!("Gemini Voice ({}) HTTP {}: {}", model, status, err_txt);
            if (status.as_u16() == 429 || status.as_u16() == 503) && m_idx + 1 < models.len() {
                tokio::time::sleep(Duration::from_millis(750)).await;
            }
            continue;
        }
        let val: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
        let Some(raw_json) = val
            .pointer("/candidates/0/content/parts/0/text")
            .and_then(|v| v.as_str())
        else {
            continue;
        };
        let slice = extract_json_object_slice(raw_json);
        if let Ok(parsed) = serde_json::from_str::<GeminiVoiceJson>(slice) {
            let clean_opt = |opt: Option<String>| -> Option<String> {
                opt.map(|s| s.trim().to_string()).filter(|s| !s.is_empty())
            };
            let mut out = VoiceParseDailyReportRes {
                engine_used: if audio_payload.is_some() {
                    "GEMINI_AUDIO_AI".to_string()
                } else {
                    "GEMINI_NLP_AI".to_string()
                },
                engine_label_vi: if audio_payload.is_some() {
                    "AI Giọng nói (Gemini Audio trực tiếp)".to_string()
                } else {
                    "AI Ngôn ngữ tự nhiên (Gemini NLP)".to_string()
                },
                transcript: if parsed.transcript.trim().is_empty() {
                    transcript_hint.trim().to_string()
                } else {
                    parsed.transcript.trim().to_string()
                },
                has_any_field: false,
                single_field_value: clean_opt(parsed.single_field_value),
                from_place: clean_opt(parsed.from_place),
                to_place: clean_opt(parsed.to_place),
                start_time: clean_opt(parsed.start_time)
                    .map(|t| normalize_hhmm_token(&t, ""))
                    .filter(|s| !s.is_empty()),
                end_time: clean_opt(parsed.end_time)
                    .map(|t| normalize_hhmm_token(&t, ""))
                    .filter(|s| !s.is_empty()),
                odo_start_km: parsed.odo_start_km.filter(|v| *v > 0),
                odo_end_km: parsed.odo_end_km.filter(|v| *v > 0),
                parking_toll_fee_vnd: parsed
                    .parking_toll_fee_vnd
                    .map(normalize_fee_vnd)
                    .filter(|v| *v > 0),
                acv_airport_fee_vnd: parsed
                    .acv_airport_fee_vnd
                    .map(normalize_fee_vnd)
                    .filter(|v| *v > 0),
                vetc_ex_vat_vnd: parsed
                    .vetc_ex_vat_vnd
                    .map(normalize_fee_vnd)
                    .filter(|v| *v > 0),
                fuel_type: clean_opt(parsed.fuel_type).and_then(|f| {
                    let up = f.to_uppercase();
                    if up.contains("DIESEL") || up.contains("DẦU") {
                        Some("DIESEL".to_string())
                    } else if up.contains("GAS") || up.contains("XĂNG") {
                        Some("GASOLINE".to_string())
                    } else {
                        None
                    }
                }),
                fuel_liters: parsed.fuel_liters.filter(|v| *v > 0.0),
                refuel_odo_km: parsed.refuel_odo_km.filter(|v| *v > 0),
                refuel_station: clean_opt(parsed.refuel_station),
                note: clean_opt(parsed.note),
                warnings_vi: Vec::new(),
            };
            out.recompute_has_any_field();
            return Ok(out);
        }
    }
    Err("Gemini Voice failed".to_string())
}

/// Collapses Vietnamese dot-thousand grouped integers (`"45.200"` -> `"45200"`, `"1.250.000"` -> `"1250000"`)
/// without altering decimal fuel quantities (`"38,5"` or `"38.5"` where suffix is NOT 3 digits).
pub fn collapse_vietnamese_dot_thousands(input: &str) -> String {
    let chars: Vec<char> = input.chars().collect();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;
    while i < chars.len() {
        if (chars[i] == '.' || chars[i] == ',')
            && i > 0
            && chars[i - 1].is_ascii_digit()
            && i + 3 < chars.len()
            && chars[i + 1].is_ascii_digit()
            && chars[i + 2].is_ascii_digit()
            && chars[i + 3].is_ascii_digit()
            && (i + 4 == chars.len() || !chars[i + 4].is_ascii_digit())
        {
            i += 1;
            continue;
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

fn capitalize_first(s: &str) -> String {
    let trimmed = s.trim().trim_matches(|c: char| matches!(c, ',' | '.' | ';' | ':' | '-')).trim();
    let mut chars = trimmed.chars();
    match chars.next() {
        None => String::new(),
        Some(first) => first.to_uppercase().collect::<String>() + chars.as_str(),
    }
}

fn parse_vi_spoken_number_words(raw: &str) -> Option<i64> {
    let clean = collapse_vietnamese_dot_thousands(raw).to_lowercase();
    let digits_only: String = clean.chars().filter(|c| c.is_ascii_digit()).collect();
    if !digits_only.is_empty() {
        if let Ok(base) = digits_only.parse::<i64>() {
            if clean.contains("triệu") || clean.contains("trieu") {
                return Some(base * 1_000_000);
            }
            if clean.contains("vạn") || clean.contains("van") {
                let extra = if clean.contains("rưỡi") || clean.contains("ruoi") {
                    5_000
                } else {
                    0
                };
                return Some(base * 10_000 + extra);
            }
            if clean.contains("chục") || clean.contains("chuc") {
                return Some(base * 10_000);
            }
            if clean.contains("nghìn")
                || clean.contains("nghin")
                || clean.contains("ngàn")
                || clean.contains("ngan")
                || clean.ends_with('k')
                || clean.contains(" k ")
            {
                return Some(if base < 1000 { base * 1000 } else { base });
            }
            return Some(base);
        }
    }

    let word_val = |w: &str| -> Option<i64> {
        match w {
            "không" | "khong" | "linh" | "lẻ" | "le" => Some(0),
            "một" | "mot" | "mốt" => Some(1),
            "hai" => Some(2),
            "ba" => Some(3),
            "bốn" | "bon" | "tư" | "tu" => Some(4),
            "năm" | "nam" | "lăm" | "lam" | "nhăm" => Some(5),
            "sáu" | "sau" => Some(6),
            "bảy" | "bay" | "bẩy" => Some(7),
            "tám" | "tam" => Some(8),
            "chín" | "chin" => Some(9),
            _ => None,
        }
    };

    let mut total = 0_i64;
    let mut group = 0_i64;
    let mut cur = 0_i64;
    let mut saw = false;
    let mut last_mult = 1_i64;

    for tok in clean
        .replace([',', '.', ';', ':', '-', '(', ')'], " ")
        .split_whitespace()
    {
        if let Some(d) = word_val(tok) {
            cur = d;
            saw = true;
        } else if tok == "mười" || tok == "muoi" || tok == "mươi" {
            group += (if cur == 0 { 1 } else { cur }) * 10;
            cur = 0;
            last_mult = 10;
            saw = true;
        } else if tok == "chục" || tok == "chuc" {
            group += (if cur == 0 { 1 } else { cur }) * 10;
            cur = 0;
            last_mult = 10;
            saw = true;
        } else if tok == "trăm" || tok == "tram" {
            group += (if cur == 0 { 1 } else { cur }) * 100;
            cur = 0;
            last_mult = 100;
            saw = true;
        } else if tok == "vạn" || tok == "van" {
            group += cur;
            total += (if group == 0 { 1 } else { group }) * 10_000;
            group = 0;
            cur = 0;
            last_mult = 10_000;
            saw = true;
        } else if matches!(tok, "nghìn" | "nghin" | "ngàn" | "ngan") {
            group += cur;
            total += (if group == 0 { 1 } else { group }) * 1_000;
            group = 0;
            cur = 0;
            last_mult = 1_000;
            saw = true;
        } else if tok == "triệu" || tok == "trieu" {
            group += cur;
            total += (if group == 0 { 1 } else { group }) * 1_000_000;
            group = 0;
            cur = 0;
            last_mult = 1_000_000;
            saw = true;
        } else if tok == "rưỡi" || tok == "ruoi" {
            if last_mult >= 1_000 && group == 0 && cur == 0 {
                total += last_mult / 2;
            } else if cur > 0 {
                group += cur * 1_000 + 500;
                cur = 0;
            }
            saw = true;
        }
    }
    total += group + cur;
    if saw { Some(total) } else { None }
}

/// Deterministic Vietnamese natural-language fallback parser when offline or AI quota is exhausted.
pub fn parse_vietnamese_voice_transcript_deterministic(raw_speech: &str) -> VoiceParseDailyReportRes {
    let collapsed = collapse_vietnamese_dot_thousands(raw_speech.trim());
    let low = collapsed.to_lowercase();
    let mut res = VoiceParseDailyReportRes {
        engine_used: "RULE_NLP_PARSER".to_string(),
        engine_label_vi: "Bộ phân tích giọng nói tiếng Việt".to_string(),
        transcript: raw_speech.trim().to_string(),
        ..Default::default()
    };
    if collapsed.is_empty() {
        return res;
    }

    // 1. Extract spoken times (`7 giờ 30`, `8 giờ rưỡi`, `8 giờ kém 15`, `17h30`, `5 giờ chiều`)
    let mut times = Vec::new();
    let tokens: Vec<&str> = collapsed.split_whitespace().collect();
    let mut idx = 0;
    while idx < tokens.len() {
        let tok_clean = tokens[idx].trim_matches(|c: char| matches!(c, ',' | '.' | ';' | ')'));
        let tok_low = tok_clean.to_lowercase();

        // Direct `07:30` or `7h30`
        if (tok_low.contains(':') || (tok_low.contains('h') && tok_low.chars().next().is_some_and(|c| c.is_ascii_digit())))
            && !tok_low.starts_with("km")
        {
            let norm = normalize_hhmm_token(&tok_low, "");
            if !norm.is_empty() {
                let mut hh: u32 = norm[0..2].parse().unwrap_or(0);
                let mm: u32 = norm[3..5].parse().unwrap_or(0);
                let next_low = tokens.get(idx + 1).map(|s| s.to_lowercase()).unwrap_or_default();
                if (next_low.starts_with("chiều") || next_low.starts_with("tối") || next_low == "pm") && hh < 12 {
                    hh += 12;
                }
                times.push((idx, format!("{:02}:{:02}", hh, mm)));
                idx += 1;
                continue;
            }
        }

        // `<H> giờ [kém <M> | rưỡi | <M>] [chiều|tối]`
        if let Ok(mut hh) = tok_low.parse::<i32>() {
            let next_w = tokens
                .get(idx + 1)
                .map(|s| s.trim_matches(|c: char| !c.is_alphabetic()).to_lowercase())
                .unwrap_or_default();
            if (0..=23).contains(&hh) && (next_w == "giờ" || next_w == "gio") {
                let mut mm = 0_i32;
                let mut step = 2;
                let w2 = tokens
                    .get(idx + 2)
                    .map(|s| s.trim_matches(|c: char| matches!(c, ',' | '.' | ';')).to_lowercase())
                    .unwrap_or_default();
                if w2 == "rưỡi" || w2 == "ruoi" {
                    mm = 30;
                    step = 3;
                } else if w2 == "kém" || w2 == "kem" {
                    if let Some(w3) = tokens.get(idx + 3) {
                        if let Ok(k_min) = w3.trim_matches(|c: char| !c.is_ascii_digit()).parse::<i32>() {
                            let total_m = (hh * 60 - k_min).clamp(0, 23 * 60 + 59);
                            hh = total_m / 60;
                            mm = total_m % 60;
                            step = 4;
                        }
                    }
                } else if let Ok(parsed_m) = w2.parse::<i32>() {
                    if (0..=59).contains(&parsed_m) {
                        mm = parsed_m;
                        step = 3;
                    }
                }
                let pm_w = tokens
                    .get(idx + step)
                    .map(|s| s.trim_matches(|c: char| !c.is_alphabetic()).to_lowercase())
                    .unwrap_or_default();
                if (pm_w == "chiều" || pm_w == "chieu" || pm_w == "tối" || pm_w == "toi" || pm_w == "pm") && hh < 12 {
                    hh += 12;
                }
                times.push((idx, format!("{:02}:{:02}", hh.clamp(0, 23), mm.clamp(0, 59))));
                idx += step;
                continue;
            }
        }
        idx += 1;
    }
    if let Some((_, t1)) = times.first() {
        res.start_time = Some(t1.clone());
    }
    if let Some((_, t2)) = times.get(1) {
        res.end_time = Some(t2.clone());
    }

    // 2. Cut route prefix before the first time / km / odo / fee / fuel clause.
    // Avoid bare place words like "sân bay" or "cao tốc" so destinations such as
    // "Sân bay Nội Bài" / "Sân bay Tân Sơn Nhất" remain intact inside the route clause.
    let stop_markers = [
        "km đầu",
        "km cuối",
        "km lúc",
        "km từ",
        "công tơ",
        "đồng hồ",
        "cây số",
        "odo",
        "cầu phà",
        "vé cầu",
        "phí cầu",
        "đỗ xe",
        "gửi xe",
        "bến bãi",
        "vé sân bay",
        "phí sân bay",
        "acv",
        "vetc",
        "vé cao tốc",
        "phí cao tốc",
        "đổ ",
        "bơm ",
    ];
    let mut route_end_byte = collapsed.len();
    for marker in stop_markers {
        if let Some(pos) = low.find(marker) {
            if pos > 0 && pos < route_end_byte {
                route_end_byte = pos;
            }
        }
    }
    if let Some((first_time_tok_idx, _)) = times.first() {
        let prefix_by_time = tokens[..*first_time_tok_idx].join(" ");
        let trimmed_time_prefix = prefix_by_time
            .trim_end_matches(|c: char| c.is_whitespace() || c == ',')
            .trim_end_matches("lúc")
            .trim_end_matches("từ")
            .trim();
        if trimmed_time_prefix.len() < route_end_byte && !trimmed_time_prefix.is_empty() {
            route_end_byte = trimmed_time_prefix.len().min(collapsed.len());
        }
    }

    let route_clause = collapsed[..route_end_byte]
        .split([',', ';'])
        .next()
        .unwrap_or("")
        .trim();
    if !route_clause.is_empty() {
        let rc_low = route_clause.to_lowercase();
        let strip_start = [
            "xuất phát từ ",
            "bắt đầu từ ",
            "đón khách ở ",
            "đón khách tại ",
            "đón khách ",
            "đón ở ",
            "đón tại ",
            "đi từ ",
            "chạy từ ",
            "từ ",
            "chạy ",
        ];
        let mut body_offset = 0;
        for p in strip_start {
            if rc_low.starts_with(p) {
                body_offset = p.len();
                break;
            }
        }
        let route_body = &route_clause[body_offset..];
        let body_low = route_body.to_lowercase();
        let connectors = [
            " trả khách ở ",
            " trả khách tại ",
            " trả khách ",
            " trả ở ",
            " trả tại ",
            " trả ",
            " đi đến ",
            " đến ",
            " tới ",
            " về tới ",
            " về ",
            " lên ",
            " xuống ",
            " sang ",
            " qua ",
            " ra ",
            " đi ",
        ];
        for conn in connectors {
            if let Some(cpos) = body_low.find(conn) {
                let fp = capitalize_first(&route_body[..cpos]);
                let tp = capitalize_first(&route_body[cpos + conn.len()..]);
                if !fp.is_empty() && !tp.is_empty() {
                    res.from_place = Some(fp);
                    res.to_place = Some(tp);
                    break;
                }
            }
        }
    }

    // 3. Extract ODO Start / End (supports dot-collapsed 4..7 digit numbers AND spoken words after km đầu/cuối)
    let find_after_phrase = |phrases: &[&str]| -> Option<i64> {
        for ph in phrases {
            if let Some(pos) = low.find(ph) {
                let after = &low[pos + ph.len()..];
                let seg = after
                    .split([',', ';'])
                    .next()
                    .unwrap_or(after)
                    .trim_start_matches([':', '=', ' ']);
                let first_tok = seg.split_whitespace().next().unwrap_or("");
                let digits: String = first_tok.chars().filter(|c| c.is_ascii_digit()).collect();
                if digits.len() >= 3 {
                    if let Ok(v) = digits.parse::<i64>() {
                        return Some(v);
                    }
                }
                // Try spoken number words up to next keyword
                let word_slice = seg
                    .split("km ")
                    .next()
                    .unwrap_or(seg)
                    .split("cầu ")
                    .next()
                    .unwrap_or(seg)
                    .split("đến ")
                    .next()
                    .unwrap_or(seg);
                if let Some(v) = parse_vi_spoken_number_words(word_slice) {
                    if v >= 1000 {
                        return Some(v);
                    }
                }
            }
        }
        None
    };

    res.odo_start_km = find_after_phrase(&[
        "km bắt đầu",
        "km đầu",
        "công tơ mét đầu",
        "đồng hồ đầu",
        "odo đầu",
        "cây số đầu",
    ]);
    res.odo_end_km = find_after_phrase(&[
        "km kết thúc",
        "km cuối",
        "công tơ mét cuối",
        "đồng hồ cuối",
        "odo cuối",
        "cây số cuối",
    ]);
    res.refuel_odo_km = find_after_phrase(&["km lúc đổ", "km lúc mua", "km đổ"]);

    if res.odo_start_km.is_none() || res.odo_end_km.is_none() {
        let mut odo_candidates = Vec::new();
        for tok in collapsed.split(|c: char| !c.is_ascii_digit()) {
            if (4..=6).contains(&tok.len()) {
                if let Ok(v) = tok.parse::<i64>() {
                    if v >= 1000 && Some(v) != res.refuel_odo_km {
                        odo_candidates.push(v);
                    }
                }
            }
        }
        if odo_candidates.len() >= 2 && odo_candidates[1] >= odo_candidates[0] {
            if res.odo_start_km.is_none() {
                res.odo_start_km = Some(odo_candidates[0]);
            }
            if res.odo_end_km.is_none() {
                res.odo_end_km = Some(odo_candidates[1]);
            }
        }
    }

    // 4. Extract Fees (Parking/Bridge, ACV, VETC)
    // Search after `route_end_byte` whenever a route was matched so destinations like
    // "Sân bay Nội Bài" never collide with the "sân bay <fee>" keyword!
    let fee_scope_low = if res.from_place.is_some() || res.to_place.is_some() {
        &low[route_end_byte.min(low.len())..]
    } else {
        low.as_str()
    };
    let find_fee_after = |phrases: &[&str]| -> Option<i64> {
        for ph in phrases {
            for (pos, _) in fee_scope_low.match_indices(ph) {
                let after = &fee_scope_low[pos + ph.len()..];
                let clause = after.split([',', ';']).next().unwrap_or(after);
                let sub = clause
                    .split("vetc")
                    .next()
                    .unwrap_or(clause)
                    .split("sân bay")
                    .next()
                    .unwrap_or(clause)
                    .split("đổ ")
                    .next()
                    .unwrap_or(clause);
                if let Some(v) = parse_vi_spoken_number_words(sub) {
                    let norm = normalize_fee_vnd(v);
                    if norm > 0 {
                        return Some(norm);
                    }
                }
            }
        }
        None
    };

    res.parking_toll_fee_vnd =
        find_fee_after(&["cầu phà", "cầu đường", "vé cầu", "đỗ xe", "gửi xe", "bến bãi"]);
    res.acv_airport_fee_vnd = find_fee_after(&["vé sân bay", "phí sân bay", "sân bay", "acv"]);
    res.vetc_ex_vat_vnd = find_fee_after(&["vetc", "cao tốc", "thu phí tự động"]);

    // 5. Fuel Type & Liters
    for kw in ["đổ ", "bơm ", "mua "] {
        if let Some(pos) = low.find(kw) {
            let after = &collapsed[pos + kw.len()..];
            let after_low = after.to_lowercase();
            if after_low.contains("lít") || after_low.contains("lit") {
                let before_lit = after_low
                    .split("lít")
                    .next()
                    .unwrap_or("")
                    .split("lit")
                    .next()
                    .unwrap_or("")
                    .replace("phẩy", ".")
                    .replace("chấm", ".")
                    .replace(',', ".");
                let num_str: String = before_lit
                    .chars()
                    .filter(|c| c.is_ascii_digit() || *c == '.')
                    .collect();
                if let Ok(mut lv) = num_str.parse::<f64>() {
                    if before_lit.contains("rưỡi") {
                        lv += 0.5;
                    }
                    if lv > 0.0 {
                        res.fuel_liters = Some(lv);
                    }
                }
                if after_low.contains("dầu") || after_low.contains("diesel") {
                    res.fuel_type = Some("DIESEL".to_string());
                } else if after_low.contains("xăng") {
                    res.fuel_type = Some("GASOLINE".to_string());
                }
            }
        }
    }

    res.recompute_has_any_field();
    res
}

async fn voice_parse_daily_working_report(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<VoiceParseDailyReportReq>,
) -> Result<Json<SuccessEnvelope<VoiceParseDailyReportRes>>, ApiError> {
    if auth.0.role != "R01" && auth.0.role != "R02" {
        return Err(ApiError::forbidden("MSG-AUTH-E99"));
    }

    let transcript_hint = req.transcript.as_deref().unwrap_or("").trim();
    let target_field = req.target_field.as_deref().unwrap_or("full_leg").trim();
    let lang = req.lang.as_deref().unwrap_or("vi").trim();

    let mut decoded_audio: Option<(&'static str, String)> = None;
    if let Some(raw_audio) = req.audio_base64.as_deref() {
        let (b64_clean, inline_mime) = strip_data_url_prefix(raw_audio);
        if !b64_clean.is_empty() {
            let audio_bytes = BASE64_STD.decode(b64_clean).map_err(|_| {
                ApiError::bad_request_detail("MSG-COM-E01", "Invalid audio_base64 payload.")
            })?;
            if !audio_bytes.is_empty() && audio_bytes.len() <= 9 * 1024 * 1024 {
                let mime = detect_audio_mime(
                    &audio_bytes,
                    req.audio_mime_type.as_deref().or(inline_mime),
                );
                decoded_audio = Some((mime, b64_clean.to_string()));
            }
        }
    }

    if transcript_hint.is_empty() && decoded_audio.is_none() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Either transcript or audio_base64 is required.",
        ));
    }

    let cfg = load_ocr_runtime_config(&state).await;
    let driver_ctx = load_driver_daily_ocr_context(
        &state,
        &auth,
        req.vehicle_id.as_deref(),
        req.report_date.as_deref(),
        req.fallback_odo_km,
    )
    .await;
    let context_block = driver_ctx.format_prompt_context_block();

    // Tier 1: Multimodal Gemini Audio / Natural-Language Parser
    if let Some((ref gk, _)) = cfg.gemini_key {
        let audio_ref = decoded_audio.as_ref().map(|(m, b)| (*m, b.as_str()));
        if let Ok(ai_res) = try_gemini_voice_parse(
            gk,
            audio_ref,
            transcript_hint,
            target_field,
            lang,
            &context_block,
        )
        .await
        {
            if ai_res.has_any_field || !ai_res.transcript.is_empty() {
                return Ok(api_ok(ai_res));
            }
        }
    }

    // Tier 2: Upgraded deterministic Vietnamese NLP parser
    let fallback = parse_vietnamese_voice_transcript_deterministic(transcript_hint);
    Ok(api_ok(fallback))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn collapses_dot_thousands_and_parses_colloquial_vietnamese_driver_speech() {
        // Case 1: Google STT dot-separated ODOs ("45.200", "45.262") without commas
        let s1 = "Từ 96 Tô Ngọc Vân đến 23 Phan Chu Trinh 8 giờ kém 15 đến 9 giờ rưỡi km đầu 45.200 km cuối 45.262 vé cầu ba chục";
        let r1 = parse_vietnamese_voice_transcript_deterministic(s1);
        assert_eq!(r1.from_place.as_deref(), Some("96 Tô Ngọc Vân"));
        assert_eq!(r1.to_place.as_deref(), Some("23 Phan Chu Trinh"));
        assert_eq!(r1.start_time.as_deref(), Some("07:45"));
        assert_eq!(r1.end_time.as_deref(), Some("09:30"));
        assert_eq!(r1.odo_start_km, Some(45200));
        assert_eq!(r1.odo_end_km, Some(45262));
        assert_eq!(r1.parking_toll_fee_vnd, Some(30000));

        // Case 2: Natural phrasing without "Từ" ("Đón khách Đào Tấn trả sân bay Nội Bài") + "4 vạn rưỡi"
        let s2 = "Đón khách Đào Tấn trả sân bay Nội Bài 14h15 đến 5 giờ chiều từ cây số 19.930 đến 19.975 sân bay 15 nghìn vetc 65k";
        let r2 = parse_vietnamese_voice_transcript_deterministic(s2);
        assert_eq!(r2.from_place.as_deref(), Some("Đào Tấn"));
        assert_eq!(r2.to_place.as_deref(), Some("Sân bay Nội Bài"));
        assert_eq!(r2.start_time.as_deref(), Some("14:15"));
        assert_eq!(r2.end_time.as_deref(), Some("17:00"));
        assert_eq!(r2.odo_start_km, Some(19930));
        assert_eq!(r2.odo_end_km, Some(19975));
        assert_eq!(r2.acv_airport_fee_vnd, Some(15000));
        assert_eq!(r2.vetc_ex_vat_vnd, Some(65000));
    }
}
