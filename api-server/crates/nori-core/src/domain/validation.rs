use argon2::{
    password_hash::{rand_core::OsRng, PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Argon2,
};
use chrono::{Datelike, NaiveDate, Weekday};
use sqlx::{Row, PgPool};

use crate::error::ApiError;

/// Normalize and validate phone number: 9..=11 ASCII digits (MSG-COM-E03)
pub fn normalize_phone(raw: &str) -> Result<String, ApiError> {
    let plain = crate::domain::crypto_vault::decrypt_phone(raw);
    let cleaned: String = plain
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

/// Generates a random, unambiguous Level-1 initial password (e.g. `Nori8K4mP2`)
/// when an administrator creates an account without typing a custom initial password.
pub fn generate_initial_password() -> String {
    use rand::Rng;
    const LETTERS: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz";
    const DIGITS: &[u8] = b"23456789";
    let mut rng = rand::thread_rng();
    let mut suffix = String::with_capacity(6);
    for i in 0..6 {
        let alphabet = if i % 2 == 0 { DIGITS } else { LETTERS };
        let idx = rng.gen_range(0..alphabet.len());
        suffix.push(alphabet[idx] as char);
    }
    format!("Nori{}", suffix)
}

pub fn hash_password(pw: &str) -> Result<String, ApiError> {
    let salt = SaltString::generate(&mut OsRng);
    let peppered = crate::domain::crypto_vault::pepper_password_material(pw);
    let argon_hash = Argon2::default()
        .hash_password(peppered.as_bytes(), &salt)
        .map(|h| format!("pep:v1:{}", h))
        .map_err(ApiError::internal)?;
    crate::domain::crypto_vault::encrypt_secret(&argon_hash)
}

pub fn verify_password(pw: &str, password_hash: &str) -> bool {
    let unwrapped = crate::domain::crypto_vault::decrypt_secret(password_hash);
    if let Some(pep_argon) = unwrapped.strip_prefix("pep:v1:") {
        let Ok(parsed) = PasswordHash::new(pep_argon) else {
            return false;
        };
        let peppered = crate::domain::crypto_vault::pepper_password_material(pw);
        Argon2::default()
            .verify_password(peppered.as_bytes(), &parsed)
            .is_ok()
    } else {
        let Ok(parsed) = PasswordHash::new(&unwrapped) else {
            return false;
        };
        Argon2::default()
            .verify_password(pw.as_bytes(), &parsed)
            .is_ok()
    }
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

    let plain_phone = crate::domain::crypto_vault::decrypt_phone(phone);
    let bidx = crate::domain::crypto_vault::phone_blind_index(&plain_phone);
    let phone_exists: Option<String> = crate::db::query_scalar(
        "SELECT id FROM accounts
         WHERE ((? != '' AND phone_bidx = ?) OR phone = ?) AND id != ?
         LIMIT 1",
    )
    .bind(&bidx)
    .bind(&bidx)
    .bind(&plain_phone)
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

    let seq: i64 = crate::db::query_scalar(
        "INSERT INTO booking_sequences (prefix, yymm, last_seq) VALUES (?, ?, 1)
         ON CONFLICT (prefix, yymm) DO UPDATE SET last_seq = booking_sequences.last_seq + 1
         RETURNING last_seq",
    )
    .bind(prefix)
    .bind(&yymm)
    .fetch_one(pool)
    .await?;

    Ok(format!("{}-{}-{:04}", prefix, yymm, seq))
}

/// Atomically reserves `count` consecutive monthly booking codes (`CT-YYMM-XXXX` / `BK-YYMM-XXXX`)
/// in a single round-trip instead of N sequential sequence queries.
pub async fn next_booking_nos_batch(
    pool: &PgPool,
    prefix: &str,
    start_date: &str,
    count: usize,
) -> Result<Vec<String>, ApiError> {
    if count == 0 {
        return Ok(Vec::new());
    }
    let d = parse_date(start_date)?;
    let yymm = format!("{:02}{:02}", d.year() % 100, d.month());
    let cnt = count as i64;

    let end_seq: i64 = crate::db::query_scalar(
        "INSERT INTO booking_sequences (prefix, yymm, last_seq) VALUES (?, ?, ?)
         ON CONFLICT (prefix, yymm) DO UPDATE SET last_seq = booking_sequences.last_seq + ?
         RETURNING last_seq",
    )
    .bind(prefix)
    .bind(&yymm)
    .bind(cnt)
    .bind(cnt)
    .fetch_one(pool)
    .await?;

    let start_seq = (end_seq - cnt + 1).max(1);
    Ok((start_seq..=end_seq)
        .map(|seq| format!("{}-{}-{:04}", prefix, yymm, seq))
        .collect())
}

#[derive(Debug, Clone, Default)]
pub struct BookingConflictParams<'a> {
    pub vehicle_id: Option<&'a str>,
    pub driver_id: Option<&'a str>,
    pub customer_profile_id: Option<&'a str>,
    pub requester_account_id: Option<&'a str>,
    pub passenger_name: Option<&'a str>,
    pub is_walk_in: bool,
    pub guest_phone: Option<&'a str>,
    pub contract_id: Option<&'a str>,
    pub rental_type: Option<&'a str>,
    pub start_date: &'a str,
    pub end_date: &'a str,
    pub start_time: &'a str,
    pub end_time: &'a str,
    pub exclude_booking_id: Option<&'a str>,
    pub exclude_calendar_id: Option<&'a str>,
}

#[derive(Debug, Clone)]
pub struct PassengerConflictInfo {
    pub booking_no: String,
    pub date: String,
    pub start_time: String,
    pub end_time: String,
    pub passenger_name: String,
    pub status: String,
}

#[derive(Debug, Clone)]
pub struct CustomerMonthlyOffConflictInfo {
    pub contract_id: String,
    pub customer_name: String,
    pub date: String,
    pub plate_no: String,
}

/// Checks whether the target contract / dedicated customer account has reported Monthly-Off (`🏖️ Báo nghỉ`)
/// on any date within `[start_date, end_date]`.
/// Note: Borrowing a Monthly-Off car for a DIFFERENT customer/contract (Spot / BU Pool) is allowed;
/// this only blocks scheduling a trip FOR the customer/contract that reported off on that day.
pub async fn detect_customer_monthly_off_conflict(
    pool: &PgPool,
    contract_id: Option<&str>,
    customer_profile_id: Option<&str>,
    requester_account_id: Option<&str>,
    start_date: &str,
    end_date: &str,
) -> Result<Option<CustomerMonthlyOffConflictInfo>, ApiError> {
    let _ = validate_date_range(start_date, end_date)?;
    let cid = contract_id.map(str::trim).filter(|s| !s.is_empty());
    let cprof = customer_profile_id.map(str::trim).filter(|s| !s.is_empty());
    let req_acc = requester_account_id.map(str::trim).filter(|s| !s.is_empty());

    if let Some(c_id) = cid {
        let hit = crate::db::query(
            "SELECT mo.off_date,
                    COALESCE(mo.contract_id, ct.id) AS contract_id,
                    COALESCE(cp.name, ct.name, c_id_tbl.id) AS customer_name,
                    COALESCE(v.plate_no, mo.vehicle_id, '') AS plate_no
             FROM contracts ct
             JOIN (SELECT ? AS id) c_id_tbl ON c_id_tbl.id = ct.id
             LEFT JOIN customer_profiles cp ON cp.id = ct.customer_profile_id
             JOIN monthly_off_schedules mo
               ON mo.off_date >= ? AND mo.off_date <= ?
              AND (mo.contract_id = ct.id OR (UPPER(ct.rental_model) = 'FIXED' AND ct.paired_vehicle_id IS NOT NULL AND mo.vehicle_id = ct.paired_vehicle_id))
             LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, mo.vehicle_id)
             WHERE UPPER(ct.rental_model) = 'FIXED'
             ORDER BY mo.off_date ASC
             LIMIT 1",
        )
        .bind(c_id)
        .bind(start_date)
        .bind(end_date)
        .fetch_optional(pool)
        .await?;

        if let Some(r) = hit {
            return Ok(Some(CustomerMonthlyOffConflictInfo {
                contract_id: r.get("contract_id"),
                customer_name: r.get("customer_name"),
                date: r.get("off_date"),
                plate_no: r.get("plate_no"),
            }));
        }
        return Ok(None);
    }

    let Some(cp_id) = cprof else {
        return Ok(None);
    };

    // If requester_account_id is explicitly bound to a FIXED contract on Monthly-Off, flag it;
    // or if this customer ONLY has FIXED contract(s) (no SHARED/SPOT contract) and its FIXED contract is on Monthly-Off.
    let non_fixed_cnt: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM contracts
         WHERE customer_profile_id = ? AND UPPER(rental_model) != 'FIXED'
           AND NOT (end_date < ? OR start_date > ?)",
    )
    .bind(cp_id)
    .bind(start_date)
    .bind(end_date)
    .fetch_one(pool)
    .await
    .unwrap_or(0);

    let hit = crate::db::query(
        "SELECT mo.off_date,
                ct.id AS contract_id,
                COALESCE(cp.name, ct.name) AS customer_name,
                COALESCE(v.plate_no, mo.vehicle_id, '') AS plate_no
         FROM contracts ct
         LEFT JOIN customer_profiles cp ON cp.id = ct.customer_profile_id
         JOIN monthly_off_schedules mo
           ON mo.off_date >= ? AND mo.off_date <= ?
          AND (mo.contract_id = ct.id OR (ct.paired_vehicle_id IS NOT NULL AND mo.vehicle_id = ct.paired_vehicle_id))
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, mo.vehicle_id)
         WHERE ct.customer_profile_id = ?
           AND UPPER(ct.rental_model) = 'FIXED'
           AND NOT (ct.end_date < ? OR ct.start_date > ?)
           AND (
               ? = 0
               OR (? != '' AND EXISTS (
                   SELECT 1 FROM contract_assigned_accounts caa
                   WHERE caa.contract_id = ct.id AND caa.account_id = ?
               ))
           )
         ORDER BY mo.off_date ASC
         LIMIT 1",
    )
    .bind(start_date)
    .bind(end_date)
    .bind(cp_id)
    .bind(start_date)
    .bind(end_date)
    .bind(non_fixed_cnt)
    .bind(req_acc.unwrap_or(""))
    .bind(req_acc.unwrap_or(""))
    .fetch_optional(pool)
    .await?;

    if let Some(r) = hit {
        return Ok(Some(CustomerMonthlyOffConflictInfo {
            contract_id: r.get("contract_id"),
            customer_name: r.get("customer_name"),
            date: r.get("off_date"),
            plate_no: r.get("plate_no"),
        }));
    }

    Ok(None)
}

