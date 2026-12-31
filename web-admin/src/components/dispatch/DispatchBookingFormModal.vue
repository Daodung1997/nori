<template>
  <div
    v-if="modalOpen"
    class="nr-modal-backdrop"
    data-testid="dlg_dispatch_form"
    @click.self="!savingDispatch && closeModal()"
  >
    <div class="nr-modal nr-modal-xl nr-dispatch-form-modal">
      <div class="nr-modal-head">
        <div class="nr-modal-title">
          <span class="nr-modal-icon">
            <CalendarPlus class="w-5 h-5" />
          </span>
          <div class="min-w-0">
            <div class="flex items-center gap-2 flex-wrap">
              <span>
                {{ editId
                  ? bi('Cập nhật Lịch Điều phối Chuyến xe', '配車スケジュールの編集', 'Edit Dispatch Schedule')
                  : bi('Tạo Lịch Điều phối Xe mới', '新規配車スケジュールの登録', 'Create New Dispatch Schedule')
                }}
              </span>
              <span
                v-if="editId && editingBooking?.booking_no"
                class="px-2 py-0.5 rounded-md bg-blue-50 border border-blue-200 text-blue-700 text-[11.5px] font-extrabold"
              >
                #{{ editingBooking.booking_no }}
              </span>
            </div>
            <div class="nr-modal-sub">
              {{ bi('Hệ thống tự động kiểm tra xung đột giờ chạy, hạng bằng lái và lịch nghỉ/bảo dưỡng', '運行時間・免許区分・休暇・整備の重複を自動検証', 'Auto-validates schedule overlaps, license class, leave, and maintenance') }}
            </div>
          </div>
        </div>

        <div class="flex items-center gap-2 shrink-0">
          <span class="hidden sm:inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-slate-100 border border-slate-200 text-slate-700 text-[11.5px] font-bold">
            📅 {{ form.date }}{{ form.endDate && form.endDate !== form.date ? ` → ${form.endDate}` : '' }} · {{ form.start }}–{{ form.end }}
          </span>
          <span
            v-if="editId && fixedSubPreview.isSubstitute"
            class="hidden md:inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-[#FEF9C3] border border-[#FDE047] text-[#854D0E] text-[11.5px] font-extrabold"
          >
            🔄 {{ bi('Đổi Xe/TX (BU)', '代替 (BU)', 'Sub (BU)') }}
          </span>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingDispatch" @click="closeModal">
            <X class="w-4 h-4" />
          </button>
        </div>
      </div>

      <div class="nr-modal-body">
        <NoriFormLoading :loading="modalLoading" :submitting="savingDispatch" :rows="6">
          <div v-if="formErr" class="alert error !mb-2.5">{{ formErr }}</div>

          <div class="space-y-3">
            <!-- BU Substitute Pale-Yellow Preview & Google Calendar Series Edit Scope (Edit Mode) -->
            <DispatchSeriesEditScopePanel
              v-if="editId"
              v-model:scope="seriesEdit.scope"
              v-model:range-from="seriesEdit.rangeFrom"
              v-model:range-to="seriesEdit.rangeTo"
              v-model:weekdays="seriesEdit.weekdays"
              v-model:skip-vn-holidays="seriesEdit.skipVnHolidays"
              v-model:excluded-dates="seriesEdit.excludedDates"
              v-model:conflict-policy="seriesEdit.conflictPolicy"
              v-model:update-contract-defaults="seriesEdit.updateContractDefaults"
              :has-contract-series="Boolean(editingBooking?.contract_id)"
              :anchor-date="form.date"
              :contract-start="editingBooking?.contract_start || ''"
              :contract-end="editingBooking?.contract_end || ''"
              :bu-preview="fixedSubPreview"
              :candidate-dates="seriesCandidateDates"
              :dirty-fields="seriesDirtyFields"
              @restore-fixed-pair="restoreContractFixedPair"
            />

            <!-- SECTION 1: CUSTOMER & PASSENGER -->
            <DispatchBookingCustomerSection
              :form="form"
              :is-selected-customer-corp="isSelectedCustomerCorp"
              :active-dispatch-cus-profile-id="activeDispatchCusProfileId"
              :passenger-conflict-msg="passengerConflictMsg"
              :walk-in-top-options="walkInTopOptions"
              :fetch-dispatch-customer-page="fetchDispatchCustomerPage"
              :resolve-dispatch-customer-option="resolveDispatchCustomerOption"
              :fetch-dispatch-member-page="fetchDispatchMemberPage"
              :resolve-dispatch-member-option="resolveDispatchMemberOption"
              :err="err"
              :touch="touch"
              @customer-change="onFormCustomerMasterChange"
              @user-select="onFormUserMasterSelect"
              @subject-change="onModalSubjectChange"
            />

            <!-- SECTION 2: SCHEDULE DATES, PICKUP/END TIMES & WEEKDAY BATCH PRESETS -->
            <DispatchBookingScheduleSection
              :form="form"
              :edit-id="editId"
              :series-scope="seriesEdit.scope"
              :matched-target-dates="matchedTargetDates"
              :err="err"
              :touch="touch"
              @window-change="onModalWindowChange"
              @quick-start-date="applyQuickStartDate"
              @quick-end-range="applyQuickEndRange"
              @weekday-filter-change="onWeekdayFilterChange"
              @apply-weekday-preset="applyWeekdayPreset"
              @apply-end-of-month="applyEndOfMonthWithWeekdays"
            />

            <!-- SECTIONS 3 & 4: DRIVER/VEHICLE ASSIGNMENT, PAYMENT & MULTI-STOP ROUTE -->
            <DispatchBookingAssignmentSection
              :form="form"
              :dispatch-window-key="dispatchWindowKey"
              :fetch-dispatch-driver-page="fetchDispatchDriverPage"
              :resolve-dispatch-driver-option="resolveDispatchDriverOption"
              :fetch-dispatch-vehicle-page="fetchDispatchVehiclePage"
              :resolve-dispatch-vehicle-option="resolveDispatchVehicleOption"
              :err="err"
              :touch="touch"
              @driver-change="onFormDriverMasterChange"
              @vehicle-change="onFormVehicleMasterChange"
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
          :disabled="modalLoading || savingDispatch || Boolean(err('passenger') && passengerConflictMsg)"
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
          :disabled="modalLoading || savingDispatch || Boolean(err('passenger') && passengerConflictMsg)"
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
import { computed, nextTick, onBeforeUnmount, reactive, ref } from 'vue'
import { CalendarPlus, FileEdit, Loader2, Save, X } from 'lucide-vue-next'
import type { DispatchColorState, NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import {
  ALL_WEEKDAY_KEYS,
  computeMatchedDispatchDates,
  endOfMonthIso,
  weekdayKeyFromIso
} from '~/lib/dispatchSchedulePresets'
import {
  applyDispatchQuickEndRange,
  buildDispatchSingleBookingBody,
  buildPassengerConflictMessage,
  computeSeriesDirtyFields,
  computeSeriesRangeCandidates,
  evaluateFormFixedPairSubstitution,
  hydrateDispatchFormFromBooking,
  hydrateDispatchFormFromPrefill,
  validateDispatchFormFields,
  type DispatchBookingFormModel,
  type DispatchEditFormSnapshot,
  type DispValidationField,
  type SeriesConflictPolicy,
  type SeriesEditScope
} from '~/lib/dispatchSeriesHelpers'
import { executeDispatchSeriesSave, fetchAndApplyDispatchFormOptions } from '~/composables/useDispatchFormOptionsLoader'
import DispatchBookingAssignmentSection from '~/components/dispatch/DispatchBookingAssignmentSection.vue'
import DispatchBookingCustomerSection from '~/components/dispatch/DispatchBookingCustomerSection.vue'
import DispatchBookingScheduleSection from '~/components/dispatch/DispatchBookingScheduleSection.vue'
import DispatchSeriesEditScopePanel from '~/components/dispatch/DispatchSeriesEditScopePanel.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import type { MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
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
const initialEditSnapshot = ref<DispatchEditFormSnapshot | null>(null)
const formErr = ref('')
let modalOptTimer: ReturnType<typeof setTimeout> | null = null
let lastAutoContractRoute = ''

const seriesEdit = reactive({
  scope: 'SINGLE' as SeriesEditScope,
  rangeFrom: '',
  rangeTo: '',
  weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'] as string[],
  skipVnHolidays: false,
  excludedDates: [] as string[],
  conflictPolicy: 'STRICT' as SeriesConflictPolicy,
  updateContractDefaults: false
})

const formOptions = reactive({
  corp_profiles: [] as FormProfileOption[],
  ind_profiles: [] as FormProfileOption[],
  corp_members: [] as FormMemberOption[],
  available_drivers: [] as FormDriverOption[],
  available_vehicles: [] as FormVehicleOption[],
  passenger_conflict: null as PassengerConflictDto | null
})

const form = reactive<DispatchBookingFormModel>({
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

const fixedSubPreview = computed(() =>
  evaluateFormFixedPairSubstitution(editingBooking.value, form.driverId, form.vehicleId)
)

const seriesDirtyFields = computed(() =>
  computeSeriesDirtyFields(initialEditSnapshot.value, {
    start: form.start,
    end: form.end,
    driverId: form.driverId,
    vehicleId: form.vehicleId,
    passenger: form.passenger,
    userId: form.userId,
    route: form.route,
    mapsUrl: form.mapsUrl,
    colorState: form.colorState,
    paymentType: form.paymentType,
    cashAmount: form.cashAmount
  })
)

const seriesCandidateDates = computed(() =>
  computeSeriesRangeCandidates({
    rangeFrom: seriesEdit.rangeFrom || form.date,
    rangeTo: seriesEdit.rangeTo || seriesEdit.rangeFrom || form.date,
    weekdays: seriesEdit.weekdays,
    skipVnHolidays: seriesEdit.skipVnHolidays
  })
)

const activeSeriesRangeDates = computed(() =>
  seriesCandidateDates.value.filter(d => !seriesEdit.excludedDates.includes(d))
)

function restoreContractFixedPair(): void {
  if (fixedSubPreview.value.fixedDriverId) form.driverId = fixedSubPreview.value.fixedDriverId
  if (fixedSubPreview.value.fixedVehicleId) form.vehicleId = fixedSubPreview.value.fixedVehicleId
  touch('driverId')
  touch('vehicleId')
}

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

const passengerConflictMsg = computed<string>(() =>
  buildPassengerConflictMessage(formOptions.passenger_conflict, bi)
)

async function loadFormOptions(touchOnLoad = true): Promise<void> {
  await fetchAndApplyDispatchFormOptions({
    form,
    formOptions,
    editingBooking: editingBooking.value,
    selectedFormProfile: selectedFormProfile.value,
    editId: editId.value,
    sourceCalendarId: sourceCalendarId.value,
    activeTargetDatesCsv: activeTargetDatesCsv.value,
    todayIso: TODAY,
    getLastAutoContractRoute: () => lastAutoContractRoute,
    setLastAutoContractRoute: (val) => { lastAutoContractRoute = val },
    selectedProfileCache,
    selectedDriverCache,
    selectedVehicleCache,
    resolveDispatchCustomerOption,
    resolveDispatchDriverOption,
    resolveDispatchVehicleOption,
    touch,
    touchOnLoad
  })
}

const { touch, err, resetValidation, validateAll } = useFormValidation<DispValidationField>(() =>
  validateDispatchFormFields({
    form,
    isDraft: draftSaveMode.value,
    isEdit: Boolean(editId.value),
    seriesScope: seriesEdit.scope,
    seriesConflictPolicy: seriesEdit.conflictPolicy,
    matchedTargetDatesCount: matchedTargetDates.value.length,
    passengerConflictMsg: passengerConflictMsg.value,
    driverObj: form.driverId
      ? (selectedDriverCache.value[form.driverId] || formOptions.available_drivers.find(d => d.id === form.driverId) || null)
      : null,
    vehicleObj: form.vehicleId
      ? (selectedVehicleCache.value[form.vehicleId] || formOptions.available_vehicles.find(v => v.id === form.vehicleId) || null)
      : null,
    canDrive,
    bi,
    msgText
  }),
  {
    isHydrating: () => modalLoading.value
  }
)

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
  applyDispatchQuickEndRange(form, mode, TODAY)
  onModalWindowChange('endDate')
}

function applyWeekdayPreset(days: string[]): void {
  form.weekdays = [...days]
  if (form.endDate <= form.date) form.endDate = endOfMonthIso(form.date || TODAY)
  onWeekdayFilterChange()
}

function applyEndOfMonthWithWeekdays(): void {
  form.endDate = endOfMonthIso(form.date || TODAY)
  if (form.weekdays.length === 7) form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri']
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
    const pName = typeof opt?.meta?.name === 'string' ? opt.meta.name : ''
    const p = selectedFormProfile.value
    form.passenger = opt?.meta?.type === 'individual' && pName ? pName : (p?.type === 'individual' ? p.name : '')
  }
  scheduleFormOptionsReload()
}

function onFormUserMasterSelect(val: string, opt: MasterSelectOption | null): void {
  if (val) {
    const optName = typeof opt?.meta?.name === 'string' ? opt.meta.name : ''
    form.passenger = optName || formOptions.corp_members.find(m => m.id === val)?.name || form.passenger
  }
  touch('passenger')
  scheduleFormOptionsReload()
}

function onFormDriverMasterChange(val: string, opt: MasterSelectOption | null): void {
  if (val) {
    const metaDefVeh = typeof opt?.meta?.defaultVeh === 'string' ? opt.meta.defaultVeh : ''
    const defVeh = metaDefVeh || selectedDriverCache.value[val]?.defaultVeh || formOptions.available_drivers.find(x => x.id === val)?.defaultVeh || ''
    if (defVeh) form.vehicleId = defVeh
  }
  touch('driverId')
  touch('vehicleId')
}

function onFormVehicleMasterChange(): void {
  touch('vehicleId')
}

async function openForBooking(id: string | null, prefill?: DispatchPrefillPayload): Promise<void> {
  if (modalOptTimer) {
    clearTimeout(modalOptTimer)
    modalOptTimer = null
  }
  resetValidation()
  lastAutoContractRoute = ''
  draftSaveMode.value = false
  formErr.value = ''
  formOptions.passenger_conflict = null
  editId.value = id
  sourceCalendarId.value = !id && prefill?.sourceCalendarId ? prefill.sourceCalendarId : ''
  editingBooking.value = null
  initialEditSnapshot.value = null
  seriesEdit.scope = 'SINGLE'
  seriesEdit.excludedDates = []
  seriesEdit.conflictPolicy = 'STRICT'
  seriesEdit.updateContractDefaults = false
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
      initialEditSnapshot.value = hydrateDispatchFormFromBooking({
        booking: b,
        form,
        seriesEdit,
        routeText: tri(b, 'route')
      })
      await loadFormOptions(false)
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
      await loadFormOptions(false)
      hydrateDispatchFormFromPrefill({
        form,
        prefill,
        firstCorpId: formOptions.corp_profiles[0]?.id
      })
      if (prefill) await loadFormOptions(false)
    }
  } catch {
    modalOpen.value = false
  } finally {
    modalLoading.value = false
    await nextTick()
    resetValidation()
  }
}

