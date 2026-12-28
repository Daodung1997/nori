import { computed, nextTick, onBeforeUnmount, reactive, ref, watch } from 'vue'
import {
  ensureMapEngineClientConfigLoaded,
  mapEngineClientState
} from '~/composables/useMapEngineClient'
import {
  computeBestFitCamera,
  createSlippyCanvasPainter,
  latLngToScreen,
  latLngToWorld,
  screenToLatLng,
  worldToLatLng,
  type MapCameraState,
  type MapPickerMode,
  type ResolvedRoutePin
} from '~/composables/mapPickerCanvasRenderer'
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

export interface UseMapPickerControllerProps {
  open: boolean
  routeValue: string
  initialSlot?: MapPickerSlotTarget
  lang?: string
  bi: (vi: string, ja: string, en?: string) => string
}

export interface UseMapPickerControllerActions {
  onClose: () => void
  onUpdateRoute: (nextRoute: string) => void
}

const DEFAULT_HN = { lat: 21.0321, lng: 105.8126, label: 'Lotte Center Hà Nội, Ba Đình, Hà Nội' }

export function useMapPickerController(
  props: UseMapPickerControllerProps,
  actions: UseMapPickerControllerActions
) {
  const activeSlot = ref<MapPickerSlotTarget>({ kind: 'pickup' })
  const mapMode = ref<MapPickerMode>('pin')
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

  const camera = reactive<MapCameraState>({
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

  let logicalWidth = 760
  let logicalHeight = 330
  let rafId: number | null = null
  let resizeObs: ResizeObserver | null = null

  let searchDebounce: ReturnType<typeof setTimeout> | null = null
  let hideAcTimer: ReturnType<typeof setTimeout> | null = null
  let activeSearchAbort: AbortController | null = null
  let activeReverseAbort: AbortController | null = null
  let routeFetchTimer: ReturnType<typeof setTimeout> | null = null
  let activeRouteAbort: AbortController | null = null
  let lastRouteKey = ''

  const pointerState = reactive({
    active: false,
    draggingPin: false,
    moved: false,
    startX: 0,
    startY: 0,
    startCamLat: 0,
    startCamLng: 0
  })

  const currentStops = computed(() => parseMultiStopRoute(props.routeValue).stops)

  const resolvedRoutePins = computed<ResolvedRoutePin[]>(() => {
    void coordCacheTick.value
    return currentStops.value.map((st, idx) => ({
      index: idx,
      label: st,
      coord: matchPlaceCoordinate(st)
    }))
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

  const effectiveRoutingWaypoints = computed<Array<{ lat: number, lng: number }>>(() => {
    const pins = resolvedRoutePins.value
    const activeIdx = activeEditingIndex.value
    const activeCoord = isVietnamCoord(pickedPoint.lat, pickedPoint.lng)
      ? { lat: pickedPoint.lat, lng: pickedPoint.lng }
      : null

    const out: Array<{ lat: number, lng: number }> = []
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
        kind === 'dropoff'
        && currentStops.value.length >= 2
        && activeSlot.value.index === currentStops.value.length - 1
      ) {
        return true
      }
    }
    return false
  }

  function stopChipClass(idx: number): string {
    const selected = (activeSlot.value.kind === 'index' && activeSlot.value.index === idx)
      || (activeSlot.value.kind === 'pickup' && idx === 0)
      || (activeSlot.value.kind === 'dropoff' && currentStops.value.length >= 2 && idx === currentStops.value.length - 1)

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

  const painter = createSlippyCanvasPainter(() => {
    requestCanvasDraw()
  })

  function syncCanvasSize(): void {
    const wrap = pinWrapRef.value
    const canvas = mapCanvasRef.value
    if (!wrap || !canvas || typeof window === 'undefined') return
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

  function drawCanvas(): void {
    const canvas = mapCanvasRef.value
    if (!canvas) return
    const activePinColor = isSlotActive('pickup')
      ? '#059669'
      : isSlotActive('dropoff')
        ? '#E11D48'
        : '#1D4ED8'

    painter.paint({
      canvas,
      logicalWidth,
      logicalHeight,
      camera,
      mapMode: mapMode.value,
      carRoute,
      routingLoading: routingLoading.value,
      effectiveRoutingWaypoints: effectiveRoutingWaypoints.value,
      resolvedRoutePins: resolvedRoutePins.value,
      activeEditingIndex: activeEditingIndex.value,
      pickedPoint,
      activePinColor,
      displayPickedLabel: displayPickedLabel.value
    })
  }

  function requestCanvasDraw(): void {
    if (typeof window === 'undefined' || !props.open) return
    if (rafId !== null) return
    rafId = window.requestAnimationFrame(() => {
      rafId = null
      drawCanvas()
    })
  }

  function setPinWrapRef(el: HTMLDivElement | null): void {
    if (pinWrapRef.value === el) return
    resizeObs?.disconnect()
    pinWrapRef.value = el
    if (el && typeof window !== 'undefined' && typeof ResizeObserver !== 'undefined') {
      resizeObs = new ResizeObserver(() => {
        syncCanvasSize()
        requestCanvasDraw()
      })
      resizeObs.observe(el)
    }
  }

  function setMapCanvasRef(el: HTMLCanvasElement | null): void {
    mapCanvasRef.value = el
    if (el && props.open) {
      syncCanvasSize()
      requestCanvasDraw()
    }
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
    actions.onUpdateRoute(nextRoute)
    nextTick(() => {
      const remaining = parseMultiStopRoute(nextRoute).stops
      hydrateSlotState(remaining.length === 1 ? { kind: 'dropoff' } : { kind: 'pickup' })
    })
  }

  async function ensureExistingStopsGeocoded(): Promise<void> {
    const stops = currentStops.value
    if (stops.length === 0 || typeof fetch === 'undefined') return
    let added = false
    await Promise.all(
      stops.map(async (st) => {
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
    const nextCam = computeBestFitCamera(pts, logicalWidth, logicalHeight)
    if (!nextCam) return
    camera.lat = nextCam.lat
    camera.lng = nextCam.lng
    camera.zoom = nextCam.zoom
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

  function onSearchInput(nextValue: string): void {
    searchQuery.value = nextValue
    const raw = nextValue.trim()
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

  function switchMode(mode: MapPickerMode): void {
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
    actions.onUpdateRoute(nextRoute)

    if (!continuePicking) {
      actions.onClose()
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

  function canvasCoordsFromEvent(ev: PointerEvent | WheelEvent): { sx: number, sy: number } {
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
    const pinScr = latLngToScreen(camera, pickedPoint.lat, pickedPoint.lng, logicalWidth, logicalHeight)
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
      const ll = screenToLatLng(camera, sx, sy, logicalWidth, logicalHeight)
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
      const clicked = screenToLatLng(camera, sx, sy, logicalWidth, logicalHeight)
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
    effectiveRoutingWaypoints,
    () => {
      if (!props.open) return
      scheduleCarRoadRouteRefresh(pointerState.draggingPin ? false : true, false)
    },
    { deep: true }
  )

  watch(
    () => props.open,
    (isOpen) => {
      if (!isOpen) return
      lastRouteKey = ''
      const stops = currentStops.value
      const defaultSlot: MapPickerSlotTarget = props.initialSlot
        ?? (stops.length === 0
          ? { kind: 'pickup' }
          : stops.length === 1
            ? { kind: 'dropoff' }
            : { kind: 'pickup' })
      hydrateSlotState(defaultSlot)

      nextTick(async () => {
        await ensureMapEngineClientConfigLoaded()
        syncCanvasSize()
        await ensureExistingStopsGeocoded()
        scheduleCarRoadRouteRefresh(true, stops.length >= 2)
        requestCanvasDraw()
      })
    },
    { immediate: true }
  )

  watch(
    () => mapEngineClientState.revision,
    () => {
      if (!props.open) return
      lastRouteKey = ''
      scheduleCarRoadRouteRefresh(false, false)
      requestCanvasDraw()
    }
  )

  onBeforeUnmount(() => {
    if (searchDebounce) clearTimeout(searchDebounce)
    if (hideAcTimer) clearTimeout(hideAcTimer)
    if (routeFetchTimer) clearTimeout(routeFetchTimer)
    if (activeSearchAbort) activeSearchAbort.abort()
    if (activeReverseAbort) activeReverseAbort.abort()
    if (activeRouteAbort) activeRouteAbort.abort()
    if (rafId !== null && typeof window !== 'undefined') {
      window.cancelAnimationFrame(rafId)
    }
    resizeObs?.disconnect()
  })

  return {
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
  }
}