pub fn normalize_passenger_key(raw: &str) -> Option<String> {
    let collapsed = raw
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .to_lowercase();
    if collapsed.is_empty()
        || matches!(
            collapsed.as_str(),
            "khách đặt xe" | "khách vãng lai" | "guest" | "walk-in guest"
        )
    {
        None
    } else {
        Some(collapsed)
    }
}

pub fn digits_only_phone(raw: &str) -> Option<String> {
    let plain = crate::domain::crypto_vault::decrypt_phone(raw);
    let digits: String = plain.chars().filter(|c| c.is_ascii_digit()).collect();
    if digits.len() >= 9 {
        Some(digits)
    } else {
        None
    }
}

async fn is_fixed_trip_monthly_off(
    pool: &PgPool,
    rental_type: &str,
    is_substitute_bu: i64,
    vehicle_id: Option<&str>,
    driver_id: Option<&str>,
    day_str: &str,
) -> Result<bool, ApiError> {
    if !rental_type.eq_ignore_ascii_case("FIXED") || is_substitute_bu != 0 {
        return Ok(false);
    }
    let vid = vehicle_id.map(str::trim).filter(|s| !s.is_empty());
    let did = driver_id.map(str::trim).filter(|s| !s.is_empty());
    if vid.is_none() && did.is_none() {
        return Ok(false);
    }
    let hit: Option<String> = crate::db::query_scalar(
        "SELECT id FROM monthly_off_schedules
         WHERE off_date = ?
           AND ((? IS NOT NULL AND vehicle_id = ?) OR (? IS NOT NULL AND driver_id = ?))
         LIMIT 1",
    )
    .bind(day_str)
    .bind(vid)
    .bind(vid)
    .bind(did)
    .bind(did)
    .fetch_optional(pool)
    .await?;
    Ok(hit.is_some())
}

