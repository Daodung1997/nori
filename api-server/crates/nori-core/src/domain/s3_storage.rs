use std::{
    env,
    path::{Path, PathBuf},
};

use chrono::{Duration, Utc};
use hmac::{Hmac, Mac};
use sha2::{Digest, Sha256};
use sqlx::{PgPool, Row};
use uuid::Uuid;

use crate::error::ApiError;

type HmacSha256 = Hmac<Sha256>;

/// Maximum allowed size for a single chat attachment (25 MB)
pub const MAX_CHAT_FILE_BYTES: usize = 25 * 1024 * 1024;

/// Default retention period before old chat files are automatically purged from S3 (60 days = 2 months)
pub const DEFAULT_CHAT_FILE_RETENTION_DAYS: i64 = 60;

#[derive(Debug, Clone)]
pub struct ClassifiedChatFile {
    pub sanitized_name: String,
    pub ext: String,
    pub content_type: String,
    pub category: &'static str, // IMAGE | EXCEL | WORD | PDF
    pub is_heic: bool,
}

fn has_heic_ftyp_magic(bytes: &[u8]) -> bool {
    if bytes.len() < 12 || &bytes[4..8] != b"ftyp" {
        return false;
    }
    let brand = &bytes[8..12];
    matches!(
        brand,
        b"heic" | b"heix" | b"hevc" | b"hevx" | b"mif1" | b"msf1" | b"heim" | b"heis"
    )
}

pub fn sanitize_chat_filename(raw_name: &str) -> String {
    let base = raw_name
        .rsplit(['/', '\\'])
        .next()
        .unwrap_or("attachment")
        .trim();
    let mut cleaned = String::with_capacity(base.len());
    for ch in base.chars() {
        if ch.is_alphanumeric() || matches!(ch, '.' | '-' | '_' | ' ' | '(' | ')') {
            cleaned.push(ch);
        } else {
            cleaned.push('_');
        }
    }
    let trimmed = cleaned.trim().trim_matches('.');
    if trimmed.is_empty() {
        "attachment".to_string()
    } else if trimmed.chars().count() > 120 {
        trimmed.chars().take(120).collect()
    } else {
        trimmed.to_string()
    }
}

/// Validates and classifies an uploaded chat file.
/// Allowed formats:
/// - Excel: `.xlsx`, `.xls`, `.csv`
/// - Word: `.docx`, `.doc`
/// - PDF: `.pdf`
/// - Images: `.jpg`, `.jpeg`, `.png`, `.webp`, `.gif`, `.heic`, `.heif` (iPhone HEIC supported)
pub fn validate_and_classify_chat_file(
    raw_file_name: &str,
    declared_content_type: Option<&str>,
    bytes: &[u8],
) -> Result<ClassifiedChatFile, ApiError> {
    if bytes.is_empty() {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Tệp tải lên đang trống (0 byte).",
        ));
    }
    if bytes.len() > MAX_CHAT_FILE_BYTES {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Dung lượng tệp vượt quá giới hạn 25 MB.",
        ));
    }

    let mut sanitized_name = sanitize_chat_filename(raw_file_name);
    let mut ext = Path::new(&sanitized_name)
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();

    let mime_hint = declared_content_type
        .unwrap_or("")
        .split(';')
        .next()
        .unwrap_or("")
        .trim()
        .to_ascii_lowercase();

    if ext.is_empty() {
        ext = match mime_hint.as_str() {
            "image/heic" => "heic".to_string(),
            "image/heif" => "heif".to_string(),
            "image/jpeg" | "image/jpg" => "jpg".to_string(),
            "image/png" => "png".to_string(),
            "image/webp" => "webp".to_string(),
            "image/gif" => "gif".to_string(),
            "application/pdf" => "pdf".to_string(),
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" => {
                "xlsx".to_string()
            }
            "application/vnd.ms-excel" => "xls".to_string(),
            "text/csv" => "csv".to_string(),
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document" => {
                "docx".to_string()
            }
            "application/msword" => "doc".to_string(),
            _ if has_heic_ftyp_magic(bytes) => "heic".to_string(),
            _ => String::new(),
        };
        if !ext.is_empty() {
            sanitized_name = format!("{}.{}", sanitized_name, ext);
        }
    }

    let is_heic_magic = has_heic_ftyp_magic(bytes);
    let (category, canonical_mime, is_heic) = match ext.as_str() {
        "heic" => ("IMAGE", "image/heic", true),
        "heif" => ("IMAGE", "image/heif", true),
        "jpg" | "jpeg" => {
            if is_heic_magic {
                ("IMAGE", "image/heic", true)
            } else {
                ("IMAGE", "image/jpeg", false)
            }
        }
        "png" => ("IMAGE", "image/png", false),
        "webp" => ("IMAGE", "image/webp", false),
        "gif" => ("IMAGE", "image/gif", false),
        "pdf" => ("PDF", "application/pdf", false),
        "xlsx" => (
            "EXCEL",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            false,
        ),
        "xls" => ("EXCEL", "application/vnd.ms-excel", false),
        "csv" => ("EXCEL", "text/csv; charset=utf-8", false),
        "docx" => (
            "WORD",
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            false,
        ),
        "doc" => ("WORD", "application/msword", false),
        _ => {
            return Err(ApiError::bad_request_detail(
                "MSG-COM-E01",
                "Chỉ hỗ trợ gửi tệp Excel (.xlsx, .xls, .csv), Word (.docx, .doc), PDF (.pdf) và Ảnh (.jpg, .png, .webp, .gif, .heic, .heif).",
            ));
        }
    };

    Ok(ClassifiedChatFile {
        sanitized_name,
        ext,
        content_type: canonical_mime.to_string(),
        category,
        is_heic,
    })
}

