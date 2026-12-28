# Tổng Quan & Bản Đồ Tra Cứu Toàn Bộ Nghiệp Vụ Hệ Thống NORI (Master Index)

> **Mục đích tài liệu:** Đây là **Trang mục lục trung tâm (Master Business Knowledge Base)** của hệ thống quản lý & điều phối đội xe đưa đón chuyên gia **NORI**. Từ tài liệu này, chủ dự án, BA, QA và lập trình viên có thể nắm bắt ngay kiến trúc tổng thể 3 ứng dụng + 1 API Server và mở thẳng tới từng tệp đặc tả nghiệp vụ chuyên sâu trong thư mục `docs/`.

---

## 1. Danh Mục Bộ Tài Liệu Đặc Tả Nghiệp Vụ Trong `docs/`

| STT | Tên tài liệu trong `docs/` | Phân hệ & Nghiệp vụ bao phủ chính |
| :-: | :--- | :--- |
| **01** | **[SCHEDULE_AND_DISPATCH_LOGIC.md](./SCHEDULE_AND_DISPATCH_LOGIC.md)** | **Lịch trình & Điều phối trung tâm:** Toàn bộ 14 luồng tạo/biến đổi lịch trình (Lịch tuần App Khách, Điều phối Web Admin, Sinh lịch tháng Hợp đồng `FIXED`, `Monthly-Off`, Nghỉ phép, Bảo dưỡng, Quét mốc `00:00` & `15 phút`, Seed `BK-LIVE-*`), đồng bộ 2 chiều `linked_booking_id` và **4 tầng khóa chống trùng lịch**. |
| **02** | **[AUTH_ROLES_AND_SECURITY_LOGIC.md](./AUTH_ROLES_AND_SECURITY_LOGIC.md)** | **Xác thực, Phân quyền & Bảo mật:** 5 vai trò (`R01`–`R05`), tách 3 cổng đăng nhập, quy trình tự đăng ký `R05` vs `R04` chờ `R03` duyệt, OTP thương mại 5 phút, Face ID token tách biệt, thu hồi JWT tức thì qua `pwd_fp`, Rate Limiter & chống IDOR. |
| **03** | **[FLEET_CUSTOMER_AND_CONTRACT_LOGIC.md](./FLEET_CUSTOMER_AND_CONTRACT_LOGIC.md)** | **Đội xe, Tài xế, Khách hàng & Hợp đồng:** Chi nhánh động, ma trận bằng lái `B2..E`, **quản lý hạn đăng kiểm xe** (cảnh báo trước 1 tháng, đánh đỏ quá hạn & khóa điều phối), cảnh báo nổ máy xe nhàn rỗi, cặp Tài xế–Xe 1:1, ghi chú phục vụ `driver_notes`, 3 mô hình hợp đồng (`FIXED` / `SHARED` / `SPOT`) và xóa hàng loạt. |
| **04** | **[TRIP_EXECUTION_GPS_AND_MILEAGE_LOGIC.md](./TRIP_EXECUTION_GPS_AND_MILEAGE_LOGIC.md)** | **Vận hành Chuyến đi, Bản đồ & Đối soát Km:** Tiến trình 3 bước 1 chiều (`PICKUP -> ONBOARD -> DONE`), dẫn đường đường bộ ô tô OSRM/Valhalla đồng bộ 2 phương án tuyến, cảnh báo GPS cách điểm đón `<= 1.6 km`, gọi điện trực tiếp & **nút khẩn cấp SOS**, giao diện Người cao tuổi, và công thức chốt phụ thu vượt Km. |
| **05** | **[CHAT_TRANSLATION_VOICE_AND_S3_FILES_LOGIC.md](./CHAT_TRANSLATION_VOICE_AND_S3_FILES_LOGIC.md)** | **Chat 3 Bên, Dịch Tự Động, Đọc Giọng Nói & File S3:** 3 loại phòng chat (`TRIP_GROUP`, `CUS_ADMIN`, `DRV_ADMIN`), tự nhận diện ngôn ngữ & dịch `VI ⇄ JA ⇄ EN`, **đọc giọng nói chéo ngôn ngữ trực tiếp tại ô nhập trên xe (TTS)**, gửi nhiều ảnh (kể cả `.heic` iPhone) / Excel / Word / PDF lên S3, xem ảnh trong App và tự xóa file quá 2 tháng. |
| **06** | **[NOTIFICATIONS_EMAIL_AND_APP_RELEASE_LOGIC.md](./NOTIFICATIONS_EMAIL_AND_APP_RELEASE_LOGIC.md)** | **Thông báo Đa kênh, Email Đơn ngữ & Phát hành App:** Chuông Web Admin (nhắc trước 3 ngày), Cảnh báo sáng gom nhóm chống tràn màn hình, Thông báo đẩy vòng đời chuyến trên 2 App, 7 mẫu Email đơn ngữ kèm Outbox Fallback khi hết hạn mức SMTP, và quản lý phiên bản `APK`/`IPA` + DeployGate. |
| **07** | **[BACKEND_DB_ARCHITECTURE.md](./BACKEND_DB_ARCHITECTURE.md)** | **Kiến trúc CSDL & Đối chiếu Spec gốc:** Sơ đồ quan hệ dữ liệu (ERD), kiến trúc kỹ thuật Rust + Axum + SQLx + PostgreSQL và bảng đối chiếu 53 tab đặc tả thiết kế ban đầu. |
| **08** | **[MAP_TRAFFIC_FLOOD_AND_COST_SPEC.md](./MAP_TRAFFIC_FLOOD_AND_COST_SPEC.md)** | **Cấu hình 3 Phương án Bản đồ, GPS Xe & Dự toán Chi phí (30–500 Xe):** Giải trình cơ chế lấy vị trí xe hiện tại, liên kết IMEI hộp đen trên từng xe, cấu hình 3 chế độ trên `/map-settings` (**Option 1: OSM + OSRM** · **Option 2: 100% Vietmap** · **Option 3: Vietmap + Google Giờ cao điểm**) và bảng dự toán TCO báo cáo khách hàng. |
| **09** | **[MAP_MODES_WEB_APP_IMPLEMENTATION_PLAN.md](./MAP_MODES_WEB_APP_IMPLEMENTATION_PLAN.md)** | **Thiết kế & Kế hoạch Xử lý Hiển thị Bản đồ Đa chế độ (Web, 2 App & API Gateway):** Kiến trúc `Backend Map Gateway & Shared Cache`, ma trận thay đổi giao diện/luồng dữ liệu trên Web Admin, App Khách hàng, App Lái xe và Cron Cảnh báo sáng tương ứng với từng Mode 1 / 2 / 3. |

