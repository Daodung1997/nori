import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';

class ScrCus009Chat extends StatefulWidget {
  const ScrCus009Chat({super.key});

  @override
  State<ScrCus009Chat> createState() => _ScrCus009ChatState();
}

class _ScrCus009ChatState extends State<ScrCus009Chat> {
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastMsgCount = -1;
  String _lastRoomId = '';

  static const Map<String, Map<AppLang, List<String>>> _quickReplies = {
    'ROOM-TRIP-101': {
      AppLang.vi: [
        'Tôi đang xuống sảnh ngay bây giờ.',
        'Hôm nay nhờ anh đi đường cao tốc nhé.',
        'Khoảng 10 phút nữa tôi xong việc, nhờ anh chuẩn bị xe nhé.',
      ],
      AppLang.ja: [
        '今からロビーへ降ります。',
        '本日は高速道路ルートでお願いします。',
        'あと10分ほどで終わりますので、お車の準備をお願いします。',
      ],
      AppLang.en: [
        'I am coming down to the lobby right now.',
        'Please take the expressway route today.',
        'I will be done in about 10 minutes, please have the car ready.',
      ],
    },
    'ROOM-CUS-ADMIN': {
      AppLang.vi: [
        'Nhờ Admin hỗ trợ điều chỉnh lịch chạy giúp tôi nhé.',
        'Cảm ơn Admin đã hỗ trợ nhanh nhé!',
      ],
      AppLang.ja: [
        '管理者様、配車スケジュールの調整をお願いできますでしょうか。',
        'ありがとうございます。',
      ],
      AppLang.en: [
        'Hi Admin, could you help adjust my trip schedule?',
        'Thank you for the quick support, Admin!',
      ],
    },
  };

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

  void _switchSupportTab(CustomerStore store, bool support) {
    store.setChatSupportTab(support);
    _scrollToBottom();
  }

