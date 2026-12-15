import type { FleetMapSummary, FleetVehicleMapItem } from '~/components/nori/NoriFleetMapPanel.vue'
import { apiRequest, buildQuery } from '~/lib/noriApi'

interface FallbackMaintPeriod {
  id: string
  type?: string
  maint_type: string
  from: string
  to: string
  note: string
}

interface FallbackVehicleRow {
  id: string
  plate_no: string
  model_name: string
  seats: number
  min_license?: string
  minLicense?: string
  color_vi?: string
  color_ja?: string
  color_en?: string
  branch: string
  current_odo_km?: number
  odo?: number
  idle_days?: number
  idleDays?: number
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  paired_driver_phone?: string | null
  active_maint?: FallbackMaintPeriod | null
  maintPeriods?: FallbackMaintPeriod[]
}

interface FallbackBookingRow {
  id: string
  bookingNo: string
  passenger: string
  type: string
  date: string
  endDate: string
  start: string
  end: string
  driverId: string
  driver_name?: string | null
  vehicleId: string
  status: string
  ui_status: string
  is_monthly_off?: boolean
  trip_step?: string
  gps_service_km?: number
  is_overdue?: boolean
  overdue_kind?: string
  route_vi: string
  route_ja: string
  route_en: string
  mapsUrl: string
}

function resolveDepotByBranchCode(branchCode: string): { lat: number, lng: number, vi: string, ja: string, en: string } {
  const up = (branchCode || 'HN').toUpperCase()
  if (up.startsWith('HCM') || up === 'SG') {
    return { lat: 10.7885, lng: 106.7025, vi: 'Bãi xe Chi nhánh TP. Hồ Chí Minh', ja: 'ホーチミン拠点車庫', en: 'Ho Chi Minh City Depot' }
  }
  if (up === 'DN' || up.includes('QN-MT')) {
    return { lat: 16.0595, lng: 108.1715, vi: 'Bãi xe Chi nhánh Đà Nẵng', ja: 'ダナン拠点車庫', en: 'Da Nang Depot' }
  }
  if (up.startsWith('HP')) {
    return { lat: 20.8588, lng: 106.6845, vi: 'Bãi xe Chi nhánh Hải Phòng', ja: 'ハイフォン港湾車庫', en: 'Hai Phong Branch Depot' }
  }
  if (up === 'VP') {
    return { lat: 21.289, lng: 105.6345, vi: 'Bãi xe Chi nhánh Vĩnh Phúc', ja: 'ヴィンフック車庫', en: 'Vinh Phuc Depot' }
  }
  if (up === 'HY') {
    return { lat: 20.928, lng: 106.054, vi: 'Bãi xe Chi nhánh Hưng Yên', ja: 'フンイエン車庫', en: 'Hung Yen Depot' }
  }
  if (up === 'HD') {
    return { lat: 20.9385, lng: 106.3145, vi: 'Bãi xe Chi nhánh Hải Dương', ja: 'ハイズオン車庫', en: 'Hai Duong Depot' }
  }
  if (up === 'BG') {
    return { lat: 21.2585, lng: 106.1625, vi: 'Bãi xe Chi nhánh Bắc Giang', ja: 'バクザン車庫', en: 'Bac Giang Depot' }
  }
  if (up === 'QN') {
    return { lat: 20.9599, lng: 107.0425, vi: 'Bãi xe Chi nhánh Quảng Ninh', ja: 'クアンニン車庫', en: 'Quang Ninh Depot' }
  }
  if (up === 'HNM') {
    return { lat: 20.635, lng: 105.916, vi: 'Bãi xe Chi nhánh Hà Nam', ja: 'ハナム車庫', en: 'Ha Nam Depot' }
  }
  if (up.includes('HL')) {
    return { lat: 21.0065, lng: 105.5365, vi: 'Trạm xe Khu CNC Hòa Lạc', ja: 'ホアラック車庫', en: 'Hoa Lac Hi-Tech Hub' }
  }
  if (up.includes('CG') || up.includes('MD')) {
    return { lat: 21.0215, lng: 105.7845, vi: 'Trạm xe Cầu Giấy · Mỹ Đình', ja: 'カウザイ車庫', en: 'Cau Giay Hub' }
  }
  if (up.includes('LB')) {
    return { lat: 21.0465, lng: 105.886, vi: 'Trạm xe Long Biên', ja: 'ロンビエン車庫', en: 'Long Bien Hub' }
  }
  if (up.includes('HN-NB')) {
    return { lat: 21.2145, lng: 105.8035, vi: 'Trạm trực Sân bay Nội Bài', ja: 'ノイバイ空港待機所', en: 'Noi Bai Airport Station' }
  }
  if (up.includes('TL')) {
    return { lat: 21.1195, lng: 105.7825, vi: 'Đội xe KCN Thăng Long', ja: 'タンロン工業団地車庫', en: 'Thang Long IP Fleet' }
  }
  return { lat: 21.0338, lng: 105.814, vi: 'Bãi xe Trung tâm Hà Nội (Ba Đình)', ja: 'バーディン中央車庫', en: 'Ba Dinh Central Depot' }
}

