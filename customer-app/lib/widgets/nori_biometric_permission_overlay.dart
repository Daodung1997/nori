import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../state/customer_store.dart';

/// Post-first-login Biometric Permission & Device Binding Overlay for Customer App.
/// Appears once after password login when the active account has not yet enrolled
/// Face ID / Fingerprint on this device.
class NoriBiometricPermissionOverlay extends StatefulWidget {
  const NoriBiometricPermissionOverlay({super.key});

  @override
  State<NoriBiometricPermissionOverlay> createState() =>
      _NoriBiometricPermissionOverlayState();
}

class _NoriBiometricPermissionOverlayState
    extends State<NoriBiometricPermissionOverlay> {
  bool _authorizing = false;
  String? _errorMsg;

  Future<void> _handleEnable(CustomerStore store) async {
    if (_authorizing) return;
    setState(() {
      _authorizing = true;
      _errorMsg = null;
    });
    final err = await store.enrollBiometricForCurrentUser();
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _authorizing = false;
        _errorMsg = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    if (!store.showPostLoginBiometricPrompt) {
      return const SizedBox.shrink();
    }
    final lang = store.lang;
    final user = store.currentUser;
    final maskedIdent = CustomerStore.maskIdentifier(
      user.phone.isNotEmpty ? user.phone : user.email,
    );
    final isSwitchingAccount =
        store.hasEnrolledBiometric && !store.isCurrentAccountBiometricEnrolled;

    return Material(
      color: const Color(0x780F172A),
      child: SafeArea(
        child: Align(
          alignment: Alignment.center,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Container(
                key: const Key('dlg_cus_bio_permission'),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: NoriTheme.primaryBorder),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x450F172A),
                      blurRadius: 30,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: NoriTheme.primaryLight,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: NoriTheme.primaryBorder),
                          ),
                          child: const CustomPaint(
                            size: Size(25, 25),
                            painter: _OverlayFaceIdPainter(
                              color: NoriTheme.primaryDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: NoriTheme.primaryLight,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: NoriTheme.primaryBorder),
                          ),
                          child: const CustomPaint(
                            size: Size(25, 25),
                            painter: _OverlayFingerprintPainter(
                              color: NoriTheme.primaryDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isSwitchingAccount
                          ? bi(
                              lang,
                              'Chuyển liên kết Face ID & Vân tay?',
                              '生体認証アカウントを切り替えますか？',
                              'Switch Face ID & Fingerprint Account?',
                            )
                          : bi(
                              lang,
                              'Cấp quyền đăng nhập Face ID & Vân tay?',
                              'Face ID・指紋ログインを有効にしますか？',
                              'Enable Face ID & Fingerprint Sign-In?',
                            ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: NoriTheme.primaryLight,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: NoriTheme.primaryBorder),
                        ),
                        child: Text(
                          '${user.name} · $maskedIdent',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.primaryDark,
                          ),
                        ),
                      ),
                    ),
                    if (isSwitchingAccount) ...[
                      const SizedBox(height: 6),
                      Text(
                        bi(
                          lang,
                          'Thiết bị đang liên kết: ${store.enrolledBiometricLabel}',
                          '現在のリンク先: ${store.enrolledBiometricLabel}',
                          'Currently linked: ${store.enrolledBiometricLabel}',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11.2,
                          fontWeight: FontWeight.w600,
                          color: NoriTheme.warning,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      bi(
                        lang,
                        'Cấp quyền cảm biến sinh trắc học của thiết bị để mở khóa nhanh 1 chạm cho những lần đăng nhập sau mà không cần nhập lại mật khẩu. Bạn có thể bật/tắt bất cứ lúc nào trong ⚙️ Cài đặt.',
                        '端末の生体認証センサーを許可すると、次回からパスワード入力なしでワンタップログインできます。⚙️ 設定からいつでも変更可能です。',
                        'Authorize your device biometric sensor for one-tap sign-in next time without re-entering your password. Manage anytime in ⚙️ Settings.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.2,
                        height: 1.42,
                        color: NoriTheme.textSub,
                      ),
                    ),
                    if (_errorMsg != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: NoriTheme.warningLight,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: NoriTheme.warningBorder),
                        ),
                        child: Text(
                          _errorMsg!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11.8,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 42,
                            child: OutlinedButton(
                              key: const Key('btn_bio_prompt_later'),
                              onPressed: _authorizing
                                  ? null
                                  : store.dismissPostLoginBiometricPrompt,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: NoriTheme.textSub,
                                side: const BorderSide(color: NoriTheme.border),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              child: Text(
                                bi(lang, 'Để sau', 'あとで', 'Not now'),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 42,
                            child: FilledButton(
                              key: const Key('btn_bio_prompt_enable'),
                              onPressed: _authorizing
                                  ? null
                                  : () => _handleEnable(store),
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriTheme.primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              child: _authorizing
                                  ? const SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      bi(
                                        lang,
                                        'Cấp quyền & Kích hoạt',
                                        '許可して有効化',
                                        'Authorize & Enable',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverlayFaceIdPainter extends CustomPainter {
  const _OverlayFaceIdPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.85
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final c = w * 0.24;
    final r = w * 0.12;
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.08, c)
        ..lineTo(w * 0.08, w * 0.08 + r)
        ..quadraticBezierTo(w * 0.08, w * 0.08, w * 0.08 + r, w * 0.08)
        ..lineTo(c, w * 0.08),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w - c, w * 0.08)
        ..lineTo(w * 0.92 - r, w * 0.08)
        ..quadraticBezierTo(w * 0.92, w * 0.08, w * 0.92, w * 0.08 + r)
        ..lineTo(w * 0.92, c),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.08, h - c)
        ..lineTo(w * 0.08, h * 0.92 - r)
        ..quadraticBezierTo(w * 0.08, h * 0.92, w * 0.08 + r, h * 0.92)
        ..lineTo(c, h * 0.92),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w - c, h * 0.92)
        ..lineTo(w * 0.92 - r, h * 0.92)
        ..quadraticBezierTo(w * 0.92, h * 0.92, w * 0.92, h * 0.92 - r)
        ..lineTo(w * 0.92, h - c),
      stroke,
    );

    canvas.drawLine(Offset(w * 0.35, h * 0.36), Offset(w * 0.35, h * 0.43), stroke);
    canvas.drawLine(Offset(w * 0.65, h * 0.36), Offset(w * 0.65, h * 0.43), stroke);
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.50, h * 0.37)
        ..lineTo(w * 0.50, h * 0.53)
        ..lineTo(w * 0.45, h * 0.53),
      stroke,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.61),
        width: w * 0.34,
        height: h * 0.22,
      ),
      0.18,
      math.pi - 0.36,
      false,
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _OverlayFaceIdPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _OverlayFingerprintPainter extends CustomPainter {
  const _OverlayFingerprintPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.52),
        width: w * 0.78,
        height: h * 0.80,
      ),
      -math.pi * 0.85,
      math.pi * 0.70,
      false,
      stroke,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.54),
        width: w * 0.54,
        height: h * 0.58,
      ),
      -math.pi * 0.92,
      math.pi * 1.12,
      false,
      stroke,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w * 0.50, h * 0.56),
        width: w * 0.30,
        height: h * 0.36,
      ),
      -math.pi * 0.95,
      math.pi * 1.35,
      false,
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.50, h * 0.48)
        ..quadraticBezierTo(w * 0.52, h * 0.72, w * 0.43, h * 0.88),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _OverlayFingerprintPainter oldDelegate) =>
      oldDelegate.color != color;
}
