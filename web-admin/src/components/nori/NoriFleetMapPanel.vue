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
    <div :class="['flex flex-wrap items-center gap-1.5 pb-3 border-b border-[var(--nr-border)]', isFullscreen ? 'px-4 pt-3 bg-slate-50 shrink-0' : '']">
      <button
        v-for="chip in filterChips"
        :key="chip.key || 'all'"
        type="button"
        class="inline-flex items-center gap-1.5 px-2.5 py-1.5 rounded-full text-[11.5px] font-bold border transition cursor-pointer"
        :class="activeStateFilter === chip.key ? chip.activeCls : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'"
        :data-testid="`chip_fleet_${chip.key || 'all'}`"
        @click="selectStateFilter(chip.key)"
      >
        <span class="w-2 h-2 rounded-full shrink-0" :class="chip.dotCls" />
        <span>{{ chip.label }}</span>
        <span class="px-1.5 py-0.2 rounded-full text-[10.5px] bg-black/8">{{ chip.count }}</span>
      </button>

      <div class="ml-auto flex flex-wrap items-center gap-1.5">
        <!-- Live Vehicle Movement Toggle (Ride-Hailing Smooth Motion) -->
        <label
          class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
          :class="liveMotionEnabled ? 'bg-emerald-50 text-emerald-800 border-emerald-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
        >
          <input
            v-model="liveMotionEnabled"
            type="checkbox"
            class="accent-emerald-600"
            data-testid="chk_toggle_live_motion"
          >
          <span>{{ bi('Xe di chuyển', 'リアルタイム移動', 'Live motion') }}</span>
        </label>

        <!-- Toggle 1: Show/Hide Selected Vehicle Route -->
        <label
          class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
          :class="showSelectedRoute ? 'bg-blue-50 text-blue-800 border-blue-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
        >
          <input
            v-model="showSelectedRoute"
            type="checkbox"
            class="accent-[#2563EB]"
            data-testid="chk_toggle_selected_route"
            @change="onToggleSelectedRoute"
          >
          <span>{{ bi('Đường đi', 'ルート線', 'Route line') }}</span>
        </label>

        <!-- Toggle 2: Show/Hide All Moving Fleet Routes -->
        <label
          class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
          :class="showAllMovingRoutes ? 'bg-indigo-50 text-indigo-800 border-indigo-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
        >
          <input
            v-model="showAllMovingRoutes"
            type="checkbox"
            class="accent-indigo-600"
            data-testid="chk_toggle_all_routes"
            @change="onToggleAllMovingRoutes"
          >
          <span>{{ bi('Mọi tuyến chạy', '全運行ルート', 'All moving') }}</span>
        </label>

        <!-- Toggle 3: Show/Hide Minimalist Traffic & Flood Circles -->
        <label
          class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
          :class="showTrafficHazards ? 'bg-red-50 text-red-800 border-red-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
        >
          <input
            v-model="showTrafficHazards"
            type="checkbox"
            class="accent-red-600"
            data-testid="chk_toggle_hazards"
            @change="!showTrafficHazards && (activeHazardPopup = null)"
          >
          <span>{{ bi(`Tắc / Ngập (${allHazards.length})`, `渋滞・冠水 (${allHazards.length})`, `Alerts (${allHazards.length})`) }}</span>
        </label>

        <button
          type="button"
          class="btn btn-sm !min-w-[132px]"
          :class="addingHazardPinMode ? 'btn-warn' : ''"
          data-testid="btn_add_hazard_mode"
          @click="toggleAddHazardMode"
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
          @click="toggleFullscreen"
        >
          <Minimize2 v-if="isFullscreen" class="w-3.5 h-3.5 shrink-0" />
          <Maximize2 v-else class="w-3.5 h-3.5 shrink-0" />
          <span>{{ isFullscreen ? bi('Thu nhỏ', '閉じる', 'Exit') : bi('Toàn màn hình', '全画面', 'Fullscreen') }}</span>
        </button>
      </div>
    </div>

    <!-- 2. Main Split Layout: LEFT = Tall Scrollable & Paginated Vehicle Roster | RIGHT = Map (Top) + Selected Route Info (Bottom) -->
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
      <div
        :class="[
          'flex flex-col border border-slate-200 rounded-xl bg-white overflow-hidden shadow-xs order-1',
          isFullscreen ? 'h-full min-h-0' : 'h-[710px]'
        ]"
        data-testid="panel_left_vehicle_selector"
      >
        <!-- Roster Header + Page Size Selector -->
        <div class="px-3.5 py-2.5 bg-slate-900 text-white flex items-center justify-between gap-2 shrink-0">
          <div class="min-w-0">
            <div class="text-[12px] font-extrabold tracking-wide flex items-center gap-1.5">
              <span>🚘 {{ bi('DANH SÁCH CHỌN XE', '車両リスト', 'FLEET VEHICLES') }}</span>
              <span class="px-1.5 py-0.2 rounded-full bg-white/15 text-[11px]">{{ vehicles.length }}</span>
            </div>
            <div class="text-[10.5px] text-slate-300 truncate">
              {{ activeStateFilter
                ? bi('Đang lọc theo trạng thái · Bấm lại chip để bỏ lọc', 'ステータス絞り込み中', 'Filtered by status · Click chip to reset')
                : bi('Cuộn dọc hoặc chuyển trang để chọn xe theo dõi', 'スクロール・ページ切替で車両を選択', 'Scroll or paginate to select a vehicle') }}
            </div>
          </div>
          <select
            v-model.number="fleetPageSize"
            class="nr-dark-select bg-slate-800 text-white border border-slate-700 hover:border-slate-500 rounded-lg pl-2.5 py-1 text-[11px] font-bold cursor-pointer focus:outline-none shrink-0 transition-colors"
            data-testid="sel_fleet_page_size"
            @change="fleetPage = 1"
          >
            <option :value="8">8 {{ bi('xe/trang', '台/頁', '/page') }}</option>
            <option :value="10">10 {{ bi('xe/trang', '台/頁', '/page') }}</option>
            <option :value="15">15 {{ bi('xe/trang', '台/頁', '/page') }}</option>
            <option :value="25">25 {{ bi('xe/trang', '台/頁', '/page') }}</option>
          </select>
        </div>

        <!-- Spacious Vertical-Scrolling Vehicle List -->
        <div class="flex-1 min-h-0 overflow-y-auto divide-y divide-slate-100 bg-white">
          <div v-if="!pagedVehicles.length" class="p-8 text-center space-y-2">
            <div class="text-[13px] font-bold text-slate-500">
              {{ bi('Không có xe nào khớp điều kiện lọc hiện tại.', '条件に一致する車両がありません。', 'No vehicles match the active filters.') }}
            </div>
            <button
              v-if="activeStateFilter"
              type="button"
              class="btn btn-sm"
              @click="selectStateFilter('')"
            >
              {{ bi('Xem lại toàn bộ đội xe', '全車両を表示', 'Reset status filter') }}
            </button>
          </div>

          <button
            v-for="v in pagedVehicles"
            :key="v.vehicle_id"
            type="button"
            class="w-full text-left px-3.5 py-2.5 hover:bg-slate-50/90 transition flex items-center justify-between gap-2.5 cursor-pointer"
            :class="selectedVehicleId === v.vehicle_id ? 'bg-blue-50/90 border-l-4 border-l-[#2563EB]' : 'border-l-4 border-l-transparent'"
            :data-testid="`roster_veh_${v.vehicle_id}`"
            @mouseenter="hoveredVehicleId = v.vehicle_id"
            @mouseleave="hoveredVehicleId = ''"
            @click="focusVehicle(v, true, false)"
          >
            <!-- Mini Top-Down Car Thumbnail in Roster -->
            <div class="w-7 h-9 flex items-center justify-center shrink-0">
              <NoriTopDownCarSvg
                :state="v.fleet_state"
                :moving="v.speed_kmh > 0"
                :width="20"
                :height="34"
              />
            </div>

            <div class="min-w-0 flex-1 space-y-0.5">
              <div class="flex items-center gap-1.5 flex-wrap">
                <span class="font-extrabold text-[13px] text-slate-900">{{ v.plate_no }}</span>
                <span class="text-[11px] text-slate-500 font-semibold">· {{ v.branch }}</span>
                <span v-if="v.speed_kmh > 0" class="px-1.5 py-0.2 rounded bg-blue-100/80 text-blue-800 text-[10px] font-extrabold">
                  {{ Math.round(v.speed_kmh) }} km/h
                </span>
                <span
                  v-if="showTrafficHazards && vehicleHazardBadgeCount(v) > 0"
                  class="w-4 h-4 rounded-full bg-red-100 text-red-700 inline-flex items-center justify-center text-[10px] font-extrabold"
                  :title="bi('Lộ trình có điểm ùn tắc / ngập', 'ルート上に渋滞・冠水注意あり', 'Route has traffic/flood alert')"
                >
                  !
                </span>
              </div>
              <div class="text-[11.5px] text-slate-600 truncate">
                {{ v.model_name }} ({{ v.seats }}c) · 👤 {{ v.driver_name || bi('Xe dự phòng', '予備車', 'Spare') }}
              </div>
              <div class="text-[11px] text-slate-500 truncate">
                📍 {{ vehicleLiveStreetLabel(v) }}
              </div>
            </div>
            <span class="badge shrink-0 text-[10.5px]" :class="stateBadgeTone(v.fleet_state)">
              {{ stateShortLabel(v.fleet_state) }}
            </span>
          </button>
        </div>

        <!-- Dedicated Pagination Footer at Bottom of Left Column -->
        <div
          class="px-3 py-2 bg-slate-50 border-t border-slate-200 flex items-center justify-between gap-2 shrink-0"
          data-testid="fleet_vehicle_pagination"
        >
          <span class="text-[11px] font-bold text-slate-600 whitespace-nowrap">
            {{ bi(
              `${pageStartIdx}–${pageEndIdx} / ${vehicles.length} xe`,
              `${pageStartIdx}–${pageEndIdx} / 全${vehicles.length}台`,
              `${pageStartIdx}–${pageEndIdx} of ${vehicles.length}`
            ) }}
          </span>
          <div class="flex items-center gap-1">
            <button
              type="button"
              class="w-7 h-7 rounded-md border border-slate-300 bg-white text-slate-700 font-bold text-[12px] disabled:opacity-40 cursor-pointer hover:bg-slate-50"
              :disabled="fleetPage <= 1"
              data-testid="btn_fleet_prev_page"
              @click="setFleetPage(fleetPage - 1)"
            >
              ‹
            </button>
            <button
              v-for="p in visiblePageNumbers"
              :key="`fp_${p}`"
              type="button"
              class="min-w-[26px] h-7 px-1.5 rounded-md border text-[11.5px] font-extrabold cursor-pointer transition"
              :class="p === fleetPage ? 'bg-[#2563EB] text-white border-[#2563EB]' : 'bg-white text-slate-700 border-slate-300 hover:bg-slate-50'"
              :data-testid="`btn_fleet_page_${p}`"
              @click="setFleetPage(p)"
            >
              {{ p }}
            </button>
            <button
              type="button"
              class="w-7 h-7 rounded-md border border-slate-300 bg-white text-slate-700 font-bold text-[12px] disabled:opacity-40 cursor-pointer hover:bg-slate-50"
              :disabled="fleetPage >= totalFleetPages"
              data-testid="btn_fleet_next_page"
              @click="setFleetPage(fleetPage + 1)"
            >
              ›
            </button>
          </div>
        </div>
      </div>

      <!-- RIGHT COLUMN (order-2): Interactive Map (TOP) + Selected Vehicle Route Details (BELOW MAP) -->
      <div
        :class="[
          'flex flex-col gap-3 min-w-0 order-2',
          isFullscreen ? 'h-full min-h-0' : 'min-h-[710px]'
        ]"
        data-testid="panel_right_map_and_route"
      >
        <!-- RIGHT TOP: Interactive OpenStreetMap with Rotated Top-Down Cars, Directional Arrows & Map Layer Switcher -->
        <div
          ref="mapBoxRef"
          :class="[
            'relative w-full rounded-xl border border-slate-200 bg-[#E6EEF6] overflow-hidden select-none shadow-inner',
            addingHazardPinMode ? 'cursor-crosshair ring-2 ring-amber-500' : 'cursor-grab active:cursor-grabbing',
            isFullscreen ? 'flex-1 min-h-[370px]' : 'h-[500px]'
          ]"
          data-testid="canvas_fleet_osm_map"
          @pointerdown="onPointerDown"
          @pointermove="onPointerMove"
          @pointerup="onPointerUp"
          @pointercancel="onPointerUp"
          @click="onMapCanvasClick"
          @wheel.prevent="onWheelZoom"
        >
          <!-- Slippy Map 256px Tiles (Supports OSM Street, Bright Transport & Satellite Layers) -->
          <div class="absolute inset-0 pointer-events-none overflow-hidden">
            <img
              v-for="t in visibleTiles"
              :key="t.key"
              :src="t.url"
              alt=""
              draggable="false"
              class="absolute max-w-none select-none"
              :style="{
                left: `${t.left}px`,
                top: `${t.top}px`,
                width: '256.5px',
                height: '256.5px'
              }"
              @error="onTileError($event, t.z, t.wx, t.y)"
            >
          </div>

          <!-- SVG Real Street Polylines + Directional Chevrons + Translucent Hazard Rings -->
          <svg
            class="absolute inset-0 w-full h-full pointer-events-none overflow-hidden"
            :viewBox="`0 0 ${viewportW} ${viewportH}`"
          >
            <!-- Clean Translucent Traffic / Flood Hazard Rings (Ride-Hailing Map Style) -->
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
              <g v-for="bg in backgroundRoadPolylines" :key="`bg_road_${bg.id}`">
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

            <!-- Secondary / Inactive Road Direction (Always Drawn Simultaneously for 2-Direction Comparison!) -->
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
              <!-- Subtle Directional Chevrons Along Secondary Direction -->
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
              <!-- White Directional Chevrons Along the Active Road Route -->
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

            <!-- Colored Congestion (Red) & Flood (Sky-Blue) Road Segments along Selected Street Route -->
            <template v-if="showSelectedRoute && showTrafficHazards && selectedHazardSegmentsSvg.length">
              <g v-for="(seg, sIdx) in selectedHazardSegmentsSvg" :key="`hz_seg_${sIdx}`">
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

          <!-- Interactive On-Map Dual-Direction Badges: ⭐ Priority Direction vs 🔀 Direction 2 -->
          <div
            v-if="showSelectedRoute && onMapDirectionTags"
            class="absolute inset-0 overflow-hidden pointer-events-none"
          >
            <!-- Badge 1: ⭐ Priority Recommended Direction -->
            <button
              v-if="inViewport(onMapDirectionTags.priority.x, onMapDirectionTags.priority.y, 90)"
              type="button"
              class="absolute -translate-x-1/2 -translate-y-1/2 pointer-events-auto cursor-pointer transition-transform hover:scale-105"
              :class="selectedDirectionMode === 'priority' ? 'z-28' : 'z-22'"
              :style="{ left: `${onMapDirectionTags.priority.x}px`, top: `${onMapDirectionTags.priority.y}px` }"
              data-testid="tag_route_priority"
              @pointerdown.stop
              @click.stop="selectedDirectionMode = 'priority'"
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

            <!-- Badge 2: 🔀 Alternative Direction 2 -->
            <button
              v-if="inViewport(onMapDirectionTags.secondary.x, onMapDirectionTags.secondary.y, 90)"
              type="button"
              class="absolute -translate-x-1/2 -translate-y-1/2 pointer-events-auto cursor-pointer transition-transform hover:scale-105"
              :class="selectedDirectionMode === 'secondary' ? 'z-28' : 'z-21'"
              :style="{ left: `${onMapDirectionTags.secondary.x}px`, top: `${onMapDirectionTags.secondary.y}px` }"
              data-testid="tag_route_secondary"
              @pointerdown.stop
              @click.stop="selectedDirectionMode = 'secondary'"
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

          <!-- Minimalist Translucent Hazard Hit-Targets (Hover or Click for Advisory) -->
          <div v-if="showTrafficHazards" class="absolute inset-0 overflow-hidden pointer-events-none">
            <button
              v-for="hz in projectedHazards"
              :key="hz.hazard.id"
              type="button"
              class="absolute -translate-x-1/2 -translate-y-1/2 w-7 h-7 rounded-full pointer-events-auto cursor-pointer flex items-center justify-center focus:outline-none"
              :class="activeHazardPopup?.id === hz.hazard.id || hoveredHazardId === hz.hazard.id ? 'z-35' : 'z-15'"
              :style="{ left: `${hz.x}px`, top: `${hz.y}px` }"
              :data-testid="`pin_hazard_${hz.hazard.id}`"
              @mouseenter="hoveredHazardId = hz.hazard.id"
              @mouseleave="hoveredHazardId = ''"
              @pointerdown.stop
              @click.stop="selectHazardPin(hz.hazard)"
            >
              <span
                class="w-4 h-4 rounded-full border border-white shadow-xs flex items-center justify-center text-white"
                :class="hazardBadgePillClass(hz.hazard.kind)"
              >
                <Waves v-if="hz.hazard.kind === 'flood'" class="w-2.5 h-2.5" />
                <Construction v-else-if="hz.hazard.kind === 'roadwork'" class="w-2.5 h-2.5" />
                <AlertTriangle v-else class="w-2.5 h-2.5" />
              </span>

              <!-- Compact 1-Line Hover Micro-Tooltip -->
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
              @mouseenter="hoveredVehicleId = m.veh.vehicle_id"
              @mouseleave="hoveredVehicleId = ''"
              @pointerdown.stop
              @click.stop="onCarMarkerClick(m.veh)"
            >
              <!-- Soft Translucent Radar Halo Around Selected or Hovered Car -->
              <span
                v-if="selectedVehicleId === m.veh.vehicle_id || isPlateTooltipVisible(m.veh.vehicle_id)"
                class="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 w-13 h-13 rounded-full pointer-events-none"
                :class="m.veh.fleet_state === 'overdue'
                  ? 'bg-amber-500/18 border border-amber-500/45'
                  : 'bg-blue-500/16 border border-blue-500/38'"
              />

              <!-- Rotated Top-Down Vector Car Chassis Aligned to Exact Road Heading -->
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

              <!-- Ride-Hailing Floating Pill (`30K-888.99 • 42km/h`) — Shown ONLY on Hover or Active Click -->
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
              @click.stop="fitAllVehicles"
            >
              🎯 {{ bi('Toàn bộ', '全体', 'Fit All') }}
            </button>
            <button
              type="button"
              class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-xs cursor-pointer"
              @click.stop="jumpRegion(21.052, 105.815, 12)"
            >
              Hà Nội
            </button>
            <button
              type="button"
              class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-xs cursor-pointer"
              @click.stop="jumpRegion(20.858, 106.705, 12)"
            >
              Hải Phòng
            </button>
            <button
              type="button"
              class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-xs cursor-pointer"
              @click.stop="jumpRegion(21.155, 106.015, 11)"
            >
              Bắc Ninh
            </button>
          </div>

          <!-- Top-Right Map Style Pill Switcher (OSM Street | Bright Transport | Real Satellite) + Zoom Toolbar -->
          <div
            class="absolute top-2.5 right-2.5 z-30 flex items-start gap-2"
            @pointerdown.stop
          >
            <!-- 3-Mode Map Layer Switcher -->
            <div
              class="hidden sm:inline-flex items-center p-0.5 rounded-xl bg-white/95 border border-slate-200 shadow-md text-[11px] font-bold"
              data-testid="bar_map_tile_style"
            >
              <button
                type="button"
                class="px-2.5 py-1 rounded-lg transition cursor-pointer"
                :class="mapTileStyle === 'osm' ? 'bg-[#1D4ED8] text-white shadow-xs' : 'text-slate-700 hover:bg-slate-100'"
                @click.stop="mapTileStyle = 'osm'"
              >
                {{ bi('Đường phố OSM', '標準マップ', 'OSM Street') }}
              </button>
              <button
                type="button"
                class="px-2.5 py-1 rounded-lg transition cursor-pointer"
                :class="mapTileStyle === 'bright' ? 'bg-[#1D4ED8] text-white shadow-xs' : 'text-slate-700 hover:bg-slate-100'"
                @click.stop="mapTileStyle = 'bright'"
              >
                {{ bi('Giao thông sáng', '交通マップ', 'Bright Roads') }}
              </button>
              <button
                type="button"
                class="px-2.5 py-1 rounded-lg transition cursor-pointer"
                :class="mapTileStyle === 'satellite' ? 'bg-[#1D4ED8] text-white shadow-xs' : 'text-slate-700 hover:bg-slate-100'"
                @click.stop="mapTileStyle = 'satellite'"
              >
                {{ bi('Vệ tinh thực tế', '航空写真', 'Satellite') }}
              </button>
            </div>

            <!-- Vertical Zoom & Fullscreen Controls -->
            <div class="flex flex-col bg-white/95 rounded-lg border border-slate-200 shadow-md overflow-hidden">
              <button
                type="button"
                class="w-8 h-8 flex items-center justify-center font-extrabold text-slate-800 hover:bg-slate-100 cursor-pointer"
                :title="bi('Phóng to', '拡大', 'Zoom in')"
                @click.stop="setZoom(zoom + 1)"
              >
                ＋
              </button>
              <div class="h-px bg-slate-200" />
              <button
                type="button"
                class="w-8 h-8 flex items-center justify-center font-extrabold text-slate-800 hover:bg-slate-100 cursor-pointer"
                :title="bi('Thu nhỏ', '縮小', 'Zoom out')"
                @click.stop="setZoom(zoom - 1)"
              >
                －
              </button>
              <div class="h-px bg-slate-200" />
              <button
                type="button"
                class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
                :title="bi('Căn lộ trình xe chọn', '選択ルート表示', 'Fit route')"
                @click.stop="fitSelectedVehicleRoute"
              >
                🛣️
              </button>
              <div class="h-px bg-slate-200" />
              <button
                type="button"
                class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
                :title="bi('Căn toàn đội xe', '全体表示', 'Fit fleet')"
                @click.stop="fitAllVehicles"
              >
                🎯
              </button>
              <div class="h-px bg-slate-200" />
              <button
                type="button"
                class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
                :title="isFullscreen ? bi('Thoát toàn màn hình', '全画面を閉じる', 'Exit fullscreen') : bi('Toàn màn hình', '全画面表示', 'Fullscreen')"
                @click.stop="toggleFullscreen"
              >
                <Minimize2 v-if="isFullscreen" class="w-3.5 h-3.5" />
                <Maximize2 v-else class="w-3.5 h-3.5" />
              </button>
            </div>
          </div>

          <!-- Compact Clicked Hazard Popover Card -->
          <div
            v-if="activeHazardPopup && !newHazardDraft.open"
            class="absolute left-2.5 bottom-11 z-35 w-[285px] max-w-[calc(100%-20px)] rounded-xl bg-white/98 border border-slate-200 shadow-xl p-2.5 text-[11.5px]"
            data-testid="popup_hazard_detail"
            @pointerdown.stop
            @click.stop
          >
            <div class="flex items-center justify-between gap-2">
              <span
                class="px-2 py-0.5 rounded text-[10.5px] font-extrabold text-white"
                :class="hazardBadgePillClass(activeHazardPopup.kind)"
              >
                {{ tri(activeHazardPopup, 'badge') }}
              </span>
              <button
                type="button"
                class="text-slate-400 hover:text-slate-700 cursor-pointer"
                @click="activeHazardPopup = null"
              >
                <X class="w-3.5 h-3.5" />
              </button>
            </div>
            <div class="font-extrabold text-slate-900 mt-1">
              {{ tri(activeHazardPopup, 'road') }}
            </div>
            <div class="text-[11px] text-slate-600 leading-snug mt-0.5">
              {{ tri(activeHazardPopup, 'detail') }}
            </div>
            <div class="mt-1.5 flex items-center justify-between text-[10.5px] text-slate-500">
              <span>⏱️ +{{ activeHazardPopup.delayMin }} {{ bi('phút', '分', 'min') }}</span>
              <button
                v-if="activeHazardPopup.isCustom"
                type="button"
                class="text-red-600 font-bold hover:underline cursor-pointer"
                @click="removeCustomHazard(activeHazardPopup.id)"
              >
                {{ bi('Xóa', '削除', 'Delete') }}
              </button>
            </div>
          </div>

          <!-- Compact Form to Pin New Jam / Flood Advisory -->
          <div
            v-if="newHazardDraft.open"
            class="absolute left-2.5 bottom-11 z-35 w-[320px] max-w-[calc(100%-20px)] rounded-xl bg-white border-2 border-amber-400 shadow-2xl p-3 text-[11.5px]"
            data-testid="dlg_pin_new_hazard"
            @pointerdown.stop
            @click.stop
          >
            <div class="flex items-center justify-between font-extrabold text-slate-900 mb-2">
              <span>📍 {{ bi('Ghim điểm tắc / ngập mới', '渋滞・冠水ポイント登録', 'Pin Road Alert') }}</span>
              <button type="button" class="text-slate-400 hover:text-slate-700 cursor-pointer" @click="newHazardDraft.open = false">
                <X class="w-3.5 h-3.5" />
              </button>
            </div>
            <div class="space-y-1.5">
              <div class="grid grid-cols-3 gap-1">
                <button
                  type="button"
                  class="py-1 px-1.5 rounded border text-[10.5px] font-bold cursor-pointer"
                  :class="newHazardDraft.kind === 'congestion' ? 'bg-red-600 text-white border-red-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
                  @click="newHazardDraft.kind = 'congestion'"
                >
                  🚦 {{ bi('Ùn tắc', '渋滞', 'Jam') }}
                </button>
                <button
                  type="button"
                  class="py-1 px-1.5 rounded border text-[10.5px] font-bold cursor-pointer"
                  :class="newHazardDraft.kind === 'flood' ? 'bg-sky-600 text-white border-sky-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
                  @click="newHazardDraft.kind = 'flood'"
                >
                  🌊 {{ bi('Ngập', '冠水', 'Flood') }}
                </button>
                <button
                  type="button"
                  class="py-1 px-1.5 rounded border text-[10.5px] font-bold cursor-pointer"
                  :class="newHazardDraft.kind === 'roadwork' ? 'bg-amber-500 text-white border-amber-500' : 'bg-slate-50 text-slate-700 border-slate-200'"
                  @click="newHazardDraft.kind = 'roadwork'"
                >
                  🚧 {{ bi('Thi công', '工事', 'Work') }}
                </button>
              </div>
              <input
                v-model="newHazardDraft.road"
                type="text"
                class="input !h-7.5 !text-[11.5px]"
                :placeholder="bi('Tên đường / nút giao...', '道路名...', 'Road name...')"
              >
              <div class="grid grid-cols-2 gap-1.5">
                <input
                  v-model="newHazardDraft.badge"
                  type="text"
                  class="input !h-7.5 !text-[11.5px]"
                  :placeholder="newHazardDraft.kind === 'flood' ? 'Ngập 25cm' : 'Tắc +15p'"
                >
                <input
                  v-model.number="newHazardDraft.delayMin"
                  type="number"
                  min="1"
                  max="180"
                  class="input !h-7.5 !text-[11.5px]"
                  :placeholder="bi('Phút chậm', '遅延分', 'Delay min')"
                >
              </div>
              <input
                v-model="newHazardDraft.detail"
                type="text"
                class="input !h-7.5 !text-[11.5px]"
                :placeholder="bi('Ghi chú ngắn cho tài xế...', '運転手へのメモ...', 'Short driver note...')"
              >
              <div class="flex justify-end gap-1.5 pt-1">
                <button type="button" class="btn btn-sm !h-7" @click="newHazardDraft.open = false">
                  {{ bi('Hủy', '閉じる', 'Cancel') }}
                </button>
                <button type="button" class="btn btn-sm btn-primary !h-7" @click="saveNewCustomHazard">
                  {{ bi('Lưu ghim', '保存', 'Save') }}
                </button>
              </div>
            </div>
          </div>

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
            <div class="px-2 py-0.5 rounded bg-white/85 text-[9.5px] font-semibold text-slate-600">
              © OpenStreetMap · OSRM Street Routing
            </div>
          </div>
        </div>

        <!-- RIGHT BOTTOM (Directly Below the Map!): Selected Vehicle & Active Street Route Telemetry Panel -->
        <div
          class="border border-slate-200 rounded-xl bg-slate-50/75 p-3.5 shadow-xs shrink-0"
          data-testid="card_selected_vehicle_inspector"
        >
          <div v-if="!selectedVehicle" class="py-4 text-center text-[12.5px] text-slate-500 font-medium">
            {{ bi(
              'Chưa có xe nào được chọn (hoặc không có xe khớp bộ lọc). Hãy chọn một xe ở danh sách bên trái hoặc chấm vào biểu tượng ô tô trên bản đồ.',
              '車両が選択されていません。左のリストまたはマップ上の車両アイコンをクリックしてください。',
              'No vehicle selected. Click a vehicle in the left list or a car icon on the map.'
            ) }}
          </div>

          <div v-else class="grid grid-cols-1 lg:grid-cols-12 gap-3.5 items-start">
            <!-- COL 1 (4/12): Vehicle, Compass Heading, Driver, Km Quota & Quick Actions -->
            <div class="lg:col-span-4 bg-white rounded-lg border border-slate-200/90 p-3 space-y-2">
              <div class="flex items-start justify-between gap-2">
                <div class="flex items-center gap-2.5">
                  <div
                    class="w-8 h-10 flex items-center justify-center shrink-0 transition-transform duration-350"
                    :style="{ transform: `rotate(${selectedSnappedPose.bearingDeg.toFixed(0)}deg)` }"
                  >
                    <NoriTopDownCarSvg
                      :state="selectedVehicle.fleet_state"
                      :moving="selectedVehicle.speed_kmh > 0"
                      :width="22"
                      :height="38"
                    />
                  </div>
                  <div>
                    <div class="flex items-center gap-1.5 flex-wrap">
                      <span class="text-[14.5px] font-extrabold text-slate-900">{{ selectedVehicle.plate_no }}</span>
                      <span class="badge text-[10.5px]" :class="stateBadgeTone(selectedVehicle.fleet_state)">
                        {{ stateLabel(selectedVehicle.fleet_state) }}
                      </span>
                    </div>
                    <div class="text-[11.5px] text-slate-600">
                      {{ selectedVehicle.model_name }} · {{ selectedVehicle.seats }}{{ bi(' chỗ', '席', ' seats') }} (≥{{ selectedVehicle.min_license }}) · <b>{{ selectedVehicle.branch }}</b>
                    </div>
                  </div>
                </div>
                <div class="text-right shrink-0">
                  <div class="px-2 py-0.5 rounded bg-slate-100 text-slate-800 text-[11px] font-extrabold whitespace-nowrap">
                    {{ selectedEffectiveSpeed > 0 ? `${Math.round(selectedEffectiveSpeed)} km/h` : bi('Đang đỗ', '停車中', 'Parked') }}
                  </div>
                  <div class="text-[10px] text-blue-700 font-bold mt-0.5 whitespace-nowrap">
                    {{ selectedCompassText }}
                  </div>
                </div>
              </div>

              <div class="text-[11.5px] text-slate-600 space-y-0.5 pt-0.5">
                <div class="flex items-center justify-between">
                  <span>👤 <b>{{ selectedVehicle.driver_name || bi('Chưa gán tài xế cố định', '担当運転手なし', 'Unpaired Driver') }}</b></span>
                  <span v-if="selectedVehicle.driver_phone" class="text-slate-500">📞 {{ selectedVehicle.driver_phone }}</span>
                </div>
                <div class="flex items-center justify-between text-[11px] text-slate-500">
                  <span>🧭 GPS: {{ selectedSnappedPose.lat.toFixed(4) }}, {{ selectedSnappedPose.lng.toFixed(4) }}</span>
                  <span>ODO: {{ selectedVehicle.current_odo_km.toLocaleString('en-US') }} km</span>
                </div>
                <div class="text-[10.5px] text-slate-500 flex items-center justify-between pt-0.5">
                  <span>
                    📡 {{ selectedVehicle.gps_source === 'DEVICE_GPS'
                      ? bi('GPS trực tiếp từ App Tài xế / Thiết bị', '運転手アプリ実機GPS', 'Live Device / Driver App GPS')
                      : bi('GPS đồng bộ theo lộ trình & tốc độ thực', '運行スケジュール・実速度同期GPS', 'Schedule & Real-Speed Synced GPS') }}
                  </span>
                  <span v-if="selectedVehicle.active_booking" class="font-bold text-blue-700">
                    {{ Math.round(selectedSnappedPose.progressRatio * 100) }}%
                  </span>
                </div>
              </div>

              <!-- Today GPS Km Progress Bar -->
              <div>
                <div class="flex justify-between text-[11px] font-bold mb-1">
                  <span class="text-slate-600">{{ bi('Km GPS trong ngày / Định mức', '本日GPS走行距離 / 上限', 'Today GPS / Limit') }}</span>
                  <span :class="selectedVehicle.today_gps_km > selectedVehicle.daily_limit_km ? 'text-red-600' : 'text-emerald-700'">
                    {{ selectedVehicle.today_gps_km.toFixed(1) }} / {{ selectedVehicle.daily_limit_km }} km
                  </span>
                </div>
                <div class="w-full h-1.5 rounded-full bg-slate-200 overflow-hidden">
                  <div
                    class="h-full rounded-full transition-all"
                    :class="selectedVehicle.today_gps_km > selectedVehicle.daily_limit_km ? 'bg-red-500' : 'bg-emerald-500'"
                    :style="{ width: `${Math.min(100, (selectedVehicle.today_gps_km / Math.max(1, selectedVehicle.daily_limit_km)) * 100)}%` }"
                  />
                </div>
              </div>

              <!-- Quick Action Buttons -->
              <div class="pt-1 flex flex-wrap gap-1.5">
                <template v-if="selectedVehicle.active_booking?.is_overdue">
                  <button
                    type="button"
                    class="btn btn-sm btn-primary !h-7 !text-[11px] !min-w-[112px]"
                    @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'COMPLETE', km: selectedVehicle.active_booking.gps_service_km })"
                  >
                    <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi('Chốt hoàn thành', '完了確定', 'Force Complete') }}</span>
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm btn-danger !h-7 !text-[11px] !min-w-[105px]"
                    @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'NO_SHOW_CANCEL' })"
                  >
                    <XCircle class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi('Hủy (Chưa đón)', '未乗車取消', 'Cancel No-Show') }}</span>
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm !h-7 !text-[11px] !min-w-[94px]"
                    @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'EXTEND_DATE' })"
                  >
                    <CalendarClock class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi('Gia hạn', '延長', 'Extend') }}</span>
                  </button>
                </template>
                <template v-else-if="selectedVehicle.active_booking">
                  <button
                    type="button"
                    class="btn btn-sm !h-7 !text-[11px] !min-w-[98px]"
                    @click="emit('editBooking', selectedVehicle.active_booking.booking_id)"
                  >
                    <span>✏️ {{ bi('Sửa lịch chạy', '配車編集', 'Edit Trip') }}</span>
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm !h-7 !text-[11px] !min-w-[98px]"
                    @click="fitSelectedVehicleRoute"
                  >
                    <span>🛣️ {{ bi('Căn lộ trình', 'ルート表示', 'Fit Route') }}</span>
                  </button>
                  <a
                    :href="googleMapsUrlForVehicle(selectedVehicle)"
                    target="_blank"
                    rel="noopener noreferrer"
                    class="btn btn-sm !h-7 !text-[11px] !min-w-[96px] !no-underline"
                  >
                    <span>↗ Google Maps</span>
                  </a>
                </template>
                <template v-else-if="!selectedVehicle.maint_type">
                  <button
                    type="button"
                    class="btn btn-sm btn-primary !h-7 !text-[11px] !min-w-[125px]"
                    @click="emit('dispatchVehicle', { vehicleId: selectedVehicle.vehicle_id, driverId: selectedVehicle.driver_on_leave ? '' : (selectedVehicle.driver_id || '') })"
                  >
                    <span>＋ {{ bi('Điều xe ngay', 'この車で配車', 'Dispatch Now') }}</span>
                  </button>
                </template>
              </div>
            </div>

            <!-- COL 2 (5/12): Active Trip & Real Road-Network Routing Info -->
            <div class="lg:col-span-5 bg-white rounded-lg border border-slate-200/90 p-3 space-y-2">
              <div class="text-[11.5px] font-extrabold text-slate-700 uppercase tracking-wide flex items-center justify-between">
                <span>🛣️ {{ bi('Thông tin Lộ trình Xe Đang Chọn', '選択中車両の運行ルート詳細', 'Selected Vehicle Route Details') }}</span>
                <span v-if="selectedResolvedRoute" class="px-1.5 py-0.2 rounded bg-blue-50 text-blue-800 text-[10px] font-bold">
                  {{ selectedResolvedRoute.engine }} Street
                </span>
              </div>

              <template v-if="selectedVehicle.active_booking">
                <div class="flex items-center justify-between gap-2 text-[12px]">
                  <span class="font-extrabold text-slate-900 truncate">
                    {{ selectedVehicle.active_booking.booking_no }} · {{ selectedVehicle.active_booking.passenger }}
                  </span>
                  <span class="px-2 py-0.5 rounded bg-slate-100 text-slate-700 text-[11px] font-bold shrink-0">
                    {{ selectedVehicle.active_booking.start_time }}–{{ selectedVehicle.active_booking.end_time }}
                  </span>
                </div>

                <div class="text-[12px] text-slate-700 font-semibold">
                  📍 {{ tri(selectedVehicle.active_booking, 'route') }}
                </div>

                <div v-if="selectedDualComparison" class="p-2.5 rounded-lg bg-blue-50/60 border border-blue-200/80 text-[11.5px] space-y-1.5">
                  <div class="flex items-center justify-between gap-1 font-extrabold text-blue-950">
                    <span>
                      {{ selectedDirectionMode === 'priority' ? '⭐' : '🔀' }}
                      {{ bi('Đang xem:', '表示中:', 'Active:') }}
                      {{ activeRouteDistanceKm }} km · ~{{ activeRouteTotalEtaMin }} {{ bi('phút', '分', 'min') }}
                    </span>
                    <span class="px-1.5 py-0.2 rounded bg-amber-100 text-amber-900 text-[10px] font-extrabold">
                      {{ bi('2 hướng đi khả dụng', '2ルート比較中', '2 routes compared') }}
                    </span>
                  </div>

                  <div class="text-[11px] text-emerald-800 font-semibold bg-emerald-50/90 border border-emerald-200 rounded px-2 py-1">
                    ⭐ {{ bi('Lý do ưu tiên:', '優先理由:', 'Priority reason:') }}
                    {{ tri(selectedDualComparison.priorityDir, 'priorityReason') }}
                  </div>

                  <!-- Always-Visible 2-Direction Selector (⭐ Priority Optimal vs 🔀 Direction 2) -->
                  <div class="grid grid-cols-1 sm:grid-cols-2 gap-1.5 pt-0.5" data-testid="box_dual_route_selector">
                    <button
                      type="button"
                      class="p-2 rounded-lg border text-left text-[10.5px] transition cursor-pointer space-y-0.5"
                      :class="selectedDirectionMode === 'priority'
                        ? 'bg-[#1D4ED8] text-white border-[#1D4ED8] shadow-xs'
                        : 'bg-white text-slate-800 border-blue-200 hover:bg-blue-50/50'"
                      data-testid="btn_select_priority_dir"
                      @click="selectedDirectionMode = 'priority'"
                    >
                      <div class="font-extrabold flex items-center justify-between gap-1">
                        <span>⭐ {{ bi('Hướng đi ưu tiên', '優先ルート (推奨)', 'Priority Route') }}</span>
                        <span>{{ selectedDualComparison.priorityDir.distanceKm }}km · ~{{ selectedDualComparison.priorityDir.totalEtaMin }}p</span>
                      </div>
                      <div class="truncate opacity-90">
                        {{ selectedDualComparison.priorityDir.viaSummary }}
                      </div>
                    </button>

                    <button
                      type="button"
                      class="p-2 rounded-lg border text-left text-[10.5px] transition cursor-pointer space-y-0.5"
                      :class="selectedDirectionMode === 'secondary'
                        ? 'bg-[#0F766E] text-white border-[#0F766E] shadow-xs'
                        : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'"
                      data-testid="btn_select_secondary_dir"
                      @click="selectedDirectionMode = 'secondary'"
                    >
                      <div class="font-extrabold flex items-center justify-between gap-1">
                        <span>🔀 {{ bi('Hướng đi 2 (Thay thế)', '代替ルート 2', 'Direction 2 (Alt)') }}</span>
                        <span>{{ selectedDualComparison.secondaryDir.distanceKm }}km · ~{{ selectedDualComparison.secondaryDir.totalEtaMin }}p</span>
                      </div>
                      <div class="truncate opacity-90">
                        {{ selectedDualComparison.secondaryDir.viaSummary }}
                      </div>
                    </button>
                  </div>
                </div>

                <div v-if="selectedVehicle.active_booking.is_overdue" class="p-2 rounded-lg bg-amber-50 border border-amber-300 text-amber-900 text-[11px] font-bold">
                  ⏰ {{ overdueKindLabel(selectedVehicle.active_booking.overdue_kind, selectedVehicle.active_booking.end_date) }}
                </div>
              </template>

              <div v-else-if="selectedVehicle.maint_type" class="p-2.5 rounded-lg bg-red-50 border border-red-200 text-[12px] text-red-900 space-y-1">
                <div class="font-extrabold">🔧 {{ bi('Xe đang khóa kỹ thuật / Bảo dưỡng', '整備・車検ロック中', 'In Technical Maintenance') }}</div>
                <div>{{ selectedVehicle.maint_type }} ({{ bi('đến', '〜', 'until') }} {{ selectedVehicle.maint_to_date }}) · {{ selectedVehicle.maint_note }}</div>
              </div>

              <div v-else class="p-2.5 rounded-lg bg-emerald-50/70 border border-emerald-200 text-[12px] text-slate-700 space-y-1">
                <div class="font-bold text-emerald-900">
                  🟢 {{ bi('Xe hiện không có chuyến chạy — Đang đỗ sẵn sàng tại bãi', '現在運行なし — 車庫にて配車待機中', 'No active trip — Parked & ready at depot') }}
                </div>
                <div class="text-[11.5px] text-slate-600">
                  📍 {{ tri(selectedVehicle, 'location') }}
                  <span v-if="selectedVehicle.idle_days >= 5" class="text-amber-700 font-bold">
                    · ⚠️ {{ bi(`Đỗ liên tục ${selectedVehicle.idle_days} ngày`, `${selectedVehicle.idle_days}日間待機`, `Idle ${selectedVehicle.idle_days}d`) }}
                  </span>
                </div>
              </div>
            </div>

            <!-- COL 3 (3/12): Compact Traffic Congestion & Flood Advisories on Selected Route -->
            <div class="lg:col-span-3 bg-white rounded-lg border border-slate-200/90 p-3 space-y-2">
              <div class="text-[11.5px] font-extrabold text-slate-700 uppercase tracking-wide">
                🚦 {{ bi('Cảnh báo Tắc / Ngập', 'ルート上の渋滞・冠水', 'Route Traffic & Floods') }}
              </div>

              <template v-if="selectedVehicle.active_booking">
                <div v-if="selectedRouteHazardAnalysis.matchedHazards.length" class="space-y-1.5">
                  <button
                    v-for="hz in selectedRouteHazardAnalysis.matchedHazards"
                    :key="`insp_hz_${hz.id}`"
                    type="button"
                    class="w-full text-left p-2 rounded-lg border bg-slate-50/80 hover:bg-slate-100 transition cursor-pointer space-y-0.5"
                    :class="hz.kind === 'flood' ? 'border-sky-300' : hz.kind === 'congestion' ? 'border-red-300' : 'border-amber-300'"
                    @click="selectHazardPin(hz, true)"
                  >
                    <div class="flex items-center justify-between gap-1">
                      <span class="px-1.5 py-0.2 rounded text-[10px] font-extrabold text-white" :class="hazardBadgePillClass(hz.kind)">
                        {{ tri(hz, 'badge') }}
                      </span>
                      <span class="text-[10px] text-blue-700 font-bold">{{ bi('Định vị ➔', '表示 ➔', 'Locate ➔') }}</span>
                    </div>
                    <div class="text-[11px] font-bold text-slate-900 leading-snug">{{ tri(hz, 'road') }}</div>
                    <div class="text-[10.5px] text-slate-600 line-clamp-2 leading-snug">{{ tri(hz, 'detail') }}</div>
                  </button>
                </div>
                <div v-else class="p-2.5 rounded-lg bg-emerald-50 border border-emerald-200 text-emerald-800 text-[11.5px] font-bold">
                  ✅ {{ bi('Tuyến đường bộ thông thoáng, không qua điểm ngập hay ùn tắc.', '渋滞・冠水ポイントなし（順調）', 'Clear street route — no flood or jam alerts.') }}
                </div>
              </template>
              <div v-else class="text-[11.5px] text-slate-500 leading-relaxed">
                {{ bi('Chọn một xe đang thực hiện chuyến đi để kiểm tra tự động các điểm ùn tắc, ngập nước trên lộ trình.', '運行中の車両を選択すると、ルート上の渋滞・冠水注意が自動表示されます。', 'Select an active trip vehicle to automatically check route congestion and flood zones.') }}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import {
  AlertTriangle,
  CalendarClock,
  CheckCircle2,
  ClockAlert,
  Construction,
  Maximize2,
  Minimize2,
  RefreshCw,
  Waves,
  X,
  XCircle
} from 'lucide-vue-next'
import NoriTopDownCarSvg from '~/components/nori/NoriTopDownCarSvg.vue'
import { useNori } from '~/composables/useNori'
import {
  DEFAULT_ROAD_HAZARDS,
  analyzeRouteHazards,
  compassHeadingLabel,
  computeVehicleRoadProgress,
  evaluateDualRouteOptions,
  fetchRealRoadRoute,
  haversineKm,
  interpolateAlongRoadPolyline,
  loadCustomRoadHazards,
  parkedVehicleHeadingDeg,
  routeCacheKey,
  saveCustomRoadHazards,
  shortestRotationTarget,
  snapRawGpsToRoad,
  type DualRouteComparison,
  type HazardKind,
  type RealRoadRouteResult,
  type RoadHazardZone
} from '~/lib/roadRoutingAndHazards'

