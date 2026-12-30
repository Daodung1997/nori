<template>
  <input
    ref="inputEl"
    type="text"
    :inputmode="allowDecimal ? 'decimal' : 'numeric'"
    autocomplete="off"
    data-nori-number-input="1"
    :value="displayValue"
    :disabled="disabled"
    :readonly="readonly"
    :placeholder="placeholder"
    @keydown="onKeyDown"
    @compositionstart="isComposing = true"
    @compositionend="onCompositionEnd"
    @paste="onPaste"
    @input="onInput"
    @focus="onFocus"
    @blur="onBlur"
  >
</template>

<script setup lang="ts" generic="T extends number | string | null | undefined = number">
import { computed, nextTick, ref, watch } from 'vue'
import {
  applyFormattedNumberEdit,
  finalizeFormattedNumberOnBlur,
  formatModelNumberForDisplay,
  type NumberFormatOptions
} from '~/lib/numberInputFormat'

const props = withDefaults(defineProps<{
  modelValue?: T
  allowDecimal?: boolean
  maxDecimals?: number
  allowNegative?: boolean
  thousandGrouping?: boolean
  maxIntegerDigits?: number
  min?: number
  max?: number
  clampOnBlur?: boolean
  /**
   * Controls what is emitted to `update:modelValue` when the user clears all digits:
   * - `'zero'` (default): emits `0` (ideal for strict `number` state fields) while keeping the focused input visually blank until blur so typing `5` produces `"5"`, never `"05"`.
   * - `'empty'`: emits `''` (ideal for `string | number` fields that validate required non-empty input).
   * - `'null'`: emits `null` (ideal for nullable `number | null` fields).
   */
  emptyAs?: 'zero' | 'empty' | 'null'
  /**
   * When true, emits unformatted numeric string (e.g. `'2500000'` or `''`) instead of `number`.
   */
  stringModel?: boolean
  showZeroWhenClearedOnBlur?: boolean
  disabled?: boolean
  readonly?: boolean
  placeholder?: string
}>(), {
  modelValue: undefined,
  allowDecimal: false,
  maxDecimals: 2,
  allowNegative: false,
  thousandGrouping: true,
  maxIntegerDigits: 12,
  min: undefined,
  max: undefined,
  clampOnBlur: false,
  emptyAs: 'zero',
  stringModel: false,
  showZeroWhenClearedOnBlur: true,
  disabled: false,
  readonly: false,
  placeholder: undefined
})

const emit = defineEmits<{
  'update:modelValue': [value: T]
  input: [event: Event]
  blur: [event: FocusEvent]
  focus: [event: FocusEvent]
}>()

const inputEl = ref<HTMLInputElement | null>(null)
const isFocused = ref(false)
const isComposing = ref(false)
const userClearedWhileFocused = ref(false)

const formatOpts = computed<NumberFormatOptions>(() => ({
  allowDecimal: props.allowDecimal,
  maxDecimals: props.maxDecimals,
  allowNegative: props.allowNegative,
  thousandGrouping: props.thousandGrouping,
  maxIntegerDigits: props.maxIntegerDigits
}))

const displayValue = ref<string>(
  formatModelNumberForDisplay(props.modelValue, {
    allowDecimal: props.allowDecimal,
    maxDecimals: props.maxDecimals,
    allowNegative: props.allowNegative,
    thousandGrouping: props.thousandGrouping,
    maxIntegerDigits: props.maxIntegerDigits
  })
)

watch(
  () => [
    props.modelValue,
    props.allowDecimal,
    props.maxDecimals,
    props.thousandGrouping
  ] as const,
  ([nextVal]) => {
    if (isFocused.value) {
      // Do NOT snap an intentionally cleared box back to "0" while the user is actively typing
      if (userClearedWhileFocused.value && (nextVal === 0 || nextVal === '' || nextVal === null)) {
        return
      }
      // Do NOT wipe out an in-progress trailing decimal point ("13.") or trailing zero ("13.0")
      const curTrim = displayValue.value.replace(/,/g, '').trim()
      if (curTrim !== '' && curTrim !== '-') {
        const curNum = Number(curTrim)
        const nextNum = (nextVal === null || nextVal === undefined || nextVal === '')
          ? Number.NaN
          : Number(String(nextVal).replace(/,/g, ''))
        if (Number.isFinite(curNum) && Number.isFinite(nextNum) && curNum === nextNum) {
          return
        }
      }
    }
    displayValue.value = formatModelNumberForDisplay(nextVal, formatOpts.value)
  }
)

