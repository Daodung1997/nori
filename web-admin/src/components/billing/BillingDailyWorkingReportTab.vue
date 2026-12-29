<template>
  <div class="space-y-3" data-testid="tab_billing_daily_working_report">
    <!-- Minimalist Read-Only Date Selector & PDF / Word (.docx) Export Bar -->
    <div class="flex flex-wrap items-center justify-between gap-2.5 pb-2 border-b border-slate-200">
      <div class="flex flex-wrap items-center gap-2">
        <label class="text-[12px] font-semibold text-slate-700">
          {{ bi('Chọn ngày xem Báo cáo Công việc Hàng ngày:', '表示する運転日報の日付:', 'Select Daily Working Report Date:') }}
        </label>
        <select
          :value="selectedDateIso"
          class="input !w-auto !h-8 font-semibold text-[12.5px]"
          data-testid="sel_daily_working_report_date"
          @change="emit('update:selectedDateIso', ($event.target as HTMLSelectElement).value)"
        >
          <option
            v-for="d in bundle.activity_days"
            :key="`opt_dwr_${d.date_iso}`"
            :value="d.date_iso"
          >
            {{ d.date_dmy }} ({{ d.weekday_short }}) — {{ d.distance_km > 0 ? `${d.distance_km} km` : bi('Không phát sinh', '稼働なし', 'No activity') }}{{ d.legs.length ? ` · ${d.legs.length} chặng` : '' }}{{ d.is_substitute_vehicle && d.plate_no ? ` · BU ${d.plate_no}` : (d.is_substitute_driver && d.driver_name ? ` · Lái thay ${d.driver_name}` : '') }}
          </option>
        </select>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-sm !h-8"
          data-testid="btn_print_daily_working_report"
          @click="printDailySheetPdf"
        >
          <Printer class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất PDF', 'PDF出力', 'Export PDF') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm !h-8 !bg-slate-900 !text-white !border-slate-900 hover:!bg-slate-800"
          data-testid="btn_export_daily_docx"
          @click="exportDailyDocx"
        >
          <FileText class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất Word (.docx)', 'Word出力 (.docx)', 'Export Word (.docx)') }}</span>
        </button>
      </div>
    </div>

    <!-- 1:1 Monochrome Read-Only Landscape Paper Sheet matching `IMG_20261228_110042.jpg` -->
    <div
      ref="dailyPaperRef"
      class="bg-white border border-slate-300 px-6 py-6 md:px-8 md:py-7 space-y-2.5 text-black"
      style="font-family: 'Times New Roman', Times, serif;"
      data-testid="paper_daily_working_report"
    >
      <!-- Top 3-Column Header matching `IMG_20261228_110042.jpg` -->
      <div class="dwr-header-grid grid grid-cols-1 xl:grid-cols-12 gap-3 items-end">
        <!-- Left (5/12): Monochrome Geometric Logitem Logo + Company + Date + Customer + Car Type + Plate -->
        <div class="xl:col-span-5 space-y-1 text-[13px] leading-[1.35]">
          <div class="dwr-brand-row flex items-center gap-2 pb-1">
            <svg
              viewBox="0 0 48 36"
              width="36"
              height="26"
              class="report-company-logo report-company-logo--sm w-9 h-[26px] shrink-0 text-black block"
              aria-hidden="true"
            >
              <polygon points="18,2 34,10 18,26 4,18" fill="currentColor" />
              <polygon points="18,16 32,23 44,17 44,27 26,35 10,27" fill="currentColor" />
              <circle cx="23" cy="14" r="4.2" fill="#ffffff" />
            </svg>
            <div class="font-bold text-[13px] uppercase tracking-tight leading-tight">
              {{ bundle.terms.vendor_company_en }}
            </div>
          </div>

          <div>
            <span>Date:</span>
            <span class="inline-block min-w-[34px] text-center">{{ dateParts.dd }}</span> /
            <span class="inline-block min-w-[34px] text-center">{{ dateParts.mm }}</span> /
            <span class="inline-block min-w-[44px] text-center">{{ dateParts.yyyy }}</span>
          </div>
          <div>
            <span>Company's name (Tên công ty): </span>
            <span>{{ bundle.terms.customer_name }}</span>
          </div>
          <div>
            <span>Type of car (Loại xe) : </span>
            <span>{{ displayVehicleModel }}</span>
          </div>
          <div>
            <span>Registered number (Biển đăng ký): </span>
            <span>{{ displayPlateNo }}</span>
          </div>
        </div>

        <!-- Middle (3.5 -> 4 cols): Contract No. + Driver's name -->
        <div class="xl:col-span-4 space-y-1.5 text-[13px] pb-0.5">
          <div>
            <span>Contract No. (Số hợp đồng): </span>
            <span>{{ bundle.terms.cca_no || bundle.terms.contract_id }}</span>
          </div>
          <div>
            <span>Driver's name (Họ và tên lái xe): </span>
            <span>{{ displayDriverName }}</span>
          </div>
        </div>

        <!-- Right (3 cols): Title + Asterisks + For Logitem Use -->
        <div class="xl:col-span-3 text-center leading-tight pb-0.5">
          <div class="text-[14.5px] font-bold uppercase">
            DAILY WORKING REPORT
          </div>
          <div class="text-[13px] font-bold uppercase mt-0.5">
            BÁO CÁO CÔNG VIỆC HÀNG NGÀY
          </div>
          <div class="text-[11px] tracking-[0.14em] font-bold my-0.5">
            ****************************
          </div>
          <div class="text-[12.5px] font-bold">
            For Logitem Use (Phần nội bộ Cty)
          </div>
        </div>
      </div>

      <!-- Main 2-Panel Split matching `IMG_20261228_110042.jpg`: LEFT (~71%) = 10-Col Bordered Table | RIGHT (~28%) = For Logitem Use -->
      <div class="split-grid grid grid-cols-1 xl:grid-cols-12 gap-3 items-start">
        <!-- LEFT PANEL: Exact 10-Column Read-Only Paper Table (13 rows total) -->
        <div class="dwr-left-panel xl:col-span-9 overflow-x-auto min-w-0">
          <table class="dwr-table dwr-main-table w-full table-fixed border-collapse border border-black text-[12px]">
            <colgroup>
              <col style="width: 15.5%;" />
              <col style="width: 15.5%;" />
              <col style="width: 7.4%;" />
              <col style="width: 7.4%;" />
              <col style="width: 8.8%;" />
              <col style="width: 8.8%;" />
              <col style="width: 6.4%;" />
              <col style="width: 12.2%;" />
              <col style="width: 9.0%;" />
              <col style="width: 9.0%;" />
            </colgroup>
            <thead>
              <tr class="bg-white text-center font-bold">
                <th class="border border-black px-1.5 py-1" colspan="2">
                  <div>Route</div>
                  <div class="font-semibold">Nơi đi</div>
                </th>
                <th class="border border-black px-1 py-1" colspan="2">
                  <div>Working time</div>
                  <div class="font-semibold leading-tight">Thời gian làm việc</div>
                </th>
                <th class="border border-black px-1.5 py-1" colspan="2">
                  <div>Indicator</div>
                  <div class="font-semibold">Chỉ số KM</div>
                </th>
                <th class="border border-black px-1 py-1" rowspan="2">
                  <div>Total Km</div>
                  <div class="font-semibold mt-1">Cự ly</div>
                </th>
                <th class="border border-black px-1 py-1" rowspan="2">
                  <div class="leading-tight font-semibold">Car parking, bridge toll fee, over night</div>
                  <div class="leading-tight font-semibold mt-0.5">Cầu phà, bến bãi,qua đêm</div>
                </th>
                <th class="border border-black px-1 py-1" rowspan="2">
                  <div>Note</div>
                  <div class="font-semibold mt-1">Ghi chú</div>
                </th>
                <th class="border border-black px-1 py-1" rowspan="2">
                  <div>Signature</div>
                  <div class="font-semibold mt-1">Chữ ký</div>
                </th>
              </tr>
              <tr class="bg-white text-center text-[11.5px] font-semibold">
                <th class="border border-black px-1.5 py-1">From(Từ)</th>
                <th class="border border-black px-1.5 py-1">To(Đến)</th>
                <th class="border border-black px-1 py-1">From<br>(Từ)</th>
                <th class="border border-black px-1 py-1">To<br>(Đến)</th>
                <th class="border border-black px-1 py-1">Start<br>Bắt đầu</th>
                <th class="border border-black px-1 py-1">End<br>Kết thúc</th>
              </tr>
            </thead>

            <tbody>
              <tr
                v-for="(row, rIdx) in paddedDisplayRows"
                :key="`dwr_row_${rIdx}`"
                class="dwr-data-row h-[27px] bg-white"
              >
                <td class="border border-black px-1.5 py-0.5">{{ row.from_place }}</td>
                <td class="border border-black px-1.5 py-0.5">{{ row.to_place }}</td>
                <td class="border border-black px-1 py-0.5 text-center tabular-nums">{{ row.start_time }}</td>
                <td class="border border-black px-1 py-0.5 text-center tabular-nums">{{ row.end_time }}</td>
                <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">{{ row.odo_start }}</td>
                <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">{{ row.odo_end }}</td>
                <td class="border border-black px-1 py-0.5 text-center tabular-nums">{{ row.distance }}</td>
                <td class="border border-black px-1.5 py-0.5 text-right tabular-nums">{{ row.fee_text }}</td>
                <td class="border border-black px-1 py-0.5 text-[11px]">{{ row.note }}</td>
                <td class="border border-black px-1.5 py-0.5 text-center italic text-[11.5px]">{{ row.signature }}</td>
              </tr>
            </tbody>
          </table>
        </div>

        <!-- RIGHT PANEL: Pure Black-and-White `For Logitem Use` Box matching `IMG_20261228_110042.jpg` -->
        <div class="dwr-right-panel xl:col-span-3 min-w-0 text-[11.5px]">
          <!-- 1. Top 2x2 Checkboxes sitting right above the bordered internal table (just like the paper form!) -->
          <div class="dwr-paymode-grid grid grid-cols-2 gap-x-3 gap-y-1 px-1 pb-1.5 text-[12px]">
            <div class="dwr-paymode-item flex items-center justify-between">
              <span>Thuê tháng</span>
              <span class="report-chk-box inline-flex items-center justify-center w-3.5 h-3.5 border border-black text-[10px] leading-none font-sans">
                {{ isMonthlyMode ? '✓' : '' }}
              </span>
            </div>
            <div class="dwr-paymode-item flex items-center justify-between">
              <span>TT ngay</span>
              <span class="report-chk-box inline-flex items-center justify-center w-3.5 h-3.5 border border-black text-[10px] leading-none font-sans">
                {{ activeDay?.rental_pay_mode === 'PAY_NOW' ? '✓' : '' }}
              </span>
            </div>
            <div class="dwr-paymode-item flex items-center justify-between">
              <span>Thuê lẻ</span>
              <span class="report-chk-box inline-flex items-center justify-center w-3.5 h-3.5 border border-black text-[10px] leading-none font-sans">
                {{ activeDay?.rental_pay_mode === 'SPOT' ? '✓' : '' }}
              </span>
            </div>
            <div class="dwr-paymode-item flex items-center justify-between">
              <span>TT sau</span>
              <span class="report-chk-box inline-flex items-center justify-center w-3.5 h-3.5 border border-black text-[10px] leading-none font-sans">
                {{ activeDay?.rental_pay_mode === 'PAY_LATER' ? '✓' : '' }}
              </span>
            </div>
          </div>

          <!-- 2. Bordered Internal Table (`Ghi Km`, `KM hoạt động`, `Nhiên liệu`, `Kiểm tra hàng ngày` 16 items) -->
          <table class="dwr-table dwr-right-top-table w-full table-fixed border-collapse border border-black text-[11.2px]">
            <colgroup>
              <col style="width: 24%;" />
              <col style="width: 22%;" />
              <col style="width: 54%;" />
            </colgroup>
            <tbody>
              <tr>
                <td rowspan="2" class="border border-black px-1.5 py-0.5">
                  Ghi Km
                </td>
                <td class="border border-black px-1.5 py-0.5">Bắt đầu</td>
                <td class="border border-black px-1.5 py-0.5 text-right tabular-nums">
                  <div class="flex justify-between">
                    <span class="flex-1 text-right pr-1.5">{{ activeDay?.odo_start_km ? activeDay.odo_start_km : '' }}</span>
                    <span>km</span>
                  </div>
                </td>
              </tr>
              <tr>
                <td class="border border-black px-1.5 py-0.5">Kết thúc</td>
                <td class="border border-black px-1.5 py-0.5 text-right tabular-nums">
                  <div class="flex justify-between">
                    <span class="flex-1 text-right pr-1.5">{{ activeDay?.odo_end_km ? activeDay.odo_end_km : '' }}</span>
                    <span>km</span>
                  </div>
                </td>
              </tr>
              <tr>
                <td class="border border-black px-1.5 py-0.5 leading-tight">KM hoạt<br>động</td>
                <td class="border border-black px-1.5 py-0.5">Tổng</td>
                <td class="border border-black px-1.5 py-0.5 text-right tabular-nums">
                  <div class="flex justify-between">
                    <span class="flex-1 text-right pr-1.5">{{ activeDay?.distance_km ? activeDay.distance_km : '' }}</span>
                    <span>km</span>
                  </div>
                </td>
              </tr>
              <tr>
                <td colspan="2" class="border border-black px-1.5 py-0.5 leading-tight">
                  Km lúc mua<br>Nhiên liệu
                </td>
                <td class="border border-black px-1.5 py-0.5 text-right tabular-nums">
                  <div class="flex justify-between">
                    <span class="flex-1 text-right pr-1.5">{{ activeDay?.refuel_odo_km ? activeDay.refuel_odo_km : '' }}</span>
                    <span>km</span>
                  </div>
                </td>
              </tr>
              <tr>
                <td colspan="3" class="border border-black px-1.5 py-1">
                  <span>Nơi mua nhiên liệu</span>
                  <span v-if="activeDay?.refuel_station" class="ml-1.5">{{ activeDay.refuel_station }}</span>
                </td>
              </tr>
              <tr>
                <td colspan="2" class="border border-black px-1.5 py-0.5 text-center">Xăng</td>
                <td class="border border-black px-1.5 py-0.5 tabular-nums">
                  <div class="flex justify-between">
                    <span class="flex-1 text-right pr-1.5">{{ (activeDay?.fuel_gasoline_liters || 0) > 0 ? activeDay?.fuel_gasoline_liters : '' }}</span>
                    <span>lít</span>
                  </div>
                </td>
              </tr>
              <tr>
                <td colspan="2" class="border border-black px-1.5 py-0.5 text-center">Dầu</td>
                <td class="border border-black px-1.5 py-0.5 tabular-nums">
                  <div class="flex justify-between">
                    <span class="flex-1 text-right pr-1.5">{{ (activeDay?.fuel_diesel_liters || 0) > 0 ? activeDay?.fuel_diesel_liters : '' }}</span>
                    <span>lít</span>
                  </div>
                </td>
              </tr>

              <!-- `Kiểm tra hàng ngày` Header -->
              <tr>
                <td colspan="3" class="border border-black px-1.5 py-0.5 text-center font-bold">
                  Kiểm tra hàng ngày
                </td>
              </tr>
            </tbody>
          </table>

          <!-- 8x2 Static Checklist Table joined seamlessly underneath (strictly sums to 100% width so right border never clips!) -->
          <table class="dwr-table dwr-chk-table w-full table-fixed border-collapse border border-black text-[10.6px] -mt-[1px]">
            <colgroup>
              <col style="width: 9%;" />
              <col style="width: 41%;" />
              <col style="width: 9%;" />
              <col style="width: 41%;" />
            </colgroup>
            <tbody>
              <tr v-for="(pair, rIdx) in BILLING_CHECKLIST_16_PAIRS" :key="`chk_static_${rIdx}`">
                <td class="border border-black px-0.5 py-0.5 text-center">
                  <span class="report-chk-box inline-flex items-center justify-center w-3.5 h-3.5 border border-black text-[10px] leading-none font-sans">
                    {{ hasReport && isChecked(pair[0].key) ? '✓' : '' }}
                  </span>
                </td>
                <td class="border border-black px-1 py-0.5 leading-tight break-words">
                  {{ pair[0].vi }}
                </td>
                <td class="border border-black px-0.5 py-0.5 text-center">
                  <span class="report-chk-box inline-flex items-center justify-center w-3.5 h-3.5 border border-black text-[10px] leading-none font-sans">
                    {{ hasReport && isChecked(pair[1].key) ? '✓' : '' }}
                  </span>
                </td>
                <td class="border border-black px-1 py-0.5 leading-tight break-words">
                  {{ pair[1].vi }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <!-- Authentic Bottom Hotline Support Note & 2 Read-Only Signatures matching `IMG_20261228_110042.jpg` -->
      <div class="pt-1.5 space-y-2 text-[12px]">
        <div class="leading-snug">
          <div>
            For any queries or complaints, please kindly call Japanese customer support &nbsp;
            Mr. Ohno (Tel: 0909 867 725) &nbsp;
            Ms. Trang (Tel: 0915 006 689)
          </div>
          <div>
            Ms. Iwasaki (Tel: 0913 186 955) or our Operator: 0915 809 188 (Ha noi), Tel: 0913 021 239 (Hai Phong) .
          </div>
        </div>

        <div class="sig-grid-2 grid grid-cols-2 gap-8 pt-1 pb-3 text-[13px]">
          <div class="pl-4">
            <div class="font-bold">Driver's Signature (Lái xe ký)</div>
            <div class="h-10 pt-2 pl-6 italic text-[12.5px]">
              {{ hasReport && activeDay?.driver_signed ? displayDriverName : '' }}
            </div>
          </div>
          <div class="text-right pr-8">
            <div class="font-bold">Operator's signature (Điều hành ký)</div>
            <div class="h-10 pt-2 pr-6 italic text-[12.5px]">
              {{ hasReport && activeDay?.operator_signed ? 'Đã kiểm tra' : '' }}
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, ref } from 'vue'
import { FileText, Printer } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import { openPrintWindowA4 } from '~/lib/billingReportExporter'
import {
  buildDailyWorkingReportDocxBytes,
  triggerDocxDownload
} from '~/lib/docxDocumentBuilder'
import {
  BILLING_CHECKLIST_16_PAIRS,
  type BillingStatementBundleDto,
  type DailyActivityRowDto
} from '~/types/billingReports'

