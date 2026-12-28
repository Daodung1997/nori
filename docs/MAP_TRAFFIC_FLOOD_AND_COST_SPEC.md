# Đặc Tả Kỹ Thuật & Báo Cáo Đánh Giá Chi Phí: Định Vị Xe (GPS), Dự Báo Tắc Đường / Ngập Úng Tự Động & Lộ Trình Tối Ưu Cho Ô Tô

> **Mục đích tài liệu:** Tài liệu này phục vụ **Báo cáo Khách hàng & Hội đồng Quản trị dự án NORI**, giải trình rõ cơ chế lấy vị trí xe hiện tại, kiến trúc cấu hình chuyển đổi linh hoạt giữa **Option 1 (Giữ nguyên miễn phí — OSM + OSRM)** và **Option 2 (Phương án 3 Hybrid Thông minh — Vietmap + Google Routes + TomTom Traffic Incidents)** ngay trên màn hình quản trị Web Admin (`/map-settings`), kèm bảng dự toán chi phí vận hành hàng tháng chi tiết từ **30 xe đến 500 xe** và toàn bộ chi phí hạ tầng liên quan.

---

## 1. Cấu Hình Chuyển Đổi Trên Nghiệp Vụ Web Admin (`/map-settings`)

Hệ thống NORI đã tích hợp sẵn phân hệ **Cấu hình Bản đồ, GPS & Giao thông** dành cho Quản trị viên (`R01`) tại đường dẫn `/map-settings` (Menu **Quản trị ▾ → 🧭 Cấu hình Bản đồ, GPS & Giao thông**), đồng bộ thời gian thực qua API `GET / PUT /api/v1/map-engine/settings` và công cụ kiểm thử lộ trình trực tiếp `POST /api/v1/map-engine/test-route`.

| Chế độ cấu hình (`mode`) | Tên hiển thị trên Web Admin | Nguồn dữ liệu Bản đồ, Định tuyến & Giao thông | Chi phí API Bản đồ |
| :--- | :--- | :--- | :---: |
| **`LEGACY_OSM_OSRM`** *(Mặc định)* | **Option 1 — Giữ nguyên như hiện tại** | OpenStreetMap + OSRM / Valhalla Car Routing + GPS App Lái xe & Nội suy bám đường | **0 VNĐ / tháng** |
| **`HYBRID_SMART_PA3`** *(Khuyến nghị thương mại)* | **Option 2 — Phương án 3 Hybrid Thông minh** | **Vietmap Platform** (Bản đồ, địa chỉ VN, giờ thường) + **Google Routes v2** (Tắc đường giờ cao điểm / sự cố) + **TomTom Incidents v5** (Quét điểm ngập úng / cấm đường tự động) | **~83.000 – 112.000 VNĐ / xe / tháng** |

> **Cơ chế An toàn Không Gián Đoạn (Zero-Downtime Fallback):** Ngay cả khi Admin bật `Option 2 (HYBRID_SMART_PA3)` nhưng chưa nạp API Key thương mại (hoặc khóa API hết hạn mức trong tháng), Backend Rust tự động chuyển luồng mượt về `OSRM Car Profile (Option 1)` để đảm bảo hoạt động điều phối xe không bao giờ bị đứt quãng.

---

## 2. Giải Trình Kỹ Thuật: Hiện Tại Hệ Thống Đang Lấy Vị Trí Xe Như Thế Nào? (Option 1)

Trong chế độ **Option 1 (`LEGACY_OSM_OSRM`)**, hệ thống **không tốn phí thuê bao bản đồ hàng tháng (`0 VNĐ/tháng`)** và thu thập, hiển thị vị trí xe ô tô thông qua **2 lớp kết hợp**:

