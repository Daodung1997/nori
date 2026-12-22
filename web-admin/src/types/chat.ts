import type { ChatRoomType } from '~/types/nori'
import { getAuthToken, resolveApiBase } from '~/lib/noriApi'

export interface ChatRoomDto {
  id: string
  room_type: string
  booking_id?: string | null
  booking_no: string
  perspective_title: string
  title_vi: string
  title_ja: string
  title_en: string
  sub_vi: string
  sub_ja: string
  sub_en: string
  customer_label: string
  driver_label: string
  unread_count?: number
  last_message_vi: string
  last_message_ja: string
  last_message_en: string
  last_message_time: string
}

export interface ChatAttachmentDto {
  id: string
  file_name: string
  file_ext: string
  content_type: string
  category: 'IMAGE' | 'EXCEL' | 'WORD' | 'PDF' | string
  size_bytes: number
  storage_backend: string
  s3_bucket?: string
  s3_key: string
  download_path: string
  preview_path?: string | null
  is_heic: boolean
  is_expired_deleted: boolean
  expires_at: string
}

export interface ChatMessageDto {
  id: string
  room_id: string
  sender_role: 'ADMIN' | 'DRV' | 'CUS' | string
  sender_name: string
  is_own_message: boolean
  orig_lang: string
  orig_text: string
  display_text: string
  translations: Record<string, string>
  attachment?: ChatAttachmentDto | null
  time: string
  created_at?: string
  read_by_admin_at?: string | null
  read_by_admin_time?: string | null
  read_by_cus_at?: string | null
  read_by_cus_time?: string | null
  read_by_drv_at?: string | null
  read_by_drv_time?: string | null
}

export interface AdminLightboxImageItem {
  id: string
  fileName: string
  sizeBytes: number
  isHeic: boolean
  previewUrl: string
  downloadUrl: string
}

export type PromptCategory = 'pickup' | 'time' | 'location' | 'dropoff' | 'eta'

export interface AdminQuickPromptDef {
  cat: PromptCategory
  rooms: Array<'trip_group' | 'cus_admin' | 'drv_admin'>
  vi: string
  ja: string
  en: string
}

export const AUTO_ATTACHMENT_PREFIXES = [
  '📎 Đã gửi tệp:',
  '📎 ファイルを送信:',
  '📎 Sent file:',
  '📷 Đã gửi ảnh:',
  '📷 画像を送信:',
  '📷 Sent image:',
  '📊 Đã gửi file Excel:',
  '📊 Excelファイルを送信:',
  '📊 Sent Excel file:',
  '📝 Đã gửi file Word:',
  '📝 Wordファイルを送信:',
  '📝 Sent Word file:',
  '📕 Đã gửi file PDF:',
  '📕 PDFファイルを送信:',
  '📕 Sent PDF file:'
]

export function isAutoAttachmentText(raw?: string): boolean {
  const t = String(raw || '').trim()
  if (!t) return true
  return AUTO_ATTACHMENT_PREFIXES.some(p => t.startsWith(p))
}

export function shouldShowBubbleCaption(m: ChatMessageDto): boolean {
  if (!m.attachment) return true
  return !isAutoAttachmentText(m.orig_text)
}

export function formatFileSize(bytes: number): string {
  const b = Number(bytes || 0)
  if (b < 1024) return `${b} B`
  if (b < 1024 * 1024) return `${(b / 1024).toFixed(1)} KB`
  return `${(b / (1024 * 1024)).toFixed(2)} MB`
}

export function attachmentBadgeColor(category: string): string {
  switch (String(category || '').toUpperCase()) {
    case 'EXCEL': return 'bg-emerald-600'
    case 'WORD': return 'bg-blue-600'
    case 'PDF': return 'bg-rose-600'
    default: return 'bg-violet-600'
  }
}

export function buildAttachmentUrl(relPath: string): string {
  const base = resolveApiBase()
  const tok = getAuthToken() || ''
  const sep = relPath.includes('?') ? '&' : '?'
  return `${base}${relPath}${tok ? `${sep}token=${encodeURIComponent(tok)}` : ''}`
}

