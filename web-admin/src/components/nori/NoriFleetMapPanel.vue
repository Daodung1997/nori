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

    <!-- 1. Fleet Operational Summary Filter Chips + Controls -->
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
        <label class="inline-flex items-center gap-1.5 text-[12px] font-semibold text-slate-600 cursor-pointer select-none px-2.5 py-1 rounded-lg bg-slate-50 border border-slate-200">
          <input v-model="showAllRoutes" type="checkbox" class="accent-[#2563EB]">
          <span>{{ bi('Hiện mọi lộ trình đang chạy', '全運行ルートを表示', 'Show all active routes') }}</span>
        </label>

        <button
          v-if="overdueCount > 0"
          type="button"
          class="btn btn-sm btn-warn !min-w-[165px]"
          data-testid="btn_open_eod_from_map"
          @click="emit('openOverdueModal')"
        >
          <ClockAlert class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi(`Xử lý ca quá hạn (${overdueCount})`, `未完了超過を処理 (${overdueCount})`, `Resolve Overdue (${overdueCount})`) }}</span>
        </button>

        <button
          type="button"
          class="btn btn-sm !min-w-[110px]"
          data-testid="btn_refresh_fleet_map"
          :disabled="loading"
          @click="emit('refresh')"
        >
          <RefreshCw class="w-3.5 h-3.5 shrink-0" :class="{ 'animate-spin': loading }" />
          <span>{{ bi('Làm mới GPS', 'GPS更新', 'Refresh GPS') }}</span>
        </button>

        <button
          type="button"
          class="btn btn-sm btn-primary !min-w-[125px]"
          data-testid="btn_toggle_fleet_fullscreen"
          @click="toggleFullscreen"
        >
          <Minimize2 v-if="isFullscreen" class="w-3.5 h-3.5 shrink-0" />
          <Maximize2 v-else class="w-3.5 h-3.5 shrink-0" />
          <span>{{ isFullscreen ? bi('Thu nhỏ Map', '全画面を閉じる', 'Exit Fullscreen') : bi('Toàn màn hình', '全画面マップ', 'Fullscreen Map') }}</span>
        </button>
      </div>
    </div>

    <!-- 2. Split Command Center: Interactive Slippy OSM Map + Live Vehicle Telemetry Roster -->
    <div
      :class="[
        'grid gap-3.5 pt-3',
        isFullscreen
          ? 'flex-1 min-h-0 px-4 pb-4 grid-cols-1 lg:grid-cols-[1fr_390px]'
          : 'grid-cols-1 xl:grid-cols-[1fr_380px]'
      ]"
    >
      <!-- LEFT: Interactive Slippy OpenStreetMap Viewport (Strictly Clipped) -->
      <div
        ref="mapBoxRef"
        :class="[
          'relative w-full rounded-xl border border-slate-200 bg-[#E6EEF6] overflow-hidden select-none shadow-inner',
          isFullscreen ? 'h-full min-h-[460px]' : 'h-[540px]'
        ]"
        data-testid="canvas_fleet_osm_map"
        @pointerdown="onPointerDown"
        @pointermove="onPointerMove"
        @pointerup="onPointerUp"
        @pointercancel="onPointerUp"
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

        <!-- SVG Active Route Corridors (Strictly Clipped to Map SVG Box) -->
        <svg
          class="absolute inset-0 w-full h-full pointer-events-none overflow-hidden"
          :viewBox="`0 0 ${viewportW} ${viewportH}`"
        >
          <!-- Background active fleet routes -->
          <template v-if="showAllRoutes">
            <polyline
              v-for="bg in backgroundRoutePolylines"
              :key="`bg_poly_${bg.id}`"
              :points="bg.pointsAttr"
              fill="none"
              :stroke="bg.color"
              stroke-width="3"
              stroke-dasharray="6 5"
              stroke-linecap="round"
              stroke-linejoin="round"
              opacity="0.55"
            />
          </template>

          <!-- Highlighted Selected Vehicle Route -->
          <template v-if="selectedRouteSvg">
            <polyline
              :points="selectedRouteSvg.pointsAttr"
              fill="none"
              stroke="#FFFFFF"
              stroke-width="8"
              stroke-linecap="round"
              stroke-linejoin="round"
              opacity="0.92"
            />
            <polyline
              :points="selectedRouteSvg.pointsAttr"
              fill="none"
              :stroke="selectedRouteSvg.color"
              stroke-width="4.8"
              :stroke-dasharray="selectedRouteSvg.dashed ? '9 6' : undefined"
              stroke-linecap="round"
              stroke-linejoin="round"
            />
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

        <!-- Interactive Live Fleet Vehicle Markers -->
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
            @click.stop="focusVehicle(m.veh, false)"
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

        <!-- Top-Left Quick Region Jump Pills -->
        <div
          class="absolute top-2.5 left-2.5 z-30 flex flex-wrap gap-1.5 max-w-[78%]"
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
            @click="jumpRegion(21.175, 105.980, 10)"
          >
            🏭 {{ bi('Bắc Ninh · Vĩnh Phúc', 'バクニン・周辺工業団地', 'Northern IPs') }}
          </button>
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
            @click="setZoom(zoom + 1)"
          >
            ＋
          </button>
          <div class="h-px bg-slate-200" />
          <button
            type="button"
            class="w-8 h-8 flex items-center justify-center font-extrabold text-slate-800 hover:bg-slate-100 cursor-pointer"
            :title="bi('Thu nhỏ', '縮小', 'Zoom out')"
            @click="setZoom(zoom - 1)"
          >
            －
          </button>
          <div class="h-px bg-slate-200" />
          <button
            type="button"
            class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
            :title="bi('Căn toàn đội xe', '全体表示', 'Fit fleet')"
            @click="fitAllVehicles"
          >
            🎯
          </button>
          <div class="h-px bg-slate-200" />
          <button
            type="button"
            class="w-8 h-8 flex items-center justify-center text-slate-800 hover:bg-slate-100 cursor-pointer"
            :title="isFullscreen ? bi('Thoát toàn màn hình', '全画面を閉じる', 'Exit fullscreen') : bi('Toàn màn hình', '全画面表示', 'Fullscreen')"
            @click="toggleFullscreen"
          >
            <Minimize2 v-if="isFullscreen" class="w-3.5 h-3.5" />
            <Maximize2 v-else class="w-3.5 h-3.5" />
          </button>
        </div>

        <!-- Bottom Legend + Attribution Overlay -->
        <div class="absolute left-2.5 right-2.5 bottom-2.5 z-20 flex flex-wrap items-center justify-between gap-2 pointer-events-none">
          <div class="flex flex-wrap items-center gap-2 px-3 py-1.5 rounded-lg bg-slate-900/88 text-white text-[11px] font-semibold shadow-md">
            <span>🔵 {{ bi('Đang chở khách', '乗車中', 'Onboard') }}</span>
            <span>· 🟣 {{ bi('Đang đón', '迎車中', 'Pickup') }}</span>
            <span>· 🟢 {{ bi('Chờ/Xong ca', '待機/完了', 'Scheduled') }}</span>
            <span>· ⚪ {{ bi('Xe rảnh', '待機空き', 'Idle') }}</span>
            <span>· 🟠 {{ bi('Quá hạn', '超過未完', 'Overdue') }}</span>
            <span>· 🔴 {{ bi('Bảo dưỡng', '整備中', 'Maint.') }}</span>
          </div>
          <div class="px-2 py-0.5 rounded bg-white/85 text-[10px] font-semibold text-slate-600">
            © OpenStreetMap · NORI Fleet GPS
          </div>
        </div>
      </div>

      <!-- RIGHT: Selected Vehicle Telemetry Inspector + Scrollable Fleet List -->
      <div
        :class="[
          'flex flex-col border border-slate-200 rounded-xl bg-slate-50/70 overflow-hidden',
          isFullscreen ? 'h-full min-h-0' : 'h-[540px]'
        ]"
      >
        <!-- Selected Vehicle Live Detail Card -->
        <div v-if="selectedVehicle" class="p-3.5 bg-white border-b border-slate-200 shrink-0">
          <div class="flex items-start justify-between gap-2">
            <div>
              <div class="flex items-center gap-1.5 flex-wrap">
                <span class="text-[15px] font-extrabold text-slate-900">🚘 {{ selectedVehicle.plate_no }}</span>
                <span class="badge" :class="stateBadgeTone(selectedVehicle.fleet_state)">
                  {{ stateIcon(selectedVehicle.fleet_state) }} {{ stateLabel(selectedVehicle.fleet_state) }}
                </span>
              </div>
              <div class="text-[12px] text-slate-600 font-medium mt-0.5">
                {{ selectedVehicle.model_name }} · {{ selectedVehicle.seats }}{{ bi(' chỗ', '席', ' seats') }} (≥{{ selectedVehicle.min_license }}) · {{ selectedVehicle.branch }}
              </div>
            </div>
            <span class="px-2 py-0.5 rounded-md bg-slate-100 text-slate-700 text-[11px] font-bold whitespace-nowrap">
              {{ selectedVehicle.speed_kmh > 0 ? `${Math.round(selectedVehicle.speed_kmh)} km/h` : bi('Đang đỗ', '停車中', 'Parked') }}
            </span>
          </div>

          <div class="mt-2.5 text-[12px] text-slate-700 space-y-1">
            <div class="flex items-start gap-1.5">
              <span>📍</span>
              <span class="font-semibold">{{ tri(selectedVehicle, 'location') }}</span>
            </div>
            <div class="flex items-center justify-between text-[11.5px] text-slate-500">
              <span>👤 {{ selectedVehicle.driver_name || bi('Chưa gán tài xế cố định', '担当運転手なし', 'Unpaired Driver') }}</span>
              <span v-if="selectedVehicle.driver_phone">📞 {{ selectedVehicle.driver_phone }}</span>
            </div>
            <div class="flex items-center justify-between text-[11.5px] text-slate-500">
              <span>🧭 GPS: {{ selectedVehicle.lat.toFixed(4) }}, {{ selectedVehicle.lng.toFixed(4) }}</span>
              <span>ODO: {{ selectedVehicle.current_odo_km.toLocaleString('en-US') }} km</span>
            </div>
          </div>

          <!-- Km Meter -->
          <div class="mt-2.5">
            <div class="flex justify-between text-[11px] font-bold mb-1">
              <span class="text-slate-600">{{ bi('Quãng đường GPS trong ngày', '本日GPS走行距離', 'Today GPS Mileage') }}</span>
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

          <!-- Active or Overdue Trip Sub-card -->
          <div
            v-if="selectedVehicle.active_booking"
            class="mt-2.5 p-2.5 rounded-lg border text-[11.5px]"
            :class="selectedVehicle.active_booking.is_overdue ? 'bg-amber-50 border-amber-300' : 'bg-blue-50/60 border-blue-200'"
          >
            <div class="flex items-center justify-between gap-1 font-bold text-slate-900">
              <span>{{ selectedVehicle.active_booking.booking_no }} · {{ selectedVehicle.active_booking.passenger }}</span>
              <span class="text-[10.5px] px-1.5 py-0.5 rounded bg-white border border-slate-200">
                {{ selectedVehicle.active_booking.start_time }}–{{ selectedVehicle.active_booking.end_time }}
              </span>
            </div>
            <div class="text-slate-600 mt-0.5">
              {{ tri(selectedVehicle.active_booking, 'route') }}
            </div>
            <div v-if="selectedVehicle.active_booking.is_overdue" class="mt-1.5 font-bold text-amber-800">
              ⏰ {{ overdueKindLabel(selectedVehicle.active_booking.overdue_kind, selectedVehicle.active_booking.end_date) }}
            </div>

            <!-- Action Buttons for Active / Overdue Trip -->
            <div class="mt-2 flex flex-wrap gap-1.5">
              <template v-if="selectedVehicle.active_booking.is_overdue">
                <button
                  type="button"
                  class="btn btn-sm btn-primary !h-7 !text-[11px] !min-w-[118px]"
                  @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'COMPLETE', km: selectedVehicle.active_booking.gps_service_km })"
                >
                  <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Chốt hoàn thành', '完了確定', 'Force Complete') }}</span>
                </button>
                <button
                  type="button"
                  class="btn btn-sm btn-danger !h-7 !text-[11px] !min-w-[112px]"
                  @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'NO_SHOW_CANCEL' })"
                >
                  <XCircle class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Hủy (Chưa đón)', '未乗車取消', 'Cancel No-Show') }}</span>
                </button>
                <button
                  type="button"
                  class="btn btn-sm !h-7 !text-[11px] !min-w-[105px]"
                  @click="emit('resolveBooking', { id: selectedVehicle.active_booking.booking_id, action: 'EXTEND_DATE' })"
                >
                  <CalendarClock class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Gia hạn ngày', '日付延長', 'Extend Date') }}</span>
                </button>
              </template>
              <template v-else>
                <button
                  type="button"
                  class="btn btn-sm !h-7 !text-[11px] !min-w-[105px]"
                  @click="emit('editBooking', selectedVehicle.active_booking.booking_id)"
                >
                  <span>✏️ {{ bi('Sửa lịch chạy', '配車編集', 'Edit Trip') }}</span>
                </button>
                <a
                  :href="googleMapsUrlForVehicle(selectedVehicle)"
                  target="_blank"
                  rel="noopener noreferrer"
                  class="btn btn-sm !h-7 !text-[11px] !min-w-[105px] !no-underline"
                >
                  <span>↗ Google Maps</span>
                </a>
              </template>
            </div>
          </div>

          <!-- Maintenance or Idle Dispatch Quick Action -->
          <div v-else-if="selectedVehicle.maint_type" class="mt-2.5 p-2 rounded-lg bg-red-50 border border-red-200 text-[11.5px] text-red-800 font-semibold">
            🔧 {{ selectedVehicle.maint_type }} ({{ bi('đến', '〜', 'until') }} {{ selectedVehicle.maint_to_date }}) · {{ selectedVehicle.maint_note }}
          </div>
          <div v-else class="mt-2.5 flex items-center justify-between gap-2">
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

        <!-- Fleet Roster List Header -->
        <div class="px-3.5 py-2 bg-slate-100/90 border-b border-slate-200 text-[11.5px] font-extrabold text-slate-600 flex items-center justify-between shrink-0">
          <span>{{ bi('DANH SÁCH ĐỘI XE TRÊN BẢN ĐỒ', 'マップ上の車両一覧', 'FLEET VEHICLES ON MAP') }} ({{ vehicles.length }})</span>
          <span class="text-[10.5px] font-semibold text-slate-500">{{ bi('Chạm để định vị GPS', 'クリックで追跡', 'Click to locate') }}</span>
        </div>

        <!-- Scrollable Vehicle List -->
        <div class="flex-1 overflow-y-auto divide-y divide-slate-200/80 bg-white">
          <div v-if="!vehicles.length" class="p-6 text-center text-[12.5px] text-slate-400">
            {{ bi('Không có xe phù hợp bộ lọc hiện tại.', '該当する車両がありません。', 'No vehicles match current filter.') }}
          </div>
          <button
            v-for="v in vehicles"
            :key="v.vehicle_id"
            type="button"
            class="w-full text-left px-3.5 py-2.5 hover:bg-slate-50 transition flex items-start justify-between gap-2 cursor-pointer"
            :class="selectedVehicleId === v.vehicle_id ? 'bg-blue-50/75 border-l-4 border-l-[#2563EB]' : ''"
            :data-testid="`roster_veh_${v.vehicle_id}`"
            @click="focusVehicle(v, true)"
          >
            <div class="min-w-0">
              <div class="flex items-center gap-1.5">
                <span class="font-extrabold text-[12.5px] text-slate-900">{{ stateIcon(v.fleet_state) }} {{ v.plate_no }}</span>
                <span class="text-[11px] text-slate-500 font-semibold">· {{ v.branch }}</span>
                <span v-if="v.speed_kmh > 0" class="text-[10.5px] font-bold text-blue-700">{{ Math.round(v.speed_kmh) }} km/h</span>
              </div>
              <div class="text-[11.5px] text-slate-600 truncate mt-0.5">
                {{ v.model_name }} · {{ v.driver_name || bi('Xe dự phòng', '予備車', 'Spare') }}
              </div>
              <div class="text-[11px] text-slate-500 truncate mt-0.5">
                📍 {{ tri(v, 'location') }}
              </div>
            </div>
            <span class="badge shrink-0 text-[10.5px]" :class="stateBadgeTone(v.fleet_state)">
              {{ stateShortLabel(v.fleet_state) }}
            </span>
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { CalendarClock, CheckCircle2, ClockAlert, Maximize2, Minimize2, RefreshCw, XCircle } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'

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
const viewportW = ref(820)
const viewportH = ref(540)
const centerLat = ref(21.052)
const centerLng = ref(105.825)
const zoom = ref(11)
const selectedVehicleId = ref('')
const showAllRoutes = ref(true)
const isFullscreen = ref(false)

