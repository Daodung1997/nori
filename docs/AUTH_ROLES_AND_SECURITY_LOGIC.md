# Tài Liệu Nghiệp Vụ Xác Thực, Phân Quyền 5 Vai Trò (`R01`–`R05`), Phê Duyệt Doanh Nghiệp & Bảo Mật Hệ Thống

> **Phạm vi tài liệu:** Đặc tả toàn bộ cơ chế định danh tài khoản, phân tách 3 cổng đăng nhập, phân quyền RBAC 5 vai trò, quy trình tự đăng ký & phê duyệt thành viên doanh nghiệp, chính sách OTP khôi phục mật khẩu, đăng nhập sinh trắc học (Face ID) và các chốt bảo mật trọng yếu của hệ thống NORI.

---

## 1. Mô Hình 5 Vai Trò (`R01`–`R05`) & Phân Tách 3 Cổng Đăng Nhập

Hệ thống sử dụng **1 bảng định danh gốc duy nhất (`accounts`)** để đảm bảo không trùng lặp thông tin liên hệ trên toàn hệ thống, nhưng **tách biệt cứng 3 cổng đăng nhập** tương ứng với 3 ứng dụng độc lập.

```mermaid
flowchart LR
    subgraph Portals["3 CỔNG ĐĂNG NHẬP ĐỘC LẬP"]
        P_WEB["🖥️ Web Admin\nPOST /api/v1/auth/web/login\n(Đăng nhập bằng login_id)"]
        P_DRV["🚘 Driver App\nPOST /api/v1/auth/driver/login\n(Đăng nhập bằng SĐT / Email)"]
        P_CUS["📱 Customer App\nPOST /api/v1/auth/customer/login\n(Đăng nhập bằng SĐT / Email)"]
    end

    subgraph Roles["5 VAI TRÒ HỆ THỐNG (RBAC)"]
        R01["R01 · Quản trị / Điều phối viên\n(Toàn quyền vận hành hệ thống)"]
        R02["R02 · Tài xế NORI\n(Do Admin cấp, không tự đăng ký)"]
        R03["R03 · Quản lý KH Doanh nghiệp\n(Tự khởi tạo khi tạo KH DN · Duyệt R04 & đơn xe)"]
        R04["R04 · Nhân viên KH Doanh nghiệp\n(Tự đăng ký qua Mã DN -> R03 hoặc R01 duyệt)"]
        R05["R05 · Khách hàng Cá nhân / Vãng lai\n(Tự đăng ký -> Kích hoạt ACTIVE ngay)"]
    end

    P_WEB -->|"Chỉ chấp nhận"| R01
    P_DRV -->|"Chỉ chấp nhận"| R02
    P_CUS -->|"Chỉ chấp nhận"| R03
    P_CUS -->|"Chỉ chấp nhận"| R04
    P_CUS -->|"Chỉ chấp nhận"| R05
```

### Bảng Đặc Tả Chi Tiết 5 Vai Trò

