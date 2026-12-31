use chrono::{Datelike, Duration, NaiveDate, Weekday};
use serde_json::{json, Value};
use sqlx::{PgPool, Row};

use crate::{
    error::ApiError,
    routes::billing_reports::default_all_passed_checklist_map,
    state::{AppState, WsEvent},
};

pub use crate::state::{
    is_clean_operational_seed_active, CLEAN_OPERATIONAL_SEED_KEY, CLEAN_OPERATIONAL_SEED_VAL,
};

fn prev_weekday_on_or_before(mut d: NaiveDate) -> NaiveDate {
    while matches!(d.weekday(), Weekday::Sat | Weekday::Sun) {
        d -= Duration::days(1);
    }
    d
}

fn next_weekday_on_or_after(mut d: NaiveDate) -> NaiveDate {
    while matches!(d.weekday(), Weekday::Sat | Weekday::Sun) {
        d += Duration::days(1);
    }
    d
}

/// Resets ONLY operational/transactional tables while keeping all Master tables
/// (`branches`, `customer_profiles`, `accounts`, `corporate_member_requests`, `vehicles`,
/// `driver_profiles`, `system_configs`, `monthly_fuel_prices`, `app_versions`, `smtp_settings`, `refresh_tokens`)
/// 100% intact, then seeds a clean, logically consistent operational dataset:
/// - 8 standardized contracts (`C01..C07`, `C-M30-25`) with exact `Km contract` (`monthly_km_limit` & `contract_billing_terms.monthly_km_quota`)
/// - Completed (`DONE`) historical trips + `driver_daily_working_reports` + `driver_trip_leg_logs` + `vetc_transactions` + `daily_mileage_settlements`
/// - Explicit 1-day BU Substitute Vehicle (`V08` `29K-034.07`) + Relief Driver (`D08` `Lê Thành Long`) swap on `C01` with coherent ODO chains on both cars
/// - Active/dispatched trips for `today_iso` (`DONE`, `ONBOARD`, `PICKUP`, `WAITING`, `PENDING_CORP`, `NEED_SUB`, `DRAFT`)
/// - Rolling 2-month `FIXED` schedules + 1:1 `customer_calendar_schedules` + consolidated 3-party chat rooms
pub async fn reset_operational_keep_masters_and_seed(
    state: &AppState,
    today_iso: &str,
) -> Result<Value, ApiError> {
    let pool = &state.db;
    let today = NaiveDate::parse_from_str(today_iso, "%Y-%m-%d")
        .unwrap_or_else(|_| NaiveDate::from_ymd_opt(2026, 12, 29).expect("valid fallback date"));
    let today_str = today.format("%Y-%m-%d").to_string();

    // 0. Ensure baseline master records exist if called on an empty DB
    crate::seed::seed_demo_data_if_empty(pool).await?;

    // Ensure Yomiuri Shimbun (`CP-YOMIURI`) & Xpander (`V-29E44032`) exist in Master tables (non-destructive)
    crate::db::query(
        "INSERT INTO customer_profiles (
            id, profile_type, code, name, contact_info, phone, email, address,
            general_note, driver_notes_vi, driver_notes_ja, driver_notes_en
         ) VALUES (
            'CP-YOMIURI', 'CORP', 'YOMIURI-HN', 'YOMIURI SHIMBUN',
            'Ms. Thắng · 0903409363', '0903409363', 'hanoi@yomiuri-vn.jp',
            'Tòa nhà Sun Red River, 23 Phan Chu Trinh, Hoàn Kiếm, Hà Nội',
            'Kỳ chốt bảng kê ROP từ 24 tháng trước đến 23 tháng này (MST: 0109887766).',
            'Đón đúng giờ tại 96 Tô Ngọc Vân, ưu tiên lộ trình Phan Chu Trinh.',
            '96トーゴックバン定刻迎車、ファンチュチン経由優先。',
            'Punctual pickup at 96 To Ngoc Van, prefer Phan Chu Trinh route.'
         ) ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO vehicles (
            id, branch_id, plate_no, model_name, seats, min_license,
            color_vi, color_ja, color_en, current_odo_km, idle_days, last_active_date,
            gps_lat, gps_lng, inspection_expiry_date, routing_profile, allow_toll_highway,
            fuel_type, fuel_norm_l_per_100km, fuel_price_ex_vat_vnd
         ) VALUES (
            'V-29E44032', 'BR-01', '29E-440.32', 'MITSUBISHI XPANDER', 7, 'B2',
            'Bạc', 'シルバー', 'Silver', 21413, 0, '2026-12-23',
            21.0235, 105.8568, '2027-09-15', 'CAR_SUV_MPV', 1,
            'GASOLINE', 13.0, 20843
         ) ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    // Ensure Monthly Fuel Prices table (`2026-11`, `2026-12`, `2027-01`) exists
    crate::db::query(
        "INSERT INTO monthly_fuel_prices (
            billing_month, gasoline_price_ex_vat_vnd, diesel_price_ex_vat_vnd,
            retail_gasoline_inc_vat_vnd, retail_diesel_inc_vat_vnd, vat_percent, note
         ) VALUES
         ('2026-11', 20657, 17731, 22310, 19150, 8.0, 'Kỳ chốt nhiên liệu tháng 11/2026 (Petrolimex Vùng 1 ex-VAT 8%)'),
         ('2026-12', 20843, 17850, 22510, 19278, 8.0, 'Kỳ chốt nhiên liệu tháng 12/2026 (Petrolimex Vùng 1 ex-VAT 8%)'),
         ('2027-01', 21120, 18050, 22810, 19494, 8.0, 'Kỳ chốt nhiên liệu dự kiến tháng 01/2027 (ex-VAT 8%)')
         ON CONFLICT (billing_month) DO NOTHING",
    )
    .execute(pool)
    .await?;

    // 1. Wipe ONLY operational / transactional tables (Master tables remain 100% untouched!)
    sqlx::raw_sql(
        "TRUNCATE TABLE
            app_notifications,
            web_notifications,
            sub_reminders,
            email_outbox_logs,
            chat_attachments,
            chat_message_translations,
            chat_messages,
            chat_rooms,
            morning_noshow_alerts,
            morning_route_baselines,
            driver_checkins,
            driver_trip_leg_logs,
            driver_daily_working_reports,
            vetc_transactions,
            daily_mileage_settlements,
            customer_calendar_schedules,
            monthly_off_schedules,
            bookings,
            booking_sequences,
            contract_fuel_term_revisions,
            contract_billing_terms,
            contract_assigned_accounts,
            contracts,
            driver_leave_periods,
            vehicle_warmup_schedules,
            vehicle_maintenance_periods
         CASCADE",
    )
    .execute(pool)
    .await?;

    // Mark clean operational seed mode in `system_configs` so server restarts never re-inject old bloated BK-201..492 rows
    crate::db::query(
        "INSERT INTO system_configs (config_key, config_value, description)
         VALUES (?, ?, 'Clean operational seed mode preserving master entities')
         ON CONFLICT (config_key) DO UPDATE SET config_value = EXCLUDED.config_value",
    )
    .bind(CLEAN_OPERATIONAL_SEED_KEY)
    .bind(CLEAN_OPERATIONAL_SEED_VAL)
    .execute(pool)
    .await?;

    // Normalize physical fuel types & suggested norms on core master vehicles V01..V08
    let vehicle_master_tuning: &[(&str, &str, f64, i64)] = &[
        ("V01", "GASOLINE", 10.0, 45246),
        ("V02", "GASOLINE", 12.0, 31838),
        ("V03", "GASOLINE", 13.0, 28640),
        ("V04", "DIESEL", 14.0, 15120),
        ("V05", "DIESEL", 14.5, 68200),
        ("V06", "GASOLINE", 13.0, 41418),
        ("V07", "DIESEL", 22.0, 52260),
        ("V08", "GASOLINE", 12.0, 8464),
        ("V-29E44032", "GASOLINE", 13.0, 21413),
    ];
    for (vid, ftype, norm, odo) in vehicle_master_tuning {
        let _ = crate::db::query(
            "UPDATE vehicles
             SET fuel_type = ?, fuel_norm_l_per_100km = ?, current_odo_km = ?, last_active_date = ?
             WHERE id = ?",
        )
        .bind(ftype)
        .bind(norm)
        .bind(odo)
        .bind(&today_str)
        .bind(vid)
        .execute(pool)
        .await;
    }

    // Sync driver_profiles.today_vehicle_id back to default_vehicle_id (and D08 relief driver ready)
    let _ = crate::db::query(
        "UPDATE driver_profiles SET today_vehicle_id = default_vehicle_id",
    )
    .execute(pool)
    .await;

    // Resolve optional extended master accounts/drivers/vehicles (when CP-06 / CP-08 / D09 / V09 exist)
    let has_cp06: bool = crate::db::query_scalar::<_, i64>("SELECT COUNT(*) FROM customer_profiles WHERE id = 'CP-06'")
        .fetch_one(pool)
        .await
        .unwrap_or(0)
        > 0;
    let has_cp08: bool = crate::db::query_scalar::<_, i64>("SELECT COUNT(*) FROM customer_profiles WHERE id = 'CP-08'")
        .fetch_one(pool)
        .await
        .unwrap_or(0)
        > 0;
    let has_d09: bool = crate::db::query_scalar::<_, i64>("SELECT COUNT(*) FROM driver_profiles WHERE id = 'D09'")
        .fetch_one(pool)
        .await
        .unwrap_or(0)
        > 0;
    let has_v09: bool = crate::db::query_scalar::<_, i64>("SELECT COUNT(*) FROM vehicles WHERE id = 'V09'")
        .fetch_one(pool)
        .await
        .unwrap_or(0)
        > 0;

    // 2. Seed 8 Standardized Contracts with 100% Exact `Km contract` (`monthly_km_limit` & `contract_billing_terms`)
    // Tuple: (id, cp_id, name, model, sd, ed, weekdays, fst, fet, sched_vi, sched_ja, sched_en, approver, drv, veh, kmode, d_lim, m_lim, ex_rate, cca, cs, ce, base_fee, ot_rate, norm, note)
    struct CleanContractSpec<'a> {
        id: &'a str,
        cp_id: &'a str,
        name: &'a str,
        model: &'a str,
        sd: &'a str,
        ed: &'a str,
        weekdays: &'a str,
        fst: &'a str,
        fet: &'a str,
        sched_vi: &'a str,
        sched_ja: &'a str,
        sched_en: &'a str,
        approver: Option<&'a str>,
        drv: Option<&'a str>,
        veh: Option<&'a str>,
        kmode: &'a str,
        daily_lim: i64,
        monthly_lim: i64,
        ex_rate: i64,
        cca_no: &'a str,
        cutoff_s: i64,
        cutoff_e: i64,
        base_fee: i64,
        ot_rate: i64,
        fuel_norm: f64,
        assigned_accs: &'a [&'a str],
        note: &'a str,
    }

    let c05_cp = if has_cp06 { "CP-06" } else { "CP-02" };
    let c05_acc: &[&str] = if has_cp06 { &["U-AP03"] } else { &["U-C03"] };
    let c06_cp = if has_cp08 { "CP-08" } else { "CP-03" };
    let c06_acc: &[&str] = if has_cp08 { &["U-AP05"] } else { &["U-C04"] };
    let c07_drv = if has_d09 { Some("D09") } else { None };
    let c07_veh = if has_v09 { Some("V09") } else { Some("V05") };

    let contract_specs: Vec<CleanContractSpec<'_>> = vec![
        CleanContractSpec {
            id: "C01",
            cp_id: "CP-01",
            name: "Sakura Electronics VN — Tanaka Kenji (Xe riêng TGĐ)",
            model: "FIXED",
            sd: "2026-01-01",
            ed: "2027-12-31",
            weekdays: "mon,tue,wed,thu,fri",
            fst: "07:30",
            fet: "17:30",
            sched_vi: "Myrcella Đào Tấn ↔ KCN Thăng Long",
            sched_ja: "ダオタン ↔ タンロン工業団地",
            sched_en: "Myrcella Dao Tan ↔ Thang Long IP",
            approver: None,
            drv: Some("D01"),
            veh: Some("V01"),
            kmode: "MONTHLY_POOL",
            daily_lim: 100,
            monthly_lim: 2200,
            ex_rate: 12000,
            cca_no: "CCA-SAK-01",
            cutoff_s: 1,
            cutoff_e: 31,
            base_fee: 32_000_000,
            ot_rate: 94_000,
            fuel_norm: 10.0,
            assigned_accs: &["U-C01"],
            note: "HĐ xe riêng cố định T2–T6 (2.200 km/tháng, Norm 10L/100km, chốt kỳ 01–31).",
        },
        CleanContractSpec {
            id: "C02",
            cp_id: "CP-01",
            name: "Sakura Electronics VN — Xe chung khối Kỹ thuật & Kinh doanh",
            model: "SHARED",
            sd: "2026-06-01",
            ed: "2027-06-30",
            weekdays: "mon,tue,wed,thu,fri,sat",
            fst: "08:00",
            fet: "17:30",
            sched_vi: "Hà Nội ↔ KCN Đồng Văn / Hòa Lạc",
            sched_ja: "ハノイ ↔ ドンバン・ホアラック工業団地",
            sched_en: "Hanoi ↔ Dong Van / Hoa Lac IP",
            approver: Some("U-AP01"),
            drv: Some("D02"),
            veh: Some("V02"),
            kmode: "MONTHLY_POOL",
            daily_lim: 100,
            monthly_lim: 2600,
            ex_rate: 11000,
            cca_no: "CCA-SAK-02",
            cutoff_s: 1,
            cutoff_e: 31,
            base_fee: 35_000_000,
            ot_rate: 94_000,
            fuel_norm: 12.0,
            assigned_accs: &[],
            note: "HĐ xe chung phòng ban T2–T7 (2.600 km/tháng, Norm 12L/100km, phê duyệt bởi Trưởng phòng HC).",
        },
        CleanContractSpec {
            id: "C-M30-25",
            cp_id: "CP-YOMIURI",
            name: "YOMIURI SHIMBUN — Mitsubishi Xpander 29E-440.32 (CCA: M30-25)",
            model: "FIXED",
            sd: "2025-11-10",
            ed: "2027-11-09",
            weekdays: "mon,tue,wed,thu,fri,sat",
            fst: "08:00",
            fet: "20:00",
            sched_vi: "Hà Nội - Hà Nội (08:00–20:00)",
            sched_ja: "ハノイ市内専属 (08:00–20:00)",
            sched_en: "Hanoi - Hanoi Dedicated (08:00–20:00)",
            approver: None,
            drv: Some("D05"),
            veh: Some("V-29E44032"),
            kmode: "MONTHLY_POOL",
            daily_lim: 100,
            monthly_lim: 2200,
            ex_rate: 9400,
            cca_no: "M30-25",
            cutoff_s: 24,
            cutoff_e: 23,
            base_fee: 34_500_000,
            ot_rate: 94_000,
            fuel_norm: 13.0,
            assigned_accs: &[],
            note: "ROP chốt kỳ 24–23 hàng tháng. Định mức HĐ 2.200 km/tháng, Norm cam kết 13L/100km.",
        },
        CleanContractSpec {
            id: "C03",
            cp_id: "CP-02",
            name: "Keihin Logistics VN — Sato Hiroshi (Giám đốc Nhà máy)",
            model: "FIXED",
            sd: "2026-01-01",
            ed: "2027-10-31",
            weekdays: "mon,tue,wed,thu,fri,sat",
            fst: "08:00",
            fet: "17:00",
            sched_vi: "Lotte Center ↔ KCN Quế Võ Bắc Ninh",
            sched_ja: "ロッテセンター ↔ クエヴォ工業団地",
            sched_en: "Lotte Center ↔ Que Vo IP Bac Ninh",
            approver: None,
            drv: Some("D03"),
            veh: Some("V03"),
            kmode: "MONTHLY_POOL",
            daily_lim: 110,
            monthly_lim: 2860,
            ex_rate: 12500,
            cca_no: "CCA-KEI-01",
            cutoff_s: 1,
            cutoff_e: 31,
            base_fee: 36_000_000,
            ot_rate: 98_000,
            fuel_norm: 13.0,
            assigned_accs: &["U-C03"],
            note: "HĐ cố định 6 ngày/tuần T2–T7 (110 km/ngày = 2.860 km/tháng, Norm 13L/100km).",
        },
        CleanContractSpec {
            id: "C04",
            cp_id: "CP-03",
            name: "FJF Hải Phòng — Đưa đón Chuyên gia Sân bay Nội Bài",
            model: "SPOT",
            sd: "2026-01-01",
            ed: "2027-12-31",
            weekdays: "mon,tue,wed,thu,fri,sat,sun",
            fst: "06:00",
            fet: "22:00",
            sched_vi: "Sân bay Nội Bài T2 ↔ KCN VSIP Hải Phòng",
            sched_ja: "ノイバイ空港T2 ↔ VSIPハイフォン",
            sched_en: "Noi Bai T2 ↔ VSIP Hai Phong",
            approver: None,
            drv: Some("D06"),
            veh: Some("V06"),
            kmode: "DAILY",
            daily_lim: 150,
            monthly_lim: 0,
            ex_rate: 14000,
            cca_no: "CCA-FJF-SPOT",
            cutoff_s: 1,
            cutoff_e: 31,
            base_fee: 0,
            ot_rate: 94_000,
            fuel_norm: 13.0,
            assigned_accs: &["U-C04"],
            note: "HĐ đặt chuyến lẻ theo lịch bay chuyên gia (Tính cước & nhiên liệu theo chuyến thực chạy).",
        },
        CleanContractSpec {
            id: "C05",
            cp_id: c05_cp,
            name: "Canon Electronics VN — Xe VIP 10 chỗ đưa đón Chuyên gia",
            model: "FIXED",
            sd: "2026-03-01",
            ed: "2027-12-31",
            weekdays: "mon,tue,wed,thu,fri",
            fst: "07:30",
            fet: "17:30",
            sched_vi: " Ciputra Tây Hồ ↔ Lô A1 KCN Thăng Long",
            sched_ja: "シプトラ ↔ タンロン工業団地A1",
            sched_en: "Ciputra ↔ Thang Long IP Lot A1",
            approver: None,
            drv: Some("D04"),
            veh: Some("V04"),
            kmode: "MONTHLY_POOL",
            daily_lim: 100,
            monthly_lim: 2200,
            ex_rate: 14000,
            cca_no: "CCA-CAN-01",
            cutoff_s: 1,
            cutoff_e: 31,
            base_fee: 38_000_000,
            ot_rate: 105_000,
            fuel_norm: 14.0,
            assigned_accs: c05_acc,
            note: "Xe Ford Transit VIP 10 chỗ máy Dầu (2.200 km/tháng, Norm Dầu 14L/100km).",
        },
        CleanContractSpec {
            id: "C06",
            cp_id: c06_cp,
            name: "Panasonic System Networks — Tuyến Bus Kỹ sư 29 chỗ",
            model: "FIXED",
            sd: "2026-04-01",
            ed: "2027-12-31",
            weekdays: "mon,tue,wed,thu,fri",
            fst: "07:00",
            fet: "17:00",
            sched_vi: "Roygent Parks Cầu Giấy ↔ Lô J1 KCN Thăng Long",
            sched_ja: "ロイジェントパークス ↔ タンロン工業団地J1",
            sched_en: "Roygent Parks ↔ Thang Long IP Lot J1",
            approver: None,
            drv: Some("D07"),
            veh: Some("V07"),
            kmode: "MONTHLY_POOL",
            daily_lim: 80,
            monthly_lim: 1760,
            ex_rate: 18000,
            cca_no: "CCA-PAN-01",
            cutoff_s: 1,
            cutoff_e: 31,
            base_fee: 44_000_000,
            ot_rate: 120_000,
            fuel_norm: 22.0,
            assigned_accs: c06_acc,
            note: "Xe Bus 29 chỗ máy Dầu (80 km/ngày = 1.760 km/tháng, Norm Dầu 22L/100km).",
        },
        CleanContractSpec {
            id: "C07",
            cp_id: "CP-04",
            name: "Takahashi Mio — Thuê tháng cố định năm 2027",
            model: "FIXED",
            sd: "2027-01-01",
            ed: "2027-12-31",
            weekdays: "mon,tue,wed,thu,fri",
            fst: "08:00",
            fet: "17:30",
            sched_vi: "Quảng An Tây Hồ ↔ Lotte Center Ba Đình",
            sched_ja: "タイホー広安 ↔ ロッテセンター",
            sched_en: "Quang An Tay Ho ↔ Lotte Center",
            approver: None,
            drv: c07_drv,
            veh: c07_veh,
            kmode: "MONTHLY_POOL",
            daily_lim: 90,
            monthly_lim: 1980,
            ex_rate: 12000,
            cca_no: "CCA-MIO-27",
            cutoff_s: 1,
            cutoff_e: 31,
            base_fee: 29_500_000,
            ot_rate: 90_000,
            fuel_norm: 11.0,
            assigned_accs: &["U-SP01"],
            note: "HĐ năm mới hiệu lực từ 01/01/2027 (90 km/ngày = 1.980 km/tháng, sinh lịch cuốn chiếu Option 1).",
        },
    ];

    for c in &contract_specs {
        crate::db::query(
            "INSERT INTO contracts (
                id, customer_profile_id, name, rental_model, start_date, end_date,
                operating_weekdays_csv, fixed_start_time, fixed_end_time,
                fixed_schedule_vi, fixed_schedule_ja, fixed_schedule_en,
                approver_account_id, paired_driver_id, paired_vehicle_id,
                km_calc_mode, daily_km_limit, monthly_km_limit, excess_km_rate_vnd,
                cca_no, cutoff_start_day, cutoff_end_day, base_monthly_fee_vnd,
                overtime_hourly_rate_vnd, weekend_start_time, weekend_end_time,
                sunday_holiday_extra_km, sunday_sub_day_rate_vnd, national_holiday_rate_vnd,
                overnight_rate_vnd, vat_percent,
                fuel_norm_l_per_100km, fuel_price_mode, fixed_fuel_price_ex_vat_vnd, fuel_terms_note,
                contract_note
             ) VALUES (
                ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?,
                ?, ?, ?, ?, ?, '08:00', '17:00', 100, 1470000, 1920000, 520000, 8.0,
                ?, 'MONTHLY_TABLE', 0, '', ?
             )",
        )
        .bind(c.id)
        .bind(c.cp_id)
        .bind(c.name)
        .bind(c.model)
        .bind(c.sd)
        .bind(c.ed)
        .bind(c.weekdays)
        .bind(c.fst)
        .bind(c.fet)
        .bind(c.sched_vi.trim())
        .bind(c.sched_ja)
        .bind(c.sched_en)
        .bind(c.approver)
        .bind(c.drv)
        .bind(c.veh)
        .bind(c.kmode)
        .bind(c.daily_lim)
        .bind(c.monthly_lim)
        .bind(c.ex_rate)
        .bind(c.cca_no)
        .bind(c.cutoff_s)
        .bind(c.cutoff_e)
        .bind(c.base_fee)
        .bind(c.ot_rate)
        .bind(c.fuel_norm)
        .bind(c.note)
        .execute(pool)
        .await?;

        let eff_ym = crate::routes::contracts::normalize_year_month(None, c.sd);
        crate::routes::contracts::upsert_contract_fuel_revision(
            pool,
            c.id,
            &eff_ym,
            c.fuel_norm,
            "MONTHLY_TABLE",
            0,
            c.note,
        )
        .await?;
        crate::routes::contracts::sync_contract_billing_terms_row(pool, c.id).await;

        for aid in c.assigned_accs {
            let _ = crate::db::query(
                "INSERT INTO contract_assigned_accounts (contract_id, account_id)
                 VALUES (?, ?) ON CONFLICT DO NOTHING",
            )
            .bind(c.id)
            .bind(aid)
            .execute(pool)
            .await;
        }
    }

    // 3. Seed Golden Reference Report Data for `C-M30-25` (`YOMIURI SHIMBUN` · 25 days `25/11/2026..23/12/2026`)
    let checklist_json =
        serde_json::to_string(&default_all_passed_checklist_map()).unwrap_or_else(|_| "{}".into());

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
        crate::db::query(
            "INSERT INTO driver_daily_working_reports (
                id, report_date, contract_id, vehicle_id, driver_id, driver_name_snapshot,
                rental_pay_mode, day_kind, work_start_time, work_end_time,
                odo_start_km, odo_end_km, distance_km,
                parking_bridge_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd,
                checklist_json, driver_signed, operator_signed, passenger_signed_name, status, note
             ) VALUES (?, ?, 'C-M30-25', 'V-29E44032', 'D05', 'Nguyễn Minh Quân', 'MONTHLY', 'WEEKDAY', ?, ?, ?, ?, ?, 0, ?, ?, ?, 1, 1, 'Ms. Thắng', 'APPROVED', '')",
        )
        .bind(&rep_id)
        .bind(dt)
        .bind(ws)
        .bind(we)
        .bind(os)
        .bind(oe)
        .bind((oe - os).max(0))
        .bind(acv)
        .bind(vetc)
        .bind(&checklist_json)
        .execute(pool)
        .await?;
    }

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
             ) VALUES (?, 'DWR-YOM-20261125', ?, ?, ?, ?, ?, ?, ?, ?, 0, 'Ms. Thắng (Đã ký)', '')",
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

    crate::db::query(
        "INSERT INTO vetc_transactions (id, vehicle_id, tx_date, tx_datetime, ticket_code, plate_tag, station_name, amount_ex_vat_vnd, vat_vnd, amount_inc_vat_vnd)
         VALUES
         ('VETC-YOM-01', 'V-29E44032', '2026-12-19', '19/12/2026 08:42:15', '3061956987', '29E44032V', 'Trạm thu phí Cao tốc Pháp Vân - Cầu Giẽ (Lượt đi)', 32407, 2593, 35000),
         ('VETC-YOM-02', 'V-29E44032', '2026-12-19', '19/12/2026 17:18:40', '3062467837', '29E44032V', 'Trạm thu phí Cao tốc Cầu Giẽ - Pháp Vân (Lượt về)', 32408, 2592, 35000)",
    )
    .execute(pool)
    .await?;

    // 4. Compute Key Operational Dates around `today`:
    // - `bu_swap_date`: 4 weekdays ago (V01 maintenance + D01 leave -> V08 + D08 BU substitute!)
    // - `moff_future_date`: 2 weekdays after today (C05 Monthly-Off releasing V04)
    // - `need_sub_date`: next weekday after today (V03 brake service + D03 leave -> C03 NEED_SUB!)
    let mut past_weekdays: Vec<NaiveDate> = Vec::new();
    let mut cursor = today - Duration::days(1);
    while past_weekdays.len() < 7 {
        if !matches!(cursor.weekday(), Weekday::Sat | Weekday::Sun) {
            past_weekdays.push(cursor);
        }
        cursor -= Duration::days(1);
    }
    past_weekdays.reverse(); // chronological: [d-7w .. yesterday_w]

    let bu_swap_date = past_weekdays[3]; // right in the middle of the recent 7 weekdays!
    let bu_swap_iso = bu_swap_date.format("%Y-%m-%d").to_string();
    let need_sub_date = next_weekday_on_or_after(today + Duration::days(1));
    let need_sub_iso = need_sub_date.format("%Y-%m-%d").to_string();
    let moff_future_date = next_weekday_on_or_after(need_sub_date + Duration::days(1));
    let moff_future_iso = moff_future_date.format("%Y-%m-%d").to_string();

    // Seed Maintenance & Leave periods BEFORE rolling schedule generation so `generate_monthly_bookings_internal`
    // respects `NEED_SUB` on `need_sub_iso` and `SUB_ASSIGNED` on `bu_swap_iso`!
    crate::db::query(
        "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
         VALUES
         ('MT-OP-01', 'V01', 'REPAIR', ?, ?, 'Bảo dưỡng định kỳ 45.000 km tại Toyota Hoàn Kiếm (Đã điều xe BU 29K-034.07)'),
         ('MT-OP-02', 'V03', 'REPAIR', ?, ?, 'Bảo dưỡng má phanh & cân chỉnh thước lái — Cần gán xe BU thay thế')",
    )
    .bind(&bu_swap_iso)
    .bind(&bu_swap_iso)
    .bind(&need_sub_iso)
    .bind(&need_sub_iso)
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO driver_leave_periods (id, driver_id, from_date, to_date, session, leave_type, note)
         VALUES
         ('LV-OP-01', 'D01', ?, ?, 'ALL', 'PERSONAL', 'Nghỉ phép cá nhân 1 ngày (Tài xế Lê Thành Long D08 chạy thay xe BU V08)'),
         ('LV-OP-02', 'D03', ?, ?, 'ALL', 'ANNUAL', 'Nghỉ phép năm 1 ngày — Chờ điều phối gán tài xế BU')",
    )
    .bind(&bu_swap_iso)
    .bind(&bu_swap_iso)
    .bind(&need_sub_iso)
    .bind(&need_sub_iso)
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO monthly_off_schedules (id, contract_id, vehicle_id, driver_id, off_date, reported_by_account_id, note_vi, note_ja, note_en)
         VALUES
         ('MO-OP-01', 'C05', 'V04', 'D04', ?, ?,
          'Khách Canon báo nghỉ dùng xe tháng — Mở xe VIP 10 chỗ 29LD-320.00 vào quỹ xe trống',
          'キヤノン月極運休連絡 — 10人乗りVIP車両を空き車両プールへ開放',
          'Canon monthly car off — Ford Transit VIP 10-seat released to available pool')",
    )
    .bind(&moff_future_iso)
    .bind(c05_acc.first().copied().unwrap_or("U-C03"))
    .execute(pool)
    .await?;

    // 5. Generate Rolling 2-Month Fixed Contract Schedules (`C01`, `C03`, `C05`, `C06`, `C07`, `C-M30-25`)
    state.invalidate_fixed_months_cache();
    crate::routes::contracts::ensure_fixed_contracts_rolling_2m(state, &today_str).await?;

    // 6. Upgrade `C01` Past 7 Weekdays into Coherent Completed (`DONE`) Trips + Daily Working Reports + 1-Day BU Swap (`V08` + `D08`)
    // Watch how V01's ODO flows seamlessly across the BU day:
    // Day 0..2 on V01: 44990->45052, 45056->45114, 45118->45180
    // Day 3 (`bu_swap_date`) on BU V08 + D08: 8400->8464 (64 km, VETC 32,407 đ) -> V01 stayed at garage at 45,180!
    // Day 4..6 on V01: 45184->45190? Let's space cleanly so Day 6 ends at 45,196 and Today starts at 45,200!
    let v01_past_plan: &[(i64, i64, &str, &str, i64)] = &[
        (44830, 44888, "07:30", "17:30", 0),     // past_weekdays[0]: 58 km
        (44892, 44954, "07:30", "18:30", 20000), // past_weekdays[1]: 62 km, 1h OT, parking 20k
        (44958, 45016, "07:25", "17:30", 0),     // past_weekdays[2]: 58 km
        (8400, 8464, "07:30", "18:00", 15000),   // past_weekdays[3] = BU SWAP (V08 + D08): 64 km, 30m OT, VETC 32,407
        (45020, 45078, "07:30", "17:45", 0),     // past_weekdays[4]: V01 resumes at 45020 (+4 km deadhead from 45016!), 58 km
        (45082, 45138, "07:30", "17:30", 0),     // past_weekdays[5]: 56 km
        (45142, 45196, "07:30", "19:00", 25000), // past_weekdays[6] (yesterday weekday): 54 km, 1.5h OT, parking 25k
    ];

    for (idx, dt) in past_weekdays.iter().enumerate() {
        let dt_iso = dt.format("%Y-%m-%d").to_string();
        let (os, oe, ws, we, park_fee) = v01_past_plan[idx];
        let dist = oe - os;
        let is_bu = idx == 3;

        if is_bu {
            // Update the generated C01 booking on `bu_swap_iso` to `SUB_ASSIGNED` + `DONE` with `V08` & `D08`
            crate::db::query(
                "UPDATE bookings
                 SET status = 'SUB_ASSIGNED',
                     trip_step = 'DONE',
                     color_state = 'GREEN',
                     is_substitute_bu = 1,
                     original_driver_id = 'D01',
                     original_vehicle_id = 'V01',
                     driver_id = 'D08',
                     vehicle_id = 'V08',
                     actual_pickup_time = ?,
                     actual_dropoff_time = ?,
                     actual_pickup_location = 'Myrcella Đào Tấn, Ba Đình',
                     actual_dropoff_location = 'Lô B2 KCN Thăng Long → Đào Tấn',
                     odo_start_km = ?,
                     odo_end_km = ?,
                     gps_service_km = ?,
                     parking_toll_fee_vnd = ?,
                     vetc_ex_vat_vnd = 32407
                 WHERE contract_id = 'C01' AND start_date = ?",
            )
            .bind(ws)
            .bind(we)
            .bind(os)
            .bind(oe)
            .bind(dist as f64)
            .bind(park_fee)
            .bind(&dt_iso)
            .execute(pool)
            .await?;

            let bk_id: Option<String> = crate::db::query_scalar(
                "SELECT id FROM bookings WHERE contract_id = 'C01' AND start_date = ? LIMIT 1",
            )
            .bind(&dt_iso)
            .fetch_optional(pool)
            .await?;

            let rep_id = format!("DWR-C01-BU-{}", dt_iso.replace('-', ""));
            crate::db::query(
                "INSERT INTO driver_daily_working_reports (
                    id, report_date, contract_id, vehicle_id, driver_id, driver_name_snapshot,
                    rental_pay_mode, day_kind, work_start_time, work_end_time,
                    odo_start_km, odo_end_km, distance_km,
                    parking_bridge_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd,
                    checklist_json, driver_signed, operator_signed, passenger_signed_name, status, note
                 ) VALUES (
                    ?, ?, 'C01', 'V08', 'D08', 'Lê Thành Long',
                    'MONTHLY', 'WEEKDAY', ?, ?, ?, ?, ?,
                    ?, 0, 32407, ?, 1, 1, 'Tanaka Kenji', 'APPROVED',
                    'Xe BU 29K-034.07 & TX Lê Thành Long chạy thay 1 ngày do V01 bảo dưỡng định kỳ'
                 )",
            )
            .bind(&rep_id)
            .bind(&dt_iso)
            .bind(ws)
            .bind(we)
            .bind(os)
            .bind(oe)
            .bind(dist)
            .bind(park_fee)
            .bind(&checklist_json)
            .execute(pool)
            .await?;

            // 2 legs on the BU substitute day
            crate::db::query(
                "INSERT INTO driver_trip_leg_logs (
                    id, daily_report_id, leg_seq, booking_id, from_place, to_place,
                    start_time, end_time, odo_start_km, odo_end_km, distance_km,
                    parking_toll_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd, passenger_signature, note
                 ) VALUES
                 (?, ?, 1, ?, 'Myrcella Đào Tấn', 'KCN Thăng Long (Cổng A)', '07:30', '08:25', 8400, 8431, 31, ?, 0, 32407, 'Tanaka Kenji', 'Chiều đi xe BU'),
                 (?, ?, 2, ?, 'KCN Thăng Long', 'Myrcella Đào Tấn', '17:05', '18:00', 8431, 8464, 33, 0, 0, 0, 'Tanaka Kenji', 'Chiều về xe BU')",
            )
            .bind(format!("LEG-BU-{}-1", idx))
            .bind(&rep_id)
            .bind(bk_id.as_deref())
            .bind(park_fee)
            .bind(format!("LEG-BU-{}-2", idx))
            .bind(&rep_id)
            .bind(bk_id.as_deref())
            .execute(pool)
            .await?;

            // VETC toll incurred by BU vehicle V08 on `bu_swap_iso` (automatically included in C01's statement!)
            crate::db::query(
                "INSERT INTO vetc_transactions (
                    id, vehicle_id, tx_date, tx_datetime, ticket_code, plate_tag, station_name,
                    amount_ex_vat_vnd, vat_vnd, amount_inc_vat_vnd
                 ) VALUES (
                    'VETC-C01-BU-01', 'V08', ?, ?, '3068891201', '29K03407V',
                    'Trạm ETC Bắc Thăng Long - Nội Bài (Xe BU 29K-034.07 phục vụ HĐ C01)',
                    32407, 2593, 35000
                 )",
            )
            .bind(&dt_iso)
            .bind(format!("{} 08:05:12", dt.format("%d/%m/%Y")))
            .execute(pool)
            .await?;

            crate::db::query(
                "INSERT INTO daily_mileage_settlements (
                    id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id,
                    gps_km, adjusted_km, adjust_reason, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled
                 ) VALUES (?, ?, 'V08', 'D08', 'C01', 'CP-01', 64.0, 64.0, 'Xe BU 29K-034.07 chạy thay C01 (ODO 8400→8464)', 100, 12000, 0.0, 0, 1)",
            )
            .bind(format!("MIL-C01-BU-{}", idx))
            .bind(&dt_iso)
            .execute(pool)
            .await?;
        } else {
            // Standard V01 + D01 completed day
            crate::db::query(
                "UPDATE bookings
                 SET status = 'CONFIRMED',
                     trip_step = 'DONE',
                     actual_pickup_time = ?,
                     actual_dropoff_time = ?,
                     actual_pickup_location = 'Myrcella Đào Tấn, Ba Đình',
                     actual_dropoff_location = 'KCN Thăng Long → Myrcella Đào Tấn',
                     odo_start_km = ?,
                     odo_end_km = ?,
                     gps_service_km = ?,
                     parking_toll_fee_vnd = ?
                 WHERE contract_id = 'C01' AND start_date = ?",
            )
            .bind(ws)
            .bind(we)
            .bind(os)
            .bind(oe)
            .bind(dist as f64)
            .bind(park_fee)
            .bind(&dt_iso)
            .execute(pool)
            .await?;

            let bk_id: Option<String> = crate::db::query_scalar(
                "SELECT id FROM bookings WHERE contract_id = 'C01' AND start_date = ? LIMIT 1",
            )
            .bind(&dt_iso)
            .fetch_optional(pool)
            .await?;

            let rep_id = format!("DWR-C01-{}", dt_iso.replace('-', ""));
            let mid_odo = os + (dist / 2);
            crate::db::query(
                "INSERT INTO driver_daily_working_reports (
                    id, report_date, contract_id, vehicle_id, driver_id, driver_name_snapshot,
                    rental_pay_mode, day_kind, work_start_time, work_end_time,
                    odo_start_km, odo_end_km, distance_km,
                    parking_bridge_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd,
                    checklist_json, driver_signed, operator_signed, passenger_signed_name, status, note
                 ) VALUES (
                    ?, ?, 'C01', 'V01', 'D01', 'Nguyễn Văn Hùng',
                    'MONTHLY', 'WEEKDAY', ?, ?, ?, ?, ?,
                    ?, 0, 0, ?, 1, 1, 'Tanaka Kenji', 'APPROVED', ''
                 )",
            )
            .bind(&rep_id)
            .bind(&dt_iso)
            .bind(ws)
            .bind(we)
            .bind(os)
            .bind(oe)
            .bind(dist)
            .bind(park_fee)
            .bind(&checklist_json)
            .execute(pool)
            .await?;

            crate::db::query(
                "INSERT INTO driver_trip_leg_logs (
                    id, daily_report_id, leg_seq, booking_id, from_place, to_place,
                    start_time, end_time, odo_start_km, odo_end_km, distance_km,
                    parking_toll_fee_vnd, acv_airport_fee_vnd, vetc_ex_vat_vnd, passenger_signature, note
                 ) VALUES
                 (?, ?, 1, ?, 'Myrcella Đào Tấn', 'KCN Thăng Long', ?, '08:30', ?, ?, ?, ?, 0, 0, 'Tanaka Kenji', ''),
                 (?, ?, 2, ?, 'KCN Thăng Long', 'Myrcella Đào Tấn', '16:45', ?, ?, ?, ?, 0, 0, 0, 'Tanaka Kenji', '')",
            )
            .bind(format!("LEG-C01-{}-1", idx))
            .bind(&rep_id)
            .bind(bk_id.as_deref())
            .bind(ws)
            .bind(os)
            .bind(mid_odo)
            .bind(mid_odo - os)
            .bind(park_fee)
            .bind(format!("LEG-C01-{}-2", idx))
            .bind(&rep_id)
            .bind(bk_id.as_deref())
            .bind(we)
            .bind(mid_odo)
            .bind(oe)
            .bind(oe - mid_odo)
            .execute(pool)
            .await?;

            crate::db::query(
                "INSERT INTO daily_mileage_settlements (
                    id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id,
                    gps_km, adjusted_km, adjust_reason, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled
                 ) VALUES (?, ?, 'V01', 'D01', 'C01', 'CP-01', ?, ?, '', 100, 12000, 0.0, 0, 1)",
            )
            .bind(format!("MIL-C01-{}", idx))
            .bind(&dt_iso)
            .bind(dist as f64)
            .bind(dist as f64)
            .execute(pool)
            .await?;
        }
    }

    // 7. Upgrade Past Completed Days on `C02` (Shared Multi-Sub-Account), `C03` (Keihin), `C04` (FJF Spot), `C05` (Canon Diesel)
    let c02_d1 = past_weekdays[4].format("%Y-%m-%d").to_string();
    let c02_d2 = past_weekdays[6].format("%Y-%m-%d").to_string();
    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
            color_state, status, trip_step, payment_type, cash_amount_vnd, route_vi, route_ja, route_en,
            mail_sent, gps_service_km, actual_pickup_time, actual_dropoff_time, odo_start_km, odo_end_km, vetc_ex_vat_vnd
         ) VALUES
         ('BK-OP-C02-P1', 'BK-2612-0101', 'BR-01', 'C02', 'CP-01', 'U-C02', 'SHARED', 0,
          'Nguyễn Hoàng Nam', '0905556677', 'nam.nguyen@sakura-vn.co.jp', 'vi',
          ?, ?, '08:00', '12:00', 7, 'D02', 'V02', 'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0,
          'VP Sakura Kim Mã → KCN Đồng Văn III → Kim Mã', 'キムマー → ドンバンIII工業団地', 'Kim Ma → Dong Van III IP',
          1, 92.0, '08:00', '12:15', 31610, 31702, 64815),
         ('BK-OP-C02-P2', 'BK-2612-0102', 'BR-01', 'C02', 'CP-01', 'U-TRANG01', 'SHARED', 0,
          'Lê Thu Trang', '0905112233', 'trang.le@sakura-vn.co.jp', 'vi',
          ?, ?, '08:15', '17:30', 7, 'D02', 'V02', 'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0,
          'VP Sakura Kim Mã → Khu CNC Hòa Lạc → Kim Mã', 'キムマー → ホアラックハイテクパーク', 'Kim Ma → Hoa Lac Hi-Tech Park',
          1, 94.0, '08:15', '18:00', 31706, 31800, 0)",
    )
    .bind(&c02_d1)
    .bind(&c02_d1)
    .bind(&c02_d2)
    .bind(&c02_d2)
    .execute(pool)
    .await?;

    let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(pool, "V02", &c02_d1, "D02").await;
    let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(pool, "V02", &c02_d2, "D02").await;

    // Mark past generated C03 & C05 bookings (before today) as `DONE` with clean ODO progressions
    let mut v03_odo = 28380_i64;
    let mut v04_odo = 14880_i64;
    for dt in &past_weekdays[3..] {
        let dt_iso = dt.format("%Y-%m-%d").to_string();
        crate::db::query(
            "UPDATE bookings
             SET trip_step = 'DONE',
                 actual_pickup_time = '08:00',
                 actual_dropoff_time = '17:15',
                 odo_start_km = ?,
                 odo_end_km = ?,
                 gps_service_km = 62.0
             WHERE contract_id = 'C03' AND start_date = ?",
        )
        .bind(v03_odo)
        .bind(v03_odo + 62)
        .bind(&dt_iso)
        .execute(pool)
        .await?;
        let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(pool, "V03", &dt_iso, "D03").await;
        v03_odo += 66;

        crate::db::query(
            "UPDATE bookings
             SET trip_step = 'DONE',
                 actual_pickup_time = '07:30',
                 actual_dropoff_time = '17:30',
                 odo_start_km = ?,
                 odo_end_km = ?,
                 gps_service_km = 56.0
             WHERE contract_id = 'C05' AND start_date = ?",
        )
        .bind(v04_odo)
        .bind(v04_odo + 56)
        .bind(&dt_iso)
        .execute(pool)
        .await?;
        let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(pool, "V04", &dt_iso, "D04").await;
        v04_odo += 60;
    }

    // Past completed SPOT airport transfer on C04 (`V06` / `D06`)
    let spot_past_iso = past_weekdays[5].format("%Y-%m-%d").to_string();
    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
            color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
            route_vi, route_ja, route_en, mail_sent, gps_service_km,
            actual_pickup_time, actual_dropoff_time, odo_start_km, odo_end_km, vetc_ex_vat_vnd
         ) VALUES (
            'BK-OP-C04-P1', 'BK-2612-0105', 'BR-02', 'C04', 'CP-03', 'U-C04',
            'SPOT', 0, 'Đoàn chuyên gia FJF (Mr. Arai)', '0905554444', 'yamada@fjf-hp.co.jp', 'ja',
            ?, ?, '09:00', '13:30', 7, 'D06', 'V06',
            'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 3200000, '✈️ NH897 · Đón Cổng A1 T2',
            'Sân bay Nội Bài T2 → KCN VSIP Hải Phòng', 'ノイバイ空港T2 → VSIPハイフォン', 'Noi Bai T2 → VSIP Hai Phong',
            1, 118.0, '09:05', '13:20', 41300, 41418, 194444
         )",
    )
    .bind(&spot_past_iso)
    .bind(&spot_past_iso)
    .execute(pool)
    .await?;
    let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(pool, "V06", &spot_past_iso, "D06").await;

    // 8. Seed Today's (`today_str`) Live Multi-Stage Operational Trips (Completed + Active Dispatched + Pending)
    // Remove the single all-day placeholder on `C01` today so `D01` (`Nguyễn Văn Hùng`) & `U-C01` (`Tanaka Kenji`)
    // have 4 clean multi-leg trips today: 2 `DONE` + 1 active `PICKUP` + 1 upcoming `WAITING`!
    crate::db::query(
        "DELETE FROM bookings WHERE contract_id = 'C01' AND start_date = ?",
    )
    .bind(&today_str)
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
            color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
            route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km,
            actual_pickup_time, actual_dropoff_time, actual_pickup_location, actual_dropoff_location,
            odo_start_km, odo_end_km, parking_toll_fee_vnd, acv_airport_fee_vnd
         ) VALUES
         ('BK-OP-TD-C01-1', 'CT-2612-0201', 'BR-01', 'C01', 'CP-01', 'U-C01',
          'FIXED', 0, 'Tanaka Kenji', '0901234567', 'tanaka@sakura-vn.co.jp', 'ja',
          ?, ?, '07:30', '08:45', 5, 'D01', 'V01',
          'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '',
          'Myrcella Đào Tấn → Nhà máy Sakura KCN Thăng Long',
          'ダオタン → タンロン工業団地サクラ工場',
          'Myrcella Dao Tan → Sakura Factory Thang Long IP',
          'https://maps.google.com/?q=KCN+Thang+Long+Hanoi', 1, 24.0,
          '07:30', '08:38', 'Myrcella Đào Tấn, Ba Đình', 'Cổng A KCN Thăng Long',
          45200, 45224, 0, 0),
         ('BK-OP-TD-C01-2', 'CT-2612-0202', 'BR-01', 'C01', 'CP-01', 'U-C01',
          'FIXED', 0, 'Tanaka Kenji', '0901234567', 'tanaka@sakura-vn.co.jp', 'ja',
          ?, ?, '10:00', '11:30', 5, 'D01', 'V01',
          'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '✈️ Tiễn đối tác tập đoàn ra Nhà ga T2 Nội Bài',
          'KCN Thăng Long → Sân bay Nội Bài T2',
          'タンロン工業団地 → ノイバイ国際空港T2',
          'Thang Long IP → Noi Bai International Airport T2',
          'https://maps.google.com/?q=Noi+Bai+International+Airport+T2', 1, 22.0,
          '10:00', '11:20', 'Cổng A KCN Thăng Long', 'Sảnh đi Nhà ga T2 Nội Bài',
          45224, 45246, 0, 15000),
         ('BK-OP-TD-C01-3', 'CT-2612-0203', 'BR-01', 'C01', 'CP-01', 'U-C01',
          'FIXED', 0, 'Tanaka Kenji', '0901234567', 'tanaka@sakura-vn.co.jp', 'ja',
          ?, ?, '14:00', '15:30', 5, 'D01', 'V01',
          'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0, '',
          'Sân bay Nội Bài T2 → Lotte Center Đào Tấn',
          'ノイバイ国際空港T2 → ロッテセンター・ダオタン',
          'Noi Bai Airport T2 → Lotte Center Dao Tan',
          'https://maps.google.com/?q=Lotte+Center+Hanoi', 1, 28.0,
          '', '', '', '', 0, 0, 0, 0),
         ('BK-OP-TD-C01-4', 'CT-2612-0204', 'BR-01', 'C01', 'CP-01', 'U-C01',
          'FIXED', 0, 'Tanaka Kenji', '0901234567', 'tanaka@sakura-vn.co.jp', 'ja',
          ?, ?, '16:45', '17:45', 5, 'D01', 'V01',
          'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0, '',
          'Lotte Center Đào Tấn → Myrcella Đào Tấn',
          'ロッテセンター → ミルセラ・ダオタン',
          'Lotte Center → Myrcella Dao Tan',
          'https://maps.google.com/?q=Dao+Tan+Ba+Dinh+Hanoi', 1, 6.0,
          '', '', '', '', 0, 0, 0, 0)",
    )
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .execute(pool)
    .await?;

    // Sync today's Daily Working Report for V01 (`45200 -> 45246 = 46 km` so far + 38.5L Gasoline refueling!)
    let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(pool, "V01", &today_str, "D01").await;
    let _ = crate::db::query(
        "UPDATE driver_daily_working_reports
         SET refuel_odo_km = 45225,
             refuel_station = 'Petrolimex Võ Văn Kiệt (Nội Bài)',
             fuel_gasoline_liters = 38.5
         WHERE report_date = ? AND vehicle_id = 'V01'",
    )
    .bind(&today_str)
    .execute(pool)
    .await;

    // Today's Shared (`C02`), Spot (`C04`), Approval (`PENDING_CORP`), and Draft (`DRAFT`) bookings
    crate::db::query(
        "INSERT INTO bookings (
            id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
            rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
            start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
            color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
            route_vi, route_ja, route_en, mail_sent, gps_service_km,
            actual_pickup_time, actual_dropoff_time, odo_start_km, odo_end_km
         ) VALUES
         ('BK-OP-TD-C02-1', 'BK-2612-0211', 'BR-01', 'C02', 'CP-01', 'U-AP01',
          'SHARED', 0, 'Phạm Thu Hà', '0908889999', 'ha.pham@sakura-vn.co.jp', 'vi',
          ?, ?, '08:30', '10:15', 7, 'D02', 'V02',
          'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '',
          'VP Sakura Kim Mã → KCN Thăng Long → Kim Mã',
          'キムマー → タンロン工業団地 → キムマー',
          'Kim Ma → Thang Long IP → Kim Ma',
          1, 34.0, '08:30', '10:12', 31800, 31834),
         ('BK-OP-TD-C02-2', 'BK-2612-0212', 'BR-01', 'C02', 'CP-01', 'U-TRANG01',
          'SHARED', 0, 'Lê Thu Trang', '0905112233', 'trang.le@sakura-vn.co.jp', 'vi',
          ?, ?, '11:00', '12:30', 7, 'D02', 'V02',
          'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '',
          'VP Sakura Kim Mã → Đối tác Cầu Giấy → Kim Mã',
          'キムマー → カウザイ取引先 → キムマー',
          'Kim Ma → Cau Giay Partner → Kim Ma',
          1, 22.0, '11:00', '12:25', 31834, 31856),
         ('BK-OP-TD-C02-3', 'BK-2612-0217', 'BR-01', 'C02', 'CP-01', 'U-AP01',
          'SHARED', 0, 'Phạm Thu Hà', '0908889999', 'ha.pham@sakura-vn.co.jp', 'vi',
          ?, ?, '14:00', '16:30', 7, 'D02', 'V02',
          'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0, '',
          'VP Sakura Kim Mã → Khu CNC Hòa Lạc',
          'キムマー → ホアラックハイテクパーク',
          'Kim Ma → Hoa Lac Hi-Tech Park',
          1, 36.0, '', '', 0, 0),
         ('BK-OP-NX-C02-P', 'BK-2612-0213', 'BR-01', 'C02', 'CP-01', 'U-TRANG01',
          'SHARED', 0, 'Lê Thu Trang', '0905112233', 'trang.le@sakura-vn.co.jp', 'vi',
          ?, ?, '09:00', '11:30', 7, 'D02', 'V02',
          'YELLOW', 'PENDING_CORP', 'WAITING', 'INVOICE', 0, '',
          'VP Sakura Kim Mã → KCN Đồng Văn III (Chờ TP Hành chính duyệt)',
          'キムマー → ドンバンIII工業団地（総務承認待ち）',
          'Kim Ma → Dong Van III IP (Awaiting GA Approval)',
          0, 0.0, '', '', 0, 0),
         ('BK-OP-TD-C04-1', 'BK-2612-0214', 'BR-02', 'C04', 'CP-03', 'U-C04',
          'SPOT', 0, 'Đoàn FJF (Mr. Murakami)', '0905554444', 'yamada@fjf-hp.co.jp', 'ja',
          ?, ?, '13:00', '17:30', 7, 'D06', 'V06',
          'GREEN', 'CONFIRMED', 'ONBOARD', 'INVOICE', 3200000, '✈️ VN311 · 13:40 · Bảng đón: MURAKAMI',
          'Sân bay Nội Bài T2 → Khách sạn Nikko Hải Phòng',
          'ノイバイ空港T2 → ホテル・ニッコー・ハイフォン',
          'Noi Bai Airport T2 → Hotel Nikko Hai Phong',
          1, 120.0, '13:45', '', 41418, 0),
         ('BK-OP-NX-DRF-1', 'BK-2612-0215', 'BR-01', 'C04', 'CP-03', 'U-C04',
          'SPOT', 0, 'OMORI KAISOTEN — Mr. Morita', '0905554444', 'yamada@fjf-hp.co.jp', 'ja',
          ?, ?, '09:00', '17:00', 7, NULL, NULL,
          'YELLOW', 'DRAFT', 'WAITING', 'CASH', 2500000, '✈️ JL751 · Chờ điều phối xếp xe 7 chỗ',
          'Sân bay Nội Bài T2 → Azumaya Linh Lang → KCN Thăng Long',
          'ノイバイ空港T2 → アズマヤ霊郎 → タンロン工業団地',
          'Noi Bai T2 → Azumaya Linh Lang → Thang Long IP',
          0, 0.0, '', '', 0, 0),
         ('BK-OP-NX-DRF-2', 'BK-2612-0216', 'BR-01', NULL, 'CP-05', 'U-SP02',
          'WALKIN', 1, 'Nguyễn Minh Đức', '0989234567', 'duc.nguyen@gmail.com', 'vi',
          ?, ?, '08:00', '17:30', 7, NULL, NULL,
          'KEEP', 'DRAFT', 'WAITING', 'CASH', 2800000, '',
          'Cầu Giấy → Sân Golf Tam Đảo → Cầu Giấy (Giữ chỗ chờ chốt xe)',
          'カウザイ → タムダオゴルフ場 往復',
          'Cau Giay → Tam Dao Golf Resort Round-trip',
          0, 0.0, '', '', 0, 0)",
    )
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&need_sub_iso)
    .bind(&need_sub_iso)
    .bind(&today_str)
    .bind(&today_str)
    .bind(&need_sub_iso)
    .bind(&need_sub_iso)
    .bind(&moff_future_iso)
    .bind(&moff_future_iso)
    .execute(pool)
    .await?;

    let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(pool, "V02", &today_str, "D02").await;

    // Update `booking_sequences` cleanly above `0250` for current & next month so newly created bookings never collide
    let cur_yymm = today.format("%y%m").to_string();
    let next_m_date = NaiveDate::from_ymd_opt(
        if today.month() == 12 { today.year() + 1 } else { today.year() },
        if today.month() == 12 { 1 } else { today.month() + 1 },
        1,
    )
    .unwrap_or(today);
    let next_yymm = next_m_date.format("%y%m").to_string();
    for yymm in [&cur_yymm, &next_yymm] {
        for pfx in ["CT", "BK"] {
            crate::db::query(
                "INSERT INTO booking_sequences (prefix, yymm, last_seq)
                 VALUES (?, ?, 300)
                 ON CONFLICT (prefix, yymm) DO UPDATE SET last_seq = GREATEST(booking_sequences.last_seq, 300)",
            )
            .bind(pfx)
            .bind(yymm)
            .execute(pool)
            .await?;
        }
    }

    // 9. Sync 1:1 `customer_calendar_schedules`, Morning Baselines/Check-ins, 3-Party Chat Rooms & Notifications
    let _ = crate::routes::calendar::heal_unlinked_calendar_schedules(pool, &today_str, true).await;
    let _ = crate::routes::operations::ensure_operational_checkins_and_morning_alerts(pool, &today_str).await;

    crate::db::query(
        "INSERT INTO chat_rooms (
            id, room_type, booking_id, customer_account_id, driver_id,
            customer_label, driver_label, booking_no_label, plate_no_label,
            title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu
         ) VALUES
         ('ROOM-OP-C01', 'TRIP_GROUP', 'BK-OP-TD-C01-3', 'U-C01', 'D01',
          'Tanaka Kenji', 'Nguyễn Văn Hùng', '', '29LD-321.10',
          'Tanaka Kenji · TX Nguyễn Văn Hùng · Admin',
          '田中健二様 · 運転手 グエン・バン・フン · Admin',
          'Tanaka Kenji · Driver Nguyen Van Hung · Admin',
          'Nhóm 3 bên · Xe 29LD-321.10',
          '3者グループ · 車両 29LD-321.10',
          '3-Party Group · Vehicle 29LD-321.10', 0),
         ('ROOM-OP-C02-TRANG', 'TRIP_GROUP', 'BK-OP-TD-C02-2', 'U-TRANG01', 'D02',
          'Lê Thu Trang', 'Phó Đức Trung', '', '29E-897.27',
          'Lê Thu Trang · TX Phó Đức Trung · Admin',
          'レ・トゥ・チャン · 運転手 フォー・ドゥック・チュン · Admin',
          'Le Thu Trang · Driver Pho Duc Trung · Admin',
          'Nhóm 3 bên · Xe chung 29E-897.27',
          '3者グループ · 共有車 29E-897.27',
          '3-Party Group · Shared Car 29E-897.27', 0),
         ('ROOM-OP-CUS-ADM', 'CUS_ADMIN', 'BK-OP-TD-C01-3', 'U-C01', NULL,
          'Tanaka Kenji', '', '', '29LD-321.10',
          'Tanaka Kenji ↔ Điều hành NORI',
          '田中健二様 ↔ NORI配車デスク',
          'Tanaka Kenji ↔ NORI Dispatch',
          'Sakura Electronics VN', 'Sakura Electronics VN', 'Sakura Electronics VN', 0),
         ('ROOM-OP-DRV-ADM', 'DRV_ADMIN', 'BK-OP-TD-C01-3', NULL, 'D01',
          '', 'Nguyễn Văn Hùng', '', '29LD-321.10',
          'TX Nguyễn Văn Hùng ↔ Điều hành NORI',
          '運転手 グエン・バン・フン ↔ NORI配車デスク',
          'Driver Nguyen Van Hung ↔ NORI Dispatch',
          '29LD-321.10 · Hà Nội', '29LD-321.10 · ハノイ', '29LD-321.10 · Hanoi', 0)",
    )
    .execute(pool)
    .await?;

    let msg_ts_1 = format!("{}T00:15:00+00:00", today_str);
    let msg_ts_2 = format!("{}T00:16:00+00:00", today_str);
    crate::db::query(
        "INSERT INTO chat_messages (id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at)
         VALUES
         ('CM-OP-01', 'ROOM-OP-C01', 'U-C01', 'CUS', 'Tanaka Kenji', 'ja',
          'おはようございます。午後14:00のノイバイT2迎えもよろしくお願いします。', ?),
         ('CM-OP-02', 'ROOM-OP-C01', 'DRV-ACC-01', 'DRV', 'Nguyễn Văn Hùng', 'vi',
          'Dạ vâng anh Tanaka! Em đã hoàn thành 2 chặng sáng và đang trực đón anh lúc 14:00 tại Nhà ga T2 ạ.', ?)",
    )
    .bind(&msg_ts_1)
    .bind(&msg_ts_2)
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO chat_message_translations (message_id, lang, translated_text)
         VALUES
         ('CM-OP-01', 'vi', 'Chào buổi sáng. Nhờ anh chuẩn bị đón chuyến 14:00 chiều nay tại Nội Bài T2 nhé.'),
         ('CM-OP-01', 'en', 'Good morning. Please also stand by for the 14:00 pickup at Noi Bai T2 this afternoon.'),
         ('CM-OP-02', 'ja', 'かしこまりました、田中様！午前の2便を完了し、14:00にノイバイT2でお迎え待機しております。'),
         ('CM-OP-02', 'en', 'Understood, Mr. Tanaka! I completed the 2 morning legs and am ready for your 14:00 T2 pickup.')",
    )
    .execute(pool)
    .await?;

    let _ = crate::routes::chat::consolidate_chat_rooms_by_participants(pool).await;

    // Clean, actionable Web Notifications
    crate::db::query(
        "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key, is_read)
         VALUES
         ('NTF-OP-01', 'SUB_REMINDER',
          'Cần gán xe / lái xe BU thay thế cho HĐ C03 Keihin',
          '契約C03（Keihin）代車・代務運転手（BU）手配要',
          'Substitute vehicle/driver (BU) needed for Contract C03 Keihin',
          ?, '車両V03整備・運転手休暇のため代車BUの割当が必要です。', 'Vehicle V03 under repair & driver on leave — assign BU.',
          '/dispatch', 'SUB:C03', 0),
         ('NTF-OP-02', 'NEW_BOOKING',
          '2 yêu cầu đặt xe mới chờ điều phối xếp xe (BK-2612-0215, 0216)',
          '新規配車リクエスト2件（車両未割当）',
          '2 new draft bookings awaiting vehicle assignment',
          'OMORI KAISOTEN (Nội Bài T2) & Nguyễn Minh Đức (Tam Đảo) đang chờ xếp xe.',
          'OMORI KAISOTEN・個人顧客の配車割当待ち。',
          'OMORI KAISOTEN & Nguyen Minh Duc awaiting vehicle dispatch.',
          '/dispatch', 'BOOKING:BK-OP-NX-DRF-1', 0),
         ('NTF-OP-03', 'MONTHLY_OFF',
          'Khách Canon báo nghỉ xe tháng — Mở 29LD-320.00 vào quỹ xe trống',
          'キヤノン月極運休連絡 — 29LD-320.00 空き車両開放',
          'Canon monthly-off reported — 29LD-320.00 released to available pool',
          ?, '10人乗りVIP車両が他便へ配車可能です。', '10-seat VIP van available for spot/BU dispatch.',
          '/dispatch', 'MOFF:C05', 0)",
    )
    .bind(format!(
        "Xe 29LD-322.04 bảo dưỡng phanh & TX Trần Quốc Bảo nghỉ phép ngày {} — cần gán BU.",
        need_sub_iso
    ))
    .bind(format!(
        "Xe Ford Transit VIP 29LD-320.00 sẵn sàng nhận chuyến lẻ / BU ngày {}.",
        moff_future_iso
    ))
    .execute(pool)
    .await?;

    // Sync final `current_odo_km` on all active vehicles to MAX recorded ODO
    let _ = crate::db::query(
        "UPDATE vehicles v
         SET current_odo_km = GREATEST(
             v.current_odo_km,
             COALESCE((SELECT MAX(r.odo_end_km) FROM driver_daily_working_reports r WHERE r.vehicle_id = v.id), 0),
             COALESCE((SELECT MAX(b.odo_end_km) FROM bookings b WHERE b.vehicle_id = v.id AND b.status NOT IN ('CANCELLED', 'REJECTED')), 0)
         )",
    )
    .execute(pool)
    .await;

    state.invalidate_fixed_months_cache();
    crate::routes::operations::invalidate_operations_cache();
    crate::routes::billing_reports_views::invalidate_billing_seed_cache();
    if let Ok(mut guard) = state.last_live_seeded_date.lock() {
        *guard = today_str.clone();
    }

    let _ = state.ws_tx.send(WsEvent::DatabaseReset {
        today: today_str.clone(),
    });

    // Return clean summary statistics for verification
    let master_accounts: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM accounts").fetch_one(pool).await.unwrap_or(0);
    let master_customers: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM customer_profiles").fetch_one(pool).await.unwrap_or(0);
    let master_drivers: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM driver_profiles").fetch_one(pool).await.unwrap_or(0);
    let master_vehicles: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM vehicles").fetch_one(pool).await.unwrap_or(0);
    let total_contracts: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM contracts").fetch_one(pool).await.unwrap_or(0);
    let total_bookings: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM bookings").fetch_one(pool).await.unwrap_or(0);
    let done_bookings: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM bookings WHERE trip_step = 'DONE'").fetch_one(pool).await.unwrap_or(0);
    let active_bookings: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM bookings WHERE trip_step != 'DONE' AND status NOT IN ('CANCELLED', 'REJECTED')").fetch_one(pool).await.unwrap_or(0);
    let daily_reports: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM driver_daily_working_reports").fetch_one(pool).await.unwrap_or(0);

    let _ = prev_weekday_on_or_before(today);

    Ok(json!({
        "seed_mode": CLEAN_OPERATIONAL_SEED_VAL,
        "today": today_str,
        "bu_swap_demo_date": bu_swap_iso,
        "need_sub_demo_date": need_sub_iso,
        "monthly_off_demo_date": moff_future_iso,
        "preserved_masters": {
            "accounts": master_accounts,
            "customer_profiles": master_customers,
            "driver_profiles": master_drivers,
            "vehicles": master_vehicles,
        },
        "seeded_operational": {
            "contracts": total_contracts,
            "bookings_total": total_bookings,
            "bookings_done": done_bookings,
            "bookings_dispatched_or_pending": active_bookings,
            "driver_daily_working_reports": daily_reports,
        }
    }))
}

