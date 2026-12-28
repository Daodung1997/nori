import {
  buildGatewayTileUrl,
  mapEngineClientState
} from '~/composables/useMapEngineClient'
import {
  computeVehicleRoadProgress,
  evaluateDualRouteOptions,
  haversineKm,
  interpolateAlongRoadPolyline,
  parkedVehicleHeadingDeg,
  routeCacheKey,
  snapRawGpsToRoad,
  type DualRouteComparison,
  type EvaluatedRoadDirection,
  type HazardKind,
  type RealRoadRouteResult,
  type RoadHazardZone
} from '~/lib/roadRoutingAndHazards'
import type {
  FleetActiveTripDto,
  FleetFilterChip,
  FleetMapSummary,
  FleetVehicleMapItem,
  FleetVisibleTile,
  MapTileStyle,
  NewHazardDraftState,
  OnMapDirectionTags,
  RouteDirectionMode,
  ScreenChevron,
  SelectedRoadSvgData,
  SnappedVehiclePose
} from '~/types/fleetMap'

export type BiTranslator = (vi: string, ja: string, en?: string) => string

// Web Mercator projection helpers (256px standard slippy tiles)
export function worldSize(z: number): number {
  return 256 * Math.pow(2, z)
}

export function lonToWorldX(lng: number, z: number): number {
  return ((lng + 180) / 360) * worldSize(z)
}

export function latToWorldY(lat: number, z: number): number {
  const clamped = Math.max(-85.0511, Math.min(85.0511, lat))
  const rad = (clamped * Math.PI) / 180
  const mercN = Math.log(Math.tan(Math.PI / 4 + rad / 2))
  return (0.5 - mercN / (2 * Math.PI)) * worldSize(z)
}

export function worldXToLon(wx: number, z: number): number {
  return (wx / worldSize(z)) * 360 - 180
}

export function worldYToLat(wy: number, z: number): number {
  const n = Math.PI - (2 * Math.PI * wy) / worldSize(z)
  return (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)))
}

export function computeBestFitBoundsView(
  pts: Array<[number, number]>,
  viewportW: number,
  viewportH: number,
  maxAllowedZoom = 14
): { centerLat: number, centerLng: number, zoom: number } | null {
  if (!pts.length) return null
  if (pts.length === 1) {
    return {
      centerLat: pts[0]![0],
      centerLng: pts[0]![1],
      zoom: Math.min(maxAllowedZoom, 13)
    }
  }
  let minLat = pts[0]![0]
  let maxLat = pts[0]![0]
  let minLng = pts[0]![1]
  let maxLng = pts[0]![1]
  for (const [lat, lng] of pts) {
    if (lat < minLat) minLat = lat
    if (lat > maxLat) maxLat = lat
    if (lng < minLng) minLng = lng
    if (lng > maxLng) maxLng = lng
  }
  const usableW = Math.max(180, viewportW - 100)
  const usableH = Math.max(150, viewportH - 100)
  let bestZ = 6
  for (let z = maxAllowedZoom; z >= 6; z--) {
    const dx = Math.abs(lonToWorldX(maxLng, z) - lonToWorldX(minLng, z))
    const dy = Math.abs(latToWorldY(minLat, z) - latToWorldY(maxLat, z))
    if (dx <= usableW && dy <= usableH) {
      bestZ = z
      break
    }
  }
  const cx = (lonToWorldX(minLng, bestZ) + lonToWorldX(maxLng, bestZ)) / 2
  const cy = (latToWorldY(minLat, bestZ) + latToWorldY(maxLat, bestZ)) / 2
  return {
    zoom: bestZ,
    centerLat: worldYToLat(cy, bestZ),
    centerLng: worldXToLon(cx, bestZ)
  }
}

export function tileUrlForStyle(style: MapTileStyle, z: number, wx: number, y: number): string {
  if (style === 'satellite') {
    return `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z}/${y}/${wx}`
  }
  if (style === 'bright') {
    return `https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/${z}/${y}/${wx}`
  }
  if (mapEngineClientState.use_vietmap_tiles) {
    return buildGatewayTileUrl(z, wx, y)
  }
  return `https://tile.openstreetmap.org/${z}/${wx}/${y}.png`
}

