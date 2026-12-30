import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import type { CustomerType, RentalModel, ToastType } from '~/types/nori'
import type { ContractFuelPriceMode, ContractFuelRevisionDto } from '~/types/billingReports'

export interface ProfileOptionDto {
  id: string
  code: string
  name: string
  type: CustomerType
  primaryUserId: string
}

export interface DriverOptionDto {
  id: string
  name: string
  license: string
  defaultVeh: string
  plate: string
  vehicleModel: string
  vehicleSeats?: number
  vehicleFuelType?: 'GASOLINE' | 'DIESEL' | string
  vehicleSuggestedNorm?: number
}

export interface FixedContractSlotDto {
  id: string
  name: string
  start_date: string
  end_date: string
  weekdays: string[]
  fixed_start_time: string
  fixed_end_time: string
  paired_driver_id: string
  eff_vehicle_id: string
}

export interface UserOptionDto {
  id: string
  role: string
  name: string
  phone: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  companyCode: string
}

export interface LoadedContractDto {
  id: string
  customer_code: string
  customer_type: CustomerType
  name: string
  model: RentalModel
  start_date: string
  end_date: string
  operating_weekdays: string[]
  fixed_start_time: string
  fixed_end_time: string
  default_route?: string
  default_maps_url?: string
  fixed_schedule_vi?: string
  fixed_maps_url?: string
  target_dept: string
  approver_account_id?: string | null
  paired_driver_id?: string | null
  daily_km_limit: number
  monthly_km_limit?: number
  excess_km_rate_vnd: number
  cca_no?: string
  cutoff_start_day?: number
  cutoff_end_day?: number
  base_monthly_fee_vnd?: number
  overtime_hourly_rate_vnd?: number
  weekend_start_time?: string
  weekend_end_time?: string
  sunday_holiday_extra_km?: number
  sunday_sub_day_rate_vnd?: number
  national_holiday_rate_vnd?: number
  overnight_rate_vnd?: number
  vat_percent?: number
  paired_vehicle_id?: string | null
  paired_vehicle_plate?: string | null
  paired_vehicle_fuel_type?: string
  paired_vehicle_suggested_norm?: number
  fuel_norm_l_per_100km?: number
  fuel_price_mode?: ContractFuelPriceMode | string
  fixed_fuel_price_ex_vat_vnd?: number
  fuel_terms_note?: string
  fuel_revisions?: ContractFuelRevisionDto[]
  contract_note: string
  assigned_account_ids: string[]
}

export function buildContractScheduleKey(params: {
  model: string
  contractStart: string
  contractEnd: string
  fixedStart: string
  fixedEnd: string
  weekdays: string[]
}): string {
  return `${params.model}|${params.contractStart}|${params.contractEnd}|${params.fixedStart}|${params.fixedEnd}|${[...params.weekdays].sort().join(',')}`
}

export function detectFixedPairConflict(params: {
  driverId: string
  model: RentalModel
  editId: string | null
  loadedPairedDriverId: string
  loadedScheduleKey: string
  contractStart: string
  contractEnd: string
  fixedStart: string
  fixedEnd: string
  weekdays: string[]
  todayIso: string
  drivers: DriverOptionDto[]
  fixedContracts: FixedContractSlotDto[]
}): FixedContractSlotDto | null {
  const { driverId, model, editId } = params
  if (!driverId || model !== 'fixed') return null
  if (editId && driverId === params.loadedPairedDriverId) {
    const curKey = buildContractScheduleKey(params)
    if (curKey === params.loadedScheduleKey) return null
  }
  const drv = params.drivers.find(d => d.id === driverId)
  const vehId = drv?.defaultVeh || ''
  const sd = params.contractStart || params.todayIso
  const ed = params.contractEnd || sd
  const fst = params.fixedStart || '07:30'
  const fet = params.fixedEnd || '17:30'
  if (ed < sd || fet <= fst) return null

  for (const ct of params.fixedContracts) {
    if (editId && ct.id === editId) continue
    const sameDrv = ct.paired_driver_id === driverId
    const sameVeh = Boolean(vehId && ct.eff_vehicle_id && ct.eff_vehicle_id === vehId)
    if (!sameDrv && !sameVeh) continue
    if (ct.end_date < sd || ct.start_date > ed) continue
    if (!(fst < ct.fixed_end_time && fet > ct.fixed_start_time)) continue
    const sharedDay = !params.weekdays.length
      || !ct.weekdays.length
      || params.weekdays.some(w => ct.weekdays.includes(w))
    if (!sharedDay) continue
    return ct
  }
  return null
}

