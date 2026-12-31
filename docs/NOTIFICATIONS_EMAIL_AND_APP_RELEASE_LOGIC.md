# Tài Liệu Nghiệp Vụ Hệ Thống Thông Báo Đa Kênh, Email Đơn Ngữ & Quản Lý Phát Hành Phiên Bản App

> **Phạm vi tài liệu:** Đặc tả toàn bộ cơ chế thông báo thời gian thực trên 3 nền tảng (Chuông Web Admin, Màn Cảnh báo sáng quy mô đội xe lớn, Thông báo đẩy App Khách & Tài xế), hệ thống 7 mẫu Email đơn ngữ kèm cơ chế chống lỗi hết hạn mức SMTP, và quy trình quản lý cập nhật phiên bản ứng dụng Mobile (`APK` / `IPA` / DeployGate).

---

## 1. Ba Kênh Thông Báo Thời Gian Thực Tách Biệt

Hệ thống phân tách rạch ròi 3 luồng thông báo theo đúng đối tượng và mức độ khẩn cấp để đảm bảo người vận hành không bị nhiễu thông tin.

```mermaid
flowchart LR
    subgraph Sources["SỰ KIỆN PHÁT SINH TRONG HỆ THỐNG"]
        E1["Đặt lịch mới / Duyệt đơn DN\nBáo nghỉ Monthly-Off\nNghỉ phép TX / Bảo dưỡng Xe (trước 3 ngày)"]
        E2["Cron 00:00 & 15 phút (05:00–23:45)\nXe chưa di chuyển tới điểm đón đầu ca"]
        E3["Vòng đời chuyến đi\nPhân công / Đổi giờ / Cách 1.6km\nĐang đón / Lên xe / Hoàn thành / Hủy"]
    end

    E1 -->|"Ghi web_notifications\n+ WS NotificationCreated"| C1["🔔 Chuông Header Web Admin\n(/notifications)"]
    E2 -->|"Ghi morning_noshow_alerts\n+ Gom nhóm Toast thông minh"| C2["⏰ Màn Cảnh Báo Buổi Sáng\n(/morning-alerts + Badge Menu)"]
    E3 -->|"Ghi app_notifications\n+ WS AppNotificationCreated"| C3["📱 Chuông App Khách & App Lái Xe\n(/app-notifications · VI/JA/EN)"]
```

### 1.1. Chuông Thông báo Chung trên Web Admin (`web_notifications`)
- **API:** `GET /api/v1/notifications`, `PATCH /api/v1/notifications/{id}/read`, `POST /api/v1/notifications/read-all` (`routes/notifications.rs`).
- **Tự động quét nhắc trước 3 ngày (`sync_upcoming_3day_alerts`):**
  - Tự động kiểm tra và sinh thông báo (chống trùng bằng khóa `ref_key` duy nhất: `LEAVE:<id>`, `MAINT:<id>`, `MOFF:<veh>:<date>`) cho:
    1. Lịch nghỉ phép tài xế sắp diễn ra trong vòng **`[hôm nay .. hôm nay + 3 ngày]`**.
    2. Lịch bảo dưỡng / khóa kỹ thuật xe trong vòng **`[hôm nay .. hôm nay + 3 ngày]`**.
    3. Lịch báo nghỉ xe hợp đồng tháng (`Monthly-Off`) từ hôm nay trở đi, kèm đường dẫn `target_route` bấm vào nhảy thẳng tới tab **Xe & Lái xe trống** đúng ngày đó.
  - Ngoài ra nhận thông báo tức thì mỗi khi Khách hàng vừa thêm/sửa/xóa lịch trình trên App hoặc Quản lý `R03` vừa duyệt đơn xe doanh nghiệp.

### 1.2. Cảnh báo Buổi sáng Tài xế Chưa Xuất Phát (`morning_noshow_alerts` — Tối ưu Đội xe lớn)
- **API & Giao diện:** `web-admin/src/pages/morning-alerts.vue` & ngăn kéo xử lý nhanh `components/nori/NoriMorningAlertQuickDrawer.vue` ↔ `api-server/crates/nori-routes-dispatch/src/operations.rs`.
- **Cách tính số đếm Badge trên Menu `/morning-alerts`:**
  - Số đếm đỏ trên thanh Menu Header hiển thị chính xác `unread_total_today` = **số lượng cảnh báo của ngày hôm nay đang ở trạng thái chưa đọc (`is_read = 0`)**.
  - Số đếm **tăng lên** khi đợt quét 15 phút (từ `05:00` đến `23:45`) phát hiện thêm xe có chuyến sắp đón chưa thay đổi ETA so với mốc `00:00`.
  - Số đếm **giảm xuống / biến mất** ngay khi Operator bấm đọc từng cảnh báo, bấm ghi nhận kết quả cuộc gọi, hoặc bấm nút **Đánh dấu đã đọc tất cả (`POST /api/v1/morning-alerts/read-all`)**.
