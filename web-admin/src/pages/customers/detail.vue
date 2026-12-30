<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_cus_detail_title">
          {{ curProfile.type === 'corp' ? `🏢 ${curProfile.name} (${curProfile.code})` : `👤 ${curProfile.name}` }}
        </h1>
        <div class="muted text-[12.5px]">
          {{ bi(
            `${curProfile.type === 'corp' ? 'Khách hàng Doanh nghiệp' : 'Khách hàng Cá nhân'} · ${contractsTotal} hợp đồng · ${accountsTotal} tài khoản`,
            `${curProfile.type === 'corp' ? '法人顧客' : '個人顧客'} · 契約 ${contractsTotal}件 · アカウント ${accountsTotal}名`,
            `${curProfile.type === 'corp' ? 'Corporate Customer' : 'Individual Customer'} · ${contractsTotal} Contract(s) · ${accountsTotal} Account(s)`
          ) }}
        </div>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn" data-testid="lnk_back_cus_list" to="/customers">
        {{ bi('← Quay lại', '← 戻る', '← Back') }}
      </NuxtLink>
      <NuxtLink
        class="btn btn-teal"
        data-testid="btn_add_cus_account"
        :to="`/customer-accounts/form?back=detail&code=${encodeURIComponent(curProfile.code)}`"
      >
        {{ bi('＋ Thêm tài khoản', '＋ アカウント追加', '+ Add Account') }}
      </NuxtLink>
      <NuxtLink
        class="btn btn-primary"
        data-testid="btn_add_cus_contract"
        :to="`/contracts/form?code=${encodeURIComponent(curProfile.code)}&back=detail`"
      >
        {{ bi('＋ Thêm hợp đồng', '＋ 契約を追加', '+ Add Contract') }}
      </NuxtLink>
    </div>

    <div class="flex flex-col gap-[18px]">
      <!-- Block 1: Basic Info -->
      <div class="card card-pad flex items-center justify-between gap-3.5 flex-wrap">
        <div data-testid="crd_cus_basic_info">
          <div class="flex items-center gap-2 flex-wrap">
            <span class="badge" :class="curProfile.type === 'corp' ? 'info' : 'teal'">
              {{ curProfile.type === 'corp' ? bi('🏢 Doanh nghiệp', '🏢 法人', '🏢 Corporate') : bi('👤 Cá nhân', '👤 個人', '👤 Individual') }}
            </span>
            <template v-if="curProfile.type === 'corp'">
              <b>{{ curProfile.code }}</b> ·
            </template>
            <b class="text-[15px]">{{ curProfile.name }}</b>
          </div>
          <div class="flex flex-col gap-1 mt-2 text-[12.5px]">
            <div>
              <span class="muted">{{ bi('Đầu mối liên hệ (ghi chú hồ sơ)', '連絡先メモ（テキスト）', 'Contact Note (Text)') }}:</span>
              <b> {{ curProfile.contact_info || '—' }}</b>
            </div>
            <div v-if="curProfile.type === 'corp'" class="flex items-center gap-1.5 flex-wrap">
              <span class="muted">{{ bi('🔑 Tài khoản có quyền duyệt trên App (Vai trò R03)', '🔑 アプリ承認権限アカウント（ロールR03）', '🔑 App Approver Accounts (Role R03)') }}:</span>
              <template v-if="approverAccounts.length">
                <span
                  v-for="ap in approverAccounts"
                  :key="ap.id"
                  class="badge teal"
                  :title="bi('Quyền duyệt ăn theo Vai trò = Quản lý DN (R03) gắn với công ty này', 'この企業に紐づく法人管理者ロール(R03)により承認権限が付与されます', 'Approval permission is bound to Role R03 + Company')"
                >
                  🔑 {{ ap.name }} ({{ ap.phone }}{{ ap.dept_vi ? ` · ${ap.dept_vi}` : '' }})
                </span>
              </template>
              <span v-else class="badge warn">
                {{ bi('Chưa có tài khoản R03 — Admin duyệt trực tiếp trên Web', 'R03管理者未設定 — Web管理者が直接承認', 'No R03 Manager yet — Web Admin approves directly') }}
              </span>
            </div>
            <div><span class="muted">{{ bi('Địa chỉ', '住所', 'Address') }}:</span> {{ curProfile.address || '—' }}</div>
            <div><span class="muted">{{ bi('Ghi chú', '備考', 'Notes') }}:</span> {{ curProfile.general_note || '—' }}</div>
            <div class="mt-1">
              <span class="muted">{{ bi('Ghi chú phục vụ cho tài xế', '運転手向け注意事項', 'Service Notes for Driver') }}:</span>
              <div
                v-if="drvNotes"
                class="bg-[#FFFBEB] border border-[#FDE68A] rounded-md px-2.5 py-1.5 text-xs whitespace-pre-line text-[#92400E] mt-1"
              >
                {{ drvNotes }}
              </div>
              <span v-else class="muted"> —</span>
            </div>
          </div>
        </div>
        <NuxtLink
          class="btn btn-sm"
          data-testid="btn_edit_cus_profile"
          :to="`/customers/form?code=${encodeURIComponent(curProfile.code)}`"
        >
          {{ bi('✏️ Chỉnh sửa', '✏️ 編集', '✏️ Edit') }}
        </NuxtLink>
      </div>

      <!-- Block 2: Contracts -->
      <div class="card">
        <div class="card-head justify-between">
          <span>{{ bi('Danh sách hợp đồng', '契約一覧', 'Contracts') }}</span>
          <span class="badge info">{{ contractsTotal }}</span>
        </div>
        <div class="table-wrap">
          <table class="tbl tbl-sticky-action" data-testid="tbl_cus_contracts">
            <thead>
              <tr>
                <th>{{ bi('Mã HĐ', '契約ID', 'Contract ID') }}</th>
                <th>{{ bi('Tên gói HĐ', '契約名称', 'Contract Name') }}</th>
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
                <td colspan="14" class="text-center py-6 muted">
                  {{ bi('Chưa có hợp đồng thuê xe nào được đăng ký.', '登録されている契約はありません。', 'No rental contracts registered yet.') }}
                </td>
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
                <td class="max-w-[125px] text-xs leading-snug">{{ c.model === 'spot' ? '—' : weekdaysLabel(c.weekdays) }}</td>
                <td class="whitespace-nowrap text-xs font-semibold">{{ c.fixed_start_time && c.fixed_end_time ? `${c.fixed_start_time}–${c.fixed_end_time}` : '—' }}</td>
                <td class="max-w-[135px] leading-snug">{{ c.driver_name || '—' }}</td>
                <td class="whitespace-nowrap"><b>{{ c.plate_no || '—' }}</b></td>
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
                <td class="text-xs max-w-[180px]">
                  <div class="line-clamp-2" :title="c.contract_note || ''">{{ c.contract_note || '—' }}</div>
                </td>
                <td>
                  <span v-if="c.state_code === 'spot'" class="badge">{{ bi('Theo chuyến', 'スポット', 'Per-Trip') }}</span>
                  <span v-else-if="c.state_code === 'expired'" class="badge danger">🔴 {{ bi('Đã hết hạn', '期間満了', 'Expired') }}</span>
                  <span v-else-if="c.state_code === 'expiring'" class="badge warn">🟡 {{ bi(`Còn ${c.days_left ?? 0} ngày`, `残り${c.days_left ?? 0}日`, `${c.days_left ?? 0}d left`) }}</span>
                  <span v-else class="badge ok">🟢 {{ bi('Đang hiệu lực', '有効', 'Active') }}</span>
                </td>
                <td class="whitespace-nowrap">
                  <div class="flex gap-1.5 flex-nowrap">
                    <NuxtLink :to="`/contracts/form?id=${c.id}&back=detail`" class="btn btn-sm">
                      ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                    </NuxtLink>
                    <NuxtLink :to="`/contracts/form?clone=${c.id}&back=detail`" class="btn btn-sm">
                      📋 {{ bi('Nhân bản', '複製', 'Clone') }}
                    </NuxtLink>
                  </div>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <NoriPagination
          v-model:page="conPage"
          v-model:page-size="conPageSize"
          :total="contractsTotal"
          size-test-id="sel_con_page_size"
          bar-test-id="bar_con_pagination"
        />
      </div>

      <!-- Block 3: Affiliated Accounts -->
      <div class="card">
        <div class="card-head justify-between">
          <span>{{ bi('Tài khoản trực thuộc', '所属アカウント一覧', 'Affiliated Accounts') }}</span>
          <span class="badge teal">{{ accountsTotal }}</span>
        </div>
        <div class="table-wrap">
          <table class="tbl tbl-sticky-action" data-testid="tbl_cus_accounts">
            <thead>
              <tr>
                <th>{{ bi('Mã tài khoản', 'アカウントID', 'Account ID') }}</th>
                <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
                <th>{{ bi('Họ và tên', '氏名', 'Full Name') }}</th>
                <th>{{ bi('Email', 'メールアドレス', 'Email') }}</th>
                <th>{{ bi('Vai trò', '権限・ロール', 'Role') }}</th>
                <th>{{ bi('Phòng ban', '所属部署', 'Department') }}</th>
                <th>{{ bi('Hợp đồng áp dụng', '紐づく契約', 'Linked Contracts') }}</th>
                <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
                <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
              </tr>
            </thead>
            <tbody>
              <tr v-if="!accounts.length">
                <td colspan="9" class="text-center py-6 muted">{{ msgText('MSG-COM-I01') }}</td>
              </tr>
              <tr
                v-for="u in accounts"
                :key="u.id"
                :class="u.status === 'locked' ? 'row-danger' : (u.status === 'pending' ? 'row-warn' : '')"
              >
                <td class="whitespace-nowrap"><b>{{ u.id }}</b></td>
                <td class="whitespace-nowrap"><b>{{ u.phone }}</b></td>
                <td class="whitespace-nowrap"><b>{{ u.name }}</b></td>
                <td class="whitespace-nowrap">{{ u.email }}</td>
                <td>
                  <span
                    class="badge"
                    :class="u.role === 'R03' ? 'teal' : 'info'"
                    :title="u.role === 'R03' ? bi('Có quyền duyệt tài khoản nhân viên R04 & chuyến xe chung của công ty này', '社員アカウント(R04)および共有車両予約の承認権限あり', 'Authorized to approve R04 employee accounts & shared trips for this company') : ''"
                  >
                    {{ u.role === 'R03' ? `🔑 ${roleLabel(u.role)}` : roleLabel(u.role) }}
                  </span>
                </td>
                <td class="whitespace-nowrap">{{ tri(u, 'dept') }}</td>
                <td>
                  <template v-if="u.linked_contracts && u.linked_contracts.length">
                    <NuxtLink
                      v-for="lc in u.linked_contracts"
                      :key="lc.id"
                      :to="`/contracts/form?id=${lc.id}&back=detail`"
                      class="badge mr-1"
                      :class="lc.model === 'shared' ? 'teal' : 'info'"
                    >
                      {{ lc.id }}
                    </NuxtLink>
                  </template>
                  <span v-else class="muted">—</span>
                </td>
                <td>
                  <span v-if="u.status === 'active'" class="badge ok">🟢 {{ bi('Hoạt động', '有効', 'Active') }}</span>
                  <span v-else-if="u.status === 'pending'" class="badge warn">🟡 {{ bi('Chờ phê duyệt', '承認待ち', 'Pending Approval') }}</span>
                  <span v-else class="badge danger">🔴 {{ bi('Đã khóa', '停止中', 'Locked') }}</span>
                </td>
                <td class="whitespace-nowrap">
                  <div class="flex gap-1.5 flex-nowrap">
                    <template v-if="u.status === 'pending'">
                      <button
                        type="button"
                        class="btn btn-sm btn-primary"
                        :data-testid="`btn_approve_detail_acc_${u.id}`"
                        @click="approvePendingAcc(u)"
                      >
                        ✅ {{ bi('Duyệt', '承認', 'Approve') }}
                      </button>
                      <button
                        type="button"
                        class="btn btn-sm btn-danger"
                        :data-testid="`btn_reject_detail_acc_${u.id}`"
                        @click="rejectPendingAcc(u)"
                      >
                        ✕ {{ bi('Từ chối', '却下', 'Reject') }}
                      </button>
                    </template>
                    <NuxtLink
                      :to="`/customer-accounts/form?id=${u.id}&back=detail&code=${encodeURIComponent(curProfile.code)}`"
                      class="btn btn-sm"
                    >
                      ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                    </NuxtLink>
                    <button
                      v-if="u.status !== 'pending'"
                      type="button"
                      class="btn btn-sm"
                      :class="u.status === 'locked' ? 'btn-teal' : 'btn-danger'"
                      @click="toggleAccLock(u)"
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
          v-model:page="accPage"
          v-model:page-size="accPageSize"
          :total="accountsTotal"
          size-test-id="sel_acc_page_size"
          bar-test-id="bar_acc_pagination"
        />
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import type { UserRole } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { confirmNori } from '~/composables/useNoriConfirm'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface DetailProfileDto {
  id: string
  type: 'corp' | 'individual'
  code: string
  name: string
  contact_info: string
  phone: string
  email: string
  address: string
  general_note: string
  driver_notes_vi: string
  driver_notes_ja: string
  driver_notes_en: string
}

