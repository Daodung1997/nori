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
        @switch-view="switchView"
        @filter-change="onFilterChange"
        @search-input="onSearchInput"
      />

      <!-- Views 1 & 2: Daily Schedule & Drafts -->
      <DispatchDailyAndDraftTables
        v-if="curView === 'day' || curView === 'draft'"
        :mode="curView"
        :day-rows="dayRows"
        :draft-rows="draftRows"
        :branch-list="branchList"
        :sending-mail-id="sendingMailId"
        @edit="openModal"
        @toggle-monthly-off="toggleMonthlyOff"
        @send-mail="sendMailM"
        @delete-draft="deleteDraft"
        @quick-resolve="quickResolveBooking"
      />

      <!-- Views 3, 4 & 5: 30-Day Matrix (Vehicle / Driver / Customer) -->
      <DispatchMatrix30dTable
        v-else-if="curView === 'mat_veh' || curView === 'mat_drv' || curView === 'mat_cus'"
        :mode="curView"
        :matrix-days="matrixDays"
        :matrix-rows="matrixRows"
        :filter-date="filterDate"
        @edit="openModal"
      />

      <!-- View 6: Unified Available Vehicles (Day Hourly vs Month 30-Day Grid) -->
      <DispatchAvailVehiclesPanel
        v-else-if="curView === 'avail'"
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

      <!-- View 7: Unified Available Drivers (Day Hourly vs Month 30-Day Grid) -->
      <DispatchAvailDriversPanel
        v-else-if="curView === 'avail_drv'"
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

      <!-- Views 8 & 9: Driver Check-In Roster/History & Customer Pre-Planned Calendars -->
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
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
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
  synthesizeAvailVehiclesMatrixFallback,
  synthesizeCustomerMatrixFallback
} from '~/composables/useDispatchFallbacks'
import { getRealTodayIso, onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, markLocalSyncActivity, wsConnectedRef } from '~/lib/noriApi'
import {
  buildIsoDates,
  parseClockMinutes,
  type AvailDriverRowDto,
  type AvailDrvSummaryDto,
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
  type MileageDaySummaryDto,
  type QuickResolvePayload
} from '~/types/dispatch'

const route = useRoute()
const { TODAY, bi, msgText, toast } = useNori()

const kpiCollapsed = ref(false)
const curView = ref<BoardView>('day')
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

let searchTimer: ReturnType<typeof setTimeout> | null = null
let liveBoardPollTimer: ReturnType<typeof setInterval> | null = null

const availTimeInvalid = computed(() => {
  const st = parseClockMinutes(availStart.value || '08:00', 480)
  const et = parseClockMinutes(availEnd.value || '17:00', 1020)
  return et <= st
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

async function loadBranches(): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{ items: BranchRow[] }>('/branches?per_page=100')
    if (status === 200 && envelope.ok && envelope.data) {
      branchList.value = envelope.data.items
    }
  } catch {
    // handled by apiRequest
  }
}

async function loadKpiInsights(): Promise<void> {
  const targetDate = filterDate.value || TODAY
  const branch = filterBranch.value
  const [boardRes, draftRes, kmRes] = await Promise.allSettled([
    apiRequest<{ items: BookingRowDto[] }>(`/dispatch/board${buildQuery({ date: targetDate, branch, per_page: 200 })}`),
    apiRequest<{ items: BookingRowDto[] }>(`/dispatch/drafts${buildQuery({ date: targetDate, branch, per_page: 200 })}`),
    apiRequest<{ summary: MileageDaySummaryDto }>(`/mileage/settlements${buildQuery({ date: targetDate, per_page: 1 })}`)
  ])
  if (boardRes.status === 'fulfilled' && boardRes.value.status === 200 && boardRes.value.envelope.ok && boardRes.value.envelope.data) {
    allDaySnapshot.value = boardRes.value.envelope.data.items || []
  }
  if (draftRes.status === 'fulfilled' && draftRes.value.status === 200 && draftRes.value.envelope.ok && draftRes.value.envelope.data) {
    allDraftSnapshot.value = draftRes.value.envelope.data.items || []
  }
  if (kmRes.status === 'fulfilled' && kmRes.value.status === 200 && kmRes.value.envelope.ok && kmRes.value.envelope.data?.summary) {
    mileageDaySummary.total_effective_km = kmRes.value.envelope.data.summary.total_effective_km || 0
    mileageDaySummary.total_excess_km = kmRes.value.envelope.data.summary.total_excess_km || 0
    mileageDaySummary.total_excess_fee_vnd = kmRes.value.envelope.data.summary.total_excess_fee_vnd || 0
  }
}

