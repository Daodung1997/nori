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
        <span
          data-testid="legend_matrix_holiday"
          class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-[#FFE4E6] text-[#9F1239] border border-[#FDA4AF] text-[10.5px] font-extrabold"
        >
          🇻🇳 {{ bi('Ngày lễ VN', 'ベトナム祝日', 'VN Holiday') }}
        </span>
        <span
          data-testid="legend_matrix_sunday"
          class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-[#FEF2F2] text-[#DC2626] border border-[#FECACA] text-[10.5px] font-extrabold"
        >
          🔴 {{ bi('Chủ nhật (CN)', '日曜日', 'Sunday') }}
        </span>
      </div>
      <div class="text-[11.5px] font-bold text-blue-700">
        👆 {{ bi(
          'Kéo chuột qua một dải ô ngày (hoặc click ngày đầu → click ngày cuối) để mở form điều phối · Click mã chuyến để sửa · Click 🗑️ để xóa ô lịch điều phối',
          '日付セルをドラッグ（または開始日→終了日クリック）して配車登録 · 予約クリックで編集 · 🗑️で配車セル削除',
          'Drag across day cells (or click start → end) to dispatch · Click booking to edit · Click 🗑️ to delete dispatched cell'
        ) }}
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
      :allow-compact="true"
      :always-show-bar="true"
      :focus-label="bi('Ngày chọn ★', '選択日★', 'Target Date ★')"
    >
      <table class="tbl tbl-matrix" data-testid="tbl_dispatch_board">
        <thead>
          <tr>
            <th class="sticky left-0 z-10 min-w-[195px] sm:min-w-[235px] lg:min-w-[265px] bg-[#EFF6FF]!">
              {{ stickyColumnHeader }}
            </th>
            <th
              v-for="day in matrixDays"
              :key="day.iso"
              class="min-w-[96px] !text-center leading-tight"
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
              v-if="isNewCustomerAccountGroup(rowIdx, row)"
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
                        👥 {{ row.groupAccountCount || groupRowsOnPage(customerGroupKey(row)).length }} {{ bi('tài khoản', 'アカウント', 'accounts') }}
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
                class="text-center align-middle !py-1 !px-1 border-t-2 border-b select-none"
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
                  v-if="groupDayTripCount(customerGroupKey(row), gDayIdx) > 0"
                  class="inline-block px-1.5 py-0.2 rounded text-[9.5px] font-extrabold"
                  :class="row.profileType === 'corp'
                    ? 'bg-indigo-100 text-indigo-800'
                    : 'bg-teal-100 text-teal-800'"
                >
                  {{ groupDayTripCount(customerGroupKey(row), gDayIdx) }} {{ bi('chuyến', '便', 'tr') }}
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
                  isLastInCustomerAccountGroup(rowIdx, row) ? 'border-b-2 border-b-slate-300' : ''
                ]"
              >
                <div class="flex items-start justify-between gap-1.5">
                  <div class="min-w-0 flex-1">
                    <template v-if="rowKindOf(row) === 'mat_veh'">
                      <div class="flex items-center gap-1 flex-wrap">
                        <b>{{ row.plate }}</b>
                        <span class="badge text-[10px]">{{ row.branch }}</span>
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
                          {{ isLastInCustomerAccountGroup(rowIdx, row) ? '└' : '├' }}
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
                class="text-[11px] align-top !p-1.5 transition-colors select-none"
                :class="[
                  isCellSelected(rowUid(row), dayIdx)
                    ? 'nr-mat-cell-selected ring-1 ring-inset ring-blue-300 cursor-pointer'
                    : matrixCellClass(row, cell),
                  isDaySelectable(row, dayIdx) ? 'cursor-pointer' : 'cursor-not-allowed',
                  isLastInCustomerAccountGroup(rowIdx, row) ? 'border-b-2 border-b-slate-300' : ''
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

              <template v-else-if="rowKindOf(row) === 'mat_veh' && cell.maint">
                <div class="font-bold text-[10.5px]">
                  🔴 {{ maintTypeLabel(cell.maint.type) }}
                </div>
                <div class="text-[9.5px]">
                  {{ shortDate(cell.maint.from) }}→{{ shortDate(cell.maint.to) }}
                </div>
              </template>

              <template v-else-if="rowKindOf(row) === 'mat_veh' && (row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length">
                <div class="font-bold text-[10.5px]">
                  🔑 {{ bi('Nổ máy', '始動要', 'Warm-up') }} ({{ row.idleDays }}d)
                </div>
              </template>

              <template v-else-if="rowKindOf(row) === 'mat_drv' && cell.leave">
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
                  <div
                    class="nr-mat-trip-chip group cursor-pointer flex items-start justify-between gap-1"
                    :class="tripChipClass(bk)"
                    :title="bi('Click để sửa chuyến này', 'クリックして予約を編集', 'Click to edit booking')"
                    @mousedown.stop
                    @click.stop="emit('edit', bk.id)"
                  >
                    <div class="min-w-0 flex-1">
                      <b class="block leading-tight">
                        {{ bk.bookingNo || bk.id }} {{ (bk.passenger || '').split(' ')[0] }}
                        <span v-if="bk.mailSent && (bk.type !== 'fixed' || bk.status === 'sub_assigned')">✉️</span>
                        <span v-if="bk.status === 'sub_assigned'">🔄</span>
                      </b>
                      <div class="text-[10px] opacity-85">
                        <template v-if="rowKindOf(row) === 'mat_veh'">
                          {{ bk.driverName || '' }}
                        </template>
                        <template v-else-if="rowKindOf(row) === 'mat_drv'">
                          {{ bk.vehiclePlate || '' }}
                        </template>
                        <template v-else>
                          {{ [bk.vehiclePlate, bk.driverName].filter(Boolean).join(' · ') || (bk.start && bk.end ? `${bk.start}–${bk.end}` : '') }}
                        </template>
                      </div>
                    </div>
                    <button
                      v-if="isDeletableDispatchedTrip(bk)"
                      type="button"
                      class="w-4 h-4 rounded inline-flex items-center justify-center border-0 bg-transparent p-0 text-slate-400 hover:text-rose-600 hover:bg-rose-100/90 transition-colors cursor-pointer shrink-0 mt-0.5"
                      :data-testid="`btn_del_matrix_trip_${bk.id}_${cell.date}`"
                      :title="bi('Xóa ô lịch điều phối này', 'この配車セルを削除', 'Delete this dispatched schedule cell')"
                      @mousedown.stop
                      @click.stop="emit('deleteTrip', { booking: bk, cellDate: cell.date })"
                    >
                      <Trash2 class="w-3 h-3" />
                    </button>
                  </div>
                </div>
                <div v-if="rowKindOf(row) === 'mat_drv'" class="mt-1">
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
                <div v-if="(rowKindOf(row) === 'mat_cus' || rowKindOf(row) === 'mat_acc') && cell.monthlyOff" class="mt-0.5 text-[9.5px] font-bold text-[#0F766E]">
                  🏖️ {{ bi('Xe cố định nghỉ', '専属運休', 'Fixed car off') }}
                </div>
              </template>

              <template v-else-if="cell.monthlyOff">
                <div class="font-bold text-[10.5px]">🏖️ {{ bi('Báo nghỉ', '運休連絡', 'Reported Off') }}</div>
              </template>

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
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useNori } from '~/composables/useNori'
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

