use std::sync::OnceLock;

use aes_gcm::{
    aead::{Aead, KeyInit, Payload},
    Aes256Gcm, Nonce,
};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use hmac::{Hmac, Mac};
use rand::RngCore;
use sha2::Sha256;
use sqlx::{PgPool, Row};

use crate::error::ApiError;

type HmacSha256 = Hmac<Sha256>;

const ENC_PREFIX: &str = "enc:v1:";
const ENC_AAD: &[u8] = b"nori:vault:v1";
const BIDX_PREFIX: &str = "bidx:v1:";
const LAST4_BIDX_PREFIX: &str = "l4:v1:";
const OTP_HASH_PREFIX: &str = "otp:v1:";

/// Sensitive `system_configs` keys that MUST always be encrypted with AES-256-GCM at rest.
pub const SECRET_SYSTEM_CONFIG_KEYS: &[&str] = &[
    "map_engine_vietmap_api_key",
    "map_engine_google_maps_api_key",
    "map_engine_google_routes_api_key",
    "ocr_gemini_api_key",
    "ocr_openai_api_key",
    "ocr_ocrspace_api_key",
];

struct CryptoVaultKeys {
    aead_key: [u8; 32],
    legacy_aead_keys: Vec<[u8; 32]>,
    phone_bidx_key: [u8; 32],
    phone_last4_bidx_key: [u8; 32],
    pepper_key: [u8; 32],
}

static VAULT_KEYS: OnceLock<CryptoVaultKeys> = OnceLock::new();

fn derive_subkey(root_secret: &[u8], domain_label: &[u8]) -> [u8; 32] {
    let mut mac = <HmacSha256 as Mac>::new_from_slice(root_secret)
        .expect("HMAC-SHA256 accepts arbitrary key length");
    mac.update(domain_label);
    let bytes = mac.finalize().into_bytes();
    let mut out = [0u8; 32];
    out.copy_from_slice(&bytes);
    out
}

/// Normalizes a PostgreSQL/Neon connection URL (`?sslmode=...` stripped, `-pooler.` collapsed to `.`)
/// so Local Dev and Cloud Render instances sharing the same Neon database derive identical vault subkeys
/// even when `JWT_SECRET` differs across hosts (`generateValue: true`) and `NORI_MASTER_ENCRYPTION_KEY` is unset.
fn normalized_shared_db_vault_seed() -> Option<String> {
    let raw = std::env::var("DATABASE_URL").ok()?;
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    let without_query = trimmed.split('?').next().unwrap_or(trimmed).trim_end_matches('/');
    let collapsed = without_query.replace("-pooler.", ".");
    Some(format!("nori:shared-db-vault:v1:{collapsed}"))
}

fn build_vault_keys(fallback_jwt_secret: Option<&str>) -> CryptoVaultKeys {
    let explicit_master = std::env::var("NORI_MASTER_ENCRYPTION_KEY")
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());

    let jwt_candidate = fallback_jwt_secret
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToOwned::to_owned)
        .or_else(|| {
            std::env::var("JWT_SECRET")
                .ok()
                .map(|s| s.trim().to_string())
                .filter(|s| !s.is_empty())
        });

    let master = explicit_master
        .or_else(normalized_shared_db_vault_seed)
        .or_else(|| jwt_candidate.clone())
        .unwrap_or_else(|| "nori-v02-default-dev-vault-key-change-in-prod".to_string());

    let root = master.as_bytes();
    let aead_key = derive_subkey(root, b"nori:v1:aes-256-gcm:field-and-secret-vault");

    let mut legacy_aead_keys = Vec::new();
    if let Some(jwt_sec) = jwt_candidate {
        let jwt_aead = derive_subkey(
            jwt_sec.as_bytes(),
            b"nori:v1:aes-256-gcm:field-and-secret-vault",
        );
        if jwt_aead != aead_key {
            legacy_aead_keys.push(jwt_aead);
        }
    }

    CryptoVaultKeys {
        aead_key,
        legacy_aead_keys,
        phone_bidx_key: derive_subkey(root, b"nori:v1:hmac-sha256:phone-exact-blind-index"),
        phone_last4_bidx_key: derive_subkey(root, b"nori:v1:hmac-sha256:phone-last4-blind-index"),
        pepper_key: derive_subkey(root, b"nori:v1:hmac-sha256:password-and-otp-pepper"),
    }
}

