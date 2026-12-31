# Tài Liệu Thống Kê & Đặc Tả Toàn Bộ Logic Tạo Lịch Trình, Điều Phối Xe Hệ Thống NORI

> **Mục đích tài liệu:** Cung cấp bức tranh tổng thể, chính xác 100% theo mã nguồn thực tế (`api-server`, `web-admin`, `customer-app`, `driver-app`) về **tất cả các loại lịch trình / chuyến đi trong hệ thống NORI**: được tạo ra từ đâu, kích hoạt vào thời điểm nào, lưu vào bảng nào, đồng bộ ra sao giữa 3 ứng dụng, kiểm soát chống trùng lặp như thế nào, và đâu là dữ liệu nghiệp vụ thật so với dữ liệu mẫu tự động (`LIVE seed`).

---

## 1. Tổng Quan Kiến Trúc Dữ Liệu Lịch Trình (10 Bảng Liên Quan)

Hệ thống NORI tách bạch rõ **Lịch kế hoạch cá nhân của Khách hàng** và **Lịch điều phối vận hành thực tế**, nhưng liên kết chặt chẽ **1:1 hai chiều** thông qua khóa `linked_booking_id`, đồng thời chịu sự chi phối của các bảng Hợp đồng và Lịch ngoại lệ nguồn lực.

```mermaid
flowchart TB
    subgraph Triggers["1. CÁC NGUỒN KHỞI TẠO LỊCH TRÌNH"]
        T1["📱 App Khách hàng\nLịch cá nhân / Sao chép tuần\n(SCR_CUS_006)"]
        T2["🖥️ Web Admin\nForm Điều phối / Kéo ô Lưới 30 ngày / Xe trống\n(SCR_WEB_004)"]
        T3["📄 Hợp đồng Cố định FIXED\nTạo mới / Nhân bản / Sinh lịch tháng\n(SCR_WEB_011)"]
        T4["🏢 API Yêu cầu xe DN & Duyệt R03\n(/bookings/customer-request)"]
        T5["⚙️ Lịch Ngoại lệ Nguồn lực\nMonthly-Off / Nghỉ phép TX / Bảo dưỡng Xe"]
        T6["🤖 Tự động Ngầm & Seed LIVE\nQuét 00:00 & 15p / Qua ngày mới 00:00"]
    end

    subgraph CoreDB["2. CÁC BẢNG DỮ LIỆU LỊCH TRÌNH TRONG POSTGRESQL"]
        CAL[("customer_calendar_schedules\n(Lịch tuần/ngày KH)")]
        BK[("bookings\n(Chuyến điều phối vận hành chuẩn)")]
        CT[("contracts\n(Hợp đồng FIXED / SHARED / SPOT)")]
        EX[("monthly_off_schedules\ndriver_leave_periods\nvehicle_maintenance_periods\nvehicle_warmup_schedules")]
        OPS[("driver_checkins\nmorning_route_baselines\nmorning_noshow_alerts\ndaily_mileage_settlements")]
    end

    subgraph Apps["3. HIỂN THỊ ĐỒNG BỘ TRÊN 3 ỨNG DỤNG"]
        A1["📱 App Khách hàng\n• Tab Hôm nay (bookings)\n• Tab Lịch trình (calendar + busy slots)"]
        A2["🚘 App Lái xe\n• Tab Hôm nay & Sắp tới (bookings)\n• Tab Lịch KH (calendar)\n• Tab Check-in (driver_checkins)"]
        A3["🖥️ Web Admin\n• Điều phối 5 chế độ xem (/dispatch)\n• Cảnh báo sáng (/morning-alerts)\n• Đối soát Km (/mileage)"]
    end

    T1 -->|"Lưu & Sinh booking 1:1"| CAL
    CAL <-->|"Đồng bộ 2 chiều\n(linked_booking_id)"| BK
    T2 -->|"Tạo / Gán xe / Sửa / Hủy"| BK
    T3 -->|"Sinh chuyến tháng CT-YYMM-XXXX"| CT
    CT -->|"generate_monthly_bookings"| BK
    T4 -->|"PENDING_CORP -> DRAFT"| BK
    T5 -->|"Tạm ngưng FIXED / Đẩy sang NEED_SUB"| EX
    EX -->|"Biến đổi trạng thái & Quỹ xe trống"| BK
    T6 -->|"Quét ETA / Chốt ca / Seed LIVE"| OPS
    T6 -.->|"BK-LIVE-* (chỉ khi slot trống)"| BK

    BK --> A1
    CAL --> A1
    BK --> A2
    CAL --> A2
    OPS --> A2
    BK --> A3
    CAL --> A3
    EX --> A3
    OPS --> A3
```

### Bảng Phân Định Vai Trò 10 Bảng Dữ Liệu Lịch Trình

| STT | Tên bảng PostgreSQL | Tiền tố ID | Vai trò cốt lõi trong hệ thống |
| :-: | :--- | :--- | :--- |
| 1 | `bookings` | `BK-...` | **Bảng vận hành trung tâm (Single Source of Truth cho chuyến chạy thực tế).** Quyết định chuyến nào xuất hiện ở Tab *Hôm nay / Sắp tới* của Tài xế, Tab *Hôm nay* của Khách, Lưới 30 ngày của Admin, Phòng chat nhóm 3 bên (`TRIP_GROUP`) và Đối soát Km. |
| 2 | `customer_calendar_schedules` | `CAL-...` | **Bảng lịch kế hoạch cá nhân/tuần của Khách hàng** (giao diện kiểu Google Calendar). Mỗi dòng liên kết 1:1 sang `bookings.id` qua cột `linked_booking_id`. |
| 3 | `contracts` | `C01..` / `CT-...` | **Bảng Hợp đồng thuê xe** (`FIXED`, `SHARED`, `SPOT`). Chứa cặp `paired_vehicle_id`, `paired_driver_id`, thứ hoạt động `operating_weekdays_csv` và khung giờ mặc định để tự sinh lịch hàng tháng. |
| 4 | `monthly_off_schedules` | `MO-...` | **Lịch báo nghỉ xe hợp đồng tháng (`Monthly-Off`).** Tạm ngưng chuyến `FIXED` gốc trong ngày báo nghỉ mà không xóa chuyến, đồng thời giải phóng xe + tài xế đó vào **Quỹ xe trống (`MONTHLY_OFF_POOL`)**. |
| 5 | `driver_leave_periods` | `LV-...` | **Lịch nghỉ phép của Tài xế** theo ca (`ALL`, `AM`, `PM`). Khi tạo sẽ tự động chuyển các chuyến `CONFIRMED` trùng ca sang `NEED_SUB` (chờ xe/tài xế BU thay thế). |
| 6 | `vehicle_maintenance_periods` | `MT-...` | **Lịch bảo dưỡng / sửa chữa / đăng kiểm xe.** Khi tạo sẽ tự động chuyển các chuyến `CONFIRMED` trùng ngày sang `NEED_SUB` và khóa xe trên Lưới điều phối (màu Đỏ `RED`). |
| 7 | `vehicle_warmup_schedules` | `WU-...` | **Lịch nổ máy bảo dưỡng ắc-quy** cho các xe nhàn rỗi lâu ngày (`idle_days >= 5`). |
| 8 | `driver_checkins` | `CHK-...` | **Lịch sử Tài xế check-in nhận ca hàng ngày** (lưu ngày giờ tới giây, GPS điện thoại, GPS xe và khoảng cách lệch mét). |
| 9 | `morning_route_baselines` & `morning_noshow_alerts` | `MBL-...` / `MNA-...` | **Bảng mốc quét `00:00` và Cảnh báo buổi sáng `05:00–23:45` (15 phút/lần)** phát hiện xe chưa di chuyển tới điểm đón đầu tiên để Operator gọi điện kiểm tra. |
| 10 | `daily_mileage_settlements` | `MS-...` | **Bảng chốt ca & đối soát Km ngày**, tự động tạo/cập nhật khi chuyến đi hoàn tất (`trip_step = 'DONE'`). |

---

## 2. Bảng Thống Kê Tổng Hợp 14 Luồng Tạo & Biến Đổi Lịch Trình ("Khi Nào – Ở Đâu")

