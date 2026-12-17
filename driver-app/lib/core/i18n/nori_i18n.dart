/// Trilingual i18n engine (VI / JA / EN), system messages (`MSG-*`),
/// screen catalog, and smart 3-way chat translator for NORI Driver App.
library;

import 'dart:convert';

import '../../services/nori_transport.dart';

enum AppLang {
  vi('vi', '🇻🇳', 'Tiếng Việt', 'VI'),
  ja('ja', '🇯🇵', '日本語', 'JA'),
  en('en', '🇬🇧', 'English', 'EN');

  const AppLang(this.code, this.flag, this.label, this.shortLabel);

  final String code;
  final String flag;
  final String label;
  final String shortLabel;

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

enum NoriMsgType { info, success, warning, error }

class NoriSystemMessage {
  const NoriSystemMessage({
    required this.id,
    required this.type,
    required this.vi,
    required this.ja,
    required this.en,
  });

  final String id;
  final NoriMsgType type;
  final String vi;
  final String ja;
  final String en;

  String text(AppLang lang, {String? fieldName}) {
    var raw = switch (lang) {
      AppLang.vi => vi,
      AppLang.ja => ja,
      AppLang.en => en,
    };
    if (fieldName != null && fieldName.isNotEmpty) {
      raw = raw
          .replaceAll('[Tên trường]', fieldName)
          .replaceAll('[項目名]', fieldName)
          .replaceAll('[Field name]', fieldName);
    }
    return raw;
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

class DriverScreenMeta {
  const DriverScreenMeta({
    required this.id,
    required this.shortNum,
    required this.titleVi,
    required this.titleJa,
    required this.titleEn,
    required this.subtitleVi,
    required this.subtitleJa,
    required this.subtitleEn,
    required this.isAuth,
  });

  final String id;
  final String shortNum;
  final String titleVi;
  final String titleJa;
  final String titleEn;
  final String subtitleVi;
  final String subtitleJa;
  final String subtitleEn;
  final bool isAuth;

  String title(AppLang lang) => switch (lang) {
        AppLang.vi => titleVi,
        AppLang.ja => titleJa,
        AppLang.en => titleEn,
      };

  String subtitle(AppLang lang) => switch (lang) {
        AppLang.vi => subtitleVi,
        AppLang.ja => subtitleJa,
        AppLang.en => subtitleEn,
      };
}

class NoriI18n {
  NoriI18n._();

  static const String seedTodayIso = '2026-12-07';

  static String get todayIso {
    if (isFlutterTestEnv) return seedTodayIso;
    final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
    final y = vn.year.toString().padLeft(4, '0');
    final m = vn.month.toString().padLeft(2, '0');
    final d = vn.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String tr(AppLang lang, String vi, String ja, [String? en]) {
    return switch (lang) {
      AppLang.vi => vi,
      AppLang.ja => ja,
      AppLang.en => en ?? vi,
    };
  }

  /// Format integer VND amount matching `NR.vnd(n)` -> `2.500.000 ₫` or `2,500,000 ₫`.
  static String formatVnd(num amount, {AppLang lang = AppLang.vi}) {
    final rounded = amount.round();
    final isNeg = rounded < 0;
    final digits = rounded.abs().toString();
    final buf = StringBuffer();
    final sep = lang == AppLang.vi ? '.' : ',';
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) {
        buf.write(sep);
      }
      buf.write(digits[i]);
    }
    return '${isNeg ? '-' : ''}$buf ₫';
  }

  static const List<DriverScreenMeta> driverScreens = [
    DriverScreenMeta(
      id: 'SCR_DRV_001',
      shortNum: '001',
      titleVi: 'Đăng nhập App Tài xế',
      titleJa: '運転手アプリログイン',
      titleEn: 'Driver App Login',
      subtitleVi: 'Face ID · Số điện thoại / Email',
      subtitleJa: 'Face ID・電話番号・メール',
      subtitleEn: 'Face ID · Phone / Email',
      isAuth: true,
    ),
    DriverScreenMeta(
      id: 'SCR_DRV_002',
      shortNum: '002',
      titleVi: 'Quên mật khẩu (Bước 1)',
      titleJa: 'パスワード忘れ（認証送信）',
      titleEn: 'Forgot Password (Step 1)',
      subtitleVi: 'Gửi mã OTP 6 số qua Email',
      subtitleJa: '登録メールへ6桁OTP送信',
      subtitleEn: 'Send 6-digit Email OTP',
      isAuth: true,
    ),
    DriverScreenMeta(
      id: 'SCR_DRV_003',
      shortNum: '003',
      titleVi: 'Đặt lại mật khẩu (Bước 2)',
      titleJa: '新パスワード設定（OTP認証）',
      titleEn: 'Reset Password (Step 2)',
      subtitleVi: 'Xác thực OTP & Mật khẩu mới',
      subtitleJa: 'OTP確認・新しいパスワード',
      subtitleEn: 'Verify OTP & New Password',
      isAuth: true,
    ),
    DriverScreenMeta(
      id: 'SCR_DRV_004',
      shortNum: '004',
      titleVi: 'Lịch chạy & Ghi chú Khách',
      titleJa: '運転手ホーム（予定・顧客メモ）',
      titleEn: 'Driver Home: Trips & Notes',
      subtitleVi: 'Nối chuyến (+) · Bản đồ GPS · 3 bước',
      subtitleJa: '複数便(+)・GPSマップ・3段階確認',
      subtitleEn: 'Multi-leg (+) · GPS Maps · 3-Step',
      isAuth: false,
    ),
    DriverScreenMeta(
      id: 'SCR_DRV_005',
      shortNum: '005',
      titleVi: 'Chuyến & Đo Km GPS / ODO',
      titleJa: '本日のGPS走行距離・ODO記録',
      titleEn: 'Daily GPS Mileage & ODO',
      subtitleVi: 'Tự động cộng dồn Km & chốt ODO ngày',
      subtitleJa: 'GPS自動合算・超過km・ODO確認',
      subtitleEn: 'Auto GPS total, excess Km & daily ODO',
      isAuth: false,
    ),
    DriverScreenMeta(
      id: 'SCR_DRV_006',
      shortNum: '006',
      titleVi: 'Chat 3 bên Tự động dịch',
      titleJa: '3者自動翻訳チャット',
      titleEn: '3-Party Auto-Translated Chat',
      subtitleVi: 'Khách hàng ⇄ Tài xế ⇄ Điều phối (VI/JA/EN)',
      subtitleJa: '顧客 ⇄ 運転手 ⇄ 配車デスク',
      subtitleEn: 'Customer ⇄ Driver ⇄ Admin Dispatch',
      isAuth: false,
    ),
    DriverScreenMeta(
      id: 'SCR_DRV_007',
      shortNum: '007',
      titleVi: 'Cài đặt Ngôn ngữ & Bảo mật',
      titleJa: 'アカウント・言語・セキュリティ設定',
      titleEn: 'Driver Language & Security Settings',
      subtitleVi: '3 ngôn ngữ · Face ID · Đổi mật khẩu OTP',
      subtitleJa: '3言語切替・Face ID・パスワード変更',
      subtitleEn: '3 Languages · Face ID · OTP Password',
      isAuth: false,
    ),
  ];

  static DriverScreenMeta screenMeta(String screenId) {
    return driverScreens.firstWhere(
      (s) => s.id == screenId,
      orElse: () => driverScreens.first,
    );
  }

  static const Map<String, NoriSystemMessage> messages = {
    'MSG-COM-E01': NoriSystemMessage(
      id: 'MSG-COM-E01',
      type: NoriMsgType.error,
      vi: 'Đã xảy ra lỗi kết nối mạng. Vui lòng thử lại sau.',
      ja: '通信エラーが発生しました。しばらくしてから再度お試しください。',
      en: 'Network connection error. Please try again later.',
    ),
    'MSG-COM-E02': NoriSystemMessage(
      id: 'MSG-COM-E02',
      type: NoriMsgType.error,
      vi: 'Vui lòng nhập [Tên trường].',
      ja: '[項目名]を入力してください。',
      en: 'Please enter [Field name].',
    ),
    'MSG-COM-E03': NoriSystemMessage(
      id: 'MSG-COM-E03',
      type: NoriMsgType.error,
      vi: 'Định dạng địa chỉ email không hợp lệ.',
      ja: 'メールアドレスの形式が正しくありません。',
      en: 'Invalid email address format.',
    ),
    'MSG-COM-E04': NoriSystemMessage(
      id: 'MSG-COM-E04',
      type: NoriMsgType.error,
      vi: 'Định dạng số điện thoại không hợp lệ (9–11 chữ số).',
      ja: '電話番号の形式が正しくありません（9〜11桁の数字）。',
      en: 'Invalid phone number format (9–11 digits).',
    ),
    'MSG-COM-S01': NoriSystemMessage(
      id: 'MSG-COM-S01',
      type: NoriMsgType.success,
      vi: 'Đã lưu thay đổi thành công.',
      ja: '変更内容を保存しました。',
      en: 'Changes saved successfully.',
    ),
    'MSG-COM-S02': NoriSystemMessage(
      id: 'MSG-COM-S02',
      type: NoriMsgType.success,
      vi: 'Đã chuyển đổi ngôn ngữ hiển thị và ngôn ngữ dịch Chat.',
      ja: '表示言語およびチャット翻訳言語を切り替えました。',
      en: 'Display and chat translation language updated.',
    ),
    'MSG-AUTH-E02': NoriSystemMessage(
      id: 'MSG-AUTH-E02',
      type: NoriMsgType.error,
      vi: 'Số điện thoại / Email hoặc mật khẩu không đúng.',
      ja: '電話番号・メールアドレスまたはパスワードが正しくありません。',
      en: 'Incorrect phone number / email or password.',
    ),
    'MSG-AUTH-E04': NoriSystemMessage(
      id: 'MSG-AUTH-E04',
      type: NoriMsgType.error,
      vi: 'Mã xác thực Email không đúng hoặc đã hết hạn.',
      ja: 'メール認証コードが正しくないか、有効期限が切れています。',
      en: 'Email verification code is invalid or expired.',
    ),
    'MSG-AUTH-E05': NoriSystemMessage(
      id: 'MSG-AUTH-E05',
      type: NoriMsgType.error,
      vi: 'Mật khẩu phải từ 8–64 ký tự, không chứa khoảng trắng và gồm ít nhất 1 chữ cái và 1 chữ số.',
      ja: 'パスワードは半角英字と数字を含む8〜64文字（空白不可）で入力してください。',
      en: 'Password must be 8–64 characters with no spaces and include at least 1 letter and 1 number.',
    ),
    'MSG-AUTH-E06': NoriSystemMessage(
      id: 'MSG-AUTH-E06',
      type: NoriMsgType.error,
      vi: 'Mật khẩu xác nhận không khớp với mật khẩu mới.',
      ja: '確認用パスワードが新しいパスワードと一致しません。',
      en: 'Confirm password does not match the new password.',
    ),
    'MSG-AUTH-E99': NoriSystemMessage(
      id: 'MSG-AUTH-E99',
      type: NoriMsgType.warning,
      vi: 'Phiên đăng nhập đã hết hạn hoặc không hợp lệ. Vui lòng đăng nhập lại.',
      ja: 'セッションの有効期限が切れたか無効です。再度ログインしてください。',
      en: 'Your session has expired or is no longer valid. Please sign in again.',
    ),
    'MSG-AUTH-S01': NoriSystemMessage(
      id: 'MSG-AUTH-S01',
      type: NoriMsgType.success,
      vi: 'Đã gửi hướng dẫn và mã xác thực đặt lại mật khẩu về địa chỉ Email đã đăng ký.',
      ja: '登録メールアドレス宛にパスワード再設定・認証案内を送信しました。',
      en: 'Password reset instructions sent to your registered email.',
    ),
    'MSG-AUTH-S02': NoriSystemMessage(
      id: 'MSG-AUTH-S02',
      type: NoriMsgType.success,
      vi: 'Đã đăng nhập thành công bằng Face ID.',
      ja: 'Face ID（顔認証）でログインしました。',
      en: 'Signed in successfully with Face ID.',
    ),
    'MSG-DRV-E01': NoriSystemMessage(
      id: 'MSG-DRV-E01',
      type: NoriMsgType.error,
      vi: 'Số ODO kết thúc phải lớn hơn hoặc bằng số ODO bắt đầu.',
      ja: '終了メーター値は開始メーター値以上の数値を入力してください。',
      en: 'End odometer must be greater than or equal to start odometer.',
    ),
    'MSG-DRV-W01': NoriSystemMessage(
      id: 'MSG-DRV-W01',
      type: NoriMsgType.warning,
      vi: 'Quãng đường đi hôm nay đã vượt định mức hợp đồng. Hệ thống tự động tính phí vượt km.',
      ja: '本日の走行距離が契約上限を超過しました。超過料金が自動計算されます。',
      en: 'Today mileage exceeded the contract limit. Overage fee calculated automatically.',
    ),
    'MSG-DRV-S01': NoriSystemMessage(
      id: 'MSG-DRV-S01',
      type: NoriMsgType.success,
      vi: 'Đã cập nhật trạng thái chuyến đi và ghi nhận quãng đường hôm nay.',
      ja: '運行ステータスと本日の走行距離を記録しました。',
      en: 'Trip status and today mileage recorded.',
    ),
    'MSG-CHT-S01': NoriSystemMessage(
      id: 'MSG-CHT-S01',
      type: NoriMsgType.info,
      vi: 'Đã gửi tin nhắn kèm bản dịch tự động theo ngôn ngữ cài đặt của người nhận.',
      ja: '相手の言語設定に合わせてメッセージを自動翻訳して送信しました。',
      en: 'Message sent and auto-translated to the recipient language.',
    ),
  };

  static String msg(
    String msgId,
    AppLang lang, {
    String? fieldVi,
    String? fieldJa,
    String? fieldEn,
  }) {
    final spec = messages[msgId];
    if (spec == null) return msgId;
    String? fieldName;
    if (fieldVi != null) {
      fieldName = tr(lang, fieldVi, fieldJa ?? fieldVi, fieldEn ?? fieldVi);
    }
    return spec.text(lang, fieldName: fieldName);
  }

  /// Password Level-1 rule checker matching `NR.isValidPassword(pw)`.
  static bool isValidPassword(String pw) {
    if (pw.length < 8 || pw.length > 64) return false;
    if (RegExp(r'\s').hasMatch(pw)) return false;
    if (!RegExp(r'[A-Za-z]').hasMatch(pw)) return false;
    if (!RegExp(r'\d').hasMatch(pw)) return false;
    return true;
  }

  // ---------------- Smart 3-Way Translator (VI ⇄ JA ⇄ EN) ----------------
  static const List<List<String>> _dictPairs = [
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
      'Em đã thu đủ tiền mặt của khách và đang về bãi ạ.',
      '現金回収を完了し、車庫へ戻っております。',
      'Cash collected and heading back to the depot.',
    ],
    [
      'Xe đã đỗ tại sảnh B, cột số 3.',
      '車はBロビーの3番柱に停車しています。',
      'The car is parked at Lobby B, Pillar 3.',
    ],
    [
      'Đã rõ, tôi đang đỗ chờ ở bãi đón Quốc tế T2.',
      '了解しました。国際線T2ターミナルの待機エリアでお待ちしています。',
      'Understood, I am waiting at the T2 International pickup zone.',
    ],
    [
      'Quý khách vui lòng kiểm tra lại hành lý cá nhân trước khi xuống xe nhé.',
      'お降りの際はお忘れ物がないかご確認ください。',
      'Please check your personal belongings before exiting the vehicle.',
    ],
    [
      'Anh/chị hiện đang đứng ở sảnh nào để em đánh xe qua đón ạ?',
      'お迎えに伺いますので、現在どちらのロビーにいらっしゃいますか？',
      'Which lobby are you currently at so I can pull the car over?',
    ],
    [
      'Dạ em đã sẵn sàng tại điểm hẹn, khi nào xong việc anh/chị cứ xuống nhé.',
      '待機場所に到着しております。ご用件が済みましたらいつでもお越しください。',
      'I am ready at the meeting point; please come down whenever you finish.',
    ],
    [
      'Dạ vâng, em vẫn đang đỗ xe chờ anh/chị tại sảnh ạ.',
      'かしこまりました。引き続きロビー前にて待機しております。',
      'Understood, I am still parked and waiting for you at the lobby.',
    ],
    [
      'Khoảng mấy giờ anh/chị xuống sảnh để em bật điều hòa xe trước ạ?',
      '事前にエアコンを入れておきますので、何時ごろ降りられますでしょうか？',
      'Around what time will you come down so I can pre-cool the car?',
    ],
    [
      'Em đang di chuyển trên đường tới điểm đón, em gửi vị trí GPS nhé.',
      '現在迎車場所へ向かっております。GPS現在地を共有します。',
      'I am on my way to the pickup point; sharing my live GPS location.',
    ],
    [
      'Xe em đang bật đèn cảnh báo ngay trước cửa sảnh chính ạ.',
      '正面ロビー入口のすぐ前でハザードランプを点灯して停車しています。',
      'My car is parked right outside the main lobby with hazard lights on.',
    ],
    [
      'Nhờ anh/chị chia sẻ vị trí GPS hiện tại để em tìm điểm đón nhanh hơn nhé.',
      '正確な場所を確認するため、現在地のGPSを共有していただけますでしょうか。',
      'Could you share your current GPS location so I can find you faster?',
    ],
    [
      'Em hiện còn cách điểm đón khoảng 1 km, sắp tới nơi rồi ạ.',
      '迎車場所まで残り約1kmです。まもなく到着いたします。',
      'I am about 1 km away from the pickup point and arriving shortly.',
    ],
    [
      'Cho em xác nhận điểm trả hôm nay vẫn theo lộ trình đã đặt đúng không ạ?',
      '本日の降車場所はご予約通りのルートでよろしいでしょうか？',
      "May I confirm if today's drop-off point follows the booked route?",
    ],
    [
      'Anh/chị muốn em trả tại cổng chính hay vào thẳng sảnh tòa nhà ạ?',
      '降車は正門前とビル正面ロビーのどちらがよろしいでしょうか？',
      'Would you prefer to be dropped off at the main gate or inside the building lobby?',
    ],
    [
      'Dạ đã rõ, em sẽ đi lộ trình cao tốc và trả đúng điểm anh/chị yêu cầu ạ.',
      'かしこまりました。高速道路ルートで指定の降車場所へ向かいます。',
      'Understood, I will take the expressway and drop you off at your requested spot.',
    ],
    [
      'Khoảng 3–5 phút nữa xe em sẽ tới điểm đón ạ.',
      'あと3〜5分ほどで迎車場所に到着いたします。',
      'I will arrive at the pickup point in about 3–5 minutes.',
    ],
    [
      'Đường thông thoáng, dự kiến khoảng 20 phút nữa chúng ta sẽ tới nơi ạ.',
      '道路は順調で、あと約20分で目的地に到着予定です。',
      'Traffic is clear; we expect to reach the destination in about 20 minutes.',
    ],
    [
      'Em đã trả khách đến nơi an toàn và đúng giờ rồi ạ.',
      'お客様を目的地まで安全・定刻通りにお送りいたしました。',
      'I have dropped the passenger off safely and on time at the destination.',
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

  static final RegExp _jaRegex = RegExp(
    r'[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]',
  );
  static final RegExp _viRegex = RegExp(
    r'[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]',
    caseSensitive: false,
  );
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
    if (_jaRegex.hasMatch(clean)) return 'ja';
    if (_viRegex.hasMatch(clean)) return 'vi';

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
    for (final triple in _dictPairs) {
      final vi = triple[0];
      final ja = triple[1];
      final en = triple[2];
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
    } catch (_) {}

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
