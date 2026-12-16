import type {
  MasterSelectFetchParams,
  MasterSelectOption,
  MasterSelectPageResult
} from '~/components/nori/NoriMasterSelect.vue'
import { useNori } from '~/composables/useNori'
import { apiRequest, buildQuery } from '~/lib/noriApi'

export interface BranchMasterItemDto {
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
  status: string
}

export interface CustomerMasterItemDto {
  id: string
  code: string
  name: string
  type: 'corp' | 'individual'
  profile_type?: string
  phone?: string
  email?: string
  address?: string
  primary_user_id?: string | null
  primaryUserId?: string | null
}

export interface CustomerAccountMasterItemDto {
  id: string
  role: string
  name?: string
  full_name?: string
  phone: string
  email: string
  customer_code?: string | null
  customer_name?: string | null
  dept_vi?: string
  dept_ja?: string
  dept_en?: string
  status?: string
}

export interface DriverMasterItemDto {
  id: string
  name: string
  full_name?: string
  phone: string
  branch: string
  license: string
  langs: string[]
  default_veh?: string
  default_vehicle_plate?: string | null
  default_vehicle_model?: string | null
}

export interface VehicleMasterItemDto {
  id: string
  plate: string
  plate_no?: string
  model: string
  model_name?: string
  seats: number
  minLicense?: string
  min_license?: string
  branch: string
  paired_driver_id?: string | null
  paired_driver_name?: string | null
}

export function createBranchMasterLoader(options?: {
  activeOnly?: boolean
  valueField?: 'code' | 'id'
}) {
  const { tri } = useNori()
  const valField = options?.valueField ?? 'code'

  const toOption = (b: BranchMasterItemDto): MasterSelectOption => {
    const subParts = [
      tri(b, 'region'),
      b.manager ? `👤 ${b.manager}` : '',
      b.phone || ''
    ].filter(Boolean)
    return {
      value: valField === 'id' ? b.id : b.code,
      label: `${b.code} - ${tri(b, 'name')}`,
      sublabel: subParts.join(' · '),
      meta: {
        id: b.id,
        code: b.code,
        name_vi: b.name_vi,
        name_ja: b.name_ja,
        name_en: b.name_en,
        status: b.status
      }
    }
  }

  const fetchPage = async ({ page, perPage, q }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
    const qs = buildQuery({
      status: options?.activeOnly ? 'ACTIVE' : undefined,
      q,
      page,
      per_page: perPage
    })
    const { status, envelope } = await apiRequest<{
      items: BranchMasterItemDto[]
      total: number
    }>(`/branches${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(toOption),
        total: envelope.data.total ?? 0
      }
    }
    return { items: [], total: 0 }
  }

  const resolveSelected = async (val: string): Promise<MasterSelectOption | null> => {
    if (!val) return null
    const { status, envelope } = await apiRequest<BranchMasterItemDto>(
      `/branches/${encodeURIComponent(val)}`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      return toOption(envelope.data)
    }
    return null
  }

  return { fetchPage, resolveSelected, toOption }
}

export function createCustomerMasterLoader(options?: {
  profileType?: () => 'corp' | 'individual' | ''
  valueField?: 'code' | 'id'
  showTypeIcon?: boolean
}) {
  const valField = options?.valueField ?? 'code'

  const toOption = (c: CustomerMasterItemDto): MasterSelectOption => {
    const isCorp = (c.type || c.profile_type || '').toLowerCase() === 'corp'
    const prefix = options?.showTypeIcon ? (isCorp ? '🏢 ' : '👤 ') : ''
    const subParts = [c.phone || '', c.email || '', c.address || ''].filter(Boolean)
    return {
      value: valField === 'id' ? c.id : c.code,
      label: `${prefix}${c.code} - ${c.name}`,
      sublabel: subParts.join(' · '),
      meta: {
        id: c.id,
        code: c.code,
        name: c.name,
        type: isCorp ? 'corp' : 'individual',
        primaryUserId: c.primary_user_id || c.primaryUserId || ''
      }
    }
  }

  const fetchPage = async ({ page, perPage, q }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
    const pType = options?.profileType ? options.profileType() : ''
    const qs = buildQuery({
      profile_type: pType || undefined,
      q,
      page,
      per_page: perPage
    })
    const { status, envelope } = await apiRequest<{
      items: CustomerMasterItemDto[]
      total: number
    }>(`/customers${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(toOption),
        total: envelope.data.total ?? 0
      }
    }
    return { items: [], total: 0 }
  }

  const resolveSelected = async (val: string): Promise<MasterSelectOption | null> => {
    if (!val) return null
    const { status, envelope } = await apiRequest<{
      profile: CustomerMasterItemDto
    }>(`/customers/${encodeURIComponent(val)}?contracts_per_page=1&accounts_per_page=1`)
    if (status === 200 && envelope.ok && envelope.data?.profile) {
      return toOption(envelope.data.profile)
    }
    return null
  }

  return { fetchPage, resolveSelected, toOption }
}

