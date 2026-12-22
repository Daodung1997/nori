import { defineEventHandler, getQuery, send } from 'h3'
import {
  applyProxySecurityHeaders,
  checkProxyRateLimit,
  extractProxyClientIp,
  setBoundedCache
} from '../utils/proxySecurity'

type TtsLang = 'vi' | 'ja' | 'en'

const MAX_AUDIO_CACHE_ENTRIES = 300
const audioCache = new Map<string, Uint8Array>()

function normalizeTtsLang(raw: string): TtsLang {
  const clean = raw.trim().toLowerCase()
  if (clean.startsWith('ja')) return 'ja'
  if (clean.startsWith('en')) return 'en'
  return 'vi'
}

export default defineEventHandler(async (event) => {
  const originAllowed = applyProxySecurityHeaders(event, 86400)
  if (!originAllowed) {
    event.node.res.statusCode = 403
    return { ok: false, error: 'Forbidden origin' }
  }

  if (event.method === 'OPTIONS') {
    return ''
  }

  const clientIp = extractProxyClientIp(event)
  if (!checkProxyRateLimit(clientIp, 'tts', 90)) {
    event.node.res.statusCode = 429
    return { ok: false, error: 'Too many TTS requests. Please retry shortly.' }
  }

  const query = getQuery(event)
  const rawText = String(query.text || '').trim().slice(0, 220)
  const lang = normalizeTtsLang(String(query.lang || 'vi'))
  const slow = Number(query.rate || '1') < 0.92 ? '1' : '0'

  if (!rawText) {
    event.node.res.statusCode = 400
    return { ok: false, error: 'Missing text' }
  }

  const cacheKey = `${lang}:${slow}:${rawText}`
  const cached = audioCache.get(cacheKey)
  if (cached) {
    return send(event, Buffer.from(cached), 'audio/mpeg')
  }

  try {
    const ttsUrl = `https://translate.googleapis.com/translate_tts?ie=UTF-8&client=tw-ob&tl=${encodeURIComponent(lang)}&ttsspeed=${slow === '1' ? '0.75' : '1'}&q=${encodeURIComponent(rawText)}`
    const resp = await fetch(ttsUrl, {
      headers: {
        'User-Agent': 'Mozilla/5.0 (compatible; NoriVoiceAssistant/1.0)',
        Referer: 'https://translate.google.com/'
      },
      signal: AbortSignal.timeout(4500)
    })

    if (resp.ok) {
      const buf = new Uint8Array(await resp.arrayBuffer())
      if (buf.byteLength > 128) {
        setBoundedCache(audioCache, cacheKey, buf, MAX_AUDIO_CACHE_ENTRIES)
        return send(event, Buffer.from(buf), 'audio/mpeg')
      }
    }
  } catch {
    // handled below
  }

  event.node.res.statusCode = 502
  return { ok: false, error: 'TTS upstream unavailable' }
})
