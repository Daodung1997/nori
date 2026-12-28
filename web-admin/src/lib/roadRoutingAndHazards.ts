import {
  gatewayComputeRoute,
  isCommercialMapModeActive,
  mapEngineClientState
} from '~/composables/useMapEngineClient'

export type HazardKind = 'congestion' | 'flood' | 'roadwork'

export interface RoadHazardZone {
  id: string
  kind: HazardKind
  lat: number
  lng: number
  radiusKm: number
  delayMin: number
  badge_vi: string
  badge_ja: string
  badge_en: string
  road_vi: string
  road_ja: string
  road_en: string
  detail_vi: string
  detail_ja: string
  detail_en: string
  isCustom?: boolean
}

export interface RealRoadRouteResult {
  key: string
  points: Array<[number, number]>
  distanceKm: number
  durationMin: number
  congestionDelayMin?: number
  trafficLevel?: string
  roadNames: string[]
  viaSummary: string
  altPoints: Array<[number, number]>
  altDistanceKm: number
  altDurationMin: number
  altViaSummary: string
  engine: 'OSRM' | 'FOSSGIS' | 'Valhalla' | 'Vietmap' | 'GoogleTraffic' | 'DemoPeakTraffic' | 'Fallback'
}

export interface RouteHazardSegment {
  hazardId: string
  kind: HazardKind
  points: Array<[number, number]>
}

export interface RouteHazardAnalysis {
  matchedHazards: RoadHazardZone[]
  segments: RouteHazardSegment[]
  totalExtraDelayMin: number
}

export interface EvaluatedRoadDirection {
  slot: 'primary' | 'alt'
  isPriority: boolean
  points: Array<[number, number]>
  distanceKm: number
  baseDurationMin: number
  totalEtaMin: number
  viaSummary: string
  hazardAnalysis: RouteHazardAnalysis
  labelAnchor: [number, number]
  priorityReason_vi: string
  priorityReason_ja: string
  priorityReason_en: string
}

export interface DualRouteComparison {
  priorityDir: EvaluatedRoadDirection
  secondaryDir: EvaluatedRoadDirection
}