| Mã | Tên luồng nghiệp vụ | Khi nào được tạo / kích hoạt? | Ở đâu trên Frontend (UI)? | Ở đâu trên Backend (API & File Rust)? | Bảng ghi dữ liệu & Trạng thái sinh ra |
| :-: | :--- | :--- | :--- | :--- | :--- |
| **A1** | **Khách hàng tạo Lịch trình cá nhân / Sao chép tuần** | Ngay khi Khách (`R03`/`R04`/`R05`) bấm **Lưu lịch trình** hoặc **Sao chép tuần trước** (không cần chờ duyệt). | `customer-app`: `scr_cus_006_booking.dart` (`customer_store.dart`) | `POST /api/v1/calendar-schedules`<br>`POST /api/v1/calendar-schedules/copy-week`<br>(`routes/calendar.rs`) | Ghi `customer_calendar_schedules` (`PLANNED`) **VÀ** tự sinh `bookings` (`CONFIRMED` nếu có TX+Xe rảnh, `NEED_SUB` nếu TX/Xe bận phép/bảo dưỡng, `DRAFT` nếu chưa có TX). |
| **A2** | **Admin tạo / xếp xe Điều phối & Sửa chuỗi lịch hàng loạt (`SINGLE` / `RANGE` / `FOLLOWING`)** | Khi Admin (`R01`) bấm **+ Tạo điều phối**, click/kéo dải ô trên **Lưới 30 ngày**, xếp xe **Đơn nháp**, hoặc sửa **1 ngày / khoảng ngày A→B / từ ngày này về sau** của chuỗi lịch hợp đồng. | `web-admin`: `pages/dispatch.vue`, `DispatchBookingFormModal.vue`, `DispatchSeriesEditScopePanel.vue` | `POST /api/v1/bookings`<br>`PUT /api/v1/bookings/{id}`<br>`POST /api/v1/bookings/{id}/series-update`<br>(`crates/nori-routes-dispatch/src/{dispatch,dispatch_series}.rs`) | Ghi `bookings` (`DRAFT`, `CONFIRMED` xanh mint, hoặc `SUB_ASSIGNED` **vàng nhạt BU** khi đổi xe/lái xe khác cặp cố định). Đồng bộ ngược về `customer_calendar_schedules` và tùy chọn cập nhật mặc định Hợp đồng. |
| **A3** | **Tự động sinh Lịch Cuốn chiếu 2 Tháng & Theo Cầu (`FIXED`)** | 1) Tạo/Sửa/Clone HĐ `FIXED` (**sinh cuốn chiếu 2 tháng**)<br>2) Server boot / bước sang ngày-tháng mới<br>3) Admin mở xem Lưới/Lịch tương lai (**On-Demand Auto-Ensure**)<br>4) Admin bấm **📅 Sinh lịch (`YYYY-MM`)**. | `web-admin`: `pages/contracts/index.vue`, `pages/dispatch.vue` | `POST /api/v1/contracts`<br>`PUT /api/v1/contracts/{id}`<br>`POST /api/v1/contracts/{id}/clone`<br>`POST /api/v1/contracts/{id}/generate-monthly-bookings`<br>`ensure_fixed_contracts_for_window` (`routes/contracts.rs`) | Sinh theo đợt **1 câu `INSERT` gộp nhiều dòng** (`CT-YYMM-XXXX`) dựa trên `DispatchConflictSnapshot` tải 1 lần cho tháng mục tiêu + bộ đệm RAM O(1) `ensured_fixed_months` giúp DB luôn nhẹ nhưng không bao giờ thiếu lịch tương lai. |
| **A4** | **Khách gửi Yêu cầu xe chung & Quản lý `R03` duyệt** | Khi gọi API yêu cầu đặt xe doanh nghiệp (`R04` tạo -> `R03` vào duyệt). | API hỗ trợ quy trình duyệt nội bộ DN (`customer-app` `scr_cus_008_corp_approval.dart`) | `POST /api/v1/bookings/customer-request` (`dispatch.rs`)<br>`POST /api/v1/corporate/booking-requests/{id}/review` (`customers.rs`) | `R04` tạo -> `bookings` (`PENDING_CORP`).<br>`R03` bấm Duyệt -> chuyển `DRAFT` báo Admin xếp xe; Từ chối -> `REJECTED`. (`R03`/`R05` tạo -> thẳng `DRAFT`). |
| **B1** | **Báo nghỉ Xe Hợp đồng Tháng (`Monthly-Off`)** | Khi Khách (`R03`/`R04`) hoặc Admin báo ngày không dùng xe tháng. | `customer-app`: `scr_cus_005_monthly_off.dart`<br>`web-admin`: `pages/dispatch.vue` | `POST /api/v1/monthly-off`<br>`DELETE /api/v1/monthly-off/{id}`<br>(`routes/dispatch.rs`) | Ghi `monthly_off_schedules`. Tạm ẩn chuyến `FIXED` ngày đó và đưa Xe + Tài xế sang Quỹ xe trống `MONTHLY_OFF_POOL`. |
| **B2** | **Tạo Lịch Nghỉ phép Tài xế (`ALL` / `AM` / `PM`)** | Khi Admin thêm kỳ nghỉ phép cho Tài xế. | `web-admin`: `pages/drivers.vue` | `POST /api/v1/drivers/{id}/leaves`<br>(`routes/drivers.rs`) | Ghi `driver_leave_periods`. Tự động chuyển mọi chuyến `CONFIRMED` trùng ngày/ca của TX sang `NEED_SUB` (`YELLOW`, `is_substitute_bu = 1`). |
| **B3** | **Tạo Lịch Bảo dưỡng Xe & Khóa Đăng kiểm** | Khi Admin thêm kỳ bảo dưỡng/sửa chữa hoặc cập nhật `inspection_expiry_date`. | `web-admin`: `pages/vehicles.vue` | `POST /api/v1/vehicles/{id}/maintenance`<br>`PUT /api/v1/vehicles/{id}`<br>(`routes/vehicles.rs`) | Ghi `vehicle_maintenance_periods`. Tự động chuyển mọi chuyến `CONFIRMED` trùng ngày của xe sang `NEED_SUB` (`YELLOW`). Xe hết đăng kiểm bị khóa điều phối `409`. |
| **B4** | **Lịch Nổ máy Xe Nhàn rỗi (`Warmup`)** | Khi Admin lập lịch nổ máy cho xe nghỉ `>= 5 ngày`. | `web-admin`: `pages/vehicles.vue` | `POST /api/v1/vehicles/{id}/warmup`<br>(`routes/vehicles.rs`) | Ghi `vehicle_warmup_schedules` và reset `vehicles.idle_days = 0`. |
| **B5** | **Tài xế Đổi xe Vận hành Trong ngày** | Khi Tài xế chọn đổi sang xe khác cho ca chạy hôm nay. | `driver-app`: `scr_drv_005_vehicle_swap.dart` | `POST /api/v1/driver/vehicle-swap`<br>(`routes/dispatch.rs`) | Cập nhật `driver_profiles.today_vehicle_id` và đổi `vehicle_id` trên toàn bộ `bookings` chưa `DONE` trong ngày hôm nay của TX đó. |
| **C1** | **Tài xế Check-in Nhận ca Buổi sáng** | Khi Tài xế bấm nút **Check-in nhận ca** trên App Lái xe. | `driver-app`: `scr_drv_008_checkin.dart` (Menu số 3) | `POST /api/v1/driver/check-in`<br>(`routes/operations.rs`) | Ghi `driver_checkins`, cập nhật GPS tài xế và đánh dấu `driver_checked_in = 1` trên `morning_noshow_alerts` + Lưới 30 ngày. |
| **C2** | **Cron Tự động Quét Mốc `00:00` & Cảnh báo `05:00–23:45`** | Tự động chạy ngầm: mốc gốc lúc **`00:00`**, và quét di chuyển mỗi **15 phút** từ **`05:00`** đến **`23:45`** hàng ngày. | `web-admin`: `pages/morning-alerts.vue` | `spawn_morning_noshow_scheduler`<br>`POST /api/v1/morning-alerts/run-scan`<br>(`routes/operations.rs`) | Ghi `morning_route_baselines` lúc `00:00` và sinh/cập nhật `morning_noshow_alerts` mỗi 15p. Nếu Operator gọi TX không nghe máy -> chuyển `bookings` sang `NEED_SUB`. |
| **C3** | **Tự chữa lành Đồng bộ Lịch KH (`Auto-Heal`)** | Khi Server khởi động, khi bước qua `00:00` ngày mới, và khi tải `GET /calendar-schedules`. | Tự động ngầm ở Backend | `heal_unlinked_calendar_schedules`<br>(`routes/calendar.rs`, `lib.rs`, `state.rs`) | Gắn `linked_booking_id` cho các lịch KH khớp thông tin hoặc tự sinh `bookings` còn thiếu cho lịch do người dùng tạo từ hôm nay trở đi. |
| **C4** | **Đối soát & Chốt ca Quá hạn Cuối ngày (EOD)** | Khi Admin bấm xử lý chuyến quá hạn (đơn lẻ hoặc chốt hàng loạt cuối ngày). | `web-admin`: `pages/dispatch.vue` | `POST /api/v1/bookings/{id}/resolve-status`<br>`POST /api/v1/bookings/reconcile-overdue`<br>(`routes/dispatch.rs`) | Chuyến đã đón (`ONBOARD`/`PICKUP`) -> chốt `DONE` + ghi `daily_mileage_settlements`. Chuyến chưa đón (`WAITING`/`NEED_SUB`) -> hủy `CANCELLED`. |
| **D1** | **Seed Dữ liệu Mẫu & Cuộn ngày `LIVE` (`BK-LIVE-*`)** | 1) Lần đầu DB rỗng<br>2) Server boot (`ON CONFLICT DO NOTHING`)<br>3) Qua `00:00` ngày mới ở chế độ `LIVE`. | Tự động ngầm ở Backend phục vụ môi trường Demo/Staging sống | `seed_demo_data_if_empty` (`seed.rs`)<br>`ensure_extended_test_dataset` & `ensure_live_today_operational_data` (`seed_extended.rs`)<br>`ensure_initial_weekly_calendar_seed` (`calendar.rs`) | Sinh bộ dữ liệu nền (`BK-101..492`), lịch mẫu ban đầu (`CAL-SEED-*` chỉ khi bảng trống), và tối đa 10 chuyến `BK-LIVE-YYYYMMDD-01..10` mỗi ngày mới (**tự bỏ qua nếu TX/Xe/Khách đã có lịch thật**). |

