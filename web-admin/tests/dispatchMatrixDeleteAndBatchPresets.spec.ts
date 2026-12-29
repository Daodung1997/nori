import { mount } from '@vue/test-utils'
import { describe, expect, it } from 'vitest'
import DispatchMatrix30dTable from '~/components/dispatch/DispatchMatrix30dTable.vue'
import DispatchWeekdayPresetSection from '~/components/dispatch/DispatchWeekdayPresetSection.vue'
import { computeMatchedDispatchDates, endOfMonthIso } from '~/lib/dispatchSchedulePresets'
import type { MatrixRowDto } from '~/types/dispatch'

describe('Dispatch 30-Day Matrix Delete Button & Weekday Preset Section', () => {
  it('renders delete button only for trips in dispatched status (not onboard/done/completed) and emits deleteTrip', async () => {
    const rows: MatrixRowDto[] = [
      {
        id: 'V01',
        rowKind: 'mat_veh',
        branch: 'HN',
        plate: '30K-123.45',
        model: 'Innova',
        minLicense: 'B2',
        cells: [
          {
            date: '2027-01-04',
            state: 'GREEN',
            monthlyOff: false,
            trips: [
              {
                id: 'BK-DISP-1',
                bookingNo: 'BK-270104-01',
                passenger: 'Tanaka Kenji',
                type: 'spot',
                status: 'confirmed',
                tripStep: 'waiting',
                colorState: 'green',
                mailSent: false,
                startDate: '2027-01-04',
                endDate: '2027-01-04',
                start: '08:00',
                end: '17:00',
                driverName: 'Nguyễn Văn Hùng'
              },
              {
                id: 'BK-DONE-2',
                bookingNo: 'BK-270104-02',
                passenger: 'Morita',
                type: 'spot',
                status: 'completed',
                tripStep: 'done',
                colorState: 'green',
                mailSent: true,
                startDate: '2027-01-04',
                endDate: '2027-01-04'
              }
            ]
          }
        ]
      }
    ]

    const wrapper = mount(DispatchMatrix30dTable, {
      props: {
        scope: 'mat_veh',
        matrixDays: [{ iso: '2027-01-04', label: '4/1' }],
        matrixRows: rows,
        filterDate: '2027-01-04'
      }
    })

    const delBtn = wrapper.find('[data-testid="btn_del_matrix_trip_BK-DISP-1_2027-01-04"]')
    expect(delBtn.exists()).toBe(true)

    const completedDelBtn = wrapper.find('[data-testid="btn_del_matrix_trip_BK-DONE-2_2027-01-04"]')
    expect(completedDelBtn.exists()).toBe(false)

    await delBtn.trigger('click')
    const emitted = wrapper.emitted('deleteTrip')
    expect(emitted).toBeTruthy()
    expect(emitted?.[0]?.[0]).toMatchObject({
      cellDate: '2027-01-04',
      booking: {
        id: 'BK-DISP-1',
        bookingNo: 'BK-270104-01'
      }
    })
    // Clicking delete icon must NOT open edit modal
    expect(wrapper.emitted('edit')).toBeFalsy()
  })

  it('emits weekday presets (T2-T6, T2-T7, Cả tuần, Đến cuối tháng) and holiday skip toggle', async () => {
    const wrapper = mount(DispatchWeekdayPresetSection, {
      props: {
        weekdays: ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'],
        skipVnHolidays: false,
        matchedDates: ['2027-01-04', '2027-01-05', '2027-01-06'],
        errorMsg: ''
      }
    })

    expect(wrapper.find('[data-testid="lbl_disp_batch_preview"]').text()).toContain('3')

    await wrapper.find('[data-testid="btn_disp_wd_mon_fri"]').trigger('click')
    expect(wrapper.emitted('applyPreset')?.[0]?.[0]).toEqual(['mon', 'tue', 'wed', 'thu', 'fri'])

    await wrapper.find('[data-testid="btn_disp_wd_mon_sat"]').trigger('click')
    expect(wrapper.emitted('applyPreset')?.[1]?.[0]).toEqual(['mon', 'tue', 'wed', 'thu', 'fri', 'sat'])

    await wrapper.find('[data-testid="btn_disp_wd_eom_combo"]').trigger('click')
    expect(wrapper.emitted('applyEndOfMonth')).toBeTruthy()

    await wrapper.find('[data-testid="chk_disp_skip_holidays"]').trigger('change')
    expect(wrapper.emitted('update:skipVnHolidays')?.[0]?.[0]).toBe(true)

    // Verify Jan 2027 T2-T6 to end of month (21 weekdays, or 20 when skipping 2027-01-01 New Year's Day)
    expect(endOfMonthIso('2027-01-01')).toBe('2027-01-31')
    const janMonFriAll = computeMatchedDispatchDates({
      startDate: '2027-01-01',
      endDate: '2027-01-31',
      weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'],
      skipVnHolidays: false,
      isEdit: false
    })
    expect(janMonFriAll).toHaveLength(21)

    const janMonFriNoHoliday = computeMatchedDispatchDates({
      startDate: '2027-01-01',
      endDate: '2027-01-31',
      weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'],
      skipVnHolidays: true,
      isEdit: false
    })
    expect(janMonFriNoHoliday).toHaveLength(20)
    expect(janMonFriNoHoliday.includes('2027-01-01')).toBe(false)
  })
})
