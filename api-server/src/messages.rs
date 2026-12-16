use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct LocalizedText {
    pub vi: &'static str,
    pub ja: &'static str,
    pub en: &'static str,
}

#[derive(Debug, Clone, Serialize)]
pub struct SpecMessage {
    pub code: &'static str,
    pub msg_type: &'static str,
    pub text: LocalizedText,
}

/// Complete catalog of all 51 MSG-* codes from Tab `02_MESSAGES` in SPEC-BUS SUPPORT.xlsx
pub fn lookup_message(code: &str) -> SpecMessage {
    match code {
        // Common
        "MSG-COM-E01" => SpecMessage {
            code: "MSG-COM-E01",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Vui lòng nhập đầy đủ các trường bắt buộc.",
                ja: "必須項目をすべて入力してください。",
                en: "Please fill in all required fields.",
            },
        },
        "MSG-COM-E02" => SpecMessage {
            code: "MSG-COM-E02",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Mật khẩu xác nhận không khớp với mật khẩu mới.",
                ja: "確認用パスワードが新しいパスワードと一致しません。",
                en: "Confirmation password does not match the new password.",
            },
        },
        "MSG-COM-E03" => SpecMessage {
            code: "MSG-COM-E03",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Số điện thoại không hợp lệ (chỉ gồm chữ số, từ 9 đến 11 số).",
                ja: "電話番号の形式が正しくありません（9〜11桁の数字）。",
                en: "Invalid phone number format (9 to 11 digits only).",
            },
        },
        "MSG-COM-E04" => SpecMessage {
            code: "MSG-COM-E04",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Địa chỉ Email không đúng định dạng.",
                ja: "メールアドレスの形式が正しくありません。",
                en: "Invalid email address format.",
            },
        },
        "MSG-COM-S01" => SpecMessage {
            code: "MSG-COM-S01",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã lưu thay đổi thành công.",
                ja: "変更を保存しました。",
                en: "Changes saved successfully.",
            },
        },
        "MSG-COM-S02" => SpecMessage {
            code: "MSG-COM-S02",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã chuyển đổi ngôn ngữ hiển thị.",
                ja: "表示言語を切り替えました。",
                en: "Display language switched.",
            },
        },

        // Auth (BR-AUTH-01)
        "MSG-AUTH-E01" => SpecMessage {
            code: "MSG-AUTH-E01",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Thông tin đăng nhập hoặc mật khẩu không chính xác.",
                ja: "ログインIDまたはパスワードが正しくありません。",
                en: "Invalid login credentials or password.",
            },
        },
        "MSG-AUTH-E02" => SpecMessage {
            code: "MSG-AUTH-E02",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Mã công ty không tồn tại trên hệ thống. Vui lòng kiểm tra lại với Quản lý doanh nghiệp.",
                ja: "企業コードが存在しません。企業の管理者にご確認ください。",
                en: "Company code not found. Please verify with your corporate manager.",
            },
        },
        "MSG-AUTH-E03" => SpecMessage {
            code: "MSG-AUTH-E03",
            msg_type: "Warning",
            text: LocalizedText {
                vi: "Tài khoản đang chờ Quản lý doanh nghiệp phê duyệt.",
                ja: "アカウントは企業管理者の承認待ちです。",
                en: "Your account is awaiting corporate manager approval.",
            },
        },
        "MSG-AUTH-E04" => SpecMessage {
            code: "MSG-AUTH-E04",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Mã OTP không chính xác hoặc đã hết hạn.",
                ja: "OTPコードが正しくないか、有効期限が切れています。",
                en: "Invalid or expired OTP code.",
            },
        },
        "MSG-AUTH-E05" => SpecMessage {
            code: "MSG-AUTH-E05",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Mật khẩu phải từ 8–64 ký tự, bao gồm cả chữ và số, không chứa khoảng trắng.",
                ja: "パスワードは8〜64文字の半角英数字を含み、空白は使用できません。",
                en: "Password must be 8–64 characters with both letters and numbers, no spaces.",
            },
        },
        "MSG-AUTH-S01" => SpecMessage {
            code: "MSG-AUTH-S01",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đăng ký tài khoản khách lẻ thành công.",
                ja: "個人アカウントの登録が完了しました。",
                en: "Individual account registered successfully.",
            },
        },
        "MSG-AUTH-S02" => SpecMessage {
            code: "MSG-AUTH-S02",
            msg_type: "Info",
            text: LocalizedText {
                vi: "Đã gửi yêu cầu tham gia doanh nghiệp. Vui lòng chờ Quản lý phê duyệt.",
                ja: "企業参加申請を送信しました。管理者の承認をお待ちください。",
                en: "Corporate join request submitted. Please await manager approval.",
            },
        },
        "MSG-AUTH-S03" => SpecMessage {
            code: "MSG-AUTH-S03",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã gửi mã OTP (6 chữ số) tới Email đã đăng ký.",
                ja: "登録メールアドレス宛に6桁のOTPを送信しました。",
                en: "A 6-digit OTP has been sent to your registered email.",
            },
        },
        "MSG-AUTH-S04" => SpecMessage {
            code: "MSG-AUTH-S04",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đặt lại mật khẩu thành công. Vui lòng đăng nhập bằng mật khẩu mới.",
                ja: "パスワードを再設定しました。新しいパスワードでログインしてください。",
                en: "Password reset successfully. Please sign in with your new password.",
            },
        },
        "MSG-AUTH-S05" => SpecMessage {
            code: "MSG-AUTH-S05",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đổi mật khẩu thành công.",
                ja: "パスワードを変更しました。",
                en: "Password changed successfully.",
            },
        },

        // Web Admin
        "MSG-WEB-E01" => SpecMessage {
            code: "MSG-WEB-E01",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Xung đột lịch: Xe, Tài xế hoặc Hành khách đã có chuyến trùng giờ, đang nghỉ phép hoặc khóa bảo dưỡng.",
                ja: "スケジュール競合：指定時間帯に車両・運転手・または乗客が別便・休暇・整備ロック中です。",
                en: "Schedule conflict: Vehicle, Driver, or Passenger already has an overlapping trip, leave, or maintenance lock.",
            },
        },
        "MSG-WEB-E02" => SpecMessage {
            code: "MSG-WEB-E02",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Hạng bằng lái của Tài xế không đủ điều kiện điều khiển loại xe này.",
                ja: "運転手の免許区分がこの車両の運転要件を満たしていません。",
                en: "Driver's license class is insufficient to operate this vehicle.",
            },
        },
        "MSG-WEB-E03" => SpecMessage {
            code: "MSG-WEB-E03",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Biển số xe đã tồn tại trong hệ thống.",
                ja: "この車両ナンバーは既に登録されています。",
                en: "License plate number already exists in the system.",
            },
        },
        "MSG-WEB-E04" => SpecMessage {
            code: "MSG-WEB-E04",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Số điện thoại đã được sử dụng bởi một tài khoản khác trên hệ thống.",
                ja: "この電話番号は既に別アカウントで使用されています。",
                en: "Phone number is already in use by another account in the system.",
            },
        },
        "MSG-WEB-E05" => SpecMessage {
            code: "MSG-WEB-E05",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Ngày kết thúc phải lớn hơn hoặc bằng ngày bắt đầu.",
                ja: "終了日は開始日以降の日付を指定してください。",
                en: "End date must be on or after the start date.",
            },
        },
        "MSG-WEB-E06" => SpecMessage {
            code: "MSG-WEB-E06",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Địa chỉ Email đã được sử dụng bởi một tài khoản khác trên hệ thống.",
                ja: "このメールアドレスは既に別アカウントで使用されています。",
                en: "Email address is already in use by another account in the system.",
            },
        },
        "MSG-WEB-E07" => SpecMessage {
            code: "MSG-WEB-E07",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Mã đăng nhập (Login ID) đã tồn tại trên hệ thống.",
                ja: "このログインIDは既に登録されています。",
                en: "Login ID already exists in the system.",
            },
        },
        "MSG-WEB-E08" => SpecMessage {
            code: "MSG-WEB-E08",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Mã chi nhánh đã tồn tại trên hệ thống.",
                ja: "この支店コードは既に登録されています。",
                en: "Branch code already exists in the system.",
            },
        },
        "MSG-WEB-W01" => SpecMessage {
            code: "MSG-WEB-W01",
            msg_type: "Warning",
            text: LocalizedText {
                vi: "Cảnh báo: Chuyến thuộc diện cần đổi xe/tài xế thay thế (BU) cho lịch cố định.",
                ja: "注意：定期契約便に対する代車・代務運転手（BU）の手配が必要です。",
                en: "Warning: Substitute vehicle/driver (BU) arrangement required for fixed contract trip.",
            },
        },
        "MSG-WEB-W02" => SpecMessage {
            code: "MSG-WEB-W02",
            msg_type: "Warning",
            text: LocalizedText {
                vi: "Cảnh báo: Có xe đang đỗ bãi quá 5 ngày chưa hoạt động — cần xếp lịch nổ máy bảo quản.",
                ja: "注意：5日以上稼働していない待機車両があります。暖機運転を手配してください。",
                en: "Warning: Idle vehicle (>= 5 days) detected — please schedule an engine warm-up.",
            },
        },
        "MSG-WEB-W03" => SpecMessage {
            code: "MSG-WEB-W03",
            msg_type: "Warning",
            text: LocalizedText {
                vi: "Hợp đồng sắp đến hạn kết thúc (còn <= 30 ngày).",
                ja: "契約終了日まで残り30日以内です。",
                en: "Contract is approaching expiration (<= 30 days remaining).",
            },
        },
        "MSG-WEB-S01" => SpecMessage {
            code: "MSG-WEB-S01",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã chốt lịch điều phối thành công.",
                ja: "配車スケジュールを確定しました。",
                en: "Dispatch schedule confirmed successfully.",
            },
        },
        "MSG-WEB-S02" => SpecMessage {
            code: "MSG-WEB-S02",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã gửi Email xác nhận lịch xe và cập nhật cờ [M].",
                ja: "配車確定メールを送信し、[M]フラグを更新しました。",
                en: "Confirmation email sent and [M] flag updated.",
            },
        },
        "MSG-WEB-S03" => SpecMessage {
            code: "MSG-WEB-S03",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã chốt đối soát Km và khóa phí vượt định mức.",
                ja: "走行距離の精算を確定し、超過料金をロックしました。",
                en: "Mileage settlement finalized and excess fee locked.",
            },
        },
        "MSG-WEB-S04" => SpecMessage {
            code: "MSG-WEB-S04",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã lưu vào danh sách Đơn nháp chờ xếp xe.",
                ja: "未割当の下書きリストに保存しました。",
                en: "Saved to Draft queue awaiting vehicle assignment.",
            },
        },
        "MSG-WEB-S05" => SpecMessage {
            code: "MSG-WEB-S05",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã cập nhật danh mục chi nhánh thành công.",
                ja: "支店マスタを更新しました。",
                en: "Branch directory updated successfully.",
            },
        },
        "MSG-WEB-S06" => SpecMessage {
            code: "MSG-WEB-S06",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã xuất tệp báo cáo đối soát Km (CSV).",
                ja: "走行距離精算レポート（CSV）を出力しました。",
                en: "Mileage settlement report (CSV) exported.",
            },
        },
        "MSG-WEB-S07" => SpecMessage {
            code: "MSG-WEB-S07",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã tự động sinh lịch chạy cố định theo hợp đồng.",
                ja: "契約に基づき定期配車スケジュールを自動生成しました。",
                en: "Fixed contract trips automatically generated.",
            },
        },
        "MSG-WEB-S08" => SpecMessage {
            code: "MSG-WEB-S08",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã tạo nhân bản hợp đồng mới thành công.",
                ja: "契約を複製して新規作成しました。",
                en: "Contract cloned successfully.",
            },
        },
        "MSG-WEB-S09" => SpecMessage {
            code: "MSG-WEB-S09",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã cập nhật trạng thái Báo nghỉ tháng và mở xe vào Quỹ xe trống.",
                ja: "月間運休を更新し、空き車両プールに開放しました。",
                en: "Monthly-off status updated and vehicle released to Available Pool.",
            },
        },

        // Customer App
        "MSG-CUS-E01" => SpecMessage {
            code: "MSG-CUS-E01",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Tài khoản của bạn không có quyền phê duyệt doanh nghiệp (chỉ dành cho Quản lý R03).",
                ja: "企業承認の権限がありません（企業管理者R03専用）。",
                en: "You do not have corporate approval permission (R03 Managers only).",
            },
        },
        "MSG-CUS-E02" => SpecMessage {
            code: "MSG-CUS-E02",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Ngày chọn nằm ngoài thời hạn hiệu lực hoặc ngày vận hành của Hợp đồng.",
                ja: "選択した日付は契約有効期間または運行曜日外です。",
                en: "Selected date falls outside the contract validity period or operating days.",
            },
        },
        "MSG-CUS-S01" => SpecMessage {
            code: "MSG-CUS-S01",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã gửi yêu cầu đặt xe trực tiếp tới Bộ phận Điều phối.",
                ja: "配車センターへ予約リクエストを送信しました。",
                en: "Booking request sent directly to Dispatch Center.",
            },
        },
        "MSG-CUS-S02" => SpecMessage {
            code: "MSG-CUS-S02",
            msg_type: "Info",
            text: LocalizedText {
                vi: "Đã gửi yêu cầu đặt xe tới Quản lý doanh nghiệp phê duyệt.",
                ja: "企業管理者へ予約承認リクエストを送信しました。",
                en: "Booking request submitted to Corporate Manager for approval.",
            },
        },
        "MSG-CUS-S03" => SpecMessage {
            code: "MSG-CUS-S03",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã báo lịch không dùng xe tháng — thông báo đã gửi tới Điều phối.",
                ja: "月間運休を登録し、配車担当へ通知しました。",
                en: "Monthly-off date reported and Dispatch notified.",
            },
        },
        "MSG-CUS-S04" => SpecMessage {
            code: "MSG-CUS-S04",
            msg_type: "Info",
            text: LocalizedText {
                vi: "Đã gửi nhắc nhở bố trí xe thay thế (BU) tới Bộ phận Điều phối.",
                ja: "配車担当へ代車（BU）手配のリマインドを送信しました。",
                en: "Substitute vehicle (BU) reminder sent to Dispatch.",
            },
        },
        "MSG-CUS-S05" => SpecMessage {
            code: "MSG-CUS-S05",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã phê duyệt thành viên doanh nghiệp — tài khoản nhân viên đã được kích hoạt.",
                ja: "社員メンバーを承認し、アカウントを有効化しました。",
                en: "Corporate member approved — employee account activated.",
            },
        },
        "MSG-CUS-S06" => SpecMessage {
            code: "MSG-CUS-S06",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã phê duyệt yêu cầu đặt xe và chuyển sang Điều phối xếp xe.",
                ja: "配車申請を承認し、配車センターへ転送しました。",
                en: "Booking request approved and forwarded to Dispatch.",
            },
        },
        "MSG-CUS-S07" => SpecMessage {
            code: "MSG-CUS-S07",
            msg_type: "Info",
            text: LocalizedText {
                vi: "Đã từ chối yêu cầu.",
                ja: "申請を却下しました。",
                en: "Request rejected.",
            },
        },

        // Driver App
        "MSG-DRV-E01" => SpecMessage {
            code: "MSG-DRV-E01",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Không thể chuyển bước ngược hoặc bỏ cóc tiến trình chuyến đi (1 chiều: Đang đón -> Khách trên xe -> Hoàn thành).",
                ja: "運行ステータスを戻したりスキップすることはできません（迎車中→乗車中→完了の一方通行）。",
                en: "Trip step progression is strictly one-way (Pickup -> Onboard -> Done).",
            },
        },
        "MSG-DRV-W01" => SpecMessage {
            code: "MSG-DRV-W01",
            msg_type: "Warning",
            text: LocalizedText {
                vi: "Chú ý: Tổng Km GPS phục vụ hôm nay đã vượt định mức hợp đồng.",
                ja: "注意：本日のGPS運行距離が契約上限を超過しています。",
                en: "Notice: Today's total GPS service mileage exceeds the contract limit.",
            },
        },
        "MSG-DRV-S01" => SpecMessage {
            code: "MSG-DRV-S01",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã cập nhật bước tiến trình chuyến đi và đồng bộ GPS.",
                ja: "運行ステータスを更新し、GPSを同期しました。",
                en: "Trip step updated and GPS synchronized.",
            },
        },

        // Chat & Notification
        "MSG-CHAT-S01" => SpecMessage {
            code: "MSG-CHAT-S01",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã gửi tin nhắn kèm bản dịch tự động.",
                ja: "自動翻訳付きでメッセージを送信しました。",
                en: "Message sent with automatic translation.",
            },
        },
        "MSG-NOTIF-S01" => SpecMessage {
            code: "MSG-NOTIF-S01",
            msg_type: "Success",
            text: LocalizedText {
                vi: "Đã đánh dấu đọc thông báo.",
                ja: "通知を既読にしました。",
                en: "Notification marked as read.",
            },
        },
        "MSG-AUTH-E99" => SpecMessage {
            code: "MSG-AUTH-E99",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Phiên đăng nhập không hợp lệ hoặc không đủ quyền truy cập.",
                ja: "セッションが無効か、アクセス権限がありません。",
                en: "Invalid session or insufficient permissions.",
            },
        },
        _ => SpecMessage {
            code: "MSG-SYS-ERR",
            msg_type: "Error",
            text: LocalizedText {
                vi: "Đã xảy ra lỗi hệ thống.",
                ja: "システムエラーが発生しました。",
                en: "An internal system error occurred.",
            },
        },
    }
}