---

## 3. Chi Tiết Nhóm A — Các Luồng Tạo Lịch Trình Nghiệp Vụ Chính

### A1. Khách hàng lên Lịch trình Cá nhân / Tuần trên App Khách hàng (`SCR_CUS_006`)
- **Vị trí mã nguồn:**
  - Frontend: `customer-app/lib/screens/scr_cus_006_booking.dart`, `customer-app/lib/state/customer_store.dart`
  - Backend: `api-server/src/routes/calendar.rs` (`create_calendar_schedule`, `update_calendar_schedule`, `copy_previous_week_schedules`, `delete_calendar_schedule`, `upsert_operational_booking_for_calendar`)
- **Ai được phép tạo & Phạm vi nhìn thấy (Chuẩn hóa Cách ly Tuyệt đối theo Từng Cá nhân):**
  - Mọi tài khoản Khách hàng (`R03` Quản lý DN, `R04` Nhân viên DN, `R05` Khách lẻ) và `R01` Admin.
  - **Cách ly tuyệt đối lịch đi & thống kê Km theo cá nhân trên App Khách hàng:** Dù nhiều người dùng (ví dụ `Tanaka Kenji` và `Lê Thu Trang`) cùng thuộc chung một công ty lớn (`SAKURA-VN`), **Tab 1 (`Hôm nay`)**, **Tab 2 (`Lịch trình`)** và **Lịch sử Km** trên App Khách hàng chỉ hiển thị và thống kê các chuyến đi của **chính cá nhân tài khoản đang đăng nhập** (`requester_account_id == auth.sub` hoặc khớp định danh tài khoản). Các yêu cầu xe chờ duyệt của nhân viên khác trong công ty chỉ hiển thị riêng tại **Tab Phê duyệt nội bộ (`SCR_CUS_008`)** của tài khoản có quyền duyệt `R03`, không trộn vào lịch cá nhân.
  - **Tối ưu hiển thị trên Tab 1 (`Hôm nay`) & Tab 2 (`Lịch trình`):**
    - **Tab 1 (`Hôm nay`):** Tự động ưu tiên mở thẻ chuyến đang thực thi hiện tại (`ONBOARD` -> `PICKUP` -> chuyến sắp khởi hành gần nhất). Khối *"Các chuyến tiếp theo trong ngày"* bên dưới tự động ẩn các chuyến cũ đã hoàn thành (`trip_step != 'DONE'`), chỉ hiển thị các chuyến sắp chạy / đang điều phối.
    - **Tab 2 (`Lịch trình`):** Mặc định mở ở **chế độ xem theo Ngày hiện tại (`Day view`)**. Nút **`+ Lên lịch đi mới`** mở Bottom Sheet đồng bộ phong cách gọn gàng như Phiếu Báo cáo Ngày của App Lái xe và **tự động reset sạch toàn bộ form** ngay sau khi lưu thành công. Toàn bộ chuyến đi của chính tài khoản khách hàng luôn hiển thị **thẻ màu Xanh cá nhân** (tuyệt đối không bị tô nhầm sang màu Đỏ *"Tài xế/Xe đã kín lịch"* vốn chỉ dành cho ca bận của người khác).
  - Tài xế (`R02`) nhìn thấy toàn bộ lịch mà khách hàng đã lên có gán `assigned_driver_id` là mình (hoặc thuộc công ty mà tài xế đang đứng cặp hợp đồng `FIXED`/`SHARED`).
- **Quy trình xử lý khi Khách bấm "Lưu lịch trình" (Không cần phê duyệt trung gian):**
  1. **Khóa nguyên tử & Validate:** Backend giữ khóa `state.schedule_mutation_lock`, tự động suy diễn cặp `assigned_driver_id` + `assigned_vehicle_id` từ Hợp đồng đang hiệu lực của công ty khách (ưu tiên `FIXED` trước, `SHARED` sau), sau đó kiểm tra chống trùng lịch cho cả **Hành khách** và **Tài xế/Xe**.
  2. **Lưu lịch kế hoạch:** Ghi ngay vào `customer_calendar_schedules` với `status = 'PLANNED'`.
  3. **Tự động sinh / cập nhật chuyến vận hành 1:1 (`upsert_operational_booking_for_calendar`):**
     - **Trường hợp đủ Tài xế + Xe và tài nguyên sẵn sàng:** Sinh ngay bản ghi `bookings` với `status = 'CONFIRMED'`, `color_state = 'GREEN'`, `trip_step = 'WAITING'`, gắn `customer_calendar_schedules.linked_booking_id = bookings.id`, đồng thời tự tạo phòng chat 3 bên (`TRIP_GROUP` gồm Khách + Tài xế + Điều phối). Chuyến xuất hiện **ngay lập tức** ở Tab **Hôm nay** (nếu ngày đi là hôm nay) của cả App Khách hàng và App Lái xe.
     - **Trường hợp Tài xế đang có lịch nghỉ phép hoặc Xe bảo dưỡng / hết hạn đăng kiểm:** Sinh `bookings` với `status = 'NEED_SUB'`, `color_state = 'YELLOW'` để cảnh báo Admin gán xe BU thay thế.
     - **Trường hợp Khách lẻ (`R05`) hoặc công ty chưa có cặp Tài xế mặc định:** Sinh `bookings` với `status = 'DRAFT'`, `color_state = 'YELLOW'` để đưa vào hàng đợi chờ Admin xếp xe trên Web Admin.
  4. **Thông báo tức thì (Realtime Notifications):**
     - Đẩy `web_notifications` (`NEW_BOOKING`) + sự kiện WebSocket `NotificationCreated` & `StateSynced("bookings" / "calendar_schedules")` lên Web Admin.
     - Đẩy thông báo đa ngôn ngữ (`VI` / `JA` / `EN`) vào chuông thông báo của **App Lái xe** (`NEW_TRIP` / `TRIP_UPDATED` / `TRIP_CANCELLED`).
- **Tính năng "Sao chép tuần trước" (`POST /api/v1/calendar-schedules/copy-week`):**
  - Quét toàn bộ lịch của người dùng ở tuần `target_week_start - 7 ngày`, dịch ngày sang tuần mục tiêu `target_week_start`.
  - Bỏ qua các khung giờ bị trùng với lịch đã có hoặc trùng ca bận của tài xế ở tuần mới; với mỗi mục hợp lệ sẽ vừa chèn `customer_calendar_schedules` vừa tự sinh `bookings` vận hành tương ứng.

### A2. Admin Điều phối Trực tiếp trên Web Admin (`SCR_WEB_004` `/dispatch`)
- **Vị trí mã nguồn:**
  - Frontend: `web-admin/src/pages/dispatch.vue`, `components/dispatch/DispatchBookingFormModal.vue`, `DispatchSeriesEditScopePanel.vue`, `DispatchMatrix30dTable.vue`, `DispatchAvailVehiclesPanel.vue`, `DispatchAvailDriversPanel.vue`
  - Backend: `api-server/crates/nori-routes-dispatch/src/dispatch/` (`mod.rs`, `matrix.rs`, `mutations.rs`, `options.rs`) & `dispatch_series.rs`
