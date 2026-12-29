import type { NoriLang } from '~/types/nori'

export interface VnHolidayInfo {
  iso: string
  name_vi: string
  name_ja: string
  name_en: string
  short_vi: string
  short_ja: string
  short_en: string
  isSubstitute?: boolean
}

export interface DayOffVisualMeta {
  iso: string
  weekdayIndex: number // 0 = Sun, 1 = Mon .. 6 = Sat
  isSunday: boolean
  isSaturday: boolean
  isHoliday: boolean
  isDayOff: boolean
  weekdayShort: string
  holiday: VnHolidayInfo | null
  holidayFullName: string
  holidayShortLabel: string
}

interface HolidaySeed {
  iso: string
  vi: string
  ja: string
  en: string
  svi: string
  sja: string
  sen: string
  sub?: boolean
}

function expandRange(
  startIso: string,
  endIso: string,
  vi: string,
  ja: string,
  en: string,
  svi: string,
  sja: string,
  sen: string,
  subFromIso?: string
): HolidaySeed[] {
  const start = new Date(`${startIso}T00:00:00Z`)
  const end = new Date(`${endIso}T00:00:00Z`)
  const out: HolidaySeed[] = []
  for (let t = start.getTime(); t <= end.getTime(); t += 86400000) {
    const dt = new Date(t)
    const iso = `${dt.getUTCFullYear()}-${String(dt.getUTCMonth() + 1).padStart(2, '0')}-${String(dt.getUTCDate()).padStart(2, '0')}`
    const isSub = Boolean(subFromIso && iso >= subFromIso)
    out.push({
      iso,
      vi: isSub ? `${vi} (Nghỉ bù)` : vi,
      ja: isSub ? `${ja}（振替休日）` : ja,
      en: isSub ? `${en} (Substitute)` : en,
      svi: isSub ? 'Nghỉ bù' : svi,
      sja: isSub ? '振替休' : sja,
      sen: isSub ? 'Sub Off' : sen,
      sub: isSub
    })
  }
  return out
}

/**
 * Official Vietnamese Public Holidays (Bộ luật Lao động Điều 112):
 * - Tết Dương lịch (01/01)
 * - Tết Nguyên Đán (Lunar New Year + official multi-day break)
 * - Giỗ Tổ Hùng Vương (10/3 Lunar)
 * - Ngày Chiến thắng / Giải phóng miền Nam (30/04)
 * - Ngày Quốc tế Lao động (01/05)
 * - Ngày Quốc khánh (02/09 + adjacent statutory day)
 * Includes official weekend substitute holidays (Nghỉ bù) for 2024–2030.
 */
