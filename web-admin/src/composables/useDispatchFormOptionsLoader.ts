import type { Ref } from 'vue'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import {
  buildDispatchSeriesRequestBody,
  type DispatchBookingFormModel,
  type DispValidationField,
  type SeriesConflictPolicy,
  type SeriesDirtyFieldKey,
  type SeriesEditScope
} from '~/lib/dispatchSeriesHelpers'
import type { MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import type {
  BookingDetailDto,
  FormDriverOption,
  FormMemberOption,
  FormProfileOption,
  FormVehicleOption,
  PassengerConflictDto
} from '~/types/dispatch'

export interface DispatchFormOptionsState {
  corp_profiles: FormProfileOption[]
  ind_profiles: FormProfileOption[]
  corp_members: FormMemberOption[]
  available_drivers: FormDriverOption[]
  available_vehicles: FormVehicleOption[]
  passenger_conflict: PassengerConflictDto | null
}

export async function fetchAndApplyDispatchFormOptions(params: {
  form: DispatchBookingFormModel
  formOptions: DispatchFormOptionsState
  editingBooking: BookingDetailDto | null
  selectedFormProfile: FormProfileOption | null
  editId: string | null
  sourceCalendarId: string
  activeTargetDatesCsv: string
  todayIso: string
  getLastAutoContractRoute: () => string
  setLastAutoContractRoute: (val: string) => void
  selectedProfileCache: Ref<Record<string, FormProfileOption>>
  selectedDriverCache: Ref<Record<string, FormDriverOption>>
  selectedVehicleCache: Ref<Record<string, FormVehicleOption>>
  resolveDispatchCustomerOption: (val: string) => Promise<MasterSelectOption | null>
  resolveDispatchDriverOption: (val: string) => Promise<MasterSelectOption | null>
  resolveDispatchVehicleOption: (val: string) => Promise<MasterSelectOption | null>
  touch: (field: DispValidationField) => void
  touchOnLoad?: boolean
}): Promise<void> {
  const {
    form,
    formOptions,
    editingBooking,
    selectedFormProfile,
    editId,
    sourceCalendarId,
    activeTargetDatesCsv,
    todayIso
  } = params

  try {
    const isWalkIn = !form.lockedContract && form.cusSelect === 'WALKIN'
    const cusProfileId = isWalkIn
      ? ''
      : form.cusSelect.startsWith('PROF:')
        ? form.cusSelect.slice(5)
        : (editingBooking?.customer_profile_id || '')
    const resolvedUserId = isWalkIn
      ? ''
      : selectedFormProfile && selectedFormProfile.type === 'individual'
        ? (selectedFormProfile.primaryUserId || '')
        : (form.userId || (form.lockedContract && editingBooking ? (editingBooking.requester_account_id || '') : ''))

    const qs = buildQuery({
      start_date: form.date || todayIso,
      end_date: form.endDate || form.date || todayIso,
      start_time: form.start || '08:00',
      end_time: form.end || '17:00',
      target_dates: activeTargetDatesCsv || undefined,
      exclude_booking_id: editId || undefined,
      exclude_calendar_id: !editId && sourceCalendarId ? sourceCalendarId : undefined,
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
      contract_default_route?: string
      contract_default_maps_url?: string
    }>(`/dispatch/form-options${qs}`)

    if (status === 200 && envelope.ok && envelope.data) {
      formOptions.corp_profiles = envelope.data.corp_profiles
      formOptions.ind_profiles = envelope.data.ind_profiles
      formOptions.corp_members = envelope.data.corp_members
      formOptions.available_drivers = envelope.data.available_drivers
      formOptions.available_vehicles = envelope.data.available_vehicles
      formOptions.passenger_conflict = envelope.data.passenger_conflict || null

      const ctRoute = (envelope.data.contract_default_route || '').trim()
      if (
        !editId
        && !sourceCalendarId
        && ctRoute
        && (!form.route.trim() || form.route.trim() === params.getLastAutoContractRoute())
      ) {
        form.route = ctRoute
        form.mapsUrl = (envelope.data.contract_default_maps_url || '').trim()
        params.setLastAutoContractRoute(ctRoute)
      }

      const nextProfCache = { ...params.selectedProfileCache.value }
      for (const p of [...envelope.data.corp_profiles, ...envelope.data.ind_profiles]) nextProfCache[p.id] = p
      params.selectedProfileCache.value = nextProfCache

      const nextDrvCache = { ...params.selectedDriverCache.value }
      for (const d of envelope.data.available_drivers) nextDrvCache[d.id] = d
      params.selectedDriverCache.value = nextDrvCache

      const nextVehCache = { ...params.selectedVehicleCache.value }
      for (const v of envelope.data.available_vehicles) nextVehCache[v.id] = v
      params.selectedVehicleCache.value = nextVehCache

      if (form.cusSelect.startsWith('PROF:') && !params.selectedProfileCache.value[form.cusSelect.slice(5)]) {
        await params.resolveDispatchCustomerOption(form.cusSelect)
      }
      if (form.driverId && !envelope.data.available_drivers.some(d => d.id === form.driverId)) {
        await params.resolveDispatchDriverOption(form.driverId)
      }
      if (form.vehicleId && !envelope.data.available_vehicles.some(v => v.id === form.vehicleId)) {
        await params.resolveDispatchVehicleOption(form.vehicleId)
      }
      if (params.touchOnLoad !== false) {
        if (formOptions.passenger_conflict) {
          params.touch('passenger')
          if (isWalkIn) params.touch('guestPhone')
        }
        if (form.driverId) params.touch('driverId')
        if (form.vehicleId) params.touch('vehicleId')
      }
    }
  } catch {
    // handled by apiRequest
  }
}

export async function executeDispatchSeriesSave(params: {
  bookingId: string
  form: DispatchBookingFormModel
  scope: SeriesEditScope
  rangeFrom: string
  rangeTo: string
  activeRangeDates: string[]
  conflictPolicy: SeriesConflictPolicy
  dirtyFields: SeriesDirtyFieldKey[]
  updateContractDefaults: boolean
  userId: string
  cashAmount: number
  bi: (vi: string, ja: string, en?: string) => string
  msgText: (code: string) => string
  toast: (msg: string, type: 'Success' | 'Error' | 'Info' | 'Warning') => void
}): Promise<{ ok: true } | { ok: false, error: string }> {
  if (!params.dirtyFields.length) {
    return {
      ok: false,
      error: params.bi(
        'Vui lòng thay đổi ít nhất 1 thông tin (Giờ, Tài xế, Xe, Lộ trình...) để cập nhật hàng loạt.',
        '一括更新するには少なくとも1項目（時刻・運転手・車両・ルート等）を変更してください。',
        'Please modify at least 1 field (Time, Driver, Vehicle, Route...) to batch-update.'
      )
    }
  }
  if (params.scope === 'RANGE' && !params.activeRangeDates.length) {
    return {
      ok: false,
      error: params.bi(
        'Chưa có ngày nào được chọn trong khoảng A → B.',
        '期間 A → B 内で対象日が選択されていません。',
        'No target dates selected in range A → B.'
      )
    }
  }
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<{
      updated_count: number
      skipped_completed_dates: string[]
      skipped_conflicts: Array<{ date: string, booking_no: string, reason: string }>
    }>(`/bookings/${encodeURIComponent(params.bookingId)}/series-update`, {
      method: 'POST',
      body: buildDispatchSeriesRequestBody({
        form: params.form,
        scope: params.scope,
        rangeFrom: params.rangeFrom,
        rangeTo: params.rangeTo,
        activeRangeDates: params.activeRangeDates,
        conflictPolicy: params.conflictPolicy,
        dirtyFields: params.dirtyFields,
        updateContractDefaults: params.updateContractDefaults,
        userId: params.userId,
        cashAmount: params.cashAmount
      })
    })
    if (status !== 200 || !envelope.ok || !envelope.data) {
      const code = envelope.code || 'MSG-WEB-E01'
      const baseMsg = envelope.message
        ? params.bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
        : params.msgText(code)
      return {
        ok: false,
        error: envelope.detail ? `${baseMsg} (${envelope.detail})` : baseMsg
      }
    }
    const d = envelope.data
    const skipNotice = d.skipped_conflicts?.length
      ? params.bi(
          ` (bỏ qua ${d.skipped_conflicts.length} ngày trùng lịch)`,
          `（重複 ${d.skipped_conflicts.length} 日スキップ）`,
          ` (skipped ${d.skipped_conflicts.length} conflicting day(s))`
        )
      : ''
    params.toast(
      params.bi(
        `✅ Đã cập nhật hàng loạt ${d.updated_count} chuyến trong chuỗi lịch!${skipNotice}`,
        `✅ スケジュールシリーズ ${d.updated_count} 便を一括更新しました！${skipNotice}`,
        `✅ Batch-updated ${d.updated_count} trip(s) in series!${skipNotice}`
      ),
      'Success'
    )
    return { ok: true }
  } catch {
    return { ok: false, error: params.msgText('MSG-COM-E01') }
  }
}
