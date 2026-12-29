<template>
  <div data-testid="section_avail_drivers_30d">
    <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 flex flex-wrap items-center justify-between gap-2.5 text-[12px]">
      <div class="flex flex-wrap items-center gap-2">
        <div class="inline-flex items-center p-0.5 rounded-lg bg-slate-200/85 border border-slate-300" data-testid="seg_avail_drv_mode">
          <button
            type="button"
            data-testid="btn_avail_drv_scale_day"
            class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
            :class="viewScale === 'day' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
            @click="switchScale('day')"
          >
            🕐 {{ bi('Xem theo Ngày (Khung giờ)', '日別表示（時間帯）', 'By Day (Hourly Slots)') }}
          </button>
          <button
            type="button"
            data-testid="btn_avail_drv_scale_month"
            class="px-2.5 py-1 rounded-md text-[11.5px] font-extrabold border-0 cursor-pointer transition-all"
            :class="viewScale === 'month' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600 hover:text-slate-900'"
            @click="switchScale('month')"
          >
            📅 {{ bi('Xem theo Tháng (Lưới 30 ngày)', '月間表示（30日表）', 'By Month (30-Day Grid)') }}
          </button>
        </div>

        <span class="font-extrabold text-slate-800">
          🧑‍✈️ {{ bi(
            `Tìm thấy ${summary.total_available_drivers} lái xe có lịch trống (${summary.free_on_start_date_count} trống ngày ${availFrom})`,
            `空き予定のある運転手 ${summary.total_available_drivers}名（${availFrom} 当日空き ${summary.free_on_start_date_count}名）`,
            `Found ${summary.total_available_drivers} driver(s) with availability (${summary.free_on_start_date_count} free on ${availFrom})`
          ) }}
        </span>
        <span class="badge ok">✅ {{ bi('Đã Check-in:', '出勤済:', 'Checked In:') }} {{ summary.checked_in_count }}</span>
        <span class="badge danger">🚨 {{ bi('Chưa Check-in:', '未出勤:', 'Not Checked In:') }} {{ summary.not_checked_in_count }}</span>
        <template v-if="viewScale === 'month'">
          <span
            data-testid="legend_avail_drv_holiday"
            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-[#FFE4E6] text-[#9F1239] border border-[#FDA4AF] text-[10.5px] font-extrabold"
          >
            🇻🇳 {{ bi('Ngày lễ VN', 'ベトナム祝日', 'VN Holiday') }}
          </span>
          <span
            data-testid="legend_avail_drv_sunday"
            class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-[#FEF2F2] text-[#DC2626] border border-[#FECACA] text-[10.5px] font-extrabold"
          >
            🔴 {{ bi('Chủ nhật (CN)', '日曜日', 'Sunday') }}
          </span>
        </template>
      </div>
      <div class="text-[11.5px] font-bold text-blue-700">
        👆 {{ bi(
          'Click tên lái xe để xem SĐT/GPS · Kéo chuột qua dải ô giờ/ngày trống (hoặc click ô đầu → ô cuối) để điều xe theo dải',
          '運転手クリックで電話・GPS表示 · 空きセルをドラッグ（または開始→終了クリック）で範囲配車',
          'Click driver name for phone/GPS · Drag across free hour/day cells (or click start → end) to dispatch range'
        ) }}
      </div>
    </div>

    <!-- Live Range Selection Floating Action Strip -->
    <div
      v-if="rangeSel.active"
      data-testid="bar_avail_drv_range_selection"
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
          ({{ bi('Di chuột & click ô kết thúc trên cùng hàng để chọn cả dải, hoặc mở form ngay', '同じ行の終了セルをクリックして範囲確定、または今すぐ配車フォームを開く', 'Move & click end cell on same row to complete range, or open form now') }})
        </span>
      </div>
      <div class="flex items-center gap-1.5">
        <button
          type="button"
          data-testid="btn_confirm_avail_drv_range"
          class="h-7 px-3 rounded-lg border-0 bg-white text-blue-700 hover:bg-blue-50 font-extrabold text-[11.5px] cursor-pointer transition-colors"
          @click="commitRangeSelection"
        >
          ＋ {{ bi('Mở form điều xe dải này', 'この範囲で配車フォームを開く', 'Dispatch Selected Range') }}
        </button>
        <button
          type="button"
          data-testid="btn_cancel_avail_drv_range"
          class="h-7 px-2.5 rounded-lg border border-white/35 bg-blue-700/60 hover:bg-blue-800 text-white font-bold text-[11.5px] cursor-pointer transition-colors"
          @click="clearRangeSelection"
        >
          ✕ {{ bi('Bỏ chọn', '解除', 'Cancel') }}
        </button>
      </div>
    </div>

    <!-- DRIVER MODE A: DAY VIEW WITH 24 HOURLY SLOTS (00h – 23h) -->
    <NoriDispatchTableScroll
      v-if="viewScale === 'day'"
      key="avail-drv-day"
      :allow-compact="true"
      :always-show-bar="true"
      :focus-label="bi('Khung giờ ★', '時間帯★', 'Slot ★')"
    >
      <table class="tbl tbl-matrix" data-testid="tbl_avail_drivers_day">
        <thead>
          <tr>
            <th class="sticky left-0 z-10 min-w-[255px] sm:min-w-[285px] !bg-[#EFF6FF]">
              {{ bi(`🧑‍✈️ Lái xe trống ngày ${availFrom} · GPS & Check-in`, `🧑‍✈️ ${availFrom} 空き運転手・GPS・出勤`, `🧑‍✈️ Free Drivers (${availFrom}) · GPS & Check-In`) }}
            </th>
            <th
              v-for="hr in AVAIL_HOURS"
              :key="hr.hour"
              class="min-w-[78px] !text-center"
              :class="isHourInSelectedRange(hr.hour) ? '!bg-[#1D4ED8] !text-white' : ''"
              :data-scroll-focus="isFirstSelectedHour(hr.hour) ? 'true' : undefined"
            >
              {{ hr.label }}{{ isHourInSelectedRange(hr.hour) ? ' ★' : '' }}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="!rows.length">
            <td colspan="25" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <tr v-for="drv in rows" :key="drv.id">
            <td
              class="sticky left-0 z-10 !bg-white cursor-pointer hover:!bg-blue-50/60 transition-colors"
              @click="openInspect(drv, drv.cells[0] || null)"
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
                  @click.stop="emitDispatch(drv.default_vehicle_id || '', drv.driver_id, availFrom, availFrom, availStart, availEnd)"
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
              :class="isCellSelected('day', drv.id, hr.hour)
                ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300'
                : hourCellClass(evalHourSlot(drv, hr.hour), hr.hour)"
              :data-testid="`cell_avail_drv_hr_${drv.id}_${hr.hour}`"
              @mousedown.prevent="onCellMouseDown($event, drv, hr.hour)"
              @mouseenter="onCellMouseEnter(drv, hr.hour)"
            >
              <template v-if="isCellSelected('day', drv.id, hr.hour)">
                <div class="font-extrabold text-[10px] text-white leading-tight">✓ {{ hr.label }}</div>
              </template>
              <template v-else-if="evalHourSlot(drv, hr.hour).status === 'LEAVE'">
                <div class="font-extrabold text-[9.5px] text-orange-900">🟠 {{ bi('Nghỉ', '休暇', 'Leave') }}</div>
              </template>
              <template v-else-if="evalHourSlot(drv, hr.hour).status === 'BUSY'">
                <div class="font-extrabold text-[9.5px] text-amber-950 truncate max-w-[56px] mx-auto">
                  🔒 {{ evalHourSlot(drv, hr.hour).label }}
                </div>
              </template>
              <template v-else-if="evalHourSlot(drv, hr.hour).status === 'MO_FREE'">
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
    </NoriDispatchTableScroll>

    <!-- DRIVER MODE B: MONTH VIEW WITH 30-DAY DRIVER AVAILABILITY MATRIX -->
    <NoriDispatchTableScroll
      v-else
      key="avail-drv-month"
      :allow-compact="true"
      :always-show-bar="true"
      :focus-label="bi('Ngày chọn ★', '選択日★', 'Target Date ★')"
    >
      <table class="tbl tbl-matrix" data-testid="tbl_avail_drivers_30d">
        <thead>
          <tr>
            <th class="sticky left-0 z-10 min-w-[245px] sm:min-w-[280px] !bg-[#EFF6FF]">
              {{ bi('🧑‍✈️ Lái xe trống · GPS & Check-in', '🧑‍✈️ 空き運転手 · GPS・出勤状況', '🧑‍✈️ Available Driver · GPS & Check-In') }}
            </th>
            <th
              v-for="day in days"
              :key="day.iso"
              class="min-w-[92px] !text-center leading-tight"
              :class="availHeaderClass(day.iso)"
              :title="buildDayColumnTooltip(day.iso, lang)"
              :data-holiday="dayMeta(day.iso).isHoliday ? 'true' : undefined"
              :data-sunday="dayMeta(day.iso).isSunday ? 'true' : undefined"
              :data-scroll-focus="day.iso === availFrom ? 'true' : undefined"
            >
              <div class="flex items-center justify-center gap-1">
                <span>{{ day.label }}</span>
                <span class="text-[10px] opacity-85">({{ dayMeta(day.iso).weekdayShort }})</span>
                <span v-if="day.iso === availFrom">★</span>
              </div>
              <div
                v-if="dayMeta(day.iso).isHoliday"
                class="mt-0.5 inline-flex items-center gap-0.5 px-1.5 py-0.1 rounded text-[9.5px] font-extrabold"
                :class="day.iso === availFrom ? 'bg-rose-500 text-white' : 'bg-rose-600/15 text-[#9F1239]'"
              >
                🇻🇳 {{ dayMeta(day.iso).holidayShortLabel }}
              </div>
            </th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="!rows.length">
            <td colspan="31" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <tr v-for="drv in rows" :key="drv.id">
            <td
              class="sticky left-0 z-10 !bg-white cursor-pointer hover:!bg-blue-50/60 transition-colors"
              :data-testid="`cell_avail_drv_info_${drv.id}`"
              @click="openInspect(drv, drv.cells[0] || null)"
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

              <div class="mt-1 text-[11px] text-slate-700 leading-snug">
                <div class="truncate font-medium" :title="drv.gps_address">📍 {{ drv.gps_address }}</div>
                <div class="text-[10px] text-slate-500">
                  GPS: {{ drv.gps_lat.toFixed(4) }}, {{ drv.gps_lng.toFixed(4) }}
                  <template v-if="drv.default_plate"> · 🚘 {{ drv.default_plate }}</template>
                </div>
              </div>

              <div class="mt-1 flex items-center gap-1 flex-wrap">
                <template v-if="revealedPhones[drv.id]">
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
                    @click.stop="copyPhone(drv.phone)"
                  >
                    📋
                  </button>
                </template>
                <button
                  v-else
                  type="button"
                  class="inline-flex items-center gap-1 px-2 py-0.5 rounded-md bg-blue-50 hover:bg-blue-100 text-blue-700 border border-blue-200 text-[10.5px] font-bold cursor-pointer"
                  @click.stop="revealedPhones[drv.id] = true"
                >
                  👆 {{ bi('Click xem SĐT nhân viên', 'クリックで電話番号表示', 'Click to view phone') }}
                </button>
              </div>
            </td>

            <td
              v-for="(cell, dayIdx) in drv.cells"
              :key="cell.date"
              class="text-[11px] align-top !p-1.5 cursor-pointer transition-colors select-none"
              :class="isCellSelected('month', drv.id, dayIdx)
                ? '!bg-blue-600 !text-white ring-1 ring-inset ring-blue-300'
                : dayCellClass(cell)"
              :data-testid="`cell_avail_drv_${drv.id}_${cell.date}`"
              @mousedown.prevent="onCellMouseDown($event, drv, dayIdx)"
              @mouseenter="onCellMouseEnter(drv, dayIdx)"
            >
              <template v-if="isCellSelected('month', drv.id, dayIdx)">
                <div class="font-extrabold text-[10.5px] text-white">✓ {{ shortDate(cell.date) }}</div>
                <div class="text-[9.5px] text-blue-100">{{ bi('Đã chọn', '選択中', 'Selected') }}</div>
              </template>
              <template v-else>
                <div
                  v-if="dayMeta(cell.date).isHoliday"
                  class="mb-0.5 inline-flex items-center gap-0.5 px-1 py-0.1 rounded bg-[#FFE4E6] text-[#9F1239] border border-[#FDA4AF] text-[9px] font-extrabold"
                  :title="dayMeta(cell.date).holidayFullName"
                >
                  🇻🇳 {{ dayMeta(cell.date).holidayShortLabel }}
                </div>
                <div
                  v-else-if="dayMeta(cell.date).isSunday"
                  class="mb-0.5 inline-flex items-center px-1 py-0.1 rounded bg-[#FEF2F2] text-[#DC2626] border border-[#FECACA] text-[9px] font-extrabold"
                >
                  {{ dayMeta(cell.date).weekdayShort }}
                </div>
                <template v-if="cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE'">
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
              </template>

              <div
                v-if="cell.checked_in && !isCellSelected('month', drv.id, dayIdx)"
                class="mt-0.5 text-[9.5px] font-bold text-emerald-800"
              >
                ✅ CI {{ (cell.checkin_time || '').slice(0, 5) }}
              </div>
              <div
                v-else-if="cell.date === TODAY && !isCellSelected('month', drv.id, dayIdx)"
                class="mt-0.5 text-[9.5px] font-extrabold text-rose-700"
              >
                🚨 {{ bi('Chưa CI', '未出勤', 'No CI') }}
              </div>
            </td>
          </tr>
        </tbody>
      </table>
    </NoriDispatchTableScroll>

    <!-- Modal: Available Driver Employee Phone, Live GPS & Check-In Inspect -->
    <div
      v-if="inspectedDrv"
      class="nr-modal-backdrop"
      data-testid="dlg_avail_driver_phone"
      @click.self="inspectedDrv = null"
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
                {{ inspectedDrv.driver.name }} · {{ inspectedDrv.driver.driver_id }} ({{ inspectedDrv.driver.branch }})
              </div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" @click="inspectedDrv = null">
            <X class="w-4 h-4" />
          </button>
        </div>

        <div class="nr-modal-body space-y-3">
          <div class="p-3.5 rounded-xl bg-blue-50 border border-blue-300 flex flex-wrap items-center justify-between gap-2.5">
            <div>
              <div class="text-[11px] font-extrabold uppercase tracking-wide text-blue-700">
                {{ bi('Số điện thoại nhân viên lái xe', '運転手社員の電話番号', 'Employee Phone Number') }}
              </div>
              <div class="text-[20px] font-extrabold text-blue-950 tracking-tight" data-testid="lbl_inspected_driver_phone">
                📞 {{ inspectedDrv.driver.phone || '—' }}
              </div>
            </div>
            <div class="flex items-center gap-2">
              <a
                v-if="inspectedDrv.driver.phone"
                :href="`tel:${cleanTel(inspectedDrv.driver.phone)}`"
                class="btn btn-sm btn-primary !h-9 !px-3.5"
                data-testid="btn_call_inspected_driver"
              >
                📞 {{ bi('Gọi ngay', '電話する', 'Call Now') }}
              </a>
              <button
                v-if="inspectedDrv.driver.phone"
                type="button"
                class="btn btn-sm !h-9 !px-3 !bg-white"
                @click="copyPhone(inspectedDrv.driver.phone)"
              >
                📋 {{ bi('Copy SĐT', 'コピー', 'Copy') }}
              </button>
            </div>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-[12.5px]">
            <div class="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
              <div class="text-[11px] font-bold text-slate-500">{{ bi('Trạng thái Check-in App', 'アプリ出勤状況', 'App Check-In Status') }}</div>
              <div v-if="inspectedDrv.driver.checked_in" class="font-extrabold text-emerald-700">
                ✅ {{ bi(`Đã Check-in lúc ${inspectedDrv.driver.checkin_time}`, `${inspectedDrv.driver.checkin_time} チェックイン済`, `Checked in at ${inspectedDrv.driver.checkin_time}`) }}
              </div>
              <div v-else class="font-extrabold text-rose-600">
                🚨 {{ bi('Chưa Check-in hôm nay', '本日未チェックイン', 'Not Checked In Today') }}
              </div>
              <div class="text-[11.5px] text-slate-600">
                {{ bi('Bằng lái:', '免許:', 'License:') }} <b>{{ inspectedDrv.driver.license_class }}</b>
                · {{ (inspectedDrv.driver.langs || []).join(', ') }}
              </div>
            </div>

            <div class="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
              <div class="text-[11px] font-bold text-slate-500">{{ bi('Xe gắn kèm & Ngày chọn', '担当車両・選択日', 'Paired Vehicle & Selected Date') }}</div>
              <div class="font-extrabold text-slate-900">
                🚘 {{ inspectedDrv.driver.default_plate || bi('Chưa gán xe', '車両未割当', 'Unassigned') }}
              </div>
              <div class="text-[11.5px] text-slate-600">
                📅 {{ inspectedDrv.selectedDate }} ·
                <b :class="inspectedDrv.cell?.is_free !== false ? 'text-emerald-700' : 'text-amber-700'">
                  {{ inspectedDrv.cell?.is_free !== false ? bi('Đang trống lịch', '空き可能', 'Available') : bi('Đã có lịch chạy', '予定あり', 'Has Schedule') }}
                </b>
              </div>
              <div
                v-if="inspectedDrv.cell?.busy_slots && inspectedDrv.cell.busy_slots.length"
                class="text-[11px] text-slate-600 pt-0.5"
              >
                {{ bi('Khung bận:', '既存予定:', 'Busy slots:') }} {{ inspectedDrv.cell.busy_slots.join(', ') }}
              </div>
            </div>
          </div>

          <div class="p-3 rounded-xl bg-white border border-slate-200 space-y-1 text-[12.5px]">
            <div class="text-[11px] font-bold text-slate-500">{{ bi('Vị trí GPS hiện tại của Lái xe / Xe', '現在のGPS位置情報', 'Live GPS Location') }}</div>
            <div class="font-semibold text-slate-900">📍 {{ inspectedDrv.driver.gps_address }}</div>
            <div class="flex flex-wrap items-center justify-between gap-2 text-[11.5px] text-slate-500">
              <span>GPS: {{ inspectedDrv.driver.gps_lat.toFixed(5) }}, {{ inspectedDrv.driver.gps_lng.toFixed(5) }}</span>
              <a
                :href="`https://www.google.com/maps?q=${inspectedDrv.driver.gps_lat},${inspectedDrv.driver.gps_lng}`"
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
          <button type="button" class="btn nr-btn-cancel" @click="inspectedDrv = null">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
          </button>
          <button
            v-if="inspectedDrv.cell?.is_free !== false"
            type="button"
            class="btn btn-primary nr-btn-submit"
            data-testid="btn_dispatch_inspected_driver"
            @click="dispatchFromInspectModal"
          >
            <CalendarPlus class="w-4 h-4 shrink-0" />
            <span>{{ bi(`＋ Điều phối lái xe ngày ${inspectedDrv.selectedDate}`, `＋ ${inspectedDrv.selectedDate} にこの運転手で配車`, `＋ Dispatch on ${inspectedDrv.selectedDate}`) }}</span>
          </button>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, reactive, ref, watch } from 'vue'
import { CalendarPlus, CarFront, X } from 'lucide-vue-next'
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useNori } from '~/composables/useNori'
import {
  buildDayColumnTooltip,
  getDayOffVisualMeta,
  type DayOffVisualMeta
} from '~/lib/vnHolidays'
import {
  AVAIL_HOURS,
  cleanTel,
  parseClockMinutes,
  type AvailDriverCellDto,
  type AvailDriverRowDto,
  type AvailDrvSummaryDto,
  type DayColumnHeader,
  type DispatchPrefillPayload,
  type EvaluatedHourSlot
} from '~/types/dispatch'