/// Idempotently ensures the 4 Mobile Demo Login Accounts (`U-AP01` R03 Phạm Thu Hà,
/// `U-C01` R04 Tanaka Kenji, `D01` R02 Nguyễn Văn Hùng, `D02` R02 Phó Đức Trung)
/// always have accurate, active, 100% non-overlapping schedules on `today_iso`
/// (even as calendar days roll forward automatically in `CLEAN_V2` live mode).
pub async fn ensure_clean_demo_accounts_today(
    pool: &PgPool,
    today_iso: &str,
) -> Result<(), ApiError> {
    let Ok(today) = NaiveDate::parse_from_str(today_iso, "%Y-%m-%d") else {
        return Ok(());
    };
    let ymd = today.format("%Y%m%d").to_string();
    let yymm = today.format("%y%m").to_string();
    let dd = today.format("%d").to_string();
    let next_wday_iso = next_weekday_on_or_after(today + Duration::days(1))
        .format("%Y-%m-%d")
        .to_string();

    // 1. Ensure demo vehicles V01/V02 and drivers D01/D02 are never blocked by stale maintenance/leave on today
    let _ = crate::db::query(
        "DELETE FROM driver_leave_periods
         WHERE driver_id IN ('D01', 'D02') AND from_date <= ? AND to_date >= ?",
    )
    .bind(today_iso)
    .bind(today_iso)
    .execute(pool)
    .await;
    let _ = crate::db::query(
        "DELETE FROM vehicle_maintenance_periods
         WHERE vehicle_id IN ('V01', 'V02') AND from_date <= ? AND to_date >= ?",
    )
    .bind(today_iso)
    .bind(today_iso)
    .execute(pool)
    .await;

    let enc_tanaka_ph = crate::domain::crypto_vault::encrypt_phone("0901234567")
        .unwrap_or_else(|_| "0901234567".to_string());
    let enc_ha_ph = crate::domain::crypto_vault::encrypt_phone("0908889999")
        .unwrap_or_else(|_| "0908889999".to_string());
    let enc_trang_ph = crate::domain::crypto_vault::encrypt_phone("0905112233")
        .unwrap_or_else(|_| "0905112233".to_string());

    // 2. Roll any pending corporate approval demo request (`BK-OP-NX-C02-P`) that landed on <= today
    //    forward to `next_wday_iso` (`09:00–11:30`) so it NEVER collides with today's D02/V02 trips
    //    and remains ready for R03 Phạm Thu Hà to approve cleanly!
    let _ = crate::db::query(
        "UPDATE bookings
         SET start_date = ?, end_date = ?, start_time = '09:00', end_time = '11:30'
         WHERE id = 'BK-OP-NX-C02-P' AND status = 'PENDING_CORP' AND start_date <= ?",
    )
    .bind(&next_wday_iso)
    .bind(&next_wday_iso)
    .bind(today_iso)
    .execute(pool)
    .await;
    let _ = crate::db::query(
        "UPDATE customer_calendar_schedules
         SET schedule_date = ?, start_time = '09:00', end_time = '11:30'
         WHERE linked_booking_id = 'BK-OP-NX-C02-P' AND schedule_date <= ?",
    )
    .bind(&next_wday_iso)
    .bind(today_iso)
    .execute(pool)
    .await;

    // 3. Pair #1 (`C01` FIXED: Customer `U-C01` Tanaka Kenji ⇄ Driver `D01` Nguyễn Văn Hùng · `V01`)
    let c1_demo_id = format!("BK-DM-{}-C1-1", ymd);
    let has_c1_multi: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM bookings WHERE start_date = ? AND (id = ? OR id = 'BK-OP-TD-C01-1')",
    )
    .bind(today_iso)
    .bind(&c1_demo_id)
    .fetch_one(pool)
    .await
    .unwrap_or(0);

    if has_c1_multi == 0 {
        // Delete ONLY untouched single all-day 07:30-17:30 FIXED auto-generated placeholder on C01 today
        let _ = crate::db::query(
            "DELETE FROM customer_calendar_schedules
             WHERE linked_booking_id IN (
                 SELECT id FROM bookings
                 WHERE contract_id = 'C01' AND start_date = ?
                   AND start_time = '07:30' AND end_time = '17:30'
                   AND COALESCE(odo_start_km, 0) = 0
             )",
        )
        .bind(today_iso)
        .execute(pool)
        .await;
        let _ = crate::db::query(
            "DELETE FROM bookings
             WHERE contract_id = 'C01' AND start_date = ?
               AND start_time = '07:30' AND end_time = '17:30'
               AND COALESCE(odo_start_km, 0) = 0",
        )
        .bind(today_iso)
        .execute(pool)
        .await;

        let existing_d01_today: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE start_date = ? AND status NOT IN ('CANCELLED', 'REJECTED')
               AND (driver_id = 'D01' OR vehicle_id = 'V01' OR requester_account_id = 'U-C01')",
        )
        .bind(today_iso)
        .fetch_one(pool)
        .await
        .unwrap_or(0);

        if existing_d01_today == 0 {
            let v01_base_odo: i64 = crate::db::query_scalar(
                "SELECT GREATEST(
                    COALESCE((SELECT current_odo_km FROM vehicles WHERE id = 'V01'), 45200),
                    COALESCE((SELECT MAX(odo_end_km) FROM bookings WHERE vehicle_id = 'V01' AND start_date < ?), 45200),
                    45200
                 )",
            )
            .bind(today_iso)
            .fetch_one(pool)
            .await
            .unwrap_or(45200);

            let _ = crate::db::query(
                "INSERT INTO bookings (
                    id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                    rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                    start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
                    color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info,
                    route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km,
                    actual_pickup_time, actual_dropoff_time, actual_pickup_location, actual_dropoff_location,
                    odo_start_km, odo_end_km, parking_toll_fee_vnd, acv_airport_fee_vnd
                 ) VALUES
                 (?, ?, 'BR-01', 'C01', 'CP-01', 'U-C01', 'FIXED', 0, 'Tanaka Kenji', ?, 'tanaka@sakura-vn.co.jp', 'ja',
                  ?, ?, '07:30', '08:45', 5, 'D01', 'V01', 'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '',
                  'Myrcella Đào Tấn → Nhà máy Sakura KCN Thăng Long',
                  'ダオタン → タンロン工業団地サクラ工場',
                  'Myrcella Dao Tan → Sakura Factory Thang Long IP',
                  'https://maps.google.com/?q=KCN+Thang+Long+Hanoi', 1, 24.0,
                  '07:30', '08:38', 'Myrcella Đào Tấn, Ba Đình', 'Cổng A KCN Thăng Long', ?, ?, 0, 0),
                 (?, ?, 'BR-01', 'C01', 'CP-01', 'U-C01', 'FIXED', 0, 'Tanaka Kenji', ?, 'tanaka@sakura-vn.co.jp', 'ja',
                  ?, ?, '10:00', '11:30', 5, 'D01', 'V01', 'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0, '✈️ Tiễn đối tác ra Nội Bài T2',
                  'KCN Thăng Long → Sân bay Nội Bài T2',
                  'タンロン工業団地 → ノイバイ国際空港T2',
                  'Thang Long IP → Noi Bai International Airport T2',
                  'https://maps.google.com/?q=Noi+Bai+International+Airport+T2', 1, 22.0,
                  '10:00', '11:20', 'Cổng A KCN Thăng Long', 'Sảnh đi Nhà ga T2 Nội Bài', ?, ?, 0, 15000),
                 (?, ?, 'BR-01', 'C01', 'CP-01', 'U-C01', 'FIXED', 0, 'Tanaka Kenji', ?, 'tanaka@sakura-vn.co.jp', 'ja',
                  ?, ?, '14:00', '15:30', 5, 'D01', 'V01', 'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0, '',
                  'Sân bay Nội Bài T2 → Lotte Center Đào Tấn',
                  'ノイバイ国際空港T2 → ロッテセンター・ダオタン',
                  'Noi Bai Airport T2 → Lotte Center Dao Tan',
                  'https://maps.google.com/?q=Lotte+Center+Hanoi', 1, 28.0,
                  '', '', '', '', 0, 0, 0, 0),
                 (?, ?, 'BR-01', 'C01', 'CP-01', 'U-C01', 'FIXED', 0, 'Tanaka Kenji', ?, 'tanaka@sakura-vn.co.jp', 'ja',
                  ?, ?, '16:45', '17:45', 5, 'D01', 'V01', 'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0, '',
                  'Lotte Center Đào Tấn → Myrcella Đào Tấn',
                  'ロッテセンター → ミルセラ・ダオタン',
                  'Lotte Center → Myrcella Dao Tan',
                  'https://maps.google.com/?q=Dao+Tan+Ba+Dinh+Hanoi', 1, 6.0,
                  '', '', '', '', 0, 0, 0, 0)
                 ON CONFLICT (id) DO NOTHING",
            )
            .bind(&c1_demo_id)
            .bind(format!("CT-{}-{}51", yymm, dd))
            .bind(&enc_tanaka_ph)
            .bind(today_iso)
            .bind(today_iso)
            .bind(v01_base_odo)
            .bind(v01_base_odo + 24)
            .bind(format!("BK-DM-{}-C1-2", ymd))
            .bind(format!("CT-{}-{}52", yymm, dd))
            .bind(&enc_tanaka_ph)
            .bind(today_iso)
            .bind(today_iso)
            .bind(v01_base_odo + 24)
            .bind(v01_base_odo + 46)
            .bind(format!("BK-DM-{}-C1-3", ymd))
            .bind(format!("CT-{}-{}53", yymm, dd))
            .bind(&enc_tanaka_ph)
            .bind(today_iso)
            .bind(today_iso)
            .bind(format!("BK-DM-{}-C1-4", ymd))
            .bind(format!("CT-{}-{}54", yymm, dd))
            .bind(&enc_tanaka_ph)
            .bind(today_iso)
            .bind(today_iso)
            .execute(pool)
            .await;

            let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(
                pool, "V01", today_iso, "D01",
            )
            .await;
        }
    }

    // 4. Pair #2 (`C02` SHARED: Manager `U-AP01` Phạm Thu Hà & Staff `U-TRANG01` ⇄ Driver `D02` Phó Đức Trung · `V02`)
    let c2_demo_id = format!("BK-DM-{}-C2-1", ymd);
    let existing_d02_today: i64 = crate::db::query_scalar(
        "SELECT COUNT(*) FROM bookings
         WHERE start_date = ? AND status NOT IN ('CANCELLED', 'REJECTED')
           AND (driver_id = 'D02' OR vehicle_id = 'V02' OR requester_account_id = 'U-AP01')",
    )
    .bind(today_iso)
    .fetch_one(pool)
    .await
    .unwrap_or(0);

    if existing_d02_today == 0 {
        let v02_base_odo: i64 = crate::db::query_scalar(
            "SELECT GREATEST(
                COALESCE((SELECT current_odo_km FROM vehicles WHERE id = 'V02'), 31800),
                COALESCE((SELECT MAX(odo_end_km) FROM bookings WHERE vehicle_id = 'V02' AND start_date < ?), 31800),
                31800
             )",
        )
        .bind(today_iso)
        .fetch_one(pool)
        .await
        .unwrap_or(31800);

        let _ = crate::db::query(
            "INSERT INTO bookings (
                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
                color_state, status, trip_step, payment_type, cash_amount_vnd,
                route_vi, route_ja, route_en, mail_sent, gps_service_km,
                actual_pickup_time, actual_dropoff_time, odo_start_km, odo_end_km
             ) VALUES
             (?, ?, 'BR-01', 'C02', 'CP-01', 'U-AP01', 'SHARED', 0, 'Phạm Thu Hà', ?, 'ha.pham@sakura-vn.co.jp', 'vi',
              ?, ?, '08:30', '10:15', 7, 'D02', 'V02', 'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0,
              'VP Sakura Kim Mã → KCN Thăng Long → Kim Mã',
              'キムマー → タンロン工業団地 → キムマー',
              'Kim Ma → Thang Long IP → Kim Ma',
              1, 34.0, '08:30', '10:12', ?, ?),
             (?, ?, 'BR-01', 'C02', 'CP-01', 'U-TRANG01', 'SHARED', 0, 'Lê Thu Trang', ?, 'trang.le@sakura-vn.co.jp', 'vi',
              ?, ?, '11:00', '12:30', 7, 'D02', 'V02', 'GREEN', 'CONFIRMED', 'DONE', 'INVOICE', 0,
              'VP Sakura Kim Mã → Đối tác Cầu Giấy → Kim Mã',
              'キムマー → カウザイ取引先 → キムマー',
              'Kim Ma → Cau Giay Partner → Kim Ma',
              1, 22.0, '11:00', '12:25', ?, ?),
             (?, ?, 'BR-01', 'C02', 'CP-01', 'U-AP01', 'SHARED', 0, 'Phạm Thu Hà', ?, 'ha.pham@sakura-vn.co.jp', 'vi',
              ?, ?, '14:00', '16:30', 7, 'D02', 'V02', 'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0,
              'VP Sakura Kim Mã → Khu CNC Hòa Lạc',
              'キムマー → ホアラックハイテクパーク',
              'Kim Ma → Hoa Lac Hi-Tech Park',
              1, 36.0, '', '', 0, 0)
             ON CONFLICT (id) DO NOTHING",
        )
        .bind(&c2_demo_id)
        .bind(format!("BK-{}-{}61", yymm, dd))
        .bind(&enc_ha_ph)
        .bind(today_iso)
        .bind(today_iso)
        .bind(v02_base_odo)
        .bind(v02_base_odo + 34)
        .bind(format!("BK-DM-{}-C2-2", ymd))
        .bind(format!("BK-{}-{}62", yymm, dd))
        .bind(&enc_trang_ph)
        .bind(today_iso)
        .bind(today_iso)
        .bind(v02_base_odo + 34)
        .bind(v02_base_odo + 56)
        .bind(format!("BK-DM-{}-C2-3", ymd))
        .bind(format!("BK-{}-{}63", yymm, dd))
        .bind(&enc_ha_ph)
        .bind(today_iso)
        .bind(today_iso)
        .execute(pool)
        .await;

        let _ = crate::routes::billing_reports::sync_vehicle_day_report_from_bookings(
            pool, "V02", today_iso, "D02",
        )
        .await;

        let _ = crate::db::query(
            "INSERT INTO chat_rooms (
                id, room_type, booking_id, customer_account_id, driver_id,
                customer_label, driver_label, booking_no_label, plate_no_label,
                title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu
             ) VALUES (
                'ROOM-OP-C02-HA', 'TRIP_GROUP', ?, 'U-AP01', 'D02',
                'Phạm Thu Hà', 'Phó Đức Trung', '', '29E-897.27',
                'Phạm Thu Hà · TX Phó Đức Trung · Admin',
                'ファム・トゥ・ハー · 運転手 フォー・ドゥック・チュン · Admin',
                'Pham Thu Ha · Driver Pho Duc Trung · Admin',
                'Nhóm 3 bên · Xe chung 29E-897.27',
                '3者グループ · 共有車 29E-897.27',
                '3-Party Group · Shared Car 29E-897.27', 0
             ) ON CONFLICT (id) DO NOTHING",
        )
        .bind(format!("BK-DM-{}-C2-3", ymd))
        .execute(pool)
        .await;
    }

    // Normalize any unstarted seeded 14:00 afternoon demo trip that was previously pre-seeded as 'PICKUP'
    // back to 'WAITING' ("Nghỉ chờ") so drivers only enter 'PICKUP' after explicitly tapping "1. Bắt đầu đi đón".
    let _ = crate::db::query(
        "UPDATE bookings
         SET trip_step = 'WAITING'
         WHERE start_date = ?
           AND (id IN ('BK-OP-TD-C01-3', 'BK-OP-TD-C02-3')
                OR id LIKE 'BK-DM-%-C1-3'
                OR id LIKE 'BK-DM-%-C2-3'
                OR id LIKE 'BK-LIVE-%-D01-T3')
           AND trip_step = 'PICKUP'
           AND COALESCE(odo_start_km, 0) = 0
           AND COALESCE(actual_pickup_time, '') = ''",
    )
    .bind(today_iso)
    .execute(pool)
    .await;

    // 5. Clean any dangling calendar entries pointing to deleted bookings, then 1:1 heal & consolidate chat
    let _ = crate::db::query(
        "DELETE FROM customer_calendar_schedules
         WHERE linked_booking_id IS NOT NULL
           AND linked_booking_id != ''
           AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.id = customer_calendar_schedules.linked_booking_id)",
    )
    .execute(pool)
    .await;
    let _ = crate::routes::calendar::heal_unlinked_calendar_schedules(pool, today_iso, true).await;
    let _ = crate::routes::operations::ensure_operational_checkins_and_morning_alerts(pool, today_iso).await;
    let _ = crate::routes::chat::consolidate_chat_rooms_by_participants(pool).await;
    let _ = ensure_dispatch_special_cases_showcase(pool, today_iso).await;

    Ok(())
}

