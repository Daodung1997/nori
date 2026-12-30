<template>
  <div class="field full space-y-2.5">
    <!-- 1. Pale-Yellow BU Substitute Detection Banner (Fixed Contracts) -->
    <div
      v-if="buPreview.isFixedContract"
      data-testid="bar_disp_bu_preview"
      class="rounded-lg px-3 py-2 border text-[12px] flex flex-wrap items-center justify-between gap-2 transition-colors"
      :class="buPreview.isSubstitute
        ? 'bg-[#FEFCE8] border-[#FDE047] text-[#854D0E]'
        : 'bg-[#ECFDF5] border-[#A7F3D0] text-[#065F46]'"
    >
      <div class="min-w-0 flex-1 leading-snug">
        <template v-if="buPreview.isSubstitute">
          <b class="font-extrabold">
            🔄 {{ subKindTitle }}
          </b>
          <span class="ml-1">
            — {{ bi(
              `Khác với cặp cố định trên HĐ (${fixedPairLabel}) · Lịch điều phối sẽ hiển thị màu Vàng nhạt (BU).`,
              `契約固定ペア（${fixedPairLabel}）から変更中 · 配車表では薄黄色 (BU) で強調表示されます。`,
              `Differs from contract fixed pair (${fixedPairLabel}) · Highlighted in Pale Yellow (BU).`
            ) }}
          </span>
        </template>
        <template v-else>
          <b class="font-extrabold">
            🟢 {{ bi('Đúng cặp Xe & Tài xế cố định trên Hợp đồng', '契約の専属車両・運転手ペアと一致', 'Matches Contract Fixed Vehicle & Driver') }}:
          </b>
          <span class="ml-1 font-semibold">{{ fixedPairLabel }}</span>
        </template>
      </div>
      <button
        v-if="buPreview.isSubstitute"
        type="button"
        data-testid="btn_disp_restore_fixed_pair"
        class="h-7 px-2.5 rounded-md border border-[#EAB308] bg-white hover:bg-[#FEF9C3] text-[#713F12] font-extrabold text-[11px] cursor-pointer shrink-0 transition-colors"
        @click="emit('restoreFixedPair')"
      >
        ↩ {{ bi('Khôi phục Xe & TX cố định', '固定ペアに戻す', 'Restore Fixed Pair') }}
      </button>
    </div>

    <!-- 2. Google Calendar-Style Recurring Series Scope Selector (Contract Bookings) -->
    <div
      v-if="hasContractSeries"
      data-testid="sec_disp_series_scope"
      class="rounded-xl border border-blue-200 bg-slate-50/90 p-3 space-y-2.5"
    >
      <div class="flex flex-wrap items-center justify-between gap-2">
        <div class="text-[12.2px] font-extrabold text-slate-800">
          📅 {{ bi(
            'Phạm vi áp dụng chỉnh sửa chuỗi lịch Hợp đồng (Kiểu Google Calendar)',
            '月間契約スケジュールの編集適用範囲（Googleカレンダー方式）',
            'Contract Schedule Edit Scope (Google Calendar Style)'
          ) }}
        </div>
        <span class="px-2 py-0.5 rounded-full bg-blue-100 text-blue-800 text-[10.5px] font-extrabold">
          {{ scopeSummaryBadge }}
        </span>
      </div>

      <!-- 3 Scope Mode Buttons -->
      <div class="grid grid-cols-1 md:grid-cols-3 gap-1.5">
        <button
          type="button"
          data-testid="btn_series_scope_single"
          class="text-left px-2.5 py-2 rounded-lg border text-[11.5px] cursor-pointer transition-all"
          :class="scope === 'SINGLE'
            ? 'bg-blue-600 text-white border-blue-700 font-extrabold shadow-xs'
            : 'bg-white text-slate-700 border-slate-300 hover:bg-slate-100 font-semibold'"
          @click="emit('update:scope', 'SINGLE')"
        >
          <div>1. {{ bi('Chỉ ngày này', 'この日のみ', 'This Day Only') }}</div>
          <div class="text-[10px] opacity-85 mt-0.5">{{ anchorDate }}</div>
        </button>

        <button
          type="button"
          data-testid="btn_series_scope_range"
          class="text-left px-2.5 py-2 rounded-lg border text-[11.5px] cursor-pointer transition-all"
          :class="scope === 'RANGE'
            ? 'bg-blue-600 text-white border-blue-700 font-extrabold shadow-xs'
            : 'bg-white text-slate-700 border-slate-300 hover:bg-slate-100 font-semibold'"
          @click="onSelectRangeScope"
        >
          <div>2. {{ bi('Nhiều ngày / Từ ngày A → B', '期間 A → B ／ 複数日選択', 'Date Range A → B / Multi-Day') }}</div>
          <div class="text-[10px] opacity-85 mt-0.5">
            {{ bi('Chọn khoảng ngày hoặc bật/tắt từng ngày', '期間・曜日・個別日を一括更新', 'Pick range, weekdays, or toggle specific days') }}
          </div>
        </button>

        <button
          type="button"
          data-testid="btn_series_scope_following"
          class="text-left px-2.5 py-2 rounded-lg border text-[11.5px] cursor-pointer transition-all"
          :class="scope === 'FOLLOWING'
            ? 'bg-blue-600 text-white border-blue-700 font-extrabold shadow-xs'
            : 'bg-white text-slate-700 border-slate-300 hover:bg-slate-100 font-semibold'"
          @click="emit('update:scope', 'FOLLOWING')"
        >
          <div>3. {{ bi('Ngày này & các chuyến tiếp theo', 'この日以降の全予定', 'This & Following Trips') }}</div>
          <div class="text-[10px] opacity-85 mt-0.5">
            {{ anchorDate }} → {{ contractEnd || bi('Cuối HĐ', '契約終了日', 'Contract End') }}
          </div>
        </button>
      </div>

      <!-- Scope 2: Date Range A -> B + Quick Presets + Clickable Individual Date Chips -->
      <div v-if="scope === 'RANGE'" class="rounded-lg bg-white border border-slate-200 p-2.5 space-y-2">
        <div class="grid grid-cols-1 md:grid-cols-2 gap-2.5">
          <div>
            <label class="!h-[20px] !min-h-[20px] flex items-center text-[11px] font-bold text-slate-700 mb-1">
              {{ bi('Từ ngày (A)', '開始日 (A)', 'From Date (A)') }}
            </label>
            <NoriDatePicker
              :model-value="rangeFrom"
              test-id="inp_series_range_from"
              @update:model-value="emit('update:rangeFrom', $event)"
            />
          </div>
          <div>
            <div class="flex items-center justify-between !h-[20px] !min-h-[20px] mb-1 gap-1">
              <label class="text-[11px] font-bold text-slate-700 truncate">
                {{ bi('Đến ngày (B)', '終了日 (B)', 'To Date (B)') }}
              </label>
              <div class="flex items-center gap-1 shrink-0">
                <button
                  type="button"
                  data-testid="btn_series_preset_eow"
                  class="nr-field-tag border border-slate-300 bg-slate-50 hover:bg-blue-50 text-slate-700"
                  @click="applyQuickRange('week')"
                >
                  {{ bi('Hết tuần', '今週末', 'End of Week') }}
                </button>
                <button
                  type="button"
                  data-testid="btn_series_preset_eom"
                  class="nr-field-tag border border-slate-300 bg-slate-50 hover:bg-blue-50 text-slate-700"
                  @click="applyQuickRange('month')"
                >
                  {{ bi('Cuối tháng', '月末まで', 'End of Month') }}
                </button>
              </div>
            </div>
            <NoriDatePicker
              :model-value="rangeTo"
              test-id="inp_series_range_to"
              @update:model-value="emit('update:rangeTo', $event)"
            />
          </div>
        </div>

        <!-- Weekday filter & VN holiday toggle -->
        <div class="flex flex-wrap items-center justify-between gap-2 pt-1 border-t border-slate-100 text-[11px]">
          <div class="flex flex-wrap items-center gap-1">
            <span class="font-bold text-slate-600 mr-1">{{ bi('Lọc Thứ:', '曜日:', 'Days:') }}</span>
            <button
              type="button"
              class="nr-field-tag border border-slate-300 bg-white hover:bg-blue-50 text-slate-700"
              @click="emit('update:weekdays', ['mon', 'tue', 'wed', 'thu', 'fri'])"
            >
              T2–T6
            </button>
            <button
              type="button"
              class="nr-field-tag border border-slate-300 bg-white hover:bg-blue-50 text-slate-700"
              @click="emit('update:weekdays', ['mon', 'tue', 'wed', 'thu', 'fri', 'sat'])"
            >
              T2–T7
            </button>
            <button
              type="button"
              class="nr-field-tag border border-slate-300 bg-white hover:bg-blue-50 text-slate-700"
              @click="emit('update:weekdays', ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'])"
            >
              {{ bi('Cả tuần', '毎日', 'All') }}
            </button>
          </div>
          <label class="inline-flex items-center gap-1.5 cursor-pointer font-semibold text-slate-700">
            <input
              type="checkbox"
              :checked="skipVnHolidays"
              @change="emit('update:skipVnHolidays', ($event.target as HTMLInputElement).checked)"
            >
            <span>🇻🇳 {{ bi('Trừ ngày Lễ VN', 'ベトナム祝日を除く', 'Skip VN Holidays') }}</span>
          </label>
        </div>

        <!-- Clickable Individual Date Chips -->
        <div v-if="candidateDates.length" class="pt-1">
          <div class="text-[10.5px] font-bold text-slate-600 mb-1">
            {{ bi(
              `Chạm để bật/tắt từng ngày cụ thể (Đang chọn ${activeRangeDates.length}/${candidateDates.length} ngày):`,
              `日付チップをクリックして個別ON/OFF（${activeRangeDates.length}/${candidateDates.length}日選択中）:`,
              `Click chips to toggle specific dates (${activeRangeDates.length}/${candidateDates.length} selected):`
            ) }}
          </div>
          <div class="flex flex-wrap gap-1 max-h-[86px] overflow-y-auto pr-1">
            <button
              v-for="iso in candidateDates"
              :key="iso"
              type="button"
              :data-testid="`chip_series_date_${iso}`"
              class="px-2 py-0.5 rounded-md border text-[10.5px] font-bold cursor-pointer transition-colors"
              :class="excludedDates.includes(iso)
                ? 'bg-slate-100 text-slate-400 border-slate-200 line-through'
                : 'bg-blue-600 text-white border-blue-700'"
              @click="toggleExcludedDate(iso)"
            >
              {{ iso.slice(5) }}
            </button>
          </div>
        </div>
      </div>

      <!-- Scope 3: Following trips option to also update Contract Master defaults -->
      <div
        v-if="scope === 'FOLLOWING'"
        class="rounded-lg bg-white border border-slate-200 px-3 py-2 text-[11.5px]"
      >
        <label class="inline-flex items-center gap-2 cursor-pointer font-semibold text-slate-800">
          <input
            type="checkbox"
            data-testid="chk_series_update_contract_defaults"
            :checked="updateContractDefaults"
            @change="emit('update:updateContractDefaults', ($event.target as HTMLInputElement).checked)"
          >
          <span>
            {{ bi(
              'Cập nhật luôn làm mặc định mới trên Hợp đồng gốc (giờ đón/trả, lộ trình, hoặc cặp Xe – Tài xế cố định)',
              '契約マスタの既定値（時刻・ルート・専属車両／運転手）も同時に更新する',
              'Also update Contract Master defaults (pickup/end time, route, or fixed vehicle/driver pair)'
            ) }}
          </span>
        </label>
      </div>

      <!-- Selective Dirty-Fields Preview & Conflict Policy (when Scope is RANGE or FOLLOWING) -->
      <div
        v-if="scope !== 'SINGLE'"
        data-testid="bar_disp_dirty_fields"
        class="rounded-lg bg-blue-50/90 border border-blue-200 px-2.5 py-2 flex flex-wrap items-center justify-between gap-2 text-[11.2px]"
      >
        <div class="flex flex-wrap items-center gap-1.5 min-w-0">
          <span class="font-extrabold text-blue-900">
            🎯 {{ bi('Trường cập nhật hàng loạt:', '一括更新項目:', 'Fields to batch-update:') }}
          </span>
          <template v-if="dirtyFields.length">
            <span
              v-for="fk in dirtyFields"
              :key="fk"
              class="px-1.5 py-0.2 rounded bg-blue-600 text-white font-extrabold text-[10.5px]"
            >
              {{ dirtyFieldLabel(fk) }}
            </span>
            <span class="text-slate-600 text-[10.5px]">
              ({{ bi('giữ nguyên trường khác & chuyến đã chạy', '他項目・完了便は保護', 'keeps other fields & completed trips') }})
            </span>
          </template>
          <span v-else class="text-amber-800 font-semibold">
            {{ bi('Hãy thay đổi ít nhất 1 thông tin bên dưới (Giờ, Tài xế, Xe, Lộ trình...)', '下の項目（時刻・運転手・車両・ルート等）を変更してください', 'Modify at least 1 field below (Time, Driver, Vehicle, Route...)') }}
          </span>
        </div>

        <div class="flex items-center gap-1.5 shrink-0">
          <span class="text-[10.5px] font-bold text-slate-700">{{ bi('Khi trùng lịch:', '重複時:', 'On conflict:') }}</span>
          <select
            :value="conflictPolicy"
            data-testid="sel_series_conflict_policy"
            class="h-6 rounded border border-slate-300 bg-white px-1.5 text-[10.8px] font-semibold text-slate-800"
            @change="emit('update:conflictPolicy', ($event.target as HTMLSelectElement).value as SeriesConflictPolicy)"
          >
            <option value="STRICT">{{ bi('Báo lỗi & dừng để kiểm tra', 'エラー表示して中断', 'Stop & show conflict') }}</option>
            <option value="SKIP_CONFLICTS">{{ bi('Cập nhật ngày trống & bỏ qua ngày trùng', '可能日のみ更新（重複スキップ）', 'Update free days & skip conflicts') }}</option>
          </select>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useNori } from '~/composables/useNori'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import { endOfMonthIso, endOfWeekIso } from '~/lib/dispatchSchedulePresets'
