import { describe, expect, it } from 'vitest'
import { buildCalendarCells } from '~/lib/dateTimeFormat'
import {
  buildDayColumnTooltip,
  getDayOffVisualMeta,
  getVnHoliday,
  getVnHolidaysInMonth,
  isSundayIso
} from '~/lib/vnHolidays'

describe('Vietnam Public Holidays & Sunday Calendar Metadata', () => {
  it('identifies fixed solar holidays across years', () => {
    expect(getVnHoliday('2027-01-01')?.short_vi).toBe('Tết DL')
    expect(getVnHoliday('2027-04-30')?.short_vi).toBe('Lễ 30/4')
    expect(getVnHoliday('2027-05-01')?.short_vi).toBe('Lễ 1/5')
    expect(getVnHoliday('2027-09-02')?.short_vi).toBe('Lễ 2/9')
  })

  it('identifies official Lunar holidays and weekend substitute holidays (2026-2027)', () => {
    // 2026 Tet Binh Ngo & Gio To Hung Vuong + Substitute
    expect(getVnHoliday('2026-02-17')?.name_vi).toContain('Tết Nguyên Đán')
    expect(getVnHoliday('2026-04-26')?.short_vi).toBe('Giỗ Tổ')
    expect(getVnHoliday('2026-04-27')?.isSubstitute).toBe(true)

    // 2027 Tet Dinh Mui, Gio To Hung Vuong, and May 1 Substitute
    expect(getVnHoliday('2027-02-06')?.name_vi).toContain('Tết Nguyên Đán')
    expect(getVnHoliday('2027-02-10')?.isSubstitute).toBe(true)
    expect(getVnHoliday('2027-04-16')?.short_vi).toBe('Giỗ Tổ')
    expect(getVnHoliday('2027-05-03')?.isSubstitute).toBe(true)

    const feb2027Holidays = getVnHolidaysInMonth(2027, 2)
    expect(feb2027Holidays.map(h => h.iso)).toEqual([
      '2027-02-05',
      '2027-02-06',
      '2027-02-07',
      '2027-02-08',
      '2027-02-09',
      '2027-02-10',
      '2027-02-11'
    ])
  })

  it('identifies Sundays and builds localized day-off visual metadata', () => {
    expect(isSundayIso('2027-01-03')).toBe(true)
    expect(isSundayIso('2027-01-04')).toBe(false)

    const nydMeta = getDayOffVisualMeta('2027-01-01', 'vi')
    expect(nydMeta.isHoliday).toBe(true)
    expect(nydMeta.isDayOff).toBe(true)
    expect(nydMeta.weekdayShort).toBe('T6')
    expect(buildDayColumnTooltip('2027-01-01', 'vi')).toContain('🇻🇳')

    const sunMeta = getDayOffVisualMeta('2027-01-03', 'ja')
    expect(sunMeta.isSunday).toBe(true)
    expect(sunMeta.isHoliday).toBe(false)
    expect(sunMeta.weekdayShort).toBe('日')
  })

  it('enriches buildCalendarCells with holiday and Sunday flags', () => {
    const jan2027 = buildCalendarCells(2027, 1)
    const jan1 = jan2027.find(c => c.iso === '2027-01-01')
    const jan3 = jan2027.find(c => c.iso === '2027-01-03')
    const jan4 = jan2027.find(c => c.iso === '2027-01-04')

    expect(jan1?.isHoliday).toBe(true)
    expect(jan1?.inMonth).toBe(true)
    expect(jan3?.isSunday).toBe(true)
    expect(jan3?.isHoliday).toBe(false)
    expect(jan4?.isHoliday).toBe(false)
    expect(jan4?.isSunday).toBe(false)
  })
})
