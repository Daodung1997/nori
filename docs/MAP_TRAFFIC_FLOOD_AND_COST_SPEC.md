# Đặc Tả Kỹ Thuật & Báo Cáo Đánh Giá Chi Phí: 3 Phương Án Bản Đồ, Định Vị Xe (GPS) & Định Tuyến Đường Đi Ô Tô (30 – 500 Xe)

> **Mục đích tài liệu:** Tài liệu này phục vụ **Báo cáo Khách hàng & Hội đồng Quản trị dự án NORI**, giải trình rõ cơ chế lấy vị trí xe hiện tại, kiến trúc cấu hình chuyển đổi linh hoạt giữa **3 Phương Án Bản Đồ & Định Tuyến** ngay trên màn hình quản trị Web Admin (`/map-settings`):
> 1. **Option 1 (`LEGACY_OSM_OSRM`):** **OSM + OSRM** *(Giữ nguyên như hiện tại — `0 VNĐ / tháng`)*
> 2. **Option 2 (`PURE_VIETMAP`):** **100% Vietmap** *(Toàn trình nội địa, 1 đầu mối duy nhất, 100% Hóa đơn đỏ VAT — `~45k–65k đ/xe/tháng`)*
> 3. **Option 3 (`HYBRID_VIETMAP_GOOGLE_PEAK`):** **Vietmap + Google Giờ Cao Điểm** *(Vietmap nền & giờ thường + Google Maps Traffic tiêu chuẩn trong khung giờ cao điểm — `~65k–71k đ/xe/tháng`)*

---

## 1. Cấu Hình Chuyển Đổi 3 Phương Án Trên Web Admin (`/map-settings`)

Hệ thống NORI tích hợp sẵn phân hệ **Cấu hình Bản đồ, GPS & Định tuyến** dành cho Quản trị viên (`R01`) tại đường dẫn `/map-settings` (Menu **Quản trị ▾ → 🧭 Cấu hình Bản đồ, GPS & Giao thông**), đồng bộ thời gian thực qua API `GET / PUT /api/v1/map-engine/settings` và công cụ kiểm thử tuyến trực tiếp `POST /api/v1/map-engine/test-route`.

| Phương án cấu hình (`engine_mode`) | Tên hiển thị trên Web Admin | Nguồn dữ liệu Bản đồ, Địa chỉ & Định tuyến | Số khóa API cần nhập | Chi phí API Bản đồ / tháng |
| :--- | :--- | :--- | :-: | :---: |
| **`LEGACY_OSM_OSRM`** *(Mặc định)* | **Option 1 — OSM + OSRM** | OpenStreetMap + OSRM / Valhalla Car Routing + GPS App Lái xe & Nội suy bám đường | `0 Key` | **0 VNĐ / tháng** |
| **`PURE_VIETMAP`** | **Option 2 — 100% Vietmap** | **Vietmap Platform API** toàn trình 24/7 (Bản đồ hành chính VN + Địa chỉ KCN + Định tuyến ô tô) | `1 Key` *(Vietmap)* | **~45.000 – 65.000 đ / xe** *(100% VAT VNĐ)* |
| **`HYBRID_VIETMAP_GOOGLE_PEAK`** | **Option 3 — Vietmap + Google Giờ Cao Điểm** | **Vietmap** (Bản đồ nền + Địa chỉ VN + Lộ trình ngoài giờ cao điểm) + **Google Maps Traffic tiêu chuẩn** (`TRAFFIC_AWARE` bật tự động đúng khung giờ cao điểm) | `2 Key` *(Vietmap + Google)* | **~65.000 – 71.000 đ / xe** *(10.000 lượt Google đầu/tháng Free)* |

> **Cơ chế An toàn Không Gián Đoạn & Phân định Rõ với Nghiệp vụ Tính tiền:**
> - **Tính toán Km, Overtime & Báo cáo Thanh toán hoàn toàn độc lập với API Key Bản đồ:** Mọi số liệu thống kê Km phục vụ (`Σ (KM cuối − KM đầu)`), giờ Overtime và Giấy Yêu cầu Thanh toán trên Web Admin đều lấy **100% từ chỉ số công-tơ-mét ODO, tọa độ GPS từ xe/App Lái xe và dấu thời gian đón/trả thực tế** — tuyệt đối **không bắt buộc nhập Vietmap hay Google API Key**.
> - Hai ô khóa trên `/map-settings` chỉ là nơi cấu hình tập trung một lần trên Server (lưu mã hóa **`AES-256-GCM`** trong DB, không lộ xuống thiết bị) khi doanh nghiệp muốn bật nền bản đồ hành chính Vietmap (**Option 2**) hoặc dẫn đường né kẹt xe Google giờ cao điểm (**Option 3**) dùng chung cho cả 2 App và Bản đồ Điều phối. Khi để trống khóa (hoặc hết hạn mức tháng), hệ thống tự động Fallback mượt về `OSM + OSRM (Option 1 — 0đ)`.

