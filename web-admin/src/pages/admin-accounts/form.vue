<template>
  <main class="nr-page narrow">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_admin_user_form_title">
          {{ curUserId ? bi('✏️ Sửa Tài khoản Admin', '✏️ 管理者アカウント編集', '✏️ Edit Admin Account') : bi('👥 Tạo Tài khoản Admin', '👥 管理者アカウント登録', '👥 Create Admin Account') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn" data-testid="lnk_back_admin_users" to="/admin-accounts">
        <ArrowLeft class="w-4 h-4 shrink-0" />
        <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
      </NuxtLink>
    </div>

    <div class="card card-pad nr-form-card flex flex-col gap-4">
      <div class="font-extrabold text-[15px] text-[#1E3A8A] border-b border-[var(--nr-border)] pb-2.5">
        {{ bi('Thông tin tài khoản Quản trị & Điều phối', '管理者アカウント情報', 'Admin Account Details') }}
      </div>

      <NoriFormLoading :loading="loadingAdminUser" :submitting="savingAdminUser" :rows="3">
        <div class="form-grid">
        <div class="field">
          <label class="req">{{ bi('Mã đăng nhập ID', 'ログインID', 'Login ID') }}</label>
          <input
            v-model="form.loginId"
            name="nori_adm_login_code"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('loginId')) }"
            data-testid="inp_admin_login_id"
            placeholder="DISP-002"
            maxlength="50"
            @input="onAdminUniqueInput('loginId')"
            @blur="touch('loginId')"
          >
          <div v-if="err('loginId')" class="field-error">{{ err('loginId') }}</div>
        </div>
        <div class="field">
          <label class="req">{{ bi('Họ và tên', '氏名', 'Full Name') }}</label>
          <input
            v-model="form.name"
            name="nori_adm_full_name"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('name')) }"
            data-testid="inp_admin_name"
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
            name="nori_adm_contact_phone"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('phone')) }"
            data-testid="inp_admin_phone"
            placeholder="090xxxxxxx"
            maxlength="11"
            @input="onAdminUniqueInput('phone')"
            @blur="touch('phone')"
          >
          <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
        </div>
        <div class="field">
          <label class="req">{{ bi('Email bảo mật', '登録メールアドレス', 'Security Email') }}</label>
          <input
            v-model="form.email"
            type="email"
            name="nori_adm_contact_email"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('email')) }"
            data-testid="inp_admin_email"
            placeholder="admin@nori-car.vn"
            maxlength="100"
            @input="onAdminUniqueInput('email')"
            @blur="touch('email')"
          >
          <div v-if="err('email')" class="field-error">{{ err('email') }}</div>
        </div>
        <div class="field">
          <label>{{ bi('Phòng ban / Chức vụ', '部署・役職', 'Department / Title') }}</label>
          <input
            v-model="form.dept"
            autocomplete="off"
            class="input"
            data-testid="inp_admin_dept"
            :placeholder="bi('VD: Phòng Điều phối / Kinh doanh', '例: 配車部・営業部', 'e.g. Dispatch / Sales Dept')"
            maxlength="100"
          >
        </div>
        <div class="field">
          <div class="flex items-center justify-between gap-2">
            <label>
              {{ curUserId
                ? bi('Đổi mật khẩu mới (Tùy chọn)', '新しいパスワード（任意）', 'Change Password (Optional)')
                : bi('Mật khẩu khởi tạo lần đầu', '初期パスワード', 'Initial Password') }}
            </label>
            <button
              type="button"
              class="text-[11.5px] font-bold text-[#1D4ED8] hover:underline bg-transparent border-0 p-0 cursor-pointer"
              data-testid="btn_gen_admin_pw"
              @click="fillRandomAdminPassword"
            >
              🎲 {{ bi('Tự sinh mật khẩu', '自動生成', 'Auto-generate') }}
            </button>
          </div>
          <div class="nr-pw-wrap">
            <input
              v-model="form.password"
              :type="resolveSafeManagementSecretInputType(showPw, pwFocused, form.password)"
              name="nori_adm_optional_secret"
              autocomplete="new-password"
              data-lpignore="true"
              data-1p-ignore="true"
              data-form-type="other"
              class="input !pr-10"
              :class="{ invalid: Boolean(err('password')) }"
              data-testid="inp_admin_password"
              :placeholder="curUserId
                ? bi('Để trống nếu giữ nguyên mật khẩu', '変更しない場合は空欄', 'Leave blank to keep current password')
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
            📧 {{ bi('Hệ thống tự động gửi Mã đăng nhập ID kèm mật khẩu lần đầu về Email bảo mật.', '登録メールアドレス宛にログインIDと初期パスワードが自動送信されます。', 'Login ID and initial password will be emailed automatically.') }}
          </div>
        </div>
      </div>
      </NoriFormLoading>

      <div class="nr-form-actions">
        <NuxtLink class="btn nr-btn-cancel" data-testid="btn_cancel_admin_user" to="/admin-accounts">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_save_admin_user" :disabled="loadingAdminUser || savingAdminUser" @click="saveAdminUser">
          <Loader2 v-if="savingAdminUser" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingAdminUser ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu tài khoản', 'アカウントを保存', 'Save Account') }}</span>
        </button>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Loader2, Save, X } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import {
  isValidEmailFormat,
  isValidPhoneFormat,
  resolveSafeManagementSecretInputType,
  sanitizeUniqueEmail,
  sanitizeUniquePhone,
  useFormValidation
} from '~/composables/useFormValidation'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'

