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
  - Trên form nhập của App Lái xe (`DailyWorkingReportSheet`), **giao diện mặc định mở thẳng vào phần nhập tay với các ô nhập được nới rộng kích thước dễ bấm/nhìn (`chiều cao >= 52px`, ô Ghi chú `68px`, ô `Từ` & `Đến` rộng `100%` toàn chiều ngang, lưới `2×2` cho `Giờ đi/đến` & `KM đầu/cuối`)**.
  - **3 mục phí phát sinh (`Đỗ xe/Cầu phà`, `Vé sân bay ACV`, `VETC ex-VAT`) được gắn trực tiếp vào từng thẻ chặng đi** theo bố cục `2 + 1` rộng rãi, ngăn cách rõ với thông tin lộ trình/ODO bên trên, sau đó tự cộng dồn lên tổng ngày & tổng kỳ.
  - **Nút gọn `[📷🎤 Hỗ trợ]` trên thanh tiêu đề mở Popup Hỗ trợ Nhập nhanh (`dlg_drv_input_assist_popup`):** Thay vì chiếm diện tích màn hình bằng các khung hướng dẫn lớn, hai công cụ tự điền thông minh (**1. Quét ảnh phiếu giấy OCR** & **2. Đọc bằng giọng nói tiếng Việt theo chặng**) được gom gọn vào nút `[📷🎤 Hỗ trợ]` trên thanh tiêu đề (kèm biểu tượng `🎤` nhỏ ở từng ô nhập lẻ).

```mermaid
flowchart LR
    OPEN["📝 Mở Phiếu Báo cáo Hàng ngày\n(App Tài xế · SCR_DRV_005)"]
    OPEN --> DEF["⌨️ Mặc định: Màn hình Nhập tay Rộng rãi\n• Ô nhập cao >= 52px, Từ/Đến 100% chiều ngang\n• Lưới 2x2 Giờ đi/đến & KM đầu/cuối\n• Phí Đỗ xe / ACV / VETC gắn riêng từng chặng"]
    OPEN --> BTN["✨ Bấm nút gọn [📷🎤 Hỗ trợ] trên Header\nMở Popup Hỗ trợ Nhập nhanh"]
    BTN --> OCR["📷 Tùy chọn 1: Quét Ảnh Phiếu Giấy\n• Chụp phiếu giấy / Chọn ảnh từ máy\n• AI Vision (Gemini/OpenAI) + Table OCR"]
    BTN --> STT["🎤 Tùy chọn 2: Nhập Giọng Nói Tiếng Việt\n• Chọn đích: Chặng #1, #2... hoặc + Chặng mới\n• Đọc tự nhiên cả câu (Từ/Đến, Giờ, KM, Phí, Xăng)"]
    OCR --> BAR["✅ Thanh kết quả 1 dòng gọn (có nút tắt ×)\nTự điền vào các ô nhập tay để Tài xế kiểm tra & Ký gửi"]
    STT --> BAR
    BAR --> DEF
```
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
| **Backend Rust API** | `crates/nori-routes-dispatch/src/billing_reports/{mod,daily}.rs`<br>`billing_reports_views.rs` · `contracts.rs`<br>`src/routes/{daily_report_ocr,daily_report_voice}.rs` | • Cung cấp bộ API tổng hợp theo 2 góc nhìn (`GET /api/v1/billing-reports/customer-overview`, `GET /api/v1/billing-reports/driver-overview`, `GET /api/v1/billing-reports/summary`), đồng bộ tự động từ lịch điều phối & ODO thực tế (`POST /api/v1/billing-reports/auto-sync`), nhận dạng AI Phiếu giấy (`ocr-scan`) & Giọng nói tiếng Việt (`voice-transcribe`), và khóa cứng không cho Tài xế (`R02`) sửa phiếu của các ngày đã qua (`report_date < today` -> `409 MSG-DRV-E01`). |
| **Web Admin (`/billing-reports`)** | `pages/billing-reports.vue`<br>`BillingPaymentRequestTab.vue`<br>`BillingCarActivityTab.vue`<br>`BillingDailyWorkingReportTab.vue`<br>`lib/billingReportExporter.ts`<br>`lib/billingReportPrintHtml.ts`<br>`lib/docxCoreXml.ts` · `lib/docxDocumentBuilder.ts`<br>`lib/xlsxWorkbookBuilder.ts` | • Hiển thị **2 Tab góc nhìn nghiệp vụ** (*Xem theo Khách hàng & Tài khoản con* vs *Xem theo Lái xe*).<br>• Toàn bộ 3 biểu mẫu hiển thị ở **chế độ Chỉ xem (Strict Read-only)** với giao diện trang giấy trắng – khung viền đen đơn sắc chuẩn 1:1 theo mẫu chứng từ gốc.<br>• Xuất **PDF khổ A4**, **Word `.docx`** & **Excel `.xlsx`** gọn **1 trang A4**, logo sắc nét đúng tỷ lệ, không tràn cột, đủ khung viền bên phải và **ẩn sạch 100% Header/Footer trang giấy trình duyệt/Word/Excel**. |
| **App Lái xe (`SCR_DRV_005`)** | `scr_drv_005_mileage.dart`<br>`daily_working_report_sheet.dart`<br>`daily_working_report_sheet_assist.dart`<br>`daily_report_spacious_widgets.dart`<br>`daily_report_voice_assistant.dart`<br>`daily_report_history_viewer_sheet.dart` | • **Tab 2 (`Chuyến & Km`) tối giản tinh gọn:** Ẩn bản đồ lộ trình, lược bỏ 2 nút quét ảnh trùng lặp bên ngoài, dải 4 hộp lịch sử ngang và hộp chi tiết chuyến dài dòng — tập trung sạch gọn vào nút mở **Phiếu Báo cáo Ngày** ở trên cùng, nút **`📅 Lịch tháng`** và thẻ **Tổng chiều dài chuyến hôm nay (`Σ KM cuối − KM đầu`)**.<br>• **Mặc định Nhập tay Ô rộng `>= 52px` + Nút `[📷🎤 Hỗ trợ]` tích hợp Gói Nâng cấp AI:** Khi mở phiếu, màn hình hiển thị thẳng các ô nhập tay rộng rãi (`Từ`/`Đến` full-width, `Giờ`/`KM` 2 cột). Khi bấm `[📷🎤 Hỗ trợ]` trên header sẽ mở popup:<br>  1) **📷 Quét Ảnh Phiếu Giấy (`POST /api/v1/driver/daily-working-report/ocr-scan`):** Tiền xử lý xoay/tăng nét ảnh đa tầng + AI Vision (Gemini / OpenAI) + Table Anchor OCR + Apple Vision `VNRecognizeTextRequest`.<br>  2) **🎤 Đọc Giọng Nói Tiếng Việt Nâng Cấp (`POST /api/v1/driver/daily-working-report/voice-transcribe`):** Thu âm đa nền tảng + AI NLU phân tích cả câu chặng đường tiếng Việt tự nhiên (kèm bộ bóc tách offline & nút `🎤` từng ô lẻ: *"Từ Đào Tấn đến KCN Thăng Long, 7 giờ rưỡi đến 11 giờ 30, km đầu 45200 km cuối 45262, cầu phà 35 nghìn"*).<br>• Mở `📅 Lịch tháng` chạm vào ngày cũ để xem **Popup Lịch sử Phiếu Báo cáo Chỉ đọc**. |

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