| Mã Role | Tên vai trò | Ứng dụng sử dụng | Cách thức tạo tài khoản | Quyền hạn cốt lõi |
| :-: | :--- | :--- | :--- | :--- |
| **`R01`** | Quản trị viên / Điều phối viên (Operator) | **Web Admin** (`/login`) | Admin cấp trên màn Quản lý Tài khoản Admin (`/admin-accounts`) hoặc Seed gốc. | Toàn quyền quản trị Master Data (Chi nhánh, Xe, Tài xế, Khách hàng, Hợp đồng), Bảng điều phối `/dispatch`, Cảnh báo sáng `/morning-alerts`, Đối soát Km `/mileage`, Chat tất cả phòng, Cấu hình SMTP & Phiên bản App. |
| **`R02`** | Tài xế (Driver) | **Driver App** (`SCR_DRV_001`) | **Chỉ do Admin `R01` tạo** trên màn Quản lý Tài xế (`/drivers`). Không có chức năng tự đăng ký. | Check-in nhận ca sáng kèm GPS, xem ca chạy *Hôm nay / Sắp tới / Lịch KH*, bấm 3 bước tiến trình 1 chiều, đổi xe trong ngày, xem Km GPS tự động, Chat nhóm chuyến & Chat 1-1 với Admin. |
| **`R03`** | Quản lý Khách hàng Doanh nghiệp | **Customer App** (`SCR_CUS_001`) | **Tự động khởi tạo 1 tài khoản `R03` (`ACTIVE`) ngay khi Admin tạo mới Khách hàng Doanh nghiệp** (`/customers/form`), hoặc Admin tạo bổ sung trên `/customer-accounts`. | Lên lịch trình đi lại, báo nghỉ xe hợp đồng tháng (`Monthly-Off`), xem lịch sử & vượt Km của công ty, **phê duyệt / từ chối nhân viên `R04` gia nhập công ty** và **duyệt yêu cầu đặt xe chung** (`SCR_CUS_008`). |
| **`R04`** | Nhân viên Khách hàng Doanh nghiệp | **Customer App** (`SCR_CUS_001` / `002`) | Tự đăng ký trên App kèm **Mã công ty (`company_code`)** hoặc do Admin tạo trực tiếp. | Nếu tự đăng ký: ở trạng thái `PENDING` chờ **`R03` cùng công ty duyệt trên App** (hoặc **Admin `R01` bấm `✓ Duyệt ngay` 1 chạm trên Web Admin**). Sau khi `ACTIVE`: lên lịch trình cá nhân, theo dõi GPS xe đón, xem trạng thái phê duyệt (*View-Only*), Chat 3 bên & 1-1 Admin. |
| **`R05`** | Khách hàng Cá nhân / Đặt lẻ | **Customer App** (`SCR_CUS_001` / `002`) | Tự đăng ký trên App (không nhập mã công ty) hoặc do Admin tạo hồ sơ Cá nhân All-in-One (`/customers`). | Kích hoạt `ACTIVE` ngay sau khi đăng ký; tự tạo hồ sơ `customer_profiles` loại `INDIVIDUAL`; lên lịch đặt xe, theo dõi bản đồ GPS xe đón, Chat 3 bên & 1-1 Admin. |

---

## 2. Khởi Tạo Tự Động Quản Lý Doanh Nghiệp `R03`, Tự Đăng Ký Khách Hàng & Phê Duyệt 2 Kênh

- **Vị trí mã nguồn:**
  - Web Admin: `web-admin/src/pages/customers/form.vue`, `pages/customer-accounts/index.vue`, `pages/customers/detail.vue`, `pages/contracts/form.vue`
  - Customer App: `customer-app/lib/screens/scr_cus_002_signup.dart`, `scr_cus_008_approvals.dart`
  - Backend: `POST /api/v1/customers` (`routes/customers.rs`), `POST /api/v1/auth/customer/register` & `POST /api/v1/auth/accounts/{id}/approve` (`routes/auth.rs`), `GET /api/v1/corporate/approvals` & `POST /api/v1/corporate/member-requests/{id}/review` (`routes/customers.rs`)

```mermaid
sequenceDiagram
    actor Adm as "Admin R01 (Web Admin)"
    participant API as "Rust API Server"
    participant DB as "PostgreSQL (accounts + member_requests)"
    actor Mgr as "Quản lý DN R03 (Customer App)"
    actor Stf as "Nhân viên DN R04 (Customer App)"

    Note over Adm,DB: 1. Tạo Khách hàng Doanh nghiệp mới -> Tự động cấp sẵn 1 Tài khoản Quản lý R03 (ACTIVE)
    Adm->>API: "POST /api/v1/customers (type = CORP, company_code = SAKURA-VN)"
    API->>DB: "INSERT customer_profiles + Tự khởi tạo 1 tài khoản R03 (status = ACTIVE)"
    API-->>Adm: "201 Created (Sẵn sàng chọn R03 để lập Hợp đồng ngay)"

    Note over Stf,DB: 2. Nhân viên mới tự đăng ký trên App kèm Mã công ty -> Trạng thái PENDING
    Stf->>API: "POST /api/v1/auth/customer/register (company_code = SAKURA-VN)"
    API->>DB: "INSERT accounts (role = R04, status = PENDING) + corporate_member_requests (PENDING)"
    API-->>Stf: "Chờ phê duyệt (MSG-AUTH-E03 nếu cố đăng nhập sớm)"

    alt Kênh A: Quản lý R03 cùng công ty duyệt trên App Khách hàng (SCR_CUS_008)
        Mgr->>API: "POST /api/v1/corporate/member-requests/{req_id}/review (APPROVE)"
        API->>DB: "UPDATE accounts.status = ACTIVE + request = APPROVED + Gửi EML_CORP_001"
    else Kênh B: Admin R01 bấm nút 'Duyệt ngay' 1 chạm trên Web Admin (/customer-accounts hoặc /customers/detail)
        Adm->>API: "POST /api/v1/auth/accounts/{account_id}/approve"
        API->>DB: "UPDATE accounts.status = ACTIVE + Đồng bộ corporate_member_requests = APPROVED"
    end
```