async function saveDispatch(isDraft: boolean): Promise<void> {
  if (savingDispatch.value || modalLoading.value) return
  draftSaveMode.value = isDraft
  formErr.value = ''
  if (!validateAll()) return

  const existing = editingBooking.value
  const vObj = form.vehicleId
    ? (selectedVehicleCache.value[form.vehicleId] || formOptions.available_vehicles.find(v => v.id === form.vehicleId) || null)
    : null
  const wasSub = Boolean(
    fixedSubPreview.value.isSubstitute
    || (existing && (existing.status === 'need_sub' || (!fixedSubPreview.value.isFixedContract && existing.status === 'sub_assigned')))
  )
  const singlePayload = buildDispatchSingleBookingBody({
    form,
    isEdit: Boolean(editId.value),
    isDraft,
    existing,
    selectedProfile: selectedFormProfile.value,
    vehicleObj: vObj,
    matchedTargetDates: matchedTargetDates.value,
    sourceCalendarId: sourceCalendarId.value,
    filterBranch: props.filterBranch,
    todayIso: TODAY,
    wasSub
  })

  if (!isDraft && editId.value && seriesEdit.scope !== 'SINGLE') {
    savingDispatch.value = true
    emit('busyChange', true)
    try {
      const res = await executeDispatchSeriesSave({
        bookingId: editId.value,
        form,
        scope: seriesEdit.scope,
        rangeFrom: seriesEdit.rangeFrom,
        rangeTo: seriesEdit.rangeTo,
        activeRangeDates: activeSeriesRangeDates.value,
        conflictPolicy: seriesEdit.conflictPolicy,
        dirtyFields: seriesDirtyFields.value,
        updateContractDefaults: seriesEdit.updateContractDefaults,
        userId: singlePayload.userId,
        cashAmount: singlePayload.cashAmount,
        bi,
        msgText,
        toast
      })
      if (!res.ok) {
        formErr.value = res.error
        return
      }
      modalOpen.value = false
      emit('saved', { isDraft: false })
    } finally {
      savingDispatch.value = false
      emit('busyChange', false)
    }
    return
  }

  if (!isDraft && singlePayload.lockedContract && existing?.contract_start && existing?.contract_end) {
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
      body: singlePayload.body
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
