# Báo Cáo Đánh Giá Kiến Trúc & Dự Toán Chi Phí Triển Khai Thực Tế Trên AWS (`ap-southeast-1` Singapore)

> **Phạm vi tài liệu:** Đánh giá chi tiết phương án triển khai thương mại (Production) toàn bộ hệ sinh thái **NORI (`v1.0.12 · Build 18`)** lên hạ tầng **Amazon Web Services (AWS — Region `ap-southeast-1` Singapore, độ trễ về Việt Nam `~28–35 ms`)**, bao gồm đầy đủ chi phí **thuê Server (Compute / Load Balancer)**, **Cơ sở dữ liệu (Amazon RDS PostgreSQL 16)**, **Web/PWA Hosting & CDN (S3 + CloudFront)**, **Lưu trữ File S3**, **Email / Tên miền / SSL / Sao lưu**, và so sánh trực tiếp với mô hình **Managed Cloud PaaS (`Vercel + Render + Neon`)**.

---

## 1. Lợi Thế Kiến Trúc Giúp NORI Tiết Kiệm `65% – 75%` Chi Phí Server AWS

1. **Lõi Backend Rust (`Axum 0.8 + Tokio + SQLx` — 4 Cargo Crates) chạy Native trên chip AWS Graviton3 ARM64:**
   - Mức tiêu thụ RAM thực tế của `nori-api-server` khi tải cao chỉ khoảng **`45 – 90 MB` RAM** (đỉnh xử lý ảnh OCR / WebSocket đồng thời `< 150 MB` RAM), nhẹ hơn gấp **10–15 lần** so với các hệ thống viết bằng Java Spring Boot hoặc Node.js (`1,5 – 4 GB` RAM).
   - Biên dịch trực tiếp sang kiến trúc **`aarch64` (AWS Graviton2/Graviton3 — dòng `t4g` / `c7g` và RDS `db.t4g`)** giúp giảm ngay **~20% đơn giá thuê giờ** và tăng **~35–40% hiệu năng/USD** so với máy chủ x86 truyền thống.
2. **Truy vấn SQLx Theo Lô Không N+1 (`40` bảng 3NF · `47` chỉ mục B-Tree/Unique):**
   - Toàn bộ các màn hình nặng như Lưới điều phối 30 ngày (`/dispatch/matrix`), Quỹ xe/tài xế trống (`DispatchConflictSnapshot` 1 CTE JSON duy nhất) và Bảng kê thanh toán `24–23` (`/billing-reports`) đều gom truy vấn theo lô `= ANY($1)` kết hợp cache `O(1)` trong RAM, giúp giảm tải CPU/IOPS cho **Amazon RDS PostgreSQL** xuống mức tối thiểu.
3. **Hosting Web Admin & 2 Mobile Web PWA trên `Amazon S3 + CloudFront Edge VN` gần như `0 đ`:**
   - Gói tĩnh của `web-admin` (Nuxt 3 SPA/Static) cùng 2 ứng dụng PWA (`customer-app`, `driver-app`) được phân phối qua **Amazon CloudFront** (có cụm máy chủ biên Edge POP đặt trực tiếp tại **Hà Nội & TP.HCM**, tốc độ tải trang `< 10 ms`).
   - Hạn mức **Always Free vĩnh viễn** của CloudFront tặng sẵn **1 TB băng thông ra (Data Transfer Out) + 10.000.000 lượt truy cập HTTPS mỗi tháng** — dư sức phục vụ quy mô tới `500 xe` với chi phí CDN xấp xỉ **`0 – 80.000 đ/tháng`**.
4. **Cơ chế Tự Dọn Lưu Trữ S3 60 Ngày & Tránh Bẫy Phí Ẩn `AWS NAT Gateway` (`-$35/tháng`):**
   - Luồng dọn dẹp tự động `spawn_chat_attachment_retention_cleaner` xóa file đính kèm chat quá `60` ngày và nén ảnh iPhone `.heic` sang `.jpg` gọn nhẹ (riêng ảnh thẻ tài xế `avatars/*` giữ bền vững nhưng dung lượng chỉ `< 200 KB/ảnh`), giữ tổng dung lượng S3 dưới `5 – 60 GB`.
   - **Thiết kế VPC tránh phí NAT Gateway:** Thay vì bật Managed NAT Gateway tốn cứng `~$33–$45/tháng` dù ít dùng, kiến trúc VPC của NORI đặt RDS PostgreSQL trong **Private Subnet** (chỉ mở cổng `5432` cho Security Group của API Server), đặt API Server/ALB với IPv4/IPv6 kiểm soát chặt qua Security Group, và nối tới S3 thông qua **VPC Gateway Endpoint for S3 (Miễn phí `0 USD`)**.