async fn pick_existing_id(pool: &PgPool, table: &str, candidates: &[&str]) -> Option<String> {
    for cand in candidates {
        let sql = format!("SELECT id FROM {} WHERE id = ? LIMIT 1", table);
        if let Ok(Some(found)) = crate::db::query_scalar::<_, String>(&sql)
            .bind(cand)
            .fetch_optional(pool)
            .await
        {
            return Some(found);
        }
    }
    None
}

/// Idempotently seeds non-destructive, Page-1-visible showcase data for all special dispatch states
/// (`Monthly-Off` customer off + Pool trip, `Driver Leave` full-day & half-day AM/PM, `Vehicle Maintenance`
/// Repair & Registry, `NEED_SUB` urgent replacement trip, `Inspection Expiring / Expired`, and `Warmup >= 5d`),
/// while keeping the 4 mobile demo login pairs (`D01/V01/U-C01` and `D02/V02/U-AP01`) 100% untouched.
pub async fn ensure_dispatch_special_cases_showcase(
    pool: &PgPool,
    today_iso: &str,
) -> Result<Value, ApiError> {
    let Ok(today) = NaiveDate::parse_from_str(today_iso, "%Y-%m-%d") else {
        return Ok(json!({ "seeded": false }));
    };

    let d_plus_1 = (today + Duration::days(1)).format("%Y-%m-%d").to_string();
    let d_plus_2 = (today + Duration::days(2)).format("%Y-%m-%d").to_string();
    let d_plus_3 = (today + Duration::days(3)).format("%Y-%m-%d").to_string();
    let d_plus_4 = (today + Duration::days(4)).format("%Y-%m-%d").to_string();
    let d_plus_5 = (today + Duration::days(5)).format("%Y-%m-%d").to_string();
    let d_plus_6 = (today + Duration::days(6)).format("%Y-%m-%d").to_string();

    // Clean only our own deterministic `*-SP-SHOW-*` rows first so rolling dates stay crisp and never pile up
    let _ = crate::db::query("DELETE FROM customer_calendar_schedules WHERE linked_booking_id LIKE 'BK-SP-SHOW-%'")
        .execute(pool)
        .await;
    let _ = crate::db::query("DELETE FROM bookings WHERE id LIKE 'BK-SP-SHOW-%'")
        .execute(pool)
        .await;
    let _ = crate::db::query("DELETE FROM vehicle_maintenance_periods WHERE id LIKE 'MT-SP-SHOW-%'")
        .execute(pool)
        .await;
    let _ = crate::db::query("DELETE FROM driver_leave_periods WHERE id LIKE 'LV-SP-SHOW-%'")
        .execute(pool)
        .await;
    let _ = crate::db::query("DELETE FROM monthly_off_schedules WHERE id LIKE 'MO-SP-SHOW-%'")
        .execute(pool)
        .await;
    let _ = crate::db::query("DELETE FROM vehicle_warmup_schedules WHERE id LIKE 'WU-SP-SHOW-%'")
        .execute(pool)
        .await;

    let enc_demo_ph = crate::domain::crypto_vault::encrypt_phone("0904668899")
        .unwrap_or_else(|_| "0904668899".to_string());

    // 1. Vehicle Maintenance (`REPAIR` 2-day block) on free Page-1 vehicle (`V32` -> fallback `V03`)
    let maint_repair_veh = pick_existing_id(pool, "vehicles", &["V32", "V03"]).await;
    if let Some(ref vid) = maint_repair_veh {
        let busy: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE vehicle_id = ? AND status NOT IN ('CANCELLED', 'REJECTED')
               AND NOT (end_date < ? OR start_date > ?)",
        )
        .bind(vid)
        .bind(&d_plus_1)
        .bind(&d_plus_2)
        .fetch_one(pool)
        .await
        .unwrap_or(0);
        if busy == 0 {
            let _ = crate::db::query(
                "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
                 VALUES ('MT-SP-SHOW-01', ?, 'REPAIR', ?, ?, 'Bảo dưỡng hệ thống phanh & thay dầu định kỳ 40,000 km')
                 ON CONFLICT (id) DO UPDATE SET vehicle_id = EXCLUDED.vehicle_id, from_date = EXCLUDED.from_date, to_date = EXCLUDED.to_date",
            )
            .bind(vid)
            .bind(&d_plus_1)
            .bind(&d_plus_2)
            .execute(pool)
            .await;
        }
    }

    // 2. Vehicle Maintenance (`REGISTRY`) + Urgent `NEED_SUB` Booking on free Page-1 vehicle (`V31` -> fallback `V05`)
    let maint_reg_veh = pick_existing_id(pool, "vehicles", &["V31", "V05"]).await;
    let spot_cus = pick_existing_id(pool, "customer_profiles", &["CP-46", "CP-03", "CP-02"]).await;
    let full_leave_drv = pick_existing_id(pool, "driver_profiles", &["D31", "D03"]).await;
    if let (Some(ref vid), Some(ref cpid)) = (&maint_reg_veh, &spot_cus) {
        let busy: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE vehicle_id = ? AND status NOT IN ('CANCELLED', 'REJECTED')
               AND start_date <= ? AND end_date >= ?",
        )
        .bind(vid)
        .bind(&d_plus_3)
        .bind(&d_plus_3)
        .fetch_one(pool)
        .await
        .unwrap_or(0);
        if busy == 0 {
            let _ = crate::db::query(
                "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
                 VALUES ('MT-SP-SHOW-02', ?, 'REGISTRY', ?, ?, 'Đưa xe đi kiểm định kỹ thuật & bảo dưỡng điều hòa')
                 ON CONFLICT (id) DO UPDATE SET vehicle_id = EXCLUDED.vehicle_id, from_date = EXCLUDED.from_date, to_date = EXCLUDED.to_date",
            )
            .bind(vid)
            .bind(&d_plus_3)
            .bind(&d_plus_3)
            .execute(pool)
            .await;

            let req_acc: Option<String> = crate::db::query_scalar(
                "SELECT id FROM accounts WHERE customer_profile_id = ? AND UPPER(status) = 'ACTIVE' ORDER BY role ASC LIMIT 1",
            )
            .bind(cpid)
            .fetch_optional(pool)
            .await
            .ok()
            .flatten();

            let pax_name: String = crate::db::query_scalar(
                "SELECT COALESCE((SELECT full_name FROM accounts WHERE id = ?), (SELECT name FROM customer_profiles WHERE id = ?), 'Khách Doanh nghiệp')",
            )
            .bind(req_acc.as_deref().unwrap_or(""))
            .bind(cpid)
            .fetch_one(pool)
            .await
            .unwrap_or_else(|_| "Khách Doanh nghiệp".to_string());

            let yymm = (today + Duration::days(3)).format("%y%m").to_string();
            let _ = crate::db::query(
                "INSERT INTO bookings (
                    id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                    rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                    start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
                    color_state, status, trip_step, payment_type, cash_amount_vnd,
                    route_vi, route_ja, route_en, maps_url, mail_sent
                 ) VALUES (
                    'BK-SP-SHOW-NEEDSUB', ?, 'BR-01', NULL, ?, ?,
                    'SPOT', 0, ?, ?, 'dispatch-demo@nori.vn', 'vi',
                    ?, ?, '08:00', '17:00', 7, ?, ?,
                    'YELLOW', 'NEED_SUB', 'WAITING', 'INVOICE', 0,
                    'Keangnam Phạm Hùng → KCN Thăng Long II (Xe vướng lịch bảo dưỡng — Cần đổi xe BU)',
                    'カンナム → 第2タンロン工業団地（車両整備のため代車手配要）',
                    'Keangnam → Thang Long II IP (Vehicle in maintenance — Needs Replacement)',
                    'https://www.google.com/maps/dir/?api=1&origin=Keangnam+Hanoi&destination=KCN+Thang+Long+II&travelmode=driving', 0
                 ) ON CONFLICT (id) DO NOTHING",
            )
            .bind(format!("BK-{}-9901", yymm))
            .bind(cpid)
            .bind(req_acc.as_deref())
            .bind(&pax_name)
            .bind(&enc_demo_ph)
            .bind(&d_plus_3)
            .bind(&d_plus_3)
            .bind(full_leave_drv.as_deref())
            .bind(vid)
            .execute(pool)
            .await;
        }
    }

    // 3. Full-Day Driver Leave (`ANNUAL · ALL` 2 days) on Page-1 driver (`D31` -> fallback `D03`)
    if let Some(ref did) = full_leave_drv {
        let busy: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE driver_id = ? AND status NOT IN ('CANCELLED', 'REJECTED', 'NEED_SUB')
               AND NOT (end_date < ? OR start_date > ?)",
        )
        .bind(did)
        .bind(&d_plus_1)
        .bind(&d_plus_2)
        .fetch_one(pool)
        .await
        .unwrap_or(0);
        if busy == 0 {
            let _ = crate::db::query(
                "INSERT INTO driver_leave_periods (id, driver_id, leave_type, session, from_date, to_date, note)
                 VALUES ('LV-SP-SHOW-01', ?, 'ANNUAL', 'ALL', ?, ?, 'Nghỉ phép năm giải quyết việc gia đình (Cả ngày)')
                 ON CONFLICT (id) DO UPDATE SET driver_id = EXCLUDED.driver_id, from_date = EXCLUDED.from_date, to_date = EXCLUDED.to_date",
            )
            .bind(did)
            .bind(&d_plus_1)
            .bind(&d_plus_2)
            .execute(pool)
            .await;
        }
    }

    // 4. Half-Day Morning Driver Leave (`SICK · AM 00:00–12:00`) + Valid Afternoon Trip (`13:30–17:30`) on `D29`/`V29`
    let half_am_drv = pick_existing_id(pool, "driver_profiles", &["D29", "D07"]).await;
    let half_am_veh = pick_existing_id(pool, "vehicles", &["V29", "V07"]).await;
    if let (Some(ref did), Some(ref vid), Some(ref cpid)) = (&half_am_drv, &half_am_veh, &spot_cus) {
        let busy: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE (driver_id = ? OR vehicle_id = ?)
               AND status NOT IN ('CANCELLED', 'REJECTED')
               AND start_date <= ? AND end_date >= ?",
        )
        .bind(did)
        .bind(vid)
        .bind(&d_plus_2)
        .bind(&d_plus_2)
        .fetch_one(pool)
        .await
        .unwrap_or(0);
        if busy == 0 {
            let _ = crate::db::query(
                "INSERT INTO driver_leave_periods (id, driver_id, leave_type, session, from_date, to_date, note)
                 VALUES ('LV-SP-SHOW-02', ?, 'SICK', 'AM', ?, ?, 'Xin nghỉ ca sáng (00:00–12:00) khám sức khỏe định kỳ · Ca chiều vẫn chạy bình thường')
                 ON CONFLICT (id) DO UPDATE SET driver_id = EXCLUDED.driver_id, from_date = EXCLUDED.from_date, to_date = EXCLUDED.to_date",
            )
            .bind(did)
            .bind(&d_plus_2)
            .bind(&d_plus_2)
            .execute(pool)
            .await;

            let yymm = (today + Duration::days(2)).format("%y%m").to_string();
            let _ = crate::db::query(
                "INSERT INTO bookings (
                    id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                    rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                    start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
                    color_state, status, trip_step, payment_type, cash_amount_vnd,
                    route_vi, route_ja, route_en, maps_url, mail_sent
                 ) VALUES (
                    'BK-SP-SHOW-PMTRIP', ?, 'BR-01', NULL, ?, NULL,
                    'SPOT', 1, 'Đoàn Kỹ sư Nhật (Ca chiều sau nghỉ phép sáng)', ?, 'guest-pm@nori.vn', 'vi',
                    ?, ?, '13:30', '17:30', 7, ?, ?,
                    'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0,
                    'Lotte Đào Tấn → KCN Quế Võ Bắc Ninh → Lotte Đào Tấn',
                    'ロッテセンター → クエボ工業団地 往復',
                    'Lotte Center → Que Vo IP Round-trip',
                    'https://www.google.com/maps/dir/?api=1&origin=Lotte+Center+Hanoi&destination=KCN+Que+Vo+Bac+Ninh&travelmode=driving', 1
                 ) ON CONFLICT (id) DO NOTHING",
            )
            .bind(format!("BK-{}-9902", yymm))
            .bind(cpid)
            .bind(&enc_demo_ph)
            .bind(&d_plus_2)
            .bind(&d_plus_2)
            .bind(did)
            .bind(vid)
            .execute(pool)
            .await;
        }
    }

    // 5. Half-Day Afternoon Driver Leave (`UNPAID · PM 12:00–23:59`) on `D28` (fallback `D08`)
    if let Some(ref did) = pick_existing_id(pool, "driver_profiles", &["D28", "D08"]).await {
        let busy: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE driver_id = ? AND status NOT IN ('CANCELLED', 'REJECTED')
               AND start_date <= ? AND end_date >= ?",
        )
        .bind(did)
        .bind(&d_plus_4)
        .bind(&d_plus_4)
        .fetch_one(pool)
        .await
        .unwrap_or(0);
        if busy == 0 {
            let _ = crate::db::query(
                "INSERT INTO driver_leave_periods (id, driver_id, leave_type, session, from_date, to_date, note)
                 VALUES ('LV-SP-SHOW-03', ?, 'PERSONAL', 'PM', ?, ?, 'Nghỉ việc riêng ca chiều (12:00–23:59) · Ca sáng vẫn sẵn sàng nhận chuyến')
                 ON CONFLICT (id) DO UPDATE SET driver_id = EXCLUDED.driver_id, from_date = EXCLUDED.from_date, to_date = EXCLUDED.to_date",
            )
            .bind(did)
            .bind(&d_plus_4)
            .bind(&d_plus_4)
            .execute(pool)
            .await;
        }
    }

    // 6. Customer Monthly-Off (`🏖️ Báo nghỉ xe tháng — Mở Pool`) on Page-1 FIXED contract (`V-777B7D` & `V30` -> fallback `V04`)
    for (mo_id, cand_vehs, target_day, spawn_pool_trip) in [
        ("MO-SP-SHOW-01", &["V-777B7D", "V04"][..], &d_plus_6, false),
        ("MO-SP-SHOW-02", &["V30", "V04"][..], &d_plus_5, true),
    ] {
        if let Some(vid) = pick_existing_id(pool, "vehicles", cand_vehs).await {
            if let Ok(Some(ct_row)) = crate::db::query(
                "SELECT id, paired_driver_id, customer_profile_id
                 FROM contracts
                 WHERE UPPER(rental_model) = 'FIXED' AND paired_vehicle_id = ?
                 ORDER BY id DESC LIMIT 1",
            )
            .bind(&vid)
            .fetch_optional(pool)
            .await
            {
                let ct_id: String = ct_row.get("id");
                let ct_did: Option<String> = ct_row.get("paired_driver_id");
                let ct_cpid: String = ct_row.get("customer_profile_id");
                let _ = crate::db::query(
                    "INSERT INTO monthly_off_schedules (id, contract_id, vehicle_id, driver_id, off_date, reported_by_account_id)
                     VALUES (?, ?, ?, ?, ?, 'U-ADM-01')
                     ON CONFLICT DO NOTHING",
                )
                .bind(mo_id)
                .bind(&ct_id)
                .bind(&vid)
                .bind(ct_did.as_deref())
                .bind(target_day)
                .execute(pool)
                .await;

                // Demonstrate borrowing a Monthly-Off car from MONTHLY_OFF_POOL for a different customer!
                if spawn_pool_trip {
                    let other_cus: Option<String> = crate::db::query_scalar(
                        "SELECT id FROM customer_profiles WHERE id != ? AND id IN ('CP-03', 'CP-46', 'CP-02') LIMIT 1",
                    )
                    .bind(&ct_cpid)
                    .fetch_optional(pool)
                    .await
                    .ok()
                    .flatten();
                    let non_fixed_busy: i64 = crate::db::query_scalar(
                        "SELECT COUNT(*) FROM bookings
                         WHERE vehicle_id = ? AND start_date <= ? AND end_date >= ?
                           AND UPPER(rental_type) != 'FIXED'
                           AND status NOT IN ('CANCELLED', 'REJECTED')",
                    )
                    .bind(&vid)
                    .bind(target_day)
                    .bind(target_day)
                    .fetch_one(pool)
                    .await
                    .unwrap_or(0);

                    if let (Some(ocp), Some(did), 0) = (other_cus, ct_did, non_fixed_busy) {
                        let yymm = (today + Duration::days(5)).format("%y%m").to_string();
                        let _ = crate::db::query(
                            "INSERT INTO bookings (
                                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                                start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id,
                                color_state, status, trip_step, payment_type, cash_amount_vnd,
                                route_vi, route_ja, route_en, maps_url, mail_sent
                             ) VALUES (
                                'BK-SP-SHOW-POOL', ?, 'BR-01', NULL, ?, NULL,
                                'SPOT', 1, 'Khách mượn xe từ Quỹ Nghỉ Tháng (Pool)', ?, 'pool-guest@nori.vn', 'vi',
                                ?, ?, '09:00', '16:00', 7, ?, ?,
                                'GREEN', 'CONFIRMED', 'WAITING', 'INVOICE', 0,
                                'Sân bay Nội Bài T2 → KCN Thăng Long (Điều từ xe cố định khách báo nghỉ)',
                                'ノイバイ空港T2 → タンロン工業団地（月極運休プール車両を活用）',
                                'Noi Bai T2 → Thang Long IP (Dispatched from Monthly-Off Pool)',
                                'https://www.google.com/maps/dir/?api=1&origin=Noi+Bai+Airport&destination=KCN+Thang+Long&travelmode=driving', 1
                             ) ON CONFLICT (id) DO NOTHING",
                        )
                        .bind(format!("BK-{}-9903", yymm))
                        .bind(&ocp)
                        .bind(&enc_demo_ph)
                        .bind(target_day)
                        .bind(target_day)
                        .bind(&did)
                        .bind(&vid)
                        .execute(pool)
                        .await;
                    }
                }
            }
        }
    }

    // 7. Vehicle Warmup (`idle_days = 6` >= 5 days) on spare Page-1 vehicle (`V28` -> fallback `V07`)
    if let Some(ref vid) = pick_existing_id(pool, "vehicles", &["V28", "V07"]).await {
        let busy: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE vehicle_id = ? AND status NOT IN ('CANCELLED', 'REJECTED')
               AND start_date >= ?",
        )
        .bind(vid)
        .bind(today_iso)
        .fetch_one(pool)
        .await
        .unwrap_or(0);
        if busy == 0 {
            let last_act = (today - Duration::days(6)).format("%Y-%m-%d").to_string();
            let _ = crate::db::query(
                "UPDATE vehicles SET idle_days = 6, last_active_date = ? WHERE id = ?",
            )
            .bind(&last_act)
            .bind(vid)
            .execute(pool)
            .await;

            let _ = crate::db::query(
                "INSERT INTO vehicle_warmup_schedules (id, vehicle_id, scheduled_date, created_by_account_id, note)
                 VALUES ('WU-SP-SHOW-01', ?, ?, 'U-ADM-01', 'Xe dự phòng đỗ >= 5 ngày — Lịch nổ máy bảo dưỡng ắc quy (Q-04)')
                 ON CONFLICT (id) DO UPDATE SET vehicle_id = EXCLUDED.vehicle_id, scheduled_date = EXCLUDED.scheduled_date",
            )
            .bind(vid)
            .bind(&d_plus_4)
            .execute(pool)
            .await;
        }
    }

    // 8. Vehicle Inspection Expiring Soon & Expired After `today + 3` on spare Page-1 vehicle (`V27` -> fallback `V09`)
    if let Some(ref vid) = pick_existing_id(pool, "vehicles", &["V27", "V09"]).await {
        let busy_after: i64 = crate::db::query_scalar(
            "SELECT COUNT(*) FROM bookings
             WHERE vehicle_id = ? AND status NOT IN ('CANCELLED', 'REJECTED')
               AND end_date > ?",
        )
        .bind(vid)
        .bind(&d_plus_3)
        .fetch_one(pool)
        .await
        .unwrap_or(0);
        if busy_after == 0 {
            let _ = crate::db::query(
                "UPDATE vehicles SET inspection_expiry_date = ? WHERE id = ?",
            )
            .bind(&d_plus_3)
            .bind(vid)
            .execute(pool)
            .await;
        }
    }

    Ok(json!({
        "seeded": true,
        "today": today_iso,
        "window": [today_iso, d_plus_6],
    }))
}
