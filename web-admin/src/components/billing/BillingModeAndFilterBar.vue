<template>
  <div class="bg-white border border-slate-300 rounded-lg mb-3.5 overflow-hidden">
    <!-- Top-Level Perspective View Tabs: Customer & Sub-Accounts (Mẫu 1, 2, 3) vs Driver (Mẫu 2, 3) -->
    <div class="flex flex-wrap items-stretch border-b border-slate-300 bg-slate-50/70">
      <button
        type="button"
        class="px-4 py-2.5 text-left border-r border-slate-300 transition cursor-pointer flex items-center gap-2.5"
        :class="viewMode === 'customer'
          ? 'bg-slate-900 text-white font-semibold'
          : 'bg-transparent text-slate-800 hover:bg-slate-100'"
        data-testid="mode_tab_customer"
        @click="emit('switchViewMode', 'customer')"
      >
        <Building2 class="w-4 h-4 shrink-0" />
        <div>
          <div class="text-[13px] leading-tight">
            {{ bi('Xem theo Khách hàng & Tài khoản con', '顧客・サブアカウント別表示', 'By Customer & Sub-Accounts') }}
          </div>
          <div
            class="text-[11px] leading-tight mt-0.5"
            :class="viewMode === 'customer' ? 'text-slate-300' : 'text-slate-500'"
          >
            {{ bi('Đối soát công nợ & chi tiết người đi (Mẫu 1 · 2 · 3)', '請求・利用者別照合（帳票 1・2・3）', 'Customer & sub-account reconciliation (Templates 1 · 2 · 3)') }}
          </div>
        </div>
      </button>

      <button
        type="button"
        class="px-4 py-2.5 text-left border-r border-slate-300 transition cursor-pointer flex items-center gap-2.5"
        :class="viewMode === 'driver'
          ? 'bg-slate-900 text-white font-semibold'
          : 'bg-transparent text-slate-800 hover:bg-slate-100'"
        data-testid="mode_tab_driver"
        @click="emit('switchViewMode', 'driver')"
      >
        <UserCheck class="w-4 h-4 shrink-0" />
        <div>
          <div class="text-[13px] leading-tight">
            {{ bi('Xem theo Lái xe', '運転手（ドライバー）別表示', 'By Driver') }}
          </div>
          <div
            class="text-[11px] leading-tight mt-0.5"
            :class="viewMode === 'driver' ? 'text-slate-300' : 'text-slate-500'"
          >
            {{ bi('Kiểm soát giờ chạy, ODO, cầu đường & phiếu ngày (Mẫu 2 · 3)', '稼働時間・ODO・通行料・運転日報（帳票 2・3）', 'Driver hours, ODO, tolls & daily sheets (Templates 2 · 3)') }}
          </div>
        </div>
      </button>
    </div>

    <div class="p-3.5">
      <!-- ==================== MODE 1: CUSTOMER & SUB-ACCOUNT FILTERS ==================== -->
      <div v-if="viewMode === 'customer'" class="flex flex-wrap items-end gap-3">
        <div class="field !mb-0 flex-1 min-w-[230px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Khách hàng (Đơn vị / Cá nhân)', '対象顧客', 'Customer') }}
          </label>
          <select
            :value="selectedCustomerId"
            class="input font-semibold"
            data-testid="sel_billing_customer"
            @change="emit('changeCustomer', ($event.target as HTMLSelectElement).value)"
          >
            <option
              v-for="cp in customers"
              :key="cp.customer_id"
              :value="cp.customer_id"
            >
              [{{ cp.customer_code || cp.customer_id }}] {{ cp.customer_name }}
              ({{ cp.contracts.length }} HĐ{{ cp.sub_accounts.length ? ` · ${cp.sub_accounts.length} TK con` : '' }})
            </option>
          </select>
        </div>

        <div class="field !mb-0 flex-1 min-w-[220px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Tài khoản con / Người sử dụng', 'サブアカウント・利用者', 'Sub-Account / Passenger') }}
          </label>
          <select
            :value="selectedSubAccountId"
            class="input font-semibold"
            data-testid="sel_billing_sub_account"
            @change="emit('changeSubAccount', ($event.target as HTMLSelectElement).value)"
          >
            <option value="ALL">
              {{ bi('Tất cả tài khoản khách hàng (Toàn đơn vị)', '全サブアカウント（顧客全体）', 'All Customer Sub-Accounts (Combined)') }}
            </option>
            <option
              v-for="sub in activeCustomerSubAccounts"
              :key="sub.account_id"
              :value="sub.account_id"
            >
              {{ sub.full_name }}{{ sub.dept_vi ? ` — ${sub.dept_vi}` : '' }} ({{ sub.role }}){{ subSummaryLabel(sub.account_id) }}
            </option>
          </select>
        </div>

        <div class="field !mb-0 flex-1 min-w-[220px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Phạm vi Hợp đồng / Phương tiện', '契約・車両範囲', 'Contract / Vehicle Scope') }}
          </label>
          <select
            :value="selectedContractId"
            class="input font-semibold"
            data-testid="sel_billing_contract"
            @change="emit('changeContract', ($event.target as HTMLSelectElement).value)"
          >
            <option
              v-if="activeCustomerContracts.length !== 1"
              value="ALL"
            >
              {{ activeCustomerContracts.length > 1
                ? bi(`Tất cả hợp đồng & xe của KH (${activeCustomerContracts.length} HĐ)`, `全契約・車両 (${activeCustomerContracts.length}件)`, `All Customer Contracts (${activeCustomerContracts.length})`)
                : bi('Theo chuyến phát sinh thực tế (Không HĐ cố định)', 'スポット運行実績（固定契約なし）', 'Actual Spot Trips (No fixed contract)') }}
            </option>
            <option
              v-for="c in activeCustomerContracts"
              :key="c.contract_id"
              :value="c.contract_id"
            >
              [{{ c.cca_no || c.contract_id }}] {{ c.vehicle_model }} {{ c.plate_no }} ({{ c.rental_model }})
            </option>
          </select>
        </div>

        <div class="field !mb-0 w-[165px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Kỳ báo cáo (Tháng)', '対象月', 'Billing Month') }}
          </label>
          <NoriMonthPicker
            :model-value="billingMonth"
            test-id="inp_billing_month"
            @update:model-value="emit('changeMonth', $event)"
          />
        </div>

        <button
          type="button"
          class="btn !h-[38px]"
          :disabled="loading"
          data-testid="btn_reload_billing_statement"
          @click="emit('reload')"
        >
          <RefreshCw class="w-4 h-4 shrink-0" :class="{ 'animate-spin': loading }" />
          <span>{{ bi('Làm mới', '再読込', 'Refresh') }}</span>
        </button>
      </div>

      <!-- ==================== MODE 2: DRIVER FILTERS ==================== -->
      <div v-else class="flex flex-wrap items-end gap-3">
        <div class="field !mb-0 flex-1 min-w-[260px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Lái xe cần kiểm soát & xuất báo cáo', '対象ドライバー', 'Driver') }}
          </label>
          <select
            :value="selectedDriverId"
            class="input font-semibold"
            data-testid="sel_billing_driver"
            @change="emit('changeDriver', ($event.target as HTMLSelectElement).value)"
          >
            <option
              v-for="d in drivers"
              :key="d.driver_id"
              :value="d.driver_id"
            >
              [{{ d.driver_id }}] {{ d.driver_name }} ({{ d.license_class }} · {{ d.branch_code }})
              — {{ d.default_plate_no || bi('Đa tuyến', 'フリー', 'Multi-route') }}{{ d.report_count ? ` · ${d.report_count} phiếu` : '' }}
            </option>
          </select>
        </div>

        <div class="field !mb-0 flex-1 min-w-[240px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Phạm vi Phương tiện đã vận hành', '運行車両範囲', 'Operated Vehicle Scope') }}
          </label>
          <select
            :value="selectedDriverVehicleId"
            class="input font-semibold"
            data-testid="sel_billing_driver_vehicle"
            @change="emit('changeDriverVehicle', ($event.target as HTMLSelectElement).value)"
          >
            <option value="ALL">
              {{ bi('Tất cả xe & chuyến lái xe đã chạy trong kỳ', '期間内の全運行車両・全便', 'All Vehicles & Trips Driven in Period') }}
            </option>
            <option
              v-for="v in activeDriverVehicles"
              :key="v.vehicle_id"
              :value="v.vehicle_id"
            >
              {{ v.plate_no }} — {{ v.vehicle_model }}{{ v.customer_name ? ` (${v.customer_name})` : '' }}
            </option>
          </select>
        </div>

        <div class="field !mb-0 w-[165px]">
          <label class="font-semibold text-slate-800">
            {{ bi('Kỳ báo cáo (Tháng)', '対象月', 'Billing Month') }}
          </label>
          <NoriMonthPicker
            :model-value="billingMonth"
            test-id="inp_billing_month"
            @update:model-value="emit('changeMonth', $event)"
          />
        </div>

        <button
          type="button"
          class="btn !h-[38px]"
          :disabled="loading"
          data-testid="btn_reload_billing_statement"
          @click="emit('reload')"
        >
          <RefreshCw class="w-4 h-4 shrink-0" :class="{ 'animate-spin': loading }" />
          <span>{{ bi('Làm mới', '再読込', 'Refresh') }}</span>
        </button>
      </div>

      <!-- Monochrome Sub-Account Reconciliation Table (Customer Mode Only, when sub-accounts exist) -->
      <div
        v-if="viewMode === 'customer' && statement && subAccountSummaries.length > 0"
        class="mt-3 pt-2.5 border-t border-slate-200"
        data-testid="tbl_sub_account_reconciliation"
      >
        <div class="flex flex-wrap items-center justify-between gap-2 mb-1.5 text-[12px]">
          <span class="font-semibold text-slate-900">
            {{ bi(
              'Đối chiếu sử dụng xe theo Tài khoản con (Bấm chọn từng tài khoản để lọc & xuất 3 mẫu báo cáo tương ứng):',
              'サブアカウント別利用照合（クリックで対象利用者の3帳票をフィルタ・出力）:',
              'Sub-Account Usage Reconciliation (click any account to filter & export all 3 reports):'
            ) }}
          </span>
          <button
            v-if="selectedSubAccountId !== 'ALL'"
            type="button"
            class="underline text-slate-800 font-semibold cursor-pointer"
            data-testid="btn_reset_sub_account_all"
            @click="emit('changeSubAccount', 'ALL')"
          >
            {{ bi('Xem lại toàn bộ khách hàng', '顧客全体に戻す', 'Show entire customer') }}
          </button>
        </div>

        <div class="overflow-x-auto">
          <table class="w-full border-collapse border border-slate-300 text-[12px]">
            <thead>
              <tr class="bg-slate-50 text-slate-800">
                <th class="border border-slate-300 px-2.5 py-1 text-left font-semibold">
                  {{ bi('Tài khoản con / Phòng ban', '利用者・部署', 'Sub-Account / Dept') }}
                </th>
                <th class="border border-slate-300 px-2 py-1 text-center font-semibold w-[85px]">
                  {{ bi('Ngày đi', '稼働日', 'Days') }}
                </th>
                <th class="border border-slate-300 px-2 py-1 text-center font-semibold w-[85px]">
                  {{ bi('Số chặng', '区間数', 'Legs') }}
                </th>
                <th class="border border-slate-300 px-2.5 py-1 text-right font-semibold w-[105px]">
                  {{ bi('Tổng Km', '走行距離', 'Total Km') }}
                </th>
                <th class="border border-slate-300 px-2.5 py-1 text-center font-semibold w-[105px]">
                  {{ bi('Giờ tăng ca', '残業時間', 'Overtime') }}
                </th>
                <th class="border border-slate-300 px-2.5 py-1 text-right font-semibold w-[145px]">
                  {{ bi('Cầu phà / ACV / VETC', '通行・空港・ETC', 'Tolls / ACV / VETC') }}
                </th>
                <th class="border border-slate-300 px-2.5 py-1 text-center font-semibold w-[110px]">
                  {{ bi('Chế độ xem', '表示状態', 'Filter') }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="sub in subAccountSummaries"
                :key="sub.account_id"
                class="cursor-pointer transition"
                :class="selectedSubAccountId === sub.account_id
                  ? 'bg-slate-900 text-white font-semibold'
                  : 'bg-white text-slate-800 hover:bg-slate-50'"
                :data-testid="`row_sub_acc_${sub.account_id}`"
                @click="emit('changeSubAccount', selectedSubAccountId === sub.account_id ? 'ALL' : sub.account_id)"
              >
                <td class="border border-slate-300 px-2.5 py-1">
                  <span>{{ sub.full_name }}</span>
                  <span
                    class="ml-1.5 text-[11px]"
                    :class="selectedSubAccountId === sub.account_id ? 'text-slate-300' : 'text-slate-500'"
                  >
                    ({{ sub.role }}{{ sub.dept_vi ? ` · ${sub.dept_vi}` : '' }})
                  </span>
                </td>
                <td class="border border-slate-300 px-2 py-1 text-center tabular-nums">
                  {{ sub.active_days }}
                </td>
                <td class="border border-slate-300 px-2 py-1 text-center tabular-nums">
                  {{ sub.leg_count }}
                </td>
                <td class="border border-slate-300 px-2.5 py-1 text-right tabular-nums">
                  {{ fmtNum(sub.total_km) }} km
                </td>
                <td class="border border-slate-300 px-2.5 py-1 text-center tabular-nums">
                  {{ sub.overtime_hours > 0 ? `${sub.overtime_hours.toFixed(2)}h (${sub.overtime_hms})` : '0h' }}
                </td>
                <td class="border border-slate-300 px-2.5 py-1 text-right tabular-nums">
                  {{ fmtNum(sub.toll_parking_acv_vetc_vnd) }} VND
                </td>
                <td class="border border-slate-300 px-2.5 py-1 text-center text-[11px]">
                  {{ selectedSubAccountId === sub.account_id
                    ? bi('Đang lọc xem', '表示中', 'Active')
                    : bi('Bấm để lọc', '選択', 'Select') }}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>

      <!-- Monochrome Summary Strip: Customer Rules vs Driver Operational Summary -->
      <div
        v-if="statement && viewMode === 'customer'"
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

      <div
        v-else-if="statement && viewMode === 'driver'"
        class="mt-2.5 pt-2 border-t border-slate-200 flex flex-wrap items-center justify-between gap-2 text-[12px] text-slate-700"
        data-testid="strip_driver_control_summary"
      >
        <div>
          <span class="font-semibold text-slate-900">{{ bi('Lái xe:', '運転手:', 'Driver:') }}</span>
          {{ statement.terms.driver_name }} ({{ statement.terms.driver_id }})
          <span class="mx-2 text-slate-300">|</span>
          <span class="font-semibold text-slate-900">{{ bi('Phương tiện:', '車両:', 'Vehicle:') }}</span>
          {{ statement.terms.vehicle_model }} {{ statement.terms.plate_no }}
          <span class="mx-2 text-slate-300">|</span>
          <span class="font-semibold text-slate-900">{{ bi('Khung giờ chuẩn:', '基準時間:', 'Std Hours:') }}</span>
          {{ statement.terms.weekday_start_time }}–{{ statement.terms.weekday_end_time }}
        </div>
        <div class="font-semibold text-slate-900" data-testid="kpi_driver_activity_totals">
          {{ statement.calculation.active_working_days }} {{ bi('ngày chạy', '稼働日', 'days') }}
          · {{ fmtNum(statement.calculation.total_actual_km) }} km
          · OT {{ statement.calculation.total_overtime_hours.toFixed(2) }}h ({{ statement.calculation.total_overtime_hms }})
          · {{ bi('Cầu phà/ACV/VETC:', '通行料計:', 'Tolls:') }}
          {{ fmtNum(statement.calculation.bridge_parking_acv_reimburse_vnd + statement.calculation.total_vetc_ex_vat_vnd) }} VND
        </div>
      </div>

      <!-- Contextual Recent Daily Working Reports Quick-Jump Strip -->
      <div
        v-if="filteredRecentReports.length"
        class="mt-2.5 pt-2 border-t border-slate-200 flex flex-wrap items-center gap-1.5 text-[11.5px]"
        data-testid="strip_recent_driver_reports"
      >
        <span class="font-semibold text-slate-700 mr-1">
          {{ bi('Phiếu ngày gần đây:', '最新の日報:', 'Recent Daily Sheets:') }}
        </span>
        <button
          v-for="rep in filteredRecentReports.slice(0, 6)"
          :key="rep.report_id"
          type="button"
          class="px-2 py-1 rounded border text-left transition cursor-pointer"
          :class="isRecentActive(rep)
            ? 'bg-slate-900 border-slate-900 text-white font-semibold'
            : 'bg-white border-slate-300 hover:bg-slate-50 text-slate-800'"
          :data-testid="`pill_recent_dwr_${rep.report_date}_${rep.plate_no}`"
          @click="emit('jumpRecent', rep)"
        >
          {{ rep.report_date }} · {{ viewMode === 'driver' && rep.driver_name ? `${rep.driver_name} · ` : '' }}{{ rep.plate_no }}
          ({{ rep.leg_count }} {{ bi('chặng', '区間', 'legs') }} · {{ rep.distance_km }} km)
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { Building2, RefreshCw, UserCheck } from 'lucide-vue-next'
import NoriMonthPicker from '~/components/nori/NoriMonthPicker.vue'
import { useNori } from '~/composables/useNori'
import type {
  BillingContractBriefDto,
  BillingCustomerOptionDto,
  BillingDriverOptionDto,
  BillingDriverVehicleOptionDto,
  BillingStatementBundleDto,
  BillingSubAccountOptionDto,
  BillingViewMode,
  RecentDriverReportSummaryDto,
  SubAccountUsageSummaryDto
} from '~/types/billingReports'

const props = defineProps<{
  viewMode: BillingViewMode
  customers: BillingCustomerOptionDto[]
  drivers: BillingDriverOptionDto[]
  selectedCustomerId: string
  selectedSubAccountId: string
  selectedContractId: string
  selectedDriverId: string
  selectedDriverVehicleId: string
  billingMonth: string
  selectedDailyDateIso: string
  activeDocTab: 'payment_request' | 'car_activity' | 'daily_working'
  statement: BillingStatementBundleDto | null
  recentReports: RecentDriverReportSummaryDto[]
  loading: boolean
}>()

const emit = defineEmits<{
  switchViewMode: [mode: BillingViewMode]
  changeCustomer: [customerId: string]
  changeSubAccount: [subAccountId: string]
  changeContract: [contractId: string]
  changeDriver: [driverId: string]
  changeDriverVehicle: [vehicleId: string]
  changeMonth: [month: string]
  reload: []
  jumpRecent: [rep: RecentDriverReportSummaryDto]
}>()

const { bi } = useNori()

const activeCustomer = computed<BillingCustomerOptionDto | undefined>(() =>
  props.customers.find(c => c.customer_id === props.selectedCustomerId)
)

const activeCustomerContracts = computed<BillingContractBriefDto[]>(() =>
  activeCustomer.value?.contracts || []
)

const activeCustomerSubAccounts = computed<BillingSubAccountOptionDto[]>(() =>
  activeCustomer.value?.sub_accounts || []
)

const activeDriver = computed<BillingDriverOptionDto | undefined>(() =>
  props.drivers.find(d => d.driver_id === props.selectedDriverId)
)

const activeDriverVehicles = computed<BillingDriverVehicleOptionDto[]>(() =>
  activeDriver.value?.vehicles || []
)

const subAccountSummaries = computed<SubAccountUsageSummaryDto[]>(() =>
  props.statement?.sub_account_summaries || []
)

const filteredRecentReports = computed<RecentDriverReportSummaryDto[]>(() => {
  if (props.viewMode === 'driver' && props.selectedDriverId) {
    const exact = props.recentReports.filter(r => r.driver_id === props.selectedDriverId)
    if (exact.length > 0) return exact
  }
  return props.recentReports
})

function subSummaryLabel(accountId: string): string {
  const s = subAccountSummaries.value.find(x => x.account_id === accountId)
  if (!s || (s.leg_count === 0 && s.total_km === 0)) return ''
  return ` · ${s.leg_count} chặng · ${fmtNum(s.total_km)} km`
}

function isRecentActive(rep: RecentDriverReportSummaryDto): boolean {
  if (props.activeDocTab !== 'daily_working' || props.selectedDailyDateIso !== rep.report_date) {
    return false
  }
  if (props.viewMode === 'driver') {
    return !rep.driver_id || rep.driver_id === props.selectedDriverId
  }
  return rep.contract_id === props.selectedContractId || rep.customer_profile_id === props.selectedCustomerId
}

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}
</script>
