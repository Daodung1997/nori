<template>
  <div data-testid="section_matrix_30d">
    <!-- Instructional & Quick-Scope Strip -->
    <div class="px-4 py-2 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2 text-[12px]">
      <div class="flex flex-wrap items-center gap-2">
        <span class="font-extrabold text-slate-800">
          {{ scopeHeaderTitle }}
        </span>
        <span class="badge info text-[10.5px]">
          {{ matrixRows.length }} {{ bi('dòng trên trang', '行表示中', 'rows shown') }}
        </span>
      </div>
      <div class="text-[11.5px] font-bold text-blue-700">
        👆 {{ bi(
          'Kéo chuột qua một dải ô ngày (hoặc click ngày đầu → click ngày cuối) để mở form điều phối · Click mã chuyến có sẵn để chỉnh sửa',
          '日付セルをドラッグ（または開始日→終了日をクリック）して配車登録 · 既存予約をクリックして編集',
          'Drag across day cells (or click start → end day) to dispatch range · Click an existing booking to edit'
        ) }}
      </div>
    </div>

    <!-- Live Range Selection Floating Action Bar -->
    <div
      v-if="rangeSel.active"
      data-testid="bar_matrix_range_selection"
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
          ({{ bi(
            'Di chuột & click ô kết thúc trên cùng hàng để chọn cả dải ngày, hoặc mở form điều xe ngay',
            '同じ行の終了日セルをクリックして範囲確定、または今すぐ配車フォームを開く',
            'Move & click end day on same row to complete range, or open form now'
          ) }})
        </span>
      </div>
      <div class="flex items-center gap-1.5">
        <button
          type="button"
          data-testid="btn_confirm_matrix_range"
          class="h-7 px-3 rounded-lg border-0 bg-white text-blue-700 hover:bg-blue-50 font-extrabold text-[11.5px] cursor-pointer transition-colors"
          @click="commitRangeSelection"
        >
          ＋ {{ bi('Mở form điều xe dải này', 'この期間で配車フォームを開く', 'Dispatch Selected Range') }}
        </button>
        <button
          type="button"
          data-testid="btn_cancel_matrix_range"
          class="h-7 px-2.5 rounded-lg border border-white/35 bg-blue-700/60 hover:bg-blue-800 text-white font-bold text-[11.5px] cursor-pointer transition-colors"
          @click="clearRangeSelection"
        >
          ✕ {{ bi('Bỏ chọn', '解除', 'Cancel') }}
        </button>
      </div>
    </div>

    <NoriDispatchTableScroll
      :key="`mat-${scope}`"
      :allow-compact="true"
      :always-show-bar="true"
      :focus-label="bi('Ngày chọn ★', '選択日★', 'Target Date ★')"
    >
      <table class="tbl tbl-matrix" data-testid="tbl_dispatch_board">
        <thead>
          <tr>
            <th class="sticky left-0 z-10 min-w-[195px] sm:min-w-[235px] lg:min-w-[265px] !bg-[#EFF6FF]">
              {{ stickyColumnHeader }}
            </th>
            <th
              v-for="day in matrixDays"
              :key="day.iso"
              class="min-w-[96px] !text-center"
              :class="day.iso === filterDate ? '!bg-[#1D4ED8] !text-white' : ''"
              :data-scroll-focus="day.iso === filterDate ? 'true' : undefined"
            >
              {{ day.label }}{{ day.iso === filterDate ? ' ★' : '' }}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="!matrixRows.length">
            <td colspan="31" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <tr v-for="row in matrixRows" :key="rowUid(row)">
            <td class="sticky left-0 z-10 !bg-white">
              <div class="flex items-start justify-between gap-1.5">
                <div class="min-w-0 flex-1">
                  <template v-if="rowKindOf(row) === 'mat_veh'">
                    <div class="flex items-center gap-1 flex-wrap">
                      <span v-if="scope === 'all'" class="px-1.5 py-0.2 rounded bg-blue-100 text-blue-800 text-[9.5px] font-extrabold">
                        🚘 {{ bi('XE', '車両', 'VEH') }}
                      </span>
                      <b>{{ row.plate }}</b>
                      <span class="badge text-[10px]">{{ row.branch }}</span>
                    </div>
                    <div class="muted text-[11px] mt-0.5">
                      {{ row.model }} (≥{{ row.minLicense }})
                      <template v-if="row.paired_driver_name"> · 👤 {{ row.paired_driver_name }}</template>
                    </div>
                  </template>

                  <template v-else-if="rowKindOf(row) === 'mat_drv'">
                    <div class="flex items-center gap-1 flex-wrap">
                      <span v-if="scope === 'all'" class="px-1.5 py-0.2 rounded bg-violet-100 text-violet-800 text-[9.5px] font-extrabold">
                        👤 {{ bi('TÀI XẾ', '運転手', 'DRV') }}
                      </span>
                      <b>{{ row.name }}</b>
                      <span class="badge info text-[10px]">{{ row.license }}</span>
                    </div>
                    <div class="mt-0.5 flex gap-1 flex-wrap">
                      <span v-for="lg in (row.langs || [])" :key="lg" class="badge teal text-[10px]">{{ lg }}</span>
                      <span
                        v-if="row.checked_in_today"
                        class="inline-flex items-center px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-800 border border-emerald-300 text-[10px] font-bold"
                      >
                        ✅ {{ row.checkin_time_today }}
                      </span>
                      <span
                        v-else
                        class="inline-flex items-center px-1.5 py-0.2 rounded bg-rose-600 text-white text-[10px] font-extrabold animate-pulse"
                      >
                        🚨 {{ bi('Chưa Check-in', '未出勤', 'No Check-in') }}
                      </span>
                    </div>
                    <div class="muted text-[11px] mt-0.5">
                      {{ row.branch }} · {{ row.default_plate || bi('Dự phòng', '予備', 'Backup') }}
                    </div>
                  </template>

                  <template v-else>
                    <div class="flex items-center gap-1 flex-wrap leading-snug">
                      <span v-if="scope === 'all'" class="px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-800 text-[9.5px] font-extrabold">
                        🏢 {{ bi('KHÁCH', '顧客', 'CUS') }}
                      </span>
                      <b>{{ row.customer_name || row.name }}</b>
                    </div>
                    <div class="mt-0.5 flex gap-1 flex-wrap items-center">
                      <span v-if="row.customerCode" class="badge info text-[10px]">{{ row.customerCode }}</span>
                      <span class="badge text-[10px]" :class="row.profileType === 'corp' ? 'teal' : ''">
                        {{ row.profileType === 'corp' ? bi('🏢 DN', '🏢 法人', '🏢 Corp') : bi('👤 Cá nhân', '👤 個人', '👤 Indiv') }}
                      </span>
                      <span v-if="row.branch" class="badge text-[10px]">{{ row.branch }}</span>
                      <span
                        v-if="row.rentalModel === 'fixed' || row.rentalModel === 'shared'"
                        class="badge text-[10px]"
                        :class="row.rentalModel === 'fixed' ? 'ok' : 'teal'"
                      >
                        {{ row.rentalModel === 'fixed' ? bi('Xe cố định', '月極専属', 'Dedicated') : bi('Xe chung', '部署共有', 'Shared') }}
                      </span>
                    </div>
                    <div class="muted text-[11px] mt-0.5">
                      <template v-if="row.pairedPlate || row.pairedDriver">
                        🚘 {{ [row.pairedPlate, row.pairedDriver].filter(Boolean).join(' · ') }}
                      </template>
                      <template v-else-if="row.phone">
                        📞 {{ row.phone }}
                      </template>
                      <template v-else>
                        {{ bi(`${row.monthTripCount || 0} chuyến trong kỳ`, `期間内 ${row.monthTripCount || 0} 便`, `${row.monthTripCount || 0} trip(s) in period`) }}
                      </template>
                    </div>
                  </template>
                </div>

                <button
                  type="button"
                  class="btn btn-sm btn-primary !h-6 !px-2 !text-[10.5px] shrink-0"
                  :data-testid="`btn_matrix_quick_disp_${rowKindOf(row)}_${row.id}`"
                  :title="bi('Mở form điều phối cho dòng này', 'この対象で新規配車', 'New dispatch for this row')"
                  @click="quickDispatchRowOnDate(row, filterDate || TODAY)"
                >
                  ＋
                </button>
              </div>
            </td>

            <td
              v-for="(cell, dayIdx) in row.cells"
              :key="cell.date"
              class="text-[11px] align-top !p-1.5 transition-colors select-none"
              :class="[
                isCellSelected(rowUid(row), dayIdx)
                  ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300 cursor-pointer'
                  : matrixCellClass(row, cell),
                isDaySelectable(row, dayIdx) ? 'cursor-pointer hover:opacity-95' : 'cursor-not-allowed'
              ]"
              :data-testid="`cell_mat_${rowKindOf(row)}_${row.id}_${cell.date}`"
              @mousedown.prevent="onCellMouseDown($event, row, dayIdx)"
              @mouseenter="onCellMouseEnter(row, dayIdx)"
            >
              <template v-if="isCellSelected(rowUid(row), dayIdx)">
                <div class="font-extrabold text-[10.5px] text-white">
                  ✓ {{ shortDate(cell.date) }}
                </div>
                <div class="text-[9.5px] text-blue-100">
                  {{ bi('Đã chọn điều xe', '配車選択中', 'Selected') }}
                </div>
              </template>

              <template v-else-if="rowKindOf(row) === 'mat_veh' && cell.maint">
                <div class="font-bold text-[10.5px]">
                  🔴 {{ maintTypeLabel(cell.maint.type) }}
                </div>
                <div class="text-[9.5px]">
                  {{ shortDate(cell.maint.from) }}→{{ shortDate(cell.maint.to) }}
                </div>
              </template>

              <template v-else-if="rowKindOf(row) === 'mat_veh' && (row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length">
                <div class="font-bold text-[10.5px]">
                  🔑 {{ bi('Nổ máy', '始動要', 'Warm-up') }} ({{ row.idleDays }}d)
                </div>
              </template>

              <template v-else-if="rowKindOf(row) === 'mat_drv' && cell.leave">
                <div class="font-bold text-[10.5px]">
                  🟠 {{ leaveTypeLabel(cell.leave.type) }}
                </div>
                <div class="text-[9.5px]">
                  {{ leaveSessionLabel(cell.leave.session) }}
                </div>
              </template>

              <template v-else-if="cell.trips.length">
                <div
                  v-for="(bk, idx) in cell.trips"
                  :key="bk.id"
                >
                  <div
                    v-if="idx > 0"
                    class="border-t border-dashed border-[#94A3B8] my-0.5 text-[9.5px] font-extrabold text-[#1D4ED8]"
                  >
                    {{ bi('+ chuyến kế', '+ 次便', '+ next trip') }}
                  </div>
                  <div
                    class="cursor-pointer mb-0.5 rounded px-1 py-0.5 hover:bg-black/5"
                    :title="bi('Click để sửa chuyến này', 'クリックして予約を編集', 'Click to edit booking')"
                    @mousedown.stop
                    @click.stop="emit('edit', bk.id)"
                  >
                    <b>
                      {{ bk.bookingNo || bk.id }} {{ (bk.passenger || '').split(' ')[0] }}
                      <span v-if="bk.mailSent && (bk.type !== 'fixed' || bk.status === 'sub_assigned')">✉️</span>
                      <span v-if="bk.status === 'sub_assigned'">🔄</span>
                    </b>
                    <div class="text-[10px] opacity-85">
                      <template v-if="rowKindOf(row) === 'mat_veh'">
                        {{ bk.driverName || '' }}
                      </template>
                      <template v-else-if="rowKindOf(row) === 'mat_drv'">
                        {{ bk.vehiclePlate || '' }}
                      </template>
                      <template v-else>
                        {{ [bk.vehiclePlate, bk.driverName].filter(Boolean).join(' · ') || (bk.start && bk.end ? `${bk.start}–${bk.end}` : '') }}
                      </template>
                    </div>
                  </div>
                </div>
                <div v-if="rowKindOf(row) === 'mat_drv'" class="mt-1">
                  <span
                    v-if="cell.checked_in"
                    class="inline-block px-1 py-0.2 rounded bg-emerald-100 text-emerald-900 border border-emerald-300 text-[9.5px] font-bold"
                  >
                    ✅ {{ (cell.checkin_time || '').slice(0, 5) }}
                  </span>
                  <span
                    v-else-if="cell.uncheckin_alert"
                    class="inline-block px-1.5 py-0.2 rounded bg-rose-600 text-white text-[9.5px] font-extrabold animate-pulse"
                  >
                    🚨 {{ bi('Chưa CI', '未出勤', 'No CI') }}
                  </span>
                </div>
                <div v-if="rowKindOf(row) === 'mat_cus' && cell.monthlyOff" class="mt-0.5 text-[9.5px] font-bold text-[#0F766E]">
                  🏖️ {{ bi('Xe cố định nghỉ', '専属運休', 'Fixed car off') }}
                </div>
              </template>

              <template v-else-if="cell.monthlyOff">
                <div class="font-bold text-[10.5px]">🏖️ {{ bi('Báo nghỉ', '運休連絡', 'Reported Off') }}</div>
              </template>

              <template v-else>
                <div class="muted text-center">—</div>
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
import type {
  DayColumnHeader,
  DispatchPrefillPayload,
  MatrixCell,
  MatrixEntityKind,
  MatrixRowDto,
  MatrixScopeOption
} from '~/types/dispatch'

