# Tra soát Hệ thống & Thiết kế Nghiệp vụ Báo cáo Hoạt động Xe – Nhật ký Lái xe – Giấy Yêu cầu Thanh toán

> **Tài liệu căn cứ đối chiếu thực tế (`docs/report/`):**
> 1. **Phiếu Báo cáo Công việc Hàng ngày (`DAILY WORKING REPORT`)** — `IMG_20261228_110042.jpg` (Mẫu nhật ký chặng đi, chỉ số công-tơ-mét ODO theo chuyến, nhiên liệu & 16 mục kiểm tra xe hàng ngày của lái xe).
> 2. **Giấy Yêu cầu Thanh toán (`REQUEST OF PAYMENT`)** — `IMG_20261228_110004.jpg` & Sheet `Request ` trong `YOMIURI SHIMBUN ( Innova 29E 440.32)new.xls`.
> 3. **Báo cáo Chi tiết Hoạt động của Xe (`Details of Car Activity 24–23` & Sheet `E` VETC)** — Sheet `Details 24-23` & Sheet `E` trong `YOMIURI SHIMBUN ( Innova 29E 440.32)new.xls`.

---

## 1. Giải phẫu Nghiệp vụ & Công thức Tính tiền từ 3 File Mẫu của Khách hàng

### 1.1. Biểu mẫu 1 — Phiếu Báo cáo Công việc Hàng ngày (`DAILY WORKING REPORT`)
Lái xe ghi nhận theo từng ngày vận hành (ví dụ ngày `25/11`, khách hàng `Yomiuri`, xe `Xpander 29E-440.32`, HĐ `M30-25`, lái xe `Nguyễn Phong Phú`):
- **Khối Thông tin Nội bộ & Nhiên liệu:**
  - Phân loại thanh toán: `Thuê tháng` | `Thuê lẻ` | `TT ngay` | `TT sau`.
  - Tổng hợp công-tơ-mét ca: `ODO Bắt đầu ca` (`19,930 km`), `ODO Kết thúc ca` (`19,975 km`), `Tổng Km hoạt động` (`45 km`).
  - Thông tin mua nhiên liệu: `Km lúc mua nhiên liệu`, `Nơi mua nhiên liệu`, `Xăng (lít)` / `Dầu (lít)`.
- **Khối Bảng Lộ trình & Công-tơ-mét theo từng Chặng (Multi-leg ODO):**
  - Một ngày khách có thể đi **nhiều chặng liên tiếp** (ví dụ ngày 25/11 có 6 chặng: `96 TNV → 23 PCT` `08:00–09:00` ODO `19930 → 19943`; ... đến chặng 6 `23 PCT → T6 TCT` `16:30–20:00` ODO `19970 → 19975`).
  - Các cột bắt buộc trên mỗi chặng: `Từ (From)` | `Đến (To)` | `Giờ Bắt đầu` | `Giờ Kết thúc` | `Chỉ số KM Bắt đầu` | `Chỉ số KM Kết thúc` | `Cự ly (Km)` | `Cầu phà, bến bãi, qua đêm` | `Ghi chú` | `Chữ ký khách hàng`.
- **Khối Checklist 16 Hạng mục Kiểm tra Xe Hàng ngày (2 cột × 8 dòng):**
  - **Cột trái (8 mục):** (1) Dầu máy, (2) Dầu phanh, (3) Điều hòa, (4) Dầu trợ lực tay lái, (5) Hợp đồng vận chuyển, (6) Giấy tờ xe, (7) Xe sạch và gọn gàng, (8) Gạt mưa.
  - **Cột phải (8 mục):** (9) Phanh, (10) Hệ thống đèn xe, (11) Ắc quy, (12) Nước làm mát động cơ, (13) Hợp đồng thuê xe, (14) Lốp và dụng cụ lốp, (15) Dây an toàn, (16) Nước rửa kính.
- **Chữ ký xác nhận cuối phiếu:** `Driver's Signature (Lái xe ký)` & `Operator's Signature (Điều hành ký)`.

---

