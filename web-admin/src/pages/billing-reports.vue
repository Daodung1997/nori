<template>
  <main class="nr-page" data-testid="page_billing_reports">
    <!-- Minimalist Monochrome Header with Contextual Master Links & Export -->
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_billing_page_title" class="!text-slate-900">
          {{ bi('Báo cáo Hoạt động Xe & Giấy Yêu cầu Thanh toán', '車両稼働報告・請求精算書', 'Vehicle Activity Reports & Payment Requests') }}
        </h1>
        <p class="text-[12.5px] text-slate-600 mt-0.5">
          {{ viewMode === 'customer'
            ? bi(
              'Chế độ đối soát theo Khách hàng & Tài khoản con (Mẫu 1 · 2 · 3 — Chỉ xem, xuất PDF / Word / Excel chuẩn mẫu).',
              '顧客・サブアカウント別照合モード（帳票 1・2・3 — 閲覧専用・PDF / Word / Excel出力）。',
              'Customer & Sub-Account reconciliation mode (Templates 1 · 2 · 3 — Read-only, export PDF / Word / Excel).'
            )
            : bi(
              'Chế độ kiểm soát theo Lái xe (Mẫu 2 · 3 — Chỉ xem giờ chạy, ODO, cầu đường & phiếu kiểm tra xe hàng ngày).',
              '運転手別管理モード（帳票 2・3 — 稼働時間・ODO・通行料・運転日報の閲覧・出力）。',
              'Driver control mode (Templates 2 · 3 — Read-only working hours, ODO, tolls & daily inspection sheets).'
            ) }}
        </p>
      </div>
      <div class="spacer" />
      <div class="flex flex-wrap items-center gap-2">
        <button
          type="button"
          class="btn"
          data-testid="btn_open_monthly_fuel_prices"
          @click="fuelPriceModalOpen = true"
        >
          <Fuel class="w-4 h-4 shrink-0" />
          <span>{{ bi('Bảng giá Xăng/Dầu theo tháng', '月次燃料単価設定', 'Monthly Fuel Prices') }}</span>
        </button>
        <NuxtLink
          v-if="viewMode === 'customer' && activeRopContractId && !activeRopContractId.startsWith('SPOT-')"
          :to="`/contracts/form?id=${encodeURIComponent(activeRopContractId)}`"
          class="btn"
          data-testid="lnk_edit_master_contract"
        >
          <FileText class="w-4 h-4 shrink-0" />
          <span>{{ bi('Master Hợp đồng', '契約マスタ', 'Contract Master') }}</span>
        </NuxtLink>
        <NuxtLink
          v-else-if="viewMode === 'driver'"
          to="/drivers"
          class="btn"
          data-testid="lnk_edit_master_driver"
        >
          <Users class="w-4 h-4 shrink-0" />
          <span>{{ bi('Master Lái xe', '運転手マスタ', 'Driver Master') }}</span>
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
          class="btn !bg-slate-900 !text-white !border-slate-900 hover:!bg-slate-800"
          :disabled="!statement"
          data-testid="btn_export_master_xlsx"
          @click="exportContextualWorkbookXlsx"
        >
          <FileSpreadsheet class="w-4 h-4 shrink-0" />
          <span>
            {{ viewMode === 'customer'
              ? bi('Xuất Excel Đối soát KH (.xlsx)', '顧客精算Excel出力 (.xlsx)', 'Export Customer Excel (.xlsx)')
              : bi('Xuất Excel Hoạt động Lái xe (.xlsx)', '運転手稼働Excel出力 (.xlsx)', 'Export Driver Activity (.xlsx)') }}
          </span>
        </button>
      </div>
    </div>

    <!-- Top-Level Mode Tabs (Customer & Sub-Account vs Driver) + Filter & Reconciliation Bar -->
    <BillingModeAndFilterBar
      :view-mode="viewMode"
      :customers="customers"
      :drivers="drivers"
      :selected-customer-id="selectedCustomerId"
      :selected-sub-account-id="selectedSubAccountId"
      :selected-contract-id="selectedContractId"
      :selected-driver-id="selectedDriverId"
      :selected-driver-vehicle-id="selectedDriverVehicleId"
      :billing-month="billingMonth"
      :selected-daily-date-iso="selectedDailyDateIso"
      :active-doc-tab="activeTab"
      :statement="statement"
      :recent-reports="recentReports"
      :loading="loading"
      @switch-view-mode="onSwitchViewMode"
      @change-customer="onChangeCustomer"
      @change-sub-account="onChangeSubAccount"
      @change-contract="onChangeContract"
      @change-driver="onChangeDriver"
      @change-driver-vehicle="onChangeDriverVehicle"
      @change-month="onChangeMonth"
      @reload="loadStatementAndRecent"
      @jump-recent="jumpToRecentDriverReport"
    />

    <!-- Document Viewer Tabs: Customer Mode shows [1, 2, 3]; Driver Mode shows ONLY [2, 3] -->
    <div v-if="statement" class="bg-white border border-slate-300 rounded-lg p-4">
      <div class="flex flex-wrap items-center justify-between gap-2 pb-3 mb-4 border-b border-slate-300">
        <div class="flex flex-wrap items-center gap-1.5">
          <button
            v-if="viewMode === 'customer'"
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
            2. {{ bi(
              `Báo cáo Hoạt động của Xe (Details ${statement.terms.cutoff_start_day}-${statement.terms.cutoff_end_day})`,
              `2. 車両稼働明細表 (${statement.terms.cutoff_start_day}-${statement.terms.cutoff_end_day})`,
              `2. Details of Car Activity (${statement.terms.cutoff_start_day}-${statement.terms.cutoff_end_day})`
            ) }}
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
        v-if="viewMode === 'customer' && activeTab === 'payment_request'"
        :bundle="statement"
      />

      <BillingCarActivityTab
        v-else-if="activeTab === 'car_activity'"
        :bundle="statement"
        @inspect-daily-sheet="openDailyWorkingForDate"
        @export-monthly-xlsx="exportContextualWorkbookXlsx"
      />

      <BillingDailyWorkingReportTab
        v-else
        v-model:selected-date-iso="selectedDailyDateIso"
        :bundle="statement"
      />
    </div>

    <BillingMonthlyFuelPriceModal
      v-model:open="fuelPriceModalOpen"
      :active-billing-month="billingMonth"
      :initial-prices="monthlyFuelPrices"
      @saved="onMonthlyFuelPricesSaved"
    />
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { Car, FileSpreadsheet, FileText, Fuel, Users } from 'lucide-vue-next'
import BillingCarActivityTab from '~/components/billing/BillingCarActivityTab.vue'
import BillingDailyWorkingReportTab from '~/components/billing/BillingDailyWorkingReportTab.vue'
import BillingModeAndFilterBar from '~/components/billing/BillingModeAndFilterBar.vue'
import BillingMonthlyFuelPriceModal from '~/components/billing/BillingMonthlyFuelPriceModal.vue'
import BillingPaymentRequestTab from '~/components/billing/BillingPaymentRequestTab.vue'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import {
  buildDriverActivityXlsxBytes,
  buildMonthlyBillingXlsxBytes
} from '~/lib/billingReportExporter'
import { apiRequest } from '~/lib/noriApi'
import { triggerXlsxDownload } from '~/lib/xlsxWorkbookBuilder'
import type {
  BillingCatalogDto,
  BillingCustomerOptionDto,
  BillingDriverOptionDto,
  BillingStatementBundleDto,
  BillingViewMode,
  ContractBillingTermsDto,
  MonthlyFuelPriceDto,
  RecentDriverReportSummaryDto
} from '~/types/billingReports'

