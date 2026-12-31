import { ref } from 'vue'
import type { NoriLang } from '~/types/nori'
import {
  readProtectedLocalStorage,
  writeProtectedLocalStorage
} from '~/lib/noriLocalKvCipher'
import {
  buildLoginRedirectLocation,
  markExplicitManualLogout,
  rememberPostLoginRedirect
} from '~/lib/noriNavigationHistory'

export interface ApiEnvelope<T> {
  ok: boolean
  code?: string
  msg_type?: string
  message?: {
    vi: string
    ja: string
    en: string
  }
  detail?: string
  data?: T
}

export interface ApiAuthAccount {
  id: string
  role: string
  login_id?: string | null
  phone: string
  email: string
  full_name: string
  branch_id?: string | null
  customer_profile_id?: string | null
  driver_id?: string | null
  dept_vi?: string
  dept_ja?: string
  dept_en?: string
  ui_lang: NoriLang
  face_id_enabled?: boolean
  senior_ui_mode?: boolean
  status?: string
}

export interface NoriWsEvent {
  event?: string
  payload?: Record<string, unknown>
  collection?: string
  room_id?: string
  message_id?: string
  sender_role?: string
  sender_name?: string
  orig_lang?: string
  orig_text?: string
  translations?: Record<string, string>
  attachment?: Record<string, unknown> | null
  created_at?: string
  reader_role?: string
  reader_name?: string
  read_at?: string
  read_time_vn?: string
  message?: Record<string, unknown>
  notif_type?: string
  title_vi?: string
  target_route?: string
  vehicle_id?: string
  alert_id?: string
  alert_date?: string
  check_slot?: string
  booking_no?: string
  driver_name?: string
  driver_phone?: string
  plate_no?: string
  pickup_time?: string
  pickup_address?: string
  distance_km?: number
  eta_minutes?: number
  severity?: string
}

const TOKEN_KEY = 'nori_v02_jwt_token'
const REFRESH_TOKEN_KEY = 'nori_v02_refresh_token'
const ACCOUNT_KEY = 'nori_v02_auth_account'
const LOGIN_DAY_KEY = 'nori_v02_login_day'
const DAILY_RELOGIN_NOTICE_KEY = 'nori_v02_daily_relogin_notice'
const LANG_KEY = 'nori_v02_ui_lang'
const SENIOR_UI_KEY = 'nori_v02_senior_ui'

/**
 * Returns the current calendar day in Vietnam timezone (`Asia/Ho_Chi_Minh`, `UTC+7`) as `YYYY-MM-DD`.
 */
export function currentVietnamDayIso(nowMs = Date.now()): string {
  const vnDate = new Date(nowMs + 7 * 3600 * 1000)
  return vnDate.toISOString().slice(0, 10)
}
export const RENDER_API_BASE = 'https://nori-api-server.onrender.com/api/v1'
export const LOCAL_API_PORT = 8088

export const apiOnlineRef = ref<boolean>(true)
export const wsConnectedRef = ref<boolean>(false)
export const authAccountRef = ref<ApiAuthAccount | null>(null)
export const pendingApiCountRef = ref<number>(0)
export const pendingMutationCountRef = ref<number>(0)

function isClientEnv(): boolean {
  return Boolean(import.meta.client) || typeof window !== 'undefined'
}

export function resolveApiBase(overrideHostname?: string, overrideConfiguredBase?: string): string {
  if (isClientEnv() || overrideHostname !== undefined) {
    const w = typeof window !== 'undefined'
      ? (window as unknown as { __NUXT__?: { config?: { public?: { apiBase?: string } } } })
      : undefined
    const rawConfigured = (overrideConfiguredBase ?? w?.__NUXT__?.config?.public?.apiBase ?? '')
      .trim()
      .replace(/\/+$/, '')
    const pageHost = (overrideHostname ?? (typeof window !== 'undefined' ? window.location.hostname : ''))
      .trim()
      .toLowerCase()

    if (rawConfigured) {
      const normalizedBase = /^https?:\/\/[^/]+$/i.test(rawConfigured)
        ? `${rawConfigured}/api/v1`
        : rawConfigured
      if (
        pageHost
        && pageHost !== 'localhost'
        && pageHost !== '127.0.0.1'
        && /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?/i.test(normalizedBase)
      ) {
        return normalizedBase.replace(/\/\/(localhost|127\.0\.0\.1)/i, `//${pageHost}`)
      }
      return normalizedBase
    }

    if (pageHost === 'localhost' || pageHost === '127.0.0.1') {
      return `http://${pageHost}:${LOCAL_API_PORT}/api/v1`
    }
    return RENDER_API_BASE
  }
  return RENDER_API_BASE
}