### 1.2. Biểu mẫu 2 — Báo cáo Hoạt động của Xe theo Kỳ (`Details of Car Activity 24–23`)
Tổng hợp từ các Phiếu Báo cáo Hàng ngày vào kỳ thanh toán hợp đồng:
- **Chu kỳ chốt kỳ thanh toán (Billing Cutoff):** Mặc định chốt **từ ngày 24 tháng trước đến ngày 23 tháng này** (ví dụ kỳ `Dec-2026` tính từ `24/11/2026` đến `23/12/2026`), hỗ trợ tùy chỉnh theo từng hợp đồng (`24–23`, `26–25`, hoặc `01–cuối tháng`).
- **Khung giờ hợp đồng tiêu chuẩn:**
  - Ngày thường (`Thứ 2 – Thứ 7`): `08:00` – `20:00`.
  - Chủ nhật / Ngày lễ / Ngày chạy bù (`Sun / Nat / Sub`): `08:00` – `17:00` (mỗi ngày Chủ nhật / Lễ phát sinh được cộng thêm `+100 km` vào tổng hạn mức Km tháng: `Total_Quota_Km = Base_Monthly_Km + (Sun_Days + Holiday_Days) × 100`).
- **Công thức tính Giờ Làm thêm (Overtime - OT) từng ngày:**
  - Đi sớm trước giờ quy định + Về muộn sau giờ quy định:
    $$\text{OT}_{\text{phút}} = \max(0,\ T_{\text{chuẩn đầu}} - T_{\text{thực tế đầu}}) + \max(0,\ T_{\text{thực tế cuối}} - T_{\text{chuẩn cuối}})$$
  - Cuối kỳ quy đổi sang giờ thập phân làm tròn 2 chữ số:
    $$\text{OT}_{\text{giờ}} = \text{ROUND}\left(\frac{\sum \text{OT}_{\text{phút}}}{60},\ 2\right)$$
    *(Ví dụ trong file mẫu: tổng OT = `16:06:00` = `966 phút` → `966 / 60` = **`16.10 giờ`**).*
- **Công thức Đối soát Chênh lệch Công-tơ-mét Qua đêm (`Deadhead / Overnight ODO Gap` - Cột P):**
  - `Gap_Km(ngày d) = ODO_Đầu(ngày d+1) - ODO_Cuối(ngày d)`.
  - Giúp Điều hành & Kế toán phát hiện ngay: (a) số Km xe chạy rỗng từ điểm trả khách về bãi / từ bãi đi đón sáng hôm sau (thường `3–16 km`), hoặc (b) **cảnh báo đỏ** nếu `Gap_Km < 0` (nhập lùi công-tơ-mét) hoặc `Gap_Km > 35 km` (nghi vấn xe chạy việc riêng ngoài hợp đồng).
- **Bóc tách 3 Nhóm Phí Cầu đường – Sân bay – Đỗ xe (Chuẩn kế toán thuế VAT):**
  1. `VETC (ex VAT)`: Vé thu phí tự động không dừng trước thuế (đối chiếu từ dữ liệu VETC Sheet `E`, ví dụ `64,815 VND`) → **Đưa vào Subtotal A để chịu thuế VAT 8%**.
  2. `ACV`: Vé qua cổng sân bay Nội Bài / ACV đã bao gồm thuế đặc thù (ví dụ `9,000 + 17,000 = 26,000 VND`) → **Thu hộ nguyên giá, cộng sau Subtotal B (không tính chồng VAT)**.
  3. `Car parking fee, bridge toll fee`: Vé gửi xe / cầu phà lẻ thu hộ → **Cộng sau Subtotal B (không tính chồng VAT)**.

---

### 1.3. Biểu mẫu 3 — Giấy Yêu cầu Thanh toán (`REQUEST OF PAYMENT`)
Công thức chuẩn hóa khớp 100% với chứng từ mẫu (`45,428,458 VND`):