export function computeVisibleSlippyTiles(
  style: MapTileStyle,
  z: number,
  centerLat: number,
  centerLng: number,
  viewportW: number,
  viewportH: number
): FleetVisibleTile[] {
  const maxTile = (1 << z) - 1
  const cWx = lonToWorldX(centerLng, z)
  const cWy = latToWorldY(centerLat, z)
  const topLeftWx = cWx - viewportW / 2
  const topLeftWy = cWy - viewportH / 2

  const minTx = Math.floor(topLeftWx / 256)
  const maxTx = Math.floor((topLeftWx + viewportW) / 256)
  const minTy = Math.max(0, Math.min(maxTile, Math.floor(topLeftWy / 256)))
  const maxTy = Math.max(0, Math.min(maxTile, Math.floor((topLeftWy + viewportH) / 256)))

  const list: FleetVisibleTile[] = []
  const providerKey = style === 'osm' && mapEngineClientState.use_vietmap_tiles ? 'vm' : 'std'
  for (let tx = minTx; tx <= maxTx; tx++) {
    const wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1)
    for (let ty = minTy; ty <= maxTy; ty++) {
      list.push({
        key: `${style}_${providerKey}_${z}_${tx}_${ty}`,
        url: tileUrlForStyle(style, z, wrappedTx, ty),
        left: tx * 256 - topLeftWx,
        top: ty * 256 - topLeftWy,
        z,
        wx: wrappedTx,
        y: ty
      })
    }
  }
  return list
}

export function handleSlippyTileError(ev: Event, z: number, wx: number, y: number): void {
  const img = ev.target as HTMLImageElement | null
  if (!img) return
  const step = img.dataset.fallbackStep || '0'
  if (step === '0') {
    img.dataset.fallbackStep = '1'
    img.src = `https://tile.openstreetmap.de/${z}/${wx}/${y}.png`
  } else if (step === '1') {
    img.dataset.fallbackStep = '2'
    img.src = `https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/${z}/${y}/${wx}`
  }
}

export function buildFallbackProvisionalRoute(
  bk: FleetActiveTripDto,
  resolved: RealRoadRouteResult | undefined
): RealRoadRouteResult {
  const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
  if (resolved) return resolved

  const pts: Array<[number, number]> = bk.route_polyline.length >= 2
    ? bk.route_polyline
    : [[bk.pickup_lat, bk.pickup_lng], [bk.dropoff_lat, bk.dropoff_lng]]
  let dist = 0
  for (let i = 1; i < pts.length; i++) {
    dist += haversineKm(pts[i - 1]![0], pts[i - 1]![1], pts[i]![0], pts[i]![1])
  }
  const km = Math.max(1.5, Number((dist * 1.18).toFixed(1)))
  const start = pts[0]!
  const end = pts[pts.length - 1]!
  const dLat = end[0] - start[0]
  const dLng = end[1] - start[1]
  const chord = Math.max(0.015, Math.hypot(dLat, dLng))
  const pLat = (-dLng / chord) * Math.min(0.03, chord * 0.22)
  const pLng = (dLat / chord) * Math.min(0.03, chord * 0.22)
  const altPts: Array<[number, number]> = [
    start,
    [start[0] + dLat * 0.32 + pLat, start[1] + dLng * 0.32 + pLng],
    [start[0] + dLat * 0.68 + pLat * 0.85, start[1] + dLng * 0.68 + pLng * 0.85],
    end
  ]
  return {
    key,
    points: pts,
    distanceKm: km,
    durationMin: Math.max(5, Math.round(km / 0.62)),
    roadNames: [],
    viaSummary: 'Trục đường chính',
    altPoints: altPts,
    altDistanceKm: Number((km * 1.14).toFixed(1)),
    altDurationMin: Math.max(6, Math.round((km * 1.14) / 0.58)),
    altViaSummary: 'Tuyến đường nhánh thay thế',
    engine: 'Fallback'
  }
}

