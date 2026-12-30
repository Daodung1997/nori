import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../services/nori_api_client.dart';

/// Branded Welcome & Session-Verification Splash Screen for **NORI Booking** (`customer-app`).
/// Displayed on launch while checking stored JWT / Refresh Token validity and daily boundary
/// so the app routes directly to either Home (`SCR_CUS_005`) or Login (`SCR_CUS_001`)
/// without ever flashing Login first and jumping abruptly.
class NoriCustomerStartupSplash extends StatefulWidget {
  const NoriCustomerStartupSplash({
    super.key,
    required this.lang,
    required this.stage,
  });

  final AppLang lang;
  final String stage; // checking | verifying | syncing

  @override
  State<NoriCustomerStartupSplash> createState() =>
      _NoriCustomerStartupSplashState();
}

class _NoriCustomerStartupSplashState extends State<NoriCustomerStartupSplash>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulseCtrl;

  @override
  void initState() {
    super.initState();
    if (!NoriCustomerApiClient.isTestEnv) {
      _pulseCtrl = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1350),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulseCtrl?.dispose();
    super.dispose();
  }

  String _stageText() {
    switch (widget.stage) {
      case 'verifying':
        return bi(
          widget.lang,
          'Đang xác thực phiên đăng nhập bảo mật...',
          'セキュアセッションを確認しています...',
          'Verifying secure sign-in session...',
        );
      case 'syncing':
        return bi(
          widget.lang,
          'Đang đồng bộ lịch xe & chuyến đi hôm nay...',
          '本日の配車スケジュールを同期中...',
          "Syncing today's shuttle schedule...",
        );
      default:
        return bi(
          widget.lang,
          'Đang khởi tạo ứng dụng & kiểm tra tài khoản...',
          'アプリを起動・アカウント状態を確認中...',
          'Initializing app & checking account status...',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    return Container(
      key: const ValueKey('scr_cus_startup_splash'),
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF09183C),
            Color(0xFF16327A),
            Color(0xFF1D4ED8),
          ],
          stops: [0.0, 0.54, 1.0],
        ),
      ),
      child: Stack(
        children: [
          // Ambient soft glow orbs
          Positioned(
            top: -70,
            right: -55,
            child: IgnorePointer(
              child: Container(
                width: 230,
                height: 230,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF60A5FA).withValues(alpha: 0.24),
                      const Color(0xFF60A5FA).withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -85,
            left: -60,
            child: IgnorePointer(
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF38BDF8).withValues(alpha: 0.18),
                      const Color(0xFF38BDF8).withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 28,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Top subtle brand tag
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 5.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.11),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.22),
                              ),
                            ),
                            child: Text(
                              bi(
                                lang,
                                '✦ HỆ THỐNG XE DOANH NGHIỆP CHUẨN NHẬT – VIỆT',
                                '✦ 日越ビジネス送迎・専用シャトルプラットフォーム',
                                '✦ CORPORATE SHUTTLE & EXECUTIVE MOBILITY',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFDBEAFE),
                                fontSize: 10.2,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),

                          const SizedBox(height: 24),

                          // Center Brand Emblem + Welcome Message
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedBuilder(
                                animation: _pulseCtrl ??
                                    const AlwaysStoppedAnimation<double>(0.4),
                                builder: (context, child) {
                                  final t = _pulseCtrl?.value ?? 0.4;
                                  final haloScale = 1.0 + (t * 0.08);
                                  return Transform.scale(
                                    scale: haloScale,
                                    child: Container(
                                      padding: const EdgeInsets.all(11),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.white.withValues(
                                          alpha: 0.08 + (t * 0.06),
                                        ),
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.2 + (t * 0.15),
                                          ),
                                          width: 1.4,
                                        ),
                                      ),
                                      child: child,
                                    ),
                                  );
                                },
                                child: Container(
                                  width: 92,
                                  height: 92,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(26),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x45030712),
                                        blurRadius: 28,
                                        offset: Offset(0, 12),
                                      ),
                                    ],
                                  ),
                                  child: Image.asset(
                                    'assets/logo/app_logo.png',
                                    fit: BoxFit.contain,
                                    errorBuilder: (_, _, _) => const Icon(
                                      Icons.directions_car_filled_rounded,
                                      size: 46,
                                      color: Color(0xFF1E3A8A),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 22),
                              const Text(
                                'NORI Booking',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 27,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.4,
                                  height: 1.15,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                bi(
                                  lang,
                                  'Chào mừng Quý khách trở lại',
                                  'ご利用ありがとうございます',
                                  'Welcome back to NORI Booking',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFEFF6FF),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 7),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 320),
                                child: Text(
                                  bi(
                                    lang,
                                    'Đặt lịch xe chuyên gia · Theo dõi lộ trình trực tuyến · Giao tiếp tự động đa ngôn ngữ VI · JA · EN',
                                    '配車予約・リアルタイム運行追跡・3言語自動翻訳チャット（VI・JA・EN）',
                                    'Executive shuttle booking · Live trip tracking · Trilingual auto-translated chat',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color:
                                        Colors.white.withValues(alpha: 0.78),
                                    fontSize: 12,
                                    height: 1.45,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 28),

                          // Bottom Session Verification Card
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 360),
                            child: Container(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.11),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: NoriCustomerApiClient.isTestEnv
                                            ? const CircularProgressIndicator(
                                                value: 0.68,
                                                strokeWidth: 2.3,
                                                color: Color(0xFF93C5FD),
                                              )
                                            : const CircularProgressIndicator(
                                                strokeWidth: 2.3,
                                                color: Color(0xFF93C5FD),
                                              ),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Text(
                                          _stageText(),
                                          key: const ValueKey(
                                            'lbl_cus_splash_status',
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12.2,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: NoriCustomerApiClient.isTestEnv
                                          ? 0.72
                                          : null,
                                      minHeight: 3.5,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.16),
                                      valueColor:
                                          const AlwaysStoppedAnimation<Color>(
                                        Color(0xFF60A5FA),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 9),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.verified_user_outlined,
                                        size: 13,
                                        color: Colors.white
                                            .withValues(alpha: 0.72),
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          bi(
                                            lang,
                                            'Bảo mật phiên theo ngày · Mã hóa AES-256',
                                            '日次セキュア認証 · AES-256 暗号化保護',
                                            'Daily session guard · AES-256 encrypted',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.72),
                                            fontSize: 10.6,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
