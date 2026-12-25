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
        R03["R03 · Quản lý KH Doanh nghiệp\n(Đặt lịch + Duyệt nhân viên & đơn xe chung)"]
        R04["R04 · Nhân viên KH Doanh nghiệp\n(Tự đăng ký qua Mã công ty -> Chờ R03 duyệt)"]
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
| **`R03`** | Quản lý Khách hàng Doanh nghiệp | **Customer App** (`SCR_CUS_001`) | Do Admin `R01` khởi tạo và gán làm người đại diện/phê duyệt của Công ty (`/customer-accounts` / `/contracts`). | Lên lịch trình đi lại, báo nghỉ xe hợp đồng tháng (`Monthly-Off`), xem lịch sử & vượt Km của công ty, **phê duyệt / từ chối nhân viên `R04` gia nhập công ty** và **duyệt yêu cầu đặt xe chung** (`SCR_CUS_008`). |
| **`R04`** | Nhân viên Khách hàng Doanh nghiệp | **Customer App** (`SCR_CUS_001` / `002`) | Tự đăng ký trên App kèm **Mã công ty (`company_code`)** hoặc do Admin tạo trực tiếp. | Nếu tự đăng ký: ở trạng thái `PENDING` chờ `R03` cùng công ty phê duyệt mới đăng nhập được. Sau khi `ACTIVE`: lên lịch trình cá nhân, theo dõi GPS xe đón, xem trạng thái phê duyệt (chế độ *View-Only*), Chat 3 bên & 1-1 Admin. |
| **`R05`** | Khách hàng Cá nhân / Đặt lẻ | **Customer App** (`SCR_CUS_001` / `002`) | Tự đăng ký trên App (không nhập mã công ty) hoặc do Admin tạo hồ sơ Cá nhân All-in-One (`/customers`). | Kích hoạt `ACTIVE` ngay sau khi đăng ký; tự tạo hồ sơ `customer_profiles` loại `INDIVIDUAL`; lên lịch đặt xe, theo dõi bản đồ GPS xe đón, Chat 3 bên & 1-1 Admin. |

---

## 2. Quy Trình Tự Đăng Ký Khách Hàng & Phê Duyệt Nội Bộ Doanh Nghiệp

- **Vị trí mã nguồn:**
  - Frontend: `customer-app/lib/screens/scr_cus_002_signup.dart`, `scr_cus_008_approvals.dart`
  - Backend: `POST /api/v1/auth/customer/register` (`api-server/src/routes/auth.rs`), `GET /api/v1/corporate/approvals` & `POST /api/v1/corporate/member-requests/{id}/review` (`api-server/src/routes/customers.rs`)

### Hai nhánh xử lý khi người dùng bấm "Đăng ký" trên App Khách hàng

1. **Nhánh 1 — Đăng ký Khách hàng Cá nhân (`R05`, để trống `company_code`):**
   - Kiểm tra tính duy nhất toàn cục của `phone` và `email` trên toàn bảng `accounts` (nếu đã trùng với bất kỳ Admin, Tài xế hay Khách hàng nào -> báo lỗi `MSG-WEB-E04` / `MSG-WEB-E06`).
   - Tự động khởi tạo 1 hồ sơ `customer_profiles` mới với `profile_type = 'INDIVIDUAL'` (mã dạng `IND-XXXX`) và 1 tài khoản `accounts` với `role = 'R05'`, **`status = 'ACTIVE'`**.
   - Người dùng có thể đăng nhập sử dụng App ngay lập tức.

2. **Nhánh 2 — Đăng ký Nhân viên Doanh nghiệp (`R04`, có nhập `company_code`):**
   - Tra cứu `customer_profiles` theo `UPPER(company_code)` với `profile_type = 'CORPORATE'`. Nếu mã công ty không tồn tại -> trả lỗi `MSG-AUTH-E02`.
   - Khởi tạo tài khoản `accounts` với `role = 'R04'`, **`status = 'PENDING'`**, gắn `customer_profile_id` của doanh nghiệp đó.
   - Đồng thời ghi 1 yêu cầu vào bảng `corporate_member_requests` (`status = 'PENDING'`).
   - Khi tài khoản đang `PENDING`, nếu cố đăng nhập vào App Khách hàng sẽ nhận thông báo chờ Quản lý doanh nghiệp phê duyệt (`MSG-AUTH-E03`).
   - **Quản lý `R03` xử lý tại màn Phê duyệt (`SCR_CUS_008`):**
     - Bấm **Phê duyệt (`APPROVE`)**: Cập nhật `corporate_member_requests.status = 'APPROVED'`, kích hoạt `accounts.status = 'ACTIVE'`, và gửi email thông báo đơn ngữ `EML_CORP_001` cho nhân viên.
     - Bấm **Từ chối (`REJECT`)**: Cập nhật `corporate_member_requests.status = 'REJECTED'` kèm lý do, chuyển `accounts.status = 'LOCKED'`, và gửi email `EML_CORP_001`.

---

## 3. Chính Sách Mật Khẩu, Khôi Phục Mật Khẩu Qua OTP & Face ID