const { bi } = useNori()

const viewMode = ref<BillingViewMode>('customer')
const customers = ref<BillingCustomerOptionDto[]>([])
const drivers = ref<BillingDriverOptionDto[]>([])
const contracts = ref<ContractBillingTermsDto[]>([])
const monthlyFuelPrices = ref<MonthlyFuelPriceDto[]>([])
const recentReports = ref<RecentDriverReportSummaryDto[]>([])
const fuelPriceModalOpen = ref(false)

const selectedCustomerId = ref('')
const selectedSubAccountId = ref('ALL')
const selectedContractId = ref('')
const selectedDriverId = ref('')
const selectedDriverVehicleId = ref('ALL')
const billingMonth = ref('2026-12')

const statement = ref<BillingStatementBundleDto | null>(null)
const activeTab = ref<'payment_request' | 'car_activity' | 'daily_working'>('payment_request')
const selectedDailyDateIso = ref('2026-11-25')
const loading = ref(false)

const activeRopContractId = computed(() =>
  statement.value?.contract_rop_terms?.contract_id || statement.value?.terms.contract_id || ''
)

function synthesizeCatalogFromContracts(list: ContractBillingTermsDto[]): void {
  const cusMap = new Map<string, BillingCustomerOptionDto>()
  const drvMap = new Map<string, BillingDriverOptionDto>()

  for (const c of list) {
    const cpId = c.customer_profile_id || `CP-${c.contract_id}`
    let cp = cusMap.get(cpId)
    if (!cp) {
      cp = {
        customer_id: cpId,
        customer_code: cpId,
        customer_name: c.customer_name,
        profile_type: 'CORP',
        contracts: [],
        sub_accounts: []
      }
      cusMap.set(cpId, cp)
    }
    cp.contracts.push({
      contract_id: c.contract_id,
      cca_no: c.cca_no,
      contract_name: c.contract_name,
      rental_model: c.rental_model,
      vehicle_id: c.vehicle_id,
      plate_no: c.plate_no,
      vehicle_model: c.vehicle_model,
      driver_id: c.driver_id,
      driver_name: c.driver_name,
      cutoff_start_day: c.cutoff_start_day,
      cutoff_end_day: c.cutoff_end_day
    })

    if (c.driver_id) {
      let drv = drvMap.get(c.driver_id)
      if (!drv) {
        drv = {
          driver_id: c.driver_id,
          driver_name: c.driver_name || c.driver_id,
          phone: '',
          license_class: 'B2',
          branch_code: 'HN',
          default_vehicle_id: c.vehicle_id,
          default_plate_no: c.plate_no,
          default_vehicle_model: c.vehicle_model,
          report_count: 0,
          vehicles: []
        }
        drvMap.set(c.driver_id, drv)
      }
      if (c.vehicle_id && !drv.vehicles.some(v => v.vehicle_id === c.vehicle_id)) {
        drv.vehicles.push({
          vehicle_id: c.vehicle_id,
          plate_no: c.plate_no,
          vehicle_model: c.vehicle_model,
          contract_id: c.contract_id,
          customer_name: c.customer_name
        })
      }
    }
  }

  customers.value = Array.from(cusMap.values())
  drivers.value = Array.from(drvMap.values())
}

