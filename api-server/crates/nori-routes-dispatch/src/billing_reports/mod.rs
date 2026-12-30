use axum::{
    extract::{Path, Query, State},
    routing::{get, post, put},
    Json, Router,
};
use chrono::{Datelike, Duration, NaiveDate, Weekday};
use serde::{Deserialize, Serialize};
use sqlx::{PgPool, Row};
use std::collections::HashMap;

use crate::{
    auth_guard::AuthUser,
    domain::validation::parse_hhmm,
    error::{api_ok, api_ok_msg, ApiError, SuccessEnvelope},
    state::AppState,
};

pub mod daily;
pub use daily::*;

use daily::{
    create_vetc_transaction, get_driver_daily_working_report,
    get_driver_daily_working_reports_history, list_recent_daily_working_reports,
    submit_driver_daily_working_report, sync_period_from_dispatch, upsert_daily_activity_row,
};

pub const CHECKLIST_16_KEYS: &[&str] = &[
    "engine_oil",
    "brake_fluid",
    "ac_system",
    "power_steering_oil",
    "transport_contract",
    "vehicle_papers",
    "clean_and_neat",
    "wipers",
    "brakes",
    "lights_system",
    "battery",
    "engine_coolant",
    "rental_contract",
    "tires_and_tools",
    "seatbelts",
    "washer_fluid",
];

pub fn default_all_passed_checklist_map() -> HashMap<String, bool> {
    CHECKLIST_16_KEYS
        .iter()
        .map(|k| ((*k).to_string(), true))
        .collect()
}

pub fn default_bank_accounts() -> Vec<BankAccountInfoDto> {
    vec![
        BankAccountInfoDto {
            bank_line: "A/C No at MIZUHO BANK, LTD - Hanoi Branch (SWIFT code: MHCBVNVX)".to_string(),
            account_line: "VND: H15-795-019072".to_string(),
        },
        BankAccountInfoDto {
            bank_line: "A/C No at VIETCOMBANK-Hoan Kiem Branch (SWIFT code: BFTVVNVX)".to_string(),
            account_line: "VND: 0301000393968".to_string(),
        },
        BankAccountInfoDto {
            bank_line: "A/C No at MUFG, LTD - Hanoi Branch (SWIFT code: BOTKVNV5)".to_string(),
            account_line: "VND: 541125".to_string(),
        },
        BankAccountInfoDto {
            bank_line: "A/C No at SUMITOMO MITSUI BANKING CORPORATION - Hanoi Branch (SWIFT code: SMBCVNVX)".to_string(),
            account_line: "VND: 10085201".to_string(),
        },
        BankAccountInfoDto {
            bank_line: "A/C No at BIDV So giao dich 1 Branch (SWIFT code: BIDVVNVX)".to_string(),
            account_line: "VND: 8600426686".to_string(),
        },
    ]
}

