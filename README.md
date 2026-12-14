# NORI (ノリ) v0.2 — Hệ thống Cho thuê & Điều phối Xe Đa ngôn ngữ (VI / JA / EN)

Monorepo gồm **3 phân hệ độc lập** (tổng cộng **37 màn hình**: 1 trang Hub + 19 màn Web Admin + 10 màn App Khách hàng + 7 màn App Tài xế), được tách sẵn tầng **Repository / Mock Data** để dễ dàng kết nối REST API thật ở giai đoạn tiếp theo.

---

## 1. Cấu trúc Thư mục Dự án

```text
VnDriverZ/
├── web-admin/      # Web Quản trị & Điều phối (Nuxt 3 + Vue 3 + Tailwind CSS v4 + TypeScript)
│   ├── src/
│   │   ├── pages/              # Trang Hub (index.vue) + 19 màn hình SCR_WEB_001..SCR_WEB_019
│   │   ├── components/nori/    # Header, Notification Bell, Prototype Bar, Pagination, Toast
│   │   ├── composables/        # useNori.ts (Reactive Store, i18n VI/JA/EN, nghiệp vụ điều phối)
│   │   ├── repositories/       # noriRepository.ts (INoriRepository — điểm gắn API thật)
│   │   ├── data/               # noriSpec.ts (Dữ liệu mẫu v0.2 & thông điệp hệ thống)
│   │   └── types/              # nori.ts (TypeScript interfaces)
│   └── nuxt.config.ts
│
├── customer-app/   # Ứng dụng Khách hàng (Flutter — hỗ trợ cả iOS & Android)
│   ├── android/                # Native Android project ("NORI Customer")
│   ├── ios/                    # Native iOS project ("NORI Customer")
│   └── lib/
│       ├── core/               # Theme NORI & đa ngôn ngữ VI / JA / EN
│       ├── models/             # Dart models (fromJson / toJson)
│       ├── repositories/       # customer_repository.dart (Abstract + Mock — điểm gắn API)
│       ├── state/              # customer_store.dart (ChangeNotifier)
│       ├── widgets/            # Live GPS Map, Monthly Off Calendar, Prototype Bar...
│       └── screens/            # 10 màn hình SCR_CUS_001..SCR_CUS_010
│
└── driver-app/     # Ứng dụng Tài xế (Flutter — hỗ trợ cả iOS & Android)
    ├── android/                # Native Android project ("NORI Driver")
    ├── ios/                    # Native iOS project ("NORI Driver")
    └── lib/
        ├── core/               # Theme Teal đặc trưng Tài xế & đa ngôn ngữ VI / JA / EN
        ├── models/             # Dart models (fromJson / toJson)
        ├── repositories/       # driver_repository.dart (Abstract + Mock — điểm gắn API)
        ├── state/              # driver_store.dart (ChangeNotifier)
        ├── widgets/            # Teal Header, 3-Tab Bottom Nav, Prototype Bar...
        └── screens/            # 7 màn hình SCR_DRV_001..SCR_DRV_007
├── api-server/     # Máy chủ Rust Backend API + WebSocket (Axum 0.8 + Tokio + SQLx + Argon2id)
│   ├── migrations/             # Lược đồ CSDL 3NF 21 bảng (SQLite Zero-Config)
│   ├── migrations_postgres/    # Lược đồ CSDL Production cho PostgreSQL 16
│   ├── src/                    # Auth RBAC, Domain Validation, 51 MSG-*, 7 Email đơn ngữ, REST & WS
│   └── tests/                  # Kiểm thử tích hợp E2E toàn bộ Business Rules
└── docs/
    ├── SPEC-BUS SUPPORT.xlsx   # Tài liệu đặc tả gốc (53 tabs)
    └── BACKEND_DB_ARCHITECTURE.md # Phân tích nghiệp vụ, ERD & Kiến trúc Rust API Server
```

---

## 2. Hướng dẫn Chạy từng Phân hệ

### A. Web Quản trị (`web-admin/`)
```bash
cd web-admin
npm install
npm run dev
```
- Mở trình duyệt tại `http://localhost:3000` (Trang Hub 37 màn hình) hoặc vào thẳng `http://localhost:3000/scr_web_001`.
- Tài khoản Demo Web Admin:
  - Mã đăng nhập: `ADMIN-01`, `DISP-001` hoặc `ADMIN-HP`
  - Mật khẩu: `Nori@2026`
  - Mã OTP đặt lại / đổi mật khẩu: `682419`

### B. Ứng dụng Khách hàng (`customer-app/` — iOS & Android)
```bash
cd customer-app
flutter pub get

# Chạy trên Android Emulator / thiết bị Android:
flutter run -d android

# Chạy trên iOS Simulator / thiết bị iOS (trên macOS có Xcode):
flutter run -d ios

# Build APK / AppBundle / iOS IPA:
flutter build apk
flutter build ios --no-codesign
```
- Tài khoản Demo Khách hàng:
  - SĐT / Email: `0901234567` (`tanaka@sakura-vn.co.jp`) hoặc Quản lý R03 `0908889999` (`ha.pham@sakura-vn.co.jp`)
  - Mật khẩu: `Nori@2026` (hoặc bấm **Mở khóa nhanh Face ID**)
  - Mã OTP khôi phục mật khẩu: `123456` / `682419`

### C. Ứng dụng Tài xế (`driver-app/` — iOS & Android)
```bash
cd driver-app
flutter pub get

# Chạy trên Android:
flutter run -d android

# Chạy trên iOS (trên macOS có Xcode):
flutter run -d ios

# Build APK / iOS:
flutter build apk
flutter build ios --no-codesign
```
- Tài khoản Demo Tài xế:
  - SĐT: `0912345678` (Nguyễn Văn Hùng — D01), `0917890123` (D06), `0918901234` (D07)
  - Mật khẩu: `Nori@2026` (hoặc bấm **Mở khóa nhanh Face ID**)
  - Mã OTP khôi phục mật khẩu: `123456` / `682419`

---

## 3. Điểm Tích hợp API thật sau này

Khi có Backend API, bạn chỉ cần viết class triển khai interface Repository tương ứng mà **không cần sửa giao diện các màn hình**:
1. **Web Admin:** Thay `MockLocalStorageNoriRepository` trong `web-admin/src/repositories/noriRepository.ts` bằng class gọi `$fetch('/api/...')`.
2. **Customer App:** Tạo `ApiCustomerRepository implements CustomerRepository` trong `customer-app/lib/repositories/customer_repository.dart` (sử dụng `dio` hoặc `http`).
3. **Driver App:** Tạo `ApiDriverRepository implements DriverRepository` trong `driver-app/lib/repositories/driver_repository.dart`.
# nori
