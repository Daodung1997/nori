import {
  gatewayComputeRoute,
  gatewayReversePlace,
  gatewaySearchPlaces,
  isCommercialMapModeActive,
  mapEngineClientState
} from '~/composables/useMapEngineClient'

export interface PlaceSuggestionItem {
  name: string
  subtitle: string
  lat: number
  lng: number
  isLiveGeocode?: boolean
}

export type MapPickerSlotTarget =
  | { kind: 'pickup' }
  | { kind: 'dropoff' }
  | { kind: 'add' }
  | { kind: 'index'; index: number }

export interface ReverseGeocodeResult {
  label: string
  fullAddress: string
  lat: number
  lng: number
}

export interface CarDrivingRouteResult {
  points: Array<{ lat: number; lng: number }>
  distanceKm: number
  durationMin: number
  isRealRoad: boolean
}

interface LandmarkEntry {
  keys: string[]
  name: string
  area: string
  lat: number
  lng: number
}

const resolvedCoordCache = new Map<string, { lat: number; lng: number }>()

export function stripViLower(input: string): string {
  return input
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
}

export function cacheResolvedCoordinate(label: string, lat: number, lng: number): void {
  const key = stripViLower(label).trim()
  if (key && isVietnamCoord(lat, lng)) {
    resolvedCoordCache.set(key, { lat, lng })
  }
}

export function isVietnamCoord(lat: number, lng: number): boolean {
  return Number.isFinite(lat) && Number.isFinite(lng) && lat >= 8.0 && lat <= 23.8 && lng >= 102.0 && lng <= 110.2
}

