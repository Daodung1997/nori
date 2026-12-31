# Tài Liệu Nghiệp Vụ Quản Lý Đội Xe, Tài Xế, Khách Hàng & 3 Mô Hình Hợp Đồng (`FIXED` / `SHARED` / `SPOT`)

> **Phạm vi tài liệu:** Đặc tả toàn bộ các quy tắc quản trị dữ liệu nguồn (Master Data) và ràng buộc kinh doanh nền tảng của hệ thống NORI: Chi nhánh động, Đội xe & Hạn đăng kiểm, Tài xế & Ghép cặp xe 1:1, Hồ sơ Khách hàng (Doanh nghiệp vs Cá nhân), 3 mô hình Hợp đồng thuê xe, và quy chuẩn Xóa đơn lẻ / Xóa hàng loạt toàn hệ thống.

---

## 1. Quản Lý Chi Nhánh Động (`branches`)

- **Vị trí mã nguồn:** `web-admin/src/pages/branches/index.vue` & `pages/branches/form.vue` ↔ `api-server/crates/nori-routes-fleet/src/branches.rs`
- **Quy tắc nghiệp vụ (`BR-FLEET-01`):**
  - Hệ thống không giới hạn cứng số lượng chi nhánh (mặc định khởi tạo Hà Nội `HN` và Hải Phòng `HP`, Admin có thể mở rộng thêm Đà Nẵng, TP.HCM, Bắc Ninh, v.v.).
  - Mỗi chi nhánh lưu tên đa ngôn ngữ (`name_vi`, `name_ja`, `name_en`), mã viết tắt `code` duy nhất và trạng thái `ACTIVE` / `INACTIVE`.
  - **Bảo toàn dữ liệu lịch sử:** Khi chuyển một chi nhánh sang `INACTIVE`, chi nhánh đó được ẩn khỏi các ô chọn tạo mới (Xe, Tài xế, Khách hàng, Điều phối), nhưng toàn bộ chuyến đi và chứng từ đối soát Km lịch sử của chi nhánh đó vẫn được giữ nguyên 100%.

---

## 2. Quản Lý Đội Xe, Ma Trận Bằng Lái, Đăng Kiểm & Bảo Dưỡng (`vehicles`)

- **Vị trí mã nguồn:** `web-admin/src/pages/vehicles/index.vue` & `pages/vehicles/form.vue` ↔ `api-server/crates/nori-routes-fleet/src/vehicles.rs` & `crates/nori-core/src/domain/validation.rs`

### 2.1. Ma trận Hạng Bằng lái Tối thiểu theo Số chỗ ngồi
Hệ thống áp dụng thứ bậc hạng bằng lái nghiêm ngặt: **`B2 < C < D < D2 < E`**.
- Xe **4 – 9 chỗ**: yêu cầu tối thiểu bằng **`B2`**.
- Xe **10 – 16 chỗ**: yêu cầu tối thiểu bằng **`D`** (hoặc `D2`).
- Xe **từ 29 chỗ trở lên**: bắt buộc bằng **`E`**.
- Mọi thao tác gán cặp Tài xế – Xe trên Hồ sơ Tài xế, Hợp đồng, Bảng điều phối `/dispatch`, hoặc Tài xế tự đổi xe trong ngày đều gọi `ensure_driver_license` — nếu bằng của tài xế thấp hơn `vehicles.min_license` sẽ bị chặn ngay với mã lỗi `MSG-WEB-E02`.

### 2.2. Quản lý Thời hạn Đăng kiểm (`inspection_expiry_date`)
Hàm `compute_inspection_status(inspection_expiry_date, today_iso)` tính số ngày còn lại `days_left` và phân thành 3 cấp độ:

| Trạng thái đăng kiểm | Điều kiện `days_left` | Hiển thị trên Master Xe (`/vehicles`) & Thông báo | Tác động lên Điều phối (`/dispatch`) |
| :--- | :--- | :--- | :--- |
| **`VALID`** (Còn hạn) | `> 30 ngày` | Hiển thị ngày đăng kiểm bình thường (Xanh). | Cho phép điều phối bình thường. |
| **`EXPIRING_SOON`** (Sắp đến hạn) | `1 .. 30 ngày` (trước 1 tháng) | Hiển thị huy hiệu cảnh báo vàng/cam **Sắp đến hạn đăng kiểm (còn X ngày)** trên màn Master Xe & Chuông cảnh báo. | Vẫn cho chạy các chuyến kết thúc trước ngày hết hạn; chặn các chuyến kéo dài vượt quá ngày hết hạn. |
| **`DUE`** (Đến hạn / Quá hạn) | `<= 0 ngày` | **Đánh đỏ toàn bộ dòng bản ghi (Red Highlight)** trên màn danh sách Master Xe; có nút **Gia hạn đăng kiểm nhanh** (`POST /api/v1/vehicles/{id}/renew-inspection`). | **Khóa cứng `409 Conflict`:** Không cho phép xếp chuyến mới, không cho đổi xe vào xe này cho tới khi cập nhật hạn đăng kiểm mới. |

### 2.3. Kỳ Bảo dưỡng / Sửa chữa & Cảnh báo Nổ máy Xe Nhàn rỗi
1. **Kỳ bảo dưỡng / sửa chữa (`vehicle_maintenance_periods`):**
   - Phân loại: `Repair` (Sửa chữa), `Registry` (Đăng kiểm), `Repaint` (Đồng sơn) theo khoảng ngày `[from_date, to_date]`.
   - Ngay khi Admin thêm lịch bảo dưỡng (`POST /api/v1/vehicles/{id}/maintenance`):
     - Ô lịch của xe trên **Lưới 30 ngày** chuyển sang trạng thái khóa kỹ thuật màu **Đỏ (`RED`)**.
     - Mọi chuyến đi `CONFIRMED` đang gán xe này trong khoảng ngày bảo dưỡng **tự động chuyển sang `NEED_SUB` (`YELLOW`, `is_substitute_bu = 1`)** và gửi cảnh báo để Admin bố trí xe BU thay thế.
2. **Cảnh báo Nổ máy bảo quản ắc-quy (`vehicle_warmup_schedules`):**
   - Ngưỡng cấu hình động trong `system_configs`: `vehicle_idle_threshold_days` (mặc định **`5` ngày**).
   - Xe đỗ bãi không phát sinh chuyến từ `5` ngày trở lên (`idle_days >= 5`) sẽ bật cờ `needs_warmup = true` trên màn Quản lý Xe.
   - Khi Admin lập lịch nổ máy tại bãi (`POST /api/v1/vehicles/{id}/warmup`), bản ghi lưu vào `vehicle_warmup_schedules` (chỉ phục vụ đội kỹ thuật bãi xe, không đẩy nhầm thành chuyến đón khách trên App Tài xế) và đặt lại `idle_days = 0`.

### 2.4. Thông số Nhiên liệu Vật lý & Liên kết Hộp đen GPS/OBD trên Master Xe
1. **Thuộc tính Nhiên liệu Vật lý (`fuel_type` & `fuel_norm_l_per_100km`):**
   - Mỗi xe lưu **`Loại nhiên liệu vật lý`** (`GASOLINE` — Xăng hoặc `DIESEL` — Dầu DO) và **`Định mức tiêu hao kỹ thuật gợi ý (L/100km)`**.
   - **Nguyên tắc phân tách kế toán:** Master Xe **không lưu đơn giá tiền xăng/dầu** và không áp trực tiếp vào hóa đơn; thông số Norm trên xe chỉ đóng vai trò nhãn gợi ý ban đầu (`Gợi ý xe: 13L`) khi tạo Hợp đồng mới để tránh việc chỉnh thông số kỹ thuật xe làm nhảy số tiền chứng từ các kỳ thanh toán cũ.
