<template>
  <!-- Compact Clicked Hazard Popover Card -->
  <div
    v-if="activeHazardPopup && !newHazardDraft.open"
    class="absolute left-2.5 bottom-11 z-35 w-[285px] max-w-[calc(100%-20px)] rounded-xl bg-white/98 border border-slate-200 shadow-xl p-2.5 text-[11.5px]"
    data-testid="popup_hazard_detail"
    @pointerdown.stop
    @click.stop
  >
    <div class="flex items-center justify-between gap-2">
      <span
        class="px-2 py-0.5 rounded text-[10.5px] font-extrabold text-white"
        :class="hazardBadgePillClass(activeHazardPopup.kind)"
      >
        {{ tri(activeHazardPopup, 'badge') }}
      </span>
      <button
        type="button"
        class="text-slate-400 hover:text-slate-700 cursor-pointer"
        @click="emit('closeHazardPopup')"
      >
        <X class="w-3.5 h-3.5" />
      </button>
    </div>
    <div class="font-extrabold text-slate-900 mt-1">
      {{ tri(activeHazardPopup, 'road') }}
    </div>
    <div class="text-[11px] text-slate-600 leading-snug mt-0.5">
      {{ tri(activeHazardPopup, 'detail') }}
    </div>
    <div class="mt-1.5 flex items-center justify-between text-[10.5px] text-slate-500">
      <span>⏱️ +{{ activeHazardPopup.delayMin }} {{ bi('phút', '分', 'min') }}</span>
      <button
        v-if="activeHazardPopup.isCustom"
        type="button"
        class="text-red-600 font-bold hover:underline cursor-pointer"
        @click="emit('removeCustomHazard', activeHazardPopup.id)"
      >
        {{ bi('Xóa', '削除', 'Delete') }}
      </button>
    </div>
  </div>

  <!-- Compact Form to Pin New Jam / Flood Advisory -->
  <div
    v-if="newHazardDraft.open"
    class="absolute left-2.5 bottom-11 z-35 w-[320px] max-w-[calc(100%-20px)] rounded-xl bg-white border-2 border-amber-400 shadow-2xl p-3 text-[11.5px]"
    data-testid="dlg_pin_new_hazard"
    @pointerdown.stop
    @click.stop
  >
    <div class="flex items-center justify-between font-extrabold text-slate-900 mb-2">
      <span>📍 {{ bi('Ghim điểm tắc / ngập mới', '渋滞・冠水ポイント登録', 'Pin Road Alert') }}</span>
      <button
        type="button"
        class="text-slate-400 hover:text-slate-700 cursor-pointer"
        @click="emit('updateDraft', { open: false })"
      >
        <X class="w-3.5 h-3.5" />
      </button>
    </div>
    <div class="space-y-1.5">
      <div class="grid grid-cols-3 gap-1">
        <button
          type="button"
          class="py-1 px-1.5 rounded border text-[10.5px] font-bold cursor-pointer"
          :class="newHazardDraft.kind === 'congestion' ? 'bg-red-600 text-white border-red-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
          @click="emit('updateDraft', { kind: 'congestion' })"
        >
          🚦 {{ bi('Ùn tắc', '渋滞', 'Jam') }}
        </button>
        <button
          type="button"
          class="py-1 px-1.5 rounded border text-[10.5px] font-bold cursor-pointer"
          :class="newHazardDraft.kind === 'flood' ? 'bg-sky-600 text-white border-sky-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
          @click="emit('updateDraft', { kind: 'flood' })"
        >
          🌊 {{ bi('Ngập', '冠水', 'Flood') }}
        </button>
        <button
          type="button"
          class="py-1 px-1.5 rounded border text-[10.5px] font-bold cursor-pointer"
          :class="newHazardDraft.kind === 'roadwork' ? 'bg-amber-500 text-white border-amber-500' : 'bg-slate-50 text-slate-700 border-slate-200'"
          @click="emit('updateDraft', { kind: 'roadwork' })"
        >
          🚧 {{ bi('Thi công', '工事', 'Work') }}
        </button>
      </div>
      <input
        :value="newHazardDraft.road"
        type="text"
        class="input !h-7.5 !text-[11.5px]"
        :placeholder="bi('Tên đường / nút giao...', '道路名...', 'Road name...')"
        @input="emit('updateDraft', { road: ($event.target as HTMLInputElement).value })"
      >
      <div class="grid grid-cols-2 gap-1.5">
        <input
          :value="newHazardDraft.badge"
          type="text"
          class="input !h-7.5 !text-[11.5px]"
          :placeholder="newHazardDraft.kind === 'flood' ? 'Ngập 25cm' : 'Tắc +15p'"
          @input="emit('updateDraft', { badge: ($event.target as HTMLInputElement).value })"
        >
        <NoriNumberInput
          :model-value="newHazardDraft.delayMin"
          :max-integer-digits="4"
          class="input !h-7.5 !text-[11.5px]"
          :placeholder="bi('Phút chậm', '遅延分', 'Delay min')"
          @update:model-value="v => emit('updateDraft', { delayMin: Number(v) || 0 })"
        />
      </div>
      <input
        :value="newHazardDraft.detail"
        type="text"
        class="input !h-7.5 !text-[11.5px]"
        :placeholder="bi('Ghi chú ngắn cho tài xế...', '運転手へのメモ...', 'Short driver note...')"
        @input="emit('updateDraft', { detail: ($event.target as HTMLInputElement).value })"
      >
      <div class="flex justify-end gap-1.5 pt-1">
        <button
          type="button"
          class="btn btn-sm !h-7"
          @click="emit('updateDraft', { open: false })"
        >
          {{ bi('Hủy', '閉じる', 'Cancel') }}
        </button>
        <button
          type="button"
          class="btn btn-sm btn-primary !h-7"
          @click="emit('saveNewCustomHazard')"
        >
          {{ bi('Lưu ghim', '保存', 'Save') }}
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { X } from 'lucide-vue-next'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import { hazardBadgePillClass } from '~/composables/fleetMapHelpers'
import { useNori } from '~/composables/useNori'
import type { RoadHazardZone } from '~/lib/roadRoutingAndHazards'
import type { NewHazardDraftState } from '~/types/fleetMap'

defineProps<{
  activeHazardPopup: RoadHazardZone | null
  newHazardDraft: NewHazardDraftState
}>()

const emit = defineEmits<{
  closeHazardPopup: []
  removeCustomHazard: [id: string]
  updateDraft: [patch: Partial<NewHazardDraftState>]
  saveNewCustomHazard: []
}>()

const { bi, tri } = useNori()
</script>
