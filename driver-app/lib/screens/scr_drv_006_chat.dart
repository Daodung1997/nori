import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_driver_theme.dart';
import '../models/nori_models.dart';
import '../services/nori_transport.dart';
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
  final FocusNode _msgFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastMsgCount = -1;
  String _lastRoomId = '';
  bool _sharingGps = false;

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

  ({double lat, double lng}) _fallbackDriverCoords(Booking bk) {
    final r = bk.routeVi.toLowerCase();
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

  Future<void> _insertGpsIntoInput(Booking bk) async {
    if (_sharingGps) return;
    setState(() => _sharingGps = true);
    try {
      final live = await requestBrowserGps();
      final coords = live ?? _fallbackDriverCoords(bk);
      final latStr = coords.lat.toStringAsFixed(5);
      final lngStr = coords.lng.toStringAsFixed(5);
      final url = 'https://maps.google.com/?q=$latStr,$lngStr';
      final prefix = _store.bi(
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
          'Xe đã đỗ tại sảnh B, cột số 3.',
          'Đường đang kẹt xe nhẹ, em đến trễ khoảng 5 phút ạ.',
          'Anh/chị vui lòng đợi ở cổng chính giúp em nhé.',
          'Đã rõ, tôi đang đỗ chờ ở bãi đón Quốc tế T2.',
          'Quý khách vui lòng kiểm tra lại hành lý cá nhân trước khi xuống xe nhé.',
        ],
      AppLang.ja => const [
          '正面ロビーの迎車場所に到着しました。',
          '車はBロビーの3番柱に停車しています。',
          '少し渋滞しているため、到着が5分ほど遅れます。',
          '正門の前でお待ちいただけますでしょうか。',
          '了解しました。国際線T2ターミナルの待機エリアでお待ちしています。',
          'お降りの際はお忘れ物がないかご確認ください。',
        ],
      AppLang.en => const [
          'I have arrived at the main lobby pickup point.',
          'The car is parked at Lobby B, Pillar 3.',
          'There is light traffic, so I will be about 5 minutes late.',
          'Could you please wait in front of the main gate?',
          'Understood, I am waiting at the T2 International pickup zone.',
          'Please check your personal belongings before exiting the vehicle.',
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
    final hasTripGroup = _store.hasDriverTripGroupChat;
    final isAdminRoom = !hasTripGroup || _store.isDriverAdminRoomId(activeRoomId);
    final lang = _store.lang;
    final rooms = _store.chatRooms;
    final activeRoom = rooms.firstWhere(
      (r) => r.id == activeRoomId,
      orElse: () => _store.driverTripGroupRooms.isNotEmpty && !isAdminRoom
          ? _store.driverTripGroupRooms.first
          : ChatRoom(
              id: adminRoomId,
              type: 'drv_admin',
              bookingNo: 'ADMIN',
              titleVi: 'Điều hành NORI',
              titleJa: 'NORI配車デスク',
              titleEn: 'NORI Dispatch Desk',
            ),
    );
    final chatTrips = _store.driverChatEligibleTrips;
    final selectedTrip = chatTrips.isNotEmpty
        ? chatTrips.firstWhere(
            (t) => _store.resolveRoomIdForBooking(t.id) == activeRoomId,
            orElse: () => chatTrips.first,
          )
        : _store.activeBooking;
    final selectedTripRoomId = chatTrips.isNotEmpty
        ? _store.resolveRoomIdForBooking(selectedTrip.id)
        : (_store.driverTripGroupRooms.isNotEmpty
            ? _store.driverTripGroupRooms.first.id
            : '');
    final effectiveRoomId = isAdminRoom ? adminRoomId : selectedTripRoomId;
    final messages = effectiveRoomId.isEmpty
        ? const <ChatMessage>[]
        : _store.messagesForRoom(effectiveRoomId);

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
          trailing: InkWell(
            key: const ValueKey('btn_drv_chat_sound'),
            onTap: _store.toggleAlertSound,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0x2EFFFFFF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _store.soundEnabled ? '🔊' : '🔇',
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ),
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
                          key: const ValueKey('tab_drv_chat_trip_group'),
                          label: hasTripGroup
                              ? _store.bi(
                                  '👥 Chuyến đi (3 bên)',
                                  '👥 運行グループ',
                                  '👥 Trip Chat (3-Way)',
                                )
                              : _store.bi(
                                  '🔒 Chuyến đi (3 bên)',
                                  '🔒 運行グループ（未割当）',
                                  '🔒 Trip Chat (Locked)',
                                ),
                          isActive: !isAdminRoom && hasTripGroup,
                          isLocked: !hasTripGroup,
                          onTap: () {
                            if (!hasTripGroup) {
                              _store.selectChatRoom('__LOCKED_TRIP_GROUP__');
                              return;
                            }
                            if (isAdminRoom) {
                              final fallbackRoom = chatTrips.isNotEmpty
                                  ? _store.resolveRoomIdForBooking(
                                      chatTrips.first.id,
                                    )
                                  : _store.driverTripGroupRooms.first.id;
                              _store.selectChatRoom(fallbackRoom);
                              _scrollToBottom();
                            }
                          },
                        ),
                        const SizedBox(width: 4),
                        _SegmentTabButton(
                          key: const ValueKey('tab_drv_chat_admin'),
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
                  if (!hasTripGroup) ...[
                    const SizedBox(height: 7),
                    Container(
                      key: const ValueKey('bnr_drv_no_trip_group'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: NoriColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.lock_outline_rounded,
                            size: 15,
                            color: NoriColors.textSub,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              _store.bi(
                                'Chưa có nhóm Chat 3 bên nào (chỉ mở khi có chuyến xe khách App được phân công). Bạn vẫn có thể nhắn trực tiếp với Điều phối tại đây.',
                                '3者グループチャットはまだありません（アプリ顧客の配車割当後に開きます）。配車デスクとはこちらで連絡可能です。',
                                'No 3-party trip group yet (opens once an app-passenger trip is assigned). You can message Dispatch Desk directly below.',
                              ),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: NoriColors.textSub,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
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
                          isAdminRoom: isAdminRoom,
                          passengerName: passengerName,
                          driverName: _store.currentDriver.name,
                          store: _store,
                        );
                      },
                    ),
            ),
          ),
        ),

        // 3. Minimalist Unified Input Composer (hidden if viewing locked 3-party tab without a group)
        if (isAdminRoom || hasTripGroup)
          Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: NoriColors.border)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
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
                        key: const ValueKey('inp_drv_chat_text'),
                        controller: _msgCtrl,
                        focusNode: _msgFocus,
                        maxLength: 500,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (v) => _sendText(v, effectiveRoomId),
                        style: const TextStyle(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 9),
                          counterText: '',
                          hintText: _store.bi(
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
                      key: const ValueKey('sel_drv_quick_prompt'),
                      tooltip: _store.bi(
                        'Câu nhắc thường dùng (chọn để sửa)',
                        '定型文を選択して編集',
                        'Quick prompts (tap to edit)',
                      ),
                      offset: const Offset(0, -180),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      onSelected: _insertQuickPromptForEdit,
                      itemBuilder: (ctx) => quickChips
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
                                      color: NoriColors.teal,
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
                        key: const ValueKey('btn_drv_share_gps'),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        tooltip: _store.bi(
                          'Chia sẻ vị trí GPS',
                          'GPS現在地を共有',
                          'Share GPS Location',
                        ),
                        onPressed: _sharingGps
                            ? null
                            : () => _insertGpsIntoInput(selectedTrip),
                        icon: _sharingGps
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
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
                        color: NoriColors.teal,
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const ValueKey('btn_drv_send_chat'),
                          customBorder: const CircleBorder(),
                          onTap: () =>
                              _sendText(_msgCtrl.text, effectiveRoomId),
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
          ),
        ),

        NoriDriverBottomNav(store: _store),
      ],
    );
  }
}