const props = defineProps<{
  scope: MatrixScopeOption
  matrixDays: DayColumnHeader[]
  matrixRows: MatrixRowDto[]
  filterDate: string
}>()

const emit = defineEmits<{
  edit: [id: string]
  dispatchRange: [payload: DispatchPrefillPayload]
}>()

const { TODAY, bi, shortDate, msgText, leaveTypeLabel, leaveSessionLabel, maintTypeLabel } = useNori()

const scopeHeaderTitle = computed(() => {
  if (props.scope === 'mat_veh') return bi('🚘 Lưới 30 ngày · Theo Xe', '🚘 30日表 · 車両別', '🚘 30-Day Grid · By Vehicle')
  if (props.scope === 'mat_drv') return bi('👤 Lưới 30 ngày · Theo Tài xế', '👤 30日表 · 運転手別', '👤 30-Day Grid · By Driver')
  if (props.scope === 'mat_cus') return bi('🏢 Lưới 30 ngày · Theo Khách hàng', '🏢 30日表 · 顧客別', '🏢 30-Day Grid · By Customer')
  return bi('🌐 Lưới 30 ngày · Tất cả (Xe · Tài xế · Khách hàng)', '🌐 30日表 · すべて（車両・運転手・顧客）', '🌐 30-Day Grid · All (Vehicles · Drivers · Customers)')
})

