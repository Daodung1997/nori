import 'package:flutter/material.dart';
import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../models/models.dart';
import '../services/nori_transport.dart';
import '../state/customer_store.dart';
import '../widgets/nori_app_header.dart';

class ScrCus009Chat extends StatefulWidget {
  const ScrCus009Chat({super.key});

  @override
  State<ScrCus009Chat> createState() => _ScrCus009ChatState();
}

class _ScrCus009ChatState extends State<ScrCus009Chat> {
  final TextEditingController _msgCtrl = TextEditingController();
  final FocusNode _msgFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastMsgCount = -1;
  String _lastRoomId = '';
  bool _sharingGps = false;

  static const Map<String, Map<AppLang, List<String>>> _quickReplies = {
    'ROOM-TRIP-101': {
      AppLang.vi: [
        'Tôi đang xuống sảnh ngay bây giờ.',
        'Vâng, khoảng 5 phút nữa tôi xuống tới sảnh.',
        'Vui lòng đón tôi tại cổng chính tòa nhà.',
        'Tôi có thêm 1 kiện hành lý lớn, nhờ tài xế hỗ trợ cốp xe.',
        'Hôm nay nhờ anh đi đường cao tốc nhé.',
        'Cảm ơn tài xế rất nhiều!',
      ],
      AppLang.ja: [
        '今からロビーへ降ります。',
        'はい、あと5分ほどでロビーに降ります。',
        'ビルの正面玄関までお迎えをお願いします。',
        '大型スーツケースが1つあります。トランクをお願いします。',
        '本日は高速道路ルートでお願いします。',
        '運転手さん、どうもありがとうございます！',
      ],
      AppLang.en: [
        'I am coming down to the lobby right now.',
        'Okay, I will come down to the lobby in about 5 minutes.',
        "Please pick me up at the building's main entrance.",
        'I have 1 large suitcase, please help with the trunk.',
        'Please take the expressway route today.',
        'Thank you very much, driver!',
      ],
    },
    'ROOM-CUS-ADMIN': {
      AppLang.vi: [
        'Nhờ Admin hỗ trợ điều chỉnh lịch chạy giúp tôi nhé.',
        'Nhờ Admin báo tài xế đón sớm hơn 10 phút giúp tôi.',
        'Cuộc họp kéo dài thêm khoảng 15 phút, nhờ tài xế chờ giúp tôi tại sảnh nhé.',
        'Cảm ơn Admin đã hỗ trợ nhanh nhé!',
      ],
      AppLang.ja: [
        '管理者様、配車スケジュールの調整をお願いできますでしょうか。',
        'お迎え時間を10分早めていただけますでしょうか。',
        '会議が15分ほど長引いております。運転手さんはロビーでお待ちください。',
        'ありがとうございます。',
      ],
      AppLang.en: [
        'Hi Admin, could you help adjust my trip schedule?',
        'Could you ask the driver to pick me up 10 minutes earlier?',
        'My meeting is running 15 minutes late, please ask the driver to wait at the lobby.',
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
    _msgFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _insertQuickPromptForEdit(String phrase) {
    _msgCtrl.value = TextEditingValue(
      text: phrase,
      selection: TextSelection.collapsed(offset: phrase.length),
    );
    _msgFocus.requestFocus();
  }

  ({double lat, double lng}) _fallbackTripCoords(Booking? bk) {
    final r = (bk?.routeVi ?? '').toLowerCase();
    if (r.contains('nội bài') || r.contains('t2')) {
      return (lat: 21.21872, lng: 105.80415);
    }
    if (r.contains('vsip') || r.contains('hải phòng')) {
      return (lat: 20.91025, lng: 106.67140);
    }
    if (r.contains('thăng long')) {
      return (lat: 21.12438, lng: 105.77452);
    }
    if (r.contains('đào tấn') || r.contains('lotte')) {
      return (lat: 21.03192, lng: 105.81244);
    }
    return (lat: 21.02850, lng: 105.85420);
  }

  Future<void> _insertGpsIntoInput(CustomerStore store, Booking? bk) async {
    if (_sharingGps) return;
    setState(() => _sharingGps = true);
    try {
      final live = await requestBrowserGps();
      final coords = live ?? _fallbackTripCoords(bk);
      final latStr = coords.lat.toStringAsFixed(5);
      final lngStr = coords.lng.toStringAsFixed(5);
      final url = 'https://maps.google.com/?q=$latStr,$lngStr';
      final prefix = bi(
        store.lang,
        '📍 Vị trí GPS chia sẻ ($latStr, $lngStr):',
        '📍 共有されたGPS現在地 ($latStr, $lngStr):',
        '📍 Shared GPS Location ($latStr, $lngStr):',
      );
      final current = _msgCtrl.text.trim();
      final nextText = current.isEmpty ? '$prefix $url ' : '$current $url ';
      if (!mounted) return;
      _msgCtrl.value = TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: nextText.length),
      );
      _msgFocus.requestFocus();
    } finally {
      if (mounted) setState(() => _sharingGps = false);
    }
  }

  void _send(CustomerStore store, String text) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    if (!store.chatSupportTabSelected && !store.hasTripGroupChat) {
      return;
    }
    final roomId = store.chatSupportTabSelected
        ? store.activeSupportChatRoomId
        : store.activeTripChatRoomId;
    if (roomId.isEmpty) return;
    store.sendChatMessage(roomId: roomId, rawText: clean);
    _msgCtrl.clear();
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final store = CustomerStoreScope.of(context);
    final lang = store.lang;
    final hasTripGroup = store.hasTripGroupChat;
    final isPrivate = store.chatSupportTabSelected;
    final effectiveRoomId =
        isPrivate ? store.activeSupportChatRoomId : store.activeTripChatRoomId;
    final messages = effectiveRoomId.isEmpty
        ? const <ChatMessage>[]
        : store.messagesForRoom(effectiveRoomId);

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

    final selectableTrips = store.chatEligibleTrips;
    final activeBk = selectableTrips.isNotEmpty
        ? selectableTrips.firstWhere(
            (b) => b.id == store.activeHomeBookingId,
            orElse: () => selectableTrips.first,
          )
        : (store.hasTodayTrip ? store.activeHomeBooking : null);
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
        : (activeRoomMeta != null && activeRoomMeta.bookingNo.isNotEmpty
            ? activeRoomMeta.bookingNo
            : '');

    final headerTitle = isPrivate || !hasTripGroup
        ? bi(lang, '🛡️ Hỗ trợ NORI (Customer ⇄ Admin)',
            '🛡️ NORIサポート窓口', '🛡️ NORI Dispatch Support')
        : '${bno.isNotEmpty ? '$bno · ' : ''}$drvName & Admin';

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
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NoriHeaderActionBtn(
                key: const Key('btn_cus_chat_sound'),
                label: store.soundEnabled ? '🔊' : '🔇',
                onTap: store.toggleAlertSound,
              ),
              const SizedBox(width: 6),
              NoriHeaderActionBtn(
                label: '⚙️',
                onTap: () => store.navigate(CustomerScreenId.scrCus010),
              ),
            ],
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
                    key: const Key('tab_cus_chat_trip_group'),
                    label: hasTripGroup
                        ? bi(
                            lang,
                            '👥 Chuyến đi (3 bên)',
                            '👥 運行グループ',
                            '👥 Trip Group (3-Party)',
                          )
                        : bi(
                            lang,
                            '🔒 Chuyến đi (3 bên)',
                            '🔒 運行グループ（未割当）',
                            '🔒 Trip Group (Locked)',
                          ),
                    active: !isPrivate && hasTripGroup,
                    locked: !hasTripGroup,
                    onTap: () => _switchSupportTab(store, false),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: _RoomTabBtn(
                    key: const Key('tab_cus_chat_support'),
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
        if (!hasTripGroup)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: Container(
              key: const Key('bnr_cus_no_trip_group'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: NoriTheme.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 15,
                    color: NoriTheme.textSub,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      bi(
                        lang,
                        'Chưa có nhóm Chat 3 bên nào (nhóm chỉ mở khi có chuyến xe đã gán tài xế). Bạn có thể trao đổi trực tiếp với Điều phối tại đây.',
                        '3者グループチャットはまだありません（担当運転手の割当後に開きます）。配車サポートとはこちらで連絡可能です。',
                        'No 3-party trip group yet (opens once a driver is assigned). You can message Dispatch Support directly below.',
                      ),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: NoriTheme.textSub,
                        height: 1.35,
                      ),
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
                      isPrivateAdminRoom: isPrivate,
                      customerName: store.currentUser.name,
                      driverName: drvName,
                    );
                  },
                ),
        ),

        // Minimalist Unified Input Composer (hidden if viewing locked 3-party tab without a group)
        if (isPrivate || hasTripGroup)
          Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: const BoxDecoration(
            color: NoriTheme.surface,
            border: Border(top: BorderSide(color: NoriTheme.border)),
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('inp_cus_chat_text'),
                    controller: _msgCtrl,
                    focusNode: _msgFocus,
                    onSubmitted: (v) => _send(store, v),
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 9),
                      hintText: bi(
                        lang,
                        'Nhập tin nhắn...',
                        'メッセージを入力...',
                        'Type a message...',
                      ),
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  key: const Key('sel_cus_quick_prompt'),
                  tooltip: bi(
                    lang,
                    'Câu nhắc thường dùng (chọn để sửa)',
                    '定型文を選択して編集',
                    'Quick prompts (tap to edit)',
                  ),
                  offset: const Offset(0, -180),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  onSelected: _insertQuickPromptForEdit,
                  itemBuilder: (ctx) => quickList
                      .map(
                        (q) => PopupMenuItem<String>(
                          value: q,
                          height: 40,
                          child: Row(
                            children: [
                              const Text(
                                '› ',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: NoriTheme.primary,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  q,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.quickreply_outlined,
                      size: 18,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
                SizedBox(
                  width: 32,
                  height: 32,
                  child: IconButton(
                    key: const Key('btn_cus_share_gps'),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    tooltip: bi(
                      lang,
                      'Chia sẻ vị trí GPS',
                      'GPS現在地を共有',
                      'Share GPS Location',
                    ),
                    onPressed: _sharingGps
                        ? null
                        : () => _insertGpsIntoInput(store, activeBk),
                    icon: _sharingGps
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.my_location_rounded,
                            size: 18,
                            color: Color(0xFF64748B),
                          ),
                  ),
                ),
                const SizedBox(width: 2),
                SizedBox(
                  width: 34,
                  height: 34,
                  child: Material(
                    color: NoriTheme.primary,
                    shape: const CircleBorder(),
                    child: InkWell(
                      key: const Key('btn_cus_send_chat'),
                      customBorder: const CircleBorder(),
                      onTap: () => _send(store, _msgCtrl.text),
                      child: const Icon(
                        Icons.send_rounded,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RoomTabBtn extends StatelessWidget {
  const _RoomTabBtn({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.locked = false,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: locked ? 0.58 : 1.0,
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
      ),
    );
  }
}

class _ChatBubbleItem extends StatelessWidget {
  const _ChatBubbleItem({
    required this.message,
    required this.appLang,
    required this.isPrivateAdminRoom,
    required this.customerName,
    required this.driverName,
  });

  final ChatMessage message;
  final AppLang appLang;
  final bool isPrivateAdminRoom;
  final String customerName;
  final String driverName;

  static final RegExp _gpsUrlRe = RegExp(
    r'https?://(?:www\.)?(?:maps\.google\.com/\?q=[-0-9.,]+|google\.com/maps\S*)',
    caseSensitive: false,
  );

  ({bool isRead, String label}) _buildReadReceipt() {
    final isMe = message.sender == 'cus';
    if (isMe) {
      if (isPrivateAdminRoom) {
        final admTime = message.readByAdminTime;
        if (admTime != null && admTime.isNotEmpty) {
          return (
            isRead: true,
            label: bi(
              appLang,
              'Admin đã đọc lúc $admTime',
              '管理者既読 $admTime',
              'Admin read $admTime',
            ),
          );
        }
        return (
          isRead: false,
          label: bi(appLang, 'Chưa đọc', '未読', 'Unread'),
        );
      }
      final drvTime = message.readByDrvTime;
      final admTime = message.readByAdminTime;
      if (drvTime != null &&
          drvTime.isNotEmpty &&
          admTime != null &&
          admTime.isNotEmpty) {
        return (
          isRead: true,
          label: bi(
            appLang,
            'Đã đọc · TX $drvTime · ĐP $admTime',
            '既読 · 運転手 $drvTime · 管理 $admTime',
            'Read · Drv $drvTime · Adm $admTime',
          ),
        );
      }
      if (drvTime != null && drvTime.isNotEmpty) {
        return (
          isRead: true,
          label: bi(
            appLang,
            'Tài xế đã đọc lúc $drvTime',
            '運転手既読 $drvTime',
            'Driver read at $drvTime',
          ),
        );
      }
      if (admTime != null && admTime.isNotEmpty) {
        return (
          isRead: true,
          label: bi(
            appLang,
            'Admin đọc $admTime · TX chưa đọc',
            '管理既読 $admTime · 運転手未読',
            'Admin read $admTime · Drv unread',
          ),
        );
      }
      return (
        isRead: false,
        label: bi(appLang, 'Chưa đọc', '未読', 'Unread'),
      );
    }

    final seenTime = message.readByCusTime ?? message.time;
    return (
      isRead: true,
      label: bi(
        appLang,
        'Đã đọc $seenTime',
        '既読 $seenTime',
        'Read $seenTime',
      ),
    );
  }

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
                  if (_gpsUrlRe.firstMatch(primaryText) != null) ...[
                    const SizedBox(height: 7),
                    InkWell(
                      onTap: () {
                        final match = _gpsUrlRe.firstMatch(primaryText);
                        if (match != null) {
                          openExternalUrl(match.group(0)!);
                        }
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: isMe
                              ? Colors.white.withValues(alpha: 0.20)
                              : const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isMe
                                ? Colors.white.withValues(alpha: 0.35)
                                : const Color(0xFFBFDBFE),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.location_on_rounded,
                              size: 14,
                              color: isMe ? Colors.white : NoriTheme.primary,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                bi(
                                  appLang,
                                  'Mở vị trí GPS trên Bản đồ ↗',
                                  'マップでGPS位置を開く ↗',
                                  'Open GPS Location on Map ↗',
                                ),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      isMe ? Colors.white : NoriTheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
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
            Wrap(
              spacing: 6,
              runSpacing: 2,
              alignment: isMe ? WrapAlignment.end : WrapAlignment.start,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$senderLabel · ${message.time}$trTag',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: NoriTheme.textSub,
                  ),
                ),
                Builder(
                  builder: (_) {
                    final receipt = _buildReadReceipt();
                    final color = receipt.isRead
                        ? const Color(0xFF059669)
                        : const Color(0xFF64748B);
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          receipt.isRead
                              ? Icons.done_all_rounded
                              : Icons.done_rounded,
                          size: 13.5,
                          color: color,
                        ),
                        const SizedBox(width: 2.5),
                        Text(
                          receipt.label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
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
