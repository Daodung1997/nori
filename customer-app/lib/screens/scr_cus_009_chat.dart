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

  static const List<_CusQuickPromptDef> _customerQuickPrompts = [
    // 0. Giao tiếp trực tiếp trên xe (In-Car Voice Conversation)
    _CusQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forSupport: false,
      vi: 'Nhờ anh cho xe dừng ở phía trước để tôi xuống nhé.',
      ja: 'この先で車を停めて降ろしてください。',
      en: 'Please pull over ahead and drop me off here.',
    ),
    _CusQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forSupport: false,
      vi: 'Nhờ anh chỉnh điều hòa mát hơn một chút giúp tôi nhé.',
      ja: 'エアコンをもう少し涼しくしていただけますか？',
      en: 'Could you please make the air conditioning a little cooler?',
    ),
    _CusQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forSupport: false,
      vi: 'Nhờ anh ghé cửa hàng tiện lợi gần nhất khoảng 5 phút nhé.',
      ja: '近くのコンビニに5分ほど寄っていただけますか？',
      en: 'Could we stop by a nearby convenience store for about 5 minutes?',
    ),
    _CusQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forSupport: false,
      vi: 'Tôi đang có cuộc gọi, nhờ anh giảm nhỏ âm lượng nhạc giúp nhé.',
      ja: '電話中ですので、音楽の音量を少し下げていただけますか？',
      en: 'I am on a call; could you please lower the music volume a bit?',
    ),
    _CusQuickPromptDef(
      cat: 'incar',
      forTrip: true,
      forSupport: false,
      vi: 'Nhờ anh chạy chậm lại một chút giúp tôi nhé.',
      ja: 'もう少しゆっくり走っていただけますか？',
      en: 'Could you please drive a little slower?',
    ),
    // 1. Điểm đón (Pickup Point)
    _CusQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forSupport: false,
      vi: 'Tôi đang xuống sảnh ngay bây giờ.',
      ja: '今からロビーへ降ります。',
      en: 'I am coming down to the lobby right now.',
    ),
    _CusQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forSupport: true,
      vi: 'Vui lòng đón tôi tại cổng chính tòa nhà.',
      ja: 'ビルの正面玄関までお迎えをお願いします。',
      en: "Please pick me up at the building's main entrance.",
    ),
    _CusQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forSupport: false,
      vi: 'Anh đang đỗ xe ở sảnh nào / cột số mấy vậy ạ?',
      ja: '現在どのロビー・何番柱に停車されていますか？',
      en: 'Which lobby or pillar number are you currently parked at?',
    ),
    _CusQuickPromptDef(
      cat: 'pickup',
      forTrip: true,
      forSupport: true,
      vi: 'Hôm nay vui lòng đổi điểm đón sang sảnh phụ giúp tôi nhé.',
      ja: '本日はサブエントランス（副玄関）へ迎車場所の変更をお願いします。',
      en: "Please change today's pickup point to the side entrance.",
    ),
    // 2. Thời gian (Pickup & Waiting Time)
    _CusQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forSupport: false,
      vi: 'Vâng, khoảng 5 phút nữa tôi xuống tới sảnh.',
      ja: 'はい、あと5分ほどでロビーに降ります。',
      en: 'Okay, I will come down to the lobby in about 5 minutes.',
    ),
    _CusQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forSupport: false,
      vi: 'Khoảng 10 phút nữa tôi xong việc, nhờ anh chuẩn bị xe nhé.',
      ja: 'あと10分ほどで終わりますので、お車の準備をお願いします。',
      en: 'I will be done in about 10 minutes, please have the car ready.',
    ),
    _CusQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forSupport: true,
      vi: 'Cuộc họp kéo dài thêm khoảng 15 phút, nhờ tài xế chờ giúp tôi tại sảnh nhé.',
      ja: '会議が15分ほど長引いております。運転手さんはロビーでお待ちください。',
      en: 'My meeting is running 15 minutes late, please ask the driver to wait at the lobby.',
    ),
    _CusQuickPromptDef(
      cat: 'time',
      forTrip: true,
      forSupport: true,
      vi: 'Nhờ Admin báo tài xế đón sớm hơn 10 phút giúp tôi.',
      ja: 'お迎え時間を10分早めていただけますでしょうか。',
      en: 'Could you ask the driver to pick me up 10 minutes earlier?',
    ),
    _CusQuickPromptDef(
      cat: 'time',
      forTrip: false,
      forSupport: true,
      vi: 'Nhờ Admin hỗ trợ điều chỉnh lịch chạy giúp tôi nhé.',
      ja: '管理者様、配車スケジュールの調整をお願いできますでしょうか。',
      en: 'Hi Admin, could you help adjust my trip schedule?',
    ),
    // 3. Vị trí (Current GPS & Vehicle Location)
    _CusQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forSupport: true,
      vi: 'Anh hiện đang đi tới đoạn nào rồi ạ?',
      ja: '現在どのあたりを走行中でしょうか？',
      en: 'Where are you currently along the route?',
    ),
    _CusQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forSupport: true,
      vi: 'Nhờ anh gửi vị trí GPS hiện tại của xe giúp tôi nhé.',
      ja: '車両の現在地GPSを共有していただけますでしょうか。',
      en: "Could you please share the vehicle's current GPS location?",
    ),
    _CusQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forSupport: false,
      vi: 'Tôi đang đứng chờ ngay trước cửa sảnh, tôi gửi vị trí GPS nhé.',
      ja: 'ロビー入口の前で待っています。GPS現在地を送信します。',
      en: 'I am waiting right outside the lobby entrance; sharing my GPS location.',
    ),
    _CusQuickPromptDef(
      cat: 'location',
      forTrip: true,
      forSupport: false,
      vi: 'Tôi chưa nhìn thấy xe, nhờ anh bật đèn cảnh báo giúp tôi nhé.',
      ja: '車が見当たらないため、ハザードランプを点灯していただけますか？',
      en: 'I cannot spot the car yet; could you turn on your hazard lights?',
    ),
    // 4. Điểm trả & Lộ trình (Drop-off Point & Route)
    _CusQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forSupport: true,
      vi: 'Hôm nay vui lòng trả tôi tại cổng chính khu công nghiệp / văn phòng nhé.',
      ja: '本日は工業団地・オフィスの正門で降車をお願いします。',
      en: 'Please drop me off at the main gate of the industrial park / office today.',
    ),
    _CusQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forSupport: true,
      vi: 'Trên đường về nhờ anh ghé qua điểm này khoảng 5 phút giúp tôi nhé.',
      ja: '帰路の途中で5分ほど立ち寄りをお願いできますでしょうか。',
      en: 'Could we make a quick 5-minute stop along the way back?',
    ),
    _CusQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forSupport: true,
      vi: 'Tôi muốn đổi điểm trả khách hôm nay, nhờ Điều phối & tài xế hỗ trợ nhé.',
      ja: '本日の降車場所を変更したいのですが、ご対応いただけますでしょうか。',
      en: "I would like to change today's drop-off location; please assist.",
    ),
    _CusQuickPromptDef(
      cat: 'dropoff',
      forTrip: true,
      forSupport: false,
      vi: 'Hôm nay nhờ anh đi đường cao tốc nhé.',
      ja: '本日は高速道路ルートでお願いします。',
      en: 'Please take the expressway route today.',
    ),
    // 5. Thời gian đến nơi & Hỗ trợ (ETA & General)
    _CusQuickPromptDef(
      cat: 'eta',
      forTrip: true,
      forSupport: true,
      vi: 'Khoảng mấy phút nữa xe tới điểm đón vậy anh?',
      ja: 'あと何分ほどで迎車場所に到着されますか？',
      en: 'About how many minutes until the car reaches the pickup point?',
    ),
    _CusQuickPromptDef(
      cat: 'eta',
      forTrip: true,
      forSupport: false,
      vi: 'Theo lộ trình hiện tại khoảng mấy giờ chúng ta tới nơi vậy anh?',
      ja: '現在のルートだと何時ごろ目的地に到着予定でしょうか？',
      en: 'With the current route, around what time will we arrive at the destination?',
    ),
    _CusQuickPromptDef(
      cat: 'eta',
      forTrip: true,
      forSupport: false,
      vi: 'Tôi có thêm 1 kiện hành lý lớn, nhờ tài xế hỗ trợ cốp xe.',
      ja: '大型スーツケースが1つあります。トランクをお願いします。',
      en: 'I have 1 large suitcase, please help with the trunk.',
    ),
    _CusQuickPromptDef(
      cat: 'eta',
      forTrip: true,
      forSupport: false,
      vi: 'Cảm ơn tài xế rất nhiều!',
      ja: '運転手さん、どうもありがとうございます！',
      en: 'Thank you very much, driver!',
    ),
    _CusQuickPromptDef(
      cat: 'eta',
      forTrip: false,
      forSupport: true,
      vi: 'Cảm ơn Admin đã hỗ trợ nhanh nhé!',
      ja: '迅速なご対応ありがとうございます！',
      en: 'Thank you for the quick support, Admin!',
    ),
  ];

  Map<String, String>? _matchExactPromptTrilingual(String rawText) {
    final t = rawText.trim();
    if (t.isEmpty) return null;
    for (final p in _customerQuickPrompts) {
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

  void _speakComposerText(
    CustomerStore store, {
    required bool isPrivateSupport,
    required String? driverId,
  }) {
    final clean = _msgCtrl.text.trim();
    if (clean.isEmpty) return;
    final targetLang = store.resolveComposerTtsLang(
      isSupportRoom: isPrivateSupport,
      driverId: driverId,
    );
    store.speakChatPhrase(
      rawText: clean,
      targetLang: targetLang,
      sourceKey: 'composer',
      exactTrilingual: _matchExactPromptTrilingual(clean),
    );
  }

  Future<void> _openQuickPromptPicker(
    BuildContext context,
    CustomerStore store,
    AppLang lang,
    bool isPrivateSupport,
    String? driverId,
  ) async {
    final targetVoiceLang = store.resolveComposerTtsLang(
      isSupportRoom: isPrivateSupport,
      driverId: driverId,
    );
    final chosen = await showModalBottomSheet<({String text, bool speakNow})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (sheetCtx) => _CusQuickPromptSearchSheet(
        lang: lang,
        isPrivateSupport: isPrivateSupport,
        prompts: _customerQuickPrompts,
        ttsEnabled: store.ttsEnabled,
        targetVoiceLang: targetVoiceLang,
      ),
    );
    if (chosen != null && chosen.text.isNotEmpty && mounted) {
      _insertQuickPromptForEdit(chosen.text);
      if (store.ttsEnabled &&
          (chosen.speakNow || store.ttsAutoSpeakQuickSelect)) {
        _speakComposerText(
          store,
          isPrivateSupport: isPrivateSupport,
          driverId: driverId,
        );
      }
    }
  }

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
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _msgCtrl,
            builder: (context, composerVal, _) {
              final hasDraft = composerVal.text.trim().isNotEmpty;
              final targetVoiceLang = store.resolveComposerTtsLang(
                isSupportRoom: isPrivate,
                driverId: activeBk?.driverId,
              );
              final isComposerSpeaking = (store.isTtsSpeaking ||
                      store.isTtsTranslating) &&
                  store.activeTtsSourceKey == 'composer';
              final showLiveBanner = store.ttsEnabled &&
                  (store.isTtsSpeaking || store.isTtsTranslating) &&
                  store.activeTtsPreviewText.isNotEmpty;

              return Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                decoration: const BoxDecoration(
                  color: NoriTheme.surface,
                  border: Border(top: BorderSide(color: NoriTheme.border)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showLiveBanner)
                      Container(
                        key: const Key('bnr_cus_tts_live'),
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.graphic_eq_rounded,
                              size: 16,
                              color: NoriTheme.primary,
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
                                  color: const Color(0xFF93C5FD),
                                ),
                              ),
                              child: Text(
                                _langFlagTag(store.activeTtsLangCode),
                                style: const TextStyle(
                                  fontSize: 10.2,
                                  fontWeight: FontWeight.w800,
                                  color: NoriTheme.primaryDark,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                store.activeTtsPreviewText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w600,
                                  color: NoriTheme.primaryDark,
                                  height: 1.3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              key: const Key('btn_cus_tts_stop_banner'),
                              onTap: store.stopSpeakingChat,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  bi(lang, '⏹ Dừng', '⏹ 停止', '⏹ Stop'),
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: NoriTheme.danger,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (store.ttsEnabled && hasDraft)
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
                              color: NoriTheme.primary,
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                bi(
                                  lang,
                                  'Phát âm trên xe: ${_langFlagTag(targetVoiceLang)}${store.ttsVoiceMode == 'auto' ? ' (Tự động theo người nghe)' : ''}',
                                  '車内音声読み上げ: ${_langFlagTag(targetVoiceLang)}${store.ttsVoiceMode == 'auto' ? '（相手言語に自動翻訳）' : ''}',
                                  'In-car voice: ${_langFlagTag(targetVoiceLang)}${store.ttsVoiceMode == 'auto' ? ' (Auto for listener)' : ''}',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: NoriTheme.textSub,
                                ),
                              ),
                            ),
                            PopupMenuButton<String>(
                              key: const Key('sel_cus_tts_quick_lang'),
                              tooltip: bi(
                                lang,
                                'Đổi nhanh ngôn ngữ giọng đọc',
                                '読み上げ言語を切替',
                                'Switch spoken voice language',
                              ),
                              onSelected: store.setTtsVoiceMode,
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'auto',
                                  child: Text(
                                    bi(
                                      lang,
                                      '🔄 Tự động theo Tài xế / người nghe',
                                      '🔄 相手の言語に自動翻訳',
                                      '🔄 Auto (Driver / Listener)',
                                    ),
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'vi',
                                  child: Text(
                                    '🇻🇳 Tiếng Việt (VI)',
                                    style: TextStyle(fontSize: 12.5),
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
                              ],
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: NoriTheme.primaryLight,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: NoriTheme.primaryBorder,
                                  ),
                                ),
                                child: Text(
                                  bi(lang, 'Đổi giọng ▾', '言語切替 ▾', 'Voice ▾'),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: NoriTheme.primary,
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
                                contentPadding:
                                    const EdgeInsets.symmetric(vertical: 9),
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
                          if (store.ttsEnabled &&
                              (hasDraft || isComposerSpeaking))
                            Padding(
                              padding: const EdgeInsets.only(right: 2),
                              child: InkWell(
                                key: const Key('btn_cus_speak_input'),
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  if (isComposerSpeaking) {
                                    store.stopSpeakingChat();
                                  } else {
                                    _speakComposerText(
                                      store,
                                      isPrivateSupport: isPrivate,
                                      driverId: activeBk?.driverId,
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
                                        : NoriTheme.primaryLight,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isComposerSpeaking
                                          ? const Color(0xFFFCA5A5)
                                          : NoriTheme.primaryBorder,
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
                                            ? NoriTheme.danger
                                            : NoriTheme.primary,
                                      ),
                                      const SizedBox(width: 2.5),
                                      Text(
                                        targetVoiceLang.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10.2,
                                          fontWeight: FontWeight.w800,
                                          color: isComposerSpeaking
                                              ? NoriTheme.danger
                                              : NoriTheme.primaryDark,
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
                              key: const Key('sel_cus_quick_prompt'),
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                              tooltip: bi(
                                lang,
                                'Câu chat nhanh (tìm & chọn để sửa / đọc)',
                                '定型文を検索して選択・音声読み上げ',
                                'Quick prompts (search, edit & speak)',
                              ),
                              onPressed: () => _openQuickPromptPicker(
                                context,
                                store,
                                lang,
                                isPrivate,
                                activeBk?.driverId,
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
                              key: const Key('btn_cus_attach_file'),
                              padding: EdgeInsets.zero,
                              visualDensity: VisualDensity.compact,
                              tooltip: bi(
                                lang,
                                'Gửi file Excel, Word, PDF, Ảnh & HEIC iPhone',
                                'Excel・Word・PDF・画像(HEIC)を送信',
                                'Attach Excel, Word, PDF, Photo or iPhone HEIC',
                              ),
                              onPressed: store.uploadingChatFile ||
                                      effectiveRoomId.isEmpty
                                  ? null
                                  : () async {
                                      final cap = _msgCtrl.text.trim();
                                      final ok = await store
                                          .pickAndSendChatAttachment(
                                        roomId: effectiveRoomId,
                                        caption: cap,
                                      );
                                      if (ok && cap.isNotEmpty && mounted) {
                                        _msgCtrl.clear();
                                      }
                                      if (ok && mounted) {
                                        _scrollToBottom();
                                      }
                                    },
                              icon: store.uploadingChatFile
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
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

class _CusAttachmentCard extends StatelessWidget {
  const _CusAttachmentCard({
    required this.attachment,
    required this.isMe,
    required this.appLang,
    required this.store,
  });

  final ChatAttachment attachment;
  final bool isMe;
  final AppLang appLang;
  final CustomerStore store;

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
        key: Key('cus_att_expired_${attachment.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.white.withValues(alpha: 0.16)
              : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          bi(
            appLang,
            '🗑️ Tệp đã tự động xóa khỏi S3 sau 2 tháng lưu trữ.',
            '🗑️ 2ヶ月の保存期間経過によりS3から自動削除されました。',
            '🗑️ Automatically deleted from S3 after 2-month retention.',
          ),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: isMe ? Colors.white : NoriTheme.textSub,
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
      key: Key('cus_att_card_${attachment.id}'),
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
                : NoriTheme.border,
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
                          color: isMe ? Colors.white : NoriTheme.text,
                        ),
                      ),
                      Text(
                        '${attachment.formattedSize} · S3',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: isMe
                              ? Colors.white.withValues(alpha: 0.85)
                              : NoriTheme.textSub,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.download_rounded,
                  size: 16,
                  color: isMe ? Colors.white : NoriTheme.primary,
                ),
              ],
            ),
          ],
        ),
      ),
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
    final effOrigLang = message.effectiveOrigLang;
    final showOriginalBelow =
        effOrigLang != appLang.code && origText != primaryText;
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
            ' · Tự động dịch từ ${effOrigLang.toUpperCase()}',
            ' · ${effOrigLang.toUpperCase()}より自動翻訳',
            ' · Auto-translated from ${effOrigLang.toUpperCase()}',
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
                  if (message.attachment != null) ...[
                    _CusAttachmentCard(
                      attachment: message.attachment!,
                      isMe: isMe,
                      appLang: appLang,
                      store: CustomerStoreScope.of(context),
                    ),
                    const SizedBox(height: 6),
                  ],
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

class _CusQuickPromptDef {
  const _CusQuickPromptDef({
    required this.cat,
    required this.forTrip,
    required this.forSupport,
    required this.vi,
    required this.ja,
    required this.en,
  });

  final String cat; // pickup | time | location | dropoff | eta
  final bool forTrip;
  final bool forSupport;
  final String vi;
  final String ja;
  final String en;

  String textFor(AppLang lang) => bi(lang, vi, ja, en);
}

String _foldViSearchText(String raw) {
  var s = raw.toLowerCase().trim();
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

class _CusQuickPromptSearchSheet extends StatefulWidget {
  const _CusQuickPromptSearchSheet({
    required this.lang,
    required this.isPrivateSupport,
    required this.prompts,
    required this.ttsEnabled,
    required this.targetVoiceLang,
  });

  final AppLang lang;
  final bool isPrivateSupport;
  final List<_CusQuickPromptDef> prompts;
  final bool ttsEnabled;
  final String targetVoiceLang;

  @override
  State<_CusQuickPromptSearchSheet> createState() =>
      _CusQuickPromptSearchSheetState();
}

class _CusQuickPromptSearchSheetState
    extends State<_CusQuickPromptSearchSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _cat = 'all';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _catBadge(String cat) {
    switch (cat) {
      case 'incar':
        return bi(widget.lang, 'Trên xe', '車内', 'In-Car');
      case 'pickup':
        return bi(widget.lang, 'Điểm đón', '迎車', 'Pickup');
      case 'time':
        return bi(widget.lang, 'Thời gian', '時間', 'Time');
      case 'location':
        return bi(widget.lang, 'Vị trí', '位置', 'Location');
      case 'dropoff':
        return bi(widget.lang, 'Điểm trả', '降車', 'Drop-off');
      default:
        return bi(widget.lang, 'Đến nơi', '到着', 'ETA');
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    final kw = _foldViSearchText(_searchCtrl.text);
    final filtered = widget.prompts.where((p) {
      if (_cat != 'all' && p.cat != _cat) return false;
      if (kw.isEmpty) return true;
      final hay =
          _foldViSearchText('${p.vi} ${p.ja} ${p.en} ${_catBadge(p.cat)}');
      return hay.contains(kw);
    }).toList()
      ..sort((a, b) {
        final aRel =
            (widget.isPrivateSupport ? a.forSupport : a.forTrip) ? 0 : 1;
        final bRel =
            (widget.isPrivateSupport ? b.forSupport : b.forTrip) ? 0 : 1;
        return aRel.compareTo(bRel);
      });

    final cats = <(String, String)>[
      ('all', bi(lang, 'Tất cả', 'すべて', 'All')),
      ('incar', bi(lang, '🚘 Trên xe', '🚘 車内会話', '🚘 In-Car')),
      ('pickup', bi(lang, '📍 Điểm đón', '📍 迎車', '📍 Pickup')),
      ('time', bi(lang, '⏰ Thời gian', '⏰ 時間', '⏰ Time')),
      ('location', bi(lang, '📡 Vị trí', '📡 位置', '📡 Location')),
      ('dropoff', bi(lang, '🏁 Điểm trả', '🏁 降車', '🏁 Drop-off')),
      ('eta', bi(lang, '⏱️ Đến nơi', '⏱️ 到着', '⏱️ ETA')),
    ];

    final maxH = (MediaQuery.of(context).size.height * 0.68).clamp(320.0, 480.0);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        key: const Key('dlg_cus_quick_prompt'),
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
                      bi(
                        lang,
                        '⚡ Câu chat nhanh (${filtered.length})',
                        '⚡ 定型文 (${filtered.length})',
                        '⚡ Quick Prompts (${filtered.length})',
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                  ),
                  Text(
                    bi(lang, 'Chọn để sửa', '選択して編集', 'Tap to edit'),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: NoriTheme.textSub,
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
                key: const Key('inp_cus_quick_prompt_search'),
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
                  hintText: bi(
                    lang,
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
                    borderSide: const BorderSide(color: NoriTheme.primary),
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
                            ? NoriTheme.primaryLight
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(
                          color: active
                              ? NoriTheme.primaryBorder
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Text(
                        c.$2,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w600,
                          color: active ? NoriTheme.primary : NoriTheme.textSub,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            const Divider(height: 1, color: NoriTheme.border),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          bi(
                            lang,
                            'Không tìm thấy câu chat nhanh phù hợp.',
                            '一致する定型文が見つかりません。',
                            'No matching quick prompts found.',
                          ),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: NoriTheme.textSub,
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
                        final phrase = item.textFor(lang);
                        final targetPreview = widget.targetVoiceLang == 'ja'
                            ? item.ja
                            : (widget.targetVoiceLang == 'en'
                                ? item.en
                                : item.vi);
                        final showCrossSub = widget.ttsEnabled &&
                            widget.targetVoiceLang != lang.code &&
                            targetPreview != phrase;
                        return InkWell(
                          key: Key('opt_cus_quick_prompt_$i'),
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
                                    color: item.cat == 'incar'
                                        ? NoriTheme.primaryLight
                                        : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    _catBadge(item.cat),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: item.cat == 'incar'
                                          ? NoriTheme.primary
                                          : const Color(0xFF475569),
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
                                          color: NoriTheme.text,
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
                                            color: NoriTheme.primary,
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
