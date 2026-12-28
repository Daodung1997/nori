<template>
  <div class="space-y-4" data-testid="tab_billing_car_activity">
    <!-- Top Action Toolbar (Excel .xlsx export + Sync from Dispatch) -->
    <div class="rounded-xl border border-slate-200 bg-slate-50 p-3 flex flex-wrap items-center justify-between gap-2.5">
      <div class="text-[12px] text-slate-700">
        📊 <b>{{ bi('Mẫu số 2 — Báo cáo Hoạt động của Xe (Details of Car Activity & Sheet E VETC):', '様式2 — 車両稼働明細表 (Details 24-23 & VETC):', 'Template 2 — Details of Car Activity & VETC Sheet E:') }}</b>
        {{ bi(
          'Bố cục chuẩn bảng tính Excel khách hàng. Xuất trọn bộ file Excel (.xlsx) gồm 3 sheet có công thức tự động.',
          '顧客指定Excelレイアウト。数式付き3シートExcel (.xlsx) をそのまま出力します。',
          'Authentic customer Excel layout. Exports full 3-sheet Excel (.xlsx) with live formulas.'
        ) }}
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-sm !h-8.5"
          :disabled="syncing"
          data-testid="btn_sync_activity_from_dispatch"
          @click="emit('syncFromDispatch')"
        >
          <RefreshCw class="w-3.5 h-3.5 shrink-0" :class="{ 'animate-spin': syncing }" />
          <span>{{ bi('Đồng bộ từ Điều phối & ODO', '配車・ODOから自動集計', 'Sync from Dispatch & ODO') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm btn-primary !h-8.5"
          data-testid="btn_export_car_activity_xlsx"
          @click="emit('exportMonthlyXlsx')"
        >
          <FileSpreadsheet class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất Excel (.xlsx)', 'Excel出力 (.xlsx)', 'Export Excel (.xlsx)') }}</span>
        </button>
      </div>
    </div>

    <!-- Authentic `Details of Car Activity` Sheet Container matching `YOMIURI SHIMBUN ( Innova 29E 440.32)new.xls` -->
    <div class="bg-white border border-slate-300 rounded-xl shadow-xs p-4 md:p-6 space-y-4 font-serif text-slate-950">
      <!-- Sheet Title + ROP Cutoff Note -->
      <div class="flex flex-wrap items-baseline justify-between gap-2">
        <div class="hidden sm:block w-[180px]" />
        <h2 class="text-[20px] font-bold tracking-wide text-center flex-1">
          Details of Car Activity
        </h2>
        <div class="text-[13px] font-bold italic text-blue-700 text-right min-w-[180px]">
          ROP từ {{ bundle.terms.cutoff_start_day }}-{{ bundle.terms.cutoff_end_day }} hàng tháng
        </div>
      </div>

      <!-- Customer, Car No, Contract No & 3-Column Working Time / Km Quota Block (Rows 3-7 of Excel) -->
      <div class="grid grid-cols-1 lg:grid-cols-12 gap-3 text-[13px] border border-slate-300 rounded-lg p-3 bg-slate-50/40">
        <!-- Col 1 (4/12): Customer & Daily Time -->
        <div class="lg:col-span-4 space-y-1.5">
          <div>
            <span class="text-slate-700">Customer's name :</span>
            <b class="ml-2 text-[14px]">{{ bundle.terms.customer_name }}</b>
          </div>
          <div class="pt-1">
            <div class="font-bold underline text-slate-900">Daily time</div>
            <div class="grid grid-cols-12 max-w-[230px] pt-0.5">
              <span class="col-span-6 text-slate-700">Start time</span>
              <b class="col-span-4 text-right font-mono">{{ bundle.terms.weekday_start_time }}</b>
              <span class="col-span-2 pl-1.5">h</span>
            </div>
            <div class="grid grid-cols-12 max-w-[230px]">
              <span class="col-span-6 text-slate-700">Endtime</span>
              <b class="col-span-4 text-right font-mono">{{ bundle.terms.weekday_end_time }}</b>
              <span class="col-span-2 pl-1.5">h</span>
            </div>
          </div>
        </div>

        <!-- Col 2 (4/12): Car No & Sunday / National Day Time -->
        <div class="lg:col-span-4 space-y-1.5">
          <div>
            <span class="text-slate-700">Car No</span>
            <b class="ml-2 text-[14px]">{{ bundle.terms.vehicle_model }} &nbsp;{{ bundle.terms.plate_no }}</b>
          </div>
          <div class="pt-1">
            <div class="font-bold underline text-slate-900">Sunday &amp; National day</div>
            <div class="grid grid-cols-12 max-w-[230px] pt-0.5">
              <span class="col-span-6 text-slate-700">Start time</span>
              <b class="col-span-4 text-right font-mono">{{ bundle.terms.weekend_start_time }}</b>
              <span class="col-span-2 pl-1.5">h</span>
            </div>
            <div class="grid grid-cols-12 max-w-[230px]">
              <span class="col-span-6 text-slate-700">Endtime</span>
              <b class="col-span-4 text-right font-mono">{{ bundle.terms.weekend_end_time }}</b>
              <span class="col-span-2 pl-1.5">h</span>
            </div>
          </div>
        </div>

        <!-- Col 3 (4/12): Contract No & Km / month + Sun, Nat(100) + Total km -->
        <div class="lg:col-span-4 space-y-1.5">
          <div>
            <span class="text-slate-700">Contract No</span>
            <b class="ml-3 text-[14px]">{{ bundle.terms.cca_no || bundle.terms.contract_id }}</b>
          </div>
          <div class="pt-1 space-y-0.5 max-w-[280px]">
            <div class="grid grid-cols-12 items-center">
              <span class="col-span-6 font-semibold">Km / month</span>
              <b class="col-span-4 text-right font-mono bg-yellow-200 border border-slate-400 px-1.5 py-0.5">
                {{ fmtNum(calc.monthly_km_quota) }}
              </b>
              <span class="col-span-2 pl-1.5">km</span>
            </div>
            <div class="grid grid-cols-12 items-center">
              <span class="col-span-6 text-slate-700">Sun, Nat({{ bundle.terms.sunday_holiday_extra_km }})</span>
              <span class="col-span-4 text-right font-mono px-1.5">{{ fmtNum(calc.extra_holiday_sunday_km) }}</span>
              <span class="col-span-2 pl-1.5">km</span>
            </div>
            <div class="grid grid-cols-12 items-center border-t border-slate-300 pt-0.5">
              <span class="col-span-6 font-bold">Total km</span>
              <b class="col-span-4 text-right font-mono px-1.5">{{ fmtNum(calc.effective_km_quota) }}</b>
              <span class="col-span-2 pl-1.5">km</span>
            </div>
          </div>
        </div>
      </div>

      <!-- Main Activity Matrix with Exact 2-Tier Merged Headers (`Details 24-23` Rows 11-12) -->
      <NoriDispatchTableScroll>
        <table class="w-full border-collapse border border-slate-800 text-[12px] font-sans" data-testid="tbl_car_activity_24_23">
          <thead>
            <tr class="bg-slate-100 text-slate-900 font-bold text-center">
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 whitespace-nowrap">
                <div>Ngày / Tháng</div>
                <div class="font-semibold text-[11px]">Date</div>
              </th>
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 w-[50px]">
                Thứ
              </th>
              <th colspan="3" class="border border-slate-700 px-2 py-1">
                T.gian làm việc - Working time
              </th>
              <th colspan="3" class="border border-slate-700 px-2 py-1">
                Cây số xe chạy - Number of KM
              </th>
              <th colspan="3" class="border border-slate-700 px-2 py-1">
                Cầu phà bến bãi
              </th>
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 w-[66px]">
                Over<br>night
              </th>
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 w-[76px]">
                Air<br>conditional<br>(hr)
              </th>
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 w-[68px]">
                National<br>day
              </th>
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 min-w-[115px]">
                Note &amp; Sunday
              </th>
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 w-[82px]" :title="bi('Đối soát ODO đầu ngày sau trừ ODO cuối ngày này (Cột P trong Excel)', '翌日開始ODO - 当日終了ODO', 'Next day start ODO minus today end ODO')">
                Chênh<br>ODO đêm
              </th>
              <th rowspan="2" class="border border-slate-700 px-2 py-1.5 no-print w-[112px]">
                {{ bi('Thao tác', '操作', 'Actions') }}
              </th>
            </tr>
            <tr class="bg-slate-50 text-slate-800 font-bold text-center text-[11px]">
              <th class="border border-slate-700 px-1.5 py-1 whitespace-nowrap">Bắt đầu<br><span class="font-normal">Beginning</span></th>
              <th class="border border-slate-700 px-1.5 py-1 whitespace-nowrap">Kết thúc<br><span class="font-normal">Ending</span></th>
              <th class="border border-slate-700 px-1.5 py-1 whitespace-nowrap">Giờ<br><span class="font-normal">Over Time</span></th>
              <th class="border border-slate-700 px-1.5 py-1 whitespace-nowrap">Bắt đầu<br><span class="font-normal">At departure</span></th>
              <th class="border border-slate-700 px-1.5 py-1 whitespace-nowrap">Kết thúc<br><span class="font-normal">At destination</span></th>
              <th class="border border-slate-700 px-1.5 py-1 whitespace-nowrap">Cự ly<br><span class="font-normal">Distance</span></th>
              <th class="border border-slate-700 px-1.5 py-1">Car parking fee,<br>bridge toll fee</th>
              <th class="border border-slate-700 px-1.5 py-1 bg-yellow-100/80 text-red-700 w-[72px]">ACV</th>
              <th class="border border-slate-700 px-1.5 py-1 w-[78px]">VETC</th>
            </tr>
          </thead>

          <tbody>
            <tr
              v-for="d in bundle.activity_days"
              :key="d.date_iso"
              :class="rowBgClass(d)"
            >
              <td class="border border-slate-600 px-2 py-1 text-center whitespace-nowrap font-semibold">
                {{ d.date_dmy }}
              </td>
              <td
                class="border border-slate-600 px-1.5 py-1 text-center font-bold"
                :class="d.is_sunday_calendar ? 'bg-[#00CC00] text-slate-950' : ''"
              >
                {{ d.weekday_short }}
              </td>
              <td class="border border-slate-600 px-1.5 py-1 text-center font-mono">
                {{ d.work_start_time || '' }}
              </td>
              <td class="border border-slate-600 px-1.5 py-1 text-center font-mono">
                {{ d.work_end_time || '' }}
              </td>
              <td class="border border-slate-600 px-2 py-1 text-right font-mono">
                <span v-if="d.work_start_time || d.odo_end_km > 0" :class="d.overtime_minutes > 0 ? 'font-extrabold text-amber-900' : 'text-slate-600'">
                  {{ d.overtime_hms }}
                </span>
              </td>
              <td class="border border-slate-600 px-2 py-1 text-right font-mono">
                {{ d.odo_start_km > 0 ? fmtNum(d.odo_start_km) : '' }}
              </td>
              <td class="border border-slate-600 px-2 py-1 text-right font-mono">
                {{ d.odo_end_km > 0 ? fmtNum(d.odo_end_km) : '' }}
              </td>
              <td class="border border-slate-600 px-2 py-1 text-right font-mono font-bold">
                {{ (d.work_start_time || d.odo_end_km > 0) ? fmtNum(d.distance_km) : (d.is_sunday_calendar ? '' : '0') }}
              </td>
              <td class="border border-slate-600 px-2 py-1 text-right font-mono">
                {{ d.parking_bridge_fee_vnd > 0 ? fmtNum(d.parking_bridge_fee_vnd) : '' }}
              </td>
              <td
                class="border border-slate-600 px-2 py-1 text-right font-mono"
                :class="!d.is_sunday_calendar ? 'bg-yellow-50/75 text-red-700 font-bold' : ''"
              >
                {{ d.acv_airport_fee_vnd > 0 ? fmtNum(d.acv_airport_fee_vnd) : '' }}
              </td>
              <td class="border border-slate-600 px-2 py-1 text-right font-mono font-bold text-indigo-950">
                {{ d.vetc_ex_vat_vnd > 0 ? fmtNum(d.vetc_ex_vat_vnd) : '' }}
              </td>
              <td class="border border-slate-600 px-1.5 py-1 text-center font-mono">
                {{ d.overnight_count > 0 ? d.overnight_count : '' }}
              </td>
              <td class="border border-slate-600 px-1.5 py-1 text-center font-mono">
                {{ d.ac_extra_hours > 0 ? d.ac_extra_hours : '' }}
              </td>
              <td class="border border-slate-600 px-1.5 py-1 text-center font-mono">
                {{ d.holiday_day_count > 0 ? d.holiday_day_count : '' }}
              </td>
              <td class="border border-slate-600 px-2 py-1 text-[11px]">
                <div class="flex flex-wrap items-center justify-between gap-1">
                  <span v-if="d.sunday_sub_day_count > 0" class="font-bold text-amber-900">
                    CN: {{ d.sunday_sub_day_count }}
                  </span>
                  <span v-if="d.note" class="truncate max-w-[140px]">{{ d.note }}</span>
                  <span
                    v-if="d.report_id"
                    class="px-1 py-0.2 rounded bg-emerald-100 text-emerald-900 font-bold text-[10px]"
                    :title="d.driver_name"
                  >
                    {{ d.checklist_passed_count }}/16
                  </span>
                </div>
              </td>
              <td class="border border-slate-600 px-1.5 py-1 text-right font-mono text-[11px]">
                <span
                  v-if="d.next_day_deadhead_gap_km !== null"
                  :class="d.odo_gap_warning ? 'text-red-700 font-extrabold' : 'text-slate-600'"
                  :title="d.odo_gap_warning || ''"
                >
                  {{ d.next_day_deadhead_gap_km }}
                </span>
              </td>
              <td class="border border-slate-600 px-1.5 py-1 whitespace-nowrap no-print">
                <div class="flex items-center justify-center gap-1">
                  <button
                    type="button"
                    class="btn btn-sm !h-6.5 !px-1.5 !text-[10.5px]"
                    :data-testid="`btn_edit_activity_${d.date_iso}`"
                    @click="openEditRow(d)"
                  >
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm !h-6.5 !px-1.5 !text-[10.5px]"
                    @click="emit('inspectDailySheet', d.date_iso)"
                  >
                    📋 {{ bi('Phiếu', '日報', 'Sheet') }}
                  </button>
                </div>
              </td>
            </tr>
          </tbody>

          <!-- Exact `Total` Row matching Row 44 of `Details 24-23` -->
          <tfoot>
            <tr class="bg-slate-200/90 text-slate-950 font-extrabold text-[12.5px]">
              <td colspan="4" class="border border-slate-800 px-3 py-2 text-center">
                Total ({{ calc.active_working_days }} {{ bi('ngày chạy', '稼働日', 'days') }})
              </td>
              <td class="border border-slate-800 px-2 py-2 text-right font-mono">
                {{ calc.total_overtime_hms }}
              </td>
              <td class="border border-slate-800 px-2 py-2" />
              <td class="border border-slate-800 px-2 py-2" />
              <td class="border border-slate-800 px-2 py-2 text-right font-mono text-blue-950">
                {{ fmtNum(calc.total_actual_km) }}
              </td>
              <td class="border border-slate-800 px-2 py-2 text-right font-mono">
                {{ fmtNum(calc.total_parking_bridge_vnd) }}
              </td>
              <td class="border border-slate-800 px-2 py-2 text-right font-mono bg-yellow-100 text-red-700">
                {{ fmtNum(calc.total_acv_airport_vnd) }}
              </td>
              <td class="border border-slate-800 px-2 py-2 text-right font-mono text-indigo-950">
                {{ fmtNum(calc.total_vetc_ex_vat_vnd) }}
              </td>
              <td class="border border-slate-800 px-1.5 py-2 text-center font-mono">
                {{ calc.total_overnight_nights }}
              </td>
              <td class="border border-slate-800 px-1.5 py-2 text-center font-mono">0</td>
              <td class="border border-slate-800 px-1.5 py-2 text-center font-mono">
                {{ calc.total_national_holiday_days }}
              </td>
              <td class="border border-slate-800 px-2 py-2 text-center font-mono">
                {{ calc.total_sunday_sub_days }}
              </td>
              <td class="border border-slate-800 px-1.5 py-2" />
              <td class="border border-slate-800 px-1.5 py-2 no-print" />
            </tr>
          </tfoot>
        </table>
      </NoriDispatchTableScroll>

      <!-- Bottom Summary Boxes matching Rows 47-48 of `Details 24-23` (`Over distance`, `Overnight`, `Over time`, `Bridge toll`) -->
      <div class="grid grid-cols-1 md:grid-cols-2 gap-3 max-w-[760px] pt-1 font-serif text-[13.5px]">
        <div class="space-y-2">
          <div class="flex items-center gap-2">
            <span class="w-[125px] font-semibold">Over distance</span>
            <span class="w-[110px] border border-slate-800 bg-slate-50 px-2.5 py-1 text-right font-bold font-mono">
              {{ fmtNum(calc.excess_km) }}
            </span>
            <span>km</span>
          </div>
          <div class="flex items-center gap-2">
            <span class="w-[125px] font-semibold">Over time</span>
            <span class="w-[110px] border border-slate-800 bg-amber-50 px-2.5 py-1 text-right font-extrabold font-mono text-amber-950">
              {{ calc.total_overtime_hours.toFixed(2) }}
            </span>
            <span>h <span class="text-[11.5px] text-slate-600">({{ calc.total_overtime_hms }})</span></span>
          </div>
        </div>

        <div class="space-y-2">
          <div class="flex items-center gap-2">
            <span class="w-[125px] font-semibold">Overnight</span>
            <span class="w-[125px] border border-slate-800 bg-slate-50 px-2.5 py-1 text-right font-bold font-mono">
              {{ calc.total_overnight_nights }}
            </span>
            <span>night</span>
          </div>
          <div class="flex items-center gap-2">
            <span class="w-[125px] font-semibold">Bridge toll + ACV</span>
            <span class="w-[125px] border border-slate-800 bg-slate-50 px-2.5 py-1 text-right font-bold font-mono">
              {{ fmtNum(calc.bridge_parking_acv_reimburse_vnd) }}
            </span>
            <span>VND</span>
          </div>
        </div>
      </div>

      <!-- Inline `Sheet E` — VETC Electronic Toll Reconciliation Table matching Sheet 3 of `.xls` -->
      <div class="pt-4 border-t border-slate-300 space-y-2.5 font-sans">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <div class="font-extrabold text-[13px] text-slate-800">
            💳 Sheet E — {{ bi('Bảng kê Chi tiết Vé thu phí tự động VETC trong kỳ', 'VETC自動料金収受明細 (Sheet E)', 'Electronic VETC Toll Transactions (Sheet E)') }}
            ({{ bundle.vetc_transactions.length }})
          </div>
          <button
            type="button"
            class="btn btn-sm !h-7.5 !text-[11.5px]"
            data-testid="btn_open_add_vetc"
            @click="vetcAddInlineOpen = !vetcAddInlineOpen"
          >
            <span>{{ vetcAddInlineOpen ? '✕ Đóng' : bi('＋ Thêm vé VETC', '＋ VETC追加', '+ Add VETC Ticket') }}</span>
          </button>
        </div>

        <div
          v-if="vetcAddInlineOpen"
          class="grid grid-cols-1 sm:grid-cols-4 gap-2 bg-slate-50 p-2.5 rounded-lg border border-slate-200"
        >
          <input v-model="newVetc.tx_date" type="date" class="input !h-8.5">
          <input v-model="newVetc.ticket_code" class="input !h-8.5" :placeholder="bi('Mã vé VETC (VD: 3061956987)', 'チケット番号', 'Ticket Code')">
          <input v-model="newVetc.station_name" class="input !h-8.5" :placeholder="bi('Tên trạm thu phí', '料金所名', 'Toll Station')">
          <div class="flex gap-1.5">
            <input
              v-model.number="newVetc.amount_ex_vat_vnd"
              type="number"
              min="0"
              class="input !h-8.5"
              :placeholder="bi('Tiền trước thuế', '税抜金額', 'Ex-VAT')"
            >
            <button
              type="button"
              class="btn btn-sm btn-primary !h-8.5 shrink-0"
              @click="submitAddVetc"
            >
              {{ bi('Lưu vé', '追加', 'Save') }}
            </button>
          </div>
        </div>

        <div class="overflow-x-auto">
          <table class="w-full border-collapse border border-slate-700 text-[12px]">
            <thead>
              <tr class="bg-slate-100 text-center font-bold">
                <th class="border border-slate-700 px-2.5 py-1.5">Thời gian qua trạm</th>
                <th class="border border-slate-700 px-2.5 py-1.5">Mã vé</th>
                <th class="border border-slate-700 px-2.5 py-1.5">Thẻ biển số</th>
                <th class="border border-slate-700 px-2.5 py-1.5">Trạm thu phí</th>
                <th class="border border-slate-700 px-2.5 py-1.5 text-right">Trước thuế (Ex-VAT)</th>
                <th class="border border-slate-700 px-2.5 py-1.5 text-right">VAT (8%)</th>
                <th class="border border-slate-700 px-2.5 py-1.5 text-right">Tổng cộng (Inc-VAT)</th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="!bundle.vetc_transactions.length">
                <td colspan="7" class="border border-slate-700 text-center py-3 text-slate-500">
                  {{ bi('Không phát sinh giao dịch VETC trong kỳ chốt này.', '当期間のVETC明細はありません。', 'No VETC transactions in this billing period.') }}
                </td>
              </tr>
              <tr v-for="tx in bundle.vetc_transactions" :key="tx.id">
                <td class="border border-slate-700 px-2.5 py-1 text-center font-mono">{{ tx.tx_datetime }}</td>
                <td class="border border-slate-700 px-2.5 py-1 text-center font-mono">{{ tx.ticket_code }}</td>
                <td class="border border-slate-700 px-2.5 py-1 text-center font-mono font-bold">{{ tx.plate_tag }}</td>
                <td class="border border-slate-700 px-2.5 py-1">{{ tx.station_name }}</td>
                <td class="border border-slate-700 px-2.5 py-1 text-right font-mono font-bold">{{ fmtNum(tx.amount_ex_vat_vnd) }}</td>
                <td class="border border-slate-700 px-2.5 py-1 text-right font-mono">{{ fmtNum(tx.vat_vnd) }}</td>
                <td class="border border-slate-700 px-2.5 py-1 text-right font-mono font-bold">{{ fmtNum(tx.amount_inc_vat_vnd) }}</td>
              </tr>
            </tbody>
            <tfoot v-if="bundle.vetc_transactions.length">
              <tr class="bg-slate-100 font-extrabold">
                <td colspan="4" class="border border-slate-700 px-2.5 py-1.5 text-right">CỘNG VETC:</td>
                <td class="border border-slate-700 px-2.5 py-1.5 text-right font-mono text-indigo-950">
                  {{ fmtNum(bundle.vetc_transactions.reduce((s, x) => s + x.amount_ex_vat_vnd, 0)) }}
                </td>
                <td class="border border-slate-700 px-2.5 py-1.5 text-right font-mono">
                  {{ fmtNum(bundle.vetc_transactions.reduce((s, x) => s + x.vat_vnd, 0)) }}
                </td>
                <td class="border border-slate-700 px-2.5 py-1.5 text-right font-mono">
                  {{ fmtNum(bundle.vetc_transactions.reduce((s, x) => s + x.amount_inc_vat_vnd, 0)) }}
                </td>
              </tr>
            </tfoot>
          </table>
        </div>
      </div>
    </div>

    <!-- Edit Single Day Activity Modal -->
    <Teleport to="body">
      <div
        v-if="editOpen"
        class="nr-modal-backdrop"
        data-testid="dlg_edit_daily_activity"
        @click.self="editOpen = false"
      >
        <div class="nr-modal !max-w-[620px]">
          <div class="nr-modal-head">
            <div class="nr-modal-title">
              <span>✏️ {{ bi(`Cập nhật Hoạt động Xe ngày ${editForm.date_dmy}`, `${editForm.date_dmy} 稼働データ編集`, `Edit Car Activity — ${editForm.date_dmy}`) }}</span>
            </div>
            <button type="button" class="nr-modal-close" @click="editOpen = false">✕</button>
          </div>
          <div class="nr-modal-body">
            <div class="form-grid">
              <div class="field">
                <label>{{ bi('Phân loại ngày', '日種別', 'Day Classification') }}</label>
                <select v-model="editForm.day_kind" class="input">
                  <option value="WEEKDAY">{{ bi('Ngày thường (T2–T7)', '平日 (月〜土)', 'Standard Weekday') }}</option>
                  <option value="SUNDAY">{{ bi('Chủ nhật / Chạy bù', '日曜・振替休日', 'Sunday / Substitute') }}</option>
                  <option value="NATIONAL_HOLIDAY">{{ bi('Ngày Lễ Quốc gia', '祝日', 'National Holiday') }}</option>
                  <option value="OFF">{{ bi('Nghỉ không chạy', '運休', 'Off / Unused') }}</option>
                </select>
              </div>
              <div class="field">
                <label>{{ bi('Tài xế thực hiện', '担当運転手', 'Driver Name') }}</label>
                <input v-model="editForm.driver_name" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Giờ bắt đầu (HH:MM)', '開始時刻', 'Start Time') }}</label>
                <input v-model="editForm.work_start_time" class="input" placeholder="08:00">
              </div>
              <div class="field">
                <label>{{ bi('Giờ kết thúc (HH:MM)', '終了時刻', 'End Time') }}</label>
                <input v-model="editForm.work_end_time" class="input" placeholder="20:00">
              </div>
              <div class="field">
                <label>{{ bi('Chỉ số KM Bắt đầu (ODO)', '出発時メーター', 'Start ODO (km)') }}</label>
                <input v-model.number="editForm.odo_start_km" type="number" min="0" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Chỉ số KM Kết thúc (ODO)', '帰着時メーター', 'End ODO (km)') }}</label>
                <input v-model.number="editForm.odo_end_km" type="number" min="0" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Phí cầu phà, bến bãi lẻ (VND)', '駐車・橋通行料', 'Parking & Bridge Fee') }}</label>
                <input v-model.number="editForm.parking_bridge_fee_vnd" type="number" min="0" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Vé cổng sân bay ACV (VND)', '空港ACV料金', 'ACV Airport Toll') }}</label>
                <input v-model.number="editForm.acv_airport_fee_vnd" type="number" min="0" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Vé VETC trước thuế (VND)', 'VETC通行料 (税抜)', 'VETC Ex-VAT (VND)') }}</label>
                <input v-model.number="editForm.vetc_ex_vat_vnd" type="number" min="0" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Số đêm công tác (Overnight)', '宿泊数', 'Overnight Count') }}</label>
                <input v-model.number="editForm.overnight_count" type="number" min="0" step="1" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Số ngày tính phụ phí CN', '日曜割増日数', 'Sunday Surcharge Days') }}</label>
                <input v-model.number="editForm.sunday_sub_day_count" type="number" min="0" step="0.5" class="input">
              </div>
              <div class="field">
                <label>{{ bi('Số ngày tính phụ phí Lễ', '祝日割増日数', 'Holiday Surcharge Days') }}</label>
                <input v-model.number="editForm.holiday_day_count" type="number" min="0" step="0.5" class="input">
              </div>
              <div class="field full">
                <label>{{ bi('Ghi chú vận hành', '運行メモ', 'Operational Note') }}</label>
                <input v-model="editForm.note" class="input">
              </div>
            </div>
          </div>
          <div class="nr-modal-foot">
            <button type="button" class="btn" @click="editOpen = false">{{ bi('Hủy', 'キャンセル', 'Cancel') }}</button>
            <button
              type="button"
              class="btn btn-primary"
              data-testid="btn_save_daily_activity_row"
              @click="submitEditRow"
            >
              💾 {{ bi('Lưu & Tính lại Kỳ Thanh toán', '保存して再計算', 'Save & Recalculate') }}
            </button>
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref } from 'vue'
import { FileSpreadsheet, RefreshCw } from 'lucide-vue-next'
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useNori } from '~/composables/useNori'
import type { BillingStatementBundleDto, DailyActivityRowDto } from '~/types/billingReports'