export const NORI_VN_PLACE_CATALOG: LandmarkEntry[] = [
  { keys: ['lotte', '54 lieu giai', 'ロッテ'], name: 'Lotte Center Hà Nội', area: '54 Liễu Giai, Ba Đình, Hà Nội', lat: 21.0321, lng: 105.8126 },
  { keys: ['dao tan', 'myrcella', 'ダオタン'], name: 'Myrcella Đào Tấn', area: 'Ba Đình, Hà Nội', lat: 21.0342, lng: 105.8112 },
  { keys: ['thang long', 'dong anh', 'kim chung', 'タンロン'], name: 'KCN Thăng Long (Đông Anh)', area: 'Đông Anh, Hà Nội', lat: 21.1186, lng: 105.7812 },
  { keys: ['yen phong', 'samsung bac ninh', 'イエンフォン'], name: 'KCN Yên Phong (Bắc Ninh)', area: 'Yên Phong, Bắc Ninh', lat: 21.1982, lng: 105.9615 },
  { keys: ['keangnam', 'landmark 72', 'pham hung'], name: 'Keangnam Landmark 72', area: 'Phạm Hùng, Nam Từ Liêm, Hà Nội', lat: 21.0168, lng: 105.7838 },
  { keys: ['du parc', 'nikko', 'tran nhan tong', 'デュパルク'], name: 'Hotel du Parc Hanoi', area: '84 Trần Nhân Tông, Hai Bà Trưng, Hà Nội', lat: 21.0185, lng: 105.8427 },
  { keys: ['linh lang', 'azumaya', 'phan ke binh', 'アズマヤ'], name: 'Azumaya Linh Lang', area: 'Ba Đình, Hà Nội', lat: 21.0357, lng: 105.8095 },
  { keys: ['metropolis', '29 lieu giai', 'lieu giai'], name: 'Vinhomes Metropolis Liễu Giai', area: '29 Liễu Giai, Ba Đình, Hà Nội', lat: 21.0315, lng: 105.8138 },
  { keys: ['kim ma', 'daeha', 'nui truc', 'lancaster', 'キムマー'], name: 'Tòa nhà Kim Mã · Daeha', area: 'Kim Mã, Ba Đình, Hà Nội', lat: 21.0313, lng: 105.8194 },
  { keys: ['thang long iii', 'thang long 3'], name: 'KCN Thăng Long III (Vĩnh Phúc)', area: 'Bình Xuyên, Vĩnh Phúc', lat: 21.2985, lng: 105.6512 },
  { keys: ['thang long ii', 'thang long 2', 'yen my', 'pho noi'], name: 'KCN Thăng Long II (Hưng Yên)', area: 'Yên Mỹ, Hưng Yên', lat: 20.9235, lng: 106.0512 },
  { keys: ['vincom ba trieu', 'ba trieu', 'hai ba trung'], name: 'Vincom Center Bà Triệu', area: '191 Bà Triệu, Hai Bà Trưng, Hà Nội', lat: 21.0114, lng: 105.8492 },
  { keys: ['tam trinh', 'minh khai', 'hoang mai', 'linh dam'], name: 'Tam Trinh · Hoàng Mai', area: 'Hoàng Mai, Hà Nội', lat: 20.9852, lng: 105.8618 },
  { keys: ['times city', 'vinh tuy'], name: 'Vinhomes Times City', area: '458 Minh Khai, Hai Bà Trưng, Hà Nội', lat: 20.9958, lng: 105.8675 },
  { keys: ['hoan kiem', 'pho co', 'nha hat lon', 'trang tien', 'capital place'], name: 'Trung tâm Hoàn Kiếm', area: 'Hoàn Kiếm, Hà Nội', lat: 21.0285, lng: 105.8542 },
  { keys: ['tay ho', 'xuan dieu', 'quang an', 'ciputra', 'fraser'], name: 'Tây Hồ · Ciputra', area: 'Tây Hồ, Hà Nội', lat: 21.0645, lng: 105.8256 },
  { keys: ['keangnam', 'landmark 72', 'pham hung'], name: 'Keangnam Landmark 72', area: 'Phạm Hùng, Nam Từ Liêm, Hà Nội', lat: 21.0168, lng: 105.7838 },
  { keys: ['my dinh', 'the manor', 'me tri', 'roygent', 'ミーディン'], name: 'Mỹ Đình · The Manor', area: 'Nam Từ Liêm, Hà Nội', lat: 21.0195, lng: 105.7783 },
  { keys: ['tran duy hung', 'grand plaza', 'trung hoa'], name: 'Grand Plaza · Trần Duy Hưng', area: 'Cầu Giấy, Hà Nội', lat: 21.0079, lng: 105.7998 },
  { keys: ['nguyen chi thanh', 'lang ha', 'dong da'], name: 'Nguyễn Chí Thanh · Láng Hạ', area: 'Đống Đa, Hà Nội', lat: 21.0198, lng: 105.8091 },
  { keys: ['royal city', 'nguyen trai', 'thanh xuan'], name: 'Royal City · Nguyễn Trãi', area: 'Thanh Xuân, Hà Nội', lat: 21.0028, lng: 105.8152 },
  { keys: ['truong quoc te nhat ban', 'ha dong', 'to huu', '日本人学校'], name: 'Trường Quốc tế Nhật Bản', area: 'Tố Hữu, Hà Đông, Hà Nội', lat: 20.9845, lng: 105.7695 },
  { keys: ['cau giay', 'duy tan', 'dich vong', 'indochina', 'xuan thuy'], name: 'Duy Tân · Cầu Giấy', area: 'Cầu Giấy, Hà Nội', lat: 21.0308, lng: 105.7828 },
  { keys: ['aeon long bien', 'long bien', 'savico', 'gia lam', 'vinhomes riverside'], name: 'AEON Mall Long Biên', area: 'Long Biên, Hà Nội', lat: 21.0272, lng: 105.8992 },
  { keys: ['quang minh', 'me linh'], name: 'KCN Quang Minh', area: 'Mê Linh, Hà Nội', lat: 21.1842, lng: 105.7584 },
  { keys: ['kcn noi bai', 'soc son'], name: 'KCN Nội Bài', area: 'Sóc Sơn, Hà Nội', lat: 21.2335, lng: 105.8260 },
  { keys: ['hoa lac', 'hi-tech', 'ホアラック'], name: 'KCNC Hòa Lạc', area: 'Thạch Thất, Hà Nội', lat: 21.0067, lng: 105.5339 },
  { keys: ['yen phong', 'samsung bac ninh', 'イエンフォン'], name: 'KCN Yên Phong (Bắc Ninh)', area: 'Yên Phong, Bắc Ninh', lat: 21.1982, lng: 105.9615 },
  { keys: ['vsip bac ninh', 'tien son', 'tu son', 'dai dong'], name: 'KCN VSIP / Tiên Sơn (Bắc Ninh)', area: 'Từ Sơn, Bắc Ninh', lat: 21.0885, lng: 105.9682 },
  { keys: ['que vo', 'bac ninh', 'クエヴォ'], name: 'KCN Quế Võ Bắc Ninh', area: 'Quế Võ, Bắc Ninh', lat: 21.1578, lng: 106.1322 },
  { keys: ['quang chau', 'van trung', 'dinh tram', 'bac giang'], name: 'KCN Quang Châu (Bắc Giang)', area: 'Việt Yên, Bắc Giang', lat: 21.2392, lng: 106.1245 },
  { keys: ['binh xuyen', 'ba thien', 'khai quang', 'vinh yen', 'vinh phuc'], name: 'KCN Bình Xuyên / Khai Quang', area: 'Vĩnh Phúc', lat: 21.2680, lng: 105.6610 },
  { keys: ['yen binh', 'diem thuy', 'song cong', 'thai nguyen'], name: 'KCN Yên Bình (Thái Nguyên)', area: 'Phổ Yên, Thái Nguyên', lat: 21.4395, lng: 105.8825 },
  { keys: ['dai an', 'phuc dien', 'tan truong', 'hai duong'], name: 'KCN Đại An / Phúc Điền (Hải Dương)', area: 'Hải Dương', lat: 20.9462, lng: 106.2835 },
  { keys: ['dong van', 'chau son', 'phu ly', 'ha nam', 'ドンバン'], name: 'KCN Đồng Văn III (Hà Nam)', area: 'Duy Tiên, Hà Nam', lat: 20.6425, lng: 105.9189 },
  { keys: ['vsip hai phong', 'thuy nguyen'], name: 'KCN VSIP Hải Phòng', area: 'Thủy Nguyên, Hải Phòng', lat: 20.9125, lng: 106.6710 },
  { keys: ['trang due', 'an duong'], name: 'KCN Tràng Duệ (Hải Phòng)', area: 'An Dương, Hải Phòng', lat: 20.8672, lng: 106.5825 },
  { keys: ['nomura'], name: 'KCN Nomura Hải Phòng', area: 'An Dương, Hải Phòng', lat: 20.9102, lng: 106.5784 },
  { keys: ['avani', 'hai phong', 'hong bang', 'lach tray', 'ngo quyen', 'ハイフォン'], name: 'AVANI Hải Phòng', area: 'Hồng Bàng, Hải Phòng', lat: 20.8615, lng: 106.6835 },
  { keys: ['dinh vu', 'deep c', 'cat hai'], name: 'KCN Đình Vũ Hải Phòng', area: 'Hải An, Hải Phòng', lat: 20.8354, lng: 106.7621 },
  { keys: ['noi bai', 'san bay', 'airport', 'ノイバイ'], name: 'Nội Bài (Sóc Sơn)', area: 'Sóc Sơn, Hà Nội', lat: 21.2187, lng: 105.8042 }
]