const stickyColumnHeader = computed(() => {
  if (props.scope === 'mat_veh') return bi('🚘 Xe', '🚘 車両', '🚘 Vehicle')
  if (props.scope === 'mat_drv') return bi('👤 Tài xế', '👤 運転手', '👤 Driver')
  if (props.scope === 'mat_cus') return bi('🏢 Khách hàng', '🏢 顧客', '🏢 Customer')
  return bi('🌐 Đối tượng (Xe / TX / KH)', '🌐 対象（車両・運転手・顧客）', '🌐 Entity (Veh / Drv / Cus)')
})

function rowKindOf(row: MatrixRowDto): MatrixEntityKind {
  if (row.rowKind) return row.rowKind
  return props.scope === 'all' ? 'mat_veh' : props.scope
}

function rowUid(row: MatrixRowDto): string {
  return `${rowKindOf(row)}:${row.id}`
}

function rowDisplayLabel(row: MatrixRowDto): string {
  const kind = rowKindOf(row)
  if (kind === 'mat_veh') return `🚘 ${row.plate || row.id}`
  if (kind === 'mat_drv') return `👤 ${row.name || row.id}`
  return `🏢 ${row.customer_name || row.name || row.id}`
}

function buildPrefillForRow(row: MatrixRowDto, startDate: string, endDate: string): DispatchPrefillPayload {
  const kind = rowKindOf(row)
  if (kind === 'mat_veh') {
    return {
      startDate,
      endDate,
      startTime: '08:00',
      endTime: '17:00',
      vehicleId: row.id,
      driverId: row.pairedDriverId || row.paired_driver_id || ''
    }
  }
  if (kind === 'mat_drv') {
    return {
      startDate,
      endDate,
      startTime: '08:00',
      endTime: '17:00',
      driverId: row.id,
      vehicleId: row.defaultVehicleId || row.default_vehicle_id || ''
    }
  }
  return {
    startDate,
    endDate,
    startTime: '08:00',
    endTime: '17:00',
    cusSelect: `PROF:${row.id}`,
    passenger: row.customer_name || row.name || '',
    vehicleId: row.pairedVehicleId || '',
    driverId: row.pairedDriverId || ''
  }
}

