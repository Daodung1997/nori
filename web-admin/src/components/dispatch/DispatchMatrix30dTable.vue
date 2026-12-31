<template>
  <div data-testid="section_matrix_30d">
    <!-- Instructional & Quick-Scope Strip -->
    <div class="px-4 py-2 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2 text-[12px]">
      <div class="flex flex-wrap items-center gap-2">
        <span class="font-extrabold text-slate-800">
          {{ scopeHeaderTitle }}
        </span>
        <span class="badge info text-[10.5px]">
          {{ matrixRows.length }} {{ bi('dòng trên trang', '行表示中', 'rows shown') }}
        </span>
      </div>
      <div class="flex items-center gap-2 ml-auto">
        <span class="text-[11.5px] font-bold text-blue-700">
          👆 {{ bi(
            'Kéo chuột qua một dải ô ngày (hoặc click ngày đầu → click ngày cuối) để mở form điều phối · Click mã chuyến để sửa · Click 🗑️ để xóa ô lịch điều phối',
            '日付セルをドラッグ（または開始日→終了日クリック）して配車登録 · 予約クリックで編集 · 🗑️で配車セル削除',
            'Drag across day cells (or click start → end) to dispatch · Click booking to edit · Click 🗑️ to delete dispatched cell'
          ) }}
        </span>
        <DispatchStatusLegendPopover />
      </div>
    </div>

    <!-- Live Range Selection Floating Action Bar -->
    <div
      v-if="rangeSel.active"
      data-testid="bar_matrix_range_selection"
      class="px-4 py-2 bg-blue-600 text-white border-b border-blue-700 flex flex-wrap items-center justify-between gap-2 text-[12px]"
    >
      <div class="flex flex-wrap items-center gap-2">
        <span class="px-2 py-0.5 rounded bg-white/20 font-extrabold text-[11px]">
          {{ rangeSummary.countLabel }}
        </span>
        <span class="font-extrabold">
          {{ rangeSel.rowLabel }} · {{ rangeSummary.windowLabel }}
        </span>
        <span v-if="rangeSel.isPinned" class="text-blue-100 text-[11.5px]">
          ({{ bi(
            'Di chuột & click ô kết thúc trên cùng hàng để chọn cả dải ngày, hoặc mở form điều xe ngay',
            '同じ行の終了日セルをクリックして範囲確定、または今すぐ配車フォームを開く',
            'Move & click end day on same row to complete range, or open form now'
          ) }})
        </span>
      </div>
      <div class="flex items-center gap-1.5">
        <button
          type="button"
          data-testid="btn_confirm_matrix_range"
          class="h-7 px-3 rounded-lg border-0 bg-white text-blue-700 hover:bg-blue-50 font-extrabold text-[11.5px] cursor-pointer transition-colors"
          @click="commitRangeSelection"
        >
          ＋ {{ bi('Mở form điều xe dải này', 'この期間で配車フォームを開く', 'Dispatch Selected Range') }}
        </button>
        <button
          type="button"
          data-testid="btn_cancel_matrix_range"
          class="h-7 px-2.5 rounded-lg border border-white/35 bg-blue-700/60 hover:bg-blue-800 text-white font-bold text-[11.5px] cursor-pointer transition-colors"
          @click="clearRangeSelection"
        >
          ✕ {{ bi('Bỏ chọn', '解除', 'Cancel') }}
        </button>
      </div>
    </div>

    <NoriDispatchTableScroll
      :key="`mat-${scope}`"
      :always-show-bar="true"
      :focus-label="bi('Ngày chọn ★', '選択日★', 'Target Date ★')"
    >
      <table class="tbl tbl-matrix" data-testid="tbl_dispatch_board" data-equal-day-cols="true">
        <thead>
          <tr>
            <th class="sticky left-0 z-10 w-[268px] min-w-[268px] max-w-[268px] bg-[#EFF6FF]!">
              {{ stickyColumnHeader }}
            </th>
            <th
              v-for="day in matrixDays"
              :key="day.iso"
              class="w-[168px] min-w-[168px] max-w-[168px] !text-center leading-tight"
              :class="matrixHeaderClass(day.iso)"
              :title="buildDayColumnTooltip(day.iso, lang)"
              :data-holiday="dayMeta(day.iso).isHoliday ? 'true' : undefined"
              :data-sunday="dayMeta(day.iso).isSunday ? 'true' : undefined"
              :data-scroll-focus="day.iso === filterDate ? 'true' : undefined"
            >
              <div class="flex items-center justify-center gap-1">
                <span>{{ day.label }}</span>
                <span class="text-[10px] opacity-85">({{ dayMeta(day.iso).weekdayShort }})</span>
                <span v-if="day.iso === filterDate">★</span>
              </div>
              <div
                v-if="dayMeta(day.iso).isHoliday"
                class="mt-0.5 inline-flex items-center gap-0.5 px-1.5 py-0.1 rounded text-[9.5px] font-extrabold"
                :class="day.iso === filterDate ? 'bg-rose-500 text-white' : 'bg-rose-600/15 text-[#9F1239]'"
              >
                🇻🇳 {{ dayMeta(day.iso).holidayShortLabel }}
              </div>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="!matrixRows.length">
            <td colspan="31" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <template v-for="(row, rowIdx) in matrixRows" :key="rowUid(row)">
            <!-- Parent Customer Group Header Row (stacks accounts of the same customer contiguously underneath) -->
            <tr
              v-if="isNewGroup(rowIdx, row)"
              :data-testid="`row_mat_cus_group_${customerGroupKey(row)}`"
            >
              <td
                class="sticky left-0 z-10 border-t-2 border-b !py-1.5 !px-2.5"
                :class="row.profileType === 'corp'
                  ? '!bg-indigo-50 border-t-indigo-300 border-b-indigo-200 border-l-4 border-l-indigo-600'
                  : '!bg-teal-50 border-t-teal-300 border-b-teal-200 border-l-4 border-l-teal-600'"
              >
                <div class="flex items-start justify-between gap-1.5">
                  <div class="min-w-0 flex-1">
                    <div class="flex items-center gap-1 flex-wrap leading-snug">
                      <span
                        v-if="row.customerCode"
                        class="px-1.5 py-0.2 rounded text-white text-[10px] font-extrabold"
                        :class="row.profileType === 'corp' ? 'bg-indigo-600' : 'bg-teal-600'"
                      >
                        {{ row.profileType === 'corp' ? '🏢' : '👤' }} {{ row.customerCode }}
                      </span>
                      <b class="text-[12px] text-slate-900">{{ row.customer_name || row.name }}</b>
                    </div>
                    <div class="mt-0.5 flex items-center gap-1 flex-wrap">
                      <span
                        class="px-1.5 py-0.2 rounded bg-white border text-[10px] font-extrabold"
                        :class="row.profileType === 'corp'
                          ? 'border-indigo-200 text-indigo-800'
                          : 'border-teal-200 text-teal-800'"
                      >
                        👥 {{ row.groupAccountCount || groupRows(customerGroupKey(row)).length }} {{ bi('tài khoản', 'アカウント', 'accounts') }}
                      </span>
                      <span v-if="row.branch" class="badge text-[9.5px]">{{ row.branch }}</span>
                      <span
                        v-if="(row.groupTripCount || 0) > 0"
                        class="px-1.5 py-0.2 rounded bg-emerald-100 text-emerald-800 text-[9.5px] font-extrabold"
                      >
                        📅 {{ row.groupTripCount }} {{ bi('chuyến/kỳ', '便/期間', 'trips') }}
                      </span>
                    </div>
                  </div>
                  <button
                    v-if="row.customerProfileId || row.customer_id"
                    type="button"
                    class="btn btn-sm !h-5 !px-1.5 !text-[10px] !bg-white shrink-0"
                    :data-testid="`btn_matrix_group_disp_${customerGroupKey(row)}`"
                    :title="bi('Mở form điều xe theo Khách hàng này', 'この顧客で新規配車', 'New dispatch for this customer')"
                    @click="quickDispatchCustomerGroupOnDate(row, filterDate || TODAY)"
                  >
                    ＋ {{ bi('KH', '顧客', 'Cus') }}
                  </button>
                </div>
              </td>
              <td
                v-for="(day, gDayIdx) in matrixDays"
                :key="`grp-${customerGroupKey(row)}-${day.iso}`"
                class="nr-mat-group-sum-cell text-center align-middle !py-1 !px-1 border-t-2 border-b select-none"
                :class="[
                  row.profileType === 'corp'
                    ? 'border-t-indigo-300 border-b-indigo-200'
                    : 'border-t-teal-300 border-b-teal-200',
                  day.iso === filterDate
                    ? 'bg-blue-100/80!'
                    : dayMeta(day.iso).isHoliday
                      ? 'bg-[#FFE4E6]/85!'
                      : dayMeta(day.iso).isSunday
                        ? 'bg-[#FEF2F2]/85!'
                        : (row.profileType === 'corp' ? 'bg-indigo-50/55!' : 'bg-teal-50/55!')
                ]"
                :title="buildDayColumnTooltip(day.iso, lang)"
              >
                <span
                  v-if="dayTripCount(customerGroupKey(row), gDayIdx) > 0"
                  class="inline-block px-1.5 py-0.2 rounded text-[9.5px] font-extrabold"
                  :class="row.profileType === 'corp'
                    ? 'bg-indigo-100 text-indigo-800'
                    : 'bg-teal-100 text-teal-800'"
                >
                  {{ dayTripCount(customerGroupKey(row), gDayIdx) }} {{ bi('chuyến', '便', 'tr') }}
                </span>
                <span v-else class="text-[10px] text-slate-300">·</span>
              </td>
            </tr>

            <tr :data-testid="`row_mat_${rowKindOf(row)}_${row.id}`">
              <td
                class="sticky left-0 z-10 bg-white!"
                :class="[
                  rowKindOf(row) === 'mat_acc'
                    ? (row.profileType === 'corp'
                      ? 'border-l-4 border-l-indigo-500 !pl-2.5'
                      : 'border-l-4 border-l-teal-500 !pl-2.5')
                    : '',
                  isLastInGroup(rowIdx, row) ? 'border-b-2 border-b-slate-300' : ''
                ]"
              >
                <div class="flex items-start justify-between gap-1.5">
                  <div class="min-w-0 flex-1">
                    <template v-if="rowKindOf(row) === 'mat_veh'">
                      <div class="flex items-center gap-1 flex-wrap">
                        <b>{{ row.plate }}</b>
                        <span class="badge text-[10px]">{{ row.branch }}</span>
                        <span
                          v-if="row.inspectionStatus === 'EXPIRED' || row.inspectionStatus === 'DUE'"
                          class="px-1.5 py-0.2 rounded bg-[#F3E8FF] text-[#6B21A8] border border-[#C084FC] text-[9.5px] font-extrabold"
                          :title="row.inspectionExpiryDate ? `Hạn đăng kiểm: ${row.inspectionExpiryDate}` : ''"
                        >
                          🛡️ {{ bi('Hết hạn ĐK', '車検切', 'Insp. Due') }}
                        </span>
                        <span
                          v-else-if="row.inspectionStatus === 'EXPIRING_SOON'"
                          class="px-1.5 py-0.2 rounded bg-amber-100 text-amber-900 border border-amber-300 text-[9.5px] font-extrabold"
                          :title="row.inspectionExpiryDate ? `Hạn đăng kiểm: ${row.inspectionExpiryDate}` : ''"
                        >
                          ⚠️ {{ bi(`ĐK ${row.inspectionDaysLeft ?? ''}d`, `車検${row.inspectionDaysLeft ?? ''}日`, `Insp ${row.inspectionDaysLeft ?? ''}d`) }}
                        </span>
                        <span
                          v-if="(row.idleDays || 0) >= 5"
                          class="px-1.5 py-0.2 rounded bg-[#E0F2FE] text-[#0369A1] border border-[#7DD3FC] text-[9.5px] font-extrabold"
                        >
                          🔑 {{ row.idleDays }}d
                        </span>
                      </div>
                      <div class="muted text-[11px] mt-0.5">
                        {{ row.model }} (≥{{ row.minLicense }})
                        <template v-if="row.paired_driver_name"> · 👤 {{ row.paired_driver_name }}</template>
                      </div>
                    </template>

                    <template v-else-if="rowKindOf(row) === 'mat_drv'">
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

                    <template v-else-if="rowKindOf(row) === 'mat_acc'">
                      <div class="flex items-center gap-1 flex-wrap leading-snug">
                        <span
                          class="font-mono text-[11px] font-extrabold"
                          :class="row.profileType === 'corp' ? 'text-indigo-400' : 'text-teal-400'"
                        >
                          {{ isLastInGroup(rowIdx, row) ? '└' : '├' }}
                        </span>
                        <b>{{ row.name }}</b>
                        <span
                          class="px-1.5 py-0.2 rounded text-[9.5px] font-extrabold"
                          :class="row.accountRole === 'R03'
                            ? 'bg-amber-100 text-amber-900 border border-amber-300'
                            : row.accountRole === 'R04'
                              ? 'bg-sky-100 text-sky-900'
                              : 'bg-teal-100 text-teal-900'"
                        >
                          {{ accountRoleLabel(row.accountRole) }}
                        </span>
                        <span
                          v-if="row.accountStatus === 'pending'"
                          class="badge warn text-[9.5px]"
                        >
                          {{ bi('Chờ duyệt', '承認待ち', 'Pending') }}
                        </span>
                      </div>
                      <div class="mt-0.5 flex gap-1 flex-wrap items-center pl-3">
                        <span v-if="row.dept" class="badge text-[10px]">{{ row.dept }}</span>
                        <span
                          v-if="row.rentalModel === 'fixed'"
                          class="badge ok text-[9.5px]"
                        >
                          {{ bi('Xe cố định', '月極専属', 'Dedicated') }}
                        </span>
                        <span
                          v-else-if="row.rentalModel === 'shared'"
                          class="badge teal text-[9.5px]"
                        >
                          {{ bi('Xe chung', '部署共有', 'Shared') }}
                        </span>
                        <span
                          v-if="(row.monthTripCount || 0) > 0"
                          class="px-1.5 py-0.2 rounded bg-emerald-50 text-emerald-800 border border-emerald-200 text-[9.5px] font-bold"
                        >
                          {{ row.monthTripCount }} {{ bi('chuyến', '便', 'trips') }}
                        </span>
                      </div>
                      <div class="muted text-[10.5px] mt-0.5 pl-3 truncate">
                        <template v-if="row.pairedPlate || row.pairedDriver">
                          🚘 {{ [row.pairedPlate, row.pairedDriver].filter(Boolean).join(' · ') }}
                        </template>
                        <template v-else-if="row.phone">
                          📞 {{ row.phone }}<template v-if="row.customerCode"> · {{ row.customerCode }}</template>
                        </template>
                        <template v-else>
                          {{ row.email || row.id }}
                        </template>
                      </div>
                    </template>

                    <template v-else>
                      <div class="flex items-center gap-1 flex-wrap leading-snug">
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
                  </div>

                  <button
                    type="button"
                    class="btn btn-sm btn-primary !h-6 !px-2 !text-[10.5px] shrink-0"
                    :data-testid="`btn_matrix_quick_disp_${rowKindOf(row)}_${row.id}`"
                    :title="bi('Mở form điều phối cho dòng này', 'この対象で新規配車', 'New dispatch for this row')"
                    @click="quickDispatchRowOnDate(row, filterDate || TODAY)"
                  >
                    ＋
                  </button>
                </div>
              </td>

              <td
                v-for="(cell, dayIdx) in row.cells"
                :key="cell.date"
                class="nr-mat-day-cell text-[11px] !align-top !p-1.5 transition-colors select-none"
                :class="[
                  isCellSelected(rowUid(row), dayIdx)
                    ? 'nr-mat-cell-selected ring-1 ring-inset ring-blue-300 cursor-pointer'
                    : matrixCellClass(row, cell),
                  isDaySelectable(row, dayIdx) ? 'cursor-pointer' : 'cursor-not-allowed',
                  isLastInGroup(rowIdx, row) ? 'border-b-2 border-b-slate-300' : ''
                ]"
                :data-testid="`cell_mat_${rowKindOf(row)}_${row.id}_${cell.date}`"
                @mousedown.prevent="onCellMouseDown($event, row, dayIdx)"
                @mouseenter="onCellMouseEnter(row, dayIdx)"
              >
                <template v-if="isCellSelected(rowUid(row), dayIdx)">
                  <div class="font-extrabold text-[10.5px] text-white">
                    ✓ {{ shortDate(cell.date) }}
                  </div>
                  <div class="text-[9.5px] text-blue-100">
                    {{ bi('Đã chọn điều xe', '配車選択中', 'Selected') }}
                  </div>
                </template>

                <template v-else>
                  <div
                    v-if="(rowKindOf(row) === 'mat_veh' && (cell.maint || cell.inspectionExpired || cell.warmup || ((row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length)))
                      || (rowKindOf(row) === 'mat_drv' && cell.leave)
                      || cell.monthlyOff
                      || cell.trips.length"
                    class="nr-mat-trip-stack"
                  >
                    <!-- Special Status Banners (never swallow underlying NEED_SUB, half-day, or Pool trips!) -->
                    <div
                      v-if="rowKindOf(row) === 'mat_veh' && cell.maint"
                      class="nr-mat-state-banner is-maint"
                      :title="cell.maint.note || `${maintTypeLabel(cell.maint.type)} (${cell.maint.from} → ${cell.maint.to})`"
                    >
                      <div class="font-extrabold">🔧 {{ maintTypeLabel(cell.maint.type) }}</div>
                      <div class="text-[9.3px] font-semibold opacity-90">
                        {{ shortDate(cell.maint.from) }}→{{ shortDate(cell.maint.to) }}
                      </div>
                      <div v-if="cell.maint.note" class="text-[9px] opacity-85 truncate">
                        {{ cell.maint.note }}
                      </div>
                    </div>

                    <div
                      v-if="rowKindOf(row) === 'mat_veh' && cell.inspectionExpired"
                      class="nr-mat-state-banner is-insp-exp"
                      :title="row.inspectionExpiryDate ? bi(`Xe hết hạn đăng kiểm từ sau ngày ${row.inspectionExpiryDate}`, `車検期限切れ（期限: ${row.inspectionExpiryDate}）`, `Inspection expired after ${row.inspectionExpiryDate}`) : ''"
                    >
                      <div class="font-extrabold">🛡️ {{ bi('Quá hạn đăng kiểm', '車検期限切れ', 'Insp. Expired') }}</div>
                      <div v-if="row.inspectionExpiryDate" class="text-[9.2px] font-semibold opacity-90">
                        {{ bi('Hạn:', '期限:', 'Exp:') }} {{ shortDate(row.inspectionExpiryDate) }}
                      </div>
                    </div>

                    <div
                      v-if="rowKindOf(row) === 'mat_veh' && !cell.maint && (cell.warmup || ((row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length))"
                      class="nr-mat-state-banner is-warmup"
                    >
                      <div class="font-extrabold">
                        🔑 {{ bi('Cần nổ máy', '始動点検要', 'Warm-up Needed') }}<template v-if="(row.idleDays || 0) >= 5"> ({{ row.idleDays }}d)</template>
                      </div>
                      <div class="text-[9.2px] opacity-90">
                        {{ bi('Xe đỗ ≥5 ngày (Q-04)', '5日以上未稼働 (Q-04)', 'Idle ≥5 days (Q-04)') }}
                      </div>
                    </div>

                    <div
                      v-if="rowKindOf(row) === 'mat_drv' && cell.leave"
                      class="nr-mat-state-banner is-leave"
                      :title="cell.leave.note || `${leaveTypeLabel(cell.leave.type)} · ${leaveSessionLabel(cell.leave.session)}`"
                    >
                      <div class="font-extrabold">🟠 {{ leaveTypeLabel(cell.leave.type) }}</div>
                      <div class="text-[9.3px] font-bold">
                        {{ leaveSessionLabel(cell.leave.session) }}
                      </div>
                      <div
                        v-if="(cell.leave.session || '').toLowerCase() === 'am' && !cell.trips.length"
                        class="text-[8.8px] font-semibold text-emerald-800 mt-0.5"
                      >
                        ✓ {{ bi('Ca chiều trống (Click điều xe)', '午後空き（クリック配車可）', 'PM free (Click to dispatch)') }}
                      </div>
                      <div
                        v-else-if="(cell.leave.session || '').toLowerCase() === 'pm' && !cell.trips.length"
                        class="text-[8.8px] font-semibold text-emerald-800 mt-0.5"
                      >
                        ✓ {{ bi('Ca sáng trống (Click điều xe)', '午前空き（クリック配車可）', 'AM free (Click to dispatch)') }}
                      </div>
                    </div>

                    <div
                      v-if="cell.monthlyOff"
                      class="nr-mat-state-banner is-moff"
                      :title="bi('Khách hợp đồng cố định báo nghỉ ngày này — Xe & Tài xế mở vào Quỹ xe trống (Pool) cho khách khác', '月極顧客の運休連絡日 — 車両・運転手を空きプールへ開放中', 'Fixed contract customer reported off — Vehicle & driver released to Available Pool')"
                    >
                      <div class="font-extrabold">
                        🏖️ {{ (rowKindOf(row) === 'mat_cus' || rowKindOf(row) === 'mat_acc')
                          ? bi('Khách báo nghỉ', '顧客運休連絡', 'Customer Reported Off')
                          : (cell.trips.length
                            ? bi('Nghỉ tháng · Đang chạy Pool', '月極運休・プール稼働中', 'Monthly-Off · Running Pool')
                            : bi('Khách nghỉ · Mở Pool', '月極運休・プール開放', 'Monthly-Off · Open Pool'))
                        }}
                      </div>
                      <div v-if="!cell.trips.length" class="text-[9px] font-semibold opacity-90">
                        {{ (rowKindOf(row) === 'mat_cus' || rowKindOf(row) === 'mat_acc')
                          ? bi('Tạm dừng xe cố định', '専属便休止中', 'Fixed car paused')
                          : bi('Sẵn sàng điều chuyến lẻ/BU', 'スポット・代車配車可', 'Ready for Spot/BU')
                        }}
                      </div>
                    </div>

                    <!-- Trip Chips -->
                    <div
                      v-for="(bk, idx) in cell.trips"
                      :key="bk.id"
                      class="w-full"
                    >
                      <div
                        v-if="idx > 0"
                        class="border-t border-dashed border-[#94A3B8] pt-0.5 mb-0.5 text-[9.5px] font-extrabold text-[#1D4ED8]"
                      >
                        {{ bi('+ chuyến kế', '+ 次便', '+ next trip') }}
                      </div>
                      <div
                        class="nr-mat-trip-chip group cursor-pointer flex flex-col gap-0.5"
                        :class="resolveMatrixTripChipClass(bk)"
                        :title="matrixTripTooltip(bk)"
                        @mousedown.stop
                        @click.stop="emit('edit', bk.id)"
                      >
                        <!-- 1. Booking No + Urgent NEED_SUB / BU / Mail Badges + Delete Button -->
                        <div class="flex items-start justify-between gap-1">
                          <div class="min-w-0 flex-1 flex items-center gap-1 flex-wrap leading-tight">
                            <b class="text-[10.5px] font-extrabold whitespace-nowrap">{{ bk.bookingNo || bk.id }}</b>
                            <span v-if="bk.mailSent && (bk.type !== 'fixed' || isMatrixSubTrip(bk))" class="text-[10px]">✉️</span>
                            <span
                              v-if="isMatrixNeedSubTrip(bk)"
                              class="inline-block px-1 py-0 rounded bg-[#E11D48] text-white text-[8.8px] font-extrabold leading-tight"
                            >
                              🚨 {{ bi('Cần đổi Xe/TX', '代替要', 'Needs Sub') }}
                            </span>
                            <span
                              v-else-if="isMatrixSubTrip(bk)"
                              class="inline-block px-1 py-0 rounded bg-[#FEF08A] border border-[#EAB308]/70 text-[#713F12] text-[8.8px] font-extrabold leading-tight"
                            >
                              {{ matrixSubShortLabel(bk) }}
                            </span>
                          </div>
                          <button
                            v-if="isDeletableDispatchedTrip(bk)"
                            type="button"
                            class="w-4 h-4 rounded inline-flex items-center justify-center border-0 bg-transparent p-0 text-slate-400 hover:text-rose-600 hover:bg-rose-100/90 transition-colors cursor-pointer shrink-0"
                            :data-testid="`btn_del_matrix_trip_${bk.id}_${cell.date}`"
                            :title="bi('Xóa ô lịch điều phối này', 'この配車セルを削除', 'Delete this dispatched schedule cell')"
                            @mousedown.stop
                            @click.stop="emit('deleteTrip', { booking: bk, cellDate: cell.date })"
                          >
                            <Trash2 class="w-3 h-3" />
                          </button>
                        </div>

                        <!-- 2. Expected Time Slot -->
                        <div
                          v-if="tripExpectedTime(bk)"
                          data-testid="tag_mat_trip_time"
                          class="self-start inline-flex items-center gap-0.5 px-1.5 py-0.2 rounded bg-white/80 border border-slate-900/10 text-[9.8px] font-extrabold tabular-nums leading-tight"
                        >
                          🕒 {{ tripExpectedTime(bk) }}
                        </div>

                        <!-- 3. Full Customer Account & Passenger Info -->
                        <div
                          data-testid="tag_mat_trip_account"
                          class="pt-0.5 border-t border-slate-900/10 text-[10px] leading-snug space-y-0.5"
                        >
                          <div class="flex items-center gap-1 flex-wrap font-bold">
                            <span class="break-words">👤 {{ tripCustomerSummary(bk).accountLabel }}</span>
                            <span
                              v-if="tripCustomerSummary(bk).roleBadge"
                              class="px-1 py-0 rounded bg-white/75 border border-slate-900/15 text-[8.8px] font-extrabold leading-tight"
                            >
                              {{ tripCustomerSummary(bk).roleBadge }}
                            </span>
                          </div>
                          <div
                            v-if="tripCustomerSummary(bk).distinctPassenger"
                            class="text-[9.5px] font-semibold opacity-95"
                          >
                            🧑‍💼 {{ bi('Khách:', '乗客:', 'Pax:') }} {{ tripCustomerSummary(bk).distinctPassenger }}
                          </div>
                          <div
                            v-if="tripCustomerSummary(bk).companyDeptLine"
                            class="text-[9.5px] font-semibold opacity-90 truncate"
                          >
                            🏢 {{ tripCustomerSummary(bk).companyDeptLine }}
                          </div>
                          <div
                            v-if="tripCustomerSummary(bk).contactLine"
                            class="text-[9.2px] opacity-85 truncate"
                          >
                            {{ tripCustomerSummary(bk).contactLine }}
                          </div>
                        </div>

                        <!-- 4. Assigned Vehicle & Driver -->
                        <div
                          v-if="bk.vehiclePlate || bk.driverName"
                          class="text-[9.5px] font-semibold opacity-90 leading-tight truncate pt-0.5 border-t border-dashed border-slate-900/10"
                        >
                          <template v-if="rowKindOf(row) === 'mat_veh'">
                            🧑‍✈️ {{ bk.driverName }}
                          </template>
                          <template v-else-if="rowKindOf(row) === 'mat_drv'">
                            🚘 {{ bk.vehiclePlate }}
                          </template>
                          <template v-else>
                            🚘 {{ [bk.vehiclePlate, bk.driverName].filter(Boolean).join(' · ') }}
                          </template>
                        </div>
                      </div>
                    </div>

                    <div v-if="rowKindOf(row) === 'mat_drv' && cell.trips.length" class="mt-0.5">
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
                  </div>

                  <template v-else>
                    <div
                      v-if="dayMeta(cell.date).isHoliday"
                      class="text-center text-[10px] font-extrabold text-[#BE123C]"
                      :title="dayMeta(cell.date).holidayFullName"
                    >
                      🇻🇳 {{ dayMeta(cell.date).holidayShortLabel }}
                    </div>
                    <div
                      v-else-if="dayMeta(cell.date).isSunday"
                      class="text-center text-[10px] font-bold text-[#DC2626]/80"
                    >
                      {{ dayMeta(cell.date).weekdayShort }}
                    </div>
                    <div v-else class="muted text-center">—</div>
                  </template>
                </template>
              </td>
            </tr>
          </template>
        </tbody>
      </table>
    </NoriDispatchTableScroll>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, reactive, watch } from 'vue'
