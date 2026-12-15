import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../models/nori_models.dart';
import '../state/driver_store.dart';
import '../widgets/nori_driver_chrome.dart';

/// SCR_DRV_006 — Driver 3-Party Auto-Translated Chat
/// (`ROOM-TRIP-101` Tanaka Kenji, `ROOM-TRIP-105` Mr. Arino Airport, `ROOM-DRV-ADMIN` Dispatch Desk)
class ScrDrv006Chat extends StatefulWidget {
  const ScrDrv006Chat({super.key, required this.store});

  final DriverStore store;

  @override
  State<ScrDrv006Chat> createState() => _ScrDrv006ChatState();
}

class _ScrDrv006ChatState extends State<ScrDrv006Chat> {
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastMsgCount = -1;
  String _lastRoomId = '';

  DriverStore get _store => widget.store;

  @override
  void initState() {
    super.initState();
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _sendText(String text, String roomId) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    _store.sendDriverChatMessage(roomId, clean);
    _msgCtrl.clear();
    _scrollToBottom();
  }

  String _stepStatusTag(TripStep step) {
    if (step == TripStep.onboard || step == TripStep.pickup) {
      return _store.bi(' (Đang chạy)', '（運行中）', ' (Active)');
    }
    if (step == TripStep.done) {
      return _store.bi(' (Hoàn thành)', '（完了）', ' (Done)');
    }
    return '';
  }

  List<String> _quickReplies(bool isAdminRoom, AppLang lang) {
    if (isAdminRoom) {
      return switch (lang) {
        AppLang.vi => const [
            'Admin ơi, nhờ hỗ trợ xác nhận thông tin chuyến tiếp theo giúp em ạ.',
            'Em đã thu đủ tiền mặt của khách và đang về bãi ạ.',
          ],
        AppLang.ja => const [
            '管理者様、次の便の詳細確認をお願いできますでしょうか。',
            '現金回収を完了し、車庫へ戻っております。',
          ],
        AppLang.en => const [
            'Hi Admin, please help confirm the details for my next trip.',
            'Cash collected and heading back to the depot.',
          ],
      };
    }

    return switch (lang) {
      AppLang.vi => const [
          'Tôi đã đến điểm đón trước sảnh ạ.',
          'Đường đang kẹt xe nhẹ, em đến trễ khoảng 5 phút ạ.',
          'Anh/chị vui lòng đợi ở cổng chính giúp em nhé.',
        ],
      AppLang.ja => const [
          '正面ロビーの迎車場所に到着しました。',
          '少し渋滞しているため、到着が5分ほど遅れます。',
          '正門の前でお待ちいただけますでしょうか。',
        ],
      AppLang.en => const [
          'I have arrived at the main lobby pickup point.',
          'There is light traffic, so I will be about 5 minutes late.',
          'Could you please wait in front of the main gate?',
        ],
    };
  }

  String _passengerNameForRoom(String roomId) {
    if (roomId == 'ROOM-TRIP-105') return 'Mr. Arino';
    if (roomId == 'ROOM-TRIP-101') return 'Tanaka Kenji';
    for (final r in _store.chatRooms) {
      if (r.id == roomId && r.customerLabel.isNotEmpty) {
        return r.customerLabel;
      }
    }
    for (final b in _store.bookings) {
      if (_store.resolveRoomIdForBooking(b.id) == roomId) {
        return b.passenger;
      }
    }
    return _store.activeBooking.passenger;
  }

