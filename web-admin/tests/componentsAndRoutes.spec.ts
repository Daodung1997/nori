import { readdirSync, readFileSync, statSync } from 'node:fs'
import { join, relative, resolve } from 'node:path'
import { mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriFleetMapPanel, { type FleetMapSummary, type FleetVehicleMapItem } from '~/components/nori/NoriFleetMapPanel.vue'
import { computeBearingDeg } from '~/lib/roadRoutingAndHazards'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import NoriToastContainer from '~/components/nori/NoriToastContainer.vue'
import NoriWebHeader from '~/components/nori/NoriWebHeader.vue'
import EmailSettingsPage from '~/pages/email-settings.vue'
import { useNori } from '~/composables/useNori'
import legacyRoutesMiddleware from '~/middleware/legacy-routes.global'

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/dispatch', query: {}, fullPath: '/dispatch' }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() })
}))

function collectVueFilesRecursively(dir: string): string[] {
  const results: string[] = []
  for (const entry of readdirSync(dir)) {
    const fullPath = join(dir, entry)
    const st = statSync(fullPath)
    if (st.isDirectory()) {
      results.push(...collectVueFilesRecursively(fullPath))
    } else if (entry.endsWith('.vue')) {
      results.push(fullPath)
    }
  }
  return results.sort()
}

function readDispatchFeatureSources(): string {
  const pagesDir = resolve(__dirname, '../src/pages')
  const dispatchComponentsDir = resolve(__dirname, '../src/components/dispatch')
  const parts = [readFileSync(resolve(pagesDir, 'dispatch.vue'), 'utf8')]
  for (const file of collectVueFilesRecursively(dispatchComponentsDir)) {
    parts.push(readFileSync(file, 'utf8'))
  }
  return parts.join('\n')
}

