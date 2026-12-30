import {
  gatewayComputeRoute,
  isCommercialMapModeActive,
  mapEngineClientState
} from '~/composables/useMapEngineClient'
import {
  buildFallbackSecondaryCorridor,
  decodePolyline6,
  haversineKm,
  interpolateAlongRoadPolyline,
  pointToPolylineMinKm,
  routeCacheKey,
  type RealRoadRouteResult
} from './roadHazardsCatalog'

export * from './roadHazardsCatalog'

const ROUTE_SESSION_PREFIX = 'nori_road_geom_v5_'

const memoryRouteCache = new Map<string, RealRoadRouteResult>()
const inflightRoutePromises = new Map<string, Promise<RealRoadRouteResult>>()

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