---

## 2. Bản Đồ Toàn Hệ Thống (3 Ứng Dụng Giao Diện + 1 Rust API + Dịch Vụ Đám Mây)

```mermaid
flowchart TB
    subgraph Frontend["3 PHÂN HỆ NGƯỜI DÙNG (ĐA NGÔN NGỮ VI / JA / EN)"]
        W["🖥️ Web Admin (Nuxt 3 + Vue 3 + Tailwind v4)\nVai trò: R01 (Operator / Admin)\n• Điều phối 5 chế độ xem (/dispatch)\n• Cảnh báo sáng (/morning-alerts)\n• Xe, Tài xế, Khách, Hợp đồng, Chi nhánh\n• Đối soát Km, Chat, Email SMTP, App Versions"]
        C["📱 NORI Booking — Customer App (Flutter Web/Android/iOS)\nVai trò: R03 (Quản lý DN), R04 (Nhân viên DN), R05 (Cá nhân)\n• Tab Hôm nay: Theo dõi xe trực tiếp, Gọi TX, Các chuyến kế tiếp\n• Tab Lịch trình: Google Calendar tuần/ngày, Báo bận TX trực tiếp\n• Báo nghỉ xe tháng (Monthly-Off), Duyệt nội bộ R03\n• Chat dịch 3 bên + Loa TTS + Xem ảnh S3 + Nút SOS"]
        D["🚘 NORI Partner — Driver App (Flutter Web/Android/iOS)\nVai trò: R02 (Tài xế)\n• Tab Ca chạy: Hôm nay, Sắp tới, Lịch KH, Lịch sử\n• Tiến trình 3 bước 1 chiều + Ghi chú khách + Gọi khách\n• Tab Chuyến & Km GPS tự động + Đổi xe trong ngày\n• Tab Check-in nhận ca sáng kèm GPS App & Xe\n• Chat dịch 3 bên + Loa TTS + Xem ảnh S3 + Nút SOS"]
    end

    subgraph Backend["🦀 NORI API SERVER (Rust + Axum + Tokio + SQLx)"]
        SEC["Tầng Bảo mật: JWT Active DB Check + pwd_fp + Rate Limiter + RBAC"]
        LOCK["Tầng Điều phối: schedule_mutation_lock + 4-Layer Conflict Engine"]
        CRON["Tầng Tự động: Cron 00:00 & 15p (05:00–23:45) + S3 60-day Cleanup + Auto-Heal"]
        WS["Tầng Realtime: WebSocket Hub (/api/v1/ws/chat & StateSynced)"]
    end

    subgraph Infra["HẠ TẦNG DỮ LIỆU & TÍCH HỢP"]
        PG[("🗄️ Neon PostgreSQL\n(Toàn bộ dữ liệu nghiệp vụ)")]
        S3[("☁️ S3 Object Storage\n(Ảnh HEIC/JPG & Excel/Word/PDF 60 ngày)")]
        OSRM["🗺️ OSRM / Valhalla\n(Định tuyến đường bộ ô tô)"]
        SMTP["✉️ SMTP / Outbox Log\n(7 mẫu Email đơn ngữ)"]
    end

    W <-->|"REST + WebSocket"| SEC
    C <-->|"REST + WebSocket"| SEC
    D <-->|"REST + WebSocket"| SEC
    SEC --> LOCK
    LOCK --> PG
    CRON --> PG
    CRON --> S3
    WS --> PG
    LOCK --> SMTP
    W -.-> OSRM
    C -.-> OSRM
    D -.-> OSRM
```

