import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';
import '../widgets/auth_widgets.dart';
import '../widgets/nori_card_and_badge.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_007 — Driver App Language & Security Settings
class ScrDrv007Settings extends StatefulWidget {
  const ScrDrv007Settings({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv007Settings> createState() => _ScrDrv007SettingsState();
}

class _ScrDrv007SettingsState extends State<ScrDrv007Settings> {
  late final TextEditingController _emailCtrl;
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _newPwCtrl = TextEditingController();

  late bool _faceIdEnabled;
  bool _togglingBiometric = false;
  bool _obscurePw = true;
  bool _emailTouched = false;
  bool _otpTouched = false;
  bool _newPwTouched = false;
  String? _remoteEmailDupCode;
  Timer? _emailDebounce;
  String? _otpSentHint;
  String? _versionStatusText;
  bool _checkingVersion = false;
  String? _syncedDriverId;

  DriverStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    final drv = _store.currentDriver;
    _syncedDriverId = drv.id;
    _emailCtrl = TextEditingController(text: drv.email);
    _faceIdEnabled = _store.isCurrentDriverBiometricEnrolled;
    _newPwCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  void _syncWithCurrentDriver() {
    final drv = _store.currentDriver;
    if (_syncedDriverId == drv.id) {
      if (!_emailTouched && _emailCtrl.text.isEmpty && drv.email.isNotEmpty) {
        _emailCtrl.text = drv.email;
      }
      return;
    }
    _syncedDriverId = drv.id;
    _emailCtrl.text = drv.email;
    _faceIdEnabled = _store.isCurrentDriverBiometricEnrolled;
    _emailTouched = false;
    _otpTouched = false;
    _newPwTouched = false;
    _remoteEmailDupCode = null;
  }

  @override
  void dispose() {
    _emailDebounce?.cancel();
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPwCtrl.dispose();
    super.dispose();
  }

  void _scheduleRemoteEmailCheck() {
    _emailDebounce?.cancel();
    _emailDebounce = Timer(const Duration(milliseconds: 260), () async {
      final raw = _emailCtrl.text.trim();
      if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(raw)) return;
      final errs = await _store.apiClient.validateUnique(
        email: raw,
        excludeDriverId: _store.loggedDriverId,
      );
      if (!mounted || errs == null) return;
      setState(() {
        _remoteEmailDupCode = errs['email'];
      });
    });
  }

  String? _emailInlineError() {
    if (!_emailTouched) return null;
    final clean = _emailCtrl.text.trim();
    if (clean.isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Email xác thực',
        fieldJa: '登録メールアドレス',
        fieldEn: 'Registered Email',
      );
    }
    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(clean)) {
      return _store.msg('MSG-COM-E03');
    }
    final localDup = _store.checkUniqueDriverEmail(
      clean,
      excludeDriverId: _store.loggedDriverId,
    );
    if (localDup != null) return _store.msg(localDup);
    if (_remoteEmailDupCode != null) return _store.msg(_remoteEmailDupCode!);
    return null;
  }

  String? _otpInlineError() {
    if (_newPwCtrl.text.isEmpty) return null;
    if (!_otpTouched && _otpCtrl.text.isEmpty) return null;
    final clean = _otpCtrl.text.trim();
    if (clean.isEmpty) {
      return _store.msg(
        'MSG-COM-E02',
        fieldVi: 'Mã xác thực (6 số)',
        fieldJa: '認証コード（6桁）',
        fieldEn: 'OTP Code (6 digits)',
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(clean)) {
      return _store.bi(
        'Mã OTP phải gồm đúng 6 chữ số.',
        '認証コードは6桁の数字で入力してください。',
        'OTP must be exactly 6 digits.',
      );
    }
    return null;
  }

  String? _newPwInlineError() {
    if (!_newPwTouched || _newPwCtrl.text.isEmpty) return null;
    if (!NoriI18n.isValidPassword(_newPwCtrl.text)) {
      return _store.msg('MSG-AUTH-E05');
    }
    return null;
  }

  Future<void> _handleSendOtp() async {
    setState(() => _emailTouched = true);
    if (_emailInlineError() != null) return;
    final targetEmail = _store.currentDriver.email.isNotEmpty
        ? _store.currentDriver.email
        : _emailCtrl.text.trim();
    final res = await _store.apiClient.requestOtp(
      email: targetEmail,
      purpose: 'CHANGE_PW',
      uiLang: _store.lang.code,
    );
    if (!mounted) return;
    final preview = _store.apiClient.lastOtpPreview;
    final fallbackOtp = _store.apiClient.isOnline ? '' : '682419';
    final otpCode = preview ?? fallbackOtp;
    if (!res.ok && _store.apiClient.isOnline) {
      _store.emitToast(res.code ?? 'MSG-AUTH-E04', forceType: NoriMsgType.error);
      return;
    }
    setState(() {
      _otpCtrl.text = otpCode;
      _otpTouched = false;
      _otpSentHint = otpCode.isNotEmpty
          ? _store.bi(
              '📧 Đã gửi mã xác thực tới $targetEmail (Mã OTP: $otpCode)',
              '📧 $targetEmail 宛に認証コードを送信しました（OTP: $otpCode）',
              '📧 Verification code sent to $targetEmail (OTP: $otpCode)',
            )
          : _store.bi(
              '📧 Đã gửi mã xác thực 6 số tới hộp thư $targetEmail — Vui lòng kiểm tra Email.',
              '📧 $targetEmail 宛に6桁認証コードを送信しました。メールをご確認ください。',
              '📧 6-digit verification code sent to $targetEmail — Please check your inbox.',
            );
    });
    _store.emitToast('MSG-AUTH-S01', forceType: NoriMsgType.success);
  }

  Future<void> _handleCheckVersion() async {
    setState(() => _checkingVersion = true);
    final info = await _store.apiClient.checkAppVersion();
    if (!mounted) return;
    final hasUpdate = info?['has_update'] == true;
    final latest = info?['latest_version']?.toString() ?? '1.0.12';
    setState(() {
      _checkingVersion = false;
      _versionStatusText = hasUpdate
          ? _store.bi(
              '🚀 Đã có bản mới v$latest — Vui lòng tải bản cập nhật.',
              '🚀 最新版 v$latest が利用可能です。',
              '🚀 New version v$latest is available.',
            )
          : _store.bi(
              '✅ Bạn đang dùng phiên bản mới nhất (v$latest).',
              '✅ 最新バージョン（v$latest）をご利用中です。',
              '✅ You are using the latest version (v$latest).',
            );
    });
  }

  Future<void> _handleToggleBiometric(bool enable) async {
    if (_togglingBiometric) return;
    setState(() => _togglingBiometric = true);
    if (enable) {
      final err = await _store.enrollBiometricForCurrentDriver();
      if (!mounted) return;
      setState(() {
        _togglingBiometric = false;
        _faceIdEnabled = _store.isCurrentDriverBiometricEnrolled;
      });
      if (err != null) {
        _store.emitToast(err, forceType: NoriMsgType.warning);
      }
    } else {
      await _store.revokeBiometricEnrollment();
      if (!mounted) return;
      setState(() {
        _togglingBiometric = false;
        _faceIdEnabled = false;
      });
    }
  }

  Future<void> _handleSave() async {
    setState(() {
      _emailTouched = true;
      if (_newPwCtrl.text.isNotEmpty) {
        _otpTouched = true;
        _newPwTouched = true;
      }
    });
    if (_emailInlineError() != null ||
        _otpInlineError() != null ||
        _newPwInlineError() != null) {
      return;
    }
    _faceIdEnabled = _store.isCurrentDriverBiometricEnrolled;
    final err = await _store.saveAccountSettingsAsync(
      email: _emailCtrl.text,
      selectedLang: _store.lang,
      faceIdEnabled: _faceIdEnabled,
      otp: _otpCtrl.text,
      newPassword: _newPwCtrl.text,
    );
    if (!mounted) return;
    if (err == null) {
      setState(() {
        _newPwCtrl.clear();
        _otpCtrl.clear();
        _newPwTouched = false;
        _otpTouched = false;
        _otpSentHint = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncWithCurrentDriver();
    final drv = _store.currentDriver;
    final veh = _store.currentDriverVehicle;

    return Column(
      children: [
        NoriDriverHeader(
          store: _store,
          subtitle: _store.bi(
            'NORI · App Tài xế',
            'NORI · 運転手アプリ',
            'NORI · Driver App',
          ),
          title: _store.bi(
            '⚙️ Cài đặt tài khoản',
            '⚙️ アカウント設定',
            '⚙️ Account Settings',
          ),
          showLangDropdown: true,
        ),

        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. Driver Profile Card
                    NoriCard(
                      key: const ValueKey('lbl_drv_profile_card'),
                      gradient: NoriColors.faceIdCardGradient,
                      borderColor: NoriColors.tealBorder,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: NoriColors.teal,
                              shape: BoxShape.circle,
                            ),
                            child: const Text(
                              '🚘',
                              style: TextStyle(fontSize: 20),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        drv.name,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: NoriColors.text,
                                        ),
                                      ),
                                    ),
                                    NoriBadge(
                                      label: '⭐ ${drv.rating}',
                                      tone: NoriBadgeTone.teal,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  _store.bi(
                                    'Bằng ${drv.license} · Xe ${veh?.plate ?? '—'} · ${drv.phone}',
                                    '免許 ${drv.license} · 車両 ${veh?.plate ?? '—'} · ${drv.phone}',
                                    'License ${drv.license} · Plate ${veh?.plate ?? '—'} · ${drv.phone}',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: NoriColors.textSub,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: drv.langs.map((code) {
                                    final flag = switch (code) {
                                      'JA' => '🇯🇵',
                                      'EN' => '🇬🇧',
                                      _ => '🇻🇳',
                                    };
                                    return NoriBadge(
                                      label: '$flag $code',
                                      tone: NoriBadgeTone.teal,
                                      fontSize: 10.5,
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3-Option Display Scale Radio Card (Standard / Senior / Extra Large 1.2x Senior)
                    NoriCard(
                      key: const ValueKey('crd_drv_senior_ui'),
                      backgroundColor: _store.seniorUiMode
                          ? NoriColors.tealLight
                          : NoriColors.surface,
                      borderColor: _store.seniorUiMode
                          ? NoriColors.teal
                          : NoriColors.border,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _store.bi(
                              '👓 Cỡ chữ & Kích thước Giao diện',
                              '👓 文字・ボタン表示サイズ設定',
                              '👓 Display & Text Size Mode',
                            ),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.text,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _store.bi(
                              'Chọn 1 trong 3 mức hiển thị phù hợp cho menu, nút bấm Check-in, tiến độ chuyến và cỡ chữ.',
                              '下部メニュー・チェックインボタン・運行ボタン・文字サイズを3段階から選択できます。',
                              'Choose 1 of 3 display sizes for menus, Check-In & trip buttons, and readable text.',
                            ),
                            style: const TextStyle(
                              fontSize: 11.5,
                              height: 1.35,
                              color: NoriColors.textSub,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ...[
                            (
                              mode: NoriDriverUiScaleMode.standard,
                              key: const ValueKey('opt_drv_ui_scale_standard'),
                              title: _store.bi(
                                'Chế độ thường (Tiêu chuẩn)',
                                '標準モード（通常サイズ）',
                                'Standard Mode (Normal)',
                              ),
                              desc: _store.bi(
                                'Kích thước chữ, menu và nút bấm mặc định.',
                                '通常の文字・メニュー・ボタンサイズ。',
                                'Default text, menu, and button sizing.',
                              ),
                              badge: '1.0×',
                            ),
                            (
                              mode: NoriDriverUiScaleMode.senior,
                              key: const ValueKey('opt_drv_ui_scale_senior'),
                              title: _store.bi(
                                'Người lớn tuổi (Chữ & nút lớn)',
                                'シニア向け（大きな文字・ボタン）',
                                'Senior Mode (Large Menus & Buttons)',
                              ),
                              desc: _store.bi(
                                'Phóng to thanh menu dưới, nút Check-in / tiến độ và cỡ chữ dễ nhìn hơn.',
                                '下部メニュー・ボタン・文字を見やすく拡大表示します。',
                                'Enlarges bottom tabs, buttons, and text for easier tapping.',
                              ),
                              badge: '1.12×',
                            ),
                            (
                              mode: NoriDriverUiScaleMode.extraLarge,
                              key: const ValueKey('opt_drv_ui_scale_xl'),
                              title: _store.bi(
                                'Siêu lớn (+20% so với Người lớn tuổi)',
                                '特大サイズ（シニアの1.2倍）',
                                'Extra Large (1.2× Senior Mode)',
                              ),
                              desc: _store.bi(
                                'Tăng thêm 1.2× cỡ chữ, nút bấm và khoảng đệm cực dễ nhìn.',
                                'シニア向けからさらに1.2倍拡大し、最大視認性で表示します。',
                                '1.2× larger than Senior mode for maximum legibility.',
                              ),
                              badge: '1.34×',
                            ),
                          ].map((opt) {
                            final selected = _store.uiScaleMode == opt.mode;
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
                                          ? NoriColors.teal
                                          : NoriColors.border,
                                      width: selected ? 1.8 : 1.0,
                                    ),
                                  ),
                                  child: InkWell(
                                    key: opt.key,
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => _store.setUiScaleMode(opt.mode),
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
                                            padding: const EdgeInsets.only(
                                              top: 2,
                                            ),
                                            child: Container(
                                              width: 19,
                                              height: 19,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: selected
                                                      ? NoriColors.teal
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
                                                        color: NoriColors.teal,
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
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: selected
                                                            ? NoriColors.tealDark
                                                            : NoriColors.text,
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
                                                            ? NoriColors
                                                                .tealLight
                                                            : const Color(
                                                                0xFFE2E8F0,
                                                              ),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(99),
                                                      ),
                                                      child: Text(
                                                        opt.badge,
                                                        style: TextStyle(
                                                          fontSize: 10,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: selected
                                                              ? NoriColors.teal
                                                              : NoriColors
                                                                  .textSub,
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
                                                    color: NoriColors.textSub,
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

                    // 2. Display & Auto-Translation Language + Face ID Toggle Card
                    NoriCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _store.bi(
                              'Ngôn ngữ hiển thị & dịch tin nhắn',
                              '表示・チャット自動翻訳言語',
                              'Display & Chat Translation Language',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: NoriColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            key: const ValueKey('sel_ui_lang'),
                            children: AppLang.values.map((l) {
                              final selected = _store.lang == l;
                              return Expanded(
                                child: Padding(
                                  padding: EdgeInsets.only(
                                    right: l == AppLang.en ? 0 : 6,
                                  ),
                                  child: InkWell(
                                    key: ValueKey('lang_opt_${l.code}'),
                                    onTap: () => _store.setLang(l),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 9,
                                        horizontal: 4,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? NoriColors.tealLight
                                            : NoriColors.phoneBg,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: selected
                                              ? NoriColors.teal
                                              : NoriColors.inputBorder,
                                          width: selected ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Text(
                                        '${l.flag} ${l.label}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: selected
                                              ? NoriColors.tealDark
                                              : NoriColors.text,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          const Divider(color: NoriColors.divider, height: 1),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _store.bi(
                                        'Đăng nhập Face ID / Vân tay',
                                        'Face ID・指紋ログイン',
                                        'Face ID & Fingerprint Sign-In',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: NoriColors.text,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      _store.isCurrentDriverBiometricEnrolled
                                          ? _store.bi(
                                              '🟢 Đã cấp quyền trên thiết bị này (${_store.enrolledBiometricLabel})',
                                              '🟢 この端末で許可済み (${_store.enrolledBiometricLabel})',
                                              '🟢 Authorized on this device (${_store.enrolledBiometricLabel})',
                                            )
                                          : (_store.hasEnrolledBiometric
                                              ? _store.bi(
                                                  '🟡 Đang liên kết: ${_store.enrolledBiometricLabel} · Bật để chuyển sang tài khoản này',
                                                  '🟡 現在のリンク先: ${_store.enrolledBiometricLabel} · オンで切り替え',
                                                  '🟡 Linked to ${_store.enrolledBiometricLabel} · Toggle ON to switch',
                                                )
                                              : _store.bi(
                                                  '⚪ Chưa cấp quyền trên thiết bị này · Bật để xác thực cảm biến',
                                                  '⚪ この端末では未設定 · オンにしてセンサー認証',
                                                  '⚪ Not authorized on this device · Toggle ON to verify sensor',
                                                )),
                                      key: const ValueKey(
                                        'lbl_drv_bio_device_status',
                                      ),
                                      style: TextStyle(
                                        fontSize: 11.4,
                                        fontWeight: FontWeight.w600,
                                        color: _store
                                                .isCurrentDriverBiometricEnrolled
                                            ? NoriColors.success
                                            : (_store.hasEnrolledBiometric
                                                ? NoriColors.warning
                                                : NoriColors.textSub),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                key: const ValueKey('tgl_face_id'),
                                value: _store.isCurrentDriverBiometricEnrolled,
                                activeThumbColor: Colors.white,
                                activeTrackColor: NoriColors.teal,
                                onChanged: _togglingBiometric
                                    ? null
                                    : _handleToggleBiometric,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 2B. Voice Readout & In-Car Speech (TTS) Settings Card
                    NoriCard(
                      key: const ValueKey('crd_drv_tts_settings'),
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
                                      _store.bi(
                                        '🗣️ Đọc giọng nói câu Chat & Giao tiếp trên xe',
                                        '🗣️ チャット音声読み上げ・車内会話',
                                        '🗣️ Voice Readout & In-Car Speech',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 13.8,
                                        fontWeight: FontWeight.w800,
                                        color: NoriColors.tealDark,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      _store.bi(
                                        'Chọn câu Tiếng Việt/Anh nhưng Khách là người Nhật → tự dịch & phát giọng Tiếng Nhật cho khách nghe trên xe (và ngược lại)',
                                        '定型文や入力文をお客様の言語（日本語・英語・ベトナム語）へ自動翻訳して音声で伝えます',
                                        'Select phrases in VI/EN and automatically speak aloud in the passenger\'s language (JA/EN/VI) in the car',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 11.4,
                                        color: NoriColors.textSub,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                key: const ValueKey('tgl_drv_tts_enabled'),
                                value: _store.ttsEnabled,
                                activeThumbColor: Colors.white,
                                activeTrackColor: NoriColors.teal,
                                onChanged: _store.setTtsEnabled,
                              ),
                            ],
                          ),
                          if (_store.ttsEnabled) ...[
                            const SizedBox(height: 10),
                            const Divider(color: NoriColors.divider, height: 1),
                            const SizedBox(height: 10),
                            Text(
                              _store.bi(
                                'Ngôn ngữ giọng đọc (ô nhập & câu chat nhanh)',
                                '読み上げ音声の言語（入力欄・定型文）',
                                'Spoken Voice Language (Input & Quick Prompts)',
                              ),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: NoriColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              key: const ValueKey('sel_drv_tts_voice_mode'),
                              initialValue: _store.ttsVoiceMode,
                              isExpanded: true,
                              items: [
                                DropdownMenuItem(
                                  value: 'auto',
                                  child: Text(
                                    _store.bi(
                                      '🔄 Tự động theo ngôn ngữ Khách trên xe (VI ⇄ JA ⇄ EN)',
                                      '🔄 お客様の言語へ自動翻訳して読み上げ (VI ⇄ JA ⇄ EN)',
                                      '🔄 Auto-translate to Passenger Language (VI ⇄ JA ⇄ EN)',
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
                                    _store.bi(
                                      '📱 Đọc theo ngôn ngữ hiển thị App (${_store.lang.code.toUpperCase()})',
                                      '📱 アプリ表示言語で読み上げ (${_store.lang.code.toUpperCase()})',
                                      '📱 Same as App Display Language (${_store.lang.code.toUpperCase()})',
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.8,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'ja',
                                  child: Text(
                                    _store.bi(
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
                                    _store.bi(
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
                                DropdownMenuItem(
                                  value: 'vi',
                                  child: Text(
                                    _store.bi(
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
                              ],
                              onChanged: (val) {
                                if (val != null) _store.setTtsVoiceMode(val);
                              },
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      (
                                        0.85,
                                        _store.bi(
                                          'Chậm rõ',
                                          'ゆっくり',
                                          'Clear 0.85x',
                                        ),
                                      ),
                                      (
                                        1.0,
                                        _store.bi(
                                          'Chuẩn 1.0x',
                                          '標準 1.0x',
                                          'Normal 1.0x',
                                        ),
                                      ),
                                      (
                                        1.15,
                                        _store.bi(
                                          'Nhanh',
                                          '速め',
                                          'Fast 1.15x',
                                        ),
                                      ),
                                    ].map((opt) {
                                      final active =
                                          (_store.ttsSpeechRate - opt.$1).abs() <
                                              0.05;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(8),
                                        onTap: () =>
                                            _store.setTtsSpeechRate(opt.$1),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: active
                                                ? NoriColors.tealLight
                                                : NoriColors.phoneBg,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: active
                                                  ? NoriColors.teal
                                                  : NoriColors.inputBorder,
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
                                                  ? NoriColors.tealDark
                                                  : NoriColors.textSub,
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
                                    key: const ValueKey('btn_drv_tts_test'),
                                    onPressed: () {
                                      final bk = _store.activeBooking;
                                      final roomId =
                                          _store.resolveRoomIdForBooking(bk.id);
                                      final target =
                                          _store.resolveComposerTtsLang(
                                        roomId: roomId,
                                        isAdminRoom: false,
                                        booking: bk,
                                        passengerHint: bk.passenger,
                                      );
                                      _store.speakChatPhrase(
                                        rawText: _store.bi(
                                          'Xin mời quý khách thắt dây an toàn, chúng ta bắt đầu xuất phát ạ.',
                                          'シートベルトをお締めください。それでは出発いたします。',
                                          'Please fasten your seatbelt; we are departing now.',
                                        ),
                                        targetLang: target,
                                        sourceKey: 'settings_test',
                                        exactTrilingual: const {
                                          'vi':
                                              'Xin mời quý khách thắt dây an toàn, chúng ta bắt đầu xuất phát ạ.',
                                          'ja':
                                              'シートベルトをお締めください。それでは出発いたします。',
                                          'en':
                                              'Please fasten your seatbelt; we are departing now.',
                                        },
                                      );
                                    },
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      foregroundColor: NoriColors.tealDark,
                                      side: const BorderSide(
                                        color: NoriColors.tealBorder,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    icon: Icon(
                                      _store.isTtsSpeaking &&
                                              _store.activeTtsSourceKey ==
                                                  'settings_test'
                                          ? Icons.stop_circle_outlined
                                          : Icons.volume_up_rounded,
                                      size: 15,
                                    ),
                                    label: Text(
                                      _store.isTtsSpeaking &&
                                              _store.activeTtsSourceKey ==
                                                  'settings_test'
                                          ? _store.bi('Dừng', '停止', 'Stop')
                                          : _store.bi('Nghe thử', '試聴', 'Test'),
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
                            const Divider(color: NoriColors.divider, height: 1),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    _store.bi(
                                      'Tự động đọc ngay khi chọn câu chat nhanh',
                                      '定型文を選択したら自動で読み上げる',
                                      'Auto-speak immediately when selecting quick phrase',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 12.6,
                                      fontWeight: FontWeight.w600,
                                      color: NoriColors.text,
                                    ),
                                  ),
                                ),
                                Switch(
                                  key: const ValueKey(
                                    'tgl_drv_tts_auto_select',
                                  ),
                                  value: _store.ttsAutoSpeakQuickSelect,
                                  activeThumbColor: Colors.white,
                                  activeTrackColor: NoriColors.teal,
                                  onChanged: _store.setTtsAutoSpeakQuickSelect,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // 3. Change Password Card (Email OTP + Live Password Rules)
                    NoriCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            _store.bi(
                              '🔐 Đổi mật khẩu',
                              '🔐 パスワード変更',
                              '🔐 Change Password',
                            ),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: NoriColors.tealDark,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${_store.bi('Email xác thực', '登録メールアドレス', 'Registered Email')} *',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: NoriColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('inp_account_email'),
                                  controller: _emailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  maxLength: 100,
                                  onChanged: (_) {
                                    setState(() {
                                      _emailTouched = true;
                                      _remoteEmailDupCode = null;
                                    });
                                    _scheduleRemoteEmailCheck();
                                  },
                                  decoration: InputDecoration(
                                    counterText: '',
                                    hintText: 'hung.driver@nori-car.vn',
                                    errorText: _emailInlineError(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                height: 38,
                                child: FilledButton(
                                  key: const ValueKey('btn_send_pw_otp'),
                                  onPressed: _handleSendOtp,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: NoriColors.teal,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  child: Text(
                                    _store.bi('Gửi mã', 'コード送信', 'Send Code'),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_otpSentHint != null) ...[
                            const SizedBox(height: 8),
                            NoriAlertBanner(
                              tone: NoriAlertTone.ok,
                              text: _otpSentHint!,
                            ),
                          ],
                          const SizedBox(height: 10),
                          Text(
                            _store.bi(
                              'Mã xác thực (6 số)',
                              '認証コード（6桁）',
                              'OTP Code (6 digits)',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: NoriColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            key: const ValueKey('inp_email_otp'),
                            controller: _otpCtrl,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            onChanged: (_) => setState(() {
                              _otpTouched = true;
                            }),
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: '682419 / 123456',
                              errorText: _otpInlineError(),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _store.bi(
                              'Mật khẩu mới',
                              '新しいパスワード',
                              'New Password',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: NoriColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 5),
                          TextField(
                            key: const ValueKey('inp_new_password'),
                            controller: _newPwCtrl,
                            obscureText: _obscurePw,
                            maxLength: 64,
                            onChanged: (_) => setState(() {
                              _newPwTouched = true;
                            }),
                            decoration: InputDecoration(
                              counterText: '',
                              errorText: _newPwInlineError(),
                              hintText: _store.bi(
                                '8–64 ký tự (chữ + số, không khoảng trắng)',
                                '英数字8〜64文字（空白不可）',
                                '8–64 chars (letters + numbers, no spaces)',
                              ),
                              suffixIcon: IconButton(
                                onPressed: () {
                                  setState(() => _obscurePw = !_obscurePw);
                                },
                                icon: Icon(
                                  _obscurePw
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 19,
                                  color: NoriColors.textSub,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 7),
                          PasswordRulesPills(
                            password: _newPwCtrl.text,
                            lang: _store.lang,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 4. Back & Save Settings Buttons
                    Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton(
                              key: const ValueKey('btn_back_prev'),
                              onPressed: () => _store.navigateTo(
                                _store.previousMainScreenId,
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: NoriColors.text,
                                side: const BorderSide(
                                  color: NoriColors.border,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                _store.bi('← Quay lại', '← 戻る', '← Back'),
                                style: const TextStyle(
                                  fontSize: 13.5,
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
                            child: FilledButton(
                              key: const ValueKey('btn_save_settings'),
                              onPressed: _handleSave,
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriColors.teal,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                _store.bi(
                                  '💾 Lưu cài đặt',
                                  '💾 設定を保存',
                                  '💾 Save Settings',
                                ),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 5. App Version Check + Reset Demo Data & Sign Out Buttons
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
                                _store.bi(
                                  '📱 NORI Partner · v1.0.12 (Build 13)',
                                  '📱 NORI Partner · v1.0.12 (Build 13)',
                                  '📱 NORI Partner · v1.0.12 (Build 13)',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: NoriColors.text,
                                ),
                              ),
                              TextButton(
                                key: const ValueKey('btn_drv_check_version'),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                onPressed: _checkingVersion
                                    ? null
                                    : _handleCheckVersion,
                                child: Text(
                                  _store.bi(
                                    'Kiểm tra cập nhật',
                                    '更新を確認',
                                    'Check Update',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: NoriColors.tealDark,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_versionStatusText != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              _versionStatusText!,
                              key: const ValueKey('lbl_drv_version_status'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: NoriColors.tealDark,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 40,
                      child: OutlinedButton(
                        key: const ValueKey('btn_logout_drv'),
                        onPressed: _store.signOut,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: NoriColors.danger,
                          side: const BorderSide(color: NoriColors.danger),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: Text(
                          _store.bi(
                            '🚪 Đăng xuất',
                            '🚪 ログアウト',
                            '🚪 Sign Out',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        NoriDriverBottomNav(store: _store),
      ],
    );
  }
}
