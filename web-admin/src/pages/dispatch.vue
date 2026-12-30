<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_page_title">
          {{ bi('📅 Điều phối Lịch chạy', '📅 配車スケジュール', '📅 Dispatch Schedule') }}
        </h1>
      </div>
      <div class="spacer" />
      <button
        type="button"
        class="nr-kpi-toggle-btn"
        :class="{ 'is-collapsed': kpiCollapsed }"
        data-testid="btn_toggle_dispatch_kpis"
        @click="kpiCollapsed = !kpiCollapsed"
      >
        <ChevronDown v-if="kpiCollapsed" class="w-4 h-4 shrink-0" />
        <ChevronUp v-else class="w-4 h-4 shrink-0" />
        <span>{{ kpiCollapsed ? bi('Mở rộng thống kê', '統計カードを展開', 'Expand KPIs') : bi('Thu gọn thống kê', '統計をスリム表示', 'Slim KPIs') }}</span>
      </button>
      <button
        type="button"
        class="btn btn-primary"
        data-testid="btn_new_dispatch"
        @click="openModal(null)"
      >
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Tạo lịch điều xe mới', '新規配車を登録', 'New Dispatch') }}</span>
      </button>
    </div>

    <DispatchKpiSection
      :kpi-collapsed="kpiCollapsed"
      :cur-view="curView"
      :filter-type="filterType"
      :filter-date="filterDate"
      :kpi="kpi"
      :day-rows="dayRows"
      :draft-rows="draftRows"
      :all-day-snapshot="allDaySnapshot"
      :all-draft-snapshot="allDraftSnapshot"
      :mileage-day-summary="mileageDaySummary"
      :un-checked-in-trip-count="unCheckedInTripCount"
      @quick-filter="quickFilterFromKpi"
      @switch-view="switchView"
      @filter-day-type="onFilterDayType"
      @open-overdue="openOverdueModal"
    />

    <div class="card">
      <DispatchTabsAndFilterBar
        ref="tabsFilterRef"
        v-model:matrix-scope="matrixScope"
        v-model:avail-target="availTarget"
        v-model:filter-date="filterDate"
        v-model:filter-branch="filterBranch"
        v-model:filter-type="filterType"
        v-model:checkin-filter-status="checkinFilterStatus"
        v-model:search-kw="searchKw"
        v-model:avail-from="availFrom"
        v-model:avail-start="availStart"
        v-model:avail-end="availEnd"
        v-model:avail-min-seats="availMinSeats"
        v-model:avail-drv-license="availDrvLicense"
        v-model:avail-drv-checkin-filter="availDrvCheckinFilter"
        :cur-view="curView"
        :draft-count="kpi.draft_count"
        :overdue-count="kpi.overdue_count || 0"
        :un-checked-in-trip-count="unCheckedInTripCount"
        :far-from-vehicle-count="checkinSummary.far_from_vehicle_count"
        :avail-view-scale="availViewScale"
        :search-input-events="searchInputEvents"
        @switch-view="switchView"
        @filter-change="onFilterChange"
      />

      <!-- Views 1 & 2: Daily Schedule & Drafts -->
      <DispatchDailyAndDraftTables
        v-if="curView === 'day' || curView === 'draft'"
        :mode="curView"
        :day-rows="dayRows"
        :draft-rows="draftRows"
        :branch-list="branchList"
        :sending-mail-id="sendingMailId"
        :deleting-drafts="savingDispatch"
        @edit="openModal"
        @toggle-monthly-off="toggleMonthlyOff"
        @send-mail="sendMailM"
        @delete-draft="deleteDraft"
        @batch-delete-drafts="batchDeleteDrafts"
        @quick-resolve="quickResolveBooking"
      />

      <!-- View 3: Unified 30-Day Matrix (All / By Vehicle / By Driver / By Customer) with Drag & Click Range Dispatch -->
      <DispatchMatrix30dTable
        v-else-if="curView === 'matrix'"
        :scope="matrixScope"
        :matrix-days="matrixDays"
        :matrix-rows="matrixRows"
        :filter-date="filterDate"
        @edit="openModal"
        @dispatch-range="onDispatchRange"
        @delete-trip="deleteMatrixDispatchedTrip"
      />

      <!-- View 4: Unified Free Vehicles & Free Drivers (2 Options: Free Vehicles vs Free Drivers) -->
      <div v-else-if="curView === 'avail'">
        <DispatchAvailVehiclesPanel
          v-if="availTarget === 'veh'"
          :view-scale="availViewScale"
          :avail-from="availFrom"
          :avail-start="availStart"
          :avail-end="availEnd"
          :time-invalid="availTimeInvalid"
          :summary="availVehSummary"
          :rows="availVehMatrixRows"
          :days="availVehDays"
          @update:view-scale="setAvailViewScale"
          @edit-booking="openModal"
          @dispatch-range="onDispatchRange"
        />

        <DispatchAvailDriversPanel
          v-else
          :view-scale="availViewScale"
          :avail-from="availFrom"
          :avail-start="availStart"
          :avail-end="availEnd"
          :time-invalid="availTimeInvalid"
          :summary="availDrvSummary"
          :rows="availDrvRows"
          :days="availDrvDays"
          @update:view-scale="setAvailViewScale"
          @edit-booking="openModal"
          @dispatch-range="onDispatchRange"
        />
      </div>

      <!-- Views 5 & 6: Driver Check-In Roster/History & Customer Pre-Planned Calendars -->
      <DispatchCheckinsAndPlansPanel
        v-else-if="curView === 'checkins' || curView === 'cus_calendar'"
        :mode="curView"
        :filter-date="filterDate"
        :total-count="totalCount"
        :checkin-summary="checkinSummary"
        :checkin-roster="checkinRoster"
        :checkin-history-rows="checkinHistoryRows"
        :customer-calendar-rows="customerCalendarRows"
        @convert-calendar="dispatchFromCustomerCalendar"
      />

      <NoriPagination
        v-model:page="page"
        v-model:page-size="pageSize"
        :total="totalCount"
      />
    </div>

    <DispatchOverdueReconcileModal
      :open="overdueModalOpen"
      :loading="overdueLoading"
      :submitting="reconcilingOverdue"
      :rows="overdueModalRows"
      :target-date="filterDate || TODAY"
      @close="overdueModalOpen = false"
      @quick-resolve="quickResolveBooking"
      @batch-reconcile="runBatchSmartReconcile"
    />

    <DispatchBookingFormModal
      ref="bookingModalRef"
      :default-date="filterDate || TODAY"
      :filter-branch="filterBranch"
      @saved="onBookingSaved"
      @busy-change="savingDispatch = $event"
    />
  </main>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, reactive, ref } from 'vue'