import type {
  FixedContractSubPreview,
  SeriesConflictPolicy,
  SeriesDirtyFieldKey,
  SeriesEditScope
} from '~/lib/dispatchSeriesHelpers'

const props = defineProps<{
  hasContractSeries: boolean
  anchorDate: string
  contractStart: string
  contractEnd: string
  buPreview: FixedContractSubPreview
  scope: SeriesEditScope
  rangeFrom: string
  rangeTo: string
  weekdays: string[]
  skipVnHolidays: boolean
  candidateDates: string[]
  excludedDates: string[]
  conflictPolicy: SeriesConflictPolicy
  updateContractDefaults: boolean
  dirtyFields: SeriesDirtyFieldKey[]
}>()

const emit = defineEmits<{
  'update:scope': [val: SeriesEditScope]
  'update:rangeFrom': [val: string]
  'update:rangeTo': [val: string]
  'update:weekdays': [val: string[]]
  'update:skipVnHolidays': [val: boolean]
  'update:excludedDates': [val: string[]]
  'update:conflictPolicy': [val: SeriesConflictPolicy]
  'update:updateContractDefaults': [val: boolean]
  restoreFixedPair: []
}>()

const { bi } = useNori()

const fixedPairLabel = computed(() =>
  [props.buPreview.fixedVehiclePlate, props.buPreview.fixedDriverName].filter(Boolean).join(' · ') || '—'
)

