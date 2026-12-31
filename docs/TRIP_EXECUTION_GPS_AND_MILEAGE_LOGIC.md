# Tài Liệu Nghiệp Vụ Thực Thi Chuyến Đi, Bản Đồ Đường Bộ Ô Tô, Gọi Khẩn Cấp SOS & Đối Soát Km Phụ Thu

> **Phạm vi tài liệu:** Đặc tả toàn bộ quy trình vận hành thực tế ngoài hiện trường từ lúc Tài xế bắt đầu xuất phát đón khách đến khi kết thúc chuyến và chốt phụ thu vượt Km trên Web Admin, bao gồm: quy trình 3 bước 1 chiều, bản đồ dẫn đường đường bộ dành cho ô tô, cảnh báo GPS khi xe sắp tới điểm đón, liên lạc trực tiếp & nút SOS khẩn cấp, chế độ giao diện Người cao tuổi, và công thức đối soát Km.

---

## 1. Tiến Trình 3 Bước 1 Chiều Ngoài Thực Địa (`SCR_DRV_004`)

- **Vị trí mã nguồn:**
  - Driver App: `driver-app/lib/screens/scr_drv_004_home.dart` & `scr_drv_004_home_widgets.dart`
  - Customer App: `customer-app/lib/screens/scr_cus_005_home.dart`
  - Backend: `POST /api/v1/bookings/{id}/step` (`api-server/crates/nori-routes-dispatch/src/dispatch/mobile_driver.rs`)

```mermaid
stateDiagram-v2
    [*] --> WAITING: "Chưa đón (WAITING — Mọi chuyến chưa xuất phát)"
    WAITING --> PICKUP: "Nút 1: Đang đi đón (Bật chia sẻ GPS & báo Khách)"
    PICKUP --> ONBOARD: "Nút 2: Khách trên xe (Nhập ODO đầu + Lưu actual_pickup_time)"
    ONBOARD --> DONE: "Nút 3: Hoàn thành (Nhập ODO cuối + actual_dropoff_time -> Đồng bộ Báo cáo Ngày & Km)"
    DONE --> [*]
```

### Quy tắc kiểm soát chặt, Thanh 3 Nút Chuyển Bước Gọn Mắt, Nhập ODO & Lưu Giờ Đón/Trả Thực tế
1. **Chuỗi 4 trạng thái chuẩn xác `Chưa đón → Đang đi đón → Khách trên xe → Hoàn thành` & Thanh 3 nút bấm dịu mắt:**
   - Loại bỏ hoàn toàn nhãn *"Nghỉ chờ"* gây nhầm lẫn khi tài xế có nhiều chuyến nối tiếp trong ngày: mọi chuyến chưa bắt đầu đi đón (kể cả chuyến vừa nối sau chuyến trước hay các chuyến kế tiếp) đều hiển thị thống nhất là **`Chưa đón`** (`WAITING`), chỉ chuyển sang **`Đang đi đón`** (`PICKUP`) khi tài xế thực sự bấm xuất phát đi đón chuyến đó.
   - Thanh thao tác chính trên thẻ ca chạy sử dụng **3 nút bấm tiến trực quan, màu sắc dịu mắt** (**`1. Đang đi đón`** → **`2. Khách trên xe`** → **`3. Hoàn thành`**, kèm nút nhỏ đặt lại về `Chưa đón` ở thanh phía trên khi bấm nhầm bước đầu); đồng thời đã lược bỏ chip trạng thái chuyến trùng lặp trên thanh hồ sơ tài xế đầu trang để giao diện thoáng gọn.
   - Sau khi đã hoàn thành chốt ODO (`DONE`), mọi điều chỉnh sai số nếu có do mất sóng GPS do Admin thực hiện có ghi lý do kiểm toán trên màn Đối soát Km (`/mileage`).