class _SegmentTabButton extends StatelessWidget {
  const _SegmentTabButton({
    super.key,
    required this.label,
    required this.isActive,
    required this.onTap,
    this.isLocked = false,
  });

  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final bool isLocked;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Opacity(
          opacity: isLocked ? 0.58 : 1.0,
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
      ),
    );
  }
}

class _ChatBubbleRow extends StatelessWidget {
  const _ChatBubbleRow({
    required this.message,
    required this.uiLang,
    required this.isAdminRoom,
    required this.passengerName,
    required this.driverName,
    required this.store,
  });

  final ChatMessage message;
  final AppLang uiLang;
  final bool isAdminRoom;
  final String passengerName;
  final String driverName;
  final DriverStore store;

  static final RegExp _gpsUrlRe = RegExp(
    r'https?://(?:www\.)?(?:maps\.google\.com/\?q=[-0-9.,]+|google\.com/maps\S*)',
    caseSensitive: false,
  );

  ({bool isRead, String label}) _buildReadReceipt() {
    if (message.isDriver) {
      if (isAdminRoom) {
        final admTime = message.readByAdminTime;
        if (admTime != null && admTime.isNotEmpty) {
          return (
            isRead: true,
            label: store.bi(
              'Admin đã đọc lúc $admTime',
              '管理者既読 $admTime',
              'Admin read $admTime',
            ),
          );
        }
        return (
          isRead: false,
          label: store.bi('Chưa đọc', '未読', 'Unread'),
        );
      }
      final cusTime = message.readByCusTime;
      final admTime = message.readByAdminTime;
      if (cusTime != null &&
          cusTime.isNotEmpty &&
          admTime != null &&
          admTime.isNotEmpty) {
        return (
          isRead: true,
          label: store.bi(
            'Đã đọc · KH $cusTime · ĐP $admTime',
            '既読 · 顧客 $cusTime · 管理 $admTime',
            'Read · Cus $cusTime · Adm $admTime',
          ),
        );
      }
      if (cusTime != null && cusTime.isNotEmpty) {
        return (
          isRead: true,
          label: store.bi(
            'Khách đã đọc lúc $cusTime',
            '顧客既読 $cusTime',
            'Customer read at $cusTime',
          ),
        );
      }
      if (admTime != null && admTime.isNotEmpty) {
        return (
          isRead: true,
          label: store.bi(
            'Admin đọc $admTime · KH chưa đọc',
            '管理既読 $admTime · 顧客未読',
            'Admin read $admTime · Cus unread',
          ),
        );
      }
      return (
        isRead: false,
        label: store.bi('Chưa đọc', '未読', 'Unread'),
      );
    }

    final seenTime = message.readByDrvTime ?? message.time;
    return (
      isRead: true,
      label: store.bi(
        'Đã đọc $seenTime',
        '既読 $seenTime',
        'Read $seenTime',
      ),
    );
  }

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
                            ? const Color(0x33FFFFFF)
                            : NoriColors.tealLight,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isMe
                              ? const Color(0x59FFFFFF)
                              : const Color(0xFF99F6E4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.location_on_rounded,
                            size: 14,
                            color: isMe ? Colors.white : NoriColors.tealDark,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              store.bi(
                                'Mở vị trí GPS trên Bản đồ ↗',
                                'マップでGPS位置を開く ↗',
                                'Open GPS Location on Map ↗',
                              ),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color:
                                    isMe ? Colors.white : NoriColors.tealDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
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
        Wrap(
          spacing: 6,
          runSpacing: 2,
          alignment: isMe ? WrapAlignment.end : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '$senderLabel · ${message.time}$trSuffix',
              style: const TextStyle(
                fontSize: 10.5,
                color: NoriColors.textSub,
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