const LANDMARKS: Array<[string[], [number, number]]> = [
  [['nội bài', 'noi bai', 'sân bay', 'airport'], [21.2187, 105.8042]],
  [['thăng long ii', 'thang long ii', 'hưng yên'], [20.9235, 106.0512]],
  [['thăng long', 'thang long', 'đông anh'], [21.1186, 105.7812]],
  [['đào tấn', 'dao tan', 'metropolis', 'liễu giai', 'lotte'], [21.0332, 105.8124]],
  [['linh lang', 'azumaya'], [21.0357, 105.8095]],
  [['kim mã', 'kim ma', 'lancaster'], [21.0313, 105.8194]],
  [['du parc', 'nikko', 'trần nhân tông'], [21.0185, 105.8427]],
  [['hoàn kiếm', 'capital place'], [21.0285, 105.8542]],
  [['tây hồ', 'ciputra', 'fraser'], [21.0662, 105.8215]],
  [['mỹ đình', 'keangnam', 'roygent'], [21.0195, 105.7818]],
  [['hà đông', 'trường quốc tế nhật'], [20.9845, 105.7695]],
  [['hòa lạc', 'hoa lac'], [21.0067, 105.5339]],
  [['quế võ', 'que vo', 'bắc ninh', 'vsip bắc ninh'], [21.1578, 106.1322]],
  [['bình xuyên', 'vĩnh phúc'], [21.268, 105.661]],
  [['đồng văn', 'hà nam'], [20.6425, 105.9189]],
  [['vsip hải phòng'], [20.9125, 106.671]],
  [['đình vũ', 'tràng duệ', 'nomura'], [20.8354, 106.7621]],
  [['avani', 'hải phòng'], [20.8615, 106.6835]]
]

function matchLandmark(seg: string): [number, number] | null {
  const low = seg.toLowerCase()
  for (const [keys, coord] of LANDMARKS) {
    if (keys.some(k => low.includes(k))) return coord
  }
  return null
}

function resolveRouteEndpoints(routeVi: string, depotLat: number, depotLng: number, branch: string): {
  pickup: [number, number]
  dropoff: [number, number]
} {
  const parts = (routeVi || '').split(/[→↔-]/).map(s => s.trim()).filter(Boolean)
  const matched: Array<[number, number]> = []
  for (const p of parts) {
    const c = matchLandmark(p)
    if (c) matched.push(c)
  }
  const pickup: [number, number] = matched[0] || [depotLat, depotLng]
  const defaultDest: [number, number] = branch.toUpperCase().startsWith('HP')
    ? [20.8354, 106.7621]
    : [21.1186, 105.7812]
  const dropoff: [number, number] = matched.length >= 2
    ? matched[matched.length - 1]!
    : (Math.abs(pickup[0] - defaultDest[0]) + Math.abs(pickup[1] - defaultDest[1]) > 0.02 ? defaultDest : [21.0285, 105.8542])
  return { pickup, dropoff }
}

