import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useNori } from '~/composables/useNori'
import { getRefreshToken, setAuthSession } from '~/lib/noriApi'

describe('useNori composable: i18n, business rules, formatters, and auth API workflows', () => {
  beforeEach(() => {
    window.localStorage.clear()
    setAuthSession(null, null)
    const nori = useNori()
    nori.setLang('vi', true)
    nori.toasts.value = []
  })

  afterEach(() => {
    vi.restoreAllMocks()
  })

  it('switches UI language (vi/ja/en) and translates bi(), tri(), and dynamic MSG-COM-E02 placeholders', () => {
    const nori = useNori()
    expect(nori.bi('Xin chào', 'こんにちは', 'Hello')).toBe('Xin chào')
    expect(nori.msgText('MSG-COM-E02', ['Biển số xe', '車両番号', 'Plate No'])).toContain('Biển số xe')

    nori.setLang('ja', true)
    expect(nori.bi('Xin chào', 'こんにちは', 'Hello')).toBe('こんにちは')
    expect(nori.msgText('MSG-COM-E02', ['Biển số xe', '車両番号', 'Plate No'])).toContain('車両番号')

    nori.setLang('en', true)
    expect(nori.bi('Xin chào', 'こんにちは', 'Hello')).toBe('Hello')
    expect(nori.bi('Đăng xuất', 'ログアウト')).toBe('Sign Out')
    expect(nori.msgText('MSG-COM-E02', ['Biển số xe', '車両番号', 'Plate No'])).toContain('Plate No')

    const branchObj = {
      name_vi: 'Chi nhánh Hà Nội',
      name_ja: 'ハノイ拠点',
      name_en: 'Hanoi Branch'
    }
    expect(nori.tri(branchObj, 'name')).toBe('Hanoi Branch')
  })

  it('formats VND currency, short dates, contract month addition, and weekday labels', () => {
    const nori = useNori()
    expect(nori.vnd(1250000)).toMatch(/1[.,]250[.,]000 ₫/)
    expect(nori.shortDate('2026-12-07')).toBe('12/07')
    expect(nori.addMonthsIso('2026-01-15', 6)).toBe('2026-07-15')
    expect(nori.weekdaysLabel('mon_fri')).toBe('T2 · T3 · T4 · T5 · T6')
    expect(nori.weekdaysLabel('mon,wed,fri')).toBe('T2 · T4 · T6')
    expect(nori.weekdaysLabel([])).toBe('—')
  })

  it('enforces BR-FLEET-01 license matrix (B2 < C < D < D2 < E) and domain labels', () => {
    const nori = useNori()
    expect(nori.canDrive('B2', 'B2')).toBe(true)
    expect(nori.canDrive('B2', 'D')).toBe(false)
    expect(nori.canDrive('B2', 'E')).toBe(false)
    expect(nori.canDrive('D', 'B2')).toBe(true)
    expect(nori.canDrive('D', 'E')).toBe(false)
    expect(nori.canDrive('E', 'E')).toBe(true)
    expect(nori.canDrive('E', 'B2')).toBe(true)

    expect(nori.roleLabel('R01')).toBe('Quản trị viên')
    expect(nori.roleLabel('R02')).toBe('Tài xế')
    expect(nori.roleLabel('R03')).toBe('Quản lý doanh nghiệp')
    expect(nori.roleLabel('R04')).toBe('Nhân viên doanh nghiệp')
    expect(nori.roleLabel('R05')).toBe('Khách hàng cá nhân')
    expect(nori.leaveTypeLabel('sick')).toBe('Nghỉ ốm')
    expect(nori.leaveSessionLabel('am')).toBe('Sáng')
    expect(nori.maintTypeLabel('REGISTRY')).toBe('Đi đăng kiểm')
    expect(nori.branchName('HP')).toContain('Hải Phòng')
  })

  it('validates phone normalization, email normalization, and 4-rule password policy', () => {
    const nori = useNori()
    expect(nori.normPhone('091-234 (5678)')).toBe('0912345678')
    expect(nori.normEmail('  Admin@Nori-Car.VN ')).toBe('admin@nori-car.vn')

    expect(nori.isValidPassword('Nori@2026')).toBe(true)
    expect(nori.isValidPassword('Nori2026')).toBe(true)
    expect(nori.isValidPassword('Short1')).toBe(false)
    expect(nori.isValidPassword('OnlyLettersHere')).toBe(false)
    expect(nori.isValidPassword('1234567890')).toBe(false)
    expect(nori.isValidPassword('Has Space 123')).toBe(false)
  })

  it('executes loginWebApi, requestOtpApi, resetPasswordApi, updateSettingsApi, and logoutWeb', async () => {
    const nori = useNori()

    // 1. Login Web Admin
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(
        JSON.stringify({
          ok: true,
          data: {
            token: 'admin-jwt-001',
            refresh_token: 'rt_admin_001',
            expires_in: 3600,
            account: {
              id: 'ACC-01',
              role: 'R01',
              login_id: 'ADMIN-01',
              phone: '0900000001',
              email: 'admin@nori-car.vn',
              full_name: 'Admin NORI',
              ui_lang: 'ja',
              status: 'ACTIVE'
            }
          }
        }),
        { status: 200 }
      )
    )
    const loginRes = await nori.loginWebApi('ADMIN-01', 'Nori@2026')
    expect(loginRes.ok).toBe(true)
    expect(nori.authAccount.value?.login_id).toBe('ADMIN-01')
    expect(getRefreshToken()).toBe('rt_admin_001')
    expect(nori.lang.value).toBe('ja')

    // 2. Request OTP
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(
        JSON.stringify({
          ok: true,
          code: 'MSG-AUTH-S03',
          data: { dev_otp_preview: '682419' }
        }),
        { status: 200 }
      )
    )
    const otpRes = await nori.requestOtpApi('admin@nori-car.vn', 'RESET_PW')
    expect(otpRes.ok).toBe(true)
    expect(otpRes.otpPreview).toBe('682419')

    // 3. Reset Password with OTP
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(JSON.stringify({ ok: true, code: 'MSG-AUTH-S04', data: {} }), { status: 200 })
    )
    const resetRes = await nori.resetPasswordApi({
      email: 'admin@nori-car.vn',
      otpCode: '682419',
      newPassword: 'NewPassword2026',
      confirmPassword: 'NewPassword2026'
    })
    expect(resetRes.ok).toBe(true)

    // 4. Update Settings
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(JSON.stringify({ ok: true, code: 'MSG-COM-S01', data: {} }), { status: 200 })
    )
    const setRes = await nori.updateSettingsApi({ email: 'new-admin@nori-car.vn', ui_lang: 'vi' })
    expect(setRes.ok).toBe(true)
    expect(nori.authAccount.value?.email).toBe('new-admin@nori-car.vn')

    // 5. Logout
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(JSON.stringify({ ok: true, code: 'MSG-COM-S01', data: { logged_out: true } }), { status: 200 })
    )
    nori.logoutWeb()
    expect(nori.authAccount.value).toBeNull()
    expect(getRefreshToken()).toBeNull()
  })
})