2. **Liên kết Thiết bị Định vị Hộp đen (`OBD / Blackbox GPS Linkage`):**
   - Form Đăng ký/Sửa Xe quản lý nhóm trường liên kết phần cứng phục vụ Chế độ Bản đồ Option 2 & Option 3 (`/map-settings`): Mã `gps_device_imei`, Nhà cung cấp hộp đen (`gps_hardware_vendor`, ví dụ Vietmap / Bình Anh / Hợp Chuẩn), Số SIM data (`gps_sim_phone`) và trạng thái kết nối telemetry.

---

## 3. Quản Lý Tài Xế, Cặp Xe Tiêu Chuẩn 1:1 & Nghỉ Phép Theo Buổi (`drivers`)

- **Vị trí mã nguồn:** `web-admin/src/pages/drivers/index.vue`, `pages/drivers/form.vue` & `pages/drivers/leaves.vue` ↔ `api-server/crates/nori-routes-fleet/src/drivers.rs`
- **Ảnh thẻ Nhận diện Tài xế 3×4 Lưu trữ trên S3 (`driver_profiles.avatar_url`):**
  - Trên trang Tạo/Sửa Tài xế (`/drivers/form`), Admin tải lên ảnh chân dung/ảnh thẻ tài xế (`JPG`, `PNG`, `WEBP` tối đa `12 MB`); hệ thống tự động căn khung chuẩn thẻ `3×4` sắc nét và tải thẳng lên **S3 Object Storage** qua `POST /api/v1/drivers/avatar-upload` (phục vụ ảnh qua `/api/v1/drivers/avatars/{key}` và lưu đường dẫn vào `driver_profiles.avatar_url`).
  - Ảnh thẻ nhận diện của tài xế được hiển thị trực quan trên **App Khách hàng (`driver_id_avatar.dart`)** tại thẻ chuyến đi Hôm nay và chi tiết lịch xe để hành khách dễ dàng nhận diện tài xế khi đón xe (không đặt phần upload trên App Tài xế để giữ giao diện lái xe tinh gọn).
- **Nguyên tắc Cặp Tài xế – Xe 1:1 (`BR-PAIR-01`):**
  - Mỗi hồ sơ tài xế (`driver_profiles`) lưu:
    - `default_vehicle_id`: Xe gắn cặp cố định lâu dài (hoặc để trống nếu là tài xế dự phòng Pool/BU).
    - `today_vehicle_id`: Xe đang cầm lái thực tế trong ngày hôm nay (khi tài xế đổi xe tạm thời qua `POST /api/v1/driver/vehicle-swap`).
  - Khi Admin chọn Tài xế trên Form Điều phối hoặc Hợp đồng, giao diện tự động gợi ý `default_vehicle_id` đi kèm, nhưng cho phép ghi đè xe khác cho riêng ngày hôm đó để xử lý tình huống BU mà không làm hỏng cặp xe cố định của các ngày sau.
- **Ngoại ngữ giao tiếp (`spoken_langs_csv`):** Ghi nhận khả năng ngoại ngữ (`VI`, `JA`, `EN`) hiển thị trên Lưới 30 ngày & Quỹ tài xế trống để điều phối viên ưu tiên xếp tài xế biết tiếng Nhật/Anh cho chuyên gia nước ngoài.
- **Lịch nghỉ phép theo buổi (`driver_leave_periods`):**
  - Hỗ trợ nghỉ theo khoảng ngày `[from_date, to_date]` kết hợp ca nghỉ:
    - **`ALL`**: Nghỉ cả ngày (`00:00 – 23:59`).
    - **`AM`**: Nghỉ buổi sáng (`00:00 – 12:00`) — buổi chiều sau `12:00` vẫn xếp chuyến bình thường!
    - **`PM`**: Nghỉ buổi chiều (`12:00 – 23:59`) — buổi sáng trước `12:00` vẫn xếp chuyến bình thường!
  - Tự động đẩy các chuyến `CONFIRMED` giao thoa với ca nghỉ sang trạng thái `NEED_SUB` (`YELLOW`) để chờ tài xế BU.

---

## 4. Quản Lý Hồ Sơ Khách Hàng & Ghi Chú Phục Vụ Tài Xế (`customers`)