2. **Chỉ tài xế được phân công mới được bấm:** Backend kiểm tra `bookings.driver_id == auth.driver_id` (hoặc Admin `R01`), từ chối `403` nếu tài xế khác can thiệp.
3. **Nhập Công-tơ-mét (ODO) & Đóng dấu Giờ Thực tế Đón / Trả khách (`ONBOARD` & `DONE`):**
   - Khi chuyển sang **`PICKUP` (1. Đang đón)**: Bắn thông báo đa ngôn ngữ `DRIVER_APPROACHING` (*"📍 Tài xế đang tới điểm đón"*) kèm biển số xe & SĐT tài xế lên App Khách hàng.
   - Khi chuyển sang **`ONBOARD` (2. Khách trên xe)**: App Tài xế bật hộp thoại nhập nhanh **`ODO Lúc đón khách (KM đầu)`** (tự gợi ý từ ODO hiện tại của xe / ODO cuối chuyến trước), lưu **`odo_start_km`** và đóng dấu **`Giờ đón thực tế (`actual_pickup_time`)`** vào `bookings` đồng thời đồng bộ thẳng vào chặng tương ứng của *Phiếu Báo cáo Công việc Hàng ngày*; bắn thông báo `PASSENGER_ONBOARD` lên App Khách hàng.
   - Khi chuyển sang **`DONE` (3. Hoàn thành)**: App Tài xế bật hộp thoại nhập **`ODO Lúc trả khách (KM cuối)`**, lưu **`odo_end_km`** và đóng dấu **`Giờ kết thúc thực tế (`actual_dropoff_time`)`**. Hệ thống tính chính xác quãng đường chuyến đi theo hiệu số `max(0, odo_end_km - odo_start_km)` (chỉ fallback sang `gps_service_km` nếu chưa có ODO), cập nhật `daily_mileage_settlements` + *Phiếu Báo cáo Ngày*, và bắn thông báo `TRIP_COMPLETED` cho Khách hàng.
   - **Hiển thị Giờ Dự kiến & Giờ Thực tế (Không tính Overtime lẻ trên từng chuyến App):** Cả App Khách hàng và App Lái xe đều hiển thị song song giờ kế hoạch (`start_time – end_time`) và mốc giờ thực tế (`Thực tế: HH:MM -> HH:MM`) kèm ODO (`KM đầu -> KM cuối`). Hệ thống không gắn nhãn tính Overtime lẻ trên từng chuyến ngắn ở App mà lưu mốc giờ thực tế để tính Overtime chuẩn theo khung giờ làm việc trên Hợp đồng tại màn `/billing-reports`.
4. **Thanh Cuộn Ngang Chuyển Nhanh Nhiều Chuyến Trong Ngày (`driver_today_multi_trip_strip.dart`):**
   - Khi một tài xế phục vụ nhiều chuyến trong cùng một ngày (`2, 3, 4+` chuyến), đầu Tab 1 App Tài xế hiển thị thanh thẻ chuyển nhanh kèm tổng tiến độ (`✓ 2/4 · 46km`).
   - Nếu số chuyến trong ngày **lớn hơn 3 (`> 3 chuyến`)**, thanh tự động kích hoạt **chế độ vuốt cuộn ngang mượt mà kèm cặp nút điều hướng `<` `>`** và tự động cuộn tới chuyến đang thực thi.

---

## 2. Chỉ Thị Thanh Toán (`INVOICE` vs `CASH`) & Đón Tiễn Sân Bay

- **Thanh toán (`payment_method` — `BR-TRIP-01`):**
  - **`INVOICE` (Công nợ hợp đồng):** Mặc định cho khách thuê tháng `FIXED` / `SHARED`. Trên App Tài xế hiển thị rõ nhãn **Công nợ — Không thu tiền mặt khách**.
  - **`CASH` (Thu tiền mặt tại xe):** Áp dụng cho khách lẻ/vãng lai có yêu cầu thu hộ. Khi chọn `CASH`, hệ thống bắt buộc `cash_amount_vnd > 0` và hiển thị nổi bật số tiền VNĐ cần thu trên thẻ ca chạy của Tài xế trước khi bấm hoàn thành.
- **Thông tin Chuyến bay (`flight_info`):** Lưu mã hiệu chuyến bay, giờ hạ cánh dự kiến (ETA) và nội dung bảng tên đón khách tại sảnh sân bay Nội Bài / Cát Bi để tài xế theo dõi ngay trên thẻ chuyến đi.

---

## 3. Bản Đồ Đường Bộ Ô Tô (OSRM / Valhalla) & Cảnh Báo GPS Tiếp Cận

- **Vị trí mã nguồn:**
  - Web Admin Map Picker & Preview: `web-admin/src/components/dispatch/` (đã tách các component bản đồ gọn dưới 1000 dòng)
  - Mobile Live Map: `customer-app/lib/widgets/` & `driver-app/lib/widgets/`
  - Backend Telemetry: `POST /api/v1/vehicles/{id}/gps` (`api-server/src/routes/dispatch.rs`)

