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
              <div id="lblMapModalTitle" class="truncate">{{ modalTitle }}</div>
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
          <!-- Stop Slot Target Selector -->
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
                  @click="selectSlot({ kind: 'pickup' })"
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
                  @click="selectSlot({ kind: 'dropoff' })"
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
                  @click="selectSlot({ kind: 'add' })"
                >
                  <Plus class="w-3.5 h-3.5" />
                  <span>{{ bi('Thêm điểm dừng', '経由地を追加', 'Add Stop') }}</span>
                </button>
              </div>
            </div>

            <!-- Current Route Stops Preview Pills -->
            <div v-if="currentStops.length > 0" class="flex flex-wrap items-center gap-1.5 pt-1 border-t border-slate-200/80">
              <span class="text-[11px] font-semibold text-slate-500">
                {{ bi('Lộ trình hiện tại:', '現在のルート:', 'Current route:') }}
              </span>
              <template v-for="(st, idx) in currentStops" :key="`modal-stop-${idx}`">
                <span v-if="idx > 0" class="text-slate-400 text-[11px] font-bold">→</span>
                <span
                  class="inline-flex items-center gap-1 rounded-md px-2 py-0.5 text-[11px] font-bold border transition-all"
                  :class="stopChipClass(idx)"
                >
                  <button
                    type="button"
                    class="inline-flex items-center gap-1 cursor-pointer text-left"
                    @click="selectSlot({ kind: 'index', index: idx })"
                  >
                    <span>{{ idx === 0 ? '🟢' : idx === currentStops.length - 1 && currentStops.length > 1 ? '🏁' : `🟠 ${idx}.` }}</span>
                    <span class="max-w-[170px] truncate">{{ st }}</span>
                  </button>
                  <button
                    v-if="currentStops.length > 1"
                    type="button"
                    class="ml-0.5 rounded hover:bg-black/10 p-0.5 cursor-pointer"
                    :title="bi('Xóa điểm này', 'この地点を削除', 'Remove stop')"
                    @click.stop="onRemoveStop(idx)"
                  >
                    <X class="w-2.5 h-2.5" />
                  </button>
                </span>
              </template>
            </div>
          </div>

          <!-- Search Input + Mode Switcher -->
          <div class="flex flex-wrap items-center gap-2">
            <div class="relative flex-1 min-w-[230px]">
              <input
                v-model="searchQuery"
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
                @focus="openSuggestions"
                @input="onSearchInput"
                @keydown.enter.prevent="runManualSearch"
                @blur="scheduleHideSuggestions"
              >
              <button
                v-if="searchQuery.trim()"
                type="button"
                class="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-slate-400 hover:text-slate-700 cursor-pointer"
                @mousedown.prevent="clearSearchInput"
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
                  @mousedown.prevent="pickSuggestion(item)"
                >
                  <div class="text-[12.5px] font-bold text-slate-800 flex items-center gap-1.5">
                    <span>📍</span>
                    <span class="truncate">{{ item.name }}</span>
                  </div>
                  <div class="text-[11px] text-slate-500 truncate pl-5">{{ item.subtitle }}</div>
                </button>
              </div>
            </div>

            <button
              type="button"
              class="btn !h-[38px] !px-3"
              data-testid="btn_map_search"
              :disabled="searching"
              @click="runManualSearch"
            >
              <Loader2 v-if="searching" class="w-3.5 h-3.5 animate-spin" />
              <Search v-else class="w-3.5 h-3.5" />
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
                @click="switchMode('pin')"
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
                @click="switchMode('sat')"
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
                @click="switchMode('gmap')"
              >
                🗺️ Google Maps
              </button>
            </div>
          </div>

          <!-- Map Canvas Area -->
          <div
            data-testid="box_map_canvas"
            class="relative w-full h-[330px] rounded-xl border border-slate-300 bg-slate-200 overflow-hidden select-none"
          >
            <!-- Mode 1 & 2: Interactive Pin-Drop Slippy Map Canvas (Street OSM / Satellite) -->
            <div v-show="mapMode === 'pin' || mapMode === 'sat'" ref="pinWrapRef" class="relative w-full h-full">
              <canvas
                ref="mapCanvasRef"
                data-testid="canvas_leaflet_pin"
                class="w-full h-full block cursor-crosshair touch-none"
                @pointerdown="onCanvasPointerDown"
                @pointermove="onCanvasPointerMove"
                @pointerup="onCanvasPointerUp"
                @pointercancel="onCanvasPointerUp"
                @wheel.prevent="onCanvasWheel"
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
                  @click="changeZoom(1)"
                >
                  <Plus class="w-4 h-4" />
                </button>
                <button
                  type="button"
                  class="w-8 h-8 rounded-lg bg-white/95 border border-slate-300 shadow-sm flex items-center justify-center text-slate-700 hover:bg-slate-50 font-bold cursor-pointer"
                  :title="bi('Thu nhỏ', 'ズームアウト', 'Zoom out')"
                  @click="changeZoom(-1)"
                >
                  <Minus class="w-4 h-4" />
                </button>
                <button
                  type="button"
                  class="w-8 h-8 rounded-lg bg-white/95 border border-slate-300 shadow-sm flex items-center justify-center text-blue-700 hover:bg-blue-50 font-bold cursor-pointer"
                  :title="bi('Về vị trí ghim', 'ピン位置へ移動', 'Center on pin')"
                  @click="recenterOnPin"
                >
                  <Crosshair class="w-4 h-4" />
                </button>
                <button
                  v-if="effectiveRoutingWaypoints.length >= 2"
                  type="button"
                  data-testid="btn_map_fit_route"
                  class="w-8 h-8 rounded-lg bg-white/95 border border-slate-300 shadow-sm flex items-center justify-center text-emerald-700 hover:bg-emerald-50 font-bold cursor-pointer"
                  :title="bi('Xem toàn tuyến đường bộ ô tô', '車ルート全体を表示', 'Fit full car driving route')"
                  @click="fitRouteBounds"
                >
                  <Maximize2 class="w-4 h-4" />
                </button>
              </div>

              <!-- Bottom-left live Car Driving Road Route summary pill -->
              <div
                v-if="effectiveRoutingWaypoints.length >= 2 && (carRoute.distanceKm > 0 || routingLoading)"
                data-testid="lbl_car_route_summary"
                class="pointer-events-none absolute left-2.5 bottom-2 inline-flex items-center gap-1.5 rounded-lg bg-blue-950/90 border border-blue-400/40 px-2.5 py-1 text-[11px] font-bold text-white shadow-md backdrop-blur-xs"
              >
                <Loader2 v-if="routingLoading" class="w-3.5 h-3.5 animate-spin text-sky-300" />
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
                {{ mapMode === 'sat' ? '© Esri World Imagery · OpenStreetMap' : '© OpenStreetMap Contributors' }}
              </div>
            </div>

            <!-- Mode 2: Embedded Google Maps Preview -->
            <div v-if="mapMode === 'gmap'" class="w-full h-full relative">
              <iframe
                :src="gmapEmbedSrc"
                title="Google Maps"
                class="w-full h-full border-0"
                loading="lazy"
                referrerpolicy="no-referrer-when-downgrade"
              />
            </div>
          </div>

          <!-- Selected Location Info Bar (matches scr_web_004) -->
          <div class="rounded-xl border border-slate-200 bg-slate-50 px-3 py-2.5 flex flex-wrap items-center justify-between gap-2.5">
            <div class="min-w-0 flex-1">
              <div class="flex items-center gap-2 text-[11.5px] text-slate-500">
                <span>{{ bi('Địa điểm đang chọn:', '選択中の場所:', 'Selected location:') }}</span>
                <span class="inline-flex items-center gap-1 rounded bg-blue-50 border border-blue-200 px-1.5 py-0.2 text-[10.5px] font-bold text-blue-700">
                  📍 GPS: {{ pickedPoint.lat.toFixed(5) }}, {{ pickedPoint.lng.toFixed(5) }}
                </span>
                <Loader2 v-if="reverseLoading" class="w-3.5 h-3.5 animate-spin text-blue-600" />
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
import { computed, nextTick, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { Check, Crosshair, ExternalLink, Loader2, MapPin, Maximize2, Minus, Plus, Search, X } from 'lucide-vue-next'
import {
  applyPickedStopToRoute,
  buildSinglePointGoogleMapsUrl,
  cacheResolvedCoordinate,
  extractCoordsFromMapsInput,
  fetchMultiStopCarRoadRoute,
  isVietnamCoord,
  localPlaceSuggestions,
  matchPlaceCoordinate,
  parseMultiStopRoute,
  removeStopFromRoute,
  reverseGeocodeVietnam,
  sanitizeStopLabelForRoute,
  searchVietnamPlaceSuggestions,
  type CarDrivingRouteResult,
  type MapPickerSlotTarget,
  type PlaceSuggestionItem
} from '~/lib/multiStopRoute'

const props = defineProps<{
  open: boolean
  routeValue: string
  initialSlot?: MapPickerSlotTarget
  lang?: string
  bi: (vi: string, ja: string, en?: string) => string
}>()

const emit = defineEmits<{
  (e: 'close'): void
  (e: 'updateRoute', nextRoute: string): void
}>()

const DEFAULT_HN = { lat: 21.0321, lng: 105.8126, label: 'Lotte Center Hà Nội, Ba Đình, Hà Nội' }

const activeSlot = ref<MapPickerSlotTarget>({ kind: 'pickup' })
const mapMode = ref<'pin' | 'sat' | 'gmap'>('pin')
const searchQuery = ref('')
const suggestions = ref<PlaceSuggestionItem[]>([])
const acOpen = ref(false)
const searching = ref(false)
const reverseLoading = ref(false)

const pickedPoint = reactive({
  label: DEFAULT_HN.label,
  lat: DEFAULT_HN.lat,
  lng: DEFAULT_HN.lng
})

const camera = reactive({
  lat: DEFAULT_HN.lat,
  lng: DEFAULT_HN.lng,
  zoom: 13
})

const pinWrapRef = ref<HTMLDivElement | null>(null)
const mapCanvasRef = ref<HTMLCanvasElement | null>(null)

const coordCacheTick = ref(0)
const routingLoading = ref(false)
const carRoute = reactive<CarDrivingRouteResult>({
  points: [],
  distanceKm: 0,
  durationMin: 0,
  isRealRoad: false
})

const currentStops = computed(() => parseMultiStopRoute(props.routeValue).stops)

const resolvedRoutePins = computed(() => {
  // Depend on coordCacheTick so newly geocoded stops trigger immediate recomputation
  void coordCacheTick.value
  return currentStops.value.map((st, idx) => {
    const pt = matchPlaceCoordinate(st)
    return {
      index: idx,
      label: st,
      coord: pt
    }
  })
})

const activeEditingIndex = computed<number>(() => {
  const stopsLen = currentStops.value.length
  const slot = activeSlot.value
  if (slot.kind === 'pickup') {
    return stopsLen > 0 ? 0 : -1
  }
  if (slot.kind === 'dropoff') {
    return stopsLen >= 2 ? stopsLen - 1 : -1
  }
  if (slot.kind === 'index') {
    return slot.index >= 0 && slot.index < stopsLen ? slot.index : -1
  }
  return -1
})

const effectiveRoutingWaypoints = computed<Array<{ lat: number; lng: number }>>(() => {
  const pins = resolvedRoutePins.value
  const activeIdx = activeEditingIndex.value
  const activeCoord = isVietnamCoord(pickedPoint.lat, pickedPoint.lng)
    ? { lat: pickedPoint.lat, lng: pickedPoint.lng }
    : null

  const out: Array<{ lat: number; lng: number }> = []
  for (const p of pins) {
    if (p.index === activeIdx && activeCoord) {
      out.push(activeCoord)
    } else if (p.coord) {
      out.push(p.coord)
    }
  }
  if (activeIdx === -1 && activeCoord) {
    if (activeSlot.value.kind === 'pickup') {
      out.unshift(activeCoord)
    } else {
      out.push(activeCoord)
    }
  }
  return out
})

const modalTitle = computed(() => {
  if (activeSlot.value.kind === 'pickup') {
    return props.bi(
      '📍 Chọn Điểm đón trên Google Maps',
      '📍 Googleマップで迎車場所を選択',
      '📍 Pick Pickup Location on Maps'
    )
  }
  if (activeSlot.value.kind === 'dropoff') {
    return props.bi(
      '📍 Chọn Điểm trả trên Google Maps',
      '📍 Googleマップで降車場所を選択',
      '📍 Pick Drop-off Location on Maps'
    )
  }
  if (activeSlot.value.kind === 'index') {
    const idx = activeSlot.value.index
    if (idx === 0) {
      return props.bi(
        '📍 Chọn Điểm đón trên Google Maps',
        '📍 Googleマップで迎車場所を選択',
        '📍 Pick Pickup Location on Maps'
      )
    }
    if (idx === currentStops.value.length - 1 && currentStops.value.length > 1) {
      return props.bi(
        '📍 Chọn Điểm trả trên Google Maps',
        '📍 Googleマップで降車場所を選択',
        '📍 Pick Drop-off Location on Maps'
      )
    }
    return props.bi(
      `📍 Chỉnh Điểm dừng #${idx} trên Bản đồ`,
      `📍 経由地 #${idx} をマップで編集`,
      `📍 Edit Stop #${idx} on Maps`
    )
  }
  return props.bi(
    '📍 Thêm Điểm dừng tiếp theo trên Bản đồ',
    '📍 経由地をマップから追加',
    '📍 Add Intermediate / Next Stop on Maps'
  )
})

const displayPickedLabel = computed(
  () => pickedPoint.label.trim() || `${pickedPoint.lat.toFixed(5)}, ${pickedPoint.lng.toFixed(5)}`
)

const fullGoogleMapsHref = computed(() =>
  buildSinglePointGoogleMapsUrl(pickedPoint.label, pickedPoint.lat, pickedPoint.lng)
)

const gmapEmbedSrc = computed(() => {
  const hl = props.lang || 'vi'
  const q = isVietnamCoord(pickedPoint.lat, pickedPoint.lng)
    ? `${pickedPoint.lat.toFixed(6)},${pickedPoint.lng.toFixed(6)}`
    : pickedPoint.label || 'Hanoi, Vietnam'
  return `https://maps.google.com/maps?q=${encodeURIComponent(q)}&z=15&hl=${encodeURIComponent(hl)}&output=embed`
})

function isSlotActive(kind: 'pickup' | 'dropoff'): boolean {
  if (activeSlot.value.kind === kind) return true
  if (activeSlot.value.kind === 'index') {
    if (kind === 'pickup' && activeSlot.value.index === 0) return true
    if (
      kind === 'dropoff' &&
      currentStops.value.length >= 2 &&
      activeSlot.value.index === currentStops.value.length - 1
    ) {
      return true
    }
  }
  return false
}

function stopChipClass(idx: number): string {
  const selected =
    (activeSlot.value.kind === 'index' && activeSlot.value.index === idx) ||
    (activeSlot.value.kind === 'pickup' && idx === 0) ||
    (activeSlot.value.kind === 'dropoff' && currentStops.value.length >= 2 && idx === currentStops.value.length - 1)

  if (selected) {
    return 'bg-blue-600 text-white border-blue-700 ring-2 ring-blue-200'
  }
  if (idx === 0) {
    return 'bg-emerald-50 text-emerald-800 border-emerald-200 hover:bg-emerald-100'
  }
  if (idx === currentStops.value.length - 1 && currentStops.value.length > 1) {
    return 'bg-rose-50 text-rose-800 border-rose-200 hover:bg-rose-100'
  }
  return 'bg-amber-50 text-amber-800 border-amber-200 hover:bg-amber-100'
}

function hydrateSlotState(slot: MapPickerSlotTarget): void {
  activeSlot.value = slot
  const stops = currentStops.value
  let currentLabel = ''
  if (slot.kind === 'pickup') {
    currentLabel = stops[0] || ''
  } else if (slot.kind === 'dropoff') {
    currentLabel = stops.length >= 2 ? (stops[stops.length - 1] || '') : ''
  } else if (slot.kind === 'index') {
    currentLabel = stops[slot.index] || ''
  }

  searchQuery.value = currentLabel
  const matched = currentLabel ? matchPlaceCoordinate(currentLabel) : null
  if (matched) {
    pickedPoint.label = currentLabel
    pickedPoint.lat = matched.lat
    pickedPoint.lng = matched.lng
    camera.lat = matched.lat
    camera.lng = matched.lng
    camera.zoom = 14
  } else if (currentLabel) {
    pickedPoint.label = currentLabel
    void resolveTypedAddress(currentLabel)
  } else {
    const anchor = stops.length > 0 ? matchPlaceCoordinate(stops[stops.length - 1] || '') : null
    pickedPoint.label = anchor ? `${anchor.lat.toFixed(5)}, ${anchor.lng.toFixed(5)}` : DEFAULT_HN.label
    pickedPoint.lat = anchor ? anchor.lat : DEFAULT_HN.lat
    pickedPoint.lng = anchor ? anchor.lng : DEFAULT_HN.lng
    camera.lat = pickedPoint.lat
    camera.lng = pickedPoint.lng
    camera.zoom = 13
  }
  suggestions.value = localPlaceSuggestions(currentLabel, 7)
  requestCanvasDraw()
}

function selectSlot(slot: MapPickerSlotTarget): void {
  hydrateSlotState(slot)
}

function onRemoveStop(idx: number): void {
  const nextRoute = removeStopFromRoute(props.routeValue, idx)
  emit('updateRoute', nextRoute)
  nextTick(() => {
    const remaining = parseMultiStopRoute(nextRoute).stops
    hydrateSlotState(remaining.length === 1 ? { kind: 'dropoff' } : { kind: 'pickup' })
  })
}

let searchDebounce: ReturnType<typeof setTimeout> | null = null
let hideAcTimer: ReturnType<typeof setTimeout> | null = null
let activeSearchAbort: AbortController | null = null
let activeReverseAbort: AbortController | null = null
let routeFetchTimer: ReturnType<typeof setTimeout> | null = null
let activeRouteAbort: AbortController | null = null
let lastRouteKey = ''

async function ensureExistingStopsGeocoded(): Promise<void> {
  const stops = currentStops.value
  if (stops.length === 0 || typeof fetch === 'undefined') return
  let added = false
  await Promise.all(
    stops.map(async st => {
      if (!matchPlaceCoordinate(st) && st.trim().length >= 2) {
        const hits = await searchVietnamPlaceSuggestions(st, undefined, 2)
        const best = hits.find(h => h.isLiveGeocode) || hits[0]
        if (best) {
          cacheResolvedCoordinate(st, best.lat, best.lng)
          added = true
        }
      }
    })
  )
  if (added) {
    coordCacheTick.value += 1
    scheduleCarRoadRouteRefresh(false)
    requestCanvasDraw()
  }
}

function fitRouteBounds(): void {
  const pts = carRoute.points.length >= 2 ? carRoute.points : effectiveRoutingWaypoints.value
  if (pts.length === 0) return
  if (pts.length === 1) {
    camera.lat = pts[0]!.lat
    camera.lng = pts[0]!.lng
    camera.zoom = 14
    requestCanvasDraw()
    return
  }

  let minLat = pts[0]!.lat
  let maxLat = pts[0]!.lat
  let minLng = pts[0]!.lng
  let maxLng = pts[0]!.lng
  for (const p of pts) {
    if (p.lat < minLat) minLat = p.lat
    if (p.lat > maxLat) maxLat = p.lat
    if (p.lng < minLng) minLng = p.lng
    if (p.lng > maxLng) maxLng = p.lng
  }

  const usableW = Math.max(140, logicalWidth - 120)
  const usableH = Math.max(120, logicalHeight - 110)
  let bestZoom = 9
  for (let z = 15; z >= 8; z--) {
    const p1 = latLngToWorld(maxLat, minLng, z)
    const p2 = latLngToWorld(minLat, maxLng, z)
    if (Math.abs(p2.wx - p1.wx) <= usableW && Math.abs(p2.wy - p1.wy) <= usableH) {
      bestZoom = z
      break
    }
  }
  const tl = latLngToWorld(maxLat, minLng, bestZoom)
  const br = latLngToWorld(minLat, maxLng, bestZoom)
  const center = worldToLatLng((tl.wx + br.wx) / 2, (tl.wy + br.wy) / 2, bestZoom)
  camera.lat = center.lat
  camera.lng = center.lng
  camera.zoom = bestZoom
  requestCanvasDraw()
}

function scheduleCarRoadRouteRefresh(immediate = false, autoFit = false): void {
  const wps = effectiveRoutingWaypoints.value
  if (wps.length < 2) {
    lastRouteKey = ''
    carRoute.points = []
    carRoute.distanceKm = 0
    carRoute.durationMin = 0
    carRoute.isRealRoad = false
    routingLoading.value = false
    requestCanvasDraw()
    return
  }

  const key = wps.map(p => `${p.lng.toFixed(4)},${p.lat.toFixed(4)}`).join(';')
  if (key === lastRouteKey && carRoute.points.length >= 2) {
    if (autoFit) fitRouteBounds()
    return
  }

  if (routeFetchTimer) clearTimeout(routeFetchTimer)
  if (activeRouteAbort) activeRouteAbort.abort()

  const runFetch = async () => {
    const ctrl = new AbortController()
    activeRouteAbort = ctrl
    routingLoading.value = true
    requestCanvasDraw()
    try {
      const res = await fetchMultiStopCarRoadRoute(wps, ctrl.signal)
      if (!ctrl.signal.aborted) {
        lastRouteKey = key
        carRoute.points = res.points
        carRoute.distanceKm = res.distanceKm
        carRoute.durationMin = res.durationMin
        carRoute.isRealRoad = res.isRealRoad
        routingLoading.value = false
        if (autoFit) {
          fitRouteBounds()
        } else {
          requestCanvasDraw()
        }
      }
    } catch {
      if (!ctrl.signal.aborted) {
        routingLoading.value = false
        requestCanvasDraw()
      }
    }
  }

  if (immediate) {
    void runFetch()
  } else {
    routeFetchTimer = setTimeout(() => {
      void runFetch()
    }, 160)
  }
}

watch(
  effectiveRoutingWaypoints,
  () => {
    if (!props.open) return
    scheduleCarRoadRouteRefresh(pointerState.draggingPin ? false : true, false)
  },
  { deep: true }
)

function openSuggestions(): void {
  if (hideAcTimer) clearTimeout(hideAcTimer)
  suggestions.value = localPlaceSuggestions(searchQuery.value, 7)
  acOpen.value = suggestions.value.length > 0
}

function scheduleHideSuggestions(): void {
  if (hideAcTimer) clearTimeout(hideAcTimer)
  hideAcTimer = setTimeout(() => {
    acOpen.value = false
  }, 160)
}

function clearSearchInput(): void {
  searchQuery.value = ''
  suggestions.value = localPlaceSuggestions('', 7)
  acOpen.value = true
}

function onSearchInput(): void {
  const raw = searchQuery.value.trim()
  // Immediately detect pasted Google Maps URL or raw lat,lng coordinates
  const pastedCoords = extractCoordsFromMapsInput(raw)
  if (pastedCoords.length > 0) {
    const first = pastedCoords[0]!
    acOpen.value = false
    void setPinAndReverseGeocode(first.lat, first.lng, true)
    return
  }

  suggestions.value = localPlaceSuggestions(raw, 7)
  acOpen.value = suggestions.value.length > 0

  if (searchDebounce) clearTimeout(searchDebounce)
  if (activeSearchAbort) activeSearchAbort.abort()
  if (raw.length < 3) return

  searchDebounce = setTimeout(async () => {
    const ctrl = new AbortController()
    activeSearchAbort = ctrl
    const hits = await searchVietnamPlaceSuggestions(raw, ctrl.signal, 8)
    if (!ctrl.signal.aborted) {
      suggestions.value = hits
      acOpen.value = hits.length > 0
    }
  }, 220)
}

function pickSuggestion(item: PlaceSuggestionItem): void {
  acOpen.value = false
  const cleanName = sanitizeStopLabelForRoute(item.name)
  pickedPoint.label = cleanName
  pickedPoint.lat = item.lat
  pickedPoint.lng = item.lng
  searchQuery.value = cleanName
  cacheResolvedCoordinate(cleanName, item.lat, item.lng)
  camera.lat = item.lat
  camera.lng = item.lng
  camera.zoom = 15
  requestCanvasDraw()
}

async function resolveTypedAddress(query: string): Promise<void> {
  const clean = query.trim()
  if (!clean) return
  const pasted = extractCoordsFromMapsInput(clean)
  if (pasted.length > 0) {
    const pt = pasted[0]!
    await setPinAndReverseGeocode(pt.lat, pt.lng, true)
    return
  }
  searching.value = true
  try {
    const hits = await searchVietnamPlaceSuggestions(clean, undefined, 5)
    if (hits.length > 0) {
      const top = hits[0]!
      const label = sanitizeStopLabelForRoute(top.name)
      pickedPoint.label = label
      pickedPoint.lat = top.lat
      pickedPoint.lng = top.lng
      cacheResolvedCoordinate(label, top.lat, top.lng)
      camera.lat = top.lat
      camera.lng = top.lng
      camera.zoom = 15
      requestCanvasDraw()
    } else {
      pickedPoint.label = sanitizeStopLabelForRoute(clean)
    }
  } finally {
    searching.value = false
  }
}

async function runManualSearch(): Promise<void> {
  acOpen.value = false
  await resolveTypedAddress(searchQuery.value)
}

function switchMode(mode: 'pin' | 'sat' | 'gmap'): void {
  mapMode.value = mode
  if (mode === 'pin' || mode === 'sat') {
    nextTick(() => {
      syncCanvasSize()
      requestCanvasDraw()
    })
  }
}

async function setPinAndReverseGeocode(lat: number, lng: number, recenter = false): Promise<void> {
  if (!isVietnamCoord(lat, lng)) return
  pickedPoint.lat = lat
  pickedPoint.lng = lng
  if (recenter) {
    camera.lat = lat
    camera.lng = lng
    camera.zoom = Math.max(camera.zoom, 15)
  }
  requestCanvasDraw()

  if (activeReverseAbort) activeReverseAbort.abort()
  const ctrl = new AbortController()
  activeReverseAbort = ctrl
  reverseLoading.value = true
  try {
    const res = await reverseGeocodeVietnam(lat, lng, props.lang || 'vi', ctrl.signal)
    if (!ctrl.signal.aborted) {
      pickedPoint.label = res.label
      searchQuery.value = res.label
    }
  } finally {
    if (!ctrl.signal.aborted) {
      reverseLoading.value = false
      requestCanvasDraw()
    }
  }
}

function confirmSelection(continuePicking: boolean): void {
  const finalLabel = sanitizeStopLabelForRoute(pickedPoint.label || searchQuery.value)
  if (!finalLabel) return

  const nextRoute = applyPickedStopToRoute(props.routeValue, activeSlot.value, finalLabel, {
    lat: pickedPoint.lat,
    lng: pickedPoint.lng
  })
  emit('updateRoute', nextRoute)

  if (!continuePicking) {
    emit('close')
    return
  }

  nextTick(() => {
    const updatedStops = parseMultiStopRoute(nextRoute).stops
    if (updatedStops.length <= 1) {
      hydrateSlotState({ kind: 'dropoff' })
    } else {
      hydrateSlotState({ kind: 'add' })
    }
  })
}

/* ---------------- Slippy Tile Interactive Canvas Map Engine ---------------- */
const tileImageCache = new Map<string, HTMLImageElement>()
const failedTileKeys = new Set<string>()
let rafId: number | null = null
let resizeObs: ResizeObserver | null = null

function latLngToWorld(lat: number, lng: number, zoom: number): { wx: number; wy: number } {
  const scale = 256 * Math.pow(2, zoom)
  const clampedLat = Math.max(-85.0511, Math.min(85.0511, lat))
  const sinLat = Math.sin((clampedLat * Math.PI) / 180)
  const wx = ((lng + 180) / 360) * scale
  const wy = (0.5 - Math.log((1 + sinLat) / (1 - sinLat)) / (4 * Math.PI)) * scale
  return { wx, wy }
}

function worldToLatLng(wx: number, wy: number, zoom: number): { lat: number; lng: number } {
  const scale = 256 * Math.pow(2, zoom)
  const lng = (wx / scale) * 360 - 180
  const n = Math.PI - (2 * Math.PI * wy) / scale
  const lat = (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)))
  return { lat, lng }
}

