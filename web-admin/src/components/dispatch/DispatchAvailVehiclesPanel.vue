<template>
  <div data-testid="section_avail_vehicles">
    <!-- Mode Switcher & Summary Strip -->
    <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2.5 text-[12px]">
      <div class="flex flex-wrap items-center gap-2">
        <div class="inline-flex items-center p-0.5 rounded-lg bg-slate-200/85 border border-slate-300" data-testid="seg_avail_veh_mode">
          <button
            type="button"
            data-testid="btn_avail_scale_day"
            class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
            :class="viewScale === 'day' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
            @click="switchScale('day')"
          >
            🕐 {{ bi('Xem theo Ngày (Khung giờ)', '日別表示（時間帯）', 'By Day (Hourly Slots)') }}
          </button>
          <button
            type="button"
            data-testid="btn_avail_scale_month"
            class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
            :class="viewScale === 'month' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
            @click="switchScale('month')"
          >
            📅 {{ bi('Xem theo Tháng (Lưới 30 ngày)', '月間表示（30日表）', 'By Month (30-Day Grid)') }}
          </button>
        </div>

        <span class="font-extrabold text-slate-800">
          🚘 {{ viewScale === 'day'
            ? bi(
              `${summary.free_on_start_date_count} xe trống khung ${availStart}–${availEnd} ngày ${availFrom}`,
              `${availFrom} (${availStart}〜${availEnd}) 空き車両 ${summary.free_on_start_date_count}台`,
              `${summary.free_on_start_date_count} vehicle(s) free ${availStart}–${availEnd} on ${availFrom}`
            )
            : bi(
              `${summary.total_available_vehicles} xe có lịch trống trong 30 ngày (${summary.free_on_start_date_count} trống ngày ${availFrom})`,
              `30日間で空きのある車両 ${summary.total_available_vehicles}台（${availFrom} 当日空き ${summary.free_on_start_date_count}台）`,
              `${summary.total_available_vehicles} vehicle(s) available in 30 days (${summary.free_on_start_date_count} free on ${availFrom})`
            )
          }}
        </span>
        <span class="badge ok">✅ {{ bi('TX đã Check-in:', '出勤済:', 'Checked In:') }} {{ summary.checked_in_count }}</span>
        <span class="badge danger">🚨 {{ bi('TX chưa Check-in:', '未出勤:', 'Not Checked In:') }} {{ summary.not_checked_in_count }}</span>
        <template v-if="viewScale === 'month'">
          <span
            data-testid="legend_avail_veh_holiday"
            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-[#FFE4E6] text-[#9F1239] border border-[#FDA4AF] text-[10.5px] font-extrabold"
          >
            🇻🇳 {{ bi('Ngày lễ VN', 'ベトナム祝日', 'VN Holiday') }}
          </span>
          <span
            data-testid="legend_avail_veh_sunday"
            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-[#FEF2F2] text-[#DC2626] border border-[#FECACA] text-[10.5px] font-extrabold"
          >
            🔴 {{ bi('Chủ nhật (CN)', '日曜日', 'Sunday') }}
          </span>
        </template>
      </div>

      <div class="text-[11.5px] font-bold text-blue-700">
        👆 {{ viewScale === 'day'
          ? bi('Kéo chuột qua một dải ô giờ trống (hoặc click ô đầu → click ô cuối) để điều xe theo dải giờ', '空き時間セルをドラッグ（または開始→終了セルをクリック）して時間帯配車', 'Drag across free hour slots (or click start → click end) to dispatch a time range')
          : bi('Kéo chuột qua một dải ngày trống (hoặc click ngày đầu → click ngày cuối) để điều xe nhiều ngày', '30日表の空きセルをドラッグ（または開始日→終了日をクリック）して複数日配車', 'Drag across free days (or click start → click end day) to dispatch a multi-day range')
        }}
      </div>
    </div>

    <!-- Live Range Selection Floating Action Strip -->
    <div
      v-if="rangeSel.active"
      data-testid="bar_avail_range_selection"
      class="px-4 py-2 bg-blue-600 text-white border-b border-blue-700 flex flex-wrap items-center justify-between gap-2 text-[12px]"
    >
      <div class="flex flex-wrap items-center gap-2">
        <span class="px-2 py-0.5 rounded bg-white/20 font-extrabold text-[11px]">
          {{ rangeSummary.countLabel }}
        </span>
        <span class="font-extrabold">
          {{ rangeSel.rowLabel }} · {{ rangeSummary.windowLabel }}
        </span>
        <span v-if="rangeSel.isPinned" class="text-blue-100 text-[11.5px]">
          ({{ bi('Di chuột & click ô kết thúc trên cùng hàng để chọn cả dải, hoặc mở form ngay', '同じ行の終了セルをクリックして範囲確定、または今すぐ配車フォームを開く', 'Move & click end cell on same row to complete range, or open form now') }})
        </span>
      </div>
      <div class="flex items-center gap-1.5">
        <button
          type="button"
          data-testid="btn_confirm_avail_range"
          class="h-7 px-3 rounded-lg border-0 bg-white text-blue-700 hover:bg-blue-50 font-extrabold text-[11.5px] cursor-pointer transition-colors"
          @click="commitRangeSelection"
        >
          ＋ {{ bi('Mở form điều xe dải này', 'この範囲で配車フォームを開く', 'Dispatch Selected Range') }}
        </button>
        <button
          type="button"
          data-testid="btn_cancel_avail_range"
          class="h-7 px-2.5 rounded-lg border border-white/35 bg-blue-700/60 hover:bg-blue-800 text-white font-bold text-[11.5px] cursor-pointer transition-colors"
          @click="clearRangeSelection"
        >
          ✕ {{ bi('Bỏ chọn', '解除', 'Cancel') }}
        </button>
      </div>
    </div>

    <!-- MODE A: DAY VIEW WITH 24 HOURLY SLOTS (00h – 23h) -->
    <NoriDispatchTableScroll
      v-if="viewScale === 'day'"
      key="avail-veh-day"
      :allow-compact="true"
      :always-show-bar="true"
      :focus-label="bi('Khung giờ ★', '時間帯★', 'Slot ★')"
    >
      <table class="tbl tbl-matrix" data-testid="tbl_dispatch_board">
        <thead>
          <tr>
            <th class="sticky left-0 z-10 min-w-[265px] sm:min-w-[295px] !bg-[#EFF6FF]">
              {{ bi(`🚘 Xe trống ngày ${availFrom} · TX & GPS`, `🚘 ${availFrom} 空き車両・担当運転手`, `🚘 Free Vehicles (${availFrom}) · Driver & GPS`) }}
            </th>
            <th
              v-for="hr in AVAIL_HOURS"
              :key="hr.hour"
              class="min-w-[78px] !text-center"
              :class="isHourInSelectedRange(hr.hour) ? '!bg-[#1D4ED8] !text-white' : ''"
              :data-scroll-focus="isFirstSelectedHour(hr.hour) ? 'true' : undefined"
            >
              {{ hr.label }}{{ isHourInSelectedRange(hr.hour) ? ' ★' : '' }}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="timeInvalid">
            <td colspan="25" class="text-center py-7 text-[#B91C1C] font-semibold">
              ⚠️ {{ msgText('MSG-COM-E02', ['Khung giờ bắt đầu – kết thúc hợp lệ', '有効な開始・終了時刻', 'Valid Start / End Time']) }}
            </td>
          </tr>
          <tr v-else-if="!rows.length">
            <td colspan="25" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <tr v-for="veh in rows" :key="veh.id">
            <td class="sticky left-0 z-10 !bg-white">
              <div class="flex items-center justify-between gap-1.5">
                <div class="flex items-center gap-1 flex-wrap">
                  <b class="text-[13.5px] text-slate-900">🚘 {{ veh.plate_no }}</b>
                  <span class="badge text-[10px]">{{ veh.seats }} {{ bi('chỗ', '席', 'seats') }}</span>
                  <span class="badge info text-[10px]">≥{{ veh.min_license }}</span>
                  <span class="badge text-[10px]">{{ veh.branch }}</span>
                </div>
                <button
                  type="button"
                  class="btn btn-sm btn-primary !h-6 !px-2 !text-[10.5px] shrink-0"
                  @click="emitDispatch(veh.vehicle_id, veh.paired_driver_id && !veh.drv_on_leave ? veh.paired_driver_id : '', availFrom, availFrom, availStart, availEnd)"
                >
                  ＋ {{ bi('Điều xe', '配車', 'Dispatch') }}
                </button>
              </div>
              <div class="mt-0.5 flex items-center gap-1 flex-wrap text-[11px] text-slate-700">
                <span class="font-semibold">{{ veh.model_name }}</span>
                <span v-if="veh.has_mo_pool" class="badge teal text-[9.5px]">🏖️ Monthly Off</span>
                <span v-else-if="!veh.paired_driver_id" class="badge info text-[9.5px]">{{ bi('Xe dự phòng', '予備車両', 'Spare') }}</span>
                <span v-if="veh.inspection_status === 'DUE'" class="badge danger text-[9.5px]">🚨 {{ bi('Đến hạn ĐK', '車検期限', 'Insp Due') }}</span>
                <span v-else-if="veh.inspection_status === 'EXPIRING_SOON'" class="badge warn text-[9.5px]">⚠️ {{ bi('Sắp ĐK', '車検近し', 'Insp Soon') }}</span>
              </div>
              <div class="mt-1 flex items-center gap-1 flex-wrap text-[11px]">
                <template v-if="veh.paired_driver_name">
                  <span class="font-bold text-slate-800">👤 {{ veh.paired_driver_name }}</span>
                  <span v-if="veh.drv_on_leave" class="badge orange text-[9.5px]">🟠 {{ bi('Nghỉ phép', '休暇中', 'Leave') }}</span>
                  <span
                    v-else-if="veh.checked_in"
                    class="px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-900 border border-emerald-300 text-[9.5px] font-bold"
                  >
                    ✅ CI {{ (veh.checkin_time || '').slice(0, 5) }}
                  </span>
                  <span
                    v-else
                    class="px-1.5 py-0.2 rounded bg-rose-600 text-white text-[9.5px] font-extrabold"
                  >
                    🚨 {{ bi('Chưa CI', '未出勤', 'No CI') }}
                  </span>
                  <span v-for="lg in veh.paired_driver_langs" :key="lg" class="badge teal text-[9.5px]">{{ lg }}</span>
                </template>
                <span v-else class="muted">{{ bi('Chưa gắn TX cố định', '担当運転手未割当', 'No Fixed Driver') }}</span>
              </div>
              <div class="mt-0.5 text-[10.5px] text-slate-500 truncate" :title="veh.gps_address">
                📍 {{ veh.gps_address }}
              </div>
            </td>

            <td
              v-for="hr in AVAIL_HOURS"
              :key="hr.hour"
              class="text-[10.5px] align-middle !p-1 text-center cursor-pointer transition-colors select-none"
              :class="isCellSelected('day', veh.id, hr.hour)
                ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300'
                : hourCellClass(evalHourSlot(veh, hr.hour), hr.hour)"
              :data-testid="`cell_avail_veh_hr_${veh.id}_${hr.hour}`"
              :title="hourTooltip(veh.plate_no, hr.label, evalHourSlot(veh, hr.hour))"
              @mousedown.prevent="onCellMouseDown($event, veh, hr.hour)"
              @mouseenter="onCellMouseEnter(veh, hr.hour)"
            >
              <template v-if="isCellSelected('day', veh.id, hr.hour)">
                <div class="font-extrabold text-[10px] text-white leading-tight">✓ {{ hr.label }}</div>
              </template>
              <template v-else-if="evalHourSlot(veh, hr.hour).status === 'MAINT'">
                <div class="font-extrabold text-[9.5px] text-rose-800">🔴 {{ bi('Bảo dưỡng', '整備', 'Maint') }}</div>
              </template>
              <template v-else-if="evalHourSlot(veh, hr.hour).status === 'BUSY'">
                <div class="font-extrabold text-[9.5px] text-amber-950 truncate max-w-[56px] mx-auto">
                  🔒 {{ evalHourSlot(veh, hr.hour).label }}
                </div>
                <div v-if="evalHourSlot(veh, hr.hour).sub" class="text-[9px] text-slate-600 truncate max-w-[56px] mx-auto">
                  {{ evalHourSlot(veh, hr.hour).sub }}
                </div>
              </template>
              <template v-else-if="evalHourSlot(veh, hr.hour).status === 'MO_FREE'">
                <div class="font-extrabold text-[10px] text-teal-900">🏖️ MO</div>
              </template>
              <template v-else>
                <div class="font-extrabold text-[10.5px] text-emerald-800">
                  {{ isHourInSelectedRange(hr.hour) ? '🟢 ★' : '🟢' }}
                </div>
              </template>
            </td>
          </tr>
        </tbody>
      </table>
    </NoriDispatchTableScroll>

    <!-- MODE B: MONTH VIEW WITH 30-DAY VEHICLE AVAILABILITY MATRIX -->
    <NoriDispatchTableScroll
      v-else
      key="avail-veh-month"
      :allow-compact="true"
      :always-show-bar="true"
      :focus-label="bi('Ngày chọn ★', '選択日★', 'Target Date ★')"
    >
      <table class="tbl tbl-matrix" data-testid="tbl_avail_vehicles_30d">
        <thead>
          <tr>
            <th class="sticky left-0 z-10 min-w-[265px] sm:min-w-[295px] !bg-[#EFF6FF]">
              {{ bi('🚘 Xe trống 30 ngày · TX, Check-in & GPS', '🚘 30日空き車両 · 担当・GPS', '🚘 30-Day Available Vehicle · Driver & GPS') }}
            </th>
            <th
              v-for="day in days"
              :key="day.iso"
              class="min-w-[92px] !text-center leading-tight"
              :class="availHeaderClass(day.iso)"
              :title="buildDayColumnTooltip(day.iso, lang)"
              :data-holiday="dayMeta(day.iso).isHoliday ? 'true' : undefined"
              :data-sunday="dayMeta(day.iso).isSunday ? 'true' : undefined"
              :data-scroll-focus="day.iso === availFrom ? 'true' : undefined"
            >
              <div class="flex items-center justify-center gap-1">
                <span>{{ day.label }}</span>
                <span class="text-[10px] opacity-85">({{ dayMeta(day.iso).weekdayShort }})</span>
                <span v-if="day.iso === availFrom">★</span>
              </div>
              <div
                v-if="dayMeta(day.iso).isHoliday"
                class="mt-0.5 inline-flex items-center gap-0.5 px-1.5 py-0.1 rounded text-[9.5px] font-extrabold"
                :class="day.iso === availFrom ? 'bg-rose-500 text-white' : 'bg-rose-600/15 text-[#9F1239]'"
              >
                🇻🇳 {{ dayMeta(day.iso).holidayShortLabel }}
              </div>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="timeInvalid">
            <td colspan="31" class="text-center py-7 text-[#B91C1C] font-semibold">
              ⚠️ {{ msgText('MSG-COM-E02', ['Khung giờ bắt đầu – kết thúc hợp lệ', '有効な開始・終了時刻', 'Valid Start / End Time']) }}
            </td>
          </tr>
          <tr v-else-if="!rows.length">
            <td colspan="31" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <tr v-for="veh in rows" :key="veh.id">
            <td class="sticky left-0 z-10 !bg-white">
              <div class="flex items-center justify-between gap-1.5">
                <div class="flex items-center gap-1 flex-wrap">
                  <b class="text-[13.5px] text-slate-900">🚘 {{ veh.plate_no }}</b>
                  <span class="badge text-[10px]">{{ veh.seats }} {{ bi('chỗ', '席', 'seats') }}</span>
                  <span class="badge info text-[10px]">≥{{ veh.min_license }}</span>
                  <span class="badge text-[10px]">{{ veh.branch }}</span>
                </div>
                <span class="badge ok text-[10px]">
                  {{ veh.total_available_days }}d {{ bi('trống', '空', 'free') }}
                </span>
              </div>
              <div class="mt-0.5 flex items-center gap-1 flex-wrap text-[11px] text-slate-700">
                <span class="font-semibold">{{ veh.model_name }}</span>
                <span v-if="veh.inspection_status === 'DUE'" class="badge danger text-[9.5px]">🚨 {{ bi('Đến hạn ĐK', '車検期限', 'Insp Due') }}</span>
                <span v-else-if="veh.inspection_status === 'EXPIRING_SOON'" class="badge warn text-[9.5px]">⚠️ {{ bi('Sắp ĐK', '車検近し', 'Insp Soon') }}</span>
              </div>
              <div class="mt-1 flex items-center gap-1 flex-wrap text-[11px]">
                <template v-if="veh.paired_driver_name">
                  <span class="font-bold text-slate-800">👤 {{ veh.paired_driver_name }}</span>
                  <span
                    v-if="veh.checked_in"
                    class="px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-900 border border-emerald-300 text-[9.5px] font-bold"
                  >
                    ✅ CI {{ (veh.checkin_time || '').slice(0, 5) }}
                  </span>
                  <span
                    v-else
                    class="px-1.5 py-0.2 rounded bg-rose-600 text-white text-[9.5px] font-extrabold"
                  >
                    🚨 {{ bi('Chưa CI', '未出勤', 'No CI') }}
                  </span>
                  <a
                    v-if="veh.paired_driver_phone && revealedPhones[veh.id]"
                    :href="`tel:${cleanTel(veh.paired_driver_phone)}`"
                    class="px-1.5 py-0.2 rounded bg-blue-600 text-white text-[10px] font-bold !no-underline"
                  >
                    📞 {{ veh.paired_driver_phone }}
                  </a>
                  <button
                    v-else-if="veh.paired_driver_phone"
                    type="button"
                    class="px-1.5 py-0.2 rounded bg-blue-50 text-blue-700 border border-blue-200 text-[10px] font-bold cursor-pointer"
                    @click="revealedPhones[veh.id] = true"
                  >
                    📞 {{ bi('SĐT', '電話', 'Phone') }}
                  </button>
                </template>
                <span v-else class="muted">{{ bi('Xe dự phòng (chưa gán TX)', '予備車両（運転手未割当）', 'Spare Pool (No Driver)') }}</span>
              </div>
              <div class="mt-0.5 text-[10.5px] text-slate-500 truncate" :title="veh.gps_address">
                📍 {{ veh.gps_address }}
              </div>
            </td>

            <td
              v-for="(cell, dayIdx) in veh.cells"
              :key="cell.date"
              class="text-[11px] align-top !p-1.5 transition-colors select-none"
              :class="[
                isCellSelected('month', veh.id, dayIdx)
                  ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300 cursor-pointer'
                  : dayCellClass(cell),
                cell.is_free ? 'cursor-pointer hover:opacity-90' : ''
              ]"
              :data-testid="`cell_avail_veh_${veh.id}_${cell.date}`"
              @mousedown.prevent="onCellMouseDown($event, veh, dayIdx)"
              @mouseenter="onCellMouseEnter(veh, dayIdx)"
            >
              <template v-if="isCellSelected('month', veh.id, dayIdx)">
                <div class="font-extrabold text-[10.5px] text-white">✓ {{ shortDate(cell.date) }}</div>
                <div class="text-[9.5px] text-blue-100">{{ bi('Đã chọn', '選択中', 'Selected') }}</div>
              </template>
              <template v-else>
                <div
                  v-if="dayMeta(cell.date).isHoliday"
                  class="mb-0.5 inline-flex items-center gap-0.5 px-1 py-0.1 rounded bg-[#FFE4E6] text-[#9F1239] border border-[#FDA4AF] text-[9px] font-extrabold"
                  :title="dayMeta(cell.date).holidayFullName"
                >
                  🇻🇳 {{ dayMeta(cell.date).holidayShortLabel }}
                </div>
                <div
                  v-else-if="dayMeta(cell.date).isSunday"
                  class="mb-0.5 inline-flex items-center px-1 py-0.1 rounded bg-[#FEF2F2] text-[#DC2626] border border-[#FECACA] text-[9px] font-extrabold"
                >
                  {{ dayMeta(cell.date).weekdayShort }}
                </div>
                <template v-if="cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE'">
                  <div class="font-extrabold text-[10.5px] text-emerald-900">
                    🟢 {{ cell.state === 'MONTHLY_OFF_FREE' ? bi('Trống (MO)', '運休空き', 'Free (MO)') : bi('Trống cả ngày', '終日空き', 'Free All Day') }}
                  </div>
                </template>
                <template v-else-if="cell.state === 'FREE_SLOT'">
                  <div class="font-extrabold text-[10.5px] text-teal-900">
                    ⏱️ {{ bi('Trống giờ chọn', '時間帯空き', 'Free Slot') }}
                  </div>
                  <div v-for="sl in cell.busy_slots.slice(0, 2)" :key="sl" class="text-[9.5px] text-slate-600">
                    {{ bi('Bận:', '既存:', 'Busy:') }} {{ sl }}
                  </div>
                </template>
                <template v-else-if="cell.state === 'MAINT'">
                  <div class="font-bold text-[10.5px] text-rose-900">
                    🔴 {{ bi('Bảo dưỡng / ĐK', '整備・車検', 'Maintenance') }}
                  </div>
                </template>
                <template v-else>
                  <div class="font-bold text-[10.5px] text-slate-600">
                    🔒 {{ bi('Đã kín lịch', '予定あり', 'Busy') }}
                  </div>
                  <div v-for="sl in cell.busy_slots.slice(0, 2)" :key="sl" class="text-[9.5px] text-slate-500">
                    {{ sl }}
                  </div>
                </template>
              </template>
            </td>
          </tr>
        </tbody>
      </table>
    </NoriDispatchTableScroll>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, reactive, watch } from 'vue'
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useNori } from '~/composables/useNori'
import {
  buildDayColumnTooltip,
  getDayOffVisualMeta,
  type DayOffVisualMeta
} from '~/lib/vnHolidays'
import {
  AVAIL_HOURS,
  cleanTel,
  parseClockMinutes,
  type AvailVehSummaryDto,
  type AvailVehicleCellDto,
  type AvailVehicleMatrixRowDto,
  type DayColumnHeader,
  type DispatchPrefillPayload,
  type EvaluatedHourSlot
} from '~/types/dispatch'

