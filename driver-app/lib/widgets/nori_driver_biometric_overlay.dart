import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/theme/nori_driver_theme.dart';
import '../state/driver_store.dart';

/// Post-first-login Biometric Permission & Device Binding Overlay for Driver App.
class NoriDriverBiometricOverlay extends StatefulWidget {
  const NoriDriverBiometricOverlay({super.key, required this.store});

  final DriverStore store;

  @override
  State<NoriDriverBiometricOverlay> createState() =>
      _NoriDriverBiometricOverlayState();
}

class _NoriDriverBiometricOverlayState
    extends State<NoriDriverBiometricOverlay> {
  bool _authorizing = false;
  String? _errorMsg;

  DriverStore get _store => widget.store;

  Future<void> _handleEnable() async {
    if (_authorizing) return;
    setState(() {
      _authorizing = true;
      _errorMsg = null;
    });
    final err = await _store.enrollBiometricForCurrentDriver();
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
    if (!_store.showPostLoginBiometricPrompt) {
      return const SizedBox.shrink();
    }
    final drv = _store.currentDriver;
    final maskedIdent = DriverStore.maskIdentifier(
      drv.phone.isNotEmpty ? drv.phone : drv.email,
    );
    final isSwitchingDriver =
        _store.hasEnrolledBiometric && !_store.isCurrentDriverBiometricEnrolled;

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
                key: const ValueKey('dlg_drv_bio_permission'),
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: NoriColors.tealBorder),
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
                            color: NoriColors.tealLight,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: NoriColors.tealBorder),
                          ),
                          child: const CustomPaint(
                            size: Size(25, 25),
                            painter: _DrvOverlayFaceIdPainter(
                              color: NoriColors.tealDark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 48,
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: NoriColors.tealLight,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: NoriColors.tealBorder),
                          ),
                          child: const CustomPaint(
                            size: Size(25, 25),
                            painter: _DrvOverlayFingerprintPainter(
                              color: NoriColors.tealDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isSwitchingDriver
                          ? _store.bi(
                              'Chuyển liên kết Face ID & Vân tay?',
                              '生体認証ドライバーを切り替えますか？',
                              'Switch Face ID & Fingerprint Driver?',
                            )
                          : _store.bi(
                              'Cấp quyền đăng nhập Face ID & Vân tay?',
                              'Face ID・指紋ログインを有効にしますか？',
                              'Enable Face ID & Fingerprint Sign-In?',
                            ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: NoriColors.text,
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
                          color: NoriColors.tealLight,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: NoriColors.tealBorder),
                        ),
                        child: Text(
                          '${drv.name} · $maskedIdent',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: NoriColors.tealDark,
                          ),
                        ),
                      ),
                    ),
                    if (isSwitchingDriver) ...[
                      const SizedBox(height: 6),
                      Text(
                        _store.bi(
                          'Thiết bị đang liên kết: ${_store.enrolledBiometricLabel}',
                          '現在のリンク先: ${_store.enrolledBiometricLabel}',
                          'Currently linked: ${_store.enrolledBiometricLabel}',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11.2,
                          fontWeight: FontWeight.w600,
                          color: NoriColors.warning,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      _store.bi(
                        'Cấp quyền cảm biến sinh trắc học của thiết bị để nhận ca làm việc 1 chạm cho những lần đăng nhập sau mà không cần nhập lại mật khẩu. Bạn có thể bật/tắt bất cứ lúc nào trong ⚙️ Cài đặt.',
                        '端末の生体認証センサーを許可すると、次回からパスワード入力なしで乗務ログインできます。⚙️ 設定からいつでも変更可能です。',
                        'Authorize your device biometric sensor for one-tap shift sign-in next time without re-entering your password. Manage anytime in ⚙️ Settings.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.2,
                        height: 1.42,
                        color: NoriColors.textSub,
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
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFFCD34D)),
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
                              key: const ValueKey('btn_drv_bio_prompt_later'),
                              onPressed: _authorizing
                                  ? null
                                  : _store.dismissPostLoginBiometricPrompt,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: NoriColors.textSub,
                                side: const BorderSide(
                                  color: NoriColors.inputBorder,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              child: Text(
                                _store.bi('Để sau', 'あとで', 'Not now'),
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
                              key: const ValueKey('btn_drv_bio_prompt_enable'),
                              onPressed: _authorizing ? null : _handleEnable,
                              style: FilledButton.styleFrom(
                                backgroundColor: NoriColors.teal,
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
                                      _store.bi(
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

class _DrvOverlayFaceIdPainter extends CustomPainter {
  const _DrvOverlayFaceIdPainter({required this.color});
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
  bool shouldRepaint(covariant _DrvOverlayFaceIdPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DrvOverlayFingerprintPainter extends CustomPainter {
  const _DrvOverlayFingerprintPainter({required this.color});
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
  bool shouldRepaint(covariant _DrvOverlayFingerprintPainter oldDelegate) =>
      oldDelegate.color != color;
}
