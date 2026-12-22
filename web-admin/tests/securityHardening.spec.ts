import { readdirSync, readFileSync, statSync } from 'node:fs'
import { join } from 'node:path'
import { describe, expect, it } from 'vitest'
import { MAX_TRANSLATE_CHARS } from '../src/server/api/translate'
import {
  checkProxyRateLimit,
  isTrustedNoriOrigin,
  setBoundedCache
} from '../src/server/utils/proxySecurity'

function walkFiles(dir: string, ext: string, acc: string[] = []): string[] {
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry)
    const st = statSync(full)
    if (st.isDirectory()) {
      walkFiles(full, ext, acc)
    } else if (full.endsWith(ext)) {
      acc.push(full)
    }
  }
  return acc
}

describe('Security Hardening — Nitro Proxy & Frontend XSS / Component Hygiene', () => {
  it('validates trusted NORI origins and blocks untrusted third-party origins', () => {
    // Trusted local & LAN mobile-web preview origins
    expect(isTrustedNoriOrigin('http://localhost:3001')).toBe(true)
    expect(isTrustedNoriOrigin('http://127.0.0.1:3002')).toBe(true)
    expect(isTrustedNoriOrigin('http://0.0.0.0:3003')).toBe(true)
    expect(isTrustedNoriOrigin('http://192.168.1.50:3002')).toBe(true)
    expect(isTrustedNoriOrigin('http://10.0.0.18:3003')).toBe(true)

    // Trusted HTTPS production & preview domains
    expect(isTrustedNoriOrigin('https://nori-web-admin.vercel.app')).toBe(true)
    expect(isTrustedNoriOrigin('https://nori-customer.netlify.app')).toBe(true)
    expect(isTrustedNoriOrigin('https://nori-api-server.onrender.com')).toBe(true)
    expect(isTrustedNoriOrigin('https://app.nori-car.vn')).toBe(true)

    // Untrusted / malicious origins MUST be rejected
    expect(isTrustedNoriOrigin('')).toBe(false)
    expect(isTrustedNoriOrigin('https://evil-attacker.example.com')).toBe(false)
    expect(isTrustedNoriOrigin('https://vercel.app.evil.com')).toBe(false)
    expect(isTrustedNoriOrigin('http://nori-web-admin.vercel.app')).toBe(false)
    expect(isTrustedNoriOrigin('javascript:alert(1)')).toBe(false)
    expect(isTrustedNoriOrigin('http://192.168.1.50:9999')).toBe(false)
  })

  it('enforces per-IP sliding-window rate limits and resets after 60s', () => {
    const ip = '203.0.113.77'
    const t0 = 1_700_000_000_000
    expect(checkProxyRateLimit(ip, 'unit_test_rl', 3, t0)).toBe(true)
    expect(checkProxyRateLimit(ip, 'unit_test_rl', 3, t0 + 100)).toBe(true)
    expect(checkProxyRateLimit(ip, 'unit_test_rl', 3, t0 + 200)).toBe(true)
    // 4th request within same 60s window is blocked
    expect(checkProxyRateLimit(ip, 'unit_test_rl', 3, t0 + 300)).toBe(false)
    // After 60s window expires, traffic is permitted again
    expect(checkProxyRateLimit(ip, 'unit_test_rl', 3, t0 + 60_001)).toBe(true)
  })

  it('evicts only the oldest FIFO entry in bounded cache without thrashing entire cache', () => {
    const cache = new Map<string, string>()
    setBoundedCache(cache, 'k1', 'v1', 3)
    setBoundedCache(cache, 'k2', 'v2', 3)
    setBoundedCache(cache, 'k3', 'v3', 3)
    expect(cache.size).toBe(3)

    setBoundedCache(cache, 'k4', 'v4', 3)
    expect(cache.size).toBe(3)
    expect(cache.has('k1')).toBe(false)
    expect(cache.get('k2')).toBe('v2')
    expect(cache.get('k3')).toBe('v3')
    expect(cache.get('k4')).toBe('v4')
  })

  it('caps translation payload length at 1500 characters', () => {
    expect(MAX_TRANSLATE_CHARS).toBe(1500)
  })

  it('ensures zero raw v-html XSS sinks, zero window.confirm, and <= 1000 lines across all Vue SFCs', () => {
    const srcDir = join(process.cwd(), 'src')
    const vueFiles = walkFiles(srcDir, '.vue')
    expect(vueFiles.length).toBeGreaterThan(20)

    for (const file of vueFiles) {
      const content = readFileSync(file, 'utf8')
      const lineCount = content.split('\n').length
      expect(lineCount, `${file} exceeds 1000 lines (${lineCount})`).toBeLessThanOrEqual(1000)
      expect(content.includes('v-html='), `${file} contains unsafe v-html sink`).toBe(false)
      expect(content.includes('window.confirm('), `${file} uses native window.confirm`).toBe(false)
    }
  })
})