import { Trash2 } from 'lucide-vue-next'
import DispatchStatusLegendPopover from '~/components/dispatch/DispatchStatusLegendPopover.vue'
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useNori } from '~/composables/useNori'
import {
  buildMatrixPrefillForRow,
  buildMatrixTripTooltip,
  clampMatrixSelectableIdx,
  customerGroupKey,
  formatMatrixAccountRoleLabel,
  formatMatrixRowDisplayLabel,
  formatMatrixSubShortLabel,
  formatMatrixTripExpectedTime,
  groupDayTripCount,
  groupRowsOnPage,
  isDeletableDispatchedTrip,
  isLastInCustomerAccountGroup,
  isMatrixDaySelectable,
  isMatrixNeedSubTrip,
  isMatrixSubTrip,
  isNewCustomerAccountGroup,
  resolveMatrixCellClass,
  resolveMatrixHeaderClass,
  resolveMatrixScopeHeaderTitle,
  resolveMatrixStickyColumnHeader,
  resolveMatrixTripChipClass,
  resolveMatrixTripCustomerSummary,
  rowKindOfMatrixRow,
  rowUidOfMatrixRow,
  type MatrixTripCustomerSummary
} from '~/lib/dispatchMatrixHelpers'
import {
  buildDayColumnTooltip,
  getDayOffVisualMeta,
  type DayOffVisualMeta
} from '~/lib/vnHolidays'
import type {
  DayColumnHeader,
  DispatchPrefillPayload,
  MatrixCell,
  MatrixEntityKind,
  MatrixRowDto,
  MatrixScopeOption,
  MatrixTripCell,
  MatrixTripDeletePayload
} from '~/types/dispatch'

