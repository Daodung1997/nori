<template>
  <div class="col-span-full flex flex-col gap-3">
    <!-- Ô 1: Lộ trình đón -> trả (1 ô text duy nhất cách nhau bởi -> hoặc -, kèm nút Chọn trên Maps) -->
    <div class="field full !mb-0">
      <label :class="{ req: required }">
        {{ routeLabel || bi('Lộ trình đón → trả', '乗降ルート', 'Pickup → Drop-off Route') }}
      </label>

      <div class="relative flex items-center gap-2">
        <div class="relative flex-1 min-w-0">
          <input
            :value="routeValue"
            class="input w-full"
            :class="{ invalid: Boolean(routeError) }"
            :data-testid="`${testIdPrefix === 'disp' ? 'inp_disp_route' : `inp_${testIdPrefix}_route`}`"
            autocomplete="off"
            :placeholder="
              routePlaceholder || bi(
                'VD: Myrcella Đào Tấn -> KCN Yên Phong - KCN Thăng Long (hoặc bấm Chọn trên Maps)',
                '例: ダオタン Myrcella -> イエンフォン - タンロン工業団地（またはマップから選択）',
                'e.g. Myrcella Dao Tan -> Yen Phong IP - Thang Long IP (or click Pick on Maps)'
              )
            "
            maxlength="255"
            @focus="onRouteFocus"
            @input="onRouteChange(($event.target as HTMLInputElement).value)"
            @blur="onRouteBlur"
          >

          <!-- Inline Place Autocomplete for trailing segment -->
          <div
            v-if="routeAcOpen && routeSuggestions.length > 0"
            :data-testid="`${testIdPrefix === 'disp' ? 'ac_disp_route' : `ac_${testIdPrefix}_route`}`"
            class="absolute left-0 right-0 top-[calc(100%+4px)] z-[10025] max-h-[210px] overflow-y-auto rounded-xl border border-slate-300 bg-white shadow-xl"
          >
            <button
              v-for="(sug, idx) in routeSuggestions"
              :key="`route-sug-${idx}-${sug.name}`"
              type="button"
              class="w-full text-left px-3 py-2 border-b border-slate-100 last:border-b-0 hover:bg-blue-50 transition-colors cursor-pointer"
              @mousedown.prevent="applyInlineSuggestion(sug)"
            >
              <div class="text-[12.5px] font-bold text-slate-800 flex items-center gap-1.5">
                <span>📍</span>
                <span class="truncate">{{ sug.name }}</span>
              </div>
              <div class="text-[11px] text-slate-500 truncate pl-5">{{ sug.subtitle }}</div>
            </button>
          </div>
        </div>

        <button
          type="button"
          :data-testid="`${testIdPrefix === 'disp' ? 'btn_pick_map_route' : `btn_${testIdPrefix}_pick_map_route`}`"
          class="btn shrink-0 !h-[38px] !px-3 !border-blue-200 !bg-blue-50 !text-blue-700 hover:!bg-blue-100 font-bold"
          @click="openMapPicker()"
        >
          <MapPin class="w-4 h-4 shrink-0" />
          <span>{{ bi('Chọn trên Maps', 'マップから選択', 'Pick on Maps') }}</span>
        </button>
      </div>

      <!-- Interactive Stop Pills & Quick Pick Helpers -->
      <div class="mt-1.5 flex flex-wrap items-center gap-1.5 text-[11px] font-semibold text-slate-600">
        <template v-if="parsedStops.length >= 1">
          <template v-for="(st, idx) in parsedStops" :key="`preview-stop-${idx}`">
            <span v-if="idx > 0" class="text-slate-400">→</span>
            <button
              type="button"
              class="inline-flex items-center gap-1 rounded-md px-1.5 py-0.5 border transition-colors cursor-pointer"
              :class="
                idx === 0
                  ? 'bg-emerald-50 border-emerald-200 text-emerald-800 hover:bg-emerald-100'
                  : idx === parsedStops.length - 1 && parsedStops.length > 1
                    ? 'bg-rose-50 border-rose-200 text-rose-800 hover:bg-rose-100'
                    : 'bg-amber-50 border-amber-200 text-amber-800 hover:bg-amber-100'
              "
              :title="bi('Bấm để chỉnh điểm này trên bản đồ', 'クリックしてマップで編集', 'Click to edit this stop on map')"
              @click="openMapPicker({ kind: 'index', index: idx })"
            >
              <span>{{ idx === 0 ? '🟢' : idx === parsedStops.length - 1 && parsedStops.length > 1 ? '🏁' : `🟠 ${idx}.` }}</span>
              <span>{{ st }}</span>
            </button>
          </template>

          <button
            v-if="parsedStops.length === 1"
            type="button"
            :data-testid="`${testIdPrefix === 'disp' ? 'btn_pick_map_dropoff' : `btn_${testIdPrefix}_pick_map_dropoff`}`"
            class="inline-flex items-center gap-1 rounded-md border border-dashed border-rose-300 bg-rose-50/70 px-2 py-0.5 text-[11px] font-bold text-rose-700 hover:bg-rose-100 transition-colors cursor-pointer"
            @click="openMapPicker({ kind: 'dropoff' })"
          >
            <span>🏁 {{ bi('+ Chọn Điểm trả trên Maps', '+ 降車場所をマップ選択', '+ Pick Drop-off on Maps') }}</span>
          </button>
          <button
            v-else
            type="button"
            :data-testid="`${testIdPrefix === 'disp' ? 'btn_pick_map_add_stop' : `btn_${testIdPrefix}_pick_map_add_stop`}`"
            class="inline-flex items-center gap-1 rounded-md border border-dashed border-blue-300 bg-blue-50/70 px-2 py-0.5 text-[11px] font-bold text-blue-700 hover:bg-blue-100 transition-colors cursor-pointer"
            @click="openMapPicker({ kind: 'add' })"
          >
            <span>＋ {{ bi('Thêm điểm trên Maps', 'マップで経由地追加', 'Add Stop on Maps') }}</span>
          </button>
        </template>

        <template v-else>
          <button
            type="button"
            :data-testid="`${testIdPrefix === 'disp' ? 'btn_pick_map_pickup' : `btn_${testIdPrefix}_pick_map_pickup`}`"
            class="inline-flex items-center gap-1 rounded-md border border-emerald-200 bg-emerald-50 px-2 py-0.5 text-[11px] font-bold text-emerald-700 hover:bg-emerald-100 transition-colors cursor-pointer"
            @click="openMapPicker({ kind: 'pickup' })"
          >
            <span>🟢 {{ bi('Chọn Điểm đón trên Maps', '迎車場所をマップ選択', 'Pick Pickup on Maps') }}</span>
          </button>
          <button
            type="button"
            :data-testid="`${testIdPrefix === 'disp' ? 'btn_pick_map_dropoff' : `btn_${testIdPrefix}_pick_map_dropoff`}`"
            class="inline-flex items-center gap-1 rounded-md border border-rose-200 bg-rose-50 px-2 py-0.5 text-[11px] font-bold text-rose-700 hover:bg-rose-100 transition-colors cursor-pointer"
            @click="openMapPicker({ kind: 'dropoff' })"
          >
            <span>🏁 {{ bi('Chọn Điểm trả trên Maps', '降車場所をマップ選択', 'Pick Drop-off on Maps') }}</span>
          </button>
        </template>
      </div>

      <div v-if="routeError" class="field-error">{{ routeError }}</div>
    </div>

    <!-- Ô 2: Link Google Maps lộ trình (Tự động sinh & cập nhật khi Ô 1 hoặc Map thay đổi) -->
    <div class="field full !mb-0">
      <div class="flex flex-wrap items-center justify-between gap-2 mb-1">
        <label class="!mb-0 flex items-center gap-1.5">
          <span>{{ mapsLabel || bi('🗺️ Link Google Maps lộ trình', '🗺️ Googleマップ経路URL', '🗺️ Google Maps Route Link') }}</span>
          <Loader2 v-if="geocodingMaps" class="w-3.5 h-3.5 animate-spin text-blue-600" />
        </label>
        <div class="flex flex-wrap items-center gap-1.5">
          <button
            type="button"
            :data-testid="`${testIdPrefix === 'disp' ? 'btn_disp_regen_maps' : `btn_${testIdPrefix}_regen_maps`}`"
            class="inline-flex items-center gap-1 rounded-md border border-blue-200 bg-blue-50 px-2 py-0.5 text-[11px] font-bold text-blue-700 hover:bg-blue-100 transition-colors cursor-pointer"
            @click="regenerateMapsUrl"
          >
            <RefreshCw class="w-3 h-3" />
            <span>{{ bi('Tự tạo từ lộ trình', 'ルートから自動生成', 'Generate from route') }}</span>
          </button>
          <a
            v-if="mapsUrlValue.trim().startsWith('http')"
            :href="mapsUrlValue.trim()"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex items-center gap-1 rounded-md border border-emerald-200 bg-emerald-50 px-2 py-0.5 text-[11px] font-bold text-emerald-700 hover:bg-emerald-100 transition-colors"
          >
            <ExternalLink class="w-3 h-3" />
            <span>{{ bi('Xem trên Google Maps', 'Googleマップで開く', 'View on Google Maps') }}</span>
          </a>
        </div>
      </div>
      <input
        :value="mapsUrlValue"
        class="input"
        :class="{ invalid: Boolean(mapsUrlError) }"
        :data-testid="`${testIdPrefix === 'disp' ? 'inp_disp_maps' : `inp_${testIdPrefix}_maps`}`"
        :placeholder="
          bi(
            'Tự động tạo từ lộ trình / chấm ghim bản đồ hoặc dán link Google Maps...',
            '上のルート・ピン指定から自動生成、またはGoogleマップURLを貼付...',
            'Auto-generated from route / map pin or paste Google Maps URL...'
          )
        "
        maxlength="500"
        @input="onManualMapsInput(($event.target as HTMLInputElement).value)"
        @blur="emit('touchMapsUrl')"
      >
      <div v-if="mapsUrlError" class="field-error">{{ mapsUrlError }}</div>
    </div>

    <!-- Interactive Map Picker Modal -->
    <NoriMapPickerModal
      :open="mapPickerOpen"
      :route-value="routeValue"
      :initial-slot="mapPickerSlot"
      :lang="activeLang"
      :bi="bi"
      @close="mapPickerOpen = false"
      @update-route="onMapPickerUpdateRoute"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, ref, watch } from 'vue'