function latLngToScreen(
  lat: number,
  lng: number,
  vw: number,
  vh: number
): { x: number; y: number } {
  const centerW = latLngToWorld(camera.lat, camera.lng, camera.zoom)
  const ptW = latLngToWorld(lat, lng, camera.zoom)
  return {
    x: ptW.wx - (centerW.wx - vw / 2),
    y: ptW.wy - (centerW.wy - vh / 2)
  }
}

function screenToLatLng(sx: number, sy: number, vw: number, vh: number): { lat: number; lng: number } {
  const centerW = latLngToWorld(camera.lat, camera.lng, camera.zoom)
  const wx = centerW.wx - vw / 2 + sx
  const wy = centerW.wy - vh / 2 + sy
  return worldToLatLng(wx, wy, camera.zoom)
}

function tileUrlsFor(style: 'pin' | 'sat', z: number, x: number, y: number): string[] {
  if (style === 'sat') {
    return [
      `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z}/${y}/${x}`,
      `https://tile.openstreetmap.de/${z}/${x}/${y}.png`
    ]
  }
  const sub = ['a', 'b', 'c'][(x + y) % 3] || 'a'
  return [
    `https://tile.openstreetmap.de/${z}/${x}/${y}.png`,
    `https://${sub}.tile.openstreetmap.fr/hot/${z}/${x}/${y}.png`,
    `https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/${z}/${y}/${x}`
  ]
}

