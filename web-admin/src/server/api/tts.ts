import { defineEventHandler, getQuery, setResponseHeaders, send } from 'h3'

type TtsLang = 'vi' | 'ja' | 'en'

const audioCache = new Map<string, Uint8Array>()

function normalizeTtsLang(raw: string): TtsLang {
  const clean = raw.trim().toLowerCase()
  if (clean.startsWith('ja')) return 'ja'
  if (clean.startsWith('en')) return 'en'
  return 'vi'
}

export default defineEventHandler(async (event) => {
  setResponseHeaders(event, {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    'Cache-Control': 'public, max-age=86400'
  })

  if (event.method === 'OPTIONS') {
    return ''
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
        if (audioCache.size > 300) audioCache.clear()
        audioCache.set(cacheKey, buf)
        return send(event, Buffer.from(buf), 'audio/mpeg')
      }
    }
  } catch {
    // handled below
  }

  event.node.res.statusCode = 502
  return { ok: false, error: 'TTS upstream unavailable' }
})
