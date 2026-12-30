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
            v-on="searchInputEvents"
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
              <th>{{ bi('Định mức Km (HĐ)', '契約距離上限', 'Km Quota') }}</th>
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
              <td class="min-w-[155px] max-w-[230px] leading-snug">
                <b>{{ c.name }}</b>
                <div v-if="c.default_route" class="mt-0.5 text-[11px] text-slate-600 flex flex-wrap items-center gap-1">
                  <span class="truncate max-w-[185px]" :title="c.default_route">📍 {{ c.default_route }}</span>
                  <a
                    v-if="c.default_maps_url && c.default_maps_url.startsWith('http')"
                    :href="c.default_maps_url"
                    target="_blank"
                    rel="noopener noreferrer"
                    class="text-blue-700 font-bold hover:underline shrink-0"
                  >
                    🗺️ Maps
                  </a>
                </div>
              </td>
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
              <td class="whitespace-nowrap leading-snug">
                <template v-if="c.model === 'spot' && (!c.monthly_km_limit || c.monthly_km_limit <= 0)">
                  <b>{{ c.daily_km_limit }} km/ngày</b>
                  <div class="text-[11px] muted">{{ bi('Tính theo chuyến', 'スポット実走', 'Per-trip actual') }}</div>
                </template>
                <template v-else>
                  <b>{{ (c.monthly_km_limit || 0).toLocaleString('en-US') }} km/tháng</b>
                  <div class="text-[11px] muted">{{ c.daily_km_limit }} km/ngày</div>
                </template>
              </td>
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
                  <button
                    v-if="c.model === 'fixed' && c.state_code !== 'expired'"
                    type="button"
                    class="btn btn-sm"
                    :title="bi('Sinh thêm lịch điều phối theo tháng', '月間配車を追加生成', 'Generate monthly trips')"
                    @click="openGenMonthModal(c)"
                  >
                    📅 {{ bi('Sinh lịch', '月間配車', 'Gen Month') }}
                  </button>
                  <NuxtLink :to="`/contracts/form?id=${c.id}`" class="btn btn-sm">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <NuxtLink :to="`/contracts/form?clone=${c.id}`" class="btn btn-sm">
                    📋 {{ bi('Nhân bản', '複製', 'Clone') }}
                  </NuxtLink>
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

    <div
      v-if="genModalContract"
      class="fixed inset-0 z-50 flex items-center justify-center bg-black/45 p-4"
      @click.self="genModalContract = null"
    >
      <div class="card w-full max-w-md p-5 shadow-xl">
        <div class="flex items-center justify-between border-b border-[var(--nr-border)] pb-3 mb-4">
          <h3 class="text-base font-bold">
            📅 {{ bi('Sinh lịch điều phối theo tháng', '月間固定配車の生成', 'Generate Monthly Fixed Schedule') }}
          </h3>
          <button type="button" class="btn btn-sm" @click="genModalContract = null">✕</button>
        </div>

        <div class="text-xs leading-relaxed mb-3 p-2.5 rounded bg-slate-50 border border-[var(--nr-border)]">
          <div><b>{{ genModalContract.id }}</b> — {{ genModalContract.name }}</div>
          <div class="muted mt-0.5">
            {{ bi('Hiệu lực HĐ:', '契約期間:', 'Period:') }}
            <b>{{ genModalContract.start_date }} → {{ genModalContract.end_date }}</b>
          </div>
          <div class="muted mt-0.5">
            💡 {{ bi('Hệ thống tự động sinh cuốn chiếu 2 tháng gần nhất và tự sinh khi xem Lưới 30 ngày các tháng tương lai. Bạn cũng có thể chủ động sinh trước tháng bất kỳ tại đây.', '直近2ヶ月分および30日グリッド参照時に自動生成されますが、任意の月を事前生成することも可能です。', 'The system auto-generates a rolling 2-month window and on-demand when viewing future 30-day grids. You can also pre-generate any specific month here.') }}
          </div>
        </div>

        <div class="field mb-4">
          <label class="font-semibold">{{ bi('Chọn tháng cần sinh lịch (YYYY-MM)', '対象月を選択 (YYYY-MM)', 'Target Month (YYYY-MM)') }}</label>
          <input
            v-model="genTargetYm"
            type="month"
            class="input"
            :min="genModalContract.start_date ? genModalContract.start_date.slice(0, 7) : undefined"
            :max="genModalContract.end_date ? genModalContract.end_date.slice(0, 7) : undefined"
          >
        </div>

        <div class="flex justify-end gap-2">
          <button type="button" class="btn" :disabled="genLoading" @click="genModalContract = null">
            {{ bi('Đóng', '閉じる', 'Close') }}
          </button>
          <button
            type="button"
            class="btn btn-primary"
            :disabled="genLoading || !genTargetYm"
            @click="submitGenMonthly"
          >
            {{ genLoading ? bi('Đang sinh...', '生成中...', 'Generating...') : bi('⚡ Sinh lịch tháng này', '⚡ この月の配車を生成', '⚡ Generate Month') }}
          </button>
        </div>
      </div>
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
import { apiRequest, buildQuery } from '~/lib/noriApi'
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
  default_route?: string
  default_maps_url?: string
  paired_driver_name?: string | null
  paired_vehicle_plate?: string | null
  daily_km_limit: number
  monthly_km_limit?: number
  excess_km_rate_vnd: number
  contract_note: string
  assigned_users: Array<{ id: string, name: string }>
  active_staff_count: number
}

