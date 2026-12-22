import { defineEventHandler, getQuery } from 'h3'
import {
  applyProxySecurityHeaders,
  checkProxyRateLimit,
  extractProxyClientIp,
  setBoundedCache
} from '../utils/proxySecurity'

type ChatLang = 'vi' | 'ja' | 'en'

export const MAX_TRANSLATE_CHARS = 1500
const MAX_CACHE_ENTRIES = 2000
const memoryCache = new Map<string, string>()

function detectLang(text: string, fallback: ChatLang = 'vi'): ChatLang {
  const t = text.trim()
  if (!t) return fallback
  if (/[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]/.test(t)) return 'ja'
  if (/[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]/i.test(t)) return 'vi'

  const tokens = t.toLowerCase().split(/[^a-z]+/).filter(Boolean)
  const enWords = new Set([
    'what', 'where', 'when', 'who', 'why', 'how', 'which', 'please', 'thank', 'thanks',
    'hello', 'hi', 'hey', 'sorry', 'your', 'my', 'you', 'we', 'they', 'this', 'that',
    'here', 'there', 'are', 'is', 'am', 'was', 'were', 'have', 'has', 'can', 'could',
    'would', 'will', 'driver', 'car', 'vehicle', 'lobby', 'gate', 'pickup', 'drop',
    'late', 'wait', 'waiting', 'arrive', 'arrived', 'coming', 'going', 'ready',
    'minute', 'minutes', 'name', 'time', 'location', 'route', 'good', 'morning'
  ])
  const viWords = new Set([
    'anh', 'chi', 'em', 'toi', 'minh', 'vang', 'da', 'nhe', 'nha', 'chua', 'roi',
    'khong', 'duoc', 'cam', 'xin', 'chao', 'sanh', 'cong', 'xe', 'don', 'tra', 'phut'
  ])
  let enHits = 0
  let viHits = 0
  for (const w of tokens) {
    if (enWords.has(w)) enHits++
    if (viWords.has(w)) viHits++
  }
  if (enHits > viHits && enHits >= 1) return 'en'
  if (viHits > enHits && viHits >= 1) return 'vi'
  return fallback
}

async function translateOne(text: string, from: ChatLang, to: ChatLang): Promise<string> {
  const clean = text.trim()
  if (!clean || from === to) return clean

  const key = `${from}:${to}:${clean}`
  const cached = memoryCache.get(key)
  if (cached) return cached

  // 1. Primary: Google GTX Neural MT (server-side, zero CORS block)
  try {
    const gtxUrl = `https://translate.googleapis.com/translate_a/single?client=gtx&sl=${encodeURIComponent(from)}&tl=${encodeURIComponent(to)}&dt=t&q=${encodeURIComponent(clean)}`
    const resp = await fetch(gtxUrl, {
      headers: { 'User-Agent': 'Mozilla/5.0 (compatible; NoriTranslator/1.0)' },
      signal: AbortSignal.timeout(3500)
    })
    if (resp.ok) {
      const json = (await resp.json()) as unknown
      if (Array.isArray(json) && Array.isArray(json[0])) {
        const parts: string[] = []
        for (const seg of json[0] as unknown[]) {
          if (Array.isArray(seg) && typeof seg[0] === 'string') {
            parts.push(seg[0])
          }
        }
        const out = parts.join('').trim()
        if (out) {
          setBoundedCache(memoryCache, key, out, MAX_CACHE_ENTRIES)
          return out
        }
      }
    }
  } catch {
    // fall through to secondary engine
  }

  // 2. Secondary: MyMemory Neural MT
  try {
    const mmUrl = `https://api.mymemory.translated.net/get?q=${encodeURIComponent(clean)}&langpair=${encodeURIComponent(`${from}|${to}`)}`
    const resp = await fetch(mmUrl, { signal: AbortSignal.timeout(3500) })
    if (resp.ok) {
      const json = (await resp.json()) as { responseData?: { translatedText?: string } }
      const out = (json?.responseData?.translatedText || '').trim()
      if (out && !out.startsWith('MYMEMORY WARNING')) {
        setBoundedCache(memoryCache, key, out, MAX_CACHE_ENTRIES)
        return out
      }
    }
  } catch {
    // fall through
  }

  return clean
}

export default defineEventHandler(async (event) => {
  const originAllowed = applyProxySecurityHeaders(event, 3600)
  if (!originAllowed) {
    event.node.res.statusCode = 403
    return { ok: false, error: 'Forbidden origin' }
  }

  if (event.method === 'OPTIONS') {
    return { ok: true }
  }

  const clientIp = extractProxyClientIp(event)
  if (!checkProxyRateLimit(clientIp, 'translate', 120)) {
    event.node.res.statusCode = 429
    return { ok: false, error: 'Too many translation requests. Please retry shortly.' }
  }

  const query = getQuery(event)
  const rawText = String(query.text || '').trim()
  if (rawText.length > MAX_TRANSLATE_CHARS) {
    event.node.res.statusCode = 413
    return { ok: false, error: `Text exceeds maximum allowed length (${MAX_TRANSLATE_CHARS} chars)` }
  }
  const rawFrom = String(query.from || 'vi').toLowerCase()
  const fallback: ChatLang = rawFrom === 'ja' ? 'ja' : rawFrom === 'en' ? 'en' : 'vi'
  const origLang = detectLang(rawText, fallback)
  const wantAll = String(query.all || '') === '1'

  if (!rawText) {
    return {
      ok: true,
      orig_lang: origLang,
      translated_text: '',
      translations: { vi: '', ja: '', en: '' }
    }
  }

  if (wantAll) {
    const [vi, ja, en] = await Promise.all([
      origLang === 'vi' ? Promise.resolve(rawText) : translateOne(rawText, origLang, 'vi'),
      origLang === 'ja' ? Promise.resolve(rawText) : translateOne(rawText, origLang, 'ja'),
      origLang === 'en' ? Promise.resolve(rawText) : translateOne(rawText, origLang, 'en')
    ])
    return {
      ok: true,
      orig_lang: origLang,
      translations: { vi, ja, en }
    }
  }

  const rawTo = String(query.to || 'vi').toLowerCase()
  const target: ChatLang = rawTo === 'ja' ? 'ja' : rawTo === 'en' ? 'en' : 'vi'
  const translated = await translateOne(rawText, origLang, target)
  return {
    ok: true,
    orig_lang: origLang,
    target_lang: target,
    translated_text: translated
  }
})
