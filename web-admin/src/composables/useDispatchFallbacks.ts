import { apiRequest, buildQuery } from '~/lib/noriApi'
import {
  buildIsoDates,
  parseClockMinutes,
  type AvailDriverRowDto,
  type AvailSlotTripDto,
  type AvailVehSummaryDto,
  type AvailVehicleCellDto,
  type AvailVehicleMatrixRowDto,
  type MatrixCell,
  type MatrixRowDto,
  type MatrixTripCell
} from '~/types/dispatch'

interface BootstrapCustomerFallback {
  customerProfiles?: Array<{
    id: string
    type: string
    code: string
    name: string
    phone?: string
  }>
  users?: Array<{
    id: string
    role?: string
    status?: string
    name: string
    phone?: string
    email?: string
    dept_vi?: string
    cusProfileId?: string | null
    branch?: string
  }>
  contracts?: Array<{
    id: string
    cusProfileId: string
    model: string
    pairDriver?: string
    pairVehicle?: string
    assignedUserIds?: string[]
  }>
  vehicles?: Array<{
    id: string
    plate: string
    branch: string
  }>
  drivers?: Array<{
    id: string
    name: string
  }>
  bookings?: Array<{
    id: string
    bookingNo: string
    cusId?: string | null
    cusProfileId?: string | null
    userId?: string | null
    date: string
    endDate?: string
    start: string
    end: string
    type: string
    status: string
    colorState: string
    mailSent?: boolean
    passenger: string
    branch?: string
    driverId?: string
    vehicleId?: string
  }>
  monthlyOffPool?: Array<{
    contractId?: string
    vehicleId?: string
    date: string
  }>
}

