# Tài Liệu Nghiệp Vụ Thực Thi Chuyến Đi, Bản Đồ Đường Bộ Ô Tô, Gọi Khẩn Cấp SOS & Đối Soát Km Phụ Thu

> **Phạm vi tài liệu:** Đặc tả toàn bộ quy trình vận hành thực tế ngoài hiện trường từ lúc Tài xế bắt đầu xuất phát đón khách đến khi kết thúc chuyến và chốt phụ thu vượt Km trên Web Admin, bao gồm: quy trình 3 bước 1 chiều, bản đồ dẫn đường đường bộ dành cho ô tô, cảnh báo GPS khi xe sắp tới điểm đón, liên lạc trực tiếp & nút SOS khẩn cấp, chế độ giao diện Người cao tuổi, và công thức đối soát Km.

---

## 1. Tiến Trình 3 Bước 1 Chiều Ngoài Thực Địa (`SCR_DRV_004`)

- **Vị trí mã nguồn:**
  - Driver App: `driver-app/lib/screens/scr_drv_004_home.dart`
  - Customer App: `customer-app/lib/screens/scr_cus_005_home.dart`
  - Backend: `POST /api/v1/bookings/{id}/step` (`api-server/src/routes/dispatch.rs`)

```mermaid
stateDiagram-v2
    [*] --> WAITING: Chuyến được chốt (CONFIRMED / SUB_ASSIGNED)
    WAITING --> PICKUP: Tài xế bấm Bước 1 "Đang đón khách"\n(Kích hoạt chia sẻ GPS xe & báo Khách chuẩn bị)
    PICKUP --> ONBOARD: Tài xế bấm Bước 2 "Khách đã lên xe"\n(BẮT ĐẦU tính quãng đường Km phục vụ GPS)
    ONBOARD --> DONE: Tài xế bấm Bước 3 "Hoàn thành chuyến"\n(CHỐT Km phục vụ & tự ghi bảng Đối soát Km ngày)
    DONE --> [*]
```

### Quy tắc kiểm soát chặt tại từng bước tiến trình
1. **Nguyên tắc 1 chiều không lùi bước:** Tiến trình chỉ đi tiến (`WAITING -> PICKUP -> ONBOARD -> DONE`). Tài xế không thể tự ý quay ngược trạng thái để sửa số Km sau khi đã bấm (mọi điều chỉnh sai số nếu có do mất sóng GPS phải do Admin thực hiện có ghi lý do kiểm toán trên màn Đối soát Km).
2. **Chỉ tài xế được phân công mới được bấm:** Backend kiểm tra `bookings.driver_id == auth.driver_id` (hoặc Admin `R01`), từ chối `403` nếu tài xế khác can thiệp.
3. **Đồng bộ thông báo tức thì sang App Khách hàng:**
   - Khi chuyển sang **`PICKUP` (1. Đang đón)**: Bắn thông báo đa ngôn ngữ `DRIVER_APPROACHING` (*"📍 Tài xế đang tới điểm đón"*) kèm biển số xe & SĐT tài xế lên App Khách hàng.
   - Khi chuyển sang **`ONBOARD` (2. Khách trên xe)**: Bắn thông báo `PASSENGER_ONBOARD` (*"🟢 Khách đã lên xe — Bắt đầu hành trình"*) và bắt đầu ghi nhận quãng đường phục vụ có khách.
   - Khi chuyển sang **`DONE` (3. Hoàn thành)**: Ghi nhận `gps_service_km`, tự động tổng hợp vào bảng `daily_mileage_settlements`, và bắn thông báo `TRIP_COMPLETED` kèm số Km cho Khách hàng.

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
3. **Chế độ Giao diện Người cao tuổi (`senior_ui_mode` — Elder UI Mode):**
   - Có thể bật/tắt ngay trong màn **Cài đặt** của App (và đồng bộ lưu lên tài khoản qua `PATCH /api/v1/auth/settings`).
   - Khi bật: Hệ thống tự động tăng tỷ lệ cỡ chữ, tăng chiều cao thanh Menu điều hướng dưới đáy và phóng to vùng chạm của các nút bấm thao tác chính giúp tài xế hoặc khách hàng lớn tuổi dễ nhìn và bấm chính xác.

---

## 5. Nghiệp Vụ Đo Km Phục Vụ GPS & Đối Soát Phụ Thu Vượt Định Mức (`/mileage`)

- **Vị trí mã nguồn:**
  - Web Admin: `web-admin/src/pages/mileage.vue` (`SCR_WEB_017`)
  - Driver App (View-Only): `driver-app/lib/screens/scr_drv_005_mileage.dart` (`SCR_DRV_005`)
  - Customer App (View-Only): `customer-app/lib/screens/scr_cus_007_history.dart` (`SCR_CUS_007`)
  - Backend: `api-server/src/routes/mileage.rs` & `upsert_mileage_settlement_for_booking` (`dispatch.rs`)

### 5.1. Nguyên tắc ghi nhận Km và Công thức tính Phụ thu (`BR-KM-01`)
- **Chỉ tính Km phục vụ có khách:** Quãng đường chỉ được đo từ thời điểm tài xế bấm **`2. Khách trên xe (ONBOARD)`** đến khi bấm **`3. Hoàn thành (DONE)`** (loại bỏ hoàn toàn quãng đường xe chạy rỗng từ bãi đi đón hoặc từ điểm trả về bãi).
- **Tổng hợp theo Ngày – Xe – Hợp đồng (`daily_mileage_settlements`):**
  - Nếu trong 1 ngày cùng 1 xe chạy nhiều chuyến nối tiếp (`+`) cho cùng hợp đồng/khách hàng, hệ thống cộng dồn tổng `gps_service_km` của các chuyến đã `DONE` trong ngày đó thành `gps_km`.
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
