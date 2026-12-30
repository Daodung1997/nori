<template>
  <!-- VIEW 1: DAILY SCHEDULE -->
  <NoriDispatchTableScroll v-if="mode === 'day'">
    <table class="tbl tbl-sticky-action" data-testid="tbl_dispatch_board">
      <thead>
        <tr>
          <th class="sticky-col-left">{{ bi('Mã Booking', '予約番号', 'Booking ID') }}</th>
          <th>{{ bi('Ngày chạy', '運行日', 'Trip Date') }}</th>
          <th>{{ bi('Khung giờ', '時間帯', 'Time Slot') }}</th>
          <th>{{ bi('Hành khách', '乗客名', 'Passenger') }}</th>
          <th>{{ bi('Lộ trình', 'ルート', 'Route') }}</th>
          <th>{{ bi('Thanh toán', '決済・集金', 'Payment') }}</th>
          <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
          <th>{{ bi('Loại hình thuê', '契約区分', 'Rental Type') }}</th>
          <th>{{ bi('Tài xế', '運転手', 'Driver') }}</th>
          <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
          <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
          <th>{{ bi('Email xác nhận', '確定メール', 'Confirmation Email') }}</th>
          <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
        </tr>
      </thead>
      <tbody>
        <tr v-if="!dayRows.length">
          <td colspan="13" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
        </tr>
        <tr
          v-for="b in dayRows"
          :key="b.id"
          :class="[
            b.ui_status === 'need_sub' && !b.is_monthly_off ? 'row-warn' : '',
            b.is_monthly_off ? 'row-teal' : '',
            isSubRow(b) && !b.is_monthly_off && b.ui_status !== 'need_sub' ? 'row-sub-bu' : ''
          ]"
        >
          <td class="whitespace-nowrap sticky-col-left">
            <span class="badge info">{{ b.bookingNo || b.id }}</span>
            <span
              v-if="b.is_multi_leg && !b.is_monthly_off"
              class="badge teal ml-1"
              :title="bi('Xe chạy nối chuyến (nhiều chuyến trong ngày)', '同日に複数便（連続運行）あり', 'Multi-leg vehicle with multiple trips today')"
            >+</span>
          </td>
          <td class="whitespace-nowrap">{{ b.date }}{{ b.endDate && b.endDate !== b.date ? ` → ${b.endDate}` : '' }}</td>
          <td class="whitespace-nowrap"><b>{{ b.start }} – {{ b.end }}</b></td>
          <td class="min-w-[130px] max-w-[180px]">
            <b>{{ b.passenger }}</b>
            <div v-if="b.isWalkIn" class="text-[11px] muted">📞 {{ b.guestPhone || '—' }}</div>
          </td>
          <td class="min-w-[155px] max-w-[230px]">{{ tri(b, 'route') }}</td>
          <td class="max-w-[135px] font-semibold leading-snug" :class="b.paymentType === 'cash' ? 'text-[#B91C1C]' : 'text-[#15803D]'">
            {{ paymentDisplay(b) }}
          </td>
          <td><span class="badge">{{ branchName(b.branch, branchList) }}</span></td>
          <td>
            <span class="badge" :class="b.type === 'fixed' ? 'info' : 'teal'">
              {{ b.isWalkIn ? bi('Khách vãng lai', 'ビジター', 'Walk-in') : b.type === 'fixed' ? bi('Xe cố định', '月極専属', 'Dedicated') : b.type === 'shared' ? bi('Xe chung', '部署共有', 'Shared') : bi('Theo chuyến', 'スポット', 'Per-Trip') }}
            </span>
          </td>
          <td
            class="max-w-[165px] leading-snug"
            :class="b.driverId && !b.is_monthly_off && !b.driverCheckedIn && (b.date || TODAY) <= TODAY ? '!bg-rose-50/90 ring-1 ring-inset ring-rose-300' : ''"
          >
            <div class="flex items-center gap-1 flex-wrap">
              <b>{{ b.driver_name || '—' }}</b>
              <span
                v-if="isDriverSub(b)"
                class="inline-flex items-center px-1.5 py-0.2 rounded bg-[#FEF9C3] text-[#854D0E] border border-[#FDE047] text-[10px] font-extrabold"
                :title="b.fixed_driver_name ? bi(`Lái thay cho TX cố định: ${b.fixed_driver_name}`, `専属運転手 ${b.fixed_driver_name} の代替`, `Substitute for fixed driver: ${b.fixed_driver_name}`) : ''"
              >
                🔄 {{ bi('Lái thay', '代替運', 'Sub Drv') }}
              </span>
              <span v-if="b.driver_on_leave" class="badge orange">🟠</span>
            </div>
            <div v-if="b.driverId && !b.is_monthly_off" class="mt-1">
              <span
                v-if="b.driverCheckedIn"
                class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded bg-emerald-50 text-emerald-800 border border-emerald-300 text-[10.5px] font-bold"
                :title="bi(
                  `Đã Check-in lúc ${b.driverCheckinTime} | App: ${b.driver_checkin_app_address || '—'} | Xe: ${b.driver_checkin_vehicle_address || '—'}`,
                  `${b.driverCheckinTime} チェックイン済 | アプリ位置: ${b.driver_checkin_app_address || '—'}`,
                  `Checked in at ${b.driverCheckinTime} | App GPS: ${b.driver_checkin_app_address || '—'}`
                )"
              >
                ✅ {{ bi(`Check-in ${b.driverCheckinTime}`, `出勤 ${b.driverCheckinTime}`, `CI ${b.driverCheckinTime}`) }}
              </span>
              <span
                v-else-if="(b.date || TODAY) <= TODAY"
                class="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-rose-600 text-white text-[10.5px] font-extrabold shadow-xs animate-pulse"
                data-testid="badge_driver_uncheckin"
              >
                🚨 {{ bi('CHƯA CHECK-IN', '未チェックイン', 'NOT CHECKED IN') }}
              </span>
            </div>
          </td>
          <td class="whitespace-nowrap">
            <b>{{ b.plate_no || '—' }}</b>
            <span
              v-if="isVehicleSub(b)"
              class="inline-flex items-center ml-1 px-1.5 py-0.2 rounded bg-[#FEF9C3] text-[#854D0E] border border-[#FDE047] text-[10px] font-extrabold"
              :title="b.fixed_vehicle_plate ? bi(`Đổi từ xe cố định HĐ: ${b.fixed_vehicle_plate}`, `専属車両 ${b.fixed_vehicle_plate} の代替`, `Substitute for fixed vehicle: ${b.fixed_vehicle_plate}`) : ''"
            >
              🔄 {{ bi('Xe BU', '代替車', 'Sub Veh') }}
            </span>
            <span v-if="b.vehicle_on_maint" class="badge danger ml-1">🔴</span>
          </td>
          <td>
            <div class="flex flex-col gap-1 items-start">
              <span v-if="b.is_overdue && (b.overdue_kind === 'UNFINISHED_ONBOARD' || b.overdue_kind === 'UNFINISHED_PICKUP')" class="badge warn">
                ⏰ {{ bi('Quá hạn chưa chốt ca', '超過・未完了', 'Overdue Unfinished') }}
              </span>
              <span v-else-if="b.is_overdue" class="badge danger">
                ⚠️ {{ bi('Hết ngày chưa đón', '未乗車のまま超過', 'Overdue Unpicked') }}
              </span>
              <span v-else-if="b.is_monthly_off" class="badge teal">
                🏖️ {{ bi('Báo nghỉ', '運休連絡', 'Reported Off') }}
              </span>
              <span v-else-if="b.ui_status === 'need_sub'" class="badge warn">
                🟡 {{ bi('Cần xe thay thế', '代替手配要', 'Needs Replacement') }}
              </span>
              <span v-else-if="b.colorState === 'keep'" class="badge">
                ⚪ {{ bi('Giữ chỗ tạm', '仮予約', 'Tentative Hold') }}
              </span>
              <span v-else-if="b.colorState === 'yellow' || b.ui_status === 'pending_corp'" class="badge warn">
                🟡 {{ bi('Chờ bổ sung', '要確認', 'Pending') }}
              </span>
              <span
                v-else-if="isSubRow(b)"
                data-testid="badge_dispatch_sub_bu"
                class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-[#FEF9C3] text-[#854D0E] border border-[#FDE047] text-[11px] font-extrabold"
                :title="subRowTooltip(b)"
              >
                🔄 {{ subRowBadgeLabel(b) }}
              </span>
              <span v-else class="badge ok">
                🟢 {{ bi('Đủ thông tin', '手配完了', 'Confirmed') }}
              </span>

              <span
                v-if="!b.is_monthly_off && b.trip_step"
                class="text-[10.5px] font-bold px-1.5 py-0.2 rounded border"
                :class="tripStepChipClass(b.trip_step)"
              >
                {{ tripStepDisplay(b.trip_step) }}
              </span>
            </div>
          </td>
          <td class="whitespace-nowrap">
            <template v-if="b.type === 'fixed'">
              <template v-if="b.ui_status === 'sub_assigned'">
                <span v-if="b.mailSent" class="badge ok">✉️ {{ bi('Đã gửi (BU)', '送信済 (BU)', 'Sent (BU)') }}</span>
                <button
                  v-else
                  type="button"
                  class="btn btn-sm !h-6 !text-[11px]"
                  :disabled="sendingMailId === b.id"
                  @click="emit('sendMail', b.id)"
                >
                  {{ sendingMailId === b.id ? '⏳ ...' : `📧 ${bi('Gửi TB đổi xe', '代替通知送信', 'Send BU Notice')}` }}
                </button>
              </template>
              <span v-else class="muted">—</span>
            </template>
            <template v-else-if="b.isWalkIn && !b.guestEmail">
              <span class="muted">—</span>
            </template>
            <template v-else>
              <span v-if="b.mailSent" class="badge ok">✉️ {{ bi('Đã gửi', '送信済', 'Sent') }}</span>
              <button
                v-else
                type="button"
                class="btn btn-sm !h-6 !text-[11px]"
                :disabled="sendingMailId === b.id"
                @click="emit('sendMail', b.id)"
              >
                {{ sendingMailId === b.id ? '⏳ ...' : `📧 ${bi('Gửi xác nhận', '確定通知', 'Send Email')}` }}
              </button>
            </template>
          </td>
          <td class="whitespace-nowrap">
            <div class="flex gap-1.5 flex-nowrap">
              <button
                type="button"
                class="btn btn-sm"
                :class="b.ui_status === 'need_sub' && !b.is_monthly_off ? 'btn-warn' : ''"
                @click="emit('edit', b.id)"
              >
                {{ b.ui_status === 'need_sub' && !b.is_monthly_off ? bi('🔄 Đổi xe', '🔄 車両変更', '🔄 Reassign') : bi('✏️ Sửa', '✏️ 編集', '✏️ Edit') }}
              </button>
              <button
                v-if="b.type === 'fixed' && b.vehicleId && !b.is_overdue"
                type="button"
                class="btn btn-sm"
                :class="b.is_monthly_off ? 'btn-teal' : ''"
                @click="emit('toggleMonthlyOff', b)"
              >
                {{ b.is_monthly_off ? bi('↩️ Hủy nghỉ', '運休解除', 'Undo Off') : bi('🏖️ Báo nghỉ', '運休登録', 'Report Off') }}
              </button>
              <template v-if="b.is_overdue">
                <button
                  type="button"
                  class="btn btn-sm btn-primary"
                  @click="emit('quickResolve', { id: b.id, action: 'COMPLETE', km: b.gps_service_km })"
                >
                  ✅ {{ bi('Chốt xong', '完了確定', 'Complete') }}
                </button>
                <button
                  type="button"
                  class="btn btn-sm btn-danger"
                  @click="emit('quickResolve', { id: b.id, action: 'NO_SHOW_CANCEL' })"
                >
                  🚫 {{ bi('Hủy No-Show', '未乗車取消', 'No-Show') }}
                </button>
              </template>
            </div>
          </td>
        </tr>
      </tbody>
    </table>
  </NoriDispatchTableScroll>

  <!-- VIEW 2: DRAFTS (WITH MULTI-SELECT CHECKBOXES & BATCH DELETE) -->
  <div v-else>
    <NoriBulkActionBar
      :count="draftBulk.selectedCount.value"
      :busy="deletingDrafts"
      :label="bi('Đơn nháp đã chọn để xóa hàng loạt', '一括削除する下書き予約を選択中', 'Draft bookings selected for batch deletion')"
      :delete-label="bi(`Xóa ${draftBulk.selectedCount.value} đơn nháp`, `${draftBulk.selectedCount.value}件の下書きを削除`, `Delete ${draftBulk.selectedCount.value} Draft(s)`)"
      @clear="draftBulk.clearSelection"
      @delete-selected="onClickBatchDeleteDrafts"
    />

    <NoriDispatchTableScroll>
      <table class="tbl tbl-sticky-action" data-testid="tbl_dispatch_board">
        <thead>
          <tr>
            <th class="nr-chk-cell sticky-col-left">
              <input
                type="checkbox"
                class="nr-row-chk"
                data-testid="chk_select_all_drafts"
                :checked="draftBulk.allOnPageSelected.value"
                :indeterminate.prop="draftBulk.someOnPageSelected.value"
                :disabled="!draftRows.length"
                @change="draftBulk.toggleAllOnPage"
              >
            </th>
            <th>{{ bi('Mã Booking', '予約番号', 'Booking ID') }}</th>
            <th>{{ bi('Ngày chạy', '運行日', 'Trip Date') }}</th>
            <th>{{ bi('Khung giờ', '時間帯', 'Time Slot') }}</th>
            <th>{{ bi('Hành khách', '乗客名', 'Passenger') }}</th>
            <th>{{ bi('Lộ trình', 'ルート', 'Route') }}</th>
            <th>{{ bi('Thanh toán', '決済・集金', 'Payment') }}</th>
            <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
            <th>{{ bi('Tài xế', '運転手', 'Driver') }}</th>
            <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
            <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
            <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="!draftRows.length">
            <td colspan="12" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <tr
            v-for="b in draftRows"
            :key="b.id"
            :class="draftBulk.isSelected(b.id) ? 'is-row-selected' : 'row-warn'"
          >
            <td class="nr-chk-cell sticky-col-left">
              <input
                type="checkbox"
                class="nr-row-chk"
                :data-testid="`chk_draft_${b.id}`"
                :checked="draftBulk.isSelected(b.id)"
                @change="draftBulk.toggleOne(b.id)"
              >
            </td>
            <td class="whitespace-nowrap"><span class="badge">{{ b.bookingNo || b.id }}</span></td>
            <td class="whitespace-nowrap">{{ b.date || '—' }}{{ b.endDate && b.endDate !== b.date ? ` → ${b.endDate}` : '' }}</td>
            <td class="whitespace-nowrap"><b>{{ b.start && b.end ? `${b.start} – ${b.end}` : '—' }}</b></td>
            <td class="min-w-[130px] max-w-[180px]">
              <b v-if="b.passenger">{{ b.passenger }}</b>
              <span v-else class="muted">—</span>
              <div v-if="b.isWalkIn" class="text-[11px] muted">📞 {{ b.guestPhone || '—' }}</div>
            </td>
            <td class="min-w-[155px] max-w-[230px]">{{ tri(b, 'route') || '—' }}</td>
            <td class="whitespace-nowrap font-semibold" :class="b.paymentType === 'cash' ? 'text-[#B91C1C]' : 'text-[#15803D]'">
              {{ paymentDisplay(b) }}
            </td>
            <td><span class="badge">{{ branchName(b.branch, branchList) }}</span></td>
            <td class="whitespace-nowrap">
              <b v-if="b.driver_name">{{ b.driver_name }}</b>
              <span v-else class="muted">{{ bi('Chưa gán', '未割当', 'Unassigned') }}</span>
            </td>
            <td class="whitespace-nowrap">
              <b v-if="b.plate_no">{{ b.plate_no }}</b>
              <span v-else class="muted">{{ bi('Chưa gán', '未割当', 'Unassigned') }}</span>
            </td>
            <td><span class="badge warn">📝 {{ bi('Đơn nháp', '下書き', 'Draft') }}</span></td>
            <td class="whitespace-nowrap">
              <div class="flex gap-1.5 flex-nowrap">
                <button type="button" class="btn btn-sm btn-primary" @click="emit('edit', b.id)">
                  ✏️ {{ bi('Hoàn thiện', '編集・確定', 'Complete') }}
                </button>
                <button type="button" class="btn btn-sm btn-danger" @click="emit('deleteDraft', b)">
                  🗑️ {{ bi('Xóa', '削除', 'Delete') }}
                </button>
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </NoriDispatchTableScroll>
  </div>
</template>

<script setup lang="ts">
import { toRef, watch } from 'vue'
import NoriBulkActionBar from '~/components/nori/NoriBulkActionBar.vue'
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useBulkSelection } from '~/composables/useBulkSelection'
import { useNori } from '~/composables/useNori'
import type { BookingRowDto, BranchRow, QuickResolvePayload } from '~/types/dispatch'

