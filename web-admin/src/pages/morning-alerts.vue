<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_morning_alerts_title">
          {{ bi('🚨 Cảnh báo Buổi sáng · Tài xế chưa xuất phát', '🚨 朝未出発アラート · 運転手運行確認', '🚨 Morning Driver No-Show & Unmoved Vehicle Alerts') }}
        </h1>
        <p class="text-[12.5px] text-slate-600 font-medium mt-0.5">
          {{ bi(
            '🕛 00:00 tự động quét khoảng cách & thời gian từ xe đến điểm hẹn gần nhất ➔ ⏰ Từ 05:00 kiểm tra mỗi 15 phút ➔ 📞 Operator đọc thông báo & gọi điện kiểm tra lái xe tránh ngủ quên.',
            '🕛 毎日0:00に車両から最初の迎車地点までの距離・所要時間を計測 ➔ ⏰ 5:00から15分毎に監視 ➔ 📞 変化がない場合オペレーターへ通知し、電話確認を行います。',
            '🕛 Daily 00:00 baseline scan of distance & ETA to first pickup ➔ ⏰ Checked every 15 mins from 05:00 AM ➔ 📞 Operator reads alert & calls driver to prevent oversleeping.'
          ) }}
        </p>
      </div>
      <div class="spacer" />
      <button
        v-if="summary.unread_count > 0"
        type="button"
        class="btn !bg-white !border-emerald-300 !text-emerald-800"
        data-testid="btn_morning_mark_all_read"
        :disabled="markingAllRead"
        @click="markAllAlertsRead"
      >
        <CheckCheck class="w-4 h-4 shrink-0" />
        <span>{{ bi(`Đánh dấu Đã đọc tất cả (${summary.unread_count})`, `すべて既読 (${summary.unread_count})`, `Mark All Read (${summary.unread_count})`) }}</span>
      </button>
      <button
        type="button"
        class="btn"
        :class="isSnoozed ? '!bg-amber-100 !border-amber-300 !text-amber-900' : ''"
        data-testid="btn_morning_toggle_snooze"
        @click="togglePopupSnooze"
      >
        <BellOff v-if="!isSnoozed" class="w-4 h-4 shrink-0" />
        <BellRing v-else class="w-4 h-4 shrink-0" />
        <span>
          {{ isSnoozed
            ? bi('Đang tạm ẩn popup (Bật lại)', 'ポップアップ停止中（再開）', 'Popups Snoozed (Resume)')
            : bi('Tạm ẩn popup 30p', 'ポップアップ30分停止', 'Snooze Popups 30m') }}
        </span>
      </button>
      <NuxtLink to="/dispatch" class="btn">
        <CalendarClock class="w-4 h-4 shrink-0" />
        <span>{{ bi('Lịch điều phối', '配車表へ', 'Dispatch Board') }}</span>
      </NuxtLink>
      <button
        type="button"
        class="btn btn-primary"
        data-testid="btn_run_morning_scan"
        :disabled="runningScan"
        @click="runManualScan"
      >
        <Loader2 v-if="runningScan" class="w-4 h-4 animate-spin shrink-0" />
        <Radar v-else class="w-4 h-4 shrink-0" />
        <span>
          {{ runningScan
            ? bi('Đang quét vị trí...', 'スキャン中...', 'Scanning GPS...')
            : bi('Quét kiểm tra ngay (0h & 15p)', '今すぐ位置・15分判定を実行', 'Run 00h & 15m Check Now') }}
        </span>
      </button>
    </div>

    <!-- 4 Compact Summary KPI Cards -->
    <div class="nr-stat-grid cols-4 mb-3.5" data-testid="grid_morning_alert_kpis">
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-sky clickable"
        :class="{ 'is-active': activeTab === 'baselines' }"
        @click="activeTab = 'baselines'"
        @keydown.enter.prevent="activeTab = 'baselines'"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Xe quét gốc lúc 00:00', '0:00 初期計測車両数', '00:00 Scanned Vehicles') }}</div>
          <span class="nr-stat-icon bg-sky-50 text-sky-700 border-sky-200">
            <Clock class="w-3.5 h-3.5" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-slate-900" data-testid="kpi_baseline_total">{{ summary.baseline_total }}</span>
            <span class="nr-stat-unit">{{ bi('xe xếp lịch', '台', 'vehicles') }}</span>
          </div>
          <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
            {{ summary.moved_on_time_count }} {{ bi('đã đi', '出発済', 'moved') }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="text-slate-600">
              {{ bi('Ngày kiểm tra:', '対象日:', 'Date:') }} <b>{{ filterDate }}</b>
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-rose clickable"
        :class="{ 'is-active': activeTab === 'alerts' && filterStatus === 'all' }"
        @click="activeTab = 'alerts'; filterStatus = 'all'; loadData()"
        @keydown.enter.prevent="activeTab = 'alerts'; filterStatus = 'all'; loadData()"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Cảnh báo xe chưa đổi ETA', '到着時間未変化アラート', 'Unchanged ETA Alerts') }}</div>
          <span
            class="nr-stat-icon"
            :class="summary.alert_total > 0 ? 'bg-rose-50 text-rose-600 border-rose-200' : 'bg-slate-50 text-slate-500 border-slate-200'"
          >
            <BellRing class="w-3.5 h-3.5" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="summary.alert_total > 0 ? 'text-rose-600' : 'text-slate-800'"
              data-testid="kpi_morning_alert_total"
            >{{ summary.alert_total }}</span>
            <span class="nr-stat-unit">{{ bi('thông báo', '件', 'alerts') }}</span>
          </div>
          <span class="nr-stat-pill bg-rose-50 text-rose-700 border-rose-200">
            05:00 · 15p/lần
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="text-rose-700 font-semibold">
              {{ bi('Xe đứng yên từ 00:00', '0:00から位置・ETA変化なし', 'ETA unchanged since 00:00') }}
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-amber clickable"
        :class="{ 'is-active': activeTab === 'alerts' && (filterStatus === 'unread' || filterStatus === 'pending_call') }"
        @click="activeTab = 'alerts'; filterStatus = 'pending_call'; loadData()"
        @keydown.enter.prevent="activeTab = 'alerts'; filterStatus = 'pending_call'; loadData()"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Chờ Operator đọc & gọi TX', '未読・電話確認待ち', 'Unread / Awaiting Call') }}</div>
          <span
            class="nr-stat-icon"
            :class="summary.pending_call_count > 0 ? 'bg-amber-100 text-amber-700 border-amber-300' : 'bg-slate-50 text-slate-500 border-slate-200'"
          >
            <PhoneCall class="w-3.5 h-3.5" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="summary.pending_call_count > 0 ? 'text-amber-700' : 'text-slate-800'"
              data-testid="kpi_pending_call_count"
            >{{ summary.pending_call_count }}</span>
            <span class="nr-stat-unit">{{ bi('cần gọi', '件要架電', 'need call') }}</span>
          </div>
          <span
            class="nr-stat-pill"
            :class="summary.unread_count > 0 ? 'bg-rose-100 text-rose-800 border-rose-300' : 'bg-slate-100 text-slate-600 border-slate-200'"
          >
            {{ summary.unread_count }} {{ bi('chưa đọc', '未読', 'unread') }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="text-amber-800 font-semibold">
              {{ bi('Đọc xong gọi ngay cho lái xe', '既読後に運転手へ架電確認', 'Read & call driver immediately') }}
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-emerald clickable"
        :class="{ 'is-active': activeTab === 'alerts' && filterStatus === 'resolved' }"
        @click="activeTab = 'alerts'; filterStatus = 'resolved'; loadData()"
        @keydown.enter.prevent="activeTab = 'alerts'; filterStatus = 'resolved'; loadData()"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Đã gọi điện & Xác minh', '架電確認・対応済み', 'Called & Verified') }}</div>
          <span class="nr-stat-icon bg-emerald-50 text-emerald-600 border-emerald-200">
            <CheckCircle2 class="w-3.5 h-3.5" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-emerald-700" data-testid="kpi_called_confirmed">
              {{ summary.called_confirmed_count + summary.need_sub_count }}
            </span>
            <span class="nr-stat-unit">{{ bi('đã xử lý', '件完了', 'resolved') }}</span>
          </div>
          <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
            {{ summary.called_confirmed_count }} {{ bi('TX đi', '出発確認', 'OK') }} · {{ summary.need_sub_count }} BU
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="text-emerald-700 font-semibold">
              {{ bi('Ngăn chặn ngủ quên trễ giờ đón', '寝坊・遅刻リスクを防止', 'Oversleeping prevented') }}
            </span>
          </div>
        </div>
      </div>
    </div>

    <div class="card">
      <!-- Sub-tabs: Operator Alerts vs 00:00 Baseline Scan Table -->
      <div class="tabs bg-[#F8FAFC] px-3" data-testid="tabs_morning_alerts">
        <button
          type="button"
          data-testid="tab_morning_operator_alerts"
          :class="{ active: activeTab === 'alerts' }"
          @click="activeTab = 'alerts'"
        >
          🚨 {{ bi('Thông báo Cảnh báo gửi Operator', 'オペレーター向け未出発アラート', 'Operator No-Show Alerts') }} ({{ summary.alert_total }})
        </button>
        <button
          type="button"
          data-testid="tab_morning_00h_baselines"
          :class="{ active: activeTab === 'baselines' }"
          @click="activeTab = 'baselines'"
        >
          🕛 {{ bi('Bảng Quét Vị trí Xe lúc 00:00', '0:00 車両位置・所要時間スキャン一覧', '00:00 Vehicle Distance & ETA Scan') }} ({{ summary.baseline_total }})
        </button>
      </div>

      <!-- Filter Bar by Date, Branch, Status, Keyword -->
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[320px]">
          <label>{{ bi('Xem thông báo theo ngày', '通知確認日（日付別）', 'Filter Alerts by Date') }}</label>
          <div class="flex items-center gap-1.5">
            <div class="flex-1 min-w-0">
              <NoriDatePicker
                v-model="filterDate"
                test-id="inp_morning_alert_date"
                @change="loadData()"
              />
            </div>
            <button
              type="button"
              data-testid="btn_morning_yesterday"
              class="btn btn-sm shrink-0 !px-2"
              :class="filterDate === yesterdayIso ? '!bg-blue-50 !border-blue-300 !text-blue-700' : '!bg-white'"
              @click="filterDate = yesterdayIso; loadData()"
            >
              <ChevronLeft class="w-3.5 h-3.5 shrink-0" />
              <span>{{ bi('Hôm qua', '昨日', 'Yesterday') }}</span>
            </button>
            <button
              type="button"
              data-testid="btn_morning_today"
              class="btn btn-sm shrink-0 !px-2.5"
              :class="filterDate === TODAY ? '!bg-blue-50 !border-blue-300 !text-blue-700' : '!bg-white'"
              @click="filterDate = TODAY; loadData()"
            >
              <Calendar class="w-3.5 h-3.5 shrink-0" />
              <span>{{ bi('Hôm nay', '本日', 'Today') }}</span>
            </button>
          </div>
        </div>

        <div class="field w-[230px]">
          <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch') }}</label>
          <NoriMasterSelect
            v-model="filterBranch"
            :fetch-page="branchLoader.fetchPage"
            :resolve-selected="branchLoader.resolveSelected"
            :placeholder="bi('Tất cả chi nhánh', '全拠点', 'All Branches')"
            test-id="sel_morning_branch"
            @change="loadData()"
          />
        </div>

        <div v-if="activeTab === 'alerts'" class="field w-[220px]">
          <label>{{ bi('Trạng thái Operator xử lý', '対応ステータス', 'Operator Status') }}</label>
          <select
            v-model="filterStatus"
            class="input"
            data-testid="sel_morning_alert_status"
            @change="loadData()"
          >
            <option value="all">{{ bi('Tất cả cảnh báo', 'すべて表示', 'All Alerts') }}</option>
            <option value="unread">{{ bi('🔴 Chưa đọc', '🔴 未読のみ', '🔴 Unread Only') }}</option>
            <option value="pending_call">{{ bi('📞 Chờ gọi kiểm tra lái xe', '📞 架電確認待ち', '📞 Awaiting Driver Call') }}</option>
            <option value="resolved">{{ bi('✅ Đã gọi & xử lý xong', '✅ 架電・対応済み', '✅ Called & Resolved') }}</option>
          </select>
        </div>

        <div class="field flex-1 min-w-[240px]">
          <label>{{ bi('Tìm kiếm nhanh', '検索', 'Search') }}</label>
          <input
            v-model="searchKw"
            type="search"
            class="input"
            data-testid="inp_morning_alert_search"
            :placeholder="bi('Tên tài xế, SĐT, biển số xe, mã booking, điểm hẹn...', '運転手名・電話番号・車両番号・予約番号・迎車場所...', 'Driver name, phone, plate, booking ID, pickup...')"
            @input="onSearchInput"
          >
        </div>
      </div>

      <!-- TAB 1: OPERATOR ALERTS CARDS -->
      <div v-if="activeTab === 'alerts'" class="p-4 space-y-3.5" data-testid="list_morning_alerts">
        <div
          v-if="!loading && !alerts.length"
          class="p-8 rounded-xl border border-emerald-200 bg-emerald-50/70 text-center space-y-1.5"
        >
          <div class="text-[15px] font-extrabold text-emerald-900">
            ✅ {{ bi(
              `Không có cảnh báo tài xế chậm xuất phát nào trong ngày ${filterDate}`,
              `${filterDate} の未出発アラートはありません`,
              `No unmoved vehicle / driver no-show alerts on ${filterDate}`
            ) }}
          </div>
          <div class="text-[12.5px] text-emerald-700">
            {{ bi(
              'Tất cả xe có lịch buổi sáng đều đã thay đổi vị trí / thời gian di chuyển đúng tiến độ hoặc không phát sinh cảnh báo.',
              'すべての朝便車両が予定通り出発・移動しています。',
              'All morning scheduled vehicles have moved on schedule.'
            ) }}
          </div>
        </div>

        <div
          v-for="al in alerts"
          :key="al.id"
          :id="`morning-alert-${al.id}`"
          :data-testid="`card_morning_alert_${al.id}`"
          class="rounded-xl border p-4 transition-all shadow-xs space-y-3"
          :class="[
            alertCardClass(al),
            focusedAlertId === al.id ? 'ring-2 ring-blue-600 !border-blue-500' : ''
          ]"
        >
          <!-- Card Header Strip -->
          <div class="flex flex-wrap items-center justify-between gap-2 pb-2.5 border-b border-slate-200/80">
            <div class="flex flex-wrap items-center gap-2">
              <span
                v-if="!al.is_read"
                class="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-rose-600 text-white text-[11.5px] font-extrabold animate-pulse"
              >
                🔴 {{ bi('THÔNG BÁO MỚI · CHƯA ĐỌC', '新着アラート・未読', 'NEW UNREAD ALERT') }}
              </span>
              <span
                v-else
                class="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-slate-100 text-slate-700 border border-slate-300 text-[11.5px] font-bold"
              >
                ✓ {{ bi(`Đã đọc lúc ${formatShortTs(al.read_at)} (${al.read_by_name || 'Operator'})`, `既読 ${formatShortTs(al.read_at)}`, `Read ${formatShortTs(al.read_at)}`) }}
              </span>

              <span
                class="badge"
                :class="al.severity === 'CRITICAL' ? 'danger' : 'warn'"
              >
                {{ al.severity === 'CRITICAL'
                  ? bi('🚨 Khẩn cấp · Nguy cơ trễ giờ hẹn', '🚨 緊急・遅刻リスク高', '🚨 Critical · Late Risk')
                  : bi('⚠️ Cảnh báo xe chưa di chuyển', '⚠️ 車両未移動', '⚠️ Vehicle Unmoved') }}
              </span>

              <span class="badge info">#{{ al.booking_no }}</span>
              <span class="badge">{{ al.branch }}</span>
            </div>

            <div class="flex flex-wrap items-center gap-2 text-[12px] font-bold">
              <span class="px-2.5 py-1 rounded-lg bg-amber-100/80 text-amber-950 border border-amber-300">
                ⏰ {{ bi(
                  `Check 15p: từ ${al.first_triggered_slot} → ${al.last_check_slot} (${al.check_count} lần)`,
                  `15分監視: ${al.first_triggered_slot} → ${al.last_check_slot} (${al.check_count}回)`,
                  `15m Checks: ${al.first_triggered_slot} → ${al.last_check_slot} (${al.check_count}x)`
                ) }}
              </span>
              <span class="px-2.5 py-1 rounded-lg bg-blue-600 text-white font-extrabold">
                🕐 {{ bi(`Giờ hẹn đầu tiên: ${al.pickup_time}`, `初回迎車時刻: ${al.pickup_time}`, `First Pickup: ${al.pickup_time}`) }}
              </span>
            </div>
          </div>

          <!-- 3-Column Operational Detail Grid -->
          <div class="grid grid-cols-1 lg:grid-cols-3 gap-3">
            <!-- Column 1: Driver, Check-in Status & Phone -->
            <div class="p-3 rounded-xl bg-white border border-slate-200 space-y-2">
              <div class="text-[11px] font-extrabold uppercase tracking-wide text-slate-500">
                1. {{ bi('Lái xe & Trạng thái Check-in App', '担当運転手・アプリ出勤状況', 'Assigned Driver & App Check-In') }}
              </div>
              <div class="flex flex-wrap items-center justify-between gap-2">
                <div class="font-extrabold text-[15px] text-slate-900">
                  👤 {{ al.driver_name || bi('Chưa gán tài xế', '未割当', 'Unassigned') }}
                </div>
                <span class="badge info">🚘 {{ al.plate_no }}</span>
              </div>

              <div>
                <span
                  v-if="!al.driver_checked_in"
                  class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-rose-100 text-rose-800 border border-rose-300 text-[12px] font-extrabold"
                >
                  🚨 {{ bi('CHƯA CHECK-IN TRÊN APP TÀI XẾ', 'アプリ未チェックイン', 'NOT CHECKED IN ON APP') }}
                </span>
                <span
                  v-else
                  class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-emerald-100 text-emerald-800 border border-emerald-300 text-[12px] font-bold"
                >
                  ✅ {{ bi(`Đã Check-in lúc ${al.driver_checkin_time}`, `${al.driver_checkin_time} チェックイン済`, `Checked in at ${al.driver_checkin_time}`) }}
                </span>
              </div>

              <div class="pt-1 flex items-center justify-between gap-2">
                <div class="text-[13.5px] font-extrabold text-blue-800">
                  📞 {{ al.driver_phone || '—' }}
                </div>
                <button
                  v-if="al.driver_phone"
                  type="button"
                  class="btn btn-sm !h-7 !text-[11.5px]"
                  @click="copyPhone(al.driver_phone)"
                >
                  <Copy class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Copy SĐT', '番号コピー', 'Copy') }}</span>
                </button>
              </div>
            </div>

            <!-- Column 2: Nearest / First Appointment Info -->
            <div class="p-3 rounded-xl bg-white border border-slate-200 space-y-1.5">
              <div class="text-[11px] font-extrabold uppercase tracking-wide text-slate-500">
                2. {{ bi('Điểm hẹn đầu tiên cần đón', '最初の迎車地点・乗客', 'First Appointment & Passenger') }}
              </div>
              <div class="font-bold text-[13.5px] text-slate-900">
                🧑‍💼 {{ al.passenger_name }}
                <span v-if="al.customer_name" class="text-[12px] font-semibold text-slate-500">· {{ al.customer_name }}</span>
              </div>
              <div class="text-[12.5px] text-slate-700 leading-snug">
                📍 <b>{{ bi('Điểm hẹn:', '迎車場所:', 'Pickup:') }}</b> {{ al.pickup_address }}
              </div>
              <div class="pt-1">
                <a
                  :href="buildDirectionsUrl(al)"
                  target="_blank"
                  rel="noopener noreferrer"
                  class="inline-flex items-center gap-1 text-[12px] font-bold text-blue-700 hover:underline"
                >
                  🗺️ {{ bi('Mở lộ trình từ vị trí xe tới điểm hẹn ↗', '車両位置から迎車地点へのルートを見る ↗', 'Open route from vehicle to pickup ↗') }}
                </a>
              </div>
            </div>

            <!-- Column 3: 00:00 Baseline vs 05:00+ 15-Min Check Comparison -->
            <div class="p-3 rounded-xl bg-rose-50/70 border border-rose-200 space-y-1.5">
              <div class="text-[11px] font-extrabold uppercase tracking-wide text-rose-800">
                3. {{ bi('Đối chiếu Quét 00:00 vs Kiểm tra 15 phút', '0:00計測値 vs 現在の距離・到着時間', '00:00 Baseline vs Latest 15m Check') }}
              </div>
              <div class="grid grid-cols-2 gap-2 text-[12px]">
                <div class="p-2 rounded-lg bg-white border border-slate-200">
                  <div class="text-[10.5px] font-bold text-slate-500">🕛 {{ bi('Lúc 00:00', '0:00 時点', 'At 00:00') }}</div>
                  <div class="font-extrabold text-[14px] text-slate-900">
                    {{ al.baseline_distance_km }} km · {{ al.baseline_eta_minutes }} {{ bi('phút', '分', 'min') }}
                  </div>
                </div>
                <div class="p-2 rounded-lg bg-white border border-rose-300">
                  <div class="text-[10.5px] font-bold text-rose-700">⏰ {{ bi(`Lúc ${al.last_check_slot}`, `${al.last_check_slot} 時点`, `At ${al.last_check_slot}`) }}</div>
                  <div class="font-extrabold text-[14px] text-rose-700">
                    {{ al.current_distance_km }} km · {{ al.current_eta_minutes }} {{ bi('phút', '分', 'min') }}
                  </div>
                </div>
              </div>
              <div class="text-[11.5px] text-slate-700 truncate" :title="al.current_vehicle_address">
                🚘 {{ bi('Vị trí xe hiện tại:', '現在位置:', 'Vehicle GPS:') }} <b>{{ al.current_vehicle_address }}</b>
              </div>
              <div class="text-[11.5px] font-extrabold text-rose-700">
                ⚠️ {{ bi(
                  'Thời gian từ vị trí xe đến điểm đến đầu tiên CHƯA THAY ĐỔI!',
                  '車両位置から最初の迎車地点までの所要時間が変化していません！',
                  'Driving time from vehicle to first pickup has NOT changed!'
                ) }}
              </div>
            </div>
          </div>

          <!-- Operator Workflow Footer: 1. Mark Read -> 2. Call Driver -> 3. Confirm Outcome -->
          <div class="pt-2 border-t border-slate-200/80 flex flex-col xl:flex-row xl:items-center justify-between gap-2.5">
            <div class="flex-1 flex flex-col sm:flex-row sm:items-center gap-2">
              <span
                v-if="al.call_status === 'CALLED_CONFIRMED' || al.call_status === 'CALLED'"
                class="badge ok !h-7 !px-3 !text-[12px]"
              >
                ✅ {{ al.call_status === 'CALLED'
                  ? bi('Tài xế đã xuất phát trên App · Tự động đóng cảnh báo', '運転手アプリ出発検知 · 自動クローズ済', 'Driver started trip in App · Auto-closed')
                  : bi(`Đã gọi xác nhận lúc ${formatShortTs(al.called_at)} · TX đang di chuyển`, `架電確認済 (${formatShortTs(al.called_at)}) · 出発確認`, `Called (${formatShortTs(al.called_at)}) · Driver En Route`) }}
              </span>
              <span
                v-else-if="al.call_status === 'NO_ANSWER_NEED_SUB'"
                class="badge danger !h-7 !px-3 !text-[12px]"
              >
                🔄 {{ bi(`Không nghe máy (${formatShortTs(al.called_at)}) · Đã chuyển chờ xe BU`, `応答なし (${formatShortTs(al.called_at)}) · 代替車手配へ`, `No Answer (${formatShortTs(al.called_at)}) · Flagged Need BU`) }}
              </span>
              <input
                v-model="noteInputs[al.id]"
                type="text"
                class="input !h-9 flex-1 min-w-[210px] !text-[12.5px]"
                :placeholder="bi('Ghi chú của Operator khi gọi kiểm tra lái xe...', '架電確認メモ（例：起床確認、5分後に出発など）...', 'Operator call verification note...')"
              >
            </div>

            <div class="flex flex-wrap items-center gap-2 shrink-0">
              <button
                v-if="!al.is_read"
                type="button"
                class="btn btn-sm !h-9 !px-3 !bg-white !border-slate-300"
                :data-testid="`btn_mark_read_${al.id}`"
                :disabled="actingId === al.id"
                @click="markRead(al)"
              >
                <Eye class="w-3.5 h-3.5 shrink-0" />
                <span>{{ bi('1. Đánh dấu Đã đọc', '1. 既読にする', '1. Mark Read') }}</span>
              </button>

              <a
                v-if="al.driver_phone"
                :href="`tel:${cleanPhone(al.driver_phone)}`"
                class="btn btn-sm btn-primary !h-9 !px-3.5"
                :data-testid="`btn_call_driver_${al.id}`"
                @click="onClickCallDriver(al)"
              >
                <PhoneCall class="w-3.5 h-3.5 shrink-0" />
                <span>{{ bi(`Gọi điện cho Lái xe (${al.driver_phone})`, `運転手へ電話 (${al.driver_phone})`, `Call Driver (${al.driver_phone})`) }}</span>
              </a>

              <button
                type="button"
                class="btn btn-sm btn-teal !h-9 !px-3"
                :data-testid="`btn_confirm_called_${al.id}`"
                :disabled="actingId === al.id"
                @click="submitCallOutcome(al, 'CALLED_CONFIRMED')"
              >
                <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
                <span>{{ bi('Đã gọi · TX đang đi', '電話済・出発確認', 'Called · Driver Moving') }}</span>
              </button>

              <button
                type="button"
                class="btn btn-sm btn-warn !h-9 !px-3"
                :data-testid="`btn_need_sub_${al.id}`"
                :disabled="actingId === al.id"
                @click="submitCallOutcome(al, 'NO_ANSWER_NEED_SUB')"
              >
                <RefreshCw class="w-3.5 h-3.5 shrink-0" />
                <span>{{ bi('Không nghe máy · Đổi xe BU', '応答なし・代替車手配', 'No Answer · Need BU') }}</span>
              </button>

              <NuxtLink
                :to="{ path: '/dispatch', query: { date: al.alert_date } }"
                class="btn btn-sm !h-9 !px-3 !bg-white !border-slate-300 !no-underline"
                :data-testid="`lnk_morning_to_dispatch_${al.id}`"
              >
                <span>📅 {{ bi('Bảng Điều phối', '配車表へ', 'Dispatch Board') }}</span>
              </NuxtLink>
            </div>
          </div>
        </div>
      </div>

      <!-- TAB 2: 00:00 VEHICLE POSITION TO NEAREST APPOINTMENT BASELINE TABLE -->
      <div v-else class="table-wrap" data-testid="tbl_morning_baselines">
        <table class="tbl">
          <thead>
            <tr>
              <th>{{ bi('Mã Booking', '予約番号', 'Booking ID') }}</th>
              <th>{{ bi('Giờ hẹn gần nhất', '初回迎車時刻', 'First Pickup Time') }}</th>
              <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
              <th>{{ bi('Lái xe & SĐT', '担当運転手・電話', 'Driver & Phone') }}</th>
              <th>{{ bi('Vị trí xe quét lúc 00:00', '0:00 車両GPS位置', '00:00 Vehicle GPS') }}</th>
              <th>{{ bi('Điểm hẹn gần nhất', '最初の迎車地点', 'Nearest Appointment') }}</th>
              <th>{{ bi('Khoảng cách (00:00)', '0:00 距離', '00:00 Distance') }}</th>
              <th>{{ bi('Thời gian đến điểm hẹn', '所要時間 (ETA)', 'Est. Driving Time') }}</th>
              <th>{{ bi('Check 15p từ 05:00', '5:00〜 15分監視結果', '05:00+ 15m Status') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!baselines.length">
              <td colspan="9" class="text-center py-7 muted">
                {{ bi('Không có lịch xe nào cần quét lúc 00:00 trong ngày này.', '対象日の0:00スキャン対象車両はありません。', 'No scheduled vehicles for 00:00 baseline scan on this date.') }}
              </td>
            </tr>
            <tr
              v-for="bl in baselines"
              :key="bl.id"
              :class="bl.has_moved ? '' : 'row-warn'"
            >
              <td class="whitespace-nowrap">
                <span class="badge info">#{{ bl.booking_no }}</span>
                <span class="badge ml-1">{{ bl.branch }}</span>
              </td>
              <td class="whitespace-nowrap font-extrabold text-blue-900">🕐 {{ bl.pickup_time }}</td>
              <td class="whitespace-nowrap font-bold">🚘 {{ bl.plate_no }}</td>
              <td>
                <div class="font-bold text-slate-900">{{ bl.driver_name || '—' }}</div>
                <a
                  v-if="bl.driver_phone"
                  :href="`tel:${cleanPhone(bl.driver_phone)}`"
                  class="text-[11.5px] font-bold text-blue-700 hover:underline"
                >
                  📞 {{ bl.driver_phone }}
                </a>
              </td>
              <td class="max-w-[230px] text-[12px]">
                <div class="truncate" :title="bl.baseline_vehicle_address">{{ bl.baseline_vehicle_address }}</div>
                <div class="text-[10.5px] text-slate-500">
                  {{ bl.baseline_vehicle_lat.toFixed(5) }}, {{ bl.baseline_vehicle_lng.toFixed(5) }}
                </div>
              </td>
              <td class="max-w-[230px] text-[12px]">
                <div class="font-semibold text-slate-800">{{ bl.pickup_address }}</div>
                <div class="text-[10.5px] text-slate-500">🧑‍💼 {{ bl.passenger_name }}</div>
              </td>
              <td class="whitespace-nowrap font-extrabold text-slate-900">
                {{ bl.baseline_distance_km }} km
              </td>
              <td class="whitespace-nowrap">
                <span class="badge info !text-[12px]">
                  ⏱️ {{ bl.baseline_eta_minutes }} {{ bi('phút', '分', 'mins') }}
                </span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="bl.has_moved" class="badge ok">
                  ✅ {{ bi(`Đã di chuyển (còn ${bl.latest_eta_minutes}p)`, `移動確認済 (残り${bl.latest_eta_minutes}分)`, `Moved (${bl.latest_eta_minutes}m left)`) }}
                </span>
                <span v-else class="badge danger">
                  🚨 {{ bi(`Chưa thay đổi (${bl.latest_eta_minutes}p)`, `未変化 (${bl.latest_eta_minutes}分)`, `Unchanged (${bl.latest_eta_minutes}m)`) }}
                </span>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import {
  BellOff,
  BellRing,
  Calendar,
  CalendarClock,
  CheckCheck,
  CheckCircle2,
  ChevronLeft,
  Clock,
  Copy,
  Eye,
  Loader2,
  PhoneCall,
  Radar,
  RefreshCw
} from 'lucide-vue-next'
import {
  buildDirectionsUrl,
  cleanPhone,
  formatShortTs,
  isMorningPopupSnoozedComputed,
  snoozeMorningAlertPopups,
  unsnoozeMorningAlertPopups,
  type MorningAlertDto,
  type MorningBaselineDto,
  type MorningSummaryDto
} from '~/composables/useMorningAlertTriage'
import { addDaysIso, getRealTodayIso, onNoriRealtime, useNori } from '~/composables/useNori'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'

const route = useRoute()
const { TODAY, bi, toast } = useNori()
const yesterdayIso = computed(() => addDaysIso(TODAY, -1))
const isSnoozed = isMorningPopupSnoozedComputed
const focusedAlertId = ref('')

const activeTab = ref<'alerts' | 'baselines'>('alerts')
const filterDate = ref(TODAY)
const filterBranch = ref('')
const filterStatus = ref<'all' | 'unread' | 'pending_call' | 'resolved'>('all')
const searchKw = ref('')

const loading = ref(false)
const runningScan = ref(false)
const markingAllRead = ref(false)
const actingId = ref<string | null>(null)

const summary = reactive<MorningSummaryDto>({
  baseline_total: 0,
  moved_on_time_count: 0,
  alert_total: 0,
  unread_count: 0,
  pending_call_count: 0,
  called_confirmed_count: 0,
  need_sub_count: 0
})
const alerts = ref<MorningAlertDto[]>([])
const baselines = ref<MorningBaselineDto[]>([])
const noteInputs = reactive<Record<string, string>>({})

const branchLoader = createBranchMasterLoader({ activeOnly: false, valueField: 'code' })
let searchTimer: ReturnType<typeof setTimeout> | null = null

function alertCardClass(al: MorningAlertDto): string {
  if (al.call_status === 'CALLED_CONFIRMED') {
    return 'bg-emerald-50/40 border-emerald-300'
  }
  if (al.call_status === 'NO_ANSWER_NEED_SUB') {
    return 'bg-amber-50/50 border-amber-300'
  }
  if (!al.is_read) {
    return 'bg-rose-50/65 border-rose-400 ring-1 ring-rose-200'
  }
  return 'bg-white border-amber-300'
}

async function loadData(silent = false): Promise<void> {
  loading.value = !silent
  try {
    const qs = buildQuery({
      date: filterDate.value || TODAY,
      branch: filterBranch.value,
      status: filterStatus.value,
      q: searchKw.value.trim()
    })
    const { status, envelope } = await apiRequest<{
      summary: MorningSummaryDto
      alerts: MorningAlertDto[]
      baselines: MorningBaselineDto[]
    }>(`/morning-alerts${qs}`, { silent })
    if (status === 200 && envelope.ok && envelope.data) {
      Object.assign(summary, envelope.data.summary)
      alerts.value = envelope.data.alerts || []
      baselines.value = envelope.data.baselines || []
      for (const item of alerts.value) {
        if (noteInputs[item.id] === undefined || (!actingId.value && item.operator_note)) {
          noteInputs[item.id] = item.operator_note || ''
        }
      }
    }
  } finally {
    loading.value = false
  }
}

function onSearchInput(): void {
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadData()
  }, 240)
}

async function runManualScan(): Promise<void> {
  if (runningScan.value) return
  runningScan.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<{
      scanned_vehicles_00h: number
      alerts_triggered: number
    }>('/morning-alerts/run-scan', {
      method: 'POST',
      body: {
        date: filterDate.value || TODAY,
        mode: 'both'
      }
    })
    if (status === 200 && envelope.ok && envelope.data) {
      await loadData()
      toast(
        bi(
          `⚡ Đã quét ${envelope.data.scanned_vehicles_00h} xe lúc 0h & kiểm tra 15p: ${envelope.data.alerts_triggered} cảnh báo cần kiểm tra.`,
          `⚡ ${envelope.data.scanned_vehicles_00h}台をスキャンし、${envelope.data.alerts_triggered}件の未出発アラートを検出しました。`,
          `⚡ Scanned ${envelope.data.scanned_vehicles_00h} vehicle(s) & detected ${envelope.data.alerts_triggered} unmoved alert(s).`
        ),
        envelope.data.alerts_triggered > 0 ? 'Warning' : 'Success'
      )
    }
  } finally {
    runningScan.value = false
  }
}

