<template>
  <select
    :value="normalizedValue"
    :disabled="disabled"
    :data-testid="testId"
    :aria-label="effectivePlaceholder"
    :class="cn(
      'input tabular-nums font-semibold',
      !normalizedValue ? 'text-[#64748B]' : 'text-[var(--nr-text)]',
      disabled ? 'bg-[#F1F5F9] text-[#94A3B8] cursor-not-allowed' : '',
      invalid ? 'invalid' : ''
    )"
    @change="onSelectChange"
    @blur="emit('blur')"
  >
    <option v-if="!normalizedValue" value="" disabled>
      {{ effectivePlaceholder }}
    </option>
    <option
      v-for="slot in timeSlotOptions"
      :key="slot"
      :value="slot"
    >
      🕒 {{ slot }}
    </option>
  </select>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { cn } from '~/lib/utils'
import { useNori } from '~/composables/useNori'
import { normalizeTime24h, pad2 } from '~/lib/dateTimeFormat'

const HALF_HOUR_TIME_SLOTS_24: readonly string[] = Array.from(
  { length: 48 },
  (_, idx) => `${pad2(Math.floor(idx / 2))}:${idx % 2 === 0 ? '00' : '30'}`
)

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

const normalizedValue = computed(() => normalizeTime24h(props.modelValue) || '')

const effectivePlaceholder = computed(() =>
  props.placeholder || bi('-- Chọn giờ (24h) --', '-- 時刻を選択 (24h) --', '-- Select Time (24h) --')
)

const timeSlotOptions = computed<string[]>(() => {
  const cur = normalizedValue.value
  if (!cur || HALF_HOUR_TIME_SLOTS_24.includes(cur)) {
    return [...HALF_HOUR_TIME_SLOTS_24]
  }
  return [...HALF_HOUR_TIME_SLOTS_24, cur].sort()
})

function onSelectChange(e: Event): void {
  const raw = (e.target as HTMLSelectElement).value
  const norm = normalizeTime24h(raw)
  if (!norm) return
  const changed = norm !== props.modelValue
  emit('update:modelValue', norm)
  emit('input', norm)
  if (changed) {
    emit('change', norm)
  }
}
</script>