const props = defineProps<{
  mode: 'day' | 'draft'
  dayRows: BookingRowDto[]
  draftRows: BookingRowDto[]
  branchList: BranchRow[]
  sendingMailId: string | null
  deletingDrafts?: boolean
}>()

const emit = defineEmits<{
  edit: [id: string]
  toggleMonthlyOff: [row: BookingRowDto]
  sendMail: [id: string]
  deleteDraft: [row: BookingRowDto]
  batchDeleteDrafts: [payload: { ids: string[], clear: () => void }]
  quickResolve: [payload: QuickResolvePayload]
}>()

const { TODAY, bi, tri, msgText, branchName } = useNori()

const draftRowsRef = toRef(props, 'draftRows')
const draftBulk = useBulkSelection(draftRowsRef, r => r.id)

watch(
  () => props.mode,
  () => {
    draftBulk.clearSelection()
  }
)

function onClickBatchDeleteDrafts(): void {
  if (!draftBulk.selectedIds.value.length) return
  emit('batchDeleteDrafts', {
    ids: [...draftBulk.selectedIds.value],
    clear: draftBulk.clearSelection
  })
}

function paymentDisplay(b: BookingRowDto): string {
  if (b.paymentType === 'cash') {
    const amt = b.cashAmount || 0
    if (amt > 0) {
      const fmt = amt.toLocaleString('en-US')
      return bi(`Thu tiền mặt: ${fmt} ₫`, `現金精算: ${fmt} VND`, `Cash: ${fmt} VND`)
    }
    return bi('Thu tiền mặt', '現金精算', 'Cash Payment')
  }
  return bi('Công nợ', '請求書払い', 'Corporate Invoice')
}

