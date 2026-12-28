<template>
  <div
    class="border border-slate-200 rounded-xl bg-slate-50/75 p-3.5 shadow-xs shrink-0"
    data-testid="card_selected_vehicle_inspector"
  >
    <div
      v-if="!selectedVehicle"
      class="py-4 text-center text-[12.5px] text-slate-500 font-medium"
    >
      {{ bi(
        'Chưa có xe nào được chọn (hoặc không có xe khớp bộ lọc). Hãy chọn một xe ở danh sách bên trái hoặc chấm vào biểu tượng ô tô trên bản đồ.',
        '車両が選択されていません。左のリストまたはマップ上の車両アイコンをクリックしてください。',
        'No vehicle selected. Click a vehicle in the left list or a car icon on the map.'
      ) }}
    </div>

    <div
      v-else
      class="grid grid-cols-1 lg:grid-cols-12 gap-3.5 items-start"
    >
      <!-- COL 1 (4/12): Vehicle, Compass Heading, Driver, Km Quota & Quick Actions -->
      <div class="lg:col-span-4 bg-white rounded-lg border border-slate-200/90 p-3 space-y-2">
        <div class="flex items-start justify-between gap-2">
          <div class="flex items-center gap-2.5">
            <svg
              class="w-8 h-10 shrink-0 overflow-visible"
              viewBox="0 0 32 40"
            >
              <g :transform="`rotate(${selectedSnappedPose.bearingDeg.toFixed(0)} 16 20)`">
                <g transform="translate(5, 1)">
                  <NoriTopDownCarSvg
                    :state="selectedVehicle.fleet_state"
                    :moving="selectedVehicle.speed_kmh > 0"
                    :width="22"
                    :height="38"
                  />
                </g>
              </g>
            </svg>
            <div>
              <div class="flex items-center gap-1.5 flex-wrap">
                <span class="text-[14.5px] font-extrabold text-slate-900">{{ selectedVehicle.plate_no }}</span>
                <span
                  class="badge text-[10.5px]"
                  :class="stateBadgeTone(selectedVehicle.fleet_state)"
                >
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
            <span
              v-if="selectedVehicle.driver_phone"
              class="text-slate-500"
            >
              📞 {{ selectedVehicle.driver_phone }}
            </span>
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
            <span
              v-if="selectedVehicle.active_booking"
              class="font-bold text-blue-700"
            >
              {{ Math.round(selectedSnappedPose.progressRatio * 100) }}%
            </span>
          </div>
          <div
            class="flex flex-wrap items-center gap-1 pt-1"
            data-testid="box_vehicle_gps_and_routing_badges"
          >
            <span
              v-if="selectedVehicle.gps_linkage_status === 'OBD_LIVE'"
              class="px-1.5 py-0.5 rounded bg-emerald-50 border border-emerald-200 text-emerald-800 text-[10px] font-bold"
            >
              🟢 {{ bi('Hộp đen Live', '車載OBDオンライン', 'OBD Live') }} ({{ selectedVehicle.gps_provider || 'OBD' }})
            </span>
            <span
              v-else-if="selectedVehicle.gps_linkage_status === 'OBD_STALE'"
              class="px-1.5 py-0.5 rounded bg-amber-50 border border-amber-200 text-amber-800 text-[10px] font-bold"
            >
              🟠 {{ bi('Hộp đen chờ sóng', '車載OBD待機', 'OBD Standby') }} ({{ selectedVehicle.gps_provider || 'OBD' }})
            </span>
            <span
              v-else
              class="px-1.5 py-0.5 rounded bg-slate-100 border border-slate-200 text-slate-700 text-[10px] font-semibold"
            >
              📱 {{ bi('GPS App Tài xế', 'アプリGPS', 'Driver App GPS') }}
            </span>

            <span class="px-1.5 py-0.5 rounded bg-indigo-50 border border-indigo-200 text-indigo-800 text-[10px] font-semibold">
              🚗 {{ formatRoutingProfileShort(selectedVehicle.routing_profile) }}
            </span>
            <span
              class="px-1.5 py-0.5 rounded border text-[10px] font-semibold"
              :class="selectedVehicle.allow_toll_highway !== false
                ? 'bg-sky-50 border-sky-200 text-sky-800'
                : 'bg-rose-50 border-rose-200 text-rose-800'"
            >
              {{ selectedVehicle.allow_toll_highway !== false
                ? bi('🛣️ Có ETC', '🛣️ 高速ETC可', '🛣️ Toll/ETC OK')
                : bi('🚫 Tránh trạm phí', '🚫 有料回避', '🚫 Avoid Tolls') }}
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
          <svg
            class="w-full h-1.5 rounded-full bg-slate-200 overflow-hidden block"
            viewBox="0 0 100 6"
            preserveAspectRatio="none"
          >
            <rect
              x="0"
              y="0"
              :width="Math.min(100, (selectedVehicle.today_gps_km / Math.max(1, selectedVehicle.daily_limit_km)) * 100)"
              height="6"
              :class="selectedVehicle.today_gps_km > selectedVehicle.daily_limit_km ? 'fill-red-500' : 'fill-emerald-500'"
            />
          </svg>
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
              @click="emit('fitSelectedVehicleRoute')"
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
        <div class="text-[11.5px] font-extrabold text-slate-700 uppercase tracking-wide flex items-center justify-between gap-1.5 flex-wrap">
          <span>🛣️ {{ bi('Thông tin Lộ trình Xe Đang Chọn', '選択中車両の運行ルート詳細', 'Selected Vehicle Route Details') }}</span>
          <div class="flex items-center gap-1">
            <span
              v-if="(selectedResolvedRoute?.congestionDelayMin ?? 0) > 0"
              class="px-1.5 py-0.2 rounded bg-red-100 text-red-800 border border-red-200 text-[10px] font-extrabold normal-case"
              data-testid="badge_inspector_peak_delay"
            >
              🚦 +{{ selectedResolvedRoute?.congestionDelayMin }}{{ bi('p kẹt xe', '分渋滞', 'm jam') }}
            </span>
            <span
              v-if="selectedResolvedRoute"
              class="px-1.5 py-0.2 rounded bg-blue-50 text-blue-800 text-[10px] font-bold normal-case"
            >
              {{ selectedResolvedRoute.engine }}
            </span>
          </div>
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

          <div
            v-if="selectedDualComparison"
            class="p-2.5 rounded-lg bg-blue-50/60 border border-blue-200/80 text-[11.5px] space-y-1.5"
          >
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

            <div
              class="grid grid-cols-1 sm:grid-cols-2 gap-1.5 pt-0.5"
              data-testid="box_dual_route_selector"
            >
              <button
                type="button"
                class="p-2 rounded-lg border text-left text-[10.5px] transition cursor-pointer space-y-0.5"
                :class="selectedDirectionMode === 'priority'
                  ? 'bg-[#1D4ED8] text-white border-[#1D4ED8] shadow-xs'
                  : 'bg-white text-slate-800 border-blue-200 hover:bg-blue-50/50'"
                data-testid="btn_select_priority_dir"
                @click="emit('update:selectedDirectionMode', 'priority')"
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
                @click="emit('update:selectedDirectionMode', 'secondary')"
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

          <div
            v-if="selectedVehicle.active_booking.is_overdue"
            class="p-2 rounded-lg bg-amber-50 border border-amber-300 text-amber-900 text-[11px] font-bold"
          >
            ⏰ {{ overdueKindLabel(selectedVehicle.active_booking.overdue_kind, selectedVehicle.active_booking.end_date) }}
          </div>
        </template>

        <div
          v-else-if="selectedVehicle.maint_type"
          class="p-2.5 rounded-lg bg-red-50 border border-red-200 text-[12px] text-red-900 space-y-1"
        >
          <div class="font-extrabold">
            🔧 {{ bi('Xe đang khóa kỹ thuật / Bảo dưỡng', '整備・車検ロック中', 'In Technical Maintenance') }}
          </div>
          <div>{{ selectedVehicle.maint_type }} ({{ bi('đến', '〜', 'until') }} {{ selectedVehicle.maint_to_date }}) · {{ selectedVehicle.maint_note }}</div>
        </div>

        <div
          v-else
          class="p-2.5 rounded-lg bg-emerald-50/70 border border-emerald-200 text-[12px] text-slate-700 space-y-1"
        >
          <div class="font-bold text-emerald-900">
            🟢 {{ bi('Xe hiện không có chuyến chạy — Đang đỗ sẵn sàng tại bãi', '現在運行なし — 車庫にて配車待機中', 'No active trip — Parked & ready at depot') }}
          </div>
          <div class="text-[11.5px] text-slate-600">
            📍 {{ tri(selectedVehicle, 'location') }}
            <span
              v-if="selectedVehicle.idle_days >= 5"
              class="text-amber-700 font-bold"
            >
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
          <div
            v-if="selectedRouteHazardAnalysis.matchedHazards.length"
            class="space-y-1.5"
          >
            <button
              v-for="hz in selectedRouteHazardAnalysis.matchedHazards"
              :key="`insp_hz_${hz.id}`"
              type="button"
              class="w-full text-left p-2 rounded-lg border bg-slate-50/80 hover:bg-slate-100 transition cursor-pointer space-y-0.5"
              :class="hz.kind === 'flood' ? 'border-sky-300' : hz.kind === 'congestion' ? 'border-red-300' : 'border-amber-300'"
              @click="emit('locateHazard', hz)"
            >
              <div class="flex items-center justify-between gap-1">
                <span
                  class="px-1.5 py-0.2 rounded text-[10px] font-extrabold text-white"
                  :class="hazardBadgePillClass(hz.kind)"
                >
                  {{ tri(hz, 'badge') }}
                </span>
                <span class="text-[10px] text-blue-700 font-bold">{{ bi('Định vị ➔', '表示 ➔', 'Locate ➔') }}</span>
              </div>
              <div class="text-[11px] font-bold text-slate-900 leading-snug">
                {{ tri(hz, 'road') }}
              </div>
              <div class="text-[10.5px] text-slate-600 line-clamp-2 leading-snug">
                {{ tri(hz, 'detail') }}
              </div>
            </button>
          </div>
          <div
            v-else
            class="p-2.5 rounded-lg bg-emerald-50 border border-emerald-200 text-emerald-800 text-[11.5px] font-bold"
          >
            ✅ {{ bi('Tuyến đường bộ thông thoáng, không qua điểm ngập hay ùn tắc.', '渋滞・冠水ポイントなし（順調）', 'Clear street route — no flood or jam alerts.') }}
          </div>
        </template>
        <div
          v-else
          class="text-[11.5px] text-slate-500 leading-relaxed"
        >
          {{ bi('Chọn một xe đang thực hiện chuyến đi để kiểm tra tự động các điểm ùn tắc, ngập nước trên lộ trình.', '運行中の車両を選択すると、ルート上の渋滞・冠水注意が自動表示されます。', 'Select an active trip vehicle to automatically check route congestion and flood zones.') }}
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import {
  CalendarClock,
  CheckCircle2,
  XCircle
} from 'lucide-vue-next'
import NoriTopDownCarSvg from '~/components/nori/NoriTopDownCarSvg.vue'
import {
  formatFleetStateLabel,
  formatOverdueKindLabel,
  hazardBadgePillClass,
  stateBadgeTone
} from '~/composables/fleetMapHelpers'
import { useNori } from '~/composables/useNori'
import type {
  DualRouteComparison,
  RealRoadRouteResult,
  RoadHazardZone,
  RouteHazardAnalysis
} from '~/lib/roadRoutingAndHazards'
import type {
  FleetResolveAction,
  FleetVehicleMapItem,
  RouteDirectionMode,
  SnappedVehiclePose
} from '~/types/fleetMap'

