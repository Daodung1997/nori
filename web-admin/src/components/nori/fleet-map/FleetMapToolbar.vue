<template>
  <div
    :class="[
      'flex flex-wrap items-center gap-1.5 pb-3 border-b border-[var(--nr-border)]',
      isFullscreen ? 'px-4 pt-3 bg-slate-50 shrink-0' : ''
    ]"
  >
    <button
      v-for="chip in filterChips"
      :key="chip.key || 'all'"
      type="button"
      class="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-full text-[11.5px] font-bold border transition cursor-pointer"
      :class="activeStateFilter === chip.key ? chip.activeCls : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'"
      :data-testid="`chip_fleet_${chip.key || 'all'}`"
      @click="emit('selectStateFilter', chip.key)"
    >
      <span
        class="w-2 h-2 rounded-full shrink-0"
        :class="chip.dotCls"
      />
      <span>{{ chip.label }}</span>
      <span class="px-1.5 py-0.2 rounded-full text-[10.5px] bg-black/8">{{ chip.count }}</span>
    </button>

    <div class="ml-auto flex flex-wrap items-center gap-1.5">
      <!-- Active Map Engine Mode Badge (Links to /map-settings) -->
      <NuxtLink
        to="/map-settings"
        class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-[11px] font-extrabold border transition !no-underline shadow-2xs"
        :class="mapModeBadgeClass"
        :title="bi('Bấm để mở Cấu hình Bản đồ & Định tuyến (/map-settings)', 'クリックして地図・ルートエンジン設定を開く', 'Click to configure Map & Routing Engine (/map-settings)')"
        data-testid="badge_active_map_mode"
      >
        <span>{{ tri(mapClientConfig, 'mode_badge') }}</span>
      </NuxtLink>

      <!-- Live Vehicle Movement Toggle (Ride-Hailing Smooth Motion) -->
      <label
        class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
        :class="liveMotionEnabled ? 'bg-emerald-50 text-emerald-800 border-emerald-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
      >
        <input
          type="checkbox"
          class="accent-emerald-600"
          :checked="liveMotionEnabled"
          data-testid="chk_toggle_live_motion"
          @change="emit('update:liveMotionEnabled', ($event.target as HTMLInputElement).checked)"
        >
        <span>{{ bi('Xe di chuyển', 'リアルタイム移動', 'Live motion') }}</span>
      </label>

      <!-- Toggle 1: Show/Hide Selected Vehicle Route -->
      <label
        class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
        :class="showSelectedRoute ? 'bg-blue-50 text-blue-800 border-blue-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
      >
        <input
          type="checkbox"
          class="accent-[#2563EB]"
          :checked="showSelectedRoute"
          data-testid="chk_toggle_selected_route"
          @change="emit('update:showSelectedRoute', ($event.target as HTMLInputElement).checked)"
        >
        <span>{{ bi('Đường đi', 'ルート線', 'Route line') }}</span>
      </label>

      <!-- Toggle 2: Show/Hide All Moving Fleet Routes -->
      <label
        class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
        :class="showAllMovingRoutes ? 'bg-indigo-50 text-indigo-800 border-indigo-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
      >
        <input
          type="checkbox"
          class="accent-indigo-600"
          :checked="showAllMovingRoutes"
          data-testid="chk_toggle_all_routes"
          @change="emit('update:showAllMovingRoutes', ($event.target as HTMLInputElement).checked)"
        >
        <span>{{ bi('Mọi tuyến chạy', '全運行ルート', 'All moving') }}</span>
      </label>

      <!-- Toggle 3: Show/Hide Minimalist Traffic & Flood Circles -->
      <label
        class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
        :class="showTrafficHazards ? 'bg-red-50 text-red-800 border-red-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
      >
        <input
          type="checkbox"
          class="accent-red-600"
          :checked="showTrafficHazards"
          data-testid="chk_toggle_hazards"
          @change="emit('update:showTrafficHazards', ($event.target as HTMLInputElement).checked)"
        >
        <span>{{ bi(`Tắc / Ngập (${totalHazardsCount})`, `渋滞・冠水 (${totalHazardsCount})`, `Alerts (${totalHazardsCount})`) }}</span>
      </label>

      <button
        type="button"
        class="btn btn-sm !min-w-[132px]"
        :class="addingHazardPinMode ? 'btn-warn' : ''"
        data-testid="btn_add_hazard_mode"
        @click="emit('toggleAddHazardMode')"
      >
        <AlertTriangle class="w-3.5 h-3.5 shrink-0" />
        <span>
          {{ addingHazardPinMode
            ? bi('Chạm Map ghim...', 'マップ選択...', 'Click map...')
            : bi('＋ Báo tắc / ngập', '＋ 渋滞・冠水', '＋ Pin Alert') }}
        </span>
      </button>

      <button
        v-if="overdueCount > 0"
        type="button"
        class="btn btn-sm btn-warn !min-w-[142px]"
        data-testid="btn_open_eod_from_map"
        @click="emit('openOverdueModal')"
      >
        <ClockAlert class="w-3.5 h-3.5 shrink-0" />
        <span>{{ bi(`Ca quá hạn (${overdueCount})`, `未完了超過 (${overdueCount})`, `Overdue (${overdueCount})`) }}</span>
      </button>

      <button
        type="button"
        class="btn btn-sm !min-w-[94px]"
        data-testid="btn_refresh_fleet_map"
        :disabled="loading"
        @click="emit('refresh')"
      >
        <RefreshCw
          class="w-3.5 h-3.5 shrink-0"
          :class="{ 'animate-spin': loading }"
        />
        <span>{{ bi('Làm mới', '更新', 'Refresh') }}</span>
      </button>

      <button
        type="button"
        class="btn btn-sm btn-primary !min-w-[115px]"
        data-testid="btn_toggle_fleet_fullscreen"
        @click="emit('toggleFullscreen')"
      >
        <Minimize2
          v-if="isFullscreen"
          class="w-3.5 h-3.5 shrink-0"
        />
        <Maximize2
          v-else
          class="w-3.5 h-3.5 shrink-0"
        />
        <span>{{ isFullscreen ? bi('Thu nhỏ', '閉じる', 'Exit') : bi('Toàn màn hình', '全画面', 'Fullscreen') }}</span>
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import {
  AlertTriangle,
  ClockAlert,
  Maximize2,
  Minimize2,
  RefreshCw
} from 'lucide-vue-next'
import type { MapEngineClientConfig } from '~/composables/useMapEngineClient'
import { useNori } from '~/composables/useNori'
import type { FleetFilterChip } from '~/types/fleetMap'