export function buildQuery(
  params: Record<string, string | number | boolean | null | undefined>
): string {
  const usp = new URLSearchParams()
  for (const [k, v] of Object.entries(params)) {
    if (v === undefined || v === null || v === '') continue
    usp.set(k, String(v))
  }
  const qs = usp.toString()
  return qs ? `?${qs}` : ''
}

function readStoredLoginDayRaw(): string | null {
  if (!isClientEnv()) return null
  try {
    return readProtectedLocalStorage(window.localStorage, LOGIN_DAY_KEY)
  } catch {
    return null
  }
}

export function getSessionLoginDay(): string | null {
  return readStoredLoginDayRaw()
}

export function isDailySessionExpired(nowMs = Date.now()): boolean {
  if (!isClientEnv()) return false
  try {
    const hasStoredSession = Boolean(
      window.localStorage.getItem(TOKEN_KEY)
      || window.localStorage.getItem(REFRESH_TOKEN_KEY)
      || window.localStorage.getItem(ACCOUNT_KEY)
    )
    if (!hasStoredSession) return false
    const storedDay = readStoredLoginDayRaw()
    if (!storedDay) return true
    return storedDay !== currentVietnamDayIso(nowMs)
  } catch {
    return false
  }
}

export function consumeDailyReLoginNotice(): boolean {
  if (!isClientEnv()) return false
  try {
    const flag = window.localStorage.getItem(DAILY_RELOGIN_NOTICE_KEY)
    if (flag === '1') {
      window.localStorage.removeItem(DAILY_RELOGIN_NOTICE_KEY)
      return true
    }
  } catch {
    // ignore
  }
  return false
}

export function enforceDailyReLoginBoundary(redirectOnExpire = false, nowMs = Date.now()): boolean {
  if (!isDailySessionExpired(nowMs)) return false
  try {
    window.localStorage.setItem(DAILY_RELOGIN_NOTICE_KEY, '1')
  } catch {
    // ignore
  }
  if (isClientEnv()) {
    rememberPostLoginRedirect(undefined, nowMs)
  }
  setAuthSession(null, null, null)
  if (redirectOnExpire && isClientEnv()) {
    const p = window.location.pathname
    if (!p.startsWith('/login') && !p.startsWith('/forgot-password') && !p.startsWith('/reset-password')) {
      window.location.replace(buildLoginRedirectLocation(undefined, nowMs))
    }
  }
  return true
}

export function debugSetSessionLoginDayForTest(dayIso: string | null): void {
  if (!isClientEnv()) return
  try {
    if (dayIso) {
      writeProtectedLocalStorage(window.localStorage, LOGIN_DAY_KEY, dayIso)
    } else {
      window.localStorage.removeItem(LOGIN_DAY_KEY)
    }
  } catch {
    // ignore
  }
}

export function getAuthToken(): string | null {
  if (!isClientEnv()) return null
  if (enforceDailyReLoginBoundary(false)) {
    return null
  }
  try {
    return readProtectedLocalStorage(window.localStorage, TOKEN_KEY)
  } catch {
    return null
  }
}

export function getRefreshToken(): string | null {
  if (!isClientEnv()) return null
  if (enforceDailyReLoginBoundary(false)) {
    return null
  }
  try {
    return readProtectedLocalStorage(window.localStorage, REFRESH_TOKEN_KEY)
  } catch {
    return null
  }
}

export function loadStoredSeniorMode(): boolean {
  if (!isClientEnv()) return false
  try {
    return window.localStorage.getItem(SENIOR_UI_KEY) === '1'
  } catch {
    return false
  }
}

