<template>
  <main class="nr-page narrow">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_cus_user_form_title">
          {{ curUserId ? bi('✏️ Sửa Tài khoản Khách hàng', '✏️ 顧客アカウント編集', '✏️ Edit Customer Account') : bi('🪪 Tạo Tài khoản Khách hàng', '🪪 顧客アカウント登録', '🪪 Create Customer Account') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn" data-testid="lnk_back_cus_users" :to="backUrl">
        <ArrowLeft class="w-4 h-4 shrink-0" />
        <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
      </NuxtLink>
    </div>

    <div class="card card-pad nr-form-card flex flex-col gap-4">
      <div class="font-extrabold text-[15px] text-[#1E3A8A] border-b border-[var(--nr-border)] pb-2.5">
        {{ bi('Thông tin tài khoản Khách hàng', '顧客アカウント情報', 'Customer Account Details') }}
      </div>

      <NoriFormLoading :loading="loadingCusUser" :submitting="savingCusUser" :rows="4">
      <div class="form-grid">
        <div class="field">
          <label class="req">{{ bi('Vai trò khách hàng', '顧客ロール・権限', 'Customer Role') }}</label>
          <select v-model="form.role" class="input" data-testid="sel_cus_user_role" @change="onRoleChange">
            <option value="R03">{{ bi('🔑 Quản lý doanh nghiệp (Có quyền duyệt R03)', '🔑 法人管理者（承認権限 R03）', '🔑 Corporate Manager (Approver R03)') }}</option>
            <option value="R04">{{ bi('Nhân viên doanh nghiệp (R04)', '法人社員 (R04)', 'Corporate Staff (R04)') }}</option>
            <option value="R05">{{ bi('Khách hàng cá nhân (R05)', '個人顧客 (R05)', 'Individual Customer (R05)') }}</option>
          </select>
          <div v-if="form.role === 'R03'" class="text-[11.5px] text-[#0F766E] font-medium mt-1">
            🔑 {{ bi('Quyền duyệt ăn theo Vai trò R03 + Mã công ty (được duyệt nhân viên mới & chuyến xe chung trên App). Ô Phòng ban/Chức vụ bên dưới chỉ là nhãn hiển thị.', '承認権限はロールR03＋企業コードに紐づきます（部署・役職欄は表示用ラベルです）。', 'Approval rights bind to Role R03 + Company Code (Department/Title below is a display label only).') }}
          </div>
        </div>

        <div v-if="!isInd" class="field">
          <label class="req">{{ bi('Mã công ty khách hàng', '企業コード・企業名', 'Customer Company') }}</label>
          <NoriMasterSelect
            ref="corpSelectRef"
            v-model="form.companyCode"
            :fetch-page="corpMasterLoader.fetchPage"
            :resolve-selected="corpMasterLoader.resolveSelected"
            :initial-option="selectedCorpOption"
            :invalid="Boolean(err('companyCode'))"
            :placeholder="bi('-- Chọn mã - tên công ty khách hàng --', '-- 企業コード - 企業名を選択 --', '-- Select company code - name --')"
            :search-placeholder="bi('Tìm theo mã công ty, tên, SĐT, email...', '企業コード・社名・電話・メールで検索...', 'Search company code, name, phone, email...')"
            test-id="inp_cus_user_company"
            @change="onCompanyMasterChange"
            @blur="touch('companyCode')"
          />
          <div v-if="err('companyCode')" class="field-error">{{ err('companyCode') }}</div>
        </div>

        <div class="field" :class="{ full: isInd }">
          <label class="req">{{ bi('Họ và tên', '氏名', 'Full Name') }}</label>
          <input
            v-model="form.name"
            name="nori_cus_acc_full_name"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('name')) }"
            data-testid="inp_cus_user_name"
            :placeholder="bi('Nhập họ và tên', '氏名を入力', 'Enter full name')"
            maxlength="100"
            @input="touch('name')"
            @blur="touch('name')"
          >
          <div v-if="err('name')" class="field-error">{{ err('name') }}</div>
        </div>

        <div class="field">
          <label class="req">{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</label>
          <input
            v-model="form.phone"
            name="nori_cus_acc_phone"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('phone')) }"
            data-testid="inp_cus_user_phone"
            placeholder="090xxxxxxx"
            maxlength="11"
            @input="onCusUserUniqueInput('phone')"
            @blur="touch('phone')"
          >
          <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
        </div>

        <div class="field">
          <label class="req">{{ bi('Email', 'メールアドレス', 'Email') }}</label>
          <input
            v-model="form.email"
            type="email"
            name="nori_cus_acc_email"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('email')) }"
            data-testid="inp_cus_user_email"
            placeholder="user@company.vn"
            maxlength="100"
            @input="onCusUserUniqueInput('email')"
            @blur="touch('email')"
          >
          <div v-if="err('email')" class="field-error">{{ err('email') }}</div>
        </div>

        <div v-if="!isInd" class="field">
          <label>{{ bi('Phòng ban / Chức vụ (Nhãn hiển thị)', '部署・役職（表示ラベル）', 'Department / Title (Display Label)') }}</label>
          <input
            v-model="form.dept"
            class="input"
            data-testid="inp_cus_user_dept"
            :placeholder="bi('VD: Trưởng phòng Hành chính / Phòng Kinh doanh', '例: 総務部長・営業部', 'e.g. Admin Manager / Sales Dept')"
            maxlength="100"
          >
        </div>

        <div v-if="curUserId" class="field">
          <label class="req">{{ bi('Trạng thái tài khoản', 'アカウント状態', 'Account Status') }}</label>
          <select v-model="form.status" class="input" data-testid="sel_cus_user_status">
            <option value="active">{{ bi('🟢 Hoạt động (Đã phê duyệt)', '🟢 有効（承認済）', '🟢 Active (Approved)') }}</option>
            <option value="pending">{{ bi('🟡 Chờ phê duyệt', '🟡 承認待ち', '🟡 Pending Approval') }}</option>
            <option value="locked">{{ bi('🔴 Đã khóa / Từ chối', '🔴 停止 / 却下', '🔴 Locked / Rejected') }}</option>
          </select>
        </div>

        <div class="field" :class="{ full: isInd }">
          <div class="flex items-center justify-between gap-2">
            <label>
              {{ curUserId
                ? bi('Đổi mật khẩu mới (Tùy chọn)', '新しいパスワード（任意）', 'Change Password (Optional)')
                : bi('Mật khẩu khởi tạo lần đầu', '初期パスワード', 'Initial Password') }}
            </label>
            <button
              type="button"
              class="text-[11.5px] font-bold text-[#1D4ED8] hover:underline bg-transparent border-0 p-0 cursor-pointer"
              data-testid="btn_gen_cus_user_pw"
              @click="fillRandomPassword"
            >
              🎲 {{ bi('Tự sinh mật khẩu', '自動生成', 'Auto-generate') }}
            </button>
          </div>
          <div class="nr-pw-wrap">
            <input
              v-model="form.password"
              :type="resolveSafeManagementSecretInputType(showPw, pwFocused, form.password)"
              name="nori_cus_acc_optional_secret"
              autocomplete="new-password"
              data-lpignore="true"
              data-1p-ignore="true"
              data-form-type="other"
              class="input !pr-10"
              :class="{ invalid: Boolean(err('password')) }"
              data-testid="inp_cus_user_password"
              :placeholder="curUserId
                ? bi('Để trống nếu giữ nguyên mật khẩu hiện tại', '変更しない場合は空欄', 'Leave blank to keep current password')
                : bi('Để trống hệ thống tự sinh & gửi qua Email', '空欄の場合は自動生成してメール送信', 'Leave blank to auto-generate & email')"
              maxlength="64"
              @mousedown="pwFocused = true"
              @focus="pwFocused = true"
              @input="touch('password')"
              @blur="pwFocused = false; touch('password')"
            >
            <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showPw = !showPw">
              {{ showPw ? '🙈' : '👁' }}
            </button>
          </div>
          <div v-if="err('password')" class="field-error">{{ err('password') }}</div>
          <div v-else-if="!curUserId" class="text-[11.5px] text-[#0F766E] font-medium">
            📧 {{ bi('Hệ thống tự động gửi tài khoản (SĐT/Email) kèm mật khẩu lần đầu về Email khách hàng.', '登録メールアドレス宛にログイン情報と初期パスワードが自動送信されます。', 'Login credentials and initial password will be emailed automatically to the customer.') }}
          </div>
        </div>

        <template v-if="isInd">
          <div class="field full">
            <label>{{ bi('Địa chỉ', '住所', 'Address') }}</label>
            <input
              v-model="form.address"
              class="input"
              data-testid="inp_cus_user_address"
              :placeholder="bi('VD: KCN Thăng Long, Hà Nội', '例: ハノイ・タンロン工業団地', 'e.g. Thang Long IP, Hanoi')"
              maxlength="255"
            >
          </div>
          <div class="field full">
            <label>{{ bi('Ghi chú', '備考', 'Notes') }}</label>
            <textarea
              v-model="form.note"
              class="input"
              data-testid="txa_cus_user_note"
              rows="2"
              :placeholder="bi('Nhập ghi chú về khách hàng (nếu có)...', '顧客に関する備考を入力（任意）...', 'Enter customer notes (optional)...')"
              maxlength="500"
            />
          </div>
          <div class="field full">
            <label>{{ bi('📌 Ghi chú phục vụ cho tài xế', '📌 運転手向け注意事項', '📌 Service Notes for Driver') }}</label>
            <textarea
              v-model="form.driverNotes"
              class="input"
              data-testid="txa_cus_user_driver_notes"
              rows="3"
              :placeholder="bi('VD: Không mở nhạc, điều hòa 25°C, đón cổng B...', '例: 音楽オフ・エアコン25℃・Bゲート迎え...', 'e.g. No music, AC 25°C, Gate B pickup...')"
              maxlength="500"
            />
          </div>
        </template>
      </div>

      <div v-if="isInd && !curUserId" class="pt-3.5 border-t border-dashed border-[var(--nr-border)]">
        <label class="flex items-center gap-2 cursor-pointer text-[13.5px] font-extrabold text-[#1E3A8A] bg-[#EFF6FF] border border-[#BFDBFE] px-3 py-2.5 rounded-lg">
          <input v-model="form.autoContract" type="checkbox" data-testid="chk_cu_auto_contract" class="w-4 h-4 accent-[var(--nr-primary)]">
          <span>{{ bi('📄 Tạo kèm Hợp đồng thuê xe', '📄 初回契約を同時作成', '📄 Also create Rental Contract') }}</span>
        </label>
        <div v-if="form.autoContract" class="form-grid mt-3 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-[10px] p-3.5">
          <div class="field">
            <label class="req">{{ bi('Mô hình thuê', '契約形態', 'Rental Model') }}</label>
            <select v-model="form.conModel" class="input" data-testid="sel_cu_con_model">
              <option value="fixed">{{ bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Monthly · Dedicated Car') }}</option>
              <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
            </select>
          </div>
          <div class="field">
            <label>{{ bi('Định mức Km / ngày', '基本距離上限 (km)', 'Daily Km Limit') }}</label>
            <NoriNumberInput v-model="form.conLimit" class="input" data-testid="inp_cu_con_limit" />
          </div>
          <template v-if="form.conModel !== 'spot'">
            <div class="field">
              <label class="req">{{ bi('Ngày bắt đầu HĐ', '契約開始日', 'Contract Start Date') }}</label>
              <NoriDatePicker v-model="form.conStart" test-id="inp_cu_con_start" />
            </div>
            <div class="field">
              <label class="req">{{ bi('Ngày kết thúc HĐ', '契約終了日', 'Contract End Date') }}</label>
              <NoriDatePicker v-model="form.conEnd" test-id="inp_cu_con_end" />
            </div>
            <div class="field">
              <label class="req">{{ bi('Giờ đón cố định', '固定開始時刻', 'Fixed Start Time') }}</label>
              <NoriTimePicker v-model="form.conFixedStart" test-id="inp_cu_fixed_start" />
            </div>
            <div class="field">
              <label class="req">{{ bi('Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time') }}</label>
              <NoriTimePicker v-model="form.conFixedEnd" test-id="inp_cu_fixed_end" />
            </div>
            <div class="field full">
              <label class="req">{{ bi('Các ngày chạy cố định trong tuần', '運行曜日（複数選択可）', 'Operating Weekdays (Select Days)') }}</label>
              <div class="flex gap-1.5 flex-wrap p-2 bg-white border border-[var(--nr-border)] rounded-lg" data-testid="grp_cu_weekdays">
                <label
                  v-for="wd in WEEKDAYS_META"
                  :key="wd.key"
                  class="inline-flex items-center gap-1 px-2.5 py-1 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-xs font-bold"
                >
                  <input v-model="form.conWeekdays" type="checkbox" :value="wd.key" class="accent-[var(--nr-primary)]">
                  <span>{{ bi(wd.vi, wd.ja, wd.en) }}</span>
                </label>
              </div>
            </div>
          </template>
        </div>
      </div>
      </NoriFormLoading>

      <div class="nr-form-actions">
        <NuxtLink class="btn nr-btn-cancel" data-testid="btn_cancel_cus_user" :to="backUrl">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_save_cus_user" :disabled="loadingCusUser || savingCusUser" @click="saveCusUser">
          <Loader2 v-if="savingCusUser" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingCusUser ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu tài khoản', 'アカウントを保存', 'Save Account') }}</span>
        </button>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Loader2, Save, X } from 'lucide-vue-next'
import type { UserRole } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import {
  isValidEmailFormat,
  isValidPhoneFormat,
  resolveSafeManagementSecretInputType,
  sanitizeUniqueEmail,
  sanitizeUniquePhone,
  useFormValidation
} from '~/composables/useFormValidation'
import { createCustomerMasterLoader } from '~/composables/useMasterSelectLoaders'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect, { type MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'

interface CorpOptionDto {
  id: string
  code: string
  name: string
}

interface LoadedCustomerAccountDto {
  id: string
  role: UserRole
  full_name: string
  phone: string
  email: string
  customer_profile_id?: string | null
  customer_code: string
  dept_vi: string
  address: string
  general_note: string
  driver_notes_vi: string
  status?: string
}

const route = useRoute()
const router = useRouter()
const {
  TODAY,
  addMonthsIso,
  WEEKDAYS_META,
  lang,
  bi,
  msgText,
  toast,
  isValidPassword,
  generateInitialPassword,
  toastAccountEmailNotice
} = useNori()

const curUserId = computed(() => String(route.query.id || '').trim() || null)
const presetCode = computed(() => String(route.query.code || '').trim().toUpperCase())
const fromDetail = computed(() => route.query.back === 'detail')

const corpCompanies = ref<CorpOptionDto[]>([])
const selectedCorpOption = ref<MasterSelectOption | null>(null)
const corpSelectRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const corpMasterLoader = createCustomerMasterLoader({
  profileType: () => 'corp',
  valueField: 'code'
})
const loadedAccount = ref<LoadedCustomerAccountDto | null>(null)

const showPw = ref(false)
const pwFocused = ref(false)

const form = reactive({
  role: 'R03' as UserRole,
  companyCode: '',
  name: '',
  phone: '',
  email: '',
  password: '',
  dept: '',
  status: 'active' as 'active' | 'pending' | 'locked',
  address: '',
  note: '',
  driverNotes: '',
  autoContract: false,
  conModel: 'fixed' as 'fixed' | 'spot',
  conLimit: 100,
  conStart: TODAY,
  conEnd: addMonthsIso(TODAY, 12),
  conFixedStart: '07:30',
  conFixedEnd: '17:30',
  conWeekdays: ['mon', 'tue', 'wed', 'thu', 'fri'] as string[]
})

const isInd = computed(() => form.role === 'R05')

const backUrl = computed(() => {
  if (fromDetail.value) {
    const cc = (form.companyCode || presetCode.value || '').toUpperCase()
    if (cc) return `/customers/detail?code=${encodeURIComponent(cc)}`
  }
  return '/customer-accounts'
})

const loadingCusUser = ref(false)

async function loadInitialCorpDefault(targetCode: string): Promise<string> {
  const clean = targetCode.trim().toUpperCase()
  if (clean) {
    const resolved = await corpMasterLoader.resolveSelected(clean)
    if (resolved && resolved.meta?.type === 'corp') {
      selectedCorpOption.value = resolved
      return resolved.value
    }
  }
  const firstPage = await corpMasterLoader.fetchPage({
    page: 1,
    perPage: 30,
    q: '',
    currentValue: ''
  })
  corpCompanies.value = firstPage.items.map(it => ({
    id: String(it.meta?.id || ''),
    code: it.value,
    name: String(it.meta?.name || it.label)
  }))
  if (firstPage.items[0]) {
    selectedCorpOption.value = firstPage.items[0]
    return firstPage.items[0].value
  }
  return ''
}

function onCompanyMasterChange(_val: string, opt: MasterSelectOption | null): void {
  selectedCorpOption.value = opt
  onCusUserUniqueInput('companyCode')
}

function onRoleChange(): void {
  if (form.role !== 'R05' && !form.companyCode) {
    void (async () => {
      form.companyCode = await loadInitialCorpDefault(presetCode.value)
    })()
  }
}

async function initForm(): Promise<void> {
  resetValidation()
  form.password = ''
  loadingCusUser.value = true
  try {
    if (curUserId.value) {
      const accRes = await apiRequest<LoadedCustomerAccountDto>(
        `/accounts/customers/${encodeURIComponent(curUserId.value)}`
      )
      if (accRes.status === 200 && accRes.envelope.ok && accRes.envelope.data) {
        const u = accRes.envelope.data
        loadedAccount.value = u
        form.role = (['R03', 'R04', 'R05'].includes(u.role) ? u.role : 'R04') as UserRole
        if (form.role === 'R05') {
          form.companyCode = u.customer_code || ''
        } else {
          form.companyCode = await loadInitialCorpDefault(u.customer_code || presetCode.value)
        }
        form.name = u.full_name || ''
        form.phone = u.phone || ''
        form.email = u.email || ''
        form.dept = u.dept_vi || ''
        form.status = (['active', 'pending', 'locked'].includes(String(u.status || '').toLowerCase())
          ? String(u.status).toLowerCase()
          : 'active') as 'active' | 'pending' | 'locked'
        form.address = u.address || ''
        form.note = u.general_note || ''
        form.driverNotes = u.driver_notes_vi || ''
        return
      }
    }

    const resolvedCode = await loadInitialCorpDefault(presetCode.value)
    form.role = presetCode.value && resolvedCode.toUpperCase() === presetCode.value ? 'R04' : 'R03'
    form.companyCode = resolvedCode
  } catch {
    // handled by apiRequest
  } finally {
    if (curUserId.value) {
      form.password = ''
    }
    loadingCusUser.value = false
    await nextTick()
    if (curUserId.value) {
      form.password = ''
    }
    resetValidation()
  }
}

onMounted(() => {
  void initForm()
})

onNoriRealtime(['customerProfiles', 'customers'], () => {
  void corpSelectRef.value?.reload()
})

type CusAccField = 'companyCode' | 'name' | 'phone' | 'email' | 'password'

const { touch, err, setRemoteError, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<CusAccField>(() => {
  const ind = form.role === 'R05'
  const ccode = form.companyCode.trim().toUpperCase()
  const name = form.name.trim()
  const phone = form.phone.trim()
  const email = form.email.trim()
  const pw = form.password

  return {
    companyCode: !ind && !ccode
      ? msgText('MSG-COM-E02', ['Mã công ty khách hàng', '企業コード', 'Customer Company Code'])
      : '',
    name: !name
      ? msgText('MSG-COM-E02', ['Họ và tên', '氏名', 'Full Name'])
      : '',
    phone: !phone
      ? msgText('MSG-COM-E02', ['Số điện thoại', '電話番号', 'Phone Number'])
      : !isValidPhoneFormat(phone)
        ? msgText('MSG-COM-E04')
        : '',
    email: !email
      ? msgText('MSG-COM-E02', ['Email', 'メールアドレス', 'Email'])
      : !isValidEmailFormat(email)
        ? msgText('MSG-COM-E03')
        : '',
    password: pw && !isValidPassword(pw)
      ? msgText('MSG-AUTH-E05')
      : ''
  }
}, {
  isHydrating: () => loadingCusUser.value
})

function fillRandomPassword(): void {
  form.password = generateInitialPassword()
  showPw.value = true
  touch('password')
}

function onCusUserUniqueInput(f: CusAccField): void {
  touch(f)
  scheduleRemoteUniqueCheck(
    () => ({
      phone: sanitizeUniquePhone(form.phone),
      email: sanitizeUniqueEmail(form.email),
      company_code: form.role !== 'R05' ? (form.companyCode.trim() || undefined) : undefined,
      exclude_account_id: curUserId.value
    }),
    (key, msgId) => {
      if (key === 'phone') return { field: 'phone', text: msgText(msgId) }
      if (key === 'email') return { field: 'email', text: msgText(msgId) }
      if (key === 'company_code') return { field: 'companyCode', text: msgText(msgId) }
      return null
    },
    ['companyCode', 'phone', 'email']
  )
}

const savingCusUser = ref(false)

async function saveCusUser(): Promise<void> {
  if (savingCusUser.value) return
  if (!validateAll()) return
  const role = form.role
  const ind = role === 'R05'
  const name = form.name.trim()
  const phone = form.phone.trim()
  const email = form.email.trim()
  const dept = ind ? 'Khách hàng cá nhân' : (form.dept.trim() || 'Nhân sự doanh nghiệp')
  let companyCode = ind ? '' : form.companyCode.trim().toUpperCase()

  const autoCon = ind && !curUserId.value && form.autoContract
  if (autoCon && form.conModel !== 'spot') {
    if (!form.conStart) {
      toast('MSG-COM-E02', 'Error', ['Ngày bắt đầu hợp đồng', '契約開始日', 'Contract Start Date'])
      return
    }
    if (!form.conEnd) {
      toast('MSG-COM-E02', 'Error', ['Ngày kết thúc hợp đồng', '契約終了日', 'Contract End Date'])
      return
    }
    if (!form.conWeekdays.length) {
      toast('MSG-COM-E02', 'Error', ['Ngày chạy trong tuần', '運行曜日', 'Operating Weekdays'])
      return
    }
    if (!form.conFixedStart || !form.conFixedEnd || form.conFixedEnd <= form.conFixedStart) {
      toast('MSG-COM-E02', 'Error', ['Khung giờ phục vụ hợp lệ', '有効な運行時間帯', 'Valid Operating Hours'])
      return
    }
    if (form.conEnd < form.conStart) {
      toast('MSG-WEB-E03', 'Error')
      return
    }
  }

  savingCusUser.value = true
  try {
    markLocalSyncActivity()
    if (ind) {
      const wasAlreadyInd = loadedAccount.value?.role === 'R05'
      const existingProfId = wasAlreadyInd ? (loadedAccount.value?.customer_profile_id || null) : null
      companyCode = (wasAlreadyInd && loadedAccount.value?.customer_code)
        ? loadedAccount.value.customer_code
        : `IND-${String(Date.now()).slice(-5)}`
      const profPath = existingProfId ? `/customers/${encodeURIComponent(existingProfId)}` : '/customers'
      const profMethod = existingProfId ? 'PUT' : 'POST'
      const drvNotes = form.driverNotes.trim()

      const profRes = await apiRequest<{
        customer_profile_id?: string
        created_account_id?: string | null
        email_delivery_status?: string | null
        id?: string
      }>(profPath, {
        method: profMethod,
        body: {
          profile_type: 'INDIVIDUAL',
          code: companyCode,
          name,
          contact_info: `${phone} · ${email}`,
          phone,
          email,
          address: form.address.trim(),
          general_note: form.note.trim(),
          driver_notes_vi: drvNotes,
          driver_notes_ja: drvNotes,
          driver_notes_en: drvNotes,
          create_individual_account: !curUserId.value,
          initial_password: !curUserId.value ? (form.password.trim() || undefined) : undefined,
          ui_lang: lang.value
        }
      })

      if (profRes.status !== 200 || !profRes.envelope.ok || !profRes.envelope.data) {
        if (profRes.envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
        if (profRes.envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
        toast(profRes.envelope.message?.[lang.value] || profRes.envelope.code || 'MSG-WEB-E04', 'Error')
        return
      }

      const profileId = profRes.envelope.data.customer_profile_id || profRes.envelope.data.id || existingProfId
      const createdAccId = profRes.envelope.data.created_account_id
      if (!curUserId.value && createdAccId) {
        toastAccountEmailNotice(email, profRes.envelope.data.email_delivery_status)
      }

      if (curUserId.value && profileId) {
        const patchRes = await apiRequest(`/accounts/customers/${encodeURIComponent(curUserId.value)}`, {
          method: 'PATCH',
          body: {
            role: 'R05',
            customer_profile_id: profileId,
            full_name: name,
            phone,
            email,
            password: form.password.trim() || undefined,
            dept_vi: dept,
            status: form.status.toUpperCase()
          }
        })
        if (patchRes.status !== 200 || !patchRes.envelope.ok) {
          if (patchRes.envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
          if (patchRes.envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
          toast(patchRes.envelope.message?.[lang.value] || patchRes.envelope.code || 'MSG-WEB-E04', 'Error')
          return
        }
      }

      if (autoCon && profileId) {
        const conRes = await apiRequest('/contracts', {
          method: 'POST',
          body: {
            customer_profile_id: profileId,
            name: `${name} — ${form.conModel === 'fixed' ? 'Thuê tháng cố định' : 'Thuê theo chuyến'}`,
            rental_model: form.conModel.toUpperCase(),
            start_date: form.conModel === 'spot' ? TODAY : form.conStart,
            end_date: form.conModel === 'spot' ? '2027-12-31' : form.conEnd,
            operating_weekdays: form.conModel === 'spot' ? [] : [...form.conWeekdays],
            fixed_start_time: form.conModel === 'spot' ? '07:30' : form.conFixedStart,
            fixed_end_time: form.conModel === 'spot' ? '17:30' : form.conFixedEnd,
            daily_km_limit: Number(form.conLimit) || 100,
            excess_km_rate_vnd: 15000,
            contract_note: '',
            assigned_account_ids: createdAccId ? [createdAccId] : []
          }
        })
        if (conRes.status !== 200 || !conRes.envelope.ok) {
          toast(conRes.envelope.message?.[lang.value] || conRes.envelope.code || 'MSG-COM-E01', 'Error')
          return
        }
      }
    } else {
      let corpProfId =
        selectedCorpOption.value?.value.toUpperCase() === companyCode
          ? String(selectedCorpOption.value.meta?.id || '')
          : ''
      if (!corpProfId) {
        const hit = corpCompanies.value.find(c => c.code.toUpperCase() === companyCode)
        if (hit) {
          corpProfId = hit.id
        } else {
          const resolved = await corpMasterLoader.resolveSelected(companyCode)
          if (resolved && resolved.meta?.type === 'corp') {
            selectedCorpOption.value = resolved
            corpProfId = String(resolved.meta.id || '')
          }
        }
      }
      if (!corpProfId) {
        toast(bi('Không tìm thấy mã doanh nghiệp trong danh mục.', '指定された法人コードが見つかりません。', 'Corporate code not found in directory.'), 'Error')
        return
      }
      if (curUserId.value) {
        const res = await apiRequest(`/accounts/customers/${encodeURIComponent(curUserId.value)}`, {
          method: 'PATCH',
          body: {
            role,
            customer_profile_id: corpProfId,
            full_name: name,
            phone,
            email,
            password: form.password.trim() || undefined,
            dept_vi: dept,
            status: form.status.toUpperCase()
          }
        })
        if (res.status !== 200 || !res.envelope.ok) {
          if (res.envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
          if (res.envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
          toast(res.envelope.message?.[lang.value] || res.envelope.code || 'MSG-WEB-E04', 'Error')
          return
        }
      } else {
        const res = await apiRequest<{
          account_id: string
          email_delivery_status?: string | null
        }>('/accounts/customers', {
          method: 'POST',
          body: {
            role,
            customer_profile_id: corpProfId,
            full_name: name,
            phone,
            email,
            password: form.password.trim() || undefined,
            dept_vi: dept,
            ui_lang: lang.value
          }
        })
        if (res.status !== 200 || !res.envelope.ok) {
          if (res.envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
          if (res.envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
          toast(res.envelope.message?.[lang.value] || res.envelope.code || 'MSG-WEB-E04', 'Error')
          return
        }
        toastAccountEmailNotice(email, res.envelope.data?.email_delivery_status)
      }
    }

    if (fromDetail.value && companyCode) {
      await router.push({ path: '/customers/detail', query: { code: companyCode, saved_acc: '1' } })
    } else {
      await router.push({ path: '/customer-accounts', query: { saved: '1' } })
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingCusUser.value = false
  }
}
</script>
