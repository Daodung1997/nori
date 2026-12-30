use chrono::{Datelike, Duration, NaiveDate, Weekday};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::{AtomicBool, Ordering};

use crate::{
    auth_guard::AuthUser,
    domain::validation::parse_hhmm,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    routes::billing_reports::{
        compute_daily_overtime_minutes, compute_statement_totals, default_all_passed_checklist_map,
        default_bank_accounts, ensure_live_billing_reference_seed, format_minutes_hms,
        resolve_billing_period, round_2, BillingStatementBundleDto, ContractBillingTermsDto,
        DailyActivityRowDto, StatementQuery, TripLegLogDto, VetcTransactionDto,
    },
    state::{AppState, WsEvent},
};
use axum::{
    extract::{Path, State},
    Json,
};

static LIVE_BILLING_SEED_DONE: AtomicBool = AtomicBool::new(false);
static BILLING_TERMS_BACKFILLED: AtomicBool = AtomicBool::new(false);

pub fn invalidate_billing_seed_cache() {
    LIVE_BILLING_SEED_DONE.store(false, Ordering::Relaxed);
    BILLING_TERMS_BACKFILLED.store(false, Ordering::Relaxed);
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BillingContractBriefDto {
    pub contract_id: String,
    pub cca_no: String,
    pub contract_name: String,
    pub rental_model: String,
    pub vehicle_id: String,
    pub plate_no: String,
    pub vehicle_model: String,
    pub driver_id: String,
    pub driver_name: String,
    pub cutoff_start_day: i64,
    pub cutoff_end_day: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BillingSubAccountOptionDto {
    pub account_id: String,
    pub full_name: String,
    pub role: String,
    pub dept_vi: String,
    pub email: String,
    pub phone: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BillingCustomerOptionDto {
    pub customer_id: String,
    pub customer_code: String,
    pub customer_name: String,
    pub profile_type: String,
    pub contracts: Vec<BillingContractBriefDto>,
    pub sub_accounts: Vec<BillingSubAccountOptionDto>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BillingDriverVehicleOptionDto {
    pub vehicle_id: String,
    pub plate_no: String,
    pub vehicle_model: String,
    pub contract_id: String,
    pub customer_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BillingDriverOptionDto {
    pub driver_id: String,
    pub driver_name: String,
    pub phone: String,
    pub license_class: String,
    pub branch_code: String,
    pub default_vehicle_id: String,
    pub default_plate_no: String,
    pub default_vehicle_model: String,
    pub report_count: i64,
    pub vehicles: Vec<BillingDriverVehicleOptionDto>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CustomerContractBillingSummaryDto {
    pub contract_id: String,
    pub cca_no: String,
    pub contract_name: String,
    pub rental_model: String,
    pub vehicle_id: String,
    pub plate_no: String,
    pub vehicle_model: String,
    pub driver_name: String,
    pub active_working_days: i64,
    pub total_actual_km: i64,
    pub total_overtime_hours: f64,
    pub base_monthly_fee_vnd: i64,
    pub fuel_charge_vnd: i64,
    pub trip_surcharges_ex_vat_vnd: i64,
    pub vat_amount_vnd: i64,
    pub bridge_parking_acv_reimburse_vnd: i64,
    pub grand_total_vnd: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SubAccountUsageSummaryDto {
    pub account_id: String,
    pub full_name: String,
    pub role: String,
    pub dept_vi: String,
    #[serde(default)]
    pub primary_contract_id: Option<String>,
    #[serde(default)]
    pub primary_cca_no: Option<String>,
    pub active_days: i64,
    pub leg_count: i64,
    pub total_km: i64,
    pub overtime_minutes: i64,
    pub overtime_hms: String,
    pub overtime_hours: f64,
    pub toll_parking_acv_vetc_vnd: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MonthlyFuelPriceDto {
    pub billing_month: String,
    pub gasoline_price_ex_vat_vnd: i64,
    pub diesel_price_ex_vat_vnd: i64,
    pub retail_gasoline_inc_vat_vnd: i64,
    pub retail_diesel_inc_vat_vnd: i64,
    pub vat_percent: f64,
    pub note: String,
    pub updated_at: String,
}

#[derive(Debug, Deserialize)]
pub struct UpsertMonthlyFuelPriceReq {
    pub billing_month: String,
    pub gasoline_price_ex_vat_vnd: i64,
    pub diesel_price_ex_vat_vnd: i64,
    pub retail_gasoline_inc_vat_vnd: Option<i64>,
    pub retail_diesel_inc_vat_vnd: Option<i64>,
    pub vat_percent: Option<f64>,
    pub note: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct BillingCatalogDto {
    pub customers: Vec<BillingCustomerOptionDto>,
    pub drivers: Vec<BillingDriverOptionDto>,
    pub contracts: Vec<ContractBillingTermsDto>,
    #[serde(default)]
    pub monthly_fuel_prices: Vec<MonthlyFuelPriceDto>,
}

pub async fn load_monthly_fuel_prices(pool: &PgPool) -> Result<Vec<MonthlyFuelPriceDto>, ApiError> {
    let rows = crate::db::query(
        "SELECT billing_month, gasoline_price_ex_vat_vnd, diesel_price_ex_vat_vnd,
                retail_gasoline_inc_vat_vnd, retail_diesel_inc_vat_vnd, vat_percent, note, updated_at
         FROM monthly_fuel_prices
         ORDER BY billing_month DESC",
    )
    .fetch_all(pool)
    .await?;

    Ok(rows
        .into_iter()
        .map(|r| MonthlyFuelPriceDto {
            billing_month: r.get("billing_month"),
            gasoline_price_ex_vat_vnd: r.get("gasoline_price_ex_vat_vnd"),
            diesel_price_ex_vat_vnd: r.get("diesel_price_ex_vat_vnd"),
            retail_gasoline_inc_vat_vnd: r.get("retail_gasoline_inc_vat_vnd"),
            retail_diesel_inc_vat_vnd: r.get("retail_diesel_inc_vat_vnd"),
            vat_percent: r.get("vat_percent"),
            note: r.get("note"),
            updated_at: r.get("updated_at"),
        })
        .collect())
}

pub fn resolve_fuel_price_from_table(
    prices_desc: &[MonthlyFuelPriceDto],
    target_month: &str,
    fuel_type: &str,
) -> (i64, String) {
    let is_diesel = fuel_type.trim().eq_ignore_ascii_case("DIESEL");
    if let Some(hit) = prices_desc
        .iter()
        .find(|p| p.billing_month.as_str() <= target_month)
        .or_else(|| prices_desc.last())
    {
        let price = if is_diesel {
            hit.diesel_price_ex_vat_vnd
        } else {
            hit.gasoline_price_ex_vat_vnd
        };
        if price > 0 {
            return (price, hit.billing_month.clone());
        }
    }
    (
        if is_diesel { 17850 } else { 20843 },
        target_month.to_string(),
    )
}

pub async fn list_monthly_fuel_prices(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<MonthlyFuelPriceDto>>>, ApiError> {
    auth.require_admin()?;
    let items = load_monthly_fuel_prices(&state.db).await?;
    Ok(api_ok(items))
}

pub async fn upsert_monthly_fuel_price(
    State(state): State<AppState>,
    auth: AuthUser,
    Json(req): Json<UpsertMonthlyFuelPriceReq>,
) -> Result<Json<SuccessEnvelope<Vec<MonthlyFuelPriceDto>>>, ApiError> {
    auth.require_admin()?;
    let ym = crate::routes::contracts::normalize_year_month(Some(&req.billing_month), "");
    if ym.len() != 7 || req.gasoline_price_ex_vat_vnd <= 0 || req.diesel_price_ex_vat_vnd <= 0 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "billing_month (YYYY-MM), gasoline_price_ex_vat_vnd (>0), and diesel_price_ex_vat_vnd (>0) are required.",
        ));
    }
    let vat_pct = req.vat_percent.unwrap_or(8.0).clamp(0.0, 25.0);
    let retail_gas = req
        .retail_gasoline_inc_vat_vnd
        .filter(|v| *v > 0)
        .unwrap_or_else(|| ((req.gasoline_price_ex_vat_vnd as f64) * (1.0 + vat_pct / 100.0)).round() as i64);
    let retail_die = req
        .retail_diesel_inc_vat_vnd
        .filter(|v| *v > 0)
        .unwrap_or_else(|| ((req.diesel_price_ex_vat_vnd as f64) * (1.0 + vat_pct / 100.0)).round() as i64);
    let note = req.note.as_deref().unwrap_or("").trim();

    crate::db::query(
        "INSERT INTO monthly_fuel_prices (
            billing_month, gasoline_price_ex_vat_vnd, diesel_price_ex_vat_vnd,
            retail_gasoline_inc_vat_vnd, retail_diesel_inc_vat_vnd, vat_percent, note,
            updated_at
         ) VALUES (?, ?, ?, ?, ?, ?, ?, TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS'))
         ON CONFLICT (billing_month) DO UPDATE SET
            gasoline_price_ex_vat_vnd = EXCLUDED.gasoline_price_ex_vat_vnd,
            diesel_price_ex_vat_vnd = EXCLUDED.diesel_price_ex_vat_vnd,
            retail_gasoline_inc_vat_vnd = EXCLUDED.retail_gasoline_inc_vat_vnd,
            retail_diesel_inc_vat_vnd = EXCLUDED.retail_diesel_inc_vat_vnd,
            vat_percent = EXCLUDED.vat_percent,
            note = EXCLUDED.note,
            updated_at = EXCLUDED.updated_at",
    )
    .bind(&ym)
    .bind(req.gasoline_price_ex_vat_vnd)
    .bind(req.diesel_price_ex_vat_vnd)
    .bind(retail_gas)
    .bind(retail_die)
    .bind(vat_pct)
    .bind(note)
    .execute(&state.db)
    .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });

    let items = load_monthly_fuel_prices(&state.db).await?;
    Ok(api_ok_msg("MSG-COM-S01", items))
}

pub async fn delete_monthly_fuel_price(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(billing_month): Path<String>,
) -> Result<Json<SuccessEnvelope<Vec<MonthlyFuelPriceDto>>>, ApiError> {
    auth.require_admin()?;
    let count: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM monthly_fuel_prices")
        .fetch_one(&state.db)
        .await?;
    if count <= 1 {
        return Err(ApiError::bad_request_detail(
            "MSG-COM-E01",
            "Hệ thống phải giữ lại ít nhất 1 kỳ giá nhiên liệu gốc.",
        ));
    }
    crate::db::query("DELETE FROM monthly_fuel_prices WHERE billing_month = ?")
        .bind(billing_month.trim())
        .execute(&state.db)
        .await?;

    let _ = state.ws_tx.send(WsEvent::StateSynced {
        collection: "billingReports".to_string(),
    });

    let items = load_monthly_fuel_prices(&state.db).await?;
    Ok(api_ok(items))
}

pub async fn ensure_live_billing_seed_once(pool: &PgPool) -> Result<(), ApiError> {
    if LIVE_BILLING_SEED_DONE.load(Ordering::Relaxed) {
        return Ok(());
    }
    if crate::seed_operational::is_clean_operational_seed_active(pool).await {
        LIVE_BILLING_SEED_DONE.store(true, Ordering::Relaxed);
        return Ok(());
    }
    ensure_live_billing_reference_seed(pool).await?;
    ensure_sakura_multi_subaccount_demo(pool).await?;
    LIVE_BILLING_SEED_DONE.store(true, Ordering::Relaxed);
    Ok(())
}

/// Seeds realistic multi-sub-account ODO daily reports on `CP-01` (`Sakura Electronics VN` · `C02` / `V02` / `D02`)
/// for `U-TRANG01` (Lê Thu Trang) and `U-C02` (Nguyễn Hoàng Nam), complementing `U-C01` (Tanaka Kenji on `C01` / `V01` / `D01`).
async fn ensure_sakura_multi_subaccount_demo(pool: &PgPool) -> Result<(), ApiError> {
    let exists: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM driver_daily_working_reports WHERE id = 'DWR-SAK-C02-20261215'",
    )
    .fetch_one(pool)
    .await
    .unwrap_or(0);
    if exists > 0 {
        return Ok(());
    }

    let has_c02: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM contracts WHERE id = 'C02'")
            .fetch_one(pool)
            .await
            .unwrap_or(0);
    let has_v02: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM vehicles WHERE id = 'V02'")
            .fetch_one(pool)
            .await
            .unwrap_or(0);
    if has_c02 == 0 || has_v02 == 0 {
        return Ok(());
    }

    let chk_json =
        serde_json::to_string(&default_all_passed_checklist_map()).unwrap_or_else(|_| "{}".into());

    // Create 5 bookings across 3 December 2026 days on C02 / V02 / D02 for U-TRANG01 & U-C02
    let demo_bookings: &[(&str, &str, &str, &str, &str, &str, &str, &str, i64, i64, i64, i64, i64)] = &[
        (
            "BK-SAK-TRANG-1215A", "BK-2612-8801", "U-TRANG01", "Lê Thu Trang", "2026-12-15",
            "08:00", "11:30", "VP Kim Mã → Khu Công nghệ cao Hòa Lạc", 31800, 31834, 20000, 0, 0,
        ),
        (
            "BK-SAK-TRANG-1215B", "BK-2612-8802", "U-TRANG01", "Lê Thu Trang", "2026-12-15",
            "13:30", "17:30", "Khu Công nghệ cao Hòa Lạc → VP Kim Mã", 31834, 31868, 0, 0, 0,
        ),
        (
            "BK-SAK-NAM-1218A", "BK-2612-8803", "U-C02", "Nguyễn Hoàng Nam", "2026-12-18",
            "07:45", "12:00", "VP Kim Mã → KCN Đồng Văn III Hà Nam", 31874, 31910, 0, 0, 32407,
        ),
        (
            "BK-SAK-TRANG-1218B", "BK-2612-8804", "U-TRANG01", "Lê Thu Trang", "2026-12-18",
            "14:00", "18:30", "KCN Đồng Văn III → KCN Thăng Long → Kim Mã", 31910, 31946, 0, 0, 32408,
        ),
        (
            "BK-SAK-TRANG-1222A", "BK-2612-8805", "U-TRANG01", "Lê Thu Trang", "2026-12-22",
            "08:00", "11:15", "VP Kim Mã → Sân bay Nội Bài T2", 31952, 31981, 0, 15000, 0,
        ),
        (
            "BK-SAK-NAM-1222B", "BK-2612-8806", "U-C02", "Nguyễn Hoàng Nam", "2026-12-22",
            "14:30", "18:00", "Sân bay Nội Bài T2 → Lotte Center Đào Tấn", 31981, 32010, 0, 0, 0,
        ),
    ];

    for (bid, bno, acc_id, pax, dt, st, et, route_vi, os, oe, park, acv, vetc) in demo_bookings {
        let km = (*oe - *os) as f64;
        let _ = crate::db::query(
            "INSERT INTO bookings (
                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
                color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
                route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km,
                actual_pickup_time, actual_dropoff_time, odo_start_km, odo_end_km,
                parking_toll_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd
             ) VALUES (
                ?, ?, 'BR-01', 'C02', 'CP-01', ?,
                'SHARED', 0, ?, '0905112233', 'office@sakura-vn.co.jp', 'vi',
                ?, ?, ?, ?, 7, 'D02', 'V02',
                'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '',
                ?, ?, ?, '', 1, ?,
                ?, ?, ?, ?,
                ?, ?, ?
             ) ON CONFLICT (id) DO NOTHING",
        )
        .bind(bid)
        .bind(bno)
        .bind(acc_id)
        .bind(pax)
        .bind(dt)
        .bind(dt)
        .bind(st)
        .bind(et)
        .bind(route_vi)
        .bind(route_vi)
        .bind(route_vi)
        .bind(km)
        .bind(st)
        .bind(et)
        .bind(os)
        .bind(oe)
        .bind(park)
        .bind(acv)
        .bind(vetc)
        .execute(pool)
        .await;
    }

    let c02_days: &[(&str, &str, &str, &str, i64, i64, i64, i64, i64, &str)] = &[
        ("DWR-SAK-C02-20261215", "2026-12-15", "08:00", "17:30", 31800, 31868, 20000, 0, 0, "Lê Thu Trang"),
        ("DWR-SAK-C02-20261218", "2026-12-18", "07:45", "18:30", 31874, 31946, 0, 0, 64815, "Nguyễn Hoàng Nam / Lê Thu Trang"),
        ("DWR-SAK-C02-20261222", "2026-12-22", "08:00", "18:00", 31952, 32010, 0, 15000, 0, "Lê Thu Trang / Nguyễn Hoàng Nam"),
    ];
    for (rid, dt, ws, we, os, oe, park, acv, vetc, pax) in c02_days {
        let _ = crate::db::query(
            "INSERT INTO driver_daily_working_reports (
                id, report_date, contract_id, vehicle_id, driver_id, driver_name_snapshot,
                rental_pay_mode, day_kind, work_start_time, work_end_time,
                odo_start_km, odo_end_km, distance_km,
                parking_bridge_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd,
                checklist_json, driver_signed, operator_signed, passenger_signed_name, status, note
             ) VALUES (?, ?, 'C02', 'V02', 'D02', 'Phó Đức Trung', 'MONTHLY', 'WEEKDAY', ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 1, ?, 'APPROVED', '')
             ON CONFLICT (report_date, vehicle_id) DO NOTHING",
        )
        .bind(rid)
        .bind(dt)
        .bind(ws)
        .bind(we)
        .bind(os)
        .bind(oe)
        .bind(oe - os)
        .bind(park)
        .bind(acv)
        .bind(vetc)
        .bind(&chk_json)
        .bind(pax)
        .execute(pool)
        .await;
    }

    let c02_legs: &[(&str, &str, i64, &str, &str, &str, &str, &str, i64, i64, i64, i64, i64, &str)] = &[
        ("LEG-SAK-1215-1", "DWR-SAK-C02-20261215", 1, "BK-SAK-TRANG-1215A", "VP Kim Mã", "Khu CNC Hòa Lạc", "08:00", "11:30", 31800, 31834, 20000, 0, 0, "Lê Thu Trang"),
        ("LEG-SAK-1215-2", "DWR-SAK-C02-20261215", 2, "BK-SAK-TRANG-1215B", "Khu CNC Hòa Lạc", "VP Kim Mã", "13:30", "17:30", 31834, 31868, 0, 0, 0, "Lê Thu Trang"),
        ("LEG-SAK-1218-1", "DWR-SAK-C02-20261218", 1, "BK-SAK-NAM-1218A", "VP Kim Mã", "KCN Đồng Văn III Hà Nam", "07:45", "12:00", 31874, 31910, 0, 0, 32407, "Nguyễn Hoàng Nam"),
        ("LEG-SAK-1218-2", "DWR-SAK-C02-20261218", 2, "BK-SAK-TRANG-1218B", "KCN Đồng Văn III", "KCN Thăng Long → Kim Mã", "14:00", "18:30", 31910, 31946, 0, 0, 32408, "Lê Thu Trang"),
        ("LEG-SAK-1222-1", "DWR-SAK-C02-20261222", 1, "BK-SAK-TRANG-1222A", "VP Kim Mã", "Sân bay Nội Bài T2", "08:00", "11:15", 31952, 31981, 0, 15000, 0, "Lê Thu Trang"),
        ("LEG-SAK-1222-2", "DWR-SAK-C02-20261222", 2, "BK-SAK-NAM-1222B", "Sân bay Nội Bài T2", "Lotte Center Đào Tấn", "14:30", "18:00", 31981, 32010, 0, 0, 0, "Nguyễn Hoàng Nam"),
    ];
    for (lid, rid, seq, bid, fp, tp, st, et, os, oe, park, acv, vetc, sig) in c02_legs {
        let _ = crate::db::query(
            "INSERT INTO driver_trip_leg_logs (
                id, daily_report_id, leg_seq, booking_id, from_place, to_place,
                start_time, end_time, odo_start_km, odo_end_km, distance_km,
                parking_toll_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd, passenger_signature, note
             ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '')
             ON CONFLICT (id) DO NOTHING",
        )
        .bind(lid)
        .bind(rid)
        .bind(seq)
        .bind(bid)
        .bind(fp)
        .bind(tp)
        .bind(st)
        .bind(et)
        .bind(os)
        .bind(oe)
        .bind(oe - os)
        .bind(park)
        .bind(acv)
        .bind(vetc)
        .bind(sig)
        .execute(pool)
        .await;
    }

    let _ = crate::db::query(
        "INSERT INTO vetc_transactions (id, vehicle_id, tx_date, tx_datetime, ticket_code, plate_tag, station_name, amount_ex_vat_vnd, vat_vnd, amount_inc_vat_vnd)
         VALUES
         ('VETC-SAK-01', 'V02', '2026-12-18', '18/12/2026 08:25:10', '3061889011', '29E89727V', 'Trạm thu phí Cao tốc Pháp Vân - Liêm Tuyền (Lượt đi)', 32407, 2593, 35000),
         ('VETC-SAK-02', 'V02', '2026-12-18', '18/12/2026 16:40:22', '3061889055', '29E89727V', 'Trạm thu phí Cao tốc Liêm Tuyền - Pháp Vân (Lượt về)', 32408, 2592, 35000)
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await;

    Ok(())
}

/// Fast batch hydration replacing the 102-query N+1 contract loop (< 150ms on remote Neon Postgres).
pub async fn batch_load_all_contract_terms(
    pool: &PgPool,
) -> Result<Vec<ContractBillingTermsDto>, ApiError> {
    batch_load_all_contract_terms_for_month(pool, "2026-12").await
}

pub async fn batch_load_all_contract_terms_for_month(
    pool: &PgPool,
    billing_month: &str,
) -> Result<Vec<ContractBillingTermsDto>, ApiError> {
    let target_ym = crate::routes::contracts::normalize_year_month(Some(billing_month), "2026-12");

    if !BILLING_TERMS_BACKFILLED.load(Ordering::Relaxed) {
        crate::db::query(
            "INSERT INTO contract_billing_terms (
                contract_id, cca_no, cutoff_start_day, cutoff_end_day, fuel_type,
                fuel_norm_l_per_100km, fuel_price_ex_vat_vnd,
                schedule_label, monthly_km_quota, excess_km_rate_vnd,
                weekday_start_time, weekday_end_time,
                vendor_address, vendor_tel_fax
             )
             SELECT
                ct.id,
                CASE WHEN COALESCE(BTRIM(ct.cca_no), '') != '' THEN BTRIM(ct.cca_no)
                     WHEN ct.id = 'C-M30-25' THEN 'M30-25'
                     ELSE 'CCA-' || ct.id END,
                CASE WHEN ct.id = 'C-M30-25' THEN 24 ELSE GREATEST(1, LEAST(28, COALESCE(ct.cutoff_start_day, 1))) END,
                CASE WHEN ct.id = 'C-M30-25' THEN 23 ELSE GREATEST(1, LEAST(31, COALESCE(ct.cutoff_end_day, 31))) END,
                CASE WHEN UPPER(BTRIM(COALESCE(v.fuel_type, 'GASOLINE'))) = 'DIESEL' THEN 'DIESEL' ELSE 'GASOLINE' END,
                CASE WHEN COALESCE(ct.fuel_norm_l_per_100km, 0) > 0 THEN ct.fuel_norm_l_per_100km
                     WHEN COALESCE(v.fuel_norm_l_per_100km, 0) > 0 THEN v.fuel_norm_l_per_100km
                     WHEN COALESCE(v.seats, 7) >= 29 THEN 22.0
                     WHEN COALESCE(v.seats, 7) >= 12 THEN 14.5
                     WHEN COALESCE(v.seats, 7) <= 5 THEN 9.5
                     ELSE 13.0 END,
                CASE WHEN UPPER(BTRIM(COALESCE(v.fuel_type, 'GASOLINE'))) = 'DIESEL' THEN 17850
                     ELSE 20843 END,
                CASE WHEN COALESCE(BTRIM(ct.fixed_schedule_vi), '') = '' THEN 'Hà Nội - Hà Nội'
                     ELSE BTRIM(SPLIT_PART(ct.fixed_schedule_vi, '(', 1)) END,
                COALESCE(NULLIF(ct.monthly_km_limit, 0), 2200),
                CASE WHEN COALESCE(ct.excess_km_rate_vnd, 0) > 0 THEN ct.excess_km_rate_vnd ELSE 9400 END,
                CASE WHEN COALESCE(BTRIM(ct.fixed_start_time), '') = '' THEN '08:00' ELSE BTRIM(ct.fixed_start_time) END,
                CASE WHEN COALESCE(BTRIM(ct.fixed_end_time), '') = '' THEN '20:00' ELSE BTRIM(ct.fixed_end_time) END,
                'Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam',
                'Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133'
             FROM contracts ct
             LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
             LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
             ON CONFLICT (contract_id) DO NOTHING",
        )
        .execute(pool)
        .await?;
        BILLING_TERMS_BACKFILLED.store(true, Ordering::Relaxed);
    }

    let (monthly_prices, rev_rows, rows) = tokio::try_join!(
        load_monthly_fuel_prices(pool),
        async {
            crate::db::query(
                "SELECT contract_id, effective_month, fuel_norm_l_per_100km, fuel_price_mode, fixed_fuel_price_ex_vat_vnd, note
                 FROM contract_fuel_term_revisions
                 ORDER BY contract_id ASC, effective_month DESC",
            )
            .fetch_all(pool)
            .await
            .map_err(ApiError::from)
        },
        async {
            crate::db::query(
                "SELECT ct.id, ct.customer_profile_id, ct.name, ct.rental_model, ct.operating_weekdays_csv,
                        ct.fixed_start_time, ct.fixed_end_time,
                        ct.km_calc_mode, ct.daily_km_limit, ct.monthly_km_limit, ct.excess_km_rate_vnd,
                        COALESCE(ct.cca_no, '') AS ct_cca_no,
                        COALESCE(ct.cutoff_start_day, 1) AS ct_cutoff_start_day,
                        COALESCE(ct.cutoff_end_day, 31) AS ct_cutoff_end_day,
                        COALESCE(ct.base_monthly_fee_vnd, 34500000) AS ct_base_monthly_fee_vnd,
                        COALESCE(ct.overtime_hourly_rate_vnd, 94000) AS ct_overtime_hourly_rate_vnd,
                        COALESCE(ct.weekend_start_time, '08:00') AS ct_weekend_start_time,
                        COALESCE(ct.weekend_end_time, '17:00') AS ct_weekend_end_time,
                        COALESCE(ct.sunday_holiday_extra_km, 100) AS ct_sunday_holiday_extra_km,
                        COALESCE(ct.sunday_sub_day_rate_vnd, 1470000) AS ct_sunday_sub_day_rate_vnd,
                        COALESCE(ct.national_holiday_rate_vnd, 1920000) AS ct_national_holiday_rate_vnd,
                        COALESCE(ct.overnight_rate_vnd, 520000) AS ct_overnight_rate_vnd,
                        COALESCE(ct.vat_percent, 8.0) AS ct_vat_percent,
                        COALESCE(ct.fuel_norm_l_per_100km, 0.0) AS ct_fuel_norm,
                        COALESCE(ct.fuel_price_mode, 'MONTHLY_TABLE') AS ct_fuel_price_mode,
                        COALESCE(ct.fixed_fuel_price_ex_vat_vnd, 0) AS ct_fixed_fuel_price,
                        COALESCE(ct.fuel_terms_note, '') AS ct_fuel_terms_note,
                        cp.name AS customer_name,
                        COALESCE(v.id, '') AS vehicle_id,
                        COALESCE(v.plate_no, '') AS plate_no,
                        COALESCE(v.model_name, '') AS vehicle_model,
                        COALESCE(v.seats, 7) AS vehicle_seats,
                        COALESCE(v.fuel_type, tr.fuel_type, 'GASOLINE') AS veh_fuel_type,
                        COALESCE(v.fuel_norm_l_per_100km, 0.0) AS veh_fuel_norm,
                        COALESCE(dp.id, '') AS driver_id,
                        COALESCE(da.full_name, '') AS driver_name,
                        COALESCE(tr.cca_no, CASE WHEN ct.id = 'C-M30-25' THEN 'M30-25' ELSE 'CCA-' || ct.id END) AS tr_cca_no,
                        COALESCE(tr.cutoff_start_day, CASE WHEN ct.id = 'C-M30-25' THEN 24 ELSE 1 END) AS tr_cutoff_start_day,
                        COALESCE(tr.cutoff_end_day, CASE WHEN ct.id = 'C-M30-25' THEN 23 ELSE 31 END) AS tr_cutoff_end_day,
                        COALESCE(tr.schedule_label, CASE WHEN COALESCE(BTRIM(ct.fixed_schedule_vi), '') = '' THEN 'Hà Nội - Hà Nội' ELSE BTRIM(SPLIT_PART(ct.fixed_schedule_vi, '(', 1)) END) AS schedule_label,
                        COALESCE(tr.vendor_company_en, 'LOGITEM VIETNAM NORTH SERVICE CO., LTD') AS vendor_company_en,
                        COALESCE(tr.vendor_company_vi, 'CÔNG TY TNHH DỊCH VỤ LOGITEM VIỆT NAM MIỀN BẮC') AS vendor_company_vi,
                        COALESCE(tr.vendor_address, 'Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam') AS vendor_address,
                        COALESCE(tr.vendor_tel_fax, 'Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133') AS vendor_tel_fax,
                        COALESCE(tr.chief_accountant_name, 'N.P.Mai') AS chief_accountant_name,
                        COALESCE(tr.author_name, 'N.D.Linh') AS author_name
                 FROM contracts ct
                 JOIN customer_profiles cp ON cp.id = ct.customer_profile_id
                 LEFT JOIN contract_billing_terms tr ON tr.contract_id = ct.id
                 LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
                 LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
                 LEFT JOIN accounts da ON da.id = dp.account_id
                 ORDER BY CASE WHEN ct.id = 'C-M30-25' THEN 0 WHEN ct.id IN ('C01', 'C02', 'C03', 'C04') THEN 1 WHEN ct.rental_model = 'FIXED' THEN 2 ELSE 3 END ASC, ct.id ASC",
            )
            .fetch_all(pool)
            .await
            .map_err(ApiError::from)
        }
    )?;

    #[derive(Clone)]
    struct RevSnap {
        eff_ym: String,
        norm: f64,
        mode: String,
        fixed_price: i64,
        note: String,
    }
    let mut revs_by_contract: HashMap<String, Vec<RevSnap>> = HashMap::new();
    for rv in rev_rows {
        let cid: String = rv.get("contract_id");
        revs_by_contract.entry(cid).or_default().push(RevSnap {
            eff_ym: rv.get("effective_month"),
            norm: rv.get("fuel_norm_l_per_100km"),
            mode: crate::routes::contracts::normalize_fuel_price_mode(
                rv.try_get::<String, _>("fuel_price_mode").ok().as_deref(),
            ),
            fixed_price: rv.get::<i64, _>("fixed_fuel_price_ex_vat_vnd").max(0),
            note: rv.get("note"),
        });
    }

    let mut out = Vec::with_capacity(rows.len());
    for r in rows {
        let cid: String = r.get("id");
        let weekdays_csv: String = r.try_get("operating_weekdays_csv").unwrap_or_default();
        let daily_km_limit: i64 = r.get::<i64, _>("daily_km_limit").max(1);
        let raw_monthly_limit: i64 = r.get("monthly_km_limit");
        let km_calc_mode: String = r
            .try_get("km_calc_mode")
            .unwrap_or_else(|_| "DAILY".to_string());
        let rental_model_str: String = r.get("rental_model");
        let is_spot_contract = rental_model_str.trim().eq_ignore_ascii_case("SPOT");
        let live_monthly_quota = crate::routes::contracts::compute_contract_monthly_km_quota(
            &rental_model_str,
            &km_calc_mode,
            daily_km_limit,
            raw_monthly_limit,
            &weekdays_csv,
        );
        let live_base_monthly_fee: i64 = {
            let raw_base: i64 = r.get("ct_base_monthly_fee_vnd");
            if is_spot_contract && raw_base == 34500000 {
                0
            } else {
                raw_base
            }
        };
        let live_excess_rate = {
            let er: i64 = r.get("excess_km_rate_vnd");
            if er > 0 { er } else { 9400 }
        };
        let fs: String = r.get("fixed_start_time");
        let fe: String = r.get("fixed_end_time");
        let live_wds = if fs.trim().is_empty() { "08:00".into() } else { fs.trim().to_string() };
        let live_wde = if fe.trim().is_empty() { "20:00".into() } else { fe.trim().to_string() };

        let raw_vft: String = r.try_get("veh_fuel_type").unwrap_or_else(|_| "GASOLINE".into());
        let live_fuel_type = if raw_vft.trim().eq_ignore_ascii_case("DIESEL") {
            "DIESEL".to_string()
        } else {
            "GASOLINE".to_string()
        };
        let seats: i64 = r.try_get("vehicle_seats").unwrap_or(7);
        let fallback_norm = if seats >= 29 {
            22.0
        } else if seats >= 12 {
            14.5
        } else if seats <= 5 {
            9.5
        } else {
            13.0
        };
        let raw_vnorm: f64 = r.try_get("veh_fuel_norm").unwrap_or(0.0);
        let veh_suggested_norm = if raw_vnorm > 0.0 { raw_vnorm } else { fallback_norm };
        let ct_norm_val: f64 = r.try_get("ct_fuel_norm").unwrap_or(0.0);

        let matched_rev = revs_by_contract.get(&cid).and_then(|revs| {
            revs.iter()
                .find(|rv| rv.eff_ym.as_str() <= target_ym.as_str())
                .or_else(|| revs.last())
        });

        let (resolved_norm, resolved_mode, resolved_fixed_price, resolved_fuel_note, resolved_norm_ym) =
            if let Some(rv) = matched_rev {
                (
                    if rv.norm > 0.0 {
                        rv.norm
                    } else if ct_norm_val > 0.0 {
                        ct_norm_val
                    } else {
                        veh_suggested_norm
                    },
                    rv.mode.clone(),
                    rv.fixed_price,
                    rv.note.clone(),
                    rv.eff_ym.clone(),
                )
            } else {
                (
                    if ct_norm_val > 0.0 { ct_norm_val } else { veh_suggested_norm },
                    crate::routes::contracts::normalize_fuel_price_mode(
                        r.try_get::<String, _>("ct_fuel_price_mode").ok().as_deref(),
                    ),
                    r.try_get::<i64, _>("ct_fixed_fuel_price").unwrap_or(0).max(0),
                    r.try_get::<String, _>("ct_fuel_terms_note").unwrap_or_default(),
                    String::new(),
                )
            };

        let (resolved_price, resolved_price_ym) =
            if resolved_mode == "CONTRACT_FIXED" && resolved_fixed_price > 0 {
                (
                    resolved_fixed_price,
                    if resolved_norm_ym.is_empty() {
                        target_ym.clone()
                    } else {
                        resolved_norm_ym.clone()
                    },
                )
            } else {
                resolve_fuel_price_from_table(&monthly_prices, &target_ym, &live_fuel_type)
            };

        let ct_cca: String = r.get("ct_cca_no");
        let resolved_cca = if !ct_cca.trim().is_empty() {
            ct_cca
        } else {
            r.get("tr_cca_no")
        };
        let ct_cs: i64 = r.get("ct_cutoff_start_day");
        let ct_ce: i64 = r.get("ct_cutoff_end_day");

        out.push(ContractBillingTermsDto {
            contract_id: cid.clone(),
            customer_profile_id: r.get("customer_profile_id"),
            contract_name: r.get("name"),
            customer_name: r.get("customer_name"),
            rental_model: r.get("rental_model"),
            vehicle_id: r.get("vehicle_id"),
            plate_no: r.get("plate_no"),
            vehicle_model: r.get("vehicle_model"),
            driver_id: r.get("driver_id"),
            driver_name: r.get("driver_name"),
            cca_no: resolved_cca,
            cutoff_start_day: if cid == "C-M30-25" && ct_cs == 1 {
                r.get("tr_cutoff_start_day")
            } else {
                ct_cs
            },
            cutoff_end_day: if cid == "C-M30-25" && ct_ce == 31 {
                r.get("tr_cutoff_end_day")
            } else {
                ct_ce
            },
            schedule_label: r.get("schedule_label"),
            base_monthly_fee_vnd: live_base_monthly_fee,
            daily_km_limit,
            monthly_km_quota: live_monthly_quota,
            sunday_holiday_extra_km: r.get("ct_sunday_holiday_extra_km"),
            fuel_type: live_fuel_type,
            fuel_norm_l_per_100km: resolved_norm,
            fuel_price_ex_vat_vnd: resolved_price,
            fuel_price_mode: resolved_mode,
            fixed_fuel_price_ex_vat_vnd: resolved_fixed_price,
            fuel_price_effective_month: resolved_price_ym,
            fuel_norm_effective_month: resolved_norm_ym,
            fuel_terms_note: resolved_fuel_note,
            weekday_start_time: live_wds,
            weekday_end_time: live_wde,
            weekend_start_time: r.get("ct_weekend_start_time"),
            weekend_end_time: r.get("ct_weekend_end_time"),
            overtime_hourly_rate_vnd: r.get("ct_overtime_hourly_rate_vnd"),
            excess_km_rate_vnd: live_excess_rate,
            sunday_sub_day_rate_vnd: r.get("ct_sunday_sub_day_rate_vnd"),
            national_holiday_rate_vnd: r.get("ct_national_holiday_rate_vnd"),
            overnight_rate_vnd: r.get("ct_overnight_rate_vnd"),
            vat_percent: r.get("ct_vat_percent"),
            vendor_company_en: r.get("vendor_company_en"),
            vendor_company_vi: r.get("vendor_company_vi"),
            vendor_address: r.get("vendor_address"),
            vendor_tel_fax: r.get("vendor_tel_fax"),
            chief_accountant_name: r.get("chief_accountant_name"),
            author_name: r.get("author_name"),
        });
    }

    Ok(out)
}

pub async fn get_billing_catalog(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<BillingCatalogDto>>, ApiError> {
    auth.require_admin()?;
    if !state.is_test_schema {
        let _ = ensure_live_billing_seed_once(&state.db).await;
    }

    let (contracts, sub_rows, cp_rows, drv_rows, driven_veh_rows, monthly_fuel_prices) =
        tokio::try_join!(
            batch_load_all_contract_terms(&state.db),
            async {
                crate::db::query(
                    "SELECT id, customer_profile_id, full_name, role, COALESCE(dept_vi, '') AS dept_vi, email, phone
                     FROM accounts
                     WHERE role IN ('R03', 'R04', 'R05')
                       AND UPPER(status) != 'LOCKED'
                       AND customer_profile_id IS NOT NULL
                     ORDER BY CASE role WHEN 'R03' THEN 0 WHEN 'R04' THEN 1 ELSE 2 END ASC, full_name ASC",
                )
                .fetch_all(&state.db)
                .await
                .map_err(ApiError::from)
            },
            async {
                crate::db::query(
                    "SELECT id, code, name, profile_type
                     FROM customer_profiles
                     ORDER BY CASE
                        WHEN id = 'CP-YOMIURI' THEN 0
                        WHEN id = 'CP-01' THEN 1
                        WHEN id IN ('CP-02', 'CP-03') THEN 2
                        WHEN profile_type = 'CORP' THEN 3
                        ELSE 4
                     END ASC, id ASC",
                )
                .fetch_all(&state.db)
                .await
                .map_err(ApiError::from)
            },
            async {
                crate::db::query(
                    "SELECT dp.id AS driver_id, a.full_name AS driver_name, a.phone, dp.license_class,
                            COALESCE(br.code, 'HN') AS branch_code,
                            COALESCE(v.id, '') AS default_vehicle_id,
                            COALESCE(v.plate_no, '') AS default_plate_no,
                            COALESCE(v.model_name, '') AS default_vehicle_model,
                            CAST(COALESCE((SELECT COUNT(*) FROM driver_daily_working_reports r WHERE r.driver_id = dp.id), 0) AS BIGINT) AS report_count
                     FROM driver_profiles dp
                     JOIN accounts a ON a.id = dp.account_id
                     LEFT JOIN branches br ON br.id = dp.branch_id
                     LEFT JOIN vehicles v ON v.id = COALESCE(dp.today_vehicle_id, dp.default_vehicle_id)
                     WHERE UPPER(a.status) != 'LOCKED'
                     ORDER BY report_count DESC,
                              CASE WHEN dp.id IN ('D01', 'D05', 'D02', 'D03') THEN 0 ELSE 1 END ASC,
                              dp.id ASC",
                )
                .fetch_all(&state.db)
                .await
                .map_err(ApiError::from)
            },
            async {
                crate::db::query(
                    "SELECT DISTINCT r.driver_id, r.vehicle_id, COALESCE(v.plate_no, r.vehicle_id) AS plate_no,
                            COALESCE(v.model_name, '') AS vehicle_model,
                            COALESCE(r.contract_id, '') AS contract_id,
                            COALESCE(cp.name, '') AS customer_name
                     FROM driver_daily_working_reports r
                     LEFT JOIN vehicles v ON v.id = r.vehicle_id
                     LEFT JOIN contracts ct ON ct.id = r.contract_id
                     LEFT JOIN customer_profiles cp ON cp.id = ct.customer_profile_id
                     WHERE r.driver_id IS NOT NULL AND r.vehicle_id != ''",
                )
                .fetch_all(&state.db)
                .await
                .map_err(ApiError::from)
            },
            load_monthly_fuel_prices(&state.db),
        )?;

    let mut contracts_by_customer: HashMap<String, Vec<BillingContractBriefDto>> = HashMap::new();
    let mut contracts_by_driver: HashMap<String, Vec<BillingDriverVehicleOptionDto>> = HashMap::new();
    for c in &contracts {
        contracts_by_customer
            .entry(c.customer_profile_id.clone())
            .or_default()
            .push(BillingContractBriefDto {
                contract_id: c.contract_id.clone(),
                cca_no: c.cca_no.clone(),
                contract_name: c.contract_name.clone(),
                rental_model: c.rental_model.clone(),
                vehicle_id: c.vehicle_id.clone(),
                plate_no: c.plate_no.clone(),
                vehicle_model: c.vehicle_model.clone(),
                driver_id: c.driver_id.clone(),
                driver_name: c.driver_name.clone(),
                cutoff_start_day: c.cutoff_start_day,
                cutoff_end_day: c.cutoff_end_day,
            });
        if !c.driver_id.is_empty() && !c.vehicle_id.is_empty() {
            let list = contracts_by_driver.entry(c.driver_id.clone()).or_default();
            if !list.iter().any(|v| v.vehicle_id == c.vehicle_id) {
                list.push(BillingDriverVehicleOptionDto {
                    vehicle_id: c.vehicle_id.clone(),
                    plate_no: c.plate_no.clone(),
                    vehicle_model: c.vehicle_model.clone(),
                    contract_id: c.contract_id.clone(),
                    customer_name: c.customer_name.clone(),
                });
            }
        }
    }

    let mut subs_by_customer: HashMap<String, Vec<BillingSubAccountOptionDto>> = HashMap::new();
    for sr in sub_rows {
        let cp_id: String = sr.get("customer_profile_id");
        subs_by_customer
            .entry(cp_id)
            .or_default()
            .push(BillingSubAccountOptionDto {
                account_id: sr.get("id"),
                full_name: sr.get("full_name"),
                role: sr.get("role"),
                dept_vi: sr.get("dept_vi"),
                email: sr.get("email"),
                phone: crate::domain::crypto_vault::decrypt_phone(&sr.get::<String, _>("phone")),
            });
    }

    let mut customers = Vec::with_capacity(cp_rows.len());
    for cr in cp_rows {
        let cid: String = cr.get("id");
        let cts = contracts_by_customer.remove(&cid).unwrap_or_default();
        let subs = subs_by_customer.remove(&cid).unwrap_or_default();
        customers.push(BillingCustomerOptionDto {
            customer_id: cid,
            customer_code: cr.get("code"),
            customer_name: cr.get("name"),
            profile_type: cr.get("profile_type"),
            contracts: cts,
            sub_accounts: subs,
        });
    }
    customers.sort_by_key(|c| {
        let prio = if c.customer_id == "CP-YOMIURI" {
            0
        } else if c.customer_id == "CP-01" {
            1
        } else if !c.contracts.is_empty() && !c.sub_accounts.is_empty() {
            2
        } else if !c.contracts.is_empty() {
            3
        } else if !c.sub_accounts.is_empty() {
            4
        } else {
            5
        };
        (prio, c.customer_id.clone())
    });

    for dvr in driven_veh_rows {
        let did: String = dvr.get("driver_id");
        let vid: String = dvr.get("vehicle_id");
        let list = contracts_by_driver.entry(did).or_default();
        if !list.iter().any(|x| x.vehicle_id == vid) {
            list.push(BillingDriverVehicleOptionDto {
                vehicle_id: vid,
                plate_no: dvr.get("plate_no"),
                vehicle_model: dvr.get("vehicle_model"),
                contract_id: dvr.get("contract_id"),
                customer_name: dvr.get("customer_name"),
            });
        }
    }

    let mut drivers = Vec::with_capacity(drv_rows.len());
    for dr in drv_rows {
        let did: String = dr.get("driver_id");
        let def_vid: String = dr.get("default_vehicle_id");
        let def_plate: String = dr.get("default_plate_no");
        let def_model: String = dr.get("default_vehicle_model");
        let mut vehs = contracts_by_driver.remove(&did).unwrap_or_default();
        if !def_vid.is_empty() && !vehs.iter().any(|v| v.vehicle_id == def_vid) {
            vehs.insert(
                0,
                BillingDriverVehicleOptionDto {
                    vehicle_id: def_vid.clone(),
                    plate_no: def_plate.clone(),
                    vehicle_model: def_model.clone(),
                    contract_id: String::new(),
                    customer_name: String::new(),
                },
            );
        }
        drivers.push(BillingDriverOptionDto {
            driver_id: did,
            driver_name: dr.get("driver_name"),
            phone: crate::domain::crypto_vault::decrypt_phone(&dr.get::<String, _>("phone")),
            license_class: dr.get("license_class"),
            branch_code: dr.get("branch_code"),
            default_vehicle_id: def_vid,
            default_plate_no: def_plate,
            default_vehicle_model: def_model,
            report_count: dr.get("report_count"),
            vehicles: vehs,
        });
    }

    Ok(api_ok(BillingCatalogDto {
        customers,
        drivers,
        contracts,
        monthly_fuel_prices,
    }))
}

#[derive(Clone)]
struct BookingAccountHint {
    account_id: String,
    full_name: String,
}

fn weekday_short_str(wd: Weekday) -> &'static str {
    match wd {
        Weekday::Mon => "Mon",
        Weekday::Tue => "Tue",
        Weekday::Wed => "Wed",
        Weekday::Thu => "Thu",
        Weekday::Fri => "Fri",
        Weekday::Sat => "Sat",
        Weekday::Sun => "Sun",
    }
}

fn empty_calendar_day(cur_d: NaiveDate, terms: &ContractBillingTermsDto) -> DailyActivityRowDto {
    let d_iso = cur_d.format("%Y-%m-%d").to_string();
    let d_dmy = format!("{}/{}/{}", cur_d.day(), cur_d.month(), cur_d.year());
    let wd = cur_d.weekday();
    let is_sun = wd == Weekday::Sun;
    let chk = default_all_passed_checklist_map();
    let passed_cnt = chk.len();
    DailyActivityRowDto {
        report_id: None,
        date_iso: d_iso,
        date_dmy: d_dmy,
        weekday_short: weekday_short_str(wd).to_string(),
        is_sunday_calendar: is_sun,
        day_kind: if is_sun { "SUNDAY".into() } else { "OFF".into() },
        rental_pay_mode: "MONTHLY".into(),
        driver_id: terms.driver_id.clone(),
        driver_name: terms.driver_name.clone(),
        vehicle_id: terms.vehicle_id.clone(),
        plate_no: terms.plate_no.clone(),
        vehicle_model: terms.vehicle_model.clone(),
        is_substitute_vehicle: false,
        is_substitute_driver: false,
        work_start_time: String::new(),
        work_end_time: String::new(),
        overtime_minutes: 0,
        overtime_hms: "0:00:00".into(),
        overtime_hours_decimal: 0.0,
        odo_start_km: 0,
        odo_end_km: 0,
        distance_km: 0,
        next_day_deadhead_gap_km: None,
        odo_gap_warning: None,
        parking_bridge_fee_vnd: 0,
        acv_airport_fee_vnd: 0,
        vetc_ex_vat_vnd: 0,
        overnight_count: 0.0,
        ac_extra_hours: 0.0,
        holiday_day_count: 0.0,
        sunday_sub_day_count: 0.0,
        refuel_odo_km: 0,
        refuel_station: String::new(),
        fuel_gasoline_liters: 0.0,
        fuel_diesel_liters: 0.0,
        checklist: chk,
        checklist_passed_count: passed_cnt,
        driver_signed: false,
        operator_signed: false,
        passenger_signed_name: String::new(),
        status: "EMPTY".into(),
        note: String::new(),
        legs: Vec::new(),
    }
}

fn recompute_deadhead_gaps(activity_days: &mut [DailyActivityRowDto]) {
    crate::routes::billing_reports::recompute_deadhead_gaps_by_vehicle(activity_days);
}

async fn annotate_and_summarize_sub_accounts(
    pool: &PgPool,
    customer_id: &str,
    default_contract_id: &str,
    terms: &ContractBillingTermsDto,
    p_start_iso: &str,
    p_end_iso: &str,
    activity_days: &mut [DailyActivityRowDto],
) -> Result<Vec<SubAccountUsageSummaryDto>, ApiError> {
    if customer_id.is_empty() {
        return Ok(Vec::new());
    }

    let (sub_rows, bk_rows, assigned_opt) = tokio::try_join!(
        crate::db::query(
            "SELECT id, full_name, role, COALESCE(dept_vi, '') AS dept_vi
             FROM accounts
             WHERE customer_profile_id = ?
               AND role IN ('R03', 'R04', 'R05')
               AND UPPER(status) != 'LOCKED'
             ORDER BY CASE role WHEN 'R03' THEN 0 WHEN 'R04' THEN 1 ELSE 2 END ASC, full_name ASC",
        )
        .bind(customer_id)
        .fetch_all(pool),
        crate::db::query(
            "SELECT b.id, COALESCE(b.requester_account_id, '') AS req_acc_id,
                    COALESCE(a.full_name, b.passenger_name, '') AS pax_name
             FROM bookings b
             LEFT JOIN accounts a ON a.id = b.requester_account_id
             WHERE b.customer_profile_id = ?
               AND b.start_date >= ? AND b.start_date <= ?",
        )
        .bind(customer_id)
        .bind(p_start_iso)
        .bind(p_end_iso)
        .fetch_all(pool),
        async {
            if !default_contract_id.is_empty() {
                crate::db::query(
                    "SELECT caa.account_id, a.full_name
                     FROM contract_assigned_accounts caa
                     JOIN accounts a ON a.id = caa.account_id
                     WHERE caa.contract_id = ?",
                )
                .bind(default_contract_id)
                .fetch_all(pool)
                .await
            } else {
                Ok(Vec::new())
            }
        }
    )?;

    let mut sub_meta: Vec<(String, String, String, String)> = Vec::with_capacity(sub_rows.len());
    for sr in sub_rows {
        sub_meta.push((
            sr.get("id"),
            sr.get("full_name"),
            sr.get("role"),
            sr.get("dept_vi"),
        ));
    }

    let mut bk_map: HashMap<String, BookingAccountHint> = HashMap::new();
    for br in bk_rows {
        let bid: String = br.get("id");
        let acc_id: String = br.get("req_acc_id");
        let pax: String = br.get("pax_name");
        if !acc_id.is_empty() {
            bk_map.insert(
                bid,
                BookingAccountHint {
                    account_id: acc_id,
                    full_name: pax,
                },
            );
        }
    }

    let single_assigned_acc: Option<(String, String)> = if assigned_opt.len() == 1 {
        Some((assigned_opt[0].get("account_id"), assigned_opt[0].get("full_name")))
    } else {
        None
    };

    let resolve_account_by_text = |txt: &str| -> Option<(String, String)> {
        let low = txt.trim().to_lowercase();
        if low.is_empty() {
            return None;
        }
        for (aid, fname, _, _) in &sub_meta {
            let fn_low = fname.trim().to_lowercase();
            if !fn_low.is_empty() && low.contains(&fn_low) {
                return Some((aid.clone(), fname.clone()));
            }
        }
        None
    };

    // Tag every leg (and synthesize 1 virtual leg for active days that had 0 explicit legs)
    for day in activity_days.iter_mut() {
        let has_run = !day.work_start_time.is_empty() || day.distance_km > 0;
        if !day.legs.is_empty() {
            for leg in day.legs.iter_mut() {
                if leg.sub_account_id.is_some() {
                    continue;
                }
                let matched = leg
                    .booking_id
                    .as_ref()
                    .and_then(|bid| bk_map.get(bid))
                    .map(|h| (h.account_id.clone(), h.full_name.clone()))
                    .or_else(|| resolve_account_by_text(&leg.passenger_signature))
                    .or_else(|| resolve_account_by_text(&day.passenger_signed_name))
                    .or_else(|| single_assigned_acc.clone());

                if let Some((aid, aname)) = matched {
                    leg.sub_account_id = Some(aid);
                    leg.sub_account_name = Some(aname);
                }
            }
        } else if has_run {
            // Day has daily summary without individual leg rows: match via passenger_signed_name or single contract_assigned_accounts
            if let Some((aid, aname)) = resolve_account_by_text(&day.passenger_signed_name)
                .or_else(|| single_assigned_acc.clone())
            {
                day.legs.push(TripLegLogDto {
                    id: format!("SYN-{}", day.date_iso),
                    leg_seq: 1,
                    booking_id: None,
                    from_place: terms.schedule_label.split('-').next().unwrap_or("Hà Nội").trim().to_string(),
                    to_place: terms.schedule_label.split('-').next_back().unwrap_or("Hà Nội").trim().to_string(),
                    start_time: day.work_start_time.clone(),
                    end_time: day.work_end_time.clone(),
                    odo_start_km: day.odo_start_km,
                    odo_end_km: day.odo_end_km,
                    distance_km: day.distance_km,
                    parking_toll_fee_vnd: day.parking_bridge_fee_vnd,
                    acv_airport_fee_vnd: day.acv_airport_fee_vnd,
                    vetc_ex_vat_vnd: day.vetc_ex_vat_vnd,
                    passenger_signature: if day.passenger_signed_name.is_empty() {
                        aname.clone()
                    } else {
                        day.passenger_signed_name.clone()
                    },
                    note: day.note.clone(),
                    sub_account_id: Some(aid),
                    sub_account_name: Some(aname),
                });
            }
        }
    }

    // Aggregate per-sub-account summaries across `activity_days`
    let mut summaries = Vec::with_capacity(sub_meta.len());
    for (aid, fname, role, dept) in &sub_meta {
        let mut active_days = 0_i64;
        let mut leg_count = 0_i64;
        let mut total_km = 0_i64;
        let mut ot_min_total = 0_i64;
        let mut tolls_total = 0_i64;

        for day in activity_days.iter() {
            let matched_legs: Vec<&TripLegLogDto> = day
                .legs
                .iter()
                .filter(|l| l.sub_account_id.as_deref() == Some(aid.as_str()))
                .collect();
            if matched_legs.is_empty() {
                continue;
            }
            active_days += 1;
            leg_count += matched_legs.len() as i64;
            let day_leg_km: i64 = matched_legs
                .iter()
                .map(|l| {
                    if l.odo_end_km >= l.odo_start_km && l.odo_end_km > 0 {
                        l.odo_end_km - l.odo_start_km
                    } else {
                        l.distance_km.max(0)
                    }
                })
                .sum();
            total_km += day_leg_km;

            let earliest = matched_legs
                .iter()
                .filter_map(|l| parse_hhmm(l.start_time.trim()).ok().map(|m| (m, l.start_time.as_str())))
                .min_by_key(|(m, _)| *m)
                .map(|(_, s)| s)
                .unwrap_or("");
            let latest = matched_legs
                .iter()
                .filter_map(|l| parse_hhmm(l.end_time.trim()).ok().map(|m| (m, l.end_time.as_str())))
                .max_by_key(|(m, _)| *m)
                .map(|(_, s)| s)
                .unwrap_or("");

            let day_ot = compute_daily_overtime_minutes(
                earliest,
                latest,
                &day.day_kind,
                &terms.weekday_start_time,
                &terms.weekday_end_time,
                &terms.weekend_start_time,
                &terms.weekend_end_time,
            );
            ot_min_total += day_ot;

            let day_tolls: i64 = matched_legs
                .iter()
                .map(|l| {
                    l.parking_toll_fee_vnd.max(0)
                        + l.acv_airport_fee_vnd.max(0)
                        + l.vetc_ex_vat_vnd.max(0)
                })
                .sum();
            tolls_total += day_tolls;
        }

        summaries.push(SubAccountUsageSummaryDto {
            account_id: aid.clone(),
            full_name: fname.clone(),
            role: role.clone(),
            dept_vi: dept.clone(),
            primary_contract_id: if !default_contract_id.is_empty() && leg_count > 0 {
                Some(default_contract_id.to_string())
            } else {
                None
            },
            primary_cca_no: if !default_contract_id.is_empty() && leg_count > 0 {
                Some(if terms.cca_no.is_empty() {
                    default_contract_id.to_string()
                } else {
                    terms.cca_no.clone()
                })
            } else {
                None
            },
            active_days,
            leg_count,
            total_km,
            overtime_minutes: ot_min_total,
            overtime_hms: format_minutes_hms(ot_min_total),
            overtime_hours: round_2(ot_min_total as f64 / 60.0),
            toll_parking_acv_vetc_vnd: tolls_total,
        });
    }

    summaries.sort_by(|a, b| {
        b.total_km
            .cmp(&a.total_km)
            .then_with(|| b.leg_count.cmp(&a.leg_count))
            .then_with(|| a.full_name.cmp(&b.full_name))
    });

    Ok(summaries)
}

fn filter_bundle_for_sub_account(
    bundle: &mut BillingStatementBundleDto,
    sub_account_id: &str,
    billing_month: &str,
) {
    // Preserve 100% unmodified Contract Payment Request (`Giấy Yêu cầu Thanh toán` is strictly per Contract, NEVER pro-rated!)
    if bundle.contract_rop_terms.is_none() {
        bundle.contract_rop_terms = Some(bundle.terms.clone());
    }
    if bundle.contract_rop_calculation.is_none() {
        bundle.contract_rop_calculation = Some(bundle.calculation.clone());
    }

    let sub_summary = bundle
        .sub_account_summaries
        .iter()
        .find(|s| s.account_id == sub_account_id)
        .cloned();

    let mut active_dates: HashSet<String> = HashSet::new();

    for day in bundle.activity_days.iter_mut() {
        let kept_legs: Vec<TripLegLogDto> = day
            .legs
            .iter()
            .filter(|l| l.sub_account_id.as_deref() == Some(sub_account_id))
            .enumerate()
            .map(|(i, l)| {
                let mut cloned = l.clone();
                cloned.leg_seq = (i + 1) as i64;
                cloned
            })
            .collect();

        if kept_legs.is_empty() {
            if let Ok(nd) = NaiveDate::parse_from_str(&day.date_iso, "%Y-%m-%d") {
                *day = empty_calendar_day(nd, &bundle.terms);
            }
            continue;
        }

        active_dates.insert(day.date_iso.clone());
        let earliest = kept_legs
            .iter()
            .filter_map(|l| parse_hhmm(l.start_time.trim()).ok().map(|m| (m, l.start_time.clone())))
            .min_by_key(|(m, _)| *m)
            .map(|(_, s)| s)
            .unwrap_or_default();
        let latest = kept_legs
            .iter()
            .filter_map(|l| parse_hhmm(l.end_time.trim()).ok().map(|m| (m, l.end_time.clone())))
            .max_by_key(|(m, _)| *m)
            .map(|(_, s)| s)
            .unwrap_or_default();
        let min_os = kept_legs
            .iter()
            .map(|l| l.odo_start_km)
            .filter(|v| *v > 0)
            .min()
            .unwrap_or(0);
        let sum_km: i64 = kept_legs
            .iter()
            .map(|l| {
                if l.odo_end_km >= l.odo_start_km && l.odo_end_km > 0 {
                    l.odo_end_km - l.odo_start_km
                } else {
                    l.distance_km.max(0)
                }
            })
            .sum();
        let max_oe = if min_os > 0 { min_os + sum_km } else { 0 };
        let ot_min = compute_daily_overtime_minutes(
            &earliest,
            &latest,
            &day.day_kind,
            &bundle.terms.weekday_start_time,
            &bundle.terms.weekday_end_time,
            &bundle.terms.weekend_start_time,
            &bundle.terms.weekend_end_time,
        );
        let park_sum: i64 = kept_legs.iter().map(|l| l.parking_toll_fee_vnd.max(0)).sum();
        let acv_sum: i64 = kept_legs.iter().map(|l| l.acv_airport_fee_vnd.max(0)).sum();
        let vetc_sum: i64 = kept_legs.iter().map(|l| l.vetc_ex_vat_vnd.max(0)).sum();
        let pax_name = kept_legs
            .first()
            .and_then(|l| l.sub_account_name.clone())
            .unwrap_or_else(|| day.passenger_signed_name.clone());

        day.work_start_time = earliest;
        day.work_end_time = latest;
        day.overtime_minutes = ot_min;
        day.overtime_hms = format_minutes_hms(ot_min);
        day.overtime_hours_decimal = round_2(ot_min as f64 / 60.0);
        day.odo_start_km = min_os;
        day.odo_end_km = max_oe;
        day.distance_km = sum_km;
        day.parking_bridge_fee_vnd = park_sum;
        day.acv_airport_fee_vnd = acv_sum;
        day.vetc_ex_vat_vnd = vetc_sum;
        day.passenger_signed_name = pax_name;
        day.legs = kept_legs;
    }

    recompute_deadhead_gaps(&mut bundle.activity_days);
    bundle
        .vetc_transactions
        .retain(|vt| active_dates.contains(&vt.tx_date));

    if let Some(ref sub) = sub_summary {
        let dept_suffix = if sub.dept_vi.trim().is_empty() {
            String::new()
        } else {
            format!(" ({})", sub.dept_vi.trim())
        };
        bundle.terms.customer_name = format!(
            "{} — {}{}",
            bundle.terms.customer_name, sub.full_name, dept_suffix
        );
        bundle.selected_sub_account_name = Some(sub.full_name.clone());
    }

    bundle.selected_sub_account_id = Some(sub_account_id.to_string());
    let month_disp = bundle.calculation.billing_month_display.clone();
    let p_start = bundle.calculation.period_start_iso.clone();
    let p_end = bundle.calculation.period_end_iso.clone();
    bundle.calculation = compute_statement_totals(
        billing_month,
        &month_disp,
        &p_start,
        &p_end,
        &bundle.terms,
        &bundle.activity_days,
    );
}

async fn merge_multi_reports_into_days(
    pool: &PgPool,
    report_rows: Vec<sqlx::postgres::PgRow>,
    booking_fallback_rows: Vec<sqlx::postgres::PgRow>,
    terms: &ContractBillingTermsDto,
    p_start: NaiveDate,
    p_end: NaiveDate,
) -> Result<Vec<DailyActivityRowDto>, ApiError> {
    let report_id_list: Vec<String> = report_rows
        .iter()
        .map(|r| r.get::<String, _>("id"))
        .collect();

    let mut legs_by_report: HashMap<String, Vec<TripLegLogDto>> = HashMap::new();
    if !report_id_list.is_empty() {
        let all_legs = sqlx::query(
            "SELECT l.*, COALESCE(b.requester_account_id, '') AS req_acc_id,
                    COALESCE(a.full_name, '') AS req_acc_name
             FROM driver_trip_leg_logs l
             LEFT JOIN bookings b ON b.id = l.booking_id
             LEFT JOIN accounts a ON a.id = b.requester_account_id
             WHERE l.daily_report_id = ANY($1)
             ORDER BY l.leg_seq ASC",
        )
        .bind(&report_id_list)
        .fetch_all(pool)
        .await?;

        for lr in all_legs {
            let rid: String = lr.get("daily_report_id");
            let req_id: String = lr.get("req_acc_id");
            let req_name: String = lr.get("req_acc_name");
            legs_by_report.entry(rid).or_default().push(TripLegLogDto {
                id: lr.get("id"),
                leg_seq: lr.get("leg_seq"),
                booking_id: lr.get("booking_id"),
                from_place: lr.get("from_place"),
                to_place: lr.get("to_place"),
                start_time: lr.get("start_time"),
                end_time: lr.get("end_time"),
                odo_start_km: lr.get("odo_start_km"),
                odo_end_km: lr.get("odo_end_km"),
                distance_km: lr.get("distance_km"),
                parking_toll_fee_vnd: lr.get("parking_toll_fee_vnd"),
                acv_airport_fee_vnd: lr.try_get("acv_airport_fee_vnd").unwrap_or(0),
                vetc_ex_vat_vnd: lr.try_get("vetc_ex_vat_vnd").unwrap_or(0),
                passenger_signature: lr.get("passenger_signature"),
                note: lr.get("note"),
                sub_account_id: if req_id.is_empty() { None } else { Some(req_id) },
                sub_account_name: if req_name.is_empty() { None } else { Some(req_name) },
            });
        }
    }

    let mut reports_by_date: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for r in report_rows {
        let dt: String = r.get("report_date");
        reports_by_date.entry(dt).or_default().push(r);
    }

    let mut bks_by_date: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for b in booking_fallback_rows {
        let dt: String = b.get("start_date");
        bks_by_date.entry(dt).or_default().push(b);
    }

    let mut activity_days = Vec::new();
    let mut cur_d = p_start;
    while cur_d <= p_end {
        let d_iso = cur_d.format("%Y-%m-%d").to_string();
        let d_dmy = format!("{}/{}/{}", cur_d.day(), cur_d.month(), cur_d.year());
        let wd = cur_d.weekday();
        let is_sun = wd == Weekday::Sun;

        if let Some(day_reps) = reports_by_date.remove(&d_iso) {
            let mut merged_legs: Vec<TripLegLogDto> = Vec::new();
            let mut earliest_ws = String::new();
            let mut latest_we = String::new();
            let mut total_dist = 0_i64;
            let mut first_odo_s = 0_i64;
            let mut last_odo_e = 0_i64;
            let mut park_sum = 0_i64;
            let mut acv_sum = 0_i64;
            let mut vetc_sum = 0_i64;
            let mut ovn_sum = 0.0_f64;
            let mut ac_sum = 0.0_f64;
            let mut hol_sum = 0.0_f64;
            let mut sun_sum = 0.0_f64;
            let mut refuel_odo = 0_i64;
            let mut refuel_st = String::new();
            let mut gas_l = 0.0_f64;
            let mut die_l = 0.0_f64;
            let mut drv_id = terms.driver_id.clone();
            let mut drv_name = terms.driver_name.clone();
            let mut veh_id = terms.vehicle_id.clone();
            let mut veh_plate = terms.plate_no.clone();
            let mut veh_model = terms.vehicle_model.clone();
            let mut pax_names: Vec<String> = Vec::new();
            let first_rid: String = day_reps[0].get("id");
            let raw_day_kind: String = day_reps[0].get("day_kind");
            let chk_raw: String = day_reps[0].get("checklist_json");
            let chk: HashMap<String, bool> =
                serde_json::from_str(&chk_raw).unwrap_or_else(|_| default_all_passed_checklist_map());
            let passed_cnt = chk.values().filter(|v| **v).count();

            for (r_idx, r) in day_reps.iter().enumerate() {
                let rid: String = r.get("id");
                let ws: String = r.get("work_start_time");
                let we: String = r.get("work_end_time");
                if !ws.is_empty() && (earliest_ws.is_empty() || ws < earliest_ws) {
                    earliest_ws = ws.clone();
                }
                if !we.is_empty() && (latest_we.is_empty() || we > latest_we) {
                    latest_we = we.clone();
                }
                let os: i64 = r.get("odo_start_km");
                let oe: i64 = r.get("odo_end_km");
                let r_dist: i64 = r.get("distance_km");
                let mut r_legs = legs_by_report.remove(&rid).unwrap_or_default();
                let d_km = if !r_legs.is_empty() {
                    r_legs
                        .iter()
                        .map(|l| {
                            if l.odo_start_km > 0 && l.odo_end_km >= l.odo_start_km {
                                l.odo_end_km - l.odo_start_km
                            } else {
                                l.distance_km.max(0)
                            }
                        })
                        .sum::<i64>()
                } else if r_dist > 0 {
                    r_dist
                } else if os > 0 && oe >= os {
                    oe - os
                } else {
                    0
                };
                if r_idx == 0 {
                    first_odo_s = os;
                    last_odo_e = oe;
                }
                total_dist += d_km;
                park_sum += r.get::<i64, _>("parking_bridge_fee_vnd").max(0);
                acv_sum += r.get::<i64, _>("acv_airport_fee_vnd").max(0);
                vetc_sum += r.get::<i64, _>("vetc_ex_vat_vnd").max(0);
                ovn_sum += r.get::<f64, _>("overnight_count").max(0.0);
                ac_sum += r.get::<f64, _>("ac_extra_hours").max(0.0);
                hol_sum += r.get::<f64, _>("holiday_day_count").max(0.0);
                sun_sum += r.get::<f64, _>("sunday_sub_day_count").max(0.0);
                if r.get::<i64, _>("refuel_odo_km") > 0 {
                    refuel_odo = r.get("refuel_odo_km");
                    refuel_st = r.get("refuel_station");
                }
                gas_l += r.get::<f64, _>("fuel_gasoline_liters").max(0.0);
                die_l += r.get::<f64, _>("fuel_diesel_liters").max(0.0);
                if let Some(did) = r.get::<Option<String>, _>("driver_id") {
                    if !did.is_empty() {
                        drv_id = did;
                    }
                }
                let snap: String = r.get("driver_name_snapshot");
                if !snap.trim().is_empty() {
                    drv_name = snap;
                }
                let r_vid: String = r.try_get("vehicle_id").unwrap_or_default();
                if !r_vid.trim().is_empty() {
                    veh_id = r_vid;
                }
                let r_plate: String = r.try_get("veh_plate_no").unwrap_or_default();
                if !r_plate.trim().is_empty() {
                    veh_plate = r_plate;
                }
                let r_vmodel: String = r.try_get("veh_model_name").unwrap_or_default();
                if !r_vmodel.trim().is_empty() {
                    veh_model = r_vmodel;
                }
                let p_sig: String = r.get("passenger_signed_name");
                if !p_sig.trim().is_empty() && !pax_names.contains(&p_sig) {
                    pax_names.push(p_sig);
                }

                if r_legs.is_empty() && d_km > 0 {
                    r_legs.push(TripLegLogDto {
                        id: format!("SYN-{}", rid),
                        leg_seq: (merged_legs.len() + 1) as i64,
                        booking_id: None,
                        from_place: "Điểm xuất phát".into(),
                        to_place: "Điểm kết thúc".into(),
                        start_time: ws,
                        end_time: we,
                        odo_start_km: os,
                        odo_end_km: oe,
                        distance_km: d_km,
                        parking_toll_fee_vnd: r.get("parking_bridge_fee_vnd"),
                        acv_airport_fee_vnd: r.get("acv_airport_fee_vnd"),
                        vetc_ex_vat_vnd: r.get("vetc_ex_vat_vnd"),
                        passenger_signature: r.get("passenger_signed_name"),
                        note: r.get("note"),
                        sub_account_id: None,
                        sub_account_name: None,
                    });
                }
                for mut lg in r_legs {
                    lg.leg_seq = (merged_legs.len() + 1) as i64;
                    merged_legs.push(lg);
                }
            }

            if day_reps.len() > 1 && first_odo_s > 0 {
                last_odo_e = first_odo_s + total_dist;
            }

            let effective_day_kind = if is_sun && raw_day_kind == "WEEKDAY" {
                "SUNDAY".into()
            } else {
                raw_day_kind
            };
            let ot_min = compute_daily_overtime_minutes(
                &earliest_ws,
                &latest_we,
                &effective_day_kind,
                &terms.weekday_start_time,
                &terms.weekday_end_time,
                &terms.weekend_start_time,
                &terms.weekend_end_time,
            );

            let is_sub_veh = !veh_id.is_empty()
                && !terms.vehicle_id.is_empty()
                && veh_id != terms.vehicle_id;
            let is_sub_drv = !drv_id.is_empty()
                && !terms.driver_id.is_empty()
                && drv_id != terms.driver_id;

            activity_days.push(DailyActivityRowDto {
                report_id: Some(first_rid),
                date_iso: d_iso,
                date_dmy: d_dmy,
                weekday_short: weekday_short_str(wd).to_string(),
                is_sunday_calendar: is_sun,
                day_kind: effective_day_kind,
                rental_pay_mode: day_reps[0].get("rental_pay_mode"),
                driver_id: drv_id,
                driver_name: drv_name,
                vehicle_id: veh_id,
                plate_no: veh_plate,
                vehicle_model: veh_model,
                is_substitute_vehicle: is_sub_veh,
                is_substitute_driver: is_sub_drv,
                work_start_time: earliest_ws,
                work_end_time: latest_we,
                overtime_minutes: ot_min,
                overtime_hms: format_minutes_hms(ot_min),
                overtime_hours_decimal: round_2(ot_min as f64 / 60.0),
                odo_start_km: first_odo_s,
                odo_end_km: last_odo_e,
                distance_km: total_dist,
                next_day_deadhead_gap_km: None,
                odo_gap_warning: None,
                parking_bridge_fee_vnd: park_sum,
                acv_airport_fee_vnd: acv_sum,
                vetc_ex_vat_vnd: vetc_sum,
                overnight_count: ovn_sum,
                ac_extra_hours: ac_sum,
                holiday_day_count: hol_sum,
                sunday_sub_day_count: sun_sum,
                refuel_odo_km: refuel_odo,
                refuel_station: refuel_st,
                fuel_gasoline_liters: gas_l,
                fuel_diesel_liters: die_l,
                checklist: chk,
                checklist_passed_count: passed_cnt,
                driver_signed: true,
                operator_signed: day_reps[0].get::<i64, _>("operator_signed") != 0,
                passenger_signed_name: pax_names.join(" / "),
                status: day_reps[0].get("status"),
                note: day_reps[0].get("note"),
                legs: merged_legs,
            });
        } else if let Some(day_bks) = bks_by_date.remove(&d_iso) {
            // Synthesize operating day from non-cancelled bookings with recorded ODO or GPS km
            let mut legs = Vec::new();
            let mut earliest_ws = String::new();
            let mut latest_we = String::new();
            let mut total_dist = 0_i64;
            let mut min_os = 0_i64;
            let mut park_sum = 0_i64;
            let mut acv_sum = 0_i64;
            let mut vetc_sum = 0_i64;
            let mut veh_id = terms.vehicle_id.clone();
            let mut veh_plate = terms.plate_no.clone();
            let mut veh_model = terms.vehicle_model.clone();
            let mut pax_first = String::new();

            for (idx, b) in day_bks.iter().enumerate() {
                let b_vid: String = b.try_get("vehicle_id").unwrap_or_default();
                if !b_vid.trim().is_empty() {
                    veh_id = b_vid;
                }
                let b_plate: String = b.try_get("veh_plate_no").unwrap_or_default();
                if !b_plate.trim().is_empty() {
                    veh_plate = b_plate;
                }
                let b_vmodel: String = b.try_get("veh_model_name").unwrap_or_default();
                if !b_vmodel.trim().is_empty() {
                    veh_model = b_vmodel;
                }
                let st: String = b.get("eff_start_time");
                let et: String = b.get("eff_end_time");
                if earliest_ws.is_empty() || st < earliest_ws {
                    earliest_ws = st.clone();
                }
                if latest_we.is_empty() || et > latest_we {
                    latest_we = et.clone();
                }
                let os: i64 = b.get("odo_start_km");
                let oe: i64 = b.get("odo_end_km");
                let gps_km = b.get::<f64, _>("gps_service_km").round() as i64;
                let dist = if oe >= os && oe > 0 { oe - os } else { gps_km.max(0) };
                if idx == 0 && os > 0 {
                    min_os = os;
                }
                total_dist += dist;
                let pk: i64 = b.get("parking_toll_fee_vnd");
                let acv: i64 = b.get("acv_airport_fee_vnd");
                let vt: i64 = b.get("vetc_ex_vat_vnd");
                park_sum += pk.max(0);
                acv_sum += acv.max(0);
                vetc_sum += vt.max(0);

                let r_vi: String = b.get("route_vi");
                let stops: Vec<&str> = r_vi
                    .split('→')
                    .flat_map(|s| s.split("->"))
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .collect();
                let pax: String = b.get("passenger_name");
                if pax_first.is_empty() {
                    pax_first = pax.clone();
                }
                let req_id: String = b.get("req_acc_id");
                let req_name: String = b.get("req_acc_name");

                legs.push(TripLegLogDto {
                    id: format!("BKLEG-{}", b.get::<String, _>("id")),
                    leg_seq: (idx + 1) as i64,
                    booking_id: Some(b.get("id")),
                    from_place: stops.first().copied().unwrap_or("Điểm đón").to_string(),
                    to_place: stops.last().copied().unwrap_or("Điểm trả").to_string(),
                    start_time: st,
                    end_time: et,
                    odo_start_km: os,
                    odo_end_km: if os > 0 { os + dist } else { 0 },
                    distance_km: dist,
                    parking_toll_fee_vnd: pk,
                    acv_airport_fee_vnd: acv,
                    vetc_ex_vat_vnd: vt,
                    passenger_signature: pax,
                    note: String::new(),
                    sub_account_id: if req_id.is_empty() { None } else { Some(req_id) },
                    sub_account_name: if req_name.is_empty() { None } else { Some(req_name) },
                });
            }

            let eff_kind = if is_sun { "SUNDAY".to_string() } else { "WEEKDAY".to_string() };
            let ot_min = compute_daily_overtime_minutes(
                &earliest_ws,
                &latest_we,
                &eff_kind,
                &terms.weekday_start_time,
                &terms.weekday_end_time,
                &terms.weekend_start_time,
                &terms.weekend_end_time,
            );
            let chk = default_all_passed_checklist_map();
            let passed_cnt = chk.len();

            let is_sub_veh = !veh_id.is_empty()
                && !terms.vehicle_id.is_empty()
                && veh_id != terms.vehicle_id;

            activity_days.push(DailyActivityRowDto {
                report_id: None,
                date_iso: d_iso,
                date_dmy: d_dmy,
                weekday_short: weekday_short_str(wd).to_string(),
                is_sunday_calendar: is_sun,
                day_kind: eff_kind,
                rental_pay_mode: if terms.rental_model == "SPOT" { "SPOT".into() } else { "MONTHLY".into() },
                driver_id: terms.driver_id.clone(),
                driver_name: terms.driver_name.clone(),
                vehicle_id: veh_id,
                plate_no: veh_plate,
                vehicle_model: veh_model,
                is_substitute_vehicle: is_sub_veh,
                is_substitute_driver: false,
                work_start_time: earliest_ws,
                work_end_time: latest_we,
                overtime_minutes: ot_min,
                overtime_hms: format_minutes_hms(ot_min),
                overtime_hours_decimal: round_2(ot_min as f64 / 60.0),
                odo_start_km: min_os,
                odo_end_km: if min_os > 0 { min_os + total_dist } else { 0 },
                distance_km: total_dist,
                next_day_deadhead_gap_km: None,
                odo_gap_warning: None,
                parking_bridge_fee_vnd: park_sum,
                acv_airport_fee_vnd: acv_sum,
                vetc_ex_vat_vnd: vetc_sum,
                overnight_count: 0.0,
                ac_extra_hours: 0.0,
                holiday_day_count: 0.0,
                sunday_sub_day_count: if is_sun { 1.0 } else { 0.0 },
                refuel_odo_km: 0,
                refuel_station: String::new(),
                fuel_gasoline_liters: 0.0,
                fuel_diesel_liters: 0.0,
                checklist: chk,
                checklist_passed_count: passed_cnt,
                driver_signed: true,
                operator_signed: false,
                passenger_signed_name: pax_first,
                status: "SYNCED_BOOKING".into(),
                note: String::new(),
                legs,
            });
        } else {
            activity_days.push(empty_calendar_day(cur_d, terms));
        }

        cur_d += Duration::days(1);
    }

    recompute_deadhead_gaps(&mut activity_days);
    Ok(activity_days)
}

pub async fn build_flexible_statement_bundle(
    pool: &PgPool,
    q: &StatementQuery,
) -> Result<BillingStatementBundleDto, ApiError> {
    let view_mode = q
        .view_mode
        .as_deref()
        .map(str::trim)
        .filter(|s| s.eq_ignore_ascii_case("driver"))
        .map(|_| "driver")
        .unwrap_or("customer");
    let billing_month = q
        .billing_month
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("2026-12");

    let (all_contracts, monthly_prices) = tokio::try_join!(
        batch_load_all_contract_terms_for_month(pool, billing_month),
        load_monthly_fuel_prices(pool),
    )?;

    // ===================== MODE B: DRIVER VIEW (Mẫu 2 & Mẫu 3) =====================
    if view_mode == "driver" {
        let driver_id = q
            .driver_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("D01");
        let vehicle_filter = q
            .vehicle_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("ALL"));

        let drv_row = crate::db::query(
            "SELECT dp.id, a.full_name, COALESCE(v.id, '') AS veh_id,
                    COALESCE(v.plate_no, '') AS plate_no, COALESCE(v.model_name, '') AS model_name,
                    COALESCE(v.fuel_type, 'GASOLINE') AS fuel_type,
                    COALESCE(v.fuel_norm_l_per_100km, 13.0) AS fuel_norm,
                    COALESCE(v.fuel_price_ex_vat_vnd, 20843) AS fuel_price
             FROM driver_profiles dp
             JOIN accounts a ON a.id = dp.account_id
             LEFT JOIN vehicles v ON v.id = COALESCE(?, dp.today_vehicle_id, dp.default_vehicle_id)
             WHERE dp.id = ?",
        )
        .bind(vehicle_filter)
        .bind(driver_id)
        .fetch_optional(pool)
        .await?
        .ok_or_else(|| ApiError::not_found("MSG-COM-E04"))?;

        let drv_name: String = drv_row.get("full_name");
        let primary_ct = all_contracts
            .iter()
            .find(|c| {
                c.driver_id == driver_id
                    && vehicle_filter.map(|vf| c.vehicle_id == vf).unwrap_or(true)
            })
            .or_else(|| {
                vehicle_filter.and_then(|vf| all_contracts.iter().find(|c| c.vehicle_id == vf))
            })
            .cloned();

        let mut terms = if let Some(mut ct) = primary_ct {
            ct.driver_id = driver_id.to_string();
            ct.driver_name = drv_name.clone();
            ct
        } else {
            let d_ft: String = drv_row.get("fuel_type");
            let (d_price, d_price_ym) =
                resolve_fuel_price_from_table(&monthly_prices, billing_month, &d_ft);
            ContractBillingTermsDto {
                contract_id: format!("DRV-{}", driver_id),
                customer_profile_id: String::new(),
                contract_name: format!("Tổng hợp hoạt động lái xe {}", drv_name),
                customer_name: "Đa tuyến / Lịch điều phối NORI".into(),
                rental_model: "SPOT".into(),
                vehicle_id: drv_row.get("veh_id"),
                plate_no: drv_row.get("plate_no"),
                vehicle_model: drv_row.get("model_name"),
                driver_id: driver_id.to_string(),
                driver_name: drv_name.clone(),
                cca_no: format!("DRV-{}", driver_id),
                cutoff_start_day: 1,
                cutoff_end_day: 31,
                schedule_label: "Hà Nội - Miền Bắc".into(),
                base_monthly_fee_vnd: 0,
                daily_km_limit: 100,
                monthly_km_quota: 0,
                sunday_holiday_extra_km: 100,
                fuel_type: d_ft,
                fuel_norm_l_per_100km: drv_row.get("fuel_norm"),
                fuel_price_ex_vat_vnd: d_price,
                fuel_price_mode: "MONTHLY_TABLE".into(),
                fixed_fuel_price_ex_vat_vnd: 0,
                fuel_price_effective_month: d_price_ym,
                fuel_norm_effective_month: String::new(),
                fuel_terms_note: String::new(),
                weekday_start_time: "08:00".into(),
                weekday_end_time: "17:30".into(),
                weekend_start_time: "08:00".into(),
                weekend_end_time: "17:00".into(),
                overtime_hourly_rate_vnd: 94000,
                excess_km_rate_vnd: 9400,
                sunday_sub_day_rate_vnd: 1470000,
                national_holiday_rate_vnd: 1920000,
                overnight_rate_vnd: 520000,
                vat_percent: 8.0,
                vendor_company_en: "LOGITEM VIETNAM NORTH SERVICE CO., LTD".into(),
                vendor_company_vi: "CÔNG TY TNHH DỊCH VỤ LOGITEM VIỆT NAM MIỀN BẮC".into(),
                vendor_address: "Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam".into(),
                vendor_tel_fax: "Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133".into(),
                chief_accountant_name: "N.P.Mai".into(),
                author_name: "N.D.Linh".into(),
            }
        };

        let (p_start, p_end, month_disp) = resolve_billing_period(
            billing_month,
            terms.cutoff_start_day,
            terms.cutoff_end_day,
        );
        let p_start_iso = p_start.format("%Y-%m-%d").to_string();
        let p_end_iso = p_end.format("%Y-%m-%d").to_string();

        let (report_rows, bk_fallback, all_vetc) = tokio::try_join!(
            async {
                if let Some(vf) = vehicle_filter {
                    crate::db::query(
                        "SELECT r.*, COALESCE(v.plate_no, '') AS veh_plate_no, COALESCE(v.model_name, '') AS veh_model_name
                         FROM driver_daily_working_reports r
                         LEFT JOIN vehicles v ON v.id = r.vehicle_id
                         WHERE r.driver_id = ? AND r.vehicle_id = ?
                           AND r.report_date >= ? AND r.report_date <= ?
                         ORDER BY r.report_date ASC",
                    )
                    .bind(driver_id)
                    .bind(vf)
                    .bind(&p_start_iso)
                    .bind(&p_end_iso)
                    .fetch_all(pool)
                    .await
                } else {
                    crate::db::query(
                        "SELECT r.*, COALESCE(v.plate_no, '') AS veh_plate_no, COALESCE(v.model_name, '') AS veh_model_name
                         FROM driver_daily_working_reports r
                         LEFT JOIN vehicles v ON v.id = r.vehicle_id
                         WHERE r.driver_id = ?
                           AND r.report_date >= ? AND r.report_date <= ?
                         ORDER BY r.report_date ASC, r.vehicle_id ASC",
                    )
                    .bind(driver_id)
                    .bind(&p_start_iso)
                    .bind(&p_end_iso)
                    .fetch_all(pool)
                    .await
                }
            },
            async {
                if let Some(vf) = vehicle_filter {
                    crate::db::query(
                        "SELECT b.id, b.start_date, b.route_vi, b.passenger_name, b.gps_service_km,
                                COALESCE(b.vehicle_id, '') AS vehicle_id,
                                COALESCE(v.plate_no, '') AS veh_plate_no,
                                COALESCE(v.model_name, '') AS veh_model_name,
                                COALESCE(NULLIF(b.actual_pickup_time, ''), b.start_time) AS eff_start_time,
                                COALESCE(NULLIF(b.actual_dropoff_time, ''), b.end_time) AS eff_end_time,
                                COALESCE(b.odo_start_km, 0) AS odo_start_km,
                                COALESCE(b.odo_end_km, 0) AS odo_end_km,
                                COALESCE(b.parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                                COALESCE(b.acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                                COALESCE(b.vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd,
                                COALESCE(b.requester_account_id, '') AS req_acc_id,
                                COALESCE(a.full_name, '') AS req_acc_name
                         FROM bookings b
                         LEFT JOIN vehicles v ON v.id = b.vehicle_id
                         LEFT JOIN accounts a ON a.id = b.requester_account_id
                         WHERE b.driver_id = ? AND b.vehicle_id = ?
                           AND b.start_date >= ? AND b.start_date <= ?
                           AND b.status NOT IN ('CANCELLED', 'REJECTED', 'DRAFT')
                           AND (b.trip_step IN ('ONBOARD', 'DONE') OR COALESCE(b.odo_end_km, 0) > 0)
                         ORDER BY b.start_date ASC, b.start_time ASC",
                    )
                    .bind(driver_id)
                    .bind(vf)
                    .bind(&p_start_iso)
                    .bind(&p_end_iso)
                    .fetch_all(pool)
                    .await
                } else {
                    crate::db::query(
                        "SELECT b.id, b.start_date, b.route_vi, b.passenger_name, b.gps_service_km,
                                COALESCE(b.vehicle_id, '') AS vehicle_id,
                                COALESCE(v.plate_no, '') AS veh_plate_no,
                                COALESCE(v.model_name, '') AS veh_model_name,
                                COALESCE(NULLIF(b.actual_pickup_time, ''), b.start_time) AS eff_start_time,
                                COALESCE(NULLIF(b.actual_dropoff_time, ''), b.end_time) AS eff_end_time,
                                COALESCE(b.odo_start_km, 0) AS odo_start_km,
                                COALESCE(b.odo_end_km, 0) AS odo_end_km,
                                COALESCE(b.parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                                COALESCE(b.acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                                COALESCE(b.vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd,
                                COALESCE(b.requester_account_id, '') AS req_acc_id,
                                COALESCE(a.full_name, '') AS req_acc_name
                         FROM bookings b
                         LEFT JOIN vehicles v ON v.id = b.vehicle_id
                         LEFT JOIN accounts a ON a.id = b.requester_account_id
                         WHERE b.driver_id = ?
                           AND b.start_date >= ? AND b.start_date <= ?
                           AND b.status NOT IN ('CANCELLED', 'REJECTED', 'DRAFT')
                           AND (b.trip_step IN ('ONBOARD', 'DONE') OR COALESCE(b.odo_end_km, 0) > 0)
                         ORDER BY b.start_date ASC, b.start_time ASC",
                    )
                    .bind(driver_id)
                    .bind(&p_start_iso)
                    .bind(&p_end_iso)
                    .fetch_all(pool)
                    .await
                }
            },
            crate::db::query(
                "SELECT * FROM vetc_transactions
                 WHERE tx_date >= ? AND tx_date <= ?
                 ORDER BY tx_date ASC, id ASC",
            )
            .bind(&p_start_iso)
            .bind(&p_end_iso)
            .fetch_all(pool),
        )?;

        let mut driven_vehicles: Vec<String> = Vec::new();
        for r in &report_rows {
            let vid: String = r.get("vehicle_id");
            if !vid.is_empty() && !driven_vehicles.contains(&vid) {
                driven_vehicles.push(vid);
            }
        }
        if driven_vehicles.is_empty() && !terms.vehicle_id.is_empty() {
            driven_vehicles.push(terms.vehicle_id.clone());
        }
        if vehicle_filter.is_none() && driven_vehicles.len() > 1 {
            terms.plate_no = format!("{} (+{} xe)", terms.plate_no, driven_vehicles.len() - 1);
        }

        let activity_days = merge_multi_reports_into_days(
            pool,
            report_rows,
            bk_fallback,
            &terms,
            p_start,
            p_end,
        )
        .await?;

        let active_dates: HashSet<String> = activity_days
            .iter()
            .filter(|d| !d.work_start_time.is_empty() || d.distance_km > 0)
            .map(|d| d.date_iso.clone())
            .collect();

        let vetc_transactions: Vec<VetcTransactionDto> = all_vetc
            .into_iter()
            .filter(|vr| {
                let vid: String = vr.get("vehicle_id");
                let dt: String = vr.get("tx_date");
                driven_vehicles.contains(&vid) && active_dates.contains(&dt)
            })
            .map(|vr| VetcTransactionDto {
                id: vr.get("id"),
                vehicle_id: vr.get("vehicle_id"),
                tx_date: vr.get("tx_date"),
                tx_datetime: vr.get("tx_datetime"),
                ticket_code: vr.get("ticket_code"),
                plate_tag: vr.get("plate_tag"),
                station_name: vr.get("station_name"),
                amount_ex_vat_vnd: vr.get("amount_ex_vat_vnd"),
                vat_vnd: vr.get("vat_vnd"),
                amount_inc_vat_vnd: vr.get("amount_inc_vat_vnd"),
            })
            .collect();

        let calculation = compute_statement_totals(
            billing_month,
            &month_disp,
            &p_start_iso,
            &p_end_iso,
            &terms,
            &activity_days,
        );

        return Ok(BillingStatementBundleDto {
            view_mode: "driver".into(),
            selected_customer_id: None,
            selected_sub_account_id: None,
            selected_sub_account_name: None,
            selected_driver_id: Some(driver_id.to_string()),
            customer_grand_total_vnd: calculation.grand_total_vnd,
            customer_contract_summaries: Vec::new(),
            sub_account_summaries: Vec::new(),
            contract_rop_terms: None,
            contract_rop_calculation: None,
            terms,
            bank_accounts: default_bank_accounts(),
            calculation,
            activity_days,
            vetc_transactions,
        });
    }

    // ===================== MODE A: CUSTOMER & SUB-ACCOUNT VIEW (Mẫu 1, 2 & 3) =====================
    // Principle:
    // - Account lớn (Customer) = summary total (`customer_grand_total_vnd`) across all of its contracts (`customer_contract_summaries`).
    // - `Giấy Yêu cầu Thanh toán` (Mẫu 1) is ALWAYS calculated strictly for ONE concrete Contract (Contract base fee + Vehicle fuel norm/price + Trips of that Contract).
    let raw_contract = q.contract_id.as_deref().map(str::trim).unwrap_or("");
    let raw_customer = q.customer_id.as_deref().map(str::trim).unwrap_or("");
    let raw_sub = q.sub_account_id.as_deref().map(str::trim).unwrap_or("");
    let is_all_contracts = raw_contract.is_empty() || raw_contract.eq_ignore_ascii_case("ALL");
    let is_all_subs = raw_sub.is_empty() || raw_sub.eq_ignore_ascii_case("ALL");

    let resolved_customer_id = if !raw_customer.is_empty() {
        raw_customer.to_string()
    } else if !is_all_contracts {
        all_contracts
            .iter()
            .find(|c| c.contract_id == raw_contract)
            .map(|c| c.customer_profile_id.clone())
            .unwrap_or_default()
    } else if let Some(first) = all_contracts.first() {
        first.customer_profile_id.clone()
    } else {
        return Err(ApiError::bad_request("MSG-COM-E01"));
    };

    let customer_contracts: Vec<ContractBillingTermsDto> = if !resolved_customer_id.is_empty() {
        all_contracts
            .iter()
            .filter(|c| c.customer_profile_id == resolved_customer_id)
            .cloned()
            .collect()
    } else if !is_all_contracts {
        all_contracts
            .iter()
            .filter(|c| c.contract_id == raw_contract)
            .cloned()
            .collect()
    } else {
        Vec::new()
    };

    // Standard path: Customer has >= 1 Contract -> compute per-contract ROP statements & Customer Grand Total
    if !customer_contracts.is_empty() {
        let mut contract_bundles: Vec<(
            BillingStatementBundleDto,
            Vec<SubAccountUsageSummaryDto>,
        )> = Vec::with_capacity(customer_contracts.len());
        let mut contract_summaries: Vec<CustomerContractBillingSummaryDto> =
            Vec::with_capacity(customer_contracts.len());

        let mut join_set = tokio::task::JoinSet::new();
        for (idx, ct) in customer_contracts.iter().cloned().enumerate() {
            let pool_c = pool.clone();
            let cust_c = resolved_customer_id.clone();
            let bm_c = billing_month.to_string();
            join_set.spawn(async move {
                let cid = ct.contract_id.clone();
                let mut b =
                    crate::routes::billing_reports::build_statement_bundle_with_terms(
                        &pool_c, ct, &bm_c,
                    )
                    .await?;
                let p_s = b.calculation.period_start_iso.clone();
                let p_e = b.calculation.period_end_iso.clone();
                let subs = annotate_and_summarize_sub_accounts(
                    &pool_c,
                    &cust_c,
                    &cid,
                    &b.terms,
                    &p_s,
                    &p_e,
                    &mut b.activity_days,
                )
                .await?;
                Ok::<(usize, BillingStatementBundleDto, Vec<SubAccountUsageSummaryDto>), ApiError>((
                    idx, b, subs,
                ))
            });
        }

        let mut indexed_results = Vec::with_capacity(customer_contracts.len());
        while let Some(res) = join_set.join_next().await {
            let item = res.map_err(|e| ApiError::internal(format!("billing task join: {}", e)))??;
            indexed_results.push(item);
        }
        indexed_results.sort_by_key(|(idx, _, _)| *idx);

        for (_, b, subs) in indexed_results {
            let c = &b.calculation;
            let trip_surcharges = c.overtime_charge_vnd
                + c.excess_km_charge_vnd
                + c.sunday_sub_charge_vnd
                + c.national_holiday_charge_vnd
                + c.overnight_charge_vnd
                + c.total_vetc_ex_vat_vnd;

            contract_summaries.push(CustomerContractBillingSummaryDto {
                contract_id: b.terms.contract_id.clone(),
                cca_no: b.terms.cca_no.clone(),
                contract_name: b.terms.contract_name.clone(),
                rental_model: b.terms.rental_model.clone(),
                vehicle_id: b.terms.vehicle_id.clone(),
                plate_no: b.terms.plate_no.clone(),
                vehicle_model: b.terms.vehicle_model.clone(),
                driver_name: b.terms.driver_name.clone(),
                active_working_days: c.active_working_days,
                total_actual_km: c.total_actual_km,
                total_overtime_hours: c.total_overtime_hours,
                base_monthly_fee_vnd: c.base_monthly_fee_vnd,
                fuel_charge_vnd: c.fuel_charge_vnd,
                trip_surcharges_ex_vat_vnd: trip_surcharges,
                vat_amount_vnd: c.vat_amount_vnd,
                bridge_parking_acv_reimburse_vnd: c.bridge_parking_acv_reimburse_vnd,
                grand_total_vnd: c.grand_total_vnd,
            });
            contract_bundles.push((b, subs));
        }

        let customer_grand_total: i64 = contract_summaries
            .iter()
            .map(|s| s.grand_total_vnd)
            .sum();

        // Merge sub-account usage across the customer's contracts while remembering each sub-account's primary contract
        let mut merged_subs_map: HashMap<String, SubAccountUsageSummaryDto> = HashMap::new();
        for (b, subs) in &contract_bundles {
            for s in subs {
                let entry = merged_subs_map
                    .entry(s.account_id.clone())
                    .or_insert_with(|| SubAccountUsageSummaryDto {
                        account_id: s.account_id.clone(),
                        full_name: s.full_name.clone(),
                        role: s.role.clone(),
                        dept_vi: s.dept_vi.clone(),
                        primary_contract_id: None,
                        primary_cca_no: None,
                        active_days: 0,
                        leg_count: 0,
                        total_km: 0,
                        overtime_minutes: 0,
                        overtime_hms: "0:00:00".into(),
                        overtime_hours: 0.0,
                        toll_parking_acv_vetc_vnd: 0,
                    });
                if s.leg_count > 0 && entry.primary_contract_id.is_none() {
                    entry.primary_contract_id = Some(b.terms.contract_id.clone());
                    entry.primary_cca_no = Some(if b.terms.cca_no.is_empty() {
                        b.terms.contract_id.clone()
                    } else {
                        b.terms.cca_no.clone()
                    });
                }
                entry.active_days += s.active_days;
                entry.leg_count += s.leg_count;
                entry.total_km += s.total_km;
                entry.overtime_minutes += s.overtime_minutes;
                entry.overtime_hms = format_minutes_hms(entry.overtime_minutes);
                entry.overtime_hours = round_2(entry.overtime_minutes as f64 / 60.0);
                entry.toll_parking_acv_vetc_vnd += s.toll_parking_acv_vetc_vnd;
            }
        }
        let mut merged_subs: Vec<SubAccountUsageSummaryDto> =
            merged_subs_map.into_values().collect();
        merged_subs.sort_by(|a, b| {
            b.total_km
                .cmp(&a.total_km)
                .then_with(|| b.leg_count.cmp(&a.leg_count))
                .then_with(|| a.full_name.cmp(&b.full_name))
        });

        // Pick active contract: explicit contract_id if valid (and if sub-account is chosen, auto-switch to the contract where that sub-account actually rode if current contract has 0 legs for them!)
        let mut chosen_idx = if !is_all_contracts {
            contract_bundles
                .iter()
                .position(|(b, _)| b.terms.contract_id == raw_contract)
                .unwrap_or(0)
        } else {
            0
        };

        if !is_all_subs {
            let has_legs_on_chosen = contract_bundles[chosen_idx]
                .1
                .iter()
                .any(|s| s.account_id == raw_sub && s.leg_count > 0);
            if !has_legs_on_chosen {
                if let Some(better_idx) = contract_bundles.iter().position(|(_, subs)| {
                    subs.iter().any(|s| s.account_id == raw_sub && s.leg_count > 0)
                }) {
                    chosen_idx = better_idx;
                }
            }
        }

        let (mut active_bundle, _) = contract_bundles.swap_remove(chosen_idx);
        active_bundle.view_mode = "customer".into();
        active_bundle.selected_customer_id = if resolved_customer_id.is_empty() {
            None
        } else {
            Some(resolved_customer_id)
        };
        active_bundle.customer_grand_total_vnd = customer_grand_total;
        active_bundle.customer_contract_summaries = contract_summaries;
        active_bundle.sub_account_summaries = merged_subs;
        active_bundle.contract_rop_terms = Some(active_bundle.terms.clone());
        active_bundle.contract_rop_calculation = Some(active_bundle.calculation.clone());

        if !is_all_subs {
            filter_bundle_for_sub_account(&mut active_bundle, raw_sub, billing_month);
        }

        return Ok(active_bundle);
    }

    // Fallback ONLY when a Walk-in / Individual Customer has 0 contracts in `contracts`
    let cp_row = crate::db::query("SELECT id, name FROM customer_profiles WHERE id = ?")
        .bind(&resolved_customer_id)
        .fetch_optional(pool)
        .await?
        .ok_or_else(|| ApiError::not_found("MSG-COM-E04"))?;
    let cp_name: String = cp_row.get("name");

    let (spot_fprice, spot_fprice_ym) =
        resolve_fuel_price_from_table(&monthly_prices, billing_month, "GASOLINE");
    let mut terms = ContractBillingTermsDto {
        contract_id: format!("SPOT-{}", resolved_customer_id),
        customer_profile_id: resolved_customer_id.clone(),
        contract_name: format!("Đối soát chuyến lẻ — {}", cp_name),
        customer_name: cp_name,
        rental_model: "SPOT".into(),
        vehicle_id: String::new(),
        plate_no: "Theo chuyến".into(),
        vehicle_model: "NORI Fleet".into(),
        driver_id: String::new(),
        driver_name: "Đội ngũ lái xe NORI".into(),
        cca_no: format!("SPOT-{}", resolved_customer_id),
        cutoff_start_day: 1,
        cutoff_end_day: 31,
        schedule_label: "Theo phát sinh chuyến thực tế".into(),
        base_monthly_fee_vnd: 0,
        daily_km_limit: 100,
        monthly_km_quota: 0,
        sunday_holiday_extra_km: 0,
        fuel_type: "GASOLINE".into(),
        fuel_norm_l_per_100km: 13.0,
        fuel_price_ex_vat_vnd: spot_fprice,
        fuel_price_mode: "MONTHLY_TABLE".into(),
        fixed_fuel_price_ex_vat_vnd: 0,
        fuel_price_effective_month: spot_fprice_ym,
        fuel_norm_effective_month: String::new(),
        fuel_terms_note: String::new(),
        weekday_start_time: "08:00".into(),
        weekday_end_time: "17:30".into(),
        weekend_start_time: "08:00".into(),
        weekend_end_time: "17:00".into(),
        overtime_hourly_rate_vnd: 94000,
        excess_km_rate_vnd: 14000,
        sunday_sub_day_rate_vnd: 1470000,
        national_holiday_rate_vnd: 1920000,
        overnight_rate_vnd: 520000,
        vat_percent: 8.0,
        vendor_company_en: "LOGITEM VIETNAM NORTH SERVICE CO., LTD".into(),
        vendor_company_vi: "CÔNG TY TNHH DỊCH VỤ LOGITEM VIỆT NAM MIỀN BẮC".into(),
        vendor_address: "Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam".into(),
        vendor_tel_fax: "Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133".into(),
        chief_accountant_name: "N.P.Mai".into(),
        author_name: "N.D.Linh".into(),
    };

    let (p_start, p_end, month_disp) = resolve_billing_period(
        billing_month,
        terms.cutoff_start_day,
        terms.cutoff_end_day,
    );
    let p_start_iso = p_start.format("%Y-%m-%d").to_string();
    let p_end_iso = p_end.format("%Y-%m-%d").to_string();

    let bk_fallback = crate::db::query(
        "SELECT b.id, b.start_date, b.route_vi, b.passenger_name, b.gps_service_km,
                COALESCE(b.cash_amount_vnd, 0) AS cash_amount_vnd,
                COALESCE(NULLIF(b.actual_pickup_time, ''), b.start_time) AS eff_start_time,
                COALESCE(NULLIF(b.actual_dropoff_time, ''), b.end_time) AS eff_end_time,
                COALESCE(b.odo_start_km, 0) AS odo_start_km,
                COALESCE(b.odo_end_km, 0) AS odo_end_km,
                COALESCE(b.parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                COALESCE(b.acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                COALESCE(b.vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd,
                COALESCE(b.requester_account_id, '') AS req_acc_id,
                COALESCE(a.full_name, '') AS req_acc_name
         FROM bookings b
         LEFT JOIN accounts a ON a.id = b.requester_account_id
         WHERE b.customer_profile_id = ?
           AND b.start_date >= ? AND b.start_date <= ?
           AND b.status NOT IN ('CANCELLED', 'REJECTED', 'DRAFT', 'PENDING_CORP')
           AND (b.trip_step IN ('PICKUP', 'ONBOARD', 'DONE') OR COALESCE(b.odo_end_km, 0) > 0 OR b.gps_service_km > 0)
         ORDER BY b.start_date ASC, b.start_time ASC",
    )
    .bind(&resolved_customer_id)
    .bind(&p_start_iso)
    .bind(&p_end_iso)
    .fetch_all(pool)
    .await?;

    let spot_cash_sum: i64 = bk_fallback
        .iter()
        .map(|b| b.get::<i64, _>("cash_amount_vnd").max(0))
        .sum();
    if spot_cash_sum > 0 {
        terms.base_monthly_fee_vnd = spot_cash_sum;
    }

    let mut activity_days = merge_multi_reports_into_days(
        pool,
        Vec::new(),
        bk_fallback,
        &terms,
        p_start,
        p_end,
    )
    .await?;

    let summaries = annotate_and_summarize_sub_accounts(
        pool,
        &resolved_customer_id,
        "",
        &terms,
        &p_start_iso,
        &p_end_iso,
        &mut activity_days,
    )
    .await?;

    let calculation = compute_statement_totals(
        billing_month,
        &month_disp,
        &p_start_iso,
        &p_end_iso,
        &terms,
        &activity_days,
    );

    let mut bundle = BillingStatementBundleDto {
        view_mode: "customer".into(),
        selected_customer_id: Some(resolved_customer_id),
        selected_sub_account_id: None,
        selected_sub_account_name: None,
        selected_driver_id: None,
        customer_grand_total_vnd: calculation.grand_total_vnd,
        customer_contract_summaries: Vec::new(),
        sub_account_summaries: summaries,
        contract_rop_terms: Some(terms.clone()),
        contract_rop_calculation: Some(calculation.clone()),
        terms,
        bank_accounts: default_bank_accounts(),
        calculation,
        activity_days,
        vetc_transactions: Vec::new(),
    };

    if !is_all_subs {
        filter_bundle_for_sub_account(&mut bundle, raw_sub, billing_month);
    }

    Ok(bundle)
}
