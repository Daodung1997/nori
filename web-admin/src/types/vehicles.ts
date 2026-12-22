import type { LicenseClass, MaintType } from '~/types/nori'

export interface VehicleBranchRow {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  status: string
}

export interface MaintPeriodDto {
  id: string
  type: MaintType
  from: string
  to: string
  note: string
}

export interface VehicleRowDto {
  id: string
  branch: string
  branch_id: string
  plate: string
  model: string
  seats: number
  minLicense: LicenseClass
  color_vi: string
  color_ja: string
  color_en: string
  odo: number
  idleDays: number
  inspection_expiry_date?: string
  inspection_days_left?: number | null
  inspection_status?: 'DUE' | 'EXPIRING_SOON' | 'VALID' | 'UNSET' | string
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  active_maint?: MaintPeriodDto | null
  next_maint?: MaintPeriodDto | null
  maintPeriods: MaintPeriodDto[]
}

export interface IdleVehicleDto {
  id: string
  plate: string
  model: string
  idleDays: number
}

export interface InspectionAlertDto {
  id: string
  plate: string
  model: string
  branch: string
  inspection_expiry_date: string
  inspection_days_left: number
  inspection_status: 'DUE' | 'EXPIRING_SOON' | string
}