/// Initializes the global cryptographic vault keys at server startup.
pub fn init_crypto_vault(jwt_secret: &str) {
    let _ = VAULT_KEYS.get_or_init(|| build_vault_keys(Some(jwt_secret)));
}

fn vault_keys() -> &'static CryptoVaultKeys {
    VAULT_KEYS.get_or_init(|| build_vault_keys(None))
}

pub fn is_encrypted_value(raw: &str) -> bool {
    raw.trim().starts_with(ENC_PREFIX)
}

pub fn is_secret_system_config_key(key: &str) -> bool {
    let k = key.trim().to_lowercase();
    SECRET_SYSTEM_CONFIG_KEYS
        .iter()
        .any(|cand| cand.eq_ignore_ascii_case(&k))
        || k.ends_with("_api_key")
        || k.ends_with("_secret")
}

fn try_decrypt_with_key(aead_key: &[u8; 32], nonce_bytes: &[u8], ct_bytes: &[u8]) -> Option<String> {
    let cipher = Aes256Gcm::new_from_slice(aead_key).ok()?;
    let nonce = Nonce::from_slice(nonce_bytes);
    let plain_bytes = cipher
        .decrypt(
            nonce,
            Payload {
                msg: ct_bytes,
                aad: ENC_AAD,
            },
        )
        .ok()?;
    String::from_utf8(plain_bytes).ok()
}

pub fn is_encrypted_with_active_key(stored: &str) -> bool {
    let trimmed = stored.trim();
    let Some(rest) = trimmed.strip_prefix(ENC_PREFIX) else {
        return false;
    };
    let Some((nonce_b64, ct_b64)) = rest.split_once(':') else {
        return false;
    };
    let Ok(nonce_bytes) = URL_SAFE_NO_PAD.decode(nonce_b64) else {
        return false;
    };
    if nonce_bytes.len() != 12 {
        return false;
    }
    let Ok(ct_bytes) = URL_SAFE_NO_PAD.decode(ct_b64) else {
        return false;
    };
    try_decrypt_with_key(&vault_keys().aead_key, &nonce_bytes, &ct_bytes).is_some()
}

/// Encrypts a sensitive string (API key, SMTP password, phone number, or password hash)
/// using NIST AES-256-GCM with a random 96-bit nonce and authenticated AAD.
/// Empty strings remain empty (`""`); values already encrypted with the active key are returned as-is,
/// while values encrypted with a legacy host key are transparently re-encrypted under the active key.
pub fn encrypt_secret(plaintext: &str) -> Result<String, ApiError> {
    let trimmed = plaintext.trim();
    if trimmed.is_empty() {
        return Ok(String::new());
    }
    if is_encrypted_with_active_key(trimmed) {
        return Ok(trimmed.to_string());
    }
    let effective_plain = if trimmed.starts_with(ENC_PREFIX) {
        let unwrapped = decrypt_secret(trimmed);
        if unwrapped.is_empty() {
            return Ok(trimmed.to_string());
        }
        unwrapped
    } else {
        trimmed.to_string()
    };

    let keys = vault_keys();
    let cipher = Aes256Gcm::new_from_slice(&keys.aead_key).map_err(ApiError::internal)?;

    let mut nonce_bytes = [0u8; 12];
    rand::rngs::OsRng.fill_bytes(&mut nonce_bytes);
    let nonce = Nonce::from_slice(&nonce_bytes);

    let ciphertext = cipher
        .encrypt(
            nonce,
            Payload {
                msg: effective_plain.as_bytes(),
                aad: ENC_AAD,
            },
        )
        .map_err(|_| ApiError::internal("AES-256-GCM encryption failed"))?;

    let nonce_b64 = URL_SAFE_NO_PAD.encode(nonce_bytes);
    let ct_b64 = URL_SAFE_NO_PAD.encode(ciphertext);
    Ok(format!("{}{}:{}", ENC_PREFIX, nonce_b64, ct_b64))
}

