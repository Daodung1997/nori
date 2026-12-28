import type { LicenseClass, MaintType } from '~/types/nori'

export type GpsProviderCode =
  | 'APP_ONLY'
  | 'VIETMAP_MOTRAK'
  | 'BINH_ANH_BAGPS'
  | 'VIETTEL_VTRACKING'
  | 'OTHER_OBD'

export type VehicleRoutingProfile =
  | 'CAR_LOW_SEDAN'
  | 'CAR_SUV_MPV'
  | 'MINIBUS_16'
  | 'COACH_29_45'

export type GpsLinkageStatus =
  | 'APP_GPS'
  | 'OBD_LIVE'
  | 'OBD_PENDING'
  | 'OBD_MISSING_ID'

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
  gps_provider?: GpsProviderCode | string
  gps_device_id?: string
  gps_sim_note?: string
  routing_profile?: VehicleRoutingProfile | string
  allow_toll_highway?: boolean
  fuel_type?: 'GASOLINE' | 'DIESEL' | string
  fuel_norm_l_per_100km?: number
  fuel_price_ex_vat_vnd?: number
  last_gps_source?: string
  last_gps_at?: string
  gps_linkage_status?: GpsLinkageStatus | string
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
