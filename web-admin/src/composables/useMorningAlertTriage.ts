import { computed, ref } from 'vue'
import { getRealTodayIso } from '~/composables/useNori'

export interface MorningAlertDto {
  id: string
  alert_date: string
  first_triggered_slot: string
  last_check_slot: string
  check_count: number
  booking_id: string
  booking_no: string
  branch: string
  driver_id?: string | null
  driver_name: string
  driver_phone: string
  driver_checked_in: boolean
  driver_checkin_time?: string | null
  vehicle_id: string
  plate_no: string
  passenger_name: string
  customer_name: string
  pickup_time: string
  pickup_address: string
  pickup_lat: number
  pickup_lng: number
  baseline_vehicle_lat: number
  baseline_vehicle_lng: number
  baseline_vehicle_address: string
  current_vehicle_lat: number
  current_vehicle_lng: number
  current_vehicle_address: string
  baseline_distance_km: number
  current_distance_km: number
  baseline_eta_minutes: number
  current_eta_minutes: number
  severity: 'WARNING' | 'CRITICAL' | string
  is_read: boolean
  read_at?: string | null
  read_by_name: string
  call_status: 'PENDING' | 'CALLED_CONFIRMED' | 'NO_ANSWER_NEED_SUB' | string
  called_at?: string | null
  called_by_name: string
  operator_note: string
}

export interface MorningBaselineDto {
  id: string
  alert_date: string
  booking_id: string
  booking_no: string
  branch: string
  driver_id?: string | null
  driver_name: string
  driver_phone: string
  vehicle_id: string
  plate_no: string
  passenger_name: string
  pickup_time: string
  pickup_address: string
  pickup_lat: number
  pickup_lng: number
  baseline_vehicle_lat: number
  baseline_vehicle_lng: number
  baseline_vehicle_address: string
  baseline_distance_km: number
  baseline_eta_minutes: number
  latest_vehicle_lat: number
  latest_vehicle_lng: number
  latest_vehicle_address: string
  latest_distance_km: number
  latest_eta_minutes: number
  has_moved: boolean
  scanned_at_00h: string
  last_checked_at: string
}

export interface MorningSummaryDto {
  baseline_total: number
  moved_on_time_count: number
  alert_total: number
  unread_count: number
  pending_call_count: number
  called_confirmed_count: number
  need_sub_count: number
}

const SNOOZE_STORAGE_KEY = 'nori_v02_morning_popup_snooze_until'

function loadInitialSnooze(): number {
  if (typeof window === 'undefined') return 0
  try {
    return Number(window.sessionStorage.getItem(SNOOZE_STORAGE_KEY) || 0) || 0
  } catch {
    return 0
  }
}

export const morningDrawerOpenRef = ref(false)
export const morningDrawerFocusIdRef = ref('')
export const morningDrawerDateRef = ref(getRealTodayIso())
export const morningPopupSnoozeUntilRef = ref<number>(loadInitialSnooze())

export const isMorningPopupSnoozedComputed = computed(
  () => morningPopupSnoozeUntilRef.value > Date.now()
)

export function isMorningPopupSnoozed(): boolean {
  return morningPopupSnoozeUntilRef.value > Date.now()
}

export function snoozeMorningAlertPopups(minutes = 30): void {
  const until = Date.now() + minutes * 60 * 1000
  morningPopupSnoozeUntilRef.value = until
  if (typeof window !== 'undefined') {
    try {
      window.sessionStorage.setItem(SNOOZE_STORAGE_KEY, String(until))
    } catch {
      // ignore storage quota
    }
  }
}

export function unsnoozeMorningAlertPopups(): void {
  morningPopupSnoozeUntilRef.value = 0
  if (typeof window !== 'undefined') {
    try {
      window.sessionStorage.removeItem(SNOOZE_STORAGE_KEY)
    } catch {
      // ignore
    }
  }
}

export function openMorningAlertDrawer(opts?: { alertId?: string, date?: string }): void {
  morningDrawerDateRef.value = opts?.date || getRealTodayIso()
  morningDrawerFocusIdRef.value = opts?.alertId || ''
  morningDrawerOpenRef.value = true
}

export function closeMorningAlertDrawer(): void {
  morningDrawerOpenRef.value = false
}

export function cleanPhone(raw: string): string {
  return String(raw || '').replace(/[^\d+]/g, '')
}

export function formatShortTs(ts?: string | null): string {
  if (!ts) return '—'
  return ts.length >= 16 ? ts.slice(11, 19) : ts
}

export function buildDirectionsUrl(al: Pick<MorningAlertDto, 'current_vehicle_lat' | 'current_vehicle_lng' | 'pickup_lat' | 'pickup_lng'>): string {
  return `https://www.google.com/maps/dir/?api=1&origin=${al.current_vehicle_lat},${al.current_vehicle_lng}&destination=${al.pickup_lat},${al.pickup_lng}&travelmode=driving`
}
