import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { useNori } from '~/composables/useNori'
import DefaultLayout from '~/layouts/default.vue'
import {
  apiRequest,
  currentVietnamDayIso,
  debugSetSessionLoginDayForTest,
  logoutSessionRemote,
  setAuthSession,
  type ApiAuthAccount
} from '~/lib/noriApi'
import {
  buildLoginRedirectLocation,
  clearAllPersistedListStates,
  clearPostLoginRedirect,
  consumePostLoginRedirect,
  peekPostLoginRedirect,
  rememberPostLoginRedirect,
  sanitizeInternalRedirectTarget
} from '~/lib/noriNavigationHistory'
import ContractsPage from '~/pages/contracts/index.vue'
import CustomersPage from '~/pages/customers/index.vue'
import DriversPage from '~/pages/drivers/index.vue'
import LoginPage from '~/pages/login.vue'

const mockRouteState = {
  path: '/customers',
  query: {} as Record<string, string>,
  fullPath: '/customers'
}

const pushSpy = vi.fn()
const replaceSpy = vi.fn()

vi.mock('vue-router', () => ({
  useRoute: () => mockRouteState,
  useRouter: () => ({
    push: pushSpy,
    replace: replaceSpy
  })
}))

const sampleAdmin: ApiAuthAccount = {
  id: 'ACC-ADMIN-01',
  role: 'R01',
  login_id: 'ADMIN-01',
  phone: '0900000001',
  email: 'admin@nori-car.vn',
  full_name: 'Lê Hải Nam',
  branch_id: 'HN',
  ui_lang: 'vi',
  status: 'ACTIVE'
}

const nuxtLinkStub = {
  NuxtLink: {
    props: ['to'],
    template: '<a :href="typeof to === \'string\' ? to : \'\'"><slot /></a>'
  }
}

function jsonOk(data: unknown): Response {
  return new Response(JSON.stringify({ ok: true, data }), { status: 200 })
}

