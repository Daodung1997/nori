import type { FleetMapSummary, FleetVehicleMapItem } from '~/components/nori/NoriFleetMapPanel.vue'
import { apiRequest, buildQuery } from '~/lib/noriApi'

interface FallbackVehicleRow {
  id: string
  plate_no: string
  model_name: string
  seats: number
  min_license: string
  color_vi?: string
  color_ja?: string
  color_en?: string
  branch: string
  current_odo_km?: number
  idle_days?: number
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  maint_type?: string | null
  maint_to_date?: string | null
  maint_note?: string | null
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
  trip_step?: string
  gps_service_km?: number
  is_overdue?: boolean
  overdue_kind?: string
  route_vi: string
  route_ja: string
  route_en: string
  mapsUrl: string
}

const BRANCH_DEPOTS: Record<string, { lat: number, lng: number, vi: string, ja: string, en: string }> = {
  'HN-CENTRAL': { lat: 21.0318, lng: 105.8135, vi: 'Bãi xe Đội Trung tâm Ba Đình', ja: 'バーディン中央車庫', en: 'Ba Dinh Central Depot' },
  'HN-WEST': { lat: 21.0168, lng: 105.7818, vi: 'Bãi xe Đội Mỹ Đình – Cầu Giấy', ja: 'ミーディン西部車庫', en: 'My Dinh West Depot' },
  'HN-AIRPORT': { lat: 21.2142, lng: 105.8025, vi: 'Trạm trực Sân bay Nội Bài', ja: 'ノイバイ空港待機所', en: 'Noi Bai Airport Station' },
  'HP-PORT': { lat: 20.8565, lng: 106.6835, vi: 'Bãi xe Chi nhánh Hải Phòng', ja: 'ハイフォン港湾車庫', en: 'Hai Phong Branch Depot' }
}

function hashOffset(seed: string, scale: number): number {
  let h = 2166136261
  for (let i = 0; i < seed.length; i++) {
    h ^= seed.charCodeAt(i)
    h = Math.imul(h, 16777619)
  }
  const norm = ((h >>> 0) % 1000) / 500 - 1
  return norm * scale
}

