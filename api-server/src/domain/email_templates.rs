use sqlx::PgPool;
use uuid::Uuid;

use crate::error::ApiError;

pub struct RenderedEmail {
    pub template_id: &'static str,
    pub lang: String,
    pub subject: String,
    pub body: String,
}

fn norm_lang(lang: &str) -> &'static str {
    match lang.trim().to_lowercase().as_str() {
        "ja" => "ja",
        "en" => "en",
        _ => "vi",
    }
}

/// Renders all 7 single-language email templates from Tab `06_EMAIL_TEMPLATES`
/// Rule: Strictly ONE language per dispatched email (no multi-language stacking).
pub fn render_single_lang_email(
    template_id: &'static str,
    lang: &str,
    vars: &[(&str, &str)],
) -> RenderedEmail {
    let l = norm_lang(lang);
    let get = |k: &str| -> String {
        vars.iter()
            .find(|(key, _)| *key == k)
            .map(|(_, v)| (*v).to_string())
            .unwrap_or_default()
    };

    let (subject, body) = match (template_id, l) {
        // 1. EML_AUTH_001 — OTP Reset / Change Password
        ("EML_AUTH_001", "ja") => (
            format!("[NORI] パスワード認証コード（OTP: {}）", get("otp_code")),
            format!(
                "{} 様\n\nNORIシステムのワンタイム認証コード（OTP）は以下の通りです：\nOTPコード：{}\n有効期限：{}分間（5回誤入力で無効になります）",
                get("full_name"),
                get("otp_code"),
                get("expire_minutes")
            ),
        ),
        ("EML_AUTH_001", "en") => (
            format!("[NORI] Password Verification Code (OTP: {})", get("otp_code")),
            format!(
                "Hello {},\n\nYour NORI one-time verification code (OTP) is: {}\nValid for {} minutes (automatically invalidated after 5 failed attempts).",
                get("full_name"),
                get("otp_code"),
                get("expire_minutes")
            ),
        ),
        ("EML_AUTH_001", _) => (
            format!("[NORI] Mã xác thực mật khẩu (OTP: {})", get("otp_code")),
            format!(
                "Xin chào {},\n\nMã xác thực OTP một lần trên hệ thống NORI của bạn là: {}\nHiệu lực trong {} phút (tự hủy sau 5 lần nhập sai liên tiếp).",
                get("full_name"),
                get("otp_code"),
                get("expire_minutes")
            ),
        ),

        // 2. EML_AUTH_002 — Welcome Individual Account (R05)
        ("EML_AUTH_002", "ja") => (
            "[NORI] アカウント登録完了のお知らせ".to_string(),
            format!(
                "{} 様\n\nNORI配車アプリの個人アカウント登録が完了しました。電話番号またはメールアドレス（{}）でログインいただけます。",
                get("full_name"),
                get("email")
            ),
        ),
        ("EML_AUTH_002", "en") => (
            "[NORI] Welcome — Account Registration Completed".to_string(),
            format!(
                "Hello {},\n\nYour NORI individual customer account ({}) is now active and ready to book trips.",
                get("full_name"),
                get("email")
            ),
        ),
        ("EML_AUTH_002", _) => (
            "[NORI] Chào mừng — Đăng ký tài khoản thành công".to_string(),
            format!(
                "Xin chào {},\n\nTài khoản khách hàng cá nhân NORI ({}) của bạn đã được kích hoạt thành công.",
                get("full_name"),
                get("email")
            ),
        ),

        // 3. EML_AUTH_003 — Admin Created Account Credentials (R01 / R02 / R03-R05)
        ("EML_AUTH_003", "ja") => (
            "[NORI] アカウント発行のお知らせ".to_string(),
            format!(
                "{} 様\n\n管理者よりNORIアカウントが発行されました。\nログインID/電話：{}\n初期パスワード：{}",
                get("full_name"),
                get("login_key"),
                get("temp_password")
            ),
        ),
        ("EML_AUTH_003", "en") => (
            "[NORI] Your Account Credentials Have Been Issued".to_string(),
            format!(
                "Hello {},\n\nAn administrator has created your NORI account.\nLogin Key: {}\nInitial Password: {}",
                get("full_name"),
                get("login_key"),
                get("temp_password")
            ),
        ),
        ("EML_AUTH_003", _) => (
            "[NORI] Thông báo cấp tài khoản hệ thống".to_string(),
            format!(
                "Xin chào {},\n\nQuản trị viên đã khởi tạo tài khoản NORI cho bạn.\nĐịnh danh đăng nhập: {}\nMật khẩu khởi tạo: {}",
                get("full_name"),
                get("login_key"),
                get("temp_password")
            ),
        ),

        // 4. EML_CORP_001 — Corporate Member Approval Result (R03 -> R04)
        ("EML_CORP_001", "ja") => (
            format!("[NORI] 企業メンバー申請結果：{}", get("decision")),
            format!(
                "{} 様\n\n企業（{}）への参加申請結果：{}\n備考：{}",
                get("full_name"),
                get("company_code"),
                get("decision"),
                get("note")
            ),
        ),
        ("EML_CORP_001", "en") => (
            format!("[NORI] Corporate Membership Result: {}", get("decision")),
            format!(
                "Hello {},\n\nYour request to join company {} has been: {}.\nNote: {}",
                get("full_name"),
                get("company_code"),
                get("decision"),
                get("note")
            ),
        ),
        ("EML_CORP_001", _) => (
            format!("[NORI] Kết quả phê duyệt thành viên doanh nghiệp: {}", get("decision")),
            format!(
                "Xin chào {},\n\nYêu cầu tham gia doanh nghiệp {} của bạn đã được xử lý: {}.\nGhi chú: {}",
                get("full_name"),
                get("company_code"),
                get("decision"),
                get("note")
            ),
        ),

        // 5. EML_CORP_002 — Corporate Booking Approval Result (R03 -> R04)
        ("EML_CORP_002", "ja") => (
            format!("[NORI] 配車申請（{}）承認結果：{}", get("booking_no"), get("decision")),
            format!(
                "{} 様\n\n予約番号 {}（{}）の社内審査結果：{}\n備考：{}",
                get("full_name"),
                get("booking_no"),
                get("start_date"),
                get("decision"),
                get("note")
            ),
        ),
        ("EML_CORP_002", "en") => (
            format!("[NORI] Booking Request ({}) Result: {}", get("booking_no"), get("decision")),
            format!(
                "Hello {},\n\nYour corporate booking request {} on {} was {}.\nNote: {}",
                get("full_name"),
                get("booking_no"),
                get("start_date"),
                get("decision"),
                get("note")
            ),
        ),
        ("EML_CORP_002", _) => (
            format!("[NORI] Kết quả duyệt yêu cầu đặt xe ({}): {}", get("booking_no"), get("decision")),
            format!(
                "Xin chào {},\n\nYêu cầu đặt xe {} ngày {} đã được Quản lý xử lý: {}.\nGhi chú: {}",
                get("full_name"),
                get("booking_no"),
                get("start_date"),
                get("decision"),
                get("note")
            ),
        ),

        // 6. EML_DISP_001 — Spot / Shared / Walk-in Dispatch Confirmation [M]
        ("EML_DISP_001", "ja") => (
            format!("[NORI] 配車確定のお知らせ（予約番号：{}）", get("booking_no")),
            format!(
                "{} 様\n\n配車が確定いたしました。\n予約番号：{}\n日時：{} {}\n車両：{}\n運転手：{}（{}）\nルート：{}",
                get("passenger_name"),
                get("booking_no"),
                get("start_date"),
                get("time_slot"),
                get("vehicle_info"),
                get("driver_name"),
                get("driver_phone"),
                get("route")
            ),
        ),
        ("EML_DISP_001", "en") => (
            format!("[NORI] Vehicle Dispatch Confirmed (Ref: {})", get("booking_no")),
            format!(
                "Dear {},\n\nYour vehicle dispatch is confirmed.\nBooking No: {}\nSchedule: {} {}\nVehicle: {}\nDriver: {} ({})\nRoute: {}",
                get("passenger_name"),
                get("booking_no"),
                get("start_date"),
                get("time_slot"),
                get("vehicle_info"),
                get("driver_name"),
                get("driver_phone"),
                get("route")
            ),
        ),
        ("EML_DISP_001", _) => (
            format!("[NORI] Xác nhận lịch xe điều phối (Mã: {})", get("booking_no")),
            format!(
                "Kính gửi {},\n\nLịch xe của Quý khách đã được xác nhận:\nMã chuyến: {}\nThời gian: {} {}\nXe phục vụ: {}\nTài xế: {} ({})\nLộ trình: {}",
                get("passenger_name"),
                get("booking_no"),
                get("start_date"),
                get("time_slot"),
                get("vehicle_info"),
                get("driver_name"),
                get("driver_phone"),
                get("route")
            ),
        ),

        // 7. EML_DISP_002 — Fixed Contract Substitute Vehicle/Driver (BU) Notice [M]
        ("EML_DISP_002", "ja") => (
            format!("[NORI] 代車・代務運転手（BU）手配のお知らせ（{}）", get("booking_no")),
            format!(
                "{} 様\n\n定期便（{} / {}）につきまして、本日は以下の代車・代務運転手（BU）にて運行いたします。\n代車：{}\n代務運転手：{}（{}）",
                get("passenger_name"),
                get("booking_no"),
                get("start_date"),
                get("vehicle_info"),
                get("driver_name"),
                get("driver_phone")
            ),
        ),
        ("EML_DISP_002", "en") => (
            format!("[NORI] Substitute Vehicle/Driver (BU) Notice ({})", get("booking_no")),
            format!(
                "Dear {},\n\nFor your scheduled trip ({} on {}), a substitute vehicle/driver (BU) has been arranged:\nVehicle: {}\nDriver: {} ({})",
                get("passenger_name"),
                get("booking_no"),
                get("start_date"),
                get("vehicle_info"),
                get("driver_name"),
                get("driver_phone")
            ),
        ),
        (_, _) => (
            format!("[NORI] Thông báo bố trí Xe / Tài xế thay thế BU ({})", get("booking_no")),
            format!(
                "Kính gửi {},\n\nChuyến cố định ({} ngày {}) được bố trí phương tiện/tài xế thay thế (BU) như sau:\nXe phục vụ: {}\nTài xế: {} ({})",
                get("passenger_name"),
                get("booking_no"),
                get("start_date"),
                get("vehicle_info"),
                get("driver_name"),
                get("driver_phone")
            ),
        ),
    };

    RenderedEmail {
        template_id,
        lang: l.to_string(),
        subject,
        body,
    }
}

