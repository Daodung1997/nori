import { describe, expect, it, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import MapSettingsPage from '../src/pages/map-settings.vue'
import VehicleFormPage from '../src/pages/vehicles/form.vue'
import {
  applyMapEngineClientConfig,
  buildGatewayTileUrl,
  mapEngineClientState
} from '../src/composables/useMapEngineClient'
import { computeSelectedRoadSvg, tileUrlForStyle } from '../src/composables/fleetMapHelpers'
import type { FleetVehicleMapItem, SnappedVehiclePose } from '../src/types/fleetMap'

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/vehicles/form', query: {}, fullPath: '/vehicles/form' }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() })
}))

describe('MapSettingsPage (/map-settings) 3-Option Architecture & Cost Simulator', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
  })

  it('renders all 3 options (OSM+OSRM, 100% Vietmap, Vietmap+Google Peak), switches modes, runs route probe, and renders 30-500 cost tiers', async () => {
    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()
      if (url.includes('/map-engine/settings') && method === 'GET') {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              engine_mode: 'LEGACY_OSM_OSRM',
              gps_source_mode: 'APP_DEVICE_GPS',
              obd_provider: 'NONE',
              peak_hours_csv: '06:30-09:00,16:30-19:30',
              route_cache_ttl_minutes: 5,
              morning_scan_window_minutes: 90,
              morning_scan_min_move_meters: 200,
              auto_fallback_osm: true,
              has_vietmap_key: false,
              has_google_maps_key: false,
              vietmap_api_key_masked: '',
              google_maps_api_key_masked: '',
              active_fleet_vehicle_count: 30,
              obd_linked_vehicle_count: 2,
              is_peak_hour_now_vn: true
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      if (url.includes('/map-engine/settings') && method === 'PUT') {
        const body = JSON.parse(String(init?.body || '{}'))
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              engine_mode: body.engine_mode || 'PURE_VIETMAP',
              gps_source_mode: body.gps_source_mode || 'APP_DEVICE_GPS',
              obd_provider: 'NONE',
              peak_hours_csv: '06:30-09:00,16:30-19:30',
              route_cache_ttl_minutes: 5,
              morning_scan_window_minutes: 90,
              morning_scan_min_move_meters: 200,
              auto_fallback_osm: true,
              has_vietmap_key: true,
              has_google_maps_key: false,
              vietmap_api_key_masked: 'vm_t••••••••9999',
              google_maps_api_key_masked: '',
              active_fleet_vehicle_count: 30,
              obd_linked_vehicle_count: 2,
              is_peak_hour_now_vn: true
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      if (url.includes('/map-engine/test-route') && method === 'POST') {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              active_engine_mode: 'HYBRID_VIETMAP_GOOGLE_PEAK',
              resolved_provider: 'SAFE_FALLBACK_OSRM',
              fallback_used: true,
              is_peak_trigger: true,
              distance_km: 18.4,
              static_duration_minutes: 24,
              traffic_duration_minutes: 24,
              congestion_delay_minutes: 0,
              traffic_level: 'FALLBACK_AWAITING_API_KEYS',
              estimated_call_cost_vnd: 0,
              diagnostic_note: 'Đang chọn HYBRID_VIETMAP_GOOGLE_PEAK nhưng chưa điền API Key -> Fallback an toàn về OSM + OSRM.'
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: {} }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    })
    vi.stubGlobal('fetch', fetchMock)

    const wrapper = mount(MapSettingsPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()

    // Renders all 3 Option cards and contains zero TomTom references
    expect(wrapper.find('[data-testid="opt_map_mode_legacy"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="opt_map_mode_vietmap"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="opt_map_mode_hybrid_peak"]').exists()).toBe(true)
    expect(wrapper.text()).not.toContain('TomTom')
    expect(wrapper.text()).toContain('30')
    expect(wrapper.text()).toContain('500')

    // Switch to Option 2 (100% Vietmap) then Option 3 (Vietmap + Google Peak) and enable Demo Peak Traffic Simulation
    await wrapper.find('[data-testid="opt_map_mode_vietmap"]').trigger('click')
    await wrapper.find('[data-testid="opt_map_mode_hybrid_peak"]').trigger('click')
    const demoSimChk = wrapper.find('[data-testid="chk_demo_peak_sim"]')
    expect(demoSimChk.exists()).toBe(true)
    await demoSimChk.setValue(true)
    await wrapper.find('[data-testid="btn_save_map_settings"]').trigger('click')
    await flushPromises()

    expect(fetchMock).toHaveBeenCalledWith(
      expect.stringContaining('/map-engine/settings'),
      expect.objectContaining({
        method: 'PUT',
        body: expect.stringContaining('"demo_peak_traffic_simulation":true')
      })
    )

    // Run live route probe
    await wrapper.find('[data-testid="btn_test_map_route"]').trigger('click')
    await flushPromises()

    expect(wrapper.find('[data-testid="box_map_probe_result"]').exists()).toBe(true)
    expect(wrapper.text()).toContain('18.4 km')
    expect(wrapper.text()).toContain('SAFE_FALLBACK_OSRM')
  })

  it('VehicleFormPage (/vehicles/form) hides IMEI fields for APP_ONLY, auto-suggests chassis routing profile, and requires IMEI when OBD provider is chosen', async () => {
    const fetchMock = vi.fn(async () =>
      new Response(JSON.stringify({ ok: true, data: { items: [], errors: {} } }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    )
    vi.stubGlobal('fetch', fetchMock)

    const formPage = mount(VehicleFormPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    expect(formPage.find('[data-testid="sel_veh_gps_provider"]').exists()).toBe(true)
    expect(formPage.find('[data-testid="inp_veh_gps_device_id"]').exists()).toBe(false)

    const modelInp = formPage.find('[data-testid="inp_veh_model"]')
    const seatsInp = formPage.find('[data-testid="inp_veh_seats"]')
    await modelInp.setValue('Toyota Camry 2.5Q')
    await seatsInp.setValue('4')
    await seatsInp.trigger('input')
    expect((formPage.find('[data-testid="sel_veh_routing_profile"]').element as HTMLSelectElement).value).toBe(
      'CAR_LOW_SEDAN'
    )

    await seatsInp.setValue('29')
    await seatsInp.trigger('input')
    expect((formPage.find('[data-testid="sel_veh_routing_profile"]').element as HTMLSelectElement).value).toBe(
      'COACH_29_45'
    )

    const gpsProvSel = formPage.find('[data-testid="sel_veh_gps_provider"]')
    await gpsProvSel.setValue('VIETMAP_MOTRAK')
    await gpsProvSel.trigger('change')
    expect(formPage.find('[data-testid="inp_veh_gps_device_id"]').exists()).toBe(true)
    expect(formPage.find('[data-testid="inp_veh_gps_sim_note"]').exists()).toBe(true)
  })

  it('useMapEngineClient & fleetMapHelpers switch Vietmap tile proxy URLs and color traffic jam polylines red/amber', () => {
    applyMapEngineClientConfig({
      engine_mode: 'LEGACY_OSM_OSRM',
      use_vietmap_tiles: false,
      traffic_aware_active: false,
      demo_peak_traffic_simulation: false
    })
    expect(tileUrlForStyle('osm', 12, 3251, 1803)).toBe('https://tile.openstreetmap.org/12/3251/1803.png')

    const prevRev = mapEngineClientState.revision
    applyMapEngineClientConfig({
      engine_mode: 'HYBRID_VIETMAP_GOOGLE_PEAK',
      use_vietmap_tiles: true,
      traffic_aware_active: true,
      demo_peak_traffic_simulation: true
    })
    expect(mapEngineClientState.revision).toBeGreaterThan(prevRev)
    expect(tileUrlForStyle('osm', 12, 3251, 1803)).toBe(buildGatewayTileUrl(12, 3251, 1803))
    expect(tileUrlForStyle('osm', 12, 3251, 1803)).toContain('/map-engine/tiles/12/3251/1803.png')

    const dummyVeh = {
      vehicle_id: 'VEH-01',
      fleet_state: 'on_trip',
      active_booking: { booking_id: 'BK-01' }
    } as unknown as FleetVehicleMapItem
    const dummyPose: SnappedVehiclePose = {
      lat: 21.03,
      lng: 105.81,
      splitIndex: 0,
      bearingDeg: 90,
      progressRatio: 0.2,
      arrivedAtDest: false
    }
    const pts: Array<[number, number]> = [[21.03, 105.81], [21.08, 105.80]]
    const toAttr = (arr: Array<[number, number]>) => arr.map(p => `${p[0]},${p[1]}`).join(' ')

    const jamSvg = computeSelectedRoadSvg(dummyVeh, pts, pts, 'priority', dummyPose, toAttr, 'TRAFFIC_JAM', 14)
    expect(jamSvg?.color).toBe('#DC2626')

    const slowSvg = computeSelectedRoadSvg(dummyVeh, pts, pts, 'priority', dummyPose, toAttr, 'SLOW', 7)
    expect(slowSvg?.color).toBe('#D97706')

    const smoothSvg = computeSelectedRoadSvg(dummyVeh, pts, pts, 'priority', dummyPose, toAttr, 'SMOOTH', 0)
    expect(smoothSvg?.color).toBe('#2563EB')

    // Reset back to default Mode 1 for clean subsequent tests
    applyMapEngineClientConfig({
      engine_mode: 'LEGACY_OSM_OSRM',
      use_vietmap_tiles: false,
      use_vietmap_places: false,
      traffic_aware_active: false,
      demo_peak_traffic_simulation: false
    })
  })
})