  @override
  void dispose() {
    _msgCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _send(CustomerStore store, String text) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    final roomId = store.chatSupportTabSelected
        ? store.activeSupportChatRoomId
        : store.activeTripChatRoomId;
    store.sendChatMessage(roomId: roomId, rawText: clean);
    _msgCtrl.clear();
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final isPrivate = store.chatSupportTabSelected;
    final effectiveRoomId =
        isPrivate ? store.activeSupportChatRoomId : store.activeTripChatRoomId;
    final messages = store.messagesForRoom(effectiveRoomId);

    if (_lastRoomId != effectiveRoomId || _lastMsgCount != messages.length) {
      _lastRoomId = effectiveRoomId;
      _lastMsgCount = messages.length;
      if (store.unreadCountForRoom(effectiveRoomId) > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) store.markChatRoomRead(effectiveRoomId);
        });
      }
      _scrollToBottom();
    }

    final quickList = isPrivate
        ? (_quickReplies['ROOM-CUS-ADMIN']![lang] ??
            _quickReplies['ROOM-CUS-ADMIN']![AppLang.vi]!)
        : (_quickReplies['ROOM-TRIP-101']![lang] ??
            _quickReplies['ROOM-TRIP-101']![AppLang.vi]!);

    final activeBk = store.bookings.isNotEmpty ? store.activeHomeBooking : null;
    ChatRoom? activeRoomMeta;
    for (final r in store.chatRooms) {
      if (r.id == effectiveRoomId) {
        activeRoomMeta = r;
        break;
      }
    }
    final drvName = activeBk != null && activeBk.driverId.isNotEmpty
        ? (store.driverById(activeBk.driverId)?.name ??
            (activeRoomMeta != null && activeRoomMeta.driverLabel.isNotEmpty
                ? activeRoomMeta.driverLabel
                : 'Tài xế NORI'))
        : (activeRoomMeta != null && activeRoomMeta.driverLabel.isNotEmpty
            ? activeRoomMeta.driverLabel
            : 'Tài xế NORI');
    final bno = activeBk != null && activeBk.bookingNo.isNotEmpty
        ? activeBk.bookingNo
        : '#1550';
    final selectableTrips = store.homeScenarioBookings
        .where((b) => b.id != 'BK-STANDBY' && b.status != 'cancelled')
        .toList();

    final headerTitle = isPrivate
        ? bi(lang, '🛡️ Hỗ trợ NORI (Customer ⇄ Admin)',
            '🛡️ NORIサポート窓口', '🛡️ NORI Dispatch Support')
        : '$bno · $drvName & Admin';

    return Column(
      children: [
        NoriAppHeader(
          subtitle: bi(
            lang,
            'NORI · App Khách hàng (Chat 3 chiều)',
            'NORI · 顧客アプリ（自動翻訳チャット）',
            'NORI · Customer App (Auto-Translated Chat)',
          ),
          title: headerTitle,
          trailing: NoriHeaderActionBtn(
            label: '⚙️',
            onTap: () => store.navigate(CustomerScreenId.scrCus010),
          ),
        ),

        // Room Switcher Segmented Control
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: NoriTheme.pillBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: NoriTheme.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _RoomTabBtn(
                    label: bi(
                      lang,
                      '👥 Chuyến đi (3 bên)',
                      '👥 運行グループ',
                      '👥 Trip Group (3-Party)',
                    ),
                    active: !isPrivate,
                    onTap: () => _switchSupportTab(store, false),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _RoomTabBtn(
                    label: bi(
                      lang,
                      '🛡️ Hỗ trợ điều phối',
                      '🛡️ サポート窓口',
                      '🛡️ Dispatch Support',
                    ),
                    active: isPrivate,
                    onTap: () => _switchSupportTab(store, true),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!isPrivate && selectableTrips.length >= 2 && activeBk != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Row(
              children: [
                Text(
                  bi(lang, 'Chuyến:', '対象便:', 'Trip:'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: NoriTheme.textSub,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: const Key('sel_cus_chat_trip'),
                    initialValue: selectableTrips.any((t) => t.id == activeBk.id)
                        ? activeBk.id
                        : selectableTrips.first.id,
                    isDense: true,
                    isExpanded: true,
                    items: selectableTrips.map((t) {
                      final roomUnread =
                          store.unreadCountForRoom(store.resolveTripRoomId(t.id));
                      final unreadSuffix = roomUnread > 0 ? ' ($roomUnread mới)' : '';
                      final lbl =
                          '${t.bookingNo} · ${t.date.length >= 10 ? t.date.substring(5) : t.date} ${t.start} · ${t.passenger}$unreadSuffix';
                      return DropdownMenuItem<String>(
                        value: t.id,
                        child: Text(
                          lbl,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      );
                    }).toList(),
                    onChanged: (bkId) {
                      if (bkId != null) {
                        store.setHomeScenario(bkId);
                        store.markChatRoomRead(store.resolveTripRoomId(bkId));
                        _scrollToBottom();
                      }
                    },
                  ),
                ),
              ],
            ),
          ),

        // Message List
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      bi(
                        lang,
                        'Chưa có tin nhắn nào trong phòng này. Hãy gửi tin nhắn để trao đổi trực tiếp (tự động dịch 3 ngôn ngữ)!',
                        'このルームにはまだメッセージがありません。メッセージを送信すると自動翻訳されます。',
                        'No messages in this room yet. Send a message to start chatting (auto-translated)!',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: NoriTheme.textSub,
                      ),
                    ),
                  ),
                )
              : ListView.separated(
                  controller: _scrollCtrl,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  itemCount: messages.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    return _ChatBubbleItem(
                      message: messages[index],
                      appLang: lang,
                      customerName: store.currentUser.name,
                      driverName: drvName,
                    );
                  },
                ),
        ),

        // Quick Reply Chips
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: quickList.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, i) {
              final q = quickList[i];
              return ActionChip(
                onPressed: () => _send(store, q),
                backgroundColor: NoriTheme.surface,
                side: const BorderSide(color: NoriTheme.border),
                visualDensity: VisualDensity.compact,
                label: Text(
                  '⚡ $q',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: NoriTheme.text,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),

        // Input Composer
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: const BoxDecoration(
            color: NoriTheme.surface,
            border: Border(top: BorderSide(color: NoriTheme.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('inp_cus_chat_text'),
                  controller: _msgCtrl,
                  onSubmitted: (v) => _send(store, v),
                  decoration: InputDecoration(
                    hintText: bi(
                      lang,
                      'Nhập tin nhắn (tự dịch VI ⇄ JA ⇄ EN)...',
                      'メッセージを入力（自動翻訳）...',
                      'Type a message (auto-translated)...',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 40,
                child: ElevatedButton(
                  key: const Key('btn_cus_send_chat'),
                  onPressed: () => _send(store, _msgCtrl.text),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: NoriTheme.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: Text(
                    bi(lang, 'Gửi', '送信', 'Send'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoomTabBtn extends StatelessWidget {
  const _RoomTabBtn({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          boxShadow: active ? NoriTheme.cardShadow : null,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? NoriTheme.primary : NoriTheme.textSub,
          ),
        ),
      ),
    );
  }
}

class _ChatBubbleItem extends StatelessWidget {
  const _ChatBubbleItem({
    required this.message,
    required this.appLang,
    required this.customerName,
    required this.driverName,
  });

  final ChatMessage message;
  final AppLang appLang;
  final String customerName;
  final String driverName;

  @override
  Widget build(BuildContext context) {
    final isMe = message.sender == 'cus';
    final isAdmin = message.sender == 'admin';

    final primaryText = message.textFor(appLang);
    final origText = message.originalText;
    final showOriginalBelow =
        message.origLang != appLang.code && origText != primaryText;
    final showTranslatedMeta = !isMe && showOriginalBelow;

    final senderLabel = isMe
        ? bi(
            appLang,
            '👤 Bạn ($customerName)',
            '👤 あなた（$customerName）',
            '👤 You ($customerName)',
          )
        : (isAdmin
            ? bi(appLang, '🛡️ Admin NORI', '🛡️ 管理者 NORI', '🛡️ NORI Admin')
            : bi(
                appLang,
                '🚘 Tài xế ${message.senderName.isNotEmpty ? message.senderName : driverName}',
                '🚘 運転手 ${message.senderName.isNotEmpty ? message.senderName : driverName}',
                '🚘 Driver ${message.senderName.isNotEmpty ? message.senderName : driverName}',
              ));

    final trTag = showTranslatedMeta
        ? bi(
            appLang,
            ' · Tự động dịch từ ${message.origLang.toUpperCase()}',
            ' · ${message.origLang.toUpperCase()}より自動翻訳',
            ' · Auto-translated from ${message.origLang.toUpperCase()}',
          )
        : '';

    final bubbleBg = isMe
        ? NoriTheme.primary
        : (isAdmin ? NoriTheme.adminBubbleBg : Colors.white);
    final bubbleFg = isMe
        ? Colors.white
        : (isAdmin ? NoriTheme.adminBubbleText : NoriTheme.text);
    final bubbleBorder = isMe
        ? Colors.transparent
        : (isAdmin ? NoriTheme.adminBubbleBorder : NoriTheme.border);

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.84,
        ),
        child: Column(
          crossAxisAlignment:
              isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: bubbleBg,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(14),
                  topRight: const Radius.circular(14),
                  bottomLeft: Radius.circular(isMe ? 14 : 4),
                  bottomRight: Radius.circular(isMe ? 4 : 14),
                ),
                border: Border.all(color: bubbleBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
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
                    ),
                  ),
                  if (showOriginalBelow && origText.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    CustomPaint(
                      size: const Size(double.infinity, 1),
                      painter: _DashedLinePainter(
                        color: isMe
                            ? Colors.white.withValues(alpha: 0.40)
                            : const Color(0xFF94A3B8).withValues(alpha: 0.45),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '[${message.origLang.toUpperCase()}] $origText',
                      style: TextStyle(
                        color: isMe
                            ? Colors.white.withValues(alpha: 0.84)
                            : NoriTheme.textSub,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '$senderLabel · ${message.time}$trTag',
              style: const TextStyle(
                fontSize: 10.5,
                color: NoriTheme.textSub,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    const dashWidth = 4.0;
    const dashSpace = 3.0;
    double startX = 0;
    while (startX < size.width) {
      canvas.drawLine(
        Offset(startX, 0),
        Offset((startX + dashWidth).clamp(0.0, size.width), 0),
        paint,
      );
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
