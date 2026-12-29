import type { NoriLang } from '~/types/nori'
import { getVnHoliday, type VnHolidayInfo } from '~/lib/vnHolidays'

export interface ParsedIsoDate {
  year: number
  month: number
  day: number
}

export interface CalendarDayCell {
  iso: string
  day: number
  inMonth: boolean
  isSaturday: boolean
  isSunday: boolean
  isHoliday: boolean
  holiday: VnHolidayInfo | null
}

const EN_MONTHS_SHORT = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
] as const

const EN_MONTHS_FULL = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'
] as const

export function pad2(n: number): string {
  return String(n).padStart(2, '0')
}

export function parseIsoDate(iso: string): ParsedIsoDate | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec((iso || '').trim())
  if (!m) return null
  const year = Number(m[1])
  const month = Number(m[2])
  const day = Number(m[3])
  if (month < 1 || month > 12 || day < 1 || day > 31) return null
  const dt = new Date(Date.UTC(year, month - 1, day))
  if (
    dt.getUTCFullYear() !== year ||
    dt.getUTCMonth() !== month - 1 ||
    dt.getUTCDate() !== day
  ) {
    return null
  }
  return { year, month, day }
}

export function parseIsoYearMonth(ym: string): { year: number; month: number } | null {
  const m = /^(\d{4})-(\d{2})$/.exec((ym || '').trim())
  if (!m) return null
  const year = Number(m[1])
  const month = Number(m[2])
  if (month < 1 || month > 12) return null
  return { year, month }
}

export function toIsoDate(year: number, month: number, day: number): string {
  return `${String(year).padStart(4, '0')}-${pad2(month)}-${pad2(day)}`
}

export function formatDateByLang(iso: string, lang: NoriLang): string {
  const p = parseIsoDate(iso)
  if (!p) return ''
  if (lang === 'vi') {
    return `${pad2(p.day)}/${pad2(p.month)}/${p.year}`
  }
  if (lang === 'ja') {
    return `${p.year}年${pad2(p.month)}月${pad2(p.day)}日`
  }
  return `${EN_MONTHS_SHORT[p.month - 1]} ${pad2(p.day)}, ${p.year}`
}

export function formatCalendarHeaderByLang(year: number, month: number, lang: NoriLang): string {
  const safeMonth = Math.min(12, Math.max(1, month))
  if (lang === 'vi') {
    return `Tháng ${safeMonth} / ${year}`
  }
  if (lang === 'ja') {
    return `${year}年 ${safeMonth}月`
  }
  return `${EN_MONTHS_FULL[safeMonth - 1]} ${year}`
}

export function formatMonthByLang(ym: string, lang: NoriLang): string {
  const p = parseIsoYearMonth(ym)
  if (!p) return ''
  if (lang === 'vi') {
    return `Tháng ${pad2(p.month)}/${p.year}`
  }
  if (lang === 'ja') {
    return `${p.year}年${pad2(p.month)}月`
  }
  return `${EN_MONTHS_SHORT[p.month - 1]} ${p.year}`
}

export function getWeekdayHeaders(lang: NoriLang): string[] {
  if (lang === 'vi') return ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']
  if (lang === 'ja') return ['月', '火', '水', '木', '金', '土', '日']
  return ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
}

export function getMonthShortLabels(lang: NoriLang): string[] {
  if (lang === 'vi') {
    return Array.from({ length: 12 }, (_, i) => `Thg ${i + 1}`)
  }
  if (lang === 'ja') {
    return Array.from({ length: 12 }, (_, i) => `${i + 1}月`)
  }
  return [...EN_MONTHS_SHORT]
}

export function buildCalendarCells(year: number, month: number): CalendarDayCell[] {
  const firstUtc = new Date(Date.UTC(year, month - 1, 1))
  // Convert JS Sunday=0..Saturday=6 into Monday=0..Sunday=6
  const startOffset = (firstUtc.getUTCDay() + 6) % 7
  const gridStart = new Date(Date.UTC(year, month - 1, 1 - startOffset))

  const cells: CalendarDayCell[] = []
  for (let i = 0; i < 42; i++) {
    const cur = new Date(gridStart.getTime() + i * 86400000)
    const cy = cur.getUTCFullYear()
    const cm = cur.getUTCMonth() + 1
    const cd = cur.getUTCDate()
    const dow = cur.getUTCDay()
    const iso = toIsoDate(cy, cm, cd)
    const holiday = getVnHoliday(iso)
    cells.push({
      iso,
      day: cd,
      inMonth: cy === year && cm === month,
      isSaturday: dow === 6,
      isSunday: dow === 0,
      isHoliday: Boolean(holiday),
      holiday
    })
  }
  return cells
}

export function normalizeTime24h(raw: string): string | null {
  const clean = (raw || '').trim()
  if (!clean) return null
  const colonMatch = /^(\d{1,2}):(\d{2})(?::\d{2})?$/.exec(clean)
  if (colonMatch) {
    const hh = Number(colonMatch[1])
    const mm = Number(colonMatch[2])
    if (hh >= 0 && hh <= 23 && mm >= 0 && mm <= 59) {
      return `${pad2(hh)}:${pad2(mm)}`
    }
    return null
  }
  const compactMatch = /^(\d{2})(\d{2})$/.exec(clean)
  if (compactMatch) {
    const hh = Number(compactMatch[1])
    const mm = Number(compactMatch[2])
    if (hh >= 0 && hh <= 23 && mm >= 0 && mm <= 59) {
      return `${pad2(hh)}:${pad2(mm)}`
    }
  }
  return null
}
