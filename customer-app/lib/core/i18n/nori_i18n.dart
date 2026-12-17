/// Full Trilingual i18n (VI / JA / EN), System Messages (`MSG-*`),
/// Screen Metadata (`SCR_CUS_001`..`SCR_CUS_010`), and Smart 3-Way Chat Translator.
library;

import 'dart:convert';

import '../../services/nori_transport.dart';

enum AppLang {
  vi('vi', '🇻🇳', 'Tiếng Việt', 'VI'),
  ja('ja', '🇯🇵', '日本語', 'JA'),
  en('en', '🇬🇧', 'English', 'EN');

  const AppLang(this.code, this.flag, this.label, this.shortCode);
  final String code;
  final String flag;
  final String label;
  final String shortCode;

  String get fullLabel => '$flag $label';

  static AppLang fromCode(String? raw) {
    switch (raw?.toLowerCase()) {
      case 'ja':
      case 'jp':
        return AppLang.ja;
      case 'en':
        return AppLang.en;
      default:
        return AppLang.vi;
    }
  }
}

/// Trilingual helper matching `NR.bi(vi, ja, en)`.
String bi(AppLang lang, String vi, String ja, [String? en]) {
  switch (lang) {
    case AppLang.vi:
      return vi;
    case AppLang.ja:
      return ja;
    case AppLang.en:
      return en ?? vi;
  }
}

enum CustomerScreenId {
  scrCus001(
    code: 'SCR_CUS_001',
    isAuth: true,
    titleVi: 'Đăng nhập App Khách hàng',
    titleJa: '顧客アプリ専用ログイン',
    titleEn: 'Customer App Login',
  ),
  scrCus002(
    code: 'SCR_CUS_002',
    isAuth: true,
    titleVi: 'Đăng ký tài khoản (Cá nhân & DN)',
    titleJa: '顧客アプリ新規登録（個人・法人）',
    titleEn: 'Customer App Sign Up',
  ),
  scrCus003(
    code: 'SCR_CUS_003',
    isAuth: true,
    titleVi: 'Quên mật khẩu (Gửi OTP Email)',
    titleJa: 'パスワード忘れ（認証コード送信）',
    titleEn: 'Forgot Password (Send OTP)',
  ),
  scrCus004(
    code: 'SCR_CUS_004',
    isAuth: true,
    titleVi: 'Đặt lại mật khẩu (OTP & MK mới)',
    titleJa: 'パスワード再設定（OTP＆新PW）',
    titleEn: 'Reset Password (OTP & New PW)',
  ),
  scrCus005(
    code: 'SCR_CUS_005',
    isAuth: false,
    titleVi: 'Trang chủ: Tài xế, GPS & Monthly Off',
    titleJa: 'ホーム：本日の運転手・GPS・運休設定',
    titleEn: 'Home: Today Driver, Live GPS & Off',
  ),
  scrCus006(
    code: 'SCR_CUS_006',
    isAuth: false,
    titleVi: 'Đặt lịch xe (Chặn trùng giờ)',
    titleJa: '配車リクエスト送信（重複防止）',
    titleEn: 'Self Booking (No Overlap)',
  ),
  scrCus007(
    code: 'SCR_CUS_007',
    isAuth: false,
    titleVi: 'Lịch sử Chuyến & Km vượt định mức',
    titleJa: '乗車履歴・日次走行距離＆超過料金',
    titleEn: 'Trip History & Excess Km Log',
  ),
  scrCus008(
    code: 'SCR_CUS_008',
    isAuth: false,
    titleVi: 'Quản lý (R03) Duyệt ĐK & Xe chung',
    titleJa: '法人管理者：メンバー＆共有車両承認',
    titleEn: 'Manager Approvals (Members & Cars)',
  ),
  scrCus009(
    code: 'SCR_CUS_009',
    isAuth: false,
    titleVi: 'Chat 3 bên Tự động dịch (VI⇄JA⇄EN)',
    titleJa: '3者自動翻訳チャット（顧客・運転手・管理）',
    titleEn: '3-Party Auto-Translated Chat',
  ),
  scrCus010(
    code: 'SCR_CUS_010',
    isAuth: false,
    titleVi: 'Cài đặt Ngôn ngữ, Face ID & Bảo mật',
    titleJa: 'アカウント設定（3言語・Face ID・PW）',
    titleEn: 'Language & Security Settings',
  );