const LUNAR_AND_SPECIAL_SEEDS: HolidaySeed[] = [
  // 2024 (Giáp Thìn)
  ...expandRange('2024-02-08', '2024-02-14', 'Tết Nguyên Đán Giáp Thìn', '旧正月（テト休暇）', 'Lunar New Year (Tet)', 'Tết ÂL', '旧正月', 'Tet', '2024-02-13'),
  { iso: '2024-04-18', vi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)', ja: 'フン王記念日（旧暦3/10）', en: 'Hung Kings Commemoration Day', svi: 'Giỗ Tổ', sja: 'フン王祝', sen: 'Hung Kings' },
  { iso: '2024-09-03', vi: 'Nghỉ Quốc khánh (2/9)', ja: '建国記念日連休', en: 'National Day Holiday', svi: 'Lễ 2/9', sja: '建国祝', sen: 'Nat. Day' },

  // 2025 (Ất Tỵ)
  ...expandRange('2025-01-27', '2025-02-02', 'Tết Nguyên Đán Ất Tỵ', '旧正月（テト休暇）', 'Lunar New Year (Tet)', 'Tết ÂL', '旧正月', 'Tet'),
  { iso: '2025-04-07', vi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)', ja: 'フン王記念日（旧暦3/10）', en: 'Hung Kings Commemoration Day', svi: 'Giỗ Tổ', sja: 'フン王祝', sen: 'Hung Kings' },
  { iso: '2025-09-01', vi: 'Nghỉ Quốc khánh (2/9)', ja: '建国記念日連休', en: 'National Day Holiday', svi: 'Lễ 2/9', sja: '建国祝', sen: 'Nat. Day' },

  // 2026 (Bính Ngọ)
  ...expandRange('2026-02-16', '2026-02-20', 'Tết Nguyên Đán Bính Ngọ', '旧正月（テト休暇）', 'Lunar New Year (Tet)', 'Tết ÂL', '旧正月', 'Tet'),
  { iso: '2026-04-26', vi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)', ja: 'フン王記念日（旧暦3/10）', en: 'Hung Kings Commemoration Day', svi: 'Giỗ Tổ', sja: 'フン王祝', sen: 'Hung Kings' },
  { iso: '2026-04-27', vi: 'Nghỉ bù Giỗ Tổ Hùng Vương', ja: 'フン王記念日（振替休日）', en: 'Hung Kings Day (Substitute)', svi: 'Nghỉ bù', sja: '振替休', sen: 'Sub Off', sub: true },
  { iso: '2026-09-01', vi: 'Nghỉ Quốc khánh (2/9)', ja: '建国記念日連休', en: 'National Day Holiday', svi: 'Lễ 2/9', sja: '建国祝', sen: 'Nat. Day' },

  // 2027 (Đinh Mùi)
  ...expandRange('2027-02-05', '2027-02-11', 'Tết Nguyên Đán Đinh Mùi', '旧正月（テト休暇）', 'Lunar New Year (Tet)', 'Tết ÂL', '旧正月', 'Tet', '2027-02-10'),
  { iso: '2027-04-16', vi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)', ja: 'フン王記念日（旧暦3/10）', en: 'Hung Kings Commemoration Day', svi: 'Giỗ Tổ', sja: 'フン王祝', sen: 'Hung Kings' },
  { iso: '2027-05-03', vi: 'Nghỉ bù Ngày Quốc tế Lao động (1/5)', ja: 'メーデー（振替休日）', en: 'Labor Day (Substitute)', svi: 'Nghỉ bù', sja: '振替休', sen: 'Sub Off', sub: true },
  { iso: '2027-09-03', vi: 'Nghỉ Quốc khánh (2/9)', ja: '建国記念日連休', en: 'National Day Holiday', svi: 'Lễ 2/9', sja: '建国祝', sen: 'Nat. Day' },

  // 2028 (Mậu Thân)
  { iso: '2028-01-03', vi: 'Nghỉ bù Tết Dương lịch', ja: '新暦正月（振替休日）', en: "New Year's Day (Substitute)", svi: 'Nghỉ bù', sja: '振替休', sen: 'Sub Off', sub: true },
  ...expandRange('2028-01-25', '2028-01-31', 'Tết Nguyên Đán Mậu Thân', '旧正月（テト休暇）', 'Lunar New Year (Tet)', 'Tết ÂL', '旧正月', 'Tet', '2028-01-31'),
  { iso: '2028-04-04', vi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)', ja: 'フン王記念日（旧暦3/10）', en: 'Hung Kings Commemoration Day', svi: 'Giỗ Tổ', sja: 'フン王祝', sen: 'Hung Kings' },
  { iso: '2028-05-02', vi: 'Nghỉ bù Ngày Chiến thắng (30/4)', ja: '南部解放記念日（振替休日）', en: 'Reunification Day (Substitute)', svi: 'Nghỉ bù', sja: '振替休', sen: 'Sub Off', sub: true },
  { iso: '2028-09-03', vi: 'Nghỉ Quốc khánh (2/9)', ja: '建国記念日連休', en: 'National Day Holiday', svi: 'Lễ 2/9', sja: '建国祝', sen: 'Nat. Day' },
  { iso: '2028-09-04', vi: 'Nghỉ bù Quốc khánh (2/9)', ja: '建国記念日（振替休日）', en: 'National Day (Substitute)', svi: 'Nghỉ bù', sja: '振替休', sen: 'Sub Off', sub: true },
  { iso: '2028-09-05', vi: 'Nghỉ bù Quốc khánh (2/9)', ja: '建国記念日（振替休日）', en: 'National Day (Substitute)', svi: 'Nghỉ bù', sja: '振替休', sen: 'Sub Off', sub: true },

  // 2029 (Kỷ Dậu)
  ...expandRange('2029-02-12', '2029-02-16', 'Tết Nguyên Đán Kỷ Dậu', '旧正月（テト休暇）', 'Lunar New Year (Tet)', 'Tết ÂL', '旧正月', 'Tet'),
  { iso: '2029-04-23', vi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)', ja: 'フン王記念日（旧暦3/10）', en: 'Hung Kings Commemoration Day', svi: 'Giỗ Tổ', sja: 'フン王祝', sen: 'Hung Kings' },
  { iso: '2029-09-03', vi: 'Nghỉ Quốc khánh (2/9)', ja: '建国記念日連休', en: 'National Day Holiday', svi: 'Lễ 2/9', sja: '建国祝', sen: 'Nat. Day' },
  { iso: '2029-09-04', vi: 'Nghỉ bù Quốc khánh (2/9)', ja: '建国記念日（振替休日）', en: 'National Day (Substitute)', svi: 'Nghỉ bù', sja: '振替休', sen: 'Sub Off', sub: true },

  // 2030 (Canh Tuất)
  ...expandRange('2030-02-01', '2030-02-07', 'Tết Nguyên Đán Canh Tuất', '旧正月（テト休暇）', 'Lunar New Year (Tet)', 'Tết ÂL', '旧正月', 'Tet', '2030-02-06'),
  { iso: '2030-04-12', vi: 'Giỗ Tổ Hùng Vương (10/3 ÂL)', ja: 'フン王記念日（旧暦3/10）', en: 'Hung Kings Commemoration Day', svi: 'Giỗ Tổ', sja: 'フン王祝', sen: 'Hung Kings' },
  { iso: '2030-09-03', vi: 'Nghỉ Quốc khánh (2/9)', ja: '建国記念日連休', en: 'National Day Holiday', svi: 'Lễ 2/9', sja: '建国祝', sen: 'Nat. Day' }
]