---

## 2. Chi Tiết Kỹ Thuật Từng Phương Án & Cơ Chế Lấy Vị Trí Xe

### 2.1. Option 1 — OSM + OSRM (`LEGACY_OSM_OSRM` · `0 VNĐ/tháng`): Hiện tại hệ thống đang lấy vị trí xe như thế nào?
Trong chế độ mặc định hiện tại, hệ thống thu thập và hiển thị vị trí xe ô tô qua **2 lớp kết hợp miễn phí 100%**:
1. **Lớp 1 — GPS phần cứng trực tiếp từ điện thoại trên App Lái xe (`NORI Partner`):**
   - Truy xuất chip định vị phần cứng (`CLLocationManager` trên iOS, `FusedLocationProvider` / `Geolocator` trên Android, W3C Geolocation trên PWA) tại 4 mốc nghiệp vụ:
     - **Check-in nhận ca sáng** (`POST /api/v1/operations/driver-checkins`): Lưu đồng thời tọa độ GPS App và tọa độ đỗ xe lên lưới lịch 30 ngày.
     - **Chuyển 3 bước hành trình 1 chiều** (`WAITING → PICKUP → ONBOARD → DONE`): Chốt tọa độ đo Km thực tế (`actual_km`) phục vụ đối soát phụ thu cuối tháng.
     - **Đẩy vị trí GPS trực tiếp trong chuyến** (`POST /api/v1/vehicles/{id}/gps` & nút `🔄 Cập nhật GPS`): Cập nhật tọa độ realtime và tự động bắn thông báo `VEHICLE_ARRIVING` cho Khách hàng khi xe cách điểm đón `<= 1.6 km`.
     - **Quét vị trí Cảnh báo buổi sáng** lúc `00:00` và mỗi `15 phút` từ `05:00` đến `23:45`.
2. **Lớp 2 — Nội suy bám mặt đường bộ (Road-Snapped Polyline Interpolation) trên OSRM / Valhalla:**
   - Định tuyến 2 phương án tuyến đường bộ ô tô (*Tuyến Tối ưu* & *Tuyến 2*) trên nền OpenStreetMap. Giữa các nhịp gửi GPS, biểu tượng xe trượt mượt dọc theo từng khúc cua đường bộ thực tế, tiết kiệm pin 4G điện thoại tài xế.
   - *Đánh giá:* Chi phí **`0 VNĐ/tháng`** cho mọi quy mô đội xe; hạn chế là chưa có mật độ kẹt xe thời gian thực và tìm kiếm cổng phụ một số KCN mới đôi khi cần chọn điểm trên bản đồ.

---

### 2.2. Option 2 — 100% Vietmap (`PURE_VIETMAP` · Phương án Nội địa Hóa đơn VAT 100%)
- **Kiến trúc:** Toàn bộ 3 tác vụ (**Hiển thị Bản đồ nền Việt Nam**, **Autocomplete / Geocoding địa chỉ cổng nhà máy – KCN – tòa nhà**, và **Định tuyến đường đi ô tô 24/7**) đều gọi qua **Vietmap Platform API**.
- **Ưu điểm nổi bật:**
  1. Dữ liệu địa chỉ Việt Nam, khu công nghiệp (Thăng Long, VSIP, Quế Võ, Đình Vũ, Đồng Văn...), biển cấm ô tô theo khung giờ và tốc độ giới hạn `maxspeed` chuẩn xác cho tài xế Việt Nam.
  2. **Đơn giản tối đa về pháp lý & kế toán:** Doanh nghiệp chỉ ký hợp đồng với **1 nhà cung cấp duy nhất trong nước (Vietmap)**, thanh toán chuyển khoản **VNĐ**, nhận **100% hóa đơn đỏ GTGT (VAT)**, không phải dùng thẻ tín dụng quốc tế và không phát sinh Thuế nhà thầu nước ngoài (FCT).
  3. Đơn giá rất rẻ (`~30 – 42,5 VNĐ/transaction`), tiết kiệm **~80%** so với dùng thuần Google Maps.

---

