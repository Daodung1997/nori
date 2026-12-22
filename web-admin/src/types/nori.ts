export type NoriLang = 'vi' | 'ja' | 'en'

export type LicenseClass = 'B2' | 'C' | 'D' | 'D2' | 'E'
export type MaintType = '' | 'Repair' | 'Registry' | 'Repaint'
export type LeaveSession = 'all' | 'am' | 'pm'
export type LeaveType = 'annual' | 'sick' | 'personal' | 'comp'
export type CustomerType = 'corp' | 'individual'
export type RentalModel = 'fixed' | 'shared' | 'spot'
export type UserRole = 'R01' | 'R02' | 'R03' | 'R04' | 'R05'
export type UserGroup = 'staff' | 'corp' | 'spot'
export type UserStatus = 'active' | 'pending' | 'locked'
export type DispatchColorState = 'green' | 'yellow' | 'keep'
export type BookingStatus = 'confirmed' | 'need_sub' | 'sub_assigned' | 'pending_corp' | 'draft' | 'unassigned' | 'rejected' | 'cancelled'
export type TripStep = 'waiting' | 'pickup' | 'onboard' | 'done'
export type ChatRoomType = 'trip_group' | 'cus_admin' | 'drv_admin'
export type ChatSender = 'cus' | 'drv' | 'admin'
export type ToastType = 'Success' | 'Warning' | 'Error' | 'Info' | 'Confirm'

export interface Branch {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  region_vi: string
  region_ja: string
  region_en: string
  address: string
  manager: string
  phone: string
  status: 'active' | 'inactive'
}

export interface ProfileSetting {
  name: string
  role: UserRole
  email: string
  phone?: string
  staffId?: string
  lang: NoriLang
  faceId: boolean
}

export interface ProfilesMap {
  cus: ProfileSetting
  mgr: ProfileSetting
  drv: ProfileSetting
  web: ProfileSetting
}

export interface MaintPeriod {
  id: string
  from: string
  to: string
  type: 'Repair' | 'Registry' | 'Repaint'
  note: string
}

export interface Vehicle {
  id: string
  plate: string
  model: string
  seats: number
  minLicense: LicenseClass
  branch: string
  odo: number
  idleDays: number
  maint: MaintType
  maintPeriods: MaintPeriod[]
  color_vi: string
  color_ja: string
  color_en: string
}

export interface LeavePeriod {
  id: string
  from: string
  to: string
  session: LeaveSession
  type: LeaveType
  note: string
}

export interface Driver {
  id: string
  name: string
  license: LicenseClass
  langs: string[]
  branch: string
  phone: string
  email: string
  password?: string
  rating: string
  appLang: NoriLang
  defaultVeh: string
  todayVeh: string
  leaves: LeavePeriod[]
  exp_vi: string
  exp_ja: string
  exp_en: string
}

export interface CustomerProfile {
  id: string
  type: CustomerType
  code: string
  name: string
  contact: string
  address: string
  note?: string
  primaryUserId?: string
  status: 'active' | 'inactive'
  driverNotes?: string
  driverNotes_vi: string
  driverNotes_ja: string
  driverNotes_en: string
}

export interface UserAccount {
  id: string
  group: UserGroup
  role: UserRole
  loginId: string
  name: string
  phone: string
  email: string
  password?: string
  branch: string
  companyCode: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  status: UserStatus
}

export interface CustomerContract {
  id: string
  cusProfileId?: string
  customerType?: CustomerType
  code: string
  name: string
  model: RentalModel
  contractStart: string
  contractEnd: string
  autoRenew: boolean
  weekdays: string[]
  fixedStart: string
  fixedEnd: string
  model_vi: string
  model_ja: string
  model_en: string
  fixedSchedule_vi?: string
  fixedSchedule_ja?: string
  fixedSchedule_en?: string
  pairDriver: string
  assignedUserIds: string[]
  approverId: string
  approver: string
  sharedDept?: string
  limitKm: number
  overRate: number
  contractNote?: string
  notes_vi?: string
  notes_ja?: string
  notes_en?: string
}