/// Transparently decrypts an `enc:v1:<nonce>:<ciphertext_tag>` value back into UTF-8 plaintext.
/// If the input is not encrypted (e.g. empty or legacy plaintext row prior to migration),
/// returns the input unchanged.
pub fn decrypt_secret(stored: &str) -> String {
    let trimmed = stored.trim();
    let Some(rest) = trimmed.strip_prefix(ENC_PREFIX) else {
        return stored.to_string();
    };
    let Some((nonce_b64, ct_b64)) = rest.split_once(':') else {
        return String::new();
    };
    let Ok(nonce_bytes) = URL_SAFE_NO_PAD.decode(nonce_b64) else {
        return String::new();
    };
    if nonce_bytes.len() != 12 {
        return String::new();
    }
    let Ok(ct_bytes) = URL_SAFE_NO_PAD.decode(ct_b64) else {
        return String::new();
    };

    let keys = vault_keys();
    if let Some(plain) = try_decrypt_with_key(&keys.aead_key, &nonce_bytes, &ct_bytes) {
        return plain;
    }
    for legacy_key in &keys.legacy_aead_keys {
        if let Some(plain) = try_decrypt_with_key(legacy_key, &nonce_bytes, &ct_bytes) {
            return plain;
        }
    }
    String::new()
}

pub fn encrypt_phone(phone: &str) -> Result<String, ApiError> {
    encrypt_secret(phone)
}

pub fn decrypt_phone(stored: &str) -> String {
    decrypt_secret(stored)
}

pub fn decrypt_opt_phone(stored: Option<String>) -> Option<String> {
    stored.map(|s| decrypt_phone(&s))
}

/// Returns `true` when a JSON object property name represents a secret credential
/// (API key, SMTP password, password hash, secret token) that must NEVER be unwrapped into plaintext JSON.
pub fn is_secret_json_field_name(field_name: &str) -> bool {
    let k = field_name.trim().to_ascii_lowercase();
    if is_secret_system_config_key(&k) {
        return true;
    }
    k.contains("api_key")
        || k.contains("apikey")
        || k.contains("password")
        || k.contains("secret")
        || k.contains("token_hash")
}

/// Recursively unwraps any accidental `enc:v1:...` ciphertext in non-secret display fields
/// (such as `phone`, `guestPhone`, `guest_phone`, `driver_phone`, `passenger_phone`) so Web Admin,
/// Customer App, and Driver App ALWAYS render readable callable phone numbers while keeping
/// API keys, passwords, and secrets strictly protected.
pub fn decrypt_display_fields_in_json(value: &mut serde_json::Value) {
    decrypt_json_inner(value, None);
}

fn decrypt_json_inner(value: &mut serde_json::Value, parent_key: Option<&str>) {
    match value {
        serde_json::Value::Object(map) => {
            // Protect `/configs` rows `{ "config_key": "..._api_key", "config_value": "enc:v1:..." }`
            let row_cfg_is_secret = map
                .get("config_key")
                .or_else(|| map.get("key"))
                .and_then(|v| v.as_str())
                .map(is_secret_system_config_key)
                .unwrap_or(false);

            for (k, v) in map.iter_mut() {
                if is_secret_json_field_name(k)
                    || (row_cfg_is_secret && (k == "config_value" || k == "value"))
                {
                    continue;
                }
                decrypt_json_inner(v, Some(k.as_str()));
            }
        }
        serde_json::Value::Array(arr) => {
            for item in arr.iter_mut() {
                decrypt_json_inner(item, parent_key);
            }
        }
        serde_json::Value::String(s) => {
            if let Some(pk) = parent_key {
                if is_secret_json_field_name(pk) {
                    return;
                }
            }
            if is_encrypted_value(s) {
                let plain = decrypt_secret(s);
                if !plain.is_empty() {
                    *s = plain;
                }
            }
        }
        _ => {}
    }
}