const SPECIAL_MAP = new Map<string, VnHolidayInfo>()
for (const s of LUNAR_AND_SPECIAL_SEEDS) {
  SPECIAL_MAP.set(s.iso, {
    iso: s.iso,
    name_vi: s.vi,
    name_ja: s.ja,
    name_en: s.en,
    short_vi: s.svi,
    short_ja: s.sja,
    short_en: s.sen,
    isSubstitute: s.sub
  })
}

export function getVnHoliday(iso: string): VnHolidayInfo | null {
  const clean = (iso || '').trim()
  if (!/^\d{4}-\d{2}-\d{2}$/.test(clean)) return null
  const mmdd = clean.slice(5)
  if (mmdd === '01-01') {
    return {
      iso: clean,
      name_vi: 'Tết Dương lịch (1/1)',
      name_ja: '新暦正月・元日 (1/1)',
      name_en: "New Year's Day (Jan 1)",
      short_vi: 'Tết DL',
      short_ja: '元日',
      short_en: 'New Year'
    }
  }
  if (mmdd === '04-30') {
    return {
      iso: clean,
      name_vi: 'Ngày Giải phóng miền Nam (30/4)',
      name_ja: '南部解放記念日 (4/30)',
      name_en: 'Reunification Day (Apr 30)',
      short_vi: 'Lễ 30/4',
      short_ja: '4/30祝',
      short_en: 'Apr 30'
    }
  }
  if (mmdd === '05-01') {
    return {
      iso: clean,
      name_vi: 'Ngày Quốc tế Lao động (1/5)',
      name_ja: 'メーデー・労働者の日 (5/1)',
      name_en: 'International Labor Day (May 1)',
      short_vi: 'Lễ 1/5',
      short_ja: '5/1祝',
      short_en: 'May 1'
    }
  }
  if (mmdd === '09-02') {
    return {
      iso: clean,
      name_vi: 'Ngày Quốc khánh Việt Nam (2/9)',
      name_ja: 'ベトナム建国記念日 (9/2)',
      name_en: 'Vietnam National Day (Sep 2)',
      short_vi: 'Lễ 2/9',
      short_ja: '建国祝',
      short_en: 'Sep 2'
    }
  }
  return SPECIAL_MAP.get(clean) || null
}