const props = defineProps<{
  viewScale: 'day' | 'month'
  availFrom: string
  availStart: string
  availEnd: string
  timeInvalid: boolean
  summary: AvailDrvSummaryDto
  rows: AvailDriverRowDto[]
  days: DayColumnHeader[]
}>()

const emit = defineEmits<{
  'update:viewScale': [mode: 'day' | 'month']
  'editBooking': [id: string]
  'dispatchRange': [payload: DispatchPrefillPayload]
}>()

const { TODAY, lang, bi, shortDate, msgText, toast } = useNori()

function dayMeta(iso: string): DayOffVisualMeta {
  return getDayOffVisualMeta(iso, lang.value)
}

function availHeaderClass(iso: string): string {
  if (iso === props.availFrom) return '!bg-[#1D4ED8] !text-white'
  const m = dayMeta(iso)
  if (m.isHoliday) return '!bg-[#FFE4E6] !text-[#9F1239] !border-b-2 !border-b-[#F43F5E]'
  if (m.isSunday) return '!bg-[#FEF2F2] !text-[#DC2626] !border-b-2 !border-b-[#FCA5A5]'
  return ''
}

const revealedPhones = reactive<Record<string, boolean>>({})
const inspectedDrv = ref<{
  driver: AvailDriverRowDto
  cell: AvailDriverCellDto | null
  selectedDate: string
} | null>(null)

