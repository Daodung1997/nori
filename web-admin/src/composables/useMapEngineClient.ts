import { reactive } from 'vue'
import { apiRequest, resolveApiBase } from '~/lib/noriApi'

export type ActiveMapEngineMode =
  | 'LEGACY_OSM_OSRM'
  | 'PURE_VIETMAP'
  | 'HYBRID_VIETMAP_GOOGLE_PEAK'

export interface MapEngineClientConfig {
  engine_mode: ActiveMapEngineMode
  gps_source_mode: string
  is_peak_hour_now_vn: boolean
  peak_hours_csv: string
  use_vietmap_tiles: boolean
  use_vietmap_places: boolean
  demo_peak_traffic_simulation: boolean
  traffic_aware_active: boolean
  mode_badge_vi: string
  mode_badge_ja: string
  mode_badge_en: string
  attribution: string
  loaded: boolean
  revision: number
}

export interface GatewayPlaceItem {
  name: string
  subtitle: string
  lat: number
  lng: number
  provider: string
}

export interface GatewayReversePlace {
  label: string
  full_address: string
  lat: number
  lng: number
  provider: string
}

export interface GatewayRouteOption {
  polyline: Array<[number, number]>
  distance_km: number
  static_duration_minutes: number
  traffic_duration_minutes: number
  congestion_delay_minutes: number
  traffic_level: string
  via_summary: string
}

export interface GatewayUnifiedRoutePlan {
  engine_mode: ActiveMapEngineMode
  provider_used: string
  fallback_used: boolean
  is_peak_active: boolean
  is_simulated_traffic: boolean
  applied_routing_profile: string
  allow_toll_highway: boolean
  estimated_call_cost_vnd: number
  attribution: string
  primary: GatewayRouteOption
  alternative?: GatewayRouteOption | null
}

export const mapEngineClientState = reactive<MapEngineClientConfig>({
  engine_mode: 'LEGACY_OSM_OSRM',
  gps_source_mode: 'APP_DEVICE_GPS',
  is_peak_hour_now_vn: false,
  peak_hours_csv: '06:30-09:00,16:30-19:30',
  use_vietmap_tiles: false,
  use_vietmap_places: false,
  demo_peak_traffic_simulation: false,
  traffic_aware_active: false,
  mode_badge_vi: '🟢 Option 1: OSM + OSRM',
  mode_badge_ja: '🟢 Option 1: OSM + OSRM',
  mode_badge_en: '🟢 Option 1: OSM + OSRM',
  attribution: '© OpenStreetMap · Valhalla · OSRM',
  loaded: false,
  revision: 0
})

let inflightConfigLoad: Promise<void> | null = null

export function applyMapEngineClientConfig(patch: Partial<MapEngineClientConfig>): void {
  const prevSig = `${mapEngineClientState.engine_mode}|${mapEngineClientState.use_vietmap_tiles}|${mapEngineClientState.traffic_aware_active}|${mapEngineClientState.demo_peak_traffic_simulation}`
  if (patch.engine_mode) mapEngineClientState.engine_mode = patch.engine_mode
  if (patch.gps_source_mode) mapEngineClientState.gps_source_mode = patch.gps_source_mode
  if (typeof patch.is_peak_hour_now_vn === 'boolean') {
    mapEngineClientState.is_peak_hour_now_vn = patch.is_peak_hour_now_vn
  }
  if (patch.peak_hours_csv) mapEngineClientState.peak_hours_csv = patch.peak_hours_csv
  if (typeof patch.use_vietmap_tiles === 'boolean') {
    mapEngineClientState.use_vietmap_tiles = patch.use_vietmap_tiles
  }
  if (typeof patch.use_vietmap_places === 'boolean') {
    mapEngineClientState.use_vietmap_places = patch.use_vietmap_places
  }
  if (typeof patch.demo_peak_traffic_simulation === 'boolean') {
    mapEngineClientState.demo_peak_traffic_simulation = patch.demo_peak_traffic_simulation
  }
  if (typeof patch.traffic_aware_active === 'boolean') {
    mapEngineClientState.traffic_aware_active = patch.traffic_aware_active
  }
  if (patch.mode_badge_vi) mapEngineClientState.mode_badge_vi = patch.mode_badge_vi
  if (patch.mode_badge_ja) mapEngineClientState.mode_badge_ja = patch.mode_badge_ja
  if (patch.mode_badge_en) mapEngineClientState.mode_badge_en = patch.mode_badge_en
  if (patch.attribution) mapEngineClientState.attribution = patch.attribution
  mapEngineClientState.loaded = true
  const nextSig = `${mapEngineClientState.engine_mode}|${mapEngineClientState.use_vietmap_tiles}|${mapEngineClientState.traffic_aware_active}|${mapEngineClientState.demo_peak_traffic_simulation}`
  if (prevSig !== nextSig) {
    mapEngineClientState.revision += 1
  }
}

