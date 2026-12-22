<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_drv_mgmt_title">
          {{ bi('👤 Quản lý Tài xế', '👤 運転手管理', '👤 Driver Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <button
        type="button"
        class="btn btn-primary"
        data-testid="btn_add_driver"
        @click="openDrv(null)"
      >
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Thêm Tài xế mới', '運転手を登録', 'Add Driver') }}</span>
      </button>
    </div>

    <div class="card">
      <div class="tabs bg-[#F8FAFC] px-3" data-testid="tab_drv_view">
        <button type="button" :class="{ active: curTab === 'list' }" @click="switchTab('list')">
          {{ bi('👤 Danh sách Tài xế', '👤 運転手一覧', '👤 Driver List') }}
        </button>
        <button type="button" :class="{ active: curTab === 'leave' }" @click="switchTab('leave')">
          {{ bi('📅 Lịch nghỉ trong tháng', '📅 月間休暇スケジュール', '📅 Monthly Leave Schedule') }}
        </button>
      </div>

      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div v-if="curTab === 'leave'" class="field w-[185px]">
          <label>{{ bi('Tháng xem lịch nghỉ', '対象月', 'Leave Month') }}</label>
          <NoriMonthPicker v-model="leaveMonth" test-id="inp_leave_month" @change="onFilterChange" />
        </div>
        <div class="field w-[235px]">
          <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
          <NoriMasterSelect
            ref="drvBranchFilterRef"
            v-model="filterBranch"
            :fetch-page="branchFilterLoader.fetchPage"
            :resolve-selected="branchFilterLoader.resolveSelected"
            :placeholder="bi('Tất cả chi nhánh', '全拠点', 'All Branches')"
            :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称・地域で検索...', 'Search branch code, name, region...')"
            test-id="sel_drv_branch"
            @change="onFilterChange"
          />
        </div>
        <div v-if="curTab === 'list'" class="field w-[185px]">
          <label>{{ bi('Ngoại ngữ tài xế', '語学スキル', 'Driver Languages') }}</label>
          <select v-model="filterLang" class="input" data-testid="sel_drv_lang_skill" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="VI">{{ bi('Tiếng Việt', 'ベトナム語', 'Vietnamese') }}</option>
            <option value="JA">{{ bi('Tiếng Nhật', '日本語', 'Japanese') }}</option>
            <option value="EN">{{ bi('Tiếng Anh', '英語', 'English') }}</option>
          </select>
        </div>
        <div v-if="curTab === 'list'" class="field w-[225px]">
          <label>{{ bi('Trạng thái làm việc', '稼働状態', 'Working Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_drv_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="on">{{ bi('Đang làm việc', '稼働中', 'Active') }}</option>
            <option value="off">{{ bi('Đang nghỉ phép', '休暇中', 'On Leave') }}</option>
            <option value="pool">{{ bi('Tài xế dự phòng', '予備運転手', 'Relief Driver') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[200px]">
          <label>{{ bi('Tìm Tên / SĐT / Email', '氏名・電話・メール検索', 'Search Name / Phone / Email') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_drv"
            :placeholder="bi('Nhập tên tài xế, SĐT 091...', '氏名・電話番号を入力...', 'Enter driver name, phone 091...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>
      </div>

      <!-- TAB 1: DRIVER LIST -->
      <div v-if="curTab === 'list'" class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_drivers">
          <thead>
            <tr>
              <th>{{ bi('Mã tài xế', '運転手ID', 'Driver ID') }}</th>
              <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
              <th>{{ bi('Họ tên tài xế', '運転手氏名', 'Driver Name') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Email', 'メールアドレス', 'Email') }}</th>
              <th>{{ bi('Hạng bằng lái', '免許区分', 'License Class') }}</th>
              <th>{{ bi('Ngoại ngữ', '対応言語', 'Languages') }}</th>
              <th>{{ bi('Ngôn ngữ App', 'アプリ言語', 'App Language') }}</th>
              <th>{{ bi('Xe mặc định', '担当車両', 'Default Vehicle') }}</th>
              <th>{{ bi('Xe chạy hôm nay', '本日割当車両', 'Today Assigned Vehicle') }}</th>
              <th>{{ bi('Lịch nghỉ phép', '休暇スケジュール', 'Leave Schedule') }}</th>
              <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!driverRows.length">
              <td colspan="13" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="d in driverRows"
              :key="d.id"
              :class="d.active_leave ? 'row-warn' : ''"
            >
              <td class="min-w-[95px] whitespace-nowrap"><b>{{ d.id }}</b></td>
              <td><span class="badge">{{ branchName(d.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap"><b>{{ d.name }}</b></td>
              <td class="whitespace-nowrap">{{ d.phone }}</td>
              <td class="whitespace-nowrap">{{ d.email || '—' }}</td>
              <td><span class="badge info">{{ d.license }}</span></td>
              <td>
                <div class="flex flex-nowrap gap-1">
                  <span v-for="lg in d.langs" :key="lg" class="badge teal text-[10.5px]">
                    {{ langFlag(lg) }} {{ lg }}
                  </span>
                </div>
              </td>
              <td>
                <span class="badge">
                  {{ d.appLang === 'ja' ? '🇯🇵 JA' : d.appLang === 'en' ? '🇬🇧 EN' : '🇻🇳 VI' }}
                </span>
              </td>
              <td class="whitespace-nowrap">
                <b v-if="d.default_vehicle_plate">{{ d.default_vehicle_plate }}</b>
                <span v-else class="badge teal">{{ bi('Dự phòng', '予備', 'Backup') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <template v-if="d.today_vehicle_plate || d.default_vehicle_plate">
                  <b>{{ d.today_vehicle_plate || d.default_vehicle_plate }}</b>
                  <span
                    v-if="d.defaultVeh && d.today_vehicle_id && d.today_vehicle_id !== d.defaultVeh"
                    class="badge warn ml-1"
                  >
                    {{ bi('Tạm', '一時', 'Temp') }}
                  </span>
                </template>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="d.active_leave" class="text-[#9A3412] font-bold">
                  {{ shortDate(d.active_leave.from) }} → {{ shortDate(d.active_leave.to) }}
                </span>
                <span v-else-if="d.upcoming_leaves.length" class="muted">
                  {{ shortDate(d.upcoming_leaves[0]?.from) }} → {{ shortDate(d.upcoming_leaves[0]?.to) }}
                </span>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="d.active_leave" class="badge orange">
                  🟠 {{ leaveTypeLabel(d.active_leave.type) }}
                </span>
                <span v-else class="badge ok">
                  ● {{ bi('Đang làm việc', '稼働中', 'Active') }}
                </span>
              </td>
              <td>
                <div class="flex gap-1.5 flex-nowrap">
                  <button type="button" class="btn btn-sm" @click="openDrv(d.id)">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="d.active_leave ? 'btn-warn' : 'btn-teal'"
                    @click="openLeaveModal(d.id)"
                  >
                    📅 {{ bi('Nghỉ', '休暇', 'Leave') }} ({{ (d.leaves || []).length }})
                  </button>
                  <button type="button" class="btn btn-sm btn-danger" @click="deleteDrv(d.id)">
                    🗑️ {{ bi('Xóa', '削除', 'Delete') }}
                  </button>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <!-- TAB 2: MONTHLY LEAVE SCHEDULE -->
      <div v-else class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_drivers">
          <thead>
            <tr>
              <th>{{ bi('Mã tài xế', '運転手ID', 'Driver ID') }}</th>
              <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
              <th>{{ bi('Họ tên tài xế', '運転手氏名', 'Driver Name') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Từ ngày', '開始日', 'From Date') }}</th>
              <th>{{ bi('Đến ngày', '終了日', 'To Date') }}</th>
              <th>{{ bi('Số ngày', '日数', 'Days') }}</th>
              <th>{{ bi('Buổi nghỉ', '時間帯', 'Session') }}</th>
              <th>{{ bi('Loại nghỉ phép', '休暇種別', 'Leave Type') }}</th>
              <th>{{ bi('Lý do / Ghi chú', '理由・備考', 'Reason / Note') }}</th>
              <th>{{ bi('Trạng thái cảnh báo', 'アラート状態', 'Alert Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!leaveRows.length">
              <td colspan="12" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="row in leaveRows"
              :key="`${row.driver_id}-${row.id}`"
              :class="row.is_now || row.is_alert_3d ? 'row-warn' : ''"
            >
              <td><b>{{ row.driver_id }}</b></td>
              <td><span class="badge">{{ branchName(row.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap"><b>{{ row.driver_name }}</b></td>
              <td class="whitespace-nowrap">{{ row.driver_phone }}</td>
              <td class="whitespace-nowrap"><b>{{ row.from }}</b></td>
              <td class="whitespace-nowrap"><b>{{ row.to }}</b></td>
              <td class="whitespace-nowrap">{{ row.days_count }} {{ bi('ngày', '日', 'd') }}</td>
              <td class="whitespace-nowrap">{{ leaveSessionLabel(row.session) }}</td>
              <td class="whitespace-nowrap"><span class="badge teal">{{ leaveTypeLabel(row.type) }}</span></td>
              <td class="min-w-[150px]">
                <span v-if="row.note">{{ row.note }}</span>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="row.is_now" class="badge orange">🟠 {{ bi('Có lịch nghỉ', '休暇予定あり', 'Scheduled Leave') }}</span>
                <span v-else-if="row.is_alert_3d" class="badge warn">🔔 {{ bi(`Sắp nghỉ (còn ${row.diff_days} ngày)`, `あと${row.diff_days}日で休暇`, `Starts in ${row.diff_days}d`) }}</span>
                <span v-else-if="row.is_past" class="badge">✔ {{ bi('Đã kết thúc', '終了済', 'Ended') }}</span>
                <span v-else class="badge info">📅 {{ bi('Trong tháng', '当月予定', 'Scheduled') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <button type="button" class="btn btn-sm btn-teal" @click="openLeaveModal(row.driver_id)">
                  📅 {{ bi('Quản lý nghỉ', '休暇管理', 'Manage Leave') }}
                </button>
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

    <DriverFormModal
      :open="drvModalOpen"
      :driver-id="curDrvId"
      :cached-driver="cachedEditDriver"
      :default-branch-code="defaultActiveBranchCode"
      @close="drvModalOpen = false"
      @saved="loadActiveTab"
    />

    <DriverLeaveModal
      :open="leaveModalOpen"
      :driver-id="curLeaveDrvId"
      :cached-driver="cachedLeaveDriver"
      :branch-list="branchList"
      @close="leaveModalOpen = false"
      @changed="loadActiveTab"
    />
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { Plus } from 'lucide-vue-next'
import DriverFormModal from '~/components/drivers/DriverFormModal.vue'
import DriverLeaveModal from '~/components/drivers/DriverLeaveModal.vue'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'
import NoriMonthPicker from '~/components/nori/NoriMonthPicker.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import type { BranchRow, DriverLeaveDto, DriverRowDto } from '~/types/drivers'

const route = useRoute()
const {
  TODAY,
  LANG_SKILLS,
  bi,
  shortDate,
  msgText,
  toast,
  branchName,
  leaveTypeLabel,
  leaveSessionLabel
} = useNori()

const branchList = ref<BranchRow[]>([])
const driverRows = ref<DriverRowDto[]>([])
const leaveRows = ref<DriverLeaveDto[]>([])
const totalCount = ref(0)

const drvBranchFilterRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const branchFilterLoader = createBranchMasterLoader({ activeOnly: false, valueField: 'code' })

const curTab = ref<'list' | 'leave'>('list')
const leaveMonth = ref(TODAY.slice(0, 7))
const filterBranch = ref('')
const filterLang = ref('')
const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

const drvModalOpen = ref(false)
const curDrvId = ref<string | null>(null)
const leaveModalOpen = ref(false)
const curLeaveDrvId = ref<string | null>(null)

let searchTimer: ReturnType<typeof setTimeout> | null = null

const defaultActiveBranchCode = computed(
  () => branchList.value.find(b => b.status !== 'inactive')?.code || 'HN'
)

const cachedEditDriver = computed<DriverRowDto | null>(
  () => (curDrvId.value ? driverRows.value.find(d => d.id === curDrvId.value) || null : null)
)

const cachedLeaveDriver = computed<DriverRowDto | null>(
  () => (curLeaveDrvId.value ? driverRows.value.find(d => d.id === curLeaveDrvId.value) || null : null)
)

async function loadBranches(): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{ items: BranchRow[] }>('/branches?per_page=100')
    if (status === 200 && envelope.ok && envelope.data) {
      branchList.value = envelope.data.items
    }
  } catch {
    // handled by apiRequest
  }
}

async function loadActiveTab(): Promise<void> {
  try {
    if (curTab.value === 'list') {
      const qs = buildQuery({
        branch: filterBranch.value,
        lang: filterLang.value,
        status: filterStatus.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        items: DriverRowDto[]
        total: number
      }>(`/drivers${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        driverRows.value = envelope.data.items
        totalCount.value = envelope.data.total
      }
    } else {
      const qs = buildQuery({
        year_month: leaveMonth.value || TODAY.slice(0, 7),
        branch: filterBranch.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        items: DriverLeaveDto[]
        total: number
      }>(`/drivers/leaves${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        leaveRows.value = envelope.data.items
        totalCount.value = envelope.data.total
      }
    }
  } catch {
    // handled by apiRequest
  }
}

function switchTab(t: 'list' | 'leave'): void {
  curTab.value = t
  page.value = 1
  void loadActiveTab()
}

function onFilterChange(): void {
  page.value = 1
  void loadActiveTab()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadActiveTab()
  }, 250)
}

watch([page, pageSize], () => {
  void loadActiveTab()
})

onMounted(() => {
  if (route.query.tab === 'leave') {
    curTab.value = 'leave'
  }
  void loadBranches()
  void loadActiveTab()
})

onNoriRealtime(['drivers', 'vehicles', 'bookings', 'branches'], () => {
  void loadBranches()
  void loadActiveTab()
  void drvBranchFilterRef.value?.reload()
})

function langFlag(code: string): string {
  return LANG_SKILLS.find(s => s.code === code)?.flag || '🌐'
}

function openDrv(id: string | null): void {
  curDrvId.value = id
  drvModalOpen.value = true
}

function openLeaveModal(id: string): void {
  curLeaveDrvId.value = id
  leaveModalOpen.value = true
}

async function deleteDrv(id: string): Promise<void> {
  if (typeof window !== 'undefined' && !window.confirm(msgText('MSG-COM-C01'))) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/drivers/${encodeURIComponent(id)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      await loadActiveTab()
      toast('MSG-WEB-S10', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