export interface Booking {
  id: string
  bookingNo: string
  date: string
  endDate: string
  start: string
  end: string
  cusId: string
  cusProfileId?: string
  userId?: string
  isWalkIn?: boolean
  guestPhone?: string
  guestEmail?: string
  guestLang?: NoriLang | ''
  passenger: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  branch: string
  type: RentalModel
  vehicleId: string
  driverId: string
  reqCarSeats?: number
  reqMinLicense?: LicenseClass
  route_vi: string
  route_ja: string
  route_en: string
  mapsUrl: string
  flightInfo: string
  paymentType: 'invoice' | 'cash'
  cashAmount?: number
  paymentNote_vi: string
  paymentNote_ja: string
  paymentNote_en: string
  reqLang: string
  colorState: DispatchColorState
  mailSent: boolean
  monthlyOff: boolean
  kmToday: number
  limitKm: number
  status: BookingStatus
  tripStep: TripStep
  fromCustomerRequest?: boolean
}

export interface MonthlyOffItem {
  id: string
  date: string
  cusName: string
  vehicleId: string
  driverId: string
  note_vi: string
  note_ja: string
  note_en: string
}

export interface MemberRequest {
  id: string
  companyCode: string
  name: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  phone: string
  email: string
  createdAt: string
  status: 'pending' | 'approved' | 'rejected'
}

export interface MileageLog {
  id: string
  date: string
  vehicleId: string
  driverId: string
  cusId: string
  gpsKm: number
  limitKm: number
  overRate: number
  settled: boolean
  adjustNote: string
}

export interface ChatRoom {
  id: string
  type: ChatRoomType
  bookingNo: string
  title_vi: string
  title_ja: string
  title_en: string
  sub_vi: string
  sub_ja: string
  sub_en: string
}

export interface ChatMessage {
  id: string
  roomId: string
  sender: ChatSender
  origLang: NoriLang
  time: string
  vi: string
  ja: string
  en: string
}

export interface SubReminder {
  id: string
  bookingId: string
  bookingNo: string
  passenger: string
  date: string
  start: string
  end: string
}

export interface NoriDatabase {
  branches: Branch[]
  profiles: ProfilesMap
  vehicles: Vehicle[]
  drivers: Driver[]
  customerProfiles: CustomerProfile[]
  users: UserAccount[]
  customers: CustomerContract[]
  bookings: Booking[]
  monthlyOffPool: MonthlyOffItem[]
  memberRequests: MemberRequest[]
  mileageLogs: MileageLog[]
  chatRooms: ChatRoom[]
  chatMessages: ChatMessage[]
  notifReadIds: string[]
  subReminders: SubReminder[]
}

export interface SpecMessage {
  type: ToastType
  jp: string
  vi: string
  en: string
}

export interface SpecScreen {
  id: string
  name: string
  name_vi: string
  module: string
  phase: string
  actor: string
  layout: string
  purpose: string
  elements: string[]
}

export interface ToastSubItem {
  id: string
  label: string
  meta?: string
}

export interface ToastOptions {
  groupKey?: string
  title?: string
  subItem?: ToastSubItem
  actionLabel?: string
  onAction?: () => void
  secondaryActionLabel?: string
  onSecondaryAction?: () => void
  durationMs?: number
}

export interface ToastItem {
  id: number
  text: string
  type: ToastType
  groupKey?: string
  title?: string
  count?: number
  totalUnique?: number
  seenSubIds?: string[]
  subItems?: ToastSubItem[]
  actionLabel?: string
  onAction?: () => void
  secondaryActionLabel?: string
  onSecondaryAction?: () => void
  remainingMs?: number
}

export interface WebNotification {
  id: string
  read: boolean
  sortKey: number
  ico: string
  title: string
  badgeText: string
  badgeClass: string
  desc: string
  to: string
}