function dayMeta(iso: string): DayOffVisualMeta {
  return getDayOffVisualMeta(iso, lang.value)
}

function matrixHeaderClass(iso: string): string {
  if (iso === props.filterDate) return 'nr-mat-th-focus'
  const m = dayMeta(iso)
  if (m.isHoliday) return 'nr-mat-th-holiday'
  if (m.isSunday) return 'nr-mat-th-sunday'
  return ''
}

const scopeHeaderTitle = computed(() => {
  if (props.scope === 'mat_veh') return bi('🚘 Lưới 30 ngày · Theo Xe', '🚘 30日表 · 車両別', '🚘 30-Day Grid · By Vehicle')
  if (props.scope === 'mat_drv') return bi('👤 Lưới 30 ngày · Theo Tài xế', '👤 30日表 · 運転手別', '👤 30-Day Grid · By Driver')
  if (props.scope === 'mat_cus') return bi('🏢 Lưới 30 ngày · Theo Khách hàng', '🏢 30日表 · 顧客別', '🏢 30-Day Grid · By Customer')
  if (props.scope === 'mat_acc') return bi('👥 Lưới 30 ngày · Theo Tài khoản Khách hàng (Gom nhóm theo Khách hàng)', '👥 30日表 · 顧客アカウント別（顧客単位グループ）', '👥 30-Day Grid · By Customer Account (Grouped by Customer)')
  return bi('🌐 Lưới 30 ngày · Tất cả (Xe · Tài xế · Khách hàng)', '🌐 30日表 · すべて（車両・運転手・顧客）', '🌐 30-Day Grid · All (Vehicles · Drivers · Customers)')
})

const stickyColumnHeader = computed(() => {
  if (props.scope === 'mat_veh') return bi('🚘 Xe', '🚘 車両', '🚘 Vehicle')
  if (props.scope === 'mat_drv') return bi('👤 Tài xế', '👤 運転手', '👤 Driver')
  if (props.scope === 'mat_cus') return bi('🏢 Khách hàng', '🏢 顧客', '🏢 Customer')
  if (props.scope === 'mat_acc') return bi('👥 Tài khoản KH (Theo KH)', '👥 顧客アカウント（顧客順）', '👥 Customer Account (Grouped)')
  return bi('🌐 Đối tượng (Xe / TX / KH)', '🌐 対象（車両・運転手・顧客）', '🌐 Entity (Veh / Drv / Cus)')
})