export function createCustomerAccountMasterLoader(options?: {
  role?: () => string
  companyCode?: () => string
  status?: () => string
}) {
  const { tri } = useNori()

  const toOption = (u: CustomerAccountMasterItemDto): MasterSelectOption => {
    const displayName = u.name || u.full_name || u.id
    const dept = tri(
      {
        dept_vi: u.dept_vi || '',
        dept_ja: u.dept_ja || u.dept_vi || '',
        dept_en: u.dept_en || u.dept_vi || ''
      },
      'dept'
    )
    const subParts = [
      u.customer_code || '',
      dept,
      u.email || ''
    ].filter(Boolean)
    return {
      value: u.id,
      label: `${u.id} - ${displayName} (${u.phone})`,
      sublabel: subParts.join(' · '),
      meta: {
        id: u.id,
        role: u.role,
        name: displayName,
        phone: u.phone,
        email: u.email,
        companyCode: u.customer_code || ''
      }
    }
  }

  const fetchPage = async ({ page, perPage, q }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
    const qs = buildQuery({
      role: options?.role ? options.role() || undefined : undefined,
      company_code: options?.companyCode ? options.companyCode() || undefined : undefined,
      status: options?.status ? options.status() || undefined : undefined,
      q,
      page,
      per_page: perPage
    })
    const { status, envelope } = await apiRequest<{
      items: CustomerAccountMasterItemDto[]
      total: number
    }>(`/accounts/customers${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(toOption),
        total: envelope.data.total ?? 0
      }
    }
    return { items: [], total: 0 }
  }

  const resolveSelected = async (val: string): Promise<MasterSelectOption | null> => {
    if (!val) return null
    const { status, envelope } = await apiRequest<CustomerAccountMasterItemDto>(
      `/accounts/customers/${encodeURIComponent(val)}`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      return toOption(envelope.data)
    }
    return null
  }

  return { fetchPage, resolveSelected, toOption }
}

export function createDriverMasterLoader(options?: {
  decorateOption?: (d: DriverMasterItemDto, base: MasterSelectOption) => MasterSelectOption
}) {
  const { bi } = useNori()

  const toOption = (d: DriverMasterItemDto): MasterSelectOption => {
    const displayName = d.name || d.full_name || d.id
    const plateLabel = d.default_vehicle_plate
      ? `🚘 ${d.default_vehicle_plate}${d.default_vehicle_model ? ` (${d.default_vehicle_model})` : ''}`
      : bi('Xe dự phòng', '予備車', 'Spare')
    const langTag = d.langs?.length ? ` (${d.langs.join('/')})` : ''
    const base: MasterSelectOption = {
      value: d.id,
      label: `${d.id} - ${displayName} [${bi('Bằng', '免許', 'Lic')} ${d.license}]${langTag}`,
      sublabel: `${d.phone} · ${plateLabel} · ${d.branch}`,
      meta: {
        id: d.id,
        name: displayName,
        license: d.license,
        defaultVeh: d.default_veh || '',
        plate: d.default_vehicle_plate || '',
        vehicleModel: d.default_vehicle_model || '',
        branch: d.branch
      }
    }
    return options?.decorateOption ? options.decorateOption(d, base) : base
  }

  const fetchPage = async ({ page, perPage, q }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
    const qs = buildQuery({
      q,
      page,
      per_page: perPage
    })
    const { status, envelope } = await apiRequest<{
      items: DriverMasterItemDto[]
      total: number
    }>(`/drivers${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(toOption),
        total: envelope.data.total ?? 0
      }
    }
    return { items: [], total: 0 }
  }

  const resolveSelected = async (val: string): Promise<MasterSelectOption | null> => {
    if (!val) return null
    const { status, envelope } = await apiRequest<DriverMasterItemDto>(
      `/drivers/${encodeURIComponent(val)}`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      return toOption(envelope.data)
    }
    return null
  }

  return { fetchPage, resolveSelected, toOption }
}

export function createVehicleMasterLoader(options?: {
  decorateOption?: (v: VehicleMasterItemDto, base: MasterSelectOption) => MasterSelectOption
}) {
  const { bi } = useNori()

  const toOption = (v: VehicleMasterItemDto): MasterSelectOption => {
    const plate = v.plate || v.plate_no || v.id
    const model = v.model || v.model_name || ''
    const minLic = v.minLicense || v.min_license || 'B2'
    const pairInfo = v.paired_driver_name
      ? `👤 ${v.paired_driver_name}`
      : bi('Chưa gắn tài xế', '未割当', 'Unpaired')
    const base: MasterSelectOption = {
      value: v.id,
      label: `${plate} - ${model} (${v.seats}c · ≥${minLic})`,
      sublabel: `${v.id} · ${v.branch} · ${pairInfo}`,
      meta: {
        id: v.id,
        plate,
        model,
        seats: v.seats,
        minLicense: minLic,
        branch: v.branch,
        pairedDriverId: v.paired_driver_id || '',
        pairedDriverName: v.paired_driver_name || ''
      }
    }
    return options?.decorateOption ? options.decorateOption(v, base) : base
  }

  const fetchPage = async ({ page, perPage, q }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
    const qs = buildQuery({
      q,
      page,
      per_page: perPage
    })
    const { status, envelope } = await apiRequest<{
      items: VehicleMasterItemDto[]
      total: number
    }>(`/vehicles${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      return {
        items: (envelope.data.items || []).map(toOption),
        total: envelope.data.total ?? 0
      }
    }
    return { items: [], total: 0 }
  }

  const resolveSelected = async (val: string): Promise<MasterSelectOption | null> => {
    if (!val) return null
    const { status, envelope } = await apiRequest<VehicleMasterItemDto>(
      `/vehicles/${encodeURIComponent(val)}`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      return toOption(envelope.data)
    }
    return null
  }

  return { fetchPage, resolveSelected, toOption }
}