- **Cơ chế Gom nhóm Toast chống tràn màn hình & Ngăn Kéo Xử Lý Nhanh (`NoriMorningAlertQuickDrawer`):**
  - Khi một đợt quét 15 phút phát hiện cùng lúc nhiều tài xế chưa di chuyển (ví dụ 10–20 xe lúc `06:30`), Web Admin **không bắn 20 popup rời rạc che kín màn hình**, mà tự động **gom thành 1 hộp cảnh báo tổng hợp gọn gàng ở góc màn hình** (kèm tùy chọn tạm ẩn popup 30 phút nhưng vẫn cập nhật số đếm trên menu). Operator có thể mở **Ngăn kéo xử lý nhanh ngay trên trang hiện tại** để bấm gọi tài xế và chốt trạng thái (`✅ TX đang đi` hoặc `🔄 Đổi xe BU`) mà không bị ngắt mạch công việc đang làm.

### 1.3. Thông báo Đẩy Đa Ngôn Ngữ trên 2 App Mobile (`app_notifications`)
- **API:** `GET /api/v1/app-notifications`, `PATCH /api/v1/app-notifications/{id}/read`, `POST /api/v1/app-notifications/read-all`.
- Mỗi thông báo lưu sẵn đủ 3 ngôn ngữ (`title_vi/ja/en`, `body_vi/ja/en`), tự động hiển thị theo ngôn ngữ người dùng đang chọn trên App, bao phủ toàn bộ 8 sự kiện vòng đời:
  - `NEW_TRIP` (Chuyến mới được xếp / Khách mới tạo lịch)
  - `SUB_ASSIGNED` (Đã bố trí xe/tài xế BU thay thế)
  - `TRIP_UPDATED` (Thay đổi giờ đón, lộ trình hoặc phương tiện)
  - `DRIVER_APPROACHING` (Tài xế bấm Đang đón hoặc GPS xe tiến vào bán kính `<= 1.6 km`)
  - `PASSENGER_ONBOARD` (Khách đã lên xe, bắt đầu hành trình)
  - `TRIP_COMPLETED` (Hoàn thành chuyến & thông báo số Km GPS)
  - `TRIP_CANCELLED` (Hủy chuyến hoặc điều chuyển ca chạy sang tài xế khác)
  - `CORP_APPROVED` (Quản lý `R03` phê duyệt yêu cầu xe của nhân viên `R04`)

---

## 2. Hệ Thống Email Đơn Ngữ, Cờ `[M]` & Cơ Chế Chống Lỗi Hết Quota SMTP

- **Vị trí mã nguồn:** `api-server/src/domain/email_templates.rs`, `routes/notifications.rs` & `web-admin/src/pages/email-settings.vue`

### 2.1. Quy tắc Email Đơn Ngữ & 7 Mẫu Chuẩn
- **Nguyên tắc Đơn ngữ (`BR-AUTH-01`):** Mỗi email gửi tới khách hàng hoặc nhân viên chỉ trình bày bằng **1 ngôn ngữ duy nhất** (`VI`, `JA`, hoặc `EN`) theo thứ tự ưu tiên: Ngôn ngữ tài khoản người nhận (`accounts.ui_lang`) -> Ngôn ngữ khách trên đơn (`bookings.guest_lang`) -> Tiếng Việt mặc định.
- **Các nhóm mẫu Email tự động:**
  - `EML_AUTH_001`: Mã OTP 6 số khôi phục mật khẩu.
  - `EML_CORP_001`: Thông báo kết quả phê duyệt/từ chối tài khoản nhân viên doanh nghiệp `R04`.
  - `EML_CORP_002`: Thông báo kết quả Quản lý `R03` duyệt/từ chối yêu cầu đặt xe chung.
  - `EML_DISP_001` / `EML_DISP_002`: Xác nhận điều phối xe & thông báo đổi xe/tài xế thay thế BU (sau khi gửi sẽ bật cờ **`[M]` (`mail_sent = 1`)** hiển thị trực tiếp trên ô Lưới 30 ngày để Admin biết khách đã nhận thông tin).