export interface ContractFormReactiveState {
  cusType: CustomerType
  model: RentalModel
  profileCode: string
  sharedDept: string
  name: string
  contractStart: string
  contractEnd: string
  weekdays: string[]
  fixedStart: string
  fixedEnd: string
  defaultRoute: string
  defaultMapsUrl: string
  approverId: string
  pairDriver: string
  assignedUserIds: string[]
  limitKm: number
  monthlyLimitKm: number
  overRate: number
  ccaNo: string
  cutoffStartDay: number
  cutoffEndDay: number
  baseMonthlyFee: number
  overtimeHourlyRate: number
  weekendStart: string
  weekendEnd: string
  sundayRate: number
  nationalHolidayRate: number
  overnightRate: number
  vatPercent: number
  fuelNorm: number
  fuelPriceMode: ContractFuelPriceMode
  fixedFuelPriceExVat: number
  fuelTermsNote: string
  effectiveFromMonth: string
  contractNote: string
}

export function hydrateContractFormFromDto(params: {
  form: ContractFormReactiveState
  dto: LoadedContractDto
  isClone: boolean
  todayIso: string
  nextYearIso: string
  extraVehicleLabel: string
}): {
  fuelRevisions: ContractFuelRevisionDto[]
  pairedDriverId: string
  pairedVehicleId: string
  pairedVehiclePlate: string
  pairedVehicleFuelType: 'GASOLINE' | 'DIESEL'
  pairedVehicleSuggestedNorm: number
  scheduleKey: string
} {
  const { form, dto: c, isClone, todayIso, nextYearIso } = params
  form.cusType = c.customer_type || 'corp'
  form.profileCode = c.customer_code
  form.name = isClone ? `${c.name} (${params.extraVehicleLabel})` : c.name
  form.model = c.model
  form.sharedDept = c.target_dept || ''
  form.limitKm = c.daily_km_limit
  form.monthlyLimitKm = c.monthly_km_limit && c.monthly_km_limit > 0
    ? c.monthly_km_limit
    : (c.daily_km_limit * (c.operating_weekdays?.includes('sat') ? 26 : 22))
  form.overRate = c.excess_km_rate_vnd
  form.ccaNo = isClone ? '' : (c.cca_no || '')
  form.cutoffStartDay = c.cutoff_start_day || 1
  form.cutoffEndDay = c.cutoff_end_day || 31
  form.baseMonthlyFee = c.base_monthly_fee_vnd ?? 34500000
  form.overtimeHourlyRate = c.overtime_hourly_rate_vnd ?? 94000
  form.weekendStart = c.weekend_start_time || '08:00'
  form.weekendEnd = c.weekend_end_time || '17:00'
  form.sundayRate = c.sunday_sub_day_rate_vnd ?? 1470000
  form.nationalHolidayRate = c.national_holiday_rate_vnd ?? 1920000
  form.overnightRate = c.overnight_rate_vnd ?? 520000
  form.vatPercent = c.vat_percent ?? 8
  form.fuelNorm = Number(c.fuel_norm_l_per_100km) > 0
    ? Number(c.fuel_norm_l_per_100km)
    : (Number(c.paired_vehicle_suggested_norm) > 0 ? Number(c.paired_vehicle_suggested_norm) : 13)
  form.fuelPriceMode = c.fuel_price_mode === 'CONTRACT_FIXED' ? 'CONTRACT_FIXED' : 'MONTHLY_TABLE'
  form.fixedFuelPriceExVat = Number(c.fixed_fuel_price_ex_vat_vnd) > 0 ? Number(c.fixed_fuel_price_ex_vat_vnd) : 20843
  form.fuelTermsNote = c.fuel_terms_note || ''
  const revs = isClone ? [] : (c.fuel_revisions || [])
  form.effectiveFromMonth = isClone ? todayIso.slice(0, 7) : (revs[0]?.effective_month || todayIso.slice(0, 7))
  form.approverId = c.approver_account_id || ''
  form.pairDriver = c.paired_driver_id || ''
  form.assignedUserIds = [...(c.assigned_account_ids || [])]
  form.contractStart = isClone ? todayIso : (c.start_date || todayIso)
  form.contractEnd = isClone ? nextYearIso : (c.end_date || '2027-06-30')
  form.weekdays = c.operating_weekdays?.length ? [...c.operating_weekdays] : ['mon', 'tue', 'wed', 'thu', 'fri']
  form.fixedStart = c.fixed_start_time || '07:30'
  form.fixedEnd = c.fixed_end_time || '17:30'
  form.defaultRoute = c.default_route || c.fixed_schedule_vi || ''
  form.defaultMapsUrl = c.default_maps_url || c.fixed_maps_url || ''
  form.contractNote = c.contract_note || ''

  return {
    fuelRevisions: revs,
    pairedDriverId: isClone ? '' : (c.paired_driver_id || ''),
    pairedVehicleId: isClone ? '' : (c.paired_vehicle_id || ''),
    pairedVehiclePlate: isClone ? '' : (c.paired_vehicle_plate || ''),
    pairedVehicleFuelType: String(c.paired_vehicle_fuel_type || 'GASOLINE').toUpperCase() === 'DIESEL' ? 'DIESEL' : 'GASOLINE',
    pairedVehicleSuggestedNorm: Number(c.paired_vehicle_suggested_norm) > 0 ? Number(c.paired_vehicle_suggested_norm) : 13,
    scheduleKey: isClone
      ? ''
      : buildContractScheduleKey({
          model: form.model,
          contractStart: form.contractStart,
          contractEnd: form.contractEnd,
          fixedStart: form.fixedStart,
          fixedEnd: form.fixedEnd,
          weekdays: form.weekdays
        })
  }
}