function quickDispatchRowOnDate(row: MatrixRowDto, isoDate: string): void {
  clearRangeSelection()
  emit('dispatchRange', buildPrefillForRow(row, isoDate, isoDate))
}

const rangeSel = reactive({
  active: false,
  rowKey: '',
  rowLabel: '',
  anchorIdx: 0,
  endIdx: 0,
  isDragging: false,
  isPinned: false,
  prefillRow: null as MatrixRowDto | null
})

watch(
  () => [props.scope, props.filterDate, props.matrixRows],
  () => {
    if (!rangeSel.isDragging || !props.matrixRows.some(r => rowUid(r) === rangeSel.rowKey)) {
      clearRangeSelection()
    }
  }
)

function clearRangeSelection(): void {
  rangeSel.active = false
  rangeSel.isDragging = false
  rangeSel.isPinned = false
  rangeSel.rowKey = ''
  rangeSel.prefillRow = null
}

function isCellSelected(rKey: string, idx: number): boolean {
  if (!rangeSel.active || rangeSel.rowKey !== rKey) return false
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  return idx >= lo && idx <= hi
}

function isDaySelectable(row: MatrixRowDto, idx: number): boolean {
  const cell = row.cells[idx]
  if (!cell) return false
  const kind = rowKindOf(row)
  if (kind === 'mat_veh' && cell.maint) return false
  if (kind === 'mat_drv' && cell.leave) return false
  return true
}

