<template>
  <div
    :ref="bindMapBoxRef"
    :class="[
      'relative w-full rounded-xl border border-slate-200 bg-[#E6EEF6] overflow-hidden select-none shadow-inner',
      addingHazardPinMode ? 'cursor-crosshair ring-2 ring-amber-500' : 'cursor-grab active:cursor-grabbing',
      isFullscreen ? 'flex-1 min-h-[370px]' : 'h-[500px]'
    ]"
    data-testid="canvas_fleet_osm_map"
    @pointerdown="emit('pointerdown', $event)"
    @pointermove="emit('pointermove', $event)"
    @pointerup="emit('pointerup')"
    @pointercancel="emit('pointerup')"
    @click="emit('canvasClick', $event)"
    @wheel.prevent="emit('wheelZoom', $event)"
  >
    <!-- Slippy Map 256px Tiles (Supports OSM Street, Bright Transport & Satellite Layers) -->
    <div class="absolute inset-0 pointer-events-none overflow-hidden">
      <img
        v-for="t in visibleTiles"
        :key="t.key"
        :src="t.url"
        alt=""
        draggable="false"
        class="absolute w-[256.5px] h-[256.5px] max-w-none select-none"
        :style="{
          left: `${t.left}px`,
          top: `${t.top}px`
        }"
        @error="onTileError($event, t.z, t.wx, t.y)"
      >
    </div>

    <!-- SVG Real Street Polylines + Directional Chevrons + Translucent Hazard Rings -->
    <svg
      class="absolute inset-0 w-full h-full pointer-events-none overflow-hidden"
      :viewBox="`0 0 ${viewportW} ${viewportH}`"
    >
      <!-- Clean Translucent Traffic / Flood Hazard Rings -->
      <template v-if="showTrafficHazards">
        <circle
          v-for="hz in projectedHazards"
          :key="`hz_ring_${hz.hazard.id}`"
          :cx="hz.x"
          :cy="hz.y"
          :r="activeHazardPopup?.id === hz.hazard.id || hoveredHazardId === hz.hazard.id ? 20 : 14"
          :fill="hazardFillRgba(hz.hazard.kind)"
          :stroke="hazardStrokeHex(hz.hazard.kind)"
          stroke-width="1.8"
        />
      </template>

      <!-- Optional Background Moving Fleet Road Polylines -->
      <template v-if="showSelectedRoute && showAllMovingRoutes">
        <g
          v-for="bg in backgroundRoadPolylines"
          :key="`bg_road_${bg.id}`"
        >
          <polyline
            :points="bg.pointsAttr"
            fill="none"
            stroke="#FFFFFF"
            stroke-width="4.5"
            stroke-linecap="round"
            stroke-linejoin="round"
            opacity="0.72"
          />
          <polyline
            :points="bg.pointsAttr"
            fill="none"
            :stroke="bg.color"
            stroke-width="2.6"
            stroke-dasharray="6 5"
            stroke-linecap="round"
            stroke-linejoin="round"
            opacity="0.62"
          />
        </g>
      </template>

      <!-- Secondary / Inactive Road Direction -->
      <template v-if="showSelectedRoute && inactiveDirectionSvg">
        <polyline
          :points="inactiveDirectionSvg.pointsAttr"
          fill="none"
          stroke="#FFFFFF"
          stroke-width="8"
          stroke-linecap="round"
          stroke-linejoin="round"
          opacity="0.9"
        />
        <polyline
          :points="inactiveDirectionSvg.pointsAttr"
          fill="none"
          stroke="#64748B"
          stroke-width="4.4"
          stroke-dasharray="8 6"
          stroke-linecap="round"
          stroke-linejoin="round"
          opacity="0.85"
        />
        <g
          v-for="(ch, cIdx) in inactiveDirectionChevrons"
          :key="`alt_chev_${cIdx}`"
          :transform="`translate(${ch.x.toFixed(1)}, ${ch.y.toFixed(1)}) rotate(${ch.angleDeg.toFixed(1)})`"
        >
          <path
            d="M -2.5 -2.2 L 2.2 0 L -2.5 2.2"
            fill="none"
            stroke="#FFFFFF"
            stroke-width="1.5"
            stroke-linecap="round"
            stroke-linejoin="round"
          />
        </g>
      </template>

      <!-- Selected Vehicle Real Street Route (Traveled + Ahead + Directional Arrows!) -->
      <template v-if="showSelectedRoute && selectedRoadSvg">
        <polyline
          :points="selectedRoadSvg.fullPointsAttr"
          fill="none"
          stroke="#FFFFFF"
          stroke-width="9"
          stroke-linecap="round"
          stroke-linejoin="round"
          opacity="0.96"
        />
        <polyline
          v-if="selectedRoadSvg.traveledPointsAttr"
          :points="selectedRoadSvg.traveledPointsAttr"
          fill="none"
          stroke="#94A3B8"
          stroke-width="4.8"
          stroke-linecap="round"
          stroke-linejoin="round"
        />
        <polyline
          :points="selectedRoadSvg.aheadPointsAttr"
          fill="none"
          :stroke="selectedRoadSvg.color"
          stroke-width="5.6"
          :stroke-dasharray="selectedRoadSvg.dashed ? '9 6' : undefined"
          stroke-linecap="round"
          stroke-linejoin="round"
        />
        <g
          v-for="(ch, cIdx) in selectedRoadChevrons"
          :key="`chev_${cIdx}`"
          :transform="`translate(${ch.x.toFixed(1)}, ${ch.y.toFixed(1)}) rotate(${ch.angleDeg.toFixed(1)})`"
        >
          <path
            d="M -3 -2.6 L 2.6 0 L -3 2.6"
            fill="none"
            stroke="#FFFFFF"
            stroke-width="1.8"
            stroke-linecap="round"
            stroke-linejoin="round"
          />
        </g>
      </template>

      <!-- Colored Congestion (Red) & Flood (Sky-Blue) Road Segments -->
      <template v-if="showSelectedRoute && showTrafficHazards && selectedHazardSegmentsSvg.length">
        <g
          v-for="(seg, sIdx) in selectedHazardSegmentsSvg"
          :key="`hz_seg_${sIdx}`"
        >
          <polyline
            :points="seg.pointsAttr"
            fill="none"
            stroke="#FFFFFF"
            stroke-width="9.5"
            stroke-linecap="round"
            stroke-linejoin="round"
            opacity="0.95"
          />
          <polyline
            :points="seg.pointsAttr"
            fill="none"
            :stroke="hazardStrokeHex(seg.kind)"
            stroke-width="5.6"
            :stroke-dasharray="seg.kind === 'flood' ? '7 5' : undefined"
            stroke-linecap="round"
            stroke-linejoin="round"
          />
        </g>
      </template>
    </svg>

    <!-- Compact Pickup (A) & Dropoff (B) Endpoint Dots -->
    <template v-if="showSelectedRoute && selectedEndpointsPx">
      <div
        v-if="inViewport(selectedEndpointsPx.pickup.x, selectedEndpointsPx.pickup.y)"
        class="absolute pointer-events-none -translate-x-1/2 -translate-y-1/2 z-10"
        :style="{ left: `${selectedEndpointsPx.pickup.x}px`, top: `${selectedEndpointsPx.pickup.y}px` }"
      >
        <div class="w-5 h-5 rounded-full bg-emerald-600 text-white text-[10px] font-extrabold border-2 border-white shadow-md flex items-center justify-center">
          A
        </div>
      </div>
      <div
        v-if="inViewport(selectedEndpointsPx.dropoff.x, selectedEndpointsPx.dropoff.y)"
        class="absolute pointer-events-none -translate-x-1/2 -translate-y-1/2 z-10"
        :style="{ left: `${selectedEndpointsPx.dropoff.x}px`, top: `${selectedEndpointsPx.dropoff.y}px` }"
      >
        <div class="w-5 h-5 rounded-full bg-red-600 text-white text-[10px] font-extrabold border-2 border-white shadow-md flex items-center justify-center">
          B
        </div>
      </div>
    </template>

    <!-- Interactive On-Map Dual-Direction Badges -->
    <div
      v-if="showSelectedRoute && onMapDirectionTags"
      class="absolute inset-0 overflow-hidden pointer-events-none"
    >
      <button
        v-if="inViewport(onMapDirectionTags.priority.x, onMapDirectionTags.priority.y, 90)"
        type="button"
        class="absolute -translate-x-1/2 -translate-y-1/2 pointer-events-auto cursor-pointer transition-transform hover:scale-105"
        :class="selectedDirectionMode === 'priority' ? 'z-28' : 'z-22'"
        :style="{ left: `${onMapDirectionTags.priority.x}px`, top: `${onMapDirectionTags.priority.y}px` }"
        data-testid="tag_route_priority"
        @pointerdown.stop
        @click.stop="emit('update:selectedDirectionMode', 'priority')"
      >
        <div
          class="px-2.5 py-1 rounded-full text-[11px] font-extrabold shadow-lg whitespace-nowrap flex items-center gap-1 border-2 transition"
          :class="selectedDirectionMode === 'priority'
            ? 'bg-[#1D4ED8] text-white border-amber-300 ring-2 ring-blue-900/25'
            : 'bg-white/96 text-blue-900 border-blue-500 hover:bg-blue-50'"
        >
          <span>⭐ {{ bi('Hướng ưu tiên', '優先ルート', 'Priority') }}</span>
          <span class="opacity-75">·</span>
          <span>{{ onMapDirectionTags.priority.km }}km (~{{ onMapDirectionTags.priority.eta }}p)</span>
        </div>
      </button>

      <button
        v-if="inViewport(onMapDirectionTags.secondary.x, onMapDirectionTags.secondary.y, 90)"
        type="button"
        class="absolute -translate-x-1/2 -translate-y-1/2 pointer-events-auto cursor-pointer transition-transform hover:scale-105"
        :class="selectedDirectionMode === 'secondary' ? 'z-28' : 'z-21'"
        :style="{ left: `${onMapDirectionTags.secondary.x}px`, top: `${onMapDirectionTags.secondary.y}px` }"
        data-testid="tag_route_secondary"
        @pointerdown.stop
        @click.stop="emit('update:selectedDirectionMode', 'secondary')"
      >
        <div
          class="px-2.5 py-1 rounded-full text-[10.5px] font-extrabold shadow-md whitespace-nowrap flex items-center gap-1 border-2 transition"
          :class="selectedDirectionMode === 'secondary'
            ? 'bg-[#0F766E] text-white border-white ring-2 ring-teal-900/25'
            : 'bg-white/95 text-slate-700 border-slate-400 hover:bg-slate-50'"
        >
          <span>🔀 {{ bi('Hướng 2', 'ルート2', 'Option 2') }}</span>
          <span class="opacity-75">·</span>
          <span>{{ onMapDirectionTags.secondary.km }}km (~{{ onMapDirectionTags.secondary.eta }}p)</span>
        </div>
      </button>
    </div>

    <!-- Minimalist Translucent Hazard Hit-Targets -->
    <div
      v-if="showTrafficHazards"
      class="absolute inset-0 overflow-hidden pointer-events-none"
    >
      <button
        v-for="hz in projectedHazards"
        :key="hz.hazard.id"
        type="button"
        class="absolute -translate-x-1/2 -translate-y-1/2 w-7 h-7 rounded-full pointer-events-auto cursor-pointer flex items-center justify-center focus:outline-none"
        :class="activeHazardPopup?.id === hz.hazard.id || hoveredHazardId === hz.hazard.id ? 'z-35' : 'z-15'"
        :style="{ left: `${hz.x}px`, top: `${hz.y}px` }"
        :data-testid="`pin_hazard_${hz.hazard.id}`"
        @mouseenter="emit('hoverHazard', hz.hazard.id)"
        @mouseleave="emit('hoverHazard', '')"
        @pointerdown.stop
        @click.stop="emit('selectHazardPin', hz.hazard)"
      >
        <span
          class="w-4 h-4 rounded-full border border-white shadow-xs flex items-center justify-center text-white"
          :class="hazardBadgePillClass(hz.hazard.kind)"
        >
          <Waves
            v-if="hz.hazard.kind === 'flood'"
            class="w-2.5 h-2.5"
          />
          <Construction
            v-else-if="hz.hazard.kind === 'roadwork'"
            class="w-2.5 h-2.5"
          />
          <AlertTriangle
            v-else
            class="w-2.5 h-2.5"
          />
        </span>

        <div
          v-if="hoveredHazardId === hz.hazard.id && activeHazardPopup?.id !== hz.hazard.id"
          class="absolute left-1/2 -translate-x-1/2 bottom-full mb-1.5 px-2 py-0.5 rounded-md bg-slate-900/95 text-white text-[10.5px] font-bold whitespace-nowrap shadow-lg pointer-events-none"
        >
          {{ tri(hz.hazard, 'badge') }} · {{ tri(hz.hazard, 'road') }}
        </div>
      </button>
    </div>

    <!-- Ride-Hailing Top-Down Rotated Car Icons + Smooth Street Cruising + Floating Plate Pill -->
    <div class="absolute inset-0 overflow-hidden pointer-events-none">
      <button
        v-for="m in projectedMarkers"
        :key="m.veh.vehicle_id"
        type="button"
        class="absolute -translate-x-1/2 -translate-y-1/2 pointer-events-auto cursor-pointer group focus:outline-none"
        :class="[
          isPlateTooltipVisible(m.veh.vehicle_id) || selectedVehicleId === m.veh.vehicle_id ? 'z-35' : 'z-20 hover:z-35',
          !cameraMoving && liveMotionEnabled && m.isMoving ? 'transition-[left,top] duration-1000 ease-linear' : ''
        ]"
        :style="{ left: `${m.x}px`, top: `${m.y}px` }"
        :data-testid="`marker_veh_${m.veh.vehicle_id}`"
        @mouseenter="emit('hoverVehicle', m.veh.vehicle_id)"
        @mouseleave="emit('hoverVehicle', '')"
        @pointerdown.stop
        @click.stop="emit('carMarkerClick', m.veh)"
      >
        <span
          v-if="selectedVehicleId === m.veh.vehicle_id || isPlateTooltipVisible(m.veh.vehicle_id)"
          class="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 w-13 h-13 rounded-full pointer-events-none"
          :class="m.veh.fleet_state === 'overdue'
            ? 'bg-amber-500/18 border border-amber-500/45'
            : 'bg-blue-500/16 border border-blue-500/38'"
        />

        <div
          class="relative flex items-center justify-center transition-transform duration-350 ease-linear group-hover:scale-110"
          :class="selectedVehicleId === m.veh.vehicle_id ? 'scale-112' : ''"
          :style="{ transform: `rotate(${m.rotationDeg.toFixed(1)}deg)` }"
        >
          <NoriTopDownCarSvg
            :state="m.veh.fleet_state"
            :moving="m.isMoving"
            :width="25"
            :height="43"
          />
        </div>

        <div
          v-if="isPlateTooltipVisible(m.veh.vehicle_id)"
          class="absolute left-1/2 -translate-x-1/2 bottom-full mb-1.5 px-2.5 py-1 rounded-full text-white text-[11px] font-extrabold shadow-xl whitespace-nowrap flex items-center gap-1.5 border border-white/35"
          :class="floatingPillClass(m.veh.fleet_state)"
          :data-testid="`tooltip_plate_${m.veh.vehicle_id}`"
        >
          <span>{{ m.veh.plate_no }}</span>
          <span class="opacity-75">•</span>
          <span>
            {{ m.veh.speed_kmh > 0 ? `${Math.round(m.veh.speed_kmh)}km/h` : stateShortLabel(m.veh.fleet_state) }}
          </span>
        </div>
      </button>
    </div>

    <!-- Top-Left Quick Region Jump Pills -->
    <div
      class="absolute top-2.5 left-2.5 z-30 flex flex-wrap items-center gap-1.5 max-w-[54%]"
      @pointerdown.stop
    >
      <button
        type="button"
        class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-xs cursor-pointer"
        @click.stop="emit('fitAllVehicles')"
      >
        🎯 {{ bi('Toàn bộ', '全体', 'Fit All') }}
      </button>
      <button
        type="button"
        class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-xs cursor-pointer"
        @click.stop="emit('jumpRegion', 21.052, 105.815, 12)"
      >
        Hà Nội
      </button>
      <button
        type="button"
        class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-xs cursor-pointer"
        @click.stop="emit('jumpRegion', 20.858, 106.705, 12)"
      >
        Hải Phòng
      </button>
      <button
        type="button"
        class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-xs cursor-pointer"
        @click.stop="emit('jumpRegion', 21.155, 106.015, 11)"
      >
        Bắc Ninh
      </button>
    </div>

    <!-- Top-Right Map Style Pill Switcher + Zoom Toolbar -->
    <div
      class="absolute top-2.5 right-2.5 z-30 flex items-start gap-2"
      @pointerdown.stop
    >
      <div
        class="hidden sm:inline-flex items-center p-0.5 rounded-xl bg-white/95 border border-slate-200 shadow-md text-[11px] font-bold"
        data-testid="bar_map_tile_style"
      >
        <button
          type="button"
          class="px-2.5 py-1 rounded-lg transition cursor-pointer"
          :class="mapTileStyle === 'osm' ? 'bg-[#1D4ED8] text-white shadow-xs' : 'text-slate-700 hover:bg-slate-100'"
          @click.stop="emit('update:mapTileStyle', 'osm')"
        >
          {{ mapClientConfig.use_vietmap_tiles
            ? bi('Bản đồ Vietmap', 'Vietmap地図', 'Vietmap Street')
            : bi('Đường phố OSM', '標準マップ', 'OSM Street') }}
        </button>
        <button
          type="button"
          class="px-2.5 py-1 rounded-lg transition cursor-pointer"
          :class="mapTileStyle === 'bright' ? 'bg-[#1D4ED8] text-white shadow-xs' : 'text-slate-700 hover:bg-slate-100'"
          @click.stop="emit('update:mapTileStyle', 'bright')"
        >
          {{ bi('Giao thông sáng', '交通マップ', 'Bright Roads') }}
        </button>
        <button
          type="button"
          class="px-2.5 py-1 rounded-lg transition cursor-pointer"
          :class="mapTileStyle === 'satellite' ? 'bg-[#1D4ED8] text-white shadow-xs' : 'text-slate-700 hover:bg-slate-100'"
          @click.stop="emit('update:mapTileStyle', 'satellite')"
        >
          {{ bi('Vệ tinh thực tế', '航空写真', 'Satellite') }}
        </button>
      </div>

      <div class="flex flex-col bg-white/95 rounded-lg border border-slate-200 shadow-md overflow-hidden">
        <button
          type="button"
          class="w-8 h-8 flex items-center justify-center font-extrabold text-slate-800 hover:bg-slate-100 cursor-pointer"
          :title="bi('Phóng to', '拡大', 'Zoom in')"
          @click.stop="emit('setZoom', zoom + 1)"
        >
          ＋
        </button>
        <div class="h-px bg-slate-200" />
        <button
          type="button"
          class="w-8 h-8 flex items-center justify-center font-extrabold text-slate-800 hover:bg-slate-100 cursor-pointer"
          :title="bi('Thu nhỏ', '縮小', 'Zoom out')"
          @click.stop="emit('setZoom', zoom - 1)"
        >
          －
        </button>
        <div class="h-px bg-slate-200" />
        <button
          type="button"
          class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
          :title="bi('Căn lộ trình xe chọn', '選択ルート表示', 'Fit route')"
          @click.stop="emit('fitSelectedVehicleRoute')"
        >
          🛣️
        </button>
        <div class="h-px bg-slate-200" />
        <button
          type="button"
          class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
          :title="bi('Căn toàn đội xe', '全体表示', 'Fit fleet')"
          @click.stop="emit('fitAllVehicles')"
        >
          🎯
        </button>
        <div class="h-px bg-slate-200" />
        <button
          type="button"
          class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
          :title="isFullscreen ? bi('Thoát toàn màn hình', '全画面を閉じる', 'Exit fullscreen') : bi('Toàn màn hình', '全画面表示', 'Fullscreen')"
          @click.stop="emit('toggleFullscreen')"
        >
          <Minimize2
            v-if="isFullscreen"
            class="w-3.5 h-3.5"
          />
          <Maximize2
            v-else
            class="w-3.5 h-3.5"
          />
        </button>
      </div>
    </div>

    <!-- Clicked Hazard Popover & New Hazard Form Overlays -->
    <FleetMapHazardOverlays
      :active-hazard-popup="activeHazardPopup"
      :new-hazard-draft="newHazardDraft"
      @close-hazard-popup="emit('closeHazardPopup')"
      @remove-custom-hazard="emit('removeCustomHazard', $event)"
      @update-draft="emit('updateDraft', $event)"
      @save-new-custom-hazard="emit('saveNewCustomHazard')"
    />

    <!-- Minimalist Bottom Map Legend -->
    <div class="absolute left-2.5 right-2.5 bottom-2 z-20 flex flex-wrap items-center justify-between gap-2 pointer-events-none">
      <div class="flex flex-wrap items-center gap-2.5 px-2.5 py-1 rounded-lg bg-slate-900/85 text-white text-[10px] font-semibold shadow-sm">
        <span class="inline-flex items-center gap-1"><i class="w-2 h-2 rounded-full bg-blue-400 inline-block" /> {{ bi('Đang chở khách', '乗車中', 'Onboard') }}</span>
        <span class="inline-flex items-center gap-1"><i class="w-2 h-2 rounded-full bg-violet-400 inline-block" /> {{ bi('Đang đón', '迎車中', 'Pickup') }}</span>
        <span class="inline-flex items-center gap-1"><i class="w-2 h-2 rounded-full bg-emerald-400 inline-block" /> {{ bi('Chờ/Xong ca', '待機/完', 'Ready') }}</span>
        <span class="inline-flex items-center gap-1"><i class="w-2 h-2 rounded-full bg-slate-300 inline-block" /> {{ bi('Xe rảnh', '空き', 'Idle') }}</span>
        <span class="inline-flex items-center gap-1"><i class="w-2 h-2 rounded-full bg-amber-400 inline-block" /> {{ bi('Quá hạn', '超過', 'Overdue') }}</span>
        <span class="inline-flex items-center gap-1"><i class="w-2 h-2 rounded-full bg-red-400 inline-block" /> {{ bi('Bảo dưỡng', '整備', 'Maint') }}</span>
        <span class="text-red-300 font-bold">◯ {{ bi('Tắc', '渋滞', 'Jam') }}</span>
        <span class="text-sky-300 font-bold">◯ {{ bi('Ngập', '冠水', 'Flood') }}</span>
      </div>
      <div
        class="px-2 py-0.5 rounded bg-white/85 text-[9.5px] font-semibold text-slate-600"
        data-testid="lbl_fleet_map_attribution"
      >
        {{ mapClientConfig.attribution || '© OpenStreetMap · OSRM Street Routing' }}
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { ComponentPublicInstance } from 'vue'
import {
  AlertTriangle,
  Construction,
  Maximize2,
  Minimize2,
  Waves
} from 'lucide-vue-next'
import FleetMapHazardOverlays from '~/components/nori/fleet-map/FleetMapHazardOverlays.vue'
import NoriTopDownCarSvg from '~/components/nori/NoriTopDownCarSvg.vue'
import {
  floatingPillClass,
  formatFleetStateShortLabel,
  hazardBadgePillClass,
  hazardFillRgba,
  hazardStrokeHex
} from '~/composables/fleetMapHelpers'
import type { MapEngineClientConfig } from '~/composables/useMapEngineClient'
import { useNori } from '~/composables/useNori'
import type { RoadHazardZone } from '~/lib/roadRoutingAndHazards'
import type {
  BackgroundRoadPolyline,
  FleetVehicleMapItem,
  FleetVisibleTile,
  MapTileStyle,
  NewHazardDraftState,
  OnMapDirectionTags,
  ProjectedHazardPin,
  ProjectedVehicleMarker,
  RouteDirectionMode,
  ScreenChevron,
  SelectedEndpointsPx,
  SelectedHazardSegmentSvg,
  SelectedRoadSvgData
} from '~/types/fleetMap'