export function buildContractApiPayload(params: {
  form: ContractFormReactiveState
  customerProfileId: string
  pairedVehicleId: string
  standardWorkingDays: number
  todayIso: string
  nextYearIso: string
}): Record<string, unknown> {
  const { form, todayIso, nextYearIso } = params
  return {
    customer_profile_id: params.customerProfileId,
    name: form.name.trim(),
    rental_model: form.model.toUpperCase(),
    start_date: form.model === 'spot' ? todayIso : form.contractStart,
    end_date: form.model === 'spot' ? nextYearIso : form.contractEnd,
    operating_weekdays: form.model === 'spot' ? [] : [...form.weekdays],
    fixed_start_time: form.model === 'spot' ? '07:30' : form.fixedStart,
    fixed_end_time: form.model === 'spot' ? '17:30' : form.fixedEnd,
    default_route: form.defaultRoute.trim(),
    default_maps_url: form.defaultMapsUrl.trim(),
    target_dept: form.model === 'shared' ? form.sharedDept.trim() : '',
    approver_account_id: form.model === 'shared' ? (form.approverId || undefined) : undefined,
    paired_driver_id: form.model === 'spot' ? undefined : (form.pairDriver || undefined),
    paired_vehicle_id: params.pairedVehicleId || undefined,
    km_calc_mode: form.model === 'spot' ? 'DAILY' : 'MONTHLY_POOL',
    daily_km_limit: Number(form.limitKm) || 100,
    monthly_km_limit: form.model === 'spot'
      ? 0
      : (Number(form.monthlyLimitKm) || ((Number(form.limitKm) || 100) * params.standardWorkingDays)),
    excess_km_rate_vnd: Number(form.overRate) || 15000,
    cca_no: form.ccaNo.trim() || undefined,
    cutoff_start_day: Number(form.cutoffStartDay) || 1,
    cutoff_end_day: Number(form.cutoffEndDay) || 31,
    base_monthly_fee_vnd: Math.max(0, Number(form.baseMonthlyFee) || 0),
    overtime_hourly_rate_vnd: Math.max(0, Number(form.overtimeHourlyRate) || 0),
    weekend_start_time: form.weekendStart || '08:00',
    weekend_end_time: form.weekendEnd || '17:00',
    sunday_sub_day_rate_vnd: Math.max(0, Number(form.sundayRate) || 0),
    national_holiday_rate_vnd: Math.max(0, Number(form.nationalHolidayRate) || 0),
    overnight_rate_vnd: Math.max(0, Number(form.overnightRate) || 0),
    vat_percent: Number(form.vatPercent) >= 0 ? Number(form.vatPercent) : 8,
    fuel_norm_l_per_100km: Number(form.fuelNorm) > 0 ? Number(form.fuelNorm) : 13,
    fuel_price_mode: form.fuelPriceMode,
    fixed_fuel_price_ex_vat_vnd: form.fuelPriceMode === 'CONTRACT_FIXED'
      ? Math.max(0, Math.round(Number(form.fixedFuelPriceExVat) || 0))
      : 0,
    fuel_terms_note: form.fuelTermsNote.trim(),
    effective_from_month: form.effectiveFromMonth || todayIso.slice(0, 7),
    contract_note: form.contractNote.trim(),
    assigned_account_ids: form.model === 'shared' ? [] : [...form.assignedUserIds]
  }
}

