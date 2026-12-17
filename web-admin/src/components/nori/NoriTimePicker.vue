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
        <Clock
          :class="cn(
            'w-3.5 h-3.5 shrink-0',
            disabled ? 'text-[#94A3B8]' : isOpen ? 'text-[var(--nr-primary)]' : 'text-[#64748B]'
          )"
        />
        <span
          :class="cn(
            'truncate text-[13.5px] tabular-nums',
            displayValue ? 'text-[var(--nr-text)] font-semibold' : 'text-[#64748B]'
          )"
        >
          {{ displayValue || effectivePlaceholder }}
        </span>
      </div>

      <span class="text-[10px] font-bold text-[#64748B] bg-[#F1F5F9] px-1.5 py-0.5 rounded shrink-0">
        24h
      </span>
    </div>

    <div
      v-if="isOpen && !disabled"
      :class="cn(
        'absolute z-[130] w-[248px] bg-white border border-[#CBD5E1] rounded-[12px] shadow-[0_16px_38px_rgba(15,23,42,0.18)] p-2.5 select-none',
        openUpward ? 'bottom-[calc(100%+4px)]' : 'top-[calc(100%+4px)]',
        alignRight ? 'right-0' : 'left-0'
      )"
    >
      <!-- Direct 24h manual input header -->
      <div class="flex items-center justify-between gap-2 pb-2 mb-2 border-b border-[#E2E8F0]">
        <span class="text-[11.5px] font-bold text-[#334155]">
          {{ bi('Chọn giờ (24h)', '時刻選択 (24時間)', '24-Hour Time') }}
        </span>
        <input
          ref="manualInputRef"
          v-model="manualText"
          type="text"
          maxlength="5"
          placeholder="HH:mm"
          class="w-[74px] h-7 px-2 text-center text-[13px] font-bold tabular-nums bg-[#F8FAFC] border border-[#CBD5E1] rounded-[6px] text-[#0F172A] focus:outline-none focus:border-[var(--nr-primary)] focus:bg-white"
          :data-testid="testId ? `${testId}_manual` : undefined"
          @keydown.enter.prevent="commitManualText"
          @blur="onManualBlur"
        >
      </div>

      <!-- 2-Column 24-Hour & Minute Selector (Zero AM/PM) -->
      <div class="grid grid-cols-2 gap-2">
        <div class="flex flex-col">
          <div class="text-[11px] font-bold text-[#64748B] text-center pb-1">
            {{ bi('Giờ (00–23)', '時 (00–23)', 'Hour (00–23)') }}
          </div>
          <div class="h-[164px] overflow-y-auto border border-[#E2E8F0] rounded-[8px] p-1 grid grid-cols-2 gap-0.5">
            <button
              v-for="hh in HOURS_24"
              :key="hh"
              type="button"
              :data-testid="testId ? `${testId}_hr_${hh}` : undefined"
              :class="cn(
                'h-7 rounded-[5px] text-[12.5px] tabular-nums transition-colors cursor-pointer border-0',
                selectedHour === hh
                  ? 'bg-[var(--nr-primary)] text-white font-bold'
                  : 'bg-transparent text-[#0F172A] font-medium hover:bg-[#EFF6FF]'
              )"
              @click.stop="pickHour(hh)"
            >
              {{ hh }}
            </button>
          </div>
        </div>

        <div class="flex flex-col">
          <div class="text-[11px] font-bold text-[#64748B] text-center pb-1">
            {{ bi('Phút (00–55)', '分 (00–55)', 'Min (00–55)') }}
          </div>
          <div class="h-[164px] overflow-y-auto border border-[#E2E8F0] rounded-[8px] p-1 grid grid-cols-2 gap-0.5 content-start">
            <button
              v-for="mm in minuteOptions"
              :key="mm"
              type="button"
              :data-testid="testId ? `${testId}_min_${mm}` : undefined"
              :class="cn(
                'h-7 rounded-[5px] text-[12.5px] tabular-nums transition-colors cursor-pointer border-0',
                selectedMinute === mm
                  ? 'bg-[var(--nr-primary)] text-white font-bold'
                  : 'bg-transparent text-[#0F172A] font-medium hover:bg-[#EFF6FF]'
              )"
              @click.stop="pickMinute(mm)"
            >
              {{ mm }}
            </button>
          </div>
        </div>
      </div>

      <!-- Common Shift Quick Presets -->
      <div class="mt-2 pt-2 border-t border-[#E2E8F0] flex flex-wrap gap-1">
        <button
          v-for="preset in QUICK_PRESETS"
          :key="preset"
          type="button"
          :class="cn(
            'px-1.5 py-0.5 rounded-[5px] text-[11px] font-bold tabular-nums transition-colors cursor-pointer border',
            displayValue === preset
              ? 'bg-[var(--nr-primary)] text-white border-[var(--nr-primary)]'
              : 'bg-[#F8FAFC] text-[#334155] border-[#E2E8F0] hover:bg-[#EFF6FF] hover:text-[var(--nr-primary)]'
          )"
          @click.stop="applyTime(preset, true)"
        >
          {{ preset }}
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { Clock } from 'lucide-vue-next'
import { cn } from '~/lib/utils'
import { useNori } from '~/composables/useNori'
import { normalizeTime24h, pad2 } from '~/lib/dateTimeFormat'

