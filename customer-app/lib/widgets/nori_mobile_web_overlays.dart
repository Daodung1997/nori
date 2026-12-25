import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import 'live_gps_map_widget.dart';

class NoriCustomerWebMapHint {
  const NoriCustomerWebMapHint({
    this.routeText = '',
    this.fallbackRouteVi = '',
    this.branch = 'HN',
    this.plate = '',
    this.tripStep = 'pickup',
    this.posStep = 0,
    this.routeIndex = 0,
  });

  final String routeText;
  final String fallbackRouteVi;
  final String branch;
  final String plate;
  final String tripStep;
  final int posStep;
  final int routeIndex;
}

/// Optional rich context set immediately before `openExternalUrl(mapsUrl)`
/// so the in-app navigation sheet renders the exact active route & vehicle state.
class NoriCustomerWebMapContext {
  static NoriCustomerWebMapHint? _pending;
  static int _setAtMs = 0;

  static void setNext(NoriCustomerWebMapHint hint) {
    _pending = hint;
    _setAtMs = DateTime.now().millisecondsSinceEpoch;
  }

  static NoriCustomerWebMapHint? consumeFresh() {
    final p = _pending;
    _pending = null;
    if (p == null) return null;
    if (DateTime.now().millisecondsSinceEpoch - _setAtMs > 2500) {
      return null;
    }
    return p;
  }
}

class _ActiveCallSession {
  const _ActiveCallSession({
    required this.phone,
    required this.displayName,
    required this.subtitle,
    required this.isSupportDesk,
  });

  final String phone;
  final String displayName;
  final String subtitle;
  final bool isSupportDesk;
}

class _ActiveMapSession {
  const _ActiveMapSession({
    required this.url,
    required this.hint,
  });

  final String url;
  final NoriCustomerWebMapHint hint;
}