function applyDefaultContractForCustomer(cpId: string): void {
  const cp = customers.value.find(c => c.customer_id === cpId)
  if (!cp) return
  if (cp.contracts.length > 0) {
    selectedContractId.value = cp.contracts[0]!.contract_id
  } else {
    selectedContractId.value = `SPOT-${cpId}`
  }
}

async function loadRecentDriverReports(): Promise<void> {
  const { status, envelope } = await apiRequest<RecentDriverReportSummaryDto[]>('/billing-reports/recent-submissions')
  if (status === 200 && envelope.ok && Array.isArray(envelope.data)) {
    recentReports.value = envelope.data
  }
}

async function loadCatalogAndInitialStatement(): Promise<void> {
  loading.value = true
  try {
    const [catRes] = await Promise.all([
      apiRequest<BillingCatalogDto>('/billing-reports/catalog'),
      loadRecentDriverReports()
    ])

    if (
      catRes.status === 200 &&
      catRes.envelope.ok &&
      catRes.envelope.data &&
      Array.isArray(catRes.envelope.data.customers) &&
      catRes.envelope.data.customers.length > 0
    ) {
      customers.value = catRes.envelope.data.customers
      drivers.value = catRes.envelope.data.drivers || []
      contracts.value = catRes.envelope.data.contracts || []
      monthlyFuelPrices.value = catRes.envelope.data.monthly_fuel_prices || []
    } else {
      const ctRes = await apiRequest<ContractBillingTermsDto[]>('/billing-reports/contracts')
      if (ctRes.status === 200 && ctRes.envelope.ok && Array.isArray(ctRes.envelope.data) && ctRes.envelope.data.length) {
        contracts.value = ctRes.envelope.data
        synthesizeCatalogFromContracts(ctRes.envelope.data)
      }
    }

    if (customers.value.length > 0 && (!selectedCustomerId.value || !customers.value.some(c => c.customer_id === selectedCustomerId.value))) {
      selectedCustomerId.value = customers.value[0]!.customer_id
      applyDefaultContractForCustomer(selectedCustomerId.value)
    }
    if (drivers.value.length > 0 && (!selectedDriverId.value || !drivers.value.some(d => d.driver_id === selectedDriverId.value))) {
      selectedDriverId.value = drivers.value[0]!.driver_id
    }

    await loadStatement()
  } finally {
    loading.value = false
  }
}

