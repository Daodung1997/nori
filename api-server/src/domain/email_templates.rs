use std::{env, time::Duration};

use lettre::{
    message::{header::ContentType, Mailbox, MultiPart, SinglePart},
    transport::smtp::authentication::Credentials,
    Address, AsyncSmtpTransport, AsyncTransport, Message, Tokio1Executor,
};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};
use uuid::Uuid;

use crate::error::ApiError;

pub struct RenderedEmail {
    pub log_id: Option<String>,
    pub template_id: &'static str,
    pub lang: String,
    pub subject: String,
    pub body: String,
    pub delivery_status: String,
    pub smtp_target: String,
    pub delivery_error: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SmtpSettingsConfig {
    pub enabled: bool,
    pub provider_preset: String,
    pub smtp_host: String,
    pub smtp_port: u16,
    pub tls_mode: String,
    pub smtp_username: String,
    pub smtp_password: String,
    pub from_name: String,
    pub from_email: String,
    pub mailpit_web_url: String,
    pub config_source: String,
    pub updated_at: String,
}

pub fn normalize_tls_mode(raw: &str) -> &'static str {
    match raw.trim().to_lowercase().as_str() {
        "starttls" => "starttls",
        "tls" | "ssl" | "smtps" => "tls",
        _ => "none",
    }
}

pub fn normalize_smtp_password(provider_preset: &str, host: &str, raw_password: &str) -> String {
    let is_gmail = provider_preset.eq_ignore_ascii_case("GMAIL")
        || host.trim().to_lowercase().contains("gmail.com");
    if is_gmail {
        raw_password
            .chars()
            .filter(|c| !c.is_whitespace())
            .collect()
    } else {
        raw_password.to_string()
    }
}

impl SmtpSettingsConfig {
    pub fn from_env() -> Self {
        let smtp_host = env::var("SMTP_HOST").unwrap_or_default().trim().to_string();
        let smtp_port = env::var("SMTP_PORT")
            .ok()
            .and_then(|v| v.trim().parse::<u16>().ok())
            .unwrap_or(1029);
        let tls_mode = env::var("SMTP_TLS_MODE")
            .map(|v| normalize_tls_mode(&v).to_string())
            .unwrap_or_else(|_| {
                if smtp_port == 465 {
                    "tls".to_string()
                } else if smtp_port == 587 {
                    "starttls".to_string()
                } else {
                    "none".to_string()
                }
            });

        let enabled = match env::var("SMTP_ENABLED") {
            Ok(v) => !matches!(
                v.trim().to_lowercase().as_str(),
                "0" | "false" | "no" | "off"
            ),
            Err(_) => !smtp_host.is_empty(),
        };

        let provider_preset = env::var("SMTP_PRESET")
            .ok()
            .map(|v| v.trim().to_uppercase())
            .filter(|v| !v.is_empty())
            .unwrap_or_else(|| {
                let h = smtp_host.to_lowercase();
                if !enabled || h.is_empty() {
                    "LOG_ONLY".to_string()
                } else if h.contains("gmail.com") {
                    "GMAIL".to_string()
                } else if h.contains("resend.com") {
                    "RESEND".to_string()
                } else if h.contains("amazonaws.com") {
                    "AWS_SES".to_string()
                } else if h == "127.0.0.1" || h == "localhost" || h.contains("mailpit") {
                    "MAILPIT".to_string()
                } else {
                    "CUSTOM".to_string()
                }
            });

        let smtp_username = env::var("SMTP_USERNAME")
            .unwrap_or_default()
            .trim()
            .to_string();
        let smtp_password = env::var("SMTP_PASSWORD").unwrap_or_default();
        let from_name = env::var("SMTP_FROM_NAME")
            .ok()
            .map(|v| v.trim().to_string())
            .filter(|v| !v.is_empty())
            .unwrap_or_else(|| "NORI Control".to_string());
        let from_email = env::var("SMTP_FROM_EMAIL")
            .or_else(|_| env::var("SMTP_FROM"))
            .ok()
            .map(|v| v.trim().to_string())
            .filter(|v| !v.is_empty())
            .unwrap_or_else(|| "no-reply@nori-car.vn".to_string());
        let mailpit_web_url = env::var("MAILPIT_WEB_URL")
            .unwrap_or_default()
            .trim()
            .to_string();

        Self {
            enabled,
            provider_preset,
            smtp_host,
            smtp_port,
            tls_mode,
            smtp_username,
            smtp_password,
            from_name,
            from_email,
            mailpit_web_url,
            config_source: "ENV".to_string(),
            updated_at: String::new(),
        }
    }
}

