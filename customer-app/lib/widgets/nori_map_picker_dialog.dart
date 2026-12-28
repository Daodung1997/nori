import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/i18n/nori_i18n.dart';
import '../core/theme/nori_theme.dart';
import '../services/nori_route_map_engine.dart';
import '../services/nori_transport.dart';

class NoriMapPickerDialog extends StatefulWidget {
  const NoriMapPickerDialog({
    super.key,
    required this.lang,
    required this.branch,
    required this.initialRoute,
    required this.onRouteChanged,
    this.initialSlotKind,
    this.initialSlotIndex = 0,
  });

  final AppLang lang;
  final String branch;
  final String initialRoute;
  final ValueChanged<String> onRouteChanged;
  final String? initialSlotKind;
  final int initialSlotIndex;

  static Future<void> show(
    BuildContext context, {
    required AppLang lang,
    required String branch,
    required String initialRoute,
    required ValueChanged<String> onRouteChanged,
    String? initialSlotKind,
    int initialSlotIndex = 0,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => NoriMapPickerDialog(
        lang: lang,
        branch: branch,
        initialRoute: initialRoute,
        onRouteChanged: onRouteChanged,
        initialSlotKind: initialSlotKind,
        initialSlotIndex: initialSlotIndex,
      ),
    );
  }

  @override
  State<NoriMapPickerDialog> createState() => _NoriMapPickerDialogState();
}

class _NoriMapPickerDialogState extends State<NoriMapPickerDialog> {
  late String _routeText;
  String _slotKind = 'pickup';
  int _slotIndex = 0;
  bool _satelliteMode = false;

  late final TextEditingController _searchCtrl = TextEditingController();
  List<PlaceSuggestion> _suggestions = const [];
  bool _showSuggestions = false;
  bool _searching = false;
  bool _reverseLoading = false;

  late LatLngPoint _pickedPoint;
  String _pickedLabel = '';
  late LatLngPoint _cameraCenter;
  int _zoom = 13;

  Timer? _searchDebounce;
  int _reverseSeq = 0;
  int _routeSeq = 0;
  bool _routingLoading = false;
  DrivingRouteGeometry? _carRoute;
  double _lastViewportW = 360;
  double _lastViewportH = 235;
  String? _hoveredPickerPin;

  List<String> get _currentStops =>
      NoriRouteMapEngine.parseRouteStopsAndPurpose(_routeText).stops;

  int get _activeEditingIndex {
    final len = _currentStops.length;
    if (_slotKind == 'pickup') return len > 0 ? 0 : -1;
    if (_slotKind == 'dropoff') return len >= 2 ? len - 1 : -1;
    if (_slotKind == 'index') {
      return (_slotIndex >= 0 && _slotIndex < len) ? _slotIndex : -1;
    }
    return -1;
  }

  List<LatLngPoint> get _effectiveWaypoints {
    final stops = _currentStops;
    final editIdx = _activeEditingIndex;
    final activeOk = NoriRouteMapEngine.isValidVietnamCoord(
      _pickedPoint.lat,
      _pickedPoint.lng,
    );
    final out = <LatLngPoint>[];
    for (var i = 0; i < stops.length; i++) {
      if (i == editIdx && activeOk) {
        out.add(_pickedPoint);
      } else {
        final pt = NoriRouteMapEngine.matchPlaceCoordinate(stops[i]);
        if (pt != null) out.add(pt);
      }
    }
    if (editIdx == -1 && activeOk) {
      if (_slotKind == 'pickup') {
        out.insert(0, _pickedPoint);
      } else {
        out.add(_pickedPoint);
      }
    }
    return out;
  }

  String get _langCode => switch (widget.lang) {
        AppLang.ja => 'ja',
        AppLang.en => 'en',
        AppLang.vi => 'vi',
      };

  @override
  void initState() {
    super.initState();
    NoriRouteMapEngine.mapModeNotifier.addListener(_onMapModeChanged);
    _routeText = widget.initialRoute;
    final hub = NoriRouteMapEngine.branchHubPoint(widget.branch);
    _pickedPoint = hub;
    _cameraCenter = hub;

    final stops = _currentStops;
    final initKind = widget.initialSlotKind ??
        (stops.isEmpty
            ? 'pickup'
            : (stops.length == 1 ? 'dropoff' : 'pickup'));
    _hydrateSlot(initKind, index: widget.initialSlotIndex, autoFit: stops.length >= 2);
    unawaited(_ensureExistingStopsGeocoded(autoFit: stops.length >= 2));
  }

  Future<void> _ensureExistingStopsGeocoded({bool autoFit = false}) async {
    if (isFlutterTestEnv) return;
    final stops = _currentStops;
    var updated = false;
    for (final st in stops) {
      if (NoriRouteMapEngine.matchPlaceCoordinate(st) == null &&
          st.trim().length >= 2) {
        final pt = await NoriRouteMapEngine.geocodeAddressInVietnam(
          st,
          branch: widget.branch,
        );
        if (pt != null) updated = true;
      }
    }
    if (updated && mounted) {
      setState(() {});
      unawaited(_refreshCarDrivingRoute(autoFit: autoFit));
    }
  }