### 2.1. Tự động khởi tạo Tài khoản Quản lý `R03` khi Tạo mới Khách hàng Doanh nghiệp (`CORPORATE`)
- Để giải quyết triệt để bài toán *"Một khách hàng doanh nghiệp mới cần tối thiểu 1 tài khoản quản lý để gắn người đại diện/phê duyệt khi tạo Hợp đồng"*, `POST /api/v1/customers` khi nhận `type = 'CORP'` sẽ **tự động khởi tạo đồng thời 1 tài khoản `accounts` với `role = 'R03'` và `status = 'ACTIVE'`** gắn thẳng vào `customer_profile_id` vừa tạo:
  - Trên màn `/customers/form`, khối **`🔑 Tài khoản Quản lý Doanh nghiệp khởi tạo (Vai trò R03 · Đang hoạt động)`** cung cấp nút **`⚡ Gợi ý nhanh theo Mã DN`** (`initial_manager_name`, `initial_manager_phone`, `initial_manager_email`, `initial_manager_password` chuẩn Mức 1).
  - Ngay cả khi gọi API tạo nhanh chỉ truyền `contact_info`, Backend tự bóc tách Họ tên / SĐT từ `contact_info` (hoặc sinh SĐT không trùng & email `manager.<slug>@corp.nori-car.vn`) để đảm bảo 100% doanh nghiệp mới đều có ngay tối thiểu 1 tài khoản `R03` hoạt động.
  - Khi mở `/contracts/form` và chọn doanh nghiệp vừa tạo, giao diện tự động điền sẵn tài khoản `R03` này vào ô **Người phê duyệt (`approverId`)** và **Tài khoản sử dụng hợp đồng (`assignedUserIds`)**.

### 2.2. Hai Nhánh Tự Đăng Ký trên App & Cơ Chế Phê Duyệt Tài Khoản `PENDING`

1. **Nhánh 1 — Đăng ký Khách hàng Cá nhân (`R05`, để trống `company_code`):**
   - Kiểm tra tính duy nhất toàn cục của `phone` và `email` trên toàn bảng `accounts` (`MSG-WEB-E04` / `MSG-WEB-E06`).
   - Tự động khởi tạo 1 hồ sơ `customer_profiles` mới (`profile_type = 'INDIVIDUAL'`, mã `IND-XXXX`) và 1 tài khoản `accounts` (`role = 'R05'`, **`status = 'ACTIVE'`**) — đăng nhập sử dụng App ngay lập tức.