const HOURS_24 = Array.from({ length: 24 }, (_, i) => pad2(i))
const BASE_MINUTES = Array.from({ length: 12 }, (_, i) => pad2(i * 5))
const QUICK_PRESETS = ['07:30', '08:00', '12:00', '13:30', '17:30', '18:00'] as const

const props = withDefaults(defineProps<{
  modelValue: string
  placeholder?: string
  disabled?: boolean
  invalid?: boolean
  testId?: string
}>(), {
  placeholder: '',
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

const { bi } = useNori()

const rootRef = ref<HTMLElement | null>(null)
const triggerRef = ref<HTMLElement | null>(null)
const manualInputRef = ref<HTMLInputElement | null>(null)
const isOpen = ref(false)
const openUpward = ref(false)
const alignRight = ref(false)

const displayValue = computed(() => normalizeTime24h(props.modelValue) || '')
const manualText = ref(displayValue.value)
const draftHour = ref(displayValue.value ? displayValue.value.slice(0, 2) : '08')
const draftMinute = ref(displayValue.value ? displayValue.value.slice(3, 5) : '00')

watch(displayValue, (val) => {
  manualText.value = val
  if (val) {
    draftHour.value = val.slice(0, 2)
    draftMinute.value = val.slice(3, 5)
  }
})

const effectivePlaceholder = computed(() => {
  if (props.placeholder) return props.placeholder
  return bi('HH:mm', 'HH:mm', 'HH:mm')
})

const selectedHour = computed(() => draftHour.value)
const selectedMinute = computed(() => draftMinute.value)

const minuteOptions = computed(() => {
  const curMin = selectedMinute.value
  if (!curMin || BASE_MINUTES.includes(curMin)) return BASE_MINUTES
  return [...BASE_MINUTES, curMin].sort()
})

function computePlacement(): void {
  if (!triggerRef.value || typeof window === 'undefined') return
  const rect = triggerRef.value.getBoundingClientRect()
  const spaceBelow = window.innerHeight - rect.bottom
  openUpward.value = spaceBelow < 285 && rect.top > 285
  alignRight.value = rect.left + 252 > window.innerWidth - 12 && rect.right >= 252
}

function openPopover(): void {
  if (props.disabled) return
  const cur = displayValue.value || '08:00'
  manualText.value = cur
  draftHour.value = cur.slice(0, 2)
  draftMinute.value = cur.slice(3, 5)
  computePlacement()
  isOpen.value = true
}

function closePopover(emitBlurEvent: boolean): void {
  if (!isOpen.value) return
  isOpen.value = false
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

function applyTime(nextVal: string, shouldClose: boolean): void {
  const norm = normalizeTime24h(nextVal)
  if (!norm) return
  const changed = norm !== props.modelValue
  manualText.value = norm
  draftHour.value = norm.slice(0, 2)
  draftMinute.value = norm.slice(3, 5)
  emit('update:modelValue', norm)
  emit('input', norm)
  if (changed) {
    emit('change', norm)
  }
  if (shouldClose) {
    closePopover(true)
  }
}

function pickHour(hh: string): void {
  draftHour.value = hh
  applyTime(`${hh}:${draftMinute.value || '00'}`, false)
}

function pickMinute(mm: string): void {
  draftMinute.value = mm
  applyTime(`${draftHour.value || '08'}:${mm}`, true)
}

function commitManualText(): void {
  const norm = normalizeTime24h(manualText.value)
  if (norm) {
    applyTime(norm, true)
  } else {
    manualText.value = displayValue.value
  }
}

function onManualBlur(): void {
  const norm = normalizeTime24h(manualText.value)
  if (norm && norm !== props.modelValue) {
    applyTime(norm, false)
  } else {
    manualText.value = displayValue.value
  }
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