class _ActiveBiometricSession {
  _ActiveBiometricSession({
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

class _LocalPushItem {
  const _LocalPushItem({
    required this.title,
    required this.body,
  });

  final String title;
  final String body;
}

/// Mounted inside `_NoriCustomerShell` to unify Web Demo behavior 1:1 with
/// native iOS/Android mobile experience (In-Phone Call Screen, In-Phone
/// Turn-by-Turn Map Navigation, In-Phone Face ID Scanner, Local Push Banner,
/// and Browser Back / Swipe-Back history interception).
class NoriCustomerMobileWebOverlayHost extends StatefulWidget {
  const NoriCustomerMobileWebOverlayHost({
    super.key,
    required this.navigatorKey,
  });

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<NoriCustomerMobileWebOverlayHost> createState() =>
      _NoriCustomerMobileWebOverlayHostState();
}

class _NoriCustomerMobileWebOverlayHostState
    extends State<NoriCustomerMobileWebOverlayHost> {
  _ActiveCallSession? _callSession;
  Timer? _callTickTimer;
  int _callElapsedSec = -2; // -2: connecting, -1: ringing, >=0: connected
  bool _muted = false;
  bool _speakerOn = true;
  bool _copiedPhone = false;

  _ActiveMapSession? _mapSession;
  bool _copiedMapUrl = false;

  _ActiveBiometricSession? _bioSession;
  bool _bioVerified = false;
  Timer? _bioTimer;

  _LocalPushItem? _pushItem;
  Timer? _pushTimer;

  CustomerScreenId? _lastObservedScreen;

  @override
  void initState() {
    super.initState();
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!kIsWeb) return;
    final store = CustomerStoreScope.of(context);
    if (_lastObservedScreen != store.currentScreen) {
      if (_lastObservedScreen != null) {
        pushWebInAppHistoryGuard();
      }
      _lastObservedScreen = store.currentScreen;
    }
  }

  @override
  void dispose() {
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
    final store = CustomerStoreScope.of(context);
    final screen = store.currentScreen;
    if (screen == CustomerScreenId.scrCus002 ||
        screen == CustomerScreenId.scrCus003 ||
        screen == CustomerScreenId.scrCus004) {
      store.navigate(CustomerScreenId.scrCus001);
      return true;
    }
    if (!screen.isAuth && screen != CustomerScreenId.scrCus005) {
      if (screen == CustomerScreenId.scrCus010 ||
          screen == CustomerScreenId.scrCus007) {
        store.goBackFromSubScreen();
      } else {
        store.navigate(CustomerScreenId.scrCus005);
      }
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
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final targetDigits = _digitsOnly(cleanPhone);

    String displayName = bi(
      lang,
      'Liên hệ Điều hành NORI',
      'NORI運行サポート',
      'NORI Operations Contact',
    );
    String subtitle = bi(
      lang,
      'Cuộc gọi thoại trực tiếp',
      '音声通話',
      'Voice Call',
    );
    bool isSupport = false;

    if (targetDigits.endsWith('38881111')) {
      displayName = bi(
        lang,
        'Tổng đài Tổ Điều phối',
        'NORI配車デスク代表',
        'NORI Dispatch Desk',
      );
      subtitle = bi(
        lang,
        'Trực ban điều hành đội xe 24/7',
        '24時間運行管理ホットライン',
        '24/7 Fleet Operations Desk',
      );
      isSupport = true;
    } else if (targetDigits.endsWith('0901000115') ||
        targetDigits.endsWith('901000115')) {
      displayName = bi(
        lang,
        'Hotline Khẩn cấp 24/7',
        '緊急当直ホットライン',
        '24/7 Emergency Hotline',
      );
      subtitle = bi(
        lang,
        'Trực ca xử lý sự cố khẩn cấp',
        '緊急対応デスク',
        'On-Duty Emergency Response',
      );
      isSupport = true;
    } else {
      for (final drv in store.drivers) {
        final drvDigits = _digitsOnly(drv.phone);
        if (drvDigits.isNotEmpty &&
            targetDigits.isNotEmpty &&
            (drvDigits == targetDigits ||
                drvDigits.endsWith(targetDigits) ||
                targetDigits.endsWith(drvDigits))) {
          displayName = drv.name;
          final vehId =
              drv.todayVeh.isNotEmpty ? drv.todayVeh : drv.defaultVeh;
          final veh = store.vehicleById(vehId);
          final platePart =
              (veh != null && veh.plate.isNotEmpty) ? ' · 🚘 ${veh.plate}' : '';
          subtitle =
              '${bi(lang, 'Tài xế NORI', 'NORI専属運転手', 'NORI Chauffeur')}$platePart';
          break;
        }
      }
    }

    _callTickTimer?.cancel();
    playDialingRingbackTone();
    pushWebInAppHistoryGuard();

    setState(() {
      _callSession = _ActiveCallSession(
        phone: cleanPhone,
        displayName: displayName,
        subtitle: subtitle,
        isSupportDesk: isSupport,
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
    final store = CustomerStoreScope.of(context);
    final consumed = NoriCustomerWebMapContext.consumeFresh();

    NoriCustomerWebMapHint hint;
    if (consumed != null) {
      hint = consumed;
    } else {
      final hasTrip = store.hasTodayTrip;
      final activeBk = store.activeHomeBooking;
      String extractedLabel = '';
      final coordMatch =
          RegExp(r'(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{1,3}\.\d{3,})')
              .firstMatch(url);
      if (coordMatch != null &&
          !url.toLowerCase().contains('/maps/dir') &&
          !url.toLowerCase().contains('destination=')) {
        extractedLabel =
            'GPS ${coordMatch.group(1)}, ${coordMatch.group(2)} -> GPS ${coordMatch.group(1)}, ${coordMatch.group(2)}';
      }
      hint = NoriCustomerWebMapHint(
        routeText: extractedLabel.isNotEmpty
            ? extractedLabel
            : (hasTrip ? activeBk.routeFor(store.lang) : ''),
        fallbackRouteVi: extractedLabel.isNotEmpty
            ? extractedLabel
            : (hasTrip ? activeBk.routeVi : ''),
        branch: hasTrip ? activeBk.branch : 'HN',
        plate: hasTrip
            ? (store.vehicleById(activeBk.vehicleId)?.plate ?? '')
            : '',
        tripStep: hasTrip ? activeBk.tripStep : 'pickup',
        posStep: store.gpsPosStep,
      );
    }

    pushWebInAppHistoryGuard();
    setState(() {
      _mapSession = _ActiveMapSession(url: url, hint: hint);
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
      _bioSession = _ActiveBiometricSession(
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
      _pushItem = _LocalPushItem(title: title, body: body);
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
              color: active ? const Color(0xFF0F172A) : Colors.white,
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

  Widget _buildInAppCallScreen(CustomerStore store, _ActiveCallSession call) {
    final lang = store.lang;
    final statusText = _callElapsedSec == -2
        ? bi(lang, 'Đang kết nối...', '接続中...', 'Connecting...')
        : (_callElapsedSec == -1
            ? bi(lang, 'Đang đổ chuông...', '呼び出し中...', 'Ringing...')
            : '${bi(lang, 'Đang đàm thoại', '通話中', 'In call')} · ${_formatCallDuration(_callElapsedSec)}');

    final initials = call.displayName.trim().isNotEmpty
        ? call.displayName
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w.isNotEmpty ? w[0].toUpperCase() : '')
            .join()
        : 'NR';

    return Positioned.fill(
      child: Material(
        key: const Key('ovl_cus_inapp_phone_call'),
        color: const Color(0xFF0F172A),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF1E3A8A),
                Color(0xFF0F172A),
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
                          bi(
                            lang,
                            'NORI Thoại Di Động',
                            'NORI モバイル通話',
                            'NORI Mobile Call',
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
                        : const [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: (call.isSupportDesk
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF3B82F6))
                          .withValues(alpha: 0.38),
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
                  color: Color(0xFF93C5FD),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _formatPhonePretty(call.phone),
                style: const TextStyle(
                  color: Color(0xFFF8FAFC),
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
                    color: Color(0xFFBAE6FD),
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
                    label: bi(lang, 'Tắt mic', 'ミュート', 'Mute'),
                    active: _muted,
                    onTap: () => setState(() => _muted = !_muted),
                  ),
                  _buildCallActionBtn(
                    icon: _speakerOn
                        ? Icons.volume_up_rounded
                        : Icons.volume_down_rounded,
                    label: bi(lang, 'Loa ngoài', 'スピーカー', 'Speaker'),
                    active: _speakerOn,
                    onTap: () => setState(() => _speakerOn = !_speakerOn),
                  ),
                  _buildCallActionBtn(
                    icon: Icons.chat_bubble_rounded,
                    label: bi(lang, 'Nhắn Chat', 'チャット', 'Chat'),
                    onTap: () {
                      final toSupport = call.isSupportDesk;
                      _endCall();
                      store.setChatSupportTab(
                        toSupport || !store.hasTripGroupChat,
                      );
                      store.navigate(CustomerScreenId.scrCus009);
                    },
                  ),
                  _buildCallActionBtn(
                    icon: _copiedPhone
                        ? Icons.check_rounded
                        : Icons.copy_rounded,
                    label: _copiedPhone
                        ? bi(lang, 'Đã chép', 'コピー済', 'Copied')
                        : bi(lang, 'Chép SĐT', '番号コピー', 'Copy'),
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
                    bi(
                      lang,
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
                key: const Key('btn_cus_inapp_hangup'),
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
                bi(lang, 'Kết thúc', '通話終了', 'End Call'),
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

  Widget _buildInAppMapNavigationSheet(
    CustomerStore store,
    _ActiveMapSession session,
  ) {
    final lang = store.lang;
    final h = session.hint;
    final stops = NoriRouteMapEngine.resolveTripStops(
      routeText: h.routeText,
      fallbackRouteVi: h.fallbackRouteVi,
      mapsUrl: session.url,
      branch: h.branch,
    );

    return Positioned.fill(
      child: Material(
        key: const Key('ovl_cus_inapp_map_nav'),
        color: NoriTheme.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LiveGpsMapWidget(
                lang: lang,
                plate: h.plate,
                posStep: store.gpsPosStep,
                needSubstitute: false,
                onRefreshGps: store.cycleGpsPosition,
                routeText: h.routeText,
                fallbackRouteVi: h.fallbackRouteVi,
                mapsUrl: session.url,
                branch: h.branch,
                tripStep: h.tripStep,
                isFullscreen: true,
                initialRouteIndex: h.routeIndex,
                hideExternalMapsChip: true,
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
                        color: NoriTheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          bi(
                            lang,
                            'Chi tiết chặng dẫn đường trong App',
                            'アプリ内ルート案内詳細',
                            'In-App Turn-by-Turn Route Details',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: NoriTheme.text,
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
                                ? bi(lang, '✓ Đã chép link', '✓ コピー済', '✓ Copied')
                                : bi(lang, '📋 Chép link', '📋 URLコピー', '📋 Copy link'),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: NoriTheme.primary,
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
                            bi(
                              lang,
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
                    '🟢 ${bi(lang, 'Đón:', '迎車:', 'Pickup:')} ${stops.pickupLabel}',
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
                      '🟠 ${bi(lang, 'Điểm dừng', '経由', 'Stop')} ${i + 1}: ${stops.midLabels[i]}',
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
                    '🏁 ${bi(lang, 'Đến:', '到着:', 'Drop-off:')} ${stops.dropoffLabel}',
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

  Widget _buildBiometricScannerModal(_ActiveBiometricSession bio) {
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
                        : NoriTheme.primaryLight,
                    border: Border.all(
                      color: _bioVerified
                          ? const Color(0xFF22C55E)
                          : NoriTheme.primary,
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
                        : NoriTheme.primary,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  bio.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: NoriTheme.text,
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
                      color: NoriTheme.primary,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  bio.description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: NoriTheme.textSub,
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
                      color: NoriTheme.danger,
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
    final store = CustomerStoreScope.of(context);

    return Stack(
      children: [
        if (_mapSession != null)
          _buildInAppMapNavigationSheet(store, _mapSession!),
        if (_callSession != null)
          _buildInAppCallScreen(store, _callSession!),
        if (_bioSession != null)
          _buildBiometricScannerModal(_bioSession!),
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
                    color: const Color(0xF20F172A),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF334155)),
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
                        color: Color(0xFF60A5FA),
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
                                  color: Color(0xFFCBD5E1),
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