export function saveStoredSeniorMode(enabled: boolean): void {
  if (!isClientEnv()) return
  try {
    window.localStorage.setItem(SENIOR_UI_KEY, enabled ? '1' : '0')
  } catch {
    // ignore storage errors
  }
}

export function setAuthSession(
  token: string | null,
  account: ApiAuthAccount | null,
  refreshToken?: string | null,
  loginDayVn?: string | null
): void {
  authAccountRef.value = account
  if (!isClientEnv()) return
  try {
    if (token) {
      const effectiveDay = (loginDayVn && loginDayVn.trim())
        ? loginDayVn.trim()
        : (readStoredLoginDayRaw() || currentVietnamDayIso())
      writeProtectedLocalStorage(window.localStorage, TOKEN_KEY, token)
      writeProtectedLocalStorage(window.localStorage, LOGIN_DAY_KEY, effectiveDay)
      if (refreshToken !== undefined) {
        if (refreshToken) writeProtectedLocalStorage(window.localStorage, REFRESH_TOKEN_KEY, refreshToken)
        else window.localStorage.removeItem(REFRESH_TOKEN_KEY)
      }
    } else {
      window.localStorage.removeItem(TOKEN_KEY)
      window.localStorage.removeItem(REFRESH_TOKEN_KEY)
      window.localStorage.removeItem(LOGIN_DAY_KEY)
    }
    if (account && token) {
      writeProtectedLocalStorage(window.localStorage, ACCOUNT_KEY, JSON.stringify(account))
    } else {
      window.localStorage.removeItem(ACCOUNT_KEY)
    }
  } catch {
    // ignore storage errors
  }
  if (!token && wsInstance) {
    const active = wsInstance
    wsInstance = null
    wsConnectedRef.value = false
    if (wsHeartbeatTimer) {
      clearInterval(wsHeartbeatTimer)
      wsHeartbeatTimer = null
    }
    try {
      active.close()
    } catch {
      // ignore close errors
    }
  } else if (token && !wsInstance && wsListeners.size > 0) {
    connectNoriRealtimeWs()
  }
}

export function restoreAuthSession(): void {
  if (!isClientEnv()) return
  if (enforceDailyReLoginBoundary(false)) {
    return
  }
  try {
    const raw = readProtectedLocalStorage(window.localStorage, ACCOUNT_KEY)
    if (raw) {
      authAccountRef.value = JSON.parse(raw) as ApiAuthAccount
    }
  } catch {
    // ignore
  }
}

export function loadStoredLang(): NoriLang {
  if (!isClientEnv()) return 'vi'
  try {
    const raw = window.localStorage.getItem(LANG_KEY)
    if (raw === 'vi' || raw === 'ja' || raw === 'en') return raw
  } catch {
    // ignore
  }
  return 'vi'
}

export function saveStoredLang(lang: NoriLang): void {
  if (!isClientEnv()) return
  try {
    window.localStorage.setItem(LANG_KEY, lang)
  } catch {
    // ignore
  }
}

interface RefreshTokenData {
  token: string
  refresh_token: string
  expires_in?: number
  login_day_vn?: string
  daily_expires_at?: string
  account: ApiAuthAccount
}

let activeRefreshPromise: Promise<boolean> | null = null

function isAuthBypassRefreshPath(path: string): boolean {
  return (
    path.startsWith('/auth/web/login')
    || path.startsWith('/auth/customer/login')
    || path.startsWith('/auth/driver/login')
    || path.startsWith('/auth/refresh')
    || path.startsWith('/auth/logout')
    || path.startsWith('/auth/otp/')
    || path.startsWith('/auth/password/')
  )
}

function isJwtExpired(token: string, skewSeconds = 30): boolean {
  try {
    const parts = token.split('.')
    if (parts.length !== 3 || !parts[1]) return false
    const b64 = parts[1].replace(/-/g, '+').replace(/_/g, '/')
    const decoded = JSON.parse(atob(b64)) as { exp?: number }
    if (typeof decoded.exp !== 'number') return false
    return Date.now() / 1000 >= decoded.exp - skewSeconds
  } catch {
    return false
  }
}