export function computePrimaryPhysicalRoadPoints(
  bk: FleetActiveTripDto,
  resolvedRoadRoutes: Record<string, RealRoadRouteResult>,
  allHazards: RoadHazardZone[],
  showTrafficHazards: boolean
): { pts: Array<[number, number]>, distanceKm: number } {
  const baseRoute = resolvedRoadRoutes[routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)]
  if (baseRoute) {
    const dual = evaluateDualRouteOptions(baseRoute, allHazards, showTrafficHazards)
    return { pts: dual.priorityDir.points, distanceKm: dual.priorityDir.distanceKm }
  }
  return {
    pts: bk.route_polyline,
    distanceKm: Math.max(4, bk.gps_service_km || 16)
  }
}

export function computeMonotonicRoadProgress(
  v: FleetVehicleMapItem,
  bk: FleetActiveTripDto,
  totalKm: number,
  traveledKmByTrip: Record<string, number>
): number {
  const base = computeVehicleRoadProgress(v.vehicle_id, v.fleet_state, bk.trip_step)
  const isMoving = v.speed_kmh > 0 && (v.fleet_state === 'on_trip' || v.fleet_state === 'pickup')
  if (!isMoving) return base
  const tripKey = `${v.vehicle_id}:${bk.booking_id}`
  const addedKm = traveledKmByTrip[tripKey] || 0
  const addedRatio = addedKm / Math.max(1.5, totalKm)
  return Math.min(1.0, base + addedRatio)
}

export function computeSnappedVehiclePose(
  v: FleetVehicleMapItem,
  resolvedRoadRoutes: Record<string, RealRoadRouteResult>,
  allHazards: RoadHazardZone[],
  showTrafficHazards: boolean,
  traveledKmByTrip: Record<string, number>
): SnappedVehiclePose {
  const bk = v.active_booking
  if (!bk) {
    return {
      lat: v.lat,
      lng: v.lng,
      splitIndex: 0,
      bearingDeg: parkedVehicleHeadingDeg(v.vehicle_id),
      progressRatio: 0,
      arrivedAtDest: false
    }
  }

  const phys = computePrimaryPhysicalRoadPoints(bk, resolvedRoadRoutes, allHazards, showTrafficHazards)
  if (phys.pts.length >= 2) {
    if (v.gps_source === 'DEVICE_GPS') {
      const snapped = snapRawGpsToRoad(v.lat, v.lng, phys.pts)
      return {
        ...snapped,
        arrivedAtDest: snapped.progressRatio >= 0.995
      }
    }
    const ratio = computeMonotonicRoadProgress(v, bk, phys.distanceKm, traveledKmByTrip)
    const interp = interpolateAlongRoadPolyline(phys.pts, ratio)
    return {
      ...interp,
      progressRatio: ratio,
      arrivedAtDest: ratio >= 0.999
    }
  }

  return {
    lat: v.lat,
    lng: v.lng,
    splitIndex: 0,
    bearingDeg: parkedVehicleHeadingDeg(v.vehicle_id),
    progressRatio: 0,
    arrivedAtDest: false
  }
}

export function computeOnMapDirectionTags(
  dual: DualRouteComparison,
  projectFn: (lat: number, lng: number) => { x: number, y: number }
): OnMapDirectionTags {
  const p1 = projectFn(dual.priorityDir.labelAnchor[0], dual.priorityDir.labelAnchor[1])
  const p2 = projectFn(dual.secondaryDir.labelAnchor[0], dual.secondaryDir.labelAnchor[1])

  let y1 = p1.y
  let y2 = p2.y
  if (Math.abs(p1.x - p2.x) < 135 && Math.abs(y1 - y2) < 34) {
    if (y1 <= y2) {
      y1 -= 18
      y2 += 18
    } else {
      y1 += 18
      y2 -= 18
    }
  }

  return {
    priority: {
      x: p1.x,
      y: y1,
      km: dual.priorityDir.distanceKm,
      eta: dual.priorityDir.totalEtaMin
    },
    secondary: {
      x: p2.x,
      y: y2,
      km: dual.secondaryDir.distanceKm,
      eta: dual.secondaryDir.totalEtaMin
    }
  }
}

