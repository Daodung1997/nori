<template>
  <Teleport to="body">
    <div
      v-if="open"
      class="nr-modal-backdrop !z-[10030]"
      data-testid="dlg_map_picker"
      @click.self="emit('close')"
    >
      <div class="nr-modal !max-w-[840px] !w-[95vw]">
        <!-- Header -->
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <MapPin class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div
                id="lblMapModalTitle"
                class="truncate"
              >
                {{ modalTitle }}
              </div>
              <div class="nr-modal-sub">
                {{
                  bi(
                    'Tìm kiếm địa chỉ, chấm ghim trực tiếp trên bản đồ hoặc đối chiếu Google Maps',
                    '住所検索・地図上のピン指定・Googleマップ確認に対応',
                    'Search address, drop pin directly on map, or verify via Google Maps'
                  )
                }}
              </div>
            </div>
          </div>
          <button
            type="button"
            class="nr-modal-close"
            aria-label="Close"
            @click="emit('close')"
          >
            <X class="w-4 h-4" />
          </button>
        </div>

        <!-- Body -->
        <div class="nr-modal-body space-y-3">
          <MapPickerSlotBar
            :active-slot="activeSlot"
            :current-stops="currentStops"
            :is-slot-active="isSlotActive"
            :stop-chip-class="stopChipClass"
            :bi="bi"
            @select-slot="selectSlot"
            @remove-stop="onRemoveStop"
          />

          <MapPickerSearchToolbar
            :search-query="searchQuery"
            :suggestions="suggestions"
            :ac-open="acOpen"
            :searching="searching"
            :map-mode="mapMode"
            :bi="bi"
            @focus-search="openSuggestions"
            @blur-search="scheduleHideSuggestions"
            @clear-search="clearSearchInput"
            @input-search="onSearchInput"
            @manual-search="runManualSearch"
            @pick-suggestion="pickSuggestion"
            @switch-mode="switchMode"
          />

          <MapPickerCanvasViewport
            :map-mode="mapMode"
            :waypoint-count="effectiveRoutingWaypoints.length"
            :routing-loading="routingLoading"
            :car-route="carRoute"
            :gmap-embed-src="gmapEmbedSrc"
            :set-pin-wrap-ref="setPinWrapRef"
            :set-map-canvas-ref="setMapCanvasRef"
            :bi="bi"
            @pointerdown="onCanvasPointerDown"
            @pointermove="onCanvasPointerMove"
            @pointerup="onCanvasPointerUp"
            @wheel="onCanvasWheel"
            @change-zoom="changeZoom"
            @recenter-on-pin="recenterOnPin"
            @fit-route-bounds="fitRouteBounds"
          />

          <!-- Selected Location Info Bar (matches scr_web_004) -->
          <div class="rounded-xl border border-slate-200 bg-slate-50 px-3 py-2.5 flex flex-wrap items-center justify-between gap-2.5">
            <div class="min-w-0 flex-1">
              <div class="flex items-center gap-2 text-[11.5px] text-slate-500">
                <span>{{ bi('Địa điểm đang chọn:', '選択中の場所:', 'Selected location:') }}</span>
                <span class="inline-flex items-center gap-1 rounded bg-blue-50 border border-blue-200 px-1.5 py-0.2 text-[10.5px] font-bold text-blue-700">
                  📍 GPS: {{ pickedPoint.lat.toFixed(5) }}, {{ pickedPoint.lng.toFixed(5) }}
                </span>
                <Loader2
                  v-if="reverseLoading"
                  class="w-3.5 h-3.5 animate-spin text-blue-600"
                />
              </div>
              <b
                data-testid="lbl_map_picked"
                class="mt-0.5 block truncate text-[13px] text-slate-900"
              >
                {{ reverseLoading ? bi('Đang lấy địa chỉ...', '住所を取得中...', 'Fetching address...') : displayPickedLabel }}
              </b>
            </div>

            <a
              :href="fullGoogleMapsHref"
              target="_blank"
              rel="noopener noreferrer"
              data-testid="lnk_open_full_gmap"
              class="btn btn-sm shrink-0"
            >
              <span>{{ bi('Mở Google Maps lớn', 'Googleマップで開く', 'Open in Google Maps') }}</span>
              <ExternalLink class="w-3.5 h-3.5" />
            </a>
          </div>
        </div>

        <!-- Footer -->
        <div class="nr-modal-foot">
          <button
            type="button"
            class="btn nr-btn-cancel"
            data-testid="btn_map_cancel"
            @click="emit('close')"
          >
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Hủy', 'キャンセル', 'Cancel') }}</span>
          </button>

          <button
            type="button"
            class="btn nr-btn-secondary"
            data-testid="btn_map_apply_next"
            :disabled="reverseLoading"
            @click="confirmSelection(true)"
          >
            <Plus class="w-4 h-4 shrink-0" />
            <span>
              {{
                activeSlot.kind === 'pickup' && currentStops.length <= 1
                  ? bi('Lưu Điểm đón & Chọn Điểm trả', '迎車を保存して降車を選択', 'Save Pickup & Pick Drop-off')
                  : bi('Lưu & Chọn điểm tiếp', '保存して次を選択', 'Save & Pick Next Stop')
              }}
            </span>
          </button>

          <button
            type="button"
            class="btn btn-primary nr-btn-submit"
            data-testid="btn_map_confirm"
            :disabled="reverseLoading"
            @click="confirmSelection(false)"
          >
            <Check class="w-4 h-4 shrink-0" />
            <span>{{ bi('Chọn điểm này', 'この場所を選択', 'Use This Location') }}</span>
          </button>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
import { Check, ExternalLink, Loader2, MapPin, Plus, X } from 'lucide-vue-next'
import MapPickerCanvasViewport from '~/components/nori/map-picker/MapPickerCanvasViewport.vue'
import MapPickerSearchToolbar from '~/components/nori/map-picker/MapPickerSearchToolbar.vue'
import MapPickerSlotBar from '~/components/nori/map-picker/MapPickerSlotBar.vue'
import { useMapPickerController } from '~/composables/useMapPickerController'
import type { MapPickerSlotTarget } from '~/lib/multiStopRoute'

const props = withDefaults(
  defineProps<{
    open: boolean
    routeValue: string
    initialSlot?: MapPickerSlotTarget
    lang?: string
    bi: (vi: string, ja: string, en?: string) => string
  }>(),
  {
    initialSlot: undefined,
    lang: undefined
  }
)

const emit = defineEmits<{
  close: []
  updateRoute: [nextRoute: string]
}>()

const {
  activeSlot,
  mapMode,
  searchQuery,
  suggestions,
  acOpen,
  searching,
  reverseLoading,
  pickedPoint,
  routingLoading,
  carRoute,
  currentStops,
  effectiveRoutingWaypoints,
  modalTitle,
  displayPickedLabel,
  fullGoogleMapsHref,
  gmapEmbedSrc,
  setPinWrapRef,
  setMapCanvasRef,
  isSlotActive,
  stopChipClass,
  selectSlot,
  onRemoveStop,
  fitRouteBounds,
  openSuggestions,
  scheduleHideSuggestions,
  clearSearchInput,
  onSearchInput,
  pickSuggestion,
  runManualSearch,
  switchMode,
  confirmSelection,
  onCanvasPointerDown,
  onCanvasPointerMove,
  onCanvasPointerUp,
  onCanvasWheel,
  changeZoom,
  recenterOnPin
} = useMapPickerController(props, {
  onClose: () => emit('close'),
  onUpdateRoute: nextRoute => emit('updateRoute', nextRoute)
})
</script>