#[allow(clippy::too_many_arguments)]
pub async fn detect_passenger_conflict(
    pool: &PgPool,
    customer_profile_id: Option<&str>,
    requester_account_id: Option<&str>,
    passenger_name: Option<&str>,
    is_walk_in: bool,
    guest_phone: Option<&str>,
    start_date: &str,
    end_date: &str,
    start_time: &str,
    end_time: &str,
    exclude_booking_id: Option<&str>,
) -> Result<Option<PassengerConflictInfo>, ApiError> {
    detect_passenger_conflict_with_cal_exclusion(
        pool,
        customer_profile_id,
        requester_account_id,
        passenger_name,
        is_walk_in,
        guest_phone,
        start_date,
        end_date,
        start_time,
        end_time,
        exclude_booking_id,
        None,
    )
    .await
}

#[allow(clippy::too_many_arguments)]
pub async fn detect_passenger_conflict_with_cal_exclusion(
    pool: &PgPool,
    customer_profile_id: Option<&str>,
    requester_account_id: Option<&str>,
    passenger_name: Option<&str>,
    is_walk_in: bool,
    guest_phone: Option<&str>,
    start_date: &str,
    end_date: &str,
    start_time: &str,
    end_time: &str,
    exclude_booking_id: Option<&str>,
    exclude_calendar_id: Option<&str>,
) -> Result<Option<PassengerConflictInfo>, ApiError> {
    let (sd, ed) = validate_date_range(start_date, end_date)?;
    let req_start_min = parse_hhmm(start_time)?;
    let req_end_min = parse_hhmm(end_time)?;
    if req_end_min <= req_start_min {
        return Ok(None);
    }

    let req_acc = requester_account_id.map(str::trim).filter(|s| !s.is_empty());
    let cprof = customer_profile_id.map(str::trim).filter(|s| !s.is_empty());
    let mut pname_key = passenger_name.and_then(normalize_passenger_key);
    let gphone_key = guest_phone.and_then(digits_only_phone);
    let excl = exclude_booking_id.map(str::trim).unwrap_or("");
    let excl_cal = exclude_calendar_id.map(str::trim).unwrap_or("");

    if let Some(aid) = req_acc {
        if pname_key.is_none() {
            if let Ok(Some(acc_name)) =
                crate::db::query_scalar::<_, String>("SELECT full_name FROM accounts WHERE id = ?")
                    .bind(aid)
                    .fetch_optional(pool)
                    .await
            {
                pname_key = normalize_passenger_key(&acc_name);
            }
        }
    }

    if req_acc.is_none() && cprof.is_none() && pname_key.is_none() && gphone_key.is_none() {
        return Ok(None);
    }

    let cprof_type: Option<String> = if let Some(pid) = cprof {
        crate::db::query_scalar("SELECT profile_type FROM customer_profiles WHERE id = ?")
            .bind(pid)
            .fetch_optional(pool)
            .await?
    } else {
        None
    };

    let candidates = crate::db::query(
        "SELECT b.id, b.booking_no, b.customer_profile_id, b.requester_account_id,
                b.passenger_name, b.is_walk_in, b.guest_phone, b.rental_type,
                b.is_substitute_bu, b.vehicle_id, b.driver_id,
                b.start_date, b.end_date, b.start_time, b.end_time, b.status,
                cp.profile_type AS cand_profile_type
         FROM bookings b
         LEFT JOIN customer_profiles cp ON cp.id = b.customer_profile_id
         WHERE b.id != ?
           AND b.status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB', 'DRAFT', 'PENDING_CORP')
           AND NOT (b.end_date < ? OR b.start_date > ?)",
    )
    .bind(excl)
    .bind(start_date)
    .bind(end_date)
    .fetch_all(pool)
    .await?;

    for day in dates_between(sd, ed) {
        let day_str = day.format("%Y-%m-%d").to_string();
        for cand in &candidates {
            let c_sd: String = cand.get("start_date");
            let c_ed: String = cand.get("end_date");
            if day_str < c_sd || day_str > c_ed {
                continue;
            }

            let c_rtype: String = cand.get("rental_type");
            let c_is_bu: i64 = cand.get("is_substitute_bu");
            let c_vid: Option<String> = cand.get("vehicle_id");
            let c_did: Option<String> = cand.get("driver_id");
            if is_fixed_trip_monthly_off(
                pool,
                &c_rtype,
                c_is_bu,
                c_vid.as_deref(),
                c_did.as_deref(),
                &day_str,
            )
            .await?
            {
                continue;
            }

            let c_st: String = cand.get("start_time");
            let c_et: String = cand.get("end_time");
            let c_start_min = parse_hhmm(&c_st).unwrap_or(0);
            let c_end_min = parse_hhmm(&c_et).unwrap_or(24 * 60);
            if !(req_start_min < c_end_min && req_end_min > c_start_min) {
                continue;
            }

            let c_req_acc = cand
                .get::<Option<String>, _>("requester_account_id")
                .and_then(|s| {
                    let t = s.trim().to_string();
                    if t.is_empty() { None } else { Some(t) }
                });
            let c_cprof = cand
                .get::<Option<String>, _>("customer_profile_id")
                .and_then(|s| {
                    let t = s.trim().to_string();
                    if t.is_empty() { None } else { Some(t) }
                });
            let c_pname_raw: String = cand.get("passenger_name");
            let c_pname_key = normalize_passenger_key(&c_pname_raw);
            let c_gphone_raw: String = cand.get("guest_phone");
            let c_gphone_key = digits_only_phone(&c_gphone_raw);
            let c_walk_in: i64 = cand.get("is_walk_in");
            let c_prof_type: Option<String> = cand.get("cand_profile_type");

            let same_account = match (req_acc, c_req_acc.as_deref()) {
                (Some(a), Some(b)) => a == b,
                _ => false,
            };
            let same_individual_profile = cprof_type.as_deref() == Some("INDIVIDUAL")
                && cprof.is_some()
                && cprof == c_cprof.as_deref();
            let same_named_corp_passenger = cprof.is_some()
                && cprof == c_cprof.as_deref()
                && pname_key.is_some()
                && pname_key == c_pname_key;
            let same_walkin = is_walk_in
                && ((gphone_key.is_some()
                    && gphone_key == c_gphone_key
                    && (c_walk_in != 0 || c_prof_type.as_deref() == Some("INDIVIDUAL")))
                    || (c_walk_in != 0 && pname_key.is_some() && pname_key == c_pname_key));

            if same_account || same_individual_profile || same_named_corp_passenger || same_walkin {
                return Ok(Some(PassengerConflictInfo {
                    booking_no: cand.get("booking_no"),
                    date: day_str,
                    start_time: c_st,
                    end_time: c_et,
                    passenger_name: c_pname_raw,
                    status: cand.get("status"),
                }));
            }
        }
    }

    // Also check customer_calendar_schedules so draft/customer-request/admin form checks
    // immediately detect pre-planned itineraries of the same account or named corporate passenger!
    let cal_cands = crate::db::query(
        "SELECT id, owner_account_id, customer_profile_id, linked_booking_id,
                passenger_name, passenger_phone, schedule_date, start_time, end_time, status
         FROM customer_calendar_schedules
         WHERE status != 'CANCELLED'
           AND id != ?
           AND schedule_date >= ?
           AND schedule_date <= ?
           AND (linked_booking_id IS NULL OR linked_booking_id != ?)",
    )
    .bind(excl_cal)
    .bind(start_date)
    .bind(end_date)
    .bind(excl)
    .fetch_all(pool)
    .await?;

    for cal in &cal_cands {
        let cal_dt: String = cal.get("schedule_date");
        let c_st: String = cal.get("start_time");
        let c_et: String = cal.get("end_time");
        let c_smin = parse_hhmm(&c_st).unwrap_or(0);
        let c_emin = parse_hhmm(&c_et).unwrap_or(24 * 60);
        if !(req_start_min < c_emin && req_end_min > c_smin) {
            continue;
        }

        let c_owner: String = cal.get("owner_account_id");
        let c_cprof = cal
            .get::<Option<String>, _>("customer_profile_id")
            .and_then(|s| {
                let t = s.trim().to_string();
                if t.is_empty() { None } else { Some(t) }
            });
        let c_pname_raw: String = cal.get("passenger_name");
        let c_pname_key = normalize_passenger_key(&c_pname_raw);
        let c_phone_raw: String = cal.get("passenger_phone");
        let c_phone_key = digits_only_phone(&c_phone_raw);

        let same_account = req_acc == Some(c_owner.as_str());
        let same_individual_profile = cprof_type.as_deref() == Some("INDIVIDUAL")
            && cprof.is_some()
            && cprof == c_cprof.as_deref();
        let same_named_corp_passenger = cprof.is_some()
            && cprof == c_cprof.as_deref()
            && pname_key.is_some()
            && pname_key == c_pname_key;
        let same_phone_walkin = is_walk_in && gphone_key.is_some() && gphone_key == c_phone_key;

        if same_account || same_individual_profile || same_named_corp_passenger || same_phone_walkin {
            let cal_id: String = cal.get("id");
            return Ok(Some(PassengerConflictInfo {
                booking_no: cal_id,
                date: cal_dt,
                start_time: c_st,
                end_time: c_et,
                passenger_name: c_pname_raw,
                status: cal.get("status"),
            }));
        }
    }

    Ok(None)
}