export async function tryRefreshAccessToken(timeoutMs = 20000): Promise<boolean> {
  if (enforceDailyReLoginBoundary(false)) {
    return false
  }
  if (activeRefreshPromise) return activeRefreshPromise
  const rt = getRefreshToken()
  if (!rt) return false

  activeRefreshPromise = (async () => {
    const base = resolveApiBase()
    const controller = new AbortController()
    const timer = setTimeout(() => controller.abort(), timeoutMs)
    try {
      const resp = await fetch(`${base}/auth/refresh`, {
        method: 'POST',
        headers: {
          Accept: 'application/json',
          'Content-Type': 'application/json'
        },
        body: JSON.stringify({ refresh_token: rt }),
        signal: controller.signal
      })
      clearTimeout(timer)
      if (resp.status !== 200) {
        return false
      }
      const envelope = (await resp.json()) as ApiEnvelope<RefreshTokenData>
      if (envelope.ok && envelope.data?.token && envelope.data?.refresh_token) {
        setAuthSession(
          envelope.data.token,
          envelope.data.account ?? authAccountRef.value,
          envelope.data.refresh_token,
          envelope.data.login_day_vn ?? readStoredLoginDayRaw()
        )
        return true
      }
      return false
    } catch {
      clearTimeout(timer)
      return false
    } finally {
      activeRefreshPromise = null
    }
  })()

  return activeRefreshPromise
}

export async function logoutSessionRemote(allDevices = false): Promise<void> {
  markExplicitManualLogout()
  const prevToken = isClientEnv()
    ? readProtectedLocalStorage(window.localStorage, TOKEN_KEY)
    : null
  const prevRefresh = isClientEnv()
    ? readProtectedLocalStorage(window.localStorage, REFRESH_TOKEN_KEY)
    : null
  setAuthSession(null, null, null)
  if (!prevRefresh && !prevToken) return
  try {
    const base = resolveApiBase()
    const headers: Record<string, string> = {
      Accept: 'application/json',
      'Content-Type': 'application/json'
    }
    if (prevToken) {
      headers.Authorization = `Bearer ${prevToken}`
    }
    await fetch(`${base}/auth/logout`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        refresh_token: prevRefresh,
        all_devices: allDevices
      })
    })
  } catch {
    // ignore network error during client logout
  }
}

function handleUnauthorizedRedirect(path: string): void {
  if (!isClientEnv()) return
  if (isAuthBypassRefreshPath(path)) {
    return
  }
  const loginLocation = buildLoginRedirectLocation()
  setAuthSession(null, null, null)
  const p = window.location.pathname
  if (!p.startsWith('/login') && !p.startsWith('/forgot-password') && !p.startsWith('/reset-password')) {
    window.location.replace(loginLocation)
  }
}