### 2.3. Option 3 — Vietmap + Google Giờ Cao Điểm (`HYBRID_VIETMAP_GOOGLE_PEAK` · Phương án Tối ưu Kẹt xe)
```mermaid
flowchart LR
    REQ["🚘 Yêu cầu Định tuyến & ETA\n(Từ Điều phối / App / Cảnh báo sáng)"] --> GUARD["🛡️ Cost Guardrails\n• Cache tuyến trùng 5 phút\n• Ngưỡng xe di chuyển >= 200m"]
    GUARD -->|"Ngoài giờ cao điểm (~62% chuyến)\n+ 100% Bản đồ nền & Tìm địa chỉ VN"| VM["🗺️ Vietmap Platform API\n(~30 – 42,5 VNĐ/trans · Có VAT)"]
    GUARD -->|"Trong Giờ cao điểm cấu hình được\n(06:30–09:00 & 16:30–19:30)"| GG["🚦 Google Maps Traffic Tiêu chuẩn\n(TRAFFIC_AWARE $5/1k · 10.000 req/tháng Free)"]
    VM --> OUT["📱 Lộ trình Ô tô & Thời gian Dự kiến Chính xác"]
    GG --> OUT
```
- **Nguyên lý tiết kiệm thông minh:**
  1. **Loại bỏ hoàn toàn gói đắt `Google Routes Pro` ($10/1k) và loại bỏ bên thứ 3 phức tạp:** Chỉ sử dụng gói **Google Maps Traffic tiêu chuẩn (`routingPreference = TRAFFIC_AWARE` — $5,00 / 1.000 requests)** với hạn mức **miễn phí `10.000 requests / tháng` đầu tiên** (gấp đôi lượng miễn phí và rẻ bằng **một nửa** so với Routes Pro), vẫn trả về đầy đủ thời gian thực tế có kẹt xe (`duration` vs `staticDuration`) và lộ trình né tắc nhanh nhất.
  2. **Vietmap gánh toàn bộ tải nền:** Hiển thị bản đồ, tìm kiếm địa chỉ tiếng Việt và toàn bộ chuyến đi ngoài giờ cao điểm đều đi qua Vietmap giá rẻ.
  3. **Chốt chặn Bảo vệ Chi phí (Cost Guardrails):** Nhờ **Cache lộ trình 5 phút** và **Khóa dịch chuyển 200m** khi quét cảnh báo sáng 15 phút/lần, ở quy mô **30 xe**, tổng số lượt gọi Google giờ cao điểm chỉ khoảng `~8.200 req/tháng` — **nằm trọn trong gói miễn phí `10.000 req/tháng` của Google (`0 VNĐ` tiền Google!)**.

---

### 2.4. Liên kết Hộp đen GPS Hợp chuẩn & Phân loại Thân xe trong Quản lý Xe (`/vehicles/form`)
Để quản lý chặt đội xe khi vận hành **Option 2** hoặc **Option 3**, Trang Đăng ký / Chỉnh sửa Xe (`pages/vehicles/form.vue`) tích hợp sẵn cụm cấu hình:
- **`gps_provider` & `gps_device_id` (`UNIQUE`):** Cho phép từng xe chọn `Chỉ dùng GPS App Tài xế` (mặc định, tự ẩn ô IMEI) hoặc liên kết **1–1 theo mã IMEI** với hộp đen hợp chuẩn gắn sẵn trên xe (`Vietmap Motrak`, `Bình Anh BA GPS`, `Viettel vTracking`...) qua API `POST /api/v1/vehicles/obd-telemetry` kèm nút `📡 Test sóng` trực tiếp trên danh sách xe.
- **`routing_profile` & `allow_toll_highway`:** Tự động gợi ý nhóm thân xe theo số chỗ (`Sedan 4–5c gầm thấp`, `SUV/MPV 7–9c`, `Minibus 16c`, `Xe khách 29–45c`) và tùy chọn cho phép đi cao tốc thu phí ETC (`avoidTolls` trên cả Vietmap và Google).

---

## 3. Biểu Giá Đơn Vị Của Các Nhà Cung Cấp (Cập Nhật 2026)