interface DetailContractDto {
  id: string
  name: string
  model: 'fixed' | 'shared' | 'spot'
  start_date: string
  end_date: string
  weekdays: string[]
  fixed_start_time: string
  fixed_end_time: string
  default_route?: string
  default_maps_url?: string
  daily_km_limit: number
  excess_km_rate_vnd: number
  contract_note: string
  plate_no?: string | null
  driver_name?: string | null
  assigned_users: Array<{ id: string, name: string }>
  active_staff_count: number
  state_code: string
  days_left?: number | null
}

interface DetailAccountDto {
  id: string
  role: UserRole
  name: string
  phone: string
  email: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  status: 'active' | 'pending' | 'locked'
  linked_contracts: Array<{ id: string, model: string }>
}

const route = useRoute()
const {
  bi,
  tri,
  vnd,
  msgText,
  toast,
  weekdaysLabel,
  roleLabel
} = useNori()

const conPage = ref(1)
const conPageSize = ref(10)
const accPage = ref(1)
const accPageSize = ref(10)

const compCode = computed(() => String(route.query.code || 'SAKURA-VN').toUpperCase())

const curProfile = ref<DetailProfileDto>({
  id: '',
  type: 'corp',
  code: compCode.value,
  name: compCode.value,
  contact_info: '',
  phone: '',
  email: '',
  address: '',
  general_note: '',
  driver_notes_vi: '',
  driver_notes_ja: '',
  driver_notes_en: ''
})