### 2.1. Lớp 1 — Thu thập tọa độ GPS thực từ phần cứng điện thoại trên App Lái xe (`NORI Partner`)
Ứng dụng Lái xe truy xuất trực tiếp chip định vị phần cứng của thiết bị (`CLLocationManager` trên iOS, `FusedLocationProvider` / `Geolocator` trên Android, và chuẩn W3C Geolocation trên trình duyệt PWA) để gửi tọa độ `(latitude, longitude)` thực tế về Rust API Server tại **4 sự kiện nghiệp vụ**:

1. **Khi Tài xế Check-in nhận ca buổi sáng (`POST /api/v1/operations/driver-checkins`):**
   - Ghi nhận đồng thời **Vị trí GPS của App Tài xế** (`app_lat`, `app_lng`, `app_address`) và **Vị trí GPS của Xe khi nhận ca** (`vehicle_lat`, `vehicle_lng`, `vehicle_address`), hiển thị trực tiếp trạng thái đã/chưa check-in trên Lưới lịch 30 ngày của Web Admin.
2. **Khi Tài xế bấm chuyển bước hành trình 1 chiều (`PATCH /api/v1/bookings/{id}`):**
   - Tại các mốc `WAITING → PICKUP (Đang đi đón) → ONBOARD (Khách đã lên xe) → DONE (Hoàn thành)`, ứng dụng chốt tọa độ GPS thực để tính toán quãng đường phục vụ thực tế (`actual_km`) phục vụ đối soát phụ thu vượt Km cuối tháng.
3. **Đẩy vị trí GPS trực tiếp trong chuyến đi (`POST /api/v1/vehicles/{id}/gps` & nút `🔄 Cập nhật GPS`):**
   - Cập nhật tọa độ hiện tại của xe vào bảng `vehicles` và phát sự kiện WebSocket `StateSynced` tức thì sang màn hình theo dõi của Khách hàng và Tổ điều phối.
   - **Tự động báo xe sắp đến:** Khi khoảng cách đường chim bay Haversine từ GPS xe tới điểm đón `<= 1.6 km` (~3 phút di chuyển), Backend tự động bắn thông báo đẩy `VEHICLE_ARRIVING` cho Khách hàng chuẩn bị ra sảnh.
4. **Quét vị trí phục vụ Cảnh báo buổi sáng (`00:00` và mỗi `15 phút` từ `05:00` đến `23:45`):**
   - Hệ thống đối chiếu vị trí GPS xe hiện tại với điểm đón đầu tiên trong ngày để phát hiện sớm trường hợp tài xế chưa di chuyển / nguy cơ ngủ quên và gom nhóm cảnh báo cho Tổ điều phối tại `/morning-alerts`.

### 2.2. Lớp 2 — Nội suy bám đường bộ mượt mà (Road-Snapped Polyline Interpolation) & Định tuyến OSRM/Valhalla
- Khi có điểm đón A và điểm trả B, hệ thống truy vấn động cơ định tuyến đường bộ ô tô mã nguồn mở **OSRM / Valhalla (`driving` profile)** để lấy **2 phương án lộ trình thực tế** (*Tuyến Tối ưu* và *Tuyến Thay thế 2*) kèm chuỗi tọa độ bám đường (`polyline`), số Km đường bộ và thời gian chạy xe tiêu chuẩn.
- Giữa các lần điện thoại tài xế cập nhật GPS, Widget Bản đồ trên App Khách hàng nội suy mượt vị trí biểu tượng xe ô tô trượt dọc theo đúng từng khúc cua của chuỗi `polyline` đường bộ (thay vì nhảy giật cục theo đường chim bay), giúp trải nghiệm quan sát mượt mà đồng thời tiết kiệm pin 4G cho điện thoại tài xế.

