<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_drv_mgmt_title">
          {{ bi('👤 Quản lý Tài xế', '👤 運転手管理', '👤 Driver Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink
        to="/drivers/form"
        class="btn btn-primary"
        data-testid="btn_add_driver"
      >
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Thêm Tài xế mới', '運転手を登録', 'Add Driver') }}</span>
      </NuxtLink>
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
            v-on="searchInputEvents"
          >
        </div>
      </div>

      <NoriBulkActionBar
        v-if="curTab === 'list'"
        :count="drvBulk.selectedCount.value"
        :busy="deletingDrivers"
        :label="bi('Nhân sự tài xế đã chọn để xóa hàng loạt', '一括削除する運転手を選択中', 'Drivers selected for batch deletion')"
        :delete-label="bi(`Xóa ${drvBulk.selectedCount.value} tài xế`, `${drvBulk.selectedCount.value}名の運転手を削除`, `Delete ${drvBulk.selectedCount.value} Driver(s)`)"
        @clear="drvBulk.clearSelection"
        @delete-selected="batchDeleteDrivers"
      />
      <NoriBulkActionBar
        v-else
        :count="leaveBulk.selectedCount.value"
        :busy="deletingDrivers"
        :label="bi('Kỳ nghỉ phép đã chọn để xóa hàng loạt', '一括削除する休暇期間を選択中', 'Leave records selected for batch deletion')"
        :delete-label="bi(`Xóa ${leaveBulk.selectedCount.value} lịch nghỉ`, `${leaveBulk.selectedCount.value}件の休暇を削除`, `Delete ${leaveBulk.selectedCount.value} Leave(s)`)"
        @clear="leaveBulk.clearSelection"
        @delete-selected="batchDeleteMonthlyLeaves"
      />

      <!-- TAB 1: DRIVER LIST -->
      <div v-if="curTab === 'list'" class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_drivers">
          <thead>
            <tr>
              <th class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  data-testid="chk_select_all_drivers"
                  :checked="drvBulk.allOnPageSelected.value"
                  :indeterminate.prop="drvBulk.someOnPageSelected.value"
                  :disabled="!driverRows.length"
                  @change="drvBulk.toggleAllOnPage"
                >
              </th>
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
              <td colspan="14" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="d in driverRows"
              :key="d.id"
              :class="drvBulk.isSelected(d.id) ? 'is-row-selected' : (d.active_leave ? 'row-warn' : '')"
            >
              <td class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  :data-testid="`chk_driver_${d.id}`"
                  :checked="drvBulk.isSelected(d.id)"
                  @change="drvBulk.toggleOne(d.id)"
                >
              </td>
              <td class="min-w-[95px] whitespace-nowrap"><b>{{ d.id }}</b></td>
              <td><span class="badge">{{ branchName(d.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap">
                <div class="flex items-center gap-2.5">
                  <div
                    class="w-[30px] h-[40px] rounded-md border overflow-hidden shrink-0 flex items-center justify-center bg-slate-100"
                    :class="(d.avatar_url || d.avatarUrl) ? 'border-blue-300' : 'border-slate-200'"
                    :data-testid="`thumb_driver_avatar_${d.id}`"
                  >
                    <img
                      v-if="resolveDriverAvatarSrc(d.avatar_url || d.avatarUrl)"
                      :src="resolveDriverAvatarSrc(d.avatar_url || d.avatarUrl)"
                      :alt="d.name"
                      class="w-full h-full object-cover"
                    >
                    <span v-else class="text-[10.5px] font-extrabold text-blue-800">
                      {{ extractDriverInitials(d.name) }}
                    </span>
                  </div>
                  <b>{{ d.name }}</b>
                </div>
              </td>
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
                  <NuxtLink
                    class="btn btn-sm"
                    :data-testid="`btn_edit_driver_${d.id}`"
                    :to="`/drivers/form?id=${encodeURIComponent(d.id)}`"
                  >
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <NuxtLink
                    class="btn btn-sm"
                    :class="d.active_leave ? 'btn-warn' : 'btn-teal'"
                    :data-testid="`btn_leave_driver_${d.id}`"
                    :to="`/drivers/leaves?id=${encodeURIComponent(d.id)}`"
                  >
                    📅 {{ bi('Nghỉ', '休暇', 'Leave') }} ({{ (d.leaves || []).length }})
                  </NuxtLink>
                  <button type="button" class="btn btn-sm btn-danger" :disabled="deletingDrivers" @click="deleteDrv(d)">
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
              <th class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  data-testid="chk_select_all_monthly_leaves"
                  :checked="leaveBulk.allOnPageSelected.value"
                  :indeterminate.prop="leaveBulk.someOnPageSelected.value"
                  :disabled="!leaveRows.length"
                  @change="leaveBulk.toggleAllOnPage"
                >
              </th>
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
              <td colspan="13" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="row in leaveRows"
              :key="`${row.driver_id}-${row.id}`"
              :class="leaveBulk.isSelected(row.id) ? 'is-row-selected' : (row.is_now || row.is_alert_3d ? 'row-warn' : '')"
            >
              <td class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  :data-testid="`chk_monthly_leave_${row.id}`"
                  :checked="leaveBulk.isSelected(row.id)"
                  @change="leaveBulk.toggleOne(row.id)"
                >
              </td>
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
                <div class="flex gap-1.5 flex-nowrap">
                  <NuxtLink
                    class="btn btn-sm btn-teal"
                    :to="`/drivers/leaves?id=${encodeURIComponent(row.driver_id)}&from=${encodeURIComponent(currentDriversPath)}`"
                  >
                    📅 {{ bi('Quản lý nghỉ', '休暇管理', 'Manage Leave') }}
                  </NuxtLink>
                  <button type="button" class="btn btn-sm btn-danger" :disabled="deletingDrivers" @click="deleteMonthlyLeaveRow(row)">
                    🗑️ {{ bi('Xóa', '削除', 'Delete') }}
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
import { Plus } from 'lucide-vue-next'
import NoriBulkActionBar from '~/components/nori/NoriBulkActionBar.vue'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'
import NoriMonthPicker from '~/components/nori/NoriMonthPicker.vue'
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
import { extractDriverInitials, resolveDriverAvatarSrc } from '~/lib/driverAvatarHelper'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import type { BranchRow, DriverLeaveDto, DriverRowDto } from '~/types/drivers'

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
const deletingDrivers = ref(false)
const drvLabelCache = ref<Record<string, string>>({})
const leaveLabelCache = ref<Record<string, string>>({})

const drvBulk = useBulkSelection(driverRows, d => d.id)
const leaveBulk = useBulkSelection(leaveRows, r => r.id)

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

const { currentListPath: currentDriversPath } = usePersistedListState(
  'drivers',
  {
    tab: persistedStringField<'list' | 'leave'>(curTab, 'list', { allowed: ['list', 'leave'] }),
    ym: persistedStringField(leaveMonth, TODAY.slice(0, 7)),
    branch: persistedStringField(filterBranch, ''),
    lang: persistedStringField(filterLang, ''),
    status: persistedStringField(filterStatus, ''),
    q: persistedStringField(searchKw, ''),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/drivers' }
)

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadActiveTab(signal)
})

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

async function loadActiveTab(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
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
      }>(`/drivers${qs}`, { signal: activeSignal })
      if (status === 200 && envelope.ok && envelope.data) {
        driverRows.value = envelope.data.items
        totalCount.value = envelope.data.total
        const next = { ...drvLabelCache.value }
        for (const d of envelope.data.items) {
          next[d.id] = `${d.id} · ${d.name} · ${d.phone}${d.email ? ` · ${d.email}` : ''}`
        }
        drvLabelCache.value = next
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
      }>(`/drivers/leaves${qs}`, { signal: activeSignal })
      if (status === 200 && envelope.ok && envelope.data) {
        leaveRows.value = envelope.data.items
        totalCount.value = envelope.data.total
        const nextLv = { ...leaveLabelCache.value }
        for (const r of envelope.data.items) {
          nextLv[r.id] = `${r.driver_name} (${r.from} → ${r.to})`
        }
        leaveLabelCache.value = nextLv
      }
    }
  } catch {
    // handled by apiRequest
  }
}

function switchTab(t: 'list' | 'leave'): void {
  curTab.value = t
  drvBulk.clearSelection()
  leaveBulk.clearSelection()
  triggerFilterReload()
}

function onFilterChange(): void {
  drvBulk.clearSelection()
  leaveBulk.clearSelection()
  triggerFilterReload()
}

onMounted(() => {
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

async function deleteDrv(d: DriverRowDto): Promise<void> {
  if (deletingDrivers.value) return
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(`Xác nhận xóa tài xế ${d.name}?`, `運転手 ${d.name} を削除しますか？`, `Delete driver ${d.name}?`),
    description: msgText('MSG-COM-C01'),
    items: [`${d.id} · ${d.name} · ${d.phone}${d.email ? ` · ${d.email}` : ''}`],
    impactNote: bi(
      'Tài khoản đăng nhập App Tài xế sẽ được thu hồi và các lịch chạy/hợp đồng liên kết được gỡ tham chiếu an toàn.',
      '運転手アプリのアカウントは無効化され、関連予約・契約の参照は安全に解除されます。',
      'Driver app login account will be revoked while linked bookings and contracts are safely unlinked.'
    )
  })
  if (!ok) return
  deletingDrivers.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/drivers/${encodeURIComponent(d.id)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      drvBulk.removeIds([d.id])
      await loadActiveTab()
      toast('MSG-WEB-S10', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingDrivers.value = false
  }
}

async function batchDeleteDrivers(): Promise<void> {
  const ids = [...drvBulk.selectedIds.value]
  if (!ids.length || deletingDrivers.value) return
  const labels = ids.map(id => drvLabelCache.value[id] || id)
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(
      `Xác nhận xóa ${ids.length} tài xế đã chọn?`,
      `選択した ${ids.length} 名の運転手を削除しますか？`,
      `Delete ${ids.length} selected drivers?`
    ),
    description: msgText('MSG-COM-C01'),
    items: labels,
    impactNote: bi(
      'Toàn bộ hồ sơ & tài khoản App của các tài xế được đánh dấu sẽ được xóa hàng loạt an toàn.',
      '選択された運転手のプロフィールとアプリアカウントを一括削除します。',
      'All selected driver profiles and mobile app accounts will be deleted in batch safely.'
    )
  })
  if (!ok) return
  deletingDrivers.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest('/drivers/batch-delete', {
      method: 'POST',
      body: { ids }
    })
    if (status === 200 && envelope.ok) {
      drvBulk.clearSelection()
      await loadActiveTab()
      toast('MSG-WEB-S10', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingDrivers.value = false
  }
}

async function deleteMonthlyLeaveRow(row: DriverLeaveDto): Promise<void> {
  if (deletingDrivers.value) return
  const ok = await confirmNori({
    tone: 'danger',
    title: bi('Xác nhận xóa lịch nghỉ phép?', '休暇スケジュールを削除しますか？', 'Delete leave schedule?'),
    description: msgText('MSG-COM-C01'),
    items: [`${row.driver_name || row.driver_id} · ${row.from} → ${row.to}`]
  })
  if (!ok) return
  deletingDrivers.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(
      `/drivers/${encodeURIComponent(row.driver_id)}/leaves/${encodeURIComponent(row.id)}`,
      { method: 'DELETE' }
    )
    if (status === 200 && envelope.ok) {
      leaveBulk.removeIds([row.id])
      await loadActiveTab()
      toast('MSG-WEB-S07', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingDrivers.value = false
  }
}

async function batchDeleteMonthlyLeaves(): Promise<void> {
  const ids = [...leaveBulk.selectedIds.value]
  if (!ids.length || deletingDrivers.value) return
  const labels = ids.map(id => leaveLabelCache.value[id] || id)
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(
      `Xác nhận xóa ${ids.length} lịch nghỉ đã chọn?`,
      `選択した ${ids.length} 件の休暇スケジュールを削除しますか？`,
      `Delete ${ids.length} selected leave schedules?`
    ),
    description: msgText('MSG-COM-C01'),
    items: labels
  })
  if (!ok) return
  deletingDrivers.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest('/drivers/leaves/batch-delete', {
      method: 'POST',
      body: { ids }
    })
    if (status === 200 && envelope.ok) {
      leaveBulk.clearSelection()
      await loadActiveTab()
      toast('MSG-WEB-S07', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingDrivers.value = false
  }
}
</script>