describe('Web Admin UI Components & Legacy Route Redirect Middleware', () => {
  beforeEach(() => {
    const nori = useNori()
    nori.setLang('vi', true)
    nori.toasts.value = []
  })

  it('NoriPagination renders record range, ellipsis buttons, and emits page/pageSize updates', async () => {
    const wrapper = mount(NoriPagination, {
      props: {
        total: 95,
        page: 5,
        pageSize: 10
      }
    })

    expect(wrapper.text()).toContain('Hiển thị 41–50 / 95 bản ghi')
    expect(wrapper.findAll('.nr-pg-dots').length).toBe(2)

    // Click Next button -> emits update:page = 6
    const buttons = wrapper.findAll('button.nr-pg-btn')
    await buttons[buttons.length - 1]!.trigger('click')
    expect(wrapper.emitted('update:page')?.[0]).toEqual([6])

    // Change page size -> emits update:pageSize = 20 and resets page to 1
    const select = wrapper.find('select.nr-pager-sel')
    await select.setValue('20')
    expect(wrapper.emitted('update:pageSize')?.[0]).toEqual([20])
    expect(wrapper.emitted('update:page')?.[1]).toEqual([1])
  })

  it('NoriPagination handles empty datasets gracefully across languages', () => {
    const nori = useNori()
    nori.setLang('en', true)
    const wrapper = mount(NoriPagination, {
      props: {
        total: 0,
        page: 1,
        pageSize: 10
      }
    })
    expect(wrapper.text()).toContain('Showing 0–0 of 0 records')
    const buttons = wrapper.findAll('button.nr-pg-btn')
    expect((buttons[0]!.element as HTMLButtonElement).disabled).toBe(true)
    expect((buttons[buttons.length - 1]!.element as HTMLButtonElement).disabled).toBe(true)
  })

  it('NoriToastContainer renders spec messages and dismisses toast on click', async () => {
    const nori = useNori()
    nori.toast('MSG-WEB-E01', 'Error')

    const wrapper = mount(NoriToastContainer)
    expect(wrapper.find('.nr-toast.Error').exists()).toBe(true)

    await wrapper.find('button').trigger('click')
    expect(nori.toasts.value.length).toBe(0)
  })

  it('legacy-routes.global middleware maps all SCR_WEB_001..019 paths to clean English routes', () => {
    const runMiddleware = legacyRoutesMiddleware as unknown as (to: {
      path: string
      query: Record<string, string>
    }) => { target: { path: string, query: Record<string, string> }, options: { replace: boolean } } | undefined

    const expectedPairs: Array<[string, string]> = [
      ['/SCR_WEB_001.html', '/login'],
      ['/scr_web_002', '/forgot-password'],
      ['/scr_web_003.html', '/reset-password'],
      ['/scr_web_004', '/dispatch'],
      ['/scr_web_006', '/vehicles'],
      ['/scr_web_007', '/drivers'],
      ['/scr_web_008', '/customers'],
      ['/scr_web_009-1.html', '/customers/detail'],
      ['/scr_web_009-2', '/customers/form'],
      ['/scr_web_010', '/contracts'],
      ['/scr_web_011', '/contracts/form'],
      ['/scr_web_012', '/customer-accounts'],
      ['/scr_web_013', '/customer-accounts/form'],
      ['/scr_web_014', '/branches'],
      ['/scr_web_015', '/admin-accounts'],
      ['/scr_web_016', '/admin-accounts/form'],
      ['/scr_web_017', '/mileage'],
      ['/scr_web_018', '/chat'],
      ['/scr_web_019', '/settings'],
      ['/index.html', '/']
    ]

    for (const [legacyPath, cleanPath] of expectedPairs) {
      const res = runMiddleware({ path: legacyPath, query: { id: '1' } })
      expect(res?.target.path).toBe(cleanPath)
      expect(res?.target.query).toEqual({ id: '1' })
      expect(res?.options.replace).toBe(true)
    }

    // Modern English routes pass through untouched
    expect(runMiddleware({ path: '/dispatch', query: {} })).toBeUndefined()
    expect(runMiddleware({ path: '/app-versions', query: {} })).toBeUndefined()
  })

  it('applies tbl-sticky-action to all 16 action tables (excluding matrix & hourly/30-day availability grids) and anti-overflow CSS rules', () => {
    const pagesDir = resolve(__dirname, '../src/pages')
    const actionPages: Array<[string, number]> = [
      ['dispatch.vue', 3],
      ['vehicles/index.vue', 1],
      ['drivers/index.vue', 2],
      ['customers/index.vue', 1],
      ['customers/detail.vue', 2],
      ['contracts/index.vue', 1],
      ['customer-accounts/index.vue', 1],
      ['branches/index.vue', 1],
      ['admin-accounts/index.vue', 1],
      ['mileage.vue', 1],
      ['app-versions/index.vue', 1],
      ['email-settings.vue', 1]
    ]

    let totalStickyTables = 0
    for (const [relFile, expectedCount] of actionPages) {
      const src = relFile === 'dispatch.vue'
        ? readDispatchFeatureSources()
        : readFileSync(resolve(pagesDir, relFile), 'utf8')
      const matches = src.match(/class="tbl tbl-sticky-action"/g) || []
      expect(matches.length, `sticky action count in ${relFile}`).toBe(expectedCount)
      totalStickyTables += matches.length
    }
    expect(totalStickyTables).toBe(16)

    // Verify 30-day matrix, hourly timeline & check-in tables in dispatch feature use tbl-matrix with vertical borders
    const dispatchSrc = readDispatchFeatureSources()
    const allDispatchTables = dispatchSrc.match(/<table class="tbl[^"]*"/g) || []
    expect(allDispatchTables.length).toBe(10)
    expect(dispatchSrc).toContain('class="tbl tbl-matrix"')
    expect(dispatchSrc).toContain('data-testid="filter_unified_availability"')
    expect(dispatchSrc).toContain('data-testid="btn_avail_scale_day"')
    expect(dispatchSrc).toContain('data-testid="btn_avail_scale_month"')
    expect(dispatchSrc).toContain('data-testid="tbl_avail_vehicles_30d"')
    expect(dispatchSrc).toContain('data-testid="bar_avail_range_selection"')
    expect(dispatchSrc).toContain('data-testid="btn_confirm_avail_range"')

    // Verify globals.css defines sticky-right action rules, matrix day borders, and overflow prevention
    const css = readFileSync(resolve(__dirname, '../src/assets/css/globals.css'), 'utf8')
    expect(css).toContain('table.tbl.tbl-sticky-action thead th:last-child')
    expect(css).toContain('table.tbl.tbl-sticky-action tbody td:last-child:not([colspan])')
    expect(css).toMatch(/table\.tbl\.tbl-matrix tbody td\s*\{[\s\S]*?border-right:\s*1px solid/)
    expect(css).toMatch(/\.nr-notif-panel\s*\{[\s\S]*?white-space:\s*normal/)
    expect(css).toMatch(/\.nr-notif-list\s*\{[\s\S]*?overflow-x:\s*hidden/)
    expect(css).toMatch(/\.nr-modal-body\s*\{[\s\S]*?overflow-x:\s*hidden/)
    expect(css).toContain('repeat(2, minmax(0, 1fr))')
    expect(css).toMatch(/\.nr-web-header-inner\s*\{[\s\S]*?max-width:\s*2200px/)
    expect(css).toMatch(/\.nr-page\s*\{[\s\S]*?max-width:\s*2200px/)
  })

  it('NoriWebHeader toggles notification dropdown panel cleanly and renders wrapped items', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(
      new Response(
        JSON.stringify({
          ok: true,
          data: {
            items: [
              {
                id: 'NTF-01',
                notif_type: 'LEAVE_ALERT',
                title_vi: 'Tài xế Nguyễn Văn Hùng sắp nghỉ phép',
                title_ja: '運転手休暇アラート',
                title_en: 'Driver Leave Alert',
                desc_vi: 'Cần bố trí xe và tài xế thay thế BU cho hợp đồng cố định SAKURA-VN trên tuyến Linh Lang → KCN Thăng Long.',
                desc_ja: '代替手配が必要です。',
                desc_en: 'Replacement vehicle and driver needed.',
                target_route: '/drivers?tab=leave',
                is_read: false
              }
            ],
            unread_count: 1,
            total_all: 1,
            read_count: 0
          }
        }),
        { status: 200 }
      )
    )

    const wrapper = mount(NoriWebHeader, {
      global: {
        stubs: {
          NuxtLink: {
            template: '<a><slot /></a>'
          }
        }
      }
    })

    expect(wrapper.find('[data-testid="pnl_notifications"]').exists()).toBe(false)
    await wrapper.find('[data-testid="btn_notif_bell"]').trigger('click')
    await Promise.resolve()

    const panel = wrapper.find('[data-testid="pnl_notifications"]')
    expect(panel.exists()).toBe(true)
    expect(panel.text()).toContain('Thông báo')
  })

  it('EmailSettingsPage loads active Mailpit SMTP settings, opens presets modal, and validates test email', async () => {
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
      if (url.includes('/emails/smtp-settings')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              enabled: true,
              provider_preset: 'MAILPIT',
              smtp_host: '127.0.0.1',
              smtp_port: 1029,
              tls_mode: 'none',
              smtp_username: '',
              has_password: false,
              smtp_password_masked: '',
              from_name: 'NORI Control',
              from_email: 'no-reply@nori-car.vn',
              mailpit_web_url: 'http://localhost:8029',
              config_source: 'ENV',
              updated_at: '2026-12-14 07:30:00'
            }
          }),
          { status: 200 }
        )
      }
      return new Response(
        JSON.stringify({
          ok: true,
          data: {
            total: 1,
            page: 1,
            per_page: 15,
            summary: {
              total_all: 1,
              sent_smtp_count: 1,
              failed_smtp_count: 0,
              logged_only_count: 0
            },
            items: [
              {
                id: 'EML-01',
                template_id: 'EML_AUTH_001',
                recipient_email: 'admin@nori-car.vn',
                lang: 'vi',
                subject: '[NORI] Mã xác thực mật khẩu (OTP: 654321)',
                body: 'Xin chào Admin, OTP: 654321',
                related_entity_id: 'ACC-ADMIN-01',
                delivery_status: 'SENT_SMTP',
                smtp_target: '127.0.0.1:1029 (NONE)',
                delivery_error: '',
                created_at: '2026-12-14 07:30:00'
              }
            ]
          }
        }),
        { status: 200 }
      )
    })

    const wrapper = mount(EmailSettingsPage)
    await Promise.resolve()
    await new Promise(r => setTimeout(r, 10))

    expect(wrapper.find('[data-testid="kpi_smtp_status"]').text()).toContain('MAILPIT (127.0.0.1:1029)')
    expect(wrapper.find('[data-testid="lnk_open_mailpit"]').attributes('href')).toBe('http://localhost:8029')
    expect(wrapper.find('[data-testid="tbl_email_outbox"]').text()).toContain('EML_AUTH_001')

    // Open SMTP Settings modal and switch to Gmail preset
    await wrapper.find('[data-testid="btn_open_smtp_config"]').trigger('click')
    expect(wrapper.find('[data-testid="dlg_smtp_settings"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_preset_gmail"]').trigger('click')
    expect(wrapper.find('[data-testid="dlg_smtp_settings"]').text()).toContain('App Passwords')
  })

  it('NoriFormLoading renders top progress bar and skeleton states during API load and submit', async () => {
    const loadWrapper = mount(NoriFormLoading, {
      props: {
        loading: true,
        submitting: false,
        rows: 3
      },
      slots: {
        default: '<div class="real-form-slot">Form Body</div>'
      }
    })
    expect(loadWrapper.find('[data-testid="bar_form_loading"]').exists()).toBe(true)
    expect(loadWrapper.find('[data-testid="skl_form_loading"]').exists()).toBe(true)
    expect(loadWrapper.find('[data-testid="skl_form_submitting"]').exists()).toBe(false)

    const submitWrapper = mount(NoriFormLoading, {
      props: {
        loading: false,
        submitting: true,
        rows: 3
      },
      slots: {
        default: '<div class="real-form-slot">Form Body</div>'
      }
    })
    expect(submitWrapper.find('[data-testid="bar_form_loading"]').exists()).toBe(true)
    expect(submitWrapper.find('[data-testid="skl_form_submitting"]').exists()).toBe(true)
    expect(submitWrapper.text()).toContain('Form Body')

    const css = readFileSync(resolve(__dirname, '../src/assets/css/globals.css'), 'utf8')
    expect(css).toContain('min-width: 196px')
    expect(css).toContain('min-width: 144px')
    expect(css).toContain('.nr-modal.nr-modal-xl')
  })

  it('NoriFleetMapPanel renders left OSM road map, right paginated vehicle selector, real OSRM street routes, flood/jam advisories, and EOD actions', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(
      new Response(
        JSON.stringify({
          code: 'Ok',
          routes: [
            {
              distance: 15800,
              duration: 1380,
              geometry: {
                coordinates: [
                  [105.8126, 21.0318],
                  [105.8058, 21.0565],
                  [105.8115, 21.0712], // Passes through Vo Chi Cong flood zone (HZ-FLOOD-01)
                  [105.8216, 21.0935],
                  [105.7835, 21.1195] // Passes through Thang Long IP shift jam (HZ-CONG-04)
                ]
              },
              legs: [
                {
                  steps: [
                    { name: 'Phố Đào Tấn', distance: 1800 },
                    { name: 'Đường Võ Chí Công', distance: 6400 },
                    { name: 'Cầu Nhật Tân', distance: 3900 }
                  ]
                }
              ]
            }
          ]
        }),
        { status: 200 }
      )
    )

    const summary: FleetMapSummary = {
      total_vehicles: 12,
      on_trip_count: 1,
      pickup_count: 0,
      waiting_count: 0,
      completed_today_count: 0,
      idle_count: 10,
      overdue_count: 1,
      need_sub_count: 0,
      monthly_off_count: 0,
      maintenance_count: 0
    }
    const baseIdleVehicles: FleetVehicleMapItem[] = Array.from({ length: 10 }, (_, idx) => ({
      vehicle_id: `V1${idx}`,
      plate_no: `30H-10${idx}.88`,
      model_name: 'Toyota Fortuner Legender',
      seats: 7,
      min_license: 'B2',
      color_vi: 'Trắng',
      color_ja: '白',
      color_en: 'White',
      branch: 'HN-CENTRAL',
      branch_name_vi: 'Đội xe Trung tâm Hà Nội',
      branch_name_ja: 'ハノイ中央拠点',
      branch_name_en: 'Hanoi Central',
      current_odo_km: 25000 + idx * 500,
      idle_days: 1,
      fleet_state: 'idle',
      lat: 21.033 + idx * 0.004,
      lng: 105.814 + idx * 0.004,
      speed_kmh: 0,
      location_vi: 'Bãi xe Trung tâm Ba Đình',
      location_ja: 'バーディン中央車庫',
      location_en: 'Ba Dinh Central Depot',
      driver_id: `D1${idx}`,
      driver_name: `Tài xế #${idx + 1}`,
      driver_phone: `090400001${idx}`,
      driver_license: 'B2',
      driver_langs: ['VI'],
      driver_on_leave: false,
      maint_type: null,
      maint_to_date: null,
      maint_note: null,
      today_gps_km: 0,
      daily_limit_km: 100,
      today_trip_count: 0,
      active_booking: null
    }))

    const sampleVehicles: FleetVehicleMapItem[] = [
      {
        vehicle_id: 'V25',
        plate_no: '30K-418.25',
        model_name: 'Toyota Alphard Executive',
        seats: 7,
        min_license: 'B2',
        color_vi: 'Đen',
        color_ja: '黒',
        color_en: 'Black',
        branch: 'HN-CENTRAL',
        branch_name_vi: 'Đội xe Trung tâm Hà Nội',
        branch_name_ja: 'ハノイ中央拠点',
        branch_name_en: 'Hanoi Central',
        current_odo_km: 38210,
        idle_days: 0,
        fleet_state: 'overdue',
        lat: 21.0318,
        lng: 105.8135,
        speed_kmh: 0,
        location_vi: 'KCN Thăng Long (Chờ chốt ca quá hạn)',
        location_ja: 'タンロン工業団地（未完了超過）',
        location_en: 'Thang Long IP (Overdue Unclosed)',
        driver_id: 'D25',
        driver_name: 'Phạm Quốc Bảo',
        driver_phone: '0904123425',
        driver_license: 'D',
        driver_langs: ['VI', 'JA'],
        driver_on_leave: false,
        maint_type: null,
        maint_to_date: null,
        maint_note: null,
        today_gps_km: 74.5,
        daily_limit_km: 100,
        today_trip_count: 1,
        active_booking: {
          booking_id: 'BK-491',
          booking_no: 'NORI-20261206-491',
          passenger: 'Mr. Kenji Sato',
          customer_name: 'SAKURA VIETNAM',
          rental_type: 'shared',
          start_date: '2026-12-06',
          end_date: '2026-12-06',
          start_time: '08:00',
          end_time: '18:00',
          status: 'CONFIRMED',
          trip_step: 'ONBOARD',
          is_overdue: true,
          overdue_kind: 'UNFINISHED_ONBOARD',
          route_vi: 'Lotte Liễu Giai → KCN Thăng Long',
          route_ja: 'ロッテセンター → タンロン工業団地',
          route_en: 'Lotte Lieu Giai → Thang Long IP',
          maps_url: '',
          gps_service_km: 74.5,
          pickup_lat: 21.0318,
          pickup_lng: 105.8126,
          dropoff_lat: 21.1195,
          dropoff_lng: 105.7835,
          route_polyline: [[21.0318, 105.8126], [21.0712, 105.8115], [21.1195, 105.7835]]
        }
      },
      {
        vehicle_id: 'V01',
        plate_no: '30H-889.01',
        model_name: 'Toyota Camry 2.5Q',
        seats: 4,
        min_license: 'B2',
        color_vi: 'Đen',
        color_ja: '黒',
        color_en: 'Black',
        branch: 'HN-CENTRAL',
        branch_name_vi: 'Đội xe Trung tâm Hà Nội',
        branch_name_ja: 'ハノイ中央拠点',
        branch_name_en: 'Hanoi Central',
        current_odo_km: 41200,
        idle_days: 0,
        fleet_state: 'on_trip',
        lat: 21.068,
        lng: 105.792,
        speed_kmh: 56,
        location_vi: 'Cầu Nhật Tân → KCN Thăng Long',
        location_ja: 'ニャッタン橋 → タンロン工業団地',
        location_en: 'Nhat Tan Bridge → Thang Long IP',
        driver_id: 'D01',
        driver_name: 'Nguyễn Văn Hùng',
        driver_phone: '0904123401',
        driver_license: 'D',
        driver_langs: ['VI', 'JA'],
        driver_on_leave: false,
        maint_type: null,
        maint_to_date: null,
        maint_note: null,
        today_gps_km: 42.0,
        daily_limit_km: 100,
        today_trip_count: 1,
        active_booking: null
      },
      ...baseIdleVehicles
    ]

    const wrapper = mount(NoriFleetMapPanel, {
      props: {
        vehicles: sampleVehicles,
        summary,
        overdueCount: 1,
        loading: false,
        activeStateFilter: ''
      }
    })
    await Promise.resolve()
    await new Promise(r => setTimeout(r, 25))

    // 1. Verify Left = Tall Paginated Vehicle Selector (order-1) & Right = Map + Route Inspector Below Map (order-2)
    expect(wrapper.find('[data-testid="panel_left_vehicle_selector"]').classes()).toContain('order-1')
    expect(wrapper.find('[data-testid="panel_right_map_and_route"]').classes()).toContain('order-2')
    expect(wrapper.find('[data-testid="panel_right_map_and_route"] [data-testid="canvas_fleet_osm_map"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="panel_right_map_and_route"] [data-testid="card_selected_vehicle_inspector"]').exists()).toBe(true)

    // 2. Verify Left-Hand Vehicle Selector Pagination (10 per page default: 1–10 / 12 xe -> page 2: 11–12 / 12 xe)
    expect(wrapper.find('[data-testid="fleet_vehicle_pagination"]').text()).toContain('1–10 / 12 xe')
    expect(wrapper.findAll('[data-testid^="roster_veh_"]').length).toBe(10)
    await wrapper.find('[data-testid="btn_fleet_next_page"]').trigger('click')
    expect(wrapper.find('[data-testid="fleet_vehicle_pagination"]').text()).toContain('11–12 / 12 xe')
    expect(wrapper.findAll('[data-testid^="roster_veh_"]').length).toBe(2)

    // 3. Verify Top-Down Rotated Car SVG + Compass Bearing + Hover/Click Floating Pill!
    expect(Math.round(computeBearingDeg(21.0, 105.8, 21.1, 105.8))).toBe(0)
    expect(Math.round(computeBearingDeg(21.0, 105.8, 21.0, 105.9))).toBe(90)
    expect(wrapper.find('[data-testid="marker_veh_V25"] svg').exists()).toBe(true)
    expect(wrapper.find('[data-testid="marker_veh_V25"]').html()).toContain('rotate(')

    expect(wrapper.find('[data-testid="tooltip_plate_V25"]').exists()).toBe(false)
    await wrapper.find('[data-testid="marker_veh_V25"]').trigger('mouseenter')
    expect(wrapper.find('[data-testid="tooltip_plate_V25"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="tooltip_plate_V25"]').text()).toContain('30K-418.25')
    await wrapper.find('[data-testid="marker_veh_V25"]').trigger('mouseleave')
    expect(wrapper.find('[data-testid="tooltip_plate_V25"]').exists()).toBe(false)
    await wrapper.find('[data-testid="marker_veh_V25"]').trigger('click')
    expect(wrapper.find('[data-testid="tooltip_plate_V25"]').exists()).toBe(true)

    // 4. Verify pure keyless OpenStreetMap tiles + 3-mode Map Tile Switcher + OSRM street summary + flood/jam alerts
    const tileImgs = wrapper.findAll('[data-testid="canvas_fleet_osm_map"] img')
    expect(tileImgs.length).toBeGreaterThan(0)
    expect(tileImgs[0]!.attributes('src')).toContain('https://tile.openstreetmap.org/')
    expect(tileImgs[0]!.attributes('src')).not.toContain('cartocdn')

    const styleBtns = wrapper.findAll('[data-testid="bar_map_tile_style"] button')
    expect(styleBtns.length).toBe(3)
    await styleBtns[2]!.trigger('click')
    expect(wrapper.findAll('[data-testid="canvas_fleet_osm_map"] img')[0]!.attributes('src')).toContain('World_Imagery')

    const inspectorText = wrapper.find('[data-testid="card_selected_vehicle_inspector"]').text()
    expect(inspectorText).toContain('2 hướng đi khả dụng')
    expect(inspectorText).toContain('Hướng đi ưu tiên')
    expect(inspectorText).toContain('Hướng đi 2')

    // Verify both on-map route direction badges (⭐ Priority & 🔀 Option 2) render & switch cleanly
    expect(wrapper.find('[data-testid="tag_route_priority"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="tag_route_secondary"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_select_priority_dir"]').trigger('click')
    await wrapper.find('[data-testid="btn_select_secondary_dir"]').trigger('click')
    expect(wrapper.find('[data-testid="card_selected_vehicle_inspector"]').text()).toContain('Đường Võ Chí Công')
    expect(wrapper.find('[data-testid="card_selected_vehicle_inspector"]').text()).toContain('Ngập 20–25cm')

    // Clicking a minimalist hazard micro-icon opens the compact advisory popover, and unchecking hazards hides all pins
    const floodPin = wrapper.find('[data-testid="pin_hazard_HZ-FLOOD-01"]')
    expect(floodPin.exists()).toBe(true)
    await floodPin.trigger('click')
    expect(wrapper.find('[data-testid="popup_hazard_detail"]').exists()).toBe(true)

    await wrapper.find('[data-testid="chk_toggle_hazards"]').setValue(false)
    expect(wrapper.find('[data-testid="pin_hazard_HZ-FLOOD-01"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="popup_hazard_detail"]').exists()).toBe(false)

    // 5. Verify overdue trip actions
    await wrapper.find('[data-testid="btn_open_eod_from_map"]').trigger('click')
    expect(wrapper.emitted('openOverdueModal')?.length).toBe(1)

    const resolveButtons = wrapper.findAll('button').filter(b => b.text().includes('Chốt hoàn thành'))
    expect(resolveButtons.length).toBe(1)
    await resolveButtons[0]!.trigger('click')
    expect(wrapper.emitted('resolveBooking')?.[0]).toEqual([
      { id: 'BK-491', action: 'COMPLETE', km: 74.5 }
    ])

    // Verify dispatch feature removes tab_fleet_map and consolidates 30-day matrix & availability tabs with select options + range selection
    const dispatchSrc = readDispatchFeatureSources()
    expect(dispatchSrc).not.toContain('data-testid="tab_fleet_map"')
    expect(dispatchSrc).not.toContain('data-testid="tab_matrix_customer"')
    expect(dispatchSrc).not.toContain('data-testid="tab_avail_drivers_30d"')
    expect(dispatchSrc).toContain('data-testid="tab_matrix_30d"')
    expect(dispatchSrc).toContain('data-testid="sel_matrix_scope"')
    expect(dispatchSrc).toContain('data-testid="sel_avail_target"')
    expect(dispatchSrc).toContain('data-testid="bar_matrix_range_selection"')
    const draftIdx = dispatchSrc.indexOf("switchView('draft')")
    const matrixIdx = dispatchSrc.indexOf("switchView('matrix')")
    const availIdx = dispatchSrc.indexOf("switchView('avail')")
    expect(draftIdx).toBeGreaterThan(-1)
    expect(matrixIdx).toBeGreaterThan(draftIdx)
    expect(availIdx).toBeGreaterThan(matrixIdx)
    expect(dispatchSrc).toContain('data-testid="dlg_overdue_reconcile"')
    expect(dispatchSrc).toContain('data-testid="banner_overdue_eod"')
    wrapper.unmount()
  })

  it('enforces max 1000 lines per Vue component across the entire web-admin src tree', () => {
    const srcRoot = resolve(__dirname, '../src')
    const vueFiles = collectVueFilesRecursively(srcRoot)
    expect(vueFiles.length).toBeGreaterThan(30)

    const oversized: string[] = []
    for (const filePath of vueFiles) {
      const lineCount = readFileSync(filePath, 'utf8').split('\n').length
      if (lineCount > 1000) {
        oversized.push(`${relative(srcRoot, filePath)} (${lineCount} lines)`)
      }
    }
    expect(oversized, `Components exceeding 1000 lines: ${oversized.join(', ')}`).toEqual([])
  })

  it('removes delete and standalone monthly generation buttons from contracts list and merges generation into contract creation', () => {
    const contractsListSrc = readFileSync(resolve(__dirname, '../src/pages/contracts/index.vue'), 'utf8')
    expect(contractsListSrc).not.toContain('deleteCon')
    expect(contractsListSrc).not.toContain('generateMonthly')
    expect(contractsListSrc).not.toContain('btn-danger')

    const contractsFormSrc = readFileSync(resolve(__dirname, '../src/pages/contracts/form.vue'), 'utf8')
    expect(contractsFormSrc).toContain('data-testid="msg_auto_gen_monthly"')
    expect(contractsFormSrc).toContain('Lưu & Sinh lịch tháng')
  })
})
