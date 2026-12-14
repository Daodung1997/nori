use argon2::{
    password_hash::{rand_core::OsRng, PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Argon2,
};
use chrono::{Datelike, NaiveDate, Weekday};
use sqlx::{Row, PgPool};

use crate::error::ApiError;

/// Normalize and validate phone number: 9..=11 ASCII digits (MSG-COM-E03)
pub fn normalize_phone(raw: &str) -> Result<String, ApiError> {
    let cleaned: String = raw
        .trim()
        .chars()
        .filter(|c| !matches!(c, ' ' | '-' | '.'))
        .collect();
    if cleaned.len() < 9 || cleaned.len() > 11 || !cleaned.chars().all(|c| c.is_ascii_digit()) {
        return Err(ApiError::bad_request("MSG-COM-E03"));
    }
    Ok(cleaned)
}

/// Normalize and validate email format (MSG-COM-E04)
pub fn normalize_email(raw: &str) -> Result<String, ApiError> {
    let email = raw.trim().to_lowercase();
    let parts: Vec<&str> = email.split('@').collect();
    if parts.len() != 2
        || parts[0].is_empty()
        || parts[1].len() < 3
        || !parts[1].contains('.')
        || email.contains(char::is_whitespace)
    {
        return Err(ApiError::bad_request("MSG-COM-E04"));
    }
    Ok(email)
}

/// BR-AUTH-01 Level-1 Password Standard:
/// 8..=64 characters, no whitespace, at least 1 letter and 1 digit (MSG-AUTH-E05)
pub fn validate_password_level1(pw: &str) -> Result<(), ApiError> {
    let len = pw.chars().count();
    if !(8..=64).contains(&len) || pw.chars().any(char::is_whitespace) {
        return Err(ApiError::bad_request("MSG-AUTH-E05"));
    }
    let has_letter = pw.chars().any(|c| c.is_ascii_alphabetic());
    let has_digit = pw.chars().any(|c| c.is_ascii_digit());
    if !has_letter || !has_digit {
        return Err(ApiError::bad_request("MSG-AUTH-E05"));
    }
    Ok(())
}

pub fn hash_password(pw: &str) -> Result<String, ApiError> {
    let salt = SaltString::generate(&mut OsRng);
    Argon2::default()
        .hash_password(pw.as_bytes(), &salt)
        .map(|h| h.to_string())
        .map_err(ApiError::internal)
}

pub fn verify_password(pw: &str, password_hash: &str) -> bool {
    let Ok(parsed) = PasswordHash::new(password_hash) else {
        return false;
    };
    Argon2::default()
        .verify_password(pw.as_bytes(), &parsed)
        .is_ok()
}

/// Check global uniqueness across all accounts (R01..R05) — BR-AUTH-01
pub async fn ensure_account_unique(
    pool: &PgPool,
    login_id: Option<&str>,
    phone: &str,
    email: &str,
    exclude_account_id: Option<&str>,
) -> Result<(), ApiError> {
    let excl = exclude_account_id.unwrap_or("");

    if let Some(lid) = login_id {
        if !lid.trim().is_empty() {
            let exists: Option<String> = crate::db::query_scalar(
                "SELECT id FROM accounts WHERE UPPER(login_id) = UPPER(?) AND id != ? LIMIT 1",
            )
            .bind(lid.trim())
            .bind(excl)
            .fetch_optional(pool)
            .await?;
            if exists.is_some() {
                return Err(ApiError::conflict("MSG-WEB-E07", "Duplicate login_id"));
            }
        }
    }

    let phone_exists: Option<String> =
        crate::db::query_scalar("SELECT id FROM accounts WHERE phone = ? AND id != ? LIMIT 1")
            .bind(phone)
            .bind(excl)
            .fetch_optional(pool)
            .await?;
    if phone_exists.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E04", "Duplicate phone"));
    }

    let email_exists: Option<String> = crate::db::query_scalar(
        "SELECT id FROM accounts WHERE LOWER(email) = LOWER(?) AND id != ? LIMIT 1",
    )
    .bind(email)
    .bind(excl)
    .fetch_optional(pool)
    .await?;
    if email_exists.is_some() {
        return Err(ApiError::conflict("MSG-WEB-E06", "Duplicate email"));
    }

    Ok(())
}