const props = defineProps<{
  viewScale: 'day' | 'month'
  availFrom: string
  availStart: string
  availEnd: string
  timeInvalid: boolean
  summary: AvailVehSummaryDto
  rows: AvailVehicleMatrixRowDto[]
  days: DayColumnHeader[]
}>()

const emit = defineEmits<{
  'update:viewScale': [mode: 'day' | 'month']
  'editBooking': [id: string]
  'dispatchRange': [payload: DispatchPrefillPayload]
}>()

const { TODAY, lang, bi, shortDate, msgText } = useNori()

function dayMeta(iso: string): DayOffVisualMeta {
  return getDayOffVisualMeta(iso, lang.value)
}

function availHeaderClass(iso: string): string {
  if (iso === props.availFrom) return '!bg-[#1D4ED8] !text-white'
  const m = dayMeta(iso)
  if (m.isHoliday) return '!bg-[#FFE4E6] !text-[#9F1239] !border-b-2 !border-b-[#F43F5E]'
  if (m.isSunday) return '!bg-[#FEF2F2] !text-[#DC2626] !border-b-2 !border-b-[#FCA5A5]'
  return ''
}

const revealedPhones = reactive<Record<string, boolean>>({})
const rangeSel = reactive({
  active: false,
  scale: 'day' as 'day' | 'month',
  rowId: '',
  rowLabel: '',
  vehicleId: '',
  driverId: '',
  anchorIdx: 0,
  endIdx: 0,
  isDragging: false,
  isPinned: false
})

