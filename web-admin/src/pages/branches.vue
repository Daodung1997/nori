<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_branch_title">
          {{ bi('🗺️ Quản lý Chi nhánh / Đội xe', '🗺️ 拠点・チーム管理', '🗺️ Branch & Fleet Team Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <button type="button" class="btn btn-primary" data-testid="btn_add_branch" @click="openBr(null)">
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Thêm Chi nhánh', '拠点を追加', 'Add Branch') }}</span>
      </button>
    </div>

    <div class="nr-stat-grid cols-3" data-testid="grid_branch_kpis">
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-primary clickable"
        :class="{ 'is-active': filterStatus === '' }"
        @click="quickFilterBranchStatus('')"
        @keydown.enter.prevent="quickFilterBranchStatus('')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Tổng số chi nhánh', '総拠点数', 'Total Branches') }}</div>
          <span class="nr-stat-icon bg-blue-50 text-blue-600 border-blue-200/80">
            <Building2 class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-[var(--nr-primary-dark)]" data-testid="kpi_br_total">{{ summaryKpi.totalBranches }}</span>
            <span class="nr-stat-unit">{{ bi('chi nhánh', '拠点', 'branches') }}</span>
          </div>
          <span
            class="nr-stat-pill"
            :class="inactiveBranchCount > 0
              ? 'bg-amber-50 text-amber-700 border-amber-200'
              : 'bg-blue-50 text-blue-700 border-blue-200'"
          >
            {{ inactiveBranchCount > 0
              ? `${inactiveBranchCount} ${bi('tạm ngưng', '停止中', 'paused')}`
              : bi('100% sẵn sàng', '全拠点稼働', 'All ready')
            }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-emerald-700">
              <span class="nr-stat-dot bg-emerald-500" />
              {{ bi('Hoạt động:', '稼働:', 'Active:') }} <b>{{ summaryKpi.activeCount }}</b>
            </span>
            <span class="nr-stat-chip text-slate-500">
              {{ bi('Tạm ngưng:', '停止:', 'Inactive:') }} <b class="text-slate-700">{{ inactiveBranchCount }}</b>
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-emerald clickable"
        :class="{ 'is-active': filterStatus === 'active' }"
        @click="quickFilterBranchStatus(filterStatus === 'active' ? '' : 'active')"
        @keydown.enter.prevent="quickFilterBranchStatus(filterStatus === 'active' ? '' : 'active')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Đang hoạt động', '稼働中拠点', 'Active Branches') }}</div>
          <span class="nr-stat-icon bg-emerald-50 text-emerald-600 border-emerald-200/80">
            <CheckCircle2 class="w-4 h-4" />
          </span>
        </div>
        <div class="flex flex-col gap-1.5">
          <div class="nr-stat-main">
            <div class="nr-stat-val-wrap">
              <span class="nr-stat-val text-emerald-700" data-testid="kpi_br_active">{{ summaryKpi.activeCount }}</span>
              <span class="nr-stat-unit">/ {{ summaryKpi.totalBranches }}</span>
            </div>
            <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
              {{ activeBranchPct }}%
            </span>
          </div>
          <div class="grid grid-cols-10 gap-0.5 h-1.5" :title="bi('Tỷ lệ chi nhánh đang hoạt động', '稼働拠点比率', 'Active branch ratio')">
            <span
              v-for="seg in 10"
              :key="seg"
              class="rounded-full transition-colors"
              :class="seg <= activeBranchSegs ? 'bg-emerald-500' : 'bg-slate-200'"
            />
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-emerald-700">
              <span class="nr-stat-dot bg-emerald-500" />
              {{ bi('Tỷ lệ vận hành', '稼働率', 'Operational rate') }}
            </span>
            <span class="text-slate-500">
              {{ filterStatus === 'active' ? bi('Đang lọc', '絞込中', 'Filtered') : bi('Bấm để lọc', 'クリックで絞込', 'Click to filter') }}
            </span>
          </div>
        </div>
      </div>

      <div class="nr-stat-card tone-teal">
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Nguồn lực đã phân bổ', '配属済みリソース', 'Assigned Resources') }}</div>
          <span class="nr-stat-icon bg-teal-50 text-teal-600 border-teal-200/80">
            <CarFront class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap min-w-0">
            <span class="nr-stat-val !text-[20px] text-teal-700 truncate" data-testid="kpi_br_resources">
              {{ summaryKpi.totalVehicles }} {{ bi('xe', '台', 'cars') }} · {{ summaryKpi.totalDrivers }} {{ bi('tài xế', '名', 'drivers') }}
            </span>
          </div>
          <span class="nr-stat-pill bg-teal-50 text-teal-700 border-teal-200">
            {{ bi(`TB ${avgVehiclesPerBranch} xe/CN`, `平均 ${avgVehiclesPerBranch}台/拠点`, `Avg ${avgVehiclesPerBranch}/br`) }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-teal-700">
              <span class="nr-stat-dot bg-teal-500" />
              {{ bi('Đội xe:', '車両:', 'Fleet:') }} <b>{{ summaryKpi.totalVehicles }}</b>
            </span>
            <span class="nr-stat-chip text-sky-700">
              <span class="nr-stat-dot bg-sky-500" />
              {{ bi('Tài xế:', '運転手:', 'Drivers:') }} <b>{{ summaryKpi.totalDrivers }}</b>
            </span>
          </div>
        </div>
      </div>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field flex-1 min-w-[220px]">
          <label>{{ bi('Tìm kiếm', '検索', 'Search') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_branch"
            :placeholder="bi('Mã chi nhánh, tên, khu vực, người phụ trách...', '拠点コード・拠点名・エリア・担当者で検索...', 'Branch code, name, region, manager...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>
        <div class="field w-[195px]">
          <label>{{ bi('Trạng thái', 'ステータス', 'Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_br_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="active">{{ bi('Đang hoạt động', '稼働中', 'Active') }}</option>
            <option value="inactive">{{ bi('Tạm ngưng', '停止中', 'Inactive') }}</option>
          </select>
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_branches">
          <thead>
            <tr>
              <th>{{ bi('Mã chi nhánh', '拠点コード', 'Branch Code') }}</th>
              <th>{{ bi('Tên chi nhánh', '拠点名', 'Branch Name') }}</th>
              <th>{{ bi('Khu vực', 'エリア', 'Region') }}</th>
              <th>{{ bi('Địa chỉ', '所在地', 'Address') }}</th>
              <th>{{ bi('Người phụ trách', '責任者', 'Manager') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Số xe', '車両数', 'Vehicles') }}</th>
              <th>{{ bi('Số tài xế', '運転手数', 'Drivers') }}</th>
              <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!branches.length">
              <td colspan="10" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="b in branches"
              :key="b.id"
              :class="b.status === 'inactive' ? 'row-muted' : ''"
            >
              <td class="whitespace-nowrap"><span class="badge info !font-extrabold">{{ b.code }}</span></td>
              <td class="whitespace-nowrap"><b>{{ tri(b, 'name') }}</b></td>
              <td class="whitespace-nowrap">{{ tri(b, 'region') || '—' }}</td>
              <td class="min-w-[160px]">{{ b.address || '—' }}</td>
              <td class="whitespace-nowrap">{{ b.manager || '—' }}</td>
              <td class="whitespace-nowrap">{{ b.phone || '—' }}</td>
              <td class="text-center"><b>{{ b.vehicle_count }}</b></td>
              <td class="text-center"><b>{{ b.driver_count }}</b></td>
              <td class="whitespace-nowrap">
                <span v-if="b.status !== 'inactive'" class="badge ok">🟢 {{ bi('Hoạt động', '稼働中', 'Active') }}</span>
                <span v-else class="badge warn">⏸️ {{ bi('Tạm ngưng', '停止中', 'Inactive') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <div class="flex gap-1.5 flex-nowrap">
                  <button type="button" class="btn btn-sm" @click="openBr(b)">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="b.status === 'inactive' ? 'btn-teal' : ''"
                    @click="toggleBr(b)"
                  >
                    {{ b.status !== 'inactive' ? bi('⏸️ Tạm ngưng', '⏸️ 停止', '⏸️ Pause') : bi('▶️ Kích hoạt', '▶️ 再開', '▶️ Activate') }}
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

    <!-- Modal Add / Edit Branch -->
    <div v-if="modalOpen" class="nr-modal-backdrop" data-testid="dlg_branch_form" @click.self="!savingBr && (modalOpen = false)">
      <div class="nr-modal nr-modal-lg">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <Building2 class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ curBrId ? bi('Chỉnh sửa Chi nhánh', '拠点の編集', 'Edit Branch') : bi('Thêm Chi nhánh mới', '新規拠点の登録', 'Add New Branch') }}</div>
              <div class="nr-modal-sub">{{ bi('Cập nhật thông tin định danh và vùng điều hành đội xe', '拠点コード・名称・担当エリアの設定', 'Configure branch code, names, and operating region') }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingBr" @click="modalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>
        <div class="nr-modal-body">
          <NoriFormLoading :submitting="savingBr" :rows="5">
            <div class="form-grid">
              <div class="field">
                <label class="req">{{ bi('Mã chi nhánh', '拠点コード', 'Branch Code') }}</label>
                <input
                  v-model="form.code"
                  class="input"
                  :class="{ invalid: Boolean(err('code')) }"
                  data-testid="inp_br_code"
                  :disabled="Boolean(curBrId) || savingBr"
                  placeholder="DN / HCM / BN"
                  maxlength="15"
                  @input="onBranchCodeInput"
                  @blur="touch('code')"
                >
                <div v-if="err('code')" class="field-error">{{ err('code') }}</div>
              </div>
              <div class="field">
                <label>{{ bi('Trạng thái', 'ステータス', 'Status') }}</label>
                <select v-model="form.status" class="input" data-testid="sel_br_form_status" :disabled="savingBr">
                  <option value="active">{{ bi('Đang hoạt động', '稼働中', 'Active') }}</option>
                  <option value="inactive">{{ bi('Tạm ngưng', '停止中', 'Inactive') }}</option>
                </select>
              </div>
              <div class="field">
                <label class="req">{{ bi('Tên chi nhánh (VI)', '拠点名（越）', 'Branch Name (VI)') }}</label>
                <input
                  v-model="form.name_vi"
                  class="input"
                  :class="{ invalid: Boolean(err('name_vi')) }"
                  data-testid="inp_br_name_vi"
                  :disabled="savingBr"
                  placeholder="Chi nhánh Đà Nẵng"
                  maxlength="100"
                  @input="touch('name_vi')"
                  @blur="touch('name_vi')"
                >
                <div v-if="err('name_vi')" class="field-error">{{ err('name_vi') }}</div>
              </div>
              <div class="field">
                <label>{{ bi('Tên chi nhánh (JA)', '拠点名（日）', 'Branch Name (JA)') }}</label>
                <input v-model="form.name_ja" class="input" data-testid="inp_br_name_ja" :disabled="savingBr" placeholder="ダナン拠点" maxlength="100">
              </div>
              <div class="field">
                <label>{{ bi('Tên chi nhánh (EN)', '拠点名（英）', 'Branch Name (EN)') }}</label>
                <input v-model="form.name_en" class="input" data-testid="inp_br_name_en" :disabled="savingBr" placeholder="Da Nang Branch" maxlength="100">
              </div>
              <div class="field">
                <label>{{ bi('Khu vực hoạt động', '担当エリア', 'Operating Region') }}</label>
                <input v-model="form.region" class="input" data-testid="inp_br_region" :disabled="savingBr" placeholder="Đà Nẵng & Miền Trung" maxlength="100">
              </div>
              <div class="field">
                <label>{{ bi('Người phụ trách', '拠点責任者', 'Branch Manager') }}</label>
                <input v-model="form.manager" class="input" data-testid="inp_br_manager" :disabled="savingBr" placeholder="Nguyễn Văn A" maxlength="100">
              </div>
              <div class="field">
                <label>{{ bi('Số điện thoại', '電話番号', 'Phone') }}</label>
                <input
                  v-model="form.phone"
                  class="input"
                  :class="{ invalid: Boolean(err('phone')) }"
                  data-testid="inp_br_phone"
                  :disabled="savingBr"
                  placeholder="0236-3888-9999"
                  maxlength="20"
                  @input="touch('phone')"
                  @blur="touch('phone')"
                >
                <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
              </div>
              <div class="field full">
                <label>{{ bi('Địa chỉ văn phòng / bãi xe', '所在地・車庫住所', 'Office / Depot Address') }}</label>
                <input v-model="form.address" class="input" data-testid="inp_br_address" :disabled="savingBr" placeholder="Hải Châu, Đà Nẵng" maxlength="255">
              </div>
            </div>
          </NoriFormLoading>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" data-testid="btn_br_cancel" :disabled="savingBr" @click="modalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
          </button>
          <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_br_save" :disabled="savingBr" @click="saveBr">
            <Loader2 v-if="savingBr" class="w-4 h-4 animate-spin shrink-0" />
            <Save v-else class="w-4 h-4 shrink-0" />
            <span>{{ savingBr ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu chi nhánh', '拠点を保存', 'Save Branch') }}</span>
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { Building2, CarFront, CheckCircle2, Loader2, Plus, Save, X } from 'lucide-vue-next'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface BranchRowDto {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  region_vi: string
  region_ja: string
  region_en: string
  address: string
  manager: string
  phone: string
  status: 'active' | 'inactive'
  vehicle_count: number
  driver_count: number
}

const { bi, tri, msgText, toast } = useNori()

const branches = ref<BranchRowDto[]>([])
const totalCount = ref(0)
const summaryKpi = reactive({
  totalBranches: 0,
  activeCount: 0,
  totalVehicles: 0,
  totalDrivers: 0
})

const inactiveBranchCount = computed(() => Math.max(0, summaryKpi.totalBranches - summaryKpi.activeCount))
const activeBranchPct = computed(() => {
  if (!summaryKpi.totalBranches) return 0
  return Math.round((summaryKpi.activeCount / summaryKpi.totalBranches) * 100)
})
const activeBranchSegs = computed(() => Math.round((activeBranchPct.value / 100) * 10))
const avgVehiclesPerBranch = computed(() => {
  if (!summaryKpi.totalBranches) return '0'
  return (summaryKpi.totalVehicles / summaryKpi.totalBranches).toFixed(1)
})

function quickFilterBranchStatus(next: string): void {
  filterStatus.value = next
  onFilterChange()
}

const searchKw = ref('')
const filterStatus = ref('')
const page = ref(1)
const pageSize = ref(10)

let searchTimer: ReturnType<typeof setTimeout> | null = null

async function loadSummaryKpi(): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{
      items: BranchRowDto[]
      total: number
      active_count: number
    }>('/branches?per_page=100')
    if (status === 200 && envelope.ok && envelope.data) {
      summaryKpi.totalBranches = envelope.data.total
      summaryKpi.activeCount = envelope.data.active_count
      summaryKpi.totalVehicles = envelope.data.items.reduce((acc, b) => acc + (b.vehicle_count || 0), 0)
      summaryKpi.totalDrivers = envelope.data.items.reduce((acc, b) => acc + (b.driver_count || 0), 0)
    }
  } catch {
    // handled by apiRequest
  }
}

async function loadBranches(): Promise<void> {
  try {
    const qs = buildQuery({
      status: filterStatus.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: BranchRowDto[]
      total: number
      active_count: number
    }>(`/branches${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      branches.value = envelope.data.items
      totalCount.value = envelope.data.total
      if (!filterStatus.value && !searchKw.value.trim() && page.value === 1 && envelope.data.items.length === envelope.data.total) {
        summaryKpi.totalBranches = envelope.data.total
        summaryKpi.activeCount = envelope.data.active_count
        summaryKpi.totalVehicles = envelope.data.items.reduce((acc, b) => acc + (b.vehicle_count || 0), 0)
        summaryKpi.totalDrivers = envelope.data.items.reduce((acc, b) => acc + (b.driver_count || 0), 0)
      }
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  page.value = 1
  void loadBranches()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadBranches()
  }, 250)
}

watch([page, pageSize], () => {
  void loadBranches()
})

onMounted(() => {
  void loadSummaryKpi()
  void loadBranches()
})

onNoriRealtime(['branches', 'vehicles', 'drivers'], () => {
  void loadSummaryKpi()
  void loadBranches()
})

const modalOpen = ref(false)
const curBrId = ref<string | null>(null)
const form = reactive({
  code: '',
  status: 'active' as 'active' | 'inactive',
  name_vi: '',
  name_ja: '',
  name_en: '',
  region: '',
  manager: '',
  phone: '',
  address: ''
})

const { touch, err, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<'code' | 'name_vi' | 'phone'>(() => {
  const code = form.code.trim().toUpperCase().replace(/\s+/g, '_')
  const nameVi = form.name_vi.trim()
  const cleanPhone = form.phone.replace(/[-\s().]/g, '').trim()
  return {
    code: !code
      ? msgText('MSG-COM-E02', ['Mã chi nhánh', '拠点コード', 'Branch Code'])
      : '',
    name_vi: !nameVi
      ? msgText('MSG-COM-E02', ['Tên chi nhánh tiếng Việt', '拠点名（ベトナム語）', 'Branch Name (VI)'])
      : '',
    phone: cleanPhone && !/^\d{9,11}$/.test(cleanPhone)
      ? msgText('MSG-COM-E04')
      : ''
  }
})

function onBranchCodeInput(): void {
  touch('code')
  scheduleRemoteUniqueCheck(
    () => ({ branch_code: form.code.trim().toUpperCase().replace(/\s+/g, '_'), exclude_branch_id: curBrId.value }),
    key => key === 'branch_code'
      ? { field: 'code', text: bi('Mã chi nhánh đã tồn tại trên CSDL.', 'この拠点コードは既に登録されています。', 'Branch code already exists in database.') }
      : null
  )
}

function openBr(b: BranchRowDto | null): void {
  resetValidation()
  curBrId.value = b ? b.id : null
  form.code = b ? b.code : ''
  form.status = b ? (b.status || 'active') : 'active'
  form.name_vi = b ? b.name_vi : ''
  form.name_ja = b ? b.name_ja : ''
  form.name_en = b ? b.name_en : ''
  form.region = b ? tri(b, 'region') : ''
  form.manager = b ? b.manager : ''
  form.phone = b ? b.phone : ''
  form.address = b ? b.address : ''
  modalOpen.value = true
}

async function toggleBr(b: BranchRowDto): Promise<void> {
  const nextUpper = b.status === 'inactive' ? 'ACTIVE' : 'INACTIVE'
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/branches/${encodeURIComponent(b.id)}/status`, {
      method: 'PATCH',
      body: { status: nextUpper }
    })
    if (status === 200 && envelope.ok) {
      await loadSummaryKpi()
      await loadBranches()
      toast('MSG-WEB-S11', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingBr.value = false
  }
}

const savingBr = ref(false)

async function saveBr(): Promise<void> {
  if (savingBr.value) return
  if (!validateAll()) return
  const code = form.code.trim().toUpperCase().replace(/\s+/g, '_')
  const nameVi = form.name_vi.trim()
  const region = form.region.trim()
  savingBr.value = true
  try {
    markLocalSyncActivity()
    const path = curBrId.value ? `/branches/${encodeURIComponent(curBrId.value)}` : '/branches'
    const method = curBrId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest(path, {
      method,
      body: {
        code,
        name_vi: nameVi,
        name_ja: form.name_ja.trim() || nameVi,
        name_en: form.name_en.trim() || nameVi,
        region_vi: region,
        manager_name: form.manager.trim(),
        phone: form.phone.trim(),
        address: form.address.trim(),
        status: form.status === 'inactive' ? 'INACTIVE' : 'ACTIVE'
      }
    })
    if (status !== 200 || !envelope.ok) {
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : (envelope.code || 'MSG-COM-E01'),
        'Error'
      )
      return
    }
    modalOpen.value = false
    await loadSummaryKpi()
    await loadBranches()
    toast('MSG-WEB-S11', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingBr.value = false
  }
}
</script>