export function getWeekdayIndexUtc(iso: string): number {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec((iso || '').trim())
  if (!m) return -1
  const dt = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])))
  return dt.getUTCDay()
}

export function isSundayIso(iso: string): boolean {
  return getWeekdayIndexUtc(iso) === 0
}

export function isSaturdayIso(iso: string): boolean {
  return getWeekdayIndexUtc(iso) === 6
}

export function getWeekdayShortByIso(iso: string, lang: NoriLang): string {
  const dow = getWeekdayIndexUtc(iso)
  if (dow < 0) return ''
  const vi = ['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'] as const
  const ja = ['日', '月', '火', '水', '木', '金', '土'] as const
  const en = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'] as const
  if (lang === 'ja') return ja[dow] || ''
  if (lang === 'en') return en[dow] || ''
  return vi[dow] || ''
}

export function holidayNameByLang(h: VnHolidayInfo | null, lang: NoriLang): string {
  if (!h) return ''
  if (lang === 'ja') return h.name_ja
  if (lang === 'en') return h.name_en
  return h.name_vi
}

export function holidayShortByLang(h: VnHolidayInfo | null, lang: NoriLang): string {
  if (!h) return ''
  if (lang === 'ja') return h.short_ja
  if (lang === 'en') return h.short_en
  return h.short_vi
}

export function getDayOffVisualMeta(iso: string, lang: NoriLang): DayOffVisualMeta {
  const dow = getWeekdayIndexUtc(iso)
  const isSunday = dow === 0
  const isSaturday = dow === 6
  const holiday = getVnHoliday(iso)
  const isHoliday = Boolean(holiday)
  return {
    iso,
    weekdayIndex: dow,
    isSunday,
    isSaturday,
    isHoliday,
    isDayOff: isHoliday || isSunday,
    weekdayShort: getWeekdayShortByIso(iso, lang),
    holiday,
    holidayFullName: holidayNameByLang(holiday, lang),
    holidayShortLabel: holidayShortByLang(holiday, lang)
  }
}

export function getVnHolidaysInMonth(year: number, month: number): VnHolidayInfo[] {
  const ym = `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}`
  const daysInMonth = new Date(Date.UTC(year, month, 0)).getUTCDate()
  const list: VnHolidayInfo[] = []
  for (let d = 1; d <= daysInMonth; d++) {
    const iso = `${ym}-${String(d).padStart(2, '0')}`
    const h = getVnHoliday(iso)
    if (h) list.push(h)
  }
  return list
}

export function buildDayColumnTooltip(iso: string, lang: NoriLang): string {
  const meta = getDayOffVisualMeta(iso, lang)
  const parts: string[] = [iso]
  if (meta.weekdayShort) parts.push(`(${meta.weekdayShort})`)
  if (meta.isHoliday) {
    parts.push(`· 🇻🇳 ${meta.holidayFullName}`)
  } else if (meta.isSunday) {
    parts.push(lang === 'ja' ? '· 日曜日（休日）' : lang === 'en' ? '· Sunday (Day off)' : '· Chủ nhật (Ngày nghỉ)')
  }
  return parts.join(' ')
}