async function executeApiRequest<T>(
  path: string,
  options: {
    method?: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE'
    body?: unknown
    timeoutMs?: number
    signal?: AbortSignal
    skipRedirectOn401?: boolean
  },
  allowRefreshRetry: boolean
): Promise<{ status: number, envelope: ApiEnvelope<T> }> {
  if (!isAuthBypassRefreshPath(path) && enforceDailyReLoginBoundary(!options.skipRedirectOn401)) {
    return {
      status: 401,
      envelope: {
        ok: false,
        code: 'MSG-AUTH-E99',
        detail: 'DAILY_RELOGIN_REQUIRED',
        message: {
          vi: 'Phiên đăng nhập ngày trước đã kết thúc (bảo mật đăng nhập lại 1 lần/ngày). Vui lòng đăng nhập cho ngày hôm nay.',
          ja: '前日のセッションが終了しました（1日1回再ログイン保護）。本日の業務のため再ログインしてください。',
          en: 'Previous day session ended (once-per-day re-login security). Please sign in for today.'
        }
      }
    }
  }
  const base = resolveApiBase()
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), options.timeoutMs ?? 45000)
  if (options.signal) {
    if (options.signal.aborted) {
      controller.abort()
    } else {
      options.signal.addEventListener('abort', () => controller.abort(), { once: true })
    }
  }

  const headers: Record<string, string> = {
    Accept: 'application/json'
  }
  const token = getAuthToken()
  if (token) {
    headers.Authorization = `Bearer ${token}`
  }
  const isFormData = typeof FormData !== 'undefined' && options.body instanceof FormData
  if (options.body !== undefined && !isFormData) {
    headers['Content-Type'] = 'application/json'
  }

  try {
    const resp = await fetch(`${base}${path}`, {
      method: options.method ?? 'GET',
      headers,
      body: options.body !== undefined
        ? (isFormData ? (options.body as FormData) : JSON.stringify(options.body))
        : undefined,
      signal: controller.signal
    })
    clearTimeout(timer)
    apiOnlineRef.value = true
    if (resp.status === 401) {
      if (allowRefreshRetry && !isAuthBypassRefreshPath(path) && getRefreshToken()) {
        const refreshed = await tryRefreshAccessToken(options.timeoutMs ?? 20000)
        if (refreshed) {
          return executeApiRequest<T>(path, options, false)
        }
      }
      if (!options.skipRedirectOn401) {
        handleUnauthorizedRedirect(path)
      }
    }
    const envelope = (await resp.json()) as ApiEnvelope<T>
    return { status: resp.status, envelope }
  } catch (err) {
    clearTimeout(timer)
    const isCallerAbort = Boolean(
      options.signal?.aborted
      || (err && typeof err === 'object' && 'name' in err && (err as { name?: string }).name === 'AbortError' && options.signal?.aborted)
    )
    if (!isCallerAbort) {
      apiOnlineRef.value = false
    }
    throw err
  }
}

export async function apiRequest<T>(
  path: string,
  options: {
    method?: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE'
    body?: unknown
    timeoutMs?: number
    silent?: boolean
    signal?: AbortSignal
    skipRedirectOn401?: boolean
  } = {}
): Promise<{ status: number, envelope: ApiEnvelope<T> }> {
  const isMutation = Boolean(options.method && options.method !== 'GET')
  const trackProgress = !options.silent
  if (trackProgress) {
    pendingApiCountRef.value += 1
  }
  if (isMutation && trackProgress) {
    pendingMutationCountRef.value += 1
  }
  try {
    return await executeApiRequest<T>(path, options, true)
  } finally {
    if (trackProgress) {
      pendingApiCountRef.value = Math.max(0, pendingApiCountRef.value - 1)
    }
    if (isMutation && trackProgress) {
      pendingMutationCountRef.value = Math.max(0, pendingMutationCountRef.value - 1)
    }
  }
}

async function executeDownloadText(
  path: string,
  timeoutMs: number,
  allowRefreshRetry: boolean
): Promise<string | null> {
  if (!isAuthBypassRefreshPath(path) && enforceDailyReLoginBoundary(true)) {
    return null
  }
  const base = resolveApiBase()
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), timeoutMs)
  const headers: Record<string, string> = {}
  const token = getAuthToken()
  if (token) {
    headers.Authorization = `Bearer ${token}`
  }
  try {
    const resp = await fetch(`${base}${path}`, {
      method: 'GET',
      headers,
      signal: controller.signal
    })
    clearTimeout(timer)
    if (resp.status === 401) {
      if (allowRefreshRetry && !isAuthBypassRefreshPath(path) && getRefreshToken()) {
        const refreshed = await tryRefreshAccessToken(timeoutMs)
        if (refreshed) {
          return executeDownloadText(path, timeoutMs, false)
        }
      }
      handleUnauthorizedRedirect(path)
      return null
    }
    if (!resp.ok) return null
    apiOnlineRef.value = true
    return await resp.text()
  } catch {
    clearTimeout(timer)
    return null
  }
}

export type AdminBootStage = 'checking' | 'verifying' | 'routing'

/**
 * Verifies the persisted Web Admin (`R01`) session against `/api/v1/auth/me`
 * (automatically rotating intra-day refresh tokens and enforcing the Vietnam `UTC+7`
 * daily boundary) while holding the branded Welcome Splash screen so the router
 * lands directly on the exact destination without Login <-> Dashboard flicker.
 */
