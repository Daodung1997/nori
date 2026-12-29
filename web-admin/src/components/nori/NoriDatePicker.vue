<template>
  <div ref="rootRef" class="relative w-full min-w-0">
    <div
      ref="triggerRef"
      role="combobox"
      :tabindex="disabled ? -1 : 0"
      :aria-expanded="isOpen"
      :aria-disabled="disabled"
      :data-testid="testId"
      :class="cn(
        'input flex items-center justify-between gap-1.5 select-none transition-colors',
        disabled ? 'bg-[#F1F5F9] text-[#94A3B8] cursor-not-allowed' : 'cursor-pointer hover:border-[#94A3B8]',
        isOpen && !disabled && !invalid ? 'border-[var(--nr-primary)] ring-3 ring-[#1D4ED8]/15' : '',
        invalid ? 'invalid' : ''
      )"
      @click="toggleOpen"
      @keydown="onTriggerKeydown"
    >
      <div class="flex items-center gap-1.5 min-w-0 flex-1 overflow-hidden">
        <Calendar
          :class="cn(
            'w-3.5 h-3.5 shrink-0',
            disabled
              ? 'text-[#94A3B8]'
              : selectedDayMeta.isHoliday
                ? 'text-[#BE123C]'
                : selectedDayMeta.isSunday
                  ? 'text-[#DC2626]'
                  : isOpen
                    ? 'text-[var(--nr-primary)]'
                    : 'text-[#64748B]'
          )"
        />
        <span
          :class="cn(
            'truncate text-[13.5px]',
            formattedValue
              ? selectedDayMeta.isHoliday
                ? 'text-[#9F1239] font-bold'
                : selectedDayMeta.isSunday
                  ? 'text-[#DC2626] font-bold'
                  : 'text-[var(--nr-text)] font-medium'
              : 'text-[#64748B]'
          )"
          :title="selectedTooltip || formattedValue || effectivePlaceholder"
        >
          {{ formattedValue || effectivePlaceholder }}
        </span>
        <span
          v-if="formattedValue && selectedDayMeta.isHoliday"
          data-testid="badge_datepicker_holiday"
          class="shrink-0 inline-flex items-center gap-0.5 px-1.5 py-0.2 rounded bg-[#FFE4E6] text-[#9F1239] border border-[#FDA4AF] text-[10px] font-extrabold leading-tight"
          :title="selectedDayMeta.holidayFullName"
        >
          🇻🇳 {{ selectedDayMeta.holidayShortLabel }}
        </span>
        <span
          v-else-if="formattedValue && selectedDayMeta.isSunday"
          data-testid="badge_datepicker_sunday"
          class="shrink-0 inline-flex items-center px-1.5 py-0.2 rounded bg-[#FEF2F2] text-[#DC2626] border border-[#FECACA] text-[10px] font-extrabold leading-tight"
        >
          {{ selectedDayMeta.weekdayShort }}
        </span>
      </div>

      <button
        v-if="clearable && modelValue && !disabled"
        type="button"
        class="w-5 h-5 rounded-full inline-flex items-center justify-center text-[#64748B] hover:text-[#DC2626] hover:bg-[#FEE2E2] transition-colors cursor-pointer border-0 bg-transparent p-0 shrink-0"
        :data-testid="testId ? `${testId}_clear` : undefined"
        :title="bi('Xóa ngày', '日付をクリア', 'Clear date')"
        @click.stop="clearValue"
      >
        <X class="w-3.5 h-3.5" />
      </button>
    </div>

    <div
      v-if="isOpen && !disabled"
      :class="cn(
        'absolute z-[130] w-[294px] bg-white border border-[#CBD5E1] rounded-[12px] shadow-[0_16px_38px_rgba(15,23,42,0.18)] p-2.5 select-none',
        openUpward ? 'bottom-[calc(100%+4px)]' : 'top-[calc(100%+4px)]',
        alignRight ? 'right-0' : 'left-0'
      )"
    >
      <!-- Header: Year/Month Navigation -->
      <div class="flex items-center justify-between gap-1 pb-2 mb-2 border-b border-[#E2E8F0]">
        <div class="flex items-center gap-0.5">
          <button
            type="button"
            class="w-6 h-6 rounded-[6px] inline-flex items-center justify-center text-[#64748B] hover:text-[#0F172A] hover:bg-[#F1F5F9] cursor-pointer border-0 bg-transparent p-0"
            :title="bi('Năm trước', '前年', 'Previous year')"
            @click.stop="shiftYear(-1)"
          >
            <ChevronsLeft class="w-3.5 h-3.5" />
          </button>
          <button
            v-if="!pickingMonth"
            type="button"
            class="w-6 h-6 rounded-[6px] inline-flex items-center justify-center text-[#64748B] hover:text-[#0F172A] hover:bg-[#F1F5F9] cursor-pointer border-0 bg-transparent p-0"
            :title="bi('Tháng trước', '前月', 'Previous month')"
            @click.stop="shiftMonth(-1)"
          >
            <ChevronLeft class="w-3.5 h-3.5" />
          </button>
        </div>

        <button
          type="button"
          class="px-2 py-0.5 rounded-[6px] text-[13px] font-bold text-[#0F172A] hover:bg-[#EFF6FF] hover:text-[var(--nr-primary)] transition-colors cursor-pointer border-0 bg-transparent"
          @click.stop="pickingMonth = !pickingMonth"
        >
          {{ pickingMonth ? `${viewYear}` : headerTitle }}
        </button>

        <div class="flex items-center gap-0.5">
          <button
            v-if="!pickingMonth"
            type="button"
            class="w-6 h-6 rounded-[6px] inline-flex items-center justify-center text-[#64748B] hover:text-[#0F172A] hover:bg-[#F1F5F9] cursor-pointer border-0 bg-transparent p-0"
            :title="bi('Tháng sau', '翌月', 'Next month')"
            @click.stop="shiftMonth(1)"
          >
            <ChevronRight class="w-3.5 h-3.5" />
          </button>
          <button
            type="button"
            class="w-6 h-6 rounded-[6px] inline-flex items-center justify-center text-[#64748B] hover:text-[#0F172A] hover:bg-[#F1F5F9] cursor-pointer border-0 bg-transparent p-0"
            :title="bi('Năm sau', '翌年', 'Next year')"
            @click.stop="shiftYear(1)"
          >
            <ChevronsRight class="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      <!-- Quick 12-Month Grid -->
      <div v-if="pickingMonth" class="grid grid-cols-3 gap-1.5 py-1">
        <button
          v-for="(mLabel, idx) in monthLabels"
          :key="idx"
          type="button"
          :class="cn(
            'h-8 rounded-[7px] text-[12.5px] font-semibold transition-colors cursor-pointer border-0',
            viewMonth === idx + 1
              ? 'bg-[var(--nr-primary)] text-white font-bold'
              : 'bg-[#F8FAFC] text-[#0F172A] hover:bg-[#EFF6FF] hover:text-[var(--nr-primary)]'
          )"
          @click.stop="chooseMonth(idx + 1)"
        >
          {{ mLabel }}
        </button>
      </div>

      <!-- Weekday Headers & 42-Day Calendar Grid -->
      <template v-else>
        <div class="grid grid-cols-7 gap-0.5 mb-1">
          <div
            v-for="(wd, idx) in weekdayHeaders"
            :key="wd"
            :class="cn(
              'h-6 flex items-center justify-center text-[11px] font-bold rounded-[5px]',
              idx === 6 ? 'bg-[#FEF2F2] text-[#DC2626]' : idx === 5 ? 'text-[#2563EB]' : 'text-[#64748B]'
            )"
          >
            {{ wd }}
          </div>
        </div>

        <div class="grid grid-cols-7 gap-0.5">
          <button
            v-for="cell in calendarCells"
            :key="cell.iso"
            type="button"
            :disabled="isOutOfBounds(cell.iso)"
            :data-testid="testId ? `${testId}_day_${cell.iso}` : undefined"
            :data-holiday="cell.isHoliday ? 'true' : undefined"
            :data-sunday="cell.isSunday ? 'true' : undefined"
            :title="buildDayColumnTooltip(cell.iso, lang)"
            :class="cn(
              'relative h-8 rounded-[7px] text-[12.5px] inline-flex flex-col items-center justify-center transition-colors border-0 bg-transparent leading-none',
              isOutOfBounds(cell.iso)
                ? 'opacity-30 cursor-not-allowed text-[#94A3B8]'
                : 'cursor-pointer',
              cell.iso === modelValue
                ? cell.isHoliday
                  ? 'bg-[#BE123C]! text-white! font-extrabold shadow-xs'
                  : cell.isSunday
                    ? 'bg-[#DC2626]! text-white! font-extrabold shadow-xs'
                    : 'bg-[var(--nr-primary)]! text-white! font-bold shadow-xs'
                : cell.isHoliday && cell.inMonth
                  ? 'bg-[#FFE4E6]! text-[#BE123C]! font-extrabold ring-1 ring-inset ring-[#FDA4AF] hover:bg-[#FECDD3]!'
                  : cell.isHoliday && !cell.inMonth
                    ? 'bg-[#FFF1F2]! text-[#E11D48]/70! font-bold hover:bg-[#FFE4E6]!'
                    : cell.isSunday && cell.inMonth
                      ? 'bg-[#FEF2F2]! text-[#DC2626]! font-bold hover:bg-[#FEE2E2]!'
                      : cell.isSunday && !cell.inMonth
                        ? 'bg-[#FEF2F2]/55! text-[#EF4444]/60! font-bold hover:bg-[#FEF2F2]!'
                        : cell.iso === todayIso
                          ? 'ring-1 ring-[var(--nr-primary)] text-[var(--nr-primary)] font-bold hover:bg-[#EFF6FF]'
                          : !cell.inMonth
                            ? 'text-[#94A3B8] hover:bg-[#F8FAFC]'
                            : cell.isSaturday
                              ? 'text-[#2563EB] font-medium hover:bg-[#EFF6FF]'
                              : 'text-[#0F172A] font-medium hover:bg-[#EFF6FF]'
            )"
            @click.stop="selectIso(cell.iso)"
          >
            <span>{{ cell.day }}</span>
            <span
              v-if="cell.isHoliday"
              :class="cn(
                'w-1 h-1 rounded-full mt-0.5',
                cell.iso === modelValue ? 'bg-white' : 'bg-[#BE123C]'
              )"
            />
          </button>
        </div>

        <!-- Legend & Viewed-Month Vietnam Public Holidays Banner -->
        <div class="mt-2 pt-1.5 border-t border-dashed border-[#E2E8F0] space-y-1">
          <div class="flex items-center justify-between gap-1 text-[10.5px] font-bold text-[#64748B]">
            <span class="inline-flex items-center gap-1">
              <span class="w-2.5 h-2.5 rounded-[3px] bg-[#FFE4E6] border border-[#FDA4AF] inline-block" />
              <span class="text-[#9F1239]">{{ bi('Nghỉ lễ VN', 'ベトナム祝日', 'VN Holiday') }}</span>
            </span>
            <span class="inline-flex items-center gap-1">
              <span class="w-2.5 h-2.5 rounded-[3px] bg-[#FEF2F2] border border-[#FECACA] inline-block" />
              <span class="text-[#DC2626]">{{ bi('Chủ nhật', '日曜日', 'Sunday') }}</span>
            </span>
          </div>
          <div
            v-if="monthHolidaySummaries.length"
            data-testid="box_datepicker_month_holidays"
            class="px-2 py-1 rounded-[6px] bg-[#FFF1F2] border border-[#FECDD3] text-[10.5px] text-[#9F1239] space-y-0.5 max-h-[64px] overflow-y-auto"
          >
            <div
              v-for="item in monthHolidaySummaries"
              :key="item.key"
              class="flex items-center justify-between gap-1 leading-snug"
            >
              <span class="font-extrabold shrink-0">🇻🇳 {{ item.dateLabel }}</span>
              <span class="truncate font-semibold text-right">{{ item.title }}</span>
            </div>
          </div>
        </div>
      </template>

      <!-- Footer: Today & Clear/Close -->
      <div class="mt-2 pt-2 border-t border-[#E2E8F0] flex items-center justify-between gap-2">
        <button
          type="button"
          class="px-2.5 py-1 rounded-[6px] text-[12px] font-bold text-[var(--nr-primary)] bg-[#EFF6FF] hover:bg-[#DBEAFE] transition-colors cursor-pointer border-0"
          :data-testid="testId ? `${testId}_today` : undefined"
          :disabled="isOutOfBounds(todayIso)"
          @click.stop="selectIso(todayIso)"
        >
          {{ bi('Hôm nay', '今日', 'Today') }}
        </button>

        <div class="flex items-center gap-1">
          <button
            v-if="clearable && modelValue"
            type="button"
            class="px-2 py-1 rounded-[6px] text-[12px] font-semibold text-[#DC2626] hover:bg-[#FEE2E2] transition-colors cursor-pointer border-0 bg-transparent"
            @click.stop="clearValue"
          >
            {{ bi('Xóa', 'クリア', 'Clear') }}
          </button>
          <button
            type="button"
            class="px-2 py-1 rounded-[6px] text-[12px] font-semibold text-[#64748B] hover:text-[#0F172A] hover:bg-[#F1F5F9] transition-colors cursor-pointer border-0 bg-transparent"
            @click.stop="closePopover(true)"
          >
            {{ bi('Đóng', '閉じる', 'Close') }}
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { Calendar, ChevronLeft, ChevronRight, ChevronsLeft, ChevronsRight, X } from 'lucide-vue-next'
import { cn } from '~/lib/utils'
import { getRealTodayIso, useNori } from '~/composables/useNori'
import {
  buildCalendarCells,
  formatCalendarHeaderByLang,
  formatDateByLang,
  getMonthShortLabels,
  getWeekdayHeaders,
  pad2,
  parseIsoDate
} from '~/lib/dateTimeFormat'
import {
  buildDayColumnTooltip,
  getDayOffVisualMeta,
  getVnHolidaysInMonth,
  holidayNameByLang
} from '~/lib/vnHolidays'

