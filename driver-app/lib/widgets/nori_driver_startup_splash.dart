import 'package:flutter/material.dart';

import '../services/nori_driver_api_client.dart';
import '../state/driver_store.dart';

/// Branded Welcome & Session-Verification Splash Screen for **NORI Partner** (`driver-app`).
/// Displayed on launch while checking stored JWT / Refresh Token validity and daily boundary
/// so the app routes directly to either Home (`SCR_DRV_004`) or Login (`SCR_DRV_001`)
/// without ever flashing Login first and jumping abruptly.
class NoriDriverStartupSplash extends StatefulWidget {
  const NoriDriverStartupSplash({
    super.key,
    required this.store,
  });

  final DriverStore store;

  @override
  State<NoriDriverStartupSplash> createState() =>
      _NoriDriverStartupSplashState();
}

class _NoriDriverStartupSplashState extends State<NoriDriverStartupSplash>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulseCtrl;

  @override
  void initState() {
    super.initState();
    if (!NoriDriverApiClient.isTestEnv) {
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
    switch (widget.store.startupStage) {
      case 'verifying':
        return widget.store.bi(
          'Đang xác thực phiên làm việc của tài xế...',
          '運転手セッションの有効期限を確認中...',
          'Verifying driver shift session...',
        );
      case 'syncing':
        return widget.store.bi(
          'Đang tải lịch đón khách & xe phân công hôm nay...',
          '本日の配車・車両割当データを同期中...',
          "Loading today's assigned trips & vehicle...",
        );
      default:
        return widget.store.bi(
          'Đang khởi tạo ứng dụng & kiểm tra tài khoản...',
          'アプリを起動・ログイン状態を確認中...',
          'Initializing app & checking login token...',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    return Container(
      key: const ValueKey('scr_drv_startup_splash'),
      width: double.infinity,
      height: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF042F2E),
            Color(0xFF0F766E),
            Color(0xFF0D9488),
          ],
          stops: [0.0, 0.56, 1.0],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: -65,
            right: -50,
            child: IgnorePointer(
              child: Container(
                width: 225,
                height: 225,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF5EEAD4).withValues(alpha: 0.22),
                      const Color(0xFF5EEAD4).withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -80,
            left: -55,
            child: IgnorePointer(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      const Color(0xFF34D399).withValues(alpha: 0.18),
                      const Color(0xFF34D399).withValues(alpha: 0.0),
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
                          // Top fleet partner badge
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 5.5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.24),
                              ),
                            ),
                            child: Text(
                              s.bi(
                                '✦ ĐỐI TÁC LÁI XE & ĐIỀU HÀNH ĐỘI XE NORI',
                                '✦ NORI 専属ドライバー・車両運行システム',
                                '✦ NORI DRIVER & FLEET OPERATIONS PARTNER',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFCCFBF1),
                                fontSize: 10.2,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),

                          const SizedBox(height: 24),

                          // Center Brand Emblem + Welcome Text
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
                                          alpha: 0.09 + (t * 0.06),
                                        ),
                                        border: Border.all(
                                          color: Colors.white.withValues(
                                            alpha: 0.22 + (t * 0.15),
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
                                      Icons.local_taxi_rounded,
                                      size: 46,
                                      color: Color(0xFF0F766E),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 22),
                              const Text(
                                'NORI Partner',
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
                                s.bi(
                                  'Chúc Bác tài một ngày vạn dặm bình an!',
                                  '本日も安全運転でよろしくお願いいたします',
                                  'Wishing you a safe and smooth shift today!',
                                ),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFFF0FDFA),
                                  fontSize: 14.8,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 7),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 325),
                                child: Text(
                                  s.bi(
                                    'Lịch đón rõ ràng · Chốt ODO 3 bước · Báo cáo công việc hàng ngày hỗ trợ AI Giọng nói & Quét phiếu',
                                    '明確な配車予定・3ステップODO記録・音声＆OCR対応の運転日報',
                                    'Clear pickup schedule · 3-step ODO logging · AI Voice & OCR daily report assistant',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color:
                                        Colors.white.withValues(alpha: 0.8),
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
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.22),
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
                                        child: NoriDriverApiClient.isTestEnv
                                            ? const CircularProgressIndicator(
                                                value: 0.68,
                                                strokeWidth: 2.3,
                                                color: Color(0xFF5EEAD4),
                                              )
                                            : const CircularProgressIndicator(
                                                strokeWidth: 2.3,
                                                color: Color(0xFF5EEAD4),
                                              ),
                                      ),
                                      const SizedBox(width: 11),
                                      Expanded(
                                        child: Text(
                                          _stageText(),
                                          key: const ValueKey(
                                            'lbl_drv_splash_status',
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
                                      value: NoriDriverApiClient.isTestEnv
                                          ? 0.72
                                          : null,
                                      minHeight: 3.5,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.16),
                                      valueColor:
                                          const AlwaysStoppedAnimation<Color>(
                                        Color(0xFF2DD4BF),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 9),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.shield_outlined,
                                        size: 13,
                                        color: Colors.white
                                            .withValues(alpha: 0.74),
                                      ),
                                      const SizedBox(width: 5),
                                      Flexible(
                                        child: Text(
                                          s.bi(
                                            'Bảo mật phiên 24h · Đồng bộ điều phối trực tuyến',
                                            '24時間セキュア認証 · リアルタイム配車同期',
                                            '24h session guard · Real-time dispatch sync',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white
                                                .withValues(alpha: 0.74),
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