export type ContractField =
  | 'name'
  | 'contractStart'
  | 'contractEnd'
  | 'weekdays'
  | 'fixedStart'
  | 'fixedEnd'
  | 'approverId'
  | 'pairDriver'
  | 'assignedUserIds'
  | 'limitKm'
  | 'overRate'
  | 'defaultMapsUrl'

export function createDefaultContractFormState(todayIso: string, nextYearIso: string): ContractFormReactiveState {
  return {
    cusType: 'corp',
    model: 'fixed',
    profileCode: 'SAKURA-VN',
    sharedDept: '',
    name: '',
    contractStart: todayIso,
    contractEnd: nextYearIso,
    weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'],
    fixedStart: '07:30',
    fixedEnd: '17:30',
    defaultRoute: '',
    defaultMapsUrl: '',
    approverId: '',
    pairDriver: '',
    assignedUserIds: [],
    limitKm: 100,
    monthlyLimitKm: 2200,
    overRate: 15000,
    ccaNo: '',
    cutoffStartDay: 1,
    cutoffEndDay: 31,
    baseMonthlyFee: 34500000,
    overtimeHourlyRate: 94000,
    weekendStart: '08:00',
    weekendEnd: '17:00',
    sundayRate: 1470000,
    nationalHolidayRate: 1920000,
    overnightRate: 520000,
    vatPercent: 8,
    fuelNorm: 13,
    fuelPriceMode: 'MONTHLY_TABLE',
    fixedFuelPriceExVat: 20843,
    fuelTermsNote: '',
    effectiveFromMonth: todayIso.slice(0, 7),
    contractNote: ''
  }
}

export function resolvePairedDriverVehicleMeta(params: {
  editId: string | null
  pairDriver: string
  loadedPairedDriverId: string
  loadedPairedVehicleId: string
  loadedPairedVehiclePlate: string
  loadedPairedVehicleFuelType: 'GASOLINE' | 'DIESEL'
  loadedPairedVehicleSuggestedNorm: number
  drivers: DriverOptionDto[]
}): {
  plate: string
  fuelType: 'GASOLINE' | 'DIESEL'
  suggestedNorm: number
} {
  if (
    params.editId
    && params.pairDriver === params.loadedPairedDriverId
    && (params.loadedPairedVehicleId || params.loadedPairedVehiclePlate)
  ) {
    return {
      plate: params.loadedPairedVehiclePlate,
      fuelType: params.loadedPairedVehicleFuelType,
      suggestedNorm: params.loadedPairedVehicleSuggestedNorm
    }
  }
  const drv = params.drivers.find(d => d.id === params.pairDriver)
  return {
    plate: drv?.plate || '',
    fuelType: String(drv?.vehicleFuelType || 'GASOLINE').toUpperCase() === 'DIESEL' ? 'DIESEL' : 'GASOLINE',
    suggestedNorm: Number(drv?.vehicleSuggestedNorm) > 0 ? Number(drv?.vehicleSuggestedNorm) : 13
  }
}

export function computeContractAutoTitle(
  profileName: string,
  model: RentalModel,
  bi: (vi: string, ja: string, en: string) => string
): string {
  const suffix = model === 'shared'
    ? bi('Xe chung phòng ban', '部署共有車両', 'Shared Car')
    : model === 'fixed'
      ? bi('Thuê tháng cố định', '月極専属車両', 'Dedicated Monthly')
      : bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental')
  return `${profileName} — ${suffix}`
}

