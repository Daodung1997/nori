import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../services/nori_transport.dart';
import '../state/driver_store.dart';

/// Compact, draggable persistent Emergency Call button (`36×36`) mounted in
/// `NoriDriverApp` so drivers can call the NORI 24/7 Dispatch Desk immediately
/// from every screen (`SCR_DRV_001`..`SCR_DRV_007`).
class NoriDriverEmergencyOverlay extends StatefulWidget {
  const NoriDriverEmergencyOverlay({
    super.key,
    required this.store,
  });

  final DriverStore store;

  @override
  State<NoriDriverEmergencyOverlay> createState() =>
      _NoriDriverEmergencyOverlayState();
}

class _NoriDriverEmergencyOverlayState
    extends State<NoriDriverEmergencyOverlay> {
  static const String kPrimaryDispatchPhone = '024-3888-1111';
  static const String kMobileEmergencyPhone = '0901-000-115';
  static const double _kBtnSize = 36.0;

  Offset? _customPos;

  void _dialDispatch(
    BuildContext dialogCtx,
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
      widget.store.emitToast(
        widget.store.bi(
          '🚨 Đang kết nối cuộc gọi khẩn cấp tới $label ($phone)...',
          '🚨 $label ($phone) へ緊急発信中...',
          '🚨 Launching emergency call to $label ($phone)...',
        ),
        forceType: NoriMsgType.warning,
      );
    }
  }

  Future<void> _openEmergencyDialog(BuildContext context) async {
    final store = widget.store;
    final isAuth = const {
      'SCR_DRV_001',
      'SCR_DRV_002',
      'SCR_DRV_003',
    }.contains(store.currentScreenId);

    await showDialog<void>(
      context: context,
      builder: (dlgCtx) {
        return Dialog(
          key: const ValueKey('dlg_drv_emergency_sos'),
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
                              store.bi(
                                'Cuộc gọi khẩn cấp · Tổ Điều phối',
                                '緊急連絡 · NORI配車デスク',
                                'Emergency Call · Dispatch Team',
                              ),
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: NoriColors.text,
                              ),
                            ),
                            Text(
                              store.bi(
                                'Báo sự cố xe, kẹt xe, đổi xe BU hoặc hỗ trợ gấp 24/7',
                                '車両トラブル・代替車（BU）手配・24時間緊急連絡',
                                'Vehicle breakdown, BU swap & 24/7 dispatch hotline',
                              ),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: NoriColors.textMuted,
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
                            color: NoriColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 44,
                    child: FilledButton.icon(
                      key: const ValueKey('btn_drv_sos_dial_primary'),
                      onPressed: () => _dialDispatch(
                        dlgCtx,
                        kPrimaryDispatchPhone,
                        store.bi(
                          'Tổng đài Tổ Điều phối',
                          '配車デスク代表',
                          'Dispatch Desk',
                        ),
                      ),
                      icon: const Icon(Icons.phone_in_talk_rounded, size: 17),
                      label: Text(
                        store.bi(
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
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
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
                      key: const ValueKey('btn_drv_sos_dial_hotline'),
                      onPressed: () => _dialDispatch(
                        dlgCtx,
                        kMobileEmergencyPhone,
                        store.bi(
                          'Hotline Trực ca Khẩn cấp',
                          '緊急当直ホットライン',
                          '24/7 On-Duty Hotline',
                        ),
                      ),
                      icon: const Icon(Icons.support_agent_rounded, size: 16),
                      label: Text(
                        store.bi(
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
                        key: const ValueKey('btn_drv_sos_open_chat'),
                        onPressed: () {
                          Navigator.of(dlgCtx).pop();
                          store.navigateTo(
                            'SCR_DRV_006',
                            chatRoomId: store.activeDriverAdminRoomId,
                          );
                        },
                        icon: const Icon(Icons.chat_bubble_outline, size: 15),
                        label: Text(
                          store.bi(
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
    final store = widget.store;
    final scr = store.currentScreenId;
    final isAuth =
        const {'SCR_DRV_001', 'SCR_DRV_002', 'SCR_DRV_003'}.contains(scr);
    final isChat = scr == 'SCR_DRV_006';
    final defaultBottomMargin = isAuth ? 14.0 : (isChat ? 136.0 : 74.0);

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
                message: store.bi(
                  '🚨 Cuộc gọi khẩn cấp đến Tổ Điều phối',
                  '🚨 配車デスクへ緊急発信',
                  '🚨 Emergency Call to Dispatch Team',
                ),
                child: GestureDetector(
                  key: const ValueKey('btn_drv_emergency_sos'),
                  onTap: () => _openEmergencyDialog(context),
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