const props = defineProps<{
  bundle: BillingStatementBundleDto
  selectedDateIso: string
}>()

const emit = defineEmits<{
  'update:selectedDateIso': [nextDate: string]
}>()

const { bi } = useNori()
const dailyPaperRef = ref<HTMLElement | null>(null)

const activeDay = computed<DailyActivityRowDto | undefined>(() =>
  props.bundle.activity_days.find(d => d.date_iso === props.selectedDateIso)
  || props.bundle.activity_days[0]
)

const hasReport = computed(() =>
  Boolean(activeDay.value && (activeDay.value.report_id || activeDay.value.distance_km > 0 || activeDay.value.work_start_time))
)

const displayDriverName = computed(() =>
  activeDay.value?.driver_name || props.bundle.terms.driver_name
)

const displayVehicleModel = computed(() =>
  activeDay.value?.vehicle_model || props.bundle.terms.vehicle_model
)

const displayPlateNo = computed(() => {
  const dayPlate = activeDay.value?.plate_no || props.bundle.terms.plate_no
  if (
    activeDay.value?.is_substitute_vehicle
    && props.bundle.view_mode !== 'driver'
    && props.bundle.terms.plate_no
    && dayPlate
    && dayPlate !== props.bundle.terms.plate_no
  ) {
    return `${dayPlate} (BU thay ${props.bundle.terms.plate_no})`
  }
  return dayPlate
})