export const DEFAULT_ROAD_HAZARDS: RoadHazardZone[] = [
  {
    id: 'HZ-FLOOD-01',
    kind: 'flood',
    lat: 21.0712,
    lng: 105.8115,
    radiusKm: 0.9,
    delayMin: 8,
    badge_vi: '🌊 Ngập 20–25cm',
    badge_ja: '🌊 冠水 20–25cm',
    badge_en: '🌊 Flood 20–25cm',
    road_vi: 'Đường Võ Chí Công (đoạn Xuân La – Ciputra)',
    road_ja: 'ヴォーチコン通り（スアンラ〜シプトラ区間）',
    road_en: 'Vo Chi Cong Rd (Xuan La – Ciputra)',
    detail_vi: 'Ngập cục bộ 20–25cm tại làn gom bên phải khi mưa lớn. Xe 4–7 chỗ bám làn chính giữa, giữ tốc độ dưới 30 km/h.',
    detail_ja: '大雨時、右側側道にて20〜25cmの局地冠水あり。普通車は中央本線を通行し30km/h以下で走行推奨。',
    detail_en: 'Localized 20–25cm water pooling on right service lane. 4–7 seaters stay on center main lanes under 30 km/h.'
  },
  {
    id: 'HZ-CONG-01',
    kind: 'congestion',
    lat: 21.0752,
    lng: 105.7862,
    radiusKm: 1.05,
    delayMin: 16,
    badge_vi: '🚦 Ùn tắc +16p',
    badge_ja: '🚦 渋滞 +16分',
    badge_en: '🚦 Jam +16m',
    road_vi: 'Đường Phạm Văn Đồng – Lối lên Cầu Thăng Long',
    road_ja: 'ファムバンドン通り・タンロン橋入口',
    road_en: 'Pham Van Dong Rd – Thang Long Bridge Ramp',
    detail_vi: 'Ùn tắc kéo dài 1.5km hướng đi KCN Bắc Thăng Long · Tốc độ TB 14 km/h. Khuyến nghị đổi sang tuyến Cầu Nhật Tân.',
    detail_ja: 'タンロン工業団地方面へ約1.5km渋滞（平均14km/h）。ニャッタン橋ルートへの迂回を推奨。',
    detail_en: '1.5km slow queue toward Thang Long IP (avg 14 km/h). Consider detouring via Nhat Tan Bridge.'
  },
  {
    id: 'HZ-CONG-02',
    kind: 'congestion',
    lat: 21.0068,
    lng: 105.7946,
    radiusKm: 1.15,
    delayMin: 18,
    badge_vi: '🚦 Ùn tắc +18p',
    badge_ja: '🚦 激しい渋滞 +18分',
    badge_en: '🚦 Heavy Jam +18m',
    road_vi: 'Vành đai 3 trên cao (Khuất Duy Tiến – BigC Thăng Long)',
    road_ja: '環状3号高架線（クアットズイティエン〜BigC交差点）',
    road_en: 'Ring Road 3 Elevated (Khuat Duy Tien – BigC)',
    detail_vi: 'Mật độ xe rất đông tại nút lên xuống Trần Duy Hưng – Đại lộ Thăng Long · Tốc độ TB 12 km/h, chậm khoảng 18 phút.',
    detail_ja: 'チャンズイフン・タンロン大通りランプ付近で激しい渋滞（平均12km/h・約18分遅延）。',
    detail_en: 'Heavy congestion at Tran Duy Hung – Thang Long Blvd interchange (avg 12 km/h, +18 min delay).'
  },
  {
    id: 'HZ-FLOOD-02',
    kind: 'flood',
    lat: 21.0046,
    lng: 105.7248,
    radiusKm: 1.05,
    delayMin: 10,
    badge_vi: '🌊 Ngập hầm 30cm',
    badge_ja: '🌊 アンダーパス冠水 30cm',
    badge_en: '🌊 Underpass Flood 30cm',
    road_vi: 'Hầm chui số 3 Đại lộ Thăng Long (Km9+600 An Khánh)',
    road_ja: 'タンロン大通り第3アンダーパス（Km9+600）',
    road_en: 'Thang Long Blvd Underpass #3 (Km9+600)',
    detail_vi: 'Điểm ngập 25–35cm tại đường gom hầm chui. Xe sedan gầm thấp (Camry/Vios) đi thẳng làn cao tốc chính, KHÔNG xuống đường gom.',
    detail_ja: '側道アンダーパスで25〜35cmの冠水注意。セダン車は側道へ降りず中央高速本線を直進してください。',
    detail_en: '25–35cm flooding in service-road underpass. Low-clearance sedans must remain on central express lanes.'
  },
  {
    id: 'HZ-CONG-03',
    kind: 'congestion',
    lat: 21.0045,
    lng: 105.8755,
    radiusKm: 1.15,
    delayMin: 14,
    badge_vi: '🚦 Đông xe +14p',
    badge_ja: '🚦 混雑 +14分',
    badge_en: '🚦 Slow +14m',
    road_vi: 'Cầu Vĩnh Tuy – Nút giao Minh Khai / Cổ Linh',
    road_ja: 'ヴィントゥイ橋・ミンカイ／コーリン交差点',
    road_en: 'Vinh Tuy Bridge – Minh Khai / Co Linh',
    detail_vi: 'Lưu lượng phương tiện lớn hướng sang Long Biên, QL5 và Cao tốc Hà Nội – Bắc Ninh / Hải Phòng · Chậm +14 phút.',
    detail_ja: 'ロンビエン・国道5号・バクニン／ハイフォン高速方面への交通集中により約14分遅延。',
    detail_en: 'High traffic volume crossing toward Long Bien, NH5, and Bac Ninh / Hai Phong Expressway (+14 min).'
  },
  {
    id: 'HZ-WORK-01',
    kind: 'roadwork',
    lat: 21.0592,
    lng: 105.8268,
    radiusKm: 0.85,
    delayMin: 7,
    badge_vi: '🚧 Thi công +7p',
    badge_ja: '🚧 道路工事 +7分',
    badge_en: '🚧 Roadwork +7m',
    road_vi: 'Đường Âu Cơ – Nghi Tàm (Tây Hồ)',
    road_ja: 'アウコー・ギタム通り（タイホー区）',
    road_en: 'Au Co – Nghi Tam Dyke Rd (Tay Ho)',
    detail_vi: 'Rào chắn thi công thu hẹp 1 làn mặt đê · Xe khách 29–45 chỗ hạn chế quay đầu, ưu tiên đi thẳng Võ Chí Công.',
    detail_ja: '堤防拡幅工事による車線規制あり。29〜45人乗りバスは転回不可、ヴォーチコン通り経由を推奨。',
    detail_en: 'Lane narrowing due to dyke roadworks. 29–45 seat coaches avoid U-turns; prefer Vo Chi Cong corridor.'
  },
  {
    id: 'HZ-CONG-04',
    kind: 'congestion',
    lat: 21.1195,
    lng: 105.7835,
    radiusKm: 0.9,
    delayMin: 9,
    badge_vi: '🚦 Giao ca KCN +9p',
    badge_ja: '🚦 工業団地混雑 +9分',
    badge_en: '🚦 Shift Traffic +9m',
    road_vi: 'Cổng chính KCN Bắc Thăng Long – Võ Văn Kiệt',
    road_ja: 'タンロン工業団地正門・ヴォーバンキエット交差点',
    road_en: 'Thang Long IP Main Gate – Vo Van Kiet',
    detail_vi: 'Đông xe đưa đón chuyên gia và công nhân giờ giao ca tại vòng xuyến cổng chính KCN Thăng Long.',
    detail_ja: 'シフト交代時間帯につき、タンロン工業団地正門ロータリー周辺で送迎バスが混雑中。',
    detail_en: 'Shift-change shuttle congestion around Thang Long Industrial Park main roundabout.'
  },
  {
    id: 'HZ-CONG-05',
    kind: 'congestion',
    lat: 21.1558,
    lng: 106.1125,
    radiusKm: 1.25,
    delayMin: 12,
    badge_vi: '🚦 Đông xe tải +12p',
    badge_ja: '🚦 大型車混雑 +12分',
    badge_en: '🚦 Truck Queue +12m',
    road_vi: 'Nút giao QL1A – QL18 vào KCN Quế Võ (Bắc Ninh)',
    road_ja: '国道1A・18号交差点（バクニン・クエヴォ工業団地入口）',
    road_en: 'NH1A – NH18 Interchange (Que Vo IP, Bac Ninh)',
    detail_vi: 'Xe tải container dồn ứ tại nhánh rẽ vào KCN Quế Võ · Tài xế chú ý giữ khoảng cách an toàn.',
    detail_ja: 'クエヴォ工業団地分岐ランプにてコンテナ車列あり。車間距離を十分に確保してください。',
    detail_en: 'Container truck queue at Que Vo IP exit ramp; maintain safe following distance.'
  },
  {
    id: 'HZ-FLOOD-03',
    kind: 'flood',
    lat: 20.8465,
    lng: 106.7215,
    radiusKm: 1.3,
    delayMin: 15,
    badge_vi: '🌊 Ngập triều cường 25cm',
    badge_ja: '🌊 高潮冠水 25cm',
    badge_en: '🌊 Tidal Flood 25cm',
    road_vi: 'Đường Nguyễn Bỉnh Khiêm – KCN Đình Vũ (Hải Phòng)',
    road_ja: 'グエンビンキエム通り・ディンヴー港湾区間（ハイフォン）',
    road_en: 'Nguyen Binh Khiem Rd – Dinh Vu Port (Hai Phong)',
    detail_vi: 'Ngập nước 20–30cm do triều cường kèm xe container xếp hàng vào cảng · Chậm +15 phút.',
    detail_ja: '満潮による20〜30cmの冠水および港湾コンテナ車列により約15分遅延。',
    detail_en: '20–30cm tidal water pooling and port container traffic causing ~15 min delay.'
  }
]

const CUSTOM_HAZARDS_STORAGE_KEY = 'nori_custom_road_hazards_v1'
const ROUTE_SESSION_PREFIX = 'nori_road_geom_v5_'

const memoryRouteCache = new Map<string, RealRoadRouteResult>()
const inflightRoutePromises = new Map<string, Promise<RealRoadRouteResult>>()

export function loadCustomRoadHazards(): RoadHazardZone[] {
  if (typeof window === 'undefined') return []
  try {
    const raw = window.localStorage.getItem(CUSTOM_HAZARDS_STORAGE_KEY)
    if (!raw) return []
    const parsed = JSON.parse(raw) as unknown
    if (!Array.isArray(parsed)) return []
    return parsed.filter((x): x is RoadHazardZone => Boolean(x && typeof x === 'object' && 'id' in x && 'lat' in x && 'lng' in x))
  } catch {
    return []
  }
}

export function saveCustomRoadHazards(list: RoadHazardZone[]): void {
  if (typeof window === 'undefined') return
  try {
    window.localStorage.setItem(CUSTOM_HAZARDS_STORAGE_KEY, JSON.stringify(list))
  } catch {
    // ignore storage quota errors
  }
}

export function haversineKm(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const R = 6371.0
  const dLat = ((lat2 - lat1) * Math.PI) / 180
  const dLng = ((lng2 - lng1) * Math.PI) / 180
  const a
    = Math.sin(dLat / 2) * Math.sin(dLat / 2)
      + Math.cos((lat1 * Math.PI) / 180) * Math.cos((lat2 * Math.PI) / 180) * Math.sin(dLng / 2) * Math.sin(dLng / 2)
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(Math.max(0, 1 - a)))
}

