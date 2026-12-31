# Phân Tích Nghiệp Vụ 53 Tab `SPEC-BUS SUPPORT.xlsx`, Đánh Giá UI, Thiết Kế Database (ERD) & Kiến Trúc Rust API Server

Tài liệu này tổng hợp kết quả đọc và đối chiếu toàn bộ **53 tab** của [SPEC-BUS SUPPORT.xlsx](file:///home/dungdao/Documents/Base%20Clone%20AI/VnDriverZ/docs/SPEC-BUS%20SUPPORT.xlsx), đánh giá chéo với **37 màn hình giao diện** đã xây dựng (`web-admin/`, `customer-app/`, `driver-app/`), thiết kế lược đồ CSDL quan hệ chuẩn hóa kèm biểu đồ quan hệ dữ liệu (ERD) và đặc tả chi tiết cho **Rust API Server** ([api-server](file:///home/dungdao/Documents/Base%20Clone%20AI/VnDriverZ/api-server)).

> [!IMPORTANT]
> Toàn bộ thiết kế Database và Rust Backend tuân thủ tuyệt đối 12 quy tắc nghiệp vụ (`BR-AUTH-01` → `BR-FLEET-01`), 5 vai trò (`R01`–`R05`), 51 mã thông báo đa ngôn ngữ (`02_MESSAGES`), 7 mẫu Email đơn ngữ (`06_EMAIL_TEMPLATES`) và giải quyết triệt để cả 4 điểm mở (`Q-01`–`Q-04` tại `05_OPEN_ISSUES`) bằng cơ chế cấu hình động.

---

## 1. Phân Tích Tổng Hợp 53 Tab Trong `SPEC-BUS SUPPORT.xlsx`

### 1.1. Cấu trúc 53 Tab đã rà soát
| Nhóm Tab | Số lượng | Danh sách Tab | Nội dung cốt lõi trích xuất |
| :--- | :---: | :--- | :--- |
| **Quản trị & Quy ước** | 4 | `README`, `00_INDEX`, `91_DESIGN_TOKENS`, `99_CHANGE_LOG`, (+2 tab mẫu `10_FLOW_TEMPLATE`, `SCR_TEMPLATE`) | Quy ước chuẩn K3, lộ trình Phase 1 (36 màn hình chức năng + 1 Hub = 37 màn), lịch sử tiến hóa từ v0.1 (14 màn) lên v0.2 (tách 3 phân hệ độc lập, 5 vai trò, đa chi nhánh động). |
| **Danh mục & Quy tắc dùng chung** | 6 | `00_FUNCTION_LIST`, `01_COMMON_UI`, `02_MESSAGES`, `03_BUSINESS_RULES`, `04_ROLES`, `05_OPEN_ISSUES`, `06_EMAIL_TEMPLATES` | 27 chức năng (`F-001..F-028`), 12 thành phần UI chung (trong đó có `COMMON-SELECT-SEARCH`, `COMMON-PAGINATION`, `COMMON-WEB-NOTIF`), 51 Message ID (`VI/JA/EN`), 12 Business Rules, 5 Roles, 4 Open Issues, 7 Email Templates. |
| **Luồng nghiệp vụ xuyên phân hệ** | 4 | `10_FLOW-SALES`, `10_FLOW-CORP`, `10_FLOW-DISP`, `10_FLOW-TRIP` | 4 luồng E2E khép kín giữa Web Admin (`R01`), Quản lý KH DN (`R03`), Nhân viên/Khách lẻ (`R04/R05`) và Tài xế (`R02`). |
| **Đặc tả màn hình Web Admin** | 19 | `SCR_WEB_001`..`004`, `006`..`008`, `009-1`, `009-2`, `010`..`019` | Lưu ý `SCR_WEB_005` (Hàng chờ chưa xếp xe ở bản nháp cũ) đã được hợp nhất thành **Tab 2: Đơn nháp** ngay trên `SCR_WEB_004` theo `99_CHANGE_LOG` & `SCR_WEB_004`. |
| **Đặc tả màn hình Customer App** | 10 | `SCR_CUS_001`..`SCR_CUS_010` | Xác thực độc lập, tự đăng ký `R04`/`R05`, theo dõi GPS, báo lịch Monthly Off, gửi yêu cầu đặt xe, lịch sử Km vượt, phê duyệt 2 lớp `R03`, Chat 3 bên. |
| **Đặc tả màn hình Driver App** | 7 | `SCR_DRV_001`..`SCR_DRV_007` | Xác thực tài xế (không tự đăng ký), nhận ca nối chuyến `+`, 3 bước tiến trình 1 chiều kích hoạt GPS tự động, xem tổng hợp Km GPS trong ngày, Chat 3 bên. |

### 1.2. Ma trận 12 Quy tắc nghiệp vụ cốt lõi (`03_BUSINESS_RULES`) → Ràng buộc Backend & DB
1. **`BR-AUTH-01` (Định danh duy nhất toàn cục & Bảo mật OTP/Password)**:
   - **Không trùng lặp liên phân hệ**: `login_id` (`MSG-WEB-E07`), `phone` (`MSG-WEB-E04`) và `email` (`MSG-WEB-E06`) phải **duy nhất trên toàn hệ thống** (không được trùng giữa Admin `R01`, Tài xế `R02` và Khách hàng `R03/R04/R05`). → **Giải pháp DB**: Thiết kế bảng định danh gốc hợp nhất `accounts` với `UNIQUE INDEX` trên `login_id`, `phone`, `email`.
   - **Tách biệt hoàn toàn 3 cổng đăng nhập**: Endpoint `/auth/web/login` chỉ cho phép `R01`; `/auth/driver/login` chỉ cho phép `R02`; `/auth/customer/login` chỉ cho phép `R03/R04/R05` (nếu `status = PENDING` trả về `MSG-AUTH-E03`, nếu `LOCKED` từ chối).
   - **Chuẩn mật khẩu Mức 1**: 8–64 ký tự, không khoảng trắng, có ít nhất 1 chữ cái và 1 chữ số (`MSG-AUTH-E05`), băm bằng `Argon2id`.
   - **Chính sách OTP thương mại**: 6 chữ số, hiệu lực mặc định **5 phút**, cooldown gửi lại **60 giây**, **tự vô hiệu hóa sau 5 lần nhập sai liên tiếp** hoặc khi sinh mã mới (`MSG-AUTH-E04`).
   - **Email đơn ngữ**: Mỗi email gửi ra chỉ dùng **1 ngôn ngữ duy nhất** (`VI`, `JA` hoặc `EN`) theo thứ tự ưu tiên: ngôn ngữ tài khoản người nhận → ngôn ngữ giao diện đang thao tác → `guest_lang` trên đơn khách vãng lai (`06_EMAIL_TEMPLATES`).
2. **`BR-LANG-01` (Chat 3 bên & Dịch theo khung nhìn có lưu Cache)**:
   - 3 loại phòng: `TRIP_GROUP` (Khách + Tài xế + Admin), `CUS_ADMIN` (1-1 Khách ⇄ Admin, ẩn với Tài xế), `DRV_ADMIN` (1-1 Tài xế ⇄ Admin, ẩn với Khách).
   - Lưu vĩnh viễn nội dung gốc + `orig_lang`. Tin do chính người xem gửi luôn hiển thị nguyên bản gốc; tin từ bên khác ưu tiên lấy từ bảng cache `chat_message_translations`, nếu chưa có bản dịch ở ngôn ngữ mới thì dịch lazy theo khung nhìn (20–30 tin gần nhất) và lưu cache để không tốn chi phí dịch lại.
   - Đặt tên phòng động theo góc nhìn người xem (`Web Admin` vs `Customer App` vs `Driver App`), tự thêm hậu tố `(BU)` khi chuyến có đổi tài xế thay thế.
3. **`BR-PAIR-01` (Cặp Tài xế – Xe tiêu chuẩn 1:1 & Đổi tạm BU)**:
   - Mỗi Tài xế (`driver_profiles`) có thể gắn 1 `default_vehicle_id` cố định (hoặc `NULL` đối với tài xế dự phòng BU/Spot). Khi điều phối trên `SCR_WEB_004`, chọn tài xế tự gợi ý xe mặc định nhưng cho phép ghi đè `vehicle_id` trên từng `bookings` để xử lý BU theo ngày mà không làm mất cặp cố định các ngày sau.
4. **`BR-RENT-01` (3 Mô hình thuê, Nguyên tắc 1 Hợp đồng = 1 Xe & Tự sinh lịch đầu tháng)**:
   - 3 mô hình: `FIXED` (Thuê tháng xe riêng cố định), `SHARED` (Thuê tháng xe chung phòng ban), `SPOT` (Thuê theo chuyến).
   - Nguyên tắc **1 Hợp đồng = 1 Xe** (`SCR_WEB_010/011`), hỗ trợ API `clone` hợp đồng khi khách thuê thêm xe khác thời hạn.
   - Tự động sinh lịch chạy đầu tháng với mã `CT-YYMM-XXXX` theo các thứ trong tuần (`mon..sun`) và khung giờ cố định trong khoảng `[start_date, end_date]`. Khi sửa lịch thuộc hợp đồng trên `SCR_WEB_004`, khóa không cho đổi Khách hàng & Hợp đồng. Chặn điều phối/đặt lịch ngoài thời hạn hợp đồng (`MSG-CUS-E02`) và cảnh báo hợp đồng còn `<= 30` ngày.
5. **`BR-POOL-01` (Quỹ xe thuê tháng không dùng — Monthly Off Pool)**:
   - Khách thuê tháng báo nghỉ trên `SCR_CUS_005` hoặc Admin bấm Báo nghỉ/Hủy nghỉ trên `SCR_WEB_004`.
   - Bản ghi lưu vào `monthly_off_schedules (contract_id, vehicle_id, service_date)` → lập tức giải phóng xe & tài xế khỏi kiểm tra trùng lịch ngày đó, hiển thị trên Tab 5 (Xe trống theo thời gian) và bắn thông báo thời gian thực lên Chuông Header Web (`COMMON-WEB-NOTIF`).
6. **`BR-CORP-01` (Phê duyệt 2 lớp cho Doanh nghiệp thuê xe chung)**:
   - Nhân viên `R04` đăng ký kèm `company_code` → trạng thái `PENDING` chờ `R03` cùng công ty duyệt tại `SCR_CUS_008` (`EML_CORP_001`).
   - Nhân viên `R04` gửi yêu cầu đặt xe trên `SCR_CUS_006` → trạng thái `PENDING_CORP` chờ `R03` duyệt (`EML_CORP_002`) → sau khi `R03` duyệt mới chuyển thành `DRAFT` đẩy sang `SCR_WEB_004` + Chuông thông báo để Admin xếp xe. Ngược lại `R03` và `R05` đặt xe sẽ đẩy thẳng vào `DRAFT` của Admin.
7. **`BR-BOOK-01` (Chống trùng lịch tuyệt đối & Chạy nối chuyến `+`)**:
   - Kiểm tra xung đột trên cả `vehicle_id` và `driver_id` xuyên suốt khoảng ngày `[start_date, end_date]` đối với: (a) các chuyến đã chốt khác (có cộng thời gian đệm `turnaround_buffer_minutes` — `Q-02`), (b) kỳ Bảo dưỡng/Đăng kiểm xe (`vehicle_maintenance_periods`), (c) kỳ Nghỉ phép tài xế (`driver_leave_periods`, xét cả buổi `ALL` / `AM 00:00–12:00` / `PM 12:00–23:59`). Loại trừ các chuyến có `Monthly Off` ngày đó và loại trừ `DRAFT`.
   - Cho phép cùng 1 xe/tài xế chạy nhiều chuyến nối tiếp không giao nhau trong ngày (tự gắn cờ multi-leg `+`).
8. **`BR-KM-01` (Đo Km phục vụ tự động bằng GPS & Chốt phụ thu vượt định mức)**:
   - Chỉ tính quãng đường phục vụ có khách từ bước `2. ONBOARD` đến `3. DONE` (không tính chạy rỗng bãi xe).
   - Công thức:
     $$\text{excess\_km} = \max\left(0,\ \sum \text{gps\_service\_km} - \text{daily\_km\_limit}\right), \quad \text{excess\_fee} = \text{excess\_km} \times \text{excess\_km\_rate}$$
   - Cho phép Admin điều chỉnh `adjusted_km` kèm `adjust_reason` trên `SCR_WEB_017` khi mất sóng GPS hầm/cao tốc trước khi khóa chốt (`is_settled = true`).
9. **`BR-NOTE-01` (Ghi chú phục vụ khách hàng & Chia sẻ GPS trực tiếp)**:
   - `driver_notes` lưu ở hồ sơ khách hàng (`customer_profiles`) tự động đính kèm vào mọi chuyến (kể cả tài xế chạy thay BU). Tọa độ GPS xe cập nhật theo thời gian thực lên `SCR_CUS_005` trong khung ca phục vụ.
10. **`BR-SALES-01` (4 Màu trạng thái, Quy tắc cấp mã `CT-/BK-YYMM-XXXX`, Đơn nháp & Cờ Mail `[M]`)**:
    - 4 màu: `KEEP` (Xám), `YELLOW` (Vàng thiếu thông tin), `GREEN` (Xanh đủ thông tin), `RED` (Khóa kỹ thuật Repair/Registry).
    - Chuỗi số thứ tự `XXXX` tự reset về `0001` theo từng cặp `(prefix, yymm)` của ngày bắt đầu chuyến; **giữ nguyên `booking_no`** khi nâng cấp từ `DRAFT` lên `CONFIRMED`.
    - Gửi email xác nhận `EML_DISP_001` (chuyến lẻ/xe chung/vãng lai có email) hoặc `EML_DISP_002` (chuyến cố định có đổi xe/tài xế BU) và bật cờ `[M]` (`mail_sent = true`).
11. **`BR-TRIP-01` (Sân bay, Google Maps & Chỉ thị thu tiền)**:
    - Lưu thông tin chuyến bay/ETA/bảng đón (`flight_info`), `maps_url`, và phân biệt rõ `INVOICE` (Công nợ — không thu tiền) với `CASH` (bắt buộc `cash_amount_vnd > 0`).
12. **`BR-FLEET-01` (Chi nhánh động, Ma trận Bằng lái B2–E, Đa ngoại ngữ, Nghỉ/Bảo dưỡng theo khoảng ngày & Cảnh báo Nổ máy)**:
    - Danh mục `branches` mở rộng không giới hạn; chi nhánh `INACTIVE` ẩn khỏi form tạo mới nhưng giữ nguyên lịch sử.
    - Kiểm tra hạng bằng lái bắt buộc: `B2 < C < D < D2 < E` (4–9 chỗ ≥ `B2`, 10–16 chỗ ≥ `D`, ≥ 29 chỗ bắt buộc `E`; vi phạm trả về `MSG-WEB-E02`).
    - Xe đỗ bãi `idle_days >= vehicle_idle_threshold_days` (mặc định 5 ngày — `Q-04`) bật cảnh báo xếp lịch Nổ máy (`vehicle_warmup_schedules`, không đẩy xuống App Tài xế).

### 1.3. Giải quyết dứt điểm 4 Open Issues (`05_OPEN_ISSUES`) trong Thiết kế CSDL & Rust Server
| Mã Issue | Vấn đề mở trong SPEC | Giải pháp kiến trúc trong Database & Rust API |
| :--- | :--- | :--- |
| **`Q-01`** | Tính vượt Km theo từng ngày hay bù trừ tổng Km cuối tháng? | Bảng `contracts` hỗ trợ cả 2 chế độ qua cột `km_calc_mode` (`DAILY` mặc định hoặc `MONTHLY_POOL`) + `daily_km_limit` (mặc định `100`) & `monthly_km_limit`. |
| **`Q-02`** | Thời gian đệm tối thiểu (Buffer Time) giữa 2 chuyến nối tiếp `+` của cùng 1 xe? | Cấu hình động `turnaround_buffer_minutes` trong bảng `system_configs` (hỗ trợ cấu hình `0` hoặc `30` phút mà không cần sửa code). |
| **`Q-03`** | Nhà cung cấp GPS, Dịch máy `VI⇄JA⇄EN` và Mail Server gửi `[M]`? | Thiết kế theo **Adapter Pattern (Rust Traits)**: `TranslationAdapter`, `MailerAdapter` (hỗ trợ SMTP/Mailpit & Outbox DB Log), `GpsTelemetryService`. |
| **`Q-04`** | Số ngày xe đỗ bãi tối đa trước khi nhắc Nổ máy bảo quản? | Cấu hình động `vehicle_idle_threshold_days` trong `system_configs` (mặc định `5` ngày), tự động tính từ `last_active_date` & lịch `vehicle_warmup_schedules`. |

---

## 2. Đánh Giá Đối Chiếu Giao Diện Vừa Xây Với 53 Tab SPEC

Qua đối chiếu từng tab `SCR_WEB_*`, `SCR_CUS_*`, `SCR_DRV_*` với 3 phân hệ UI đã xây dựng:

- **`web-admin/` (19 màn hình chức năng + Hub = 20 trang)**:
  - Khớp **100% (293/293 `data-testid`)**, đầy đủ 5 tab trên `SCR_WEB_004` (Lịch ngày, Đơn nháp, Lưới 30 ngày Theo Xe, Lưới 30 ngày Theo Tài xế, Xe trống theo thời gian), tách chuẩn `SCR_WEB_009-1` (Chi tiết 3 khối phẳng có 2 thanh phân trang độc lập) và `SCR_WEB_009-2` (Tạo/Sửa hỗ trợ All-in-One cho Cá nhân), Chuông thông báo `COMMON-WEB-NOTIF` quản lý Đọc/Chưa đọc không tự xóa, và Searchable Selectbox không dấu `COMMON-SELECT-SEARCH`.
- **`customer-app/` (10 màn hình) & `driver-app/` (7 màn hình)**:
  - Phát hiện **3 điểm khác biệt tinh vi** giữa bản nháp v0.1 (`10_FLOW-TRIP` cũ) và đặc tả chi tiết v0.2 ở các tab `SCR_CUS_006`, `SCR_CUS_008`, `SCR_DRV_005` — **đã được đồng bộ ngay trên code Flutter**:
    1. **`SCR_CUS_006` (Tab 38)**: Ở Phase 1 chuẩn hóa biểu mẫu tinh gọn; sang **Phase 2 (`v1.0.12`)** đã nâng cấp thành **Lịch trình cá nhân kiểu Google Calendar (mặc định xem Ngày + Bottom Sheet `+ Lên lịch đi mới` tự reset form)**, cách ly tuyệt đối theo từng tài khoản cá nhân và khóa chống trùng lịch 2 chiều `1:1` (`linked_booking_id` / `source_calendar_id`).
    2. **`SCR_CUS_008` (Tab 40 — State `READONLY_FOR_STAFF`)**: Bổ sung kiểm tra phân quyền trên UI để chỉ `R03` mới thấy cặp nút `Phê duyệt / Từ chối`, còn nhân viên `R04` mở tab chỉ xem được tiến độ đơn của mình ở chế độ `View Only`.
    3. **`SCR_DRV_005` (Tab 47 & `BR-KM-01`)**: Tự động ghi nhận ODO & mốc giờ thực tế ngay khi tài xế chuyển bước `2. Khách trên xe` -> `3. Hoàn thành` (tính tổng Km ngày chính xác theo **`Σ (KM cuối − KM đầu)`**), tích hợp **Phiếu Báo cáo Công việc Hàng ngày (16 mục kiểm tra xe + 3 mục phí theo từng chặng + chọn Xăng/Dầu)** cho ngày hiện tại và **Popup Xem Lịch sử Phiếu Báo cáo Chỉ đọc** đối với các ngày cũ.

---

## 3. Biểu Đồ Kiến Trúc Hệ Thống & Quan Hệ Dữ Liệu (Mermaid Diagrams)

### 3.1. Kiến trúc tổng thể hệ thống (System Architecture)

```mermaid
flowchart TD
  subgraph Clients["3 Phân Hệ Giao Diện Độc Lập (VI / JA / EN)"]
    WEB["web-admin (Nuxt 3 + Tailwind v4) - Role R01"]
    CUS["customer-app (Flutter iOS & Android) - Roles R03, R04, R05"]
    DRV["driver-app (Flutter iOS & Android) - Role R02"]
  end

  subgraph RustServer["api-server (Rust + Axum + Tokio + SQLx)"]
    MW["CORS + Trace + JWT Auth & RBAC Guard (R01..R05)"]
    REST["REST API v1 Controllers (36 Screens Coverage)"]
    WS["WebSocket Hub (/api/v1/ws/chat & Live GPS)"]
    DOM["Domain Engine (BR-AUTH, BR-BOOK, BR-FLEET, BR-KM, BR-POOL)"]
    ADP_TR["TranslationAdapter Trait (Auto VI - JA - EN + Viewport Cache)"]
    ADP_EM["MailerAdapter Trait (7 Single-Lang Templates EML_*)"]
  end

  subgraph Storage["Tầng Dữ Liệu & Hạ Tầng"]
    DB[("Relational DB: PostgreSQL 16 / SQLite SQLx")]
    SMTP["SMTP / Mailpit Outbox"]
    EXT_TR["LLM / Translation Engine"]
  end

  WEB -->|"HTTPS JSON + WS"| MW
  CUS -->|"HTTPS JSON + WS"| MW
  DRV -->|"HTTPS JSON + WS"| MW
  MW --> REST
  MW --> WS
  REST --> DOM
  WS --> DOM
  DOM --> DB
  DOM --> ADP_TR
  DOM --> ADP_EM
  ADP_EM --> SMTP
  ADP_TR --> EXT_TR
```

### 3.2. Sơ đồ Quan hệ Thực thể — CSDL Chuẩn hóa 3NF (20 Bảng — `erDiagram`)

```mermaid
erDiagram
  BRANCHES {
    string id PK
    string code UK "Unique branch code (HN, HP, JS...)"
    string name_vi
    string name_ja
    string name_en
    string region_vi
    string address
    string manager_name
    string phone
    string status "ACTIVE | INACTIVE"
  }

  ACCOUNTS {
    string id PK
    string role "R01 | R02 | R03 | R04 | R05"
    string login_id UK "Unique Admin Login ID (R01)"
    string phone UK "Global unique 9-11 digits"
    string email UK "Global unique email"
    string password_hash "Argon2id"
    string full_name
    string customer_profile_id FK "Nullable for R01/R02"
    string dept_vi
    string dept_ja
    string dept_en
    string ui_lang "vi | ja | en"
    boolean face_id_enabled
    string status "ACTIVE | PENDING | LOCKED"
  }

  CUSTOMER_PROFILES {
    string id PK
    string profile_type "CORP | INDIVIDUAL"
    string code UK "Company code (SAKURA-VN) or IND-xx"
    string name
    string contact_info
    string phone
    string email
    string address
    string general_note
    string driver_notes_vi
    string driver_notes_ja
    string driver_notes_en
  }

  CORPORATE_MEMBER_REQUESTS {
    string id PK
    string customer_profile_id FK
    string account_id FK
    string company_code
    string full_name
    string phone
    string email
    string dept_vi
    string status "PENDING | APPROVED | REJECTED"
    string reviewed_by_account_id FK
    string reject_reason
    string created_at
  }

  VEHICLES {
    string id PK
    string branch_id FK
    string plate_no UK
    string model_name
    int seats
    string min_license "B2 | C | D | D2 | E"
    string color_vi
    string color_ja
    string color_en
    int current_odo_km
    int idle_days
    string last_active_date
  }

  VEHICLE_MAINTENANCE_PERIODS {
    string id PK
    string vehicle_id FK
    string maint_type "REPAIR | REGISTRY | REPAINT"
    string from_date
    string to_date
    string note
  }

  VEHICLE_WARMUP_SCHEDULES {
    string id PK
    string vehicle_id FK
    string scheduled_date
    string created_by_account_id FK
    string note
  }

  DRIVER_PROFILES {
    string id PK
    string account_id FK "1-1 with ACCOUNTS(R02)"
    string branch_id FK
    string license_class "B2 | C | D | D2 | E"
    string spoken_langs_csv "VI,JA,EN"
    string default_vehicle_id FK "Nullable 1-1 Standard Pair"
    float rating
  }

  DRIVER_LEAVE_PERIODS {
    string id PK
    string driver_id FK
    string from_date
    string to_date
    string session "ALL | AM | PM"
    string leave_type "ANNUAL | SICK | PERSONAL | COMP"
    string note
  }

  CONTRACTS {
    string id PK
    string customer_profile_id FK
    string name
    string rental_model "FIXED | SHARED | SPOT"
    string start_date
    string end_date
    string operating_weekdays_csv "mon,tue,wed,thu,fri"
    string fixed_start_time
    string fixed_end_time
    string target_dept
    string approver_account_id FK "R03 Approver for SHARED"
    string paired_driver_id FK
    string paired_vehicle_id FK
    string km_calc_mode "DAILY | MONTHLY_POOL"
    int daily_km_limit
    int excess_km_rate_vnd
    string contract_note
  }

  CONTRACT_ASSIGNED_ACCOUNTS {
    string contract_id PK
    string account_id PK
  }

  BOOKING_SEQUENCES {
    string prefix PK "CT | BK"
    string yymm PK "e.g. 2612"
    int last_seq
  }

  BOOKINGS {
    string id PK
    string booking_no UK "CT-YYMM-XXXX | BK-YYMM-XXXX"
    string branch_id FK
    string contract_id FK "Nullable for spot/walkin"
    string customer_profile_id FK "Nullable for walkin"
    string requester_account_id FK
    string rental_type "FIXED | SHARED | SPOT | WALKIN"
    boolean is_walk_in
    string passenger_name
    string guest_phone
    string guest_email
    string guest_lang
    string start_date
    string end_date
    string start_time
    string end_time
    int requested_seats
    string driver_id FK
    string vehicle_id FK
    boolean is_substitute_bu
    string color_state "GREEN | YELLOW | KEEP"
    string status "PENDING_CORP | DRAFT | CONFIRMED | NEED_SUB | SUB_ASSIGNED | REJECTED | CANCELLED"
    string trip_step "WAITING | PICKUP | ONBOARD | DONE"
    string payment_type "INVOICE | CASH"
    int cash_amount_vnd
    string flight_info
    string route_vi
    string route_ja
    string route_en
    string maps_url
    boolean mail_sent
    float gps_service_km
  }

  MONTHLY_OFF_SCHEDULES {
    string id PK
    string contract_id FK
    string booking_id FK
    string vehicle_id FK
    string driver_id FK
    string off_date
    string reported_by_account_id FK
    string note_vi
  }

  DAILY_MILEAGE_SETTLEMENTS {
    string id PK
    string service_date
    string vehicle_id FK
    string driver_id FK
    string contract_id FK
    float gps_km
    float adjusted_km
    string adjust_reason
    int daily_limit_km
    int over_rate_vnd
    float excess_km
    int excess_fee_vnd
    boolean is_settled
    string settled_at
  }

  CHAT_ROOMS {
    string id PK
    string room_type "TRIP_GROUP | CUS_ADMIN | DRV_ADMIN"
    string booking_id FK
    string customer_account_id FK
    string driver_id FK
    string title_vi
    string title_ja
    string title_en
  }

  CHAT_MESSAGES {
    string id PK
    string room_id FK
    string sender_account_id FK
    string sender_role "CUS | DRV | ADMIN"
    string orig_lang "vi | ja | en"
    string orig_text
    string created_at
  }

  CHAT_MESSAGE_TRANSLATIONS {
    string message_id PK
    string lang PK "vi | ja | en"
    string translated_text
  }

  OTP_VERIFICATIONS {
    string id PK
    string email
    string purpose "RESET_PW | CHANGE_PW"
    string otp_code
    int attempt_count "Invalidated at 5"
    string expires_at "Default +5 min"
    string cooldown_until "Default +60 sec"
    string consumed_at
  }

  WEB_NOTIFICATIONS {
    string id PK
    string notif_type "SUB_REMINDER | NEW_BOOKING | DRIVER_LEAVE | VEHICLE_MAINT | MONTHLY_OFF"
    string title_vi
    string title_ja
    string title_en
    string desc_vi
    string target_route
    boolean is_read
    string created_at
  }

  CUSTOMER_CALENDAR_SCHEDULES {
    string id PK
    string owner_account_id FK
    string customer_profile_id FK
    string service_date
    string start_time
    string end_time
    string route_vi
    string assigned_driver_id FK
    string assigned_vehicle_id FK
    string linked_booking_id FK "1-1 Two-Way Sync with BOOKINGS"
    string status "PLANNED | CANCELLED"
  }

  CONTRACT_BILLING_TERMS {
    string contract_id PK
    string cca_no
    int cutoff_start_day "Default 24"
    int cutoff_end_day "Default 23"
    int base_monthly_fee_vnd
    string weekday_start_time
    string weekday_end_time
    int ot_hourly_rate_vnd
    int vat_percent "8 | 10"
  }

  CONTRACT_FUEL_TERM_REVISIONS {
    string id PK
    string contract_id FK
    string effective_month "YYYY-MM"
    float fuel_norm_l_per_100km
    string price_mode "MONTHLY_TABLE | CONTRACT_FIXED"
    int fixed_price_ex_vat_vnd
  }

  MONTHLY_FUEL_PRICES {
    string billing_month PK "YYYY-MM"
    int gasoline_ex_vat_vnd
    int diesel_ex_vat_vnd
  }

  DRIVER_DAILY_WORKING_REPORTS {
    string id PK
    string report_date
    string vehicle_id FK
    string driver_id FK
    string rental_pay_mode "MONTHLY | SPOT | PAY_NOW | PAY_LATER"
    int odo_start_km
    int odo_end_km
    float fuel_gasoline_liters
    float fuel_diesel_liters
    string checklist_json "16 Daily Inspection Items"
    string status "SUBMITTED"
  }

  DRIVER_TRIP_LEG_LOGS {
    string id PK
    string report_id FK
    int leg_seq
    string from_place
    string to_place
    string start_time
    string end_time
    int odo_start_km
    int odo_end_km
    int parking_toll_fee_vnd
    int acv_airport_fee_vnd
    int vetc_ex_vat_vnd
  }

  CUSTOMER_PROFILES ||--o{ ACCOUNTS : "has affiliated accounts (auto-R03)"
  CUSTOMER_PROFILES ||--o{ CONTRACTS : "signs 1-contract-per-car"
  CUSTOMER_PROFILES ||--o{ CORPORATE_MEMBER_REQUESTS : "receives staff requests"
  BRANCHES ||--o{ VEHICLES : "operates fleet"
  BRANCHES ||--o{ DRIVER_PROFILES : "manages drivers"
  BRANCHES ||--o{ BOOKINGS : "dispatches"
  ACCOUNTS ||--o| DRIVER_PROFILES : "extends R02 driver"
  ACCOUNTS ||--o{ CUSTOMER_CALENDAR_SCHEDULES : "owns personal calendar"
  CUSTOMER_CALENDAR_SCHEDULES ||--o| BOOKINGS : "1-1 linked_booking_id"
  VEHICLES ||--o| DRIVER_PROFILES : "1-1 standard pair"
  VEHICLES ||--o{ VEHICLE_MAINTENANCE_PERIODS : "locks dates"
  VEHICLES ||--o{ VEHICLE_WARMUP_SCHEDULES : "idle >= 5d warmup"
  DRIVER_PROFILES ||--o{ DRIVER_LEAVE_PERIODS : "takes leave ranges"
  CONTRACTS ||--o{ CONTRACT_ASSIGNED_ACCOUNTS : "assigns"
  CONTRACTS ||--o| CONTRACT_BILLING_TERMS : "defines ROP billing rules"
  CONTRACTS ||--o{ CONTRACT_FUEL_TERM_REVISIONS : "tracks Norm by effective_month"
  ACCOUNTS ||--o{ CONTRACT_ASSIGNED_ACCOUNTS : "linked to"
  CONTRACTS ||--o{ BOOKINGS : "generates CT-YYMM-XXXX"
  VEHICLES ||--o{ BOOKINGS : "assigned to"
  DRIVER_PROFILES ||--o{ BOOKINGS : "drives"
  CONTRACTS ||--o{ MONTHLY_OFF_SCHEDULES : "releases to pool"
  VEHICLES ||--o{ DAILY_MILEAGE_SETTLEMENTS : "tracks ODO/GPS km"
  VEHICLES ||--o{ DRIVER_DAILY_WORKING_REPORTS : "logs daily report & 16 checks"
  DRIVER_DAILY_WORKING_REPORTS ||--o{ DRIVER_TRIP_LEG_LOGS : "records per-leg ODO & 3 fees"
  BOOKINGS ||--o| CHAT_ROOMS : "consolidates 3-party room"
  CHAT_ROOMS ||--o{ CHAT_MESSAGES : "contains"
  CHAT_MESSAGES ||--o{ CHAT_MESSAGE_TRANSLATIONS : "caches translations"
```

### 3.3. Biểu đồ Vòng đời Đơn đặt xe & Tiến trình Chuyến đi 1 chiều (`stateDiagram-v2`)

```mermaid
stateDiagram-v2
  [*] --> PENDING_CORP : "R04 gửi yêu cầu (SCR_CUS_006)"
  [*] --> DRAFT : "R03/R05 gửi yêu cầu hoặc Admin Lưu nháp"
  [*] --> CONFIRMED : "HĐ tháng tự sinh CT-YYMM-XXXX hoặc Admin chốt đơn"

  PENDING_CORP --> DRAFT : "R03 Phê duyệt (SCR_CUS_008) -> Đẩy Chuông Admin"
  PENDING_CORP --> REJECTED : "R03 Từ chối (EML_CORP_002)"

  DRAFT --> CONFIRMED : "Admin gán Xe + TX (Đạt Bằng lái B2-E & Không trùng lịch)"
  DRAFT --> CANCELLED : "Admin xóa đơn nháp"

  CONFIRMED --> NEED_SUB : "Xe khóa Repair/Registry hoặc TX nghỉ phép"
  NEED_SUB --> SUB_ASSIGNED : "Admin gán Xe/TX thay thế BU (EML_DISP_002)"
  CONFIRMED --> MONTHLY_OFF : "Khách/Admin báo nghỉ tháng -> Mở vào Quỹ Xe Trống"
  MONTHLY_OFF --> CONFIRMED : "Hủy báo nghỉ tháng"

  state "Tiến trình Tài xế 1 chiều (SCR_DRV_004)" as TripExecution {
    WAITING --> PICKUP : "Bước 1: Đang đón"
    PICKUP --> ONBOARD : "Bước 2: Khách trên xe (Bắt đầu đo GPS)"
    ONBOARD --> DONE : "Bước 3: Hoàn thành (Dừng GPS -> Đồng bộ SCR_WEB_017)"
  }
```

### 3.4. Biểu đồ Tuần tự: Điều phối Chống trùng, Kiểm tra Bằng lái & Chat Dịch 3 Chiều (`sequenceDiagram`)

```mermaid
sequenceDiagram
  actor Cus as "Khách hàng (App JA)"
  actor Mgr as "Quản lý R03 (App)"
  participant API as "Rust API Server (Axum)"
  participant DB as "Relational DB (SQLx)"
  actor Adm as "Admin Điều phối (Web VI)"
  actor Drv as "Tài xế (App VI)"

  Cus->>API: "POST /api/v1/bookings/customer-request (R04, 7 chỗ, JL751)"
  API->>DB: "Cấp mã BK-2612-XXXX (status = PENDING_CORP)"
  API-->>Cus: "200 OK (MSG-CUS-S02)"

  Mgr->>API: "POST /api/v1/corporate/booking-requests/{id}/review (APPROVE)"
  API->>DB: "Chuyển status = DRAFT + Ghi WEB_NOTIFICATIONS + EML_CORP_002"
  API-->>Mgr: "200 OK (MSG-CUS-S06)"

  Adm->>API: "PUT /api/v1/bookings/{id} (Gán Driver + Vehicle, confirm = true)"
  API->>DB: "1. Kiểm tra Bằng lái TX >= Xe.min_license (MSG-WEB-E02)"
  API->>DB: "2. Kiểm tra Bảo dưỡng Xe + Nghỉ phép TX + Buffer & Trùng giờ (MSG-WEB-E01)"
  API->>DB: "3. Lưu status = CONFIRMED (giữ nguyên mã BK-2612-XXXX) + Mở CHAT_ROOMS"
  API-->>Adm: "200 OK (MSG-WEB-S01)"

  Cus->>API: "POST /api/v1/chat/rooms/{room_id}/messages (JA: 今からロビーへ降ります)"
  API->>DB: "Lưu orig_lang='ja' + Cache dịch VI/EN vào CHAT_MESSAGE_TRANSLATIONS"
  API-->>Drv: "WS Push (VI: Tôi đang xuống sảnh ngay bây giờ.)"
  API-->>Adm: "WS Push (VI + Bản gốc JA)"

  Drv->>API: "POST /api/v1/driver/trips/{id}/step (step = DONE, gps_km = 66.0)"
  API->>DB: "Cộng dồn tổng Km GPS ngày -> Upsert DAILY_MILEAGE_SETTLEMENTS"
  API-->>Drv: "200 OK (MSG-DRV-S01 / MSG-DRV-W01 nếu vượt định mức)"
```

---

## 4. Thiết Kế Rust Backend API Server (`api-server/`)

### 4.1. Kiến trúc Cargo Workspace 4 Crates trong `api-server/`
Để tối ưu hóa tốc độ biên dịch song song và giảm bộ nhớ RAM đỉnh khi build Docker trên Cloud (`rustc` peak RSS giảm từ `1,593 MB` xuống **`859 MB`**), `api-server/` được tổ chức thành **4 Cargo Crates tách biệt theo miền nghiệp vụ**:
1. **`crates/nori-core/`** — Hạt nhân dùng chung, kết nối DB, bảo mật & domain engine:
   - `state.rs` (`AppState`, `schedule_mutation_lock`, `ensured_fixed_months`, WebSocket broadcast hub, in-memory `RateLimiter`), `db.rs` (SQLx pool & migration bootstrap), `auth_guard.rs` (`verify_active_jwt`, `pwd_fp`, kiểm tra ngày dương lịch Việt Nam `login_day == current_vietnam_day_iso()`), `error.rs` & `messages.rs` (51+ mã `MSG-*` đa ngôn ngữ `VI/JA/EN`), `seed.rs` & `seed_extended.rs`.
   - `domain/`: `crypto_vault.rs` (mã hóa `AES-256-GCM` + `HMAC-SHA256 Blind Index` + `Argon2id + Pepper`), `validation.rs` (ma trận bằng lái `B2..E`, chống trùng 4 tầng), `conflict_snapshot.rs` (batch conflict engine `O(1)`), `s3_storage.rs` (AWS SigV4 S3 cho file chat & ảnh thẻ 3×4 tài xế), `translation.rs`, `email_templates.rs`, `compact_ids.rs`.
2. **`crates/nori-routes-fleet/`** — Nhóm API Định danh, Đội xe, Tài xế, Đối soát Km, Chat & Phát hành App:
   - `auth.rs`, `branches.rs`, `vehicles.rs`, `drivers.rs` (kèm upload & stream ảnh thẻ 3×4 tài xế trên S3 `/drivers/avatar-upload`), `mileage.rs`, `chat.rs`, `notifications.rs`, `app_versions.rs`.
3. **`crates/nori-routes-dispatch/`** — Nhóm API Hợp đồng, Điều phối, Chuỗi Lịch, Bản đồ & Báo cáo Thanh toán:
   - `contracts.rs`, `calendar.rs`, `dispatch/` (`mod.rs`, `matrix.rs`, `mutations.rs`, `options.rs`, `fleet_geo.rs`, `mobile_driver.rs`), `dispatch_series.rs` (`POST /bookings/{id}/series-update` sửa hàng loạt kiểu Google Calendar), `operations.rs`, `map_engine.rs` (3-Mode Map Gateway & Shared LRU Cache), `billing_reports/` (`mod.rs`, `daily.rs`) & `billing_reports_views.rs`.
4. **`nori-api-server` (`api-server/src/`)** — Binary khởi chạy HTTP/WS Server, Bootstrap Sync & AI Vision/Voice:
   - `main.rs`, `lib.rs` (kết nối router tổng `155` Rust routes + `/health` + `/releases/*` + `WS /api/v1/ws/chat`, tiến trình `migrate_sensitive_data_at_rest` và cron ngầm), `seed_operational.rs`, `routes/bootstrap/` (`mod.rs`, `mobile_sync.rs`, `sync_admin.rs`), `routes/customers.rs`, `routes/daily_report_ocr.rs` & `routes/daily_report_voice.rs`.


---

## 7. Lịch sử Mốc Phát hành v1.0.11 (Build 13 — 18/12/2026)

> **Lưu ý lịch sử:** Mục 7 và Mục 8 lưu nhật ký tiến hóa kiến trúc theo từng mốc phát hành; toàn bộ thông số vận hành hiện hành (`v1.0.12 · Build 18 — 31/12/2026`) được quy định tại **Mục 1..6** và **Mục 9**, đồng thời đồng bộ vào [`docs/NORI_Tai_Lieu_Phan_Tich_Thiet_Ke_He_Thong.docx`](./NORI_Tai_Lieu_Phan_Tich_Thiet_Ke_He_Thong.docx) và [`docs/NORI_Phan_Tich_Thiet_Ke_He_Thong_Presentation.pptx`](./NORI_Phan_Tich_Thiet_Ke_He_Thong_Presentation.pptx).

### 7.1. Quy mô Thực tế đã Kiểm chứng (18/12/2026)
- **Cơ sở dữ liệu PostgreSQL 16 (Neon Lakebase):** **29 bảng 3NF** trong `api-server/migrations_postgres/0001_init_postgres.sql` (bổ sung bảng `app_notifications`, `app_release_blobs`, `app_release_chunks`, `refresh_tokens`).
- **API Routes:** **102 route definitions** Rust Axum (`/api/v1/*`, `/health`, `/releases/{platform}/{file_name}`, `WS /api/v1/ws/chat`) + **2 Vercel Nitro Edge APIs** (`GET /api/translate`, `GET /api/tts`).
- **Kiểm thử tự động đa tầng (119 / 119 PASS — 100%):**
  - `web-admin` (Vitest): **45 / 45 PASS** (9 test files)
  - `api-server` (Rust Cargo Test): **33 / 33 PASS** (**25** Unit Tests + **8** E2E PostgreSQL Integration Tests)
  - `customer-app` (Flutter): **23 / 23 PASS**
  - `driver-app` (Flutter): **18 / 18 PASS**

### 7.2. Năng lực Native Di động Đồng bộ 100% iOS, Android & Web (`10 / 10` Năng lực — `MethodChannel('vn.nori.app/launcher')`)
| Năng lực | iOS (`AppDelegate.swift`) | Android (`MainActivity.kt`) | Trạng thái |
| :--- | :--- | :--- | :--- |
| **1. Gọi điện & SOS** | `dialPhone` (`tel://`) + `LSApplicationQueriesSchemes` | `ACTION_DIAL` + `<queries> tel` | ✅ Đồng bộ |
| **2. Mở Maps / URL** | `openUrl` (`comgooglemaps`, `https`) | `ACTION_VIEW` (`geo:`, `https:`) | ✅ Đồng bộ |
| **3. Giọng nói TTS 3 ngữ** | `AVSpeechSynthesizer` + Fallback `AVPlayer` (`/api/tts`) | `TextToSpeech` + Fallback `MediaPlayer` (`/api/tts`) | ✅ Đồng bộ |
| **4. Âm báo & Rung** | `AudioToolbox` (`1007` chat / `1315` điều phối + Vibrate) | `RingtoneManager` + `HapticFeedback` | ✅ Đồng bộ |
| **5. Local Notification** | `UNUserNotificationCenter` (xin quyền + banner hệ thống) | `POST_NOTIFICATIONS` + `NotificationChannel("nori_alerts")` | ✅ Đồng bộ |
| **6. GPS Phần cứng** | `CLLocationManager` (`NSLocationWhenInUseUsageDescription`) | `LocationManager` (`ACCESS_FINE_LOCATION` / `COARSE`) | ✅ Đồng bộ |
| **7. Face ID / Vân tay** | `LAContext` (`NSFaceIDUsageDescription`) | `BiometricPrompt` (`USE_BIOMETRIC` / `USE_FINGERPRINT`) | ✅ Đồng bộ |
| **8. Lưu trữ Token KV** | `Library/Application Support/` (tự migrate file cũ) | `<AppData>/files/` | ✅ Đồng bộ |
| **9. Chụp & OCR Phiếu giấy** | `UIImagePickerController` + Apple Vision `VNRecognizeTextRequest` | `ACTION_IMAGE_CAPTURE` / `GET_CONTENT` + nén JPEG `<=1600px` | ✅ Đồng bộ |
| **10. Nhập Giọng nói STT** | `SFSpeechRecognizer` + `AVAudioEngine` (`vi-VN` / `ja-JP` / `en-US`) | `RecognizerIntent.ACTION_RECOGNIZE_SPEECH` + `RECORD_AUDIO` *(Web: `SpeechRecognition`)* | ✅ Đồng bộ |

### 7.3. Bộ Biểu đồ & Hình ảnh Minh họa mới (`docs/diagrams/` — 11 biểu đồ 2x Retina)
- **Phân tích Hướng Chức năng, Hoạt động & Ma trận BA (Phần 2):**
  - ![DFD Mức 2 — Tiến trình 3.0 Đội xe, Bảo dưỡng & Nổ máy](./diagrams/fig_2_7_dfd2_fleet.png)
  - ![DFD Mức 2 — Tiến trình 6.0 Chat 3 bên, Dịch, TTS & Thông báo](./diagrams/fig_2_8_dfd2_chat_notif.png)
  - ![Biểu đồ Chuyển đổi Trạng thái STD Vòng đời Đơn đặt xe](./diagrams/fig_2_9_booking_state_diagram.png)
  - ![Biểu đồ Hoạt động Swimlane 1 — Đặt xe, Duyệt R03 & Điều phối](./diagrams/fig_2_10_activity_booking_dispatch.png)
  - ![Biểu đồ Hoạt động Swimlane 2 — Thực thi 3 Bước, SOS/TTS & Đối soát Km](./diagrams/fig_2_11_activity_trip_mileage.png)
  - ![Ma trận Phân tích Tác động Chức năng – Dữ liệu CRUD Matrix](./diagrams/fig_2_12_crud_matrix_heatmap.png)
- **Kiến trúc Hệ sinh thái, Native Mobile & Kiểm chứng (Phần 6):**
  - ![Kiến trúc Hệ sinh thái Đa nền tảng & CI/CD](./diagrams/fig_6_1_ecosystem_arch.png)
  - ![Biểu đồ Tuần tự Chat 3 bên, Dịch, TTS & Thông báo](./diagrams/fig_6_2_chat_tts_notif_seq.png)
  - ![Kiến trúc Cầu nối Native iOS vs Android](./diagrams/fig_6_3_native_mobile_bridge.png)
  - ![Biểu đồ Tăng trưởng Quy mô & 119 Kịch bản Kiểm thử](./diagrams/fig_6_4_system_metrics_chart.png)
  - ![Hình ảnh Minh họa Giao diện Thực tế](./diagrams/fig_6_5_live_ui_showcase.png)

### 7.4. Kênh Vận hành & Phát hành Thực tế (18/12/2026)
- **Backend API & WS (Render):** `https://nori-api-server.onrender.com` (`HTTP 200 OK`)
- **Web Admin & Nitro Edge (Vercel):** `https://nori-web-admin.vercel.app` (`/api/translate`, `/api/tts` — `HTTP 200 OK`)
- **Android DeployGate (`daomanhdung101` · `project-jdwtu`):** `v1.0.11 (Build 13 · rev #7)` — Customer & Driver APKs
- **iOS Ad Hoc DeployGate (`dung_dao_scsoft101` · `project-rw1co`):** `v1.0.11 (Build 13 · rev #2)` — Customer & Driver IPAs ký `Apple Distribution (K37SHU8VNB · 10 iPhones)`
- **Local Docker Stack (`docker-compose.local.yml`):** 6 container (`:3000`, `:8081`, `:8082`, `:8088`, `:8029`, `:5438`)

---

## 8. Cập nhật Kiến trúc Mở rộng Phiên bản v1.0.12 (Build 14 — 29/12/2026)

### 8.1. Quy mô 40 Bảng PostgreSQL 3NF & 47 Chỉ mục Tối ưu Phase 2
Toàn bộ lược đồ PostgreSQL Production (`api-server/migrations_postgres/0001_init_postgres.sql`) hiện vận hành **`40 bảng 3NF`** cùng **`47 chỉ mục B-Tree / Unique`** và **`155 API routes`** (`153` Rust Axum routes + `2` Vercel Nitro Edge APIs), bao phủ đầy đủ Lịch cá nhân 1:1, Cảnh báo sáng, Cấu hình Bản đồ 3 chế độ, AI OCR Phiếu giấy và Bộ 3 Chứng từ Thanh toán `24–23`:
- **Nhóm Lịch trình KH & Cảnh báo vận hành sáng:** `customer_calendar_schedules` (`linked_booking_id` 1:1 với `bookings`), `driver_checkins`, `morning_route_baselines`, `morning_noshow_alerts`.
- **Nhóm Báo cáo Hoạt động Xe `24–23` & Thanh toán Hợp đồng (`/billing-reports`):**
  - `contract_billing_terms`: Điều khoản thương mại từng hợp đồng (`cca_no`, chu kỳ chốt `24–23`, giá thuê cố định, khung giờ chuẩn ngày thường & CN/Lễ, đơn giá OT, vượt Km, CN/Lễ/Qua đêm, `% VAT`).
  - `contract_fuel_term_revisions`: Lịch sử mốc hiệu lực `Norm (L/100km)` và cơ chế áp giá nhiên liệu (`MONTHLY_TABLE` / `CONTRACT_FIXED`) theo `effective_month` (`YYYY-MM`).
  - `monthly_fuel_prices`: Bảng giá Xăng & Dầu DO trước thuế theo từng kỳ tháng `YYYY-MM`.
  - `driver_daily_working_reports`, `driver_trip_leg_logs` & `vetc_transactions`: Lưu Phiếu Báo cáo Ngày 16 mục kiểm tra xe, nhật ký ODO từng chặng (`Σ (KM cuối − KM đầu)`), 3 mục phí gắn theo từng chặng (`Đỗ xe/Cầu phà`, `ACV`, `VETC ex-VAT`) và đối chiếu giao dịch VETC (`Sheet E`).
- **Các cột mở rộng quan trọng trên bảng cốt lõi:**
  - `bookings`: `odo_start_km`, `odo_end_km`, `actual_pickup_time`, `actual_dropoff_time` (ghi nhận tại bước `ONBOARD` & `DONE`).
  - `vehicles`: `inspection_expiry_date`, `fuel_type` (`GASOLINE` / `DIESEL`), `fuel_norm_l_per_100km`, `gps_device_imei`, `gps_hardware_vendor`, `gps_sim_phone`.

### 8.2. Các Module Rust Route, Tối ưu Hóa Truy vấn Dữ liệu Lớn & Tính năng Frontend Mở rộng
- **Rust Backend (`api-server/src/routes/` & `seed_operational.rs`):**
  - Bổ sung `calendar.rs`, `operations.rs`, `map_engine.rs`, `billing_reports.rs`, `billing_reports_views.rs`, `daily_report_ocr.rs`, `app_versions.rs` và `seed_operational.rs`.
  - **Khởi tạo All-in-One Quản lý `R03` & Duyệt tài khoản 1 chạm:** `POST /api/v1/customers` khi tạo mới khách hàng `CORP` tự động sinh kèm 1 tài khoản `R03` (`ACTIVE`) gắn thẳng với doanh nghiệp để sẵn sàng tạo Hợp đồng ngay; bổ sung `POST /api/v1/auth/accounts/{id}/approve` cho phép Admin duyệt nhanh tài khoản `PENDING` trong 1 chạm.
  - **Hạch toán BU đổi xe / lái phụ & Chuẩn `Km contract`:** Tự động gộp ngày chạy BU vào Giấy Yêu cầu Thanh toán của Hợp đồng gốc ở góc nhìn Khách hàng (kèm chú thích `[BU: Biển số · Tên TX]`), đồng thời tách chính xác ngày công theo tài xế thực tế ở góc nhìn Lái xe; bảo toàn `monthly_km_limit = 0` cho hợp đồng `SPOT` và đồng nhất `Fuel charge` 1:1 VND trên cả 4 kênh (API, UI, PDF/DOCX, Excel).
  - **Sinh lịch `FIXED` cuốn chiếu 2 tháng + tự bù theo cầu (`ensure_fixed_contracts_for_window` với cache `O(1)` `ensured_fixed_months`)**, gom phòng chat 3 bên theo tài khoản đăng nhập (`upsert_three_party_chat_room`) và khử trùng lịch 2 chiều (`domain/validation.rs`).
- **Tối ưu Hóa Truy vấn SQL & Thống kê Dữ liệu Lớn trên Cloud PostgreSQL (`0001_init_postgres.sql`):**
  - **47 Composite & Unique B-Tree Indexes:** Phủ toàn bộ các trục lọc khoảng ngày, hợp đồng, khách hàng, tài xế, xe, đối soát Km và thông báo (`idx_bookings_contract_dates`, `idx_bookings_customer_dates`, `idx_bookings_requester_dates`, `idx_bookings_status_dates`, `idx_monthly_off_*`, `idx_mileage_settlements_*`, `idx_daily_working_reports_drv_date`, `idx_driver_leaves_drv_dates`, `idx_veh_maint_veh_dates`, `idx_chat_messages_room_created`, ...).
  - **Triệt tiêu N+1 & Song song hóa `tokio::try_join!` / `JoinSet`:** Thay toàn bộ vòng lặp truy vấn từng dòng ở `/contracts`, `/drivers`, `/vehicles`, `/customers`, `/dispatch/matrix`, `/dispatch/available-*-matrix`, `/billing-reports/statement`, `/billing-reports/catalog`, `/mileage/settlements`, `/check-ins` và `/morning-alerts` bằng truy vấn lô `= ANY($1)`, gộp 7 câu đếm KPI điều phối thành 2 câu `COUNT(*) FILTER (WHERE ...)` chạy song song, và giới hạn tin nhắn `/bootstrap` bằng `ROW_NUMBER() OVER (PARTITION BY room_id)`.
- **Web Admin (`web-admin/src/`) & App Tài xế (`driver-app/`):**
  - **Web Admin:** Bổ sung `/billing-reports` (2 Tab góc nhìn *Khách hàng & Tài khoản con* vs *Lái xe*, 3 mẫu giấy đơn sắc chỉ xem 1:1, xuất **PDF A4 / Word `.docx` / Excel `.xlsx` gọn 1 trang A4 không tràn cột, đủ viền phải và ẩn sạch Header/Footer trang giấy**), khối khởi tạo tài khoản `R03` trên `/customers/form` + tự chọn `R03` trên `/contracts/form`, nút **`✓ Duyệt ngay`** trên `/customer-accounts` & `/customers/detail`, cấu hình AI OCR trên `/settings`, `/map-settings` 3 chế độ bản đồ, và Lưới 30 ngày `/dispatch` 4 góc nhìn tô nền xanh mint dịu mắt.
  - **App Tài xế (`v1.0.12 · Build 14`):** Đưa Phiếu Báo cáo Hàng ngày lên đầu Tab 2 (ẩn bản đồ lộ trình), mở rộng kích thước toàn bộ ô nhập tay (`>= 52px`, `Từ`/`Đến` full-width, `Giờ`/`KM` 2 cột) làm giao diện mặc định, và gom 2 công cụ **📷 Quét Ảnh Phiếu Giấy OCR** & **🎤 Nhập Nhanh Bằng Giọng Nói Tiếng Việt** vào nút gọn **`[📷🎤 Hỗ trợ]`** mở Popup tùy chọn trên thanh tiêu đề.

### 8.3. Trạng thái Kiểm thử Tự động & Môi trường Production (`v1.0.12 · Build 14`)
- **Kiểm thử tự động toàn diện (193 / 193 kịch bản PASS — 100%, 0 lỗi lint/typecheck):**
  - `web-admin` (Vitest + Nuxt Typecheck): **85 / 85 PASS** (`19` test suites)
  - `api-server` (Rust Cargo Unit + E2E Postgres Tests): **47 / 47 PASS** (`39` Unit + `8` E2E Postgres)
  - `customer-app` (Flutter Test + Analyze): **31 / 31 PASS** (`0` issues)
  - `driver-app` (Flutter Test + Analyze): **30 / 30 PASS** (`0` issues)
- **Hệ thống Production & Gói Cài đặt Mobile hiện hành:**
  - **Web Admin:** https://nori-web-admin.vercel.app
  - **Customer Web App (PWA):** https://nori-booking-customer.vercel.app
  - **Driver Web App (PWA):** https://nori-partner-driver.vercel.app
  - **Backend Rust API & Chunked OTA:** https://nori-api-server.onrender.com
  - **Android DeployGate (`project-jdwtu` — `v1.0.12 · Build 18`):** `com.vndriverz.nori.nori_customer` & `com.vndriverz.nori.nori_driver`

---

## 9. Cập nhật Kiến trúc Modular, Bảo mật `AES-256-GCM` & Trải nghiệm Vận hành (`v1.0.12 · Build 18 — 31/12/2026`)

### 9.1. Tái Cấu trúc Module Gọn Sạch Trên Toàn Bộ 4 Phân Hệ
1. **Rust Backend 4-Crate Workspace (`api-server/crates/`):**
   - Tách thành `nori-core`, `nori-routes-fleet`, `nori-routes-dispatch` và binary `nori-api-server` (đồng thời tách các module lớn thành `dispatch/{mod,matrix,mutations,options,fleet_geo,mobile_driver}.rs`, `bootstrap/{mod,mobile_sync,sync_admin}.rs`, `billing_reports/{mod,daily}.rs`), giảm đỉnh RAM khi build release từ `1,593 MB` xuống **`859 MB`**, tổng cộng **`157` API routes** (`155` Rust routes + `2` Vercel Nitro Edge APIs), **`40` bảng 3NF** và **`47` chỉ mục**.
2. **Web Admin (`web-admin/` — 100% Vue SFC `<= 1,000` dòng):**
   - Chuyển đổi toàn bộ các form tạo/sửa dữ liệu Master từ dạng popup rời rạc sang **Page chuyên biệt đồng nhất** (`/vehicles/form`, `/drivers/form`, `/drivers/leaves`, `/branches/form`, `/app-versions/form`, đồng bộ với `/contracts/form`, `/customers/form`, `/customer-accounts/form`, `/admin-accounts/form`).
   - Chuẩn hóa **Lưu lịch sử tìm kiếm & phân trang khi quay lại danh sách** (`usePersistedListState.ts`), **điều hướng về đúng trang đích sau khi đăng nhập lại** (`noriNavigationHistory.ts`), **bắt sự kiện lọc chống gọi API dồn dập khi đang gõ dấu tiếng Việt/Nhật IME** (`useSmartFilterSearch.ts`), component nhập số định dạng `xxx,xxx,xxx` (`NoriNumberInput.vue`), chọn giờ nhanh bước 30 phút (`NoriTimePicker.vue`), và **khóa validate `isHydrating` + chống trình duyệt tự điền tài khoản Admin vào form Edit** (`useFormValidation.ts`).
3. **Customer App & Driver App (`customer-app/` & `driver-app/`):**
   - Tách gọn các store và màn hình lớn thành các `part` / widget chuyên trách (`customer_store_{auth_session,bookings_trips,calendar_plans,chat_notifs}.dart`, `driver_store_{auth_checkin,trip_execution,reports_chat}.dart`), bổ sung **Màn hình Chào mừng Kiểm tra Phiên Khởi động (Startup Verification Splash)** đồng bộ trên cả 3 ứng dụng và **3 mức tùy chỉnh kích thước chữ/nút bấm (`uiScaleLevel 0 / 1 / 2`)**.

### 9.2. Các Tính năng Nghiệp vụ Mới Hoàn thiện trong `v1.0.12 · Build 18`
- **Bảo mật Đăng nhập lại `1 lần/ngày` (`00:00+07:00`) & Kho Mã hóa `AES-256-GCM`:** Giữ Refresh Token xoay vòng mượt trong ngày nhưng khóa trần tại `00:00+07:00` mỗi ngày mới; mã hóa `AES-256-GCM` toàn bộ SĐT, API Keys, SMTP Password và Argon2id+Pepper Hash trong DB, đồng thời tự động giải mã SĐT hiển thị (`decrypt_phone`) trên API hợp lệ để người dùng xem và bấm gọi điện trực tiếp.
- **6 Tài khoản Demo Cố định Không Trùng Lịch:** Mỗi màn đăng nhập (Web Admin, App Khách hàng, App Lái xe) tích hợp sẵn 2 tài khoản test thuộc 2 nhóm quyền khác nhau với lịch điều phối sạch không chồng chéo.
- **Ảnh thẻ Nhận diện Tài xế 3×4 trên S3 (`driver_profiles.avatar_url`):** Tải ảnh thẻ trên `/drivers/form` lên S3 (`POST /api/v1/drivers/avatar-upload`) và hiển thị trực quan trên thẻ chuyến đi của App Khách hàng.
- **Lộ trình Đón → Trả Dự kiến & Link Google Maps trên Hợp đồng (`default_route`, `default_maps_url`):** Tự động điền sẵn lộ trình và chỉ đường cho mọi chuyến điều phối sinh từ Hợp đồng.
- **Tô màu Vàng nhạt (`#FEF9C3`) Chuyến Đổi Xe/Tài xế BU & Sửa Hàng loạt Chuỗi Lịch kiểu Google Calendar:** Lưới 30 ngày đều cột, căn đỉnh `top`, hiển thị đủ giờ dự kiến + tài khoản khách hàng, tô vàng nhạt khi khác cặp xe/tài xế cố định, và cho phép sửa 1 ngày (`SINGLE`), khoảng ngày `A → B` (`RANGE`) hoặc từ ngày đang chọn về sau (`FOLLOWING`) qua `POST /api/v1/bookings/{id}/series-update`.
- **Gói Nâng cấp AI Giọng nói (`daily_report_voice.rs`) & Quét Ảnh Phiếu Giấy OCR (`daily_report_ocr.rs`) + Tinh gọn App Tài xế:** Luồng trạng thái rõ ràng `Chưa đón → Đang đi đón → Khách trên xe → Hoàn thành` (3 nút thao tác tiến), tối giản Tab 2 chỉ giữ các khối cốt lõi và nâng cao độ chính xác nhận dạng phiếu giấy / giọng nói tiếng Việt.

### 9.3. Kết quả Kiểm thử Tự động Mới Nhất (`253 / 253` Kịch bản PASS — 100%)
- `web-admin` (Vitest + Nuxt Typecheck): **120 / 120 PASS** (`26` test suites, `0` type errors)
- `api-server` (Rust Cargo Workspace Tests): **61 / 61 PASS** (`4` workspace crates)
- `customer-app` (Flutter Test + Analyze): **36 / 36 PASS** (`0` issues)
- `driver-app` (Flutter Test + Analyze): **36 / 36 PASS** (`0` issues)