const rangeSel = reactive({
  active: false,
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

watch(
  () => [props.viewScale, props.availFrom, props.availStart, props.availEnd, props.rows],
  () => {
    if (!rangeSel.isDragging || !props.rows.some(r => r.id === rangeSel.rowId)) {
      clearRangeSelection()
    }
  }
)

function switchScale(mode: 'day' | 'month'): void {
  if (props.viewScale === mode) return
  clearRangeSelection()
  emit('update:viewScale', mode)
}

function openInspect(drv: AvailDriverRowDto, cell: AvailDriverCellDto | null): void {
  revealedPhones[drv.id] = true
  inspectedDrv.value = {
    driver: drv,
    cell,
    selectedDate: cell?.date || props.availFrom || TODAY
  }
}

async function copyPhone(phone: string): Promise<void> {
  if (typeof window === 'undefined' || !navigator.clipboard) return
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

function dispatchFromInspectModal(): void {
  const ctx = inspectedDrv.value
  if (!ctx) return
  const d = ctx.selectedDate || props.availFrom || TODAY
  const drvId = ctx.driver.driver_id
  const vehId = ctx.driver.default_vehicle_id || ''
  inspectedDrv.value = null
  emitDispatch(vehId, drvId, d, d, props.availStart || '08:00', props.availEnd || '17:00')
}

function isHourInSelectedRange(hour: number): boolean {
  if (props.timeInvalid) return false
  const st = parseClockMinutes(props.availStart || '08:00', 480)
  const et = parseClockMinutes(props.availEnd || '17:00', 1020)
  return hour * 60 < et && (hour + 1) * 60 > st
}

function isFirstSelectedHour(hour: number): boolean {
  const st = parseClockMinutes(props.availStart || '08:00', 480)
  return Math.floor(st / 60) === hour
}

function evalHourSlot(drv: AvailDriverRowDto, hour: number): EvaluatedHourSlot {
  const cell = drv.cells[0]
  if (!cell) return { status: 'FREE', label: '🟢', sub: '', trip: null }
  if (cell.state === 'LEAVE' || cell.leave) return { status: 'LEAVE', label: 'Nghỉ', sub: '', trip: null }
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

function hourCellClass(slot: EvaluatedHourSlot, hour: number): string {
  if (slot.status === 'LEAVE') return '!bg-orange-50/90'
  if (slot.status === 'BUSY') return '!bg-amber-50/90 hover:!bg-amber-100/80'
  if (slot.status === 'MO_FREE') return '!bg-teal-50/90 hover:!bg-teal-100/85'
  return isHourInSelectedRange(hour)
    ? '!bg-emerald-100/85 hover:!bg-emerald-200/80'
    : '!bg-emerald-50/55 hover:!bg-emerald-100/75'
}

function dayCellClass(cell: AvailDriverCellDto): string {
  const meta = dayMeta(cell.date)
  if (cell.state === 'LEAVE') return '!bg-orange-50/80'
  if (meta.isHoliday) {
    return (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE' || cell.state === 'FREE_SLOT')
      ? '!bg-[#FFF1F2] hover:!bg-[#FFE4E6]/85 !border-x !border-x-rose-300/85'
      : '!bg-rose-50/65 !border-x !border-x-rose-300/85'
  }
  if (meta.isSunday) {
    return (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE' || cell.state === 'FREE_SLOT')
      ? '!bg-[#FEF2F2]/85 hover:!bg-[#FEE2E2]/80 !border-x !border-x-red-200/80'
      : '!bg-red-50/50 !border-x !border-x-red-200/80'
  }
  if (cell.state === 'FREE' || cell.state === 'MONTHLY_OFF_FREE') return '!bg-emerald-50 hover:!bg-emerald-100/80'
  if (cell.state === 'FREE_SLOT') return '!bg-teal-50/70 hover:!bg-teal-100/70'
  return '!bg-slate-100/80'
}

function clearRangeSelection(): void {
  rangeSel.active = false
  rangeSel.isDragging = false
  rangeSel.isPinned = false
  rangeSel.rowId = ''
}

function isCellSelected(scale: 'day' | 'month', rowId: string, idx: number): boolean {
  if (!rangeSel.active || rangeSel.scale !== scale || rangeSel.rowId !== rowId) return false
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  return idx >= lo && idx <= hi
}

function isIdxFree(drv: AvailDriverRowDto, scale: 'day' | 'month', idx: number): boolean {
  if (scale === 'day') {
    const s = evalHourSlot(drv, idx)
    return s.status === 'FREE' || s.status === 'MO_FREE'
  }
  return Boolean(drv.cells[idx]?.is_free)
}

function clampFreeIdx(drv: AvailDriverRowDto, scale: 'day' | 'month', anchor: number, target: number): number {
  if (target === anchor) return anchor
  const step = target > anchor ? 1 : -1
  let lastFree = anchor
  for (let cur = anchor + step; step > 0 ? cur <= target : cur >= target; cur += step) {
    if (!isIdxFree(drv, scale, cur)) break
    lastFree = cur
  }
  return lastFree
}

function computeRangeParams() {
  const lo = Math.min(rangeSel.anchorIdx, rangeSel.endIdx)
  const hi = Math.max(rangeSel.anchorIdx, rangeSel.endIdx)
  const count = hi - lo + 1
  if (rangeSel.scale === 'day') {
    const d = props.availFrom || TODAY
    return {
      startDate: d,
      endDate: d,
      startTime: `${String(lo).padStart(2, '0')}:00`,
      endTime: hi >= 23 ? '23:55' : `${String(hi + 1).padStart(2, '0')}:00`,
      count
    }
  }
  const sd = props.days[lo]?.iso || props.availFrom || TODAY
  const ed = props.days[hi]?.iso || sd
  return {
    startDate: sd,
    endDate: ed,
    startTime: props.availStart || '08:00',
    endTime: props.availEnd || '17:00',
    count
  }
}

const rangeSummary = computed(() => {
  if (!rangeSel.active) return { countLabel: '', windowLabel: '' }
  const p = computeRangeParams()
  if (rangeSel.scale === 'day') {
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

function onCellMouseDown(e: MouseEvent, drv: AvailDriverRowDto, idx: number): void {
  if (e.button !== 0) return
  const scale = props.viewScale
  if (!isIdxFree(drv, scale, idx)) {
    clearRangeSelection()
    if (scale === 'day') {
      const slot = evalHourSlot(drv, idx)
      if (slot.status === 'BUSY' && slot.trip?.id) {
        emit('editBooking', slot.trip.id)
      }
    } else {
      openInspect(drv, drv.cells[idx] || null)
    }
    return
  }

  if (rangeSel.active && rangeSel.isPinned && rangeSel.scale === scale && rangeSel.rowId === drv.id) {
    rangeSel.endIdx = clampFreeIdx(drv, scale, rangeSel.anchorIdx, idx)
    commitRangeSelection()
    return
  }

  rangeSel.active = true
  rangeSel.scale = scale
  rangeSel.rowId = drv.id
  rangeSel.rowLabel = `🧑‍✈️ ${drv.name}`
  rangeSel.vehicleId = drv.default_vehicle_id || ''
  rangeSel.driverId = drv.driver_id
  rangeSel.anchorIdx = idx
  rangeSel.endIdx = idx
  rangeSel.isDragging = true
  rangeSel.isPinned = false
}

function onCellMouseEnter(drv: AvailDriverRowDto, idx: number): void {
  if (!rangeSel.active || (!rangeSel.isDragging && !rangeSel.isPinned)) return
  if (rangeSel.scale !== props.viewScale || rangeSel.rowId !== drv.id) return
  rangeSel.endIdx = clampFreeIdx(drv, props.viewScale, rangeSel.anchorIdx, idx)
}

function emitDispatch(vehId: string, drvId: string, sd: string, ed: string, st: string, et: string): void {
  emit('dispatchRange', {
    vehicleId: vehId,
    driverId: drvId,
    startDate: sd,
    endDate: ed,
    startTime: st,
    endTime: et
  })
}

function commitRangeSelection(): void {
  if (!rangeSel.active) return
  const p = computeRangeParams()
  const vehId = rangeSel.vehicleId
  const drvId = rangeSel.driverId
  clearRangeSelection()
  emitDispatch(vehId, drvId, p.startDate, p.endDate, p.startTime, p.endTime)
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
</script>