export function routeCacheKey(pLat: number, pLng: number, dLat: number, dLng: number): string {
  return `${pLat.toFixed(4)},${pLng.toFixed(4)}->${dLat.toFixed(4)},${dLng.toFixed(4)}`
}

function decodePolyline6(encoded: string): Array<[number, number]> {
  const pts: Array<[number, number]> = []
  let index = 0
  let lat = 0
  let lng = 0
  while (index < encoded.length) {
    let shift = 0
    let result = 0
    let b = 0
    do {
      b = encoded.charCodeAt(index++) - 63
      result |= (b & 0x1f) << shift
      shift += 5
    } while (b >= 0x20 && index <= encoded.length)
    const dlat = (result & 1) !== 0 ? ~(result >> 1) : (result >> 1)
    lat += dlat

    shift = 0
    result = 0
    do {
      b = encoded.charCodeAt(index++) - 63
      result |= (b & 0x1f) << shift
      shift += 5
    } while (b >= 0x20 && index <= encoded.length)
    const dlng = (result & 1) !== 0 ? ~(result >> 1) : (result >> 1)
    lng += dlng

    pts.push([lat / 1e6, lng / 1e6])
  }
  return pts
}

interface OsrmStepItem {
  name?: string
  ref?: string
  distance?: number
}

interface OsrmRouteItem {
  distance?: number
  duration?: number
  geometry?: {
    coordinates?: Array<[number, number]>
  }
  legs?: Array<{
    steps?: OsrmStepItem[]
  }>
}

interface OsrmResponsePayload {
  code?: string
  routes?: OsrmRouteItem[]
}

function extractTopRoadNames(steps: OsrmStepItem[]): string[] {
  const weights = new Map<string, number>()
  for (const s of steps) {
    const rawName = (s.name || s.ref || '').trim()
    if (!rawName || rawName.length < 3) continue
    weights.set(rawName, (weights.get(rawName) || 0) + (s.distance || 50))
  }
  return [...weights.entries()]
    .sort((a, b) => b[1] - a[1])
    .slice(0, 4)
    .map(([name]) => name)
}

interface CandidateStreetRoute {
  points: Array<[number, number]>
  distanceKm: number
  durationMin: number
  roadNames: string[]
  viaSummary: string
  engine: 'OSRM' | 'FOSSGIS' | 'Valhalla'
}

function pointToPolylineMinKm(lat: number, lng: number, poly: Array<[number, number]>): number {
  let best = Infinity
  const step = Math.max(1, Math.floor(poly.length / 45))
  for (let i = 0; i < poly.length; i += step) {
    const d = haversineKm(lat, lng, poly[i]![0], poly[i]![1])
    if (d < best) best = d
  }
  return best
}

function sharesSameRedRiverBridge(a: Array<[number, number]>, b: Array<[number, number]>): boolean {
  if (a.length < 2 || b.length < 2) return false
  const start = a[0]!
  const end = a[a.length - 1]!
  const crossesNorth = (start[0] < 21.075 && end[0] > 21.098) || (start[0] > 21.098 && end[0] < 21.075)
  if (crossesNorth) {
    const bothThangLong = pointToPolylineMinKm(21.0967, 105.7863, a) < 0.75 && pointToPolylineMinKm(21.0967, 105.7863, b) < 0.75
    const bothNhatTan = pointToPolylineMinKm(21.0935, 105.8215, a) < 0.75 && pointToPolylineMinKm(21.0935, 105.8215, b) < 0.75
    if (bothThangLong || bothNhatTan) return true
  }
  const crossesEast = Math.abs(end[1] - start[1]) > 0.18 && (end[1] > 105.90 || start[1] > 105.90)
  if (crossesEast) {
    const bothVinhTuy = pointToPolylineMinKm(21.0035, 105.8760, a) < 0.75 && pointToPolylineMinKm(21.0035, 105.8760, b) < 0.75
    const bothThanhTri = pointToPolylineMinKm(20.9942, 105.9015, a) < 0.75 && pointToPolylineMinKm(20.9942, 105.9015, b) < 0.75
    if (bothVinhTuy || bothThanhTri) return true
  }
  return false
}

function calibrateVietnamDurationMin(distKm: number, rawMin: number, engine: CandidateStreetRoute['engine']): number {
  if (distKm <= 0.2) return 1
  if (engine === 'Valhalla') {
    const speed = Math.max(20, Math.min(68, (distKm / (Math.max(1, rawMin) / 60)) * 1.14))
    return Math.max(2, Math.round((distKm / speed) * 60))
  }
  const factor = distKm <= 10 ? 1.35 : distKm <= 25 ? 1.30 : distKm <= 55 ? 1.30 - ((distKm - 25) / 30) * 0.18 : 1.12
  const cal = Math.round(rawMin * factor)
  const minR = Math.round((distKm / 62) * 60)
  const maxR = Math.max(minR + 1, Math.round((distKm / 18) * 60))
  return Math.max(2, Math.min(maxR, Math.max(minR, cal)))
}

function isDistinctRoadCorridor(a: Array<[number, number]>, b: Array<[number, number]>): boolean {
  if (a.length < 3 || b.length < 3) return false
  if (sharesSameRedRiverBridge(a, b)) return false
  const start = a[0]!
  const end = a[a.length - 1]!
  const directKm = Math.max(1.0, haversineKm(start[0], start[1], end[0], end[1]))
  const minMaxSep = Math.max(0.55, Math.min(1.25, directKm * 0.16))
  const minAvgSep = Math.max(0.28, Math.min(0.55, directKm * 0.08))

  const fracs = [0.18, 0.32, 0.46, 0.56, 0.70, 0.82]
  let maxSepKm = 0
  let sumSepKm = 0
  let firstHalf = 0
  let secondHalf = 0
  for (let i = 0; i < fracs.length; i++) {
    const pt = interpolateAlongRoadPolyline(b, fracs[i]!)
    const d = pointToPolylineMinKm(pt.lat, pt.lng, a)
    if (d > maxSepKm) maxSepKm = d
    sumSepKm += d
    if (d >= minAvgSep) {
      if (i < 3) firstHalf++
      else secondHalf++
    }
  }
  const avgSep = sumSepKm / fracs.length
  return maxSepKm >= minMaxSep && avgSep >= minAvgSep && (firstHalf + secondHalf) >= 3 && firstHalf >= 1 && secondHalf >= 1
}