| Hạng mục / Nhà cung cấp | Hạn mức Miễn phí (Free Tier) | Đơn giá thương mại theo bậc | Thanh toán & Hóa đơn Thuế tại VN |
| :--- | :--- | :--- | :--- |
| **OpenStreetMap + OSRM** *(Option 1)* | Không giới hạn | **0 VNĐ / request** | Miễn phí hoàn toàn. |
| **Vietmap Platform API** *(Option 2 & 3)*<br>• `1 Autocomplete = 1 Trans`<br>• `25 Map Tiles = 1 Trans`<br>• `1 Car Route = 1 Trans` | Tặng **60.000 Transactions** khởi tạo (~3.000.000 VNĐ) | • Cơ bản: **~50 VNĐ / trans**<br>• Trả trước (`-15%`): **~42,5 VNĐ / trans**<br>• `150k – 500k trans/tháng`: **~35 VNĐ / trans**<br>• `> 500k trans/tháng`: **~30 VNĐ / trans** | Hợp đồng Việt Nam, thanh toán **VNĐ**, **xuất 100% hóa đơn đỏ VAT**. |
| **Google Maps Traffic Tiêu chuẩn** *(Chỉ bật giờ cao điểm ở Option 3 — `TRAFFIC_AWARE`)* | Miễn phí **10.000 requests / tháng** đầu tiên | • `0 – 100.000 req/tháng`: **$5,00 / 1.000 req** (~**127,5 VNĐ/req**)<br>• `100.001 – 500.000 req/tháng`: **$4,00 / 1.000 req** (~**102 VNĐ/req**) | Thẻ quốc tế (+2,5% phí ngoại tệ & ~10% Thuế nhà thầu FCT khi vượt ngưỡng Free 10.000 req/tháng). |

*(Tỷ giá quy đổi dự toán: `1 USD = 25.500 VNĐ`, đã cộng dự phòng `12,5%` phí chuyển đổi ngoại tệ + thuế nhà thầu FCT cho phần cước Google vượt hạn mức miễn phí; vận hành `26 ngày/tháng`, `~90 chuyến/xe/tháng`, bật Cache 5 phút & Khóa dịch chuyển 200m).*

---

## 4. Bảng Dự Toán Chi Phí Bản Đồ Hàng Tháng Giữa 3 Phương Án (`30 → 500 Xe`)

| Quy mô đội xe | Số chuyến ước tính / tháng | **Option 1: OSM + OSRM** *(Giữ nguyên hiện tại)* | **Option 2: 100% Vietmap** *(1 đầu mối VN · 100% Hóa đơn VAT)* | **Option 3: Vietmap + Google Giờ Cao Điểm** *(Khuyến nghị tối ưu kẹt xe)* | Tham chiếu: Thuần 100% Google Maps *(Toàn bộ Map + Place + Traffic)* |
| :-: | :-: | :-: | :-: | :-: | :-: |
| **30 Xe** | ~2.700 chuyến | **0 VNĐ** | **~1.950.000 VNĐ / tháng**<br>*(~65.000 đ / xe)* | **~1.500.000 – 1.950.000 VNĐ / tháng**<br>*(~50k–65k đ/xe · Google 0đ nhờ 10k Free)* | ~6.450.000 VNĐ<br>*(~215.000 đ/xe)* |
| **100 Xe** | ~9.000 chuyến | **0 VNĐ** | **~6.400.000 VNĐ / tháng**<br>*(~64.000 đ / xe)* | **~6.950.000 VNĐ / tháng**<br>*(~69.500 đ / xe / tháng)* | ~26.400.000 VNĐ<br>*(~264.000 đ/xe)* |
| **300 Xe** | ~27.000 chuyến | **0 VNĐ** | **~15.800.000 VNĐ / tháng**<br>*(~53.000 đ / xe)* | **~21.350.000 VNĐ / tháng**<br>*(~71.000 đ / xe / tháng)* | ~77.500.000 VNĐ<br>*(~258.000 đ/xe)* |
| **500 Xe** | ~45.000 chuyến | **0 VNĐ** | **~22.500.000 VNĐ / tháng**<br>*(~45.000 đ / xe)* | **~32.880.000 VNĐ / tháng**<br>*(~65.800 đ / xe / tháng)* | ~127.000.000 VNĐ<br>*(~254.000 đ/xe)* |

> **Điểm nhấn báo cáo Khách hàng:**
> - **Nếu khách hàng ưu tiên thủ tục kế toán gọn 100% hóa đơn VAT nội địa:** Chọn **Option 2 (100% Vietmap)** — chỉ `~45.000 – 65.000 đ/xe/tháng`, 1 hợp đồng Vietmap duy nhất.
> - **Nếu khách hàng cần dự báo kẹt xe Google chính xác vào giờ cao điểm sáng/chiều:** Chọn **Option 3 (Vietmap + Google Giờ cao điểm)** — nhờ bỏ `Routes Pro` chuyển sang gói `TRAFFIC_AWARE` tiêu chuẩn (`10.000 lượt/tháng miễn phí`), ở quy mô **30 xe không tốn thêm đồng nào cho Google**, ở quy mô **100 xe chỉ chênh thêm ~550.000 đ/tháng so với thuần Vietmap** (tiết kiệm **~74% – 75%** so với dùng thuần Google Maps!).

