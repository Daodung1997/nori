import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/nori_driver_theme.dart';
import '../models/booking.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';
import '../state/driver_store.dart';
import 'driver_route_map_widget.dart';

class NoriDriverWebMapHint {
  const NoriDriverWebMapHint({
    this.booking,
    this.routeText = '',
    this.plate = '',
    this.routeIndex = 0,
  });

  final Booking? booking;
  final String routeText;
  final String plate;
  final int routeIndex;
}

class NoriDriverWebMapContext {
  static NoriDriverWebMapHint? _pending;
  static int _setAtMs = 0;

  static void setNext(NoriDriverWebMapHint hint) {
    _pending = hint;
    _setAtMs = DateTime.now().millisecondsSinceEpoch;
  }

  static NoriDriverWebMapHint? consumeFresh() {
    final p = _pending;
    _pending = null;
    if (p == null) return null;
    if (DateTime.now().millisecondsSinceEpoch - _setAtMs > 2500) {
      return null;
    }
    return p;
  }
}

class _DrvCallSession {
  const _DrvCallSession({
    required this.phone,
    required this.displayName,
    required this.subtitle,
    required this.isSupportDesk,
    this.bookingId,
  });

  final String phone;
  final String displayName;
  final String subtitle;
  final bool isSupportDesk;
  final String? bookingId;
}

class _DrvMapSession {
  const _DrvMapSession({
    required this.url,
    required this.booking,
    required this.plate,
    required this.routeIndex,
  });

  final String url;
  final Booking booking;
  final String plate;
  final int routeIndex;
}

class _DrvBioSession {
  _DrvBioSession({
    required this.title,
    required this.subtitle,
    required this.description,
    required this.cancelLabel,
    required this.completer,
  });

  final String title;
  final String subtitle;
  final String description;
  final String cancelLabel;
  final Completer<String> completer;
}

class _DrvLocalPush {
  const _DrvLocalPush({
    required this.title,
    required this.body,
  });

  final String title;
  final String body;
}

/// Mounted inside `NoriDriverApp` to unify Web Demo behavior 1:1 with
/// native iOS/Android mobile experience (In-Phone Call Screen, In-Phone
/// Turn-by-Turn Map Navigation, In-Phone Face ID Scanner, Local Push Banner,
/// and Browser Back / Swipe-Back history interception).
class NoriDriverMobileWebOverlayHost extends StatefulWidget {
  const NoriDriverMobileWebOverlayHost({
    super.key,
    required this.store,
    required this.navigatorKey,
  });

  final DriverStore store;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<NoriDriverMobileWebOverlayHost> createState() =>
      _NoriDriverMobileWebOverlayHostState();
}