const isMonthlyMode = computed(() => {
  const m = activeDay.value?.rental_pay_mode || 'MONTHLY'
  return m === 'MONTHLY' || m === 'MONTHLY_CONTRACT'
})

const dateParts = computed(() => {
  const raw = activeDay.value?.date_dmy || '25/11/2026'
  const parts = raw.split('/')
  return {
    dd: parts[0] || '25',
    mm: parts[1] || '11',
    yyyy: parts[2] || '2026'
  }
})

interface DisplayPaperRow {
  from_place: string
  to_place: string
  start_time: string
  end_time: string
  odo_start: string
  odo_end: string
  distance: string
  fee_text: string
  note: string
  signature: string
}

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}

const paddedDisplayRows = computed<DisplayPaperRow[]>(() => {
  const d = activeDay.value
  const out: DisplayPaperRow[] = []

  if (d && d.legs.length > 0) {
    d.legs.forEach((leg, idx) => {
      const pFee = (leg.parking_toll_fee_vnd || 0)
        || (idx === 0 && d.legs.every(x => !x.parking_toll_fee_vnd) ? d.parking_bridge_fee_vnd : 0)
      const aFee = (leg.acv_airport_fee_vnd || 0)
        || (idx === 0 && d.legs.every(x => !x.acv_airport_fee_vnd) ? d.acv_airport_fee_vnd : 0)
      const vFee = (leg.vetc_ex_vat_vnd || 0)
        || (idx === 0 && d.legs.every(x => !x.vetc_ex_vat_vnd) ? d.vetc_ex_vat_vnd : 0)
      const totalFee = pFee + aFee + vFee
      const dist = Math.max(0, (leg.odo_end_km || 0) - (leg.odo_start_km || 0))
      out.push({
        from_place: leg.from_place,
        to_place: leg.to_place,
        start_time: leg.start_time || ':',
        end_time: leg.end_time || ':',
        odo_start: leg.odo_start_km > 0 ? String(leg.odo_start_km) : '',
        odo_end: leg.odo_end_km > 0 ? String(leg.odo_end_km) : '',
        distance: dist > 0 ? String(dist) : '',
        fee_text: totalFee > 0 ? fmtNum(totalFee) : '',
        note: leg.note || '',
        signature: leg.passenger_signature || d.passenger_signed_name || ''
      })
    })
  } else if (d && (d.work_start_time || d.odo_end_km > 0)) {
    const totalFee = (d.parking_bridge_fee_vnd || 0) + (d.acv_airport_fee_vnd || 0) + (d.vetc_ex_vat_vnd || 0)
    const schedParts = props.bundle.terms.schedule_label.split('-')
    out.push({
      from_place: schedParts[0]?.trim() || 'Hà Nội',
      to_place: schedParts[schedParts.length - 1]?.trim() || 'Hà Nội',
      start_time: d.work_start_time || ':',
      end_time: d.work_end_time || ':',
      odo_start: d.odo_start_km > 0 ? String(d.odo_start_km) : '',
      odo_end: d.odo_end_km > 0 ? String(d.odo_end_km) : '',
      distance: d.distance_km > 0 ? String(d.distance_km) : '',
      fee_text: totalFee > 0 ? fmtNum(totalFee) : '',
      note: d.note || '',
      signature: d.passenger_signed_name || ''
    })
  }

  const targetCount = Math.max(13, out.length)
  while (out.length < targetCount) {
    out.push({
      from_place: '',
      to_place: '',
      start_time: ':',
      end_time: ':',
      odo_start: '',
      odo_end: '',
      distance: '',
      fee_text: '',
      note: '',
      signature: ''
    })
  }
  return out
})

function isChecked(key: string): boolean {
  return activeDay.value?.checklist?.[key] !== false
}

function exportDailyDocx(): void {
  if (!activeDay.value) return
  const bytes = buildDailyWorkingReportDocxBytes(props.bundle.terms, activeDay.value)
  const rawPlate = activeDay.value.plate_no || props.bundle.terms.plate_no
  const safePlate = rawPlate.replace(/[^a-zA-Z0-9._-]+/g, '_')
  const isDriverMode = props.bundle.view_mode === 'driver'
  const prefixTag = isDriverMode && displayDriverName.value
    ? `${displayDriverName.value.replace(/[^a-zA-Z0-9_-]+/g, '_').slice(0, 22)}_`
    : ''
  triggerDocxDownload(
    bytes,
    `Daily_Working_Report_${prefixTag}${safePlate}_${activeDay.value.date_iso}.docx`
  )
}

function printDailySheetPdf(): void {
  if (!dailyPaperRef.value || !activeDay.value) return
  const rawPlate = activeDay.value.plate_no || props.bundle.terms.plate_no
  openPrintWindowA4(
    `Daily_Working_Report_${rawPlate}_${activeDay.value.date_iso}`,
    dailyPaperRef.value.innerHTML,
    true
  )
}
</script>
