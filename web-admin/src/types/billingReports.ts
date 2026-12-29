export type BillingViewMode = 'customer' | 'driver'

export type ContractFuelPriceMode = 'MONTHLY_TABLE' | 'CONTRACT_FIXED'

export interface MonthlyFuelPriceDto {
  billing_month: string
  gasoline_price_ex_vat_vnd: number
  diesel_price_ex_vat_vnd: number
  retail_gasoline_inc_vat_vnd: number
  retail_diesel_inc_vat_vnd: number
  vat_percent: number
  note: string
  updated_at: string
}

export interface ContractFuelRevisionDto {
  id: string
  contract_id: string
  effective_month: string
  fuel_norm_l_per_100km: number
  fuel_price_mode: ContractFuelPriceMode | string
  fixed_fuel_price_ex_vat_vnd: number
  note: string
  updated_at: string
}

export interface BankAccountInfoDto {
  bank_line: string
  account_line: string
}

export interface ContractBillingTermsDto {
  contract_id: string
  customer_profile_id?: string
  contract_name: string
  customer_name: string
  rental_model: string
  vehicle_id: string
  plate_no: string
  vehicle_model: string
  driver_id: string
  driver_name: string
  cca_no: string
  cutoff_start_day: number
  cutoff_end_day: number
  schedule_label: string
  base_monthly_fee_vnd: number
  daily_km_limit?: number
  monthly_km_quota: number
  sunday_holiday_extra_km: number
  fuel_type: 'GASOLINE' | 'DIESEL' | string
  fuel_norm_l_per_100km: number
  fuel_price_ex_vat_vnd: number
  fuel_price_mode?: ContractFuelPriceMode | string
  fixed_fuel_price_ex_vat_vnd?: number
  fuel_price_effective_month?: string
  fuel_norm_effective_month?: string
  fuel_terms_note?: string
  weekday_start_time: string
  weekday_end_time: string
  weekend_start_time: string
  weekend_end_time: string
  overtime_hourly_rate_vnd: number
  excess_km_rate_vnd: number
  sunday_sub_day_rate_vnd: number
  national_holiday_rate_vnd: number
  overnight_rate_vnd: number
  vat_percent: number
  vendor_company_en: string
  vendor_company_vi: string
  vendor_address: string
  vendor_tel_fax: string
  chief_accountant_name: string
  author_name: string
}

export interface BillingContractBriefDto {
  contract_id: string
  cca_no: string
  contract_name: string
  rental_model: string
  vehicle_id: string
  plate_no: string
  vehicle_model: string
  driver_id: string
  driver_name: string
  cutoff_start_day: number
  cutoff_end_day: number
}

export interface BillingSubAccountOptionDto {
  account_id: string
  full_name: string
  role: string
  dept_vi: string
  email: string
  phone: string
}

export interface BillingCustomerOptionDto {
  customer_id: string
  customer_code: string
  customer_name: string
  profile_type: string
  contracts: BillingContractBriefDto[]
  sub_accounts: BillingSubAccountOptionDto[]
}

export interface BillingDriverVehicleOptionDto {
  vehicle_id: string
  plate_no: string
  vehicle_model: string
  contract_id: string
  customer_name: string
}

export interface BillingDriverOptionDto {
  driver_id: string
  driver_name: string
  phone: string
  license_class: string
  branch_code: string
  default_vehicle_id: string
  default_plate_no: string
  default_vehicle_model: string
  report_count: number
  vehicles: BillingDriverVehicleOptionDto[]
}

export interface CustomerContractBillingSummaryDto {
  contract_id: string
  cca_no: string
  contract_name: string
  rental_model: string
  vehicle_id: string
  plate_no: string
  vehicle_model: string
  driver_name: string
  active_working_days: number
  total_actual_km: number
  total_overtime_hours: number
  base_monthly_fee_vnd: number
  fuel_charge_vnd: number
  trip_surcharges_ex_vat_vnd: number
  vat_amount_vnd: number
  bridge_parking_acv_reimburse_vnd: number
  grand_total_vnd: number
}

export interface SubAccountUsageSummaryDto {
  account_id: string
  full_name: string
  role: string
  dept_vi: string
  primary_contract_id?: string | null
  primary_cca_no?: string | null
  active_days: number
  leg_count: number
  total_km: number
  overtime_minutes: number
  overtime_hms: string
  overtime_hours: number
  toll_parking_acv_vetc_vnd: number
}

