export type ChatLangCode = 'vi' | 'ja' | 'en'

const EN_WORDS = new Set([
  'what', 'where', 'when', 'who', 'why', 'how', 'which', 'please', 'thank', 'thanks',
  'hello', 'hi', 'hey', 'sorry', 'excuse', 'your', 'my', 'you', 'we', 'they', 'this',
  'that', 'these', 'those', 'here', 'there', 'are', 'is', 'am', 'was', 'were', 'have',
  'has', 'can', 'could', 'would', 'will', 'should', 'driver', 'car', 'vehicle', 'lobby',
  'gate', 'pickup', 'drop', 'dropoff', 'late', 'wait', 'waiting', 'arrive', 'arrived',
  'coming', 'going', 'ready', 'minute', 'minutes', 'name', 'time', 'location', 'route',
  'good', 'morning', 'afternoon', 'evening', 'yes', 'need', 'help'
])

const VI_ASCII_WORDS = new Set([
  'anh', 'chi', 'em', 'toi', 'minh', 'vang', 'da', 'nhe', 'nha', 'chua', 'roi', 'khong',
  'duoc', 'cam', 'xin', 'chao', 'sanh', 'cong', 'xe', 'don', 'tra', 'phut', 'gio', 'dang',
  'o', 'dau', 'may', 'xuong', 'len', 'nho', 'giup'
])

export function isPlaceholderTranslation(txt: string | undefined | null): boolean {
  const t = String(txt || '').trim()
  if (!t) return false
  if (
    t.startsWith('[Dịch tự động ')
    || t.startsWith('【自動翻訳')
    || t.startsWith('[Auto ')
  ) {
    return true
  }
  return /^\[[A-Z]{2}→[A-Z]{2}\]\s/.test(t)
}

export function stripPlaceholderTranslation(txt: string | undefined | null): string {
  const t = String(txt || '').trim()
  if (!t) return ''
  if (t.startsWith('【自動翻訳')) {
    const idx = t.indexOf('】')
    if (idx >= 0) return t.slice(idx + 1).trim()
  }
  if (isPlaceholderTranslation(t)) {
    const idx = t.indexOf(']')
    if (idx >= 0) return t.slice(idx + 1).trim()
  }
  return t
}

export function detectChatSourceLang(
  text: string | undefined | null,
  fallbackLang: string = 'vi'
): ChatLangCode {
  const clean = stripPlaceholderTranslation(text)
  const def: ChatLangCode = fallbackLang === 'ja' ? 'ja' : fallbackLang === 'en' ? 'en' : 'vi'
  if (!clean) return def

  if (/[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]/.test(clean)) return 'ja'
  if (/[àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ]/i.test(clean)) return 'vi'

  const tokens = clean.toLowerCase().split(/[^a-z]+/).filter(Boolean)
  if (tokens.length === 0) return def

  let enHits = 0
  let viHits = 0
  for (const w of tokens) {
    if (EN_WORDS.has(w)) enHits++
    if (VI_ASCII_WORDS.has(w)) viHits++
  }
  if (enHits > viHits && enHits >= 1) return 'en'
  if (viHits > enHits && viHits >= 1) return 'vi'
  return def
}

const inflightMap = new Map<string, Promise<string | null>>()

export async function fetchLiveChatTranslation(
  origText: string,
  fromLang: ChatLangCode,
  toLang: ChatLangCode
): Promise<string | null> {
  const clean = stripPlaceholderTranslation(origText)
  if (!clean || fromLang === toLang) return clean
  if (!/[A-Za-zÀ-ỹ\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff]/.test(clean)) return clean

  const key = `${fromLang}->${toLang}:${clean}`
  const existing = inflightMap.get(key)
  if (existing) return existing

  const task = (async (): Promise<string | null> => {
    // 1. Call Nuxt Nitro serverless neural translation proxy `/api/translate`
    try {
      const url = `/api/translate?text=${encodeURIComponent(clean)}&from=${encodeURIComponent(fromLang)}&to=${encodeURIComponent(toLang)}`
      const resp = await fetch(url, { signal: AbortSignal.timeout(4000) })
      if (resp.ok) {
        const data = (await resp.json()) as { ok?: boolean, translated_text?: string }
        const out = String(data?.translated_text || '').trim()
        if (out && !isPlaceholderTranslation(out)) {
          return out
        }
      }
    } catch {
      // fall through to direct CORS fallback
    }

    // 2. Direct CORS-enabled MyMemory fallback
    try {
      const mmUrl = `https://api.mymemory.translated.net/get?q=${encodeURIComponent(clean)}&langpair=${encodeURIComponent(`${fromLang}|${toLang}`)}`
      const resp = await fetch(mmUrl, { signal: AbortSignal.timeout(4000) })
      if (resp.ok) {
        const data = (await resp.json()) as { responseData?: { translatedText?: string } }
        const out = String(data?.responseData?.translatedText || '').trim()
        if (out && !out.startsWith('MYMEMORY WARNING') && !isPlaceholderTranslation(out)) {
          return out
        }
      }
    } catch {
      // ignore
    }

    return null
  })()

  inflightMap.set(key, task)
  try {
    return await task
  } finally {
    inflightMap.delete(key)
  }
}
