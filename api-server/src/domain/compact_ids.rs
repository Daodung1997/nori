use sqlx::{PgPool, Row};
use uuid::Uuid;

use crate::error::ApiError;

/// Generates the next compact, human-readable sequential ID for [table] using [prefix]
/// (e.g., `U-AP09`, `U-C31`, `U-SP11`, `U-ST31`, `CP-33`, `C33`, `D33`, `V33`, `BR-33`, `MBR-11`).
/// Only rows whose suffix after [prefix] consists strictly of ASCII digits are counted,
/// preventing cross-prefix interference (e.g. `D` ignores `DRV-ACC-01`; `C` ignores `CP-01`).
pub async fn next_compact_entity_id(
    pool: &PgPool,
    table: &str,
    prefix: &str,
    min_digits: usize,
) -> Result<String, ApiError> {
    let safe_table = match table {
        "accounts" => "accounts",
        "customer_profiles" => "customer_profiles",
        "contracts" => "contracts",
        "driver_profiles" => "driver_profiles",
        "vehicles" => "vehicles",
        "branches" => "branches",
        "corporate_member_requests" => "corporate_member_requests",
        _ => return Err(ApiError::internal("Unsupported compact ID table")),
    };

    let pattern = format!("{}%", prefix);
    let existing: Vec<String> = crate::db::query_scalar(&format!(
        "SELECT id FROM {} WHERE id LIKE ?",
        safe_table
    ))
    .bind(&pattern)
    .fetch_all(pool)
    .await?;

    let mut max_num: u64 = 0;
    for raw_id in &existing {
        if let Some(num) = parse_numeric_suffix(raw_id, prefix) {
            if num > max_num {
                max_num = num;
            }
        }
    }

    let check_sql = format!("SELECT 1 FROM {} WHERE id = ? LIMIT 1", safe_table);
    for step in 1..=200_u64 {
        let cand = format_compact_id(prefix, max_num + step, min_digits);
        let hit: Option<i32> = crate::db::query_scalar(&check_sql)
            .bind(&cand)
            .fetch_optional(pool)
            .await?;
        if hit.is_none() {
            return Ok(cand);
        }
    }

    Ok(format!(
        "{}{}",
        prefix,
        &Uuid::new_v4().simple().to_string()[..4].to_uppercase()
    ))
}

pub fn parse_numeric_suffix(id: &str, prefix: &str) -> Option<u64> {
    let rest = id.strip_prefix(prefix)?;
    if rest.is_empty() || !rest.chars().all(|c| c.is_ascii_digit()) {
        return None;
    }
    rest.parse::<u64>().ok()
}

pub fn format_compact_id(prefix: &str, num: u64, min_digits: usize) -> String {
    format!("{}{:0width$}", prefix, num, width = min_digits)
}

/// Generates a compact, role-aligned account ID matching NORI master conventions:
/// - `R01` -> `U-STxx`
/// - `R02` -> `DRV-ACC-xx`
/// - `R03` -> `U-APxx`
/// - `R04` -> `U-Cxx`
/// - `R05` -> `U-SPxx`
pub async fn next_account_id_for_role(pool: &PgPool, role: &str) -> Result<String, ApiError> {
    let prefix = match role.trim().to_uppercase().as_str() {
        "R01" => "U-ST",
        "R02" => "DRV-ACC-",
        "R03" => "U-AP",
        "R04" => "U-C",
        _ => "U-SP",
    };
    next_compact_entity_id(pool, "accounts", prefix, 2).await
}

/// Generates a compact sequential customer code (`IND-11`, `IND-12`, ...) for Individual customers.
pub async fn next_individual_customer_code(pool: &PgPool) -> Result<String, ApiError> {
    let existing: Vec<String> = crate::db::query_scalar(
        "SELECT code FROM customer_profiles WHERE UPPER(code) LIKE 'IND-%'",
    )
    .fetch_all(pool)
    .await?;

    let mut max_num: u64 = 0;
    for code in &existing {
        let upper = code.trim().to_uppercase();
        if let Some(num) = parse_numeric_suffix(&upper, "IND-") {
            // Ignore 5+ digit Epoch timestamp codes like IND-48392 when computing clean sequence
            if num < 10_000 && num > max_num {
                max_num = num;
            }
        }
    }

    for step in 1..=500_u64 {
        let cand = format_compact_id("IND-", max_num + step, 2);
        let hit: Option<i32> = crate::db::query_scalar(
            "SELECT 1 FROM customer_profiles WHERE UPPER(code) = ? LIMIT 1",
        )
        .bind(&cand)
        .fetch_optional(pool)
        .await?;
        if hit.is_none() {
            return Ok(cand);
        }
    }

    Ok(format!(
        "IND-{}",
        &Uuid::new_v4().simple().to_string()[..4].to_uppercase()
    ))
}

