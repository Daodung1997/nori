<template>
  <div
    v-if="count > 0"
    data-testid="bar_bulk_selection"
    class="px-4 py-2 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2 text-[13px]"
  >
    <div class="flex items-center gap-3">
      <span
        data-testid="badge_bulk_selected_count"
        class="font-semibold text-slate-800"
      >
        {{ bi(`Đã chọn ${count} bản ghi`, `${count}件を選択中`, `${count} selected`) }}
      </span>

      <button
        type="button"
        data-testid="btn_bulk_clear"
        class="border-0 bg-transparent p-0 text-[12.5px] text-slate-500 hover:text-slate-800 underline cursor-pointer"
        :disabled="busy"
        @click="emit('clear')"
      >
        {{ bi('Bỏ chọn', '選択解除', 'Clear') }}
      </button>
    </div>

    <button
      type="button"
      data-testid="btn_bulk_delete"
      class="btn btn-sm btn-danger"
      :disabled="busy"
      @click="emit('deleteSelected')"
    >
      <Loader2 v-if="busy" class="w-3.5 h-3.5 animate-spin shrink-0" />
      <Trash2 v-else class="w-3.5 h-3.5 shrink-0" />
      <span>
        {{ busy
          ? bi('Đang xóa...', '削除中...', 'Deleting...')
          : (deleteLabel || bi(`Xóa đã chọn (${count})`, `選択した${count}件を削除`, `Delete (${count})`)) }}
      </span>
    </button>
  </div>
</template>

<script setup lang="ts">
import { Loader2, Trash2 } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'

defineProps<{
  count: number
  busy?: boolean
  label?: string
  deleteLabel?: string
}>()

const emit = defineEmits<{
  clear: []
  deleteSelected: []
}>()

const { bi } = useNori()
</script>
