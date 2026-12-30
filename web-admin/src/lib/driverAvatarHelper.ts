import { apiRequest, buildQuery, resolveApiBase } from '~/lib/noriApi'

export const ALLOWED_DRIVER_AVATAR_TYPES = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp'
])

export const MAX_RAW_AVATAR_BYTES = 12 * 1024 * 1024 // 12 MB raw upload

export interface DriverAvatarS3UploadDto {
  avatar_url: string
  avatar_path?: string
  file_name?: string
  s3_uri?: string
  s3_bucket?: string
  s3_key?: string
  storage_backend?: string
  content_type?: string
  size_bytes?: number
}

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

/**
 * Resolves a stored driver `avatar_url` (S3-backed `/api/v1/drivers/avatars/...`,
 * full local/Render URL, or legacy `data:image/...`) to a renderable `<img src>`
 * targeting the active API server (`localhost:8088` on local, Render on production).
 */
export function resolveDriverAvatarSrc(rawUrl?: string | null): string {
  const trimmed = String(rawUrl || '').trim()
  if (!trimmed) return ''
  if (trimmed.startsWith('data:image/') || trimmed.startsWith('blob:')) {
    return trimmed
  }

  for (const marker of ['/api/v1/drivers/avatars/', '/drivers/avatars/']) {
    const idx = trimmed.indexOf(marker)
    if (idx >= 0) {
      const filePart = trimmed.slice(idx + marker.length)
      const base = resolveApiBase().replace(/\/+$/, '')
      return `${base}/drivers/avatars/${filePart}`
    }
  }

  if (trimmed.startsWith('/api/v1/')) {
    const base = resolveApiBase().replace(/\/+$/, '')
    return `${base}${trimmed.slice('/api/v1'.length)}`
  }
  if (trimmed.startsWith('/releases/')) {
    const base = resolveApiBase().replace(/\/api\/v1\/?$/, '')
    return `${base}${trimmed}`
  }
  if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) {
    return trimmed
  }
  return ''
}

export function isS3BackedDriverAvatarUrl(rawUrl?: string | null): boolean {
  const trimmed = String(rawUrl || '').trim()
  if (!trimmed || trimmed.startsWith('data:image/')) return false
  return trimmed.includes('/drivers/avatars/') || trimmed.startsWith('https://') || trimmed.startsWith('http://')
}

function validateDriverAvatarInputFile(file: File): void {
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
}

function readFileAsDataUrl(file: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => resolve(typeof reader.result === 'string' ? reader.result : '')
    reader.onerror = () => reject(new Error('FILE_READ_FAILED'))
    reader.readAsDataURL(file)
  })
}

function dataUrlToBlob(dataUrl: string): Blob | null {
  const commaIdx = dataUrl.indexOf(',')
  if (commaIdx <= 0) return null
  const meta = dataUrl.slice(0, commaIdx)
  const mimeMatch = meta.match(/^data:([^;]+);base64$/i)
  const mime = mimeMatch?.[1] || 'image/jpeg'
  try {
    const bin = atob(dataUrl.slice(commaIdx + 1))
    const bytes = new Uint8Array(bin.length)
    for (let i = 0; i < bin.length; i += 1) {
      bytes[i] = bin.charCodeAt(i)
    }
    return new Blob([bytes], { type: mime })
  } catch {
    return null
  }
}

/**
 * Normalizes an uploaded Driver ID Card photo into a crisp 3:4 portrait JPEG Data URL
 * (max 360x480px, quality 0.88).
 */
export async function processDriverIdPhotoFile(file: File): Promise<string> {
  validateDriverAvatarInputFile(file)

  const rawDataUrl = await readFileAsDataUrl(file)
  if (!rawDataUrl) {
    throw new Error('FILE_READ_FAILED')
  }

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
      cropY = Math.round((srcH - cropH) * 0.25)
    }

    const outW = 360
    const outH = 480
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
    const compressed = canvas.toDataURL('image/jpeg', 0.88)
    return compressed && compressed.startsWith('data:image/') ? compressed : rawDataUrl
  } catch {
    return rawDataUrl.length <= 440_000 ? rawDataUrl : ''
  }
}

/**
 * Frames the selected Driver ID portrait to 3:4, uploads the binary file to S3 via
 * `POST /api/v1/drivers/avatar-upload`, and returns the saved S3-backed avatar link.
 */
export async function uploadDriverIdPhotoToS3(
  file: File,
  driverId?: string | null
): Promise<DriverAvatarS3UploadDto> {
  validateDriverAvatarInputFile(file)

  let uploadFile: File = file
  try {
    const processedDataUrl = await processDriverIdPhotoFile(file)
    if (processedDataUrl && processedDataUrl.startsWith('data:image/')) {
      const blob = dataUrlToBlob(processedDataUrl)
      if (blob && blob.size > 0) {
        const ext = blob.type === 'image/png' ? 'png' : blob.type === 'image/webp' ? 'webp' : 'jpg'
        const baseStem = (file.name || 'driver-id').replace(/\.[^.]+$/, '') || 'driver-id'
        uploadFile = new File([blob], `${baseStem}.${ext}`, { type: blob.type })
      }
    }
  } catch {
    // Keep validated original file if canvas crop unavailable (e.g. headless test runner)
  }

  const formData = new FormData()
  formData.append('file', uploadFile, uploadFile.name || 'driver-avatar.jpg')
  const trimmedDrvId = String(driverId || '').trim()
  if (trimmedDrvId) {
    formData.append('driver_id', trimmedDrvId)
  }

  const qs = buildQuery({ driver_id: trimmedDrvId || undefined })
  const { status, envelope } = await apiRequest<DriverAvatarS3UploadDto>(
    `/drivers/avatar-upload${qs}`,
    {
      method: 'POST',
      body: formData,
      timeoutMs: 30000
    }
  )
  if (status !== 200 || !envelope.ok || !envelope.data?.avatar_url) {
    throw new Error(envelope.detail || envelope.code || 'UPLOAD_FAILED')
  }
  return envelope.data
}