export async function synthesizeCustomerMatrixFallback(params: {
  fromDate: string
  days: number
  branchFilter: string
  searchKw: string
  page: number
  pageSize: number
}): Promise<{ dates: string[], rows: MatrixRowDto[], total: number }> {
  const dates = buildIsoDates(params.fromDate, params.days)
  const endDate = dates[dates.length - 1] || params.fromDate
  const { status, envelope } = await apiRequest<BootstrapCustomerFallback>('/bootstrap')
  if (status !== 200 || !envelope.ok || !envelope.data) {
    return { dates, rows: [], total: 0 }
  }
  const snap = envelope.data
  const vehMap = new Map((snap.vehicles || []).map(v => [v.id, v]))
  const drvMap = new Map((snap.drivers || []).map(d => [d.id, d.name]))
  const contracts = snap.contracts || []
  const bookings = (snap.bookings || []).filter(
    b => !['draft', 'rejected', 'cancelled'].includes((b.status || '').toLowerCase())
      && !((b.endDate || b.date) < params.fromDate || b.date > endDate)
  )
  const moffs = snap.monthlyOffPool || []
  const brFilter = params.branchFilter.trim().toUpperCase()
  const kw = params.searchKw.trim().toLowerCase()

  const allProfiles = (snap.customerProfiles || []).filter((cp) => {
    const cpContracts = contracts.filter(c => c.cusProfileId === cp.id)
    const cpBookings = bookings.filter(b => b.cusProfileId === cp.id)
    if (brFilter) {
      const hasBrBooking = cpBookings.some(b => (b.branch || '').toUpperCase() === brFilter)
      const hasBrVeh = cpContracts.some((ct) => {
        const v = ct.pairVehicle ? vehMap.get(ct.pairVehicle) : undefined
        return v && (v.branch || '').toUpperCase() === brFilter
      })
      if (!hasBrBooking && !hasBrVeh) return false
    }
    if (kw) {
      const selfHit = [cp.name, cp.code, cp.id, cp.phone || ''].some(s => s.toLowerCase().includes(kw))
      const bkHit = cpBookings.some((b) => {
        const plate = b.vehicleId ? (vehMap.get(b.vehicleId)?.plate || '') : ''
        const dname = b.driverId ? (drvMap.get(b.driverId) || '') : ''
        return [b.bookingNo, b.passenger, plate, dname].some(s => (s || '').toLowerCase().includes(kw))
      })
      if (!selfHit && !bkHit) return false
    }
    return true
  })

  allProfiles.sort((a, b) => {
    const aHasBk = bookings.some(x => x.cusProfileId === a.id) ? 0 : 1
    const bHasBk = bookings.some(x => x.cusProfileId === b.id) ? 0 : 1
    if (aHasBk !== bHasBk) return aHasBk - bHasBk
    const aCorp = (a.type || '').toLowerCase() === 'corp' ? 0 : 1
    const bCorp = (b.type || '').toLowerCase() === 'corp' ? 0 : 1
    if (aCorp !== bCorp) return aCorp - bCorp
    if (b.id.length !== a.id.length) return b.id.length - a.id.length
    return b.id.localeCompare(a.id)
  })

  const total = allProfiles.length
  const startIdx = (params.page - 1) * params.pageSize
  const slice = allProfiles.slice(startIdx, startIdx + params.pageSize)

  const rows: MatrixRowDto[] = slice.map((cp) => {
    const cpContracts = contracts.filter(c => c.cusProfileId === cp.id)
    const primaryCt = cpContracts[0]
    const pairedVeh = primaryCt?.pairVehicle ? vehMap.get(primaryCt.pairVehicle) : undefined
    const pairedDriver = primaryCt?.pairDriver ? (drvMap.get(primaryCt.pairDriver) || '') : ''
    const cpBookings = bookings.filter(
      b => b.cusProfileId === cp.id && (!brFilter || (b.branch || '').toUpperCase() === brFilter)
    )
    const fixedVehIds = new Set(
      cpContracts.filter(c => (c.model || '').toLowerCase() === 'fixed' && c.pairVehicle).map(c => c.pairVehicle!)
    )
    const ctIds = new Set(cpContracts.map(c => c.id))

    const cells: MatrixCell[] = dates.map((day) => {
      const isMoff = moffs.some(
        m => m.date === day && ((m.contractId && ctIds.has(m.contractId)) || (m.vehicleId && fixedVehIds.has(m.vehicleId)))
      )
      const dayTrips: MatrixTripCell[] = cpBookings
        .filter((b) => {
          const bEnd = b.endDate || b.date
          if (day < b.date || day > bEnd) return false
          if ((b.type || '').toLowerCase() === 'fixed' && b.vehicleId) {
            const vOff = moffs.some(m => m.date === day && m.vehicleId === b.vehicleId)
            if (vOff) return false
          }
          return true
        })
        .map(b => ({
          id: b.id,
          bookingNo: b.bookingNo || b.id,
          passenger: b.passenger,
          type: (b.type || 'spot').toLowerCase(),
          status: (b.status || 'confirmed').toLowerCase(),
          colorState: (b.colorState || 'green').toLowerCase(),
          mailSent: Boolean(b.mailSent),
          start: b.start,
          end: b.end,
          driverName: b.driverId ? (drvMap.get(b.driverId) || '') : '',
          vehiclePlate: b.vehicleId ? (vehMap.get(b.vehicleId)?.plate || '') : ''
        }))

      const firstTrip = dayTrips[0]
      const state = firstTrip
        ? (firstTrip.colorState || 'green').toUpperCase()
        : (isMoff ? 'MONTHLY_OFF' : 'EMPTY')

      return {
        date: day,
        state,
        monthlyOff: isMoff,
        trips: dayTrips
      }
    })

    return {
      id: cp.id,
      name: cp.name,
      customer_name: cp.name,
      customerCode: cp.code,
      profileType: (cp.type || '').toLowerCase() === 'corp' ? 'corp' : 'individual',
      rentalModel: (primaryCt?.model || 'spot').toLowerCase(),
      branch: pairedVeh?.branch || cpBookings[0]?.branch || 'HN',
      phone: cp.phone || '',
      pairedPlate: pairedVeh?.plate || '',
      pairedDriver,
      monthTripCount: cpBookings.length,
      cells
    }
  })

  return { dates, rows, total }
}

