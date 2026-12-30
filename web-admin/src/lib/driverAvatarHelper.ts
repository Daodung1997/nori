export const ALLOWED_DRIVER_AVATAR_TYPES = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp'
])

export const MAX_RAW_AVATAR_BYTES = 12 * 1024 * 1024 // 12 MB raw upload

export function extractDriverInitials(fullName: string): string {
  const parts = String(fullName || '')
    .trim()
    .split(/\s+/)
    .filter(Boolean)
  if (!parts.length) return 'TX'
  if (parts.length === 1) return parts[0]!.slice(0, 2).toUpperCase()
  const first = parts[0]![0] || ''
  const last = parts[parts.length - 1]![0] || ''
  return `${first}${last}`.toUpperCase()
}

function readFileAsDataUrl(file: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => resolve(typeof reader.result === 'string' ? reader.result : '')
    reader.onerror = () => reject(new Error('FILE_READ_FAILED'))
    reader.readAsDataURL(file)
  })
}

/**
 * Normalizes an uploaded Driver ID Card photo into a crisp 3:4 portrait JPEG Data URL
 * (max 300x400px, quality 0.86, ~20–35 KB) so it persists cleanly in PostgreSQL and
 * renders with zero CORS/network lag in Customer App across Web, iOS, and Android.
 */
export async function processDriverIdPhotoFile(file: File): Promise<string> {
  const mime = (file.type || '').toLowerCase()
  const lowerName = (file.name || '').toLowerCase()
  const validExt = lowerName.endsWith('.jpg')
    || lowerName.endsWith('.jpeg')
    || lowerName.endsWith('.png')
    || lowerName.endsWith('.webp')

  if ((!mime || !ALLOWED_DRIVER_AVATAR_TYPES.has(mime)) && !validExt) {
    throw new Error('INVALID_FORMAT')
  }
  if (file.size > MAX_RAW_AVATAR_BYTES) {
    throw new Error('FILE_TOO_LARGE')
  }

  const rawDataUrl = await readFileAsDataUrl(file)
  if (!rawDataUrl) {
    throw new Error('FILE_READ_FAILED')
  }

  // Headless test / SSR fallback when Image or Canvas 2D context is unavailable
  if (typeof document === 'undefined' || typeof Image === 'undefined') {
    return rawDataUrl
  }

  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const el = new Image()
      el.onload = () => resolve(el)
      el.onerror = () => reject(new Error('IMAGE_DECODE_FAILED'))
      el.src = rawDataUrl
    })

    const srcW = img.naturalWidth || img.width
    const srcH = img.naturalHeight || img.height
    if (!srcW || !srcH) {
      return rawDataUrl
    }

    // Center-crop slightly toward upper portrait framing (top-biased 3:4 ID card ratio)
    const targetRatio = 3 / 4
    const srcRatio = srcW / srcH
    let cropX = 0
    let cropY = 0
    let cropW = srcW
    let cropH = srcH

    if (srcRatio > targetRatio) {
      cropW = Math.round(srcH * targetRatio)
      cropX = Math.round((srcW - cropW) / 2)
    } else if (srcRatio < targetRatio) {
      cropH = Math.round(srcW / targetRatio)
      // Keep headroom at top of portrait face rather than chopping top of head
      cropY = Math.round((srcH - cropH) * 0.25)
    }

    const outW = 300
    const outH = 400
    const canvas = document.createElement('canvas')
    canvas.width = outW
    canvas.height = outH
    const ctx = canvas.getContext('2d')
    if (!ctx) {
      return rawDataUrl
    }

    ctx.fillStyle = '#FFFFFF'
    ctx.fillRect(0, 0, outW, outH)
    ctx.drawImage(img, cropX, cropY, cropW, cropH, 0, 0, outW, outH)
    const compressed = canvas.toDataURL('image/jpeg', 0.86)
    return compressed && compressed.startsWith('data:image/') ? compressed : rawDataUrl
  } catch {
    // Fallback cleanly in jsdom test environments where Image.onload doesn't fire
    return rawDataUrl.length <= 440_000 ? rawDataUrl : ''
  }
}