pub async fn ensure_default_smtp_settings(
    pool: &PgPool,
    sync_from_env: bool,
) -> Result<(), ApiError> {
    if !sync_from_env {
        crate::db::query(
            "INSERT INTO smtp_settings (
                id, enabled, provider_preset, smtp_host, smtp_port, tls_mode,
                smtp_username, smtp_password, from_name, from_email, mailpit_web_url, config_source
             ) VALUES ('DEFAULT', 0, 'LOG_ONLY', '', 1029, 'none', '', '', 'NORI Control', 'no-reply@nori-car.vn', '', 'ENV')
             ON CONFLICT (id) DO NOTHING",
        )
        .execute(pool)
        .await?;
        return Ok(());
    }

    let cfg = SmtpSettingsConfig::from_env();
    let enc_smtp_pw = crate::domain::crypto_vault::encrypt_secret(&cfg.smtp_password)?;
    crate::db::query(
        "INSERT INTO smtp_settings (
            id, enabled, provider_preset, smtp_host, smtp_port, tls_mode,
            smtp_username, smtp_password, from_name, from_email, mailpit_web_url, config_source
         ) VALUES ('DEFAULT', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'ENV')
         ON CONFLICT (id) DO UPDATE SET
            enabled = EXCLUDED.enabled,
            provider_preset = EXCLUDED.provider_preset,
            smtp_host = EXCLUDED.smtp_host,
            smtp_port = EXCLUDED.smtp_port,
            tls_mode = EXCLUDED.tls_mode,
            smtp_username = EXCLUDED.smtp_username,
            smtp_password = EXCLUDED.smtp_password,
            from_name = EXCLUDED.from_name,
            from_email = EXCLUDED.from_email,
            mailpit_web_url = EXCLUDED.mailpit_web_url,
            updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
         WHERE smtp_settings.config_source = 'ENV'",
    )
    .bind(if cfg.enabled { 1_i64 } else { 0_i64 })
    .bind(&cfg.provider_preset)
    .bind(&cfg.smtp_host)
    .bind(cfg.smtp_port as i64)
    .bind(&cfg.tls_mode)
    .bind(&cfg.smtp_username)
    .bind(&enc_smtp_pw)
    .bind(&cfg.from_name)
    .bind(&cfg.from_email)
    .bind(&cfg.mailpit_web_url)
    .execute(pool)
    .await?;

    Ok(())
}

pub async fn reset_smtp_settings_to_env(pool: &PgPool) -> Result<SmtpSettingsConfig, ApiError> {
    let cfg = SmtpSettingsConfig::from_env();
    let enc_smtp_pw = crate::domain::crypto_vault::encrypt_secret(&cfg.smtp_password)?;
    crate::db::query(
        "INSERT INTO smtp_settings (
            id, enabled, provider_preset, smtp_host, smtp_port, tls_mode,
            smtp_username, smtp_password, from_name, from_email, mailpit_web_url, config_source
         ) VALUES ('DEFAULT', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'ENV')
         ON CONFLICT (id) DO UPDATE SET
            enabled = EXCLUDED.enabled,
            provider_preset = EXCLUDED.provider_preset,
            smtp_host = EXCLUDED.smtp_host,
            smtp_port = EXCLUDED.smtp_port,
            tls_mode = EXCLUDED.tls_mode,
            smtp_username = EXCLUDED.smtp_username,
            smtp_password = EXCLUDED.smtp_password,
            from_name = EXCLUDED.from_name,
            from_email = EXCLUDED.from_email,
            mailpit_web_url = EXCLUDED.mailpit_web_url,
            config_source = 'ENV',
            updated_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')",
    )
    .bind(if cfg.enabled { 1_i64 } else { 0_i64 })
    .bind(&cfg.provider_preset)
    .bind(&cfg.smtp_host)
    .bind(cfg.smtp_port as i64)
    .bind(&cfg.tls_mode)
    .bind(&cfg.smtp_username)
    .bind(&enc_smtp_pw)
    .bind(&cfg.from_name)
    .bind(&cfg.from_email)
    .bind(&cfg.mailpit_web_url)
    .execute(pool)
    .await?;

    load_smtp_settings(pool).await
}