async function loadActiveView(): Promise<void> {
  void loadKpiInsights()
  try {
    if (curView.value === 'day' || curView.value === 'draft') {
      const endpoint = curView.value === 'day' ? '/dispatch/board' : '/dispatch/drafts'
      const qs = buildQuery({
        date: filterDate.value || TODAY,
        branch: filterBranch.value,
        filter_type: filterType.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        kpi: DispatchKpi
        items: BookingRowDto[]
        total: number
      }>(`${endpoint}${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        kpi.value = envelope.data.kpi
        if (curView.value === 'day') dayRows.value = envelope.data.items
        else draftRows.value = envelope.data.items
        totalCount.value = envelope.data.total
      }
      return
    }

    if (curView.value === 'mat_veh' || curView.value === 'mat_drv' || curView.value === 'mat_cus') {
      const ym = (filterDate.value || TODAY).slice(0, 7)
      const matrixMode = curView.value === 'mat_veh' ? 'vehicle' : curView.value === 'mat_drv' ? 'driver' : 'customer'
      const qs = buildQuery({
        mode: matrixMode,
        from_date: `${ym}-01`,
        date: filterDate.value || TODAY,
        days: 30,
        branch: filterBranch.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        mode?: string
        kpi: DispatchKpi
        dates: string[]
        rows: MatrixRowDto[]
        total: number
      }>(`/dispatch/matrix${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        kpi.value = envelope.data.kpi
        if (curView.value === 'mat_cus' && envelope.data.mode && envelope.data.mode !== 'customer') {
          const fb = await synthesizeCustomerMatrixFallback({
            fromDate: `${ym}-01`,
            days: 30,
            branchFilter: filterBranch.value,
            searchKw: searchKw.value,
            page: page.value,
            pageSize: pageSize.value
          })
          matrixDates.value = fb.dates
          matrixRows.value = fb.rows
          totalCount.value = fb.total
        } else {
          matrixDates.value = envelope.data.dates || []
          matrixRows.value = envelope.data.rows
          totalCount.value = envelope.data.total
        }
      }
      return
    }

    if (curView.value === 'avail_drv') {
      const qs = buildQuery({
        from_date: availFrom.value || TODAY,
        days: availViewScale.value === 'day' ? 1 : 30,
        view_scale: availViewScale.value,
        start_time: availStart.value || '08:00',
        end_time: availEnd.value || '17:00',
        branch: filterBranch.value,
        min_seats: availMinSeats.value > 0 ? availMinSeats.value : undefined,
        license_class: availDrvLicense.value || undefined,
        checkin_filter: availDrvCheckinFilter.value,
        only_free: true,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        dates: string[]
        summary: AvailDrvSummaryDto
        items: AvailDriverRowDto[]
        total: number
      }>(`/dispatch/available-drivers-matrix${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        availDrvDates.value = envelope.data.dates || []
        Object.assign(availDrvSummary, envelope.data.summary)
        availDrvRows.value = envelope.data.items || []
        totalCount.value = envelope.data.total
      }
      return
    }

    if (curView.value === 'checkins') {
      const qs = buildQuery({
        date: filterDate.value || TODAY,
        branch: filterBranch.value,
        status: checkinFilterStatus.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        summary: Partial<CheckinSummaryDto>
        roster: DriverCheckInRosterDto[]
        history: { items: DriverCheckInHistoryDto[], total: number }
      }>(`/check-ins${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        Object.assign(checkinSummary, { far_from_vehicle_count: 0, ...envelope.data.summary })
        checkinRoster.value = envelope.data.roster || []
        checkinHistoryRows.value = envelope.data.history?.items || []
        totalCount.value = envelope.data.history?.total || 0
      }
      return
    }

    if (curView.value === 'cus_calendar') {
      const startIso = filterDate.value || TODAY
      const windowDates = buildIsoDates(startIso, 14)
      const endIso = windowDates[windowDates.length - 1] || startIso
      const qs = buildQuery({
        from_date: startIso,
        to_date: endIso,
        q: searchKw.value.trim() || undefined
      })
      const { status, envelope } = await apiRequest<{
        items: CustomerCalendarPlanDto[]
        total: number
      }>(`/calendar-schedules${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        customerCalendarRows.value = envelope.data.items || []
        totalCount.value = envelope.data.total ?? customerCalendarRows.value.length
      }
      return
    }

    // curView === 'avail'
    if (availTimeInvalid.value) {
      availVehMatrixRows.value = []
      totalCount.value = 0
      return
    }
    const qs = buildQuery({
      from_date: availFrom.value || TODAY,
      days: availViewScale.value === 'day' ? 1 : 30,
      view_scale: availViewScale.value,
      start_time: availStart.value || '08:00',
      end_time: availEnd.value || '17:00',
      branch: filterBranch.value,
      min_seats: availMinSeats.value > 0 ? availMinSeats.value : undefined,
      license_class: availDrvLicense.value || undefined,
      checkin_filter: availDrvCheckinFilter.value,
      only_free: true,
      q: searchKw.value.trim() || undefined,
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      dates: string[]
      summary: AvailVehSummaryDto
      items: AvailVehicleMatrixRowDto[]
      total: number
    }>(`/dispatch/available-vehicles-matrix${qs}`, { silent: true })
    if (status === 200 && envelope.ok && envelope.data) {
      availVehDates.value = envelope.data.dates || []
      Object.assign(availVehSummary, envelope.data.summary)
      availVehMatrixRows.value = envelope.data.items || []
      totalCount.value = envelope.data.total
    } else if (status === 404) {
      const fb = await synthesizeAvailVehiclesMatrixFallback({
        startIso: availFrom.value || TODAY,
        viewScale: availViewScale.value,
        availStart: availStart.value,
        availEnd: availEnd.value,
        branchFilter: filterBranch.value,
        minSeats: availMinSeats.value,
        licenseFilter: availDrvLicense.value,
        checkinFilter: availDrvCheckinFilter.value,
        searchKw: searchKw.value,
        page: page.value,
        pageSize: pageSize.value
      })
      availVehDates.value = fb.dates
      Object.assign(availVehSummary, fb.summary)
      availVehMatrixRows.value = fb.items
      totalCount.value = fb.total
    }
  } catch {
    // handled by apiRequest
  }
}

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
  page.value = 1
  void loadActiveView()
}

function onFilterDayType(typeVal: string): void {
  curView.value = 'day'
  filterType.value = typeVal
  onFilterChange()
}

function setAvailViewScale(mode: 'day' | 'month'): void {
  if (availViewScale.value === mode) return
  availViewScale.value = mode
  page.value = 1
  void loadActiveView()
}

function switchView(v: BoardView): void {
  curView.value = v
  page.value = 1
  void loadActiveView()
}

function onFilterChange(): void {
  page.value = 1
  void loadActiveView()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadActiveView()
  }, 250)
}

function openModal(id: string | null): void {
  void bookingModalRef.value?.openForBooking(id)
}

function onDispatchRange(prefill: DispatchPrefillPayload): void {
  void bookingModalRef.value?.openForBooking(null, prefill)
}

function dispatchFromCustomerCalendar(cal: CustomerCalendarPlanDto): void {
  void bookingModalRef.value?.openForBooking(null, {
    startDate: cal.schedule_date || filterDate.value || TODAY,
    endDate: cal.schedule_date || filterDate.value || TODAY,
    startTime: cal.start_time || '08:00',
    endTime: cal.end_time || '17:00',
    driverId: cal.assigned_driver_id || '',
    vehicleId: cal.assigned_vehicle_id || '',
    cusSelect: cal.customer_profile_id ? `PROF:${cal.customer_profile_id}` : 'WALKIN',
    userId: cal.owner_account_id || '',
    passenger: cal.passenger_name || cal.title,
    guestPhone: cal.passenger_phone || '',
    route: cal.route_text || cal.title,
    mapsUrl: cal.maps_url || ''
  })
}

async function onBookingSaved(payload: { isDraft: boolean }): Promise<void> {
  if (payload.isDraft) {
    curView.value = 'draft'
    page.value = 1
  }
  await loadActiveView()
}

async function openOverdueModal(): Promise<void> {
  overdueModalOpen.value = true
  overdueLoading.value = true
  try {
    const qs = buildQuery({
      date: filterDate.value || TODAY,
      branch: filterBranch.value,
      filter_type: 'overdue',
      page: 1,
      per_page: 100
    })
    const { status, envelope } = await apiRequest<{
      kpi: DispatchKpi
      items: BookingRowDto[]
    }>(`/dispatch/board${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      kpi.value = envelope.data.kpi
      overdueModalRows.value = envelope.data.items
    }
  } finally {
    overdueLoading.value = false
  }
}

async function quickResolveBooking(payload: QuickResolvePayload): Promise<void> {
  if (reconcilingOverdue.value) return
  reconcilingOverdue.value = true
  savingDispatch.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/bookings/${encodeURIComponent(payload.id)}/resolve-status`, {
      method: 'POST',
      body: {
        action: payload.action,
        gps_service_km: payload.km,
        new_end_date: payload.action === 'EXTEND_DATE' ? (filterDate.value || TODAY) : undefined
      }
    })
    if (status === 200 && envelope.ok) {
      toast('MSG-COM-S01', 'Success')
      await loadActiveView()
      if (overdueModalOpen.value) await openOverdueModal()
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    reconcilingOverdue.value = false
    savingDispatch.value = false
  }
}

async function runBatchSmartReconcile(): Promise<void> {
  if (reconcilingOverdue.value) return
  reconcilingOverdue.value = true
  savingDispatch.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest('/dispatch/reconcile-overdue', {
      method: 'POST',
      body: {
        date: filterDate.value || TODAY,
        branch: filterBranch.value || undefined,
        mode: 'AUTO_SMART'
      }
    })
    if (status === 200 && envelope.ok) {
      toast('MSG-COM-S01', 'Success')
      overdueModalOpen.value = false
      await loadActiveView()
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    reconcilingOverdue.value = false
    savingDispatch.value = false
  }
}

async function toggleMonthlyOff(b: BookingRowDto): Promise<void> {
  if (b.type !== 'fixed' || !b.vehicleId) return
  const d = filterDate.value || TODAY
  savingDispatch.value = true
  try {
    markLocalSyncActivity()
    const res = b.is_monthly_off && b.monthly_off_id
      ? await apiRequest(`/monthly-off/${encodeURIComponent(b.monthly_off_id)}`, { method: 'DELETE' })
      : await apiRequest('/monthly-off', {
          method: 'POST',
          body: {
            contract_id: b.contract_id || undefined,
            vehicle_id: b.vehicleId,
            off_date: d,
            note_vi: 'Admin ghi nhận khách báo nghỉ dùng xe'
          }
        })
    await loadActiveView()
    if (res.status === 200 && res.envelope.ok) {
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(res.envelope.detail || res.envelope.code || 'MSG-WEB-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingDispatch.value = false
  }
}

async function sendMailM(id: string): Promise<void> {
  if (sendingMailId.value) return
  sendingMailId.value = id
  savingDispatch.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/bookings/${encodeURIComponent(id)}/send-confirmation-email`, {
      method: 'POST'
    })
    if (status === 200 && envelope.ok) {
      await loadActiveView()
      toast('MSG-WEB-S04', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E04', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    sendingMailId.value = null
    savingDispatch.value = false
  }
}

async function deleteDraft(id: string): Promise<void> {
  if (typeof window !== 'undefined' && !window.confirm(msgText('MSG-COM-C01'))) return
  savingDispatch.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/bookings/${encodeURIComponent(id)}`, { method: 'DELETE' })
    if (status === 200 && envelope.ok) {
      await loadActiveView()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingDispatch.value = false
  }
}

watch([page, pageSize], () => {
  void loadActiveView()
})

onMounted(() => {
  const v = String(route.query.view || '')
  if (['day', 'draft', 'mat_veh', 'mat_drv', 'mat_cus', 'avail', 'avail_drv', 'checkins', 'cus_calendar'].includes(v)) {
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
  if (searchTimer) clearTimeout(searchTimer)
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