---

## 3. Bảng Tham Số Cấu Hình Động Hệ Thống (`system_configs`)

Các tham số vận hành quan trọng được lưu trong bảng `system_configs` (quản trị qua `GET / PUT /api/v1/configs` trên trang `/settings` của Web Admin mà không cần sửa code hay build lại server):

| Khóa cấu hình (`config_key`) | Giá trị mặc định | Ý nghĩa nghiệp vụ & Nơi sử dụng |
| :--- | :---: | :--- |
| `turnaround_buffer_minutes` | `30` (hoặc `0..60`) | **Thời gian đệm quay đầu xe (phút)** cộng thêm vào sau `end_time` của chuyến trước khi kiểm tra chống trùng lịch giữa 2 chuyến nối tiếp (`+`) của cùng 1 Xe hoặc Tài xế (`validation.rs`). |
| `vehicle_idle_threshold_days` | `5` | **Số ngày xe đỗ bãi tối đa** không chạy chuyến trước khi bật cảnh báo nhắc lập lịch **Nổ máy bảo dưỡng ắc-quy (`needs_warmup`)** trên màn Quản lý Xe (`vehicles.rs`). |
| `otp_expiry_seconds` / `otp_max_attempts` | `300` / `5` | Thời hạn hiệu lực mã OTP quên mật khẩu (**5 phút**) và số lần nhập sai tối đa trước khi hủy mã (**5 lần**). |
| `dispatch_hotline_phone` | Số trực ban Tổ điều phối | Số điện thoại đường dây nóng kết nối trực tiếp với **Nút Gọi Khẩn Cấp SOS** trên toàn bộ màn hình của App Khách hàng và App Lái xe. |
| `morning_last_00h_scan_date` | `YYYY-MM-DD` | Dấu mốc ngày Việt Nam gần nhất đã hoàn thành quét vị trí gốc `00:00` (`operations.rs` tự động cập nhật). |
| `morning_last_15m_slot_key` | `YYYY-MM-DD HH:MM` | Dấu mốc khung 15 phút gần nhất (từ `05:00` đến `23:45`) đã chạy kiểm tra cảnh báo buổi sáng (`operations.rs` tự động cập nhật). |
| `map_engine_mode` | `LEGACY_OSM_OSRM` | Chế độ động cơ bản đồ điều khiển từ `/map-settings`: `LEGACY_OSM_OSRM` (**Option 1** — OSM + OSRM 0đ), `PURE_VIETMAP` (**Option 2** — 100% Vietmap), hoặc `HYBRID_VIETMAP_GOOGLE_PEAK` (**Option 3** — Vietmap + Google Giờ cao điểm) (`map_engine.rs`). |
| `map_engine_gps_source` | `APP_DEVICE_GPS` | Nguồn thu thập tọa độ GPS xe: `APP_DEVICE_GPS` (từ App Lái xe + nội suy bám đường) hoặc `OBD_BLACKBOX_HYBRID` (kết hợp hộp đen GPS gắn theo IMEI từng xe) (`map_engine.rs`, `vehicles.rs`). |
| `map_engine_peak_hours_csv` | `06:30-09:00,16:30-19:30` | Khung giờ cao điểm tự động kích hoạt Google Maps Traffic tiêu chuẩn (`TRAFFIC_AWARE`) trong chế độ `Option 3` (`map_engine.rs`). |

---