  const CustomerScreenId({
    required this.code,
    required this.isAuth,
    required this.titleVi,
    required this.titleJa,
    required this.titleEn,
  });

  final String code;
  final bool isAuth;
  final String titleVi;
  final String titleJa;
  final String titleEn;

  String title(AppLang lang) => bi(lang, titleVi, titleJa, titleEn);
}

enum NoriMsgType { success, warning, error, info }

class NoriSpecMessage {
  const NoriSpecMessage({
    required this.type,
    required this.vi,
    required this.ja,
    required this.en,
  });

  final NoriMsgType type;
  final String vi;
  final String ja;
  final String en;
}

class NoriMessages {
  NoriMessages._();

  static const Map<String, NoriSpecMessage> catalog = {
    'MSG-COM-E01': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Đã xảy ra lỗi kết nối mạng. Vui lòng thử lại sau.',
      ja: '通信エラーが発生しました。しばらくしてから再度お試しください。',
      en: 'Network connection error. Please try again later.',
    ),
    'MSG-COM-E02': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Vui lòng nhập [Tên trường].',
      ja: '[項目名]を入力してください。',
      en: 'Please enter [Field name].',
    ),
    'MSG-COM-E03': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Định dạng địa chỉ email không hợp lệ.',
      ja: 'メールアドレスの形式が正しくありません。',
      en: 'Invalid email address format.',
    ),
    'MSG-COM-E04': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Định dạng số điện thoại không hợp lệ (9–11 chữ số).',
      ja: '電話番号の形式が正しくありません（9〜11桁の数字）。',
      en: 'Invalid phone number format (9–11 digits).',
    ),
    'MSG-COM-S01': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã lưu thay đổi thành công.',
      ja: '変更内容を保存しました。',
      en: 'Changes saved successfully.',
    ),
    'MSG-COM-S02': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã chuyển đổi ngôn ngữ hiển thị và ngôn ngữ dịch Chat.',
      ja: '表示言語およびチャット翻訳言語を切り替えました。',
      en: 'Display and chat translation language updated.',
    ),
    'MSG-COM-I01': NoriSpecMessage(
      type: NoriMsgType.info,
      vi: 'Không có dữ liệu phù hợp.',
      ja: '該当するデータがありません。',
      en: 'No matching records found.',
    ),
    'MSG-AUTH-E02': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Số điện thoại / Email hoặc mật khẩu không đúng.',
      ja: '電話番号・メールアドレスまたはパスワードが正しくありません。',
      en: 'Incorrect phone number / email or password.',
    ),
    'MSG-AUTH-E03': NoriSpecMessage(
      type: NoriMsgType.warning,
      vi: 'Tài khoản đang chờ Quản lý phía khách hàng phê duyệt. Bạn sẽ dùng được sau khi được duyệt.',
      ja: 'このアカウントは顧客管理者の承認待ちです。承認後にご利用いただけます。',
      en: 'Account pending approval by your company administrator.',
    ),
    'MSG-AUTH-E04': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Mã xác thực Email không đúng hoặc đã hết hạn.',
      ja: 'メール認証コードが正しくないか、有効期限が切れています。',
      en: 'Email verification code is invalid or expired.',
    ),
    'MSG-AUTH-E05': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Mật khẩu phải từ 8–64 ký tự, không chứa khoảng trắng và gồm ít nhất 1 chữ cái và 1 chữ số.',
      ja: 'パスワードは半角英字と数字を含む8〜64文字（空白不可）で入力してください。',
      en: 'Password must be 8–64 characters with no spaces and include at least 1 letter and 1 number.',
    ),
    'MSG-AUTH-E06': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Mật khẩu xác nhận không khớp với mật khẩu mới.',
      ja: '確認用パスワードが新しいパスワードと一致しません。',
      en: 'Confirm password does not match the new password.',
    ),
    'MSG-AUTH-E99': NoriSpecMessage(
      type: NoriMsgType.warning,
      vi: 'Phiên đăng nhập đã hết hạn hoặc không hợp lệ. Vui lòng đăng nhập lại.',
      ja: 'セッションの有効期限が切れたか無効です。再度ログインしてください。',
      en: 'Your session has expired or is no longer valid. Please sign in again.',
    ),
    'MSG-AUTH-S01': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã gửi hướng dẫn và mã xác thực đặt lại mật khẩu về địa chỉ Email đã đăng ký.',
      ja: '登録メールアドレス宛にパスワード再設定・認証案内を送信しました。',
      en: 'Password reset instructions sent to your registered email.',
    ),
    'MSG-AUTH-S02': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã đăng nhập thành công bằng Face ID.',
      ja: 'Face ID（顔認証）でログインしました。',
      en: 'Signed in successfully with Face ID.',
    ),
    'MSG-AUTH-S03': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã gửi đăng ký tài khoản doanh nghiệp! Vui lòng kiểm tra Email xác nhận và chờ Quản lý công ty phê duyệt.',
      ja: '法人アカウント登録申請を送信しました。確認メールをご確認のうえ、管理者の承認をお待ちください。',
      en: 'Corporate account registration submitted! Please check your confirmation email and wait for manager approval.',
    ),
    'MSG-AUTH-S04': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đăng ký tài khoản thành công! Vui lòng kiểm tra Email xác nhận — bạn có thể đăng nhập và đặt xe ngay.',
      ja: '個人アカウント登録が完了しました！確認メールをご確認のうえ、今すぐログインして配車予約をご利用いただけます。',
      en: 'Account activated! Please check your confirmation email — you can sign in and book trips immediately.',
    ),
    'MSG-WEB-E04': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Số điện thoại này đã tồn tại trên tài khoản khác trong hệ thống. Vui lòng nhập số điện thoại khác.',
      ja: '入力された電話番号は既に別のアカウントで登録されています。別の電話番号を入力してください。',
      en: 'This phone number is already registered to another account. Please enter a different phone number.',
    ),
    'MSG-WEB-E06': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Địa chỉ Email này đã tồn tại trên tài khoản khác trong hệ thống. Vui lòng nhập Email khác.',
      ja: '入力されたメールアドレスは既に別のアカウントで登録されています。別のメールアドレスを入力してください。',
      en: 'This email address is already registered to another account. Please enter a different email address.',
    ),
    'MSG-CUS-E01': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Khung giờ này đã có lịch đặt trước nên không thể book. Vui lòng chọn giờ khác hoặc xe khác còn trống.',
      ja: '選択した時間帯は予約済みのため予約できません。別の時間帯または空車を選択してください。',
      en: 'This time slot is already booked. Please choose another time or available vehicle.',
    ),
    'MSG-CUS-E02': NoriSpecMessage(
      type: NoriMsgType.error,
      vi: 'Ngày đã chọn nằm ngoài thời hạn hiệu lực hoặc không thuộc ngày chạy đã đăng ký theo hợp đồng.',
      ja: '選択した日付は契約の有効期間外のため予約・配車できません。',
      en: 'Selected date is outside the active contract period or contract operating days.',
    ),
    'MSG-CUS-S01': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã gửi yêu cầu đặt xe thành công. Bộ phận Điều phối sẽ sắp xếp xe và tài xế phù hợp.',
      ja: '配車リクエストを送信しました。配車担当より車両・運転手を手配いたします。',
      en: 'Booking request submitted. Dispatch will assign a suitable vehicle and driver.',
    ),
    'MSG-CUS-S02': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã gửi yêu cầu đặt xe chung phòng ban. Lịch sẽ chốt sau khi Quản lý khách hàng phê duyệt.',
      ja: '共有車両の利用予約申請を送信しました。顧客管理者の承認後に確定します。',
      en: 'Shared vehicle request sent for manager approval.',
    ),
    'MSG-CUS-S03': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã gửi yêu cầu nhắc Bộ phận Điều phối sắp xếp tài xế / xe thay thế (BU) cho lịch hôm nay.',
      ja: '配車デスクへ本日の代替車両・運転手の手配リマインドを送信しました。',
      en: 'Reminder sent to Dispatch to arrange a substitute vehicle and driver for today.',
    ),
    'MSG-CUS-S04': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã cập nhật trạng thái phê duyệt tài khoản nhân viên phòng ban.',
      ja: '部署メンバーの登録申請ステータスを更新しました。',
      en: 'Department member account approval status updated.',
    ),
    'MSG-CUS-S05': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã lưu lịch không dùng xe (Monthly Off) cho các ngày đã chọn. Hệ thống tự động cập nhật vào Quỹ xe rảnh trên Web Điều phối.',
      ja: '指定した日程の車両不使用（Monthly Off）を登録しました。配車側の空きプールへ自動反映されます。',
      en: 'Monthly Off schedule saved for the selected dates. Vehicles are synced to the Dispatch Pool.',
    ),
    'MSG-CUS-S06': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã cập nhật trạng thái phê duyệt lịch đặt xe chung.',
      ja: '共有車両の利用予約ステータスを更新しました。',
      en: 'Shared vehicle booking approval status updated.',
    ),
    'MSG-CHT-S01': NoriSpecMessage(
      type: NoriMsgType.info,
      vi: 'Đã gửi tin nhắn kèm bản dịch tự động theo ngôn ngữ cài đặt của người nhận.',
      ja: '相手の言語設定に合わせてメッセージを自動翻訳して送信しました。',
      en: 'Message sent and auto-translated to the recipient language.',
    ),
  };

  static String text(
    AppLang lang,
    String id, {
    List<String>? fieldTri,
  }) {
    final spec = catalog[id];
    if (spec == null) return id;
    var txt = bi(lang, spec.vi, spec.ja, spec.en);
    if (id == 'MSG-COM-E02') {
      final fieldLabel = (fieldTri != null && fieldTri.length >= 3)
          ? bi(lang, fieldTri[0], fieldTri[1], fieldTri[2])
          : bi(lang, 'thông tin bắt buộc', '必須項目', 'required fields');
      txt = txt
          .replaceAll('[Tên trường]', fieldLabel)
          .replaceAll('[項目名]', fieldLabel)
          .replaceAll('[Field name]', fieldLabel);
    }
    return txt;
  }
}