export interface FleetActiveTripDto {
  booking_id: string
  booking_no: string
  passenger: string
  customer_name: string
  rental_type: string
  start_date: string
  end_date: string
  start_time: string
  end_time: string
  status: string
  trip_step: string
  is_overdue: boolean
  overdue_kind: string
  route_vi: string
  route_ja: string
  route_en: string
  maps_url: string
  gps_service_km: number
  pickup_lat: number
  pickup_lng: number
  dropoff_lat: number
  dropoff_lng: number
  route_polyline: Array<[number, number]>
}

export interface FleetVehicleMapItem {
  vehicle_id: string
  plate_no: string
  model_name: string
  seats: number
  min_license: string
  color_vi: string
  color_ja: string
  color_en: string
  branch: string
  branch_name_vi: string
  branch_name_ja: string
  branch_name_en: string
  current_odo_km: number
  idle_days: number
  fleet_state: string
  gps_source?: string
  lat: number
  lng: number
  speed_kmh: number
  location_vi: string
  location_ja: string
  location_en: string
  driver_id?: string | null
  driver_name?: string | null
  driver_phone?: string | null
  driver_license?: string | null
  driver_langs: string[]
  driver_on_leave: boolean
  maint_type?: string | null
  maint_to_date?: string | null
  maint_note?: string | null
  today_gps_km: number
  daily_limit_km: number
  today_trip_count: number
  active_booking?: FleetActiveTripDto | null
}