| Hạng mục trên Giấy Yêu cầu Thanh toán | Công thức tính | Số liệu mẫu Yomiuri (`Dec-2026`) |
|---|---|---|
| **1. Thuê xe cố định theo HĐ (`Payment as contract`)** | `Base_Monthly_Fee` | `34,500,000 VND` |
| **2. Phí nhiên liệu (`Fuel charge`)** | `ROUND((Km_Contract / 100) × Fuel_Norm × ROUND(Fuel_Price_Ex_VAT, 0), 0)` | `(2,200 / 100) × 13 × 20,843` = **`5,961,098 VND`** (`286 L`) |
| **3. Phí ngoài giờ (`Over time`)** | `ROUND(OT_Hours × OT_Hourly_Rate, 0)` | `94,000 × 16.10 h` = **`1,513,400 VND`** |
| **4. Phí vượt định mức Km (`Over distance`)** | `max(0, Total_Km - AC_Km_Deduct - Total_Quota_Km) × Excess_Km_Rate` | `9,400 × 0 km` = `0 VND` |
| **5. Phụ phí Chủ nhật & Ngày thay thế (`Sunday & sub`)** | `Sunday_Days × Sunday_Rate` | `1,470,000 × 0.0` = `0 VND` |
| **6. Phụ phí Ngày Lễ Quốc gia (`National days`)** | `Holiday_Days × Holiday_Rate` | `1,920,000 × 0.0` = `0 VND` |
| **7. Phụ phí Lưu đêm công tác (`Over night`)** | `Overnight_Nights × Overnight_Rate` | `520,000 × 0` = `0 VND` |
| **8. Vé thu phí tự động VETC (`VETC ticket ex-VAT`)** | `SUM(VETC_Ex_VAT)` | **`64,815 VND`** |
| **Subtotal A (Cộng trước thuế)** | `SUM(Mục 1 .. Mục 8)` | **`42,039,313 VND`** |
| **Thuế GTGT (`VAT 8%` hoặc `10%`)** | `ROUND(Subtotal_A × VAT_Rate, 0)` | **`3,363,145 VND`** |
| **Subtotal B (Tổng sau thuế GTGT)** | `Subtotal_A + VAT` | **`45,402,458 VND`** |
| **Phí cầu phà, sân bay ACV & đỗ xe thu hộ** | `SUM(Parking_Bridge) + SUM(ACV)` | **`26,000 VND`** |
| **TOTAL (TỔNG CỘNG THANH TOÁN)** | `Subtotal_B + Parking_Bridge_ACV` | **`45,428,458 VND`** |

> **Lưu ý nghiệp vụ Giá xăng chia ngược thuế:** Khi giá xăng bán lẻ công bố (đã gồm VAT, ví dụ `22,510 VND/L` với VAT 8%), kế toán nhập giá bán lẻ và bấm nút **"Chia ngược thuế VAT"**, hệ thống tự tính `ROUND(22510 / 1.08, 0) = 20,843 VND/L` để đưa vào mục Fuel Charge trước khi nhân VAT ở Subtotal A.

---

## 2. Kết quả Tra soát Hệ thống Hiện tại (Gap Analysis)