/// Resolves a branch code (e.g. `HN`, `HP`, `JS`) or branch ID (e.g. `BR-01`) into a valid `branches.id`.
pub async fn resolve_branch_id(
    pool: &PgPool,
    code_or_id: Option<&str>,
) -> Result<String, ApiError> {
    if let Some(raw) = code_or_id {
        let clean = raw.trim();
        if !clean.is_empty() {
            if let Some(id) = crate::db::query_scalar::<_, String>(
                "SELECT id FROM branches WHERE id = ? OR UPPER(code) = UPPER(?) LIMIT 1",
            )
            .bind(clean)
            .bind(clean)
            .fetch_optional(pool)
            .await?
            {
                return Ok(id);
            }
        }
    }
    let fallback: Option<String> =
        crate::db::query_scalar("SELECT id FROM branches ORDER BY id ASC LIMIT 1")
            .fetch_optional(pool)
            .await?;
    Ok(fallback.unwrap_or_else(|| "BR-01".to_string()))
}

/// BR-FLEET-01 License Class Matrix: B2 (1) < C (2) < D (3) < D2 (4) < E (5)
pub fn license_rank(cls: &str) -> u8 {
    match cls.trim().to_uppercase().as_str() {
        "B2" => 1,
        "C" => 2,
        "D" => 3,
        "D2" => 4,
        "E" => 5,
        _ => 0,
    }
}

pub fn suggested_min_license(seats: i64) -> &'static str {
    if seats <= 9 {
        "B2"
    } else if seats <= 16 {
        "D"
    } else {
        "E"
    }
}

pub fn ensure_driver_license(driver_cls: &str, vehicle_min_cls: &str) -> Result<(), ApiError> {
    let d_rank = license_rank(driver_cls);
    let v_rank = license_rank(vehicle_min_cls);
    if d_rank == 0 || v_rank == 0 || d_rank < v_rank {
        return Err(ApiError::bad_request_detail(
            "MSG-WEB-E02",
            format!(
                "Driver license {} < required vehicle min_license {}",
                driver_cls, vehicle_min_cls
            ),
        ));
    }
    Ok(())
}

pub fn parse_date(s: &str) -> Result<NaiveDate, ApiError> {
    NaiveDate::parse_from_str(s.trim(), "%Y-%m-%d")
        .map_err(|_| ApiError::bad_request_detail("MSG-COM-E01", format!("Invalid date: {}", s)))
}

pub fn validate_date_range(start_date: &str, end_date: &str) -> Result<(NaiveDate, NaiveDate), ApiError> {
    let s = parse_date(start_date)?;
    let e = parse_date(end_date)?;
    if e < s {
        return Err(ApiError::bad_request("MSG-WEB-E05"));
    }
    Ok((s, e))
}

pub fn parse_hhmm(s: &str) -> Result<i32, ApiError> {
    let parts: Vec<&str> = s.trim().split(':').collect();
    if parts.len() < 2 {
        return Err(ApiError::bad_request_detail("MSG-COM-E01", "Invalid HH:MM"));
    }
    let h: i32 = parts[0]
        .parse()
        .map_err(|_| ApiError::bad_request("MSG-COM-E01"))?;
    let m: i32 = parts[1]
        .parse()
        .map_err(|_| ApiError::bad_request("MSG-COM-E01"))?;
    if !(0..=23).contains(&h) || !(0..=59).contains(&m) {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    }
    Ok(h * 60 + m)
}

pub fn weekday_code(d: NaiveDate) -> &'static str {
    match d.weekday() {
        Weekday::Mon => "mon",
        Weekday::Tue => "tue",
        Weekday::Wed => "wed",
        Weekday::Thu => "thu",
        Weekday::Fri => "fri",
        Weekday::Sat => "sat",
        Weekday::Sun => "sun",
    }
}

pub fn dates_between(start: NaiveDate, end: NaiveDate) -> Vec<NaiveDate> {
    let mut out = Vec::new();
    let mut cur = start;
    while cur <= end {
        out.push(cur);
        let Some(next) = cur.succ_opt() else {
            break;
        };
        cur = next;
    }
    out
}

