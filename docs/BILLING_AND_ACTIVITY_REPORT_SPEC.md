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
  - Tổng hợp công-tơ-mét phục vụ trong ngày: `ODO Bắt đầu chặng đầu` (`19,930 km`), `ODO Kết thúc chặng cuối` (`19,975 km`), và **Tổng Km phục vụ thực tế** tính chính xác theo tổng hiệu công-tơ-mét từng chuyến/chặng có khách:
    $$\text{Tổng Km ngày} = \sum_{i=1}^{n} \max\left(0,\ \text{ODO\_Cuối}_i - \text{ODO\_Đầu}_i\right)$$
    *(Tuyệt đối không tính gộp `max(ODO_Cuối) - min(ODO_Đầu)` để không cộng nhầm quãng đường chạy rỗng `deadhead` giữa các ca, và không cộng Km ước tính của các chuyến chưa xuất phát `WAITING`/`PICKUP`).*
  - Thông tin mua nhiên liệu (nhận diện rõ **Loại nhiên liệu đã đổ: `⛽ Xăng (GASOLINE)` hoặc `🛢️ Dầu DO (DIESEL)`**): `Km lúc mua nhiên liệu`, `Nơi mua nhiên liệu`, `Xăng (lít)` / `Dầu (lít)` kèm huy hiệu trạng thái đã đổ nhiên liệu trên thẻ lịch sử.
- **Khối Bảng Lộ trình, Công-tơ-mét & 3 Mục Phí theo từng Chặng (Multi-leg ODO & Per-leg Tolls):**
  - Một ngày một hợp đồng khách hàng có thể phát sinh **nhiều chuyến/chặng liên tiếp** (`08:00–09:00`, `10:00–11:15`, `14:00–15:15`...). Khi đón khách lái xe nhập `ODO Bắt đầu` & lưu giờ đón thực tế; khi trả khách nhập `ODO Kết thúc` & lưu giờ kết thúc thực tế.
  - Các cột chuẩn trên mỗi chặng: `Từ (From)` | `Đến (To)` | `Giờ Bắt đầu` | `Giờ Kết thúc` | `Chỉ số KM Bắt đầu` | `Chỉ số KM Kết thúc` | `Cự ly (Km = KM cuối - KM đầu)` | `Cầu phà, bến bãi, qua đêm` | `Ghi chú` | `Chữ ký khách hàng`.
  - Trên form nhập của App Lái xe, **3 mục phí phát sinh (`Đỗ xe/Cầu phà`, `Vé sân bay ACV`, `VETC ex-VAT`) được gắn trực tiếp vào từng thẻ chặng đi** và ngăn cách rõ ràng bằng vạch kẻ đứt nét với thông tin lộ trình/ODO bên trên, sau đó hệ thống tự cộng dồn lên tổng ngày & tổng kỳ.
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

## 2. Kiến trúc Triển khai Thực tế trên CSDL, Rust API, Web Admin & App Lái Xe