### Các cơ chế bản đồ & định vị đã tối ưu
1. **Dẫn đường Đường bộ Ô tô thực tế (thay vì nối đường thẳng chim bay):**
   - Toàn bộ bản đồ trên Web Admin, App Khách hàng và App Lái xe sử dụng dịch vụ định tuyến đường bộ dành cho ô tô (**OSRM / Valhalla Driving Polyline**), hỗ trợ đầy đủ **Điểm đón -> Nhiều điểm dừng trung gian (Waypoints) -> Điểm trả**.
2. **Đồng bộ tuyệt đối giữa Lựa chọn Tuyến đi và Hình vẽ Bản đồ:**
   - Khi hệ thống gợi ý **2 phương án lộ trình** (ví dụ: *⚡ Tối ưu · Cao tốc Vành đai 3* vs *🔀 Tuyến 2 · Nội đô*), người dùng bấm chọn thẻ phương án nào thì đường vẽ polyline trên bản đồ, nhãn chú thích nổi trên tuyến, số **Km** và **số phút chạy xe dự kiến** đều cập nhật đồng bộ 100% theo đúng phương án đang chọn.
3. **Hệ thống Marker / Badge thu gọn thông minh:**
   - Biểu tượng xe trên bản đồ hiển thị hình **ô tô nhỏ gọn**, các ghim Điểm đón / Điểm dừng / Điểm đến được thu nhỏ để không che khuất đường đi; chạm hoặc di chuột (hover) vào ghim mới bung hộp thông tin chi tiết.
4. **Cảnh báo Tự động khi Xe cách Điểm đón `<= 1.6 km` (`check_and_notify_gps_proximity`):**
   - Mỗi khi App Tài xế gửi tọa độ GPS trực tiếp lên `POST /api/v1/vehicles/{id}/gps`, Backend tự động đo khoảng cách tới điểm đón của chuyến đang `WAITING` hoặc `PICKUP` trong ngày.
   - Ngay khi khoảng cách thu hẹp xuống **`<= 1.6 km`**, hệ thống tự động bắn thông báo định danh duy nhất (`AN-GPS-NEAR-CUS-<booking_id>` & `AN-GPS-NEAR-DRV-<booking_id>`, chỉ báo 1 lần không spam):
     - Báo cho **Khách hàng**: *"📍 Xe sắp tới điểm đón (~X phút) — chuẩn bị ra sảnh"*.
     - Báo cho **Tài xế**: *"📍 Sắp đến điểm đón khách (còn X km) — chuẩn bị dừng đón an toàn"*.

---

## 4. Liên Lạc Điện Thoại Trực Tiếp, Nút Khẩn Cấp SOS & Giao Diện Người Cao Tuổi

1. **Gọi điện thoại trực tiếp qua trình gọi Native của iOS & Android (`tel:` URI):**
   - **Trên App Khách hàng:** Hiển thị số điện thoại và nút **Gọi tài xế** ngay trên thẻ chuyến đi hôm nay (không hiển thị nút tự gọi cho chính khách hàng).
   - **Trên App Lái xe:** Ngay bên dưới tên & bộ phận của khách hàng hiển thị rõ **Số điện thoại khách hàng + nút Gọi khách hàng** để tài xế liên hệ ngay khi xe đã đỗ tại điểm đón mà chưa thấy khách ra.
2. **Nút Gọi Khẩn Cấp SOS tới Tổ Điều Phối (Hiển thị toàn cục):**
   - Một nút nổi **SOS nhỏ gọn** hiển thị xuyên suốt ở tất cả các màn hình trên cả **App Khách hàng** lẫn **App Lái xe**, cho phép bấm gọi thẳng về đường dây nóng trực ban 24/7 của Tổ Điều Phối NORI khi có sự cố giao thông hoặc khẩn cấp.
3. **Tùy chỉnh 3 Mức Cỡ Chữ & Giao diện Người cao tuổi (`uiScaleLevel 0 / 1 / 2` & `senior_ui_mode`):**
   - Có thể chọn trực tiếp ngay trong màn **Cài đặt** của App Khách hàng (`SCR_CUS_010`), App Lái xe (`SCR_DRV_007`) và Web Admin (`/settings`), đồng bộ lưu lên tài khoản qua `PATCH /api/v1/auth/settings`.
   - Hỗ trợ **3 mức tỷ lệ hiển thị linh hoạt**: **Mức 0 (Tiêu chuẩn)** · **Mức 1 (Chữ to / Senior)** · **Mức 2 (Cực lớn / Extra-Large)** — tự động phóng tỷ lệ cỡ chữ, tăng độ thoáng ô nhập liệu, chiều cao thanh Menu điều hướng dưới đáy và vùng chạm nút bấm giúp tài xế hoặc khách hàng lớn tuổi thao tác dễ dàng, không lệch vỡ bố cục.

