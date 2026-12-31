import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';
import '../widgets/nori_badge.dart';
import '../widgets/nori_card.dart';
import '../widgets/password_rules_pills.dart';

class ScrCus010Settings extends StatefulWidget {
  const ScrCus010Settings({super.key});

  @override
  State<ScrCus010Settings> createState() => _ScrCus010SettingsState();
}

class _ScrCus010SettingsState extends State<ScrCus010Settings> {
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _newPwCtrl = TextEditingController();

  bool _faceIdEnabled = false;
  bool _togglingBiometric = false;
  bool _obscurePw = true;
  bool _emailTouched = false;
  bool _otpTouched = false;
  bool _newPwTouched = false;
  String? _remoteEmailDupCode;
  Timer? _emailDebounce;
  String? _otpHintText;
  String? _errorText;
  String? _versionStatusText;
  bool _checkingVersion = false;
  String _loadedUserId = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = CustomerStoreScope.of(context);
    if (_loadedUserId != store.currentUser.id) {
      _loadedUserId = store.currentUser.id;
      _emailCtrl.text = store.currentUser.email;
      _faceIdEnabled = store.isCurrentAccountBiometricEnrolled;
      _otpCtrl.clear();
      _newPwCtrl.clear();
      _emailTouched = false;
      _otpTouched = false;
      _newPwTouched = false;
      _remoteEmailDupCode = null;
      _otpHintText = null;
      _errorText = null;
    }
  }

  @override
  void dispose() {
    _emailDebounce?.cancel();
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPwCtrl.dispose();
    super.dispose();
  }

  void _scheduleRemoteEmailCheck(CustomerStore store) {
    _emailDebounce?.cancel();
    _emailDebounce = Timer(const Duration(milliseconds: 260), () async {
      final raw = _emailCtrl.text.trim();
      if (!CustomerStore.emailRegex.hasMatch(raw)) return;
      final errs = await store.apiClient.validateUnique(
        email: raw,
        excludeAccountId: store.currentUser.id,
      );
      if (!mounted || errs == null) return;
      setState(() {
        _remoteEmailDupCode = errs['email'];
      });
    });
  }

  String? _emailInlineError(CustomerStore store) {
    if (!_emailTouched) return null;
    final clean = _emailCtrl.text.trim();
    if (clean.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const ['Email xác thực', '登録メールアドレス', 'Registered Email'],
      );
    }
    if (!CustomerStore.emailRegex.hasMatch(clean)) {
      return store.msgText('MSG-COM-E03');
    }
    final localDup = store.checkUniqueContact(
      email: clean,
      excludeId: store.currentUser.id,
    );
    if (localDup != null) return store.msgText(localDup);
    if (_remoteEmailDupCode != null) return store.msgText(_remoteEmailDupCode!);
    return null;
  }

  String? _otpInlineError(CustomerStore store) {
    if (_newPwCtrl.text.isEmpty) return null;
    if (!_otpTouched && _otpCtrl.text.isEmpty) return null;
    final clean = _otpCtrl.text.trim();
    if (clean.isEmpty) {
      return store.msgText(
        'MSG-COM-E02',
        fieldTri: const [
          'Mã xác thực (6 số)',
          '認証コード（6桁）',
          'OTP Code (6 digits)',
        ],
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(clean)) {
      return store.tr(
        'Mã OTP phải gồm đúng 6 chữ số.',
        '認証コードは6桁の数字で入力してください。',
        'OTP must be exactly 6 digits.',
      );
    }
    return null;
  }

  String? _newPwInlineError(CustomerStore store) {
    if (!_newPwTouched || _newPwCtrl.text.isEmpty) return null;
    if (!CustomerStore.isValidPassword(_newPwCtrl.text)) {
      return store.msgText('MSG-AUTH-E05');
    }
    return null;
  }

  Future<void> _sendOtp(CustomerStore store) async {
    setState(() => _emailTouched = true);
    if (_emailInlineError(store) != null) return;
    final targetEmail = store.currentUser.email.isNotEmpty
        ? store.currentUser.email
        : _emailCtrl.text.trim();
    final res = await store.apiClient.requestOtp(
      email: targetEmail,
      purpose: 'CHANGE_PW',
      uiLang: store.lang.code,
    );
    if (!mounted) return;
    final preview = store.apiClient.lastOtpPreview;
    final fallbackOtp = store.apiClient.isOnline ? '' : '682419';
    final otpCode = preview ?? fallbackOtp;
    if (!res.ok && store.apiClient.isOnline) {
      store.emitToast(res.code ?? 'MSG-AUTH-E04', forceType: NoriMsgType.error);
      return;
    }
    setState(() {
      _otpCtrl.text = otpCode;
      _otpTouched = false;
      _errorText = null;
      _otpHintText = otpCode.isNotEmpty
          ? store.tr(
              '📧 Đã gửi mã xác thực 6 số tới $targetEmail (Mã OTP: $otpCode)',
              '📧 $targetEmail 宛に6桁認証コードを送信しました（コード: $otpCode）',
              '📧 6-digit verification code sent to $targetEmail (OTP: $otpCode)',
            )
          : store.tr(
              '📧 Đã gửi mã xác thực 6 số tới hộp thư $targetEmail — Vui lòng kiểm tra Email.',
              '📧 $targetEmail 宛に6桁認証コードを送信しました。メールをご確認ください。',
              '📧 6-digit verification code sent to $targetEmail — Please check your inbox.',
            );
    });
    store.emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
  }

  Future<void> _checkVersionUpdate(CustomerStore store) async {
    setState(() => _checkingVersion = true);
    final info = await store.apiClient.checkAppVersion();
    if (!mounted) return;
    final hasUpdate = info?['has_update'] == true;
    final latest = info?['latest_version']?.toString() ?? '1.0.12';
    setState(() {
      _checkingVersion = false;
      _versionStatusText = hasUpdate
          ? store.tr(
              '🚀 Đã có bản mới v$latest — Vui lòng tải bản cập nhật.',
              '🚀 最新版 v$latest が利用可能です。',
              '🚀 New version v$latest is available.',
            )
          : store.tr(
              '✅ Bạn đang dùng phiên bản mới nhất (v$latest).',
              '✅ 最新バージョン（v$latest）をご利用中です。',
              '✅ You are using the latest version (v$latest).',
            );
    });
  }

  Future<void> _handleToggleBiometric(CustomerStore store, bool enable) async {
    if (_togglingBiometric) return;
    setState(() {
      _togglingBiometric = true;
      _errorText = null;
    });
    if (enable) {
      final err = await store.enrollBiometricForCurrentUser();
      if (!mounted) return;
      setState(() {
        _togglingBiometric = false;
        _faceIdEnabled = store.isCurrentAccountBiometricEnrolled;
        if (err != null) {
          _errorText = err;
        }
      });
      if (err != null) {
        store.emitToast(err, forceType: NoriMsgType.warning);
      }
    } else {
      await store.revokeBiometricEnrollment();
      if (!mounted) return;
      setState(() {
        _togglingBiometric = false;
        _faceIdEnabled = false;
      });
    }
  }

  void _saveSettings(CustomerStore store) {
    setState(() {
      _emailTouched = true;
      if (_newPwCtrl.text.isNotEmpty) {
        _otpTouched = true;
        _newPwTouched = true;
      }
    });
    if (_emailInlineError(store) != null ||
        _otpInlineError(store) != null ||
        _newPwInlineError(store) != null) {
      return;
    }
    _faceIdEnabled = store.isCurrentAccountBiometricEnrolled;
    final res = store.saveAccountSettings(
      email: _emailCtrl.text,
      faceIdEnabled: _faceIdEnabled,
      chosenLang: store.lang,
      otp: _otpCtrl.text,
      newPassword: _newPwCtrl.text,
    );
    if (!res.ok) {
      setState(() {
        _errorText = store.msgText(
          res.msgId ?? 'MSG-COM-E02',
          fieldTri: res.fieldTri,
        );
      });
      store.emitToast(
        res.msgId ?? 'MSG-COM-E02',
        forceType: NoriMsgType.error,
        fieldTri: res.fieldTri,
      );
      return;
    }

    setState(() {
      _errorText = null;
      _newPwCtrl.clear();
      _newPwTouched = false;
      _otpTouched = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final user = store.currentUser;
    final company = store.companyByCode(user.companyCode);
    final customerAccounts =
        store.users.where((u) => u.group != 'staff' && u.status == 'active').toList();

    return Column(
      children: [
        NoriAppHeader(
          subtitle: bi(
            lang,
            'NORI · App Khách hàng',
            'NORI · 顧客アプリ',
            'NORI · Customer App',
          ),
          title: bi(
            lang,
            '⚙️ Cài đặt tài khoản',
            '⚙️ アカウント設定',
            '⚙️ Account Settings',
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Active Profile Card
                NoriCard(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [NoriTheme.primaryLight, Colors.white],
                  ),
                  borderColor: NoriTheme.primaryBorder,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: NoriTheme.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Text(
                              '👤',
                              style: TextStyle(fontSize: 19),
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        user.name,
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    NoriBadge(
                                      label: user.role,
                                      tone: NoriBadgeTone.info,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${company?.name ?? user.deptFor(lang)} (${user.companyCode}) · ${user.phone}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: NoriTheme.textSub,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: NoriTheme.primaryBorder),
                      const SizedBox(height: 8),
                      // Quick Demo Profile Switcher
                      Row(
                        children: [
                          Text(
                            bi(
                              lang,
                              'Đổi hồ sơ test:',
                              'テスト顧客切替:',
                              'Switch Profile:',
                            ),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: NoriTheme.primaryDark,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: user.id,
                                isDense: true,
                                isExpanded: true,
                                items: customerAccounts
                                    .map(
                                      (u) => DropdownMenuItem(
                                        value: u.id,
                                        child: Text(
                                          '${u.name} (${u.role} · ${u.companyCode})',
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (uid) {
                                  if (uid != null) {
                                    store.switchActiveCustomerUser(uid);
                                  }
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 3-Option Display Scale Radio Card (Standard / Senior / Extra Large 1.2x Senior)
                NoriCard(
                  key: const Key('crd_cus_senior_ui'),
                  backgroundColor: store.seniorUiMode
                      ? NoriTheme.primaryLight
                      : NoriTheme.surface,
                  borderColor: store.seniorUiMode
                      ? NoriTheme.primary
                      : NoriTheme.border,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        bi(
                          lang,
                          '👓 Cỡ chữ & Kích thước Giao diện',
                          '👓 文字・ボタン表示サイズ設定',
                          '👓 Display & Text Size Mode',
                        ),
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        bi(
                          lang,
                          'Chọn 1 trong 3 mức hiển thị phù hợp cho menu, nút bấm đặt xe / gọi tài xế và cỡ chữ.',
                          'メニュー・予約ボタン・文字サイズを見やすさに合わせて3段階から選択できます。',
                          'Choose 1 of 3 display sizes for menus, booking & call buttons, and readable text.',
                        ),
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.35,
                          color: NoriTheme.textSub,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...[
                        (
                          mode: NoriUiScaleMode.standard,
                          key: const Key('opt_cus_ui_scale_standard'),
                          title: bi(
                            lang,
                            'Chế độ thường (Tiêu chuẩn)',
                            '標準モード（通常サイズ）',
                            'Standard Mode (Normal)',
                          ),
                          desc: bi(
                            lang,
                            'Kích thước chữ, menu và nút bấm mặc định.',
                            '通常の文字・メニュー・ボタンサイズ。',
                            'Default text, menu, and button sizing.',
                          ),
                          badge: '1.0×',
                        ),
                        (
                          mode: NoriUiScaleMode.senior,
                          key: const Key('opt_cus_ui_scale_senior'),
                          title: bi(
                            lang,
                            'Người lớn tuổi (Chữ & nút lớn)',
                            'シニア向け（大きな文字・ボタン）',
                            'Senior Mode (Large Menus & Buttons)',
                          ),
                          desc: bi(
                            lang,
                            'Phóng to thanh menu dưới, nút bấm và cỡ chữ dễ nhìn hơn.',
                            '下部メニュー・ボタン・文字を見やすく拡大表示します。',
                            'Enlarges bottom tabs, buttons, and text for easier tapping.',
                          ),
                          badge: '1.12×',
                        ),
                        (
                          mode: NoriUiScaleMode.extraLarge,
                          key: const Key('opt_cus_ui_scale_xl'),
                          title: bi(
                            lang,
                            'Siêu lớn (+20% so với Người lớn tuổi)',
                            '特大サイズ（シニアの1.2倍）',
                            'Extra Large (1.2× Senior Mode)',
                          ),
                          desc: bi(
                            lang,
                            'Tăng thêm 1.2× cỡ chữ, nút bấm và khoảng đệm cực dễ nhìn.',
                            'シニア向けからさらに1.2倍拡大し、最大視認性で表示します。',
                            '1.2× larger than Senior mode for maximum legibility.',
                          ),
                          badge: '1.34×',
                        ),
                      ].map((opt) {
                        final selected = store.uiScaleMode == opt.mode;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: Semantics(
                            inMutuallyExclusiveGroup: true,
                            selected: selected,
                            button: true,
                            child: Material(
                              color: selected
                                  ? Colors.white
                                  : const Color(0xFFF8FAFC),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: selected
                                      ? NoriTheme.primary
                                      : NoriTheme.border,
                                  width: selected ? 1.8 : 1.0,
                                ),
                              ),
                              child: InkWell(
                                key: opt.key,
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => store.setUiScaleMode(opt.mode),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 9,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Container(
                                          width: 19,
                                          height: 19,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: selected
                                                  ? NoriTheme.primary
                                                  : const Color(0xFF94A3B8),
                                              width: selected ? 2.0 : 1.6,
                                            ),
                                            color: Colors.white,
                                          ),
                                          alignment: Alignment.center,
                                          child: selected
                                              ? Container(
                                                  width: 9,
                                                  height: 9,
                                                  decoration:
                                                      const BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: NoriTheme.primary,
                                                  ),
                                                )
                                              : null,
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  opt.title,
                                                  style: TextStyle(
                                                    fontSize: 12.6,
                                                    fontWeight: FontWeight.w800,
                                                    color: selected
                                                        ? NoriTheme.primaryDark
                                                        : NoriTheme.text,
                                                  ),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 1.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: selected
                                                        ? NoriTheme.primaryLight
                                                        : const Color(
                                                            0xFFE2E8F0,
                                                          ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      99,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    opt.badge,
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: selected
                                                          ? NoriTheme.primary
                                                          : NoriTheme.textSub,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              opt.desc,
                                              style: const TextStyle(
                                                fontSize: 11.2,
                                                height: 1.3,
                                                color: NoriTheme.textSub,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Language & Face ID Card
                NoriCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Ngôn ngữ hiển thị & Dịch Chat tự động',
                          '表示・チャット自動翻訳言語',
                          'Display & Chat Auto-Translation Language',
                        ),
                      ),
                      DropdownButtonFormField<AppLang>(
                        key: const Key('sel_ui_lang'),
                        initialValue: lang,
                        isExpanded: true,
                        items: AppLang.values
                            .map(
                              (l) => DropdownMenuItem(
                                value: l,
                                child: Text(
                                  l.fullLabel,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) store.setLang(val);
                        },
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: Color(0xFFEEF2F6)),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  bi(
                                    lang,
                                    'Đăng nhập Face ID / Vân tay',
                                    'Face ID・指紋ログイン',
                                    'Face ID & Fingerprint Sign-In',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  store.isCurrentAccountBiometricEnrolled
                                      ? bi(
                                          lang,
                                          '🟢 Đã cấp quyền trên thiết bị này (${store.enrolledBiometricLabel})',
                                          '🟢 この端末で許可済み (${store.enrolledBiometricLabel})',
                                          '🟢 Authorized on this device (${store.enrolledBiometricLabel})',
                                        )
                                      : (store.hasEnrolledBiometric
                                          ? bi(
                                              lang,
                                              '🟡 Đang liên kết: ${store.enrolledBiometricLabel} · Bật để chuyển sang tài khoản này',
                                              '🟡 現在のリンク先: ${store.enrolledBiometricLabel} · オンで切り替え',
                                              '🟡 Linked to ${store.enrolledBiometricLabel} · Toggle ON to switch',
                                            )
                                          : bi(
                                              lang,
                                              '⚪ Chưa cấp quyền trên thiết bị này · Bật để xác thực cảm biến',
                                              '⚪ この端末では未設定 · オンにしてセンサー認証',
                                              '⚪ Not authorized on this device · Toggle ON to verify sensor',
                                            )),
                                  key: const Key('lbl_cus_bio_device_status'),
                                  style: TextStyle(
                                    fontSize: 11.4,
                                    fontWeight: FontWeight.w600,
                                    color: store.isCurrentAccountBiometricEnrolled
                                        ? NoriTheme.success
                                        : (store.hasEnrolledBiometric
                                            ? NoriTheme.warning
                                            : NoriTheme.textSub),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            key: const Key('tgl_face_id'),
                            value: store.isCurrentAccountBiometricEnrolled,
                            activeTrackColor: NoriTheme.primary,
                            onChanged: _togglingBiometric
                                ? null
                                : (v) => _handleToggleBiometric(store, v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Voice Readout & In-Car Speech (TTS) Settings Card
                NoriCard(
                  key: const Key('crd_cus_tts_settings'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  bi(
                                    lang,
                                    '🗣️ Đọc giọng nói câu Chat & Giao tiếp trên xe',
                                    '🗣️ チャット音声読み上げ・車内会話',
                                    '🗣️ Voice Readout & In-Car Speech',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 13.8,
                                    fontWeight: FontWeight.w800,
                                    color: NoriTheme.primaryDark,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  bi(
                                    lang,
                                    'Đọc to câu chọn từ mẫu nhanh / ô chat để nói trực tiếp với Tài xế trên xe mà không cần nhắn qua lại',
                                    '定型文や入力文を音声で読み上げ、車内で運転手へ直接伝えます',
                                    'Speak selected quick phrases or chat messages aloud directly to your driver in the car',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 11.4,
                                    color: NoriTheme.textSub,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            key: const Key('tgl_cus_tts_enabled'),
                            value: store.ttsEnabled,
                            activeTrackColor: NoriTheme.primary,
                            onChanged: store.setTtsEnabled,
                          ),
                        ],
                      ),
                      if (store.ttsEnabled) ...[
                        const SizedBox(height: 10),
                        const Divider(height: 1, color: Color(0xFFEEF2F6)),
                        const SizedBox(height: 10),
                        NoriFieldLabel(
                          label: bi(
                            lang,
                            'Ngôn ngữ giọng đọc (ô nhập & câu chat nhanh)',
                            '読み上げ音声の言語（入力欄・定型文）',
                            'Spoken Voice Language (Input & Quick Prompts)',
                          ),
                        ),
                        DropdownButtonFormField<String>(
                          key: const Key('sel_cus_tts_voice_mode'),
                          initialValue: store.ttsVoiceMode,
                          isExpanded: true,
                          items: [
                            DropdownMenuItem(
                              value: 'auto',
                              child: Text(
                                bi(
                                  lang,
                                  '🔄 Tự động theo ngôn ngữ Tài xế / người nghe (VI ⇄ JA ⇄ EN)',
                                  '🔄 運転手・相手の言語へ自動翻訳して読み上げ (VI ⇄ JA ⇄ EN)',
                                  '🔄 Auto-translate to Driver / Listener Language (VI ⇄ JA ⇄ EN)',
                                ),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'ui',
                              child: Text(
                                bi(
                                  lang,
                                  '📱 Đọc theo ngôn ngữ hiển thị App (${lang.code.toUpperCase()})',
                                  '📱 アプリ表示言語で読み上げ (${lang.code.toUpperCase()})',
                                  '📱 Same as App Display Language (${lang.code.toUpperCase()})',
                                ),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'vi',
                              child: Text(
                                bi(
                                  lang,
                                  '🇻🇳 Luôn phát Tiếng Việt (VI)',
                                  '🇻🇳 常にベトナム語 (VI) で読み上げ',
                                  '🇻🇳 Always speak Vietnamese (VI)',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'ja',
                              child: Text(
                                bi(
                                  lang,
                                  '🇯🇵 Luôn phát Tiếng Nhật (JA)',
                                  '🇯🇵 常に日本語 (JA) で読み上げ',
                                  '🇯🇵 Always speak Japanese (JA)',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'en',
                              child: Text(
                                bi(
                                  lang,
                                  '🇬🇧 Luôn phát Tiếng Anh (EN)',
                                  '🇬🇧 常に英語 (EN) で読み上げ',
                                  '🇬🇧 Always speak English (EN)',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (val) {
                            if (val != null) store.setTtsVoiceMode(val);
                          },
                        ),
                        const SizedBox(height: 6),
                        Text(
                          bi(
                            lang,
                            '💡 Chế độ Tự động: Chọn câu bằng Tiếng Nhật/Anh nhưng Tài xế là người Việt → máy tự dịch & phát Tiếng Việt (và ngược lại với mọi ngôn ngữ).',
                            '💡 自動モード：日本語や英語の定型文を選んでも、運転手がベトナム人の場合はベトナム語音声で読み上げます（逆も同様）。',
                            '💡 Auto mode: Select a phrase in JA/EN while riding with a Vietnamese driver → speaks Vietnamese aloud (and vice versa).',
                          ),
                          style: const TextStyle(
                            fontSize: 11.2,
                            color: NoriTheme.primaryDark,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  (0.85, bi(lang, 'Chậm rõ', 'ゆっくり', 'Clear 0.85x')),
                                  (1.0, bi(lang, 'Chuẩn 1.0x', '標準 1.0x', 'Normal 1.0x')),
                                  (1.15, bi(lang, 'Nhanh', '速め', 'Fast 1.15x')),
                                ].map((opt) {
                                  final active =
                                      (store.ttsSpeechRate - opt.$1).abs() < 0.05;
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => store.setTtsSpeechRate(opt.$1),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: active
                                            ? NoriTheme.primaryLight
                                            : const Color(0xFFF8FAFC),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: active
                                              ? NoriTheme.primary
                                              : NoriTheme.border,
                                        ),
                                      ),
                                      child: Text(
                                        opt.$2,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: active
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: active
                                              ? NoriTheme.primary
                                              : NoriTheme.textSub,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              height: 32,
                              child: OutlinedButton.icon(
                                key: const Key('btn_cus_tts_test'),
                                onPressed: () {
                                  final target = store.resolveComposerTtsLang();
                                  store.speakChatPhrase(
                                    rawText: bi(
                                      lang,
                                      'Xin chào tài xế, vui lòng cho tôi dừng xe ở phía trước nhé.',
                                      '運転手さん、この先で車を停めて降ろしてください。',
                                      'Hello driver, please pull over ahead and drop me off.',
                                    ),
                                    targetLang: target,
                                    sourceKey: 'settings_test',
                                    exactTrilingual: const {
                                      'vi':
                                          'Xin chào tài xế, vui lòng cho tôi dừng xe ở phía trước nhé.',
                                      'ja': '運転手さん、この先で車を停めて降ろしてください。',
                                      'en':
                                          'Hello driver, please pull over ahead and drop me off.',
                                    },
                                  );
                                },
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  foregroundColor: NoriTheme.primary,
                                  side: const BorderSide(
                                    color: NoriTheme.primaryBorder,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                icon: Icon(
                                  store.isTtsSpeaking &&
                                          store.activeTtsSourceKey ==
                                              'settings_test'
                                      ? Icons.stop_circle_outlined
                                      : Icons.volume_up_rounded,
                                  size: 15,
                                ),
                                label: Text(
                                  store.isTtsSpeaking &&
                                          store.activeTtsSourceKey ==
                                              'settings_test'
                                      ? bi(lang, 'Dừng', '停止', 'Stop')
                                      : bi(lang, 'Nghe thử', '試聴', 'Test'),
                                  style: const TextStyle(
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Divider(height: 1, color: Color(0xFFEEF2F6)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                bi(
                                  lang,
                                  'Tự động đọc ngay khi chọn câu chat nhanh',
                                  '定型文を選択したら自動で読み上げる',
                                  'Auto-speak immediately when selecting quick phrase',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.6,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Switch(
                              key: const Key('tgl_cus_tts_auto_select'),
                              value: store.ttsAutoSpeakQuickSelect,
                              activeTrackColor: NoriTheme.primary,
                              onChanged: store.setTtsAutoSpeakQuickSelect,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Change Password Card
                NoriCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        bi(
                          lang,
                          '🔐 Đổi mật khẩu (Xác thực qua Email OTP)',
                          '🔐 パスワード変更（メールOTP認証）',
                          '🔐 Change Password (Email OTP)',
                        ),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: NoriTheme.primaryDark,
                        ),
                      ),
                      const SizedBox(height: 11),
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Email xác thực',
                          '登録メールアドレス',
                          'Registered Email',
                        ),
                        requiredField: true,
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              key: const Key('inp_account_email'),
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              onChanged: (_) {
                                setState(() {
                                  _emailTouched = true;
                                  _remoteEmailDupCode = null;
                                  _errorText = null;
                                });
                                _scheduleRemoteEmailCheck(store);
                              },
                              decoration: InputDecoration(
                                hintText: 'tanaka@sakura-vn.co.jp',
                                errorText: _emailInlineError(store),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 40,
                            child: ElevatedButton(
                              key: const Key('btn_send_pw_otp'),
                              onPressed: () => _sendOtp(store),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: NoriTheme.accent,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                              child: Text(
                                bi(lang, 'Gửi mã', 'コード送信', 'Send Code'),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_otpHintText != null) ...[
                        const SizedBox(height: 10),
                        NoriAlert(
                          text: _otpHintText!,
                          tone: NoriAlertTone.ok,
                        ),
                      ],
                      if (_errorText != null) ...[
                        const SizedBox(height: 10),
                        NoriAlert(
                          text: _errorText!,
                          tone: NoriAlertTone.error,
                        ),
                      ],
                      const SizedBox(height: 11),
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Mã xác thực (6 số)',
                          '認証コード（6桁）',
                          'OTP Code (6 digits)',
                        ),
                      ),
                      TextField(
                        key: const Key('inp_email_otp'),
                        controller: _otpCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        maxLength: 6,
                        onChanged: (_) => setState(() {
                          _otpTouched = true;
                          _errorText = null;
                        }),
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: '682419 / 123456',
                          errorText: _otpInlineError(store),
                        ),
                      ),
                      const SizedBox(height: 11),
                      NoriFieldLabel(
                        label: bi(
                          lang,
                          'Mật khẩu mới (nếu muốn đổi)',
                          '新しいパスワード（変更する場合）',
                          'New Password (optional)',
                        ),
                      ),
                      TextField(
                        key: const Key('inp_new_password'),
                        controller: _newPwCtrl,
                        obscureText: _obscurePw,
                        onChanged: (_) => setState(() {
                          _newPwTouched = true;
                          _errorText = null;
                        }),
                        decoration: InputDecoration(
                          hintText: bi(
                            lang,
                            '8–64 ký tự (chữ + số, không khoảng trắng)',
                            '英数字8〜64文字（空白不可）',
                            '8–64 chars (letters + numbers, no spaces)',
                          ),
                          errorText: _newPwInlineError(store),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscurePw = !_obscurePw),
                            icon: Icon(
                              _obscurePw
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 19,
                              color: NoriTheme.textSub,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      PasswordRulesPills(
                        lang: lang,
                        password: _newPwCtrl.text,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Back & Save Buttons
                Row(
                  children: [
                    Expanded(
                      flex: 10,
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton(
                          key: const Key('btn_back_prev'),
                          onPressed: store.goBackFromSubScreen,
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: NoriTheme.text,
                            side: const BorderSide(color: NoriTheme.border),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            bi(lang, '← Quay lại', '← 戻る', '← Back'),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 14,
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          key: const Key('btn_save_settings'),
                          onPressed: () => _saveSettings(store),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: NoriTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            bi(
                              lang,
                              '💾 Lưu cài đặt',
                              '💾 設定を保存',
                              '💾 Save Settings',
                            ),
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Reset Demo Data Button
                NoriCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            bi(
                              lang,
                              '📱 NORI Booking · v1.0.12 (Build 13)',
                              '📱 NORI Booking · v1.0.12 (Build 13)',
                              '📱 NORI Booking · v1.0.12 (Build 13)',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: NoriTheme.text,
                            ),
                          ),
                          TextButton(
                            key: const Key('btn_cus_check_version'),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _checkingVersion
                                ? null
                                : () => _checkVersionUpdate(store),
                            child: Text(
                              bi(
                                lang,
                                'Kiểm tra cập nhật',
                                '更新を確認',
                                'Check Update',
                              ),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_versionStatusText != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _versionStatusText!,
                          key: const Key('lbl_cus_version_status'),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: NoriTheme.primaryDark,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                SizedBox(
                  height: 38,
                  child: OutlinedButton(
                    key: const Key('btn_reset_demo'),
                    onPressed: store.resetDemoData,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: NoriTheme.textBody,
                      side: const BorderSide(color: NoriTheme.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      bi(
                        lang,
                        '🔄 Reset dữ liệu mẫu (Demo v0.2)',
                        '🔄 デモデータを初期化 (v0.2)',
                        '🔄 Reset Demo Data (v0.2)',
                      ),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Sign Out Button -> SCR_CUS_001
                SizedBox(
                  height: 38,
                  child: OutlinedButton(
                    key: const Key('btn_logout_cus'),
                    onPressed: store.signOut,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: NoriTheme.danger,
                      side: const BorderSide(color: NoriTheme.danger),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      bi(lang, '🚪 Đăng xuất', '🚪 ログアウト', '🚪 Sign Out'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