const GEO_PROVINCE_HINTS = [
  'ha noi', 'hai phong', 'bac ninh', 'hung yen', 'vinh phuc',
  'ha nam', 'hai duong', 'bac giang', 'thai nguyen', 'quang ninh',
  'dong anh', 'ha dong', 'soc son', 'me linh'
]

export function parseMultiStopRoute(raw: string): { stops: string[]; purposeNote: string } {
  let source = raw.trim()
  if (!source) {
    return { stops: [], purposeNote: '' }
  }

  let purposeNote = ''
  const openIdx = source.lastIndexOf('(')
  if (openIdx >= 3 && source.endsWith(')')) {
    const insideRaw = source.slice(openIdx + 1, -1).trim()
    const insideNorm = stripViLower(insideRaw)
    const isGeo = GEO_PROVINCE_HINTS.some(h => insideNorm.includes(h))
    if (!isGeo) {
      purposeNote = insideRaw
      source = source.slice(0, openIdx).trim()
    }
  }

  const protectedSource = source.replace(/hi-tech/gi, m => m.replace('-', '__HYPHEN__'))
  const stops = protectedSource
    .split(/\s*(?:→|↔|->|=>|—|–|-|;)\s*/)
    .map(s => s.replace(/__HYPHEN__/g, '-').trim())
    .filter(Boolean)

  return { stops, purposeNote }
}

export function composeMultiStopRoute(stops: string[], purposeNote = ''): string {
  const cleanStops = stops.map(s => s.trim()).filter(Boolean)
  if (cleanStops.length === 0) return ''
  const joined = cleanStops.join(' → ')
  const note = purposeNote.trim()
  return note ? `${joined} (${note})` : joined
}

export function matchPlaceCoordinate(segment: string): { lat: number; lng: number } | null {
  const parsed = parseMultiStopRoute(segment)
  const clean = parsed.stops[0] || segment.trim()
  if (!clean) return null

  const coordMatch = clean.match(/(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{2,3}\.\d{3,})/)
  if (coordMatch) {
    const lat = Number.parseFloat(coordMatch[1] ?? '')
    const lng = Number.parseFloat(coordMatch[2] ?? '')
    if (isVietnamCoord(lat, lng)) {
      return { lat, lng }
    }
  }

  const norm = stripViLower(clean).trim()
  const cached = resolvedCoordCache.get(norm)
  if (cached) return cached

  for (const lm of NORI_VN_PLACE_CATALOG) {
    if (lm.keys.some(k => norm.includes(k) || clean.includes(k))) {
      return { lat: lm.lat, lng: lm.lng }
    }
  }
  return null
}

