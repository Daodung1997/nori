<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_user_mgmt_title">
          {{ bi('👥 Quản lý Tài khoản', '👥 アカウント管理', '👥 Account Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn btn-primary" data-testid="btn_add_user" to="/admin-accounts/form">
        {{ bi('＋ Tạo Tài khoản nội bộ', '＋ 社内アカウントを登録', '+ Add Internal Account') }}
      </NuxtLink>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[195px]">
          <label>{{ bi('Trạng thái tài khoản', 'ステータス', 'Account Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_user_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="active">{{ bi('Hoạt động', '有効', 'Active') }}</option>
            <option value="locked">{{ bi('Đã khóa', '停止', 'Suspended') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[220px]">
          <label>{{ bi('Tìm Mã đăng nhập / Họ tên / SĐT / Email', 'ログインID・氏名・電話・メール検索', 'Search Login ID / Name / Phone / Email') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_user"
            :placeholder="bi('Nhập DISP-001, SALES-01, ADMIN-01...', 'DISP-001・氏名・メールを入力...', 'Enter DISP-001, SALES-01, ADMIN-01...')"
            maxlength="100"
            v-on="searchInputEvents"
          >
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_users">
          <thead>
            <tr>
              <th>{{ bi('Mã đăng nhập ID', 'ログインID', 'Login ID') }}</th>
              <th>{{ bi('Họ và tên', '氏名', 'Full Name') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Email', 'メールアドレス', 'Email') }}</th>
              <th>{{ bi('Vai trò', '権限・ロール', 'Role') }}</th>
              <th>{{ bi('Phòng ban', '所属部署', 'Department') }}</th>
              <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!users.length">
              <td colspan="8" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="u in users"
              :key="u.id"
              :class="u.status === 'locked' ? 'row-danger' : ''"
            >
              <td class="whitespace-nowrap"><span class="badge info">{{ u.loginId }}</span></td>
              <td class="whitespace-nowrap"><b>{{ u.name }}</b></td>
              <td class="whitespace-nowrap">{{ u.phone || '—' }}</td>
              <td class="whitespace-nowrap">{{ u.email }}</td>
              <td><span class="badge danger">{{ roleLabel('R01') }}</span></td>
              <td class="whitespace-nowrap">{{ tri(u, 'dept') }}</td>
              <td>
                <span v-if="u.status === 'active'" class="badge ok">🟢 {{ bi('Hoạt động', '有効', 'Active') }}</span>
                <span v-else class="badge danger">🔴 {{ bi('Đã khóa', '停止中', 'Locked') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <div class="flex gap-1.5 flex-nowrap">
                  <NuxtLink :to="`/admin-accounts/form?id=${u.id}`" class="btn btn-sm">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <button
                    v-if="u.id !== authAccount?.id || u.status === 'locked'"
                    type="button"
                    class="btn btn-sm"
                    :class="u.status === 'locked' ? 'btn-teal' : 'btn-danger'"
                    @click="toggleLock(u)"
                  >
                    {{ u.status === 'locked' ? bi('🔓 Mở khóa', '🔓 解除', '🔓 Unlock') : bi('🔒 Khóa', '🔒 停止', '🔒 Lock') }}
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
import { onNoriRealtime, useNori } from '~/composables/useNori'
import {
  persistedIntField,
  persistedStringField,
  usePersistedListState
} from '~/composables/usePersistedListState'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface AdminAccRowDto {
  id: string
  loginId: string
  name: string
  phone: string
  email: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  status: 'active' | 'locked'
}

const route = useRoute()
const { authAccount, lang, bi, tri, msgText, toast, roleLabel } = useNori()

const users = ref<AdminAccRowDto[]>([])
const totalCount = ref(0)

const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

usePersistedListState(
  'admin-accounts',
  {
    q: persistedStringField(searchKw, ''),
    status: persistedStringField(filterStatus, '', { allowed: ['', 'active', 'locked'] }),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/admin-accounts' }
)

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadAdmins(signal)
})

async function loadAdmins(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
    const qs = buildQuery({
      status: filterStatus.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: AdminAccRowDto[]
      total: number
    }>(`/accounts/admins${qs}`, { signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      users.value = envelope.data.items
      totalCount.value = envelope.data.total
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  triggerFilterReload()
}

onMounted(() => {
  if (route.query.saved === '1') {
    toast('MSG-WEB-S08', 'Success')
  }
  void loadAdmins()
})

onNoriRealtime(['users'], () => {
  void loadAdmins()
})

async function toggleLock(u: AdminAccRowDto): Promise<void> {
  const nextUpper = u.status === 'locked' ? 'ACTIVE' : 'LOCKED'
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/accounts/admins/${encodeURIComponent(u.id)}`, {
      method: 'PATCH',
      body: { status: nextUpper }
    })
    if (status === 200 && envelope.ok) {
      await loadAdmins()
      toast('MSG-WEB-S08', 'Success')
    } else {
      toast(envelope.message?.[lang.value] || envelope.code || 'MSG-AUTH-E99', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
