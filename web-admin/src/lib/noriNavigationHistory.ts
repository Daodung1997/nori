const POST_LOGIN_REDIRECT_STORAGE_KEY = 'nori_v02_post_login_redirect'
const LIST_STATE_STORAGE_PREFIX = 'nori_v02_list_state:'

const AUTH_AND_ROOT_PATHS = new Set<string>([
  '/',
  '/index',
  '/index.html',
  '/login',
  '/forgot-password',
  '/reset-password',
  '/scr_web_001',
  '/scr_web_002',
  '/scr_web_003'
])

let manualLogoutGuardUntilMs = 0

function hasSessionStorage(): boolean {
  return typeof window !== 'undefined' && Boolean(window.sessionStorage)
}

/**
 * Validates and normalizes an internal route target (`pathname + search + hash`) so that:
 * - external / protocol-relative / backslash open-redirect vectors are strictly rejected;
 * - auth pages (`/login`, `/forgot-password`, `/reset-password`) and `/` root redirect are excluded.
 */
export function sanitizeInternalRedirectTarget(raw: string | null | undefined): string | null {
  if (typeof raw !== 'string') return null
  const trimmed = raw.trim()
  if (!trimmed.startsWith('/') || trimmed.startsWith('//') || trimmed.startsWith('/\\')) {
    return null
  }
  if (/[\r\n\0]/.test(trimmed)) {
    return null
  }

  const qIdx = trimmed.indexOf('?')
  const hIdx = trimmed.indexOf('#')
  const cutIdx = qIdx >= 0 && hIdx >= 0
    ? Math.min(qIdx, hIdx)
    : (qIdx >= 0 ? qIdx : hIdx)
  const rawPathname = (cutIdx >= 0 ? trimmed.slice(0, cutIdx) : trimmed)
    .replace(/\/+$/, '') || '/'
  const normalizedPathname = rawPathname.replace(/\.html$/i, '').toLowerCase() || '/'

  if (AUTH_AND_ROOT_PATHS.has(normalizedPathname)) {
    return null
  }
  return trimmed
}

export function resolveCurrentBrowserLocationTarget(): string | null {
  if (typeof window === 'undefined' || !window.location) return null
  const full = `${window.location.pathname || '/'}${window.location.search || ''}${window.location.hash || ''}`
  return sanitizeInternalRedirectTarget(full)
}

export function isManualLogoutInProgress(nowMs = Date.now()): boolean {
  return nowMs < manualLogoutGuardUntilMs
}

export function rememberPostLoginRedirect(
  rawTarget?: string | null,
  nowMs = Date.now()
): string | null {
  if (isManualLogoutInProgress(nowMs)) return null
  const target = sanitizeInternalRedirectTarget(rawTarget ?? resolveCurrentBrowserLocationTarget())
  if (!target) return null
  if (hasSessionStorage()) {
    try {
      window.sessionStorage.setItem(POST_LOGIN_REDIRECT_STORAGE_KEY, target)
    } catch {
      // ignore storage quota errors
    }
  }
  return target
}

export function buildLoginRedirectLocation(
  rawTarget?: string | null,
  nowMs = Date.now()
): string {
  const target = rememberPostLoginRedirect(rawTarget, nowMs)
  if (!target) return '/login'
  return `/login?redirect=${encodeURIComponent(target)}`
}

export function peekPostLoginRedirect(routeQueryRedirect?: string | null): string | null {
  const fromQuery = sanitizeInternalRedirectTarget(routeQueryRedirect)
  if (fromQuery) return fromQuery
  if (!hasSessionStorage()) return null
  try {
    return sanitizeInternalRedirectTarget(
      window.sessionStorage.getItem(POST_LOGIN_REDIRECT_STORAGE_KEY)
    )
  } catch {
    return null
  }
}

export function clearPostLoginRedirect(): void {
  if (!hasSessionStorage()) return
  try {
    window.sessionStorage.removeItem(POST_LOGIN_REDIRECT_STORAGE_KEY)
  } catch {
    // ignore storage errors
  }
}

export function consumePostLoginRedirect(routeQueryRedirect?: string | null): string | null {
  const resolved = peekPostLoginRedirect(routeQueryRedirect)
  clearPostLoginRedirect()
  return resolved
}

export function readPersistedListRecord(listKey: string): Record<string, string> | null {
  if (!hasSessionStorage() || !listKey) return null
  try {
    const raw = window.sessionStorage.getItem(`${LIST_STATE_STORAGE_PREFIX}${listKey}`)
    if (!raw) return null
    const parsed = JSON.parse(raw) as unknown
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return null
    const clean: Record<string, string> = {}
    for (const [k, v] of Object.entries(parsed as Record<string, unknown>)) {
      if (typeof v === 'string') {
        clean[k] = v
      } else if (typeof v === 'number' || typeof v === 'boolean') {
        clean[k] = String(v)
      }
    }
    return clean
  } catch {
    return null
  }
}

export function writePersistedListRecord(
  listKey: string,
  record: Record<string, string>
): void {
  if (!hasSessionStorage() || !listKey) return
  try {
    const entries = Object.entries(record).filter(([, v]) => v !== '')
    if (!entries.length) {
      window.sessionStorage.removeItem(`${LIST_STATE_STORAGE_PREFIX}${listKey}`)
      return
    }
    window.sessionStorage.setItem(
      `${LIST_STATE_STORAGE_PREFIX}${listKey}`,
      JSON.stringify(Object.fromEntries(entries))
    )
  } catch {
    // ignore storage quota errors
  }
}

export function clearPersistedListRecord(listKey: string): void {
  if (!hasSessionStorage() || !listKey) return
  try {
    window.sessionStorage.removeItem(`${LIST_STATE_STORAGE_PREFIX}${listKey}`)
  } catch {
    // ignore storage errors
  }
}

export function clearAllPersistedListStates(): void {
  if (!hasSessionStorage()) return
  try {
    const keysToRemove: string[] = []
    for (let i = 0; i < window.sessionStorage.length; i += 1) {
      const k = window.sessionStorage.key(i)
      if (k && k.startsWith(LIST_STATE_STORAGE_PREFIX)) {
        keysToRemove.push(k)
      }
    }
    for (const k of keysToRemove) {
      window.sessionStorage.removeItem(k)
    }
  } catch {
    // ignore storage errors
  }
}

/**
 * Invoked when an operator explicitly clicks Logout so the current page is not
 * recorded as an expired-session redirect and previous operator search filters are cleared.
 */
export function markExplicitManualLogout(guardMs = 2000, nowMs = Date.now()): void {
  manualLogoutGuardUntilMs = nowMs + guardMs
  clearPostLoginRedirect()
  clearAllPersistedListStates()
}