function chooseStrategicDetourWaypoints(
  pLat: number,
  pLng: number,
  dLat: number,
  dLng: number,
  primaryPts: Array<[number, number]>
): Array<[number, number]> {
  const crossesRedRiverNorth = (pLat < 21.075 && dLat > 21.098) || (pLat > 21.098 && dLat < 21.075)
  if (crossesRedRiverNorth) {
    const nhatTan: [number, number] = [21.0935, 105.8215]
    const thangLong: [number, number] = [21.0967, 105.7863]
    const dNt = pointToPolylineMinKm(nhatTan[0], nhatTan[1], primaryPts)
    const dTl = pointToPolylineMinKm(thangLong[0], thangLong[1], primaryPts)
    return dNt < dTl ? [thangLong] : [nhatTan]
  }

  const crossesRedRiverEast = Math.abs(dLng - pLng) > 0.22 && (dLng > 105.95 || pLng > 105.95)
  if (crossesRedRiverEast) {
    const vinhTuy: [number, number] = [21.0035, 105.8760]
    const thanhTri: [number, number] = [20.9942, 105.9015]
    const dVt = pointToPolylineMinKm(vinhTuy[0], vinhTuy[1], primaryPts)
    const dTt = pointToPolylineMinKm(thanhTri[0], thanhTri[1], primaryPts)
    return dVt < dTt ? [thanhTri] : [vinhTuy]
  }

  const dLatSpan = dLat - pLat
  const dLngSpan = dLng - pLng
  const chord = Math.max(0.015, Math.hypot(dLatSpan, dLngSpan))
  const offsetDeg = Math.min(0.038, Math.max(0.013, chord * 0.24))
  const midInterp = interpolateAlongRoadPolyline(primaryPts, 0.5)
  const perpLat = (-dLngSpan / chord) * offsetDeg
  const perpLng = (dLatSpan / chord) * offsetDeg
  return [
    [midInterp.lat + perpLat, midInterp.lng + perpLng],
    [midInterp.lat - perpLat, midInterp.lng - perpLng]
  ]
}

function harmonizeAltDurationMin(
  primaryKm: number,
  primaryMin: number,
  primaryEngine: CandidateStreetRoute['engine'],
  altKm: number,
  rawAltMin: number,
  altEngine: CandidateStreetRoute['engine'] | 'Fallback'
): number {
  if (primaryEngine === altEngine || primaryKm <= 0.5 || primaryMin <= 0) {
    return Math.max(3, rawAltMin)
  }
  // Harmonize cross-engine speed models (e.g. OSRM free-flow vs Valhalla intersection-penalized)
  const primarySpeedKmh = Math.max(18, Math.min(65, primaryKm / (primaryMin / 60)))
  const expectedFromPrimaryScale = Math.round((altKm / primarySpeedKmh) * 60)
  const blended = Math.round(expectedFromPrimaryScale * 0.72 + rawAltMin * 0.28)
  return Math.max(3, blended)
}

function buildFallbackSecondaryCorridor(primary: Array<[number, number]>): {
  points: Array<[number, number]>
  distanceKm: number
  durationMin: number
  viaSummary: string
} {
  const start = primary[0]!
  const end = primary[primary.length - 1]!
  const dLat = end[0] - start[0]
  const dLng = end[1] - start[1]
  const chordLen = Math.max(0.015, Math.hypot(dLat, dLng))
  const perpLat = (-dLng / chordLen) * Math.min(0.032, chordLen * 0.22)
  const perpLng = (dLat / chordLen) * Math.min(0.032, chordLen * 0.22)

  const q1: [number, number] = [start[0] + dLat * 0.28 + perpLat * 0.85, start[1] + dLng * 0.28 + perpLng * 0.85]
  const mid: [number, number] = [start[0] + dLat * 0.54 + perpLat, start[1] + dLng * 0.54 + perpLng]
  const q3: [number, number] = [start[0] + dLat * 0.8 + perpLat * 0.65, start[1] + dLng * 0.8 + perpLng * 0.65]
  const pts: Array<[number, number]> = [start, q1, mid, q3, end]
  let dist = 0
  for (let i = 1; i < pts.length; i++) {
    dist += haversineKm(pts[i - 1]![0], pts[i - 1]![1], pts[i]![0], pts[i]![1])
  }
  const km = Math.max(1.2, Number((dist * 1.15).toFixed(1)))
  return {
    points: pts,
    distanceKm: km,
    durationMin: Math.max(4, Math.round(km / 0.58)),
    viaSummary: 'Tuyến vành đai / đường nhánh thay thế'
  }
}

async function tryFetchOsrmCandidates(
  baseUrl: string,
  engineLabel: 'OSRM' | 'FOSSGIS',
  coordsPath: string
): Promise<CandidateStreetRoute[]> {
  if (typeof fetch === 'undefined') return []
  const ctrl = new AbortController()
  const timer = setTimeout(() => ctrl.abort(), 5000)
  try {
    const url = `${baseUrl}/route/v1/driving/${coordsPath}?overview=full&geometries=geojson&alternatives=3&steps=true`
    const resp = await fetch(url, { signal: ctrl.signal })
    if (!resp.ok) return []
    const json = (await resp.json()) as OsrmResponsePayload
    if (json.code !== 'Ok' || !json.routes?.length) return []

    const out: CandidateStreetRoute[] = []
    for (const r of json.routes) {
      const coords = r.geometry?.coordinates || []
      if (coords.length < 3) continue
      const points: Array<[number, number]> = coords.map(([lng, lat]) => [lat, lng])
      const allSteps: OsrmStepItem[] = []
      for (const leg of r.legs || []) {
        if (leg.steps) allSteps.push(...leg.steps)
      }
      const roadNames = extractTopRoadNames(allSteps)
      out.push({
        points,
        distanceKm: Math.max(0.5, Number(((r.distance || 1000) / 1000).toFixed(1))),
        durationMin: Math.max(3, Math.round((r.duration || 300) / 60)),
        roadNames,
        viaSummary: roadNames.slice(0, 3).join(' → '),
        engine: engineLabel
      })
    }
    return out
  } catch {
    return []
  } finally {
    clearTimeout(timer)
  }
}

interface ValhallaManeuver {
  street_names?: string[]
  length?: number
}

interface ValhallaLeg {
  shape?: string
  maneuvers?: ValhallaManeuver[]
}

interface ValhallaTrip {
  summary?: {
    length?: number
    time?: number
  }
  legs?: ValhallaLeg[]
}

interface ValhallaPayload {
  trip?: ValhallaTrip
  alternates?: Array<{ trip?: ValhallaTrip }>
}