const props = defineProps<{
  scope: MatrixScopeOption
  matrixDays: DayColumnHeader[]
  matrixRows: MatrixRowDto[]
  filterDate: string
}>()

const emit = defineEmits<{
  edit: [id: string]
  dispatchRange: [payload: DispatchPrefillPayload]
  deleteTrip: [payload: MatrixTripDeletePayload]
}>()

const { TODAY, lang, bi, shortDate, msgText, leaveTypeLabel, leaveSessionLabel, maintTypeLabel } = useNori()

const dayMeta = (iso: string): DayOffVisualMeta => getDayOffVisualMeta(iso, lang.value)
const matrixHeaderClass = (iso: string): string => resolveMatrixHeaderClass(iso, props.filterDate, lang.value)
const scopeHeaderTitle = computed(() => resolveMatrixScopeHeaderTitle(props.scope, bi))
const stickyColumnHeader = computed(() => resolveMatrixStickyColumnHeader(props.scope, bi))

const rowKindOf = (row: MatrixRowDto): MatrixEntityKind => rowKindOfMatrixRow(row, props.scope)
const rowUid = (row: MatrixRowDto): string => rowUidOfMatrixRow(row, props.scope)
const isNewGroup = (idx: number, row: MatrixRowDto): boolean => isNewCustomerAccountGroup(props.matrixRows, props.scope, idx, row)
const isLastInGroup = (idx: number, row: MatrixRowDto): boolean => isLastInCustomerAccountGroup(props.matrixRows, props.scope, idx, row)
const groupRows = (groupKey: string): MatrixRowDto[] => groupRowsOnPage(props.matrixRows, props.scope, groupKey)
const dayTripCount = (groupKey: string, dayIdx: number): number => groupDayTripCount(props.matrixRows, props.scope, groupKey, dayIdx)
const accountRoleLabel = (role?: string): string => formatMatrixAccountRoleLabel(role, bi)
const isDaySelectable = (row: MatrixRowDto, idx: number): boolean => isMatrixDaySelectable(row, props.scope, idx)
const matrixSubShortLabel = (bk: MatrixTripCell): string => formatMatrixSubShortLabel(bk, bi)
const matrixTripTooltip = (bk: MatrixTripCell): string => buildMatrixTripTooltip(bk, bi)
const tripExpectedTime = (bk: MatrixTripCell): string => formatMatrixTripExpectedTime(bk)
const tripCustomerSummary = (bk: MatrixTripCell): MatrixTripCustomerSummary => resolveMatrixTripCustomerSummary(bk, bi)
const matrixCellClass = (row: MatrixRowDto, cell: MatrixCell): string =>
  resolveMatrixCellClass({
    row,
    cell,
    fallbackScope: props.scope,
    filterDate: props.filterDate,
    todayIso: TODAY,
    lang: lang.value
  })