pub async fn load_smtp_settings(pool: &PgPool) -> Result<SmtpSettingsConfig, ApiError> {
    let row_opt = crate::db::query("SELECT * FROM smtp_settings WHERE id = 'DEFAULT'")
        .fetch_optional(pool)
        .await?;

    let Some(r) = row_opt else {
        return Ok(SmtpSettingsConfig::from_env());
    };

    let port_i64: i64 = r.get("smtp_port");
    let port = u16::try_from(port_i64.clamp(1, 65535)).unwrap_or(1029);

    Ok(SmtpSettingsConfig {
        enabled: r.get::<i64, _>("enabled") != 0,
        provider_preset: r.get("provider_preset"),
        smtp_host: r.get("smtp_host"),
        smtp_port: port,
        tls_mode: normalize_tls_mode(&r.get::<String, _>("tls_mode")).to_string(),
        smtp_username: r.get("smtp_username"),
        smtp_password: crate::domain::crypto_vault::decrypt_secret(
            &r.get::<String, _>("smtp_password"),
        ),
        from_name: r.get("from_name"),
        from_email: r.get("from_email"),
        mailpit_web_url: r.get("mailpit_web_url"),
        config_source: r.get("config_source"),
        updated_at: r.get("updated_at"),
    })
}

fn norm_lang(lang: &str) -> &'static str {
    match lang.trim().to_lowercase().as_str() {
        "ja" => "ja",
        "en" => "en",
        _ => "vi",
    }
}

fn escape_html(input: &str) -> String {
    let mut out = String::with_capacity(input.len() + 16);
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(ch),
        }
    }
    out
}

/// Builds a strictly single-language HTML body matching `rendered.lang` (no cross-language mixing).
pub fn render_html_email(
    lang: &str,
    subject: &str,
    plain_body: &str,
    otp_code: Option<&str>,
) -> String {
    render_html_email_with_credentials(lang, subject, plain_body, otp_code, None)
}