const subKindTitle = computed(() => {
  switch (props.buPreview.kind) {
    case 'BOTH':
      return bi('Đang đổi cả Xe & Tài xế (BU)', '車両・運転手とも変更中 (BU)', 'Changing Both Vehicle & Driver (BU)')
    case 'VEHICLE':
      return bi('Đang đổi Xe sử dụng (BU)', '使用車両を変更中 (BU)', 'Changing Vehicle (BU)')
    case 'DRIVER':
      return bi('Đang đổi Tài xế lái thay (BU)', '担当運転手を変更中 (BU)', 'Changing Substitute Driver (BU)')
    default:
      return bi('Đổi Xe/Tài xế (BU)', '代替配車 (BU)', 'Substitute (BU)')
  }
})

const activeRangeDates = computed(() =>
  props.candidateDates.filter(d => !props.excludedDates.includes(d))
)

const scopeSummaryBadge = computed(() => {
  if (props.scope === 'SINGLE') {
    return bi('1 ngày đang chọn', 'この1日のみ', '1 selected day')
  }
  if (props.scope === 'RANGE') {
    return bi(`${activeRangeDates.value.length} ngày được chọn`, `${activeRangeDates.value.length}日対象`, `${activeRangeDates.value.length} day(s)`)
  }
  return bi('Từ ngày này về sau', 'この日以降すべて', 'This & following')
})