### 2.3. Đánh giá Ưu điểm & Giới hạn của Option 1
- **Ưu điểm:** Chi phí vận hành bản đồ **`0 VNĐ/tháng`** bất kể quy mô 30 xe hay 500 xe; đáp ứng rất tốt nghiệp vụ xe hợp đồng đưa đón chuyên gia theo tuyến cố định quen thuộc (Nội thành Hà Nội ↔ KCN Thăng Long, Bắc Ninh, Hải Phòng, Hà Nam).
- **Giới hạn:**
  1. **Không có dữ liệu tắc đường thời gian thực (Live Traffic):** Thời gian dự kiến (ETA) tính theo vận tốc chuẩn của cấp đường (`maxspeed`), chưa tự cộng thêm số phút kẹt xe vào giờ cao điểm.
  2. **Không có dữ liệu ngập úng / cấm đường tự động:** Bản đồ mở không có cảm biến sự cố thời tiết/ngập nước theo thời gian thực.
  3. **Phụ thuộc điện thoại Tài xế:** Nếu tài xế tắt hẳn ứng dụng hoặc điện thoại sập nguồn khi chưa gắn hộp đen OBD-II, vị trí GPS sẽ giữ ở mốc cập nhật gần nhất.

---

## 3. Kiến Trúc Option 2 — Phương Án 3 Hybrid Thông Minh (`HYBRID_SMART_PA3`)

Để giải quyết triệt để **3 bài toán nâng cao** theo yêu cầu vận hành đội xe chuyên nghiệp — **(1) Vị trí xe chính xác liên tục**, **(2) Nhận diện điểm tắc đường & ngập úng hoàn toàn tự động từ API bản đồ (không cần tài xế bấm báo tay)**, và **(3) Đề xuất đường đi tối ưu cho ô tô với chi phí thấp hơn 65%–70% so với dùng thuần Google Maps** — hệ thống thiết kế kiến trúc **Hybrid 3 Tầng**:

```mermaid
flowchart LR
    subgraph Vehicle["1. NGUỒN VỊ TRÍ XE (GPS)"]
        APP["📱 GPS App Lái xe\n(Check-in, 3 bước chuyến, Live GPS)"]
        OBD["📟 Hộp đen GPS Hợp chuẩn Bộ GTVT\n(OBD-II 10–15s/lần — Tùy chọn)"]
    end

    subgraph Engine["2. BỘ ĐIỀU PHỐI BẢN ĐỒ THÔNG MINH (RUST API /map-engine)"]
        GUARD["🛡️ Cost Guardrails\n• Cache lộ trình 5 phút\n• Ngưỡng dịch chuyển >= 200m"]
        FLOOD["🌊 Tầng Sự cố & Ngập úng\nTomTom Traffic Incidents API v5\nQuét bbox vùng 5 phút/lần (0 VNĐ)"]
        NORM["🗺️ Giờ thường & Nền bản đồ VN\nVietmap Platform API\n(~30 – 42.5 VNĐ/request)"]
        PEAK["🚦 Giờ cao điểm / Khi có Ngập & Tắc\nGoogle Routes API v2\nTRAFFIC_AWARE_OPTIMAL (~204–255 VNĐ/req)"]
    end

    subgraph Output["3. KẾT QUẢ ĐIỀU PHỐI & HIỂN THỊ"]
        UI["🖥️ Web Admin + 📱 2 Mobile Apps\n• Cảnh báo tuyến ngập (iconCategory=11)\n• Độ trễ kẹt xe (+phút) & dải màu Đỏ/Cam/Xanh\n• Tự động bẻ sang lộ trình tránh tắc/ngập"]
    end

    APP --> GUARD
    OBD -.-> GUARD
    FLOOD --> GUARD
    GUARD -->|"Ngoài giờ cao điểm & không có sự cố"| NORM
    GUARD -->|"06:30–09:00, 16:30–19:30 hoặc có Ngập/Tắc"| PEAK
    NORM --> UI
    PEAK --> UI
    FLOOD --> UI
```

