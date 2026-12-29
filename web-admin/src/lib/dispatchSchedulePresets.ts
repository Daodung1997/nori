import { getVnHoliday } from '~/lib/vnHolidays'

export const ALL_WEEKDAY_KEYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'] as const

export function weekdayKeyFromIso(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec((iso || '').trim())
  if (!m) return 'mon'
  const dow = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]))).getUTCDay()
  const map = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'] as const
  return map[dow] || 'mon'
}

export function endOfMonthIso(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec((iso || '').trim())
  if (!m) return iso
  const y = Number(m[1])
  const mon = Number(m[2])
  const lastDay = new Date(Date.UTC(y, mon, 0)).getUTCDate()
  return `${String(y).padStart(4, '0')}-${String(mon).padStart(2, '0')}-${String(lastDay).padStart(2, '0')}`
}

export function endOfWeekIso(iso: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec((iso || '').trim())
  if (!m) return iso
  const dt = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])))
  const dow = dt.getUTCDay()
  const addDays = dow === 0 ? 0 : 7 - dow
  const sun = new Date(dt.getTime() + addDays * 86400000)
  return `${sun.getUTCFullYear()}-${String(sun.getUTCMonth() + 1).padStart(2, '0')}-${String(sun.getUTCDate()).padStart(2, '0')}`
}

export function computeMatchedDispatchDates(params: {
  startDate: string
  endDate: string
  weekdays: string[]
  skipVnHolidays: boolean
  isEdit: boolean
}): string[] {
  const sd = (params.startDate || '').trim()
  const ed = (params.endDate || sd).trim()
  if (!/^\d{4}-\d{2}-\d{2}$/.test(sd) || !/^\d{4}-\d{2}-\d{2}$/.test(ed) || ed < sd) return []
  if (params.isEdit) return [sd]
  const startMs = new Date(`${sd}T00:00:00Z`).getTime()
  const endMs = new Date(`${ed}T00:00:00Z`).getTime()
  if (!Number.isFinite(startMs) || !Number.isFinite(endMs)) return []
  const allowedWds = new Set(params.weekdays)
  const out: string[] = []
  for (let t = startMs; t <= endMs && out.length < 120; t += 86400000) {
    const dt = new Date(t)
    const iso = `${dt.getUTCFullYear()}-${String(dt.getUTCMonth() + 1).padStart(2, '0')}-${String(dt.getUTCDate()).padStart(2, '0')}`
    if (!allowedWds.has(weekdayKeyFromIso(iso))) continue
    if (params.skipVnHolidays && getVnHoliday(iso)) continue
    out.push(iso)
  }
  return out
}
