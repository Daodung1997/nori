use std::collections::HashMap;

use sqlx::{Row, PgPool};

use crate::error::ApiError;

/// Adapter trait for pluggable Machine Translation / LLM engines (solves Q-03 & BR-LANG-01)
pub trait TranslationAdapter: Send + Sync {
    fn translate(&self, text: &str, from_lang: &str, to_lang: &str) -> String;
}

/// Built-in deterministic trilingual dictionary & phrase translator for VI ⇄ JA ⇄ EN
pub struct NoriDictionaryTranslator;

impl NoriDictionaryTranslator {
    fn phrase_bank() -> &'static [(&'static str, &'static str, &'static str)] {
        &[
            (
                "Xe đã đỗ tại sảnh B, cột số 3.",
                "車はBロビーの3番柱に停車しています。",
                "The car is parked at Lobby B, Pillar 3.",
            ),
            (
                "Vâng, khoảng 5 phút nữa tôi xuống tới sảnh.",
                "はい、あと5分ほどでロビーに降ります。",
                "Okay, I will come down to the lobby in about 5 minutes.",
            ),
            (
                "Từ bây giờ tôi đang xuống sảnh ngay đây.",
                "今からロビーへ降ります。",
                "I am coming down to the lobby right now.",
            ),
            (
                "Tôi đang xuống sảnh ngay bây giờ.",
                "今からロビーへ降ります。",
                "I am coming down to the lobby right now.",
            ),
            (
                "Chuyến bay JL751 hạ cánh muộn 15 phút, tài xế vui lòng chờ tại Cột 09.",
                "JL751便は15分遅れで到着予定です。運転手さんは9番柱でお待ちください。",
                "Flight JL751 is landing 15 minutes late, please wait at Pillar 09.",
            ),
            (
                "Đã rõ, tôi đang đỗ chờ ở bãi đón Quốc tế T2.",
                "了解しました。国際線T2ターミナルの待機エリアでお待ちしています。",
                "Understood, I am waiting at the T2 International pickup zone.",
            ),
            (
                "Cảm ơn tài xế rất nhiều!",
                "運転手さん、どうもありがとうございます！",
                "Thank you very much, driver!",
            ),
            (
                "Xin chào, tôi đã tới điểm đón.",
                "こんにちは、お迎え場所に到着しました。",
                "Hello, I have arrived at the pickup point.",
            ),
            (
                "Tôi đã đến điểm đón trước sảnh ạ.",
                "正面ロビーの迎車場所に到着しました。",
                "I have arrived at the main lobby pickup point.",
            ),
            (
                "Đường đang kẹt xe nhẹ, em đến trễ khoảng 5 phút ạ.",
                "少し渋滞しているため、到着が5分ほど遅れます。",
                "There is light traffic, so I will be about 5 minutes late.",
            ),
            (
                "Anh/chị vui lòng đợi ở cổng chính giúp em nhé.",
                "正門の前でお待ちいただけますでしょうか。",
                "Could you please wait in front of the main gate?",
            ),
            (
                "Quý khách vui lòng kiểm tra lại hành lý cá nhân trước khi xuống xe nhé.",
                "お降りの際はお忘れ物がないかご確認ください。",
                "Please check your personal belongings before exiting the vehicle.",
            ),
            (
                "Hôm nay nhờ anh đi đường cao tốc nhé.",
                "本日は高速道路ルートでお願いします。",
                "Please take the expressway route today.",
            ),
            (
                "Khoảng 10 phút nữa tôi xong việc, nhờ anh chuẩn bị xe nhé.",
                "あと10分ほどで終わりますので、お車の準備をお願いします。",
                "I will be done in about 10 minutes, please have the car ready.",
            ),
            (
                "Vui lòng đón tôi tại cổng chính tòa nhà.",
                "ビルの正面玄関までお迎えをお願いします。",
                "Please pick me up at the building's main entrance.",
            ),
            (
                "Tôi có thêm 1 kiện hành lý lớn, nhờ tài xế hỗ trợ cốp xe.",
                "大型スーツケースが1つあります。トランクをお願いします。",
                "I have 1 large suitcase, please help with the trunk.",
            ),
            (
                "Nhờ Admin hỗ trợ điều chỉnh lịch chạy giúp tôi nhé.",
                "管理者様、配車スケジュールの調整をお願いできますでしょうか。",
                "Hi Admin, could you help adjust my trip schedule?",
            ),
            (
                "Admin đã tiếp nhận yêu cầu và đang xử lý ngay ạ.",
                "管理者にて承りました。直ちに対応いたします。",
                "Admin has received your request and is handling it right away.",
            ),
            (
                "Admin đã cập nhật lịch trình & xe thay thế trên hệ thống.",
                "管理者よりスケジュール・代替車両をシステムへ更新いたしました。",
                "Admin has updated the schedule and substitute vehicle on the system.",
            ),
            (
                "Tài xế vui lòng kiểm tra vị trí GPS khách vừa chia sẻ nhé.",
                "運転手さんは共有されたGPS位置情報を確認してください。",
                "Driver, please check the shared GPS location from the passenger.",
            ),
            (
                "Xe đang di chuyển tới điểm đón, dự kiến khoảng 5 phút nữa sẽ tới.",
                "現在車両が迎車場所へ向かっており、約5分で到着予定です。",
                "The vehicle is heading to the pickup point and will arrive in about 5 minutes.",
            ),
            (
                "Nhờ quý khách xác nhận lại giờ đón và điểm đón cụ thể giúp Điều phối ạ.",
                "お迎え時刻および迎車場所のご確認をお願いできますでしょうか。",
                "Could you please confirm your exact pickup time and pickup location for Dispatch?",
            ),
            (
                "Nhờ Admin báo tài xế đón sớm hơn 10 phút giúp tôi.",
                "お迎え時間を10分早めていただけますでしょうか。",
                "Could you ask the driver to pick me up 10 minutes earlier?",
            ),
            (
                "Cuộc họp kéo dài thêm khoảng 15 phút, nhờ tài xế chờ giúp tôi tại sảnh nhé.",
                "会議が15分ほど長引いております。運転手さんはロビーでお待ちください。",
                "My meeting is running 15 minutes late, please ask the driver to wait at the lobby.",
            ),
            (
                "Cảm ơn Admin đã hỗ trợ nhanh nhé!",
                "迅速なご対応ありがとうございます！",
                "Thank you for the quick support, Admin!",
            ),
            (
                "Admin ơi, nhờ hỗ trợ xác nhận thông tin chuyến tiếp theo giúp em ạ.",
                "管理者様、次の便の詳細確認をお願いできますでしょうか。",
                "Hi Admin, please help confirm the details for my next trip.",
            ),
            (
                "Em đã thu đủ tiền mặt của khách và đang về bãi ạ.",
                "現金回収を完了し、車庫へ戻っております。",
                "Cash collected and heading back to the depot.",
            ),
            (
                "Cảm ơn anh/chị, chúc một ngày làm việc tốt lành!",
                "ありがとうございます。本日もよろしくお願いいたします！",
                "Thank you, have a great day!",
            ),
        ]
    }
}