- **Vị trí mã nguồn:** `web-admin/src/pages/customers/`, `customer-accounts/` ↔ `api-server/src/routes/customers.rs`
- **2 Loại hình Hồ sơ Khách hàng (`customer_profiles.profile_type` — Đều hỗ trợ Khởi tạo Tài khoản All-in-One):**
  1. **Khách hàng Doanh nghiệp (`CORP` — Tự động tạo sẵn Tài khoản Quản lý `R03`):**
     - Có **Mã công ty (`company_code`)** duy nhất để nhân viên tự đăng ký vào đúng công ty.
     - **Khởi tạo All-in-One Quản lý `R03`:** Ngay khi tạo mới Khách hàng Doanh nghiệp trên `/customers/form` (`POST /api/v1/customers`), hệ thống tự động tạo kèm **1 tài khoản `accounts` vai trò `R03` (`Quản lý doanh nghiệp`, `status = 'ACTIVE'`)** gắn với `customer_profile_id` đó (có nút **`⚡ Gợi ý nhanh theo Mã DN`** hoặc tự suy diễn từ thông tin liên hệ). Nhờ vậy doanh nghiệp mới luôn có tối thiểu 1 tài khoản quản lý hợp lệ để tạo Hợp đồng ngay lập tức và tự động được chọn sẵn trên `/contracts/form`.
     - Một hồ sơ doanh nghiệp quản lý nhiều tài khoản người dùng (`R03` Quản lý & `R04` Nhân viên; tài khoản `PENDING` được duyệt 1 chạm bằng nút **`✓ Duyệt ngay`** ngay trên `/customers/detail` hoặc `/customer-accounts`) và nhiều Hợp đồng thuê xe (1 công ty thuê 5 xe cố định sẽ có 5 hợp đồng tương ứng).
  2. **Khách hàng Cá nhân (`INDIVIDUAL` — Khởi tạo All-in-One `R05`):**
     - Khi Admin tạo mới khách hàng loại Cá nhân trên Web Admin, hệ thống tự động tạo đồng thời cả `customer_profiles` lẫn tài khoản đăng nhập App `accounts` (`role = 'R05'`, `status = 'ACTIVE'`) trong cùng 1 thao tác để khách dùng App và gắn Hợp đồng được ngay.
- **Ghi chú Phục vụ Cố định cho Tài xế (`driver_notes` — `BR-NOTE-01`):**
  - Mỗi khách hàng có trường `driver_notes` (ví dụ: *"Khách Nhật cần xe luôn bật điều hòa 23 độ, đón tại sảnh B tòa Lotte, không bấm còi"*).
  - Ghi chú này tự động đi theo **mọi chuyến xe** của khách hàng đó (kể cả khi đổi sang tài xế BU chạy thay hôm đó).
  - Trên **App Lái xe (`SCR_DRV_004`)**, hộp ghi chú màu vàng cam hiển thị ngay bên dưới khối Số điện thoại gọi khách và phía trên mục Lộ trình (tự động thu gọn tối đa 3 dòng kèm nút *Xem thêm / Thu gọn* để giao diện gọn gàng).

---

## 5. Ba Mô Hình Hợp Đồng Thuê Xe (`FIXED` / `SHARED` / `SPOT`)

- **Vị trí mã nguồn:** `web-admin/src/pages/contracts/` ↔ `api-server/src/routes/contracts.rs`

```mermaid
flowchart TD
    CT["📄 Hợp đồng Thuê xe (contracts)\nNguyên tắc cốt lõi: 1 Hợp đồng = 1 Xe"]
    CT --> M1["1. FIXED (Thuê tháng Xe riêng cố định)"]
    CT --> M2["2. SHARED (Thuê tháng Xe dùng chung DN)"]
    CT --> M3["3. SPOT (Thuê lẻ theo chuyến)"]

    M1 --> F1["• Bắt buộc gắn cặp 1 Xe + 1 Tài xế độc quyền\n• Không cho HĐ khác hoặc khách khác dùng trùng cặp này\n• Tự sinh lịch chạy hàng tháng (CT-YYMM-XXXX)\n• Có quyền Báo nghỉ Monthly-Off để nhả xe vào Pool"]
    M2 --> S1["• Gắn hạn mức Km & Đơn giá vượt Km cho phòng ban/công ty\n• Có thể gắn cặp Xe/TX ưu tiên (không trùng với HĐ khác)\n• Nhân viên lên lịch dùng xe theo nhu cầu công tác"]
    M3 --> P1["• Không khóa cứng xe cố định theo tháng\n• Đặt chuyến nào điều phối xe trống (Pool) chuyến đó\n• Hỗ trợ thu Công nợ (INVOICE) hoặc Tiền mặt (CASH)"]
```