function getOrLoadTile(style: 'pin' | 'sat', z: number, x: number, y: number, tier = 0): HTMLImageElement | null {
  if (!import.meta.client || typeof Image === 'undefined') return null
  const urls = tileUrlsFor(style, z, x, y)
  if (tier >= urls.length) return null
  const key = `${style}:${z}/${x}/${y}@${tier}`
  const existing = tileImageCache.get(key)
  if (existing) {
    return existing.complete && existing.naturalWidth > 0 ? existing : null
  }
  if (failedTileKeys.has(key)) {
    return getOrLoadTile(style, z, x, y, tier + 1)
  }

  const img = new Image()
  img.decoding = 'async'
  img.onload = () => {
    requestCanvasDraw()
  }
  img.onerror = () => {
    tileImageCache.delete(key)
    failedTileKeys.add(key)
    getOrLoadTile(style, z, x, y, tier + 1)
    requestCanvasDraw()
  }
  img.src = urls[tier]!
  tileImageCache.set(key, img)
  return null
}

let logicalWidth = 760
let logicalHeight = 330

function syncCanvasSize(): void {
  const wrap = pinWrapRef.value
  const canvas = mapCanvasRef.value
  if (!wrap || !canvas || !import.meta.client) return
  const rect = wrap.getBoundingClientRect()
  const w = Math.max(280, Math.round(rect.width || 760))
  const h = Math.max(240, Math.round(rect.height || 330))
  logicalWidth = w
  logicalHeight = h
  const dpr = Math.min(window.devicePixelRatio || 1, 2)
  if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) {
    canvas.width = Math.round(w * dpr)
    canvas.height = Math.round(h * dpr)
  }
}

