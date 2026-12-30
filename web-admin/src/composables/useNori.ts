import { onBeforeUnmount, onMounted, ref } from 'vue'
import type {
  LeaveSession,
  LeaveType,
  LicenseClass,
  NoriLang,
  ToastItem,
  ToastOptions,
  ToastType,
  UserRole
} from '~/types/nori'
import {
  EN_FALLBACK_MAP,
  SPEC_MESSAGES
} from '~/data/noriSpec'
import {
  apiOnlineRef,
  apiRequest,
  authAccountRef,
  getAuthToken,
  loadStoredLang,
  loadStoredSeniorMode,
  logoutSessionRemote,
  restoreAuthSession,
  saveStoredLang,
  saveStoredSeniorMode,
  setAuthSession,
  subscribeNoriWs,
  type ApiAuthAccount,
  type NoriWsEvent
} from '~/lib/noriApi'

export const LANG_SKILLS = [
  { code: 'VI', flag: '🇻🇳', vi: 'Tiếng Việt', ja: 'ベトナム語', en: 'Vietnamese' },
  { code: 'JA', flag: '🇯🇵', vi: 'Tiếng Nhật', ja: '日本語', en: 'Japanese' },
  { code: 'EN', flag: '🇬🇧', vi: 'Tiếng Anh', ja: '英語', en: 'English' }
] as const

export const WEEKDAYS_META = [
  { key: 'mon', vi: 'T2', ja: '月', en: 'Mon' },
  { key: 'tue', vi: 'T3', ja: '火', en: 'Tue' },
  { key: 'wed', vi: 'T4', ja: '水', en: 'Wed' },
  { key: 'thu', vi: 'T5', ja: '木', en: 'Thu' },
  { key: 'fri', vi: 'T6', ja: '金', en: 'Fri' },
  { key: 'sat', vi: 'T7', ja: '土', en: 'Sat' },
  { key: 'sun', vi: 'CN', ja: '日', en: 'Sun' }
] as const

const LIC_RANK: Record<LicenseClass, number> = { B2: 1, C: 2, D: 3, D2: 4, E: 5 }

/**
 * Returns the live current calendar date in Vietnam timezone (`Asia/Ho_Chi_Minh`, `UTC+7`) as `YYYY-MM-DD`.
 */
export function getRealTodayIso(): string {
  try {
    const parts = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Asia/Ho_Chi_Minh',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit'
    }).formatToParts(new Date())
    const y = parts.find(p => p.type === 'year')?.value
    const m = parts.find(p => p.type === 'month')?.value
    const d = parts.find(p => p.type === 'day')?.value
    if (y && m && d) return `${y}-${m}-${d}`
  } catch {
    // fallback below
  }
  const vnNow = new Date(Date.now() + 7 * 3600 * 1000)
  return vnNow.toISOString().slice(0, 10)
}

export function addDaysIso(iso: string, days: number): string {
  const base = iso || getRealTodayIso()
  const dt = new Date(base + 'T00:00:00Z')
  dt.setUTCDate(dt.getUTCDate() + (Number(days) || 0))
  return dt.toISOString().slice(0, 10)
}

const MAX_VISIBLE_TOASTS = 3
let initialized = false
const langRef = ref<NoriLang>('vi')
const seniorModeRef = ref<boolean>(false)
const toastsRef = ref<ToastItem[]>([])
const toastTimers = new Map<number, { timer: ReturnType<typeof setTimeout> | null, startedAt: number, durationMs: number }>()
let toastsPaused = false
let toastSeq = 1

function defaultToastDurationMs(type: ToastType): number {
  if (type === 'Warning') return 8500
  if (type === 'Error') return 9500
  return 4200
}

function clearToastTimer(id: number): void {
  const entry = toastTimers.get(id)
  if (entry?.timer) clearTimeout(entry.timer)
  toastTimers.delete(id)
}

function scheduleToastDismiss(id: number, durationMs: number, onExpire: (toastId: number) => void): void {
  clearToastTimer(id)
  if (durationMs <= 0) return
  if (toastsPaused) {
    toastTimers.set(id, { timer: null, startedAt: Date.now(), durationMs })
    return
  }
  const timer = setTimeout(() => {
    toastTimers.delete(id)
    onExpire(id)
  }, durationMs)
  toastTimers.set(id, { timer, startedAt: Date.now(), durationMs })
}

function applyDomSeniorMode(enabled: boolean): void {
  if (typeof document === 'undefined') return
  document.documentElement.classList.toggle('nr-senior-ui', enabled)
}

