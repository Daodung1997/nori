<template>
  <div>
    <!-- Ultra-Slim 5-Column Executive KPI Strip when collapsed -->
    <div
      v-if="kpiCollapsed"
      class="nr-stat-strip"
      data-testid="grid_dispatch_kpis"
    >
      <button
        type="button"
        class="nr-stat-strip-item tone-emerald"
        :class="{ 'is-active': curView === 'day' && !filterType }"
        @click="emit('quickFilter', 'day_all')"
      >
        <span class="nr-stat-strip-left">
          <span class="nr-stat-strip-ico bg-emerald-50 text-emerald-600 border-emerald-200/80">
            <CarFront class="w-3.5 h-3.5" />
          </span>
          <span class="nr-stat-strip-lbl">{{ bi('Chuyến trong ngày', '本日の運行便数', 'Active Today') }}</span>
        </span>
        <span class="nr-stat-strip-val bg-emerald-50 text-emerald-700 border-emerald-200" data-testid="kpi_active_trips">
          {{ kpi.active_trips }}
        </span>
      </button>

      <button
        type="button"
        class="nr-stat-strip-item tone-amber"
        :class="{ 'is-active': curView === 'day' && filterType === 'c_yellow' }"
        @click="emit('quickFilter', 'need_sub')"
      >
        <span class="nr-stat-strip-left">
          <span
            class="nr-stat-strip-ico"
            :class="kpi.need_sub_count > 0 ? 'bg-amber-100 text-amber-700 border-amber-300' : 'bg-slate-50 text-slate-500 border-slate-200'"
          >
            <RefreshCw class="w-3.5 h-3.5" />
          </span>
          <span class="nr-stat-strip-lbl">{{ bi('Cần xe thay thế', '代替手配が必要な便', 'Need Backup') }}</span>
        </span>
        <span
          class="nr-stat-strip-val"
          :class="kpi.need_sub_count > 0 ? 'bg-amber-100 text-amber-800 border-amber-300' : 'bg-slate-100 text-slate-700 border-slate-200'"
          data-testid="kpi_need_sub"
        >
          {{ kpi.need_sub_count }}
        </span>
      </button>

      <button
        type="button"
        class="nr-stat-strip-item tone-violet"
        :class="{ 'is-active': curView === 'draft' }"
        @click="emit('switchView', 'draft')"
      >
        <span class="nr-stat-strip-left">
          <span class="nr-stat-strip-ico bg-violet-50 text-violet-700 border-violet-200">
            <ClipboardList class="w-3.5 h-3.5" />
          </span>
          <span class="nr-stat-strip-lbl">{{ bi('Đơn nháp chờ xếp', '下書き・未割当', 'Draft Queue') }}</span>
        </span>
        <span class="nr-stat-strip-val bg-violet-50 text-violet-700 border-violet-200" data-testid="kpi_unassigned">
          {{ kpi.draft_count }}
        </span>
      </button>

      <button
        type="button"
        class="nr-stat-strip-item tone-sky"
        :class="{ 'is-active': curView === 'day' && filterType === 'shared' }"
        @click="emit('quickFilter', 'shared')"
      >
        <span class="nr-stat-strip-left">
          <span class="nr-stat-strip-ico bg-sky-50 text-sky-700 border-sky-200">
            <Building2 class="w-3.5 h-3.5" />
          </span>
          <span class="nr-stat-strip-lbl">{{ bi('Xe chung chờ duyệt', '法人承認待ち', 'Pending R03') }}</span>
        </span>
        <span
          class="nr-stat-strip-val"
          :class="kpi.pending_corp_count > 0 ? 'bg-sky-100 text-sky-800 border-sky-300' : 'bg-slate-100 text-slate-700 border-slate-200'"
          data-testid="kpi_pending_corp"
        >
          {{ kpi.pending_corp_count }}
        </span>
      </button>

      <NuxtLink
        to="/mileage"
        class="nr-stat-strip-item tone-rose"
      >
        <span class="nr-stat-strip-left">
          <span
            class="nr-stat-strip-ico"
            :class="kpi.over_km_today > 0 ? 'bg-rose-50 text-rose-600 border-rose-200' : 'bg-slate-50 text-slate-500 border-slate-200'"
          >
            <Gauge class="w-3.5 h-3.5" />
          </span>
          <span class="nr-stat-strip-lbl">{{ bi('Xe vượt định mức Km', '距離超過車両', 'Over Km Limit') }}</span>
        </span>
        <span
          class="nr-stat-strip-val"
          :class="kpi.over_km_today > 0 ? 'bg-rose-50 text-rose-700 border-rose-200' : 'bg-slate-100 text-slate-700 border-slate-200'"
          data-testid="kpi_over_km_today"
        >
          {{ kpi.over_km_today }}
        </span>
      </NuxtLink>
    </div>

    <!-- Compact Dispatch Analytics Stat Boxes -->
    <div v-else class="nr-stat-grid" data-testid="grid_dispatch_kpis">
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-emerald clickable"
        :class="{ 'is-active': curView === 'day' && !filterType }"
        @click="emit('quickFilter', 'day_all')"
        @keydown.enter.prevent="emit('quickFilter', 'day_all')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Chuyến chạy trong ngày', '本日の運行便数', 'Active Trips Today') }}</div>
          <span class="nr-stat-icon bg-emerald-50 text-emerald-600 border-emerald-200/80">
            <CarFront class="w-3.5 h-3.5" />
          </span>
        </div>

        <div class="flex flex-col gap-1">
          <div class="nr-stat-main">
            <div class="nr-stat-val-wrap">
              <span class="nr-stat-val text-slate-900" data-testid="kpi_active_trips">{{ kpi.active_trips }}</span>
              <span class="nr-stat-unit">{{ bi('chuyến', '便', 'trips') }}</span>
            </div>
            <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
              {{ kpiInsights.completionPct }}% {{ bi('xong', '完了', 'done') }}
            </span>
          </div>

          <div class="grid grid-cols-12 gap-0.5 h-1" :title="bi('Tiến độ hoàn thành & xe đang chạy', '運行進捗メーター', 'Live trip progress meter')">
            <span
              v-for="seg in 12"
              :key="seg"
              class="rounded-full transition-colors"
              :class="seg <= kpiInsights.doneSegs
                ? 'bg-emerald-500'
                : seg <= kpiInsights.doneSegs + kpiInsights.runningSegs
                  ? 'bg-blue-500'
                  : 'bg-slate-200'"
            />
          </div>
        </div>

        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-blue-700">
              <span class="nr-stat-dot bg-blue-500" />
              {{ bi('Chạy:', '運行:', 'Run:') }} <b>{{ kpiInsights.runningCount }}</b>
            </span>
            <span class="nr-stat-chip text-slate-600">
              {{ bi('Chờ:', '待機:', 'Wait:') }} <b>{{ kpiInsights.waitingCount }}</b>
            </span>
            <span class="nr-stat-chip text-emerald-700">
              {{ bi('Xong:', '完了:', 'Done:') }} <b>{{ kpiInsights.doneCount }}</b>
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-amber clickable"
        :class="{ 'is-active': curView === 'day' && filterType === 'c_yellow' }"
        @click="emit('quickFilter', 'need_sub')"
        @keydown.enter.prevent="emit('quickFilter', 'need_sub')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Chuyến cần xe thay thế', '代替手配が必要な便', 'Trips Needing Replacement') }}</div>
          <span
            class="nr-stat-icon"
            :class="kpi.need_sub_count > 0
              ? 'bg-amber-100 text-amber-700 border-amber-300'
              : 'bg-slate-50 text-slate-500 border-slate-200'"
          >
            <RefreshCw class="w-3.5 h-3.5" />
          </span>
        </div>

        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="kpi.need_sub_count > 0 ? 'text-amber-700' : 'text-slate-800'"
              data-testid="kpi_need_sub"
            >{{ kpi.need_sub_count }}</span>
            <span class="nr-stat-unit">{{ bi('chuyến', '便', 'trips') }}</span>
          </div>
          <span
            v-if="kpi.need_sub_count > 0"
            class="nr-stat-pill bg-amber-100 text-amber-800 border-amber-300"
          >
            <span class="nr-stat-dot bg-amber-500 animate-pulse" />
            {{ bi('Cần BU', '代替要', 'Needs BU') }}
          </span>
          <span
            v-else
            class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200"
          >
            ✔ {{ bi('Ổn định', '安定', 'Covered') }}
          </span>
        </div>

        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-teal-700">
              {{ bi('Đã gán BU:', '代替済:', 'BU:') }} <b>{{ kpiInsights.subAssignedCount }}</b>
            </span>
            <span class="text-slate-500">
              {{ bi('Nghỉ/BD:', '休/整:', 'Off/Mnt:') }} <b class="text-slate-700">{{ kpiInsights.driverLeaveTrips }}/{{ kpiInsights.vehicleMaintTrips }}</b>
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-violet clickable"
        :class="{ 'is-active': curView === 'draft' }"
        @click="emit('switchView', 'draft')"
        @keydown.enter.prevent="emit('switchView', 'draft')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Đơn nháp chờ xếp xe', '下書き・未割当予約', 'Draft Bookings Queue') }}</div>
          <span class="nr-stat-icon bg-violet-50 text-violet-700 border-violet-200">
            <ClipboardList class="w-3.5 h-3.5" />
          </span>
        </div>

        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="kpi.draft_count > 0 ? 'text-violet-700' : 'text-slate-800'"
              data-testid="kpi_unassigned"
            >{{ kpi.draft_count }}</span>
            <span class="nr-stat-unit">{{ bi('đơn nháp', '件', 'drafts') }}</span>
          </div>
          <span class="nr-stat-pill bg-violet-50 text-violet-700 border-violet-200">
            {{ bi('Hàng đợi', '一覧', 'Queue') }} <ArrowUpRight class="w-3 h-3" />
          </span>
        </div>

        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-indigo-700">
              {{ bi('Hợp đồng:', '契約:', 'Acct:') }} <b>{{ kpiInsights.accountDrafts }}</b>
            </span>
            <span class="nr-stat-chip text-slate-600">
              {{ bi('Vãng lai:', '外来:', 'Walk-in:') }} <b>{{ kpiInsights.walkInDrafts }}</b>
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-sky clickable"
        :class="{ 'is-active': curView === 'day' && filterType === 'shared' }"
        @click="emit('quickFilter', 'shared')"
        @keydown.enter.prevent="emit('quickFilter', 'shared')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Xe chung chờ khách duyệt', '法人共有・顧客承認待ち', 'Shared Pending Approval') }}</div>
          <span class="nr-stat-icon bg-sky-50 text-sky-700 border-sky-200">
            <Building2 class="w-3.5 h-3.5" />
          </span>
        </div>

        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="kpi.pending_corp_count > 0 ? 'text-sky-700' : 'text-slate-800'"
              data-testid="kpi_pending_corp"
            >{{ kpi.pending_corp_count }}</span>
            <span class="nr-stat-unit">{{ bi('yêu cầu', '件', 'requests') }}</span>
          </div>
          <span
            class="nr-stat-pill"
            :class="kpi.pending_corp_count > 0
              ? 'bg-sky-100 text-sky-800 border-sky-300'
              : 'bg-slate-100 text-slate-600 border-slate-200'"
          >
            {{ kpi.pending_corp_count > 0 ? bi('Chờ R03', 'R03待', 'Pending') : bi('Đã hết', '完了', 'Clear') }}
          </span>
        </div>

        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-sky-800">
              {{ bi('Xe chung ngày:', '共有便:', 'Shared:') }} <b>{{ kpiInsights.sharedTodayCount }}</b>
            </span>
            <span class="text-slate-500">
              {{ bi('Mail:', '通知:', 'Mail:') }} <b class="text-emerald-700">{{ kpiInsights.sentMailCount }}</b>
            </span>
          </div>
        </div>
      </div>

      <NuxtLink
        to="/mileage"
        class="nr-stat-card tone-rose clickable !no-underline !text-inherit"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Xe vượt định mức Km', '距離超過車両・GPS精算', 'Vehicles Over Km Limit') }}</div>
          <span
            class="nr-stat-icon"
            :class="kpi.over_km_today > 0
              ? 'bg-rose-50 text-rose-600 border-rose-200'
              : 'bg-slate-50 text-slate-500 border-slate-200'"
          >
            <Gauge class="w-3.5 h-3.5" />
          </span>
        </div>

        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="kpi.over_km_today > 0 ? 'text-rose-600' : 'text-slate-800'"
              data-testid="kpi_over_km_today"
            >{{ kpi.over_km_today }}</span>
            <span class="nr-stat-unit">{{ bi('xe vượt', '台', 'vehicles') }}</span>
          </div>
          <span class="nr-stat-pill bg-rose-50 text-rose-700 border-rose-200">
            {{ bi('Đối soát', '精算へ', 'Settle') }} <ArrowUpRight class="w-3 h-3" />
          </span>
        </div>

        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-slate-700">
              {{ bi('Km:', '距離:', 'Km:') }} <b>{{ kpiInsights.totalKmText }}</b>
            </span>
            <span>
              <b :class="kpiInsights.totalExcessFeeVnd > 0 ? 'text-rose-600' : 'text-emerald-700'">{{ kpiInsights.excessFeeText }}</b>
            </span>
          </div>
        </div>
      </NuxtLink>
    </div>

    <!-- End-of-Day Unfinished / Unpicked Overdue Trips Banner -->
    <div
      v-if="(kpi.overdue_count || 0) > 0"
      class="mb-3.5 px-4 py-3 rounded-xl bg-amber-50 border border-amber-300 flex flex-wrap items-center justify-between gap-3 shadow-xs"
      data-testid="banner_overdue_eod"
    >
      <div class="flex items-start gap-2.5 min-w-0">
        <ClockAlert class="w-5 h-5 text-amber-600 shrink-0 mt-0.5" />
        <div class="text-[12.5px] leading-relaxed text-amber-950">
          <div class="font-extrabold">
            {{ bi(
              `⏰ Phát hiện ${kpi.overdue_count} ca chạy quá ngày nhưng chưa đóng trạng thái cuối ngày`,
              `⏰ 終了日を過ぎても未完了の運行便が ${kpi.overdue_count} 件あります`,
              `⏰ ${kpi.overdue_count} past-day trip(s) remain unclosed after end-of-day`
            ) }}
          </div>
          <div class="text-[11.5px] text-amber-800 font-medium">
            {{ bi(
              'Gồm xe đã đón khách nhưng tài xế quên bấm Hoàn thành (cần chốt & quyết toán Km) hoặc xe hết ngày chưa đón khách (cần xác nhận Hủy / No-Show hoặc gia hạn).',
              '乗車中のまま未完了の便（完了確定・距離精算が必要）または未乗車のまま終了した便（No-Show取消または日付延長）が含まれます。',
              'Includes trips with passenger onboard not marked Completed (settle Km) or unpicked WAITING trips at EOD (mark No-Show/Cancel or extend).'
            ) }}
          </div>
        </div>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-sm !bg-white !border-amber-300 !text-amber-900 !min-w-[148px]"
          @click="emit('filterDayType', 'overdue')"
        >
          <CalendarClock class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Lọc trên bảng lịch', '一覧で絞り込む', 'Filter in Schedule') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm btn-warn !min-w-[185px]"
          data-testid="btn_open_overdue_modal"
          @click="emit('openOverdue')"
        >
          <CheckCheck class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi(`Xử lý chốt ca cuối ngày (${kpi.overdue_count})`, `日次未完了を一括処理 (${kpi.overdue_count})`, `Reconcile EOD Trips (${kpi.overdue_count})`) }}</span>
        </button>
      </div>
    </div>

    <!-- Un-checked-in Assigned Drivers Visual Alert Banner -->
    <div
      v-if="unCheckedInTripCount > 0 && (filterDate || TODAY) <= TODAY"
      class="mb-3.5 px-4 py-2.5 rounded-xl bg-rose-50 border border-rose-300 flex flex-wrap items-center justify-between gap-3 shadow-xs"
      data-testid="banner_uncheckin_drivers"
    >
      <div class="flex items-center gap-2.5 min-w-0">
        <span class="px-2 py-0.5 rounded-md bg-rose-600 text-white text-[11px] font-extrabold shrink-0 animate-pulse">
          🚨 CHƯA CHECK-IN
        </span>
        <div class="text-[12.5px] text-rose-950 font-semibold">
          {{ bi(
            `Có ${unCheckedInTripCount} chuyến chạy ngày ${filterDate} tài xế CHƯA Check-in nhận ca trên App!`,
            `${filterDate} の運行便のうち ${unCheckedInTripCount} 便で担当運転手がアプリ未チェックインです！`,
            `${unCheckedInTripCount} scheduled trip(s) on ${filterDate} have assigned drivers NOT checked in yet!`
          ) }}
        </div>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-sm !bg-white !border-rose-300 !text-rose-800"
          data-testid="btn_filter_uncheckin_day"
          @click="emit('filterDayType', 'not_checked_in')"
        >
          🚨 {{ bi('Lọc chuyến chưa Check-in', '未チェックイン便を絞込', 'Filter Un-checked-in') }}
        </button>
        <button
          type="button"
          class="btn btn-sm btn-primary !bg-rose-600 !border-rose-600"
          @click="emit('switchView', 'checkins')"
        >
          📍 {{ bi('Mở Lịch & Lịch sử Check-in', 'チェックイン状況・履歴を開く', 'Open Check-In Roster & History') }}
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { ArrowUpRight, Building2, CalendarClock, CarFront, CheckCheck, ClipboardList, ClockAlert, Gauge, RefreshCw } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import type { BoardView, BookingRowDto, DispatchKpi, MileageDaySummaryDto } from '~/types/dispatch'

