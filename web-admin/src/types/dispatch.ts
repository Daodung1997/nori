import type { DispatchColorState, LicenseClass, NoriLang } from '~/types/nori'

export type MatrixEntityKind = 'mat_veh' | 'mat_drv' | 'mat_cus' | 'mat_acc'
export type MatrixScopeOption = MatrixEntityKind
export type AvailTargetOption = 'veh' | 'drv'

export type BoardView =
  | 'day'
  | 'draft'
  | 'matrix'
  | 'avail'
  | 'checkins'
  | 'cus_calendar'

export interface BranchRow {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  status: string
}

export interface DispatchKpi {
  active_trips: number
  confirmed_count: number
  draft_count: number
  need_sub_count: number
  pending_corp_count: number
  monthly_off_count: number
  over_km_today: number
  overdue_count?: number
}

export interface MileageDaySummaryDto {
  total_effective_km: number
  total_excess_km: number
  total_excess_fee_vnd: number
}

export interface BookingRowDto {
  id: string
  bookingNo: string
  branch: string
  contract_id?: string | null
  customer_profile_id?: string | null
  requester_account_id?: string | null
  type: 'fixed' | 'shared' | 'spot'
  isWalkIn: boolean
  passenger: string
  guestPhone: string
  guestEmail: string
  guestLang: string
  date: string
  endDate: string
  start: string
  end: string
  driverId: string
  driver_name?: string | null
  driver_on_leave: boolean
  driverCheckedIn?: boolean
  driverCheckinTime?: string | null
  driver_checkin_app_address?: string
  driver_checkin_vehicle_address?: string
  vehicleId: string
  plate_no?: string | null
  vehicle_on_maint: boolean
  is_substitute_bu?: boolean
  substitute_kind?: 'BOTH' | 'VEHICLE' | 'DRIVER' | '' | string
  fixed_vehicle_id?: string | null
  fixed_vehicle_plate?: string | null
  fixed_driver_id?: string | null
  fixed_driver_name?: string | null
  is_multi_leg: boolean
  is_monthly_off: boolean
  monthly_off_id?: string | null
  colorState: DispatchColorState
  status: string
  ui_status: string
  trip_step?: string
  gps_service_km?: number
  is_overdue?: boolean
  overdue_kind?: string
  dispatch_note?: string
  paymentType: 'invoice' | 'cash'
  cashAmount: number
  flightInfo: string
  route_vi: string
  route_ja: string
  route_en: string
  mapsUrl: string
  mailSent: boolean
}

export interface MatrixTripCell {
  id: string
  bookingNo: string
  passenger: string
  isWalkIn?: boolean
  accountId?: string
  accountName?: string
  accountRole?: 'R03' | 'R04' | 'R05' | string
  accountDept?: string
  accountEmail?: string
  accountPhone?: string
  customerCode?: string
  customerName?: string
  customerType?: 'corp' | 'individual' | string
  type: string
  status: string
  isSubstituteBu?: boolean
  substituteKind?: 'BOTH' | 'VEHICLE' | 'DRIVER' | '' | string
  fixedVehiclePlate?: string
  fixedDriverName?: string
  tripStep?: string
  colorState: string
  mailSent: boolean
  startDate?: string
  endDate?: string
  start?: string
  end?: string
  driverName?: string
  vehiclePlate?: string
}

export interface MatrixTripDeletePayload {
  booking: MatrixTripCell
  cellDate: string
}

export interface MatrixCell {
  date: string
  state: string
  checked_in?: boolean
  checkin_time?: string | null
  uncheckin_alert?: boolean
  maint?: { type: string, from: string, to: string, note?: string } | null
  leave?: { type: string, session: string, from?: string, to?: string, note?: string } | null
  monthlyOff: boolean
  inspectionExpired?: boolean
  warmup?: boolean
  trips: MatrixTripCell[]
}

export interface MatrixRowDto {
  id: string
  rowKind?: MatrixEntityKind
  branch: string
  plate?: string
  model?: string
  seats?: number
  minLicense?: string
  idleDays?: number
  inspectionExpiryDate?: string
  inspectionDaysLeft?: number | null
  inspectionStatus?: 'EXPIRED' | 'DUE' | 'EXPIRING_SOON' | 'VALID' | 'UNSET' | string
  name?: string
  customerProfileId?: string | null
  customer_id?: string | null
  customer_name?: string
  customerCode?: string
  profileType?: 'corp' | 'individual' | string
  rentalModel?: 'fixed' | 'shared' | 'spot' | string
  accountRole?: 'R03' | 'R04' | 'R05' | string
  accountStatus?: string
  dept?: string
  email?: string
  groupKey?: string
  groupAccountCount?: number
  groupIndex?: number
  groupTripCount?: number
  phone?: string
  pairedVehicleId?: string | null
  pairedDriverId?: string | null
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  defaultVehicleId?: string | null
  default_vehicle_id?: string | null
  pairedPlate?: string
  pairedDriver?: string
  monthTripCount?: number
  license?: string
  langs?: string[]
  default_plate?: string | null
  gps_lat?: number
  gps_lng?: number
  gps_address?: string
  checked_in_today?: boolean
  checkin_time_today?: string | null
  cells: MatrixCell[]
}