async function tryFetchValhallaCandidates(
  pLat: number,
  pLng: number,
  dLat: number,
  dLng: number
): Promise<CandidateStreetRoute[]> {
  if (typeof fetch === 'undefined') return []
  const ctrl = new AbortController()
  const timer = setTimeout(() => ctrl.abort(), 5000)
  try {
    const body = {
      locations: [
        { lat: pLat, lon: pLng },
        { lat: dLat, lon: dLng }
      ],
      costing: 'auto',
      alternates: 1,
      directions_options: { units: 'kilometers' }
    }
    const resp = await fetch('https://valhalla1.openstreetmap.de/route', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(body),
      signal: ctrl.signal
    })
    if (!resp.ok) return []
    const json = (await resp.json()) as ValhallaPayload
    const trips: ValhallaTrip[] = []
    if (json.trip) trips.push(json.trip)
    for (const alt of json.alternates || []) {
      if (alt.trip) trips.push(alt.trip)
    }

    const out: CandidateStreetRoute[] = []
    for (const t of trips) {
      const leg = t.legs?.[0]
      if (!leg?.shape) continue
      const points = decodePolyline6(leg.shape)
      if (points.length < 3) continue
      const weights = new Map<string, number>()
      for (const m of leg.maneuvers || []) {
        const nm = m.street_names?.[0]?.trim()
        if (nm && nm.length >= 3) {
          weights.set(nm, (weights.get(nm) || 0) + (m.length || 0.2))
        }
      }
      const roadNames = [...weights.entries()]
        .sort((a, b) => b[1] - a[1])
        .slice(0, 4)
        .map(([n]) => n)
      out.push({
        points,
        distanceKm: Math.max(0.5, Number((t.summary?.length || 1).toFixed(1))),
        durationMin: Math.max(3, Math.round((t.summary?.time || 300) / 60)),
        roadNames,
        viaSummary: roadNames.slice(0, 3).join(' → '),
        engine: 'Valhalla'
      })
    }
    return out
  } catch {
    return []
  } finally {
    clearTimeout(timer)
  }
}

export function getCachedRoadRoute(pLat: number, pLng: number, dLat: number, dLng: number): RealRoadRouteResult | null {
  const key = routeCacheKey(pLat, pLng, dLat, dLng)
  const mem = memoryRouteCache.get(key)
  if (mem && mem.altPoints.length >= 3) return mem
  if (typeof window !== 'undefined') {
    try {
      const raw = window.sessionStorage.getItem(ROUTE_SESSION_PREFIX + key)
      if (raw) {
        const parsed = JSON.parse(raw) as RealRoadRouteResult
        if (parsed && Array.isArray(parsed.points) && parsed.points.length >= 3 && Array.isArray(parsed.altPoints) && parsed.altPoints.length >= 3) {
          memoryRouteCache.set(key, parsed)
          return parsed
        }
      }
    } catch {
      // ignore sessionStorage error
    }
  }
  return null
}

export function clearClientRoadRouteCaches(): void {
  memoryRouteCache.clear()
  inflightRoutePromises.clear()
  if (typeof window !== 'undefined') {
    try {
      const toRemove: string[] = []
      for (let i = 0; i < window.sessionStorage.length; i++) {
        const k = window.sessionStorage.key(i)
        if (k && k.startsWith(ROUTE_SESSION_PREFIX)) toRemove.push(k)
      }
      for (const k of toRemove) window.sessionStorage.removeItem(k)
    } catch {
      // ignore storage errors
    }
  }
}

export async function fetchRealRoadRoute(
  pLat: number,
  pLng: number,
  dLat: number,
  dLng: number,
  fallbackCorridor?: Array<[number, number]>,
  vehicleId?: string
): Promise<RealRoadRouteResult> {
  const modeCacheTag = `${mapEngineClientState.engine_mode}:${mapEngineClientState.revision}`
  const cached = !isCommercialMapModeActive() ? getCachedRoadRoute(pLat, pLng, dLat, dLng) : memoryRouteCache.get(`${modeCacheTag}:${routeCacheKey(pLat, pLng, dLat, dLng)}`)
  if (cached) return cached

  const baseKey = routeCacheKey(pLat, pLng, dLat, dLng)
  const key = isCommercialMapModeActive() ? `${modeCacheTag}:${baseKey}` : baseKey
  const existing = inflightRoutePromises.get(key)
  if (existing) return existing

  const promise = (async (): Promise<RealRoadRouteResult> => {
    // Mode 2 (100% Vietmap) & Mode 3 (Vietmap + Google Peak): query Rust Map Gateway first (shared 5-min cache)
    if (isCommercialMapModeActive()) {
      const gwPlan = await gatewayComputeRoute(
        [{ lat: pLat, lng: pLng }, { lat: dLat, lng: dLng }],
        vehicleId
      )
      if (gwPlan && gwPlan.primary.polyline.length >= 2) {
        const pOpt = gwPlan.primary
        const altOpt = gwPlan.alternative
        const synthAlt = altOpt && altOpt.polyline.length >= 2
          ? {
              points: altOpt.polyline,
              distanceKm: altOpt.distance_km,
              durationMin: altOpt.traffic_duration_minutes,
              viaSummary: altOpt.via_summary
            }
          : buildFallbackSecondaryCorridor(pOpt.polyline)
        const engineLabel: RealRoadRouteResult['engine'] = gwPlan.provider_used.includes('GOOGLE')
          ? 'GoogleTraffic'
          : gwPlan.provider_used.includes('DEMO')
            ? 'DemoPeakTraffic'
            : gwPlan.provider_used.includes('VIETMAP')
              ? 'Vietmap'
              : 'OSRM'
        const builtGw: RealRoadRouteResult = {
          key: baseKey,
          points: pOpt.polyline,
          distanceKm: pOpt.distance_km,
          durationMin: pOpt.traffic_duration_minutes,
          congestionDelayMin: pOpt.congestion_delay_minutes,
          trafficLevel: pOpt.traffic_level,
          roadNames: pOpt.via_summary.split('·').map(s => s.trim()).filter(Boolean),
          viaSummary: pOpt.via_summary,
          altPoints: synthAlt.points,
          altDistanceKm: synthAlt.distanceKm,
          altDurationMin: synthAlt.durationMin,
          altViaSummary: synthAlt.viaSummary,
          engine: engineLabel
        }
        memoryRouteCache.set(key, builtGw)
        return builtGw
      }
    }

    const directPath = `${pLng.toFixed(5)},${pLat.toFixed(5)};${dLng.toFixed(5)},${dLat.toFixed(5)}`

    // Query OSRM / FOSSGIS first for uniform speed scale; fall back to Valhalla only when OSRM is unavailable
    let osrmList = await tryFetchOsrmCandidates('https://router.project-osrm.org', 'OSRM', directPath)
    if (!osrmList.length) {
      osrmList = await tryFetchOsrmCandidates('https://routing.openstreetmap.de/routed-car', 'FOSSGIS', directPath)
    }
    const valhallaList = !osrmList.length ? await tryFetchValhallaCandidates(pLat, pLng, dLat, dLng) : []

    const candidates: CandidateStreetRoute[] = [...osrmList, ...valhallaList].map(c => ({
      ...c,
      durationMin: calibrateVietnamDurationMin(c.distanceKm, c.durationMin, c.engine)
    }))

    if (candidates.length > 0) {
      const primary = candidates[0]!
      let distinctAlt = candidates
        .slice(1)
        .find(c => isDistinctRoadCorridor(primary.points, c.points))
        || null

      // If direct engines only yielded 1 corridor, probe strategic bridge/perpendicular road-corridor waypoints via OSRM
      if (!distinctAlt) {
        const detourWaypoints = chooseStrategicDetourWaypoints(pLat, pLng, dLat, dLng, primary.points)
        const detourLists = await Promise.all(
          detourWaypoints.map(async ([wLat, wLng]) => {
            const wpPath = `${pLng.toFixed(5)},${pLat.toFixed(5)};${wLng.toFixed(5)},${wLat.toFixed(5)};${dLng.toFixed(5)},${dLat.toFixed(5)}`
            const res = await tryFetchOsrmCandidates('https://router.project-osrm.org', 'OSRM', wpPath)
            if (res.length) return res
            return tryFetchOsrmCandidates('https://routing.openstreetmap.de/routed-car', 'FOSSGIS', wpPath)
          })
        )
        const detourPool = detourLists
          .flat()
          .map(c => ({
            ...c,
            durationMin: calibrateVietnamDurationMin(c.distanceKm, c.durationMin, c.engine)
          }))
          .filter(c => isDistinctRoadCorridor(primary.points, c.points) && c.distanceKm <= primary.distanceKm * 1.95)
          .sort((a, b) => a.durationMin - b.durationMin)
        if (detourPool.length > 0) {
          distinctAlt = detourPool[0]!
        }
      }

      const synthAlt = distinctAlt || buildFallbackSecondaryCorridor(primary.points)
      const altEngine = distinctAlt ? distinctAlt.engine : 'Fallback'
      const harmonizedAltMin = harmonizeAltDurationMin(
        primary.distanceKm,
        primary.durationMin,
        primary.engine,
        synthAlt.distanceKm,
        synthAlt.durationMin,
        altEngine
      )
      const built: RealRoadRouteResult = {
        key,
        points: primary.points,
        distanceKm: primary.distanceKm,
        durationMin: primary.durationMin,
        roadNames: primary.roadNames,
        viaSummary: primary.viaSummary,
        altPoints: synthAlt.points,
        altDistanceKm: synthAlt.distanceKm,
        altDurationMin: harmonizedAltMin,
        altViaSummary: synthAlt.viaSummary,
        engine: primary.engine
      }

      memoryRouteCache.set(key, built)
      if (typeof window !== 'undefined') {
        try {
          window.sessionStorage.setItem(ROUTE_SESSION_PREFIX + key, JSON.stringify(built))
        } catch {
          // ignore quota error
        }
      }
      return built
    }

    const pts: Array<[number, number]> = fallbackCorridor && fallbackCorridor.length >= 2
      ? fallbackCorridor
      : [[pLat, pLng], [dLat, dLng]]
    let dist = 0
    for (let i = 1; i < pts.length; i++) {
      dist += haversineKm(pts[i - 1]![0], pts[i - 1]![1], pts[i]![0], pts[i]![1])
    }
    const baseKm = Math.max(1, Number((dist * 1.22).toFixed(1)))
    const synthAlt = buildFallbackSecondaryCorridor(pts)
    return {
      key,
      points: pts,
      distanceKm: baseKm,
      durationMin: Math.max(5, Math.round(baseKm / 0.65)),
      roadNames: [],
      viaSummary: '',
      altPoints: synthAlt.points,
      altDistanceKm: synthAlt.distanceKm,
      altDurationMin: synthAlt.durationMin,
      altViaSummary: synthAlt.viaSummary,
      engine: 'Fallback'
    }
  })()

  inflightRoutePromises.set(key, promise)
  try {
    return await promise
  } finally {
    inflightRoutePromises.delete(key)
  }
}