fn clean_phone_digits(raw_or_encrypted: &str) -> String {
    let plain = decrypt_phone(raw_or_encrypted);
    plain.chars().filter(|c| c.is_ascii_digit()).collect()
}

/// Computes a deterministic HMAC-SHA256 blind index (`bidx:v1:<32-hex>`) for exact O(1) SQL lookups
/// and uniqueness enforcement on normalized phone numbers without revealing plaintext digits in DB.
pub fn phone_blind_index(raw_or_encrypted: &str) -> String {
    let digits = clean_phone_digits(raw_or_encrypted);
    if digits.is_empty() {
        return String::new();
    }
    let keys = vault_keys();
    let mut mac = <HmacSha256 as Mac>::new_from_slice(&keys.phone_bidx_key)
        .expect("HMAC-SHA256 key slice valid");
    mac.update(digits.as_bytes());
    let digest = mac.finalize().into_bytes();
    format!("{}{}", BIDX_PREFIX, hex::encode(&digest[..16]))
}

/// Computes a deterministic HMAC-SHA256 blind index of the last 4 digits (`l4:v1:<24-hex>`)
/// so operators can still search accounts/customers by last 4 phone digits without plaintext DB storage.
pub fn phone_last4_blind_index(raw_or_encrypted: &str) -> String {
    let digits = clean_phone_digits(raw_or_encrypted);
    if digits.len() < 4 {
        return String::new();
    }
    let last4 = &digits[digits.len() - 4..];
    let keys = vault_keys();
    let mut mac = <HmacSha256 as Mac>::new_from_slice(&keys.phone_last4_bidx_key)
        .expect("HMAC-SHA256 key slice valid");
    mac.update(last4.as_bytes());
    let digest = mac.finalize().into_bytes();
    format!("{}{}", LAST4_BIDX_PREFIX, hex::encode(&digest[..12]))
}

/// Extracts `(exact_phone_bidx, last4_phone_bidx)` search tokens from a free-text query `q`.
pub fn phone_search_blind_tokens(search_query: &str) -> (String, String) {
    let digits: String = search_query
        .chars()
        .filter(|c| c.is_ascii_digit())
        .collect();
    let exact = if (9..=11).contains(&digits.len()) {
        phone_blind_index(&digits)
    } else {
        "__NO_EXACT_PHONE_MATCH__".to_string()
    };
    let last4 = if digits.len() >= 4 {
        phone_last4_blind_index(&digits)
    } else {
        "__NO_LAST4_PHONE_MATCH__".to_string()
    };
    (exact, last4)
}

/// Computes server-peppered password material (`HMAC-SHA256(pepper_key, password)`) prior to Argon2id.
pub fn pepper_password_material(raw_password: &str) -> String {
    let keys = vault_keys();
    let mut mac =
        <HmacSha256 as Mac>::new_from_slice(&keys.pepper_key).expect("HMAC-SHA256 key slice valid");
    mac.update(b"pw:v1:");
    mac.update(raw_password.as_bytes());
    hex::encode(mac.finalize().into_bytes())
}

/// Computes HMAC-SHA256 hash (`otp:v1:<64-hex>`) for 6-digit OTP codes so OTPs are never stored in plaintext.
pub fn hash_otp_code(otp_code: &str) -> String {
    let keys = vault_keys();
    let mut mac =
        <HmacSha256 as Mac>::new_from_slice(&keys.pepper_key).expect("HMAC-SHA256 key slice valid");
    mac.update(b"otp:v1:");
    mac.update(otp_code.trim().as_bytes());
    format!("{}{}", OTP_HASH_PREFIX, hex::encode(mac.finalize().into_bytes()))
}