function requestCanvasDraw(): void {
  if (!import.meta.client || !props.open) return
  if (rafId !== null) return
  rafId = window.requestAnimationFrame(() => {
    rafId = null
    drawCanvas()
  })
}

function drawPinMarker(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  color: string,
  badgeText: string,
  isPrimary: boolean
): void {
  ctx.save()
  // Ground shadow
  ctx.beginPath()
  ctx.ellipse(x, y + 2, isPrimary ? 8 : 5, isPrimary ? 3.5 : 2.5, 0, 0, Math.PI * 2)
  ctx.fillStyle = 'rgba(15, 23, 42, 0.28)'
  ctx.fill()

  const r = isPrimary ? 13 : 9.5
  const cy = y - (isPrimary ? 24 : 17)

  // Teardrop pin body
  ctx.beginPath()
  ctx.moveTo(x, y)
  ctx.bezierCurveTo(x - r, cy + r * 0.65, x - r, cy - r * 0.85, x, cy - r)
  ctx.bezierCurveTo(x + r, cy - r * 0.85, x + r, cy + r * 0.65, x, y)
  ctx.closePath()
  ctx.fillStyle = color
  ctx.fill()
  ctx.lineWidth = isPrimary ? 2.4 : 1.8
  ctx.strokeStyle = '#FFFFFF'
  ctx.stroke()

  // Inner circle
  ctx.beginPath()
  ctx.arc(x, cy - 1, isPrimary ? 5 : 3.5, 0, Math.PI * 2)
  ctx.fillStyle = '#FFFFFF'
  ctx.fill()

  // Label pill above pin
  if (badgeText) {
    ctx.font = isPrimary ? '700 11px Inter, sans-serif' : '700 10px Inter, sans-serif'
    const padX = 7
    const textW = Math.min(185, ctx.measureText(badgeText).width)
    const boxW = textW + padX * 2
    const boxH = isPrimary ? 21 : 18
    const bx = x - boxW / 2
    const by = cy - r - boxH - 5

    ctx.beginPath()
    ctx.roundRect(bx, by, boxW, boxH, 6)
    ctx.fillStyle = isPrimary ? '#0F172A' : 'rgba(255,255,255,0.94)'
    ctx.fill()
    ctx.lineWidth = 1.2
    ctx.strokeStyle = isPrimary ? '#FFFFFF' : color
    ctx.stroke()

    ctx.fillStyle = isPrimary ? '#FFFFFF' : '#0F172A'
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    const clipped = badgeText.length > 26 ? `${badgeText.slice(0, 24)}…` : badgeText
    ctx.fillText(clipped, x, by + boxH / 2)
  }
  ctx.restore()
}

