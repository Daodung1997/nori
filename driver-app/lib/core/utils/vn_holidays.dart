import '../i18n/nori_i18n.dart';

class VnHolidayInfo {
  const VnHolidayInfo({
    required this.iso,
    required this.nameVi,
    required this.nameJa,
    required this.nameEn,
    required this.shortVi,
    required this.shortJa,
    required this.shortEn,
    this.isSubstitute = false,
  });

  final String iso;
  final String nameVi;
  final String nameJa;
  final String nameEn;
  final String shortVi;
  final String shortJa;
  final String shortEn;
  final bool isSubstitute;

  String nameByLang(AppLang lang) {
    switch (lang) {
      case AppLang.ja:
        return nameJa;
      case AppLang.en:
        return nameEn;
      case AppLang.vi:
        return nameVi;
    }
  }

  String shortByLang(AppLang lang) {
    switch (lang) {
      case AppLang.ja:
        return shortJa;
      case AppLang.en:
        return shortEn;
      case AppLang.vi:
        return shortVi;
    }
  }
}

class VnHolidays {
  VnHolidays._();

  static String fmtIso(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  static List<VnHolidayInfo> _expandRange(
    String startIso,
    String endIso,
    String vi,
    String ja,
    String en,
    String svi,
    String sja,
    String sen, {
    String? subFromIso,
  }) {
    final start = DateTime.parse(startIso);
    final end = DateTime.parse(endIso);
    final out = <VnHolidayInfo>[];
    for (var cur = start;
        !cur.isAfter(end);
        cur = DateTime(cur.year, cur.month, cur.day + 1)) {
      final iso = fmtIso(cur);
      final isSub = subFromIso != null && iso.compareTo(subFromIso) >= 0;
      out.add(
        VnHolidayInfo(
          iso: iso,
          nameVi: isSub ? '$vi (Nghỉ bù)' : vi,
          nameJa: isSub ? '$ja（振替休日）' : ja,
          nameEn: isSub ? '$en (Substitute)' : en,
          shortVi: isSub ? 'Nghỉ bù' : svi,
          shortJa: isSub ? '振替休' : sja,
          shortEn: isSub ? 'Sub Off' : sen,
          isSubstitute: isSub,
        ),
      );
    }
    return out;
  }

  static final Map<String, VnHolidayInfo> _specialMap = _buildSpecialMap();

  static Map<String, VnHolidayInfo> _buildSpecialMap() {
    final list = <VnHolidayInfo>[
      // 2024 (Giáp Thìn)
      ..._expandRange(
        '2024-02-08',
        '2024-02-14',
        'Tết Nguyên Đán Giáp Thìn',
        '旧正月（テト休暇）',
        'Lunar New Year (Tet)',
        'Tết ÂL',
        '旧正月',
        'Tet',
        subFromIso: '2024-02-13',
      ),
      const VnHolidayInfo(
        iso: '2024-04-18',
        nameVi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)',
        nameJa: 'フン王記念日（旧暦3/10）',
        nameEn: 'Hung Kings Commemoration Day',
        shortVi: 'Giỗ Tổ',
        shortJa: 'フン王祝',
        shortEn: 'Hung Kings',
      ),
      const VnHolidayInfo(
        iso: '2024-09-03',
        nameVi: 'Nghỉ Quốc khánh (2/9)',
        nameJa: '建国記念日連休',
        nameEn: 'National Day Holiday',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Nat. Day',
      ),

      // 2025 (Ất Tỵ)
      ..._expandRange(
        '2025-01-27',
        '2025-02-02',
        'Tết Nguyên Đán Ất Tỵ',
        '旧正月（テト休暇）',
        'Lunar New Year (Tet)',
        'Tết ÂL',
        '旧正月',
        'Tet',
      ),
      const VnHolidayInfo(
        iso: '2025-04-07',
        nameVi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)',
        nameJa: 'フン王記念日（旧暦3/10）',
        nameEn: 'Hung Kings Commemoration Day',
        shortVi: 'Giỗ Tổ',
        shortJa: 'フン王祝',
        shortEn: 'Hung Kings',
      ),
      const VnHolidayInfo(
        iso: '2025-09-01',
        nameVi: 'Nghỉ Quốc khánh (2/9)',
        nameJa: '建国記念日連休',
        nameEn: 'National Day Holiday',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Nat. Day',
      ),

      // 2026 (Bính Ngọ)
      ..._expandRange(
        '2026-02-16',
        '2026-02-20',
        'Tết Nguyên Đán Bính Ngọ',
        '旧正月（テト休暇）',
        'Lunar New Year (Tet)',
        'Tết ÂL',
        '旧正月',
        'Tet',
      ),
      const VnHolidayInfo(
        iso: '2026-04-26',
        nameVi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)',
        nameJa: 'フン王記念日（旧暦3/10）',
        nameEn: 'Hung Kings Commemoration Day',
        shortVi: 'Giỗ Tổ',
        shortJa: 'フン王祝',
        shortEn: 'Hung Kings',
      ),
      const VnHolidayInfo(
        iso: '2026-04-27',
        nameVi: 'Nghỉ bù Giỗ Tổ Hùng Vương',
        nameJa: 'フン王記念日（振替休日）',
        nameEn: 'Hung Kings Day (Substitute)',
        shortVi: 'Nghỉ bù',
        shortJa: '振替休',
        shortEn: 'Sub Off',
        isSubstitute: true,
      ),
      const VnHolidayInfo(
        iso: '2026-09-01',
        nameVi: 'Nghỉ Quốc khánh (2/9)',
        nameJa: '建国記念日連休',
        nameEn: 'National Day Holiday',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Nat. Day',
      ),