const props = withDefaults(defineProps<{
  modelValue: string
  placeholder?: string
  disabled?: boolean
  invalid?: boolean
  clearable?: boolean
  min?: string
  max?: string
  testId?: string
}>(), {
  placeholder: '',
  disabled: false,
  invalid: false,
  clearable: false,
  min: '',
  max: '',
  testId: undefined
})

const emit = defineEmits<{
  (e: 'update:modelValue', value: string): void
  (e: 'input', value: string): void
  (e: 'change', value: string): void
  (e: 'blur'): void
}>()

const { lang, bi } = useNori()

const rootRef = ref<HTMLElement | null>(null)
const triggerRef = ref<HTMLElement | null>(null)
const isOpen = ref(false)
const pickingMonth = ref(false)
const openUpward = ref(false)
const alignRight = ref(false)

const todayIso = computed(() => getRealTodayIso())
const initialParsed = parseIsoDate(props.modelValue) || parseIsoDate(todayIso.value) || {
  year: 2026,
  month: 12,
  day: 17
}
const viewYear = ref(initialParsed.year)
const viewMonth = ref(initialParsed.month)

watch(() => props.modelValue, (val) => {
  const p = parseIsoDate(val)
  if (p) {
    viewYear.value = p.year
    viewMonth.value = p.month
  }
})