function drawCanvas(): void {
  const canvas = mapCanvasRef.value
  if (!canvas) return
  const ctx = canvas.getContext('2d')
  if (!ctx) return

  const dpr = Math.min((import.meta.client && window.devicePixelRatio) || 1, 2)
  const vw = logicalWidth
  const vh = logicalHeight

  ctx.save()
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0)

  // 1. Subtle grid background while tiles stream in
  ctx.fillStyle = '#E2E8F0'
  ctx.fillRect(0, 0, vw, vh)
  ctx.strokeStyle = '#CBD5E1'
  ctx.lineWidth = 1
  for (let gx = 0; gx <= vw; gx += 32) {
    ctx.beginPath()
    ctx.moveTo(gx, 0)
    ctx.lineTo(gx, vh)
    ctx.stroke()
  }
  for (let gy = 0; gy <= vh; gy += 32) {
    ctx.beginPath()
    ctx.moveTo(0, gy)
    ctx.lineTo(vw, gy)
    ctx.stroke()
  }

  // 2. Slippy OSM street tiles
  const z = camera.zoom
  const maxTile = (1 << z) - 1
  const centerW = latLngToWorld(camera.lat, camera.lng, z)
  const topLeftWx = centerW.wx - vw / 2
  const topLeftWy = centerW.wy - vh / 2

  const minTx = Math.floor(topLeftWx / 256)
  const maxTx = Math.floor((topLeftWx + vw) / 256)
  const minTy = Math.max(0, Math.floor(topLeftWy / 256))
  const maxTy = Math.min(maxTile, Math.floor((topLeftWy + vh) / 256))

  const activeStyle: 'pin' | 'sat' = mapMode.value === 'sat' ? 'sat' : 'pin'
  for (let tx = minTx; tx <= maxTx; tx++) {
    const wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1)
    for (let ty = minTy; ty <= maxTy; ty++) {
      const dx = tx * 256 - topLeftWx
      const dy = ty * 256 - topLeftWy
      const img = getOrLoadTile(activeStyle, z, wrappedTx, ty)
      if (img) {
        ctx.drawImage(img, dx, dy, 256.5, 256.5)
      }
    }
  }

  // 3. Draw Car Driving Road Polyline (OSRM / Valhalla real road geometry + direction arrows)
  const roadLatLngs =
    carRoute.points.length >= 2 ? carRoute.points : effectiveRoutingWaypoints.value
  const roadScreenPts = roadLatLngs.map(pt => latLngToScreen(pt.lat, pt.lng, vw, vh))

  if (roadScreenPts.length >= 2) {
    ctx.save()
    if (!carRoute.isRealRoad && routingLoading.value) {
      // Provisional guide line for ~150ms while real car road geometry loads
      ctx.beginPath()
      ctx.moveTo(roadScreenPts[0]!.x, roadScreenPts[0]!.y)
      for (let i = 1; i < roadScreenPts.length; i++) {
        ctx.lineTo(roadScreenPts[i]!.x, roadScreenPts[i]!.y)
      }
      ctx.strokeStyle = 'rgba(37, 99, 235, 0.75)'
      ctx.lineWidth = 4
      ctx.lineCap = 'round'
      ctx.lineJoin = 'round'
      ctx.setLineDash([8, 6])
      ctx.stroke()
    } else {
      // Outer white contrast halo (stands out on both Street & Satellite layers)
      ctx.beginPath()
      ctx.moveTo(roadScreenPts[0]!.x, roadScreenPts[0]!.y)
      for (let i = 1; i < roadScreenPts.length; i++) {
        ctx.lineTo(roadScreenPts[i]!.x, roadScreenPts[i]!.y)
      }
      ctx.lineCap = 'round'
      ctx.lineJoin = 'round'
      ctx.strokeStyle = 'rgba(255, 255, 255, 0.9)'
      ctx.lineWidth = 9
      ctx.stroke()

      // Deep navy road casing
      ctx.strokeStyle = '#1E3A8A'
      ctx.lineWidth = 6.8
      ctx.stroke()

      // Vibrant royal-blue car route fill
      ctx.strokeStyle = '#2563EB'
      ctx.lineWidth = 4.4
      ctx.stroke()

      // White directional chevrons along the car driving direction
      ctx.strokeStyle = 'rgba(255, 255, 255, 0.94)'
      ctx.lineWidth = 1.8
      let distSinceArrow = 24
      for (let i = 0; i < roadScreenPts.length - 1; i++) {
        const a = roadScreenPts[i]!
        const b = roadScreenPts[i + 1]!
        const segLen = Math.hypot(b.x - a.x, b.y - a.y)
        if (segLen < 2) continue
        const angle = Math.atan2(b.y - a.y, b.x - a.x)
        let cursor = 56 - distSinceArrow
        while (cursor <= segLen) {
          if (cursor >= 0) {
            const t = cursor / segLen
            const cx = a.x + (b.x - a.x) * t
            const cy = a.y + (b.y - a.y) * t
            const wing = 3.8
            ctx.beginPath()
            ctx.moveTo(cx - wing * Math.cos(angle - 0.65), cy - wing * Math.sin(angle - 0.65))
            ctx.lineTo(cx, cy)
            ctx.lineTo(cx - wing * Math.cos(angle + 0.65), cy - wing * Math.sin(angle + 0.65))
            ctx.stroke()
          }
          cursor += 56
        }
        distSinceArrow = (distSinceArrow + segLen) % 56
      }
    }
    ctx.restore()
  }

  // 4. Draw non-active existing route stop pins (skip activeEditingIndex so labels never double-stack!)
  const existingPins = resolvedRoutePins.value
  const editingIdx = activeEditingIndex.value
  for (const p of existingPins) {
    if (!p.coord || p.index === editingIdx) continue
    const scr = latLngToScreen(p.coord.lat, p.coord.lng, vw, vh)
    const color =
      p.index === 0
        ? '#059669'
        : p.index === existingPins.length - 1 && existingPins.length > 1
          ? '#E11D48'
          : '#D97706'
    const prefix =
      p.index === 0
        ? 'Đón: '
        : p.index === existingPins.length - 1 && existingPins.length > 1
          ? 'Trả: '
          : `#${p.index}: `
    drawPinMarker(ctx, scr.x, scr.y, color, `${prefix}${p.label}`, false)
  }

  // 5. Active draggable pin
  const activeScr = latLngToScreen(pickedPoint.lat, pickedPoint.lng, vw, vh)
  const activeColor = isSlotActive('pickup')
    ? '#059669'
    : isSlotActive('dropoff')
      ? '#E11D48'
      : '#1D4ED8'
  drawPinMarker(ctx, activeScr.x, activeScr.y, activeColor, displayPickedLabel.value, true)

  ctx.restore()
}