### 3.3. Quy tắc Hạch toán khi Hợp đồng `FIXED` Đổi Xe / Đổi Lái Xe Phụ (BU) Tạm thời 1 Ngày & Chuẩn `Km contract`
Khi một Hợp đồng thuê tháng cố định (`FIXED`, ví dụ cặp chuẩn `V01 · Nguyễn Văn Hùng`) có 1 ngày xe chính đi bảo dưỡng hoặc tài xế chính nghỉ phép nên được điều **Xe / Tài xế BU chạy thay (`SUB_ASSIGNED` / `is_substitute_bu = true`)**:

```mermaid
flowchart TD
    SWAP["🔄 Hợp đồng FIXED có 1 ngày đổi Xe hoặc Tài xế BU chạy thay\n(bookings.contract_id giữ nguyên · vehicle_id / driver_id là nguồn lực BU)"]
    SWAP --> TAB1["🏢 Tab 1: Xem theo Khách hàng & Hợp đồng\n(Giấy Yêu cầu Thanh toán ROP & Details 24-23)"]
    SWAP --> TAB2["👨‍✈️ Tab 2: Xem theo Lái xe\n(Báo cáo Chấm công & Hoạt động Lái xe)"]
    TAB1 --> R1["• Gộp đầy đủ ngày chạy BU vào đúng Hợp đồng gốc\n• Khách chỉ nhận 1 tờ Giấy Yêu cầu Thanh toán duy nhất (không tính trùng phí thuê tháng)\n• Km contract & Norm lấy cố định từ Hợp đồng gốc\n• Dòng ngày BU trên Details 24-23 ghi chú rõ [BU: Biển số xe thay · Tên TX thay]"]
    TAB2 --> R2["• Tách chính xác theo Tài xế thực tế cầm lái (actual driver_id)\n• Tài xế chính chỉ ghi nhận các ngày tự chạy\n• Tài xế BU được ghi nhận đúng ngày, số Km ODO, giờ OT và vé cầu đường đã chạy thay"]
```