### 3.1. Vai trò chi tiết của từng thành phần trong Option 2
1. **Vietmap Platform API (Gánh ~75%–80% lưu lượng thường nhật với chi phí nội địa thấp):**
   - Cung cấp bản đồ nền chuẩn hành chính Việt Nam, dữ liệu giới hạn tốc độ ô tô từng cung đường, tìm kiếm địa chỉ tiếng Việt / cổng nhà máy KCN cực chuẩn và định tuyến ô tô (`vehicle=car`) ngoài khung giờ cao điểm.
   - Hợp đồng pháp nhân Việt Nam, thanh toán VNĐ, **xuất hóa đơn GTGT (VAT) hợp lệ 100%**.
2. **Google Routes API v2 — `Compute Routes Pro` (Chỉ kích hoạt thông minh ~20%–25% lưu lượng trọng yếu):**
   - Tự động bật trong **khung giờ cao điểm** (`06:30–09:00` và `16:30–19:30`, Admin chỉnh được trên `/map-settings`) hoặc **ngay khi TomTom phát hiện sự cố ngập/cấm đường/tai nạn** trên hành lang chuyến đi.
   - Tham số `routingPreference = TRAFFIC_AWARE_OPTIMAL` + `extraComputations = [TRAFFIC_ON_POLYLINE]` lấy trực tiếp mật độ phương tiện thời gian thực từ hàng triệu thiết bị Android/iOS trên đường, trả về độ trễ tắc đường chính xác tới từng phút (`duration - staticDuration`), phân đoạn màu kẹt xe (`NORMAL` / `SLOW` / `TRAFFIC_JAM`) và tự động chọn lộ trình vòng tránh kẹt xe nhanh nhất cho ô tô.
3. **TomTom Traffic Incidents API v5 (Tự động phát hiện Ngập úng & Cấm đường với chi phí `0 VNĐ/tháng`):**
   - Hệ thống **không gọi theo từng xe** mà Backend Rust quét định kỳ **5 phút/lần theo khung tọa độ vùng (`bbox`)** cho toàn cụm vận hành (ví dụ: Vùng 1 Hà Nội – Nội Bài, Vùng 2 Hải Phòng, Vùng 3 Bắc Ninh – Hưng Yên = `3 vùng × 288 lần/ngày = 864 request/ngày`, thấp hơn nhiều so với hạn mức miễn phí **`2.500 request/ngày`** của TomTom).
   - Tự động lọc mã sự cố chuẩn hóa từ API:
     - `iconCategory = 11`: **Ngập lụt / Ngập úng mặt đường (`Flooding`)**
     - `iconCategory = 8`: **Đóng đường / Cấm đường (`Road Closed`)**
     - `iconCategory = 6`: **Ùn tắc giao thông nghiêm trọng (`Traffic Jam`)**
     - `iconCategory = 1`: **Tai nạn giao thông (`Accident`)**
     - `iconCategory = 10`: **Mưa lớn cản trở tầm nhìn (`Rain`)**
4. **Hỗ trợ tích hợp Hộp đen GPS Hợp chuẩn Bộ GTVT (`OBD_BLACKBOX_HYBRID`) & Liên kết từng Xe trong Quản lý Xe (`/vehicles`):**
   - Theo quy định tại Việt Nam, xe ô tô kinh doanh vận tải hợp đồng đều đã lắp sẵn thiết bị giám sát hành trình hợp chuẩn (Bình Anh, Vietmap Motrak, Viettel vTracking...).
   - Trên **Form Đăng ký / Chỉnh sửa Xe (`VehicleFormModal.vue`)**, mỗi phương tiện được bổ sung cụm **"Liên kết Định vị GPS & Cấu hình Dẫn đường Ô tô"**:
     - `gps_provider`: Chọn `APP_ONLY` (mặc định dùng GPS App Tài xế — tự ẩn gọn ô IMEI) hoặc chọn hãng hộp đen riêng cho từng xe (`VIETMAP_MOTRAK`, `BINH_ANH_BAGPS`, `VIETTEL_VTRACKING`, `OTHER_OBD`) để quản lý đội xe hỗn hợp nhiều hãng.
     - `gps_device_id` (`UNIQUE`): Mã thiết bị / Số IMEI hộp đen giúp khóa liên kết **1–1 chính xác tuyệt đối** qua endpoint `POST /api/v1/vehicles/obd-telemetry` (không lo lệch định dạng dấu chấm/gạch trên biển số), kèm `gps_sim_note` ghi chú SIM 4G/hạn cước hộp đen và hiển thị trực tiếp trạng thái `🟢 Hộp đen Live` / `🟠 Chờ sóng` / `📱 GPS App Tài xế` trên bảng `/vehicles`.
     - `routing_profile` *(Tự động gợi ý theo số chỗ & dòng xe)*: Phân biệt `CAR_LOW_SEDAN` (Sedan 4–5 chỗ gầm thấp — ưu tiên cảnh báo & né ngập cao nhất), `CAR_SUV_MPV` (SUV/MPV 7–9 chỗ gầm cao), `MINIBUS_16` (Minibus 16 chỗ — lưu ý cầu vượt giới hạn 2.2m) và `COACH_29_45` (Xe khách 29–45 chỗ — áp dụng luật cấm xe khách theo giờ) cùng cờ `allow_toll_highway` (`avoidTolls` trên Google Routes & Vietmap).