function encodeStopToken(stop: string): string {
  const pt = matchPlaceCoordinate(stop)
  if (pt) {
    return `${pt.lat.toFixed(5)},${pt.lng.toFixed(5)}`
  }
  const norm = stripViLower(stop)
  const withCountry = norm.includes('viet nam') || norm.includes('vietnam')
    ? stop.trim()
    : `${stop.trim()}, Việt Nam`
  return encodeURIComponent(withCountry)
}

export function buildMultiStopGoogleMapsUrl(stops: string[]): string {
  const clean = stops
    .map(s => parseMultiStopRoute(s).stops[0] || s.trim())
    .filter(Boolean)
  if (clean.length === 0) return ''
  if (clean.length === 1) {
    return `https://www.google.com/maps/search/?api=1&query=${encodeStopToken(clean[0]!)}`
  }
  const origin = encodeStopToken(clean[0]!)
  const dest = encodeStopToken(clean[clean.length - 1]!)
  const mids = clean.length > 2
    ? clean.slice(1, -1).map(encodeStopToken).join('%7C')
    : ''
  const wp = mids ? `&waypoints=${mids}` : ''
  return `https://www.google.com/maps/dir/?api=1&origin=${origin}&destination=${dest}${wp}&travelmode=driving`
}

export async function buildMultiStopGoogleMapsUrlAsync(
  routeText: string,
  signal?: AbortSignal
): Promise<string> {
  const { stops } = parseMultiStopRoute(routeText)
  if (stops.length === 0) return ''
  if (typeof fetch !== 'undefined') {
    await Promise.all(
      stops.map(async seg => {
        if (!matchPlaceCoordinate(seg) && seg.trim().length >= 3) {
          const hits = await searchVietnamPlaceSuggestions(seg, signal, 2)
          const liveHit = hits.find(h => h.isLiveGeocode) || hits[0]
          if (liveHit) {
            cacheResolvedCoordinate(seg, liveHit.lat, liveHit.lng)
          }
        }
      })
    )
  }
  return buildMultiStopGoogleMapsUrl(stops)
}

export function isAutoGeneratedMapsUrl(url: string): boolean {
  const clean = url.trim()
  return (
    clean === '' ||
    clean.startsWith('https://www.google.com/maps/dir/?api=1&') ||
    clean.startsWith('https://www.google.com/maps/search/?api=1&')
  )
}

export function localPlaceSuggestions(query: string, limit = 6): PlaceSuggestionItem[] {
  const clean = query.trim()
  const norm = stripViLower(clean)
  const scored: Array<{ item: PlaceSuggestionItem; score: number }> = []

  for (const lm of NORI_VN_PLACE_CATALOG) {
    const normName = stripViLower(lm.name)
    const normArea = stripViLower(lm.area)
    let matched = clean.length === 0
    let score = 10
    if (!matched) {
      if (normName.startsWith(norm)) {
        matched = true
        score = 100
      } else if (normName.includes(norm) || normArea.includes(norm)) {
        matched = true
        score = 65
      } else if (lm.keys.some(k => k.includes(norm) || norm.includes(k))) {
        matched = true
        score = 45
      }
    }
    if (matched) {
      scored.push({
        item: {
          name: lm.name,
          subtitle: lm.area,
          lat: lm.lat,
          lng: lm.lng
        },
        score
      })
    }
  }

  scored.sort((a, b) => b.score - a.score)
  return scored.slice(0, limit).map(s => s.item)
}

interface NominatimItem {
  lat?: string
  lon?: string
  display_name?: string
}

