use sqlx::PgPool;

use crate::{domain::validation::hash_password, error::ApiError};

pub async fn reset_and_reseed(pool: &PgPool) -> Result<(), ApiError> {
    crate::db::query(
        "TRUNCATE TABLE
            app_notifications,
            refresh_tokens,
            sub_reminders,
            email_outbox_logs,
            web_notifications,
            otp_verifications,
            chat_message_translations,
            chat_messages,
            chat_rooms,
            daily_mileage_settlements,
            monthly_off_schedules,
            bookings,
            booking_sequences,
            contract_assigned_accounts,
            contracts,
            driver_leave_periods,
            driver_profiles,
            vehicle_warmup_schedules,
            vehicle_maintenance_periods,
            vehicles,
            corporate_member_requests,
            accounts,
            customer_profiles,
            branches,
            system_configs
         CASCADE",
    )
    .execute(pool)
    .await?;
    seed_demo_data_if_empty(pool).await?;
    crate::seed_extended::ensure_extended_test_dataset(pool).await
}

pub async fn seed_demo_data_if_empty(pool: &PgPool) -> Result<(), ApiError> {
    let existing_branches: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM branches")
        .fetch_one(pool)
        .await?;
    if existing_branches > 0 {
        return Ok(());
    }

    // 1. System Configs (Open Issues Q-01..Q-04 & OTP security defaults)
    let configs = [
        ("turnaround_buffer_minutes", "0", "Q-02: Minimum buffer minutes between consecutive trips of same vehicle/driver"),
        ("vehicle_idle_threshold_days", "5", "Q-04: Idle days threshold before engine warm-up warning"),
        ("default_daily_km_limit", "100", "Q-01: Default daily km allowance"),
        ("otp_expire_minutes", "5", "BR-AUTH-01: OTP validity in minutes"),
        ("otp_cooldown_seconds", "60", "BR-AUTH-01: Minimum seconds before OTP resend"),
        ("otp_max_attempts", "5", "BR-AUTH-01: Max failed attempts before OTP auto-invalidation"),
    ];
    for (k, v, desc) in configs {
        crate::db::query("INSERT INTO system_configs (config_key, config_value, description) VALUES (?, ?, ?) ON CONFLICT DO NOTHING")
            .bind(k)
            .bind(v)
            .bind(desc)
            .execute(pool)
            .await?;
    }

    // 2. Dynamic Branches (BR-01..BR-03 with codes HN, HP, JS)
    let branches = [
        ("BR-01", "HN", "Chi nhánh Hà Nội", "ハノイ拠点", "Hanoi Branch", "Hà Nội & Miền Bắc", "ハノイ・北部", "Hanoi & North", "KCN Thăng Long, Đông Anh, Hà Nội", "Trần Minh Quân", "024-3888-1111", "ACTIVE"),
        ("BR-02", "HP", "Chi nhánh Hải Phòng", "ハイフォン拠点", "Hai Phong Branch", "Hải Phòng & Quảng Ninh", "ハイフォン・クアンニン", "Hai Phong & Quang Ninh", "KCN VSIP, Thủy Nguyên, Hải Phòng", "Nguyễn Quyết Chiến", "0225-3666-2222", "ACTIVE"),
        ("BR-03", "JS", "Đội xe Bus trường Nhật", "日本人学校バスチーム", "Japanese School Bus Team", "Tuyến Bus trường Nhật Hà Nội", "ハノイ日本人学校送迎", "Hanoi Japanese School Route", "Mỹ Đình, Nam Từ Liêm, Hà Nội", "Đỗ Duy Tưởng", "024-3888-3333", "ACTIVE"),
    ];
    for (id, code, nvi, nja, nen, rvi, rja, ren, addr, mgr, phone, st) in branches {
        crate::db::query(
            "INSERT INTO branches (id, code, name_vi, name_ja, name_en, region_vi, region_ja, region_en, address, manager_name, phone, status)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(code).bind(nvi).bind(nja).bind(nen)
        .bind(rvi).bind(rja).bind(ren).bind(addr).bind(mgr).bind(phone).bind(st)
        .execute(pool)
        .await?;
    }

    // 3. Customer Profiles (CP-01..CP-05 matching all 3 apps)
    let profiles = [
        (
            "CP-01", "CORP", "SAKURA-VN", "Sakura Electronics VN",
            "Phạm Thu Hà · 0908889999", "0908889999", "ha.pham@sakura-vn.co.jp",
            "KCN Thăng Long, Đông Anh, Hà Nội",
            "Xuất hóa đơn VAT cuối tháng, đối soát công nợ ngày 05 hàng tháng.",
            "1. Giữ điều hòa 25°C, tránh hướng gió lạnh trực tiếp.\n2. Mở cửa sau bên trái, chuẩn bị sẵn nước suối nhiệt độ phòng.\n3. Ưu tiên đi cầu Nhật Tân, hạn chế phanh gấp.",
            "1. エアコンは25℃設定（冷風の直当て厳禁）。\n2. 後部左ドアを開閉し、常温のミネラルウォーターを常備。\n3. ニャッタン橋ルート優先、急ブレーキ厳禁。",
            "1. Keep A/C at 25°C (avoid blowing cold air directly).\n2. Open rear-left door and keep room-temp bottled water ready.\n3. Prefer Nhat Tan Bridge route; avoid sudden braking.",
        ),
        (
            "CP-02", "CORP", "KEIHIN-VN", "Keihin Logistics VN",
            "Sato Hiroshi · 0906667777", "0906667777", "sato@keihin-vn.co.jp",
            "Lotte Center, Ba Đình, Hà Nội",
            "Khách hàng lâu năm, ưu tiên bố trí xe màu đen.",
            "1. Khách thường họp điện thoại trên xe, giữ không gian yên tĩnh.\n2. Đón đúng 07:55 tại sảnh chính tòa nhà Lotte Center.",
            "1. 車内で電話会議が多いため静粛を保つこと。\n2. 07:55厳守でロッテセンター正面ロビー待機。",
            "1. Passenger takes frequent phone meetings — keep cabin quiet.\n2. Wait at Lotte Center main lobby sharply at 07:55.",
        ),
        (
            "CP-03", "CORP", "FJF-HP", "FJF Hải Phòng",
            "Yamada Ken · 0905554444", "0905554444", "yamada@fjf-hp.co.jp",
            "KCN VSIP, Thủy Nguyên, Hải Phòng",
            "Thường đặt xe đưa đón đoàn chuyên gia tuyến Nội Bài – Hải Phòng.",
            "1. Cầm bảng đón tên đoàn tại cổng A1 Nhà ga T2 Nội Bài.\n2. Hỗ trợ xếp hành lý lớn, đi cao tốc 5B Hà Nội – Hải Phòng.",
            "1. ノイバイT2到着口A1でネームボード掲示。\n2. 大型荷物対応、ハノイ-ハイフォン高速5B号線利用。",
            "1. Hold printed name board at Noi Bai T2 Gate A1.\n2. Assist with large luggage; take Expressway 5B Hanoi–Hai Phong.",
        ),
        (
            "CP-04", "INDIVIDUAL", "IND-01", "Takahashi Mio",
            "0988123456 · mio.takahashi@gmail.com", "0988123456", "mio.takahashi@gmail.com",
            "Tây Hồ, Hà Nội",
            "",
            "", "", "",
        ),
        (
            "CP-05", "INDIVIDUAL", "IND-02", "Nguyễn Minh Đức",
            "0989234567 · duc.nguyen@gmail.com", "0989234567", "duc.nguyen@gmail.com",
            "Cầu Giấy, Hà Nội",
            "",
            "", "", "",
        ),
    ];
    for (id, ptype, code, name, contact, phone, email, addr, gnote, dn_vi, dn_ja, dn_en) in profiles {
        crate::db::query(
            "INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, email, address, general_note, driver_notes_vi, driver_notes_ja, driver_notes_en)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(ptype).bind(code).bind(name).bind(contact).bind(phone).bind(email).bind(addr)
        .bind(gnote).bind(dn_vi).bind(dn_ja).bind(dn_en)
        .execute(pool)
        .await?;
    }

    let pw_hash = hash_password("Nori@2026")?;

    // 4. Unified Accounts (R01..R05) — 100% globally unique login_id, phone, email
    let accounts: &[(&str, &str, Option<&str>, &str, &str, &str, Option<&str>, Option<&str>, &str, &str, &str, &str, &str, &str)] = &[
        // R01 Web Admins
        ("U-ST01", "R01", Some("ADMIN-01"), "0901000001", "admin@nori-car.vn", "Lê Hải Nam", Some("BR-01"), None, "Quản trị hệ thống", "Quản trị hệ thống", "システム管理", "System Admin", "vi", "ACTIVE"),
        ("U-ST02", "R01", Some("DISP-001"), "0901000002", "dispatch@nori-car.vn", "Trần Minh Quân", Some("BR-01"), None, "Điều phối Hà Nội", "Điều phối Hà Nội", "ハノイ配車管理", "Hanoi Dispatch Admin", "vi", "ACTIVE"),
        ("U-ST03", "R01", Some("ADMIN-HP"), "0901000003", "sales@nori-car.vn", "Nguyễn Lan Anh", Some("BR-02"), None, "Quản trị Hải Phòng", "Quản trị Hải Phòng", "ハイフォン管理", "Hai Phong Admin", "vi", "ACTIVE"),
        // R02 Drivers (D01..D08)
        ("DRV-ACC-01", "R02", None, "0912345678", "hung.driver@nori-car.vn", "Nguyễn Văn Hùng", Some("BR-01"), None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-02", "R02", None, "0913456789", "trung.driver@nori-car.vn", "Phó Đức Trung", Some("BR-01"), None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-03", "R02", None, "0914567890", "bao.driver@nori-car.vn", "Trần Quốc Bảo", Some("BR-01"), None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-04", "R02", None, "0915678901", "quang.driver@nori-car.vn", "Nguyễn Hữu Quang", Some("BR-01"), None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-05", "R02", None, "0916789012", "quan.driver@nori-car.vn", "Nguyễn Minh Quân", Some("BR-01"), None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-06", "R02", None, "0917890123", "chien.hp@nori-car.vn", "Nguyễn Quyết Chiến", Some("BR-02"), None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-07", "R02", None, "0918901234", "tuong.js@nori-car.vn", "Đỗ Duy Tưởng", Some("BR-03"), None, "", "", "", "", "ja", "ACTIVE"),
        ("DRV-ACC-08", "R02", None, "0919001122", "long.bu@nori-car.vn", "Lê Thành Long", Some("BR-01"), None, "", "", "", "", "en", "ACTIVE"),
        // R03 / R04 / R05 Customers
        ("U-AP01", "R03", None, "0908889999", "ha.pham@sakura-vn.co.jp", "Phạm Thu Hà", Some("BR-01"), Some("CP-01"), "", "Trưởng phòng Hành chính", "総務部長", "General Affairs Manager", "vi", "ACTIVE"),
        ("U-AP02", "R03", None, "0907778888", "huy.tran@sakura-vn.co.jp", "Trần Quốc Huy", Some("BR-01"), Some("CP-01"), "", "Phó phòng Hành chính", "総務課長", "Deputy General Affairs Manager", "vi", "ACTIVE"),
        ("U-C01", "R04", None, "0901234567", "tanaka@sakura-vn.co.jp", "Tanaka Kenji", Some("BR-01"), Some("CP-01"), "", "Ban Giám đốc", "経営企画室", "Executive Office", "ja", "ACTIVE"),
        ("U-C02", "R04", None, "0905556677", "nam.nguyen@sakura-vn.co.jp", "Nguyễn Hoàng Nam", Some("BR-01"), Some("CP-01"), "", "Phòng Kinh doanh", "営業部", "Sales Department", "vi", "ACTIVE"),
        ("U-TRANG01", "R04", None, "0905112233", "trang.le@sakura-vn.co.jp", "Lê Thu Trang", Some("BR-01"), Some("CP-01"), "", "Phòng Kỹ thuật", "技術部", "Engineering Department", "vi", "ACTIVE"),
        ("U-C03", "R04", None, "0906667777", "sato@keihin-vn.co.jp", "Sato Hiroshi", Some("BR-01"), Some("CP-02"), "", "Giám đốc Nhà máy", "工場長", "Factory Director", "ja", "ACTIVE"),
        ("U-C04", "R03", None, "0905554444", "yamada@fjf-hp.co.jp", "Yamada Ken", Some("BR-02"), Some("CP-03"), "", "Quản lý Vận hành", "運行管理者", "Operations Manager", "ja", "ACTIVE"),
        ("U-P01", "R04", None, "0977112233", "khoi.do@sakura-vn.co.jp", "Đỗ Minh Khôi", Some("BR-01"), Some("CP-01"), "", "Phòng Kỹ thuật", "技術部", "Engineering Department", "vi", "PENDING"),
        ("U-P02", "R04", None, "0977445566", "suzuki@sakura-vn.co.jp", "Suzuki Rina", Some("BR-01"), Some("CP-01"), "", "Phòng Kinh doanh", "営業部", "Sales Dept", "ja", "PENDING"),
        ("U-P03", "R04", None, "0987654321", "bao.pending@sakura-vn.co.jp", "Phạm Gia Bảo", Some("BR-01"), Some("CP-01"), "", "Phòng Mua hàng", "購買部", "Procurement", "vi", "PENDING"),
        ("U-SP01", "R05", None, "0988123456", "mio.takahashi@gmail.com", "Takahashi Mio", Some("BR-01"), Some("CP-04"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "ja", "ACTIVE"),
        ("U-SP02", "R05", None, "0989234567", "duc.nguyen@gmail.com", "Nguyễn Minh Đức", Some("BR-01"), Some("CP-05"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "vi", "ACTIVE"),
    ];

    for (id, role, lid, phone, email, fname, br, cprof, title, dvi, dja, den, lang, st) in accounts {
        crate::db::query(
            "INSERT INTO accounts (id, role, login_id, phone, email, password_hash, full_name, branch_id, customer_profile_id, admin_title, dept_vi, dept_ja, dept_en, ui_lang, face_id_enabled, status)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(role).bind(lid).bind(phone).bind(email).bind(&pw_hash).bind(fname)
        .bind(br).bind(cprof).bind(title).bind(dvi).bind(dja).bind(den).bind(lang).bind(st)
        .execute(pool)
        .await?;
    }

    // Corporate Member Requests (MR-01..MR-03 + MR-04 for Demo Pending Chip)
    crate::db::query(
        "INSERT INTO corporate_member_requests (id, customer_profile_id, account_id, company_code, full_name, phone, email, dept_vi, status, created_at)
         VALUES
         ('MR-01', 'CP-01', 'U-P01', 'SAKURA-VN', 'Đỗ Minh Khôi', '0977112233', 'khoi.do@sakura-vn.co.jp', 'Phòng Kỹ thuật', 'PENDING', '2026/12/07 09:15'),
         ('MR-02', 'CP-01', 'U-P02', 'SAKURA-VN', 'Suzuki Rina', '0977445566', 'suzuki@sakura-vn.co.jp', 'Phòng Kinh doanh', 'PENDING', '2026/12/07 10:05'),
         ('MR-03', 'CP-01', 'U-C02', 'SAKURA-VN', 'Nguyễn Hoàng Nam', '0905556677', 'nam.nguyen@sakura-vn.co.jp', 'Phòng Kinh doanh', 'APPROVED', '2026/12/01 14:20'),
         ('MR-04', 'CP-01', 'U-P03', 'SAKURA-VN', 'Phạm Gia Bảo', '0987654321', 'bao.pending@sakura-vn.co.jp', 'Phòng Mua hàng', 'PENDING', '2026/12/07 10:30')
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    // 5. Fleet Vehicles (V01..V08 matching all 3 apps)
    let vehicles = [
        ("V01", "BR-01", "29LD-321.10", "Toyota Camry 2.5Q (2023)", 5_i64, "B2", "Đen", "ブラック", "Black", 45200_i64, 0_i64, "2026-12-07", 21.0338_f64, 105.8142_f64),
        ("V02", "BR-01", "29E-897.27", "Toyota Innova Cross (2026)", 7, "B2", "Trắng", "パールホワイト", "Pearl White", 31800, 0, "2026-12-07", 21.0285, 105.8542),
        ("V03", "BR-01", "29LD-322.04", "Toyota Fortuner (2023)", 7, "B2", "Đen", "ブラック", "Black", 28450, 1, "2026-12-06", 21.0410, 105.7920),
        ("V04", "BR-01", "29LD-320.00", "Ford Transit VIP 10-seat (2022)", 10, "D", "Bạc", "シルバー", "Silver", 14900, 1, "2026-12-06", 21.1210, 105.7740),
        ("V05", "BR-01", "29K-098.73", "Toyota Hiace 16-seat (2014)", 16, "D", "Bạc", "シルバー", "Silver", 68200, 6, "2026-12-01", 21.0520, 105.8210),
        ("V06", "BR-02", "29H-967.44", "Toyota Innova (2020)", 7, "B2", "Bạc", "シルバー", "Silver", 41300, 0, "2026-12-07", 20.8449, 106.6881),
        ("V07", "BR-03", "29K-098.60", "THACO County 29-seat (2024)", 29, "E", "Trắng - Xanh", "ホワイト", "White-Blue", 52100, 0, "2026-12-07", 21.0373, 105.7646),
        ("V08", "BR-01", "29K-034.07", "Toyota Innova Cross (2026)", 7, "B2", "Trắng", "ホワイト", "White", 8400, 5, "2026-12-02", 21.0180, 105.8010),
    ];
    for (id, br, plate, model, seats, min_lic, cvi, cja, cen, odo, idle, last_dt, lat, lng) in vehicles {
        crate::db::query(
            "INSERT INTO vehicles (id, branch_id, plate_no, model_name, seats, min_license, color_vi, color_ja, color_en, current_odo_km, idle_days, last_active_date, gps_lat, gps_lng)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(br).bind(plate).bind(model).bind(seats).bind(min_lic)
        .bind(cvi).bind(cja).bind(cen).bind(odo).bind(idle).bind(last_dt).bind(lat).bind(lng)
        .execute(pool)
        .await?;
    }

    crate::db::query(
        "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
         VALUES
         ('MT-01', 'V03', 'REPAIR', '2026-12-07', '2026-12-09', 'Brake & oil service'),
         ('MT-02', 'V05', 'REGISTRY', '2026-12-15', '2026-12-15', 'Periodic inspection')
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    // 6. Driver Profiles (D01..D08)
    let drivers: &[(&str, &str, &str, &str, &str, Option<&str>, f64, &str, &str, &str)] = &[
        ("D01", "DRV-ACC-01", "BR-01", "B2", "VI,EN,JA", Some("V01"), 4.9, "8 năm · Chuyên khách Nhật VIP", "経験8年・日系VIP専属", "8 yrs · Japanese VIP Specialist"),
        ("D02", "DRV-ACC-02", "BR-01", "B2", "VI", Some("V02"), 4.8, "6 năm · Đưa đón khối doanh nghiệp", "経験6年・法人送迎担当", "6 yrs · Corporate Service"),
        ("D03", "DRV-ACC-03", "BR-01", "B2", "VI,EN", Some("V03"), 4.8, "5 năm · Đưa đón chuyên gia", "経験5年・駐在員送迎担当", "5 yrs · Expat Chauffeur"),
        ("D04", "DRV-ACC-04", "BR-01", "D", "VI,EN", Some("V04"), 4.9, "7 năm · Chuyên xe 10–16 chỗ VIP", "経験7年・VIPワゴン担当", "7 yrs · VIP Van Specialist"),
        ("D05", "DRV-ACC-05", "BR-01", "D", "VI", Some("V05"), 4.7, "6 năm · Đưa đón đoàn & Sân bay", "経験6年・団体・空港送迎担当", "6 yrs · Group & Airport Service"),
        ("D06", "DRV-ACC-06", "BR-02", "D2", "VI,EN", Some("V06"), 4.9, "8 năm · Tuyến Nội Bài ↔ Hải Phòng", "経験8年・ハイフォン・空港送迎", "8 yrs · Noi Bai ↔ Hai Phong Route"),
        ("D07", "DRV-ACC-07", "BR-03", "E", "VI,JA,EN", Some("V07"), 4.8, "9 năm · Tiếng Nhật N3 · Xe Bus 29–34 chỗ", "経験9年・日本語N3・29〜34席バス", "9 yrs · JLPT N3 · 29–34 Seat Bus"),
        ("D08", "DRV-ACC-08", "BR-01", "B2", "VI,EN,JA", None, 4.8, "5 năm · Tài xế tăng cường đa tuyến", "経験5年・フリー応援ドライバー", "5 yrs · Flexible Relief Driver"),
    ];
    for (id, acc, br, lic, langs, def_veh, rating, evi, eja, een) in drivers {
        crate::db::query(
            "INSERT INTO driver_profiles (id, account_id, branch_id, license_class, spoken_langs_csv, default_vehicle_id, today_vehicle_id, exp_vi, exp_ja, exp_en, rating)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(acc).bind(br).bind(lic).bind(langs).bind(def_veh).bind(def_veh)
        .bind(evi).bind(eja).bind(een).bind(rating)
        .execute(pool)
        .await?;
    }

    crate::db::query(
        "INSERT INTO driver_leave_periods (id, driver_id, from_date, to_date, session, leave_type, note)
         VALUES
         ('LV-01', 'D03', '2026-12-07', '2026-12-10', 'ALL', 'ANNUAL', 'Nghỉ phép năm 4 ngày / 4-day Annual Leave'),
         ('LV-02', 'D02', '2026-12-12', '2026-12-13', 'ALL', 'PERSONAL', 'Việc gia đình / Family')
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    // 7. Contracts (C01..C04)
    let contracts = [
        ("C01", "CP-01", "Sakura Electronics VN — Tanaka Kenji", "FIXED", "2026-01-01", "2026-12-31", "mon,tue,wed,thu,fri", "07:30", "17:30", "Đào Tấn ↔ KCN Thăng Long", "ダオタン ↔ タンロン工業団地", "Dao Tan ↔ Thang Long IP", None::<&str>, Some("D01"), Some("V01"), 100_i64, 15000_i64, "Đã bao gồm phí cầu đường nội thành, chưa gồm VAT."),
        ("C02", "CP-01", "Sakura Electronics VN — Xe chung khối Văn phòng", "SHARED", "2026-06-01", "2027-05-31", "mon,tue,wed,thu,fri", "08:00", "17:30", "Đặt lịch theo chuyến cho các phòng ban", "各部署からの事前予約制", "Advance trip booking across departments", Some("U-AP01"), Some("D02"), Some("V02"), 120, 14000, "Áp dụng cho toàn bộ nhân viên văn phòng đã được duyệt."),
        ("C03", "CP-02", "Keihin Logistics VN — Sato Hiroshi", "FIXED", "2025-11-01", "2027-10-31", "mon,tue,wed,thu,fri,sat", "08:00", "17:00", "Kim Mã ↔ KCN Quế Võ Bắc Ninh", "キムマー ↔ クエヴォ工業団地", "Kim Ma ↔ Que Vo IP Bac Ninh", None, Some("D03"), Some("V03"), 100, 15000, ""),
        ("C04", "CP-03", "FJF Hải Phòng — Đưa đón Sân bay Nội Bài", "SPOT", "2026-01-01", "2027-12-31", "mon,tue,wed,thu,fri,sat,sun", "06:00", "22:00", "Đưa đón theo lịch chuyến bay Nội Bài ↔ Hải Phòng", "ノイバイ空港 ↔ ハイフォン送迎", "Airport transfer Noi Bai ↔ Hai Phong", None, Some("D06"), Some("V06"), 150, 16000, ""),
    ];
    for (id, cprof, name, model, sd, ed, days, fst, fet, fsvi, fsja, fsen, appr, pdrv, pveh, dlim, rate, note) in contracts {
        crate::db::query(
            "INSERT INTO contracts (id, customer_profile_id, name, rental_model, start_date, end_date, operating_weekdays_csv, fixed_start_time, fixed_end_time, fixed_schedule_vi, fixed_schedule_ja, fixed_schedule_en, approver_account_id, paired_driver_id, paired_vehicle_id, daily_km_limit, excess_km_rate_vnd, contract_note)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(cprof).bind(name).bind(model).bind(sd).bind(ed).bind(days)
        .bind(fst).bind(fet).bind(fsvi).bind(fsja).bind(fsen).bind(appr).bind(pdrv).bind(pveh)
        .bind(dlim).bind(rate).bind(note)
        .execute(pool)
        .await?;
    }

    crate::db::query(
        "INSERT INTO contract_assigned_accounts (contract_id, account_id)
         VALUES ('C01', 'U-C01'), ('C03', 'U-C03'), ('C04', 'U-C04')
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO booking_sequences (prefix, yymm, last_seq) VALUES ('CT', '2612', 4), ('BK', '2612', 6) ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    // 8. Bookings (BK-101..BK-110 matching all 3 apps — 100% distinct contacts & zero schedule overlaps)
    let bookings: &[(&str, &str, &str, Option<&str>, Option<&str>, Option<&str>, &str, &str, &str, &str, &str, &str, &str, &str, &str, i64, Option<&str>, Option<&str>, &str, &str, &str, &str, i64, &str, &str, &str, &str, &str, i64, f64)] = &[
        ("BK-101", "CT-2612-0001", "BR-01", Some("C01"), Some("CP-01"), Some("U-C01"), "FIXED", "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "11:30", 5, Some("D01"), Some("V01"), "GREEN", "CONFIRMED", "PICKUP", "INVOICE", 0, "", "Myrcella Đào Tấn → KCN Thăng Long", "ダオタン → タンロン工業団地", "Myrcella Dao Tan → Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1, 62.0),
        ("BK-105", "BK-2612-0003", "BR-01", Some("C01"), Some("CP-01"), None, "SPOT", "Mr. Arino", "0901234599", "arino.vip@sakura-jp.co.jp", "ja", "2026-12-07", "2026-12-07", "13:30", "16:30", 5, Some("D01"), Some("V01"), "GREEN", "CONFIRMED", "WAITING", "CASH", 2500000, "✈️ JL751 · 14:15 · Bảng đón: Mr. ARINO", "Sân bay Nội Bài T2 → Hotel Du Parc Hanoi", "ノイバイ空港T2 → ホテルデュパルク", "Noi Bai Airport T2 → Hotel Du Parc Hanoi", "https://maps.google.com/?q=Noi+Bai+International+Airport+T2", 0, 66.0),
        ("BK-102", "BK-2612-0001", "BR-01", Some("C02"), Some("CP-01"), Some("U-C02"), "SHARED", "Nguyễn Hoàng Nam", "0905556677", "nam.nguyen@sakura-vn.co.jp", "vi", "2026-12-07", "2026-12-07", "08:30", "11:00", 7, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0, "", "VP Kim Mã → KCN Đồng Văn III", "キムマーオフィス → ドンバンIII工業団地", "Kim Ma Office → Dong Van III IP", "https://maps.google.com/?q=KCN+Dong+Van+3", 1, 34.0),
        ("BK-103", "CT-2612-0002", "BR-01", Some("C03"), Some("CP-02"), Some("U-C03"), "FIXED", "Sato Hiroshi", "0906667777", "sato@keihin-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "08:00", "17:00", 7, Some("D03"), Some("V03"), "YELLOW", "NEED_SUB", "WAITING", "INVOICE", 0, "", "Lotte Center → KCN Quế Võ Bắc Ninh", "ロッテセンター → クエヴォ工業団地", "Lotte Center → Que Vo IP Bac Ninh", "https://maps.google.com/?q=Lotte+Center+Hanoi", 0, 0.0),
        ("BK-104", "BK-2612-0002", "BR-01", Some("C02"), Some("CP-01"), Some("U-TRANG01"), "SHARED", "Lê Thu Trang", "0905112233", "trang.le@sakura-vn.co.jp", "vi", "2026-12-07", "2026-12-07", "14:00", "16:30", 7, Some("D02"), Some("V02"), "YELLOW", "PENDING_CORP", "WAITING", "INVOICE", 0, "", "VP Kim Mã → Khu Công nghệ cao Hòa Lạc", "キムマー → ホアラックハイテクパーク", "Kim Ma Office → Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=Hoa+Lac+Hi-Tech+Park", 0, 0.0),
        ("BK-106", "BK-2612-0004", "BR-02", Some("C04"), Some("CP-03"), Some("U-C04"), "SPOT", "Đoàn FJF (3 khách)", "0905554444", "yamada@fjf-hp.co.jp", "ja", "2026-12-07", "2026-12-07", "13:00", "18:00", 7, Some("D06"), Some("V06"), "GREEN", "CONFIRMED", "PICKUP", "INVOICE", 0, "✈️ VN311 · 13:45 · Bảng đón: ARAI / MURAKAMI / TANIGUCHI", "Nội Bài T2 → Khách sạn AVANI Hải Phòng", "ノイバイ空港 → AVANIハイフォンホテル", "Noi Bai T2 → AVANI Hai Phong Hotel", "https://maps.google.com/?q=AVANI+Hai+Phong+Harbour+View", 1, 118.0),
        ("BK-107", "CT-2612-0003", "BR-01", Some("C01"), Some("CP-01"), Some("U-C01"), "FIXED", "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-08", "2026-12-09", "08:00", "17:00", 5, Some("D01"), Some("V01"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0, "", "Myrcella Đào Tấn → KCN Thăng Long", "ダオタン → タンロン工業団地", "Myrcella Dao Tan → Thang Long IP", "", 1, 0.0),
        ("BK-108", "CT-2612-0004", "BR-03", Some("C04"), Some("CP-03"), None, "FIXED", "Trường Quốc tế Nhật Bản", "0905554444", "yamada@fjf-hp.co.jp", "ja", "2026-12-08", "2026-12-08", "07:00", "16:30", 29, Some("D07"), Some("V07"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0, "", "Tuyến K — Mỹ Đình ↔ Trường Quốc tế Nhật Bản", "Kルート — ミーディン ↔ 日本人学校", "Route K — My Dinh ↔ Japanese International School", "", 1, 0.0),
        ("BK-109", "BK-2612-0005", "BR-01", Some("C04"), Some("CP-03"), None, "SPOT", "OMORI KAISOTEN — Mr. Morita", "0905554444", "yamada@fjf-hp.co.jp", "ja", "2026-12-07", "2026-12-08", "09:00", "18:00", 10, None, None, "YELLOW", "DRAFT", "WAITING", "CASH", 2500000, "✈️ JL751 · 14:30 · Bảng đón: Mr. MORITA", "Nội Bài T2 → Azumaya Linh Lang → KCN Thăng Long", "ノイバイ空港T2 → アズマヤ → タンロン工業団地", "Noi Bai T2 → Azumaya Linh Lang → Thang Long IP", "https://maps.google.com/?q=Azumaya+Hotel+Linh+Lang", 0, 0.0),
        ("BK-110", "BK-2612-0006", "BR-03", Some("C04"), Some("CP-03"), None, "SPOT", "DNP Vietnam — Đoàn 25 khách", "0905554444", "yamada@fjf-hp.co.jp", "ja", "2026-12-09", "2026-12-10", "07:30", "17:30", 29, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0, "", "Đặt trước xe 29 chỗ — Lịch trình chi tiết cập nhật sau", "29人乗りバス事前予約（詳細行程は後日確定）", "29-seat bus reservation — Detailed itinerary to follow", "", 0, 0.0),
    ];

    for b in bookings {
        crate::db::query(
            "INSERT INTO bookings (
                id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id,
                rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang,
                start_date, end_date, start_time, end_time, requested_seats,
                driver_id, vehicle_id, color_state, status, trip_step,
                payment_type, cash_amount_vnd, flight_info, route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km
             ) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(b.0).bind(b.1).bind(b.2).bind(b.3).bind(b.4).bind(b.5)
        .bind(b.6).bind(b.7).bind(b.8).bind(b.9).bind(b.10).bind(b.11).bind(b.12)
        .bind(b.13).bind(b.14).bind(b.15).bind(b.16).bind(b.17).bind(b.18).bind(b.19)
        .bind(b.20).bind(b.21).bind(b.22).bind(b.23).bind(b.24).bind(b.25).bind(b.26)
        .bind(b.27).bind(b.28).bind(b.29)
        .execute(pool)
        .await?;
    }

    // 9. Monthly Off Schedule (MO-01 releasing V04 on 2026-12-07 + MO-02 releasing V01 on 2026-12-16)
    crate::db::query(
        "INSERT INTO monthly_off_schedules (id, contract_id, vehicle_id, driver_id, off_date, reported_by_account_id, note_vi, note_ja, note_en)
         VALUES
         ('MO-01', 'C01', 'V04', 'D04', '2026-12-07', 'U-C01',
          'Khách thuê tháng báo nghỉ hôm nay — Xe sẵn sàng nhận chuyến',
          '月極顧客が本日運休連絡 — 他便へ配車可能',
          'Monthly client off today — Available for dispatch'),
         ('MO-02', 'C01', 'V01', 'D01', '2026-12-16', 'U-C01',
          'TGĐ Tanaka đi công tác Tokyo — không dùng xe tháng ngày 16/12',
          '田中社長東京出張のため12/16は月極車両運休',
          'MD Tanaka on Tokyo business trip — monthly car unused on Dec 16')
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    // 10. Daily GPS Mileage Settlements (ML-01..ML-04)
    crate::db::query(
        "INSERT INTO daily_mileage_settlements (id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id, gps_km, adjusted_km, adjust_reason, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled, settled_at)
         VALUES
         ('ML-01', '2026-12-07', 'V01', 'D01', 'C01', 'CP-01', 128.0, NULL, '', 100, 15000, 28.0, 420000, 0, NULL),
         ('ML-02', '2026-12-07', 'V02', 'D02', 'C02', 'CP-01', 76.0, NULL, '', 120, 14000, 0.0, 0, 0, NULL),
         ('ML-03', '2026-12-07', 'V06', 'D06', 'C04', 'CP-03', 118.0, NULL, '', 150, 16000, 0.0, 0, 1, '2026-12-07T19:00:00Z'),
         ('ML-04', '2026-12-06', 'V01', 'D01', 'C01', 'CP-01', 110.0, NULL, '', 100, 15000, 10.0, 150000, 1, '2026-12-06T19:30:00Z')
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    // 11. 3-Party Chat Rooms & Auto-Translated Messages (ROOM-TRIP-101, ROOM-TRIP-105, ROOM-CUS-ADMIN, ROOM-DRV-ADMIN)
    crate::db::query(
        "INSERT INTO chat_rooms (id, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu)
         VALUES
         ('ROOM-TRIP-101', 'TRIP_GROUP', 'BK-101', 'U-C01', 'D01', 'Tanaka Kenji', 'Nguyễn Văn Hùng', '', '29LD-321.10',
          'Tanaka Kenji · TX Nguyễn Văn Hùng · Admin', '田中健二様 · 運転手 グエン・バン・フン · Admin', 'Tanaka Kenji · Driver Nguyen Van Hung · Admin',
          'Nhóm 3 bên · Xe 29LD-321.10', '3者グループ · 車両 29LD-321.10', '3-Party Group · Vehicle 29LD-321.10', 0),
         ('ROOM-TRIP-105', 'TRIP_GROUP', 'BK-105', NULL, 'D01', 'Mr. Arino', 'Nguyễn Văn Hùng', '', '29LD-321.10',
          'Mr. Arino · TX Nguyễn Văn Hùng · Admin', 'Mr. Arino · 運転手 グエン・バン・フン · Admin', 'Mr. Arino · Driver Nguyen Van Hung · Admin',
          'Nhóm 3 bên · Xe 29LD-321.10', '3者グループ · 車両 29LD-321.10', '3-Party Group · Vehicle 29LD-321.10', 0),
         ('ROOM-CUS-ADMIN', 'CUS_ADMIN', 'BK-101', 'U-C01', NULL, 'Tanaka Kenji', '', '', '29LD-321.10',
          'Tanaka Kenji (Sakura VN)', '田中健二様（Sakura VN）', 'Tanaka Kenji (Sakura VN)',
          'Sakura Electronics VN', 'Sakura Electronics VN', 'Sakura Electronics VN', 0),
         ('ROOM-DRV-ADMIN', 'DRV_ADMIN', 'BK-101', NULL, 'D01', '', 'Nguyễn Văn Hùng', '', '29LD-321.10',
          'Nguyễn Văn Hùng (29LD-321.10)', 'グエン・バン・フン（29LD-321.10）', 'Nguyen Van Hung (29LD-321.10)',
          'Hà Nội · Bằng B2', 'ハノイ · 免許 B2', 'Hanoi · License B2', 0)
         ON CONFLICT (id) DO UPDATE SET
          booking_id = EXCLUDED.booking_id,
          customer_account_id = EXCLUDED.customer_account_id,
          driver_id = EXCLUDED.driver_id",
    )
    .execute(pool)
    .await?;

    let seed_msgs: &[(&str, &str, Option<&str>, &str, &str, &str, &str, &str, &str, &str)] = &[
        ("CM-01", "ROOM-TRIP-101", Some("U-C01"), "CUS", "Tanaka Kenji", "ja",
         "おはようございます。今日は少し荷物が多いので、正面ロビーの前までお願いできますか？",
         "Chào buổi sáng. Hôm nay tôi có hơi nhiều hành lý nên nhờ anh chạy vào sát trước sảnh chính giúp nhé?",
         "Good morning. I have extra luggage today — could you pull up right in front of the main lobby?",
         "2026-12-07T00:18:00+00:00"),
        ("CM-02", "ROOM-TRIP-101", Some("DRV-ACC-01"), "DRV", "Nguyễn Văn Hùng", "vi",
         "Dạ vâng anh Tanaka! Em đã mở sẵn cốp sau, còn khoảng 4 phút nữa xe tới sảnh chính ạ.",
         "かしこまりました、田中様！トランクを空けて準備しております。あと約4分で正面ロビーに到着いたします。",
         "Sure thing, Mr. Tanaka! I have the trunk ready and will arrive at the main lobby in about 4 minutes.",
         "2026-12-07T00:19:00+00:00"),
        ("CM-03", "ROOM-TRIP-101", Some("U-ST01"), "ADMIN", "Lê Hải Nam", "vi",
         "Admin đã xác nhận lịch đón sáng nay 07:30 và ghi nhận tuyến cao tốc Nhật Tân. Chúc anh Tanaka chuyến đi thuận lợi!",
         "管理者より今朝07:30の迎車とニャッタン橋ルートを確認いたしました。田中様、いってらっしゃいませ！",
         "Admin confirmed this morning 07:30 pickup and Nhat Tan Bridge route. Have a smooth trip, Mr. Tanaka!",
         "2026-12-07T00:20:00+00:00"),
        ("CM-04", "ROOM-TRIP-101", Some("U-C01"), "CUS", "Tanaka Kenji", "ja",
         "今からロビーへ降ります。",
         "Tôi đang xuống sảnh ngay bây giờ.",
         "I am coming down to the lobby right now.",
         "2026-12-07T00:21:00+00:00"),
        ("CM-05", "ROOM-CUS-ADMIN", Some("U-C01"), "CUS", "Tanaka Kenji", "ja",
         "管理者様、今週金曜日の帰り時間を18:30に変更できますか？",
         "Nhờ Admin hỗ trợ đổi giờ đón chiều thứ Sáu tuần này sang 18:30 được không?",
         "Hi Admin, could we move this Friday evening pickup time to 18:30?",
         "2026-12-07T01:05:00+00:00"),
        ("CM-06", "ROOM-CUS-ADMIN", Some("U-ST01"), "ADMIN", "Lê Hải Nam", "vi",
         "Dạ được ạ anh Tanaka. Admin đã cập nhật lịch chiều thứ Sáu sang 18:30 trên hệ thống điều phối rồi ạ.",
         "承知いたしました、田中様。今週金曜日の帰路時間を18:30へ配車表上で更新いたしました。",
         "Certainly, Mr. Tanaka. Admin has updated your Friday evening pickup to 18:30 on the dispatch schedule.",
         "2026-12-07T01:07:00+00:00"),
        ("CM-07", "ROOM-DRV-ADMIN", Some("DRV-ACC-01"), "DRV", "Nguyễn Văn Hùng", "vi",
         "Admin ơi, chiều nay chạy nối thêm chuyến sân bay lúc 13:30 khách trả tiền mặt 2,500,000₫ đúng không ạ?",
         "管理者様、本日13:30の空港追加便は現金回収2,500,000 VNDでよろしいでしょうか？",
         "Hi Admin, for the afternoon airport multi-leg at 13:30, should I collect 2,500,000 VND in cash?",
         "2026-12-07T01:15:00+00:00"),
        ("CM-08", "ROOM-DRV-ADMIN", Some("U-ST01"), "ADMIN", "Lê Hải Nam", "vi",
         "Đúng rồi Hùng nhé, thu tiền mặt 2,500,000₫ và nhớ cầm bảng đón Mr. ARINO tại cổng A1 T2.",
         "はい、フンさん。現金2,500,000 VNDを回収し、T2到着口A1でMr. ARINOのボード掲示をお願いします。",
         "Yes Hung, collect 2,500,000 VND cash and hold the Mr. ARINO name board at T2 Gate A1.",
         "2026-12-07T01:16:00+00:00"),
    ];

    for (id, rm, acc, role, sname, olang, otext, alt1, alt2, cat) in seed_msgs {
        crate::db::query(
            "INSERT INTO chat_messages (id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(rm).bind(acc).bind(role).bind(sname).bind(olang).bind(otext).bind(cat)
        .execute(pool)
        .await?;

        let (l1, l2) = if *olang == "ja" {
            ("vi", "en")
        } else {
            ("ja", "en")
        };
        crate::db::query(
            "INSERT INTO chat_message_translations (message_id, lang, translated_text) VALUES (?, ?, ?), (?, ?, ?) ON CONFLICT DO NOTHING",
        )
        .bind(id).bind(l1).bind(alt1)
        .bind(id).bind(l2).bind(alt2)
        .execute(pool)
        .await?;
    }

    // 12. Header Web Notification Bell
    crate::db::query(
        "INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key, is_read)
         VALUES
         ('NTF-01', 'NEW_BOOKING', 'Đơn nháp mới chờ xếp xe (BK-2612-0005)', '新規配車リクエスト（BK-2612-0005）', 'New draft booking awaiting assignment (BK-2612-0005)', 'OMORI KAISOTEN — Mr. Morita yêu cầu xe 10 chỗ ngày 07/12.', 'OMORI KAISOTENより12/07の10人乗りリクエスト。', 'OMORI KAISOTEN requested a 10-seater for Dec 07.', '/dispatch?view=draft', 'BOOKING:BK-109', 0),
         ('NTF-02', 'SUB_REMINDER', 'Cần bố trí Xe / Tài xế thay thế BU (CT-2612-0002)', '代車・代務運転手（BU）手配要（CT-2612-0002）', 'Substitute vehicle/driver (BU) required (CT-2612-0002)', 'Xe V03 sửa chữa & TX Bảo nghỉ phép ngày 07/12 — cần gán BU cho Sato Hiroshi.', '12/07 車両整備・運転手休暇のため代車手配が必要です。', 'Vehicle V03 under repair & driver on leave Dec 07 — assign BU.', '/dispatch', 'SUB:BK-103', 0),
         ('NTF-03', 'MONTHLY_OFF', 'Khách báo nghỉ xe tháng ngày 07/12 (29LD-320.00)', '月極車両運休連絡 12/07（29LD-320.00）', 'Monthly-off reported for Dec 07 (29LD-320.00)', 'Xe Ford Transit VIP 29LD-320.00 đã mở vào Quỹ xe trống ngày 07/12.', '29LD-320.00 が12/07の空き車両プールに開放されました。', 'Ford Transit VIP 29LD-320.00 released to Available Pool on Dec 07.', '/dispatch?view=avail&date=2026-12-07', 'MOFF:V04:2026-12-07', 0)
         ON CONFLICT DO NOTHING",
    )
    .execute(pool)
    .await?;

    Ok(())
}
