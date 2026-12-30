<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_page_title">
          {{ bi('🏢 Quản lý Khách hàng', '🏢 顧客管理', '🏢 Customer Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn btn-primary" data-testid="btn_add_customer" to="/customers/form">
        {{ bi('＋ Tạo Khách hàng mới', '＋ 新規顧客を登録', '+ New Customer') }}
      </NuxtLink>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[190px]">
          <label>{{ bi('Loại khách hàng', '顧客種別', 'Customer Type') }}</label>
          <select v-model="filterType" class="input" data-testid="sel_cus_type_filter" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="corp">{{ bi('Doanh nghiệp', '法人', 'Corporate') }}</option>
            <option value="individual">{{ bi('Cá nhân', '個人', 'Individual') }}</option>
          </select>
        </div>
        <div class="field w-[220px]">
          <label>{{ bi('Mô hình thuê xe', '契約形態', 'Rental Model') }}</label>
          <select v-model="filterModel" class="input" data-testid="sel_contract_model" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="fixed">{{ bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Dedicated Monthly') }}</option>
            <option value="shared">{{ bi('Thuê tháng · Xe chung phòng ban', '月極・部署共有', 'Shared Monthly') }}</option>
            <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[220px]">
          <label>{{ bi('Tìm Tên khách hàng / Mã công ty / SĐT', '顧客名・企業コード・電話番号検索', 'Search Customer / Company Code / Phone') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_cus"
            :placeholder="bi('SAKURA-VN, Tanaka, Takahashi, 098...', '社名・個人名・電話番号で検索...', 'Search SAKURA-VN, Tanaka, Takahashi, 098...')"
            maxlength="100"
            v-on="searchInputEvents"
          >
        </div>
      </div>

      <NoriBulkActionBar
        :count="bulk.selectedCount.value"
        :busy="deletingCustomers"
        :label="bi('Hồ sơ khách hàng đã chọn để xóa hàng loạt', '一括削除する顧客プロフィールを選択中', 'Customer profiles selected for batch deletion')"
        :delete-label="bi(`Xóa ${bulk.selectedCount.value} khách hàng`, `${bulk.selectedCount.value}件の顧客を削除`, `Delete ${bulk.selectedCount.value} Customer(s)`)"
        @clear="bulk.clearSelection"
        @delete-selected="batchDeleteCustomers"
      />

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_customers">
          <thead>
            <tr>
              <th class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  data-testid="chk_select_all_customers"
                  :checked="bulk.allOnPageSelected.value"
                  :indeterminate.prop="bulk.someOnPageSelected.value"
                  :disabled="!rows.length"
                  @change="bulk.toggleAllOnPage"
                >
              </th>
              <th>{{ bi('Mã khách hàng', '顧客コード', 'Customer Code') }}</th>
              <th>{{ bi('Tên khách hàng', '顧客名', 'Customer Name') }}</th>
              <th>{{ bi('Phân loại', '種別', 'Type') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Email', 'メールアドレス', 'Email') }}</th>
              <th class="!text-center">{{ bi('Hợp đồng', '契約一覧', 'Contracts') }}</th>
              <th class="!text-center">{{ bi('Tài khoản trực thuộc', '所属アカウント', 'Affiliated Accounts') }}</th>
              <th class="min-w-[200px]">{{ bi('Ghi chú cho tài xế', '運転手向け注意事項', 'Driver Service Notes') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!rows.length">
              <td colspan="10" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="row in rows"
              :key="row.id"
              :class="[
                bulk.isSelected(row.id) ? 'is-row-selected' : (row.has_expired ? 'row-danger' : (row.has_expiring ? 'row-warn' : ''))
              ]"
            >
              <td class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  :data-testid="`chk_customer_${row.id}`"
                  :checked="bulk.isSelected(row.id)"
                  @change="bulk.toggleOne(row.id)"
                >
              </td>
              <td class="whitespace-nowrap"><span class="badge">{{ row.code }}</span></td>
              <td class="whitespace-nowrap"><b>{{ row.name }}</b></td>
              <td>
                <span v-if="row.type === 'corp'" class="badge info">🏢 {{ bi('Doanh nghiệp', '法人', 'Corporate') }}</span>
                <span v-else class="badge teal">👤 {{ bi('Cá nhân', '個人', 'Individual') }}</span>
              </td>
              <td class="whitespace-nowrap">{{ row.phone || '—' }}</td>
              <td class="whitespace-nowrap">{{ row.email || '—' }}</td>
              <td class="text-center"><b>{{ row.contract_count }}</b></td>
              <td class="text-center">
                <b v-if="row.type === 'corp'">{{ row.account_count }}</b>
                <span v-else class="muted">-</span>
              </td>
              <td>
                <div
                  v-if="tri(row, 'driver_notes')"
                  class="bg-[#FFFBEB] border border-[#FDE68A] rounded-md px-2 py-1.5 text-xs whitespace-pre-line text-[#92400E]"
                >
                  {{ tri(row, 'driver_notes') }}
                </div>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap">
                <div class="flex gap-1.5 flex-nowrap">
                  <NuxtLink
                    :to="`/customers/detail?code=${encodeURIComponent(row.code)}`"
                    class="btn btn-sm btn-primary"
                  >
                    📂 {{ bi('Chi tiết', '詳細', 'Detail') }}
                  </NuxtLink>
                  <NuxtLink
                    :to="`/contracts/form?code=${encodeURIComponent(row.code)}&back=customers`"
                    class="btn btn-sm"
                  >
                    ＋ {{ bi('Hợp đồng', '契約', 'Contract') }}
                  </NuxtLink>
                  <button
                    type="button"
                    class="btn btn-sm btn-danger"
                    :disabled="deletingCustomers"
                    @click="deleteCustomer(row)"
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
import { useRoute } from 'vue-router'
import NoriBulkActionBar from '~/components/nori/NoriBulkActionBar.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { useBulkSelection } from '~/composables/useBulkSelection'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { confirmNori } from '~/composables/useNoriConfirm'
import {
  persistedIntField,
  persistedStringField,
  usePersistedListState
} from '~/composables/usePersistedListState'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'

interface CustomerRowDto {
  id: string
  type: 'corp' | 'individual'
  code: string
  name: string
  phone: string
  email: string
  driver_notes_vi: string
  driver_notes_ja: string
  driver_notes_en: string
  contract_count: number
  account_count: number
  has_expiring: boolean
  has_expired: boolean
}

const route = useRoute()
const { bi, tri, msgText, toast } = useNori()

const rows = ref<CustomerRowDto[]>([])
const totalCount = ref(0)
const deletingCustomers = ref(false)
const rowLabelCache = ref<Record<string, string>>({})

const bulk = useBulkSelection(rows, r => r.id)

const filterType = ref('')
const filterModel = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

usePersistedListState(
  'customers',
  {
    q: persistedStringField(searchKw, ''),
    type: persistedStringField(filterType, '', { allowed: ['', 'corp', 'individual'] }),
    model: persistedStringField(filterModel, '', { allowed: ['', 'fixed', 'shared', 'spot'] }),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/customers' }
)

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadCustomers(signal)
})

function formatCustomerPreview(r: CustomerRowDto): string {
  const parts = [`${r.code} · ${r.name}`]
  if (r.phone) parts.push(r.phone)
  if (r.email) parts.push(r.email)
  return parts.join(' · ')
}

async function loadCustomers(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
    const qs = buildQuery({
      profile_type: filterType.value,
      rental_model: filterModel.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: CustomerRowDto[]
      total: number
    }>(`/customers${qs}`, { signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      rows.value = envelope.data.items
      totalCount.value = envelope.data.total
      const nextCache = { ...rowLabelCache.value }
      for (const r of envelope.data.items) {
        nextCache[r.id] = formatCustomerPreview(r)
      }
      rowLabelCache.value = nextCache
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
  if (route.query.saved === '1') {
    toast('MSG-WEB-S02', 'Success')
  }
  void loadCustomers()
})

onNoriRealtime(['customerProfiles', 'customers', 'users'], () => {
  void loadCustomers()
})

async function deleteCustomer(row: CustomerRowDto): Promise<void> {
  if (deletingCustomers.value) return
  const ok = await confirmNori({
    tone: 'danger',
    title: bi('Xác nhận xóa hồ sơ khách hàng?', '顧客プロフィールを削除しますか？', 'Delete customer profile?'),
    description: msgText('MSG-COM-C01'),
    items: [formatCustomerPreview(row)],
    impactNote: bi(
      'Các hợp đồng trực thuộc sẽ được dọn sạch, còn lịch sử chuyến xe & tài khoản liên kết được gỡ tham chiếu an toàn.',
      '紐づく契約は整理され、運行履歴と関連アカウントは安全に参照解除されます。',
      'Associated contracts will be cleaned up while trip history and user accounts are safely unlinked.'
    )
  })
  if (!ok) return
  deletingCustomers.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/customers/${encodeURIComponent(row.id)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      bulk.removeIds([row.id])
      await loadCustomers()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingCustomers.value = false
  }
}

async function batchDeleteCustomers(): Promise<void> {
  const ids = [...bulk.selectedIds.value]
  if (!ids.length || deletingCustomers.value) return
  const labels = ids.map(id => rowLabelCache.value[id] || id)
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(
      `Xác nhận xóa ${ids.length} khách hàng đã chọn?`,
      `選択した ${ids.length} 件の顧客プロフィールを削除しますか？`,
      `Delete ${ids.length} selected customers?`
    ),
    description: msgText('MSG-COM-C01'),
    items: labels,
    impactNote: bi(
      'Toàn bộ hồ sơ khách hàng được đánh dấu sẽ xóa hàng loạt an toàn và tự động bảo toàn lịch sử chuyến xe.',
      '選択された顧客プロフィールは一括削除され、過去の運行履歴は安全に保持されます。',
      'All selected customer profiles will be batch-deleted safely while preserving historical trip records.'
    )
  })
  if (!ok) return
  deletingCustomers.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest('/customers/batch-delete', {
      method: 'POST',
      body: { ids }
    })
    if (status === 200 && envelope.ok) {
      bulk.clearSelection()
      await loadCustomers()
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingCustomers.value = false
  }
}
</script>