export async function searchVietnamPlaceSuggestions(
  query: string,
  signal?: AbortSignal,
  limit = 7
): Promise<PlaceSuggestionItem[]> {
  const local = localPlaceSuggestions(query, limit)
  const clean = query.trim()
  if (clean.length < 3 || typeof fetch === 'undefined') {
    return local
  }

  const live: PlaceSuggestionItem[] = []
  if (mapEngineClientState.use_vietmap_places) {
    const gwPlaces = await gatewaySearchPlaces(clean, limit, signal)
    for (const gp of gwPlaces) {
      if (!isVietnamCoord(gp.lat, gp.lng)) continue
      cacheResolvedCoordinate(gp.name, gp.lat, gp.lng)
      live.push({
        name: gp.name,
        subtitle: gp.subtitle,
        lat: gp.lat,
        lng: gp.lng,
        isLiveGeocode: true
      })
    }
  }

  if (!live.length) {
    try {
      const qParam = encodeURIComponent(`${clean}, Việt Nam`)
      const resp = await fetch(
        `https://nominatim.openstreetmap.org/search?format=jsonv2&countrycodes=vn&addressdetails=1&limit=5&accept-language=vi&q=${qParam}`,
        {
          headers: { Accept: 'application/json' },
          signal
        }
      )
      if (resp.ok) {
        const rows = (await resp.json()) as unknown
        if (Array.isArray(rows)) {
          for (const r of rows) {
            const item = r as NominatimItem
            const lat = Number.parseFloat(item.lat ?? '')
            const lng = Number.parseFloat(item.lon ?? '')
            const display = (item.display_name ?? '').trim()
            if (!display || !isVietnamCoord(lat, lng)) continue
            const parts = display
              .split(',')
              .map(s => s.trim())
              .filter(s => s.length > 0 && s.toLowerCase() !== 'việt nam')
            const name = parts.slice(0, 2).join(', ') || clean
            const subtitle = parts.slice(2, 5).join(', ') || display
            cacheResolvedCoordinate(name, lat, lng)
            live.push({
              name,
              subtitle,
              lat,
              lng,
              isLiveGeocode: true
            })
          }
        }
      }
    } catch {
      // Graceful fallback to local catalog if offline or aborted
    }
  }

  const merged = [...local]
  for (const cand of live) {
    const dup = merged.some(
      m =>
        stripViLower(m.name) === stripViLower(cand.name) ||
        (Math.abs(m.lat - cand.lat) < 0.0015 && Math.abs(m.lng - cand.lng) < 0.0015)
    )
    if (!dup) merged.push(cand)
  }
  return merged.slice(0, limit)
}

export function sanitizeStopLabelForRoute(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) return ''
  const protectedHiTech = trimmed.replace(/hi-tech/gi, m => m.replace('-', '__HYPHEN__'))
  const cleaned = protectedHiTech
    .replace(/\s*(?:→|↔|->|=>)\s*/g, ', ')
    .replace(/\s+[—–-]\s+/g, ', ')
    .replace(/-/g, '·')
    .replace(/;/g, ',')
    .replace(/__HYPHEN__/g, '-')
    .replace(/\s{2,}/g, ' ')
    .trim()
  return cleaned.length > 78 ? `${cleaned.slice(0, 75).trim()}...` : cleaned
}

export function buildSinglePointGoogleMapsUrl(
  label: string,
  lat?: number | null,
  lng?: number | null
): string {
  if (typeof lat === 'number' && typeof lng === 'number' && isVietnamCoord(lat, lng)) {
    return `https://www.google.com/maps/search/?api=1&query=${lat.toFixed(5)},${lng.toFixed(5)}`
  }
  const q = label.trim() || 'Hanoi, Vietnam'
  return `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(q)}`
}

function parseSingleCoordToken(token: string): { lat: number; lng: number } | null {
  let decoded = token.trim()
  if (decoded.includes('%')) {
    try {
      decoded = decodeURIComponent(decoded)
    } catch {
      // Keep original token if malformed percent sequence
    }
  }
  const m = decoded.match(/(-?\d{1,2}\.\d{3,})\s*,\s*(-?\d{2,3}\.\d{3,})/)
  if (!m) return null
  const lat = Number.parseFloat(m[1] ?? '')
  const lng = Number.parseFloat(m[2] ?? '')
  return isVietnamCoord(lat, lng) ? { lat, lng } : null
}

export function extractCoordsFromMapsInput(raw: string): Array<{ lat: number; lng: number }> {
  const clean = raw.trim()
  if (!clean) return []

  const direct = parseSingleCoordToken(clean)
  if (direct && !clean.startsWith('http')) {
    return [direct]
  }

  const results: Array<{ lat: number; lng: number }> = []
  try {
    const uri = new URL(clean)
    const origin = uri.searchParams.get('origin')
    const dest = uri.searchParams.get('destination')
    const waypoints = uri.searchParams.get('waypoints')
    if (origin || dest) {
      const oPt = origin ? parseSingleCoordToken(origin) : null
      if (oPt) results.push(oPt)
      if (waypoints) {
        for (const wp of waypoints.split('|')) {
          const wPt = parseSingleCoordToken(wp)
          if (wPt) results.push(wPt)
        }
      }
      const dPt = dest ? parseSingleCoordToken(dest) : null
      if (dPt) results.push(dPt)
      if (results.length > 0) return results
    }

    const q = uri.searchParams.get('query') || uri.searchParams.get('q') || uri.searchParams.get('ll')
    if (q) {
      const qPt = parseSingleCoordToken(q)
      if (qPt) return [qPt]
    }
  } catch {
    // Fall through to regex extraction
  }

  const bangRegex = /!3d(-?\d{1,2}\.\d{3,})!4d(-?\d{2,3}\.\d{3,})/g
  for (const bm of clean.matchAll(bangRegex)) {
    const lat = Number.parseFloat(bm[1] ?? '')
    const lng = Number.parseFloat(bm[2] ?? '')
    if (isVietnamCoord(lat, lng)) {
      results.push({ lat, lng })
    }
  }
  if (results.length > 0) return results

  const atMatch = clean.match(/@(-?\d{1,2}\.\d{3,}),(-?\d{2,3}\.\d{3,})/)
  if (atMatch) {
    const lat = Number.parseFloat(atMatch[1] ?? '')
    const lng = Number.parseFloat(atMatch[2] ?? '')
    if (isVietnamCoord(lat, lng)) {
      return [{ lat, lng }]
    }
  }

  return direct ? [direct] : []
}