#[derive(Debug, Clone)]
pub struct ChatS3Config {
    pub bucket: String,
    pub region: String,
    pub endpoint: String,
    pub access_key_id: String,
    pub secret_access_key: String,
    pub key_prefix: String,
    pub retention_days: i64,
    pub local_root_dir: PathBuf,
}

impl ChatS3Config {
    pub fn from_env() -> Self {
        let bucket = env::var("S3_BUCKET")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "nori-chat-files".to_string());
        let region = env::var("S3_REGION")
            .or_else(|_| env::var("AWS_REGION"))
            .ok()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(|| "ap-southeast-1".to_string());
        let endpoint = env::var("S3_ENDPOINT")
            .or_else(|_| env::var("AWS_ENDPOINT_URL_S3"))
            .ok()
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.trim_end_matches('/').to_string())
            .unwrap_or_else(|| format!("https://s3.{}.amazonaws.com", region));
        let access_key_id = env::var("S3_ACCESS_KEY_ID")
            .or_else(|_| env::var("AWS_ACCESS_KEY_ID"))
            .unwrap_or_default()
            .trim()
            .to_string();
        let secret_access_key = env::var("S3_SECRET_ACCESS_KEY")
            .or_else(|_| env::var("AWS_SECRET_ACCESS_KEY"))
            .unwrap_or_default()
            .trim()
            .to_string();
        let key_prefix = env::var("S3_CHAT_PREFIX")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .map(|s| s.trim_matches('/').to_string())
            .unwrap_or_else(|| "chat-attachments".to_string());
        let retention_days = env::var("CHAT_FILE_RETENTION_DAYS")
            .ok()
            .and_then(|v| v.trim().parse::<i64>().ok())
            .filter(|d| *d >= 1)
            .unwrap_or(DEFAULT_CHAT_FILE_RETENTION_DAYS);
        let local_root_dir = env::var("S3_LOCAL_FALLBACK_DIR")
            .map(PathBuf::from)
            .unwrap_or_else(|_| PathBuf::from("data/s3-bucket"));

        Self {
            bucket,
            region,
            endpoint,
            access_key_id,
            secret_access_key,
            key_prefix,
            retention_days,
            local_root_dir,
        }
    }

    pub fn is_remote_s3_configured(&self) -> bool {
        let has_bucket_or_endpoint = env::var("S3_BUCKET")
            .ok()
            .filter(|s| !s.trim().is_empty())
            .is_some()
            || env::var("AWS_ENDPOINT_URL_S3")
                .ok()
                .filter(|s| !s.trim().is_empty())
                .is_some()
            || env::var("S3_ENDPOINT")
                .ok()
                .filter(|s| !s.trim().is_empty())
                .is_some();
        has_bucket_or_endpoint
            && !self.access_key_id.is_empty()
            && !self.secret_access_key.is_empty()
    }

    pub fn storage_backend_name(&self) -> &'static str {
        if self.is_remote_s3_configured() {
            "S3"
        } else {
            "S3_LOCAL_COMPAT"
        }
    }

    pub fn build_object_key(&self, room_id: &str, att_id: &str, sanitized_filename: &str) -> String {
        let now = Utc::now();
        let safe_room: String = room_id
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() || c == '-' || c == '_' { c } else { '_' })
            .collect();
        let safe_file: String = sanitized_filename
            .chars()
            .map(|c| if c.is_ascii_alphanumeric() || matches!(c, '.' | '-' | '_') { c } else { '_' })
            .collect();
        format!(
            "{}/{}/{}/{}/{}_{}",
            self.key_prefix,
            now.format("%Y"),
            now.format("%m"),
            safe_room,
            att_id,
            safe_file
        )
    }
}