2. **Nhánh 2 — Đăng ký Nhân viên Doanh nghiệp (`R04`, có nhập `company_code`):**
   - Tra cứu `customer_profiles` theo `UPPER(company_code)` với `profile_type = 'CORP'`. Nếu mã công ty không tồn tại -> trả lỗi `MSG-AUTH-E02`.
   - Khởi tạo tài khoản `accounts` với `role = 'R04'`, **`status = 'PENDING'`**, gắn `customer_profile_id` của doanh nghiệp đó, đồng thời ghi 1 yêu cầu vào bảng `corporate_member_requests` (`status = 'PENDING'`).
   - Khi đang `PENDING`, mọi nỗ lực đăng nhập App đều bị chặn với thông báo chờ phê duyệt (`MSG-AUTH-E03`).
   - **Hai kênh có thẩm quyền phê duyệt tài khoản `PENDING`:**
     - **Kênh 1 — Quản lý Doanh nghiệp `R03` trên App Khách hàng (`SCR_CUS_008`):** Mọi tài khoản có `accounts.role = 'R03'` và cùng `accounts.customer_profile_id` với nhân viên `PENDING` đều nhìn thấy yêu cầu và bấm **Phê duyệt (`APPROVE`)** (chuyển `ACTIVE` + gửi `EML_CORP_001`) hoặc **Từ chối (`REJECT`)** (chuyển `LOCKED` + ghi lý do).
     - **Kênh 2 — Admin `R01` trên Web Admin (`/customer-accounts` & `/customers/detail`):** Dòng tài khoản có trạng thái `Chờ phê duyệt (PENDING)` hiển thị trực tiếp nút xanh **`✓ Duyệt ngay`** (`POST /api/v1/auth/accounts/{id}/approve`) kèm nút **`Từ chối / Khóa`**, giúp Admin kích hoạt 1 chạm và tự động đồng bộ trạng thái `APPROVED` vào `corporate_member_requests`.
   - **Lưu ý phân biệt Cột Phân quyền Hệ thống (`accounts.role`) và Chức danh Mô tả (`dept_vi`):**
     - Quyền phê duyệt của Quản lý doanh nghiệp (ví dụ *"Trưởng phòng Hành chính của SAKURA-VN"*) được quyết định **100% bởi cặp khóa dữ liệu cứng `accounts.role = 'R03'` + `accounts.customer_profile_id = 'CP-01'`**, hoàn toàn **không** phụ thuộc vào chuỗi văn bản tự do ở trường phòng ban/chức danh `dept_vi` / `dept_ja` / `dept_en` (trường text này chỉ dùng để hiển thị chức danh trên giao diện).

---

## 3. Chính Sách Mật Khẩu, Khôi Phục Mật Khẩu Qua OTP & Face ID

| Nghiệp vụ | Quy tắc & Tham số kỹ thuật | Vị trí xử lý trong Backend |
| :--- | :--- | :--- |
| **Chuẩn mật khẩu Mức 1 (Bảo vệ 3 lớp)** | Độ dài **8–64 ký tự**, không chứa khoảng trắng, bắt buộc có **ít nhất 1 chữ cái và 1 chữ số** (`MSG-AUTH-E05`). Bảo mật **3 lớp**: `HMAC-SHA256` Server Pepper (`pep:v1:`) -> **`Argon2id`** (muối ngẫu nhiên 128-bit) -> Mã hóa lưu trữ **`AES-256-GCM`** (`enc:v1:...`). | `api-server/src/domain/{validation,crypto_vault}.rs` |
| **Yêu cầu mã OTP quên mật khẩu** | `POST /api/v1/auth/otp/request`: Sinh mã OTP ngẫu nhiên **6 chữ số**, thời hạn hiệu lực **5 phút** (`300s`), thời gian chờ gửi lại (**Cooldown**) **60 giây**. Mã OTP được lưu dưới dạng **`HMAC-SHA256` (`otp:v1:<64-hex>`)** (không lưu plaintext trong DB). Gửi email mẫu `EML_AUTH_001` theo ngôn ngữ tài khoản. | `api-server/src/routes/auth.rs` (bảng `otp_verifications`) |
| **Đặt lại mật khẩu bằng OTP** | `POST /api/v1/auth/password/reset`: Xác thực mã OTP qua `HMAC-SHA256` theo thời gian hằng số (`verify_otp_code` chống timing attack). Nếu nhập sai quá **5 lần liên tiếp** (`attempts >= 5`), mã OTP tự động bị hủy hiệu lực (`MSG-AUTH-E04`). Khi đổi mật khẩu thành công: cập nhật `password_hash` mới và **thu hồi toàn bộ Refresh Token + vô hiệu hóa tức thì mọi JWT cũ** nhờ cơ chế `pwd_fp`. | `api-server/src/routes/auth.rs` |
| **Đăng nhập Sinh trắc học (Face ID / Touch ID)** | Khi người dùng bật `face_id_enabled` trong Cài đặt (`PATCH /api/v1/auth/settings`), lần đăng nhập mật khẩu thành công sẽ cấp riêng một `biometric_token` có nhãn `token_use = "biometric"`. Khi sang ngày mới (hết phiên ngày hôm trước), `biometric_token` trên thiết bị vẫn được bảo toàn mã hóa để người dùng mở khóa **1 chạm** cho ngày làm việc mới, nhưng tuyệt đối bị từ chối (`401`) nếu gọi trực tiếp API nghiệp vụ hoặc WebSocket! | `api-server/src/auth_guard.rs` (`issue_biometric_jwt`, `verify_active_jwt`) |