import { useRoute } from 'vue-router'
import { ChevronDown, ChevronUp, Plus } from 'lucide-vue-next'
import DispatchAvailDriversPanel from '~/components/dispatch/DispatchAvailDriversPanel.vue'
import DispatchAvailVehiclesPanel from '~/components/dispatch/DispatchAvailVehiclesPanel.vue'
import DispatchBookingFormModal from '~/components/dispatch/DispatchBookingFormModal.vue'
import DispatchCheckinsAndPlansPanel from '~/components/dispatch/DispatchCheckinsAndPlansPanel.vue'
import DispatchDailyAndDraftTables from '~/components/dispatch/DispatchDailyAndDraftTables.vue'
import DispatchKpiSection from '~/components/dispatch/DispatchKpiSection.vue'
import DispatchMatrix30dTable from '~/components/dispatch/DispatchMatrix30dTable.vue'
import DispatchOverdueReconcileModal from '~/components/dispatch/DispatchOverdueReconcileModal.vue'
import DispatchTabsAndFilterBar from '~/components/dispatch/DispatchTabsAndFilterBar.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import {
  buildCalendarDispatchPrefill,
  useDispatchBoardActions
} from '~/composables/useDispatchBoardActions'
import { getRealTodayIso, onNoriRealtime, useNori } from '~/composables/useNori'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { wsConnectedRef } from '~/lib/noriApi'
import {
  parseClockMinutes,
  type AvailDriverRowDto,
  type AvailDrvSummaryDto,
  type AvailTargetOption,
  type AvailVehSummaryDto,
  type AvailVehicleMatrixRowDto,
  type BoardView,
  type BookingRowDto,
  type BranchRow,
  type CheckinSummaryDto,
  type CustomerCalendarPlanDto,
  type DayColumnHeader,
  type DispatchKpi,
  type DispatchPrefillPayload,
  type DriverCheckInHistoryDto,
  type DriverCheckInRosterDto,
  type MatrixRowDto,
  type MatrixScopeOption,
  type MileageDaySummaryDto
} from '~/types/dispatch'

const route = useRoute()
const { TODAY, bi } = useNori()

const kpiCollapsed = ref(false)
const curView = ref<BoardView>('day')
const matrixScope = ref<MatrixScopeOption>('mat_veh')
const availTarget = ref<AvailTargetOption>('veh')
const filterDate = ref(TODAY)
const filterBranch = ref('')
const filterType = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)
const totalCount = ref(0)

const availViewScale = ref<'day' | 'month'>('day')
const availFrom = ref(TODAY)
const availStart = ref('08:00')
const availEnd = ref('17:00')
const availMinSeats = ref(0)
const availDrvLicense = ref('')
const availDrvCheckinFilter = ref('all')