fn sha256_hex(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    hex::encode(hasher.finalize())
}

fn hmac_sha256(key: &[u8], data: &[u8]) -> Vec<u8> {
    let mut mac = HmacSha256::new_from_slice(key).expect("HMAC accepts any key size");
    mac.update(data);
    mac.finalize().into_bytes().to_vec()
}

fn aws_uri_encode_segment(seg: &str) -> String {
    let mut out = String::with_capacity(seg.len());
    for b in seg.as_bytes() {
        if b.is_ascii_alphanumeric() || matches!(*b, b'-' | b'_' | b'.' | b'~') {
            out.push(*b as char);
        } else {
            out.push_str(&format!("%{:02X}", b));
        }
    }
    out
}

fn aws_canonical_uri(path: &str) -> String {
    let trimmed = path.trim_start_matches('/');
    if trimmed.is_empty() {
        return "/".to_string();
    }
    let encoded: Vec<String> = trimmed.split('/').map(aws_uri_encode_segment).collect();
    format!("/{}", encoded.join("/"))
}

fn extract_host_and_base_path(endpoint: &str) -> (String, String) {
    let without_scheme = endpoint
        .strip_prefix("https://")
        .or_else(|| endpoint.strip_prefix("http://"))
        .unwrap_or(endpoint);
    match without_scheme.split_once('/') {
        Some((host, rest)) => {
            let bp = rest.trim_matches('/');
            if bp.is_empty() {
                (host.to_string(), String::new())
            } else {
                (host.to_string(), format!("/{}", bp))
            }
        }
        None => (without_scheme.to_string(), String::new()),
    }
}

/// Builds AWS Signature Version 4 (`AWS4-HMAC-SHA256`) headers for path-style S3 REST calls.
pub fn build_sigv4_s3_headers(
    cfg: &ChatS3Config,
    method: &str,
    s3_key: &str,
    content_type: Option<&str>,
    payload: &[u8],
    now: chrono::DateTime<Utc>,
) -> (String, Vec<(String, String)>) {
    let (host, base_path) = extract_host_and_base_path(&cfg.endpoint);
    let raw_path = format!("{}/{}/{}", base_path, cfg.bucket, s3_key.trim_start_matches('/'));
    let canonical_uri = aws_canonical_uri(&raw_path);
    let url = format!(
        "{}://{}{}",
        if cfg.endpoint.starts_with("http://") { "http" } else { "https" },
        host,
        canonical_uri
    );

    let amz_date = now.format("%Y%m%dT%H%M%SZ").to_string();
    let date_stamp = now.format("%Y%m%d").to_string();
    let payload_hash = sha256_hex(payload);

    let (canonical_headers, signed_headers) = if let Some(ct) = content_type {
        (
            format!(
                "content-type:{}\nhost:{}\nx-amz-content-sha256:{}\nx-amz-date:{}\n",
                ct.trim(),
                host,
                payload_hash,
                amz_date
            ),
            "content-type;host;x-amz-content-sha256;x-amz-date",
        )
    } else {
        (
            format!(
                "host:{}\nx-amz-content-sha256:{}\nx-amz-date:{}\n",
                host, payload_hash, amz_date
            ),
            "host;x-amz-content-sha256;x-amz-date",
        )
    };

    let canonical_request = format!(
        "{}\n{}\n\n{}\n{}\n{}",
        method.to_uppercase(),
        canonical_uri,
        canonical_headers,
        signed_headers,
        payload_hash
    );

    let credential_scope = format!("{}/{}/s3/aws4_request", date_stamp, cfg.region);
    let string_to_sign = format!(
        "AWS4-HMAC-SHA256\n{}\n{}\n{}",
        amz_date,
        credential_scope,
        sha256_hex(canonical_request.as_bytes())
    );

    let k_secret = format!("AWS4{}", cfg.secret_access_key);
    let k_date = hmac_sha256(k_secret.as_bytes(), date_stamp.as_bytes());
    let k_region = hmac_sha256(&k_date, cfg.region.as_bytes());
    let k_service = hmac_sha256(&k_region, b"s3");
    let k_signing = hmac_sha256(&k_service, b"aws4_request");
    let signature = hex::encode(hmac_sha256(&k_signing, string_to_sign.as_bytes()));

    let auth_header = format!(
        "AWS4-HMAC-SHA256 Credential={}/{}, SignedHeaders={}, Signature={}",
        cfg.access_key_id, credential_scope, signed_headers, signature
    );

    let mut headers = vec![
        ("Authorization".to_string(), auth_header),
        ("x-amz-content-sha256".to_string(), payload_hash),
        ("x-amz-date".to_string(), amz_date),
    ];
    if let Some(ct) = content_type {
        headers.push(("Content-Type".to_string(), ct.trim().to_string()));
    }
    (url, headers)
}