/**
 * Computes exact forward compass azimuth in degrees [0, 360), where 0° = North (up), 90° = East (right), 180° = South (down), 270° = West (left).
 */
export function computeBearingDeg(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const toRad = Math.PI / 180
  const phi1 = lat1 * toRad
  const phi2 = lat2 * toRad
  const dLambda = (lng2 - lng1) * toRad
  const y = Math.sin(dLambda) * Math.cos(phi2)
  const x = Math.cos(phi1) * Math.sin(phi2) - Math.sin(phi1) * Math.cos(phi2) * Math.cos(dLambda)
  if (Math.abs(x) < 1e-11 && Math.abs(y) < 1e-11) return 0
  const theta = Math.atan2(y, x)
  return ((theta * 180) / Math.PI + 360) % 360
}

/**
 * Unwraps target bearing relative to previous continuous CSS rotation angle so cars turn via the shortest arc.
 */
export function shortestRotationTarget(prevContinuousDeg: number, nextBearingDeg: number): number {
  const curMod = ((prevContinuousDeg % 360) + 360) % 360
  let delta = ((nextBearingDeg - curMod + 540) % 360) - 180
  if (Math.abs(delta) < 0.2) delta = 0
  return prevContinuousDeg + delta
}

/**
 * Natural deterministic parking angle for depot/idle cars without an active route.
 */
export function parkedVehicleHeadingDeg(vehicleId: string): number {
  let h = 17
  for (let i = 0; i < vehicleId.length; i++) {
    h = (h * 37 + vehicleId.charCodeAt(i)) % 360
  }
  const slots = [-35, -15, 0, 18, 42, 88, 125, 165, -145, -90]
  return slots[h % slots.length] || 0
}

export function compassHeadingLabel(deg: number): { arrow: string, vi: string, ja: string, en: string } {
  const norm = ((Math.round(deg) % 360) + 360) % 360
  if (norm >= 337.5 || norm < 22.5) return { arrow: '↑', vi: 'Hướng Bắc', ja: '北向き', en: 'North' }
  if (norm < 67.5) return { arrow: '↗', vi: 'Đông Bắc', ja: '北東向き', en: 'NE' }
  if (norm < 112.5) return { arrow: '→', vi: 'Hướng Đông', ja: '東向き', en: 'East' }
  if (norm < 157.5) return { arrow: '↘', vi: 'Đông Nam', ja: '南東向き', en: 'SE' }
  if (norm < 202.5) return { arrow: '↓', vi: 'Hướng Nam', ja: '南向き', en: 'South' }
  if (norm < 247.5) return { arrow: '↙', vi: 'Tây Nam', ja: '南西向き', en: 'SW' }
  if (norm < 292.5) return { arrow: '←', vi: 'Hướng Tây', ja: '西向き', en: 'West' }
  return { arrow: '↖', vi: 'Tây Bắc', ja: '北西向き', en: 'NW' }
}

/**
 * Interpolates a vehicle's exact position AND forward road bearing ON the real road polyline
 * by cumulative road distance, with smooth ~50m forward lookahead along street curves.
 */