/// Validate a date against contract validity range and operating weekdays (MSG-CUS-E02)
pub fn validate_within_contract(
    date: NaiveDate,
    contract_start: &str,
    contract_end: &str,
    operating_weekdays_csv: Option<&str>,
) -> Result<(), ApiError> {
    let cs = parse_date(contract_start)?;
    let ce = parse_date(contract_end)?;
    if date < cs || date > ce {
        return Err(ApiError::bad_request("MSG-CUS-E02"));
    }
    if let Some(csv) = operating_weekdays_csv {
        if !csv.trim().is_empty() {
            let allowed: Vec<String> = csv
                .split(',')
                .map(|w| w.trim().to_lowercase())
                .filter(|w| !w.is_empty())
                .collect();
            if !allowed.is_empty() && !allowed.iter().any(|w| w == weekday_code(date)) {
                return Err(ApiError::bad_request("MSG-CUS-E02"));
            }
        }
    }
    Ok(())
}

/// BR-SALES-01 Monthly Booking Code Generator:
/// Prefix `CT` (contract fixed trips) or `BK` (spot/shared/walk-in/draft).
/// Sequence resets to `0001` every YYMM based on `start_date`.
pub async fn next_booking_no(
    pool: &PgPool,
    prefix: &str,
    start_date: &str,
) -> Result<String, ApiError> {
    let d = parse_date(start_date)?;
    let yymm = format!("{:02}{:02}", d.year() % 100, d.month());

    crate::db::query(
        "INSERT INTO booking_sequences (prefix, yymm, last_seq) VALUES (?, ?, 1)
         ON CONFLICT(prefix, yymm) DO UPDATE SET last_seq = last_seq + 1",
    )
    .bind(prefix)
    .bind(&yymm)
    .execute(pool)
    .await?;

    let seq: i64 = crate::db::query_scalar(
        "SELECT last_seq FROM booking_sequences WHERE prefix = ? AND yymm = ?",
    )
    .bind(prefix)
    .bind(&yymm)
    .fetch_one(pool)
    .await?;

    Ok(format!("{}-{}-{:04}", prefix, yymm, seq))
}