/// Logs the dispatched single-language email to `email_outbox_logs`
pub async fn send_and_log_email(
    pool: &PgPool,
    template_id: &'static str,
    recipient_email: &str,
    lang: &str,
    related_entity_id: &str,
    vars: &[(&str, &str)],
) -> Result<RenderedEmail, ApiError> {
    let rendered = render_single_lang_email(template_id, lang, vars);
    if !recipient_email.trim().is_empty() {
        let id = format!("EML-{}", Uuid::new_v4());
        crate::db::query(
            "INSERT INTO email_outbox_logs (id, template_id, recipient_email, lang, subject, body, related_entity_id)
             VALUES (?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(&id)
        .bind(rendered.template_id)
        .bind(recipient_email.trim())
        .bind(&rendered.lang)
        .bind(&rendered.subject)
        .bind(&rendered.body)
        .bind(related_entity_id)
        .execute(pool)
        .await?;
    }
    Ok(rendered)
}

#[cfg(test)]
mod tests {
    use super::render_single_lang_email;

    #[test]
    fn renders_all_7_email_templates_strictly_in_target_language() {
        let vars = [
            ("full_name", "Tanaka Kenji"),
            ("passenger_name", "Tanaka Kenji"),
            ("otp_code", "682419"),
            ("expire_minutes", "5"),
            ("email", "tanaka@sakura-vn.co.jp"),
            ("login_key", "0901234567"),
            ("temp_password", "Nori@2026"),
            ("company_code", "SAKURA-VN"),
            ("decision", "APPROVED"),
            ("note", "OK"),
            ("booking_no", "CT-2612-0001"),
            ("start_date", "2026-12-07"),
            ("time_slot", "07:30-17:30"),
            ("vehicle_info", "29LD-321.10"),
            ("driver_name", "Nguyễn Văn Hùng"),
            ("driver_phone", "0912345678"),
            ("route", "Linh Lang -> KCN Thăng Long"),
        ];

        for tpl in [
            "EML_AUTH_001",
            "EML_AUTH_002",
            "EML_AUTH_003",
            "EML_CORP_001",
            "EML_CORP_002",
            "EML_DISP_001",
            "EML_DISP_002",
        ] {
            for lang in ["vi", "ja", "en"] {
                let mail = render_single_lang_email(tpl, lang, &vars);
                assert_eq!(mail.template_id, tpl);
                assert_eq!(mail.lang, lang);
                assert!(mail.subject.starts_with("[NORI]"));
                assert!(!mail.body.is_empty());
            }
        }
    }
}