const route = useRoute()
const {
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

usePersistedListState(
  'contracts',
  {
    q: persistedStringField(searchKw, '', { aliasQueryKeys: ['code'] }),
    type: persistedStringField(filterType, '', { allowed: ['', 'corp', 'individual'] }),
    model: persistedStringField(filterModel, '', { allowed: ['', 'fixed', 'shared', 'spot'] }),
    status: persistedStringField(filterStatus, '', { allowed: ['', 'active', 'expiring', 'expired'] }),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/contracts', extraFlashQueryKeys: ['ym'] }
)

const genModalContract = ref<ContractRowDto | null>(null)
const genTargetYm = ref('')
const genLoading = ref(false)

function openGenMonthModal(c: ContractRowDto): void {
  genModalContract.value = c
  const now = new Date()
  const nextM = new Date(now.getFullYear(), now.getMonth() + 1, 1)
  const defaultYm = `${nextM.getFullYear()}-${String(nextM.getMonth() + 1).padStart(2, '0')}`
  const minYm = c.start_date ? c.start_date.slice(0, 7) : defaultYm
  const maxYm = c.end_date ? c.end_date.slice(0, 7) : '2099-12'
  genTargetYm.value = defaultYm < minYm ? minYm : (defaultYm > maxYm ? maxYm : defaultYm)
}

async function submitGenMonthly(): Promise<void> {
  if (!genModalContract.value || !genTargetYm.value) return
  genLoading.value = true
  try {
    const cid = genModalContract.value.id
    const ym = genTargetYm.value
    const { status, envelope } = await apiRequest<{
      generated_count: number
    }>(`/contracts/${encodeURIComponent(cid)}/generate-monthly-bookings`, {
      method: 'POST',
      body: { year_month: ym }
    })
    if (status === 200 && envelope.ok && envelope.data) {
      const cnt = envelope.data.generated_count
      if (cnt > 0) {
        toast(
          bi(
            `Đã sinh thêm ${cnt} chuyến cố định cho HĐ ${cid} trong tháng ${ym}.`,
            `契約 ${cid} の ${ym} 分として ${cnt} 件の固定配車を生成しました。`,
            `Generated ${cnt} fixed trips for contract ${cid} in ${ym}.`
          ),
          'Success'
        )
      } else {
        toast(
          bi(
            `Tháng ${ym} của HĐ ${cid} đã có đủ lịch (không có ngày mới cần sinh thêm).`,
            `契約 ${cid} の ${ym} 分は既に作成済みです。`,
            `Schedule for ${cid} in ${ym} is already up to date.`
          ),
          'Info'
        )
      }
      genModalContract.value = null
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    genLoading.value = false
  }
}

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadContracts(signal)
})

function modelLabel(m: string): string {
  if (m === 'fixed') return bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Dedicated Monthly')
  if (m === 'shared') return bi('Thuê tháng · Xe chung phòng ban', '月極・部署共有', 'Shared Monthly')
  return bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental')
}

async function loadContracts(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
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
    }>(`/contracts${qs}`, { signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      contracts.value = envelope.data.items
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
  const genCnt = Number(route.query.generated || 0)
  const genYm = String(route.query.ym || '')
  if ((route.query.saved === '1' || route.query.saved_contract === '1') && genCnt > 0) {
    toast(
      bi(
        `Đã tạo hợp đồng mới và tự động sinh cuốn chiếu ${genCnt} chuyến cố định (${genYm}).`,
        `新規契約を作成し、${genYm}の固定配車を${genCnt}件自動生成しました。`,
        `Created contract and auto-generated ${genCnt} rolling fixed trips (${genYm}).`
      ),
      'Success'
    )
  } else if (route.query.saved === '1' || route.query.saved_contract === '1') {
    toast('MSG-WEB-S12', 'Success')
  }
  void loadContracts()
})

onNoriRealtime(['customers', 'customerProfiles', 'drivers', 'vehicles'], () => {
  void loadContracts()
})
</script>
