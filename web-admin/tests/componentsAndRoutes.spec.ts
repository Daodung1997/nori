import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriFleetMapPanel, { type FleetMapSummary, type FleetVehicleMapItem } from '~/components/nori/NoriFleetMapPanel.vue'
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

  it('applies tbl-sticky-action to all 15 action tables (excluding 30-day matrix) and anti-overflow CSS rules', () => {
    const pagesDir = resolve(__dirname, '../src/pages')
    const actionPages: Array<[string, number]> = [
      ['dispatch.vue', 3],
      ['vehicles.vue', 1],
      ['drivers.vue', 2],
      ['customers/index.vue', 1],
      ['customers/detail.vue', 2],
      ['contracts/index.vue', 1],
      ['customer-accounts/index.vue', 1],
      ['branches.vue', 1],
      ['admin-accounts/index.vue', 1],
      ['mileage.vue', 1],
      ['app-versions.vue', 1],
      ['email-settings.vue', 1]
    ]

    let totalStickyTables = 0
    for (const [relFile, expectedCount] of actionPages) {
      const src = readFileSync(resolve(pagesDir, relFile), 'utf8')
      const matches = src.match(/class="tbl tbl-sticky-action"/g) || []
      expect(matches.length, `sticky action count in ${relFile}`).toBe(expectedCount)
      totalStickyTables += matches.length
    }
    expect(totalStickyTables).toBe(16)

    // Verify 30-day matrix table in dispatch.vue uses tbl-matrix with vertical day borders
    const dispatchSrc = readFileSync(resolve(pagesDir, 'dispatch.vue'), 'utf8')
    const allDispatchTables = dispatchSrc.match(/<table class="tbl[^"]*"/g) || []
    expect(allDispatchTables.length).toBe(4)
    expect(dispatchSrc).toContain('class="tbl tbl-matrix"')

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

  it('NoriFleetMapPanel renders 6th Dispatch Fleet Map view, keyless OSM tiles, fullscreen toggle, and EOD overdue actions', async () => {
    const summary: FleetMapSummary = {
      total_vehicles: 2,
      on_trip_count: 1,
      pickup_count: 0,
      waiting_count: 0,
      completed_today_count: 0,
      idle_count: 0,
      overdue_count: 1,
      need_sub_count: 0,
      monthly_off_count: 0,
      maintenance_count: 0
    }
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
        location_vi: 'KCN Quế Võ Bắc Ninh (Chờ chốt ca quá hạn)',
        location_ja: 'クエヴォ工業団地（未完了超過）',
        location_en: 'Que Vo IP (Overdue Unclosed)',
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
          route_vi: 'Lotte Liễu Giai → KCN Quế Võ Bắc Ninh',
          route_ja: 'ロッテセンター → クエヴォ工業団地',
          route_en: 'Lotte Lieu Giai → Que Vo IP',
          maps_url: '',
          gps_service_km: 74.5,
          pickup_lat: 21.0318,
          pickup_lng: 105.8126,
          dropoff_lat: 21.1588,
          dropoff_lng: 106.1502,
          route_polyline: [[21.0318, 105.8126], [21.089, 105.95], [21.1588, 106.1502]]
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
      }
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

    // Verify pure keyless OpenStreetMap tiles (no CARTO watermarked URLs)
    const tileImgs = wrapper.findAll('[data-testid="canvas_fleet_osm_map"] img')
    expect(tileImgs.length).toBeGreaterThan(0)
    expect(tileImgs[0]!.attributes('src')).toContain('https://tile.openstreetmap.org/')
    expect(tileImgs[0]!.attributes('src')).not.toContain('cartocdn')

    // Verify overdue vehicle telemetry card & Force Complete emit
    expect(wrapper.text()).toContain('30K-418.25')
    expect(wrapper.text()).toContain('NORI-20261206-491')

    await wrapper.find('[data-testid="btn_open_eod_from_map"]').trigger('click')
    expect(wrapper.emitted('openOverdueModal')?.length).toBe(1)

    // Click Force Complete button on selected overdue booking
    const resolveButtons = wrapper.findAll('button').filter(b => b.text().includes('Chốt hoàn thành'))
    expect(resolveButtons.length).toBe(1)
    await resolveButtons[0]!.trigger('click')
    expect(wrapper.emitted('resolveBooking')?.[0]).toEqual([
      { id: 'BK-491', action: 'COMPLETE', km: 74.5 }
    ])

    // Verify dispatch.vue wires 6th tab tab_fleet_map and dlg_overdue_reconcile
    const dispatchSrc = readFileSync(resolve(__dirname, '../src/pages/dispatch.vue'), 'utf8')
    expect(dispatchSrc).toContain('data-testid="tab_fleet_map"')
    expect(dispatchSrc).toContain('data-testid="dlg_overdue_reconcile"')
    expect(dispatchSrc).toContain('data-testid="banner_overdue_eod"')
  })
})
