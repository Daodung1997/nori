import { mount } from '@vue/test-utils'
import { describe, expect, it } from 'vitest'
import { defineComponent, ref } from 'vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import {
  applyFormattedNumberEdit,
  finalizeFormattedNumberOnBlur,
  formatModelNumberForDisplay,
  parseFormattedNumber,
  sanitizeNumericText
} from '~/lib/numberInputFormat'

describe('NoriNumberInput & numberInputFormat — Strict Numeric Blocking, Comma Grouping & Caret Safety', () => {
  it('formats integer and decimal numbers with xxx,xxx,xxx thousand separators and strips all letters/symbols', () => {
    expect(sanitizeNumericText('34abc500xyz000 ₫')).toBe('34500000')
    expect(formatModelNumberForDisplay(34500000)).toBe('34,500,000')
    expect(formatModelNumberForDisplay(2200)).toBe('2,200')
    expect(formatModelNumberForDisplay(0)).toBe('0')
    expect(formatModelNumberForDisplay(1250.75, { allowDecimal: true })).toBe('1,250.75')
    expect(formatModelNumberForDisplay(587, { thousandGrouping: false })).toBe('587')
    expect(formatModelNumberForDisplay(65535, { thousandGrouping: false })).toBe('65535')
    expect(parseFormattedNumber('34,500,000')).toBe(34500000)
  })

  it('normalizes leading zeros ("05" -> "5") and handles smart paste ("34.500.000 ₫", "38,5")', () => {
    expect(applyFormattedNumberEdit('05', 2).formatted).toBe('5')
    expect(applyFormattedNumberEdit('000', 3).formatted).toBe('0')
    // Pasting Vietnamese dot-grouped VND into an integer field
    expect(applyFormattedNumberEdit('34.500.000 ₫', 12, { allowDecimal: false }, true)).toMatchObject({
      formatted: '34,500,000',
      numericValue: 34500000
    })
    // Pasting comma-decimal fuel norm "13,5" into a decimal field
    expect(applyFormattedNumberEdit('13,5', 4, { allowDecimal: true }, true)).toMatchObject({
      formatted: '13.5',
      numericValue: 13.5
    })
    // Pasting thousand-grouped value "1,250,000" into a decimal field keeps it as 1,250,000
    expect(applyFormattedNumberEdit('1,250,000', 9, { allowDecimal: true }, true)).toMatchObject({
      formatted: '1,250,000',
      numericValue: 1250000
    })
  })

  it('preserves exact mid-string caret position when inserting digits causes commas to shift', () => {
    // User had "34,500", placed cursor after "34" and typed "98" -> raw "3498,500" with cursor at 4
    const edit = applyFormattedNumberEdit('3498,500', 4)
    expect(edit.formatted).toBe('3,498,500')
    // "3,498|,500" -> index 5 (right after '8')!
    expect(edit.caretIndex).toBe(5)
  })

  it('blocks letter keydowns, supports Backspace/Delete over commas, and preserves in-progress decimals ("13." -> "13.05")', async () => {
    const Host = defineComponent({
      components: { NoriNumberInput },
      setup() {
        const fee = ref<number>(34500000)
        const norm = ref<number>(13)
        return { fee, norm }
      },
      template: `
        <div>
          <NoriNumberInput v-model="fee" class="input" data-testid="inp_fee" />
          <NoriNumberInput v-model="norm" allow-decimal class="input" data-testid="inp_norm" />
        </div>
      `
    })

    const wrapper = mount(Host)
    const feeInp = wrapper.find('[data-testid="inp_fee"]')
    const feeEl = feeInp.element as HTMLInputElement
    expect(feeEl.value).toBe('34,500,000')

    // 1. Letter keydown is strictly prevented
    const letterEvt = new KeyboardEvent('keydown', { key: 'a', cancelable: true })
    feeEl.dispatchEvent(letterEvt)
    expect(letterEvt.defaultPrevented).toBe(true)

    // 2. Typing/setting a value with stray letters strips letters, formats commas, and updates numeric v-model
    await feeInp.setValue('12abc850def000')
    expect(feeEl.value).toBe('12,850,000')
    expect(wrapper.vm.fee).toBe(12850000)

    // 3. Clearing while focused does NOT snap display back to "0" mid-typing
    await feeInp.trigger('focus')
    await feeInp.setValue('')
    expect(feeEl.value).toBe('')
    expect(wrapper.vm.fee).toBe(0)
    // Typing '5' into the cleared box produces '5', never '05'
    await feeInp.setValue('5')
    expect(feeEl.value).toBe('5')
    expect(wrapper.vm.fee).toBe(5)

    // 4. Backspace right after a comma ("12,|345" at index 3) deletes '2' -> "1,345" instead of getting stuck
    await feeInp.setValue('12345')
    expect(feeEl.value).toBe('12,345')
    feeEl.setSelectionRange(3, 3) // right after ','
    const bsEvt = new KeyboardEvent('keydown', { key: 'Backspace', cancelable: true })
    feeEl.dispatchEvent(bsEvt)
    expect(bsEvt.defaultPrevented).toBe(true)
    expect(feeEl.value).toBe('1,345')
    expect(wrapper.vm.fee).toBe(1345)

    // 5. Decimal input preserves trailing '.' and '13.0' while focused until blur
    const normInp = wrapper.find('[data-testid="inp_norm"]')
    const normEl = normInp.element as HTMLInputElement
    await normInp.trigger('focus')
    await normInp.setValue('13.')
    expect(normEl.value).toBe('13.')
    await normInp.setValue('13.0')
    expect(normEl.value).toBe('13.0')
    await normInp.setValue('13.05')
    expect(normEl.value).toBe('13.05')
    expect(wrapper.vm.norm).toBe(13.05)

    // Trailing dot is cleaned up on blur ("18." -> "18")
    expect(finalizeFormattedNumberOnBlur('18.', { allowDecimal: true }).formatted).toBe('18')
  })
})