---

## 2. Kiến Trúc Triển Khai Chuẩn Trên AWS (`ap-southeast-1` Singapore)

```mermaid
flowchart LR
    USERS["👥 Người dùng (R01..R05)\n• Web Admin (Nuxt 3)\n• Customer & Driver App (iOS/Android/PWA)"] --> R53["🌐 Route 53 DNS\n+ ACM SSL/TLS (0đ)"]
    R53 --> CF["⚡ Amazon CloudFront CDN\n(Edge POP Hà Nội & TP.HCM\n1 TB/tháng Always Free)"]
    CF -->|"Static UI & 2 PWAs\n+ Ảnh thẻ TX 3x4"| S3WEB["🪣 Amazon S3\n(Web/PWA Hosting +\nChat 60d & Avatars)"]
    CF -->|"/api/v1/* & WS /ws/chat"| ALB["🛡️ EC2 Nginx / AWS ALB\n(TLS 1.3 · HTTP/2 · WebSocket)"]
    ALB --> API["🦀 Rust API Server\n(EC2 Graviton t4g / ECS Fargate\nRAM thực tế < 120 MB)"]
    API -->|"Private VPC :5432\nAES-256-GCM Vault"| RDS["🐘 Amazon RDS PostgreSQL 16\n(db.t4g Graviton · gp3 SSD\nAuto-Snapshot 7–30 ngày)"]
    API -->|"VPC Gateway Endpoint (0đ)"| S3WEB
    API -->|"7 mẫu Email đơn ngữ"| SES["✉️ Amazon SES\n($0.10 / 1.000 email)"]
```

---

## 3. Bảng Dự Toán Chi Phí Thuê Server, Database & Hosting AWS Theo 3 Gói Quy Mô

*(Đơn giá tính theo vùng **AWS Singapore `ap-southeast-1`**, tỷ giá quy đổi dự toán `1 USD = 25.500 VNĐ`, vận hành `24/7` = `730 giờ/tháng`).*