impl ChatS3Config {
    fn local_object_path(&self, s3_key: &str) -> PathBuf {
        let mut p = self.local_root_dir.join(&self.bucket);
        for seg in s3_key.split('/').filter(|s| !s.is_empty() && *s != ".." && *s != ".") {
            p.push(seg);
        }
        p
    }

    pub async fn put_object(
        &self,
        s3_key: &str,
        content_type: &str,
        bytes: &[u8],
    ) -> Result<&'static str, ApiError> {
        if self.is_remote_s3_configured() {
            let (url, headers) = build_sigv4_s3_headers(
                self,
                "PUT",
                s3_key,
                Some(content_type),
                bytes,
                Utc::now(),
            );
            let client = reqwest::Client::new();
            let mut req = client.put(&url).body(bytes.to_vec());
            for (k, v) in headers {
                req = req.header(&k, &v);
            }
            let resp = req
                .send()
                .await
                .map_err(|e| ApiError::internal(format!("S3 PUT connection error: {}", e)))?;
            if !resp.status().is_success() {
                let st = resp.status();
                let body = resp.text().await.unwrap_or_default();
                return Err(ApiError::internal(format!(
                    "S3 PUT failed ({}): {}",
                    st, body
                )));
            }
            Ok("S3")
        } else {
            let dest = self.local_object_path(s3_key);
            if let Some(parent) = dest.parent() {
                tokio::fs::create_dir_all(parent)
                    .await
                    .map_err(ApiError::internal)?;
            }
            tokio::fs::write(&dest, bytes)
                .await
                .map_err(ApiError::internal)?;
            Ok("S3_LOCAL_COMPAT")
        }
    }

    pub async fn get_object(&self, storage_backend: &str, s3_key: &str) -> Result<Vec<u8>, ApiError> {
        if storage_backend == "S3" && self.is_remote_s3_configured() {
            let (url, headers) = build_sigv4_s3_headers(self, "GET", s3_key, None, &[], Utc::now());
            let client = reqwest::Client::new();
            let mut req = client.get(&url);
            for (k, v) in headers {
                req = req.header(&k, &v);
            }
            let resp = req
                .send()
                .await
                .map_err(|e| ApiError::internal(format!("S3 GET connection error: {}", e)))?;
            if resp.status().as_u16() == 404 {
                return Err(ApiError::not_found("S3 object not found"));
            }
            if !resp.status().is_success() {
                return Err(ApiError::internal(format!(
                    "S3 GET failed ({})",
                    resp.status()
                )));
            }
            let bytes = resp.bytes().await.map_err(ApiError::internal)?;
            Ok(bytes.to_vec())
        } else {
            let src = self.local_object_path(s3_key);
            tokio::fs::read(&src)
                .await
                .map_err(|_| ApiError::not_found("Chat attachment file not found on storage"))
        }
    }

    pub async fn delete_object(&self, storage_backend: &str, s3_key: &str) -> Result<(), ApiError> {
        if s3_key.trim().is_empty() {
            return Ok(());
        }
        if storage_backend == "S3" && self.is_remote_s3_configured() {
            let (url, headers) =
                build_sigv4_s3_headers(self, "DELETE", s3_key, None, &[], Utc::now());
            let client = reqwest::Client::new();
            let mut req = client.delete(&url);
            for (k, v) in headers {
                req = req.header(&k, &v);
            }
            if let Ok(resp) = req.send().await {
                let code = resp.status().as_u16();
                if !resp.status().is_success() && code != 404 {
                    tracing::warn!("S3 DELETE returned HTTP {} for key {}", code, s3_key);
                }
            }
        }
        let local_path = self.local_object_path(s3_key);
        if local_path.exists() {
            let _ = tokio::fs::remove_file(&local_path).await;
        }
        Ok(())
    }
}