### 2.2. Quản trị Cấu hình SMTP Động & Cơ chế Graceful Outbox Fallback
- Admin có thể cấu hình trực tiếp máy chủ gửi mail ngay trên giao diện **`/email-settings`** (`GET / PUT /api/v1/emails/smtp-settings`) với các preset có sẵn: **`GMAIL`** (tự chuẩn hóa khoảng trắng App Password), **`RESEND`**, **`AWS_SES`**, **`MAILPIT`**, **`CUSTOM`**, hoặc **`LOG_ONLY`**.
- **Cơ chế chịu lỗi thông minh (Graceful Outbox Fallback):**
  - Nếu nhà cung cấp SMTP bên ngoài gặp sự cố mạng tạm thời hoặc hết hạn mức gói miễn phí (ví dụ lỗi Mailtrap Sandbox `535 5.7.0 The email limit is reached`), hàm `send_and_log_email` **không làm sập (`500`) giao dịch đặt xe, duyệt đơn hay cấp OTP**.
  - Thay vào đó, hệ thống tự động lưu đầy đủ nội dung email vào hộp thư đi `email_logs` với trạng thái cảnh báo kèm chi tiết lỗi SMTP để Admin xem lại toàn văn email trên màn `/email-settings` và bấm **Gửi lại (`POST /api/v1/emails/outbox/{id}/resend`)** ngay sau khi đổi cấu hình SMTP.

---

## 3. Quản Lý Phiên Bản App Mobile, Lưu Trữ Gói Cài Đặt & Phát Hành Qua DeployGate

- **Vị trí mã nguồn:** `web-admin/src/pages/app-versions/index.vue` & `pages/app-versions/form.vue` ↔ `api-server/crates/nori-routes-fleet/src/app_versions.rs` & thư mục `ios-signing/`

1. **Quản lý phiên bản tách biệt cho 2 App × 2 Hệ điều hành (Page Tạo/Sửa riêng `/app-versions/form`):**
   - Quản lý riêng `app_code` (`CUSTOMER` cho **NORI Booking**, `DRIVER` cho **NORI Partner**) trên cả `ANDROID` (`.apk`) và `IOS` (`.ipa`).
   - API kiểm tra cập nhật từ App: `GET /api/v1/app-versions/check?app_code=CUSTOMER&platform=ANDROID&current_version=1.0.12`:
     - So sánh `current_version` với bản `ACTIVE` mới nhất (hiện hành **`v1.0.12 · Build 18`**) và `min_supported_version`.
     - Trả về cờ `update_available` và `force_update` (bắt buộc cập nhật mới cho dùng tiếp nếu bản cũ không còn tương thích API) kèm ghi chú phát hành đa ngôn ngữ (`release_notes_vi/ja/en`).
2. **Lưu trữ nhị phân phân mảnh trong PostgreSQL (`app_release_blobs` & `app_release_chunks`):**
   - Khi Admin tải gói `.apk` / `.ipa` (tối đa `300 MB`) lên `/app-versions/form` (`POST /api/v1/app-versions/upload` hoặc tự động qua script `scripts/deploy-deploygate.sh`), hệ thống tính mã kiểm tra `SHA-256` và cắt tệp thành các chunk `2 MB` lưu bền vững trong Neon PostgreSQL. Nhờ đó ngay cả khi API chạy trên hạ tầng Cloud Container tự xóa ổ đĩa tạm sau mỗi lần deploy (Render), các đường dẫn OTA trực tiếp (`/releases/android/nori-booking-customer-v1.0.12.apk` và `/releases/android/nori-partner-driver-v1.0.12.apk`) vẫn luôn phục vụ tệp nguyên vẹn 100%.
3. **Kênh phân phối nội bộ thực tế (DeployGate & PWA Vercel chống cache cũ trên iOS):**
   - Bản phát hành Android mới nhất **`v1.0.12 (Build 18)`** được triển khai tự động qua `bash scripts/deploy-deploygate.sh` (tự động dọn bản cũ vượt hạn mức Free plan trước khi upload) lên tổ chức DeployGate `project-jdwtu` cho cả **NORI Booking (`com.vndriverz.nori.nori_customer`)** và **NORI Partner (`com.vndriverz.nori.nori_driver`)**, đồng bộ cùng lúc với bảng `app_versions` trên Render/PostgreSQL, PWA Vercel (`scripts/deploy-ios-pwa-vercel.sh`) và cấu hình chứng chỉ ký Apple Distribution tại thư mục `ios-signing/`.
