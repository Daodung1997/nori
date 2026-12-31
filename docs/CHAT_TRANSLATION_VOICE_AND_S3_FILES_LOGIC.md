# Tài Liệu Nghiệp Vụ Chat 3 Bên Đa Ngôn Ngữ, Đọc Giọng Nói Chéo Ngôn Ngữ (In-Car TTS) & Lưu Trữ Tệp S3

> **Phạm vi tài liệu:** Đặc tả toàn bộ hệ thống giao tiếp thời gian thực của NORI: kiến trúc 3 loại phòng chat độc lập, công nghệ tự động nhận diện & dịch 3 ngôn ngữ `VI ⇄ JA ⇄ EN` có lưu cache, tính năng phát giọng nói chéo ngôn ngữ khi Khách và Tài xế ngồi chung trên xe, và cơ chế gửi ảnh (kể cả `.heic` iPhone) / tài liệu Office / PDF lên S3 kèm tự động dọn rác sau 2 tháng.

---

## 1. Kiến Trúc 3 Loại Phòng Chat & Tiêu Đề Động Theo Góc Nhìn

- **Vị trí mã nguồn:**
  - Backend: `api-server/crates/nori-routes-fleet/src/chat.rs` (REST + WebSocket `/api/v1/ws/chat`)
  - Web Admin: `web-admin/src/pages/chat.vue` (`components/chat/*`)
  - Customer App: `customer-app/lib/screens/scr_cus_009_chat.dart` & `scr_cus_009_chat_widgets.dart`
  - Driver App: `driver-app/lib/screens/scr_drv_006_chat.dart` & `scr_drv_006_chat_widgets.dart`

```mermaid
flowchart TB
    subgraph Rooms["3 LOẠI PHÒNG CHAT TRONG HỆ THỐNG"]
        R1["👥 TRIP_GROUP\n(Nhóm chuyến đi 3 bên)\nKhách hàng + Tài xế + Điều phối Admin"]
        R2["🔒 CUS_ADMIN\n(Hỗ trợ riêng 1-1 Khách ⇄ Admin)\nẨn hoàn toàn với Tài xế"]
        R3["🔒 DRV_ADMIN\n(Điều hành riêng 1-1 Tài xế ⇄ Admin)\nẨn hoàn toàn với Khách hàng"]
    end

    CUS["📱 Khách hàng (R03/R04/R05)"] <--> R1
    DRV["🚘 Tài xế (R02)"] <--> R1
    ADM["🖥️ Điều phối Admin (R01)"] <--> R1

    CUS <--> R2
    ADM <--> R2

    DRV <--> R3
    ADM <--> R3
```

### Quy tắc Gom Nhóm Phòng Chat 3 Bên Gọn Theo Tài Khoản Đăng Nhập & Đặt Tên Động (`upsert_three_party_chat_room`)
1. **Gom gọn phòng chat 3 bên theo cặp `(Tài khoản Khách hàng – Tài xế – Admin)` chống tràn danh sách chọn nhóm:**
   - Mỗi tài khoản Khách hàng luôn có sẵn 1 phòng hỗ trợ riêng 1-1 `CUS_ADMIN` với Tổ điều phối; mỗi Tài xế luôn có sẵn 1 phòng 1-1 `DRV_ADMIN` với Tổ điều phối.
   - **Cơ chế gom nhóm thông minh (`upsert_three_party_chat_room`):** Khi một tài khoản khách hàng đi nhiều chuyến trong ngày (hoặc xuyên suốt hợp đồng tháng) với cùng một lái xe, hệ thống **không tạo tràn lan hàng chục phòng chat theo từng mã chuyến lẻ**, mà tự động quy tụ về **1 phòng chat 3 bên duy nhất (`TRIP_GROUP`) cho mỗi tổ hợp `(Admin – Tài xế – Tài khoản Khách hàng đăng nhập)`** (`ROOM-3P-<customer_account_id>-<driver_id>`).
   - **Ví dụ vận hành thực tế:** Nếu tài khoản *Tanaka Kenji* có 5 chuyến đi trong ngày do 2 lái xe khác nhau (*Nguyễn Văn Hùng* và *Trần Quốc Bảo*) phục vụ, ô chọn nhóm chat chỉ hiển thị gọn đúng **2 nhóm 3 bên** tương ứng với 2 lái xe đó (cộng với 1 kênh `Admin – Khách hàng`). Việc gom nhóm được tính theo **từng tài khoản đăng nhập cá nhân (`customer_account_id`)** chứ không gộp chung cả công ty khách hàng lớn, đảm bảo hội thoại riêng tư giữa từng hành khách với tài xế phục vụ mình.