const tabsFilterRef = ref<InstanceType<typeof DispatchTabsAndFilterBar> | null>(null)
const bookingModalRef = ref<InstanceType<typeof DispatchBookingFormModal> | null>(null)

const branchList = ref<BranchRow[]>([])
const kpi = ref<DispatchKpi>({
  active_trips: 0,
  confirmed_count: 0,
  draft_count: 0,
  need_sub_count: 0,
  pending_corp_count: 0,
  monthly_off_count: 0,
  over_km_today: 0,
  overdue_count: 0
})

const dayRows = ref<BookingRowDto[]>([])
const draftRows = ref<BookingRowDto[]>([])
const allDaySnapshot = ref<BookingRowDto[]>([])
const allDraftSnapshot = ref<BookingRowDto[]>([])
const mileageDaySummary = reactive<MileageDaySummaryDto>({
  total_effective_km: 0,
  total_excess_km: 0,
  total_excess_fee_vnd: 0
})

const matrixRows = ref<MatrixRowDto[]>([])
const matrixDates = ref<string[]>([])
const availVehMatrixRows = ref<AvailVehicleMatrixRowDto[]>([])
const availVehDates = ref<string[]>([])
const availVehSummary = reactive<AvailVehSummaryDto>({
  total_available_vehicles: 0,
  free_on_start_date_count: 0,
  checked_in_count: 0,
  not_checked_in_count: 0
})

const availDrvRows = ref<AvailDriverRowDto[]>([])
const availDrvDates = ref<string[]>([])
const availDrvSummary = reactive<AvailDrvSummaryDto>({
  total_available_drivers: 0,
  free_on_start_date_count: 0,
  checked_in_count: 0,
  not_checked_in_count: 0
})

const checkinFilterStatus = ref('all')
const checkinRoster = ref<DriverCheckInRosterDto[]>([])
const checkinHistoryRows = ref<DriverCheckInHistoryDto[]>([])
const customerCalendarRows = ref<CustomerCalendarPlanDto[]>([])
const checkinSummary = reactive<CheckinSummaryDto>({
  total_drivers: 0,
  checked_in_count: 0,
  not_checked_in_count: 0,
  scheduled_today_count: 0,
  scheduled_not_checked_in_count: 0,
  far_from_vehicle_count: 0
})

const overdueModalOpen = ref(false)
const overdueLoading = ref(false)
const reconcilingOverdue = ref(false)
const overdueModalRows = ref<BookingRowDto[]>([])
const savingDispatch = ref(false)
const sendingMailId = ref<string | null>(null)
let liveBoardPollTimer: ReturnType<typeof setInterval> | null = null

const availTimeInvalid = computed(() => {
  if (availViewScale.value !== 'day') return false
  const st = parseClockMinutes(availStart.value || '08:00', 480)
  const et = parseClockMinutes(availEnd.value || '17:00', 1020)
  return et <= st
})

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadActiveView(signal)
})

const {
  loadBranches,
  loadActiveView,
  openOverdueModal,
  quickResolveBooking,
  runBatchSmartReconcile,
  toggleMonthlyOff,
  sendMailM,
  deleteMatrixDispatchedTrip,
  deleteDraft,
  batchDeleteDrafts
} = useDispatchBoardActions({
  curView,
  matrixScope,
  availTarget,
  filterDate,
  filterBranch,
  filterType,
  searchKw,
  page,
  pageSize,
  totalCount,
  availViewScale,
  availFrom,
  availStart,
  availEnd,
  availMinSeats,
  availDrvLicense,
  availDrvCheckinFilter,
  availTimeInvalid,
  branchList,
  kpi,
  dayRows,
  draftRows,
  allDaySnapshot,
  allDraftSnapshot,
  mileageDaySummary,
  matrixRows,
  matrixDates,
  availVehMatrixRows,
  availVehDates,
  availVehSummary,
  availDrvRows,
  availDrvDates,
  availDrvSummary,
  checkinFilterStatus,
  checkinRoster,
  checkinHistoryRows,
  customerCalendarRows,
  checkinSummary,
  overdueModalOpen,
  overdueLoading,
  reconcilingOverdue,
  overdueModalRows,
  savingDispatch,
  sendingMailId,
  nextAbortSignal
})

const unCheckedInTripCount = computed(() => {
  const src = allDaySnapshot.value.length ? allDaySnapshot.value : dayRows.value
  return src.filter(r => Boolean(r.driverId) && !r.is_monthly_off && !r.driverCheckedIn).length
})

function toDayHeaders(dates: string[]): DayColumnHeader[] {
  return dates.map(iso => ({
    iso,
    label: `${Number(iso.slice(8, 10))}/${Number(iso.slice(5, 7))}`
  }))
}