pub fn router() -> Router<AppState> {
    Router::new()
        .route(
            "/billing-reports/catalog",
            get(crate::routes::billing_reports_views::get_billing_catalog),
        )
        .route(
            "/billing-reports/fuel-prices",
            get(crate::routes::billing_reports_views::list_monthly_fuel_prices)
                .put(crate::routes::billing_reports_views::upsert_monthly_fuel_price),
        )
        .route(
            "/billing-reports/fuel-prices/{billing_month}",
            axum::routing::delete(crate::routes::billing_reports_views::delete_monthly_fuel_price),
        )
        .route("/billing-reports/contracts", get(list_billing_contracts))
        .route(
            "/billing-reports/contracts/{contract_id}/terms",
            put(update_contract_billing_terms),
        )
        .route("/billing-reports/statement", get(get_billing_statement))
        .route(
            "/billing-reports/daily-activity",
            put(upsert_daily_activity_row),
        )
        .route(
            "/billing-reports/sync-from-dispatch",
            post(sync_period_from_dispatch),
        )
        .route(
            "/billing-reports/vetc",
            post(create_vetc_transaction),
        )
        .route(
            "/billing-reports/recent-submissions",
            get(list_recent_daily_working_reports),
        )
        .route(
            "/driver/daily-working-report",
            get(get_driver_daily_working_report).post(submit_driver_daily_working_report),
        )
        .route(
            "/driver/daily-working-reports/history",
            get(get_driver_daily_working_reports_history),
        )
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BankAccountInfoDto {
    pub bank_line: String,
    pub account_line: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ContractBillingTermsDto {
    pub contract_id: String,
    #[serde(default)]
    pub customer_profile_id: String,
    pub contract_name: String,
    pub customer_name: String,
    pub rental_model: String,
    pub vehicle_id: String,
    pub plate_no: String,
    pub vehicle_model: String,
    pub driver_id: String,
    pub driver_name: String,
    pub cca_no: String,
    pub cutoff_start_day: i64,
    pub cutoff_end_day: i64,
    pub schedule_label: String,
    pub base_monthly_fee_vnd: i64,
    #[serde(default)]
    pub daily_km_limit: i64,
    pub monthly_km_quota: i64,
    pub sunday_holiday_extra_km: i64,
    pub fuel_type: String,
    pub fuel_norm_l_per_100km: f64,
    pub fuel_price_ex_vat_vnd: i64,
    #[serde(default)]
    pub fuel_price_mode: String,
    #[serde(default)]
    pub fixed_fuel_price_ex_vat_vnd: i64,
    #[serde(default)]
    pub fuel_price_effective_month: String,
    #[serde(default)]
    pub fuel_norm_effective_month: String,
    #[serde(default)]
    pub fuel_terms_note: String,
    pub weekday_start_time: String,
    pub weekday_end_time: String,
    pub weekend_start_time: String,
    pub weekend_end_time: String,
    pub overtime_hourly_rate_vnd: i64,
    pub excess_km_rate_vnd: i64,
    pub sunday_sub_day_rate_vnd: i64,
    pub national_holiday_rate_vnd: i64,
    pub overnight_rate_vnd: i64,
    pub vat_percent: f64,
    pub vendor_company_en: String,
    pub vendor_company_vi: String,
    pub vendor_address: String,
    pub vendor_tel_fax: String,
    pub chief_accountant_name: String,
    pub author_name: String,
}

#[derive(Debug, Deserialize)]
pub struct UpdateContractBillingTermsReq {
    pub cca_no: Option<String>,
    pub cutoff_start_day: Option<i64>,
    pub cutoff_end_day: Option<i64>,
    pub schedule_label: Option<String>,
    pub base_monthly_fee_vnd: Option<i64>,
    pub monthly_km_quota: Option<i64>,
    pub sunday_holiday_extra_km: Option<i64>,
    pub fuel_type: Option<String>,
    pub fuel_norm_l_per_100km: Option<f64>,
    pub fuel_price_ex_vat_vnd: Option<i64>,
    pub weekday_start_time: Option<String>,
    pub weekday_end_time: Option<String>,
    pub weekend_start_time: Option<String>,
    pub weekend_end_time: Option<String>,
    pub overtime_hourly_rate_vnd: Option<i64>,
    pub excess_km_rate_vnd: Option<i64>,
    pub sunday_sub_day_rate_vnd: Option<i64>,
    pub national_holiday_rate_vnd: Option<i64>,
    pub overnight_rate_vnd: Option<i64>,
    pub vat_percent: Option<f64>,
    pub vendor_company_en: Option<String>,
    pub vendor_company_vi: Option<String>,
    pub vendor_address: Option<String>,
    pub vendor_tel_fax: Option<String>,
    pub chief_accountant_name: Option<String>,
    pub author_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TripLegLogDto {
    pub id: String,
    pub leg_seq: i64,
    pub booking_id: Option<String>,
    pub from_place: String,
    pub to_place: String,
    pub start_time: String,
    pub end_time: String,
    pub odo_start_km: i64,
    pub odo_end_km: i64,
    pub distance_km: i64,
    pub parking_toll_fee_vnd: i64,
    #[serde(default)]
    pub acv_airport_fee_vnd: i64,
    #[serde(default)]
    pub vetc_ex_vat_vnd: i64,
    pub passenger_signature: String,
    pub note: String,
    #[serde(default)]
    pub sub_account_id: Option<String>,
    #[serde(default)]
    pub sub_account_name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DailyActivityRowDto {
    pub report_id: Option<String>,
    pub date_iso: String,
    pub date_dmy: String,
    pub weekday_short: String,
    pub is_sunday_calendar: bool,
    pub day_kind: String,
    pub rental_pay_mode: String,
    pub driver_id: String,
    pub driver_name: String,
    #[serde(default)]
    pub vehicle_id: String,
    #[serde(default)]
    pub plate_no: String,
    #[serde(default)]
    pub vehicle_model: String,
    #[serde(default)]
    pub is_substitute_vehicle: bool,
    #[serde(default)]
    pub is_substitute_driver: bool,
    pub work_start_time: String,
    pub work_end_time: String,
    pub overtime_minutes: i64,
    pub overtime_hms: String,
    pub overtime_hours_decimal: f64,
    pub odo_start_km: i64,
    pub odo_end_km: i64,
    pub distance_km: i64,
    pub next_day_deadhead_gap_km: Option<i64>,
    pub odo_gap_warning: Option<String>,
    pub parking_bridge_fee_vnd: i64,
    pub acv_airport_fee_vnd: i64,
    pub vetc_ex_vat_vnd: i64,
    pub overnight_count: f64,
    pub ac_extra_hours: f64,
    pub holiday_day_count: f64,
    pub sunday_sub_day_count: f64,
    pub refuel_odo_km: i64,
    pub refuel_station: String,
    pub fuel_gasoline_liters: f64,
    pub fuel_diesel_liters: f64,
    pub checklist: HashMap<String, bool>,
    pub checklist_passed_count: usize,
    pub driver_signed: bool,
    pub operator_signed: bool,
    pub passenger_signed_name: String,
    pub status: String,
    pub note: String,
    pub legs: Vec<TripLegLogDto>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VetcTransactionDto {
    pub id: String,
    pub vehicle_id: String,
    pub tx_date: String,
    pub tx_datetime: String,
    pub ticket_code: String,
    pub plate_tag: String,
    pub station_name: String,
    pub amount_ex_vat_vnd: i64,
    pub vat_vnd: i64,
    pub amount_inc_vat_vnd: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PaymentRequestCalculationDto {
    pub billing_month: String,
    pub billing_month_display: String,
    pub period_start_iso: String,
    pub period_end_iso: String,
    pub active_working_days: i64,
    pub submitted_daily_reports_count: i64,
    pub odo_anomaly_count: i64,
    pub base_monthly_fee_vnd: i64,
    pub monthly_km_quota: i64,
    pub extra_holiday_sunday_km: i64,
    pub effective_km_quota: i64,
    pub total_actual_km: i64,
    pub excess_km: i64,
    pub excess_km_rate_vnd: i64,
    pub excess_km_charge_vnd: i64,
    pub fuel_norm_l_per_100km: f64,
    pub fuel_consumption_liters: f64,
    pub fuel_price_ex_vat_vnd: i64,
    pub fuel_type: String,
    #[serde(default)]
    pub fuel_price_mode: String,
    #[serde(default)]
    pub fuel_price_effective_month: String,
    #[serde(default)]
    pub fuel_norm_effective_month: String,
    #[serde(default)]
    pub fuel_terms_note: String,
    pub fuel_charge_vnd: i64,
    pub total_overtime_minutes: i64,
    pub total_overtime_hms: String,
    pub total_overtime_hours: f64,
    pub overtime_hourly_rate_vnd: i64,
    pub overtime_charge_vnd: i64,
    pub total_sunday_sub_days: f64,
    pub sunday_sub_day_rate_vnd: i64,
    pub sunday_sub_charge_vnd: i64,
    pub total_national_holiday_days: f64,
    pub national_holiday_rate_vnd: i64,
    pub national_holiday_charge_vnd: i64,
    pub total_overnight_nights: f64,
    pub overnight_rate_vnd: i64,
    pub overnight_charge_vnd: i64,
    pub total_vetc_ex_vat_vnd: i64,
    pub subtotal_a_vnd: i64,
    pub vat_percent: f64,
    pub vat_amount_vnd: i64,
    pub subtotal_b_vnd: i64,
    pub total_parking_bridge_vnd: i64,
    pub total_acv_airport_vnd: i64,
    pub bridge_parking_acv_reimburse_vnd: i64,
    pub grand_total_vnd: i64,
}

#[derive(Debug, Clone, Serialize)]
pub struct BillingStatementBundleDto {
    #[serde(default)]
    pub view_mode: String,
    #[serde(default)]
    pub selected_customer_id: Option<String>,
    #[serde(default)]
    pub selected_sub_account_id: Option<String>,
    #[serde(default)]
    pub selected_sub_account_name: Option<String>,
    #[serde(default)]
    pub selected_driver_id: Option<String>,
    #[serde(default)]
    pub customer_grand_total_vnd: i64,
    #[serde(default)]
    pub customer_contract_summaries:
        Vec<crate::routes::billing_reports_views::CustomerContractBillingSummaryDto>,
    #[serde(default)]
    pub sub_account_summaries: Vec<crate::routes::billing_reports_views::SubAccountUsageSummaryDto>,
    #[serde(default)]
    pub contract_rop_terms: Option<ContractBillingTermsDto>,
    #[serde(default)]
    pub contract_rop_calculation: Option<PaymentRequestCalculationDto>,
    pub terms: ContractBillingTermsDto,
    pub bank_accounts: Vec<BankAccountInfoDto>,
    pub calculation: PaymentRequestCalculationDto,
    pub activity_days: Vec<DailyActivityRowDto>,
    pub vetc_transactions: Vec<VetcTransactionDto>,
}

#[derive(Debug, Default, Deserialize)]
pub struct StatementQuery {
    pub view_mode: Option<String>,
    pub contract_id: Option<String>,
    pub customer_id: Option<String>,
    pub sub_account_id: Option<String>,
    pub driver_id: Option<String>,
    pub vehicle_id: Option<String>,
    pub billing_month: Option<String>, // YYYY-MM (e.g. "2026-12")
}

#[derive(Debug, Deserialize)]
pub struct UpsertTripLegInput {
    pub leg_seq: Option<i64>,
    pub booking_id: Option<String>,
    pub from_place: String,
    pub to_place: String,
    pub start_time: String,
    pub end_time: String,
    pub odo_start_km: i64,
    pub odo_end_km: i64,
    pub parking_toll_fee_vnd: Option<i64>,
    pub acv_airport_fee_vnd: Option<i64>,
    pub vetc_ex_vat_vnd: Option<i64>,
    pub passenger_signature: Option<String>,
    pub note: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct UpsertDailyActivityReq {
    pub contract_id: Option<String>,
    pub vehicle_id: String,
    pub driver_id: Option<String>,
    pub driver_name: Option<String>,
    pub report_date: String,
    pub rental_pay_mode: Option<String>,
    pub day_kind: Option<String>,
    pub work_start_time: Option<String>,
    pub work_end_time: Option<String>,
    pub odo_start_km: Option<i64>,
    pub odo_end_km: Option<i64>,
    pub parking_bridge_fee_vnd: Option<i64>,
    pub acv_airport_fee_vnd: Option<i64>,
    pub vetc_ex_vat_vnd: Option<i64>,
    pub overnight_count: Option<f64>,
    pub ac_extra_hours: Option<f64>,
    pub holiday_day_count: Option<f64>,
    pub sunday_sub_day_count: Option<f64>,
    pub refuel_odo_km: Option<i64>,
    pub refuel_station: Option<String>,
    pub fuel_gasoline_liters: Option<f64>,
    pub fuel_diesel_liters: Option<f64>,
    pub checklist: Option<HashMap<String, bool>>,
    pub driver_signed: Option<bool>,
    pub operator_signed: Option<bool>,
    pub passenger_signed_name: Option<String>,
    pub status: Option<String>,
    pub note: Option<String>,
    pub legs: Option<Vec<UpsertTripLegInput>>,
}

#[derive(Debug, Deserialize)]
pub struct SyncFromDispatchReq {
    pub contract_id: String,
    pub billing_month: String,
}

#[derive(Debug, Deserialize)]
pub struct CreateVetcTxReq {
    pub vehicle_id: String,
    pub tx_date: String,
    pub tx_time: Option<String>,
    pub ticket_code: Option<String>,
    pub station_name: Option<String>,
    pub amount_ex_vat_vnd: i64,
    pub vat_vnd: Option<i64>,
}

#[derive(Debug, Deserialize)]
pub struct DriverReportQuery {
    pub date: Option<String>,
    pub vehicle_id: Option<String>,
}

pub fn compute_daily_overtime_minutes(
    work_start: &str,
    work_end: &str,
    day_kind: &str,
    weekday_start: &str,
    weekday_end: &str,
    weekend_start: &str,
    weekend_end: &str,
) -> i64 {
    let ws = match parse_hhmm(work_start.trim()) {
        Ok(m) => m,
        Err(_) => return 0,
    };
    let we_raw = match parse_hhmm(work_end.trim()) {
        Ok(m) => m,
        Err(_) => return 0,
    };
    let we = if we_raw < ws { we_raw + 24 * 60 } else { we_raw };

    let is_special = matches!(
        day_kind.trim().to_uppercase().as_str(),
        "SUNDAY" | "NATIONAL_HOLIDAY" | "SUBSTITUTE"
    );
    let (std_start_str, std_end_str) = if is_special {
        (weekend_start, weekend_end)
    } else {
        (weekday_start, weekday_end)
    };
    let std_start = parse_hhmm(std_start_str).unwrap_or(8 * 60);
    let std_end = parse_hhmm(std_end_str).unwrap_or(if is_special { 17 * 60 } else { 20 * 60 });

    let early = (std_start - ws).max(0);
    let late = (we - std_end).max(0);
    (early + late) as i64
}

pub fn format_minutes_hms(total_min: i64) -> String {
    let h = total_min.max(0) / 60;
    let m = total_min.max(0) % 60;
    format!("{}:{:02}:00", h, m)
}

pub fn round_2(val: f64) -> f64 {
    (val * 100.0).round() / 100.0
}

pub fn resolve_billing_period(
    billing_month: &str,
    cutoff_start_day: i64,
    cutoff_end_day: i64,
) -> (NaiveDate, NaiveDate, String) {
    let parts: Vec<&str> = billing_month.trim().split('-').collect();
    let (year, month) = if parts.len() >= 2 {
        (
            parts[0].parse::<i32>().unwrap_or(2026),
            parts[1].parse::<u32>().unwrap_or(12).clamp(1, 12),
        )
    } else {
        (2026, 12)
    };

    let month_short = match month {
        1 => "Jan",
        2 => "Feb",
        3 => "Mar",
        4 => "Apr",
        5 => "May",
        6 => "Jun",
        7 => "Jul",
        8 => "Aug",
        9 => "Sep",
        10 => "Oct",
        11 => "Nov",
        _ => "Dec",
    };
    let display = format!("{}-{}", month_short, year);

    let last_day_of_month = |y: i32, m: u32| -> u32 {
        let (ny, nm) = if m == 12 { (y + 1, 1) } else { (y, m + 1) };
        let first_next = NaiveDate::from_ymd_opt(ny, nm, 1).expect("valid first of month");
        (first_next - Duration::days(1)).day()
    };

    if cutoff_start_day <= 1 {
        let start = NaiveDate::from_ymd_opt(year, month, 1).expect("valid start");
        let end_d = (cutoff_end_day.clamp(28, 31) as u32).min(last_day_of_month(year, month));
        let end = NaiveDate::from_ymd_opt(year, month, end_d).expect("valid end");
        return (start, end, display);
    }

    let (prev_y, prev_m) = if month == 1 {
        (year - 1, 12)
    } else {
        (year, month - 1)
    };
    let start_d = (cutoff_start_day.clamp(2, 28) as u32).min(last_day_of_month(prev_y, prev_m));
    let end_d = (cutoff_end_day.clamp(1, 28) as u32).min(last_day_of_month(year, month));

    let start = NaiveDate::from_ymd_opt(prev_y, prev_m, start_d).expect("valid period start");
    let end = NaiveDate::from_ymd_opt(year, month, end_d).expect("valid period end");
    (start, end, display)
}

pub fn compute_statement_totals(
    billing_month: &str,
    billing_month_display: &str,
    period_start_iso: &str,
    period_end_iso: &str,
    terms: &ContractBillingTermsDto,
    days: &[DailyActivityRowDto],
) -> PaymentRequestCalculationDto {
    let mut active_working_days = 0_i64;
    let mut submitted_daily_reports_count = 0_i64;
    let mut odo_anomaly_count = 0_i64;
    let mut total_actual_km = 0_i64;
    let mut total_overtime_minutes = 0_i64;
    let mut total_sunday_sub_days = 0.0_f64;
    let mut total_national_holiday_days = 0.0_f64;
    let mut total_overnight_nights = 0.0_f64;
    let mut total_ac_extra_hours = 0.0_f64;
    let mut total_vetc_ex_vat_vnd = 0_i64;
    let mut total_parking_bridge_vnd = 0_i64;
    let mut total_acv_airport_vnd = 0_i64;

    for d in days {
        if d.report_id.is_some() {
            submitted_daily_reports_count += 1;
        }
        if !d.work_start_time.is_empty() || d.distance_km > 0 {
            active_working_days += 1;
        }
        if d.odo_gap_warning.is_some() {
            odo_anomaly_count += 1;
        }
        total_actual_km += d.distance_km.max(0);
        total_overtime_minutes += d.overtime_minutes.max(0);
        total_sunday_sub_days += d.sunday_sub_day_count.max(0.0);
        total_national_holiday_days += d.holiday_day_count.max(0.0);
        total_overnight_nights += d.overnight_count.max(0.0);
        total_ac_extra_hours += d.ac_extra_hours.max(0.0);
        total_vetc_ex_vat_vnd += d.vetc_ex_vat_vnd.max(0);
        total_parking_bridge_vnd += d.parking_bridge_fee_vnd.max(0);
        total_acv_airport_vnd += d.acv_airport_fee_vnd.max(0);
    }

    let is_spot_no_quota =
        terms.rental_model.eq_ignore_ascii_case("SPOT") && terms.monthly_km_quota <= 0;
    let extra_holiday_sunday_km = if is_spot_no_quota {
        0
    } else {
        ((total_national_holiday_days + total_sunday_sub_days)
            * (terms.sunday_holiday_extra_km as f64))
            .round() as i64
    };
    let effective_km_quota = if is_spot_no_quota {
        if active_working_days > 0 {
            terms.daily_km_limit.max(0) * active_working_days
        } else {
            0
        }
    } else {
        terms.monthly_km_quota + extra_holiday_sunday_km
    };

    let adjusted_km_for_quota = ((total_actual_km as f64) - total_ac_extra_hours).max(0.0);
    let excess_km = ((adjusted_km_for_quota - (effective_km_quota as f64)).max(0.0)).round() as i64;
    let excess_km_charge_vnd = excess_km * terms.excess_km_rate_vnd;

    let fuel_basis_km = if is_spot_no_quota {
        total_actual_km
    } else {
        terms.monthly_km_quota
    };
    let fuel_consumption_liters =
        round_2((fuel_basis_km as f64 / 100.0) * terms.fuel_norm_l_per_100km);
    let fuel_charge_vnd =
        (fuel_consumption_liters * (terms.fuel_price_ex_vat_vnd as f64)).round() as i64;

    let total_overtime_hours = round_2(total_overtime_minutes as f64 / 60.0);
    let overtime_charge_vnd =
        (total_overtime_hours * (terms.overtime_hourly_rate_vnd as f64)).round() as i64;

    let sunday_sub_charge_vnd =
        (total_sunday_sub_days * (terms.sunday_sub_day_rate_vnd as f64)).round() as i64;
    let national_holiday_charge_vnd =
        (total_national_holiday_days * (terms.national_holiday_rate_vnd as f64)).round() as i64;
    let overnight_charge_vnd =
        (total_overnight_nights * (terms.overnight_rate_vnd as f64)).round() as i64;

    let subtotal_a_vnd = terms.base_monthly_fee_vnd
        + fuel_charge_vnd
        + overtime_charge_vnd
        + excess_km_charge_vnd
        + sunday_sub_charge_vnd
        + national_holiday_charge_vnd
        + overnight_charge_vnd
        + total_vetc_ex_vat_vnd;

    let vat_amount_vnd = ((subtotal_a_vnd as f64) * (terms.vat_percent / 100.0)).round() as i64;
    let subtotal_b_vnd = subtotal_a_vnd + vat_amount_vnd;

    let bridge_parking_acv_reimburse_vnd = total_parking_bridge_vnd + total_acv_airport_vnd;
    let grand_total_vnd = subtotal_b_vnd + bridge_parking_acv_reimburse_vnd;

    PaymentRequestCalculationDto {
        billing_month: billing_month.to_string(),
        billing_month_display: billing_month_display.to_string(),
        period_start_iso: period_start_iso.to_string(),
        period_end_iso: period_end_iso.to_string(),
        active_working_days,
        submitted_daily_reports_count,
        odo_anomaly_count,
        base_monthly_fee_vnd: terms.base_monthly_fee_vnd,
        monthly_km_quota: terms.monthly_km_quota,
        extra_holiday_sunday_km,
        effective_km_quota,
        total_actual_km,
        excess_km,
        excess_km_rate_vnd: terms.excess_km_rate_vnd,
        excess_km_charge_vnd,
        fuel_norm_l_per_100km: terms.fuel_norm_l_per_100km,
        fuel_consumption_liters,
        fuel_price_ex_vat_vnd: terms.fuel_price_ex_vat_vnd,
        fuel_type: terms.fuel_type.clone(),
        fuel_price_mode: if terms.fuel_price_mode.is_empty() {
            "MONTHLY_TABLE".to_string()
        } else {
            terms.fuel_price_mode.clone()
        },
        fuel_price_effective_month: if terms.fuel_price_effective_month.is_empty() {
            billing_month.to_string()
        } else {
            terms.fuel_price_effective_month.clone()
        },
        fuel_norm_effective_month: terms.fuel_norm_effective_month.clone(),
        fuel_terms_note: terms.fuel_terms_note.clone(),
        fuel_charge_vnd,
        total_overtime_minutes,
        total_overtime_hms: format_minutes_hms(total_overtime_minutes),
        total_overtime_hours,
        overtime_hourly_rate_vnd: terms.overtime_hourly_rate_vnd,
        overtime_charge_vnd,
        total_sunday_sub_days: round_2(total_sunday_sub_days),
        sunday_sub_day_rate_vnd: terms.sunday_sub_day_rate_vnd,
        sunday_sub_charge_vnd,
        total_national_holiday_days: round_2(total_national_holiday_days),
        national_holiday_rate_vnd: terms.national_holiday_rate_vnd,
        national_holiday_charge_vnd,
        total_overnight_nights: round_2(total_overnight_nights),
        overnight_rate_vnd: terms.overnight_rate_vnd,
        overnight_charge_vnd,
        total_vetc_ex_vat_vnd,
        subtotal_a_vnd,
        vat_percent: terms.vat_percent,
        vat_amount_vnd,
        subtotal_b_vnd,
        total_parking_bridge_vnd,
        total_acv_airport_vnd,
        bridge_parking_acv_reimburse_vnd,
        grand_total_vnd,
    }
}

/// Seeds the exact Yomiuri Shimbun (Mitsubishi Xpander 29E-440.32 · CCA M30-25 · Dec-2026)
/// reference contract, 25 daily activity rows (`25/11/2026..23/12/2026`), 6 multi-leg ODO entries
/// on `25/11/2026` (`19930 -> 19975`), 16-item vehicle checklist, and VETC records in live mode.
pub async fn ensure_live_billing_reference_seed(pool: &PgPool) -> Result<(), ApiError> {
    // Keep Yomiuri Shimbun reference contract assigned to D05 and paired strictly to V-29E44032 (MITSUBISHI XPANDER 29E-440.32)
    let _ = crate::db::query(
        "UPDATE contracts
         SET paired_driver_id = 'D05', paired_vehicle_id = 'V-29E44032'
         WHERE id = 'C-M30-25'
           AND (paired_driver_id = 'D01' OR COALESCE(paired_vehicle_id, '') != 'V-29E44032')",
    )
    .execute(pool)
    .await;
    let _ = crate::db::query("UPDATE driver_daily_working_reports SET driver_id = 'D05' WHERE contract_id = 'C-M30-25' AND driver_id = 'D01'")
        .execute(pool)
        .await;
    // Heal SPOT per-trip contracts that inherited the 34,500,000 monthly column default
    let _ = crate::db::query(
        "UPDATE contracts
         SET base_monthly_fee_vnd = 0, monthly_km_limit = 0
         WHERE UPPER(rental_model) = 'SPOT' AND base_monthly_fee_vnd = 34500000",
    )
    .execute(pool)
    .await;
    // Ensure standard NORI contracts (C01..C33) default to full calendar month 01..31 so end-of-month dates (24..31) appear directly in that month
    let _ = crate::db::query(
        "UPDATE contract_billing_terms
         SET cutoff_start_day = 1, cutoff_end_day = 31
         WHERE contract_id != 'C-M30-25' AND cca_no LIKE 'CCA-%' AND cutoff_start_day = 24 AND cutoff_end_day = 23",
    )
    .execute(pool)
    .await;

    let existing: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM contract_billing_terms WHERE contract_id = 'C-M30-25'",
    )
    .fetch_one(pool)
    .await
    .unwrap_or(0);
    if existing > 0 {
        return Ok(());
    }

    // 1. Ensure Customer Profile Yomiuri Shimbun, Vehicle Xpander 29E-440.32, and Contract C-M30-25 exist
    crate::db::query(
        "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, email, address, general_note, driver_notes_vi, driver_notes_ja, driver_notes_en)
         VALUES ('CP-YOMIURI', 'CORP', 'YOMIURI-HN', 'YOMIURI SHIMBUN', 'Ms. Thắng · 0903409363', '0903409363', 'hanoi@yomiuri-vn.jp', 'Tòa nhà Sun Red River, 23 Phan Chu Trinh, Hoàn Kiếm, Hà Nội', 'Kỳ chốt bảng kê ROP từ 24 tháng trước đến 23 tháng này (MST: 0109887766).', '', '', '')
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO vehicles (id, branch_id, plate_no, model_name, seats, min_license, color_vi, color_ja, color_en, current_odo_km, idle_days, last_active_date, gps_lat, gps_lng, inspection_expiry_date, routing_profile, allow_toll_highway, fuel_type, fuel_norm_l_per_100km, fuel_price_ex_vat_vnd)
         VALUES ('V-29E44032', 'BR-01', '29E-440.32', 'MITSUBISHI XPANDER', 7, 'B2', 'Bạc', 'シルバー', 'Silver', 21413, 0, '2026-12-23', 21.0235, 105.8568, '2027-09-15', 'CAR_SUV_MPV', 1, 'GASOLINE', 13.0, 20843)
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO contracts (
            id, customer_profile_id, name, rental_model, start_date, end_date,
            operating_weekdays_csv, fixed_start_time, fixed_end_time,
            fixed_schedule_vi, fixed_schedule_ja, fixed_schedule_en,
            paired_driver_id, paired_vehicle_id, km_calc_mode, daily_km_limit, monthly_km_limit, excess_km_rate_vnd,
            cca_no, cutoff_start_day, cutoff_end_day, base_monthly_fee_vnd, overtime_hourly_rate_vnd,
            weekend_start_time, weekend_end_time, sunday_holiday_extra_km,
            sunday_sub_day_rate_vnd, national_holiday_rate_vnd, overnight_rate_vnd, vat_percent, contract_note
         )
         VALUES (
            'C-M30-25', 'CP-YOMIURI', 'YOMIURI SHIMBUN — Mitsubishi Xpander 29E-440.32 (CCA: M30-25)', 'FIXED', '2025-11-10', '2027-11-09',
            'mon,tue,wed,thu,fri,sat', '08:00', '20:00',
            'Hà Nội - Hà Nội (08:00–20:00)', 'ハノイ市内専属 (08:00–20:00)', 'Hanoi - Hanoi Dedicated (08:00–20:00)',
            'D05', 'V-29E44032', 'MONTHLY_POOL', 100, 2200, 9400,
            'M30-25', 24, 23, 34500000, 94000,
            '08:00', '17:00', 100,
            1470000, 1920000, 520000, 8.0,
            'ROP chốt kỳ 24–23 hàng tháng. Định mức 2.200 km/tháng, nhiên liệu 13L/100km.'
         )
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO contract_billing_terms (
            contract_id, cca_no, cutoff_start_day, cutoff_end_day, schedule_label,
            base_monthly_fee_vnd, monthly_km_quota, sunday_holiday_extra_km,
            fuel_type, fuel_norm_l_per_100km, fuel_price_ex_vat_vnd,
            weekday_start_time, weekday_end_time, weekend_start_time, weekend_end_time,
            overtime_hourly_rate_vnd, excess_km_rate_vnd, sunday_sub_day_rate_vnd,
            national_holiday_rate_vnd, overnight_rate_vnd, vat_percent,
            vendor_address, vendor_tel_fax,
            chief_accountant_name, author_name
         ) VALUES (
            'C-M30-25', 'M30-25', 24, 23, 'Hà Nội - Hà Nội',
            34500000, 2200, 100,
            'GASOLINE', 13.0, 20843,
            '08:00', '20:00', '08:00', '17:00',
            94000, 9400, 1470000,
            1920000, 520000, 8.0,
            'Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam',
            'Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133',
            'N.P.Mai', 'N.D.Linh'
         ) ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    let checklist_json =
        serde_json::to_string(&default_all_passed_checklist_map()).unwrap_or_else(|_| "{}".into());

    // Exact 25 operating days from Sheet `Details 24-23` (`25/11/2026..23/12/2026`)
    // (date, start, end, odo_start, odo_end, acv_fee, vetc_ex_vat)
    let yomiuri_days: &[(&str, &str, &str, i64, i64, i64, i64)] = &[
        ("2026-11-25", "08:00", "20:00", 19930, 19975, 0, 0),
        ("2026-11-26", "08:00", "20:00", 19985, 20035, 0, 0),
        ("2026-11-27", "08:00", "20:00", 20038, 20065, 0, 0),
        ("2026-11-28", "08:00", "20:00", 20070, 20114, 0, 0),
        ("2026-11-30", "08:00", "20:30", 20125, 20160, 0, 0),
        ("2026-12-01", "08:00", "20:00", 20168, 20222, 0, 0),
        ("2026-12-02", "08:00", "20:30", 20228, 20291, 0, 0),
        ("2026-12-03", "07:00", "20:00", 20300, 20343, 0, 0),
        ("2026-12-04", "08:15", "19:20", 20358, 20406, 0, 0),
        ("2026-12-05", "07:00", "20:15", 20414, 20457, 0, 0),
        ("2026-12-07", "08:00", "22:45", 20472, 20520, 0, 0),
        ("2026-12-08", "08:00", "19:45", 20535, 20603, 0, 0),
        ("2026-12-09", "08:00", "20:00", 20619, 20653, 0, 0),
        ("2026-12-10", "06:30", "20:00", 20657, 20722, 0, 0),
        ("2026-12-11", "08:00", "20:05", 20730, 20843, 9000, 0),
        ("2026-12-12", "08:00", "20:00", 20843, 20843, 0, 0),
        ("2026-12-14", "08:00", "20:00", 20848, 20867, 0, 0),
        ("2026-12-15", "08:00", "20:00", 20871, 20929, 0, 0),
        ("2026-12-16", "08:00", "22:00", 20937, 21033, 17000, 0),
        ("2026-12-17", "08:00", "20:20", 21049, 21105, 0, 0),
        ("2026-12-18", "08:00", "23:26", 21121, 21151, 0, 0),
        ("2026-12-19", "08:00", "20:30", 21159, 21212, 0, 64815),
        ("2026-12-21", "07:00", "21:00", 21228, 21296, 0, 0),
        ("2026-12-22", "08:00", "20:00", 21312, 21352, 0, 0),
        ("2026-12-23", "08:00", "20:15", 21368, 21413, 0, 0),
    ];

    for (dt, ws, we, os, oe, acv, vetc) in yomiuri_days {
        let rep_id = format!("DWR-YOM-{}", dt.replace('-', ""));
        let dist = (oe - os).max(0);
        crate::db::query(
            "INSERT INTO driver_daily_working_reports (
                id, report_date, contract_id, vehicle_id, driver_id, driver_name_snapshot,
                rental_pay_mode, day_kind, work_start_time, work_end_time,
                odo_start_km, odo_end_km, distance_km,
                parking_bridge_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd,
                checklist_json, driver_signed, operator_signed, passenger_signed_name, status, note
             ) VALUES (?, ?, 'C-M30-25', 'V-29E44032', 'D05', 'Nguyễn Phong Phú', 'MONTHLY', 'WEEKDAY', ?, ?, ?, ?, ?, 0, ?, ?, ?, 1, 1, 'Yomiuri Staff', 'APPROVED', '')
             ON CONFLICT (report_date, vehicle_id) DO NOTHING",
        )
        .bind(&rep_id)
        .bind(dt)
        .bind(ws)
        .bind(we)
        .bind(os)
        .bind(oe)
        .bind(dist)
        .bind(acv)
        .bind(vetc)
        .bind(&checklist_json)
        .execute(pool)
        .await?;
    }

    // Exact 6 handwritten trip legs from `IMG_20261228_110042.jpg` (`25/11/2026`, ODO `19930 -> 19975`)
    let legs_2511: &[(i64, &str, &str, &str, &str, i64, i64)] = &[
        (1, "96 Tô Ngọc Vân (Tây Hồ)", "23 Phan Chu Trinh (Sun Red River)", "08:00", "09:00", 19930, 19943),
        (2, "23 Phan Chu Trinh", "10 Trần Nhật Duật / TNH", "09:30", "10:00", 19943, 19946),
        (3, "10 TNH", "23 Phan Chu Trinh", "10:30", "11:00", 19946, 19949),
        (4, "23 Phan Chu Trinh", "96 Tô Ngọc Vân", "11:30", "12:15", 19949, 19957),
        (5, "96 Tô Ngọc Vân", "23 Phan Chu Trinh", "15:10", "15:45", 19957, 19970),
        (6, "23 Phan Chu Trinh", "T6 Thụy Khuê / TCT", "16:30", "20:00", 19970, 19975),
    ];
    for (seq, fp, tp, st, et, os, oe) in legs_2511 {
        let leg_id = format!("LEG-YOM-20261125-{}", seq);
        crate::db::query(
            "INSERT INTO driver_trip_leg_logs (
                id, daily_report_id, leg_seq, from_place, to_place, start_time, end_time,
                odo_start_km, odo_end_km, distance_km, parking_toll_fee_vnd, passenger_signature, note
             ) VALUES (?, 'DWR-YOM-20261125', ?, ?, ?, ?, ?, ?, ?, ?, 0, 'Ms. Thắng (Đã ký)', '')
             ON CONFLICT DO NOTHING",
        )
        .bind(&leg_id)
        .bind(seq)
        .bind(fp)
        .bind(tp)
        .bind(st)
        .bind(et)
        .bind(os)
        .bind(oe)
        .bind(oe - os)
        .execute(pool)
        .await?;
    }

    // Seed VETC transactions matching 64,815 VND ex-VAT (70,000 VND inc-VAT 8%)
    crate::db::query(
        "INSERT INTO vetc_transactions (id, vehicle_id, tx_date, tx_datetime, ticket_code, plate_tag, station_name, amount_ex_vat_vnd, vat_vnd, amount_inc_vat_vnd)
         VALUES
         ('VETC-YOM-01', 'V-29E44032', '2026-12-19', '19/12/2026 08:42:15', '3061956987', '29E44032V', 'Trạm thu phí Cao tốc Pháp Vân - Cầu Giẽ (Lượt đi)', 32407, 2593, 35000),
         ('VETC-YOM-02', 'V-29E44032', '2026-12-19', '19/12/2026 17:18:40', '3062467837', '29E44032V', 'Trạm thu phí Cao tốc Cầu Giẽ - Pháp Vân (Lượt về)', 32408, 2592, 35000)
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    Ok(())
}

async fn ensure_contract_terms_hydrated(
    pool: &PgPool,
    contract_id: &str,
) -> Result<ContractBillingTermsDto, ApiError> {
    ensure_contract_terms_hydrated_for_month(pool, contract_id, "2026-12").await
}

pub async fn ensure_contract_terms_hydrated_for_month(
    pool: &PgPool,
    contract_id: &str,
    billing_month: &str,
) -> Result<ContractBillingTermsDto, ApiError> {
    let ct_row = crate::db::query(
        "SELECT ct.id, ct.customer_profile_id, ct.name, ct.rental_model, ct.operating_weekdays_csv,
                ct.fixed_start_time, ct.fixed_end_time,
                ct.km_calc_mode, ct.daily_km_limit, ct.monthly_km_limit, ct.excess_km_rate_vnd,
                ct.fixed_schedule_vi,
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
                COALESCE(v.fuel_type, (SELECT tr2.fuel_type FROM contract_billing_terms tr2 WHERE tr2.contract_id = ct.id), 'GASOLINE') AS veh_fuel_type,
                COALESCE(v.fuel_norm_l_per_100km, 0.0) AS veh_fuel_norm,
                COALESCE(dp.id, '') AS driver_id,
                COALESCE(da.full_name, '') AS driver_name
         FROM contracts ct
         JOIN customer_profiles cp ON cp.id = ct.customer_profile_id
         LEFT JOIN driver_profiles dp ON dp.id = ct.paired_driver_id
         LEFT JOIN vehicles v ON v.id = COALESCE(ct.paired_vehicle_id, dp.default_vehicle_id)
         LEFT JOIN accounts da ON da.id = dp.account_id
         WHERE ct.id = ?",
    )
    .bind(contract_id)
    .fetch_optional(pool)
    .await?
    .ok_or_else(|| ApiError::not_found("MSG-COM-E04"))?;

    let weekdays_csv: String = ct_row
        .try_get::<String, _>("operating_weekdays_csv")
        .unwrap_or_default();
    let daily_km_limit: i64 = ct_row.get::<i64, _>("daily_km_limit").max(1);
    let raw_monthly_limit: i64 = ct_row.get("monthly_km_limit");
    let km_calc_mode: String = ct_row
        .try_get::<String, _>("km_calc_mode")
        .unwrap_or_else(|_| "DAILY".to_string());
    let rental_model_str: String = ct_row.get("rental_model");
    let is_spot_contract = rental_model_str.trim().eq_ignore_ascii_case("SPOT");
    let live_monthly_quota = crate::routes::contracts::compute_contract_monthly_km_quota(
        &rental_model_str,
        &km_calc_mode,
        daily_km_limit,
        raw_monthly_limit,
        &weekdays_csv,
    );
    let live_base_monthly_fee: i64 = {
        let raw_base: i64 = ct_row.get("ct_base_monthly_fee_vnd");
        if is_spot_contract && raw_base == 34500000 {
            0
        } else {
            raw_base
        }
    };

    let live_excess_rate: i64 = {
        let r = ct_row.get::<i64, _>("excess_km_rate_vnd");
        if r > 0 { r } else { 9400 }
    };
    let fixed_start: String = ct_row.get("fixed_start_time");
    let fixed_end: String = ct_row.get("fixed_end_time");
    let live_wds = if fixed_start.trim().is_empty() {
        "08:00".to_string()
    } else {
        fixed_start.trim().to_string()
    };
    let live_wde = if fixed_end.trim().is_empty() {
        "20:00".to_string()
    } else {
        fixed_end.trim().to_string()
    };

    let sched_vi: String = ct_row.get("fixed_schedule_vi");
    let ct_cca: String = ct_row.get("ct_cca_no");
    let default_cca = if !ct_cca.trim().is_empty() {
        ct_cca.trim().to_string()
    } else if contract_id == "C-M30-25" {
        "M30-25".to_string()
    } else {
        format!("CCA-{}", contract_id)
    };
    let default_sched = if sched_vi.trim().is_empty() {
        "Hà Nội - Hà Nội".to_string()
    } else {
        sched_vi
            .split('(')
            .next()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("Hà Nội - Hà Nội")
            .to_string()
    };

    // Tier 1: Fuel Type (GASOLINE / DIESEL) + Technical Suggested Fallback Norm from Master Vehicle
    let raw_vft: String = ct_row
        .try_get::<String, _>("veh_fuel_type")
        .unwrap_or_else(|_| "GASOLINE".to_string());
    let live_veh_fuel_type = if raw_vft.trim().eq_ignore_ascii_case("DIESEL") {
        "DIESEL".to_string()
    } else {
        "GASOLINE".to_string()
    };
    let seats: i64 = ct_row.try_get::<i64, _>("vehicle_seats").unwrap_or(7);
    let fallback_norm = if seats >= 29 {
        22.0
    } else if seats >= 12 {
        14.5
    } else if seats <= 5 {
        9.5
    } else {
        13.0
    };
    let raw_vnorm: f64 = ct_row.try_get::<f64, _>("veh_fuel_norm").unwrap_or(0.0);
    let veh_suggested_norm = if raw_vnorm > 0.0 { raw_vnorm } else { fallback_norm };

    // Tier 2: Committed Contract Norm & Price Mode for `billing_month` via effective-month revisions (`contract_fuel_term_revisions`)
    let target_ym = crate::routes::contracts::normalize_year_month(Some(billing_month), "2026-12");
    let matched_rev = match crate::db::query(
        "SELECT effective_month, fuel_norm_l_per_100km, fuel_price_mode, fixed_fuel_price_ex_vat_vnd, note
         FROM contract_fuel_term_revisions
         WHERE contract_id = ? AND effective_month <= ?
         ORDER BY effective_month DESC
         LIMIT 1",
    )
    .bind(contract_id)
    .bind(&target_ym)
    .fetch_optional(pool)
    .await?
    {
        Some(r) => Some(r),
        None => {
            crate::db::query(
                "SELECT effective_month, fuel_norm_l_per_100km, fuel_price_mode, fixed_fuel_price_ex_vat_vnd, note
                 FROM contract_fuel_term_revisions
                 WHERE contract_id = ?
                 ORDER BY effective_month ASC
                 LIMIT 1",
            )
            .bind(contract_id)
            .fetch_optional(pool)
            .await?
        }
    };

    let ct_norm_val: f64 = ct_row.try_get::<f64, _>("ct_fuel_norm").unwrap_or(0.0);
    let (resolved_norm, resolved_mode, resolved_fixed_price, resolved_fuel_note, resolved_norm_ym) =
        if let Some(rv) = matched_rev {
            let rv_norm: f64 = rv.get("fuel_norm_l_per_100km");
            (
                if rv_norm > 0.0 {
                    rv_norm
                } else if ct_norm_val > 0.0 {
                    ct_norm_val
                } else {
                    veh_suggested_norm
                },
                crate::routes::contracts::normalize_fuel_price_mode(
                    rv.try_get::<String, _>("fuel_price_mode").ok().as_deref(),
                ),
                rv.get::<i64, _>("fixed_fuel_price_ex_vat_vnd").max(0),
                rv.get::<String, _>("note"),
                rv.get::<String, _>("effective_month"),
            )
        } else {
            (
                if ct_norm_val > 0.0 { ct_norm_val } else { veh_suggested_norm },
                crate::routes::contracts::normalize_fuel_price_mode(
                    ct_row
                        .try_get::<String, _>("ct_fuel_price_mode")
                        .ok()
                        .as_deref(),
                ),
                ct_row
                    .try_get::<i64, _>("ct_fixed_fuel_price")
                    .unwrap_or(0)
                    .max(0),
                ct_row
                    .try_get::<String, _>("ct_fuel_terms_note")
                    .unwrap_or_default(),
                String::new(),
            )
        };

    // Tier 3: Monthly Fuel Price Table (`monthly_fuel_prices` by `billing_month <= target_ym`) unless contract uses `CONTRACT_FIXED`
    let (resolved_fuel_price, resolved_price_ym) =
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
            let all_prices =
                crate::routes::billing_reports_views::load_monthly_fuel_prices(pool).await?;
            crate::routes::billing_reports_views::resolve_fuel_price_from_table(
                &all_prices,
                &target_ym,
                &live_veh_fuel_type,
            )
        };

    let (def_cutoff_s, def_cutoff_e) = if contract_id == "C-M30-25" {
        (24_i64, 23_i64)
    } else {
        (
            ct_row.get::<i64, _>("ct_cutoff_start_day").clamp(1, 28),
            ct_row.get::<i64, _>("ct_cutoff_end_day").clamp(1, 31),
        )
    };

    crate::db::query(
        "INSERT INTO contract_billing_terms (
            contract_id, cca_no, cutoff_start_day, cutoff_end_day, fuel_type,
            fuel_norm_l_per_100km, fuel_price_ex_vat_vnd,
            schedule_label, monthly_km_quota, excess_km_rate_vnd,
            weekday_start_time, weekday_end_time,
            vendor_address, vendor_tel_fax
         ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?,
            'Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam',
            'Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133'
         )
         ON CONFLICT (contract_id) DO NOTHING",
    )
    .bind(contract_id)
    .bind(&default_cca)
    .bind(def_cutoff_s)
    .bind(def_cutoff_e)
    .bind(&live_veh_fuel_type)
    .bind(resolved_norm)
    .bind(resolved_fuel_price)
    .bind(&default_sched)
    .bind(live_monthly_quota)
    .bind(live_excess_rate)
    .bind(&live_wds)
    .bind(&live_wde)
    .execute(pool)
    .await?;

    let tr = crate::db::query("SELECT * FROM contract_billing_terms WHERE contract_id = ?")
        .bind(contract_id)
        .fetch_one(pool)
        .await?;

    let resolved_cca = if !ct_cca.trim().is_empty() {
        ct_cca
    } else {
        tr.get("cca_no")
    };

    Ok(ContractBillingTermsDto {
        contract_id: ct_row.get("id"),
        customer_profile_id: ct_row.get("customer_profile_id"),
        contract_name: ct_row.get("name"),
        customer_name: ct_row.get("customer_name"),
        rental_model: ct_row.get("rental_model"),
        vehicle_id: ct_row.get("vehicle_id"),
        plate_no: ct_row.get("plate_no"),
        vehicle_model: ct_row.get("vehicle_model"),
        driver_id: ct_row.get("driver_id"),
        driver_name: ct_row.get("driver_name"),
        cca_no: resolved_cca,
        cutoff_start_day: if contract_id == "C-M30-25" && ct_row.get::<i64, _>("ct_cutoff_start_day") == 1 {
            tr.get("cutoff_start_day")
        } else {
            ct_row.get("ct_cutoff_start_day")
        },
        cutoff_end_day: if contract_id == "C-M30-25" && ct_row.get::<i64, _>("ct_cutoff_end_day") == 31 {
            tr.get("cutoff_end_day")
        } else {
            ct_row.get("ct_cutoff_end_day")
        },
        schedule_label: tr.get("schedule_label"),
        base_monthly_fee_vnd: live_base_monthly_fee,
        daily_km_limit,
        monthly_km_quota: live_monthly_quota,
        sunday_holiday_extra_km: ct_row.get("ct_sunday_holiday_extra_km"),
        fuel_type: live_veh_fuel_type,
        fuel_norm_l_per_100km: resolved_norm,
        fuel_price_ex_vat_vnd: resolved_fuel_price,
        fuel_price_mode: resolved_mode,
        fixed_fuel_price_ex_vat_vnd: resolved_fixed_price,
        fuel_price_effective_month: resolved_price_ym,
        fuel_norm_effective_month: resolved_norm_ym,
        fuel_terms_note: resolved_fuel_note,
        weekday_start_time: live_wds,
        weekday_end_time: live_wde,
        weekend_start_time: ct_row.get("ct_weekend_start_time"),
        weekend_end_time: ct_row.get("ct_weekend_end_time"),
        overtime_hourly_rate_vnd: ct_row.get("ct_overtime_hourly_rate_vnd"),
        excess_km_rate_vnd: live_excess_rate,
        sunday_sub_day_rate_vnd: ct_row.get("ct_sunday_sub_day_rate_vnd"),
        national_holiday_rate_vnd: ct_row.get("ct_national_holiday_rate_vnd"),
        overnight_rate_vnd: ct_row.get("ct_overnight_rate_vnd"),
        vat_percent: ct_row.get("ct_vat_percent"),
        vendor_company_en: tr.get("vendor_company_en"),
        vendor_company_vi: tr.get("vendor_company_vi"),
        vendor_address: tr.get("vendor_address"),
        vendor_tel_fax: tr.get("vendor_tel_fax"),
        chief_accountant_name: tr.get("chief_accountant_name"),
        author_name: tr.get("author_name"),
    })
}

async fn list_billing_contracts(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<SuccessEnvelope<Vec<ContractBillingTermsDto>>>, ApiError> {
    auth.require_admin()?;
    if !state.is_test_schema {
        let _ = crate::routes::billing_reports_views::ensure_live_billing_seed_once(&state.db).await;
    }
    let items = crate::routes::billing_reports_views::batch_load_all_contract_terms(&state.db).await?;
    Ok(api_ok(items))
}

async fn update_contract_billing_terms(
    State(state): State<AppState>,
    auth: AuthUser,
    Path(contract_id): Path<String>,
    Json(req): Json<UpdateContractBillingTermsReq>,
) -> Result<Json<SuccessEnvelope<ContractBillingTermsDto>>, ApiError> {
    auth.require_admin()?;
    let cur = ensure_contract_terms_hydrated(&state.db, &contract_id).await?;

    let next_cca = req.cca_no.unwrap_or(cur.cca_no).trim().to_string();
    let next_cs = req.cutoff_start_day.unwrap_or(cur.cutoff_start_day).clamp(1, 28);
    let next_ce = req.cutoff_end_day.unwrap_or(cur.cutoff_end_day).clamp(1, 31);
    let next_sched = req.schedule_label.unwrap_or(cur.schedule_label).trim().to_string();
    let next_base = req.base_monthly_fee_vnd.unwrap_or(cur.base_monthly_fee_vnd).max(0);
    let next_quota = req.monthly_km_quota.unwrap_or(cur.monthly_km_quota).max(0);
    let next_sun_km = req.sunday_holiday_extra_km.unwrap_or(cur.sunday_holiday_extra_km).max(0);
    let next_fuel_type = req
        .fuel_type
        .unwrap_or(cur.fuel_type)
        .trim()
        .to_uppercase();
    let next_norm = req.fuel_norm_l_per_100km.unwrap_or(cur.fuel_norm_l_per_100km).max(0.0);
    let next_fprice = req.fuel_price_ex_vat_vnd.unwrap_or(cur.fuel_price_ex_vat_vnd).max(0);
    let next_wds = req.weekday_start_time.unwrap_or(cur.weekday_start_time).trim().to_string();
    let next_wde = req.weekday_end_time.unwrap_or(cur.weekday_end_time).trim().to_string();
    let next_wes = req.weekend_start_time.unwrap_or(cur.weekend_start_time).trim().to_string();
    let next_wee = req.weekend_end_time.unwrap_or(cur.weekend_end_time).trim().to_string();
    let next_ot_rate = req.overtime_hourly_rate_vnd.unwrap_or(cur.overtime_hourly_rate_vnd).max(0);
    let next_ex_rate = req.excess_km_rate_vnd.unwrap_or(cur.excess_km_rate_vnd).max(0);
    let next_sun_rate = req.sunday_sub_day_rate_vnd.unwrap_or(cur.sunday_sub_day_rate_vnd).max(0);
    let next_nat_rate = req.national_holiday_rate_vnd.unwrap_or(cur.national_holiday_rate_vnd).max(0);
    let next_ovn_rate = req.overnight_rate_vnd.unwrap_or(cur.overnight_rate_vnd).max(0);
    let next_vat = req.vat_percent.unwrap_or(cur.vat_percent).clamp(0.0, 25.0);
    let next_v_en = req.vendor_company_en.unwrap_or(cur.vendor_company_en).trim().to_string();
    let next_v_vi = req.vendor_company_vi.unwrap_or(cur.vendor_company_vi).trim().to_string();
    let next_v_addr = req.vendor_address.unwrap_or(cur.vendor_address).trim().to_string();
    let next_v_tel = req.vendor_tel_fax.unwrap_or(cur.vendor_tel_fax).trim().to_string();
    let next_ca = req.chief_accountant_name.unwrap_or(cur.chief_accountant_name).trim().to_string();
    let next_au = req.author_name.unwrap_or(cur.author_name).trim().to_string();

    crate::db::query(
        "UPDATE contract_billing_terms
         SET cca_no = ?, cutoff_start_day = ?, cutoff_end_day = ?, schedule_label = ?,
             base_monthly_fee_vnd = ?, monthly_km_quota = ?, sunday_holiday_extra_km = ?,
             fuel_type = ?, fuel_norm_l_per_100km = ?, fuel_price_ex_vat_vnd = ?,
             weekday_start_time = ?, weekday_end_time = ?, weekend_start_time = ?, weekend_end_time = ?,
             overtime_hourly_rate_vnd = ?, excess_km_rate_vnd = ?, sunday_sub_day_rate_vnd = ?,
             national_holiday_rate_vnd = ?, overnight_rate_vnd = ?, vat_percent = ?,
             vendor_company_en = ?, vendor_company_vi = ?, vendor_address = ?, vendor_tel_fax = ?,
             chief_accountant_name = ?, author_name = ?,
             updated_at = TO_CHAR(CLOCK_TIMESTAMP() AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI:SS')
         WHERE contract_id = ?",
    )
    .bind(&next_cca)
    .bind(next_cs)
    .bind(next_ce)
    .bind(&next_sched)
    .bind(next_base)
    .bind(next_quota)
    .bind(next_sun_km)
    .bind(if next_fuel_type == "DIESEL" { "DIESEL" } else { "GASOLINE" })
    .bind(next_norm)
    .bind(next_fprice)
    .bind(&next_wds)
    .bind(&next_wde)
    .bind(&next_wes)
    .bind(&next_wee)
    .bind(next_ot_rate)
    .bind(next_ex_rate)
    .bind(next_sun_rate)
    .bind(next_nat_rate)
    .bind(next_ovn_rate)
    .bind(next_vat)
    .bind(&next_v_en)
    .bind(&next_v_vi)
    .bind(&next_v_addr)
    .bind(&next_v_tel)
    .bind(&next_ca)
    .bind(&next_au)
    .bind(&contract_id)
    .execute(&state.db)
    .await?;

    // Sync contract fields (including committed Norm) back to Master Contract (`contracts`) & revision history
    crate::db::query(
        "UPDATE contracts
         SET cca_no = ?, cutoff_start_day = ?, cutoff_end_day = ?,
             base_monthly_fee_vnd = ?, monthly_km_limit = ?, km_calc_mode = 'MONTHLY_POOL',
             fixed_start_time = ?, fixed_end_time = ?, weekend_start_time = ?, weekend_end_time = ?,
             overtime_hourly_rate_vnd = ?, excess_km_rate_vnd = ?,
             sunday_holiday_extra_km = ?, sunday_sub_day_rate_vnd = ?,
             national_holiday_rate_vnd = ?, overnight_rate_vnd = ?, vat_percent = ?,
             fuel_norm_l_per_100km = ?
         WHERE id = ?",
    )
    .bind(&next_cca)
    .bind(next_cs)
    .bind(next_ce)
    .bind(next_base)
    .bind(next_quota)
    .bind(&next_wds)
    .bind(&next_wde)
    .bind(&next_wes)
    .bind(&next_wee)
    .bind(next_ot_rate)
    .bind(next_ex_rate)
    .bind(next_sun_km)
    .bind(next_sun_rate)
    .bind(next_nat_rate)
    .bind(next_ovn_rate)
    .bind(next_vat)
    .bind(next_norm)
    .bind(&contract_id)
    .execute(&state.db)
    .await?;

    let today_iso = state.active_today_iso().await;
    let eff_ym = crate::routes::contracts::normalize_year_month(None, &today_iso);
    let _ = crate::routes::contracts::upsert_contract_fuel_revision(
        &state.db,
        &contract_id,
        &eff_ym,
        next_norm,
        &cur.fuel_price_mode,
        cur.fixed_fuel_price_ex_vat_vnd,
        &cur.fuel_terms_note,
    )
    .await;

    // Only sync physical fuel_type (`GASOLINE` / `DIESEL`) on Master Vehicle if explicitly changed
    if !cur.vehicle_id.is_empty() {
        let _ = crate::db::query("UPDATE vehicles SET fuel_type = ? WHERE id = ?")
            .bind(if next_fuel_type == "DIESEL" { "DIESEL" } else { "GASOLINE" })
            .bind(&cur.vehicle_id)
            .execute(&state.db)
            .await;
    }

    let updated = ensure_contract_terms_hydrated(&state.db, &contract_id).await?;
    Ok(api_ok_msg("MSG-COM-S01", updated))
}

fn parse_checklist_json(raw: &str) -> HashMap<String, bool> {
    if let Ok(parsed) = serde_json::from_str::<HashMap<String, bool>>(raw) {
        if !parsed.is_empty() {
            let mut full = default_all_passed_checklist_map();
            for (k, v) in parsed {
                if full.contains_key(&k) {
                    full.insert(k, v);
                }
            }
            return full;
        }
    }
    default_all_passed_checklist_map()
}

fn weekday_short_label(wd: Weekday) -> &'static str {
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

pub async fn build_statement_bundle(
    pool: &PgPool,
    contract_id: &str,
    billing_month: &str,
) -> Result<BillingStatementBundleDto, ApiError> {
    let terms =
        ensure_contract_terms_hydrated_for_month(pool, contract_id, billing_month).await?;
    build_statement_bundle_with_terms(pool, terms, billing_month).await
}

pub async fn build_statement_bundle_with_terms(
    pool: &PgPool,
    mut terms: ContractBillingTermsDto,
    billing_month: &str,
) -> Result<BillingStatementBundleDto, ApiError> {
    let contract_id = terms.contract_id.clone();
    let (p_start, p_end, month_disp) = resolve_billing_period(
        billing_month,
        terms.cutoff_start_day,
        terms.cutoff_end_day,
    );
    let p_start_iso = p_start.format("%Y-%m-%d").to_string();
    let p_end_iso = p_end.format("%Y-%m-%d").to_string();
    let veh_id_snapshot = terms.vehicle_id.clone();

    let (weekdays_csv_opt, report_rows, contract_bookings, moff_rows, all_period_vetc_rows) = tokio::try_join!(
        crate::db::query_scalar::<_, String>(
            "SELECT COALESCE(operating_weekdays_csv, '') FROM contracts WHERE id = ?",
        )
        .bind(&contract_id)
        .fetch_optional(pool),
        async {
            if !veh_id_snapshot.is_empty() {
                crate::db::query(
                    "SELECT r.*, COALESCE(v.plate_no, '') AS veh_plate_no, COALESCE(v.model_name, '') AS veh_model_name
                     FROM driver_daily_working_reports r
                     LEFT JOIN vehicles v ON v.id = r.vehicle_id
                     WHERE (
                         r.contract_id = ?
                         OR (
                             r.contract_id IS NULL
                             AND r.vehicle_id = ?
                             AND NOT EXISTS (
                                 SELECT 1 FROM monthly_off_schedules mo
                                 WHERE mo.contract_id = ? AND mo.off_date = r.report_date
                             )
                         )
                     )
                       AND r.report_date >= ? AND r.report_date <= ?
                     ORDER BY r.report_date ASC, CASE WHEN r.contract_id = ? THEN 0 ELSE 1 END ASC",
                )
                .bind(&contract_id)
                .bind(&veh_id_snapshot)
                .bind(&contract_id)
                .bind(&p_start_iso)
                .bind(&p_end_iso)
                .bind(&contract_id)
                .fetch_all(pool)
                .await
            } else {
                crate::db::query(
                    "SELECT r.*, COALESCE(v.plate_no, '') AS veh_plate_no, COALESCE(v.model_name, '') AS veh_model_name
                     FROM driver_daily_working_reports r
                     LEFT JOIN vehicles v ON v.id = r.vehicle_id
                     WHERE r.contract_id = ?
                       AND r.report_date >= ? AND r.report_date <= ?
                     ORDER BY r.report_date ASC",
                )
                .bind(&contract_id)
                .bind(&p_start_iso)
                .bind(&p_end_iso)
                .fetch_all(pool)
                .await
            }
        },
        crate::db::query(
            "SELECT b.id, b.start_date, b.start_time, b.end_time, b.route_vi, b.passenger_name,
                    b.gps_service_km, b.driver_id, COALESCE(b.vehicle_id, '') AS vehicle_id,
                    COALESCE(b.is_substitute_bu, 0) AS is_substitute_bu,
                    COALESCE(v.plate_no, '') AS veh_plate_no,
                    COALESCE(v.model_name, '') AS veh_model_name,
                    COALESCE(b.cash_amount_vnd, 0) AS cash_amount_vnd,
                    COALESCE(b.actual_pickup_time, '') AS actual_pickup_time,
                    COALESCE(b.actual_dropoff_time, '') AS actual_dropoff_time,
                    COALESCE(b.actual_pickup_location, '') AS actual_pickup_location,
                    COALESCE(b.actual_dropoff_location, '') AS actual_dropoff_location,
                    COALESCE(b.odo_start_km, 0) AS odo_start_km,
                    COALESCE(b.odo_end_km, 0) AS odo_end_km,
                    COALESCE(b.parking_toll_fee_vnd, 0) AS parking_toll_fee_vnd,
                    COALESCE(b.acv_airport_fee_vnd, 0) AS acv_airport_fee_vnd,
                    COALESCE(b.vetc_ex_vat_vnd, 0) AS vetc_ex_vat_vnd,
                    COALESCE(b.requester_account_id, '') AS req_acc_id,
                    COALESCE(a.full_name, '') AS req_acc_name,
                    COALESCE(da.full_name, '') AS driver_name,
                    COALESCE(ms.adjusted_km, ms.gps_km, 0.0) AS settled_km
             FROM bookings b
             LEFT JOIN vehicles v ON v.id = b.vehicle_id
             LEFT JOIN accounts a ON a.id = b.requester_account_id
             LEFT JOIN driver_profiles dp ON dp.id = b.driver_id
             LEFT JOIN accounts da ON da.id = dp.account_id
             LEFT JOIN daily_mileage_settlements ms ON ms.service_date = b.start_date AND ms.vehicle_id = b.vehicle_id
             WHERE b.contract_id = ?
               AND b.start_date >= ? AND b.start_date <= ?
               AND b.status NOT IN ('CANCELLED', 'REJECTED', 'DRAFT', 'PENDING_CORP')
               AND (b.trip_step IN ('PICKUP', 'ONBOARD', 'DONE') OR COALESCE(b.odo_end_km, 0) > 0 OR b.gps_service_km > 0 OR COALESCE(ms.adjusted_km, ms.gps_km, 0.0) > 0)
             ORDER BY b.start_date ASC, b.start_time ASC, b.id ASC",
        )
        .bind(&contract_id)
        .bind(&p_start_iso)
        .bind(&p_end_iso)
        .fetch_all(pool),
        crate::db::query_scalar::<_, String>(
            "SELECT off_date FROM monthly_off_schedules
             WHERE contract_id = ? AND off_date >= ? AND off_date <= ?",
        )
        .bind(&contract_id)
        .bind(&p_start_iso)
        .bind(&p_end_iso)
        .fetch_all(pool),
        crate::db::query(
            "SELECT * FROM vetc_transactions
             WHERE tx_date >= ? AND tx_date <= ?
             ORDER BY tx_date ASC, id ASC",
        )
        .bind(&p_start_iso)
        .bind(&p_end_iso)
        .fetch_all(pool),
    )?;
    let moff_dates: std::collections::HashSet<String> = moff_rows.into_iter().collect();

    let weekdays_csv = weekdays_csv_opt.unwrap_or_default();
    let contract_includes_sunday = weekdays_csv.to_lowercase().contains("sun");

    if terms.rental_model.eq_ignore_ascii_case("SPOT") && terms.base_monthly_fee_vnd == 0 {
        let spot_trip_amount: i64 = contract_bookings
            .iter()
            .map(|b| b.get::<i64, _>("cash_amount_vnd").max(0))
            .sum();
        if spot_trip_amount > 0 {
            terms.base_monthly_fee_vnd = spot_trip_amount;
        }
    }

    let mut bookings_by_date: HashMap<String, Vec<sqlx::postgres::PgRow>> = HashMap::new();
    for bk in contract_bookings {
        let sd: String = bk.get("start_date");
        bookings_by_date.entry(sd).or_default().push(bk);
    }

    let report_ids: Vec<String> = report_rows
        .iter()
        .map(|r| r.get::<String, _>("id"))
        .collect();

    let mut legs_by_report: HashMap<String, Vec<TripLegLogDto>> = HashMap::new();
    if !report_ids.is_empty() {
        let all_legs = sqlx::query(
            "SELECT l.* FROM driver_trip_leg_logs l
             WHERE l.daily_report_id = ANY($1)
             ORDER BY l.leg_seq ASC",
        )
        .bind(&report_ids)
        .fetch_all(pool)
        .await?;

        for lr in all_legs {
            let rid: String = lr.get("daily_report_id");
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
                sub_account_id: None,
                sub_account_name: None,
            });
        }
    }

    let mut reports_by_date: HashMap<String, sqlx::postgres::PgRow> = HashMap::new();
    for r in report_rows {
        let dt: String = r.get("report_date");
        reports_by_date.entry(dt).or_insert(r);
    }

    let mut activity_days: Vec<DailyActivityRowDto> = Vec::new();
    let mut cur_d = p_start;
    while cur_d <= p_end {
        let d_iso = cur_d.format("%Y-%m-%d").to_string();
        let d_dmy = format!("{}/{}/{}", cur_d.day(), cur_d.month(), cur_d.year());
        let wd = cur_d.weekday();
        let is_sun = wd == Weekday::Sun;

        if let Some(r) = reports_by_date.get(&d_iso) {
            let rid: String = r.get("id");
            let ws: String = r.get("work_start_time");
            let we: String = r.get("work_end_time");
            let raw_day_kind: String = r.get("day_kind");
            let effective_day_kind = if is_sun && raw_day_kind == "WEEKDAY" {
                "SUNDAY".to_string()
            } else {
                raw_day_kind.clone()
            };
            let ot_min = compute_daily_overtime_minutes(
                &ws,
                &we,
                &effective_day_kind,
                &terms.weekday_start_time,
                &terms.weekday_end_time,
                &terms.weekend_start_time,
                &terms.weekend_end_time,
            );
            let odo_s: i64 = r.get("odo_start_km");
            let odo_e: i64 = r.get("odo_end_km");
            let raw_dist: i64 = r.get("distance_km");
            let rep_legs = legs_by_report.remove(&rid).unwrap_or_default();
            let dist = if !rep_legs.is_empty() {
                rep_legs
                    .iter()
                    .map(|l| {
                        if l.odo_start_km > 0 && l.odo_end_km >= l.odo_start_km {
                            l.odo_end_km - l.odo_start_km
                        } else {
                            l.distance_km.max(0)
                        }
                    })
                    .sum::<i64>()
            } else if raw_dist > 0 {
                raw_dist
            } else if odo_s > 0 && odo_e >= odo_s {
                odo_e - odo_s
            } else {
                0
            };
            let chk = parse_checklist_json(&r.get::<String, _>("checklist_json"));
            let passed_cnt = chk.values().filter(|v| **v).count();
            let snap_drv: String = r.get("driver_name_snapshot");
            let eff_drv_id = r
                .get::<Option<String>, _>("driver_id")
                .filter(|s| !s.trim().is_empty())
                .unwrap_or_else(|| terms.driver_id.clone());
            let eff_drv_name = if snap_drv.trim().is_empty() {
                terms.driver_name.clone()
            } else {
                snap_drv
            };
            let rep_vid: String = r.get("vehicle_id");
            let rep_plate: String = r.try_get("veh_plate_no").unwrap_or_default();
            let rep_vmodel: String = r.try_get("veh_model_name").unwrap_or_default();
            let eff_vid = if rep_vid.trim().is_empty() {
                terms.vehicle_id.clone()
            } else {
                rep_vid
            };
            let eff_plate = if rep_plate.trim().is_empty() {
                terms.plate_no.clone()
            } else {
                rep_plate
            };
            let eff_vmodel = if rep_vmodel.trim().is_empty() {
                terms.vehicle_model.clone()
            } else {
                rep_vmodel
            };
            let is_sub_veh = !eff_vid.is_empty()
                && !terms.vehicle_id.is_empty()
                && eff_vid != terms.vehicle_id;
            let is_sub_drv = !eff_drv_id.is_empty()
                && !terms.driver_id.is_empty()
                && eff_drv_id != terms.driver_id;
            let raw_note: String = r.get("note");
            let eff_note = decorate_bu_swap_note(&raw_note, is_sub_veh, is_sub_drv, &eff_plate, &eff_drv_name);

            activity_days.push(DailyActivityRowDto {
                report_id: Some(rid.clone()),
                date_iso: d_iso,
                date_dmy: d_dmy,
                weekday_short: weekday_short_label(wd).to_string(),
                is_sunday_calendar: is_sun,
                day_kind: effective_day_kind,
                rental_pay_mode: r.get("rental_pay_mode"),
                driver_id: eff_drv_id,
                driver_name: eff_drv_name,
                vehicle_id: eff_vid,
                plate_no: eff_plate,
                vehicle_model: eff_vmodel,
                is_substitute_vehicle: is_sub_veh,
                is_substitute_driver: is_sub_drv,
                work_start_time: ws,
                work_end_time: we,
                overtime_minutes: ot_min,
                overtime_hms: format_minutes_hms(ot_min),
                overtime_hours_decimal: round_2(ot_min as f64 / 60.0),
                odo_start_km: odo_s,
                odo_end_km: odo_e,
                distance_km: dist,
                next_day_deadhead_gap_km: None,
                odo_gap_warning: None,
                parking_bridge_fee_vnd: r.get("parking_bridge_fee_vnd"),
                acv_airport_fee_vnd: r.get("acv_airport_fee_vnd"),
                vetc_ex_vat_vnd: r.get("vetc_ex_vat_vnd"),
                overnight_count: r.get("overnight_count"),
                ac_extra_hours: r.get("ac_extra_hours"),
                holiday_day_count: r.get("holiday_day_count"),
                sunday_sub_day_count: r.get("sunday_sub_day_count"),
                refuel_odo_km: r.get("refuel_odo_km"),
                refuel_station: r.get("refuel_station"),
                fuel_gasoline_liters: r.get("fuel_gasoline_liters"),
                fuel_diesel_liters: r.get("fuel_diesel_liters"),
                checklist: chk,
                checklist_passed_count: passed_cnt,
                driver_signed: r.get::<i64, _>("driver_signed") != 0,
                operator_signed: r.get::<i64, _>("operator_signed") != 0,
                passenger_signed_name: r.get("passenger_signed_name"),
                status: r.get("status"),
                note: eff_note,
                legs: rep_legs,
            });
        } else if let Some(day_bks) = bookings_by_date.remove(&d_iso) {
            let mut legs: Vec<TripLegLogDto> = Vec::with_capacity(day_bks.len());
            let mut earliest_ws = String::new();
            let mut latest_we = String::new();
            let mut day_dist = 0_i64;
            let mut first_os = 0_i64;
            let mut park_sum = 0_i64;
            let mut acv_sum = 0_i64;
            let mut vetc_sum = 0_i64;
            let mut drv_id = terms.driver_id.clone();
            let mut drv_name = terms.driver_name.clone();
            let mut veh_id = terms.vehicle_id.clone();
            let mut veh_plate = terms.plate_no.clone();
            let mut veh_model = terms.vehicle_model.clone();
            let mut has_bu_flag = false;
            let mut pax_first = String::new();

            for (idx, b) in day_bks.iter().enumerate() {
                let ap_t: String = b.get("actual_pickup_time");
                let ad_t: String = b.get("actual_dropoff_time");
                let eff_st = if !ap_t.trim().is_empty() { ap_t } else { b.get("start_time") };
                let eff_et = if !ad_t.trim().is_empty() { ad_t } else { b.get("end_time") };
                if earliest_ws.is_empty() || eff_st < earliest_ws {
                    earliest_ws = eff_st.clone();
                }
                if latest_we.is_empty() || eff_et > latest_we {
                    latest_we = eff_et.clone();
                }
                let os: i64 = b.get("odo_start_km");
                let oe: i64 = b.get("odo_end_km");
                let gps_km = b.get::<f64, _>("gps_service_km").round() as i64;
                let settled_km = b.get::<f64, _>("settled_km").round() as i64;
                let leg_km = if oe >= os && oe > 0 {
                    oe - os
                } else if gps_km > 0 {
                    gps_km
                } else if idx == 0 && settled_km > 0 {
                    settled_km
                } else {
                    0
                };
                if idx == 0 && os > 0 {
                    first_os = os;
                }
                day_dist += leg_km;
                let pk: i64 = b.get("parking_toll_fee_vnd");
                let acv: i64 = b.get("acv_airport_fee_vnd");
                let vt: i64 = b.get("vetc_ex_vat_vnd");
                park_sum += pk.max(0);
                acv_sum += acv.max(0);
                vetc_sum += vt.max(0);

                if let Some(bd) = b.get::<Option<String>, _>("driver_id") {
                    if !bd.is_empty() {
                        drv_id = bd;
                    }
                }
                let b_drv_name: String = b.get("driver_name");
                if !b_drv_name.trim().is_empty() {
                    drv_name = b_drv_name;
                }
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
                if b.try_get::<i64, _>("is_substitute_bu").unwrap_or(0) != 0 {
                    has_bu_flag = true;
                }
                let pax: String = b.get("passenger_name");
                if pax_first.is_empty() {
                    pax_first = pax.clone();
                }
                let r_vi: String = b.get("route_vi");
                let stops: Vec<&str> = r_vi
                    .split('→')
                    .flat_map(|s| s.split("->"))
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .collect();
                let p_loc: String = b.get("actual_pickup_location");
                let d_loc: String = b.get("actual_dropoff_location");
                let req_id: String = b.get("req_acc_id");
                let req_name: String = b.get("req_acc_name");

                legs.push(TripLegLogDto {
                    id: format!("BKLEG-{}", b.get::<String, _>("id")),
                    leg_seq: (idx + 1) as i64,
                    booking_id: Some(b.get("id")),
                    from_place: if !p_loc.trim().is_empty() {
                        p_loc
                    } else {
                        stops.first().copied().unwrap_or("Điểm đón").to_string()
                    },
                    to_place: if !d_loc.trim().is_empty() {
                        d_loc
                    } else {
                        stops.last().copied().unwrap_or("Điểm trả").to_string()
                    },
                    start_time: eff_st,
                    end_time: eff_et,
                    odo_start_km: os,
                    odo_end_km: if os > 0 { os + leg_km } else { 0 },
                    distance_km: leg_km,
                    parking_toll_fee_vnd: pk,
                    acv_airport_fee_vnd: acv,
                    vetc_ex_vat_vnd: vt,
                    passenger_signature: pax,
                    note: String::new(),
                    sub_account_id: if req_id.is_empty() { None } else { Some(req_id) },
                    sub_account_name: if req_name.is_empty() { None } else { Some(req_name) },
                });
            }

            let effective_day_kind = if is_sun { "SUNDAY".to_string() } else { "WEEKDAY".to_string() };
            let ot_min = compute_daily_overtime_minutes(
                &earliest_ws,
                &latest_we,
                &effective_day_kind,
                &terms.weekday_start_time,
                &terms.weekday_end_time,
                &terms.weekend_start_time,
                &terms.weekend_end_time,
            );
            let chk = default_all_passed_checklist_map();
            let passed_cnt = chk.len();
            let is_sub_veh = has_bu_flag
                || (!veh_id.is_empty()
                    && !terms.vehicle_id.is_empty()
                    && veh_id != terms.vehicle_id);
            let is_sub_drv = !drv_id.is_empty()
                && !terms.driver_id.is_empty()
                && drv_id != terms.driver_id;
            let bk_note = decorate_bu_swap_note("", is_sub_veh, is_sub_drv, &veh_plate, &drv_name);

            activity_days.push(DailyActivityRowDto {
                report_id: None,
                date_iso: d_iso,
                date_dmy: d_dmy,
                weekday_short: weekday_short_label(wd).to_string(),
                is_sunday_calendar: is_sun,
                day_kind: effective_day_kind,
                rental_pay_mode: if terms.rental_model.eq_ignore_ascii_case("SPOT") {
                    "SPOT".to_string()
                } else {
                    "MONTHLY".to_string()
                },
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
                odo_start_km: first_os,
                odo_end_km: if first_os > 0 { first_os + day_dist } else { 0 },
                distance_km: day_dist,
                next_day_deadhead_gap_km: None,
                odo_gap_warning: None,
                parking_bridge_fee_vnd: park_sum,
                acv_airport_fee_vnd: acv_sum,
                vetc_ex_vat_vnd: vetc_sum,
                overnight_count: 0.0,
                ac_extra_hours: 0.0,
                holiday_day_count: 0.0,
                sunday_sub_day_count: if is_sun && !contract_includes_sunday { 1.0 } else { 0.0 },
                refuel_odo_km: 0,
                refuel_station: String::new(),
                fuel_gasoline_liters: 0.0,
                fuel_diesel_liters: 0.0,
                checklist: chk,
                checklist_passed_count: passed_cnt,
                driver_signed: true,
                operator_signed: false,
                passenger_signed_name: pax_first,
                status: "SYNCED_BOOKING".to_string(),
                note: bk_note,
                legs,
            });
        } else {
            let chk = default_all_passed_checklist_map();
            let passed_cnt = chk.len();
            activity_days.push(DailyActivityRowDto {
                report_id: None,
                date_iso: d_iso,
                date_dmy: d_dmy,
                weekday_short: weekday_short_label(wd).to_string(),
                is_sunday_calendar: is_sun,
                day_kind: if is_sun { "SUNDAY".to_string() } else { "OFF".to_string() },
                rental_pay_mode: "MONTHLY".to_string(),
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
                overtime_hms: "0:00:00".to_string(),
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
                status: "EMPTY".to_string(),
                note: String::new(),
                legs: Vec::new(),
            });
        }

        cur_d += Duration::days(1);
    }

    // Compute Overnight / Next-Active-Day Deadhead ODO Gap strictly per physical vehicle (`vehicle_id`),
    // preventing false ODO rollback warnings across 1-day BU substitute vehicle swaps!
    recompute_deadhead_gaps_by_vehicle(&mut activity_days);

    let sub_day_vehicles: std::collections::HashSet<(String, String)> = activity_days
        .iter()
        .filter(|d| {
            (!d.work_start_time.is_empty() || d.distance_km > 0)
                && !d.vehicle_id.is_empty()
                && d.vehicle_id != veh_id_snapshot
        })
        .map(|d| (d.date_iso.clone(), d.vehicle_id.clone()))
        .collect();

    let vetc_transactions: Vec<VetcTransactionDto> = all_period_vetc_rows
        .into_iter()
        .filter(|vr| {
            let vid: String = vr.get("vehicle_id");
            let dt: String = vr.get("tx_date");
            if !veh_id_snapshot.is_empty() && vid == veh_id_snapshot && !moff_dates.contains(&dt) {
                true
            } else {
                sub_day_vehicles.contains(&(dt, vid))
            }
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

    Ok(BillingStatementBundleDto {
        view_mode: "customer".to_string(),
        selected_customer_id: if terms.customer_profile_id.is_empty() {
            None
        } else {
            Some(terms.customer_profile_id.clone())
        },
        selected_sub_account_id: None,
        selected_sub_account_name: None,
        selected_driver_id: None,
        customer_grand_total_vnd: calculation.grand_total_vnd,
        customer_contract_summaries: Vec::new(),
        sub_account_summaries: Vec::new(),
        contract_rop_terms: Some(terms.clone()),
        contract_rop_calculation: Some(calculation.clone()),
        terms,
        bank_accounts: default_bank_accounts(),
        calculation,
        activity_days,
        vetc_transactions,
    })
}

async fn get_billing_statement(
    State(state): State<AppState>,
    auth: AuthUser,
    Query(q): Query<StatementQuery>,
) -> Result<Json<SuccessEnvelope<BillingStatementBundleDto>>, ApiError> {
    auth.require_admin()?;
    if !state.is_test_schema {
        let _ = crate::routes::billing_reports_views::ensure_live_billing_seed_once(&state.db).await;
    }
    let bundle = crate::routes::billing_reports_views::build_flexible_statement_bundle(&state.db, &q).await?;
    Ok(api_ok(bundle))
}
