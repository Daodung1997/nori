<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_branch_title">
          {{ bi('🗺️ Quản lý Chi nhánh / Đội xe', '🗺️ 拠点・チーム管理', '🗺️ Branch & Fleet Team Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink to="/branches/form" class="btn btn-primary" data-testid="btn_add_branch">
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Thêm Chi nhánh', '拠点を追加', 'Add Branch') }}</span>
      </NuxtLink>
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
            v-on="searchInputEvents"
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
                  <NuxtLink
                    class="btn btn-sm"
                    :data-testid="`btn_edit_branch_${b.id}`"
                    :to="`/branches/form?id=${encodeURIComponent(b.id)}`"
                  >
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="b.status === 'inactive' ? 'btn-teal' : ''"
                    :disabled="togglingBrId === b.id"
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
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { Building2, CarFront, CheckCircle2, Plus } from 'lucide-vue-next'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import {
  persistedIntField,
  persistedStringField,
  usePersistedListState
} from '~/composables/usePersistedListState'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'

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
const togglingBrId = ref<string | null>(null)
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

usePersistedListState(
  'branches',
  {
    q: persistedStringField(searchKw, ''),
    status: persistedStringField(filterStatus, '', { allowed: ['', 'active', 'inactive'] }),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/branches' }
)

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadBranches(signal)
})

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

async function loadBranches(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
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
    }>(`/branches${qs}`, { signal: activeSignal })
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
  triggerFilterReload()
}

onMounted(() => {
  void loadSummaryKpi()
  void loadBranches()
})

onNoriRealtime(['branches', 'vehicles', 'drivers'], () => {
  void loadSummaryKpi()
  void loadBranches()
})

async function toggleBr(b: BranchRowDto): Promise<void> {
  if (togglingBrId.value) return
  const nextUpper = b.status === 'inactive' ? 'ACTIVE' : 'INACTIVE'
  togglingBrId.value = b.id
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
    togglingBrId.value = null
  }
}
</script>