---

## 4. Các Cơ Chế Bảo Mật Hệ Thống Trọng Yếu (Security Architecture)

Hệ thống đã được gia cố nhiều lớp bảo mật cấp độ Production tại `api-server/src/auth_guard.rs`, `auth.rs`, `lib.rs` và `s3_storage.rs`:

1. **Xác thực JWT đối chiếu trạng thái DB thời gian thực (`verify_active_jwt`):**
   - Mỗi request có `Authorization: Bearer <token>` không chỉ kiểm tra chữ ký và hạn `exp` của JWT, mà còn đối chiếu trực tiếp vào PostgreSQL:
     - Tài khoản phải còn tồn tại và có `status = 'ACTIVE'` (nếu Admin vừa khóa tài khoản `LOCKED`, ngay giây tiếp theo mọi thao tác của tài khoản đó bị chặn `401` tức thì, không phải đợi hết hạn JWT).
     - Kiểm tra dấu vân tay mật khẩu **`pwd_fp` (16 ký tự SHA-256 của `password_hash`)**: Khi người dùng hoặc Admin đổi mật khẩu, mọi Access Token và Biometric Token đang lưu trên các thiết bị khác tự động mất hiệu lực ngay lập tức.
     - Tự động đồng bộ lại `role`, `customer_profile_id`, `driver_id` mới nhất từ DB vào `AuthUser` (chống leo thang đặc quyền nếu tài khoản vừa bị hạ quyền).

2. **Cơ chế Refresh Token Rotation trong ngày & Bắt buộc Đăng nhập lại `1 lần/ngày` (`00:00+07:00`):**
   - **Tự động gia hạn mượt trong ngày làm việc:** Access Token có thời hạn ngắn (`60 phút`, cắt trần tại `00:00:00+07:00` ngày kế tiếp); Refresh Token là chuỗi ngẫu nhiên mật mã 256-bit (`rt_<64 hex>`), **chỉ lưu bản băm SHA-256 (`token_hash`) trong DB**, tự động xoay vòng (`rotation` + chống replay theo `family_id`) tại `POST /api/v1/auth/refresh` để không bao giờ ngắt quãng tài xế/khách hàng trong ngày.
   - **Chốt đăng nhập lại mỗi ngày 1 lần theo múi giờ Việt Nam (`UTC+7`):** Cả Access JWT (`Claims.login_day`) và họ `refresh_tokens` (`login_day_vn`, `expires_at = next_vietnam_midnight_utc`) đều khóa cứng vào ngày dương lịch đăng nhập (`YYYY-MM-DD`). Khi xoay vòng Refresh Token trong ngày, token mới **kế thừa nguyên trần `00:00:00+07:00`** (không cộng dồn thêm 30 ngày). Ngay khi bước sang ngày mới (`00:00+07:00`), cả Backend (`verify_active_jwt`, `/auth/refresh` -> `401 MSG-AUTH-E99` `DAILY_RELOGIN_REQUIRED`) lẫn 3 Client (`customer-app`, `driver-app`, `web-admin` khi mở app, quay lại foreground, hoặc timer nền 25–30s) đều tự động kết thúc phiên ngày cũ, chuyển về màn đăng nhập kèm thông báo bảo mật ngày mới (vẫn giữ Face ID / Vân tay để xác thực 1 chạm).