pub fn render_html_email_with_credentials(
    lang: &str,
    subject: &str,
    plain_body: &str,
    otp_code: Option<&str>,
    credentials: Option<(&str, &str)>,
) -> String {
    let l = norm_lang(lang);
    let (badge_label, otp_caption, cred_title, cred_login_lbl, cred_pw_lbl, cred_hint, footer_note) =
        match l {
            "ja" => (
                "NORI Control 配車・運行管理",
                "ワンタイム認証コード（OTP）",
                "初回ログイン情報",
                "ログインID / 電話番号・メール",
                "初期パスワード",
                "※セキュリティ保護のため、初回ログイン後に「アカウント設定」よりパスワードを変更してください。",
                "本メールは NORI Control システムより自動送信されています。返信は不要です。",
            ),
            "en" => (
                "NORI Control Vehicle Dispatch",
                "One-Time Verification Code (OTP)",
                "Initial Sign-In Credentials",
                "Login Key (ID / Phone / Email)",
                "Initial Password",
                "For your security, please change your password in Account Settings after your first sign-in.",
                "This is an automated message from NORI Control System. Please do not reply directly.",
            ),
            _ => (
                "NORI Control · Điều hành & Đặt xe",
                "Mã xác thực một lần (OTP)",
                "Thông tin đăng nhập lần đầu",
                "Tài khoản đăng nhập",
                "Mật khẩu khởi tạo lần đầu",
                "Lưu ý bảo mật: Vui lòng đổi mật khẩu mới trong mục Cài đặt tài khoản ngay sau lần đăng nhập đầu tiên.",
                "Email được gửi tự động từ hệ thống NORI Control. Vui lòng không trả lời trực tiếp email này.",
            ),
        };

    let body_lines_html = plain_body
        .lines()
        .map(|line| {
            if line.trim().is_empty() {
                "<div style=\"height:10px;\"></div>".to_string()
            } else {
                format!(
                    "<p style=\"margin:0 0 8px 0;font-size:14.5px;line-height:1.6;color:#1E293B;\">{}</p>",
                    escape_html(line)
                )
            }
        })
        .collect::<Vec<_>>()
        .join("\n");

    let otp_block = match otp_code.map(str::trim).filter(|c| !c.is_empty()) {
        Some(code) => format!(
            "<div style=\"margin:18px 0;padding:16px 20px;background:#EFF6FF;border:1px dashed #3B82F6;border-radius:12px;text-align:center;\">
               <div style=\"font-size:12px;font-weight:700;text-transform:uppercase;letter-spacing:0.06em;color:#1D4ED8;margin-bottom:6px;\">{}</div>
               <div style=\"font-family:'Courier New',monospace;font-size:30px;font-weight:800;letter-spacing:8px;color:#1E3A8A;\">{}</div>
             </div>",
            escape_html(otp_caption),
            escape_html(code)
        ),
        None => String::new(),
    };

    let cred_block = match credentials {
        Some((login_key, temp_pw)) if !login_key.trim().is_empty() && !temp_pw.trim().is_empty() => {
            format!(
                "<div style=\"margin:18px 0;padding:16px 20px;background:#F0FDF4;border:1px solid #86EFAC;border-radius:12px;\">
                   <div style=\"font-size:12px;font-weight:800;text-transform:uppercase;letter-spacing:0.05em;color:#15803D;margin-bottom:10px;\">🔐 {}</div>
                   <div style=\"font-size:13.5px;color:#1E293B;margin-bottom:6px;\"><span style=\"color:#475569;font-weight:600;\">{}:</span> <strong style=\"font-family:'Courier New',monospace;color:#0F172A;\">{}</strong></div>
                   <div style=\"font-size:13.5px;color:#1E293B;margin-bottom:10px;\"><span style=\"color:#475569;font-weight:600;\">{}:</span> <strong style=\"font-family:'Courier New',monospace;font-size:16px;background:#DCFCE7;padding:2px 8px;border-radius:6px;color:#14532D;\">{}</strong></div>
                   <div style=\"font-size:12px;color:#166534;line-height:1.45;\">{}</div>
                 </div>",
                escape_html(cred_title),
                escape_html(cred_login_lbl),
                escape_html(login_key.trim()),
                escape_html(cred_pw_lbl),
                escape_html(temp_pw.trim()),
                escape_html(cred_hint)
            )
        }
        _ => String::new(),
    };

    format!(
        "<!DOCTYPE html>
<html lang=\"{lang}\">
<head><meta charset=\"UTF-8\"><title>{subject}</title></head>
<body style=\"margin:0;padding:24px 12px;background:#F1F5F9;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;\">
  <div style=\"max-width:580px;margin:0 auto;background:#FFFFFF;border:1px solid #E2E8F0;border-radius:14px;overflow:hidden;box-shadow:0 4px 14px rgba(15,23,42,0.06);\">
    <div style=\"background:linear-gradient(135deg,#1E3A8A 0%,#1D4ED8 100%);padding:18px 24px;color:#FFFFFF;\">
      <div style=\"font-size:12px;font-weight:700;opacity:0.88;letter-spacing:0.04em;\">{badge_label}</div>
      <div style=\"font-size:17px;font-weight:800;margin-top:4px;\">{subject}</div>
    </div>
    <div style=\"padding:24px;\">
      {otp_block}
      {cred_block}
      {body_lines_html}
    </div>
    <div style=\"padding:14px 24px;background:#F8FAFC;border-top:1px solid #E2E8F0;font-size:12px;color:#64748B;line-height:1.5;\">
      {footer_note}
    </div>
  </div>
</body>
</html>",
        lang = l,
        subject = escape_html(subject),
        badge_label = escape_html(badge_label),
        otp_block = otp_block,
        cred_block = cred_block,
        body_lines_html = body_lines_html,
        footer_note = escape_html(footer_note)
    )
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
                "{} 様\n\nNORI配車アプリの個人アカウント登録が完了しました。\nログインID：電話番号（{}）またはメールアドレス（{}）\nパスワード：登録時に設定されたパスワードで今すぐログインいただけます。",
                get("full_name"),
                if get("phone").is_empty() { "-".to_string() } else { get("phone") },
                get("email")
            ),
        ),
        ("EML_AUTH_002", "en") => (
            "[NORI] Welcome — Account Registration Completed".to_string(),
            format!(
                "Hello {},\n\nYour NORI individual customer account is now active and ready to book trips.\nLogin Identifier: Phone ({}) or Email ({})\nPassword: Sign in using the password you just created.",
                get("full_name"),
                if get("phone").is_empty() { "-".to_string() } else { get("phone") },
                get("email")
            ),
        ),
        ("EML_AUTH_002", _) => (
            "[NORI] Chào mừng — Đăng ký tài khoản thành công".to_string(),
            format!(
                "Xin chào {},\n\nTài khoản khách hàng cá nhân NORI của bạn đã được kích hoạt thành công.\nTài khoản đăng nhập: Số điện thoại ({}) hoặc Email ({})\nMật khẩu: Sử dụng mật khẩu bạn vừa thiết lập để đăng nhập ứng dụng ngay.",
                get("full_name"),
                if get("phone").is_empty() { "-".to_string() } else { get("phone") },
                get("email")
            ),
        ),

        // 3. EML_AUTH_003 — Admin Created Account Credentials (R01 / R02 / R03-R05)
        ("EML_AUTH_003", "ja") => (
            "[NORI] アカウント発行のお知らせ（初期パスワード通知）".to_string(),
            format!(
                "{} 様\n\n管理者よりNORIアカウントが新規発行されました。\nログインID/電話：{}\n初期パスワード：{}\n\n※初回ログイン後、「アカウント設定」よりご自身のパスワードへ変更してください。",
                get("full_name"),
                get("login_key"),
                get("temp_password")
            ),
        ),
        ("EML_AUTH_003", "en") => (
            "[NORI] Your Account & Initial Password Have Been Issued".to_string(),
            format!(
                "Hello {},\n\nAn administrator has created your NORI account.\nLogin Key: {}\nInitial Password: {}\n\nPlease sign in with these credentials and update your password in Account Settings.",
                get("full_name"),
                get("login_key"),
                get("temp_password")
            ),
        ),
        ("EML_AUTH_003", _) => (
            "[NORI] Thông báo cấp tài khoản & mật khẩu lần đầu".to_string(),
            format!(
                "Xin chào {},\n\nQuản trị viên đã khởi tạo tài khoản NORI cho bạn.\nTài khoản đăng nhập: {}\nMật khẩu khởi tạo lần đầu: {}\n\nVui lòng dùng thông tin trên để đăng nhập lần đầu và đổi lại mật khẩu cá nhân trong mục Cài đặt.",
                get("full_name"),
                get("login_key"),
                get("temp_password")
            ),
        ),

        // 4. EML_CORP_001 — Corporate Member Registration & Approval Result (R03/Admin -> R04)
        ("EML_CORP_001", "ja") => {
            let dec = get("decision");
            if dec.eq_ignore_ascii_case("PENDING") {
                (
                    format!("[NORI] 企業アカウント登録申請の受付完了（{}）", get("company_code")),
                    format!(
                        "{} 様\n\n企業コード（{}）へのアカウント登録申請を受け付けました。\n状態：企業管理者（R03）の承認待ち\n備考：{}\n承認が完了次第、メールにてお知らせいたします（承認後は登録した電話番号・メールとパスワードでログイン可能です）。",
                        get("full_name"),
                        get("company_code"),
                        get("note")
                    ),
                )
            } else {
                (
                    format!("[NORI] 企業メンバー申請結果：{}", dec),
                    format!(
                        "{} 様\n\n企業（{}）への参加申請結果：{}\n備考：{}",
                        get("full_name"),
                        get("company_code"),
                        dec,
                        get("note")
                    ),
                )
            }
        }
        ("EML_CORP_001", "en") => {
            let dec = get("decision");
            if dec.eq_ignore_ascii_case("PENDING") {
                (
                    format!("[NORI] Corporate Registration Received — Pending Approval ({})", get("company_code")),
                    format!(
                        "Hello {},\n\nWe have received your registration request to join company {}.\nStatus: Awaiting Corporate Manager (R03) approval\nNote: {}\nYou will receive an activation email as soon as your account is approved, after which you can sign in with your registered phone/email and password.",
                        get("full_name"),
                        get("company_code"),
                        get("note")
                    ),
                )
            } else {
                (
                    format!("[NORI] Corporate Membership Result: {}", dec),
                    format!(
                        "Hello {},\n\nYour request to join company {} has been: {}.\nNote: {}",
                        get("full_name"),
                        get("company_code"),
                        dec,
                        get("note")
                    ),
                )
            }
        }
        ("EML_CORP_001", _) => {
            let dec = get("decision");
            if dec.eq_ignore_ascii_case("PENDING") {
                (
                    format!("[NORI] Đã tiếp nhận đăng ký tài khoản doanh nghiệp ({}) — Chờ phê duyệt", get("company_code")),
                    format!(
                        "Xin chào {},\n\nHệ thống đã tiếp nhận yêu cầu đăng ký tài khoản nhân viên thuộc doanh nghiệp {}.\nTrạng thái: Đang chờ Quản lý doanh nghiệp phê duyệt\nThông tin: {}\nNgay khi được phê duyệt, hệ thống sẽ gửi email thông báo để bạn đăng nhập bằng SĐT/Email và mật khẩu đã đăng ký.",
                        get("full_name"),
                        get("company_code"),
                        get("note")
                    ),
                )
            } else {
                (
                    format!("[NORI] Kết quả phê duyệt thành viên doanh nghiệp: {}", dec),
                    format!(
                        "Xin chào {},\n\nYêu cầu tham gia doanh nghiệp {} của bạn đã được xử lý: {}.\nGhi chú: {}",
                        get("full_name"),
                        get("company_code"),
                        dec,
                        get("note")
                    ),
                )
            }
        }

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
        log_id: None,
        template_id,
        lang: l.to_string(),
        subject,
        body,
        delivery_status: "LOGGED_ONLY".to_string(),
        smtp_target: String::new(),
        delivery_error: String::new(),
    }
}