const props = defineProps<{
  bundle: BillingStatementBundleDto
  syncing?: boolean
}>()

const emit = defineEmits<{
  saveDailyRow: [payload: Record<string, unknown>]
  addVetcTx: [payload: { tx_date: string, ticket_code: string, station_name: string, amount_ex_vat_vnd: number }]
  syncFromDispatch: []
  inspectDailySheet: [dateIso: string]
  exportMonthlyXlsx: []
}>()

const { bi } = useNori()
const calc = computed(() => props.bundle.calculation)

const editOpen = ref(false)
const vetcAddInlineOpen = ref(false)

const editForm = reactive({
  date_iso: '',
  date_dmy: '',
  day_kind: 'WEEKDAY',
  driver_name: '',
  work_start_time: '08:00',
  work_end_time: '20:00',
  odo_start_km: 0,
  odo_end_km: 0,
  parking_bridge_fee_vnd: 0,
  acv_airport_fee_vnd: 0,
  vetc_ex_vat_vnd: 0,
  overnight_count: 0,
  sunday_sub_day_count: 0,
  holiday_day_count: 0,
  note: ''
})

const newVetc = reactive({
  tx_date: props.bundle.calculation.period_end_iso,
  ticket_code: '',
  station_name: 'Trạm thu phí Cao tốc',
  amount_ex_vat_vnd: 32407
})