2. **Tiêu đề phòng trực quan theo góc nhìn người đang mở (`build_perspective_title`):**
   - Cùng một phòng nhóm 3 bên giữa Khách *Tanaka Kenji*, Tài xế *Nguyễn Văn Hùng* và *Admin*:
     - **Admin mở xem:** `Nhóm 3 bên: Tanaka Kenji & TX Nguyễn Văn Hùng`
     - **Khách hàng mở xem:** `Nhóm 3 bên: TX Nguyễn Văn Hùng & Điều phối Admin`
     - **Tài xế mở xem:** `Nhóm 3 bên: KH Tanaka Kenji & Điều phối Admin`
   - Nếu chuyến xe đang chạy bằng xe/tài xế thay thế (`is_substitute_bu = true`), tiêu đề tự động gắn hậu tố **`(BU)`** để cả 3 bên nhận biết ngay.
3. **Theo dõi Trạng thái Đã xem chi tiết từng bên:**
   - Hiển thị rõ dưới chân mỗi tin nhắn thời điểm các bên đã đọc (ví dụ: `✓ Đã xem 14:06 · KH chưa đọc` hoặc `✓ TX đã đọc 14:08`), cập nhật tức thì qua `POST /api/v1/chat/rooms/{id}/read` và WebSocket.

---

## 2. Cơ Chế Tự Nhận Diện Ngôn Ngữ & Dịch Tự Động `VI ⇄ JA ⇄ EN`

- **Vị trí mã nguồn:** `api-server/src/domain/translation.rs` & `api-server/src/routes/chat.rs`
- **Quy trình xử lý một tin nhắn đa ngôn ngữ (`BR-LANG-01`):**
  1. **Tự nhận diện ngôn ngữ thực sự của văn bản (`detect_source_lang`):**
     - Không phụ thuộc cứng vào ngôn ngữ giao diện đang cài đặt! Nếu giao diện Tài xế đang để Tiếng Việt nhưng Tài xế gõ câu tiếng Anh (`"What is your name?"`) hoặc tiếng Nhật, bộ phân tích ký tự CJK / dấu Tiếng Việt / từ khóa từ vựng tiếng Anh vẫn nhận diện chính xác `orig_lang = "en"` (hoặc `"ja"` / `"vi"`).
  2. **Lưu trữ bất biến & Dịch có bộ nhớ đệm (`chat_message_translations`):**
     - Tin nhắn gốc luôn được lưu nguyên vẹn kèm `orig_lang` vào bảng `chat_messages`.
     - Hệ thống dịch sang 2 ngôn ngữ còn lại và lưu vào bảng cache `chat_message_translations` (tự động phát hiện và chữa lành các nhãn giả `[Dịch tự động ...]` cũ nếu có bằng bản dịch thật).
     - Khi tải khung nhìn tin nhắn (`ensure_viewport_translations`), tin của chính người gửi luôn hiện nguyên bản gốc; tin của đối phương hiển thị bản dịch khớp với ngôn ngữ giao diện người nhận kèm dòng chữ nhỏ hiển thị câu gốc bên dưới để đối chiếu minh bạch.

---

## 3. Tính Năng Đọc Giọng Nói Chéo Ngôn Ngữ Trực Tiếp Trên Xe (In-Car Voice / TTS)

