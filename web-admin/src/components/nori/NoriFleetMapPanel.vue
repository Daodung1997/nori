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

    <!-- 1. Fleet Operational Summary Filter Chips + Traffic/Flood & Map Controls -->
    <div :class="['flex flex-wrap items-center gap-2 pb-3 border-b border-[var(--nr-border)]', isFullscreen ? 'px-4 pt-3 bg-slate-50' : '']">
      <button
        v-for="chip in filterChips"
        :key="chip.key"
        type="button"
        class="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-[12px] font-bold border transition cursor-pointer"
        :class="activeStateFilter === chip.key ? chip.activeCls : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'"
        :data-testid="`chip_fleet_${chip.key || 'all'}`"
        @click="selectStateFilter(chip.key)"
      >
        <span>{{ chip.icon }}</span>
        <span>{{ chip.label }}</span>
        <span class="px-1.5 py-0.2 rounded-full text-[11px] bg-black/8">{{ chip.count }}</span>
      </button>

      <div class="ml-auto flex flex-wrap items-center gap-2">
        <label class="inline-flex items-center gap-1.5 text-[11.5px] font-semibold text-slate-700 cursor-pointer select-none px-2.5 py-1 rounded-lg bg-slate-50 border border-slate-200">
          <input
            v-model="showAllRoutes"
            type="checkbox"
            class="accent-[#2563EB]"
          >
          <span>{{ bi('Lộ trình toàn đội', '全運行ルート', 'All active routes') }}</span>
        </label>

        <label
          class="inline-flex items-center gap-1.5 text-[11.5px] font-bold cursor-pointer select-none px-2.5 py-1 rounded-lg border transition"
          :class="showTrafficHazards ? 'bg-red-50 text-red-800 border-red-200' : 'bg-slate-50 text-slate-600 border-slate-200'"
        >
          <input
            v-model="showTrafficHazards"
            type="checkbox"
            class="accent-red-600"
            data-testid="chk_toggle_hazards"
          >
          <span>🚦🌊 {{ bi(`Ùn tắc & Ngập (${allHazards.length})`, `渋滞・冠水 (${allHazards.length})`, `Traffic & Floods (${allHazards.length})`) }}</span>
        </label>

        <button
          type="button"
          class="btn btn-sm !min-w-[155px]"
          :class="addingHazardPinMode ? 'btn-warn' : ''"
          data-testid="btn_add_hazard_mode"
          @click="toggleAddHazardMode"
        >
          <AlertTriangle class="w-3.5 h-3.5 shrink-0" />
          <span>
            {{ addingHazardPinMode
              ? bi('Chạm bản đồ để ghim...', 'マップをクリック...', 'Click map to pin...')
              : bi('＋ Ghi chú tắc / ngập', '＋ 渋滞・冠水メモ', '＋ Pin Jam / Flood') }}
          </span>
        </button>

        <button
          v-if="overdueCount > 0"
          type="button"
          class="btn btn-sm btn-warn !min-w-[158px]"
          data-testid="btn_open_eod_from_map"
          @click="emit('openOverdueModal')"
        >
          <ClockAlert class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi(`Xử lý ca quá hạn (${overdueCount})`, `未完了超過を処理 (${overdueCount})`, `Resolve Overdue (${overdueCount})`) }}</span>
        </button>

        <button
          type="button"
          class="btn btn-sm !min-w-[106px]"
          data-testid="btn_refresh_fleet_map"
          :disabled="loading"
          @click="emit('refresh')"
        >
          <RefreshCw
            class="w-3.5 h-3.5 shrink-0"
            :class="{ 'animate-spin': loading }"
          />
          <span>{{ bi('Làm mới GPS', 'GPS更新', 'Refresh GPS') }}</span>
        </button>

        <button
          type="button"
          class="btn btn-sm btn-primary !min-w-[122px]"
          data-testid="btn_toggle_fleet_fullscreen"
          @click="toggleFullscreen"
        >
          <Minimize2 v-if="isFullscreen" class="w-3.5 h-3.5 shrink-0" />
          <Maximize2 v-else class="w-3.5 h-3.5 shrink-0" />
          <span>{{ isFullscreen ? bi('Thu nhỏ Map', '全画面を閉じる', 'Exit Fullscreen') : bi('Toàn màn hình', '全画面マップ', 'Fullscreen Map') }}</span>
        </button>
      </div>
    </div>

    <!-- 2. Strict Left-Map + Right-Paginated Vehicle Selector Split Layout -->
    <div
      :class="[
        'grid gap-3.5 pt-3',
        isFullscreen
          ? 'flex-1 min-h-0 px-4 pb-4 grid-cols-1 md:grid-cols-[minmax(0,1fr)_435px]'
          : 'grid-cols-1 md:grid-cols-[minmax(0,1fr)_410px] xl:grid-cols-[minmax(0,1fr)_445px]'
      ]"
      data-testid="split_fleet_command_layout"
    >
      <!-- LEFT COLUMN: Interactive Road-Network OpenStreetMap + Traffic & Flood Annotations -->
      <div
        ref="mapBoxRef"
        :class="[
          'relative w-full rounded-xl border border-slate-200 bg-[#E6EEF6] overflow-hidden select-none shadow-inner order-1',
          addingHazardPinMode ? 'cursor-crosshair ring-2 ring-amber-500' : 'cursor-grab active:cursor-grabbing',
          isFullscreen ? 'h-full min-h-[500px]' : 'h-[650px]'
        ]"
        data-testid="canvas_fleet_osm_map"
        @pointerdown="onPointerDown"
        @pointermove="onPointerMove"
        @pointerup="onPointerUp"
        @pointercancel="onPointerUp"
        @click="onMapCanvasClick"
        @wheel.prevent="onWheelZoom"
      >
        <!-- Slippy OpenStreetMap 256px Tiles with Automatic OSM.de & Esri Fallbacks -->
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

        <!-- SVG Real Road-Network Corridors + Congestion / Flood Road Overlays -->
        <svg
          class="absolute inset-0 w-full h-full pointer-events-none overflow-hidden"
          :viewBox="`0 0 ${viewportW} ${viewportH}`"
        >
          <!-- Flood / Congestion Hazard Impact Circles on Map -->
          <template v-if="showTrafficHazards">
            <circle
              v-for="hz in projectedHazards"
              :key="`hz_circle_${hz.hazard.id}`"
              :cx="hz.x"
              :cy="hz.y"
              :r="hz.radiusPx"
              :fill="hazardFillRgba(hz.hazard.kind)"
              :stroke="hazardStrokeHex(hz.hazard.kind)"
              stroke-width="1.6"
              stroke-dasharray="5 4"
            />
          </template>

          <!-- Background Fleet Real Road Polylines -->
          <template v-if="showAllRoutes">
            <g v-for="bg in backgroundRoadPolylines" :key="`bg_road_${bg.id}`">
              <polyline
                :points="bg.pointsAttr"
                fill="none"
                stroke="#FFFFFF"
                stroke-width="5"
                stroke-linecap="round"
                stroke-linejoin="round"
                opacity="0.72"
              />
              <polyline
                :points="bg.pointsAttr"
                fill="none"
                :stroke="bg.color"
                stroke-width="2.8"
                stroke-dasharray="7 5"
                stroke-linecap="round"
                stroke-linejoin="round"
                opacity="0.62"
              />
            </g>
          </template>

          <!-- Optional Alternative Road Route (Option 2 Bypass) -->
          <template v-if="inactiveAltRouteSvg">
            <polyline
              :points="inactiveAltRouteSvg.pointsAttr"
              fill="none"
              stroke="#FFFFFF"
              stroke-width="7"
              stroke-linecap="round"
              stroke-linejoin="round"
              opacity="0.82"
            />
            <polyline
              :points="inactiveAltRouteSvg.pointsAttr"
              fill="none"
              stroke="#64748B"
              stroke-width="4"
              stroke-dasharray="8 6"
              stroke-linecap="round"
              stroke-linejoin="round"
              opacity="0.78"
            />
          </template>

          <!-- Highlighted Selected Vehicle Real Street Route (Traveled + Ahead) -->
          <template v-if="selectedRoadSvg">
            <!-- Outer white road casing -->
            <polyline
              :points="selectedRoadSvg.fullPointsAttr"
              fill="none"
              stroke="#FFFFFF"
              stroke-width="9.5"
              stroke-linecap="round"
              stroke-linejoin="round"
              opacity="0.96"
            />
            <!-- Traveled road segment behind vehicle -->
            <polyline
              v-if="selectedRoadSvg.traveledPointsAttr"
              :points="selectedRoadSvg.traveledPointsAttr"
              fill="none"
              stroke="#94A3B8"
              stroke-width="5"
              stroke-linecap="round"
              stroke-linejoin="round"
            />
            <!-- Remaining road segment ahead following exact streets -->
            <polyline
              :points="selectedRoadSvg.aheadPointsAttr"
              fill="none"
              :stroke="selectedRoadSvg.color"
              stroke-width="5.4"
              :stroke-dasharray="selectedRoadSvg.dashed ? '10 6' : undefined"
              stroke-linecap="round"
              stroke-linejoin="round"
            />
          </template>

          <!-- Highlighted Congestion (Red) & Flooded (Cyan-Blue) Street Segments ON the Road -->
          <template v-if="showTrafficHazards && selectedHazardSegmentsSvg.length">
            <g v-for="(seg, sIdx) in selectedHazardSegmentsSvg" :key="`hz_seg_${sIdx}`">
              <polyline
                :points="seg.pointsAttr"
                fill="none"
                stroke="#FFFFFF"
                stroke-width="10.5"
                stroke-linecap="round"
                stroke-linejoin="round"
                opacity="0.95"
              />
              <polyline
                :points="seg.pointsAttr"
                fill="none"
                :stroke="hazardStrokeHex(seg.kind)"
                stroke-width="6.2"
                :stroke-dasharray="seg.kind === 'flood' ? '8 5' : undefined"
                stroke-linecap="round"
                stroke-linejoin="round"
              />
            </g>
          </template>
        </svg>

        <!-- Selected Vehicle Pickup & Dropoff Endpoint Pins -->
        <template v-if="selectedEndpointsPx">
          <div
            v-if="inViewport(selectedEndpointsPx.pickup.x, selectedEndpointsPx.pickup.y)"
            class="absolute pointer-events-none -translate-x-1/2 -translate-y-full z-10"
            :style="{ left: `${selectedEndpointsPx.pickup.x}px`, top: `${selectedEndpointsPx.pickup.y}px` }"
          >
            <div class="px-2 py-0.5 rounded-full bg-emerald-700 text-white text-[10.5px] font-extrabold border border-white shadow-md whitespace-nowrap">
              🟢 {{ bi('Điểm đón', '迎車', 'Pickup') }}
            </div>
          </div>
          <div
            v-if="inViewport(selectedEndpointsPx.dropoff.x, selectedEndpointsPx.dropoff.y)"
            class="absolute pointer-events-none -translate-x-1/2 -translate-y-full z-10"
            :style="{ left: `${selectedEndpointsPx.dropoff.x}px`, top: `${selectedEndpointsPx.dropoff.y}px` }"
          >
            <div class="px-2 py-0.5 rounded-full bg-red-600 text-white text-[10.5px] font-extrabold border border-white shadow-md whitespace-nowrap">
              🏁 {{ bi('Điểm trả', '降車', 'Drop-off') }}
            </div>
          </div>
        </template>

        <!-- Interactive Traffic Congestion, Flood & Roadwork Warning Badges on Map -->
        <div v-if="showTrafficHazards" class="absolute inset-0 overflow-hidden pointer-events-none">
          <button
            v-for="hz in projectedHazards"
            :key="hz.hazard.id"
            type="button"
            class="absolute -translate-x-1/2 -translate-y-full pointer-events-auto cursor-pointer transition-transform hover:scale-105"
            :class="activeHazardPopup?.id === hz.hazard.id ? 'z-35 scale-110' : 'z-15'"
            :style="{ left: `${hz.x}px`, top: `${hz.y}px` }"
            :data-testid="`pin_hazard_${hz.hazard.id}`"
            @pointerdown.stop
            @click.stop="selectHazardPin(hz.hazard)"
          >
            <div
              class="px-2 py-0.5 rounded-lg border border-white shadow-md text-[10.5px] font-extrabold whitespace-nowrap flex items-center gap-1"
              :class="hazardBadgePillClass(hz.hazard.kind)"
            >
              <span>{{ tri(hz.hazard, 'badge') }}</span>
            </div>
          </button>
        </div>

        <!-- Interactive Live Fleet Vehicle Markers (Snapped to Real Roads!) -->
        <div class="absolute inset-0 overflow-hidden pointer-events-none">
          <button
            v-for="m in projectedMarkers"
            :key="m.veh.vehicle_id"
            type="button"
            class="absolute -translate-x-1/2 -translate-y-1/2 pointer-events-auto cursor-pointer group focus:outline-none transition-transform"
            :class="selectedVehicleId === m.veh.vehicle_id ? 'z-30 scale-110' : 'z-20 hover:z-30 hover:scale-105'"
            :style="{ left: `${m.x}px`, top: `${m.y}px` }"
            :data-testid="`marker_veh_${m.veh.vehicle_id}`"
            @pointerdown.stop
            @click.stop="focusVehicle(m.veh, false, true)"
          >
            <!-- Pulse Ring for Moving or Overdue Vehicles -->
            <span
              v-if="m.veh.fleet_state === 'on_trip' || m.veh.fleet_state === 'pickup' || m.veh.fleet_state === 'overdue'"
              class="absolute inset-0 rounded-full animate-ping opacity-35"
              :class="m.veh.fleet_state === 'overdue' ? 'bg-amber-500' : 'bg-blue-600'"
            />
            <div
              class="relative flex items-center gap-1 px-2 py-1 rounded-full border-2 shadow-md text-[11px] font-extrabold whitespace-nowrap"
              :class="[
                markerPillClass(m.veh.fleet_state),
                selectedVehicleId === m.veh.vehicle_id ? 'ring-3 ring-slate-900/25 border-white' : 'border-white'
              ]"
            >
              <span>{{ stateIcon(m.veh.fleet_state) }}</span>
              <span>{{ m.veh.plate_no }}</span>
              <span
                v-if="m.veh.speed_kmh > 0"
                class="px-1 rounded bg-black/20 text-[9.5px] font-bold"
              >
                {{ Math.round(m.veh.speed_kmh) }}km/h
              </span>
            </div>
          </button>
        </div>

        <!-- Top-Left Quick Region Jump Pills + Road Routing Status Indicator -->
        <div
          class="absolute top-2.5 left-2.5 z-30 flex flex-wrap items-center gap-1.5 max-w-[82%]"
          @pointerdown.stop
        >
          <button
            type="button"
            class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-sm cursor-pointer"
            @click="fitAllVehicles"
          >
            🎯 {{ bi('Toàn đội xe', '全車両表示', 'Fit All Fleet') }}
          </button>
          <button
            type="button"
            class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-sm cursor-pointer"
            @click="jumpRegion(21.052, 105.815, 12)"
          >
            🏛️ {{ bi('Hà Nội', 'ハノイ', 'Hanoi') }}
          </button>
          <button
            type="button"
            class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-sm cursor-pointer"
            @click="jumpRegion(20.858, 106.705, 12)"
          >
            ⚓ {{ bi('Hải Phòng', 'ハイフォン', 'Hai Phong') }}
          </button>
          <button
            type="button"
            class="px-2.5 py-1 rounded-lg bg-white/95 hover:bg-white text-slate-800 text-[11px] font-bold border border-slate-200 shadow-sm cursor-pointer"
            @click="jumpRegion(21.155, 106.015, 11)"
          >
            🏭 {{ bi('Bắc Ninh · KCN', 'バクニン工業団地', 'Northern IPs') }}
          </button>
          <span
            v-if="routingBusyCount > 0"
            class="px-2.5 py-1 rounded-lg bg-blue-900/90 text-white text-[10.5px] font-bold shadow-sm"
          >
            🛣️ {{ bi('Đang đồng bộ đường bộ thực tế...', '実道路ルート計算中...', 'Syncing street geometry...') }}
          </span>
        </div>

        <!-- Top-Right Zoom & Fullscreen Controls -->
        <div
          class="absolute top-2.5 right-2.5 z-30 flex flex-col bg-white/95 rounded-lg border border-slate-200 shadow-md overflow-hidden"
          @pointerdown.stop
        >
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
            :title="bi('Căn lộ trình xe đang chọn', '選択車両ルート表示', 'Fit selected route')"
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

        <!-- Floating Selected Hazard Advisory Callout Card on Map -->
        <div
          v-if="activeHazardPopup && !newHazardDraft.open"
          class="absolute left-3 bottom-13 z-35 w-[330px] max-w-[calc(100%-24px)] rounded-xl bg-white/98 border border-slate-300 shadow-xl p-3 text-[12px]"
          data-testid="popup_hazard_detail"
          @pointerdown.stop
          @click.stop
        >
          <div class="flex items-start justify-between gap-2">
            <span
              class="px-2 py-0.5 rounded-md text-[11px] font-extrabold text-white"
              :class="hazardBadgePillClass(activeHazardPopup.kind)"
            >
              {{ tri(activeHazardPopup, 'badge') }}
            </span>
            <button
              type="button"
              class="text-slate-400 hover:text-slate-700 cursor-pointer"
              @click="activeHazardPopup = null"
            >
              <X class="w-4 h-4" />
            </button>
          </div>
          <div class="font-extrabold text-slate-900 mt-1.5">
            {{ tri(activeHazardPopup, 'road') }}
          </div>
          <div class="text-[11.5px] text-slate-600 leading-relaxed mt-1">
            {{ tri(activeHazardPopup, 'detail') }}
          </div>
          <div class="mt-2 flex items-center justify-between text-[11px] text-slate-500">
            <span>⏱️ {{ bi(`Dự kiến chậm +${activeHazardPopup.delayMin} phút`, `遅延目安 +${activeHazardPopup.delayMin}分`, `Est. delay +${activeHazardPopup.delayMin} min`) }}</span>
            <button
              v-if="activeHazardPopup.isCustom"
              type="button"
              class="text-red-600 font-bold hover:underline cursor-pointer"
              @click="removeCustomHazard(activeHazardPopup.id)"
            >
              🗑️ {{ bi('Xóa ghi chú', '削除', 'Delete note') }}
            </button>
          </div>
        </div>

        <!-- Floating Form to Pin New Live Traffic Jam / Flood / Roadwork Note -->
        <div
          v-if="newHazardDraft.open"
          class="absolute left-3 bottom-13 z-35 w-[345px] max-w-[calc(100%-24px)] rounded-xl bg-white border-2 border-amber-400 shadow-2xl p-3.5 text-[12px]"
          data-testid="dlg_pin_new_hazard"
          @pointerdown.stop
          @click.stop
        >
          <div class="flex items-center justify-between font-extrabold text-slate-900 mb-2">
            <span>📍 {{ bi('Thêm Ghi chú Ùn tắc / Ngập úng mới', '渋滞・冠水ポイントを登録', 'Add Traffic / Flood Advisory') }}</span>
            <button type="button" class="text-slate-400 hover:text-slate-700 cursor-pointer" @click="newHazardDraft.open = false">
              <X class="w-4 h-4" />
            </button>
          </div>
          <div class="space-y-2">
            <div class="grid grid-cols-3 gap-1.5">
              <button
                type="button"
                class="py-1 px-2 rounded-lg border text-[11px] font-bold cursor-pointer"
                :class="newHazardDraft.kind === 'congestion' ? 'bg-red-600 text-white border-red-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
                @click="newHazardDraft.kind = 'congestion'"
              >
                🚦 {{ bi('Ùn tắc', '渋滞', 'Jam') }}
              </button>
              <button
                type="button"
                class="py-1 px-2 rounded-lg border text-[11px] font-bold cursor-pointer"
                :class="newHazardDraft.kind === 'flood' ? 'bg-sky-600 text-white border-sky-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
                @click="newHazardDraft.kind = 'flood'"
              >
                🌊 {{ bi('Ngập nước', '冠水', 'Flood') }}
              </button>
              <button
                type="button"
                class="py-1 px-2 rounded-lg border text-[11px] font-bold cursor-pointer"
                :class="newHazardDraft.kind === 'roadwork' ? 'bg-amber-600 text-white border-amber-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
                @click="newHazardDraft.kind = 'roadwork'"
              >
                🚧 {{ bi('Thi công', '工事', 'Work') }}
              </button>
            </div>
            <input
              v-model="newHazardDraft.road"
              type="text"
              class="input !h-8 !text-[12px]"
              :placeholder="bi('Tên đoạn đường / nút giao (VD: Ngã tư Cầu Giấy)...', '道路名・交差点名...', 'Road or intersection name...')"
            >
            <div class="grid grid-cols-2 gap-2">
              <input
                v-model="newHazardDraft.badge"
                type="text"
                class="input !h-8 !text-[12px]"
                :placeholder="newHazardDraft.kind === 'flood' ? 'VD: Ngập 30cm' : 'VD: Tắc +20p'"
              >
              <div class="flex items-center gap-1.5">
                <span class="text-[11px] text-slate-600 whitespace-nowrap">{{ bi('Chậm (phút):', '遅延(分):', 'Delay (m):') }}</span>
                <input
                  v-model.number="newHazardDraft.delayMin"
                  type="number"
                  min="1"
                  max="180"
                  class="input !h-8 !text-[12px]"
                >
              </div>
            </div>
            <textarea
              v-model="newHazardDraft.detail"
              rows="2"
              class="input !text-[12px] !py-1.5"
              :placeholder="bi('Hướng dẫn cho tài xế (VD: Xe 4 chỗ gầm thấp tránh đi làn gom)...', '運転手への注意事項...', 'Guidance note for drivers...')"
            />
            <div class="flex justify-end gap-2 pt-1">
              <button type="button" class="btn btn-sm" @click="newHazardDraft.open = false">
                {{ bi('Hủy', 'キャンセル', 'Cancel') }}
              </button>
              <button type="button" class="btn btn-sm btn-primary" @click="saveNewCustomHazard">
                {{ bi('Lưu ghim lên Map', 'マップに保存', 'Save Pin') }}
              </button>
            </div>
          </div>
        </div>

        <!-- Bottom Legend + Road Engine Attribution Overlay -->
        <div class="absolute left-2.5 right-2.5 bottom-2.5 z-20 flex flex-wrap items-center justify-between gap-2 pointer-events-none">
          <div class="flex flex-wrap items-center gap-2 px-3 py-1.5 rounded-lg bg-slate-900/90 text-white text-[10.5px] font-semibold shadow-md">
            <span>🔵 {{ bi('Đang chạy', '乗車中', 'Onboard') }}</span>
            <span>· 🟣 {{ bi('Đang đón', '迎車中', 'Pickup') }}</span>
            <span>· 🟠 {{ bi('Quá hạn', '超過未完', 'Overdue') }}</span>
            <span>· <b class="text-red-300">━━ 🚦 {{ bi('Đoạn ùn tắc', '渋滞区間', 'Traffic Jam') }}</b></span>
            <span>· <b class="text-sky-300">┅┅ 🌊 {{ bi('Đoạn ngập nước', '冠水区間', 'Flooded Rd') }}</b></span>
          </div>
          <div class="px-2 py-0.5 rounded bg-white/90 text-[10px] font-semibold text-slate-700 shadow-xs">
            © OpenStreetMap · OSRM / Valhalla Street Routing
          </div>
        </div>
      </div>

      <!-- RIGHT COLUMN: Paginated Vehicle Selection Panel + Active Road & Hazard Inspector -->
      <div
        :class="[
          'flex flex-col border border-slate-200 rounded-xl bg-slate-50/80 overflow-hidden order-2',
          isFullscreen ? 'h-full min-h-0' : 'h-[650px]'
        ]"
        data-testid="panel_right_vehicle_selector"
      >
        <!-- RIGHT PART A: Paginated Vehicle Selection Header & Page Size -->
        <div class="px-3.5 py-2.5 bg-slate-900 text-white flex items-center justify-between gap-2 shrink-0">
          <div class="min-w-0">
            <div class="text-[12px] font-extrabold tracking-wide flex items-center gap-1.5">
              <span>🚘 {{ bi('CHỌN XE ĐỘI XE', '車両リスト（ページ切替）', 'SELECT FLEET VEHICLE') }}</span>
              <span class="px-1.5 py-0.2 rounded-full bg-white/15 text-[11px]">{{ vehicles.length }}</span>
            </div>
            <div class="text-[10.5px] text-slate-300">
              {{ bi('Chọn xe để xem đường bộ thực tế & cảnh báo tắc/ngập', '車両を選択して実道路ルートと渋滞・冠水を確認', 'Click a vehicle to inspect street route & flood/jam notes') }}
            </div>
          </div>
          <select
            v-model.number="fleetPageSize"
            class="bg-slate-800 text-white border border-slate-700 rounded-lg px-2 py-1 text-[11px] font-bold cursor-pointer focus:outline-none"
            data-testid="sel_fleet_page_size"
            @change="fleetPage = 1"
          >
            <option :value="5">5 {{ bi('xe/trang', '台/頁', '/page') }}</option>
            <option :value="6">6 {{ bi('xe/trang', '台/頁', '/page') }}</option>
            <option :value="8">8 {{ bi('xe/trang', '台/頁', '/page') }}</option>
            <option :value="10">10 {{ bi('xe/trang', '台/頁', '/page') }}</option>
          </select>
        </div>

        <!-- RIGHT PART B: Paginated Vehicle List -->
        <div class="flex-1 min-h-[180px] overflow-y-auto divide-y divide-slate-200/80 bg-white">
          <div v-if="!pagedVehicles.length" class="p-6 text-center text-[12.5px] text-slate-400">
            {{ bi('Không có xe phù hợp bộ lọc hiện tại.', '該当する車両がありません。', 'No vehicles match current filter.') }}
          </div>
          <button
            v-for="v in pagedVehicles"
            :key="v.vehicle_id"
            type="button"
            class="w-full text-left px-3.5 py-2 hover:bg-slate-50 transition flex items-start justify-between gap-2 cursor-pointer"
            :class="selectedVehicleId === v.vehicle_id ? 'bg-blue-50/85 border-l-4 border-l-[#2563EB]' : ''"
            :data-testid="`roster_veh_${v.vehicle_id}`"
            @click="focusVehicle(v, true, false)"
          >
            <div class="min-w-0 flex-1">
              <div class="flex items-center gap-1.5 flex-wrap">
                <span class="font-extrabold text-[12.5px] text-slate-900">{{ stateIcon(v.fleet_state) }} {{ v.plate_no }}</span>
                <span class="text-[11px] text-slate-500 font-semibold">· {{ v.branch }}</span>
                <span v-if="v.speed_kmh > 0" class="text-[10.5px] font-bold text-blue-700">{{ Math.round(v.speed_kmh) }} km/h</span>
                <span
                  v-if="vehicleHazardBadgeCount(v) > 0"
                  class="px-1.5 py-0.2 rounded bg-red-50 text-red-700 border border-red-200 text-[10px] font-extrabold"
                >
                  ⚠️ {{ vehicleHazardBadgeCount(v) }} {{ bi('cảnh báo đường', '道路注意', 'alert(s)') }}
                </span>
              </div>
              <div class="text-[11.5px] text-slate-600 truncate mt-0.5">
                {{ v.model_name }} ({{ v.seats }}c) · 👤 {{ v.driver_name || bi('Xe dự phòng', '予備車', 'Spare') }}
              </div>
              <div class="text-[11px] text-slate-500 truncate mt-0.5">
                📍 {{ vehicleLiveStreetLabel(v) }}
              </div>
            </div>
            <span class="badge shrink-0 text-[10.5px]" :class="stateBadgeTone(v.fleet_state)">
              {{ stateShortLabel(v.fleet_state) }}
            </span>
          </button>
        </div>

        <!-- RIGHT PART C: Dedicated Pagination Bar for Vehicle Selection -->
        <div
          class="px-3 py-2 bg-slate-100 border-y border-slate-200 flex items-center justify-between gap-2 shrink-0"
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
              class="min-w-[27px] h-7 px-1.5 rounded-md border text-[11.5px] font-extrabold cursor-pointer transition"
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

        <!-- RIGHT PART D: Selected Vehicle Telemetry, Real Road Route & Traffic/Flood Advisories -->
        <div
          v-if="selectedVehicle"
          class="p-3 bg-white max-h-[305px] overflow-y-auto shrink-0 space-y-2"
          data-testid="card_selected_vehicle_inspector"
        >
          <div class="flex items-start justify-between gap-2">
            <div>
              <div class="flex items-center gap-1.5 flex-wrap">
                <span class="text-[14px] font-extrabold text-slate-900">🚘 {{ selectedVehicle.plate_no }}</span>
                <span class="badge" :class="stateBadgeTone(selectedVehicle.fleet_state)">
                  {{ stateIcon(selectedVehicle.fleet_state) }} {{ stateLabel(selectedVehicle.fleet_state) }}
                </span>
              </div>
              <div class="text-[11.5px] text-slate-600 font-medium mt-0.5">
                {{ selectedVehicle.model_name }} · 👤 {{ selectedVehicle.driver_name || bi('Chưa gán TX', '未割当', 'Unpaired') }}
                <span v-if="selectedVehicle.driver_phone"> · 📞 {{ selectedVehicle.driver_phone }}</span>
              </div>
            </div>
            <div class="text-right shrink-0">
              <div class="px-2 py-0.5 rounded-md bg-slate-100 text-slate-800 text-[11px] font-extrabold">
                {{ selectedVehicle.speed_kmh > 0 ? `${Math.round(selectedVehicle.speed_kmh)} km/h` : bi('Đang đỗ', '停車中', 'Parked') }}
              </div>
              <div class="text-[10px] text-slate-500 mt-0.5">
                {{ selectedVehicle.today_gps_km.toFixed(1) }}/{{ selectedVehicle.daily_limit_km }} km
              </div>
            </div>
          </div>

          <!-- Active / Overdue Trip Real Street Routing & Traffic/Flood Notes -->
          <div
            v-if="selectedVehicle.active_booking"
            class="p-2.5 rounded-lg border text-[11.5px] space-y-1.5"
            :class="selectedVehicle.active_booking.is_overdue ? 'bg-amber-50 border-amber-300' : 'bg-blue-50/55 border-blue-200'"
          >
            <div class="flex items-center justify-between gap-1 font-bold text-slate-900">
              <span class="truncate">{{ selectedVehicle.active_booking.booking_no }} · {{ selectedVehicle.active_booking.passenger }}</span>
              <span class="text-[10.5px] px-1.5 py-0.5 rounded bg-white border border-slate-200 shrink-0">
                {{ selectedVehicle.active_booking.start_time }}–{{ selectedVehicle.active_booking.end_time }}
              </span>
            </div>

            <!-- Real Street Route Metrics & Dual Route Switcher (Primary vs Bypass) -->
            <div v-if="selectedResolvedRoute" class="text-[11px] text-slate-700 bg-white/90 rounded-md p-2 border border-slate-200/90 space-y-1">
              <div class="flex items-center justify-between gap-1 font-extrabold text-blue-900">
                <span>
                  🛣️ {{ bi('Đường bộ thực tế:', '実道路ルート:', 'Street Route:') }}
                  {{ activeRouteDistanceKm }} km · ~{{ activeRouteTotalEtaMin }} {{ bi('phút', '分', 'min') }}
                </span>
                <span class="text-[10px] px-1.5 py-0.2 rounded bg-blue-100 text-blue-800">
                  {{ selectedResolvedRoute.engine }}
                </span>
              </div>
              <div v-if="activeRouteViaSummary" class="text-[10.5px] text-slate-600">
                {{ bi('Qua trục đường:', '経由道路:', 'Via roads:') }} <b>{{ activeRouteViaSummary }}</b>
              </div>

              <!-- 2 Road Options Switcher when Alternative Bypass Route is Available -->
              <div v-if="selectedResolvedRoute.altPoints.length >= 3" class="grid grid-cols-2 gap-1.5 pt-1">
                <button
                  type="button"
                  class="px-2 py-1 rounded border text-left text-[10.5px] font-bold cursor-pointer"
                  :class="!useAltRoadOption ? 'bg-blue-600 text-white border-blue-600' : 'bg-slate-50 text-slate-700 border-slate-200'"
                  @click="useAltRoadOption = false"
                >
                  ⚡ {{ bi('Tuyến 1', 'ルート1', 'Route 1') }} · {{ selectedResolvedRoute.distanceKm }}km (~{{ selectedResolvedRoute.durationMin }}p)
                </button>
                <button
                  type="button"
                  class="px-2 py-1 rounded border text-left text-[10.5px] font-bold cursor-pointer"
                  :class="useAltRoadOption ? 'bg-emerald-700 text-white border-emerald-700' : 'bg-slate-50 text-slate-700 border-slate-200'"
                  @click="useAltRoadOption = true"
                >
                  🔀 {{ bi('Tuyến 2 (Tránh tắc)', '迂回ルート2', 'Bypass 2') }} · {{ selectedResolvedRoute.altDistanceKm }}km (~{{ selectedResolvedRoute.altDurationMin }}p)
                </button>
              </div>
            </div>

            <!-- Automatic Traffic Congestion & Flooding Notes along This Vehicle's Road -->
            <div v-if="selectedRouteHazardAnalysis.matchedHazards.length" class="space-y-1">
              <div class="text-[10.5px] font-extrabold text-red-800">
                ⚠️ {{ bi(
                  `Ghi chú giao thông & điểm ngập trên lộ trình (+${selectedRouteHazardAnalysis.totalExtraDelayMin} phút):`,
                  `ルート上の渋滞・冠水注意（+${selectedRouteHazardAnalysis.totalExtraDelayMin}分）:`,
                  `Traffic & flood advisories on route (+${selectedRouteHazardAnalysis.totalExtraDelayMin}m):`
                ) }}
              </div>
              <button
                v-for="hz in selectedRouteHazardAnalysis.matchedHazards"
                :key="`veh_hz_${hz.id}`"
                type="button"
                class="w-full text-left p-1.5 rounded-md border bg-white hover:bg-slate-50 transition cursor-pointer flex items-start gap-1.5"
                :class="hz.kind === 'flood' ? 'border-sky-300' : hz.kind === 'congestion' ? 'border-red-300' : 'border-amber-300'"
                @click="selectHazardPin(hz, true)"
              >
                <span class="px-1.5 py-0.2 rounded text-[10px] font-extrabold text-white shrink-0" :class="hazardBadgePillClass(hz.kind)">
                  {{ tri(hz, 'badge') }}
                </span>
                <div class="min-w-0 text-[10.5px] leading-snug">
                  <div class="font-bold text-slate-900 truncate">{{ tri(hz, 'road') }}</div>
                  <div class="text-slate-600 line-clamp-2">{{ tri(hz, 'detail') }}</div>
                </div>
              </button>
            </div>
            <div v-else class="px-2 py-1 rounded bg-emerald-50 border border-emerald-200 text-emerald-800 text-[10.5px] font-bold">
              ✅ {{ bi('Đường bộ thông thoáng · Không đi qua điểm ngập hay ùn tắc', 'ルート順調 · 渋滞・冠水ポイントなし', 'Clear road route · No congestion or flooding zones') }}
            </div>

            <div v-if="selectedVehicle.active_booking.is_overdue" class="font-bold text-amber-800 text-[11px]">
              ⏰ {{ overdueKindLabel(selectedVehicle.active_booking.overdue_kind, selectedVehicle.active_booking.end_date) }}
            </div>

            <!-- Action Buttons for Active / Overdue Trip -->
            <div class="pt-1 flex flex-wrap gap-1.5">
              <template v-if="selectedVehicle.active_booking.is_overdue">
                <button
                  type="button"
                  class="btn btn-sm btn-primary !h-7 !text-[11px] !min-w-[114px]"
                  @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'COMPLETE', km: selectedVehicle.active_booking.gps_service_km })"
                >
                  <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Chốt hoàn thành', '完了確定', 'Force Complete') }}</span>
                </button>
                <button
                  type="button"
                  class="btn btn-sm btn-danger !h-7 !text-[11px] !min-w-[108px]"
                  @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'NO_SHOW_CANCEL' })"
                >
                  <XCircle class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Hủy (Chưa đón)', '未乗車取消', 'Cancel No-Show') }}</span>
                </button>
                <button
                  type="button"
                  class="btn btn-sm !h-7 !text-[11px] !min-w-[98px]"
                  @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'EXTEND_DATE' })"
                >
                  <CalendarClock class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Gia hạn ngày', '日付延長', 'Extend Date') }}</span>
                </button>
              </template>
              <template v-else>
                <button
                  type="button"
                  class="btn btn-sm !h-7 !text-[11px] !min-w-[102px]"
                  @click="emit('editBooking', selectedVehicle.active_booking.booking_id)"
                >
                  <span>✏️ {{ bi('Sửa lịch chạy', '配車編集', 'Edit Trip') }}</span>
                </button>
                <button
                  type="button"
                  class="btn btn-sm !h-7 !text-[11px] !min-w-[98px]"
                  @click="fitSelectedVehicleRoute"
                >
                  <span>🛣️ {{ bi('Xem trọn tuyến', 'ルート全体', 'Fit Route') }}</span>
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
            </div>
          </div>

          <!-- Maintenance or Idle Dispatch Quick Action -->
          <div v-else-if="selectedVehicle.maint_type" class="p-2 rounded-lg bg-red-50 border border-red-200 text-[11.5px] text-red-800 font-semibold">
            🔧 {{ selectedVehicle.maint_type }} ({{ bi('đến', '〜', 'until') }} {{ selectedVehicle.maint_to_date }}) · {{ selectedVehicle.maint_note }}
          </div>
          <div v-else class="flex items-center justify-between gap-2 pt-1">
            <span v-if="selectedVehicle.idle_days >= 5" class="text-[11px] font-bold text-amber-700">
              ⚠️ {{ bi(`Đỗ liên tục ${selectedVehicle.idle_days} ngày (cần nổ máy)`, `${selectedVehicle.idle_days}日間連続待機`, `Idle ${selectedVehicle.idle_days}d`) }}
            </span>
            <span v-else class="text-[11px] text-emerald-700 font-semibold">
              🟢 {{ bi('Xe sẵn sàng nhận lệnh điều phối', '即時配車可能', 'Ready for dispatch') }}
            </span>
            <button
              type="button"
              class="btn btn-sm btn-primary !h-7 !text-[11px] !min-w-[115px]"
              @click="emit('dispatchVehicle', { vehicleId: selectedVehicle.vehicle_id, driverId: selectedVehicle.driver_on_leave ? '' : (selectedVehicle.driver_id || '') })"
            >
              <span>＋ {{ bi('Điều xe ngay', 'この車で配車', 'Dispatch Now') }}</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import { AlertTriangle, CalendarClock, CheckCircle2, ClockAlert, Maximize2, Minimize2, RefreshCw, X, XCircle } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import {
  DEFAULT_ROAD_HAZARDS,
  analyzeRouteHazards,
  computeVehicleRoadProgress,
  fetchRealRoadRoute,
  interpolateAlongRoadPolyline,
  loadCustomRoadHazards,
  routeCacheKey,
  saveCustomRoadHazards,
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
const viewportW = ref(840)
const viewportH = ref(650)
const centerLat = ref(21.052)
const centerLng = ref(105.825)
const zoom = ref(11)
const selectedVehicleId = ref('')
const showAllRoutes = ref(true)
const showTrafficHazards = ref(true)
const isFullscreen = ref(false)
const useAltRoadOption = ref(false)

// Pagination state for Right-Hand Vehicle Selector
const fleetPage = ref(1)
const fleetPageSize = ref(6)

// Real Street-Level Road Geometries Map (keyed by routeCacheKey)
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

// Web Mercator projection helpers (256px standard OSM slippy tiles)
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

function kmToPixelsAtLat(km: number, lat: number): number {
  const metersPerPixel = (156543.03392 * Math.cos((lat * Math.PI) / 180)) / Math.pow(2, zoom.value)
  return Math.max(14, Math.min(180, (km * 1000) / Math.max(0.1, metersPerPixel)))
}

function inViewport(x: number, y: number, pad = 40): boolean {
  return x >= -pad && x <= viewportW.value + pad && y >= -pad && y <= viewportH.value + pad
}

// Pagination Computeds for Right-Hand Vehicle Selection List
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

const visibleTiles = computed(() => {
  const z = zoom.value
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
        key: `osm_${z}_${tx}_${ty}`,
        url: `https://tile.openstreetmap.org/${z}/${wrappedTx}/${ty}.png`,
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
  if (!props.vehicles.length) return null
  return props.vehicles.find(v => v.vehicle_id === selectedVehicleId.value) || props.vehicles[0] || null
})

function getRoadPointsForBooking(bk: FleetActiveTripDto, allowAlt = false): Array<[number, number]> {
  const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
  const resolved = resolvedRoadRoutes[key]
  if (resolved) {
    if (allowAlt && useAltRoadOption.value && resolved.altPoints.length >= 3) {
      return resolved.altPoints
    }
    if (resolved.points.length >= 2) return resolved.points
  }
  return bk.route_polyline
}

/**
 * Returns a vehicle's real street-snapped coordinates when it has an active route,
 * preventing markers from floating off-road while moving!
 */
function getSnappedVehicleLatLng(v: FleetVehicleMapItem): { lat: number, lng: number, splitIndex: number } {
  const bk = v.active_booking
  if (!bk) return { lat: v.lat, lng: v.lng, splitIndex: 0 }
  const isSelected = selectedVehicle.value?.vehicle_id === v.vehicle_id
  const pts = getRoadPointsForBooking(bk, isSelected)
  if (pts.length >= 3) {
    const ratio = computeVehicleRoadProgress(v.vehicle_id, v.fleet_state, bk.trip_step)
    return interpolateAlongRoadPolyline(pts, ratio)
  }
  return { lat: v.lat, lng: v.lng, splitIndex: 0 }
}

const selectedResolvedRoute = computed<RealRoadRouteResult | null>(() => {
  const bk = selectedVehicle.value?.active_booking
  if (!bk) return null
  const key = routeCacheKey(bk.pickup_lat, bk.pickup_lng, bk.dropoff_lat, bk.dropoff_lng)
  return resolvedRoadRoutes[key] || null
})

const activeSelectedRoadPoints = computed<Array<[number, number]>>(() => {
  const bk = selectedVehicle.value?.active_booking
  if (!bk) return []
  return getRoadPointsForBooking(bk, true)
})

const selectedRouteHazardAnalysis = computed(() => {
  return analyzeRouteHazards(activeSelectedRoadPoints.value, allHazards.value)
})

const activeRouteDistanceKm = computed(() => {
  const r = selectedResolvedRoute.value
  if (!r) return selectedVehicle.value?.active_booking?.gps_service_km || 0
  return useAltRoadOption.value && r.altDistanceKm > 0 ? r.altDistanceKm : r.distanceKm
})

const activeRouteTotalEtaMin = computed(() => {
  const r = selectedResolvedRoute.value
  const base = r
    ? (useAltRoadOption.value && r.altDurationMin > 0 ? r.altDurationMin : r.durationMin)
    : 20
  return base + selectedRouteHazardAnalysis.value.totalExtraDelayMin
})

const activeRouteViaSummary = computed(() => {
  const r = selectedResolvedRoute.value
  if (!r) return ''
  return useAltRoadOption.value && r.altViaSummary ? r.altViaSummary : r.viaSummary
})

const projectedMarkers = computed(() => {
  return props.vehicles
    .map((veh) => {
      const snapped = getSnappedVehicleLatLng(veh)
      const p = projectLatLng(snapped.lat, snapped.lng)
      return { veh, x: p.x, y: p.y }
    })
    .filter(m => inViewport(m.x, m.y))
})

const projectedHazards = computed(() => {
  return allHazards.value
    .map((hazard) => {
      const p = projectLatLng(hazard.lat, hazard.lng)
      return {
        hazard,
        x: p.x,
        y: p.y,
        radiusPx: kmToPixelsAtLat(hazard.radiusKm, hazard.lat)
      }
    })
    .filter(h => inViewport(h.x, h.y, 120))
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
      const pts = getRoadPointsForBooking(v.active_booking, false)
      // Only draw background route once street geometry is resolved (or in offline Fallback) so no crow-flies flicker appears
      const key = routeCacheKey(
        v.active_booking.pickup_lat,
        v.active_booking.pickup_lng,
        v.active_booking.dropoff_lat,
        v.active_booking.dropoff_lng
      )
      return Boolean(resolvedRoadRoutes[key]) && pts.length >= 2
    })
    .map((v) => {
      const pts = getRoadPointsForBooking(v.active_booking!, false)
      const color = v.fleet_state === 'overdue' ? '#D97706' : v.fleet_state === 'pickup' ? '#7C3AED' : '#3B82F6'
      return { id: v.vehicle_id, pointsAttr: pointsToSvgAttr(pts), color }
    })
})