export interface FleetMapSummary {
  total_vehicles: number
  on_trip_count: number
  pickup_count: number
  waiting_count: number
  completed_today_count: number
  idle_count: number
  overdue_count: number
  need_sub_count: number
  monthly_off_count: number
  maintenance_count: number
}

type MapTileStyle = 'osm' | 'bright' | 'satellite'

const props = defineProps<{
  vehicles: FleetVehicleMapItem[]
  summary: FleetMapSummary
  overdueCount: number
  loading?: boolean
  activeStateFilter: string
}>()

const emit = defineEmits<{
  updateStateFilter: [filterKey: string]
  refresh: []
  openOverdueModal: []
  editBooking: [bookingId: string]
  dispatchVehicle: [payload: { vehicleId: string, driverId: string }]
  resolveBooking: [payload: { id: string, action: 'COMPLETE' | 'NO_SHOW_CANCEL' | 'EXTEND_DATE', km?: number }]
}>()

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

// Show/Hide & Live Motion states
const liveMotionEnabled = ref(true)
const showSelectedRoute = ref(true)
const showAllMovingRoutes = ref(false)
const showTrafficHazards = ref(true)
const isFullscreen = ref(false)
const selectedDirectionMode = ref<'priority' | 'secondary'>('priority')
const cameraMoving = ref(false)

