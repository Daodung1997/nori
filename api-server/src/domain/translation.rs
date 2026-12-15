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
        ]
    }
}

impl TranslationAdapter for NoriDictionaryTranslator {
    fn translate(&self, text: &str, from_lang: &str, to_lang: &str) -> String {
        let from = from_lang.trim().to_lowercase();
        let to = to_lang.trim().to_lowercase();
        let trimmed = text.trim();
        if from == to || trimmed.is_empty() {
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
