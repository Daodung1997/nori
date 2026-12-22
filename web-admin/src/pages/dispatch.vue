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
        @click="quickFilterFromKpi('day_all')"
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
        @click="quickFilterFromKpi('need_sub')"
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
        @click="switchView('draft')"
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
        @click="quickFilterFromKpi('shared')"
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
      <!-- Box 1: Active Trips on View Date -->
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-emerald clickable"
        :class="{ 'is-active': curView === 'day' && !filterType }"
        @click="quickFilterFromKpi('day_all')"
        @keydown.enter.prevent="quickFilterFromKpi('day_all')"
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

      <!-- Box 2: Trips Needing Substitute / Replacement Vehicle -->
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-amber clickable"
        :class="{ 'is-active': curView === 'day' && filterType === 'c_yellow' }"
        @click="quickFilterFromKpi('need_sub')"
        @keydown.enter.prevent="quickFilterFromKpi('need_sub')"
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

      <!-- Box 3: Draft Bookings Waiting for Dispatch Assignment -->
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-violet clickable"
        :class="{ 'is-active': curView === 'draft' }"
        @click="switchView('draft')"
        @keydown.enter.prevent="switchView('draft')"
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

      <!-- Box 4: Corporate Shared Bookings Pending R03 Approval -->
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-sky clickable"
        :class="{ 'is-active': curView === 'day' && filterType === 'shared' }"
        @click="quickFilterFromKpi('shared')"
        @keydown.enter.prevent="quickFilterFromKpi('shared')"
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

      <!-- Box 5: Vehicles Over Daily Km Quota & Mileage Telemetry -->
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
          @click="curView = 'day'; filterType = 'overdue'; onFilterChange()"
        >
          <CalendarClock class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Lọc trên bảng lịch', '一覧で絞り込む', 'Filter in Schedule') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm btn-warn !min-w-[185px]"
          data-testid="btn_open_overdue_modal"
          @click="openOverdueModal"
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
          @click="curView = 'day'; filterType = 'not_checked_in'; onFilterChange()"
        >
          🚨 {{ bi('Lọc chuyến chưa Check-in', '未チェックイン便を絞込', 'Filter Un-checked-in') }}
        </button>
        <button
          type="button"
          class="btn btn-sm btn-primary !bg-rose-600 !border-rose-600"
          @click="switchView('checkins')"
        >
          📍 {{ bi('Mở Lịch & Lịch sử Check-in', 'チェックイン状況・履歴を開く', 'Open Check-In Roster & History') }}
        </button>
      </div>
    </div>

    <div class="card">
      <!-- 8 Synchronized View Tabs -->
      <div class="tabs bg-[#F8FAFC] px-3" data-testid="tab_board_view">
        <button type="button" :class="{ active: curView === 'day' }" @click="switchView('day')">
          {{ bi('📋 Lịch trong ngày', '📋 日次スケジュール', '📋 Daily Schedule') }}
        </button>
        <button type="button" :class="{ active: curView === 'draft' }" @click="switchView('draft')">
          📝 {{ bi('Đơn nháp', '下書き', 'Drafts') }} ({{ kpi.draft_count }})
        </button>
        <button type="button" :class="{ active: curView === 'mat_veh' }" @click="switchView('mat_veh')">
          {{ bi('🚘 Lưới 30 ngày · Theo Xe', '🚘 30日表 · 車両別', '🚘 30-Day · By Vehicle') }}
        </button>
        <button type="button" :class="{ active: curView === 'mat_drv' }" @click="switchView('mat_drv')">
          {{ bi('👤 Lưới 30 ngày · Theo Tài xế', '👤 30日表 · 運転手別', '👤 30-Day · By Driver') }}
        </button>
        <button
          type="button"
          data-testid="tab_matrix_customer"
          :class="{ active: curView === 'mat_cus' }"
          @click="switchView('mat_cus')"
        >
          {{ bi('🏢 Lưới 30 ngày · Theo Khách hàng', '🏢 30日表 · 顧客別', '🏢 30-Day · By Customer') }}
        </button>
        <button
          type="button"
          data-testid="tab_avail_vehicles"
          :class="{ active: curView === 'avail' }"
          @click="switchView('avail')"
        >
          {{ bi('🟢 Xe trống (Giờ / 30 ngày)', '🟢 空き車両（時間・30日表）', '🟢 Available Vehicles (Day / 30d)') }}
        </button>
        <button
          type="button"
          data-testid="tab_avail_drivers_30d"
          :class="{ active: curView === 'avail_drv' }"
          @click="switchView('avail_drv')"
        >
          {{ bi('🧑‍✈️ Lái xe trống (Giờ / 30 ngày)', '🧑‍✈️ 空き運転手（時間・30日表）', '🧑‍✈️ Free Drivers (Day / 30d)') }}
        </button>
        <button
          type="button"
          data-testid="tab_driver_checkins"
          :class="{ active: curView === 'checkins' }"
          @click="switchView('checkins')"
        >
          <span>{{ bi('📍 Lịch & Lịch sử Check-in', '📍 出勤チェックイン・履歴', '📍 Check-In & History') }}</span>
          <span
            v-if="unCheckedInTripCount > 0"
            class="ml-1 px-1.5 py-0.2 rounded-full bg-rose-600 text-white text-[10.5px] font-extrabold"
          >
            {{ unCheckedInTripCount }}
          </span>
        </button>
        <button
          type="button"
          data-testid="tab_customer_calendars"
          :class="{ active: curView === 'cus_calendar' }"
          @click="switchView('cus_calendar')"
        >
          <span>{{ bi('📅 Lịch KH lên trước', '📅 顧客予定カレンダー', '📅 Customer Plans') }}</span>
        </button>
      </div>

      <!-- Filter Bar -->
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div v-if="curView !== 'avail' && curView !== 'avail_drv'" class="field w-[258px]">
          <label>{{ bi('Ngày xem', '対象日', 'View Date') }}</label>
          <div class="flex items-center gap-1.5">
            <div class="flex-1 min-w-0">
              <NoriDatePicker
                v-model="filterDate"
                test-id="inp_filter_date"
                @change="onFilterChange"
              />
            </div>
            <button
              type="button"
              data-testid="btn_filter_today"
              class="btn btn-sm shrink-0 !min-w-[82px] !px-2.5"
              :class="filterDate === TODAY ? '!bg-blue-50 !border-blue-300 !text-blue-700' : '!bg-white'"
              :title="bi('Về ngày hôm nay', '本日に戻る', 'Jump to Today')"
              @click="filterDate = TODAY; onFilterChange()"
            >
              <span>📅 {{ bi('Hôm nay', '本日', 'Today') }}</span>
            </button>
          </div>
        </div>

        <div class="field w-[240px]">
          <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
          <NoriMasterSelect
            ref="dispBranchFilterRef"
            v-model="filterBranch"
            :fetch-page="branchFilterLoader.fetchPage"
            :resolve-selected="branchFilterLoader.resolveSelected"
            :placeholder="bi('Tất cả chi nhánh', '全拠点', 'All Branches')"
            :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称・地域で検索...', 'Search branch code, name, region...')"
            test-id="sel_branch_filter"
            @change="onFilterChange"
          />
        </div>

        <div v-if="curView === 'day' || curView === 'draft'" class="field w-[220px]">
          <label>{{ bi('Loại thuê / Trạng thái', '契約区分・ステータス', 'Rental Type / Status') }}</label>
          <select v-model="filterType" class="input" data-testid="sel_filter_type" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="fixed">{{ bi('Xe riêng cố định', '月極・専属固定', 'Dedicated Monthly') }}</option>
            <option value="shared">{{ bi('Xe chung phòng ban', '月極・部署共有', 'Shared Monthly') }}</option>
            <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
            <option value="c_green">{{ bi('🟢 Đủ thông tin', '🟢 手配完了', '🟢 Confirmed') }}</option>
            <option value="c_yellow">{{ bi('🟡 Chờ bổ sung', '🟡 情報未確定', '🟡 Pending Info') }}</option>
            <option value="c_keep">{{ bi('⚪ Giữ chỗ tạm', '⚪ 仮予約', '⚪ Tentative Hold') }}</option>
            <option v-if="curView === 'day'" value="not_checked_in">
              🚨 {{ bi('Tài xế CHƯA Check-in', 'アプリ未チェックイン', 'Driver NOT Checked In') }}
            </option>
            <option v-if="curView === 'day'" value="checked_in">
              ✅ {{ bi('Tài xế ĐÃ Check-in', 'チェックイン済み', 'Driver Checked In') }}
            </option>
            <option v-if="curView === 'day'" value="overdue">
              ⏰ {{ bi('Ca quá hạn chưa chốt cuối ngày', '期限超過・未完了便', 'Overdue Unfinished Trips') }} ({{ kpi.overdue_count || 0 }})
            </option>
          </select>
        </div>

        <div v-if="curView === 'checkins'" class="field w-[265px]">
          <label>{{ bi('Trạng thái Check-in', 'チェックイン状態', 'Check-In Status') }}</label>
          <select v-model="checkinFilterStatus" class="input" data-testid="sel_checkin_status" @change="onFilterChange">
            <option value="all">{{ bi('Tất cả nhân viên lái xe', 'すべての運転手', 'All Drivers') }}</option>
            <option value="scheduled_not_checked_in">🚨 {{ bi('Có chuyến hôm nay · Chưa Check-in', '本日運行あり・未チェックイン', 'Has Trip · Not Checked In') }}</option>
            <option value="not_checked_in">⚠️ {{ bi('Toàn bộ Chưa Check-in', '未チェックイン全員', 'All Not Checked In') }}</option>
            <option value="checked_in">✅ {{ bi('Đã Check-in trong ngày', 'チェックイン済み', 'Checked In') }}</option>
            <option value="far_from_vehicle">📍 {{ bi(`Check-in xa xe > 500m (${checkinSummary.far_from_vehicle_count})`, `車両から500m超 (${checkinSummary.far_from_vehicle_count})`, `>500m from Vehicle (${checkinSummary.far_from_vehicle_count})`) }}</option>
          </select>
        </div>

        <div v-if="curView !== 'avail' && curView !== 'avail_drv'" class="field w-[340px]">
          <label>{{ bi('Tìm kiếm', '検索', 'Search') }}</label>
          <input
            v-model="searchKw"
            type="search"
            class="input"
            data-testid="inp_search_disp"
            :placeholder="curView === 'mat_cus'
              ? bi('Mã KH, tên công ty/khách, mã booking, biển số...', '顧客コード・社名・予約番号・車両番号...', 'Customer code/name, booking ID, plate...')
              : bi('Mã booking, tên khách, tên tài xế...', '予約番号・顧客名・運転手名...', 'Booking ID, customer, driver...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>

        <!-- Unified Availability Filter Bar (Shared 1:1 between Available Vehicles & Available Drivers) -->
        <div
          v-if="curView === 'avail' || curView === 'avail_drv'"
          data-testid="filter_unified_availability"
          class="flex gap-2.5 flex-wrap items-end"
        >
          <div class="field w-[244px]">
            <label class="req">
              {{ availViewScale === 'day'
                ? bi('Ngày xem khung giờ', '対象日（時間割）', 'Selected Day (Hourly)')
                : bi('Từ ngày (Lưới 30 ngày)', '開始日（30日間）', 'Start Date (30-Day Grid)')
              }}
            </label>
            <div class="flex items-center gap-1.5">
              <div class="flex-1 min-w-0">
                <NoriDatePicker
                  v-model="availFrom"
                  test-id="inp_avail_from"
                  @change="onAvailDateChange"
                />
              </div>
              <button
                type="button"
                data-testid="btn_avail_today"
                class="btn btn-sm shrink-0 !min-w-[78px] !px-2"
                :class="availFrom === TODAY ? '!bg-blue-50 !border-blue-300 !text-blue-700' : '!bg-white'"
                :title="bi('Về ngày hôm nay', '本日に戻る', 'Jump to Today')"
                @click="availFrom = TODAY; onAvailDateChange()"
              >
                <span>📅 {{ bi('Hôm nay', '本日', 'Today') }}</span>
              </button>
            </div>
          </div>

          <div class="field w-[124px]">
            <label class="req">{{ bi('Khung giờ từ', '開始時刻', 'From Time') }}</label>
            <NoriTimePicker v-model="availStart" test-id="inp_avail_start" @change="onFilterChange" />
          </div>

          <div class="field w-[124px]">
            <label class="req">{{ bi('Đến giờ', '終了時刻', 'To Time') }}</label>
            <NoriTimePicker v-model="availEnd" test-id="inp_avail_end" @change="onFilterChange" />
          </div>

          <div class="field w-[156px]">
            <label>{{ bi('Số chỗ tối thiểu', '最低定員', 'Min Seats') }}</label>
            <select v-model.number="availMinSeats" class="input" data-testid="sel_avail_seats" @change="onFilterChange">
              <option :value="0">{{ bi('Tất cả dòng xe', 'すべての車種', 'All Vehicle Sizes') }}</option>
              <option :value="4">{{ bi('Từ 4–7 chỗ', '4〜7人乗り以上', '4–7 Seats+') }}</option>
              <option :value="10">{{ bi('Từ 10–16 chỗ', '10〜16人乗り以上', '10–16 Seats+') }}</option>
              <option :value="29">{{ bi('Từ 29–34 chỗ', '29〜34人乗り', '29–34 Seats') }}</option>
            </select>
          </div>

          <div class="field w-[132px]">
            <label>{{ bi('Hạng bằng lái', '免許区分', 'License Class') }}</label>
            <select v-model="availDrvLicense" class="input" data-testid="sel_avail_drv_license" @change="onFilterChange">
              <option value="">{{ bi('Tất cả bằng', '全免許', 'All Classes') }}</option>
              <option value="B2">B2</option>
              <option value="C">C</option>
              <option value="D">D</option>
              <option value="D2">D2</option>
              <option value="E">E</option>
            </select>
          </div>

          <div class="field w-[172px]">
            <label>{{ bi('Trạng thái Check-in', '出勤チェックイン', 'Check-In Status') }}</label>
            <select v-model="availDrvCheckinFilter" class="input" data-testid="sel_avail_drv_checkin" @change="onFilterChange">
              <option value="all">{{ bi('Tất cả', 'すべて', 'All') }}</option>
              <option value="checked_in">✅ {{ bi('Đã Check-in', 'チェックイン済', 'Checked In') }}</option>
              <option value="not_checked_in">🚨 {{ bi('Chưa Check-in', '未チェックイン', 'Not Checked In') }}</option>
            </select>
          </div>

          <div class="field w-[235px]">
            <label>{{ bi('Tìm biển số / dòng xe / tài xế / SĐT', '車両番号・車種・運転手・電話', 'Search plate / model / driver / phone') }}</label>
            <input
              v-model="searchKw"
              type="search"
              class="input"
              data-testid="inp_search_avail_unified"
              :placeholder="bi('Biển số, dòng xe, tên TX, SĐT...', '車両番号・車種・名前・電話...', 'Plate, model, driver, phone...')"
              @input="onSearchInput"
            >
          </div>
        </div>

        <!-- Status Legend (Daily / Draft / Matrix views) -->
        <div v-if="curView !== 'avail' && curView !== 'avail_drv' && curView !== 'checkins'" class="flex gap-1.5 items-center text-[11px] flex-wrap ml-auto">
          <span class="badge ok">{{ bi('🟢 Đủ thông tin', '🟢 手配完了', '🟢 Confirmed') }}</span>
          <span class="badge warn">{{ bi('🟡 Chờ bổ sung', '🟡 要確認', '🟡 Pending') }}</span>
          <span class="badge">{{ bi('⚪ Giữ chỗ tạm', '⚪ 仮予約', '⚪ Tentative') }}</span>
          <span class="badge danger">{{ bi('🔴 Bảo dưỡng / Đăng kiểm', '🔴 整備・車検', '🔴 Maintenance') }}</span>
          <span class="badge orange">{{ bi('🟠 Nghỉ phép', '🟠 休暇', '🟠 On Leave') }}</span>
          <span class="badge teal">{{ bi('+ Chạy nối chuyến (Nhiều chuyến/ngày)', '+ 同日複数便（連続運行）', '+ Multi-leg trips same day') }}</span>
        </div>
      </div>

      <!-- VIEW 1: DAILY SCHEDULE -->
      <div v-if="curView === 'day'" class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_dispatch_board">
          <thead>
            <tr>
              <th>{{ bi('Mã Booking', '予約番号', 'Booking ID') }}</th>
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
                b.is_monthly_off ? 'row-teal' : ''
              ]"
            >
              <td class="whitespace-nowrap">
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
                      @click="sendMailM(b.id)"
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
                    @click="sendMailM(b.id)"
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
                    @click="openModal(b.id)"
                  >
                    {{ b.ui_status === 'need_sub' && !b.is_monthly_off ? bi('🔄 Đổi xe', '🔄 車両変更', '🔄 Reassign') : bi('✏️ Sửa', '✏️ 編集', '✏️ Edit') }}
                  </button>
                  <button
                    v-if="b.type === 'fixed' && b.vehicleId && !b.is_overdue"
                    type="button"
                    class="btn btn-sm"
                    :class="b.is_monthly_off ? 'btn-teal' : ''"
                    @click="toggleMonthlyOff(b)"
                  >
                    {{ b.is_monthly_off ? bi('↩️ Hủy nghỉ', '運休解除', 'Undo Off') : bi('🏖️ Báo nghỉ', '運休登録', 'Report Off') }}
                  </button>
                  <template v-if="b.is_overdue">
                    <button
                      type="button"
                      class="btn btn-sm btn-primary"
                      @click="quickResolveBooking({ id: b.id, action: 'COMPLETE', km: b.gps_service_km })"
                    >
                      ✅ {{ bi('Chốt xong', '完了確定', 'Complete') }}
                    </button>
                    <button
                      type="button"
                      class="btn btn-sm btn-danger"
                      @click="quickResolveBooking({ id: b.id, action: 'NO_SHOW_CANCEL' })"
                    >
                      🚫 {{ bi('Hủy No-Show', '未乗車取消', 'No-Show') }}
                    </button>
                  </template>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <!-- VIEW 2: DRAFTS -->
      <div v-else-if="curView === 'draft'" class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_dispatch_board">
          <thead>
            <tr>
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
              <td colspan="11" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr v-for="b in draftRows" :key="b.id" class="row-warn">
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
                  <button type="button" class="btn btn-sm btn-primary" @click="openModal(b.id)">
                    ✏️ {{ bi('Hoàn thiện', '編集・確定', 'Complete') }}
                  </button>
                  <button type="button" class="btn btn-sm btn-danger" @click="deleteDraft(b.id)">
                    🗑️ {{ bi('Xóa', '削除', 'Delete') }}
                  </button>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <!-- VIEW 3, 4 & 5: 30-DAY MATRIX (BY VEHICLE / BY DRIVER / BY CUSTOMER) -->
      <div v-else-if="curView === 'mat_veh' || curView === 'mat_drv' || curView === 'mat_cus'" class="table-wrap">
        <table class="tbl tbl-matrix" data-testid="tbl_dispatch_board">
          <thead>
            <tr>
              <th class="sticky left-0 z-10 min-w-[155px] sm:min-w-[195px] lg:min-w-[235px] !bg-[#EFF6FF]">
                {{
                  curView === 'mat_veh'
                    ? bi('🚘 Xe', '🚘 車両', '🚘 Vehicle')
                    : curView === 'mat_drv'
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
                <template v-if="curView === 'mat_veh'">
                  <b>{{ row.plate }}</b>
                  <span class="badge text-[10px] ml-1">{{ row.branch }}</span>
                  <div class="muted text-[11px]">{{ row.model }} (≥{{ row.minLicense }})</div>
                </template>
                <template v-else-if="curView === 'mat_drv'">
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
                <template v-if="curView === 'mat_veh' && cell.maint">
                  <div class="font-bold text-[10.5px]">
                    🔴 {{ maintTypeLabel(cell.maint.type) }}
                  </div>
                  <div class="text-[9.5px]">
                    {{ shortDate(cell.maint.from) }}→{{ shortDate(cell.maint.to) }}
                  </div>
                </template>
                <template v-else-if="curView === 'mat_veh' && (row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length">
                  <div class="font-bold text-[10.5px]">🔑 {{ bi('Nổ máy', '始動要', 'Warm-up') }} ({{ row.idleDays }}d)</div>
                </template>
                <template v-else-if="curView === 'mat_drv' && cell.leave">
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
                    <div class="cursor-pointer mb-0.5" @click="openModal(bk.id)">
                      <b>
                        {{ bk.bookingNo || bk.id }} {{ (bk.passenger || '').split(' ')[0] }}
                        <span v-if="bk.mailSent && (bk.type !== 'fixed' || bk.status === 'sub_assigned')">✉️</span>
                        <span v-if="bk.status === 'sub_assigned'">🔄</span>
                      </b>
                      <div class="text-[10px] opacity-85">
                        <template v-if="curView === 'mat_veh'">
                          {{ bk.driverName || '' }}
                        </template>
                        <template v-else-if="curView === 'mat_drv'">
                          {{ bk.vehiclePlate || '' }}
                        </template>
                        <template v-else>
                          {{ [bk.vehiclePlate, bk.driverName].filter(Boolean).join(' · ') || (bk.start && bk.end ? `${bk.start}–${bk.end}` : '') }}
                        </template>
                      </div>
                    </div>
                  </div>
                  <div v-if="curView === 'mat_drv'" class="mt-1">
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
                  <div v-if="curView === 'mat_cus' && cell.monthlyOff" class="mt-0.5 text-[9.5px] font-bold text-[#0F766E]">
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

      <!-- VIEW 6: UNIFIED AVAILABLE VEHICLES (2 MODES: DAY HOURLY 00h-23h vs MONTH 30-DAY GRID) -->
      <div v-else-if="curView === 'avail'" data-testid="section_avail_vehicles">
        <!-- Mode Switcher & Summary Strip -->
        <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2.5 text-[12px]">
          <div class="flex flex-wrap items-center gap-2">
            <!-- 2-Mode Segmented Toggle: Day (Hourly) vs Month (30-Day Grid) -->
            <div class="inline-flex items-center p-0.5 rounded-lg bg-slate-200/85 border border-slate-300" data-testid="seg_avail_veh_mode">
              <button
                type="button"
                data-testid="btn_avail_scale_day"
                class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
                :class="availViewScale === 'day' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
                @click="setAvailViewScale('day')"
              >
                🕐 {{ bi('Xem theo Ngày (Khung giờ)', '日別表示（時間帯）', 'By Day (Hourly Slots)') }}
              </button>
              <button
                type="button"
                data-testid="btn_avail_scale_month"
                class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
                :class="availViewScale === 'month' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
                @click="setAvailViewScale('month')"
              >
                📅 {{ bi('Xem theo Tháng (Lưới 30 ngày)', '月間表示（30日表）', 'By Month (30-Day Grid)') }}
              </button>
            </div>

            <span class="font-extrabold text-slate-800">
              🚘 {{ availViewScale === 'day'
                ? bi(
                  `${availVehSummary.free_on_start_date_count} xe trống khung ${availStart}–${availEnd} ngày ${availFrom}`,
                  `${availFrom} (${availStart}〜${availEnd}) 空き車両 ${availVehSummary.free_on_start_date_count}台`,
                  `${availVehSummary.free_on_start_date_count} vehicle(s) free ${availStart}–${availEnd} on ${availFrom}`
                )
                : bi(
                  `${availVehSummary.total_available_vehicles} xe có lịch trống trong 30 ngày (${availVehSummary.free_on_start_date_count} trống ngày ${availFrom})`,
                  `30日間で空きのある車両 ${availVehSummary.total_available_vehicles}台（${availFrom} 当日空き ${availVehSummary.free_on_start_date_count}台）`,
                  `${availVehSummary.total_available_vehicles} vehicle(s) available in 30 days (${availVehSummary.free_on_start_date_count} free on ${availFrom})`
                )
              }}
            </span>
            <span class="badge ok">✅ {{ bi('TX đã Check-in:', '出勤済:', 'Checked In:') }} {{ availVehSummary.checked_in_count }}</span>
            <span class="badge danger">🚨 {{ bi('TX chưa Check-in:', '未出勤:', 'Not Checked In:') }} {{ availVehSummary.not_checked_in_count }}</span>
          </div>

          <div class="text-[11.5px] font-bold text-blue-700">
            👆 {{ availViewScale === 'day'
              ? bi('Kéo chuột qua một dải ô giờ trống (hoặc click ô đầu → click ô cuối) để điều xe theo dải giờ', '空き時間セルをドラッグ（または開始→終了セルをクリック）して時間帯配車', 'Drag across free hour slots (or click start → click end) to dispatch a time range')
              : bi('Kéo chuột qua một dải ngày trống (hoặc click ngày đầu → click ngày cuối) để điều xe nhiều ngày', '30日表の空きセルをドラッグ（または開始日→終了日をクリック）して複数日配車', 'Drag across free days (or click start → click end day) to dispatch a multi-day range')
            }}
          </div>
        </div>

        <!-- Live Range Selection Floating Action Strip (Vehicles) -->
        <div
          v-if="availRangeSel.active && availRangeSel.kind === 'veh'"
          data-testid="bar_avail_range_selection"
          class="px-4 py-2 bg-blue-600 text-white border-b border-blue-700 flex flex-wrap items-center justify-between gap-2 text-[12px]"
        >
          <div class="flex flex-wrap items-center gap-2">
            <span class="px-2 py-0.5 rounded bg-white/20 font-extrabold text-[11px]">
              {{ availRangeSummary.countLabel }}
            </span>
            <span class="font-extrabold">
              {{ availRangeSel.rowLabel }} · {{ availRangeSummary.windowLabel }}
            </span>
            <span v-if="availRangeSel.isPinned" class="text-blue-100 text-[11.5px]">
              ({{ bi('Di chuột & click ô kết thúc trên cùng hàng để chọn cả dải, hoặc mở form ngay', '同じ行の終了セルをクリックして範囲確定、または今すぐ配車フォームを開く', 'Move & click end cell on same row to complete range, or open form now') }})
            </span>
          </div>
          <div class="flex items-center gap-1.5">
            <button
              type="button"
              data-testid="btn_confirm_avail_range"
              class="h-7 px-3 rounded-lg border-0 bg-white text-blue-700 hover:bg-blue-50 font-extrabold text-[11.5px] cursor-pointer transition-colors"
              @click="commitAvailRangeSelection"
            >
              ＋ {{ bi('Mở form điều xe dải này', 'この範囲で配車フォームを開く', 'Dispatch Selected Range') }}
            </button>
            <button
              type="button"
              data-testid="btn_cancel_avail_range"
              class="h-7 px-2.5 rounded-lg border border-white/35 bg-blue-700/60 hover:bg-blue-800 text-white font-bold text-[11.5px] cursor-pointer transition-colors"
              @click="clearAvailRangeSelection"
            >
              ✕ {{ bi('Bỏ chọn', '解除', 'Cancel') }}
            </button>
          </div>
        </div>

        <!-- MODE A: DAY VIEW WITH 24 HOURLY SLOTS (00h – 23h) -->
        <div v-if="availViewScale === 'day'" class="table-wrap">
          <table class="tbl tbl-matrix" data-testid="tbl_dispatch_board">
            <thead>
              <tr>
                <th class="sticky left-0 z-10 min-w-[265px] sm:min-w-[295px] !bg-[#EFF6FF]">
                  {{ bi(`🚘 Xe trống ngày ${availFrom} · TX & GPS`, `🚘 ${availFrom} 空き車両・担当運転手`, `🚘 Free Vehicles (${availFrom}) · Driver & GPS`) }}
                </th>
                <th
                  v-for="hr in AVAIL_HOURS"
                  :key="hr.hour"
                  class="min-w-[60px] !text-center"
                  :class="isHourInSelectedRange(hr.hour) ? '!bg-[#1D4ED8] !text-white' : ''"
                >
                  {{ hr.label }}{{ isHourInSelectedRange(hr.hour) ? ' ★' : '' }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="availTimeInvalid">
                <td colspan="25" class="text-center py-7 text-[#B91C1C] font-semibold">
                  ⚠️ {{ msgText('MSG-COM-E02', ['Khung giờ bắt đầu – kết thúc hợp lệ', '有効な開始・終了時刻', 'Valid Start / End Time']) }}
                </td>
              </tr>
              <tr v-else-if="!availVehMatrixRows.length">
                <td colspan="25" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
              </tr>
              <tr v-for="veh in availVehMatrixRows" :key="veh.id">
                <td class="sticky left-0 z-10 !bg-white">
                  <div class="flex items-center justify-between gap-1.5">
                    <div class="flex items-center gap-1 flex-wrap">
                      <b class="text-[13.5px] text-slate-900">🚘 {{ veh.plate_no }}</b>
                      <span class="badge text-[10px]">{{ veh.seats }} {{ bi('chỗ', '席', 'seats') }}</span>
                      <span class="badge info text-[10px]">≥{{ veh.min_license }}</span>
                      <span class="badge text-[10px]">{{ veh.branch }}</span>
                    </div>
                    <button
                      type="button"
                      class="btn btn-sm btn-primary !h-6 !px-2 !text-[10.5px] shrink-0"
                      @click="dispatchFromAvailAt(veh.vehicle_id, veh.paired_driver_id && !veh.drv_on_leave ? veh.paired_driver_id : '', availFrom, availStart, availEnd)"
                    >
                      ＋ {{ bi('Điều xe', '配車', 'Dispatch') }}
                    </button>
                  </div>
                  <div class="mt-0.5 flex items-center gap-1 flex-wrap text-[11px] text-slate-700">
                    <span class="font-semibold">{{ veh.model_name }}</span>
                    <span v-if="veh.has_mo_pool" class="badge teal text-[9.5px]">🏖️ Monthly Off</span>
                    <span v-else-if="!veh.paired_driver_id" class="badge info text-[9.5px]">{{ bi('Xe dự phòng', '予備車両', 'Spare') }}</span>
                    <span v-if="veh.inspection_status === 'DUE'" class="badge danger text-[9.5px]">🚨 {{ bi('Đến hạn ĐK', '車検期限', 'Insp Due') }}</span>
                    <span v-else-if="veh.inspection_status === 'EXPIRING_SOON'" class="badge warn text-[9.5px]">⚠️ {{ bi('Sắp ĐK', '車検近し', 'Insp Soon') }}</span>
                  </div>
                  <div class="mt-1 flex items-center gap-1 flex-wrap text-[11px]">
                    <template v-if="veh.paired_driver_name">
                      <span class="font-bold text-slate-800">👤 {{ veh.paired_driver_name }}</span>
                      <span v-if="veh.drv_on_leave" class="badge orange text-[9.5px]">🟠 {{ bi('Nghỉ phép', '休暇中', 'Leave') }}</span>
                      <span
                        v-else-if="veh.checked_in"
                        class="px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-900 border border-emerald-300 text-[9.5px] font-bold"
                      >
                        ✅ CI {{ (veh.checkin_time || '').slice(0, 5) }}
                      </span>
                      <span
                        v-else
                        class="px-1.5 py-0.2 rounded bg-rose-600 text-white text-[9.5px] font-extrabold"
                      >
                        🚨 {{ bi('Chưa CI', '未出勤', 'No CI') }}
                      </span>
                      <span v-for="lg in veh.paired_driver_langs" :key="lg" class="badge teal text-[9.5px]">{{ lg }}</span>
                    </template>
                    <span v-else class="muted">{{ bi('Chưa gắn TX cố định', '担当運転手未割当', 'No Fixed Driver') }}</span>
                  </div>
                  <div class="mt-0.5 text-[10.5px] text-slate-500 truncate" :title="veh.gps_address">
                    📍 {{ veh.gps_address }}
                  </div>
                </td>

                <td
                  v-for="hr in AVAIL_HOURS"
                  :key="hr.hour"
                  class="text-[10.5px] align-middle !p-1 text-center cursor-pointer transition-colors select-none"
                  :class="isCellInAvailRange('veh', 'day', veh.id, hr.hour)
                    ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300'
                    : availHourCellClass(evalVehicleHourSlot(veh, hr.hour), hr.hour)"
                  :data-testid="`cell_avail_veh_hr_${veh.id}_${hr.hour}`"
                  :title="availHourTooltip(veh.plate_no, hr.label, evalVehicleHourSlot(veh, hr.hour))"
                  @mousedown.prevent="onAvailVehCellMouseDown($event, veh, hr.hour)"
                  @mouseenter="onAvailVehCellMouseEnter(veh, hr.hour)"
                >
                  <template v-if="isCellInAvailRange('veh', 'day', veh.id, hr.hour)">
                    <div class="font-extrabold text-[10px] text-white leading-tight">
                      ✓ {{ hr.label }}
                    </div>
                  </template>
                  <template v-else-if="evalVehicleHourSlot(veh, hr.hour).status === 'MAINT'">
                    <div class="font-extrabold text-[9.5px] text-rose-800">🔴 {{ bi('Bảo dưỡng', '整備', 'Maint') }}</div>
                  </template>
                  <template v-else-if="evalVehicleHourSlot(veh, hr.hour).status === 'BUSY'">
                    <div class="font-extrabold text-[9.5px] text-amber-950 truncate max-w-[56px] mx-auto">
                      🔒 {{ evalVehicleHourSlot(veh, hr.hour).label }}
                    </div>
                    <div v-if="evalVehicleHourSlot(veh, hr.hour).sub" class="text-[9px] text-slate-600 truncate max-w-[56px] mx-auto">
                      {{ evalVehicleHourSlot(veh, hr.hour).sub }}
                    </div>
                  </template>
                  <template v-else-if="evalVehicleHourSlot(veh, hr.hour).status === 'MO_FREE'">
                    <div class="font-extrabold text-[10px] text-teal-900">🏖️ MO</div>
                  </template>
                  <template v-else>
                    <div class="font-extrabold text-[10.5px] text-emerald-800">
                      {{ isHourInSelectedRange(hr.hour) ? '🟢 ★' : '🟢' }}
                    </div>
                  </template>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <!-- MODE B: MONTH VIEW WITH 30-DAY VEHICLE AVAILABILITY MATRIX -->
        <div v-else class="table-wrap">
          <table class="tbl tbl-matrix" data-testid="tbl_avail_vehicles_30d">
            <thead>
              <tr>
                <th class="sticky left-0 z-10 min-w-[265px] sm:min-w-[295px] !bg-[#EFF6FF]">
                  {{ bi('🚘 Xe trống 30 ngày · TX, Check-in & GPS', '🚘 30日空き車両 · 担当・GPS', '🚘 30-Day Available Vehicle · Driver & GPS') }}
                </th>
                <th
                  v-for="day in availVehDays"
                  :key="day.iso"
                  class="min-w-[92px] !text-center"
                  :class="day.iso === availFrom ? '!bg-[#1D4ED8] !text-white' : ''"
                >
                  {{ day.label }}{{ day.iso === availFrom ? ' ★' : '' }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="availTimeInvalid">
                <td colspan="31" class="text-center py-7 text-[#B91C1C] font-semibold">
                  ⚠️ {{ msgText('MSG-COM-E02', ['Khung giờ bắt đầu – kết thúc hợp lệ', '有効な開始・終了時刻', 'Valid Start / End Time']) }}
                </td>
              </tr>
              <tr v-else-if="!availVehMatrixRows.length">
                <td colspan="31" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
              </tr>
              <tr v-for="veh in availVehMatrixRows" :key="veh.id">
                <td class="sticky left-0 z-10 !bg-white">
                  <div class="flex items-center justify-between gap-1.5">
                    <div class="flex items-center gap-1 flex-wrap">
                      <b class="text-[13.5px] text-slate-900">🚘 {{ veh.plate_no }}</b>
                      <span class="badge text-[10px]">{{ veh.seats }} {{ bi('chỗ', '席', 'seats') }}</span>
                      <span class="badge info text-[10px]">≥{{ veh.min_license }}</span>
                      <span class="badge text-[10px]">{{ veh.branch }}</span>
                    </div>
                    <span class="badge ok text-[10px]">
                      {{ veh.total_available_days }}d {{ bi('trống', '空', 'free') }}
                    </span>
                  </div>
                  <div class="mt-0.5 flex items-center gap-1 flex-wrap text-[11px] text-slate-700">
                    <span class="font-semibold">{{ veh.model_name }}</span>
                    <span v-if="veh.inspection_status === 'DUE'" class="badge danger text-[9.5px]">🚨 {{ bi('Đến hạn ĐK', '車検期限', 'Insp Due') }}</span>
                    <span v-else-if="veh.inspection_status === 'EXPIRING_SOON'" class="badge warn text-[9.5px]">⚠️ {{ bi('Sắp ĐK', '車検近し', 'Insp Soon') }}</span>
                  </div>
                  <div class="mt-1 flex items-center gap-1 flex-wrap text-[11px]">
                    <template v-if="veh.paired_driver_name">
                      <span class="font-bold text-slate-800">👤 {{ veh.paired_driver_name }}</span>
                      <span
                        v-if="veh.checked_in"
                        class="px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-900 border border-emerald-300 text-[9.5px] font-bold"
                      >
                        ✅ CI {{ (veh.checkin_time || '').slice(0, 5) }}
                      </span>
                      <span
                        v-else
                        class="px-1.5 py-0.2 rounded bg-rose-600 text-white text-[9.5px] font-extrabold"
                      >
                        🚨 {{ bi('Chưa CI', '未出勤', 'No CI') }}
                      </span>
                      <a
                        v-if="veh.paired_driver_phone && revealedVehiclePhones[veh.id]"
                        :href="`tel:${cleanTel(veh.paired_driver_phone)}`"
                        class="px-1.5 py-0.2 rounded bg-blue-600 text-white text-[10px] font-bold !no-underline"
                      >
                        📞 {{ veh.paired_driver_phone }}
                      </a>
                      <button
                        v-else-if="veh.paired_driver_phone"
                        type="button"
                        class="px-1.5 py-0.2 rounded bg-blue-50 text-blue-700 border border-blue-200 text-[10px] font-bold cursor-pointer"
                        @click="revealedVehiclePhones[veh.id] = true"
                      >
                        📞 {{ bi('SĐT', '電話', 'Phone') }}
                      </button>
                    </template>
                    <span v-else class="muted">{{ bi('Xe dự phòng (chưa gán TX)', '予備車両（運転手未割当）', 'Spare Pool (No Driver)') }}</span>
                  </div>
                  <div class="mt-0.5 text-[10.5px] text-slate-500 truncate" :title="veh.gps_address">
                    📍 {{ veh.gps_address }}
                  </div>
                </td>

                <td
                  v-for="(cell, dayIdx) in veh.cells"
                  :key="cell.date"
                  class="text-[11px] align-top !p-1.5 transition-colors select-none"
                  :class="[
                    isCellInAvailRange('veh', 'month', veh.id, dayIdx)
                      ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300 cursor-pointer'
                      : availVehicleCellClass(cell),
                    cell.is_free ? 'cursor-pointer hover:opacity-90' : ''
                  ]"
                  :data-testid="`cell_avail_veh_${veh.id}_${cell.date}`"
                  @mousedown.prevent="onAvailVehCellMouseDown($event, veh, dayIdx)"
                  @mouseenter="onAvailVehCellMouseEnter(veh, dayIdx)"
                >
                  <template v-if="isCellInAvailRange('veh', 'month', veh.id, dayIdx)">
                    <div class="font-extrabold text-[10.5px] text-white">
                      ✓ {{ shortDate(cell.date) }}
                    </div>
                    <div class="text-[9.5px] text-blue-100">
                      {{ bi('Đã chọn', '選択中', 'Selected') }}
                    </div>
                  </template>
                  <template v-else-if="cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE'">
                    <div class="font-extrabold text-[10.5px] text-emerald-900">
                      🟢 {{ cell.state === 'MONTHLY_OFF_FREE' ? bi('Trống (MO)', '運休空き', 'Free (MO)') : bi('Trống cả ngày', '終日空き', 'Free All Day') }}
                    </div>
                  </template>
                  <template v-else-if="cell.state === 'FREE_SLOT'">
                    <div class="font-extrabold text-[10.5px] text-teal-900">
                      ⏱️ {{ bi('Trống giờ chọn', '時間帯空き', 'Free Slot') }}
                    </div>
                    <div v-for="sl in cell.busy_slots.slice(0, 2)" :key="sl" class="text-[9.5px] text-slate-600">
                      {{ bi('Bận:', '既存:', 'Busy:') }} {{ sl }}
                    </div>
                  </template>
                  <template v-else-if="cell.state === 'MAINT'">
                    <div class="font-bold text-[10.5px] text-rose-900">
                      🔴 {{ bi('Bảo dưỡng / ĐK', '整備・車検', 'Maintenance') }}
                    </div>
                  </template>
                  <template v-else>
                    <div class="font-bold text-[10.5px] text-slate-600">
                      🔒 {{ bi('Đã kín lịch', '予定あり', 'Busy') }}
                    </div>
                    <div v-for="sl in cell.busy_slots.slice(0, 2)" :key="sl" class="text-[9.5px] text-slate-500">
                      {{ sl }}
                    </div>
                  </template>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <!-- VIEW 7: UNIFIED AVAILABLE (FREE) DRIVERS (2 MODES: DAY HOURLY 00h-23h vs MONTH 30-DAY GRID) -->
      <div v-else-if="curView === 'avail_drv'" data-testid="section_avail_drivers_30d">
        <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2.5 text-[12px]">
          <div class="flex flex-wrap items-center gap-2">
            <!-- Synchronized 2-Mode Segmented Toggle: Day (Hourly) vs Month (30-Day Grid) -->
            <div class="inline-flex items-center p-0.5 rounded-lg bg-slate-200/85 border border-slate-300" data-testid="seg_avail_drv_mode">
              <button
                type="button"
                data-testid="btn_avail_drv_scale_day"
                class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
                :class="availViewScale === 'day' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
                @click="setAvailViewScale('day')"
              >
                🕐 {{ bi('Xem theo Ngày (Khung giờ)', '日別表示（時間帯）', 'By Day (Hourly Slots)') }}
              </button>
              <button
                type="button"
                data-testid="btn_avail_drv_scale_month"
                class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
                :class="availViewScale === 'month' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
                @click="setAvailViewScale('month')"
              >
                📅 {{ bi('Xem theo Tháng (Lưới 30 ngày)', '月間表示（30日表）', 'By Month (30-Day Grid)') }}
              </button>
            </div>

            <span class="font-extrabold text-slate-800">
              🧑‍✈️ {{ bi(
                `Tìm thấy ${availDrvSummary.total_available_drivers} lái xe có lịch trống (${availDrvSummary.free_on_start_date_count} trống ngày ${availFrom})`,
                `空き予定のある運転手 ${availDrvSummary.total_available_drivers}名（${availFrom} 当日空き ${availDrvSummary.free_on_start_date_count}名）`,
                `Found ${availDrvSummary.total_available_drivers} driver(s) with availability (${availDrvSummary.free_on_start_date_count} free on ${availFrom})`
              ) }}
            </span>
            <span class="badge ok">✅ {{ bi('Đã Check-in:', '出勤済:', 'Checked In:') }} {{ availDrvSummary.checked_in_count }}</span>
            <span class="badge danger">🚨 {{ bi('Chưa Check-in:', '未出勤:', 'Not Checked In:') }} {{ availDrvSummary.not_checked_in_count }}</span>
          </div>
          <div class="text-[11.5px] font-bold text-blue-700">
            👆 {{ bi(
              'Click tên lái xe để xem SĐT/GPS · Kéo chuột qua dải ô giờ/ngày trống (hoặc click ô đầu → ô cuối) để điều xe theo dải',
              '運転手クリックで電話・GPS表示 · 空きセルをドラッグ（または開始→終了クリック）で範囲配車',
              'Click driver name for phone/GPS · Drag across free hour/day cells (or click start → end) to dispatch range'
            ) }}
          </div>
        </div>

        <!-- Live Range Selection Floating Action Strip (Drivers) -->
        <div
          v-if="availRangeSel.active && availRangeSel.kind === 'drv'"
          data-testid="bar_avail_drv_range_selection"
          class="px-4 py-2 bg-blue-600 text-white border-b border-blue-700 flex flex-wrap items-center justify-between gap-2 text-[12px]"
        >
          <div class="flex flex-wrap items-center gap-2">
            <span class="px-2 py-0.5 rounded bg-white/20 font-extrabold text-[11px]">
              {{ availRangeSummary.countLabel }}
            </span>
            <span class="font-extrabold">
              {{ availRangeSel.rowLabel }} · {{ availRangeSummary.windowLabel }}
            </span>
            <span v-if="availRangeSel.isPinned" class="text-blue-100 text-[11.5px]">
              ({{ bi('Di chuột & click ô kết thúc trên cùng hàng để chọn cả dải, hoặc mở form ngay', '同じ行の終了セルをクリックして範囲確定、または今すぐ配車フォームを開く', 'Move & click end cell on same row to complete range, or open form now') }})
            </span>
          </div>
          <div class="flex items-center gap-1.5">
            <button
              type="button"
              data-testid="btn_confirm_avail_drv_range"
              class="h-7 px-3 rounded-lg border-0 bg-white text-blue-700 hover:bg-blue-50 font-extrabold text-[11.5px] cursor-pointer transition-colors"
              @click="commitAvailRangeSelection"
            >
              ＋ {{ bi('Mở form điều xe dải này', 'この範囲で配車フォームを開く', 'Dispatch Selected Range') }}
            </button>
            <button
              type="button"
              data-testid="btn_cancel_avail_drv_range"
              class="h-7 px-2.5 rounded-lg border border-white/35 bg-blue-700/60 hover:bg-blue-800 text-white font-bold text-[11.5px] cursor-pointer transition-colors"
              @click="clearAvailRangeSelection"
            >
              ✕ {{ bi('Bỏ chọn', '解除', 'Cancel') }}
            </button>
          </div>
        </div>

        <!-- DRIVER MODE A: DAY VIEW WITH 24 HOURLY SLOTS (00h – 23h) -->
        <div v-if="availViewScale === 'day'" class="table-wrap">
          <table class="tbl tbl-matrix" data-testid="tbl_avail_drivers_day">
            <thead>
              <tr>
                <th class="sticky left-0 z-10 min-w-[255px] sm:min-w-[285px] !bg-[#EFF6FF]">
                  {{ bi(`🧑‍✈️ Lái xe trống ngày ${availFrom} · GPS & Check-in`, `🧑‍✈️ ${availFrom} 空き運転手・GPS・出勤`, `🧑‍✈️ Free Drivers (${availFrom}) · GPS & Check-In`) }}
                </th>
                <th
                  v-for="hr in AVAIL_HOURS"
                  :key="hr.hour"
                  class="min-w-[60px] !text-center"
                  :class="isHourInSelectedRange(hr.hour) ? '!bg-[#1D4ED8] !text-white' : ''"
                >
                  {{ hr.label }}{{ isHourInSelectedRange(hr.hour) ? ' ★' : '' }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="!availDrvRows.length">
                <td colspan="25" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
              </tr>
              <tr v-for="drv in availDrvRows" :key="drv.id">
                <td
                  class="sticky left-0 z-10 !bg-white cursor-pointer hover:!bg-blue-50/60 transition-colors"
                  @click="openAvailDriverInspect(drv, drv.cells[0] || null)"
                >
                  <div class="flex items-center justify-between gap-1.5">
                    <div class="flex items-center gap-1 flex-wrap">
                      <b class="text-[13.5px] text-slate-900">{{ drv.name }}</b>
                      <span class="badge info text-[10px]">{{ drv.license_class }}</span>
                      <span class="badge text-[10px]">{{ drv.branch }}</span>
                    </div>
                    <button
                      type="button"
                      class="btn btn-sm btn-primary !h-6 !px-2 !text-[10.5px] shrink-0"
                      @click.stop="dispatchFromAvailAt(drv.default_vehicle_id || '', drv.driver_id, availFrom, availStart, availEnd)"
                    >
                      ＋ {{ bi('Điều xe', '配車', 'Dispatch') }}
                    </button>
                  </div>
                  <div class="mt-1 flex items-center gap-1 flex-wrap">
                    <span
                      v-if="drv.checked_in"
                      class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded bg-emerald-100 text-emerald-900 border border-emerald-300 text-[10px] font-bold"
                    >
                      ✅ {{ bi(`Đã CI ${drv.checkin_time || ''}`, `出勤済 ${drv.checkin_time || ''}`, `CI ${drv.checkin_time || ''}`) }}
                    </span>
                    <span
                      v-else
                      class="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-rose-600 text-white text-[10px] font-extrabold"
                    >
                      🚨 {{ bi('CHƯA CHECK-IN', '未チェックイン', 'NOT CHECKED IN') }}
                    </span>
                    <span v-for="lg in drv.langs" :key="lg" class="badge teal text-[9.5px]">{{ lg }}</span>
                  </div>
                  <div class="mt-0.5 text-[10.5px] text-slate-600 truncate" :title="drv.gps_address">
                    📍 {{ drv.gps_address }}<template v-if="drv.default_plate"> · 🚘 {{ drv.default_plate }}</template>
                  </div>
                </td>

                <td
                  v-for="hr in AVAIL_HOURS"
                  :key="hr.hour"
                  class="text-[10.5px] align-middle !p-1 text-center cursor-pointer transition-colors select-none"
                  :class="isCellInAvailRange('drv', 'day', drv.id, hr.hour)
                    ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300'
                    : availHourCellClass(evalDriverHourSlot(drv, hr.hour), hr.hour)"
                  :data-testid="`cell_avail_drv_hr_${drv.id}_${hr.hour}`"
                  @mousedown.prevent="onAvailDrvCellMouseDown($event, drv, hr.hour)"
                  @mouseenter="onAvailDrvCellMouseEnter(drv, hr.hour)"
                >
                  <template v-if="isCellInAvailRange('drv', 'day', drv.id, hr.hour)">
                    <div class="font-extrabold text-[10px] text-white leading-tight">
                      ✓ {{ hr.label }}
                    </div>
                  </template>
                  <template v-else-if="evalDriverHourSlot(drv, hr.hour).status === 'LEAVE'">
                    <div class="font-extrabold text-[9.5px] text-orange-900">🟠 {{ bi('Nghỉ', '休暇', 'Leave') }}</div>
                  </template>
                  <template v-else-if="evalDriverHourSlot(drv, hr.hour).status === 'BUSY'">
                    <div class="font-extrabold text-[9.5px] text-amber-950 truncate max-w-[56px] mx-auto">
                      🔒 {{ evalDriverHourSlot(drv, hr.hour).label }}
                    </div>
                  </template>
                  <template v-else-if="evalDriverHourSlot(drv, hr.hour).status === 'MO_FREE'">
                    <div class="font-extrabold text-[10px] text-teal-900">🏖️ MO</div>
                  </template>
                  <template v-else>
                    <div class="font-extrabold text-[10.5px] text-emerald-800">
                      {{ isHourInSelectedRange(hr.hour) ? '🟢 ★' : '🟢' }}
                    </div>
                  </template>
                </td>
              </tr>
            </tbody>
          </table>
        </div>

        <!-- DRIVER MODE B: MONTH VIEW WITH 30-DAY DRIVER AVAILABILITY MATRIX -->
        <div v-else class="table-wrap">
          <table class="tbl tbl-matrix" data-testid="tbl_avail_drivers_30d">
            <thead>
              <tr>
                <th class="sticky left-0 z-10 min-w-[245px] sm:min-w-[280px] !bg-[#EFF6FF]">
                  {{ bi('🧑‍✈️ Lái xe trống · GPS & Check-in', '🧑‍✈️ 空き運転手 · GPS・出勤状況', '🧑‍✈️ Available Driver · GPS & Check-In') }}
                </th>
                <th
                  v-for="day in availDrvDays"
                  :key="day.iso"
                  class="min-w-[92px] !text-center"
                  :class="day.iso === availFrom ? '!bg-[#1D4ED8] !text-white' : ''"
                >
                  {{ day.label }}{{ day.iso === availFrom ? ' ★' : '' }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="!availDrvRows.length">
                <td colspan="31" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
              </tr>
              <tr v-for="drv in availDrvRows" :key="drv.id">
                <td
                  class="sticky left-0 z-10 !bg-white cursor-pointer hover:!bg-blue-50/60 transition-colors"
                  :data-testid="`cell_avail_drv_info_${drv.id}`"
                  @click="openAvailDriverInspect(drv, drv.cells[0] || null)"
                >
                  <div class="flex items-center justify-between gap-1.5">
                    <div class="flex items-center gap-1 flex-wrap">
                      <b class="text-[13.5px] text-slate-900">{{ drv.name }}</b>
                      <span class="badge info text-[10px]">{{ drv.license_class }}</span>
                      <span class="badge text-[10px]">{{ drv.branch }}</span>
                    </div>
                    <span class="badge ok text-[10px]">
                      {{ drv.total_available_days }}d {{ bi('trống', '空', 'free') }}
                    </span>
                  </div>

                  <!-- Check-in Status Highlight -->
                  <div class="mt-1 flex items-center gap-1 flex-wrap">
                    <span
                      v-if="drv.checked_in"
                      class="inline-flex items-center gap-1 px-1.5 py-0.5 rounded bg-emerald-100 text-emerald-900 border border-emerald-300 text-[10.5px] font-bold"
                    >
                      ✅ {{ bi(`Đã Check-in ${drv.checkin_time || ''}`, `出勤済 ${drv.checkin_time || ''}`, `Checked In ${drv.checkin_time || ''}`) }}
                    </span>
                    <span
                      v-else
                      class="inline-flex items-center gap-1 px-2 py-0.5 rounded bg-rose-600 text-white text-[10.5px] font-extrabold animate-pulse"
                    >
                      🚨 {{ bi('CHƯA CHECK-IN', '未チェックイン', 'NOT CHECKED IN') }}
                    </span>
                    <span v-for="lg in drv.langs" :key="lg" class="badge teal text-[9.5px]">{{ lg }}</span>
                  </div>

                  <!-- Live GPS Location -->
                  <div class="mt-1 text-[11px] text-slate-700 leading-snug">
                    <div class="truncate font-medium" :title="drv.gps_address">
                      📍 {{ drv.gps_address }}
                    </div>
                    <div class="text-[10px] text-slate-500">
                      GPS: {{ drv.gps_lat.toFixed(4) }}, {{ drv.gps_lng.toFixed(4) }}
                      <template v-if="drv.default_plate"> · 🚘 {{ drv.default_plate }}</template>
                    </div>
                  </div>

                  <!-- Click-to-reveal Phone badge -->
                  <div class="mt-1 flex items-center gap-1 flex-wrap">
                    <template v-if="revealedDriverPhones[drv.id]">
                      <a
                        :href="`tel:${cleanTel(drv.phone)}`"
                        class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-blue-600 text-white text-[11px] font-extrabold !no-underline hover:bg-blue-700"
                        @click.stop
                      >
                        📞 {{ drv.phone }}
                      </a>
                      <button
                        type="button"
                        class="px-1.5 py-0.5 rounded bg-slate-100 hover:bg-slate-200 text-slate-700 border border-slate-300 text-[10px] font-bold cursor-pointer"
                        :title="bi('Copy số điện thoại', '電話番号をコピー', 'Copy phone number')"
                        @click.stop="copyDriverPhone(drv.phone)"
                      >
                        📋
                      </button>
                    </template>
                    <button
                      v-else
                      type="button"
                      class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-blue-50 hover:bg-blue-100 text-blue-700 border border-blue-200 text-[10.5px] font-bold cursor-pointer"
                      @click.stop="revealedDriverPhones[drv.id] = true"
                    >
                      👆 {{ bi('Click xem SĐT nhân viên', 'クリックで電話番号表示', 'Click to view phone') }}
                    </button>
                  </div>
                </td>

                <td
                  v-for="(cell, dayIdx) in drv.cells"
                  :key="cell.date"
                  class="text-[11px] align-top !p-1.5 cursor-pointer transition-colors select-none"
                  :class="isCellInAvailRange('drv', 'month', drv.id, dayIdx)
                    ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300'
                    : availDriverCellClass(cell)"
                  :data-testid="`cell_avail_drv_${drv.id}_${cell.date}`"
                  @mousedown.prevent="onAvailDrvCellMouseDown($event, drv, dayIdx)"
                  @mouseenter="onAvailDrvCellMouseEnter(drv, dayIdx)"
                >
                  <template v-if="isCellInAvailRange('drv', 'month', drv.id, dayIdx)">
                    <div class="font-extrabold text-[10.5px] text-white">
                      ✓ {{ shortDate(cell.date) }}
                    </div>
                    <div class="text-[9.5px] text-blue-100">
                      {{ bi('Đã chọn', '選択中', 'Selected') }}
                    </div>
                  </template>
                  <template v-else-if="cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE'">
                    <div class="font-extrabold text-[10.5px] text-emerald-900">
                      🟢 {{ cell.state === 'MONTHLY_OFF_FREE' ? bi('Trống (MO)', '運休空き', 'Free (MO)') : bi('Trống cả ngày', '終日空き', 'Free All Day') }}
                    </div>
                  </template>
                  <template v-else-if="cell.state === 'FREE_SLOT'">
                    <div class="font-extrabold text-[10.5px] text-teal-900">
                      ⏱️ {{ bi('Trống giờ chọn', '時間帯空き', 'Free Slot') }}
                    </div>
                    <div v-for="sl in cell.busy_slots.slice(0, 2)" :key="sl" class="text-[9.5px] text-slate-600">
                      {{ bi('Bận:', '既存:', 'Busy:') }} {{ sl }}
                    </div>
                  </template>
                  <template v-else-if="cell.state === 'LEAVE'">
                    <div class="font-bold text-[10.5px] text-orange-900">
                      🟠 {{ bi('Nghỉ phép', '休暇中', 'On Leave') }}
                    </div>
                  </template>
                  <template v-else>
                    <div class="font-bold text-[10.5px] text-slate-600">
                      🔒 {{ bi('Đã kín lịch', '予定あり', 'Busy') }}
                    </div>
                    <div v-for="sl in cell.busy_slots.slice(0, 2)" :key="sl" class="text-[9.5px] text-slate-500">
                      {{ sl }}
                    </div>
                  </template>

                  <div
                    v-if="cell.checked_in && !isCellInAvailRange('drv', 'month', drv.id, dayIdx)"
                    class="mt-0.5 text-[9.5px] font-bold text-emerald-800"
                  >
                    ✅ CI {{ (cell.checkin_time || '').slice(0, 5) }}
                  </div>
                  <div v-else-if="cell.date === TODAY" class="mt-0.5 text-[9.5px] font-extrabold text-rose-700">
                    🚨 {{ bi('Chưa CI', '未出勤', 'No CI') }}
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <!-- VIEW 8: DEDICATED DRIVER CHECK-IN ROSTER & AUDIT HISTORY -->
      <div v-else-if="curView === 'checkins'" class="p-4 space-y-4" data-testid="section_driver_checkins">
        <!-- Summary Strip -->
        <div class="grid grid-cols-2 lg:grid-cols-4 gap-3">
          <div class="p-3 rounded-xl bg-rose-50 border border-rose-300">
            <div class="text-[11.5px] font-bold text-rose-800">
              🚨 {{ bi('Có chuyến ngày xem · CHƯA Check-in', '当日運行あり・未チェックイン', 'Scheduled · NOT Checked In') }}
            </div>
            <div class="text-[22px] font-extrabold text-rose-700 mt-0.5" data-testid="kpi_checkin_sched_missing">
              {{ checkinSummary.scheduled_not_checked_in_count }}
            </div>
          </div>
          <div class="p-3 rounded-xl bg-amber-50 border border-amber-300">
            <div class="text-[11.5px] font-bold text-amber-900">
              ⚠️ {{ bi('Tổng nhân viên CHƯA Check-in', '未チェックイン運転手合計', 'Total Not Checked In') }}
            </div>
            <div class="text-[22px] font-extrabold text-amber-800 mt-0.5">
              {{ checkinSummary.not_checked_in_count }} / {{ checkinSummary.total_drivers }}
            </div>
          </div>
          <div class="p-3 rounded-xl bg-emerald-50 border border-emerald-300">
            <div class="text-[11.5px] font-bold text-emerald-900">
              ✅ {{ bi('Nhân viên ĐÃ Check-in trong ngày', '当日チェックイン済み', 'Checked In Today') }}
            </div>
            <div class="text-[22px] font-extrabold text-emerald-700 mt-0.5" data-testid="kpi_checkin_done_count">
              {{ checkinSummary.checked_in_count }}
            </div>
          </div>
          <div class="p-3 rounded-xl bg-blue-50 border border-blue-200">
            <div class="text-[11.5px] font-bold text-blue-900">
              📜 {{ bi('Tổng bản ghi lịch sử Check-in', 'チェックイン履歴総件数', 'Total Check-In History Logs') }}
            </div>
            <div class="text-[22px] font-extrabold text-blue-800 mt-0.5">
              {{ totalCount }}
            </div>
          </div>
        </div>

        <!-- Section A: Daily Check-In Status Roster (Eye-catching Un-checked-in Drivers at Top) -->
        <div class="rounded-xl border border-slate-200 overflow-hidden">
          <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 font-extrabold text-[13.5px] text-slate-900 flex flex-wrap items-center justify-between gap-2">
            <span>
              📋 {{ bi(
                `Bảng Theo dõi Trạng thái Check-in Nhân viên Lái xe (${filterDate})`,
                `運転手チェックイン状況一覧 (${filterDate})`,
                `Driver Check-In Status Roster (${filterDate})`
              ) }}
            </span>
            <span class="text-[11.5px] font-semibold text-rose-700">
              {{ bi('Các tài xế chưa check-in được tô đỏ nổi bật lên đầu bảng để dễ kiểm soát', '未チェックインの運転手を赤色で最上部に強調表示しています', 'Un-checked-in drivers are highlighted in red at the top') }}
            </span>
          </div>
          <div class="table-wrap">
            <table class="tbl" data-testid="tbl_checkin_roster">
              <thead>
                <tr>
                  <th>{{ bi('Trạng thái Check-in', '出勤状態', 'Check-In Status') }}</th>
                  <th>{{ bi('Nhân viên Lái xe', '運転手名', 'Driver Staff') }}</th>
                  <th>{{ bi('Số điện thoại', '電話番号', 'Phone') }}</th>
                  <th>{{ bi('Lịch xe xếp trong ngày', '当日の配車予定', 'Scheduled Trips Today') }}</th>
                  <th>{{ bi('Ngày & Giờ Check-in', 'チェックイン日時', 'Date & Exact Time') }}</th>
                  <th>{{ bi('Vị trí App Check-in', 'アプリGPS位置', 'App Check-In Location') }}</th>
                  <th>{{ bi('Vị trí Xe khi Check-in', '車両GPS位置', 'Vehicle Location at Check-In') }}</th>
                </tr>
              </thead>
              <tbody>
                <tr v-if="!checkinRoster.length">
                  <td colspan="7" class="text-center py-6 muted">{{ msgText('MSG-COM-I01') }}</td>
                </tr>
                <tr
                  v-for="r in checkinRoster"
                  :key="r.driver_id"
                  :class="!r.checked_in && r.has_trip_today
                    ? 'row-danger'
                    : !r.checked_in
                      ? 'row-warn'
                      : ''"
                >
                  <td class="whitespace-nowrap">
                    <span
                      v-if="!r.checked_in && r.has_trip_today"
                      class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-rose-600 text-white text-[11.5px] font-extrabold shadow-xs animate-pulse"
                    >
                      🚨 {{ bi('CHƯA CHECK-IN (CÓ LỊCH)', '未チェックイン（運行有）', 'NOT CHECKED IN (HAS TRIP)') }}
                    </span>
                    <span
                      v-else-if="!r.checked_in && r.on_leave"
                      class="badge orange"
                    >
                      🟠 {{ bi('Đang nghỉ phép', '休暇中', 'On Leave') }}
                    </span>
                    <span
                      v-else-if="!r.checked_in"
                      class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-amber-500 text-white text-[11.5px] font-extrabold"
                    >
                      ⚠️ {{ bi('CHƯA CHECK-IN', '未チェックイン', 'NOT CHECKED IN') }}
                    </span>
                    <span
                      v-else
                      class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-emerald-100 text-emerald-900 border border-emerald-300 text-[11.5px] font-extrabold"
                    >
                      ✅ {{ bi('ĐÃ CHECK-IN', 'チェックイン済', 'CHECKED IN') }}
                    </span>
                  </td>
                  <td>
                    <div class="font-extrabold text-slate-900">{{ r.driver_name }}</div>
                    <div class="text-[11px] text-slate-500">{{ r.driver_id }} · {{ r.branch }} · {{ r.license_class }}</div>
                  </td>
                  <td class="whitespace-nowrap">
                    <a
                      :href="`tel:${cleanTel(r.driver_phone)}`"
                      class="inline-flex items-center gap-1 font-extrabold text-blue-700 hover:underline"
                    >
                      📞 {{ r.driver_phone }}
                    </a>
                  </td>
                  <td class="max-w-[230px]">
                    <template v-if="r.has_trip_today">
                      <div class="font-bold text-[12px] text-slate-900">
                        🕐 {{ r.first_trip_time }} · <span class="badge info">#{{ r.first_booking_no }}</span>
                        <span v-if="r.trip_count_today > 1" class="badge teal ml-1">+{{ r.trip_count_today - 1 }}</span>
                      </div>
                      <div class="text-[11px] text-slate-600 truncate">{{ r.first_route }}</div>
                    </template>
                    <span v-else class="badge ok">🟢 {{ bi('Đang trống lịch', '本日予定なし（空き）', 'Free Today') }}</span>
                  </td>
                  <td class="whitespace-nowrap">
                    <template v-if="r.checkin">
                      <div class="font-extrabold text-emerald-800">{{ r.checkin.checkin_date }}</div>
                      <div class="text-[12px] font-bold text-slate-800">⏰ {{ r.checkin.checkin_time }}</div>
                    </template>
                    <span v-else class="text-rose-600 font-bold text-[12px]">— {{ bi('Chưa ghi nhận', '未記録', 'None') }}</span>
                  </td>
                  <td class="max-w-[220px] text-[12px]">
                    <template v-if="r.checkin">
                      <div class="font-medium text-slate-800">{{ r.checkin.app_address }}</div>
                      <a
                        :href="`https://www.google.com/maps?q=${r.checkin.app_lat},${r.checkin.app_lng}`"
                        target="_blank"
                        rel="noopener noreferrer"
                        class="text-[11px] font-bold text-blue-700 hover:underline"
                      >
                        📍 {{ r.checkin.app_lat.toFixed(5) }}, {{ r.checkin.app_lng.toFixed(5) }} ↗
                      </a>
                    </template>
                    <span v-else class="muted">—</span>
                  </td>
                  <td class="max-w-[230px] text-[12px]">
                    <template v-if="r.checkin">
                      <div class="flex items-center gap-1.5 flex-wrap">
                        <span class="font-bold text-slate-900">🚘 {{ r.checkin.plate_no }}</span>
                        <span
                          class="px-1.5 py-0.2 rounded text-[10.5px] font-extrabold border"
                          :class="checkinDistanceBadgeClass(r.checkin.distance_app_to_vehicle_m)"
                        >
                          {{ formatCheckinDistanceBadge(r.checkin.distance_app_to_vehicle_m) }}
                        </span>
                      </div>
                      <div class="text-slate-700 truncate" :title="r.checkin.vehicle_address">{{ r.checkin.vehicle_address }}</div>
                      <a
                        :href="`https://www.google.com/maps?q=${r.checkin.vehicle_lat},${r.checkin.vehicle_lng}`"
                        target="_blank"
                        rel="noopener noreferrer"
                        class="text-[11px] font-bold text-blue-700 hover:underline"
                      >
                        📍 {{ r.checkin.vehicle_lat.toFixed(5) }}, {{ r.checkin.vehicle_lng.toFixed(5) }} ↗
                      </a>
                    </template>
                    <template v-else>
                      <div class="text-[11.5px] text-slate-600">🚘 {{ r.default_plate || '—' }}</div>
                    </template>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>

        <!-- Section B: Persisted Full Check-In History Log -->
        <div class="rounded-xl border border-slate-200 overflow-hidden">
          <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 font-extrabold text-[13.5px] text-slate-900">
            📜 {{ bi(
              'Lịch sử Check-in Đã lưu (Nhân viên · Ngày tháng năm · Giờ phút giây · Vị trí App · Vị trí Xe)',
              '保存済みチェックイン履歴（社員・年月日・時分秒・アプリ位置・車両位置）',
              'Saved Check-In Audit History (Staff · YYYY-MM-DD · HH:MM:SS · App GPS · Vehicle GPS)'
            ) }}
          </div>
          <div class="table-wrap">
            <table class="tbl" data-testid="tbl_checkin_history">
              <thead>
                <tr>
                  <th>{{ bi('Mã Check-in', '記録ID', 'Check-In ID') }}</th>
                  <th>{{ bi('Nhân viên đã Check-in', 'チェックイン社員', 'Checked-In Employee') }}</th>
                  <th>{{ bi('Ngày tháng năm', '年月日', 'Date (YYYY-MM-DD)') }}</th>
                  <th>{{ bi('Giờ phút giây', '時・分・秒', 'Time (HH:MM:SS)') }}</th>
                  <th>{{ bi('Vị trí của App đã Check-in', 'チェックイン時のアプリ位置', 'App Location at Check-In') }}</th>
                  <th>{{ bi('Vị trí của Xe khi Check-in', 'チェックイン時の車両位置', 'Vehicle Location at Check-In') }}</th>
                </tr>
              </thead>
              <tbody>
                <tr v-if="!checkinHistoryRows.length">
                  <td colspan="6" class="text-center py-6 muted">{{ msgText('MSG-COM-I01') }}</td>
                </tr>
                <tr v-for="ci in checkinHistoryRows" :key="ci.id">
                  <td class="whitespace-nowrap"><span class="badge info">{{ ci.id }}</span></td>
                  <td>
                    <div class="font-extrabold text-slate-900">👤 {{ ci.driver_name }}</div>
                    <div class="text-[11px] text-slate-600">{{ ci.driver_id }} · 📞 {{ ci.driver_phone }} · {{ ci.branch }}</div>
                  </td>
                  <td class="whitespace-nowrap font-bold text-slate-900">📅 {{ ci.checkin_date }}</td>
                  <td class="whitespace-nowrap">
                    <span class="badge ok !text-[12px]">⏰ {{ ci.checkin_time }}</span>
                  </td>
                  <td class="max-w-[250px] text-[12px]">
                    <div class="font-semibold text-slate-800">{{ ci.app_address }}</div>
                    <a
                      :href="`https://www.google.com/maps?q=${ci.app_lat},${ci.app_lng}`"
                      target="_blank"
                      rel="noopener noreferrer"
                      class="text-[11px] font-bold text-blue-700 hover:underline"
                    >
                      📍 App GPS: {{ ci.app_lat.toFixed(5) }}, {{ ci.app_lng.toFixed(5) }} ↗
                    </a>
                  </td>
                  <td class="max-w-[260px] text-[12px]">
                    <div class="flex items-center gap-1.5 flex-wrap">
                      <span class="font-bold text-slate-900">🚘 {{ ci.plate_no }}</span>
                      <span
                        class="px-1.5 py-0.2 rounded text-[10.5px] font-extrabold border"
                        :class="checkinDistanceBadgeClass(ci.distance_app_to_vehicle_m)"
                      >
                        {{ formatCheckinDistanceBadge(ci.distance_app_to_vehicle_m) }}
                      </span>
                    </div>
                    <div class="text-slate-700">{{ ci.vehicle_address }}</div>
                    <a
                      :href="`https://www.google.com/maps?q=${ci.vehicle_lat},${ci.vehicle_lng}`"
                      target="_blank"
                      rel="noopener noreferrer"
                      class="text-[11px] font-bold text-blue-700 hover:underline"
                    >
                      📍 Xe GPS: {{ ci.vehicle_lat.toFixed(5) }}, {{ ci.vehicle_lng.toFixed(5) }} ↗
                    </a>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </div>

      <!-- VIEW 9: CUSTOMER PRE-PLANNED GOOGLE CALENDAR SCHEDULES (WITH 1-CLICK DISPATCH CONVERSION) -->
      <div v-else-if="curView === 'cus_calendar'" class="p-4 space-y-3.5" data-testid="section_customer_calendars">
        <div class="p-3.5 rounded-xl bg-blue-50/80 border border-blue-200 flex flex-wrap items-center justify-between gap-2.5 text-[12.5px]">
          <div class="space-y-0.5">
            <div class="font-extrabold text-blue-950">
              📅 {{ bi(
                'Lịch di chuyển khách hàng đã lên trước trên App (Google Calendar · 14 ngày từ ngày xem)',
                '顧客アプリで事前登録された移動予定カレンダー（対象日から14日間）',
                'Customer Pre-Planned Trip Calendar Schedules (14 days from view date)'
              ) }}
            </div>
            <div class="text-[11.5px] text-blue-800">
              {{ bi(
                'Quyền riêng tư được bảo vệ nghiêm ngặt: người dùng cùng công ty chỉ nhìn thấy lịch cá nhân của chính họ, còn Tài xế đảm nhận & Điều phối viên nhìn thấy để chuẩn bị xe.',
                '同一企業内でも他社員の予定は非公開です。担当運転手と配車オペレーターのみ確認・配車変換が可能です。',
                'Strict per-user privacy: same-company colleagues only see their own plans; assigned drivers and dispatchers view & convert plans here.'
              ) }}
            </div>
          </div>
          <span class="badge info !text-[12px]">
            {{ customerCalendarRows.length }} {{ bi('lịch dự kiến', '件の予定', 'planned items') }}
          </span>
        </div>

        <div class="table-wrap">
          <table class="tbl tbl-sticky-action" data-testid="tbl_customer_calendars">
            <thead>
              <tr>
                <th>{{ bi('Ngày & Giờ đi', '日付・時間帯', 'Date & Time') }}</th>
                <th>{{ bi('Tiêu đề lịch (Google Calendar)', '予定タイトル', 'Schedule Title') }}</th>
                <th>{{ bi('Khách hàng / Công ty', '顧客・企業', 'Customer / Company') }}</th>
                <th>{{ bi('Lộ trình đi những đâu', '移動ルート', 'Planned Route') }}</th>
                <th>{{ bi('Tài xế & Xe đảm nhận', '担当運転手・車両', 'Assigned Driver & Vehicle') }}</th>
                <th>{{ bi('Thao tác Điều phối', '配車操作', 'Dispatch Action') }}</th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="!customerCalendarRows.length">
                <td colspan="6" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
              </tr>
              <tr v-for="cal in customerCalendarRows" :key="cal.id">
                <td class="whitespace-nowrap">
                  <div class="font-extrabold text-slate-900">📅 {{ cal.schedule_date }}</div>
                  <div class="text-[12px] font-bold text-blue-700">🕐 {{ cal.start_time }} – {{ cal.end_time }}</div>
                </td>
                <td class="max-w-[230px]">
                  <div class="flex items-center gap-1.5">
                    <span class="w-2.5 h-2.5 rounded-full shrink-0" :class="calendarColorDotClass(cal.color_tag)" />
                    <b class="text-slate-900">{{ cal.title }}</b>
                  </div>
                  <div v-if="cal.note" class="text-[11.5px] text-slate-600 mt-0.5">{{ cal.note }}</div>
                </td>
                <td>
                  <div class="font-extrabold text-slate-900">👤 {{ cal.passenger_name }}</div>
                  <div class="text-[11.5px] text-slate-600">
                    <template v-if="cal.company_name">🏢 {{ cal.company_name }} · </template>
                    <template v-if="cal.dept_name">{{ cal.dept_name }} · </template>
                    <a v-if="cal.passenger_phone" :href="`tel:${cleanTel(cal.passenger_phone)}`" class="font-bold text-blue-700 hover:underline">
                      📞 {{ cal.passenger_phone }}
                    </a>
                  </div>
                </td>
                <td class="max-w-[280px] text-[12px]">
                  <div class="font-semibold text-slate-800">📍 {{ cal.route_text }}</div>
                  <a
                    v-if="cal.maps_url"
                    :href="cal.maps_url"
                    target="_blank"
                    rel="noopener noreferrer"
                    class="text-[11px] font-bold text-blue-700 hover:underline"
                  >
                    🗺️ {{ bi('Mở lộ trình Google Maps ↗', 'Googleマップで開く ↗', 'Open in Google Maps ↗') }}
                  </a>
                </td>
                <td class="whitespace-nowrap text-[12px]">
                  <template v-if="cal.assigned_driver_name">
                    <div class="font-bold text-slate-900">🧑‍✈️ {{ cal.assigned_driver_name }}</div>
                    <div class="text-[11px] text-slate-600">
                      🚘 {{ cal.plate_no || '—' }}
                      <template v-if="cal.assigned_driver_phone"> · 📞 {{ cal.assigned_driver_phone }}</template>
                    </div>
                  </template>
                  <span v-else class="badge warn">{{ bi('Chưa gán TX cố định', '担当未定', 'Unassigned') }}</span>
                </td>
                <td class="whitespace-nowrap">
                  <button
                    type="button"
                    class="btn btn-sm btn-primary"
                    :data-testid="`btn_convert_cal_${cal.id}`"
                    @click="dispatchFromCustomerCalendar(cal)"
                  >
                    <CalendarPlus class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi('＋ Tạo lệnh điều phối', '＋ 配車登録へ反映', '＋ Convert to Dispatch') }}</span>
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <NoriPagination
        v-model:page="page"
        v-model:page-size="pageSize"
        :total="totalCount"
      />
    </div>

    <!-- Modal End-of-Day Overdue Unfinished Trip Reconciliation -->
    <div
      v-if="overdueModalOpen"
      class="nr-modal-backdrop"
      data-testid="dlg_overdue_reconcile"
      @click.self="!reconcilingOverdue && (overdueModalOpen = false)"
    >
      <div class="nr-modal nr-modal-xl">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon !bg-amber-100 !text-amber-700">
              <ClockAlert class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ bi('Xử lý Trạng thái Ca chạy Quá hạn Cuối ngày', '終了日超過・未完了運行便のステータス精算', 'End-of-Day Overdue & Unpicked Trip Reconciliation') }}</div>
              <div class="nr-modal-sub">
                {{ bi(
                  'Quy chuẩn xử lý các xe hết ngày nhưng chưa bấm Hoàn thành hoặc chưa đón khách để đóng ca và quyết toán Km chính xác',
                  '未完了便の完了確定（距離精算）・未乗車便のNo-Show取消・翌日への延長を処理します',
                  'Close uncompleted onboard trips (with Km settlement), cancel unpicked No-Show bookings, or extend overnight trips'
                ) }}
              </div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="reconcilingOverdue" @click="overdueModalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>

        <div class="nr-modal-body space-y-3.5">
          <!-- Policy Explanation Grid -->
          <div class="grid grid-cols-1 md:grid-cols-2 gap-3 text-[12px]">
            <div class="p-3 rounded-xl bg-blue-50/80 border border-blue-200 text-slate-800">
              <div class="font-extrabold text-blue-900 mb-1">
                🔵 {{ bi('Trường hợp 1: Đã đón khách / Đang chạy nhưng hết ngày chưa bấm Hoàn thành', 'ケース1：乗車中・迎車中のまま日次未完了', 'Case 1: Boarded / In-Progress but Unclosed at EOD') }}
              </div>
              <div class="text-slate-600 leading-relaxed">
                {{ bi(
                  '• Bấm «Chốt hoàn thành & Quyết toán Km» nếu tài xế đã trả khách nhưng quên thao tác trên App (hệ thống tự cộng Km vào Đối soát Km).\n• Bấm «Gia hạn sang ngày xem» nếu đoàn đi công tác kéo dài qua đêm.',
                  '・運転手がアプリ完了押し忘れの場合は「完了確定・距離精算」を実行（走行距離精算へ自動反映）。\n・宿泊出張等で翌日継続の場合は「日付延長」を選択。',
                  '• Choose "Force Complete & Settle Km" if driver finished but forgot to close in app.\n• Choose "Extend Date" if an overnight business trip continues today.'
                ) }}
              </div>
            </div>
            <div class="p-3 rounded-xl bg-amber-50/80 border border-amber-200 text-slate-800">
              <div class="font-extrabold text-amber-900 mb-1">
                ⚠️ {{ bi('Trường hợp 2: Hết ngày nhưng xe CHƯA đón khách (Trạng thái Chờ đón)', 'ケース2：未乗車（待機中）のまま終了日超過', 'Case 2: Day Ended Without Passenger Pickup (Waiting)') }}
              </div>
              <div class="text-slate-600 leading-relaxed">
                {{ bi(
                  '• Bấm «Hủy (Chưa đón / No-Show)» nếu khách báo hủy phút chót hoặc không xuất hiện (giải phóng xe, không ghi Km ảo).\n• Hoặc nhập số Km thực tế và bấm «Chốt hoàn thành» nếu xe có chạy nhưng tài xế quên bấm cả 3 bước.',
                  '・直前キャンセルや不現（No-Show）の場合は「未乗車取消」でクローズ（架空距離を防止）。\n・実運行済で全ステップ押し忘れの場合は実距離を入力して「完了確定」。',
                  '• Choose "Cancel (No-Show)" if passenger never boarded (prevents phantom Km).\n• Or enter actual Km and "Force Complete" if trip ran offline.'
                ) }}
              </div>
            </div>
          </div>

          <NoriFormLoading :loading="overdueLoading" :submitting="reconcilingOverdue" :rows="4">
            <div v-if="!overdueModalRows.length" class="p-8 text-center rounded-xl bg-emerald-50 border border-emerald-200 text-emerald-800 font-bold">
              ✅ {{ bi('Tất cả các chuyến xe từ ngày trước đã được đóng ca và đối soát đầy đủ!', '前日までの全運行便が完了・精算済みです！', 'All past-day trips have been cleanly closed and reconciled!') }}
            </div>

            <div v-else class="space-y-2.5">
              <div
                v-for="item in overdueModalRows"
                :key="item.id"
                class="p-3.5 rounded-xl border flex flex-col lg:flex-row lg:items-center justify-between gap-3"
                :class="item.overdue_kind === 'UNFINISHED_ONBOARD' || item.overdue_kind === 'UNFINISHED_PICKUP' ? 'bg-blue-50/40 border-blue-200' : 'bg-amber-50/40 border-amber-200'"
              >
                <div class="min-w-0 space-y-1">
                  <div class="flex flex-wrap items-center gap-1.5">
                    <span class="badge info">{{ item.bookingNo }}</span>
                    <span class="font-extrabold text-[13.5px] text-slate-900">{{ item.passenger }}</span>
                    <span class="badge" :class="item.overdue_kind === 'UNFINISHED_ONBOARD' || item.overdue_kind === 'UNFINISHED_PICKUP' ? 'warn' : 'danger'">
                      {{ item.overdue_kind === 'UNFINISHED_ONBOARD' ? bi('🔵 Đang chở khách chưa chốt', '🔵 乗車中・未完了', '🔵 Onboard Unclosed')
                        : item.overdue_kind === 'UNFINISHED_PICKUP' ? bi('🟣 Đang đón chưa chốt', '🟣 迎車中・未完了', '🟣 Pickup Unclosed')
                          : bi('⚠️ Hết ngày chưa đón khách', '⚠️ 未乗車のまま終了', '⚠️ Unpicked at EOD') }}
                    </span>
                  </div>
                  <div class="text-[12px] text-slate-700 font-medium">
                    📅 <b>{{ item.date }}</b> ({{ item.start }}–{{ item.end }}) · 🚘 <b>{{ item.plate_no || '—' }}</b> · 👤 {{ item.driver_name || '—' }}
                  </div>
                  <div class="text-[12px] text-slate-600">
                    📍 {{ tri(item, 'route') }}
                  </div>
                </div>

                <div class="flex flex-wrap items-center gap-2 shrink-0">
                  <div class="flex items-center gap-1 bg-white px-2 py-1 rounded-lg border border-slate-200">
                    <span class="text-[11px] font-bold text-slate-500">Km:</span>
                    <input
                      v-model.number="overdueKmInputs[item.id]"
                      type="number"
                      min="0"
                      step="0.5"
                      class="w-[68px] text-[12px] font-bold text-slate-900 focus:outline-none"
                    >
                  </div>
                  <button
                    type="button"
                    class="btn btn-sm btn-primary !min-w-[138px]"
                    :disabled="reconcilingOverdue"
                    @click="quickResolveBooking({ id: item.id, action: 'COMPLETE', km: overdueKmInputs[item.id] ?? item.gps_service_km })"
                  >
                    <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi('Chốt hoàn thành', '完了確定', 'Complete') }}</span>
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm btn-danger !min-w-[132px]"
                    :disabled="reconcilingOverdue"
                    @click="quickResolveBooking({ id: item.id, action: 'NO_SHOW_CANCEL' })"
                  >
                    <XCircle class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi('Hủy (Chưa đón)', '未乗車取消', 'No-Show Cancel') }}</span>
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm !min-w-[125px]"
                    :disabled="reconcilingOverdue"
                    @click="quickResolveBooking({ id: item.id, action: 'EXTEND_DATE' })"
                  >
                    <CalendarClock class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi(`Gia hạn → ${filterDate || TODAY}`, `${filterDate || TODAY}へ延長`, `Extend → ${filterDate || TODAY}`) }}</span>
                  </button>
                </div>
              </div>
            </div>
          </NoriFormLoading>
        </div>

        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" :disabled="reconcilingOverdue" @click="overdueModalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
          </button>
          <button
            v-if="overdueModalRows.length > 0"
            type="button"
            class="btn btn-primary nr-btn-submit"
            data-testid="btn_batch_reconcile_eod"
            :disabled="reconcilingOverdue"
            @click="runBatchSmartReconcile"
          >
            <Loader2 v-if="reconcilingOverdue" class="w-4 h-4 animate-spin shrink-0" />
            <CheckCheck v-else class="w-4 h-4 shrink-0" />
            <span>{{ bi('⚡ Chốt ca cuối ngày thông minh tất cả', '⚡ 未完了便をスマート一括精算', '⚡ Smart Batch Reconcile All') }}</span>
          </button>
        </div>
      </div>
    </div>

    <!-- Modal Create / Edit Dispatch -->
    <div v-if="modalOpen" class="nr-modal-backdrop" data-testid="dlg_dispatch_form" @click.self="!savingDispatch && (modalOpen = false)">
      <div class="nr-modal nr-modal-xl">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <CalendarPlus class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ editId ? bi('Cập nhật Lịch Điều phối Chuyến xe', '配車スケジュールの編集', 'Edit Dispatch Schedule') : bi('Tạo Lịch Điều phối Xe mới', '新規配車スケジュールの登録', 'Create New Dispatch Schedule') }}</div>
              <div class="nr-modal-sub">{{ bi('Hệ thống tự động kiểm tra xung đột giờ chạy, hạng bằng lái và lịch nghỉ/bảo dưỡng', '運行時間・免許区分・休暇・整備の重複を自動検証', 'Auto-validates schedule overlaps, license class, leave, and maintenance') }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingDispatch" @click="modalOpen = false">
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
              <label class="req">{{ bi('Ngày bắt đầu', '開始日', 'Start Date') }}</label>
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
              <label class="req">{{ bi('Ngày kết thúc', '終了日', 'End Date') }}</label>
              <NoriDatePicker
                v-model="form.endDate"
                :invalid="Boolean(err('endDate'))"
                test-id="inp_disp_end_date"
                @input="onModalWindowChange('endDate')"
                @blur="touch('endDate')"
              />
              <div v-if="err('endDate')" class="field-error">{{ err('endDate') }}</div>
            </div>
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
              <input
                v-model="form.cashAmount"
                type="number"
                class="input"
                :class="{ invalid: Boolean(err('cashAmount')) }"
                data-testid="inp_disp_cash_amount"
                min="1000"
                step="1000"
                placeholder="VD: 2500000"
                @input="touch('cashAmount')"
                @blur="touch('cashAmount')"
              >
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
          <button type="button" class="btn nr-btn-cancel" data-testid="btn_disp_cancel" :disabled="savingDispatch" @click="modalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
          </button>
          <button
            v-if="form.canSaveDraft"
            type="button"
            class="btn btn-warn nr-btn-secondary"
            data-testid="btn_disp_save_draft"
            :disabled="modalLoading || savingDispatch"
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
            :disabled="modalLoading || savingDispatch"
            @click="saveDispatch(false)"
          >
            <Loader2 v-if="savingDispatch && !draftSaveMode" class="w-4 h-4 animate-spin shrink-0" />
            <Save v-else class="w-4 h-4 shrink-0" />
            <span>{{ savingDispatch && !draftSaveMode ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu lịch điều phối', '配車を保存', 'Save Dispatch') }}</span>
          </button>
        </div>
      </div>
    </div>

    <!-- Modal: Available Driver 30-Day Cell Inspect (Employee Phone, Live GPS, Check-In & Instant Dispatch) -->
    <div
      v-if="inspectedAvailDrv"
      class="nr-modal-backdrop"
      data-testid="dlg_avail_driver_phone"
      @click.self="inspectedAvailDrv = null"
    >
      <div class="nr-modal max-w-[540px]">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon !bg-blue-100 !text-blue-700">
              <CarFront class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ bi('Thông tin Liên hệ & Vị trí GPS Lái xe trống', '空き運転手の連絡先・GPS位置・出勤状況', 'Available Driver Phone, GPS & Check-In') }}</div>
              <div class="nr-modal-sub">
                {{ inspectedAvailDrv.driver.name }} · {{ inspectedAvailDrv.driver.driver_id }} ({{ inspectedAvailDrv.driver.branch }})
              </div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" @click="inspectedAvailDrv = null">
            <X class="w-4 h-4" />
          </button>
        </div>

        <div class="nr-modal-body space-y-3">
          <!-- Prominent Employee Phone Box -->
          <div class="p-3.5 rounded-xl bg-blue-50 border border-blue-300 flex flex-wrap items-center justify-between gap-2.5">
            <div>
              <div class="text-[11px] font-extrabold uppercase tracking-wide text-blue-700">
                {{ bi('Số điện thoại nhân viên lái xe', '運転手社員の電話番号', 'Employee Phone Number') }}
              </div>
              <div class="text-[20px] font-extrabold text-blue-950 tracking-tight" data-testid="lbl_inspected_driver_phone">
                📞 {{ inspectedAvailDrv.driver.phone || '—' }}
              </div>
            </div>
            <div class="flex items-center gap-2">
              <a
                v-if="inspectedAvailDrv.driver.phone"
                :href="`tel:${cleanTel(inspectedAvailDrv.driver.phone)}`"
                class="btn btn-sm btn-primary !h-9 !px-3.5"
                data-testid="btn_call_inspected_driver"
              >
                📞 {{ bi('Gọi ngay', '電話する', 'Call Now') }}
              </a>
              <button
                v-if="inspectedAvailDrv.driver.phone"
                type="button"
                class="btn btn-sm !h-9 !px-3 !bg-white"
                @click="copyDriverPhone(inspectedAvailDrv.driver.phone)"
              >
                📋 {{ bi('Copy SĐT', 'コピー', 'Copy') }}
              </button>
            </div>
          </div>

          <!-- Check-in & Vehicle Info -->
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-[12.5px]">
            <div class="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
              <div class="text-[11px] font-bold text-slate-500">{{ bi('Trạng thái Check-in App', 'アプリ出勤状況', 'App Check-In Status') }}</div>
              <div v-if="inspectedAvailDrv.driver.checked_in" class="font-extrabold text-emerald-700">
                ✅ {{ bi(`Đã Check-in lúc ${inspectedAvailDrv.driver.checkin_time}`, `${inspectedAvailDrv.driver.checkin_time} チェックイン済`, `Checked in at ${inspectedAvailDrv.driver.checkin_time}`) }}
              </div>
              <div v-else class="font-extrabold text-rose-600">
                🚨 {{ bi('Chưa Check-in hôm nay', '本日未チェックイン', 'Not Checked In Today') }}
              </div>
              <div class="text-[11.5px] text-slate-600">
                {{ bi('Bằng lái:', '免許:', 'License:') }} <b>{{ inspectedAvailDrv.driver.license_class }}</b>
                · {{ (inspectedAvailDrv.driver.langs || []).join(', ') }}
              </div>
            </div>

            <div class="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
              <div class="text-[11px] font-bold text-slate-500">{{ bi('Xe gắn kèm & Ngày chọn', '担当車両・選択日', 'Paired Vehicle & Selected Date') }}</div>
              <div class="font-extrabold text-slate-900">
                🚘 {{ inspectedAvailDrv.driver.default_plate || bi('Chưa gán xe', '車両未割当', 'Unassigned') }}
              </div>
              <div class="text-[11.5px] text-slate-600">
                📅 {{ inspectedAvailDrv.selectedDate }} ·
                <b :class="inspectedAvailDrv.cell?.is_free !== false ? 'text-emerald-700' : 'text-amber-700'">
                  {{ inspectedAvailDrv.cell?.is_free !== false ? bi('Đang trống lịch', '空き可能', 'Available') : bi('Đã có lịch chạy', '予定あり', 'Has Schedule') }}
                </b>
              </div>
              <div
                v-if="inspectedAvailDrv.cell?.busy_slots && inspectedAvailDrv.cell.busy_slots.length"
                class="text-[11px] text-slate-600 pt-0.5"
              >
                {{ bi('Khung bận:', '既存予定:', 'Busy slots:') }} {{ inspectedAvailDrv.cell.busy_slots.join(', ') }}
              </div>
            </div>
          </div>

          <!-- GPS Location Box -->
          <div class="p-3 rounded-xl bg-white border border-slate-200 space-y-1 text-[12.5px]">
            <div class="text-[11px] font-bold text-slate-500">{{ bi('Vị trí GPS hiện tại của Lái xe / Xe', '現在のGPS位置情報', 'Live GPS Location') }}</div>
            <div class="font-semibold text-slate-900">📍 {{ inspectedAvailDrv.driver.gps_address }}</div>
            <div class="flex flex-wrap items-center justify-between gap-2 text-[11.5px] text-slate-500">
              <span>GPS: {{ inspectedAvailDrv.driver.gps_lat.toFixed(5) }}, {{ inspectedAvailDrv.driver.gps_lng.toFixed(5) }}</span>
              <a
                :href="`https://www.google.com/maps?q=${inspectedAvailDrv.driver.gps_lat},${inspectedAvailDrv.driver.gps_lng}`"
                target="_blank"
                rel="noopener noreferrer"
                class="font-bold text-blue-700 hover:underline"
              >
                🗺️ {{ bi('Xem trên Google Maps ↗', 'Googleマップで見る ↗', 'Open in Google Maps ↗') }}
              </a>
            </div>
          </div>
        </div>

        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" @click="inspectedAvailDrv = null">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
          </button>
          <button
            v-if="inspectedAvailDrv.cell?.is_free !== false"
            type="button"
            class="btn btn-primary nr-btn-submit"
            data-testid="btn_dispatch_inspected_driver"
            @click="dispatchFromAvailDriverModal"
          >
            <CalendarPlus class="w-4 h-4 shrink-0" />
            <span>{{ bi(`＋ Điều phối lái xe ngày ${inspectedAvailDrv.selectedDate}`, `＋ ${inspectedAvailDrv.selectedDate} にこの運転手で配車`, `＋ Dispatch on ${inspectedAvailDrv.selectedDate}`) }}</span>
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { ArrowUpRight, Building2, CalendarClock, CalendarPlus, CarFront, CheckCheck, CheckCircle2, ChevronDown, ChevronUp, ClipboardList, ClockAlert, FileEdit, Gauge, Loader2, Plus, RefreshCw, Save, X, XCircle } from 'lucide-vue-next'
import type { DispatchColorState, LicenseClass, NoriLang } from '~/types/nori'
import { getRealTodayIso, onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { apiRequest, buildQuery, markLocalSyncActivity, wsConnectedRef } from '~/lib/noriApi'
import { buildMultiStopGoogleMapsUrl, parseMultiStopRoute } from '~/lib/multiStopRoute'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMultiStopRouteInput from '~/components/nori/NoriMultiStopRouteInput.vue'
import NoriMasterSelect, {
  type MasterSelectFetchParams,
  type MasterSelectOption,
  type MasterSelectPageResult
} from '~/components/nori/NoriMasterSelect.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'

type BoardView = 'day' | 'draft' | 'mat_veh' | 'mat_drv' | 'mat_cus' | 'avail' | 'avail_drv' | 'checkins' | 'cus_calendar'
const kpiCollapsed = ref(false)

interface BranchRow {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  status: string
}

interface DispatchKpi {
  active_trips: number
  confirmed_count: number
  draft_count: number
  need_sub_count: number
  pending_corp_count: number
  monthly_off_count: number
  over_km_today: number
  overdue_count?: number
}

interface BookingRowDto {
  id: string
  bookingNo: string
  branch: string
  contract_id?: string | null
  customer_profile_id?: string | null
  requester_account_id?: string | null
  type: 'fixed' | 'shared' | 'spot'
  isWalkIn: boolean
  passenger: string
  guestPhone: string
  guestEmail: string
  guestLang: string
  date: string
  endDate: string
  start: string
  end: string
  driverId: string
  driver_name?: string | null
  driver_on_leave: boolean
  driverCheckedIn?: boolean
  driverCheckinTime?: string | null
  driver_checkin_app_address?: string
  driver_checkin_vehicle_address?: string
  vehicleId: string
  plate_no?: string | null
  vehicle_on_maint: boolean
  is_multi_leg: boolean
  is_monthly_off: boolean
  monthly_off_id?: string | null
  colorState: DispatchColorState
  status: string
  ui_status: string
  trip_step?: string
  gps_service_km?: number
  is_overdue?: boolean
  overdue_kind?: string
  dispatch_note?: string
  paymentType: 'invoice' | 'cash'
  cashAmount: number
  flightInfo: string
  route_vi: string
  route_ja: string
  route_en: string
  mapsUrl: string
  mailSent: boolean
}

interface MatrixTripCell {
  id: string
  bookingNo: string
  passenger: string
  type: string
  status: string
  colorState: string
  mailSent: boolean
  start?: string
  end?: string
  driverName?: string
  vehiclePlate?: string
}

interface MatrixCell {
  date: string
  state: string
  checked_in?: boolean
  checkin_time?: string | null
  uncheckin_alert?: boolean
  maint?: { type: string, from: string, to: string } | null
  leave?: { type: string, session: string } | null
  monthlyOff: boolean
  trips: MatrixTripCell[]
}

interface MatrixRowDto {
  id: string
  branch: string
  plate?: string
  model?: string
  seats?: number
  minLicense?: string
  idleDays?: number
  name?: string
  customer_name?: string
  customerCode?: string
  profileType?: 'corp' | 'individual' | string
  rentalModel?: 'fixed' | 'shared' | 'spot' | string
  phone?: string
  pairedPlate?: string
  pairedDriver?: string
  monthTripCount?: number
  license?: string
  langs?: string[]
  default_plate?: string | null
  gps_lat?: number
  gps_lng?: number
  gps_address?: string
  checked_in_today?: boolean
  checkin_time_today?: string | null
  cells: MatrixCell[]
}

interface AvailSlotTripDto {
  id: string
  booking_no: string
  passenger: string
  start: string
  end: string
  rental_type?: string
  driver_name?: string
  plate_no?: string
  route_vi?: string
}

interface AvailDriverCellDto {
  date: string
  state: 'FREE' | 'MONTHLY_OFF_FREE' | 'FREE_SLOT' | 'LEAVE' | 'BUSY' | string
  is_free: boolean
  checked_in: boolean
  checkin_time?: string | null
  trip_count: number
  busy_slots: string[]
  trips?: AvailSlotTripDto[]
  leave?: { type: string, session: string, note?: string } | null
}

interface AvailVehicleCellDto {
  date: string
  state: 'FREE' | 'MONTHLY_OFF_FREE' | 'FREE_SLOT' | 'MAINT' | 'BUSY' | string
  is_free: boolean
  has_mo_pool?: boolean
  trip_count: number
  busy_slots: string[]
  trips?: AvailSlotTripDto[]
  maint?: { type: string, from: string, to: string, note?: string } | null
}

interface AvailVehicleMatrixRowDto {
  id: string
  vehicle_id: string
  plate_no: string
  model_name: string
  seats: number
  min_license: string
  branch: string
  gps_lat: number
  gps_lng: number
  gps_address: string
  inspection_expiry_date: string
  inspection_status: 'DUE' | 'EXPIRING_SOON' | 'OK' | string
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  paired_driver_phone?: string
  paired_driver_license?: string | null
  paired_driver_langs: string[]
  drv_on_leave: boolean
  has_mo_pool: boolean
  focus_state: string
  checked_in: boolean
  checkin_time?: string | null
  is_free_on_start_date: boolean
  free_days_count: number
  partial_free_days_count: number
  total_available_days: number
  cells: AvailVehicleCellDto[]
}

interface AvailDriverRowDto {
  id: string
  driver_id: string
  name: string
  phone: string
  email: string
  license_class: string
  langs: string[]
  branch: string
  default_vehicle_id?: string | null
  default_plate: string
  vehicle_model: string
  gps_lat: number
  gps_lng: number
  gps_address: string
  vehicle_gps_lat: number
  vehicle_gps_lng: number
  vehicle_gps_address: string
  checked_in: boolean
  checkin_date?: string | null
  checkin_time?: string | null
  is_free_on_start_date: boolean
  free_days_count: number
  partial_free_days_count: number
  total_available_days: number
  cells: AvailDriverCellDto[]
}

interface DriverCheckInHistoryDto {
  id: string
  driver_id: string
  driver_name: string
  driver_phone: string
  branch: string
  vehicle_id?: string | null
  plate_no: string
  checkin_date: string
  checkin_time: string
  checkin_datetime: string
  app_lat: number
  app_lng: number
  app_address: string
  vehicle_lat: number
  vehicle_lng: number
  vehicle_address: string
  distance_app_to_vehicle_m: number
  note: string
}

interface DriverCheckInRosterDto {
  driver_id: string
  driver_name: string
  driver_phone: string
  branch: string
  license_class: string
  default_plate: string
  gps_lat: number
  gps_lng: number
  gps_address: string
  on_leave: boolean
  has_trip_today: boolean
  trip_count_today: number
  first_trip_time?: string | null
  first_booking_no?: string | null
  first_route?: string | null
  checked_in: boolean
  checkin?: DriverCheckInHistoryDto | null
}

interface AvailRowDto {
  vehicle_id: string
  branch: string
  plate_no: string
  model_name: string
  seats: number
  min_license: string
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  paired_driver_license?: string | null
  paired_driver_langs?: string[]
  drv_on_leave: boolean
  has_mo_pool: boolean
  same_day_trips: Array<{ id: string, booking_no: string, start: string, end: string }>
}

interface FormProfileOption {
  id: string
  code: string
  name: string
  type: 'corp' | 'individual'
  primaryUserId: string
}

interface FormMemberOption {
  id: string
  name: string
  phone: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  companyCode: string
  customerProfileId: string
}

interface FormDriverOption {
  id: string
  name: string
  license: LicenseClass
  langs: string[]
  branch: string
  defaultVeh: string
  defaultPlate: string
  hasConflict: boolean
  conflictReason?: string
}

interface FormVehicleOption {
  id: string
  plate: string
  model: string
  seats: number
  minLicense: LicenseClass
  branch: string
  inspectionExpiryDate?: string
  inspectionDaysLeft?: number | null
  inspectionStatus?: string
  hasMonthlyOff: boolean
  hasConflict: boolean
  conflictReason?: string
}

interface CustomerCalendarPlanDto {
  id: string
  owner_account_id: string
  customer_profile_id?: string | null
  company_name: string
  contract_id?: string | null
  assigned_driver_id?: string | null
  assigned_driver_name: string
  assigned_driver_phone: string
  assigned_vehicle_id?: string | null
  plate_no: string
  vehicle_model: string
  passenger_name: string
  passenger_phone: string
  dept_name: string
  schedule_date: string
  start_time: string
  end_time: string
  title: string
  route_text: string
  maps_url: string
  note: string
  color_tag: string
  repeat_group_id: string
  status: string
}

interface PassengerConflictDto {
  booking_no: string
  date: string
  start_time: string
  end_time: string
  passenger_name: string
  status: string
}

interface BookingDetailDto {
  id: string
  booking_no: string
  branch: string
  contract_id?: string | null
  contract_code?: string | null
  contract_start?: string | null
  contract_end?: string | null
  contract_model?: string | null
  customer_profile_id?: string | null
  customer_name?: string | null
  requester_account_id?: string | null
  type: 'fixed' | 'shared' | 'spot'
  is_walk_in: boolean
  passenger_name: string
  guest_phone: string
  guest_email: string
  guest_lang: NoriLang
  start_date: string
  end_date: string
  start_time: string
  end_time: string
  driver_id?: string | null
  vehicle_id?: string | null
  color_state: DispatchColorState
  status: string
  payment_type: 'invoice' | 'cash'
  cash_amount_vnd: number
  flight_info: string
  route_vi: string
  route_ja: string
  route_en: string
  maps_url: string
}

const route = useRoute()
const {
  TODAY,
  bi,
  tri,
  vnd,
  shortDate,
  msgText,
  toast,
  branchName,
  canDrive,
  leaveTypeLabel,
  leaveSessionLabel,
  maintTypeLabel
} = useNori()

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
const mileageDaySummary = reactive({
  total_effective_km: 0,
  total_excess_km: 0,
  total_excess_fee_vnd: 0
})
const matrixRows = ref<MatrixRowDto[]>([])
const matrixDates = ref<string[]>([])
const availVehMatrixRows = ref<AvailVehicleMatrixRowDto[]>([])
const availVehDates = ref<string[]>([])
const availVehSummary = reactive({
  total_available_vehicles: 0,
  free_on_start_date_count: 0,
  checked_in_count: 0,
  not_checked_in_count: 0
})
const availDrvRows = ref<AvailDriverRowDto[]>([])
const availDrvDates = ref<string[]>([])
const availDrvSummary = reactive({
  total_available_drivers: 0,
  free_on_start_date_count: 0,
  checked_in_count: 0,
  not_checked_in_count: 0
})
const availViewScale = ref<'day' | 'month'>('day')
const availDrvFrom = ref(TODAY)
const availDrvLicense = ref('')
const availDrvCheckinFilter = ref('all')
const revealedDriverPhones = reactive<Record<string, boolean>>({})
const revealedVehiclePhones = reactive<Record<string, boolean>>({})
const inspectedAvailDrv = ref<{
  driver: AvailDriverRowDto
  cell: AvailDriverCellDto | null
  selectedDate: string
} | null>(null)

const checkinFilterStatus = ref('all')
const checkinRoster = ref<DriverCheckInRosterDto[]>([])
const checkinHistoryRows = ref<DriverCheckInHistoryDto[]>([])
const customerCalendarRows = ref<CustomerCalendarPlanDto[]>([])
const checkinSummary = reactive({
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
const overdueKmInputs = reactive<Record<string, number>>({})
const totalCount = ref(0)

const curView = ref<BoardView>('day')
const filterDate = ref(TODAY)
const filterBranch = ref('')
const filterType = ref('')
const searchKw = ref('')

const dispBranchFilterRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const branchFilterLoader = createBranchMasterLoader({ activeOnly: false, valueField: 'code' })

const availFrom = ref(TODAY)
const availTo = ref(TODAY)
const availStart = ref('08:00')
const availEnd = ref('17:00')
const availMinSeats = ref(0)

const page = ref(1)
const pageSize = ref(10)

let searchTimer: ReturnType<typeof setTimeout> | null = null
let modalOptTimer: ReturnType<typeof setTimeout> | null = null
let liveBoardPollTimer: ReturnType<typeof setInterval> | null = null

const matrixDays = computed(() => {
  if (matrixDates.value.length) {
    return matrixDates.value.map(iso => ({
      iso,
      label: `${Number(iso.slice(8, 10))}/${Number(iso.slice(5, 7))}`
    }))
  }
  const ym = (filterDate.value || TODAY).slice(0, 7)
  const monNum = Number(ym.slice(5, 7)) || 12
  return Array.from({ length: 30 }, (_, i) => {
    const day = i + 1
    const iso = `${ym}-${String(day).padStart(2, '0')}`
    return { iso, label: `${day}/${monNum}` }
  })
})

const availVehDays = computed(() => {
  if (availVehDates.value.length) {
    return availVehDates.value.map(iso => ({
      iso,
      label: `${Number(iso.slice(8, 10))}/${Number(iso.slice(5, 7))}`
    }))
  }
  return matrixDays.value
})

const availDrvDays = computed(() => {
  if (availDrvDates.value.length) {
    return availDrvDates.value.map(iso => ({
      iso,
      label: `${Number(iso.slice(8, 10))}/${Number(iso.slice(5, 7))}`
    }))
  }
  return matrixDays.value
})

const AVAIL_HOURS = Array.from({ length: 24 }, (_, hour) => ({
  hour,
  label: `${String(hour).padStart(2, '0')}h`,
  hhmm: `${String(hour).padStart(2, '0')}:00`
}))

function parseClockMinutes(hhmm: string, fallback: number): number {
  const parts = String(hhmm || '').split(':')
  const h = Number(parts[0])
  const m = Number(parts[1] || 0)
  if (!Number.isFinite(h)) return fallback
  return h * 60 + (Number.isFinite(m) ? m : 0)
}

const availTimeInvalid = computed(() => {
  const st = parseClockMinutes(availStart.value || '08:00', 480)
  const et = parseClockMinutes(availEnd.value || '17:00', 1020)
  return et <= st
})

function isHourInSelectedRange(hour: number): boolean {
  if (availTimeInvalid.value) return false
  const st = parseClockMinutes(availStart.value || '08:00', 480)
  const et = parseClockMinutes(availEnd.value || '17:00', 1020)
  const hStart = hour * 60
  const hEnd = (hour + 1) * 60
  return hStart < et && hEnd > st
}

interface EvaluatedHourSlot {
  status: 'FREE' | 'MO_FREE' | 'BUSY' | 'MAINT' | 'LEAVE'
  label: string
  sub: string
  trip: AvailSlotTripDto | null
}

function evalVehicleHourSlot(veh: AvailVehicleMatrixRowDto, hour: number): EvaluatedHourSlot {
  const cell = veh.cells[0]
  if (!cell) return { status: 'FREE', label: '🟢', sub: '', trip: null }
  if (cell.state === 'MAINT' || cell.maint) {
    return { status: 'MAINT', label: 'BD', sub: '', trip: null }
  }
  const hStart = hour * 60
  const hEnd = (hour + 1) * 60
  for (const bk of cell.trips || []) {
    const bStart = parseClockMinutes(bk.start, 0)
    const bEnd = parseClockMinutes(bk.end, 1440)
    if (bStart < hEnd && bEnd > hStart) {
      return {
        status: 'BUSY',
        label: bk.booking_no || `${bk.start}-${bk.end}`,
        sub: (bk.passenger || '').split(' ')[0] || '',
        trip: bk
      }
    }
  }
  if (cell.state === 'BUSY' && (!cell.trips || !cell.trips.length)) {
    return { status: 'BUSY', label: bi('Cố định', '月極', 'Fixed'), sub: '', trip: null }
  }
  if (cell.state === 'MONTHLY_OFF_FREE' || cell.has_mo_pool || veh.has_mo_pool) {
    return { status: 'MO_FREE', label: 'MO', sub: '', trip: null }
  }
  return { status: 'FREE', label: '🟢', sub: '', trip: null }
}

function evalDriverHourSlot(drv: AvailDriverRowDto, hour: number): EvaluatedHourSlot {
  const cell = drv.cells[0]
  if (!cell) return { status: 'FREE', label: '🟢', sub: '', trip: null }
  if (cell.state === 'LEAVE' || cell.leave) {
    return { status: 'LEAVE', label: 'Nghỉ', sub: '', trip: null }
  }
  const hStart = hour * 60
  const hEnd = (hour + 1) * 60
  for (const bk of cell.trips || []) {
    const bStart = parseClockMinutes(bk.start, 0)
    const bEnd = parseClockMinutes(bk.end, 1440)
    if (bStart < hEnd && bEnd > hStart) {
      return {
        status: 'BUSY',
        label: bk.booking_no || `${bk.start}-${bk.end}`,
        sub: (bk.passenger || '').split(' ')[0] || '',
        trip: bk
      }
    }
  }
  if (cell.state === 'BUSY' && (!cell.trips || !cell.trips.length)) {
    return { status: 'BUSY', label: bi('Cố định', '月極', 'Fixed'), sub: '', trip: null }
  }
  if (cell.state === 'MONTHLY_OFF_FREE') {
    return { status: 'MO_FREE', label: 'MO', sub: '', trip: null }
  }
  return { status: 'FREE', label: '🟢', sub: '', trip: null }
}

function availHourCellClass(slot: EvaluatedHourSlot, hour: number): string {
  if (slot.status === 'MAINT') return '!bg-rose-50/90'
  if (slot.status === 'LEAVE') return '!bg-orange-50/90'
  if (slot.status === 'BUSY') return '!bg-amber-50/90 hover:!bg-amber-100/80'
  if (slot.status === 'MO_FREE') return '!bg-teal-50/90 hover:!bg-teal-100/85'
  return isHourInSelectedRange(hour)
    ? '!bg-emerald-100/85 hover:!bg-emerald-200/80'
    : '!bg-emerald-50/55 hover:!bg-emerald-100/75'
}

function availHourTooltip(plateNo: string, hourLabel: string, slot: EvaluatedHourSlot): string {
  if (slot.status === 'MAINT') return `${plateNo} · ${hourLabel}: ${bi('Đang bảo dưỡng / đăng kiểm', '整備・車検中', 'In maintenance')}`
  if (slot.status === 'BUSY') {
    return slot.trip
      ? `${plateNo} · ${slot.trip.start}–${slot.trip.end}: ${slot.trip.booking_no} (${slot.trip.passenger})`
      : `${plateNo} · ${hourLabel}: ${bi('Đã có lịch cố định', '予定あり', 'Busy')}`
  }
  return `${plateNo} · ${hourLabel}: ${bi('Đang trống — Click để điều xe', '空き — クリックして配車', 'Available — Click to dispatch')}`
}

function availVehicleCellClass(cell: AvailVehicleCellDto): string {
  if (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE') {
    return '!bg-emerald-50 hover:!bg-emerald-100/80'
  }
  if (cell.state === 'FREE_SLOT') {
    return '!bg-teal-50/70 hover:!bg-teal-100/70'
  }
  if (cell.state === 'MAINT') {
    return '!bg-rose-50/85'
  }
  return '!bg-slate-100/80'
}

function setAvailViewScale(mode: 'day' | 'month'): void {
  if (availViewScale.value === mode) return
  clearAvailRangeSelection()
  availViewScale.value = mode
  page.value = 1
  void loadActiveView()
}

function onAvailDateChange(): void {
  clearAvailRangeSelection()
  availTo.value = availFrom.value
  availDrvFrom.value = availFrom.value
  onFilterChange()
}

const availRangeSel = reactive({
  active: false,
  kind: 'veh' as 'veh' | 'drv',
  scale: 'day' as 'day' | 'month',
  rowId: '',
  rowLabel: '',
  vehicleId: '',
  driverId: '',
  anchorIdx: 0,
  endIdx: 0,
  isDragging: false,
  isPinned: false
})

function clearAvailRangeSelection(): void {
  availRangeSel.active = false
  availRangeSel.isDragging = false
  availRangeSel.isPinned = false
  availRangeSel.rowId = ''
}

function isCellInAvailRange(
  kind: 'veh' | 'drv',
  scale: 'day' | 'month',
  rowId: string,
  idx: number
): boolean {
  if (!availRangeSel.active) return false
  if (availRangeSel.kind !== kind || availRangeSel.scale !== scale || availRangeSel.rowId !== rowId) {
    return false
  }
  const lo = Math.min(availRangeSel.anchorIdx, availRangeSel.endIdx)
  const hi = Math.max(availRangeSel.anchorIdx, availRangeSel.endIdx)
  return idx >= lo && idx <= hi
}

function isVehIdxFree(veh: AvailVehicleMatrixRowDto, scale: 'day' | 'month', idx: number): boolean {
  if (scale === 'day') {
    const s = evalVehicleHourSlot(veh, idx)
    return s.status === 'FREE' || s.status === 'MO_FREE'
  }
  return Boolean(veh.cells[idx]?.is_free)
}

function isDrvIdxFree(drv: AvailDriverRowDto, scale: 'day' | 'month', idx: number): boolean {
  if (scale === 'day') {
    const s = evalDriverHourSlot(drv, idx)
    return s.status === 'FREE' || s.status === 'MO_FREE'
  }
  return Boolean(drv.cells[idx]?.is_free)
}

function clampVehFreeRangeIdx(
  veh: AvailVehicleMatrixRowDto,
  scale: 'day' | 'month',
  anchor: number,
  target: number
): number {
  if (target === anchor) return anchor
  const step = target > anchor ? 1 : -1
  let lastFree = anchor
  for (let cur = anchor + step; step > 0 ? cur <= target : cur >= target; cur += step) {
    if (!isVehIdxFree(veh, scale, cur)) break
    lastFree = cur
  }
  return lastFree
}

function clampDrvFreeRangeIdx(
  drv: AvailDriverRowDto,
  scale: 'day' | 'month',
  anchor: number,
  target: number
): number {
  if (target === anchor) return anchor
  const step = target > anchor ? 1 : -1
  let lastFree = anchor
  for (let cur = anchor + step; step > 0 ? cur <= target : cur >= target; cur += step) {
    if (!isDrvIdxFree(drv, scale, cur)) break
    lastFree = cur
  }
  return lastFree
}

function computeAvailRangeDispatchParams(): {
  startDate: string
  endDate: string
  startTime: string
  endTime: string
  count: number
} {
  const lo = Math.min(availRangeSel.anchorIdx, availRangeSel.endIdx)
  const hi = Math.max(availRangeSel.anchorIdx, availRangeSel.endIdx)
  const count = hi - lo + 1
  if (availRangeSel.scale === 'day') {
    const d = availFrom.value || TODAY
    const st = `${String(lo).padStart(2, '0')}:00`
    const et = hi >= 23 ? '23:55' : `${String(hi + 1).padStart(2, '0')}:00`
    return {
      startDate: d,
      endDate: d,
      startTime: st,
      endTime: et,
      count
    }
  }
  const dayItems = availRangeSel.kind === 'veh' ? availVehDays.value : availDrvDays.value
  const sd = dayItems[lo]?.iso || availFrom.value || TODAY
  const ed = dayItems[hi]?.iso || sd
  return {
    startDate: sd,
    endDate: ed,
    startTime: availStart.value || '08:00',
    endTime: availEnd.value || '17:00',
    count
  }
}

const availRangeSummary = computed(() => {
  if (!availRangeSel.active) {
    return { countLabel: '', windowLabel: '' }
  }
  const p = computeAvailRangeDispatchParams()
  if (availRangeSel.scale === 'day') {
    return {
      countLabel: bi(`${p.count} giờ`, `${p.count}時間`, `${p.count}h`),
      windowLabel: `${p.startDate} · ${p.startTime} – ${p.endTime}`
    }
  }
  return {
    countLabel: bi(`${p.count} ngày`, `${p.count}日間`, `${p.count}d`),
    windowLabel: p.startDate === p.endDate
      ? `${p.startDate} (${p.startTime}–${p.endTime})`
      : `${p.startDate} → ${p.endDate} (${p.startTime}–${p.endTime})`
  }
})

function onAvailVehCellMouseDown(e: MouseEvent, veh: AvailVehicleMatrixRowDto, idx: number): void {
  if (e.button !== 0) return
  const scale = availViewScale.value
  if (!isVehIdxFree(veh, scale, idx)) {
    clearAvailRangeSelection()
    if (scale === 'day') {
      const slot = evalVehicleHourSlot(veh, idx)
      if (slot.status === 'BUSY' && slot.trip?.id) {
        void openModal(slot.trip.id)
      }
    }
    return
  }

  if (
    availRangeSel.active
    && availRangeSel.isPinned
    && availRangeSel.kind === 'veh'
    && availRangeSel.scale === scale
    && availRangeSel.rowId === veh.id
  ) {
    availRangeSel.endIdx = clampVehFreeRangeIdx(veh, scale, availRangeSel.anchorIdx, idx)
    void commitAvailRangeSelection()
    return
  }

  availRangeSel.active = true
  availRangeSel.kind = 'veh'
  availRangeSel.scale = scale
  availRangeSel.rowId = veh.id
  availRangeSel.rowLabel = `🚘 ${veh.plate_no}`
  availRangeSel.vehicleId = veh.vehicle_id
  availRangeSel.driverId = veh.paired_driver_id && !veh.drv_on_leave ? veh.paired_driver_id : ''
  availRangeSel.anchorIdx = idx
  availRangeSel.endIdx = idx
  availRangeSel.isDragging = true
  availRangeSel.isPinned = false
}

function onAvailVehCellMouseEnter(veh: AvailVehicleMatrixRowDto, idx: number): void {
  if (!availRangeSel.active || (!availRangeSel.isDragging && !availRangeSel.isPinned)) return
  if (availRangeSel.kind !== 'veh' || availRangeSel.scale !== availViewScale.value || availRangeSel.rowId !== veh.id) {
    return
  }
  availRangeSel.endIdx = clampVehFreeRangeIdx(veh, availViewScale.value, availRangeSel.anchorIdx, idx)
}

function onAvailDrvCellMouseDown(e: MouseEvent, drv: AvailDriverRowDto, idx: number): void {
  if (e.button !== 0) return
  const scale = availViewScale.value
  if (!isDrvIdxFree(drv, scale, idx)) {
    clearAvailRangeSelection()
    if (scale === 'day') {
      const slot = evalDriverHourSlot(drv, idx)
      if (slot.status === 'BUSY' && slot.trip?.id) {
        void openModal(slot.trip.id)
      }
    } else {
      openAvailDriverInspect(drv, drv.cells[idx] || null)
    }
    return
  }

  if (
    availRangeSel.active
    && availRangeSel.isPinned
    && availRangeSel.kind === 'drv'
    && availRangeSel.scale === scale
    && availRangeSel.rowId === drv.id
  ) {
    availRangeSel.endIdx = clampDrvFreeRangeIdx(drv, scale, availRangeSel.anchorIdx, idx)
    void commitAvailRangeSelection()
    return
  }

  availRangeSel.active = true
  availRangeSel.kind = 'drv'
  availRangeSel.scale = scale
  availRangeSel.rowId = drv.id
  availRangeSel.rowLabel = `🧑‍✈️ ${drv.name}`
  availRangeSel.vehicleId = drv.default_vehicle_id || ''
  availRangeSel.driverId = drv.driver_id
  availRangeSel.anchorIdx = idx
  availRangeSel.endIdx = idx
  availRangeSel.isDragging = true
  availRangeSel.isPinned = false
}

function onAvailDrvCellMouseEnter(drv: AvailDriverRowDto, idx: number): void {
  if (!availRangeSel.active || (!availRangeSel.isDragging && !availRangeSel.isPinned)) return
  if (availRangeSel.kind !== 'drv' || availRangeSel.scale !== availViewScale.value || availRangeSel.rowId !== drv.id) {
    return
  }
  availRangeSel.endIdx = clampDrvFreeRangeIdx(drv, availViewScale.value, availRangeSel.anchorIdx, idx)
}

function onGlobalAvailMouseUp(): void {
  if (!availRangeSel.active || !availRangeSel.isDragging) return
  availRangeSel.isDragging = false
  if (availRangeSel.anchorIdx !== availRangeSel.endIdx) {
    void commitAvailRangeSelection()
  } else {
    availRangeSel.isPinned = true
  }
}

function onGlobalAvailKeyDown(e: KeyboardEvent): void {
  if (e.key === 'Escape' && availRangeSel.active) {
    clearAvailRangeSelection()
  }
}

async function commitAvailRangeSelection(): Promise<void> {
  if (!availRangeSel.active) return
  const vehId = availRangeSel.vehicleId
  const drvId = availRangeSel.driverId
  const p = computeAvailRangeDispatchParams()
  clearAvailRangeSelection()
  await dispatchFromAvailRange(vehId, drvId, p.startDate, p.endDate, p.startTime, p.endTime)
}

const unCheckedInTripCount = computed(() => {
  const src = allDaySnapshot.value.length ? allDaySnapshot.value : dayRows.value
  return src.filter(r => Boolean(r.driverId) && !r.is_monthly_off && !r.driverCheckedIn).length
})

const availRangeInvalid = computed(() => {
  const f = availFrom.value || TODAY
  const t = availTo.value || f
  return t < f || (availEnd.value || '17:00') <= (availStart.value || '08:00')
})

const kpiInsights = computed(() => {
  const sourceDay = allDaySnapshot.value.length ? allDaySnapshot.value : dayRows.value
  const activeDay = sourceDay.filter(r => !r.is_monthly_off)
  const sourceDrafts = allDraftSnapshot.value.length ? allDraftSnapshot.value : draftRows.value

  let runningCount = 0
  let doneCount = 0
  let waitingCount = 0
  let subAssignedCount = 0
  let driverLeaveTrips = 0
  let vehicleMaintTrips = 0
  let tentativeKeepCount = 0
  let multiLegCount = 0
  let sharedTodayCount = 0
  let sentMailCount = 0
  let unsentMailCount = 0
  let sumTripGpsKm = 0
  const vehSet = new Set<string>()

  for (const r of activeDay) {
    if (r.vehicleId) vehSet.add(r.vehicleId)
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
    if (r.colorState === 'keep') tentativeKeepCount++
    if (r.is_multi_leg) multiLegCount++
    if (r.type === 'shared') sharedTodayCount++
    sumTripGpsKm += Number(r.gps_service_km || 0)

    const needsConfirmMail = (r.type !== 'fixed' || r.ui_status === 'sub_assigned')
      && !(r.isWalkIn && !r.guestEmail)
    if (needsConfirmMail) {
      if (r.mailSent) sentMailCount++
      else unsentMailCount++
    }
  }

  const totalActive = activeDay.length || kpi.value.active_trips || 0
  const completionPct = totalActive > 0 ? Math.min(100, Math.round((doneCount / totalActive) * 100)) : 0
  const doneSegs = totalActive > 0 ? Math.round((doneCount / totalActive) * 12) : 0
  const runningSegs = totalActive > 0
    ? Math.min(12 - doneSegs, Math.max(runningCount > 0 ? 1 : 0, Math.round((runningCount / totalActive) * 12)))
    : 0

  const walkInDrafts = sourceDrafts.filter(d => d.isWalkIn).length
  const accountDrafts = Math.max(0, (sourceDrafts.length || kpi.value.draft_count) - walkInDrafts)

  const rawKm = mileageDaySummary.total_effective_km > 0
    ? mileageDaySummary.total_effective_km
    : sumTripGpsKm
  const roundedKm = Math.round(rawKm * 10) / 10
  const totalExcessFeeVnd = mileageDaySummary.total_excess_fee_vnd || 0

  return {
    runningCount,
    doneCount,
    waitingCount,
    completionPct,
    doneSegs,
    runningSegs,
    uniqueVehicles: vehSet.size,
    subAssignedCount,
    driverLeaveTrips,
    vehicleMaintTrips,
    tentativeKeepCount,
    multiLegCount,
    accountDrafts,
    walkInDrafts,
    sharedTodayCount,
    sentMailCount,
    unsentMailCount,
    totalKmText: `${roundedKm.toLocaleString()} km`,
    totalExcessFeeVnd,
    excessFeeText: vnd(totalExcessFeeVnd)
  }
})

async function loadKpiInsights(): Promise<void> {
  const targetDate = filterDate.value || TODAY
  const branch = filterBranch.value
  const [boardRes, draftRes, kmRes] = await Promise.allSettled([
    apiRequest<{ items: BookingRowDto[] }>(`/dispatch/board${buildQuery({ date: targetDate, branch, per_page: 200 })}`),
    apiRequest<{ items: BookingRowDto[] }>(`/dispatch/drafts${buildQuery({ date: targetDate, branch, per_page: 200 })}`),
    apiRequest<{
      summary: {
        total_effective_km: number
        total_excess_km: number
        total_excess_fee_vnd: number
      }
    }>(`/mileage/settlements${buildQuery({ date: targetDate, per_page: 1 })}`)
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

function quickFilterFromKpi(target: 'day_all' | 'need_sub' | 'shared'): void {
  if (target === 'day_all') {
    curView.value = 'day'
    filterType.value = ''
  } else if (target === 'need_sub') {
    if (curView.value === 'day' && filterType.value === 'c_yellow') {
      filterType.value = ''
    } else {
      curView.value = 'day'
      filterType.value = 'c_yellow'
    }
  } else if (target === 'shared') {
    if (curView.value === 'day' && filterType.value === 'shared') {
      filterType.value = ''
    } else {
      curView.value = 'day'
      filterType.value = 'shared'
    }
  }
  page.value = 1
  void loadActiveView()
}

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

async function loadActiveView(): Promise<void> {
  void loadKpiInsights()
  try {
    if (curView.value === 'day') {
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
      }>(`/dispatch/board${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        kpi.value = envelope.data.kpi
        dayRows.value = envelope.data.items
        totalCount.value = envelope.data.total
      }
    } else if (curView.value === 'draft') {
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
      }>(`/dispatch/drafts${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        kpi.value = envelope.data.kpi
        draftRows.value = envelope.data.items
        totalCount.value = envelope.data.total
      }
    } else if (curView.value === 'mat_veh' || curView.value === 'mat_drv' || curView.value === 'mat_cus') {
      const ym = (filterDate.value || TODAY).slice(0, 7)
      const matrixMode = curView.value === 'mat_veh'
        ? 'vehicle'
        : curView.value === 'mat_drv'
          ? 'driver'
          : 'customer'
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
          const fb = await synthesizeCustomerMatrixFallback(`${ym}-01`, 30)
          matrixDates.value = fb.dates
          matrixRows.value = fb.rows
          totalCount.value = fb.total
        } else {
          matrixDates.value = envelope.data.dates || []
          matrixRows.value = envelope.data.rows
          totalCount.value = envelope.data.total
        }
      }
    } else if (curView.value === 'avail_drv') {
      availDrvFrom.value = availFrom.value || TODAY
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
        summary: {
          total_available_drivers: number
          free_on_start_date_count: number
          checked_in_count: number
          not_checked_in_count: number
        }
        items: AvailDriverRowDto[]
        total: number
      }>(`/dispatch/available-drivers-matrix${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        availDrvDates.value = envelope.data.dates || []
        Object.assign(availDrvSummary, envelope.data.summary)
        availDrvRows.value = envelope.data.items || []
        totalCount.value = envelope.data.total
      }
    } else if (curView.value === 'checkins') {
      const qs = buildQuery({
        date: filterDate.value || TODAY,
        branch: filterBranch.value,
        status: checkinFilterStatus.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        summary: {
          total_drivers: number
          checked_in_count: number
          not_checked_in_count: number
          scheduled_today_count: number
          scheduled_not_checked_in_count: number
          far_from_vehicle_count?: number
        }
        roster: DriverCheckInRosterDto[]
        history: {
          items: DriverCheckInHistoryDto[]
          total: number
        }
      }>(`/check-ins${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        Object.assign(checkinSummary, {
          far_from_vehicle_count: 0,
          ...envelope.data.summary
        })
        checkinRoster.value = envelope.data.roster || []
        checkinHistoryRows.value = envelope.data.history?.items || []
        totalCount.value = envelope.data.history?.total || 0
      }
    } else if (curView.value === 'cus_calendar') {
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
    } else {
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
        summary: {
          total_available_vehicles: number
          free_on_start_date_count: number
          checked_in_count: number
          not_checked_in_count: number
        }
        items: AvailVehicleMatrixRowDto[]
        total: number
      }>(`/dispatch/available-vehicles-matrix${qs}`, { silent: true })
      if (status === 200 && envelope.ok && envelope.data) {
        availVehDates.value = envelope.data.dates || []
        Object.assign(availVehSummary, envelope.data.summary)
        availVehMatrixRows.value = envelope.data.items || []
        totalCount.value = envelope.data.total
      } else if (status === 404) {
        const fb = await synthesizeAvailVehiclesMatrixFallback()
        availVehDates.value = fb.dates
        Object.assign(availVehSummary, fb.summary)
        availVehMatrixRows.value = fb.items
        totalCount.value = fb.total
      }
    }
  } catch {
    // handled by apiRequest
  }
}

async function synthesizeAvailVehiclesMatrixFallback(): Promise<{
  dates: string[]
  summary: {
    total_available_vehicles: number
    free_on_start_date_count: number
    checked_in_count: number
    not_checked_in_count: number
  }
  items: AvailVehicleMatrixRowDto[]
  total: number
}> {
  const startIso = availFrom.value || TODAY
  const numDays = availViewScale.value === 'day' ? 1 : 30
  const dates = buildIsoDates(startIso, numDays)
  const reqSt = parseClockMinutes(availStart.value || '08:00', 480)
  const reqEt = parseClockMinutes(availEnd.value || '17:00', 1020)

  const matQs = buildQuery({
    mode: 'vehicle',
    from_date: startIso,
    date: startIso,
    days: numDays,
    branch: filterBranch.value,
    q: searchKw.value.trim() || undefined,
    page: 1,
    per_page: 100
  })
  const [matRes, drvMatRes] = await Promise.all([
    apiRequest<{ dates: string[], rows: MatrixRowDto[] }>(`/dispatch/matrix${matQs}`, { silent: true }),
    apiRequest<{ items: AvailDriverRowDto[] }>(
      `/dispatch/available-drivers-matrix${buildQuery({ from_date: startIso, days: 1, only_free: false, per_page: 100 })}`,
      { silent: true }
    )
  ])

  const drvByVeh = new Map<string, AvailDriverRowDto>()
  if (drvMatRes.status === 200 && drvMatRes.envelope.ok && drvMatRes.envelope.data) {
    for (const d of drvMatRes.envelope.data.items || []) {
      if (d.default_vehicle_id) drvByVeh.set(d.default_vehicle_id, d)
    }
  }

  const rawRows = (matRes.status === 200 && matRes.envelope.ok && matRes.envelope.data?.rows) || []
  const matched: AvailVehicleMatrixRowDto[] = []
  let freeOnStartCount = 0
  let ciCount = 0
  let notCiCount = 0

  for (const r of rawRows) {
    const seats = Number(r.seats || 4)
    if (availMinSeats.value > 0 && seats < availMinSeats.value) continue
    const pairedDrv = drvByVeh.get(r.id)
    const minLic = String(r.minLicense || pairedDrv?.license_class || 'B2')
    if (availDrvLicense.value) {
      const licTarget = availDrvLicense.value.toUpperCase()
      if (minLic.toUpperCase() !== licTarget && (pairedDrv?.license_class || '').toUpperCase() !== licTarget) {
        continue
      }
    }
    const isCi = Boolean(pairedDrv?.checked_in ?? r.checked_in_today)
    if (availDrvCheckinFilter.value === 'checked_in' && !isCi) continue
    if (availDrvCheckinFilter.value === 'not_checked_in' && isCi) continue

    let freeDays = 0
    let partialDays = 0
    let isFreeFocus = false
    let focusState = 'FREE'
    let focusMo = false

    const cells: AvailVehicleCellDto[] = dates.map((dayIso, idx) => {
      const mc = r.cells[idx]
      const trips: AvailSlotTripDto[] = (mc?.trips || []).map(t => ({
        id: t.id,
        booking_no: t.bookingNo || t.id,
        passenger: t.passenger || '',
        start: t.start || '08:00',
        end: t.end || '17:00',
        driver_name: t.driverName || ''
      }))
      const busySlots = trips.map(t => `${t.start}-${t.end}`)
      const hasConflict = trips.some((t) => {
        const bs = parseClockMinutes(t.start, 0)
        const be = parseClockMinutes(t.end, 1440)
        return reqSt < be + 30 && reqEt + 30 > bs
      })

      let st: string = 'FREE'
      let isFree = true
      if (mc?.maint) {
        st = 'MAINT'
        isFree = false
      } else if (!trips.length) {
        st = mc?.monthlyOff ? 'MONTHLY_OFF_FREE' : 'FREE'
        isFree = true
        freeDays++
      } else if (!hasConflict) {
        st = 'FREE_SLOT'
        isFree = true
        partialDays++
      } else {
        st = 'BUSY'
        isFree = false
      }

      if (dayIso === startIso) {
        focusState = st
        focusMo = Boolean(mc?.monthlyOff)
        isFreeFocus = isFree
      }

      return {
        date: dayIso,
        state: st,
        is_free: isFree,
        has_mo_pool: Boolean(mc?.monthlyOff),
        trip_count: trips.length,
        busy_slots: busySlots,
        trips,
        maint: mc?.maint || null
      }
    })

    const totalAvail = freeDays + partialDays
    if (availViewScale.value === 'day' ? !isFreeFocus : totalAvail === 0) continue

    if (isFreeFocus) freeOnStartCount++
    if (isCi) ciCount++
    else notCiCount++

    matched.push({
      id: r.id,
      vehicle_id: r.id,
      plate_no: r.plate || r.id,
      model_name: r.model || '',
      seats,
      min_license: minLic,
      branch: r.branch || 'HN',
      gps_lat: pairedDrv?.vehicle_gps_lat ?? r.gps_lat ?? 21.0321,
      gps_lng: pairedDrv?.vehicle_gps_lng ?? r.gps_lng ?? 105.8126,
      gps_address: pairedDrv?.vehicle_gps_address || r.gps_address || 'Hà Nội',
      inspection_expiry_date: '',
      inspection_status: 'OK',
      paired_driver_id: pairedDrv?.driver_id || null,
      paired_driver_name: pairedDrv?.name || r.pairedDriver || null,
      paired_driver_phone: pairedDrv?.phone || '',
      paired_driver_license: pairedDrv?.license_class || null,
      paired_driver_langs: pairedDrv?.langs || r.langs || [],
      drv_on_leave: false,
      has_mo_pool: focusMo,
      focus_state: focusState,
      checked_in: isCi,
      checkin_time: pairedDrv?.checkin_time || r.checkin_time_today || null,
      is_free_on_start_date: isFreeFocus,
      free_days_count: freeDays,
      partial_free_days_count: partialDays,
      total_available_days: totalAvail,
      cells
    })
  }

  const total = matched.length
  const startIdx = (page.value - 1) * pageSize.value
  return {
    dates,
    summary: {
      total_available_vehicles: total,
      free_on_start_date_count: freeOnStartCount,
      checked_in_count: ciCount,
      not_checked_in_count: notCiCount
    },
    items: matched.slice(startIdx, startIdx + pageSize.value),
    total
  }
}

function switchView(v: BoardView): void {
  clearAvailRangeSelection()
  curView.value = v
  page.value = 1
  void loadActiveView()
}

function onFilterChange(): void {
  clearAvailRangeSelection()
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

watch([page, pageSize], () => {
  void loadActiveView()
})

onMounted(() => {
  const v = String(route.query.view || '')
  if (['day', 'draft', 'mat_veh', 'mat_drv', 'mat_cus', 'avail', 'avail_drv', 'checkins', 'cus_calendar'].includes(v)) {
    curView.value = v as BoardView
  }
  const qDate = String(route.query.date || '').trim()
  if (/^\d{4}-\d{2}-\d{2}$/.test(qDate)) {
    filterDate.value = qDate
  }
  const qd = String(route.query.date || '')
  if (/^\d{4}-\d{2}-\d{2}$/.test(qd)) {
    filterDate.value = qd
    availFrom.value = qd
    availTo.value = qd
    availDrvFrom.value = qd
  } else {
    const liveToday = getRealTodayIso()
    filterDate.value = liveToday
    availFrom.value = liveToday
    availTo.value = liveToday
    availDrvFrom.value = liveToday
  }
  void loadBranches()
  void loadActiveView()
  if (import.meta.client) {
    window.addEventListener('mouseup', onGlobalAvailMouseUp)
    window.addEventListener('keydown', onGlobalAvailKeyDown)
  }
  // Fallback polling runs ONLY when WebSocket is temporarily disconnected
  liveBoardPollTimer = setInterval(() => {
    if (
      !wsConnectedRef.value
      && typeof document !== 'undefined'
      && document.visibilityState === 'visible'
      && !modalOpen.value
      && !overdueModalOpen.value
      && !savingDispatch.value
    ) {
      void loadActiveView()
    }
  }, 45000)
})

onBeforeUnmount(() => {
  if (import.meta.client) {
    window.removeEventListener('mouseup', onGlobalAvailMouseUp)
    window.removeEventListener('keydown', onGlobalAvailKeyDown)
  }
  if (liveBoardPollTimer) {
    clearInterval(liveBoardPollTimer)
    liveBoardPollTimer = null
  }
  if (searchTimer) clearTimeout(searchTimer)
  if (modalOptTimer) clearTimeout(modalOptTimer)
})

onNoriRealtime(
  ['bookings', 'monthlyOffPool', 'vehicles', 'drivers', 'customers', 'contracts', 'mileageLogs', 'notifications', 'branches', 'checkins', 'morning_alerts', 'calendar_schedules'],
  () => {
    if (!savingDispatch.value) {
      void loadBranches()
      void loadActiveView()
      void dispBranchFilterRef.value?.reload()
    }
  }
)

interface BootstrapCustomerFallback {
  customerProfiles?: Array<{
    id: string
    type: string
    code: string
    name: string
    phone?: string
  }>
  contracts?: Array<{
    id: string
    cusProfileId: string
    model: string
    pairDriver?: string
    pairVehicle?: string
  }>
  vehicles?: Array<{
    id: string
    plate: string
    branch: string
  }>
  drivers?: Array<{
    id: string
    name: string
  }>
  bookings?: Array<{
    id: string
    bookingNo: string
    cusProfileId?: string | null
    date: string
    endDate?: string
    start: string
    end: string
    type: string
    status: string
    colorState: string
    mailSent?: boolean
    passenger: string
    branch?: string
    driverId?: string
    vehicleId?: string
  }>
  monthlyOffPool?: Array<{
    contractId?: string
    vehicleId?: string
    date: string
  }>
}

function buildIsoDates(fromDate: string, days: number): string[] {
  const [yStr, mStr, dStr] = fromDate.split('-')
  const base = new Date(Date.UTC(Number(yStr) || 2026, (Number(mStr) || 12) - 1, Number(dStr) || 1))
  return Array.from({ length: days }, (_, idx) => {
    const dt = new Date(base.getTime() + idx * 86_400_000)
    return dt.toISOString().slice(0, 10)
  })
}

async function synthesizeCustomerMatrixFallback(
  fromDate: string,
  days: number
): Promise<{ dates: string[], rows: MatrixRowDto[], total: number }> {
  const dates = buildIsoDates(fromDate, days)
  const endDate = dates[dates.length - 1] || fromDate
  const { status, envelope } = await apiRequest<BootstrapCustomerFallback>('/bootstrap')
  if (status !== 200 || !envelope.ok || !envelope.data) {
    return { dates, rows: [], total: 0 }
  }
  const snap = envelope.data
  const vehMap = new Map((snap.vehicles || []).map(v => [v.id, v]))
  const drvMap = new Map((snap.drivers || []).map(d => [d.id, d.name]))
  const contracts = snap.contracts || []
  const bookings = (snap.bookings || []).filter(
    b => !['draft', 'rejected', 'cancelled'].includes((b.status || '').toLowerCase())
      && !((b.endDate || b.date) < fromDate || b.date > endDate)
  )
  const moffs = snap.monthlyOffPool || []
  const brFilter = filterBranch.value.trim().toUpperCase()
  const kw = searchKw.value.trim().toLowerCase()

  const allProfiles = (snap.customerProfiles || []).filter((cp) => {
    const cpContracts = contracts.filter(c => c.cusProfileId === cp.id)
    const cpBookings = bookings.filter(b => b.cusProfileId === cp.id)
    if (brFilter) {
      const hasBrBooking = cpBookings.some(b => (b.branch || '').toUpperCase() === brFilter)
      const hasBrVeh = cpContracts.some((ct) => {
        const v = ct.pairVehicle ? vehMap.get(ct.pairVehicle) : undefined
        return v && (v.branch || '').toUpperCase() === brFilter
      })
      if (!hasBrBooking && !hasBrVeh) return false
    }
    if (kw) {
      const selfHit = [cp.name, cp.code, cp.id, cp.phone || ''].some(s => s.toLowerCase().includes(kw))
      const bkHit = cpBookings.some((b) => {
        const plate = b.vehicleId ? (vehMap.get(b.vehicleId)?.plate || '') : ''
        const dname = b.driverId ? (drvMap.get(b.driverId) || '') : ''
        return [b.bookingNo, b.passenger, plate, dname].some(s => (s || '').toLowerCase().includes(kw))
      })
      if (!selfHit && !bkHit) return false
    }
    return true
  })

  allProfiles.sort((a, b) => {
    const aHasBk = bookings.some(x => x.cusProfileId === a.id) ? 0 : 1
    const bHasBk = bookings.some(x => x.cusProfileId === b.id) ? 0 : 1
    if (aHasBk !== bHasBk) return aHasBk - bHasBk
    const aCorp = (a.type || '').toLowerCase() === 'corp' ? 0 : 1
    const bCorp = (b.type || '').toLowerCase() === 'corp' ? 0 : 1
    if (aCorp !== bCorp) return aCorp - bCorp
    if (b.id.length !== a.id.length) return b.id.length - a.id.length
    return b.id.localeCompare(a.id)
  })

  const total = allProfiles.length
  const startIdx = (page.value - 1) * pageSize.value
  const slice = allProfiles.slice(startIdx, startIdx + pageSize.value)

  const rows: MatrixRowDto[] = slice.map((cp) => {
    const cpContracts = contracts.filter(c => c.cusProfileId === cp.id)
    const primaryCt = cpContracts[0]
    const pairedVeh = primaryCt?.pairVehicle ? vehMap.get(primaryCt.pairVehicle) : undefined
    const pairedDriver = primaryCt?.pairDriver ? (drvMap.get(primaryCt.pairDriver) || '') : ''
    const cpBookings = bookings.filter(
      b => b.cusProfileId === cp.id && (!brFilter || (b.branch || '').toUpperCase() === brFilter)
    )
    const fixedVehIds = new Set(
      cpContracts.filter(c => (c.model || '').toLowerCase() === 'fixed' && c.pairVehicle).map(c => c.pairVehicle!)
    )
    const ctIds = new Set(cpContracts.map(c => c.id))

    const cells: MatrixCell[] = dates.map((day) => {
      const isMoff = moffs.some(
        m => m.date === day && ((m.contractId && ctIds.has(m.contractId)) || (m.vehicleId && fixedVehIds.has(m.vehicleId)))
      )
      const dayTrips: MatrixTripCell[] = cpBookings
        .filter((b) => {
          const bEnd = b.endDate || b.date
          if (day < b.date || day > bEnd) return false
          if ((b.type || '').toLowerCase() === 'fixed' && b.vehicleId) {
            const vOff = moffs.some(m => m.date === day && m.vehicleId === b.vehicleId)
            if (vOff) return false
          }
          return true
        })
        .map(b => ({
          id: b.id,
          bookingNo: b.bookingNo || b.id,
          passenger: b.passenger,
          type: (b.type || 'spot').toLowerCase(),
          status: (b.status || 'confirmed').toLowerCase(),
          colorState: (b.colorState || 'green').toLowerCase(),
          mailSent: Boolean(b.mailSent),
          start: b.start,
          end: b.end,
          driverName: b.driverId ? (drvMap.get(b.driverId) || '') : '',
          vehiclePlate: b.vehicleId ? (vehMap.get(b.vehicleId)?.plate || '') : ''
        }))

      const firstTrip = dayTrips[0]
      const state = firstTrip
        ? (firstTrip.colorState || 'green').toUpperCase()
        : (isMoff ? 'MONTHLY_OFF' : 'EMPTY')

      return {
        date: day,
        state,
        monthlyOff: isMoff,
        trips: dayTrips
      }
    })

    return {
      id: cp.id,
      name: cp.name,
      customer_name: cp.name,
      customerCode: cp.code,
      profileType: (cp.type || '').toLowerCase() === 'corp' ? 'corp' : 'individual',
      rentalModel: (primaryCt?.model || 'spot').toLowerCase(),
      branch: pairedVeh?.branch || cpBookings[0]?.branch || 'HN',
      phone: cp.phone || '',
      pairedPlate: pairedVeh?.plate || '',
      pairedDriver,
      monthTripCount: cpBookings.length,
      cells
    }
  })

  return { dates, rows, total }
}

function tripStepDisplay(step?: string): string {
  switch ((step || '').toUpperCase()) {
    case 'PICKUP':
      return bi('🟣 1. Đang đón', '🟣 1. 迎車中', '🟣 1. En Route')
    case 'ONBOARD':
      return bi('🔵 2. Khách trên xe', '🔵 2. 乗車中', '🔵 2. On Board')
    case 'DONE':
      return bi('✅ 3. Đã hoàn thành', '✅ 3. 運行完了', '✅ 3. Completed')
    default:
      return bi('⏳ Chờ xuất phát', '⏳ 出発待機', '⏳ Waiting')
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
      for (const row of envelope.data.items) {
        overdueKmInputs[row.id] = row.gps_service_km && row.gps_service_km > 0 ? row.gps_service_km : 0
      }
    }
  } finally {
    overdueLoading.value = false
  }
}

async function quickResolveBooking(payload: {
  id: string
  action: 'COMPLETE' | 'NO_SHOW_CANCEL' | 'EXTEND_DATE'
  km?: number
}): Promise<void> {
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
      if (overdueModalOpen.value) {
        await openOverdueModal()
      }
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
    const { status, envelope } = await apiRequest<{
      completed_count: number
      cancelled_no_show_count: number
      total_reconciled: number
    }>('/dispatch/reconcile-overdue', {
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

function matrixCellClass(row: MatrixRowDto, cell: MatrixCell): string {
  if (curView.value === 'mat_veh') {
    if (cell.maint) return '!bg-[#FEE2E2] text-[#991B1B]'
    if ((row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length) return '!bg-[#FEF3C7] text-[#92400E]'
  } else if (curView.value === 'mat_drv') {
    if (cell.leave) return '!bg-[#FFEDD5] text-[#9A3412]'
    if (cell.uncheckin_alert) return '!bg-rose-50 ring-2 ring-inset ring-rose-500'
  }
  if (!cell.trips.length) {
    if (cell.monthlyOff) return '!bg-[#CCFBF1] text-[#0F766E]'
    if (cell.date === filterDate.value) return '!bg-[#EFF6FF]/60'
    return ''
  }
  if (cell.trips.some(x => x.status === 'need_sub' || x.colorState === 'yellow' || x.status === 'pending_corp')) {
    return '!bg-[#FEF9C3]'
  }
  if (cell.trips.some(x => x.colorState === 'keep')) return '!bg-[#F1F5F9]'
  return '!bg-[#DCFCE7]'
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

const sendingMailId = ref<string | null>(null)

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
  }
}

async function deleteDraft(id: string): Promise<void> {
  if (import.meta.client && !window.confirm(msgText('MSG-COM-C01'))) return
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
  }
}

// Modal logic
const modalOpen = ref(false)
const editId = ref<string | null>(null)
const editingBooking = ref<BookingDetailDto | null>(null)
const formErr = ref('')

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

const selectedProfileCache = ref<Record<string, FormProfileOption>>({})
const selectedDriverCache = ref<Record<string, FormDriverOption>>({})
const selectedVehicleCache = ref<Record<string, FormVehicleOption>>({})

const walkInTopOptions = computed<MasterSelectOption[]>(() => [
  {
    value: 'WALKIN',
    label: `👤 ${bi('Khách vãng lai (Không dùng App)', 'ビジター顧客（アプリ未登録）', 'Walk-in Guest (No App)')}`
  }
])

const activeDispatchCusProfileId = computed(() =>
  form.cusSelect.startsWith('PROF:') ? form.cusSelect.slice(5) : ''
)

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
  `${form.date}|${form.endDate || form.date}|${form.start}|${form.end}|${editId.value || ''}`
)

interface DispatchCustomerSelectItemDto {
  value: string
  id: string
  code: string
  name: string
  phone?: string
  type: 'corp' | 'individual'
  primaryUserId: string
}

function mapDispatchCustomerOption(it: DispatchCustomerSelectItemDto): MasterSelectOption {
  const prof: FormProfileOption = {
    id: it.id,
    code: it.code,
    name: it.name,
    type: it.type === 'corp' ? 'corp' : 'individual',
    primaryUserId: it.primaryUserId || ''
  }
  selectedProfileCache.value = {
    ...selectedProfileCache.value,
    [prof.id]: prof
  }
  const isCorp = prof.type === 'corp'
  const typeLabel = isCorp
    ? bi('Doanh nghiệp', '法人', 'Corporate')
    : bi('Cá nhân', '個人', 'Individual')
  return {
    value: `PROF:${prof.id}`,
    label: `${isCorp ? '🏢' : '👤'} ${prof.code} - ${prof.name}`,
    sublabel: [typeLabel, it.phone || ''].filter(Boolean).join(' · '),
    badge: isCorp ? bi('DN', '法人', 'Corp') : undefined,
    badgeTone: 'info',
    meta: {
      id: prof.id,
      code: prof.code,
      name: prof.name,
      type: prof.type,
      primaryUserId: prof.primaryUserId
    }
  }
}

async function fetchDispatchCustomerPage({
  page: p,
  perPage,
  q,
  currentValue
}: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
  const qs = buildQuery({
    kind: 'customer',
    page: p,
    per_page: perPage,
    q,
    ensure_value: currentValue && currentValue !== 'WALKIN' ? currentValue : undefined
  })
  const { status, envelope } = await apiRequest<{
    items: DispatchCustomerSelectItemDto[]
    total: number
    pinned?: DispatchCustomerSelectItemDto | null
  }>(`/dispatch/select-options${qs}`)
  if (status === 200 && envelope.ok && envelope.data) {
    return {
      items: (envelope.data.items || []).map(mapDispatchCustomerOption),
      total: envelope.data.total ?? 0,
      pinned: envelope.data.pinned ? mapDispatchCustomerOption(envelope.data.pinned) : null
    }
  }
  return { items: [], total: 0 }
}

async function resolveDispatchCustomerOption(val: string): Promise<MasterSelectOption | null> {
  if (!val || val === 'WALKIN') return null
  const res = await fetchDispatchCustomerPage({
    page: 1,
    perPage: 1,
    q: '',
    currentValue: val
  })
  if (res.pinned && res.pinned.value === val) return res.pinned
  return res.items.find(o => o.value === val) || null
}

function mapDispatchMemberOption(u: FormMemberOption & { email?: string }): MasterSelectOption {
  const dept = tri(u, 'dept')
  return {
    value: u.id,
    label: `👤 ${u.id} - ${u.name} (${u.phone})`,
    sublabel: [u.companyCode, dept, u.email || ''].filter(Boolean).join(' · '),
    meta: {
      id: u.id,
      name: u.name,
      phone: u.phone,
      companyCode: u.companyCode,
      customerProfileId: u.customerProfileId
    }
  }
}

async function fetchDispatchMemberPage({
  page: p,
  perPage,
  q,
  currentValue
}: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
  const pid = activeDispatchCusProfileId.value
  if (!pid) return { items: [], total: 0 }
  const qs = buildQuery({
    kind: 'member',
    customer_profile_id: pid,
    page: p,
    per_page: perPage,
    q,
    ensure_value: currentValue || undefined
  })
  const { status, envelope } = await apiRequest<{
    items: Array<FormMemberOption & { email?: string }>
    total: number
    pinned?: (FormMemberOption & { email?: string }) | null
  }>(`/dispatch/select-options${qs}`)
  if (status === 200 && envelope.ok && envelope.data) {
    return {
      items: (envelope.data.items || []).map(mapDispatchMemberOption),
      total: envelope.data.total ?? 0,
      pinned: envelope.data.pinned ? mapDispatchMemberOption(envelope.data.pinned) : null
    }
  }
  return { items: [], total: 0 }
}

async function resolveDispatchMemberOption(val: string): Promise<MasterSelectOption | null> {
  if (!val || !activeDispatchCusProfileId.value) return null
  const res = await fetchDispatchMemberPage({
    page: 1,
    perPage: 1,
    q: '',
    currentValue: val
  })
  if (res.pinned && res.pinned.value === val) return res.pinned
  return res.items.find(o => o.value === val) || null
}

function mapDispatchDriverOption(d: FormDriverOption & { phone?: string }): MasterSelectOption {
  selectedDriverCache.value = {
    ...selectedDriverCache.value,
    [d.id]: d
  }
  const langTag = d.langs?.length ? ` (${d.langs.join('/')})` : ''
  const platePart = d.defaultPlate
    ? `🚘 ${d.defaultPlate}`
    : bi('Xe dự phòng', '予備車', 'Spare')
  return {
    value: d.id,
    label: `👤 ${d.id} - ${d.name} [${bi('Bằng', '免許', 'Lic')} ${d.license}]${langTag}`,
    sublabel: [d.phone || '', platePart, d.branch, d.hasConflict && d.conflictReason ? d.conflictReason : ''].filter(Boolean).join(' · '),
    badge: d.hasConflict ? `⛔ ${bi('Trùng lịch / Nghỉ', '予定重複・休暇', 'Busy')}` : undefined,
    badgeTone: d.hasConflict ? 'danger' : undefined,
    disabled: d.hasConflict && form.driverId !== d.id,
    meta: {
      id: d.id,
      name: d.name,
      license: d.license,
      defaultVeh: d.defaultVeh,
      defaultPlate: d.defaultPlate,
      hasConflict: d.hasConflict,
      conflictReason: d.conflictReason || ''
    }
  }
}

async function fetchDispatchDriverPage({
  page: p,
  perPage,
  q,
  currentValue
}: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
  const qs = buildQuery({
    kind: 'driver',
    page: p,
    per_page: perPage,
    q,
    start_date: form.date || TODAY,
    end_date: form.endDate || form.date || TODAY,
    start_time: form.start || '08:00',
    end_time: form.end || '17:00',
    exclude_booking_id: editId.value || undefined,
    include_driver_id: form.driverId || undefined,
    ensure_value: currentValue || undefined
  })
  const { status, envelope } = await apiRequest<{
    items: Array<FormDriverOption & { phone?: string }>
    total: number
    pinned?: (FormDriverOption & { phone?: string }) | null
  }>(`/dispatch/select-options${qs}`)
  if (status === 200 && envelope.ok && envelope.data) {
    return {
      items: (envelope.data.items || []).map(mapDispatchDriverOption),
      total: envelope.data.total ?? 0,
      pinned: envelope.data.pinned ? mapDispatchDriverOption(envelope.data.pinned) : null
    }
  }
  return { items: [], total: 0 }
}

async function resolveDispatchDriverOption(val: string): Promise<MasterSelectOption | null> {
  if (!val) return null
  const res = await fetchDispatchDriverPage({
    page: 1,
    perPage: 1,
    q: '',
    currentValue: val
  })
  if (res.pinned && res.pinned.value === val) return res.pinned
  return res.items.find(o => o.value === val) || null
}

function mapDispatchVehicleOption(v: FormVehicleOption): MasterSelectOption {
  selectedVehicleCache.value = {
    ...selectedVehicleCache.value,
    [v.id]: v
  }
  let badge: string | undefined
  let badgeTone: MasterSelectOption['badgeTone']
  if (v.inspectionStatus === 'DUE') {
    badge = `🚨 ${bi('Đến/Quá hạn ĐK', '車検期限切れ', 'Inspection Due')}`
    badgeTone = 'danger'
  } else if (v.hasConflict) {
    badge = `⛔ ${bi('Trùng lịch / Bảo dưỡng', '予定重複・整備中', 'Busy / Maint')}`
    badgeTone = 'danger'
  } else if (v.inspectionStatus === 'EXPIRING_SOON') {
    const dl = v.inspectionDaysLeft ?? 0
    badge = `⚠️ ${bi(`ĐK còn ${dl}d`, `車検残${dl}日`, `Insp ${dl}d`)}`
    badgeTone = 'warn'
  } else if (v.hasMonthlyOff) {
    badge = `🏖️ ${bi('Khách nghỉ tháng', '月極不使用', 'Monthly Off')}`
    badgeTone = 'teal'
  }
  const inspNote = v.inspectionExpiryDate && (v.inspectionStatus === 'DUE' || v.inspectionStatus === 'EXPIRING_SOON')
    ? bi(`Hạn ĐK: ${v.inspectionExpiryDate}`, `車検: ${v.inspectionExpiryDate}`, `Insp: ${v.inspectionExpiryDate}`)
    : ''
  return {
    value: v.id,
    label: `🚘 ${v.plate} - ${v.model} (${v.seats}c · ≥${v.minLicense})`,
    sublabel: [v.id, v.branch, inspNote, v.hasConflict && v.conflictReason ? v.conflictReason : ''].filter(Boolean).join(' · '),
    badge,
    badgeTone,
    meta: {
      id: v.id,
      plate: v.plate,
      model: v.model,
      seats: v.seats,
      minLicense: v.minLicense,
      branch: v.branch,
      inspectionExpiryDate: v.inspectionExpiryDate || '',
      inspectionStatus: v.inspectionStatus || 'VALID',
      hasMonthlyOff: v.hasMonthlyOff,
      hasConflict: v.hasConflict,
      conflictReason: v.conflictReason || ''
    }
  }
}

async function fetchDispatchVehiclePage({
  page: p,
  perPage,
  q,
  currentValue
}: MasterSelectFetchParams): Promise<MasterSelectPageResult> {
  const qs = buildQuery({
    kind: 'vehicle',
    page: p,
    per_page: perPage,
    q,
    start_date: form.date || TODAY,
    end_date: form.endDate || form.date || TODAY,
    start_time: form.start || '08:00',
    end_time: form.end || '17:00',
    exclude_booking_id: editId.value || undefined,
    include_vehicle_id: form.vehicleId || undefined,
    ensure_value: currentValue || undefined
  })
  const { status, envelope } = await apiRequest<{
    items: FormVehicleOption[]
    total: number
    pinned?: FormVehicleOption | null
  }>(`/dispatch/select-options${qs}`)
  if (status === 200 && envelope.ok && envelope.data) {
    return {
      items: (envelope.data.items || []).map(mapDispatchVehicleOption),
      total: envelope.data.total ?? 0,
      pinned: envelope.data.pinned ? mapDispatchVehicleOption(envelope.data.pinned) : null
    }
  }
  return { items: [], total: 0 }
}

async function resolveDispatchVehicleOption(val: string): Promise<MasterSelectOption | null> {
  if (!val) return null
  const res = await fetchDispatchVehiclePage({
    page: 1,
    perPage: 1,
    q: '',
    currentValue: val
  })
  if (res.pinned && res.pinned.value === val) return res.pinned
  return res.items.find(o => o.value === val) || null
}

const passengerConflictMsg = computed<string>(() => {
  const pc = formOptions.passenger_conflict
  if (!pc) return ''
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
      exclude_booking_id: editId.value || undefined,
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
      for (const p of [...envelope.data.corp_profiles, ...envelope.data.ind_profiles]) {
        nextProfCache[p.id] = p
      }
      selectedProfileCache.value = nextProfCache

      const nextDrvCache = { ...selectedDriverCache.value }
      for (const d of envelope.data.available_drivers) {
        nextDrvCache[d.id] = d
      }
      selectedDriverCache.value = nextDrvCache

      const nextVehCache = { ...selectedVehicleCache.value }
      for (const v of envelope.data.available_vehicles) {
        nextVehCache[v.id] = v
      }
      selectedVehicleCache.value = nextVehCache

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

type DispField = 'passenger' | 'guestPhone' | 'guestEmail' | 'date' | 'endDate' | 'start' | 'end' | 'driverId' | 'vehicleId' | 'cashAmount' | 'route' | 'mapsUrl'
const draftSaveMode = ref(false)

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
  if (!isDraft && dObj?.hasConflict) {
    drvConflictErr = dObj.conflictReason || msgText('MSG-WEB-E01')
  }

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
          : (gPhone && !/^[0-9]{9,11}$/.test(cleanGPhone)
              ? msgText('MSG-COM-E04')
              : passengerConflictMsg.value))
      : '',
    guestEmail: isWalkIn && gEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(gEmail)
      ? msgText('MSG-COM-E03')
      : '',
    date: !isDraft && !date
      ? msgText('MSG-COM-E02', ['Ngày đón', '乗車日', 'Pickup Date'])
      : '',
    endDate: date && endDate && endDate < date
      ? bi('Ngày kết thúc phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
      : '',
    start: !isDraft && !form.start
      ? msgText('MSG-COM-E02', ['Giờ đón', '開始時刻', 'Pickup Time'])
      : '',
    end: (!form.end || (form.start && form.end <= form.start))
      ? bi('Giờ kết thúc phải lớn hơn giờ đón.', '終了時刻は開始時刻より後にしてください。', 'End time must be after pickup time.')
      : '',
    driverId: !isDraft && !form.driverId
      ? msgText('MSG-COM-E02', ['Tài xế', '運転手', 'Driver'])
      : drvConflictErr,
    vehicleId: !isDraft && !form.vehicleId
      ? msgText('MSG-COM-E02', ['Xe sử dụng', '車両', 'Vehicle'])
      : vehConflictErr,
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
  touch(field)
  if (field === 'date' || field === 'start') touch(field === 'date' ? 'endDate' : 'end')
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
    if (optName) {
      form.passenger = optName
    } else if (u) {
      form.passenger = u.name
    }
  }
  touch('passenger')
  scheduleFormOptionsReload()
}

function onFormDriverMasterChange(val: string, opt: MasterSelectOption | null): void {
  if (val) {
    const metaDefVeh = typeof opt?.meta?.defaultVeh === 'string' ? opt.meta.defaultVeh : ''
    const d = selectedDriverCache.value[val] || formOptions.available_drivers.find(x => x.id === val)
    const defVeh = metaDefVeh || d?.defaultVeh || ''
    if (defVeh) {
      form.vehicleId = defVeh
    }
  }
  touch('driverId')
  touch('vehicleId')
}

function onFormVehicleMasterChange(): void {
  touch('vehicleId')
}

const modalLoading = ref(false)
const savingDispatch = ref(false)

async function openModal(id: string | null): Promise<void> {
  resetValidation()
  draftSaveMode.value = false
  formErr.value = ''
  editId.value = id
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
      const defDate = filterDate.value || TODAY
      form.date = defDate
      form.endDate = defDate
      form.start = '08:00'
      form.end = '17:00'
      form.driverId = ''
      form.vehicleId = ''
      await loadFormOptions()

      const firstCorp = formOptions.corp_profiles[0]
      form.cusSelect = firstCorp ? `PROF:${firstCorp.id}` : 'WALKIN'
      form.userId = ''
      form.lockedContract = false
      form.contractRoLabel = ''
      form.canSaveDraft = true
      form.passenger = ''
      form.colorState = 'green'
      form.paymentType = 'invoice'
      form.cashAmount = ''
      form.route = ''
      form.mapsUrl = ''
      form.guestPhone = ''
      form.guestEmail = ''
      form.guestLang = 'vi'
    }
  } catch {
    modalOpen.value = false
  } finally {
    modalLoading.value = false
  }
}

async function dispatchFromAvailRange(
  vehId: string,
  drvId: string,
  startDate: string,
  endDate: string,
  startHhMm: string,
  endHhMm: string
): Promise<void> {
  await openModal(null)
  form.date = startDate || availFrom.value || TODAY
  form.endDate = endDate || form.date
  form.start = startHhMm || availStart.value || '08:00'
  form.end = endHhMm || availEnd.value || '17:00'
  form.driverId = drvId
  form.vehicleId = vehId
  await loadFormOptions()
}

async function dispatchFromAvailAt(
  vehId: string,
  drvId: string,
  targetDate: string,
  startHhMm: string,
  endHhMm: string
): Promise<void> {
  await dispatchFromAvailRange(vehId, drvId, targetDate, targetDate, startHhMm, endHhMm)
}

function cleanTel(raw: string): string {
  return String(raw || '').replace(/[^\d+]/g, '')
}

function availDriverCellClass(cell: AvailDriverCellDto): string {
  if (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE') {
    return '!bg-emerald-50 hover:!bg-emerald-100/80'
  }
  if (cell.state === 'FREE_SLOT') {
    return '!bg-teal-50/70 hover:!bg-teal-100/70'
  }
  if (cell.state === 'LEAVE') {
    return '!bg-orange-50/80'
  }
  return '!bg-slate-100/80'
}

function openAvailDriverInspect(drv: AvailDriverRowDto, cell: AvailDriverCellDto | null): void {
  revealedDriverPhones[drv.id] = true
  inspectedAvailDrv.value = {
    driver: drv,
    cell,
    selectedDate: cell?.date || availFrom.value || TODAY
  }
}

async function copyDriverPhone(phone: string): Promise<void> {
  if (!import.meta.client || !navigator.clipboard) return
  try {
    await navigator.clipboard.writeText(phone)
    toast(
      bi(`📋 Đã copy SĐT nhân viên: ${phone}`, `📋 電話番号をコピーしました: ${phone}`, `📋 Copied employee phone: ${phone}`),
      'Success'
    )
  } catch {
    // ignore
  }
}

function formatCheckinDistanceBadge(distM?: number | null): string {
  const d = Math.max(0, Math.round(Number(distM) || 0))
  if (d <= 300) {
    return bi(`✅ Cạnh xe (${d}m)`, `✅ 車両付近 (${d}m)`, `✅ Near Car (${d}m)`)
  }
  if (d <= 500) {
    return bi(`🟡 Gần xe (${d}m)`, `🟡 車庫圏内 (${d}m)`, `🟡 Within ${d}m`)
  }
  const kmLabel = d >= 1000 ? `${(d / 1000).toFixed(1)} km` : `${d}m`
  return bi(`⚠️ Cách xe ${kmLabel}`, `⚠️ 車両から ${kmLabel}`, `⚠️ ${kmLabel} away`)
}

function checkinDistanceBadgeClass(distM?: number | null): string {
  const d = Math.max(0, Math.round(Number(distM) || 0))
  if (d <= 300) return 'bg-emerald-50 text-emerald-800 border-emerald-300'
  if (d <= 500) return 'bg-amber-50 text-amber-800 border-amber-300'
  return 'bg-rose-50 text-rose-800 border-rose-300'
}

function calendarColorDotClass(tag?: string): string {
  switch ((tag || '').toUpperCase()) {
    case 'EMERALD':
      return 'bg-emerald-500'
    case 'AMBER':
      return 'bg-amber-500'
    case 'VIOLET':
      return 'bg-violet-500'
    case 'ROSE':
      return 'bg-rose-500'
    default:
      return 'bg-blue-600'
  }
}

async function dispatchFromCustomerCalendar(cal: CustomerCalendarPlanDto): Promise<void> {
  await openModal(null)
  form.date = cal.schedule_date || TODAY
  form.endDate = cal.schedule_date || TODAY
  form.start = cal.start_time || '08:00'
  form.end = cal.end_time || '17:00'
  form.cusSelect = cal.customer_profile_id ? `PROF:${cal.customer_profile_id}` : 'WALKIN'
  form.userId = cal.owner_account_id || ''
  form.passenger = cal.passenger_name || cal.title || ''
  form.guestPhone = cal.passenger_phone || ''
  form.driverId = cal.assigned_driver_id || ''
  form.vehicleId = cal.assigned_vehicle_id || ''
  form.route = cal.route_text || cal.title || ''
  form.mapsUrl = cal.maps_url || ''
  await loadFormOptions()
}

async function dispatchFromAvailDriverModal(): Promise<void> {
  const ctx = inspectedAvailDrv.value
  if (!ctx) return
  const targetDate = ctx.selectedDate || availDrvFrom.value || TODAY
  const drvId = ctx.driver.driver_id
  const vehId = ctx.driver.default_vehicle_id || ''
  inspectedAvailDrv.value = null
  await openModal(null)
  form.date = targetDate
  form.endDate = targetDate
  form.start = availStart.value || '08:00'
  form.end = availEnd.value || '17:00'
  form.driverId = drvId
  form.vehicleId = vehId
  await loadFormOptions()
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
  try {
    markLocalSyncActivity()
    const path = editId.value ? `/bookings/${encodeURIComponent(editId.value)}` : '/bookings'
    const method = editId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest(path, {
      method,
      body: {
        branch_id: vObj ? vObj.branch : (existing?.branch || filterBranch.value || 'HN'),
        contract_id: contractId || undefined,
        customer_profile_id: cusProfileId || undefined,
        requester_account_id: userId || undefined,
        rental_type: lockedContract && existing ? existing.type.toUpperCase() : (isWalkIn ? 'WALKIN' : 'SPOT'),
        is_walk_in: isWalkIn,
        passenger_name: form.passenger.trim() || 'Khách đặt xe',
        guest_phone: isWalkIn ? (form.guestPhone.trim() || undefined) : undefined,
        guest_email: isWalkIn ? (form.guestEmail.trim() || undefined) : undefined,
        guest_lang: isWalkIn ? form.guestLang : undefined,
        start_date: form.date || TODAY,
        end_date: form.endDate || form.date || TODAY,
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
        maps_url:
          form.mapsUrl.trim() ||
          buildMultiStopGoogleMapsUrl(parseMultiStopRoute(form.route).stops)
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
    if (isDraft) {
      switchView('draft')
      toast('MSG-WEB-S06', 'Success')
    } else {
      if (curView.value === 'draft') {
        switchView('day')
      } else {
        await loadActiveView()
      }
      toast('MSG-WEB-S01', 'Success')
    }
  } catch {
    formErr.value = msgText('MSG-COM-E01')
  } finally {
    savingDispatch.value = false
  }
}
</script>