interface ApproverAccountMiniDto {
  id: string
  name: string
  phone: string
  email: string
  dept_vi: string
  status: string
}

const contracts = ref<DetailContractDto[]>([])
const contractsTotal = ref(0)
const accounts = ref<DetailAccountDto[]>([])
const accountsTotal = ref(0)
const approverAccounts = ref<ApproverAccountMiniDto[]>([])

const drvNotes = computed(() => tri(curProfile.value, 'driver_notes'))

function modelLabel(m: string): string {
  if (m === 'fixed') return bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Dedicated Monthly')
  if (m === 'shared') return bi('Thuê tháng · Xe chung phòng ban', '月極・部署共有', 'Shared Monthly')
  return bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental')
}

async function loadCustomerDetail(): Promise<void> {
  try {
    const qs = buildQuery({
      contracts_page: conPage.value,
      contracts_per_page: conPageSize.value,
      accounts_page: accPage.value,
      accounts_per_page: accPageSize.value
    })
    const { status, envelope } = await apiRequest<{
      approver_accounts?: ApproverAccountMiniDto[]
      profile: DetailProfileDto
      contracts_block: { items: DetailContractDto[], total: number }
      accounts_block: { items: DetailAccountDto[], total: number }
    }>(`/customers/${encodeURIComponent(compCode.value)}${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      curProfile.value = envelope.data.profile
      approverAccounts.value = envelope.data.approver_accounts || []
      contracts.value = envelope.data.contracts_block.items
      contractsTotal.value = envelope.data.contracts_block.total
      accounts.value = envelope.data.accounts_block.items
      accountsTotal.value = envelope.data.accounts_block.total
    }
  } catch {
    // handled by apiRequest
  }
}

watch([compCode, conPage, conPageSize, accPage, accPageSize], () => {
  void loadCustomerDetail()
})

onMounted(() => {
  const genCnt = Number(route.query.generated || 0)
  const genYm = String(route.query.ym || '')
  if (route.query.saved_contract === '1' && genCnt > 0) {
    toast(
      bi(
        `Đã tạo hợp đồng mới và tự động sinh ${genCnt} chuyến cố định trong tháng ${genYm}.`,
        `新規契約を作成し、${genYm}の固定配車を${genCnt}件自動生成しました。`,
        `Created contract and auto-generated ${genCnt} fixed trips for ${genYm}.`
      ),
      'Success'
    )
  } else if (route.query.saved_contract === '1') {
    toast('MSG-WEB-S12', 'Success')
  } else if (route.query.saved_acc === '1') {
    toast('MSG-WEB-S08', 'Success')
  } else if (route.query.saved === '1') {
    toast('MSG-WEB-S02', 'Success')
  }
  void loadCustomerDetail()
})

onNoriRealtime(['customerProfiles', 'customers', 'users', 'memberRequests'], () => {
  void loadCustomerDetail()
})

async function approvePendingAcc(u: DetailAccountDto): Promise<void> {
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/accounts/customers/${encodeURIComponent(u.id)}`, {
      method: 'PATCH',
      body: { status: 'ACTIVE' }
    })
    if (status === 200 && envelope.ok) {
      await loadCustomerDetail()
      toast(
        bi(
          `Đã phê duyệt & kích hoạt tài khoản ${u.name} (${u.phone}).`,
          `アカウント ${u.name} (${u.phone}) を承認・有効化しました。`,
          `Approved & activated account ${u.name} (${u.phone}).`
        ),
        'Success'
      )
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function rejectPendingAcc(u: DetailAccountDto): Promise<void> {
  const ok = await confirmNori({
    tone: 'danger',
    badge: bi('Từ chối đăng ký', '登録却下', 'Reject Signup'),
    title: bi('Từ chối yêu cầu đăng ký tài khoản này?', 'このアカウント登録申請を却下しますか？', 'Reject this account registration request?'),
    description: bi(
      'Tài khoản sẽ chuyển sang trạng thái Đã khóa và hệ thống gửi email thông báo kết quả.',
      'アカウントは停止状態となり、結果通知メールが送信されます。',
      'The account will be marked Locked and a notification email will be sent.'
    ),
    items: [`${u.id} · ${u.name} (${u.phone})`],
    confirmText: bi('✕ Từ chối tài khoản', '✕ 却下する', '✕ Reject Account')
  })
  if (!ok) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/accounts/customers/${encodeURIComponent(u.id)}`, {
      method: 'PATCH',
      body: { status: 'LOCKED' }
    })
    if (status === 200 && envelope.ok) {
      await loadCustomerDetail()
      toast('MSG-WEB-S08', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function toggleAccLock(u: DetailAccountDto): Promise<void> {
  const nextUpper = u.status === 'locked' ? 'ACTIVE' : 'LOCKED'
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/accounts/customers/${encodeURIComponent(u.id)}`, {
      method: 'PATCH',
      body: { status: nextUpper }
    })
    if (status === 200 && envelope.ok) {
      await loadCustomerDetail()
      toast('MSG-WEB-S08', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
