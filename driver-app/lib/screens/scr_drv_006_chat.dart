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

  static const List<_DrvQuickPromptDef> _driverQuickPrompts = [
    // 0. Giao tiếp trực tiếp trên xe (In-Car Voice Conversation)
    _DrvQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forAdmin: false,
      vi: 'Xin mời anh/chị thắt dây an toàn, chúng ta bắt đầu xuất phát ạ.',
      ja: 'シートベルトをお締めください。それでは出発いたします。',
      en: 'Please fasten your seatbelt; we are departing now.',
    ),
    _DrvQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forAdmin: false,
      vi: 'Nhiệt độ điều hòa trong xe hiện tại đã vừa ý anh/chị chưa ạ?',
      ja: '車内のエアコンの温度はいかがでしょうか？',
      en: 'Is the air conditioning temperature comfortable for you?',
    ),
    _DrvQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forAdmin: false,
      vi: 'Phía trước cấm dừng đỗ, em xin tiến lên khoảng 30m để trả anh/chị an toàn nhé.',
      ja: 'この場所は駐停車禁止のため、30mほど先で安全にお降ろしします。',
      en: 'Stopping is prohibited here; I will pull forward 30m to drop you off safely.',
    ),
    _DrvQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forAdmin: false,
      vi: 'Khoảng 2 phút nữa tới nơi, anh/chị vui lòng chuẩn bị hành lý nhé.',
      ja: 'あと2分ほどで到着いたします。お荷物の準備をお願いします。',
      en: 'We will arrive in about 2 minutes; please check your belongings.',
    ),
    // 1. Điểm đón (Pickup Point)
    _DrvQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forAdmin: false,
      vi: 'Tôi đã đến điểm đón trước sảnh ạ.',
      ja: '正面ロビーの迎車場所に到着しました。',
      en: 'I have arrived at the main lobby pickup point.',
    ),
    _DrvQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forAdmin: false,
      vi: 'Xe đã đỗ tại sảnh B, cột số 3.',
      ja: '車はBロビーの3番柱に停車しています。',
      en: 'The car is parked at Lobby B, Pillar 3.',
    ),
    _DrvQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forAdmin: false,
      vi: 'Anh/chị vui lòng đợi ở cổng chính giúp em nhé.',
      ja: '正門の前でお待ちいただけますでしょうか。',
      en: 'Could you please wait in front of the main gate?',
    ),
    _DrvQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forAdmin: false,
      vi: 'Anh/chị hiện đang đứng ở sảnh nào để em đánh xe qua đón ạ?',
      ja: 'お迎えに伺いますので、現在どちらのロビーにいらっしゃいますか？',
      en: 'Which lobby are you currently at so I can pull the car over?',
    ),
    _DrvQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forAdmin: true,
      vi: 'Đã rõ, tôi đang đỗ chờ ở bãi đón Quốc tế T2.',
      ja: '了解しました。国際線T2ターミナルの待機エリアでお待ちしています。',
      en: 'Understood, I am waiting at the T2 International pickup zone.',
    ),
    // 2. Thời gian (Pickup & Waiting Time)
    _DrvQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forAdmin: false,
      vi: 'Dạ em đã sẵn sàng tại điểm hẹn, khi nào xong việc anh/chị cứ xuống nhé.',
      ja: '待機場所に到着しております。ご用件が済みましたらいつでもお越しください。',
      en: 'I am ready at the meeting point; please come down whenever you finish.',
    ),
    _DrvQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forAdmin: true,
      vi: 'Đường đang kẹt xe nhẹ, em đến trễ khoảng 5 phút ạ.',
      ja: '少し渋滞しているため、到着が5分ほど遅れます。',
      en: 'There is light traffic, so I will be about 5 minutes late.',
    ),
    _DrvQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forAdmin: false,
      vi: 'Dạ vâng, em vẫn đang đỗ xe chờ anh/chị tại sảnh ạ.',
      ja: 'かしこまりました。引き続きロビー前にて待機しております。',
      en: 'Understood, I am still parked and waiting for you at the lobby.',
    ),
    _DrvQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forAdmin: false,
      vi: 'Khoảng mấy giờ anh/chị xuống sảnh để em bật điều hòa xe trước ạ?',
      ja: '事前にエアコンを入れておきますので、何時ごろ降りられますでしょうか？',
      en: 'Around what time will you come down so I can pre-cool the car?',
    ),
    // 3. Vị trí (Live GPS & Vehicle Visibility)
    _DrvQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forAdmin: true,
      vi: 'Em đang di chuyển trên đường tới điểm đón, em gửi vị trí GPS nhé.',
      ja: '現在迎車場所へ向かっております。GPS現在地を共有します。',
      en: 'I am on my way to the pickup point; sharing my live GPS location.',
    ),
    _DrvQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forAdmin: false,
      vi: 'Xe em đang bật đèn cảnh báo ngay trước cửa sảnh chính ạ.',
      ja: '正面ロビー入口のすぐ前でハザードランプを点灯して停車しています。',
      en: 'My car is parked right outside the main lobby with hazard lights on.',
    ),
    _DrvQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forAdmin: false,
      vi: 'Nhờ anh/chị chia sẻ vị trí GPS hiện tại để em tìm điểm đón nhanh hơn nhé.',
      ja: '正確な場所を確認するため、現在地のGPSを共有していただけますでしょうか。',
      en: 'Could you share your current GPS location so I can find you faster?',
    ),
    _DrvQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forAdmin: true,
      vi: 'Em hiện còn cách điểm đón khoảng 1 km, sắp tới nơi rồi ạ.',
      ja: '迎車場所まで残り約1kmです。まもなく到着いたします。',
      en: 'I am about 1 km away from the pickup point and arriving shortly.',
    ),
    // 4. Điểm trả & Lộ trình (Drop-off Point & Route)
    _DrvQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forAdmin: false,
      vi: 'Cho em xác nhận điểm trả hôm nay vẫn theo lộ trình đã đặt đúng không ạ?',
      ja: '本日の降車場所はご予約通りのルートでよろしいでしょうか？',
      en: "May I confirm if today's drop-off point follows the booked route?",
    ),
    _DrvQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forAdmin: false,
      vi: 'Anh/chị muốn em trả tại cổng chính hay vào thẳng sảnh tòa nhà ạ?',
      ja: '降車は正門前とビル正面ロビーのどちらがよろしいでしょうか？',
      en: 'Would you prefer to be dropped off at the main gate or inside the building lobby?',
    ),
    _DrvQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forAdmin: false,
      vi: 'Dạ đã rõ, em sẽ đi lộ trình cao tốc và trả đúng điểm anh/chị yêu cầu ạ.',
      ja: 'かしこまりました。高速道路ルートで指定の降車場所へ向かいます。',
      en: 'Understood, I will take the expressway and drop you off at your requested spot.',
    ),
    _DrvQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forAdmin: false,
      vi: 'Quý khách vui lòng kiểm tra lại hành lý cá nhân trước khi xuống xe nhé.',
      ja: 'お降りの際はお忘れ物がないかご確認ください。',
      en: 'Please check your personal belongings before exiting the vehicle.',
    ),
    // 5. Thời gian đến nơi & Báo cáo Điều phối (ETA & Dispatch)
    _DrvQuickPromptDef(
      cat: 'eta',
      forTrip: true,
      forAdmin: true,
      vi: 'Khoảng 3–5 phút nữa xe em sẽ tới điểm đón ạ.',
      ja: 'あと3〜5分ほどで迎車場所に到着いたします。',
      en: 'I will arrive at the pickup point in about 3–5 minutes.',
    ),
    _DrvQuickPromptDef(
      cat: 'eta',
      forTrip: true,
      forAdmin: false,
      vi: 'Đường thông thoáng, dự kiến khoảng 20 phút nữa chúng ta sẽ tới nơi ạ.',
      ja: '道路は順調で、あと約20分で目的地に到着予定です。',
      en: 'Traffic is clear; we expect to reach the destination in about 20 minutes.',
    ),
    _DrvQuickPromptDef(
      cat: 'eta',
      forTrip: true,
      forAdmin: true,
      vi: 'Em đã trả khách đến nơi an toàn và đúng giờ rồi ạ.',
      ja: 'お客様を目的地まで安全・定刻通りにお送りいたしました。',
      en: 'I have dropped the passenger off safely and on time at the destination.',
    ),
    _DrvQuickPromptDef(
      cat: 'eta',
      forTrip: false,
      forAdmin: true,
      vi: 'Admin ơi, nhờ hỗ trợ xác nhận thông tin chuyến tiếp theo giúp em ạ.',
      ja: '管理者様、次の便の詳細確認をお願いできますでしょうか。',
      en: 'Hi Admin, please help confirm the details for my next trip.',
    ),
    _DrvQuickPromptDef(
      cat: 'eta',
      forTrip: false,
      forAdmin: true,
      vi: 'Em đã thu đủ tiền mặt của khách và đang về bãi ạ.',
      ja: '現金回収を完了し、車庫へ戻っております。',
      en: 'Cash collected and heading back to the depot.',
    ),
  ];

  Map<String, String>? _matchExactDriverPromptTrilingual(String rawText) {
    final t = rawText.trim();
    if (t.isEmpty) return null;
    for (final p in _driverQuickPrompts) {
      if (p.vi.trim() == t || p.ja.trim() == t || p.en.trim() == t) {
        return <String, String>{'vi': p.vi, 'ja': p.ja, 'en': p.en};
      }
    }
    return null;
  }

  String _langFlagTag(String code) {
    switch (code.toLowerCase()) {
      case 'ja':
        return '🇯🇵 JA';
      case 'en':
        return '🇬🇧 EN';
      default:
        return '🇻🇳 VI';
    }
  }

  void _speakComposerText({
    required String effectiveRoomId,
    required bool isAdminRoom,
    required Booking selectedTrip,
    required String passengerName,
  }) {
    final clean = _msgCtrl.text.trim();
    if (clean.isEmpty) return;
    final targetLang = _store.resolveComposerTtsLang(
      roomId: effectiveRoomId,
      isAdminRoom: isAdminRoom,
      booking: selectedTrip,
      passengerHint: passengerName,
    );
    _store.speakChatPhrase(
      rawText: clean,
      targetLang: targetLang,
      sourceKey: 'composer',
      exactTrilingual: _matchExactDriverPromptTrilingual(clean),
    );
  }

  Future<void> _openDriverQuickPromptPicker(
    BuildContext context, {
    required bool isAdminRoom,
    required String effectiveRoomId,
    required Booking selectedTrip,
    required String passengerName,
  }) async {
    final targetVoiceLang = _store.resolveComposerTtsLang(
      roomId: effectiveRoomId,
      isAdminRoom: isAdminRoom,
      booking: selectedTrip,
      passengerHint: passengerName,
    );
    final chosen = await showModalBottomSheet<({String text, bool speakNow})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (sheetCtx) => _DrvQuickPromptSearchSheet(
        store: _store,
        isAdminRoom: isAdminRoom,
        prompts: _driverQuickPrompts,
        ttsEnabled: _store.ttsEnabled,
        targetVoiceLang: targetVoiceLang,
      ),
    );
    if (chosen != null && chosen.text.isNotEmpty && mounted) {
      _insertQuickPromptForEdit(chosen.text);
      if (_store.ttsEnabled &&
          (chosen.speakNow || _store.ttsAutoSpeakQuickSelect)) {
        _speakComposerText(
          effectiveRoomId: effectiveRoomId,
          isAdminRoom: isAdminRoom,
          selectedTrip: selectedTrip,
          passengerName: passengerName,
        );
      }
    }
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
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _msgCtrl,
            builder: (context, composerVal, _) {
              final hasDraft = composerVal.text.trim().isNotEmpty;
              final targetVoiceLang = _store.resolveComposerTtsLang(
                roomId: effectiveRoomId,
                isAdminRoom: isAdminRoom,
                booking: selectedTrip,
                passengerHint: passengerName,
              );
              final isComposerSpeaking = (_store.isTtsSpeaking ||
                      _store.isTtsTranslating) &&
                  _store.activeTtsSourceKey == 'composer';
              final showLiveBanner = _store.ttsEnabled &&
                  (_store.isTtsSpeaking || _store.isTtsTranslating) &&
                  _store.activeTtsPreviewText.isNotEmpty;

              return Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: NoriColors.border)),
                ),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (showLiveBanner)
                          Container(
                            key: const ValueKey('bnr_drv_tts_live'),
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: NoriColors.tealLight,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: NoriColors.tealBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.graphic_eq_rounded,
                                  size: 16,
                                  color: NoriColors.tealDark,
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: NoriColors.tealBorder,
                                    ),
                                  ),
                                  child: Text(
                                    _langFlagTag(_store.activeTtsLangCode),
                                    style: const TextStyle(
                                      fontSize: 10.2,
                                      fontWeight: FontWeight.w800,
                                      color: NoriColors.tealDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    _store.activeTtsPreviewText,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.w600,
                                      color: NoriColors.tealDark,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  key: const ValueKey('btn_drv_tts_stop_banner'),
                                  onTap: _store.stopSpeakingChat,
                                  borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      _store.bi('⏹ Dừng', '⏹ 停止', '⏹ Stop'),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: NoriColors.danger,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_store.ttsEnabled && hasDraft)
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 4,
                              right: 4,
                              bottom: 5,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.record_voice_over_rounded,
                                  size: 13.5,
                                  color: NoriColors.tealDark,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    _store.bi(
                                      'Phát âm cho khách: ${_langFlagTag(targetVoiceLang)}${_store.ttsVoiceMode == 'auto' ? ' (Tự động theo khách)' : ''}',
                                      'お客様へ読み上げ: ${_langFlagTag(targetVoiceLang)}${_store.ttsVoiceMode == 'auto' ? '（相手言語に自動翻訳）' : ''}',
                                      'Speak to passenger: ${_langFlagTag(targetVoiceLang)}${_store.ttsVoiceMode == 'auto' ? ' (Auto for guest)' : ''}',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: NoriColors.textSub,
                                    ),
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  key: const ValueKey('sel_drv_tts_quick_lang'),
                                  tooltip: _store.bi(
                                    'Đổi nhanh ngôn ngữ giọng đọc',
                                    '読み上げ言語を切替',
                                    'Switch spoken voice language',
                                  ),
                                  onSelected: _store.setTtsVoiceMode,
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'auto',
                                      child: Text(
                                        _store.bi(
                                          '🔄 Tự động theo ngôn ngữ Khách',
                                          '🔄 お客様の言語に自動翻訳',
                                          '🔄 Auto (Passenger Language)',
                                        ),
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'ja',
                                      child: Text(
                                        '🇯🇵 Tiếng Nhật (JA)',
                                        style: TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'en',
                                      child: Text(
                                        '🇬🇧 Tiếng Anh (EN)',
                                        style: TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'vi',
                                      child: Text(
                                        '🇻🇳 Tiếng Việt (VI)',
                                        style: TextStyle(fontSize: 12.5),
                                      ),
                                    ),
                                  ],
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: NoriColors.tealLight,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: NoriColors.tealBorder,
                                      ),
                                    ),
                                    child: Text(
                                      _store.bi(
                                        'Đổi giọng ▾',
                                        '言語切替 ▾',
                                        'Voice ▾',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: NoriColors.tealDark,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Container(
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
                                  onSubmitted: (v) =>
                                      _sendText(v, effectiveRoomId),
                                  style: const TextStyle(fontSize: 13.5),
                                  decoration: InputDecoration(
                                    isDense: true,
                                    filled: false,
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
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
                              if (_store.ttsEnabled &&
                                  (hasDraft || isComposerSpeaking))
                                Padding(
                                  padding: const EdgeInsets.only(right: 2),
                                  child: InkWell(
                                    key: const ValueKey('btn_drv_speak_input'),
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      if (isComposerSpeaking) {
                                        _store.stopSpeakingChat();
                                      } else {
                                        _speakComposerText(
                                          effectiveRoomId: effectiveRoomId,
                                          isAdminRoom: isAdminRoom,
                                          selectedTrip: selectedTrip,
                                          passengerName: passengerName,
                                        );
                                      }
                                    },
                                    child: Container(
                                      height: 28,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isComposerSpeaking
                                            ? const Color(0xFFFEE2E2)
                                            : NoriColors.tealLight,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: isComposerSpeaking
                                              ? const Color(0xFFFCA5A5)
                                              : NoriColors.tealBorder,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isComposerSpeaking
                                                ? Icons.stop_rounded
                                                : Icons.volume_up_rounded,
                                            size: 15,
                                            color: isComposerSpeaking
                                                ? NoriColors.danger
                                                : NoriColors.tealDark,
                                          ),
                                          const SizedBox(width: 2.5),
                                          Text(
                                            targetVoiceLang.toUpperCase(),
                                            style: TextStyle(
                                              fontSize: 10.2,
                                              fontWeight: FontWeight.w800,
                                              color: isComposerSpeaking
                                                  ? NoriColors.danger
                                                  : NoriColors.tealDark,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              SizedBox(
                                width: 30,
                                height: 32,
                                child: IconButton(
                                  key: const ValueKey('sel_drv_quick_prompt'),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  tooltip: _store.bi(
                                    'Câu chat nhanh (tìm & chọn để sửa / đọc)',
                                    '定型文を検索して選択・音声読み上げ',
                                    'Quick prompts (search, edit & speak)',
                                  ),
                                  onPressed: () =>
                                      _openDriverQuickPromptPicker(
                                    context,
                                    isAdminRoom: isAdminRoom,
                                    effectiveRoomId: effectiveRoomId,
                                    selectedTrip: selectedTrip,
                                    passengerName: passengerName,
                                  ),
                                  icon: const Icon(
                                    Icons.quickreply_outlined,
                                    size: 18,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 30,
                                height: 32,
                                child: IconButton(
                                  key: const ValueKey('btn_drv_attach_file'),
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                  tooltip: _store.bi(
                                    'Gửi file Excel, Word, PDF, Ảnh & HEIC iPhone',
                                    'Excel・Word・PDF・画像(HEIC)を送信',
                                    'Attach Excel, Word, PDF, Photo or iPhone HEIC',
                                  ),
                                  onPressed: _store.uploadingChatFile ||
                                          effectiveRoomId.isEmpty
                                      ? null
                                      : () async {
                                          final cap = _msgCtrl.text.trim();
                                          final ok = await _store
                                              .pickAndSendChatAttachment(
                                            roomId: effectiveRoomId,
                                            caption: cap,
                                          );
                                          if (ok &&
                                              cap.isNotEmpty &&
                                              mounted) {
                                            _msgCtrl.clear();
                                          }
                                          if (ok && mounted) {
                                            _scrollToBottom();
                                          }
                                        },
                                  icon: _store.uploadingChatFile
                                      ? const SizedBox(
                                          width: 14,
                                          height: 14,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(
                                          Icons.attach_file_rounded,
                                          size: 18,
                                          color: Color(0xFF64748B),
                                        ),
                                ),
                              ),
                              SizedBox(
                                width: 30,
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
                                    onTap: () => _sendText(
                                      _msgCtrl.text,
                                      effectiveRoomId,
                                    ),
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
                      ],
                    ),
                  ),
                ),
              );
            },
          ),

        NoriDriverBottomNav(store: _store),
      ],
    );
  }
}