// Monotonic physical distance traveled (km) per active trip key (`vehicleId:bookingId`) — NEVER modulo-wraps!
const traveledKmByTrip = reactive<Record<string, number>>({})
const continuousHeadings: Record<string, number> = {}
let motionTimer: ReturnType<typeof setInterval> | null = null
let cameraSettleTimer: ReturnType<typeof setTimeout> | null = null

// Pagination state for Left-Hand Tall Vehicle Roster
const fleetPage = ref(1)
const fleetPageSize = ref(10)

// Real Street-Level Road Geometries Map
const resolvedRoadRoutes = reactive<Record<string, RealRoadRouteResult>>({})
const routingBusyCount = ref(0)

// Traffic Congestion, Flood & Roadwork Advisories
const customHazards = ref<RoadHazardZone[]>([])
const activeHazardPopup = ref<RoadHazardZone | null>(null)
const addingHazardPinMode = ref(false)
const newHazardDraft = reactive<{
  open: boolean
  lat: number
  lng: number
  kind: HazardKind
  road: string
  badge: string
  delayMin: number
  detail: string
}>({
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
const dragging = ref(false)
let dragMovedPx = 0
let lastPtrX = 0
let lastPtrY = 0
let lastVehicleSetSig = ''

function pulseCameraMoving(): void {
  cameraMoving.value = true
  if (cameraSettleTimer) clearTimeout(cameraSettleTimer)
  cameraSettleTimer = setTimeout(() => {
    cameraMoving.value = false
  }, 90)
}

// Web Mercator projection helpers (256px standard slippy tiles)
function worldSize(z: number): number {
  return 256 * Math.pow(2, z)
}

function lonToWorldX(lng: number, z: number): number {
  return ((lng + 180) / 360) * worldSize(z)
}

function latToWorldY(lat: number, z: number): number {
  const clamped = Math.max(-85.0511, Math.min(85.0511, lat))
  const rad = (clamped * Math.PI) / 180
  const mercN = Math.log(Math.tan(Math.PI / 4 + rad / 2))
  return (0.5 - mercN / (2 * Math.PI)) * worldSize(z)
}

function worldXToLon(wx: number, z: number): number {
  return (wx / worldSize(z)) * 360 - 180
}

function worldYToLat(wy: number, z: number): number {
  const n = Math.PI - (2 * Math.PI * wy) / worldSize(z)
  return (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)))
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
  const wx = cWx + (px - viewportW.value / 2)
  const wy = cWy + (py - viewportH.value / 2)
  return {
    lat: worldYToLat(wy, zoom.value),
    lng: worldXToLon(wx, zoom.value)
  }
}

