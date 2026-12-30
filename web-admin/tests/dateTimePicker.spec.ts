import { mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it } from 'vitest'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriMonthPicker from '~/components/nori/NoriMonthPicker.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'
import { useNori } from '~/composables/useNori'
import {
  buildCalendarCells,
  formatCalendarHeaderByLang,
  formatDateByLang,
  formatMonthByLang,
  normalizeTime24h
} from '~/lib/dateTimeFormat'

describe('Multilingual Date, Month & 24-Hour Time Pickers (VI / JA / EN, zero AM/PM)', () => {
  beforeEach(() => {
    const nori = useNori()
    nori.setLang('vi', true)
  })

  it('formats dates and months dynamically across VI, JA, and EN', () => {
    expect(formatDateByLang('2026-12-17', 'vi')).toBe('17/12/2026')
    expect(formatDateByLang('2026-12-17', 'ja')).toBe('2026年12月17日')
    expect(formatDateByLang('2026-12-17', 'en')).toBe('Dec 17, 2026')

    expect(formatCalendarHeaderByLang(2026, 12, 'vi')).toBe('Tháng 12 / 2026')
    expect(formatCalendarHeaderByLang(2026, 12, 'ja')).toBe('2026年 12月')
    expect(formatCalendarHeaderByLang(2026, 12, 'en')).toBe('December 2026')

    expect(formatMonthByLang('2026-12', 'vi')).toBe('Tháng 12/2026')
    expect(formatMonthByLang('2026-12', 'ja')).toBe('2026年12月')
    expect(formatMonthByLang('2026-12', 'en')).toBe('Dec 2026')

    const dec2026 = buildCalendarCells(2026, 12)
    expect(dec2026).toHaveLength(42)
    // 2026-12-01 is Tuesday -> Monday grid starts on 2026-11-30
    expect(dec2026[0]?.iso).toBe('2026-11-30')
    expect(dec2026[1]?.iso).toBe('2026-12-01')
  })

  it('reactively switches NoriDatePicker display and calendar labels when app language changes', async () => {
    const nori = useNori()
    const wrapper = mount(NoriDatePicker, {
      props: {
        modelValue: '2026-12-17',
        testId: 'dt_test'
      }
    })

    expect(wrapper.text()).toContain('17/12/2026')

    nori.setLang('ja', true)
    await wrapper.vm.$nextTick()
    expect(wrapper.text()).toContain('2026年12月17日')

    await wrapper.find('[data-testid="dt_test"]').trigger('click')
    expect(wrapper.text()).toContain('2026年 12月')
    expect(wrapper.text()).toContain('月')
    expect(wrapper.text()).toContain('今日')

    await wrapper.find('[data-testid="dt_test_day_2026-12-22"]').trigger('click')
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual(['2026-12-22'])
    expect(wrapper.emitted('change')?.[0]).toEqual(['2026-12-22'])
  })

  it('renders NoriTimePicker as a fast 24-hour 30-minute select dropdown (00:00 -> 00:30 -> ... -> 23:30) without AM/PM', async () => {
    expect(normalizeTime24h('7:30')).toBe('07:30')
    expect(normalizeTime24h('17:45')).toBe('17:45')
    expect(normalizeTime24h('1830')).toBe('18:30')
    expect(normalizeTime24h('25:00')).toBeNull()

    const wrapper = mount(NoriTimePicker, {
      props: {
        modelValue: '17:30',
        testId: 'tm_test'
      }
    })

    const selectEl = wrapper.find('select[data-testid="tm_test"]')
    expect(selectEl.exists()).toBe(true)
    expect((selectEl.element as HTMLSelectElement).value).toBe('17:30')
    expect(wrapper.text()).not.toContain('AM')
    expect(wrapper.text()).not.toContain('PM')

    const optionValues = wrapper.findAll('option').map(o => (o.element as HTMLOptionElement).value)
    expect(optionValues).toHaveLength(48)
    expect(optionValues[0]).toBe('00:00')
    expect(optionValues[1]).toBe('00:30')
    expect(optionValues[2]).toBe('01:00')
    expect(optionValues[3]).toBe('01:30')
    expect(optionValues[47]).toBe('23:30')

    await selectEl.setValue('21:30')
    const emitted = wrapper.emitted('update:modelValue') || []
    expect(emitted[emitted.length - 1]).toEqual(['21:30'])
    expect(wrapper.emitted('change')?.[0]).toEqual(['21:30'])

    // Preserves non-30-minute existing value (e.g. 17:45) cleanly in option list
    const customWrapper = mount(NoriTimePicker, {
      props: {
        modelValue: '17:45',
        testId: 'tm_custom'
      }
    })
    expect((customWrapper.find('select').element as HTMLSelectElement).value).toBe('17:45')
    expect(customWrapper.findAll('option').some(o => (o.element as HTMLOptionElement).value === '17:45')).toBe(true)
  })

  it('renders NoriMonthPicker in VI/JA/EN and emits YYYY-MM on selection', async () => {
    const nori = useNori()
    const wrapper = mount(NoriMonthPicker, {
      props: {
        modelValue: '2026-12',
        testId: 'ym_test'
      }
    })

    expect(wrapper.text()).toContain('Tháng 12/2026')
    nori.setLang('en', true)
    await wrapper.vm.$nextTick()
    expect(wrapper.text()).toContain('Dec 2026')

    await wrapper.find('[data-testid="ym_test"]').trigger('click')
    await wrapper.find('[data-testid="ym_test_m_5"]').trigger('click')
    expect(wrapper.emitted('update:modelValue')?.[0]).toEqual(['2026-05'])
  })
})
