<template>
  <div class="nr-form-loading-shell" :class="{ 'is-busy': loading || submitting }">
    <!-- Indeterminate Top Loading Progress Bar -->
    <div
      v-if="loading || submitting"
      class="nr-form-progress-track"
      role="progressbar"
      aria-busy="true"
      data-testid="bar_form_loading"
    >
      <div class="nr-form-progress-bar" />
    </div>

    <!-- Mode A: Initial API Fetch Skeleton (Replaces Form Fields Until Ready) -->
    <div
      v-if="loading && !submitting"
      class="nr-form-skeleton-wrap"
      data-testid="skl_form_loading"
      aria-busy="true"
    >
      <div class="nr-skl-status-row">
        <Loader2 class="w-4 h-4 animate-spin text-[#1D4ED8] shrink-0" />
        <span>{{ label || bi('Đang tải dữ liệu biểu mẫu...', 'フォームデータを読み込み中...', 'Loading form data...') }}</span>
      </div>

      <div class="nr-skl-grid" :class="{ 'single-col': singleColumn }">
        <div
          v-for="idx in totalFields"
          :key="idx"
          class="nr-skl-field"
          :class="{ full: !singleColumn && idx === totalFields }"
        >
          <div class="nr-skl-label nr-shimmer" :class="idx % 2 === 0 ? 'w-2/5' : 'w-1/2'" />
          <div
            class="nr-skl-input nr-shimmer"
            :class="!singleColumn && idx === totalFields ? 'is-tall' : ''"
          />
        </div>
      </div>
    </div>

    <!-- Form Content Slot -->
    <div v-show="!loading || submitting" class="nr-form-slot-wrap">
      <slot />

      <!-- Mode B: Submitting / Waiting for API Response (Frosted Skeleton Veil Overlay) -->
      <Transition name="nr-fade">
        <div
          v-if="submitting"
          class="nr-form-submit-veil"
          data-testid="skl_form_submitting"
          aria-busy="true"
        >
          <div class="nr-skl-veil-grid" :class="{ 'single-col': singleColumn }">
            <div
              v-for="idx in Math.min(totalFields, 6)"
              :key="`veil-${idx}`"
              class="nr-skl-field"
              :class="{ full: !singleColumn && idx === Math.min(totalFields, 6) }"
            >
              <div class="nr-skl-label nr-shimmer w-2/5" />
              <div class="nr-skl-input nr-shimmer" />
            </div>
          </div>

          <div class="nr-submit-pill">
            <Loader2 class="w-4 h-4 animate-spin text-[#1D4ED8] shrink-0" />
            <span>{{ submitLabel || bi('Đang xử lý yêu cầu API...', 'APIリクエストを処理中...', 'Processing API request...') }}</span>
          </div>
        </div>
      </Transition>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { Loader2 } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'

const props = withDefaults(
  defineProps<{
    loading?: boolean
    submitting?: boolean
    rows?: number
    singleColumn?: boolean
    label?: string
    submitLabel?: string
  }>(),
  {
    loading: false,
    submitting: false,
    rows: 4,
    singleColumn: false,
    label: '',
    submitLabel: ''
  }
)

const { bi } = useNori()

const totalFields = computed(() => {
  if (props.singleColumn) return Math.max(2, props.rows)
  return Math.max(3, props.rows * 2 - 1)
})
</script>