function clampSelectableIdx(row: MatrixRowDto, anchor: number, target: number): number {
  if (target === anchor) return anchor
  const step = target > anchor ? 1 : -1
  let lastValid = anchor
  for (let cur = anchor + step; step > 0 ? cur <= target : cur >= target; cur += step) {
    if (!isDaySelectable(row, cur)) break
    lastValid = cur
  }
  return lastValid
}

function computeRangeDates() {
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  const startDate = props.matrixDays[lo]?.iso || props.filterDate || TODAY
  const endDate = props.matrixDays[hi]?.iso || startDate
  return {
    startDate,
    endDate,
    count: hi - lo + 1
  }
}

const rangeSummary = computed(() => {
  if (!rangeSel.active) return { countLabel: '', windowLabel: '' }
  const p = computeRangeDates()
  return {
    countLabel: bi(`${p.count} ngày`, `${p.count}日間`, `${p.count}d`),
    windowLabel: p.startDate === p.endDate ? p.startDate : `${p.startDate} → ${p.endDate}`
  }
})

function onCellMouseDown(e: MouseEvent, row: MatrixRowDto, idx: number): void {
  if (e.button !== 0) return
  if (!isDaySelectable(row, idx)) {
    clearRangeSelection()
    return
  }
  const rKey = rowUid(row)
  if (rangeSel.active && rangeSel.isPinned && rangeSel.rowKey === rKey) {
    rangeSel.endIdx = clampSelectableIdx(row, rangeSel.anchorIdx, idx)
    commitRangeSelection()
    return
  }
  rangeSel.active = true
  rangeSel.rowKey = rKey
  rangeSel.rowLabel = rowDisplayLabel(row)
  rangeSel.anchorIdx = idx
  rangeSel.endIdx = idx
  rangeSel.isDragging = true
  rangeSel.isPinned = false
  rangeSel.prefillRow = row
}

function onCellMouseEnter(row: MatrixRowDto, idx: number): void {
  if (!rangeSel.active || (!rangeSel.isDragging && !rangeSel.isPinned)) return
  if (rangeSel.rowKey !== rowUid(row)) return
  rangeSel.endIdx = clampSelectableIdx(row, rangeSel.anchorIdx, idx)
}

function commitRangeSelection(): void {
  if (!rangeSel.active || !rangeSel.prefillRow) return
  const row = rangeSel.prefillRow
  const p = computeRangeDates()
  clearRangeSelection()
  emit('dispatchRange', buildPrefillForRow(row, p.startDate, p.endDate))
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

function matrixCellClass(row: MatrixRowDto, cell: MatrixCell): string {
  const kind = rowKindOf(row)
  if (kind === 'mat_veh') {
    if (cell.maint) return '!bg-[#FEE2E2] text-[#991B1B]'
    if ((row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length) return '!bg-[#FEF3C7] text-[#92400E]'
  } else if (kind === 'mat_drv') {
    if (cell.leave) return '!bg-[#FFEDD5] text-[#9A3412]'
    if (cell.uncheckin_alert) return '!bg-rose-50 ring-2 ring-inset ring-rose-500'
  }
  if (!cell.trips.length) {
    if (cell.monthlyOff) return '!bg-[#CCFBF1] text-[#0F766E]'
    if (cell.date === props.filterDate) return '!bg-[#EFF6FF]/60'
    return ''
  }
  if (cell.trips.some(x => x.status === 'need_sub' || x.colorState === 'yellow' || x.status === 'pending_corp')) {
    return '!bg-[#FEF9C3]'
  }
  if (cell.trips.some(x => x.colorState === 'keep')) return '!bg-[#F1F5F9]'
  return '!bg-[#DCFCE7]'
}
</script>
