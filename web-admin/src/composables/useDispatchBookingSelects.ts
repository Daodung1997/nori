import { computed, ref, type ComputedRef, type Ref } from 'vue'
import type {
  MasterSelectFetchParams,
  MasterSelectOption,
  MasterSelectPageResult
} from '~/components/nori/NoriMasterSelect.vue'
import { useNori } from '~/composables/useNori'
import { apiRequest, buildQuery } from '~/lib/noriApi'
import type {
  DispatchCustomerSelectItemDto,
  FormDriverOption,
  FormMemberOption,
  FormProfileOption,
  FormVehicleOption
} from '~/types/dispatch'

export interface DispatchBookingSelectContext {
  editId: Ref<string | null>
  activeDispatchCusProfileId: ComputedRef<string>
  getWindowParams: () => {
    startDate: string
    endDate: string
    startTime: string
    endTime: string
    driverId: string
    vehicleId: string
    targetDatesCsv?: string
  }
}

export function useDispatchBookingSelects(ctx: DispatchBookingSelectContext) {
  const { TODAY, bi, tri } = useNori()

  const selectedProfileCache = ref<Record<string, FormProfileOption>>({})
  const selectedDriverCache = ref<Record<string, FormDriverOption>>({})
  const selectedVehicleCache = ref<Record<string, FormVehicleOption>>({})

  const walkInTopOptions = computed<MasterSelectOption[]>(() => [
    {
      value: 'WALKIN',
      label: `👤 ${bi('Khách vãng lai (Không dùng App)', 'ビジター顧客（アプリ未登録）', 'Walk-in Guest (No App)')}`
    }
  ])

  function mapDispatchCustomerOption(it: DispatchCustomerSelectItemDto): MasterSelectOption {
    const prof: FormProfileOption = {
      id: it.id,
      code: it.code,
      name: it.name,
      type: it.type === 'corp' ? 'corp' : 'individual',
      primaryUserId: it.primaryUserId || ''
    }
    selectedProfileCache.value = { ...selectedProfileCache.value, [prof.id]: prof }
    const isCorp = prof.type === 'corp'
    const typeLabel = isCorp ? bi('Doanh nghiệp', '法人', 'Corporate') : bi('Cá nhân', '個人', 'Individual')
    return {
      value: `PROF:${prof.id}`,
      label: `${isCorp ? '🏢' : '👤'} ${prof.code} - ${prof.name}`,
      sublabel: [typeLabel, it.phone || ''].filter(Boolean).join(' · '),
      badge: isCorp ? bi('DN', '法人', 'Corp') : undefined,
      badgeTone: 'info',
      meta: { id: prof.id, code: prof.code, name: prof.name, type: prof.type, primaryUserId: prof.primaryUserId }
    }
  }

  async function fetchDispatchCustomerPage({
    page: p,
    perPage,
    q,
    currentValue,
    signal
  }: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
    const qs = buildQuery({
      kind: 'customer',
      page: p,
      per_page: perPage,
      q,
      ensure_value: currentValue && currentValue !== 'WALKIN' ? currentValue : undefined
    })
    const { status, envelope } = await apiRequest<{
      items: DispatchCustomerSelectItemDto[]
      total: number
      pinned?: DispatchCustomerSelectItemDto | null
    }>(`/dispatch/select-options${qs}`, { signal })
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(mapDispatchCustomerOption),
        total: envelope.data.total ?? 0,
        pinned: envelope.data.pinned ? mapDispatchCustomerOption(envelope.data.pinned) : null
      }
    }
    return { items: [], total: 0 }
  }

  async function resolveDispatchCustomerOption(val: string): Promise<MasterSelectOption | null> {
    if (!val || val === 'WALKIN') return null
    const res = await fetchDispatchCustomerPage({ page: 1, perPage: 1, q: '', currentValue: val })
    if (res.pinned && res.pinned.value === val) return res.pinned
    return res.items.find(o => o.value === val) || null
  }

  function mapDispatchMemberOption(u: FormMemberOption & { email?: string }): MasterSelectOption {
    const dept = tri(u, 'dept')
    return {
      value: u.id,
      label: `👤 ${u.id} - ${u.name} (${u.phone})`,
      sublabel: [u.companyCode, dept, u.email || ''].filter(Boolean).join(' · '),
      meta: { id: u.id, name: u.name, phone: u.phone, companyCode: u.companyCode, customerProfileId: u.customerProfileId }
    }
  }

  async function fetchDispatchMemberPage({
    page: p,
    perPage,
    q,
    currentValue,
    signal
  }: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
    const pid = ctx.activeDispatchCusProfileId.value
    if (!pid) return { items: [], total: 0 }
    const qs = buildQuery({
      kind: 'member',
      customer_profile_id: pid,
      page: p,
      per_page: perPage,
      q,
      ensure_value: currentValue || undefined
    })
    const { status, envelope } = await apiRequest<{
      items: Array<FormMemberOption & { email?: string }>
      total: number
      pinned?: (FormMemberOption & { email?: string }) | null
    }>(`/dispatch/select-options${qs}`, { signal })
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(mapDispatchMemberOption),
        total: envelope.data.total ?? 0,
        pinned: envelope.data.pinned ? mapDispatchMemberOption(envelope.data.pinned) : null
      }
    }
    return { items: [], total: 0 }
  }

  async function resolveDispatchMemberOption(val: string): Promise<MasterSelectOption | null> {
    if (!val || !ctx.activeDispatchCusProfileId.value) return null
    const res = await fetchDispatchMemberPage({ page: 1, perPage: 1, q: '', currentValue: val })
    if (res.pinned && res.pinned.value === val) return res.pinned
    return res.items.find(o => o.value === val) || null
  }

  function mapDispatchDriverOption(d: FormDriverOption & { phone?: string }): MasterSelectOption {
    selectedDriverCache.value = { ...selectedDriverCache.value, [d.id]: d }
    const win = ctx.getWindowParams()
    const langTag = d.langs?.length ? ` (${d.langs.join('/')})` : ''
    const platePart = d.defaultPlate ? `🚘 ${d.defaultPlate}` : bi('Xe dự phòng', '予備車', 'Spare')
    const reason = (d.conflictReason || '').toLowerCase()
    let badge: string | undefined
    let badgeTone: MasterSelectOption['badgeTone']
    if (d.hasConflict) {
      if (reason.includes('nghỉ phép')) {
        badge = `🟠 ${bi('Nghỉ phép', '休暇中', 'On Leave')}`
        badgeTone = 'warn'
      } else if (reason.includes('hợp đồng cố định')) {
        badge = `🔒 ${bi('HĐ cố định', '月極専属中', 'Fixed Contract')}`
        badgeTone = 'danger'
      } else {
        badge = `⛔ ${bi('Trùng chuyến', '予定重複', 'Busy')}`
        badgeTone = 'danger'
      }
    }
    return {
      value: d.id,
      label: `👤 ${d.id} - ${d.name} [${bi('Bằng', '免許', 'Lic')} ${d.license}]${langTag}`,
      sublabel: [d.phone || '', platePart, d.branch, d.hasConflict && d.conflictReason ? d.conflictReason : ''].filter(Boolean).join(' · '),
      badge,
      badgeTone,
      disabled: d.hasConflict && win.driverId !== d.id,
      meta: {
        id: d.id,
        name: d.name,
        license: d.license,
        defaultVeh: d.defaultVeh,
        defaultPlate: d.defaultPlate,
        hasConflict: d.hasConflict,
        conflictReason: d.conflictReason || ''
      }
    }
  }

  async function fetchDispatchDriverPage({
    page: p,
    perPage,
    q,
    currentValue,
    signal
  }: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
    const win = ctx.getWindowParams()
    const qs = buildQuery({
      kind: 'driver',
      page: p,
      per_page: perPage,
      q,
      customer_profile_id: ctx.activeDispatchCusProfileId.value || undefined,
      start_date: win.startDate || TODAY,
      end_date: win.endDate || win.startDate || TODAY,
      start_time: win.startTime || '08:00',
      end_time: win.endTime || '17:00',
      target_dates: win.targetDatesCsv || undefined,
      exclude_booking_id: ctx.editId.value || undefined,
      include_driver_id: win.driverId || undefined,
      ensure_value: currentValue || undefined
    })
    const { status, envelope } = await apiRequest<{
      items: Array<FormDriverOption & { phone?: string }>
      total: number
      pinned?: (FormDriverOption & { phone?: string }) | null
    }>(`/dispatch/select-options${qs}`, { signal })
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(mapDispatchDriverOption),
        total: envelope.data.total ?? 0,
        pinned: envelope.data.pinned ? mapDispatchDriverOption(envelope.data.pinned) : null
      }
    }
    return { items: [], total: 0 }
  }

  async function resolveDispatchDriverOption(val: string): Promise<MasterSelectOption | null> {
    if (!val) return null
    const res = await fetchDispatchDriverPage({ page: 1, perPage: 1, q: '', currentValue: val })
    if (res.pinned && res.pinned.value === val) return res.pinned
    return res.items.find(o => o.value === val) || null
  }

  function mapDispatchVehicleOption(v: FormVehicleOption): MasterSelectOption {
    selectedVehicleCache.value = { ...selectedVehicleCache.value, [v.id]: v }
    const win = ctx.getWindowParams()
    const targetEndIso = win.endDate || win.startDate || TODAY
    const isExpiredForTrip = Boolean(v.inspectionExpiryDate && v.inspectionExpiryDate < targetEndIso)
    const reason = (v.conflictReason || '').toLowerCase()
    let badge: string | undefined
    let badgeTone: MasterSelectOption['badgeTone']
    if (isExpiredForTrip || reason.includes('đăng kiểm')) {
      badge = `🛡️ ${bi('Quá hạn ĐK', '車検期限切れ', 'Insp. Expired')}`
      badgeTone = 'danger'
    } else if (v.hasConflict && reason.includes('bảo dưỡng')) {
      badge = `🔧 ${bi('Đang bảo dưỡng', '整備ロック中', 'Maintenance')}`
      badgeTone = 'danger'
    } else if (v.hasConflict && reason.includes('hợp đồng cố định')) {
      badge = `🔒 ${bi('HĐ cố định', '月極専属中', 'Fixed Contract')}`
      badgeTone = 'danger'
    } else if (v.hasConflict) {
      badge = `⛔ ${bi('Trùng chuyến', '予定重複', 'Busy')}`
      badgeTone = 'danger'
    } else if (v.inspectionStatus === 'DUE' || v.inspectionStatus === 'EXPIRING_SOON') {
      const dl = v.inspectionDaysLeft ?? 0
      badge = `⚠️ ${bi(`ĐK còn ${Math.max(0, dl)}d`, `車検残${Math.max(0, dl)}日`, `Insp ${Math.max(0, dl)}d`)}`
      badgeTone = 'warn'
    } else if (v.hasMonthlyOff) {
      badge = `🏖️ ${bi('Khách nghỉ (Mở Pool)', '月極運休(プール可)', 'Monthly-Off Pool')}`
      badgeTone = 'teal'
    }
    const isBlockedVeh = Boolean(v.hasConflict || isExpiredForTrip)
    const inspNote = v.inspectionExpiryDate && (isExpiredForTrip || v.inspectionStatus === 'DUE' || v.inspectionStatus === 'EXPIRING_SOON')
      ? bi(`Hạn ĐK: ${v.inspectionExpiryDate}`, `車検: ${v.inspectionExpiryDate}`, `Insp: ${v.inspectionExpiryDate}`)
      : ''
    return {
      value: v.id,
      label: `🚘 ${v.plate} - ${v.model} (${v.seats}c · ≥${v.minLicense})`,
      sublabel: [v.id, v.branch, inspNote, v.hasConflict && v.conflictReason ? v.conflictReason : ''].filter(Boolean).join(' · '),
      badge,
      badgeTone,
      disabled: isBlockedVeh && win.vehicleId !== v.id,
      meta: {
        id: v.id,
        plate: v.plate,
        model: v.model,
        seats: v.seats,
        minLicense: v.minLicense,
        branch: v.branch,
        inspectionExpiryDate: v.inspectionExpiryDate || '',
        inspectionStatus: v.inspectionStatus || 'VALID',
        hasMonthlyOff: v.hasMonthlyOff,
        hasConflict: v.hasConflict,
        conflictReason: v.conflictReason || ''
      }
    }
  }

  async function fetchDispatchVehiclePage({
    page: p,
    perPage,
    q,
    currentValue,
    signal
  }: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
    const win = ctx.getWindowParams()
    const qs = buildQuery({
      kind: 'vehicle',
      page: p,
      per_page: perPage,
      q,
      customer_profile_id: ctx.activeDispatchCusProfileId.value || undefined,
      start_date: win.startDate || TODAY,
      end_date: win.endDate || win.startDate || TODAY,
      start_time: win.startTime || '08:00',
      end_time: win.endTime || '17:00',
      target_dates: win.targetDatesCsv || undefined,
      exclude_booking_id: ctx.editId.value || undefined,
      include_vehicle_id: win.vehicleId || undefined,
      ensure_value: currentValue || undefined
    })
    const { status, envelope } = await apiRequest<{
      items: FormVehicleOption[]
      total: number
      pinned?: FormVehicleOption | null
    }>(`/dispatch/select-options${qs}`, { signal })
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(mapDispatchVehicleOption),
        total: envelope.data.total ?? 0,
        pinned: envelope.data.pinned ? mapDispatchVehicleOption(envelope.data.pinned) : null
      }
    }
    return { items: [], total: 0 }
  }

  async function resolveDispatchVehicleOption(val: string): Promise<MasterSelectOption | null> {
    if (!val) return null
    const res = await fetchDispatchVehiclePage({ page: 1, perPage: 1, q: '', currentValue: val })
    if (res.pinned && res.pinned.value === val) return res.pinned
    return res.items.find(o => o.value === val) || null
  }

  return {
    selectedProfileCache,
    selectedDriverCache,
    selectedVehicleCache,
    walkInTopOptions,
    fetchDispatchCustomerPage,
    resolveDispatchCustomerOption,
    fetchDispatchMemberPage,
    resolveDispatchMemberOption,
    fetchDispatchDriverPage,
    resolveDispatchDriverOption,
    fetchDispatchVehiclePage,
    resolveDispatchVehicleOption
  }
}
