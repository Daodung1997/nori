export interface NumberFormatOptions {
  allowDecimal?: boolean
  maxDecimals?: number
  allowNegative?: boolean
  thousandGrouping?: boolean
  maxIntegerDigits?: number
}

export interface FormattedNumberEditResult {
  formatted: string
  normalizedRaw: string
  numericValue: number | null
  caretIndex: number
}

const DEFAULT_MAX_INT_DIGITS = 12
const DEFAULT_MAX_DECIMALS = 2

/**
 * Formats an integer digit string with `,` thousand separators (`1234567` -> `1,234,567`).
 */
export function groupThousandsWithCommas(digits: string): string {
  if (!digits) return ''
  return digits.replace(/\B(?=(\d{3})+(?!\d))/g, ',')
}

/**
 * Normalizes leading zeros in the integer part (`"007"` -> `"7"`, `"0"` -> `"0"`, `""` -> `""`).
 */
function normalizeIntegerDigits(rawDigits: string, maxIntDigits: number): string {
  if (!rawDigits) return ''
  const capped = rawDigits.slice(0, Math.max(1, maxIntDigits))
  const stripped = capped.replace(/^0+(?=\d)/, '')
  return stripped || '0'
}

/**
 * Sanitizes any typed or pasted text into a canonical ungrouped numeric string
 * (e.g. `"34,500,000 ₫"` -> `"34500000"`, `"1,250.50abc"` -> `"1250.50"`),
 * preserving an in-progress trailing decimal point (`"13."`) while typing.
 */
export function sanitizeNumericText(
  rawInput: string,
  options: NumberFormatOptions = {},
  fromPaste = false
): string {
  if (!rawInput) return ''
  const allowDecimal = Boolean(options.allowDecimal)
  const maxDecimals = Math.max(0, options.maxDecimals ?? DEFAULT_MAX_DECIMALS)
  const allowNegative = Boolean(options.allowNegative)
  const maxIntDigits = Math.max(1, options.maxIntegerDigits ?? DEFAULT_MAX_INT_DIGITS)

  let working = String(rawInput).trim()
  if (!working) return ''

  // Detect leading negative sign before stripping non-numeric characters
  const isNeg = allowNegative && working.startsWith('-')

  if (allowDecimal && fromPaste && !working.includes('.')) {
    // Smart paste support for Vietnamese/European decimal strings like "38,5" or "13,25 L"
    // (Single comma where fractional part is NOT a 3-digit thousand group, or <= 2 digits)
    const cleanCandidate = working.replace(/[^\d,-]/g, '')
    if (/^-?\d+,\d{1,2}$/.test(cleanCandidate)) {
      working = working.replace(',', '.')
    }
  }

  if (!allowDecimal) {
    // Integer mode: strip every non-digit character (including '.', ',', letters, spaces, currency symbols)
    const onlyDigits = working.replace(/\D+/g, '')
    if (!onlyDigits) return isNeg ? '-' : ''
    const normInt = normalizeIntegerDigits(onlyDigits, maxIntDigits)
    return isNeg ? `-${normInt}` : normInt
  }

  // Decimal mode: strip commas (thousand separators) and all non-digit/non-dot chars, keep ONLY the first '.'
  const stripped = working.replace(/,/g, '').replace(/[^\d.]/g, '')
  if (!stripped) return isNeg ? '-' : ''

  const dotIdx = stripped.indexOf('.')
  if (dotIdx === -1) {
    const normInt = normalizeIntegerDigits(stripped, maxIntDigits)
    return isNeg ? `-${normInt}` : normInt
  }

  const rawIntPart = stripped.slice(0, dotIdx).replace(/\./g, '')
  const rawFracPart = stripped.slice(dotIdx + 1).replace(/\./g, '')
  const normInt = rawIntPart ? normalizeIntegerDigits(rawIntPart, maxIntDigits) : '0'
  if (maxDecimals === 0) {
    return isNeg ? `-${normInt}` : normInt
  }
  const cappedFrac = rawFracPart.slice(0, maxDecimals)
  const sign = isNeg ? '-' : ''
  return `${sign}${normInt}.${cappedFrac}`
}

/**
 * Formats a sanitized or raw numeric string for display inside `<input>` (`xxx,xxx,xxx` or `xxx,xxx.yy`).
 */