class _DrvAttachmentCard extends StatelessWidget {
  const _DrvAttachmentCard({
    required this.attachment,
    required this.isMe,
    required this.store,
  });

  final ChatAttachment attachment;
  final bool isMe;
  final DriverStore store;

  Color _badgeColor() {
    switch (attachment.category.toUpperCase()) {
      case 'EXCEL':
        return const Color(0xFF059669);
      case 'WORD':
        return const Color(0xFF2563EB);
      case 'PDF':
        return const Color(0xFFE11D48);
      default:
        return const Color(0xFF7C3AED);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (attachment.isExpiredDeleted) {
      return Container(
        key: ValueKey('drv_att_expired_${attachment.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.white.withValues(alpha: 0.16)
              : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          store.bi(
            '🗑️ Tệp đã tự động xóa khỏi S3 sau 2 tháng lưu trữ.',
            '🗑️ 2ヶ月の保存期間経過によりS3から自動削除されました。',
            '🗑️ Automatically deleted from S3 after 2-month retention.',
          ),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: isMe ? Colors.white : NoriColors.textSub,
          ),
        ),
      );
    }

    final downloadUrl = store.buildChatAttachmentUrl(attachment.downloadPath);
    final previewUrl = attachment.previewPath != null
        ? store.buildChatAttachmentUrl(attachment.previewPath!)
        : (!attachment.isHeic && attachment.category == 'IMAGE'
            ? downloadUrl
            : null);

    return InkWell(
      key: ValueKey('drv_att_card_${attachment.id}'),
      onTap: () => openExternalUrl(downloadUrl),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.white.withValues(alpha: 0.16)
              : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: isMe
                ? Colors.white.withValues(alpha: 0.32)
                : NoriColors.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (previewUrl != null && attachment.category == 'IMAGE') ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.network(
                  previewUrl,
                  width: 210,
                  height: 145,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 6),
            ],
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: _badgeColor(),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    attachment.isHeic ? 'HEIC' : attachment.category,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        attachment.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isMe ? Colors.white : NoriColors.text,
                        ),
                      ),
                      Text(
                        '${attachment.formattedSize} · S3',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: isMe
                              ? Colors.white.withValues(alpha: 0.85)
                              : NoriColors.textSub,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.download_rounded,
                  size: 16,
                  color: isMe ? Colors.white : NoriColors.tealDark,
                ),
              ],
            ),
          ],
        ),
      ),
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
    final effOrigLang = message.effectiveOrigLang;
    final showOriginalBlock =
        effOrigLang != uiLang.code && origText != primaryText;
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
            ' · Tự động dịch từ ${effOrigLang.toUpperCase()}',
            ' · ${effOrigLang.toUpperCase()}より自動翻訳',
            ' · Auto-translated from ${effOrigLang.toUpperCase()}',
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
                if (message.attachment != null) ...[
                  _DrvAttachmentCard(
                    attachment: message.attachment!,
                    isMe: isMe,
                    store: store,
                  ),
                  const SizedBox(height: 6),
                ],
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

