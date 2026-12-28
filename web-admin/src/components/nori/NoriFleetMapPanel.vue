<template>
  <div
    :class="[
      'bg-white transition-all',
      isFullscreen
        ? 'fixed inset-2.5 z-50 rounded-2xl border border-[var(--nr-border)] shadow-2xl flex flex-col overflow-hidden'
        : 'p-3.5'
    ]"
    data-testid="panel_fleet_map"
  >
    <!-- Fullscreen Backdrop -->
    <Teleport to="body">
      <div
        v-if="isFullscreen"
        class="fixed inset-0 bg-slate-950/60 backdrop-blur-[2px] z-40"
        @click="isFullscreen = false"
      />
    </Teleport>

    <!-- 1. Top Filter Chips + Clean Show/Hide & Live Motion Toggles -->
    <FleetMapToolbar
      :is-fullscreen="isFullscreen"
      :filter-chips="filterChips"
      :map-client-config="mapClientConfig"
      :active-state-filter="activeStateFilter"
      :live-motion-enabled="liveMotionEnabled"
      :show-selected-route="showSelectedRoute"
      :show-all-moving-routes="showAllMovingRoutes"
      :show-traffic-hazards="showTrafficHazards"
      :total-hazards-count="allHazards.length"
      :adding-hazard-pin-mode="addingHazardPinMode"
      :overdue-count="overdueCount"
      :loading="loading"
      @select-state-filter="selectStateFilter"
      @update:live-motion-enabled="setLiveMotionEnabled"
      @update:show-selected-route="setShowSelectedRoute"
      @update:show-all-moving-routes="setShowAllMovingRoutes"
      @update:show-traffic-hazards="setShowTrafficHazards"
      @toggle-add-hazard-mode="toggleAddHazardMode"
      @open-overdue-modal="emit('openOverdueModal')"
      @refresh="emit('refresh')"
      @toggle-fullscreen="toggleFullscreen"
    />

    <!-- 2. Main Split Layout: LEFT = Paginated Vehicle Roster | RIGHT = Map (Top) + Selected Route Info (Bottom) -->
    <div
      :class="[
        'grid gap-3.5 pt-3',
        isFullscreen
          ? 'flex-1 min-h-0 px-4 pb-4 grid-cols-1 md:grid-cols-[370px_minmax(0,1fr)] xl:grid-cols-[395px_minmax(0,1fr)]'
          : 'grid-cols-1 md:grid-cols-[355px_minmax(0,1fr)] xl:grid-cols-[390px_minmax(0,1fr)]'
      ]"
      data-testid="split_fleet_command_layout"
    >
      <!-- LEFT COLUMN (order-1): Tall Scrollable & Paginated Vehicle Selection Panel -->
      <FleetMapVehicleRoster
        :is-fullscreen="isFullscreen"
        :total-vehicles="vehicles.length"
        :paged-vehicles="pagedVehicles"
        :selected-vehicle-id="selectedVehicleId"
        :active-state-filter="activeStateFilter"
        :show-traffic-hazards="showTrafficHazards"
        :fleet-page="fleetPage"
        :fleet-page-size="fleetPageSize"
        :total-fleet-pages="totalFleetPages"
        :page-start-idx="pageStartIdx"
        :page-end-idx="pageEndIdx"
        :visible-page-numbers="visiblePageNumbers"
        :vehicle-hazard-badge-count="vehicleHazardBadgeCount"
        :vehicle-traffic-delay-min="vehicleTrafficDelayMin"
        :vehicle-live-street-label="vehicleLiveStreetLabel"
        @reset-filter="selectStateFilter('')"
        @hover-vehicle="hoveredVehicleId = $event"
        @select-vehicle="focusVehicle($event, true, false)"
        @change-page="setFleetPage"
        @change-page-size="setFleetPageSize"
      />

      <!-- RIGHT COLUMN (order-2): Interactive Map (TOP) + Selected Vehicle Route Details (BELOW MAP) -->
      <div
        :class="[
          'flex flex-col gap-3 min-w-0 order-2',
          isFullscreen ? 'h-full min-h-0' : 'min-h-[710px]'
        ]"
        data-testid="panel_right_map_and_route"
      >
        <FleetMapCanvas
          :set-map-box-ref="setMapBoxRef"
          :is-fullscreen="isFullscreen"
          :map-client-config="mapClientConfig"
          :adding-hazard-pin-mode="addingHazardPinMode"
          :viewport-w="viewportW"
          :viewport-h="viewportH"
          :zoom="zoom"
          :map-tile-style="mapTileStyle"
          :visible-tiles="visibleTiles"
          :show-selected-route="showSelectedRoute"
          :show-all-moving-routes="showAllMovingRoutes"
          :show-traffic-hazards="showTrafficHazards"
          :live-motion-enabled="liveMotionEnabled"
          :camera-moving="cameraMoving"
          :selected-vehicle-id="selectedVehicleId"
          :hovered-hazard-id="hoveredHazardId"
          :selected-direction-mode="selectedDirectionMode"
          :active-hazard-popup="activeHazardPopup"
          :new-hazard-draft="newHazardDraft"
          :projected-hazards="projectedHazards"
          :projected-markers="projectedMarkers"
          :background-road-polylines="backgroundRoadPolylines"
          :inactive-direction-svg="inactiveDirectionSvg"
          :inactive-direction-chevrons="inactiveDirectionChevrons"
          :selected-road-svg="selectedRoadSvg"
          :selected-road-chevrons="selectedRoadChevrons"
          :selected-hazard-segments-svg="selectedHazardSegmentsSvg"
          :selected-endpoints-px="selectedEndpointsPx"
          :on-map-direction-tags="onMapDirectionTags"
          :in-viewport="inViewport"
          :is-plate-tooltip-visible="isPlateTooltipVisible"
          :on-tile-error="onTileError"
          @pointerdown="onPointerDown"
          @pointermove="onPointerMove"
          @pointerup="onPointerUp"
          @canvas-click="onMapCanvasClick"
          @wheel-zoom="onWheelZoom"
          @update:selected-direction-mode="selectedDirectionMode = $event"
          @update:map-tile-style="mapTileStyle = $event"
          @hover-vehicle="hoveredVehicleId = $event"
          @hover-hazard="hoveredHazardId = $event"
          @select-hazard-pin="selectHazardPin($event)"
          @car-marker-click="onCarMarkerClick"
          @fit-all-vehicles="fitAllVehicles"
          @fit-selected-vehicle-route="fitSelectedVehicleRoute"
          @jump-region="(lat, lng, z) => jumpRegion(lat, lng, z)"
          @set-zoom="setZoom"
          @toggle-fullscreen="toggleFullscreen"
          @close-hazard-popup="activeHazardPopup = null"
          @remove-custom-hazard="removeCustomHazard"
          @update-draft="updateHazardDraft"
          @save-new-custom-hazard="saveNewCustomHazard"
        />

        <FleetMapVehicleInspector
          :selected-vehicle="selectedVehicle"
          :selected-snapped-pose="selectedSnappedPose"
          :selected-effective-speed="selectedEffectiveSpeed"
          :selected-compass-text="selectedCompassText"
          :selected-resolved-route="selectedResolvedRoute"
          :selected-dual-comparison="selectedDualComparison"
          :selected-direction-mode="selectedDirectionMode"
          :active-route-distance-km="activeRouteDistanceKm"
          :active-route-total-eta-min="activeRouteTotalEtaMin"
          :selected-route-hazard-analysis="selectedRouteHazardAnalysis"
          :google-maps-url-for-vehicle="googleMapsUrlForVehicle"
          @update:selected-direction-mode="selectedDirectionMode = $event"
          @fit-selected-vehicle-route="fitSelectedVehicleRoute"
          @locate-hazard="selectHazardPin($event, true)"
          @edit-booking="emit('editBooking', $event)"
          @dispatch-vehicle="emit('dispatchVehicle', $event)"
          @resolve-booking="emit('resolveBooking', $event)"
        />
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import FleetMapCanvas from '~/components/nori/fleet-map/FleetMapCanvas.vue'
import FleetMapToolbar from '~/components/nori/fleet-map/FleetMapToolbar.vue'
import FleetMapVehicleInspector from '~/components/nori/fleet-map/FleetMapVehicleInspector.vue'
import FleetMapVehicleRoster from '~/components/nori/fleet-map/FleetMapVehicleRoster.vue'
import { useFleetMapController } from '~/composables/useFleetMapController'
import type {
  FleetMapSummary,
  FleetResolveAction,
  FleetVehicleMapItem
} from '~/types/fleetMap'

export type {
  FleetActiveTripDto,
  FleetMapSummary,
  FleetVehicleMapItem
} from '~/types/fleetMap'

const props = withDefaults(
  defineProps<{
    vehicles: FleetVehicleMapItem[]
    summary: FleetMapSummary
    overdueCount: number
    loading?: boolean
    activeStateFilter: string
  }>(),
  {
    loading: false
  }
)

const emit = defineEmits<{
  updateStateFilter: [filterKey: string]
  refresh: []
  openOverdueModal: []
  editBooking: [bookingId: string]
  dispatchVehicle: [payload: { vehicleId: string, driverId: string }]
  resolveBooking: [payload: { id: string, action: FleetResolveAction, km?: number }]
}>()

const {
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
  mapClientConfig,
  setMapBoxRef,
  inViewport,
  isPlateTooltipVisible,
  setLiveMotionEnabled,
  setShowSelectedRoute,
  setShowAllMovingRoutes,
  setShowTrafficHazards,
  setFleetPage,
  setFleetPageSize,
  onTileError,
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
} = useFleetMapController(props, key => emit('updateStateFilter', key))
</script>
