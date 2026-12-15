<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_contracts_title">
          {{ bi('📄 Quản lý Hợp đồng', '📄 契約管理', '📄 Contract Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn btn-primary" data-testid="btn_add_contract" to="/contracts/form">
        {{ bi('＋ Tạo Hợp đồng mới', '＋ 新規契約を作成', '+ New Contract') }}
      </NuxtLink>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[175px]">
          <label>{{ bi('Loại khách hàng', '顧客種別', 'Customer Type') }}</label>
          <select v-model="filterType" class="input" data-testid="sel_ct_type" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="corp">{{ bi('Doanh nghiệp', '法人', 'Corporate') }}</option>
            <option value="individual">{{ bi('Cá nhân', '個人', 'Individual') }}</option>
          </select>
        </div>
        <div class="field w-[225px]">
          <label>{{ bi('Mô hình thuê', '契約形態', 'Rental Model') }}</label>
          <select v-model="filterModel" class="input" data-testid="sel_ct_model" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="fixed">{{ bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Dedicated Monthly') }}</option>
            <option value="shared">{{ bi('Thuê tháng · Xe chung phòng ban', '月極・部署共有', 'Shared Monthly') }}</option>
            <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
          </select>
        </div>
        <div class="field w-[190px]">
          <label>{{ bi('Hiệu lực Hợp đồng', '契約ステータス', 'Contract Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_ct_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="active">{{ bi('Đang hiệu lực', '有効', 'Active') }}</option>
            <option value="expiring">{{ bi('Sắp hết hạn', '期限間近', 'Expiring Soon') }}</option>
            <option value="expired">{{ bi('Đã hết hạn', '期限切れ', 'Expired') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[240px]">
          <label>{{ bi('Tìm Mã HĐ / Tên HĐ / Doanh nghiệp / Khách hàng', '契約ID・契約名・法人名・顧客名検索', 'Search Contract ID / Name / Company / Customer') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_ct"
            :placeholder="bi('Nhập mã HĐ, tên hợp đồng, tên doanh nghiệp, tên khách hàng...', '契約ID・契約名称・法人名・顧客名を入力...', 'Enter contract ID, contract name, company, customer...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_contracts">
          <thead>
            <tr>
              <th>{{ bi('Mã HĐ', '契約ID', 'Contract ID') }}</th>
              <th>{{ bi('Tên gói HĐ', '契約名称', 'Contract Name') }}</th>
              <th>{{ bi('Khách hàng', '顧客名', 'Customer') }}</th>
              <th>{{ bi('Phân loại KH', '顧客種別', 'Customer Type') }}</th>
              <th>{{ bi('Mô hình thuê', '契約形態', 'Rental Model') }}</th>
              <th>{{ bi('Thời hạn HĐ', '契約期間', 'Contract Period') }}</th>
              <th>{{ bi('Ngày chạy', '運行曜日', 'Operating Days') }}</th>
              <th>{{ bi('Khung giờ', '時間帯', 'Time Slot') }}</th>
              <th>{{ bi('Tài xế mặc định', '担当運転手', 'Default Driver') }}</th>
              <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
              <th>{{ bi('Tài khoản áp dụng', '対象アカウント', 'Linked Accounts') }}</th>
              <th>{{ bi('Định mức Km/ngày', '基本距離上限', 'Daily Km Limit') }}</th>
              <th>{{ bi('Đơn giá vượt Km', '超過単価', 'Excess Km Rate') }}</th>
              <th class="min-w-[120px]">{{ bi('Ghi chú', '契約備考', 'Notes') }}</th>
              <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!contracts.length">
              <td colspan="16" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="c in contracts"
              :key="c.id"
              :class="c.state_code === 'expiring' ? 'row-warn' : (c.state_code === 'expired' ? 'row-danger' : '')"
            >
              <td class="whitespace-nowrap"><b>{{ c.id }}</b></td>
              <td class="min-w-[140px] max-w-[195px] leading-snug"><b>{{ c.name }}</b></td>
              <td class="min-w-[115px] max-w-[155px] leading-snug">
                <NuxtLink :to="`/customers/detail?code=${encodeURIComponent(c.customer_code)}`" class="font-bold">
                  {{ c.customer_name || c.customer_code }}
                </NuxtLink>
              </td>
              <td>
                <span class="badge" :class="c.customer_type === 'corp' ? 'info' : 'teal'">
                  {{ c.customer_type === 'corp' ? bi('Doanh nghiệp', '法人', 'Corporate') : bi('Cá nhân', '個人', 'Individual') }}
                </span>
              </td>
              <td>
                <span class="badge" :class="c.model === 'fixed' ? 'info' : c.model === 'shared' ? 'teal' : ''">
                  {{ modelLabel(c.model) }}
                </span>
              </td>
              <td class="whitespace-nowrap text-xs leading-snug">
                <template v-if="c.model === 'spot'">—</template>
                <template v-else>
                  <div>{{ c.start_date || '—' }}</div>
                  <div class="muted">→ {{ c.end_date || '—' }}</div>
                </template>
              </td>
              <td class="max-w-[120px] text-xs leading-snug">{{ c.model === 'spot' ? '—' : weekdaysLabel(c.operating_weekdays) }}</td>
              <td class="whitespace-nowrap text-xs font-semibold">{{ c.fixed_start_time && c.fixed_end_time ? `${c.fixed_start_time}–${c.fixed_end_time}` : '—' }}</td>
              <td class="max-w-[130px] leading-snug">{{ c.paired_driver_name || '—' }}</td>
              <td class="whitespace-nowrap"><b>{{ c.paired_vehicle_plate || '—' }}</b></td>
              <td class="max-w-[135px]">
                <span v-if="c.model === 'shared'" class="badge teal">
                  {{ c.active_staff_count }} {{ bi('NV', '名', 'staff') }}
                </span>
                <template v-else-if="c.assigned_users && c.assigned_users.length">
                  <span v-for="u in c.assigned_users" :key="u.id" class="badge info mr-1 mb-0.5">
                    {{ u.name }}
                  </span>
                </template>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap"><b>{{ c.daily_km_limit }} km</b></td>
              <td class="whitespace-nowrap">{{ vnd(c.excess_km_rate_vnd) }}</td>
              <td class="text-xs max-w-[175px]">
                <div class="line-clamp-2" :title="c.contract_note || ''">{{ c.contract_note || '—' }}</div>
              </td>
              <td>
                <span v-if="c.state_code === 'spot'" class="badge">{{ bi('Theo chuyến', 'スポット', 'Per-Trip') }}</span>
                <span v-else-if="c.state_code === 'expired'" class="badge danger">🔴 {{ bi('Đã hết hạn', '期間満了', 'Expired') }}</span>
                <span v-else-if="c.state_code === 'expiring'" class="badge warn">🟡 {{ bi(`Còn ${c.days_remaining ?? 0} ngày`, `残${c.days_remaining ?? 0}日`, `${c.days_remaining ?? 0}d left`) }}</span>
                <span v-else class="badge ok">🟢 {{ bi('Đang hiệu lực', '有効', 'Active') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <div class="flex gap-1.5 flex-nowrap">
                  <NuxtLink :to="`/contracts/form?id=${c.id}`" class="btn btn-sm">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <NuxtLink :to="`/contracts/form?clone=${c.id}`" class="btn btn-sm">
                    📋 {{ bi('Nhân bản', '複製', 'Clone') }}
                  </NuxtLink>
                  <button
                    v-if="c.model === 'fixed'"
                    type="button"
                    class="btn btn-sm btn-teal"
                    @click="generateMonthly(c.id)"
                  >
                    📅 {{ bi('Sinh lịch tháng', '月間配車生成', 'Gen Monthly') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm btn-danger"
                    @click="deleteCon(c.id)"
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
import { onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface ContractRowDto {
  id: string
  customer_code: string
  customer_name: string
  customer_type: 'corp' | 'individual'
  name: string
  model: 'fixed' | 'shared' | 'spot'
  start_date: string
  end_date: string
  state_code: string
  days_remaining?: number | null
  operating_weekdays: string[]
  fixed_start_time: string
  fixed_end_time: string
  paired_driver_name?: string | null
  paired_vehicle_plate?: string | null
  daily_km_limit: number
  excess_km_rate_vnd: number
  contract_note: string
  assigned_users: Array<{ id: string, name: string }>
  active_staff_count: number
}

const route = useRoute()
const {
  TODAY,
  bi,
  vnd,
  msgText,
  toast,
  weekdaysLabel
} = useNori()

const contracts = ref<ContractRowDto[]>([])
const totalCount = ref(0)

const filterType = ref('')
const filterModel = ref('')
const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

let searchTimer: ReturnType<typeof setTimeout> | null = null

function modelLabel(m: string): string {
  if (m === 'fixed') return bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Dedicated Monthly')
  if (m === 'shared') return bi('Thuê tháng · Xe chung phòng ban', '月極・部署共有', 'Shared Monthly')
  return bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental')
}

async function loadContracts(): Promise<void> {
  try {
    const qs = buildQuery({
      profile_type: filterType.value,
      rental_model: filterModel.value,
      status: filterStatus.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: ContractRowDto[]
      total: number
    }>(`/contracts${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      contracts.value = envelope.data.items
      totalCount.value = envelope.data.total
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  page.value = 1
  void loadContracts()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadContracts()
  }, 250)
}

watch([page, pageSize], () => {
  void loadContracts()
})

onMounted(() => {
  if (route.query.saved === '1' || route.query.saved_contract === '1') {
    toast('MSG-WEB-S12', 'Success')
  }
  const initCode = String(route.query.code || '').trim()
  if (initCode) searchKw.value = initCode
  void loadContracts()
})

onNoriRealtime(['customers', 'customerProfiles', 'drivers', 'vehicles'], () => {
  void loadContracts()
})

async function generateMonthly(contractId: string): Promise<void> {
  const ym = TODAY.slice(0, 7)
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<{ generated_count: number }>(
      `/contracts/${encodeURIComponent(contractId)}/generate-monthly-bookings`,
      {
        method: 'POST',
        body: { year_month: ym }
      }
    )
    if (status === 200 && envelope.ok && envelope.data) {
      toast(
        bi(
          `Đã sinh ${envelope.data.generated_count} chuyến cố định trong tháng ${ym}.`,
          `${ym}の固定配車を${envelope.data.generated_count}件自動生成しました。`,
          `Generated ${envelope.data.generated_count} fixed trips for ${ym}.`
        ),
        'Success'
      )
    } else {
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : (envelope.code || 'MSG-CUS-E02'),
        'Error'
      )
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function deleteCon(contractId: string): Promise<void> {
  if (import.meta.client && !window.confirm(msgText('MSG-COM-C01'))) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/contracts/${encodeURIComponent(contractId)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      await loadContracts()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