/// Idempotently shortens any legacy oversized UUID-based IDs (`ACC-<uuid>`, `CUS-<uuid>`, `MBR-<uuid>`, etc.)
/// in PostgreSQL while preserving exact timestamps and updating every foreign-key reference atomically.
pub async fn heal_oversized_entity_ids(pool: &PgPool) -> Result<(), ApiError> {
    // 1. Heal customer_profiles (`CUS-<uuid>` or `LENGTH(id) > 10`)
    let long_profiles = crate::db::query(
        "SELECT id, profile_type, code
         FROM customer_profiles
         WHERE LENGTH(id) > 10 OR id LIKE 'CUS-%'
         ORDER BY REPLACE(created_at, 'T', ' ') ASC, id ASC",
    )
    .fetch_all(pool)
    .await?;

    for row in long_profiles {
        let old_id: String = row.get("id");
        let ptype: String = row.get("profile_type");
        let old_code: String = row.get("code");
        let new_id = next_compact_entity_id(pool, "customer_profiles", "CP-", 2).await?;
        if new_id == old_id {
            continue;
        }
        let needs_short_ind_code = ptype == "INDIVIDUAL"
            && (old_code.len() > 8
                || (old_code.starts_with("IND-")
                    && old_code[4..].chars().any(|c| !c.is_ascii_digit() || old_code.len() > 8)));
        let new_code = if needs_short_ind_code {
            next_individual_customer_code(pool).await?
        } else {
            old_code.clone()
        };

        let mut tx = pool.begin().await?;
        let cur = sqlx::query("SELECT * FROM customer_profiles WHERE id = $1 FOR UPDATE")
            .bind(&old_id)
            .fetch_optional(&mut *tx)
            .await?;
        let Some(c) = cur else {
            tx.rollback().await?;
            continue;
        };

        let temp_code = format!("__MIG_CP_{}", &Uuid::new_v4().simple().to_string()[..10]);
        sqlx::query("UPDATE customer_profiles SET code = $1 WHERE id = $2")
            .bind(&temp_code)
            .bind(&old_id)
            .execute(&mut *tx)
            .await?;

        sqlx::query(
            "INSERT INTO customer_profiles (
                id, profile_type, code, name, contact_info, phone, email, address,
                general_note, driver_notes_vi, driver_notes_ja, driver_notes_en, created_at, updated_at
             ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)",
        )
        .bind(&new_id)
        .bind(c.get::<String, _>("profile_type"))
        .bind(&new_code)
        .bind(c.get::<String, _>("name"))
        .bind(c.get::<String, _>("contact_info"))
        .bind(c.get::<String, _>("phone"))
        .bind(c.get::<String, _>("email"))
        .bind(c.get::<String, _>("address"))
        .bind(c.get::<String, _>("general_note"))
        .bind(c.get::<String, _>("driver_notes_vi"))
        .bind(c.get::<String, _>("driver_notes_ja"))
        .bind(c.get::<String, _>("driver_notes_en"))
        .bind(c.get::<String, _>("created_at"))
        .bind(c.get::<String, _>("updated_at"))
        .execute(&mut *tx)
        .await?;

        for stmt in [
            "UPDATE accounts SET customer_profile_id = $1 WHERE customer_profile_id = $2",
            "UPDATE corporate_member_requests SET customer_profile_id = $1 WHERE customer_profile_id = $2",
            "UPDATE contracts SET customer_profile_id = $1 WHERE customer_profile_id = $2",
            "UPDATE bookings SET customer_profile_id = $1 WHERE customer_profile_id = $2",
            "UPDATE daily_mileage_settlements SET customer_profile_id = $1 WHERE customer_profile_id = $2",
            "UPDATE app_notifications SET target_customer_profile_id = $1 WHERE target_customer_profile_id = $2",
            "UPDATE email_outbox_logs SET related_entity_id = $1 WHERE related_entity_id = $2",
        ] {
            sqlx::query(stmt)
                .bind(&new_id)
                .bind(&old_id)
                .execute(&mut *tx)
                .await?;
        }

        if new_code != old_code {
            sqlx::query(
                "UPDATE corporate_member_requests SET company_code = $1 WHERE customer_profile_id = $2",
            )
            .bind(&new_code)
            .bind(&new_id)
            .execute(&mut *tx)
            .await?;
        }

        sqlx::query("DELETE FROM customer_profiles WHERE id = $1")
            .bind(&old_id)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
    }

    // 2. Heal accounts (`ACC-*`, `ADM-*`, or `LENGTH(id) > 12`)
    let long_accounts = crate::db::query(
        "SELECT id, role
         FROM accounts
         WHERE LENGTH(id) > 12 OR id LIKE 'ACC-%' OR id LIKE 'ADM-%'
         ORDER BY REPLACE(created_at, 'T', ' ') ASC, id ASC",
    )
    .fetch_all(pool)
    .await?;

    for row in long_accounts {
        let old_id: String = row.get("id");
        let role: String = row.get("role");
        let new_id = next_account_id_for_role(pool, &role).await?;
        if new_id == old_id {
            continue;
        }

        let mut tx = pool.begin().await?;
        let cur = sqlx::query("SELECT * FROM accounts WHERE id = $1 FOR UPDATE")
            .bind(&old_id)
            .fetch_optional(&mut *tx)
            .await?;
        let Some(a) = cur else {
            tx.rollback().await?;
            continue;
        };

        let orig_login_id: Option<String> = a.get("login_id");
        let orig_phone: String = a.get("phone");
        let orig_email: String = a.get("email");
        let orig_bidx = crate::domain::crypto_vault::phone_blind_index(&orig_phone);
        let orig_l4 = crate::domain::crypto_vault::phone_last4_blind_index(&orig_phone);
        let nonce = &Uuid::new_v4().simple().to_string()[..10];

        sqlx::query(
            "UPDATE accounts SET login_id = NULL, phone = $1, phone_bidx = NULL, phone_last4_bidx = NULL, email = $2 WHERE id = $3",
        )
        .bind(format!("__mig_p_{}", nonce))
        .bind(format!("__mig_e_{}@mig.local", nonce))
        .bind(&old_id)
        .execute(&mut *tx)
        .await?;

        sqlx::query(
            "INSERT INTO accounts (
                id, role, login_id, phone, phone_bidx, phone_last4_bidx, email, password_hash, full_name,
                branch_id, customer_profile_id, admin_title, dept_vi, dept_ja, dept_en,
                ui_lang, face_id_enabled, status, created_at, updated_at
             ) VALUES ($1,$2,$3,$4,NULLIF($5,''),NULLIF($6,''),$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20)",
        )
        .bind(&new_id)
        .bind(a.get::<String, _>("role"))
        .bind(&orig_login_id)
        .bind(&orig_phone)
        .bind(&orig_bidx)
        .bind(&orig_l4)
        .bind(&orig_email)
        .bind(a.get::<String, _>("password_hash"))
        .bind(a.get::<String, _>("full_name"))
        .bind(a.get::<Option<String>, _>("branch_id"))
        .bind(a.get::<Option<String>, _>("customer_profile_id"))
        .bind(a.get::<String, _>("admin_title"))
        .bind(a.get::<String, _>("dept_vi"))
        .bind(a.get::<String, _>("dept_ja"))
        .bind(a.get::<String, _>("dept_en"))
        .bind(a.get::<String, _>("ui_lang"))
        .bind(a.get::<i64, _>("face_id_enabled"))
        .bind(a.get::<String, _>("status"))
        .bind(a.get::<String, _>("created_at"))
        .bind(a.get::<String, _>("updated_at"))
        .execute(&mut *tx)
        .await?;

        for stmt in [
            "UPDATE corporate_member_requests SET account_id = $1 WHERE account_id = $2",
            "UPDATE corporate_member_requests SET reviewed_by_account_id = $1 WHERE reviewed_by_account_id = $2",
            "UPDATE vehicle_warmup_schedules SET created_by_account_id = $1 WHERE created_by_account_id = $2",
            "UPDATE driver_profiles SET account_id = $1 WHERE account_id = $2",
            "UPDATE contracts SET approver_account_id = $1 WHERE approver_account_id = $2",
            "UPDATE contract_assigned_accounts SET account_id = $1 WHERE account_id = $2",
            "UPDATE bookings SET requester_account_id = $1 WHERE requester_account_id = $2",
            "UPDATE monthly_off_schedules SET reported_by_account_id = $1 WHERE reported_by_account_id = $2",
            "UPDATE chat_rooms SET customer_account_id = $1 WHERE customer_account_id = $2",
            "UPDATE chat_messages SET sender_account_id = $1 WHERE sender_account_id = $2",
            "UPDATE refresh_tokens SET account_id = $1 WHERE account_id = $2",
            "UPDATE app_notifications SET target_account_id = $1 WHERE target_account_id = $2",
            "UPDATE email_outbox_logs SET related_entity_id = $1 WHERE related_entity_id = $2",
        ] {
            sqlx::query(stmt)
                .bind(&new_id)
                .bind(&old_id)
                .execute(&mut *tx)
                .await?;
        }

        let old_room_id = format!("ROOM-CUS-ADMIN-{}", old_id);
        let new_room_id = format!("ROOM-CUS-ADMIN-{}", new_id);
        if let Some(rm) = sqlx::query("SELECT * FROM chat_rooms WHERE id = $1")
            .bind(&old_room_id)
            .fetch_optional(&mut *tx)
            .await?
        {
            sqlx::query(
                "INSERT INTO chat_rooms (
                    id, room_type, booking_id, customer_account_id, driver_id,
                    customer_label, driver_label, booking_no_label, plate_no_label,
                    title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en,
                    is_substitute_bu, unread_admin, unread_cus, unread_drv, created_at, updated_at
                 ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$20,$21)
                 ON CONFLICT (id) DO NOTHING",
            )
            .bind(&new_room_id)
            .bind(rm.get::<String, _>("room_type"))
            .bind(rm.get::<Option<String>, _>("booking_id"))
            .bind(rm.get::<Option<String>, _>("customer_account_id"))
            .bind(rm.get::<Option<String>, _>("driver_id"))
            .bind(rm.get::<String, _>("customer_label"))
            .bind(rm.get::<String, _>("driver_label"))
            .bind(rm.get::<String, _>("booking_no_label"))
            .bind(rm.get::<String, _>("plate_no_label"))
            .bind(rm.get::<String, _>("title_vi"))
            .bind(rm.get::<String, _>("title_ja"))
            .bind(rm.get::<String, _>("title_en"))
            .bind(rm.get::<String, _>("sub_vi"))
            .bind(rm.get::<String, _>("sub_ja"))
            .bind(rm.get::<String, _>("sub_en"))
            .bind(rm.get::<i64, _>("is_substitute_bu"))
            .bind(rm.get::<i64, _>("unread_admin"))
            .bind(rm.get::<i64, _>("unread_cus"))
            .bind(rm.get::<i64, _>("unread_drv"))
            .bind(rm.get::<String, _>("created_at"))
            .bind(rm.get::<String, _>("updated_at"))
            .execute(&mut *tx)
            .await?;

            sqlx::query("UPDATE chat_messages SET room_id = $1 WHERE room_id = $2")
                .bind(&new_room_id)
                .bind(&old_room_id)
                .execute(&mut *tx)
                .await?;
            sqlx::query("DELETE FROM chat_rooms WHERE id = $1")
                .bind(&old_room_id)
                .execute(&mut *tx)
                .await?;
        }

        sqlx::query("DELETE FROM accounts WHERE id = $1")
            .bind(&old_id)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
    }

    // 3. Heal corporate_member_requests (`MBR-<uuid>`)
    let long_reqs = crate::db::query(
        "SELECT id FROM corporate_member_requests
         WHERE LENGTH(id) > 12
         ORDER BY REPLACE(created_at, 'T', ' ') ASC, id ASC",
    )
    .fetch_all(pool)
    .await?;

    for row in long_reqs {
        let old_id: String = row.get("id");
        let new_id = next_compact_entity_id(pool, "corporate_member_requests", "MBR-", 2).await?;
        if new_id == old_id {
            continue;
        }
        let mut tx = pool.begin().await?;
        sqlx::query("UPDATE corporate_member_requests SET id = $1 WHERE id = $2")
            .bind(&new_id)
            .bind(&old_id)
            .execute(&mut *tx)
            .await?;
        sqlx::query(
            "UPDATE app_notifications SET booking_no = $1 WHERE notif_kind = 'CORP_APPROVAL_REQ' AND booking_no = $2",
        )
        .bind(&new_id)
        .bind(&old_id)
        .execute(&mut *tx)
        .await?;
        tx.commit().await?;
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn numeric_suffix_parser_isolates_exact_prefixes() {
        assert_eq!(parse_numeric_suffix("U-C01", "U-C"), Some(1));
        assert_eq!(parse_numeric_suffix("U-C30", "U-C"), Some(30));
        assert_eq!(parse_numeric_suffix("U-AP04", "U-C"), None);
        assert_eq!(parse_numeric_suffix("D08", "D"), Some(8));
        assert_eq!(parse_numeric_suffix("DRV-ACC-08", "D"), None);
        assert_eq!(parse_numeric_suffix("D-4FB8BA", "D"), None);
        assert_eq!(parse_numeric_suffix("C32", "C"), Some(32));
        assert_eq!(parse_numeric_suffix("CP-10", "C"), None);
        assert_eq!(format_compact_id("U-SP", 9, 2), "U-SP09");
        assert_eq!(format_compact_id("U-C", 31, 2), "U-C31");
        assert_eq!(format_compact_id("U-C", 105, 2), "U-C105");
    }
}
