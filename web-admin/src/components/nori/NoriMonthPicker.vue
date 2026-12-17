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
            disabled ? 'text-[#94A3B8]' : isOpen ? 'text-[var(--nr-primary)]' : 'text-[#64748B]'
          )"
        />
        <span
          :class="cn(
            'truncate text-[13.5px]',
            formattedValue ? 'text-[var(--nr-text)] font-medium' : 'text-[#64748B]'
          )"
        >
          {{ formattedValue || bi('Chọn tháng', '月を選択', 'Select month') }}
        </span>
      </div>
    </div>

    <div
      v-if="isOpen && !disabled"
      :class="cn(
        'absolute z-[130] w-[240px] bg-white border border-[#CBD5E1] rounded-[12px] shadow-[0_16px_38px_rgba(15,23,42,0.18)] p-2.5 select-none',
        openUpward ? 'bottom-[calc(100%+4px)]' : 'top-[calc(100%+4px)]',
        alignRight ? 'right-0' : 'left-0'
      )"
    >
      <div class="flex items-center justify-between pb-2 mb-2 border-b border-[#E2E8F0]">
        <button
          type="button"
          class="w-7 h-7 rounded-[6px] inline-flex items-center justify-center text-[#64748B] hover:text-[#0F172A] hover:bg-[#F1F5F9] cursor-pointer border-0 bg-transparent p-0"
          @click.stop="viewYear -= 1"
        >
          <ChevronLeft class="w-4 h-4" />
        </button>
        <span class="text-[13.5px] font-bold text-[#0F172A]">
          {{ lang === 'ja' ? `${viewYear}年` : `${viewYear}` }}
        </span>
        <button
          type="button"
          class="w-7 h-7 rounded-[6px] inline-flex items-center justify-center text-[#64748B] hover:text-[#0F172A] hover:bg-[#F1F5F9] cursor-pointer border-0 bg-transparent p-0"
          @click.stop="viewYear += 1"
        >
          <ChevronRight class="w-4 h-4" />
        </button>
      </div>

      <div class="grid grid-cols-3 gap-1.5">
        <button
          v-for="(mLabel, idx) in monthLabels"
          :key="idx"
          type="button"
          :data-testid="testId ? `${testId}_m_${idx + 1}` : undefined"
          :class="cn(
            'h-8 rounded-[7px] text-[12.5px] font-semibold transition-colors cursor-pointer border-0',
            currentMonthCode(idx + 1) === modelValue
              ? 'bg-[var(--nr-primary)] text-white font-bold'
              : 'bg-[#F8FAFC] text-[#0F172A] hover:bg-[#EFF6FF] hover:text-[var(--nr-primary)]'
          )"
          @click.stop="selectMonth(idx + 1)"
        >
          {{ mLabel }}
        </button>
      </div>

      <div class="mt-2 pt-2 border-t border-[#E2E8F0] flex items-center justify-between">
        <button
          type="button"
          class="px-2.5 py-1 rounded-[6px] text-[12px] font-bold text-[var(--nr-primary)] bg-[#EFF6FF] hover:bg-[#DBEAFE] transition-colors cursor-pointer border-0"
          @click.stop="selectThisMonth"
        >
          {{ bi('Tháng này', '今月', 'This Month') }}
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
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { Calendar, ChevronLeft, ChevronRight } from 'lucide-vue-next'
import { cn } from '~/lib/utils'
import { getRealTodayIso, useNori } from '~/composables/useNori'
import { formatMonthByLang, getMonthShortLabels, pad2, parseIsoYearMonth } from '~/lib/dateTimeFormat'

const props = withDefaults(defineProps<{
  modelValue: string
  disabled?: boolean
  invalid?: boolean
  testId?: string
}>(), {
  disabled: false,
  invalid: false,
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
const openUpward = ref(false)
const alignRight = ref(false)

const currentYm = computed(() => getRealTodayIso().slice(0, 7))
const initial = parseIsoYearMonth(props.modelValue) || parseIsoYearMonth(currentYm.value) || {
  year: 2026,
  month: 12
}
const viewYear = ref(initial.year)

watch(() => props.modelValue, (val) => {
  const p = parseIsoYearMonth(val)
  if (p) viewYear.value = p.year
})

const formattedValue = computed(() => formatMonthByLang(props.modelValue, lang.value))
const monthLabels = computed(() => getMonthShortLabels(lang.value))

function currentMonthCode(month: number): string {
  return `${String(viewYear.value).padStart(4, '0')}-${pad2(month)}`
}

function computePlacement(): void {
  if (!triggerRef.value || typeof window === 'undefined') return
  const rect = triggerRef.value.getBoundingClientRect()
  const spaceBelow = window.innerHeight - rect.bottom
  openUpward.value = spaceBelow < 240 && rect.top > 240
  alignRight.value = rect.left + 244 > window.innerWidth - 12 && rect.right >= 244
}

function openPopover(): void {
  if (props.disabled) return
  const p = parseIsoYearMonth(props.modelValue) || parseIsoYearMonth(currentYm.value)
  if (p) viewYear.value = p.year
  computePlacement()
  isOpen.value = true
}

function closePopover(emitBlurEvent: boolean): void {
  if (!isOpen.value) return
  isOpen.value = false
  if (emitBlurEvent) emit('blur')
}

function toggleOpen(): void {
  if (props.disabled) return
  if (isOpen.value) closePopover(true)
  else openPopover()
}

function selectMonth(month: number): void {
  const nextYm = currentMonthCode(month)
  const changed = nextYm !== props.modelValue
  emit('update:modelValue', nextYm)
  emit('input', nextYm)
  if (changed) emit('change', nextYm)
  closePopover(true)
}

function selectThisMonth(): void {
  const nextYm = currentYm.value
  const changed = nextYm !== props.modelValue
  emit('update:modelValue', nextYm)
  emit('input', nextYm)
  if (changed) emit('change', nextYm)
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