export function computeSelectedRoadSvg(
  veh: FleetVehicleMapItem,
  pts: Array<[number, number]>,
  aheadPts: Array<[number, number]>,
  selectedDirectionMode: RouteDirectionMode,
  pose: SnappedVehiclePose,
  pointsToSvgAttr: (roadPts: Array<[number, number]>) => string,
  trafficLevel?: string,
  congestionDelayMin?: number
): SelectedRoadSvgData | null {
  if (!veh.active_booking || pts.length < 2) return null
  const isPreviewingAlt = selectedDirectionMode === 'secondary'
  const split = Math.max(0, Math.min(pts.length - 1, pose.splitIndex))
  const traveledPts: Array<[number, number]> = !isPreviewingAlt && split >= 1
    ? [...pts.slice(0, split + 1), [pose.lat, pose.lng]]
    : []

  const st = veh.fleet_state || 'on_trip'
  const delay = congestionDelayMin ?? 0
  const isJam = !isPreviewingAlt && (trafficLevel === 'TRAFFIC_JAM' || delay >= 12)
  const isSlow = !isPreviewingAlt && !isJam && (trafficLevel === 'SLOW' || delay >= 5)
  const color = isPreviewingAlt
    ? '#0F766E'
    : st === 'overdue'
      ? '#D97706'
      : isJam
        ? '#DC2626'
        : isSlow
          ? '#D97706'
          : st === 'pickup'
            ? '#7C3AED'
            : st === 'completed_today'
              ? '#0D9488'
              : '#2563EB'
  return {
    fullPointsAttr: pointsToSvgAttr(pts),
    traveledPointsAttr: traveledPts.length >= 2 ? pointsToSvgAttr(traveledPts) : '',
    aheadPointsAttr: pointsToSvgAttr(aheadPts.length >= 2 ? aheadPts : pts),
    color,
    dashed: !isPreviewingAlt && (st === 'waiting' || st === 'overdue')
  }
}

export function computeScreenChevronsAt(
  pts: Array<[number, number]>,
  projectFn: (lat: number, lng: number) => { x: number, y: number },
  inViewportFn: (x: number, y: number, pad?: number) => boolean,
  spacingPx = 75,
  maxCount = 24
): ScreenChevron[] {
  if (pts.length < 2) return []
  const screenPts = pts.map(([lat, lng]) => projectFn(lat, lng))
  const chevrons: ScreenChevron[] = []
  let nextTargetPx = 45
  let accumPx = 0

  for (let i = 1; i < screenPts.length; i++) {
    const a = screenPts[i - 1]!
    const b = screenPts[i]!
    const dx = b.x - a.x
    const dy = b.y - a.y
    const segPx = Math.hypot(dx, dy)
    if (segPx < 0.5) continue
    const angleDeg = (Math.atan2(dy, dx) * 180) / Math.PI

    while (accumPx + segPx >= nextTargetPx) {
      const t = (nextTargetPx - accumPx) / segPx
      const cx = a.x + dx * t
      const cy = a.y + dy * t
      if (inViewportFn(cx, cy, 10)) {
        chevrons.push({ x: cx, y: cy, angleDeg })
      }
      nextTargetPx += spacingPx
      if (chevrons.length >= maxCount) break
    }
    accumPx += segPx
    if (chevrons.length >= maxCount) break
  }
  return chevrons
}