- **Vấn đề thực tế giải quyết:** Khi Khách hàng (ví dụ chuyên gia Nhật) và Tài xế Việt Nam đang ngồi cùng nhau trên xe, việc hai người ngồi cách nhau 1 mét lại phải cúi xuống nhắn tin chat qua lại rất bất tiện và mất an toàn khi lái xe.
- **Cách hoạt động trên App Khách hàng (`SCR_CUS_009`) & App Lái xe (`SCR_DRV_006`):**
  1. Cả 2 App cung cấp bộ **Mẫu câu giao tiếp nhanh trên xe (`incar` / `pickup` / `time`)** (ví dụ: *"Nhờ anh chỉnh điều hòa mát hơn một chút giúp tôi nhé"*, *"Nhờ anh ghé cửa hàng tiện lợi gần nhất khoảng 5 phút nhé"*, *"Nhờ anh cho xe dừng ở phía trước để tôi xuống nhé"*).
  2. Khi người dùng chọn một mẫu câu từ danh sách (hoặc tự gõ câu vào **ô nhập tin nhắn**):
     - Ngay tại **ô đang nhập (Input Box)** xuất hiện nút biểu tượng **Loa đọc câu thoại** (đã lược bỏ icon loa ở các bong bóng tin nhắn lịch sử cũ để giao diện chat sạch sẽ đúng yêu cầu).
  3. **Tự động phát giọng nói theo ngôn ngữ của Đối phương (Cross-Language TTS):**
     - Hệ thống xác định ngôn ngữ của người đối thoại bên kia trong chuyến xe (ví dụ: Khách mở giao diện Tiếng Việt/Anh nhưng Tài xế là người Việt, hoặc Tài xế chọn mẫu câu bằng Tiếng Việt nhưng Khách trên xe là người Nhật `guest_lang = 'ja'`).
     - Khi bấm nút Loa ở ô nhập, ứng dụng tự động chuyển câu đang ở ô nhập sang ngôn ngữ của đối phương (`vi-VN`, `ja-JP`, hoặc `en-US`) và đọc to rõ ràng qua loa điện thoại bằng công nghệ Text-To-Speech mà **không bắt buộc phải gửi tin nhắn rác vào phòng chat**.

---

## 4. Gửi Nhiều Ảnh / Tài Liệu Vào Chat, Lưu Trữ S3 & Tự Xóa Sau 2 Tháng

- **Vị trí mã nguồn:**
  - Backend S3 Engine: `api-server/src/domain/s3_storage.rs` & `api-server/src/routes/chat.rs`
  - Mobile Preview Widget: `customer-app/lib/widgets/chat_attachment_viewer.dart`, `driver-app/lib/widgets/chat_attachment_viewer.dart`

### 4.1. Danh mục định dạng hỗ trợ & Kiểm duyệt an toàn (`validate_and_classify_chat_file`)
- **Dung lượng tối đa:** **`25 MB` / tệp** (request upload multipart hỗ trợ tới `38 MB`, cho phép chọn và tải lên **nhiều ảnh cùng lúc** trong một thao tác).
- **4 nhóm định dạng được phép:**
  1. **Ảnh (`IMAGE`):** `.jpg`, `.jpeg`, `.png`, `.webp`, `.gif`, và **đặc biệt hỗ trợ trực tiếp ảnh `.heic` / `.heif` chụp từ iPhone** (nhận diện cả qua phần mở rộng lẫn chữ ký byte nhị phân `ftypheic` / `mif1`, kèm bộ chuyển đổi `try_convert_heic_to_jpeg_preview` để mọi trình duyệt và máy Android đều xem trước được ảnh iPhone).
  2. **Excel (`EXCEL`):** `.xlsx`, `.xls`, `.csv`
  3. **Word (`WORD`):** `.docx`, `.doc`
  4. **PDF (`PDF`):** `.pdf`
