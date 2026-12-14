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
        {{ bi('← Quay lại', '← 戻る', '← Back') }}
      </NuxtLink>
    </div>

    <div class="card card-pad flex flex-col gap-4">
      <div class="font-extrabold text-[14.5px] text-[#1E3A8A] border-b border-[var(--nr-border)] pb-2">
        {{ bi('Thông tin tài khoản', 'アカウント情報', 'Account Details') }}
      </div>

      <div class="form-grid">
        <div class="field">
          <label class="req">{{ bi('Mã đăng nhập ID', 'ログインID', 'Login ID') }}</label>
          <input
            v-model="form.loginId"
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
        <div class="field full">
          <label>{{ bi('Phòng ban / Chức vụ', '部署・役職', 'Department / Title') }}</label>
          <input
            v-model="form.dept"
            class="input"
            data-testid="inp_admin_dept"
            :placeholder="bi('VD: Phòng Điều phối / Kinh doanh', '例: 配車部・営業部', 'e.g. Dispatch / Sales Dept')"
            maxlength="100"
          >
        </div>
      </div>

      <div class="flex flex-wrap justify-end gap-2.5 pt-3 border-t border-[var(--nr-border)]">
        <NuxtLink class="btn btn-lg flex-1 sm:flex-initial" data-testid="btn_cancel_admin_user" to="/admin-accounts">
          {{ bi('Hủy', 'キャンセル', 'Cancel') }}
        </NuxtLink>
        <button type="button" class="btn btn-primary btn-lg flex-1 sm:flex-initial" data-testid="btn_save_admin_user" :disabled="savingAdminUser" @click="saveAdminUser">
          {{ savingAdminUser ? '⏳ ...' : bi('💾 Lưu tài khoản', '💾 アカウントを保存', '💾 Save Account') }}
        </button>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'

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
const { bi, msgText, toast } = useNori()

const curUserId = computed(() => String(route.query.id || '').trim() || null)

const form = reactive({
  loginId: '',
  name: '',
  phone: '',
  email: '',
  dept: ''
})

type AdminField = 'loginId' | 'name' | 'phone' | 'email'

const { touch, err, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<AdminField>(() => {
  const loginId = form.loginId.trim().toUpperCase()
  const name = form.name.trim()
  const phone = form.phone.trim()
  const cleanPhone = phone.replace(/[-\s]/g, '')
  const email = form.email.trim()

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
      : !/^[0-9]{9,11}$/.test(cleanPhone)
        ? msgText('MSG-COM-E04')
        : '',
    email: !email
      ? msgText('MSG-COM-E02', ['Email bảo mật', '登録メールアドレス', 'Security Email'])
      : !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
        ? msgText('MSG-COM-E03')
        : ''
  }
})

function onAdminUniqueInput(f: AdminField): void {
  touch(f)
  scheduleRemoteUniqueCheck(
    () => ({
      login_id: form.loginId.trim() || undefined,
      phone: form.phone.trim() || undefined,
      email: form.email.trim() || undefined,
      exclude_account_id: curUserId.value
    }),
    (key, msgId) => {
      if (key === 'login_id') return { field: 'loginId', text: msgText(msgId) }
      if (key === 'phone') return { field: 'phone', text: msgText(msgId) }
      if (key === 'email') return { field: 'email', text: msgText(msgId) }
      return null
    }
  )
}

async function loadExistingAdmin(): Promise<void> {
  if (!curUserId.value) return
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
          dept_vi: dept
        }
      })
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-WEB-E07', 'Error')
        return
      }
    } else {
      const { status, envelope } = await apiRequest('/accounts/admins', {
        method: 'POST',
        body: {
          login_id: loginId,
          full_name: name,
          phone,
          email,
          password: 'Nori@2026',
          branch_id: 'HN',
          dept_vi: dept
        }
      })
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-WEB-E07', 'Error')
        return
      }
    }
    await router.push({ path: '/admin-accounts', query: { saved: '1' } })
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingAdminUser.value = false
  }
}
</script>