export function buildFleetFilterChips(s: FleetMapSummary, bi: BiTranslator): FleetFilterChip[] {
  return [
    {
      key: '',
      dotCls: 'bg-slate-500',
      label: bi('Tất cả', '全車両', 'All'),
      count: s.total_vehicles,
      activeCls: 'bg-slate-900 text-white border-slate-900'
    },
    {
      key: 'moving',
      dotCls: 'bg-blue-500',
      label: bi('Đang chạy / Đón', '運行・迎車', 'Moving'),
      count: s.on_trip_count + s.pickup_count,
      activeCls: 'bg-blue-600 text-white border-blue-600'
    },
    {
      key: 'waiting',
      dotCls: 'bg-emerald-500',
      label: bi('Chờ / Xong ca', '待機・完了', 'Scheduled'),
      count: s.waiting_count + s.completed_today_count,
      activeCls: 'bg-emerald-600 text-white border-emerald-600'
    },
    {
      key: 'idle',
      dotCls: 'bg-slate-400',
      label: bi('Xe rảnh', '空き車両', 'Idle'),
      count: s.idle_count + s.monthly_off_count,
      activeCls: 'bg-teal-700 text-white border-teal-700'
    },
    {
      key: 'overdue',
      dotCls: 'bg-amber-500',
      label: bi('Quá hạn / Đổi xe', '超過・代替', 'Overdue'),
      count: s.overdue_count + s.need_sub_count,
      activeCls: 'bg-amber-600 text-white border-amber-600'
    },
    {
      key: 'maintenance',
      dotCls: 'bg-red-500',
      label: bi('Bảo dưỡng', '整備中', 'Maint.'),
      count: s.maintenance_count,
      activeCls: 'bg-red-600 text-white border-red-600'
    }
  ]
}

export function createCustomRoadHazardItem(draft: NewHazardDraftState, bi: BiTranslator): RoadHazardZone {
  const roadName = draft.road.trim() || bi('Điểm cảnh báo giao thông', '交通注意ポイント', 'Traffic Advisory Point')
  const icon = draft.kind === 'flood' ? '🌊' : draft.kind === 'roadwork' ? '🚧' : '🚦'
  const defaultBadge = draft.kind === 'flood'
    ? 'Ngập ~25cm'
    : `Chậm +${draft.delayMin}p`
  const badgeTxt = `${icon} ${draft.badge.trim() || defaultBadge}`
  const detailTxt = draft.detail.trim() || bi(
    'Điều phối viên ghim cảnh báo trực tiếp — Tài xế chú ý giảm tốc độ.',
    '配車担当メモ — 減速して安全走行してください。',
    'Live dispatcher road advisory — proceed with caution.'
  )
  return {
    id: `HZ-CUS-${Date.now()}`,
    kind: draft.kind,
    lat: draft.lat,
    lng: draft.lng,
    radiusKm: 0.9,
    delayMin: Math.max(1, Number(draft.delayMin) || 10),
    badge_vi: badgeTxt,
    badge_ja: badgeTxt,
    badge_en: badgeTxt,
    road_vi: roadName,
    road_ja: roadName,
    road_en: roadName,
    detail_vi: detailTxt,
    detail_ja: detailTxt,
    detail_en: detailTxt,
    isCustom: true
  }
}

export function buildVehicleGoogleMapsUrl(
  v: FleetVehicleMapItem,
  activeDir: EvaluatedRoadDirection | null,
  pose: SnappedVehiclePose
): string {
  const bk = v.active_booking
  if (bk) {
    const wp = activeDir?.labelAnchor
      ? `&waypoints=${activeDir.labelAnchor[0].toFixed(5)},${activeDir.labelAnchor[1].toFixed(5)}`
      : ''
    return `https://www.google.com/maps/dir/?api=1&origin=${bk.pickup_lat},${bk.pickup_lng}&destination=${bk.dropoff_lat},${bk.dropoff_lng}${wp}&travelmode=driving`
  }
  return `https://www.google.com/maps/?q=${pose.lat},${pose.lng}`
}

export function hazardStrokeHex(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return '#0284C7'
    case 'roadwork': return '#D97706'
    default: return '#EF4444'
  }
}

export function hazardFillRgba(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return 'rgba(14, 165, 233, 0.16)'
    case 'roadwork': return 'rgba(217, 119, 6, 0.16)'
    default: return 'rgba(239, 68, 68, 0.16)'
  }
}

export function hazardBadgePillClass(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return 'bg-sky-600 text-white'
    case 'roadwork': return 'bg-amber-500 text-white'
    default: return 'bg-red-600 text-white'
  }
}