class TranslatedPayload {
  const TranslatedPayload({
    required this.origLang,
    required this.vi,
    required this.ja,
    required this.en,
  });

  final String origLang;
  final String vi;
  final String ja;
  final String en;
}

/// Smart 3-Way Chat Translator (`VI ⇄ JA ⇄ EN`) ported 1:1 from `NR.translateMessage`.
class NoriTranslator {
  NoriTranslator._();

  static const List<List<String>> dictPairs = [
    [
      'Tôi đã đến điểm đón trước sảnh ạ.',
      '正面ロビーの迎車場所に到着しました。',
      'I have arrived at the main lobby pickup point.',
    ],
    [
      'Đường đang kẹt xe nhẹ, em đến trễ khoảng 5 phút ạ.',
      '少し渋滞しているため、到着が5分ほど遅れます。',
      'There is light traffic, so I will be about 5 minutes late.',
    ],
    [
      'Anh/chị vui lòng đợi ở cổng chính giúp em nhé.',
      '正門の前でお待ちいただけますでしょうか。',
      'Could you please wait in front of the main gate?',
    ],
    [
      'Cảm ơn anh/chị, chúc một ngày làm việc tốt lành!',
      'ありがとうございます。本日もよろしくお願いいたします！',
      'Thank you, have a great day!',
    ],
    [
      'Tôi đang xuống sảnh ngay bây giờ.',
      '今からロビーへ降ります。',
      'I am coming down to the lobby right now.',
    ],
    [
      'Hôm nay nhờ anh đi đường cao tốc nhé.',
      '本日は高速道路ルートでお願いします。',
      'Please take the expressway route today.',
    ],
    [
      'Khoảng 10 phút nữa tôi xong việc, nhờ anh chuẩn bị xe nhé.',
      'あと10分ほどで終わりますので、お車の準備をお願いします。',
      'I will be done in about 10 minutes, please have the car ready.',
    ],
    [
      'Cảm ơn tài xế nhiều nhé!',
      '運転手さん、ありがとうございます！',
      'Thank you very much, driver!',
    ],
    [
      'Admin đã tiếp nhận yêu cầu và đang xử lý ngay ạ.',
      '管理者にて承りました。直ちに対応いたします。',
      'Admin has received your request and is handling it right away.',
    ],
    [
      'Admin đã cập nhật lịch trình & xe thay thế trên hệ thống.',
      '管理者よりスケジュール・代替車両をシステムへ更新いたしました。',
      'Admin has updated the schedule and substitute vehicle on the system.',
    ],
    [
      'Nhờ Admin hỗ trợ điều chỉnh lịch chạy giúp tôi nhé.',
      '管理者様、配車スケジュールの調整をお願いできますでしょうか。',
      'Hi Admin, could you help adjust my trip schedule?',
    ],
    [
      'Admin ơi, nhờ hỗ trợ xác nhận thông tin chuyến tiếp theo giúp em ạ.',
      '管理者様、次の便の詳細確認をお願いできますでしょうか。',
      'Hi Admin, please help confirm the details for my next trip.',
    ],
    [
      'Nhờ Admin báo tài xế đón sớm hơn 10 phút giúp tôi.',
      'お迎え時間を10分早めていただけますでしょうか。',
      'Could you ask the driver to pick me up 10 minutes earlier?',
    ],
    [
      'Cuộc họp kéo dài thêm khoảng 15 phút, nhờ tài xế chờ giúp tôi tại sảnh nhé.',
      '会議が15分ほど長引いております。運転手さんはロビーでお待ちください。',
      'My meeting is running 15 minutes late, please ask the driver to wait at the lobby.',
    ],
    [
      'Vâng, khoảng 5 phút nữa tôi xuống tới sảnh.',
      'はい、あと5分ほどでロビーに降ります。',
      'Okay, I will come down to the lobby in about 5 minutes.',
    ],
    [
      'Vui lòng đón tôi tại cổng chính tòa nhà.',
      'ビルの正面玄関までお迎えをお願いします。',
      "Please pick me up at the building's main entrance.",
    ],
    [
      'Tôi có thêm 1 kiện hành lý lớn, nhờ tài xế hỗ trợ cốp xe.',
      '大型スーツケースが1つあります。トランクをお願いします。',
      'I have 1 large suitcase, please help with the trunk.',
    ],
    [
      'Cảm ơn tài xế rất nhiều!',
      '運転手さん、どうもありがとうございます！',
      'Thank you very much, driver!',
    ],
    [
      'Cảm ơn Admin đã hỗ trợ nhanh nhé!',
      '迅速なご対応ありがとうございます！',
      'Thank you for the quick support, Admin!',
    ],
    [
      'Anh đang đỗ xe ở sảnh nào / cột số mấy vậy ạ?',
      '現在どのロビー・何番柱に停車されていますか？',
      'Which lobby or pillar number are you currently parked at?',
    ],
    [
      'Hôm nay vui lòng đổi điểm đón sang sảnh phụ giúp tôi nhé.',
      '本日はサブエントランス（副玄関）へ迎車場所の変更をお願いします。',
      "Please change today's pickup point to the side entrance.",
    ],
    [
      'Anh hiện đang đi tới đoạn nào rồi ạ?',
      '現在どのあたりを走行中でしょうか？',
      'Where are you currently along the route?',
    ],
    [
      'Nhờ anh gửi vị trí GPS hiện tại của xe giúp tôi nhé.',
      '車両の現在地GPSを共有していただけますでしょうか。',
      "Could you please share the vehicle's current GPS location?",
    ],
    [
      'Tôi đang đứng chờ ngay trước cửa sảnh, tôi gửi vị trí GPS nhé.',
      'ロビー入口の前で待っています。GPS現在地を送信します。',
      'I am waiting right outside the lobby entrance; sharing my GPS location.',
    ],
    [
      'Tôi chưa nhìn thấy xe, nhờ anh bật đèn cảnh báo giúp tôi nhé.',
      '車が見当たらないため、ハザードランプを点灯していただけますか？',
      'I cannot spot the car yet; could you turn on your hazard lights?',
    ],
    [
      'Hôm nay vui lòng trả tôi tại cổng chính khu công nghiệp / văn phòng nhé.',
      '本日は工業団地・オフィスの正門で降車をお願いします。',
      'Please drop me off at the main gate of the industrial park / office today.',
    ],
    [
      'Trên đường về nhờ anh ghé qua điểm này khoảng 5 phút giúp tôi nhé.',
      '帰路の途中で5分ほど立ち寄りをお願いできますでしょうか。',
      'Could we make a quick 5-minute stop along the way back?',
    ],
    [
      'Tôi muốn đổi điểm trả khách hôm nay, nhờ Điều phối & tài xế hỗ trợ nhé.',
      '本日の降車場所を変更したいのですが、ご対応いただけますでしょうか。',
      "I would like to change today's drop-off location; please assist.",
    ],
    [
      'Khoảng mấy phút nữa xe tới điểm đón vậy anh?',
      'あと何分ほどで迎車場所に到着されますか？',
      'About how many minutes until the car reaches the pickup point?',
    ],
    [
      'Theo lộ trình hiện tại khoảng mấy giờ chúng ta tới nơi vậy anh?',
      '現在のルートだと何時ごろ目的地に到着予定でしょうか？',
      'With the current route, around what time will we arrive at the destination?',
    ],
    [
      'Tên bạn là gì?',
      'お名前は何ですか？',
      'What is your name?',
    ],
    [
      'Đây là cái gì?',
      'これは何ですか？',
      'What is this?',
    ],
    [
      'Bạn đang ở đâu?',
      '今どこにいますか？',
      'Where are you?',
    ],
    [
      'Xin chào!',
      'こんにちは！',
      'Hello!',
    ],
    [
      'Chào buổi sáng!',
      'おはようございます！',
      'Good morning!',
    ],
    [
      'Cảm ơn bạn!',
      'ありがとうございます！',
      'Thank you!',
    ],
    [
      'Vâng, tôi đã hiểu.',
      'はい、承知いたしました。',
      'Yes, understood.',
    ],
    [
      'Vui lòng đợi một chút nhé.',
      '少々お待ちください。',
      'Please wait a moment.',
    ],
    [
      'Tôi đã tới nơi rồi.',
      '到着しました。',
      'I have arrived.',
    ],
  ];