export async function synthesizeFleetMapFallback(params: {
  date: string
  branch: string
  statusFilter: string
  q: string
}): Promise<{ summary: FleetMapSummary, vehicles: FleetVehicleMapItem[] }> {
  const [vehRes, boardRes] = await Promise.all([
    apiRequest<{ items: FallbackVehicleRow[] }>(`/vehicles${buildQuery({ branch: params.branch, per_page: 200 })}`),
    apiRequest<{ items: FallbackBookingRow[] }>(`/dispatch/board${buildQuery({ date: params.date, branch: params.branch, per_page: 200 })}`)
  ])

  const rawVehicles = (vehRes.status === 200 && vehRes.envelope.ok && vehRes.envelope.data?.items) ? vehRes.envelope.data.items : []
  const bookings = (boardRes.status === 200 && boardRes.envelope.ok && boardRes.envelope.data?.items) ? boardRes.envelope.data.items : []

  const activeByVehicle = new Map<string, FallbackBookingRow>()
  const monthlyOffVehicles = new Set<string>()

  for (const bk of bookings) {
    if (!bk.vehicleId) continue
    if (bk.is_monthly_off) {
      monthlyOffVehicles.add(bk.vehicleId)
      continue
    }
    const prev = activeByVehicle.get(bk.vehicleId)
    if (!prev || bk.trip_step === 'ONBOARD' || (bk.trip_step === 'PICKUP' && prev.trip_step !== 'ONBOARD')) {
      activeByVehicle.set(bk.vehicleId, bk)
    }
  }

  const allMapped: FleetVehicleMapItem[] = rawVehicles.map((v, idx) => {
    const depot = resolveDepotByBranchCode(v.branch)
    const angle = idx * 2.39996
    const radius = 0.0045 + (idx % 5) * 0.0022
    const jLat = Math.sin(angle) * radius
    const jLng = Math.cos(angle) * radius

    const maintForDate = (v.maintPeriods || []).find(m => params.date >= m.from && params.date <= m.to) || v.active_maint || null
    const bk = activeByVehicle.get(v.id)

    let fleetState = 'idle'
    let speed = 0
    let lat = depot.lat + jLat
    let lng = depot.lng + jLng
    let locVi = depot.vi
    let locJa = depot.ja
    let locEn = depot.en

    let activeDto: FleetVehicleMapItem['active_booking'] = null

    if (maintForDate) {
      fleetState = 'maintenance'
      locVi = `Xưởng kỹ thuật · ${depot.vi}`
      locJa = `整備工場 · ${depot.ja}`
      locEn = `Service Workshop · ${depot.en}`
    } else if (bk) {
      const { pickup, dropoff } = resolveRouteEndpoints(bk.route_vi, depot.lat, depot.lng, v.branch)
      const step = (bk.trip_step || 'WAITING').toUpperCase()
      const overdue = Boolean(bk.is_overdue) || Boolean(bk.endDate && bk.endDate < params.date && step !== 'DONE')

      if (overdue) {
        fleetState = 'overdue'
        lat = (pickup[0] + dropoff[0]) / 2
        lng = (pickup[1] + dropoff[1]) / 2
      } else if (bk.ui_status === 'need_sub' || bk.status === 'NEED_SUB') {
        fleetState = 'need_sub'
        lat = pickup[0] + jLat * 0.3
        lng = pickup[1] + jLng * 0.3
      } else if (step === 'ONBOARD') {
        fleetState = 'on_trip'
        speed = 46 + (idx % 4) * 4
        lat = (pickup[0] + dropoff[0]) / 2
        lng = (pickup[1] + dropoff[1]) / 2
      } else if (step === 'PICKUP') {
        fleetState = 'pickup'
        speed = 32 + (idx % 3) * 3
        lat = pickup[0] - 0.006
        lng = pickup[1] - 0.005
      } else if (step === 'DONE') {
        fleetState = 'completed_today'
        lat = dropoff[0] + jLat * 0.25
        lng = dropoff[1] + jLng * 0.25
      } else {
        fleetState = 'waiting'
        lat = pickup[0] + jLat * 0.25
        lng = pickup[1] + jLng * 0.25
      }

      locVi = bk.route_vi || depot.vi
      locJa = bk.route_ja || depot.ja
      locEn = bk.route_en || depot.en

      activeDto = {
        booking_id: bk.id,
        booking_no: bk.bookingNo || bk.id,
        passenger: bk.passenger,
        customer_name: bk.passenger,
        rental_type: bk.type,
        start_date: bk.date,
        end_date: bk.endDate || bk.date,
        start_time: bk.start,
        end_time: bk.end,
        status: bk.status,
        trip_step: step,
        is_overdue: overdue,
        overdue_kind: bk.overdue_kind || (step === 'WAITING' ? 'UNPICKED_WAITING' : 'UNFINISHED_ONBOARD'),
        route_vi: bk.route_vi,
        route_ja: bk.route_ja,
        route_en: bk.route_en,
        maps_url: bk.mapsUrl,
        gps_service_km: bk.gps_service_km || 0,
        pickup_lat: pickup[0],
        pickup_lng: pickup[1],
        dropoff_lat: dropoff[0],
        dropoff_lng: dropoff[1],
        route_polyline: [pickup, [lat, lng], dropoff]
      }
    } else if (monthlyOffVehicles.has(v.id)) {
      fleetState = 'monthly_off'
      locVi = `Khách nghỉ tháng (Trống) · ${depot.vi}`
      locJa = `月極運休（空き）· ${depot.ja}`
      locEn = `Monthly Off Pool · ${depot.en}`
    }

    const minLic = v.minLicense || v.min_license || 'B2'
    return {
      vehicle_id: v.id,
      plate_no: v.plate_no,
      model_name: v.model_name,
      seats: v.seats,
      min_license: minLic,
      color_vi: v.color_vi || 'Đen',
      color_ja: v.color_ja || '黒',
      color_en: v.color_en || 'Black',
      branch: v.branch,
      branch_name_vi: v.branch,
      branch_name_ja: v.branch,
      branch_name_en: v.branch,
      current_odo_km: v.current_odo_km ?? v.odo ?? 25000,
      idle_days: v.idleDays ?? v.idle_days ?? 0,
      fleet_state: fleetState,
      lat,
      lng,
      speed_kmh: speed,
      location_vi: locVi,
      location_ja: locJa,
      location_en: locEn,
      driver_id: bk?.driverId || v.paired_driver_id || null,
      driver_name: bk?.driver_name || v.paired_driver_name || null,
      driver_phone: v.paired_driver_phone || null,
      driver_license: minLic,
      driver_langs: ['VI'],
      driver_on_leave: false,
      maint_type: maintForDate ? (maintForDate.type || maintForDate.maint_type) : null,
      maint_to_date: maintForDate ? maintForDate.to : null,
      maint_note: maintForDate ? maintForDate.note : null,
      today_gps_km: bk?.gps_service_km || 0,
      daily_limit_km: 100,
      today_trip_count: bk ? 1 : 0,
      active_booking: activeDto
    }
  })

  // 1. Apply keyword search first so summary counts match the searched dataset
  const kw = params.q.trim().toLowerCase()
  const searchMatched = allMapped.filter((item) => {
    if (!kw) return true
    const hay = `${item.plate_no} ${item.model_name} ${item.branch} ${item.driver_name || ''} ${item.location_vi} ${item.active_booking?.booking_no || ''} ${item.active_booking?.passenger || ''}`.toLowerCase()
    return hay.includes(kw)
  })

  const summary: FleetMapSummary = {
    total_vehicles: 0,
    on_trip_count: 0,
    pickup_count: 0,
    waiting_count: 0,
    completed_today_count: 0,
    idle_count: 0,
    overdue_count: 0,
    need_sub_count: 0,
    monthly_off_count: 0,
    maintenance_count: 0
  }

  for (const v of searchMatched) {
    summary.total_vehicles++
    switch (v.fleet_state) {
      case 'on_trip': summary.on_trip_count++; break
      case 'pickup': summary.pickup_count++; break
      case 'waiting': summary.waiting_count++; break
      case 'completed_today': summary.completed_today_count++; break
      case 'overdue': summary.overdue_count++; break
      case 'need_sub': summary.need_sub_count++; break
      case 'monthly_off': summary.monthly_off_count++; break
      case 'maintenance': summary.maintenance_count++; break
      default: summary.idle_count++; break
    }
  }

  // 2. Apply status chip filter
  const sf = params.statusFilter.toLowerCase()
  const filtered = searchMatched.filter((item) => {
    if (!sf) return true
    if (sf === 'moving') return item.fleet_state === 'on_trip' || item.fleet_state === 'pickup'
    if (sf === 'waiting') return item.fleet_state === 'waiting' || item.fleet_state === 'completed_today'
    if (sf === 'idle') return item.fleet_state === 'idle' || item.fleet_state === 'monthly_off'
    if (sf === 'overdue') return item.fleet_state === 'overdue' || item.fleet_state === 'need_sub'
    if (sf === 'maintenance') return item.fleet_state === 'maintenance'
    return item.fleet_state === sf
  })

  return { summary, vehicles: filtered }
}