const effectivePlaceholder = computed(() => {
  if (props.placeholder) return props.placeholder
  return bi('dd/mm/yyyy', 'yyyy年mm月dd日', 'Select date')
})

const formattedValue = computed(() => formatDateByLang(props.modelValue, lang.value))
const selectedDayMeta = computed(() => getDayOffVisualMeta(props.modelValue, lang.value))
const selectedTooltip = computed(() =>
  props.modelValue ? buildDayColumnTooltip(props.modelValue, lang.value) : ''
)
const headerTitle = computed(() => formatCalendarHeaderByLang(viewYear.value, viewMonth.value, lang.value))
const weekdayHeaders = computed(() => getWeekdayHeaders(lang.value))
const monthLabels = computed(() => getMonthShortLabels(lang.value))
const calendarCells = computed(() => buildCalendarCells(viewYear.value, viewMonth.value))

const monthHolidaySummaries = computed(() => {
  const list = getVnHolidaysInMonth(viewYear.value, viewMonth.value)
  if (!list.length) return []
  const grouped: Array<{ key: string; startDay: number; endDay: number; month: number; title: string }> = []
  for (const h of list) {
    const day = Number(h.iso.slice(8, 10))
    const mon = Number(h.iso.slice(5, 7))
    const baseTitle = holidayNameByLang(h, lang.value)
    const prev = grouped[grouped.length - 1]
    if (prev && prev.title === baseTitle && day === prev.endDay + 1) {
      prev.endDay = day
    } else {
      grouped.push({ key: h.iso, startDay: day, endDay: day, month: mon, title: baseTitle })
    }
  }
  return grouped.map(g => ({
    key: g.key,
    dateLabel: g.startDay === g.endDay
      ? `${pad2(g.startDay)}/${pad2(g.month)}`
      : `${pad2(g.startDay)}–${pad2(g.endDay)}/${pad2(g.month)}`,
    title: g.title
  }))
})

