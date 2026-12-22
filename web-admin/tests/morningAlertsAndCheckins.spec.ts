import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import NoriWebHeader from '~/components/nori/NoriWebHeader.vue'
import MorningAlertsPage from '~/pages/morning-alerts.vue'
import SettingsPage from '~/pages/settings.vue'
import { useNori } from '~/composables/useNori'

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/morning-alerts', query: {}, fullPath: '/morning-alerts' }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() })
}))

describe('Morning No-Show Alerts, Header Badge & Senior UI Mode', () => {
  beforeEach(() => {
    const nori = useNori()
    nori.setLang('vi', true)
    nori.setSeniorMode(false, true)
    nori.toasts.value = []
  })

  it('toggles Senior-Friendly Large Menu & Button UI mode on html.nr-senior-ui via Settings', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(
      new Response(
        JSON.stringify({
          ok: true,
          data: {
            id: 'U-AD01',
            role: 'R01',
            login_id: 'ADMIN-01',
            phone: '0900000001',
            email: 'admin@nori-car.vn',
            full_name: 'Admin NORI',
            ui_lang: 'vi',
            senior_ui_mode: false,
            status: 'ACTIVE'
          }
        }),
        { status: 200 }
      )
    )

    const wrapper = mount(SettingsPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()

    expect(document.documentElement.classList.contains('nr-senior-ui')).toBe(false)
    const toggleBtn = wrapper.find('[data-testid="tgl_web_senior_ui"]')
    expect(toggleBtn.exists()).toBe(true)

    await toggleBtn.trigger('click')
    expect(useNori().seniorMode.value).toBe(true)
    expect(document.documentElement.classList.contains('nr-senior-ui')).toBe(true)

    await toggleBtn.trigger('click')
    expect(useNori().seniorMode.value).toBe(false)
    expect(document.documentElement.classList.contains('nr-senior-ui')).toBe(false)
  })

  it('renders dedicated Morning Alerts page with 00:00 baseline, 15m unmoved alert, read receipt & driver phone call workflow', async () => {
    const mockFetch = vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()

      if (url.includes('/morning-alerts/MNA-1/read') && method === 'PATCH') {
        return new Response(JSON.stringify({ ok: true, data: { id: 'MNA-1', is_read: true } }), { status: 200 })
      }
      if (url.includes('/morning-alerts/MNA-1/call-action') && method === 'POST') {
        return new Response(JSON.stringify({ ok: true, data: { id: 'MNA-1', call_status: 'CALLED_CONFIRMED' } }), { status: 200 })
      }
      if (url.includes('/morning-alerts')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              date: '2026-12-21',
              today_date: '2026-12-21',
              unread_total_today: 2,
              pending_call_today: 2,
              summary: {
                baseline_total: 8,
                moved_on_time_count: 6,
                alert_total: 2,
                unread_count: 1,
                pending_call_count: 1,
                called_confirmed_count: 1,
                need_sub_count: 0
              },
              alerts: [
                {
                  id: 'MNA-1',
                  alert_date: '2026-12-21',
                  first_triggered_slot: '05:00',
                  last_check_slot: '05:45',
                  check_count: 4,
                  booking_id: 'BK-101',
                  booking_no: 'BK-2612-0101',
                  branch: 'HN',
                  driver_id: 'D01',
                  driver_name: 'Nguyễn Văn Hùng',
                  driver_phone: '0912345678',
                  driver_checked_in: false,
                  driver_checkin_time: null,
                  vehicle_id: 'V01',
                  plate_no: '30K-123.45',
                  passenger_name: 'Tanaka Kenji',
                  customer_name: 'Sakura Electronics VN',
                  pickup_time: '07:15',
                  pickup_address: 'Lotte Center Hà Nội',
                  pickup_lat: 21.0321,
                  pickup_lng: 105.8126,
                  baseline_vehicle_lat: 21.0028,
                  baseline_vehicle_lng: 105.8152,
                  baseline_vehicle_address: 'Royal City · Thanh Xuân',
                  current_vehicle_lat: 21.0028,
                  current_vehicle_lng: 105.8152,
                  current_vehicle_address: 'Royal City · Thanh Xuân',
                  baseline_distance_km: 4.3,
                  current_distance_km: 4.3,
                  baseline_eta_minutes: 9,
                  current_eta_minutes: 9,
                  severity: 'CRITICAL',
                  is_read: false,
                  read_at: null,
                  read_by_name: '',
                  call_status: 'PENDING',
                  called_at: null,
                  called_by_name: '',
                  operator_note: ''
                }
              ],
              baselines: [
                {
                  id: 'MBL-1',
                  alert_date: '2026-12-21',
                  booking_id: 'BK-101',
                  booking_no: 'BK-2612-0101',
                  branch: 'HN',
                  driver_name: 'Nguyễn Văn Hùng',
                  driver_phone: '0912345678',
                  vehicle_id: 'V01',
                  plate_no: '30K-123.45',
                  passenger_name: 'Tanaka Kenji',
                  pickup_time: '07:15',
                  pickup_address: 'Lotte Center Hà Nội',
                  pickup_lat: 21.0321,
                  pickup_lng: 105.8126,
                  baseline_vehicle_lat: 21.0028,
                  baseline_vehicle_lng: 105.8152,
                  baseline_vehicle_address: 'Royal City · Thanh Xuân',
                  baseline_distance_km: 4.3,
                  baseline_eta_minutes: 9,
                  latest_vehicle_lat: 21.0028,
                  latest_vehicle_lng: 105.8152,
                  latest_vehicle_address: 'Royal City · Thanh Xuân',
                  latest_distance_km: 4.3,
                  latest_eta_minutes: 9,
                  has_moved: false,
                  scanned_at_00h: '2026-12-21 00:00:05',
                  last_checked_at: '2026-12-21 05:45:02'
                }
              ]
            }
          }),
          { status: 200 }
        )
      }

      return new Response(JSON.stringify({ ok: true, data: { items: [], total: 0, unread_count: 0, total_all: 0, read_count: 0 } }), { status: 200 })
    })

    // 1. Verify Header Badge renders live morning alert count
    const header = mount(NoriWebHeader, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()
    expect(header.find('[data-testid="nav_morning_alerts"]').exists()).toBe(true)
    expect(header.find('[data-testid="badge_header_morning_alerts"]').text()).toBe('2')

    // 2. Verify MorningAlertsPage renders alert details, Mark Read, Call link & Call confirmation
    const page = mount(MorningAlertsPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    expect(page.find('[data-testid="kpi_baseline_total"]').text()).toBe('8')
    expect(page.find('[data-testid="kpi_morning_alert_total"]').text()).toBe('2')
    expect(page.text()).toContain('Nguyễn Văn Hùng')
    expect(page.text()).toContain('0912345678')
    expect(page.text()).toContain('4.3 km')
    expect(page.text()).toContain('9 phút')

    const callLink = page.find('[data-testid="btn_call_driver_MNA-1"]')
    expect(callLink.attributes('href')).toBe('tel:0912345678')

    await page.find('[data-testid="btn_mark_read_MNA-1"]').trigger('click')
    await flushPromises()

    await page.find('[data-testid="btn_confirm_called_MNA-1"]').trigger('click')
    await flushPromises()

    const calledUrls = mockFetch.mock.calls.map(c => String(c[0]))
    expect(calledUrls.some(u => u.includes('/morning-alerts/MNA-1/read'))).toBe(true)
    expect(calledUrls.some(u => u.includes('/morning-alerts/MNA-1/call-action'))).toBe(true)
  })
})