function isDeletableDispatchedTrip(bk: MatrixTripCell): boolean {
  const st = (bk.status || '').trim().toLowerCase()
  const step = (bk.tripStep || 'waiting').trim().toLowerCase()
  return st !== 'completed' && st !== 'cancelled' && st !== 'rejected' && step !== 'done' && step !== 'onboard'
}

function rowKindOf(row: MatrixRowDto): MatrixEntityKind {
  if (row.rowKind) return row.rowKind
  return props.scope
}

function rowUid(row: MatrixRowDto): string {
  return `${rowKindOf(row)}:${row.id}`
}

function customerGroupKey(row: MatrixRowDto): string {
  return row.groupKey || row.customerProfileId || row.customer_id || row.customerCode || `ACC:${row.id}`
}

function isNewCustomerAccountGroup(idx: number, row: MatrixRowDto): boolean {
  if (rowKindOf(row) !== 'mat_acc') return false
  if (idx === 0) return true
  const prev = props.matrixRows[idx - 1]
  if (!prev || rowKindOf(prev) !== 'mat_acc') return true
  return customerGroupKey(prev) !== customerGroupKey(row)
}

function isLastInCustomerAccountGroup(idx: number, row: MatrixRowDto): boolean {
  if (rowKindOf(row) !== 'mat_acc') return false
  const next = props.matrixRows[idx + 1]
  if (!next || rowKindOf(next) !== 'mat_acc') return true
  return customerGroupKey(next) !== customerGroupKey(row)
}

function groupRowsOnPage(groupKey: string): MatrixRowDto[] {
  return props.matrixRows.filter(r => rowKindOf(r) === 'mat_acc' && customerGroupKey(r) === groupKey)
}

function groupDayTripCount(groupKey: string, dayIdx: number): number {
  const seen = new Set<string>()
  for (const r of props.matrixRows) {
    if (rowKindOf(r) !== 'mat_acc' || customerGroupKey(r) !== groupKey) continue
    const trips = r.cells[dayIdx]?.trips || []
    for (const bk of trips) {
      seen.add(bk.id || `${r.id}:${bk.bookingNo}`)
    }
  }
  return seen.size
}

function accountRoleLabel(role?: string): string {
  const r = (role || '').toUpperCase()
  if (r === 'R03') return bi('👔 Quản lý', '👔 管理者', '👔 Manager')
  if (r === 'R04') return bi('👤 Nhân viên', '👤 社員', '👤 Staff')
  if (r === 'R05') return bi('👤 Cá nhân', '👤 個人', '👤 Indiv')
  return r || 'KH'
}

function rowDisplayLabel(row: MatrixRowDto): string {
  const kind = rowKindOf(row)
  if (kind === 'mat_veh') return `🚘 ${row.plate || row.id}`
  if (kind === 'mat_drv') return `👤 ${row.name || row.id}`
  if (kind === 'mat_acc') return `👤 ${row.name || row.id}${row.customerCode ? ` (${row.customerCode})` : ''}`
  return `🏢 ${row.customer_name || row.name || row.id}`
}

function buildPrefillForRow(row: MatrixRowDto, startDate: string, endDate: string): DispatchPrefillPayload {
  const kind = rowKindOf(row)
  if (kind === 'mat_veh') {
    return {
      startDate,
      endDate,
      startTime: '08:00',
      endTime: '17:00',
      vehicleId: row.id,
      driverId: row.pairedDriverId || row.paired_driver_id || ''
    }
  }
  if (kind === 'mat_drv') {
    return {
      startDate,
      endDate,
      startTime: '08:00',
      endTime: '17:00',
      driverId: row.id,
      vehicleId: row.defaultVehicleId || row.default_vehicle_id || ''
    }
  }
  if (kind === 'mat_acc') {
    const cpid = row.customerProfileId || row.customer_id || ''
    return {
      startDate,
      endDate,
      startTime: '08:00',
      endTime: '17:00',
      cusSelect: cpid ? `PROF:${cpid}` : 'WALKIN',
      userId: row.id,
      passenger: row.name || '',
      guestPhone: row.phone || '',
      vehicleId: row.pairedVehicleId || '',
      driverId: row.pairedDriverId || ''
    }
  }
  return {
    startDate,
    endDate,
    startTime: '08:00',
    endTime: '17:00',
    cusSelect: `PROF:${row.id}`,
    passenger: row.customer_name || row.name || '',
    vehicleId: row.pairedVehicleId || '',
    driverId: row.pairedDriverId || ''
  }
}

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
  emit('dispatchRange', buildPrefillForRow(row, isoDate, isoDate))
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