let resizeObs: ResizeObserver | null = null
const dragging = ref(false)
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

function inViewport(x: number, y: number): boolean {
  return x >= -30 && x <= viewportW.value + 30 && y >= -20 && y <= viewportH.value + 20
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

const projectedMarkers = computed(() => {
  return props.vehicles
    .map((veh) => {
      const p = projectLatLng(veh.lat, veh.lng)
      return { veh, x: p.x, y: p.y }
    })
    .filter(m => inViewport(m.x, m.y))
})

const backgroundRoutePolylines = computed(() => {
  return props.vehicles
    .filter(v => v.active_booking && v.vehicle_id !== selectedVehicle.value?.vehicle_id && v.active_booking.route_polyline.length >= 2)
    .map((v) => {
      const pts = v.active_booking!.route_polyline
        .map(([lat, lng]) => {
          const p = projectLatLng(lat, lng)
          return `${p.x.toFixed(1)},${p.y.toFixed(1)}`
        })
        .join(' ')
      const color = v.fleet_state === 'overdue' ? '#D97706' : v.fleet_state === 'pickup' ? '#7C3AED' : '#2563EB'
      return { id: v.vehicle_id, pointsAttr: pts, color }
    })
})

const selectedRouteSvg = computed(() => {
  const bk = selectedVehicle.value?.active_booking
  if (!bk || bk.route_polyline.length < 2) return null
  const pointsAttr = bk.route_polyline
    .map(([lat, lng]) => {
      const p = projectLatLng(lat, lng)
      return `${p.x.toFixed(1)},${p.y.toFixed(1)}`
    })
    .join(' ')
  const st = selectedVehicle.value?.fleet_state || 'on_trip'
  const color = st === 'overdue' ? '#D97706' : st === 'pickup' ? '#7C3AED' : st === 'completed_today' ? '#0D9488' : '#2563EB'
  return {
    pointsAttr,
    color,
    dashed: st === 'waiting' || st === 'overdue'
  }
})

const selectedEndpointsPx = computed(() => {
  const bk = selectedVehicle.value?.active_booking
  if (!bk) return null
  return {
    pickup: projectLatLng(bk.pickup_lat, bk.pickup_lng),
    dropoff: projectLatLng(bk.dropoff_lat, bk.dropoff_lng)
  }
})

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

function fitAllVehicles(): void {
  if (!props.vehicles.length) {
    jumpRegion(21.052, 105.825, 11)
    return
  }
  let minLat = props.vehicles[0]!.lat
  let maxLat = props.vehicles[0]!.lat
  let minLng = props.vehicles[0]!.lng
  let maxLng = props.vehicles[0]!.lng
  for (const v of props.vehicles) {
    if (v.lat < minLat) minLat = v.lat
    if (v.lat > maxLat) maxLat = v.lat
    if (v.lng < minLng) minLng = v.lng
    if (v.lng > maxLng) maxLng = v.lng
    if (v.active_booking) {
      for (const [rlat, rlng] of v.active_booking.route_polyline) {
        if (rlat < minLat) minLat = rlat
        if (rlat > maxLat) maxLat = rlat
        if (rlng < minLng) minLng = rlng
        if (rlng > maxLng) maxLng = rlng
      }
    }
  }

  const usableW = Math.max(180, viewportW.value - 110)
  const usableH = Math.max(160, viewportH.value - 110)
  let bestZ = 8
  for (let z = 14; z >= 8; z--) {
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

function focusVehicle(v: FleetVehicleMapItem, zoomIn: boolean): void {
  selectedVehicleId.value = v.vehicle_id
  if (zoomIn) {
    centerLat.value = v.lat
    centerLng.value = v.lng
    if (zoom.value < 13) zoom.value = 13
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
  lastPtrX = e.clientX
  lastPtrY = e.clientY
  ;(e.currentTarget as HTMLElement | null)?.setPointerCapture?.(e.pointerId)
}

function onPointerMove(e: PointerEvent): void {
  if (!dragging.value) return
  const dx = e.clientX - lastPtrX
  const dy = e.clientY - lastPtrY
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
  if (e.key === 'Escape' && isFullscreen.value) {
    isFullscreen.value = false
  }
}

watch(
  () => props.vehicles,
  (list) => {
    if (list.length && !list.some(v => v.vehicle_id === selectedVehicleId.value)) {
      const activeFirst = list.find(v => v.fleet_state === 'overdue' || v.fleet_state === 'on_trip' || v.fleet_state === 'pickup')
      selectedVehicleId.value = (activeFirst || list[0])!.vehicle_id
      fitAllVehicles()
    }
  },
  { immediate: true }
)

onMounted(() => {
  measureViewport()
  if (typeof ResizeObserver !== 'undefined' && mapBoxRef.value) {
    resizeObs = new ResizeObserver(() => measureViewport())
    resizeObs.observe(mapBoxRef.value)
  }
  if (typeof window !== 'undefined') {
    window.addEventListener('keydown', onKeyDown)
  }
  fitAllVehicles()
})

onBeforeUnmount(() => {
  resizeObs?.disconnect()
  if (typeof window !== 'undefined') {
    window.removeEventListener('keydown', onKeyDown)
  }
})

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
  return `https://www.google.com/maps/?q=${v.lat},${v.lng}`
}
</script>