export interface BillingCatalogDto {
  customers: BillingCustomerOptionDto[]
  drivers: BillingDriverOptionDto[]
  contracts: ContractBillingTermsDto[]
  monthly_fuel_prices?: MonthlyFuelPriceDto[]
}

export interface TripLegLogDto {
  id?: string
  leg_seq: number
  booking_id?: string | null
  from_place: string
  to_place: string
  start_time: string
  end_time: string
  odo_start_km: number
  odo_end_km: number
  distance_km: number
  parking_toll_fee_vnd: number
  acv_airport_fee_vnd?: number
  vetc_ex_vat_vnd?: number
  passenger_signature: string
  note: string
  sub_account_id?: string | null
  sub_account_name?: string | null
}

export interface DailyActivityRowDto {
  report_id: string | null
  date_iso: string
  date_dmy: string
  weekday_short: string
  is_sunday_calendar: boolean
  day_kind: string
  rental_pay_mode: string
  driver_id: string
  driver_name: string
  vehicle_id?: string
  plate_no?: string
  vehicle_model?: string
  is_substitute_vehicle?: boolean
  is_substitute_driver?: boolean
  work_start_time: string
  work_end_time: string
  overtime_minutes: number
  overtime_hms: string
  overtime_hours_decimal: number
  odo_start_km: number
  odo_end_km: number
  distance_km: number
  next_day_deadhead_gap_km: number | null
  odo_gap_warning: string | null
  parking_bridge_fee_vnd: number
  acv_airport_fee_vnd: number
  vetc_ex_vat_vnd: number
  overnight_count: number
  ac_extra_hours: number
  holiday_day_count: number
  sunday_sub_day_count: number
  refuel_odo_km: number
  refuel_station: string
  fuel_gasoline_liters: number
  fuel_diesel_liters: number
  checklist: Record<string, boolean>
  checklist_passed_count: number
  driver_signed: boolean
  operator_signed: boolean
  passenger_signed_name: string
  status: string
  note: string
  legs: TripLegLogDto[]
}

export interface VetcTransactionDto {
  id: string
  vehicle_id: string
  tx_date: string
  tx_datetime: string
  ticket_code: string
  plate_tag: string
  station_name: string
  amount_ex_vat_vnd: number
  vat_vnd: number
  amount_inc_vat_vnd: number
}

export interface PaymentRequestCalculationDto {
  billing_month: string
  billing_month_display: string
  period_start_iso: string
  period_end_iso: string
  active_working_days: number
  submitted_daily_reports_count: number
  odo_anomaly_count: number
  base_monthly_fee_vnd: number
  monthly_km_quota: number
  extra_holiday_sunday_km: number
  effective_km_quota: number
  total_actual_km: number
  excess_km: number
  excess_km_rate_vnd: number
  excess_km_charge_vnd: number
  fuel_norm_l_per_100km: number
  fuel_consumption_liters: number
  fuel_price_ex_vat_vnd: number
  fuel_type: string
  fuel_price_mode?: ContractFuelPriceMode | string
  fuel_price_effective_month?: string
  fuel_norm_effective_month?: string
  fuel_terms_note?: string
  fuel_charge_vnd: number
  total_overtime_minutes: number
  total_overtime_hms: string
  total_overtime_hours: number
  overtime_hourly_rate_vnd: number
  overtime_charge_vnd: number
  total_sunday_sub_days: number
  sunday_sub_day_rate_vnd: number
  sunday_sub_charge_vnd: number
  total_national_holiday_days: number
  national_holiday_rate_vnd: number
  national_holiday_charge_vnd: number
  total_overnight_nights: number
  overnight_rate_vnd: number
  overnight_charge_vnd: number
  total_vetc_ex_vat_vnd: number
  subtotal_a_vnd: number
  vat_percent: number
  vat_amount_vnd: number
  subtotal_b_vnd: number
  total_parking_bridge_vnd: number
  total_acv_airport_vnd: number
  bridge_parking_acv_reimburse_vnd: number
  grand_total_vnd: number
}