class _DrvQuickPromptDef {
  const _DrvQuickPromptDef({
    required this.cat,
    required this.forTrip,
    required this.forAdmin,
    required this.vi,
    required this.ja,
    required this.en,
  });

  final String cat; // pickup | time | location | dropoff | eta
  final bool forTrip;
  final bool forAdmin;
  final String vi;
  final String ja;
  final String en;

  String textFor(DriverStore store) => store.bi(vi, ja, en);
}

String _foldDrvViSearch(String raw) {
  final s = raw.toLowerCase().trim();
  const map = <String, String>{
    'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
    'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
    'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
    'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
    'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
    'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
    'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
    'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
    'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
    'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
    'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
    'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
    'đ': 'd',
  };
  final buf = StringBuffer();
  for (final rune in s.runes) {
    final ch = String.fromCharCode(rune);
    buf.write(map[ch] ?? ch);
  }
  return buf.toString();
}

class _DrvQuickPromptSearchSheet extends StatefulWidget {
  const _DrvQuickPromptSearchSheet({
    required this.store,
    required this.isAdminRoom,
    required this.prompts,
    required this.ttsEnabled,
    required this.targetVoiceLang,
  });

  final DriverStore store;
  final bool isAdminRoom;
  final List<_DrvQuickPromptDef> prompts;
  final bool ttsEnabled;
  final String targetVoiceLang;