import { ExternalLink, Loader2, MapPin, RefreshCw } from 'lucide-vue-next'
import NoriMapPickerModal from '~/components/nori/NoriMapPickerModal.vue'
import {
  buildMultiStopGoogleMapsUrl,
  buildMultiStopGoogleMapsUrlAsync,
  cacheResolvedCoordinate,
  composeMultiStopRoute,
  isAutoGeneratedMapsUrl,
  localPlaceSuggestions,
  parseMultiStopRoute,
  sanitizeStopLabelForRoute,
  searchVietnamPlaceSuggestions,
  type MapPickerSlotTarget,
  type PlaceSuggestionItem
} from '~/lib/multiStopRoute'

const props = withDefaults(
  defineProps<{
    routeValue: string
    mapsUrlValue: string
    routeError?: string
    mapsUrlError?: string
    required?: boolean
    routeLabel?: string
    mapsLabel?: string
    routePlaceholder?: string
    testIdPrefix?: string
    bi: (vi: string, ja: string, en?: string) => string
  }>(),
  {
    routeError: '',
    mapsUrlError: '',
    required: true,
    routeLabel: '',
    mapsLabel: '',
    routePlaceholder: '',
    testIdPrefix: 'disp'
  }
)

const emit = defineEmits<{
  (e: 'update:routeValue', value: string): void
  (e: 'update:mapsUrlValue', value: string): void
  (e: 'touchRoute'): void
  (e: 'touchMapsUrl'): void
}>()