| Nghiệp vụ | Quy tắc & Tham số kỹ thuật | Vị trí xử lý trong Backend |
| :--- | :--- | :--- |
| **Chuẩn mật khẩu Mức 1** | Độ dài **8–64 ký tự**, không chứa khoảng trắng, bắt buộc có **ít nhất 1 chữ cái và 1 chữ số** (`MSG-AUTH-E05`). Băm mật khẩu bằng thuật toán **`Argon2id`** (`hash_password` / `verify_password`). | `api-server/src/domain/validation.rs` |
| **Yêu cầu mã OTP quên mật khẩu** | `POST /api/v1/auth/otp/request`: Sinh mã OTP ngẫu nhiên **6 chữ số**, thời hạn hiệu lực **5 phút** (`300s`), thời gian chờ gửi lại (**Cooldown**) **60 giây**. Khi sinh mã mới, toàn bộ mã OTP cũ chưa dùng của tài khoản đó bị vô hiệu hóa ngay lập tức. Gửi email mẫu `EML_AUTH_001` theo ngôn ngữ tài khoản. | `api-server/src/routes/auth.rs` (bảng `otp_codes`) |
| **Đặt lại mật khẩu bằng OTP** | `POST /api/v1/auth/password/reset`: So sánh mã OTP theo thời gian hằng số (`constant_time_eq_otp` chống timing attack). Nếu nhập sai quá **5 lần liên tiếp** (`attempt_count >= 5`), mã OTP tự động bị hủy hiệu lực (`MSG-AUTH-E04`). Khi đổi mật khẩu thành công: cập nhật `password_hash` mới và **thu hồi toàn bộ Refresh Token + vô hiệu hóa tức thì mọi JWT cũ** nhờ cơ chế `pwd_fp`. | `api-server/src/routes/auth.rs` |
| **Đăng nhập Sinh trắc học (Face ID / Touch ID)** | Khi người dùng bật `face_id_enabled` trong Cài đặt (`PATCH /api/v1/auth/settings`), lần đăng nhập mật khẩu thành công sẽ cấp riêng một `biometric_token` có nhãn `token_use = "biometric"`. Token này **chỉ dùng được duy nhất tại endpoint đăng nhập Face ID**, tuyệt đối bị từ chối (`401`) nếu ai đó mang đi gọi các API nghiệp vụ hoặc WebSocket thông thường! | `api-server/src/auth_guard.rs` (`issue_biometric_jwt`, `verify_active_jwt`) |

---

## 4. Các Cơ Chế Bảo Mật Hệ Thống Trọng Yếu (Security Architecture)

Hệ thống đã được gia cố nhiều lớp bảo mật cấp độ Production tại `api-server/src/auth_guard.rs`, `auth.rs`, `lib.rs` và `s3_storage.rs`:

1. **Xác thực JWT đối chiếu trạng thái DB thời gian thực (`verify_active_jwt`):**
   - Mỗi request có `Authorization: Bearer <token>` không chỉ kiểm tra chữ ký và hạn `exp` của JWT, mà còn đối chiếu trực tiếp vào PostgreSQL:
     - Tài khoản phải còn tồn tại và có `status = 'ACTIVE'` (nếu Admin vừa khóa tài khoản `LOCKED`, ngay giây tiếp theo mọi thao tác của tài khoản đó bị chặn `401` tức thì, không phải đợi hết hạn JWT).
     - Kiểm tra dấu vân tay mật khẩu **`pwd_fp` (16 ký tự SHA-256 của `password_hash`)**: Khi người dùng hoặc Admin đổi mật khẩu, mọi Access Token và Biometric Token đang lưu trên các thiết bị khác tự động mất hiệu lực ngay lập tức.
     - Tự động đồng bộ lại `role`, `customer_profile_id`, `driver_id` mới nhất từ DB vào `AuthUser` (chống leo thang đặc quyền nếu tài khoản vừa bị hạ quyền).

2. **Cơ chế Refresh Token Rotation & Lưu Hash SHA-256 (`refresh_tokens`):**
   - Access Token có thời hạn ngắn; Refresh Token là chuỗi ngẫu nhiên mật mã 256-bit (`rt_<64 hex>`), **chỉ lưu bản băm SHA-256 (`token_hash`) trong DB**, quản lý theo họ phiên đăng nhập (`family_id`) tại `/api/v1/auth/refresh` và thu hồi sạch khi gọi `/api/v1/auth/logout`.

3. **Chống Brute-Force bằng Rate Limiter trong bộ nhớ (`state.rate_limiter`):**
   - Giới hạn tốc độ đăng nhập trên cả 3 cổng (`web_login`, `cus_login`, `drv_login` — tối đa **10 lần thử sai / 60 giây** cho mỗi định danh/IP) và giới hạn tần suất yêu cầu OTP, trả về `429 Too Many Requests` khi vượt ngưỡng.

4. **Kiểm soát Phân quyền Chéo Công ty / Cá nhân (Chống IDOR):**
   - Các API nhạy cảm đều khóa theo `AuthUser`:
     - Khách hàng `R03`/`R04`/`R05` chỉ đọc/sửa được lịch trình, đối soát Km và phòng chat thuộc `account_id` hoặc `customer_profile_id` của chính mình.
     - Tài xế `R02` chỉ đẩy được GPS (`POST /vehicles/{id}/gps`), bấm tiến trình chuyến (`POST /bookings/{id}/step`) và đọc phòng chat của đúng xe/chuyến được phân công cho `driver_id` của mình.
     - Tệp đính kèm chat trên S3 không mở public bucket trực tiếp mà đi qua tầng kiểm tra quyền thành viên phòng chat tại `/api/v1/chat/attachments/{att_id}/preview` & `/download` kèm header bảo mật `Content-Security-Policy: default-src 'none'` và `X-Content-Type-Options: nosniff`.
