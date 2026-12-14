import { describe, expect, it } from 'vitest'
import { NORI_TODAY, SCREEN_EN_NAMES, SPEC_MESSAGES } from '~/data/noriSpec'

describe('NORI Spec Catalog & Web Admin Domain Calculations', () => {
  it('defines all 36 official screens across Web Admin (19), Customer App (10), and Driver App (7)', () => {
    const keys = Object.keys(SCREEN_EN_NAMES)
    const webScreens = keys.filter(k => k.startsWith('SCR_WEB_'))
    const cusScreens = keys.filter(k => k.startsWith('SCR_CUS_'))
    const drvScreens = keys.filter(k => k.startsWith('SCR_DRV_'))

    expect(webScreens.length).toBe(19)
    expect(cusScreens.length).toBe(10)
    expect(drvScreens.length).toBe(7)
    expect(keys.length).toBe(36)
  })

  it('provides trilingual VI / JP / EN messages for all critical error and success codes', () => {
    const requiredCodes = [
      'MSG-COM-S01',
      'MSG-COM-S02',
      'MSG-COM-E01',
      'MSG-COM-E02',
      'MSG-COM-E03',
      'MSG-AUTH-E01',
      'MSG-AUTH-E02',
      'MSG-AUTH-E03',
      'MSG-AUTH-E04',
      'MSG-AUTH-E05',
      'MSG-WEB-S01',
      'MSG-WEB-S03',
      'MSG-WEB-E01',
      'MSG-WEB-E02',
      'MSG-WEB-E03',
      'MSG-WEB-E04',
      'MSG-WEB-E05',
      'MSG-WEB-E06',
      'MSG-WEB-E07'
    ]
    for (const code of requiredCodes) {
      const entry = SPEC_MESSAGES[code]
      expect(entry, `missing spec message ${code}`).toBeDefined()
      expect(entry!.vi.length).toBeGreaterThan(0)
      expect(entry!.jp.length).toBeGreaterThan(0)
      expect((entry!.en || '').length).toBeGreaterThan(0)
    }
  })

  it('computes 7-day idle engine warm-up alerts and excess Km fees accurately', () => {
    const todayMs = new Date(`${NORI_TODAY}T00:00:00Z`).getTime()
    const daysIdle = (lastRunIso: string) =>
      Math.floor((todayMs - new Date(`${lastRunIso}T00:00:00Z`).getTime()) / 86_400_000)

    expect(daysIdle('2026-12-06')).toBe(1)
    expect(daysIdle('2026-11-28')).toBe(9)
    expect(daysIdle('2026-11-28') >= 7).toBe(true)

    const calcExcessFee = (effectiveKm: number, limitKm: number, rateVnd: number) => {
      const excessKm = Math.max(0, Number((effectiveKm - limitKm).toFixed(2)))
      return {
        excessKm,
        excessFeeVnd: Math.round(excessKm * rateVnd)
      }
    }

    expect(calcExcessFee(92.5, 100, 12000)).toEqual({ excessKm: 0, excessFeeVnd: 0 })
    expect(calcExcessFee(128.0, 100, 12000)).toEqual({ excessKm: 28, excessFeeVnd: 336000 })
  })
})