function inViewport(x: number, y: number, pad = 45): boolean {
  return x >= -pad && x <= viewportW.value + pad && y >= -pad && y <= viewportH.value + pad
}

function isPlateTooltipVisible(vehicleId: string): boolean {
  return hoveredVehicleId.value === vehicleId || pinnedPlateVehicleId.value === vehicleId
}

function onToggleSelectedRoute(): void {
  if (!showSelectedRoute.value) {
    showAllMovingRoutes.value = false
  }
}

function onToggleAllMovingRoutes(): void {
  if (showAllMovingRoutes.value) {
    showSelectedRoute.value = true
  }
}

// Pagination Computeds for Left-Hand Vehicle Selection List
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
  const cur = fleetPage.value
  let start = Math.max(1, cur - 2)
  const end = Math.min(total, start + 4)
  if (end - start < 4) start = Math.max(1, end - 4)
  const pages: number[] = []
  for (let p = start; p <= end; p++) pages.push(p)
  return pages
})

function setFleetPage(nextPage: number): void {
  fleetPage.value = Math.max(1, Math.min(totalFleetPages.value, nextPage))
}

function tileUrlForStyle(style: MapTileStyle, z: number, wx: number, y: number): string {
  if (style === 'satellite') {
    return `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z}/${y}/${wx}`
  }
  if (style === 'bright') {
    return `https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/${z}/${y}/${wx}`
  }
  return `https://tile.openstreetmap.org/${z}/${wx}/${y}.png`
}