watch(
  () => [props.viewScale, props.availFrom, props.availStart, props.availEnd, props.rows],
  () => {
    if (!rangeSel.isDragging || !props.rows.some(r => r.id === rangeSel.rowId)) {
      clearRangeSelection()
    }
  }
)

function switchScale(mode: 'day' | 'month'): void {
  if (props.viewScale === mode) return
  clearRangeSelection()
  emit('update:viewScale', mode)
}

function isHourInSelectedRange(hour: number): boolean {
  if (props.timeInvalid) return false
  const st = parseClockMinutes(props.availStart || '08:00', 480)
  const et = parseClockMinutes(props.availEnd || '17:00', 1020)
  return hour * 60 < et && (hour + 1) * 60 > st
}

function isFirstSelectedHour(hour: number): boolean {
  if (props.timeInvalid) return false
  const st = parseClockMinutes(props.availStart || '08:00', 480)
  return Math.floor(st / 60) === hour
}

function evalHourSlot(veh: AvailVehicleMatrixRowDto, hour: number): EvaluatedHourSlot {
  const cell = veh.cells[0]
  if (!cell) return { status: 'FREE', label: '🟢', sub: '', trip: null }
  if (cell.state === 'MAINT' || cell.maint) return { status: 'MAINT', label: 'BD', sub: '', trip: null }
  const hStart = hour * 60
  const hEnd = (hour + 1) * 60
  for (const bk of cell.trips || []) {
    const bStart = parseClockMinutes(bk.start, 0)
    const bEnd = parseClockMinutes(bk.end, 1440)
    if (bStart < hEnd && bEnd > hStart) {
      return {
        status: 'BUSY',
        label: bk.booking_no || `${bk.start}-${bk.end}`,
        sub: (bk.passenger || '').split(' ')[0] || '',
        trip: bk
      }
    }
  }
  if (cell.state === 'BUSY' && (!cell.trips || !cell.trips.length)) {
    return { status: 'BUSY', label: bi('Cố định', '月極', 'Fixed'), sub: '', trip: null }
  }
  if (cell.state === 'MONTHLY_OFF_FREE' || cell.has_mo_pool || veh.has_mo_pool) {
    return { status: 'MO_FREE', label: 'MO', sub: '', trip: null }
  }
  return { status: 'FREE', label: '🟢', sub: '', trip: null }
}