export function interpolateAlongRoadPolyline(
  points: Array<[number, number]>,
  ratio: number
): { lat: number, lng: number, splitIndex: number, bearingDeg: number } {
  if (!points.length) return { lat: 21.0338, lng: 105.814, splitIndex: 0, bearingDeg: 0 }
  if (points.length === 1) return { lat: points[0]![0], lng: points[0]![1], splitIndex: 0, bearingDeg: 0 }

  const clamped = Math.max(0, Math.min(1, ratio))
  const cumDist: number[] = [0]
  let total = 0
  for (let i = 1; i < points.length; i++) {
    total += haversineKm(points[i - 1]![0], points[i - 1]![1], points[i]![0], points[i]![1])
    cumDist.push(total)
  }
  if (total <= 0.0001) {
    return { lat: points[0]![0], lng: points[0]![1], splitIndex: 0, bearingDeg: 0 }
  }

  const target = total * clamped
  let lat = points[points.length - 1]![0]
  let lng = points[points.length - 1]![1]
  let splitIndex = points.length - 2

  for (let i = 1; i < cumDist.length; i++) {
    const d0 = cumDist[i - 1]!
    const d1 = cumDist[i]!
    if (target <= d1 || i === cumDist.length - 1) {
      const segLen = Math.max(0.00001, d1 - d0)
      const frac = Math.max(0, Math.min(1, (target - d0) / segLen))
      const a = points[i - 1]!
      const b = points[i]!
      lat = a[0] + (b[0] - a[0]) * frac
      lng = a[1] + (b[1] - a[1]) * frac
      splitIndex = i - 1
      break
    }
  }

  // Smooth ~55m road lookahead (or lookbehind at very end of trip) for rock-steady car heading
  const lookAheadDist = Math.min(total, target + 0.055)
  let aheadLat = points[points.length - 1]![0]
  let aheadLng = points[points.length - 1]![1]
  if (total - target > 0.008) {
    for (let i = 1; i < cumDist.length; i++) {
      const d0 = cumDist[i - 1]!
      const d1 = cumDist[i]!
      if (lookAheadDist <= d1 || i === cumDist.length - 1) {
        const segLen = Math.max(0.00001, d1 - d0)
        const frac = Math.max(0, Math.min(1, (lookAheadDist - d0) / segLen))
        const a = points[i - 1]!
        const b = points[i]!
        aheadLat = a[0] + (b[0] - a[0]) * frac
        aheadLng = a[1] + (b[1] - a[1]) * frac
        break
      }
    }
    const bearingDeg = computeBearingDeg(lat, lng, aheadLat, aheadLng)
    return { lat, lng, splitIndex, bearingDeg }
  } else {
    const prevPt = points[Math.max(0, points.length - 2)]!
    const lastPt = points[points.length - 1]!
    const bearingDeg = computeBearingDeg(prevPt[0], prevPt[1], lastPt[0], lastPt[1])
    return { lat, lng, splitIndex, bearingDeg }
  }
}

/**
 * Deterministic progress ratio along road so each vehicle sits at a realistic point on its route.
 */
export function computeVehicleRoadProgress(vehicleId: string, fleetState: string, tripStep: string): number {
  let hash = 0
  for (let i = 0; i < vehicleId.length; i++) {
    hash = (hash * 31 + vehicleId.charCodeAt(i)) % 997
  }
  const jitter = (hash % 36) / 100 // 0.00 .. 0.35
  const stepUp = (tripStep || '').toUpperCase()
  if (fleetState === 'overdue') {
    return stepUp === 'ONBOARD' ? 0.72 : 0.04
  }
  if (fleetState === 'on_trip' || stepUp === 'ONBOARD') {
    return Math.min(0.86, 0.36 + jitter)
  }
  if (fleetState === 'pickup' || stepUp === 'PICKUP') {
    return 0.05 + (hash % 8) / 100
  }
  if (fleetState === 'completed_today' || stepUp === 'DONE') {
    return 1.0
  }
  return 0.0
}

/**
 * Analyzes which Traffic Congestion, Flooding, or Roadwork zones intersect a road polyline
 * and extracts contiguous road sub-segments so they can be highlighted directly on the road!
 */
export function analyzeRouteHazards(
  roadPoints: Array<[number, number]>,
  hazards: RoadHazardZone[]
): RouteHazardAnalysis {
  if (roadPoints.length < 2 || !hazards.length) {
    return { matchedHazards: [], segments: [], totalExtraDelayMin: 0 }
  }

  const matchedMap = new Map<string, RoadHazardZone>()
  const segments: RouteHazardSegment[] = []

  for (const hz of hazards) {
    let currentRun: Array<[number, number]> = []
    for (let i = 0; i < roadPoints.length; i++) {
      const pt = roadPoints[i]!
      const dist = haversineKm(pt[0], pt[1], hz.lat, hz.lng)
      let inside = dist <= hz.radiusKm
      // Also check midpoint for sparse segments so longer road links crossing a zone aren't skipped
      if (!inside && i > 0) {
        const prev = roadPoints[i - 1]!
        const midLat = (prev[0] + pt[0]) / 2
        const midLng = (prev[1] + pt[1]) / 2
        if (haversineKm(midLat, midLng, hz.lat, hz.lng) <= hz.radiusKm) {
          inside = true
          if (!currentRun.length) currentRun.push(prev)
        }
      }

      if (inside) {
        if (!currentRun.length && i > 0) {
          currentRun.push(roadPoints[i - 1]!)
        }
        currentRun.push(pt)
        matchedMap.set(hz.id, hz)
      } else if (currentRun.length >= 2) {
        currentRun.push(pt)
        segments.push({
          hazardId: hz.id,
          kind: hz.kind,
          points: currentRun
        })
        currentRun = []
      } else {
        currentRun = []
      }
    }
    if (currentRun.length >= 2) {
      segments.push({
        hazardId: hz.id,
        kind: hz.kind,
        points: currentRun
      })
    }
  }

  const matchedHazards = [...matchedMap.values()]
  const totalExtraDelayMin = matchedHazards.reduce((acc, h) => acc + h.delayMin, 0)
  return { matchedHazards, segments, totalExtraDelayMin }
}

function findWellSeparatedRouteAnchors(
  ptsA: Array<[number, number]>,
  ptsB: Array<[number, number]>
): { anchorA: [number, number], anchorB: [number, number] } {
  const fallbackA = interpolateAlongRoadPolyline(ptsA, 0.44)
  const fallbackB = interpolateAlongRoadPolyline(ptsB, 0.56)
  if (ptsA.length < 3 || ptsB.length < 3) {
    return {
      anchorA: [fallbackA.lat, fallbackA.lng],
      anchorB: [fallbackB.lat, fallbackB.lng]
    }
  }

  let bestSep = -1
  let bestB: [number, number] = [fallbackB.lat, fallbackB.lng]
  for (const frac of [0.28, 0.36, 0.45, 0.54, 0.63, 0.72]) {
    const posB = interpolateAlongRoadPolyline(ptsB, frac)
    const sep = pointToPolylineMinKm(posB.lat, posB.lng, ptsA)
    if (sep > bestSep) {
      bestSep = sep
      bestB = [posB.lat, posB.lng]
    }
  }

  let bestASep = -1
  let bestA: [number, number] = [fallbackA.lat, fallbackA.lng]
  for (const frac of [0.3, 0.4, 0.5, 0.6, 0.7]) {
    const posA = interpolateAlongRoadPolyline(ptsA, frac)
    const dToBAnchor = haversineKm(posA.lat, posA.lng, bestB[0], bestB[1])
    if (dToBAnchor > bestASep) {
      bestASep = dToBAnchor
      bestA = [posA.lat, posA.lng]
    }
  }

  return { anchorA: bestA, anchorB: bestB }
}