/* ---------------- Pointer Drag / Pan / Click / Wheel Handlers ---------------- */
const pointerState = reactive({
  active: false,
  draggingPin: false,
  moved: false,
  startX: 0,
  startY: 0,
  startCamLat: 0,
  startCamLng: 0
})

function canvasCoordsFromEvent(ev: PointerEvent | WheelEvent): { sx: number; sy: number } {
  const canvas = mapCanvasRef.value
  if (!canvas) return { sx: logicalWidth / 2, sy: logicalHeight / 2 }
  const rect = canvas.getBoundingClientRect()
  return {
    sx: ev.clientX - rect.left,
    sy: ev.clientY - rect.top
  }
}

function onCanvasPointerDown(ev: PointerEvent): void {
  const canvas = mapCanvasRef.value
  if (!canvas) return
  canvas.setPointerCapture(ev.pointerId)
  const { sx, sy } = canvasCoordsFromEvent(ev)
  const pinScr = latLngToScreen(pickedPoint.lat, pickedPoint.lng, logicalWidth, logicalHeight)
  const nearPin = Math.hypot(sx - pinScr.x, sy - (pinScr.y - 16)) <= 24

  pointerState.active = true
  pointerState.draggingPin = nearPin
  pointerState.moved = false
  pointerState.startX = sx
  pointerState.startY = sy
  pointerState.startCamLat = camera.lat
  pointerState.startCamLng = camera.lng
}

