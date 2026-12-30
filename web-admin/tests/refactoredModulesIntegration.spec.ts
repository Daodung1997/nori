import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import NoriMapPickerModal from '~/components/nori/NoriMapPickerModal.vue'
import { useNori } from '~/composables/useNori'
import AppVersionFormPage from '~/pages/app-versions/form.vue'
import AppVersionsPage from '~/pages/app-versions/index.vue'
import BranchFormPage from '~/pages/branches/form.vue'
import BranchesPage from '~/pages/branches/index.vue'
import ChatPage from '~/pages/chat.vue'
import DispatchPage from '~/pages/dispatch.vue'
import DriverFormPage from '~/pages/drivers/form.vue'
import DriversPage from '~/pages/drivers/index.vue'
import DriverLeavesPage from '~/pages/drivers/leaves.vue'

const mockRouteState = {
  path: '/dispatch',
  query: {} as Record<string, string>,
  fullPath: '/dispatch'
}

vi.mock('vue-router', () => ({
  useRoute: () => mockRouteState,
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() })
}))

function jsonOk(data: unknown): Response {
  return new Response(JSON.stringify({ ok: true, data }), { status: 200 })
}

describe('Refactored Modular Components End-to-End Integration Suite', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
    const nori = useNori()
    nori.setLang('vi', true)
    nori.toasts.value = []
  })

  it('DispatchPage orchestrates KPIs, all 9 tabs, 2-mode availability grids, drag/2-click range selection, and modals', async () => {
    let vehRowVariant: 'A' | 'B' = 'A'
    const postedUrls: string[] = []

    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
      if (init?.method === 'POST') postedUrls.push(url)

      if (url.includes('/branches')) {
        return jsonOk({
          items: [{ id: 'BR-HN', code: 'HN', name_vi: 'Hà Nội', name_ja: 'ハノイ', name_en: 'Hanoi', status: 'active' }]
        })
      }
      if (url.includes('/mileage/settlements')) {
        return jsonOk({
          summary: { total_effective_km: 128.5, total_excess_km: 12, total_excess_fee_vnd: 180000 }
        })
      }
      if (url.includes('/dispatch/reconcile-overdue')) {
        return jsonOk({ completed_count: 1, cancelled_no_show_count: 0, total_reconciled: 1 })
      }
      if (url.includes('/dispatch/drafts')) {
        return jsonOk({
          kpi: {
            active_trips: 3,
            confirmed_count: 2,
            draft_count: 1,
            need_sub_count: 1,
            pending_corp_count: 0,
            monthly_off_count: 0,
            over_km_today: 1,
            overdue_count: 1
          },
          total: 1,
          items: [
            {
              id: 'BK-DRF-01',
              bookingNo: 'DRF-2612-01',
              branch: 'HN',
              type: 'spot',
              isWalkIn: true,
              passenger: 'Khách nháp',
              guestPhone: '0901234567',
              guestEmail: '',
              guestLang: 'vi',
              date: '2026-12-22',
              endDate: '2026-12-22',
              start: '09:00',
              end: '12:00',
              driverId: '',
              driver_on_leave: false,
              vehicleId: '',
              vehicle_on_maint: false,
              is_multi_leg: false,
              is_monthly_off: false,
              colorState: 'yellow',
              status: 'draft',
              ui_status: 'draft',
              paymentType: 'invoice',
              cashAmount: 0,
              flightInfo: '',
              route_vi: 'Cầu Giấy -> Nội Bài',
              route_ja: 'Cầu Giấy -> Nội Bài',
              route_en: 'Cầu Giấy -> Nội Bài',
              mapsUrl: '',
              mailSent: false
            }
          ]
        })
      }
      if (url.includes('/dispatch/board')) {
        return jsonOk({
          kpi: {
            active_trips: 3,
            confirmed_count: 2,
            draft_count: 1,
            need_sub_count: 1,
            pending_corp_count: 0,
            monthly_off_count: 0,
            over_km_today: 1,
            overdue_count: 1
          },
          total: 1,
          items: [
            {
              id: 'BK-DAY-01',
              bookingNo: 'BK-2612-01',
              branch: 'HN',
              type: 'spot',
              isWalkIn: false,
              passenger: 'Mr. Morita',
              guestPhone: '',
              guestEmail: '',
              guestLang: 'ja',
              date: '2026-12-22',
              endDate: '2026-12-22',
              start: '08:00',
              end: '17:00',
              driverId: 'DRV-01',
              driver_name: 'Phùng Văn Đạt',
              driver_on_leave: false,
              driverCheckedIn: false,
              vehicleId: 'V01',
              plate_no: '30K-123.45',
              vehicle_on_maint: false,
              is_multi_leg: false,
              is_monthly_off: false,
              colorState: 'green',
              status: 'confirmed',
              ui_status: 'confirmed',
              is_overdue: url.includes('filter_type=overdue'),
              overdue_kind: 'UNFINISHED_ONBOARD',
              gps_service_km: 42,
              paymentType: 'invoice',
              cashAmount: 0,
              flightInfo: '',
              route_vi: 'Đào Tấn -> KCN Thăng Long',
              route_ja: 'Đào Tấn -> KCN Thăng Long',
              route_en: 'Đào Tấn -> KCN Thăng Long',
              mapsUrl: '',
              mailSent: true
            }
          ]
        })
      }
      if (url.includes('/dispatch/matrix')) {
        const mode = url.includes('mode=customer_account')
          ? 'customer_account'
          : url.includes('mode=customer')
            ? 'customer'
            : url.includes('mode=driver')
              ? 'driver'
              : 'vehicle'
        const cells = [
          { date: '2026-12-22', state: 'GREEN', monthlyOff: false, trips: [] },
          { date: '2026-12-23', state: 'EMPTY', monthlyOff: false, trips: [] },
          { date: '2026-12-24', state: 'EMPTY', monthlyOff: false, trips: [] }
        ]
        if (mode === 'customer_account') {
          const trangTrips = [{
            id: 'BK-TRANG-1',
            bookingNo: 'BK-2612-88',
            passenger: 'Lê Thu Trang',
            type: 'spot',
            status: 'confirmed',
            colorState: 'green',
            mailSent: true,
            start: '08:30',
            end: '11:30',
            driverName: 'Phùng Văn Đạt',
            vehiclePlate: '30K-123.45'
          }]
          return jsonOk({
            mode,
            kpi: {
              active_trips: 3,
              confirmed_count: 2,
              draft_count: 1,
              need_sub_count: 0,
              pending_corp_count: 0,
              monthly_off_count: 0,
              over_km_today: 0,
              overdue_count: 0
            },
            dates: ['2026-12-22', '2026-12-23', '2026-12-24'],
            total: 4,
            rows: [
              {
                id: 'U-M01',
                branch: 'HN',
                name: 'Phạm Thu Hà',
                accountRole: 'R03',
                accountStatus: 'active',
                dept: 'Hành chính Nhân sự',
                phone: '0908889999',
                customerProfileId: 'CUS-01',
                customer_name: 'Sakura Electronics VN',
                customerCode: 'SAKURA',
                profileType: 'corp',
                rentalModel: 'shared',
                groupKey: 'CUS-01',
                groupAccountCount: 3,
                groupIndex: 1,
                groupTripCount: 2,
                monthTripCount: 0,
                cells
              },
              {
                id: 'U-TRANG01',
                branch: 'HN',
                name: 'Lê Thu Trang',
                accountRole: 'R04',
                accountStatus: 'active',
                dept: 'Phòng Kỹ thuật',
                phone: '0905112233',
                customerProfileId: 'CUS-01',
                customer_name: 'Sakura Electronics VN',
                customerCode: 'SAKURA',
                profileType: 'corp',
                rentalModel: 'shared',
                groupKey: 'CUS-01',
                groupAccountCount: 3,
                groupIndex: 2,
                groupTripCount: 2,
                monthTripCount: 1,
                cells: [
                  { date: '2026-12-22', state: 'GREEN', monthlyOff: false, trips: trangTrips },
                  { date: '2026-12-23', state: 'EMPTY', monthlyOff: false, trips: [] },
                  { date: '2026-12-24', state: 'EMPTY', monthlyOff: false, trips: [] }
                ]
              },
              {
                id: 'U-C01',
                branch: 'HN',
                name: 'Tanaka Kenji',
                accountRole: 'R04',
                accountStatus: 'active',
                dept: 'Ban Giám đốc',
                phone: '0901234567',
                customerProfileId: 'CUS-01',
                customer_name: 'Sakura Electronics VN',
                customerCode: 'SAKURA',
                profileType: 'corp',
                rentalModel: 'fixed',
                pairedVehicleId: 'V01',
                pairedDriverId: 'DRV-01',
                pairedPlate: '30K-123.45',
                pairedDriver: 'Phùng Văn Đạt',
                groupKey: 'CUS-01',
                groupAccountCount: 3,
                groupIndex: 3,
                groupTripCount: 2,
                monthTripCount: 1,
                cells
              },
              {
                id: 'U-CN01',
                branch: 'HN',
                name: 'Sato Ken',
                accountRole: 'R03',
                accountStatus: 'active',
                dept: 'Quản lý Nhà máy',
                phone: '0909991111',
                customerProfileId: 'CUS-02',
                customer_name: 'Canon Thăng Long',
                customerCode: 'CANON',
                profileType: 'corp',
                rentalModel: 'spot',
                groupKey: 'CUS-02',
                groupAccountCount: 1,
                groupIndex: 1,
                groupTripCount: 0,
                monthTripCount: 0,
                cells
              }
            ]
          })
        }
        const rowByMode = mode === 'customer'
          ? {
              id: 'CUS-01',
              branch: 'HN',
              name: 'Sakura Electronics VN',
              customer_name: 'Sakura Electronics VN',
              code: 'SAKURA',
              profileType: 'corp',
              rentalModel: 'fixed',
              pairedVehicleId: 'V01',
              pairedDriverId: 'DRV-01',
              pairedPlate: '30K-123.45',
              pairedDriver: 'Phùng Văn Đạt',
              cells
            }
          : mode === 'driver'
            ? {
                id: 'DRV-01',
                branch: 'HN',
                name: 'Phùng Văn Đạt',
                license: 'D',
                defaultVehicleId: 'V01',
                defaultPlate: '30K-123.45',
                checked_in_today: true,
                checkin_time_today: '07:15',
                cells
              }
            : {
                id: 'V01',
                branch: 'HN',
                plate: '30K-123.45',
                model: 'Toyota Sedona',
                minLicense: 'B2',
                pairedDriverId: 'DRV-01',
                pairedDriver: 'Phùng Văn Đạt',
                cells
              }
        return jsonOk({
          mode,
          kpi: {
            active_trips: 3,
            confirmed_count: 2,
            draft_count: 1,
            need_sub_count: 0,
            pending_corp_count: 0,
            monthly_off_count: 0,
            over_km_today: 0,
            overdue_count: 0
          },
          dates: ['2026-12-22', '2026-12-23', '2026-12-24'],
          total: 1,
          rows: [rowByMode]
        })
      }
      if (url.includes('/dispatch/available-vehicles-matrix')) {
        const isMonth = url.includes('view_scale=month')
        const rowId = vehRowVariant === 'A' ? 'V01' : 'V99'
        return jsonOk({
          dates: isMonth ? ['2026-12-22', '2026-12-23', '2026-12-24'] : ['2026-12-22'],
          summary: {
            total_available_vehicles: 1,
            free_on_start_date_count: 1,
            checked_in_count: 1,
            not_checked_in_count: 0
          },
          total: 1,
          items: [
            {
              id: rowId,
              vehicle_id: rowId,
              plate_no: rowId === 'V01' ? '30K-123.45' : '29A-999.99',
              model_name: 'Toyota Sedona',
              seats: 7,
              min_license: 'B2',
              branch: 'HN',
              gps_lat: 21.031,
              gps_lng: 105.812,
              gps_address: 'Ba Đình, Hà Nội',
              inspection_expiry_date: '2027-06-01',
              inspection_status: 'OK',
              paired_driver_id: 'DRV-01',
              paired_driver_name: 'Phùng Văn Đạt',
              paired_driver_phone: '0985181903',
              paired_driver_license: 'D',
              paired_driver_langs: ['VI', 'JA'],
              drv_on_leave: false,
              has_mo_pool: false,
              focus_state: 'FREE',
              checked_in: true,
              checkin_time: '07:10:00',
              is_free_on_start_date: true,
              free_days_count: 3,
              partial_free_days_count: 0,
              total_available_days: 3,
              cells: isMonth
                ? [
                    { date: '2026-12-22', state: 'FREE', is_free: true, trip_count: 0, busy_slots: [], trips: [] },
                    { date: '2026-12-23', state: 'FREE', is_free: true, trip_count: 0, busy_slots: [], trips: [] },
                    { date: '2026-12-24', state: 'FREE', is_free: true, trip_count: 0, busy_slots: [], trips: [] }
                  ]
                : [
                    { date: '2026-12-22', state: 'FREE', is_free: true, trip_count: 0, busy_slots: [], trips: [] }
                  ]
            }
          ]
        })
      }
      if (url.includes('/dispatch/available-drivers-matrix')) {
        return jsonOk({
          dates: ['2026-12-22'],
          summary: {
            total_available_drivers: 1,
            free_on_start_date_count: 1,
            checked_in_count: 1,
            not_checked_in_count: 0
          },
          total: 1,
          items: [
            {
              id: 'DRV-01',
              driver_id: 'DRV-01',
              name: 'Phùng Văn Đạt',
              phone: '0985181903',
              email: 'dat@nori-car.vn',
              license_class: 'D',
              langs: ['VI', 'JA'],
              branch: 'HN',
              default_vehicle_id: 'V01',
              default_plate: '30K-123.45',
              vehicle_model: 'Toyota Sedona',
              gps_lat: 21.031,
              gps_lng: 105.812,
              gps_address: 'Đào Tấn, Ba Đình',
              vehicle_gps_lat: 21.031,
              vehicle_gps_lng: 105.812,
              vehicle_gps_address: 'Đào Tấn, Ba Đình',
              checked_in: true,
              checkin_date: '2026-12-22',
              checkin_time: '07:10:00',
              is_free_on_start_date: true,
              free_days_count: 1,
              partial_free_days_count: 0,
              total_available_days: 1,
              cells: [{ date: '2026-12-22', state: 'FREE', is_free: true, checked_in: true, checkin_time: '07:10', trip_count: 0, busy_slots: [], trips: [] }]
            }
          ]
        })
      }
      if (url.includes('/check-ins')) {
        return jsonOk({
          summary: {
            total_drivers: 5,
            checked_in_count: 4,
            not_checked_in_count: 1,
            scheduled_today_count: 3,
            scheduled_not_checked_in_count: 1,
            far_from_vehicle_count: 0
          },
          roster: [
            {
              driver_id: 'DRV-02',
              driver_name: 'Nguyễn Văn Hùng',
              driver_phone: '0912345002',
              branch: 'HN',
              license_class: 'D',
              default_plate: '29LD-321.10',
              gps_lat: 21.03,
              gps_lng: 105.81,
              gps_address: 'Linh Lang',
              on_leave: false,
              has_trip_today: true,
              trip_count_today: 1,
              first_trip_time: '07:30',
              first_booking_no: 'BK-2612-02',
              first_route: 'Linh Lang -> KCN Thăng Long',
              checked_in: false,
              checkin: null
            }
          ],
          history: { items: [], total: 0 }
        })
      }
      if (url.includes('/calendar-schedules')) {
        return jsonOk({
          total: 1,
          items: [
            {
              id: 'CAL-01',
              owner_account_id: 'U-AP01',
              customer_profile_id: 'CUS-01',
              company_name: 'Sakura Electronics VN',
              contract_id: 'C02',
              assigned_driver_id: 'DRV-01',
              assigned_driver_name: 'Phùng Văn Đạt',
              assigned_driver_phone: '0985181903',
              assigned_vehicle_id: 'V01',
              plate_no: '30K-123.45',
              vehicle_model: 'Toyota Sedona',
              passenger_name: 'Mr. Tanaka',
              passenger_phone: '0908889999',
              dept_name: 'GA',
              schedule_date: '2026-12-23',
              start_time: '08:30',
              end_time: '16:30',
              title: 'Khảo sát nhà máy Bắc Ninh',
              route_text: 'Lotte Center -> KCN VSIP Bắc Ninh',
              maps_url: 'https://maps.google.com/?q=VSIP+Bac+Ninh',
              note: '',
              color_tag: 'EMERALD',
              repeat_group_id: '',
              status: 'PLANNED'
            }
          ]
        })
      }
      if (url.includes('/dispatch/form-options')) {
        return jsonOk({
          corp_profiles: [{ id: 'CUS-01', code: 'SAKURA', name: 'Sakura Electronics VN', type: 'corp', primaryUserId: 'U-AP01' }],
          ind_profiles: [],
          corp_members: [],
          available_drivers: [{ id: 'DRV-01', name: 'Phùng Văn Đạt', license: 'D', langs: ['VI', 'JA'], branch: 'HN', defaultVeh: 'V01', defaultPlate: '30K-123.45', hasConflict: false }],
          available_vehicles: [{ id: 'V01', plate: '30K-123.45', model: 'Toyota Sedona', seats: 7, minLicense: 'B2', branch: 'HN', hasMonthlyOff: false, hasConflict: false }],
          passenger_conflict: null
        })
      }
      if (url.includes('/dispatch/select-options')) {
        if (url.includes('kind=customer')) {
          const item = { id: 'CUS-01', code: 'SAKURA', name: 'Sakura Electronics VN', type: 'corp', primaryUserId: 'U-AP01' }
          return jsonOk({ items: [item], total: 1, pinned: url.includes('PROF%3ACUS-01') ? item : null })
        }
        if (url.includes('kind=member')) {
          const member = {
            id: 'U-TRANG01',
            name: 'Lê Thu Trang',
            phone: '0905112233',
            dept_vi: 'Phòng Kỹ thuật',
            dept_ja: '技術部',
            dept_en: 'Engineering',
            companyCode: 'SAKURA',
            customerProfileId: 'CUS-01'
          }
          return jsonOk({ items: [member], total: 1, pinned: url.includes('U-TRANG01') ? member : null })
        }
        return jsonOk({ items: [], total: 0, pinned: null })
      }
      return jsonOk({})
    })

    const wrapper = mount(DispatchPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    // 1. KPI Strip toggle + Overdue EOD Reconcile Modal
    expect(wrapper.find('[data-testid="kpi_active_trips"]').text()).toBe('3')
    await wrapper.find('[data-testid="btn_toggle_dispatch_kpis"]').trigger('click')
    expect(wrapper.find('.nr-stat-strip').exists()).toBe(true)

    expect(wrapper.find('[data-testid="banner_overdue_eod"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_open_overdue_modal"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_overdue_reconcile"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_batch_reconcile_eod"]').trigger('click')
    await flushPromises()
    expect(postedUrls.some(u => u.includes('/dispatch/reconcile-overdue'))).toBe(true)

    // 2. Unified 30-Day Matrix tab (select: Vehicle / Driver / Customer / Customer Account — without slow 'all' option)
    await wrapper.find('[data-testid="tab_matrix_30d"]').trigger('click')
    await flushPromises()
    const matrixScopeSel = wrapper.find('[data-testid="sel_matrix_scope"]')
    expect((matrixScopeSel.element as HTMLSelectElement).value).toBe('mat_veh')
    expect(matrixScopeSel.find('option[value="all"]').exists()).toBe(false)
    expect(wrapper.text()).toContain('30K-123.45')

    // Test 2-click range selection bar on default 'mat_veh'
    const vehMatD1 = wrapper.find('[data-testid="cell_mat_mat_veh_V01_2026-12-22"]')
    await vehMatD1.trigger('mousedown', { button: 0 })
    window.dispatchEvent(new MouseEvent('mouseup'))
    await flushPromises()
    expect(wrapper.find('[data-testid="bar_matrix_range_selection"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_confirm_matrix_range"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_dispatch_form"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_disp_cancel"]').trigger('click')
    await flushPromises()

    // Switch 30-day select to 'mat_cus' and drag across 3 days on the Customer row -> opens prefilled booking form!
    await wrapper.find('[data-testid="sel_matrix_scope"]').setValue('mat_cus')
    await flushPromises()
    const cusD1 = wrapper.find('[data-testid="cell_mat_mat_cus_CUS-01_2026-12-22"]')
    const cusD3 = wrapper.find('[data-testid="cell_mat_mat_cus_CUS-01_2026-12-24"]')
    expect(cusD1.exists()).toBe(true)
    expect(cusD3.exists()).toBe(true)
    await cusD1.trigger('mousedown', { button: 0 })
    await cusD3.trigger('mouseenter')
    window.dispatchEvent(new MouseEvent('mouseup'))
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_dispatch_form"]').exists()).toBe(true)
    expect((wrapper.find('[data-testid="inp_disp_passenger"]').element as HTMLInputElement).value).toBe('Sakura Electronics VN')
    await wrapper.find('[data-testid="btn_disp_cancel"]').trigger('click')
    await flushPromises()

    // Switch 30-day select to 'mat_acc' (By Customer Account grouped vertically by parent customer)
    await wrapper.find('[data-testid="sel_matrix_scope"]').setValue('mat_acc')
    await flushPromises()
    expect(wrapper.find('[data-testid="row_mat_cus_group_CUS-01"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="row_mat_cus_group_CUS-02"]').exists()).toBe(true)
    // Verify DOM order stacks SAKURA group header -> 3 SAKURA accounts contiguously -> CANON group header -> CANON account
    const matTrTestIds = wrapper
      .findAll('[data-testid="tbl_dispatch_board"] tbody tr')
      .map(tr => tr.attributes('data-testid') || '')
    expect(matTrTestIds).toEqual([
      'row_mat_cus_group_CUS-01',
      'row_mat_mat_acc_U-M01',
      'row_mat_mat_acc_U-TRANG01',
      'row_mat_mat_acc_U-C01',
      'row_mat_cus_group_CUS-02',
      'row_mat_mat_acc_U-CN01'
    ])
    // Dragging across Lê Thu Trang's row prefills both Customer (CUS-01) and User Account (U-TRANG01 / Lê Thu Trang)
    const trangD1 = wrapper.find('[data-testid="cell_mat_mat_acc_U-TRANG01_2026-12-22"]')
    const trangD3 = wrapper.find('[data-testid="cell_mat_mat_acc_U-TRANG01_2026-12-24"]')
    await trangD1.trigger('mousedown', { button: 0 })
    await trangD3.trigger('mouseenter')
    window.dispatchEvent(new MouseEvent('mouseup'))
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_dispatch_form"]').exists()).toBe(true)
    expect((wrapper.find('[data-testid="inp_disp_passenger"]').element as HTMLInputElement).value).toBe('Lê Thu Trang')
    expect(wrapper.find('[data-testid="sel_disp_user"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_disp_cancel"]').trigger('click')
    await flushPromises()

    // 3. Unified Available Vehicles & Drivers tab (2 select options + conditional filter visibility)
    await wrapper.find('[data-testid="tab_avail_vehicles"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="filter_unified_availability"]').exists()).toBe(true)
    expect((wrapper.find('[data-testid="sel_avail_target"]').element as HTMLSelectElement).value).toBe('veh')
    expect(wrapper.find('[data-testid="section_avail_vehicles"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="section_avail_drivers_30d"]').exists()).toBe(false)
    // In Vehicles + Day mode: Min Seats & Time Range are shown; Driver License & Check-in filters are hidden
    expect(wrapper.find('[data-testid="sel_avail_seats"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="inp_avail_start"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sel_avail_drv_license"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="sel_avail_drv_checkin"]').exists()).toBe(false)

    // Pin cell 09h (single click: mousedown + window mouseup)
    const hr9 = wrapper.find('[data-testid="cell_avail_veh_hr_V01_9"]')
    expect(hr9.exists()).toBe(true)
    await hr9.trigger('mousedown', { button: 0 })
    window.dispatchEvent(new MouseEvent('mouseup'))
    await flushPromises()
    expect(wrapper.find('[data-testid="bar_avail_range_selection"]').exists()).toBe(true)

    // Reload rows with a different vehicle via seat filter -> stale pinned range must auto-clear
    vehRowVariant = 'B'
    await wrapper.find('[data-testid="sel_avail_seats"]').setValue('4')
    await flushPromises()
    expect(wrapper.find('[data-testid="bar_avail_range_selection"]').exists()).toBe(false)

    // Restore V01 and switch to Month (30-Day Grid) mode -> Hourly time inputs auto-hide!
    vehRowVariant = 'A'
    await wrapper.find('[data-testid="btn_avail_scale_month"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="tbl_avail_vehicles_30d"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="inp_avail_start"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="inp_avail_end"]').exists()).toBe(false)

    const d1 = wrapper.find('[data-testid="cell_avail_veh_V01_2026-12-22"]')
    const d3 = wrapper.find('[data-testid="cell_avail_veh_V01_2026-12-24"]')
    await d1.trigger('mousedown', { button: 0 })
    await d3.trigger('mouseenter')
    window.dispatchEvent(new MouseEvent('mouseup'))
    await flushPromises()

    // Booking modal opens with prefilled 3-day range!
    expect(wrapper.find('[data-testid="dlg_dispatch_form"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_disp_cancel"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_dispatch_form"]').exists()).toBe(false)

    // 4. Filter unified availability select to 'drv' (Drivers only) -> Min Seats hides, Driver License & Check-in show!
    await wrapper.find('[data-testid="sel_avail_target"]').setValue('drv')
    await flushPromises()
    expect(wrapper.find('[data-testid="section_avail_vehicles"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="section_avail_drivers_30d"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sel_avail_seats"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="sel_avail_drv_license"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sel_avail_drv_checkin"]').exists()).toBe(true)
    await wrapper.find('[data-testid="cell_avail_drv_info_DRV-01"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_avail_driver_phone"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="lbl_inspected_driver_phone"]').text()).toContain('0985181903')
    await wrapper.find('[data-testid="btn_dispatch_inspected_driver"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_dispatch_form"]').exists()).toBe(true)
    await wrapper.find('[data-testid="btn_disp_cancel"]').trigger('click')
    await flushPromises()

    // 5. Check-Ins & Customer Calendar tabs -> 1-click convert to dispatch
    await wrapper.find('[data-testid="tab_driver_checkins"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="tbl_checkin_roster"]').text()).toContain('Nguyễn Văn Hùng')

    await wrapper.find('[data-testid="tab_customer_calendars"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="tbl_customer_calendars"]').text()).toContain('Khảo sát nhà máy Bắc Ninh')
    await wrapper.find('[data-testid="btn_convert_cal_CAL-01"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="dlg_dispatch_form"]').exists()).toBe(true)
    expect((wrapper.find('[data-testid="inp_disp_passenger"]').element as HTMLInputElement).value).toBe('Mr. Tanaka')

    wrapper.unmount()
  })

  it('NoriMapPickerModal coordinates slot bar, search toolbar, mode switching, and route update emission', async () => {
    vi.spyOn(globalThis, 'fetch').mockResolvedValue(jsonOk({}))
    const nori = useNori()
    const wrapper = mount(NoriMapPickerModal, {
      attachTo: document.body,
      props: {
        open: true,
        routeValue: 'Lotte Center Hà Nội -> KCN Thăng Long',
        bi: nori.bi
      }
    })
    await flushPromises()

    const dialog = document.body.querySelector('[data-testid="dlg_map_picker"]')
    expect(dialog).not.toBeNull()

    const gmapModeBtn = document.body.querySelector('[data-testid="tab_map_mode"] button[data-mode="gmap"]') as HTMLButtonElement | null
    expect(gmapModeBtn).not.toBeNull()
    gmapModeBtn!.click()
    await flushPromises()
    expect(document.body.querySelector('iframe[title="Google Maps"]')).not.toBeNull()

    const confirmBtn = document.body.querySelector('[data-testid="btn_map_confirm"]') as HTMLButtonElement | null
    expect(confirmBtn).not.toBeNull()
    confirmBtn!.click()
    await flushPromises()

    expect(wrapper.emitted('updateRoute')?.length).toBe(1)
    expect(wrapper.emitted('close')?.length).toBe(1)
    wrapper.unmount()
  })

  it('ChatPage integrates ChatRoomSidebar, ChatQuickPromptPopover, ChatComposerBar, and ChatImageLightboxModal', async () => {
    let sentBody: Record<string, unknown> | null = null
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = String(input)
      if (url.includes('/chat/rooms/RM-01/messages') && init?.method === 'POST') {
        sentBody = JSON.parse(String(init.body || '{}'))
        return jsonOk({
          id: 'MSG-NEW-1',
          room_id: 'RM-01',
          sender_role: 'ADMIN',
          sender_name: 'Admin NORI',
          is_own_message: true,
          orig_lang: 'vi',
          orig_text: String(sentBody?.text || ''),
          display_text: String(sentBody?.text || ''),
          translations: { vi: String(sentBody?.text || '') },
          time: '11:45',
          created_at: '2026-12-22T04:45:00Z'
        })
      }
      if (url.includes('/chat/rooms/RM-01/messages')) {
        return jsonOk([
          {
            id: 'MSG-IMG-1',
            room_id: 'RM-01',
            sender_role: 'DRV',
            sender_name: 'Đạt',
            is_own_message: false,
            orig_lang: 'vi',
            orig_text: '📷 Đã gửi ảnh: pickup.jpg',
            display_text: '📷 Đã gửi ảnh: pickup.jpg',
            translations: { vi: '📷 Đã gửi ảnh: pickup.jpg' },
            attachment: {
              id: 'ATT-IMG-1',
              file_name: 'pickup.jpg',
              file_ext: 'jpg',
              content_type: 'image/jpeg',
              category: 'IMAGE',
              size_bytes: 120000,
              storage_backend: 'S3',
              s3_key: 'chat/pickup.jpg',
              download_path: '/chat/attachments/ATT-IMG-1/download',
              preview_path: '/chat/attachments/ATT-IMG-1/preview',
              is_heic: false,
              is_expired_deleted: false,
              expires_at: '2027-02-22T00:00:00Z'
            },
            time: '10:00',
            created_at: '2026-12-22T03:00:00Z'
          }
        ])
      }
      if (url.includes('/chat/rooms')) {
        return jsonOk({
          total: 1,
          items: [
            {
              id: 'RM-01',
              room_type: 'TRIP_GROUP',
              booking_no: 'BK-2612-01',
              perspective_title: 'Morita & Đạt',
              title_vi: 'BK-2612-01 · Morita & Đạt',
              title_ja: 'BK-2612-01 · Morita & Đạt',
              title_en: 'BK-2612-01 · Morita & Đạt',
              sub_vi: '30K-123.45',
              sub_ja: '30K-123.45',
              sub_en: '30K-123.45',
              customer_label: 'Morita',
              driver_label: 'Đạt',
              unread_count: 0,
              last_message_vi: 'pickup.jpg',
              last_message_ja: 'pickup.jpg',
              last_message_en: 'pickup.jpg',
              last_message_time: '10:00'
            }
          ]
        })
      }
      return jsonOk({})
    })

    const wrapper = mount(ChatPage, {
      attachTo: document.body,
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    // Open Quick Prompt Popover, pick first prompt, and send
    await wrapper.find('[data-testid="sel_admin_quick_prompt"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="menu_admin_quick_prompt"]').exists()).toBe(true)
    const firstPromptBtn = wrapper.findAll('[data-testid="menu_admin_quick_prompt"] .max-h-\\[260px\\] button')[0]
    expect(firstPromptBtn).toBeDefined()
    await firstPromptBtn!.trigger('click')
    await flushPromises()

    const chatInput = wrapper.find('[data-testid="inp_admin_chat_text"]').element as HTMLInputElement
    expect(chatInput.value.length).toBeGreaterThan(5)
    await wrapper.find('form').trigger('submit')
    await flushPromises()
    expect(sentBody).not.toBeNull()
    expect(chatInput.value).toBe('')

    // Open in-app image lightbox and close
    await wrapper.find('[data-testid="btn_preview_img_ATT-IMG-1"]').trigger('click')
    await flushPromises()
    expect(document.body.querySelector('[data-testid="dlg_admin_chat_lightbox"]')).not.toBeNull()
    ;(document.body.querySelector('[data-testid="btn_admin_lightbox_close"]') as HTMLButtonElement).click()
    await flushPromises()
    expect(document.body.querySelector('[data-testid="dlg_admin_chat_lightbox"]')).toBeNull()

    wrapper.unmount()
  })

  it('DriversPage and AppVersionsPage coordinate extracted form and leave modals cleanly', async () => {
    let createdDriverPayload: Record<string, unknown> | null = null
    let avatarUploadBody: unknown = null
    const mockS3AvatarLink = '/api/v1/drivers/avatars/DRVAV-550e8400-e29b-41d4-a716-446655440000.png'
    const sampleTinyPngDataUrl =
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Z0ioAAAAASUVORK5CYII='
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = String(input)
      if (url.includes('/drivers/avatar-upload') && init?.method === 'POST') {
        avatarUploadBody = init.body
        return jsonOk({
          avatar_url: mockS3AvatarLink,
          avatar_path: mockS3AvatarLink,
          file_name: 'DRVAV-550e8400-e29b-41d4-a716-446655440000.png',
          s3_uri: 's3://nori-chat-files/driver-avatars/DRVAV-550e8400-e29b-41d4-a716-446655440000.png',
          s3_bucket: 'nori-chat-files',
          s3_key: 'driver-avatars/DRVAV-550e8400-e29b-41d4-a716-446655440000.png',
          storage_backend: 'S3',
          content_type: 'image/png',
          size_bytes: 2048
        })
      }
      if (url.includes('/drivers') && init?.method === 'POST') {
        createdDriverPayload = JSON.parse(String(init.body || '{}'))
        return jsonOk({ id: 'DRV-NEW', ...createdDriverPayload })
      }
      if (url.includes('/branches')) {
        return jsonOk({
          items: [{ id: 'BR-HN', code: 'HN', name_vi: 'Hà Nội', name_ja: 'ハノイ', name_en: 'Hanoi', status: 'active' }]
        })
      }
      if (url.includes('/drivers/leaves')) {
        return jsonOk({ items: [], total: 0 })
      }
      if (url.includes('/drivers/DRV-01')) {
        return jsonOk({
          id: 'DRV-01',
          branch: 'HN',
          name: 'Phùng Văn Đạt',
          phone: '0985181903',
          email: 'dat@nori-car.vn',
          license: 'D',
          langs: ['VI', 'JA'],
          appLang: 'vi',
          defaultVeh: 'V01',
          default_vehicle_plate: '30K-123.45',
          leaves: [],
          upcoming_leaves: []
        })
      }
      if (url.includes('/drivers')) {
        return jsonOk({
          total: 1,
          items: [
            {
              id: 'DRV-01',
              branch: 'HN',
              name: 'Phùng Văn Đạt',
              phone: '0985181903',
              email: 'dat@nori-car.vn',
              license: 'D',
              langs: ['VI', 'JA'],
              appLang: 'vi',
              defaultVeh: 'V01',
              default_vehicle_plate: '30K-123.45',
              avatar_url: sampleTinyPngDataUrl,
              leaves: [],
              upcoming_leaves: []
            }
          ]
        })
      }
      if (url.includes('/app-versions')) {
        return jsonOk({
          total: 1,
          summary: {
            total_releases: 2,
            active_count: 2,
            force_update_count: 0,
            customer_latest_android: '1.0.2',
            customer_latest_ios: '1.0.2',
            driver_latest_android: '1.0.2',
            driver_latest_ios: '1.0.2'
          },
          items: [
            {
              id: 'VER-01',
              app_code: 'CUSTOMER',
              platform: 'ANDROID',
              version_name: '1.0.2',
              build_number: 11,
              min_supported_version: '1.0.0',
              force_update: false,
              status: 'active',
              package_type: 'APK',
              bundle_id: 'vn.nori.booking.customer',
              file_name: 'nori-customer-v1.0.2.apk',
              file_size_bytes: 24500000,
              checksum_sha256: 'abcdef1234567890',
              download_url: '/releases/nori-customer-v1.0.2.apk',
              ota_manifest_url: '',
              store_url: '',
              release_notes_vi: 'Cập nhật preview ảnh chat',
              release_notes_ja: '',
              release_notes_en: '',
              released_by: 'Admin',
              released_at: '2026-12-22 10:00:00'
            }
          ]
        })
      }
      return jsonOk({ items: [], total: 0 })
    })

    const nuxtLinkStub = { NuxtLink: { props: ['to'], template: '<a :href="typeof to === \'string\' ? to : \'\'"><slot /></a>' } }

    // Test DriversPage + dedicated DriverFormPage + DriverLeavesPage
    mockRouteState.path = '/drivers'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/drivers'
    const drvWrapper = mount(DriversPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(drvWrapper.find('[data-testid="tbl_drivers"]').text()).toContain('Phùng Văn Đạt')
    expect(drvWrapper.find('[data-testid="thumb_driver_avatar_DRV-01"] img').attributes('src')).toBe(sampleTinyPngDataUrl)
    expect(drvWrapper.find('[data-testid="btn_add_driver"]').attributes('href')).toBe('/drivers/form')
    expect(drvWrapper.find('[data-testid="btn_leave_driver_DRV-01"]').attributes('href')).toContain('/drivers/leaves?id=DRV-01')
    drvWrapper.unmount()

    mockRouteState.path = '/drivers/form'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/drivers/form'
    const drvFormWrapper = mount(DriverFormPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(drvFormWrapper.find('[data-testid="dlg_driver_form"]').exists()).toBe(true)
    expect(drvFormWrapper.find('[data-testid="box_drv_avatar_upload"]').exists()).toBe(true)

    // Upload a PNG ID portrait file and verify preview + POST payload
    const pngBytes = Uint8Array.from([
      137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
      0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0,
      10, 73, 68, 65, 84, 120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180,
      0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130
    ])
    const fileInput = drvFormWrapper.find('[data-testid="inp_drv_avatar_file"]')
    const mockFile = new File([pngBytes], 'driver-id-3x4.png', { type: 'image/png' })
    Object.defineProperty(fileInput.element, 'files', {
      value: [mockFile],
      configurable: true
    })
    await fileInput.trigger('change')
    await new Promise((r) => setTimeout(r, 30))
    await flushPromises()
    expect(avatarUploadBody instanceof FormData).toBe(true)
    const previewImg = drvFormWrapper.find('[data-testid="preview_drv_avatar"] img')
    expect(previewImg.exists()).toBe(true)
    expect(previewImg.attributes('src')).toContain('/drivers/avatars/DRVAV-550e8400-e29b-41d4-a716-446655440000.png')
    expect(drvFormWrapper.find('[data-testid="lbl_drv_avatar_s3_link"]').exists()).toBe(true)
    expect(drvFormWrapper.find('[data-testid="btn_clear_drv_avatar"]').exists()).toBe(true)

    await drvFormWrapper.find('[data-testid="inp_drv_name"]').setValue('Trần Quốc Bảo')
    await drvFormWrapper.find('[data-testid="inp_drv_phone"]').setValue('0918223344')
    await drvFormWrapper.find('[data-testid="inp_drv_email"]').setValue('bao.tran@nori-car.vn')
    await drvFormWrapper.find('[data-testid="btn_gen_drv_pw"]').trigger('click')
    expect(((drvFormWrapper.find('[data-testid="inp_drv_password"]').element as HTMLInputElement).value).length).toBeGreaterThanOrEqual(8)
    await drvFormWrapper.find('[data-testid="btn_drv_save"]').trigger('click')
    await flushPromises()
    expect(createdDriverPayload).not.toBeNull()
    expect(createdDriverPayload?.['avatar_url']).toBe(mockS3AvatarLink)
    drvFormWrapper.unmount()

    mockRouteState.path = '/drivers/leaves'
    mockRouteState.query = { id: 'DRV-01' }
    mockRouteState.fullPath = '/drivers/leaves?id=DRV-01'
    const drvLeavesWrapper = mount(DriverLeavesPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(drvLeavesWrapper.find('[data-testid="dlg_leave_schedule"]').exists()).toBe(true)
    expect(drvLeavesWrapper.find('[data-testid="lbl_leave_driver_info"]').text()).toContain('Phùng Văn Đạt')
    drvLeavesWrapper.unmount()

    // Test BranchesPage + dedicated BranchFormPage
    mockRouteState.path = '/branches'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/branches'
    const brWrapper = mount(BranchesPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(brWrapper.find('[data-testid="btn_add_branch"]').attributes('href')).toBe('/branches/form')
    brWrapper.unmount()

    mockRouteState.path = '/branches/form'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/branches/form'
    const brFormWrapper = mount(BranchFormPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(brFormWrapper.find('[data-testid="dlg_branch_form"]').exists()).toBe(true)
    await brFormWrapper.find('[data-testid="btn_br_save"]').trigger('click')
    expect(brFormWrapper.find('.field-error').exists()).toBe(true)
    brFormWrapper.unmount()

    // Test AppVersionsPage + dedicated AppVersionFormPage
    mockRouteState.path = '/app-versions'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/app-versions'
    const verWrapper = mount(AppVersionsPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(verWrapper.find('[data-testid="kpi_ver_total"]').text()).toBe('2')
    expect(verWrapper.find('[data-testid="tbl_app_versions"]').text()).toContain('v1.0.2')
    expect(verWrapper.find('[data-testid="btn_add_app_version"]').attributes('href')).toBe('/app-versions/form')
    verWrapper.unmount()

    mockRouteState.path = '/app-versions/form'
    mockRouteState.query = {}
    mockRouteState.fullPath = '/app-versions/form'
    const verFormWrapper = mount(AppVersionFormPage, { global: { stubs: nuxtLinkStub } })
    await flushPromises()
    expect(verFormWrapper.find('[data-testid="dlg_app_version_form"]').exists()).toBe(true)
    await verFormWrapper.find('[data-testid="sel_form_platform"]').setValue('IOS')
    await verFormWrapper.find('[data-testid="inp_form_version_name"]').setValue('bad-ver')
    await verFormWrapper.find('[data-testid="btn_save_app_version"]').trigger('click')
    expect(verFormWrapper.find('.field-error').exists()).toBe(true)
    verFormWrapper.unmount()
  })
})
