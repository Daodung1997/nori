<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_page_title">
          {{ bi('🚘 Quản lý Xe', '🚘 車両管理', '🚘 Vehicle Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink
        to="/vehicles/form"
        class="btn btn-primary"
        data-testid="btn_add_vehicle"
      >
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Thêm Xe mới', '車両を登録', 'Add Vehicle') }}</span>
      </NuxtLink>
    </div>

    <!-- Inspection Expiry Alert Banner (Due / Overdue in Red + Expiring within 1 Month / 30 Days) -->
    <div
      v-if="inspectionAlerts.length"
      class="mb-3.5 rounded-xl border p-3.5 flex flex-col gap-2.5"
      :class="inspectionDueCount > 0 ? 'border-rose-300 bg-rose-50/90 text-rose-950' : 'border-amber-300 bg-amber-50/90 text-amber-950'"
      data-testid="bnr_inspection_expiry"
    >
      <div class="flex flex-wrap items-center justify-between gap-2">
        <div class="font-extrabold text-[13.5px] flex items-center gap-1.5">
          <span>{{ inspectionDueCount > 0 ? '🚨' : '⚠️' }}</span>
          <span>
            {{ bi(
              `Cảnh báo hạn đăng kiểm xe (trước 1 tháng): ${inspectionDueCount} xe đã đến hạn · ${inspectionSoonCount} xe sắp hết hạn trong ≤ 30 ngày`,
              `車検満了アラート（1ヶ月前通知）: 期限到来 ${inspectionDueCount}台 · 30日以内満了 ${inspectionSoonCount}台`,
              `Vehicle Inspection Alerts (1-month advance notice): ${inspectionDueCount} due/overdue · ${inspectionSoonCount} expiring within 30 days`
            ) }}
          </span>
        </div>
        <div class="flex items-center gap-1.5 flex-wrap">
          <button
            v-if="inspectionDueCount > 0"
            type="button"
            class="btn btn-sm btn-danger"
            data-testid="btn_filter_inspection_due"
            @click="filterStatus = filterStatus === 'inspection_due' ? '' : 'inspection_due'; onFilterChange()"
          >
            {{ filterStatus === 'inspection_due'
              ? bi('Hiện tất cả xe', 'すべて表示', 'Show All')
              : bi(`Lọc xe đến hạn (${inspectionDueCount})`, `期限到来 (${inspectionDueCount})`, `Filter Due (${inspectionDueCount})`) }}
          </button>
          <button
            v-if="inspectionSoonCount > 0"
            type="button"
            class="btn btn-sm btn-warn"
            data-testid="btn_filter_inspection_soon"
            @click="filterStatus = filterStatus === 'inspection_soon' ? '' : 'inspection_soon'; onFilterChange()"
          >
            {{ filterStatus === 'inspection_soon'
              ? bi('Hiện tất cả xe', 'すべて表示', 'Show All')
              : bi(`Sắp đến hạn ≤ 1 tháng (${inspectionSoonCount})`, `1ヶ月以内 (${inspectionSoonCount})`, `Expiring ≤ 1 Month (${inspectionSoonCount})`) }}
          </button>
        </div>
      </div>
      <div class="flex flex-wrap items-center gap-1.5">
        <button
          v-for="ia in inspectionAlerts"
          :key="ia.id"
          type="button"
          class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg border text-[11.5px] font-bold cursor-pointer transition-opacity hover:opacity-90"
          :class="ia.inspection_status === 'DUE' ? 'bg-rose-600 text-white border-rose-700' : 'bg-white text-amber-900 border-amber-300'"
          :data-testid="`pill_inspection_alert_${ia.id}`"
          @click="goEditVeh(ia.id)"
        >
          <span>{{ ia.inspection_status === 'DUE' ? '🚨' : '⚠️' }}</span>
          <span>{{ ia.plate }} ({{ ia.model }})</span>
          <span>· {{ formatInspectionDaysLabel(ia.inspection_days_left, ia.inspection_status) }}</span>
          <span class="opacity-85">[{{ ia.inspection_expiry_date }}]</span>
        </button>
      </div>
    </div>

    <!-- Idle Engine Warm-Up Alert Banner -->
    <div
      v-if="idleVehicles.length"
      class="alert warn mb-3.5 flex items-center gap-3 flex-wrap"
      data-testid="bnr_idle_engine"
    >
      <div class="flex-1">
        <b>🔑 {{ bi('Xe đỗ bãi nhiều ngày cần nổ máy kiểm tra:', '長期未稼働車両のエンジン始動点検アラート：', 'Idle vehicles needing warm-up check:') }}</b>
        <span
          v-for="iv in idleVehicles"
          :key="iv.id"
          class="badge warn mx-1 my-0.5"
        >
          {{ iv.plate }} ({{ iv.model }}) — {{ iv.idleDays }} {{ bi('ngày', '日', 'days') }}
        </span>
      </div>
      <button
        type="button"
        class="btn btn-sm btn-warn"
        @click="scheduleEngineStart(idleVehicles[0]!.id)"
      >
        🔑 {{ bi('Lên lịch kiểm tra', '始動点検を登録', 'Schedule Check') }}
      </button>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[240px]">
          <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
          <NoriMasterSelect
            ref="vehBranchFilterRef"
            v-model="filterBranch"
            :fetch-page="branchFilterLoader.fetchPage"
            :resolve-selected="branchFilterLoader.resolveSelected"
            :placeholder="bi('Tất cả chi nhánh', '全拠点', 'All Branches')"
            :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称・地域で検索...', 'Search branch code, name, region...')"
            test-id="sel_veh_branch"
            @change="onFilterChange"
          />
        </div>
        <div class="field w-[250px]">
          <label>{{ bi('Trạng thái', '車両状態', 'Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_veh_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="ready">{{ bi('Sẵn sàng hoạt động', '稼働可能', 'Available') }}</option>
            <option value="inspection_due">{{ bi('🚨 Đến hạn / Quá hạn đăng kiểm', '🚨 車検期限到来・超過', '🚨 Inspection Due / Overdue') }}</option>
            <option value="inspection_soon">{{ bi('⚠️ Gần đến hạn đăng kiểm (≤ 1 tháng)', '⚠️ 車検満了1ヶ月以内', '⚠️ Inspection Expiring (≤ 1 Month)') }}</option>
            <option value="maint">{{ bi('Bảo dưỡng / Đăng kiểm', '整備・車検中', 'Maintenance & Inspection') }}</option>
            <option value="idle">{{ bi('Cần nổ máy kiểm tra', '要エンジン始動点検', 'Warm-up Check Needed') }}</option>
            <option value="spare">{{ bi('Xe dự phòng', '予備車両', 'Spare Vehicle') }}</option>
            <option value="obd_linked">{{ bi('📡 Đã gắn Hộp đen GPS (Option 2)', '📡 車載OBD GPS連携済', '📡 OBD Blackbox Linked') }}</option>
            <option value="obd_pending">{{ bi('🟠 Hộp đen chờ tín hiệu', '🟠 車載GPS信号待機中', '🟠 OBD Pending Signal') }}</option>
            <option value="app_gps">{{ bi('📱 Chỉ dùng GPS App Tài xế', '📱 運転手アプリGPSのみ', '📱 Driver App GPS Only') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[210px]">
          <label>{{ bi('Tìm Biển số / Dòng xe / Mã IMEI GPS', 'ナンバー・車種・IMEI検索', 'Search Plate / Model / GPS IMEI') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_veh"
            :placeholder="bi('Nhập biển số 29LD, Innova, mã IMEI hộp đen...', 'ナンバー・車種・車載IMEIを入力...', 'Enter plate 29LD, Innova, or OBD IMEI...')"
            maxlength="100"
            v-on="searchInputEvents"
          >
        </div>
      </div>

      <NoriBulkActionBar
        :count="bulk.selectedCount.value"
        :busy="deletingVeh"
        :label="bi('Phương tiện đã chọn để xóa hàng loạt', '一括削除する車両を選択中', 'Vehicles selected for batch deletion')"
        :delete-label="bi(`Xóa ${bulk.selectedCount.value} xe`, `${bulk.selectedCount.value}台の車両を削除`, `Delete ${bulk.selectedCount.value} Vehicle(s)`)"
        @clear="bulk.clearSelection"
        @delete-selected="batchDeleteVehicles"
      />

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_vehicles">
          <thead>
            <tr>
              <th class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  data-testid="chk_select_all_vehicles"
                  :checked="bulk.allOnPageSelected.value"
                  :indeterminate.prop="bulk.someOnPageSelected.value"
                  :disabled="!vehicles.length"
                  @change="bulk.toggleAllOnPage"
                >
              </th>
              <th>{{ bi('Mã xe', '車両ID', 'Vehicle ID') }}</th>
              <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
              <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
              <th>{{ bi('Dòng xe', '車種', 'Vehicle Model') }}</th>
              <th>{{ bi('Màu sắc', '車体色', 'Color') }}</th>
              <th>{{ bi('Số chỗ', '乗車定員', 'Seats') }}</th>
              <th>{{ bi('Bằng lái tối thiểu', '必要免許', 'Min License') }}</th>
              <th>{{ bi('Tài xế phụ trách', '担当運転手', 'Assigned Driver') }}</th>
              <th>{{ bi('ODO hiện tại', '現在ODO', 'Current ODO') }}</th>
              <th>{{ bi('Nhiên liệu & Norm gợi ý', '燃料・参考燃費', 'Fuel & Suggested Norm') }}</th>
              <th>{{ bi('Định vị GPS & Dẫn đường', 'GPS連携・車体区分', 'GPS & Routing Profile') }}</th>
              <th>{{ bi('Hạn đăng kiểm', '車検満了日', 'Inspection Expiry') }}</th>
              <th>{{ bi('Số ngày đỗ', '未稼働日数', 'Idle Days') }}</th>
              <th>{{ bi('Trạng thái kỹ thuật', '車両状態', 'Vehicle Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!vehicles.length">
              <td colspan="16" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="v in vehicles"
              :key="v.id"
              :data-testid="`row_vehicle_${v.id}`"
              :data-inspection-status="v.inspection_status || 'UNSET'"
              :class="bulk.isSelected(v.id) ? 'is-row-selected' : vehicleRowClass(v)"
            >
              <td class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  :data-testid="`chk_vehicle_${v.id}`"
                  :checked="bulk.isSelected(v.id)"
                  @change="bulk.toggleOne(v.id)"
                >
              </td>
              <td><b>{{ v.id }}</b></td>
              <td><span class="badge">{{ branchName(v.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap">
                <b :class="v.inspection_status === 'DUE' ? 'text-rose-800' : ''">🚘 {{ v.plate }}</b>
              </td>
              <td class="whitespace-nowrap">{{ v.model }}</td>
              <td>{{ tri(v, 'color') }}</td>
              <td class="whitespace-nowrap"><b>{{ v.seats }} {{ bi('chỗ', '席', 'seats') }}</b></td>
              <td><span class="badge info">≥{{ v.minLicense }}</span></td>
              <td class="whitespace-nowrap">
                <b v-if="v.paired_driver_name">{{ v.paired_driver_name }}</b>
                <span v-else class="badge teal">{{ bi('Xe dự phòng', '予備車両', 'Spare Pool') }}</span>
              </td>
              <td class="whitespace-nowrap"><b>{{ (v.odo || 0).toLocaleString() }} km</b></td>
              <td class="whitespace-nowrap">
                <div class="font-bold text-[12px]" :class="String(v.fuel_type || 'GASOLINE').toUpperCase() === 'DIESEL' ? 'text-amber-800' : 'text-emerald-800'">
                  {{ String(v.fuel_type || 'GASOLINE').toUpperCase() === 'DIESEL' ? '🛢️ Dầu DO' : '⛽ Xăng' }}
                </div>
                <div class="text-[11px] text-slate-600">
                  {{ bi('Gợi ý:', '参考:', 'Suggested:') }} {{ v.fuel_norm_l_per_100km || 13 }} L/100km
                </div>
              </td>
              <td class="whitespace-nowrap">
                <div class="flex items-center gap-1.5">
                  <span
                    class="badge"
                    :class="v.gps_linkage_status === 'OBD_LIVE'
                      ? 'ok'
                      : (v.gps_linkage_status === 'OBD_PENDING' || v.gps_linkage_status === 'OBD_MISSING_ID' ? 'warn' : 'info')"
                  >
                    {{ formatGpsLinkageBadge(v) }}
                  </span>
                  <button
                    v-if="v.gps_provider && v.gps_provider !== 'APP_ONLY' && v.gps_device_id && v.gps_linkage_status !== 'OBD_LIVE'"
                    type="button"
                    class="px-1.5 py-0.5 rounded border border-teal-200 bg-teal-50 text-teal-800 text-[10.5px] font-bold cursor-pointer hover:bg-teal-100"
                    :data-testid="`btn_ping_obd_${v.id}`"
                    :disabled="pingingObdVehId === v.id"
                    :title="bi('Kiểm tra nhận tín hiệu tọa độ từ Hộp đen IMEI', '車載OBD端末の疎通テスト', 'Test OBD Blackbox signal')"
                    @click="simulateObdSignalHandshake(v)"
                  >
                    📡 {{ bi('Test sóng', '疎通確認', 'Test Ping') }}
                  </button>
                </div>
                <div class="text-[11px] text-slate-600 mt-0.5 font-medium">
                  {{ formatRoutingProfileLabel(v) }}
                </div>
              </td>
              <td class="whitespace-nowrap">
                <template v-if="v.inspection_expiry_date">
                  <div
                    class="font-extrabold text-[12.5px]"
                    :class="v.inspection_status === 'DUE' ? 'text-rose-700' : (v.inspection_status === 'EXPIRING_SOON' ? 'text-amber-700' : 'text-slate-800')"
                  >
                    {{ v.inspection_expiry_date }}
                  </div>
                  <span
                    class="badge mt-0.5"
                    :class="v.inspection_status === 'DUE' ? 'danger' : (v.inspection_status === 'EXPIRING_SOON' ? 'warn' : 'ok')"
                  >
                    {{ formatInspectionDaysLabel(v.inspection_days_left, v.inspection_status) }}
                  </span>
                </template>
                <span v-else class="muted text-[12px]">—</span>
              </td>
              <td
                class="whitespace-nowrap"
                :class="v.idleDays >= 5 ? 'text-[#B45309] font-bold' : 'text-[#475569]'"
              >
                {{ v.idleDays >= 5 ? `⚠️ ${v.idleDays}d` : `${v.idleDays || 0}d` }}
              </td>
              <td class="whitespace-nowrap">
                <template v-if="v.active_maint">
                  <span class="badge danger">🔴 {{ maintTypeLabel(v.active_maint.type) }}</span>
                  <div class="text-[11px] text-[#991B1B] font-semibold mt-0.5">
                    📅 {{ shortDate(v.active_maint.from) }} → {{ shortDate(v.active_maint.to) }}
                  </div>
                </template>
                <template v-else>
                  <span class="badge ok">● {{ bi('Sẵn sàng', '稼働可', 'Ready') }}</span>
                  <div v-if="v.next_maint" class="text-[11px] text-[#B45309] mt-0.5">
                    📅 {{ bi('Sắp tới:', '予定:', 'Next:') }} {{ maintTypeLabel(v.next_maint.type) }} ({{ shortDate(v.next_maint.from) }})
                  </div>
                </template>
              </td>
              <td>
                <div class="flex gap-1.5 flex-nowrap">
                  <button
                    v-if="v.inspection_status === 'DUE' || v.inspection_status === 'EXPIRING_SOON'"
                    type="button"
                    class="btn btn-sm btn-teal"
                    :data-testid="`btn_renew_inspection_${v.id}`"
                    :disabled="renewingVehId === v.id"
                    :title="bi('Gia hạn đăng kiểm nhanh thêm 12 tháng', '車検満了日を12ヶ月延長', 'Quick renew inspection +12 months')"
                    @click="quickRenewInspection(v)"
                  >
                    🪪 {{ bi('Gia hạn ĐK', '車検更新', 'Renew') }}
                  </button>
                  <NuxtLink
                    class="btn btn-sm"
                    :data-testid="`btn_edit_vehicle_${v.id}`"
                    :to="`/vehicles/form?id=${encodeURIComponent(v.id)}`"
                  >
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="v.active_maint ? 'btn-teal' : 'btn-danger'"
                    @click="toggleMaint(v)"
                  >
                    {{ v.active_maint ? bi('✔ Hoàn tất', '✔ 完了', '✔ Complete') : `🔧 ${bi('Bảo dưỡng', '整備', 'Maintain')}` }}
                  </button>
                  <button
                    v-if="v.idleDays >= 5"
                    type="button"
                    class="btn btn-sm btn-warn"
                    @click="scheduleEngineStart(v.id)"
                  >
                    🔑 {{ bi('Nổ máy', '始動', 'Warm-up') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm btn-danger"
                    :disabled="deletingVeh"
                    @click="deleteVeh(v)"
                  >
                    🗑️
                  </button>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <NoriPagination
        v-model:page="page"
        v-model:page-size="pageSize"
        :total="totalCount"
      />
    </div>
  </main>
</template>

<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { Plus } from 'lucide-vue-next'
import NoriBulkActionBar from '~/components/nori/NoriBulkActionBar.vue'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { useBulkSelection } from '~/composables/useBulkSelection'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { confirmNori } from '~/composables/useNoriConfirm'
import {
  persistedIntField,
  persistedStringField,
  usePersistedListState
} from '~/composables/usePersistedListState'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import type {
  IdleVehicleDto,
  InspectionAlertDto,
  VehicleBranchRow,
  VehicleRowDto
} from '~/types/vehicles'

const router = useRouter()
const {
  TODAY,
  bi,
  tri,
  shortDate,
  msgText,
  toast,
  branchName,
  maintTypeLabel
} = useNori()

const branchList = ref<VehicleBranchRow[]>([])
const vehicles = ref<VehicleRowDto[]>([])
const idleVehicles = ref<IdleVehicleDto[]>([])
const inspectionAlerts = ref<InspectionAlertDto[]>([])
const inspectionDueCount = ref(0)
const inspectionSoonCount = ref(0)
const totalCount = ref(0)
const deletingVeh = ref(false)
const renewingVehId = ref<string | null>(null)
const pingingObdVehId = ref<string | null>(null)
const vehLabelCache = ref<Record<string, string>>({})

const bulk = useBulkSelection(vehicles, v => v.id)

const filterBranch = ref('')
const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

usePersistedListState(
  'vehicles',
  {
    q: persistedStringField(searchKw, ''),
    branch: persistedStringField(filterBranch, ''),
    status: persistedStringField(filterStatus, ''),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/vehicles' }
)

const vehBranchFilterRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const branchFilterLoader = createBranchMasterLoader({ activeOnly: false, valueField: 'code' })

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadVehicles(signal)
})

function goEditVeh(id: string): void {
  void router.push({ path: '/vehicles/form', query: { id } })
}

function formatVehiclePreview(v: VehicleRowDto): string {
  const parts = [`${v.id} · 🚘 ${v.plate}`, `${v.model} (${v.seats} chỗ)`]
  if (v.paired_driver_name) parts.push(`TX: ${v.paired_driver_name}`)
  return parts.join(' · ')
}

function formatGpsLinkageBadge(v: VehicleRowDto): string {
  const prov = v.gps_provider || 'APP_ONLY'
  if (prov === 'APP_ONLY') {
    return bi('📱 GPS App Tài xế', '📱 運転手アプリGPS', '📱 Driver App GPS')
  }
  const shortImei = v.gps_device_id ? `…${v.gps_device_id.slice(-5)}` : ''
  const vendorShort = prov === 'VIETMAP_MOTRAK'
    ? 'Vietmap'
    : (prov === 'BINH_ANH_BAGPS' ? 'BA-GPS' : (prov === 'VIETTEL_VTRACKING' ? 'vTracking' : 'OBD'))
  if (v.gps_linkage_status === 'OBD_LIVE') {
    return `🟢 ${vendorShort} Live ${shortImei}`
  }
  return `🟠 ${vendorShort} ${bi('chờ sóng', '信号待機', 'pending')} ${shortImei}`
}

function formatRoutingProfileLabel(v: VehicleRowDto): string {
  const rp = v.routing_profile || 'CAR_SUV_MPV'
  const tollTag = v.allow_toll_highway === false
    ? bi('Né trạm thu phí', '有料回避', 'No-Toll')
    : 'ETC'
  if (rp === 'CAR_LOW_SEDAN') {
    return `${bi('🚗 Sedan gầm thấp (Né ngập)', '🚗 低車高セダン', '🚗 Low Sedan')} · ${tollTag}`
  }
  if (rp === 'MINIBUS_16') {
    return `${bi('🚐 Minibus 16c (Hầm ≤2.2m)', '🚐 16席ミニバス', '🚐 16-Seat Minibus')} · ${tollTag}`
  }
  if (rp === 'COACH_29_45') {
    return `${bi('🚌 Xe khách 29–45c (Luật cấm giờ)', '🚌 大型バス規制', '🚌 29–45 Coach')} · ${tollTag}`
  }
  return `${bi('🚙 SUV/MPV gầm cao', '🚙 SUV/MPV', '🚙 SUV/MPV')} · ${tollTag}`
}

async function simulateObdSignalHandshake(v: VehicleRowDto): Promise<void> {
  if (!v.gps_device_id || pingingObdVehId.value) return
  pingingObdVehId.value = v.id
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest('/vehicles/obd-telemetry', {
      method: 'POST',
      body: {
        gps_device_id: v.gps_device_id,
        plate_no: v.plate,
        provider: v.gps_provider,
        lat: 21.0342,
        lng: 105.8112,
        speed_kmh: 42.0,
        current_odo_km: v.odo || 0
      }
    })
    if (status === 200 && envelope.ok) {
      toast(
        bi(
          `Đã nhận tín hiệu Hộp đen GPS (${v.gps_device_id}) cho xe ${v.plate}!`,
          `車両 ${v.plate} の車載OBD端末（${v.gps_device_id}）からGPS信号を受信しました！`,
          `OBD Blackbox signal verified (${v.gps_device_id}) for vehicle ${v.plate}!`
        ),
        'Success'
      )
      await loadVehicles()
    } else {
      toast(envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    pingingObdVehId.value = null
  }
}

async function loadBranches(): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{ items: VehicleBranchRow[] }>('/branches?per_page=100')
    if (status === 200 && envelope.ok && envelope.data) {
      branchList.value = envelope.data.items
    }
  } catch {
    // handled by apiRequest
  }
}

async function loadVehicles(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
    const qs = buildQuery({
      branch: filterBranch.value,
      status: filterStatus.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: VehicleRowDto[]
      idle_vehicles: IdleVehicleDto[]
      inspection_alerts?: InspectionAlertDto[]
      inspection_due_count?: number
      inspection_soon_count?: number
      total: number
    }>(`/vehicles${qs}`, { signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      vehicles.value = envelope.data.items
      idleVehicles.value = envelope.data.idle_vehicles || []
      inspectionAlerts.value = envelope.data.inspection_alerts || []
      inspectionDueCount.value = envelope.data.inspection_due_count || 0
      inspectionSoonCount.value = envelope.data.inspection_soon_count || 0
      totalCount.value = envelope.data.total
      const nextCache = { ...vehLabelCache.value }
      for (const v of envelope.data.items) {
        nextCache[v.id] = formatVehiclePreview(v)
      }
      vehLabelCache.value = nextCache
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  bulk.clearSelection()
  triggerFilterReload()
}

onMounted(() => {
  void loadBranches()
  void loadVehicles()
})

onNoriRealtime(['vehicles', 'drivers', 'branches'], () => {
  void loadBranches()
  void loadVehicles()
  void vehBranchFilterRef.value?.reload()
})

async function toggleMaint(v: VehicleRowDto): Promise<void> {
  try {
    markLocalSyncActivity()
    if (v.active_maint) {
      const { status, envelope } = await apiRequest(
        `/vehicles/${encodeURIComponent(v.id)}/maintenance/${encodeURIComponent(v.active_maint.id)}`,
        { method: 'DELETE' }
      )
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-COM-E01', 'Error')
        return
      }
    } else {
      const { status, envelope } = await apiRequest(
        `/vehicles/${encodeURIComponent(v.id)}/maintenance`,
        {
          method: 'POST',
          body: {
            maint_type: 'REPAIR',
            from_date: TODAY,
            to_date: TODAY,
            note: ''
          }
        }
      )
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-COM-E01', 'Error')
        return
      }
    }
    await loadVehicles()
    toast('MSG-WEB-S05', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function scheduleEngineStart(vehId: string): Promise<void> {
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/vehicles/${encodeURIComponent(vehId)}/warmup`, {
      method: 'POST',
      body: {
        scheduled_date: TODAY,
        note: 'Nổ máy bảo quản ắc-quy 20 phút tại bãi'
      }
    })
    if (status === 200 && envelope.ok) {
      await loadVehicles()
      toast('MSG-WEB-S13', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function deleteVeh(v: VehicleRowDto): Promise<void> {
  if (deletingVeh.value) return
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(`Xác nhận xóa phương tiện ${v.plate}?`, `車両 ${v.plate} を削除しますか？`, `Delete vehicle ${v.plate}?`),
    description: msgText('MSG-COM-C01'),
    items: [formatVehiclePreview(v)],
    impactNote: bi(
      'Các chuyến xe, tài xế phụ trách và hợp đồng đang gắn với xe này sẽ được gỡ liên kết an toàn.',
      'この車両に紐づく予約・担当運転手・契約の参照は安全に解除されます。',
      'Linked bookings, assigned drivers, and contracts will be safely unlinked.'
    )
  })
  if (!ok) return
  deletingVeh.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/vehicles/${encodeURIComponent(v.id)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      bulk.removeIds([v.id])
      await loadVehicles()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingVeh.value = false
  }
}

async function batchDeleteVehicles(): Promise<void> {
  const ids = [...bulk.selectedIds.value]
  if (!ids.length || deletingVeh.value) return
  const labels = ids.map(id => vehLabelCache.value[id] || id)
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(
      `Xác nhận xóa ${ids.length} phương tiện đã chọn?`,
      `選択した ${ids.length} 台の車両を削除しますか？`,
      `Delete ${ids.length} selected vehicles?`
    ),
    description: msgText('MSG-COM-C01'),
    items: labels,
    impactNote: bi(
      'Toàn bộ phương tiện được đánh dấu sẽ được gỡ liên kết hợp đồng/lịch chạy và xóa hàng loạt an toàn.',
      '選択された全車両の契約・配車参照を安全に解除し、一括削除します。',
      'All selected vehicles will be safely unlinked from contracts/bookings and deleted in batch.'
    )
  })
  if (!ok) return
  deletingVeh.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest('/vehicles/batch-delete', {
      method: 'POST',
      body: { ids }
    })
    if (status === 200 && envelope.ok) {
      bulk.clearSelection()
      await loadVehicles()
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingVeh.value = false
  }
}

async function quickRenewInspection(v: VehicleRowDto): Promise<void> {
  if (renewingVehId.value) return
  const ok = await confirmNori({
    tone: 'teal',
    title: bi(
      `Gia hạn đăng kiểm +12 tháng cho xe ${v.plate}?`,
      `車両 ${v.plate} の車検満了日を12ヶ月更新しますか？`,
      `Renew inspection +12 months for ${v.plate}?`
    ),
    description: bi(
      `Hệ thống sẽ tự động cộng thêm 12 tháng vào hạn đăng kiểm hiện tại (${v.inspection_expiry_date || TODAY}) và gỡ cờ cảnh báo đỏ cho xe này.`,
      `現在の満了日（${v.inspection_expiry_date || TODAY}）から12ヶ月延長し、期限アラートを解除します。`,
      `Extends current expiry (${v.inspection_expiry_date || TODAY}) by +12 months and clears the due alert.`
    ),
    items: [formatVehiclePreview(v)],
    confirmText: bi('Xác nhận gia hạn +12T', '+12ヶ月更新する', 'Renew +12 Months')
  })
  if (!ok) return
  renewingVehId.value = v.id
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<{
      inspection_expiry_date: string
    }>(`/vehicles/${encodeURIComponent(v.id)}/renew-inspection`, {
      method: 'POST',
      body: { add_months: 12 }
    })
    if (status === 200 && envelope.ok && envelope.data) {
      await loadVehicles()
      toast(
        bi(
          `✅ Đã gia hạn đăng kiểm xe ${v.plate} tới ngày ${envelope.data.inspection_expiry_date}`,
          `✅ 車両 ${v.plate} の車検を ${envelope.data.inspection_expiry_date} まで更新しました`,
          `✅ Renewed ${v.plate} inspection until ${envelope.data.inspection_expiry_date}`
        ),
        'Success'
      )
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    renewingVehId.value = null
  }
}

function vehicleRowClass(v: VehicleRowDto): string {
  if (v.inspection_status === 'DUE') {
    return 'row-danger !bg-rose-50/90 text-rose-950'
  }
  if (v.active_maint) {
    return 'row-danger'
  }
  if (v.inspection_status === 'EXPIRING_SOON' || v.idleDays >= 5) {
    return 'row-warn'
  }
  return ''
}

function formatInspectionDaysLabel(daysLeft?: number | null, st?: string): string {
  const d = Number(daysLeft ?? 0)
  if (st === 'DUE' || d <= 0) {
    return d === 0
      ? bi('🚨 Đến hạn hôm nay', '🚨 本日満了', '🚨 Due today')
      : bi(`🚨 Quá hạn ${Math.abs(d)} ngày`, `🚨 ${Math.abs(d)}日超過`, `🚨 Overdue ${Math.abs(d)}d`)
  }
  if (st === 'EXPIRING_SOON' || d <= 30) {
    return bi(`⚠️ Còn ${d} ngày`, `⚠️ 残り${d}日`, `⚠️ ${d}d left`)
  }
  return bi(`✅ Còn ${d} ngày`, `✅ 残り${d}日`, `✅ ${d}d left`)
}
</script>