class _NoriDriverMobileWebOverlayHostState
    extends State<NoriDriverMobileWebOverlayHost> {
  _DrvCallSession? _callSession;
  Timer? _callTickTimer;
  int _callElapsedSec = -2;
  bool _muted = false;
  bool _speakerOn = true;
  bool _copiedPhone = false;

  _DrvMapSession? _mapSession;
  bool _copiedMapUrl = false;

  _DrvBioSession? _bioSession;
  bool _bioVerified = false;
  Timer? _bioTimer;

  _DrvLocalPush? _pushItem;
  Timer? _pushTimer;

  String? _lastObservedScreenId;

  DriverStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    _lastObservedScreenId = store.currentScreenId;
    store.addListener(_onStoreChanged);
    if (kIsWeb) {
      registerWebMobileExperienceHooks(
        onDialPhone: _handleWebPhoneDial,
        onOpenMapUrl: _handleWebOpenMapUrl,
        onBiometricPrompt: _handleWebBiometricPrompt,
        onLocalNotification: _handleWebLocalNotification,
      );
      registerWebBackInterceptor(_handleWebBackAction);
    }
  }

  void _onStoreChanged() {
    if (!kIsWeb) return;
    if (_lastObservedScreenId != store.currentScreenId) {
      if (_lastObservedScreenId != null) {
        pushWebInAppHistoryGuard();
      }
      _lastObservedScreenId = store.currentScreenId;
    }
  }

  @override
  void dispose() {
    store.removeListener(_onStoreChanged);
    _callTickTimer?.cancel();
    _bioTimer?.cancel();
    _pushTimer?.cancel();
    if (kIsWeb) {
      registerWebMobileExperienceHooks();
      registerWebBackInterceptor(null);
    }
    super.dispose();
  }

  bool _handleWebBackAction() {
    if (!mounted) return false;
    if (_bioSession != null) {
      _cancelBiometric();
      return true;
    }
    if (_callSession != null) {
      _endCall();
      return true;
    }
    if (_mapSession != null) {
      setState(() => _mapSession = null);
      return true;
    }
    final nav = widget.navigatorKey.currentState;
    if (nav != null && nav.canPop()) {
      nav.maybePop();
      return true;
    }
    final curScreen = store.currentScreenId;
    if (curScreen == 'SCR_DRV_002' || curScreen == 'SCR_DRV_003') {
      store.navigateTo('SCR_DRV_001');
      return true;
    }
    if (!store.isAuthScreen && curScreen != 'SCR_DRV_004') {
      store.navigateTo('SCR_DRV_004');
      return true;
    }
    return true;
  }

  String _digitsOnly(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

  String _formatPhonePretty(String raw) {
    final d = _digitsOnly(raw);
    if (d.length == 10) {
      return '${d.substring(0, 4)} ${d.substring(4, 7)} ${d.substring(7)}';
    }
    if (d.length == 11) {
      return '${d.substring(0, 3)} ${d.substring(3, 7)} ${d.substring(7)}';
    }
    return raw;
  }

  bool _handleWebPhoneDial(String cleanPhone) {
    if (!mounted) return false;
    final targetDigits = _digitsOnly(cleanPhone);

    String displayName = store.bi(
      'Khách hàng NORI',
      'NORI ご乗車のお客様',
      'NORI Passenger',
    );
    String subtitle = store.bi(
      'Liên hệ đón trả khách',
      '迎車連絡・音声通話',
      'Pickup Voice Call',
    );
    bool isSupport = false;
    String? matchedBookingId;

    if (targetDigits.endsWith('38881111')) {
      displayName = store.bi(
        'Tổng đài Tổ Điều phối',
        'NORI配車デスク代表',
        'NORI Dispatch Desk',
      );
      subtitle = store.bi(
        'Trực ban điều hành đội xe 24/7',
        '24時間運行管理ホットライン',
        '24/7 Fleet Operations Desk',
      );
      isSupport = true;
    } else if (targetDigits.endsWith('0901000115') ||
        targetDigits.endsWith('901000115')) {
      displayName = store.bi(
        'Hotline Khẩn cấp 24/7',
        '緊急当直ホットライン',
        '24/7 Emergency Hotline',
      );
      subtitle = store.bi(
        'Trực ca xử lý sự cố khẩn cấp',
        '緊急対応デスク',
        'On-Duty Emergency Response',
      );
      isSupport = true;
    } else {
      bool matched = false;
      for (final bk in [store.activeBooking, ...store.bookings]) {
        final bkDigits = _digitsOnly(bk.guestPhone);
        if (bkDigits.isNotEmpty &&
            targetDigits.isNotEmpty &&
            (bkDigits == targetDigits ||
                bkDigits.endsWith(targetDigits) ||
                targetDigits.endsWith(bkDigits))) {
          if (bk.passenger.trim().isNotEmpty) {
            displayName = bk.passenger.trim();
          }
          final code = bk.bookingNo.isNotEmpty ? bk.bookingNo : bk.id;
          subtitle =
              '${store.bi('Hành khách', 'お客様', 'Passenger')} · #$code (${bk.start}–${bk.end})';
          matchedBookingId = bk.isWalkIn ? null : bk.id;
          matched = true;
          break;
        }
      }
      if (!matched) {
        for (final cal in store.assignedCustomerCalendar) {
          final calDigits = _digitsOnly(cal.passengerPhone);
          if (calDigits.isNotEmpty &&
              targetDigits.isNotEmpty &&
              (calDigits == targetDigits ||
                  calDigits.endsWith(targetDigits) ||
                  targetDigits.endsWith(calDigits))) {
            if (cal.passengerName.trim().isNotEmpty) {
              displayName = cal.passengerName.trim();
            }
            subtitle =
                '${store.bi('Khách đặt lịch', '予定顧客', 'Scheduled Passenger')} · ${cal.startTime}–${cal.endTime}';
            break;
          }
        }
      }
    }

    _callTickTimer?.cancel();
    playDialingRingbackTone();
    pushWebInAppHistoryGuard();

    setState(() {
      _callSession = _DrvCallSession(
        phone: cleanPhone,
        displayName: displayName,
        subtitle: subtitle,
        isSupportDesk: isSupport,
        bookingId: matchedBookingId,
      );
      _callElapsedSec = -2;
      _muted = false;
      _speakerOn = true;
      _copiedPhone = false;
    });

    _callTickTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _callSession == null) {
        t.cancel();
        return;
      }
      setState(() {
        _callElapsedSec += 1;
        if (_callElapsedSec == -1) {
          playDialingRingbackTone();
        }
      });
    });
    return true;
  }

  void _endCall() {
    _callTickTimer?.cancel();
    _callTickTimer = null;
    if (mounted) {
      setState(() => _callSession = null);
    }
  }

  bool _handleWebOpenMapUrl(String url) {
    if (!mounted) return false;
    final consumed = NoriDriverWebMapContext.consumeFresh();
    final cur = store.activeBooking;
    final drv = store.currentDriver;
    final vehId = cur.vehicleId.isNotEmpty
        ? cur.vehicleId
        : (drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh);
    final defaultPlate = store.vehicleById(vehId)?.plate ?? '';

    Booking targetBk;
    String plate = defaultPlate;
    int routeIdx = 0;

    if (consumed != null && consumed.booking != null) {
      targetBk = consumed.booking!.copyWith(mapsUrl: url);
      plate = consumed.plate.isNotEmpty ? consumed.plate : defaultPlate;
      routeIdx = consumed.routeIndex;
    } else {
      String customRoute = consumed?.routeText ?? '';
      if (customRoute.isEmpty) {
        final coordMatch =
            RegExp(r'(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{1,3}\.\d{3,})')
                .firstMatch(url);
        if (coordMatch != null &&
            !url.toLowerCase().contains('/maps/dir') &&
            !url.toLowerCase().contains('destination=')) {
          customRoute =
              'GPS ${coordMatch.group(1)}, ${coordMatch.group(2)} -> GPS ${coordMatch.group(1)}, ${coordMatch.group(2)}';
        }
      }
      targetBk = customRoute.isNotEmpty
          ? cur.copyWith(
              routeVi: customRoute,
              routeJa: customRoute,
              routeEn: customRoute,
              mapsUrl: url,
            )
          : cur.copyWith(mapsUrl: url);
    }

    pushWebInAppHistoryGuard();
    setState(() {
      _mapSession = _DrvMapSession(
        url: url,
        booking: targetBk,
        plate: plate,
        routeIndex: routeIdx,
      );
      _copiedMapUrl = false;
    });
    return true;
  }

  Future<String> _handleWebBiometricPrompt({
    required String title,
    required String subtitle,
    required String description,
    required String cancelLabel,
    required String userId,
    required String userName,
    required bool isEnrollment,
  }) {
    _bioTimer?.cancel();
    if (_bioSession != null && !_bioSession!.completer.isCompleted) {
      _bioSession!.completer.complete('CANCELLED');
    }
    final completer = Completer<String>();
    pushWebInAppHistoryGuard();
    setState(() {
      _bioVerified = false;
      _bioSession = _DrvBioSession(
        title: title,
        subtitle: subtitle,
        description: description,
        cancelLabel: cancelLabel,
        completer: completer,
      );
    });

    _bioTimer = Timer(const Duration(milliseconds: 850), () {
      if (!mounted || _bioSession == null) return;
      playAlertSound(isChat: false);
      setState(() => _bioVerified = true);
      _bioTimer = Timer(const Duration(milliseconds: 420), () {
        if (!mounted || _bioSession == null) return;
        final c = _bioSession!.completer;
        setState(() => _bioSession = null);
        if (!c.isCompleted) {
          c.complete('SUCCESS');
        }
      });
    });

    return completer.future;
  }

  void _cancelBiometric() {
    _bioTimer?.cancel();
    final s = _bioSession;
    setState(() => _bioSession = null);
    if (s != null && !s.completer.isCompleted) {
      s.completer.complete('CANCELLED');
    }
  }

  void _handleWebLocalNotification({
    required String id,
    required String title,
    required String body,
    required bool sound,
  }) {
    if (!mounted || (title.trim().isEmpty && body.trim().isEmpty)) return;
    _pushTimer?.cancel();
    setState(() {
      _pushItem = _DrvLocalPush(title: title, body: body);
    });
    _pushTimer = Timer(const Duration(milliseconds: 3600), () {
      if (mounted) {
        setState(() => _pushItem = null);
      }
    });
  }

  String _formatCallDuration(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Widget _buildCallActionBtn({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.14),
              border: Border.all(
                color: Colors.white.withValues(alpha: active ? 0.95 : 0.22),
              ),
            ),
            child: Icon(
              icon,
              size: 23,
              color: active ? const Color(0xFF042F2E) : Colors.white,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFE2E8F0),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInAppCallScreen(_DrvCallSession call) {
    final statusText = _callElapsedSec == -2
        ? store.bi('Đang kết nối...', '接続中...', 'Connecting...')
        : (_callElapsedSec == -1
            ? store.bi('Đang đổ chuông...', '呼び出し中...', 'Ringing...')
            : '${store.bi('Đang đàm thoại', '通話中', 'In call')} · ${_formatCallDuration(_callElapsedSec)}');

    final initials = call.displayName.trim().isNotEmpty
        ? call.displayName
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w.isNotEmpty ? w[0].toUpperCase() : '')
            .join()
        : 'KH';

    return Positioned.fill(
      child: Material(
        key: const ValueKey('ovl_drv_inapp_phone_call'),
        color: const Color(0xFF042F2E),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF0F766E),
                Color(0xFF042F2E),
                Color(0xFF020617),
              ],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 26),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _callElapsedSec >= 0
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFFFACC15),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          store.bi(
                            'NORI Partner · Thoại',
                            'NORI パートナー通話',
                            'NORI Partner Call',
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _endCall,
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: Colors.white70,
                      size: 26,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Container(
                width: 96,
                height: 96,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: call.isSupportDesk
                        ? const [Color(0xFFDC2626), Color(0xFF991B1B)]
                        : const [Color(0xFF0D9488), Color(0xFF115E59)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (call.isSupportDesk
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF2DD4BF))
                          .withValues(alpha: 0.36),
                      blurRadius: 28,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: call.isSupportDesk
                    ? const Icon(
                        Icons.support_agent_rounded,
                        color: Colors.white,
                        size: 44,
                      )
                    : Text(
                        initials,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
              const SizedBox(height: 18),
              Text(
                call.displayName,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                call.subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF99F6E4),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _formatPhonePretty(call.phone),
                style: const TextStyle(
                  color: Color(0xFFF0FDFA),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4.5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  statusText,
                  style: const TextStyle(
                    color: Color(0xFFCCFBF1),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildCallActionBtn(
                    icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    label: store.bi('Tắt mic', 'ミュート', 'Mute'),
                    active: _muted,
                    onTap: () => setState(() => _muted = !_muted),
                  ),
                  _buildCallActionBtn(
                    icon: _speakerOn
                        ? Icons.volume_up_rounded
                        : Icons.volume_down_rounded,
                    label: store.bi('Loa ngoài', 'スピーカー', 'Speaker'),
                    active: _speakerOn,
                    onTap: () => setState(() => _speakerOn = !_speakerOn),
                  ),
                  _buildCallActionBtn(
                    icon: Icons.chat_bubble_rounded,
                    label: store.bi('Nhắn Chat', 'チャット', 'Chat'),
                    onTap: () {
                      final bkid = call.bookingId;
                      final toSupport = call.isSupportDesk || bkid == null;
                      _endCall();
                      if (toSupport) {
                        store.navigateTo(
                          'SCR_DRV_006',
                          chatRoomId: 'ROOM-DRV-ADMIN',
                        );
                      } else {
                        store.navigateTo('SCR_DRV_006', bookingId: bkid);
                      }
                    },
                  ),
                  _buildCallActionBtn(
                    icon: _copiedPhone
                        ? Icons.check_rounded
                        : Icons.copy_rounded,
                    label: _copiedPhone
                        ? store.bi('Đã chép', 'コピー済', 'Copied')
                        : store.bi('Chép SĐT', '番号コピー', 'Copy'),
                    active: _copiedPhone,
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: call.phone));
                      setState(() => _copiedPhone = true);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 22),
              if (isMobileTouchBrowser()) ...[
                OutlinedButton.icon(
                  onPressed: () => launchNativeSimDialerDirect(call.phone),
                  icon: const Icon(Icons.sim_card_outlined, size: 16),
                  label: Text(
                    store.bi(
                      'Gọi trực tiếp qua SIM điện thoại',
                      '端末の電話回線で発信',
                      'Dial via Device Cellular SIM',
                    ),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.35),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
              ],
              InkWell(
                key: const ValueKey('btn_drv_inapp_hangup'),
                onTap: _endCall,
                borderRadius: BorderRadius.circular(36),
                child: Container(
                  width: 66,
                  height: 66,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEF4444),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x66EF4444),
                        blurRadius: 18,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.call_end_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                store.bi('Kết thúc', '通話終了', 'End Call'),
                style: const TextStyle(
                  color: Color(0xFFFCA5A5),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInAppMapNavigationSheet(_DrvMapSession session) {
    final stops = NoriRouteMapEngine.resolveTripStops(
      routeText: session.booking.route(store.lang),
      fallbackRouteVi: session.booking.routeVi,
      mapsUrl: session.url,
      branch: session.booking.branch,
    );

    return Positioned.fill(
      child: Material(
        key: const ValueKey('ovl_drv_inapp_map_nav'),
        color: Colors.white,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: DriverRouteMapWidget(
                lang: store.lang,
                booking: session.booking,
                plate: session.plate,
                showDirectionsButton: false,
                isFullscreen: true,
                initialRouteIndex: session.routeIndex,
                onCloseFullscreen: () => setState(() => _mapSession = null),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Color(0xFFE2E8F0)),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x140F172A),
                    blurRadius: 12,
                    offset: Offset(0, -3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.navigation_rounded,
                        size: 16,
                        color: NoriColors.tealDark,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          store.bi(
                            'Dẫn đường chi tiết trong App',
                            'アプリ内ルートナビ詳細',
                            'In-App Turn-by-Turn Navigation',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: NoriColors.text,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: session.url));
                          setState(() => _copiedMapUrl = true);
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Text(
                            _copiedMapUrl
                                ? store.bi(
                                    '✓ Đã chép link',
                                    '✓ コピー済',
                                    '✓ Copied',
                                  )
                                : store.bi(
                                    '📋 Chép link',
                                    '📋 URLコピー',
                                    '📋 Copy link',
                                  ),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: NoriColors.tealDark,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => openExternalBrowserTabDirect(session.url),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: Text(
                            store.bi(
                              'Google Maps ngoài ↗',
                              '外部Googleマップ ↗',
                              'External Maps ↗',
                            ),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '🟢 ${store.bi('Đón:', '迎車:', 'Pickup:')} ${stops.pickupLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.8,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF15803D),
                    ),
                  ),
                  for (var i = 0; i < stops.midLabels.length; i++) ...[
                    const SizedBox(height: 3),
                    Text(
                      '🟠 ${store.bi('Điểm dừng', '経由', 'Stop')} ${i + 1}: ${stops.midLabels[i]}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFB45309),
                      ),
                    ),
                  ],
                  const SizedBox(height: 3),
                  Text(
                    '🏁 ${store.bi('Đến:', '到着:', 'Drop-off:')} ${stops.dropoffLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.8,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBiometricScannerModal(_DrvBioSession bio) {
    return Positioned.fill(
      child: Material(
        color: const Color(0x880F172A),
        child: Center(
          child: Container(
            width: 310,
            margin: const EdgeInsets.symmetric(horizontal: 24),
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x44000000),
                  blurRadius: 28,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _bioVerified
                        ? const Color(0xFFDCFCE7)
                        : NoriColors.tealLight,
                    border: Border.all(
                      color: _bioVerified
                          ? const Color(0xFF22C55E)
                          : NoriColors.teal,
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    _bioVerified
                        ? Icons.check_circle_rounded
                        : Icons.face_retouching_natural_rounded,
                    size: 36,
                    color: _bioVerified
                        ? const Color(0xFF16A34A)
                        : NoriColors.tealDark,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  bio.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: NoriColors.text,
                  ),
                ),
                if (bio.subtitle.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    bio.subtitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: NoriColors.tealDark,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  bio.description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: NoriColors.textSub,
                    height: 1.38,
                  ),
                ),
                const SizedBox(height: 14),
                TextButton(
                  onPressed: _cancelBiometric,
                  child: Text(
                    bio.cancelLabel,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: NoriColors.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return const SizedBox.shrink();

    return Stack(
      children: [
        if (_mapSession != null) _buildInAppMapNavigationSheet(_mapSession!),
        if (_callSession != null) _buildInAppCallScreen(_callSession!),
        if (_bioSession != null) _buildBiometricScannerModal(_bioSession!),
        if (_pushItem != null)
          Positioned(
            top: 8,
            left: 10,
            right: 10,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => setState(() => _pushItem = null),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xF2042F2E),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF115E59)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x40000000),
                        blurRadius: 14,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.notifications_active_rounded,
                        color: Color(0xFF2DD4BF),
                        size: 18,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_pushItem!.title.isNotEmpty)
                              Text(
                                _pushItem!.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            if (_pushItem!.body.isNotEmpty)
                              Text(
                                _pushItem!.body,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFCCFBF1),
                                  fontSize: 11.2,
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
      ],
    );
  }
}
