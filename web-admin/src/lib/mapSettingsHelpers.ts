export type MapEngineMode = 'LEGACY_OSM_OSRM' | 'PURE_VIETMAP' | 'HYBRID_VIETMAP_GOOGLE_PEAK'

export interface MapEngineSettingsDto {
  engine_mode: MapEngineMode
  gps_source_mode: 'APP_DEVICE_GPS' | 'OBD_BLACKBOX_HYBRID'
  obd_provider: string
  peak_hours_csv: string
  route_cache_ttl_minutes: number
  morning_scan_window_minutes: number
  morning_scan_min_move_meters: number
  auto_fallback_osm: boolean
  demo_peak_traffic_simulation?: boolean
  has_vietmap_key: boolean
  has_google_maps_key: boolean
  vietmap_api_key_masked: string
  google_maps_api_key_masked: string
  active_fleet_vehicle_count: number
  obd_linked_vehicle_count?: number
  is_peak_hour_now_vn: boolean
}

export interface RouteProbeDto {
  active_engine_mode: string
  resolved_provider: string
  fallback_used: boolean
  is_peak_trigger: boolean
  distance_km: number
  static_duration_minutes: number
  traffic_duration_minutes: number
  congestion_delay_minutes: number
  traffic_level: string
  estimated_call_cost_vnd: number
  diagnostic_note: string
}

export interface MapSettingsFormState {
  engine_mode: MapEngineMode
  gps_source_mode: 'APP_DEVICE_GPS' | 'OBD_BLACKBOX_HYBRID'
  obd_provider: string
  peak_hours_csv: string
  route_cache_ttl_minutes: number
  morning_scan_window_minutes: number
  morning_scan_min_move_meters: number
  auto_fallback_osm: boolean
  demo_peak_traffic_simulation: boolean
  vietmap_api_key: string
  google_maps_api_key: string
}

export const FLEET_COST_TIERS = [
  { cars: 30 },
  { cars: 100 },
  { cars: 300 },
  { cars: 500 }
]

function vietmapUnitVnd(totalTrans: number): number {
  if (totalTrans <= 150000) return 42.5
  if (totalTrans <= 500000) return 35
  return 30
}

/**
 * Standard Google Maps Traffic-Aware Routing ($5.00/1k for 0-100k, $4.00/1k for 100k-500k,
 * first 10,000 calls/month free, +12.5% FX & Foreign Contractor Tax allowance in Vietnam).
 */
export function googleStandardTrafficCostVnd(requests: number): number {
  const billable = Math.max(0, requests - 10000)
  const tier1 = Math.min(billable, 90000)
  const tier2 = Math.max(0, billable - 90000)
  const usd = (tier1 / 1000) * 5.0 + (tier2 / 1000) * 4.0
  return Math.round(usd * 25500 * 1.125)
}

export function calcPureVietmapCostVnd(cars: number): number {
  const trans = cars * 1500
  return Math.round(trans * vietmapUnitVnd(trans))
}

export function calcVietmapGooglePeakCostVnd(cars: number): number {
  // ~38% routes fall inside rush-hour windows (routed via Google Standard Traffic),
  // ~62% off-peak routes + 100% map tiles & VN address autocomplete handled by Vietmap.
  const vmTrans = Math.round(cars * (770 + 720 * 0.62))
  const ggPeakReqs = Math.round(cars * 720 * 0.38)
  return Math.round(vmTrans * vietmapUnitVnd(vmTrans)) + googleStandardTrafficCostVnd(ggPeakReqs)
}

export function calcPureGoogleCostVnd(cars: number): number {
  const routesVnd = googleStandardTrafficCostVnd(cars * 720)
  const placesAndWebMapsUsd = Math.max(0, (cars * 250 - 10000) / 1000) * 4.5 + Math.max(0, (cars * 650 - 10000) / 1000) * 7.0
  return routesVnd + Math.round(placesAndWebMapsUsd * 25500 * 1.125)
}

export function formatMapCostVnd(amount: number): string {
  return `${amount.toLocaleString('vi-VN')} đ`
}

export function resolveActiveMapModeTitle(
  mode: MapEngineMode,
  bi: (vi: string, ja: string, en: string) => string
): string {
  if (mode === 'PURE_VIETMAP') {
    return bi('🗺️ Option 2 · 100% Vietmap', '🗺️ Option 2 · 100% Vietmap', '🗺️ Option 2 · 100% Vietmap')
  }
  if (mode === 'HYBRID_VIETMAP_GOOGLE_PEAK') {
    return bi('🚦 Option 3 · Vietmap + Google Cao điểm', '🚦 Option 3 · Vietmap + ピーク時Google', '🚦 Option 3 · Vietmap + Peak Google')
  }
  return bi('🟢 Option 1 · OSM + OSRM (0đ)', '🟢 Option 1 · OSM + OSRM（無料）', '🟢 Option 1 · OSM + OSRM (Free)')
}

export function buildMapSettingsSavePayload(form: MapSettingsFormState): Record<string, unknown> {
  const payload: Record<string, unknown> = {
    engine_mode: form.engine_mode,
    gps_source_mode: form.gps_source_mode,
    obd_provider: form.obd_provider,
    peak_hours_csv: form.peak_hours_csv,
    route_cache_ttl_minutes: form.route_cache_ttl_minutes,
    morning_scan_window_minutes: form.morning_scan_window_minutes,
    morning_scan_min_move_meters: form.morning_scan_min_move_meters,
    auto_fallback_osm: form.auto_fallback_osm,
    demo_peak_traffic_simulation: form.demo_peak_traffic_simulation
  }
  if (form.vietmap_api_key.trim()) payload.vietmap_api_key = form.vietmap_api_key.trim()
  if (form.google_maps_api_key.trim()) payload.google_maps_api_key = form.google_maps_api_key.trim()
  return payload
}
