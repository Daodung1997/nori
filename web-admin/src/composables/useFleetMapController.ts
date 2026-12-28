import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import {
  ensureMapEngineClientConfigLoaded,
  mapEngineClientState
} from '~/composables/useMapEngineClient'
import { useNori } from '~/composables/useNori'
import { subscribeNoriWs } from '~/lib/noriApi'
import {
  buildFallbackProvisionalRoute,
  buildFleetFilterChips,
  buildVehicleGoogleMapsUrl,
  computeBestFitBoundsView,
  computeMonotonicRoadProgress,
  computeOnMapDirectionTags,
  computePrimaryPhysicalRoadPoints,
  computeScreenChevronsAt,
  computeSelectedRoadSvg,
  computeSnappedVehiclePose,
  computeVisibleSlippyTiles,
  createCustomRoadHazardItem,
  handleSlippyTileError,
  latToWorldY,
  lonToWorldX,
  worldXToLon,
  worldYToLat
} from '~/composables/fleetMapHelpers'
import {
  DEFAULT_ROAD_HAZARDS,
  analyzeRouteHazards,
  clearClientRoadRouteCaches,
  compassHeadingLabel,
  evaluateDualRouteOptions,
  fetchRealRoadRoute,
  loadCustomRoadHazards,
  routeCacheKey,
  saveCustomRoadHazards,
  shortestRotationTarget,
  type DualRouteComparison,
  type RealRoadRouteResult,
  type RoadHazardZone
} from '~/lib/roadRoutingAndHazards'
import type {
  BackgroundRoadPolyline,
  FleetActiveTripDto,
  FleetFilterChip,
  FleetMapSummary,
  FleetVehicleMapItem,
  MapTileStyle,
  NewHazardDraftState,
  OnMapDirectionTags,
  ProjectedHazardPin,
  ProjectedVehicleMarker,
  RouteDirectionMode,
  SelectedEndpointsPx,
  SelectedHazardSegmentSvg,
  SelectedRoadSvgData,
  SnappedVehiclePose
} from '~/types/fleetMap'

export interface UseFleetMapControllerProps {
  vehicles: FleetVehicleMapItem[]
  summary: FleetMapSummary
  overdueCount: number
  loading?: boolean
  activeStateFilter: string
}