| Hạng mục Hạ tầng AWS | **Gói A — AWS Lean Production**<br>*(Quy mô `30 – 80 Xe` · Tiết kiệm)* | **Gói B — AWS Standard Production**<br>*(Quy mô `100 – 250 Xe` · Chuẩn DN)* | **Gói C — AWS High-Availability (Multi-AZ)**<br>*(Quy mô `300 – 500+ Xe` · SLA 99,95%)* |
| :--- | :--- | :--- | :--- |
| **1. Thuê Server Ứng dụng (Compute & Load Balancer)**<br>*Chạy Rust API + WS + Nitro Edge* | **1× EC2 Graviton `t4g.small` (2 vCPU, 2 GB RAM)** + 20 GB gp3 SSD + Caddy/Nginx Auto-SSL *(hoặc AWS Lightsail 2 GB)*<br>👉 **`~310.000 – 450.000 đ / tháng`** *($12 – $18)* | **1× EC2 `t4g.medium` (2 vCPU, 4 GB RAM)** hoặc **ECS Fargate** + **Application Load Balancer (ALB)**<br>👉 **`~640.000 – 1.150.000 đ / tháng`** *($25 – $45)* | **2× Node ECS Fargate / `c7g.medium`** chạy song song ở **2 Availability Zones** + **ALB + AWS WAF**<br>👉 **`~1.860.000 – 2.300.000 đ / tháng`** *($73 – $90)* |
| **2. Thuê Database (`Amazon RDS for PostgreSQL 16`)**<br>*40 bảng 3NF · 47 chỉ mục · AES-256-GCM* | **RDS `db.t4g.micro` / `db.t4g.small` (Single-AZ)** + `20–30 GB gp3 SSD` + Auto Backup 7 ngày<br>👉 **`~410.000 – 765.000 đ / tháng`** *($16 – $30)* | **RDS `db.t4g.medium` (4 GB RAM, 1-Yr RI / On-Demand)** + `50 GB gp3 SSD` + Auto Backup 14 ngày<br>👉 **`~1.150.000 – 1.600.000 đ / tháng`** *($45 – $63)* | **RDS `db.t4g.medium` Multi-AZ (Primary + Standby khác AZ, tự failover 60s)** + `100 GB gp3` + Backup 30d<br>👉 **`~2.680.000 – 3.570.000 đ / tháng`** *($105 – $140)* |
| **3. Web / PWA Hosting & CDN (`S3 + CloudFront`)**<br>*Web Admin + Customer PWA + Driver PWA* | **S3 Static + CloudFront CDN** *(Nằm trọn trong gói 1 TB & 10M req Always Free)*<br>👉 **`0 – 50.000 đ / tháng`** *($0 – $2)* | **S3 + CloudFront Edge VN** *(~60–100 GB/tháng, POP Hà Nội & TP.HCM)*<br>👉 **`~25.000 – 80.000 đ / tháng`** *($1 – $3)* | **S3 + CloudFront Edge VN + Access Logs** *(~180–250 GB/tháng)*<br>👉 **`~80.000 – 180.000 đ / tháng`** *($3 – $7)* |
| **4. Lưu trữ S3, Sao lưu, DNS, SSL & Email SES**<br>*Ảnh thẻ TX 3×4 + Chat 60d + Route 53 + SES* | **S3 (~10 GB) + Route 53 ($1) + ACM SSL (0đ) + SES (~5k mail)**<br>👉 **`~80.000 – 150.000 đ / tháng`** *($3 – $6)* | **S3 (~25 GB) + Route 53 + SES (~15k mail) + CloudWatch Logs**<br>👉 **`~150.000 – 280.000 đ / tháng`** *($6 – $11)* | **S3 (~60 GB) + Route 53 + SES (~40k mail) + CloudWatch Alarms**<br>👉 **`~280.000 – 510.000 đ / tháng`** *($11 – $20)* |
| **5. Kênh App Mobile & AI OCR/Voice (Nếu bật)**<br>*Apple Dev ($99/năm) + Gemini/GPT Flash* | Apple Dev phân bổ tháng (`~210k`) + AI OCR/Voice nhẹ<br>👉 **`~220.000 – 300.000 đ / tháng`** | Apple Dev + AI Quét phiếu giấy & Giọng nói tài xế<br>👉 **`~320.000 – 450.000 đ / tháng`** | Apple Dev + AI Quét phiếu giấy & Giọng nói toàn đội xe<br>👉 **`~450.000 – 660.000 đ / tháng`** |
| **∑ HẠ TẦNG AWS THUẦN (SERVER + DB + HOSTING)**<br>*(Khi dùng Bản đồ Option 1 OSM = `0 đ`)* | **`~1.020.000 – 1.715.000 đ / tháng`**<br>*(~$40 – $67 / tháng)*<br>*~21.000 – 34.000 đ / xe / tháng* | **`~2.285.000 – 3.560.000 đ / tháng`**<br>*(~$90 – $140 / tháng)*<br>*~18.000 – 28.000 đ / xe / tháng* | **`~5.350.000 – 7.220.000 đ / tháng`**<br>*(~$210 – $283 / tháng)*<br>*~13.000 – 18.000 đ / xe / tháng* |
| **∑ TỔNG TCO AWS + BẢN ĐỒ VIETMAP (OPTION 2)** | **30 xe: `~3,0 – 3,7 triệu đ / tháng`** | **100 xe: `~8,7 – 10,0 triệu đ / tháng`** | **300 xe: `~21,2 – 23,0 tr`** · **500 xe: `~27,9 – 29,7 tr`** |
| **∑ TỔNG TCO AWS + VIETMAP & GOOGLE (OPTION 3)** | **30 xe: `~2,6 – 3,7 triệu đ / tháng`** | **100 xe: `~9,2 – 10,5 triệu đ / tháng`** | **300 xe: `~26,7 – 28,6 tr`** · **500 xe: `~38,2 – 40,1 tr`** |

