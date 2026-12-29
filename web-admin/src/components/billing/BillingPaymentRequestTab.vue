<template>
  <div class="space-y-3" data-testid="tab_billing_payment_request">
    <!-- Minimalist Export Bar (PDF & Word .docx) -->
    <div class="flex flex-wrap items-center justify-between gap-2 pb-2 border-b border-slate-200">
      <div class="text-[12px] text-slate-600">
        <div>
          {{ bi('Mẫu Giấy Yêu cầu Thanh toán theo Hợp đồng (Khổ A4 dọc — Chế độ xem bản in)', '契約別請求書フォーマット（A4縦・閲覧専用）', 'Contract Request of Payment (A4 Portrait — Read-only print view)') }}
        </div>
        <div
          v-if="bundle.selected_sub_account_name"
          class="text-[11.5px] text-slate-800 font-semibold mt-0.5"
          data-testid="lbl_rop_contract_scope_notice"
        >
          {{ bi(
            `Giấy Yêu cầu Thanh toán luôn tính cố định theo toàn bộ Hợp đồng [${ropTerms.cca_no || ropTerms.contract_id}]. Bộ lọc Tài khoản con (${bundle.selected_sub_account_name}) chỉ áp dụng đối chiếu chuyến đi tại Mẫu 2 & Mẫu 3.`,
            `請求書は契約単位 [${ropTerms.cca_no || ropTerms.contract_id}] で算出されます。サブアカウント絞り込み (${bundle.selected_sub_account_name}) は帳票2・3の運行照合に適用されます。`,
            `Request of Payment is always computed per Contract [${ropTerms.cca_no || ropTerms.contract_id}]. Sub-account filter (${bundle.selected_sub_account_name}) applies to trip drill-down on Templates 2 & 3.`
          ) }}
        </div>
      </div>

      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn btn-sm !h-8"
          data-testid="btn_print_payment_request"
          @click="printPaymentRequestPdf"
        >
          <Printer class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất PDF', 'PDF出力', 'Export PDF') }}</span>
        </button>
        <button
          type="button"
          class="btn btn-sm !h-8 !bg-slate-900 !text-white !border-slate-900 hover:!bg-slate-800"
          data-testid="btn_export_payment_request_docx"
          @click="exportPaymentRequestDocx"
        >
          <FileText class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Xuất Word (.docx)', 'Word出力 (.docx)', 'Export Word (.docx)') }}</span>
        </button>
      </div>
    </div>

    <!-- 1:1 Monochrome Printed Paper Sheet matching `IMG_20261228_110004.jpg` -->
    <div
      ref="paperRef"
      class="bg-white border border-slate-300 px-7 py-8 md:px-11 md:py-9 max-w-[880px] mx-auto text-black"
      style="font-family: Arial, 'Helvetica Neue', Helvetica, sans-serif;"
      data-testid="paper_request_of_payment"
    >
      <!-- Top Header: Left = Monochrome Geometric Logitem Mark + Company + 5 Bank Accounts | Right = No/CCA, Date/NT, To/Gửi -->
      <div class="rop-header-grid grid grid-cols-1 md:grid-cols-12 gap-4 text-[11.5px] leading-[1.36]">
        <div class="md:col-span-8 space-y-0.5">
          <div class="rop-brand-row flex items-center gap-2.5 pb-0.5">
            <!-- Monochrome Geometric Diamond-L Emblem matching printed photo (explicit width/height prevents print SVG blowout) -->
            <svg
              viewBox="0 0 48 36"
              width="44"
              height="32"
              class="report-company-logo w-11 h-8 shrink-0 text-black block"
              aria-hidden="true"
            >
              <polygon points="18,2 34,10 18,26 4,18" fill="currentColor" />
              <polygon points="18,16 32,23 44,17 44,27 26,35 10,27" fill="currentColor" />
              <circle cx="23" cy="14" r="4.2" fill="#ffffff" />
            </svg>
            <div class="rop-brand-titles min-w-0">
              <div class="font-bold text-[12.5px] uppercase tracking-tight">
                {{ ropTerms.vendor_company_en }}
              </div>
              <div class="text-[11.5px] uppercase">
                {{ ropTerms.vendor_company_vi }}
              </div>
            </div>
          </div>

          <div>{{ displayVendorAddress }}</div>
          <div>{{ displayVendorTelFax }}</div>

          <div class="pt-1 space-y-0.5 text-[11px]">
            <div v-for="(bk, idx) in bundle.bank_accounts" :key="`rop_bank_${idx}`">
              <div class="font-bold">{{ bk.bank_line }}</div>
              <div>{{ bk.account_line }}</div>
            </div>
          </div>
        </div>

        <div class="md:col-span-4 md:pl-4 space-y-1 text-[12px] pt-0.5">
          <div>
            <span>No/ Số CCA: </span>
            <span>{{ ropTerms.cca_no || ropTerms.contract_id }}</span>
          </div>
          <div>
            <span>Date/NT: </span>
            <span>{{ calc.billing_month_display }}</span>
          </div>
          <div class="pt-0.5">
            <div>To/ Gửi:</div>
            <div class="font-bold text-[13.5px] uppercase tracking-wide mt-0.5">
              {{ ropTerms.customer_name }}
            </div>
          </div>
        </div>
      </div>

      <!-- Centered Title Block -->
      <div class="rop-title-block text-center pt-5 pb-3">
        <div class="text-[19px] font-bold tracking-wide uppercase leading-tight">
          REQUEST OF PAYMENT
        </div>
        <div class="text-[16px] uppercase mt-0.5 leading-tight">
          GIẤY YÊU CẦU THANH TOÁN
        </div>
      </div>

      <!-- Main 3-Column Black-Bordered Table matching `IMG_20261228_110004.jpg` -->
      <div class="rop-table-wrap overflow-x-auto">
        <table class="rop-table w-full table-fixed border-collapse border border-black text-[12.5px]">
          <colgroup>
            <col style="width: 13%;" />
            <col style="width: 64%;" />
            <col style="width: 23%;" />
          </colgroup>
          <thead>
            <tr class="bg-white">
              <th class="border border-black px-2 py-1.5 text-center font-normal">
                <div>Date</div>
                <div>Ngày, tháng</div>
              </th>
              <th class="border border-black px-4 py-1.5 text-center font-normal">
                <div>Specifications</div>
                <div>Nội dung chi tiết</div>
              </th>
              <th class="border border-black px-3 py-1.5 text-center font-normal">
                <div>Amount</div>
                <div>Tổng cộng</div>
              </th>
            </tr>
          </thead>

          <tbody>
            <!-- Row: CAR RENTAL CHARGE -->
            <tr>
              <td class="border-x border-black px-2.5 pt-2 pb-3" />
              <td class="border-x border-black px-4 pt-2 pb-3 text-center font-bold underline uppercase">
                CAR RENTAL CHARGE
              </td>
              <td class="border-x border-black px-3 pt-2 pb-3" />
            </tr>

            <!-- Row: Vehicle Model + Plate -->
            <tr>
              <td class="border-x border-black px-2.5 pt-2 pb-0.5" />
              <td class="border-x border-black px-4 pt-2 pb-0.5 text-center font-bold underline uppercase">
                {{ ropTerms.vehicle_model }} &nbsp;{{ ropTerms.plate_no }}
              </td>
              <td class="border-x border-black px-3 pt-2 pb-0.5" />
            </tr>

            <!-- Row: Date + schedule -->
            <tr>
              <td class="border-x border-black px-2.5 py-0.5 text-center">
                {{ calc.billing_month_display }}
              </td>
              <td class="border-x border-black px-3 py-0.5">
                schedule : {{ ropTerms.schedule_label }}
              </td>
              <td class="border-x border-black px-3 py-0.5" />
            </tr>

            <!-- Row: o. Payment as contract per day -->
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                o. Payment as contract per day
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.base_monthly_fee_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Row: o. Fuel charge -->
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-fuel-line flex flex-wrap justify-between gap-2">
                  <span>o. Fuel charge</span>
                  <span>
                    [({{ fmtNum(fuelBasisKm) }} km x {{ calc.fuel_norm_l_per_100km }}/100) x &nbsp; {{ fmtNum(calc.fuel_price_ex_vat_vnd) }} &nbsp;<span class="italic">VND</span>]
                  </span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.fuel_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- 4 Indented Fuel Breakdown Rows -->
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-fuel-subgrid grid items-baseline max-w-[430px]" style="grid-template-columns: 195px 85px 1fr;">
                  <span class="pl-6 italic">{{ calc.monthly_km_quota > 0 ? 'Km contract' : 'Km actual trips' }}</span>
                  <span class="text-right tabular-nums">{{ fmtNum(fuelBasisKm) }}</span>
                  <span class="pl-2.5">km</span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5" />
            </tr>
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-fuel-subgrid grid items-baseline max-w-[430px]" style="grid-template-columns: 195px 85px 1fr;">
                  <span class="pl-6 italic">Norm</span>
                  <span class="text-right tabular-nums">{{ calc.fuel_norm_l_per_100km }}</span>
                  <span class="pl-2.5">L/100km</span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5" />
            </tr>
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-fuel-subgrid grid items-baseline max-w-[430px]" style="grid-template-columns: 195px 85px 1fr;">
                  <span class="pl-6 italic">Consumtion fuel</span>
                  <span class="text-right tabular-nums">{{ calc.fuel_consumption_liters }}</span>
                  <span class="pl-2.5">L/month</span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5" />
            </tr>
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-fuel-price-grid grid items-baseline max-w-[430px]" style="grid-template-columns: 195px 85px 1fr;">
                  <span>Fuel price on {{ calc.billing_month_display.replace('-', '.') }}</span>
                  <span class="text-right tabular-nums">{{ fmtNum(calc.fuel_price_ex_vat_vnd) }}</span>
                  <span class="pl-2.5">VND/L ({{ fuelLabelLower }})</span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5" />
            </tr>

            <!-- Row: o. Over time -->
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-rate-grid grid items-baseline max-w-[445px]" style="grid-template-columns: 195px 1fr;">
                  <span>o. Over time :</span>
                  <span class="rop-rate-rhs flex justify-between tabular-nums">
                    <span>{{ fmtNum(calc.overtime_hourly_rate_vnd) }} VND</span>
                    <span>x</span>
                    <span>{{ calc.total_overtime_hours.toFixed(2) }}</span>
                    <span>h</span>
                  </span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.overtime_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Conditional Rows for Excess Km / Sunday / Holiday / Overnight -->
            <tr v-if="calc.excess_km > 0">
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-rate-grid grid items-baseline max-w-[445px]" style="grid-template-columns: 195px 1fr;">
                  <span>o. Over distance :</span>
                  <span class="rop-rate-rhs flex justify-between tabular-nums">
                    <span>{{ fmtNum(calc.excess_km_rate_vnd) }} VND</span>
                    <span>x</span>
                    <span>{{ fmtNum(calc.excess_km) }}</span>
                    <span>km</span>
                  </span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.excess_km_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr v-if="calc.total_sunday_sub_days > 0">
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-rate-grid grid items-baseline max-w-[445px]" style="grid-template-columns: 195px 1fr;">
                  <span>o. Sunday &amp; substitute :</span>
                  <span class="rop-rate-rhs flex justify-between tabular-nums">
                    <span>{{ fmtNum(calc.sunday_sub_day_rate_vnd) }} VND</span>
                    <span>x</span>
                    <span>{{ calc.total_sunday_sub_days.toFixed(1) }}</span>
                    <span>day</span>
                  </span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.sunday_sub_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr v-if="calc.total_national_holiday_days > 0">
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-rate-grid grid items-baseline max-w-[445px]" style="grid-template-columns: 195px 1fr;">
                  <span>o. National days :</span>
                  <span class="rop-rate-rhs flex justify-between tabular-nums">
                    <span>{{ fmtNum(calc.national_holiday_rate_vnd) }} VND</span>
                    <span>x</span>
                    <span>{{ calc.total_national_holiday_days.toFixed(1) }}</span>
                    <span>day</span>
                  </span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.national_holiday_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr v-if="calc.total_overnight_nights > 0">
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                <div class="rop-rate-grid grid items-baseline max-w-[445px]" style="grid-template-columns: 195px 1fr;">
                  <span>o. Over night :</span>
                  <span class="rop-rate-rhs flex justify-between tabular-nums">
                    <span>{{ fmtNum(calc.overnight_rate_vnd) }} VND</span>
                    <span>x</span>
                    <span>{{ calc.total_overnight_nights }}</span>
                    <span>night</span>
                  </span>
                </div>
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.overnight_charge_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Row: o. VETC ticket -->
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                o. VETC ticket
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.total_vetc_ex_vat_vnd) }}</span>
                </div>
              </td>
            </tr>

            <!-- Authentic Open White Space before Subtotal A matching `IMG_20261228_110004.jpg` (no divider line!) -->
            <tr>
              <td class="rop-spacer-cell border-x border-black h-[108px]" />
              <td class="rop-spacer-cell border-x border-black h-[108px]" />
              <td class="rop-spacer-cell border-x border-black h-[108px]" />
            </tr>

            <!-- Totals Block (Pure black ink on white paper, no background shading) -->
            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5 font-bold underline">
                o. Subtotal A:
              </td>
              <td class="border-x border-black px-3 py-0.5 font-bold tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_subtotal_a">
                  <span class="font-normal">VND</span>
                  <span>{{ fmtNum(calc.subtotal_a_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5">
                o. VAT ( {{ calc.vat_percent }}% )
              </td>
              <td class="border-x border-black px-3 py-0.5 tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_vat">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.vat_amount_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr>
              <td class="border-x border-black px-2.5 py-0.5" />
              <td class="border-x border-black px-3 py-0.5 font-bold underline">
                o. Subtotal B:
              </td>
              <td class="border-x border-black px-3 py-0.5 font-bold tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_subtotal_b">
                  <span class="font-normal">VND</span>
                  <span>{{ fmtNum(calc.subtotal_b_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr>
              <td class="border-x border-black px-2.5 pt-1 pb-2" />
              <td class="border-x border-black px-3 pt-1 pb-2">
                o. Bridge toll and car parking fee &nbsp;:
              </td>
              <td class="border-x border-black px-3 pt-1 pb-2 tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_bridge_acv">
                  <span>VND</span>
                  <span>{{ fmtNum(calc.bridge_parking_acv_reimburse_vnd) }}</span>
                </div>
              </td>
            </tr>

            <tr class="rop-total-row border-b border-black">
              <td class="border-x border-black px-2.5 pt-1 pb-1.5" />
              <td class="border-x border-black px-3 pt-1 pb-1.5 text-right font-bold text-[13.5px] underline">
                TOTAL:
              </td>
              <td class="border-x border-black px-3 pt-1 pb-1.5 font-bold text-[13.5px] tabular-nums">
                <div class="flex-between flex justify-between" data-testid="val_rop_grand_total">
                  <span class="font-normal">VND</span>
                  <span>{{ fmtNum(calc.grand_total_vnd) }}</span>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <!-- 4 Signature Columns matching `IMG_20261228_110004.jpg` -->
      <div class="sig-grid-4 grid grid-cols-2 sm:grid-cols-4 gap-4 pt-6 pb-2 text-center text-[12.5px]">
        <div>
          <div>Customer's Signature</div>
          <div>Chữ ký của khách hàng</div>
          <div class="rop-sig-space h-16" />
        </div>
        <div>
          <div>Manager</div>
          <div>Giám đốc</div>
          <div class="rop-sig-space h-16" />
        </div>
        <div>
          <div>Chief Accountant</div>
          <div>Kế toán trưởng</div>
          <div class="rop-sig-space h-16" />
          <div>{{ ropTerms.chief_accountant_name }}</div>
        </div>
        <div>
          <div>Author</div>
          <div>Người lập</div>
          <div class="rop-sig-space h-16" />
          <div>{{ ropTerms.author_name }}</div>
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
const ropTerms = computed(() => props.bundle.contract_rop_terms || props.bundle.terms)
const calc = computed(() => props.bundle.contract_rop_calculation || props.bundle.calculation)
const fuelBasisKm = computed(() =>
  calc.value.monthly_km_quota > 0 ? calc.value.monthly_km_quota : calc.value.total_actual_km
)
const fuelLabelLower = computed(() =>
  calc.value.fuel_type?.toUpperCase() === 'DIESEL' ? 'diesel' : 'gasoline'
)

const displayVendorAddress = computed(() =>
  ropTerms.value.vendor_address?.trim()
  || 'Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam'
)

const displayVendorTelFax = computed(() =>
  ropTerms.value.vendor_tel_fax?.trim()
  || 'Tel: 024. 3558 2131/ 024. 3558 2132        Fax: 024. 3558 2133'
)

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}

function printPaymentRequestPdf(): void {
  if (!paperRef.value) return
  openPrintWindowA4(
    `Request_of_Payment_${ropTerms.value.cca_no || ropTerms.value.contract_id}_${calc.value.billing_month_display}`,
    paperRef.value.innerHTML,
    false
  )
}

function exportPaymentRequestDocx(): void {
  const bytes = buildPaymentRequestDocxBytes(props.bundle)
  const safeCca = (ropTerms.value.cca_no || ropTerms.value.contract_id).replace(/[^a-zA-Z0-9_-]+/g, '_')
  const safePlate = ropTerms.value.plate_no.replace(/[^a-zA-Z0-9._-]+/g, '_')
  triggerDocxDownload(
    bytes,
    `Request_of_Payment_${safeCca}_${safePlate}_${calc.value.billing_month_display}.docx`
  )
}
</script>