export async function synthesizeFleetMapFallback(params: {
  date: string
  branch: string
  statusFilter: string
  q: string
}): Promise<{ summary: FleetMapSummary, vehicles: FleetVehicleMapItem[] }> {
  const [vehRes, boardRes] = await Promise.all([
    apiRequest<{ items: FallbackVehicleRow[] }>(`/vehicles${buildQuery({ branch: params.branch, per_page: 100 })}`),
    apiRequest<{ items: FallbackBookingRow[] }>(`/dispatch/board${buildQuery({ date: params.date, branch: params.branch, per_page: 100 })}`)
  ])

  const rawVehicles = (vehRes.status === 200 && vehRes.envelope.ok && vehRes.envelope.data?.items) ? vehRes.envelope.data.items : []
  const bookings = (boardRes.status === 200 && boardRes.envelope.ok && boardRes.envelope.data?.items) ? boardRes.envelope.data.items : []

  const byVehicle = new Map<string, FallbackBookingRow>()
  for (const bk of bookings) {
    if (bk.vehicleId && !byVehicle.has(bk.vehicleId)) {
      byVehicle.set(bk.vehicleId, bk)
    }
  }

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

  const allMapped: FleetVehicleMapItem[] = rawVehicles.map((v) => {
    const depot = BRANCH_DEPOTS[v.branch] || BRANCH_DEPOTS['HN-CENTRAL']!
    const bk = byVehicle.get(v.id)
    const lat = depot.lat + hashOffset(`${v.id}_lat`, 0.032)
    const lng = depot.lng + hashOffset(`${v.id}_lng`, 0.038)

    let fleetState = 'idle'
    let speed = 0
    if (v.maint_type) {
      fleetState = 'maintenance'
      summary.maintenance_count++
    } else if (bk) {
      const step = (bk.trip_step || 'WAITING').toUpperCase()
      const overdue = Boolean(bk.is_overdue) || (bk.endDate < params.date && step !== 'DONE')
      if (overdue) {
        fleetState = 'overdue'
        summary.overdue_count++
      } else if (bk.ui_status === 'need_sub') {
        fleetState = 'need_sub'
        summary.need_sub_count++
      } else if (step === 'ONBOARD') {
        fleetState = 'on_trip'
        speed = 54
        summary.on_trip_count++
      } else if (step === 'PICKUP') {
        fleetState = 'pickup'
        speed = 38
        summary.pickup_count++
      } else if (step === 'DONE') {
        fleetState = 'completed_today'
        summary.completed_today_count++
      } else {
        fleetState = 'waiting'
        summary.waiting_count++
      }
    } else {
      summary.idle_count++
    }
    summary.total_vehicles++

    const pLat = lat - 0.015
    const pLng = lng - 0.018
    const dLat = lat + 0.042
    const dLng = lng + 0.048

    return {
      vehicle_id: v.id,
      plate_no: v.plate_no,
      model_name: v.model_name,
      seats: v.seats,
      min_license: v.min_license,
      color_vi: v.color_vi || 'Đen',
      color_ja: v.color_ja || '黒',
      color_en: v.color_en || 'Black',
      branch: v.branch,
      branch_name_vi: v.branch,
      branch_name_ja: v.branch,
      branch_name_en: v.branch,
      current_odo_km: v.current_odo_km || 25000,
      idle_days: v.idle_days || 0,
      fleet_state: fleetState,
      lat,
      lng,
      speed_kmh: speed,
      location_vi: bk ? bk.route_vi : depot.vi,
      location_ja: bk ? bk.route_ja : depot.ja,
      location_en: bk ? bk.route_en : depot.en,
      driver_id: bk?.driverId || v.paired_driver_id || null,
      driver_name: bk?.driver_name || v.paired_driver_name || null,
      driver_phone: null,
      driver_license: v.min_license,
      driver_langs: ['VI'],
      driver_on_leave: false,
      maint_type: v.maint_type || null,
      maint_to_date: v.maint_to_date || null,
      maint_note: v.maint_note || null,
      today_gps_km: bk?.gps_service_km || 0,
      daily_limit_km: 100,
      today_trip_count: bk ? 1 : 0,
      active_booking: bk
        ? {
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
            trip_step: bk.trip_step || 'WAITING',
            is_overdue: Boolean(bk.is_overdue) || (bk.endDate < params.date && bk.trip_step !== 'DONE'),
            overdue_kind: bk.overdue_kind || 'UNFINISHED_ONBOARD',
            route_vi: bk.route_vi,
            route_ja: bk.route_ja,
            route_en: bk.route_en,
            maps_url: bk.mapsUrl,
            gps_service_km: bk.gps_service_km || 0,
            pickup_lat: pLat,
            pickup_lng: pLng,
            dropoff_lat: dLat,
            dropoff_lng: dLng,
            route_polyline: [[pLat, pLng], [lat, lng], [dLat, dLng]]
          }
        : null
    }
  })

  const kw = params.q.toLowerCase()
  const sf = params.statusFilter
  const filtered = allMapped.filter((item) => {
    if (sf === 'moving' && item.fleet_state !== 'on_trip' && item.fleet_state !== 'pickup') return false
    if (sf === 'waiting' && item.fleet_state !== 'waiting' && item.fleet_state !== 'completed_today') return false
    if (sf === 'idle' && item.fleet_state !== 'idle' && item.fleet_state !== 'monthly_off') return false
    if (sf === 'overdue' && item.fleet_state !== 'overdue' && item.fleet_state !== 'need_sub') return false
    if (sf === 'maintenance' && item.fleet_state !== 'maintenance') return false
    if (kw) {
      const hay = `${item.plate_no} ${item.model_name} ${item.driver_name || ''} ${item.location_vi}`.toLowerCase()
      if (!hay.includes(kw)) return false
    }
    return true
  })

  return { summary, vehicles: filtered }
}