export function formatNumericDisplay(
  rawInput: string,
  options: NumberFormatOptions = {},
  fromPaste = false
): { formatted: string, normalizedRaw: string, numericValue: number | null } {
  const normalizedRaw = sanitizeNumericText(rawInput, options, fromPaste)
  if (!normalizedRaw) {
    return { formatted: '', normalizedRaw: '', numericValue: null }
  }
  if (normalizedRaw === '-') {
    return { formatted: '-', normalizedRaw: '-', numericValue: null }
  }

  const thousandGrouping = options.thousandGrouping !== false
  const isNeg = normalizedRaw.startsWith('-')
  const unsigned = isNeg ? normalizedRaw.slice(1) : normalizedRaw
  const dotIdx = unsigned.indexOf('.')

  const intDigits = dotIdx === -1 ? unsigned : unsigned.slice(0, dotIdx)
  const fracSuffix = dotIdx === -1 ? '' : unsigned.slice(dotIdx) // includes leading '.'

  const groupedInt = thousandGrouping ? groupThousandsWithCommas(intDigits) : intDigits
  const formatted = `${isNeg ? '-' : ''}${groupedInt}${fracSuffix}`

  const parsed = Number(normalizedRaw)
  const numericValue = Number.isFinite(parsed) ? (Object.is(parsed, -0) ? 0 : parsed) : null
  return { formatted, normalizedRaw, numericValue }
}

/**
 * Formats an external model value (`number | string | null | undefined`) for initial / synced display.
 */
export function formatModelNumberForDisplay(
  value: number | string | null | undefined,
  options: NumberFormatOptions = {}
): string {
  if (value === null || value === undefined || value === '') return ''
  if (typeof value === 'number') {
    if (!Number.isFinite(value)) return ''
    const maxDec = Math.max(0, options.maxDecimals ?? DEFAULT_MAX_DECIMALS)
    const str = options.allowDecimal
      ? Number(value.toFixed(maxDec)).toString()
      : Math.trunc(value).toString()
    return formatNumericDisplay(str, options).formatted
  }
  return formatNumericDisplay(String(value), options).formatted
}

/**
 * Counts meaningful (non-comma) numeric tokens (`0-9`, `.`, leading `-`) before `cursorPos`
 * and maps them back onto the newly formatted string so the caret never jumps when commas are inserted/removed.
 */
export function computeCaretIndexAfterFormat(
  rawBeforeFormat: string,
  rawCursorPos: number,
  formattedAfter: string,
  options: NumberFormatOptions = {}
): number {
  if (!formattedAfter) return 0
  const clampedCursor = Math.max(0, Math.min(rawCursorPos, rawBeforeFormat.length))
  const leftSlice = rawBeforeFormat.slice(0, clampedCursor)
  const sanitizedLeft = sanitizeNumericText(leftSlice, options, false)
  const targetNonCommaChars = sanitizedLeft.length
  if (targetNonCommaChars <= 0) return 0

  let seen = 0
  for (let i = 0; i < formattedAfter.length; i++) {
    if (formattedAfter[i] !== ',') {
      seen += 1
      if (seen === targetNonCommaChars) {
        return i + 1
      }
    }
  }
  return formattedAfter.length
}

/**
 * Full single-step edit handler for `<input>` events: sanitizes, formats with `,` separators,
 * and computes the exact restored caret index.
 */
export function applyFormattedNumberEdit(
  rawText: string,
  rawCursorPos: number,
  options: NumberFormatOptions = {},
  fromPaste = false
): FormattedNumberEditResult {
  const { formatted, normalizedRaw, numericValue } = formatNumericDisplay(rawText, options, fromPaste)
  const caretIndex = computeCaretIndexAfterFormat(rawText, rawCursorPos, formatted, options)
  return {
    formatted,
    normalizedRaw,
    numericValue,
    caretIndex
  }
}

/**
 * Canonicalizes display string on blur (strips dangling trailing decimal `.` or lone `-` or `-0`).
 */
export function finalizeFormattedNumberOnBlur(
  currentDisplay: string,
  options: NumberFormatOptions = {}
): { formatted: string, numericValue: number | null } {
  const trimmed = currentDisplay.trim()
  if (!trimmed || trimmed === '-' || trimmed === '.' || trimmed === '-.') {
    return { formatted: '', numericValue: null }
  }
  const withoutTrailingDot = trimmed.endsWith('.') ? trimmed.slice(0, -1) : trimmed
  const { formatted, numericValue } = formatNumericDisplay(withoutTrailingDot, options)
  if (numericValue === 0) {
    return { formatted: '0', numericValue: 0 }
  }
  return { formatted, numericValue }
}

/**
 * Parses a potentially comma-formatted string (`"34,500,000"`) safely into a JavaScript `number`.
 */
export function parseFormattedNumber(raw: string | number | null | undefined, fallback = 0): number {
  if (typeof raw === 'number') return Number.isFinite(raw) ? raw : fallback
  if (raw === null || raw === undefined) return fallback
  const cleaned = String(raw).replace(/,/g, '').trim()
  if (!cleaned) return fallback
  const n = Number(cleaned)
  return Number.isFinite(n) ? n : fallback
}