- **Các Điểm chạm & Chuẩn hóa Thao tác Điều phối trên `/dispatch`:**
  1. **Form Tạo / Sửa Điều phối cân đối 4 bước + Chọn giờ nhanh 30 phút (`NoriTimePicker`):**
     - Bố cục Popup chia thành 4 khối đánh số cân đối (*1. Khách hàng & Hành khách*, *2. Ngày chạy & Khung giờ*, *3. Tài xế – Xe & Thanh toán*, *4. Lộ trình & Google Maps*), tự động điền sẵn lộ trình dự kiến từ Hợp đồng, dùng Select chọn giờ bước 30 phút (`00:00 → 00:30 ... → 23:30`) và khóa validate `isHydrating` / `touchOnLoad = false` khi vừa mở popup sửa chuyến để không báo lỗi đỏ trước khi người dùng thao tác.
     - Hỗ trợ dải nút chọn ngày nhanh giống Hợp đồng (**`T2 – T6`**, **`T2 – T7`**, **`Cả tuần`**, **`Đến cuối tháng`**) kèm **`Trừ ngày nghỉ lễ VN`** gửi `target_dates` tạo hàng loạt chuyến trong 1 lần bấm.
  2. **Lưới 30 ngày đồng nhất độ rộng cột, căn đỉnh `top` & Tô màu Vàng nhạt (`#FEF9C3`) khi Đổi Xe/Tài xế BU:**
     - Gồm **4 chế độ xem tối ưu tốc độ**: **Theo Xe (`mat_veh`)**, **Theo Tài xế (`mat_drv`)**, **Theo Khách hàng (`mat_cus`)**, và **Theo Tài khoản Khách hàng (`mat_acc` — gom các tài khoản con của cùng công ty nằm liền kề trên dưới)** *(đã bỏ nút `Cột gọn` thừa và bỏ chế độ `"Xem tất cả"`)*.
     - Toàn bộ các cột ngày có **độ rộng `width` bằng nhau**, các ô chứa 1 hoặc nhiều chuyến luôn **căn lề trên cùng (`vertical-align: top`)**, và mỗi thẻ chuyến hiển thị đầy đủ **khung giờ dự kiến (`start–end`) + tên hành khách / tài khoản khách hàng**.
     - **Phân biệt màu trực quan:** Chuyến `CONFIRMED` chạy đúng cặp Xe & Tài xế cố định tô nền **Xanh mint dịu mắt**; bất kỳ chuyến nào của Hợp đồng cố định có **đổi Xe hoặc đổi Tài xế khác với cặp cố định ban đầu (chạy thay BU)** đều tự động tô nền **Màu vàng nhạt (`#FEF9C3`, viền `#FDE047`)** kèm nhãn `🔄 BU`.
  3. **Sửa Hàng Loạt Chuỗi Lịch Hợp Đồng Kiểu Google Calendar (`POST /api/v1/bookings/{id}/series-update`):**
     - Khi mở sửa một chuyến thuộc chuỗi lịch trong tháng, khối `DispatchSeriesEditScopePanel` cho phép chọn 3 phạm vi cập nhật mà không phải sửa thủ công từng ngày:
       - **`Chỉ ngày này` (`SINGLE`):** Chỉ cập nhật chuyến của ngày đang mở.
       - **`Từ ngày A → B` (`RANGE`):** Chọn khoảng ngày `A → B`, lọc theo các thứ trong tuần, tùy chọn bỏ qua ngày nghỉ lễ VN, bấm loại trừ từng chip ngày lẻ, và chọn chính sách **`Dừng báo lỗi nếu có ngày trùng` (`STRICT`)** hoặc **`Tự bỏ qua ngày trùng & cập nhật các ngày hợp lệ` (`SKIP_CONFLICTS`)**.
       - **`Từ ngày này về sau` (`FOLLOWING`):** Áp dụng cho toàn bộ các chuyến tương lai của hợp đồng từ ngày đang chọn trở đi, kèm tùy chọn đồng bộ cập nhật luôn thông số mặc định trên Hợp đồng gốc (`update_contract_defaults`).
     - Hệ thống tự phát hiện đúng các trường người dùng vừa sửa (`changed_fields`: giờ đón/trả, tài xế, xe, hành khách, lộ trình, màu trạng thái, thanh toán) để chỉ cập nhật các trường đó và **tự động bỏ qua các chuyến quá khứ đã `DONE`**.
  4. **Xóa trực tiếp ô lịch ngay trên Lưới 30 ngày (`DELETE /api/v1/bookings/{id}?cell_date=YYYY-MM-DD`):** Các ô lịch đang ở trạng thái điều phối (chưa `ONBOARD`/`DONE`) có icon xóa kèm hộp thoại xác nhận `confirmNori`; nếu là chuyến nhiều ngày sẽ tự động cắt/tách dải ngày mà không ảnh hưởng các ngày còn lại.
  5. **Quỹ Xe & Lái xe trống + Liên kết `source_calendar_id` 1:1:** Hỗ trợ kéo chọn khung giờ `06:00–22:00` hoặc Lưới 30 ngày với thanh cuộn ngang cố định phía trên; khi điều phối từ mục Lịch KH chưa gắn booking, `source_calendar_id` nối thẳng khóa `1:1` vào `customer_calendar_schedules.linked_booking_id`.
- **Tô màu Ngày Nghỉ Lễ Việt Nam (`2024–2030`) & Chủ Nhật đồng bộ Web + 2 App:**
  - Toàn bộ các cột ngày Chủ nhật và ngày Nghỉ lễ chính thức của Việt Nam (Tết Dương lịch, Tết Nguyên đán, Giỗ Tổ Hùng Vương 10/3 ÂL, 30/4–1/5, Quốc khánh 2/9 và các ngày nghỉ bù giai đoạn `2024–2030` trong `vnHolidays.ts` & `vn_holidays.dart`) được bôi màu nền hồng/đỏ nhạt kèm tooltip tên ngày lễ trên Lưới 30 ngày `/dispatch`, các ô chọn ngày trên Web Admin và hộp chọn ngày tiếng Việt (`NoriVnDatePickerDialog`) / thanh lịch tuần trên cả App Khách hàng lẫn App Lái xe.
- **Quy tắc quyết định trạng thái khi Admin bấm Lưu:**
  - `save_as_draft = true` -> Lưu `status = 'DRAFT'`, `color_state = 'YELLOW'`, xóa trắng `vehicle_id = NULL`, `driver_id = NULL`.
  - `save_as_draft = false` -> Bắt buộc phải chọn đủ `vehicle_id` và `driver_id`. Sau khi vượt qua toàn bộ bộ lọc chống trùng lặp:
    - Nếu là chuyến mới thông thường -> `status = 'CONFIRMED'`, `color_state = 'GREEN'`.
    - Nếu đang thay thế xe/tài xế cho chuyến `NEED_SUB` hoặc bật cờ xe BU (`is_substitute_bu = true`) -> `status = 'SUB_ASSIGNED'`, `color_state = 'YELLOW'`.
    - Tự động tạo phòng chat `TRIP_GROUP`, bắn thông báo App cho Khách + Tài xế, và gửi Email xác nhận nếu `send_email = true`.

### A3. Tự động Sinh Lịch Cuốn Chiếu 2 Tháng & Theo Cầu từ Hợp đồng `FIXED` (`SCR_WEB_011`)
- **Vị trí mã nguồn:**
  - Frontend: `web-admin/src/pages/contracts/index.vue` (tích hợp nút **`📅 Sinh lịch`** + Modal chọn tháng `YYYY-MM` cho từng dòng hợp đồng `FIXED`)
  - Backend: `api-server/src/routes/contracts.rs` (`create_contract`, `update_contract`, `clone_contract`, `generate_monthly_bookings`, `generate_monthly_bookings_internal`, `ensure_fixed_contracts_rolling_2m`, `ensure_fixed_contracts_for_window`)