- **Chuẩn hóa nguồn lấy `Km contract` & `Fuel charge` khớp 1:1 VND:**
  - `Km contract` trên cả 3 biểu mẫu và 3 định dạng xuất file lấy chính xác từ `contracts.monthly_km_limit` của hợp đồng đang xem (với hợp đồng `SPOT` có `monthly_km_limit = 0` giữ nguyên `0 km`, không suy diễn nhầm sang `2,600 km`; với `FIXED`/`SHARED` chỉ fallback `daily_km_limit × 26` khi chưa nhập `monthly_km_limit`).
  - Lượng nhiên liệu định mức làm tròn 2 chữ số thập phân `Consumtion_Fuel = ROUND((Km_Contract / 100) × Norm, 2)` và thành tiền `Fuel_Charge = ROUND(Consumtion_Fuel × ROUND(Fuel_Price_Ex_VAT, 0), 0)` đồng nhất tuyệt đối (`0 VND` sai lệch) giữa Rust API, giao diện Web, PDF, Word `.docx` và công thức Excel `.xlsx` (`C28 = ROUND(C26/100*C27, 2)`, `I25 = ROUND(C28*ROUND(C29, 0), 0)`).

### 3.4. Quy chuẩn Xuất File PDF A4, Word `.docx` & Excel `.xlsx` (Gọn 1 Trang A4, Không Tràn Cột, Đủ Viền Phải & Ẩn Sạch Header/Footer Giấy)
| Biểu mẫu chứng từ | Định dạng xuất hỗ trợ | Kỹ thuật chống tràn cột, bảo toàn 4 viền bảng & ẩn sạch Header/Footer trang giấy |
|---|---|---|
| **Mẫu 1 — Giấy Yêu cầu Thanh toán (`Request of Payment` — Khổ dọc A4 Portrait)** | **PDF khổ A4** & **Word (`.docx`)** *(kèm Sheet `Request` trong bộ `.xlsx` tổng)* | • **PDF A4 (`openPrintWindowA4`):** Đặt `@page { size: A4 portrait; margin: 0mm !important; }` kết hợp lề trong `.print-sheet-root { padding: 9mm 11mm; }` để **loại bỏ 100% dòng ngày giờ/tiêu đề ở mép trên và `about:blank` / số trang `1/1` ở mép dưới** của trình duyệt. Khóa lưới con `.rop-fuel-subgrid` (`185px 82px 1fr`), `.rop-rate-grid` (`185px 1fr`) kèm `grid-column: auto !important; min-width: 0 !important;` giúp `Km contract`, `Norm`, `Consumtion fuel`, `o. Over time` không tràn sang cột `Amount` và giữ nguyên đường viền phải `1.2px solid #000`.<br>• **Word `.docx` (`docxCoreXml.ts` + `docxDocumentBuilder.ts`):** Tổng bề rộng bảng `10,460 dxa` nằm gọn trong vùng in A4 `10,506 dxa`, tuân thủ đúng thứ tự thẻ chuẩn ECMA-376 (`tblW -> tblInd -> tblBorders -> tblLayout`), đặt `w:header="0" w:footer="0"` trên `<w:pgMar>`, căn thẳng các dòng thông số bằng `<w:tabs>` (`tabStops`) và đóng đủ 4 cạnh khung viền tiêu đề. |
| **Mẫu 2 — Báo cáo Hoạt động Xe (`Details of Car Activity 24–23` + `Sheet E`)** | **Excel (`.xlsx`)** | • Xuất file OpenXML `.xlsx` chuẩn (`xlsxWorkbookBuilder.ts`) với **công thức Excel sống** (`=SUM(...)`, `=ROUND(...)`, `=IF(...)`), cấu hình `<pageMargins ... header="0" footer="0"/>` và `<headerFooter/>` rỗng để khi in từ Excel không xuất hiện chữ thừa ở đầu/cuối trang giấy. |
| **Mẫu 3 — Phiếu Báo cáo Công việc Hàng ngày (`Daily Working Report` — Khổ ngang A4 Landscape)** | **PDF khổ A4** & **Word (`.docx`)** | • **PDF A4:** Đặt `@page { size: A4 landscape; margin: 0mm !important; }` + `.print-sheet-root { padding: 7mm 8.5mm; }` ẩn hoàn toàn Header/Footer trình duyệt; ép `.overflow-x-auto { overflow: visible !important; }`, `table-layout: fixed !important;` và dùng `<colgroup>` tỷ lệ chính xác `9% + 41% + 9% + 41% = 100%` cho bảng 16 mục kiểm tra xe để không bao giờ bị cắt mất viền bên phải.<br>• **Word `.docx`:** Bảng ghép 2 khối Trái–Phải có tổng độ rộng `11,160 + 160 + 4,440 = 15,760 dxa` (`< 15,838 dxa` khổ ngang A4) với `cellMargin = 0` ở khung bọc ngoài (triệt tiêu độ dôi `216 twips` mặc định của Word), `w:header="0" w:footer="0"` và `<w:cantSplit/>` giữ trọn vẹn 1 trang A4 sắc nét. |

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
