use std::collections::HashMap;

use axum::{
    extract::{Query, State},
    Json,
};
use serde::Deserialize;
use sqlx::{Postgres, QueryBuilder, Row};

use super::{compute_dispatch_kpi, map_ui_rental_type, norm_maint_kind};
use crate::{
    auth_guard::AuthUser,
    domain::validation::{dates_between, parse_date},
    error::{api_ok, ApiError, SuccessEnvelope},
    state::AppState,
};

#[derive(Deserialize)]
pub struct MatrixQuery {
    pub from_date: Option<String>,
    pub date: Option<String>,
    pub days: Option<i64>,
    pub mode: Option<String>, // "vehicle" | "driver" | "customer"
    pub branch: Option<String>,
    pub branch_id: Option<String>,
    pub q: Option<String>,
    pub page: Option<i64>,
    pub per_page: Option<i64>,
}

/// SCR_WEB_004 Tab 3 (30-Day Vehicle Grid), Tab 4 (30-Day Driver Grid) & Tab 5 (30-Day Customer Grid) — SQL Paginated Rows
fn build_matrix_trip_cell_json(bk: &sqlx::postgres::PgRow) -> serde_json::Value {
    let rtype: String = bk.get("rental_type");
    let raw_status: String = bk.get("status");
    let raw_is_bu = bk
        .try_get::<i64, _>("is_substitute_bu")
        .map(|v| v != 0)
        .unwrap_or(false);
    let vid: Option<String> = bk.try_get::<Option<String>, _>("vehicle_id").ok().flatten();
    let did: Option<String> = bk.try_get::<Option<String>, _>("driver_id").ok().flatten();
    let f_vid: Option<String> = bk
        .try_get::<Option<String>, _>("fixed_vehicle_id")
        .ok()
        .flatten();
    let f_did: Option<String> = bk
        .try_get::<Option<String>, _>("fixed_driver_id")
        .ok()
        .flatten();
    let ct_model: Option<String> = bk
        .try_get::<Option<String>, _>("contract_model")
        .ok()
        .flatten();
    let (eff_is_bu, sub_kind) =
        crate::routes::dispatch_series::evaluate_fixed_contract_substitution(
            &rtype,
            ct_model.as_deref(),
            f_vid.as_deref(),
            f_did.as_deref(),
            vid.as_deref(),
            did.as_deref(),
            raw_is_bu,
            &raw_status,
        );
    let eff_status = if eff_is_bu && raw_status.eq_ignore_ascii_case("CONFIRMED") {
        "sub_assigned".to_string()
    } else {
        raw_status.to_lowercase()
    };
    let is_walk_in = bk
        .try_get::<i64, _>("is_walk_in")
        .map(|v| v != 0)
        .unwrap_or(false);
    let account_id = bk
        .try_get::<Option<String>, _>("req_account_id")
        .ok()
        .flatten()
        .unwrap_or_default();
    let account_name = bk
        .try_get::<Option<String>, _>("req_account_name")
        .ok()
        .flatten()
        .unwrap_or_default();
    let account_role = bk
        .try_get::<Option<String>, _>("req_account_role")
        .ok()
        .flatten()
        .unwrap_or_default();
    let account_dept = bk
        .try_get::<Option<String>, _>("req_account_dept")
        .ok()
        .flatten()
        .unwrap_or_default();
    let account_email = bk
        .try_get::<Option<String>, _>("req_account_email")
        .ok()
        .flatten()
        .unwrap_or_default();
    let raw_acc_phone = bk
        .try_get::<Option<String>, _>("req_account_phone")
        .ok()
        .flatten()
        .unwrap_or_default();
    let raw_guest_phone = bk
        .try_get::<Option<String>, _>("guest_phone")
        .ok()
        .flatten()
        .unwrap_or_default();
    let account_phone = if !raw_acc_phone.trim().is_empty() {
        crate::domain::crypto_vault::decrypt_phone(&raw_acc_phone)
    } else if !raw_guest_phone.trim().is_empty() {
        crate::domain::crypto_vault::decrypt_phone(&raw_guest_phone)
    } else {
        String::new()
    };
    let customer_code = bk
        .try_get::<Option<String>, _>("customer_code")
        .ok()
        .flatten()
        .unwrap_or_default();
    let customer_name = bk
        .try_get::<Option<String>, _>("customer_name")
        .ok()
        .flatten()
        .unwrap_or_default();
    let raw_customer_type = bk
        .try_get::<Option<String>, _>("customer_profile_type")
        .ok()
        .flatten()
        .unwrap_or_default();
    let customer_type = if raw_customer_type.eq_ignore_ascii_case("CORP") {
        "corp"
    } else if !raw_customer_type.trim().is_empty() {
        "individual"
    } else {
        ""
    };
    serde_json::json!({
        "id": bk.get::<String, _>("id"),
        "bookingNo": bk.get::<String, _>("booking_no"),
        "passenger": bk.get::<String, _>("passenger_name"),
        "isWalkIn": is_walk_in,
        "accountId": account_id,
        "accountName": account_name,
        "accountRole": account_role,
        "accountDept": account_dept,
        "accountEmail": account_email,
        "accountPhone": account_phone,
        "customerCode": customer_code,
        "customerName": customer_name,
        "customerType": customer_type,
        "type": map_ui_rental_type(&rtype),
        "status": eff_status,
        "isSubstituteBu": eff_is_bu,
        "substituteKind": sub_kind,
        "fixedVehiclePlate": bk.try_get::<Option<String>, _>("fixed_vehicle_plate").ok().flatten().unwrap_or_default(),
        "fixedDriverName": bk.try_get::<Option<String>, _>("fixed_driver_name").ok().flatten().unwrap_or_default(),
        "tripStep": bk.get::<String, _>("trip_step").to_lowercase(),
        "colorState": bk.get::<String, _>("color_state").to_lowercase(),
        "mailSent": bk.get::<i64, _>("mail_sent") != 0,
        "startDate": bk.get::<String, _>("start_date"),
        "endDate": bk.get::<String, _>("end_date"),
        "start": bk.get::<String, _>("start_time"),
        "end": bk.get::<String, _>("end_time"),
        "driverName": bk.try_get::<Option<String>, _>("driver_name").ok().flatten().unwrap_or_default(),
        "vehiclePlate": bk.try_get::<Option<String>, _>("plate_no").ok().flatten().unwrap_or_default(),
    })
}