function isOutOfBounds(iso: string): boolean {
  if (props.min && iso < props.min) return true
  if (props.max && iso > props.max) return true
  return false
}

function computePlacement(): void {
  if (!triggerRef.value || typeof window === 'undefined') return
  const rect = triggerRef.value.getBoundingClientRect()
  const spaceBelow = window.innerHeight - rect.bottom
  openUpward.value = spaceBelow < 320 && rect.top > 320
  alignRight.value = rect.left + 284 > window.innerWidth - 12 && rect.right >= 284
}

function openPopover(): void {
  if (props.disabled) return
  const p = parseIsoDate(props.modelValue) || parseIsoDate(todayIso.value)
  if (p) {
    viewYear.value = p.year
    viewMonth.value = p.month
  }
  pickingMonth.value = false
  computePlacement()
  isOpen.value = true
}

function closePopover(emitBlurEvent: boolean): void {
  if (!isOpen.value) return
  isOpen.value = false
  pickingMonth.value = false
  if (emitBlurEvent) {
    emit('blur')
  }
}

function toggleOpen(): void {
  if (props.disabled) return
  if (isOpen.value) {
    closePopover(true)
  } else {
    openPopover()
  }
}

function shiftMonth(delta: number): void {
  let m = viewMonth.value + delta
  let y = viewYear.value
  if (m < 1) {
    m = 12
    y -= 1
  } else if (m > 12) {
    m = 1
    y += 1
  }
  viewYear.value = y
  viewMonth.value = m
}