  void _fitRouteBounds() {
    final pts = (_carRoute != null && _carRoute!.points.length >= 2)
        ? _carRoute!.points
        : _effectiveWaypoints;
    if (pts.isEmpty) return;
    if (pts.length == 1) {
      setState(() {
        _cameraCenter = pts.first;
        _zoom = 14;
      });
      return;
    }
    final fitted = MercatorProjection.fitBounds(
      pts,
      viewportWidth: _lastViewportW,
      viewportHeight: _lastViewportH,
      padding: 40,
      minZoom: 8,
      maxZoom: 15,
    );
    setState(() {
      _cameraCenter = fitted.center;
      _zoom = fitted.zoom;
    });
  }

  Future<void> _refreshCarDrivingRoute({bool autoFit = false}) async {
    final wps = _effectiveWaypoints;
    if (wps.length < 2) {
      if (mounted) {
        setState(() {
          _carRoute = null;
          _routingLoading = false;
        });
      }
      return;
    }

    final seq = ++_routeSeq;
    setState(() {
      _routingLoading = true;
      _carRoute ??= NoriRouteMapEngine.buildFallbackGeometry(wps);
    });

    final geom = await NoriRouteMapEngine.fetchDrivingRoute(wps);
    if (!mounted || seq != _routeSeq) return;
    setState(() {
      _carRoute = geom;
      _routingLoading = false;
    });
    if (autoFit) {
      _fitRouteBounds();
    }
  }

  void _onMapModeChanged() {
    if (!mounted) return;
    setState(() {});
    unawaited(_refreshCarDrivingRoute());
  }