export async function ensureMapEngineClientConfigLoaded(force = false): Promise<void> {
  if (mapEngineClientState.loaded && !force) return
  if (inflightConfigLoad && !force) return inflightConfigLoad

  const p = (async () => {
    try {
      const { status, envelope } = await apiRequest<Omit<MapEngineClientConfig, 'loaded' | 'revision'>>(
        '/map-engine/client-config',
        { silent: true }
      )
      if (status === 200 && envelope.ok && envelope.data) {
        applyMapEngineClientConfig(envelope.data)
      }
    } catch {
      // Keep safe Option 1 defaults in offline / unit-test mode
    } finally {
      inflightConfigLoad = null
    }
  })()
  inflightConfigLoad = p
  return p
}

export function isCommercialMapModeActive(): boolean {
  return (
    mapEngineClientState.engine_mode === 'PURE_VIETMAP'
    || mapEngineClientState.engine_mode === 'HYBRID_VIETMAP_GOOGLE_PEAK'
  )
}

export function buildGatewayTileUrl(z: number, wx: number, y: number): string {
  return `${resolveApiBase()}/map-engine/tiles/${z}/${wx}/${y}.png`
}

export async function gatewaySearchPlaces(
  query: string,
  limit = 7,
  signal?: AbortSignal
): Promise<GatewayPlaceItem[]> {
  try {
    const qs = `?q=${encodeURIComponent(query)}&limit=${limit}`
    const { status, envelope } = await apiRequest<{ items?: GatewayPlaceItem[] }>(
      `/map-engine/places/search${qs}`,
      { silent: true, signal }
    )
    if (status === 200 && envelope.ok && Array.isArray(envelope.data?.items)) {
      return envelope.data.items
    }
  } catch {
    // fallback handled by caller
  }
  return []
}

export async function gatewayReversePlace(
  lat: number,
  lng: number,
  lang = 'vi',
  signal?: AbortSignal
): Promise<GatewayReversePlace | null> {
  try {
    const qs = `?lat=${lat.toFixed(6)}&lng=${lng.toFixed(6)}&lang=${encodeURIComponent(lang)}`
    const { status, envelope } = await apiRequest<GatewayReversePlace>(
      `/map-engine/places/reverse${qs}`,
      { silent: true, signal }
    )
    if (status === 200 && envelope.ok && envelope.data?.label) {
      return envelope.data
    }
  } catch {
    // fallback handled by caller
  }
  return null
}

export async function gatewayComputeRoute(
  stops: Array<{ lat: number, lng: number }>,
  vehicleId?: string
): Promise<GatewayUnifiedRoutePlan | null> {
  if (stops.length < 2) return null
  try {
    const { status, envelope } = await apiRequest<GatewayUnifiedRoutePlan>('/map-engine/route', {
      method: 'POST',
      silent: true,
      body: {
        stops,
        vehicle_id: vehicleId || undefined
      }
    })
    if (status === 200 && envelope.ok && envelope.data?.primary?.polyline?.length) {
      return envelope.data
    }
  } catch {
    // fallback handled by caller
  }
  return null
}