> **Ghi chú tiết kiệm thêm `30% – 40%` trên AWS:** Khi hệ thống chạy ổn định sau 1–2 tháng đầu, doanh nghiệp mua gói cam kết **1-Year Compute Savings Plans & RDS Reserved Instance (No Upfront)** sẽ giảm tiếp chi phí EC2/Fargate và RDS xuống còn **`~820.000 – 1.350.000 đ/tháng`** (Gói A) hoặc **`~1.850.000 – 2.800.000 đ/tháng`** (Gói B).

---

## 4. So Sánh Chiến Lược: Triển Khai Thuần AWS vs Managed Cloud PaaS (`Vercel + Render + Neon`)

| Tiêu chí Đánh giá | **Phương án 1: Thuần AWS (`EC2/Fargate + RDS + S3/CloudFront`)** | **Phương án 2: Managed PaaS (`Render + Neon Postgres + Vercel`)** |
| :--- | :--- | :--- |
| **Chi phí Hạ tầng thuần (`30 – 100 Xe`)** | **`~1,02 – 3,56 triệu đ / tháng`** *($40 – $140)* | **`~0,65 – 2,10 triệu đ / tháng`** *($26 – $82)* |
| **Chi phí Hạ tầng thuần (`300 – 500 Xe`)** | **`~5,35 – 7,22 triệu đ / tháng`** *(Multi-AZ HA)* | **`~3,50 – 5,40 triệu đ / tháng`** |
| **Độ trễ Mạng về Việt Nam** | **Tốt nhất (`~28 – 35 ms`)**: Toàn bộ Compute, RDS & S3 đặt chung tại Singapore + CloudFront POP Hà Nội/TP.HCM `< 10 ms`. | Rất tốt (`~30 – 45 ms` khi chọn vùng Singapore cho cả Render & Neon; Vercel Edge POP tại VN). |
| **Kiểm soát Mạng riêng (VPC), Bảo mật & Tuân thủ ISO 27001** | **Tuyệt đối (100%):** CSDL nằm hoàn toàn trong Private Subnet không có IP Public, hỗ trợ AWS KMS, WAF, VPC Flow Logs, đáp ứng kiểm toán khắt khe của tập đoàn Nhật Bản. | Tốt ở mức ứng dụng (TLS + IP Allowlist trên Neon Scale), nhưng ít tùy biến tầng mạng nội bộ hơn AWS VPC. |
| **Hóa đơn Đỏ GTGT (VAT) tại Việt Nam** | **Hỗ trợ 100% Hóa đơn VAT VNĐ** khi ký qua Đại lý Ủy quyền AWS tại Việt Nam (CMC, Viettel, FPT, Renova...) — không lo thẻ tín dụng quốc tế & thuế nhà thầu FCT. | Thanh toán thẻ quốc tế USD (cần tự kê khai nộp Thuế nhà thầu FCT ~10%). |
| **Công sức Vận hành (DevOps Ops)** | Trung bình (cần cấu hình VPC, Security Group, IAM, Auto-Backup lần đầu — khoảng `0,5 – 1 ngày` bằng Terraform/Docker). | Gần như bằng `0` (Zero-Ops: tự động build & deploy khi `git push`). |

### Khuyến Nghị Lộ Trình Triển Khai Cho Doanh Nghiệp
1. **Giai đoạn UAT & Vận hành Khởi điểm (`< 50 xe` trong 1–3 tháng đầu):** Có thể dùng ngay **Managed PaaS (`Vercel + Render Starter + Neon Launch` ~ `700k – 1,2 triệu đ/tháng`)** hoặc **AWS Gói A (`EC2 t4g.small + RDS db.t4g.small + S3/CloudFront` ~ `1,1 – 1,6 triệu đ/tháng`)** để tối ưu chi phí ban đầu.
2. **Giai đoạn Vận hành Thương mại Chính thức cho Khách hàng Nhật Bản (`100 – 500+ xe`):** Khuyến nghị chuyển sang **AWS Singapore Gói B hoặc Gói C (Multi-AZ)** ký qua đối tác AWS tại Việt Nam để hưởng **độ trễ `< 35 ms`, CSDL Private VPC khép kín chuẩn kiểm toán doanh nghiệp Nhật, tự động Failover 60 giây và 100% hóa đơn đỏ VAT nội địa**.