- **Kiến trúc Sinh lịch Cuốn chiếu + Tự bù Theo Cầu (Rolling 2-Month + On-Demand Window Auto-Generation):**
  > [!TIP]
  > Thay vì đổ cứng hàng trăm bản ghi cho cả 1–3 năm hợp đồng ngay lúc tạo làm phình bảng `bookings`, hệ thống áp dụng cơ chế **Cuốn chiếu 2 tháng (`anchor_ym` + `anchor_ym + 1`) kết hợp Tự sinh Theo Cầu (`ensure_fixed_contracts_for_window`)** có cache RAM `AppState::ensured_fixed_months`:
  1. **Khi Tạo mới, Sửa hoặc Gia hạn/Clone Hợp đồng `FIXED`** (`POST /api/v1/contracts`, `PUT /api/v1/contracts/{id}`, `POST /api/v1/contracts/{id}/clone`):
     - Hệ thống xóa cache `state.invalidate_fixed_months_cache()`, tự tìm tài khoản khách hàng đại diện (`resolve_booking_requester_account_id`), nâng cấp các chuyến `DRAFT` cũ lên `CONFIRMED` (`GREEN`), thu hồi các chuyến `WAITING` nằm ngoài biên ngày mới (nếu Admin thu hẹp thời hạn HĐ), và **tự động sinh cuốn chiếu 2 tháng kế tiếp** (ví dụ HĐ `C34` `2027-01-01 → 2028-01-01` sinh ngay `2027-01` và `2027-02`).
  2. **Khi Server khởi động hoặc bước qua ngày/tháng mới (`ensure_fixed_contracts_rolling_2m`):**
     - Tự động đảm bảo mọi hợp đồng `FIXED` đang/sắp hiệu lực luôn có sẵn đủ lịch của **tháng hiện tại và tháng kế tiếp**.
  3. **Khi Admin hoặc Khách hàng tra cứu bất kỳ khoảng ngày tương lai nào (`ensure_fixed_contracts_for_window`):**
     - Được gắn trực tiếp vào Lưới 30 ngày `/dispatch/matrix`, Bảng điều phối ngày `/dispatch/board`, Quỹ Xe & Lái xe trống `/dispatch/available-*-matrix`, Check-in `/check-ins` và Lịch trình `/calendar-schedules`.
     - Nếu người dùng mở xem tháng xa trong tương lai (ví dụ `2027-03`, `2027-08`... nằm trong kỳ hạn HĐ `C34`), Backend kiểm tra `AppState::ensured_fixed_months` trong `O(1)`: nếu tháng đó chưa sinh, hệ thống tự động sinh tức thì trước khi trả dữ liệu; từ lần truy vấn thứ 2 trở đi tốn **`0` câu SQL**.
  4. **Khi Admin chủ động bấm nút `📅 Sinh lịch` trên `/contracts`** (`POST /api/v1/contracts/{id}/generate-monthly-bookings` với `month = "YYYY-MM"`):
     - Cho phép chọn bất kỳ tháng nào nằm trong `[start_date .. end_date]` để sinh trước theo yêu cầu vận hành và hiển thị rõ số chuyến tạo mới vs số ngày bỏ qua do đã tồn tại.
- **Thuật toán sinh chuyến hàng loạt tối ưu Batch (`generate_monthly_bookings_internal`):**
  1. Xác định giao thoa giữa `[contract.start_date .. contract.end_date]` và `[YYYY-MM-01 .. YYYY-MM-cuối_tháng]`, lọc theo `operating_weekdays_csv` (mặc định `MON,TUE,WED,THU,FRI`).
  2. **Tải gom 1 đợt song song (`tokio::try_join!`)** toàn bộ chuyến hiện có của hợp đồng, lịch bận của hành khách và `DispatchConflictSnapshot` của tháng mục tiêu (thay vì lặp N+1 câu SQL theo từng ngày).
  3. Kiểm tra xung đột trong bộ nhớ `O(1)` cho từng ngày (`check_resource_conflict_on_single_day`), cấp phát dải mã `CT-YYMM-XXXX` nguyên tử trong **1 câu SQL duy nhất (`next_booking_nos_batch`)**, và chèn toàn bộ các chuyến của tháng bằng **1 câu `INSERT` đa dòng (`QueryBuilder`)**.

### A4. Luồng Yêu cầu Đặt xe Doanh nghiệp có Phê duyệt Nội bộ (`/bookings/customer-request`)
- **Vị trí mã nguồn:** `api-server/src/routes/dispatch.rs` (`customer_request_booking`) & `api-server/src/routes/customers.rs` (`list_corporate_approvals`, `review_booking_request`).
- **Ghi chú kiến trúc quan trọng:**
  - Trên giao diện App Khách hàng hiện tại, màn đặt lịch chính (`SCR_CUS_006`) đã được nâng cấp sang mô hình **Lịch trình Google Calendar (`Luồng A1`)** lưu thẳng không cần duyệt theo yêu cầu vận hành mới.
  - Tuy nhiên hệ thống API vẫn hỗ trợ trọn vẹn luồng yêu cầu phê duyệt doanh nghiệp:
    - Khi Nhân viên (`R04`) gửi qua `POST /api/v1/bookings/customer-request` -> Sinh `bookings` ở trạng thái `PENDING_CORP` (`rental_type = 'SHARED'`).
    - Quản lý Doanh nghiệp (`R03`) duyệt tại `POST /api/v1/corporate/booking-requests/{id}/review`: Nếu `APPROVE` -> kiểm tra lại chống trùng lịch rồi chuyển `status = 'DRAFT'` đẩy sang Web Admin chờ điều phối xếp xe; nếu `REJECT` -> chuyển `status = 'REJECTED'` và thông báo lý do cho nhân viên.

---

## 4. Chi Tiết Nhóm B — Các Luồng Lịch Ngoại Lệ & Điều Chuyển Nguồn Lực

| Luồng ngoại lệ | API & Hàm xử lý | Tác động tự động lên Lịch trình (`bookings`) & Nguồn lực |
| :--- | :--- | :--- |
| **B1. Báo nghỉ Xe Hợp đồng Tháng (`Monthly-Off`)** | `POST /api/v1/monthly-off`<br>`DELETE /api/v1/monthly-off/{id}`<br>(`dispatch.rs`) | • Ghi dòng vào `monthly_off_schedules` cho `contract_id`, `vehicle_id`, `driver_id`, `off_date`.<br>• Chuyến `FIXED` gốc ngày hôm đó **không bị xóa** nhưng được đánh dấu `is_monthly_off = true` (tạm ngưng phục vụ khách cố định đó).<br>• **Giải phóng tài nguyên:** Xe và Tài xế của hợp đồng `FIXED` đó lập tức xuất hiện trong **Quỹ Xe & Lái xe trống (`MONTHLY_OFF_POOL`)** và được mở khóa để Admin điều phối phục vụ khách hàng khác trong ngày `off_date`.<br>• **Chốt an toàn khi hủy báo nghỉ:** Nếu Admin đã gán xe đó chạy chuyến khách khác vào ngày `off_date`, lệnh `DELETE /monthly-off/{id}` sẽ bị chặn lỗi `409 Conflict` cho tới khi thu hồi chuyến điều thêm kia. |
| **B2. Lịch Nghỉ phép Tài xế (`ALL` / `AM` / `PM`)** | `POST /api/v1/drivers/{id}/leaves`<br>(`drivers.rs`) | • Ghi `driver_leave_periods` với ca nghỉ: `ALL` (`00:00–23:59`), `AM` (`00:00–12:00`), hoặc `PM` (`12:00–23:59`).<br>• Tự động quét mọi `bookings` có `driver_id` đó đang `CONFIRMED` mà giao thoa cả ngày lẫn khung giờ ca nghỉ -> chuyển đồng loạt sang `status = 'NEED_SUB'`, `color_state = 'YELLOW'`, `is_substitute_bu = 1` và bắn cảnh báo cho Admin + Khách hàng.<br>• Chặn cứng `409` mọi thao tác xếp chuyến mới cho tài xế vào ca nghỉ đó. |
| **B3. Lịch Bảo dưỡng Xe & Hạn Đăng kiểm** | `POST /api/v1/vehicles/{id}/maintenance`<br>`PUT /api/v1/vehicles/{id}`<br>(`vehicles.rs`) | • Khi thêm kỳ bảo dưỡng vào `vehicle_maintenance_periods`: Tự động chuyển mọi chuyến `CONFIRMED` của xe trong khoảng `from_date..to_date` sang `status = 'NEED_SUB'`, `color_state = 'YELLOW'`, `is_substitute_bu = 1`.<br>• Khi `vehicles.inspection_expiry_date` còn `<= 30 ngày`: Cảnh báo sắp hết hạn trên danh sách Master Xe; khi `< ngày kết thúc chuyến`: Đánh đỏ bản ghi xe và **chặn cứng `409`** không cho điều phối hoặc đổi sang xe đó. |
| **B4. Lịch Nổ máy Xe Nhàn rỗi (`Warmup`)** | `POST /api/v1/vehicles/{id}/warmup`<br>(`vehicles.rs`) | • Ghi lịch nổ máy vào `vehicle_warmup_schedules` cho xe đang nghỉ dài ngày và đặt lại `vehicles.idle_days = 0`. |
| **B5. Tài xế Đổi xe Trong ngày (`Vehicle Swap`)** | `POST /api/v1/driver/vehicle-swap`<br>(`dispatch.rs`) | • Tài xế (`R02`) chọn xe thay thế cho ngày hôm nay. Backend giữ khóa `schedule_mutation_lock`, kiểm tra hạng bằng lái (`min_license`), hạn đăng kiểm, lịch bảo dưỡng, lịch bận của xe đích, và **chặn không cho lấy xe đang gắn Hợp đồng `FIXED` của khách khác (trừ khi xe đó đang `Monthly-Off` hôm nay)**.<br>• Hợp lệ -> Cập nhật `today_vehicle_id` và đổi `vehicle_id` cho tất cả chuyến chưa `DONE` trong ngày hôm nay của tài xế. |