      // 2027 (Đinh Mùi)
      ..._expandRange(
        '2027-02-05',
        '2027-02-11',
        'Tết Nguyên Đán Đinh Mùi',
        '旧正月（テト休暇）',
        'Lunar New Year (Tet)',
        'Tết ÂL',
        '旧正月',
        'Tet',
        subFromIso: '2027-02-10',
      ),
      const VnHolidayInfo(
        iso: '2027-04-16',
        nameVi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)',
        nameJa: 'フン王記念日（旧暦3/10）',
        nameEn: 'Hung Kings Commemoration Day',
        shortVi: 'Giỗ Tổ',
        shortJa: 'フン王祝',
        shortEn: 'Hung Kings',
      ),
      const VnHolidayInfo(
        iso: '2027-05-03',
        nameVi: 'Nghỉ bù Quốc tế Lao động (1/5)',
        nameJa: 'メーデー（振替休日）',
        nameEn: 'Labor Day (Substitute)',
        shortVi: 'Nghỉ bù',
        shortJa: '振替休',
        shortEn: 'Sub Off',
        isSubstitute: true,
      ),
      const VnHolidayInfo(
        iso: '2027-09-03',
        nameVi: 'Nghỉ Quốc khánh (2/9)',
        nameJa: '建国記念日連休',
        nameEn: 'National Day Holiday',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Nat. Day',
      ),

      // 2028 (Mậu Thân)
      const VnHolidayInfo(
        iso: '2028-01-03',
        nameVi: 'Nghỉ bù Tết Dương lịch',
        nameJa: '新暦正月（振替休日）',
        nameEn: "New Year's Day (Substitute)",
        shortVi: 'Nghỉ bù',
        shortJa: '振替休',
        shortEn: 'Sub Off',
        isSubstitute: true,
      ),
      ..._expandRange(
        '2028-01-25',
        '2028-01-31',
        'Tết Nguyên Đán Mậu Thân',
        '旧正月（テト休暇）',
        'Lunar New Year (Tet)',
        'Tết ÂL',
        '旧正月',
        'Tet',
        subFromIso: '2028-01-31',
      ),
      const VnHolidayInfo(
        iso: '2028-04-04',
        nameVi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)',
        nameJa: 'フン王記念日（旧暦3/10）',
        nameEn: 'Hung Kings Commemoration Day',
        shortVi: 'Giỗ Tổ',
        shortJa: 'フン王祝',
        shortEn: 'Hung Kings',
      ),
      const VnHolidayInfo(
        iso: '2028-05-02',
        nameVi: 'Nghỉ bù Ngày Chiến thắng (30/4)',
        nameJa: '南部解放記念日（振替休日）',
        nameEn: 'Reunification Day (Substitute)',
        shortVi: 'Nghỉ bù',
        shortJa: '振替休',
        shortEn: 'Sub Off',
        isSubstitute: true,
      ),
      const VnHolidayInfo(
        iso: '2028-09-03',
        nameVi: 'Nghỉ Quốc khánh (2/9)',
        nameJa: '建国記念日連休',
        nameEn: 'National Day Holiday',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Nat. Day',
      ),
      const VnHolidayInfo(
        iso: '2028-09-04',
        nameVi: 'Nghỉ bù Quốc khánh (2/9)',
        nameJa: '建国記念日（振替休日）',
        nameEn: 'National Day (Substitute)',
        shortVi: 'Nghỉ bù',
        shortJa: '振替休',
        shortEn: 'Sub Off',
        isSubstitute: true,
      ),
      const VnHolidayInfo(
        iso: '2028-09-05',
        nameVi: 'Nghỉ bù Quốc khánh (2/9)',
        nameJa: '建国記念日（振替休日）',
        nameEn: 'National Day (Substitute)',
        shortVi: 'Nghỉ bù',
        shortJa: '振替休',
        shortEn: 'Sub Off',
        isSubstitute: true,
      ),

      // 2029 (Kỷ Dậu)
      ..._expandRange(
        '2029-02-12',
        '2029-02-16',
        'Tết Nguyên Đán Kỷ Dậu',
        '旧正月（テト休暇）',
        'Lunar New Year (Tet)',
        'Tết ÂL',
        '旧正月',
        'Tet',
      ),
      const VnHolidayInfo(
        iso: '2029-04-23',
        nameVi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)',
        nameJa: 'フン王記念日（旧暦3/10）',
        nameEn: 'Hung Kings Commemoration Day',
        shortVi: 'Giỗ Tổ',
        shortJa: 'フン王祝',
        shortEn: 'Hung Kings',
      ),
      const VnHolidayInfo(
        iso: '2029-09-03',
        nameVi: 'Nghỉ Quốc khánh (2/9)',
        nameJa: '建国記念日連休',
        nameEn: 'National Day Holiday',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Nat. Day',
      ),
      const VnHolidayInfo(
        iso: '2029-09-04',
        nameVi: 'Nghỉ bù Quốc khánh (2/9)',
        nameJa: '建国記念日（振替休日）',
        nameEn: 'National Day (Substitute)',
        shortVi: 'Nghỉ bù',
        shortJa: '振替休',
        shortEn: 'Sub Off',
        isSubstitute: true,
      ),

      // 2030 (Canh Tuất)
      ..._expandRange(
        '2030-02-01',
        '2030-02-07',
        'Tết Nguyên Đán Canh Tuất',
        '旧正月（テト休暇）',
        'Lunar New Year (Tet)',
        'Tết ÂL',
        '旧正月',
        'Tet',
        subFromIso: '2030-02-06',
      ),
      const VnHolidayInfo(
        iso: '2030-04-12',
        nameVi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)',
        nameJa: 'フン王記念日（旧暦3/10）',
        nameEn: 'Hung Kings Commemoration Day',
        shortVi: 'Giỗ Tổ',
        shortJa: 'フン王祝',
        shortEn: 'Hung Kings',
      ),
      const VnHolidayInfo(
        iso: '2030-09-03',
        nameVi: 'Nghỉ Quốc khánh (2/9)',
        nameJa: '建国記念日連休',
        nameEn: 'National Day Holiday',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Nat. Day',
      ),
    ];
    return {for (final item in list) item.iso: item};
  }

  static VnHolidayInfo? getHoliday(String iso) {
    final clean = iso.trim();
    if (clean.length != 10) return null;
    final mmdd = clean.substring(5);
    if (mmdd == '01-01') {
      return VnHolidayInfo(
        iso: clean,
        nameVi: 'Tết Dương lịch (1/1)',
        nameJa: '新暦正月・元日 (1/1)',
        nameEn: "New Year's Day (Jan 1)",
        shortVi: 'Tết DL',
        shortJa: '元日',
        shortEn: 'New Year',
      );
    }
    if (mmdd == '04-30') {
      return VnHolidayInfo(
        iso: clean,
        nameVi: 'Ngày Giải phóng miền Nam (30/4)',
        nameJa: '南部解放記念日 (4/30)',
        nameEn: 'Reunification Day (Apr 30)',
        shortVi: 'Lễ 30/4',
        shortJa: '4/30祝',
        shortEn: 'Apr 30',
      );
    }
    if (mmdd == '05-01') {
      return VnHolidayInfo(
        iso: clean,
        nameVi: 'Ngày Quốc tế Lao động (1/5)',
        nameJa: 'メーデー・労働者の日 (5/1)',
        nameEn: 'International Labor Day (May 1)',
        shortVi: 'Lễ 1/5',
        shortJa: '5/1祝',
        shortEn: 'May 1',
      );
    }
    if (mmdd == '09-02') {
      return VnHolidayInfo(
        iso: clean,
        nameVi: 'Ngày Quốc khánh Việt Nam (2/9)',
        nameJa: 'ベトナム建国記念日 (9/2)',
        nameEn: 'Vietnam National Day (Sep 2)',
        shortVi: 'Lễ 2/9',
        shortJa: '建国祝',
        shortEn: 'Sep 2',
      );
    }
    return _specialMap[clean];
  }

  static bool isHolidayIso(String iso) => getHoliday(iso) != null;

  static bool isSundayIso(String iso) {
    final dt = DateTime.tryParse(iso.trim());
    return dt != null && dt.weekday == DateTime.sunday;
  }

  static bool isSaturdayIso(String iso) {
    final dt = DateTime.tryParse(iso.trim());
    return dt != null && dt.weekday == DateTime.saturday;
  }

  static String weekdayShortByIso(String iso, AppLang lang) {
    final dt = DateTime.tryParse(iso.trim());
    if (dt == null) return '';
    const vi = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
    const ja = ['月', '火', '水', '木', '金', '土', '日'];
    const en = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final idx = (dt.weekday - 1).clamp(0, 6);
    switch (lang) {
      case AppLang.ja:
        return ja[idx];
      case AppLang.en:
        return en[idx];
      case AppLang.vi:
        return vi[idx];
    }
  }

  static List<VnHolidayInfo> holidaysInMonth(int year, int month) {
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final ym =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
    final out = <VnHolidayInfo>[];
    for (var d = 1; d <= daysInMonth; d++) {
      final iso = '$ym-${d.toString().padLeft(2, '0')}';
      final h = getHoliday(iso);
      if (h != null) out.add(h);
    }
    return out;
  }

  static List<({String dateLabel, String title, String firstIso})>
      groupedHolidaySummariesInMonth(int year, int month, AppLang lang) {
    final list = holidaysInMonth(year, month);
    if (list.isEmpty) return const [];
    final groups =
        <({int startDay, int endDay, int month, String title, String firstIso})>[];
    for (final h in list) {
      final d = int.tryParse(h.iso.substring(8, 10)) ?? 1;
      final m = int.tryParse(h.iso.substring(5, 7)) ?? month;
      final t = h.nameByLang(lang);
      if (groups.isNotEmpty &&
          groups.last.title == t &&
          d == groups.last.endDay + 1) {
        final prev = groups.removeLast();
        groups.add((
          startDay: prev.startDay,
          endDay: d,
          month: prev.month,
          title: prev.title,
          firstIso: prev.firstIso,
        ));
      } else {
        groups.add((
          startDay: d,
          endDay: d,
          month: m,
          title: t,
          firstIso: h.iso,
        ));
      }
    }
    return groups.map((g) {
      final s = g.startDay.toString().padLeft(2, '0');
      final e = g.endDay.toString().padLeft(2, '0');
      final mm = g.month.toString().padLeft(2, '0');
      return (
        dateLabel: g.startDay == g.endDay ? '$s/$mm' : '$s–$e/$mm',
        title: g.title,
        firstIso: g.firstIso,
      );
    }).toList();
  }
}