export async function synthesizeCustomerAccountMatrixFallback(params: {
  fromDate: string
  days: number
  branchFilter: string
  searchKw: string
  page: number
  pageSize: number
}): Promise<{ dates: string[], rows: MatrixRowDto[], total: number }> {
  const dates = buildIsoDates(params.fromDate, params.days)
  const endDate = dates[dates.length - 1] || params.fromDate
  const { status, envelope } = await apiRequest<BootstrapCustomerFallback>('/bootstrap')
  if (status !== 200 || !envelope.ok || !envelope.data) {
    return { dates, rows: [], total: 0 }
  }
  const snap = envelope.data
  const profMap = new Map((snap.customerProfiles || []).map(p => [p.id, p]))
  const vehMap = new Map((snap.vehicles || []).map(v => [v.id, v]))
  const drvMap = new Map((snap.drivers || []).map(d => [d.id, d.name]))
  const contracts = snap.contracts || []
  const bookings = (snap.bookings || []).filter(
    b => !['draft', 'rejected', 'cancelled'].includes((b.status || '').toLowerCase())
      && !((b.endDate || b.date) < params.fromDate || b.date > endDate)
  )
  const moffs = snap.monthlyOffPool || []
  const brFilter = params.branchFilter.trim().toUpperCase()
  const kw = params.searchKw.trim().toLowerCase()

  const rawUsers = (snap.users || []).filter((u) => {
    const r = (u.role || '').toUpperCase()
    return ['R03', 'R04', 'R05'].includes(r) && (u.status || 'active').toUpperCase() !== 'LOCKED'
  })

  const filtered = rawUsers.filter((u) => {
    const cp = u.cusProfileId ? profMap.get(u.cusProfileId) : undefined
    const cpBookings = bookings.filter(b => b.userId === u.id || (cp && b.cusProfileId === cp.id))
    const cpContracts = cp ? contracts.filter(c => c.cusProfileId === cp.id) : []
    if (brFilter) {
      const ownBr = (u.branch || '').toUpperCase() === brFilter
      const hasBrBk = cpBookings.some(b => (b.branch || '').toUpperCase() === brFilter)
      const hasBrVeh = cpContracts.some((ct) => {
        const v = ct.pairVehicle ? vehMap.get(ct.pairVehicle) : undefined
        return Boolean(v && (v.branch || '').toUpperCase() === brFilter)
      })
      if (!ownBr && !hasBrBk && !hasBrVeh) return false
    }
    if (kw) {
      const selfHit = [
        u.name,
        u.id,
        u.phone || '',
        u.email || '',
        u.dept_vi || '',
        cp?.name || '',
        cp?.code || '',
        cp?.id || ''
      ].some(s => s.toLowerCase().includes(kw))
      const bkHit = cpBookings.some((b) => {
        const plate = b.vehicleId ? (vehMap.get(b.vehicleId)?.plate || '') : ''
        const dname = b.driverId ? (drvMap.get(b.driverId) || '') : ''
        return [b.bookingNo, b.passenger, plate, dname].some(s => (s || '').toLowerCase().includes(kw))
      })
      if (!selfHit && !bkHit) return false
    }
    return true
  })

  const groupCountMap = new Map<string, number>()
  for (const u of filtered) {
    const gKey = u.cusProfileId || `ORPHAN:${u.id}`
    groupCountMap.set(gKey, (groupCountMap.get(gKey) || 0) + 1)
  }

  filtered.sort((a, b) => {
    const cpA = a.cusProfileId ? profMap.get(a.cusProfileId) : undefined
    const cpB = b.cusProfileId ? profMap.get(b.cusProfileId) : undefined
    const gKeyA = a.cusProfileId || `ORPHAN:${a.id}`
    const gKeyB = b.cusProfileId || `ORPHAN:${b.id}`
    const aHasBk = bookings.some(x => (cpA ? x.cusProfileId === cpA.id : x.userId === a.id)) ? 0 : 1
    const bHasBk = bookings.some(x => (cpB ? x.cusProfileId === cpB.id : x.userId === b.id)) ? 0 : 1
    if (aHasBk !== bHasBk) return aHasBk - bHasBk
    const aCorp = (cpA?.type || '').toLowerCase() === 'corp' ? 0 : 1
    const bCorp = (cpB?.type || '').toLowerCase() === 'corp' ? 0 : 1
    if (aCorp !== bCorp) return aCorp - bCorp
    const cntDiff = (groupCountMap.get(gKeyB) || 1) - (groupCountMap.get(gKeyA) || 1)
    if (cntDiff !== 0) return cntDiff
    const codeDiff = (cpA?.code || '').toUpperCase().localeCompare((cpB?.code || '').toUpperCase())
    if (codeDiff !== 0) return codeDiff
    const grpDiff = gKeyA.localeCompare(gKeyB)
    if (grpDiff !== 0) return grpDiff
    const roleRank = (r?: string) => (r === 'R03' ? 0 : r === 'R04' ? 1 : 2)
    const rDiff = roleRank(a.role) - roleRank(b.role)
    if (rDiff !== 0) return rDiff
    return (a.name || '').localeCompare(b.name || '') || a.id.localeCompare(b.id)
  })

  const total = filtered.length
  const startIdx = (params.page - 1) * params.pageSize
  const slice = filtered.slice(startIdx, startIdx + params.pageSize)

  const rows: MatrixRowDto[] = slice.map((u) => {
    const cp = u.cusProfileId ? profMap.get(u.cusProfileId) : undefined
    const isCorp = (cp?.type || '').toLowerCase() === 'corp'
    const gKey = u.cusProfileId || `ORPHAN:${u.id}`
    const cpContracts = cp ? contracts.filter(c => c.cusProfileId === cp.id) : []
    const personalCts = cpContracts.filter(c => !isCorp || (c.assignedUserIds || []).includes(u.id))
    const primaryCt = personalCts[0]
    const pairedVeh = primaryCt?.pairVehicle ? vehMap.get(primaryCt.pairVehicle) : undefined
    const pairedDriver = primaryCt?.pairDriver ? (drvMap.get(primaryCt.pairDriver) || '') : ''
    const accNameLow = (u.name || '').trim().toLowerCase()
    const colleagueNames = new Set(
      isCorp && cp
        ? rawUsers
            .filter(o => o.cusProfileId === cp.id && o.id !== u.id)
            .map(o => (o.name || '').trim().toLowerCase())
            .filter(Boolean)
        : []
    )
    const personalCtIds = new Set(personalCts.map(c => c.id))
    const personalFixedVehIds = new Set(
      personalCts.filter(c => (c.model || '').toLowerCase() === 'fixed' && c.pairVehicle).map(c => c.pairVehicle!)
    )
    const groupTripCount = bookings.filter(b => (cp ? b.cusProfileId === cp.id : b.userId === u.id)).length
    const accBookings = bookings.filter((b) => {
      if (brFilter && (b.branch || '').toUpperCase() !== brFilter) return false
      const paxLow = (b.passenger || '').trim().toLowerCase()
      if (paxLow && colleagueNames.has(paxLow)) return false
      if (b.userId) return b.userId === u.id
      if (!cp || b.cusProfileId !== cp.id) return false
      if (!isCorp) return true
      if (accNameLow && paxLow === accNameLow) return true
      return Boolean(b.cusId && personalCtIds.has(b.cusId) && (!paxLow || (accNameLow && paxLow.includes(accNameLow))))
    })

    const cells: MatrixCell[] = dates.map((day) => {
      const isMoff = moffs.some(
        m => m.date === day && ((m.contractId && personalCtIds.has(m.contractId)) || (m.vehicleId && personalFixedVehIds.has(m.vehicleId)))
      )
      const dayTrips: MatrixTripCell[] = accBookings
        .filter((b) => {
          const bEnd = b.endDate || b.date
          if (day < b.date || day > bEnd) return false
          if ((b.type || '').toLowerCase() === 'fixed' && b.vehicleId) {
            return !moffs.some(m => m.date === day && m.vehicleId === b.vehicleId)
          }
          return true
        })
        .map(b => ({
          id: b.id,
          bookingNo: b.bookingNo || b.id,
          passenger: b.passenger,
          type: (b.type || 'spot').toLowerCase(),
          status: (b.status || 'confirmed').toLowerCase(),
          colorState: (b.colorState || 'green').toLowerCase(),
          mailSent: Boolean(b.mailSent),
          start: b.start,
          end: b.end,
          driverName: b.driverId ? (drvMap.get(b.driverId) || '') : '',
          vehiclePlate: b.vehicleId ? (vehMap.get(b.vehicleId)?.plate || '') : ''
        }))
      const firstTrip = dayTrips[0]
      return {
        date: day,
        state: firstTrip ? (firstTrip.colorState || 'green').toUpperCase() : (isMoff ? 'MONTHLY_OFF' : 'EMPTY'),
        monthlyOff: isMoff,
        trips: dayTrips
      }
    })

    return {
      id: u.id,
      rowKind: 'mat_acc',
      name: u.name,
      accountRole: u.role || 'R04',
      accountStatus: (u.status || 'active').toLowerCase(),
      dept: u.dept_vi || '',
      phone: u.phone || '',
      email: u.email || '',
      customerProfileId: cp?.id || null,
      customer_name: cp?.name || u.name,
      customerCode: cp?.code || '',
      profileType: isCorp ? 'corp' : 'individual',
      rentalModel: (primaryCt?.model || (cpContracts.some(c => (c.model || '').toLowerCase() === 'shared') ? 'shared' : 'spot')).toLowerCase(),
      branch: u.branch || pairedVeh?.branch || accBookings[0]?.branch || 'HN',
      pairedVehicleId: primaryCt?.pairVehicle || '',
      pairedDriverId: primaryCt?.pairDriver || '',
      pairedPlate: pairedVeh?.plate || '',
      pairedDriver,
      monthTripCount: accBookings.length,
      groupKey: gKey,
      groupAccountCount: groupCountMap.get(gKey) || 1,
      groupTripCount,
      cells
    }
  })

  return { dates, rows, total }
}

