<template>
  <div
    data-testid="box_map_canvas"
    class="relative w-full h-[330px] rounded-xl border border-slate-300 bg-slate-200 overflow-hidden select-none"
  >
    <!-- Mode 1 & 2: Interactive Pin-Drop Slippy Map Canvas (Street OSM / Satellite) -->
    <div
      v-show="mapMode === 'pin' || mapMode === 'sat'"
      :ref="bindPinWrapRef"
      class="relative w-full h-full"
    >
      <canvas
        :ref="bindMapCanvasRef"
        data-testid="canvas_leaflet_pin"
        class="w-full h-full block cursor-crosshair touch-none"
        @pointerdown="emit('pointerdown', $event)"
        @pointermove="emit('pointermove', $event)"
        @pointerup="emit('pointerup', $event)"
        @pointercancel="emit('pointerup', $event)"
        @wheel.prevent="emit('wheel', $event)"
      />

      <!-- Top-left instruction pill -->
      <div class="pointer-events-none absolute left-2.5 top-2.5 rounded-lg bg-slate-900/80 px-2.5 py-1 text-[11px] font-semibold text-white backdrop-blur-xs">
        {{
          bi(
            '👆 Click hoặc kéo ghim trên bản đồ để lấy địa chỉ & tọa độ GPS',
            '👆 地図をクリックまたはピンをドラッグして住所・GPSを取得',
            '👆 Click map or drag pin to pick exact street address & GPS'
          )
        }}
      </div>

      <!-- Right-side Zoom & Recenter Controls -->
      <div class="absolute right-2.5 top-2.5 flex flex-col gap-1.5">
        <button
          type="button"
          class="w-8 h-8 rounded-lg bg-white/95 border border-slate-300 shadow-sm flex items-center justify-center text-slate-700 hover:bg-slate-50 font-bold cursor-pointer"
          :title="bi('Phóng to', 'ズームイン', 'Zoom in')"
          @click="emit('changeZoom', 1)"
        >
          <Plus class="w-4 h-4" />
        </button>
        <button
          type="button"
          class="w-8 h-8 rounded-lg bg-white/95 border border-slate-300 shadow-sm flex items-center justify-center text-slate-700 hover:bg-slate-50 font-bold cursor-pointer"
          :title="bi('Thu nhỏ', 'ズームアウト', 'Zoom out')"
          @click="emit('changeZoom', -1)"
        >
          <Minus class="w-4 h-4" />
        </button>
        <button
          type="button"
          class="w-8 h-8 rounded-lg bg-white/95 border border-slate-300 shadow-sm flex items-center justify-center text-blue-700 hover:bg-blue-50 font-bold cursor-pointer"
          :title="bi('Về vị trí ghim', 'ピン位置へ移動', 'Center on pin')"
          @click="emit('recenterOnPin')"
        >
          <Crosshair class="w-4 h-4" />
        </button>
        <button
          v-if="waypointCount >= 2"
          type="button"
          data-testid="btn_map_fit_route"
          class="w-8 h-8 rounded-lg bg-white/95 border border-slate-300 shadow-sm flex items-center justify-center text-emerald-700 hover:bg-emerald-50 font-bold cursor-pointer"
          :title="bi('Xem toàn tuyến đường bộ ô tô', '車ルート全体を表示', 'Fit full car driving route')"
          @click="emit('fitRouteBounds')"
        >
          <Maximize2 class="w-4 h-4" />
        </button>
      </div>

      <!-- Bottom-left live Car Driving Road Route summary pill -->
      <div
        v-if="waypointCount >= 2 && (carRoute.distanceKm > 0 || routingLoading)"
        data-testid="lbl_car_route_summary"
        class="pointer-events-none absolute left-2.5 bottom-2 inline-flex items-center gap-1.5 rounded-lg bg-blue-950/90 border border-blue-400/40 px-2.5 py-1 text-[11px] font-bold text-white shadow-md backdrop-blur-xs"
      >
        <Loader2
          v-if="routingLoading"
          class="w-3.5 h-3.5 animate-spin text-sky-300"
        />
        <span v-else>🚗</span>
        <span>
          {{
            routingLoading && carRoute.distanceKm <= 0
              ? bi('Đang tính đường bộ ô tô...', '車ルートを計算中...', 'Calculating car road route...')
              : bi(
                `Đường bộ ô tô: ${carRoute.distanceKm.toFixed(1)} km · ~${carRoute.durationMin} phút`,
                `車ルート: ${carRoute.distanceKm.toFixed(1)} km · 約${carRoute.durationMin}分`,
                `Car road: ${carRoute.distanceKm.toFixed(1)} km · ~${carRoute.durationMin} min`
              )
          }}
        </span>
      </div>

      <!-- Bottom-right attribution -->
      <div class="pointer-events-none absolute right-2 bottom-1.5 rounded bg-white/85 px-1.5 py-0.5 text-[10px] text-slate-600">
        {{ mapMode === 'sat' ? '© Esri World Imagery · OpenStreetMap' : (mapEngineClientState.attribution || '© OpenStreetMap Contributors') }}
      </div>
    </div>

    <!-- Mode 3: Embedded Google Maps Preview -->
    <div
      v-if="mapMode === 'gmap'"
      class="w-full h-full relative"
    >
      <iframe
        :src="gmapEmbedSrc"
        title="Google Maps"
        class="w-full h-full border-0"
        loading="lazy"
        referrerpolicy="no-referrer-when-downgrade"
      />
    </div>
  </div>
</template>

<script setup lang="ts">
import type { ComponentPublicInstance } from 'vue'
import { Crosshair, Loader2, Maximize2, Minus, Plus } from 'lucide-vue-next'
import type { MapPickerMode } from '~/composables/mapPickerCanvasRenderer'
import { mapEngineClientState } from '~/composables/useMapEngineClient'
import type { CarDrivingRouteResult } from '~/lib/multiStopRoute'

const props = defineProps<{
  mapMode: MapPickerMode
  waypointCount: number
  routingLoading: boolean
  carRoute: CarDrivingRouteResult
  gmapEmbedSrc: string
  setPinWrapRef: (el: HTMLDivElement | null) => void
  setMapCanvasRef: (el: HTMLCanvasElement | null) => void
  bi: (vi: string, ja: string, en?: string) => string
}>()

const emit = defineEmits<{
  pointerdown: [ev: PointerEvent]
  pointermove: [ev: PointerEvent]
  pointerup: [ev: PointerEvent]
  wheel: [ev: WheelEvent]
  changeZoom: [delta: number]
  recenterOnPin: []
  fitRouteBounds: []
}>()

function bindPinWrapRef(el: Element | ComponentPublicInstance | null): void {
  props.setPinWrapRef(el && 'getBoundingClientRect' in el ? (el as HTMLDivElement) : null)
}

function bindMapCanvasRef(el: Element | ComponentPublicInstance | null): void {
  props.setMapCanvasRef(el && 'getContext' in el ? (el as HTMLCanvasElement) : null)
}
</script>