const props = withDefaults(
  defineProps<{
    isFullscreen: boolean
    filterChips: FleetFilterChip[]
    mapClientConfig: MapEngineClientConfig
    activeStateFilter: string
    liveMotionEnabled: boolean
    showSelectedRoute: boolean
    showAllMovingRoutes: boolean
    showTrafficHazards: boolean
    totalHazardsCount: number
    addingHazardPinMode: boolean
    overdueCount: number
    loading?: boolean
  }>(),
  {
    loading: false
  }
)

const emit = defineEmits<{
  selectStateFilter: [key: string]
  'update:liveMotionEnabled': [val: boolean]
  'update:showSelectedRoute': [val: boolean]
  'update:showAllMovingRoutes': [val: boolean]
  'update:showTrafficHazards': [val: boolean]
  toggleAddHazardMode: []
  openOverdueModal: []
  refresh: []
  toggleFullscreen: []
}>()

const { bi, tri } = useNori()

const mapModeBadgeClass = computed(() => {
  if (props.mapClientConfig.engine_mode === 'HYBRID_VIETMAP_GOOGLE_PEAK') {
    return props.mapClientConfig.traffic_aware_active
      ? 'bg-amber-50 text-amber-900 border-amber-300 hover:bg-amber-100'
      : 'bg-indigo-50 text-indigo-900 border-indigo-200 hover:bg-indigo-100'
  }
  if (props.mapClientConfig.engine_mode === 'PURE_VIETMAP') {
    return 'bg-blue-50 text-blue-900 border-blue-200 hover:bg-blue-100'
  }
  return 'bg-slate-50 text-slate-700 border-slate-200 hover:bg-slate-100'
})
</script>