---

## 5. Chi Tiết Nhóm C — Tiến Trình Ngầm Tự Động, Check-in & Đối Soát Cuối Ngày

### C1. Tiến trình Cảnh báo Buổi sáng (`spawn_morning_noshow_scheduler` — `routes/operations.rs`)
- Được khởi chạy tự động trong `tokio::spawn` ngay khi `nori-api-server` boot (`lib.rs`), tick mỗi **20 giây** theo múi giờ Việt Nam (`UTC+7`) và lưu trạng thái đã chạy vào bảng `system_configs` (`morning_last_00h_scan_date`, `morning_last_15m_slot_key`) để dù server restart cũng không bỏ sót mốc quét:
  1. **Quét mốc gốc lúc `00:00` hàng ngày (`run_morning_baseline_00h_scan`):**
     - Tìm chuyến đi sớm nhất trong ngày của từng xe đã xếp lịch (`CONFIRMED` / `SUB_ASSIGNED`).
     - Đo tọa độ GPS của xe lúc `00:00` so với điểm đón đầu tiên, tính khoảng cách đường bộ ước tính và thời gian di chuyển dự kiến (`baseline_eta_minutes`), lưu vào `morning_route_baselines`.
  2. **Quét kiểm tra di chuyển mỗi 15 phút từ `05:00` sáng đến `23:45` đêm (`run_morning_15m_movement_check`):**
     - Chạy ở các mốc `05:00`, `05:15`, `05:30`, ..., `23:45` (tổng cộng 76 mốc/ngày).
     - Nếu xe được xếp cho chuyến sắp đón mà thời gian ETA từ vị trí hiện tại tới điểm đón vẫn chưa cải thiện so với mốc `00:00` (xe chưa di chuyển) và chuyến vẫn đang `WAITING`, hệ thống sinh/cập nhật bản ghi `morning_noshow_alerts` và đẩy thông báo WebSocket gom nhóm tới màn **`/morning-alerts`** của Operator.
     - Operator đọc cảnh báo và gọi điện cho tài xế: Nếu ghi nhận kết quả **`NO_ANSWER_NEED_SUB` (Không nghe máy -> Cần xe BU)** qua `POST /api/v1/morning-alerts/{id}/call-action`, hệ thống tự động chuyển chuyến `bookings` đó sang `status = 'NEED_SUB'`, `color_state = 'YELLOW'`.

### C2. Tài xế Check-in Nhận ca (`POST /api/v1/driver/check-in` — `routes/operations.rs`)
- Tài xế thao tác tại Menu số 3 (**Check-in**) trên App Lái xe (`scr_drv_008_checkin.dart`).
- Lưu đầy đủ: Nhân viên, ngày (`YYYY-MM-DD`), giờ-phút-giây (`HH:MM:SS`), tọa độ & địa chỉ GPS của App, tọa độ & địa chỉ GPS của Xe, khoảng cách lệch mét giữa App và Xe (`distance_app_to_vehicle_m` — cảnh báo nếu `> 500m`).
- Hiển thị trực tiếp trạng thái đã/chưa check-in trên **Lưới 30 ngày (Tài xế)**, tab **Xe & Lái xe trống**, và tab **Check-in & Lịch KH** (highlight nổi bật các tài xế có lịch chạy hôm nay nhưng chưa check-in).

### C3. Tự chữa lành Liên kết Lịch KH (`heal_unlinked_calendar_schedules` — `routes/calendar.rs`)
- Chạy tự động khi Server boot, khi cuộn sang ngày mới `00:00`, và trước khi trả danh sách `GET /api/v1/calendar-schedules`.
- Tự động tìm các dòng `customer_calendar_schedules` có `linked_booking_id IS NULL`:
  - Nếu đã tồn tại dòng `bookings` khớp ngày, giờ bắt đầu, tên hành khách và tài xế -> tự gắn `linked_booking_id`.
  - Nếu là lịch do người dùng tạo (`id NOT LIKE 'CAL-SEED-%'`) từ ngày hôm nay trở đi mà chưa có `bookings` -> tự động gọi `upsert_operational_booking_for_calendar` để sinh chuyến vận hành bổ sung.

### C4. Đối soát & Chốt ca Quá hạn Cuối ngày (`routes/dispatch.rs`)
- **Xử lý từng chuyến (`POST /api/v1/bookings/{id}/resolve-status`):** Admin chọn `COMPLETE` (chốt `DONE` + ghi nhận Km GPS vào `daily_mileage_settlements`), `NO_SHOW_CANCEL` (hủy chuyến khách không đi), hoặc `EXTEND_DATE` (gia hạn `end_date` cho chuyến đi công tác qua đêm).
- **Đối soát hàng loạt cuối ngày (`POST /api/v1/bookings/reconcile-overdue`):** Quét toàn bộ chuyến có `end_date < ngày đối soát` mà chưa `DONE` (trừ chuyến `FIXED` có `Monthly-Off`). Ở chế độ `AUTO_SMART`: các chuyến đang `PICKUP`/`ONBOARD` được tự chốt `DONE` và tính Km vào `daily_mileage_settlements`; các chuyến vẫn `WAITING`/`NEED_SUB`/`PENDING_CORP` được tự đóng thành `CANCELLED`.

---

## 6. Chi Tiết Nhóm D — Cơ Chế Tự Động Seed Dữ Liệu Mẫu (`LIVE` Mode)

> [!IMPORTANT]
> Phần này giải thích chính xác **tại sao mỗi khi sang ngày mới (hoặc khi khởi động môi trường Demo/Staging) hệ thống tự xuất hiện một số chuyến có mã `BK-LIVE-YYYYMMDD-01..10` hoặc `CAL-SEED-*`** dù không có người dùng nào bấm tạo.

| Hàm Seed trong mã nguồn | File | Khi nào chạy? | Tạo ra dữ liệu gì? | Cơ chế bảo vệ không ghi đè lịch thật |
| :--- | :--- | :--- | :--- | :--- |
| `seed_demo_data_if_empty` | `api-server/src/seed.rs` | **Chỉ chạy 1 lần duy nhất** khi bảng `branches` có `0` dòng (DB mới khởi tạo). | Tạo chi nhánh `HN`/`HP`, tài khoản gốc, xe `V01..V05`, tài xế `D01..D05`, hợp đồng `C01..C04` và 7 chuyến mẫu gốc `BK-101..107`. | Không bao giờ chạy lại khi DB đã có dữ liệu. |
| `ensure_extended_test_dataset` | `api-server/src/seed_extended.rs` | Chạy mỗi lần Server khởi động (ngoài test schema). | Bổ sung quy mô 30 xe (`V06..V30`), 30 tài xế (`D06..D30`), hợp đồng `C05..C32`, dữ liệu lịch sử `BK-201..492`, `MT-03..30`, `LV-03..30`, `WU-01..15`. | Dùng `ON CONFLICT DO NOTHING` và tự sửa nếu có 2 hợp đồng `FIXED` trùng cặp `D01/V01`. |
| `ensure_live_today_operational_data` | `api-server/src/seed_extended.rs` | Chạy khi Server khởi động **VÀ** mỗi khi đồng hồ bước qua **`00:00` ngày mới** (`AppState::active_today_iso`) khi `NORI_DEMO_TODAY` để trống hoặc bằng `"LIVE"`. | 1) Tự chốt `DONE` các chuyến cũ trước hôm qua & hủy nháp `BK-LIVE-*` ngày cũ.<br>2) Tạo cho ngày hôm nay: `MT-LIVE-YYYYMMDD` (`V03`), `LV-LIVE-YYYYMMDD` (`D03`), `MO-LIVE-YYYYMMDD` (`V04/D04`).<br>3) Tạo tối đa **10 chuyến mẫu trong ngày `BK-LIVE-YYYYMMDD-01..10`**. | **Kiểm tra chống đè lịch thật trước khi chèn:** Với từng chuyến `BK-LIVE-*`, hệ thống query bảng `bookings` kiểm tra xem Tài xế, Xe, hoặc Hành khách đó đã có lịch thật đặt trước trong khung giờ đó chưa. Nếu đã có lịch thật -> **tự động bỏ qua không tạo chuyến `BK-LIVE-*` đó**. |
| `ensure_initial_weekly_calendar_seed` | `api-server/src/routes/calendar.rs` | Chỉ chạy khi bảng `customer_calendar_schedules` trống hoàn toàn (`COUNT(*) == 0`). | Tạo 6 lịch tuần mẫu `CAL-SEED-UC01-01..06` (Tanaka Kenji) và 3 lịch `CAL-SEED-UC02-01..03` (Nguyễn Hoàng Nam). | Khi bảng đã có ít nhất 1 lịch trình thì không bao giờ chạy lại. |
| `ensure_clean_operational_seed` | `api-server/src/seed_operational.rs` | Chạy một lần theo cờ mốc version trong `system_configs` (giữ nguyên toàn bộ Master Tài khoản, Khách hàng, Tài xế, Xe). | Dọn dữ liệu giao dịch thử nghiệm rời rạc và khởi tạo bộ dữ liệu nghiệp vụ chuẩn khép kín: Hợp đồng `C01..C07` & `C-M30-25` (Yomiuri), các chuyến đã hoàn thành có đủ ODO thực tế + *Phiếu Báo cáo Ngày 16 mục* + giao dịch VETC, tình huống đổi xe BU 1 ngày, và các chuyến đang điều phối. | Khóa idempotent trong `system_configs` để không bao giờ xóa/reset lại dữ liệu người dùng tạo sau đó. |
| `ensure_operational_checkins_and_morning_alerts` | `api-server/src/routes/operations.rs` | Khi truy cập màn Check-in / Cảnh báo sáng hoặc sau quét `00:00` (chỉ sau `06:00` sáng nếu ngày hôm đó có `0` lượt check-in). | Tạo check-in mẫu `CHK-YYYYMMDD-SEEDxx` cho 50% tài xế chẵn để demo giao diện so sánh Đã check-in vs Chưa check-in, và đảm bảo đã có mốc quét `00:00`. | Chỉ tạo check-in mẫu nếu `COUNT(driver_checkins WHERE checkin_date = today) == 0`. |