const inactiveAltRouteSvg = computed(() => {
  const r = selectedResolvedRoute.value
  if (!r || r.altPoints.length < 3) return null
  const inactivePts = useAltRoadOption.value ? r.points : r.altPoints
  return {
    pointsAttr: pointsToSvgAttr(inactivePts)
  }
})

const selectedRoadSvg = computed(() => {
  const veh = selectedVehicle.value
  const bk = veh?.active_booking
  if (!veh || !bk) return null
  const pts = activeSelectedRoadPoints.value
  if (pts.length < 2) return null

  const snapped = getSnappedVehicleLatLng(veh)
  const split = Math.max(0, Math.min(pts.length - 1, snapped.splitIndex))
  const traveledPts: Array<[number, number]> = split >= 1
    ? [...pts.slice(0, split + 1), [snapped.lat, snapped.lng]]
    : []
  const aheadPts: Array<[number, number]> = split < pts.length - 1
    ? [[snapped.lat, snapped.lng], ...pts.slice(split + 1)]
    : pts

  const st = veh.fleet_state || 'on_trip'
  const color = st === 'overdue' ? '#D97706' : st === 'pickup' ? '#7C3AED' : st === 'completed_today' ? '#0D9488' : '#2563EB'
  return {
    fullPointsAttr: pointsToSvgAttr(pts),
    traveledPointsAttr: traveledPts.length >= 2 ? pointsToSvgAttr(traveledPts) : '',
    aheadPointsAttr: pointsToSvgAttr(aheadPts.length >= 2 ? aheadPts : pts),
    color,
    dashed: st === 'waiting' || st === 'overdue'
  }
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
  const pts = getRoadPointsForBooking(bk, false)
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
  // 1. Prioritize currently selected vehicle first so its road route snaps immediately
  const sel = list.find(v => v.vehicle_id === selectedVehicleId.value) || list[0]
  if (sel?.active_booking) {
    await ensureVehicleRoadGeometry(sel)
  }

  // 2. Resolve remaining unique active corridors in small parallel batches of 3
  const queue = list.filter(v => v.active_booking && v.vehicle_id !== sel?.vehicle_id)
  const batchSize = 3
  for (let i = 0; i < queue.length; i += batchSize) {
    const slice = queue.slice(i, i + batchSize)
    await Promise.all(slice.map(v => ensureVehicleRoadGeometry(v)))
  }
}

const filterChips = computed(() => {
  const s = props.summary
  return [
    {
      key: '',
      icon: '🗺️',
      label: bi('Tất cả đội xe', '全車両', 'All Fleet'),
      count: s.total_vehicles,
      activeCls: 'bg-slate-900 text-white border-slate-900'
    },
    {
      key: 'moving',
      icon: '🔵',
      label: bi('Đang chạy / Đang đón', '運行中・迎車中', 'On Trip / Pickup'),
      count: s.on_trip_count + s.pickup_count,
      activeCls: 'bg-blue-600 text-white border-blue-600'
    },
    {
      key: 'waiting',
      icon: '🟢',
      label: bi('Chờ ca / Đã xong ca', '待機・運行完了', 'Scheduled / Done'),
      count: s.waiting_count + s.completed_today_count,
      activeCls: 'bg-emerald-600 text-white border-emerald-600'
    },
    {
      key: 'idle',
      icon: '⚪',
      label: bi('Xe rảnh sẵn sàng', '空き・臨時配車可', 'Idle / Available'),
      count: s.idle_count + s.monthly_off_count,
      activeCls: 'bg-teal-700 text-white border-teal-700'
    },
    {
      key: 'overdue',
      icon: '🟠',
      label: bi('Quá hạn / Cần đổi xe', '未完了超過・代替要', 'Overdue / Needs Sub'),
      count: s.overdue_count + s.need_sub_count,
      activeCls: 'bg-amber-600 text-white border-amber-600'
    },
    {
      key: 'maintenance',
      icon: '🔴',
      label: bi('Bảo dưỡng / Đăng kiểm', '整備・車検中', 'Maintenance'),
      count: s.maintenance_count,
      activeCls: 'bg-red-600 text-white border-red-600'
    }
  ]
})

function selectStateFilter(key: string): void {
  fleetPage.value = 1
  emit('updateStateFilter', key)
}

function setZoom(next: number): void {
  zoom.value = Math.max(7, Math.min(17, next))
}

function jumpRegion(lat: number, lng: number, z: number): void {
  centerLat.value = lat
  centerLng.value = lng
  zoom.value = z
}

function fitBoundsPoints(pts: Array<[number, number]>, maxAllowedZoom = 14): void {
  if (!pts.length) return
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
  const usableW = Math.max(180, viewportW.value - 115)
  const usableH = Math.max(160, viewportH.value - 115)
  let bestZ = 8
  for (let z = maxAllowedZoom; z >= 8; z--) {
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
  if (!props.vehicles.length) {
    jumpRegion(21.052, 105.825, 11)
    return
  }
  const pts: Array<[number, number]> = []
  for (const v of props.vehicles) {
    const s = getSnappedVehicleLatLng(v)
    pts.push([s.lat, s.lng])
  }
  fitBoundsPoints(pts, 13)
}

function fitSelectedVehicleRoute(): void {
  const v = selectedVehicle.value
  if (!v) return
  if (v.active_booking) {
    const pts = activeSelectedRoadPoints.value
    if (pts.length >= 2) {
      fitBoundsPoints(pts, 14)
      return
    }
  }
  const s = getSnappedVehicleLatLng(v)
  jumpRegion(s.lat, s.lng, 14)
}

function focusVehicle(v: FleetVehicleMapItem, zoomToRoute: boolean, syncPaginationPage: boolean): void {
  selectedVehicleId.value = v.vehicle_id
  useAltRoadOption.value = false
  if (syncPaginationPage) {
    const idx = props.vehicles.findIndex(x => x.vehicle_id === v.vehicle_id)
    if (idx >= 0) {
      fleetPage.value = Math.floor(idx / fleetPageSize.value) + 1
    }
  }
  void ensureVehicleRoadGeometry(v).then(() => {
    if (zoomToRoute) {
      if (v.active_booking) {
        fitSelectedVehicleRoute()
      } else {
        const s = getSnappedVehicleLatLng(v)
        centerLat.value = s.lat
        centerLng.value = s.lng
        if (zoom.value < 13) zoom.value = 13
      }
    }
  })
}

function selectHazardPin(hz: RoadHazardZone, panTo = false): void {
  activeHazardPopup.value = hz
  showTrafficHazards.value = true
  if (panTo) {
    centerLat.value = hz.lat
    centerLng.value = hz.lng
    if (zoom.value < 13) zoom.value = 13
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
  if (!addingHazardPinMode.value || dragMovedPx > 6) return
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
    ? `Ngập ~25cm`
    : `Chậm +${newHazardDraft.delayMin}p`
  const badgeTxt = `${icon} ${newHazardDraft.badge.trim() || defaultBadge}`
  const detailTxt = newHazardDraft.detail.trim() || bi(
    'Điều phối viên ghim cảnh báo trực tiếp — Tài xế chú ý quan sát và giảm tốc độ.',
    '配車担当によるリアルタイム注意メモ — 減速して安全走行してください。',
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
    else if (isFullscreen.value) isFullscreen.value = false
  }
}

watch(
  () => props.vehicles,
  (list) => {
    if (fleetPage.value > Math.max(1, Math.ceil(list.length / fleetPageSize.value))) {
      fleetPage.value = 1
    }
    if (list.length && !list.some(v => v.vehicle_id === selectedVehicleId.value)) {
      const activeFirst = list.find(v => v.fleet_state === 'on_trip' || v.fleet_state === 'overdue' || v.fleet_state === 'pickup')
      const target = (activeFirst || list[0])!
      selectedVehicleId.value = target.vehicle_id
      const idx = list.findIndex(x => x.vehicle_id === target.vehicle_id)
      if (idx >= 0) fleetPage.value = Math.floor(idx / fleetPageSize.value) + 1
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
  }
  fitAllVehicles()
  void hydrateAllActiveFleetRoadRoutes(props.vehicles)
})

onBeforeUnmount(() => {
  resizeObs?.disconnect()
  if (typeof window !== 'undefined') {
    window.removeEventListener('keydown', onKeyDown)
  }
})

function hazardStrokeHex(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return '#0284C7'
    case 'roadwork': return '#D97706'
    default: return '#DC2626'
  }
}

function hazardFillRgba(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return 'rgba(2, 132, 199, 0.16)'
    case 'roadwork': return 'rgba(217, 119, 6, 0.15)'
    default: return 'rgba(220, 38, 38, 0.15)'
  }
}

function hazardBadgePillClass(kind: HazardKind): string {
  switch (kind) {
    case 'flood': return 'bg-sky-600 text-white'
    case 'roadwork': return 'bg-amber-600 text-white'
    default: return 'bg-red-600 text-white'
  }
}

function stateIcon(st: string): string {
  switch (st) {
    case 'on_trip': return '🔵'
    case 'pickup': return '🟣'
    case 'overdue': return '🟠'
    case 'need_sub': return '🟡'
    case 'waiting': return '🟢'
    case 'completed_today': return '✅'
    case 'monthly_off': return '🏖️'
    case 'maintenance': return '🔴'
    default: return '⚪'
  }
}

function markerPillClass(st: string): string {
  switch (st) {
    case 'on_trip': return 'bg-blue-700 text-white'
    case 'pickup': return 'bg-violet-700 text-white'
    case 'overdue': return 'bg-amber-600 text-white'
    case 'need_sub': return 'bg-yellow-600 text-white'
    case 'waiting': return 'bg-emerald-700 text-white'
    case 'completed_today': return 'bg-teal-700 text-white'
    case 'monthly_off': return 'bg-cyan-700 text-white'
    case 'maintenance': return 'bg-red-700 text-white'
    default: return 'bg-slate-700 text-white'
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
    return `https://www.google.com/maps/dir/?api=1&origin=${bk.pickup_lat},${bk.pickup_lng}&destination=${bk.dropoff_lat},${bk.dropoff_lng}&travelmode=driving`
  }
  const s = getSnappedVehicleLatLng(v)
  return `https://www.google.com/maps/?q=${s.lat},${s.lng}`
}
</script>
