<template>
  <div class="rounded-xl border border-slate-200 bg-slate-50/90 p-2.5 space-y-2">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <span class="text-[11.5px] font-bold text-slate-600">
        {{ bi('Đang chọn vị trí cho:', '選択対象のポイント:', 'Picking location for:') }}
      </span>
      <div class="inline-flex flex-wrap items-center gap-1.5">
        <button
          type="button"
          data-testid="btn_map_slot_pickup"
          class="inline-flex items-center gap-1 rounded-lg px-2.5 py-1 text-[12px] font-bold border transition-colors cursor-pointer"
          :class="
            isSlotActive('pickup')
              ? 'bg-emerald-600 text-white border-emerald-600 shadow-xs'
              : 'bg-white text-slate-700 border-slate-200 hover:bg-emerald-50 hover:border-emerald-300'
          "
          @click="emit('selectSlot', { kind: 'pickup' })"
        >
          <span>🟢 {{ bi('Điểm đón', '迎車場所', 'Pickup') }}</span>
        </button>
        <button
          type="button"
          data-testid="btn_map_slot_dropoff"
          class="inline-flex items-center gap-1 rounded-lg px-2.5 py-1 text-[12px] font-bold border transition-colors cursor-pointer"
          :class="
            isSlotActive('dropoff')
              ? 'bg-rose-600 text-white border-rose-600 shadow-xs'
              : 'bg-white text-slate-700 border-slate-200 hover:bg-rose-50 hover:border-rose-300'
          "
          @click="emit('selectSlot', { kind: 'dropoff' })"
        >
          <span>🏁 {{ bi('Điểm trả', '降車場所', 'Drop-off') }}</span>
        </button>
        <button
          type="button"
          data-testid="btn_map_slot_add"
          class="inline-flex items-center gap-1 rounded-lg px-2.5 py-1 text-[12px] font-bold border transition-colors cursor-pointer"
          :class="
            activeSlot.kind === 'add'
              ? 'bg-blue-600 text-white border-blue-600 shadow-xs'
              : 'bg-white text-slate-700 border-slate-200 hover:bg-blue-50 hover:border-blue-300'
          "
          @click="emit('selectSlot', { kind: 'add' })"
        >
          <Plus class="w-3.5 h-3.5" />
          <span>{{ bi('Thêm điểm dừng', '経由地を追加', 'Add Stop') }}</span>
        </button>
      </div>
    </div>

    <!-- Current Route Stops Preview Pills -->
    <div
      v-if="currentStops.length > 0"
      class="flex flex-wrap items-center gap-1.5 pt-1 border-t border-slate-200/80"
    >
      <span class="text-[11px] font-semibold text-slate-500">
        {{ bi('Lộ trình hiện tại:', '現在のルート:', 'Current route:') }}
      </span>
      <template
        v-for="(st, idx) in currentStops"
        :key="`modal-stop-${idx}`"
      >
        <span
          v-if="idx > 0"
          class="text-slate-400 text-[11px] font-bold"
        >
          →
        </span>
        <span
          class="inline-flex items-center gap-1 rounded-md px-2 py-0.5 text-[11px] font-bold border transition-all"
          :class="stopChipClass(idx)"
        >
          <button
            type="button"
            class="inline-flex items-center gap-1 cursor-pointer text-left"
            @click="emit('selectSlot', { kind: 'index', index: idx })"
          >
            <span>{{ idx === 0 ? '🟢' : idx === currentStops.length - 1 && currentStops.length > 1 ? '🏁' : `🟠 ${idx}.` }}</span>
            <span class="max-w-[170px] truncate">{{ st }}</span>
          </button>
          <button
            v-if="currentStops.length > 1"
            type="button"
            class="ml-0.5 rounded hover:bg-black/10 p-0.5 cursor-pointer"
            :title="bi('Xóa điểm này', 'この地点を削除', 'Remove stop')"
            @click.stop="emit('removeStop', idx)"
          >
            <X class="w-2.5 h-2.5" />
          </button>
        </span>
      </template>
    </div>
  </div>
</template>

<script setup lang="ts">
import { Plus, X } from 'lucide-vue-next'
import type { MapPickerSlotTarget } from '~/lib/multiStopRoute'

defineProps<{
  activeSlot: MapPickerSlotTarget
  currentStops: string[]
  isSlotActive: (kind: 'pickup' | 'dropoff') => boolean
  stopChipClass: (idx: number) => string
  bi: (vi: string, ja: string, en?: string) => string
}>()

const emit = defineEmits<{
  selectSlot: [slot: MapPickerSlotTarget]
  removeStop: [idx: number]
}>()
</script>