const visibleTiles = computed(() => {
  const z = zoom.value
  const style = mapTileStyle.value
  const maxTile = (1 << z) - 1
  const cWx = lonToWorldX(centerLng.value, z)
  const cWy = latToWorldY(centerLat.value, z)
  const topLeftWx = cWx - viewportW.value / 2
  const topLeftWy = cWy - viewportH.value / 2

  const minTx = Math.floor(topLeftWx / 256)
  const maxTx = Math.floor((topLeftWx + viewportW.value) / 256)
  const minTy = Math.max(0, Math.min(maxTile, Math.floor(topLeftWy / 256)))
  const maxTy = Math.max(0, Math.min(maxTile, Math.floor((topLeftWy + viewportH.value) / 256)))

  const list: Array<{ key: string, url: string, left: number, top: number, z: number, wx: number, y: number }> = []
  for (let tx = minTx; tx <= maxTx; tx++) {
    const wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1)
    for (let ty = minTy; ty <= maxTy; ty++) {
      list.push({
        key: `${style}_${z}_${tx}_${ty}`,
        url: tileUrlForStyle(style, z, wrappedTx, ty),
        left: tx * 256 - topLeftWx,
        top: ty * 256 - topLeftWy,
        z,
        wx: wrappedTx,
        y: ty
      })
    }
  }
  return list
})

function onTileError(ev: Event, z: number, wx: number, y: number): void {
  const img = ev.target as HTMLImageElement | null
  if (!img) return
  const step = img.dataset.fallbackStep || '0'
  if (step === '0') {
    img.dataset.fallbackStep = '1'
    img.src = `https://tile.openstreetmap.de/${z}/${wx}/${y}.png`
  } else if (step === '1') {
    img.dataset.fallbackStep = '2'
    img.src = `https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/${z}/${y}/${wx}`
  }
}

const selectedVehicle = computed<FleetVehicleMapItem | null>(() => {
  if (!props.vehicles.length || !selectedVehicleId.value) return null
  return props.vehicles.find(v => v.vehicle_id === selectedVehicleId.value) || null
})

function buildProvisionalRouteFromBooking(bk: FleetActiveTripDto): RealRoadRouteResult {
  const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
  const resolved = resolvedRoadRoutes[key]
  if (resolved) return resolved

  const pts = bk.route_polyline.length >= 2
    ? bk.route_polyline
    : [[bk.pickup_lat, bk.pickup_lng], [bk.dropoff_lat, bk.dropoff_lng]] as Array<[number, number]>
  let dist = 0
  for (let i = 1; i < pts.length; i++) {
    dist += haversineKm(pts[i - 1]![0], pts[i - 1]![1], pts[i]![0], pts[i]![1])
  }
  const km = Math.max(1.5, Number((dist * 1.18).toFixed(1)))
  const start = pts[0]!
  const end = pts[pts.length - 1]!
  const dLat = end[0] - start[0]
  const dLng = end[1] - start[1]
  const chord = Math.max(0.015, Math.hypot(dLat, dLng))
  const pLat = (-dLng / chord) * Math.min(0.03, chord * 0.22)
  const pLng = (dLat / chord) * Math.min(0.03, chord * 0.22)
  const altPts: Array<[number, number]> = [
    start,
    [start[0] + dLat * 0.32 + pLat, start[1] + dLng * 0.32 + pLng],
    [start[0] + dLat * 0.68 + pLat * 0.85, start[1] + dLng * 0.68 + pLng * 0.85],
    end
  ]
  return {
    key,
    points: pts,
    distanceKm: km,
    durationMin: Math.max(5, Math.round(km / 0.62)),
    roadNames: [],
    viaSummary: 'Trục đường chính',
    altPoints: altPts,
    altDistanceKm: Number((km * 1.14).toFixed(1)),
    altDurationMin: Math.max(6, Math.round((km * 1.14) / 0.58)),
    altViaSummary: 'Tuyến đường nhánh thay thế',
    engine: 'Fallback'
  }
}

const selectedResolvedRoute = computed<RealRoadRouteResult | null>(() => {
  const bk = selectedVehicle.value?.active_booking
  if (!bk) return null
  const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
  return resolvedRoadRoutes[key] || null
})

const selectedDualComparison = computed<DualRouteComparison | null>(() => {
  const bk = selectedVehicle.value?.active_booking
  if (!bk) return null
  const baseRoute = selectedResolvedRoute.value || buildProvisionalRouteFromBooking(bk)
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
  const baseRoute = resolvedRoadRoutes[routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)]
  if (baseRoute) {
    const dual = evaluateDualRouteOptions(baseRoute, allHazards.value, showTrafficHazards.value)
    return { pts: dual.priorityDir.points, distanceKm: dual.priorityDir.distanceKm }
  }
  return {
    pts: bk.route_polyline,
    distanceKm: Math.max(4, bk.gps_service_km || 16)
  }
}

/**
 * Monotonic, physically accurate progress ratio [0 .. 1] along the road:
 * - Advances strictly forward at real physical speed `km/h` (`speed / 3600` km per second).
 * - Clamps at `1.0` when arriving at destination B — NEVER wraps or jumps backwards!
 */
function getMonotonicRoadProgress(v: FleetVehicleMapItem, bk: FleetActiveTripDto, totalKm: number): number {
  const base = computeVehicleRoadProgress(v.vehicle_id, v.fleet_state, bk.trip_step)
  const isMoving = v.speed_kmh > 0 && (v.fleet_state === 'on_trip' || v.fleet_state === 'pickup')
  if (!isMoving) return base
  const tripKey = `${v.vehicle_id}:${bk.booking_id}`
  const addedKm = traveledKmByTrip[tripKey] || 0
  const addedRatio = addedKm / Math.max(1.5, totalKm)
  return Math.min(1.0, base + addedRatio)
}

function getSnappedVehiclePose(v: FleetVehicleMapItem): {
  lat: number
  lng: number
  splitIndex: number
  bearingDeg: number
  progressRatio: number
  arrivedAtDest: boolean
} {
  const bk = v.active_booking
  if (!bk) {
    return {
      lat: v.lat,
      lng: v.lng,
      splitIndex: 0,
      bearingDeg: parkedVehicleHeadingDeg(v.vehicle_id),
      progressRatio: 0,
      arrivedAtDest: false
    }
  }

  // Always anchor the car's physical GPS position to its primary road corridor (never teleport sideways when previewing Option 2!)
  const phys = getPrimaryPhysicalRoadPoints(bk)
  const pts = phys.pts
  const distKm = phys.distanceKm

  if (pts.length >= 2) {
    // 1. If real hardware/mobile GPS was reported by Driver App (`DEVICE_GPS`), snap real (lat, lng) onto road!
    if (v.gps_source === 'DEVICE_GPS') {
      const snapped = snapRawGpsToRoad(v.lat, v.lng, pts)
      return {
        ...snapped,
        arrivedAtDest: snapped.progressRatio >= 0.995
      }
    }

    // 2. Otherwise compute monotonic schedule + real physical speed progress [0..1] (no backwards jump!)
    const ratio = getMonotonicRoadProgress(v, bk, distKm)
    const interp = interpolateAlongRoadPolyline(pts, ratio)
    return {
      ...interp,
      progressRatio: ratio,
      arrivedAtDest: ratio >= 0.999
    }
  }

  return {
    lat: v.lat,
    lng: v.lng,
    splitIndex: 0,
    bearingDeg: parkedVehicleHeadingDeg(v.vehicle_id),
    progressRatio: 0,
    arrivedAtDest: false
  }
}

const selectedSnappedPose = computed(() => {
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

const activeSelectedRoadPoints = computed<Array<[number, number]>>(() => {
  return activeEvaluatedDirection.value?.points || []
})

const selectedRouteHazardAnalysis = computed(() => {
  if (activeEvaluatedDirection.value) {
    return activeEvaluatedDirection.value.hazardAnalysis
  }
  return analyzeRouteHazards([], allHazards.value)
})

const activeRouteDistanceKm = computed(() => {
  return activeEvaluatedDirection.value?.distanceKm || selectedVehicle.value?.active_booking?.gps_service_km || 0
})

const activeRouteTotalEtaMin = computed(() => {
  return activeEvaluatedDirection.value?.totalEtaMin || 20
})

const projectedMarkers = computed(() => {
  return props.vehicles
    .map((veh) => {
      const pose = getSnappedVehiclePose(veh)
      const p = projectLatLng(pose.lat, pose.lng)
      const prevAngle = continuousHeadings[veh.vehicle_id] ?? pose.bearingDeg
      const smoothAngle = shortestRotationTarget(prevAngle, pose.bearingDeg)
      continuousHeadings[veh.vehicle_id] = smoothAngle
      const isMoving = !pose.arrivedAtDest && veh.speed_kmh > 0 && (veh.fleet_state === 'on_trip' || veh.fleet_state === 'pickup')
      return {
        veh,
        x: p.x,
        y: p.y,
        rotationDeg: smoothAngle,
        isMoving
      }
    })
    .filter(m => inViewport(m.x, m.y))
})

const projectedHazards = computed(() => {
  return allHazards.value
    .map((hazard) => {
      const p = projectLatLng(hazard.lat, hazard.lng)
      return { hazard, x: p.x, y: p.y }
    })
    .filter(h => inViewport(h.x, h.y, 80))
})

function pointsToSvgAttr(pts: Array<[number, number]>): string {
  return pts
    .map(([lat, lng]) => {
      const p = projectLatLng(lat, lng)
      return `${p.x.toFixed(1)},${p.y.toFixed(1)}`
    })
    .join(' ')
}

const backgroundRoadPolylines = computed(() => {
  return props.vehicles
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
      const pts = getPrimaryPhysicalRoadPoints(v.active_booking!).pts
      const color = v.fleet_state === 'overdue' ? '#D97706' : v.fleet_state === 'pickup' ? '#7C3AED' : '#3B82F6'
      return { id: v.vehicle_id, pointsAttr: pointsToSvgAttr(pts), color }
    })
})

