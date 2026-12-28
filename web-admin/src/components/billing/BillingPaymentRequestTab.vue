<template>
  <div class="space-y-3.5" data-testid="tab_billing_payment_request">
    <!-- Clean Export Toolbar (PDF & Word .docx matching image template #1) -->
    <div class="rounded-xl border border-slate-200 bg-slate-50/90 p-3 flex flex-wrap items-center justify-between gap-3">
      <div class="text-[12px] text-slate-700">
        📄 <b>{{ bi('Mẫu số 1 — Giấy Yêu cầu Thanh toán (Request of Payment):', '様式1 — 請求書 (Request of Payment):', 'Template 1 — Request of Payment:') }}</b>
        {{ bi(
          'Bố cục khổ A4 dọc chuẩn mẫu giấy khách hàng. Xuất trực tiếp ra PDF hoặc Word (.docx).',
          'A4縦の顧客指定フォーマット。PDFまたはWord (.docx) 形式で出力できます。',
          'Authentic A4 Portrait layout matching customer paper form. Export directly as PDF or Word (.docx).'
        ) }}
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-sm !h-8.5"
          data-testid="btn_print_payment_request"
          @click="printPaymentRequestPdf"
        >
          <Printer class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất PDF (A4 Dọc)', 'PDF出力 (A4縦)', 'Export PDF (A4)') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm btn-primary !h-8.5"
          data-testid="btn_export_payment_request_docx"
          @click="exportPaymentRequestDocx"
        >
          <FileText class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất Word (.docx)', 'Word出力 (.docx)', 'Export Word (.docx)') }}</span>
        </button>
      </div>
    </div>

    <!-- Authentic 1:1 A4 Paper Layout matching `IMG_20261228_110004.jpg` -->
    <div
      ref="paperRef"
      class="bg-white border border-slate-300 rounded-xl shadow-sm p-6 md:p-9 max-w-[920px] mx-auto text-slate-950 font-serif"
      data-testid="paper_request_of_payment"
    >
      <!-- Top Header: Left = Logitem Brand + Address + 5 Bank Accounts | Right = No/CCA, Date/NT, To/Gửi -->
      <div class="grid grid-cols-1 md:grid-cols-12 gap-5 text-[12.5px] leading-[1.38]">
        <div class="md:col-span-8 space-y-1">
          <div class="flex items-start gap-2.5">
            <div class="w-9 h-9 rounded border-2 border-blue-700 bg-blue-50 text-blue-800 flex flex-col items-center justify-center shrink-0 leading-none select-none">
              <span class="font-sans font-black text-[16px]">L</span>
              <span class="font-sans font-bold text-[6.5px] tracking-tighter">LOGITEM</span>
            </div>
            <div>
              <div class="font-bold text-[13.5px] uppercase tracking-tight">
                {{ bundle.terms.vendor_company_en }}
              </div>
              <div class="font-bold text-[12.5px] uppercase">
                {{ bundle.terms.vendor_company_vi }}
              </div>
            </div>
          </div>

          <div class="text-slate-800 text-[12px]">
            {{ bundle.terms.vendor_address }}
          </div>
          <div class="text-slate-800 text-[12px]">
            {{ bundle.terms.vendor_tel_fax }}
          </div>

          <div class="pt-1 space-y-0.5 text-[11.5px]">
            <div v-for="(bk, idx) in bundle.bank_accounts" :key="`rop_bank_${idx}`">
              <div class="font-bold">{{ bk.bank_line }}</div>
              <div class="pl-1.5">{{ bk.account_line }}</div>
            </div>
          </div>
        </div>

        <div class="md:col-span-4 md:pl-3 space-y-1.5 text-[13px] pt-1">
          <div class="grid grid-cols-12 gap-1">
            <span class="col-span-5 text-slate-700">No/ Số CCA:</span>
            <b class="col-span-7">{{ bundle.terms.cca_no || bundle.terms.contract_id }}</b>
          </div>
          <div class="grid grid-cols-12 gap-1">
            <span class="col-span-5 text-slate-700">Date/NT:</span>
            <b class="col-span-7">{{ calc.billing_month_display }}</b>
          </div>
          <div class="pt-2">
            <div class="text-slate-700">To/ Gửi:</div>
            <div class="font-extrabold text-[15px] uppercase tracking-wide pl-2 mt-0.5">
              {{ bundle.terms.customer_name }}
            </div>
          </div>
        </div>
      </div>

      <!-- Centered Title Block -->
      <div class="text-center py-4">
        <div class="text-[20px] font-extrabold tracking-wide uppercase leading-tight">
          REQUEST OF PAYMENT
        </div>
        <div class="text-[16.5px] font-bold uppercase mt-0.5 leading-tight">
          GIẤY YÊU CẦU THANH TOÁN
        </div>
      </div>

      <!-- Main 3-Column Specification & Amount Table (Row-aligned, matching `IMG_20261228_110004.jpg`) -->
      <div class="overflow-x-auto">
        <table class="rop-table w-full border-collapse border-[1.5px] border-slate-900 text-[13px]">
          <thead>
            <tr class="bg-slate-100/80">
              <th class="border border-slate-900 px-2.5 py-2 w-[112px] text-center">
                <div class="font-bold">Date</div>
                <div class="font-normal text-[12px]">Ngày, tháng</div>
              </th>
              <th class="border border-slate-900 px-4 py-2 text-center">
                <div class="font-bold">Specifications</div>
                <div class="font-normal text-[12px]">Nội dung chi tiết</div>
              </th>
              <th class="border border-slate-900 px-3 py-2 w-[188px] text-center">
                <div class="font-bold">Amount</div>
                <div class="font-normal text-[12px]">Tổng cộng</div>
              </th>
            </tr>
          </thead>

          <tbody>
            <!-- Row: CAR RENTAL CHARGE -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 pt-2.5 pb-1 text-center font-semibold">
                {{ calc.billing_month_display }}
              </td>
              <td class="border-x border-slate-900 px-4 pt-2.5 pb-1 text-center font-bold underline uppercase tracking-wide">
                CAR RENTAL CHARGE
              </td>
              <td class="border-x border-slate-900 px-3 pt-2.5 pb-1" />
            </tr>

            <!-- Row: Vehicle Model + Plate -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1 text-center font-bold underline uppercase">
                {{ bundle.terms.vehicle_model }} &nbsp;{{ bundle.terms.plate_no }}
              </td>
              <td class="border-x border-slate-900 px-3 py-1" />
            </tr>

            <!-- Row: schedule -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                schedule : {{ bundle.terms.schedule_label }}
              </td>
              <td class="border-x border-slate-900 px-3 py-1" />
            </tr>

            <!-- Row: o. Payment as contract per day -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                o. Payment as contract per day
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.base_monthly_fee_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Row: o. Fuel charge -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                <div class="flex flex-wrap justify-between gap-2">
                  <span>o. Fuel charge</span>
                  <span>
                    [({{ fmtNum(calc.monthly_km_quota) }} km x {{ calc.fuel_norm_l_per_100km }}/100) x {{ fmtNum(calc.fuel_price_ex_vat_vnd) }} VND]
                  </span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.fuel_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- 4 Indented Fuel Breakdown Rows -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-0.5" />
              <td class="border-x border-slate-900 px-4 py-0.5 pl-12 text-[12.5px]">
                <div class="grid grid-cols-12 max-w-[390px]">
                  <span class="col-span-6 italic">Km contract</span>
                  <span class="col-span-3 text-right tabular-nums">{{ fmtNum(calc.monthly_km_quota) }}</span>
                  <span class="col-span-3 pl-2">km</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-0.5" />
            </tr>
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-0.5" />
              <td class="border-x border-slate-900 px-4 py-0.5 pl-12 text-[12.5px]">
                <div class="grid grid-cols-12 max-w-[390px]">
                  <span class="col-span-6 italic">Norm</span>
                  <span class="col-span-3 text-right tabular-nums">{{ calc.fuel_norm_l_per_100km }}</span>
                  <span class="col-span-3 pl-2">L/100km</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-0.5" />
            </tr>
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-0.5" />
              <td class="border-x border-slate-900 px-4 py-0.5 pl-12 text-[12.5px]">
                <div class="grid grid-cols-12 max-w-[390px]">
                  <span class="col-span-6 italic">Consumtion fuel</span>
                  <span class="col-span-3 text-right tabular-nums">{{ calc.fuel_consumption_liters }}</span>
                  <span class="col-span-3 pl-2">L/month</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-0.5" />
            </tr>
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-0.5" />
              <td class="border-x border-slate-900 px-4 py-0.5 pl-9 text-[12.5px]">
                <div class="grid grid-cols-12 max-w-[440px]">
                  <span class="col-span-6">Fuel price on {{ calc.billing_month_display }}</span>
                  <span class="col-span-2 text-right tabular-nums font-semibold">{{ fmtNum(calc.fuel_price_ex_vat_vnd) }}</span>
                  <span class="col-span-4 pl-2">VND/L ({{ fuelLabelLower }})</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-0.5" />
            </tr>

            <!-- Row: o. Over time -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                <div class="grid grid-cols-12 items-baseline max-w-[440px]">
                  <span class="col-span-4">o. Over time :</span>
                  <span class="col-span-8 tabular-nums">
                    {{ fmtNum(calc.overtime_hourly_rate_vnd) }} VND &nbsp;&nbsp;x&nbsp;&nbsp; <b>{{ calc.total_overtime_hours.toFixed(2) }}</b> &nbsp;h
                  </span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.overtime_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Conditional Row: o. Over distance -->
            <tr v-if="calc.excess_km > 0">
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                <div class="flex flex-wrap justify-between gap-2 max-w-[440px]">
                  <span>o. Over distance :</span>
                  <span class="tabular-nums">{{ fmtNum(calc.excess_km_rate_vnd) }} VND &nbsp;x&nbsp; <b>{{ fmtNum(calc.excess_km) }}</b> km</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.excess_km_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Conditional Row: o. Sunday & substitute -->
            <tr v-if="calc.total_sunday_sub_days > 0">
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                <div class="flex flex-wrap justify-between gap-2 max-w-[440px]">
                  <span>o. Sunday &amp; substitute :</span>
                  <span class="tabular-nums">{{ fmtNum(calc.sunday_sub_day_rate_vnd) }} VND &nbsp;x&nbsp; <b>{{ calc.total_sunday_sub_days.toFixed(1) }}</b> day</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.sunday_sub_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Conditional Row: o. National days -->
            <tr v-if="calc.total_national_holiday_days > 0">
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                <div class="flex flex-wrap justify-between gap-2 max-w-[440px]">
                  <span>o. National days :</span>
                  <span class="tabular-nums">{{ fmtNum(calc.national_holiday_rate_vnd) }} VND &nbsp;x&nbsp; <b>{{ calc.total_national_holiday_days.toFixed(1) }}</b> day</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.national_holiday_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Conditional Row: o. Over night -->
            <tr v-if="calc.total_overnight_nights > 0">
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                <div class="flex flex-wrap justify-between gap-2 max-w-[440px]">
                  <span>o. Over night :</span>
                  <span class="tabular-nums">{{ fmtNum(calc.overnight_rate_vnd) }} VND &nbsp;x&nbsp; <b>{{ calc.total_overnight_nights }}</b> night</span>
                </div>
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.overnight_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Row: o. VETC ticket -->
            <tr>
              <td class="border-x border-slate-900 px-2.5 pt-1 pb-3" />
              <td class="border-x border-slate-900 px-4 pt-1 pb-3">
                o. VETC ticket
              </td>
              <td class="border-x border-slate-900 px-3 pt-1 pb-3 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.total_vetc_ex_vat_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Totals Block matching `IMG_20261228_110004.jpg` -->
            <tr class="rop-top-line border-t border-slate-400">
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1 font-bold underline">
                o. Subtotal A:
              </td>
              <td class="border-x border-slate-900 px-3 py-1 font-bold tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_subtotal_a">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.subtotal_a_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr>
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1">
                o. VAT ( {{ calc.vat_percent }}% )
              </td>
              <td class="border-x border-slate-900 px-3 py-1 tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_vat">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.vat_amount_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr>
              <td class="border-x border-slate-900 px-2.5 py-1" />
              <td class="border-x border-slate-900 px-4 py-1 font-bold underline">
                o. Subtotal B:
              </td>
              <td class="border-x border-slate-900 px-3 py-1 font-bold tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_subtotal_b">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.subtotal_b_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr>
              <td class="border-x border-slate-900 px-2.5 pt-1 pb-2" />
              <td class="border-x border-slate-900 px-4 pt-1 pb-2">
                o. Bridge toll and car parking fee :
              </td>
              <td class="border-x border-slate-900 px-3 pt-1 pb-2 tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_bridge_acv">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.bridge_parking_acv_reimburse_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr class="rop-grand-total border-t-[1.5px] border-b-[1.5px] border-slate-950 bg-blue-50/45">
              <td class="border-x border-slate-900 px-2.5 py-2" />
              <td class="border-x border-slate-900 px-4 py-2 text-right font-extrabold text-[14px] underline">
                TOTAL:
              </td>
              <td class="border-x border-slate-900 px-3 py-2 font-extrabold text-[14px] tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_grand_total">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.grand_total_vnd) }}</span>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <!-- 4 Signature Columns matching `IMG_20261228_110004.jpg` -->
      <div class="sig-grid-4 grid grid-cols-2 sm:grid-cols-4 gap-4 pt-6 pb-3 text-center text-[12.5px]">
        <div>
          <div class="font-bold">Customer's Signature</div>
          <div class="text-slate-700">Chữ ký của khách hàng</div>
          <div class="h-16" />
        </div>
        <div>
          <div class="font-bold">Manager</div>
          <div class="text-slate-700">Giám đốc</div>
          <div class="h-16" />
        </div>
        <div>
          <div class="font-bold">Chief Accountant</div>
          <div class="text-slate-700">Kế toán trưởng</div>
          <div class="h-14" />
          <div class="font-bold">{{ bundle.terms.chief_accountant_name }}</div>
        </div>
        <div>
          <div class="font-bold">Author</div>
          <div class="text-slate-700">Người lập</div>
          <div class="h-14" />
          <div class="font-bold">{{ bundle.terms.author_name }}</div>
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
  buildPaymentRequestDocxBytes,
  triggerDocxDownload
} from '~/lib/docxDocumentBuilder'
import type { BillingStatementBundleDto } from '~/types/billingReports'

const props = defineProps<{
  bundle: BillingStatementBundleDto
}>()

const { bi } = useNori()
const paperRef = ref<HTMLElement | null>(null)
const calc = computed(() => props.bundle.calculation)
const fuelLabelLower = computed(() =>
  calc.value.fuel_type?.toUpperCase() === 'DIESEL' ? 'diesel' : 'gasoline'
)

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}

function printPaymentRequestPdf(): void {
  if (!paperRef.value) return
  openPrintWindowA4(
    `Request_of_Payment_${props.bundle.terms.cca_no || props.bundle.terms.contract_id}_${calc.value.billing_month_display}`,
    paperRef.value.innerHTML,
    false
  )
}

function exportPaymentRequestDocx(): void {
  const bytes = buildPaymentRequestDocxBytes(props.bundle)
  const safeCca = (props.bundle.terms.cca_no || props.bundle.terms.contract_id).replace(/[^a-zA-Z0-9_-]+/g, '_')
  const safePlate = props.bundle.terms.plate_no.replace(/[^a-zA-Z0-9._-]+/g, '_')
  triggerDocxDownload(
    bytes,
    `Request_of_Payment_${safeCca}_${safePlate}_${calc.value.billing_month_display}.docx`
  )
}
</script>