5. **Hai chốt chặn tiết kiệm chi phí tự động (Cost Guardrails):**
   - **Cache lộ trình 5 phút (`cache_ttl_seconds = 300`):** Nhiều chuyên gia cùng đi tuyến *Đào Tấn → KCN Thăng Long* trong cùng khung giờ sẽ dùng chung kết quả định tuyến bộ nhớ đệm, cắt giảm `40%–65%` lượt gọi API trùng lặp.
   - **Ngưỡng dịch chuyển Cảnh báo sáng 200m (`morning_alert_min_move_meters = 200`):** Khi chạy quét cảnh báo sáng 15 phút/lần từ `05:00`, nếu xe vẫn đỗ nguyên tại bãi (`dịch chuyển < 200m`), hệ thống giữ nguyên ETA đã tính mà không gọi lại API tính phí, tiết kiệm trên `80%` chi phí quét nền.

---

## 4. Biểu Giá Niêm Yết Của Các Nhà Cung Cấp API Bản Đồ (Cập Nhật 2026)

| Nhà cung cấp & Hạng mục API | Hạn mức miễn phí (Free Tier) | Đơn giá thương mại theo bậc lưu lượng | Pháp lý thanh toán & Thuế tại Việt Nam |
| :--- | :--- | :--- | :--- |
| **OpenStreetMap + OSRM / Valhalla** *(Option 1)* | Không giới hạn (hoặc Self-host Docker OSRM Vietnam ~1.5 GB RAM) | **0 VNĐ / request** | Miễn phí hoàn toàn. |
| **Vietmap Platform API** *(Tiles, Autocomplete, Car Route)*<br>• `1 Autocomplete = 1 Trans`<br>• `25 Map Tiles = 1 Trans`<br>• `1 Car Route (2–4 điểm) = 1 Trans` | Tặng **60.000 Transactions** khởi tạo (~3.000.000 VNĐ) | • Gói cơ bản: **~50 VNĐ / trans**<br>• Nạp trước (`-15%`): **~42,5 VNĐ / trans**<br>• Bậc `150k – 750k trans/tháng`: **~32 – 35 VNĐ / trans**<br>• Bậc `> 750k trans/tháng`: **~28 – 30 VNĐ / trans** | Thanh toán **VNĐ**, hợp đồng trong nước, **xuất hóa đơn đỏ VAT đầy đủ**. |
| **Google Routes API v2 (`Compute Routes Pro`)**<br>*(Có `TRAFFIC_AWARE_OPTIMAL` & `TRAFFIC_ON_POLYLINE`)* | Miễn phí **5.000 requests / tháng** đầu tiên cho SKU Pro | • `0 – 100.000 req/tháng`: **$10,00 / 1.000 req** (~**255 VNĐ/req**)<br>• `100.001 – 500.000 req/tháng`: **$8,00 / 1.000 req** (~**204 VNĐ/req**) | Thanh toán thẻ Visa/Mastercard quốc tế (**+2,5% phí ngoại tệ**) & **~10% Thuế nhà thầu (FCT)** khi hạch toán chi phí doanh nghiệp. *(Hoặc mua qua đại lý Google Cloud VN +5–10% phí dịch vụ để lấy VAT)*. |
| **Google Dynamic Maps + Places Autocomplete** *(Nếu dùng thuần Google 100%)* | Miễn phí **10.000 lượt tải map/tháng** | • Dynamic Map Load: **$7,00 / 1.000 loads** (~**178 VNĐ/lượt mở**)<br>• Autocomplete: **$2,83 / 1.000 req** (~**72 VNĐ/req**) | Như trên (chi phí tăng rất nhanh nếu mở bản đồ liên tục trên Web Admin & 2 App). |
| **TomTom Traffic Incidents API v5** *(Quét Ngập úng `iconCategory=11`, Cấm đường, Tai nạn)* | Miễn phí **2.500 requests / ngày** (**75.000 req / tháng**) | • Quét `3 vùng × 288 lần/ngày = 864 req/ngày` → **0 VNĐ / tháng**<br>• Vượt ngưỡng (nếu quét 15 tỉnh): `$0,50 / 1.000 req` (~13 VNĐ/req) | Nằm trọn trong gói Free Tier thương mại của TomTom (`0 VNĐ/tháng` cho mọi quy mô số lượng xe). |