- Mọi tệp thực thi hoặc định dạng lạ ngoài danh sách trên đều bị từ chối ngay từ tầng validate byte.

### 4.2. Kiến trúc Lưu trữ S3 & Trải nghiệm Xem Tệp Trong App (In-App Preview)
- **Lưu trữ S3 chuẩn AWS Signature V4 (`ChatS3Config`):**
  - Đọc cấu hình từ biến môi trường (`S3_BUCKET`, `S3_REGION`, `S3_ENDPOINT` / `AWS_ENDPOINT_URL_S3`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY`, `S3_CHAT_PREFIX`), tương thích hoàn toàn với AWS S3, Neon Object Storage, Cloudflare R2, MinIO (và có chế độ fallback ổ đĩa cục bộ `data/s3-bucket` khi chạy offline dev).
- **Trải nghiệm hiển thị kiểu ứng dụng nhắn tin hiện đại:**
  - **Với tệp Ảnh:** Hiển thị khung thumbnail bo góc ngay trong bong bóng chat; khi chạm vào ảnh trên App Khách hàng hoặc App Lái xe sẽ mở **trình xem ảnh phóng to (Zoomable In-App Lightbox) ngay bên trong ứng dụng** (tuyệt đối không đẩy văng người dùng ra trình duyệt ngoài), kèm nút tải ảnh về máy nếu cần.
  - **Với tệp Excel / Word / PDF:** Hiển thị thẻ tệp chuyên biệt có icon màu theo loại file (`XLSX` xanh lá, `DOCX` xanh dương, `PDF` đỏ), tên tệp, dung lượng KB/MB và nút **Tải về máy** qua luồng stream có xác thực quyền phòng chat.

### 4.3. Chính sách Tự động Xóa Tệp Cũ Quá 2 Tháng (`60 Ngày`)
- Khi tải lên bất kỳ tệp nào, hàm `compute_chat_file_expires_at` tự động gắn mốc hết hạn **`expires_at = created_at + 60 ngày`** (cấu hình được qua `CHAT_FILE_RETENTION_DAYS`, mặc định `60`).
- Tiến trình dọn dẹp tự động `cleanup_expired_chat_attachments` (chạy định kỳ ngầm trên server và có thể kích hoạt thủ công bởi Admin qua `POST /api/v1/chat/attachments/cleanup-expired`):
  - Quét mọi bản ghi đính kèm có `expires_at <= NOW()` và chưa xóa.
  - Gửi lệnh `DELETE` xóa thực sự object gốc (và bản ảnh preview JPEG của HEIC nếu có) khỏi bucket **S3** để giải phóng dung lượng lưu trữ đám mây, sau đó đánh dấu trạng thái tệp đã hết hạn lưu trữ trên tin nhắn cũ mà không làm mất nội dung hội thoại văn bản.

### 4.4. Lưu trữ S3 Bền Vững cho Ảnh Thẻ Nhận Diện Tài Xế 3×4 (`drivers/avatars/*`)
- Khác với tệp đính kèm tin nhắn chat có vòng đời tự hủy sau 60 ngày, **Ảnh thẻ nhận diện Tài xế 3×4** tải lên từ trang `/drivers/form` trên Web Admin (`POST /api/v1/drivers/avatar-upload` trong `crates/nori-routes-fleet/src/drivers.rs`) được lưu tách biệt ở nhánh tiền tố `avatars/` trên cùng hạ tầng S3 (hoặc bộ đệm bền vững tương thích) và gắn link `/api/v1/drivers/avatars/{key}` vào cột `driver_profiles.avatar_url`.
- Ảnh thẻ tài xế **không nằm trong diện quét xóa 60 ngày**, luôn hiển thị ổn định trên thẻ chuyến đi của **App Khách hàng** để hành khách nhận diện tài xế đón mình; chỉ khi Admin chủ động tải ảnh thẻ mới hoặc bấm *Xóa ảnh* trên `/drivers/form` thì hệ thống mới cập nhật lại liên kết.
