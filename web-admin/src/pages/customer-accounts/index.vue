<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_cus_users_title">
          {{ bi('🪪 Quản lý Tài khoản Khách hàng', '🪪 顧客アカウント管理', '🪪 Customer Account Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn btn-primary" data-testid="btn_add_cus_user" to="/customer-accounts/form">
        {{ bi('＋ Tạo Tài khoản Khách hàng', '＋ 顧客アカウントを登録', '+ Add Customer Account') }}
      </NuxtLink>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[170px]">
          <label>{{ bi('Loại khách hàng', '顧客種別', 'Customer Type') }}</label>
          <select v-model="filterType" class="input" data-testid="sel_cu_type" @change="onTypeFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="corp">{{ bi('Doanh nghiệp', '法人', 'Corporate') }}</option>
            <option value="individual">{{ bi('Cá nhân', '個人', 'Individual') }}</option>
          </select>
        </div>
        <div class="field w-[260px]">
          <label>{{ bi('Công ty', '企業・法人', 'Company') }}</label>
          <NoriMasterSelect
            ref="corpFilterSelectRef"
            v-model="filterCompany"
            :fetch-page="corpFilterLoader.fetchPage"
            :resolve-selected="corpFilterLoader.resolveSelected"
            :disabled="filterType === 'individual'"
            :placeholder="bi('Tất cả Công ty', 'すべての企業', 'All Companies')"
            :search-placeholder="bi('Tìm mã, tên công ty, SĐT...', '企業コード・社名・電話で検索...', 'Search company code, name, phone...')"
            test-id="sel_cu_company"
            @change="onFilterChange"
          />
        </div>
        <div class="field w-[185px]">
          <label>{{ bi('Vai trò', '権限・ロール', 'Role') }}</label>
          <select v-model="filterRole" class="input" data-testid="sel_cu_role" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="R03">{{ bi('Quản lý doanh nghiệp', '法人管理者', 'Corporate Manager') }}</option>
            <option value="R04">{{ bi('Nhân viên doanh nghiệp', '法人社員', 'Corporate Staff') }}</option>
            <option value="R05">{{ bi('Khách hàng cá nhân', '個人顧客', 'Individual Customer') }}</option>
          </select>
        </div>
        <div class="field w-[165px]">
          <label>{{ bi('Trạng thái', '状態', 'Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_cu_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="active">{{ bi('Hoạt động', '有効', 'Active') }}</option>
            <option value="pending">{{ bi('Chờ phê duyệt', '承認待ち', 'Pending Approval') }}</option>
            <option value="locked">{{ bi('Đã khóa', '停止', 'Suspended') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[190px]">
          <label>{{ bi('Tìm Họ tên / SĐT / Email', '氏名・電話・メール検索', 'Search Name / Phone / Email') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_cu"
            :placeholder="bi('Nhập tên, SĐT 090..., email...', '氏名・電話番号・メールを入力...', 'Search name, phone 090..., email...')"
            maxlength="100"
            v-on="searchInputEvents"
          >
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_cus_users">
          <thead>
            <tr>
              <th>{{ bi('Mã tài khoản', 'アカウントID', 'Account ID') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Họ và tên', '氏名', 'Full Name') }}</th>
              <th>{{ bi('Email', 'メールアドレス', 'Email') }}</th>
              <th>{{ bi('Công ty', '所属企業', 'Company') }}</th>
              <th>{{ bi('Phân loại KH', '顧客種別', 'Customer Type') }}</th>
              <th>{{ bi('Vai trò', '権限・ロール', 'Role') }}</th>
              <th>{{ bi('Phòng ban', '所属部署', 'Department') }}</th>
              <th>{{ bi('Hợp đồng áp dụng', '紐づく契約', 'Linked Contracts') }}</th>
              <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!rows.length">
              <td colspan="11" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="row in rows"
              :key="row.id"
              :class="row.status === 'locked' ? 'row-danger' : (row.status === 'pending' ? 'row-warn' : '')"
            >
              <td class="whitespace-nowrap"><b>{{ row.id }}</b></td>
              <td class="whitespace-nowrap"><b>{{ row.phone }}</b></td>
              <td class="whitespace-nowrap"><b>{{ row.name }}</b></td>
              <td class="whitespace-nowrap">{{ row.email }}</td>
              <td class="whitespace-nowrap">
                <NuxtLink
                  v-if="row.profile_type === 'corp' && row.customer_code"
                  :to="`/customers/detail?code=${encodeURIComponent(row.customer_code)}`"
                  class="font-bold"
                >
                  {{ row.customer_name || row.customer_code }}
                </NuxtLink>
                <span v-else class="muted">-</span>
              </td>
              <td>
                <span class="badge" :class="row.profile_type === 'corp' ? 'info' : 'teal'">
                  {{ row.profile_type === 'corp' ? bi('Doanh nghiệp', '法人', 'Corporate') : bi('Cá nhân', '個人', 'Individual') }}
                </span>
              </td>
              <td>
                <span
                  class="badge"
                  :class="row.role === 'R03' ? 'teal' : (row.role === 'R05' ? 'warn' : 'info')"
                  :title="row.role === 'R03' ? bi('Có quyền duyệt tài khoản nhân viên R04 & chuyến xe chung của công ty này', '社員アカウント(R04)および共有車両予約の承認権限あり', 'Authorized to approve R04 employee accounts & shared trips for this company') : ''"
                >
                  {{ row.role === 'R03' ? `🔑 ${roleLabel(row.role)}` : roleLabel(row.role) }}
                </span>
              </td>
              <td class="whitespace-nowrap">{{ tri(row, 'dept') }}</td>
              <td>
                <template v-if="row.linked_contracts && row.linked_contracts.length">
                  <NuxtLink
                    v-for="c in row.linked_contracts"
                    :key="c.id"
                    :to="`/contracts/form?id=${c.id}`"
                    class="badge mr-1"
                    :class="c.model === 'shared' ? 'teal' : 'info'"
                  >
                    {{ c.id }}
                  </NuxtLink>
                </template>
                <span v-else class="muted">—</span>
              </td>
              <td>
                <span v-if="row.status === 'active'" class="badge ok">🟢 {{ bi('Hoạt động', '有効', 'Active') }}</span>
                <span v-else-if="row.status === 'pending'" class="badge warn">🟡 {{ bi('Chờ phê duyệt', '承認待ち', 'Pending Approval') }}</span>
                <span v-else class="badge danger">🔴 {{ bi('Đã khóa', '停止中', 'Locked') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <div class="flex gap-1.5 flex-nowrap">
                  <template v-if="row.status === 'pending'">
                    <button
                      type="button"
                      class="btn btn-sm btn-primary"
                      :data-testid="`btn_approve_cus_${row.id}`"
                      @click="approvePendingAccount(row)"
                    >
                      ✅ {{ bi('Duyệt', '承認', 'Approve') }}
                    </button>
                    <button
                      type="button"
                      class="btn btn-sm btn-danger"
                      :data-testid="`btn_reject_cus_${row.id}`"
                      @click="rejectPendingAccount(row)"
                    >
                      ✕ {{ bi('Từ chối', '却下', 'Reject') }}
                    </button>
                  </template>
                  <NuxtLink
                    :to="`/customer-accounts/form?id=${row.id}&code=${encodeURIComponent(row.customer_code || '')}`"
                    class="btn btn-sm"
                  >
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <button
                    v-if="row.status !== 'pending'"
                    type="button"
                    class="btn btn-sm"
                    :class="row.status === 'locked' ? 'btn-teal' : 'btn-danger'"
                    @click="toggleLock(row)"
                  >
                    {{ row.status === 'locked' ? bi('🔓 Mở khóa', '🔓 解除', '🔓 Unlock') : bi('🔒 Khóa', '🔒 停止', '🔒 Lock') }}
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
import { useRoute } from 'vue-router'
import type { UserRole } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { confirmNori } from '~/composables/useNoriConfirm'
import { createCustomerMasterLoader } from '~/composables/useMasterSelectLoaders'
import {
  persistedIntField,
  persistedStringField,
  usePersistedListState
} from '~/composables/usePersistedListState'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface CorpCompanyMini {
  id: string
  code: string
  name: string
}

interface CustomerAccRowDto {
  id: string
  role: UserRole
  name: string
  phone: string
  email: string
  customer_name?: string | null
  customer_code?: string | null
  profile_type: 'corp' | 'individual'
  dept_vi: string
  dept_ja: string
  dept_en: string
  status: 'active' | 'pending' | 'locked'
  linked_contracts: Array<{ id: string, model: string }>
}

const route = useRoute()
const { bi, tri, msgText, toast, roleLabel } = useNori()

const rows = ref<CustomerAccRowDto[]>([])
const corpCompanies = ref<CorpCompanyMini[]>([])
const corpFilterSelectRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const corpFilterLoader = createCustomerMasterLoader({
  profileType: () => 'corp',
  valueField: 'code'
})
const totalCount = ref(0)

const filterType = ref('')
const filterCompany = ref('')
const filterRole = ref('')
const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

usePersistedListState(
  'customer-accounts',
  {
    q: persistedStringField(searchKw, ''),
    type: persistedStringField(filterType, '', { allowed: ['', 'corp', 'individual'] }),
    company: persistedStringField(filterCompany, '', {
      aliasQueryKeys: ['code'],
      normalize: v => v.trim().toUpperCase()
    }),
    role: persistedStringField(filterRole, ''),
    status: persistedStringField(filterStatus, '', {
      allowed: ['', 'active', 'pending', 'locked'],
      normalize: v => v.trim().toLowerCase()
    }),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/customer-accounts' }
)

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadCustomerAccounts(signal)
})

async function loadCustomerAccounts(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
    const qs = buildQuery({
      profile_type: filterType.value,
      company_code: filterCompany.value,
      role: filterRole.value,
      status: filterStatus.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: CustomerAccRowDto[]
      corp_companies: CorpCompanyMini[]
      total: number
    }>(`/accounts/customers${qs}`, { signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      rows.value = envelope.data.items
      corpCompanies.value = envelope.data.corp_companies || []
      totalCount.value = envelope.data.total
    }
  } catch {
    // handled by apiRequest
  }
}

function onTypeFilterChange(): void {
  if (filterType.value === 'individual') filterCompany.value = ''
  triggerFilterReload()
}

function onFilterChange(): void {
  triggerFilterReload()
}

onMounted(() => {
  if (route.query.saved === '1') {
    toast('MSG-WEB-S08', 'Success')
  }
  void loadCustomerAccounts()
})

onNoriRealtime(['users', 'customerProfiles', 'customers', 'memberRequests'], () => {
  void loadCustomerAccounts()
  void corpFilterSelectRef.value?.reload()
})

async function approvePendingAccount(row: CustomerAccRowDto): Promise<void> {
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/accounts/customers/${encodeURIComponent(row.id)}`, {
      method: 'PATCH',
      body: { status: 'ACTIVE' }
    })
    if (status === 200 && envelope.ok) {
      await loadCustomerAccounts()
      toast(
        bi(
          `Đã phê duyệt & kích hoạt tài khoản ${row.name} (${row.phone}).`,
          `アカウント ${row.name} (${row.phone}) を承認・有効化しました。`,
          `Approved & activated account ${row.name} (${row.phone}).`
        ),
        'Success'
      )
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function rejectPendingAccount(row: CustomerAccRowDto): Promise<void> {
  const ok = await confirmNori({
    tone: 'danger',
    badge: bi('Từ chối đăng ký', '登録却下', 'Reject Signup'),
    title: bi('Từ chối yêu cầu đăng ký tài khoản này?', 'このアカウント登録申請を却下しますか？', 'Reject this account registration request?'),
    description: bi(
      'Tài khoản sẽ chuyển sang trạng thái Đã khóa và hệ thống sẽ gửi email thông báo kết quả cho người đăng ký.',
      'アカウントは停止状態となり、申請者へ結果通知メールが送信されます。',
      'The account will be marked Locked and a notification email will be sent to the applicant.'
    ),
    items: [`${row.id} · ${row.name} (${row.phone})${row.customer_code ? ` · ${row.customer_code}` : ''}`],
    confirmText: bi('✕ Từ chối tài khoản', '✕ 却下する', '✕ Reject Account')
  })
  if (!ok) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/accounts/customers/${encodeURIComponent(row.id)}`, {
      method: 'PATCH',
      body: { status: 'LOCKED' }
    })
    if (status === 200 && envelope.ok) {
      await loadCustomerAccounts()
      toast('MSG-WEB-S08', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function toggleLock(row: CustomerAccRowDto): Promise<void> {
  const nextUpper = row.status === 'locked' ? 'ACTIVE' : 'LOCKED'
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/accounts/customers/${encodeURIComponent(row.id)}`, {
      method: 'PATCH',
      body: { status: nextUpper }
    })
    if (status === 200 && envelope.ok) {
      await loadCustomerAccounts()
      toast('MSG-WEB-S08', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