---

## 5. Tổng Hợp Toàn Bộ Chi Phí Hạ Tầng Cloud & Phí Liên Quan Hàng Tháng (TCO)

| STT | Hạng mục Hạ tầng / Vận hành liên quan | Quy mô `30 – 100 Xe` | Quy mô `300 – 500 Xe` | Ghi chú kỹ thuật & Tối ưu chi phí trong NORI |
| :-: | :--- | :---: | :---: | :--- |
| **1** | **API Server & WebSocket Hub** *(Render Cloud — Rust Axum)* | `180.000 – 640.000 đ / tháng`<br>*($7 – $25)* | `640.000 – 2.170.000 đ / tháng`<br>*($25 – $85)* | Backend **Rust** siêu nhẹ (`< 80 MB RAM`), tiết kiệm 75% chi phí server. |
| **2** | **CSDL PostgreSQL** *(Neon Serverless Postgres)* | `0 – 485.000 đ / tháng`<br>*(Free / $19)* | `1.760.000 đ / tháng`<br>*($69 Scale)* | Tự động co giãn compute & sao lưu tức thì. |
| **3** | **Lưu trữ File & Ảnh Chat S3** *(Tự dọn sau 60 ngày)* | `0 – 80.000 đ / tháng` | `120.000 – 250.000 đ / tháng` | Cron tự xóa file quá 2 tháng & chuyển ảnh `.heic` iPhone sang `.jpg`. |
| **4** | **Web Hosting (Vercel) + Email SMTP / Push** | `0 – 660.000 đ / tháng` | `760.000 – 1.010.000 đ / tháng` | Push FCM/APNs miễn phí `0 đ`; SMTP kèm Outbox Fallback. |
| **5** | **Apple Developer / Google Play & Hộp đen GPS Xe** | `~215.000 đ / tháng`<br>*(Hộp đen xe sẵn có: 0đ)* | `~215.000 đ / tháng`<br>*(Hộp đen xe sẵn có: 0đ)* | Apple `$99/năm`; tận dụng hộp đen Bộ GTVT & SIM 4G đã gắn trên xe hợp đồng. |
| **∑1** | **TỔNG TCO — KHI CHỌN OPTION 1 (OSM + OSRM)** | **~400.000 – 2.080.000 đ / tháng** | **~3.500.000 – 5.400.000 đ / tháng** | Khởi chạy ngay không tốn chi phí bản đồ. |
| **∑2** | **TỔNG TCO — KHI CHỌN OPTION 2 (100% VIETMAP)** | **~2.350.000 – 8.480.000 đ / tháng**<br>*(30 xe: ~2,35tr · 100 xe: ~8,48tr)* | **~19.300.000 – 27.900.000 đ / tháng**<br>*(300 xe: ~19,3tr · 500 xe: ~27,9tr)* | 100% hóa đơn VAT nội địa cho chi phí bản đồ. |
| **∑3** | **TỔNG TCO — KHI CHỌN OPTION 3 (VIETMAP + GOOGLE CAO ĐIỂM)** | **~2.150.000 – 9.030.000 đ / tháng**<br>*(30 xe: ~2,15tr · 100 xe: ~9,03tr)* | **~24.850.000 – 38.280.000 đ / tháng**<br>*(300 xe: ~24,85tr · 500 xe: ~38,28tr)* | Toàn diện cả Cloud + Bản đồ VN + Tránh kẹt xe Google giờ cao điểm (~75k–90k đ/xe/tháng tổng cộng). |

> **Tham chiếu Triển khai Hạ tầng Thuần AWS (`ap-southeast-1` Singapore):** Xem báo cáo bóc tách chi tiết chi phí thuê **Server (`EC2 Graviton / ECS Fargate + ALB`)**, **Database (`Amazon RDS for PostgreSQL 16` Single-AZ / Multi-AZ)**, **Web/PWA Hosting (`Amazon S3 + CloudFront CDN`)** và giải pháp lấy **100% Hóa đơn đỏ VAT** qua đối tác AWS tại Việt Nam tại tệp **[AWS_PRODUCTION_COST_ESTIMATION.md](./AWS_PRODUCTION_COST_ESTIMATION.md)**.
