<template>
  <main class="nr-page" data-testid="page_billing_reports">
    <!-- Page Header -->
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_billing_page_title">
          🧾 {{ bi('Báo cáo Hoạt động Xe & Giấy Yêu cầu Thanh toán', '車両稼働報告・請求精算センター', 'Vehicle Activity Reports & Payment Requests') }}
        </h1>
        <p class="text-[12.5px] text-slate-600 mt-0.5">
          {{ bi(
            'Tự động tính Overtime, Định mức Km & Vượt Km từ Master Hợp đồng; lấy Norm nhiên liệu & Đơn giá xăng/dầu từ Master Xe; xuất PDF / Word (.docx) / Excel (.xlsx) chuẩn mẫu.',
            '契約マスタから残業時間・距離上限・超過単価、車両マスタから燃費基準(Norm)・燃料単価を自動参照し、PDF / Word(.docx) / Excel(.xlsx)を出力します。',
            'Auto-computes Overtime, Km Quota & Excess Km from Contract Master and Fuel Norm & Price from Vehicle Master; exports authentic PDF, Word (.docx) & Excel (.xlsx).'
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
          <span>{{ bi('Master Hợp đồng (Giờ OT & Km)', '契約マスタ (OT・距離)', 'Contract Master (OT & Km)') }}</span>
        </NuxtLink>
        <NuxtLink
          to="/vehicles"
          class="btn"
          data-testid="lnk_edit_master_vehicle"
        >
          <Car class="w-4 h-4 shrink-0" />
          <span>{{ bi('Master Xe (Giá Xăng & Norm)', '車両マスタ (燃料・Norm)', 'Vehicle Master (Fuel & Norm)') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary"
          :disabled="!statement"
          data-testid="btn_export_master_xlsx"
          @click="exportFullWorkbookXlsx"
        >
          <FileSpreadsheet class="w-4 h-4 shrink-0" />
          <span>{{ bi('Xuất Excel Trọn bộ (.xlsx)', '一括Excel出力 (.xlsx)', 'Export Full Excel (.xlsx)') }}</span>
        </button>
      </div>
    </div>

    <!-- Contract & Billing Period Filter Card -->
    <div class="card card-pad mb-3.5">
      <div class="flex flex-wrap items-end gap-3">
        <div class="field !mb-0 flex-1 min-w-[280px]">
          <label class="font-bold">
            📄 {{ bi('Chọn Hợp đồng / Khách hàng / Xe đối soát', '対象契約・顧客・車両を選択', 'Select Contract / Customer / Vehicle') }}
          </label>
          <select
            v-model="selectedContractId"
            class="input font-bold"
            data-testid="sel_billing_contract"
            @change="loadStatement"
          >
            <option
              v-for="c in contracts"
              :key="c.contract_id"
              :value="c.contract_id"
            >
              [{{ c.cca_no || c.contract_id }}] {{ c.customer_name }} — {{ c.vehicle_model }} {{ c.plate_no }} ({{ c.rental_model }})
            </option>
          </select>
        </div>

        <div class="field !mb-0 w-[185px]">
          <label class="font-bold">
            🗓️ {{ bi('Kỳ thanh toán (Tháng)', '請求対象月', 'Billing Month') }}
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
          <span>{{ bi('Làm mới dữ liệu', '再読込', 'Refresh') }}</span>
        </button>
      </div>

      <!-- Live Master Source Summary Strip (Contract Master + Vehicle Master) -->
      <div
        v-if="statement"
        class="mt-3 pt-2.5 border-t border-slate-200 flex flex-wrap items-center gap-2 text-[11.5px]"
        data-testid="strip_master_linked_rules"
      >
        <span class="px-2.5 py-1 rounded-lg bg-blue-50 border border-blue-200 text-blue-950 font-semibold">
          📄 <b>{{ bi('Từ Hợp đồng:', '契約マスタ参照:', 'From Contract:') }}</b>
          OT ngoài <b>{{ statement.terms.weekday_start_time }}–{{ statement.terms.weekday_end_time }}</b>
          (CN/Lễ <b>{{ statement.terms.weekend_start_time }}–{{ statement.terms.weekend_end_time }}</b>)
          · <b>{{ fmtNum(statement.terms.overtime_hourly_rate_vnd) }}</b> ₫/h
          · Định mức <b>{{ fmtNum(statement.terms.daily_km_limit || 100) }} km/ngày</b> (<b>{{ fmtNum(statement.terms.monthly_km_quota) }} km/tháng</b>)
          · Vượt Km <b>{{ fmtNum(statement.terms.excess_km_rate_vnd) }}</b> ₫/km
        </span>
        <span class="px-2.5 py-1 rounded-lg bg-amber-50 border border-amber-200 text-amber-950 font-semibold">
          🚘 <b>{{ bi('Từ Master Xe:', '車両マスタ参照:', 'From Vehicle:') }}</b>
          <b>{{ statement.terms.plate_no }}</b>
          · {{ statement.terms.fuel_type === 'DIESEL' ? '🛢️ Dầu DO' : '⛽ Xăng' }}
          · Norm <b>{{ statement.terms.fuel_norm_l_per_100km }} L/100km</b>
          · Đơn giá ex-VAT <b>{{ fmtNum(statement.terms.fuel_price_ex_vat_vnd) }} ₫/L</b>
        </span>
      </div>

      <!-- Recent Driver Daily Working Reports Quick-Jump Strip -->
      <div
        v-if="recentReports.length"
        class="mt-3 pt-2.5 border-t border-slate-200"
        data-testid="strip_recent_driver_reports"
      >
        <div class="text-[11.5px] font-extrabold text-slate-700 mb-1.5">
          📥 {{ bi('Phiếu Báo cáo & Chuyến chạy Lái xe mới cập nhật (Bấm 1 chạm để mở đúng Xe · Kỳ · Ngày):', '最新の運転日報・運行記録（クリックで該当車両・対象月・日報へ移動）:', 'Recent Driver Daily Reports & Multi-Trip Logs (1-click jump):') }}
        </div>
        <div class="flex flex-wrap gap-1.5">
          <button
            v-for="rep in recentReports.slice(0, 6)"
            :key="rep.report_id"
            type="button"
            class="px-2.5 py-1.5 rounded-lg border text-left text-[11.5px] transition cursor-pointer flex items-center gap-1.5"
            :class="selectedContractId === rep.contract_id && selectedDailyDateIso === rep.report_date && activeTab === 'daily_working'
              ? 'bg-blue-50 border-blue-500 text-blue-950 font-extrabold'
              : 'bg-slate-50 border-slate-200 hover:bg-slate-100 text-slate-800'"
            :data-testid="`pill_recent_dwr_${rep.report_date}_${rep.plate_no}`"
            @click="jumpToRecentDriverReport(rep)"
          >
            <span class="font-bold text-blue-900">{{ rep.report_date }}</span>
            <span>· 🚘 <b>{{ rep.plate_no }}</b></span>
            <span v-if="rep.driver_name">· {{ rep.driver_name }}</span>
            <span class="px-1.5 py-0.5 rounded bg-emerald-100 text-emerald-900 font-bold text-[10.5px]">
              {{ rep.leg_count }} {{ bi('chuyến', '便', 'trips') }} · {{ rep.distance_km }} km
            </span>
            <span
              v-if="rep.fuel_diesel_liters > 0"
              class="px-1.5 py-0.5 rounded bg-amber-100 text-amber-900 font-bold text-[10.5px]"
            >
              🛢️ Dầu {{ rep.fuel_diesel_liters }}L
            </span>
            <span
              v-else-if="rep.fuel_gasoline_liters > 0"
              class="px-1.5 py-0.5 rounded bg-sky-100 text-sky-900 font-bold text-[10.5px]"
            >
              ⛽ Xăng {{ rep.fuel_gasoline_liters }}L
            </span>
          </button>
        </div>
      </div>
    </div>

    <template v-if="statement">
      <!-- 4 Compact KPI Summary Boxes -->
      <div class="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-3 mb-3.5">
        <div class="card p-3.5 border-l-4 border-l-blue-600">
          <div class="text-[11.5px] font-bold text-slate-500">
            💰 {{ bi(`Tổng Thanh toán (${statement.calculation.billing_month_display})`, `請求総額 (${statement.calculation.billing_month_display})`, `Total Payment (${statement.calculation.billing_month_display})`) }}
          </div>
          <div class="text-[20px] font-extrabold text-blue-950 mt-0.5" data-testid="kpi_billing_grand_total">
            {{ fmtNum(statement.calculation.grand_total_vnd) }} <span class="text-[12px]">VND</span>
          </div>
          <div class="text-[11px] text-slate-600 mt-0.5">
            Subtotal A: <b>{{ fmtNum(statement.calculation.subtotal_a_vnd) }}</b> · VAT {{ statement.calculation.vat_percent }}%: <b>{{ fmtNum(statement.calculation.vat_amount_vnd) }}</b>
          </div>
        </div>

        <div class="card p-3.5 border-l-4 border-l-emerald-600">
          <div class="text-[11.5px] font-bold text-slate-500">
            🛣️ {{ bi('Tổng Km Công-tơ-mét / Định mức HĐ', '実走行距離 / 契約距離上限', 'Actual ODO Km / Contract Quota') }}
          </div>
          <div class="text-[20px] font-extrabold text-slate-900 mt-0.5">
            {{ fmtNum(statement.calculation.total_actual_km) }} / {{ fmtNum(statement.calculation.effective_km_quota) }} <span class="text-[12px]">km</span>
          </div>
          <div class="text-[11px] mt-0.5" :class="statement.calculation.excess_km > 0 ? 'text-red-700 font-bold' : 'text-emerald-700 font-semibold'">
            {{ statement.calculation.excess_km > 0
              ? bi(`Vượt +${fmtNum(statement.calculation.excess_km)} km (+${fmtNum(statement.calculation.excess_km_charge_vnd)} đ)`, `超過 +${fmtNum(statement.calculation.excess_km)} km`, `Excess +${fmtNum(statement.calculation.excess_km)} km`)
              : bi(`Trong hạn mức · Nhiên liệu ${statement.calculation.fuel_consumption_liters} L`, `上限内 · 燃料 ${statement.calculation.fuel_consumption_liters} L`, `Within quota · Fuel ${statement.calculation.fuel_consumption_liters} L`) }}
          </div>
        </div>

        <div class="card p-3.5 border-l-4 border-l-amber-500">
          <div class="text-[11.5px] font-bold text-slate-500">
            ⏱️ {{ bi('Tổng Giờ Làm thêm (Overtime theo HĐ)', '月間残業時間・残業代', 'Total Overtime & Charge') }}
          </div>
          <div class="text-[20px] font-extrabold text-amber-900 mt-0.5">
            {{ statement.calculation.total_overtime_hours.toFixed(2) }} <span class="text-[12px]">h ({{ statement.calculation.total_overtime_hms }})</span>
          </div>
          <div class="text-[11px] text-slate-600 mt-0.5">
            {{ fmtNum(statement.calculation.overtime_hourly_rate_vnd) }} đ/h → <b>{{ fmtNum(statement.calculation.overtime_charge_vnd) }} VND</b>
          </div>
        </div>

        <div class="card p-3.5 border-l-4" :class="statement.calculation.odo_anomaly_count > 0 ? 'border-l-red-600' : 'border-l-indigo-600'">
          <div class="text-[11.5px] font-bold text-slate-500">
            📋 {{ bi('Phiếu Lái xe & Đối soát VETC/ACV', '日報提出数・通行料精算', 'Driver Sheets & Toll Audit') }}
          </div>
          <div class="text-[20px] font-extrabold text-slate-900 mt-0.5">
            {{ statement.calculation.submitted_daily_reports_count }} {{ bi('ngày chạy', '稼働日', 'days') }}
          </div>
          <div class="text-[11px] text-slate-600 mt-0.5">
            VETC: <b>{{ fmtNum(statement.calculation.total_vetc_ex_vat_vnd) }}</b> · ACV/Đỗ xe: <b>{{ fmtNum(statement.calculation.bridge_parking_acv_reimburse_vnd) }}</b>
          </div>
        </div>
      </div>

      <!-- 3 Document Mode Tabs -->
      <div class="card card-pad">
        <div class="flex flex-wrap items-center gap-1.5 pb-3 mb-3.5 border-b border-slate-200">
          <button
            type="button"
            class="px-3.5 py-2 rounded-lg text-[12.5px] font-extrabold transition cursor-pointer"
            :class="activeTab === 'payment_request' ? 'bg-[#1E3A8A] text-white shadow-xs' : 'bg-slate-100 text-slate-700 hover:bg-slate-200'"
            data-testid="tab_btn_payment_request"
            @click="activeTab = 'payment_request'"
          >
            1. 🧾 {{ bi('Giấy Yêu cầu Thanh toán (PDF / DOCX)', '1. 請求書 (PDF / DOCX)', '1. Request of Payment (PDF / DOCX)') }}
          </button>

          <button
            type="button"
            class="px-3.5 py-2 rounded-lg text-[12.5px] font-extrabold transition cursor-pointer"
            :class="activeTab === 'car_activity' ? 'bg-[#1E3A8A] text-white shadow-xs' : 'bg-slate-100 text-slate-700 hover:bg-slate-200'"
            data-testid="tab_btn_car_activity"
            @click="activeTab = 'car_activity'"
          >
            2. 📊 {{ bi(`Báo cáo Hoạt động Xe ${statement.terms.cutoff_start_day}–${statement.terms.cutoff_end_day} (Excel .xlsx)`, `2. 車両稼働明細表 ${statement.terms.cutoff_start_day}〜${statement.terms.cutoff_end_day} (.xlsx)`, `2. Details of Car Activity (${statement.terms.cutoff_start_day}–${statement.terms.cutoff_end_day} .xlsx)`) }}
          </button>

          <button
            type="button"
            class="px-3.5 py-2 rounded-lg text-[12.5px] font-extrabold transition cursor-pointer"
            :class="activeTab === 'daily_working' ? 'bg-[#1E3A8A] text-white shadow-xs' : 'bg-slate-100 text-slate-700 hover:bg-slate-200'"
            data-testid="tab_btn_daily_working"
            @click="activeTab = 'daily_working'"
          >
            3. 📝 {{ bi('Phiếu Báo cáo Công việc Hàng ngày (PDF / DOCX)', '3. 運転日報・車両点検16項目 (PDF / DOCX)', '3. Daily Working Report (PDF / DOCX)') }}
          </button>
        </div>

        <BillingPaymentRequestTab
          v-if="activeTab === 'payment_request'"
          :bundle="statement"
        />

        <BillingCarActivityTab
          v-else-if="activeTab === 'car_activity'"
          :bundle="statement"
          :syncing="syncingDispatch"
          @save-daily-row="onSaveDailyActivity"
          @add-vetc-tx="onAddVetcTransaction"
          @sync-from-dispatch="onSyncFromDispatch"
          @inspect-daily-sheet="openDailyWorkingForDate"
          @export-monthly-xlsx="exportFullWorkbookXlsx"
        />

        <BillingDailyWorkingReportTab
          v-else
          v-model:selected-date-iso="selectedDailyDateIso"
          :bundle="statement"
          @save-daily-report="onSaveDailyActivity"
        />
      </div>
    </template>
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

const { bi, toast } = useNori()

const contracts = ref<ContractBillingTermsDto[]>([])
const recentReports = ref<RecentDriverReportSummaryDto[]>([])
const selectedContractId = ref('')
const billingMonth = ref('2026-12')
const statement = ref<BillingStatementBundleDto | null>(null)
const activeTab = ref<'payment_request' | 'car_activity' | 'daily_working'>('payment_request')
const selectedDailyDateIso = ref('2026-11-25')

const loading = ref(false)
const syncingDispatch = ref(false)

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

async function onSaveDailyActivity(payload: Record<string, unknown>): Promise<void> {
  const { status, envelope } = await apiRequest<{ report_id: string }>(
    '/billing-reports/daily-activity',
    { method: 'PUT', body: payload }
  )
  if (status === 200 && envelope.ok) {
    toast(bi('Đã lưu dữ liệu hoạt động xe & tính lại bảng kê!', '稼働データを保存し再計算しました！', 'Saved daily activity & recalculated statement!'), 'Success')
    await loadStatement()
  }
}

async function onAddVetcTransaction(payload: { tx_date: string, ticket_code: string, station_name: string, amount_ex_vat_vnd: number }): Promise<void> {
  if (!statement.value?.terms.vehicle_id) return
  const { status, envelope } = await apiRequest(
    '/billing-reports/vetc',
    {
      method: 'POST',
      body: {
        vehicle_id: statement.value.terms.vehicle_id,
        ...payload
      }
    }
  )
  if (status === 200 && envelope.ok) {
    toast(bi('Đã thêm vé VETC & đồng bộ vào bảng kê ngày!', 'VETC明細を追加しました！', 'Added VETC ticket & synced to statement!'), 'Success')
    await loadStatement()
  }
}

async function onSyncFromDispatch(): Promise<void> {
  if (!selectedContractId.value) return
  syncingDispatch.value = true
  try {
    const { status, envelope } = await apiRequest<{ synced_days: number }>(
      '/billing-reports/sync-from-dispatch',
      {
        method: 'POST',
        body: {
          contract_id: selectedContractId.value,
          billing_month: billingMonth.value
        }
      }
    )
    if (status === 200 && envelope.ok) {
      const cnt = envelope.data?.synced_days ?? 0
      toast(
        bi(`Đã đồng bộ tự động ${cnt} ngày chạy từ Lịch điều phối & ODO!`, `配車・ODOから${cnt}日分を自動集計しました！`, `Auto-synced ${cnt} operating days from Dispatch & ODO!`),
        'Success'
      )
      await loadStatement()
    }
  } finally {
    syncingDispatch.value = false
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