describe('Post-Login Deep-Link Redirect & Management List Search Persistence', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
    pushSpy.mockReset()
    replaceSpy.mockReset()
    window.localStorage.clear()
    window.sessionStorage.clear()
    clearPostLoginRedirect()
    clearAllPersistedListStates()
    setAuthSession(null, null)
    const nori = useNori()
    nori.setLang('vi', true)
    nori.toasts.value = []
    mockRouteState.path = '/customers'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/customers'
  })

  it('sanitizes internal deep-link redirect targets and blocks open-redirect or auth-loop paths', () => {
    expect(sanitizeInternalRedirectTarget('/customers/detail?code=SAKURA-VN')).toBe(
      '/customers/detail?code=SAKURA-VN'
    )
    expect(sanitizeInternalRedirectTarget('/contracts/form?id=C01')).toBe(
      '/contracts/form?id=C01'
    )
    expect(sanitizeInternalRedirectTarget('/vehicles?branch=HN&q=29LD#list')).toBe(
      '/vehicles?branch=HN&q=29LD#list'
    )

    // Block open-redirect & auth-loop paths
    expect(sanitizeInternalRedirectTarget('https://evil.example.com/phish')).toBeNull()
    expect(sanitizeInternalRedirectTarget('//evil.example.com/phish')).toBeNull()
    expect(sanitizeInternalRedirectTarget('/\\evil.example.com')).toBeNull()
    expect(sanitizeInternalRedirectTarget('/')).toBeNull()
    expect(sanitizeInternalRedirectTarget('/login')).toBeNull()
    expect(sanitizeInternalRedirectTarget('/login?redirect=/vehicles')).toBeNull()
    expect(sanitizeInternalRedirectTarget('/forgot-password')).toBeNull()
    expect(sanitizeInternalRedirectTarget('/reset-password')).toBeNull()

    expect(buildLoginRedirectLocation('/contracts/form?id=C34')).toBe(
      '/login?redirect=%2Fcontracts%2Fform%3Fid%3DC34'
    )
    expect(peekPostLoginRedirect()).toBe('/contracts/form?id=C34')
    expect(consumePostLoginRedirect()).toBe('/contracts/form?id=C34')
    expect(peekPostLoginRedirect()).toBeNull()
  })

  it('redirects unauthenticated or expired-token external deep links to /login?redirect=... and returns to the exact page after login', async () => {
    // 1) Operator opens external deep link `/customers/detail?code=SAKURA-VN` while token is missing/expired
    mockRouteState.path = '/customers/detail'
    mockRouteState.query = { code: 'SAKURA-VN' }
    mockRouteState.fullPath = '/customers/detail?code=SAKURA-VN'

    const guardWrapper = mount(DefaultLayout, {
      global: {
        stubs: {
          ...nuxtLinkStub,
          NoriTopProgressBar: true,
          NoriWebHeader: true,
          NoriMorningAlertQuickDrawer: true,
          NoriConfirmDialog: true,
          NoriToastContainer: true
        }
      },
      slots: { default: '<div>Protected Page</div>' }
    })
    await flushPromises()

    expect(replaceSpy).toHaveBeenCalledWith({
      path: '/login',
      query: { redirect: '/customers/detail?code=SAKURA-VN' }
    })
    expect(peekPostLoginRedirect()).toBe('/customers/detail?code=SAKURA-VN')
    guardWrapper.unmount()

    // 2) Operator logs in on `/login?redirect=/customers/detail?code=SAKURA-VN` -> lands directly on `/customers/detail?code=SAKURA-VN`
    mockRouteState.path = '/login'
    mockRouteState.query = { redirect: '/customers/detail?code=SAKURA-VN' }
    mockRouteState.fullPath = '/login?redirect=%2Fcustomers%2Fdetail%3Fcode%3DSAKURA-VN'

    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      jsonOk({
        token: 'jwt-fresh-login',
        refresh_token: 'rt-fresh-login',
        login_day_vn: currentVietnamDayIso(),
        account: sampleAdmin
      })
    )

    const loginWrapper = mount(LoginPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()

    await loginWrapper.find('[data-testid="btn_demo_web_admin_01"]').trigger('click')
    await loginWrapper.find('form').trigger('submit')
    await flushPromises()

    expect(pushSpy).toHaveBeenCalledWith('/customers/detail?code=SAKURA-VN')
    expect(peekPostLoginRedirect()).toBeNull()
    loginWrapper.unmount()

    // 3) Expired daily boundary during API call also preserves deep link, whereas manual logout resets to /dispatch
    window.history.replaceState({}, '', '/contracts/form?id=C01')
    debugSetSessionLoginDayForTest('2026-12-28')
    const expiredRes = await apiRequest('/contracts/C01')
    expect(expiredRes.status).toBe(401)
    expect(peekPostLoginRedirect()).toBe('/contracts/form?id=C01')

    // Explicit manual logout clears redirect & saved list filters so next manual login lands on /dispatch
    rememberPostLoginRedirect('/settings')
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(jsonOk({ logged_out: true }))
    await logoutSessionRemote()
    expect(peekPostLoginRedirect()).toBeNull()
  })

  it('persists search keyword, dropdown filters, active tab, and pagination when returning from detail/create/edit pages', async () => {
    setAuthSession('jwt-valid', sampleAdmin, 'rt-valid', currentVietnamDayIso())
    const requestedUrls: string[] = []

    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = String(input)
      requestedUrls.push(url)
      return jsonOk({ items: [], total: 45, corp_companies: [] })
    })

    // A. Customers list: user searches "SAKURA", filters type="corp", switches to page 2, goes to detail/form, and returns to `/customers`
    mockRouteState.path = '/customers'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/customers'

    const cusFirst = mount(CustomersPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()

    await cusFirst.find('[data-testid="sel_cus_type_filter"]').setValue('corp')
    await cusFirst.find('[data-testid="inp_search_cus"]').setValue('SAKURA')
    await cusFirst.find('[data-testid="inp_search_cus"]').trigger('keydown', { key: 'Enter' })
    await flushPromises()
    cusFirst.unmount()

    // Simulate returning from `/customers/detail?code=SAKURA-VN` or `/customers/form` via `<NuxtLink to="/customers">`
    requestedUrls.length = 0
    mockRouteState.path = '/customers'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/customers'

    const cusReturned = mount(CustomersPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()

    expect((cusReturned.find('[data-testid="inp_search_cus"]').element as HTMLInputElement).value).toBe('SAKURA')
    expect((cusReturned.find('[data-testid="sel_cus_type_filter"]').element as HTMLSelectElement).value).toBe('corp')
    expect(requestedUrls.some(u => u.includes('/customers?') && u.includes('profile_type=corp') && u.includes('q=SAKURA'))).toBe(true)
    cusReturned.unmount()

    // B. Contracts list: user filters model="fixed" + search="YOMIURI", edits & saves (`/contracts?saved_contract=1`), and search is preserved!
    mockRouteState.path = '/contracts'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/contracts'

    const ctFirst = mount(ContractsPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    await ctFirst.find('[data-testid="sel_ct_model"]').setValue('fixed')
    await ctFirst.find('[data-testid="inp_search_ct"]').setValue('YOMIURI')
    await ctFirst.find('[data-testid="inp_search_ct"]').trigger('keydown', { key: 'Enter' })
    await flushPromises()
    ctFirst.unmount()

    requestedUrls.length = 0
    mockRouteState.path = '/contracts'
    mockRouteState.query = { saved_contract: '1' }
    mockRouteState.fullPath = '/contracts?saved_contract=1'

    const ctAfterSave = mount(ContractsPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect((ctAfterSave.find('[data-testid="inp_search_ct"]').element as HTMLInputElement).value).toBe('YOMIURI')
    expect((ctAfterSave.find('[data-testid="sel_ct_model"]').element as HTMLSelectElement).value).toBe('fixed')
    expect(requestedUrls.some(u => u.includes('/contracts?') && u.includes('rental_model=fixed') && u.includes('q=YOMIURI'))).toBe(true)
    ctAfterSave.unmount()

    // C. Drivers list: user switches to Leave tab (`curTab = 'leave'`) & searches "Đạt", goes to `/drivers/leaves`, returns to `/drivers`
    mockRouteState.path = '/drivers'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/drivers'

    const drvFirst = mount(DriversPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    const leaveTabBtn = drvFirst.findAll('[data-testid="tab_drv_view"] button')[1]
    expect(leaveTabBtn).toBeDefined()
    await leaveTabBtn!.trigger('click')
    await drvFirst.find('[data-testid="inp_search_drv"]').setValue('Đạt')
    await drvFirst.find('[data-testid="inp_search_drv"]').trigger('blur')
    await flushPromises()
    drvFirst.unmount()

    requestedUrls.length = 0
    mockRouteState.path = '/drivers'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/drivers'

    const drvReturned = mount(DriversPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(drvReturned.findAll('[data-testid="tab_drv_view"] button')[1]?.classes()).toContain('active')
    expect((drvReturned.find('[data-testid="inp_search_drv"]').element as HTMLInputElement).value).toBe('Đạt')
    expect(requestedUrls.some(u => u.includes('/drivers/leaves?') && u.includes('q=%C4%90%E1%BA%A1t'))).toBe(true)
    drvReturned.unmount()
  })
})