export function buildAttachmentDownloadUrl(relPath: string): string {
  const url = buildAttachmentUrl(relPath)
  const sep = url.includes('?') ? '&' : '?'
  return `${url}${sep}download=1`
}

export function normRoomType(rt: string): ChatRoomType {
  const u = (rt || '').toUpperCase()
  if (u === 'CUS_ADMIN') return 'cus_admin'
  if (u === 'DRV_ADMIN') return 'drv_admin'
  return 'trip_group'
}

export function isAdminMsg(m: ChatMessageDto): boolean {
  return m.sender_role === 'ADMIN' || m.is_own_message
}

export function parseMsgEpochMs(rawTs?: string): number | null {
  const s = String(rawTs || '').trim()
  if (!s) return null
  const normalized = /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(s)
    ? `${s.replace(' ', 'T')}Z`
    : s
  const ms = Date.parse(normalized)
  return Number.isFinite(ms) ? ms : null
}

export function sortChatMessages(list: ChatMessageDto[]): ChatMessageDto[] {
  return list
    .map((m, idx) => ({ m, idx, ts: parseMsgEpochMs(m.created_at) }))
    .sort((a, b) => {
      if (a.ts !== null && b.ts !== null && a.ts !== b.ts) {
        return a.ts - b.ts
      }
      return a.idx - b.idx
    })
    .map(item => item.m)
}

export function formatNowVnHhMm(isoTs?: string): string {
  try {
    const dt = isoTs ? new Date(isoTs) : new Date()
    const vnFmt = new Intl.DateTimeFormat('en-GB', {
      timeZone: 'Asia/Ho_Chi_Minh',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false
    })
    const todayParts = vnFmt.formatToParts(new Date())
    const msgParts = vnFmt.formatToParts(dt)
    const getPart = (parts: Intl.DateTimeFormatPart[], type: string) =>
      parts.find(p => p.type === type)?.value || ''
    const sameDay =
      getPart(todayParts, 'year') === getPart(msgParts, 'year')
      && getPart(todayParts, 'month') === getPart(msgParts, 'month')
      && getPart(todayParts, 'day') === getPart(msgParts, 'day')
    const hhmm = `${getPart(msgParts, 'hour')}:${getPart(msgParts, 'minute')}`
    return sameDay
      ? hhmm
      : `${getPart(msgParts, 'day')}/${getPart(msgParts, 'month')} ${hhmm}`
  } catch {
    return ''
  }
}

export function extractGpsInfo(text: string): { url: string, coords: string } | null {
  const m = String(text || '').match(/https?:\/\/(?:www\.)?maps\.google\.com\/\?q=([-0-9.]+),([-0-9.]+)\S*|https?:\/\/(?:www\.)?google\.com\/maps\S*/i)
  if (!m) return null
  const coords = m[1] && m[2] ? `${m[1]}, ${m[2]}` : ''
  return { url: m[0], coords }
}

export function resolveBrowserGps(): Promise<{ lat: number, lng: number }> {
  return new Promise((resolve) => {
    if (typeof window === 'undefined' || typeof navigator === 'undefined' || !navigator.geolocation) {
      resolve({ lat: 21.0285, lng: 105.8542 })
      return
    }
    let settled = false
    const timer = setTimeout(() => {
      if (!settled) {
        settled = true
        resolve({ lat: 21.0285, lng: 105.8542 })
      }
    }, 3500)
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        if (!settled) {
          settled = true
          clearTimeout(timer)
          resolve({
            lat: pos.coords.latitude,
            lng: pos.coords.longitude
          })
        }
      },
      () => {
        if (!settled) {
          settled = true
          clearTimeout(timer)
          resolve({ lat: 21.0285, lng: 105.8542 })
        }
      },
      { enableHighAccuracy: true, timeout: 3200, maximumAge: 30000 }
    )
  })
}

export function readFileAsBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => {
      const res = String(reader.result || '')
      const commaIdx = res.indexOf(',')
      resolve(commaIdx >= 0 ? res.slice(commaIdx + 1) : res)
    }
    reader.onerror = () => reject(new Error('read_failed'))
    reader.readAsDataURL(file)
  })
}