function buildEmittedModelValue(numericValue: number | null, normalizedRaw: string): T {
  if (numericValue === null || normalizedRaw === '' || normalizedRaw === '-') {
    if (props.emptyAs === 'null') return null as T
    if (props.emptyAs === 'empty' || props.stringModel) return '' as T
    return 0 as T
  }
  if (props.stringModel) {
    return (normalizedRaw.endsWith('.') ? normalizedRaw.slice(0, -1) : normalizedRaw) as T
  }
  return numericValue as T
}

function syncElementAndEmit(
  el: HTMLInputElement,
  formatted: string,
  normalizedRaw: string,
  numericValue: number | null,
  caretIndex: number | null,
  sourceEvent: Event
): void {
  displayValue.value = formatted
  if (el.value !== formatted) {
    el.value = formatted
  }
  if (caretIndex !== null && isFocused.value) {
    try {
      el.setSelectionRange(caretIndex, caretIndex)
    } catch {
      // ignore if unsupported in synthetic DOM
    }
  }
  userClearedWhileFocused.value = formatted === '' || formatted === '-'
  emit('update:modelValue', buildEmittedModelValue(numericValue, normalizedRaw))
  emit('input', sourceEvent)
}

function onKeyDown(e: KeyboardEvent): void {
  if (props.readonly || props.disabled) return
  if (e.ctrlKey || e.metaKey || e.altKey || e.isComposing) return

  const el = e.target as HTMLInputElement | null
  if (!el) return

  const selStart = el.selectionStart ?? 0
  const selEnd = el.selectionEnd ?? selStart
  const val = el.value

  // Smooth Backspace / Delete directly across thousand-separator commas (never gets "stuck" on ',')
  if (e.key === 'Backspace' && selStart === selEnd && selStart > 0 && val[selStart - 1] === ',') {
    e.preventDefault()
    if (selStart >= 2) {
      const nextRaw = val.slice(0, selStart - 2) + val.slice(selStart)
      const res = applyFormattedNumberEdit(nextRaw, selStart - 2, formatOpts.value, false)
      syncElementAndEmit(el, res.formatted, res.normalizedRaw, res.numericValue, res.caretIndex, e)
    }
    return
  }

  if (e.key === 'Delete' && selStart === selEnd && selStart < val.length && val[selStart] === ',') {
    e.preventDefault()
    if (selStart + 1 <= val.length) {
      const nextRaw = val.slice(0, selStart) + val.slice(selStart + 2)
      const res = applyFormattedNumberEdit(nextRaw, selStart, formatOpts.value, false)
      syncElementAndEmit(el, res.formatted, res.normalizedRaw, res.numericValue, res.caretIndex, e)
    }
    return
  }

  // Allow all non-printable control & navigation keys (Backspace, Delete, Tab, Enter, Arrows, Home, End...)
  if (e.key.length > 1) {
    if (e.key === 'Decimal' && props.allowDecimal) {
      // Numpad Decimal allowed if no '.' outside current selection
      const remaining = val.slice(0, selStart) + val.slice(selEnd)
      if (remaining.includes('.')) {
        e.preventDefault()
      }
    }
    return
  }

  // Digits 0-9
  if (e.key >= '0' && e.key <= '9') {
    const remaining = val.slice(0, selStart) + val.slice(selEnd)
    const dotPos = remaining.indexOf('.')
    const cursorInFraction = dotPos !== -1 && selStart > (val.indexOf('.') >= 0 ? val.indexOf('.') : Infinity)
    if (cursorInFraction) {
      const fracDigits = remaining.slice(dotPos + 1).replace(/\D+/g, '')
      if (fracDigits.length >= props.maxDecimals) {
        e.preventDefault()
      }
    } else {
      const intPart = dotPos === -1 ? remaining : remaining.slice(0, dotPos)
      const intDigits = intPart.replace(/\D+/g, '')
      // Allow replacing '0' cleanly, block only if maxIntegerDigits already reached
      if (intDigits.length >= props.maxIntegerDigits && intDigits !== '0') {
        e.preventDefault()
      }
    }
    return
  }

  // Decimal point '.' (only when allowDecimal is enabled and not duplicated)
  if (e.key === '.' && props.allowDecimal && props.maxDecimals > 0) {
    const remaining = val.slice(0, selStart) + val.slice(selEnd)
    if (remaining.includes('.')) {
      e.preventDefault()
    }
    return
  }

  // Leading minus '-' (only when allowNegative is enabled and placed at index 0)
  if (e.key === '-' && props.allowNegative) {
    const remaining = val.slice(0, selStart) + val.slice(selEnd)
    if (selStart !== 0 || remaining.includes('-')) {
      e.preventDefault()
    }
    return
  }

  // Strictly block all letters, symbols, spaces, and stray commas
  e.preventDefault()
}