function hourCellClass(slot: EvaluatedHourSlot, hour: number): string {
  if (slot.status === 'MAINT') return '!bg-rose-50/90'
  if (slot.status === 'BUSY') return '!bg-amber-50/90 hover:!bg-amber-100/80'
  if (slot.status === 'MO_FREE') return '!bg-teal-50/90 hover:!bg-teal-100/85'
  return isHourInSelectedRange(hour)
    ? '!bg-emerald-100/85 hover:!bg-emerald-200/80'
    : '!bg-emerald-50/55 hover:!bg-emerald-100/75'
}

function hourTooltip(plateNo: string, hourLabel: string, slot: EvaluatedHourSlot): string {
  if (slot.status === 'MAINT') return `${plateNo} · ${hourLabel}: ${bi('Đang bảo dưỡng / đăng kiểm', '整備・車検中', 'In maintenance')}`
  if (slot.status === 'BUSY') {
    return slot.trip
      ? `${plateNo} · ${slot.trip.start}–${slot.trip.end}: ${slot.trip.booking_no} (${slot.trip.passenger})`
      : `${plateNo} · ${hourLabel}: ${bi('Đã có lịch cố định', '予定あり', 'Busy')}`
  }
  return `${plateNo} · ${hourLabel}: ${bi('Đang trống — Kéo hoặc click để điều xe', '空き — ドラッグまたはクリックして配車', 'Available — Drag or click to dispatch')}`
}

