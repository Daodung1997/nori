import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';

/// Compact, draggable persistent Emergency Call button (`36×36`) mounted in
/// `_NoriCustomerShell` so customers can reach the NORI 24/7 Dispatch Desk
/// immediately from every screen (`SCR_CUS_001`..`SCR_CUS_010`).
class NoriEmergencyDispatchOverlay extends StatefulWidget {
  const NoriEmergencyDispatchOverlay({super.key});

  @override
  State<NoriEmergencyDispatchOverlay> createState() =>
      _NoriEmergencyDispatchOverlayState();
}

class _NoriEmergencyDispatchOverlayState
    extends State<NoriEmergencyDispatchOverlay> {
  static const String kPrimaryDispatchPhone = '024-3888-1111';
  static const String kMobileEmergencyPhone = '0901-000-115';
  static const double _kBtnSize = 36.0;

  Offset? _customPos;

  void _dialDispatch(
    BuildContext dialogCtx,
    CustomerStore store,
    String phone,
    String label,
  ) {
    if (Navigator.of(dialogCtx).canPop()) {
      Navigator.of(dialogCtx).pop();
    }
    final opened = launchPhoneDialer(phone);
    if (!opened) {
      Clipboard.setData(ClipboardData(text: phone));
    }
    if (!kIsWeb) {
      store.emitToast(
        bi(
          store.lang,
          '🚨 Đang kết nối cuộc gọi khẩn cấp tới $label ($phone)...',
          '🚨 $label ($phone) へ緊急発信中...',
          '🚨 Launching emergency call to $label ($phone)...',
        ),
        forceType: NoriMsgType.warning,
      );
    }
  }

  Future<void> _openEmergencyDialog(
    BuildContext context,
    CustomerStore store,
  ) async {
    final lang = store.lang;
    final isAuth = store.currentScreen.isAuth;

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) {
        return Dialog(
          key: const Key('dlg_cus_emergency_sos'),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFFECACA)),
                        ),
                        child: const Icon(
                          Icons.sos_rounded,
                          color: Color(0xFFDC2626),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bi(
                                lang,
                                'Cuộc gọi khẩn cấp · Tổ Điều phối',
                                '緊急連絡 · NORI配車デスク',
                                'Emergency Call · Dispatch Team',
                              ),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: NoriTheme.text,
                              ),
                            ),
                            Text(
                              bi(
                                lang,
                                'Trực ban điều hành đội xe hỗ trợ 24/7',
                                '24時間年中無休の運行管理ホットライン',
                                '24/7 live fleet operations emergency desk',
                              ),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: NoriTheme.textSub,
                              ),
                            ),
                          ],
                        ),
                      ),
                      InkWell(
                        onTap: () => Navigator.of(dlgCtx).pop(),
                        borderRadius: BorderRadius.circular(14),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close,
                            size: 18,
                            color: NoriTheme.textSub,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 44,
                    child: ElevatedButton.icon(
                      key: const Key('btn_cus_sos_dial_primary'),
                      onPressed: () => _dialDispatch(
                        dlgCtx,
                        store,
                        kPrimaryDispatchPhone,
                        bi(
                          lang,
                          'Tổng đài Tổ Điều phối',
                          '配車デスク代表',
                          'Dispatch Desk',
                        ),
                      ),
                      icon: const Icon(Icons.phone_in_talk_rounded, size: 17),
                      label: Text(
                        bi(
                          lang,
                          'Gọi ngay Tổ Điều phối ($kPrimaryDispatchPhone)',
                          '配車デスクへ発信 ($kPrimaryDispatchPhone)',
                          'Call Dispatch Now ($kPrimaryDispatchPhone)',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 40,
                    child: OutlinedButton.icon(
                      key: const Key('btn_cus_sos_dial_hotline'),
                      onPressed: () => _dialDispatch(
                        dlgCtx,
                        store,
                        kMobileEmergencyPhone,
                        bi(
                          lang,
                          'Hotline Trực ca Khẩn cấp',
                          '緊急当直ホットライン',
                          '24/7 On-Duty Hotline',
                        ),
                      ),
                      icon: const Icon(Icons.support_agent_rounded, size: 16),
                      label: Text(
                        bi(
                          lang,
                          'Hotline Trực ca 24/7 ($kMobileEmergencyPhone)',
                          '緊急当直直通 ($kMobileEmergencyPhone)',
                          '24/7 On-Duty Mobile ($kMobileEmergencyPhone)',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB91C1C),
                        backgroundColor: const Color(0xFFFEF2F2),
                        side: const BorderSide(color: Color(0xFFFECACA)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  if (!isAuth) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 36,
                      child: TextButton.icon(
                        key: const Key('btn_cus_sos_open_chat'),
                        onPressed: () {
                          Navigator.of(dlgCtx).pop();
                          store.setChatSupportTab(true);
                          store.navigate(CustomerScreenId.scrCus009);
                        },
                        icon: const Icon(Icons.chat_bubble_outline, size: 15),
                        label: Text(
                          bi(
                            lang,
                            'Nhắn tin trực tiếp với Tổ Điều phối',
                            '配車デスクとチャットする',
                            'Open 1-on-1 Chat with Dispatch',
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final screen = store.currentScreen;
    final isChat = screen == CustomerScreenId.scrCus009;
    final defaultBottomMargin = screen.isAuth ? 14.0 : (isChat ? 86.0 : 18.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final vw = math.max(120.0, constraints.maxWidth);
        final vh = math.max(120.0, constraints.maxHeight);
        final defaultLeft = vw - _kBtnSize - 10.0;
        final defaultTop =
            (vh - _kBtnSize - defaultBottomMargin).clamp(58.0, vh - _kBtnSize - 8.0);

        final pos = _customPos != null
            ? Offset(
                _customPos!.dx.clamp(8.0, math.max(8.0, vw - _kBtnSize - 8.0)),
                _customPos!.dy.clamp(54.0, math.max(54.0, vh - _kBtnSize - 8.0)),
              )
            : Offset(defaultLeft, defaultTop);

        return Stack(
          children: [
            Positioned(
              left: pos.dx,
              top: pos.dy,
              width: _kBtnSize,
              height: _kBtnSize,
              child: Tooltip(
                message: bi(
                  lang,
                  '🚨 Cuộc gọi khẩn cấp đến Tổ Điều phối',
                  '🚨 配車デスクへ緊急発信',
                  '🚨 Emergency Call to Dispatch Team',
                ),
                child: GestureDetector(
                  key: const Key('btn_cus_emergency_sos'),
                  onTap: () => _openEmergencyDialog(context, store),
                  onPanUpdate: (details) {
                    setState(() {
                      final cur = _customPos ?? pos;
                      _customPos = Offset(
                        (cur.dx + details.delta.dx)
                            .clamp(8.0, math.max(8.0, vw - _kBtnSize - 8.0)),
                        (cur.dy + details.delta.dy)
                            .clamp(54.0, math.max(54.0, vh - _kBtnSize - 8.0)),
                      );
                    });
                  },
                  onPanEnd: (_) {
                    if (_customPos == null) return;
                    final snapLeft = _customPos!.dx + _kBtnSize / 2.0 < vw / 2.0
                        ? 10.0
                        : math.max(10.0, vw - _kBtnSize - 10.0);
                    setState(() {
                      _customPos = Offset(snapLeft, _customPos!.dy);
                    });
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFEF4444), Color(0xFFB91C1C)],
                      ),
                      border: Border.all(color: Colors.white, width: 1.8),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x55DC2626),
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.phone_in_talk_rounded,
                          size: 13.5,
                          color: Colors.white,
                        ),
                        Text(
                          'SOS',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 7.5,
                            fontWeight: FontWeight.w900,
                            height: 1.05,
                            letterSpacing: 0.2,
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
      },
    );
  }
}