/**
 * Evaluates BOTH street corridors against live Traffic Congestion & Flooding zones
 * to designate the optimal recommended direction (`⭐ Hướng đi ưu tiên`) vs alternative (`🔀 Hướng đi 2`).
 */
export function evaluateDualRouteOptions(
  route: RealRoadRouteResult,
  hazards: RoadHazardZone[],
  considerHazards = true
): DualRouteComparison {
  const activeHazards = considerHazards ? hazards : []
  const altPts = route.altPoints.length >= 3 ? route.altPoints : buildFallbackSecondaryCorridor(route.points).points
  const altKm = route.altDistanceKm > 0 ? route.altDistanceKm : Number((route.distanceKm * 1.14).toFixed(1))
  const altMin = route.altDurationMin > 0 ? route.altDurationMin : Math.round(route.durationMin * 1.15)

  const hz1 = analyzeRouteHazards(route.points, activeHazards)
  const hz2 = analyzeRouteHazards(altPts, activeHazards)

  const eta1 = route.durationMin + hz1.totalExtraDelayMin
  const eta2 = altMin + hz2.totalExtraDelayMin

  const floods1 = hz1.matchedHazards.filter(h => h.kind === 'flood').length
  const floods2 = hz2.matchedHazards.filter(h => h.kind === 'flood').length

  const score1 = eta1 + floods1 * 9 + route.distanceKm * 0.15
  const score2 = eta2 + floods2 * 9 + altKm * 0.15
  const primaryWins = score1 <= score2

  const { anchorA, anchorB } = findWellSeparatedRouteAnchors(route.points, altPts)

  let reasonVi = 'Thời gian di chuyển nhanh & quãng đường tối ưu nhất'
  let reasonJa = '所要時間・走行距離ともに最適ルート'
  let reasonEn = 'Fastest travel time & most direct road corridor'

  if (primaryWins) {
    if (floods2 > floods1) {
      reasonVi = `Tối ưu hơn ~${Math.max(2, eta2 - eta1)} phút & tránh điểm ngập trên tuyến phụ`
      reasonJa = `冠水区間を回避し約${Math.max(2, eta2 - eta1)}分短縮`
      reasonEn = `Saves ~${Math.max(2, eta2 - eta1)} min & avoids flood zone`
    } else if (eta2 - eta1 >= 3) {
      reasonVi = `Nhanh hơn ${eta2 - eta1} phút so với hướng dự phòng`
      reasonJa = `代替ルートより${eta2 - eta1}分早い最適経路`
      reasonEn = `${eta2 - eta1} min faster than alternative corridor`
    }
  } else {
    if (floods1 > floods2) {
      reasonVi = `Khuyến nghị đi hướng này để tránh ${floods1} điểm ngập nước trên tuyến chính`
      reasonJa = `本線上の冠水ポイント（${floods1}箇所）を安全に迂回`
      reasonEn = `Recommended to bypass ${floods1} flood zone(s) on primary road`
    } else {
      reasonVi = `Tránh ùn tắc tuyến chính · Tiết kiệm ~${Math.max(2, eta1 - eta2)} phút`
      reasonJa = `本線の渋滞を回避し約${Math.max(2, eta1 - eta2)}分短縮`
      reasonEn = `Bypasses traffic jam · Saves ~${Math.max(2, eta1 - eta2)} min`
    }
  }

  const dir1: EvaluatedRoadDirection = {
    slot: 'primary',
    isPriority: primaryWins,
    points: route.points,
    distanceKm: route.distanceKm,
    baseDurationMin: route.durationMin,
    totalEtaMin: eta1,
    viaSummary: route.viaSummary || 'Trục chính đô thị / cao tốc',
    hazardAnalysis: hz1,
    labelAnchor: anchorA,
    priorityReason_vi: primaryWins ? reasonVi : '',
    priorityReason_ja: primaryWins ? reasonJa : '',
    priorityReason_en: primaryWins ? reasonEn : ''
  }

  const dir2: EvaluatedRoadDirection = {
    slot: 'alt',
    isPriority: !primaryWins,
    points: altPts,
    distanceKm: altKm,
    baseDurationMin: altMin,
    totalEtaMin: eta2,
    viaSummary: route.altViaSummary || 'Tuyến thay thế / đường tránh',
    hazardAnalysis: hz2,
    labelAnchor: anchorB,
    priorityReason_vi: !primaryWins ? reasonVi : '',
    priorityReason_ja: !primaryWins ? reasonJa : '',
    priorityReason_en: !primaryWins ? reasonEn : ''
  }

  return primaryWins
    ? { priorityDir: dir1, secondaryDir: dir2 }
    : { priorityDir: dir2, secondaryDir: dir1 }
}

/**
 * Snaps a raw hardware/mobile GPS coordinate onto the nearest road polyline vertex
 * and computes its forward road bearing & trip progress ratio [0..1].
 */
export function snapRawGpsToRoad(
  rawLat: number,
  rawLng: number,
  roadPoints: Array<[number, number]>
): { lat: number, lng: number, splitIndex: number, bearingDeg: number, progressRatio: number } {
  if (roadPoints.length < 2) {
    return { lat: rawLat, lng: rawLng, splitIndex: 0, bearingDeg: 0, progressRatio: 0 }
  }
  let bestIdx = 0
  let bestDist = Infinity
  const cumDist: number[] = [0]
  let total = 0
  for (let i = 0; i < roadPoints.length; i++) {
    if (i > 0) {
      total += haversineKm(roadPoints[i - 1]![0], roadPoints[i - 1]![1], roadPoints[i]![0], roadPoints[i]![1])
      cumDist.push(total)
    }
    const d = haversineKm(rawLat, rawLng, roadPoints[i]![0], roadPoints[i]![1])
    if (d < bestDist) {
      bestDist = d
      bestIdx = i
    }
  }
  const ratio = total > 0.001 ? (cumDist[bestIdx] || 0) / total : 0
  const snapped = interpolateAlongRoadPolyline(roadPoints, ratio)
  // If reported hardware GPS is > 0.6 km away from route (e.g. driver took an unmapped detour), keep true raw lat/lng
  if (bestDist > 0.6) {
    return {
      lat: rawLat,
      lng: rawLng,
      splitIndex: bestIdx,
      bearingDeg: snapped.bearingDeg,
      progressRatio: ratio
    }
  }
  return {
    lat: snapped.lat,
    lng: snapped.lng,
    splitIndex: snapped.splitIndex,
    bearingDeg: snapped.bearingDeg,
    progressRatio: ratio
  }
}