function computeScreenChevrons(pts: Array<[number, number]>, spacingPx = 75, maxCount = 24): Array<{ x: number, y: number, angleDeg: number }> {
  if (pts.length < 2) return []
  const screenPts = pts.map(([lat, lng]) => projectLatLng(lat, lng))
  const chevrons: Array<{ x: number, y: number, angleDeg: number }> = []
  let nextTargetPx = 45
  let accumPx = 0

  for (let i = 1; i < screenPts.length; i++) {
    const a = screenPts[i - 1]!
    const b = screenPts[i]!
    const dx = b.x - a.x
    const dy = b.y - a.y
    const segPx = Math.hypot(dx, dy)
    if (segPx < 0.5) continue
    const angleDeg = (Math.atan2(dy, dx) * 180) / Math.PI

    while (accumPx + segPx >= nextTargetPx) {
      const t = (nextTargetPx - accumPx) / segPx
      const cx = a.x + dx * t
      const cy = a.y + dy * t
      if (inViewport(cx, cy, 10)) {
        chevrons.push({ x: cx, y: cy, angleDeg })
      }
      nextTargetPx += spacingPx
      if (chevrons.length >= maxCount) break
    }
    accumPx += segPx
    if (chevrons.length >= maxCount) break
  }
  return chevrons
}

const inactiveDirectionSvg = computed(() => {
  const inactive = inactiveEvaluatedDirection.value
  if (!inactive || inactive.points.length < 2) return null
  return {
    pointsAttr: pointsToSvgAttr(inactive.points)
  }
})

const inactiveDirectionChevrons = computed(() => {
  const inactive = inactiveEvaluatedDirection.value
  if (!inactive) return []
  return computeScreenChevrons(inactive.points, 95, 16)
})

const onMapDirectionTags = computed(() => {
  const dual = selectedDualComparison.value
  if (!dual) return null
  const p1 = projectLatLng(dual.priorityDir.labelAnchor[0], dual.priorityDir.labelAnchor[1])
  const p2 = projectLatLng(dual.secondaryDir.labelAnchor[0], dual.secondaryDir.labelAnchor[1])

  // Prevent screen-space badge collision at low zoom levels
  let y1 = p1.y
  let y2 = p2.y
  if (Math.abs(p1.x - p2.x) < 135 && Math.abs(y1 - y2) < 34) {
    if (y1 <= y2) {
      y1 -= 18
      y2 += 18
    } else {
      y1 += 18
      y2 -= 18
    }
  }

  return {
    priority: {
      x: p1.x,
      y: y1,
      km: dual.priorityDir.distanceKm,
      eta: dual.priorityDir.totalEtaMin
    },
    secondary: {
      x: p2.x,
      y: y2,
      km: dual.secondaryDir.distanceKm,
      eta: dual.secondaryDir.totalEtaMin
    }
  }
})

const selectedRoadAheadPts = computed<Array<[number, number]>>(() => {
  const veh = selectedVehicle.value
  const bk = veh?.active_booking
  if (!veh || !bk) return []
  const pts = activeSelectedRoadPoints.value
  if (pts.length < 2) return []
  if (selectedDirectionMode.value === 'secondary') {
    return pts
  }
  const pose = getSnappedVehiclePose(veh)
  const split = Math.max(0, Math.min(pts.length - 1, pose.splitIndex))
  return split < pts.length - 1
    ? [[pose.lat, pose.lng], ...pts.slice(split + 1)]
    : pts
})

const selectedRoadSvg = computed(() => {
  const veh = selectedVehicle.value
  const bk = veh?.active_booking
  if (!veh || !bk) return null
  const pts = activeSelectedRoadPoints.value
  if (pts.length < 2) return null

  const isPreviewingAlt = selectedDirectionMode.value === 'secondary'
  const pose = getSnappedVehiclePose(veh)
  const split = Math.max(0, Math.min(pts.length - 1, pose.splitIndex))
  const traveledPts: Array<[number, number]> = !isPreviewingAlt && split >= 1
    ? [...pts.slice(0, split + 1), [pose.lat, pose.lng]]
    : []
  const aheadPts = selectedRoadAheadPts.value

  const st = veh.fleet_state || 'on_trip'
  const color = isPreviewingAlt
    ? '#0F766E'
    : st === 'overdue' ? '#D97706' : st === 'pickup' ? '#7C3AED' : st === 'completed_today' ? '#0D9488' : '#2563EB'
  return {
    fullPointsAttr: pointsToSvgAttr(pts),
    traveledPointsAttr: traveledPts.length >= 2 ? pointsToSvgAttr(traveledPts) : '',
    aheadPointsAttr: pointsToSvgAttr(aheadPts.length >= 2 ? aheadPts : pts),
    color,
    dashed: !isPreviewingAlt && (st === 'waiting' || st === 'overdue')
  }
})

const selectedRoadChevrons = computed(() => {
  return computeScreenChevrons(selectedRoadAheadPts.value, 70, 28)
})

const selectedHazardSegmentsSvg = computed(() => {
  return selectedRouteHazardAnalysis.value.segments.map(seg => ({
    kind: seg.kind,
    pointsAttr: pointsToSvgAttr(seg.points)
  }))
})