### Bảng So Sánh Quy Tắc Nghiệp Vụ 3 Mô Hình Hợp Đồng

| Tiêu chí | `FIXED` (Thuê tháng cố định) | `SHARED` (Thuê tháng dùng chung) | `SPOT` (Thuê theo chuyến) |
| :--- | :--- | :--- | :--- |
| **Cặp Xe & Tài xế (`paired_vehicle_id`, `paired_driver_id`)** | **Độc quyền cứng** trong suốt `[start_date, end_date]` vào các thứ làm việc của hợp đồng. Khách khác chỉ mượn được xe này vào ngày khách chính báo `Monthly-Off`. | Có thể gán cặp Xe/TX phục vụ công ty; hệ thống kiểm tra `check_fixed_contract_pair_conflicts` không cho 2 hợp đồng `FIXED`/`SHARED` đang hiệu lực chiếm cùng 1 Xe hoặc cùng 1 Tài xế. | Không giữ xe cố định; điều phối linh hoạt từ đội xe trống. |
| **Tự động sinh lịch cuốn chiếu & theo cầu** | **Có** (`CT-YYMM-XXXX`) theo cơ chế **Cuốn chiếu 2 tháng (`anchor_ym` + `anchor_ym + 1`)** + **Tự sinh Theo Cầu (`ensure_fixed_contracts_for_window`)** khi mở xem tháng tương lai + nút **`📅 Sinh lịch`** chọn tháng bất kỳ trên `/contracts`. | Không sinh cứng cả tháng; tạo chuyến khi khách lên lịch trên App hoặc gửi yêu cầu. | Không sinh tự động; đặt theo từng chuyến phát sinh. |
| **Báo nghỉ xe tháng (`Monthly-Off`)** | **Có** (`SCR_CUS_005` & `/dispatch`). | Không áp dụng. | Không áp dụng. |
| **Chế độ tính định mức Km (`km_calc_mode` & `monthly_km_limit`)** | Hỗ trợ `DAILY` (ví dụ `100 km/ngày`) hoặc `MONTHLY_POOL` (`monthly_km_limit`, ví dụ `2,200` hoặc `2,600 km/tháng` làm chuẩn `Km contract` trên Giấy Yêu cầu Thanh toán). | Hỗ trợ `DAILY` hoặc `MONTHLY_POOL` theo `monthly_km_limit` trên hợp đồng. | Bảo toàn chính xác `monthly_km_limit = 0` khi không cam kết hạn mức tháng (không gán nhầm mặc định `2,600 km`). |
| **Theo dõi hết hạn & Gia hạn nhanh** | Cảnh báo vàng `expiring` khi còn **`<= 30 ngày`**; đánh dấu `expired` khi quá hạn và chặn đặt lịch ngoài kỳ hạn (`MSG-CUS-E02`). Hỗ trợ nút **Nhân bản / Gia hạn (`POST /contracts/{id}/clone`)**. | Cảnh báo `<= 30 ngày`, hỗ trợ `clone` gia hạn tương tự `FIXED`. | Trạng thái `spot` linh hoạt. |