pub async fn deliver_via_smtp(
    cfg: &SmtpSettingsConfig,
    recipient_email: &str,
    subject: &str,
    plain_body: &str,
    html_body: &str,
) -> Result<String, String> {
    let host = cfg.smtp_host.trim();
    if host.is_empty() {
        return Err("SMTP host is empty".to_string());
    }

    let from_addr: Address = cfg
        .from_email
        .trim()
        .parse()
        .map_err(|e| format!("Invalid sender email '{}': {}", cfg.from_email, e))?;
    let from_name = if cfg.from_name.trim().is_empty() {
        None
    } else {
        Some(cfg.from_name.trim().to_string())
    };
    let from_mailbox = Mailbox::new(from_name, from_addr);

    let to_addr: Address = recipient_email
        .trim()
        .parse()
        .map_err(|e| format!("Invalid recipient email '{}': {}", recipient_email, e))?;
    let to_mailbox = Mailbox::new(None, to_addr);

    let email = Message::builder()
        .from(from_mailbox)
        .to(to_mailbox)
        .subject(subject)
        .multipart(
            MultiPart::alternative()
                .singlepart(
                    SinglePart::builder()
                        .header(ContentType::TEXT_PLAIN)
                        .body(plain_body.to_string()),
                )
                .singlepart(
                    SinglePart::builder()
                        .header(ContentType::TEXT_HTML)
                        .body(html_body.to_string()),
                ),
        )
        .map_err(|e| format!("Failed to build RFC-5322 email: {}", e))?;

    let tls_mode = normalize_tls_mode(&cfg.tls_mode);
    let mut builder = match tls_mode {
        "starttls" => AsyncSmtpTransport::<Tokio1Executor>::starttls_relay(host)
            .map_err(|e| format!("STARTTLS relay error for '{}': {}", host, e))?
            .port(cfg.smtp_port)
            .timeout(Some(Duration::from_secs(10))),
        "tls" => AsyncSmtpTransport::<Tokio1Executor>::relay(host)
            .map_err(|e| format!("TLS relay error for '{}': {}", host, e))?
            .port(cfg.smtp_port)
            .timeout(Some(Duration::from_secs(10))),
        _ => AsyncSmtpTransport::<Tokio1Executor>::builder_dangerous(host)
            .port(cfg.smtp_port)
            .timeout(Some(Duration::from_secs(8))),
    };

    if !cfg.smtp_username.trim().is_empty() {
        let effective_pw =
            normalize_smtp_password(&cfg.provider_preset, host, &cfg.smtp_password);
        builder = builder.credentials(Credentials::new(
            cfg.smtp_username.trim().to_string(),
            effective_pw,
        ));
    }

    let mailer = builder.build();
    let target = format!("{}:{} ({})", host, cfg.smtp_port, tls_mode.to_uppercase());

    let mut last_err = String::new();
    for attempt in 0..3 {
        if attempt > 0 {
            let backoff_ms = if attempt == 1 { 2500 } else { 4500 };
            tracing::info!(
                "SMTP transient/rate-limit backoff ({}ms, retry {}/2) for {} via {}",
                backoff_ms,
                attempt,
                recipient_email.trim(),
                target
            );
            tokio::time::sleep(Duration::from_millis(backoff_ms)).await;
        }

        match tokio::time::timeout(Duration::from_secs(12), mailer.send(email.clone())).await {
            Ok(Ok(_)) => {
                tracing::info!(
                    "Dispatched SMTP email to {} via {} [subject: {}]",
                    recipient_email.trim(),
                    target,
                    subject
                );
                return Ok(target);
            }
            Ok(Err(err)) => {
                let err_str = err.to_string();
                let lower = err_str.to_lowercase();
                let is_rate_limited = lower.contains("too many emails")
                    || lower.contains("rate limit")
                    || lower.contains("421 ")
                    || lower.contains("451 ");
                last_err = format!("SMTP error via {}: {}", target, err_str);
                if is_rate_limited && attempt < 2 {
                    continue;
                }
                tracing::warn!("{}", last_err);
                return Err(last_err);
            }
            Err(_) => {
                last_err = format!("SMTP connection timed out after 12s via {}", target);
                tracing::warn!("{}", last_err);
                return Err(last_err);
            }
        }
    }

    Err(last_err)
}

