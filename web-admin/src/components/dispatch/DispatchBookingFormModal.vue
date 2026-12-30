<template>
  <div
    v-if="modalOpen"
    class="nr-modal-backdrop"
    data-testid="dlg_dispatch_form"
    @click.self="!savingDispatch && closeModal()"
  >
    <div class="nr-modal nr-modal-xl">
      <div class="nr-modal-head">
        <div class="nr-modal-title">
          <span class="nr-modal-icon">
            <CalendarPlus class="w-5 h-5" />
          </span>
          <div class="min-w-0">
            <div>
              {{ editId
                ? bi('Cập nhật Lịch Điều phối Chuyến xe', '配車スケジュールの編集', 'Edit Dispatch Schedule')
                : bi('Tạo Lịch Điều phối Xe mới', '新規配車スケジュールの登録', 'Create New Dispatch Schedule')
              }}
            </div>
            <div class="nr-modal-sub">
              {{ bi('Hệ thống tự động kiểm tra xung đột giờ chạy, hạng bằng lái và lịch nghỉ/bảo dưỡng', '運行時間・免許区分・休暇・整備の重複を自動検証', 'Auto-validates schedule overlaps, license class, leave, and maintenance') }}
            </div>
          </div>
        </div>
        <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingDispatch" @click="closeModal">
          <X class="w-4 h-4" />
        </button>
      </div>
      <div class="nr-modal-body">
        <NoriFormLoading :loading="modalLoading" :submitting="savingDispatch" :rows="6">
          <div v-if="formErr" class="alert error">{{ formErr }}</div>
          <div class="form-grid">
            <div class="field">
              <label class="req">{{ bi('Khách hàng', '顧客', 'Customer') }}</label>
              <NoriMasterSelect
                v-model="form.cusSelect"
                :static-top-options="walkInTopOptions"
                clear-value="WALKIN"
                :disabled="form.lockedContract"
                :fetch-page="fetchDispatchCustomerPage"
                :resolve-selected="resolveDispatchCustomerOption"
                :placeholder="bi('-- Chọn khách hàng --', '-- 顧客を選択 --', '-- Select customer --')"
                :search-placeholder="bi('Tìm mã KH, tên công ty/cá nhân, SĐT...', '顧客コード・社名・氏名・電話で検索...', 'Search code, company/name, phone...')"
                test-id="sel_disp_cus"
                @change="onFormCustomerMasterChange"
              />
            </div>

            <div class="field">
              <label class="req">{{ bi('Tên hành khách / Đoàn', '乗客名・団体名', 'Passenger / Group Name') }}</label>
              <input
                v-model="form.passenger"
                class="input"
                :class="{ invalid: Boolean(err('passenger')) }"
                data-testid="inp_disp_passenger"
                :placeholder="bi('VD: Mr. Morita (OMORI)', '例: Mr. Morita (OMORI)', 'e.g. Mr. Morita (OMORI)')"
                maxlength="120"
                @input="onModalSubjectChange('passenger')"
                @blur="touch('passenger')"
              >
              <div v-if="err('passenger')" class="field-error">{{ err('passenger') }}</div>
            </div>

            <div v-if="isSelectedCustomerCorp" class="field">
              <label>{{ bi('Người sử dụng (Tài khoản trực thuộc)', '利用アカウント（任意）', 'Affiliated Account (Optional)') }}</label>
              <NoriMasterSelect
                v-model="form.userId"
                :disabled="form.lockedContract"
                :invalid="Boolean(passengerConflictMsg && form.userId)"
                :fetch-key="activeDispatchCusProfileId"
                :fetch-page="fetchDispatchMemberPage"
                :resolve-selected="resolveDispatchMemberOption"
                :placeholder="`— ${bi('Chọn người sử dụng', '利用者を選択', 'Select user')} —`"
                :search-placeholder="bi('Tìm mã TK, họ tên, SĐT, phòng ban...', 'アカウントID・氏名・電話・部署で検索...', 'Search account ID, name, phone, dept...')"
                test-id="sel_disp_user"
                @change="onFormUserMasterSelect"
              />
              <div v-if="passengerConflictMsg && form.userId" class="field-error">{{ passengerConflictMsg }}</div>
            </div>

            <div v-if="form.lockedContract" class="field full">
              <label>{{ bi('Hợp đồng (Đã cố định)', '対象契約（変更不可）', 'Contract (Locked)') }}</label>
              <div
                class="input !bg-[#F1F5F9] !text-[#334155] flex items-center font-semibold cursor-not-allowed"
                data-testid="lbl_disp_contract_ro"
              >
                {{ form.contractRoLabel }}
              </div>
            </div>

            <template v-if="form.cusSelect === 'WALKIN'">
              <div class="field">
                <label class="req">{{ bi('Số điện thoại khách', '顧客電話番号', 'Guest Phone Number') }}</label>
                <input
                  v-model="form.guestPhone"
                  class="input"
                  :class="{ invalid: Boolean(err('guestPhone')) }"
                  data-testid="inp_disp_guest_phone"
                  placeholder="090xxxxxxx"
                  maxlength="11"
                  @input="onModalSubjectChange('guestPhone')"
                  @blur="touch('guestPhone')"
                >
                <div v-if="err('guestPhone')" class="field-error">{{ err('guestPhone') }}</div>
              </div>
              <div class="field">
                <label>{{ bi('Email nhận xác nhận', '確認メール宛先', 'Confirmation Email') }}</label>
                <input
                  v-model="form.guestEmail"
                  class="input"
                  :class="{ invalid: Boolean(err('guestEmail')) }"
                  type="email"
                  data-testid="inp_disp_guest_email"
                  placeholder="guest@email.com"
                  maxlength="100"
                  @input="touch('guestEmail')"
                  @blur="touch('guestEmail')"
                >
                <div v-if="err('guestEmail')" class="field-error">{{ err('guestEmail') }}</div>
              </div>
              <div class="field full">
                <label>{{ bi('Ngôn ngữ gửi Email xác nhận', '確認メール送信言語', 'Confirmation Email Language') }}</label>
                <select v-model="form.guestLang" class="input" data-testid="sel_disp_guest_lang">
                  <option value="vi">🇻🇳 Tiếng Việt (VI)</option>
                  <option value="ja">🇯🇵 日本語 (JA)</option>
                  <option value="en">🇬🇧 English (EN)</option>
                </select>
              </div>
            </template>

            <div class="field">
              <div class="field-head">
                <label class="req">{{ bi('Ngày bắt đầu', '開始日', 'Start Date') }}</label>
                <div v-if="!editId" class="flex gap-1">
                  <button
                    type="button"
                    class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100"
                    data-testid="btn_disp_preset_today"
                    @click="applyQuickStartDate(TODAY)"
                  >
                    {{ bi('Hôm nay', '今日', 'Today') }}
                  </button>
                </div>
              </div>
              <NoriDatePicker
                v-model="form.date"
                :invalid="Boolean(err('date'))"
                test-id="inp_disp_start_date"
                @input="onModalWindowChange('date')"
                @blur="touch('date')"
              />
              <div v-if="err('date')" class="field-error">{{ err('date') }}</div>
            </div>
            <div class="field">
              <div class="field-head flex-wrap">
                <label class="req">{{ bi('Ngày kết thúc', '終了日', 'End Date') }}</label>
                <div v-if="!editId" class="flex gap-1 flex-wrap">
                  <button
                    type="button"
                    class="nr-field-tag border transition-colors"
                    :class="form.endDate === form.date ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
                    data-testid="btn_disp_preset_1day"
                    @click="applyQuickEndRange('single')"
                  >
                    {{ bi('1 ngày', '当日のみ', '1 Day') }}
                  </button>
                  <button
                    type="button"
                    class="nr-field-tag border transition-colors"
                    :class="form.endDate === endOfWeekIso(form.date) && form.endDate !== form.date ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
                    data-testid="btn_disp_preset_eow"
                    @click="applyQuickEndRange('week')"
                  >
                    {{ bi('Hết tuần', '今週末まで', 'End of Week') }}
                  </button>
                  <button
                    type="button"
                    class="nr-field-tag border transition-colors"
                    :class="form.endDate === endOfMonthIso(form.date) && form.endDate !== form.date ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
                    data-testid="btn_disp_preset_eom"
                    @click="applyQuickEndRange('month')"
                  >
                    {{ bi('Đến cuối tháng', '月末まで', 'End of Month') }}
                  </button>
                </div>
              </div>
              <NoriDatePicker
                v-model="form.endDate"
                :invalid="Boolean(err('endDate'))"
                test-id="inp_disp_end_date"
                @input="onModalWindowChange('endDate')"
                @blur="touch('endDate')"
              />
              <div v-if="err('endDate')" class="field-error">{{ err('endDate') }}</div>
            </div>

            <!-- Contract-Style Quick Operating Weekdays & End-of-Month Schedule Generator (Create Mode) -->
            <DispatchWeekdayPresetSection
              v-if="!editId"
              :weekdays="form.weekdays"
              :skip-vn-holidays="form.skipVnHolidays"
              :matched-dates="matchedTargetDates"
              :error-msg="err('weekdays')"
              @update:weekdays="form.weekdays = $event; onWeekdayFilterChange()"
              @update:skip-vn-holidays="form.skipVnHolidays = $event; onWeekdayFilterChange()"
              @apply-preset="applyWeekdayPreset"
              @apply-end-of-month="applyEndOfMonthWithWeekdays"
            />
            <div class="field">
              <label class="req">{{ bi('Giờ đón', '開始時刻', 'Pickup Time') }}</label>
              <NoriTimePicker
                v-model="form.start"
                :invalid="Boolean(err('start'))"
                test-id="inp_disp_start_time"
                @input="onModalWindowChange('start')"
                @blur="touch('start')"
              />
              <div v-if="err('start')" class="field-error">{{ err('start') }}</div>
            </div>
            <div class="field">
              <label class="req">{{ bi('Giờ kết thúc', '終了時刻', 'End Time') }}</label>
              <NoriTimePicker
                v-model="form.end"
                :invalid="Boolean(err('end'))"
                test-id="inp_disp_end_time"
                @input="onModalWindowChange('end')"
                @blur="touch('end')"
              />
              <div v-if="err('end')" class="field-error">{{ err('end') }}</div>
            </div>

            <div class="field full">
              <label class="req">{{ bi('Tài xế – Xe mặc định', '運転手・担当車両', 'Driver & Paired Vehicle') }}</label>
              <NoriMasterSelect
                v-model="form.driverId"
                :invalid="Boolean(err('driverId'))"
                :fetch-key="dispatchWindowKey"
                :fetch-page="fetchDispatchDriverPage"
                :resolve-selected="resolveDispatchDriverOption"
                :placeholder="`— ${bi('Chưa chọn (Có thể lưu nháp)', '未選択（下書き保存可）', 'Not Selected (Draft OK)')} —`"
                :search-placeholder="bi('Tìm mã TX, họ tên, SĐT, bằng lái, biển số...', '運転手ID・氏名・電話・免許・車番で検索...', 'Search driver ID, name, phone, license, plate...')"
                test-id="sel_disp_driver"
                @change="onFormDriverMasterChange"
                @blur="touch('driverId')"
              />
              <div v-if="err('driverId')" class="field-error">{{ err('driverId') }}</div>
            </div>

            <div class="field full">
              <label class="req">{{ bi('Xe sử dụng (Mặc định theo tài xế / Có thể đổi xe BU)', '使用車両（運転手の標準車／代替車へ変更可）', 'Vehicle (Paired Default / Override for BU)') }}</label>
              <NoriMasterSelect
                v-model="form.vehicleId"
                :invalid="Boolean(err('vehicleId'))"
                :fetch-key="dispatchWindowKey"
                :fetch-page="fetchDispatchVehiclePage"
                :resolve-selected="resolveDispatchVehicleOption"
                :placeholder="`— ${bi('Chưa chọn (Có thể lưu nháp)', '未選択（下書き保存可）', 'Not Selected (Draft OK)')} —`"
                :search-placeholder="bi('Tìm biển số, dòng xe, mã xe, chi nhánh...', '車両番号・車種・車両ID・拠点で検索...', 'Search plate, model, vehicle ID, branch...')"
                test-id="sel_disp_vehicle"
                @change="onFormVehicleMasterChange"
                @blur="touch('vehicleId')"
              />
              <div v-if="err('vehicleId')" class="field-error">{{ err('vehicleId') }}</div>
            </div>

            <div class="field">
              <label>{{ bi('Trạng thái', 'ステータス', 'Status') }}</label>
              <select v-model="form.colorState" class="input" data-testid="sel_disp_color_state">
                <option value="green">{{ bi('🟢 Đủ thông tin', '🟢 手配完了', '🟢 Confirmed') }}</option>
                <option value="yellow">{{ bi('🟡 Chờ bổ sung', '🟡 情報未確定', '🟡 Pending Info') }}</option>
                <option value="keep">{{ bi('⚪ Giữ chỗ tạm', '⚪ 仮予約', '⚪ Tentative Hold') }}</option>
              </select>
            </div>

            <div class="field">
              <label>{{ bi('Thanh toán / Thu tiền', '決済方法', 'Payment') }}</label>
              <select v-model="form.paymentType" class="input" data-testid="sel_disp_payment">
                <option value="invoice">{{ bi('Công nợ', '請求書払い', 'Corporate Invoice') }}</option>
                <option value="cash">{{ bi('Thu tiền mặt', '現金精算', 'Cash Payment') }}</option>
              </select>
            </div>

            <div v-if="form.paymentType === 'cash'" class="field full">
              <label class="req">{{ bi('Số tiền cần thu (VND)', '回収金額 (VND)', 'Cash Amount to Collect (VND)') }}</label>
              <NoriNumberInput
                v-model="form.cashAmount"
                string-model
                empty-as="empty"
                :show-zero-when-cleared-on-blur="false"
                class="input"
                :class="{ invalid: Boolean(err('cashAmount')) }"
                data-testid="inp_disp_cash_amount"
                placeholder="VD: 2,500,000"
                @input="touch('cashAmount')"
                @blur="touch('cashAmount')"
              />
              <div v-if="err('cashAmount')" class="field-error">{{ err('cashAmount') }}</div>
            </div>

            <NoriMultiStopRouteInput
              v-model:route-value="form.route"
              v-model:maps-url-value="form.mapsUrl"
              :route-error="err('route')"
              :maps-url-error="err('mapsUrl')"
              :bi="bi"
              @touch-route="touch('route')"
              @touch-maps-url="touch('mapsUrl')"
            />
          </div>
        </NoriFormLoading>
      </div>
      <div class="nr-modal-foot">
        <button type="button" class="btn nr-btn-cancel" data-testid="btn_disp_cancel" :disabled="savingDispatch" @click="closeModal">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </button>
        <button
          v-if="form.canSaveDraft"
          type="button"
          class="btn btn-warn nr-btn-secondary"
          data-testid="btn_disp_save_draft"
          :disabled="modalLoading || savingDispatch || Boolean(passengerConflictMsg)"
          @click="saveDispatch(true)"
        >
          <Loader2 v-if="savingDispatch && draftSaveMode" class="w-4 h-4 animate-spin shrink-0" />
          <FileEdit v-else class="w-4 h-4 shrink-0" />
          <span>{{ bi('Lưu nháp', '下書き保存', 'Save Draft') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-primary nr-btn-submit"
          data-testid="btn_disp_save"
          :disabled="modalLoading || savingDispatch || Boolean(passengerConflictMsg)"
          @click="saveDispatch(false)"
        >
          <Loader2 v-if="savingDispatch && !draftSaveMode" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingDispatch && !draftSaveMode ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu lịch điều phối', '配車を保存', 'Save Dispatch') }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, reactive, ref } from 'vue'
import { CalendarPlus, FileEdit, Loader2, Save, X } from 'lucide-vue-next'
import type { DispatchColorState, NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import { buildMultiStopGoogleMapsUrl, parseMultiStopRoute } from '~/lib/multiStopRoute'
import {
  ALL_WEEKDAY_KEYS,
  computeMatchedDispatchDates,
  endOfMonthIso,
  endOfWeekIso,
  weekdayKeyFromIso
} from '~/lib/dispatchSchedulePresets'
import DispatchWeekdayPresetSection from '~/components/dispatch/DispatchWeekdayPresetSection.vue'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect, { type MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import NoriMultiStopRouteInput from '~/components/nori/NoriMultiStopRouteInput.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'
import { useDispatchBookingSelects } from '~/composables/useDispatchBookingSelects'
import type {
  BookingDetailDto,
  DispatchPrefillPayload,
  FormDriverOption,
  FormMemberOption,
  FormProfileOption,
  FormVehicleOption,
  PassengerConflictDto
} from '~/types/dispatch'

const props = defineProps<{
  defaultDate: string
  filterBranch: string
}>()

const emit = defineEmits<{
  saved: [payload: { isDraft: boolean }]
  busyChange: [busy: boolean]
}>()

const { TODAY, bi, tri, msgText, toast, canDrive } = useNori()

const modalOpen = ref(false)
const modalLoading = ref(false)
const savingDispatch = ref(false)
const draftSaveMode = ref(false)
const editId = ref<string | null>(null)
const sourceCalendarId = ref('')
const editingBooking = ref<BookingDetailDto | null>(null)
const formErr = ref('')
let modalOptTimer: ReturnType<typeof setTimeout> | null = null

const formOptions = reactive({
  corp_profiles: [] as FormProfileOption[],
  ind_profiles: [] as FormProfileOption[],
  corp_members: [] as FormMemberOption[],
  available_drivers: [] as FormDriverOption[],
  available_vehicles: [] as FormVehicleOption[],
  passenger_conflict: null as PassengerConflictDto | null
})

const form = reactive({
  cusSelect: 'WALKIN',
  userId: '',
  passenger: '',
  lockedContract: false,
  contractRoLabel: '',
  canSaveDraft: true,
  guestPhone: '',
  guestEmail: '',
  guestLang: 'vi' as NoriLang,
  date: TODAY,
  endDate: TODAY,
  weekdays: ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'] as string[],
  skipVnHolidays: false,
  start: '08:00',
  end: '17:00',
  driverId: '',
  vehicleId: '',
  colorState: 'green' as DispatchColorState,
  paymentType: 'invoice' as 'invoice' | 'cash',
  cashAmount: '',
  route: '',
  mapsUrl: ''
})

const matchedTargetDates = computed<string[]>(() =>
  computeMatchedDispatchDates({
    startDate: form.date,
    endDate: form.endDate || form.date,
    weekdays: form.weekdays,
    skipVnHolidays: form.skipVnHolidays,
    isEdit: Boolean(editId.value)
  })
)

const activeTargetDatesCsv = computed<string>(() =>
  !editId.value && matchedTargetDates.value.length ? matchedTargetDates.value.join(',') : ''
)

const activeDispatchCusProfileId = computed(() =>
  form.cusSelect.startsWith('PROF:') ? form.cusSelect.slice(5) : ''
)

const {
  selectedProfileCache,
  selectedDriverCache,
  selectedVehicleCache,
  walkInTopOptions,
  fetchDispatchCustomerPage,
  resolveDispatchCustomerOption,
  fetchDispatchMemberPage,
  resolveDispatchMemberOption,
  fetchDispatchDriverPage,
  resolveDispatchDriverOption,
  fetchDispatchVehiclePage,
  resolveDispatchVehicleOption
} = useDispatchBookingSelects({
  editId,
  activeDispatchCusProfileId,
  getWindowParams: () => ({
    startDate: form.date,
    endDate: form.endDate,
    startTime: form.start,
    endTime: form.end,
    driverId: form.driverId,
    vehicleId: form.vehicleId,
    targetDatesCsv: activeTargetDatesCsv.value
  })
})

const selectedFormProfile = computed<FormProfileOption | null>(() => {
  if (!form.cusSelect.startsWith('PROF:')) return null
  const pid = form.cusSelect.slice(5)
  return (
    selectedProfileCache.value[pid]
    || formOptions.corp_profiles.find(p => p.id === pid)
    || formOptions.ind_profiles.find(p => p.id === pid)
    || null
  )
})

const selectedCorpMembers = computed(() => {
  const p = selectedFormProfile.value
  if (!p || p.type !== 'corp') return []
  return formOptions.corp_members.filter(m => m.customerProfileId === p.id || m.companyCode === p.code)
})

const isSelectedCustomerCorp = computed(() => {
  if (!activeDispatchCusProfileId.value) return false
  const p = selectedFormProfile.value
  if (p) return p.type === 'corp'
  return selectedCorpMembers.value.length > 0
})

const dispatchWindowKey = computed(() =>
  `${form.date}|${form.endDate || form.date}|${activeTargetDatesCsv.value}|${form.start}|${form.end}|${activeDispatchCusProfileId.value}|${editId.value || ''}`
)

function closeModal(): void {
  modalOpen.value = false
}

const passengerConflictMsg = computed<string>(() => {
  const pc = formOptions.passenger_conflict
  if (!pc) return ''
  if (pc.booking_no.startsWith('CAL-')) {
    return bi(
      `Trùng lịch khách tự tạo: "${pc.passenger_name}" đã lên lịch #${pc.booking_no} (${pc.start_time}–${pc.end_time}) ngày ${pc.date}. Vui lòng điều phối trực tiếp từ Lịch khách hàng.`,
      `顧客登録予定と重複：「${pc.passenger_name}」様は ${pc.date} ${pc.start_time}–${pc.end_time} に予定 #${pc.booking_no} を登録済です。顧客カレンダーから配車してください。`,
      `Customer schedule overlap: "${pc.passenger_name}" already scheduled #${pc.booking_no} (${pc.start_time}–${pc.end_time}) on ${pc.date}. Please dispatch from Customer Calendar.`
    )
  }
  return bi(
    `Trùng lịch khách hàng: "${pc.passenger_name}" đã có chuyến #${pc.booking_no} (${pc.start_time}–${pc.end_time}) ngày ${pc.date}.`,
    `乗客スケジュール重複：「${pc.passenger_name}」様は ${pc.date} ${pc.start_time}–${pc.end_time} に別便 #${pc.booking_no} があります。`,
    `Passenger overlap: "${pc.passenger_name}" already has trip #${pc.booking_no} (${pc.start_time}–${pc.end_time}) on ${pc.date}.`
  )
})

async function loadFormOptions(): Promise<void> {
  try {
    const existing = editingBooking.value
    const isWalkIn = !form.lockedContract && form.cusSelect === 'WALKIN'
    const cusProfileId = isWalkIn
      ? ''
      : form.cusSelect.startsWith('PROF:')
        ? form.cusSelect.slice(5)
        : (existing?.customer_profile_id || '')
    const profObj = selectedFormProfile.value
    const resolvedUserId = isWalkIn
      ? ''
      : profObj && profObj.type === 'individual'
        ? (profObj.primaryUserId || '')
        : (form.userId || (form.lockedContract && existing ? (existing.requester_account_id || '') : ''))

    const qs = buildQuery({
      start_date: form.date || TODAY,
      end_date: form.endDate || form.date || TODAY,
      start_time: form.start || '08:00',
      end_time: form.end || '17:00',
      target_dates: activeTargetDatesCsv.value || undefined,
      exclude_booking_id: editId.value || undefined,
      exclude_calendar_id: !editId.value && sourceCalendarId.value ? sourceCalendarId.value : undefined,
      include_driver_id: form.driverId || undefined,
      include_vehicle_id: form.vehicleId || undefined,
      customer_profile_id: cusProfileId || undefined,
      requester_account_id: resolvedUserId || undefined,
      passenger_name: form.passenger.trim() || undefined,
      is_walk_in: isWalkIn ? 'true' : 'false',
      guest_phone: isWalkIn ? (form.guestPhone.trim() || undefined) : undefined
    })
    const { status, envelope } = await apiRequest<{
      corp_profiles: FormProfileOption[]
      ind_profiles: FormProfileOption[]
      corp_members: FormMemberOption[]
      available_drivers: FormDriverOption[]
      available_vehicles: FormVehicleOption[]
      passenger_conflict?: PassengerConflictDto | null
    }>(`/dispatch/form-options${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      formOptions.corp_profiles = envelope.data.corp_profiles
      formOptions.ind_profiles = envelope.data.ind_profiles
      formOptions.corp_members = envelope.data.corp_members
      formOptions.available_drivers = envelope.data.available_drivers
      formOptions.available_vehicles = envelope.data.available_vehicles
      formOptions.passenger_conflict = envelope.data.passenger_conflict || null

      const nextProfCache = { ...selectedProfileCache.value }
      for (const p of [...envelope.data.corp_profiles, ...envelope.data.ind_profiles]) nextProfCache[p.id] = p
      selectedProfileCache.value = nextProfCache

      const nextDrvCache = { ...selectedDriverCache.value }
      for (const d of envelope.data.available_drivers) nextDrvCache[d.id] = d
      selectedDriverCache.value = nextDrvCache

      const nextVehCache = { ...selectedVehicleCache.value }
      for (const v of envelope.data.available_vehicles) nextVehCache[v.id] = v
      selectedVehicleCache.value = nextVehCache

      if (form.cusSelect.startsWith('PROF:') && !selectedProfileCache.value[form.cusSelect.slice(5)]) {
        await resolveDispatchCustomerOption(form.cusSelect)
      }
      if (form.driverId && !envelope.data.available_drivers.some(d => d.id === form.driverId)) {
        await resolveDispatchDriverOption(form.driverId)
      }
      if (form.vehicleId && !envelope.data.available_vehicles.some(v => v.id === form.vehicleId)) {
        await resolveDispatchVehicleOption(form.vehicleId)
      }
      if (formOptions.passenger_conflict) {
        touch('passenger')
        if (isWalkIn) touch('guestPhone')
      }
      if (form.driverId) touch('driverId')
      if (form.vehicleId) touch('vehicleId')
    }
  } catch {
    // handled by apiRequest
  }
}

type DispField = 'passenger' | 'guestPhone' | 'guestEmail' | 'date' | 'endDate' | 'weekdays' | 'start' | 'end' | 'driverId' | 'vehicleId' | 'cashAmount' | 'route' | 'mapsUrl'

const { touch, err, resetValidation, validateAll } = useFormValidation<DispField>(() => {
  const isDraft = draftSaveMode.value
  const isWalkIn = !form.lockedContract && form.cusSelect === 'WALKIN'
  const gPhone = form.guestPhone.trim()
  const cleanGPhone = gPhone.replace(/[-\s]/g, '')
  const gEmail = form.guestEmail.trim()
  const date = form.date
  const endDate = form.endDate || date
  const cashRaw = String(form.cashAmount || '').trim()
  const cashNum = Number(cashRaw)
  const dObj = form.driverId
    ? (selectedDriverCache.value[form.driverId] || formOptions.available_drivers.find(d => d.id === form.driverId) || null)
    : null
  const vObj = form.vehicleId
    ? (selectedVehicleCache.value[form.vehicleId] || formOptions.available_vehicles.find(v => v.id === form.vehicleId) || null)
    : null
  const maps = form.mapsUrl.trim()

  let drvConflictErr = ''
  if (!isDraft && dObj?.hasConflict) drvConflictErr = dObj.conflictReason || msgText('MSG-WEB-E01')

  let vehConflictErr = ''
  if (dObj && vObj && !canDrive(dObj.license, vObj.minLicense)) {
    vehConflictErr = `${msgText('MSG-WEB-E02')} (${dObj.name}: ${dObj.license} < ${vObj.plate}: ≥${vObj.minLicense})`
  } else if (!isDraft && vObj?.hasConflict) {
    vehConflictErr = vObj.conflictReason || msgText('MSG-WEB-E01')
  }

  return {
    passenger: !isDraft && !form.passenger.trim()
      ? msgText('MSG-COM-E02', ['Tên hành khách', '乗客名', 'Passenger Name'])
      : passengerConflictMsg.value,
    guestPhone: isWalkIn
      ? (!isDraft && !gPhone
          ? msgText('MSG-COM-E02', ['Số điện thoại khách', '顧客電話番号', 'Guest Phone Number'])
          : (gPhone && !/^[0-9]{9,11}$/.test(cleanGPhone) ? msgText('MSG-COM-E04') : passengerConflictMsg.value))
      : '',
    guestEmail: isWalkIn && gEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(gEmail) ? msgText('MSG-COM-E03') : '',
    date: !isDraft && !date ? msgText('MSG-COM-E02', ['Ngày đón', '乗車日', 'Pickup Date']) : '',
    endDate: date && endDate && endDate < date
      ? bi('Ngày kết thúc phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
      : '',
    weekdays: !editId.value && date && endDate && endDate >= date && matchedTargetDates.value.length === 0
      ? bi('Không có ngày nào khớp với các thứ đã chọn trong khoảng ngày này.', '指定期間内に選択した運行曜日に該当する日がありません。', 'No dates match the selected weekdays in this date range.')
      : '',
    start: !isDraft && !form.start ? msgText('MSG-COM-E02', ['Giờ đón', '開始時刻', 'Pickup Time']) : '',
    end: (!form.end || (form.start && form.end <= form.start))
      ? bi('Giờ kết thúc phải lớn hơn giờ đón.', '終了時刻は開始時刻より後にしてください。', 'End time must be after pickup time.')
      : '',
    driverId: !isDraft && !form.driverId ? msgText('MSG-COM-E02', ['Tài xế', '運転手', 'Driver']) : drvConflictErr,
    vehicleId: !isDraft && !form.vehicleId ? msgText('MSG-COM-E02', ['Xe sử dụng', '車両', 'Vehicle']) : vehConflictErr,
    cashAmount: form.paymentType === 'cash'
      ? ((!isDraft && !cashRaw) || (cashRaw && (!Number.isFinite(cashNum) || cashNum <= 0))
          ? bi('Vui lòng nhập số tiền mặt hợp lệ (> 0 VND).', '有効な回収金額(> 0 VND)を入力してください。', 'Please enter a valid cash amount (> 0 VND).')
          : '')
      : '',
    route: !isDraft && form.colorState !== 'keep' && !form.route.trim()
      ? msgText('MSG-COM-E02', ['Lộ trình đón → trả', '乗降ルート', 'Pickup → Drop-off Route'])
      : '',
    mapsUrl: maps && !/^https?:\/\/\S+$/i.test(maps)
      ? bi('Link Google Maps phải bắt đầu bằng http:// hoặc https://', 'URLは http:// または https:// で始まる必要があります。', 'Maps URL must start with http:// or https://')
      : ''
  }
})

function scheduleFormOptionsReload(): void {
  if (modalOptTimer) clearTimeout(modalOptTimer)
  modalOptTimer = setTimeout(() => {
    void loadFormOptions()
  }, 220)
}

function onModalWindowChange(field: 'date' | 'endDate' | 'start' | 'end'): void {
  if (field === 'date' && form.date) {
    if (!form.endDate || form.endDate < form.date) {
      form.endDate = form.date
    }
    if (!editId.value && form.endDate === form.date) {
      const wd = weekdayKeyFromIso(form.date)
      if (!form.weekdays.includes(wd)) {
        form.weekdays = [...form.weekdays, wd]
      }
    }
  }
  touch(field)
  if (field === 'date' || field === 'start') touch(field === 'date' ? 'endDate' : 'end')
  if (!editId.value) touch('weekdays')
  touch('driverId')
  touch('vehicleId')
  scheduleFormOptionsReload()
}

function applyQuickStartDate(iso: string): void {
  form.date = iso
  if (!form.endDate || form.endDate < iso) form.endDate = iso
  onModalWindowChange('date')
}

function applyQuickEndRange(mode: 'single' | 'week' | 'month'): void {
  const base = form.date || TODAY
  if (mode === 'single') {
    form.endDate = base
    const wd = weekdayKeyFromIso(base)
    if (!form.weekdays.includes(wd)) form.weekdays = [...form.weekdays, wd]
  } else if (mode === 'week') {
    form.endDate = endOfWeekIso(base)
  } else {
    form.endDate = endOfMonthIso(base)
  }
  onModalWindowChange('endDate')
}

function applyWeekdayPreset(days: string[]): void {
  form.weekdays = [...days]
  if (form.endDate <= form.date) {
    form.endDate = endOfMonthIso(form.date || TODAY)
  }
  onWeekdayFilterChange()
}

function applyEndOfMonthWithWeekdays(): void {
  form.endDate = endOfMonthIso(form.date || TODAY)
  if (form.weekdays.length === 7) {
    form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri']
  }
  onWeekdayFilterChange()
}

function onWeekdayFilterChange(): void {
  touch('weekdays')
  touch('driverId')
  touch('vehicleId')
  scheduleFormOptionsReload()
}

function onModalSubjectChange(field: 'passenger' | 'guestPhone'): void {
  touch(field)
  scheduleFormOptionsReload()
}

function onFormCustomerMasterChange(_val: string, opt: MasterSelectOption | null): void {
  form.userId = ''
  formOptions.passenger_conflict = null
  if (!editId.value) {
    const pType = opt?.meta?.type
    const pName = typeof opt?.meta?.name === 'string' ? opt.meta.name : ''
    if (pType === 'individual' && pName) {
      form.passenger = pName
    } else {
      const p = selectedFormProfile.value
      form.passenger = p && p.type === 'individual' ? p.name : ''
    }
  }
  scheduleFormOptionsReload()
}

function onFormUserMasterSelect(val: string, opt: MasterSelectOption | null): void {
  if (val) {
    const optName = typeof opt?.meta?.name === 'string' ? opt.meta.name : ''
    const u = formOptions.corp_members.find(m => m.id === val)
    if (optName) form.passenger = optName
    else if (u) form.passenger = u.name
  }
  touch('passenger')
  scheduleFormOptionsReload()
}

function onFormDriverMasterChange(val: string, opt: MasterSelectOption | null): void {
  if (val) {
    const metaDefVeh = typeof opt?.meta?.defaultVeh === 'string' ? opt.meta.defaultVeh : ''
    const d = selectedDriverCache.value[val] || formOptions.available_drivers.find(x => x.id === val)
    const defVeh = metaDefVeh || d?.defaultVeh || ''
    if (defVeh) form.vehicleId = defVeh
  }
  touch('driverId')
  touch('vehicleId')
}

function onFormVehicleMasterChange(): void {
  touch('vehicleId')
}

async function openForBooking(id: string | null, prefill?: DispatchPrefillPayload): Promise<void> {
  resetValidation()
  draftSaveMode.value = false
  formErr.value = ''
  editId.value = id
  sourceCalendarId.value = !id && prefill?.sourceCalendarId ? prefill.sourceCalendarId : ''
  editingBooking.value = null
  modalOpen.value = true
  modalLoading.value = true

  try {
    if (id) {
      const { status, envelope } = await apiRequest<BookingDetailDto>(`/bookings/${encodeURIComponent(id)}`)
      if (status !== 200 || !envelope.ok || !envelope.data) {
        modalOpen.value = false
        return
      }
      const b = envelope.data
      editingBooking.value = b
      form.date = b.start_date
      form.endDate = b.end_date || b.start_date
      form.start = b.start_time || '08:00'
      form.end = b.end_time || '17:00'
      form.driverId = b.driver_id || ''
      form.vehicleId = b.vehicle_id || ''
      await loadFormOptions()

      form.cusSelect = !b.is_walk_in && b.customer_profile_id ? `PROF:${b.customer_profile_id}` : 'WALKIN'
      form.userId = b.requester_account_id || ''
      const isDraftRow = b.status === 'draft'
      const isContractTrip = Boolean(!isDraftRow && b.contract_id && (b.type === 'fixed' || b.type === 'shared'))
      form.lockedContract = isContractTrip
      form.contractRoLabel = isContractTrip
        ? `📄 ${b.contract_code || b.contract_id}${b.customer_name ? ` · ${b.customer_name}` : ''}`
        : ''
      form.canSaveDraft = isDraftRow
      form.guestPhone = b.guest_phone || ''
      form.guestEmail = b.guest_email || ''
      form.guestLang = b.guest_lang || 'vi'
      form.passenger = b.passenger_name
      form.colorState = b.color_state || 'green'
      form.paymentType = b.payment_type === 'cash' ? 'cash' : 'invoice'
      form.cashAmount = b.payment_type === 'cash' && b.cash_amount_vnd > 0 ? String(b.cash_amount_vnd) : ''
      form.route = tri(b, 'route')
      form.mapsUrl = b.maps_url || ''
      await loadFormOptions()
    } else {
      const defDate = prefill?.startDate || props.defaultDate || TODAY
      form.date = defDate
      form.endDate = prefill?.endDate || defDate
      form.weekdays = [...ALL_WEEKDAY_KEYS]
      form.skipVnHolidays = false
      form.start = prefill?.startTime || '08:00'
      form.end = prefill?.endTime || '17:00'
      form.driverId = prefill?.driverId || ''
      form.vehicleId = prefill?.vehicleId || ''
      await loadFormOptions()

      const firstCorp = formOptions.corp_profiles[0]
      form.cusSelect = prefill?.cusSelect || (firstCorp ? `PROF:${firstCorp.id}` : 'WALKIN')
      form.userId = prefill?.userId || ''
      form.lockedContract = false
      form.contractRoLabel = ''
      form.canSaveDraft = true
      form.passenger = prefill?.passenger || ''
      form.colorState = 'green'
      form.paymentType = 'invoice'
      form.cashAmount = ''
      form.route = prefill?.route || ''
      form.mapsUrl = prefill?.mapsUrl || ''
      form.guestPhone = prefill?.guestPhone || ''
      form.guestEmail = ''
      form.guestLang = 'vi'
      if (prefill) await loadFormOptions()
    }
  } catch {
    modalOpen.value = false
  } finally {
    modalLoading.value = false
  }
}

async function saveDispatch(isDraft: boolean): Promise<void> {
  if (savingDispatch.value || modalLoading.value) return
  draftSaveMode.value = isDraft
  formErr.value = ''
  if (!validateAll()) return

  const existing = editingBooking.value
  const lockedContract = Boolean(
    existing && existing.status !== 'draft' && existing.contract_id && (existing.type === 'fixed' || existing.type === 'shared')
  )
  const isWalkIn = lockedContract ? false : form.cusSelect === 'WALKIN'
  const cusProfileId = isWalkIn
    ? ''
    : form.cusSelect.startsWith('PROF:')
      ? form.cusSelect.slice(5)
      : (existing?.customer_profile_id || '')
  const profObj = selectedFormProfile.value
  const userId = isWalkIn
    ? ''
    : profObj && profObj.type === 'individual'
      ? (profObj.primaryUserId || '')
      : (form.userId || (lockedContract && existing ? (existing.requester_account_id || '') : ''))
  const contractId = lockedContract && existing ? (existing.contract_id || '') : ''
  const vObj = form.vehicleId
    ? (selectedVehicleCache.value[form.vehicleId] || formOptions.available_vehicles.find(v => v.id === form.vehicleId) || null)
    : null
  const cashRaw = String(form.cashAmount || '').trim()
  const cashAmount = form.paymentType === 'cash' && cashRaw ? Number(cashRaw) : 0
  const wasSub = Boolean(existing && (existing.status === 'need_sub' || existing.status === 'sub_assigned'))

  if (!isDraft && lockedContract && existing?.contract_start && existing?.contract_end) {
    const sd = form.date
    const ed = form.endDate || sd
    if (sd < existing.contract_start || ed > existing.contract_end) {
      formErr.value = `${msgText('MSG-CUS-E02')} (${existing.contract_start} → ${existing.contract_end})`
      return
    }
  }

  savingDispatch.value = true
  emit('busyChange', true)
  try {
    markLocalSyncActivity()
    const path = editId.value ? `/bookings/${encodeURIComponent(editId.value)}` : '/bookings'
    const method = editId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest(path, {
      method,
      body: {
        branch_id: vObj ? vObj.branch : (existing?.branch || props.filterBranch || 'HN'),
        contract_id: contractId || undefined,
        customer_profile_id: cusProfileId || undefined,
        requester_account_id: userId || undefined,
        rental_type: lockedContract && existing ? existing.type.toUpperCase() : (isWalkIn ? 'WALKIN' : 'SPOT'),
        is_walk_in: isWalkIn,
        passenger_name: form.passenger.trim() || 'Khách đặt xe',
        guest_phone: isWalkIn ? (form.guestPhone.trim() || undefined) : undefined,
        guest_email: isWalkIn ? (form.guestEmail.trim() || undefined) : undefined,
        guest_lang: isWalkIn ? form.guestLang : undefined,
        start_date: (!editId.value && matchedTargetDates.value.length ? matchedTargetDates.value[0] : form.date) || TODAY,
        end_date: (!editId.value && matchedTargetDates.value.length ? matchedTargetDates.value[matchedTargetDates.value.length - 1] : (form.endDate || form.date)) || TODAY,
        target_dates: !editId.value && matchedTargetDates.value.length ? matchedTargetDates.value : undefined,
        source_calendar_id: !editId.value && sourceCalendarId.value ? sourceCalendarId.value : undefined,
        start_time: form.start || '08:00',
        end_time: form.end || '17:00',
        requested_seats: vObj ? vObj.seats : 7,
        driver_id: form.driverId || undefined,
        vehicle_id: form.vehicleId || undefined,
        is_substitute_bu: wasSub,
        color_state: form.colorState.toUpperCase(),
        save_as_draft: isDraft,
        payment_type: form.paymentType.toUpperCase(),
        cash_amount_vnd: form.paymentType === 'cash' ? cashAmount : 0,
        flight_info: '',
        route_vi: form.route.trim(),
        maps_url: form.mapsUrl.trim() || buildMultiStopGoogleMapsUrl(parseMultiStopRoute(form.route).stops)
      }
    })
    if (status !== 200 || !envelope.ok) {
      const code = envelope.code || 'MSG-WEB-E01'
      const baseMsg = envelope.message
        ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
        : msgText(code)
      formErr.value = envelope.detail ? `${baseMsg} (${envelope.detail})` : baseMsg
      await loadFormOptions()
      return
    }
    modalOpen.value = false
    toast(isDraft ? 'MSG-WEB-S06' : 'MSG-WEB-S01', 'Success')
    emit('saved', { isDraft })
  } catch {
    formErr.value = msgText('MSG-COM-E01')
  } finally {
    savingDispatch.value = false
    emit('busyChange', false)
  }
}

onBeforeUnmount(() => {
  if (modalOptTimer) clearTimeout(modalOptTimer)
})

defineExpose({
  openForBooking,
  isOpen: computed(() => modalOpen.value)
})
</script>
