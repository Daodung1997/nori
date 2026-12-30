import type { LicenseClass, NoriLang } from '~/types/nori'

export interface BranchRow {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  status: string
}

export interface DriverLeaveDto {
  id: string
  driver_id: string
  driver_name: string
  driver_phone: string
  branch: string
  from: string
  to: string
  session: string
  type: string
  note: string
  days_count: number
  is_now: boolean
  is_past: boolean
  diff_days: number
  is_alert_3d: boolean
}

export interface DriverRowDto {
  id: string
  account_id: string
  name: string
  phone: string
  email: string
  branch: string
  license: LicenseClass
  langs: string[]
  appLang: NoriLang
  defaultVeh: string
  default_vehicle_plate?: string | null
  today_vehicle_id?: string | null
  today_vehicle_plate?: string | null
  avatar_url?: string
  avatarUrl?: string
  active_leave?: DriverLeaveDto | null
  upcoming_leaves: DriverLeaveDto[]
  leaves: DriverLeaveDto[]
}

export function countLeaveDays(fromIso: string, toIso: string): number {
  const a = new Date(`${fromIso}T00:00:00`)
  const b = new Date(`${toIso || fromIso}T00:00:00`)
  return Math.max(1, Math.round((b.getTime() - a.getTime()) / 86400000) + 1)
}
