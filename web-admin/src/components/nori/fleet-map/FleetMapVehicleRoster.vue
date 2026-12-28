<template>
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
          <span class="px-1.5 py-0.2 rounded-full bg-white/15 text-[11px]">{{ totalVehicles }}</span>
        </div>
        <div class="text-[10.5px] text-slate-300 truncate">
          {{ activeStateFilter
            ? bi('Đang lọc theo trạng thái · Bấm lại chip để bỏ lọc', 'ステータス絞り込み中', 'Filtered by status · Click chip to reset')
            : bi('Cuộn dọc hoặc chuyển trang để chọn xe theo dõi', 'スクロール・ページ切替で車両を選択', 'Scroll or paginate to select a vehicle') }}
        </div>
      </div>
      <select
        :value="fleetPageSize"
        class="nr-dark-select bg-slate-800 text-white border border-slate-700 hover:border-slate-500 rounded-lg pl-2.5 py-1 text-[11px] font-bold cursor-pointer focus:outline-none shrink-0 transition-colors"
        data-testid="sel_fleet_page_size"
        @change="onPageSizeChange"
      >
        <option :value="8">
          8 {{ bi('xe/trang', '台/頁', '/page') }}
        </option>
        <option :value="10">
          10 {{ bi('xe/trang', '台/頁', '/page') }}
        </option>
        <option :value="15">
          15 {{ bi('xe/trang', '台/頁', '/page') }}
        </option>
        <option :value="25">
          25 {{ bi('xe/trang', '台/頁', '/page') }}
        </option>
      </select>
    </div>

    <!-- Spacious Vertical-Scrolling Vehicle List -->
    <div class="flex-1 min-h-0 overflow-y-auto divide-y divide-slate-100 bg-white">
      <div
        v-if="!pagedVehicles.length"
        class="p-8 text-center space-y-2"
      >
        <div class="text-[13px] font-bold text-slate-500">
          {{ bi('Không có xe nào khớp điều kiện lọc hiện tại.', '条件に一致する車両がありません。', 'No vehicles match the active filters.') }}
        </div>
        <button
          v-if="activeStateFilter"
          type="button"
          class="btn btn-sm"
          @click="emit('resetFilter')"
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
        @mouseenter="emit('hoverVehicle', v.vehicle_id)"
        @mouseleave="emit('hoverVehicle', '')"
        @click="emit('selectVehicle', v)"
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
            <span
              v-if="v.speed_kmh > 0"
              class="px-1.5 py-0.2 rounded bg-blue-100/80 text-blue-800 text-[10px] font-extrabold"
            >
              {{ Math.round(v.speed_kmh) }} km/h
            </span>
            <span
              v-if="v.gps_linkage_status === 'OBD_LIVE'"
              class="px-1 py-0.2 rounded bg-emerald-100 text-emerald-800 text-[9.5px] font-extrabold"
              :title="bi('Đang nhận sóng hộp đen GPS/OBD', '車載OBDリアルタイム接続中', 'Live OBD hardware telemetry')"
            >
              🟢 OBD
            </span>
            <span
              v-if="vehicleTrafficDelayMin(v) > 0"
              class="px-1.5 py-0.2 rounded bg-red-100 text-red-800 text-[10px] font-extrabold"
              :title="bi('Cảnh báo chậm do ùn tắc giờ cao điểm', 'ピーク時渋滞による遅延予測', 'Peak-hour congestion delay')"
            >
              🚦 +{{ vehicleTrafficDelayMin(v) }}p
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
        <span
          class="badge shrink-0 text-[10.5px]"
          :class="stateBadgeTone(v.fleet_state)"
        >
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
          `${pageStartIdx}–${pageEndIdx} / ${totalVehicles} xe`,
          `${pageStartIdx}–${pageEndIdx} / 全${totalVehicles}台`,
          `${pageStartIdx}–${pageEndIdx} of ${totalVehicles}`
        ) }}
      </span>
      <div class="flex items-center gap-1">
        <button
          type="button"
          class="w-7 h-7 rounded-md border border-slate-300 bg-white text-slate-700 font-bold text-[12px] disabled:opacity-40 cursor-pointer hover:bg-slate-50"
          :disabled="fleetPage <= 1"
          data-testid="btn_fleet_prev_page"
          @click="emit('changePage', fleetPage - 1)"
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
          @click="emit('changePage', p)"
        >
          {{ p }}
        </button>
        <button
          type="button"
          class="w-7 h-7 rounded-md border border-slate-300 bg-white text-slate-700 font-bold text-[12px] disabled:opacity-40 cursor-pointer hover:bg-slate-50"
          :disabled="fleetPage >= totalFleetPages"
          data-testid="btn_fleet_next_page"
          @click="emit('changePage', fleetPage + 1)"
        >
          ›
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import NoriTopDownCarSvg from '~/components/nori/NoriTopDownCarSvg.vue'
import { formatFleetStateShortLabel, stateBadgeTone } from '~/composables/fleetMapHelpers'
import { useNori } from '~/composables/useNori'
import type { FleetVehicleMapItem } from '~/types/fleetMap'

defineProps<{
  isFullscreen: boolean
  totalVehicles: number
  pagedVehicles: FleetVehicleMapItem[]
  selectedVehicleId: string
  activeStateFilter: string
  showTrafficHazards: boolean
  fleetPage: number
  fleetPageSize: number
  totalFleetPages: number
  pageStartIdx: number
  pageEndIdx: number
  visiblePageNumbers: number[]
  vehicleHazardBadgeCount: (v: FleetVehicleMapItem) => number
  vehicleTrafficDelayMin: (v: FleetVehicleMapItem) => number
  vehicleLiveStreetLabel: (v: FleetVehicleMapItem) => string
}>()

const emit = defineEmits<{
  resetFilter: []
  hoverVehicle: [vehicleId: string]
  selectVehicle: [vehicle: FleetVehicleMapItem]
  changePage: [nextPage: number]
  changePageSize: [nextSize: number]
}>()

const { bi } = useNori()

function stateShortLabel(st: string): string {
  return formatFleetStateShortLabel(st, bi)
}

function onPageSizeChange(ev: Event): void {
  const target = ev.target as HTMLSelectElement
  emit('changePageSize', Number(target.value) || 10)
}
</script>
