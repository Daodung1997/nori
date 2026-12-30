import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  apiDownloadText,
  apiOnlineRef,
  apiRequest,
  authAccountRef,
  buildQuery,
  consumeDailyReLoginNotice,
  currentVietnamDayIso,
  debugSetSessionLoginDayForTest,
  getAuthToken,
  getRefreshToken,
  getSessionLoginDay,
  loadStoredLang,
  logoutSessionRemote,
  pendingApiCountRef,
  RENDER_API_BASE,
  resolveApiBase,
  restoreAuthSession,
  saveStoredLang,
  setAuthSession,
  validateUniqueRemote,
  wsConnectedRef,
  type ApiAuthAccount
} from '~/lib/noriApi'

const sampleAdmin: ApiAuthAccount = {
  id: 'ACC-ADMIN-01',
  role: 'R01',
  login_id: 'ADMIN-01',
  phone: '0900000001',
  email: 'admin@nori-car.vn',
  full_name: 'Admin NORI',
  branch_id: 'BR-01',
  ui_lang: 'vi',
  status: 'ACTIVE'
}

describe('noriApi client utilities & session management', () => {
  beforeEach(() => {
    window.localStorage.clear()
    setAuthSession(null, null)
    apiOnlineRef.value = true
  })

  afterEach(() => {
    vi.restoreAllMocks()
  })

  it('buildQuery filters out empty, null, and undefined values and encodes parameters', () => {
    expect(buildQuery({})).toBe('')
    expect(buildQuery({ q: '', branch: null, page: undefined })).toBe('')
    expect(
      buildQuery({
        page: 2,
        per_page: 10,
        branch: 'HN',
        q: 'SAKURA',
        active: true
      })
    ).toBe('?page=2&per_page=10&branch=HN&q=SAKURA&active=true')
  })

  it('persists and restores JWT auth session and UI language in localStorage', () => {
    expect(getAuthToken()).toBeNull()
    setAuthSession('jwt-token-123', sampleAdmin)
    expect(getAuthToken()).toBe('jwt-token-123')
    expect(authAccountRef.value?.login_id).toBe('ADMIN-01')

    authAccountRef.value = null
    restoreAuthSession()
    const restored = authAccountRef.value as ApiAuthAccount | null
    expect(restored?.id).toBe('ACC-ADMIN-01')

    expect(loadStoredLang()).toBe('vi')
    saveStoredLang('ja')
    expect(loadStoredLang()).toBe('ja')
    saveStoredLang('en')
    expect(loadStoredLang()).toBe('en')
  })

  it('apiRequest injects Bearer token, sends JSON payload, and parses ApiEnvelope', async () => {
    setAuthSession('token-xyz', sampleAdmin)
    const fetchSpy = vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(
        JSON.stringify({
          ok: true,
          code: 'MSG-COM-S01',
          data: { total: 8 }
        }),
        { status: 200, headers: { 'Content-Type': 'application/json' } }
      )
    )

    const { status, envelope } = await apiRequest<{ total: number }>('/vehicles?page=1', {
      method: 'POST',
      body: { plate_no: '30A-123.45' }
    })

    expect(status).toBe(200)
    expect(envelope.ok).toBe(true)
    expect(envelope.data?.total).toBe(8)

    const [calledUrl, calledInit] = fetchSpy.mock.calls[0]!
    expect(String(calledUrl)).toContain('/vehicles?page=1')
    const headers = (calledInit?.headers ?? {}) as Record<string, string>
    expect(headers.Authorization).toBe('Bearer token-xyz')
    expect(headers['Content-Type']).toBe('application/json')
  })

  it('apiRequest marks apiOnlineRef false on network failure', async () => {
    vi.spyOn(globalThis, 'fetch').mockRejectedValueOnce(new Error('Network down'))
    await expect(apiRequest('/vehicles')).rejects.toThrow('Network down')
    expect(apiOnlineRef.value).toBe(false)
  })

  it('apiDownloadText returns CSV text on 200 and null on non-200', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response('id,plate_no,excess_km\nML-01,29LD-321.10,28.0', { status: 200 })
    )
    const csv = await apiDownloadText('/mileage/export.csv')
    expect(csv).toContain('29LD-321.10')

    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(new Response('Error', { status: 500 }))
    expect(await apiDownloadText('/mileage/export.csv')).toBeNull()
  })

  it('validateUniqueRemote returns field-to-MSG error map from /validate/unique', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(
        JSON.stringify({
          ok: true,
          data: {
            valid: false,
            errors: {
              phone: 'MSG-WEB-E04',
              plate_no: 'MSG-WEB-E03'
            }
          }
        }),
        { status: 200 }
      )
    )

    const errors = await validateUniqueRemote({
      phone: '0912345678',
      plate_no: '29LD-321.10'
    })
    expect(errors).toEqual({
      phone: 'MSG-WEB-E04',
      plate_no: 'MSG-WEB-E03'
    })
  })

  it('persists refresh_token and preserves it across account metadata updates until cleared', () => {
    setAuthSession('access-1', sampleAdmin, 'rt_first_refresh_token')
    expect(getAuthToken()).toBe('access-1')
    expect(getRefreshToken()).toBe('rt_first_refresh_token')

    // Updating account profile without passing 3rd arg preserves existing refresh token
    setAuthSession('access-1', { ...sampleAdmin, ui_lang: 'ja' })
    expect(getRefreshToken()).toBe('rt_first_refresh_token')

    // Clearing session removes both tokens
    setAuthSession(null, null)
    expect(getAuthToken()).toBeNull()
    expect(getRefreshToken()).toBeNull()
  })

  it('automatically refreshes expired access token on 401 with single-flight deduplication and retries', async () => {
    setAuthSession('expired-jwt', sampleAdmin, 'rt_valid_001')

    let refreshCallCount = 0
    const fetchSpy = vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = String(input)
      const authHeader = ((init?.headers ?? {}) as Record<string, string>).Authorization

      if (url.endsWith('/auth/refresh')) {
        refreshCallCount++
        await new Promise(resolve => setTimeout(resolve, 15))
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              token: 'fresh-jwt-002',
              refresh_token: 'rt_rotated_002',
              expires_in: 3600,
              account: sampleAdmin
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }

      if (authHeader === 'Bearer expired-jwt') {
        return new Response(
          JSON.stringify({ ok: false, code: 'MSG-AUTH-E99' }),
          { status: 401, headers: { 'Content-Type': 'application/json' } }
        )
      }

      if (authHeader === 'Bearer fresh-jwt-002') {
        return new Response(
          JSON.stringify({ ok: true, data: { path: url } }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }

      return new Response(JSON.stringify({ ok: false }), { status: 500 })
    })

    // Fire two concurrent authenticated API calls that both encounter 401 simultaneously
    const [resA, resB] = await Promise.all([
      apiRequest<{ path: string }>('/vehicles?page=1'),
      apiRequest<{ path: string }>('/drivers?page=1')
    ])

    expect(resA.status).toBe(200)
    expect(resB.status).toBe(200)
    expect(resA.envelope.ok).toBe(true)
    expect(resB.envelope.ok).toBe(true)
    // Single-flight mutex guarantees /auth/refresh was invoked ONLY ONCE!
    expect(refreshCallCount).toBe(1)
    expect(getAuthToken()).toBe('fresh-jwt-002')
    expect(getRefreshToken()).toBe('rt_rotated_002')
    expect(fetchSpy).toHaveBeenCalledTimes(5) // 2 initial 401s + 1 /auth/refresh + 2 successful retries
  })

  it('logoutSessionRemote clears local session immediately and dispatches POST /auth/logout', async () => {
    setAuthSession('jwt-to-logout', sampleAdmin, 'rt_to_revoke')
    const fetchSpy = vi.spyOn(globalThis, 'fetch').mockResolvedValueOnce(
      new Response(JSON.stringify({ ok: true, data: { logged_out: true } }), { status: 200 })
    )

    await logoutSessionRemote()
    expect(getAuthToken()).toBeNull()
    expect(getRefreshToken()).toBeNull()
    expect(authAccountRef.value).toBeNull()

    const [logoutUrl, logoutInit] = fetchSpy.mock.calls[0]!
    expect(String(logoutUrl)).toContain('/auth/logout')
    expect(String(logoutInit?.body)).toContain('rt_to_revoke')
  })

  it('apiRequest silent option bypasses pendingApiCountRef so background realtime syncs never flicker progress bar', async () => {
    expect(wsConnectedRef.value).toBe(false)
    let observedPendingDuringSilent = -1
    let observedPendingDuringForeground = -1

    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = String(input)
      if (url.includes('/chat/unread-count')) {
        observedPendingDuringSilent = pendingApiCountRef.value
      } else {
        observedPendingDuringForeground = pendingApiCountRef.value
      }
      return new Response(JSON.stringify({ ok: true, data: { unread_count: 2 } }), { status: 200 })
    })

    await apiRequest('/chat/unread-count', { silent: true })
    expect(observedPendingDuringSilent).toBe(0)
    expect(pendingApiCountRef.value).toBe(0)

    await apiRequest('/vehicles?page=1')
    expect(observedPendingDuringForeground).toBe(1)
    expect(pendingApiCountRef.value).toBe(0)
  })

  it('resolveApiBase routes localhost/127.0.0.1 to local BE :8088 and deployed sites to Render API', () => {
    expect(resolveApiBase('localhost', '')).toBe('http://localhost:8088/api/v1')
    expect(resolveApiBase('127.0.0.1', '')).toBe('http://127.0.0.1:8088/api/v1')
    expect(resolveApiBase('nori-web-admin.vercel.app', '')).toBe(RENDER_API_BASE)
    expect(resolveApiBase('nori-web-admin.vercel.app', 'https://custom-api.example.com/api/v1/')).toBe(
      'https://custom-api.example.com/api/v1'
    )
    expect(resolveApiBase('localhost', 'http://localhost:8088')).toBe('http://localhost:8088/api/v1')
  })

  it('encrypts JWT, refresh_token, and account phone/metadata in localStorage with authenticated cipher', () => {
    setAuthSession('eyJhbGciOiJIUzI1NiJ9.super_secret_jwt', sampleAdmin, 'rt_secret_refresh_hex')

    const rawJwt = window.localStorage.getItem('nori_v02_jwt_token')
    const rawRefresh = window.localStorage.getItem('nori_v02_refresh_token')
    const rawAccount = window.localStorage.getItem('nori_v02_auth_account')
    const rawDay = window.localStorage.getItem('nori_v02_login_day')

    expect(rawJwt).toMatch(/^nkv:v1:/)
    expect(rawRefresh).toMatch(/^nkv:v1:/)
    expect(rawAccount).toMatch(/^nkv:v1:/)
    expect(rawDay).toMatch(/^nkv:v1:/)

    // Never leaks raw JWT, refresh token, or phone number in raw localStorage
    expect(rawJwt).not.toContain('super_secret_jwt')
    expect(rawRefresh).not.toContain('rt_secret_refresh_hex')
    expect(rawAccount).not.toContain('0900000001')

    // Decrypts transparently via session getters
    expect(getAuthToken()).toBe('eyJhbGciOiJIUzI1NiJ9.super_secret_jwt')
    expect(getRefreshToken()).toBe('rt_secret_refresh_hex')
    expect(getSessionLoginDay()).toBe(currentVietnamDayIso())

    // Rejects tampered ciphertext (MAC verification failure)
    const tampered = `${rawJwt!.slice(0, -4)}AAAA`
    window.localStorage.setItem('nori_v02_jwt_token', tampered)
    expect(getAuthToken()).toBeNull()
  })

  it('enforces once-per-day re-login boundary across Vietnam calendar days while keeping intra-day refresh', async () => {
    const todayVn = currentVietnamDayIso()
    setAuthSession('intra-day-jwt', sampleAdmin, 'rt_intraday_01', todayVn)
    expect(getAuthToken()).toBe('intra-day-jwt')
    expect(getRefreshToken()).toBe('rt_intraday_01')

    // Simulate rolling into the next calendar day (previous session came from 2026-12-29)
    debugSetSessionLoginDayForTest('2026-12-29')
    const fetchSpy = vi.spyOn(globalThis, 'fetch')

    const res = await apiRequest('/vehicles?page=1')
    expect(res.status).toBe(401)
    expect(res.envelope.detail).toBe('DAILY_RELOGIN_REQUIRED')
    // Did NOT attempt /auth/refresh across midnight boundary
    expect(fetchSpy).not.toHaveBeenCalled()
    expect(getAuthToken()).toBeNull()
    expect(getRefreshToken()).toBeNull()
    expect(authAccountRef.value).toBeNull()
    expect(consumeDailyReLoginNotice()).toBe(true)
    expect(consumeDailyReLoginNotice()).toBe(false)
  })
})