/// Multi-dimensional booking & dispatch conflict validator across:
/// 1) Vehicle maintenance + active trips (`CONFIRMED`, `SUB_ASSIGNED`, `NEED_SUB`)
/// 2) Driver license rank + leave (`ALL`/`AM`/`PM`) + active trips
/// 3) Shared contract (`SHARED`) paired vehicle/driver & concurrent shared slot conflicts
/// 4) Customer / Passenger person overlap across active & pending trips (`CONFIRMED`..`PENDING_CORP`)
pub async fn check_booking_conflicts(
    pool: &PgPool,
    params: &BookingConflictParams<'_>,
) -> Result<(), ApiError> {
    let (sd, ed) = validate_date_range(params.start_date, params.end_date)?;
    let req_start_min = parse_hhmm(params.start_time)?;
    let req_end_min = parse_hhmm(params.end_time)?;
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

    let vid = params.vehicle_id.map(str::trim).filter(|s| !s.is_empty());
    let did = params.driver_id.map(str::trim).filter(|s| !s.is_empty());
    let excl = params.exclude_booking_id.map(str::trim).unwrap_or("");

    // 1. Check license compatibility if both vehicle and driver are specified
    if let (Some(v), Some(d)) = (vid, did) {
        let veh_min: Option<String> =
            crate::db::query_scalar("SELECT min_license FROM vehicles WHERE id = ?")
                .bind(v)
                .fetch_optional(pool)
                .await?;
        let drv_cls: Option<String> =
            crate::db::query_scalar("SELECT license_class FROM driver_profiles WHERE id = ?")
                .bind(d)
                .fetch_optional(pool)
                .await?;
        if let (Some(vmin), Some(dcls)) = (veh_min, drv_cls) {
            ensure_driver_license(&dcls, &vmin)?;
        }
    }

    // 2. Check Vehicle Maintenance periods
    if let Some(v) = vid {
        let maint_hit = crate::db::query(
            "SELECT m.maint_type, m.from_date, m.to_date, COALESCE(v.plate_no, m.vehicle_id) AS plate_no
             FROM vehicle_maintenance_periods m
             LEFT JOIN vehicles v ON v.id = m.vehicle_id
             WHERE m.vehicle_id = ? AND NOT (m.to_date < ? OR m.from_date > ?) LIMIT 1",
        )
        .bind(v)
        .bind(params.start_date)
        .bind(params.end_date)
        .fetch_optional(pool)
        .await?;
        if let Some(mrow) = maint_hit {
            let mtype: String = mrow.get("maint_type");
            let plate: String = mrow.get("plate_no");
            let fd: String = mrow.get("from_date");
            let td: String = mrow.get("to_date");
            return Err(ApiError::conflict(
                "MSG-WEB-E01",
                format!(
                    "Xe {} đang khóa bảo dưỡng ({}: {} → {})",
                    plate, mtype, fd, td
                ),
            ));
        }

        // 2b. Check Vehicle Registration Inspection Expiry (Hạn đăng kiểm)
        let insp_hit = crate::db::query(
            "SELECT plate_no, COALESCE(inspection_expiry_date, '') AS inspection_expiry_date
             FROM vehicles
             WHERE id = ? AND COALESCE(inspection_expiry_date, '') != '' AND inspection_expiry_date < ?
             LIMIT 1",
        )
        .bind(v)
        .bind(params.end_date)
        .fetch_optional(pool)
        .await?;
        if let Some(irow) = insp_hit {
            let plate: String = irow.get("plate_no");
            let exp_date: String = irow.get("inspection_expiry_date");
            return Err(ApiError::conflict(
                "MSG-WEB-E01",
                format!(
                    "Xe {} hết hạn đăng kiểm ({}) trước ngày hoàn thành chuyến ({})",
                    plate, exp_date, params.end_date
                ),
            ));
        }
    }

    // 3. Check Driver Leave periods (ALL: 00:00-23:59, AM: 00:00-12:00, PM: 12:00-23:59)
    if let Some(d) = did {
        let leaves = crate::db::query(
            "SELECT l.session, l.from_date, l.to_date, COALESCE(a.full_name, l.driver_id) AS drv_name
             FROM driver_leave_periods l
             LEFT JOIN driver_profiles dp ON dp.id = l.driver_id
             LEFT JOIN accounts a ON a.id = dp.account_id
             WHERE l.driver_id = ? AND NOT (l.to_date < ? OR l.from_date > ?)",
        )
        .bind(d)
        .bind(params.start_date)
        .bind(params.end_date)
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
                let dname: String = row.get("drv_name");
                let fd: String = row.get("from_date");
                let td: String = row.get("to_date");
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    format!(
                        "Tài xế {} đang nghỉ phép ca {} ({} → {})",
                        dname, session, fd, td
                    ),
                ));
            }
        }
    }

    // 4. Check Vehicle & Driver overlapping active bookings day by day
    //    (Monthly-Off only suspends FIXED non-BU trips; pool/spot/shared trips on that car are still enforced!)
    if vid.is_some() || did.is_some() {
        let candidates = crate::db::query(
            "SELECT id, booking_no, vehicle_id, driver_id, rental_type, is_substitute_bu,
                    start_date, end_date, start_time, end_time, passenger_name
             FROM bookings
             WHERE id != ?
               AND status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB')
               AND NOT (end_date < ? OR start_date > ?)
               AND (
                 (? IS NOT NULL AND vehicle_id = ?)
                 OR (? IS NOT NULL AND driver_id = ?)
               )",
        )
        .bind(excl)
        .bind(params.start_date)
        .bind(params.end_date)
        .bind(vid)
        .bind(vid)
        .bind(did)
        .bind(did)
        .fetch_all(pool)
        .await?;

        let req_rtype = params.rental_type.unwrap_or("SPOT");
        for day in dates_between(sd, ed) {
            let day_str = day.format("%Y-%m-%d").to_string();
            if is_fixed_trip_monthly_off(pool, req_rtype, 0, vid, did, &day_str).await? {
                continue;
            }
            for cand in &candidates {
                let c_start_date: String = cand.get("start_date");
                let c_end_date: String = cand.get("end_date");
                if day_str < c_start_date || day_str > c_end_date {
                    continue;
                }

                let c_vid: Option<String> = cand.get("vehicle_id");
                let c_did: Option<String> = cand.get("driver_id");
                let c_rtype: String = cand.get("rental_type");
                let c_is_bu: i64 = cand.get("is_substitute_bu");
                if is_fixed_trip_monthly_off(
                    pool,
                    &c_rtype,
                    c_is_bu,
                    c_vid.as_deref(),
                    c_did.as_deref(),
                    &day_str,
                )
                .await?
                {
                    continue;
                }

                let c_st: String = cand.get("start_time");
                let c_et: String = cand.get("end_time");
                let c_start_min = parse_hhmm(&c_st).unwrap_or(0);
                let c_end_min = parse_hhmm(&c_et).unwrap_or(24 * 60);

                if req_start_min < (c_end_min + buffer_min)
                    && (req_end_min + buffer_min) > c_start_min
                {
                    let bno: String = cand.get("booking_no");
                    let same_drv = did.is_some() && did == c_did.as_deref();
                    let target_lbl = if same_drv { "Tài xế" } else { "Xe" };
                    return Err(ApiError::conflict(
                        "MSG-WEB-E01",
                        format!(
                            "{} đã có chuyến #{} ({}–{}) ngày {}",
                            target_lbl, bno, c_st, c_et, day_str
                        ),
                    ));
                }
            }
        }

        // 4b. Check customer pre-planned calendar schedules assigned to this driver/vehicle
        let cal_candidates = crate::db::query(
            "SELECT id, owner_account_id, customer_profile_id, assigned_driver_id, assigned_vehicle_id,
                    linked_booking_id, passenger_name, schedule_date, start_time, end_time, title
             FROM customer_calendar_schedules
             WHERE status != 'CANCELLED'
               AND schedule_date >= ?
               AND schedule_date <= ?
               AND (linked_booking_id IS NULL OR linked_booking_id != ?)
               AND (
                 (? IS NOT NULL AND assigned_vehicle_id = ?)
                 OR (? IS NOT NULL AND assigned_driver_id = ?)
               )",
        )
        .bind(params.start_date)
        .bind(params.end_date)
        .bind(excl)
        .bind(vid)
        .bind(vid)
        .bind(did)
        .bind(did)
        .fetch_all(pool)
        .await?;

        let excl_cal = params.exclude_calendar_id.map(str::trim).unwrap_or("");
        for cal in &cal_candidates {
            let cal_id: String = cal.get("id");
            if !excl_cal.is_empty() && cal_id == excl_cal {
                continue;
            }
            let cal_dt: String = cal.get("schedule_date");
            if is_fixed_trip_monthly_off(pool, req_rtype, 0, vid, did, &cal_dt).await? {
                continue;
            }
            let cal_pax: String = cal.get("passenger_name");

            let c_st: String = cal.get("start_time");
            let c_et: String = cal.get("end_time");
            let c_smin = parse_hhmm(&c_st).unwrap_or(0);
            let c_emin = parse_hhmm(&c_et).unwrap_or(24 * 60);
            if req_start_min < (c_emin + buffer_min) && (req_end_min + buffer_min) > c_smin {
                let cal_did: Option<String> = cal.get("assigned_driver_id");
                let same_drv = did.is_some() && did == cal_did.as_deref();
                let target_lbl = if same_drv { "Tài xế" } else { "Xe" };
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    format!(
                        "{} đã có lịch trình khách '{}' ({}–{}) ngày {}",
                        target_lbl, cal_pax, c_st, c_et, cal_dt
                    ),
                ));
            }
        }

        // 4c. Protect dedicated FIXED contract driver/vehicle pairs from being assigned to unrelated customers
        //     during active contract operating weekdays & hours unless Monthly-Off has been reported for that day.
        let fixed_contracts = crate::db::query(
            "SELECT ct.id, ct.customer_profile_id, ct.name, ct.start_date, ct.end_date,
                    ct.operating_weekdays_csv, ct.fixed_start_time, ct.fixed_end_time,
                    ct.paired_driver_id, COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vehicle_id
             FROM contracts ct
             LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
             WHERE ct.rental_model = 'FIXED'
               AND NOT (ct.end_date < ? OR ct.start_date > ?)
               AND (
                 (? IS NOT NULL AND COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) = ?)
                 OR (? IS NOT NULL AND ct.paired_driver_id = ?)
               )",
        )
        .bind(params.start_date)
        .bind(params.end_date)
        .bind(vid)
        .bind(vid)
        .bind(did)
        .bind(did)
        .fetch_all(pool)
        .await?;

        let req_cid_clean = params.contract_id.map(str::trim).filter(|s| !s.is_empty());
        let req_cprof_clean = params
            .customer_profile_id
            .map(str::trim)
            .filter(|s| !s.is_empty());
        for ct in &fixed_contracts {
            let ct_id: String = ct.get("id");
            let ct_cprof: String = ct.get("customer_profile_id");
            // Same contract or same corporate customer profile is allowed (Step 4 still prevents any time overlap)
            if req_cid_clean == Some(ct_id.as_str())
                || (req_cprof_clean.is_some() && req_cprof_clean == Some(ct_cprof.as_str()))
            {
                continue;
            }
            let ct_sd: String = ct.get("start_date");
            let ct_ed: String = ct.get("end_date");
            let ct_wdays: String = ct.get("operating_weekdays_csv");
            let ct_fst: String = ct.get("fixed_start_time");
            let ct_fet: String = ct.get("fixed_end_time");
            let fst_min = parse_hhmm(&ct_fst).unwrap_or(0);
            let fet_min = parse_hhmm(&ct_fet).unwrap_or(24 * 60);
            if !(req_start_min < fet_min && req_end_min > fst_min) {
                continue;
            }
            let ct_did: Option<String> = ct.get("paired_driver_id");
            let ct_vid: Option<String> = ct.get("eff_vehicle_id");

            for day in dates_between(sd, ed) {
                if validate_within_contract(day, &ct_sd, &ct_ed, Some(&ct_wdays)).is_err() {
                    continue;
                }
                let day_str = day.format("%Y-%m-%d").to_string();
                let moff_exists: Option<String> = crate::db::query_scalar(
                    "SELECT id FROM monthly_off_schedules
                     WHERE off_date = ?
                       AND (
                         contract_id = ?
                         OR (? IS NOT NULL AND vehicle_id = ?)
                         OR (? IS NOT NULL AND driver_id = ?)
                       )
                     LIMIT 1",
                )
                .bind(&day_str)
                .bind(&ct_id)
                .bind(ct_vid.as_deref())
                .bind(ct_vid.as_deref())
                .bind(ct_did.as_deref())
                .bind(ct_did.as_deref())
                .fetch_optional(pool)
                .await?;
                if moff_exists.is_some() {
                    continue;
                }
                let ct_name: String = ct.get("name");
                let same_drv = did.is_some() && did == ct_did.as_deref();
                let target_lbl = if same_drv { "Tài xế" } else { "Xe" };
                return Err(ApiError::conflict(
                    "MSG-WEB-E01",
                    format!(
                        "{} đang chuyên trách hợp đồng cố định #{} ({} · {}–{}) ngày {} (chưa báo nghỉ Monthly-Off)",
                        target_lbl, ct_id, ct_name, ct_fst, ct_fet, day_str
                    ),
                ));
            }
        }
    }

    // 5. Shared Contract (`SHARED`) concurrent slot & paired car check (even before Admin assigns vehicle_id)
    if let Some(cid) = params.contract_id.map(str::trim).filter(|s| !s.is_empty()) {
        let ct_opt = crate::db::query(
            "SELECT ct.rental_model, ct.paired_driver_id,
                    COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vehicle_id
             FROM contracts ct
             LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
             WHERE ct.id = ?",
        )
        .bind(cid)
        .fetch_optional(pool)
        .await?;

        if let Some(ct_row) = ct_opt {
            let rmodel: String = ct_row.get("rental_model");
            if rmodel.eq_ignore_ascii_case("SHARED") {
                let p_vid = ct_row
                    .get::<Option<String>, _>("eff_vehicle_id")
                    .filter(|s| !s.trim().is_empty());
                let p_did = ct_row
                    .get::<Option<String>, _>("paired_driver_id")
                    .filter(|s| !s.trim().is_empty());

                // If caller hasn't manually overridden vehicle/driver yet, verify the shared contract's paired car/driver
                if vid.is_none() {
                    if let Some(ref pv) = p_vid {
                        let maint_hit: Option<String> = crate::db::query_scalar(
                            "SELECT maint_type FROM vehicle_maintenance_periods
                             WHERE vehicle_id = ? AND NOT (to_date < ? OR from_date > ?) LIMIT 1",
                        )
                        .bind(pv)
                        .bind(params.start_date)
                        .bind(params.end_date)
                        .fetch_optional(pool)
                        .await?;
                        if let Some(mtype) = maint_hit {
                            return Err(ApiError::conflict(
                                "MSG-WEB-E01",
                                format!("Xe hợp đồng dùng chung {} đang khóa bảo dưỡng ({})", pv, mtype),
                            ));
                        }
                    }
                }
                if did.is_none() {
                    if let Some(ref pd) = p_did {
                        let leaves = crate::db::query(
                            "SELECT session FROM driver_leave_periods
                             WHERE driver_id = ? AND NOT (to_date < ? OR from_date > ?)",
                        )
                        .bind(pd)
                        .bind(params.start_date)
                        .bind(params.end_date)
                        .fetch_all(pool)
                        .await?;
                        for row in leaves {
                            let session: String = row.get("session");
                            let (lv_s, lv_e) = match session.as_str() {
                                "AM" => (0, 12 * 60),
                                "PM" => (12 * 60, 24 * 60),
                                _ => (0, 24 * 60),
                            };
                            if req_start_min < lv_e && req_end_min > lv_s {
                                return Err(ApiError::conflict(
                                    "MSG-WEB-E01",
                                    format!("Tài xế hợp đồng dùng chung {} đang nghỉ phép ({})", pd, session),
                                ));
                            }
                        }
                    }
                }

                let shared_cands = crate::db::query(
                    "SELECT booking_no, start_date, end_date, start_time, end_time, status
                     FROM bookings
                     WHERE id != ?
                       AND status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB', 'PENDING_CORP', 'DRAFT')
                       AND NOT (end_date < ? OR start_date > ?)
                       AND (
                         contract_id = ?
                         OR (? IS NOT NULL AND vehicle_id = ? AND status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB'))
                         OR (? IS NOT NULL AND driver_id = ? AND status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB'))
                       )",
                )
                .bind(excl)
                .bind(params.start_date)
                .bind(params.end_date)
                .bind(cid)
                .bind(if vid.is_none() { p_vid.as_deref() } else { None })
                .bind(if vid.is_none() { p_vid.as_deref() } else { None })
                .bind(if did.is_none() { p_did.as_deref() } else { None })
                .bind(if did.is_none() { p_did.as_deref() } else { None })
                .fetch_all(pool)
                .await?;

                for day in dates_between(sd, ed) {
                    let day_str = day.format("%Y-%m-%d").to_string();
                    for sc in &shared_cands {
                        let c_sd: String = sc.get("start_date");
                        let c_ed: String = sc.get("end_date");
                        if day_str < c_sd || day_str > c_ed {
                            continue;
                        }
                        let c_st: String = sc.get("start_time");
                        let c_et: String = sc.get("end_time");
                        let c_smin = parse_hhmm(&c_st).unwrap_or(0);
                        let c_emin = parse_hhmm(&c_et).unwrap_or(24 * 60);
                        if req_start_min < (c_emin + buffer_min)
                            && (req_end_min + buffer_min) > c_smin
                        {
                            let bno: String = sc.get("booking_no");
                            return Err(ApiError::conflict(
                                "MSG-WEB-E01",
                                format!(
                                    "Xe chung hợp đồng {} đã có lịch #{} ({}–{}) ngày {}",
                                    cid, bno, c_st, c_et, day_str
                                ),
                            ));
                        }
                    }
                }
            }
        }
    }

    // 5b. Customer Monthly-Off check: prevent accidentally scheduling a trip FOR a customer/contract
    //     that already reported Monthly-Off on that date (unless Monthly-Off is undone first).
    if !params.is_walk_in {
        if let Some(moff) = detect_customer_monthly_off_conflict(
            pool,
            params.contract_id,
            params.customer_profile_id,
            params.requester_account_id,
            params.start_date,
            params.end_date,
        )
        .await?
        {
            let plate_suffix = if moff.plate_no.is_empty() {
                String::new()
            } else {
                format!(" · xe {}", moff.plate_no)
            };
            return Err(ApiError::conflict(
                "MSG-WEB-E01",
                format!(
                    "Khách hàng '{}' (HĐ #{}{}) đã đăng ký Báo nghỉ xe tháng (Monthly-Off) ngày {} — vui lòng hủy Báo nghỉ trước khi tạo/sửa lịch chạy cho khách này",
                    moff.customer_name, moff.contract_id, plate_suffix, moff.date
                ),
            ));
        }
    }

    // 6. Customer / Passenger person overlap check
    if let Some(pconf) = detect_passenger_conflict_with_cal_exclusion(
        pool,
        params.customer_profile_id,
        params.requester_account_id,
        params.passenger_name,
        params.is_walk_in,
        params.guest_phone,
        params.start_date,
        params.end_date,
        params.start_time,
        params.end_time,
        params.exclude_booking_id,
        params.exclude_calendar_id,
    )
    .await?
    {
        let detail_msg = if pconf.booking_no.starts_with("CAL-") {
            format!(
                "Khách hàng '{}' đã tự đặt lịch #{} ({}–{}) ngày {} — vui lòng điều phối trực tiếp từ Lịch khách hàng thay vì tạo trùng",
                pconf.passenger_name,
                pconf.booking_no,
                pconf.start_time,
                pconf.end_time,
                pconf.date
            )
        } else {
            format!(
                "Hành khách '{}' đã có chuyến #{} ({}–{}) ngày {}",
                pconf.passenger_name,
                pconf.booking_no,
                pconf.start_time,
                pconf.end_time,
                pconf.date
            )
        };
        return Err(ApiError::conflict("MSG-WEB-E01", detail_msg));
    }

    Ok(())
}

/// Prevent two FIXED contracts from pairing the same vehicle or driver on overlapping dates, weekdays, and hours.
pub async fn check_fixed_contract_pair_conflicts(
    pool: &PgPool,
    paired_driver_id: Option<&str>,
    paired_vehicle_id: Option<&str>,
    start_date: &str,
    end_date: &str,
    operating_weekdays_csv: &str,
    fixed_start_time: &str,
    fixed_end_time: &str,
    exclude_contract_id: Option<&str>,
) -> Result<(), ApiError> {
    let (sd, ed) = validate_date_range(start_date, end_date)?;
    let fst_min = parse_hhmm(fixed_start_time)?;
    let fet_min = parse_hhmm(fixed_end_time)?;
    if fet_min <= fst_min {
        return Err(ApiError::bad_request_detail(
            "MSG-WEB-E05",
            "fixed_end_time must be after fixed_start_time",
        ));
    }

    let did = paired_driver_id.map(str::trim).filter(|s| !s.is_empty());
    let mut eff_vid = paired_vehicle_id
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty());
    if eff_vid.is_none() {
        if let Some(d) = did {
            eff_vid = crate::db::query_scalar(
                "SELECT default_vehicle_id FROM driver_profiles WHERE id = ?",
            )
            .bind(d)
            .fetch_optional(pool)
            .await?
            .flatten()
            .filter(|s: &String| !s.trim().is_empty());
        }
    }
    if did.is_none() && eff_vid.is_none() {
        return Ok(());
    }

    let req_days: Vec<String> = operating_weekdays_csv
        .split(',')
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty())
        .collect();
    let excl = exclude_contract_id.map(str::trim).unwrap_or("");

    let existing_fixed = crate::db::query(
        "SELECT ct.id, ct.name, ct.rental_model, ct.start_date, ct.end_date, ct.operating_weekdays_csv,
                ct.fixed_start_time, ct.fixed_end_time, ct.paired_driver_id,
                COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id) AS eff_vehicle_id
         FROM contracts ct
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         WHERE ct.rental_model IN ('FIXED', 'SHARED')
           AND ct.id != ?
           AND NOT (ct.end_date < ? OR ct.start_date > ?)",
    )
    .bind(excl)
    .bind(start_date)
    .bind(end_date)
    .fetch_all(pool)
    .await?;

    for row in existing_fixed {
        let c_did = row
            .get::<Option<String>, _>("paired_driver_id")
            .filter(|s| !s.trim().is_empty());
        let c_vid = row
            .get::<Option<String>, _>("eff_vehicle_id")
            .filter(|s| !s.trim().is_empty());

        let same_drv = did.is_some() && did == c_did.as_deref();
        let same_veh = eff_vid.is_some() && eff_vid.as_deref() == c_vid.as_deref();
        if !same_drv && !same_veh {
            continue;
        }

        let c_fst: String = row.get("fixed_start_time");
        let c_fet: String = row.get("fixed_end_time");
        let c_fst_min = parse_hhmm(&c_fst).unwrap_or(0);
        let c_fet_min = parse_hhmm(&c_fet).unwrap_or(24 * 60);
        if !(fst_min < c_fet_min && fet_min > c_fst_min) {
            continue;
        }

        let c_days_csv: String = row.get("operating_weekdays_csv");
        let c_days: Vec<String> = c_days_csv
            .split(',')
            .map(|s| s.trim().to_lowercase())
            .filter(|s| !s.is_empty())
            .collect();
        let shared_weekday = req_days.is_empty()
            || c_days.is_empty()
            || req_days.iter().any(|w| c_days.contains(w));
        if !shared_weekday {
            continue;
        }

        let c_sd = parse_date(&row.get::<String, _>("start_date")).unwrap_or(sd);
        let c_ed = parse_date(&row.get::<String, _>("end_date")).unwrap_or(ed);
        let ov_start = sd.max(c_sd);
        let ov_end = ed.min(c_ed);
        let mut has_actual_day = false;
        let check_end = ov_end.min(ov_start + chrono::Duration::days(13));
        for d in dates_between(ov_start, check_end) {
            let wc = weekday_code(d);
            let in_req = req_days.is_empty() || req_days.iter().any(|x| x == wc);
            let in_cand = c_days.is_empty() || c_days.iter().any(|x| x == wc);
            if in_req && in_cand {
                has_actual_day = true;
                break;
            }
        }
        if !has_actual_day && (ov_end - ov_start).num_days() >= 14 {
            has_actual_day = true;
        }
        if has_actual_day {
            let cid: String = row.get("id");
            let cname: String = row.get("name");
            return Err(ApiError::conflict(
                "MSG-WEB-E01",
                format!(
                    "Xe/Tài xế đã gắn cố định cho hợp đồng {} ({}) khung giờ {}–{}",
                    cid, cname, c_fst, c_fet
                ),
            ));
        }
    }

    Ok(())
}