function ensureInitialized(): void {
  if (initialized || !import.meta.client) return
  initialized = true
  restoreAuthSession()
  langRef.value = authAccountRef.value?.ui_lang || loadStoredLang()
  const storedSenior = loadStoredSeniorMode()
  const accSenior = Boolean(authAccountRef.value?.senior_ui_mode)
  seniorModeRef.value = storedSenior || accSenior
  document.documentElement.lang = langRef.value
  applyDomSeniorMode(seniorModeRef.value)
}

export function onNoriRealtime(
  collections: string[],
  onRefresh: (evt: NoriWsEvent) => void
): void {
  let unsub: (() => void) | null = null
  onMounted(() => {
    unsub = subscribeNoriWs((evt) => {
      if (evt.event === 'DatabaseReset' || evt.event === 'WsReconnected') {
        onRefresh(evt)
        return
      }
      if (evt.event === 'NotificationCreated' && collections.includes('notifications')) {
        onRefresh(evt)
        return
      }
      if (evt.event === 'MorningAlertCreated' && collections.includes('morning_alerts')) {
        onRefresh(evt)
        return
      }
      if ((evt.event === 'ChatMessage' || evt.event === 'ChatRoomRead') && collections.includes('chat')) {
        onRefresh(evt)
        return
      }
      if (
        evt.event === 'StateSynced'
        && evt.collection
        && (evt.collection === 'all' || collections.includes(evt.collection))
      ) {
        onRefresh(evt)
      }
    })
  })
  onBeforeUnmount(() => {
    if (unsub) unsub()
  })
}