  static final RegExp _jaRegex =
      RegExp(r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]');
  static final RegExp _viRegex = RegExp(
    r'[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]',
    caseSensitive: false,
  );

  static bool isJapanese(String txt) => _jaRegex.hasMatch(txt);
  static bool isVietnamese(String txt) => _viRegex.hasMatch(txt);

  static final RegExp _hasLetterRegex = RegExp(
    r'[A-Za-zÀ-ỹ\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]',
  );

  static const Set<String> _enMarkers = <String>{
    'what', 'where', 'when', 'who', 'why', 'how', 'which', 'please', 'thank',
    'thanks', 'hello', 'hi', 'hey', 'sorry', 'excuse', 'your', 'my', 'you',
    'we', 'they', 'this', 'that', 'here', 'there', 'are', 'is', 'am', 'was',
    'were', 'have', 'has', 'can', 'could', 'would', 'will', 'driver', 'car',
    'vehicle', 'lobby', 'gate', 'pickup', 'drop', 'late', 'wait', 'waiting',
    'arrive', 'arrived', 'coming', 'going', 'ready', 'minute', 'minutes',
    'name', 'time', 'location', 'route', 'good', 'morning', 'yes', 'need',
  };

  static const Set<String> _viAsciiMarkers = <String>{
    'anh', 'chi', 'em', 'toi', 'minh', 'vang', 'da', 'nhe', 'nha', 'chua',
    'roi', 'khong', 'duoc', 'cam', 'xin', 'chao', 'sanh', 'cong', 'xe', 'don',
    'tra', 'phut', 'gio', 'dang', 'o', 'dau', 'may', 'xuong', 'len', 'nho',
  };