  @override
  void dispose() {
    NoriRouteMapEngine.mapModeNotifier.removeListener(_onMapModeChanged);
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _hydrateSlot(String kind, {int index = 0, bool autoFit = false}) {
    final stops = _currentStops;
    String curLabel = '';
    if (kind == 'pickup') {
      curLabel = stops.isNotEmpty ? stops.first : '';
    } else if (kind == 'dropoff') {
      curLabel = stops.length >= 2 ? stops.last : '';
    } else if (kind == 'index' && index >= 0 && index < stops.length) {
      curLabel = stops[index];
    }

    final hub = NoriRouteMapEngine.branchHubPoint(widget.branch);
    final matched = curLabel.isNotEmpty
        ? NoriRouteMapEngine.matchPlaceCoordinate(curLabel)
        : null;

    LatLngPoint nextPt = hub;
    int nextZoom = 13;
    String nextLabel = curLabel;

    if (matched != null) {
      nextPt = matched;
      nextZoom = 14;
    } else if (stops.isNotEmpty) {
      final anchor = NoriRouteMapEngine.matchPlaceCoordinate(stops.last);
      if (anchor != null) {
        nextPt = anchor;
      }
      if (nextLabel.isEmpty) {
        final near = NoriRouteMapEngine.findNearestLandmark(nextPt);
        nextLabel = near?.name ??
            '${nextPt.lat.toStringAsFixed(5)}, ${nextPt.lng.toStringAsFixed(5)}';
      }
    } else {
      final near = NoriRouteMapEngine.findNearestLandmark(hub);
      nextLabel = near?.name ?? 'Lotte Center Hà Nội';
    }

    setState(() {
      _slotKind = kind;
      _slotIndex = index;
      _searchCtrl.text = curLabel;
      _pickedPoint = nextPt;
      _pickedLabel = nextLabel;
      _cameraCenter = nextPt;
      _zoom = nextZoom;
      _suggestions = NoriRouteMapEngine.localPlaceSuggestions(
        curLabel,
        branch: widget.branch,
        limit: 6,
      );
      _showSuggestions = false;
    });

    if (curLabel.isNotEmpty && matched == null) {
      unawaited(_resolveTypedQuery(curLabel));
    } else {
      unawaited(_refreshCarDrivingRoute(autoFit: autoFit));
    }
  }

  bool _isSlotActive(String kind) {
    if (_slotKind == kind) return true;
    if (_slotKind == 'index') {
      if (kind == 'pickup' && _slotIndex == 0) return true;
      if (kind == 'dropoff' &&
          _currentStops.length >= 2 &&
          _slotIndex == _currentStops.length - 1) {
        return true;
      }
    }
    return false;
  }

  String _dialogTitle(AppLang lang) {
    if (_isSlotActive('pickup')) {
      return bi(
        lang,
        '📍 Chọn Điểm đón trên Bản đồ',
        '📍 マップで迎車場所を選択',
        '📍 Pick Pickup on Map',
      );
    }
    if (_isSlotActive('dropoff')) {
      return bi(
        lang,
        '📍 Chọn Điểm trả trên Bản đồ',
        '📍 マップで降車場所を選択',
        '📍 Pick Drop-off on Map',
      );
    }
    if (_slotKind == 'index') {
      return bi(
        lang,
        '📍 Chỉnh Điểm dừng #$_slotIndex',
        '📍 経由地 #$_slotIndex を編集',
        '📍 Edit Stop #$_slotIndex',
      );
    }
    return bi(
      lang,
      '📍 Thêm Điểm dừng tiếp theo',
      '📍 経由地をマップから追加',
      '📍 Add Next Stop on Map',
    );
  }

  void _onSearchChanged(String raw) {
    final trimmed = raw.trim();
    final pastedCoords =
        NoriRouteMapEngine.extractCoordsFromGoogleMapsUrl(trimmed);
    if (pastedCoords.isNotEmpty) {
      setState(() => _showSuggestions = false);
      unawaited(_dropPinAndReverseGeocode(pastedCoords.first, recenter: true));
      return;
    }

    final directCoord = NoriRouteMapEngine.matchPlaceCoordinate(trimmed);
    if (directCoord != null &&
        RegExp(r'^-?\d{1,2}\.\d{3,}\s*,\s*-?\d{2,3}\.\d{3,}$')
            .hasMatch(trimmed)) {
      setState(() => _showSuggestions = false);
      unawaited(_dropPinAndReverseGeocode(directCoord, recenter: true));
      return;
    }

    final local = NoriRouteMapEngine.localPlaceSuggestions(
      trimmed,
      branch: widget.branch,
      limit: 6,
    );
    setState(() {
      _suggestions = local;
      _showSuggestions = local.isNotEmpty;
    });

    _searchDebounce?.cancel();
    if (trimmed.length < 3) return;
    _searchDebounce = Timer(const Duration(milliseconds: 240), () async {
      final hits = await NoriRouteMapEngine.searchPlaceSuggestions(
        trimmed,
        branch: widget.branch,
        limit: 7,
      );
      if (!mounted) return;
      setState(() {
        _suggestions = hits;
        _showSuggestions = hits.isNotEmpty;
      });
    });
  }

  void _pickSuggestion(PlaceSuggestion item) {
    final clean = NoriRouteMapEngine.sanitizeStopLabelForRoute(item.name);
    NoriRouteMapEngine.cachePlaceCoordinate(clean, item.point);
    setState(() {
      _showSuggestions = false;
      _pickedPoint = item.point;
      _pickedLabel = clean;
      _searchCtrl.text = clean;
      _cameraCenter = item.point;
      _zoom = 15;
    });
    unawaited(_refreshCarDrivingRoute());
  }

  Future<void> _resolveTypedQuery(String raw) async {
    final clean = raw.trim();
    if (clean.isEmpty) return;
    final pasted = NoriRouteMapEngine.extractCoordsFromGoogleMapsUrl(clean);
    if (pasted.isNotEmpty) {
      await _dropPinAndReverseGeocode(pasted.first, recenter: true);
      return;
    }

    setState(() {
      _searching = true;
      _showSuggestions = false;
    });
    try {
      final hits = await NoriRouteMapEngine.searchPlaceSuggestions(
        clean,
        branch: widget.branch,
        limit: 4,
      );
      if (!mounted) return;
      if (hits.isNotEmpty) {
        final top = hits.first;
        final label = NoriRouteMapEngine.sanitizeStopLabelForRoute(top.name);
        NoriRouteMapEngine.cachePlaceCoordinate(label, top.point);
        setState(() {
          _pickedPoint = top.point;
          _pickedLabel = label;
          _cameraCenter = top.point;
          _zoom = 15;
        });
        unawaited(_refreshCarDrivingRoute());
      } else {
        setState(() {
          _pickedLabel = NoriRouteMapEngine.sanitizeStopLabelForRoute(clean);
        });
      }
    } finally {
      if (mounted) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _dropPinAndReverseGeocode(
    LatLngPoint pt, {
    bool recenter = false,
  }) async {
    if (!NoriRouteMapEngine.isValidVietnamCoord(pt.lat, pt.lng)) return;
    final seq = ++_reverseSeq;
    setState(() {
      _pickedPoint = pt;
      if (recenter) {
        _cameraCenter = pt;
        if (_zoom < 15) _zoom = 15;
      }
      _reverseLoading = true;
      _showSuggestions = false;
    });
    unawaited(_refreshCarDrivingRoute());

    final rev = await NoriRouteMapEngine.reverseGeocodeInVietnam(
      pt,
      langCode: _langCode,
    );
    if (!mounted || seq != _reverseSeq) return;
    setState(() {
      _reverseLoading = false;
      _pickedLabel = rev.label;
      _searchCtrl.text = rev.label;
    });
  }

  void _removeStopAt(int idx) {
    final nextRoute = NoriRouteMapEngine.removeStopFromRoute(_routeText, idx);
    setState(() => _routeText = nextRoute);
    widget.onRouteChanged(nextRoute);
    final rem = NoriRouteMapEngine.parseRouteStopsAndPurpose(nextRoute).stops;
    _hydrateSlot(rem.length == 1 ? 'dropoff' : 'pickup');
  }

  void _confirm({required bool continuePicking}) {
    final rawLabel = _pickedLabel.trim().isNotEmpty
        ? _pickedLabel.trim()
        : _searchCtrl.text.trim();
    final cleanLabel = NoriRouteMapEngine.sanitizeStopLabelForRoute(rawLabel);
    if (cleanLabel.isEmpty) return;

    final nextRoute = NoriRouteMapEngine.applyPickedStopToRoute(
      currentRoute: _routeText,
      targetKind: _slotKind,
      targetIndex: _slotIndex,
      rawStopLabel: cleanLabel,
      point: _pickedPoint,
    );

    setState(() => _routeText = nextRoute);
    widget.onRouteChanged(nextRoute);

    if (!continuePicking) {
      Navigator.of(context).pop();
      return;
    }

    final updatedStops =
        NoriRouteMapEngine.parseRouteStopsAndPurpose(nextRoute).stops;
    if (updatedStops.length <= 1) {
      _hydrateSlot('dropoff');
    } else {
      _hydrateSlot('add');
    }
  }

  LatLngPoint _screenToLatLng(
    Offset localPos,
    double vw,
    double vh,
  ) {
    final zD = _zoom.toDouble();
    final cx = MercatorProjection.lonToWorldX(_cameraCenter.lng, zD);
    final cy = MercatorProjection.latToWorldY(_cameraCenter.lat, zD);
    final wx = cx - vw / 2.0 + localPos.dx;
    final wy = cy - vh / 2.0 + localPos.dy;
    return LatLngPoint(
      MercatorProjection.worldYToLat(wy, zD),
      MercatorProjection.worldXToLon(wx, zD),
    );
  }

  Offset _latLngToScreen(
    LatLngPoint pt,
    double vw,
    double vh,
  ) {
    final zD = _zoom.toDouble();
    final cx = MercatorProjection.lonToWorldX(_cameraCenter.lng, zD);
    final cy = MercatorProjection.latToWorldY(_cameraCenter.lat, zD);
    final wx = MercatorProjection.lonToWorldX(pt.lng, zD);
    final wy = MercatorProjection.latToWorldY(pt.lat, zD);
    return Offset(
      vw / 2.0 + (wx - cx),
      vh / 2.0 + (wy - cy),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang;
    final stops = _currentStops;
    final displayPicked = _pickedLabel.trim().isNotEmpty
        ? _pickedLabel.trim()
        : '${_pickedPoint.lat.toStringAsFixed(5)}, ${_pickedPoint.lng.toStringAsFixed(5)}';
    final fullGmapUrl = NoriRouteMapEngine.buildSinglePointGoogleMapsUrl(
      displayPicked,
      point: _pickedPoint,
    );

    return Dialog(
      key: const Key('dlg_cus_map_picker'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Header
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _dialogTitle(lang),
                      key: const Key('lbl_cus_map_title'),
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: NoriTheme.text,
                      ),
                    ),
                  ),
                  InkWell(
                    key: const Key('btn_cus_map_close'),
                    onTap: () => Navigator.of(context).pop(),
                    borderRadius: BorderRadius.circular(8),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, size: 19),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // 2. Target Stop Selector Box
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _SlotChoiceChip(
                          chipKey: const Key('btn_cus_map_slot_pickup'),
                          label: '🟢 ${bi(lang, 'Điểm đón', '迎車', 'Pickup')}',
                          active: _isSlotActive('pickup'),
                          activeColor: const Color(0xFF059669),
                          onTap: () => _hydrateSlot('pickup'),
                        ),
                        _SlotChoiceChip(
                          chipKey: const Key('btn_cus_map_slot_dropoff'),
                          label: '🏁 ${bi(lang, 'Điểm trả', '降車', 'Drop-off')}',
                          active: _isSlotActive('dropoff'),
                          activeColor: const Color(0xFFE11D48),
                          onTap: () => _hydrateSlot('dropoff'),
                        ),
                        _SlotChoiceChip(
                          chipKey: const Key('btn_cus_map_slot_add'),
                          label:
                              '＋ ${bi(lang, 'Thêm điểm', '経由地追加', 'Add Stop')}',
                          active: _slotKind == 'add',
                          activeColor: NoriTheme.primary,
                          onTap: () => _hydrateSlot('add'),
                        ),
                      ],
                    ),
                    if (stops.isNotEmpty) ...[
                      const SizedBox(height: 7),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (var i = 0; i < stops.length; i++) ...[
                            if (i > 0)
                              const Text(
                                '→',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF94A3B8),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            InkWell(
                              onTap: () => _hydrateSlot('index', index: i),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: (_slotKind == 'index' &&
                                          _slotIndex == i)
                                      ? NoriTheme.primary
                                      : const Color(0xFFFFFFFF),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: (_slotKind == 'index' &&
                                            _slotIndex == i)
                                        ? NoriTheme.primary
                                        : const Color(0xFFCBD5E1),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 145),
                                      child: Text(
                                        '${i == 0 ? '🟢' : (i == stops.length - 1 && stops.length > 1 ? '🏁' : '🟠 $i.')} ${stops[i]}',
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: (_slotKind == 'index' &&
                                                  _slotIndex == i)
                                              ? Colors.white
                                              : NoriTheme.text,
                                        ),
                                      ),
                                    ),
                                    if (stops.length > 1) ...[
                                      const SizedBox(width: 4),
                                      GestureDetector(
                                        onTap: () => _removeStopAt(i),
                                        child: Icon(
                                          Icons.close,
                                          size: 12,
                                          color: (_slotKind == 'index' &&
                                                  _slotIndex == i)
                                              ? Colors.white70
                                              : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // 3. Search Bar + Mode Toggle
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('inp_cus_map_search'),
                      controller: _searchCtrl,
                      onChanged: _onSearchChanged,
                      onTap: () {
                        final list = NoriRouteMapEngine.localPlaceSuggestions(
                          _searchCtrl.text,
                          branch: widget.branch,
                          limit: 6,
                        );
                        setState(() {
                          _suggestions = list;
                          _showSuggestions = list.isNotEmpty;
                        });
                      },
                      onSubmitted: _resolveTypedQuery,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        hintText: bi(
                          lang,
                          'Tìm địa chỉ, tòa nhà, KCN hoặc dán tọa độ...',
                          '住所・建物・工業団地を検索...',
                          'Search address, building, IP, or paste coords...',
                        ),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 16),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _onSearchChanged('');
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 38,
                    child: OutlinedButton(
                      key: const Key('btn_cus_map_search'),
                      onPressed: _searching
                          ? null
                          : () => _resolveTypedQuery(_searchCtrl.text),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: _searching
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              '🔍 ${bi(lang, 'Tìm', '検索', 'Find')}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ],
              ),

              if (_showSuggestions && _suggestions.isNotEmpty)
                Container(
                  key: const Key('list_cus_map_suggestions'),
                  margin: const EdgeInsets.only(top: 4),
                  constraints: const BoxConstraints(maxHeight: 155),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFCBD5E1)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1F0F172A),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _suggestions.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    itemBuilder: (_, idx) {
                      final item = _suggestions[idx];
                      return InkWell(
                        key: Key('item_cus_map_sug_$idx'),
                        onTap: () => _pickSuggestion(item),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '📍 ${item.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: NoriTheme.text,
                                ),
                              ),
                              Text(
                                item.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),

              const SizedBox(height: 8),

              // Mode Switcher Row (Street Pin Map vs Satellite Map — 100% Free, Zero API Key)
              Row(
                key: const Key('tab_cus_map_mode'),
                children: [
                  Expanded(
                    child: InkWell(
                      key: const Key('btn_cus_mode_street'),
                      onTap: () => setState(() => _satelliteMode = false),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: !_satelliteMode
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: !_satelliteMode
                                ? const Color(0xFF3B82F6)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Text(
                          '📌 ${bi(lang, 'Bản đồ Đường phố', 'ストリート地図', 'Street Pin Map')}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: !_satelliteMode
                                ? const Color(0xFF1D4ED8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: InkWell(
                      key: const Key('btn_cus_mode_satellite'),
                      onTap: () => setState(() => _satelliteMode = true),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _satelliteMode
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _satelliteMode
                                ? const Color(0xFF3B82F6)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Text(
                          '🛰️ ${bi(lang, 'Bản đồ Vệ tinh', '衛星写真', 'Satellite Map')}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _satelliteMode
                                ? const Color(0xFF1D4ED8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // 4. Interactive Slippy Map Canvas (Tap to Drop Pin + Drag to Pan)
              SizedBox(
                key: const Key('box_cus_map_canvas'),
                height: 235,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: LayoutBuilder(
                      builder: (ctx, constraints) {
                        final vw = math.max(220.0, constraints.maxWidth);
                        final vh = math.max(180.0, constraints.maxHeight);
                        _lastViewportW = vw;
                        _lastViewportH = vh;
                        final zD = _zoom.toDouble();
                        final centerWx = MercatorProjection.lonToWorldX(
                          _cameraCenter.lng,
                          zD,
                        );
                        final centerWy = MercatorProjection.latToWorldY(
                          _cameraCenter.lat,
                          zD,
                        );

                        final editIdx = _activeEditingIndex;
                        final roadLatLngs = (_carRoute != null &&
                                _carRoute!.points.length >= 2)
                            ? _carRoute!.points
                            : _effectiveWaypoints;
                        final roadOffsets = [
                          for (final pt in roadLatLngs)
                            _latLngToScreen(pt, vw, vh),
                        ];

                        final existingMarkers = <Widget>[];
                        ({Offset pos, Color color, String text})? hoveredMeta;
                        for (var i = 0; i < stops.length; i++) {
                          if (i == editIdx) continue;
                          final pt = NoriRouteMapEngine.matchPlaceCoordinate(
                            stops[i],
                          );
                          if (pt == null) continue;
                          final off = _latLngToScreen(pt, vw, vh);
                          if (off.dx >= -24 &&
                              off.dx <= vw + 24 &&
                              off.dy >= -24 &&
                              off.dy <= vh + 24) {
                            final isFirst = i == 0;
                            final isLast =
                                i == stops.length - 1 && stops.length > 1;
                            final pinColor = isFirst
                                ? const Color(0xFF059669)
                                : (isLast
                                    ? const Color(0xFFE11D48)
                                    : const Color(0xFFD97706));
                            final code =
                                isFirst ? 'A' : (isLast ? 'B' : '$i');
                            final pinId = 'stop_$i';
                            final labelPrefix = isFirst
                                ? '🟢 ${bi(lang, 'Điểm đón', '迎車', 'Pickup')}'
                                : (isLast
                                    ? '🏁 ${bi(lang, 'Điểm đến', '目的地', 'Drop-off')}'
                                    : '🟠 ${bi(lang, 'Điểm', '経由', 'Stop')} $i');
                            if (_hoveredPickerPin == pinId) {
                              hoveredMeta = (
                                pos: off,
                                color: pinColor,
                                text: '$labelPrefix: ${stops[i]}',
                              );
                            }
                            existingMarkers.add(
                              Positioned(
                                left: off.dx - 11,
                                top: off.dy - 11,
                                width: 22,
                                height: 22,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  onEnter: (_) => setState(
                                    () => _hoveredPickerPin = pinId,
                                  ),
                                  onExit: (_) {
                                    if (_hoveredPickerPin == pinId) {
                                      setState(() => _hoveredPickerPin = null);
                                    }
                                  },
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () => _hydrateSlot('index', index: i),
                                    child: Center(
                                      child: Container(
                                        width: 18,
                                        height: 18,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: pinColor,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 1.8,
                                          ),
                                          boxShadow: const [
                                            BoxShadow(
                                              color: Color(0x3D0F172A),
                                              blurRadius: 4,
                                              offset: Offset(0, 1.5),
                                            ),
                                          ],
                                        ),
                                        child: Text(
                                          code,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9,
                                            fontWeight: FontWeight.w900,
                                            height: 1.0,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }
                        }

                        final activeOff =
                            _latLngToScreen(_pickedPoint, vw, vh);
                        final activeColor = _isSlotActive('pickup')
                            ? const Color(0xFF059669)
                            : (_isSlotActive('dropoff')
                                ? const Color(0xFFE11D48)
                                : NoriTheme.primary);
                        if (_hoveredPickerPin == 'active') {
                          hoveredMeta = (
                            pos: activeOff,
                            color: activeColor,
                            text: '📍 $displayPicked',
                          );
                        }

                        return Stack(
                          children: [
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapUp: (details) {
                                  final tappedPt = _screenToLatLng(
                                    details.localPosition,
                                    vw,
                                    vh,
                                  );
                                  unawaited(
                                    _dropPinAndReverseGeocode(tappedPt),
                                  );
                                },
                                onPanUpdate: (details) {
                                  final nextWx = centerWx - details.delta.dx;
                                  final nextWy = centerWy - details.delta.dy;
                                  final nextLat = MercatorProjection.worldYToLat(
                                    nextWy,
                                    zD,
                                  ).clamp(8.0, 23.8);
                                  final nextLng = MercatorProjection.worldXToLon(
                                    nextWx,
                                    zD,
                                  ).clamp(102.0, 110.2);
                                  setState(() {
                                    _cameraCenter =
                                        LatLngPoint(nextLat, nextLng);
                                  });
                                },
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: _PickerSlippyTiles(
                                        viewportWidth: vw,
                                        viewportHeight: vh,
                                        zoom: _zoom,
                                        centerWorldX: centerWx,
                                        centerWorldY: centerWy,
                                        satellite: _satelliteMode,
                                      ),
                                    ),
                                      if (roadOffsets.length >= 2)
                                        Positioned.fill(
                                          child: IgnorePointer(
                                            child: CustomPaint(
                                              painter: _CarRoadPolylinePainter(
                                                points: roadOffsets,
                                                provisional: _routingLoading &&
                                                    (_carRoute == null ||
                                                        !_carRoute!.fromOsrm),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              ...existingMarkers,
                              if (activeOff.dx >= -30 &&
                                  activeOff.dx <= vw + 30 &&
                                  activeOff.dy >= -30 &&
                                  activeOff.dy <= vh + 30)
                                Positioned(
                                  left: activeOff.dx - 13,
                                  top: activeOff.dy - 24,
                                  width: 26,
                                  height: 26,
                                  child: MouseRegion(
                                    onEnter: (_) => setState(
                                      () => _hoveredPickerPin = 'active',
                                    ),
                                    onExit: (_) {
                                      if (_hoveredPickerPin == 'active') {
                                        setState(
                                          () => _hoveredPickerPin = null,
                                        );
                                      }
                                    },
                                    child: IgnorePointer(
                                      child: Icon(
                                        Icons.location_pin,
                                        size: 26,
                                        color: activeColor,
                                        shadows: const [
                                          Shadow(
                                            color: Color(0x55000000),
                                            blurRadius: 5,
                                            offset: Offset(0, 1.5),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (hoveredMeta != null)
                                Positioned(
                                  left: (hoveredMeta.pos.dx - 92).clamp(
                                    8.0,
                                    math.max(8.0, vw - 192.0),
                                  ),
                                  top: hoveredMeta.pos.dy >= 52
                                      ? hoveredMeta.pos.dy - 40
                                      : hoveredMeta.pos.dy + 16,
                                  width: math.min(184.0, vw - 16.0),
                                  child: IgnorePointer(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xF20F172A),
                                        borderRadius: BorderRadius.circular(7),
                                        border: Border.all(
                                          color: hoveredMeta.color,
                                        ),
                                      ),
                                      child: Text(
                                        hoveredMeta.text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                            // Top-left instruction pill
                            Positioned(
                              left: 8,
                              top: 8,
                              right: 48,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC0F172A),
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    bi(
                                      lang,
                                      '👆 Chạm vào bản đồ để chấm ghim & tự lấy địa chỉ',
                                      '👆 地図をタップしてピン指定・住所を自動取得',
                                      '👆 Tap anywhere on map to drop pin & fetch address',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Zoom & Recenter controls
                            Positioned(
                              right: 8,
                              top: 8,
                              child: Column(
                                children: [
                                  _MapCtrlBtn(
                                    btnKey: const Key('btn_cus_map_zoom_in'),
                                    icon: Icons.add,
                                    onTap: () => setState(
                                      () => _zoom = (_zoom + 1).clamp(8, 18),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  _MapCtrlBtn(
                                    btnKey: const Key('btn_cus_map_zoom_out'),
                                    icon: Icons.remove,
                                    onTap: () => setState(
                                      () => _zoom = (_zoom - 1).clamp(8, 18),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  _MapCtrlBtn(
                                    btnKey: const Key('btn_cus_map_recenter'),
                                    icon: Icons.my_location,
                                    color: NoriTheme.primary,
                                    onTap: () => setState(
                                      () => _cameraCenter = _pickedPoint,
                                    ),
                                  ),
                                  if (_effectiveWaypoints.length >= 2) ...[
                                    const SizedBox(height: 4),
                                    _MapCtrlBtn(
                                      btnKey:
                                          const Key('btn_cus_map_fit_route'),
                                      icon: Icons.fit_screen_outlined,
                                      color: const Color(0xFF059669),
                                      onTap: _fitRouteBounds,
                                    ),
                                  ],
                                ],
                              ),
                            ),

                            // Bottom-left Car Driving Road Route summary pill
                            if (_effectiveWaypoints.length >= 2 &&
                                (_carRoute != null || _routingLoading))
                              Positioned(
                                left: 8,
                                bottom: 8,
                                child: IgnorePointer(
                                  child: Container(
                                    key: const Key('lbl_cus_car_route_summary'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xE6172554),
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: const Color(0x6660A5FA),
                                      ),
                                    ),
                                    child: Text(
                                      _carRoute != null
                                          ? bi(
                                              lang,
                                              '🚗 Đường bộ ô tô: ${_carRoute!.distanceKm.toStringAsFixed(1)} km · ~${_carRoute!.durationMinutes} phút',
                                              '🚗 車ルート: ${_carRoute!.distanceKm.toStringAsFixed(1)} km · 約${_carRoute!.durationMinutes}分',
                                              '🚗 Car road: ${_carRoute!.distanceKm.toStringAsFixed(1)} km · ~${_carRoute!.durationMinutes} min',
                                            )
                                          : bi(
                                              lang,
                                              '🚗 Đang tính đường bộ ô tô...',
                                              '🚗 車ルートを計算中...',
                                              '🚗 Calculating car road...',
                                            ),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // 5. Selected Location Summary Bar
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                bi(
                                  lang,
                                  'Địa điểm đang chọn:',
                                  '選択中の場所:',
                                  'Selected:',
                                ),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '📍 ${_pickedPoint.lat.toStringAsFixed(4)}, ${_pickedPoint.lng.toStringAsFixed(4)}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1D4ED8),
                                  ),
                                ),
                              ),
                              if (_reverseLoading) ...[
                                const SizedBox(width: 6),
                                const SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _reverseLoading
                                ? bi(
                                    lang,
                                    'Đang lấy địa chỉ...',
                                    '住所を取得中...',
                                    'Fetching address...',
                                  )
                                : displayPicked,
                            key: const Key('lbl_cus_map_picked'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: NoriTheme.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      key: const Key('btn_cus_open_full_gmap'),
                      onTap: () => openExternalUrl(fullGmapUrl),
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Text(
                          bi(
                            lang,
                            'Google Maps ↗',
                            'マップ ↗',
                            'Maps ↗',
                          ),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: NoriTheme.text,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // 6. Footer Actions
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const Key('btn_cus_map_cancel'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(bi(lang, 'Hủy', 'キャンセル', 'Cancel')),
                  ),
                  OutlinedButton(
                    key: const Key('btn_cus_map_apply_next'),
                    onPressed: _reverseLoading
                        ? null
                        : () => _confirm(continuePicking: true),
                    child: Text(
                      _isSlotActive('pickup') && stops.length <= 1
                          ? bi(
                              lang,
                              '＋ Lưu & Chọn Điểm trả',
                              '＋ 保存して降車選択',
                              '＋ Save & Pick Drop-off',
                            )
                          : bi(
                              lang,
                              '＋ Lưu & Chọn tiếp',
                              '＋ 保存して次へ',
                              '＋ Save & Next',
                            ),
                    ),
                  ),
                  ElevatedButton(
                    key: const Key('btn_cus_map_confirm'),
                    onPressed: _reverseLoading
                        ? null
                        : () => _confirm(continuePicking: false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: NoriTheme.primary,
                      foregroundColor: Colors.white,
                    ),
                    child: Text(
                      bi(
                        lang,
                        '✅ Chọn điểm này',
                        '✅ この場所を選択',
                        '✅ Use Location',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlotChoiceChip extends StatelessWidget {
  const _SlotChoiceChip({
    required this.chipKey,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final Key chipKey;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      key: chipKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? activeColor : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? activeColor : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : NoriTheme.text,
          ),
        ),
      ),
    );
  }
}

class _MapCtrlBtn extends StatelessWidget {
  const _MapCtrlBtn({
    required this.btnKey,
    required this.icon,
    required this.onTap,
    this.color = const Color(0xFF334155),
  });

  final Key btnKey;
  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      borderRadius: BorderRadius.circular(7),
      elevation: 1.5,
      child: InkWell(
        key: btnKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          width: 30,
          height: 30,
          child: Icon(icon, size: 17, color: color),
        ),
      ),
    );
  }
}

class _PickerSlippyTiles extends StatelessWidget {
  const _PickerSlippyTiles({
    required this.viewportWidth,
    required this.viewportHeight,
    required this.zoom,
    required this.centerWorldX,
    required this.centerWorldY,
    required this.satellite,
  });

  final double viewportWidth;
  final double viewportHeight;
  final int zoom;
  final double centerWorldX;
  final double centerWorldY;
  final bool satellite;

  @override
  Widget build(BuildContext context) {
    if (isFlutterTestEnv) {
      return CustomPaint(painter: _PickerGridBackdropPainter());
    }

    final maxTile = (1 << zoom) - 1;
    final topLeftWx = centerWorldX - viewportWidth / 2.0;
    final topLeftWy = centerWorldY - viewportHeight / 2.0;

    final minTx = (topLeftWx / 256.0).floor();
    final maxTx = ((topLeftWx + viewportWidth) / 256.0).floor();
    final minTy = (topLeftWy / 256.0).floor().clamp(0, maxTile);
    final maxTy =
        ((topLeftWy + viewportHeight) / 256.0).floor().clamp(0, maxTile);

    final tileHeaders = mapTileHttpHeaders;
    final tileTag =
        NoriRouteMapEngine.mapModeNotifier.value.useVietmapTiles ? 'vm' : 'osm';
    final tiles = <Widget>[];
    for (var tx = minTx; tx <= maxTx; tx++) {
      final wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1);
      for (var ty = minTy; ty <= maxTy; ty++) {
        final left = tx * 256.0 - topLeftWx;
        final top = ty * 256.0 - topLeftWy;

        final primaryUrl = satellite
            ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$zoom/$ty/$wrappedTx'
            : NoriRouteMapEngine.buildStreetTileUrl(zoom, wrappedTx, ty);
        final fallbackUrl = satellite
            ? 'https://tile.openstreetmap.de/$zoom/$wrappedTx/$ty.png'
            : 'https://tile.openstreetmap.de/$zoom/$wrappedTx/$ty.png';
        final fallbackEsriStreet =
            'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/$zoom/$ty/$wrappedTx';

        tiles.add(
          Positioned(
            key: ValueKey(
              'picker_tile_${satellite ? 'sat' : tileTag}_${zoom}_${wrappedTx}_$ty',
            ),
            left: left,
            top: top,
            width: 256.5,
            height: 256.5,
            child: Image.network(
              primaryUrl,
              headers: tileHeaders,
              fit: BoxFit.fill,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Image.network(
                fallbackUrl,
                headers: tileHeaders,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => Image.network(
                  fallbackEsriStreet,
                  headers: tileHeaders,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      }
    }

    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(painter: _PickerGridBackdropPainter()),
        ),
        ...tiles,
      ],
    );
  }
}

class _PickerGridBackdropPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 1.0;
    for (double x = 0; x <= size.width; x += 28) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y <= size.height; y += 28) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CarRoadPolylinePainter extends CustomPainter {
  const _CarRoadPolylinePainter({
    required this.points,
    this.provisional = false,
  });

  final List<Offset> points;
  final bool provisional;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);

    if (provisional) {
      final dashPaint = Paint()
        ..color = const Color(0xCC2563EB)
        ..strokeWidth = 3.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      for (var i = 0; i < points.length - 1; i++) {
        var a = points[i];
        final b = points[i + 1];
        var dist = (b - a).distance;
        if (dist < 1) continue;
        final dir = (b - a) / dist;
        var draw = true;
        while (dist > 0) {
          final seg = math.min(dist, draw ? 8.0 : 6.0);
          final next = a + dir * seg;
          if (draw) canvas.drawLine(a, next, dashPaint);
          a = next;
          dist -= seg;
          draw = !draw;
        }
      }
      canvas.restore();
      return;
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }

    // 1. White contrast halo
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 2. Deep navy road casing
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF1E3A8A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 3. Vibrant royal-blue car route fill
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF2563EB)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // 4. White directional chevrons along the road direction
    final arrowPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.94)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    var distSinceLast = 22.0;
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      final seg = (b - a).distance;
      if (seg < 2.0) continue;
      final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
      var cursor = 54.0 - distSinceLast;
      while (cursor <= seg) {
        if (cursor >= 0) {
          final t = cursor / seg;
          final cx = a.dx + (b.dx - a.dx) * t;
          final cy = a.dy + (b.dy - a.dy) * t;
          const wing = 3.5;
          final chev = Path()
            ..moveTo(
              cx - wing * math.cos(angle - 0.65),
              cy - wing * math.sin(angle - 0.65),
            )
            ..lineTo(cx, cy)
            ..lineTo(
              cx - wing * math.cos(angle + 0.65),
              cy - wing * math.sin(angle + 0.65),
            );
          canvas.drawPath(chev, arrowPaint);
        }
        cursor += 54.0;
      }
      distSinceLast = (distSinceLast + seg) % 54.0;
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CarRoadPolylinePainter oldDelegate) => true;
}