3. **Mã hóa Mật mã Học Cấp Cao Nhất cho SĐT, Mật khẩu, OTP, API Keys & Bộ nhớ Thiết bị (`crypto_vault.rs` & `nkv:v1`):**
   - **Tách khóa chuyên biệt (Domain-Separated Subkeys):** Từ khóa chủ `NORI_MASTER_ENCRYPTION_KEY` (hoặc dẫn xuất xác định từ `JWT_SECRET`), hệ thống dẫn xuất 4 khóa con 256-bit độc lập bằng `HMAC-SHA256`: `aead_key`, `phone_bidx_key`, `phone_last4_bidx_key`, và `pepper_key`.
   - **Số điện thoại (`AES-256-GCM` tại DB + `HMAC-SHA256 Blind Index` + Giải mã Hiển thị Hợp lệ để Gọi điện):** Toàn bộ cột SĐT trong PostgreSQL (`accounts.phone`, `customer_profiles.phone`, `corporate_member_requests.phone`, `bookings.guest_phone`, `customer_calendar_schedules.passenger_phone`, `driver_checkins.driver_phone`, `morning_noshow_alerts.driver_phone`) được mã hóa xác thực **`AES-256-GCM`** với nonce 96-bit ngẫu nhiên (`enc:v1:<nonce>:<ciphertext_tag>`, AAD `nori:vault:v1`). Để đăng nhập, kiểm tra trùng lặp và tìm kiếm `O(1)` mà không lộ số gốc trong DB, `accounts` và `customer_profiles` duy trì chỉ mục mù **`phone_bidx`** (`bidx:v1:<32-hex>`, Unique Index) và **`phone_last4_bidx`** (`l4:v1:<24-hex>`). Khi trả dữ liệu cho người dùng đã xác thực trên Web Admin, App Khách hàng và App Lái xe, tầng phản hồi tự động giải mã (`decrypt_phone`) để hiển thị rõ số điện thoại thực phục vụ đối chiếu và bấm gọi `tel:` trực tiếp.
   - **Mật khẩu & Mã OTP:** Mật khẩu kết hợp **Server Pepper (`HMAC-SHA256`) + `Argon2id` + `AES-256-GCM` (`enc:v1:...`)**; mã OTP băm **`HMAC-SHA256` (`otp:v1:...`)**.
   - **Khóa tích hợp bên thứ ba & SMTP (`system_configs` & `smtp_settings`):** Toàn bộ khóa Vietmap, Google Maps/Routes, Gemini/OpenAI/OCR.space và `smtp_password` đều được mã hóa **`AES-256-GCM` (`enc:v1:...`)** trong DB, chỉ giải mã trên RAM tại thời điểm gọi HTTPS/SMTP ra ngoài và luôn ẩn (`••••` / `****`) trên mọi API quản trị. Khi khởi động server, `migrate_sensitive_data_at_rest` tự động rà quét và mã hóa toàn bộ dữ liệu cũ còn ở dạng plaintext một cách an toàn (idempotent).
   - **Bộ nhớ cục bộ trên App & Trình duyệt (`nkv:v1`):** Các khóa nhạy cảm lưu trên thiết bị (`*_token`, `*_ident`, `*_phone`, `*_account_id`, `*_driver_id`, `*_login_day`, `nori_v02_auth_account`) trên cả iOS/Android/Web đều được mã hóa luồng kèm thẻ xác thực MAC (`nkv:v1:<nonce>:<ciphertext>:<mac_tag>`).

4. **Chống Brute-Force bằng Rate Limiter trong bộ nhớ (`state.rate_limiter`):**
   - Giới hạn tốc độ đăng nhập trên cả 3 cổng (`web_login`, `cus_login`, `drv_login` — tối đa **10 lần thử sai / 60 giây** cho mỗi định danh/IP) và giới hạn tần suất yêu cầu OTP, trả về `429 Too Many Requests` khi vượt ngưỡng.

