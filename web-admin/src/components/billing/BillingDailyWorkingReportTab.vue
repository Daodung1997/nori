<template>
  <div class="space-y-3.5" data-testid="tab_billing_daily_working_report">
    <!-- Date Picker Strip + PDF / Word (.docx) Export & Approve Actions -->
    <div class="rounded-xl border border-slate-200 bg-slate-50 p-3 flex flex-wrap items-center justify-between gap-2.5">
      <div class="flex flex-wrap items-center gap-2">
        <label class="text-[12px] font-bold text-slate-700">
          📅 {{ bi('Chọn ngày xem Phiếu Báo cáo Công việc Hàng ngày:', '運転日報の対象日を選択:', 'Select Daily Working Report Date:') }}
        </label>
        <select
          :value="selectedDateIso"
          class="input !w-auto !h-8.5 font-bold"
          data-testid="sel_daily_working_report_date"
          @change="emit('update:selectedDateIso', ($event.target as HTMLSelectElement).value)"
        >
          <option
            v-for="d in bundle.activity_days"
            :key="`opt_dwr_${d.date_iso}`"
            :value="d.date_iso"
          >
            {{ d.date_dmy }} ({{ d.weekday_short }}) — {{ d.distance_km > 0 ? `${d.distance_km} km` : bi('Chưa phát sinh', '稼働なし', 'No activity') }}{{ d.legs.length ? ` · ${d.legs.length} chặng` : '' }}
          </option>
        </select>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-sm !h-8.5"
          data-testid="btn_add_daily_leg"
          @click="addChainedLeg"
        >
          <Plus class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Thêm chặng đi', '区間を追加', 'Add Trip Leg') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm !h-8.5"
          data-testid="btn_print_daily_working_report"
          @click="printDailySheetPdf"
        >
          <Printer class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất PDF (A4 Ngang)', 'PDF出力 (A4横)', 'Export PDF (A4 Landscape)') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm !h-8.5"
          data-testid="btn_export_daily_docx"
          @click="exportDailyDocx"
        >
          <FileText class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất Word (.docx)', 'Word出力 (.docx)', 'Export Word (.docx)') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm btn-primary !h-8.5"
          data-testid="btn_save_daily_working_report"
          @click="saveDailySheet"
        >
          <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Lưu & Duyệt Phiếu Ngày', '日報を保存・承認', 'Save & Approve Sheet') }}</span>
        </button>
      </div>
    </div>

    <!-- Authentic 1:1 Landscape Paper Sheet matching `IMG_20261228_110042.jpg` -->
    <div
      ref="dailyPaperRef"
      class="bg-white border border-slate-400 rounded-xl shadow-sm p-5 md:p-6 space-y-3 text-slate-950 font-serif"
      data-testid="paper_daily_working_report"
    >
      <!-- Top 3-Column Header matching `IMG_20261228_110042.jpg` -->
      <div class="grid grid-cols-1 xl:grid-cols-12 gap-3 items-end pb-2">
        <!-- Left (5/12): Logo + Company + Date + Company's name + Type of car + Registered number -->
        <div class="xl:col-span-5 space-y-1 text-[12.5px]">
          <div class="flex items-center gap-2 pb-1">
            <div class="w-8 h-8 rounded border-2 border-blue-700 bg-blue-50 text-blue-800 flex flex-col items-center justify-center shrink-0 leading-none select-none">
              <span class="font-sans font-black text-[14px]">L</span>
              <span class="font-sans font-bold text-[6px] tracking-tighter">LOGITEM</span>
            </div>
            <div class="font-extrabold text-[13.5px] uppercase tracking-tight">
              {{ bundle.terms.vendor_company_en }}
            </div>
          </div>

          <div>
            Date :
            <b class="inline-block border-b border-dotted border-slate-600 px-3">{{ dateParts.dd }}</b> /
            <b class="inline-block border-b border-dotted border-slate-600 px-3">{{ dateParts.mm }}</b> /
            <b class="inline-block border-b border-dotted border-slate-600 px-2">{{ dateParts.yyyy }}</b>
          </div>
          <div class="flex items-baseline gap-1.5">
            <span class="shrink-0">Company's name (Tên công ty):</span>
            <b class="flex-1 border-b border-dotted border-slate-500 px-1">{{ bundle.terms.customer_name }}</b>
          </div>
          <div class="flex items-baseline gap-1.5">
            <span class="shrink-0">Type of car (Loại xe) :</span>
            <b class="flex-1 border-b border-dotted border-slate-500 px-1">{{ bundle.terms.vehicle_model }}</b>
          </div>
          <div class="flex items-baseline gap-1.5">
            <span class="shrink-0">Registered number (Biển đăng ký):</span>
            <b class="flex-1 border-b border-dotted border-slate-500 px-1 text-blue-950">{{ bundle.terms.plate_no }}</b>
          </div>
        </div>

        <!-- Center (3.5/12 -> 3 cols): Contract No. + Driver's name -->
        <div class="xl:col-span-3 space-y-1.5 text-[12.5px] pb-0.5">
          <div class="flex items-baseline gap-1.5">
            <span class="shrink-0">Contract No. (Số hợp đồng):</span>
            <b class="flex-1 border-b border-dotted border-slate-500 px-1">{{ bundle.terms.cca_no || bundle.terms.contract_id }}</b>
          </div>
          <div class="flex items-baseline gap-1.5">
            <span class="shrink-0">Driver's name (Họ và tên lái xe):</span>
            <input
              v-model="draft.driver_name"
              class="flex-1 border-b border-dotted border-slate-500 px-1 font-bold bg-transparent focus:outline-none"
            >
          </div>
          <div class="text-[11.5px] text-slate-600 no-print pt-0.5">
            ⏱️ Ca chạy: <b>{{ computedWorkStart || '—' }} → {{ computedWorkEnd || '—' }}</b>
            · OT theo HĐ ({{ bundle.terms.weekday_start_time }}–{{ bundle.terms.weekday_end_time }}):
            <b class="text-amber-800">{{ previewOvertimeHms }}</b>
          </div>
        </div>

        <!-- Right (4/12): Title centered right above the internal box -->
        <div class="xl:col-span-4 text-center leading-tight">
          <div class="text-[17px] font-extrabold uppercase tracking-wide">
            DAILY WORKING REPORT
          </div>
          <div class="text-[14px] font-bold uppercase mt-0.5">
            BÁO CÁO CÔNG VIỆC HÀNG NGÀY
          </div>
          <div class="text-[11px] tracking-[0.18em] font-bold text-slate-700 my-0.5">
            ************************
          </div>
          <div class="text-[12.5px] font-bold italic">
            For Logitem Use (Phần nội bộ Cty)
          </div>
        </div>
      </div>

      <!-- Main 2-Panel Split matching `IMG_20261228_110042.jpg`: LEFT (8/12) = 10-Col Route/Time/KM/Toll/Note/Signature + Padded Rows | RIGHT (4/12) = For Logitem Use -->
      <div class="split-grid grid grid-cols-1 xl:grid-cols-12 gap-3 items-start font-sans">
        <!-- LEFT PANEL (8/12) -->
        <div class="xl:col-span-8 overflow-x-auto">
          <table class="dwr-table w-full border-collapse border-[1.5px] border-slate-900 text-[11.5px]">
            <thead>
              <tr class="bg-slate-100 text-center font-bold">
                <th class="border border-slate-800 px-1.5 py-1" colspan="2">
                  <div>Route</div>
                  <div class="font-semibold text-[10.5px]">Nơi đi</div>
                </th>
                <th class="border border-slate-800 px-1.5 py-1" colspan="2">
                  <div>Working time</div>
                  <div class="font-semibold text-[10.5px]">Thời gian làm việc</div>
                </th>
                <th class="border border-slate-800 px-1.5 py-1" colspan="2">
                  <div>Indicator</div>
                  <div class="font-semibold text-[10.5px]">Chỉ số KM</div>
                </th>
                <th class="border border-slate-800 px-1.5 py-1 w-[58px]" rowspan="2">
                  <div>Total Km</div>
                  <div class="font-semibold text-[10.5px]">Cự ly</div>
                </th>
                <th class="border border-slate-800 px-1.5 py-1 min-w-[155px]" rowspan="2">
                  <div class="leading-tight">Car parking, bridge toll fee, over night</div>
                  <div class="font-semibold text-[10.5px] leading-tight">Cầu phà, bến bãi, qua đêm</div>
                </th>
                <th class="border border-slate-800 px-1.5 py-1 w-[82px]" rowspan="2">
                  <div>Note</div>
                  <div class="font-semibold text-[10.5px]">Ghi chú</div>
                </th>
                <th class="border border-slate-800 px-1.5 py-1 w-[90px]" rowspan="2">
                  <div>Signature</div>
                  <div class="font-semibold text-[10.5px]">Chữ ký</div>
                </th>
                <th class="border border-slate-800 px-1 py-1 no-print w-[26px]" rowspan="2">✕</th>
              </tr>
              <tr class="bg-slate-50 text-center text-[10.5px] font-bold">
                <th class="border border-slate-800 px-1.5 py-1">From(Từ)</th>
                <th class="border border-slate-800 px-1.5 py-1">To(Đến)</th>
                <th class="border border-slate-800 px-1 py-1 w-[56px]">From (Từ)</th>
                <th class="border border-slate-800 px-1 py-1 w-[56px]">To (Đến)</th>
                <th class="border border-slate-800 px-1 py-1 w-[70px]">Start<br><span class="font-normal">Bắt đầu</span></th>
                <th class="border border-slate-800 px-1 py-1 w-[70px]">End<br><span class="font-normal">Kết thúc</span></th>
              </tr>
            </thead>

            <tbody>
              <!-- Active Trip Legs -->
              <tr v-for="(leg, idx) in draft.legs" :key="`dwr_leg_${idx}`">
                <td class="border border-slate-800 p-1">
                  <input v-model="leg.from_place" class="w-full px-1 py-0.5 text-[11.5px] rounded border border-transparent focus:border-blue-400 focus:outline-none">
                </td>
                <td class="border border-slate-800 p-1">
                  <input v-model="leg.to_place" class="w-full px-1 py-0.5 text-[11.5px] rounded border border-transparent focus:border-blue-400 focus:outline-none">
                </td>
                <td class="border border-slate-800 p-1">
                  <input v-model="leg.start_time" class="w-full text-center font-mono text-[11.5px] rounded border border-transparent focus:border-blue-400 focus:outline-none">
                </td>
                <td class="border border-slate-800 p-1">
                  <input v-model="leg.end_time" class="w-full text-center font-mono text-[11.5px] rounded border border-transparent focus:border-blue-400 focus:outline-none">
                </td>
                <td class="border border-slate-800 p-1">
                  <input
                    v-model.number="leg.odo_start_km"
                    type="number"
                    class="w-full text-right font-mono text-[11.5px] rounded border border-transparent focus:border-blue-400 focus:outline-none"
                  >
                </td>
                <td class="border border-slate-800 p-1">
                  <input
                    v-model.number="leg.odo_end_km"
                    type="number"
                    class="w-full text-right font-mono text-[11.5px] rounded border border-transparent focus:border-blue-400 focus:outline-none"
                    @input="onLegEndOdoInput(idx)"
                  >
                </td>
                <td class="border border-slate-800 px-1.5 py-1 text-right font-mono font-extrabold text-blue-950">
                  {{ Math.max(0, (leg.odo_end_km || 0) - (leg.odo_start_km || 0)) }}
                </td>
                <!-- Combined Paper Column: Car parking, bridge toll fee, over night (with clean 3-fee sub-inputs in edit mode & single summed display in print) -->
                <td class="border border-slate-800 p-1">
                  <div class="text-right font-mono font-bold text-[11px]" :class="legTotalFee(leg) > 0 ? 'text-slate-900' : 'text-slate-400 no-print'">
                    {{ legTotalFee(leg) > 0 ? fmtNum(legTotalFee(leg)) : '' }}
                  </div>
                  <div class="grid grid-cols-3 gap-0.5 mt-0.5 no-print">
                    <input
                      v-model.number="leg.parking_toll_fee_vnd"
                      type="number"
                      min="0"
                      :placeholder="bi('Đỗ xe', '駐車', 'Park')"
                      :title="bi('Phí đỗ xe, cầu phà lẻ (VND)', '駐車・橋代', 'Parking/Toll')"
                      :data-testid="`inp_dwr_leg_parking_${idx}`"
                      class="w-full text-right font-mono text-[10px] px-1 py-0.5 rounded bg-slate-50 border border-slate-200 focus:border-blue-400 focus:outline-none"
                    >
                    <input
                      v-model.number="leg.acv_airport_fee_vnd"
                      type="number"
                      min="0"
                      placeholder="ACV"
                      :title="bi('Vé sân bay ACV (VND)', '空港ACV', 'ACV Airport')"
                      :data-testid="`inp_dwr_leg_acv_${idx}`"
                      class="w-full text-right font-mono text-[10px] px-1 py-0.5 rounded bg-yellow-50/70 border border-slate-200 focus:border-blue-400 focus:outline-none"
                    >
                    <input
                      v-model.number="leg.vetc_ex_vat_vnd"
                      type="number"
                      min="0"
                      placeholder="VETC"
                      :title="bi('Vé VETC trước thuế (VND)', 'VETC税抜', 'VETC Ex-VAT')"
                      :data-testid="`inp_dwr_leg_vetc_${idx}`"
                      class="w-full text-right font-mono text-[10px] px-1 py-0.5 rounded bg-indigo-50/60 border border-slate-200 focus:border-blue-400 focus:outline-none"
                    >
                  </div>
                </td>
                <td class="border border-slate-800 p-1">
                  <input
                    v-model="leg.note"
                    class="w-full px-1 py-0.5 text-[11px] rounded border border-transparent focus:border-blue-400 focus:outline-none"
                  >
                </td>
                <td class="border border-slate-800 p-1">
                  <input
                    v-model="leg.passenger_signature"
                    class="w-full text-center text-[11px] italic rounded border border-transparent focus:border-blue-400 focus:outline-none"
                  >
                </td>
                <td class="border border-slate-800 p-0.5 text-center no-print">
                  <button
                    v-if="draft.legs.length > 1"
                    type="button"
                    class="text-red-600 hover:text-red-800 font-bold cursor-pointer"
                    @click="draft.legs.splice(idx, 1)"
                  >
                    ✕
                  </button>
                </td>
              </tr>

              <!-- Padded Blank Rows with `:` in Time Columns matching Physical Paper Form (`IMG_20261228_110042.jpg`) -->
              <tr
                v-for="bIdx in blankPadCount"
                :key="`dwr_blank_${bIdx}`"
                class="h-[24px] text-slate-400"
              >
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1 py-0.5 text-center font-mono">:</td>
                <td class="border border-slate-800 px-1 py-0.5 text-center font-mono">:</td>
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1.5 py-0.5" />
                <td class="border border-slate-800 px-1 py-0.5 no-print" />
              </tr>
            </tbody>
          </table>
        </div>

        <!-- RIGHT PANEL (4/12): Bordered `For Logitem Use` Box matching `IMG_20261228_110042.jpg` -->
        <div class="xl:col-span-4 border-[1.5px] border-slate-900 text-[11.5px]">
          <!-- 1. 2x2 Rental & Payment Mode Table -->
          <table class="w-full border-collapse">
            <tbody>
              <tr>
                <td class="border-b border-r border-slate-800 px-2.5 py-1.5 w-1/2">
                  <label class="flex items-center justify-between cursor-pointer font-bold">
                    <span>Thuê tháng</span>
                    <input
                      type="radio"
                      name="dwr_pay_mode"
                      value="MONTHLY"
                      :checked="draft.rental_pay_mode === 'MONTHLY' || draft.rental_pay_mode === 'MONTHLY_CONTRACT'"
                      class="accent-slate-900"
                      @change="draft.rental_pay_mode = 'MONTHLY'"
                    >
                  </label>
                </td>
                <td class="border-b border-slate-800 px-2.5 py-1.5 w-1/2">
                  <label class="flex items-center justify-between cursor-pointer font-bold">
                    <span>TT ngay</span>
                    <input v-model="draft.rental_pay_mode" type="radio" name="dwr_pay_mode" value="PAY_NOW" class="accent-slate-900">
                  </label>
                </td>
              </tr>
              <tr>
                <td class="border-b border-r border-slate-800 px-2.5 py-1.5">
                  <label class="flex items-center justify-between cursor-pointer font-bold">
                    <span>Thuê lẻ</span>
                    <input v-model="draft.rental_pay_mode" type="radio" name="dwr_pay_mode" value="SPOT" class="accent-slate-900">
                  </label>
                </td>
                <td class="border-b border-slate-800 px-2.5 py-1.5">
                  <label class="flex items-center justify-between cursor-pointer font-bold">
                    <span>TT sau</span>
                    <input v-model="draft.rental_pay_mode" type="radio" name="dwr_pay_mode" value="PAY_LATER" class="accent-slate-900">
                  </label>
                </td>
              </tr>
            </tbody>
          </table>

          <!-- 2. Ghi Km, KM hoạt động, Nhiên liệu (Xăng & Dầu) Table matching paper form -->
          <table class="w-full border-collapse text-[11.5px]">
            <tbody>
              <tr>
                <td rowspan="2" class="border-b border-r border-slate-800 px-2 py-1 font-bold w-[90px]">
                  Ghi Km
                </td>
                <td class="border-b border-r border-slate-800 px-2 py-1 w-[74px]">Bắt đầu</td>
                <td class="border-b border-slate-800 px-2 py-1 text-right font-mono font-bold">
                  {{ computedOdoStart ? fmtNum(computedOdoStart) : '' }} <span class="font-normal">km</span>
                </td>
              </tr>
              <tr>
                <td class="border-b border-r border-slate-800 px-2 py-1">Kết thúc</td>
                <td class="border-b border-slate-800 px-2 py-1 text-right font-mono font-bold">
                  {{ computedOdoEnd ? fmtNum(computedOdoEnd) : '' }} <span class="font-normal">km</span>
                </td>
              </tr>
              <tr>
                <td class="border-b border-r border-slate-800 px-2 py-1 font-bold">KM hoạt động</td>
                <td class="border-b border-r border-slate-800 px-2 py-1">Tổng</td>
                <td class="border-b border-slate-800 px-2 py-1 text-right font-mono font-extrabold text-blue-950">
                  {{ computedDistanceKm }} <span class="font-normal text-slate-900">km</span>
                </td>
              </tr>
              <tr>
                <td colspan="2" class="border-b border-r border-slate-800 px-2 py-1">Km lúc mua Nhiên liệu</td>
                <td class="border-b border-slate-800 px-2 py-0.5 text-right font-mono">
                  <div class="flex items-center justify-end gap-1">
                    <input v-model.number="draft.refuel_odo_km" type="number" min="0" class="w-[74px] text-right font-mono bg-transparent focus:outline-none">
                    <span>km</span>
                  </div>
                </td>
              </tr>
              <tr>
                <td colspan="2" class="border-b border-r border-slate-800 px-2 py-1">Nơi mua nhiên liệu</td>
                <td class="border-b border-slate-800 px-2 py-0.5">
                  <input v-model="draft.refuel_station" class="w-full text-[11px] bg-transparent focus:outline-none" placeholder="—">
                </td>
              </tr>
              <!-- Fuel Quick Switch (no-print helper) + Both `Xăng ... lít` & `Dầu ... lít` rows matching paper form -->
              <tr class="no-print bg-slate-50">
                <td colspan="3" class="border-b border-slate-300 px-2 py-1">
                  <div class="flex items-center justify-between gap-1.5">
                    <div class="flex gap-1">
                      <button
                        type="button"
                        class="px-2 py-0.5 rounded border text-[10.5px] font-bold cursor-pointer"
                        :class="draft.fuel_kind === 'GASOLINE' ? 'bg-emerald-50 border-emerald-500 text-emerald-900' : 'bg-white border-slate-200 text-slate-600'"
                        data-testid="btn_dwr_fuel_gasoline"
                        @click="switchFuelKind('GASOLINE')"
                      >
                        ⛽ Xăng
                      </button>
                      <button
                        type="button"
                        class="px-2 py-0.5 rounded border text-[10.5px] font-bold cursor-pointer"
                        :class="draft.fuel_kind === 'DIESEL' ? 'bg-amber-50 border-amber-500 text-amber-900' : 'bg-white border-slate-200 text-slate-600'"
                        data-testid="btn_dwr_fuel_diesel"
                        @click="switchFuelKind('DIESEL')"
                      >
                        🛢️ Dầu DO
                      </button>
                    </div>
                    <input
                      v-model.number="draft.fuel_liters"
                      type="number"
                      min="0"
                      step="0.5"
                      data-testid="inp_dwr_fuel_liters"
                      class="w-[74px] px-1.5 py-0.5 rounded border border-slate-300 bg-white text-right font-mono font-bold text-[11px]"
                    >
                  </div>
                </td>
              </tr>
              <tr>
                <td colspan="2" class="border-b border-r border-slate-800 px-2 py-1">Xăng</td>
                <td class="border-b border-slate-800 px-2 py-1 text-right font-mono font-bold">
                  {{ draft.fuel_kind === 'GASOLINE' && draft.fuel_liters > 0 ? draft.fuel_liters : '' }} <span class="font-normal">lít</span>
                </td>
              </tr>
              <tr>
                <td colspan="2" class="border-b border-r border-slate-800 px-2 py-1">Dầu</td>
                <td class="border-b border-slate-800 px-2 py-1 text-right font-mono font-bold">
                  {{ draft.fuel_kind === 'DIESEL' && draft.fuel_liters > 0 ? draft.fuel_liters : '' }} <span class="font-normal">lít</span>
                </td>
              </tr>
            </tbody>
          </table>

          <!-- Summed 3 Fees Helper Strip (edit mode visibility, hidden on print) -->
          <div
            class="no-print bg-emerald-50/80 border-b border-slate-800 px-2 py-1 text-[10.5px] font-bold text-emerald-950"
            data-testid="lbl_dwr_summed_leg_fees"
          >
            💳 Đỗ xe: <b>{{ fmtNum(computedParkingTotal) }}</b> · ACV: <b>{{ fmtNum(computedAcvTotal) }}</b> · VETC: <b>{{ fmtNum(computedVetcTotal) }}</b>
          </div>

          <!-- 3. `Kiểm tra hàng ngày` Header + 8x2 Bordered Checklist Grid matching `IMG_20261228_110042.jpg` -->
          <div class="bg-slate-100 border-b border-slate-800 px-2.5 py-1 flex items-center justify-between">
            <span class="font-extrabold text-[11.5px] mx-auto">Kiểm tra hàng ngày</span>
            <button
              type="button"
              class="no-print text-[10px] font-bold text-blue-700 hover:underline cursor-pointer"
              @click="checkAll16"
            >
              ✓ {{ passedCount }}/16
            </button>
          </div>

          <table class="w-full border-collapse text-[11px]">
            <tbody>
              <tr v-for="(pair, rIdx) in BILLING_CHECKLIST_16_PAIRS" :key="`chk_row_${rIdx}`">
                <td class="border-t border-r border-slate-700 px-1.5 py-1 w-6 text-center">
                  <input
                    v-model="draft.checklist[pair[0].key]"
                    type="checkbox"
                    class="accent-slate-900 cursor-pointer"
                  >
                </td>
                <td class="border-t border-r border-slate-700 px-1.5 py-1 w-1/2">
                  {{ itemText(pair[0]) }}
                </td>
                <td class="border-t border-r border-slate-700 px-1.5 py-1 w-6 text-center">
                  <input
                    v-model="draft.checklist[pair[1].key]"
                    type="checkbox"
                    class="accent-slate-900 cursor-pointer"
                  >
                </td>
                <td class="border-t border-slate-700 px-1.5 py-1 w-1/2">
                  {{ itemText(pair[1]) }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <!-- Authentic Bottom Hotline Support Note & 2 Signatures matching `IMG_20261228_110042.jpg` -->
      <div class="pt-1 space-y-3">
        <div class="text-[11.5px] italic text-slate-800 leading-snug">
          <div>
            For any queries or complaints, please kindly call Japanese customer support &nbsp;&nbsp;
            <b>Mr. Ohno (Tel: 0909 867 725)</b> &nbsp;&nbsp;
            <b>Ms. Trang (Tel: 0915 006 689)</b>
          </div>
          <div>
            <b>Ms. Iwasaki (Tel: 0913 186 955)</b> or our Operator: <b>0915 809 188 (Ha noi)</b>, Tel: <b>0913 021 239 (Hai Phong)</b> .
          </div>
        </div>

        <div class="sig-grid-2 grid grid-cols-2 gap-8 pt-1 pb-2 text-center text-[13px]">
          <div>
            <div class="font-bold">Driver's Signature (Lái xe ký)</div>
            <div class="h-10 flex items-end justify-center italic text-[12px] text-slate-800">
              {{ draft.driver_signed ? draft.driver_name : '' }}
            </div>
          </div>
          <div>
            <div class="font-bold">Operator's signature (Điều hành ký)</div>
            <div class="h-10 flex items-end justify-center">
              <label class="inline-flex items-center gap-1.5 cursor-pointer no-print text-[12px] font-sans font-bold text-blue-800">
                <input v-model="draft.operator_signed" type="checkbox" class="accent-blue-700">
                <span>{{ bi('Xác nhận Điều hành đã kiểm tra & ký duyệt', '運行管理者の確認・承認済', 'Operator Checked & Signed') }}</span>
              </label>
              <span v-if="draft.operator_signed" class="hidden print:inline italic text-[12px]">✓ Đã kiểm tra</span>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { CheckCircle2, FileText, Plus, Printer } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import { openPrintWindowA4 } from '~/lib/billingReportExporter'
import {
  buildDailyWorkingReportDocxBytes,
  triggerDocxDownload
} from '~/lib/docxDocumentBuilder'
import {
  BILLING_CHECKLIST_16_PAIRS,
  type BillingStatementBundleDto,
  type ChecklistMetaItem,
  type DailyActivityRowDto,
  type TripLegLogDto
} from '~/types/billingReports'

const props = defineProps<{
  bundle: BillingStatementBundleDto
  selectedDateIso: string
}>()

const emit = defineEmits<{
  'update:selectedDateIso': [nextDate: string]
  saveDailyReport: [payload: Record<string, unknown>]
}>()

const { bi, lang } = useNori()
const dailyPaperRef = ref<HTMLElement | null>(null)

const activeDay = computed<DailyActivityRowDto | undefined>(() =>
  props.bundle.activity_days.find(d => d.date_iso === props.selectedDateIso)
  || props.bundle.activity_days[0]
)

const dateParts = computed(() => {
  const raw = activeDay.value?.date_dmy || '25/11/2026'
  const parts = raw.split('/')
  return {
    dd: parts[0] || '25',
    mm: parts[1] || '11',
    yyyy: parts[2] || '2026'
  }
})

const draft = reactive<{
  driver_name: string
  rental_pay_mode: string
  fuel_kind: 'GASOLINE' | 'DIESEL'
  refuel_odo_km: number
  refuel_station: string
  fuel_liters: number
  driver_signed: boolean
  operator_signed: boolean
  note: string
  checklist: Record<string, boolean>
  legs: TripLegLogDto[]
}>({
  driver_name: '',
  rental_pay_mode: 'MONTHLY',
  fuel_kind: 'GASOLINE',
  refuel_odo_km: 0,
  refuel_station: '',
  fuel_liters: 0,
  driver_signed: true,
  operator_signed: false,
  note: '',
  checklist: {},
  legs: []
})

function hydrateFromActiveDay(d: DailyActivityRowDto | undefined): void {
  if (!d) return
  draft.driver_name = d.driver_name || props.bundle.terms.driver_name
  draft.rental_pay_mode = d.rental_pay_mode === 'MONTHLY_CONTRACT' ? 'MONTHLY' : (d.rental_pay_mode || 'MONTHLY')
  draft.refuel_odo_km = d.refuel_odo_km || 0
  draft.refuel_station = d.refuel_station || ''
  if ((d.fuel_diesel_liters || 0) > 0 && (d.fuel_gasoline_liters || 0) <= 0) {
    draft.fuel_kind = 'DIESEL'
    draft.fuel_liters = d.fuel_diesel_liters
  } else if ((d.fuel_gasoline_liters || 0) > 0) {
    draft.fuel_kind = 'GASOLINE'
    draft.fuel_liters = d.fuel_gasoline_liters
  } else {
    draft.fuel_kind = props.bundle.terms.fuel_type?.toUpperCase() === 'DIESEL' ? 'DIESEL' : 'GASOLINE'
    draft.fuel_liters = 0
  }
  draft.driver_signed = d.driver_signed || true
  draft.operator_signed = d.operator_signed
  draft.note = d.note || ''

  const nextChk: Record<string, boolean> = {}
  for (const [l, r] of BILLING_CHECKLIST_16_PAIRS) {
    nextChk[l.key] = d.checklist?.[l.key] !== false
    nextChk[r.key] = d.checklist?.[r.key] !== false
  }
  draft.checklist = nextChk

  if (d.legs.length > 0) {
    const mapped = d.legs.map(l => ({
      ...l,
      parking_toll_fee_vnd: l.parking_toll_fee_vnd || 0,
      acv_airport_fee_vnd: l.acv_airport_fee_vnd || 0,
      vetc_ex_vat_vnd: l.vetc_ex_vat_vnd || 0
    }))
    const sumP = mapped.reduce((s, l) => s + (l.parking_toll_fee_vnd || 0), 0)
    const sumA = mapped.reduce((s, l) => s + (l.acv_airport_fee_vnd || 0), 0)
    const sumV = mapped.reduce((s, l) => s + (l.vetc_ex_vat_vnd || 0), 0)
    if (mapped[0]) {
      if (sumP === 0 && d.parking_bridge_fee_vnd > 0) {
        mapped[0].parking_toll_fee_vnd = d.parking_bridge_fee_vnd
      }
      if (sumA === 0 && d.acv_airport_fee_vnd > 0) {
        mapped[0].acv_airport_fee_vnd = d.acv_airport_fee_vnd
      }
      if (sumV === 0 && d.vetc_ex_vat_vnd > 0) {
        mapped[0].vetc_ex_vat_vnd = d.vetc_ex_vat_vnd
      }
    }
    draft.legs = mapped
  } else {
    draft.legs = [
      {
        leg_seq: 1,
        from_place: 'Điểm đón theo lộ trình',
        to_place: props.bundle.terms.schedule_label,
        start_time: d.work_start_time || props.bundle.terms.weekday_start_time,
        end_time: d.work_end_time || props.bundle.terms.weekday_end_time,
        odo_start_km: d.odo_start_km || 20000,
        odo_end_km: d.odo_end_km || 20045,
        distance_km: d.distance_km || 45,
        parking_toll_fee_vnd: d.parking_bridge_fee_vnd || 0,
        acv_airport_fee_vnd: d.acv_airport_fee_vnd || 0,
        vetc_ex_vat_vnd: d.vetc_ex_vat_vnd || 0,
        passenger_signature: d.passenger_signed_name || '',
        note: d.note || ''
      }
    ]
  }
}

watch(activeDay, d => hydrateFromActiveDay(d), { immediate: true })

function switchFuelKind(nextKind: 'GASOLINE' | 'DIESEL'): void {
  draft.fuel_kind = nextKind
}

function legTotalFee(leg: TripLegLogDto): number {
  return (Number(leg.parking_toll_fee_vnd) || 0)
    + (Number(leg.acv_airport_fee_vnd) || 0)
    + (Number(leg.vetc_ex_vat_vnd) || 0)
}

function onLegEndOdoInput(idx: number): void {
  const cur = draft.legs[idx]
  const next = draft.legs[idx + 1]
  if (cur && next && cur.odo_end_km > 0) {
    next.odo_start_km = cur.odo_end_km
  }
}

function addChainedLeg(): void {
  const last = draft.legs[draft.legs.length - 1]
  const prevOdo = last?.odo_end_km || 20000
  draft.legs.push({
    leg_seq: draft.legs.length + 1,
    from_place: last?.to_place || '',
    to_place: '',
    start_time: last?.end_time || '13:30',
    end_time: props.bundle.terms.weekday_end_time,
    odo_start_km: prevOdo,
    odo_end_km: prevOdo + 10,
    distance_km: 10,
    parking_toll_fee_vnd: 0,
    acv_airport_fee_vnd: 0,
    vetc_ex_vat_vnd: 0,
    passenger_signature: last?.passenger_signature || '',
    note: ''
  })
}

function checkAll16(): void {
  for (const [l, r] of BILLING_CHECKLIST_16_PAIRS) {
    draft.checklist[l.key] = true
    draft.checklist[r.key] = true
  }
}

const blankPadCount = computed(() => Math.max(0, 12 - draft.legs.length))

const passedCount = computed(() =>
  Object.values(draft.checklist).filter(Boolean).length
)

function parseHhmmToMin(raw: string): number | null {
  const m = /^(\d{1,2}):(\d{2})$/.exec((raw || '').trim())
  if (!m) return null
  return Number(m[1]) * 60 + Number(m[2])
}

const computedWorkStart = computed(() => {
  let bestStr = draft.legs[0]?.start_time || ''
  let bestMin = Infinity
  for (const l of draft.legs) {
    const m = parseHhmmToMin(l.start_time)
    if (m !== null && m < bestMin) {
      bestMin = m
      bestStr = l.start_time.trim()
    }
  }
  return bestStr
})

const computedWorkEnd = computed(() => {
  let bestStr = draft.legs[draft.legs.length - 1]?.end_time || ''
  let bestMin = -1
  for (const l of draft.legs) {
    const m = parseHhmmToMin(l.end_time)
    if (m !== null && m > bestMin) {
      bestMin = m
      bestStr = l.end_time.trim()
    }
  }
  return bestStr
})

const previewOvertimeHms = computed(() => {
  const ws = parseHhmmToMin(computedWorkStart.value)
  const we = parseHhmmToMin(computedWorkEnd.value)
  if (ws === null || we === null) return '0:00:00'
  const isSun = Boolean(activeDay.value?.is_sunday_calendar)
  const stdS = parseHhmmToMin(isSun ? props.bundle.terms.weekend_start_time : props.bundle.terms.weekday_start_time) ?? 480
  const stdE = parseHhmmToMin(isSun ? props.bundle.terms.weekend_end_time : props.bundle.terms.weekday_end_time) ?? (isSun ? 1020 : 1200)
  const effWe = we < ws ? we + 1440 : we
  const otMin = Math.max(0, stdS - ws) + Math.max(0, effWe - stdE)
  const h = Math.floor(otMin / 60)
  const rem = otMin % 60
  return `${h}:${String(rem).padStart(2, '0')}:00 (${(otMin / 60).toFixed(2)}h)`
})

const computedOdoStart = computed(() => {
  const positives = draft.legs.map(l => Number(l.odo_start_km) || 0).filter(v => v > 0)
  return positives.length ? Math.min(...positives) : 0
})

const computedOdoEnd = computed(() => {
  const positives = draft.legs.map(l => Number(l.odo_end_km) || 0).filter(v => v > 0)
  return positives.length ? Math.max(...positives) : 0
})

const computedDistanceKm = computed(() => Math.max(0, computedOdoEnd.value - computedOdoStart.value))
const computedParkingTotal = computed(() =>
  draft.legs.reduce((s, l) => s + Math.max(0, Number(l.parking_toll_fee_vnd) || 0), 0)
)
const computedAcvTotal = computed(() =>
  draft.legs.reduce((s, l) => s + Math.max(0, Number(l.acv_airport_fee_vnd) || 0), 0)
)
const computedVetcTotal = computed(() =>
  draft.legs.reduce((s, l) => s + Math.max(0, Number(l.vetc_ex_vat_vnd) || 0), 0)
)

function itemText(item: ChecklistMetaItem): string {
  if (lang.value === 'ja') return item.ja
  if (lang.value === 'en') return item.en
  return item.vi
}

function buildActiveSnapshot(): DailyActivityRowDto | null {
  if (!activeDay.value) return null
  return {
    ...activeDay.value,
    driver_name: draft.driver_name,
    rental_pay_mode: draft.rental_pay_mode,
    work_start_time: computedWorkStart.value,
    work_end_time: computedWorkEnd.value,
    odo_start_km: computedOdoStart.value,
    odo_end_km: computedOdoEnd.value,
    distance_km: computedDistanceKm.value,
    parking_bridge_fee_vnd: computedParkingTotal.value,
    acv_airport_fee_vnd: computedAcvTotal.value,
    vetc_ex_vat_vnd: computedVetcTotal.value,
    refuel_odo_km: draft.refuel_odo_km,
    refuel_station: draft.refuel_station,
    fuel_gasoline_liters: draft.fuel_kind === 'GASOLINE' ? (Number(draft.fuel_liters) || 0) : 0,
    fuel_diesel_liters: draft.fuel_kind === 'DIESEL' ? (Number(draft.fuel_liters) || 0) : 0,
    checklist: { ...draft.checklist },
    operator_signed: draft.operator_signed,
    legs: draft.legs.map((l, idx) => ({
      ...l,
      leg_seq: idx + 1,
      distance_km: Math.max(0, (l.odo_end_km || 0) - (l.odo_start_km || 0))
    }))
  }
}

function saveDailySheet(): void {
  if (!activeDay.value) return
  emit('saveDailyReport', {
    contract_id: props.bundle.terms.contract_id,
    vehicle_id: props.bundle.terms.vehicle_id,
    driver_id: props.bundle.terms.driver_id,
    driver_name: draft.driver_name,
    report_date: activeDay.value.date_iso,
    rental_pay_mode: draft.rental_pay_mode,
    day_kind: activeDay.value.is_sunday_calendar ? 'SUNDAY' : 'WEEKDAY',
    work_start_time: computedWorkStart.value,
    work_end_time: computedWorkEnd.value,
    odo_start_km: computedOdoStart.value,
    odo_end_km: computedOdoEnd.value,
    parking_bridge_fee_vnd: computedParkingTotal.value,
    acv_airport_fee_vnd: computedAcvTotal.value,
    vetc_ex_vat_vnd: computedVetcTotal.value,
    refuel_odo_km: Number(draft.refuel_odo_km) || 0,
    refuel_station: draft.refuel_station,
    fuel_gasoline_liters: draft.fuel_kind === 'GASOLINE' ? (Number(draft.fuel_liters) || 0) : 0,
    fuel_diesel_liters: draft.fuel_kind === 'DIESEL' ? (Number(draft.fuel_liters) || 0) : 0,
    checklist: draft.checklist,
    driver_signed: true,
    operator_signed: true,
    passenger_signed_name: draft.legs[0]?.passenger_signature || '',
    status: 'APPROVED',
    note: draft.note,
    legs: draft.legs.map((l, idx) => ({
      leg_seq: idx + 1,
      from_place: l.from_place,
      to_place: l.to_place,
      start_time: l.start_time,
      end_time: l.end_time,
      odo_start_km: Number(l.odo_start_km) || 0,
      odo_end_km: Number(l.odo_end_km) || 0,
      parking_toll_fee_vnd: Math.max(0, Number(l.parking_toll_fee_vnd) || 0),
      acv_airport_fee_vnd: Math.max(0, Number(l.acv_airport_fee_vnd) || 0),
      vetc_ex_vat_vnd: Math.max(0, Number(l.vetc_ex_vat_vnd) || 0),
      passenger_signature: l.passenger_signature,
      note: l.note || ''
    }))
  })
}

function exportDailyDocx(): void {
  const snap = buildActiveSnapshot()
  if (!snap) return
  const bytes = buildDailyWorkingReportDocxBytes(props.bundle.terms, snap)
  const safePlate = props.bundle.terms.plate_no.replace(/[^a-zA-Z0-9._-]+/g, '_')
  triggerDocxDownload(
    bytes,
    `Daily_Working_Report_${safePlate}_${snap.date_iso}.docx`
  )
}

function printDailySheetPdf(): void {
  if (!dailyPaperRef.value || !activeDay.value) return
  // Clone DOM and replace live inputs with static text so PDF print output shows clean paper values
  const clone = dailyPaperRef.value.cloneNode(true) as HTMLElement
  const srcInputs = dailyPaperRef.value.querySelectorAll('input')
  const cloneInputs = clone.querySelectorAll('input')
  srcInputs.forEach((inp, idx) => {
    const target = cloneInputs[idx]
    if (!target) return
    if (inp.type === 'checkbox' || inp.type === 'radio') {
      const box = document.createElement('span')
      box.textContent = inp.checked ? '☑' : '☐'
      box.style.fontWeight = '700'
      target.replaceWith(box)
    } else {
      const span = document.createElement('span')
      span.textContent = inp.value
      span.className = inp.className
      target.replaceWith(span)
    }
  })
  openPrintWindowA4(
    `Daily_Working_Report_${props.bundle.terms.plate_no}_${activeDay.value.date_iso}`,
    clone.innerHTML,
    true
  )
}

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}
</script>
