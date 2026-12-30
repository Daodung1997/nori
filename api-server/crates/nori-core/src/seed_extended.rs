use sqlx::{PgPool, Postgres, QueryBuilder, Row};

use crate::{domain::validation::hash_password, error::ApiError};

/// Idempotently populates ~30-38 realistic trilingual (VI/JA/EN) records per screen
/// using fast multi-row PostgreSQL batch inserts (`ON CONFLICT DO NOTHING`).
pub async fn ensure_extended_test_dataset(pool: &PgPool) -> Result<(), ApiError> {
    // Idempotently heal any legacy seeded CM-* / CM-LIVE-* rows that stored Vietnam local time with 'Z' suffix
    let _ = crate::db::query(
        "UPDATE chat_messages
         SET created_at = TO_CHAR((created_at::timestamptz - INTERVAL '7 hours') AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"+00:00\"')
         WHERE id LIKE 'CM-%' AND created_at LIKE '%Z'",
    )
    .execute(pool)
    .await;
    let _ = crate::db::query(
        "UPDATE chat_message_translations t
         SET translated_text = m.orig_text
         FROM chat_messages m
         WHERE t.message_id = m.id
           AND m.orig_text !~ '[[:alpha:]]'
           AND t.translated_text != m.orig_text",
    )
    .execute(pool)
    .await;

    let br_marker: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM branches WHERE id = 'BR-32'")
        .fetch_one(pool)
        .await?;
    let ver_cnt: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM app_versions")
        .fetch_one(pool)
        .await?;
    let eml_cnt: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM email_outbox_logs WHERE id LIKE 'EML-SEED-%'")
        .fetch_one(pool)
        .await?;
    let ovd_marker: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM bookings WHERE id = 'BK-491'")
        .fetch_one(pool)
        .await?;
    if br_marker > 0 && ver_cnt >= 30 && eml_cnt >= 30 && ovd_marker > 0 {
        return Ok(());
    }

    let pw_hash = hash_password("Nori@2026")?;

    let extra_branches: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str)] = &[
        ("BR-04", "HN-TL", "Đội xe KCN Thăng Long", "タンロン工業団地チーム", "Thang Long IP Fleet", "Đông Anh, Hà Nội", "ハノイ・ドンアン", "Dong Anh, Hanoi", "Lô E2 KCN Thăng Long, Đông Anh, Hà Nội", "Phạm Quang Huy", "024-3951-0004", "ACTIVE"),
        ("BR-05", "HN-CG", "Chi nhánh Cầu Giấy", "カウザイ拠点", "Cau Giay Branch", "Nội thành Hà Nội", "ハノイ市内", "Central Hanoi", "Tòa nhà Keangnam, Phạm Hùng, Cầu Giấy, Hà Nội", "Lê Tuấn Hưng", "024-3795-0005", "ACTIVE"),
        ("BR-06", "HN-LB", "Chi nhánh Long Biên", "ロンビエン拠点", "Long Bien Branch", "Đông Hà Nội", "ハノイ東部", "East Hanoi", "KĐT Vinhomes Riverside, Long Biên, Hà Nội", "Vũ Đức Thắng", "024-3873-0006", "ACTIVE"),
        ("BR-07", "HN-HL", "Đội xe CNC Hòa Lạc", "ホアラックハイテクチーム", "Hoa Lac Hi-Tech Fleet", "Thạch Thất, Hà Nội", "ハノイ西部", "West Hanoi", "Khu CNC Hòa Lạc, Km29 Đại lộ Thăng Long", "Nguyễn Trọng Tấn", "024-3368-0007", "ACTIVE"),
        ("BR-08", "HN-NB", "Trạm điều hành Sân bay Nội Bài", "ノイバイ空港ステーション", "Noi Bai Airport Station", "Sóc Sơn, Hà Nội", "ノイバイ空港", "Noi Bai Airport", "Cổng VIP Nhà ga T2 Nội Bài, Sóc Sơn, Hà Nội", "Đặng Quốc Khánh", "024-3584-0008", "ACTIVE"),
        ("BR-09", "HP-DV", "Đội xe KCN Đình Vũ", "ディンブー工業団地チーム", "Dinh Vu IZ Fleet", "Hải An, Hải Phòng", "ハイフォン港湾", "Hai Phong Port", "KCN Đình Vũ, Đông Hải 2, Hải An, Hải Phòng", "Bùi Văn Nam", "0225-3979-0009", "ACTIVE"),
        ("BR-10", "HP-ND", "Đội xe KCN Nomura Hải Phòng", "野村ハイフォン工業団地拠点", "Nomura Hai Phong Fleet", "An Dương, Hải Phòng", "ハイフォン西部", "An Duong, Hai Phong", "KCN Nomura, An Hưng, An Dương, Hải Phòng", "Hoàng Minh Tuấn", "0225-3743-0010", "ACTIVE"),
        ("BR-11", "VP", "Chi nhánh Vĩnh Phúc", "ビンフック拠点", "Vinh Phuc Branch", "Vĩnh Phúc & Phú Thọ", "ビンフック・フート", "Vinh Phuc & Phu Tho", "KCN Bình Xuyên II, Bình Xuyên, Vĩnh Phúc", "Trương Văn Đạt", "0211-3866-0011", "ACTIVE"),
        ("BR-12", "HY", "Chi nhánh Hưng Yên (Thăng Long II)", "フンイエン拠点（タンロンII）", "Hung Yen TL2 Branch", "Hưng Yên", "フンイエン省", "Hung Yen Province", "KCN Thăng Long II, Yên Mỹ, Hưng Yên", "Đỗ Xuân Trường", "0221-3974-0012", "ACTIVE"),
        ("BR-13", "HD", "Chi nhánh Hải Dương", "ハイズオン拠点", "Hai Duong Branch", "Hải Dương", "ハイズオン省", "Hai Duong Province", "KCN Đại An, Tứ Minh, TP. Hải Dương", "Phan Thanh Tùng", "0220-3555-0013", "ACTIVE"),
        ("BR-14", "BG", "Chi nhánh Bắc Giang", "バクザン拠点", "Bac Giang Branch", "Bắc Giang & Lạng Sơn", "バクザン省", "Bac Giang Province", "KCN Quang Châu, Việt Yên, Bắc Giang", "Ngô Gia Bảo", "0204-3662-0014", "ACTIVE"),
        ("BR-15", "TN", "Chi nhánh Thái Nguyên", "タイグエン拠点", "Thai Nguyen Branch", "Thái Nguyên", "タイグエン省", "Thai Nguyen Province", "KCN Yên Bình, Phổ Yên, Thái Nguyên", "Lương Thế Vinh", "0208-3863-0015", "ACTIVE"),
        ("BR-16", "HNM", "Chi nhánh Hà Nam (Đồng Văn)", "ハナム拠点（ドンバン）", "Ha Nam Dong Van Branch", "Hà Nam & Ninh Bình", "ハナム・ニンビン", "Ha Nam & Ninh Binh", "KCN Đồng Văn III, Duy Tiên, Hà Nam", "Trịnh Công Sơn", "0226-3582-0016", "ACTIVE"),
        ("BR-17", "QN", "Chi nhánh Quảng Ninh", "クアンニン拠点", "Quang Ninh Branch", "Hạ Long & Quảng Yên", "クアンニン省", "Quang Ninh Province", "KCN Đông Mai, Quảng Yên, Quảng Ninh", "Đinh Văn Mạnh", "0203-3845-0017", "ACTIVE"),
        ("BR-18", "NB", "Chi nhánh Ninh Bình", "ニンビン拠点", "Ninh Binh Branch", "Ninh Bình", "ニンビン省", "Ninh Binh Province", "KCN Khánh Phú, Yên Khánh, Ninh Bình", "Tạ Quang Minh", "0229-3891-0018", "ACTIVE"),
        ("BR-19", "TB", "Chi nhánh Thái Bình", "タイビン拠点", "Thai Binh Branch", "Khu KT Thái Bình", "タイビン経済区", "Thai Binh EZ", "KCN Liên Hà Thái, Thái Thụy, Thái Bình", "Phùng Văn Kiên", "0227-3831-0019", "ACTIVE"),
        ("BR-20", "TH", "Chi nhánh Thanh Hóa (Nghi Sơn)", "タインホア拠点（ギソン）", "Thanh Hoa Nghi Son Branch", "Bắc Trung Bộ", "北中部・ギソン", "Nghi Son EZ", "KKT Nghi Sơn, Tĩnh Gia, Thanh Hóa", "Lê Văn Cường", "0237-3613-0020", "ACTIVE"),
        ("BR-21", "NA", "Chi nhánh Nghệ An (VSIP)", "ゲアン拠点（VSIP）", "Nghe An VSIP Branch", "Nghệ An & Hà Tĩnh", "ゲアン・ハティン", "Nghe An & Ha Tinh", "KCN VSIP Nghệ An, Hưng Nguyên, Nghệ An", "Nguyễn Cảnh Toàn", "0238-3765-0021", "ACTIVE"),
        ("BR-22", "DN", "Chi nhánh Đà Nẵng", "ダナン拠点", "Da Nang Branch", "Miền Trung", "中部・ダナン", "Central Vietnam", "KCN Hòa Khánh, Liên Chiểu, Đà Nẵng", "Huỳnh Tấn Phát", "0236-3732-0022", "ACTIVE"),
        ("BR-23", "QN-MT", "Đội xe Chu Lai Quảng Nam", "チュライ・クアンナム拠点", "Chu Lai Quang Nam Fleet", "Quảng Nam & Quảng Ngãi", "クアンナム・中部", "Quang Nam & Dung Quat", "KKT Mở Chu Lai, Núi Thành, Quảng Nam", "Võ Minh Hoàng", "0235-3567-0023", "ACTIVE"),
        ("BR-24", "HCM", "Chi nhánh TP. Hồ Chí Minh", "ホーチミン拠点", "Ho Chi Minh City Branch", "TP.HCM", "ホーチミン市", "Ho Chi Minh City", "Tòa nhà Lim Tower, Tôn Đức Thắng, Quận 1, TP.HCM", "Trần Quốc Tuấn", "028-3822-0024", "ACTIVE"),
        ("BR-25", "HCM-SHTP", "Đội xe Khu CNC Quận 9", "サイゴンハイテクパーク拠点", "Saigon Hi-Tech Park Fleet", "TP. Thủ Đức, TP.HCM", "トゥードゥック市", "Thu Duc City, HCMC", "Lô I-3 Khu CNC TP.HCM, TP. Thủ Đức", "Lâm Gia Huy", "028-3736-0025", "ACTIVE"),
        ("BR-26", "BD-VS1", "Chi nhánh Bình Dương (VSIP 1)", "ビンズオン拠点（VSIP 1）", "Binh Duong VSIP 1 Branch", "Thuận An, Bình Dương", "ビンズオン南部", "Thuan An, Binh Duong", "Số 8 Hữu Nghị, KCN VSIP 1, Thuận An, Bình Dương", "Châu Minh Khang", "0274-3767-0026", "ACTIVE"),
        ("BR-27", "BD-MP", "Đội xe Mỹ Phước Bình Dương", "ミーフック工業団地チーム", "My Phuoc Binh Duong Fleet", "Bến Cát, Bình Dương", "ビンズオン北部", "Ben Cat, Binh Duong", "KCN Mỹ Phước 3, Bến Cát, Bình Dương", "Đoàn Thanh Hải", "0274-3577-0027", "ACTIVE"),
        ("BR-28", "DNAI", "Chi nhánh Đồng Nai (Amata)", "ドンナイ拠点（アマタ）", "Dong Nai Amata Branch", "Biên Hòa & Long Thành", "ドンナイ・ビエンホア", "Bien Hoa & Long Thanh", "KCN Amata, Long Bình, Biên Hòa, Đồng Nai", "Mai Xuân Phúc", "0251-3936-0028", "ACTIVE"),
        ("BR-29", "BRVT", "Chi nhánh Bà Rịa – Vũng Tàu", "バリア・ブンタウ拠点", "Ba Ria Vung Tau Branch", "Cảng Phú Mỹ", "フーミー工業団地", "Phu My Port IZ", "KCN Phú Mỹ 3, Phú Mỹ, Bà Rịa – Vũng Tàu", "Hồ Ngọc Sơn", "0254-3922-0029", "ACTIVE"),
        ("BR-30", "LA", "Chi nhánh Long An (Long Hậu)", "ロンアン拠点（ロンハウ）", "Long An Branch", "Long An", "ロンアン省", "Long An Province", "KCN Long Hậu, Cần Giuộc, Long An", "Dương Minh Triết", "0272-3874-0030", "INACTIVE"),
        ("BR-31", "PT", "Trạm Phú Thọ (Thụy Vân)", "フート拠点", "Phu Tho Station", "Việt Trì, Phú Thọ", "フート省", "Viet Tri, Phu Tho", "KCN Thụy Vân, Việt Trì, Phú Thọ", "Hà Văn Lộc", "0210-3854-0031", "INACTIVE"),
        ("BR-32", "CT", "Chi nhánh Cần Thơ", "カントー拠点", "Can Tho Branch", "Đồng bằng Sông Cửu Long", "メコンデルタ", "Mekong Delta", "KCN Trà Nóc 1, Bình Thủy, Cần Thơ", "Nguyễn Thành Trung", "0292-3842-0032", "INACTIVE"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO branches (id, code, name_vi, name_ja, name_en, region_vi, region_ja, region_en, address, manager_name, phone, status) ");
    qb.push_values(extra_branches, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_profiles: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str)] = &[
        ("CP-06", "CORP", "CANON-TL", "Canon Electronics Vietnam", "Watanabe Koji · 0903100006", "0903100006", "watanabe@canon-tl.co.jp", "Lô A1 KCN Thăng Long, Đông Anh, Hà Nội", "Đối soát ngày 25 hàng tháng, xuất hóa đơn điện tử song ngữ.", "Đón cổng chuyên gia số 2, điều hòa 24°C, chuẩn bị khăn lạnh.", "第2駐在員ゲート迎車、エアコン24℃設定。", "Pick up at Expat Gate 2, keep A/C at 24°C."),
        ("CP-07", "CORP", "DENSO-VN", "Denso Manufacturing Vietnam", "Kobayashi Shin · 0903100007", "0903100007", "kobayashi@denso-vn.co.jp", "Lô E1 KCN Thăng Long, Đông Anh, Hà Nội", "Ưu tiên tài xế giao tiếp tiếng Nhật cơ bản.", "Tuân thủ tốc độ tối đa 20km/h trong khuôn viên nhà máy.", "工場構内は制限速度20km/h厳守。", "Strictly observe 20km/h speed limit inside factory premises."),
        ("CP-08", "CORP", "PANASONIC-VN", "Panasonic System Networks VN", "Ito Masaru · 0903100008", "0903100008", "ito.masaru@panasonic-vn.co.jp", "Lô J1 KCN Thăng Long, Đông Anh, Hà Nội", "Thanh toán chuyển khoản 30 ngày sau chốt bảng kê Km.", "Đón tại sảnh Roygent Parks 07:15 sáng thứ Hai–Sáu.", "平日07:15ロイジェントパークス正面迎車。", "07:15 Mon–Fri pickup at Roygent Parks main entrance."),
        ("CP-09", "CORP", "TOTO-VN", "TOTO Vietnam Co., Ltd.", "Nakamura Yuji · 0903100009", "0903100009", "nakamura@toto-vn.co.jp", "Lô F1 KCN Thăng Long II, Yên Mỹ, Hưng Yên", "Có 3 xe chuyên gia cố định và 1 xe chung khối kỹ thuật.", "Đi đường Vành đai 3 – Cao tốc 5B, bật thẻ VETC tự động.", "環状3号線・高速5B経由（VETC自動精算）。", "Use Ring Road 3 & Expressway 5B via VETC lane."),
        ("CP-10", "CORP", "BROTHER-HP", "Brother Industries Hai Phong", "Saito Kenichi · 0903100010", "0903100010", "saito@brother-hp.co.jp", "KCN Phúc Điền, Cẩm Giàng, Hải Dương", "Chuyên tuyến Hà Nội – Hải Dương – Sân bay Nội Bài.", "Luôn kiểm tra cốp hành lý cho bộ gậy golf cuối tuần.", "週末便はゴルフバッグ用トランクスペース確保。", "Keep full trunk space clear for golf bags on weekends."),
        ("CP-11", "CORP", "NIDEC-HL", "Nidec Hoa Lac Corporation", "Fujita Takashi · 0903100011", "0903100011", "fujita@nidec-hl.co.jp", "Khu Công nghệ cao Hòa Lạc, Thạch Thất, Hà Nội", "Hợp đồng xe đưa đón Ban Giám đốc tuyến Đại lộ Thăng Long.", "Đón tại The Lancaster Núi Trúc đúng 07:20.", "07:20ランカスター・ヌイチュック正面待機。", "Wait at The Lancaster Nui Truc sharply at 07:20."),
        ("CP-12", "CORP", "SUMITOMO-TL2", "Sumitomo Heavy Industries VN", "Yoshida Akira · 0903100012", "0903100012", "yoshida@shi-vn.co.jp", "KCN Thăng Long II, Yên Mỹ, Hưng Yên", "Chốt Km GPS tự động vào ngày cuối tháng.", "Không sử dụng nước hoa mùi nồng trong khoang xe.", "車内に強い芳香剤を使用しないこと。", "Do not use strong air fresheners inside cabin."),
        ("CP-13", "CORP", "YAMAHA-NB", "Yamaha Motor Vietnam", "Matsumoto Ren · 0903100013", "0903100013", "matsumoto@yamaha-vn.co.jp", "KCN Nội Bài, Quang Tiến, Sóc Sơn, Hà Nội", "Đưa đón chuyên gia Nhật Bản khu vực Tây Hồ – Sóc Sơn.", "Đón tại Fraser Suites Quảng An lúc 07:25.", "07:25フレイザースイーツ正面迎車。", "Pick up at Fraser Suites Quang An at 07:25."),
        ("CP-14", "CORP", "HOYA-TL", "Hoya Glass Disk Vietnam", "Kimura Daiki · 0903100014", "0903100014", "kimura@hoya-vn.co.jp", "KCN Thăng Long, Đông Anh, Hà Nội", "Sử dụng xe 7 chỗ Innova Cross đời mới.", "Giữ yên tĩnh để khách nghỉ ngơi buổi chiều về.", "帰路は車内を静かに保つこと。", "Keep cabin quiet for evening commute."),
        ("CP-15", "CORP", "BRIDGESTONE-HP", "Bridgestone Tire Mfg Vietnam", "Kato Hiro · 0903100015", "0903100015", "kato@bridgestone-hp.co.jp", "KCN Đình Vũ, Hải An, Hải Phòng", "Hợp đồng thuê xe tháng tại Hải Phòng + đón sân bay.", "Đón tại Nikko Hải Phòng 07:30 hàng ngày.", "毎日07:30ホテル・ニッコー・ハイフォン迎車。", "Daily 07:30 pickup at Hotel Nikko Hai Phong."),
        ("CP-16", "CORP", "KYOCERA-HP", "Kyocera Document Solutions VN", "Inoue Satoshi · 0903100016", "0903100016", "inoue@kyocera-hp.co.jp", "KCN VSIP Hải Phòng, Thủy Nguyên, Hải Phòng", "Xe đưa đón đoàn kỹ sư kiểm định hàng quý.", "Tài xế mặc áo sơ mi trắng, đeo thẻ đối tác tại cổng VSIP.", "白シャツ着用・VSIP入門証携行必須。", "Wear white dress shirt and display partner pass at VSIP gate."),
        ("CP-17", "CORP", "MITSUBISHI-VN", "Mitsubishi Electric Vietnam", "Shimizu Haruki · 0903100017", "0903100017", "shimizu@mevn.co.jp", "Tầng 14 Capital Place, Liễu Giai, Ba Đình, Hà Nội", "Xe phục vụ công tác dự án các tỉnh miền Bắc.", "Đón hầm B1 sảnh tháp T2 Capital Place.", "キャピタルプレイスT2棟B1ロビー迎車。", "Pick up at Capital Place Tower 2 B1 lobby."),
        ("CP-18", "CORP", "DAIKIN-HY", "Daikin Air Conditioning VN", "Hayashi Kenta · 0903100018", "0903100018", "hayashi@daikin-vn.co.jp", "KCN Thăng Long II, Yên Mỹ, Hưng Yên", "Thuê xe riêng TGĐ và 2 xe 16 chỗ đưa đón kỹ sư.", "Giữ nhiệt độ xe 24.5°C ổn định trước 10 phút đón khách.", "乗車10分前に車内温度24.5℃へ予冷。", "Pre-cool cabin to 24.5°C 10 minutes before pickup."),
        ("CP-19", "CORP", "HITACHI-VN", "Hitachi Astemo Hanoi", "Mori Kazuki · 0903100019", "0903100019", "mori@hitachi-vn.co.jp", "KCN Nội Bài, Sóc Sơn, Hà Nội", "Khách VIP tập đoàn thường xuyên bay chuyến NH897.", "Cầm bảng đón logo công ty tại cột số 10 sảnh A2 T2.", "ノイバイT2到着A2・10番柱で社名ボード掲示。", "Hold company logo board at Pillar 10, T2 Arrival A2."),
        ("CP-20", "CORP", "MURATA-DN", "Murata Manufacturing Da Nang", "Abe Tetsuya · 0903100020", "0903100020", "abe@murata-dn.co.jp", "KCN Hòa Khánh, Liên Chiểu, Đà Nẵng", "Khách hàng chiến lược khu vực miền Trung.", "Đón tại Roygent Parks Đà Nẵng lúc 07:30.", "07:30ダナン・ロイジェント迎車。", "07:30 pickup at Da Nang expat residence."),
        ("CP-21", "CORP", "OMRON-BD", "Omron Healthcare Binh Duong", "Yamaguchi Sho · 0903100021", "0903100021", "yamaguchi@omron-bd.co.jp", "KCN VSIP II, Thủ Dầu Một, Bình Dương", "Khách hàng doanh nghiệp khu vực phía Nam.", "Đi đại lộ Bình Dương, đón khách sạn Becamex 07:20.", "07:20ベカメックスホテル正面迎車。", "07:20 pickup at Becamex Hotel Binh Duong."),
        ("CP-22", "CORP", "RENESAS-HCM", "Renesas Design Vietnam", "Hashimoto Rei · 0903100022", "0903100022", "hashimoto@renesas-vn.co.jp", "KCX Tân Thuận, Quận 7, TP. Hồ Chí Minh", "Đưa đón chuyên gia R&D Quận 1 – Quận 7.", "Đón tại Vinhomes Golden River Tòa Aqua 1 lúc 07:35.", "07:35ビンホームズAqua1棟ロビー待機。", "07:35 pickup at Vinhomes Golden River Aqua 1."),
        ("CP-23", "CORP", "AEON-VN", "AEON Mall Vietnam Holdings", "Ishikawa Tomoya · 0903100023", "0903100023", "ishikawa@aeon-vn.co.jp", "AEON Mall Long Biên, Cổ Linh, Hà Nội", "Phục vụ khảo sát mặt bằng thương mại toàn miền Bắc.", "Chuẩn bị sẵn ô che mưa lớn ở cửa sau bên phải.", "後部右ドアに大型傘を常備。", "Keep large umbrella ready by rear-right door."),
        ("CP-24", "CORP", "FUJIKIN-VP", "Fujikin Vietnam R&D Center", "Ogawa Daisuke · 0903100024", "0903100024", "ogawa@fujikin-vn.co.jp", "KCN Thăng Long Vĩnh Phúc, Bình Xuyên, Vĩnh Phúc", "Thuê xe tháng cố định 5 ngày/tuần.", "Đón tại Ciputra cổng E5 lúc 07:10.", "07:10シプトラE5ゲート迎車。", "07:10 pickup at Ciputra Gate E5."),
        ("CP-25", "INDIVIDUAL", "IND-03", "Morita Kensuke", "0988100003 · morita.ken@gmail.com", "0988100003", "morita.ken@gmail.com", "Linh Lang, Ba Đình, Hà Nội", "Khách cá nhân đặt xe sân bay & đánh golf cuối tuần.", "Gọi điện trước 10 phút khi xe tới đầu ngõ 53 Linh Lang.", "到着10分前に電話連絡希望。", "Call 10 minutes prior to arriving at Lane 53 Linh Lang."),
        ("CP-26", "INDIVIDUAL", "IND-04", "Lê Hoàng Bách", "0988100004 · bach.le@vietinvest.vn", "0988100004", "bach.le@vietinvest.vn", "KĐT Starlake Tây Hồ Tây, Hà Nội", "Khách VIP cá nhân thường thuê Camry / Alphard theo ngày.", "Chuẩn bị nước khoáng Lavie và cáp sạc USB-C.", "ミネラルウォーターとUSB-C充電ケーブル用意。", "Provide mineral water and USB-C charging cable."),
        ("CP-27", "INDIVIDUAL", "IND-05", "Hasegawa Yumi", "0988100005 · yumi.hasegawa@jp-mail.jp", "0988100005", "yumi.hasegawa@jp-mail.jp", "Xuân Diệu, Tây Hồ, Hà Nội", "Khách gia đình chuyên gia Nhật thuê xe đi ngoại thành.", "Cần ghế trẻ em ISOFIX cho bé 4 tuổi khi báo trước.", "事前連絡時は4歳児用チャイルドシート設置。", "Install ISOFIX child seat when requested in advance."),
        ("CP-28", "INDIVIDUAL", "IND-06", "Trần Thu Hương", "0988100006 · huong.tran@luxtravel.vn", "0988100006", "huong.tran@luxtravel.vn", "Vinhomes Metropolis Liễu Giai, Hà Nội", "Đặt xe đón đối tác ngoại giao tại Nội Bài.", "", "", ""),
        ("CP-29", "INDIVIDUAL", "IND-07", "Nishimura Kohei", "0988100007 · kohei.nishi@outlook.jp", "0988100007", "kohei.nishi@outlook.jp", "Kim Mã Thượng, Ba Đình, Hà Nội", "Thuê xe đi sân golf Tam Đảo / Chí Linh Chủ Nhật.", "", "", ""),
        ("CP-30", "INDIVIDUAL", "IND-08", "Vũ Quốc Anh", "0988100008 · anh.vu@finbank.vn", "0988100008", "anh.vu@finbank.vn", "Times City, Hai Bà Trưng, Hà Nội", "Khách hàng cá nhân thân thiết.", "", "", ""),
        ("CP-31", "INDIVIDUAL", "IND-09", "Aoki Haruna", "0988100009 · haruna.aoki@gmail.com", "0988100009", "haruna.aoki@gmail.com", "Thảo Điền, TP. Thủ Đức, TP.HCM", "Khách lẻ đặt xe công tác Hà Nội – Hải Phòng.", "", "", ""),
        ("CP-32", "INDIVIDUAL", "IND-10", "Đặng Minh Châu", "0988100010 · chau.dang@medcare.vn", "0988100010", "chau.dang@medcare.vn", "Ecopark, Văn Giang, Hưng Yên", "Đặt xe gia đình 7 chỗ đi sân bay.", "", "", ""),
        ("CP-33", "INDIVIDUAL", "IND-11", "Okada Ryota", "0988100011 · ryota.okada@yahoo.co.jp", "0988100011", "ryota.okada@yahoo.co.jp", "Phan Kế Bính, Ba Đình, Hà Nội", "Chuyên gia tư vấn độc lập.", "", "", ""),
        ("CP-34", "INDIVIDUAL", "IND-12", "Phạm Thanh Thảo", "0988100012 · thao.pham@artstudio.vn", "0988100012", "thao.pham@artstudio.vn", "Ciputra, Bắc Từ Liêm, Hà Nội", "Khách lẻ thuê xe sự kiện.", "", "", ""),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO customer_profiles (id, profile_type, code, name, contact_info, phone, email, address, general_note, driver_notes_vi, driver_notes_ja, driver_notes_en) ");
    qb.push_values(extra_profiles, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_accounts: &[(&str, &str, Option<&str>, &str, &str, &str, &str, Option<&str>, &str, &str, &str, &str, &str, &str)] = &[
        ("U-ST04", "R01", Some("DISP-004"), "0901000004", "admin04@nori-car.vn", "Hoàng Thu Trang", "BR-05", None, "Điều phối ca sáng", "Điều phối ca sáng", "早番配車担当", "Morning Shift Dispatcher", "vi", "ACTIVE"),
        ("U-ST05", "R01", Some("DISP-005"), "0901000005", "admin05@nori-car.vn", "Phạm Quốc Khánh", "BR-06", None, "Điều phối ca chiều", "Điều phối ca chiều", "遅番配車担当", "Afternoon Shift Dispatcher", "ja", "ACTIVE"),
        ("U-ST06", "R01", Some("DISP-006"), "0901000006", "admin06@nori-car.vn", "Đỗ Hải Yến", "BR-07", None, "Kế toán đối soát Km", "Kế toán đối soát Km", "走行距離精算担当", "Mileage Settlement Accountant", "en", "ACTIVE"),
        ("U-ST07", "R01", Some("DISP-007"), "0901000007", "admin07@nori-car.vn", "Vũ Minh Hiếu", "BR-08", None, "Giám sát kỹ thuật đội xe", "Giám sát kỹ thuật đội xe", "車両整備管理者", "Fleet Maintenance Supervisor", "vi", "ACTIVE"),
        ("U-ST08", "R01", Some("DISP-008"), "0901000008", "admin08@nori-car.vn", "Ngô Thanh Vân", "BR-09", None, "Chăm sóc KH tiếng Nhật", "Chăm sóc KH tiếng Nhật", "日系顧客サポート", "Japanese Account Coordinator", "ja", "ACTIVE"),
        ("U-ST09", "R01", Some("DISP-009"), "0901000009", "admin09@nori-car.vn", "Lương Gia Huy", "BR-10", None, "Điều phối ca sáng", "Điều phối ca sáng", "早番配車担当", "Morning Shift Dispatcher", "en", "ACTIVE"),
        ("U-ST10", "R01", Some("DISP-010"), "0901000010", "admin10@nori-car.vn", "Bùi Phương Thảo", "BR-11", None, "Điều phối ca chiều", "Điều phối ca chiều", "遅番配車担当", "Afternoon Shift Dispatcher", "vi", "ACTIVE"),
        ("U-ST11", "R01", Some("DISP-011"), "0901000011", "admin11@nori-car.vn", "Đặng Tuấn Kiệt", "BR-12", None, "Kế toán đối soát Km", "Kế toán đối soát Km", "走行距離精算担当", "Mileage Settlement Accountant", "ja", "ACTIVE"),
        ("U-ST12", "R01", Some("DISP-012"), "0901000012", "admin12@nori-car.vn", "Trịnh Ngọc Ánh", "BR-01", None, "Giám sát kỹ thuật đội xe", "Giám sát kỹ thuật đội xe", "車両整備管理者", "Fleet Maintenance Supervisor", "en", "ACTIVE"),
        ("U-ST13", "R01", Some("DISP-013"), "0901000013", "admin13@nori-car.vn", "Đinh Quang Vinh", "BR-02", None, "Chăm sóc KH tiếng Nhật", "Chăm sóc KH tiếng Nhật", "日系顧客サポート", "Japanese Account Coordinator", "vi", "ACTIVE"),
        ("U-ST14", "R01", Some("DISP-014"), "0901000014", "admin14@nori-car.vn", "Tạ Minh Khuê", "BR-03", None, "Điều phối ca sáng", "Điều phối ca sáng", "早番配車担当", "Morning Shift Dispatcher", "ja", "ACTIVE"),
        ("U-ST15", "R01", Some("DISP-015"), "0901000015", "admin15@nori-car.vn", "Phùng Đức Anh", "BR-04", None, "Điều phối ca chiều", "Điều phối ca chiều", "遅番配車担当", "Afternoon Shift Dispatcher", "en", "ACTIVE"),
        ("U-ST16", "R01", Some("DISP-016"), "0901000016", "admin16@nori-car.vn", "Lê Khánh Linh", "BR-05", None, "Kế toán đối soát Km", "Kế toán đối soát Km", "走行距離精算担当", "Mileage Settlement Accountant", "vi", "ACTIVE"),
        ("U-ST17", "R01", Some("DISP-017"), "0901000017", "admin17@nori-car.vn", "Nguyễn Trọng Nghĩa", "BR-06", None, "Giám sát kỹ thuật đội xe", "Giám sát kỹ thuật đội xe", "車両整備管理者", "Fleet Maintenance Supervisor", "ja", "ACTIVE"),
        ("U-ST18", "R01", Some("DISP-018"), "0901000018", "admin18@nori-car.vn", "Huỳnh Mai Phương", "BR-07", None, "Chăm sóc KH tiếng Nhật", "Chăm sóc KH tiếng Nhật", "日系顧客サポート", "Japanese Account Coordinator", "en", "ACTIVE"),
        ("U-ST19", "R01", Some("DISP-019"), "0901000019", "admin19@nori-car.vn", "Võ Quốc Bảo", "BR-08", None, "Điều phối ca sáng", "Điều phối ca sáng", "早番配車担当", "Morning Shift Dispatcher", "vi", "ACTIVE"),
        ("U-ST20", "R01", Some("DISP-020"), "0901000020", "admin20@nori-car.vn", "Trần Diệu Linh", "BR-09", None, "Điều phối ca chiều", "Điều phối ca chiều", "遅番配車担当", "Afternoon Shift Dispatcher", "ja", "ACTIVE"),
        ("U-ST21", "R01", Some("DISP-021"), "0901000021", "admin21@nori-car.vn", "Lâm Hoàng Nam", "BR-10", None, "Kế toán đối soát Km", "Kế toán đối soát Km", "走行距離精算担当", "Mileage Settlement Accountant", "en", "ACTIVE"),
        ("U-ST22", "R01", Some("DISP-022"), "0901000022", "admin22@nori-car.vn", "Châu Tuyết Nhung", "BR-11", None, "Giám sát kỹ thuật đội xe", "Giám sát kỹ thuật đội xe", "車両整備管理者", "Fleet Maintenance Supervisor", "vi", "ACTIVE"),
        ("U-ST23", "R01", Some("DISP-023"), "0901000023", "admin23@nori-car.vn", "Đoàn Mạnh Hùng", "BR-12", None, "Chăm sóc KH tiếng Nhật", "Chăm sóc KH tiếng Nhật", "日系顧客サポート", "Japanese Account Coordinator", "ja", "ACTIVE"),
        ("U-ST24", "R01", Some("DISP-024"), "0901000024", "admin24@nori-car.vn", "Mai Thanh Tâm", "BR-01", None, "Điều phối ca sáng", "Điều phối ca sáng", "早番配車担当", "Morning Shift Dispatcher", "en", "ACTIVE"),
        ("U-ST25", "R01", Some("DISP-025"), "0901000025", "admin25@nori-car.vn", "Hồ Anh Tuấn", "BR-02", None, "Điều phối ca chiều", "Điều phối ca chiều", "遅番配車担当", "Afternoon Shift Dispatcher", "vi", "ACTIVE"),
        ("U-ST26", "R01", Some("DISP-026"), "0901000026", "admin26@nori-car.vn", "Dương Bích Ngọc", "BR-03", None, "Kế toán đối soát Km", "Kế toán đối soát Km", "走行距離精算担当", "Mileage Settlement Accountant", "ja", "ACTIVE"),
        ("U-ST27", "R01", Some("DISP-027"), "0901000027", "admin27@nori-car.vn", "Hà Quang Minh", "BR-04", None, "Giám sát kỹ thuật đội xe", "Giám sát kỹ thuật đội xe", "車両整備管理者", "Fleet Maintenance Supervisor", "en", "ACTIVE"),
        ("U-ST28", "R01", Some("DISP-028"), "0901000028", "admin28@nori-car.vn", "Nguyễn Thu Thủy", "BR-05", None, "Chăm sóc KH tiếng Nhật", "Chăm sóc KH tiếng Nhật", "日系顧客サポート", "Japanese Account Coordinator", "vi", "LOCKED"),
        ("U-ST29", "R01", Some("DISP-029"), "0901000029", "admin29@nori-car.vn", "Phan Anh Dũng", "BR-06", None, "Điều phối ca sáng", "Điều phối ca sáng", "早番配車担当", "Morning Shift Dispatcher", "ja", "LOCKED"),
        ("U-ST30", "R01", Some("DISP-030"), "0901000030", "admin30@nori-car.vn", "Lê Minh Nguyệt", "BR-07", None, "Điều phối ca chiều", "Điều phối ca chiều", "遅番配車担当", "Afternoon Shift Dispatcher", "en", "LOCKED"),
        ("DRV-ACC-09", "R02", None, "0912000009", "driver09@nori-car.vn", "Vũ Văn Thành", "BR-01", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-10", "R02", None, "0912000010", "driver10@nori-car.vn", "Đặng Văn Hòa", "BR-01", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-11", "R02", None, "0912000011", "driver11@nori-car.vn", "Bùi Quốc Tuấn", "BR-01", None, "", "", "", "", "ja", "ACTIVE"),
        ("DRV-ACC-12", "R02", None, "0912000012", "driver12@nori-car.vn", "Hoàng Văn Phúc", "BR-01", None, "", "", "", "", "en", "ACTIVE"),
        ("DRV-ACC-13", "R02", None, "0912000013", "driver13@nori-car.vn", "Đỗ Minh Tiến", "BR-01", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-14", "R02", None, "0912000014", "driver14@nori-car.vn", "Phan Văn Lợi", "BR-01", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-15", "R02", None, "0912000015", "driver15@nori-car.vn", "Ngô Văn Sơn", "BR-01", None, "", "", "", "", "ja", "ACTIVE"),
        ("DRV-ACC-16", "R02", None, "0912000016", "driver16@nori-car.vn", "Lương Văn Hải", "BR-01", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-17", "R02", None, "0912000017", "driver17@nori-car.vn", "Trịnh Văn Kiên", "BR-02", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-18", "R02", None, "0912000018", "driver18@nori-car.vn", "Đinh Văn Bình", "BR-02", None, "", "", "", "", "en", "ACTIVE"),
        ("DRV-ACC-19", "R02", None, "0912000019", "driver19@nori-car.vn", "Tạ Văn Thắng", "BR-02", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-20", "R02", None, "0912000020", "driver20@nori-car.vn", "Phùng Văn Đạt", "BR-02", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-21", "R02", None, "0912000021", "driver21@nori-car.vn", "Lê Văn Hậu", "BR-03", None, "", "", "", "", "ja", "ACTIVE"),
        ("DRV-ACC-22", "R02", None, "0912000022", "driver22@nori-car.vn", "Nguyễn Văn Toàn", "BR-03", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-23", "R02", None, "0912000023", "driver23@nori-car.vn", "Huỳnh Văn Phát", "BR-03", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-24", "R02", None, "0912000024", "driver24@nori-car.vn", "Võ Văn Khải", "BR-04", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-25", "R02", None, "0912000025", "driver25@nori-car.vn", "Trần Văn Nam", "BR-05", None, "", "", "", "", "en", "ACTIVE"),
        ("DRV-ACC-26", "R02", None, "0912000026", "driver26@nori-car.vn", "Lâm Văn Tùng", "BR-06", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-27", "R02", None, "0912000027", "driver27@nori-car.vn", "Châu Văn Hưng", "BR-07", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-28", "R02", None, "0912000028", "driver28@nori-car.vn", "Đoàn Văn Lâm", "BR-08", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-29", "R02", None, "0912000029", "driver29@nori-car.vn", "Mai Văn Quý", "BR-09", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-30", "R02", None, "0912000030", "driver30@nori-car.vn", "Hồ Văn Tín", "BR-10", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-31", "R02", None, "0912000031", "driver31@nori-car.vn", "Dương Văn Hiếu", "BR-11", None, "", "", "", "", "vi", "ACTIVE"),
        ("DRV-ACC-32", "R02", None, "0912000032", "driver32@nori-car.vn", "Hà Văn Dũng", "BR-12", None, "", "", "", "", "vi", "ACTIVE"),
        ("U-AP03", "R03", None, "0903100006", "watanabe@canon-tl.co.jp", "Watanabe Koji", "BR-01", Some("CP-06"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP04", "R03", None, "0903100007", "kobayashi@denso-vn.co.jp", "Kobayashi Shin", "BR-01", Some("CP-07"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP05", "R03", None, "0903100008", "ito.masaru@panasonic-vn.co.jp", "Ito Masaru", "BR-01", Some("CP-08"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP06", "R03", None, "0903100009", "nakamura@toto-vn.co.jp", "Nakamura Yuji", "BR-01", Some("CP-09"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP07", "R03", None, "0903100010", "saito@brother-hp.co.jp", "Saito Kenichi", "BR-01", Some("CP-10"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP08", "R03", None, "0903100011", "fujita@nidec-hl.co.jp", "Fujita Takashi", "BR-01", Some("CP-11"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP09", "R03", None, "0903100012", "yoshida@shi-vn.co.jp", "Yoshida Akira", "BR-01", Some("CP-12"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP10", "R03", None, "0903100013", "matsumoto@yamaha-vn.co.jp", "Matsumoto Ren", "BR-01", Some("CP-13"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP11", "R03", None, "0903100014", "kimura@hoya-vn.co.jp", "Kimura Daiki", "BR-01", Some("CP-14"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP12", "R03", None, "0903100015", "kato@bridgestone-hp.co.jp", "Kato Hiro", "BR-02", Some("CP-15"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP13", "R03", None, "0903100016", "inoue@kyocera-hp.co.jp", "Inoue Satoshi", "BR-02", Some("CP-16"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP14", "R03", None, "0903100017", "shimizu@mevn.co.jp", "Shimizu Haruki", "BR-12", Some("CP-17"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP15", "R03", None, "0903100018", "hayashi@daikin-vn.co.jp", "Hayashi Kenta", "BR-12", Some("CP-18"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP16", "R03", None, "0903100019", "mori@hitachi-vn.co.jp", "Mori Kazuki", "BR-12", Some("CP-19"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP17", "R03", None, "0903100020", "abe@murata-dn.co.jp", "Abe Tetsuya", "BR-12", Some("CP-20"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP18", "R03", None, "0903100021", "yamaguchi@omron-bd.co.jp", "Yamaguchi Sho", "BR-12", Some("CP-21"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP19", "R03", None, "0903100022", "hashimoto@renesas-vn.co.jp", "Hashimoto Rei", "BR-12", Some("CP-22"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP20", "R03", None, "0903100023", "ishikawa@aeon-vn.co.jp", "Ishikawa Tomoya", "BR-12", Some("CP-23"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-AP21", "R03", None, "0903100024", "ogawa@fujikin-vn.co.jp", "Ogawa Daisuke", "BR-12", Some("CP-24"), "", "Quản lý Hành chính", "総務マネージャー", "Admin Manager", "ja", "ACTIVE"),
        ("U-MR05", "R04", None, "0978000005", "staff05@corp-member.vn", "Sasaki Yuta", "BR-01", Some("CP-01"), "", "Phòng R&D", "研究開発部", "R&D Dept", "ja", "LOCKED"),
        ("U-MR06", "R04", None, "0978000006", "staff06@corp-member.vn", "Lê Minh Tuấn", "BR-01", Some("CP-01"), "", "Phòng Kỹ thuật", "技術部", "Engineering Dept", "vi", "PENDING"),
        ("U-MR07", "R04", None, "0978000007", "staff07@corp-member.vn", "Kikuchi Mei", "BR-01", Some("CP-01"), "", "Phòng Kế hoạch", "企画部", "Planning Dept", "ja", "ACTIVE"),
        ("U-MR08", "R04", None, "0978000008", "staff08@corp-member.vn", "Nguyễn Thu Hà", "BR-01", Some("CP-01"), "", "Phòng Nhân sự", "人事部", "HR Dept", "vi", "LOCKED"),
        ("U-MR09", "R04", None, "0978000009", "staff09@corp-member.vn", "Takagi Shun", "BR-01", Some("CP-01"), "", "Phòng QA/QC", "品質保証部", "Quality Assurance", "ja", "PENDING"),
        ("U-MR10", "R04", None, "0978000010", "staff10@corp-member.vn", "Phạm Hoàng Long", "BR-01", Some("CP-01"), "", "Phòng Mua hàng", "購買部", "Procurement", "vi", "ACTIVE"),
        ("U-MR11", "R04", None, "0978000011", "staff11@corp-member.vn", "Ueda Kaho", "BR-01", Some("CP-01"), "", "Phòng Tài chính", "財務経理部", "Finance Dept", "ja", "LOCKED"),
        ("U-MR12", "R04", None, "0978000012", "staff12@corp-member.vn", "Vũ Thị Mai", "BR-01", Some("CP-01"), "", "Phòng Xuất nhập khẩu", "輸出入部", "Import-Export Dept", "vi", "PENDING"),
        ("U-MR13", "R04", None, "0978000013", "staff13@corp-member.vn", "Chiba Riku", "BR-01", Some("CP-06"), "", "Ban Dự án mới", "新規事業室", "New Project Office", "ja", "ACTIVE"),
        ("U-MR14", "R04", None, "0978000014", "staff14@corp-member.vn", "Đỗ Quang Huy", "BR-01", Some("CP-07"), "", "Phòng Bảo trì", "設備保全課", "Maintenance Section", "vi", "LOCKED"),
        ("U-MR15", "R04", None, "0978000015", "staff15@corp-member.vn", "Ono Saki", "BR-01", Some("CP-08"), "", "Phòng Kinh doanh", "営業部", "Sales Dept", "ja", "PENDING"),
        ("U-MR16", "R04", None, "0978000016", "staff16@corp-member.vn", "Bùi Anh Đức", "BR-01", Some("CP-09"), "", "Phòng CNTT", "情報システム部", "IT Dept", "vi", "ACTIVE"),
        ("U-MR17", "R04", None, "0978000017", "staff17@corp-member.vn", "Kubo Daichi", "BR-01", Some("CP-10"), "", "Khối Sản xuất 1", "製造第一部", "Production Dept 1", "ja", "LOCKED"),
        ("U-MR18", "R04", None, "0978000018", "staff18@corp-member.vn", "Trần Thanh Tâm", "BR-01", Some("CP-11"), "", "Khối Sản xuất 2", "製造第二部", "Production Dept 2", "vi", "PENDING"),
        ("U-MR19", "R04", None, "0978000019", "staff19@corp-member.vn", "Anno Haru", "BR-01", Some("CP-12"), "", "Văn phòng TGĐ", "社長室", "CEO Office", "ja", "ACTIVE"),
        ("U-MR20", "R04", None, "0978000020", "staff20@corp-member.vn", "Hoàng Hải Đăng", "BR-01", Some("CP-13"), "", "Phòng Pháp chế", "法務コンプライアンス部", "Legal & Compliance", "vi", "LOCKED"),
        ("U-MR21", "R04", None, "0978000021", "staff21@corp-member.vn", "Sugiyama Aoi", "BR-01", Some("CP-14"), "", "Phòng Thiết kế", "設計開発部", "Design Engineering", "ja", "PENDING"),
        ("U-MR22", "R04", None, "0978000022", "staff22@corp-member.vn", "Ngô Phương Linh", "BR-01", Some("CP-15"), "", "Phòng Hành chính", "総務部", "General Affairs", "vi", "ACTIVE"),
        ("U-MR23", "R04", None, "0978000023", "staff23@corp-member.vn", "Maruyama Kota", "BR-01", Some("CP-16"), "", "Phòng Logistics", "物流管理部", "Logistics Dept", "ja", "LOCKED"),
        ("U-MR24", "R04", None, "0978000024", "staff24@corp-member.vn", "Đặng Quốc Việt", "BR-01", Some("CP-17"), "", "Phòng Tự động hóa", "自動化推進部", "Automation Dept", "vi", "PENDING"),
        ("U-MR25", "R04", None, "0978000025", "staff25@corp-member.vn", "Imai Mio", "BR-01", Some("CP-18"), "", "Phòng Kiểm toán", "内部監査室", "Internal Audit", "ja", "ACTIVE"),
        ("U-MR26", "R04", None, "0978000026", "staff26@corp-member.vn", "Lương Thu Thủy", "BR-01", Some("CP-19"), "", "Phòng Đào tạo", "人材開発部", "Training Dept", "vi", "LOCKED"),
        ("U-MR27", "R04", None, "0978000027", "staff27@corp-member.vn", "Hirano Ren", "BR-01", Some("CP-06"), "", "Phòng Kỹ thuật khuôn", "金型技術部", "Mold Engineering", "ja", "PENDING"),
        ("U-MR28", "R04", None, "0978000028", "staff28@corp-member.vn", "Trịnh Minh Quân", "BR-01", Some("CP-07"), "", "Phòng An toàn HSE", "安全衛生環境部", "HSE Dept", "vi", "ACTIVE"),
        ("U-MR29", "R04", None, "0978000029", "staff29@corp-member.vn", "Matsuda Yuna", "BR-01", Some("CP-08"), "", "Phòng Chăm sóc KH", "カスタマーサポート部", "Customer Support", "ja", "LOCKED"),
        ("U-MR30", "R04", None, "0978000030", "staff30@corp-member.vn", "Đinh Tuấn Anh", "BR-01", Some("CP-09"), "", "Phòng Vật tư", "資材管理部", "Material Control", "vi", "PENDING"),
        ("U-SP03", "R05", None, "0988100003", "morita.ken@gmail.com", "Morita Kensuke", "BR-01", Some("CP-25"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "ja", "ACTIVE"),
        ("U-SP04", "R05", None, "0988100004", "bach.le@vietinvest.vn", "Lê Hoàng Bách", "BR-01", Some("CP-26"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "vi", "ACTIVE"),
        ("U-SP05", "R05", None, "0988100005", "yumi.hasegawa@jp-mail.jp", "Hasegawa Yumi", "BR-01", Some("CP-27"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "ja", "ACTIVE"),
        ("U-SP06", "R05", None, "0988100006", "huong.tran@luxtravel.vn", "Trần Thu Hương", "BR-01", Some("CP-28"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "vi", "ACTIVE"),
        ("U-SP07", "R05", None, "0988100007", "kohei.nishi@outlook.jp", "Nishimura Kohei", "BR-01", Some("CP-29"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "ja", "ACTIVE"),
        ("U-SP08", "R05", None, "0988100008", "anh.vu@finbank.vn", "Vũ Quốc Anh", "BR-01", Some("CP-30"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "vi", "ACTIVE"),
        ("U-SP09", "R05", None, "0988100009", "haruna.aoki@gmail.com", "Aoki Haruna", "BR-01", Some("CP-31"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "ja", "ACTIVE"),
        ("U-SP10", "R05", None, "0988100010", "chau.dang@medcare.vn", "Đặng Minh Châu", "BR-01", Some("CP-32"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "vi", "ACTIVE"),
        ("U-SP11", "R05", None, "0988100011", "ryota.okada@yahoo.co.jp", "Okada Ryota", "BR-01", Some("CP-33"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "ja", "ACTIVE"),
        ("U-SP12", "R05", None, "0988100012", "thao.pham@artstudio.vn", "Phạm Thanh Thảo", "BR-01", Some("CP-34"), "", "Khách hàng cá nhân", "個人顧客", "Individual Customer", "vi", "ACTIVE"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO accounts (id, role, login_id, phone, email, password_hash, full_name, branch_id, customer_profile_id, admin_title, dept_vi, dept_ja, dept_en, ui_lang, face_id_enabled, status) ");
    qb.push_values(extra_accounts, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(&pw_hash).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11).push_bind(r.12).push_bind(1_i64).push_bind(r.13);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    // Drivers (R02) have no account-lock toggle on /drivers UI, so ensure no seeded R02 account remains locked
    crate::db::query("UPDATE accounts SET status = 'ACTIVE' WHERE role = 'R02' AND status = 'LOCKED'")
        .execute(pool)
        .await?;

    let extra_member_requests: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str, Option<&str>, &str, &str)] = &[
        ("MR-05", "CP-01", "U-MR05", "SAKURA-VN", "Sasaki Yuta", "0978000005", "staff05@corp-member.vn", "Phòng R&D", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/06 09:10"),
        ("MR-06", "CP-01", "U-MR06", "SAKURA-VN", "Lê Minh Tuấn", "0978000006", "staff06@corp-member.vn", "Phòng Kỹ thuật", "PENDING", None, "", "2026/12/07 09:12"),
        ("MR-07", "CP-01", "U-MR07", "SAKURA-VN", "Kikuchi Mei", "0978000007", "staff07@corp-member.vn", "Phòng Kế hoạch", "APPROVED", Some("U-AP01"), "", "2026/12/01 09:14"),
        ("MR-08", "CP-01", "U-MR08", "SAKURA-VN", "Nguyễn Thu Hà", "0978000008", "staff08@corp-member.vn", "Phòng Nhân sự", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/02 09:16"),
        ("MR-09", "CP-01", "U-MR09", "SAKURA-VN", "Takagi Shun", "0978000009", "staff09@corp-member.vn", "Phòng QA/QC", "PENDING", None, "", "2026/12/03 09:18"),
        ("MR-10", "CP-01", "U-MR10", "SAKURA-VN", "Phạm Hoàng Long", "0978000010", "staff10@corp-member.vn", "Phòng Mua hàng", "APPROVED", Some("U-AP01"), "", "2026/12/04 09:20"),
        ("MR-11", "CP-01", "U-MR11", "SAKURA-VN", "Ueda Kaho", "0978000011", "staff11@corp-member.vn", "Phòng Tài chính", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/05 09:22"),
        ("MR-12", "CP-01", "U-MR12", "SAKURA-VN", "Vũ Thị Mai", "0978000012", "staff12@corp-member.vn", "Phòng Xuất nhập khẩu", "PENDING", None, "", "2026/12/06 09:24"),
        ("MR-13", "CP-06", "U-MR13", "CANON-TL", "Chiba Riku", "0978000013", "staff13@corp-member.vn", "Ban Dự án mới", "APPROVED", Some("U-AP01"), "", "2026/12/07 09:26"),
        ("MR-14", "CP-07", "U-MR14", "DENSO-VN", "Đỗ Quang Huy", "0978000014", "staff14@corp-member.vn", "Phòng Bảo trì", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/01 09:28"),
        ("MR-15", "CP-08", "U-MR15", "PANASONIC-VN", "Ono Saki", "0978000015", "staff15@corp-member.vn", "Phòng Kinh doanh", "PENDING", None, "", "2026/12/02 09:30"),
        ("MR-16", "CP-09", "U-MR16", "TOTO-VN", "Bùi Anh Đức", "0978000016", "staff16@corp-member.vn", "Phòng CNTT", "APPROVED", Some("U-AP01"), "", "2026/12/03 09:32"),
        ("MR-17", "CP-10", "U-MR17", "BROTHER-HP", "Kubo Daichi", "0978000017", "staff17@corp-member.vn", "Khối Sản xuất 1", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/04 09:34"),
        ("MR-18", "CP-11", "U-MR18", "NIDEC-HL", "Trần Thanh Tâm", "0978000018", "staff18@corp-member.vn", "Khối Sản xuất 2", "PENDING", None, "", "2026/12/05 09:36"),
        ("MR-19", "CP-12", "U-MR19", "SUMITOMO-TL2", "Anno Haru", "0978000019", "staff19@corp-member.vn", "Văn phòng TGĐ", "APPROVED", Some("U-AP01"), "", "2026/12/06 09:38"),
        ("MR-20", "CP-13", "U-MR20", "YAMAHA-NB", "Hoàng Hải Đăng", "0978000020", "staff20@corp-member.vn", "Phòng Pháp chế", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/07 09:40"),
        ("MR-21", "CP-14", "U-MR21", "HOYA-TL", "Sugiyama Aoi", "0978000021", "staff21@corp-member.vn", "Phòng Thiết kế", "PENDING", None, "", "2026/12/01 09:42"),
        ("MR-22", "CP-15", "U-MR22", "BRIDGESTONE-HP", "Ngô Phương Linh", "0978000022", "staff22@corp-member.vn", "Phòng Hành chính", "APPROVED", Some("U-AP01"), "", "2026/12/02 09:44"),
        ("MR-23", "CP-16", "U-MR23", "KYOCERA-HP", "Maruyama Kota", "0978000023", "staff23@corp-member.vn", "Phòng Logistics", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/03 09:46"),
        ("MR-24", "CP-17", "U-MR24", "MITSUBISHI-VN", "Đặng Quốc Việt", "0978000024", "staff24@corp-member.vn", "Phòng Tự động hóa", "PENDING", None, "", "2026/12/04 09:48"),
        ("MR-25", "CP-18", "U-MR25", "DAIKIN-HY", "Imai Mio", "0978000025", "staff25@corp-member.vn", "Phòng Kiểm toán", "APPROVED", Some("U-AP01"), "", "2026/12/05 09:50"),
        ("MR-26", "CP-19", "U-MR26", "HITACHI-VN", "Lương Thu Thủy", "0978000026", "staff26@corp-member.vn", "Phòng Đào tạo", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/06 09:52"),
        ("MR-27", "CP-06", "U-MR27", "CANON-TL", "Hirano Ren", "0978000027", "staff27@corp-member.vn", "Phòng Kỹ thuật khuôn", "PENDING", None, "", "2026/12/07 09:54"),
        ("MR-28", "CP-07", "U-MR28", "DENSO-VN", "Trịnh Minh Quân", "0978000028", "staff28@corp-member.vn", "Phòng An toàn HSE", "APPROVED", Some("U-AP01"), "", "2026/12/01 09:56"),
        ("MR-29", "CP-08", "U-MR29", "PANASONIC-VN", "Matsuda Yuna", "0978000029", "staff29@corp-member.vn", "Phòng Chăm sóc KH", "REJECTED", Some("U-AP01"), "Mã phòng ban chưa khớp danh sách nhân sự tháng 12", "2026/12/02 09:58"),
        ("MR-30", "CP-09", "U-MR30", "TOTO-VN", "Đinh Tuấn Anh", "0978000030", "staff30@corp-member.vn", "Phòng Vật tư", "PENDING", None, "", "2026/12/03 09:00"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO corporate_member_requests (id, customer_profile_id, account_id, company_code, full_name, phone, email, dept_vi, status, reviewed_by_account_id, reject_reason, created_at) ");
    qb.push_values(extra_member_requests, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_vehicles: &[(&str, &str, &str, &str, i64, &str, &str, &str, &str, i64, i64, &str, f64, f64)] = &[
        ("V09", "BR-01", "30K-509.20", "Toyota Camry 2.5Q (2024)", 5_i64, "B2", "Đen", "ブラック", "Black", 33150_i64, 0_i64, "2026-12-07", 21.05_f64, 105.8_f64),
        ("V10", "BR-01", "30K-510.21", "Toyota Alphard Executive (2024)", 7_i64, "B2", "Đen ánh kim", "パールブラック", "Pearl Black", 35500_i64, 1_i64, "2026-12-07", 21.05_f64, 105.8_f64),
        ("V11", "BR-01", "30K-511.22", "Kia Carnival Signature (2025)", 7_i64, "B2", "Trắng", "パールホワイト", "Pearl White", 37850_i64, 2_i64, "2026-12-07", 21.06_f64, 105.8_f64),
        ("V12", "BR-01", "30K-512.23", "Toyota Innova Cross HEV (2025)", 7_i64, "B2", "Bạc", "シルバー", "Silver", 40200_i64, 0_i64, "2026-12-07", 21.06_f64, 105.8_f64),
        ("V13", "BR-01", "30K-513.24", "Toyota Fortuner Legender (2024)", 7_i64, "B2", "Đen", "ブラック", "Black", 42550_i64, 1_i64, "2026-12-07", 21.07_f64, 105.8_f64),
        ("V14", "BR-01", "30K-514.25", "Ford Transit Limousine DCar (2024)", 10_i64, "D", "Đen", "ブラック", "Black", 44900_i64, 2_i64, "2026-12-07", 21.07_f64, 105.9_f64),
        ("V15", "BR-01", "30K-515.26", "Hyundai Solati 16-seat (2024)", 16_i64, "D", "Bạc", "シルバー", "Silver", 47250_i64, 0_i64, "2026-12-07", 21.08_f64, 105.9_f64),
        ("V16", "BR-01", "30K-516.27", "THACO Meadow 29-seat (2024)", 29_i64, "E", "Trắng - Xanh", "ホワイト・ブルー", "White-Blue", 49600_i64, 1_i64, "2026-12-07", 21.08_f64, 105.9_f64),
        ("V17", "BR-02", "15F-517.28", "Hyundai Universe 45-seat (2023)", 45_i64, "E", "Trắng - Đỏ", "ホワイト・レッド", "White-Red", 51950_i64, 2_i64, "2026-12-07", 21.09_f64, 105.9_f64),
        ("V18", "BR-02", "15F-518.29", "Mitsubishi Xpander Cross (2024)", 7_i64, "B2", "Xám", "グレー", "metallic Gray", 54300_i64, 0_i64, "2026-12-07", 21.09_f64, 105.9_f64),
        ("V19", "BR-02", "15F-519.30", "Toyota Camry 2.5Q (2024)", 5_i64, "B2", "Đen", "ブラック", "Black", 56650_i64, 1_i64, "2026-12-07", 21.1_f64, 105.9_f64),
        ("V20", "BR-02", "15F-520.31", "Toyota Alphard Executive (2024)", 7_i64, "B2", "Đen ánh kim", "パールブラック", "Pearl Black", 59000_i64, 2_i64, "2026-12-07", 21.1_f64, 105.9_f64),
        ("V21", "BR-03", "30K-521.32", "Kia Carnival Signature (2025)", 7_i64, "B2", "Trắng", "パールホワイト", "Pearl White", 61350_i64, 0_i64, "2026-12-07", 21.1_f64, 105.9_f64),
        ("V22", "BR-03", "30K-522.33", "Toyota Innova Cross HEV (2025)", 7_i64, "B2", "Bạc", "シルバー", "Silver", 63700_i64, 1_i64, "2026-12-07", 21.11_f64, 105.9_f64),
        ("V23", "BR-03", "30K-523.34", "Toyota Fortuner Legender (2024)", 7_i64, "B2", "Đen", "ブラック", "Black", 66050_i64, 2_i64, "2026-12-07", 21.11_f64, 105.9_f64),
        ("V24", "BR-04", "30K-524.35", "Ford Transit Limousine DCar (2024)", 10_i64, "D", "Đen", "ブラック", "Black", 68400_i64, 0_i64, "2026-12-07", 21.12_f64, 105.9_f64),
        ("V25", "BR-05", "30K-525.36", "Hyundai Solati 16-seat (2024)", 16_i64, "D", "Bạc", "シルバー", "Silver", 70750_i64, 1_i64, "2026-12-07", 21.12_f64, 105.9_f64),
        ("V26", "BR-06", "30K-526.37", "THACO Meadow 29-seat (2024)", 29_i64, "E", "Trắng - Xanh", "ホワイト・ブルー", "White-Blue", 73100_i64, 2_i64, "2026-12-07", 21.13_f64, 105.9_f64),
        ("V27", "BR-07", "30K-527.38", "Hyundai Universe 45-seat (2023)", 45_i64, "E", "Trắng - Đỏ", "ホワイト・レッド", "White-Red", 75450_i64, 6_i64, "2026-12-01", 21.13_f64, 105.9_f64),
        ("V28", "BR-08", "30K-528.39", "Mitsubishi Xpander Cross (2024)", 7_i64, "B2", "Xám", "グレー", "metallic Gray", 77800_i64, 6_i64, "2026-12-01", 21.14_f64, 105.9_f64),
        ("V29", "BR-09", "15F-529.40", "Toyota Camry 2.5Q (2024)", 5_i64, "B2", "Đen", "ブラック", "Black", 80150_i64, 6_i64, "2026-12-01", 21.14_f64, 105.9_f64),
        ("V30", "BR-10", "15F-530.41", "Toyota Alphard Executive (2024)", 7_i64, "B2", "Đen ánh kim", "パールブラック", "Pearl Black", 82500_i64, 6_i64, "2026-12-01", 21.14_f64, 105.9_f64),
        ("V31", "BR-11", "89A-531.42", "Kia Carnival Signature (2025)", 7_i64, "B2", "Trắng", "パールホワイト", "Pearl White", 84850_i64, 6_i64, "2026-12-01", 21.15_f64, 105.9_f64),
        ("V32", "BR-12", "89A-532.43", "Toyota Innova Cross HEV (2025)", 7_i64, "B2", "Bạc", "シルバー", "Silver", 87200_i64, 6_i64, "2026-12-01", 21.15_f64, 105.9_f64),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO vehicles (id, branch_id, plate_no, model_name, seats, min_license, color_vi, color_ja, color_en, current_odo_km, idle_days, last_active_date, gps_lat, gps_lng) ");
    qb.push_values(extra_vehicles, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11).push_bind(r.12).push_bind(r.13);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_maint: &[(&str, &str, &str, &str, &str, &str)] = &[
        ("MT-03", "V29", "REPAIR", "2026-12-06", "2026-12-09", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-04", "V30", "REGISTRY", "2026-12-06", "2026-12-09", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-05", "V31", "REPAINT", "2026-12-06", "2026-12-09", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-06", "V32", "REPAIR", "2026-12-06", "2026-12-09", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-07", "V09", "REGISTRY", "2026-12-11", "2026-12-12", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-08", "V10", "REPAINT", "2026-12-12", "2026-12-13", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-09", "V11", "REPAIR", "2026-12-13", "2026-12-14", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-10", "V12", "REGISTRY", "2026-12-18", "2026-12-19", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-11", "V13", "REPAINT", "2026-12-19", "2026-12-20", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-12", "V14", "REPAIR", "2026-12-20", "2026-12-21", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-13", "V15", "REGISTRY", "2026-12-21", "2026-12-22", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-14", "V16", "REPAINT", "2026-12-22", "2026-12-23", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-15", "V17", "REPAIR", "2026-12-24", "2026-12-25", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-16", "V18", "REGISTRY", "2026-12-24", "2026-12-25", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-17", "V19", "REPAINT", "2026-12-25", "2026-12-26", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-18", "V20", "REPAIR", "2026-12-25", "2026-12-26", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-19", "V21", "REGISTRY", "2026-12-26", "2026-12-27", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-20", "V22", "REPAINT", "2026-12-26", "2026-12-27", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-21", "V23", "REPAIR", "2026-12-27", "2026-12-28", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-22", "V24", "REGISTRY", "2026-12-27", "2026-12-28", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-23", "V25", "REPAINT", "2026-12-28", "2026-12-29", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-24", "V26", "REPAIR", "2026-12-28", "2026-12-29", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-25", "V27", "REGISTRY", "2026-12-07", "2026-12-08", "Đăng kiểm định kỳ & nộp phí đường bộ (Cần xe BU)"),
        ("MT-26", "V28", "REPAINT", "2026-12-12", "2026-12-13", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-27", "V09", "REPAIR", "2026-12-24", "2026-12-25", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
        ("MT-28", "V10", "REGISTRY", "2026-12-25", "2026-12-26", "Đăng kiểm định kỳ & nộp phí đường bộ"),
        ("MT-29", "V11", "REPAINT", "2026-12-26", "2026-12-27", "Đánh bóng sơn & dọn nội thất khử khuẩn chuẩn VIP"),
        ("MT-30", "V12", "REPAIR", "2026-12-27", "2026-12-28", "Bảo dưỡng phanh & thay dầu định kỳ 20,000km"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note) ");
    qb.push_values(extra_maint, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_warmups: &[(&str, &str, &str, &str, &str)] = &[
        ("WU-01", "V05", "2026-12-07", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-02", "V08", "2026-12-08", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-03", "V27", "2026-12-09", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-04", "V28", "2026-12-10", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-05", "V29", "2026-12-11", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-06", "V30", "2026-12-12", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-07", "V31", "2026-12-13", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-08", "V32", "2026-12-14", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-09", "V05", "2026-12-15", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-10", "V08", "2026-12-16", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-11", "V27", "2026-12-07", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-12", "V28", "2026-12-08", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-13", "V29", "2026-12-09", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-14", "V30", "2026-12-10", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
        ("WU-15", "V31", "2026-12-11", "U-ST01", "Nổ máy kiểm tra ắc quy & điều hòa 15 phút tại bãi"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO vehicle_warmup_schedules (id, vehicle_id, scheduled_date, created_by_account_id, note) ");
    qb.push_values(extra_warmups, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_drivers: &[(&str, &str, &str, &str, &str, Option<&str>, f64, &str, &str, &str)] = &[
        ("D09", "DRV-ACC-09", "BR-01", "B2", "VI,JA", Some("V09"), 5e+00_f64, "5 năm · Phục vụ chuyên gia KCN FDI", "経験5年・日系工業団地送迎担当", "5 yrs · FDI Industrial Park Chauffeur"),
        ("D10", "DRV-ACC-10", "BR-01", "B2", "VI,EN", Some("V10"), 5e+00_f64, "6 năm · Phục vụ chuyên gia KCN FDI", "経験6年・日系工業団地送迎担当", "6 yrs · FDI Industrial Park Chauffeur"),
        ("D11", "DRV-ACC-11", "BR-01", "B2", "VI", Some("V11"), 5e+00_f64, "7 năm · Phục vụ chuyên gia KCN FDI", "経験7年・日系工業団地送迎担当", "7 yrs · FDI Industrial Park Chauffeur"),
        ("D12", "DRV-ACC-12", "BR-01", "B2", "VI,EN,JA", Some("V12"), 5e+00_f64, "8 năm · Phục vụ chuyên gia KCN FDI", "経験8年・日系工業団地送迎担当", "8 yrs · FDI Industrial Park Chauffeur"),
        ("D13", "DRV-ACC-13", "BR-01", "B2", "VI,JA", Some("V13"), 5e+00_f64, "9 năm · Phục vụ chuyên gia KCN FDI", "経験9年・日系工業団地送迎担当", "9 yrs · FDI Industrial Park Chauffeur"),
        ("D14", "DRV-ACC-14", "BR-01", "D", "VI,EN", Some("V14"), 5e+00_f64, "10 năm · Phục vụ chuyên gia KCN FDI", "経験10年・日系工業団地送迎担当", "10 yrs · FDI Industrial Park Chauffeur"),
        ("D15", "DRV-ACC-15", "BR-01", "D", "VI", Some("V15"), 5e+00_f64, "11 năm · Phục vụ chuyên gia KCN FDI", "経験11年・日系工業団地送迎担当", "11 yrs · FDI Industrial Park Chauffeur"),
        ("D16", "DRV-ACC-16", "BR-01", "E", "VI,EN,JA", Some("V16"), 5e+00_f64, "4 năm · Phục vụ chuyên gia KCN FDI", "経験4年・日系工業団地送迎担当", "4 yrs · FDI Industrial Park Chauffeur"),
        ("D17", "DRV-ACC-17", "BR-02", "E", "VI,JA", Some("V17"), 5e+00_f64, "5 năm · Phục vụ chuyên gia KCN FDI", "経験5年・日系工業団地送迎担当", "5 yrs · FDI Industrial Park Chauffeur"),
        ("D18", "DRV-ACC-18", "BR-02", "B2", "VI,EN", Some("V18"), 5e+00_f64, "6 năm · Phục vụ chuyên gia KCN FDI", "経験6年・日系工業団地送迎担当", "6 yrs · FDI Industrial Park Chauffeur"),
        ("D19", "DRV-ACC-19", "BR-02", "B2", "VI", Some("V19"), 5e+00_f64, "7 năm · Phục vụ chuyên gia KCN FDI", "経験7年・日系工業団地送迎担当", "7 yrs · FDI Industrial Park Chauffeur"),
        ("D20", "DRV-ACC-20", "BR-02", "B2", "VI,EN,JA", Some("V20"), 5e+00_f64, "8 năm · Phục vụ chuyên gia KCN FDI", "経験8年・日系工業団地送迎担当", "8 yrs · FDI Industrial Park Chauffeur"),
        ("D21", "DRV-ACC-21", "BR-03", "C", "VI,JA", Some("V21"), 5e+00_f64, "9 năm · Phục vụ chuyên gia KCN FDI", "経験9年・日系工業団地送迎担当", "9 yrs · FDI Industrial Park Chauffeur"),
        ("D22", "DRV-ACC-22", "BR-03", "B2", "VI,EN", Some("V22"), 5e+00_f64, "10 năm · Phục vụ chuyên gia KCN FDI", "経験10年・日系工業団地送迎担当", "10 yrs · FDI Industrial Park Chauffeur"),
        ("D23", "DRV-ACC-23", "BR-03", "B2", "VI", Some("V23"), 5e+00_f64, "11 năm · Phục vụ chuyên gia KCN FDI", "経験11年・日系工業団地送迎担当", "11 yrs · FDI Industrial Park Chauffeur"),
        ("D24", "DRV-ACC-24", "BR-04", "D", "VI,EN,JA", Some("V24"), 5e+00_f64, "4 năm · Phục vụ chuyên gia KCN FDI", "経験4年・日系工業団地送迎担当", "4 yrs · FDI Industrial Park Chauffeur"),
        ("D25", "DRV-ACC-25", "BR-05", "D", "VI,JA", Some("V25"), 5e+00_f64, "5 năm · Phục vụ chuyên gia KCN FDI", "経験5年・日系工業団地送迎担当", "5 yrs · FDI Industrial Park Chauffeur"),
        ("D26", "DRV-ACC-26", "BR-06", "E", "VI,EN", Some("V26"), 5e+00_f64, "6 năm · Phục vụ chuyên gia KCN FDI", "経験6年・日系工業団地送迎担当", "6 yrs · FDI Industrial Park Chauffeur"),
        ("D27", "DRV-ACC-27", "BR-07", "E", "VI", Some("V27"), 5e+00_f64, "7 năm · Phục vụ chuyên gia KCN FDI", "経験7年・日系工業団地送迎担当", "7 yrs · FDI Industrial Park Chauffeur"),
        ("D28", "DRV-ACC-28", "BR-08", "C", "VI,EN,JA", Some("V28"), 5e+00_f64, "8 năm · Phục vụ chuyên gia KCN FDI", "経験8年・日系工業団地送迎担当", "8 yrs · FDI Industrial Park Chauffeur"),
        ("D29", "DRV-ACC-29", "BR-09", "B2", "VI,JA", Some("V29"), 5e+00_f64, "9 năm · Phục vụ chuyên gia KCN FDI", "経験9年・日系工業団地送迎担当", "9 yrs · FDI Industrial Park Chauffeur"),
        ("D30", "DRV-ACC-30", "BR-10", "B2", "VI,EN", Some("V30"), 5e+00_f64, "10 năm · Phục vụ chuyên gia KCN FDI", "経験10年・日系工業団地送迎担当", "10 yrs · FDI Industrial Park Chauffeur"),
        ("D31", "DRV-ACC-31", "BR-11", "B2", "VI", None, 5e+00_f64, "11 năm · Phục vụ chuyên gia KCN FDI", "経験11年・日系工業団地送迎担当", "11 yrs · FDI Industrial Park Chauffeur"),
        ("D32", "DRV-ACC-32", "BR-12", "B2", "VI,EN,JA", None, 5e+00_f64, "4 năm · Phục vụ chuyên gia KCN FDI", "経験4年・日系工業団地送迎担当", "4 yrs · FDI Industrial Park Chauffeur"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO driver_profiles (id, account_id, branch_id, license_class, spoken_langs_csv, default_vehicle_id, today_vehicle_id, rating, exp_vi, exp_ja, exp_en) ");
    qb.push_values(extra_drivers, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_leaves: &[(&str, &str, &str, &str, &str, &str, &str)] = &[
        ("LV-03", "D29", "2026-12-07", "2026-12-08", "ALL", "ANNUAL", "Nghỉ phép năm theo kế hoạch tháng 12"),
        ("LV-04", "D30", "2026-12-07", "2026-12-08", "AM", "PERSONAL", "Nghỉ việc riêng buổi sáng (đã bàn giao ca)"),
        ("LV-05", "D09", "2026-12-11", "2026-12-11", "ALL", "SICK", "Nghỉ khám sức khỏe định kỳ"),
        ("LV-06", "D10", "2026-12-12", "2026-12-12", "PM", "COMP", "Nghỉ bù tăng ca cuối tuần"),
        ("LV-07", "D11", "2026-12-13", "2026-12-13", "ALL", "ANNUAL", "Nghỉ phép năm theo kế hoạch tháng 12"),
        ("LV-08", "D12", "2026-12-14", "2026-12-14", "AM", "PERSONAL", "Nghỉ việc riêng buổi sáng (đã bàn giao ca)"),
        ("LV-09", "D13", "2026-12-18", "2026-12-18", "ALL", "SICK", "Nghỉ khám sức khỏe định kỳ"),
        ("LV-10", "D14", "2026-12-19", "2026-12-19", "PM", "COMP", "Nghỉ bù tăng ca cuối tuần"),
        ("LV-11", "D15", "2026-12-20", "2026-12-20", "ALL", "ANNUAL", "Nghỉ phép năm theo kế hoạch tháng 12"),
        ("LV-12", "D16", "2026-12-21", "2026-12-21", "AM", "PERSONAL", "Nghỉ việc riêng buổi sáng (đã bàn giao ca)"),
        ("LV-13", "D17", "2026-12-24", "2026-12-24", "ALL", "SICK", "Nghỉ khám sức khỏe định kỳ"),
        ("LV-14", "D18", "2026-12-24", "2026-12-24", "PM", "COMP", "Nghỉ bù tăng ca cuối tuần"),
        ("LV-15", "D19", "2026-12-25", "2026-12-25", "ALL", "ANNUAL", "Nghỉ phép năm theo kế hoạch tháng 12"),
        ("LV-16", "D20", "2026-12-25", "2026-12-25", "AM", "PERSONAL", "Nghỉ việc riêng buổi sáng (đã bàn giao ca)"),
        ("LV-17", "D21", "2026-12-26", "2026-12-26", "ALL", "SICK", "Nghỉ khám sức khỏe định kỳ"),
        ("LV-18", "D22", "2026-12-26", "2026-12-26", "PM", "COMP", "Nghỉ bù tăng ca cuối tuần"),
        ("LV-19", "D23", "2026-12-27", "2026-12-27", "ALL", "ANNUAL", "Nghỉ phép năm theo kế hoạch tháng 12"),
        ("LV-20", "D24", "2026-12-27", "2026-12-27", "AM", "PERSONAL", "Nghỉ việc riêng buổi sáng (đã bàn giao ca)"),
        ("LV-21", "D25", "2026-12-28", "2026-12-28", "ALL", "SICK", "Nghỉ khám sức khỏe định kỳ"),
        ("LV-22", "D26", "2026-12-28", "2026-12-28", "PM", "COMP", "Nghỉ bù tăng ca cuối tuần"),
        ("LV-23", "D27", "2026-12-11", "2026-12-11", "ALL", "ANNUAL", "Nghỉ phép năm theo kế hoạch tháng 12"),
        ("LV-24", "D28", "2026-12-12", "2026-12-12", "AM", "PERSONAL", "Nghỉ việc riêng buổi sáng (đã bàn giao ca)"),
        ("LV-25", "D09", "2026-12-22", "2026-12-22", "ALL", "SICK", "Nghỉ khám sức khỏe định kỳ"),
        ("LV-26", "D10", "2026-12-23", "2026-12-23", "PM", "COMP", "Nghỉ bù tăng ca cuối tuần"),
        ("LV-27", "D11", "2026-12-24", "2026-12-24", "ALL", "ANNUAL", "Nghỉ phép năm theo kế hoạch tháng 12"),
        ("LV-28", "D12", "2026-12-25", "2026-12-25", "AM", "PERSONAL", "Nghỉ việc riêng buổi sáng (đã bàn giao ca)"),
        ("LV-29", "D13", "2026-12-26", "2026-12-26", "ALL", "SICK", "Nghỉ khám sức khỏe định kỳ"),
        ("LV-30", "D14", "2026-12-27", "2026-12-27", "PM", "COMP", "Nghỉ bù tăng ca cuối tuần"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO driver_leave_periods (id, driver_id, from_date, to_date, session, leave_type, note) ");
    qb.push_values(extra_leaves, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    // Every FIXED and SHARED contract has a 100% unique (paired_driver_id, paired_vehicle_id) pair; SPOT contracts do not lock fixed pairs.
    let extra_contracts: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str, Option<&str>, Option<&str>, Option<&str>, i64, i64, &str)] = &[
        ("C05", "CP-06", "Canon Electronics Vietnam — HĐ #05 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", None, None, None, 100_i64, 14000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C06", "CP-07", "Denso Manufacturing Vietnam — HĐ #06 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", None, Some("D10"), Some("V10"), 120_i64, 15000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C07", "CP-08", "Panasonic System Networks VN — HĐ #07 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", Some("U-AP05"), Some("D11"), Some("V11"), 150_i64, 16000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C08", "CP-09", "TOTO Vietnam Co., Ltd. — HĐ #08 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", None, None, None, 80_i64, 18000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C09", "CP-10", "Brother Industries Hai Phong — HĐ #09 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", None, Some("D13"), Some("V13"), 100_i64, 14000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C10", "CP-11", "Nidec Hoa Lac Corporation — HĐ #10 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", Some("U-AP08"), Some("D14"), Some("V14"), 120_i64, 15000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C11", "CP-12", "Sumitomo Heavy Industries VN — HĐ #11 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", None, None, None, 150_i64, 16000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C12", "CP-13", "Yamaha Motor Vietnam — HĐ #12 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", None, Some("D16"), Some("V16"), 80_i64, 18000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C13", "CP-14", "Hoya Glass Disk Vietnam — HĐ #13 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", Some("U-AP11"), Some("D17"), Some("V17"), 100_i64, 14000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C14", "CP-15", "Bridgestone Tire Mfg Vietnam — HĐ #14 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", None, None, None, 120_i64, 15000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C15", "CP-16", "Kyocera Document Solutions VN — HĐ #15 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", None, Some("D19"), Some("V19"), 150_i64, 16000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C16", "CP-17", "Mitsubishi Electric Vietnam — HĐ #16 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", Some("U-AP14"), Some("D20"), Some("V20"), 80_i64, 18000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C17", "CP-18", "Daikin Air Conditioning VN — HĐ #17 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", None, None, None, 100_i64, 14000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C18", "CP-19", "Hitachi Astemo Hanoi — HĐ #18 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", None, Some("D22"), Some("V22"), 120_i64, 15000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C19", "CP-20", "Murata Manufacturing Da Nang — HĐ #19 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", Some("U-AP17"), Some("D23"), Some("V23"), 150_i64, 16000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C20", "CP-21", "Omron Healthcare Binh Duong — HĐ #20 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", None, None, None, 80_i64, 18000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C21", "CP-22", "Renesas Design Vietnam — HĐ #21 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", None, Some("D25"), Some("V25"), 100_i64, 14000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C22", "CP-23", "AEON Mall Vietnam Holdings — HĐ #22 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", Some("U-AP20"), Some("D26"), Some("V26"), 120_i64, 15000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C23", "CP-24", "Fujikin Vietnam R&D Center — HĐ #23 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", None, None, None, 150_i64, 16000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C24", "CP-06", "Canon Electronics Vietnam — HĐ #24 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", None, Some("D28"), Some("V28"), 80_i64, 18000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C25", "CP-07", "Denso Manufacturing Vietnam — HĐ #25 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", Some("U-AP04"), Some("D09"), Some("V09"), 100_i64, 14000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C26", "CP-08", "Panasonic System Networks VN — HĐ #26 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", None, None, None, 120_i64, 15000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C27", "CP-09", "TOTO Vietnam Co., Ltd. — HĐ #27 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", None, Some("D29"), Some("V29"), 150_i64, 16000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C28", "CP-10", "Brother Industries Hai Phong — HĐ #28 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", Some("U-AP07"), Some("D12"), Some("V12"), 80_i64, 18000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C29", "CP-11", "Nidec Hoa Lac Corporation — HĐ #29 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", None, None, None, 100_i64, 14000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C30", "CP-12", "Sumitomo Heavy Industries VN — HĐ #30 (FIXED)", "FIXED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", None, Some("D30"), Some("V30"), 120_i64, 15000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C31", "CP-13", "Yamaha Motor Vietnam — HĐ #31 (SHARED)", "SHARED", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri", "07:15", "17:30", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", Some("U-AP10"), Some("D15"), Some("V15"), 150_i64, 16000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
        ("C32", "CP-14", "Hoya Glass Disk Vietnam — HĐ #32 (SPOT)", "SPOT", "2026-01-01", "2027-06-30", "mon,tue,wed,thu,fri,sat", "07:15", "17:30", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", None, None, None, 80_i64, 18000_i64, "Đã bao gồm bảo hiểm hành khách & phí VETC cao tốc."),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO contracts (id, customer_profile_id, name, rental_model, start_date, end_date, operating_weekdays_csv, fixed_start_time, fixed_end_time, fixed_schedule_vi, fixed_schedule_ja, fixed_schedule_en, approver_account_id, paired_driver_id, paired_vehicle_id, daily_km_limit, excess_km_rate_vnd, contract_note) ");
    qb.push_values(extra_contracts, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11).push_bind(r.12).push_bind(r.13).push_bind(r.14).push_bind(r.15).push_bind(r.16).push_bind(r.17);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_contract_assigns: &[(&str, &str)] = &[
        ("C05", "U-AP03"),
        ("C06", "U-AP04"),
        ("C07", "U-AP05"),
        ("C08", "U-AP06"),
        ("C09", "U-AP07"),
        ("C10", "U-AP08"),
        ("C11", "U-AP09"),
        ("C12", "U-AP10"),
        ("C13", "U-AP11"),
        ("C14", "U-AP12"),
        ("C15", "U-AP13"),
        ("C16", "U-AP14"),
        ("C17", "U-AP15"),
        ("C18", "U-AP16"),
        ("C19", "U-AP17"),
        ("C20", "U-AP18"),
        ("C21", "U-AP19"),
        ("C22", "U-AP20"),
        ("C23", "U-AP21"),
        ("C24", "U-MR13"),
        ("C25", "U-MR28"),
        ("C26", "U-AP05"),
        ("C27", "U-MR16"),
        ("C28", "U-AP07"),
        ("C29", "U-AP08"),
        ("C30", "U-MR19"),
        ("C31", "U-AP10"),
        ("C32", "U-AP11"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO contract_assigned_accounts (contract_id, account_id) ");
    qb.push_values(extra_contract_assigns, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    crate::db::query("INSERT INTO booking_sequences (prefix, yymm, last_seq) VALUES ('CT', '2612', 100), ('BK', '2612', 100) ON CONFLICT (prefix, yymm) DO UPDATE SET last_seq = GREATEST(booking_sequences.last_seq, EXCLUDED.last_seq)")
        .execute(pool)
        .await?;

    // 78 clean, non-overlapping extended bookings with distinct real customer contacts
    let extra_bookings: &[(&str, &str, &str, Option<&str>, Option<&str>, Option<&str>, &str, i64, &str, &str, &str, &str, &str, &str, &str, &str, i64, Option<&str>, Option<&str>, &str, &str, &str, &str, i64, &str, &str, &str, &str, &str, i64, f64)] = &[
        ("BK-201", "BK-2612-0011", "BR-01", Some("C05"), Some("CP-06"), Some("U-AP03"), "SPOT", 0_i64, "Watanabe Koji", "0903100006", "watanabe@canon-tl.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 5_i64, Some("D09"), Some("V09"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 50.0_f64),
        ("BK-202", "CT-2612-0012", "BR-01", Some("C06"), Some("CP-07"), Some("U-AP04"), "FIXED", 0_i64, "Kobayashi Shin", "0903100007", "kobayashi@denso-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D10"), Some("V10"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 50.0_f64),
        ("BK-203", "BK-2612-0013", "BR-01", Some("C07"), Some("CP-08"), Some("U-AP05"), "SHARED", 0_i64, "Ito Masaru", "0903100008", "ito.masaru@panasonic-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D11"), Some("V11"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 50.0_f64),
        ("BK-204", "BK-2612-0014", "BR-01", Some("C08"), Some("CP-09"), Some("U-AP06"), "SPOT", 0_i64, "Nakamura Yuji", "0903100009", "nakamura@toto-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D12"), Some("V12"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 60.0_f64),
        ("BK-205", "CT-2612-0015", "BR-01", Some("C09"), Some("CP-10"), Some("U-AP07"), "FIXED", 0_i64, "Saito Kenichi", "0903100010", "saito@brother-hp.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D13"), Some("V13"), "GREEN", "CONFIRMED", "DONE", "CASH", 1800000_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 60.0_f64),
        ("BK-206", "BK-2612-0016", "BR-01", Some("C10"), Some("CP-11"), Some("U-AP08"), "SHARED", 0_i64, "Fujita Takashi", "0903100011", "fujita@nidec-hl.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 10_i64, Some("D14"), Some("V14"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 70.0_f64),
        ("BK-207", "BK-2612-0017", "BR-01", Some("C11"), Some("CP-12"), Some("U-AP09"), "SPOT", 0_i64, "Yoshida Akira", "0903100012", "yoshida@shi-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 16_i64, Some("D15"), Some("V15"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0_i64, "", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 70.0_f64),
        ("BK-208", "CT-2612-0018", "BR-01", Some("C12"), Some("CP-13"), Some("U-AP10"), "FIXED", 0_i64, "Matsumoto Ren", "0903100013", "matsumoto@yamaha-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 29_i64, Some("D16"), Some("V16"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 70.0_f64),
        ("BK-209", "BK-2612-0019", "BR-02", Some("C13"), Some("CP-14"), Some("U-AP11"), "SHARED", 0_i64, "Kimura Daiki", "0903100014", "kimura@hoya-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 45_i64, Some("D17"), Some("V17"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 80.0_f64),
        ("BK-210", "BK-2612-0020", "BR-02", Some("C14"), Some("CP-15"), Some("U-AP12"), "SPOT", 0_i64, "Kato Hiro", "0903100015", "kato@bridgestone-hp.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D18"), Some("V18"), "GREEN", "CONFIRMED", "ONBOARD", "CASH", 1800000_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 80.0_f64),
        ("BK-211", "CT-2612-0021", "BR-02", Some("C15"), Some("CP-16"), Some("U-AP13"), "FIXED", 0_i64, "Inoue Satoshi", "0903100016", "inoue@kyocera-hp.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 5_i64, Some("D19"), Some("V19"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 90.0_f64),
        ("BK-212", "BK-2612-0022", "BR-02", Some("C16"), Some("CP-17"), Some("U-AP14"), "SHARED", 0_i64, "Shimizu Haruki", "0903100017", "shimizu@mevn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D20"), Some("V20"), "GREEN", "CONFIRMED", "PICKUP", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-213", "BK-2612-0023", "BR-03", Some("C17"), Some("CP-18"), Some("U-AP15"), "SPOT", 0_i64, "Hayashi Kenta", "0903100018", "hayashi@daikin-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D21"), Some("V21"), "GREEN", "CONFIRMED", "PICKUP", "INVOICE", 0_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-214", "CT-2612-0024", "BR-03", Some("C18"), Some("CP-19"), Some("U-AP16"), "FIXED", 0_i64, "Mori Kazuki", "0903100019", "mori@hitachi-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D22"), Some("V22"), "GREEN", "CONFIRMED", "PICKUP", "INVOICE", 0_i64, "", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-215", "BK-2612-0025", "BR-03", Some("C19"), Some("CP-20"), Some("U-AP17"), "SHARED", 0_i64, "Abe Tetsuya", "0903100020", "abe@murata-dn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D23"), Some("V23"), "GREEN", "CONFIRMED", "PICKUP", "CASH", 1800000_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-216", "BK-2612-0026", "BR-04", Some("C20"), Some("CP-21"), Some("U-AP18"), "SPOT", 0_i64, "Yamaguchi Sho", "0903100021", "yamaguchi@omron-bd.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 10_i64, Some("D24"), Some("V24"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-217", "CT-2612-0027", "BR-05", Some("C21"), Some("CP-22"), Some("U-AP19"), "FIXED", 0_i64, "Hashimoto Rei", "0903100022", "hashimoto@renesas-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 16_i64, Some("D25"), Some("V25"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-218", "BK-2612-0028", "BR-06", Some("C22"), Some("CP-23"), Some("U-AP20"), "SHARED", 0_i64, "Ishikawa Tomoya", "0903100023", "ishikawa@aeon-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 29_i64, Some("D26"), Some("V26"), "YELLOW", "PENDING_CORP", "WAITING", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-219", "BK-2612-0029", "BR-07", Some("C23"), Some("CP-24"), Some("U-AP21"), "SPOT", 0_i64, "Ogawa Daisuke", "0903100024", "ogawa@fujikin-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 45_i64, Some("D27"), Some("V27"), "YELLOW", "NEED_SUB", "WAITING", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-220", "CT-2612-0030", "BR-08", Some("C24"), Some("CP-06"), Some("U-MR13"), "FIXED", 0_i64, "Chiba Riku", "0978000013", "staff13@corp-member.vn", "ja", "2026-12-07", "2026-12-07", "07:30", "12:00", 7_i64, Some("D28"), Some("V28"), "GREEN", "SUB_ASSIGNED", "WAITING", "CASH", 1800000_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-221", "BK-2612-0031", "BR-01", Some("C05"), Some("CP-06"), Some("U-AP03"), "SPOT", 0_i64, "Watanabe Koji", "0903100006", "watanabe@canon-tl.co.jp", "ja", "2026-12-07", "2026-12-07", "13:30", "17:30", 5_i64, Some("D09"), Some("V09"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "KCN Thăng Long ↔ Roygent Parks", "タンロン工業団地 ↔ ロイジェント", "Thang Long IP ↔ Roygent Parks", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-222", "BK-2612-0032", "BR-01", Some("C06"), Some("CP-07"), Some("U-AP04"), "FIXED", 0_i64, "Kobayashi Shin", "0903100007", "kobayashi@denso-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "13:30", "17:30", 7_i64, Some("D10"), Some("V10"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Khu CNC Hòa Lạc ↔ The Lancaster", "ホアラック ↔ ランカスター", "Hoa Lac Hi-Tech Park ↔ The Lancaster", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-223", "BK-2612-0033", "BR-01", Some("C07"), Some("CP-08"), Some("U-AP05"), "SHARED", 0_i64, "Ito Masaru", "0903100008", "ito.masaru@panasonic-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "13:30", "17:30", 7_i64, Some("D11"), Some("V11"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "KCN Thăng Long II ↔ Vinhomes Metropolis", "タンロンII工業団地 ↔ メトロポリス", "Thang Long II IP ↔ Metropolis", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-224", "BK-2612-0034", "BR-01", Some("C08"), Some("CP-09"), Some("U-AP06"), "SPOT", 0_i64, "Nakamura Yuji", "0903100009", "nakamura@toto-vn.co.jp", "ja", "2026-12-07", "2026-12-07", "13:30", "17:30", 7_i64, Some("D12"), Some("V12"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "KCN Nội Bài ↔ Fraser Suites", "ノイバイ工業団地 ↔ フレイザー", "Noi Bai IP ↔ Fraser Suites", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-225", "BK-2612-0035", "BR-01", Some("C09"), Some("CP-10"), Some("U-AP07"), "FIXED", 0_i64, "Saito Kenichi", "0903100010", "saito@brother-hp.co.jp", "ja", "2026-12-07", "2026-12-07", "13:30", "17:30", 7_i64, Some("D13"), Some("V13"), "GREEN", "CONFIRMED", "WAITING", "CASH", 1800000_i64, "", "KCN VSIP Hải Phòng ↔ Hotel Nikko", "VSIPハイフォン ↔ ニッコー", "VSIP Hai Phong ↔ Hotel Nikko", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-226", "BK-2612-0036", "BR-01", Some("C10"), Some("CP-11"), Some("U-AP08"), "SHARED", 0_i64, "Fujita Takashi", "0903100011", "fujita@nidec-hl.co.jp", "ja", "2026-12-07", "2026-12-07", "13:30", "17:30", 10_i64, Some("D14"), Some("V14"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "KCN Đồng Văn III ↔ Capital Place", "ドンバンIII ↔ キャピタルプレイス", "Dong Van III IP ↔ Capital Place", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1_i64, 0.0_f64),
        ("BK-301", "BK-2612-0041", "BR-01", None, Some("CP-34"), Some("U-SP12"), "SPOT", 0_i64, "Phạm Thanh Thảo", "0988100012", "thao.pham@artstudio.vn", "vi", "2026-12-07", "2026-12-07", "08:30", "16:30", 5_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Ciputra Tây Hồ ↔ Trung tâm Hội nghị Quốc gia", "シプトラ ↔ 国立国際会議場", "Ciputra ↔ National Convention Center", "https://maps.google.com/?q=National+Convention+Center+Hanoi", 0_i64, 0.0_f64),
        ("BK-302", "BK-2612-0042", "BR-01", None, Some("CP-07"), Some("U-AP04"), "SPOT", 0_i64, "Kobayashi Shin", "0903100007", "kobayashi@denso-vn.co.jp", "ja", "2026-12-08", "2026-12-08", "08:00", "17:00", 7_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=Hoa+Lac+Hi-Tech+Park", 0_i64, 0.0_f64),
        ("BK-303", "BK-2612-0043", "BR-01", None, Some("CP-08"), Some("U-AP05"), "SPOT", 0_i64, "Ito Masaru", "0903100008", "ito.masaru@panasonic-vn.co.jp", "vi", "2026-12-09", "2026-12-09", "08:00", "17:00", 10_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "https://maps.google.com/?q=KCN+Thang+Long+II", 0_i64, 0.0_f64),
        ("BK-304", "BK-2612-0044", "BR-01", None, Some("CP-09"), Some("U-AP06"), "SPOT", 0_i64, "Nakamura Yuji", "0903100009", "nakamura@toto-vn.co.jp", "ja", "2026-12-10", "2026-12-10", "08:00", "17:00", 16_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "https://maps.google.com/?q=KCN+Noi+Bai", 0_i64, 0.0_f64),
        ("BK-305", "BK-2612-0045", "BR-01", None, Some("CP-10"), Some("U-AP07"), "SPOT", 0_i64, "Saito Kenichi", "0903100010", "saito@brother-hp.co.jp", "vi", "2026-12-11", "2026-12-11", "08:00", "17:00", 29_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "https://maps.google.com/?q=VSIP+Hai+Phong", 0_i64, 0.0_f64),
        ("BK-306", "BK-2612-0046", "BR-01", None, Some("CP-11"), Some("U-AP08"), "SPOT", 0_i64, "Fujita Takashi", "0903100011", "fujita@nidec-hl.co.jp", "ja", "2026-12-12", "2026-12-12", "08:00", "17:00", 5_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "https://maps.google.com/?q=KCN+Dong+Van+3", 0_i64, 0.0_f64),
        ("BK-307", "BK-2612-0047", "BR-01", None, None, None, "WALKIN", 1_i64, "Mr. Kawamura Shinji", "0904111207", "kawamura.guest@shi-jp.co.jp", "vi", "2026-12-13", "2026-12-13", "08:00", "17:00", 7_i64, None, None, "YELLOW", "DRAFT", "WAITING", "CASH", 2200000_i64, "", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", "https://maps.google.com/?q=KCN+Binh+Xuyen+2", 0_i64, 0.0_f64),
        ("BK-308", "BK-2612-0048", "BR-01", None, Some("CP-13"), Some("U-AP10"), "SPOT", 0_i64, "Matsumoto Ren", "0903100013", "matsumoto@yamaha-vn.co.jp", "ja", "2026-12-14", "2026-12-14", "08:00", "17:00", 10_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 0_i64, 0.0_f64),
        ("BK-309", "BK-2612-0049", "BR-01", None, Some("CP-14"), Some("U-AP11"), "SPOT", 0_i64, "Kimura Daiki", "0903100014", "kimura@hoya-vn.co.jp", "vi", "2026-12-15", "2026-12-15", "08:00", "17:00", 16_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=Hoa+Lac+Hi-Tech+Park", 0_i64, 0.0_f64),
        ("BK-310", "BK-2612-0050", "BR-01", None, Some("CP-15"), Some("U-AP12"), "SPOT", 0_i64, "Kato Hiro", "0903100015", "kato@bridgestone-hp.co.jp", "ja", "2026-12-16", "2026-12-16", "08:00", "17:00", 29_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "https://maps.google.com/?q=KCN+Thang+Long+II", 0_i64, 0.0_f64),
        ("BK-311", "BK-2612-0051", "BR-01", None, Some("CP-16"), Some("U-AP13"), "SPOT", 0_i64, "Inoue Satoshi", "0903100016", "inoue@kyocera-hp.co.jp", "vi", "2026-12-17", "2026-12-17", "08:00", "17:00", 5_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "https://maps.google.com/?q=KCN+Noi+Bai", 0_i64, 0.0_f64),
        ("BK-312", "BK-2612-0052", "BR-01", None, Some("CP-17"), Some("U-AP14"), "SPOT", 0_i64, "Shimizu Haruki", "0903100017", "shimizu@mevn.co.jp", "ja", "2026-12-18", "2026-12-18", "08:00", "17:00", 7_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "https://maps.google.com/?q=VSIP+Hai+Phong", 0_i64, 0.0_f64),
        ("BK-313", "BK-2612-0053", "BR-01", None, Some("CP-18"), Some("U-AP15"), "SPOT", 0_i64, "Hayashi Kenta", "0903100018", "hayashi@daikin-vn.co.jp", "vi", "2026-12-19", "2026-12-19", "08:00", "17:00", 10_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "https://maps.google.com/?q=KCN+Dong+Van+3", 0_i64, 0.0_f64),
        ("BK-314", "BK-2612-0054", "BR-01", None, None, None, "WALKIN", 1_i64, "Mr. Takahashi Jun", "0904111214", "takahashi.jun@guest-jp.com", "ja", "2026-12-20", "2026-12-20", "08:00", "17:00", 16_i64, None, None, "YELLOW", "DRAFT", "WAITING", "CASH", 2200000_i64, "", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", "https://maps.google.com/?q=KCN+Binh+Xuyen+2", 0_i64, 0.0_f64),
        ("BK-315", "BK-2612-0055", "BR-01", None, Some("CP-20"), Some("U-AP17"), "SPOT", 0_i64, "Abe Tetsuya", "0903100020", "abe@murata-dn.co.jp", "vi", "2026-12-21", "2026-12-21", "08:00", "17:00", 29_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 0_i64, 0.0_f64),
        ("BK-316", "BK-2612-0056", "BR-01", None, Some("CP-21"), Some("U-AP18"), "SPOT", 0_i64, "Yamaguchi Sho", "0903100021", "yamaguchi@omron-bd.co.jp", "ja", "2026-12-22", "2026-12-22", "08:00", "17:00", 5_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=Hoa+Lac+Hi-Tech+Park", 0_i64, 0.0_f64),
        ("BK-317", "BK-2612-0057", "BR-01", None, Some("CP-22"), Some("U-AP19"), "SPOT", 0_i64, "Hashimoto Rei", "0903100022", "hashimoto@renesas-vn.co.jp", "vi", "2026-12-23", "2026-12-23", "08:00", "17:00", 7_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "https://maps.google.com/?q=KCN+Thang+Long+II", 0_i64, 0.0_f64),
        ("BK-318", "BK-2612-0058", "BR-01", None, Some("CP-23"), Some("U-AP20"), "SPOT", 0_i64, "Ishikawa Tomoya", "0903100023", "ishikawa@aeon-vn.co.jp", "ja", "2026-12-24", "2026-12-24", "08:00", "17:00", 10_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "https://maps.google.com/?q=KCN+Noi+Bai", 0_i64, 0.0_f64),
        ("BK-319", "BK-2612-0059", "BR-01", None, Some("CP-24"), Some("U-AP21"), "SPOT", 0_i64, "Ogawa Daisuke", "0903100024", "ogawa@fujikin-vn.co.jp", "vi", "2026-12-25", "2026-12-25", "08:00", "17:00", 16_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "https://maps.google.com/?q=VSIP+Hai+Phong", 0_i64, 0.0_f64),
        ("BK-320", "BK-2612-0060", "BR-01", None, Some("CP-25"), Some("U-SP03"), "SPOT", 0_i64, "Morita Kensuke", "0988100003", "morita.ken@gmail.com", "ja", "2026-12-26", "2026-12-26", "08:00", "17:00", 29_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "https://maps.google.com/?q=KCN+Dong+Van+3", 0_i64, 0.0_f64),
        ("BK-321", "BK-2612-0061", "BR-01", None, Some("CP-26"), Some("U-SP04"), "SPOT", 0_i64, "Lê Hoàng Bách", "0988100004", "bach.le@vietinvest.vn", "vi", "2026-12-07", "2026-12-07", "08:00", "17:00", 5_i64, None, None, "KEEP", "DRAFT", "WAITING", "CASH", 2200000_i64, "", "Starlake Tây Hồ Tây ↔ KCN Bình Xuyên II", "スターレイク ↔ ビンフック工業団地", "Starlake ↔ Binh Xuyen II IP", "https://maps.google.com/?q=KCN+Binh+Xuyen+2", 0_i64, 0.0_f64),
        ("BK-322", "BK-2612-0062", "BR-01", None, Some("CP-27"), Some("U-SP05"), "SPOT", 0_i64, "Hasegawa Yumi", "0988100005", "yumi.hasegawa@jp-mail.jp", "ja", "2026-12-08", "2026-12-08", "08:00", "17:00", 7_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Xuân Diệu ↔ KCN Thăng Long", "スアンジウ ↔ タンロン工業団地", "Xuan Dieu ↔ Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 0_i64, 0.0_f64),
        ("BK-323", "BK-2612-0063", "BR-01", None, Some("CP-28"), Some("U-SP06"), "SPOT", 0_i64, "Trần Thu Hương", "0988100006", "huong.tran@luxtravel.vn", "vi", "2026-12-09", "2026-12-09", "08:00", "17:00", 10_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ Khu CNC Hòa Lạc", "メトロポリス ↔ ホアラック", "Metropolis ↔ Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=Hoa+Lac+Hi-Tech+Park", 0_i64, 0.0_f64),
        ("BK-324", "BK-2612-0064", "BR-01", None, Some("CP-29"), Some("U-SP07"), "SPOT", 0_i64, "Nishimura Kohei", "0988100007", "kohei.nishi@outlook.jp", "ja", "2026-12-10", "2026-12-10", "08:00", "17:00", 16_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Kim Mã Thượng ↔ KCN Thăng Long II", "キムマー ↔ タンロンII工業団地", "Kim Ma Thuong ↔ Thang Long II IP", "https://maps.google.com/?q=KCN+Thang+Long+II", 0_i64, 0.0_f64),
        ("BK-325", "BK-2612-0065", "BR-01", None, Some("CP-30"), Some("U-SP08"), "SPOT", 0_i64, "Vũ Quốc Anh", "0988100008", "anh.vu@finbank.vn", "vi", "2026-12-11", "2026-12-11", "08:00", "17:00", 29_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Times City ↔ KCN Nội Bài", "タイムズシティ ↔ ノイバイ工業団地", "Times City ↔ Noi Bai IP", "https://maps.google.com/?q=KCN+Noi+Bai", 0_i64, 0.0_f64),
        ("BK-326", "BK-2612-0066", "BR-01", None, Some("CP-31"), Some("U-SP09"), "SPOT", 0_i64, "Aoki Haruna", "0988100009", "haruna.aoki@gmail.com", "ja", "2026-12-12", "2026-12-12", "08:00", "17:00", 5_i64, None, None, "YELLOW", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "https://maps.google.com/?q=VSIP+Hai+Phong", 0_i64, 0.0_f64),
        ("BK-327", "BK-2612-0067", "BR-01", None, Some("CP-32"), Some("U-SP10"), "SPOT", 0_i64, "Đặng Minh Châu", "0988100010", "chau.dang@medcare.vn", "vi", "2026-12-13", "2026-12-13", "08:00", "17:00", 7_i64, None, None, "KEEP", "DRAFT", "WAITING", "INVOICE", 0_i64, "", "Ecopark ↔ KCN Đồng Văn III", "エコパーク ↔ ドンバンIII", "Ecopark ↔ Dong Van III IP", "https://maps.google.com/?q=KCN+Dong+Van+3", 0_i64, 0.0_f64),
        ("BK-328", "BK-2612-0068", "BR-01", None, Some("CP-33"), Some("U-SP11"), "SPOT", 0_i64, "Okada Ryota", "0988100011", "ryota.okada@yahoo.co.jp", "ja", "2026-12-14", "2026-12-14", "08:00", "17:00", 10_i64, None, None, "YELLOW", "DRAFT", "WAITING", "CASH", 2200000_i64, "", "Phan Kế Bính ↔ KCN Bình Xuyên II", "ファンケービン ↔ ビンフック工業団地", "Phan Ke Binh ↔ Binh Xuyen II IP", "https://maps.google.com/?q=KCN+Binh+Xuyen+2", 0_i64, 0.0_f64),
        ("BK-401", "CT-2612-0071", "BR-01", Some("C02"), Some("CP-01"), Some("U-C01"), "SHARED", 0_i64, "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-01", "2026-12-01", "08:00", "16:30", 7_i64, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "VP Kim Mã → KCN Thăng Long", "キムマー → タンロン工業団地", "Kim Ma → Thang Long IP", "", 1_i64, 60.0_f64),
        ("BK-402", "CT-2612-0072", "BR-01", Some("C02"), Some("CP-01"), Some("U-C01"), "SHARED", 0_i64, "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-02", "2026-12-02", "08:00", "16:30", 7_i64, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "VP Kim Mã → KCN Thăng Long", "キムマー → タンロン工業団地", "Kim Ma → Thang Long IP", "", 1_i64, 60.0_f64),
        ("BK-403", "CT-2612-0073", "BR-01", Some("C02"), Some("CP-01"), Some("U-C01"), "SHARED", 0_i64, "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-03", "2026-12-03", "08:00", "16:30", 7_i64, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "VP Kim Mã → KCN Thăng Long", "キムマー → タンロン工業団地", "Kim Ma → Thang Long IP", "", 1_i64, 70.0_f64),
        ("BK-404", "CT-2612-0074", "BR-01", Some("C02"), Some("CP-01"), Some("U-C01"), "SHARED", 0_i64, "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-04", "2026-12-04", "08:00", "16:30", 7_i64, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "VP Kim Mã → KCN Thăng Long", "キムマー → タンロン工業団地", "Kim Ma → Thang Long IP", "", 1_i64, 70.0_f64),
        ("BK-405", "CT-2612-0075", "BR-01", Some("C02"), Some("CP-01"), Some("U-C01"), "SHARED", 0_i64, "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-05", "2026-12-05", "08:00", "16:30", 7_i64, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "VP Kim Mã → KCN Thăng Long", "キムマー → タンロン工業団地", "Kim Ma → Thang Long IP", "", 1_i64, 70.0_f64),
        ("BK-406", "CT-2612-0076", "BR-01", Some("C02"), Some("CP-01"), Some("U-C01"), "SHARED", 0_i64, "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", "2026-12-06", "2026-12-06", "08:00", "16:30", 7_i64, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0_i64, "", "VP Kim Mã → KCN Thăng Long", "キムマー → タンロン工業団地", "Kim Ma → Thang Long IP", "", 1_i64, 80.0_f64),
        ("BK-407", "CT-2612-0077", "BR-01", Some("C05"), Some("CP-06"), Some("U-AP03"), "SPOT", 0_i64, "Watanabe Koji", "0903100006", "watanabe@canon-tl.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 5_i64, Some("D09"), Some("V09"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "", 1_i64, 0.0_f64),
        ("BK-408", "CT-2612-0078", "BR-01", Some("C06"), Some("CP-07"), Some("U-AP04"), "FIXED", 0_i64, "Kobayashi Shin", "0903100007", "kobayashi@denso-vn.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 7_i64, Some("D10"), Some("V10"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "", 1_i64, 0.0_f64),
        ("BK-409", "CT-2612-0079", "BR-01", Some("C07"), Some("CP-08"), Some("U-AP05"), "SHARED", 0_i64, "Ito Masaru", "0903100008", "ito.masaru@panasonic-vn.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 7_i64, Some("D11"), Some("V11"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "", 1_i64, 0.0_f64),
        ("BK-410", "CT-2612-0080", "BR-01", Some("C08"), Some("CP-09"), Some("U-AP06"), "SPOT", 0_i64, "Nakamura Yuji", "0903100009", "nakamura@toto-vn.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 7_i64, Some("D12"), Some("V12"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "", 1_i64, 0.0_f64),
        ("BK-411", "CT-2612-0081", "BR-01", Some("C09"), Some("CP-10"), Some("U-AP07"), "FIXED", 0_i64, "Saito Kenichi", "0903100010", "saito@brother-hp.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 7_i64, Some("D13"), Some("V13"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "", 1_i64, 0.0_f64),
        ("BK-412", "CT-2612-0082", "BR-01", Some("C10"), Some("CP-11"), Some("U-AP08"), "SHARED", 0_i64, "Fujita Takashi", "0903100011", "fujita@nidec-hl.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 10_i64, Some("D14"), Some("V14"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "", 1_i64, 0.0_f64),
        ("BK-413", "CT-2612-0083", "BR-01", Some("C11"), Some("CP-12"), Some("U-AP09"), "SPOT", 0_i64, "Yoshida Akira", "0903100012", "yoshida@shi-vn.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 16_i64, Some("D15"), Some("V15"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", "", 1_i64, 0.0_f64),
        ("BK-414", "CT-2612-0084", "BR-01", Some("C12"), Some("CP-13"), Some("U-AP10"), "FIXED", 0_i64, "Matsumoto Ren", "0903100013", "matsumoto@yamaha-vn.co.jp", "ja", "2026-12-15", "2026-12-15", "07:30", "17:00", 29_i64, Some("D16"), Some("V16"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "", 1_i64, 0.0_f64),
        ("BK-415", "CT-2612-0085", "BR-02", Some("C13"), Some("CP-14"), Some("U-AP11"), "SHARED", 0_i64, "Kimura Daiki", "0903100014", "kimura@hoya-vn.co.jp", "ja", "2026-12-16", "2026-12-16", "07:30", "17:00", 45_i64, Some("D17"), Some("V17"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "", 1_i64, 0.0_f64),
        ("BK-416", "CT-2612-0086", "BR-02", Some("C14"), Some("CP-15"), Some("U-AP12"), "SPOT", 0_i64, "Kato Hiro", "0903100015", "kato@bridgestone-hp.co.jp", "ja", "2026-12-17", "2026-12-17", "07:30", "17:00", 7_i64, Some("D18"), Some("V18"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Vinhomes Metropolis ↔ KCN Thăng Long II", "メトロポリス ↔ タンロンII工業団地", "Metropolis ↔ Thang Long II IP", "", 1_i64, 0.0_f64),
        ("BK-417", "CT-2612-0087", "BR-02", Some("C15"), Some("CP-16"), Some("U-AP13"), "FIXED", 0_i64, "Inoue Satoshi", "0903100016", "inoue@kyocera-hp.co.jp", "ja", "2026-12-18", "2026-12-18", "07:30", "17:00", 5_i64, Some("D19"), Some("V19"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Fraser Suites ↔ KCN Nội Bài", "フレイザー ↔ ノイバイ工業団地", "Fraser Suites ↔ Noi Bai IP", "", 1_i64, 0.0_f64),
        ("BK-418", "CT-2612-0088", "BR-02", Some("C16"), Some("CP-17"), Some("U-AP14"), "SHARED", 0_i64, "Shimizu Haruki", "0903100017", "shimizu@mevn.co.jp", "ja", "2026-12-19", "2026-12-19", "07:30", "17:00", 7_i64, Some("D20"), Some("V20"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Hotel Nikko ↔ KCN VSIP Hải Phòng", "ニッコー ↔ VSIPハイフォン", "Hotel Nikko ↔ VSIP Hai Phong", "", 1_i64, 0.0_f64),
        ("BK-419", "CT-2612-0089", "BR-03", Some("C17"), Some("CP-18"), Some("U-AP15"), "SPOT", 0_i64, "Hayashi Kenta", "0903100018", "hayashi@daikin-vn.co.jp", "ja", "2026-12-20", "2026-12-20", "07:30", "17:00", 7_i64, Some("D21"), Some("V21"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Capital Place ↔ KCN Đồng Văn III", "キャピタルプレイス ↔ ドンバンIII", "Capital Place ↔ Dong Van III IP", "", 1_i64, 0.0_f64),
        ("BK-420", "CT-2612-0090", "BR-03", Some("C18"), Some("CP-19"), Some("U-AP16"), "FIXED", 0_i64, "Mori Kazuki", "0903100019", "mori@hitachi-vn.co.jp", "ja", "2026-12-21", "2026-12-21", "07:30", "17:00", 7_i64, Some("D22"), Some("V22"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Ciputra Tây Hồ ↔ KCN Bình Xuyên II", "シプトラ ↔ ビンフック工業団地", "Ciputra ↔ Binh Xuyen II IP", "", 1_i64, 0.0_f64),
        ("BK-421", "CT-2612-0091", "BR-03", Some("C19"), Some("CP-20"), Some("U-AP17"), "SHARED", 0_i64, "Abe Tetsuya", "0903100020", "abe@murata-dn.co.jp", "ja", "2026-12-22", "2026-12-22", "07:30", "17:00", 7_i64, Some("D23"), Some("V23"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "Roygent Parks ↔ KCN Thăng Long", "ロイジェント ↔ タンロン工業団地", "Roygent Parks ↔ Thang Long IP", "", 1_i64, 0.0_f64),
        ("BK-422", "CT-2612-0092", "BR-04", Some("C20"), Some("CP-21"), Some("U-AP18"), "SPOT", 0_i64, "Yamaguchi Sho", "0903100021", "yamaguchi@omron-bd.co.jp", "ja", "2026-12-23", "2026-12-23", "07:30", "17:00", 10_i64, Some("D24"), Some("V24"), "GREEN", "CONFIRMED", "WAITING", "INVOICE", 0_i64, "", "The Lancaster ↔ Khu CNC Hòa Lạc", "ランカスター ↔ ホアラック", "The Lancaster ↔ Hoa Lac Hi-Tech Park", "", 1_i64, 0.0_f64),
        ("BK-491", "BK-2612-0098", "BR-01", Some("C21"), Some("CP-22"), Some("U-AP19"), "SPOT", 0_i64, "Hashimoto Rei", "0903100022", "hashimoto@renesas-vn.co.jp", "ja", "2026-12-06", "2026-12-06", "13:30", "21:30", 7_i64, Some("D25"), Some("V25"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0_i64, "", "Lotte Liễu Giai → KCN Quế Võ Bắc Ninh", "ロッテ・リウザイ → クエヴォ工業団地", "Lotte Lieu Giai → Que Vo IP Bac Ninh", "", 1_i64, 74.5_f64),
        ("BK-492", "BK-2612-0099", "BR-01", None, None, None, "WALKIN", 1_i64, "Mr. Kobayashi — Đón chuyến muộn", "0988776655", "kobayashi.guest@gmail.com", "ja", "2026-12-06", "2026-12-06", "20:00", "23:00", 7_i64, Some("D26"), Some("V26"), "GREEN", "CONFIRMED", "WAITING", "CASH", 1200000_i64, "", "Sân bay Nội Bài T2 → Hotel Du Parc", "ノイバイ空港T2 → ホテル・デュ・パルク", "Noi Bai Airport T2 → Hotel Du Parc", "", 1_i64, 0.0_f64),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO bookings (id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id, rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang, start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id, color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info, route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km) ");
    qb.push_values(extra_bookings, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11).push_bind(r.12).push_bind(r.13).push_bind(r.14).push_bind(r.15).push_bind(r.16).push_bind(r.17).push_bind(r.18).push_bind(r.19).push_bind(r.20).push_bind(r.21).push_bind(r.22).push_bind(r.23).push_bind(r.24).push_bind(r.25).push_bind(r.26).push_bind(r.27).push_bind(r.28).push_bind(r.29).push_bind(r.30);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    // Monthly-off schedules strictly on FIXED contracts on dates with zero active trips or maintenance on those vehicles
    let extra_monthly_offs: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str)] = &[
        ("MO-03", "C06", "V10", "D10", "2026-12-08", "U-AP04", "Khách báo nghỉ xe hợp đồng ngày 2026-12-08 — Mở vào quỹ xe trống", "2026-12-08 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-08 — Released to Available Pool"),
        ("MO-04", "C06", "V10", "D10", "2026-12-09", "U-AP04", "Khách báo nghỉ xe hợp đồng ngày 2026-12-09 — Mở vào quỹ xe trống", "2026-12-09 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-09 — Released to Available Pool"),
        ("MO-05", "C09", "V13", "D13", "2026-12-10", "U-AP07", "Khách báo nghỉ xe hợp đồng ngày 2026-12-10 — Mở vào quỹ xe trống", "2026-12-10 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-10 — Released to Available Pool"),
        ("MO-06", "C09", "V13", "D13", "2026-12-11", "U-AP07", "Khách báo nghỉ xe hợp đồng ngày 2026-12-11 — Mở vào quỹ xe trống", "2026-12-11 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-11 — Released to Available Pool"),
        ("MO-07", "C12", "V16", "D16", "2026-12-12", "U-AP10", "Khách báo nghỉ xe hợp đồng ngày 2026-12-12 — Mở vào quỹ xe trống", "2026-12-12 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-12 — Released to Available Pool"),
        ("MO-08", "C12", "V16", "D16", "2026-12-16", "U-AP10", "Khách báo nghỉ xe hợp đồng ngày 2026-12-16 — Mở vào quỹ xe trống", "2026-12-16 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-16 — Released to Available Pool"),
        ("MO-09", "C15", "V19", "D19", "2026-12-15", "U-AP13", "Khách báo nghỉ xe hợp đồng ngày 2026-12-15 — Mở vào quỹ xe trống", "2026-12-15 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-15 — Released to Available Pool"),
        ("MO-10", "C15", "V19", "D19", "2026-12-16", "U-AP13", "Khách báo nghỉ xe hợp đồng ngày 2026-12-16 — Mở vào quỹ xe trống", "2026-12-16 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-16 — Released to Available Pool"),
        ("MO-11", "C18", "V22", "D22", "2026-12-17", "U-AP16", "Khách báo nghỉ xe hợp đồng ngày 2026-12-17 — Mở vào quỹ xe trống", "2026-12-17 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-17 — Released to Available Pool"),
        ("MO-12", "C18", "V22", "D22", "2026-12-18", "U-AP16", "Khách báo nghỉ xe hợp đồng ngày 2026-12-18 — Mở vào quỹ xe trống", "2026-12-18 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-18 — Released to Available Pool"),
        ("MO-13", "C21", "V25", "D25", "2026-12-19", "U-AP19", "Khách báo nghỉ xe hợp đồng ngày 2026-12-19 — Mở vào quỹ xe trống", "2026-12-19 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-19 — Released to Available Pool"),
        ("MO-14", "C21", "V25", "D25", "2026-12-22", "U-AP19", "Khách báo nghỉ xe hợp đồng ngày 2026-12-22 — Mở vào quỹ xe trống", "2026-12-22 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-22 — Released to Available Pool"),
        ("MO-15", "C24", "V28", "D28", "2026-12-16", "U-MR13", "Khách báo nghỉ xe hợp đồng ngày 2026-12-16 — Mở vào quỹ xe trống", "2026-12-16 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-16 — Released to Available Pool"),
        ("MO-16", "C24", "V28", "D28", "2026-12-23", "U-MR13", "Khách báo nghỉ xe hợp đồng ngày 2026-12-23 — Mở vào quỹ xe trống", "2026-12-23 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-23 — Released to Available Pool"),
        ("MO-17", "C27", "V29", "D29", "2026-12-16", "U-MR16", "Khách báo nghỉ xe hợp đồng ngày 2026-12-16 — Mở vào quỹ xe trống", "2026-12-16 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-16 — Released to Available Pool"),
        ("MO-18", "C27", "V29", "D29", "2026-12-24", "U-MR16", "Khách báo nghỉ xe hợp đồng ngày 2026-12-24 — Mở vào quỹ xe trống", "2026-12-24 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-24 — Released to Available Pool"),
        ("MO-19", "C30", "V30", "D30", "2026-12-17", "U-MR19", "Khách báo nghỉ xe hợp đồng ngày 2026-12-17 — Mở vào quỹ xe trống", "2026-12-17 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-17 — Released to Available Pool"),
        ("MO-20", "C30", "V30", "D30", "2026-12-25", "U-MR19", "Khách báo nghỉ xe hợp đồng ngày 2026-12-25 — Mở vào quỹ xe trống", "2026-12-25 月極車両運休連絡 — 空き車両プール開放", "Monthly contract car off on 2026-12-25 — Released to Available Pool"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO monthly_off_schedules (id, contract_id, vehicle_id, driver_id, off_date, reported_by_account_id, note_vi, note_ja, note_en) ");
    qb.push_values(extra_monthly_offs, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_mileage: &[(&str, &str, &str, &str, &str, &str, f64, Option<f64>, &str, i64, i64, f64, i64, i64, Option<&str>)] = &[
        ("ML-05", "2026-12-07", "V09", "D09", "C05", "CP-06", 2e+02_f64, Some(158.5_f64), "Cộng bù Km đường tránh tắc cầu Thanh Trì", 100_i64, 14000_i64, 6e+01_f64, 819000_i64, 0_i64, None),
        ("ML-06", "2026-12-07", "V10", "D10", "C06", "CP-07", 2e+02_f64, None, "", 120_i64, 15000_i64, 4e+01_f64, 645000_i64, 1_i64, Some("2026-12-07T19:15:00Z")),
        ("ML-07", "2026-12-07", "V11", "D11", "C07", "CP-08", 2e+02_f64, None, "", 150_i64, 16000_i64, 3e+01_f64, 416000_i64, 0_i64, None),
        ("ML-08", "2026-12-07", "V12", "D12", "C08", "CP-09", 9e+01_f64, None, "", 80_i64, 18000_i64, 1e+01_f64, 252000_i64, 0_i64, None),
        ("ML-09", "2026-12-07", "V13", "D13", "C09", "CP-10", 1e+02_f64, None, "", 100_i64, 14000_i64, 7e+00_f64, 98000_i64, 1_i64, Some("2026-12-07T19:15:00Z")),
        ("ML-10", "2026-12-07", "V14", "D14", "C10", "CP-11", 1e+02_f64, Some(128.5_f64), "Cộng bù Km đường tránh tắc cầu Thanh Trì", 120_i64, 15000_i64, 8e+00_f64, 127500_i64, 0_i64, None),
        ("ML-11", "2026-12-07", "V15", "D15", "C11", "CP-12", 1e+02_f64, None, "", 150_i64, 16000_i64, 0e+00_f64, 0_i64, 0_i64, None),
        ("ML-12", "2026-12-07", "V16", "D16", "C12", "CP-13", 1e+02_f64, None, "", 80_i64, 18000_i64, 7e+01_f64, 1188000_i64, 1_i64, Some("2026-12-07T19:15:00Z")),
        ("ML-13", "2026-12-07", "V17", "D17", "C13", "CP-14", 2e+02_f64, None, "", 100_i64, 14000_i64, 6e+01_f64, 826000_i64, 0_i64, None),
        ("ML-14", "2026-12-07", "V18", "D18", "C14", "CP-15", 2e+02_f64, None, "", 120_i64, 15000_i64, 5e+01_f64, 780000_i64, 0_i64, None),
        ("ML-15", "2026-12-06", "V19", "D19", "C15", "CP-16", 9e+01_f64, Some(98.5_f64), "Cộng bù Km đường tránh tắc cầu Thanh Trì", 150_i64, 16000_i64, 0e+00_f64, 0_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-16", "2026-12-06", "V20", "D20", "C16", "CP-17", 1e+02_f64, None, "", 80_i64, 18000_i64, 2e+01_f64, 414000_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-17", "2026-12-06", "V21", "D21", "C17", "CP-18", 1e+02_f64, None, "", 100_i64, 14000_i64, 2e+01_f64, 224000_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-18", "2026-12-06", "V22", "D22", "C18", "CP-19", 1e+02_f64, None, "", 120_i64, 15000_i64, 9e+00_f64, 135000_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-19", "2026-12-06", "V23", "D23", "C19", "CP-20", 1e+02_f64, None, "", 150_i64, 16000_i64, 0e+00_f64, 0_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-20", "2026-12-06", "V24", "D24", "C20", "CP-21", 2e+02_f64, Some(163.5_f64), "Cộng bù Km đường tránh tắc cầu Thanh Trì", 80_i64, 18000_i64, 8e+01_f64, 1503000_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-21", "2026-12-06", "V25", "D25", "C21", "CP-22", 2e+02_f64, None, "", 100_i64, 14000_i64, 7e+01_f64, 952000_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-22", "2026-12-06", "V26", "D26", "C22", "CP-23", 9e+01_f64, None, "", 120_i64, 15000_i64, 0e+00_f64, 0_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-23", "2026-12-06", "V27", "D27", "C23", "CP-24", 1e+02_f64, None, "", 150_i64, 16000_i64, 0e+00_f64, 0_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-24", "2026-12-06", "V28", "D28", "C24", "CP-06", 1e+02_f64, None, "", 80_i64, 18000_i64, 3e+01_f64, 576000_i64, 1_i64, Some("2026-12-06T19:15:00Z")),
        ("ML-25", "2026-12-05", "V09", "D09", "C05", "CP-06", 1e+02_f64, Some(133.5_f64), "Cộng bù Km đường tránh tắc cầu Thanh Trì", 100_i64, 14000_i64, 3e+01_f64, 469000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-26", "2026-12-05", "V10", "D10", "C06", "CP-07", 1e+02_f64, None, "", 120_i64, 15000_i64, 2e+01_f64, 270000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-27", "2026-12-05", "V11", "D11", "C07", "CP-08", 2e+02_f64, None, "", 150_i64, 16000_i64, 1e+00_f64, 16000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-28", "2026-12-05", "V12", "D12", "C08", "CP-09", 2e+02_f64, None, "", 80_i64, 18000_i64, 8e+01_f64, 1512000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-29", "2026-12-05", "V13", "D13", "C09", "CP-10", 2e+02_f64, None, "", 100_i64, 14000_i64, 8e+01_f64, 1078000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-30", "2026-12-05", "V14", "D14", "C10", "CP-11", 1e+02_f64, Some(103.5_f64), "Cộng bù Km đường tránh tắc cầu Thanh Trì", 120_i64, 15000_i64, 0e+00_f64, 0_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-31", "2026-12-05", "V15", "D15", "C11", "CP-12", 1e+02_f64, None, "", 150_i64, 16000_i64, 0e+00_f64, 0_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-32", "2026-12-05", "V16", "D16", "C12", "CP-13", 1e+02_f64, None, "", 80_i64, 18000_i64, 4e+01_f64, 738000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-33", "2026-12-05", "V17", "D17", "C13", "CP-14", 1e+02_f64, None, "", 100_i64, 14000_i64, 3e+01_f64, 476000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
        ("ML-34", "2026-12-05", "V18", "D18", "C14", "CP-15", 1e+02_f64, None, "", 120_i64, 15000_i64, 3e+01_f64, 405000_i64, 1_i64, Some("2026-12-05T19:15:00Z")),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO daily_mileage_settlements (id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id, gps_km, adjusted_km, adjust_reason, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled, settled_at) ");
    qb.push_values(extra_mileage, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11).push_bind(r.12).push_bind(r.13).push_bind(r.14);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_rooms: &[(&str, &str, Option<&str>, Option<&str>, Option<&str>, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str, i64)] = &[
        ("ROOM-TRIP-201", "TRIP_GROUP", Some("BK-201"), Some("U-AP03"), Some("D09"), "Chuyên gia Canon #01", "Vũ Văn Thành", "BK-2612-0011", "30K-509.20", "BK-2612-0011 · Chuyên gia Canon #01 & Vũ Văn Thành", "BK-2612-0011 · Chuyên gia Canon #01 & Vũ Văn Thành", "BK-2612-0011 · Chuyên gia Canon #01 & Vũ Văn Thành", "07/12 · 30K-509.20 · Đúng giờ", "12/07 · 30K-509.20 · 定刻運行", "07/12 · 30K-509.20 · On time", 0_i64),
        ("ROOM-TRIP-202", "TRIP_GROUP", Some("BK-202"), Some("U-AP04"), Some("D10"), "Chuyên gia Denso #02", "Đặng Văn Hòa", "CT-2612-0012", "30K-510.21", "CT-2612-0012 · Chuyên gia Denso #02 & Đặng Văn Hòa", "CT-2612-0012 · Chuyên gia Denso #02 & Đặng Văn Hòa", "CT-2612-0012 · Chuyên gia Denso #02 & Đặng Văn Hòa", "07/12 · 30K-510.21 · Đúng giờ", "12/07 · 30K-510.21 · 定刻運行", "07/12 · 30K-510.21 · On time", 0_i64),
        ("ROOM-TRIP-203", "TRIP_GROUP", Some("BK-203"), Some("U-AP05"), Some("D11"), "Chuyên gia Panasonic #03", "Bùi Quốc Tuấn", "BK-2612-0013", "30K-511.22", "BK-2612-0013 · Chuyên gia Panasonic #03 & Bùi Quốc Tuấn", "BK-2612-0013 · Chuyên gia Panasonic #03 & Bùi Quốc Tuấn", "BK-2612-0013 · Chuyên gia Panasonic #03 & Bùi Quốc Tuấn", "07/12 · 30K-511.22 · Đúng giờ", "12/07 · 30K-511.22 · 定刻運行", "07/12 · 30K-511.22 · On time", 0_i64),
        ("ROOM-TRIP-204", "TRIP_GROUP", Some("BK-204"), Some("U-AP06"), Some("D12"), "Chuyên gia TOTO #04", "Hoàng Văn Phúc", "BK-2612-0014", "30K-512.23", "BK-2612-0014 · Chuyên gia TOTO #04 & Hoàng Văn Phúc", "BK-2612-0014 · Chuyên gia TOTO #04 & Hoàng Văn Phúc", "BK-2612-0014 · Chuyên gia TOTO #04 & Hoàng Văn Phúc", "07/12 · 30K-512.23 · Đúng giờ", "12/07 · 30K-512.23 · 定刻運行", "07/12 · 30K-512.23 · On time", 0_i64),
        ("ROOM-TRIP-205", "TRIP_GROUP", Some("BK-205"), Some("U-AP07"), Some("D13"), "Chuyên gia Brother #05", "Đỗ Minh Tiến", "CT-2612-0015", "30K-513.24", "CT-2612-0015 · Chuyên gia Brother #05 & Đỗ Minh Tiến", "CT-2612-0015 · Chuyên gia Brother #05 & Đỗ Minh Tiến", "CT-2612-0015 · Chuyên gia Brother #05 & Đỗ Minh Tiến", "07/12 · 30K-513.24 · Đúng giờ", "12/07 · 30K-513.24 · 定刻運行", "07/12 · 30K-513.24 · On time", 0_i64),
        ("ROOM-TRIP-206", "TRIP_GROUP", Some("BK-206"), Some("U-AP08"), Some("D14"), "Chuyên gia Nidec #06", "Phan Văn Lợi", "BK-2612-0016", "30K-514.25", "BK-2612-0016 · Chuyên gia Nidec #06 & Phan Văn Lợi", "BK-2612-0016 · Chuyên gia Nidec #06 & Phan Văn Lợi", "BK-2612-0016 · Chuyên gia Nidec #06 & Phan Văn Lợi", "07/12 · 30K-514.25 · Đúng giờ", "12/07 · 30K-514.25 · 定刻運行", "07/12 · 30K-514.25 · On time", 0_i64),
        ("ROOM-TRIP-207", "TRIP_GROUP", Some("BK-207"), Some("U-AP09"), Some("D15"), "Chuyên gia Sumitomo #07", "Ngô Văn Sơn", "BK-2612-0017", "30K-515.26", "BK-2612-0017 · Chuyên gia Sumitomo #07 & Ngô Văn Sơn", "BK-2612-0017 · Chuyên gia Sumitomo #07 & Ngô Văn Sơn", "BK-2612-0017 · Chuyên gia Sumitomo #07 & Ngô Văn Sơn", "07/12 · 30K-515.26 · Đúng giờ", "12/07 · 30K-515.26 · 定刻運行", "07/12 · 30K-515.26 · On time", 0_i64),
        ("ROOM-TRIP-208", "TRIP_GROUP", Some("BK-208"), Some("U-AP10"), Some("D16"), "Chuyên gia Yamaha #08", "Lương Văn Hải", "CT-2612-0018", "30K-516.27", "CT-2612-0018 · Chuyên gia Yamaha #08 & Lương Văn Hải", "CT-2612-0018 · Chuyên gia Yamaha #08 & Lương Văn Hải", "CT-2612-0018 · Chuyên gia Yamaha #08 & Lương Văn Hải", "07/12 · 30K-516.27 · Đúng giờ", "12/07 · 30K-516.27 · 定刻運行", "07/12 · 30K-516.27 · On time", 0_i64),
        ("ROOM-TRIP-209", "TRIP_GROUP", Some("BK-209"), Some("U-AP11"), Some("D17"), "Chuyên gia Hoya #09", "Trịnh Văn Kiên", "BK-2612-0019", "15F-517.28", "BK-2612-0019 · Chuyên gia Hoya #09 & Trịnh Văn Kiên", "BK-2612-0019 · Chuyên gia Hoya #09 & Trịnh Văn Kiên", "BK-2612-0019 · Chuyên gia Hoya #09 & Trịnh Văn Kiên", "07/12 · 15F-517.28 · Đúng giờ", "12/07 · 15F-517.28 · 定刻運行", "07/12 · 15F-517.28 · On time", 0_i64),
        ("ROOM-TRIP-210", "TRIP_GROUP", Some("BK-210"), Some("U-AP12"), Some("D18"), "Chuyên gia Bridgestone #10", "Đinh Văn Bình", "BK-2612-0020", "15F-518.29", "BK-2612-0020 · Chuyên gia Bridgestone #10 & Đinh Văn Bình", "BK-2612-0020 · Chuyên gia Bridgestone #10 & Đinh Văn Bình", "BK-2612-0020 · Chuyên gia Bridgestone #10 & Đinh Văn Bình", "07/12 · 15F-518.29 · Đúng giờ", "12/07 · 15F-518.29 · 定刻運行", "07/12 · 15F-518.29 · On time", 0_i64),
        ("ROOM-TRIP-211", "TRIP_GROUP", Some("BK-211"), Some("U-AP13"), Some("D19"), "Chuyên gia Kyocera #11", "Tạ Văn Thắng", "CT-2612-0021", "15F-519.30", "CT-2612-0021 · Chuyên gia Kyocera #11 & Tạ Văn Thắng", "CT-2612-0021 · Chuyên gia Kyocera #11 & Tạ Văn Thắng", "CT-2612-0021 · Chuyên gia Kyocera #11 & Tạ Văn Thắng", "07/12 · 15F-519.30 · Đúng giờ", "12/07 · 15F-519.30 · 定刻運行", "07/12 · 15F-519.30 · On time", 0_i64),
        ("ROOM-TRIP-212", "TRIP_GROUP", Some("BK-212"), Some("U-AP14"), Some("D20"), "Chuyên gia Mitsubishi #12", "Phùng Văn Đạt", "BK-2612-0022", "15F-520.31", "BK-2612-0022 · Chuyên gia Mitsubishi #12 & Phùng Văn Đạt", "BK-2612-0022 · Chuyên gia Mitsubishi #12 & Phùng Văn Đạt", "BK-2612-0022 · Chuyên gia Mitsubishi #12 & Phùng Văn Đạt", "07/12 · 15F-520.31 · Đúng giờ", "12/07 · 15F-520.31 · 定刻運行", "07/12 · 15F-520.31 · On time", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP03", "CUS_ADMIN", None, Some("U-AP03"), None, "Watanabe Koji", "", "", "", "Watanabe Koji (Canon Electronics Vietnam)", "Watanabe Koji様（Canon Electronics Vietnam）", "Watanabe Koji (Canon Electronics Vietnam)", "Canon Electronics Vietnam", "Canon Electronics Vietnam", "Canon Electronics Vietnam", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP04", "CUS_ADMIN", None, Some("U-AP04"), None, "Kobayashi Shin", "", "", "", "Kobayashi Shin (Denso Manufacturing Vietnam)", "Kobayashi Shin様（Denso Manufacturing Vietnam）", "Kobayashi Shin (Denso Manufacturing Vietnam)", "Denso Manufacturing Vietnam", "Denso Manufacturing Vietnam", "Denso Manufacturing Vietnam", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP05", "CUS_ADMIN", None, Some("U-AP05"), None, "Ito Masaru", "", "", "", "Ito Masaru (Panasonic System Networks VN)", "Ito Masaru様（Panasonic System Networks VN）", "Ito Masaru (Panasonic System Networks VN)", "Panasonic System Networks VN", "Panasonic System Networks VN", "Panasonic System Networks VN", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP06", "CUS_ADMIN", None, Some("U-AP06"), None, "Nakamura Yuji", "", "", "", "Nakamura Yuji (TOTO Vietnam Co., Ltd.)", "Nakamura Yuji様（TOTO Vietnam Co., Ltd.）", "Nakamura Yuji (TOTO Vietnam Co., Ltd.)", "TOTO Vietnam Co., Ltd.", "TOTO Vietnam Co., Ltd.", "TOTO Vietnam Co., Ltd.", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP07", "CUS_ADMIN", None, Some("U-AP07"), None, "Saito Kenichi", "", "", "", "Saito Kenichi (Brother Industries Hai Phong)", "Saito Kenichi様（Brother Industries Hai Phong）", "Saito Kenichi (Brother Industries Hai Phong)", "Brother Industries Hai Phong", "Brother Industries Hai Phong", "Brother Industries Hai Phong", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP08", "CUS_ADMIN", None, Some("U-AP08"), None, "Fujita Takashi", "", "", "", "Fujita Takashi (Nidec Hoa Lac Corporation)", "Fujita Takashi様（Nidec Hoa Lac Corporation）", "Fujita Takashi (Nidec Hoa Lac Corporation)", "Nidec Hoa Lac Corporation", "Nidec Hoa Lac Corporation", "Nidec Hoa Lac Corporation", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP09", "CUS_ADMIN", None, Some("U-AP09"), None, "Yoshida Akira", "", "", "", "Yoshida Akira (Sumitomo Heavy Industries VN)", "Yoshida Akira様（Sumitomo Heavy Industries VN）", "Yoshida Akira (Sumitomo Heavy Industries VN)", "Sumitomo Heavy Industries VN", "Sumitomo Heavy Industries VN", "Sumitomo Heavy Industries VN", 0_i64),
        ("ROOM-CUS-ADMIN-U-AP10", "CUS_ADMIN", None, Some("U-AP10"), None, "Matsumoto Ren", "", "", "", "Matsumoto Ren (Yamaha Motor Vietnam)", "Matsumoto Ren様（Yamaha Motor Vietnam）", "Matsumoto Ren (Yamaha Motor Vietnam)", "Yamaha Motor Vietnam", "Yamaha Motor Vietnam", "Yamaha Motor Vietnam", 0_i64),
        ("ROOM-DRV-ADMIN-D09", "DRV_ADMIN", None, None, Some("D09"), "", "Vũ Văn Thành", "", "30K-509.20", "Vũ Văn Thành (30K-509.20)", "Vũ Văn Thành（30K-509.20）", "Vũ Văn Thành (30K-509.20)", "Đội xe FDI · 30K-509.20", "FDIチーム · 30K-509.20", "FDI Fleet · 30K-509.20", 0_i64),
        ("ROOM-DRV-ADMIN-D10", "DRV_ADMIN", None, None, Some("D10"), "", "Đặng Văn Hòa", "", "30K-510.21", "Đặng Văn Hòa (30K-510.21)", "Đặng Văn Hòa（30K-510.21）", "Đặng Văn Hòa (30K-510.21)", "Đội xe FDI · 30K-510.21", "FDIチーム · 30K-510.21", "FDI Fleet · 30K-510.21", 0_i64),
        ("ROOM-DRV-ADMIN-D11", "DRV_ADMIN", None, None, Some("D11"), "", "Bùi Quốc Tuấn", "", "30K-511.22", "Bùi Quốc Tuấn (30K-511.22)", "Bùi Quốc Tuấn（30K-511.22）", "Bùi Quốc Tuấn (30K-511.22)", "Đội xe FDI · 30K-511.22", "FDIチーム · 30K-511.22", "FDI Fleet · 30K-511.22", 0_i64),
        ("ROOM-DRV-ADMIN-D12", "DRV_ADMIN", None, None, Some("D12"), "", "Hoàng Văn Phúc", "", "30K-512.23", "Hoàng Văn Phúc (30K-512.23)", "Hoàng Văn Phúc（30K-512.23）", "Hoàng Văn Phúc (30K-512.23)", "Đội xe FDI · 30K-512.23", "FDIチーム · 30K-512.23", "FDI Fleet · 30K-512.23", 0_i64),
        ("ROOM-DRV-ADMIN-D13", "DRV_ADMIN", None, None, Some("D13"), "", "Đỗ Minh Tiến", "", "30K-513.24", "Đỗ Minh Tiến (30K-513.24)", "Đỗ Minh Tiến（30K-513.24）", "Đỗ Minh Tiến (30K-513.24)", "Đội xe FDI · 30K-513.24", "FDIチーム · 30K-513.24", "FDI Fleet · 30K-513.24", 0_i64),
        ("ROOM-DRV-ADMIN-D14", "DRV_ADMIN", None, None, Some("D14"), "", "Phan Văn Lợi", "", "30K-514.25", "Phan Văn Lợi (30K-514.25)", "Phan Văn Lợi（30K-514.25）", "Phan Văn Lợi (30K-514.25)", "Đội xe FDI · 30K-514.25", "FDIチーム · 30K-514.25", "FDI Fleet · 30K-514.25", 0_i64),
        ("ROOM-DRV-ADMIN-D15", "DRV_ADMIN", None, None, Some("D15"), "", "Ngô Văn Sơn", "", "30K-515.26", "Ngô Văn Sơn (30K-515.26)", "Ngô Văn Sơn（30K-515.26）", "Ngô Văn Sơn (30K-515.26)", "Đội xe FDI · 30K-515.26", "FDIチーム · 30K-515.26", "FDI Fleet · 30K-515.26", 0_i64),
        ("ROOM-DRV-ADMIN-D16", "DRV_ADMIN", None, None, Some("D16"), "", "Lương Văn Hải", "", "30K-516.27", "Lương Văn Hải (30K-516.27)", "Lương Văn Hải（30K-516.27）", "Lương Văn Hải (30K-516.27)", "Đội xe FDI · 30K-516.27", "FDIチーム · 30K-516.27", "FDI Fleet · 30K-516.27", 0_i64),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO chat_rooms (id, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu) ");
    qb.push_values(extra_rooms, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11).push_bind(r.12).push_bind(r.13).push_bind(r.14).push_bind(r.15);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_msgs: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str, &str)] = &[
        ("CM-09", "ROOM-TRIP-201", "U-AP03", "CUS", "Chuyên gia Canon #01", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:01:00+00:00"),
        ("CM-10", "ROOM-TRIP-201", "DRV-ACC-09", "DRV", "Vũ Văn Thành", "vi", "Dạ vâng, xe 30K-509.20 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-509.20 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-509.20 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:03:00+00:00"),
        ("CM-11", "ROOM-TRIP-202", "U-AP04", "CUS", "Chuyên gia Denso #02", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:02:00+00:00"),
        ("CM-12", "ROOM-TRIP-202", "DRV-ACC-10", "DRV", "Đặng Văn Hòa", "vi", "Dạ vâng, xe 30K-510.21 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-510.21 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-510.21 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:04:00+00:00"),
        ("CM-13", "ROOM-TRIP-203", "U-AP05", "CUS", "Chuyên gia Panasonic #03", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:03:00+00:00"),
        ("CM-14", "ROOM-TRIP-203", "DRV-ACC-11", "DRV", "Bùi Quốc Tuấn", "vi", "Dạ vâng, xe 30K-511.22 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-511.22 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-511.22 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:05:00+00:00"),
        ("CM-15", "ROOM-TRIP-204", "U-AP06", "CUS", "Chuyên gia TOTO #04", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:04:00+00:00"),
        ("CM-16", "ROOM-TRIP-204", "DRV-ACC-12", "DRV", "Hoàng Văn Phúc", "vi", "Dạ vâng, xe 30K-512.23 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-512.23 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-512.23 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:06:00+00:00"),
        ("CM-17", "ROOM-TRIP-205", "U-AP07", "CUS", "Chuyên gia Brother #05", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:05:00+00:00"),
        ("CM-18", "ROOM-TRIP-205", "DRV-ACC-13", "DRV", "Đỗ Minh Tiến", "vi", "Dạ vâng, xe 30K-513.24 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-513.24 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-513.24 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:07:00+00:00"),
        ("CM-19", "ROOM-TRIP-206", "U-AP08", "CUS", "Chuyên gia Nidec #06", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:06:00+00:00"),
        ("CM-20", "ROOM-TRIP-206", "DRV-ACC-14", "DRV", "Phan Văn Lợi", "vi", "Dạ vâng, xe 30K-514.25 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-514.25 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-514.25 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:08:00+00:00"),
        ("CM-21", "ROOM-TRIP-207", "U-AP09", "CUS", "Chuyên gia Sumitomo #07", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:07:00+00:00"),
        ("CM-22", "ROOM-TRIP-207", "DRV-ACC-15", "DRV", "Ngô Văn Sơn", "vi", "Dạ vâng, xe 30K-515.26 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-515.26 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-515.26 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:09:00+00:00"),
        ("CM-23", "ROOM-TRIP-208", "U-AP10", "CUS", "Chuyên gia Yamaha #08", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:08:00+00:00"),
        ("CM-24", "ROOM-TRIP-208", "DRV-ACC-16", "DRV", "Lương Văn Hải", "vi", "Dạ vâng, xe 30K-516.27 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 30K-516.27 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 30K-516.27 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:10:00+00:00"),
        ("CM-25", "ROOM-TRIP-209", "U-AP11", "CUS", "Chuyên gia Hoya #09", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:09:00+00:00"),
        ("CM-26", "ROOM-TRIP-209", "DRV-ACC-17", "DRV", "Trịnh Văn Kiên", "vi", "Dạ vâng, xe 15F-517.28 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 15F-517.28 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 15F-517.28 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:11:00+00:00"),
        ("CM-27", "ROOM-TRIP-210", "U-AP12", "CUS", "Chuyên gia Bridgestone #10", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:10:00+00:00"),
        ("CM-28", "ROOM-TRIP-210", "DRV-ACC-18", "DRV", "Đinh Văn Bình", "vi", "Dạ vâng, xe 15F-518.29 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 15F-518.29 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 15F-518.29 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:12:00+00:00"),
        ("CM-29", "ROOM-TRIP-211", "U-AP13", "CUS", "Chuyên gia Kyocera #11", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:11:00+00:00"),
        ("CM-30", "ROOM-TRIP-211", "DRV-ACC-19", "DRV", "Tạ Văn Thắng", "vi", "Dạ vâng, xe 15F-519.30 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 15F-519.30 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 15F-519.30 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:13:00+00:00"),
        ("CM-31", "ROOM-TRIP-212", "U-AP14", "CUS", "Chuyên gia Mitsubishi #12", "ja", "おはようございます。本日07:30に正面玄関でお待ちしております。", "Chào buổi sáng. Hôm nay 07:30 tôi đợi xe ở sảnh chính nhé.", "Good morning. I will be waiting at the main entrance at 07:30 today.", "2026-12-07T00:12:00+00:00"),
        ("CM-32", "ROOM-TRIP-212", "DRV-ACC-20", "DRV", "Phùng Văn Đạt", "vi", "Dạ vâng, xe 15F-520.31 đã đỗ sẵn ở sảnh đón và bật điều hòa mát rồi ạ.", "承知いたしました。車両 15F-520.31 は既に正面ロビーに待機し、エアコンを準備しております。", "Understood. Vehicle 15F-520.31 is already parked at the pickup lobby with A/C ready.", "2026-12-07T00:14:00+00:00"),
        ("CM-33", "ROOM-CUS-ADMIN-U-AP03", "U-AP03", "CUS", "Watanabe Koji", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-34", "ROOM-CUS-ADMIN-U-AP03", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-35", "ROOM-CUS-ADMIN-U-AP04", "U-AP04", "CUS", "Kobayashi Shin", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-36", "ROOM-CUS-ADMIN-U-AP04", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-37", "ROOM-CUS-ADMIN-U-AP05", "U-AP05", "CUS", "Ito Masaru", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-38", "ROOM-CUS-ADMIN-U-AP05", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-39", "ROOM-CUS-ADMIN-U-AP06", "U-AP06", "CUS", "Nakamura Yuji", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-40", "ROOM-CUS-ADMIN-U-AP06", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-41", "ROOM-CUS-ADMIN-U-AP07", "U-AP07", "CUS", "Saito Kenichi", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-42", "ROOM-CUS-ADMIN-U-AP07", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-43", "ROOM-CUS-ADMIN-U-AP08", "U-AP08", "CUS", "Fujita Takashi", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-44", "ROOM-CUS-ADMIN-U-AP08", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-45", "ROOM-CUS-ADMIN-U-AP09", "U-AP09", "CUS", "Yoshida Akira", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-46", "ROOM-CUS-ADMIN-U-AP09", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-47", "ROOM-CUS-ADMIN-U-AP10", "U-AP10", "CUS", "Matsumoto Ren", "ja", "来週の空港送迎スケジュールを追加手配お願いできますか？", "Nhờ Admin bố trí thêm lịch đón sân bay tuần tới giúp công ty chúng tôi nhé?", "Could Admin arrange an additional airport pickup schedule for us next week?", "2026-12-07T01:30:00+00:00"),
        ("CM-48", "ROOM-CUS-ADMIN-U-AP10", "U-ST01", "ADMIN", "Lê Hải Nam", "vi", "Dạ Admin đã tiếp nhận và giữ xe 7 chỗ VIP cho đoàn chuyên gia tuần tới rồi ạ.", "承知いたしました。来週の駐在員様向けに7人乗りVIP車両を確保いたしました。", "Confirmed! We have reserved a 7-seat VIP vehicle for your visiting delegation next week.", "2026-12-07T01:33:00+00:00"),
        ("CM-49", "ROOM-DRV-ADMIN-D09", "DRV-ACC-09", "DRV", "Vũ Văn Thành", "vi", "Em báo cáo xe 30K-509.20 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-509.20 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-509.20, ODO normal.", "2026-12-07T04:45:00+00:00"),
        ("CM-50", "ROOM-DRV-ADMIN-D10", "DRV-ACC-10", "DRV", "Đặng Văn Hòa", "vi", "Em báo cáo xe 30K-510.21 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-510.21 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-510.21, ODO normal.", "2026-12-07T04:45:00+00:00"),
        ("CM-51", "ROOM-DRV-ADMIN-D11", "DRV-ACC-11", "DRV", "Bùi Quốc Tuấn", "vi", "Em báo cáo xe 30K-511.22 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-511.22 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-511.22, ODO normal.", "2026-12-07T04:45:00+00:00"),
        ("CM-52", "ROOM-DRV-ADMIN-D12", "DRV-ACC-12", "DRV", "Hoàng Văn Phúc", "vi", "Em báo cáo xe 30K-512.23 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-512.23 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-512.23, ODO normal.", "2026-12-07T04:45:00+00:00"),
        ("CM-53", "ROOM-DRV-ADMIN-D13", "DRV-ACC-13", "DRV", "Đỗ Minh Tiến", "vi", "Em báo cáo xe 30K-513.24 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-513.24 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-513.24, ODO normal.", "2026-12-07T04:45:00+00:00"),
        ("CM-54", "ROOM-DRV-ADMIN-D14", "DRV-ACC-14", "DRV", "Phan Văn Lợi", "vi", "Em báo cáo xe 30K-514.25 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-514.25 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-514.25, ODO normal.", "2026-12-07T04:45:00+00:00"),
        ("CM-55", "ROOM-DRV-ADMIN-D15", "DRV-ACC-15", "DRV", "Ngô Văn Sơn", "vi", "Em báo cáo xe 30K-515.26 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-515.26 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-515.26, ODO normal.", "2026-12-07T04:45:00+00:00"),
        ("CM-56", "ROOM-DRV-ADMIN-D16", "DRV-ACC-16", "DRV", "Lương Văn Hải", "vi", "Em báo cáo xe 30K-516.27 đã hoàn thành ca sáng đúng giờ, ODO ổn định ạ.", "車両 30K-516.27 の午前便は定刻通り完了し、メーター値も正常です。", "Reporting morning shift completed on time for 30K-516.27, ODO normal.", "2026-12-07T04:45:00+00:00"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO chat_messages (id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at) ");
    qb.push_values(extra_msgs, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.9);
    });
    qb.push(" ON CONFLICT (id) DO UPDATE SET created_at = EXCLUDED.created_at");
    qb.build().execute(pool).await?;

    // Normalize legacy base seed CM-01..CM-08 timestamps (07:xxZ/08:xxZ -> 00:xx+00:00/01:xx+00:00 Vietnam morning)
    crate::db::query(
        "UPDATE chat_messages
         SET created_at = REPLACE(REPLACE(REPLACE(created_at, 'T07:', 'T00:'), 'T08:', 'T01:'), 'Z', '+00:00')
         WHERE id IN ('CM-01','CM-02','CM-03','CM-04','CM-05','CM-06','CM-07','CM-08')
           AND created_at LIKE '2026-12-07T%Z'",
    )
    .execute(pool)
    .await?;

    let mut trans_rows: Vec<(&str, &str, &str)> = Vec::with_capacity(extra_msgs.len() * 2);
    for r in extra_msgs {
        let (l1, l2) = if r.5 == "ja" { ("vi", "en") } else { ("ja", "en") };
        trans_rows.push((r.0, l1, r.7));
        trans_rows.push((r.0, l2, r.8));
    }
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO chat_message_translations (message_id, lang, translated_text) ");
    qb.push_values(trans_rows, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_notifs: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str, &str, i64)] = &[
        ("NTF-04", "NEW_BOOKING", "Đơn đặt xe mới chờ điều phối #04 (30K-509.20)", "新規予約リクエスト（配車待ち） #04（30K-509.20）", "New booking request awaiting dispatch #04 (30K-509.20)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-509.20.", "車両 30K-509.20 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-509.20.", "/dispatch?view=draft", "SEED:NTF:04", 0_i64),
        ("NTF-05", "SUB_REMINDER", "Nhắc bố trí xe & tài xế thay thế (BU) #05 (30K-510.21)", "代車・代務ドライバー（BU）手配リマインド #05（30K-510.21）", "Reminder: substitute vehicle/driver (BU) needed #05 (30K-510.21)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-510.21.", "車両 30K-510.21 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-510.21.", "/dispatch", "SEED:NTF:05", 0_i64),
        ("NTF-06", "MONTHLY_OFF", "Khách doanh nghiệp báo nghỉ xe tháng #06 (30K-511.22)", "月極車両の運休連絡（空きプール開放） #06（30K-511.22）", "Corporate monthly vehicle reported off #06 (30K-511.22)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-511.22.", "車両 30K-511.22 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-511.22.", "/dispatch?view=avail&date=2026-12-07", "SEED:NTF:06", 0_i64),
        ("NTF-07", "VEHICLE_MAINT", "Cảnh báo lịch bảo dưỡng / đăng kiểm xe #07 (30K-512.23)", "車両定期点検・車検スケジュール通知 #07（30K-512.23）", "Upcoming vehicle maintenance / inspection alert #07 (30K-512.23)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-512.23.", "車両 30K-512.23 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-512.23.", "/vehicles", "SEED:NTF:07", 0_i64),
        ("NTF-08", "DRIVER_LEAVE", "Tài xế đăng ký lịch nghỉ phép mới #08 (30K-513.24)", "ドライバー休暇申請の登録通知 #08（30K-513.24）", "New driver leave schedule registered #08 (30K-513.24)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-513.24.", "車両 30K-513.24 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-513.24.", "/drivers", "SEED:NTF:08", 0_i64),
        ("NTF-09", "NEW_BOOKING", "Đơn đặt xe mới chờ điều phối #09 (30K-514.25)", "新規予約リクエスト（配車待ち） #09（30K-514.25）", "New booking request awaiting dispatch #09 (30K-514.25)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-514.25.", "車両 30K-514.25 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-514.25.", "/dispatch?view=draft", "SEED:NTF:09", 0_i64),
        ("NTF-10", "SUB_REMINDER", "Nhắc bố trí xe & tài xế thay thế (BU) #10 (30K-515.26)", "代車・代務ドライバー（BU）手配リマインド #10（30K-515.26）", "Reminder: substitute vehicle/driver (BU) needed #10 (30K-515.26)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-515.26.", "車両 30K-515.26 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-515.26.", "/dispatch", "SEED:NTF:10", 0_i64),
        ("NTF-11", "MONTHLY_OFF", "Khách doanh nghiệp báo nghỉ xe tháng #11 (30K-516.27)", "月極車両の運休連絡（空きプール開放） #11（30K-516.27）", "Corporate monthly vehicle reported off #11 (30K-516.27)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-516.27.", "車両 30K-516.27 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-516.27.", "/dispatch?view=avail&date=2026-12-07", "SEED:NTF:11", 0_i64),
        ("NTF-12", "VEHICLE_MAINT", "Cảnh báo lịch bảo dưỡng / đăng kiểm xe #12 (15F-517.28)", "車両定期点検・車検スケジュール通知 #12（15F-517.28）", "Upcoming vehicle maintenance / inspection alert #12 (15F-517.28)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 15F-517.28.", "車両 15F-517.28 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 15F-517.28.", "/vehicles", "SEED:NTF:12", 0_i64),
        ("NTF-13", "DRIVER_LEAVE", "Tài xế đăng ký lịch nghỉ phép mới #13 (15F-518.29)", "ドライバー休暇申請の登録通知 #13（15F-518.29）", "New driver leave schedule registered #13 (15F-518.29)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 15F-518.29.", "車両 15F-518.29 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 15F-518.29.", "/drivers", "SEED:NTF:13", 0_i64),
        ("NTF-14", "NEW_BOOKING", "Đơn đặt xe mới chờ điều phối #14 (15F-519.30)", "新規予約リクエスト（配車待ち） #14（15F-519.30）", "New booking request awaiting dispatch #14 (15F-519.30)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 15F-519.30.", "車両 15F-519.30 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 15F-519.30.", "/dispatch?view=draft", "SEED:NTF:14", 0_i64),
        ("NTF-15", "SUB_REMINDER", "Nhắc bố trí xe & tài xế thay thế (BU) #15 (15F-520.31)", "代車・代務ドライバー（BU）手配リマインド #15（15F-520.31）", "Reminder: substitute vehicle/driver (BU) needed #15 (15F-520.31)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 15F-520.31.", "車両 15F-520.31 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 15F-520.31.", "/dispatch", "SEED:NTF:15", 0_i64),
        ("NTF-16", "MONTHLY_OFF", "Khách doanh nghiệp báo nghỉ xe tháng #16 (30K-521.32)", "月極車両の運休連絡（空きプール開放） #16（30K-521.32）", "Corporate monthly vehicle reported off #16 (30K-521.32)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-521.32.", "車両 30K-521.32 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-521.32.", "/dispatch?view=avail&date=2026-12-07", "SEED:NTF:16", 0_i64),
        ("NTF-17", "VEHICLE_MAINT", "Cảnh báo lịch bảo dưỡng / đăng kiểm xe #17 (30K-522.33)", "車両定期点検・車検スケジュール通知 #17（30K-522.33）", "Upcoming vehicle maintenance / inspection alert #17 (30K-522.33)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-522.33.", "車両 30K-522.33 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-522.33.", "/vehicles", "SEED:NTF:17", 0_i64),
        ("NTF-18", "DRIVER_LEAVE", "Tài xế đăng ký lịch nghỉ phép mới #18 (30K-523.34)", "ドライバー休暇申請の登録通知 #18（30K-523.34）", "New driver leave schedule registered #18 (30K-523.34)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-523.34.", "車両 30K-523.34 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-523.34.", "/drivers", "SEED:NTF:18", 0_i64),
        ("NTF-19", "NEW_BOOKING", "Đơn đặt xe mới chờ điều phối #19 (30K-524.35)", "新規予約リクエスト（配車待ち） #19（30K-524.35）", "New booking request awaiting dispatch #19 (30K-524.35)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-524.35.", "車両 30K-524.35 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-524.35.", "/dispatch?view=draft", "SEED:NTF:19", 1_i64),
        ("NTF-20", "SUB_REMINDER", "Nhắc bố trí xe & tài xế thay thế (BU) #20 (30K-525.36)", "代車・代務ドライバー（BU）手配リマインド #20（30K-525.36）", "Reminder: substitute vehicle/driver (BU) needed #20 (30K-525.36)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-525.36.", "車両 30K-525.36 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-525.36.", "/dispatch", "SEED:NTF:20", 1_i64),
        ("NTF-21", "MONTHLY_OFF", "Khách doanh nghiệp báo nghỉ xe tháng #21 (30K-526.37)", "月極車両の運休連絡（空きプール開放） #21（30K-526.37）", "Corporate monthly vehicle reported off #21 (30K-526.37)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-526.37.", "車両 30K-526.37 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-526.37.", "/dispatch?view=avail&date=2026-12-07", "SEED:NTF:21", 1_i64),
        ("NTF-22", "VEHICLE_MAINT", "Cảnh báo lịch bảo dưỡng / đăng kiểm xe #22 (30K-527.38)", "車両定期点検・車検スケジュール通知 #22（30K-527.38）", "Upcoming vehicle maintenance / inspection alert #22 (30K-527.38)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-527.38.", "車両 30K-527.38 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-527.38.", "/vehicles", "SEED:NTF:22", 1_i64),
        ("NTF-23", "DRIVER_LEAVE", "Tài xế đăng ký lịch nghỉ phép mới #23 (30K-528.39)", "ドライバー休暇申請の登録通知 #23（30K-528.39）", "New driver leave schedule registered #23 (30K-528.39)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-528.39.", "車両 30K-528.39 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-528.39.", "/drivers", "SEED:NTF:23", 1_i64),
        ("NTF-24", "NEW_BOOKING", "Đơn đặt xe mới chờ điều phối #24 (15F-529.40)", "新規予約リクエスト（配車待ち） #24（15F-529.40）", "New booking request awaiting dispatch #24 (15F-529.40)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 15F-529.40.", "車両 15F-529.40 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 15F-529.40.", "/dispatch?view=draft", "SEED:NTF:24", 1_i64),
        ("NTF-25", "SUB_REMINDER", "Nhắc bố trí xe & tài xế thay thế (BU) #25 (15F-530.41)", "代車・代務ドライバー（BU）手配リマインド #25（15F-530.41）", "Reminder: substitute vehicle/driver (BU) needed #25 (15F-530.41)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 15F-530.41.", "車両 15F-530.41 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 15F-530.41.", "/dispatch", "SEED:NTF:25", 1_i64),
        ("NTF-26", "MONTHLY_OFF", "Khách doanh nghiệp báo nghỉ xe tháng #26 (89A-531.42)", "月極車両の運休連絡（空きプール開放） #26（89A-531.42）", "Corporate monthly vehicle reported off #26 (89A-531.42)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 89A-531.42.", "車両 89A-531.42 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 89A-531.42.", "/dispatch?view=avail&date=2026-12-07", "SEED:NTF:26", 1_i64),
        ("NTF-27", "VEHICLE_MAINT", "Cảnh báo lịch bảo dưỡng / đăng kiểm xe #27 (89A-532.43)", "車両定期点検・車検スケジュール通知 #27（89A-532.43）", "Upcoming vehicle maintenance / inspection alert #27 (89A-532.43)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 89A-532.43.", "車両 89A-532.43 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 89A-532.43.", "/vehicles", "SEED:NTF:27", 1_i64),
        ("NTF-28", "DRIVER_LEAVE", "Tài xế đăng ký lịch nghỉ phép mới #28 (30K-509.20)", "ドライバー休暇申請の登録通知 #28（30K-509.20）", "New driver leave schedule registered #28 (30K-509.20)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-509.20.", "車両 30K-509.20 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-509.20.", "/drivers", "SEED:NTF:28", 1_i64),
        ("NTF-29", "NEW_BOOKING", "Đơn đặt xe mới chờ điều phối #29 (30K-510.21)", "新規予約リクエスト（配車待ち） #29（30K-510.21）", "New booking request awaiting dispatch #29 (30K-510.21)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-510.21.", "車両 30K-510.21 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-510.21.", "/dispatch?view=draft", "SEED:NTF:29", 1_i64),
        ("NTF-30", "SUB_REMINDER", "Nhắc bố trí xe & tài xế thay thế (BU) #30 (30K-511.22)", "代車・代務ドライバー（BU）手配リマインド #30（30K-511.22）", "Reminder: substitute vehicle/driver (BU) needed #30 (30K-511.22)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-511.22.", "車両 30K-511.22 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-511.22.", "/dispatch", "SEED:NTF:30", 1_i64),
        ("NTF-31", "MONTHLY_OFF", "Khách doanh nghiệp báo nghỉ xe tháng #31 (30K-512.23)", "月極車両の運休連絡（空きプール開放） #31（30K-512.23）", "Corporate monthly vehicle reported off #31 (30K-512.23)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-512.23.", "車両 30K-512.23 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-512.23.", "/dispatch?view=avail&date=2026-12-07", "SEED:NTF:31", 1_i64),
        ("NTF-32", "VEHICLE_MAINT", "Cảnh báo lịch bảo dưỡng / đăng kiểm xe #32 (30K-513.24)", "車両定期点検・車検スケジュール通知 #32（30K-513.24）", "Upcoming vehicle maintenance / inspection alert #32 (30K-513.24)", "Hệ thống tự động ghi nhận cập nhật điều hành cho phương tiện 30K-513.24.", "車両 30K-513.24 に関する運行管理アップデートが記録されました。", "Automated operations alert logged for fleet vehicle 30K-513.24.", "/vehicles", "SEED:NTF:32", 1_i64),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO web_notifications (id, notif_type, title_vi, title_ja, title_en, desc_vi, desc_ja, desc_en, target_route, ref_key, is_read) ");
    qb.push_values(extra_notifs, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_emails: &[(&str, &str, &str, &str, &str, &str, &str, &str, &str, &str, &str)] = &[
        ("EML-SEED-01", "EML_AUTH_001", "watanabe@canon-tl.co.jp", "vi", "[NORI] Mã xác thực OTP đặt lại mật khẩu (#01)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-01.\nTrân trọng,\nNORI Control Center.", "BK-202", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 08:03:00"),
        ("EML-SEED-02", "EML_AUTH_002", "kobayashi@denso-vn.co.jp", "ja", "[NORI] ご登録完了のお知らせ / Chào mừng tới NORI (#02)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-02.\nTrân trọng,\nNORI Control Center.", "BK-203", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 09:06:00"),
        ("EML-SEED-03", "EML_CORP_001", "ito.masaru@panasonic-vn.co.jp", "vi", "[NORI] Tài khoản doanh nghiệp của bạn đã được phê duyệt (#03)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-03.\nTrân trọng,\nNORI Control Center.", "BK-204", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 10:09:00"),
        ("EML-SEED-04", "EML_CORP_002", "nakamura@toto-vn.co.jp", "vi", "[NORI] Thông báo kết quả xét duyệt thành viên doanh nghiệp (#04)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-04.\nTrân trọng,\nNORI Control Center.", "BK-205", "LOGGED_ONLY", "127.0.0.1:1029", "", "2026-12-07 11:12:00"),
        ("EML-SEED-05", "EML_BOOK_001", "saito@brother-hp.co.jp", "ja", "[NORI] 配車確定のお知らせ（車両・ドライバー情報） (#05)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-05.\nTrân trọng,\nNORI Control Center.", "BK-206", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 12:15:00"),
        ("EML-SEED-06", "EML_BOOK_002", "fujita@nidec-hl.co.jp", "en", "[NORI] Trip Schedule Updated Confirmation (#06)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-06.\nTrân trọng,\nNORI Control Center.", "BK-207", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 13:18:00"),
        ("EML-SEED-07", "EML_DISP_001", "yoshida@shi-vn.co.jp", "vi", "[NORI] Thông báo điều chỉnh phương tiện thay thế (BU) (#07)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-07.\nTrân trọng,\nNORI Control Center.", "BK-208", "FAILED", "sandbox.smtp.mailtrap.io:2525", "Temporary SMTP timeout 421 — Ready for manual retry", "2026-12-07 14:21:00"),
        ("EML-SEED-08", "EML_AUTH_001", "matsumoto@yamaha-vn.co.jp", "vi", "[NORI] Mã xác thực OTP đặt lại mật khẩu (#08)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-08.\nTrân trọng,\nNORI Control Center.", "BK-209", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 15:24:00"),
        ("EML-SEED-09", "EML_AUTH_002", "kimura@hoya-vn.co.jp", "ja", "[NORI] ご登録完了のお知らせ / Chào mừng tới NORI (#09)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-09.\nTrân trọng,\nNORI Control Center.", "BK-210", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 16:27:00"),
        ("EML-SEED-10", "EML_CORP_001", "kato@bridgestone-hp.co.jp", "vi", "[NORI] Tài khoản doanh nghiệp của bạn đã được phê duyệt (#10)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-10.\nTrân trọng,\nNORI Control Center.", "BK-211", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 17:30:00"),
        ("EML-SEED-11", "EML_CORP_002", "inoue@kyocera-hp.co.jp", "vi", "[NORI] Thông báo kết quả xét duyệt thành viên doanh nghiệp (#11)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-11.\nTrân trọng,\nNORI Control Center.", "BK-212", "LOGGED_ONLY", "127.0.0.1:1029", "", "2026-12-07 18:33:00"),
        ("EML-SEED-12", "EML_BOOK_001", "shimizu@mevn.co.jp", "ja", "[NORI] 配車確定のお知らせ（車両・ドライバー情報） (#12)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-12.\nTrân trọng,\nNORI Control Center.", "BK-213", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 07:36:00"),
        ("EML-SEED-13", "EML_BOOK_002", "hayashi@daikin-vn.co.jp", "en", "[NORI] Trip Schedule Updated Confirmation (#13)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-13.\nTrân trọng,\nNORI Control Center.", "BK-214", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 08:39:00"),
        ("EML-SEED-14", "EML_DISP_001", "mori@hitachi-vn.co.jp", "vi", "[NORI] Thông báo điều chỉnh phương tiện thay thế (BU) (#14)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-14.\nTrân trọng,\nNORI Control Center.", "BK-215", "FAILED", "sandbox.smtp.mailtrap.io:2525", "Temporary SMTP timeout 421 — Ready for manual retry", "2026-12-07 09:42:00"),
        ("EML-SEED-15", "EML_AUTH_001", "abe@murata-dn.co.jp", "vi", "[NORI] Mã xác thực OTP đặt lại mật khẩu (#15)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-15.\nTrân trọng,\nNORI Control Center.", "BK-216", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 10:45:00"),
        ("EML-SEED-16", "EML_AUTH_002", "yamaguchi@omron-bd.co.jp", "ja", "[NORI] ご登録完了のお知らせ / Chào mừng tới NORI (#16)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-16.\nTrân trọng,\nNORI Control Center.", "BK-217", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 11:48:00"),
        ("EML-SEED-17", "EML_CORP_001", "hashimoto@renesas-vn.co.jp", "vi", "[NORI] Tài khoản doanh nghiệp của bạn đã được phê duyệt (#17)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-17.\nTrân trọng,\nNORI Control Center.", "BK-218", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 12:51:00"),
        ("EML-SEED-18", "EML_CORP_002", "ishikawa@aeon-vn.co.jp", "vi", "[NORI] Thông báo kết quả xét duyệt thành viên doanh nghiệp (#18)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-18.\nTrân trọng,\nNORI Control Center.", "BK-219", "LOGGED_ONLY", "127.0.0.1:1029", "", "2026-12-07 13:54:00"),
        ("EML-SEED-19", "EML_BOOK_001", "ogawa@fujikin-vn.co.jp", "ja", "[NORI] 配車確定のお知らせ（車両・ドライバー情報） (#19)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-19.\nTrân trọng,\nNORI Control Center.", "BK-220", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 14:57:00"),
        ("EML-SEED-20", "EML_BOOK_002", "morita.ken@gmail.com", "en", "[NORI] Trip Schedule Updated Confirmation (#20)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-20.\nTrân trọng,\nNORI Control Center.", "BK-221", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 15:00:00"),
        ("EML-SEED-21", "EML_DISP_001", "bach.le@vietinvest.vn", "vi", "[NORI] Thông báo điều chỉnh phương tiện thay thế (BU) (#21)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-21.\nTrân trọng,\nNORI Control Center.", "BK-222", "FAILED", "sandbox.smtp.mailtrap.io:2525", "Temporary SMTP timeout 421 — Ready for manual retry", "2026-12-07 16:03:00"),
        ("EML-SEED-22", "EML_AUTH_001", "yumi.hasegawa@jp-mail.jp", "vi", "[NORI] Mã xác thực OTP đặt lại mật khẩu (#22)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-22.\nTrân trọng,\nNORI Control Center.", "BK-223", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 17:06:00"),
        ("EML-SEED-23", "EML_AUTH_002", "huong.tran@luxtravel.vn", "ja", "[NORI] ご登録完了のお知らせ / Chào mừng tới NORI (#23)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-23.\nTrân trọng,\nNORI Control Center.", "BK-224", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 18:09:00"),
        ("EML-SEED-24", "EML_CORP_001", "kohei.nishi@outlook.jp", "vi", "[NORI] Tài khoản doanh nghiệp của bạn đã được phê duyệt (#24)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-24.\nTrân trọng,\nNORI Control Center.", "BK-225", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 07:12:00"),
        ("EML-SEED-25", "EML_CORP_002", "anh.vu@finbank.vn", "vi", "[NORI] Thông báo kết quả xét duyệt thành viên doanh nghiệp (#25)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-25.\nTrân trọng,\nNORI Control Center.", "BK-226", "LOGGED_ONLY", "127.0.0.1:1029", "", "2026-12-07 08:15:00"),
        ("EML-SEED-26", "EML_BOOK_001", "haruna.aoki@gmail.com", "ja", "[NORI] 配車確定のお知らせ（車両・ドライバー情報） (#26)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-26.\nTrân trọng,\nNORI Control Center.", "BK-201", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 09:18:00"),
        ("EML-SEED-27", "EML_BOOK_002", "chau.dang@medcare.vn", "en", "[NORI] Trip Schedule Updated Confirmation (#27)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-27.\nTrân trọng,\nNORI Control Center.", "BK-202", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 10:21:00"),
        ("EML-SEED-28", "EML_DISP_001", "ryota.okada@yahoo.co.jp", "vi", "[NORI] Thông báo điều chỉnh phương tiện thay thế (BU) (#28)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-28.\nTrân trọng,\nNORI Control Center.", "BK-203", "FAILED", "sandbox.smtp.mailtrap.io:2525", "Temporary SMTP timeout 421 — Ready for manual retry", "2026-12-07 11:24:00"),
        ("EML-SEED-29", "EML_AUTH_001", "thao.pham@artstudio.vn", "vi", "[NORI] Mã xác thực OTP đặt lại mật khẩu (#29)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-29.\nTrân trọng,\nNORI Control Center.", "BK-204", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 12:27:00"),
        ("EML-SEED-30", "EML_AUTH_002", "watanabe@canon-tl.co.jp", "ja", "[NORI] ご登録完了のお知らせ / Chào mừng tới NORI (#30)", "Xin chào Quý khách,\nHệ thống điều hành xe doanh nghiệp NORI gửi thông báo tự động mã tham chiếu #EML-30.\nTrân trọng,\nNORI Control Center.", "BK-205", "SENT", "sandbox.smtp.mailtrap.io:2525", "", "2026-12-07 13:30:00"),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO email_outbox_logs (id, template_id, recipient_email, lang, subject, body, related_entity_id, delivery_status, smtp_target, delivery_error, created_at) ");
    qb.push_values(extra_emails, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    let extra_app_vers: &[(&str, &str, &str, &str, i64, &str, i64, &str, &str, &str, &str, i64, &str, &str, &str, &str, &str)] = &[
        ("VER-SEED-05", "CUSTOMER", "ANDROID", "0.5.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.booking.customer", "nori-booking-customer-v0.5.0.apk", 32500000_i64, "/releases/android/nori-booking-customer-v0.5.0.apk", "", "Phiên bản lịch sử v0.5.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.5.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.5.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-06", "CUSTOMER", "IOS", "0.5.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.booking.customer", "nori-booking-customer-v0.5.0.ipa", 1150000_i64, "/releases/ios/nori-booking-customer-v0.5.0.ipa", "/releases/ios/nori-booking-customer-v0.5.0.plist", "Phiên bản lịch sử v0.5.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.5.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.5.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-07", "DRIVER", "ANDROID", "0.5.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.partner.driver", "nori-partner-driver-v0.5.0.apk", 32500000_i64, "/releases/android/nori-partner-driver-v0.5.0.apk", "", "Phiên bản lịch sử v0.5.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.5.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.5.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-08", "DRIVER", "IOS", "0.5.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.partner.driver", "nori-partner-driver-v0.5.0.ipa", 1150000_i64, "/releases/ios/nori-partner-driver-v0.5.0.ipa", "/releases/ios/nori-partner-driver-v0.5.0.plist", "Phiên bản lịch sử v0.5.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.5.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.5.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-09", "CUSTOMER", "ANDROID", "0.6.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.booking.customer", "nori-booking-customer-v0.6.0.apk", 32500000_i64, "/releases/android/nori-booking-customer-v0.6.0.apk", "", "Phiên bản lịch sử v0.6.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.6.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.6.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-10", "CUSTOMER", "IOS", "0.6.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.booking.customer", "nori-booking-customer-v0.6.0.ipa", 1150000_i64, "/releases/ios/nori-booking-customer-v0.6.0.ipa", "/releases/ios/nori-booking-customer-v0.6.0.plist", "Phiên bản lịch sử v0.6.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.6.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.6.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-11", "DRIVER", "ANDROID", "0.6.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.partner.driver", "nori-partner-driver-v0.6.0.apk", 32500000_i64, "/releases/android/nori-partner-driver-v0.6.0.apk", "", "Phiên bản lịch sử v0.6.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.6.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.6.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-12", "DRIVER", "IOS", "0.6.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.partner.driver", "nori-partner-driver-v0.6.0.ipa", 1150000_i64, "/releases/ios/nori-partner-driver-v0.6.0.ipa", "/releases/ios/nori-partner-driver-v0.6.0.plist", "Phiên bản lịch sử v0.6.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.6.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.6.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-13", "CUSTOMER", "ANDROID", "0.7.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.booking.customer", "nori-booking-customer-v0.7.0.apk", 32500000_i64, "/releases/android/nori-booking-customer-v0.7.0.apk", "", "Phiên bản lịch sử v0.7.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.7.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.7.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-14", "CUSTOMER", "IOS", "0.7.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.booking.customer", "nori-booking-customer-v0.7.0.ipa", 1150000_i64, "/releases/ios/nori-booking-customer-v0.7.0.ipa", "/releases/ios/nori-booking-customer-v0.7.0.plist", "Phiên bản lịch sử v0.7.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.7.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.7.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-15", "DRIVER", "ANDROID", "0.7.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.partner.driver", "nori-partner-driver-v0.7.0.apk", 32500000_i64, "/releases/android/nori-partner-driver-v0.7.0.apk", "", "Phiên bản lịch sử v0.7.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.7.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.7.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-16", "DRIVER", "IOS", "0.7.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.partner.driver", "nori-partner-driver-v0.7.0.ipa", 1150000_i64, "/releases/ios/nori-partner-driver-v0.7.0.ipa", "/releases/ios/nori-partner-driver-v0.7.0.plist", "Phiên bản lịch sử v0.7.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.7.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.7.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-17", "CUSTOMER", "ANDROID", "0.8.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.booking.customer", "nori-booking-customer-v0.8.0.apk", 32500000_i64, "/releases/android/nori-booking-customer-v0.8.0.apk", "", "Phiên bản lịch sử v0.8.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.8.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.8.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-18", "CUSTOMER", "IOS", "0.8.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.booking.customer", "nori-booking-customer-v0.8.0.ipa", 1150000_i64, "/releases/ios/nori-booking-customer-v0.8.0.ipa", "/releases/ios/nori-booking-customer-v0.8.0.plist", "Phiên bản lịch sử v0.8.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.8.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.8.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-19", "DRIVER", "ANDROID", "0.8.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.partner.driver", "nori-partner-driver-v0.8.0.apk", 32500000_i64, "/releases/android/nori-partner-driver-v0.8.0.apk", "", "Phiên bản lịch sử v0.8.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.8.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.8.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-20", "DRIVER", "IOS", "0.8.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.partner.driver", "nori-partner-driver-v0.8.0.ipa", 1150000_i64, "/releases/ios/nori-partner-driver-v0.8.0.ipa", "/releases/ios/nori-partner-driver-v0.8.0.plist", "Phiên bản lịch sử v0.8.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.8.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.8.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-21", "CUSTOMER", "ANDROID", "0.9.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.booking.customer", "nori-booking-customer-v0.9.0.apk", 32500000_i64, "/releases/android/nori-booking-customer-v0.9.0.apk", "", "Phiên bản lịch sử v0.9.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.9.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.9.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-22", "CUSTOMER", "IOS", "0.9.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.booking.customer", "nori-booking-customer-v0.9.0.ipa", 1150000_i64, "/releases/ios/nori-booking-customer-v0.9.0.ipa", "/releases/ios/nori-booking-customer-v0.9.0.plist", "Phiên bản lịch sử v0.9.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.9.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.9.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-23", "DRIVER", "ANDROID", "0.9.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "APK", "vn.nori.partner.driver", "nori-partner-driver-v0.9.0.apk", 32500000_i64, "/releases/android/nori-partner-driver-v0.9.0.apk", "", "Phiên bản lịch sử v0.9.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.9.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.9.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-24", "DRIVER", "IOS", "0.9.0", 0_i64, "1.0.0", 0_i64, "DEPRECATED", "IPA", "vn.nori.partner.driver", "nori-partner-driver-v0.9.0.ipa", 1150000_i64, "/releases/ios/nori-partner-driver-v0.9.0.ipa", "/releases/ios/nori-partner-driver-v0.9.0.plist", "Phiên bản lịch sử v0.9.0 — Đã ngừng hỗ trợ để chuyển sang v1.0.0.", "旧バージョン v0.9.0（v1.0.0への移行に伴いサポート終了）。", "Historical release v0.9.0 — Deprecated in favor of v1.0.0."),
        ("VER-SEED-25", "CUSTOMER", "ANDROID", "1.0.1-rc2", 2_i64, "1.0.0", 0_i64, "DRAFT", "APK", "vn.nori.booking.customer", "nori-booking-customer-v1.0.1-rc2.apk", 32500000_i64, "/releases/android/nori-booking-customer-v1.0.1-rc2.apk", "", "Bản thử nghiệm nội bộ QA v1.0.1-rc2 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.1-rc2（未公開ドラフト）。", "Internal QA release candidate v1.0.1-rc2 (Unpublished draft)."),
        ("VER-SEED-26", "CUSTOMER", "IOS", "1.0.1-rc3", 2_i64, "1.0.0", 0_i64, "DRAFT", "IPA", "vn.nori.booking.customer", "nori-booking-customer-v1.0.1-rc3.ipa", 1150000_i64, "/releases/ios/nori-booking-customer-v1.0.1-rc3.ipa", "/releases/ios/nori-booking-customer-v1.0.1-rc3.plist", "Bản thử nghiệm nội bộ QA v1.0.1-rc3 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.1-rc3（未公開ドラフト）。", "Internal QA release candidate v1.0.1-rc3 (Unpublished draft)."),
        ("VER-SEED-27", "DRIVER", "ANDROID", "1.0.1-rc1", 2_i64, "1.0.0", 0_i64, "DRAFT", "APK", "vn.nori.partner.driver", "nori-partner-driver-v1.0.1-rc1.apk", 32500000_i64, "/releases/android/nori-partner-driver-v1.0.1-rc1.apk", "", "Bản thử nghiệm nội bộ QA v1.0.1-rc1 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.1-rc1（未公開ドラフト）。", "Internal QA release candidate v1.0.1-rc1 (Unpublished draft)."),
        ("VER-SEED-28", "DRIVER", "IOS", "1.0.1-rc2", 2_i64, "1.0.0", 0_i64, "DRAFT", "IPA", "vn.nori.partner.driver", "nori-partner-driver-v1.0.1-rc2.ipa", 1150000_i64, "/releases/ios/nori-partner-driver-v1.0.1-rc2.ipa", "/releases/ios/nori-partner-driver-v1.0.1-rc2.plist", "Bản thử nghiệm nội bộ QA v1.0.1-rc2 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.1-rc2（未公開ドラフト）。", "Internal QA release candidate v1.0.1-rc2 (Unpublished draft)."),
        ("VER-SEED-29", "CUSTOMER", "ANDROID", "1.0.2-rc3", 3_i64, "1.0.0", 0_i64, "DRAFT", "APK", "vn.nori.booking.customer", "nori-booking-customer-v1.0.2-rc3.apk", 32500000_i64, "/releases/android/nori-booking-customer-v1.0.2-rc3.apk", "", "Bản thử nghiệm nội bộ QA v1.0.2-rc3 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.2-rc3（未公開ドラフト）。", "Internal QA release candidate v1.0.2-rc3 (Unpublished draft)."),
        ("VER-SEED-30", "CUSTOMER", "IOS", "1.0.2-rc1", 3_i64, "1.0.0", 0_i64, "DRAFT", "IPA", "vn.nori.booking.customer", "nori-booking-customer-v1.0.2-rc1.ipa", 1150000_i64, "/releases/ios/nori-booking-customer-v1.0.2-rc1.ipa", "/releases/ios/nori-booking-customer-v1.0.2-rc1.plist", "Bản thử nghiệm nội bộ QA v1.0.2-rc1 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.2-rc1（未公開ドラフト）。", "Internal QA release candidate v1.0.2-rc1 (Unpublished draft)."),
        ("VER-SEED-31", "DRIVER", "ANDROID", "1.0.2-rc2", 3_i64, "1.0.0", 0_i64, "DRAFT", "APK", "vn.nori.partner.driver", "nori-partner-driver-v1.0.2-rc2.apk", 32500000_i64, "/releases/android/nori-partner-driver-v1.0.2-rc2.apk", "", "Bản thử nghiệm nội bộ QA v1.0.2-rc2 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.2-rc2（未公開ドラフト）。", "Internal QA release candidate v1.0.2-rc2 (Unpublished draft)."),
        ("VER-SEED-32", "DRIVER", "IOS", "1.0.2-rc3", 3_i64, "1.0.0", 0_i64, "DRAFT", "IPA", "vn.nori.partner.driver", "nori-partner-driver-v1.0.2-rc3.ipa", 1150000_i64, "/releases/ios/nori-partner-driver-v1.0.2-rc3.ipa", "/releases/ios/nori-partner-driver-v1.0.2-rc3.plist", "Bản thử nghiệm nội bộ QA v1.0.2-rc3 (Chưa phát hành rộng rãi).", "社内QAテスト用ビルド v1.0.2-rc3（未公開ドラフト）。", "Internal QA release candidate v1.0.2-rc3 (Unpublished draft)."),
    ];
    let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO app_versions (id, app_code, platform, version_name, build_number, min_supported_version, force_update, status, package_type, bundle_id, file_name, file_size_bytes, download_url, ota_manifest_url, release_notes_vi, release_notes_ja, release_notes_en) ");
    qb.push_values(extra_app_vers, |mut b, r| {
        b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5).push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11).push_bind(r.12).push_bind(r.13).push_bind(r.14).push_bind(r.15).push_bind(r.16);
    });
    qb.push(" ON CONFLICT DO NOTHING");
    qb.build().execute(pool).await?;

    Ok(())
}

/// Idempotently seeds realistic live-date operational trips, mileage logs, monthly-off pool,
/// active maintenance/leave alerts, and a 3-party chat room for the current Vietnam calendar date (`today_iso`).
/// Only invoked when `AppState` runs in `LIVE` date mode (never in fixed-date integration tests).
pub async fn ensure_live_today_operational_data(
    pool: &PgPool,
    today_iso: &str,
) -> Result<(), ApiError> {
    let Ok(today_dt) = chrono::NaiveDate::parse_from_str(today_iso, "%Y-%m-%d") else {
        return Ok(());
    };

    let ymd = today_dt.format("%Y%m%d").to_string();
    let dm_slash = today_dt.format("%d/%m").to_string();
    let md_slash = today_dt.format("%m/%d").to_string();
    let yesterday_iso = (today_dt - chrono::Duration::days(1))
        .format("%Y-%m-%d")
        .to_string();
    let tomorrow_iso = (today_dt + chrono::Duration::days(1))
        .format("%Y-%m-%d")
        .to_string();
    let contract_extend_iso = (today_dt + chrono::Duration::days(365))
        .format("%Y-%m-%d")
        .to_string();

    // Migrate any earlier ROOM-LIVE-<ymd>-01 room ID to canonical ROOM-TRIP-LIVE-<ymd>-01 so all 3 apps match 100%
    let legacy_room_id = format!("ROOM-LIVE-{}-01", ymd);
    let canonical_room_id = format!("ROOM-TRIP-LIVE-{}-01", ymd);
    let has_legacy_rm: i64 =
        crate::db::query_scalar("SELECT COUNT(*) FROM chat_rooms WHERE id = ?")
            .bind(&legacy_room_id)
            .fetch_one(pool)
            .await
            .unwrap_or(0);
    if has_legacy_rm > 0 {
        let _ = crate::db::query(
            "INSERT INTO chat_rooms (id, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu)
             SELECT ?, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu
             FROM chat_rooms WHERE id = ?
             ON CONFLICT DO NOTHING",
        )
        .bind(&canonical_room_id)
        .bind(&legacy_room_id)
        .execute(pool)
        .await;
        let _ = crate::db::query("UPDATE chat_messages SET room_id = ? WHERE room_id = ?")
            .bind(&canonical_room_id)
            .bind(&legacy_room_id)
            .execute(pool)
            .await;
        let _ = crate::db::query("DELETE FROM chat_rooms WHERE id = ?")
            .bind(&legacy_room_id)
            .execute(pool)
            .await;
    }

    // Heal legacy duplicate FIXED contract pairings on D01/V01 (C01 belongs exclusively to Sakura/Tanaka Kenji)
    // and move any today walk-in demo trip BK-LIVE-*-02 off dedicated fixed driver D01 onto Pool Spot D04/V04.
    let dup_d01_contracts: Vec<String> = crate::db::query_scalar(
        "SELECT id FROM contracts
         WHERE id != 'C01'
           AND rental_model = 'FIXED'
           AND (paired_driver_id = 'D01' OR paired_vehicle_id = 'V01')",
    )
    .fetch_all(pool)
    .await?;

    for dup_cid in &dup_d01_contracts {
        crate::db::query(
            "UPDATE contracts
             SET paired_driver_id = 'D05', paired_vehicle_id = 'V05'
             WHERE id = ?",
        )
        .bind(dup_cid)
        .execute(pool)
        .await?;

        // Cancel duplicate today bookings if that passenger already has another active booking on today_iso
        crate::db::query(
            "UPDATE bookings b
             SET status = 'CANCELLED'
             WHERE b.contract_id = ?
               AND b.start_date = ?
               AND b.trip_step = 'WAITING'
               AND EXISTS (
                   SELECT 1 FROM bookings b2
                   WHERE b2.id != b.id
                     AND b2.start_date = b.start_date
                     AND b2.status NOT IN ('CANCELLED', 'REJECTED')
                     AND (
                         (b.customer_profile_id IS NOT NULL AND b2.customer_profile_id = b.customer_profile_id)
                         OR LOWER(b2.passenger_name) = LOWER(b.passenger_name)
                     )
               )",
        )
        .bind(dup_cid)
        .bind(today_iso)
        .execute(pool)
        .await?;

        // Move remaining future/active WAITING bookings of that contract off D01/V01 onto D05/V05
        crate::db::query(
            "UPDATE bookings
             SET driver_id = 'D05', vehicle_id = 'V05'
             WHERE contract_id = ?
               AND start_date >= ?
               AND (driver_id = 'D01' OR vehicle_id = 'V01')
               AND status NOT IN ('CANCELLED', 'REJECTED')
               AND trip_step = 'WAITING'",
        )
        .bind(dup_cid)
        .bind(today_iso)
        .execute(pool)
        .await?;
    }

    let b02_existing_id = format!("BK-LIVE-{}-02", ymd);
    crate::db::query(
        "UPDATE bookings
         SET contract_id = NULL, customer_profile_id = 'CP-01', driver_id = 'D04', vehicle_id = 'V04', requested_seats = 7
         WHERE id = ?
           AND driver_id = 'D01'
           AND trip_step = 'WAITING'",
    )
    .bind(&b02_existing_id)
    .execute(pool)
    .await?;

    let marker_id = format!("BK-LIVE-{}-01", ymd);
    let exists: i64 = crate::db::query_scalar("SELECT COUNT(*) FROM bookings WHERE id = ?")
        .bind(&marker_id)
        .fetch_one(pool)
        .await?;
    if exists > 0 {
        return Ok(());
    }

    // 1. Auto-close stale demo trips older than yesterday (excluding the 2 intentional EOD overdue demo records BK-491 & BK-492)
    crate::db::query(
        "UPDATE bookings
         SET trip_step = 'DONE',
             status = CASE WHEN status IN ('NEED_SUB', 'PENDING_CORP') THEN 'CONFIRMED' ELSE status END
         WHERE end_date < ?
           AND id NOT IN ('BK-491', 'BK-492')
           AND status IN ('CONFIRMED', 'SUB_ASSIGNED', 'NEED_SUB', 'PENDING_CORP')
           AND trip_step != 'DONE'",
    )
    .bind(&yesterday_iso)
    .execute(pool)
    .await?;

    // Cancel any leftover BK-LIVE-* DRAFT/PENDING_CORP rows from previous days so multi-day rollover never duplicates Mr. Morita
    crate::db::query(
        "UPDATE bookings
         SET status = 'CANCELLED'
         WHERE id LIKE 'BK-LIVE-%'
           AND start_date < ?
           AND status IN ('DRAFT', 'PENDING_CORP')",
    )
    .bind(today_iso)
    .execute(pool)
    .await?;

    // If static MO-02 lands on today_iso in LIVE mode, shift it +7 days so Tanaka's V01 primary live trip runs normally today
    let next_week_iso = (today_dt + chrono::Duration::days(7))
        .format("%Y-%m-%d")
        .to_string();
    crate::db::query(
        "UPDATE monthly_off_schedules SET off_date = ? WHERE id = 'MO-02' AND off_date = ?",
    )
    .bind(&next_week_iso)
    .bind(today_iso)
    .execute(pool)
    .await?;

    // Keep the 2 EOD overdue reconciliation showcase trips anchored on yesterday if still open
    crate::db::query(
        "UPDATE bookings
         SET start_date = ?, end_date = ?
         WHERE id IN ('BK-491', 'BK-492')
           AND status != 'CANCELLED'
           AND trip_step != 'DONE'
           AND end_date < ?",
    )
    .bind(&yesterday_iso)
    .bind(&yesterday_iso)
    .bind(today_iso)
    .execute(pool)
    .await?;

    // 2. Keep core demo contracts active through today + 1 year
    crate::db::query(
        "UPDATE contracts
         SET end_date = ?
         WHERE id IN ('C01', 'C02', 'C03', 'C04')
           AND end_date != ''
           AND end_date < ?",
    )
    .bind(&contract_extend_iso)
    .bind(today_iso)
    .execute(pool)
    .await?;

    // 3. Ensure today has active maintenance (V03), driver leave (D03), and monthly-off pool release (V04)
    crate::db::query(
        "INSERT INTO vehicle_maintenance_periods (id, vehicle_id, maint_type, from_date, to_date, note)
         VALUES (?, 'V03', 'REPAIR', ?, ?, 'Bảo dưỡng phanh & dầu định kỳ / Periodic brake & oil service')
         ON CONFLICT DO NOTHING",
    )
    .bind(format!("MT-LIVE-{}", ymd))
    .bind(today_iso)
    .bind(&tomorrow_iso)
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO driver_leave_periods (id, driver_id, from_date, to_date, session, leave_type, note)
         VALUES (?, 'D03', ?, ?, 'ALL', 'ANNUAL', 'Nghỉ phép năm — Cần bố trí xe/tài xế BU thay thế')
         ON CONFLICT DO NOTHING",
    )
    .bind(format!("LV-LIVE-{}", ymd))
    .bind(today_iso)
    .bind(&tomorrow_iso)
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO monthly_off_schedules (id, contract_id, vehicle_id, driver_id, off_date, reported_by_account_id, note_vi, note_ja, note_en)
         VALUES (?, 'C01', 'V04', 'D04', ?, 'U-C01',
                 'Khách thuê tháng báo nghỉ hôm nay — Xe sẵn sàng nhận chuyến',
                 '月極顧客が本日運休連絡 — 他便へ配車可能',
                 'Monthly client off today — Available for dispatch')
         ON CONFLICT DO NOTHING",
    )
    .bind(format!("MO-LIVE-{}", ymd))
    .bind(today_iso)
    .execute(pool)
    .await?;

    // 4. Seed 10 rich operational bookings on today_iso covering all Dispatch tabs, Customer App personas, and Driver App shifts
    let ymd6 = today_dt.format("%y%m%d").to_string();
    let b01_id = format!("BK-LIVE-{}-01", ymd);
    let b01_no = format!("CT-{}-01", ymd6);
    let b02_id = format!("BK-LIVE-{}-02", ymd);
    let b02_no = format!("BK-{}-02", ymd6);
    let b03_id = format!("BK-LIVE-{}-03", ymd);
    let b03_no = format!("BK-{}-03", ymd6);
    let b04_id = format!("BK-LIVE-{}-04", ymd);
    let b04_no = format!("BK-{}-04", ymd6);
    let b05_id = format!("BK-LIVE-{}-05", ymd);
    let b05_no = format!("CT-{}-05", ymd6);
    let b06_id = format!("BK-LIVE-{}-06", ymd);
    let b06_no = format!("BK-{}-06", ymd6);
    let b07_id = format!("BK-LIVE-{}-07", ymd);
    let b07_no = format!("BK-{}-07", ymd6);
    let b08_id = format!("BK-LIVE-{}-08", ymd);
    let b08_no = format!("CT-{}-08", ymd6);
    let b09_id = format!("BK-LIVE-{}-09", ymd);
    let b09_no = format!("BK-{}-09", ymd6);
    let b10_id = format!("BK-LIVE-{}-10", ymd);
    let b10_no = format!("BK-{}-10", ymd6);

    let live_bookings: Vec<(
        &str, &str, &str, Option<&str>, Option<&str>, Option<&str>, &str, i64,
        &str, &str, &str, &str, &str, &str, &str, &str, i64,
        Option<&str>, Option<&str>, &str, &str, &str, &str, i64,
        &str, &str, &str, &str, &str, i64, f64,
    )> = vec![
        (&b01_id, &b01_no, "BR-01", Some("C01"), Some("CP-01"), Some("U-C01"), "FIXED", 0, "Tanaka Kenji", "0901234567", "tanaka@sakura-vn.co.jp", "ja", today_iso, today_iso, "07:30", "11:30", 5, Some("D01"), Some("V01"), "GREEN", "CONFIRMED", "PICKUP", "INVOICE", 0, "", "Myrcella Đào Tấn → KCN Thăng Long", "ダオタン → タンロン工業団地", "Myrcella Dao Tan → Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1, 62.0),
        (&b02_id, &b02_no, "BR-01", None, Some("CP-01"), None, "SPOT", 0, "Mr. Arino", "0901234599", "arino.vip@sakura-jp.co.jp", "ja", today_iso, today_iso, "13:30", "16:30", 7, Some("D04"), Some("V04"), "GREEN", "CONFIRMED", "WAITING", "CASH", 2500000, "✈️ JL751 · 14:15 · Bảng đón: Mr. ARINO", "Sân bay Nội Bài T2 → Hotel Du Parc Hanoi", "ノイバイ空港T2 → ホテルデュパルク", "Noi Bai Airport T2 → Hotel Du Parc Hanoi", "https://maps.google.com/?q=Noi+Bai+International+Airport+T2", 1, 0.0),
        (&b03_id, &b03_no, "BR-01", Some("C02"), Some("CP-01"), Some("U-C02"), "SHARED", 0, "Nguyễn Hoàng Nam", "0905556677", "nam.nguyen@sakura-vn.co.jp", "vi", today_iso, today_iso, "08:15", "11:45", 7, Some("D02"), Some("V02"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0, "", "VP Kim Mã → KCN Đồng Văn III", "キムマーオフィス → ドンバンIII工業団地", "Kim Ma Office → Dong Van III IP", "https://maps.google.com/?q=KCN+Dong+Van+3", 1, 48.5),
        (&b04_id, &b04_no, "BR-01", Some("C02"), Some("CP-01"), Some("U-TRANG01"), "SHARED", 0, "Lê Thu Trang", "0905112233", "trang.le@sakura-vn.co.jp", "vi", today_iso, today_iso, "14:00", "17:00", 7, Some("D02"), Some("V02"), "YELLOW", "PENDING_CORP", "WAITING", "INVOICE", 0, "", "VP Kim Mã → Khu Công nghệ cao Hòa Lạc", "キムマー → ホアラックハイテクパーク", "Kim Ma Office → Hoa Lac Hi-Tech Park", "https://maps.google.com/?q=Hoa+Lac+Hi-Tech+Park", 0, 0.0),
        (&b05_id, &b05_no, "BR-01", Some("C03"), Some("CP-02"), Some("U-C03"), "FIXED", 0, "Sato Hiroshi", "0906667777", "sato@keihin-vn.co.jp", "ja", today_iso, today_iso, "08:00", "17:00", 7, Some("D03"), Some("V03"), "YELLOW", "NEED_SUB", "WAITING", "INVOICE", 0, "", "Lotte Center → KCN Quế Võ Bắc Ninh", "ロッテセンター → クエヴォ工業団地", "Lotte Center → Que Vo IP Bac Ninh", "https://maps.google.com/?q=Lotte+Center+Hanoi", 0, 0.0),
        (&b06_id, &b06_no, "BR-02", Some("C04"), Some("CP-03"), Some("U-C04"), "SPOT", 0, "Yamada Ken — Khảo sát cảng", "0905554444", "yamada@fjf-hp.co.jp", "ja", today_iso, today_iso, "07:30", "11:30", 7, Some("D06"), Some("V06"), "GREEN", "CONFIRMED", "DONE", "INVOICE", 0, "", "Hotel Nikko Hải Phòng → KCN Nomura", "ニッコー・ハイフォン → 野村工業団地", "Hotel Nikko Hai Phong → Nomura IZ", "https://maps.google.com/?q=Nomura+Hai+Phong", 1, 36.0),
        (&b07_id, &b07_no, "BR-02", Some("C04"), Some("CP-03"), Some("U-C04"), "SPOT", 0, "Đoàn FJF (3 khách)", "0905554444", "yamada@fjf-hp.co.jp", "ja", today_iso, today_iso, "13:00", "18:00", 7, Some("D06"), Some("V06"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0, "✈️ VN311 · 13:45 · Bảng đón: ARAI / MURAKAMI / TANIGUCHI", "Nội Bài T2 → Khách sạn AVANI Hải Phòng", "ノイバイ空港T2 → AVANIハイフォンホテル", "Noi Bai T2 → AVANI Hai Phong Hotel", "https://maps.google.com/?q=AVANI+Hai+Phong+Harbour+View", 1, 82.0),
        (&b08_id, &b08_no, "BR-03", Some("C04"), Some("CP-03"), None, "FIXED", 0, "Trường Quốc tế Nhật Bản", "0905554444", "yamada@fjf-hp.co.jp", "ja", today_iso, today_iso, "07:00", "16:30", 29, Some("D07"), Some("V07"), "GREEN", "CONFIRMED", "ONBOARD", "INVOICE", 0, "", "Tuyến K — Mỹ Đình ↔ Trường Quốc tế Nhật Bản", "Kルート — ミーディン ↔ 日本人学校", "Route K — My Dinh ↔ Japanese International School", "", 1, 44.0),
        (&b09_id, &b09_no, "BR-01", None, Some("CP-04"), Some("U-SP01"), "SPOT", 0, "Takahashi Mio", "0988123456", "mio.takahashi@gmail.com", "ja", today_iso, today_iso, "08:00", "17:30", 7, Some("D08"), Some("V08"), "GREEN", "CONFIRMED", "PICKUP", "CASH", 1850000, "", "Myrcella Đào Tấn → KCN Thăng Long", "ダオタン → タンロン工業団地", "Myrcella Dao Tan → Thang Long IP", "https://maps.google.com/?q=KCN+Thang+Long+Hanoi", 1, 24.0),
        (&b10_id, &b10_no, "BR-01", Some("C04"), Some("CP-03"), None, "SPOT", 0, "OMORI KAISOTEN — Mr. Morita", "0905554444", "yamada@fjf-hp.co.jp", "ja", today_iso, today_iso, "09:00", "18:00", 10, None, None, "YELLOW", "DRAFT", "WAITING", "CASH", 2500000, "✈️ JL751 · 14:30 · Bảng đón: Mr. MORITA", "Nội Bài T2 → Azumaya Linh Lang → KCN Thăng Long", "ノイバイ空港T2 → アズマヤ → タンロン工業団地", "Noi Bai T2 → Azumaya Linh Lang → Thang Long IP", "https://maps.google.com/?q=Azumaya+Hotel+Linh+Lang", 0, 0.0),
    ];

    // Skip any demo row whose assigned driver, vehicle, requester account, or named passenger already has an overlapping
    // pre-scheduled booking on today_iso (e.g., created in advance via Customer Calendar or Fixed Contract).
    let existing_today_bks = crate::db::query(
        "SELECT driver_id, vehicle_id, requester_account_id, customer_profile_id, passenger_name, start_time, end_time
         FROM bookings
         WHERE status NOT IN ('CANCELLED', 'REJECTED')
           AND ? BETWEEN start_date AND COALESCE(NULLIF(end_date, ''), start_date)",
    )
    .bind(today_iso)
    .fetch_all(pool)
    .await?;

    let filtered_live_bookings: Vec<_> = live_bookings
        .into_iter()
        .filter(|r| {
            let r_cprof = r.4;
            let r_req = r.5;
            let r_pax_low = r.8.trim().to_lowercase();
            let r_st = r.14;
            let r_et = r.15;
            let r_did = r.17;
            let r_vid = r.18;
            !existing_today_bks.iter().any(|eb| {
                let eb_st: String = eb.get("start_time");
                let eb_et: String = eb.get("end_time");
                if !(r_st < eb_et.as_str() && r_et > eb_st.as_str()) {
                    return false;
                }
                let eb_did: Option<String> = eb.get("driver_id");
                let eb_vid: Option<String> = eb.get("vehicle_id");
                let eb_req: Option<String> = eb.get("requester_account_id");
                let eb_cprof: Option<String> = eb.get("customer_profile_id");
                let eb_pax_low = eb.get::<String, _>("passenger_name").trim().to_lowercase();
                (r_did.is_some() && r_did == eb_did.as_deref())
                    || (r_vid.is_some() && r_vid == eb_vid.as_deref())
                    || (r_req.is_some() && r_req == eb_req.as_deref())
                    || (!r_pax_low.is_empty() && r_pax_low == eb_pax_low)
                    || (r_cprof == Some("CP-04") && eb_cprof.as_deref() == Some("CP-04"))
            })
        })
        .collect();

    if !filtered_live_bookings.is_empty() {
        let mut qb = QueryBuilder::<Postgres>::new("INSERT INTO bookings (id, booking_no, branch_id, contract_id, customer_profile_id, requester_account_id, rental_type, is_walk_in, passenger_name, guest_phone, guest_email, guest_lang, start_date, end_date, start_time, end_time, requested_seats, driver_id, vehicle_id, color_state, status, trip_step, payment_type, cash_amount_vnd, flight_info, route_vi, route_ja, route_en, maps_url, mail_sent, gps_service_km) ");
        qb.push_values(filtered_live_bookings, |mut b, r| {
            b.push_bind(r.0).push_bind(r.1).push_bind(r.2).push_bind(r.3).push_bind(r.4).push_bind(r.5)
             .push_bind(r.6).push_bind(r.7).push_bind(r.8).push_bind(r.9).push_bind(r.10).push_bind(r.11)
             .push_bind(r.12).push_bind(r.13).push_bind(r.14).push_bind(r.15).push_bind(r.16).push_bind(r.17)
             .push_bind(r.18).push_bind(r.19).push_bind(r.20).push_bind(r.21).push_bind(r.22).push_bind(r.23)
             .push_bind(r.24).push_bind(r.25).push_bind(r.26).push_bind(r.27).push_bind(r.28).push_bind(r.29)
             .push_bind(r.30);
        });
        qb.push(" ON CONFLICT DO NOTHING");
        qb.build().execute(pool).await?;
    }

    // 5. Seed today's daily GPS mileage logs for V01, V02, V06, V08
    let ml01 = format!("ML-LIVE-{}-01", ymd);
    let ml02 = format!("ML-LIVE-{}-02", ymd);
    let ml03 = format!("ML-LIVE-{}-03", ymd);
    let ml04 = format!("ML-LIVE-{}-04", ymd);
    let live_mileage: &[(&str, &str, &str, &str, Option<&str>, &str, f64, i64, i64, f64, i64)] = &[
        (&ml01, today_iso, "V01", "D01", Some("C01"), "CP-01", 62.0, 100, 15000, 0.0, 0),
        (&ml02, today_iso, "V02", "D02", Some("C02"), "CP-01", 48.5, 120, 14000, 0.0, 0),
        (&ml03, today_iso, "V06", "D06", Some("C04"), "CP-03", 118.0, 150, 16000, 0.0, 0),
        (&ml04, today_iso, "V08", "D08", None, "CP-04", 24.0, 100, 15000, 0.0, 0),
    ];
    for m in live_mileage {
        crate::db::query(
            "INSERT INTO daily_mileage_settlements (id, service_date, vehicle_id, driver_id, contract_id, customer_profile_id, gps_km, adjusted_km, adjust_reason, daily_limit_km, over_rate_vnd, excess_km, excess_fee_vnd, is_settled, settled_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, NULL, '', ?, ?, ?, ?, 0, NULL)
             ON CONFLICT DO NOTHING",
        )
        .bind(m.0)
        .bind(m.1)
        .bind(m.2)
        .bind(m.3)
        .bind(m.4)
        .bind(m.5)
        .bind(m.6)
        .bind(m.7)
        .bind(m.8)
        .bind(m.9)
        .bind(m.10)
        .execute(pool)
        .await?;
    }

    // 6. Seed 3-party chat room for today's primary trip (Tanaka Kenji & Nguyễn Văn Hùng) if b01_id was inserted
    let b01_present: Option<String> =
        crate::db::query_scalar("SELECT id FROM bookings WHERE id = ? LIMIT 1")
            .bind(&b01_id)
            .fetch_optional(pool)
            .await?;
    if b01_present.is_none() {
        return Ok(());
    }
    let _ = (&b01_no, &dm_slash, &md_slash);
    let room_id = "ROOM-TRIP-101".to_string();
    crate::db::query(
        "INSERT INTO chat_rooms (id, room_type, booking_id, customer_account_id, driver_id, customer_label, driver_label, booking_no_label, plate_no_label, title_vi, title_ja, title_en, sub_vi, sub_ja, sub_en, is_substitute_bu)
         VALUES (?, 'TRIP_GROUP', ?, 'U-C01', 'D01', 'Tanaka Kenji', 'Nguyễn Văn Hùng', '', '29LD-321.10',
                 'Tanaka Kenji · TX Nguyễn Văn Hùng · Admin',
                 '田中健二様 · 運転手 グエン・バン・フン · Admin',
                 'Tanaka Kenji · Driver Nguyen Van Hung · Admin',
                 'Nhóm 3 bên · Xe 29LD-321.10',
                 '3者グループ · 車両 29LD-321.10',
                 '3-Party Group · Vehicle 29LD-321.10', 0)
         ON CONFLICT (id) DO NOTHING",
    )
    .bind(&room_id)
    .bind(&b01_id)
    .execute(pool)
    .await?;

    let cm1_id = format!("CM-LIVE-{}-01", ymd);
    let cm2_id = format!("CM-LIVE-{}-02", ymd);
    // 07:18 & 07:19 Vietnam morning (00:18 & 00:19 UTC), clamped to at least 16 minutes before Utc::now()
    // so live chat messages sent at any hour of the day ALWAYS appear chronologically after seeded messages.
    let target_morning_utc = chrono::DateTime::parse_from_rfc3339(&format!("{}T07:18:00+07:00", today_iso))
        .map(|dt| dt.with_timezone(&chrono::Utc))
        .unwrap_or_else(|_| chrono::Utc::now() - chrono::Duration::minutes(16));
    let safe_base = target_morning_utc.min(chrono::Utc::now() - chrono::Duration::minutes(16));
    let ts1 = safe_base.to_rfc3339();
    let ts2 = (safe_base + chrono::Duration::minutes(1)).to_rfc3339();

    crate::db::query(
        "INSERT INTO chat_messages (id, room_id, sender_account_id, sender_role, sender_name, orig_lang, orig_text, created_at)
         VALUES
         (?, ?, 'U-C01', 'CUS', 'Tanaka Kenji', 'ja', 'おはようございます。本日も07:30正面ロビーまでお願いします。', ?),
         (?, ?, 'DRV-ACC-01', 'DRV', 'Nguyễn Văn Hùng', 'vi', 'Dạ chào anh Tanaka! Xe 29LD-321.10 đang cách sảnh 1.6 km, khoảng 4 phút nữa em tới nơi ạ.', ?)
         ON CONFLICT (id) DO UPDATE SET created_at = EXCLUDED.created_at",
    )
    .bind(&cm1_id)
    .bind(&room_id)
    .bind(&ts1)
    .bind(&cm2_id)
    .bind(&room_id)
    .bind(&ts2)
    .execute(pool)
    .await?;

    crate::db::query(
        "INSERT INTO chat_message_translations (message_id, lang, translated_text)
         VALUES
         (?, 'vi', 'Chào buổi sáng. Hôm nay cũng nhờ anh đón tại sảnh chính lúc 07:30 nhé.'),
         (?, 'en', 'Good morning. Please pick me up at the main lobby at 07:30 today as well.'),
         (?, 'ja', 'おはようございます、田中様！車両 29LD-321.10 はロビーまで残り1.6km、約4分で到着いたします。'),
         (?, 'en', 'Good morning Mr. Tanaka! Car 29LD-321.10 is 1.6 km away and arriving at the lobby in ~4 minutes.')
         ON CONFLICT DO NOTHING",
    )
    .bind(&cm1_id)
    .bind(&cm1_id)
    .bind(&cm2_id)
    .bind(&cm2_id)
    .execute(pool)
    .await?;

    Ok(())
}