*(Tỷ giá quy đổi tham chiếu dự toán: `1 USD = 25.500 VNĐ`; giả định vận hành thực tế: `26 ngày/tháng`, trung bình `3,5 chuyến/xe/ngày ≈ 90 chuyến/xe/tháng`, đã bật Cache lộ trình 5 phút và Ngưỡng quét cảnh báo sáng 200m).*

---

## 5. Bảng Dự Toán Chi Phí Bản Đồ Hàng Tháng Theo Quy Mô Đội Xe (`30 → 500 Xe`)

| Quy mô đội xe | Số chuyến ước tính / tháng | Option 1: Giữ nguyên (OSM + OSRM) | Phương án tham chiếu A: Thuần Vietmap 100% *(Không có kẹt xe Google)* | **Option 2: Phương án 3 Hybrid Thông minh (Vietmap + Google Giờ cao điểm + TomTom Ngập)** *(Khuyến nghị)* | Phương án tham chiếu B: Thuần Google Maps & Routes Pro 100% *(Đã gồm phí thẻ & FCT)* |
| :-: | :-: | :-: | :-: | :-: | :-: |
| **30 Xe** | ~2.700 chuyến | **0 VNĐ** | ~1.950.000 VNĐ<br>*(~65.000 đ/xe)* | **~2.500.000 VNĐ / tháng**<br>*(~83.000 đ / xe / tháng)* | ~7.600.000 VNĐ<br>*(~253.000 đ/xe)* |
| **100 Xe** | ~9.000 chuyến | **0 VNĐ** | ~6.400.000 VNĐ<br>*(~64.000 đ/xe)* | **~11.200.000 VNĐ / tháng**<br>*(~112.000 đ / xe / tháng)* | ~32.100.000 VNĐ<br>*(~321.000 đ/xe)* |
| **300 Xe** | ~27.000 chuyến | **0 VNĐ** | ~15.800.000 VNĐ<br>*(~53.000 đ/xe)* | **~29.500.000 VNĐ / tháng**<br>*(~98.000 đ / xe / tháng)* | ~93.000.000 VNĐ<br>*(~310.000 đ/xe)* |
| **500 Xe** | ~45.000 chuyến | **0 VNĐ** | ~22.500.000 VNĐ<br>*(~45.000 đ/xe)* | **~46.000.000 VNĐ / tháng**<br>*(~92.000 đ / xe / tháng)* | ~152.000.000 VNĐ<br>*(~304.000 đ/xe)* |