export interface AvailSlotTripDto {
  id: string
  booking_no: string
  passenger: string
  start: string
  end: string
  rental_type?: string
  driver_name?: string
  plate_no?: string
  route_vi?: string
}

export interface AvailDriverCellDto {
  date: string
  state: 'FREE' | 'MONTHLY_OFF_FREE' | 'FREE_SLOT' | 'LEAVE' | 'BUSY' | string
  is_free: boolean
  checked_in: boolean
  checkin_time?: string | null
  trip_count: number
  busy_slots: string[]
  trips?: AvailSlotTripDto[]
  leave?: { type: string, session: string, note?: string } | null
}

export interface AvailVehicleCellDto {
  date: string
  state: 'FREE' | 'MONTHLY_OFF_FREE' | 'FREE_SLOT' | 'MAINT' | 'BUSY' | string
  is_free: boolean
  has_mo_pool?: boolean
  trip_count: number
  busy_slots: string[]
  trips?: AvailSlotTripDto[]
  maint?: { type: string, from: string, to: string, note?: string } | null
}

export interface AvailVehicleMatrixRowDto {
  id: string
  vehicle_id: string
  plate_no: string
  model_name: string
  seats: number
  min_license: string
  branch: string
  gps_lat: number
  gps_lng: number
  gps_address: string
  inspection_expiry_date: string
  inspection_status: 'DUE' | 'EXPIRING_SOON' | 'OK' | string
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  paired_driver_phone?: string
  paired_driver_license?: string | null
  paired_driver_langs: string[]
  drv_on_leave: boolean
  has_mo_pool: boolean
  focus_state: string
  checked_in: boolean
  checkin_time?: string | null
  is_free_on_start_date: boolean
  free_days_count: number
  partial_free_days_count: number
  total_available_days: number
  cells: AvailVehicleCellDto[]
}

export interface AvailDriverRowDto {
  id: string
  driver_id: string
  name: string
  phone: string
  email: string
  license_class: string
  langs: string[]
  branch: string
  default_vehicle_id?: string | null
  default_plate: string
  vehicle_model: string
  gps_lat: number
  gps_lng: number
  gps_address: string
  vehicle_gps_lat: number
  vehicle_gps_lng: number
  vehicle_gps_address: string
  checked_in: boolean
  checkin_date?: string | null
  checkin_time?: string | null
  is_free_on_start_date: boolean
  free_days_count: number
  partial_free_days_count: number
  total_available_days: number
  cells: AvailDriverCellDto[]
}

export interface AvailVehSummaryDto {
  total_available_vehicles: number
  free_on_start_date_count: number
  checked_in_count: number
  not_checked_in_count: number
}

export interface AvailDrvSummaryDto {
  total_available_drivers: number
  free_on_start_date_count: number
  checked_in_count: number
  not_checked_in_count: number
}

export interface DriverCheckInHistoryDto {
  id: string
  driver_id: string
  driver_name: string
  driver_phone: string
  branch: string
  vehicle_id?: string | null
  plate_no: string
  checkin_date: string
  checkin_time: string
  checkin_datetime: string
  app_lat: number
  app_lng: number
  app_address: string
  vehicle_lat: number
  vehicle_lng: number
  vehicle_address: string
  distance_app_to_vehicle_m: number
  note: string
}

export interface DriverCheckInRosterDto {
  driver_id: string
  driver_name: string
  driver_phone: string
  branch: string
  license_class: string
  default_plate: string
  gps_lat: number
  gps_lng: number
  gps_address: string
  on_leave: boolean
  has_trip_today: boolean
  trip_count_today: number
  first_trip_time?: string | null
  first_booking_no?: string | null
  first_route?: string | null
  checked_in: boolean
  checkin?: DriverCheckInHistoryDto | null
}

export interface CheckinSummaryDto {
  total_drivers: number
  checked_in_count: number
  not_checked_in_count: number
  scheduled_today_count: number
  scheduled_not_checked_in_count: number
  far_from_vehicle_count: number
}

export interface FormProfileOption {
  id: string
  code: string
  name: string
  type: 'corp' | 'individual'
  primaryUserId: string
}

export interface FormMemberOption {
  id: string
  name: string
  phone: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  companyCode: string
  customerProfileId: string
}

