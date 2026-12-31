import { mount } from '@vue/test-utils'
import { describe, expect, it } from 'vitest'
import DispatchMatrix30dTable from '../src/components/dispatch/DispatchMatrix30dTable.vue'
import {
  buildMatrixPrefillForRow,
  isMatrixDaySelectable,
  isMatrixNeedSubTrip,
  resolveMatrixCellClass,
  resolveMatrixTripChipClass
} from '../src/lib/dispatchMatrixHelpers'
import { buildPassengerConflictMessage } from '../src/lib/dispatchSeriesHelpers'
import type { MatrixCell, MatrixRowDto, MatrixTripCell } from '../src/types/dispatch'

function makeCell(overrides: Partial<MatrixCell> = {}): MatrixCell {
  return {
    date: '2027-01-02',
    state: 'EMPTY',
    monthlyOff: false,
    trips: [],
    ...overrides
  }
}

function makeTrip(overrides: Partial<MatrixTripCell> = {}): MatrixTripCell {
  return {
    id: 'BK-1',
    bookingNo: 'BK-2701-0001',
    passenger: 'Test Passenger',
    type: 'spot',
    status: 'confirmed',
    colorState: 'green',
    mailSent: true,
    ...overrides
  }
}

describe('Dispatch Special States — Color System, Selectability & Validation UX', () => {
  it('assigns distinct high-contrast classes to every special matrix cell state', () => {
    const vehRow: MatrixRowDto = {
      id: 'V32',
      branch: 'HN',
      plate: '89A-532.43',
      idleDays: 6,
      cells: []
    }
    const drvRow: MatrixRowDto = {
      id: 'D29',
      branch: 'HN',
      name: 'Mai Văn Quý',
      cells: []
    }

    // 1. Vehicle maintenance
    expect(resolveMatrixCellClass({
      row: vehRow,
      cell: makeCell({ maint: { type: 'Repair', from: '2027-01-01', to: '2027-01-02' } }),
      fallbackScope: 'mat_veh',
      filterDate: '2026-12-31',
      todayIso: '2026-12-31',
      lang: 'vi'
    })).toContain('nr-mat-cell-maint')

    // 2. Vehicle inspection expired
    expect(resolveMatrixCellClass({
      row: vehRow,
      cell: makeCell({ date: '2027-01-05', inspectionExpired: true }),
      fallbackScope: 'mat_veh',
      filterDate: '2026-12-31',
      todayIso: '2026-12-31',
      lang: 'vi'
    })).toContain('nr-mat-cell-insp-exp')

    // 3. Vehicle warmup >= 5 idle days
    expect(resolveMatrixCellClass({
      row: vehRow,
      cell: makeCell({ date: '2027-01-04', warmup: true }),
      fallbackScope: 'mat_veh',
      filterDate: '2026-12-31',
      todayIso: '2026-12-31',
      lang: 'vi'
    })).toContain('nr-mat-cell-warmup')

    // 4. Driver full-day leave
    expect(resolveMatrixCellClass({
      row: drvRow,
      cell: makeCell({ leave: { type: 'annual', session: 'all' } }),
      fallbackScope: 'mat_drv',
      filterDate: '2026-12-31',
      todayIso: '2026-12-31',
      lang: 'vi'
    })).toContain('nr-mat-cell-leave')

    // 5. Customer Monthly-Off
    expect(resolveMatrixCellClass({
      row: { id: 'CP-36', branch: 'HN', name: 'SCSOFT', cells: [] },
      cell: makeCell({ monthlyOff: true }),
      fallbackScope: 'mat_cus',
      filterDate: '2026-12-31',
      todayIso: '2026-12-31',
      lang: 'vi'
    })).toContain('nr-mat-cell-moff')

    // 6. Urgent NEED_SUB vs pale-yellow BU substitute vs pending yellow
    const needSubTrip = makeTrip({ status: 'need_sub', colorState: 'yellow' })
    const buTrip = makeTrip({ status: 'sub_assigned', isSubstituteBu: true, substituteKind: 'VEHICLE' })
    const pendingTrip = makeTrip({ status: 'pending_corp', colorState: 'yellow' })

    expect(isMatrixNeedSubTrip(needSubTrip)).toBe(true)
    expect(resolveMatrixTripChipClass(needSubTrip)).toBe('is-need-sub')
    expect(resolveMatrixTripChipClass(buTrip)).toBe('is-sub')
    expect(resolveMatrixTripChipClass(pendingTrip)).toBe('is-yellow')

    expect(resolveMatrixCellClass({
      row: vehRow,
      cell: makeCell({ trips: [needSubTrip] }),
      fallbackScope: 'mat_cus',
      filterDate: '2026-12-31',
      todayIso: '2026-12-31',
      lang: 'vi'
    })).toContain('nr-mat-cell-need-sub')
  })

  it('locks full-day leave, maintenance, expired inspection & customer monthly-off cells while allowing half-day leave with smart slot prefill', () => {
    const vehRow: MatrixRowDto = {
      id: 'V27',
      branch: 'HN',
      plate: '30K-527.38',
      cells: [
        makeCell({ date: '2027-01-01', maint: { type: 'Repair', from: '2027-01-01', to: '2027-01-01' } }),
        makeCell({ date: '2027-01-02', inspectionExpired: false }),
        makeCell({ date: '2027-01-04', inspectionExpired: true })
      ]
    }
    expect(isMatrixDaySelectable(vehRow, 'mat_veh', 0)).toBe(false)
    expect(isMatrixDaySelectable(vehRow, 'mat_veh', 1)).toBe(true)
    expect(isMatrixDaySelectable(vehRow, 'mat_veh', 2)).toBe(false)

    const drvRow: MatrixRowDto = {
      id: 'D29',
      branch: 'HN',
      name: 'Mai Văn Quý',
      defaultVehicleId: 'V29',
      cells: [
        makeCell({ date: '2027-01-01', leave: { type: 'annual', session: 'all' } }),
        makeCell({ date: '2027-01-02', leave: { type: 'sick', session: 'am' } }),
        makeCell({ date: '2027-01-04', leave: { type: 'unpaid', session: 'pm' } })
      ]
    }
    expect(isMatrixDaySelectable(drvRow, 'mat_drv', 0)).toBe(false)
    expect(isMatrixDaySelectable(drvRow, 'mat_drv', 1)).toBe(true)
    expect(isMatrixDaySelectable(drvRow, 'mat_drv', 2)).toBe(true)

    const amPrefill = buildMatrixPrefillForRow(drvRow, 'mat_drv', '2027-01-02', '2027-01-02')
    expect(amPrefill.startTime).toBe('13:00')
    expect(amPrefill.endTime).toBe('17:30')

    const pmPrefill = buildMatrixPrefillForRow(drvRow, 'mat_drv', '2027-01-04', '2027-01-04')
    expect(pmPrefill.startTime).toBe('07:30')
    expect(pmPrefill.endTime).toBe('11:30')

    const cusRow: MatrixRowDto = {
      id: 'CP-36',
      branch: 'HN',
      name: 'SCSOFT',
      cells: [makeCell({ date: '2027-01-06', monthlyOff: true })]
    }
    expect(isMatrixDaySelectable(cusRow, 'mat_cus', 0)).toBe(false)
  })

  it('renders clear trilingual validation message when customer reported Monthly-Off on target date', () => {
    const msg = buildPassengerConflictMessage(
      {
        booking_no: 'MOFF:C05',
        date: '2027-01-06',
        start_time: '00:00',
        end_time: '23:59',
        passenger_name: 'Canon Electronics Vietnam',
        status: 'MONTHLY_OFF'
      },
      (vi) => vi
    )
    expect(msg).toContain('Canon Electronics Vietnam')
    expect(msg).toContain('C05')
    expect(msg).toContain('2027-01-06')
    expect(msg).toContain('Báo nghỉ')
  })

  it('collapses status legends into a single clickable note icon next to the drag-dispatch instruction text', async () => {
    const wrapper = mount(DispatchMatrix30dTable, {
      props: {
        scope: 'mat_veh',
        matrixDays: [{ iso: '2027-01-02', label: '02/01' }],
        matrixRows: [],
        filterDate: '2027-01-02'
      }
    })

    const btn = wrapper.find('[data-testid="btn_dispatch_status_legend"]')
    const popover = wrapper.find('[data-testid="popover_dispatch_status_legend"]')
    expect(btn.exists()).toBe(true)
    expect(popover.exists()).toBe(true)
    expect(btn.attributes('aria-expanded')).toBe('false')
    expect((popover.element as HTMLElement).style.display).toBe('none')

    // Click the compact note icon to open the status legend dropdown
    await btn.trigger('click')
    expect(btn.attributes('aria-expanded')).toBe('true')
    expect((popover.element as HTMLElement).style.display).not.toBe('none')
    expect(popover.text()).toContain('Đã điều phối')
    expect(popover.text()).toContain('Đổi Xe / Tài xế (BU)')
    expect(popover.text()).toContain('Cần đổi Xe/TX khẩn')
    expect(popover.text()).toContain('Khách báo nghỉ (Mở Pool)')
    expect(popover.text()).toContain('Tài xế nghỉ phép')
    expect(popover.text()).toContain('Xe bảo dưỡng')
    expect(popover.text()).toContain('Quá hạn đăng kiểm')
    expect(popover.text()).toContain('Nổ máy (≥5d)')
    expect(popover.text()).toContain('Chạy nối chuyến')

    // Close via close button inside popover header
    await wrapper.find('[data-testid="btn_close_dispatch_status_legend"]').trigger('click')
    expect(btn.attributes('aria-expanded')).toBe('false')
    expect((popover.element as HTMLElement).style.display).toBe('none')
  })
})