export function validateContractFormFields(params: {
  form: ContractFormReactiveState
  pairHit: FixedContractSlotDto | null
  bi: (vi: string, ja: string, en: string) => string
  msgText: (id: string, fieldArg?: string | [string, string, string]) => string
}): Record<ContractField, string> {
  const { form, pairHit, bi, msgText } = params
  const nonSpot = form.model !== 'spot'
  const lim = Number(form.limitKm)
  const rate = Number(form.overRate)
  return {
    name: !form.name.trim()
      ? msgText('MSG-COM-E02', ['Tên gói hợp đồng', '契約プラン名', 'Contract Package Name'])
      : '',
    contractStart: nonSpot && !form.contractStart
      ? msgText('MSG-COM-E02', ['Ngày bắt đầu hợp đồng', '契約開始日', 'Contract Start Date'])
      : '',
    contractEnd: nonSpot
      ? (!form.contractEnd
          ? msgText('MSG-COM-E02', ['Ngày kết thúc hợp đồng', '契約終了日', 'Contract End Date'])
          : (form.contractStart && form.contractEnd < form.contractStart
              ? bi('Ngày kết thúc phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
              : ''))
      : '',
    weekdays: nonSpot && !form.weekdays.length
      ? msgText('MSG-COM-E02', ['Ngày chạy trong tuần', '運行曜日', 'Operating Weekdays'])
      : '',
    fixedStart: nonSpot && !form.fixedStart
      ? msgText('MSG-COM-E02', ['Giờ đón cố định', '固定開始時刻', 'Fixed Start Time'])
      : '',
    fixedEnd: nonSpot
      ? (!form.fixedEnd
          ? msgText('MSG-COM-E02', ['Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time'])
          : (form.fixedStart && form.fixedEnd <= form.fixedStart
              ? bi('Giờ kết thúc phải lớn hơn giờ bắt đầu.', '終了時刻は開始時刻より後にしてください。', 'End time must be after start time.')
              : ''))
      : '',
    approverId: form.model === 'shared' && !form.approverId
      ? msgText('MSG-COM-E02', ['Người phê duyệt xe dùng chung', '共用車承認者', 'Shared-Car Approver'])
      : '',
    pairDriver: pairHit
      ? bi(
          `Tài xế / Xe này đã gắn cố định cho hợp đồng ${pairHit.id} (${pairHit.name}) khung giờ ${pairHit.fixed_start_time}–${pairHit.fixed_end_time}.`,
          `この運転手・車両は固定契約 ${pairHit.id}（${pairHit.fixed_start_time}–${pairHit.fixed_end_time}）に既に割り当てられています。`,
          `This driver/vehicle is already bound to fixed contract ${pairHit.id} (${pairHit.fixed_start_time}–${pairHit.fixed_end_time}).`
        )
      : '',
    assignedUserIds: form.model === 'fixed' && !form.assignedUserIds.length
      ? msgText('MSG-COM-E02', ['Người sử dụng xe cố định', '固定車利用者', 'Assigned User(s)'])
      : '',
    limitKm: Number.isNaN(lim) || lim <= 0
      ? bi('Định mức Km phải lớn hơn 0.', '距離上限は1以上で入力してください。', 'Daily Km limit must be greater than 0.')
      : '',
    overRate: Number.isNaN(rate) || rate < 0
      ? bi('Đơn giá vượt Km không được âm.', '超過単価は0以上で入力してください。', 'Excess Km rate cannot be negative.')
      : '',
    defaultMapsUrl: form.defaultMapsUrl.trim() && !/^https?:\/\/\S+$/i.test(form.defaultMapsUrl.trim())
      ? bi('Link Google Maps phải bắt đầu bằng http:// hoặc https://', 'URLは http:// または https:// で始まる必要があります。', 'Maps URL must start with http:// or https://')
      : ''
  }
}

export function applyLatestRevisionToContractForm(
  form: ContractFormReactiveState,
  revisions: ContractFuelRevisionDto[]
): void {
  const latest = revisions[0]
  if (!latest) return
  form.effectiveFromMonth = latest.effective_month
  form.fuelNorm = latest.fuel_norm_l_per_100km
  form.fuelPriceMode = latest.fuel_price_mode === 'CONTRACT_FIXED' ? 'CONTRACT_FIXED' : 'MONTHLY_TABLE'
  form.fixedFuelPriceExVat = latest.fixed_fuel_price_ex_vat_vnd || 0
  form.fuelTermsNote = latest.note || ''
}

export async function submitContractSaveRequest(params: {
  editId: string | null
  form: ContractFormReactiveState
  profile: ProfileOptionDto
  drivers: DriverOptionDto[]
  loadedPairedDriverId: string
  loadedPairedVehicleId: string
  standardWorkingDays: number
  todayIso: string
  nextYearIso: string
  backMode: string
  touchPairDriver: () => void
  toast: (msgOrCode: string, type?: ToastType) => void
}): Promise<{ path: string, query: Record<string, string> } | null> {
  const { editId, form, profile, todayIso, nextYearIso } = params
  const pairedDrvObj = form.model !== 'spot' && form.pairDriver
    ? params.drivers.find(d => d.id === form.pairDriver) || null
    : null
  const pairedVehId = (editId && form.pairDriver === params.loadedPairedDriverId && params.loadedPairedVehicleId)
    ? params.loadedPairedVehicleId
    : (pairedDrvObj ? pairedDrvObj.defaultVeh : '')

  markLocalSyncActivity()
  const isCreatingNew = !editId
  const { status, envelope } = await apiRequest<{
    contract_id?: string
    generated_count?: number
    generated_month?: string
  }>(editId ? `/contracts/${encodeURIComponent(editId)}` : '/contracts', {
    method: editId ? 'PUT' : 'POST',
    body: buildContractApiPayload({
      form,
      customerProfileId: profile.id,
      pairedVehicleId: pairedVehId,
      standardWorkingDays: params.standardWorkingDays,
      todayIso,
      nextYearIso
    })
  })
  if (status !== 200 || !envelope.ok) {
    params.touchPairDriver()
    params.toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    return null
  }

  let generatedCount = typeof envelope.data?.generated_count === 'number' ? envelope.data.generated_count : undefined
  const targetYm = (form.contractStart && form.contractStart > todayIso ? form.contractStart : todayIso).slice(0, 7)
  let generatedYm = envelope.data?.generated_month || targetYm

  if (isCreatingNew && form.model === 'fixed' && generatedCount === undefined && envelope.data?.contract_id) {
    try {
      const genRes = await apiRequest<{ generated_count: number }>(
        `/contracts/${encodeURIComponent(envelope.data.contract_id)}/generate-monthly-bookings`,
        { method: 'POST', body: { year_month: targetYm } }
      )
      if (genRes.status === 200 && genRes.envelope.ok && genRes.envelope.data) {
        generatedCount = genRes.envelope.data.generated_count
        generatedYm = targetYm
      }
    } catch { /* Ignore fallback generation outside month */ }
  }

  const extraQuery: Record<string, string> = { saved_contract: '1' }
  if (isCreatingNew && typeof generatedCount === 'number' && generatedCount > 0) {
    extraQuery.generated = String(generatedCount)
    extraQuery.ym = generatedYm
  }
  return params.backMode === 'detail'
    ? { path: '/customers/detail', query: { code: profile.code, ...extraQuery } }
    : { path: '/contracts', query: extraQuery }
}

export async function deleteContractFuelRevisionRequest(params: {
  editId: string
  effectiveMonth: string
  form: ContractFormReactiveState
  revisions: ContractFuelRevisionDto[]
  toast: (msgOrCode: string, type?: ToastType) => void
}): Promise<ContractFuelRevisionDto[]> {
  markLocalSyncActivity()
  const { status, envelope } = await apiRequest(
    `/contracts/${encodeURIComponent(params.editId)}/fuel-revisions/${encodeURIComponent(params.effectiveMonth)}`,
    { method: 'DELETE' }
  )
  if (status === 200 && envelope.ok) {
    const next = params.revisions.filter(r => r.effective_month !== params.effectiveMonth)
    applyLatestRevisionToContractForm(params.form, next)
    params.toast('MSG-COM-S01', 'Success')
    return next
  }
  params.toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
  return params.revisions
}