function onCanvasPointerMove(ev: PointerEvent): void {
  if (!pointerState.active) return
  const { sx, sy } = canvasCoordsFromEvent(ev)
  const dx = sx - pointerState.startX
  const dy = sy - pointerState.startY
  if (Math.hypot(dx, dy) > 4) {
    pointerState.moved = true
  }

  if (pointerState.draggingPin) {
    const ll = screenToLatLng(sx, sy, logicalWidth, logicalHeight)
    if (isVietnamCoord(ll.lat, ll.lng)) {
      pickedPoint.lat = ll.lat
      pickedPoint.lng = ll.lng
      requestCanvasDraw()
    }
    return
  }

  const startW = latLngToWorld(pointerState.startCamLat, pointerState.startCamLng, camera.zoom)
  const nextCenter = worldToLatLng(startW.wx - dx, startW.wy - dy, camera.zoom)
  camera.lat = Math.max(8.0, Math.min(23.8, nextCenter.lat))
  camera.lng = Math.max(102.0, Math.min(110.2, nextCenter.lng))
  requestCanvasDraw()
}

function onCanvasPointerUp(ev: PointerEvent): void {
  if (!pointerState.active) return
  const wasDraggingPin = pointerState.draggingPin
  const wasMoved = pointerState.moved
  pointerState.active = false
  pointerState.draggingPin = false

  const { sx, sy } = canvasCoordsFromEvent(ev)
  if (wasDraggingPin && wasMoved) {
    void setPinAndReverseGeocode(pickedPoint.lat, pickedPoint.lng, false)
  } else if (!wasMoved) {
    const clicked = screenToLatLng(sx, sy, logicalWidth, logicalHeight)
    if (isVietnamCoord(clicked.lat, clicked.lng)) {
      void setPinAndReverseGeocode(clicked.lat, clicked.lng, false)
    }
  }
}

