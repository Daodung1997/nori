<template>
  <div class="flex flex-wrap items-center gap-2">
    <div class="relative flex-1 min-w-[230px]">
      <input
        :value="searchQuery"
        class="input !pr-8"
        data-testid="inp_map_search"
        autocomplete="off"
        maxlength="220"
        :placeholder="
          bi(
            'Nhập địa chỉ, tòa nhà, KCN hoặc dán tọa độ / link Maps...',
            '住所・建物・工業団地・座標を検索...',
            'Search address, building, industrial park, or paste coords...'
          )
        "
        @focus="emit('focusSearch')"
        @input="onInputChange"
        @keydown.enter.prevent="emit('manualSearch')"
        @blur="emit('blurSearch')"
      >
      <button
        v-if="searchQuery.trim()"
        type="button"
        class="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-slate-400 hover:text-slate-700 cursor-pointer"
        @mousedown.prevent="emit('clearSearch')"
      >
        <X class="w-3.5 h-3.5" />
      </button>

      <!-- Autocomplete Dropdown -->
      <div
        v-if="acOpen && suggestions.length > 0"
        data-testid="ac_map_query"
        class="absolute left-0 right-0 top-[calc(100%+4px)] z-[10060] max-h-[230px] overflow-y-auto rounded-xl border border-slate-300 bg-white shadow-xl"
      >
        <button
          v-for="(item, idx) in suggestions"
          :key="`ac-${idx}-${item.name}`"
          type="button"
          class="w-full text-left px-3 py-2 border-b border-slate-100 last:border-b-0 hover:bg-blue-50 transition-colors cursor-pointer"
          @mousedown.prevent="emit('pickSuggestion', item)"
        >
          <div class="text-[12.5px] font-bold text-slate-800 flex items-center gap-1.5">
            <span>📍</span>
            <span class="truncate">{{ item.name }}</span>
          </div>
          <div class="text-[11px] text-slate-500 truncate pl-5">
            {{ item.subtitle }}
          </div>
        </button>
      </div>
    </div>

    <button
      type="button"
      class="btn !h-[38px] !px-3"
      data-testid="btn_map_search"
      :disabled="searching"
      @click="emit('manualSearch')"
    >
      <Loader2
        v-if="searching"
        class="w-3.5 h-3.5 animate-spin"
      />
      <Search
        v-else
        class="w-3.5 h-3.5"
      />
      <span>{{ bi('Tìm vị trí', '検索', 'Search') }}</span>
    </button>

    <div
      class="inline-flex rounded-lg border border-slate-300 bg-slate-100 p-0.5"
      data-testid="tab_map_mode"
    >
      <button
        type="button"
        data-mode="pin"
        class="rounded-md px-2.5 py-1.5 text-[12px] font-bold transition-colors cursor-pointer"
        :class="
          mapMode === 'pin'
            ? 'bg-white text-blue-700 shadow-xs'
            : 'text-slate-600 hover:text-slate-900'
        "
        @click="emit('switchMode', 'pin')"
      >
        📌 {{ bi('Chấm ghim bản đồ', 'ピン指定', 'Drop Pin') }}
      </button>
      <button
        type="button"
        data-mode="sat"
        class="rounded-md px-2.5 py-1.5 text-[12px] font-bold transition-colors cursor-pointer"
        :class="
          mapMode === 'sat'
            ? 'bg-white text-blue-700 shadow-xs'
            : 'text-slate-600 hover:text-slate-900'
        "
        @click="emit('switchMode', 'sat')"
      >
        🛰️ {{ bi('Vệ tinh', '衛星写真', 'Satellite') }}
      </button>
      <button
        type="button"
        data-mode="gmap"
        class="rounded-md px-2.5 py-1.5 text-[12px] font-bold transition-colors cursor-pointer"
        :class="
          mapMode === 'gmap'
            ? 'bg-white text-blue-700 shadow-xs'
            : 'text-slate-600 hover:text-slate-900'
        "
        @click="emit('switchMode', 'gmap')"
      >
        🗺️ Google Maps
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { Loader2, Search, X } from 'lucide-vue-next'
import type { MapPickerMode } from '~/composables/mapPickerCanvasRenderer'
import type { PlaceSuggestionItem } from '~/lib/multiStopRoute'

defineProps<{
  searchQuery: string
  suggestions: PlaceSuggestionItem[]
  acOpen: boolean
  searching: boolean
  mapMode: MapPickerMode
  bi: (vi: string, ja: string, en?: string) => string
}>()

const emit = defineEmits<{
  focusSearch: []
  blurSearch: []
  clearSearch: []
  inputSearch: [value: string]
  manualSearch: []
  pickSuggestion: [item: PlaceSuggestionItem]
  switchMode: [mode: MapPickerMode]
}>()

function onInputChange(ev: Event): void {
  const target = ev.target as HTMLInputElement
  emit('inputSearch', target.value)
}
</script>