const selectedEndpointsPx = computed(() => {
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
  if (pts.length < 3) return 0
  return analyzeRouteHazards(pts, allHazards.value).matchedHazards.length
}

function vehicleLiveStreetLabel(v: FleetVehicleMapItem): string {
  const bk = v.active_booking
  if (bk) {
    const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
    const r = resolvedRoadRoutes[key]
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
    const res = await fetchRealRoadRoute(
      bk.pickup_lat,
      bk.pickup_lng,
      bk.dropoff_lat,
      bk.dropoff_lng,
      bk.route_polyline
    )
    resolvedRoadRoutes[key] = res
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
  const batchSize = 3
  for (let i = 0; i < queue.length; i += batchSize) {
    const slice = queue.slice(i, i + batchSize)
    await Promise.all(slice.map(v => ensureVehicleRoadGeometry(v)))
  }
}

function tickLiveRoadMotion(): void {
  if (!liveMotionEnabled.value || dragging.value) return
  for (const v of props.vehicles) {
    if (v.gps_source === 'DEVICE_GPS') continue
    const bk = v.active_booking
    if (!bk || v.speed_kmh <= 0) continue
    if (v.fleet_state !== 'on_trip' && v.fleet_state !== 'pickup') continue

    // Advance strictly forward at REAL physical vehicle speed (km traveled in 1.0 real second = speed_kmh / 3600)
    const tripKey = `${v.vehicle_id}:${bk.booking_id}`
    const phys = getPrimaryPhysicalRoadPoints(bk)
    const curRatio = getMonotonicRoadProgress(v, bk, phys.distanceKm)
    if (curRatio >= 1.0) continue
    const deltaKmPerSec = v.speed_kmh / 3600
    traveledKmByTrip[tripKey] = (traveledKmByTrip[tripKey] || 0) + deltaKmPerSec
  }
}

const filterChips = computed(() => {
  const s = props.summary
  return [
    {
      key: '',
      dotCls: 'bg-slate-500',
      label: bi('Tất cả', '全車両', 'All'),
      count: s.total_vehicles,
      activeCls: 'bg-slate-900 text-white border-slate-900'
    },
    {
      key: 'moving',
      dotCls: 'bg-blue-500',
      label: bi('Đang chạy / Đón', '運行・迎車', 'Moving'),
      count: s.on_trip_count + s.pickup_count,
      activeCls: 'bg-blue-600 text-white border-blue-600'
    },
    {
      key: 'waiting',
      dotCls: 'bg-emerald-500',
      label: bi('Chờ / Xong ca', '待機・完了', 'Scheduled'),
      count: s.waiting_count + s.completed_today_count,
      activeCls: 'bg-emerald-600 text-white border-emerald-600'
    },
    {
      key: 'idle',
      dotCls: 'bg-slate-400',
      label: bi('Xe rảnh', '空き車両', 'Idle'),
      count: s.idle_count + s.monthly_off_count,
      activeCls: 'bg-teal-700 text-white border-teal-700'
    },
    {
      key: 'overdue',
      dotCls: 'bg-amber-500',
      label: bi('Quá hạn / Đổi xe', '超過・代替', 'Overdue'),
      count: s.overdue_count + s.need_sub_count,
      activeCls: 'bg-amber-600 text-white border-amber-600'
    },
    {
      key: 'maintenance',
      dotCls: 'bg-red-500',
      label: bi('Bảo dưỡng', '整備中', 'Maint.'),
      count: s.maintenance_count,
      activeCls: 'bg-red-600 text-white border-red-600'
    }
  ]
})

function selectStateFilter(key: string): void {
  const nextKey = props.activeStateFilter === key && key !== '' ? '' : key
  fleetPage.value = 1
  emit('updateStateFilter', nextKey)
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
  if (!pts.length) return
  pulseCameraMoving()
  if (pts.length === 1) {
    centerLat.value = pts[0]![0]
    centerLng.value = pts[0]![1]
    zoom.value = Math.min(maxAllowedZoom, 13)
    return
  }
  let minLat = pts[0]![0]
  let maxLat = pts[0]![0]
  let minLng = pts[0]![1]
  let maxLng = pts[0]![1]
  for (const [lat, lng] of pts) {
    if (lat < minLat) minLat = lat
    if (lat > maxLat) maxLat = lat
    if (lng < minLng) minLng = lng
    if (lng > maxLng) maxLng = lng
  }
  const usableW = Math.max(180, viewportW.value - 100)
  const usableH = Math.max(150, viewportH.value - 100)
  let bestZ = 6
  for (let z = maxAllowedZoom; z >= 6; z--) {
    const dx = Math.abs(lonToWorldX(maxLng, z) - lonToWorldX(minLng, z))
    const dy = Math.abs(latToWorldY(minLat, z) - latToWorldY(maxLat, z))
    if (dx <= usableW && dy <= usableH) {
      bestZ = z
      break
    }
  }
  const cx = (lonToWorldX(minLng, bestZ) + lonToWorldX(maxLng, bestZ)) / 2
  const cy = (latToWorldY(minLat, bestZ) + latToWorldY(maxLat, bestZ)) / 2
  zoom.value = bestZ
  centerLat.value = worldYToLat(cy, bestZ)
  centerLng.value = worldXToLon(cx, bestZ)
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
  // Frame both route directions automatically when clicking a new vehicle on the map!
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
  if (panTo) {
    jumpRegion(hz.lat, hz.lng, Math.max(zoom.value, 13))
  }
}

function toggleAddHazardMode(): void {
  addingHazardPinMode.value = !addingHazardPinMode.value
  if (addingHazardPinMode.value) {
    showTrafficHazards.value = true
    activeHazardPopup.value = null
  }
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
  newHazardDraft.lat = pt.lat
  newHazardDraft.lng = pt.lng
  newHazardDraft.kind = 'congestion'
  newHazardDraft.road = ''
  newHazardDraft.badge = ''
  newHazardDraft.delayMin = 15
  newHazardDraft.detail = ''
  newHazardDraft.open = true
  addingHazardPinMode.value = false
}

function saveNewCustomHazard(): void {
  const roadName = newHazardDraft.road.trim() || bi('Điểm cảnh báo giao thông', '交通注意ポイント', 'Traffic Advisory Point')
  const icon = newHazardDraft.kind === 'flood' ? '🌊' : newHazardDraft.kind === 'roadwork' ? '🚧' : '🚦'
  const defaultBadge = newHazardDraft.kind === 'flood'
    ? 'Ngập ~25cm'
    : `Chậm +${newHazardDraft.delayMin}p`
  const badgeTxt = `${icon} ${newHazardDraft.badge.trim() || defaultBadge}`
  const detailTxt = newHazardDraft.detail.trim() || bi(
    'Điều phối viên ghim cảnh báo trực tiếp — Tài xế chú ý giảm tốc độ.',
    '配車担当メモ — 減速して安全走行してください。',
    'Live dispatcher road advisory — proceed with caution.'
  )

  const item: RoadHazardZone = {
    id: `HZ-CUS-${Date.now()}`,
    kind: newHazardDraft.kind,
    lat: newHazardDraft.lat,
    lng: newHazardDraft.lng,
    radiusKm: 0.9,
    delayMin: Math.max(1, Number(newHazardDraft.delayMin) || 10),
    badge_vi: badgeTxt,
    badge_ja: badgeTxt,
    badge_en: badgeTxt,
    road_vi: roadName,
    road_ja: roadName,
    road_en: roadName,
    detail_vi: detailTxt,
    detail_ja: detailTxt,
    detail_en: detailTxt,
    isCustom: true
  }
  customHazards.value = [...customHazards.value, item]
  saveCustomRoadHazards(customHazards.value)
  newHazardDraft.open = false
  activeHazardPopup.value = item
}

function removeCustomHazard(id: string): void {
  customHazards.value = customHazards.value.filter(h => h.id !== id)
  saveCustomRoadHazards(customHazards.value)
  if (activeHazardPopup.value?.id === id) {
    activeHazardPopup.value = null
  }
}

function toggleFullscreen(): void {
  isFullscreen.value = !isFullscreen.value
  setTimeout(() => {
    measureViewport()
  }, 60)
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
  const delta = e.deltaY < 0 ? 1 : -1
  setZoom(zoom.value + delta)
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

watch(
  () => props.vehicles,
  (list) => {
    const nextSig = `${props.activeStateFilter}::${list.map(v => `${v.vehicle_id}:${v.fleet_state}`).join('|')}`
    const filterSetChanged = nextSig !== lastVehicleSetSig
    lastVehicleSetSig = nextSig

    const maxPages = Math.max(1, Math.ceil(list.length / fleetPageSize.value))
    if (fleetPage.value > maxPages) {
      fleetPage.value = 1
    }

    if (!list.length) {
      selectedVehicleId.value = ''
      pinnedPlateVehicleId.value = ''
      fleetPage.value = 1
      return
    }

    const stillExists = list.some(v => v.vehicle_id === selectedVehicleId.value)
    if (!stillExists) {
      const preferred = list.find(v => v.fleet_state === 'on_trip' || v.fleet_state === 'overdue' || v.fleet_state === 'pickup') || list[0]!
      selectedVehicleId.value = preferred.vehicle_id
      pinnedPlateVehicleId.value = ''
      const idx = list.findIndex(x => x.vehicle_id === preferred.vehicle_id)
      fleetPage.value = idx >= 0 ? Math.floor(idx / fleetPageSize.value) + 1 : 1
    }

    if (filterSetChanged) {
      fitAllVehicles()
    }
    void hydrateAllActiveFleetRoadRoutes(list)
  },
  { immediate: true }
)

onMounted(() => {
  customHazards.value = loadCustomRoadHazards()
  measureViewport()
  if (typeof ResizeObserver !== 'undefined' && mapBoxRef.value) {
    resizeObs = new ResizeObserver(() => measureViewport())
    resizeObs.observe(mapBoxRef.value)
  }
  if (typeof window !== 'undefined') {
    window.addEventListener('keydown', onKeyDown)
    motionTimer = setInterval(tickLiveRoadMotion, 1000)
  }
  fitAllVehicles()
  void hydrateAllActiveFleetRoadRoutes(props.vehicles)
})

onBeforeUnmount(() => {
  resizeObs?.disconnect()
  if (motionTimer) clearInterval(motionTimer)
  if (cameraSettleTimer) clearTimeout(cameraSettleTimer)
  if (typeof window !== 'undefined') {
    window.removeEventListener('keydown', onKeyDown)
  }
})

function hazardStrokeHex(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return '#0284C7'
    case 'roadwork': return '#D97706'
    default: return '#EF4444'
  }
}

function hazardFillRgba(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return 'rgba(14, 165, 233, 0.16)'
    case 'roadwork': return 'rgba(217, 119, 6, 0.16)'
    default: return 'rgba(239, 68, 68, 0.16)'
  }
}

function hazardBadgePillClass(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return 'bg-sky-600 text-white'
    case 'roadwork': return 'bg-amber-500 text-white'
    default: return 'bg-red-600 text-white'
  }
}

function floatingPillClass(st: string): string {
  switch (st) {
    case 'on_trip': return 'bg-[#2563EB]'
    case 'pickup': return 'bg-[#7C3AED]'
    case 'overdue':
    case 'need_sub': return 'bg-[#D97706]'
    case 'waiting':
    case 'completed_today': return 'bg-[#059669]'
    case 'monthly_off': return 'bg-[#0891B2]'
    case 'maintenance': return 'bg-[#DC2626]'
    default: return 'bg-slate-800'
  }
}

function stateBadgeTone(st: string): string {
  switch (st) {
    case 'on_trip': return 'info'
    case 'pickup': return 'info'
    case 'overdue': return 'warn'
    case 'need_sub': return 'warn'
    case 'waiting': return 'ok'
    case 'completed_today': return 'teal'
    case 'monthly_off': return 'teal'
    case 'maintenance': return 'danger'
    default: return ''
  }
}

function stateLabel(st: string): string {
  switch (st) {
    case 'on_trip': return bi('Đang chở khách', '乗客輸送中', 'Passenger Onboard')
    case 'pickup': return bi('Đang tới điểm đón', '迎車移動中', 'En Route to Pickup')
    case 'overdue': return bi('Treo ca quá hạn', '未完了超過', 'Overdue Unclosed')
    case 'need_sub': return bi('Cần xe thay thế (BU)', '代替手配要', 'Needs Replacement')
    case 'waiting': return bi('Chờ xuất phát', '出発待機中', 'Scheduled Waiting')
    case 'completed_today': return bi('Đã xong ca hôm nay', '本日運行完了', 'Shift Completed')
    case 'monthly_off': return bi('Khách nghỉ tháng (Trống)', '月極運休空き', 'Monthly Off Pool')
    case 'maintenance': return bi('Đang bảo dưỡng / Khóa KT', '整備・車検中', 'In Maintenance')
    default: return bi('Đang rảnh tại bãi', '待機中（空き）', 'Idle at Depot')
  }
}

function stateShortLabel(st: string): string {
  switch (st) {
    case 'on_trip': return bi('Đang chạy', '乗車中', 'Onboard')
    case 'pickup': return bi('Đang đón', '迎車中', 'Pickup')
    case 'overdue': return bi('Quá hạn', '未完超過', 'Overdue')
    case 'need_sub': return bi('Cần đổi xe', '代替要', 'Need Sub')
    case 'waiting': return bi('Chờ ca', '待機中', 'Waiting')
    case 'completed_today': return bi('Xong ca', '完了', 'Done')
    case 'monthly_off': return bi('Nghỉ tháng', '運休空', 'MO Pool')
    case 'maintenance': return bi('Bảo dưỡng', '整備中', 'Maint.')
    default: return bi('Xe rảnh', '空き', 'Idle')
  }
}

function overdueKindLabel(kind: string, endDate: string): string {
  switch (kind) {
    case 'UNFINISHED_ONBOARD':
      return bi(
        `Đã đón khách từ ${endDate} nhưng hết ngày chưa chốt Hoàn thành`,
        `${endDate} 乗車中のまま未完了（完了処理が必要）`,
        `Passenger boarded on ${endDate} — not marked Completed at EOD`
      )
    case 'UNFINISHED_PICKUP':
      return bi(
        `Đang đi đón từ ${endDate} nhưng hết ngày chưa hoàn tất ca`,
        `${endDate} 迎車中のまま未完了`,
        `En route since ${endDate} — unclosed at EOD`
      )
    case 'UNPICKED_WAITING':
      return bi(
        `Hết ngày ${endDate} nhưng xe CHƯA đón khách (Xác nhận Hủy/No-Show hoặc Chốt bù)`,
        `${endDate} 未乗車のまま終了（取消/No-Show または完了確定を選択）`,
        `Ended ${endDate} without pickup — Cancel (No-Show) or Retro-Complete`
      )
    default:
      return bi(
        `Yêu cầu từ ${endDate} đã quá ngày chưa xử lý`,
        `${endDate} 期限超過の未処理予約`,
        `Expired unfulfilled request from ${endDate}`
      )
  }
}

function googleMapsUrlForVehicle(v: FleetVehicleMapItem): string {
  const bk = v.active_booking
  if (bk) {
    const activeDir = v.vehicle_id === selectedVehicleId.value ? activeEvaluatedDirection.value : null
    const wp = activeDir?.labelAnchor
      ? `&waypoints=${activeDir.labelAnchor[0].toFixed(5)},${activeDir.labelAnchor[1].toFixed(5)}`
      : ''
    return `https://www.google.com/maps/dir/?api=1&origin=${bk.pickup_lat},${bk.pickup_lng}&destination=${bk.dropoff_lat},${bk.dropoff_lng}${wp}&travelmode=driving`
  }
  const s = getSnappedVehiclePose(v)
  return `https://www.google.com/maps/?q=${s.lat},${s.lng}`
}
</script>
