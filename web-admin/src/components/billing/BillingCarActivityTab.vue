<template>
  <div class="space-y-3" data-testid="tab_billing_car_activity">
    <!-- Minimalist Export Bar (Excel .xlsx, Read-Only) -->
    <div class="flex flex-wrap items-center justify-between gap-2 pb-2 border-b border-slate-200">
      <div class="text-[12px] text-slate-600">
        {{ bi(
          'Mẫu Báo cáo Hoạt động của Xe (Details 24-23 & Sheet E VETC — Chế độ chỉ xem, bấm vào dòng ngày có chạy để mở Phiếu ngày)',
          '車両稼働明細表（Details 24-23 & VETC — 閲覧専用・日付行クリックで日報表示）',
          'Details of Car Activity & VETC Sheet E (Read-only — click any operating day row to view its Daily Working Report)'
        ) }}
      </div>

      <button
        type="button"
        class="btn btn-sm !h-8 !bg-slate-900 !text-white !border-slate-900 hover:!bg-slate-800"
        data-testid="btn_export_car_activity_xlsx"
        @click="emit('exportMonthlyXlsx')"
      >
        <FileSpreadsheet class="w-3.5 h-3.5 shrink-0" />
        <span>{{ bi('Xuất Excel (.xlsx)', 'Excel出力 (.xlsx)', 'Export Excel (.xlsx)') }}</span>
      </button>
    </div>

    <!-- 1:1 Read-Only Sheet Container matching `Details 24-23` visual in `YOMIURI SHIMBUN ( Innova 29E 440.32)new.xls` -->
    <div
      class="bg-white border border-slate-300 px-5 py-6 md:px-7 md:py-7 space-y-4 text-black"
      style="font-family: 'Times New Roman', Times, serif;"
    >
      <!-- Title -->
      <div class="text-center">
        <h2 class="text-[20px] font-bold tracking-wide">
          Details of Car Activity
        </h2>
      </div>

      <!-- Borderless Top Metadata Block matching Rows 3-7 of `Details 24-23` -->
      <div class="grid grid-cols-1 lg:grid-cols-12 gap-3 text-[13.5px] leading-[1.4]">
        <!-- Left: Customer's name, Driver's name & Daily time -->
        <div class="lg:col-span-4 space-y-2">
          <div>
            <span>Customer's name : </span>
            <b>{{ bundle.terms.customer_name }}</b>
          </div>
          <div v-if="bundle.terms.driver_name">
            <span>Driver's name : </span>
            <b>{{ bundle.terms.driver_name }}</b>
          </div>
          <div>
            <div class="underline">Daily time</div>
            <div class="grid grid-cols-12 max-w-[200px]">
              <span class="col-span-6">Start time</span>
              <span class="col-span-6">{{ bundle.terms.weekday_start_time }} &nbsp;h</span>
            </div>
            <div class="grid grid-cols-12 max-w-[200px]">
              <span class="col-span-6">Endtime</span>
              <span class="col-span-6">{{ bundle.terms.weekday_end_time }} &nbsp;h</span>
            </div>
          </div>
        </div>

        <!-- Middle: Car No & Sunday & National day -->
        <div class="lg:col-span-4 space-y-2">
          <div>
            <span class="font-bold">Car No</span>
            <b class="ml-5">{{ bundle.terms.vehicle_model }} &nbsp;{{ bundle.terms.plate_no }}</b>
          </div>
          <div>
            <div class="underline">Sunday &amp; National day</div>
            <div class="grid grid-cols-12 max-w-[200px]">
              <span class="col-span-6">Start time</span>
              <span class="col-span-6">{{ bundle.terms.weekend_start_time }} &nbsp;h</span>
            </div>
            <div class="grid grid-cols-12 max-w-[200px]">
              <span class="col-span-6">Endtime</span>
              <span class="col-span-6">{{ bundle.terms.weekend_end_time }} &nbsp;h</span>
            </div>
          </div>
        </div>

        <!-- Right: Contract No & Km / month + Total km -->
        <div class="lg:col-span-4 space-y-1">
          <div class="grid grid-cols-12 max-w-[290px]">
            <span class="col-span-6 font-bold">Contract No</span>
            <span class="col-span-6">{{ bundle.terms.cca_no || bundle.terms.contract_id }}</span>
          </div>
          <div class="grid grid-cols-12 max-w-[290px] items-center">
            <span class="col-span-5">Km / month</span>
            <span class="col-span-4 text-right bg-[#FFFF00] px-1.5">{{ calc.monthly_km_quota }}</span>
            <span class="col-span-3 bg-[#FFFF00] pl-2">km</span>
          </div>
          <div class="grid grid-cols-12 max-w-[290px]">
            <span class="col-span-5 text-slate-600 text-[12px]">Sun, Nat({{ bundle.terms.sunday_holiday_extra_km }})</span>
            <span class="col-span-4 text-right px-1.5">{{ calc.extra_holiday_sunday_km }}</span>
            <span class="col-span-3 pl-2">km</span>
          </div>
          <div class="grid grid-cols-12 max-w-[290px]">
            <span class="col-span-5 underline">Total km</span>
            <span class="col-span-4 text-right px-1.5">{{ calc.effective_km_quota }}</span>
            <span class="col-span-3 pl-2">km</span>
          </div>
        </div>
      </div>

      <!-- Exact 15-Column Matrix (`A11:O44` of `Details 24-23` — Pure White Headers, Black 1px Grid, Read-Only) -->
      <div class="overflow-x-auto">
        <table
          class="w-full border-collapse border border-black text-[12.5px]"
          style="font-family: Arial, 'Helvetica Neue', Helvetica, sans-serif;"
          data-testid="tbl_car_activity_24_23"
        >
          <thead>
            <tr class="bg-white text-black text-center font-normal" style="font-family: 'Times New Roman', Times, serif;">
              <th rowspan="2" class="border border-black px-2 py-1.5 w-[86px] font-normal">
                <div>Ngày</div>
                <div class="mt-1">Tháng</div>
                <div class="mt-0.5">Date</div>
              </th>
              <th rowspan="2" class="border border-black px-1.5 py-1.5 w-[44px]" />
              <th colspan="3" class="border border-black px-2 py-1.5 font-normal">
                T.gian làm việc - Working time
              </th>
              <th colspan="3" class="border border-black px-2 py-1.5 font-normal">
                Cây số xe chạy - Number of KM
              </th>
              <th colspan="3" class="border border-black px-2 py-1.5 font-normal">
                Cầu phà bến bãi
              </th>
              <th rowspan="2" class="border border-black px-1 py-1.5 w-[42px] font-normal align-top">
                Over<br>night
              </th>
              <th rowspan="2" class="border border-black px-1 py-1.5 w-[44px] font-normal">
                <div class="[writing-mode:vertical-rl] mx-auto max-h-[96px] text-[11.5px] leading-tight">
                  Air conditional (hr)
                </div>
              </th>
              <th rowspan="2" class="border border-black px-1 py-1.5 w-[40px] font-normal">
                <div class="[writing-mode:vertical-rl] mx-auto max-h-[96px] text-[11.5px] leading-tight">
                  National day
                </div>
              </th>
              <th rowspan="2" class="border border-black px-1 py-1.5 w-[46px] font-normal bg-[#FFFFCC]">
                <div class="[writing-mode:vertical-rl] mx-auto max-h-[96px] text-[11.5px] leading-tight">
                  Note &amp; Sunday
                </div>
              </th>
            </tr>
            <tr class="bg-white text-black text-center font-normal text-[11.5px]" style="font-family: 'Times New Roman', Times, serif;">
              <th class="border border-black px-1.5 py-1 font-normal w-[64px]">Bắt đầu<br>Beginning</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[64px]">Kết thúc<br>Ending</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[72px]">Giờ<br>Over Time</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[72px]">Bắt đầu<br>At departure</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[74px]">Kết thúc<br>At destination</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[64px]">Cự ly<br>Distance</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[88px]">Car parking<br>fee, bridge<br>toll fee</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[74px] bg-[#FFFFCC] text-[#CC0000]">ACV</th>
              <th class="border border-black px-1.5 py-1 font-normal w-[76px]">VETC<br>(ex VAT)</th>
            </tr>
          </thead>

          <tbody>
            <tr
              v-for="d in bundle.activity_days"
              :key="d.date_iso"
              class="bg-white"
              :class="(d.work_start_time || d.odo_end_km > 0) ? 'cursor-pointer hover:bg-slate-50' : ''"
              :title="(d.work_start_time || d.odo_end_km > 0) ? bi('Bấm để xem Báo cáo Công việc Hàng ngày của ngày này', 'クリックして当日の運転日報を表示', 'Click to view Daily Working Report for this date') : ''"
              @click="(d.work_start_time || d.odo_end_km > 0) && emit('inspectDailySheet', d.date_iso)"
            >
              <td
                class="border border-black px-1.5 py-0.5 text-center whitespace-nowrap text-[12px]"
                :class="d.is_sunday_calendar ? 'bg-[#FFFFCC]' : ''"
              >
                {{ d.date_dmy }}
              </td>
              <!-- Only Column B (`Sun`) has green background `#00CC00`, matching `Details 24-23` visual 1:1 -->
              <td
                class="border border-black px-1.5 py-0.5 text-center text-[12px]"
                :class="d.is_sunday_calendar ? 'bg-[#00CC00]' : ''"
              >
                {{ d.weekday_short }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">
                {{ d.work_start_time || '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">
                {{ d.work_end_time || '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">
                {{ (d.work_start_time || d.odo_end_km > 0) ? d.overtime_hms : '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">
                {{ d.odo_start_km > 0 ? d.odo_start_km : '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">
                {{ d.odo_end_km > 0 ? d.odo_end_km : '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">
                {{ (d.work_start_time || d.odo_end_km > 0) ? d.distance_km : '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-right tabular-nums">
                {{ d.parking_bridge_fee_vnd > 0 ? fmtNum(d.parking_bridge_fee_vnd) : '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums bg-[#FFFFCC] text-[#CC0000]">
                {{ d.acv_airport_fee_vnd > 0 ? fmtNum(d.acv_airport_fee_vnd) : '' }}
              </td>
              <td class="border border-black px-1.5 py-0.5 text-center tabular-nums">
                {{ d.vetc_ex_vat_vnd > 0 ? fmtNum(d.vetc_ex_vat_vnd) : '' }}
              </td>
              <td class="border border-black px-1 py-0.5 text-center tabular-nums">
                {{ d.overnight_count > 0 ? d.overnight_count : '' }}
              </td>
              <td class="border border-black px-1 py-0.5 text-center tabular-nums">
                {{ d.ac_extra_hours > 0 ? d.ac_extra_hours : '' }}
              </td>
              <td class="border border-black px-1 py-0.5 text-center tabular-nums">
                {{ d.holiday_day_count > 0 ? d.holiday_day_count : '' }}
              </td>
              <td
                class="border border-black px-1 py-0.5 text-center tabular-nums bg-[#FFFFCC] text-[10.5px] leading-tight"
                :title="daySwapTooltip(d)"
              >
                <div>{{ d.sunday_sub_day_count > 0 ? d.sunday_sub_day_count : '' }}</div>
                <div v-if="d.is_substitute_vehicle" class="font-bold text-slate-900">BU</div>
                <div v-else-if="d.is_substitute_driver" class="font-semibold text-slate-800">LT</div>
              </td>
            </tr>
          </tbody>

          <!-- Exact White `Total` Row with Bold Top & Bottom Black Borders matching Row 44 of `Details 24-23` -->
          <tfoot>
            <tr class="bg-white text-black font-bold text-[13px] border-t-2 border-b-2 border-black">
              <td class="border border-black px-2 py-1 text-left">
                Total
              </td>
              <td class="border border-black px-1.5 py-1" />
              <td class="border border-black px-1.5 py-1" />
              <td class="border border-black px-1.5 py-1" />
              <td class="border border-black px-1.5 py-1 text-center tabular-nums">
                {{ calc.total_overtime_hms }}
              </td>
              <td class="border border-black px-1.5 py-1" />
              <td class="border border-black px-1.5 py-1" />
              <td class="border border-black px-1.5 py-1 text-center tabular-nums">
                {{ calc.total_actual_km }}
              </td>
              <td class="border border-black px-1.5 py-1 text-center tabular-nums">
                {{ fmtNum(calc.total_parking_bridge_vnd) }}
              </td>
              <td class="border border-black px-1.5 py-1 text-center tabular-nums bg-[#FFFFCC]">
                {{ fmtNum(calc.total_acv_airport_vnd) }}
              </td>
              <td class="border border-black px-1.5 py-1 text-center tabular-nums">
                {{ fmtNum(calc.total_vetc_ex_vat_vnd) }}
              </td>
              <td class="border border-black px-1 py-1 text-center tabular-nums">
                {{ calc.total_overnight_nights }}
              </td>
              <td class="border border-black px-1 py-1 text-center tabular-nums">0</td>
              <td class="border border-black px-1 py-1 text-center tabular-nums">
                {{ calc.total_national_holiday_days }}
              </td>
              <td class="border border-black px-1 py-1 text-center tabular-nums bg-[#FFFFCC]">
                {{ calc.total_sunday_sub_days }}
              </td>
            </tr>
          </tfoot>
        </table>
      </div>

      <!-- Monochrome Footnote when Contract had 1+ Substitute Vehicle (BU) or Relief Driver days -->
      <div
        v-if="buSwapDays.length > 0 && bundle.view_mode !== 'driver'"
        class="border border-black bg-white px-3 py-2 text-[12px] leading-relaxed"
        data-testid="box_bu_swap_footnote"
      >
        <div class="font-bold">
          * Ghi chú điều xe dự phòng / lái thay trong kỳ (BU = Xe thay thế · LT = Lái phụ thay ca — Cự ly Km &amp; giờ làm việc đã cộng gộp vào Tổng hợp đồng):
        </div>
        <div
          v-for="sw in buSwapDays"
          :key="`bu_fn_${sw.date_iso}`"
          class="pl-2"
        >
          • <b>{{ sw.date_dmy }} ({{ sw.weekday_short }})</b>:
          <span v-if="sw.is_substitute_vehicle">
            Xe BU <b>{{ sw.vehicle_model }} {{ sw.plate_no }}</b> (ODO {{ sw.odo_start_km }} → {{ sw.odo_end_km }} = <b>{{ sw.distance_km }} km</b>)
          </span>
          <span v-else>
            Xe HĐ <b>{{ bundle.terms.plate_no }}</b> ({{ sw.distance_km }} km)
          </span>
          · Lái xe thực chạy: <b>{{ sw.driver_name }}</b>{{ sw.is_substitute_driver ? ' (Lái thay)' : '' }}
        </div>
      </div>

      <!-- Bottom Summary Boxes matching Rows 46-47 of `Details 24-23` (Pure White, Black Border) -->
      <div
        class="grid grid-cols-1 sm:grid-cols-2 gap-y-2.5 gap-x-8 max-w-[660px] pt-1 text-[13.5px] font-bold"
        style="font-family: Arial, 'Helvetica Neue', Helvetica, sans-serif;"
      >
        <div class="flex items-center gap-2.5">
          <span class="w-[115px]">Over distance</span>
          <span class="w-[82px] border border-black bg-white py-0.5 text-center tabular-nums">
            {{ calc.excess_km }}
          </span>
          <span>km</span>
        </div>

        <div class="flex items-center gap-2.5">
          <span class="w-[95px]">Overnight</span>
          <span class="w-[82px] border border-black bg-white py-0.5 text-center tabular-nums">
            {{ calc.total_overnight_nights }}
          </span>
        </div>

        <div class="flex items-center gap-2.5">
          <span class="w-[115px]">Over time</span>
          <span class="w-[82px] border border-black bg-white py-0.5 text-center tabular-nums">
            {{ calc.total_overtime_hours.toFixed(2) }}
          </span>
          <span>h</span>
        </div>

        <div class="flex items-center gap-2.5">
          <span class="w-[95px]">Bridge toll</span>
          <span class="w-[145px] border border-black bg-white py-0.5 text-center tabular-nums">
            {{ fmtNum(calc.total_parking_bridge_vnd) }}
          </span>
          <span>VND</span>
        </div>
      </div>

      <!-- Read-Only `Sheet E` — Electronic VETC Toll Table matching Sheet 3 of `.xls` -->
      <div
        v-if="bundle.vetc_transactions.length"
        class="pt-4 border-t border-slate-300 space-y-2"
        style="font-family: Arial, 'Helvetica Neue', Helvetica, sans-serif;"
      >
        <div class="font-bold text-[12.5px] text-black">
          Sheet E — Chi tiết vé thu phí tự động VETC
        </div>
        <div class="overflow-x-auto">
          <table class="w-full border-collapse border border-black text-[12px]">
            <thead>
              <tr class="bg-white text-center font-bold">
                <th class="border border-black px-2.5 py-1">Thời gian qua trạm</th>
                <th class="border border-black px-2.5 py-1">Mã vé</th>
                <th class="border border-black px-2.5 py-1">Thẻ biển số</th>
                <th class="border border-black px-2.5 py-1">Trạm thu phí</th>
                <th class="border border-black px-2.5 py-1 text-right">Trước thuế</th>
                <th class="border border-black px-2.5 py-1 text-right">VAT</th>
                <th class="border border-black px-2.5 py-1 text-right">Tổng cộng</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="tx in bundle.vetc_transactions" :key="tx.id" class="bg-white">
                <td class="border border-black px-2.5 py-1 text-center tabular-nums">{{ tx.tx_datetime }}</td>
                <td class="border border-black px-2.5 py-1 text-center tabular-nums">{{ tx.ticket_code }}</td>
                <td class="border border-black px-2.5 py-1 text-center">{{ tx.plate_tag }}</td>
                <td class="border border-black px-2.5 py-1">{{ tx.station_name }}</td>
                <td class="border border-black px-2.5 py-1 text-right tabular-nums">{{ fmtNum(tx.amount_ex_vat_vnd) }}</td>
                <td class="border border-black px-2.5 py-1 text-right tabular-nums">{{ fmtNum(tx.vat_vnd) }}</td>
                <td class="border border-black px-2.5 py-1 text-right tabular-nums">{{ fmtNum(tx.amount_inc_vat_vnd) }}</td>
              </tr>
            </tbody>
            <tfoot>
              <tr class="bg-white font-bold">
                <td colspan="4" class="border border-black px-2.5 py-1 text-right">Total VETC:</td>
                <td class="border border-black px-2.5 py-1 text-right tabular-nums">
                  {{ fmtNum(bundle.vetc_transactions.reduce((s, x) => s + x.amount_ex_vat_vnd, 0)) }}
                </td>
                <td class="border border-black px-2.5 py-1 text-right tabular-nums">
                  {{ fmtNum(bundle.vetc_transactions.reduce((s, x) => s + x.vat_vnd, 0)) }}
                </td>
                <td class="border border-black px-2.5 py-1 text-right tabular-nums">
                  {{ fmtNum(bundle.vetc_transactions.reduce((s, x) => s + x.amount_inc_vat_vnd, 0)) }}
                </td>
              </tr>
            </tfoot>
          </table>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { FileSpreadsheet } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import type { BillingStatementBundleDto, DailyActivityRowDto } from '~/types/billingReports'

const props = defineProps<{
  bundle: BillingStatementBundleDto
}>()

const emit = defineEmits<{
  inspectDailySheet: [dateIso: string]
  exportMonthlyXlsx: []
}>()

const { bi } = useNori()
const calc = computed(() => props.bundle.calculation)

const buSwapDays = computed(() =>
  props.bundle.activity_days.filter(
    d => (Boolean(d.work_start_time) || d.odo_end_km > 0 || d.distance_km > 0)
      && (Boolean(d.is_substitute_vehicle) || Boolean(d.is_substitute_driver))
  )
)

function daySwapTooltip(d: DailyActivityRowDto): string {
  if (d.is_substitute_vehicle && d.is_substitute_driver) {
    return `Xe BU thay thế: ${d.plate_no || ''} · Lái thay: ${d.driver_name}`
  }
  if (d.is_substitute_vehicle) {
    return `Xe BU thay thế: ${d.plate_no || ''}`
  }
  if (d.is_substitute_driver) {
    return `Lái phụ thay ca: ${d.driver_name}`
  }
  return ''
}

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}
</script>