async function loadStatement(): Promise<void> {
  if (viewMode.value === 'customer' && !selectedCustomerId.value && !selectedContractId.value) return
  if (viewMode.value === 'driver' && !selectedDriverId.value) return

  loading.value = true
  try {
    const params = new URLSearchParams()
    params.set('view_mode', viewMode.value)
    params.set('billing_month', billingMonth.value)

    if (viewMode.value === 'driver') {
      params.set('driver_id', selectedDriverId.value)
      params.set('vehicle_id', selectedDriverVehicleId.value || 'ALL')
    } else {
      if (selectedCustomerId.value) params.set('customer_id', selectedCustomerId.value)
      if (selectedContractId.value && !selectedContractId.value.startsWith('SPOT-')) {
        params.set('contract_id', selectedContractId.value)
      }
      params.set('sub_account_id', selectedSubAccountId.value || 'ALL')
    }

    const { status, envelope } = await apiRequest<BillingStatementBundleDto>(
      `/billing-reports/statement?${params.toString()}`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      statement.value = envelope.data
      const resolvedCtId = envelope.data.contract_rop_terms?.contract_id || envelope.data.terms.contract_id
      if (viewMode.value === 'customer' && resolvedCtId) {
        selectedContractId.value = resolvedCtId
      }
      const days = envelope.data.activity_days
      if (!days.some(d => d.date_iso === selectedDailyDateIso.value && (d.legs.length > 0 || d.distance_km > 0))) {
        const preferred = days.find(d => d.legs.length > 0) || days.find(d => d.distance_km > 0) || days[0]
        if (preferred) selectedDailyDateIso.value = preferred.date_iso
      }
    }
  } finally {
    loading.value = false
  }
}

async function loadStatementAndRecent(): Promise<void> {
  await Promise.all([loadStatement(), loadRecentDriverReports()])
}

async function onSwitchViewMode(mode: BillingViewMode): Promise<void> {
  if (viewMode.value === mode) return
  viewMode.value = mode
  if (mode === 'driver' && activeTab.value === 'payment_request') {
    activeTab.value = 'car_activity'
  }
  await loadStatement()
}

async function onChangeCustomer(customerId: string): Promise<void> {
  selectedCustomerId.value = customerId
  selectedSubAccountId.value = 'ALL'
  applyDefaultContractForCustomer(customerId)
  await loadStatement()
}