const activeLang = computed(() => props.bi('vi', 'ja', 'en'))
const parsedStops = computed(() => parseMultiStopRoute(props.routeValue).stops)
const manualMapsPinned = ref(!isAutoGeneratedMapsUrl(props.mapsUrlValue))
const geocodingMaps = ref(false)

const mapPickerOpen = ref(false)
const mapPickerSlot = ref<MapPickerSlotTarget | undefined>(undefined)

const routeAcOpen = ref(false)
const routeSuggestions = ref<PlaceSuggestionItem[]>([])

let internalMapsEmit = false
let geocodeTimer: ReturnType<typeof setTimeout> | null = null
let activeAbort: AbortController | null = null
let routeAcTimer: ReturnType<typeof setTimeout> | null = null
let routeAcHideTimer: ReturnType<typeof setTimeout> | null = null
let routeAcAbort: AbortController | null = null

watch(
  () => props.mapsUrlValue,
  nextUrl => {
    if (internalMapsEmit) return
    manualMapsPinned.value = !isAutoGeneratedMapsUrl(nextUrl)
  }
)

watch(
  () => props.routeValue,
  nextRoute => {
    if (!manualMapsPinned.value || isAutoGeneratedMapsUrl(props.mapsUrlValue)) {
      syncMapsFromRoute(nextRoute)
    }
  },
  { immediate: true }
)

function emitAutoMapsUrl(url: string): void {
  internalMapsEmit = true
  emit('update:mapsUrlValue', url)
  setTimeout(() => {
    internalMapsEmit = false
  }, 0)
}