## 4. Bảng Tra Cứu Nhanh: "Muốn Kiểm Tra Nghiệp Vụ X Thì Xem Ở Đâu?"

| Câu hỏi / Tình huống nghiệp vụ thực tế | Xem chi tiết tại tài liệu | File code Backend chính |
| :--- | :--- | :--- |
| Khách tạo lịch trên App khi nào vào Tab *Hôm nay* của Tài xế? Tại sao không cho đặt trùng? | [SCHEDULE_AND_DISPATCH_LOGIC.md](./SCHEDULE_AND_DISPATCH_LOGIC.md) (Mục 3, 7, 8) | `routes/calendar.rs`, `domain/validation.rs` |
| Tại sao đầu ngày mới có các chuyến mã `BK-LIVE-...`? Khi chạy thật tắt ở đâu? | [SCHEDULE_AND_DISPATCH_LOGIC.md](./SCHEDULE_AND_DISPATCH_LOGIC.md) (Mục 6) | `seed_extended.rs`, `state.rs` |
| Khi nào xe bị đánh đỏ hết hạn đăng kiểm và khóa không cho điều phối? | [FLEET_CUSTOMER_AND_CONTRACT_LOGIC.md](./FLEET_CUSTOMER_AND_CONTRACT_LOGIC.md) (Mục 2.2) | `routes/vehicles.rs`, `domain/validation.rs` |
| Khách thuê xe cố định `FIXED` báo nghỉ `Monthly-Off` thì xe đó đi đâu? | [SCHEDULE_AND_DISPATCH_LOGIC.md](./SCHEDULE_AND_DISPATCH_LOGIC.md) (Mục 4 - B1) | `routes/dispatch.rs` |
| Quét cảnh báo tài xế ngủ quên lúc `00:00` và `15 phút` từ `05:00` hoạt động thế nào? | [SCHEDULE_AND_DISPATCH_LOGIC.md](./SCHEDULE_AND_DISPATCH_LOGIC.md) (Mục 5 - C1) & [NOTIFICATIONS_EMAIL_AND_APP_RELEASE_LOGIC.md](./NOTIFICATIONS_EMAIL_AND_APP_RELEASE_LOGIC.md) (Mục 1.2) | `routes/operations.rs` |
| Km vượt định mức được đo từ bước nào và tính tiền phụ thu ra sao? | [TRIP_EXECUTION_GPS_AND_MILEAGE_LOGIC.md](./TRIP_EXECUTION_GPS_AND_MILEAGE_LOGIC.md) (Mục 1 & 5) | `routes/mileage.rs`, `routes/dispatch.rs` |
| Khách Nhật và Tài xế Việt ngồi chung trên xe dùng tính năng Loa đọc câu thoại thế nào? | [CHAT_TRANSLATION_VOICE_AND_S3_FILES_LOGIC.md](./CHAT_TRANSLATION_VOICE_AND_S3_FILES_LOGIC.md) (Mục 3) | `scr_cus_009_chat.dart`, `scr_drv_006_chat.dart` |
| Ảnh `.heic` iPhone, file Excel/Word/PDF lưu lên S3 và tự xóa sau 2 tháng ở đâu? | [CHAT_TRANSLATION_VOICE_AND_S3_FILES_LOGIC.md](./CHAT_TRANSLATION_VOICE_AND_S3_FILES_LOGIC.md) (Mục 4) | `domain/s3_storage.rs`, `routes/chat.rs` |
| Đổi mật khẩu hoặc khóa tài khoản có thu hồi ngay phiên đăng nhập đang mở không? | [AUTH_ROLES_AND_SECURITY_LOGIC.md](./AUTH_ROLES_AND_SECURITY_LOGIC.md) (Mục 4) | `auth_guard.rs`, `routes/auth.rs` |
| Khi Mailtrap / SMTP hết quota gửi mail thì hệ thống xử lý thế nào? | [NOTIFICATIONS_EMAIL_AND_APP_RELEASE_LOGIC.md](./NOTIFICATIONS_EMAIL_AND_APP_RELEASE_LOGIC.md) (Mục 2.2) | `domain/email_templates.rs` |
| Hiện tại lấy vị trí xe thế nào? Chuyển đổi Option 1 / Option 2 và chi phí bản đồ 30–500 xe ra sao? | [MAP_TRAFFIC_FLOOD_AND_COST_SPEC.md](./MAP_TRAFFIC_FLOOD_AND_COST_SPEC.md) (Mục 1–7) | `routes/map_engine.rs`, `pages/map-settings.vue` |