> **Nhận xét hiệu quả kinh tế cho Khách hàng:**
> - Ở quy mô **30 xe**, nhờ tận dụng trọn vẹn `5.000 request` miễn phí đầu tháng của Google Routes Pro và `75.000 request` miễn phí của TomTom Incidents, **Option 2 chỉ tốn ~2,5 triệu VNĐ/tháng** (chỉ nhỉnh hơn thuần Vietmap ~550.000 đ/tháng nhưng có đầy đủ dự báo tắc đường Google giờ cao điểm và cảnh báo ngập úng tự động).
> - Ở quy mô lớn **100 – 500 xe**, **Option 2 tiết kiệm từ 65% đến 70% chi phí hàng tháng** so với việc dùng thuần Google Maps (tiết kiệm **~250 triệu VNĐ/năm** ở quy mô 100 xe và **> 1,27 tỷ VNĐ/năm** ở quy mô 500 xe), trong khi chất lượng tránh tắc/ngập giờ cao điểm tương đương 100%.

---

## 6. Thống Kê Toàn Bộ Chi Phí Hạ Tầng & Phí Liên Quan Khi Vận Hành Hệ Thống Điều Phối

Để khách hàng có bức tranh ngân sách tổng thể (TCO — *Total Cost of Ownership*) minh bạch nhất, bảng dưới đây liệt kê toàn bộ các khoản phí hạ tầng Cloud và vận hành liên quan ngoài phí API bản đồ:

| STT | Hạng mục Hạ tầng / Vận hành liên quan | Quy mô Nhỏ – Vừa (`30 – 100 Xe`) | Quy mô Lớn (`300 – 500 Xe`) | Ghi chú kỹ thuật & Tối ưu chi phí đã áp dụng trong NORI |
| :-: | :--- | :---: | :---: | :--- |
| **1** | **API Server & WebSocket Hub** *(Render Cloud — Rust Axum)* | `180.000 – 640.000 VNĐ / tháng`<br>*($7 Starter – $25 Standard)* | `640.000 – 2.170.000 VNĐ / tháng`<br>*($25 Standard – $85 Pro)* | Backend viết bằng **Rust** có hiệu năng rất cao và tốn cực ít RAM (`< 80 MB`), chi phí máy chủ chỉ bằng 1/4 so với Node.js/Java cùng tải. |
| **2** | **Cơ sở dữ liệu PostgreSQL** *(Neon Serverless Postgres)* | `0 – 485.000 VNĐ / tháng`<br>*(Free / $19 Launch)* | `1.760.000 VNĐ / tháng`<br>*($69 Scale + Point-in-time Backup)* | Hỗ trợ tự động co giãn compute và sao lưu tức thì. |
| **3** | **Lưu trữ File & Ảnh Chat S3** *(AWS S3 / Cloudflare R2 / Neon Storage)* | `0 – 80.000 VNĐ / tháng` | `120.000 – 250.000 VNĐ / tháng` | Hệ thống đã có **Cron tự động xóa file đính kèm chat cũ quá 60 ngày (2 tháng)** và tự chuyển ảnh `.heic` sang `.jpg` nén gọn nên dung lượng S3 không bao giờ phình to. |
| **4** | **Hosting Web Admin & 2 Web App Demo** *(Vercel)* | `0 – 510.000 VNĐ / tháng`<br>*(Hobby / $20 Pro)* | `510.000 VNĐ / tháng`<br>*($20 Pro)* | Tải tĩnh qua CDN toàn cầu tốc độ cao. |
| **5** | **Email Thông báo & Push Notification** *(FCM / APNs + SMTP Resend/SES)* | `0 – 150.000 VNĐ / tháng` | `250.000 – 500.000 VNĐ / tháng` | Push FCM/APNs miễn phí `0 đ`; Email dưới 3.000–50.000 mail/tháng kèm cơ chế **Outbox Fallback** không làm lỗi luồng điều phối khi hết quota. |
| **6** | **Tài khoản Phát hành Ứng dụng Di động** *(Apple Developer & Google Play)* | `~215.000 VNĐ / tháng`<br>*($99/năm Apple; $25 một lần Google)* | `~215.000 VNĐ / tháng`<br>*($99/năm Apple)* | Hỗ trợ phát hành nội bộ nhanh qua **DeployGate / TestFlight / Enterprise IPA** và file **APK Android**. |
| **7** | **Hộp đen GPS Hợp chuẩn & SIM 4G trên Xe** *(Chi phí viễn thông đầu xe)* | *Tận dụng hộp đen sẵn có (`0 đ` phát sinh)*<br>*(Hoặc 70.000–100.000 đ/xe/tháng nếu thuê mới)* | *Tận dụng hộp đen sẵn có (`0 đ` phát sinh)* | Xe hợp đồng kinh doanh tại VN bắt buộc đã có hộp đen Bộ GTVT & SIM 4G tài xế; hệ thống chỉ đọc lại luồng API nên không tốn phí lắp mới. |
| **∑A** | **TỔNG CHI PHÍ VẬN HÀNH KHI CHỌN OPTION 1** *(Bản đồ Miễn phí)* | **~400.000 – 2.080.000 VNĐ / tháng** | **~3.500.000 – 5.400.000 VNĐ / tháng** | Chi phí cực kỳ tiết kiệm để vận hành chính thức ngay lập tức. |
| **∑B** | **TỔNG CHI PHÍ VẬN HÀNH KHI CHỌN OPTION 2** *(Đã gồm Hybrid Bản đồ + Tắc/Ngập)* | **~2.900.000 – 13.280.000 VNĐ / tháng**<br>*(30 xe: ~2,9tr · 100 xe: ~13,3tr)* | **~33.000.000 – 51.400.000 VNĐ / tháng**<br>*(300 xe: ~33tr · 500 xe: ~51,4tr)* | Toàn diện cả Cloud + Định vị + Tự động tránh tắc đường & ngập úng giờ cao điểm (~100.000 – 130.000 đ/xe/tháng tổng cộng). |