---

## 5. Nghiệp Vụ Phiếu Báo Cáo Ngày (`SCR_DRV_005`), Đo Km `Σ(KM cuối − KM đầu)` & Đối Soát Phụ Thu (`/mileage`)

- **Vị trí mã nguồn:**
  - Web Admin: `web-admin/src/pages/mileage.vue` (`SCR_WEB_017`), `pages/billing-reports.vue`
  - Driver App (`SCR_DRV_005`): `driver-app/lib/screens/scr_drv_005_mileage.dart`, `widgets/daily_working_report_sheet.dart`, `widgets/daily_report_spacious_widgets.dart`, `widgets/daily_report_paper_scanner_banner.dart`, `widgets/daily_report_voice_assistant.dart`
  - Customer App (View-Only): `customer-app/lib/screens/scr_cus_007_history.dart` (`SCR_CUS_007`)
  - Backend: `api-server/src/routes/mileage.rs`, `routes/billing_reports.rs`, `routes/daily_report_ocr.rs` & `upsert_mileage_settlement_for_booking` (`dispatch.rs`)

### 5.0. Thiết kế Tinh gọn trên Tab 2 App Tài xế (`SCR_DRV_005`) & Gói Nâng cấp AI trong Popup `[📷🎤 Hỗ trợ]`
- **Bố cục Tab 2 (`Chuyến & Km`) tối giản tối đa:** Đã ẩn bản đồ lộ trình trên Tab 2, đồng thời lược bỏ 2 nút *"Chụp phiếu giấy / Chọn ảnh tự điền"* trùng lặp bên ngoài, lược bỏ dải 4 hộp lịch sử ngày ngang và lược bỏ khung danh sách *"Chi tiết chuyến trong ngày"* dài dòng (khi cần xem lịch sử các ngày trước chỉ cần bấm nút **`📅 Lịch tháng`**). Nhờ vậy Tab 2 tập trung sạch gọn vào nút mở **📝 Phiếu Báo cáo Công việc Hàng ngày** ở trên cùng và thẻ **Tổng chiều dài chuyến hôm nay (`Σ KM cuối − KM đầu`)**.
- **Mặc định Nhập tay Ô rộng `>= 52px` + Nút gọn `[📷🎤 Hỗ trợ]` tích hợp Gói Nâng cấp AI OCR & Giọng nói:**
  - Khi mở *Phiếu Báo cáo Công việc Hàng ngày*, màn hình hiển thị thẳng các ô nhập tay kích thước lớn (`cao >= 52px`, ô Ghi chú `68px`, ô `Từ`/`Đến` rộng `100%`, lưới `2×2` cho `Giờ đi/đến` & `KM đầu/cuối`, phí `Đỗ xe/Cầu phà`, `ACV`, `VETC` gắn riêng theo từng chặng).
  - Bấm nút gọn **`[📷🎤 Hỗ trợ]`** trên thanh tiêu đề sẽ mở **Popup Hỗ trợ Nhập nhanh** với gói nâng cấp độ chính xác cao cho cả 2 kênh:
    1. **📷 Quét Ảnh Phiếu Giấy (`POST /api/v1/driver/daily-working-report/ocr-scan` · `daily_report_ocr.rs`):** Tiền xử lý xoay/tăng tương phản ảnh đa tầng + AI Vision (`Gemini 2.5 Flash` / `OpenAI GPT-4o-mini`) + bộ dựng lưới Table OCR giúp đọc chính xác bảng chặng viết tay, giờ đi/đến, chỉ số KM đầu/cuối và phí cầu phà.
    2. **🎤 Đọc Giọng Nói Tiếng Việt Thông Minh (`POST /api/v1/driver/daily-working-report/voice-transcribe` · `daily_report_voice.rs`):** Kết hợp thu âm đa nền tảng + AI NLU bóc tách cấu trúc tiếng Việt tự nhiên (kèm bộ phân tích ngữ nghĩa offline dự phòng cho cả câu chặng đường `"Từ Đào Tấn đến KCN Thăng Long, 7 giờ 30 đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 30 nghìn"` hoặc từng ô `🎤` lẻ).