export function findNearestCatalogPlace(
  lat: number,
  lng: number,
  maxDistDegrees = 0.0022
): PlaceSuggestionItem | null {
  let best: PlaceSuggestionItem | null = null
  let bestDist = maxDistDegrees
  for (const lm of NORI_VN_PLACE_CATALOG) {
    const d = Math.hypot(lm.lat - lat, lm.lng - lng)
    if (d <= bestDist) {
      bestDist = d
      best = {
        name: lm.name,
        subtitle: lm.area,
        lat: lm.lat,
        lng: lm.lng
      }
    }
  }
  return best
}

interface NominatimReverseDto {
  name?: string
  display_name?: string
  address?: Record<string, string | undefined>
}

export async function reverseGeocodeVietnam(
  lat: number,
  lng: number,
  lang = 'vi',
  signal?: AbortSignal
): Promise<ReverseGeocodeResult> {
  const nearest = findNearestCatalogPlace(lat, lng, 0.0014)
  if (mapEngineClientState.use_vietmap_places) {
    const gwRev = await gatewayReversePlace(lat, lng, lang, signal)
    if (gwRev?.label) {
      const cleanGw = sanitizeStopLabelForRoute(gwRev.label)
      if (cleanGw) {
        cacheResolvedCoordinate(cleanGw, lat, lng)
        return {
          label: cleanGw,
          fullAddress: gwRev.full_address || cleanGw,
          lat,
          lng
        }
      }
    }
  }
  if (typeof fetch !== 'undefined') {
    try {
      const acceptLang = lang === 'ja' ? 'ja,vi,en' : lang === 'en' ? 'en,vi' : 'vi,en'
      const resp = await fetch(
        `https://nominatim.openstreetmap.org/reverse?format=jsonv2&accept-language=${encodeURIComponent(acceptLang)}&lat=${lat.toFixed(6)}&lon=${lng.toFixed(6)}`,
        {
          headers: { Accept: 'application/json' },
          signal
        }
      )
      if (resp.ok) {
        const data = (await resp.json()) as NominatimReverseDto
        const addr = data.address ?? {}
        const poi =
          data.name?.trim() ||
          addr.building ||
          addr.industrial ||
          addr.office ||
          addr.amenity ||
          addr.tourism ||
          addr.shop ||
          ''
        const houseRoad = [addr.house_number, addr.road].filter(Boolean).join(' ').trim()
        const district =
          addr.city_district ||
          addr.district ||
          addr.county ||
          addr.town ||
          addr.suburb ||
          addr.quarter ||
          ''
        const city = addr.city || addr.state || ''

        const primaryParts = [poi || houseRoad, poi && houseRoad && poi !== houseRoad ? houseRoad : '', district, city]
          .map(s => (s || '').trim())
          .filter(Boolean)

        let shortLabel = primaryParts.slice(0, 3).join(', ')
        if (!shortLabel && data.display_name) {
          shortLabel = data.display_name
            .split(',')
            .map(s => s.trim())
            .filter(s => s.length > 0 && !/^\d{5,6}$/.test(s) && !/^việt nam|vietnam$/i.test(s))
            .slice(0, 3)
            .join(', ')
        }
        const cleanLabel = sanitizeStopLabelForRoute(shortLabel)
        if (cleanLabel) {
          cacheResolvedCoordinate(cleanLabel, lat, lng)
          return {
            label: cleanLabel,
            fullAddress: data.display_name?.trim() || cleanLabel,
            lat,
            lng
          }
        }
      }
    } catch {
      // Fallback to nearest landmark or coordinate string below
    }
  }

  if (nearest) {
    const cleanNearest = sanitizeStopLabelForRoute(nearest.name)
    cacheResolvedCoordinate(cleanNearest, lat, lng)
    return {
      label: cleanNearest,
      fullAddress: `${nearest.name} (${nearest.subtitle})`,
      lat,
      lng
    }
  }

  const coordLabel = `${lat.toFixed(5)}, ${lng.toFixed(5)}`
  return {
    label: coordLabel,
    fullAddress: coordLabel,
    lat,
    lng
  }
}