async function onChangeSubAccount(subAccountId: string): Promise<void> {
  selectedSubAccountId.value = subAccountId
  if (subAccountId !== 'ALL') {
    const subMeta = statement.value?.sub_account_summaries?.find(s => s.account_id === subAccountId)
    if (subMeta?.primary_contract_id) {
      selectedContractId.value = subMeta.primary_contract_id
    }
  }
  await loadStatement()
}

async function onChangeContract(contractId: string): Promise<void> {
  selectedContractId.value = contractId
  selectedSubAccountId.value = 'ALL'
  await loadStatement()
}

async function onChangeDriver(driverId: string): Promise<void> {
  selectedDriverId.value = driverId
  selectedDriverVehicleId.value = 'ALL'
  await loadStatement()
}

async function onChangeDriverVehicle(vehicleId: string): Promise<void> {
  selectedDriverVehicleId.value = vehicleId
  await loadStatement()
}

async function onChangeMonth(month: string): Promise<void> {
  billingMonth.value = month
  await loadStatement()
}

async function onMonthlyFuelPricesSaved(updated: MonthlyFuelPriceDto[]): Promise<void> {
  monthlyFuelPrices.value = updated
  await loadStatement()
}

async function jumpToRecentDriverReport(rep: RecentDriverReportSummaryDto): Promise<void> {
  if (rep.billing_month) {
    billingMonth.value = rep.billing_month
  }
  if (viewMode.value === 'driver') {
    if (rep.driver_id && drivers.value.some(d => d.driver_id === rep.driver_id)) {
      selectedDriverId.value = rep.driver_id
      selectedDriverVehicleId.value = 'ALL'
    }
  } else {
    if (rep.customer_profile_id && customers.value.some(c => c.customer_id === rep.customer_profile_id)) {
      selectedCustomerId.value = rep.customer_profile_id
      selectedSubAccountId.value = 'ALL'
      selectedContractId.value = rep.contract_id || 'ALL'
    } else if (rep.contract_id) {
      const owner = customers.value.find(cp => cp.contracts.some(ct => ct.contract_id === rep.contract_id))
      if (owner) {
        selectedCustomerId.value = owner.customer_id
        selectedSubAccountId.value = 'ALL'
      }
      selectedContractId.value = rep.contract_id
    }
  }
  selectedDailyDateIso.value = rep.report_date
  activeTab.value = 'daily_working'
  await loadStatement()
  selectedDailyDateIso.value = rep.report_date
}

function openDailyWorkingForDate(dateIso: string): void {
  selectedDailyDateIso.value = dateIso
  activeTab.value = 'daily_working'
}

function exportContextualWorkbookXlsx(): void {
  if (!statement.value) return
  const safePlate = statement.value.terms.plate_no.replace(/[^a-zA-Z0-9._-]+/g, '_')
  const monthDisp = statement.value.calculation.billing_month_display

  if (viewMode.value === 'driver') {
    const bytes = buildDriverActivityXlsxBytes(statement.value)
    const safeDrv = (statement.value.terms.driver_name || selectedDriverId.value)
      .replace(/[^a-zA-Z0-9_-]+/g, '_')
      .slice(0, 24)
    triggerXlsxDownload(bytes, `Driver_Activity_${safeDrv}_${safePlate}_${monthDisp}.xlsx`)
    return
  }

  const bytes = buildMonthlyBillingXlsxBytes(statement.value)
  const ropTerms = statement.value.contract_rop_terms || statement.value.terms
  const safeCca = (ropTerms.cca_no || ropTerms.contract_id).replace(/[^a-zA-Z0-9_-]+/g, '_')
  const safeCustomer = ropTerms.customer_name.replace(/[^a-zA-Z0-9_-]+/g, '_').slice(0, 28)
  triggerXlsxDownload(bytes, `${safeCustomer}_${safeCca}_${safePlate}_${monthDisp}.xlsx`)
}

onNoriRealtime(['billingReports', 'vehicles', 'customers', 'drivers'], () => {
  void loadCatalogAndInitialStatement()
})

onMounted(() => {
  void loadCatalogAndInitialStatement()
})
</script>