const props = defineProps<{
  kpiCollapsed: boolean
  curView: BoardView
  filterType: string
  filterDate: string
  kpi: DispatchKpi
  dayRows: BookingRowDto[]
  draftRows: BookingRowDto[]
  allDaySnapshot: BookingRowDto[]
  allDraftSnapshot: BookingRowDto[]
  mileageDaySummary: MileageDaySummaryDto
  unCheckedInTripCount: number
}>()

const emit = defineEmits<{
  quickFilter: [target: 'day_all' | 'need_sub' | 'shared']
  switchView: [view: BoardView]
  filterDayType: [typeVal: string]
  openOverdue: []
}>()

const { TODAY, bi, vnd } = useNori()

const kpiInsights = computed(() => {
  const sourceDay = props.allDaySnapshot.length ? props.allDaySnapshot : props.dayRows
  const activeDay = sourceDay.filter(r => !r.is_monthly_off)
  const sourceDrafts = props.allDraftSnapshot.length ? props.allDraftSnapshot : props.draftRows

  let runningCount = 0
  let doneCount = 0
  let waitingCount = 0
  let subAssignedCount = 0
  let driverLeaveTrips = 0
  let vehicleMaintTrips = 0
  let sharedTodayCount = 0
  let sentMailCount = 0
  let sumTripGpsKm = 0

  for (const r of activeDay) {
    const step = (r.trip_step || 'WAITING').toUpperCase()
    if (step === 'DONE' || r.status === 'completed') {
      doneCount++
    } else if (step === 'PICKUP' || step === 'ONBOARD') {
      runningCount++
    } else {
      waitingCount++
    }
    if (r.ui_status === 'sub_assigned' || r.status === 'sub_assigned') subAssignedCount++
    if (r.driver_on_leave) driverLeaveTrips++
    if (r.vehicle_on_maint) vehicleMaintTrips++
    if (r.type === 'shared') sharedTodayCount++
    sumTripGpsKm += Number(r.gps_service_km || 0)

    const needsConfirmMail = (r.type !== 'fixed' || r.ui_status === 'sub_assigned')
      && !(r.isWalkIn && !r.guestEmail)
    if (needsConfirmMail && r.mailSent) {
      sentMailCount++
    }
  }

  const totalActive = activeDay.length || props.kpi.active_trips || 0
  const completionPct = totalActive > 0 ? Math.min(100, Math.round((doneCount / totalActive) * 100)) : 0
  const doneSegs = totalActive > 0 ? Math.round((doneCount / totalActive) * 12) : 0
  const runningSegs = totalActive > 0
    ? Math.min(12 - doneSegs, Math.max(runningCount > 0 ? 1 : 0, Math.round((runningCount / totalActive) * 12)))
    : 0

  const walkInDrafts = sourceDrafts.filter(d => d.isWalkIn).length
  const accountDrafts = Math.max(0, (sourceDrafts.length || props.kpi.draft_count) - walkInDrafts)

  const rawKm = props.mileageDaySummary.total_effective_km > 0
    ? props.mileageDaySummary.total_effective_km
    : sumTripGpsKm
  const roundedKm = Math.round(rawKm * 10) / 10
  const totalExcessFeeVnd = props.mileageDaySummary.total_excess_fee_vnd || 0

  return {
    runningCount,
    doneCount,
    waitingCount,
    completionPct,
    doneSegs,
    runningSegs,
    subAssignedCount,
    driverLeaveTrips,
    vehicleMaintTrips,
    accountDrafts,
    walkInDrafts,
    sharedTodayCount,
    sentMailCount,
    totalKmText: `${roundedKm.toLocaleString()} km`,
    totalExcessFeeVnd,
    excessFeeText: vnd(totalExcessFeeVnd)
  }
})
</script>