pub fn constant_time_eq_bytes(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for (x, y) in a.iter().zip(b.iter()) {
        diff |= x ^ y;
    }
    diff == 0
}

pub fn verify_otp_code(submitted_otp: &str, stored_otp: &str) -> bool {
    let clean_sub = submitted_otp.trim();
    let clean_stored = stored_otp.trim();
    if clean_sub.is_empty() || clean_stored.is_empty() {
        return false;
    }
    if clean_stored.starts_with(OTP_HASH_PREFIX) {
        let computed = hash_otp_code(clean_sub);
        constant_time_eq_bytes(computed.as_bytes(), clean_stored.as_bytes())
    } else {
        constant_time_eq_bytes(clean_sub.as_bytes(), clean_stored.as_bytes())
    }
}

/// Adds blind-index columns and partial B-Tree indexes idempotently during DDL migration.
pub async fn ensure_crypto_vault_schema(pool: &PgPool) -> Result<(), ApiError> {
    let ddl = r#"
        ALTER TABLE accounts ADD COLUMN IF NOT EXISTS phone_bidx TEXT;
        ALTER TABLE accounts ADD COLUMN IF NOT EXISTS phone_last4_bidx TEXT;
        ALTER TABLE customer_profiles ADD COLUMN IF NOT EXISTS phone_bidx TEXT;
        ALTER TABLE customer_profiles ADD COLUMN IF NOT EXISTS phone_last4_bidx TEXT;
        ALTER TABLE refresh_tokens ADD COLUMN IF NOT EXISTS login_day_vn TEXT;

        CREATE UNIQUE INDEX IF NOT EXISTS idx_accounts_phone_bidx_unique
          ON accounts (phone_bidx)
          WHERE phone_bidx IS NOT NULL AND phone_bidx != '';

        CREATE INDEX IF NOT EXISTS idx_accounts_phone_last4_bidx
          ON accounts (phone_last4_bidx)
          WHERE phone_last4_bidx IS NOT NULL AND phone_last4_bidx != '';

        CREATE INDEX IF NOT EXISTS idx_customer_profiles_phone_bidx
          ON customer_profiles (phone_bidx)
          WHERE phone_bidx IS NOT NULL AND phone_bidx != '';

        CREATE INDEX IF NOT EXISTS idx_customer_profiles_phone_last4_bidx
          ON customer_profiles (phone_last4_bidx)
          WHERE phone_last4_bidx IS NOT NULL AND phone_last4_bidx != '';
    "#;
    sqlx::raw_sql(ddl).execute(pool).await?;
    Ok(())
}