| Tầng Kiến trúc | Thành phần / Bảng / File triển khai | Vai trò & Quy tắc Nghiệp vụ đã hoàn thiện |
|---|---|---|
| **CSDL PostgreSQL** | `contract_billing_terms`<br>`contract_fuel_term_revisions`<br>`monthly_fuel_prices`<br>`driver_daily_working_reports`<br>`driver_trip_leg_logs`<br>`vetc_transactions` | • Lưu điều khoản thương mại hợp đồng (số `cca_no`, chu kỳ chốt `24–23`, đơn giá thuê tháng, khung giờ chuẩn ngày thường & CN/Lễ, đơn giá OT/giờ, đơn giá vượt Km, CN/Lễ/Qua đêm, `% VAT`).<br>• Lưu lịch sử mốc hiệu lực `Norm (L/100km)` theo `effective_month` và bảng giá Xăng/Dầu trước thuế từng tháng `YYYY-MM`.<br>• Lưu phiếu báo cáo ngày (16 mục kiểm tra xe, loại nhiên liệu `GASOLINE`/`DIESEL`, số lít, nơi đổ) và chi tiết từng chặng ODO + 3 mục phí/chặng + bảng đối chiếu VETC (`Sheet E`). |
| **Backend Rust API** | `routes/billing_reports.rs`<br>`routes/billing_reports_views.rs`<br>`routes/contracts.rs` | • Cung cấp bộ API tổng hợp theo 2 góc nhìn (`GET /api/v1/billing-reports/customer-overview`, `GET /api/v1/billing-reports/driver-overview`, `GET /api/v1/billing-reports/summary`), đồng bộ tự động từ lịch điều phối & ODO thực tế (`POST /api/v1/billing-reports/auto-sync`), và khóa cứng không cho Tài xế (`R02`) sửa phiếu của các ngày đã qua (`report_date < today` -> `409 MSG-DRV-E01`). |
| **Web Admin (`/billing-reports`)** | `pages/billing-reports.vue`<br>`BillingPaymentRequestTab.vue`<br>`BillingCarActivityTab.vue`<br>`BillingDailyWorkingReportTab.vue`<br>`lib/billingReportExporter.ts`<br>`lib/docxDocumentBuilder.ts`<br>`lib/xlsxWorkbookBuilder.ts` | • Hiển thị **2 Tab góc nhìn nghiệp vụ** (*Xem theo Khách hàng & Tài khoản con* vs *Xem theo Lái xe*).<br>• Toàn bộ 3 biểu mẫu hiển thị ở **chế độ Chỉ xem (Strict Read-only)** với giao diện trang giấy trắng – khung viền đen đơn sắc chuẩn 1:1 theo mẫu chứng từ gốc.<br>• Xuất **PDF khổ A4** & **Word `.docx`** (nhúng logo PNG `96×72` không vỡ layout) cho Mẫu 1 & Mẫu 3; xuất **Excel `.xlsx`** công thức sống cho Mẫu 2 & trọn bộ 3 Sheet. |
| **App Lái xe (`SCR_DRV_005`)** | `scr_drv_005_mileage.dart`<br>`daily_working_report_sheet.dart`<br>`daily_report_paper_scanner_banner.dart`<br>`daily_report_history_cards.dart`<br>`daily_report_history_viewer_sheet.dart`<br>`routes/daily_report_ocr.rs` | • **Ưu tiên số 1 trên Tab 2 (`Chuyến & Km`):** Đã lược bỏ bản đồ lộ trình trên Tab 2 và đưa khối **Phiếu Báo cáo Ngày · Đổ Xăng/Dầu & Kiểm tra Xe** lên vị trí trên cùng.<br>• **Chụp / Chọn Ảnh Phiếu Giấy Tự Điền Form (`POST /api/v1/driver/daily-working-report/ocr-scan`):** Hỗ trợ tài xế chụp trực tiếp phiếu giấy viết tay hoặc chọn ảnh từ thư viện (tự nén ảnh camera xuống `<= 1600px` JPEG ~250 KB) để AI Vision (Google Gemini / OpenAI Vision cấu hình tại `/settings`) + Bảng OCR + Apple Device Vision tự bóc tách toàn bộ các dòng `Từ/Đến`, `Giờ đi/đến`, `KM đầu/cuối`, phí cầu đường và nhiên liệu điền sẵn vào form.<br>• Tự động đồng bộ ODO & giờ đón/trả thực tế từ bước `2. Khách trên xe` & `3. Hoàn thành`, nhập 3 mục phí theo từng chặng có vạch phân cách, chọn rõ `⛽ Xăng` / `🛢️ Dầu DO`, tích nhanh 16/16 mục kiểm tra xe, và chạm vào ngày cũ để mở **Popup Xem Lịch sử Phiếu Báo cáo Chỉ đọc**. |

---

## 3. Chế độ Xem 2 Góc nhìn, Nguyên tắc Tính tiền Theo Từng Hợp đồng & Quy chuẩn Xuất File

### 3.1. Hai Chế độ Xem Theo Tab Nghiệp vụ trên `/billing-reports`
Để phục vụ đúng mục đích đối soát và xuất chứng từ khác nhau giữa Kế toán công nợ khách hàng và Điều hành quản lý đội lái xe, màn `/billing-reports` tách rõ thành **2 Tab chế độ xem**:

1. **Tab 1 — `🏢 Xem theo Khách hàng & Tài khoản con` (`view_mode = 'customer'`):**
   - Hiển thị đầy đủ cả **3 Biểu mẫu đối chiếu**:
     - **Mẫu 1:** *Giấy Yêu cầu Thanh toán (`REQUEST OF PAYMENT`)*
     - **Mẫu 2:** *Báo cáo Chi tiết Hoạt động Xe (`Details of Car Activity 24–23` & `Sheet E` VETC)*
     - **Mẫu 3:** *Phiếu Báo cáo Công việc Hàng ngày (`DAILY WORKING REPORT` — 16 mục kiểm tra xe)*
   - Hiển thị **Bảng tổng hợp các Hợp đồng thuộc Khách hàng lớn** và **Bảng đối chiếu chi tiết theo từng Tài khoản con (`sub_account_breakdown`)** sử dụng xe trong kỳ.
   - **Quy tắc Bất biến — Tính Giấy Yêu cầu Thanh toán Độc lập theo Từng Hợp đồng (Per-Contract ROP):**
     - Mỗi tờ *Giấy Yêu cầu Thanh toán (Mẫu 1)* **luôn được tính toán và phát hành riêng cho từng Hợp đồng cụ thể (`contract_id` / `cca_no`)** dựa trên đơn giá thuê cố định, hạn mức Km, khung giờ chuẩn, Norm nhiên liệu của hợp đồng đó cộng với các chuyến đi thuộc hợp đồng đó.
     - Tài khoản Khách hàng lớn (`customer_profile_id`) chỉ hiển thị **dòng Tổng cộng của tất cả các hợp đồng con** để kế toán nắm tổng công nợ công ty, tuyệt đối không gộp trộn đơn giá của nhiều hợp đồng vào chung 1 tờ Giấy Yêu cầu Thanh toán.
