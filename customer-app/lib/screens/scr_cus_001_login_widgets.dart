part of 'scr_cus_001_login.dart';

class _CustomerBiometricPill extends StatelessWidget {
  const _CustomerBiometricPill({
    required this.buttonKey,
    required this.enabled,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Key buttonKey;
  final bool enabled;
  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bgColor = enabled
        ? const Color(0xFFDBEAFE).withValues(alpha: 0.72)
        : NoriTheme.pillBg;
    final borderColor =
        enabled ? const Color(0xFF93C5FD) : NoriTheme.border;
    final fgColor = enabled ? NoriTheme.primaryDark : NoriTheme.textSub;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        key: buttonKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w700,
                    color: fgColor,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerBiometricScanSheet extends StatefulWidget {
  const _CustomerBiometricScanSheet({
    required this.store,
    required this.isFingerprint,
  });

  final CustomerStore store;
  final bool isFingerprint;

  @override
  State<_CustomerBiometricScanSheet> createState() =>
      _CustomerBiometricScanSheetState();
}

class _CustomerBiometricScanSheetState
    extends State<_CustomerBiometricScanSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  bool _verified = false;
  bool _cancelled = false;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
    unawaited(_runVerification());
  }

  Future<void> _runVerification() async {
    final results = await Future.wait<dynamic>([
      widget.store.authenticateBiometric(
        isFingerprint: widget.isFingerprint,
        skipPlatformPrompt: true,
      ),
      Future<void>.delayed(const Duration(milliseconds: 520)),
    ]);
    if (!mounted || _cancelled) return;
    final outcome = results.first as AuthOutcome;
    if (outcome.ok) {
      setState(() => _verified = true);
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }
    if (!mounted || _cancelled) return;
    Navigator.of(context).pop(outcome);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.store.lang;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x400F172A),
                    blurRadius: 28,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedBuilder(
                    animation: _pulseCtrl,
                    builder: (context, _) {
                      final scale = 0.94 + (_pulseCtrl.value * 0.10);
                      return Transform.scale(
                        scale: _verified ? 1.0 : scale,
                        child: Container(
                          width: 68,
                          height: 68,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _verified
                                ? NoriTheme.successLight
                                : const Color(0xFFDBEAFE),
                            border: Border.all(
                              color: _verified
                                  ? NoriTheme.successBorder
                                  : const Color(0xFF93C5FD),
                              width: 1.6,
                            ),
                          ),
                          child: _verified
                              ? const CustomPaint(
                                  size: Size(32, 32),
                                  painter: _CheckVectorPainter(
                                    color: NoriTheme.success,
                                  ),
                                )
                              : (widget.isFingerprint
                                  ? const CustomPaint(
                                      size: Size(34, 34),
                                      painter: _FingerprintVectorPainter(
                                        color: NoriTheme.primaryDark,
                                      ),
                                    )
                                  : const CustomPaint(
                                      size: Size(34, 34),
                                      painter: _FaceIdVectorPainter(
                                        color: NoriTheme.primaryDark,
                                      ),
                                    )),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _verified
                        ? bi(
                            lang,
                            'Xác thực thành công',
                            '認証が完了しました',
                            'Authenticated',
                          )
                        : (widget.isFingerprint
                            ? bi(
                                lang,
                                'Xác thực Vân tay',
                                '指紋認証（Touch ID）',
                                'Touch ID Verification',
                              )
                            : bi(
                                lang,
                                'Xác thực Face ID',
                                '顔認証（Face ID）',
                                'Face ID Verification',
                              )),
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.store.enrolledBiometricLabel,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: NoriTheme.primaryDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    bi(
                      lang,
                      'Đang xác thực & đồng bộ lịch xe ngày hôm nay...',
                      '生体認証と本日の配車データを同期しています...',
                      'Verifying & syncing today\'s trip schedule...',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: NoriTheme.textSub,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextButton(
                    onPressed: () {
                      _cancelled = true;
                      Navigator.of(context).pop(null);
                    },
                    child: Text(
                      bi(lang, 'Hủy', 'キャンセル', 'Cancel'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: NoriTheme.textSub,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomerBiometricSetupGuideSheet extends StatelessWidget {
  const _CustomerBiometricSetupGuideSheet({
    required this.store,
    required this.isFingerprint,
  });

  final CustomerStore store;
  final bool isFingerprint;

  @override
  Widget build(BuildContext context) {
    final lang = store.lang;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Container(
              key: const Key('dlg_cus_bio_setup_guide'),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x400F172A),
                    blurRadius: 28,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: NoriTheme.primaryLight,
                        shape: BoxShape.circle,
                        border: Border.all(color: NoriTheme.primaryBorder),
                      ),
                      child: CustomPaint(
                        size: const Size(28, 28),
                        painter: isFingerprint
                            ? const _FingerprintVectorPainter(
                                color: NoriTheme.primaryDark,
                              )
                            : const _FaceIdVectorPainter(
                                color: NoriTheme.primaryDark,
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    bi(
                      lang,
                      'Chưa thiết lập trên thiết bị này',
                      'この端末では生体認証が未設定です',
                      'Not Set Up on This Device Yet',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16.2,
                      fontWeight: FontWeight.w800,
                      color: NoriTheme.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    bi(
                      lang,
                      'Để bảo mật, ứng dụng không mặc định gán tài khoản sinh trắc học trước khi bạn cấp quyền. Vui lòng thực hiện 2 bước chuẩn sau:',
                      'セキュリティ保護のため、初回許可なしにアカウントは紐付けられません。以下の手順で設定してください：',
                      'For your security, no account is pre-bound before explicit authorization. Please follow 2 quick steps:',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.1,
                      height: 1.4,
                      color: NoriTheme.textSub,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bi(
                            lang,
                            '① Đăng nhập lần đầu bằng Số điện thoại / Email & Mật khẩu.',
                            '① 初回は電話番号／メールとパスワードでログインします。',
                            '① Sign in once with your Phone / Email & Password.',
                          ),
                          style: const TextStyle(
                            fontSize: 12.1,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.text,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          bi(
                            lang,
                            '② Bấm «Cấp quyền & Kích hoạt» trên thông báo sau khi vào trang chủ, hoặc bật trong ⚙️ Cài đặt tài khoản.',
                            '② ログイン直後の許可ポップアップ、または ⚙️ アカウント設定から有効化します。',
                            '② Tap "Authorize & Enable" on the post-login prompt, or toggle it on anytime in ⚙️ Account Settings.',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.38,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 42,
                    child: FilledButton(
                      key: const Key('btn_bio_guide_close'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: NoriTheme.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      child: Text(
                        bi(
                          lang,
                          'Đã hiểu — Đăng nhập bằng mật khẩu',
                          '了解 · パスワードでログイン',
                          'Got it — Sign in with password',
                        ),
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
        ),
      ),
    );
  }
}

class _UserOutlineVectorPainter extends CustomPainter {
  const _UserOutlineVectorPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawCircle(Offset(w * 0.50, h * 0.33), w * 0.19, stroke);
    final shoulders = Path()
      ..moveTo(w * 0.17, h * 0.85)
      ..quadraticBezierTo(w * 0.19, h * 0.61, w * 0.50, h * 0.61)
      ..quadraticBezierTo(w * 0.81, h * 0.61, w * 0.83, h * 0.85);
    canvas.drawPath(shoulders, stroke);
  }

  @override
  bool shouldRepaint(covariant _UserOutlineVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _LockOutlineVectorPainter extends CustomPainter {
  const _LockOutlineVectorPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final body = RRect.fromLTRBR(
      w * 0.20,
      h * 0.45,
      w * 0.80,
      h * 0.86,
      Radius.circular(w * 0.11),
    );
    canvas.drawRRect(body, stroke);

    final shackle = Path()
      ..moveTo(w * 0.32, h * 0.45)
      ..lineTo(w * 0.32, h * 0.31)
      ..arcToPoint(
        Offset(w * 0.68, h * 0.31),
        radius: Radius.circular(w * 0.18),
      )
      ..lineTo(w * 0.68, h * 0.45);
    canvas.drawPath(shackle, stroke);

    canvas.drawLine(
      Offset(w * 0.50, h * 0.61),
      Offset(w * 0.50, h * 0.71),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _LockOutlineVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _EyeVectorPainter extends CustomPainter {
  const _EyeVectorPainter({required this.color, required this.crossed});
  final Color color;
  final bool crossed;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final eye = Path()
      ..moveTo(w * 0.10, h * 0.50)
      ..quadraticBezierTo(w * 0.50, h * 0.16, w * 0.90, h * 0.50)
      ..quadraticBezierTo(w * 0.50, h * 0.84, w * 0.10, h * 0.50);
    canvas.drawPath(eye, stroke);
    canvas.drawCircle(Offset(w * 0.50, h * 0.50), w * 0.13, stroke);

    if (crossed) {
      canvas.drawLine(
        Offset(w * 0.18, h * 0.82),
        Offset(w * 0.82, h * 0.18),
        stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EyeVectorPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.crossed != crossed;
}

class _LoginArrowVectorPainter extends CustomPainter {
  const _LoginArrowVectorPainter({required this.color});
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

    final door = Path()
      ..moveTo(w * 0.56, h * 0.16)
      ..lineTo(w * 0.78, h * 0.16)
      ..quadraticBezierTo(w * 0.86, h * 0.16, w * 0.86, h * 0.24)
      ..lineTo(w * 0.86, h * 0.76)
      ..quadraticBezierTo(w * 0.86, h * 0.84, w * 0.78, h * 0.84)
      ..lineTo(w * 0.56, h * 0.84);
    canvas.drawPath(door, stroke);

    canvas.drawLine(
      Offset(w * 0.14, h * 0.50),
      Offset(w * 0.64, h * 0.50),
      stroke,
    );
    final head = Path()
      ..moveTo(w * 0.46, h * 0.32)
      ..lineTo(w * 0.64, h * 0.50)
      ..lineTo(w * 0.46, h * 0.68);
    canvas.drawPath(head, stroke);
  }

  @override
  bool shouldRepaint(covariant _LoginArrowVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _FaceIdVectorPainter extends CustomPainter {
  const _FaceIdVectorPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final pad = w * 0.08;
    final arm = w * 0.25;
    final r = w * 0.14;

    final brackets = Path()
      ..moveTo(pad, pad + arm)
      ..lineTo(pad, pad + r)
      ..quadraticBezierTo(pad, pad, pad + r, pad)
      ..lineTo(pad + arm, pad)
      ..moveTo(w - pad - arm, pad)
      ..lineTo(w - pad - r, pad)
      ..quadraticBezierTo(w - pad, pad, w - pad, pad + r)
      ..lineTo(w - pad, pad + arm)
      ..moveTo(w - pad, h - pad - arm)
      ..lineTo(w - pad, h - pad - r)
      ..quadraticBezierTo(w - pad, h - pad, w - pad - r, h - pad)
      ..lineTo(w - pad - arm, h - pad)
      ..moveTo(pad + arm, h - pad)
      ..lineTo(pad + r, h - pad)
      ..quadraticBezierTo(pad, h - pad, pad, h - pad - r)
      ..lineTo(pad, h - pad - arm);
    canvas.drawPath(brackets, stroke);

    canvas.drawLine(
      Offset(w * 0.35, h * 0.34),
      Offset(w * 0.35, h * 0.43),
      stroke,
    );
    canvas.drawLine(
      Offset(w * 0.65, h * 0.34),
      Offset(w * 0.65, h * 0.43),
      stroke,
    );

    final nose = Path()
      ..moveTo(w * 0.50, h * 0.36)
      ..lineTo(w * 0.50, h * 0.52)
      ..lineTo(w * 0.45, h * 0.52);
    canvas.drawPath(nose, stroke);

    final smile = Path()
      ..moveTo(w * 0.36, h * 0.64)
      ..quadraticBezierTo(w * 0.50, h * 0.74, w * 0.64, h * 0.64);
    canvas.drawPath(smile, stroke);
  }

  @override
  bool shouldRepaint(covariant _FaceIdVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _FingerprintVectorPainter extends CustomPainter {
  const _FingerprintVectorPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final center = Offset(w * 0.50, h * 0.50);

    // Outer canopy ridge
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: w * 0.39),
      -math.pi * 0.82,
      math.pi * 0.64,
      false,
      stroke,
    );

    // Mid-outer left & right ridges
    final midLeft = Path()
      ..moveTo(w * 0.21, h * 0.56)
      ..quadraticBezierTo(w * 0.20, h * 0.24, w * 0.50, h * 0.22)
      ..quadraticBezierTo(w * 0.80, h * 0.24, w * 0.79, h * 0.62);
    canvas.drawPath(midLeft, stroke);

    final lowerFlankLeft = Path()
      ..moveTo(w * 0.22, h * 0.70)
      ..quadraticBezierTo(w * 0.21, h * 0.80, w * 0.18, h * 0.86);
    canvas.drawPath(lowerFlankLeft, stroke);

    // Inner biometric arch
    final innerArch = Path()
      ..moveTo(w * 0.32, h * 0.84)
      ..lineTo(w * 0.34, h * 0.52)
      ..arcToPoint(
        Offset(w * 0.66, h * 0.52),
        radius: Radius.circular(w * 0.16),
      )
      ..quadraticBezierTo(w * 0.66, h * 0.74, w * 0.62, h * 0.88);
    canvas.drawPath(innerArch, stroke);

    // Core fingerprint ridge
    final core = Path()
      ..moveTo(w * 0.50, h * 0.48)
      ..quadraticBezierTo(w * 0.50, h * 0.72, w * 0.46, h * 0.90);
    canvas.drawPath(core, stroke);
  }

  @override
  bool shouldRepaint(covariant _FingerprintVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ShieldCheckVectorPainter extends CustomPainter {
  const _ShieldCheckVectorPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final shield = Path()
      ..moveTo(w * 0.50, h * 0.08)
      ..lineTo(w * 0.86, h * 0.22)
      ..lineTo(w * 0.86, h * 0.50)
      ..quadraticBezierTo(w * 0.86, h * 0.78, w * 0.50, h * 0.92)
      ..quadraticBezierTo(w * 0.14, h * 0.78, w * 0.14, h * 0.50)
      ..lineTo(w * 0.14, h * 0.22)
      ..close();
    canvas.drawPath(shield, stroke);

    final check = Path()
      ..moveTo(w * 0.34, h * 0.51)
      ..lineTo(w * 0.46, h * 0.63)
      ..lineTo(w * 0.68, h * 0.39);
    canvas.drawPath(check, stroke);
  }

  @override
  bool shouldRepaint(covariant _ShieldCheckVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _CheckVectorPainter extends CustomPainter {
  const _CheckVectorPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(w * 0.20, h * 0.53)
      ..lineTo(w * 0.42, h * 0.75)
      ..lineTo(w * 0.80, h * 0.29);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _CheckVectorPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DemoAccountChip extends StatelessWidget {
  const _DemoAccountChip({
    required this.tileKey,
    required this.badgeText,
    required this.titleText,
    required this.ruleText,
    required this.accentBg,
    required this.accentBorder,
    required this.accentText,
    required this.onTap,
  });

  final Key tileKey;
  final String badgeText;
  final String titleText;
  final String ruleText;
  final Color accentBg;
  final Color accentBorder;
  final Color accentText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: tileKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: accentBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      titleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: accentBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.2,
                        fontWeight: FontWeight.w800,
                        color: accentText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2.5),
              Text(
                ruleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.9,
                  fontWeight: FontWeight.w600,
                  color: NoriTheme.textSub,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