/// BR-BOOK-01 & Q-02 Vehicle/Driver Conflict Checker wrapper (used by lookup/availability queries)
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
    check_dispatch_conflicts_for_customer(
        pool,
        vehicle_id,
        driver_id,
        None,
        None,
        start_date,
        end_date,
        start_time,
        end_time,
        exclude_booking_id,
    )
    .await
}

#[allow(clippy::too_many_arguments)]
pub async fn check_dispatch_conflicts_for_customer(
    pool: &PgPool,
    vehicle_id: Option<&str>,
    driver_id: Option<&str>,
    customer_profile_id: Option<&str>,
    contract_id: Option<&str>,
    start_date: &str,
    end_date: &str,
    start_time: &str,
    end_time: &str,
    exclude_booking_id: Option<&str>,
) -> Result<(), ApiError> {
    check_booking_conflicts(
        pool,
        &BookingConflictParams {
            vehicle_id,
            driver_id,
            customer_profile_id,
            contract_id,
            start_date,
            end_date,
            start_time,
            end_time,
            exclude_booking_id,
            ..Default::default()
        },
    )
    .await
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

    #[test]
    fn generated_initial_passwords_always_pass_level1_policy_and_vary() {
        let mut seen = std::collections::HashSet::new();
        for _ in 0..20 {
            let pw = super::generate_initial_password();
            assert_eq!(pw.len(), 10);
            assert!(validate_password_level1(&pw).is_ok());
            seen.insert(pw);
        }
        assert!(seen.len() > 10);
    }
}