2. **Tab 2 — `👨‍✈️ Xem theo Lái xe` (`view_mode = 'driver'`):**
   - Chỉ hiển thị **2 Biểu mẫu vận hành kỹ thuật**: **Mẫu 2 (*Báo cáo Hoạt động Xe 24–23*)** và **Mẫu 3 (*Phiếu Báo cáo Hàng ngày & Kiểm tra Xe*)** — ẩn hoàn toàn Mẫu 1 thương mại.
   - Khi xuất Excel ở Tab Lái xe (`buildDriverActivityXlsxBytes`), hệ thống chỉ xuất gói 2 Sheet (`Details 24-23` và `E`) chuyên phục vụ chấm công giờ chạy, kiểm soát Km ODO và thanh toán vé cầu đường cho tài xế.

### 3.2. Giao diện Trang giấy Đơn sắc 1:1 Chỉ xem (Read-Only) & Khóa Sửa Ngày cũ
- **Trên Web Admin (`/billing-reports`):** Cả 3 biểu mẫu đều tuân thủ phong cách **chứng từ giấy in kế toán đơn sắc (nền trắng, chữ đen, bảng kẻ khung nét mảnh 1:1 với mẫu gốc)**, không pha màu mè và đặt hoàn toàn ở **chế độ Chỉ xem (Read-only)** — kể cả Mẫu 3 Phiếu Báo cáo Hàng ngày.
- **Trên App Lái xe (`SCR_DRV_005`):**
  - Lái xe chỉ được nhập/cập nhật Phiếu Báo cáo Công việc cho **ngày hiện tại (`today`)**.
  - Với tất cả các ngày trước đó (`report_date < today`), Backend khóa cứng quyền ghi của `R02` (`409 Conflict — MSG-DRV-E01`). Khi lái xe chạm vào bất kỳ dòng nào trong mục *"📜 Lịch sử chuyến chạy & Km của tôi"*, App mở **Popup Xem Phiếu Báo cáo Ngày cũ ở chế độ Chỉ đọc (`DailyReportHistoryViewerSheet`)** hiển thị trọn vẹn các chặng ODO, phí cầu đường, loại nhiên liệu (`⛽ Xăng` / `🛢️ Dầu DO`) và 16 mục kiểm tra xe.

### 3.3. Quy chuẩn Xuất File PDF A4, Word `.docx` & Excel `.xlsx` (Khóa Bố cục Logo Công ty)
| Biểu mẫu chứng từ | Định dạng xuất hỗ trợ | Kỹ thuật đảm bảo Bố cục & Logo Công ty 1:1 không vỡ layout |
|---|---|---|
| **Mẫu 1 — Giấy Yêu cầu Thanh toán (`Request of Payment`)** | **PDF khổ A4** & **Word (`.docx`)** *(kèm Sheet `Request` trong bộ `.xlsx` tổng)* | • **PDF A4 (`openPrintWindowA4`):** Mở cửa sổ in chuẩn `@page { size: A4 portrait }`, sao chép stylesheet gốc, khóa cứng kích thước `<svg class="report-company-logo" width="44" height="32">` bằng CSS `!important` và ép lưới `.rop-header-grid` giữ nguyên bố cục 2 cột `1fr 250px` trên khổ giấy A4 (không bị tụt dòng bởi breakpoint `md:` của màn hình).<br>• **Word `.docx` (`docxDocumentBuilder.ts` + `docxCoreXml.ts`):** Nhúng ảnh PNG RGBA khử răng cưa `96×72 px` (`word/media/company_logo.png`) qua thẻ `<w:drawing><wp:inline>` (`noChangeAspect="1"`, kích thước EMU cố định) đặt trong ô bảng khóa độ rộng cột (`w:tblLayout w:type="fixed"`). |
| **Mẫu 2 — Báo cáo Hoạt động Xe (`Details of Car Activity 24–23` + `Sheet E`)** | **Excel (`.xlsx`)** | • Xuất file OpenXML `.xlsx` chuẩn (`xlsxWorkbookBuilder.ts`) với **công thức Excel sống** (`=SUM(...)`, `=ROUND(...)`, `=IF(...)`) tự động tính tổng Km `Σ(KM cuối - KM đầu)`, tổng phút/giờ Overtime theo giờ hợp đồng, cột chênh lệch ODO qua đêm (`Gap Km`) và liên kết đối chiếu sang `Sheet E` (VETC). |
| **Mẫu 3 — Phiếu Báo cáo Công việc Hàng ngày (`Daily Working Report`)** | **PDF khổ A4** & **Word (`.docx`)** | • **PDF A4:** Khóa cứng `<svg class="report-company-logo" width="36" height="26">` và lưới tiêu đề 3 cột `.dwr-header-grid` (`1.05fr 1.15fr 1.15fr`) trên khổ A4.<br>• **Word `.docx`:** Nhúng cùng `word/media/company_logo.png` tỷ lệ chuẩn trong bảng tiêu đề 3 cột kèm bảng nhật ký chặng ODO, phí cầu đường và bảng tích `☑`/`☐` 16 hạng mục kiểm tra xe. |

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