export interface BillingStatementBundleDto {
  view_mode?: BillingViewMode | string
  selected_customer_id?: string | null
  selected_sub_account_id?: string | null
  selected_sub_account_name?: string | null
  selected_driver_id?: string | null
  customer_grand_total_vnd?: number
  customer_contract_summaries?: CustomerContractBillingSummaryDto[]
  sub_account_summaries?: SubAccountUsageSummaryDto[]
  contract_rop_terms?: ContractBillingTermsDto | null
  contract_rop_calculation?: PaymentRequestCalculationDto | null
  terms: ContractBillingTermsDto
  bank_accounts: BankAccountInfoDto[]
  calculation: PaymentRequestCalculationDto
  activity_days: DailyActivityRowDto[]
  vetc_transactions: VetcTransactionDto[]
}

export interface RecentDriverReportSummaryDto {
  report_id: string
  report_date: string
  billing_month: string
  contract_id: string
  customer_profile_id?: string
  customer_name: string
  driver_id?: string
  vehicle_id: string
  plate_no: string
  driver_name: string
  work_start_time: string
  work_end_time: string
  odo_start_km: number
  odo_end_km: number
  distance_km: number
  leg_count: number
  parking_bridge_fee_vnd: number
  acv_airport_fee_vnd: number
  vetc_ex_vat_vnd: number
  refuel_odo_km: number
  refuel_station: string
  fuel_gasoline_liters: number
  fuel_diesel_liters: number
  operator_signed: boolean
  status: string
}

export interface ChecklistMetaItem {
  key: string
  col: 'left' | 'right'
  vi: string
  ja: string
  en: string
}

// Ordered as 8 rows x 2 columns matching `IMG_20261228_110042.jpg` (DAILY WORKING REPORT)
export const BILLING_CHECKLIST_16_PAIRS: Array<[ChecklistMetaItem, ChecklistMetaItem]> = [
  [
    { key: 'engine_oil', col: 'left', vi: 'Dầu máy', ja: 'エンジンオイル', en: 'Engine oil' },
    { key: 'brakes', col: 'right', vi: 'Phanh', ja: 'ブレーキ', en: 'Brakes' }
  ],
  [
    { key: 'brake_fluid', col: 'left', vi: 'Dầu phanh', ja: 'ブレーキオイル', en: 'Brake fluid' },
    { key: 'lights_system', col: 'right', vi: 'Hệ thống đèn xe', ja: 'ライト類', en: 'Lights system' }
  ],
  [
    { key: 'ac_system', col: 'left', vi: 'Điều hòa', ja: 'エアコン', en: 'Air conditioning' },
    { key: 'battery', col: 'right', vi: 'Ắc quy', ja: 'バッテリー', en: 'Battery' }
  ],
  [
    { key: 'power_steering_oil', col: 'left', vi: 'Dầu trợ lực tay lái', ja: 'パワステオイル', en: 'Power steering oil' },
    { key: 'engine_coolant', col: 'right', vi: 'Nước làm mát động cơ', ja: 'エンジン冷却水', en: 'Engine coolant' }
  ],
  [
    { key: 'transport_contract', col: 'left', vi: 'Hợp đồng vận chuyển', ja: '運送契約書', en: 'Transport contract' },
    { key: 'rental_contract', col: 'right', vi: 'Hợp đồng thuê xe', ja: '車両賃貸契約書', en: 'Rental contract' }
  ],
  [
    { key: 'vehicle_papers', col: 'left', vi: 'Giấy tờ xe', ja: '車検証・書類', en: 'Vehicle papers' },
    { key: 'tires_and_tools', col: 'right', vi: 'Lốp và dụng cụ lốp', ja: 'タイヤ・工具', en: 'Tires & tools' }
  ],
  [
    { key: 'clean_and_neat', col: 'left', vi: 'Xe sạch và gọn gàng', ja: '車内清掃・整頓', en: 'Clean & neat' },
    { key: 'seatbelts', col: 'right', vi: 'Dây an toàn', ja: 'シートベルト', en: 'Seatbelts' }
  ],
  [
    { key: 'wipers', col: 'left', vi: 'Gạt mưa', ja: 'ワイパー', en: 'Wipers' },
    { key: 'washer_fluid', col: 'right', vi: 'Nước rửa kính', ja: 'ウォッシャー液', en: 'Washer fluid' }
  ]
]