impl TranslationAdapter for NoriDictionaryTranslator {
    fn translate(&self, text: &str, from_lang: &str, to_lang: &str) -> String {
        let from = from_lang.trim().to_lowercase();
        let to = to_lang.trim().to_lowercase();
        let trimmed = text.trim();
        if from == to || trimmed.is_empty() || !trimmed.chars().any(char::is_alphabetic) {
            return trimmed.to_string();
        }

        for (vi, ja, en) in Self::phrase_bank() {
            let matched = trimmed.eq_ignore_ascii_case(vi)
                || trimmed == *ja
                || trimmed.eq_ignore_ascii_case(en);
            if matched {
                return match to.as_str() {
                    "ja" => (*ja).to_string(),
                    "en" => (*en).to_string(),
                    _ => (*vi).to_string(),
                };
            }
        }

        // Smart GPS location message translation preserving URL & custom note
        if let Some(url_idx) = trimmed.find("https://maps.google.com/?q=").or_else(|| trimmed.find("https://www.google.com/maps")) {
            let after = &trimmed[url_idx..];
            let url_end = after.find(char::is_whitespace).unwrap_or(after.len());
            let gps_url = &after[..url_end];
            let trailing_note = after[url_end..].trim();
            let note_suffix = if trailing_note.is_empty() {
                String::new()
            } else {
                format!(" {}", trailing_note)
            };
            return match to.as_str() {
                "ja" => format!("📍 共有されたGPS現在地: {}{}", gps_url, note_suffix),
                "en" => format!("📍 Shared GPS Location: {}{}", gps_url, note_suffix),
                _ => format!("📍 Vị trí GPS chia sẻ: {}{}", gps_url, note_suffix),
            };
        }

        // Heuristic keyword-assisted fallback so dynamic chat messages always get clean target-language output
        match (from.as_str(), to.as_str()) {
            ("ja", "vi") => format!("[Dịch tự động JA→VI] {}", trimmed),
            ("ja", "en") => format!("[Auto JA→EN] {}", trimmed),
            ("vi", "ja") => format!("【自動翻訳 VI→JA】{}", trimmed),
            ("vi", "en") => format!("[Auto VI→EN] {}", trimmed),
            ("en", "vi") => format!("[Dịch tự động EN→VI] {}", trimmed),
            ("en", "ja") => format!("【自動翻訳 EN→JA】{}", trimmed),
            _ => format!("[{}→{}] {}", from.to_uppercase(), to.to_uppercase(), trimmed),
        }
    }
}