export function applyPickedStopToRoute(
  currentRoute: string,
  target: MapPickerSlotTarget,
  rawStopLabel: string,
  coord?: { lat: number; lng: number } | null
): string {
  const cleanStop = sanitizeStopLabelForRoute(rawStopLabel)
  if (!cleanStop) return currentRoute

  if (coord && isVietnamCoord(coord.lat, coord.lng)) {
    cacheResolvedCoordinate(cleanStop, coord.lat, coord.lng)
  }

  const { stops, purposeNote } = parseMultiStopRoute(currentRoute)
  const next = [...stops]

  if (target.kind === 'pickup') {
    if (next.length === 0) {
      next.push(cleanStop)
    } else {
      next[0] = cleanStop
    }
  } else if (target.kind === 'dropoff') {
    if (next.length <= 1) {
      next.push(cleanStop)
    } else {
      next[next.length - 1] = cleanStop
    }
  } else if (target.kind === 'index') {
    if (target.index >= 0 && target.index < next.length) {
      next[target.index] = cleanStop
    } else {
      next.push(cleanStop)
    }
  } else {
    next.push(cleanStop)
  }

  return composeMultiStopRoute(next, purposeNote)
}

export function removeStopFromRoute(currentRoute: string, index: number): string {
  const { stops, purposeNote } = parseMultiStopRoute(currentRoute)
  if (index < 0 || index >= stops.length) return currentRoute
  const next = stops.filter((_, idx) => idx !== index)
  return composeMultiStopRoute(next, purposeNote)
}

/* ---------------- Multi-Stop Car Driving Road Routing (OSRM + FOSSGIS + Valhalla Auto) ---------------- */
const carRouteCache = new Map<string, CarDrivingRouteResult>()

interface OsrmMultiRouteDto {
  code?: string
  routes?: Array<{
    distance?: number
    duration?: number
    geometry?: {
      coordinates?: Array<[number, number]>
    }
  }>
}

interface ValhallaMultiRouteDto {
  trip?: {
    summary?: {
      length?: number
      time?: number
    }
    legs?: Array<{
      shape?: string
    }>
  }
}

function decodeValhallaPolyline6(encoded: string): Array<{ lat: number; lng: number }> {
  const pts: Array<{ lat: number; lng: number }> = []
  let index = 0
  let lat = 0
  let lng = 0
  const len = encoded.length

  while (index < len) {
    let b = 0
    let shift = 0
    let result = 0
    do {
      b = encoded.charCodeAt(index++) - 63
      result |= (b & 0x1f) << shift
      shift += 5
    } while (b >= 0x20 && index < len)
    const dlat = (result & 1) !== 0 ? ~(result >> 1) : result >> 1
    lat += dlat

    shift = 0
    result = 0
    do {
      b = encoded.charCodeAt(index++) - 63
      result |= (b & 0x1f) << shift
      shift += 5
    } while (b >= 0x20 && index < len)
    const dlng = (result & 1) !== 0 ? ~(result >> 1) : result >> 1
    lng += dlng

    pts.push({ lat: lat / 1e6, lng: lng / 1e6 })
  }
  return pts
}

function haversineTotalKm(waypoints: Array<{ lat: number; lng: number }>): number {
  let sum = 0
  for (let i = 0; i < waypoints.length - 1; i++) {
    const a = waypoints[i]!
    const b = waypoints[i + 1]!
    const toRad = (d: number) => (d * Math.PI) / 180
    const dLat = toRad(b.lat - a.lat)
    const dLng = toRad(b.lng - a.lng)
    const s =
      Math.sin(dLat / 2) * Math.sin(dLat / 2) +
      Math.cos(toRad(a.lat)) * Math.cos(toRad(b.lat)) * Math.sin(dLng / 2) * Math.sin(dLng / 2)
    sum += 6371 * 2 * Math.atan2(Math.sqrt(s), Math.sqrt(1 - s))
  }
  return sum
}