/// BR-BOOK-01 & Q-02 Comprehensive Conflict Checker:
/// Verifies vehicle maintenance, driver leave (ALL/AM/PM), and overlapping confirmed bookings
/// (accounting for dynamic `turnaround_buffer_minutes` and excluding Monthly-Off dates).
pub async fn check_dispatch_conflicts(
    pool: &PgPool,
    vehicle_id: Option<&str>,
    driver_id: Option<&str>,
    start_date: &str,
    end_date: &str,
    start_time: &str,
    end_time: &str,
    exclude_booking_id: Option<&str>,
) -> Result<(), ApiError> {
    let (sd, ed) = validate_date_range(start_date, end_date)?;
    let req_start_min = parse_hhmm(start_time)?;
    let req_end_min = parse_hhmm(end_time)?;
    if req_end_min <= req_start_min {
        return Err(ApiError::bad_request_detail(
            "MSG-WEB-E05",
            "end_time must be after start_time",
        ));
    }

    // Dynamic turnaround buffer from Q-02 system_configs (default 0 minutes)
    let buffer_min: i32 = crate::db::query_scalar::<_, String>(
        "SELECT config_value FROM system_configs WHERE config_key = 'turnaround_buffer_minutes'",
    )
    .fetch_optional(pool)
    .await?
    .and_then(|v| v.parse::<i32>().ok())
    .unwrap_or(0);

    let excl = exclude_booking_id.unwrap_or("");

    // 1. Check license compatibility if both vehicle and driver are specified
    if let (Some(vid), Some(did)) = (vehicle_id, driver_id) {
        let veh_min: Option<String> =
            crate::db::query_scalar("SELECT min_license FROM vehicles WHERE id = ?")
                .bind(vid)
                .fetch_optional(pool)
                .await?;
        let drv_cls: Option<String> =
            crate::db::query_scalar("SELECT license_class FROM driver_profiles WHERE id = ?")
                .bind(did)
                .fetch_optional(pool)
                .await?;
        if let (Some(vmin), Some(dcls)) = (veh_min, drv_cls) {
            ensure_driver_license(&dcls, &vmin)?;
        }
    }

    // 2. Check Vehicle Maintenance periods
    if let Some(vid) = vehicle_id {
        let maint_hit: Option<String> = crate::db::query_scalar(
            "SELECT maint_type FROM vehicle_maintenance_periods
             WHERE vehicle_id = ? AND NOT (to_date < ? OR from_date > ?) LIMIT 1",
        )
        .bind(vid)
        .bind(start_date)
        .bind(end_date)
        .fetch_optional(pool)
        .await?;
        if let Some(mtype) = maint_hit {
            return Err(ApiError::conflict(
                "MSG-WEB-E01",
                format!("Vehicle {} locked for maintenance ({})", vid, mtype),
            ));
        }
    }

    // 3. Check Driver Leave periods (ALL: 00:00-23:59, AM: 00:00-12:00, PM: 12:00-23:59)
    if let Some(did) = driver_id {
        let leaves = crate::db::query(
            "SELECT session, leave_type FROM driver_leave_periods
             WHERE driver_id = ? AND NOT (to_date < ? OR from_date > ?)",
        )
        .bind(did)
        .bind(start_date)
        .bind(end_date)
        .fetch_all(pool)
        .await?;

        for row in leaves {
            let session: String = row.get("session");
            let (lv_start, lv_end) = match session.as_str() {
                "AM" => (0, 12 * 60),
                "PM" => (12 * 60, 24 * 60),
                _ => (0, 24 * 60),
            };
            if req_start_min < lv_end && req_end_min > lv_start {
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    format!("Driver {} is on leave ({})", did, session),
                ));
            }
        }
    }

    // 4. Check overlapping active bookings day by day (excluding Monthly-Off dates & Drafts)
    if vehicle_id.is_none() && driver_id.is_none() {
        return Ok(());
    }

    let candidates = crate::db::query(
        "SELECT id, booking_no, vehicle_id, driver_id, start_date, end_date, start_time, end_time
         FROM bookings
         WHERE id != ?
           AND status IN ('CONFIRMED', 'SUB_ASSIGNED')
           AND NOT (end_date < ? OR start_date > ?)
           AND (
             (? IS NOT NULL AND vehicle_id = ?)
             OR (? IS NOT NULL AND driver_id = ?)
           )",
    )
    .bind(excl)
    .bind(start_date)
    .bind(end_date)
    .bind(vehicle_id)
    .bind(vehicle_id)
    .bind(driver_id)
    .bind(driver_id)
    .fetch_all(pool)
    .await?;

    for day in dates_between(sd, ed) {
        let day_str = day.format("%Y-%m-%d").to_string();
        for cand in &candidates {
            let c_start_date: String = cand.get("start_date");
            let c_end_date: String = cand.get("end_date");
            if day_str < c_start_date || day_str > c_end_date {
                continue;
            }

            // Skip if candidate vehicle was reported Monthly-Off on this day (BR-POOL-01)
            let c_vid: Option<String> = cand.get("vehicle_id");
            if let Some(ref cv) = c_vid {
                let is_off: Option<String> = crate::db::query_scalar(
                    "SELECT id FROM monthly_off_schedules WHERE vehicle_id = ? AND off_date = ? LIMIT 1",
                )
                .bind(cv)
                .bind(&day_str)
                .fetch_optional(pool)
                .await?;
                if is_off.is_some() {
                    continue;
                }
            }

            let c_st: String = cand.get("start_time");
            let c_et: String = cand.get("end_time");
            let c_start_min = parse_hhmm(&c_st).unwrap_or(0);
            let c_end_min = parse_hhmm(&c_et).unwrap_or(24 * 60);

            if req_start_min < (c_end_min + buffer_min) && (req_end_min + buffer_min) > c_start_min
            {
                let bno: String = cand.get("booking_no");
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    format!("Time conflict with booking {} on {}", bno, day_str),
                ));
            }
        }
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        dates_between, ensure_driver_license, hash_password, license_rank, normalize_email,
        normalize_phone, parse_date, parse_hhmm, suggested_min_license, validate_date_range,
        validate_password_level1, validate_within_contract, verify_password, weekday_code,
    };

    #[test]
    fn phone_normalization_enforces_9_to_11_digits() {
        assert_eq!(normalize_phone("091-234.5678").unwrap(), "0912345678");
        assert_eq!(normalize_phone(" 090 123 456 ").unwrap(), "090123456");
        assert_eq!(normalize_phone("01234567890").unwrap(), "01234567890");
        assert_eq!(normalize_phone("12345678").unwrap_err().code, "MSG-COM-E03");
        assert_eq!(
            normalize_phone("012345678901").unwrap_err().code,
            "MSG-COM-E03"
        );
        assert_eq!(
            normalize_phone("0912abc678").unwrap_err().code,
            "MSG-COM-E03"
        );
    }

    #[test]
    fn email_normalization_lowercases_and_validates_format() {
        assert_eq!(
            normalize_email("  Tanaka@Sakura-VN.co.jp ").unwrap(),
            "tanaka@sakura-vn.co.jp"
        );
        assert_eq!(normalize_email("invalid-email").unwrap_err().code, "MSG-COM-E04");
        assert_eq!(normalize_email("a@b").unwrap_err().code, "MSG-COM-E04");
        assert_eq!(normalize_email("a b@c.com").unwrap_err().code, "MSG-COM-E04");
    }

    #[test]
    fn password_policy_and_argon2_hashing() {
        assert!(validate_password_level1("Nori@2026").is_ok());
        assert!(validate_password_level1("Nori2026").is_ok());
        assert_eq!(
            validate_password_level1("Short1").unwrap_err().code,
            "MSG-AUTH-E05"
        );
        assert_eq!(
            validate_password_level1("NoDigitsHere").unwrap_err().code,
            "MSG-AUTH-E05"
        );
        assert_eq!(
            validate_password_level1("123456789").unwrap_err().code,
            "MSG-AUTH-E05"
        );
        assert_eq!(
            validate_password_level1("Has Space123").unwrap_err().code,
            "MSG-AUTH-E05"
        );

        let hashed = hash_password("Nori@2026").expect("hash password");
        assert!(verify_password("Nori@2026", &hashed));
        assert!(!verify_password("Wrong@2026", &hashed));
    }

    #[test]
    fn license_hierarchy_and_seat_suggestions() {
        assert!(license_rank("B2") < license_rank("C"));
        assert!(license_rank("C") < license_rank("D"));
        assert!(license_rank("D") < license_rank("D2"));
        assert!(license_rank("D2") < license_rank("E"));

        assert_eq!(suggested_min_license(4), "B2");
        assert_eq!(suggested_min_license(7), "B2");
        assert_eq!(suggested_min_license(16), "D");
        assert_eq!(suggested_min_license(29), "E");

        assert!(ensure_driver_license("E", "B2").is_ok());
        assert!(ensure_driver_license("D", "D").is_ok());
        assert_eq!(
            ensure_driver_license("B2", "E").unwrap_err().code,
            "MSG-WEB-E02"
        );
    }

    #[test]
    fn date_time_and_contract_operating_window_validation() {
        let (s, e) = validate_date_range("2026-12-07", "2026-12-09").unwrap();
        assert_eq!(dates_between(s, e).len(), 3);
        assert_eq!(weekday_code(s), "mon");
        assert_eq!(
            validate_date_range("2026-12-10", "2026-12-07").unwrap_err().code,
            "MSG-WEB-E05"
        );

        assert_eq!(parse_hhmm("08:30").unwrap(), 510);
        assert!(parse_hhmm("25:00").is_err());

        let mon = parse_date("2026-12-07").unwrap();
        let sun = parse_date("2026-12-13").unwrap();
        assert!(validate_within_contract(
            mon,
            "2026-01-01",
            "2026-12-31",
            Some("mon,tue,wed,thu,fri")
        )
        .is_ok());
        assert_eq!(
            validate_within_contract(
                sun,
                "2026-01-01",
                "2026-12-31",
                Some("mon,tue,wed,thu,fri")
            )
            .unwrap_err()
            .code,
            "MSG-CUS-E02"
        );
    }
}
