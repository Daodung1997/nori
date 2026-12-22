<template>
  <div class="table-wrap">
    <table class="tbl tbl-matrix" data-testid="tbl_dispatch_board">
      <thead>
        <tr>
          <th class="sticky left-0 z-10 min-w-[155px] sm:min-w-[195px] lg:min-w-[235px] !bg-[#EFF6FF]">
            {{
              mode === 'mat_veh'
                ? bi('🚘 Xe', '🚘 車両', '🚘 Vehicle')
                : mode === 'mat_drv'
                  ? bi('👤 Tài xế', '👤 運転手', '👤 Driver')
                  : bi('🏢 Khách hàng', '🏢 顧客', '🏢 Customer')
            }}
          </th>
          <th
            v-for="day in matrixDays"
            :key="day.iso"
            class="min-w-[96px] !text-center"
            :class="day.iso === filterDate ? '!bg-[#1D4ED8] !text-white' : ''"
          >
            {{ day.label }}{{ day.iso === filterDate ? ' ★' : '' }}
          </th>
        </tr>
      </thead>
      <tbody>
        <tr v-if="!matrixRows.length">
          <td colspan="31" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
        </tr>
        <tr v-for="row in matrixRows" :key="row.id">
          <td class="sticky left-0 z-10 !bg-white">
            <template v-if="mode === 'mat_veh'">
              <b>{{ row.plate }}</b>
              <span class="badge text-[10px] ml-1">{{ row.branch }}</span>
              <div class="muted text-[11px]">{{ row.model }} (≥{{ row.minLicense }})</div>
            </template>
            <template v-else-if="mode === 'mat_drv'">
              <div class="flex items-center gap-1 flex-wrap">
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
              <div class="leading-snug">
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
          </td>
          <td
            v-for="cell in row.cells"
            :key="cell.date"
            class="text-[11px] align-top !p-1.5"
            :class="matrixCellClass(row, cell)"
          >
            <template v-if="mode === 'mat_veh' && cell.maint">
              <div class="font-bold text-[10.5px]">
                🔴 {{ maintTypeLabel(cell.maint.type) }}
              </div>
              <div class="text-[9.5px]">
                {{ shortDate(cell.maint.from) }}→{{ shortDate(cell.maint.to) }}
              </div>
            </template>
            <template v-else-if="mode === 'mat_veh' && (row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length">
              <div class="font-bold text-[10.5px]">🔑 {{ bi('Nổ máy', '始動要', 'Warm-up') }} ({{ row.idleDays }}d)</div>
            </template>
            <template v-else-if="mode === 'mat_drv' && cell.leave">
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
                <div class="cursor-pointer mb-0.5" @click="emit('edit', bk.id)">
                  <b>
                    {{ bk.bookingNo || bk.id }} {{ (bk.passenger || '').split(' ')[0] }}
                    <span v-if="bk.mailSent && (bk.type !== 'fixed' || bk.status === 'sub_assigned')">✉️</span>
                    <span v-if="bk.status === 'sub_assigned'">🔄</span>
                  </b>
                  <div class="text-[10px] opacity-85">
                    <template v-if="mode === 'mat_veh'">
                      {{ bk.driverName || '' }}
                    </template>
                    <template v-else-if="mode === 'mat_drv'">
                      {{ bk.vehiclePlate || '' }}
                    </template>
                    <template v-else>
                      {{ [bk.vehiclePlate, bk.driverName].filter(Boolean).join(' · ') || (bk.start && bk.end ? `${bk.start}–${bk.end}` : '') }}
                    </template>
                  </div>
                </div>
              </div>
              <div v-if="mode === 'mat_drv'" class="mt-1">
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
              <div v-if="mode === 'mat_cus' && cell.monthlyOff" class="mt-0.5 text-[9.5px] font-bold text-[#0F766E]">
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
  </div>
</template>

<script setup lang="ts">
import { useNori } from '~/composables/useNori'
import type { DayColumnHeader, MatrixCell, MatrixRowDto } from '~/types/dispatch'

const props = defineProps<{
  mode: 'mat_veh' | 'mat_drv' | 'mat_cus'
  matrixDays: DayColumnHeader[]
  matrixRows: MatrixRowDto[]
  filterDate: string
}>()

const emit = defineEmits<{
  edit: [id: string]
}>()

const { TODAY, bi, shortDate, msgText, leaveTypeLabel, leaveSessionLabel, maintTypeLabel } = useNori()

function matrixCellClass(row: MatrixRowDto, cell: MatrixCell): string {
  if (props.mode === 'mat_veh') {
    if (cell.maint) return '!bg-[#FEE2E2] text-[#991B1B]'
    if ((row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length) return '!bg-[#FEF3C7] text-[#92400E]'
  } else if (props.mode === 'mat_drv') {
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
