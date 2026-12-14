# NORI (ノリ) v0.2 — Rust Backend API Server (`api-server/`)

Máy chủ REST API + WebSocket hiệu năng cao viết bằng **Rust (`Axum 0.8` + `Tokio` + `SQLx` + `Argon2id` + `JWT`)**, hiện thực hóa 100% nghiệp vụ từ **53 tab** của `docs/SPEC-BUS SUPPORT.xlsx` cho cả 3 phân hệ:
- **Web Admin (`R01`)**: `SCR_WEB_001` → `SCR_WEB_019`
- **Customer App (`R03`, `R04`, `R05`)**: `SCR_CUS_001` → `SCR_CUS_010`
- **Driver App (`R02`)**: `SCR_DRV_001` → `SCR_DRV_007`

## 1. Chạy nhanh Zero-Config & Kiểm thử

Mặc định server tự động khởi tạo CSDL SQLite nhúng tại `data/nori.db`, chạy migration 21 bảng 3NF (`migrations/0001_init.sql`) và nạp dữ liệu mẫu chuẩn NORI v0.2:

```bash
cd api-server
cp .env.example .env

# Chạy bộ kiểm thử tích hợp E2E toàn bộ Business Rules
cargo test

# Khởi động máy chủ API tại http://0.0.0.0:8088
cargo run
```

Nếu triển khai với **PostgreSQL 16** (ví dụ container `vndrivez_postgres` cổng `5438`), sử dụng lược đồ chuẩn tại `migrations_postgres/0001_init_postgres.sql` và cấu hình `DATABASE_URL` trong `.env`.

## 2. Nhóm Endpoint Chính (`/api/v1`)

| Nhóm | Endpoints tiêu biểu | Nghiệp vụ & Mã SPEC |
| :--- | :--- | :--- |
| **Auth & OTP** | `POST /auth/web/login`, `/auth/customer/login`, `/auth/customer/register`, `/auth/driver/login`, `/auth/otp/request`, `/auth/password/reset`, `GET /auth/me`, `PATCH /auth/settings` | `BR-AUTH-01`: Tách biệt 3 cổng đăng nhập, chống trùng SĐT/Email/Login ID toàn cục, Mật khẩu Mức 1 (`Argon2id`), OTP 6 số (5 phút, cooldown 60s, khóa sau 5 lần sai). |
| **Điều phối & Đặt xe** | `GET /dispatch/board`, `/dispatch/matrix`, `/dispatch/available-vehicles`, `POST /bookings`, `PUT /bookings/{id}`, `POST /bookings/customer-request`, `POST /bookings/{id}/send-confirmation-email`, `POST /monthly-off` | `BR-BOOK-01`, `BR-POOL-01`, `BR-SALES-01`: 5 tab điều phối, nối chuyến `+`, chống trùng lịch + buffer `Q-02`, kiểm tra bằng lái `B2..E`, giữ nguyên mã `BK-YYMM-XXXX` khi chốt Đơn nháp, gửi Email đơn ngữ `[M]`. |
| **Khách hàng & Duyệt 2 lớp** | `GET /customers`, `GET /customers/{id}`, `POST /customers`, `/accounts/customers`, `/accounts/admins`, `/corporate/approvals`, `POST /corporate/member-requests/{id}/review`, `POST /corporate/booking-requests/{id}/review` | `BR-CORP-01`, `SCR_WEB_009-1/2`: Chi tiết 3 khối phẳng có 2 phân trang độc lập, tạo KH Cá nhân All-in-One, Quản lý `R03` phê duyệt nhân viên & đơn đặt xe `R04`. |
| **Hợp đồng 1 Xe** | `GET /contracts`, `POST /contracts`, `PUT /contracts/{id}`, `POST /contracts/{id}/clone`, `POST /contracts/{id}/generate-monthly-bookings` | `BR-RENT-01`: Nguyên tắc 1 Hợp đồng = 1 Xe, nhân bản HĐ nhanh, tự sinh lịch đầu tháng `CT-YYMM-XXXX`, cảnh báo sắp hết hạn `<= 30` ngày. |
| **Đội xe, Tài xế & Chi nhánh** | `/branches`, `/vehicles`, `/vehicles/{id}/maintenance`, `/vehicles/{id}/warmup`, `/drivers`, `/drivers/leaves`, `/drivers/{id}/leaves` | `BR-FLEET-01`, `Q-04`: Chi nhánh động, khóa bảo dưỡng/nghỉ phép tự chuyển chuyến sang `NEED_SUB`, xếp lịch nổ máy xe đỗ `>= 5` ngày. |
| **Tiến trình Tài xế & Đối soát Km** | `GET /driver/trips/today`, `POST /driver/trips/{id}/step`, `POST /driver/gps`, `GET /mileage/settlements`, `PATCH /mileage/settlements/{id}/adjust`, `POST /mileage/settlements/{id}/settle`, `GET /mileage/export.csv` | `BR-KM-01`, `Q-01`: Tiến trình 3 bước 1 chiều (`PICKUP -> ONBOARD -> DONE`), tự cộng dồn Km GPS phục vụ, điều chỉnh mất sóng GPS hầm/cao tốc, chốt khóa phụ thu & xuất CSV. |
| **Chat Dịch 3 Bên & Chuông Web** | `GET /chat/rooms`, `GET/POST /chat/rooms/{id}/messages`, `WS /ws/chat`, `GET /notifications`, `PATCH /notifications/{id}/read`, `POST /notifications/read-all`, `GET /emails/outbox` | `BR-LANG-01`, `COMMON-WEB-NOTIF`: Đặt tên phòng theo góc nhìn, dịch lazy theo khung nhìn + lưu cache DB, WebSocket thời gian thực, Chuông Web 5 nguồn sự kiện không tự xóa. |
