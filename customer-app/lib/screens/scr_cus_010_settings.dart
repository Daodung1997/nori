import 'dart:async';
import 'package:flutter/material.dart';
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
    final latest = info?['latest_version']?.toString() ?? '1.0.10';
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
          trailing: NoriLangPillDropdown(
            currentLang: lang,
            onSelected: store.setLang,
            compact: true,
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              bi(
                                lang,
                                '📱 NORI Booking · v1.0.10 (Build 11)',
                                '📱 NORI Booking · v1.0.10 (Build 11)',
                                '📱 NORI Booking · v1.0.10 (Build 11)',
                              ),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: NoriTheme.text,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const Key('btn_cus_check_version'),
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