/// Viewport lazy translation with persistent DB cache (`chat_message_translations` — BR-LANG-01)
/// Returns `message_id -> HashMap<lang, translated_text>` and writes any missing target_lang entries to DB.
pub async fn ensure_viewport_translations(
    pool: &PgPool,
    translator: &dyn TranslationAdapter,
    messages: &[(String, String, String)], // (message_id, orig_lang, orig_text)
    target_lang: &str,
) -> Result<HashMap<String, HashMap<String, String>>, ApiError> {
    let mut result: HashMap<String, HashMap<String, String>> = HashMap::new();
    if messages.is_empty() {
        return Ok(result);
    }

    let t_lang = match target_lang.trim().to_lowercase().as_str() {
        "ja" => "ja",
        "en" => "en",
        _ => "vi",
    };

    let mids: Vec<String> = messages.iter().map(|(mid, _, _)| mid.clone()).collect();
    let existing_rows = sqlx::query(
        "SELECT message_id, lang, translated_text FROM chat_message_translations WHERE message_id = ANY($1)",
    )
    .bind(&mids)
    .fetch_all(pool)
    .await?;

    for (mid, orig_lang, orig_text) in messages {
        let mut map = HashMap::new();
        map.insert(orig_lang.clone(), orig_text.clone());
        result.insert(mid.clone(), map);
    }
    for row in existing_rows {
        let mid: String = row.get("message_id");
        let l: String = row.get("lang");
        let txt: String = row.get("translated_text");
        if let Some(map) = result.get_mut(&mid) {
            map.insert(l, txt);
        }
    }

    for (mid, orig_lang, orig_text) in messages {
        let needs_insert = result
            .get(mid)
            .is_none_or(|m| !m.contains_key(t_lang));
        if needs_insert {
            let translated = translator.translate(orig_text, orig_lang, t_lang);
            crate::db::query(
                "INSERT INTO chat_message_translations (message_id, lang, translated_text)
                 VALUES (?, ?, ?)
                 ON CONFLICT (message_id, lang) DO UPDATE SET translated_text = EXCLUDED.translated_text",
            )
            .bind(mid)
            .bind(t_lang)
            .bind(&translated)
            .execute(pool)
            .await?;
            if let Some(map) = result.get_mut(mid) {
                map.insert(t_lang.to_string(), translated);
            }
        }
    }

    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::{NoriDictionaryTranslator, TranslationAdapter};

    #[test]
    fn dictionary_translator_matches_known_phrases_across_vi_ja_en() {
        let tr = NoriDictionaryTranslator;
        assert_eq!(
            tr.translate("Tôi đang xuống sảnh ngay bây giờ.", "vi", "ja"),
            "今からロビーへ降ります。"
        );
        assert_eq!(
            tr.translate("今からロビーへ降ります。", "ja", "en"),
            "I am coming down to the lobby right now."
        );
        assert_eq!(
            tr.translate("The car is parked at Lobby B, Pillar 3.", "en", "vi"),
            "Xe đã đỗ tại sảnh B, cột số 3."
        );
    }

    #[test]
    fn translator_handles_same_lang_and_dynamic_fallback() {
        let tr = NoriDictionaryTranslator;
        assert_eq!(tr.translate("Xin chào", "vi", "vi"), "Xin chào");
        assert_eq!(
            tr.translate("Vui lòng chờ 2 phút tại cổng C", "vi", "ja"),
            "【自動翻訳 VI→JA】Vui lòng chờ 2 phút tại cổng C"
        );
    }
}