function onPaste(e: ClipboardEvent): void {
  if (props.readonly || props.disabled) return
  const el = e.target as HTMLInputElement | null
  const pasted = e.clipboardData?.getData('text')
  if (!el || pasted === undefined) return
  e.preventDefault()

  const selStart = el.selectionStart ?? el.value.length
  const selEnd = el.selectionEnd ?? selStart
  const merged = el.value.slice(0, selStart) + pasted + el.value.slice(selEnd)
  const rawCursor = selStart + pasted.length
  const res = applyFormattedNumberEdit(merged, rawCursor, formatOpts.value, true)
  syncElementAndEmit(el, res.formatted, res.normalizedRaw, res.numericValue, res.caretIndex, e)
}

function processDomInput(el: HTMLInputElement, e: Event): void {
  const rawCursor = el.selectionStart ?? el.value.length
  const res = applyFormattedNumberEdit(el.value, rawCursor, formatOpts.value, false)
  syncElementAndEmit(el, res.formatted, res.normalizedRaw, res.numericValue, res.caretIndex, e)
}

function onInput(e: Event): void {
  if (isComposing.value) return
  const el = e.target as HTMLInputElement | null
  if (!el) return
  processDomInput(el, e)
}

function onCompositionEnd(e: CompositionEvent): void {
  isComposing.value = false
  const el = e.target as HTMLInputElement | null
  if (!el) return
  void nextTick(() => {
    processDomInput(el, e)
  })
}

function onFocus(e: FocusEvent): void {
  isFocused.value = true
  userClearedWhileFocused.value = displayValue.value === ''
  emit('focus', e)
}

function onBlur(e: FocusEvent): void {
  isFocused.value = false
  userClearedWhileFocused.value = false
  let { formatted, numericValue } = finalizeFormattedNumberOnBlur(displayValue.value, formatOpts.value)

  if (numericValue !== null && props.clampOnBlur) {
    let clamped = numericValue
    if (typeof props.min === 'number' && clamped < props.min) clamped = props.min
    if (typeof props.max === 'number' && clamped > props.max) clamped = props.max
    if (clamped !== numericValue) {
      numericValue = clamped
      formatted = formatModelNumberForDisplay(clamped, formatOpts.value)
    }
  }

  if (numericValue === null && props.emptyAs === 'zero' && props.showZeroWhenClearedOnBlur) {
    formatted = '0'
    numericValue = 0
  }

  displayValue.value = formatted
  if (inputEl.value && inputEl.value.value !== formatted) {
    inputEl.value.value = formatted
  }
  const normalizedRaw = formatted.replace(/,/g, '')
  emit('update:modelValue', buildEmittedModelValue(numericValue, normalizedRaw))
  emit('blur', e)
}
</script>