> [!TIP]
> **Lưu ý khi Go-Live Production thuần 100% (không dùng dữ liệu mẫu hàng ngày):** Khi bàn giao vận hành thật cho khách hàng và không muốn hệ thống tự sinh 10 chuyến mẫu `BK-LIVE-*` hay `CHK-*-SEED*` vào đầu ngày mới, chỉ cần tắt lời gọi `ensure_live_today_operational_data` trong `state.rs` / `lib.rs` (hoặc đặt cờ cấu hình tắt Live Demo Seed).

---

## 7. Cơ Chế Đồng Bộ 2 Chiều & Bản Đồ Hiển Thị Trên 3 Ứng Dụng

### Sơ đồ Đồng bộ 2 Chiều (`customer_calendar_schedules` ↔ `bookings`)

```mermaid
sequenceDiagram
    participant CUS as 📱 App Khách hàng (SCR_CUS_006)
    participant API as 🦀 Rust API (schedule_mutation_lock)
    participant DB as 🗄️ PostgreSQL (calendar <-> bookings)
    participant DRV as 🚘 App Lái xe (Hôm nay / Lịch KH)
    participant ADM as 🖥️ Web Admin (/dispatch)

    Note over CUS,ADM: 1. Đồng bộ XUÔI (Khách tạo / sửa / xóa trên App Khách hàng)
    CUS->>API: POST / PUT / DELETE /api/v1/calendar-schedules
    API->>DB: Kiểm tra 4 tầng chống trùng lịch (Hành khách + Tài xế + Xe)
    API->>DB: Lưu customer_calendar_schedules + Upsert/Cancel bookings (linked_booking_id)
    API-->>DRV: WebSocket + Push Notification -> Hiện ngay ở Tab "Hôm nay" & "Lịch KH"
    API-->>ADM: WebSocket + Web Notification -> Hiện ngay ở Lưới điều phối & Lịch KH

    Note over CUS,ADM: 2. Đồng bộ NGƯỢC (Admin sửa giờ / lộ trình / gán tài xế / hủy trên Web Admin)
    ADM->>API: PUT / DELETE / POST batch-cancel /api/v1/bookings
    API->>DB: Cập nhật bảng bookings
    API->>DB: Tự động UPDATE customer_calendar_schedules WHERE linked_booking_id = booking.id
    API-->>CUS: WebSocket + Push Notification -> Cập nhật trạng thái & giờ mới trên Lịch trình KH
    API-->>DRV: WebSocket + Push Notification -> Cập nhật ca chạy của Tài xế
```

### Bảng Đối Chiếu Vị Trí Hiển Thị Giữa 3 Ứng Dụng

| Nền tảng | Màn hình / Tab | Nguồn dữ liệu đọc từ API | Điều kiện lọc hiển thị chính xác |
| :--- | :--- | :--- | :--- |
| **📱 App Khách hàng** | **Tab 1: Hôm nay** (`scr_cus_005_home.dart`) | `bookings` (`/customer/home` & `/state`) | Chỉ lấy các chuyến thuộc **đúng cá nhân tài khoản đang đăng nhập** trong ngày `today` (`start_date <= today <= end_date`, khác `CANCELLED`/`REJECTED`). Tự động ưu tiên mở thẻ chuyến đang thực thi (`ONBOARD` -> `PICKUP` -> chuyến sắp chạy gần nhất); danh sách **"Các chuyến tiếp theo trong ngày"** bên dưới chỉ hiển thị các chuyến đang điều phối (`trip_step != 'DONE'`), ẩn các chuyến cũ đã hoàn thành. |
| **📱 App Khách hàng** | **Tab 2: Lịch trình** (`scr_cus_006_booking.dart`) | `customer_calendar_schedules` + `driver_busy_slots` (`/calendar-schedules`) | Mặc định mở chế độ **Ngày hiện tại (`Day view`)**. Chỉ hiển thị lịch cá nhân của chính tài khoản đang đăng nhập (màu Xanh cá nhân, không bao giờ tô Đỏ nhầm chuyến của mình) kèm badge trạng thái vận hành thực tế và các khung giờ Đỏ khi tài xế bận chạy cho người khác. |
| **🚘 App Lái xe** | **Tab 1: Hôm nay** (`scr_drv_004_home.dart`) | `bookings` | Mọi chuyến có `driver_id = tài xế đang đăng nhập`, `start_date <= today <= end_date`, `status IN ('CONFIRMED', 'SUB_ASSIGNED')`, không bị `is_monthly_off` và `trip_step != 'DONE'`. |
| **🚘 App Lái xe** | **Tab 2: Sắp tới** (`scr_drv_004_home.dart`) | `bookings` | Các chuyến đã phân công cho tài xế có `start_date > today`. |
| **🚘 App Lái xe** | **Tab 3 (trong trang chủ): 📅 Lịch KH** | `customer_calendar_schedules` (`/calendar-schedules`) | Toàn bộ kế hoạch tuần của khách hàng gán cho tài xế đó, kèm huy hiệu **`✅ Đã vào Tab Hôm nay · #BK-... ↗`** (chạm vào nhảy thẳng sang Tab Hôm nay). |
| **🚘 App Lái xe** | **Tab 4: Lịch sử** | `bookings` | Các chuyến của tài xế đã hoàn thành (`trip_step = 'DONE'`). |
| **🖥️ Web Admin** | **`/dispatch` — Theo chuyến (`trip`)** | `bookings` (`/bookings`) | Danh sách toàn bộ chuyến điều phối theo bộ lọc ngày, chi nhánh, trạng thái, từ khóa (hỗ trợ chọn nhiều để hủy hàng loạt). |
| **🖥️ Web Admin** | **`/dispatch` — Lưới 30 ngày (`matrix_30d`)** | `bookings` + `leaves` + `maintenance` + `monthly_off` + `checkins` | Ma trận 30 ngày với **4 góc nhìn tối ưu tốc độ** (`mat_veh`, `mat_drv`, `mat_cus`, `mat_acc`), các cột ngày có **độ rộng bằng nhau** & căn đỉnh **`top`**, hiển thị đủ **giờ dự kiến + tài khoản khách hàng**; chuyến đúng cặp cố định tô **Xanh mint**, chuyến đổi xe/tài xế BU tô **Vàng nhạt (`#FEF9C3`)**, tô màu Chủ nhật & Lễ VN, bấm sửa chuỗi lịch `SINGLE / RANGE / FOLLOWING` kiểu Google Calendar và xóa trực tiếp ô điều phối có `confirmNori`. |
| **🖥️ Web Admin** | **`/dispatch` — Xe & Lái xe trống (`avail_pool`)** | `/dispatch/available-vehicles` & `available-vehicles-matrix` / `available-drivers-matrix` | Gồm 2 tùy chọn tách biệt (**Xe trống** hoặc **Tài xế trống**) ở 2 chế độ xem (*Theo khung giờ hôm nay* hoặc *Lưới 30 ngày*), bao gồm cả xe rảnh tự nhiên (`IDLE_POOL`) và xe hợp đồng tháng báo nghỉ (`MONTHLY_OFF_POOL`). |
| **🖥️ Web Admin** | **`/dispatch` — Đơn nháp (`draft`)** | `bookings` | Các đơn có `status IN ('DRAFT', 'PENDING_CORP')` đang chờ Admin gán Xe + Tài xế. |
| **🖥️ Web Admin** | **`/dispatch` — Check-in & Lịch KH (`checkins_plans`)** | `/check-ins` + `/calendar-schedules` | Bảng điểm danh check-in sáng của đội tài xế + Danh sách lịch trình khách hàng tạo từ App (bấm vào mở Form sửa booking liên kết). |