function rowBgClass(d: DailyActivityRowDto): string {
  const hasRun = Boolean(d.work_start_time) || d.odo_end_km > 0
  if (d.odo_gap_warning) return 'bg-red-50/80'
  if (d.is_sunday_calendar && !hasRun) return 'bg-[#00CC00]/85 text-slate-950'
  if (d.is_sunday_calendar) return 'bg-emerald-100/70'
  if (!hasRun) return 'text-slate-400'
  return 'hover:bg-slate-50/80'
}

function openEditRow(d: DailyActivityRowDto): void {
  Object.assign(editForm, {
    date_iso: d.date_iso,
    date_dmy: d.date_dmy,
    day_kind: d.day_kind === 'OFF' ? 'WEEKDAY' : d.day_kind,
    driver_name: d.driver_name || props.bundle.terms.driver_name,
    work_start_time: d.work_start_time || props.bundle.terms.weekday_start_time,
    work_end_time: d.work_end_time || props.bundle.terms.weekday_end_time,
    odo_start_km: d.odo_start_km,
    odo_end_km: d.odo_end_km,
    parking_bridge_fee_vnd: d.parking_bridge_fee_vnd,
    acv_airport_fee_vnd: d.acv_airport_fee_vnd,
    vetc_ex_vat_vnd: d.vetc_ex_vat_vnd,
    overnight_count: d.overnight_count,
    sunday_sub_day_count: d.sunday_sub_day_count,
    holiday_day_count: d.holiday_day_count,
    note: d.note
  })
  editOpen.value = true
}