export function useNori() {
  ensureInitialized()

  const bi = (vi: string, ja: string, en?: string): string => {
    const l = langRef.value
    if (l === 'ja') return ja
    if (l === 'en') return en || EN_FALLBACK_MAP[vi] || vi
    return vi
  }

  const tri = (obj: object | null | undefined, field: string): string => {
    if (!obj) return ''
    const rec = obj as Record<string, unknown>
    const vi = String(rec[`${field}_vi`] ?? rec[field] ?? '')
    const ja = String(rec[`${field}_ja`] ?? vi)
    const en = String(rec[`${field}_en`] ?? EN_FALLBACK_MAP[vi] ?? vi)
    return bi(vi, ja, en)
  }

  const vnd = (n: number | string | null | undefined): string => {
    return Math.round(Number(n) || 0).toLocaleString('vi-VN') + ' ₫'
  }

  const shortDate = (iso: string | null | undefined): string => {
    if (!iso) return ''
    return iso.length >= 10 ? `${iso.slice(5, 7)}/${iso.slice(8, 10)}` : iso
  }

  const msgText = (id: string, fieldArg?: string | [string, string, string]): string => {
    const m = SPEC_MESSAGES[id]
    if (!m) return id
    const l = langRef.value
    let txt = l === 'ja' ? m.jp : l === 'en' ? (m.en || m.vi) : m.vi
    if (id === 'MSG-COM-E02') {
      const f = Array.isArray(fieldArg)
        ? bi(fieldArg[0], fieldArg[1] || fieldArg[0], fieldArg[2] || fieldArg[0])
        : (fieldArg || bi('thông tin bắt buộc', '必須項目', 'required fields'))
      txt = txt.replace(/\[Tên trường\]|\[項目名\]|\[Field name\]/g, f)
    }
    return txt
  }

  const removeToast = (id: number) => {
    clearToastTimer(id)
    toastsRef.value = toastsRef.value.filter(t => t.id !== id)
  }

  const clearAllToasts = () => {
    for (const id of Array.from(toastTimers.keys())) {
      clearToastTimer(id)
    }
    toastsRef.value = []
  }

  const pauseToasts = () => {
    if (toastsPaused) return
    toastsPaused = true
    const now = Date.now()
    for (const [id, entry] of toastTimers.entries()) {
      if (entry.timer) clearTimeout(entry.timer)
      const elapsed = Math.max(0, now - entry.startedAt)
      const left = Math.max(1800, entry.durationMs - elapsed)
      toastTimers.set(id, { timer: null, startedAt: now, durationMs: left })
    }
  }

  const resumeToasts = () => {
    if (!toastsPaused) return
    toastsPaused = false
    for (const [id, entry] of Array.from(toastTimers.entries())) {
      scheduleToastDismiss(id, entry.durationMs, removeToast)
    }
  }

  const toast = (
    msgIdOrText: string,
    forceType?: ToastType,
    fieldArg?: string | [string, string, string],
    options?: ToastOptions
  ) => {
    const specMsg = SPEC_MESSAGES[msgIdOrText]
    const text = specMsg ? msgText(msgIdOrText, fieldArg) : msgIdOrText
    const type: ToastType = forceType || (specMsg ? specMsg.type : 'Info')
    const durationMs = options?.durationMs ?? defaultToastDurationMs(type)
    const groupKey = options?.groupKey || ''

    // Coalesce into existing toast if same groupKey or exact duplicate message text
    const existingIdx = toastsRef.value.findIndex(t =>
      groupKey ? t.groupKey === groupKey : (t.type === type && t.text === text && !t.groupKey)
    )

    if (existingIdx >= 0) {
      const prev = toastsRef.value[existingIdx]!
      const nextCount = (prev.count || 1) + 1
      const seenSubIds = [...(prev.seenSubIds || [])]
      let subItems = [...(prev.subItems || [])]
      if (options?.subItem) {
        const sid = options.subItem.id || options.subItem.label
        if (!seenSubIds.includes(sid)) seenSubIds.push(sid)
        subItems = [
          options.subItem,
          ...subItems.filter(s => (s.id || s.label) !== sid)
        ].slice(0, 3)
      }
      const updated: ToastItem = {
        ...prev,
        type,
        text,
        title: options?.title ?? prev.title,
        count: nextCount,
        seenSubIds,
        totalUnique: seenSubIds.length > 0 ? seenSubIds.length : nextCount,
        subItems,
        actionLabel: options?.actionLabel ?? prev.actionLabel,
        onAction: options?.onAction ?? prev.onAction,
        secondaryActionLabel: options?.secondaryActionLabel ?? prev.secondaryActionLabel,
        onSecondaryAction: options?.onSecondaryAction ?? prev.onSecondaryAction
      }
      const copy = [...toastsRef.value]
      copy.splice(existingIdx, 1)
      copy.push(updated)
      toastsRef.value = copy
      scheduleToastDismiss(updated.id, durationMs, removeToast)
      return
    }

    const id = toastSeq++
    const initSub = options?.subItem
    const initSeen = initSub ? [initSub.id || initSub.label] : []
    const nextItem: ToastItem = {
      id,
      text,
      type,
      groupKey: groupKey || undefined,
      title: options?.title,
      count: 1,
      seenSubIds: initSeen,
      totalUnique: initSeen.length || 1,
      subItems: initSub ? [initSub] : undefined,
      actionLabel: options?.actionLabel,
      onAction: options?.onAction,
      secondaryActionLabel: options?.secondaryActionLabel,
      onSecondaryAction: options?.onSecondaryAction
    }

    while (toastsRef.value.length >= MAX_VISIBLE_TOASTS) {
      const oldest = toastsRef.value[0]
      if (!oldest) break
      removeToast(oldest.id)
    }

    toastsRef.value.push(nextItem)
    scheduleToastDismiss(id, durationMs, removeToast)
  }

  const setLang = (nextLang: NoriLang, silent = false) => {
    if (!['vi', 'ja', 'en'].includes(nextLang)) return
    langRef.value = nextLang
    saveStoredLang(nextLang)
    if (authAccountRef.value) {
      authAccountRef.value = { ...authAccountRef.value, ui_lang: nextLang }
      setAuthSession(getAuthToken(), authAccountRef.value)
    }
    if (import.meta.client) {
      document.documentElement.lang = nextLang
      if (getAuthToken()) {
        void apiRequest('/auth/settings', {
          method: 'PATCH',
          body: { ui_lang: nextLang }
        }).catch(() => {})
      }
    }
    if (!silent) {
      toast('MSG-COM-S02', 'Success')
    }
  }

  const setSeniorMode = (enabled: boolean, silent = false) => {
    seniorModeRef.value = enabled
    saveStoredSeniorMode(enabled)
    applyDomSeniorMode(enabled)
    if (authAccountRef.value) {
      authAccountRef.value = { ...authAccountRef.value, senior_ui_mode: enabled }
      setAuthSession(getAuthToken(), authAccountRef.value)
    }
    if (import.meta.client && getAuthToken()) {
      void apiRequest('/auth/settings', {
        method: 'PATCH',
        body: { senior_ui_mode: enabled }
      }).catch(() => {})
    }
    if (!silent) {
      toast(
        enabled
          ? bi(
              '👓 Đã bật Chế độ Người lớn tuổi (Menu & nút bấm cỡ lớn dễ thao tác)',
              '👓 シニア向け大文字・大ボタンUIモードを有効にしました',
              '👓 Senior-Friendly Large Menu & Button UI Mode enabled'
            )
          : bi(
              'Đã chuyển về giao diện kích thước tiêu chuẩn',
              '標準サイズUIに戻しました',
              'Switched back to standard UI size'
            ),
        'Success'
      )
    }
  }

  const loginWebApi = async (
    loginId: string,
    password: string
  ): Promise<{ ok: boolean, errorMsg?: string }> => {
    try {
      const { status, envelope } = await apiRequest<{
        token: string
        refresh_token?: string
        expires_in?: number
        login_day_vn?: string
        daily_expires_at?: string
        account: ApiAuthAccount
      }>('/auth/web/login', {
        method: 'POST',
        body: { login_id: loginId, password }
      })
      if (status === 200 && envelope.ok && envelope.data) {
        setAuthSession(
          envelope.data.token,
          envelope.data.account,
          envelope.data.refresh_token ?? null,
          envelope.data.login_day_vn ?? null
        )
        if (envelope.data.account.ui_lang) {
          langRef.value = envelope.data.account.ui_lang
          saveStoredLang(envelope.data.account.ui_lang)
        }
        if (typeof envelope.data.account.senior_ui_mode === 'boolean') {
          seniorModeRef.value = envelope.data.account.senior_ui_mode
          saveStoredSeniorMode(envelope.data.account.senior_ui_mode)
          applyDomSeniorMode(envelope.data.account.senior_ui_mode)
        }
        return { ok: true }
      }
      const errCode = envelope.code || 'MSG-AUTH-E01'
      return { ok: false, errorMsg: envelope.message?.[langRef.value] || msgText(errCode) }
    } catch {
      return {
        ok: false,
        errorMsg: bi(
          'Không thể kết nối máy chủ API. Vui lòng thử lại.',
          'APIサーバーに接続できません。再試行してください。',
          'Unable to connect to API server. Please try again.'
        )
      }
    }
  }

  const logoutWeb = (): void => {
    void logoutSessionRemote()
  }

  const fetchMeApi = async (): Promise<ApiAuthAccount | null> => {
    if (!getAuthToken()) return null
    try {
      const { status, envelope } = await apiRequest<ApiAuthAccount>('/auth/me')
      if (status === 200 && envelope.ok && envelope.data) {
        setAuthSession(getAuthToken(), envelope.data)
        return envelope.data
      }
    } catch {
      // ignore
    }
    return authAccountRef.value
  }

  const updateSettingsApi = async (opts: {
    email?: string
    ui_lang?: NoriLang
    senior_ui_mode?: boolean
  }): Promise<{ ok: boolean, errorMsg?: string }> => {
    try {
      const { status, envelope } = await apiRequest('/auth/settings', {
        method: 'PATCH',
        body: opts
      })
      if (status === 200 && envelope.ok) {
        if (typeof opts.senior_ui_mode === 'boolean') {
          seniorModeRef.value = opts.senior_ui_mode
          saveStoredSeniorMode(opts.senior_ui_mode)
          applyDomSeniorMode(opts.senior_ui_mode)
        }
        if (authAccountRef.value) {
          authAccountRef.value = {
            ...authAccountRef.value,
            email: opts.email ?? authAccountRef.value.email,
            ui_lang: opts.ui_lang ?? authAccountRef.value.ui_lang,
            senior_ui_mode: opts.senior_ui_mode ?? authAccountRef.value.senior_ui_mode
          }
          setAuthSession(getAuthToken(), authAccountRef.value)
        }
        return { ok: true }
      }
      const code = envelope.code || 'MSG-WEB-E06'
      return { ok: false, errorMsg: envelope.message?.[langRef.value] || msgText(code) }
    } catch {
      return { ok: false, errorMsg: msgText('MSG-COM-E01') }
    }
  }

  const requestOtpApi = async (
    email: string,
    purpose: 'RESET_PW' | 'CHANGE_PW' = 'RESET_PW'
  ): Promise<{ ok: boolean, otpPreview?: string, errorMsg?: string }> => {
    try {
      const { status, envelope } = await apiRequest<{
        dev_otp_preview?: string
      }>('/auth/otp/request', {
        method: 'POST',
        body: { email, purpose, ui_lang: langRef.value }
      })
      if (status === 200 && envelope.ok) {
        return { ok: true, otpPreview: envelope.data?.dev_otp_preview }
      }
      const code = envelope.code || 'MSG-AUTH-E01'
      return { ok: false, errorMsg: envelope.message?.[langRef.value] || msgText(code) }
    } catch {
      return {
        ok: false,
        errorMsg: bi(
          'Không thể kết nối máy chủ API.',
          'APIサーバーに接続できません。',
          'Unable to connect to API server.'
        )
      }
    }
  }

  const resetPasswordApi = async (opts: {
    email: string
    otpCode: string
    newPassword: string
    confirmPassword: string
    purpose?: 'RESET_PW' | 'CHANGE_PW'
  }): Promise<{ ok: boolean, errorMsg?: string }> => {
    try {
      const { status, envelope } = await apiRequest('/auth/password/reset', {
        method: 'POST',
        body: {
          email: opts.email,
          otp_code: opts.otpCode,
          new_password: opts.newPassword,
          confirm_password: opts.confirmPassword,
          purpose: opts.purpose || 'RESET_PW'
        }
      })
      if (status === 200 && envelope.ok) {
        return { ok: true }
      }
      const code = envelope.code || 'MSG-AUTH-E04'
      return { ok: false, errorMsg: envelope.message?.[langRef.value] || msgText(code) }
    } catch {
      return {
        ok: false,
        errorMsg: bi(
          'Không thể kết nối máy chủ API.',
          'APIサーバーに接続できません。',
          'Unable to connect to API server.'
        )
      }
    }
  }

  const branchName = (
    code: string,
    branchList?: Array<{ code: string, name_vi?: string, name_ja?: string, name_en?: string }>
  ): string => {
    if (branchList?.length) {
      const hit = branchList.find(b => b.code.toUpperCase() === String(code || '').toUpperCase())
      if (hit) return tri(hit, 'name') || hit.code
    }
    if (code === 'HP') return bi('Chi nhánh Hải Phòng', 'ハイフォン拠点', 'Hai Phong Branch')
    if (code === 'JS') return bi('Đội xe Bus trường Nhật', '日本人学校バスチーム', 'Japanese School Bus Team')
    if (code === 'HN') return bi('Chi nhánh Hà Nội', 'ハノイ拠点', 'Hanoi Branch')
    return code || bi('Chi nhánh Hà Nội', 'ハノイ拠点', 'Hanoi Branch')
  }

  const canDrive = (driverLic: LicenseClass | string, vehicleMinLic: LicenseClass | string): boolean => {
    const dl = (LIC_RANK[driverLic as LicenseClass] || 1)
    const vl = (LIC_RANK[vehicleMinLic as LicenseClass] || 1)
    return dl >= vl
  }

  const leaveTypeLabel = (t: LeaveType | string): string => {
    const norm = String(t || '').toLowerCase()
    if (norm === 'sick') return bi('Nghỉ ốm', '病欠', 'Sick Leave')
    if (norm === 'personal') return bi('Việc riêng', '私用休暇', 'Personal')
    if (norm === 'comp') return bi('Nghỉ bù', '代休', 'Comp Off')
    return bi('Phép năm', '有給休暇', 'Annual Leave')
  }

  const leaveSessionLabel = (s: LeaveSession | string): string => {
    const norm = String(s || '').toLowerCase()
    if (norm === 'am') return bi('Sáng', '午前', 'AM')
    if (norm === 'pm') return bi('Chiều', '午後', 'PM')
    return bi('Cả ngày', '終日', 'Full Day')
  }

  const maintTypeLabel = (t: string): string => {
    const norm = String(t || '')
    if (norm === 'Registry' || norm.toUpperCase() === 'REGISTRY') return bi('Đi đăng kiểm', '車検中', 'Inspection')
    if (norm === 'Repaint' || norm.toUpperCase() === 'REPAINT') return bi('Đồng sơn / Bảo dưỡng', '塗装・定期整備', 'Bodywork & Maint.')
    if (norm === 'Repair' || norm.toUpperCase() === 'REPAIR') return bi('Đang sửa chữa', '修理中', 'Under Repair')
    return norm
  }

  const weekdaysLabel = (w: string[] | string | undefined): string => {
    let arr: string[] = Array.isArray(w) ? w : []
    if (typeof w === 'string') {
      if (w === 'mon_sat') arr = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat']
      else if (w === 'all_week') arr = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']
      else if (w === 'mon_fri') arr = ['mon', 'tue', 'wed', 'thu', 'fri']
      else if (w.includes(',')) arr = w.split(',').map(s => s.trim().toLowerCase()).filter(Boolean)
    }
    if (!arr.length) return '—'
    return WEEKDAYS_META
      .filter(d => arr.includes(d.key))
      .map(d => bi(d.vi, d.ja, d.en))
      .join(' · ')
  }

  const addMonthsIso = (iso: string, months: number): string => {
    const base = iso || getRealTodayIso()
    const dt = new Date(base + 'T00:00:00Z')
    dt.setUTCMonth(dt.getUTCMonth() + (Number(months) || 6))
    return dt.toISOString().slice(0, 10)
  }

  const roleLabel = (r: UserRole | string): string => {
    if (r === 'R01') return bi('Quản trị viên', '管理者', 'Administrator')
    if (r === 'R02') return bi('Tài xế', 'ドライバー', 'Driver')
    if (r === 'R03') return bi('Quản lý doanh nghiệp', '法人管理者', 'Corporate Manager')
    if (r === 'R04') return bi('Nhân viên doanh nghiệp', '法人社員', 'Corporate Staff')
    if (r === 'R05') return bi('Khách hàng cá nhân', '個人顧客', 'Individual Customer')
    return r
  }

  const normPhone = (p: string | undefined | null): string => String(p || '').replace(/[\s\-().]/g, '').trim()
  const normEmail = (e: string | undefined | null): string => String(e || '').trim().toLowerCase()
  const isValidPassword = (pw: string): boolean =>
    pw.length >= 8 && pw.length <= 64 && !/\s/.test(pw) && /[A-Za-z]/.test(pw) && /\d/.test(pw)

  const generateInitialPassword = (): string => {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz'
    const digits = '23456789'
    let suffix = ''
    for (let i = 0; i < 6; i++) {
      const pool = i % 2 === 0 ? digits : letters
      suffix += pool[Math.floor(Math.random() * pool.length)] || '8'
    }
    return `Nori${suffix}`
  }

  const toastAccountEmailNotice = (recipientEmail: string, deliveryStatus?: string | null): void => {
    if (deliveryStatus === 'FAILED_SMTP') {
      toast(
        bi(
          `Đã tạo tài khoản, tuy nhiên gửi Email mật khẩu lần đầu tới ${recipientEmail} gặp lỗi SMTP (có thể gửi lại tại Cấu hình Email).`,
          `アカウントを作成しましたが、初回パスワード通知メール（${recipientEmail}）のSMTP送信に失敗しました。`,
          `Account created, but sending initial password email to ${recipientEmail} encountered an SMTP error.`
        ),
        'Warning'
      )
    } else if (deliveryStatus === 'LOGGED_ONLY') {
      toast(
        bi(
          `Đã tạo tài khoản & lưu Email mật khẩu lần đầu cho ${recipientEmail} (xem nội dung tại Cấu hình Email & SMTP).`,
          `アカウントを作成し、初回パスワード通知メール（${recipientEmail}）を送信ログに記録しました。`,
          `Account created & initial password email logged for ${recipientEmail} (view in Email & SMTP Settings).`
        ),
        'Success'
      )
    } else {
      toast(
        bi(
          `Đã tạo tài khoản và gửi thông tin đăng nhập kèm mật khẩu lần đầu tới Email: ${recipientEmail}`,
          `アカウントを作成し、初回ログイン情報・初期パスワードをメール送信しました：${recipientEmail}`,
          `Account created and initial sign-in password emailed to: ${recipientEmail}`
        ),
        'Success'
      )
    }
  }

  return {
    TODAY: getRealTodayIso(),
    addDaysIso,
    LANG_SKILLS,
    WEEKDAYS_META,
    lang: langRef,
    seniorMode: seniorModeRef,
    toasts: toastsRef,
    apiOnline: apiOnlineRef,
    authAccount: authAccountRef,
    bi,
    tri,
    vnd,
    shortDate,
    msgText,
    toast,
    removeToast,
    clearAllToasts,
    pauseToasts,
    resumeToasts,
    setLang,
    setSeniorMode,
    loginWebApi,
    logoutWeb,
    fetchMeApi,
    updateSettingsApi,
    requestOtpApi,
    resetPasswordApi,
    branchName,
    canDrive,
    leaveTypeLabel,
    leaveSessionLabel,
    maintTypeLabel,
    weekdaysLabel,
    addMonthsIso,
    roleLabel,
    normPhone,
    normEmail,
    isValidPassword,
    generateInitialPassword,
    toastAccountEmailNotice
  }
}