function quickDispatchCustomerGroupOnDate(row: MatrixRowDto, isoDate: string): void {
  const cpid = row.customerProfileId || row.customer_id || ''
  if (!cpid) return
  clearRangeSelection()
  emit('dispatchRange', {
    startDate: isoDate,
    endDate: isoDate,
    startTime: '08:00',
    endTime: '17:00',
    cusSelect: `PROF:${cpid}`,
    passenger: row.profileType === 'individual' ? (row.customer_name || row.name || '') : ''
  })
}

function quickDispatchRowOnDate(row: MatrixRowDto, isoDate: string): void {
  clearRangeSelection()
  emit('dispatchRange', buildMatrixPrefillForRow(row, props.scope, isoDate, isoDate))
}

const rangeSel = reactive({
  active: false,
  rowKey: '',
  rowLabel: '',
  anchorIdx: 0,
  endIdx: 0,
  isDragging: false,
  isPinned: false,
  prefillRow: null as MatrixRowDto | null
})

watch(
  () => [props.scope, props.filterDate, props.matrixRows],
  () => {
    if (!rangeSel.isDragging || !props.matrixRows.some(r => rowUid(r) === rangeSel.rowKey)) {
      clearRangeSelection()
    }
  }
)

function clearRangeSelection(): void {
  rangeSel.active = false
  rangeSel.isDragging = false
  rangeSel.isPinned = false
  rangeSel.rowKey = ''
  rangeSel.prefillRow = null
}