function syncMapsFromRoute(rawRoute: string, force = false): void {
  if (!force && manualMapsPinned.value && !isAutoGeneratedMapsUrl(props.mapsUrlValue)) {
    return
  }
  const stops = parseMultiStopRoute(rawRoute).stops
  const instantUrl = stops.length >= 1 ? buildMultiStopGoogleMapsUrl(stops) : ''
  emitAutoMapsUrl(instantUrl)

  if (geocodeTimer) clearTimeout(geocodeTimer)
  if (activeAbort) activeAbort.abort()

  if (stops.length === 0) {
    geocodingMaps.value = false
    return
  }

  geocodingMaps.value = true
  geocodeTimer = setTimeout(async () => {
    const ctrl = new AbortController()
    activeAbort = ctrl
    const refinedUrl = await buildMultiStopGoogleMapsUrlAsync(rawRoute, ctrl.signal)
    if (!ctrl.signal.aborted) {
      geocodingMaps.value = false
      if (force || !manualMapsPinned.value || isAutoGeneratedMapsUrl(props.mapsUrlValue)) {
        emitAutoMapsUrl(refinedUrl)
      }
    }
  }, 420)
}

function extractTrailingDraftSegment(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed || trimmed.endsWith(')')) return ''
  if (/(?:→|↔|->|=>|—|–|-|;)\s*$/.test(trimmed)) return ''
  const { stops } = parseMultiStopRoute(raw)
  return stops.length > 0 ? (stops[stops.length - 1] || '') : ''
}

function updateInlineAutocomplete(raw: string): void {
  const seg = extractTrailingDraftSegment(raw)
  routeSuggestions.value = localPlaceSuggestions(seg, 6)
  routeAcOpen.value = routeSuggestions.value.length > 0

  if (routeAcTimer) clearTimeout(routeAcTimer)
  if (routeAcAbort) routeAcAbort.abort()
  if (seg.length < 3) return

  routeAcTimer = setTimeout(async () => {
    const ctrl = new AbortController()
    routeAcAbort = ctrl
    const hits = await searchVietnamPlaceSuggestions(seg, ctrl.signal, 6)
    if (!ctrl.signal.aborted) {
      routeSuggestions.value = hits
      routeAcOpen.value = hits.length > 0
    }
  }, 220)
}

function onRouteFocus(): void {
  if (routeAcHideTimer) clearTimeout(routeAcHideTimer)
  const raw = props.routeValue
  if (!raw.trim() || /(?:→|↔|->|=>|—|–|-|;)\s*$/.test(raw.trim())) {
    routeSuggestions.value = localPlaceSuggestions('', 6)
    routeAcOpen.value = routeSuggestions.value.length > 0
    return
  }
  updateInlineAutocomplete(raw)
}

function onRouteBlur(): void {
  emit('touchRoute')
  if (routeAcHideTimer) clearTimeout(routeAcHideTimer)
  routeAcHideTimer = setTimeout(() => {
    routeAcOpen.value = false
  }, 150)
}

function applyInlineSuggestion(item: PlaceSuggestionItem): void {
  routeAcOpen.value = false
  const cleanName = sanitizeStopLabelForRoute(item.name)
  cacheResolvedCoordinate(cleanName, item.lat, item.lng)

  const raw = props.routeValue
  const trailingSep = /(?:→|↔|->|=>|—|–|-|;)\s*$/.test(raw.trim())
  const { stops, purposeNote } = parseMultiStopRoute(raw)
  const nextStops = [...stops]
  if (nextStops.length === 0 || trailingSep) {
    nextStops.push(cleanName)
  } else {
    nextStops[nextStops.length - 1] = cleanName
  }
  const nextRoute = composeMultiStopRoute(nextStops, purposeNote)
  emit('update:routeValue', nextRoute)
  emit('touchRoute')
  syncMapsFromRoute(nextRoute, true)
}

function onRouteChange(raw: string): void {
  emit('update:routeValue', raw)
  emit('touchRoute')
  syncMapsFromRoute(raw)
  updateInlineAutocomplete(raw)
}

function onManualMapsInput(raw: string): void {
  manualMapsPinned.value = !isAutoGeneratedMapsUrl(raw)
  emit('update:mapsUrlValue', raw)
  emit('touchMapsUrl')
}

function regenerateMapsUrl(): void {
  manualMapsPinned.value = false
  syncMapsFromRoute(props.routeValue, true)
}

function openMapPicker(slot?: MapPickerSlotTarget): void {
  routeAcOpen.value = false
  mapPickerSlot.value = slot
  mapPickerOpen.value = true
}

function onMapPickerUpdateRoute(nextRoute: string): void {
  manualMapsPinned.value = false
  emit('update:routeValue', nextRoute)
  emit('touchRoute')
  syncMapsFromRoute(nextRoute, true)
}

onBeforeUnmount(() => {
  if (geocodeTimer) clearTimeout(geocodeTimer)
  if (activeAbort) activeAbort.abort()
  if (routeAcTimer) clearTimeout(routeAcTimer)
  if (routeAcHideTimer) clearTimeout(routeAcHideTimer)
  if (routeAcAbort) routeAcAbort.abort()
})
</script>