async function markRead(al: MorningAlertDto): Promise<void> {
  if (al.is_read) return
  actingId.value = al.id
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/morning-alerts/${encodeURIComponent(al.id)}/read`, {
      method: 'PATCH'
    })
    if (status === 200 && envelope.ok) {
      await loadData(true)
      toast(
        bi(
          `Đã đánh dấu đọc cảnh báo #${al.booking_no}. Hãy gọi SĐT ${al.driver_phone} để kiểm tra tài xế!`,
          `アラート #${al.booking_no} を既読にしました。運転手 (${al.driver_phone}) へ電話確認してください。`,
          `Marked alert #${al.booking_no} as read. Please call driver at ${al.driver_phone}!`
        ),
        'Info'
      )
    }
  } finally {
    actingId.value = null
  }
}

function onClickCallDriver(al: MorningAlertDto): void {
  if (!al.is_read) {
    void markRead(al)
  }
}

async function submitCallOutcome(
  al: MorningAlertDto,
  callStatus: 'CALLED_CONFIRMED' | 'NO_ANSWER_NEED_SUB'
): Promise<void> {
  actingId.value = al.id
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/morning-alerts/${encodeURIComponent(al.id)}/call-action`, {
      method: 'POST',
      body: {
        call_status: callStatus,
        operator_note: (noteInputs[al.id] || '').trim()
      }
    })
    if (status === 200 && envelope.ok) {
      await loadData(true)
      toast(
        callStatus === 'CALLED_CONFIRMED'
          ? bi(
              `✅ Đã lưu xác nhận: Đã gọi tài xế ${al.driver_name} (#${al.booking_no}) — Tài xế đang di chuyển tới điểm hẹn.`,
              `✅ ${al.driver_name} (#${al.booking_no}) への架電・出発確認を記録しました。`,
              `✅ Saved verification: Called driver ${al.driver_name} (#${al.booking_no}) — Driver en route.`
            )
          : bi(
              `🔄 Đã ghi nhận tài xế không nghe máy & chuyển chuyến #${al.booking_no} sang trạng thái Cần xe thay thế (BU)!`,
              `🔄 応答なしを記録し、予約 #${al.booking_no} を代替車手配（BU）ステータスに変更しました。`,
              `🔄 Recorded no answer & flagged booking #${al.booking_no} as Needing Substitute Vehicle (BU)!`
            ),
        callStatus === 'CALLED_CONFIRMED' ? 'Success' : 'Warning'
      )
    }
  } finally {
    actingId.value = null
  }
}

