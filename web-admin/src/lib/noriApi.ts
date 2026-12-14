import { ref } from 'vue'
import type { NoriLang } from '~/types/nori'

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
  status?: string
}

export interface NoriWsEvent {
  event?: string
  collection?: string
  room_id?: string
  message?: Record<string, unknown>
  notif_type?: string
  title_vi?: string
  vehicle_id?: string
}

const TOKEN_KEY = 'nori_v02_jwt_token'
const ACCOUNT_KEY = 'nori_v02_auth_account'
const LANG_KEY = 'nori_v02_ui_lang'
const DEFAULT_API_BASE = 'https://nori-api-server.onrender.com/api/v1'

export const apiOnlineRef = ref<boolean>(true)
export const authAccountRef = ref<ApiAuthAccount | null>(null)

function isClientEnv(): boolean {
  return Boolean(import.meta.client) || typeof window !== 'undefined'
}

export function resolveApiBase(): string {
  if (isClientEnv()) {
    const w = window as unknown as { __NUXT__?: { config?: { public?: { apiBase?: string } } } }
    const rawBase = (w.__NUXT__?.config?.public?.apiBase || DEFAULT_API_BASE).replace(/\/+$/, '')
    const pageHost = window.location.hostname
    if (
      pageHost
      && pageHost !== 'localhost'
      && pageHost !== '127.0.0.1'
      && /^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?/i.test(rawBase)
    ) {
      return rawBase.replace(/\/\/(localhost|127\.0\.0\.1)/i, `//${pageHost}`)
    }
    return rawBase
  }
  return DEFAULT_API_BASE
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

export function getAuthToken(): string | null {
  if (!isClientEnv()) return null
  try {
    return window.localStorage.getItem(TOKEN_KEY)
  } catch {
    return null
  }
}

export function setAuthSession(token: string | null, account: ApiAuthAccount | null): void {
  authAccountRef.value = account
  if (!isClientEnv()) return
  try {
    if (token) window.localStorage.setItem(TOKEN_KEY, token)
    else window.localStorage.removeItem(TOKEN_KEY)
    if (account) window.localStorage.setItem(ACCOUNT_KEY, JSON.stringify(account))
    else window.localStorage.removeItem(ACCOUNT_KEY)
  } catch {
    // ignore storage errors
  }
  if (!token && wsInstance) {
    const active = wsInstance
    wsInstance = null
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
  try {
    const raw = window.localStorage.getItem(ACCOUNT_KEY)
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

function handleUnauthorizedRedirect(path: string): void {
  if (!isClientEnv()) return
  if (path.startsWith('/auth/web/login') || path.startsWith('/auth/otp/') || path.startsWith('/auth/password/')) {
    return
  }
  setAuthSession(null, null)
  const p = window.location.pathname
  if (!p.startsWith('/login') && !p.startsWith('/forgot-password') && !p.startsWith('/reset-password')) {
    window.location.replace('/login')
  }
}

export async function apiRequest<T>(
  path: string,
  options: {
    method?: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE'
    body?: unknown
    timeoutMs?: number
  } = {}
): Promise<{ status: number, envelope: ApiEnvelope<T> }> {
  const base = resolveApiBase()
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), options.timeoutMs ?? 45000)

  const headers: Record<string, string> = {
    Accept: 'application/json'
  }
  const token = getAuthToken()
  if (token) {
    headers.Authorization = `Bearer ${token}`
  }
  if (options.body !== undefined) {
    headers['Content-Type'] = 'application/json'
  }

  try {
    const resp = await fetch(`${base}${path}`, {
      method: options.method ?? 'GET',
      headers,
      body: options.body !== undefined ? JSON.stringify(options.body) : undefined,
      signal: controller.signal
    })
    clearTimeout(timer)
    apiOnlineRef.value = true
    if (resp.status === 401) {
      handleUnauthorizedRedirect(path)
    }
    const envelope = (await resp.json()) as ApiEnvelope<T>
    return { status: resp.status, envelope }
  } catch (err) {
    clearTimeout(timer)
    apiOnlineRef.value = false
    throw err
  }
}

export async function apiDownloadText(path: string, timeoutMs = 45000): Promise<string | null> {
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

export interface UniqueCheckPayload {
  login_id?: string
  phone?: string
  email?: string
  plate_no?: string
  branch_code?: string
  company_code?: string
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
const wsListeners = new Set<(evt: NoriWsEvent) => void>()

export function markLocalSyncActivity(): void {
  wsSuppressUntil = Date.now() + 500
}

export function subscribeNoriWs(listener: (evt: NoriWsEvent) => void): () => void {
  wsListeners.add(listener)
  connectNoriRealtimeWs()
  return () => {
    wsListeners.delete(listener)
  }
}

export function connectNoriRealtimeWs(): void {
  if (!import.meta.client || wsInstance) return
  const tok = getAuthToken()
  if (!tok) return
  try {
    const httpBase = resolveApiBase()
    const wsUrl = `${httpBase.replace(/^http/i, 'ws')}/ws/chat?token=${encodeURIComponent(tok)}`
    const ws = new WebSocket(wsUrl)
    wsInstance = ws

    ws.onopen = () => {
      apiOnlineRef.value = true
    }

    ws.onmessage = (evt) => {
      try {
        const parsed = JSON.parse(String(evt.data || '{}')) as NoriWsEvent
        if (parsed.event !== 'ChatMessage' && Date.now() < wsSuppressUntil) {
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
      wsInstance = null
      if (wsListeners.size > 0 && getAuthToken()) {
        setTimeout(() => connectNoriRealtimeWs(), 5000)
      }
    }

    ws.onerror = () => {
      ws.close()
    }
  } catch {
    wsInstance = null
  }
}