function onSelectRangeScope(): void {
  emit('update:scope', 'RANGE')
  if (!props.rangeFrom) emit('update:rangeFrom', props.anchorDate)
  if (!props.rangeTo || props.rangeTo <= props.anchorDate) {
    const eom = endOfMonthIso(props.anchorDate)
    const capped = props.contractEnd && eom > props.contractEnd ? props.contractEnd : eom
    emit('update:rangeTo', capped >= props.anchorDate ? capped : props.anchorDate)
  }
}

function applyQuickRange(kind: 'week' | 'month'): void {
  const base = props.rangeFrom || props.anchorDate
  const rawEnd = kind === 'week' ? endOfWeekIso(base) : endOfMonthIso(base)
  const capped = props.contractEnd && rawEnd > props.contractEnd ? props.contractEnd : rawEnd
  emit('update:rangeTo', capped >= base ? capped : base)
  emit('update:excludedDates', [])
}

function toggleExcludedDate(iso: string): void {
  if (props.excludedDates.includes(iso)) {
    emit('update:excludedDates', props.excludedDates.filter(x => x !== iso))
  } else {
    emit('update:excludedDates', [...props.excludedDates, iso])
  }
}

function dirtyFieldLabel(fk: SeriesDirtyFieldKey): string {
  switch (fk) {
    case 'time':
      return bi('Giờ đón/trả', '運行時刻', 'Time')
    case 'driver':
      return bi('Tài xế', '運転手', 'Driver')
    case 'vehicle':
      return bi('Xe sử dụng', '車両', 'Vehicle')
    case 'passenger':
      return bi('Hành khách', '乗客', 'Passenger')
    case 'route':
      return bi('Lộ trình & Maps', 'ルート・地図', 'Route & Maps')
    case 'color_state':
      return bi('Trạng thái màu', '状態', 'State')
    case 'payment':
      return bi('Thanh toán', '精算区分', 'Payment')
  }
}
</script>