async function copyPhone(phone: string): Promise<void> {
  if (typeof window === 'undefined' || !navigator.clipboard) return
  try {
    await navigator.clipboard.writeText(phone)
    toast(
      bi(`📋 Đã copy SĐT lái xe: ${phone}`, `📋 電話番号をコピーしました: ${phone}`, `📋 Copied driver phone: ${phone}`),
      'Success'
    )
  } catch {
    // ignore
  }
}

function togglePopupSnooze(): void {
  if (isSnoozed.value) {
    unsnoozeMorningAlertPopups()
    toast(
      bi('🔔 Đã bật lại thông báo popup cảnh báo sáng.', '🔔 朝アラートのポップアップ通知を再開しました。', '🔔 Morning alert popups resumed.'),
      'Info'
    )
  } else {
    snoozeMorningAlertPopups(30)
    toast(
      bi('🔕 Đã tạm ẩn popup cảnh báo sáng trong 30 phút.', '🔕 朝アラートのポップアップを30分間一時停止しました。', '🔕 Morning alert popups snoozed for 30 minutes.'),
      'Success'
    )
  }
}

async function markAllAlertsRead(): Promise<void> {
  if (markingAllRead.value) return
  markingAllRead.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<{ marked_count: number }>('/morning-alerts/read-all', {
      method: 'POST',
      body: {
        date: filterDate.value || TODAY,
        branch: filterBranch.value || undefined
      }
    })
    if (status === 200 && envelope.ok) {
      await loadData(true)
      toast(
        bi(
          `✅ Đã đánh dấu Đã đọc toàn bộ thông báo cảnh báo sáng ngày ${filterDate.value}.`,
          `✅ ${filterDate.value} の未読アラートをすべて既読にしました。`,
          `✅ Marked all morning alerts on ${filterDate.value} as read.`
        ),
        'Success'
      )
    }
  } finally {
    markingAllRead.value = false
  }
}

async function scrollFocusedCardIntoView(): Promise<void> {
  if (!focusedAlertId.value || typeof document === 'undefined') return
  await nextTick()
  const el = document.getElementById(`morning-alert-${focusedAlertId.value}`)
  if (el && typeof el.scrollIntoView === 'function') {
    el.scrollIntoView({ behavior: 'smooth', block: 'center' })
  }
}

watch(
  () => route.query.focus,
  (qFocus) => {
    focusedAlertId.value = String(qFocus || '').trim()
    void scrollFocusedCardIntoView()
  }
)

onMounted(async () => {
  const qd = String(route.query.date || '')
  filterDate.value = /^\d{4}-\d{2}-\d{2}$/.test(qd) ? qd : getRealTodayIso()
  focusedAlertId.value = String(route.query.focus || '').trim()
  await loadData()
  await scrollFocusedCardIntoView()
})

onBeforeUnmount(() => {
  if (searchTimer) clearTimeout(searchTimer)
})

onNoriRealtime(['morning_alerts', 'checkins', 'bookings'], () => {
  void loadData(true)
})
</script>
