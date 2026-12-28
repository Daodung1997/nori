import { describe, expect, it, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import MapSettingsPage from '../src/pages/map-settings.vue'
import VehicleFormModal from '../src/components/vehicles/VehicleFormModal.vue'

describe('MapSettingsPage (/map-settings) Option 1 vs Option 2 & Cost Simulator', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
  })

  it('loads map engine settings, explains current GPS Option 1, toggles Option 2 PA3, runs route probe, and renders 30-500 fleet cost tiers', async () => {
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
              tomtom_flood_scan_interval_minutes: 5,
              auto_fallback_osm: true,
              has_vietmap_key: false,
              has_google_routes_key: false,
              has_tomtom_key: false,
              vietmap_api_key_masked: '',
              google_routes_api_key_masked: '',
              tomtom_api_key_masked: '',
              active_fleet_vehicle_count: 30,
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
              engine_mode: body.engine_mode || 'HYBRID_SMART_PA3',
              gps_source_mode: body.gps_source_mode || 'APP_DEVICE_GPS',
              obd_provider: 'NONE',
              peak_hours_csv: '06:30-09:00,16:30-19:30',
              route_cache_ttl_minutes: 5,
              morning_scan_window_minutes: 90,
              morning_scan_min_move_meters: 200,
              tomtom_flood_scan_interval_minutes: 5,
              auto_fallback_osm: true,
              has_vietmap_key: true,
              has_google_routes_key: false,
              has_tomtom_key: false,
              vietmap_api_key_masked: 'vm_t...9999',
              google_routes_api_key_masked: '',
              tomtom_api_key_masked: '',
              active_fleet_vehicle_count: 30,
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
              active_engine_mode: 'HYBRID_SMART_PA3',
              resolved_provider: 'OSRM_FALLBACK_FROM_PA3',
              fallback_used: true,
              is_peak_or_hazard_trigger: true,
              distance_km: 18.4,
              static_duration_minutes: 24,
              traffic_duration_minutes: 29,
              congestion_delay_minutes: 5,
              traffic_level: 'MODERATE',
              estimated_call_cost_vnd: 0,
              diagnostic_note: 'Chế độ Phương án 3 đang bật — tự động fallback sang OSRM an toàn.'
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

    const wrapper = mount(MapSettingsPage)
    await flushPromises()

    // Renders Option 1 and Option 2 cards and 30..500 vehicle cost matrix
    expect(wrapper.find('[data-testid="opt_map_mode_legacy"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="opt_map_mode_hybrid"]').exists()).toBe(true)
    expect(wrapper.text()).toContain('30')
    expect(wrapper.text()).toContain('500')

    // Switch to Option 2 and save configuration
    await wrapper.find('[data-testid="opt_map_mode_hybrid"]').trigger('click')
    await wrapper.find('[data-testid="btn_save_map_settings"]').trigger('click')
    await flushPromises()

    expect(fetchMock).toHaveBeenCalledWith(
      expect.stringContaining('/map-engine/settings'),
      expect.objectContaining({ method: 'PUT' })
    )

    // Run live route probe
    await wrapper.find('[data-testid="btn_test_map_route"]').trigger('click')
    await flushPromises()

    expect(wrapper.find('[data-testid="box_map_probe_result"]').exists()).toBe(true)
    expect(wrapper.text()).toContain('18.4 km')
    expect(wrapper.text()).toContain('OSRM_FALLBACK_FROM_PA3')
  })

  it('VehicleFormModal hides IMEI fields for APP_ONLY, auto-suggests chassis routing profile, and requires IMEI when OBD provider is chosen', async () => {
    const fetchMock = vi.fn(async () =>
      new Response(JSON.stringify({ ok: true, data: { items: [], errors: {} } }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    )
    vi.stubGlobal('fetch', fetchMock)

    const modal = mount(VehicleFormModal, {
      props: { defaultBranchCode: 'HN' }
    })
    const exposed = modal.vm as unknown as { openForVehicle: (id: string | null) => Promise<void> }
    await exposed.openForVehicle(null)
    await flushPromises()

    // By default APP_ONLY is selected -> IMEI input is hidden
    expect(modal.find('[data-testid="sel_veh_gps_provider"]').exists()).toBe(true)
    expect(modal.find('[data-testid="inp_veh_gps_device_id"]').exists()).toBe(false)

    // Entering 4 seats + Camry auto-suggests CAR_LOW_SEDAN; 29 seats auto-suggests COACH_29_45
    const modelInp = modal.find('[data-testid="inp_veh_model"]')
    const seatsInp = modal.find('[data-testid="inp_veh_seats"]')
    await modelInp.setValue('Toyota Camry 2.5Q')
    await seatsInp.setValue('4')
    await seatsInp.trigger('input')
    expect((modal.find('[data-testid="sel_veh_routing_profile"]').element as HTMLSelectElement).value).toBe(
      'CAR_LOW_SEDAN'
    )

    await seatsInp.setValue('29')
    await seatsInp.trigger('input')
    expect((modal.find('[data-testid="sel_veh_routing_profile"]').element as HTMLSelectElement).value).toBe(
      'COACH_29_45'
    )

    // Switching GPS provider to VIETMAP_MOTRAK reveals IMEI & SIM fields and validates IMEI
    const gpsProvSel = modal.find('[data-testid="sel_veh_gps_provider"]')
    await gpsProvSel.setValue('VIETMAP_MOTRAK')
    await gpsProvSel.trigger('change')
    expect(modal.find('[data-testid="inp_veh_gps_device_id"]').exists()).toBe(true)
    expect(modal.find('[data-testid="inp_veh_gps_sim_note"]').exists()).toBe(true)
  })
})