---

## 7. Hướng Dẫn Sử Dụng & Lộ Trình Khuyến Nghị Đề Xuất Khách Hàng

1. **Giai đoạn Vận hành Ban đầu / Chạy thử nghiệm thực tế (`1 – 30 xe`):**
   - Để nguyên cấu hình mặc định **`Option 1 (LEGACY_OSM_OSRM — 0 VNĐ/tháng)`** để vận hành toàn bộ quy trình điều phối, check-in sáng, đối soát Km và chat dịch 3 bên mà không phát sinh chi phí bản đồ.
   - Khi muốn trải nghiệm thử tính năng báo tắc/ngập tự động, đăng ký gói Free Tier của **Vietmap** (`60.000 trans` tặng sẵn), **Google Cloud** (`5.000 Routes Pro/tháng` miễn phí) và **TomTom** (`2.500 req/ngày` miễn phí), nhập 3 khóa API vào trang **`/map-settings`** và bấm chuyển sang **`Option 2`** — ở quy mô dưới 20–25 xe chạy giờ cao điểm, tổng phí thực trả gần như vẫn bằng **`0 – 1,5 triệu VNĐ/tháng`**.
2. **Giai đoạn Mở rộng Đội xe Thương mại (`50 – 500 xe`):**
   - Duy trì **`Option 2 (HYBRID_SMART_PA3)`**, ký gói trả trước Vietmap (`-15%`, nhận hóa đơn VAT) kết hợp Google Routes giờ cao điểm và kết nối đồng bộ API Hộp đen GPS hợp chuẩn (`OBD_BLACKBOX_HYBRID`) để đạt độ tin cậy điều phối cao nhất với mức chi phí tối ưu chỉ **~92.000 – 112.000 VNĐ/xe/tháng**.