export async function verifyInitialAdminSessionRemote(options: {
  minSplashMs?: number
  onStage?: (stage: AdminBootStage) => void
} = {}): Promise<{ authenticated: boolean, account: ApiAuthAccount | null }> {
  const startedAt = Date.now()
  const minFloorMs = options.minSplashMs ?? 560
  const waitRemainingFloor = async (): Promise<void> => {
    const rem = minFloorMs - (Date.now() - startedAt)
    if (rem > 0) {
      await new Promise(resolve => setTimeout(resolve, rem))
    }
  }

  options.onStage?.('checking')
  if (!isClientEnv()) {
    return { authenticated: false, account: null }
  }
  restoreAuthSession()

  let token = getAuthToken()
  const rt = getRefreshToken()
  if (!token && !rt) {
    await waitRemainingFloor()
    return { authenticated: false, account: null }
  }

  options.onStage?.('verifying')
  if ((!token || isJwtExpired(token)) && rt) {
    const refreshed = await tryRefreshAccessToken(12000)
    if (!refreshed) {
      setAuthSession(null, null, null)
      await waitRemainingFloor()
      return { authenticated: false, account: null }
    }
    token = getAuthToken()
  }

  if (!token) {
    setAuthSession(null, null, null)
    await waitRemainingFloor()
    return { authenticated: false, account: null }
  }

  try {
    const { status, envelope } = await executeApiRequest<{ account?: ApiAuthAccount } & Partial<ApiAuthAccount>>(
      '/auth/me',
      { method: 'GET', timeoutMs: 12000, skipRedirectOn401: true },
      true
    )
    if (status === 200 && envelope.ok && envelope.data) {
      const acc = (envelope.data.account ?? envelope.data) as ApiAuthAccount
      if (acc && acc.id && acc.role === 'R01') {
        setAuthSession(getAuthToken(), acc)
        options.onStage?.('routing')
        await waitRemainingFloor()
        return { authenticated: true, account: acc }
      }
      setAuthSession(null, null, null)
      await waitRemainingFloor()
      return { authenticated: false, account: null }
    }
    if (status === 401 || status === 403) {
      setAuthSession(null, null, null)
      await waitRemainingFloor()
      return { authenticated: false, account: null }
    }
    if (!isJwtExpired(token) && authAccountRef.value?.role === 'R01') {
      options.onStage?.('routing')
      await waitRemainingFloor()
      return { authenticated: true, account: authAccountRef.value }
    }
  } catch {
    if (token && !isJwtExpired(token) && authAccountRef.value?.role === 'R01') {
      options.onStage?.('routing')
      await waitRemainingFloor()
      return { authenticated: true, account: authAccountRef.value }
    }
  }

  setAuthSession(null, null, null)
  await waitRemainingFloor()
  return { authenticated: false, account: null }
}

export async function apiDownloadText(path: string, timeoutMs = 45000): Promise<string | null> {
  return executeDownloadText(path, timeoutMs, true)
}

export interface UniqueCheckPayload {
  login_id?: string
  phone?: string
  email?: string
  plate_no?: string
  branch_code?: string
  company_code?: string
  gps_device_id?: string
  exclude_account_id?: string | null
  exclude_driver_id?: string | null
  exclude_vehicle_id?: string | null
  exclude_branch_id?: string | null
}

export async function validateUniqueRemote(
  payload: UniqueCheckPayload
): Promise<Record<string, string> | null> {
  try {
    const { envelope } = await apiRequest<{ valid: boolean, errors: Record<string, string> }>(
      '/validate/unique',
      {
        method: 'POST',
        body: payload,
        timeoutMs: 15000
      }
    )
    if (envelope.ok && envelope.data) {
      return envelope.data.errors
    }
  } catch {
    // network error
  }
  return null
}