function onCanvasWheel(ev: WheelEvent): void {
  const delta = ev.deltaY < 0 ? 1 : -1
  changeZoom(delta)
}

function changeZoom(delta: number): void {
  const next = Math.max(8, Math.min(18, camera.zoom + delta))
  if (next !== camera.zoom) {
    camera.zoom = next
    requestCanvasDraw()
  }
}

function recenterOnPin(): void {
  camera.lat = pickedPoint.lat
  camera.lng = pickedPoint.lng
  requestCanvasDraw()
}

watch(
  () => props.open,
  isOpen => {
    if (!isOpen) return
    lastRouteKey = ''
    const stops = currentStops.value
    const defaultSlot: MapPickerSlotTarget =
      props.initialSlot ??
      (stops.length === 0
        ? { kind: 'pickup' }
        : stops.length === 1
          ? { kind: 'dropoff' }
          : { kind: 'pickup' })
    hydrateSlotState(defaultSlot)

    nextTick(async () => {
      syncCanvasSize()
      await ensureExistingStopsGeocoded()
      scheduleCarRoadRouteRefresh(true, stops.length >= 2)
      requestCanvasDraw()
      if (import.meta.client && pinWrapRef.value && typeof ResizeObserver !== 'undefined') {
        resizeObs?.disconnect()
        resizeObs = new ResizeObserver(() => {
          syncCanvasSize()
          requestCanvasDraw()
        })
        resizeObs.observe(pinWrapRef.value)
      }
    })
  },
  { immediate: true }
)

onBeforeUnmount(() => {
  if (searchDebounce) clearTimeout(searchDebounce)
  if (hideAcTimer) clearTimeout(hideAcTimer)
  if (routeFetchTimer) clearTimeout(routeFetchTimer)
  if (activeSearchAbort) activeSearchAbort.abort()
  if (activeReverseAbort) activeReverseAbort.abort()
  if (activeRouteAbort) activeRouteAbort.abort()
  if (rafId !== null && import.meta.client) {
    window.cancelAnimationFrame(rafId)
  }
  resizeObs?.disconnect()
})
</script>
