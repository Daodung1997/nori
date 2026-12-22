import { getHeader, setResponseHeaders, type H3Event } from 'h3'

interface RateBucket {
  count: number
  windowStartMs: number
}

const ipRateBuckets = new Map<string, RateBucket>()

/**
 * Checks whether an HTTP `Origin` header belongs to an authorized NORI web/mobile-web surface.
 */
export function isTrustedNoriOrigin(origin: string): boolean {
  const clean = origin.trim()
  if (!clean) return false

  const extra = (process.env.NORI_ALLOWED_ORIGINS || '')
    .split(',')
    .map(s => s.trim())
    .filter(Boolean)
  if (extra.includes(clean)) {
    return true
  }

  let parsed: URL
  try {
    parsed = new URL(clean)
  } catch {
    return false
  }

  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    return false
  }

  const host = parsed.hostname.toLowerCase()
  const port = parsed.port

  // Local development & local mobile-web preview servers (:3001, :3002, :3003)
  if (host === 'localhost' || host === '127.0.0.1' || host === '0.0.0.0') {
    return true
  }
  if (
    (port === '3001' || port === '3002' || port === '3003') &&
    (/^(10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3})$/.test(host))
  ) {
    return true
  }

  // Production / staging HTTPS deployments
  if (parsed.protocol === 'https:') {
    if (
      host.endsWith('.vercel.app') ||
      host.endsWith('.netlify.app') ||
      host.endsWith('.onrender.com') ||
      host === 'nori-car.vn' ||
      host.endsWith('.nori-car.vn')
    ) {
      return true
    }
  }

  return false
}

/**
 * Applies hardened CORS, private cache, and anti-sniffing headers to Nitro proxy endpoints.
 * Returns `false` if an explicit untrusted cross-origin `Origin` header was presented.
 */
export function applyProxySecurityHeaders(event: H3Event, maxAgeSeconds: number): boolean {
  const origin = (getHeader(event, 'origin') || '').trim()
  const headers: Record<string, string> = {
    'Access-Control-Allow-Methods': 'GET, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Cache-Control': `private, max-age=${maxAgeSeconds}`,
    'X-Content-Type-Options': 'nosniff',
    'Vary': 'Origin'
  }

  if (origin) {
    if (!isTrustedNoriOrigin(origin)) {
      setResponseHeaders(event, headers)
      return false
    }
    headers['Access-Control-Allow-Origin'] = origin
  }

  setResponseHeaders(event, headers)
  return true
}

export function extractProxyClientIp(event: H3Event): string {
  const xff = getHeader(event, 'x-forwarded-for')
  if (xff) {
    const first = xff.split(',')[0]?.trim()
    if (first && first.length <= 64) return first
  }
  const xri = getHeader(event, 'x-real-ip')?.trim()
  if (xri && xri.length <= 64) return xri
  return event.node.req.socket?.remoteAddress || 'direct'
}

/**
 * Sliding-window in-memory per-IP rate limiter for serverless proxy protection.
 */
export function checkProxyRateLimit(
  ip: string,
  bucketPrefix: string,
  maxPerMinute: number,
  nowMs: number = Date.now()
): boolean {
  const windowMs = 60_000
  if (ipRateBuckets.size > 4096) {
    for (const [k, b] of ipRateBuckets.entries()) {
      if (nowMs - b.windowStartMs >= windowMs) {
        ipRateBuckets.delete(k)
      }
    }
  }

  const key = `${bucketPrefix}:${ip}`
  const existing = ipRateBuckets.get(key)
  if (!existing || nowMs - existing.windowStartMs >= windowMs) {
    ipRateBuckets.set(key, { count: 1, windowStartMs: nowMs })
    return true
  }
  if (existing.count >= maxPerMinute) {
    return false
  }
  existing.count += 1
  return true
}

/**
 * Bounded FIFO cache insertion that evicts only the oldest entry instead of clearing the entire cache.
 */
export function setBoundedCache<V>(cache: Map<string, V>, key: string, value: V, maxEntries: number): void {
  if (cache.has(key)) {
    cache.delete(key)
  } else if (cache.size >= maxEntries) {
    const oldestKey = cache.keys().next().value
    if (oldestKey !== undefined) {
      cache.delete(oldestKey)
    }
  }
  cache.set(key, value)
}