interface LoadedAdminDto {
  id: string
  login_id: string
  full_name: string
  phone: string
  email: string
  dept_vi: string
}

const route = useRoute()
const router = useRouter()
const {
  lang,
  bi,
  msgText,
  toast,
  isValidPassword,
  generateInitialPassword,
  toastAccountEmailNotice
} = useNori()

const curUserId = computed(() => String(route.query.id || '').trim() || null)
const showPw = ref(false)
const pwFocused = ref(false)
const loadingAdminUser = ref(false)

const form = reactive({
  loginId: '',
  name: '',
  phone: '',
  email: '',
  password: '',
  dept: ''
})

type AdminField = 'loginId' | 'name' | 'phone' | 'email' | 'password'

const { touch, err, setRemoteError, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<AdminField>(() => {
  const loginId = form.loginId.trim().toUpperCase()
  const name = form.name.trim()
  const phone = form.phone.trim()
  const email = form.email.trim()
  const pw = form.password

  return {
    loginId: !loginId
      ? msgText('MSG-COM-E02', ['Mã đăng nhập ID', 'ログインID', 'Login ID'])
      : /\s/.test(loginId)
        ? bi('Mã đăng nhập không được chứa khoảng trắng.', 'ログインIDに空白は使用できません。', 'Login ID cannot contain spaces.')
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
      ? msgText('MSG-COM-E02', ['Email bảo mật', '登録メールアドレス', 'Security Email'])
      : !isValidEmailFormat(email)
        ? msgText('MSG-COM-E03')
        : '',
    password: pw && !isValidPassword(pw)
      ? msgText('MSG-AUTH-E05')
      : ''
  }
}, {
  isHydrating: () => loadingAdminUser.value
})

function fillRandomAdminPassword(): void {
  form.password = generateInitialPassword()
  showPw.value = true
  touch('password')
}

function onAdminUniqueInput(f: AdminField): void {
  touch(f)
  const cleanLogin = form.loginId.trim()
  scheduleRemoteUniqueCheck(
    () => ({
      login_id: cleanLogin && !/\s/.test(cleanLogin) ? cleanLogin : undefined,
      phone: sanitizeUniquePhone(form.phone),
      email: sanitizeUniqueEmail(form.email),
      exclude_account_id: curUserId.value
    }),
    (key, msgId) => {
      if (key === 'login_id') return { field: 'loginId', text: msgText(msgId) }
      if (key === 'phone') return { field: 'phone', text: msgText(msgId) }
      if (key === 'email') return { field: 'email', text: msgText(msgId) }
      return null
    },
    ['loginId', 'phone', 'email']
  )
}

async function loadExistingAdmin(): Promise<void> {
  resetValidation()
  form.password = ''
  if (!curUserId.value) return
  loadingAdminUser.value = true
  try {
    const { status, envelope } = await apiRequest<LoadedAdminDto>(
      `/accounts/admins/${encodeURIComponent(curUserId.value)}`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      const u = envelope.data
      form.loginId = u.login_id || ''
      form.name = u.full_name || ''
      form.phone = u.phone || ''
      form.email = u.email || ''
      form.dept = u.dept_vi || ''
    }
  } catch {
    // handled by apiRequest
  } finally {
    form.password = ''
    loadingAdminUser.value = false
    await nextTick()
    form.password = ''
    resetValidation()
  }
}

onMounted(() => {
  void loadExistingAdmin()
})

const savingAdminUser = ref(false)

async function saveAdminUser(): Promise<void> {
  if (savingAdminUser.value) return
  if (!validateAll()) return
  savingAdminUser.value = true
  const loginId = form.loginId.trim().toUpperCase()
  const name = form.name.trim()
  const phone = form.phone.trim()
  const email = form.email.trim()
  const dept = form.dept.trim() || 'Điều hành'

  try {
    markLocalSyncActivity()
    if (curUserId.value) {
      const { status, envelope } = await apiRequest(`/accounts/admins/${encodeURIComponent(curUserId.value)}`, {
        method: 'PATCH',
        body: {
          login_id: loginId,
          full_name: name,
          phone,
          email,
          password: form.password.trim() || undefined,
          dept_vi: dept
        }
      })
      if (status !== 200 || !envelope.ok) {
        if (envelope.code === 'MSG-WEB-E07') setRemoteError('loginId', msgText('MSG-WEB-E07'))
        if (envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
        if (envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
        toast(envelope.message?.[lang.value] || envelope.code || 'MSG-WEB-E07', 'Error')
        return
      }
      toast('MSG-COM-S01', 'Success')
    } else {
      const { status, envelope } = await apiRequest<{
        account_id: string
        login_id: string
        email_delivery_status?: string | null
      }>('/accounts/admins', {
        method: 'POST',
        body: {
          login_id: loginId,
          full_name: name,
          phone,
          email,
          password: form.password.trim() || undefined,
          branch_id: 'HN',
          dept_vi: dept
        }
      })
      if (status !== 200 || !envelope.ok) {
        if (envelope.code === 'MSG-WEB-E07') setRemoteError('loginId', msgText('MSG-WEB-E07'))
        if (envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
        if (envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
        toast(envelope.message?.[lang.value] || envelope.code || 'MSG-WEB-E07', 'Error')
        return
      }
      toastAccountEmailNotice(email, envelope.data?.email_delivery_status)
    }
    await router.push({ path: '/admin-accounts', query: { saved: '1' } })
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingAdminUser.value = false
  }
}
</script>