/// Best-effort server-side HEIC/HEIF -> JPEG preview conversion using `magick`, `convert`, or `ffmpeg`
/// so Chrome/Firefox/Android browsers can display an inline thumbnail of iPhone `.heic` photos.
pub async fn try_convert_heic_to_jpeg_preview(heic_bytes: &[u8]) -> Option<Vec<u8>> {
    let tmp_dir = env::temp_dir();
    let uid = Uuid::new_v4();
    let in_path = tmp_dir.join(format!("nori_heic_{}.heic", uid));
    let out_path = tmp_dir.join(format!("nori_heic_{}.jpg", uid));

    if tokio::fs::write(&in_path, heic_bytes).await.is_err() {
        return None;
    }

    let in_str = in_path.to_string_lossy().to_string();
    let out_str = out_path.to_string_lossy().to_string();

    let mut converted = false;
    for (bin, args) in [
        (
            "heif-convert",
            vec!["-q", "84", in_str.as_str(), out_str.as_str()],
        ),
        (
            "magick",
            vec![
                in_str.as_str(),
                "-auto-orient",
                "-resize",
                "1600x1600>",
                "-quality",
                "84",
                out_str.as_str(),
            ],
        ),
        (
            "convert",
            vec![
                in_str.as_str(),
                "-auto-orient",
                "-resize",
                "1600x1600>",
                "-quality",
                "84",
                out_str.as_str(),
            ],
        ),
        (
            "ffmpeg",
            vec!["-y", "-i", in_str.as_str(), "-frames:v", "1", out_str.as_str()],
        ),
    ] {
        if let Ok(status) = tokio::process::Command::new(bin)
            .args(&args)
            .stdout(std::process::Stdio::null())
            .stderr(std::process::Stdio::null())
            .status()
            .await
        {
            if status.success() && out_path.exists() {
                converted = true;
                break;
            }
        }
    }

    let jpeg_opt = if converted {
        tokio::fs::read(&out_path)
            .await
            .ok()
            .filter(|b| b.len() > 2 && b[0] == 0xFF && b[1] == 0xD8)
    } else {
        None
    };

    let _ = tokio::fs::remove_file(&in_path).await;
    let _ = tokio::fs::remove_file(&out_path).await;
    jpeg_opt
}

/// Computes the ISO RFC3339 expiration timestamp (default: `created_at + 60 days` = 2 months).
pub fn compute_chat_file_expires_at(now: chrono::DateTime<Utc>, retention_days: i64) -> String {
    (now + Duration::days(retention_days.max(1))).to_rfc3339()
}

/// Deletes all chat attachments whose `expires_at <= now` (files older than 2 months) from S3 & local bucket,
/// marking them `is_expired_deleted = 1` in PostgreSQL.
pub async fn cleanup_expired_chat_attachments(pool: &PgPool) -> Result<usize, ApiError> {
    let cfg = ChatS3Config::from_env();
    let now_rfc3339 = Utc::now().to_rfc3339();
    let cutoff_fallback = (Utc::now() - Duration::days(cfg.retention_days)).to_rfc3339();

    let expired_rows = crate::db::query(
        "SELECT id, storage_backend, s3_key, preview_s3_key, expires_at, created_at
         FROM chat_attachments
         WHERE is_expired_deleted = 0",
    )
    .fetch_all(pool)
    .await?;

    let mut purged_count = 0usize;
    for r in expired_rows {
        let id: String = r.get("id");
        let backend: String = r.get("storage_backend");
        let s3_key: String = r.get("s3_key");
        let preview_key: String = r.get("preview_s3_key");
        let expires_at: String = r.get("expires_at");
        let created_at: String = r.get("created_at");

        let is_expired = if let Ok(exp_dt) = chrono::DateTime::parse_from_rfc3339(expires_at.trim()) {
            exp_dt.with_timezone(&Utc) <= Utc::now()
        } else if let Ok(cr_dt) = chrono::DateTime::parse_from_rfc3339(created_at.trim()) {
            cr_dt.with_timezone(&Utc) <= Utc::now() - Duration::days(cfg.retention_days)
        } else {
            !expires_at.trim().is_empty() && expires_at.as_str() <= cutoff_fallback.as_str()
        };

        if !is_expired {
            continue;
        }

        let _ = cfg.delete_object(&backend, &s3_key).await;
        if !preview_key.trim().is_empty() {
            let _ = cfg.delete_object(&backend, &preview_key).await;
        }

        crate::db::query(
            "UPDATE chat_attachments
             SET is_expired_deleted = 1, deleted_at = ?
             WHERE id = ?",
        )
        .bind(&now_rfc3339)
        .bind(&id)
        .execute(pool)
        .await?;

        purged_count += 1;
    }

    Ok(purged_count)
}