| Nhóm Nghiệp vụ | Hiện trạng trong Hệ thống NORI | Khoảng trống cần bổ sung (Gap) | Giải pháp Triển khai |
|---|---|---|---|
| **Điều khoản Hợp đồng (`contracts`)** | Đã có `paired_vehicle_id`, `paired_driver_id`, `fixed_start_time`, `fixed_end_time`, `monthly_km_limit`, `excess_km_rate_vnd`. | Chưa có: Số CCA (`M30-25`), kỳ chốt (`24–23`), Giá thuê cố định tháng, Định mức nhiên liệu (`L/100km`), Đơn giá OT/giờ, Đơn giá CN/Lễ/Qua đêm, Khung giờ CN/Lễ, % VAT. | Tạo bảng `contract_billing_terms` mở rộng 1-1 cho mỗi `contract_id`, kèm Modal cấu hình ngay trên màn Báo cáo & Thanh toán. |
| **Công-tơ-mét (ODO) & Lộ trình nhiều chặng** | `vehicles.current_odo_km` lưu ODO tổng; `bookings` lưu chuyến đi & `gps_service_km`; `daily_mileage_settlements` lưu tổng Km GPS ngày. | Chưa lưu `ODO Bắt đầu -> ODO Kết thúc` của từng chặng trong ngày, chưa có cột đối soát `Deadhead Km` giữa tối hôm trước và sáng hôm sau. | Tạo bảng `driver_daily_working_reports` + `driver_trip_leg_logs`; tự động nối `ODO đầu chặng sau = ODO cuối chặng trước` và tự đối chiếu với Km GPS. |
| **Kiểm tra xe 16 mục & Đổ nhiên liệu** | Tài xế đã có màn `Check-in Nhận ca (SCR_DRV_008)` lưu GPS App & GPS Xe. | Chưa có form tích 16 hạng mục kiểm tra kỹ thuật xe hàng ngày, thông tin đổ xăng/dầu và chữ ký xác nhận của khách/lái xe. | Bổ sung tính năng **"Phiếu Báo cáo Ngày & Kiểm tra Xe (16 mục)"** trên App Lái xe (`SCR_DRV_005`) với thao tác tích nhanh 1 chạm. |
| **Phí Cầu đường VETC / ACV / Đỗ xe** | Chưa tách riêng phí cầu đường trong `bookings`. | Cần gắn cả 3 mục phí theo **từng chặng đi** (`Đỗ xe/Cầu phà`, `Vé sân bay ACV`, `VETC ex-VAT`), tự động cộng dồn lên ngày/tháng + bảng đối chiếu giao dịch VETC (`Sheet E`). | Bổ sung 3 cột phí trực tiếp vào từng chặng (`driver_trip_leg_logs`), tự động cộng dồn lên báo cáo ngày (`driver_daily_working_reports`) + bảng `vetc_transactions`. |
| **Tính tiền & Xuất file Báo cáo trên Admin** | Màn `/mileage` hiện chỉ đối soát Km vượt định mức theo ngày và xuất CSV đơn giản. | Chưa có màn tổng hợp theo kỳ `24–23`, tính tiền đầy đủ công thức hợp đồng và xuất ra đúng 3 mẫu Excel/PDF của khách hàng. | Tạo menu mới **`🧾 Báo cáo & Thanh toán` (`/billing-reports`)** trên Web Admin với 3 Tab xem/sửa trực quan và bộ xuất file `.xlsx` công thức thật + In PDF A4. |

---

## 3. Thiết kế Luồng Nhập liệu & Đối soát Tối ưu (Giảm 80% thao tác thủ công)

1. **Bước 1 — Trên App Lái xe (`SCR_DRV_005` -> Phiếu Báo cáo Ngày):**
   - Buổi sáng nhận xe: Lái xe bấm **"Mở Phiếu Báo cáo Công việc Hàng ngày"** → Hệ thống tự điền Biển số xe, Hợp đồng, các chặng được giao trong ngày và **mặc định tích sẵn 16/16 mục Kiểm tra xe Đạt** (nếu mục nào bất thường lái xe chỉ cần chạm bỏ tích và ghi chú).
   - Kết thúc mỗi chặng (hoặc cuối ngày): Lái xe nhập `ODO Bắt đầu` của chặng 1 (hệ thống tự gợi ý từ `current_odo_km` của xe), nhập `ODO Kết thúc` → Cự ly tự nhảy; sang chặng 2 hệ thống tự lấy `ODO Kết thúc chặng 1` làm `ODO Bắt đầu chặng 2`.
   - Ngay trên **từng chặng đi (`#1`, `#2`, ...)**, lái xe nhập trực tiếp **3 mục phí phát sinh của chặng đó** (`Đỗ xe/Cầu phà`, `Vé sân bay ACV`, `VETC ex-VAT`) → Hệ thống tự cộng dồn tổng 3 loại phí trong ngày. Mục **Nhật ký Đổ Nhiên liệu** (`KM lúc đổ xăng`, `Số lít xăng/dầu`, `Nơi mua NL`) được tách riêng bên dưới để tránh nhầm lẫn.
2. **Bước 2 — Tự động Đồng bộ & Tra soát trên Backend (`/api/v1/billing-reports`):**
   - Nếu ngày nào tài xế quên lập phiếu chi tiết nhưng có bấm chạy chuyến trên App (`WAITING -> PICKUP -> ONBOARD -> DONE`), Admin chỉ cần bấm **"🔄 Đồng bộ từ Lịch Điều phối & GPS"** → Hệ thống tự gom các chuyến trong ngày, lấy giờ đón đầu tiên – giờ trả cuối cùng, tính tự động số phút Overtime và ước tính ODO theo Km GPS.
   - Hệ thống tự động kiểm tra cột **Chênh lệch ODO qua đêm (`Deadhead Km`)** và gắn cờ cảnh báo màu cam/đỏ nếu `ODO đầu ngày < ODO cuối ngày trước` hoặc lệch `> 35 km`.
