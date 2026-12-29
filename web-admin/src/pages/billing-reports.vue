<template>
  <main class="nr-page" data-testid="page_billing_reports">
    <!-- Minimalist Monochrome Header -->
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_billing_page_title" class="!text-slate-900">
          {{ bi('Báo cáo Hoạt động Xe & Giấy Yêu cầu Thanh toán', '車両稼働報告・請求精算書', 'Vehicle Activity Reports & Payment Requests') }}
        </h1>
        <p class="text-[12.5px] text-slate-600 mt-0.5">
          {{ bi(
            'Chế độ xem bản in chuẩn mẫu khách hàng (Chỉ xem, không chỉnh sửa trực tiếp). Dữ liệu tự động tổng hợp từ Hợp đồng, Master Xe và Báo cáo Lái xe.',
            '顧客指定帳票プレビュー（閲覧専用・編集不可）。契約マスタ・車両マスタ・運転日報データから自動集計されます。',
            'Read-only print-accurate report viewer. Automatically aggregated from Contract Master, Vehicle Master, and Driver Daily Reports.'
          ) }}
        </p>
      </div>
      <div class="spacer" />
      <div class="flex flex-wrap items-center gap-2">
        <NuxtLink
          v-if="statement"
          :to="`/contracts/form?id=${encodeURIComponent(statement.terms.contract_id)}`"
          class="btn"
          data-testid="lnk_edit_master_contract"
        >
          <FileText class="w-4 h-4 shrink-0" />
          <span>{{ bi('Master Hợp đồng', '契約マスタ', 'Contract Master') }}</span>
        </NuxtLink>
        <NuxtLink
          to="/vehicles"
          class="btn"
          data-testid="lnk_edit_master_vehicle"
        >
          <Car class="w-4 h-4 shrink-0" />
          <span>{{ bi('Master Xe', '車両マスタ', 'Vehicle Master') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn"
          :disabled="!statement"
          data-testid="btn_export_master_xlsx"
          @click="exportFullWorkbookXlsx"
        >
          <FileSpreadsheet class="w-4 h-4 shrink-0" />
          <span>{{ bi('Xuất Excel (.xlsx)', 'Excel出力 (.xlsx)', 'Export Excel (.xlsx)') }}</span>
        </button>
      </div>
    </div>

    <!-- Clean Neutral Filter & Master Parameter Bar -->
    <div class="bg-white border border-slate-300 rounded-lg p-3.5 mb-3.5">
      <div class="flex flex-wrap items-end gap-3">
        <div class="field !mb-0 flex-1 min-w-[280px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Hợp đồng / Khách hàng / Phương tiện', '対象契約・顧客・車両', 'Contract / Customer / Vehicle') }}
          </label>
          <select
            v-model="selectedContractId"
            class="input font-semibold"
            data-testid="sel_billing_contract"
            @change="loadStatement"
          >
            <option
              v-for="c in contracts"
              :key="c.contract_id"
              :value="c.contract_id"
            >
              [{{ c.cca_no || c.contract_id }}] {{ c.customer_name }} — {{ c.vehicle_model }} {{ c.plate_no }}
            </option>
          </select>
        </div>

        <div class="field !mb-0 w-[180px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Kỳ báo cáo (Tháng)', '対象月', 'Billing Month') }}
          </label>
          <NoriMonthPicker
            v-model="billingMonth"
            test-id="inp_billing_month"
            @update:model-value="loadStatement"
          />
        </div>

        <button
          type="button"
          class="btn !h-[38px]"
          :disabled="loading"
          data-testid="btn_reload_billing_statement"
          @click="loadStatementAndRecent"
        >
          <RefreshCw class="w-4 h-4 shrink-0" :class="{ 'animate-spin': loading }" />
          <span>{{ bi('Làm mới', '再読込', 'Refresh') }}</span>
        </button>
      </div>

      <!-- Subtle Monochrome Parameter Reference Line -->
      <div
        v-if="statement"
        class="mt-2.5 pt-2 border-t border-slate-200 flex flex-wrap items-center justify-between gap-2 text-[12px] text-slate-700"
        data-testid="strip_master_linked_rules"
      >
        <div>
          <span class="font-semibold text-slate-900">{{ bi('Tham số Hợp đồng:', '契約条件:', 'Contract Rules:') }}</span>
          {{ statement.terms.weekday_start_time }}–{{ statement.terms.weekday_end_time }}
          (CN/Lễ {{ statement.terms.weekend_start_time }}–{{ statement.terms.weekend_end_time }})
          · OT {{ fmtNum(statement.terms.overtime_hourly_rate_vnd) }} VND/h
          · Định mức {{ fmtNum(statement.terms.daily_km_limit || 100) }} km/ngày ({{ fmtNum(statement.terms.monthly_km_quota) }} km/tháng)
          · Vượt Km {{ fmtNum(statement.terms.excess_km_rate_vnd) }} VND/km
          <span class="mx-2 text-slate-300">|</span>
          <span class="font-semibold text-slate-900">{{ bi('Master Xe:', '車両基準:', 'Vehicle Rules:') }}</span>
          {{ statement.terms.plate_no }}
          · {{ statement.terms.fuel_type === 'DIESEL' ? 'Dầu DO' : 'Xăng' }}
          · Norm {{ statement.terms.fuel_norm_l_per_100km }} L/100km
          · {{ fmtNum(statement.terms.fuel_price_ex_vat_vnd) }} VND/L
        </div>
        <div class="font-semibold text-slate-900" data-testid="kpi_billing_grand_total">
          TOTAL ({{ statement.calculation.billing_month_display }}): {{ fmtNum(statement.calculation.grand_total_vnd) }} VND
        </div>
      </div>

      <!-- Neutral Recent Daily Reports Quick-Jump Strip -->
      <div
        v-if="recentReports.length"
        class="mt-2.5 pt-2 border-t border-slate-200 flex flex-wrap items-center gap-1.5 text-[11.5px]"
        data-testid="strip_recent_driver_reports"
      >
        <span class="font-semibold text-slate-700 mr-1">
          {{ bi('Phiếu ngày gần đây:', '最新の日報:', 'Recent Daily Sheets:') }}
        </span>
        <button
          v-for="rep in recentReports.slice(0, 6)"
          :key="rep.report_id"
          type="button"
          class="px-2 py-1 rounded border text-left transition cursor-pointer"
          :class="selectedContractId === rep.contract_id && selectedDailyDateIso === rep.report_date && activeTab === 'daily_working'
            ? 'bg-slate-900 border-slate-900 text-white font-semibold'
            : 'bg-white border-slate-300 hover:bg-slate-50 text-slate-800'"
          :data-testid="`pill_recent_dwr_${rep.report_date}_${rep.plate_no}`"
          @click="jumpToRecentDriverReport(rep)"
        >
          {{ rep.report_date }} · {{ rep.plate_no }} ({{ rep.leg_count }} {{ bi('chặng', '区間', 'legs') }} · {{ rep.distance_km }} km)
        </button>
      </div>
    </div>

    <!-- 3 Document Viewer Tabs (Clean Neutral Tabs, Read-Only) -->
    <div v-if="statement" class="bg-white border border-slate-300 rounded-lg p-4">
      <div class="flex flex-wrap items-center justify-between gap-2 pb-3 mb-4 border-b border-slate-300">
        <div class="flex flex-wrap items-center gap-1.5">
          <button
            type="button"
            class="px-3.5 py-1.5 rounded border text-[12.5px] font-semibold transition cursor-pointer"
            :class="activeTab === 'payment_request'
              ? 'bg-slate-900 border-slate-900 text-white'
              : 'bg-white border-slate-300 text-slate-800 hover:bg-slate-50'"
            data-testid="tab_btn_payment_request"
            @click="activeTab = 'payment_request'"
          >
            1. {{ bi('Giấy Yêu cầu Thanh toán (Request of Payment)', '1. 請求書 (Request of Payment)', '1. Request of Payment') }}
          </button>

          <button
            type="button"
            class="px-3.5 py-1.5 rounded border text-[12.5px] font-semibold transition cursor-pointer"
            :class="activeTab === 'car_activity'
              ? 'bg-slate-900 border-slate-900 text-white'
              : 'bg-white border-slate-300 text-slate-800 hover:bg-slate-50'"
            data-testid="tab_btn_car_activity"
            @click="activeTab = 'car_activity'"
          >
            2. {{ bi(`Báo cáo Hoạt động của Xe (Details ${statement.terms.cutoff_start_day}-${statement.terms.cutoff_end_day})`, `2. 車両稼働明細表 (${statement.terms.cutoff_start_day}-${statement.terms.cutoff_end_day})`, `2. Details of Car Activity (${statement.terms.cutoff_start_day}-${statement.terms.cutoff_end_day})`) }}
          </button>

          <button
            type="button"
            class="px-3.5 py-1.5 rounded border text-[12.5px] font-semibold transition cursor-pointer"
            :class="activeTab === 'daily_working'
              ? 'bg-slate-900 border-slate-900 text-white'
              : 'bg-white border-slate-300 text-slate-800 hover:bg-slate-50'"
            data-testid="tab_btn_daily_working"
            @click="activeTab = 'daily_working'"
          >
            3. {{ bi('Báo cáo Công việc Hàng ngày (Daily Working Report)', '3. 運転日報 (Daily Working Report)', '3. Daily Working Report') }}
          </button>
        </div>

        <span class="text-[11.5px] text-slate-500 italic" data-testid="lbl_readonly_mode">
          {{ bi('Chế độ chỉ xem (Read-only)', '閲覧専用モード', 'Read-only mode') }}
        </span>
      </div>

      <BillingPaymentRequestTab
        v-if="activeTab === 'payment_request'"
        :bundle="statement"
      />

      <BillingCarActivityTab
        v-else-if="activeTab === 'car_activity'"
        :bundle="statement"
        @inspect-daily-sheet="openDailyWorkingForDate"
        @export-monthly-xlsx="exportFullWorkbookXlsx"
      />

      <BillingDailyWorkingReportTab
        v-else
        v-model:selected-date-iso="selectedDailyDateIso"
        :bundle="statement"
      />
    </div>
  </main>
</template>

<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { Car, FileSpreadsheet, FileText, RefreshCw } from 'lucide-vue-next'
import BillingCarActivityTab from '~/components/billing/BillingCarActivityTab.vue'
import BillingDailyWorkingReportTab from '~/components/billing/BillingDailyWorkingReportTab.vue'
import BillingPaymentRequestTab from '~/components/billing/BillingPaymentRequestTab.vue'
import NoriMonthPicker from '~/components/nori/NoriMonthPicker.vue'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { buildMonthlyBillingXlsxBytes } from '~/lib/billingReportExporter'
import { apiRequest } from '~/lib/noriApi'
import { triggerXlsxDownload } from '~/lib/xlsxWorkbookBuilder'
import type {
  BillingStatementBundleDto,
  ContractBillingTermsDto,
  RecentDriverReportSummaryDto
} from '~/types/billingReports'

const { bi } = useNori()

const contracts = ref<ContractBillingTermsDto[]>([])
const recentReports = ref<RecentDriverReportSummaryDto[]>([])
const selectedContractId = ref('')
const billingMonth = ref('2026-12')
const statement = ref<BillingStatementBundleDto | null>(null)
const activeTab = ref<'payment_request' | 'car_activity' | 'daily_working'>('payment_request')
const selectedDailyDateIso = ref('2026-11-25')
const loading = ref(false)

async function loadRecentDriverReports(): Promise<void> {
  const { status, envelope } = await apiRequest<RecentDriverReportSummaryDto[]>('/billing-reports/recent-submissions')
  if (status === 200 && envelope.ok && Array.isArray(envelope.data)) {
    recentReports.value = envelope.data
  }
}

async function loadStatementAndRecent(): Promise<void> {
  await Promise.all([loadStatement(), loadRecentDriverReports()])
}

async function jumpToRecentDriverReport(rep: RecentDriverReportSummaryDto): Promise<void> {
  if (rep.contract_id && contracts.value.some(c => c.contract_id === rep.contract_id)) {
    selectedContractId.value = rep.contract_id
  }
  if (rep.billing_month) {
    billingMonth.value = rep.billing_month
  }
  selectedDailyDateIso.value = rep.report_date
  activeTab.value = 'daily_working'
  await loadStatement()
  selectedDailyDateIso.value = rep.report_date
}

async function loadContractsAndInitialStatement(): Promise<void> {
  loading.value = true
  try {
    const [{ status, envelope }] = await Promise.all([
      apiRequest<ContractBillingTermsDto[]>('/billing-reports/contracts'),
      loadRecentDriverReports()
    ])
    if (status === 200 && envelope.ok && Array.isArray(envelope.data) && envelope.data.length) {
      contracts.value = envelope.data
      if (!selectedContractId.value || !contracts.value.some(c => c.contract_id === selectedContractId.value)) {
        selectedContractId.value = contracts.value[0]!.contract_id
      }
      await loadStatement()
    }
  } finally {
    loading.value = false
  }
}

async function loadStatement(): Promise<void> {
  if (!selectedContractId.value) return
  loading.value = true
  try {
    const qs = `?contract_id=${encodeURIComponent(selectedContractId.value)}&billing_month=${encodeURIComponent(billingMonth.value)}`
    const { status, envelope } = await apiRequest<BillingStatementBundleDto>(`/billing-reports/statement${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      statement.value = envelope.data
      const days = envelope.data.activity_days
      if (!days.some(d => d.date_iso === selectedDailyDateIso.value)) {
        const preferred = days.find(d => d.legs.length > 0) || days.find(d => d.distance_km > 0) || days[0]
        if (preferred) selectedDailyDateIso.value = preferred.date_iso
      }
    }
  } finally {
    loading.value = false
  }
}

function openDailyWorkingForDate(dateIso: string): void {
  selectedDailyDateIso.value = dateIso
  activeTab.value = 'daily_working'
}

function exportFullWorkbookXlsx(): void {
  if (!statement.value) return
  const bytes = buildMonthlyBillingXlsxBytes(statement.value)
  const safeCustomer = statement.value.terms.customer_name.replace(/[^a-zA-Z0-9_-]+/g, '_').slice(0, 28)
  const safePlate = statement.value.terms.plate_no.replace(/[^a-zA-Z0-9._-]+/g, '_')
  triggerXlsxDownload(
    bytes,
    `${safeCustomer}_${safePlate}_${statement.value.calculation.billing_month_display}.xlsx`
  )
}

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}

onNoriRealtime(['billingReports', 'vehicles', 'customers'], () => {
  void loadContractsAndInitialStatement()
})

onMounted(() => {
  void loadContractsAndInitialStatement()
})
</script>