pub(super) async fn get_dispatch_matrix(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<MatrixQuery>,
) -> Result<Json<SuccessEnvelope<serde_json::Value>>, ApiError> {
    auth.require_admin()?;
    let today_iso = state.active_today_iso().await;
    let start_str = q
        .from_date
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| format!("{}-01", &today_iso[..7]));
    let kpi_date = q
        .date
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or(&today_iso);
    let start_dt = parse_date(&start_str)?;
    let num_days = q.days.unwrap_or(30).clamp(1, 31);
    let end_dt = start_dt + chrono::Duration::days(num_days - 1);
    let end_str = end_dt.format("%Y-%m-%d").to_string();
    let mode = q.mode.unwrap_or_else(|| "vehicle".to_string());
    let branch_filter = q
        .branch
        .as_deref()
        .or(q.branch_id.as_deref())
        .map(str::trim)
        .filter(|s| !s.is_empty());
    let search_kw = q.q.as_deref().map(str::trim).filter(|s| !s.is_empty());
    let page = q.page.unwrap_or(1).max(1);
    let per_page = q.per_page.unwrap_or(10).clamp(1, 100);
    let offset = (page - 1) * per_page;

    let _ = crate::routes::contracts::ensure_fixed_contracts_for_window(&state, &start_str, &end_str).await;

    let kpi = compute_dispatch_kpi(&state, kpi_date, branch_filter).await?;

    let day_list: Vec<String> = dates_between(start_dt, end_dt)
        .into_iter()
        .map(|d| d.format("%Y-%m-%d").to_string())
        .collect();

    if mode.eq_ignore_ascii_case("customer") {
        fn push_customer_matrix_filters<'a>(
            qb: &mut QueryBuilder<'a, Postgres>,
            branch_filter: Option<&'a str>,
            search_kw: Option<&'a str>,
            start_str: &'a str,
            end_str: &'a str,
        ) {
            if let Some(br) = branch_filter {
                qb.push(
                    " AND (EXISTS (
                        SELECT 1 FROM bookings b_br
                        LEFT JOIN branches br1 ON br1.id = b_br.branch_id
                        WHERE b_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br1.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(b_br.branch_id) = UPPER(")
                .push_bind(br)
                .push(
                    "))
                    ) OR EXISTS (
                        SELECT 1 FROM accounts a_br
                        LEFT JOIN branches br2 ON br2.id = a_br.branch_id
                        WHERE a_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br2.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(a_br.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push(
                    "))
                    ) OR EXISTS (
                        SELECT 1 FROM contracts ct_br
                        LEFT JOIN vehicles v_br ON v_br.id = ct_br.paired_vehicle_id
                        LEFT JOIN branches br3 ON br3.id = v_br.branch_id
                        WHERE ct_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br3.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(v_br.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push("))))");
            }
            if let Some(kw) = search_kw {
                let pat = format!("%{}%", kw.to_lowercase());
                let (kw_bidx, kw_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(kw);
                qb.push(" AND (LOWER(c.name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(c.code) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(c.id) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.phone, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR c.phone_bidx = ")
                    .push_bind(kw_bidx)
                    .push(" OR c.phone_last4_bidx = ")
                    .push_bind(kw_l4)
                    .push(" OR LOWER(COALESCE(c.contact_info, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(
                        " OR EXISTS (
                            SELECT 1 FROM bookings b_kw
                            LEFT JOIN vehicles v_kw ON v_kw.id = b_kw.vehicle_id
                            LEFT JOIN driver_profiles dp_kw ON dp_kw.id = b_kw.driver_id
                            LEFT JOIN accounts da_kw ON da_kw.id = dp_kw.account_id
                            WHERE b_kw.customer_profile_id = c.id
                              AND b_kw.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                              AND NOT (b_kw.end_date < ",
                    )
                    .push_bind(start_str)
                    .push(" OR b_kw.start_date > ")
                    .push_bind(end_str)
                    .push(") AND (LOWER(b_kw.booking_no) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(b_kw.passenger_name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(v_kw.plate_no, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(da_kw.full_name, '')) LIKE ")
                    .push_bind(pat)
                    .push(")))");
            }
        }

        let mut count_qb: QueryBuilder<Postgres> =
            QueryBuilder::new("SELECT COUNT(*) FROM customer_profiles c WHERE 1=1");
        push_customer_matrix_filters(
            &mut count_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT c.id, c.profile_type, c.code, c.name, COALESCE(c.phone, '') AS phone,
                    COALESCE(
                        (SELECT br.code FROM contracts ct0
                         JOIN vehicles v0 ON v0.id = ct0.paired_vehicle_id
                         JOIN branches br ON br.id = v0.branch_id
                         WHERE ct0.customer_profile_id = c.id LIMIT 1),
                        (SELECT br.code FROM accounts a0
                         JOIN branches br ON br.id = a0.branch_id
                         WHERE a0.customer_profile_id = c.id LIMIT 1),
                        (SELECT br.code FROM bookings b0
                         JOIN branches br ON br.id = b0.branch_id
                         WHERE b0.customer_profile_id = c.id
                         ORDER BY b0.start_date DESC LIMIT 1),
                        'HN'
                    ) AS branch_code
             FROM customer_profiles c
             WHERE 1=1",
        );
        push_customer_matrix_filters(
            &mut list_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        list_qb
            .push(
                " ORDER BY
                    CASE WHEN EXISTS (
                        SELECT 1 FROM bookings b_ord
                        WHERE b_ord.customer_profile_id = c.id
                          AND b_ord.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                          AND NOT (b_ord.end_date < ",
            )
            .push_bind(&start_str)
            .push(" OR b_ord.start_date > ")
            .push_bind(&end_str)
            .push(
                ")
                    ) THEN 0 ELSE 1 END ASC,
                    CASE WHEN UPPER(c.profile_type) = 'CORP' THEN 0 ELSE 1 END ASC,
                    REPLACE(c.created_at, 'T', ' ') DESC,
                    LENGTH(c.id) DESC,
                    c.id DESC
                  LIMIT ",
            )
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let customers = list_qb.build().fetch_all(&state.db).await?;
        let cus_ids: Vec<String> = customers.iter().map(|r| r.get::<String, _>("id")).collect();

        let ct_rows = if cus_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT ct.id, ct.customer_profile_id, ct.rental_model, ct.paired_vehicle_id, ct.paired_driver_id,
                        v.plate_no AS paired_plate, da.full_name AS paired_driver
                 FROM contracts ct
                 LEFT JOIN vehicles v ON v.id = ct.paired_vehicle_id
                 LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 WHERE ct.customer_profile_id = ANY($1)
                 ORDER BY CASE UPPER(ct.rental_model) WHEN 'FIXED' THEN 0 WHEN 'SHARED' THEN 1 ELSE 2 END, ct.id ASC",
            )
            .bind(&cus_ids)
            .fetch_all(&state.db)
            .await?
        };

        let bk_rows = if cus_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT b.id, b.booking_no, b.customer_profile_id, b.contract_id, b.passenger_name,
                        b.is_walk_in, COALESCE(b.guest_phone, '') AS guest_phone,
                        COALESCE(ra.id, ra_fb.id, '') AS req_account_id,
                        COALESCE(ra.full_name, ra_fb.full_name, '') AS req_account_name,
                        COALESCE(ra.role, ra_fb.role, '') AS req_account_role,
                        COALESCE(ra.dept_vi, ra_fb.dept_vi, '') AS req_account_dept,
                        COALESCE(ra.email, ra_fb.email, '') AS req_account_email,
                        COALESCE(ra.phone, ra_fb.phone, '') AS req_account_phone,
                        COALESCE(cp.code, '') AS customer_code,
                        COALESCE(cp.name, '') AS customer_name,
                        COALESCE(cp.profile_type, '') AS customer_profile_type,
                        b.rental_type, b.status, COALESCE(b.trip_step, 'WAITING') AS trip_step,
                        b.is_substitute_bu, b.color_state, b.mail_sent,
                        b.start_date, b.end_date, b.start_time, b.end_time, b.vehicle_id, b.driver_id,
                        v.plate_no, da.full_name AS driver_name,
                        ct.rental_model AS contract_model,
                        ct.paired_vehicle_id AS fixed_vehicle_id,
                        ct.paired_driver_id AS fixed_driver_id,
                        cv.plate_no AS fixed_vehicle_plate,
                        cda.full_name AS fixed_driver_name
                 FROM bookings b
                 LEFT JOIN customer_profiles cp ON cp.id = b.customer_profile_id
                 LEFT JOIN accounts ra ON ra.id = b.requester_account_id
                 LEFT JOIN accounts ra_fb ON ra.id IS NULL AND b.is_walk_in = 0 AND ra_fb.id = COALESCE(
                     (SELECT caa.account_id FROM contract_assigned_accounts caa WHERE b.contract_id IS NOT NULL AND caa.contract_id = b.contract_id LIMIT 1),
                     (SELECT a_fb.id FROM accounts a_fb
                      WHERE b.customer_profile_id IS NOT NULL
                        AND a_fb.customer_profile_id = b.customer_profile_id
                        AND a_fb.role IN ('R03', 'R04', 'R05')
                        AND UPPER(a_fb.status) != 'LOCKED'
                      ORDER BY
                        CASE
                          WHEN LOWER(TRIM(a_fb.full_name)) = LOWER(TRIM(b.passenger_name)) THEN 0
                          WHEN a_fb.role = 'R03' THEN 1
                          ELSE 2
                        END ASC,
                        a_fb.id ASC
                      LIMIT 1)
                 )
                 LEFT JOIN vehicles v ON v.id = b.vehicle_id
                 LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 LEFT JOIN contracts ct ON ct.id = b.contract_id
                 LEFT JOIN vehicles cv ON cv.id = ct.paired_vehicle_id
                 LEFT JOIN driver_profiles cdp ON cdp.id = ct.paired_driver_id
                 LEFT JOIN accounts cda ON cda.id = cdp.account_id
                 LEFT JOIN branches br ON br.id = b.branch_id
                 WHERE b.customer_profile_id = ANY($1)
                   AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                   AND NOT (b.end_date < $2 OR b.start_date > $3)
                   AND ($4::text IS NULL OR UPPER(COALESCE(br.code, '')) = UPPER($4) OR UPPER(b.branch_id) = UPPER($4))
                 ORDER BY b.start_time ASC, b.booking_no ASC",
            )
            .bind(&cus_ids)
            .bind(&start_str)
            .bind(&end_str)
            .bind(branch_filter)
            .fetch_all(&state.db)
            .await?
        };

        let mut all_contract_ids = Vec::new();
        let mut all_fixed_veh_ids = Vec::new();
        for ct in &ct_rows {
            all_contract_ids.push(ct.get::<String, _>("id"));
            if ct
                .get::<String, _>("rental_model")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = ct.get::<Option<String>, _>("paired_vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }
        for bk in &bk_rows {
            if let Some(cid) = bk.get::<Option<String>, _>("contract_id") {
                all_contract_ids.push(cid);
            }
            if bk
                .get::<String, _>("rental_type")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = bk.get::<Option<String>, _>("vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }

        let mo_rows = if all_contract_ids.is_empty() && all_fixed_veh_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT contract_id, vehicle_id, off_date
                 FROM monthly_off_schedules
                 WHERE off_date >= $1 AND off_date <= $2
                   AND (contract_id = ANY($3) OR vehicle_id = ANY($4))",
            )
            .bind(&start_str)
            .bind(&end_str)
            .bind(&all_contract_ids)
            .bind(&all_fixed_veh_ids)
            .fetch_all(&state.db)
            .await?
        };

        let mut rows_json = Vec::with_capacity(customers.len());
        for cus in customers {
            let cid: String = cus.get("id");
            let ptype_raw: String = cus.get("profile_type");
            let ptype = if ptype_raw.eq_ignore_ascii_case("CORP") {
                "corp"
            } else {
                "individual"
            };
            let code: String = cus.get("code");
            let cname: String = cus.get("name");
            let phone = crate::domain::crypto_vault::decrypt_phone(&cus.get::<String, _>("phone"));
            let branch_code: String = cus
                .get::<Option<String>, _>("branch_code")
                .unwrap_or_else(|| "HN".to_string());

            let cus_cts: Vec<&sqlx::postgres::PgRow> = ct_rows
                .iter()
                .filter(|r| r.get::<String, _>("customer_profile_id") == cid)
                .collect();
            let primary_ct = cus_cts.first().copied();
            let rental_model = primary_ct
                .map(|r| map_ui_rental_type(&r.get::<String, _>("rental_model")))
                .unwrap_or_else(|| "spot".to_string());
            let paired_vehicle_id = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .unwrap_or_default();
            let paired_driver_id = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver_id"))
                .unwrap_or_default();
            let paired_plate = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_plate"))
                .unwrap_or_default();
            let paired_driver = primary_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver"))
                .unwrap_or_default();

            let cus_contract_ids: Vec<String> = cus_cts
                .iter()
                .map(|r| r.get::<String, _>("id"))
                .collect();
            let cus_fixed_vehs: Vec<String> = cus_cts
                .iter()
                .filter(|r| {
                    r.get::<String, _>("rental_model")
                        .eq_ignore_ascii_case("FIXED")
                })
                .filter_map(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .collect();

            let cus_bks: Vec<&sqlx::postgres::PgRow> = bk_rows
                .iter()
                .filter(|r| {
                    r.get::<Option<String>, _>("customer_profile_id")
                        .as_deref()
                        == Some(cid.as_str())
                })
                .collect();

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let is_cus_moff = mo_rows.iter().any(|mo| {
                    if mo.get::<String, _>("off_date") != *day {
                        return false;
                    }
                    let mo_cid: Option<String> = mo.get("contract_id");
                    let mo_vid: String = mo.get("vehicle_id");
                    mo_cid
                        .as_ref()
                        .is_some_and(|mc| cus_contract_ids.contains(mc))
                        || cus_fixed_vehs.contains(&mo_vid)
                });

                let mut day_trips = Vec::new();
                for bk in &cus_bks {
                    let bs: String = bk.get("start_date");
                    let be: String = bk.get("end_date");
                    if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                        continue;
                    }
                    let rtype: String = bk.get("rental_type");
                    let vid: Option<String> = bk.get("vehicle_id");
                    if rtype.eq_ignore_ascii_case("FIXED") {
                        let veh_is_off = vid.as_ref().is_some_and(|v_id| {
                            mo_rows.iter().any(|mo| {
                                mo.get::<String, _>("off_date") == *day
                                    && mo.get::<String, _>("vehicle_id") == *v_id
                            })
                        });
                        if veh_is_off {
                            continue;
                        }
                    }
                    day_trips.push(build_matrix_trip_cell_json(bk));
                }

                let cell_state = if let Some(first) = day_trips.first() {
                    first["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_cus_moff {
                    "MONTHLY_OFF".to_string()
                } else {
                    "EMPTY".to_string()
                };

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "monthlyOff": is_cus_moff,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": cid,
                "customer_id": cid,
                "name": cname,
                "customer_name": cname,
                "customerCode": code,
                "customer_code": code,
                "profileType": ptype,
                "profile_type": ptype_raw,
                "rentalModel": rental_model,
                "branch": branch_code,
                "phone": phone,
                "pairedVehicleId": paired_vehicle_id,
                "pairedDriverId": paired_driver_id,
                "pairedPlate": paired_plate,
                "pairedDriver": paired_driver,
                "monthTripCount": cus_bks.len(),
                "cells": cells,
            }));
        }

        return Ok(api_ok(serde_json::json!({
            "mode": "customer",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })));
    }

    if mode.eq_ignore_ascii_case("customer_account") || mode.eq_ignore_ascii_case("account") {
        fn push_customer_account_matrix_filters<'a>(
            qb: &mut QueryBuilder<'a, Postgres>,
            branch_filter: Option<&'a str>,
            search_kw: Option<&'a str>,
            start_str: &'a str,
            end_str: &'a str,
        ) {
            if let Some(br) = branch_filter {
                qb.push(
                    " AND (
                        UPPER(COALESCE(br_a.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(a.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push(
                    ") OR EXISTS (
                        SELECT 1 FROM bookings b_br
                        LEFT JOIN branches br1 ON br1.id = b_br.branch_id
                        WHERE (b_br.requester_account_id = a.id OR (c.id IS NOT NULL AND b_br.customer_profile_id = c.id))
                          AND (UPPER(COALESCE(br1.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(b_br.branch_id) = UPPER(")
                .push_bind(br)
                .push(
                    "))
                    ) OR (c.id IS NOT NULL AND EXISTS (
                        SELECT 1 FROM contracts ct_br
                        LEFT JOIN vehicles v_br ON v_br.id = ct_br.paired_vehicle_id
                        LEFT JOIN branches br3 ON br3.id = v_br.branch_id
                        WHERE ct_br.customer_profile_id = c.id
                          AND (UPPER(COALESCE(br3.code, '')) = UPPER(",
                )
                .push_bind(br)
                .push(") OR UPPER(COALESCE(v_br.branch_id, '')) = UPPER(")
                .push_bind(br)
                .push(")))))");
            }
            if let Some(kw) = search_kw {
                let pat = format!("%{}%", kw.to_lowercase());
                let (kw_bidx, kw_l4) = crate::domain::crypto_vault::phone_search_blind_tokens(kw);
                qb.push(" AND (LOWER(a.full_name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(a.id) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(a.phone, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR a.phone_bidx = ")
                    .push_bind(kw_bidx.clone())
                    .push(" OR a.phone_last4_bidx = ")
                    .push_bind(kw_l4.clone())
                    .push(" OR LOWER(COALESCE(a.email, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(a.dept_vi, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(a.role) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.name, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.code, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.id, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(c.phone, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR c.phone_bidx = ")
                    .push_bind(kw_bidx)
                    .push(" OR c.phone_last4_bidx = ")
                    .push_bind(kw_l4)
                    .push(
                        " OR EXISTS (
                            SELECT 1 FROM bookings b_kw
                            LEFT JOIN vehicles v_kw ON v_kw.id = b_kw.vehicle_id
                            LEFT JOIN driver_profiles dp_kw ON dp_kw.id = b_kw.driver_id
                            LEFT JOIN accounts da_kw ON da_kw.id = dp_kw.account_id
                            WHERE (b_kw.requester_account_id = a.id OR (c.id IS NOT NULL AND b_kw.customer_profile_id = c.id AND LOWER(b_kw.passenger_name) = LOWER(a.full_name)))
                              AND b_kw.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                              AND NOT (b_kw.end_date < ",
                    )
                    .push_bind(start_str)
                    .push(" OR b_kw.start_date > ")
                    .push_bind(end_str)
                    .push(") AND (LOWER(b_kw.booking_no) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(b_kw.passenger_name) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(v_kw.plate_no, '')) LIKE ")
                    .push_bind(pat.clone())
                    .push(" OR LOWER(COALESCE(da_kw.full_name, '')) LIKE ")
                    .push_bind(pat)
                    .push(")))");
            }
        }

        let mut count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT COUNT(*)
             FROM accounts a
             LEFT JOIN customer_profiles c ON c.id = a.customer_profile_id
             LEFT JOIN branches br_a ON br_a.id = a.branch_id
             WHERE a.role IN ('R03', 'R04', 'R05')
               AND UPPER(a.status) != 'LOCKED'",
        );
        push_customer_account_matrix_filters(
            &mut count_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        let total: i64 = count_qb.build_query_scalar().fetch_one(&state.db).await?;

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT a.id AS account_id,
                    a.role AS account_role,
                    a.status AS account_status,
                    a.full_name,
                    COALESCE(a.phone, '') AS phone,
                    COALESCE(a.email, '') AS email,
                    COALESCE(a.dept_vi, '') AS dept_vi,
                    a.customer_profile_id,
                    COALESCE(c.profile_type, 'INDIVIDUAL') AS profile_type,
                    COALESCE(c.code, '') AS customer_code,
                    COALESCE(c.name, a.full_name) AS customer_name,
                    COALESCE(
                        br_a.code,
                        (SELECT br.code FROM contracts ct0
                         JOIN vehicles v0 ON v0.id = ct0.paired_vehicle_id
                         JOIN branches br ON br.id = v0.branch_id
                         WHERE c.id IS NOT NULL AND ct0.customer_profile_id = c.id LIMIT 1),
                        (SELECT br.code FROM bookings b0
                         JOIN branches br ON br.id = b0.branch_id
                         WHERE b0.requester_account_id = a.id OR (c.id IS NOT NULL AND b0.customer_profile_id = c.id)
                         ORDER BY b0.start_date DESC LIMIT 1),
                        'HN'
                    ) AS branch_code,
                    COUNT(*) OVER (PARTITION BY COALESCE(c.id, 'ORPHAN:' || a.id)) AS group_account_count,
                    ROW_NUMBER() OVER (
                        PARTITION BY COALESCE(c.id, 'ORPHAN:' || a.id)
                        ORDER BY
                            CASE a.role WHEN 'R03' THEN 0 WHEN 'R04' THEN 1 ELSE 2 END ASC,
                            CASE WHEN EXISTS (
                                SELECT 1 FROM bookings b_acc
                                WHERE b_acc.requester_account_id = a.id
                                  AND b_acc.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                                  AND NOT (b_acc.end_date < ",
        );
        list_qb
            .push_bind(&start_str)
            .push(" OR b_acc.start_date > ")
            .push_bind(&end_str)
            .push(
                ")
                            ) THEN 0 ELSE 1 END ASC,
                            CASE WHEN UPPER(a.status) = 'ACTIVE' THEN 0 ELSE 1 END ASC,
                            LOWER(a.full_name) ASC,
                            a.id ASC
                    ) AS group_index
             FROM accounts a
             LEFT JOIN customer_profiles c ON c.id = a.customer_profile_id
             LEFT JOIN branches br_a ON br_a.id = a.branch_id
             WHERE a.role IN ('R03', 'R04', 'R05')
               AND UPPER(a.status) != 'LOCKED'",
            );
        push_customer_account_matrix_filters(
            &mut list_qb,
            branch_filter,
            search_kw,
            &start_str,
            &end_str,
        );
        // Strictly sort by Parent Customer Group keys FIRST so all accounts of the same customer
        // always stack contiguously top-to-bottom, then order accounts within each customer group.
        list_qb
            .push(
                " ORDER BY
                    CASE WHEN EXISTS (
                        SELECT 1 FROM bookings b_ord
                        WHERE (
                            (c.id IS NOT NULL AND b_ord.customer_profile_id = c.id)
                            OR (c.id IS NULL AND b_ord.requester_account_id = a.id)
                        )
                          AND b_ord.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                          AND NOT (b_ord.end_date < ",
            )
            .push_bind(&start_str)
            .push(" OR b_ord.start_date > ")
            .push_bind(&end_str)
            .push(
                ")
                    ) THEN 0 ELSE 1 END ASC,
                    CASE
                        WHEN UPPER(COALESCE(c.profile_type, '')) = 'CORP' THEN 0
                        WHEN c.id IS NOT NULL THEN 1
                        ELSE 2
                    END ASC,
                    group_account_count DESC,
                    UPPER(COALESCE(c.code, '')) ASC,
                    COALESCE(c.id, 'ORPHAN:' || a.id) ASC,
                    group_index ASC
                  LIMIT ",
            )
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let accounts = list_qb.build().fetch_all(&state.db).await?;
        let acc_ids: Vec<String> = accounts
            .iter()
            .map(|r| r.get::<String, _>("account_id"))
            .collect();
        let mut cus_ids: Vec<String> = accounts
            .iter()
            .filter_map(|r| r.get::<Option<String>, _>("customer_profile_id"))
            .collect();
        cus_ids.sort();
        cus_ids.dedup();

        let (colleague_rows, ct_rows, bk_rows) = if accounts.is_empty() {
            (Vec::new(), Vec::new(), Vec::new())
        } else {
            tokio::try_join!(
                async {
                    if cus_ids.is_empty() {
                        Ok::<Vec<sqlx::postgres::PgRow>, sqlx::Error>(Vec::new())
                    } else {
                        sqlx::query(
                            "SELECT id, customer_profile_id, LOWER(TRIM(full_name)) AS low_name
                             FROM accounts
                             WHERE customer_profile_id = ANY($1)
                               AND role IN ('R03', 'R04', 'R05')
                               AND UPPER(status) != 'LOCKED'",
                        )
                        .bind(&cus_ids)
                        .fetch_all(&state.db)
                        .await
                    }
                },
                async {
                    if cus_ids.is_empty() {
                        Ok::<Vec<sqlx::postgres::PgRow>, sqlx::Error>(Vec::new())
                    } else {
                        sqlx::query(
                            "SELECT ct.id, ct.customer_profile_id, ct.rental_model,
                                    ct.paired_vehicle_id, ct.paired_driver_id,
                                    v.plate_no AS paired_plate, da.full_name AS paired_driver,
                                    COALESCE(
                                        (SELECT ARRAY_AGG(caa.account_id)
                                         FROM contract_assigned_accounts caa
                                         WHERE caa.contract_id = ct.id),
                                        ARRAY[]::text[]
                                    ) AS assigned_accounts
                             FROM contracts ct
                             LEFT JOIN vehicles v ON v.id = ct.paired_vehicle_id
                             LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
                             LEFT JOIN accounts da ON da.id = dp.account_id
                             WHERE ct.customer_profile_id = ANY($1)
                             ORDER BY CASE UPPER(ct.rental_model) WHEN 'FIXED' THEN 0 WHEN 'SHARED' THEN 1 ELSE 2 END, ct.id ASC",
                        )
                        .bind(&cus_ids)
                        .fetch_all(&state.db)
                        .await
                    }
                },
                sqlx::query(
                    "SELECT b.id, b.booking_no, b.customer_profile_id, b.requester_account_id,
                            b.contract_id, b.passenger_name, b.rental_type, b.status,
                            b.is_walk_in, COALESCE(b.guest_phone, '') AS guest_phone,
                            COALESCE(ra.id, ra_fb.id, '') AS req_account_id,
                            COALESCE(ra.full_name, ra_fb.full_name, '') AS req_account_name,
                            COALESCE(ra.role, ra_fb.role, '') AS req_account_role,
                            COALESCE(ra.dept_vi, ra_fb.dept_vi, '') AS req_account_dept,
                            COALESCE(ra.email, ra_fb.email, '') AS req_account_email,
                            COALESCE(ra.phone, ra_fb.phone, '') AS req_account_phone,
                            COALESCE(cp.code, '') AS customer_code,
                            COALESCE(cp.name, '') AS customer_name,
                            COALESCE(cp.profile_type, '') AS customer_profile_type,
                            COALESCE(b.trip_step, 'WAITING') AS trip_step,
                            b.is_substitute_bu, b.color_state, b.mail_sent, b.start_date, b.end_date,
                            b.start_time, b.end_time, b.vehicle_id, b.driver_id,
                            v.plate_no, da.full_name AS driver_name,
                            ct.rental_model AS contract_model,
                            ct.paired_vehicle_id AS fixed_vehicle_id,
                            ct.paired_driver_id AS fixed_driver_id,
                            cv.plate_no AS fixed_vehicle_plate,
                            cda.full_name AS fixed_driver_name
                     FROM bookings b
                     LEFT JOIN customer_profiles cp ON cp.id = b.customer_profile_id
                     LEFT JOIN accounts ra ON ra.id = b.requester_account_id
                     LEFT JOIN accounts ra_fb ON ra.id IS NULL AND b.is_walk_in = 0 AND ra_fb.id = COALESCE(
                         (SELECT caa.account_id FROM contract_assigned_accounts caa WHERE b.contract_id IS NOT NULL AND caa.contract_id = b.contract_id LIMIT 1),
                         (SELECT a_fb.id FROM accounts a_fb
                          WHERE b.customer_profile_id IS NOT NULL
                            AND a_fb.customer_profile_id = b.customer_profile_id
                            AND a_fb.role IN ('R03', 'R04', 'R05')
                            AND UPPER(a_fb.status) != 'LOCKED'
                          ORDER BY
                            CASE
                              WHEN LOWER(TRIM(a_fb.full_name)) = LOWER(TRIM(b.passenger_name)) THEN 0
                              WHEN a_fb.role = 'R03' THEN 1
                              ELSE 2
                            END ASC,
                            a_fb.id ASC
                          LIMIT 1)
                     )
                     LEFT JOIN vehicles v ON v.id = b.vehicle_id
                     LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                     LEFT JOIN accounts da ON da.id = dp.account_id
                     LEFT JOIN contracts ct ON ct.id = b.contract_id
                     LEFT JOIN vehicles cv ON cv.id = ct.paired_vehicle_id
                     LEFT JOIN driver_profiles cdp ON cdp.id = ct.paired_driver_id
                     LEFT JOIN accounts cda ON cda.id = cdp.account_id
                     LEFT JOIN branches br ON br.id = b.branch_id
                     WHERE (b.requester_account_id = ANY($1) OR b.customer_profile_id = ANY($2))
                       AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                       AND NOT (b.end_date < $3 OR b.start_date > $4)
                       AND ($5::text IS NULL OR UPPER(COALESCE(br.code, '')) = UPPER($5) OR UPPER(b.branch_id) = UPPER($5))
                     ORDER BY b.start_time ASC, b.booking_no ASC",
                )
                .bind(&acc_ids)
                .bind(&cus_ids)
                .bind(&start_str)
                .bind(&end_str)
                .bind(branch_filter)
                .fetch_all(&state.db),
            )?
        };

        let mut all_contract_ids = Vec::new();
        let mut all_fixed_veh_ids = Vec::new();
        for ct in &ct_rows {
            all_contract_ids.push(ct.get::<String, _>("id"));
            if ct
                .get::<String, _>("rental_model")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = ct.get::<Option<String>, _>("paired_vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }
        for bk in &bk_rows {
            if let Some(cid) = bk.get::<Option<String>, _>("contract_id") {
                all_contract_ids.push(cid);
            }
            if bk
                .get::<String, _>("rental_type")
                .eq_ignore_ascii_case("FIXED")
            {
                if let Some(vid) = bk.get::<Option<String>, _>("vehicle_id") {
                    all_fixed_veh_ids.push(vid);
                }
            }
        }

        let mo_rows = if all_contract_ids.is_empty() && all_fixed_veh_ids.is_empty() {
            Vec::new()
        } else {
            sqlx::query(
                "SELECT contract_id, vehicle_id, off_date
                 FROM monthly_off_schedules
                 WHERE off_date >= $1 AND off_date <= $2
                   AND (contract_id = ANY($3) OR vehicle_id = ANY($4))",
            )
            .bind(&start_str)
            .bind(&end_str)
            .bind(&all_contract_ids)
            .bind(&all_fixed_veh_ids)
            .fetch_all(&state.db)
            .await?
        };

        let mut rows_json = Vec::with_capacity(accounts.len());
        for acc in accounts {
            let aid: String = acc.get("account_id");
            let role: String = acc.get("account_role");
            let status_raw: String = acc.get("account_status");
            let full_name: String = acc.get("full_name");
            let acc_name_low = full_name.trim().to_lowercase();
            let phone = crate::domain::crypto_vault::decrypt_phone(&acc.get::<String, _>("phone"));
            let email: String = acc.get("email");
            let dept: String = acc.get("dept_vi");
            let cpid_opt: Option<String> = acc.get("customer_profile_id");
            let ptype_raw: String = acc.get("profile_type");
            let ptype = if ptype_raw.eq_ignore_ascii_case("CORP") {
                "corp"
            } else {
                "individual"
            };
            let ccode: String = acc.get("customer_code");
            let cname: String = acc.get("customer_name");
            let branch_code: String = acc
                .get::<Option<String>, _>("branch_code")
                .unwrap_or_else(|| "HN".to_string());
            let group_account_count: i64 = acc.get("group_account_count");
            let group_index: i64 = acc.get("group_index");
            let group_key = cpid_opt
                .clone()
                .unwrap_or_else(|| format!("ORPHAN:{aid}"));

            let other_colleague_names: std::collections::HashSet<String> = if ptype == "corp" {
                if let Some(ref cpid) = cpid_opt {
                    colleague_rows
                        .iter()
                        .filter(|r| {
                            r.get::<Option<String>, _>("customer_profile_id").as_deref()
                                == Some(cpid.as_str())
                                && r.get::<String, _>("id") != aid
                        })
                        .map(|r| r.get::<String, _>("low_name"))
                        .filter(|s| !s.is_empty() && *s != acc_name_low)
                        .collect()
                } else {
                    std::collections::HashSet::new()
                }
            } else {
                std::collections::HashSet::new()
            };

            let cus_cts: Vec<&sqlx::postgres::PgRow> = if let Some(ref cpid) = cpid_opt {
                ct_rows
                    .iter()
                    .filter(|r| r.get::<String, _>("customer_profile_id") == *cpid)
                    .collect()
            } else {
                Vec::new()
            };

            let personal_cts: Vec<&sqlx::postgres::PgRow> = cus_cts
                .iter()
                .copied()
                .filter(|r| {
                    if ptype == "individual" {
                        return true;
                    }
                    let assigned: Vec<String> = r.get("assigned_accounts");
                    assigned.iter().any(|x| x == &aid)
                })
                .collect();

            let shared_ct = cus_cts.iter().copied().find(|r| {
                r.get::<String, _>("rental_model")
                    .eq_ignore_ascii_case("SHARED")
            });
            let primary_personal_ct = personal_cts.first().copied();

            let rental_model = if let Some(pct) = primary_personal_ct {
                map_ui_rental_type(&pct.get::<String, _>("rental_model"))
            } else if shared_ct.is_some() {
                "shared".to_string()
            } else if !cus_cts.is_empty() {
                "spot".to_string()
            } else {
                "spot".to_string()
            };

            let paired_vehicle_id = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .unwrap_or_default();
            let paired_driver_id = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver_id"))
                .unwrap_or_default();
            let paired_plate = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_plate"))
                .unwrap_or_default();
            let paired_driver = primary_personal_ct
                .and_then(|r| r.get::<Option<String>, _>("paired_driver"))
                .unwrap_or_default();

            let personal_contract_ids: Vec<String> = personal_cts
                .iter()
                .map(|r| r.get::<String, _>("id"))
                .collect();
            let personal_fixed_vehs: Vec<String> = personal_cts
                .iter()
                .filter(|r| {
                    r.get::<String, _>("rental_model")
                        .eq_ignore_ascii_case("FIXED")
                })
                .filter_map(|r| r.get::<Option<String>, _>("paired_vehicle_id"))
                .collect();

            let group_trip_count = if let Some(ref cpid) = cpid_opt {
                bk_rows
                    .iter()
                    .filter(|r| {
                        r.get::<Option<String>, _>("customer_profile_id").as_deref()
                            == Some(cpid.as_str())
                    })
                    .count()
            } else {
                bk_rows
                    .iter()
                    .filter(|r| {
                        r.get::<Option<String>, _>("requester_account_id").as_deref()
                            == Some(aid.as_str())
                    })
                    .count()
            };

            let acc_bks: Vec<&sqlx::postgres::PgRow> = bk_rows
                .iter()
                .filter(|bk| {
                    let req_uid = bk
                        .get::<Option<String>, _>("requester_account_id")
                        .unwrap_or_default();
                    let req_uid_trim = req_uid.trim();
                    let bk_pax_low = bk
                        .get::<String, _>("passenger_name")
                        .trim()
                        .to_lowercase();
                    let is_other_colleague =
                        !bk_pax_low.is_empty() && other_colleague_names.contains(&bk_pax_low);

                    if !req_uid_trim.is_empty() {
                        return req_uid_trim == aid && !is_other_colleague;
                    }

                    let same_cprof = cpid_opt.is_some()
                        && bk.get::<Option<String>, _>("customer_profile_id") == cpid_opt;
                    if !same_cprof || is_other_colleague {
                        return false;
                    }
                    if ptype == "individual" {
                        return true;
                    }
                    if !acc_name_low.is_empty() && bk_pax_low == acc_name_low {
                        return true;
                    }
                    let bk_ct = bk
                        .get::<Option<String>, _>("contract_id")
                        .unwrap_or_default();
                    !bk_ct.is_empty()
                        && personal_contract_ids.contains(&bk_ct)
                        && (bk_pax_low.is_empty()
                            || (!acc_name_low.is_empty() && bk_pax_low.contains(&acc_name_low)))
                })
                .collect();

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let is_acc_moff = mo_rows.iter().any(|mo| {
                    if mo.get::<String, _>("off_date") != *day {
                        return false;
                    }
                    let mo_cid: Option<String> = mo.get("contract_id");
                    let mo_vid: String = mo.get("vehicle_id");
                    mo_cid
                        .as_ref()
                        .is_some_and(|mc| personal_contract_ids.contains(mc))
                        || personal_fixed_vehs.contains(&mo_vid)
                });

                let mut day_trips = Vec::new();
                for bk in &acc_bks {
                    let bs: String = bk.get("start_date");
                    let be: String = bk.get("end_date");
                    if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                        continue;
                    }
                    let rtype: String = bk.get("rental_type");
                    let vid: Option<String> = bk.get("vehicle_id");
                    if rtype.eq_ignore_ascii_case("FIXED") {
                        let veh_is_off = vid.as_ref().is_some_and(|v_id| {
                            mo_rows.iter().any(|mo| {
                                mo.get::<String, _>("off_date") == *day
                                    && mo.get::<String, _>("vehicle_id") == *v_id
                            })
                        });
                        if veh_is_off {
                            continue;
                        }
                    }
                    day_trips.push(build_matrix_trip_cell_json(bk));
                }

                let cell_state = if let Some(first) = day_trips.first() {
                    first["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_acc_moff {
                    "MONTHLY_OFF".to_string()
                } else {
                    "EMPTY".to_string()
                };

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "monthlyOff": is_acc_moff,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": aid,
                "account_id": aid,
                "name": full_name,
                "accountRole": role,
                "accountStatus": status_raw.to_lowercase(),
                "dept": dept,
                "phone": phone,
                "email": email,
                "customerProfileId": cpid_opt,
                "customer_id": cpid_opt,
                "customer_name": cname,
                "customerCode": ccode,
                "customer_code": ccode,
                "profileType": ptype,
                "profile_type": ptype_raw,
                "rentalModel": rental_model,
                "branch": branch_code,
                "pairedVehicleId": paired_vehicle_id,
                "pairedDriverId": paired_driver_id,
                "pairedPlate": paired_plate,
                "pairedDriver": paired_driver,
                "monthTripCount": acc_bks.len(),
                "groupKey": group_key,
                "groupAccountCount": group_account_count,
                "groupIndex": group_index,
                "groupTripCount": group_trip_count,
                "cells": cells,
            }));
        }

        return Ok(api_ok(serde_json::json!({
            "mode": "customer_account",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })));
    }

    if mode.eq_ignore_ascii_case("driver") {
        let mut count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT COUNT(*)
             FROM driver_profiles d
             JOIN accounts a ON a.id = d.account_id
             LEFT JOIN branches br ON br.id = d.branch_id
             LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
             WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            count_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(d.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            count_qb
                .push(" AND (LOWER(a.full_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(d.id) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(v.plate_no, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }
        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT d.*, a.full_name, a.phone, br.code AS branch_code, v.plate_no
             FROM driver_profiles d
             JOIN accounts a ON a.id = d.account_id
             LEFT JOIN branches br ON br.id = d.branch_id
             LEFT JOIN vehicles v ON v.id = d.default_vehicle_id
             WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            list_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(d.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            list_qb
                .push(" AND (LOWER(a.full_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(d.id) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(v.plate_no, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }
        list_qb
            .push(" ORDER BY REPLACE(d.created_at, 'T', ' ') DESC, LENGTH(d.id) DESC, d.id DESC LIMIT ")
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let (total, drivers) = tokio::try_join!(
            count_qb.build_query_scalar::<i64>().fetch_one(&state.db),
            list_qb.build().fetch_all(&state.db),
        )?;

        let drv_ids: Vec<String> = drivers.iter().map(|r| r.get::<String, _>("id")).collect();
        let (all_leaves, all_bks, all_moffs, all_ci_rows) = if drv_ids.is_empty() {
            (Vec::new(), Vec::new(), Vec::new(), Vec::new())
        } else {
            tokio::try_join!(
                sqlx::query(
                    "SELECT driver_id, leave_type, session, from_date, to_date, COALESCE(note, '') AS note
                     FROM driver_leave_periods
                     WHERE driver_id = ANY($1) AND NOT (to_date < $2 OR from_date > $3)",
                )
                .bind(&drv_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT b.id, b.booking_no, b.driver_id, b.passenger_name, b.rental_type, b.status,
                            b.is_walk_in, COALESCE(b.guest_phone, '') AS guest_phone,
                            COALESCE(ra.id, ra_fb.id, '') AS req_account_id,
                            COALESCE(ra.full_name, ra_fb.full_name, '') AS req_account_name,
                            COALESCE(ra.role, ra_fb.role, '') AS req_account_role,
                            COALESCE(ra.dept_vi, ra_fb.dept_vi, '') AS req_account_dept,
                            COALESCE(ra.email, ra_fb.email, '') AS req_account_email,
                            COALESCE(ra.phone, ra_fb.phone, '') AS req_account_phone,
                            COALESCE(cp.code, '') AS customer_code,
                            COALESCE(cp.name, '') AS customer_name,
                            COALESCE(cp.profile_type, '') AS customer_profile_type,
                            COALESCE(b.trip_step, 'WAITING') AS trip_step,
                            b.is_substitute_bu, b.color_state, b.mail_sent, b.start_date, b.end_date,
                            b.start_time, b.end_time, b.vehicle_id,
                            v.plate_no, da.full_name AS driver_name,
                            ct.rental_model AS contract_model,
                            ct.paired_vehicle_id AS fixed_vehicle_id,
                            ct.paired_driver_id AS fixed_driver_id,
                            cv.plate_no AS fixed_vehicle_plate,
                            cda.full_name AS fixed_driver_name
                     FROM bookings b
                     LEFT JOIN customer_profiles cp ON cp.id = b.customer_profile_id
                     LEFT JOIN accounts ra ON ra.id = b.requester_account_id
                     LEFT JOIN accounts ra_fb ON ra.id IS NULL AND b.is_walk_in = 0 AND ra_fb.id = COALESCE(
                         (SELECT caa.account_id FROM contract_assigned_accounts caa WHERE b.contract_id IS NOT NULL AND caa.contract_id = b.contract_id LIMIT 1),
                         (SELECT a_fb.id FROM accounts a_fb
                          WHERE b.customer_profile_id IS NOT NULL
                            AND a_fb.customer_profile_id = b.customer_profile_id
                            AND a_fb.role IN ('R03', 'R04', 'R05')
                            AND UPPER(a_fb.status) != 'LOCKED'
                          ORDER BY
                            CASE
                              WHEN LOWER(TRIM(a_fb.full_name)) = LOWER(TRIM(b.passenger_name)) THEN 0
                              WHEN a_fb.role = 'R03' THEN 1
                              ELSE 2
                            END ASC,
                            a_fb.id ASC
                          LIMIT 1)
                     )
                     LEFT JOIN vehicles v ON v.id = b.vehicle_id
                     LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                     LEFT JOIN accounts da ON da.id = dp.account_id
                     LEFT JOIN contracts ct ON ct.id = b.contract_id
                     LEFT JOIN vehicles cv ON cv.id = ct.paired_vehicle_id
                     LEFT JOIN driver_profiles cdp ON cdp.id = ct.paired_driver_id
                     LEFT JOIN accounts cda ON cda.id = cdp.account_id
                     WHERE b.driver_id = ANY($1)
                       AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                       AND NOT (b.end_date < $2 OR b.start_date > $3)
                     ORDER BY b.start_time ASC, b.booking_no ASC",
                )
                .bind(&drv_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT driver_id, vehicle_id, off_date
                     FROM monthly_off_schedules
                     WHERE off_date >= $1 AND off_date <= $2",
                )
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT driver_id, checkin_date, checkin_time, app_address, vehicle_address
                     FROM driver_checkins
                     WHERE driver_id = ANY($1) AND ((checkin_date >= $2 AND checkin_date <= $3) OR checkin_date = $4)
                     ORDER BY checkin_time ASC",
                )
                .bind(&drv_ids)
                .bind(&start_str)
                .bind(&end_str)
                .bind(kpi_date)
                .fetch_all(&state.db),
            )?
        };

        let mut leaves_by_drv: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for lv in all_leaves {
            let did: String = lv.get("driver_id");
            leaves_by_drv.entry(did).or_default().push(lv);
        }

        let mut bks_by_drv: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for bk in all_bks {
            if let Some(did) = bk.get::<Option<String>, _>("driver_id") {
                bks_by_drv.entry(did).or_default().push(bk);
            }
        }

        let mut drv_moff_set: std::collections::HashSet<(String, String)> =
            std::collections::HashSet::new();
        let mut veh_moff_set: std::collections::HashSet<(String, String)> =
            std::collections::HashSet::new();
        for mo in all_moffs {
            let od: String = mo.get("off_date");
            if let Some(did) = mo.get::<Option<String>, _>("driver_id") {
                drv_moff_set.insert((did, od.clone()));
            }
            if let Some(vid) = mo.get::<Option<String>, _>("vehicle_id") {
                veh_moff_set.insert((vid, od));
            }
        }

        let mut ci_by_drv_date: HashMap<(String, String), (String, String, String)> =
            HashMap::new();
        for cr in all_ci_rows {
            ci_by_drv_date.insert(
                (cr.get("driver_id"), cr.get("checkin_date")),
                (
                    cr.get("checkin_time"),
                    cr.get("app_address"),
                    cr.get("vehicle_address"),
                ),
            );
        }

        let mut rows_json = Vec::with_capacity(drivers.len());
        for drv in drivers {
            let did: String = drv.get("id");
            let langs_csv: String = drv.get("spoken_langs_csv");
            let langs: Vec<String> = langs_csv
                .split(',')
                .map(|s| s.trim().to_uppercase())
                .filter(|s| !s.is_empty())
                .collect();

            let leaves = leaves_by_drv.get(&did);
            let bks = bks_by_drv.get(&did);
            let today_ci = ci_by_drv_date
                .get(&(did.clone(), kpi_date.to_string()))
                .cloned();

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let leave_hit = leaves.and_then(|lvs| {
                    lvs.iter().find(|lv| {
                        let f: String = lv.get("from_date");
                        let t: String = lv.get("to_date");
                        day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                    })
                });

                let mut day_trips = Vec::new();
                if let Some(drv_bks) = bks {
                    for bk in drv_bks {
                        let bs: String = bk.get("start_date");
                        let be: String = bk.get("end_date");
                        if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                            continue;
                        }
                        let rtype: String = bk.get("rental_type");
                        let vid: Option<String> = bk.get("vehicle_id");
                        if rtype == "FIXED" {
                            if let Some(ref v_id) = vid {
                                if veh_moff_set.contains(&(v_id.clone(), day.clone())) {
                                    continue;
                                }
                            }
                        }
                        day_trips.push(build_matrix_trip_cell_json(bk));
                    }
                }

                let is_moff = drv_moff_set.contains(&(did.clone(), day.clone()));
                let cell_state = if leave_hit.is_some() {
                    "LEAVE".to_string()
                } else if let Some(first) = day_trips.first() {
                    first["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_moff {
                    "MONTHLY_OFF".to_string()
                } else {
                    "EMPTY".to_string()
                };

                let leave_json = leave_hit.map(|lv| {
                    serde_json::json!({
                        "type": lv.get::<String, _>("leave_type").to_lowercase(),
                        "session": lv.get::<String, _>("session").to_lowercase(),
                        "from": lv.get::<String, _>("from_date"),
                        "to": lv.get::<String, _>("to_date"),
                        "note": lv.get::<String, _>("note"),
                    })
                });

                let day_ci = ci_by_drv_date.get(&(did.clone(), day.clone()));
                let uncheckin_alert = !day_trips.is_empty()
                    && day_ci.is_none()
                    && day.as_str() <= today_iso.as_str();

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "checked_in": day_ci.is_some(),
                    "checkin_time": day_ci.map(|c| c.0.clone()),
                    "checkin_app_address": day_ci.map(|c| c.1.clone()).unwrap_or_default(),
                    "checkin_vehicle_address": day_ci.map(|c| c.2.clone()).unwrap_or_default(),
                    "uncheckin_alert": uncheckin_alert,
                    "leave": leave_json,
                    "monthlyOff": is_moff,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": did,
                "driver_id": did,
                "name": drv.get::<String, _>("full_name"),
                "driver_name": drv.get::<String, _>("full_name"),
                "phone": crate::domain::crypto_vault::decrypt_phone(&drv.get::<String, _>("phone")),
                "license": drv.get::<String, _>("license_class"),
                "license_class": drv.get::<String, _>("license_class"),
                "langs": langs,
                "branch": drv.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                "defaultVehicleId": drv.get::<Option<String>, _>("default_vehicle_id"),
                "default_vehicle_id": drv.get::<Option<String>, _>("default_vehicle_id"),
                "default_plate": drv.get::<Option<String>, _>("plate_no"),
                "gps_lat": drv.get::<f64, _>("gps_lat"),
                "gps_lng": drv.get::<f64, _>("gps_lng"),
                "gps_address": drv.get::<String, _>("gps_address"),
                "checked_in_today": today_ci.is_some(),
                "checkin_time_today": today_ci.as_ref().map(|c| c.0.clone()),
                "checkin_app_address_today": today_ci.as_ref().map(|c| c.1.clone()).unwrap_or_default(),
                "checkin_vehicle_address_today": today_ci.as_ref().map(|c| c.2.clone()).unwrap_or_default(),
                "cells": cells
            }));
        }

        Ok(api_ok(serde_json::json!({
            "mode": "driver",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })))
    } else {
        let mut count_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT COUNT(DISTINCT v.id)
             FROM vehicles v
             LEFT JOIN branches br ON br.id = v.branch_id
             LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
             LEFT JOIN accounts a ON a.id = d.account_id
             WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            count_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(v.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            count_qb
                .push(" AND (LOWER(v.plate_no) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(v.model_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(a.full_name, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }

        let mut list_qb: QueryBuilder<Postgres> = QueryBuilder::new(
            "SELECT sub.* FROM (
                SELECT DISTINCT ON (v.id) v.id, v.plate_no, v.model_name, v.seats, v.min_license, v.idle_days, v.created_at,
                       COALESCE(v.inspection_expiry_date, '') AS inspection_expiry_date,
                       br.code AS branch_code, d.id AS paired_driver_id, a.full_name AS paired_driver_name
                FROM vehicles v
                LEFT JOIN branches br ON br.id = v.branch_id
                LEFT JOIN driver_profiles d ON d.default_vehicle_id = v.id
                LEFT JOIN accounts a ON a.id = d.account_id
                WHERE 1=1",
        );
        if let Some(br) = branch_filter {
            list_qb
                .push(" AND (UPPER(br.code) = UPPER(")
                .push_bind(br)
                .push(") OR UPPER(v.branch_id) = UPPER(")
                .push_bind(br)
                .push("))");
        }
        if let Some(kw) = search_kw {
            let pat = format!("%{}%", kw.to_lowercase());
            list_qb
                .push(" AND (LOWER(v.plate_no) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(v.model_name) LIKE ")
                .push_bind(pat.clone())
                .push(" OR LOWER(COALESCE(a.full_name, '')) LIKE ")
                .push_bind(pat)
                .push(")");
        }
        list_qb
            .push(" ORDER BY v.id ASC) sub ORDER BY REPLACE(sub.created_at, 'T', ' ') DESC, LENGTH(sub.id) DESC, sub.id DESC LIMIT ")
            .push_bind(per_page)
            .push(" OFFSET ")
            .push_bind(offset);

        let (total, vehicles) = tokio::try_join!(
            count_qb.build_query_scalar::<i64>().fetch_one(&state.db),
            list_qb.build().fetch_all(&state.db),
        )?;

        let veh_ids: Vec<String> = vehicles.iter().map(|r| r.get::<String, _>("id")).collect();
        let (all_maints, all_moffs, all_warmups, all_bks) = if veh_ids.is_empty() {
            (Vec::new(), Vec::new(), Vec::new(), Vec::new())
        } else {
            tokio::try_join!(
                sqlx::query(
                    "SELECT vehicle_id, maint_type, from_date, to_date, COALESCE(note, '') AS note
                     FROM vehicle_maintenance_periods
                     WHERE vehicle_id = ANY($1) AND NOT (to_date < $2 OR from_date > $3)",
                )
                .bind(&veh_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT vehicle_id, off_date
                     FROM monthly_off_schedules
                     WHERE vehicle_id = ANY($1) AND off_date >= $2 AND off_date <= $3",
                )
                .bind(&veh_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT vehicle_id, scheduled_date
                     FROM vehicle_warmup_schedules
                     WHERE vehicle_id = ANY($1) AND scheduled_date >= $2 AND scheduled_date <= $3",
                )
                .bind(&veh_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
                sqlx::query(
                    "SELECT b.id, b.booking_no, b.vehicle_id, b.driver_id, b.passenger_name, b.rental_type, b.status,
                            b.is_walk_in, COALESCE(b.guest_phone, '') AS guest_phone,
                            COALESCE(ra.id, ra_fb.id, '') AS req_account_id,
                            COALESCE(ra.full_name, ra_fb.full_name, '') AS req_account_name,
                            COALESCE(ra.role, ra_fb.role, '') AS req_account_role,
                            COALESCE(ra.dept_vi, ra_fb.dept_vi, '') AS req_account_dept,
                            COALESCE(ra.email, ra_fb.email, '') AS req_account_email,
                            COALESCE(ra.phone, ra_fb.phone, '') AS req_account_phone,
                            COALESCE(cp.code, '') AS customer_code,
                            COALESCE(cp.name, '') AS customer_name,
                            COALESCE(cp.profile_type, '') AS customer_profile_type,
                            COALESCE(b.trip_step, 'WAITING') AS trip_step,
                            b.is_substitute_bu, b.color_state, b.mail_sent, b.start_date, b.end_date,
                            b.start_time, b.end_time,
                            v.plate_no, da.full_name AS driver_name,
                            ct.rental_model AS contract_model,
                            ct.paired_vehicle_id AS fixed_vehicle_id,
                            ct.paired_driver_id AS fixed_driver_id,
                            cv.plate_no AS fixed_vehicle_plate,
                            cda.full_name AS fixed_driver_name
                     FROM bookings b
                     LEFT JOIN customer_profiles cp ON cp.id = b.customer_profile_id
                     LEFT JOIN accounts ra ON ra.id = b.requester_account_id
                     LEFT JOIN accounts ra_fb ON ra.id IS NULL AND b.is_walk_in = 0 AND ra_fb.id = COALESCE(
                         (SELECT caa.account_id FROM contract_assigned_accounts caa WHERE b.contract_id IS NOT NULL AND caa.contract_id = b.contract_id LIMIT 1),
                         (SELECT a_fb.id FROM accounts a_fb
                          WHERE b.customer_profile_id IS NOT NULL
                            AND a_fb.customer_profile_id = b.customer_profile_id
                            AND a_fb.role IN ('R03', 'R04', 'R05')
                            AND UPPER(a_fb.status) != 'LOCKED'
                          ORDER BY
                            CASE
                              WHEN LOWER(TRIM(a_fb.full_name)) = LOWER(TRIM(b.passenger_name)) THEN 0
                              WHEN a_fb.role = 'R03' THEN 1
                              ELSE 2
                            END ASC,
                            a_fb.id ASC
                          LIMIT 1)
                     )
                     LEFT JOIN vehicles v ON v.id = b.vehicle_id
                     LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
                     LEFT JOIN accounts da ON da.id = dp.account_id
                     LEFT JOIN contracts ct ON ct.id = b.contract_id
                     LEFT JOIN vehicles cv ON cv.id = ct.paired_vehicle_id
                     LEFT JOIN driver_profiles cdp ON cdp.id = ct.paired_driver_id
                     LEFT JOIN accounts cda ON cda.id = cdp.account_id
                     WHERE b.vehicle_id = ANY($1)
                       AND b.status NOT IN ('DRAFT', 'REJECTED', 'CANCELLED')
                       AND NOT (b.end_date < $2 OR b.start_date > $3)
                     ORDER BY b.start_time ASC, b.booking_no ASC",
                )
                .bind(&veh_ids)
                .bind(&start_str)
                .bind(&end_str)
                .fetch_all(&state.db),
            )?
        };

        let mut maints_by_veh: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for m in all_maints {
            let vid: String = m.get("vehicle_id");
            maints_by_veh.entry(vid).or_default().push(m);
        }

        let mut veh_moff_set: std::collections::HashSet<(String, String)> =
            std::collections::HashSet::new();
        for mo in all_moffs {
            let vid: String = mo.get("vehicle_id");
            let od: String = mo.get("off_date");
            veh_moff_set.insert((vid, od));
        }

        let mut veh_warmup_set: std::collections::HashSet<(String, String)> =
            std::collections::HashSet::new();
        for wu in all_warmups {
            let vid: String = wu.get("vehicle_id");
            let wd: String = wu.get("scheduled_date");
            veh_warmup_set.insert((vid, wd));
        }

        let mut bks_by_veh: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
        for bk in all_bks {
            if let Some(vid) = bk.get::<Option<String>, _>("vehicle_id") {
                bks_by_veh.entry(vid).or_default().push(bk);
            }
        }

        let today_naive = chrono::NaiveDate::parse_from_str(&today_iso, "%Y-%m-%d").ok();

        let mut rows_json = Vec::with_capacity(vehicles.len());
        for veh in vehicles {
            let vid: String = veh.get("id");
            let idle_days: i64 = veh.get("idle_days");
            let insp_exp: String = veh.get("inspection_expiry_date");
            let insp_exp_trim = insp_exp.trim().to_string();
            let (insp_days_left, insp_status) = if insp_exp_trim.is_empty() {
                (None, "UNSET".to_string())
            } else if let (Ok(exp_d), Some(td)) = (
                chrono::NaiveDate::parse_from_str(&insp_exp_trim, "%Y-%m-%d"),
                today_naive,
            ) {
                let dl = (exp_d - td).num_days();
                let st = if dl < 0 {
                    "EXPIRED"
                } else if dl == 0 {
                    "DUE"
                } else if dl <= 30 {
                    "EXPIRING_SOON"
                } else {
                    "VALID"
                };
                (Some(dl), st.to_string())
            } else {
                (None, "UNSET".to_string())
            };

            let maints = maints_by_veh.get(&vid);
            let bks = bks_by_veh.get(&vid);

            let mut cells = Vec::with_capacity(day_list.len());
            for day in &day_list {
                let maint_hit = maints.and_then(|ms| {
                    ms.iter().find(|m| {
                        let f: String = m.get("from_date");
                        let t: String = m.get("to_date");
                        day.as_str() >= f.as_str() && day.as_str() <= t.as_str()
                    })
                });
                let is_moff = veh_moff_set.contains(&(vid.clone(), day.clone()));
                let is_insp_expired =
                    !insp_exp_trim.is_empty() && day.as_str() > insp_exp_trim.as_str();

                let day_trips: Vec<serde_json::Value> = bks
                    .map(|list| {
                        list.iter()
                            .filter(|bk| {
                                let bs: String = bk.get("start_date");
                                let be: String = bk.get("end_date");
                                if day.as_str() < bs.as_str() || day.as_str() > be.as_str() {
                                    return false;
                                }
                                let rtype: String = bk.get("rental_type");
                                if rtype == "FIXED" && is_moff {
                                    return false;
                                }
                                true
                            })
                            .map(build_matrix_trip_cell_json)
                            .collect()
                    })
                    .unwrap_or_default();

                let is_warmup = veh_warmup_set.contains(&(vid.clone(), day.clone()))
                    || (idle_days >= 5 && *day == today_iso && day_trips.is_empty());

                let cell_state = if maint_hit.is_some() {
                    "RED".to_string()
                } else if is_insp_expired && day_trips.is_empty() {
                    "INSPECTION_EXPIRED".to_string()
                } else if !day_trips.is_empty() {
                    day_trips[0]["colorState"]
                        .as_str()
                        .unwrap_or("green")
                        .to_uppercase()
                } else if is_moff {
                    "MONTHLY_OFF".to_string()
                } else if is_warmup {
                    "WARMUP".to_string()
                } else {
                    "EMPTY".to_string()
                };

                let maint_json = maint_hit.map(|m| {
                    let mt: String = m.get("maint_type");
                    serde_json::json!({
                        "type": norm_maint_kind(&mt),
                        "from": m.get::<String, _>("from_date"),
                        "to": m.get::<String, _>("to_date"),
                        "note": m.get::<String, _>("note"),
                    })
                });

                cells.push(serde_json::json!({
                    "date": day,
                    "state": cell_state,
                    "trip_count": day_trips.len(),
                    "has_multi_leg": day_trips.len() > 1,
                    "maint": maint_json,
                    "monthlyOff": is_moff,
                    "inspectionExpired": is_insp_expired,
                    "warmup": is_warmup,
                    "trips": day_trips,
                }));
            }

            rows_json.push(serde_json::json!({
                "id": vid,
                "vehicle_id": vid,
                "plate": veh.get::<String, _>("plate_no"),
                "plate_no": veh.get::<String, _>("plate_no"),
                "model": veh.get::<String, _>("model_name"),
                "model_name": veh.get::<String, _>("model_name"),
                "seats": veh.get::<i64, _>("seats"),
                "minLicense": veh.get::<String, _>("min_license"),
                "min_license": veh.get::<String, _>("min_license"),
                "idleDays": idle_days,
                "inspectionExpiryDate": insp_exp_trim,
                "inspectionDaysLeft": insp_days_left,
                "inspectionStatus": insp_status,
                "branch": veh.get::<Option<String>, _>("branch_code").unwrap_or_else(|| "HN".to_string()),
                "pairedDriverId": veh.get::<Option<String>, _>("paired_driver_id"),
                "paired_driver_id": veh.get::<Option<String>, _>("paired_driver_id"),
                "paired_driver_name": veh.get::<Option<String>, _>("paired_driver_name"),
                "cells": cells
            }));
        }

        Ok(api_ok(serde_json::json!({
            "mode": "vehicle",
            "from_date": start_str,
            "to_date": end_str,
            "dates": day_list,
            "kpi": kpi,
            "rows": rows_json,
            "items": rows_json,
            "total": total,
            "page": page,
            "per_page": per_page
        })))
    }
}