### 5.1. Điều khoản Thanh toán Hợp đồng, Mốc Hiệu lực Định mức Nhiên liệu (`effective_month`) & Tự nâng cấp Lịch `FIXED`
1. **Điều khoản Thương mại & Tính Overtime theo Hợp đồng (`contract_billing_terms`):**
   - Mỗi Hợp đồng lưu riêng bộ thông số tính *Giấy Yêu cầu Thanh toán (`Request of Payment`)* độc lập: Số tham chiếu `cca_no` (ví dụ `M30-25`), Chu kỳ chốt kỳ thanh toán (`24–23`, `26–25`, `01–EOM`), Giá thuê cố định tháng (`base_monthly_fee_vnd`), Khung giờ làm việc tiêu chuẩn ngày thường (`08:00–20:00`) và CN/Lễ (`08:00–17:00`), Đơn giá Overtime/giờ, Đơn giá vượt Km, Phụ phí Chủ nhật / Ngày lễ / Lưu đêm công tác và thuế suất `VAT` (`8%` / `10%`).
2. **Lịch sử Mốc Hiệu lực Norm & Cơ chế Giá Nhiên liệu (`contract_fuel_term_revisions`):**
   - Trên Form Hợp đồng (`/contracts/form`), Admin cấu hình **`Định mức tiêu hao cam kết trên HĐ — Norm (L/100km)`**, **`Tháng bắt đầu áp dụng (effective_month YYYY-MM)`**, và **`Cơ chế áp Đơn giá Xăng/Dầu`** (`MONTHLY_TABLE` — tự động tra theo Bảng giá Xăng/Dầu trước thuế từng tháng trên `/billing-reports`, hoặc `CONTRACT_FIXED` — cố định một mức giá riêng trên hợp đồng).
   - Khi gia hạn hợp đồng sang năm mới hoặc ký phụ lục điều chỉnh Norm, Admin chỉ cần chọn `effective_month` mới (ví dụ `2027-01`); toàn bộ Giấy Yêu cầu Thanh toán của các tháng trước đó (`2026-12` trở về trước) được bảo toàn lịch sử 100%.
   - Toàn bộ các nhãn có kèm tag gợi ý nhập nhanh trên Form Hợp đồng được cố định chiều cao dòng đồng nhất để các ô input hai cột trái – phải luôn thẳng hàng tuyệt đối.
3. **Lộ trình Đón → Trả Dự kiến & Link Google Maps ngay trên Hợp đồng (`default_route` & `default_maps_url` — `ContractExpectedRouteSection.vue`):**
   - Trên trang Tạo/Sửa Hợp đồng (`/contracts/form` — bố cục rộng `max-w-[1860px]` giảm cuộn trang, căn thẳng hàng tuyệt đối các cột input `!h-[22px]`), Admin có thể chọn hoặc nhập sẵn **Lộ trình đón → trả dự kiến** kèm **Link Google Maps** bằng cùng bộ chọn đa điểm trên bản đồ (`NoriMultiStopRouteInput`) như màn Điều phối.
   - Khi Hợp đồng sinh chuyến điều phối ban đầu (hoặc khi tạo chuyến mới theo hợp đồng trên `/dispatch`), toàn bộ điểm đón/trả và link chỉ đường Google Maps được điền sẵn đầy đủ để tài xế và khách hàng có thể vận hành ngay lập tức (vẫn cho phép sửa riêng trên từng chuyến lẻ khi thay đổi điểm đón trong ngày).
4. **Tự động Nâng cấp & Sinh Lịch Điều phối Cuốn Chiếu 2 Tháng + Theo Cầu cho Hợp đồng `FIXED`:**
   - Ngay khi tạo mới, sửa hoặc nhân bản Hợp đồng `FIXED` đã gán đủ cặp Tài xế + Xe (áp dụng cho cả khách hàng Doanh nghiệp `CORPORATE` lẫn khách hàng Cá nhân `INDIVIDUAL` như `C34`), hệ thống tự động liên kết tài khoản người dùng đại diện, nâng cấp mọi chuyến `DRAFT` thuộc hợp đồng lên `CONFIRMED` (`GREEN`) và **sinh cuốn chiếu 2 tháng kế tiếp** bằng truy vấn batch đa dòng (giữ DB gọn nhẹ, không sinh tràn hàng trăm bản ghi cả năm cùng lúc).
   - Khi hệ thống bước sang tháng mới hoặc khi Admin mở xem bất kỳ khoảng ngày tương lai nào trên `/dispatch` / `/calendar-schedules` (hoặc bấm nút **`📅 Sinh lịch`** trên dòng hợp đồng `/contracts`), các tháng tiếp theo trong kỳ hạn `[start_date .. end_date]` được tự động sinh bổ sung tức thì và ghi nhớ trên bộ đệm RAM `AppState::ensured_fixed_months` (`O(1)`).

