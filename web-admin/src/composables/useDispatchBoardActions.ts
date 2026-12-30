import type { ComputedRef, Ref } from 'vue'
import {
  synthesizeAvailVehiclesMatrixFallback,
  synthesizeCustomerAccountMatrixFallback,
  synthesizeCustomerMatrixFallback
} from '~/composables/useDispatchFallbacks'
import { useNori } from '~/composables/useNori'
import { confirmNori } from '~/composables/useNoriConfirm'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import {
  buildIsoDates,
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
  type DispatchKpi,
  type DispatchPrefillPayload,
  type DriverCheckInHistoryDto,
  type DriverCheckInRosterDto,
  type MatrixEntityKind,
  type MatrixRowDto,
  type MatrixScopeOption,
  type MatrixTripDeletePayload,
  type MileageDaySummaryDto,
  type QuickResolvePayload
} from '~/types/dispatch'

export interface DispatchBoardActionDeps {
  curView: Ref<BoardView>
  matrixScope: Ref<MatrixScopeOption>
  availTarget: Ref<AvailTargetOption>
  filterDate: Ref<string>
  filterBranch: Ref<string>
  filterType: Ref<string>
  searchKw: Ref<string>
  page: Ref<number>
  pageSize: Ref<number>
  totalCount: Ref<number>
  availViewScale: Ref<'day' | 'month'>
  availFrom: Ref<string>
  availStart: Ref<string>
  availEnd: Ref<string>
  availMinSeats: Ref<number>
  availDrvLicense: Ref<string>
  availDrvCheckinFilter: Ref<string>
  availTimeInvalid: ComputedRef<boolean>
  branchList: Ref<BranchRow[]>
  kpi: Ref<DispatchKpi>
  dayRows: Ref<BookingRowDto[]>
  draftRows: Ref<BookingRowDto[]>
  allDaySnapshot: Ref<BookingRowDto[]>
  allDraftSnapshot: Ref<BookingRowDto[]>
  mileageDaySummary: MileageDaySummaryDto
  matrixRows: Ref<MatrixRowDto[]>
  matrixDates: Ref<string[]>
  availVehMatrixRows: Ref<AvailVehicleMatrixRowDto[]>
  availVehDates: Ref<string[]>
  availVehSummary: AvailVehSummaryDto
  availDrvRows: Ref<AvailDriverRowDto[]>
  availDrvDates: Ref<string[]>
  availDrvSummary: AvailDrvSummaryDto
  checkinFilterStatus: Ref<string>
  checkinRoster: Ref<DriverCheckInRosterDto[]>
  checkinHistoryRows: Ref<DriverCheckInHistoryDto[]>
  customerCalendarRows: Ref<CustomerCalendarPlanDto[]>
  checkinSummary: CheckinSummaryDto
  overdueModalOpen: Ref<boolean>
  overdueLoading: Ref<boolean>
  reconcilingOverdue: Ref<boolean>
  overdueModalRows: Ref<BookingRowDto[]>
  savingDispatch: Ref<boolean>
  sendingMailId: Ref<string | null>
  nextAbortSignal: () => AbortSignal
}

export function buildCalendarDispatchPrefill(
  cal: CustomerCalendarPlanDto,
  fallbackDate: string
): DispatchPrefillPayload {
  return {
    startDate: cal.schedule_date || fallbackDate,
    endDate: cal.schedule_date || fallbackDate,
    startTime: cal.start_time || '08:00',
    endTime: cal.end_time || '17:00',
    driverId: cal.assigned_driver_id || '',
    vehicleId: cal.assigned_vehicle_id || '',
    cusSelect: cal.customer_profile_id ? `PROF:${cal.customer_profile_id}` : 'WALKIN',
    userId: cal.owner_account_id || '',
    passenger: cal.passenger_name || cal.title,
    guestPhone: cal.passenger_phone || '',
    route: cal.route_text || cal.title,
    mapsUrl: cal.maps_url || '',
    sourceCalendarId: cal.id
  }
}