  @override
  Widget build(BuildContext context) {
    final activeRoomId = _store.activeChatRoomId;
    final adminRoomId = _store.activeDriverAdminRoomId;
    final isAdminRoom =
        activeRoomId == 'ROOM-DRV-ADMIN' || activeRoomId == adminRoomId || activeRoomId.startsWith('ROOM-DRV-ADMIN-');
    final lang = _store.lang;
    final rooms = _store.chatRooms;
    final activeRoom = rooms.firstWhere(
      (r) => r.id == activeRoomId,
      orElse: () => rooms.isNotEmpty
          ? rooms.first
          : ChatRoom(
              id: adminRoomId,
              type: 'drv_admin',
              bookingNo: 'ADMIN',
              titleVi: 'Điều hành NORI',
              titleJa: 'NORI配車デスク',
              titleEn: 'NORI Dispatch Desk',
            ),
    );
    final chatTrips = _store.todayTripsForCurrentDriver
        .where((b) => !b.isWalkIn)
        .toList();
    final selectedTrip = chatTrips.firstWhere(
      (t) => _store.resolveRoomIdForBooking(t.id) == activeRoomId,
      orElse: () =>
          chatTrips.isNotEmpty ? chatTrips.first : _store.activeBooking,
    );
    final selectedTripRoomId = _store.resolveRoomIdForBooking(selectedTrip.id);
    final effectiveRoomId = isAdminRoom ? adminRoomId : selectedTripRoomId;
    final messages = _store.messagesForRoom(effectiveRoomId);

    if (_lastRoomId != effectiveRoomId || _lastMsgCount != messages.length) {
      _lastRoomId = effectiveRoomId;
      _lastMsgCount = messages.length;
      if (_store.unreadCountForRoom(effectiveRoomId) > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _store.markChatRoomRead(effectiveRoomId);
        });
      }
      _scrollToBottom();
    }
    final quickChips = _quickReplies(isAdminRoom, lang);
    final passengerName = !isAdminRoom && chatTrips.isNotEmpty
        ? selectedTrip.passenger
        : _passengerNameForRoom(effectiveRoomId);

    final headerTitle = isAdminRoom
        ? _store.bi('Điều hành NORI', 'NORI配車デスク', 'NORI Dispatch Desk')
        : '${chatTrips.isNotEmpty ? selectedTrip.bookingNo : activeRoom.bookingNo} · $passengerName & ${_store.bi('Admin', '管理者', 'Admin')}';

    return Column(
      children: [
        NoriDriverHeader(
          store: _store,
          subtitle: _store.bi(
            'NORI · App Tài xế',
            'NORI · 運転手アプリ',
            'NORI · Driver App',
          ),
          title: headerTitle,
          showSettingsButton: true,
        ),

        // 1. Mode Switcher (Trip Group vs Dispatch Desk) + Room Switcher Chips
        Container(
          color: NoriColors.phoneBg,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    key: const ValueKey('tab_drv_chat_room'),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: NoriColors.surfaceMuted,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: NoriColors.border),
                    ),
                    child: Row(
                      children: [
                        _SegmentTabButton(
                          label: _store.bi(
                            '👥 Chuyến đi (3 bên)',
                            '👥 運行グループ',
                            '👥 Trip Chat (3-Way)',
                          ),
                          isActive: !isAdminRoom,
                          onTap: () {
                            if (isAdminRoom) {
                              final fallbackRoom = chatTrips.isNotEmpty
                                  ? _store.resolveRoomIdForBooking(
                                      chatTrips.first.id,
                                    )
                                  : 'ROOM-TRIP-101';
                              _store.selectChatRoom(fallbackRoom);
                              _scrollToBottom();
                            }
                          },
                        ),
                        const SizedBox(width: 4),
                        _SegmentTabButton(
                          label: _store.bi(
                            '🛡️ Điều phối (Admin)',
                            '🛡️ 配車デスク',
                            '🛡️ Dispatch Desk',
                          ),
                          isActive: isAdminRoom,
                          onTap: () {
                            _store.selectChatRoom(adminRoomId);
                            _scrollToBottom();
                          },
                        ),
                      ],
                    ),
                  ),
                  if (!isAdminRoom && chatTrips.length >= 2) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          _store.bi('Chuyến:', '対象便:', 'Trip:'),
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: NoriColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: const ValueKey('sel_drv_chat_trip'),
                            initialValue: selectedTrip.id,
                            isDense: true,
                            isExpanded: true,
                            items: chatTrips.map((t) {
                              final lbl =
                                  '${t.bookingNo} · ${t.start} ${t.passenger}${_stepStatusTag(t.tripStep)}';
                              return DropdownMenuItem<String>(
                                value: t.id,
                                child: Text(
                                  lbl,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              );
                            }).toList(),
                            onChanged: (bkId) {
                              if (bkId != null) {
                                _store.selectBooking(bkId);
                                _store.selectChatRoom(
                                  _store.resolveRoomIdForBooking(bkId),
                                );
                                _scrollToBottom();
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

        const Divider(color: NoriColors.border, height: 1),

        // 2. Chat Message List with Auto-Translation + Original Language Subtext
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: messages.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _store.bi(
                            'Chưa có tin nhắn nào trong chuyến này. Hãy gửi lời chào khách!',
                            'この運行のメッセージはまだありません。',
                            'No messages for this trip yet.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13,
                            color: NoriColors.textSub,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      key: const ValueKey('lst_drv_chat_msgs'),
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                      itemCount: messages.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final m = messages[index];
                        return _ChatBubbleRow(
                          message: m,
                          uiLang: lang,
                          passengerName: passengerName,
                          driverName: _store.currentDriver.name,
                          store: _store,
                        );
                      },
                    ),
            ),
          ),
        ),

        // 3. 1-Tap Quick-Reply Chips & Message Input Bar
        Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: NoriColors.border)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    key: const ValueKey('bar_drv_quick'),
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: quickChips.map((chip) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            onTap: () => _sendText(chip, effectiveRoomId),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: NoriColors.phoneBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: NoriColors.border),
                              ),
                              child: Text(
                                '⚡ $chip',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: NoriColors.text,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('inp_drv_chat_text'),
                          controller: _msgCtrl,
                          maxLength: 500,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (v) => _sendText(v, effectiveRoomId),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: _store.bi(
                              'Nhập tin nhắn (Tự động dịch VI/JA/EN)...',
                              'メッセージを入力（自動翻訳）...',
                              'Type a message (Auto-translated)...',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 40,
                        child: FilledButton(
                          key: const ValueKey('btn_drv_send_chat'),
                          onPressed: () =>
                              _sendText(_msgCtrl.text, effectiveRoomId),
                          style: FilledButton.styleFrom(
                            backgroundColor: NoriColors.teal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: Text(
                            _store.bi('Gửi', '送信', 'Send'),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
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

        NoriDriverBottomNav(store: _store),
      ],
    );
  }
}

class _SegmentTabButton extends StatelessWidget {
  const _SegmentTabButton({
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  final String label;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isActive ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: isActive
                ? const [
                    BoxShadow(
                      color: Color(0x140F172A),
                      blurRadius: 3,
                      offset: Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              color: isActive ? NoriColors.tealDark : NoriColors.textSub,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatBubbleRow extends StatelessWidget {
  const _ChatBubbleRow({
    required this.message,
    required this.uiLang,
    required this.passengerName,
    required this.driverName,
    required this.store,
  });

  final ChatMessage message;
  final AppLang uiLang;
  final String passengerName;
  final String driverName;
  final DriverStore store;

  @override
  Widget build(BuildContext context) {
    final isMe = message.isDriver;
    final isAdmin = message.isAdmin;

    final primaryText = message.textFor(uiLang);
    final origText = message.originalText;
    final showOriginalBlock =
        message.origLang != uiLang.code && origText != primaryText;
    final showTranslatedMeta = !isMe && showOriginalBlock;

    final bubbleBg = isMe
        ? NoriColors.teal
        : (isAdmin ? NoriColors.indigoBg : Colors.white);
    final bubbleFg = isMe
        ? Colors.white
        : (isAdmin ? NoriColors.indigoText : NoriColors.text);
    final borderColor = isMe
        ? NoriColors.teal
        : (isAdmin ? NoriColors.indigoBorder : NoriColors.border);

    final senderLabel = isMe
        ? store.bi(
            '🚘 Bạn ($driverName)',
            '🚘 あなた（運転手）',
            '🚘 You ($driverName)',
          )
        : (isAdmin
            ? store.bi('🛡️ Admin NORI', '🛡️ 管理者 NORI', '🛡️ NORI Admin')
            : '👤 ${message.senderName.isNotEmpty ? message.senderName : passengerName}');

    final trSuffix = showTranslatedMeta
        ? store.bi(
            ' · Tự động dịch từ ${message.origLang.toUpperCase()}',
            ' · ${message.origLang.toUpperCase()}より自動翻訳',
            ' · Auto-translated from ${message.origLang.toUpperCase()}',
          )
        : '';

    return Column(
      crossAxisAlignment:
          isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: bubbleBg,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(isMe ? 14 : 4),
                bottomRight: Radius.circular(isMe ? 4 : 14),
              ),
              border: Border.all(color: borderColor),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D000000),
                  blurRadius: 2,
                  offset: Offset(0, 1),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  primaryText,
                  style: TextStyle(
                    color: bubbleFg,
                    fontSize: 13.5,
                    height: 1.42,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (showOriginalBlock) ...[
                  const SizedBox(height: 6),
                  CustomPaint(
                    painter: _ChatDashedDividerPainter(
                      color: isMe
                          ? const Color(0x66FFFFFF)
                          : const Color(0x8894A3B8),
                    ),
                    child: const SizedBox(width: double.infinity, height: 1),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '[${message.origLang.toUpperCase()}] $origText',
                    style: TextStyle(
                      color: isMe
                          ? const Color(0xDBFFFFFF)
                          : NoriColors.textSub,
                      fontSize: 11,
                      height: 1.38,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          '$senderLabel · ${message.time}$trSuffix',
          style: const TextStyle(
            fontSize: 10.5,
            color: NoriColors.textSub,
          ),
        ),
      ],
    );
  }
}

class _ChatDashedDividerPainter extends CustomPainter {
  const _ChatDashedDividerPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dashW = 4.0;
    const gapW = 3.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, 0),
        Offset((x + dashW).clamp(0, size.width), 0),
        paint,
      );
      x += dashW + gapW;
    }
  }

  @override
  bool shouldRepaint(covariant _ChatDashedDividerPainter oldDelegate) =>
      oldDelegate.color != color;
}