function shiftYear(delta: number): void {
  viewYear.value = Math.min(2100, Math.max(1970, viewYear.value + delta))
}

function chooseMonth(month: number): void {
  viewMonth.value = month
  pickingMonth.value = false
}

function selectIso(iso: string): void {
  if (isOutOfBounds(iso)) return
  const changed = iso !== props.modelValue
  emit('update:modelValue', iso)
  emit('input', iso)
  if (changed) {
    emit('change', iso)
  }
  closePopover(true)
}

function clearValue(): void {
  const changed = props.modelValue !== ''
  emit('update:modelValue', '')
  emit('input', '')
  if (changed) {
    emit('change', '')
  }
  closePopover(true)
}

function onTriggerKeydown(e: KeyboardEvent): void {
  if (props.disabled) return
  if (e.key === 'Enter' || e.key === ' ' || e.key === 'ArrowDown') {
    e.preventDefault()
    if (!isOpen.value) openPopover()
  } else if (e.key === 'Escape' && isOpen.value) {
    e.preventDefault()
    closePopover(true)
  }
}

function onDocumentPointerDown(e: MouseEvent): void {
  if (!isOpen.value || !rootRef.value) return
  if (!rootRef.value.contains(e.target as Node)) {
    closePopover(true)
  }
}

onMounted(() => {
  if (typeof document !== 'undefined') {
    document.addEventListener('mousedown', onDocumentPointerDown)
  }
})

onBeforeUnmount(() => {
  if (typeof document !== 'undefined') {
    document.removeEventListener('mousedown', onDocumentPointerDown)
  }
})
</script>