let wsInstance: WebSocket | null = null
let wsSuppressUntil = 0
let wsEverConnected = false
let wsVisibilityBound = false
let wsHeartbeatTimer: ReturnType<typeof setInterval> | null = null
let wsReconnectTimer: ReturnType<typeof setTimeout> | null = null
const wsListeners = new Set<(evt: NoriWsEvent) => void>()

export function markLocalSyncActivity(): void {
  wsSuppressUntil = Date.now() + 500
}

function ensureWsVisibilityHooks(): void {
  if (!import.meta.client || wsVisibilityBound || typeof document === 'undefined') return
  wsVisibilityBound = true
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') {
      if (enforceDailyReLoginBoundary(true)) {
        return
      }
      if (wsListeners.size > 0 && getAuthToken()) {
        if (!wsInstance || wsInstance.readyState === WebSocket.CLOSED || wsInstance.readyState === WebSocket.CLOSING) {
          wsInstance = null
          wsConnectedRef.value = false
          connectNoriRealtimeWs()
        }
      }
    }
  })
}

export function subscribeNoriWs(listener: (evt: NoriWsEvent) => void): () => void {
  wsListeners.add(listener)
  ensureWsVisibilityHooks()
  connectNoriRealtimeWs()
  return () => {
    wsListeners.delete(listener)
  }
}

export function connectNoriRealtimeWs(): void {
  if (!import.meta.client || wsInstance) return
  const tok = getAuthToken()
  if (!tok) return
  if (wsReconnectTimer) {
    clearTimeout(wsReconnectTimer)
    wsReconnectTimer = null
  }
  if (isJwtExpired(tok) && getRefreshToken()) {
    void tryRefreshAccessToken().then((ok) => {
      if (ok && !wsInstance && wsListeners.size > 0) {
        connectNoriRealtimeWs()
      }
    })
    return
  }
  try {
    const httpBase = resolveApiBase()
    const wsUrl = `${httpBase.replace(/^http/i, 'ws')}/ws/chat?token=${encodeURIComponent(tok)}`
    const ws = new WebSocket(wsUrl)
    wsInstance = ws

    ws.onopen = () => {
      apiOnlineRef.value = true
      const isReconnect = wsEverConnected
      wsEverConnected = true
      wsConnectedRef.value = true
      if (wsHeartbeatTimer) clearInterval(wsHeartbeatTimer)
      wsHeartbeatTimer = setInterval(() => {
        if (enforceDailyReLoginBoundary(true)) {
          return
        }
        if (ws.readyState === WebSocket.OPEN) {
          try {
            ws.send('ping')
          } catch {
            // handled by onclose
          }
        }
      }, 25000)
      if (isReconnect) {
        const reEvt: NoriWsEvent = { event: 'WsReconnected' }
        for (const fn of wsListeners) {
          fn(reEvt)
        }
      }
    }

    ws.onmessage = (evt) => {
      try {
        const raw = JSON.parse(String(evt.data || '{}')) as NoriWsEvent
        if (raw.event === 'Pong') return
        const inner = (raw.payload && typeof raw.payload === 'object') ? raw.payload : {}
        const parsed: NoriWsEvent = {
          ...inner,
          ...raw
        }
        if (
          parsed.event !== 'ChatMessage'
          && parsed.event !== 'ChatRoomRead'
          && parsed.event !== 'NotificationCreated'
          && parsed.event !== 'DatabaseReset'
          && Date.now() < wsSuppressUntil
        ) {
          return
        }
        for (const fn of wsListeners) {
          fn(parsed)
        }
      } catch {
        // ignore malformed frames
      }
    }

    ws.onclose = () => {
      if (wsHeartbeatTimer) {
        clearInterval(wsHeartbeatTimer)
        wsHeartbeatTimer = null
      }
      wsInstance = null
      wsConnectedRef.value = false
      if (wsListeners.size > 0 && getAuthToken()) {
        if (wsReconnectTimer) clearTimeout(wsReconnectTimer)
        wsReconnectTimer = setTimeout(() => {
          wsReconnectTimer = null
          connectNoriRealtimeWs()
        }, 3500)
      }
    }

    ws.onerror = () => {
      ws.close()
    }
  } catch {
    wsInstance = null
    wsConnectedRef.value = false
  }
}