function isCellSelected(rKey: string, idx: number): boolean {
  if (!rangeSel.active || rangeSel.rowKey !== rKey) return false
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  return idx >= lo && idx <= hi
}

function computeRangeDates() {
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  const startDate = props.matrixDays[lo]?.iso || props.filterDate || TODAY
  const endDate = props.matrixDays[hi]?.iso || startDate
  return { startDate, endDate, count: hi - lo + 1 }
}

const rangeSummary = computed(() => {
  if (!rangeSel.active) return { countLabel: '', windowLabel: '' }
  const p = computeRangeDates()
  return {
    countLabel: bi(`${p.count} ngày`, `${p.count}日間`, `${p.count}d`),
    windowLabel: p.startDate === p.endDate ? p.startDate : `${p.startDate} → ${p.endDate}`
  }
})

function onCellMouseDown(e: MouseEvent, row: MatrixRowDto, idx: number): void {
  if (e.button !== 0) return
  if (!isDaySelectable(row, idx)) {
    clearRangeSelection()
    return
  }
  const rKey = rowUid(row)
  if (rangeSel.active && rangeSel.isPinned && rangeSel.rowKey === rKey) {
    rangeSel.endIdx = clampMatrixSelectableIdx(row, props.scope, rangeSel.anchorIdx, idx)
    commitRangeSelection()
    return
  }
  rangeSel.active = true
  rangeSel.rowKey = rKey
  rangeSel.rowLabel = formatMatrixRowDisplayLabel(row, props.scope)
  rangeSel.anchorIdx = idx
  rangeSel.endIdx = idx
  rangeSel.isDragging = true
  rangeSel.isPinned = false
  rangeSel.prefillRow = row
}