### 5.1. Nguyên tắc ghi nhận Km theo Tổng Hiệu ODO `Σ (KM cuối − KM đầu)` và Công thức Phụ thu (`BR-KM-01`)
- **Chỉ tính Km phục vụ có khách theo từng chuyến/chặng (`Σ (KM cuối − KM đầu)`):**
  - Quãng đường chỉ được đo từ thời điểm khách lên xe (**`ONBOARD` — `odo_start_km`**) đến khi trả khách (**`DONE` — `odo_end_km`**).
  - Khi tài xế chạy nhiều chuyến trong ngày, tổng chiều dài quãng đường phục vụ trong ngày trên cả App Tài xế, App Khách hàng và Báo cáo Admin luôn bằng **tổng hiệu số ODO của từng chuyến/chặng đã phục vụ**:
    $$\text{Tổng Km phục vụ ngày} = \sum_{i=1}^{n} \max\left(0,\ \text{ODO\_Cuối}_i - \text{ODO\_Đầu}_i\right)$$
  - *Nguyên tắc chống sai lệch:* Tuyệt đối **không** lấy `max(ODO_Cuối ngày) − min(ODO_Đầu ngày)` (vì sẽ cộng nhầm quãng đường xe chạy rỗng `deadhead` giữa các chuyến), và **không** cộng thêm Km dự kiến của các chuyến chưa đón khách (`WAITING` / `PICKUP`). Với chuyến chốt tự động chưa nhập ODO tay mới dùng `gps_service_km` làm giá trị dự phòng.
- **Tổng hợp theo Ngày – Xe – Hợp đồng (`daily_mileage_settlements`):**
  - Nếu trong 1 ngày cùng 1 xe chạy nhiều chuyến nối tiếp (`+`) cho cùng hợp đồng/khách hàng, hệ thống cộng dồn tổng Km phục vụ thực tế của các chuyến đã `DONE` trong ngày đó.
  - Số Km hiệu lực tính phí:
    $$\text{effective\_km} = \begin{cases} \text{adjusted\_km} & \text{nếu Admin có điều chỉnh tay} \\ \text{gps\_km} & \text{mặc định từ GPS} \end{cases}$$
  - Số Km vượt định mức và Phí phụ thu vượt Km (VNĐ):
    $$\text{excess\_km} = \max\left(0,\ \text{effective\_km} - \text{daily\_limit\_km}\right)$$
    $$\text{excess\_fee\_vnd} = \text{round}\left(\text{excess\_km} \times \text{over\_rate\_vnd}\right)$$
  - Hỗ trợ cả cấu hình đối soát hạn mức gộp tháng (`km_calc_mode = 'MONTHLY_POOL'`) trên hợp đồng.

### 5.2. Quy trình Kiểm toán, Điều chỉnh sai số GPS & Khóa sổ
1. **Tự động tạo phiếu đối soát:** Ngay khi chuyến đi chuyển sang `DONE` (do Tài xế bấm hoàn thành hoặc do Admin chốt ca cuối ngày), bản ghi `daily_mileage_settlements` tự động được tạo/cập nhật ở trạng thái chờ chốt (`is_settled = false`).
2. **Điều chỉnh Km khi mất sóng GPS qua hầm/cao tốc (`PATCH /api/v1/mileage/settlements/{id}/adjust`):**
   - Chỉ Admin (`R01`) được phép nhập `adjusted_km` và **bắt buộc phải nhập lý do `adjust_reason`**.
   - Hệ thống tự tính lại `excess_km` và `excess_fee_vnd`, đồng thời giữ nguyên cột `gps_km` gốc bên cạnh `adjusted_km` để minh bạch với khách hàng.
3. **Khóa chốt kỳ đối soát (`POST /api/v1/mileage/settlements/{id}/settle`):**
   - Sau khi kiểm tra xong, Admin bấm **Chốt đối soát** -> `is_settled = 1`, ghi dấu thời gian `settled_at`.
   - Bản ghi đã chốt bị **khóa cứng vĩnh viễn** (mọi lệnh gọi sửa `adjust` sau khi chốt đều bị chặn `409 Conflict`).
4. **Phân quyền xem & Xuất báo cáo kế toán:**
   - Tài xế (`R02`) mở App chỉ thấy các bản ghi của chính `driver_id` mình; Khách hàng (`R03`/`R04`/`R05`) chỉ thấy bản ghi thuộc `customer_profile_id` công ty mình.
   - Admin xuất bảng kê kế toán ra tệp Excel/CSV chuẩn UTF-8 qua `GET /api/v1/mileage/export.csv` (lọc theo tháng `YYYY-MM`, chi nhánh, trạng thái vượt định mức / đã chốt).