  @override
  State<_DrvQuickPromptSearchSheet> createState() =>
      _DrvQuickPromptSearchSheetState();
}

class _DrvQuickPromptSearchSheetState
    extends State<_DrvQuickPromptSearchSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _cat = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _catBadge(String cat) {
    final s = widget.store;
    switch (cat) {
      case 'incar':
        return s.bi('Trên xe', '車内', 'In-Car');
      case 'pickup':
        return s.bi('Điểm đón', '迎車', 'Pickup');
      case 'time':
        return s.bi('Thời gian', '時間', 'Time');
      case 'location':
        return s.bi('Vị trí', '位置', 'Location');
      case 'dropoff':
        return s.bi('Điểm trả', '降車', 'Drop-off');
      default:
        return s.bi('Đến nơi', '到着', 'ETA');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final kw = _foldDrvViSearch(_searchCtrl.text);
    final filtered = widget.prompts.where((p) {
      if (_cat != 'all' && p.cat != _cat) return false;
      if (kw.isEmpty) return true;
      final hay =
          _foldDrvViSearch('${p.vi} ${p.ja} ${p.en} ${_catBadge(p.cat)}');
      return hay.contains(kw);
    }).toList()
      ..sort((a, b) {
        final aRel = (widget.isAdminRoom ? a.forAdmin : a.forTrip) ? 0 : 1;
        final bRel = (widget.isAdminRoom ? b.forAdmin : b.forTrip) ? 0 : 1;
        return aRel.compareTo(bRel);
      });

    final cats = <(String, String)>[
      ('all', s.bi('Tất cả', 'すべて', 'All')),
      ('incar', s.bi('🚘 Trên xe', '🚘 車内会話', '🚘 In-Car')),
      ('pickup', s.bi('📍 Điểm đón', '📍 迎車', '📍 Pickup')),
      ('time', s.bi('⏰ Thời gian', '⏰ 時間', '⏰ Time')),
      ('location', s.bi('📡 Vị trí', '📡 位置', '📡 Location')),
      ('dropoff', s.bi('🏁 Điểm trả', '🏁 降車', '🏁 Drop-off')),
      ('eta', s.bi('⏱️ Đến nơi', '⏱️ 到着', '⏱️ ETA')),
    ];

    final maxH = (MediaQuery.of(context).size.height * 0.68).clamp(320.0, 480.0);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        key: const ValueKey('dlg_drv_quick_prompt'),
        height: maxH,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 8, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.bi(
                        '⚡ Câu chat nhanh (${filtered.length})',
                        '⚡ 定型文 (${filtered.length})',
                        '⚡ Quick Prompts (${filtered.length})',
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: NoriColors.text,
                      ),
                    ),
                  ),
                  Text(
                    s.bi('Chọn để sửa', '選択して編集', 'Tap to edit'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: NoriColors.textSub,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 19),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: TextField(
                key: const ValueKey('inp_drv_quick_prompt_search'),
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: Color(0xFF64748B),
                  ),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 34, minHeight: 32),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.clear_rounded, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  suffixIconConstraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  hintText: s.bi(
                    'Tìm điểm đón, giờ, vị trí, điểm trả, đến nơi...',
                    '迎車・時間・位置・降車・到着時刻で検索...',
                    'Search pickup, time, location, drop-off, ETA...',
                  ),
                  hintStyle: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF94A3B8),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: NoriColors.teal),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: cats.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (ctx, i) {
                  final c = cats[i];
                  final active = _cat == c.$1;
                  return InkWell(
                    borderRadius: BorderRadius.circular(15),
                    onTap: () => setState(() => _cat = c.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active
                            ? NoriColors.tealLight
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(
                          color: active
                              ? NoriColors.tealBorder
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Text(
                        c.$2,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w600,
                          color: active
                              ? NoriColors.tealDark
                              : NoriColors.textSub,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 1, color: NoriColors.border),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          s.bi(
                            'Không tìm thấy câu chat nhanh phù hợp.',
                            '一致する定型文が見つかりません。',
                            'No matching quick prompts found.',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: NoriColors.textSub,
                          ),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) =>
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      itemBuilder: (ctx, i) {
                        final item = filtered[i];
                        final phrase = item.textFor(s);
                        final targetPreview = widget.targetVoiceLang == 'ja'
                            ? item.ja
                            : (widget.targetVoiceLang == 'en'
                                ? item.en
                                : item.vi);
                        final showCrossSub = widget.ttsEnabled &&
                            widget.targetVoiceLang != s.lang.code &&
                            targetPreview != phrase;
                        return InkWell(
                          key: ValueKey('opt_drv_quick_prompt_$i'),
                          onTap: () => Navigator.of(context).pop(
                            (text: phrase, speakNow: false),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 9,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: NoriColors.tealLight,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    _catBadge(item.cat),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: NoriColors.tealDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        phrase,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          height: 1.35,
                                          color: NoriColors.text,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      if (showCrossSub) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          '[${widget.targetVoiceLang.toUpperCase()}] $targetPreview',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: NoriColors.tealDark,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
