import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import {
  apiDownloadText,
  apiOnlineRef,
  apiRequest,
  authAccountRef,
  buildQuery,
  getAuthToken,
  loadStoredLang,
  restoreAuthSession,
  saveStoredLang,
  setAuthSession,
  validateUniqueRemote,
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
})