/// Idempotently encrypts any remaining plaintext phones, password hashes, OTP codes,
/// API keys (`system_configs`), and SMTP passwords (`smtp_settings`) in PostgreSQL at startup
/// using single-roundtrip `UNNEST(...)` batch updates (zero N+1 queries over remote Neon connections).
pub async fn migrate_sensitive_data_at_rest(pool: &PgPool) -> Result<(), ApiError> {
    // 1. system_configs API keys & secrets -> AES-256-GCM (1 batch UPDATE)
    let cfg_rows = sqlx::query(
        "SELECT config_key, config_value
         FROM system_configs
         WHERE config_value != ''",
    )
    .fetch_all(pool)
    .await?;
    let mut cfg_keys = Vec::new();
    let mut cfg_vals = Vec::new();
    for r in cfg_rows {
        let k: String = r.get("config_key");
        let v: String = r.get("config_value");
        if is_secret_system_config_key(&k) && !v.trim().is_empty() && !is_encrypted_with_active_key(&v) {
            cfg_keys.push(k);
            cfg_vals.push(encrypt_secret(&v)?);
        }
    }
    if !cfg_keys.is_empty() {
        sqlx::query(
            "UPDATE system_configs AS t
             SET config_value = u.enc_val
             FROM UNNEST($1::text[], $2::text[]) AS u(cfg_key, enc_val)
             WHERE t.config_key = u.cfg_key",
        )
        .bind(&cfg_keys)
        .bind(&cfg_vals)
        .execute(pool)
        .await?;
    }

    // 2. smtp_settings.smtp_password -> AES-256-GCM
    let smtp_rows = sqlx::query(
        "SELECT id, smtp_password
         FROM smtp_settings
         WHERE smtp_password != ''",
    )
    .fetch_all(pool)
    .await?;
    for r in smtp_rows {
        let id: String = r.get("id");
        let pw: String = r.get("smtp_password");
        if !pw.trim().is_empty() && !is_encrypted_with_active_key(&pw) {
            let enc = encrypt_secret(&pw)?;
            sqlx::query("UPDATE smtp_settings SET smtp_password = $1 WHERE id = $2")
                .bind(&enc)
                .bind(&id)
                .execute(pool)
                .await?;
        }
    }

    // 3. otp_verifications.otp_code -> HMAC-SHA256 (1 batch UPDATE)
    let otp_rows = sqlx::query(
        "SELECT id, otp_code
         FROM otp_verifications
         WHERE otp_code != '' AND otp_code NOT LIKE 'otp:v1:%'",
    )
    .fetch_all(pool)
    .await?;
    if !otp_rows.is_empty() {
        let mut ids = Vec::with_capacity(otp_rows.len());
        let mut hashes = Vec::with_capacity(otp_rows.len());
        for r in otp_rows {
            let id: String = r.get("id");
            let code: String = r.get("otp_code");
            ids.push(id);
            hashes.push(hash_otp_code(&code));
        }
        sqlx::query(
            "UPDATE otp_verifications AS t
             SET otp_code = u.otp_hash
             FROM UNNEST($1::text[], $2::text[]) AS u(id, otp_hash)
             WHERE t.id = u.id",
        )
        .bind(&ids)
        .bind(&hashes)
        .execute(pool)
        .await?;
    }

    // 4. accounts (phone -> AES-256-GCM + phone_bidx + phone_last4_bidx, password_hash -> AES-256-GCM)
    let acc_rows = sqlx::query(
        "SELECT id, phone, password_hash, COALESCE(phone_bidx, '') AS phone_bidx
         FROM accounts",
    )
    .fetch_all(pool)
    .await?;
    if !acc_rows.is_empty() {
        let mut ids = Vec::new();
        let mut enc_phones = Vec::new();
        let mut bidxs = Vec::new();
        let mut l4_bidxs = Vec::new();
        let mut enc_pws = Vec::new();
        for r in acc_rows {
            let id: String = r.get("id");
            let raw_phone: String = r.get("phone");
            let raw_pw_hash: String = r.get("password_hash");
            let cur_bidx: String = r.get("phone_bidx");
            let plain_phone = decrypt_phone(&raw_phone);
            let next_bidx = phone_blind_index(&plain_phone);
            let need_phone = !raw_phone.is_empty() && !is_encrypted_with_active_key(&raw_phone);
            let need_pw = !raw_pw_hash.is_empty() && !is_encrypted_with_active_key(&raw_pw_hash);
            let need_bidx = cur_bidx != next_bidx;
            if need_phone || need_pw || need_bidx {
                ids.push(id);
                bidxs.push(next_bidx);
                l4_bidxs.push(phone_last4_blind_index(&plain_phone));
                enc_phones.push(if need_phone {
                    encrypt_phone(&plain_phone)?
                } else {
                    raw_phone
                });
                enc_pws.push(if need_pw {
                    encrypt_secret(&raw_pw_hash)?
                } else {
                    raw_pw_hash
                });
            }
        }
        if !ids.is_empty() {
            sqlx::query(
                "UPDATE accounts AS t
                 SET phone = u.enc_phone,
                     phone_bidx = NULLIF(u.bidx, ''),
                     phone_last4_bidx = NULLIF(u.l4_bidx, ''),
                     password_hash = u.enc_pw
                 FROM UNNEST($1::text[], $2::text[], $3::text[], $4::text[], $5::text[])
                   AS u(id, enc_phone, bidx, l4_bidx, enc_pw)
                 WHERE t.id = u.id",
            )
            .bind(&ids)
            .bind(&enc_phones)
            .bind(&bidxs)
            .bind(&l4_bidxs)
            .bind(&enc_pws)
            .execute(pool)
            .await?;
        }
    }

    // 5. customer_profiles.phone -> AES-256-GCM + blind indexes (1 batch UPDATE)
    let cp_rows = sqlx::query(
        "SELECT id, phone, COALESCE(phone_bidx, '') AS phone_bidx
         FROM customer_profiles
         WHERE phone != ''",
    )
    .fetch_all(pool)
    .await?;
    if !cp_rows.is_empty() {
        let mut ids = Vec::new();
        let mut enc_phones = Vec::new();
        let mut bidxs = Vec::new();
        let mut l4_bidxs = Vec::new();
        for r in cp_rows {
            let id: String = r.get("id");
            let raw_phone: String = r.get("phone");
            let cur_bidx: String = r.get("phone_bidx");
            let plain_phone = decrypt_phone(&raw_phone);
            let next_bidx = phone_blind_index(&plain_phone);
            let need_phone = !is_encrypted_with_active_key(&raw_phone);
            if need_phone || cur_bidx != next_bidx {
                ids.push(id);
                bidxs.push(next_bidx);
                l4_bidxs.push(phone_last4_blind_index(&plain_phone));
                enc_phones.push(if need_phone {
                    encrypt_phone(&plain_phone)?
                } else {
                    raw_phone
                });
            }
        }
        if !ids.is_empty() {
            sqlx::query(
                "UPDATE customer_profiles AS t
                 SET phone = u.enc_phone,
                     phone_bidx = NULLIF(u.bidx, ''),
                     phone_last4_bidx = NULLIF(u.l4_bidx, '')
                 FROM UNNEST($1::text[], $2::text[], $3::text[], $4::text[])
                   AS u(id, enc_phone, bidx, l4_bidx)
                 WHERE t.id = u.id",
            )
            .bind(&ids)
            .bind(&enc_phones)
            .bind(&bidxs)
            .bind(&l4_bidxs)
            .execute(pool)
            .await?;
        }
    }

    // 6. Auxiliary PII phone columns across operational tables -> AES-256-GCM (1 batch UPDATE per table)
    let aux_tables: &[(&str, &str)] = &[
        ("corporate_member_requests", "phone"),
        ("bookings", "guest_phone"),
        ("customer_calendar_schedules", "passenger_phone"),
        ("driver_checkins", "driver_phone"),
        ("morning_noshow_alerts", "driver_phone"),
    ];
    for (table, col) in aux_tables {
        let select_sql = format!(
            "SELECT id, {col} AS ph FROM {table} WHERE {col} != ''"
        );
        if let Ok(rows) = sqlx::query(&select_sql).fetch_all(pool).await {
            if rows.is_empty() {
                continue;
            }
            let mut ids = Vec::new();
            let mut enc_phs = Vec::new();
            for r in rows {
                let id: String = r.get("id");
                let ph: String = r.get("ph");
                if !is_encrypted_with_active_key(&ph) {
                    let plain = decrypt_phone(&ph);
                    if let Ok(enc) = encrypt_phone(&plain) {
                        ids.push(id);
                        enc_phs.push(enc);
                    }
                }
            }
            if !ids.is_empty() {
                let update_sql = format!(
                    "UPDATE {table} AS t SET {col} = u.enc_ph FROM UNNEST($1::text[], $2::text[]) AS u(id, enc_ph) WHERE t.id = u.id"
                );
                let _ = sqlx::query(&update_sql)
                    .bind(&ids)
                    .bind(&enc_phs)
                    .execute(pool)
                    .await;
            }
        }
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn aes_256_gcm_secret_and_phone_roundtrip_is_authenticated_and_non_deterministic() {
        let plain_key = "AIzaSyDemoGoogleTrafficKey_99887766";
        let enc1 = encrypt_secret(plain_key).expect("encrypt 1");
        let enc2 = encrypt_secret(plain_key).expect("encrypt 2");

        assert!(enc1.starts_with("enc:v1:"));
        assert!(enc2.starts_with("enc:v1:"));
        // Non-deterministic random 96-bit nonce prevents ciphertext correlation
        assert_ne!(enc1, enc2);
        assert!(!enc1.contains("AIzaSy"));

        assert_eq!(decrypt_secret(&enc1), plain_key);
        assert_eq!(decrypt_secret(&enc2), plain_key);
        // Idempotent re-encryption guard
        assert_eq!(encrypt_secret(&enc1).unwrap(), enc1);

        // Tampering with ciphertext tag fails authentication cleanly
        let mut tampered = enc1.clone();
        tampered.push('A');
        assert_eq!(decrypt_secret(&tampered), "");
    }

    #[test]
    fn phone_blind_index_is_deterministic_across_formats_and_ciphertexts() {
        let b1 = phone_blind_index("0912345678");
        let b2 = phone_blind_index("091-234.5678");
        let enc = encrypt_phone("0912345678").unwrap();
        let b3 = phone_blind_index(&enc);

        assert!(b1.starts_with("bidx:v1:"));
        assert_eq!(b1, b2);
        assert_eq!(b1, b3);
        assert!(!b1.contains("0912345678"));

        let l4 = phone_last4_blind_index(&enc);
        assert!(l4.starts_with("l4:v1:"));
        assert_eq!(l4, phone_last4_blind_index("5678"));
    }

    #[test]
    fn otp_hmac_verification_is_constant_time_and_rejects_wrong_codes() {
        let stored = hash_otp_code("482910");
        assert!(stored.starts_with("otp:v1:"));
        assert!(!stored.contains("482910"));
        assert!(verify_otp_code("482910", &stored));
        assert!(verify_otp_code(" 482910 ", &stored));
        assert!(!verify_otp_code("482911", &stored));
    }

    #[test]
    fn json_display_decryption_unwraps_phones_while_preserving_secrets() {
        let enc_phone = encrypt_phone("0912345678").unwrap();
        let enc_api_key = encrypt_secret("AIzaSySecretTrafficKey").unwrap();
        let enc_smtp_pw = encrypt_secret("SmtpAppPass2026").unwrap();

        let mut payload = serde_json::json!({
            "data": {
                "bookings": [{ "guestPhone": enc_phone, "guest_phone": enc_phone }],
                "drivers": [{ "phone": enc_phone }],
                "smtp_password": enc_smtp_pw,
                "vietmap_api_key": enc_api_key,
                "configs": [
                    { "config_key": "map_engine_google_maps_api_key", "config_value": enc_api_key }
                ]
            }
        });

        decrypt_display_fields_in_json(&mut payload);

        assert_eq!(payload["data"]["bookings"][0]["guestPhone"], "0912345678");
        assert_eq!(payload["data"]["bookings"][0]["guest_phone"], "0912345678");
        assert_eq!(payload["data"]["drivers"][0]["phone"], "0912345678");
        // Secrets MUST remain encrypted!
        assert!(payload["data"]["smtp_password"].as_str().unwrap().starts_with("enc:v1:"));
        assert!(payload["data"]["vietmap_api_key"].as_str().unwrap().starts_with("enc:v1:"));
        assert!(payload["data"]["configs"][0]["config_value"].as_str().unwrap().starts_with("enc:v1:"));
    }
}
