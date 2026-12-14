/// Full Trilingual i18n (VI / JA / EN), System Messages (`MSG-*`),
/// Screen Metadata (`SCR_CUS_001`..`SCR_CUS_010`), and Smart 3-Way Chat Translator.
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
      vi: 'Đã gửi đăng ký sử dụng xe chung phòng ban. Vui lòng chờ Quản lý công ty bạn phê duyệt.',
      ja: '法人共有車両の利用登録申請を送信しました。顧客管理者の承認をお待ちください。',
      en: 'Shared-car registration submitted. Please wait for manager approval.',
    ),
    'MSG-AUTH-S04': NoriSpecMessage(
      type: NoriMsgType.success,
      vi: 'Đã đăng ký tài khoản Khách lẻ (Spot) thành công! Bạn có thể đặt xe ngay bây giờ.',
      ja: 'スポット顧客アカウントの登録が完了しました。すぐに配車予約をご利用いただけます。',
      en: 'Individual customer account activated! You can book a trip immediately.',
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
      'Cảm ơn Admin đã hỗ trợ nhanh nhé!',
      'ありがとうございます。',
      'Thank you for the quick support, Admin!',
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

  static TranslatedPayload translateMessage(String rawText) {
    final clean = rawText.trim();
    for (final pair in dictPairs) {
      final vi = pair[0];
      final ja = pair[1];
      final en = pair[2];
      if (clean == vi) {
        return TranslatedPayload(origLang: 'vi', vi: vi, ja: ja, en: en);
      }
      if (clean == ja) {
        return TranslatedPayload(origLang: 'ja', vi: vi, ja: ja, en: en);
      }
      if (clean.toLowerCase() == en.toLowerCase()) {
        return TranslatedPayload(origLang: 'en', vi: vi, ja: ja, en: en);
      }
    }

    if (isJapanese(clean)) {
      var vi = clean
          .replaceAll('おはようございます', 'Chào buổi sáng')
          .replaceAll('こんにちは', 'Xin chào')
          .replaceAll('ありがとうございます', 'Cảm ơn anh')
          .replaceAll('ロビー', 'sảnh lễ tân')
          .replaceAll('到着', 'đến nơi')
          .replaceAll('遅れます', 'sẽ đến trễ một chút')
          .replaceAll('お願いします', 'nhờ anh hỗ trợ nhé');
      if (vi == clean) {
        vi = '[Dịch từ tiếng Nhật] $clean';
      }
      final en = clean.contains('ありがとう')
          ? 'Thank you very much.'
          : '[Translated from JA] $clean';
      return TranslatedPayload(origLang: 'ja', vi: vi, ja: clean, en: en);
    }

    if (isVietnamese(clean)) {
      final lower = clean.toLowerCase();
      var ja = '【自動翻訳】$clean';
      var en = '[Translated from VI] $clean';
      if (lower.contains('đến') || lower.contains('tới')) {
        ja = '迎車場所へ到着しました。';
        en = 'I have arrived at the pickup location.';
      } else if (lower.contains('kẹt xe') || lower.contains('trễ')) {
        ja = '交通渋滞のため少し遅れております。';
        en = 'I am slightly delayed due to traffic.';
      } else if (lower.contains('cảm ơn') || lower.contains('dạ')) {
        ja = 'かしこまりました。ありがとうございます！';
        en = 'Understood, thank you!';
      }
      return TranslatedPayload(origLang: 'vi', vi: clean, ja: ja, en: en);
    }

    final lower = clean.toLowerCase();
    var vi = '[Dịch từ tiếng Anh] $clean';
    var ja = '【英語より翻訳】$clean';
    if (lower.contains('lobby') || lower.contains('down')) {
      vi = 'Tôi đang xuống sảnh ngay bây giờ.';
      ja = '今からロビーへ降ります。';
    } else if (lower.contains('late') || lower.contains('traffic')) {
      vi = 'Đang kẹt xe, sẽ đến trễ vài phút.';
      ja = '渋滞のため数分遅れます。';
    } else if (lower.contains('thank')) {
      vi = 'Cảm ơn rất nhiều!';
      ja = 'ありがとうございます！';
    } else if (lower.contains('highway') || lower.contains('expressway')) {
      vi = 'Nhờ anh đi đường cao tốc nhé.';
      ja = '高速道路ルートでお願いします。';
    }
    return TranslatedPayload(origLang: 'en', vi: vi, ja: ja, en: clean);
  }
}