function onCellMouseEnter(row: MatrixRowDto, idx: number): void {
  if (!rangeSel.active || (!rangeSel.isDragging && !rangeSel.isPinned)) return
  if (rangeSel.rowKey !== rowUid(row)) return
  rangeSel.endIdx = clampMatrixSelectableIdx(row, props.scope, rangeSel.anchorIdx, idx)
}

function commitRangeSelection(): void {
  if (!rangeSel.active || !rangeSel.prefillRow) return
  const row = rangeSel.prefillRow
  const p = computeRangeDates()
  clearRangeSelection()
  emit('dispatchRange', buildMatrixPrefillForRow(row, props.scope, p.startDate, p.endDate))
}

function onGlobalMouseUp(): void {
  if (!rangeSel.active || !rangeSel.isDragging) return
  rangeSel.isDragging = false
  if (rangeSel.anchorIdx !== rangeSel.endIdx) commitRangeSelection()
  else rangeSel.isPinned = true
}

function onGlobalKeyDown(e: KeyboardEvent): void {
  if (e.key === 'Escape' && rangeSel.active) clearRangeSelection()
}

onMounted(() => {
  if (typeof window !== 'undefined') {
    window.addEventListener('mouseup', onGlobalMouseUp)
    window.addEventListener('keydown', onGlobalKeyDown)
  }
})

onBeforeUnmount(() => {
  if (typeof window !== 'undefined') {
    window.removeEventListener('mouseup', onGlobalMouseUp)
    window.removeEventListener('keydown', onGlobalKeyDown)
  }
})
</script>