  static bool isPlaceholderTranslation(String txt) {
    final t = txt.trim();
    if (t.isEmpty) return false;
    if (t.startsWith('[Dịch tự động ') ||
        t.startsWith('【自動翻訳') ||
        t.startsWith('[Auto ')) {
      return true;
    }
    return RegExp(r'^\[[A-Z]{2}→[A-Z]{2}\]\s').hasMatch(t);
  }

  static String stripPlaceholderPrefix(String txt) {
    final t = txt.trim();
    if (t.isEmpty) return '';
    if (t.startsWith('【自動翻訳')) {
      final idx = t.indexOf('】');
      if (idx >= 0) return t.substring(idx + 1).trim();
    }
    if (isPlaceholderTranslation(t)) {
      final idx = t.indexOf(']');
      if (idx >= 0) return t.substring(idx + 1).trim();
    }
    return t;
  }

  static String detectSourceLang(String text, {String? fallbackLang}) {
    final clean = stripPlaceholderPrefix(text);
    final def =
        (fallbackLang == 'ja' || fallbackLang == 'en' || fallbackLang == 'vi')
            ? fallbackLang!
            : 'vi';
    if (clean.isEmpty) return def;
    if (isJapanese(clean)) return 'ja';
    if (isVietnamese(clean)) return 'vi';

    final tokens = clean
        .toLowerCase()
        .split(RegExp(r'[^a-z]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (tokens.isEmpty) return def;

    var enHits = 0;
    var viHits = 0;
    for (final w in tokens) {
      if (_enMarkers.contains(w)) enHits++;
      if (_viAsciiMarkers.contains(w)) viHits++;
    }
    if (enHits > viHits && enHits >= 1) return 'en';
    if (viHits > enHits && viHits >= 1) return 'vi';
    return def;
  }

  static String _normPhraseKey(String s) {
    return s
        .trim()
        .replaceAll(RegExp(r'[.!?。！？\s]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .toLowerCase();
  }

  static final Map<String, TranslatedPayload> _remoteCache =
      <String, TranslatedPayload>{};

  static TranslatedPayload translateMessage(
    String rawText, {
    String? fallbackLang,
  }) {
    final clean = stripPlaceholderPrefix(rawText);
    final oLang = detectSourceLang(clean, fallbackLang: fallbackLang);
    if (clean.isEmpty || !_hasLetterRegex.hasMatch(clean)) {
      return TranslatedPayload(
        origLang: oLang,
        vi: clean,
        ja: clean,
        en: clean,
      );
    }

    final normClean = _normPhraseKey(clean);
    for (final pair in dictPairs) {
      final vi = pair[0];
      final ja = pair[1];
      final en = pair[2];
      if (normClean == _normPhraseKey(vi)) {
        return TranslatedPayload(origLang: 'vi', vi: vi, ja: ja, en: en);
      }
      if (clean == ja || normClean == _normPhraseKey(ja)) {
        return TranslatedPayload(origLang: 'ja', vi: vi, ja: ja, en: en);
      }
      if (normClean == _normPhraseKey(en)) {
        return TranslatedPayload(origLang: 'en', vi: vi, ja: ja, en: en);
      }
    }

    final gpsIdx = clean.indexOf('https://maps.google.com/?q=');
    final gmapIdx =
        gpsIdx >= 0 ? gpsIdx : clean.indexOf('https://www.google.com/maps');
    if (gmapIdx >= 0) {
      final after = clean.substring(gmapIdx);
      final wsMatch = RegExp(r'\s').firstMatch(after);
      final gpsUrl =
          wsMatch != null ? after.substring(0, wsMatch.start) : after;
      final note = wsMatch != null ? after.substring(wsMatch.start).trim() : '';
      final suffix = note.isEmpty ? '' : ' $note';
      return TranslatedPayload(
        origLang: oLang,
        vi: oLang == 'vi' ? clean : '📍 Vị trí GPS chia sẻ: $gpsUrl$suffix',
        ja: oLang == 'ja' ? clean : '📍 共有されたGPS現在地: $gpsUrl$suffix',
        en: oLang == 'en' ? clean : '📍 Shared GPS Location: $gpsUrl$suffix',
      );
    }

    final cached = _remoteCache['$oLang:$clean'];
    if (cached != null) return cached;

    if (oLang == 'ja') {
      final vi = clean
          .replaceAll('おはようございます', 'Chào buổi sáng ')
          .replaceAll('こんにちは', 'Xin chào ')
          .replaceAll('ありがとうございます', 'Cảm ơn ')
          .replaceAll('ロビー', ' sảnh ')
          .replaceAll('到着', ' đến nơi ')
          .replaceAll('遅れます', ' sẽ đến trễ ')
          .replaceAll('お願いします', ' nhờ hỗ trợ nhé')
          .trim();
      return TranslatedPayload(origLang: 'ja', vi: vi, ja: clean, en: clean);
    }

    return TranslatedPayload(
      origLang: oLang,
      vi: clean,
      ja: clean,
      en: clean,
    );
  }

  static Future<TranslatedPayload?> translateMessageRemote(
    String rawText, {
    String? fallbackLang,
  }) async {
    final clean = stripPlaceholderPrefix(rawText);
    final oLang = detectSourceLang(clean, fallbackLang: fallbackLang);
    if (clean.isEmpty || !_hasLetterRegex.hasMatch(clean) || isFlutterTestEnv) {
      return null;
    }

    final cacheKey = '$oLang:$clean';
    final cached = _remoteCache[cacheKey];
    if (cached != null) return cached;

    // 1. Primary: NORI Serverless Neural Translation Proxy (CORS-enabled for Web + Mobile)
    try {
      final uri = Uri.parse(
        'https://nori-web-admin.vercel.app/api/translate?text=${Uri.encodeQueryComponent(clean)}&from=${Uri.encodeQueryComponent(oLang)}&all=1',
      );
      final res = await transportHttpRequest(
        method: 'GET',
        uri: uri,
        headers: const <String, String>{'Accept': 'application/json'},
        timeout: const Duration(seconds: 4),
      );
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          final tr = decoded['translations'];
          if (tr is Map) {
            final detLang = (decoded['orig_lang'] ?? oLang).toString();
            final payload = TranslatedPayload(
              origLang: detLang,
              vi: stripPlaceholderPrefix((tr['vi'] ?? clean).toString()),
              ja: stripPlaceholderPrefix((tr['ja'] ?? clean).toString()),
              en: stripPlaceholderPrefix((tr['en'] ?? clean).toString()),
            );
            if (_remoteCache.length > 500) _remoteCache.clear();
            _remoteCache[cacheKey] = payload;
            return payload;
          }
        }
      }
    } catch (_) {
      // fall through to secondary CORS endpoint
    }

    // 2. Secondary fallback: MyMemory Neural MT
    Future<String> fetchMm(String target) async {
      if (target == oLang) return clean;
      try {
        final uri = Uri.parse(
          'https://api.mymemory.translated.net/get?q=${Uri.encodeQueryComponent(clean)}&langpair=${Uri.encodeQueryComponent('$oLang|$target')}',
        );
        final res = await transportHttpRequest(
          method: 'GET',
          uri: uri,
          headers: const <String, String>{'Accept': 'application/json'},
          timeout: const Duration(seconds: 4),
        );
        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map && decoded['responseData'] is Map) {
            final out =
                (decoded['responseData']['translatedText'] ?? '').toString().trim();
            if (out.isNotEmpty && !out.startsWith('MYMEMORY WARNING')) {
              return stripPlaceholderPrefix(out);
            }
          }
        }
      } catch (_) {}
      return clean;
    }

    final results = await Future.wait(<Future<String>>[
      fetchMm('vi'),
      fetchMm('ja'),
      fetchMm('en'),
    ]);
    final payload = TranslatedPayload(
      origLang: oLang,
      vi: results[0],
      ja: results[1],
      en: results[2],
    );
    if (payload.vi != clean || payload.ja != clean || payload.en != clean) {
      if (_remoteCache.length > 500) _remoteCache.clear();
      _remoteCache[cacheKey] = payload;
      return payload;
    }
    return null;
  }
}