3. **Bước 3 — Kiểm duyệt & Xuất Hồ sơ Thanh toán trên Web Admin (`/billing-reports`):**
   - Kế toán/Điều hành chọn Hợp đồng + Kỳ tháng (`Dec-2026` → `24/11/2026 – 23/12/2026`), nhập giá nhiên liệu kỳ đó (hoặc bấm chia ngược thuế VAT).
   - Kiểm tra trực tiếp trên 3 Tab:
     - **Tab 1: Giấy Yêu cầu Thanh toán (`Request of Payment`)**
     - **Tab 2: Báo cáo Hoạt động Xe (`Details of Car Activity 24–23`)**
     - **Tab 3: Phiếu Báo cáo Hàng ngày & Kiểm tra Xe (`Daily Working Report`)**
   - Bấm **"📥 Xuất Excel trọn bộ (.xlsx)"** để tải file Excel chuẩn 3 Sheet (`Request`, `Details 24-23`, `E`) chứa công thức Excel sống (`=SUM(...)`, `=ROUND(...)`), hoặc xuất riêng file Excel/PDF của từng biểu mẫu để gửi khách hàng ký thanh toán.

---

## 4. Kiến trúc 3 Tầng Quản lý Định mức Tiêu hao (Norm) & Đơn giá Xăng/Dầu theo Tháng (Bảo toàn Lịch sử Kỳ cũ)

Để đảm bảo tính chính xác kế toán khi giá xăng/dầu biến động hàng tháng và định mức tiêu hao (`Norm L/100km`) có thể điều chỉnh khi gia hạn hợp đồng hàng năm mà **không bao giờ làm nhảy lại số tiền các Giấy Yêu cầu Thanh toán của những tháng đã chốt**:

1. **Tầng 1 — Master Xe (`/vehicles`):**
   - Chỉ lưu thuộc tính kỹ thuật vật lý của xe: **`Loại nhiên liệu vật lý (GASOLINE / DIESEL)`** và **`Định mức tiêu hao kỹ thuật gợi ý (L/100km)`** (dùng để gợi ý tự động ban đầu khi gắn xe vào Hợp đồng mới). Không lưu đơn giá xăng/dầu trên Master Xe.
2. **Tầng 2 — Master Hợp đồng (`/contracts/form` + bảng `contract_fuel_term_revisions`):**
   - Lưu **`Định mức tiêu hao cam kết trên Hợp đồng — Norm (L/100km)`**, **`Cơ chế áp giá nhiên liệu`** (`MONTHLY_TABLE` mặc định theo bảng giá tháng hoặc `CONTRACT_FIXED` cố định giá riêng trên HĐ), **`Ghi chú điều khoản nhiên liệu / phụ lục`**, và **`Tháng bắt đầu áp dụng (effective_month YYYY-MM)`**.
   - Khi tra cứu Giấy Yêu cầu Thanh toán kỳ `YYYY-MM`, hệ thống tự động lấy bản ghi `effective_month <= YYYY-MM` gần nhất của Hợp đồng đó. Khi ký phụ lục năm mới (ví dụ áp dụng từ `2027-01`), các kỳ cũ (`2026-12`, `2026-11`) giữ nguyên 100% Norm cũ.
3. **Tầng 3 — Bảng giá Xăng/Dầu trước thuế theo Kỳ tháng (`monthly_fuel_prices` trên `/billing-reports`):**
   - Lưu đơn giá trước thuế của **Xăng** và **Dầu DO** theo từng khóa `billing_month` (`YYYY-MM`), hỗ trợ công cụ tách nhanh VAT (`÷1.08` / `÷1.10`) từ giá bán lẻ Petrolimex.
   - Kế toán chỉ cần chốt 1 dòng cho tháng mới là tự động áp dụng đồng loạt cho toàn bộ Hợp đồng chạy trong tháng đó, đồng thời bảo toàn tuyệt đối chứng từ các tháng trước.