---

## 8. Kiến Trúc 4 Tầng Validate Chống Trùng Lịch & Quy Tắc Mã / Trạng Thái

### 8.1. Bốn Tầng Bảo Vệ Chống Đặt Lịch Trùng Lặp

1. **Tầng 1 — Cảnh báo & Khóa trực tiếp trên App Khách hàng (`customer-app`):**
   - API `GET /api/v1/calendar-schedules` trả kèm mảng `driver_busy_slots` (toàn bộ các ca chạy `bookings` và lịch `customer_calendar_schedules` đã có của tài xế mặc định trong khoảng ngày đang xem, ẩn thông tin nhạy cảm của khách khác).
   - Trên Timeline Ngày, các khung giờ tài xế đã bận với khách khác được tô khối cảnh báo rõ ràng.
   - Trong Popup Thêm/Sửa lịch, hàm `store.previewCalendarConflict(...)` kiểm tra tức thì mỗi khi đổi thứ/ngày/giờ: nếu trùng lịch bản thân khách hoặc trùng ca bận của tài xế -> hiện hộp cảnh báo đỏ chi tiết và **khóa nút Lưu** trước khi gửi request.
2. **Tầng 2 — Khóa Select Tài nguyên & Cảnh báo trên Web Admin (`web-admin`):**
   - Composable `useDispatchBookingSelects.ts` kiểm tra theo thời gian thực dựa trên khách hàng đang chọn (`customerProfileId`, `contractId`): tự động `disabled` các xe đang bảo dưỡng, xe hết hạn đăng kiểm, tài xế đang nghỉ phép, xe/tài xế đã kẹt chuyến (cộng thời gian đệm quay đầu `turnaround_buffer_minutes`), và xe/tài xế đang thuộc độc quyền Hợp đồng `FIXED` của khách hàng khác.
   - Nếu hành khách đã có chuyến khác trùng giờ (`passengerConflictMsg`) -> hiện cảnh báo đỏ và **khóa nút Lưu điều phối**.
3. **Tầng 3 — Khóa Tuần Tự Nguyên Tử tại Rust API (`AppState::schedule_mutation_lock`):**
   - Mọi API tạo/sửa/duyệt/sao chép/đổi xe lịch trình (`create_calendar_schedule`, `update_calendar_schedule`, `copy_previous_week_schedules`, `delete_calendar_schedule`, `create_booking`, `customer_request_booking`, `update_booking`, `cancel_booking`, `batch_cancel_bookings`, `driver_swap_today_vehicle`) đều đi qua `let _mutation_guard = state.schedule_mutation_lock.lock().await;`.
   - Ngăn chặn tuyệt đối lỗi Race Condition khi người dùng bấm đúp 2 lần cực nhanh hoặc 2 điều phối viên cùng xếp chung 1 tài xế ở cùng một mili-giây (request đến sau nhận mã `409 Conflict`).
4. **Tầng 4 — Kiểm tra Toàn diện Đa bảng trong `domain/validation.rs` (`check_booking_conflicts` & `detect_passenger_conflict`):**
   - **Bước 1 (Hạn đăng kiểm):** Chặn `409` nếu `vehicles.inspection_expiry_date < end_date`.
   - **Bước 2 (Bảo dưỡng xe):** Chặn `409` nếu trùng `vehicle_maintenance_periods`.
   - **Bước 3 (Nghỉ phép tài xế):** Chặn `409` nếu trùng `driver_leave_periods` (xét chi tiết theo khung giờ ca `ALL` / `AM` / `PM`).
   - **Bước 4a (Trùng chuyến `bookings` của Xe / Tài xế):** Chặn `409` nếu giao thoa ngày & khung giờ `[start_time, end_time + turnaround_buffer_minutes]` với chuyến khác đang hiệu lực (bỏ qua các chuyến `FIXED` đã có báo nghỉ `Monthly-Off` ngày đó).
   - **Bước 4b (Trùng `customer_calendar_schedules` của Xe / Tài xế):** Chặn `409` nếu trùng lịch KH đang `PLANNED` chưa liên kết sang booking đang xét.
   - **Bước 4c (Bảo vệ độc quyền Hợp đồng `FIXED`):** Chặn `409` nếu gán Xe hoặc Tài xế đang đứng cặp trong Hợp đồng `FIXED` hiệu lực của một khách hàng khác vào ngày làm việc của hợp đồng đó (trừ khi ngày đó hợp đồng `FIXED` đã báo nghỉ `Monthly-Off`).
   - **Bước 5 (Chống phân thân Hành khách & Khử trùng 2 chiều Admin ⇄ Khách tự đặt):**
     - Mọi chuyến Admin tạo trên `/dispatch` hoặc sinh từ Hợp đồng `FIXED` đều tự động suy diễn `requester_account_id` chuẩn xác (`resolve_booking_requester_account_id` theo SĐT hành khách -> họ tên -> tài khoản đại diện của hồ sơ khách hàng).
     - Khi Admin điều phối từ một mục Lịch KH chưa gắn booking, tham số `source_calendar_id` tự động nối `customer_calendar_schedules.linked_booking_id = booking.id` thay vì tạo lịch thứ 2.
     - Hàm `detect_passenger_conflict` kiểm tra chéo đồng thời cả bảng `bookings` lẫn `customer_calendar_schedules` (loại trừ đúng cặp `linked_booking_id` 1:1 của nhau) và trả lỗi `409 Conflict` ngay lập tức nếu Admin tạo đè lên giờ Khách đã tự đặt hoặc Khách tự đặt đè lên giờ Admin đã điều phối.

### 8.2. Quy Tắc Sinh Mã Chuyến & Vòng Đời Trạng Thái

- **Quy tắc mã `booking_no` (`next_booking_no` trong `dispatch.rs`):**
  - **`CT-YYMM-XXXX`** (ví dụ `CT-2612-0015`): Sinh cho các chuyến **có gắn Hợp đồng** (`contract_id IS NOT NULL`), bao gồm chuyến sinh tự động từ Hợp đồng `FIXED` hoặc chuyến đặt theo Hợp đồng `FIXED`/`SHARED`.
  - **`BK-YYMM-XXXX`** (ví dụ `BK-2612-0108`): Sinh cho các chuyến **đặt lẻ / vãng lai** không gắn mã hợp đồng (`contract_id IS NULL`).
  - **`BK-LIVE-YYYYMMDD-XX`**: Mã nhận diện riêng cho các chuyến mẫu tự động sinh đầu ngày ở chế độ Demo `LIVE`.

- **Hai trục trạng thái độc lập của một chuyến đi (`bookings`):**
  1. **Trạng thái Điều phối (`status` + `color_state`):**
     - `PENDING_CORP` (`YELLOW`): Nhân viên DN gửi yêu cầu, đang chờ Quản lý `R03` phê duyệt.
     - `DRAFT` (`YELLOW`): Đơn nháp / Yêu cầu chưa gán Xe & Tài xế, đang chờ Admin điều phối.
     - `CONFIRMED` (`GREEN`): Đã chốt Xe & Tài xế chính thức, sẵn sàng phục vụ.
     - `NEED_SUB` (`YELLOW`): Xe hỏng/bảo dưỡng, tài xế xin nghỉ phép, hoặc sáng gọi tài xế không nghe máy -> Cần Admin gán xe BU thay thế.
     - `SUB_ASSIGNED` (`YELLOW`): Đã bố trí xong Xe / Tài xế BU thay thế, sẵn sàng phục vụ.
     - `REJECTED` / `CANCELLED`: Đã từ chối hoặc đã hủy (giải phóng hoàn toàn khung giờ cho Xe, Tài xế và Hành khách).
  2. **Bước Tiến trình Lái xe Ngoài thực địa (`trip_step` — áp dụng khi `status` là `CONFIRMED` hoặc `SUB_ASSIGNED`):**
     - `WAITING` (Chờ xuất phát) -> `PICKUP` (Đang di chuyển tới đón khách) -> `ONBOARD` (Khách đã lên xe, đang thực hiện lộ trình) -> `DONE` (Đã trả khách & chốt Km vào `daily_mileage_settlements`).