defineProps<{
  selectedVehicle: FleetVehicleMapItem | null
  selectedSnappedPose: SnappedVehiclePose
  selectedEffectiveSpeed: number
  selectedCompassText: string
  selectedResolvedRoute: RealRoadRouteResult | null
  selectedDualComparison: DualRouteComparison | null
  selectedDirectionMode: RouteDirectionMode
  activeRouteDistanceKm: number
  activeRouteTotalEtaMin: number
  selectedRouteHazardAnalysis: RouteHazardAnalysis
  googleMapsUrlForVehicle: (v: FleetVehicleMapItem) => string
}>()

const emit = defineEmits<{
  'update:selectedDirectionMode': [mode: RouteDirectionMode]
  fitSelectedVehicleRoute: []
  locateHazard: [hazard: RoadHazardZone]
  editBooking: [bookingId: string]
  dispatchVehicle: [payload: { vehicleId: string, driverId: string }]
  resolveBooking: [payload: { id: string, action: FleetResolveAction, km?: number }]
}>()

const { bi, tri } = useNori()

function stateLabel(st: string): string {
  return formatFleetStateLabel(st, bi)
}

function overdueKindLabel(kind: string, endDate: string): string {
  return formatOverdueKindLabel(kind, endDate, bi)
}

function formatRoutingProfileShort(profile?: string): string {
  switch (profile) {
    case 'CAR_LOW_SEDAN':
      return bi('Sedan gầm thấp', '低床セダン', 'Low Sedan')
    case 'MINIBUS_16':
      return bi('Minibus 16c', '16席ミニバス', '16-Seat Minibus')
    case 'COACH_29_45':
      return bi('Coach 29–45c', '大型バス', '29-45 Coach')
    default:
      return bi('SUV / MPV 7c', 'SUV/MPV 7席', 'SUV / MPV')
  }
}
</script>