/// Dispatches the single-language email over real SMTP (when enabled, e.g. Mailpit / Gmail / SES / Resend)
/// and records the audit entry in `email_outbox_logs`.
pub async fn send_and_log_email(
    pool: &PgPool,
    template_id: &'static str,
    recipient_email: &str,
    lang: &str,
    related_entity_id: &str,
    vars: &[(&str, &str)],
) -> Result<RenderedEmail, ApiError> {
    let mut rendered = render_single_lang_email(template_id, lang, vars);
    let clean_recipient = recipient_email.trim();
    if !clean_recipient.is_empty() {
        let otp_code = vars
            .iter()
            .find(|(k, _)| *k == "otp_code")
            .map(|(_, v)| *v);
        let login_key = vars
            .iter()
            .find(|(k, _)| *k == "login_key")
            .map(|(_, v)| *v);
        let temp_pw = vars
            .iter()
            .find(|(k, _)| *k == "temp_password")
            .map(|(_, v)| *v);
        let cred_pair = match (login_key, temp_pw) {
            (Some(lk), Some(pw)) if !lk.trim().is_empty() && !pw.trim().is_empty() => Some((lk, pw)),
            _ => None,
        };
        let html_body = render_html_email_with_credentials(
            &rendered.lang,
            &rendered.subject,
            &rendered.body,
            otp_code,
            cred_pair,
        );
        let cfg = load_smtp_settings(pool).await?;

        let (delivery_status, smtp_target, delivery_error) =
            if cfg.enabled && !cfg.smtp_host.trim().is_empty() {
                match deliver_via_smtp(
                    &cfg,
                    clean_recipient,
                    &rendered.subject,
                    &rendered.body,
                    &html_body,
                )
                .await
                {
                    Ok(target) => ("SENT_SMTP".to_string(), target, String::new()),
                    Err(err) => (
                        "FAILED_SMTP".to_string(),
                        format!("{}:{}", cfg.smtp_host.trim(), cfg.smtp_port),
                        err,
                    ),
                }
            } else {
                (
                    "LOGGED_ONLY".to_string(),
                    "DB_OUTBOX_ONLY".to_string(),
                    String::new(),
                )
            };

        let id = format!("EML-{}", Uuid::new_v4());
        crate::db::query(
            "INSERT INTO email_outbox_logs (
                id, template_id, recipient_email, lang, subject, body, related_entity_id,
                delivery_status, smtp_target, delivery_error
             ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(&id)
        .bind(rendered.template_id)
        .bind(clean_recipient)
        .bind(&rendered.lang)
        .bind(&rendered.subject)
        .bind(&rendered.body)
        .bind(related_entity_id)
        .bind(&delivery_status)
        .bind(&smtp_target)
        .bind(&delivery_error)
        .execute(pool)
        .await?;

        rendered.log_id = Some(id);
        rendered.delivery_status = delivery_status;
        rendered.smtp_target = smtp_target;
        rendered.delivery_error = delivery_error;
    }
    Ok(rendered)
}

/// Re-sends an existing logged email from `email_outbox_logs` over the currently active SMTP configuration.
pub async fn resend_logged_email(
    pool: &PgPool,
    log_id: &str,
) -> Result<serde_json::Value, ApiError> {
    let row = crate::db::query("SELECT * FROM email_outbox_logs WHERE id = ?")
        .bind(log_id)
        .fetch_optional(pool)
        .await?
        .ok_or_else(|| ApiError::not_found("MSG-COM-E01"))?;

    let cfg = load_smtp_settings(pool).await?;
    if !cfg.enabled || cfg.smtp_host.trim().is_empty() {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }

    let recipient: String = row.get("recipient_email");
    let lang: String = row.get("lang");
    let subject: String = row.get("subject");
    let body: String = row.get("body");
    let html_body = render_html_email(&lang, &subject, &body, None);

    let (delivery_status, smtp_target, delivery_error) =
        match deliver_via_smtp(&cfg, &recipient, &subject, &body, &html_body).await {
            Ok(target) => ("SENT_SMTP".to_string(), target, String::new()),
            Err(err) => (
                "FAILED_SMTP".to_string(),
                format!("{}:{}", cfg.smtp_host.trim(), cfg.smtp_port),
                err,
            ),
        };

    crate::db::query(
        "UPDATE email_outbox_logs
         SET delivery_status = ?, smtp_target = ?, delivery_error = ?
         WHERE id = ?",
    )
    .bind(&delivery_status)
    .bind(&smtp_target)
    .bind(&delivery_error)
    .bind(log_id)
    .execute(pool)
    .await?;

    Ok(serde_json::json!({
        "id": log_id,
        "recipient_email": recipient,
        "subject": subject,
        "delivery_status": delivery_status,
        "smtp_target": smtp_target,
        "delivery_error": delivery_error,
    }))
}

#[cfg(test)]
mod tests {
    use super::{
        normalize_smtp_password, normalize_tls_mode, render_html_email,
        render_html_email_with_credentials, render_single_lang_email,
    };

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

    #[test]
    fn renders_single_language_html_email_with_otp_badge_and_escaping() {
        let html = render_html_email(
            "vi",
            "[NORI] Mã xác thực mật khẩu (OTP: 482910)",
            "Xin chào <Admin & Dev>,\n\nMã OTP của bạn là 482910.",
            Some("482910"),
        );
        assert!(html.contains("lang=\"vi\""));
        assert!(html.contains("&lt;Admin &amp; Dev&gt;"));
        assert!(html.contains("482910"));
        assert!(html.contains("Mã xác thực một lần (OTP)"));
        assert!(!html.contains("One-Time Verification Code"));
        assert!(!html.contains("ワンタイム認証コード"));
    }

    #[test]
    fn normalizes_gmail_app_password_spaces_and_tls_modes() {
        assert_eq!(
            normalize_smtp_password("GMAIL", "smtp.gmail.com", "abcd efgh ijkl mnop"),
            "abcdefghijklmnop"
        );
        assert_eq!(
            normalize_smtp_password("CUSTOM", "mail.company.vn", "keep space pw"),
            "keep space pw"
        );
        assert_eq!(normalize_tls_mode("STARTTLS"), "starttls");
        assert_eq!(normalize_tls_mode("SSL"), "tls");
        assert_eq!(normalize_tls_mode("none"), "none");
    }

    #[test]
    fn renders_initial_credentials_box_and_corporate_pending_receipt() {
        let html = render_html_email_with_credentials(
            "vi",
            "[NORI] Thông báo cấp tài khoản & mật khẩu lần đầu",
            "Xin chào Nguyễn Văn A",
            None,
            Some(("0901112233 / a@company.vn", "Nori8K4mP2")),
        );
        assert!(html.contains("Thông tin đăng nhập lần đầu"));
        assert!(html.contains("0901112233 / a@company.vn"));
        assert!(html.contains("Nori8K4mP2"));

        let pending_corp = render_single_lang_email(
            "EML_CORP_001",
            "vi",
            &[
                ("full_name", "Trần Bình"),
                ("company_code", "SAKURA-VN"),
                ("decision", "PENDING"),
                ("note", "0909123456 / binh@sakura.vn"),
            ],
        );
        assert!(pending_corp.subject.contains("Chờ phê duyệt"));
        assert!(pending_corp.body.contains("SAKURA-VN"));
    }
}