function submitEditRow(): void {
  emit('saveDailyRow', {
    contract_id: props.bundle.terms.contract_id,
    vehicle_id: props.bundle.terms.vehicle_id,
    driver_id: props.bundle.terms.driver_id,
    driver_name: editForm.driver_name,
    report_date: editForm.date_iso,
    day_kind: editForm.day_kind,
    work_start_time: editForm.day_kind === 'OFF' ? '' : editForm.work_start_time,
    work_end_time: editForm.day_kind === 'OFF' ? '' : editForm.work_end_time,
    odo_start_km: Number(editForm.odo_start_km) || 0,
    odo_end_km: Number(editForm.odo_end_km) || 0,
    parking_bridge_fee_vnd: Number(editForm.parking_bridge_fee_vnd) || 0,
    acv_airport_fee_vnd: Number(editForm.acv_airport_fee_vnd) || 0,
    vetc_ex_vat_vnd: Number(editForm.vetc_ex_vat_vnd) || 0,
    overnight_count: Number(editForm.overnight_count) || 0,
    sunday_sub_day_count: Number(editForm.sunday_sub_day_count) || 0,
    holiday_day_count: Number(editForm.holiday_day_count) || 0,
    note: editForm.note,
    operator_signed: true,
    status: 'APPROVED'
  })
  editOpen.value = false
}

function submitAddVetc(): void {
  if (!newVetc.tx_date || newVetc.amount_ex_vat_vnd <= 0) return
  emit('addVetcTx', {
    tx_date: newVetc.tx_date,
    ticket_code: newVetc.ticket_code,
    station_name: newVetc.station_name,
    amount_ex_vat_vnd: Number(newVetc.amount_ex_vat_vnd)
  })
  newVetc.ticket_code = ''
  vetcAddInlineOpen.value = false
}

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}
</script>
