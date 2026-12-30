import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import DispatchBookingFormModal from '~/components/dispatch/DispatchBookingFormModal.vue'
import DispatchDailyAndDraftTables from '~/components/dispatch/DispatchDailyAndDraftTables.vue'
import DispatchMatrix30dTable from '~/components/dispatch/DispatchMatrix30dTable.vue'
import { useNori } from '~/composables/useNori'
import {
  computeSeriesDirtyFields,
  computeSeriesRangeCandidates,
  evaluateFormFixedPairSubstitution
} from '~/lib/dispatchSeriesHelpers'
import type { BookingDetailDto, BookingRowDto, DayColumnHeader, MatrixRowDto } from '~/types/dispatch'

describe('Pale-Yellow BU Substitute Highlighting & Google Calendar Series Batch Edit', () => {
  beforeEach(() => {
    const nori = useNori()
    nori.setLang('vi', true)
    nori.toasts.value = []
    vi.restoreAllMocks()
  })

  it('defines soft pale-yellow (#FEFCE8 / #FEF9C3 / #FDE047), equal day column widths, and strict top alignment CSS rules', () => {
    const css = readFileSync(resolve(__dirname, '../src/assets/css/globals.css'), 'utf8')
    expect(css).toMatch(/td\.nr-mat-cell-sub\s*\{\s*background:\s*#FEFCE8/)
    expect(css).toMatch(/\.nr-mat-trip-chip\.is-sub\s*\{[\s\S]*?background:\s*#FEF9C3[\s\S]*?border-color:\s*#FDE047/)
    expect(css).toMatch(/\.tbl tr\.row-sub-bu td\s*\{\s*background:\s*#FEFCE8/)
    expect(css).toMatch(/table\.tbl\.tbl-matrix\[data-equal-day-cols="true"\][\s\S]*?table-layout:\s*fixed/)
    expect(css).toMatch(/width:\s*168px\s*!important/)
    expect(css).toMatch(/td\.nr-mat-day-cell[\s\S]*?vertical-align:\s*top\s*!important/)
    expect(css).toMatch(/\.nr-mat-trip-chip\s*\{[\s\S]*?width:\s*100%/)
  })

  it('renders pale-yellow BU legend, .nr-mat-cell-sub cell, .is-sub chip, and change labels on DispatchMatrix30dTable', () => {
    const matrixDays: DayColumnHeader[] = [
      { iso: '2027-01-04', label: '01/04' },
      { iso: '2027-01-05', label: '01/05' }
    ]
    const matrixRows: MatrixRowDto[] = [
      {
        id: 'CP-01',
        rowKind: 'mat_cus',
        branch: 'HN',
        customer_name: 'SAKURA-VN',
        pairedVehicleId: 'V01',
        pairedDriverId: 'D01',
        cells: [
          {
            date: '2027-01-04',
            state: 'BOOKED',
            maint: null,
            leave: null,
            monthlyOff: false,
            trips: [
              {
                id: 'BK-101',
                bookingNo: 'CT-270104-01',
                passenger: 'Tanaka Kenji',
                accountId: 'U-SAKURA-01',
                accountName: 'Tanaka Kenji',
                accountRole: 'R04',
                accountDept: 'Phòng Kỹ thuật',
                accountPhone: '0903111222',
                customerCode: 'SAKURA-VN',
                customerName: 'Công ty Sakura Việt Nam',
                type: 'fixed',
                start: '08:00',
                end: '17:00',
                status: 'confirmed',
                tripStep: 'waiting',
                colorState: 'green',
                mailSent: false,
                driverName: 'Nguyễn Văn Hùng',
                vehiclePlate: '29LD-321.10'
              }
            ]
          },
          {
            date: '2027-01-05',
            state: 'SUB_ASSIGNED',
            maint: null,
            leave: null,
            monthlyOff: false,
            trips: [
              {
                id: 'BK-102',
                bookingNo: 'CT-270105-01',
                passenger: 'Tanaka Kenji',
                type: 'fixed',
                start: '08:00',
                end: '17:00',
                status: 'sub_assigned',
                tripStep: 'waiting',
                colorState: 'green',
                mailSent: false,
                driverName: 'Trần Quốc Bảo',
                vehiclePlate: '30H-999.88',
                isSubstituteBu: true,
                substituteKind: 'BOTH',
                fixedVehiclePlate: '29LD-321.10',
                fixedDriverName: 'Nguyễn Văn Hùng'
              }
            ]
          }
        ]
      }
    ]

    const wrapper = mount(DispatchMatrix30dTable, {
      props: {
        scope: 'mat_cus',
        matrixDays,
        matrixRows,
        filterDate: '2027-01-04'
      }
    })

    const legend = wrapper.find('[data-testid="legend_matrix_sub_bu"]')
    expect(legend.exists()).toBe(true)
    expect(legend.text()).toContain('Đổi Xe / Tài xế (BU)')

    expect(wrapper.find('table[data-equal-day-cols="true"]').exists()).toBe(true)
    expect(wrapper.findAll('td.nr-mat-day-cell').length).toBe(2)
    expect(wrapper.findAll('.nr-mat-trip-stack').length).toBe(2)

    const subCells = wrapper.findAll('td.nr-mat-cell-sub')
    expect(subCells.length).toBe(1)

    const subChips = wrapper.findAll('.nr-mat-trip-chip.is-sub')
    expect(subChips.length).toBe(1)
    expect(subChips[0]!.text()).toContain('🔄 Đổi Xe+TX')
    expect(subChips[0]!.attributes('title')).toContain('29LD-321.10 · Nguyễn Văn Hùng')

    // Verify expected time slot and full customer account details render inside 30-day matrix trip chips
    const timeTags = wrapper.findAll('[data-testid="tag_mat_trip_time"]')
    expect(timeTags.length).toBe(2)
    expect(timeTags[0]!.text()).toContain('08:00 – 17:00')

    const accTags = wrapper.findAll('[data-testid="tag_mat_trip_account"]')
    expect(accTags.length).toBe(2)
    expect(accTags[0]!.text()).toContain('Tanaka Kenji')
    expect(accTags[0]!.text()).toContain('SAKURA-VN')
    expect(accTags[0]!.text()).toContain('Phòng Kỹ thuật')
    expect(accTags[0]!.text()).toContain('0903111222')
  })

  it('renders pale-yellow .row-sub-bu row tint, badge_dispatch_sub_bu, and 🔄 Lái thay / 🔄 Xe BU tags on DispatchDailyAndDraftTables', () => {
    const dayRows: BookingRowDto[] = [
      {
        id: 'BK-201',
        bookingNo: 'CT-270105-01',
        branch: 'HN',
        type: 'fixed',
        isWalkIn: false,
        passenger: 'Tanaka Kenji',
        guestPhone: '',
        guestEmail: '',
        guestLang: 'vi',
        date: '2027-01-05',
        endDate: '2027-01-05',
        start: '08:00',
        end: '17:00',
        driverId: 'D02',
        driver_name: 'Trần Quốc Bảo',
        driver_on_leave: false,
        driverCheckedIn: true,
        driverCheckinTime: '07:15',
        vehicleId: 'V02',
        plate_no: '30H-999.88',
        vehicle_on_maint: false,
        is_multi_leg: false,
        is_monthly_off: false,
        colorState: 'green',
        status: 'SUB_ASSIGNED',
        ui_status: 'sub_assigned',
        trip_step: 'WAITING',
        is_substitute_bu: true,
        substitute_kind: 'BOTH',
        fixed_vehicle_id: 'V01',
        fixed_vehicle_plate: '29LD-321.10',
        fixed_driver_id: 'D01',
        fixed_driver_name: 'Nguyễn Văn Hùng',
        paymentType: 'invoice',
        cashAmount: 0,
        flightInfo: '',
        mailSent: false,
        route_vi: 'Đào Tấn → KCN Thăng Long',
        route_ja: 'Đào Tấn → KCN Thăng Long',
        route_en: 'Đào Tấn → KCN Thăng Long',
        mapsUrl: ''
      }
    ]

    const wrapper = mount(DispatchDailyAndDraftTables, {
      props: {
        mode: 'day',
        dayRows,
        draftRows: [],
        branchList: [{ id: 'HN', code: 'HN', name_vi: 'Hà Nội', name_ja: 'ハノイ', name_en: 'Hanoi', status: 'ACTIVE' }],
        sendingMailId: null
      }
    })

    expect(wrapper.find('tbody tr.row-sub-bu').exists()).toBe(true)
    const badge = wrapper.find('[data-testid="badge_dispatch_sub_bu"]')
    expect(badge.exists()).toBe(true)
    expect(badge.text()).toContain('Đổi Xe + TX (BU)')
    expect(wrapper.text()).toContain('Lái thay')
    expect(wrapper.text()).toContain('Xe BU')
  })

  it('evaluates FIXED contract BU substitution, computes dirty fields, and submits Google Calendar RANGE series-update from DispatchBookingFormModal', async () => {
    const sampleBooking: BookingDetailDto = {
      id: 'BK-501',
      booking_no: 'CT-270104-01',
      branch: 'HN',
      contract_id: 'C01',
      contract_code: 'HD-SAKURA-01',
      contract_model: 'FIXED',
      contract_start: '2027-01-01',
      contract_end: '2027-12-31',
      customer_profile_id: 'CP-01',
      customer_name: 'SAKURA-VN',
      requester_account_id: 'U-SAKURA-01',
      type: 'fixed',
      is_walk_in: false,
      passenger_name: 'Tanaka Kenji',
      guest_phone: '',
      guest_email: '',
      guest_lang: 'vi',
      start_date: '2027-01-04',
      end_date: '2027-01-04',
      start_time: '08:00',
      end_time: '17:00',
      driver_id: 'D01',
      vehicle_id: 'V01',
      is_substitute_bu: false,
      substitute_kind: '',
      fixed_vehicle_id: 'V01',
      fixed_vehicle_plate: '29LD-321.10',
      fixed_driver_id: 'D01',
      fixed_driver_name: 'Nguyễn Văn Hùng',
      color_state: 'green',
      status: 'confirmed',
      payment_type: 'invoice',
      cash_amount_vnd: 0,
      flight_info: '',
      route_vi: 'Đào Tấn → KCN Thăng Long',
      route_ja: 'Đào Tấn → KCN Thăng Long',
      route_en: 'Đào Tấn → KCN Thăng Long',
      maps_url: 'https://www.google.com/maps/dir/?api=1&origin=Dao+Tan&destination=KCN+Thang+Long&travelmode=driving'
    }

    // Pure helper checks
    expect(evaluateFormFixedPairSubstitution(sampleBooking, 'D01', 'V01').isSubstitute).toBe(false)
    expect(evaluateFormFixedPairSubstitution(sampleBooking, 'D02', 'V01').kind).toBe('DRIVER')
    expect(evaluateFormFixedPairSubstitution(sampleBooking, 'D01', 'V02').kind).toBe('VEHICLE')
    expect(evaluateFormFixedPairSubstitution(sampleBooking, 'D02', 'V02').kind).toBe('BOTH')

    const cands = computeSeriesRangeCandidates({
      rangeFrom: '2027-01-04',
      rangeTo: '2027-01-08',
      weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'],
      skipVnHolidays: false
    })
    expect(cands).toEqual(['2027-01-04', '2027-01-05', '2027-01-06', '2027-01-07', '2027-01-08'])

    const dirty = computeSeriesDirtyFields(
      {
        start: '08:00',
        end: '17:00',
        driverId: 'D01',
        vehicleId: 'V01',
        passenger: 'Tanaka Kenji',
        userId: 'U-SAKURA-01',
        route: 'A → B',
        mapsUrl: '',
        colorState: 'green',
        paymentType: 'invoice',
        cashAmount: ''
      },
      {
        start: '08:30',
        end: '17:00',
        driverId: 'D02',
        vehicleId: 'V01',
        passenger: 'Tanaka Kenji',
        userId: 'U-SAKURA-01',
        route: 'A → B',
        mapsUrl: '',
        colorState: 'green',
        paymentType: 'invoice',
        cashAmount: ''
      }
    )
    expect(dirty).toEqual(['time', 'driver'])

    let capturedSeriesBody: Record<string, unknown> | null = null
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url
      if (url.includes('/bookings/BK-501/series-update')) {
        capturedSeriesBody = JSON.parse(String(init?.body || '{}')) as Record<string, unknown>
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              anchor_id: 'BK-501',
              scope: 'RANGE',
              updated_count: 2,
              updated_dates: ['2027-01-04', '2027-01-06'],
              skipped_completed_dates: [],
              skipped_conflicts: []
            }
          }),
          { status: 200 }
        )
      }
      if (url.includes('/bookings/BK-501')) {
        return new Response(JSON.stringify({ ok: true, data: sampleBooking }), { status: 200 })
      }
      if (url.includes('/dispatch/select-options')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: { items: [], total: 0, page: 1, per_page: 30, has_more: false }
          }),
          { status: 200 }
        )
      }
      return new Response(
        JSON.stringify({
          ok: true,
          data: {
            corp_profiles: [{ id: 'CP-01', code: 'SAKURA-VN', name: 'SAKURA-VN', type: 'corp', primaryUserId: 'U-SAKURA-01' }],
            ind_profiles: [],
            corp_members: [
              {
                id: 'U-SAKURA-01',
                name: 'Tanaka Kenji',
                phone: '0901111222',
                dept_vi: 'Hành chính',
                dept_ja: '総務部',
                dept_en: 'Admin',
                customerProfileId: 'CP-01',
                companyCode: 'SAKURA-VN'
              }
            ],
            available_drivers: [
              {
                id: 'D01',
                name: 'Nguyễn Văn Hùng',
                license: 'D',
                langs: ['VI'],
                branch: 'HN',
                defaultVeh: 'V01',
                defaultPlate: '29LD-321.10',
                hasConflict: false
              },
              {
                id: 'D02',
                name: 'Trần Quốc Bảo',
                license: 'D',
                langs: ['VI'],
                branch: 'HN',
                defaultVeh: 'V02',
                defaultPlate: '30H-999.88',
                hasConflict: false
              }
            ],
            available_vehicles: [
              {
                id: 'V01',
                plate: '29LD-321.10',
                model: 'Innova',
                seats: 7,
                minLicense: 'B2',
                branch: 'HN',
                hasMonthlyOff: false,
                hasConflict: false
              },
              {
                id: 'V02',
                plate: '30H-999.88',
                model: 'Fortuner',
                seats: 7,
                minLicense: 'B2',
                branch: 'HN',
                hasMonthlyOff: false,
                hasConflict: false
              }
            ],
            passenger_conflict: null
          }
        }),
        { status: 200 }
      )
    })

    const wrapper = mount(DispatchBookingFormModal, {
      props: {
        defaultDate: '2027-01-04',
        filterBranch: 'HN'
      }
    })

    const vm = wrapper.vm as unknown as { openForBooking: (id: string | null) => Promise<void> }
    await vm.openForBooking('BK-501')
    await Promise.resolve()

    // 1. Initially matches contract fixed pair -> green banner & 4 balanced numbered sections exist
    expect(wrapper.find('.nr-dispatch-form-modal').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sec_disp_customer"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sec_disp_schedule"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sec_disp_assignment"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sec_disp_route"]').exists()).toBe(true)
    const buBanner = wrapper.find('[data-testid="bar_disp_bu_preview"]')
    expect(buBanner.exists()).toBe(true)
    expect(buBanner.text()).toContain('Đúng cặp Xe & Tài xế cố định')

    // 2. Switch Google Calendar scope to RANGE (A -> B), set rangeTo = 2027-01-06, toggle off 2027-01-05 chip
    await wrapper.find('[data-testid="btn_series_scope_range"]').trigger('click')
    const scopePanel = wrapper.findComponent({ name: 'DispatchSeriesEditScopePanel' })
    scopePanel.vm.$emit('update:rangeTo', '2027-01-06')
    await Promise.resolve()

    const chip05 = wrapper.find('[data-testid="chip_series_date_2027-01-05"]')
    expect(chip05.exists()).toBe(true)
    await chip05.trigger('click')

    // 3. Modify Passenger name to trigger selective dirty field ('passenger') and submit
    const passengerInput = wrapper.find('[data-testid="inp_disp_passenger"]')
    await passengerInput.setValue('Tanaka Kenji & Guest')
    expect(wrapper.find('[data-testid="bar_disp_dirty_fields"]').text()).toContain('Hành khách')

    await wrapper.find('[data-testid="btn_disp_save"]').trigger('click')
    await Promise.resolve()
    await new Promise(r => setTimeout(r, 15))

    expect(capturedSeriesBody).not.toBeNull()
    const bodyObj = (capturedSeriesBody || {}) as Record<string, unknown>
    expect(bodyObj['scope']).toBe('RANGE')
    expect(bodyObj['target_dates']).toEqual(['2027-01-04', '2027-01-06'])
    expect(bodyObj['changed_fields']).toEqual(['passenger'])
    expect(wrapper.emitted('saved')?.length).toBe(1)
  })
})