const matrixDays = computed<DayColumnHeader[]>(() => {
  if (matrixDates.value.length) return toDayHeaders(matrixDates.value)
  const ym = (filterDate.value || TODAY).slice(0, 7)
  const monNum = Number(ym.slice(5, 7)) || 12
  return Array.from({ length: 30 }, (_, i) => {
    const day = i + 1
    const iso = `${ym}-${String(day).padStart(2, '0')}`
    return { iso, label: `${day}/${monNum}` }
  })
})

const availVehDays = computed<DayColumnHeader[]>(() =>
  availVehDates.value.length ? toDayHeaders(availVehDates.value) : matrixDays.value
)

const availDrvDays = computed<DayColumnHeader[]>(() =>
  availDrvDates.value.length ? toDayHeaders(availDrvDates.value) : matrixDays.value
)

function quickFilterFromKpi(target: 'day_all' | 'need_sub' | 'shared'): void {
  if (target === 'day_all') {
    curView.value = 'day'
    filterType.value = ''
  } else if (target === 'need_sub') {
    filterType.value = curView.value === 'day' && filterType.value === 'c_yellow' ? '' : 'c_yellow'
    curView.value = 'day'
  } else {
    filterType.value = curView.value === 'day' && filterType.value === 'shared' ? '' : 'shared'
    curView.value = 'day'
  }
  triggerFilterReload()
}

function onFilterDayType(typeVal: string): void {
  curView.value = 'day'
  filterType.value = typeVal
  onFilterChange()
}

function setAvailViewScale(mode: 'day' | 'month'): void {
  if (availViewScale.value === mode) return
  availViewScale.value = mode
  triggerFilterReload()
}

function switchView(v: BoardView): void {
  curView.value = v
  triggerFilterReload()
}

function onFilterChange(): void {
  triggerFilterReload()
}

function openModal(id: string | null): void {
  void bookingModalRef.value?.openForBooking(id)
}

function onDispatchRange(prefill: DispatchPrefillPayload): void {
  void bookingModalRef.value?.openForBooking(null, prefill)
}

function dispatchFromCustomerCalendar(cal: CustomerCalendarPlanDto): void {
  if (cal.linked_booking_id) {
    void bookingModalRef.value?.openForBooking(cal.linked_booking_id)
    return
  }
  void bookingModalRef.value?.openForBooking(null, buildCalendarDispatchPrefill(cal, filterDate.value || TODAY))
}

async function onBookingSaved(payload: { isDraft: boolean }): Promise<void> {
  if (payload.isDraft) {
    curView.value = 'draft'
    page.value = 1
  }
  await loadActiveView()
}

onMounted(() => {
  const v = String(route.query.view || '')
  if (v === 'mat_veh' || v === 'mat_drv' || v === 'mat_cus' || v === 'mat_acc') {
    curView.value = 'matrix'
    matrixScope.value = v
  } else if (v === 'matrix') {
    curView.value = 'matrix'
  } else if (v === 'avail') {
    curView.value = 'avail'
    availTarget.value = 'veh'
  } else if (v === 'avail_drv') {
    curView.value = 'avail'
    availTarget.value = 'drv'
  } else if (['day', 'draft', 'checkins', 'cus_calendar'].includes(v)) {
    curView.value = v as BoardView
  }

  const qd = String(route.query.date || '').trim()
  if (/^\d{4}-\d{2}-\d{2}$/.test(qd)) {
    filterDate.value = qd
    availFrom.value = qd
  } else {
    const liveToday = getRealTodayIso()
    filterDate.value = liveToday
    availFrom.value = liveToday
  }
  void loadBranches()
  void loadActiveView()

  liveBoardPollTimer = setInterval(() => {
    if (
      !wsConnectedRef.value
      && typeof document !== 'undefined'
      && document.visibilityState === 'visible'
      && !bookingModalRef.value?.isOpen
      && !overdueModalOpen.value
      && !savingDispatch.value
    ) {
      void loadActiveView()
    }
  }, 45000)
})

onBeforeUnmount(() => {
  if (liveBoardPollTimer) {
    clearInterval(liveBoardPollTimer)
    liveBoardPollTimer = null
  }
})

onNoriRealtime(
  ['bookings', 'monthlyOffPool', 'vehicles', 'drivers', 'customers', 'contracts', 'mileageLogs', 'notifications', 'branches', 'checkins', 'morning_alerts', 'calendar_schedules'],
  () => {
    if (!savingDispatch.value) {
      void loadBranches()
      void loadActiveView()
      void tabsFilterRef.value?.reloadBranchOptions()
    }
  }
)
</script>