---

## 6. Quy Chuẩn Giao Diện Quản Trị Master Data: Page Tạo/Sửa Đồng Bộ, Lưu Lịch Sử Lọc, Nhập Số `xxx,xxx,xxx`, Chống Autofill & Xóa Hàng Loạt

- Trên toàn bộ các phân hệ quản trị của **Web Admin**:
  1. **Đồng bộ 100% Màn Tạo & Chỉnh sửa sang Page Riêng (Không trộn lẫn Popup và Page):** Toàn bộ các danh mục Master Data đều sử dụng trang Tạo/Sửa độc lập đồng nhất bố cục thanh tác vụ dính trên cùng (`sticky top-[54px]`): `/branches/form`, `/vehicles/form`, `/drivers/form`, `/drivers/leaves`, `/customers/form`, `/customer-accounts/form`, `/admin-accounts/form`, `/contracts/form`, `/app-versions/form`.
  2. **Lưu Lịch sử Tìm kiếm & Phân trang khi Quay lại (`usePersistedListState.ts`) + Bắt Event Lọc Tối ưu (`useSmartFilterSearch.ts`):**
     - Khi đang lọc/tìm kiếm ở trang danh sách rồi bấm vào màn Chi tiết / Tạo mới / Chỉnh sửa và bấm `Quay lại`, toàn bộ từ khóa, bộ lọc và trang hiện tại được khôi phục nguyên vẹn.
     - Các ô input tìm kiếm tự động debounce `320ms`, nhận biết trạng thái bộ gõ tiếng Việt/tiếng Nhật (`IME composition`) và hủy request cũ (`AbortController`) để không gọi API dồn dập khi người dùng đang gõ.
  3. **Component Nhập Số Chuẩn (`NoriNumberInput.vue`) & Chọn Giờ 30 Phút (`NoriTimePicker.vue`):**
     - Mọi ô nhập tiền tệ, định mức Km, chỉ số ODO, số chỗ, Norm nhiên liệu đều dùng `<NoriNumberInput>` chặn ký tự chữ ngay từ bàn phím/dán, tự động phân cách hàng nghìn `xxx,xxx,xxx` và giữ nguyên vị trí con trỏ khi sửa giữa chuỗi.
     - Mọi ô chọn giờ dùng `<NoriTimePicker>` dạng Select bước 30 phút (`00:00 → 00:30 → 01:00 ... → 23:30`) giúp thao tác nhanh 1 chạm.
  4. **Khóa Validate Khi Đang Tải Edit & Chống Trình duyệt Tự điền Nhầm (`useFormValidation.ts`):**
     - Khi mới mở bất kỳ trang Edit hoặc Popup Edit nào, cờ `isHydrating` khóa không cho đánh dấu `touched` sớm, hủy bỏ mọi phản hồi `/validate/unique` trễ và chặn trình duyệt tự điền tài khoản Admin đã lưu vào form, đảm bảo 0% lỗi validate giả trước khi người dùng thao tác.
  5. **Hộp thoại Xác nhận Riêng (`confirmNori`) & Xóa Hàng Loạt (Batch Delete API):**
     - Không dùng `window.confirm` / `alert` mặc định của trình duyệt; mọi thao tác xóa/hủy đều mở hộp thoại xác nhận chuẩn NORI và hỗ trợ tích chọn Checkbox xóa hàng loạt (`POST /bookings/batch-cancel`, `POST /drivers/{id}/leaves/batch-delete`, `POST /app-versions/batch-delete`, ...).