function isSubRow(b: BookingRowDto): boolean {
  return b.ui_status === 'sub_assigned' || Boolean(b.is_substitute_bu)
}

function isDriverSub(b: BookingRowDto): boolean {
  const k = (b.substitute_kind || '').toUpperCase()
  return k === 'BOTH' || k === 'DRIVER'
}

function isVehicleSub(b: BookingRowDto): boolean {
  const k = (b.substitute_kind || '').toUpperCase()
  return k === 'BOTH' || k === 'VEHICLE'
}

function subRowBadgeLabel(b: BookingRowDto): string {
  switch ((b.substitute_kind || '').toUpperCase()) {
    case 'BOTH':
      return bi('Đổi Xe + TX (BU)', '車両・運転手変更 (BU)', 'Changed Veh + Drv (BU)')
    case 'VEHICLE':
      return bi('Đổi Xe (BU)', '代替車両 (BU)', 'Changed Vehicle (BU)')
    case 'DRIVER':
      return bi('Lái thay (BU)', '代替運転手 (BU)', 'Substitute Driver (BU)')
    default:
      return bi('Xe/TX thay thế (BU)', '代替配車 (BU)', 'Substitute (BU)')
  }
}

function subRowTooltip(b: BookingRowDto): string {
  const fixedPair = [b.fixed_vehicle_plate, b.fixed_driver_name].filter(Boolean).join(' · ')
  if (!fixedPair) return ''
  return bi(
    `Cặp cố định trên Hợp đồng: ${fixedPair}`,
    `契約上の固定ペア: ${fixedPair}`,
    `Contract fixed pair: ${fixedPair}`
  )
}

function tripStepDisplay(step?: string): string {
  switch ((step || '').toUpperCase()) {
    case 'PICKUP':
      return bi('🚗 Đang đi đón', '🚗 迎車中', '🚗 En Route')
    case 'ONBOARD':
      return bi('🧑‍💼 Khách trên xe', '🧑‍💼 乗車中', '🧑‍💼 On Board')
    case 'DONE':
      return bi('✅ Hoàn thành', '✅ 完了', '✅ Completed')
    default:
      return bi('⏳ Chưa đón', '⏳ 未迎車', '⏳ Not Picked Up')
  }
}

function tripStepChipClass(step?: string): string {
  switch ((step || '').toUpperCase()) {
    case 'PICKUP':
      return 'bg-violet-50 text-violet-800 border-violet-200'
    case 'ONBOARD':
      return 'bg-blue-50 text-blue-800 border-blue-200'
    case 'DONE':
      return 'bg-emerald-50 text-emerald-800 border-emerald-200'
    default:
      return 'bg-slate-50 text-slate-600 border-slate-200'
  }
}
</script>
