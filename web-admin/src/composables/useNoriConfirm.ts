import { reactive } from 'vue'

export type NoriConfirmTone = 'danger' | 'warn' | 'teal' | 'primary'

export interface NoriConfirmOptions {
  tone?: NoriConfirmTone
  badge?: string
  title?: string
  description?: string
  items?: string[]
  impactNote?: string
  confirmText?: string
  cancelText?: string
  maskSensitive?: boolean
}

interface NoriConfirmInternalState {
  open: boolean
  tone: NoriConfirmTone
  badge: string
  title: string
  description: string
  items: string[]
  impactNote: string
  confirmText: string
  cancelText: string
  maskSensitive: boolean
  privacyMasked: boolean
  auditRef: string
}

let activeResolver: ((accepted: boolean) => void) | null = null

export const noriConfirmState = reactive<NoriConfirmInternalState>({
  open: false,
  tone: 'danger',
  badge: '',
  title: '',
  description: '',
  items: [],
  impactNote: '',
  confirmText: '',
  cancelText: '',
  maskSensitive: true,
  privacyMasked: true,
  auditRef: ''
})

function generateAuditRef(): string {
  const now = new Date()
  const hh = String(now.getHours()).padStart(2, '0')
  const mm = String(now.getMinutes()).padStart(2, '0')
  const ss = String(now.getSeconds()).padStart(2, '0')
  const rand = Math.random().toString(36).slice(2, 6).toUpperCase()
  return `NR-${hh}${mm}${ss}-${rand}`
}

export function maskPrivateText(raw: string): string {
  if (!raw) return ''
  // Mask emails (e.g. dungdao@nori.vn -> du***@nori.vn)
  let out = raw.replace(/([a-zA-Z0-9._%+-]{2})[a-zA-Z0-9._%+-]*(@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,})/g, '$1***$2')
  // Mask phone numbers with 9-12 digits (e.g. 0985181903 -> 098***1903)
  out = out.replace(/\b(\d{3})\d{3,5}(\d{3})\b/g, '$1***$2')
  return out
}

export function confirmNori(options: NoriConfirmOptions = {}): Promise<boolean> {
  if (activeResolver) {
    const prev = activeResolver
    activeResolver = null
    prev(false)
  }

  const maskDefault = options.maskSensitive !== false
  noriConfirmState.tone = options.tone || 'danger'
  noriConfirmState.badge = options.badge || ''
  noriConfirmState.title = options.title || ''
  noriConfirmState.description = options.description || ''
  noriConfirmState.items = [...(options.items || [])].filter(Boolean)
  noriConfirmState.impactNote = options.impactNote || ''
  noriConfirmState.confirmText = options.confirmText || ''
  noriConfirmState.cancelText = options.cancelText || ''
  noriConfirmState.maskSensitive = maskDefault
  noriConfirmState.privacyMasked = maskDefault
  noriConfirmState.auditRef = generateAuditRef()
  noriConfirmState.open = true

  return new Promise<boolean>((resolve) => {
    activeResolver = resolve
  })
}

export function resolveNoriConfirm(accepted: boolean): void {
  noriConfirmState.open = false
  if (activeResolver) {
    const fn = activeResolver
    activeResolver = null
    fn(accepted)
  }
}

export function toggleNoriConfirmPrivacyMask(): void {
  noriConfirmState.privacyMasked = !noriConfirmState.privacyMasked
}

export function useNoriConfirm() {
  return {
    noriConfirmState,
    confirmNori,
    resolveNoriConfirm,
    toggleNoriConfirmPrivacyMask
  }
}