export async function fetchMultiStopCarRoadRoute(
  waypoints: Array<{ lat: number; lng: number }>,
  signal?: AbortSignal
): Promise<CarDrivingRouteResult> {
  const valid = waypoints.filter(p => isVietnamCoord(p.lat, p.lng))
  if (valid.length < 2) {
    return {
      points: valid,
      distanceKm: 0,
      durationMin: 0,
      isRealRoad: false
    }
  }

  const modeTag = `${mapEngineClientState.engine_mode}:${mapEngineClientState.revision}`
  const cacheKey = `${modeTag}:` + valid.map(p => `${p.lng.toFixed(4)},${p.lat.toFixed(4)}`).join(';')
  const cached = carRouteCache.get(cacheKey)
  if (cached) return cached

  if (isCommercialMapModeActive()) {
    const gwPlan = await gatewayComputeRoute(valid)
    if (gwPlan && gwPlan.primary.polyline.length >= 2) {
      const pts = gwPlan.primary.polyline
        .map(c => ({ lat: Number(c[0]), lng: Number(c[1]) }))
        .filter(p => isVietnamCoord(p.lat, p.lng))
      if (pts.length >= 2) {
        const builtGw: CarDrivingRouteResult = {
          points: pts,
          distanceKm: gwPlan.primary.distance_km,
          durationMin: gwPlan.primary.traffic_duration_minutes,
          isRealRoad: true
        }
        carRouteCache.set(cacheKey, builtGw)
        return builtGw
      }
    }
  }

  if (typeof fetch !== 'undefined') {
    const coordPath = valid.map(p => `${p.lng.toFixed(5)},${p.lat.toFixed(5)}`).join(';')
    const osrmBases = [
      'https://router.project-osrm.org/route/v1/driving',
      'https://routing.openstreetmap.de/routed-car/route/v1/driving'
    ]

    for (const base of osrmBases) {
      if (signal?.aborted) break
      try {
        const resp = await fetch(`${base}/${coordPath}?overview=full&geometries=geojson`, {
          headers: { Accept: 'application/json' },
          signal
        })
        if (resp.ok) {
          const data = (await resp.json()) as OsrmMultiRouteDto
          const r0 = data.code === 'Ok' ? data.routes?.[0] : undefined
          const coords = r0?.geometry?.coordinates
          if (coords && coords.length >= 2) {
            const pts = coords
              .map(c => ({ lat: Number(c[1]), lng: Number(c[0]) }))
              .filter(p => isVietnamCoord(p.lat, p.lng))
            if (pts.length >= 2) {
              const built: CarDrivingRouteResult = {
                points: pts,
                distanceKm: Math.max(0.2, Number(((r0?.distance ?? 0) / 1000).toFixed(1))),
                durationMin: Math.max(1, Math.round((r0?.duration ?? 60) / 60)),
                isRealRoad: true
              }
              carRouteCache.set(cacheKey, built)
              return built
            }
          }
        }
      } catch {
        if (signal?.aborted) break
      }
    }

    // 3rd fallback: Valhalla OpenStreetMap car (`costing: 'auto'`) multi-leg route
    if (!signal?.aborted) {
      try {
        const resp = await fetch('https://valhalla1.openstreetmap.de/route', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
          body: JSON.stringify({
            locations: valid.map(p => ({ lat: p.lat, lon: p.lng })),
            costing: 'auto',
            directions_options: { units: 'kilometers' }
          }),
          signal
        })
        if (resp.ok) {
          const vData = (await resp.json()) as ValhallaMultiRouteDto
          const legs = vData.trip?.legs ?? []
          const mergedPts: Array<{ lat: number; lng: number }> = []
          for (const leg of legs) {
            if (!leg.shape) continue
            const decoded = decodeValhallaPolyline6(leg.shape)
            for (const pt of decoded) {
              if (
                mergedPts.length === 0 ||
                Math.hypot(
                  mergedPts[mergedPts.length - 1]!.lat - pt.lat,
                  mergedPts[mergedPts.length - 1]!.lng - pt.lng
                ) > 0.00003
              ) {
                mergedPts.push(pt)
              }
            }
          }
          if (mergedPts.length >= 2) {
            const built: CarDrivingRouteResult = {
              points: mergedPts,
              distanceKm: Math.max(0.2, Number((vData.trip?.summary?.length ?? 1).toFixed(1))),
              durationMin: Math.max(1, Math.round((vData.trip?.summary?.time ?? 120) / 60)),
              isRealRoad: true
            }
            carRouteCache.set(cacheKey, built)
            return built
          }
        }
      } catch {
        // Fallback below
      }
    }
  }

  const approxKm = Number((haversineTotalKm(valid) * 1.28).toFixed(1))
  return {
    points: valid,
    distanceKm: Math.max(0.3, approxKm),
    durationMin: Math.max(2, Math.round((approxKm / 34) * 60)),
    isRealRoad: false
  }
}