/// Spawns a background Tokio task that purges chat attachments older than 2 months (60 days)
/// from S3 on startup and every 6 hours.
pub fn spawn_chat_attachment_retention_cleaner(pool: PgPool) {
    tokio::spawn(async move {
        tokio::time::sleep(std::time::Duration::from_secs(10)).await;
        let _ = cleanup_expired_chat_attachments(&pool).await;

        let mut interval = tokio::time::interval(std::time::Duration::from_secs(6 * 3600));
        interval.tick().await;
        loop {
            interval.tick().await;
            match cleanup_expired_chat_attachments(&pool).await {
                Ok(cnt) if cnt > 0 => {
                    tracing::info!(
                        "Purged {} expired (>2 months) chat attachment(s) from S3",
                        cnt
                    );
                }
                _ => {}
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_classify_excel_word_pdf_and_iphone_heic() {
        let fake_bytes = b"hello-attachment-content";
        let xl = validate_and_classify_chat_file("Bang_doi_soat_T12.xlsx", None, fake_bytes).unwrap();
        assert_eq!(xl.category, "EXCEL");
        assert!(!xl.is_heic);

        let wd = validate_and_classify_chat_file("Hop_dong_thue_xe.docx", None, fake_bytes).unwrap();
        assert_eq!(wd.category, "WORD");

        let pdf = validate_and_classify_chat_file("Lich_trinh.PDF", None, fake_bytes).unwrap();
        assert_eq!(pdf.category, "PDF");

        let heic = validate_and_classify_chat_file("IMG_4821.HEIC", Some("application/octet-stream"), fake_bytes).unwrap();
        assert_eq!(heic.category, "IMAGE");
        assert_eq!(heic.content_type, "image/heic");
        assert!(heic.is_heic);

        // Magic byte detection for extensionless iPhone HEIC upload
        let heic_magic = b"\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1heic";
        let magic_res = validate_and_classify_chat_file("iphone_photo", None, heic_magic).unwrap();
        assert!(magic_res.is_heic);
        assert_eq!(magic_res.category, "IMAGE");

        // Disallowed executable rejected
        assert!(validate_and_classify_chat_file("malware.exe", None, fake_bytes).is_err());
    }

    #[test]
    fn test_sigv4_headers_deterministic() {
        let cfg = ChatS3Config {
            bucket: "nori-chat-prod".to_string(),
            region: "ap-southeast-1".to_string(),
            endpoint: "https://s3.ap-southeast-1.amazonaws.com".to_string(),
            access_key_id: "AKIAIOSFODNN7EXAMPLE".to_string(),
            secret_access_key: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY".to_string(),
            key_prefix: "chat-attachments".to_string(),
            retention_days: 60,
            local_root_dir: PathBuf::from("data/s3-bucket"),
        };
        let ts = chrono::DateTime::parse_from_rfc3339("2026-12-21T09:00:00Z")
            .unwrap()
            .with_timezone(&Utc);
        let (url, headers) = build_sigv4_s3_headers(
            &cfg,
            "PUT",
            "chat-attachments/2026/12/ROOM-1/ATT-1_IMG_01.HEIC",
            Some("image/heic"),
            b"sample",
            ts,
        );
        assert_eq!(
            url,
            "https://s3.ap-southeast-1.amazonaws.com/nori-chat-prod/chat-attachments/2026/12/ROOM-1/ATT-1_IMG_01.HEIC"
        );
        assert!(headers.iter().any(|(k, v)| k == "Authorization" && v.starts_with("AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20261221/ap-southeast-1/s3/aws4_request")));
    }
}
