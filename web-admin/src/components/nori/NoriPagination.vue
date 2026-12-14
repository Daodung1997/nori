<template>
  <div class="nr-pager">
    <div class="nr-pager-left">
      <span class="nr-pager-lbl">{{ bi('Hiển thị:', '表示件数:', 'Rows per page:') }}</span>
      <select
        class="input nr-pager-sel"
        :data-testid="sizeTestId"
        :value="pageSize"
        @change="onSizeChange"
      >
        <option v-for="opt in sizeOptions" :key="opt" :value="opt">
          {{ bi(`${opt} / trang`, `${opt}件 / ページ`, `${opt} / page`) }}
        </option>
      </select>
      <span class="nr-pager-info">{{ infoText }}</span>
    </div>
    <div class="nr-pager-nav" :data-testid="barTestId">
      <button
        type="button"
        class="nr-pg-btn"
        :disabled="page <= 1"
        @click="$emit('update:page', page - 1)"
      >
        {{ bi('‹ Trước', '‹ 前へ', '‹ Prev') }}
      </button>
      <template v-for="(p, idx) in pageButtons" :key="idx">
        <span v-if="p === '...'" class="nr-pg-dots">…</span>
        <button
          v-else
          type="button"
          class="nr-pg-btn"
          :class="{ active: p === page }"
          @click="$emit('update:page', p)"
        >
          {{ p }}
        </button>
      </template>
      <button
        type="button"
        class="nr-pg-btn"
        :disabled="page >= totalPages"
        @click="$emit('update:page', page + 1)"
      >
        {{ bi('Sau ›', '次へ ›', 'Next ›') }}
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useNori } from '~/composables/useNori'

const props = withDefaults(
  defineProps<{
    total: number
    page: number
    pageSize: number
    sizeTestId?: string
    barTestId?: string
  }>(),
  {
    sizeTestId: 'sel_page_size',
    barTestId: 'bar_pagination'
  }
)

const emit = defineEmits<{
  'update:page': [value: number]
  'update:pageSize': [value: number]
}>()

const { bi } = useNori()

const sizeOptions = computed<number[]>(() => {
  const base = [10, 20, 50, 100]
  const cur = Number(props.pageSize)
  if (cur > 0 && !base.includes(cur)) {
    base.push(cur)
    base.sort((a, b) => a - b)
  }
  return base
})

const totalPages = computed(() => Math.max(1, Math.ceil(props.total / Math.max(1, props.pageSize))))

const infoText = computed(() => {
  if (props.total === 0) {
    return bi('Hiển thị 0–0 / 0 bản ghi', '全 0 件中 0〜0 件を表示', 'Showing 0–0 of 0 records')
  }
  const start = (props.page - 1) * props.pageSize + 1
  const end = Math.min(props.total, start + props.pageSize - 1)
  return bi(
    `Hiển thị ${start}–${end} / ${props.total} bản ghi`,
    `全 ${props.total} 件中 ${start}〜${end} 件を表示`,
    `Showing ${start}–${end} of ${props.total} records`
  )
})

const pageButtons = computed<(number | '...')[]>(() => {
  const out: (number | '...')[] = []
  const tp = totalPages.value
  for (let p = 1; p <= tp; p++) {
    if (p === 1 || p === tp || Math.abs(p - props.page) <= 1) {
      out.push(p)
    } else if (out[out.length - 1] !== '...') {
      out.push('...')
    }
  }
  return out
})

function onSizeChange(e: Event) {
  const target = e.target as HTMLSelectElement
  const nextSize = Number(target.value) || 10
  emit('update:pageSize', nextSize)
  emit('update:page', 1)
}
</script>