export function useFleetMapController(
  props: UseFleetMapControllerProps,
  onUpdateStateFilter: (filterKey: string) => void
) {
  const { bi, tri } = useNori()

  const mapBoxRef = ref<HTMLElement | null>(null)
  const viewportW = ref(860)
  const viewportH = ref(500)
  const centerLat = ref(21.052)
  const centerLng = ref(105.825)
  const zoom = ref(11)
  const mapTileStyle = ref<MapTileStyle>('osm')

  const selectedVehicleId = ref('')
  const hoveredVehicleId = ref('')
  const pinnedPlateVehicleId = ref('')
  const hoveredHazardId = ref('')

  const liveMotionEnabled = ref(true)
  const showSelectedRoute = ref(true)
  const showAllMovingRoutes = ref(false)
  const showTrafficHazards = ref(true)
  const isFullscreen = ref(false)
  const selectedDirectionMode = ref<RouteDirectionMode>('priority')
  const cameraMoving = ref(false)

  // Monotonic physical distance traveled (km) per active trip key (`vehicleId:bookingId`)
  const traveledKmByTrip = reactive<Record<string, number>>({})
  const continuousHeadings: Record<string, number> = {}
  let motionTimer: ReturnType<typeof setInterval> | null = null
  let cameraSettleTimer: ReturnType<typeof setTimeout> | null = null

  const fleetPage = ref(1)
  const fleetPageSize = ref(10)

  const resolvedRoadRoutes = reactive<Record<string, RealRoadRouteResult>>({})
  const routingBusyCount = ref(0)

  const customHazards = ref<RoadHazardZone[]>([])
  const activeHazardPopup = ref<RoadHazardZone | null>(null)
  const addingHazardPinMode = ref(false)
  const newHazardDraft = reactive<NewHazardDraftState>({
    open: false,
    lat: 21.0338,
    lng: 105.814,
    kind: 'congestion',
    road: '',
    badge: '',
    delayMin: 15,
    detail: ''
  })

  const allHazards = computed<RoadHazardZone[]>(() => [...DEFAULT_ROAD_HAZARDS, ...customHazards.value])

  let resizeObs: ResizeObserver | null = null
  let unsubscribeWs: (() => void) | null = null
  let isMounted = false
  const dragging = ref(false)
  let dragMovedPx = 0
  let lastPtrX = 0
  let lastPtrY = 0
  let lastVehicleSetSig = ''

  function setMapBoxRef(el: HTMLElement | null): void {
    if (mapBoxRef.value === el) return
    resizeObs?.disconnect()
    mapBoxRef.value = el
    if (isMounted && el) {
      measureViewport()
      if (typeof ResizeObserver !== 'undefined') {
        resizeObs = new ResizeObserver(() => measureViewport())
        resizeObs.observe(el)
      }
    }
  }

  function pulseCameraMoving(): void {
    cameraMoving.value = true
    if (cameraSettleTimer) clearTimeout(cameraSettleTimer)
    cameraSettleTimer = setTimeout(() => {
      cameraMoving.value = false
    }, 90)
  }

  function projectLatLng(lat: number, lng: number): { x: number, y: number } {
    const cWx = lonToWorldX(centerLng.value, zoom.value)
    const cWy = latToWorldY(centerLat.value, zoom.value)
    return {
      x: viewportW.value / 2 + (lonToWorldX(lng, zoom.value) - cWx),
      y: viewportH.value / 2 + (latToWorldY(lat, zoom.value) - cWy)
    }
  }

  function unprojectPxToLatLng(px: number, py: number): { lat: number, lng: number } {
    const cWx = lonToWorldX(centerLng.value, zoom.value)
    const cWy = latToWorldY(centerLat.value, zoom.value)
    return {
      lat: worldYToLat(cWy + (py - viewportH.value / 2), zoom.value),
      lng: worldXToLon(cWx + (px - viewportW.value / 2), zoom.value)
    }
  }

  function inViewport(x: number, y: number, pad = 45): boolean {
    return x >= -pad && x <= viewportW.value + pad && y >= -pad && y <= viewportH.value + pad
  }

  function isPlateTooltipVisible(vehicleId: string): boolean {
    return hoveredVehicleId.value === vehicleId || pinnedPlateVehicleId.value === vehicleId
  }

  function setLiveMotionEnabled(val: boolean): void {
    liveMotionEnabled.value = val
  }

  function setShowSelectedRoute(val: boolean): void {
    showSelectedRoute.value = val
    if (!val) showAllMovingRoutes.value = false
  }

  function setShowAllMovingRoutes(val: boolean): void {
    showAllMovingRoutes.value = val
    if (val) showSelectedRoute.value = true
  }

  function setShowTrafficHazards(val: boolean): void {
    showTrafficHazards.value = val
    if (!val) activeHazardPopup.value = null
  }

  const totalFleetPages = computed(() => Math.max(1, Math.ceil(props.vehicles.length / fleetPageSize.value)))

  const pagedVehicles = computed(() => {
    const start = (fleetPage.value - 1) * fleetPageSize.value
    return props.vehicles.slice(start, start + fleetPageSize.value)
  })

  const pageStartIdx = computed(() => (props.vehicles.length ? (fleetPage.value - 1) * fleetPageSize.value + 1 : 0))
  const pageEndIdx = computed(() => Math.min(props.vehicles.length, fleetPage.value * fleetPageSize.value))

  const visiblePageNumbers = computed(() => {
    const total = totalFleetPages.value
    if (total <= 5) return Array.from({ length: total }, (_, i) => i + 1)
    let start = Math.max(1, fleetPage.value - 2)
    const end = Math.min(total, start + 4)
    if (end - start < 4) start = Math.max(1, end - 4)
    const pages: number[] = []
    for (let p = start; p <= end; p++) pages.push(p)
    return pages
  })

  function setFleetPage(nextPage: number): void {
    fleetPage.value = Math.max(1, Math.min(totalFleetPages.value, nextPage))
  }

  function setFleetPageSize(nextSize: number): void {
    fleetPageSize.value = nextSize
    fleetPage.value = 1
  }

  const visibleTiles = computed(() =>
    computeVisibleSlippyTiles(
      mapTileStyle.value,
      zoom.value,
      centerLat.value,
      centerLng.value,
      viewportW.value,
      viewportH.value
    )
  )

  const selectedVehicle = computed<FleetVehicleMapItem | null>(() => {
    if (!props.vehicles.length || !selectedVehicleId.value) return null
    return props.vehicles.find(v => v.vehicle_id === selectedVehicleId.value) || null
  })

  const selectedResolvedRoute = computed<RealRoadRouteResult | null>(() => {
    const bk = selectedVehicle.value?.active_booking
    if (!bk) return null
    return resolvedRoadRoutes[routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)] || null
  })

  const selectedDualComparison = computed<DualRouteComparison | null>(() => {
    const bk = selectedVehicle.value?.active_booking
    if (!bk) return null
    const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
    const baseRoute = selectedResolvedRoute.value || buildFallbackProvisionalRoute(bk, resolvedRoadRoutes[key])
    return evaluateDualRouteOptions(baseRoute, allHazards.value, showTrafficHazards.value)
  })

  const activeEvaluatedDirection = computed(() => {
    const dual = selectedDualComparison.value
    if (!dual) return null
    return selectedDirectionMode.value === 'secondary' ? dual.secondaryDir : dual.priorityDir
  })

  const inactiveEvaluatedDirection = computed(() => {
    const dual = selectedDualComparison.value
    if (!dual) return null
    return selectedDirectionMode.value === 'secondary' ? dual.priorityDir : dual.secondaryDir
  })

  function getPrimaryPhysicalRoadPoints(bk: FleetActiveTripDto): { pts: Array<[number, number]>, distanceKm: number } {
    return computePrimaryPhysicalRoadPoints(bk, resolvedRoadRoutes, allHazards.value, showTrafficHazards.value)
  }

  function getSnappedVehiclePose(v: FleetVehicleMapItem): SnappedVehiclePose {
    return computeSnappedVehiclePose(
      v,
      resolvedRoadRoutes,
      allHazards.value,
      showTrafficHazards.value,
      traveledKmByTrip
    )
  }

  const selectedSnappedPose = computed<SnappedVehiclePose>(() => {
    if (!selectedVehicle.value) {
      return { lat: 21.0338, lng: 105.814, splitIndex: 0, bearingDeg: 0, progressRatio: 0, arrivedAtDest: false }
    }
    return getSnappedVehiclePose(selectedVehicle.value)
  })

  const selectedEffectiveSpeed = computed(() => {
    const v = selectedVehicle.value
    if (!v) return 0
    if (selectedSnappedPose.value.arrivedAtDest && v.gps_source !== 'DEVICE_GPS') return 0
    return v.speed_kmh
  })

  const selectedCompassText = computed(() => {
    const c = compassHeadingLabel(selectedSnappedPose.value.bearingDeg)
    const deg = ((Math.round(selectedSnappedPose.value.bearingDeg) % 360) + 360) % 360
    return `${c.arrow} ${bi(c.vi, c.ja, c.en)} (${deg}°)`
  })

  const activeSelectedRoadPoints = computed<Array<[number, number]>>(() => activeEvaluatedDirection.value?.points || [])

  const selectedRouteHazardAnalysis = computed(() =>
    activeEvaluatedDirection.value
      ? activeEvaluatedDirection.value.hazardAnalysis
      : analyzeRouteHazards([], allHazards.value)
  )

  const activeRouteDistanceKm = computed(() =>
    activeEvaluatedDirection.value?.distanceKm || selectedVehicle.value?.active_booking?.gps_service_km || 0
  )

  const activeRouteTotalEtaMin = computed(() => activeEvaluatedDirection.value?.totalEtaMin || 20)

  const projectedMarkers = computed<ProjectedVehicleMarker[]>(() =>
    props.vehicles
      .map((veh) => {
        const pose = getSnappedVehiclePose(veh)
        const p = projectLatLng(pose.lat, pose.lng)
        const prevAngle = continuousHeadings[veh.vehicle_id] ?? pose.bearingDeg
        const smoothAngle = shortestRotationTarget(prevAngle, pose.bearingDeg)
        continuousHeadings[veh.vehicle_id] = smoothAngle
        const isMoving = !pose.arrivedAtDest && veh.speed_kmh > 0 && (veh.fleet_state === 'on_trip' || veh.fleet_state === 'pickup')
        return { veh, x: p.x, y: p.y, rotationDeg: smoothAngle, isMoving }
      })
      .filter(m => inViewport(m.x, m.y))
  )

  const projectedHazards = computed<ProjectedHazardPin[]>(() =>
    allHazards.value
      .map((hazard) => {
        const p = projectLatLng(hazard.lat, hazard.lng)
        return { hazard, x: p.x, y: p.y }
      })
      .filter(h => inViewport(h.x, h.y, 80))
  )

  function pointsToSvgAttr(pts: Array<[number, number]>): string {
    return pts
      .map(([lat, lng]) => {
        const p = projectLatLng(lat, lng)
        return `${p.x.toFixed(1)},${p.y.toFixed(1)}`
      })
      .join(' ')
  }

  const backgroundRoadPolylines = computed<BackgroundRoadPolyline[]>(() =>
    props.vehicles
      .filter((v) => {
        if (!v.active_booking || v.vehicle_id === selectedVehicle.value?.vehicle_id) return false
        if (!['on_trip', 'pickup', 'overdue'].includes(v.fleet_state)) return false
        const key = routeCacheKey(
          v.active_booking.pickup_lat,
          v.active_booking.pickup_lng,
          v.active_booking.dropoff_lat,
          v.active_booking.dropoff_lng
        )
        return Boolean(resolvedRoadRoutes[key]) && getPrimaryPhysicalRoadPoints(v.active_booking).pts.length >= 2
      })
      .map((v) => {
        const bk = v.active_booking!
        const r = resolvedRoadRoutes[routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)]
        const pts = getPrimaryPhysicalRoadPoints(bk).pts
        const isJam = r?.trafficLevel === 'TRAFFIC_JAM' || (r?.congestionDelayMin ?? 0) >= 12
        const isSlow = !isJam && (r?.trafficLevel === 'SLOW' || (r?.congestionDelayMin ?? 0) >= 5)
        const color = v.fleet_state === 'overdue'
          ? '#D97706'
          : isJam
            ? '#DC2626'
            : isSlow
              ? '#D97706'
              : v.fleet_state === 'pickup'
                ? '#7C3AED'
                : '#3B82F6'
        return { id: v.vehicle_id, pointsAttr: pointsToSvgAttr(pts), color }
      })
  )

  const inactiveDirectionSvg = computed(() => {
    const inactive = inactiveEvaluatedDirection.value
    if (!inactive || inactive.points.length < 2) return null
    return { pointsAttr: pointsToSvgAttr(inactive.points) }
  })

  const inactiveDirectionChevrons = computed(() => {
    const inactive = inactiveEvaluatedDirection.value
    return inactive ? computeScreenChevronsAt(inactive.points, projectLatLng, inViewport, 95, 16) : []
  })

  const onMapDirectionTags = computed<OnMapDirectionTags | null>(() => {
    const dual = selectedDualComparison.value
    return dual ? computeOnMapDirectionTags(dual, projectLatLng) : null
  })

  const selectedRoadAheadPts = computed<Array<[number, number]>>(() => {
    const veh = selectedVehicle.value
    const pts = activeSelectedRoadPoints.value
    if (!veh?.active_booking || pts.length < 2) return []
    if (selectedDirectionMode.value === 'secondary') return pts
    const pose = getSnappedVehiclePose(veh)
    const split = Math.max(0, Math.min(pts.length - 1, pose.splitIndex))
    return split < pts.length - 1 ? [[pose.lat, pose.lng], ...pts.slice(split + 1)] : pts
  })

  const selectedRoadSvg = computed<SelectedRoadSvgData | null>(() => {
    const veh = selectedVehicle.value
    if (!veh) return null
    return computeSelectedRoadSvg(
      veh,
      activeSelectedRoadPoints.value,
      selectedRoadAheadPts.value,
      selectedDirectionMode.value,
      getSnappedVehiclePose(veh),
      pointsToSvgAttr,
      selectedResolvedRoute.value?.trafficLevel,
      selectedResolvedRoute.value?.congestionDelayMin
    )
  })

  const selectedRoadChevrons = computed(() =>
    computeScreenChevronsAt(selectedRoadAheadPts.value, projectLatLng, inViewport, 70, 28)
  )

  const selectedHazardSegmentsSvg = computed<SelectedHazardSegmentSvg[]>(() =>
    selectedRouteHazardAnalysis.value.segments.map(seg => ({
      kind: seg.kind,
      pointsAttr: pointsToSvgAttr(seg.points)
    }))
  )

  const selectedEndpointsPx = computed<SelectedEndpointsPx | null>(() => {
    const bk = selectedVehicle.value?.active_booking
    if (!bk) return null
    return {
      pickup: projectLatLng(bk.pickup_lat, bk.pickup_lng),
      dropoff: projectLatLng(bk.dropoff_lat, bk.dropoff_lng)
    }
  })

  function vehicleHazardBadgeCount(v: FleetVehicleMapItem): number {
    const bk = v.active_booking
    if (!bk) return 0
    const pts = getPrimaryPhysicalRoadPoints(bk).pts
    return pts.length >= 3 ? analyzeRouteHazards(pts, allHazards.value).matchedHazards.length : 0
  }

  function vehicleTrafficDelayMin(v: FleetVehicleMapItem): number {
    const bk = v.active_booking
    if (!bk) return 0
    const r = resolvedRoadRoutes[routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)]
    return r?.congestionDelayMin && r.congestionDelayMin > 0 ? r.congestionDelayMin : 0
  }

  function vehicleLiveStreetLabel(v: FleetVehicleMapItem): string {
    const bk = v.active_booking
    if (bk) {
      const r = resolvedRoadRoutes[routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)]
      if (r?.viaSummary && (v.fleet_state === 'on_trip' || v.fleet_state === 'pickup')) {
        return `${r.viaSummary} (${r.distanceKm} km)`
      }
    }
    return tri(v, 'location')
  }

  async function ensureVehicleRoadGeometry(v: FleetVehicleMapItem): Promise<void> {
    const bk = v.active_booking
    if (!bk) return
    const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
    if (resolvedRoadRoutes[key]) return
    routingBusyCount.value++
    try {
      resolvedRoadRoutes[key] = await fetchRealRoadRoute(
        bk.pickup_lat,
        bk.pickup_lng,
        bk.dropoff_lat,
        bk.dropoff_lng,
        bk.route_polyline,
        v.vehicle_id
      )
    } finally {
      routingBusyCount.value = Math.max(0, routingBusyCount.value - 1)
    }
  }

  async function hydrateAllActiveFleetRoadRoutes(list: FleetVehicleMapItem[]): Promise<void> {
    const sel = list.find(v => v.vehicle_id === selectedVehicleId.value) || list[0]
    if (sel?.active_booking) {
      await ensureVehicleRoadGeometry(sel)
    }
    const queue = list.filter(v => v.active_booking && v.vehicle_id !== sel?.vehicle_id)
    for (let i = 0; i < queue.length; i += 3) {
      await Promise.all(queue.slice(i, i + 3).map(v => ensureVehicleRoadGeometry(v)))
    }
  }

  function tickLiveRoadMotion(): void {
    if (!liveMotionEnabled.value || dragging.value) return
    for (const v of props.vehicles) {
      if (v.gps_source === 'DEVICE_GPS') continue
      const bk = v.active_booking
      if (!bk || v.speed_kmh <= 0) continue
      if (v.fleet_state !== 'on_trip' && v.fleet_state !== 'pickup') continue

      const phys = getPrimaryPhysicalRoadPoints(bk)
      const curRatio = computeMonotonicRoadProgress(v, bk, phys.distanceKm, traveledKmByTrip)
      if (curRatio >= 1.0) continue
      const tripKey = `${v.vehicle_id}:${bk.booking_id}`
      traveledKmByTrip[tripKey] = (traveledKmByTrip[tripKey] || 0) + v.speed_kmh / 3600
    }
  }

  const filterChips = computed<FleetFilterChip[]>(() => buildFleetFilterChips(props.summary, bi))

  function selectStateFilter(key: string): void {
    const nextKey = props.activeStateFilter === key && key !== '' ? '' : key
    fleetPage.value = 1
    onUpdateStateFilter(nextKey)
  }

  function setZoom(next: number): void {
    pulseCameraMoving()
    zoom.value = Math.max(6, Math.min(17, next))
  }

  function jumpRegion(lat: number, lng: number, z: number): void {
    pulseCameraMoving()
    centerLat.value = lat
    centerLng.value = lng
    zoom.value = z
  }

  function fitBoundsPoints(pts: Array<[number, number]>, maxAllowedZoom = 14): void {
    const view = computeBestFitBoundsView(pts, viewportW.value, viewportH.value, maxAllowedZoom)
    if (!view) return
    pulseCameraMoving()
    centerLat.value = view.centerLat
    centerLng.value = view.centerLng
    zoom.value = view.zoom
  }

  function fitAllVehicles(): void {
    if (!props.vehicles.length) return
    const pts: Array<[number, number]> = props.vehicles.map((v) => {
      const s = getSnappedVehiclePose(v)
      return [s.lat, s.lng]
    })
    fitBoundsPoints(pts, 13)
  }

  function fitSelectedVehicleRoute(): void {
    const v = selectedVehicle.value
    if (!v) return
    if (v.active_booking && selectedDualComparison.value) {
      const dual = selectedDualComparison.value
      const combined = [...dual.priorityDir.points, ...dual.secondaryDir.points]
      if (combined.length >= 2) {
        fitBoundsPoints(combined, 14)
        return
      }
    }
    const s = getSnappedVehiclePose(v)
    jumpRegion(s.lat, s.lng, 14)
  }

  function onCarMarkerClick(v: FleetVehicleMapItem): void {
    const alreadySelected = selectedVehicleId.value === v.vehicle_id
    if (alreadySelected && pinnedPlateVehicleId.value === v.vehicle_id) {
      pinnedPlateVehicleId.value = ''
      return
    }
    pinnedPlateVehicleId.value = v.vehicle_id
    focusVehicle(v, !alreadySelected && Boolean(v.active_booking), true)
  }

  function focusVehicle(v: FleetVehicleMapItem, zoomToRoute: boolean, syncPaginationPage: boolean): void {
    const changedVehicle = selectedVehicleId.value !== v.vehicle_id
    selectedVehicleId.value = v.vehicle_id
    pinnedPlateVehicleId.value = v.vehicle_id
    if (changedVehicle) {
      selectedDirectionMode.value = 'priority'
    }
    if (syncPaginationPage) {
      const idx = props.vehicles.findIndex(x => x.vehicle_id === v.vehicle_id)
      if (idx >= 0) {
        fleetPage.value = Math.floor(idx / fleetPageSize.value) + 1
      }
    }
    void ensureVehicleRoadGeometry(v).then(() => {
      if (zoomToRoute) {
        if (v.active_booking && showSelectedRoute.value) {
          fitSelectedVehicleRoute()
        } else {
          const s = getSnappedVehiclePose(v)
          jumpRegion(s.lat, s.lng, Math.max(zoom.value, 13))
        }
      }
    })
  }

  function selectHazardPin(hz: RoadHazardZone, panTo = false): void {
    if (!panTo && activeHazardPopup.value?.id === hz.id) {
      activeHazardPopup.value = null
      return
    }
    activeHazardPopup.value = hz
    showTrafficHazards.value = true
    if (panTo) jumpRegion(hz.lat, hz.lng, Math.max(zoom.value, 13))
  }

  function toggleAddHazardMode(): void {
    addingHazardPinMode.value = !addingHazardPinMode.value
    if (addingHazardPinMode.value) {
      showTrafficHazards.value = true
      activeHazardPopup.value = null
    }
  }

  function updateHazardDraft(patch: Partial<NewHazardDraftState>): void {
    Object.assign(newHazardDraft, patch)
  }

  function onMapCanvasClick(e: MouseEvent): void {
    if (dragMovedPx > 6) return
    if (!addingHazardPinMode.value) {
      activeHazardPopup.value = null
      pinnedPlateVehicleId.value = ''
      return
    }
    const el = mapBoxRef.value
    if (!el) return
    const rect = el.getBoundingClientRect()
    const pt = unprojectPxToLatLng(e.clientX - rect.left, e.clientY - rect.top)
    Object.assign(newHazardDraft, {
      lat: pt.lat,
      lng: pt.lng,
      kind: 'congestion',
      road: '',
      badge: '',
      delayMin: 15,
      detail: '',
      open: true
    })
    addingHazardPinMode.value = false
  }

  function saveNewCustomHazard(): void {
    const item = createCustomRoadHazardItem(newHazardDraft, bi)
    customHazards.value = [...customHazards.value, item]
    saveCustomRoadHazards(customHazards.value)
    newHazardDraft.open = false
    activeHazardPopup.value = item
  }

  function removeCustomHazard(id: string): void {
    customHazards.value = customHazards.value.filter(h => h.id !== id)
    saveCustomRoadHazards(customHazards.value)
    if (activeHazardPopup.value?.id === id) activeHazardPopup.value = null
  }

  function toggleFullscreen(): void {
    isFullscreen.value = !isFullscreen.value
    setTimeout(() => measureViewport(), 60)
  }

  function onPointerDown(e: PointerEvent): void {
    dragging.value = true
    cameraMoving.value = true
    dragMovedPx = 0
    lastPtrX = e.clientX
    lastPtrY = e.clientY
    ;(e.currentTarget as HTMLElement | null)?.setPointerCapture?.(e.pointerId)
  }

  function onPointerMove(e: PointerEvent): void {
    if (!dragging.value) return
    const dx = e.clientX - lastPtrX
    const dy = e.clientY - lastPtrY
    dragMovedPx += Math.abs(dx) + Math.abs(dy)
    lastPtrX = e.clientX
    lastPtrY = e.clientY
    const nextWx = lonToWorldX(centerLng.value, zoom.value) - dx
    const nextWy = latToWorldY(centerLat.value, zoom.value) - dy
    centerLat.value = Math.max(-84, Math.min(84, worldYToLat(nextWy, zoom.value)))
    centerLng.value = Math.max(-179.9, Math.min(179.9, worldXToLon(nextWx, zoom.value)))
  }

  function onPointerUp(): void {
    dragging.value = false
    pulseCameraMoving()
  }

  function onWheelZoom(e: WheelEvent): void {
    setZoom(zoom.value + (e.deltaY < 0 ? 1 : -1))
  }

  function measureViewport(): void {
    const el = mapBoxRef.value
    if (!el) return
    const rect = el.getBoundingClientRect()
    if (rect.width > 80) viewportW.value = Math.round(rect.width)
    if (rect.height > 80) viewportH.value = Math.round(rect.height)
  }

  function onKeyDown(e: KeyboardEvent): void {
    if (e.key === 'Escape') {
      if (addingHazardPinMode.value) addingHazardPinMode.value = false
      else if (newHazardDraft.open) newHazardDraft.open = false
      else if (activeHazardPopup.value) activeHazardPopup.value = null
      else if (isFullscreen.value) isFullscreen.value = false
    }
  }

  function googleMapsUrlForVehicle(v: FleetVehicleMapItem): string {
    const activeDir = v.vehicle_id === selectedVehicleId.value ? activeEvaluatedDirection.value : null
    return buildVehicleGoogleMapsUrl(v, activeDir, getSnappedVehiclePose(v))
  }

  watch(
    () => props.vehicles,
    (list) => {
      const nextSig = `${props.activeStateFilter}::${list.map(v => `${v.vehicle_id}:${v.fleet_state}`).join('|')}`
      const filterSetChanged = nextSig !== lastVehicleSetSig
      lastVehicleSetSig = nextSig

      const maxPages = Math.max(1, Math.ceil(list.length / fleetPageSize.value))
      if (fleetPage.value > maxPages) fleetPage.value = 1

      if (!list.length) {
        selectedVehicleId.value = ''
        pinnedPlateVehicleId.value = ''
        fleetPage.value = 1
        return
      }

      if (!list.some(v => v.vehicle_id === selectedVehicleId.value)) {
        const preferred = list.find(v => v.fleet_state === 'on_trip' || v.fleet_state === 'overdue' || v.fleet_state === 'pickup') || list[0]!
        selectedVehicleId.value = preferred.vehicle_id
        pinnedPlateVehicleId.value = ''
        const idx = list.findIndex(x => x.vehicle_id === preferred.vehicle_id)
        fleetPage.value = idx >= 0 ? Math.floor(idx / fleetPageSize.value) + 1 : 1
      }

      if (filterSetChanged) fitAllVehicles()
      void hydrateAllActiveFleetRoadRoutes(list)
    },
    { immediate: true }
  )

  function resetResolvedRoutesAndRehydrate(): void {
    for (const k of Object.keys(resolvedRoadRoutes)) {
      delete resolvedRoadRoutes[k]
    }
    clearClientRoadRouteCaches()
    void hydrateAllActiveFleetRoadRoutes(props.vehicles)
  }

  watch(
    () => mapEngineClientState.revision,
    (nextRev, prevRev) => {
      if (nextRev !== prevRev && prevRev > 0) {
        resetResolvedRoutesAndRehydrate()
      }
    }
  )

  onMounted(() => {
    isMounted = true
    customHazards.value = loadCustomRoadHazards()
    measureViewport()
    if (typeof ResizeObserver !== 'undefined' && mapBoxRef.value) {
      resizeObs?.disconnect()
      resizeObs = new ResizeObserver(() => measureViewport())
      resizeObs.observe(mapBoxRef.value)
    }
    if (typeof window !== 'undefined') {
      window.addEventListener('keydown', onKeyDown)
      motionTimer = setInterval(tickLiveRoadMotion, 1000)
    }
    unsubscribeWs = subscribeNoriWs((evt) => {
      if (evt.collection === 'mapEngineSettings' || evt.event === 'DatabaseReset') {
        void ensureMapEngineClientConfigLoaded(true).then(() => {
          resetResolvedRoutesAndRehydrate()
        })
      }
    })
    fitAllVehicles()
    void ensureMapEngineClientConfigLoaded().then(() => {
      void hydrateAllActiveFleetRoadRoutes(props.vehicles)
    })
  })

  onBeforeUnmount(() => {
    isMounted = false
    resizeObs?.disconnect()
    if (unsubscribeWs) {
      unsubscribeWs()
      unsubscribeWs = null
    }
    if (motionTimer) clearInterval(motionTimer)
    if (cameraSettleTimer) clearTimeout(cameraSettleTimer)
    if (typeof window !== 'undefined') {
      window.removeEventListener('keydown', onKeyDown)
    }
  })

  return {
    viewportW,
    viewportH,
    zoom,
    mapTileStyle,
    selectedVehicleId,
    hoveredVehicleId,
    hoveredHazardId,
    liveMotionEnabled,
    showSelectedRoute,
    showAllMovingRoutes,
    showTrafficHazards,
    isFullscreen,
    selectedDirectionMode,
    cameraMoving,
    fleetPage,
    fleetPageSize,
    allHazards,
    activeHazardPopup,
    addingHazardPinMode,
    newHazardDraft,
    totalFleetPages,
    pagedVehicles,
    pageStartIdx,
    pageEndIdx,
    visiblePageNumbers,
    visibleTiles,
    selectedVehicle,
    selectedResolvedRoute,
    selectedDualComparison,
    selectedSnappedPose,
    selectedEffectiveSpeed,
    selectedCompassText,
    selectedRouteHazardAnalysis,
    activeRouteDistanceKm,
    activeRouteTotalEtaMin,
    projectedMarkers,
    projectedHazards,
    backgroundRoadPolylines,
    inactiveDirectionSvg,
    inactiveDirectionChevrons,
    onMapDirectionTags,
    selectedRoadSvg,
    selectedRoadChevrons,
    selectedHazardSegmentsSvg,
    selectedEndpointsPx,
    filterChips,
    mapClientConfig: mapEngineClientState,
    setMapBoxRef,
    inViewport,
    isPlateTooltipVisible,
    setLiveMotionEnabled,
    setShowSelectedRoute,
    setShowAllMovingRoutes,
    setShowTrafficHazards,
    setFleetPage,
    setFleetPageSize,
    onTileError: handleSlippyTileError,
    vehicleHazardBadgeCount,
    vehicleTrafficDelayMin,
    vehicleLiveStreetLabel,
    selectStateFilter,
    setZoom,
    jumpRegion,
    fitAllVehicles,
    fitSelectedVehicleRoute,
    onCarMarkerClick,
    focusVehicle,
    selectHazardPin,
    toggleAddHazardMode,
    updateHazardDraft,
    onMapCanvasClick,
    saveNewCustomHazard,
    removeCustomHazard,
    toggleFullscreen,
    onPointerDown,
    onPointerMove,
    onPointerUp,
    onWheelZoom,
    googleMapsUrlForVehicle
  }
}