export function useDispatchBoardActions(deps: DispatchBoardActionDeps) {
  const { TODAY, bi, msgText, toast } = useNori()

  async function loadBranches(): Promise<void> {
    try {
      const { status, envelope } = await apiRequest<{ items: BranchRow[] }>('/branches?per_page=100')
      if (status === 200 && envelope.ok && envelope.data) {
        deps.branchList.value = envelope.data.items
      }
    } catch {
      // handled by apiRequest
    }
  }

  async function loadKpiInsights(): Promise<void> {
    const targetDate = deps.filterDate.value || TODAY
    const branch = deps.filterBranch.value
    const [boardRes, draftRes, kmRes] = await Promise.allSettled([
      apiRequest<{ items: BookingRowDto[] }>(`/dispatch/board${buildQuery({ date: targetDate, branch, per_page: 200 })}`),
      apiRequest<{ items: BookingRowDto[] }>(`/dispatch/drafts${buildQuery({ date: targetDate, branch, per_page: 200 })}`),
      apiRequest<{ summary: MileageDaySummaryDto }>(`/mileage/settlements${buildQuery({ date: targetDate, per_page: 1 })}`)
    ])
    if (boardRes.status === 'fulfilled' && boardRes.value.status === 200 && boardRes.value.envelope.ok && boardRes.value.envelope.data) {
      deps.allDaySnapshot.value = boardRes.value.envelope.data.items || []
    }
    if (draftRes.status === 'fulfilled' && draftRes.value.status === 200 && draftRes.value.envelope.ok && draftRes.value.envelope.data) {
      deps.allDraftSnapshot.value = draftRes.value.envelope.data.items || []
    }
    if (kmRes.status === 'fulfilled' && kmRes.value.status === 200 && kmRes.value.envelope.ok && kmRes.value.envelope.data?.summary) {
      deps.mileageDaySummary.total_effective_km = kmRes.value.envelope.data.summary.total_effective_km || 0
      deps.mileageDaySummary.total_excess_km = kmRes.value.envelope.data.summary.total_excess_km || 0
      deps.mileageDaySummary.total_excess_fee_vnd = kmRes.value.envelope.data.summary.total_excess_fee_vnd || 0
    }
  }

  async function fetchSingleMatrixScope(
    kind: MatrixEntityKind,
    reqPage: number,
    reqPerPage: number,
    signal?: AbortSignal
  ): Promise<{ dates: string[], rows: MatrixRowDto[], total: number, kpi?: DispatchKpi }> {
    const ym = (deps.filterDate.value || TODAY).slice(0, 7)
    const apiMode = ({ mat_veh: 'vehicle', mat_drv: 'driver', mat_cus: 'customer', mat_acc: 'customer_account' } as const)[kind]
    const qs = buildQuery({
      mode: apiMode,
      from_date: `${ym}-01`,
      date: deps.filterDate.value || TODAY,
      days: 30,
      branch: deps.filterBranch.value,
      q: deps.searchKw.value.trim(),
      page: reqPage,
      per_page: reqPerPage
    })
    const { status, envelope } = await apiRequest<{
      mode?: string
      kpi: DispatchKpi
      dates: string[]
      rows: MatrixRowDto[]
      total: number
    }>(`/dispatch/matrix${qs}`, { signal })
    if (status === 200 && envelope.ok && envelope.data) {
      if ((kind === 'mat_cus' || kind === 'mat_acc') && envelope.data.mode && envelope.data.mode !== apiMode) {
        const fbFn = kind === 'mat_acc' ? synthesizeCustomerAccountMatrixFallback : synthesizeCustomerMatrixFallback
        const fb = await fbFn({
          fromDate: `${ym}-01`,
          days: 30,
          branchFilter: deps.filterBranch.value,
          searchKw: deps.searchKw.value,
          page: reqPage,
          pageSize: reqPerPage
        })
        return {
          dates: fb.dates,
          rows: fb.rows.map(r => ({ ...r, rowKind: kind })),
          total: fb.total,
          kpi: envelope.data.kpi
        }
      }
      return {
        dates: envelope.data.dates || [],
        rows: (envelope.data.rows || []).map(r => ({ ...r, rowKind: kind })),
        total: envelope.data.total,
        kpi: envelope.data.kpi
      }
    }
    return { dates: [], rows: [], total: 0 }
  }

  async function fetchAvailableVehiclesPart(signal?: AbortSignal): Promise<number> {
    if (deps.availTimeInvalid.value) {
      deps.availVehMatrixRows.value = []
      return 0
    }
    const isDayScale = deps.availViewScale.value === 'day'
    const qs = buildQuery({
      from_date: deps.availFrom.value || TODAY,
      days: isDayScale ? 1 : 30,
      view_scale: deps.availViewScale.value,
      start_time: isDayScale ? (deps.availStart.value || '08:00') : undefined,
      end_time: isDayScale ? (deps.availEnd.value || '17:00') : undefined,
      branch: deps.filterBranch.value,
      min_seats: deps.availMinSeats.value > 0 ? deps.availMinSeats.value : undefined,
      only_free: true,
      q: deps.searchKw.value.trim() || undefined,
      page: deps.page.value,
      per_page: deps.pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      dates: string[]
      summary: AvailVehSummaryDto
      items: AvailVehicleMatrixRowDto[]
      total: number
    }>(`/dispatch/available-vehicles-matrix${qs}`, { silent: true, signal })
    if (status === 200 && envelope.ok && envelope.data) {
      deps.availVehDates.value = envelope.data.dates || []
      Object.assign(deps.availVehSummary, envelope.data.summary)
      deps.availVehMatrixRows.value = envelope.data.items || []
      return envelope.data.total
    }
    if (status === 404) {
      const fb = await synthesizeAvailVehiclesMatrixFallback({
        startIso: deps.availFrom.value || TODAY,
        viewScale: deps.availViewScale.value,
        availStart: isDayScale ? deps.availStart.value : '00:00',
        availEnd: isDayScale ? deps.availEnd.value : '23:59',
        branchFilter: deps.filterBranch.value,
        minSeats: deps.availMinSeats.value,
        licenseFilter: '',
        checkinFilter: 'all',
        searchKw: deps.searchKw.value,
        page: deps.page.value,
        pageSize: deps.pageSize.value
      })
      deps.availVehDates.value = fb.dates
      Object.assign(deps.availVehSummary, fb.summary)
      deps.availVehMatrixRows.value = fb.items
      return fb.total
    }
    return 0
  }

  async function fetchAvailableDriversPart(signal?: AbortSignal): Promise<number> {
    if (deps.availTimeInvalid.value) {
      deps.availDrvRows.value = []
      return 0
    }
    const isDayScale = deps.availViewScale.value === 'day'
    const qs = buildQuery({
      from_date: deps.availFrom.value || TODAY,
      days: isDayScale ? 1 : 30,
      view_scale: deps.availViewScale.value,
      start_time: isDayScale ? (deps.availStart.value || '08:00') : undefined,
      end_time: isDayScale ? (deps.availEnd.value || '17:00') : undefined,
      branch: deps.filterBranch.value,
      license_class: deps.availDrvLicense.value || undefined,
      checkin_filter: deps.availDrvCheckinFilter.value,
      only_free: true,
      q: deps.searchKw.value.trim() || undefined,
      page: deps.page.value,
      per_page: deps.pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      dates: string[]
      summary: AvailDrvSummaryDto
      items: AvailDriverRowDto[]
      total: number
    }>(`/dispatch/available-drivers-matrix${qs}`, { signal })
    if (status === 200 && envelope.ok && envelope.data) {
      deps.availDrvDates.value = envelope.data.dates || []
      Object.assign(deps.availDrvSummary, envelope.data.summary)
      deps.availDrvRows.value = envelope.data.items || []
      return envelope.data.total
    }
    return 0
  }

  async function loadActiveView(signal?: AbortSignal): Promise<void> {
    const activeSignal = signal ?? deps.nextAbortSignal()
    void loadKpiInsights()
    try {
      if (deps.curView.value === 'day' || deps.curView.value === 'draft') {
        const endpoint = deps.curView.value === 'day' ? '/dispatch/board' : '/dispatch/drafts'
        const qs = buildQuery({
          date: deps.filterDate.value || TODAY,
          branch: deps.filterBranch.value,
          filter_type: deps.filterType.value,
          q: deps.searchKw.value.trim(),
          page: deps.page.value,
          per_page: deps.pageSize.value
        })
        const { status, envelope } = await apiRequest<{
          kpi: DispatchKpi
          items: BookingRowDto[]
          total: number
        }>(`${endpoint}${qs}`, { signal: activeSignal })
        if (status === 200 && envelope.ok && envelope.data) {
          deps.kpi.value = envelope.data.kpi
          if (deps.curView.value === 'day') deps.dayRows.value = envelope.data.items
          else deps.draftRows.value = envelope.data.items
          deps.totalCount.value = envelope.data.total
        }
        return
      }

      if (deps.curView.value === 'matrix') {
        const res = await fetchSingleMatrixScope(deps.matrixScope.value, deps.page.value, deps.pageSize.value, activeSignal)
        if (res.kpi) deps.kpi.value = res.kpi
        deps.matrixDates.value = res.dates
        deps.matrixRows.value = res.rows
        deps.totalCount.value = res.total
        return
      }

      if (deps.curView.value === 'avail') {
        deps.totalCount.value = deps.availTarget.value === 'drv'
          ? await fetchAvailableDriversPart(activeSignal)
          : await fetchAvailableVehiclesPart(activeSignal)
        return
      }

      if (deps.curView.value === 'checkins') {
        const qs = buildQuery({
          date: deps.filterDate.value || TODAY,
          branch: deps.filterBranch.value,
          status: deps.checkinFilterStatus.value,
          q: deps.searchKw.value.trim(),
          page: deps.page.value,
          per_page: deps.pageSize.value
        })
        const { status, envelope } = await apiRequest<{
          summary: Partial<CheckinSummaryDto>
          roster: DriverCheckInRosterDto[]
          history: { items: DriverCheckInHistoryDto[], total: number }
        }>(`/check-ins${qs}`, { signal: activeSignal })
        if (status === 200 && envelope.ok && envelope.data) {
          Object.assign(deps.checkinSummary, { far_from_vehicle_count: 0, ...envelope.data.summary })
          deps.checkinRoster.value = envelope.data.roster || []
          deps.checkinHistoryRows.value = envelope.data.history?.items || []
          deps.totalCount.value = envelope.data.history?.total || 0
        }
        return
      }

      // curView === 'cus_calendar'
      const startIso = deps.filterDate.value || TODAY
      const windowDates = buildIsoDates(startIso, 14)
      const endIso = windowDates[windowDates.length - 1] || startIso
      const qs = buildQuery({
        from_date: startIso,
        to_date: endIso,
        q: deps.searchKw.value.trim() || undefined
      })
      const { status, envelope } = await apiRequest<{
        items: CustomerCalendarPlanDto[]
        total: number
      }>(`/calendar-schedules${qs}`, { signal: activeSignal })
      if (status === 200 && envelope.ok && envelope.data) {
        deps.customerCalendarRows.value = envelope.data.items || []
        deps.totalCount.value = envelope.data.total ?? deps.customerCalendarRows.value.length
      }
    } catch {
      // handled by apiRequest
    }
  }

  async function openOverdueModal(): Promise<void> {
    deps.overdueModalOpen.value = true
    deps.overdueLoading.value = true
    try {
      const qs = buildQuery({
        date: deps.filterDate.value || TODAY,
        branch: deps.filterBranch.value,
        filter_type: 'overdue',
        page: 1,
        per_page: 100
      })
      const { status, envelope } = await apiRequest<{
        kpi: DispatchKpi
        items: BookingRowDto[]
      }>(`/dispatch/board${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        deps.kpi.value = envelope.data.kpi
        deps.overdueModalRows.value = envelope.data.items
      }
    } finally {
      deps.overdueLoading.value = false
    }
  }

  async function quickResolveBooking(payload: QuickResolvePayload): Promise<void> {
    if (deps.reconcilingOverdue.value) return
    deps.reconcilingOverdue.value = true
    deps.savingDispatch.value = true
    try {
      markLocalSyncActivity()
      const { status, envelope } = await apiRequest(`/bookings/${encodeURIComponent(payload.id)}/resolve-status`, {
        method: 'POST',
        body: {
          action: payload.action,
          gps_service_km: payload.km,
          new_end_date: payload.action === 'EXTEND_DATE' ? (deps.filterDate.value || TODAY) : undefined
        }
      })
      if (status === 200 && envelope.ok) {
        toast('MSG-COM-S01', 'Success')
        await loadActiveView()
        if (deps.overdueModalOpen.value) await openOverdueModal()
      } else {
        toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
      }
    } catch {
      toast('MSG-COM-E01', 'Error')
    } finally {
      deps.reconcilingOverdue.value = false
      deps.savingDispatch.value = false
    }
  }

  async function runBatchSmartReconcile(): Promise<void> {
    if (deps.reconcilingOverdue.value) return
    deps.reconcilingOverdue.value = true
    deps.savingDispatch.value = true
    try {
      markLocalSyncActivity()
      const { status, envelope } = await apiRequest('/dispatch/reconcile-overdue', {
        method: 'POST',
        body: {
          date: deps.filterDate.value || TODAY,
          branch: deps.filterBranch.value || undefined,
          mode: 'AUTO_SMART'
        }
      })
      if (status === 200 && envelope.ok) {
        toast('MSG-COM-S01', 'Success')
        deps.overdueModalOpen.value = false
        await loadActiveView()
      } else {
        toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
      }
    } catch {
      toast('MSG-COM-E01', 'Error')
    } finally {
      deps.reconcilingOverdue.value = false
      deps.savingDispatch.value = false
    }
  }

  async function toggleMonthlyOff(b: BookingRowDto): Promise<void> {
    if (b.type !== 'fixed' || !b.vehicleId) return
    const d = deps.filterDate.value || TODAY
    deps.savingDispatch.value = true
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
      deps.savingDispatch.value = false
    }
  }

  async function sendMailM(id: string): Promise<void> {
    if (deps.sendingMailId.value) return
    deps.sendingMailId.value = id
    deps.savingDispatch.value = true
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
      deps.sendingMailId.value = null
      deps.savingDispatch.value = false
    }
  }

  async function execBookingDeleteRequest(
    path: string,
    method: 'DELETE' | 'POST' = 'DELETE',
    body?: Record<string, unknown>,
    onDone?: () => void
  ): Promise<void> {
    deps.savingDispatch.value = true
    try {
      markLocalSyncActivity()
      const { status, envelope } = await apiRequest(path, { method, body })
      if (status === 200 && envelope.ok) {
        onDone?.()
        await loadActiveView()
        toast('MSG-COM-S01', 'Success')
      } else {
        toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
      }
    } catch {
      toast('MSG-COM-E01', 'Error')
    } finally {
      deps.savingDispatch.value = false
    }
  }

  async function deleteMatrixDispatchedTrip({ booking: bk, cellDate }: MatrixTripDeletePayload): Promise<void> {
    if (deps.savingDispatch.value) return
    const slot = bk.start && bk.end ? ` (${bk.start}–${bk.end})` : ''
    const isSpan = Boolean(bk.startDate && bk.endDate && bk.startDate !== bk.endDate)
    const ok = await confirmNori({
      tone: 'danger',
      title: bi('Xác nhận xóa ô lịch điều phối?', 'この配車スケジュールを削除しますか？', 'Delete this dispatched schedule cell?'),
      description: msgText('MSG-COM-C01'),
      items: [`#${bk.bookingNo || bk.id}${bk.passenger ? ` · ${bk.passenger}` : ''} · 📅 ${cellDate}${slot}`],
      impactNote: isSpan
        ? bi(`Chỉ xóa ngày ${cellDate} khỏi dải (${bk.startDate} → ${bk.endDate}); các ngày còn lại được giữ nguyên.`, `${cellDate} のみを期間 (${bk.startDate}〜${bk.endDate}) から削除し、他の日は維持します。`, `Removes only ${cellDate} from range (${bk.startDate} → ${bk.endDate}); remaining days stay intact.`)
        : bi('Lịch điều phối này sẽ được hủy khỏi bảng lịch và giải phóng xe/tài xế trong khung giờ tương ứng.', 'この配車予定は取り消され、該当時間帯の車両・運転手が空き状態に戻ります。', 'This dispatched schedule will be cancelled, freeing up the driver and vehicle for this slot.')
    })
    if (ok) await execBookingDeleteRequest(`/bookings/${encodeURIComponent(bk.id)}${buildQuery({ cell_date: cellDate })}`)
  }

  async function deleteDraft(rowOrId: BookingRowDto | string): Promise<void> {
    const id = typeof rowOrId === 'string' ? rowOrId : rowOrId.id
    const b = typeof rowOrId === 'string' ? deps.draftRows.value.find(r => r.id === id) : rowOrId
    const label = b ? `#${b.bookingNo || b.id}${b.passenger ? ` · ${b.passenger}` : ''}${b.date ? ` (${b.date})` : ''}` : `#${id}`
    const ok = await confirmNori({
      tone: 'danger',
      title: bi('Xác nhận xóa đơn nháp điều phối?', '下書き配車予約を削除しますか？', 'Delete draft dispatch booking?'),
      description: msgText('MSG-COM-C01'),
      items: [label],
      impactNote: bi('Đơn nháp chưa phát hành sẽ được xóa vĩnh viễn khỏi danh sách nháp điều phối.', '未確定の下書き予約はリストから完全に削除されます。', 'Unpublished draft booking will be permanently removed from the drafts queue.')
    })
    if (ok) await execBookingDeleteRequest(`/bookings/${encodeURIComponent(id)}`)
  }

  async function batchDeleteDrafts(payload: { ids: string[], clear: () => void }): Promise<void> {
    if (!payload.ids.length || deps.savingDispatch.value) return
    const previewLabels = payload.ids.map((id) => {
      const b = deps.draftRows.value.find(r => r.id === id)
      return b ? `#${b.bookingNo || b.id}${b.passenger ? ` · ${b.passenger}` : ''}` : `#${id}`
    })
    const ok = await confirmNori({
      tone: 'danger',
      title: bi(`Xác nhận xóa ${payload.ids.length} đơn nháp đã chọn?`, `選択した ${payload.ids.length} 件の下書き予約を削除しますか？`, `Delete ${payload.ids.length} selected draft bookings?`),
      description: msgText('MSG-COM-C01'),
      items: previewLabels,
      impactNote: bi('Toàn bộ các đơn nháp được đánh dấu sẽ được xóa hàng loạt chỉ trong 1 yêu cầu bảo mật.', '選択された下書き予約は1回のセキュア通信で一括削除されます。', 'All checked draft bookings will be removed in a single authenticated batch operation.')
    })
    if (ok) await execBookingDeleteRequest('/bookings/batch-delete', 'POST', { ids: payload.ids }, payload.clear)
  }

  return {
    loadBranches,
    loadKpiInsights,
    loadActiveView,
    openOverdueModal,
    quickResolveBooking,
    runBatchSmartReconcile,
    toggleMonthlyOff,
    sendMailM,
    deleteMatrixDispatchedTrip,
    deleteDraft,
    batchDeleteDrafts
  }
}