export function floatingPillClass(st: string): string {
  switch (st) {
    case 'on_trip': return 'bg-[#2563EB]'
    case 'pickup': return 'bg-[#7C3AED]'
    case 'overdue':
    case 'need_sub': return 'bg-[#D97706]'
    case 'waiting':
    case 'completed_today': return 'bg-[#059669]'
    case 'monthly_off': return 'bg-[#0891B2]'
    case 'maintenance': return 'bg-[#DC2626]'
    default: return 'bg-slate-800'
  }
}

export function stateBadgeTone(st: string): string {
  switch (st) {
    case 'on_trip': return 'info'
    case 'pickup': return 'info'
    case 'overdue': return 'warn'
    case 'need_sub': return 'warn'
    case 'waiting': return 'ok'
    case 'completed_today': return 'teal'
    case 'monthly_off': return 'teal'
    case 'maintenance': return 'danger'
    default: return ''
  }
}

export function formatFleetStateLabel(st: string, bi: BiTranslator): string {
  switch (st) {
    case 'on_trip': return bi('Đang chở khách', '乗客輸送中', 'Passenger Onboard')
    case 'pickup': return bi('Đang tới điểm đón', '迎車移動中', 'En Route to Pickup')
    case 'overdue': return bi('Treo ca quá hạn', '未完了超過', 'Overdue Unclosed')
    case 'need_sub': return bi('Cần xe thay thế (BU)', '代替手配要', 'Needs Replacement')
    case 'waiting': return bi('Chờ xuất phát', '出発待機中', 'Scheduled Waiting')
    case 'completed_today': return bi('Đã xong ca hôm nay', '本日運行完了', 'Shift Completed')
    case 'monthly_off': return bi('Khách nghỉ tháng (Trống)', '月極運休空き', 'Monthly Off Pool')
    case 'maintenance': return bi('Đang bảo dưỡng / Khóa KT', '整備・車検中', 'In Maintenance')
    default: return bi('Đang rảnh tại bãi', '待機中（空き）', 'Idle at Depot')
  }
}

export function formatFleetStateShortLabel(st: string, bi: BiTranslator): string {
  switch (st) {
    case 'on_trip': return bi('Đang chạy', '乗車中', 'Onboard')
    case 'pickup': return bi('Đang đón', '迎車中', 'Pickup')
    case 'overdue': return bi('Quá hạn', '未完超過', 'Overdue')
    case 'need_sub': return bi('Cần đổi xe', '代替要', 'Need Sub')
    case 'waiting': return bi('Chờ ca', '待機中', 'Waiting')
    case 'completed_today': return bi('Xong ca', '完了', 'Done')
    case 'monthly_off': return bi('Nghỉ tháng', '運休空', 'MO Pool')
    case 'maintenance': return bi('Bảo dưỡng', '整備中', 'Maint.')
    default: return bi('Xe rảnh', '空き', 'Idle')
  }
}

export function formatOverdueKindLabel(kind: string, endDate: string, bi: BiTranslator): string {
  switch (kind) {
    case 'UNFINISHED_ONBOARD':
      return bi(
        `Đã đón khách từ ${endDate} nhưng hết ngày chưa chốt Hoàn thành`,
        `${endDate} 乗車中のまま未完了（完了処理が必要）`,
        `Passenger boarded on ${endDate} — not marked Completed at EOD`
      )
    case 'UNFINISHED_PICKUP':
      return bi(
        `Đang đi đón từ ${endDate} nhưng hết ngày chưa hoàn tất ca`,
        `${endDate} 迎車中のまま未完了`,
        `En route since ${endDate} — unclosed at EOD`
      )
    case 'UNPICKED_WAITING':
      return bi(
        `Hết ngày ${endDate} nhưng xe CHƯA đón khách (Xác nhận Hủy/No-Show hoặc Chốt bù)`,
        `${endDate} 未乗車のまま終了（取消/No-Show または完了確定を選択）`,
        `Ended ${endDate} without pickup — Cancel (No-Show) or Retro-Complete`
      )
    default:
      return bi(
        `Yêu cầu từ ${endDate} đã quá ngày chưa xử lý`,
        `${endDate} 期限超過の未処理予約`,
        `Expired unfulfilled request from ${endDate}`
      )
  }
}
