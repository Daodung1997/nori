import { describe, expect, it, vi, afterEach } from 'vitest'
import { mount } from '@vue/test-utils'
import NoriAdminStartupSplash from '~/components/nori/NoriAdminStartupSplash.vue'
import {
  currentVietnamDayIso,
  getAuthToken,
  setAuthSession,
  verifyInitialAdminSessionRemote
} from '~/lib/noriApi'

describe('Web Admin Welcome & Session-Verification Startup Splash', () => {
  afterEach(() => {
    setAuthSession(null, null, null)
    vi.restoreAllMocks()
  })

  it('renders NoriAdminStartupSplash across checking, verifying, and routing stages', async () => {
    const wrapper = mount(NoriAdminStartupSplash, {
      props: { stage: 'checking' }
    })
    expect(wrapper.find('[data-testid="scr_admin_startup_splash"]').exists()).toBe(true)
    expect(wrapper.text()).toContain('NORI Control')
    expect(wrapper.find('[data-testid="lbl_admin_splash_status"]').text().length).toBeGreaterThan(5)

    await wrapper.setProps({ stage: 'verifying' })
    expect(wrapper.find('[data-testid="lbl_admin_splash_status"]').text()).toContain('R01')

    await wrapper.setProps({ stage: 'routing' })
    expect(wrapper.find('[data-testid="lbl_admin_splash_status"]').text().length).toBeGreaterThan(5)
    wrapper.unmount()
  })

  it('verifies active R01 token via /auth/me and clears expired 401 token cleanly without page flash', async () => {
    const stages: string[] = []
    // 1) No stored token -> unauthenticated immediately
    setAuthSession(null, null, null)
    const emptyRes = await verifyInitialAdminSessionRemote({
      minSplashMs: 0,
      onStage: s => stages.push(s)
    })
    expect(emptyRes.authenticated).toBe(false)
    expect(stages).toContain('checking')

    // 2) Valid R01 token -> verifies /auth/me and returns authenticated account
    const fakeHeader = btoa(JSON.stringify({ alg: 'HS256', typ: 'JWT' }))
    const futurePayload = btoa(JSON.stringify({ sub: 'U-ADM-1', exp: Math.floor(Date.now() / 1000) + 3600 }))
    const validJwt = `${fakeHeader}.${futurePayload}.sig`
    setAuthSession(
      validJwt,
      {
        id: 'U-ADM-1',
        role: 'R01',
        login_id: 'ADMIN-01',
        phone: '0901000001',
        email: 'admin@nori-car.vn',
        full_name: 'Admin NORI',
        ui_lang: 'vi'
      },
      'rt_valid_01',
      currentVietnamDayIso()
    )

    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = String(input)
      if (url.endsWith('/auth/me')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              account: {
                id: 'U-ADM-1',
                role: 'R01',
                login_id: 'ADMIN-01',
                phone: '0901000001',
                email: 'admin@nori-car.vn',
                full_name: 'Admin NORI',
                ui_lang: 'vi'
              }
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      return new Response(JSON.stringify({ ok: false }), { status: 404 })
    })

    const okStages: string[] = []
    const okRes = await verifyInitialAdminSessionRemote({
      minSplashMs: 0,
      onStage: s => okStages.push(s)
    })
    expect(okRes.authenticated).toBe(true)
    expect(okRes.account?.login_id).toBe('ADMIN-01')
    expect(okStages).toEqual(['checking', 'verifying', 'routing'])

    // 3) Revoked / expired 401 token (& failed refresh) -> clears local session without window.location reload
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(
      new Response(JSON.stringify({ ok: false, code: 'MSG-AUTH-E99' }), {
        status: 401,
        headers: { 'Content-Type': 'application/json' }
      })
    )
    const expRes = await verifyInitialAdminSessionRemote({ minSplashMs: 0 })
    expect(expRes.authenticated).toBe(false)
    expect(getAuthToken()).toBeNull()
  })
})