5. **Kiểm soát Phân quyền Chéo Công ty / Cá nhân (Chống IDOR):**
   - Các API nhạy cảm đều khóa theo `AuthUser`:
     - Khách hàng `R03`/`R04`/`R05` chỉ đọc/sửa được lịch trình, đối soát Km và phòng chat thuộc `account_id` hoặc `customer_profile_id` của chính mình.
     - Tài xế `R02` chỉ đẩy được GPS (`POST /vehicles/{id}/gps`), bấm tiến trình chuyến (`POST /bookings/{id}/step`) và đọc phòng chat của đúng xe/chuyến được phân công cho `driver_id` của mình.
     - Tệp đính kèm chat trên S3 không mở public bucket trực tiếp mà đi qua tầng kiểm tra quyền thành viên phòng chat tại `/api/v1/chat/attachments/{att_id}/preview` & `/download` kèm header bảo mật `Content-Security-Policy: default-src 'none'` và `X-Content-Type-Options: nosniff`.

6. **Màn hình Chào mừng Kiểm tra Phiên Khởi động (Startup Verification Splash), Nhớ Link Đích & Chống Autofill Nhầm Tài khoản:**
   - **Màn hình Chào mừng đồng bộ trên cả 3 ứng dụng (`NoriAdminStartupSplash.vue`, `NoriCustomerStartupSplash`, `NoriDriverStartupSplash`):** Khi vừa mở ứng dụng hoặc tải lại trang, hệ thống hiển thị màn hình chờ thương hiệu NORI để kiểm tra trạng thái token, đối chiếu mốc ngày `00:00+07:00` và tự động refresh token ngầm (nếu còn trong ngày) trước khi điều hướng dứt khoát tới đúng màn hình chính hoặc màn hình đăng nhập — loại bỏ hoàn toàn hiện tượng nháy màn hình Login rồi nhảy sang trang chủ.
   - **Bảo toàn Đường dẫn Đích khi Hết hạn Phiên (`?redirect=...`):** Trên Web Admin (`noriNavigationHistory.ts`), khi người dùng mở một liên kết sâu từ bên ngoài mà token đã hết hạn bị đẩy về `/login`, ngay sau khi đăng nhập thành công hệ thống tự động đưa người dùng quay trở lại đúng trang và tham số truy vấn trước đó.
   - **Đồng bộ Tức thì Danh sách Phê duyệt `R03` (`SCR_CUS_008`):** Khi Quản lý `R03` bấm Phê duyệt hoặc Từ chối nhân viên mới / yêu cầu chuyến xe trên App Khách hàng, bản ghi được loại bỏ ngay khỏi danh sách `PENDING` và đồng bộ chặt với Backend để không bị hiển thị lặp lại.
   - **Chặn Trình duyệt Tự động Điền (Password Manager Anti-Autofill) trên các Form Edit Quản trị:** Các màn chỉnh sửa tài khoản/cấu hình trên Web Admin (`/drivers/form`, `/admin-accounts/form`, `/customer-accounts/form`, `/customers/form`, `/settings`, `/map-settings`, `EmailSmtpConfigModal`) áp dụng cơ chế khóa `resolveSafeManagementSecretInputType` + `isHydrating` trong `useFormValidation.ts`, ngăn Chrome Password Manager tự bơm tài khoản Admin đang lưu vào ô Email/Mật khẩu của người dùng khác hoặc kích hoạt báo lỗi validate giả khi vừa mở trang.
   - **6 Tài khoản Demo/Test Cố định Không Trùng Lịch trên 3 Cổng Đăng nhập:** Mỗi màn hình đăng nhập được gắn sẵn 2 nút chọn nhanh tài khoản kiểm thử thuộc 2 vai trò/nhóm khác nhau (Web Admin: 2 tài khoản `R01` Quản trị & Điều hành; Customer App: `R03` Quản lý có quyền duyệt & `R04`/`R05` Nhân viên/Cá nhân; Driver App: 2 tài xế `R02` Xe cố định & Xe điều phối), toàn bộ đều có lịch điều phối sạch không trùng lặp.
