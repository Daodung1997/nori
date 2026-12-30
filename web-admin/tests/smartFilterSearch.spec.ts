import { flushPromises, mount } from '@vue/test-utils'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { useNori } from '~/composables/useNori'
import { currentVietnamDayIso, setAuthSession, type ApiAuthAccount } from '~/lib/noriApi'
import { clearAllPersistedListStates } from '~/lib/noriNavigationHistory'
import CustomersPage from '~/pages/customers/index.vue'

const mockRouteState = {
  path: '/customers',
  query: {} as Record<string, string>,
  fullPath: '/customers'
}

vi.mock('vue-router', () => ({
  useRoute: () => mockRouteState,
  useRouter: () => ({
    push: vi.fn(),
    replace: vi.fn()
  })
}))

const sampleAdmin: ApiAuthAccount = {
  id: 'ACC-ADMIN-01',
  role: 'R01',
  login_id: 'ADMIN-01',
  phone: '0900000001',
  email: 'admin@nori-car.vn',
  full_name: 'Admin NORI',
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

describe('useSmartFilterSearch — Optimal Filter Input Events & Zero Duplicate API Calls', () => {
  beforeEach(() => {
    vi.useFakeTimers()
    vi.restoreAllMocks()
    window.localStorage.clear()
    window.sessionStorage.clear()
    clearAllPersistedListStates()
    setAuthSession('jwt-test', sampleAdmin, 'rt-test', currentVietnamDayIso())
    const nori = useNori()
    nori.setLang('vi', true)
    mockRouteState.path = '/customers'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/customers'
  })

  afterEach(() => {
    vi.useRealTimers()
  })

  it('batches rapid multi-keystroke typing into 1 API call and suppresses intermediate Vietnamese/Japanese IME composition events', async () => {
    const customerCalls: string[] = []
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = String(input)
      if (url.includes('/customers')) customerCalls.push(url)
      return new Response(JSON.stringify({ ok: true, data: { items: [], total: 40 } }), { status: 200 })
    })

    const wrapper = mount(CustomersPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(customerCalls.length).toBe(1) // Initial mount load
    customerCalls.length = 0

    const searchInput = wrapper.find('[data-testid="inp_search_cus"]')

    // 1) Simulate Vietnamese Telex / Japanese Kanji IME composition (`compositionstart` -> intermediate inputs -> `compositionend`)
    await searchInput.trigger('compositionstart')
    ;(searchInput.element as HTMLInputElement).value = 'Nguy'
    await searchInput.trigger('input')
    await vi.advanceTimersByTimeAsync(600)
    // Even after 600ms while IME is still composing, ZERO API calls are dispatched!
    expect(customerCalls.length).toBe(0)

    ;(searchInput.element as HTMLInputElement).value = 'Nguyễn'
    await searchInput.trigger('input')
    await searchInput.trigger('compositionend')

    // User immediately continues typing " Văn Hùng" within < 450ms intervals
    for (const partial of ['Nguyễn ', 'Nguyễn V', 'Nguyễn Vă', 'Nguyễn Văn', 'Nguyễn Văn Hùng']) {
      await vi.advanceTimersByTimeAsync(120)
      ;(searchInput.element as HTMLInputElement).value = partial
      await searchInput.trigger('input')
    }
    expect(customerCalls.length).toBe(0)

    // Once user stops typing for 450ms, EXACTLY 1 API request fires with the full query!
    await vi.advanceTimersByTimeAsync(460)
    await flushPromises()
    expect(customerCalls.length).toBe(1)
    expect(new URL(customerCalls[0]!).searchParams.get('q')).toBe('Nguyễn Văn Hùng')

    // 2) Trailing spaces or typing & backspacing back to the same trimmed keyword fires ZERO redundant calls
    customerCalls.length = 0
    await searchInput.setValue('  Nguyễn Văn Hùng   ')
    await vi.advanceTimersByTimeAsync(500)
    await flushPromises()
    expect(customerCalls.length).toBe(0)

    await searchInput.setValue('Nguyễn Văn Hùng X')
    await vi.advanceTimersByTimeAsync(200)
    await searchInput.setValue('Nguyễn Văn Hùng')
    await vi.advanceTimersByTimeAsync(500)
    await flushPromises()
    expect(customerCalls.length).toBe(0)

    // 3) Pressing Enter commits immediately (0ms) and cancels the 450ms timer so no 2nd call fires later
    await searchInput.setValue('SAKURA-VN')
    expect(customerCalls.length).toBe(0)
    await searchInput.trigger('keydown', { key: 'Enter' })
    await flushPromises()
    expect(customerCalls.length).toBe(1)
    expect(customerCalls[0]).toContain('q=SAKURA-VN')

    await vi.advanceTimersByTimeAsync(600)
    await flushPromises()
    expect(customerCalls.length).toBe(1)

    wrapper.unmount()
  })

  it('prevents double API calls when resetting from page > 1 and aborts superseded in-flight requests', async () => {
    const observedCalls: Array<{ url: string, signal: AbortSignal | null | undefined }> = []
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = String(input)
      observedCalls.push({ url, signal: init?.signal })
      return new Response(JSON.stringify({ ok: true, data: { items: [], total: 50 } }), { status: 200 })
    })

    // Mount directly on page 3 via query state
    mockRouteState.query = { page: '3' }
    mockRouteState.fullPath = '/customers?page=3'

    const wrapper = mount(CustomersPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(observedCalls.length).toBe(1)
    expect(observedCalls[0]?.url).toContain('page=3')
    const initialSignal = observedCalls[0]?.signal
    observedCalls.length = 0

    // Changing dropdown filter from page 3 resets to page=1 and fires ONLY 1 API call (no double watch([page]) call!)
    await wrapper.find('[data-testid="sel_cus_type_filter"]').setValue('corp')
    await flushPromises()
    expect(observedCalls.length).toBe(1)
    expect(observedCalls[0]?.url).toContain('page=1')
    expect(observedCalls[0]?.url).toContain('profile_type=corp')
    expect(initialSignal?.aborted).toBe(true)

    // Go to page 2, then type a search keyword and blur -> resets to page=1 with ONLY 1 API call
    const nextBtns = wrapper.findAll('button')
    const page2Btn = nextBtns.find(b => b.text().trim() === '2')
    if (page2Btn) {
      await page2Btn.trigger('click')
      await flushPromises()
    }
    const prevSignal = observedCalls[observedCalls.length - 1]?.signal
    observedCalls.length = 0

    const searchInput = wrapper.find('[data-testid="inp_search_cus"]')
    await searchInput.setValue('YOMIURI')
    // Even on 1st keystroke from page 2, 0 calls fired before commit!
    expect(observedCalls.length).toBe(0)

    await searchInput.trigger('blur')
    await flushPromises()
    expect(observedCalls.length).toBe(1)
    expect(observedCalls[0]?.url).toContain('page=1')
    expect(observedCalls[0]?.url).toContain('q=YOMIURI')
    expect(prevSignal?.aborted).toBe(true)

    wrapper.unmount()
  })
})