function dayCellClass(cell: AvailVehicleCellDto): string {
  const meta = dayMeta(cell.date)
  if (cell.state === 'MAINT') return '!bg-rose-50/85'
  if (meta.isHoliday) {
    return (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE' || cell.state === 'FREE_SLOT')
      ? '!bg-[#FFF1F2] hover:!bg-[#FFE4E6]/85 !border-x !border-x-rose-300/85'
      : '!bg-rose-50/65 !border-x !border-x-rose-300/85'
  }
  if (meta.isSunday) {
    return (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE' || cell.state === 'FREE_SLOT')
      ? '!bg-[#FEF2F2]/85 hover:!bg-[#FEE2E2]/80 !border-x !border-x-red-200/80'
      : '!bg-red-50/50 !border-x !border-x-red-200/80'
  }
  if (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE') return '!bg-emerald-50 hover:!bg-emerald-100/80'
  if (cell.state === 'FREE_SLOT') return '!bg-teal-50/70 hover:!bg-teal-100/70'
  return '!bg-slate-100/80'
}

function clearRangeSelection(): void {
  rangeSel.active = false
  rangeSel.isDragging = false
  rangeSel.isPinned = false
  rangeSel.rowId = ''
}

function isCellSelected(scale: 'day' | 'month', rowId: string, idx: number): boolean {
  if (!rangeSel.active || rangeSel.scale !== scale || rangeSel.rowId !== rowId) return false
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  return idx >= lo && idx <= hi
}

function isIdxFree(veh: AvailVehicleMatrixRowDto, scale: 'day' | 'month', idx: number): boolean {
  if (scale === 'day') {
    const s = evalHourSlot(veh, idx)
    return s.status === 'FREE' || s.status === 'MO_FREE'
  }
  return Boolean(veh.cells[idx]?.is_free)
}

function clampFreeIdx(veh: AvailVehicleMatrixRowDto, scale: 'day' | 'month', anchor: number, target: number): number {
  if (target === anchor) return anchor
  const step = target > anchor ? 1 : -1
  let lastFree = anchor
  for (let cur = anchor + step; step > 0 ? cur <= target : cur >= target; cur += step) {
    if (!isIdxFree(veh, scale, cur)) break
    lastFree = cur
  }
  return lastFree
}

function computeRangeParams() {
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  const count = hi - lo + 1
  if (rangeSel.scale === 'day') {
    const d = props.availFrom || TODAY
    return {
      startDate: d,
      endDate: d,
      startTime: `${String(lo).padStart(2, '0')}:00`,
      endTime: hi >= 23 ? '23:55' : `${String(hi + 1).padStart(2, '0')}:00`,
      count
    }
  }
  const sd = props.days[lo]?.iso || props.availFrom || TODAY
  const ed = props.days[hi]?.iso || sd
  return {
    startDate: sd,
    endDate: ed,
    startTime: props.availStart || '08:00',
    endTime: props.availEnd || '17:00',
    count
  }
}

const rangeSummary = computed(() => {
  if (!rangeSel.active) return { countLabel: '', windowLabel: '' }
  const p = computeRangeParams()
  if (rangeSel.scale === 'day') {
    return {
      countLabel: bi(`${p.count} giờ`, `${p.count}時間`, `${p.count}h`),
      windowLabel: `${p.startDate} · ${p.startTime} – ${p.endTime}`
    }
  }
  return {
    countLabel: bi(`${p.count} ngày`, `${p.count}日間`, `${p.count}d`),
    windowLabel: p.startDate === p.endDate
      ? `${p.startDate} (${p.startTime}–${p.endTime})`
      : `${p.startDate} → ${p.endDate} (${p.startTime}–${p.endTime})`
  }
})

function onCellMouseDown(e: MouseEvent, veh: AvailVehicleMatrixRowDto, idx: number): void {
  if (e.button !== 0) return
  const scale = props.viewScale
  if (!isIdxFree(veh, scale, idx)) {
    clearRangeSelection()
    if (scale === 'day') {
      const slot = evalHourSlot(veh, idx)
      if (slot.status === 'BUSY' && slot.trip?.id) {
        emit('editBooking', slot.trip.id)
      }
    }
    return
  }

  if (rangeSel.active && rangeSel.isPinned && rangeSel.scale === scale && rangeSel.rowId === veh.id) {
    rangeSel.endIdx = clampFreeIdx(veh, scale, rangeSel.anchorIdx, idx)
    commitRangeSelection()
    return
  }

  rangeSel.active = true
  rangeSel.scale = scale
  rangeSel.rowId = veh.id
  rangeSel.rowLabel = `🚘 ${veh.plate_no}`
  rangeSel.vehicleId = veh.vehicle_id
  rangeSel.driverId = veh.paired_driver_id && !veh.drv_on_leave ? veh.paired_driver_id : ''
  rangeSel.anchorIdx = idx
  rangeSel.endIdx = idx
  rangeSel.isDragging = true
  rangeSel.isPinned = false
}

function onCellMouseEnter(veh: AvailVehicleMatrixRowDto, idx: number): void {
  if (!rangeSel.active || (!rangeSel.isDragging && !rangeSel.isPinned)) return
  if (rangeSel.scale !== props.viewScale || rangeSel.rowId !== veh.id) return
  rangeSel.endIdx = clampFreeIdx(veh, props.viewScale, rangeSel.anchorIdx, idx)
}

function emitDispatch(vehId: string, drvId: string, sd: string, ed: string, st: string, et: string): void {
  emit('dispatchRange', {
    vehicleId: vehId,
    driverId: drvId,
    startDate: sd,
    endDate: ed,
    startTime: st,
    endTime: et
  })
}

function commitRangeSelection(): void {
  if (!rangeSel.active) return
  const p = computeRangeParams()
  const vehId = rangeSel.vehicleId
  const drvId = rangeSel.driverId
  clearRangeSelection()
  emitDispatch(vehId, drvId, p.startDate, p.endDate, p.startTime, p.endTime)
}

function onGlobalMouseUp(): void {
  if (!rangeSel.active || !rangeSel.isDragging) return
  rangeSel.isDragging = false
  if (rangeSel.anchorIdx !== rangeSel.endIdx) {
    commitRangeSelection()
  } else {
    rangeSel.isPinned = true
  }
}

function onGlobalKeyDown(e: KeyboardEvent): void {
  if (e.key === 'Escape' && rangeSel.active) {
    clearRangeSelection()
  }
}

onMounted(() => {
  if (typeof window !== 'undefined') {
    window.addEventListener('mouseup', onGlobalMouseUp)
    window.addEventListener('keydown', onGlobalKeyDown)
  }
})

onBeforeUnmount(() => {
  if (typeof window !== 'undefined') {
    window.removeEventListener('mouseup', onGlobalMouseUp)
    window.removeEventListener('keydown', onGlobalKeyDown)
  }
})
</script>