const props = defineProps<{
  setMapBoxRef: (el: HTMLElement | null) => void
  isFullscreen: boolean
  mapClientConfig: MapEngineClientConfig
  addingHazardPinMode: boolean
  viewportW: number
  viewportH: number
  zoom: number
  mapTileStyle: MapTileStyle
  visibleTiles: FleetVisibleTile[]
  showSelectedRoute: boolean
  showAllMovingRoutes: boolean
  showTrafficHazards: boolean
  liveMotionEnabled: boolean
  cameraMoving: boolean
  selectedVehicleId: string
  hoveredHazardId: string
  selectedDirectionMode: RouteDirectionMode
  activeHazardPopup: RoadHazardZone | null
  newHazardDraft: NewHazardDraftState
  projectedHazards: ProjectedHazardPin[]
  projectedMarkers: ProjectedVehicleMarker[]
  backgroundRoadPolylines: BackgroundRoadPolyline[]
  inactiveDirectionSvg: { pointsAttr: string } | null
  inactiveDirectionChevrons: ScreenChevron[]
  selectedRoadSvg: SelectedRoadSvgData | null
  selectedRoadChevrons: ScreenChevron[]
  selectedHazardSegmentsSvg: SelectedHazardSegmentSvg[]
  selectedEndpointsPx: SelectedEndpointsPx | null
  onMapDirectionTags: OnMapDirectionTags | null
  inViewport: (x: number, y: number, pad?: number) => boolean
  isPlateTooltipVisible: (vehicleId: string) => boolean
  onTileError: (ev: Event, z: number, wx: number, y: number) => void
}>()