export async function synthesizeAvailVehiclesMatrixFallback(params: {
  startIso: string
  viewScale: 'day' | 'month'
  availStart: string
  availEnd: string
  branchFilter: string
  minSeats: number
  licenseFilter: string
  checkinFilter: string
  searchKw: string
  page: number
  pageSize: number
}): Promise<{
  dates: string[]
  summary: AvailVehSummaryDto
  items: AvailVehicleMatrixRowDto[]
  total: number
}> {
  const numDays = params.viewScale === 'day' ? 1 : 30
  const dates = buildIsoDates(params.startIso, numDays)
  const reqSt = parseClockMinutes(params.availStart || '08:00', 480)
  const reqEt = parseClockMinutes(params.availEnd || '17:00', 1020)

  const matQs = buildQuery({
    mode: 'vehicle',
    from_date: params.startIso,
    date: params.startIso,
    days: numDays,
    branch: params.branchFilter,
    q: params.searchKw.trim() || undefined,
    page: 1,
    per_page: 100
  })
  const [matRes, drvMatRes] = await Promise.all([
    apiRequest<{ dates: string[], rows: MatrixRowDto[] }>(`/dispatch/matrix${matQs}`, { silent: true }),
    apiRequest<{ items: AvailDriverRowDto[] }>(
      `/dispatch/available-drivers-matrix${buildQuery({ from_date: params.startIso, days: 1, only_free: false, per_page: 100 })}`,
      { silent: true }
    )
  ])

  const drvByVeh = new Map<string, AvailDriverRowDto>()
  if (drvMatRes.status === 200 && drvMatRes.envelope.ok && drvMatRes.envelope.data) {
    for (const d of drvMatRes.envelope.data.items || []) {
      if (d.default_vehicle_id) drvByVeh.set(d.default_vehicle_id, d)
    }
  }

  const rawRows = (matRes.status === 200 && matRes.envelope.ok && matRes.envelope.data?.rows) || []
  const matched: AvailVehicleMatrixRowDto[] = []
  let freeOnStartCount = 0
  let ciCount = 0
  let notCiCount = 0

  for (const r of rawRows) {
    const seats = Number(r.seats || 4)
    if (params.minSeats > 0 && seats < params.minSeats) continue
    const pairedDrv = drvByVeh.get(r.id)
    const minLic = String(r.minLicense || pairedDrv?.license_class || 'B2')
    if (params.licenseFilter) {
      const licTarget = params.licenseFilter.toUpperCase()
      if (minLic.toUpperCase() !== licTarget && (pairedDrv?.license_class || '').toUpperCase() !== licTarget) {
        continue
      }
    }
    const isCi = Boolean(pairedDrv?.checked_in ?? r.checked_in_today)
    if (params.checkinFilter === 'checked_in' && !isCi) continue
    if (params.checkinFilter === 'not_checked_in' && isCi) continue

    let freeDays = 0
    let partialDays = 0
    let isFreeFocus = false
    let focusState = 'FREE'
    let focusMo = false

    const cells: AvailVehicleCellDto[] = dates.map((dayIso, idx) => {
      const mc = r.cells[idx]
      const trips: AvailSlotTripDto[] = (mc?.trips || []).map(t => ({
        id: t.id,
        booking_no: t.bookingNo || t.id,
        passenger: t.passenger || '',
        start: t.start || '08:00',
        end: t.end || '17:00',
        driver_name: t.driverName || ''
      }))
      const busySlots = trips.map(t => `${t.start}-${t.end}`)
      const hasConflict = trips.some((t) => {
        const bs = parseClockMinutes(t.start, 0)
        const be = parseClockMinutes(t.end, 1440)
        return reqSt < be + 30 && reqEt + 30 > bs
      })

      let st = 'FREE'
      let isFree = true
      if (mc?.maint) {
        st = 'MAINT'
        isFree = false
      } else if (!trips.length) {
        st = mc?.monthlyOff ? 'MONTHLY_OFF_FREE' : 'FREE'
        isFree = true
        freeDays++
      } else if (!hasConflict) {
        st = 'FREE_SLOT'
        isFree = true
        partialDays++
      } else {
        st = 'BUSY'
        isFree = false
      }

      if (dayIso === params.startIso) {
        focusState = st
        focusMo = Boolean(mc?.monthlyOff)
        isFreeFocus = isFree
      }

      return {
        date: dayIso,
        state: st,
        is_free: isFree,
        has_mo_pool: Boolean(mc?.monthlyOff),
        trip_count: trips.length,
        busy_slots: busySlots,
        trips,
        maint: mc?.maint || null
      }
    })

    const totalAvail = freeDays + partialDays
    if (params.viewScale === 'day' ? !isFreeFocus : totalAvail === 0) continue

    if (isFreeFocus) freeOnStartCount++
    if (isCi) ciCount++
    else notCiCount++

    matched.push({
      id: r.id,
      vehicle_id: r.id,
      plate_no: r.plate || r.id,
      model_name: r.model || '',
      seats,
      min_license: minLic,
      branch: r.branch || 'HN',
      gps_lat: pairedDrv?.vehicle_gps_lat ?? r.gps_lat ?? 21.0321,
      gps_lng: pairedDrv?.vehicle_gps_lng ?? r.gps_lng ?? 105.8126,
      gps_address: pairedDrv?.vehicle_gps_address || r.gps_address || 'Hà Nội',
      inspection_expiry_date: '',
      inspection_status: 'OK',
      paired_driver_id: pairedDrv?.driver_id || null,
      paired_driver_name: pairedDrv?.name || r.pairedDriver || null,
      paired_driver_phone: pairedDrv?.phone || '',
      paired_driver_license: pairedDrv?.license_class || null,
      paired_driver_langs: pairedDrv?.langs || r.langs || [],
      drv_on_leave: false,
      has_mo_pool: focusMo,
      focus_state: focusState,
      checked_in: isCi,
      checkin_time: pairedDrv?.checkin_time || r.checkin_time_today || null,
      is_free_on_start_date: isFreeFocus,
      free_days_count: freeDays,
      partial_free_days_count: partialDays,
      total_available_days: totalAvail,
      cells
    })
  }

  const total = matched.length
  const startIdx = (params.page - 1) * params.pageSize
  return {
    dates,
    summary: {
      total_available_vehicles: total,
      free_on_start_date_count: freeOnStartCount,
      checked_in_count: ciCount,
      not_checked_in_count: notCiCount
    },
    items: matched.slice(startIdx, startIdx + params.pageSize),
    total
  }
}