export interface FormDriverOption {
  id: string
  name: string
  license: LicenseClass
  langs: string[]
  branch: string
  defaultVeh: string
  defaultPlate: string
  hasConflict: boolean
  conflictReason?: string
}

export interface FormVehicleOption {
  id: string
  plate: string
  model: string
  seats: number
  minLicense: LicenseClass
  branch: string
  inspectionExpiryDate?: string
  inspectionDaysLeft?: number | null
  inspectionStatus?: string
  hasMonthlyOff: boolean
  hasConflict: boolean
  conflictReason?: string
}

export interface CustomerCalendarPlanDto {
  id: string
  owner_account_id: string
  customer_profile_id?: string | null
  company_name: string
  contract_id?: string | null
  assigned_driver_id?: string | null
  assigned_driver_name: string
  assigned_driver_phone: string
  assigned_vehicle_id?: string | null
  plate_no: string
  vehicle_model: string
  passenger_name: string
  passenger_phone: string
  dept_name: string
  schedule_date: string
  start_time: string
  end_time: string
  title: string
  route_text: string
  maps_url: string
  note: string
  color_tag: string
  repeat_group_id: string
  status: string
  linked_booking_id?: string | null
  linked_booking_no?: string | null
  linked_trip_step?: string | null
}

export interface PassengerConflictDto {
  booking_no: string
  date: string
  start_time: string
  end_time: string
  passenger_name: string
  status: string
}

export interface BookingDetailDto {
  id: string
  booking_no: string
  branch: string
  contract_id?: string | null
  contract_code?: string | null
  contract_start?: string | null
  contract_end?: string | null
  contract_model?: string | null
  fixed_vehicle_id?: string | null
  fixed_vehicle_plate?: string | null
  fixed_driver_id?: string | null
  fixed_driver_name?: string | null
  customer_profile_id?: string | null
  customer_name?: string | null
  requester_account_id?: string | null
  type: 'fixed' | 'shared' | 'spot'
  is_walk_in: boolean
  passenger_name: string
  guest_phone: string
  guest_email: string
  guest_lang: NoriLang
  start_date: string
  end_date: string
  start_time: string
  end_time: string
  driver_id?: string | null
  vehicle_id?: string | null
  is_substitute_bu?: boolean
  substitute_kind?: 'BOTH' | 'VEHICLE' | 'DRIVER' | '' | string
  color_state: DispatchColorState
  status: string
  payment_type: 'invoice' | 'cash'
  cash_amount_vnd: number
  flight_info: string
  route_vi: string
  route_ja: string
  route_en: string
  maps_url: string
}

export interface DispatchCustomerSelectItemDto {
  value: string
  id: string
  code: string
  name: string
  phone?: string
  type: 'corp' | 'individual'
  primaryUserId: string
}

export interface DispatchPrefillPayload {
  startDate: string
  endDate: string
  startTime: string
  endTime: string
  vehicleId?: string
  driverId?: string
  cusSelect?: string
  userId?: string
  passenger?: string
  guestPhone?: string
  route?: string
  mapsUrl?: string
  sourceCalendarId?: string
}

export interface QuickResolvePayload {
  id: string
  action: 'COMPLETE' | 'NO_SHOW_CANCEL' | 'EXTEND_DATE'
  km?: number
}

export interface EvaluatedHourSlot {
  status: 'FREE' | 'MO_FREE' | 'BUSY' | 'MAINT' | 'LEAVE'
  label: string
  sub: string
  trip: AvailSlotTripDto | null
}

export interface DayColumnHeader {
  iso: string
  label: string
}

export const AVAIL_HOURS = Array.from({ length: 24 }, (_, hour) => ({
  hour,
  label: `${String(hour).padStart(2, '0')}h`,
  hhmm: `${String(hour).padStart(2, '0')}:00`
}))

export function parseClockMinutes(hhmm: string, fallback: number): number {
  const parts = String(hhmm || '').split(':')
  const h = Number(parts[0])
  const m = Number(parts[1] || 0)
  if (!Number.isFinite(h)) return fallback
  return h * 60 + (Number.isFinite(m) ? m : 0)
}

export function cleanTel(raw: string): string {
  return String(raw || '').replace(/[^\d+]/g, '')
}

export function buildIsoDates(fromDate: string, days: number): string[] {
  const [yStr, mStr, dStr] = fromDate.split('-')
  const base = new Date(Date.UTC(Number(yStr) || 2026, (Number(mStr) || 12) - 1, Number(dStr) || 1))
  return Array.from({ length: days }, (_, idx) => {
    const dt = new Date(base.getTime() + idx * 86_400_000)
    return dt.toISOString().slice(0, 10)
  })
}