function isDaySelectable(row: MatrixRowDto, idx: number): boolean {
  const cell = row.cells[idx]
  if (!cell) return false
  const kind = rowKindOf(row)
  if (kind === 'mat_veh' && cell.maint) return false
  if (kind === 'mat_drv' && cell.leave) return false
  return true
}

function clampSelectableIdx(row: MatrixRowDto, anchor: number, target: number): number {
  if (target === anchor) return anchor
  const step = target > anchor ? 1 : -1
  let lastValid = anchor
  for (let cur = anchor + step; step > 0 ? cur <= target : cur >= target; cur += step) {
    if (!isDaySelectable(row, cur)) break
    lastValid = cur
  }
  return lastValid
}

function computeRangeDates() {
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  const startDate = props.matrixDays[lo]?.iso || props.filterDate || TODAY
  const endDate = props.matrixDays[hi]?.iso || startDate
  return {
    startDate,
    endDate,
    count: hi - lo + 1
  }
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
    rangeSel.endIdx = clampSelectableIdx(row, rangeSel.anchorIdx, idx)
    commitRangeSelection()
    return
  }
  rangeSel.active = true
  rangeSel.rowKey = rKey
  rangeSel.rowLabel = rowDisplayLabel(row)
  rangeSel.anchorIdx = idx
  rangeSel.endIdx = idx
  rangeSel.isDragging = true
  rangeSel.isPinned = false
  rangeSel.prefillRow = row
}

function onCellMouseEnter(row: MatrixRowDto, idx: number): void {
  if (!rangeSel.active || (!rangeSel.isDragging && !rangeSel.isPinned)) return
  if (rangeSel.rowKey !== rowUid(row)) return
  rangeSel.endIdx = clampSelectableIdx(row, rangeSel.anchorIdx, idx)
}

function commitRangeSelection(): void {
  if (!rangeSel.active || !rangeSel.prefillRow) return
  const row = rangeSel.prefillRow
  const p = computeRangeDates()
  clearRangeSelection()
  emit('dispatchRange', buildPrefillForRow(row, p.startDate, p.endDate))
}

function onGlobalMouseUp(): void {
  if (!rangeSel.active || !rangeSel.isDragging) return
  rangeSel.isDragging = false
  if (rangeSel.anchorIdx !== rangeSel.endIdx) {
    commitRangeSelection()
  } else {
    rangeSel.isPinned = true
  }
}

function onGlobalKeyDown(e: KeyboardEvent): void {
  if (e.key === 'Escape' && rangeSel.active) {
    clearRangeSelection()
  }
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

function tripChipClass(bk: MatrixTripCell): string {
  const st = (bk.status || '').toLowerCase()
  const step = (bk.tripStep || '').toLowerCase()
  const col = (bk.colorState || '').toLowerCase()
  if (st === 'need_sub' || st === 'pending_corp' || col === 'yellow') return 'is-yellow'
  if (st === 'sub_assigned') return 'is-sub'
  if (col === 'keep') return 'is-keep'
  if (step === 'done') return 'is-done'
  return 'is-green'
}

function matrixCellClass(row: MatrixRowDto, cell: MatrixCell): string {
  const kind = rowKindOf(row)
  const meta = dayMeta(cell.date)
  const offBorder = meta.isHoliday
    ? ' border-x! border-x-rose-200/90!'
    : meta.isSunday
      ? ' border-x! border-x-red-200/75!'
      : ''
  if (kind === 'mat_veh') {
    if (cell.maint) return `nr-mat-cell-maint${offBorder}`
    if ((row.idleDays || 0) >= 5 && cell.date === TODAY && !cell.trips.length) return `nr-mat-cell-yellow text-[#92400E]${offBorder}`
  } else if (kind === 'mat_drv') {
    if (cell.leave) return `nr-mat-cell-leave${offBorder}`
    if (cell.uncheckin_alert) return `bg-rose-50! ring-2 ring-inset ring-rose-500${offBorder}`
  }
  if (!cell.trips.length) {
    if (cell.monthlyOff) return `nr-mat-cell-moff${offBorder}`
    if (meta.isHoliday) return 'nr-mat-cell-holiday'
    if (meta.isSunday) return 'nr-mat-cell-sunday'
    if (cell.date === props.filterDate) return 'nr-mat-cell-focus'
    return ''
  }
  if (cell.trips.some(x => x.status === 'need_sub' || x.colorState === 'yellow' || x.status === 'pending_corp')) {
    return `nr-mat-cell-yellow${offBorder}`
  }
  if (cell.trips.some(x => x.status === 'sub_assigned')) {
    return `nr-mat-cell-sub${offBorder}`
  }
  if (cell.trips.some(x => x.colorState === 'keep')) return `nr-mat-cell-keep${offBorder}`
  return `nr-mat-cell-green${offBorder}`
}
</script>