const emit = defineEmits<{
  pointerdown: [ev: PointerEvent]
  pointermove: [ev: PointerEvent]
  pointerup: []
  canvasClick: [ev: MouseEvent]
  wheelZoom: [ev: WheelEvent]
  'update:selectedDirectionMode': [mode: RouteDirectionMode]
  'update:mapTileStyle': [style: MapTileStyle]
  hoverVehicle: [vehicleId: string]
  hoverHazard: [hazardId: string]
  selectHazardPin: [hazard: RoadHazardZone]
  carMarkerClick: [vehicle: FleetVehicleMapItem]
  fitAllVehicles: []
  fitSelectedVehicleRoute: []
  jumpRegion: [lat: number, lng: number, zoom: number]
  setZoom: [nextZoom: number]
  toggleFullscreen: []
  closeHazardPopup: []
  removeCustomHazard: [id: string]
  updateDraft: [patch: Partial<NewHazardDraftState>]
  saveNewCustomHazard: []
}>()

const { bi, tri } = useNori()

function bindMapBoxRef(el: Element | ComponentPublicInstance | null): void {
  props.setMapBoxRef(el && 'getBoundingClientRect' in el ? (el as HTMLElement) : null)
}

function stateShortLabel(st: string): string {
  return formatFleetStateShortLabel(st, bi)
}
</script>
