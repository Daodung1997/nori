<template>
  <main class="nr-page !max-w-[960px]">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_setting_title">
          {{ bi('⚙️ Cài đặt tài khoản', '⚙️ アカウント設定', '⚙️ Account Settings') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn" data-testid="btn_back_prev" :to="backHref">
        <ArrowLeft class="w-4 h-4 shrink-0" />
        <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
      </NuxtLink>
    </div>

    <div class="card card-pad mb-4 flex items-center gap-3.5 bg-gradient-to-br from-[#EFF6FF] to-white !border-[#BFDBFE]">
      <img :src="adminLogoUrl" alt="NORI Control" class="w-11 h-11 rounded-xl object-cover shadow-sm border border-[#BFDBFE] shrink-0">
      <div data-testid="lbl_web_profile_card">
        <div class="font-extrabold text-[15px] text-[#0F172A]">{{ currentAdminName }} · {{ currentAdminCode }}</div>
        <div class="muted text-[12.5px]">{{ currentAdminDept }}</div>
      </div>
    </div>

    <div class="card card-pad mb-4 flex flex-col gap-3.5">
      <div class="font-bold text-[15px] text-[#1E3A8A]">
        {{ bi('🌐 Ngôn ngữ hiển thị', '🌐 表示言語', '🌐 Display Language') }}
      </div>
      <div class="field">
        <label>{{ bi('Ngôn ngữ giao diện & dịch tin nhắn', '表示・チャット翻訳言語', 'Interface & Message Translation Language') }}</label>
        <select
          class="input"
          data-testid="sel_ui_lang"
          :value="lang"
          @change="onLangChange"
        >
          <option value="vi">🇻🇳 Tiếng Việt</option>
          <option value="ja">🇯🇵 日本語</option>
          <option value="en">🇬🇧 English</option>
        </select>
      </div>
    </div>

    <div
      class="card card-pad mb-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3.5"
      :class="seniorMode ? '!border-blue-400 bg-blue-50/50' : ''"
      data-testid="crd_web_senior_ui"
    >
      <div class="space-y-1 min-w-0">
        <div class="font-bold text-[15px] text-[#1E3A8A] flex items-center gap-2 flex-wrap">
          <span>👓 {{ bi('Chế độ Giao diện Người lớn tuổi (Menu & Nút bấm to)', 'シニア向けUIモード（大きなメニュー・大きなボタン）', 'Senior-Friendly UI Mode (Larger Menus & Buttons)') }}</span>
          <span v-if="seniorMode" class="badge ok">{{ bi('Đang bật', '有効', 'Active') }}</span>
        </div>
        <div class="text-[12.5px] text-slate-600 leading-relaxed">
          {{ bi(
            'Tăng kích thước thanh menu điều hướng, các tab, nút bấm, ô nhập liệu và chữ hiển thị giúp dễ nhìn, dễ bấm hơn.',
            'ナビゲーションメニュー、タブ、ボタン、入力欄、文字サイズを大きくし、見やすく押しやすい画面に切り替えます。',
            'Enlarges navigation menus, tabs, action buttons, form inputs, and typography for easier reading and tapping.'
          ) }}
        </div>
      </div>
      <button
        type="button"
        class="btn shrink-0"
        :class="seniorMode ? 'btn-primary' : ''"
        data-testid="tgl_web_senior_ui"
        :aria-pressed="seniorMode"
        @click="setSeniorMode(!seniorMode)"
      >
        <span>{{ seniorMode ? bi('✅ Đang bật · Bấm để tắt', '✅ 有効中 · タップで標準へ', '✅ Enabled · Switch Standard') : bi('👓 Bật giao diện cỡ lớn', '👓 大文字・大ボタンを有効化', '👓 Enable Large UI Mode') }}</span>
      </button>
    </div>

    <div
      class="card card-pad mb-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3.5 !border-indigo-200 bg-gradient-to-r from-indigo-50/60 to-white"
      data-testid="crd_web_goto_map_settings"
    >
      <div class="space-y-1 min-w-0">
        <div class="font-bold text-[15px] text-[#1E3A8A]">
          🧭 {{ bi('Cấu hình Bản đồ, Vị trí Xe & Định tuyến Tắc đường / Ngập úng', '地図・車両GPS・渋滞／冠水ルートエンジン設定', 'Map, Vehicle GPS & Traffic / Flood Routing Settings') }}
        </div>
        <div class="text-[12.5px] text-slate-600 leading-relaxed">
          {{ bi(
            'Chuyển đổi giữa Option 1 (Miễn phí OSM/OSRM hiện tại) và Option 2 (Hybrid Thông Minh: Vietmap + Google Routes TRAFFIC_AWARE_OPTIMAL + TomTom Ngập/Sự cố) kèm bảng dự toán chi phí 30–500 xe.',
            'Option 1（現行無料OSM/OSRM）とOption 2（スマートHybrid：Vietmap + Google Routes + TomTom冠水検知）の切替および30〜500台のコスト試算を確認します。',
            'Switch between Option 1 (Current Free OSM/OSRM) and Option 2 (Smart Hybrid: Vietmap + Google Routes + TomTom Flood API) with 30–500 vehicle cost estimator.'
          ) }}
        </div>
      </div>
      <NuxtLink to="/map-settings" class="btn btn-primary shrink-0" data-testid="lnk_goto_map_settings">
        <span>{{ bi('🧭 Mở Cấu hình Bản đồ ➔', '🧭 地図エンジン設定へ ➔', '🧭 Open Map Settings ➔') }}</span>
      </NuxtLink>
    </div>

    <div class="card card-pad nr-form-card flex flex-col gap-3.5">
      <div class="font-bold text-[15px] text-[#1E3A8A]">
        {{ bi('🔐 Đổi mật khẩu & Email bảo mật', '🔐 パスワード・登録メール変更', '🔐 Change Password & Security Email') }}
      </div>
      <NoriFormLoading :loading="loadingMe" :submitting="savingSettings" :rows="2">
      <div class="field">
        <label class="req">{{ bi('Email nhận mã xác thực', '登録メールアドレス', 'Registered Email') }}</label>
        <div class="flex flex-col sm:flex-row gap-2.5">
          <input
            v-model="accountEmail"
            class="input flex-1"
            :class="{ invalid: Boolean(err('accountEmail')) }"
            type="email"
            data-testid="inp_account_email"
            placeholder="admin@nori-car.vn"
            maxlength="100"
            @input="touch('accountEmail')"
            @blur="touch('accountEmail')"
          >
          <button
            type="button"
            class="btn btn-teal nr-btn-secondary w-full sm:w-auto"
            data-testid="btn_send_pw_otp"
            :disabled="sendingOtp || savingSettings"
            @click="sendOtp"
          >
            <Loader2 v-if="sendingOtp" class="w-4 h-4 animate-spin shrink-0" />
            <Mail v-else class="w-4 h-4 shrink-0" />
            <span>{{ sendingOtp ? bi('Đang gửi...', '送信中...', 'Sending...') : bi('Gửi mã xác thực', '認証コードを送信', 'Send Code') }}</span>
          </button>
        </div>
        <div v-if="err('accountEmail')" class="field-error">{{ err('accountEmail') }}</div>
      </div>

      <div v-if="otpHintText" class="alert ok text-[12.5px]">
        {{ otpHintText }}
      </div>

      <div class="grid grid-cols-1 sm:grid-cols-[1fr_1.6fr] gap-3">
        <div class="field">
          <label>{{ bi('Mã xác thực (6 số)', '認証コード（6桁）', 'Verification Code (6 digits)') }}</label>
          <input
            v-model="otpCode"
            class="input"
            :class="{ invalid: Boolean(err('otpCode')) }"
            type="text"
            data-testid="inp_email_otp"
            maxlength="6"
            placeholder="682419"
            @input="touch('otpCode')"
            @blur="touch('otpCode')"
          >
          <div v-if="err('otpCode')" class="field-error">{{ err('otpCode') }}</div>
        </div>
        <div class="field">
          <label>{{ bi('Mật khẩu mới', '新しいパスワード', 'New Password') }}</label>
          <input
            v-model="newPassword"
            class="input"
            :class="{ invalid: Boolean(err('newPassword')) }"
            type="password"
            data-testid="inp_new_password"
            :placeholder="bi('8–64 ký tự (gồm chữ và số)', '英数字8〜64文字', '8–64 characters (letters & numbers)')"
            maxlength="64"
            @input="touch('newPassword'); if (newPassword) touch('otpCode')"
            @blur="touch('newPassword')"
          >
          <div v-if="err('newPassword')" class="field-error">{{ err('newPassword') }}</div>
        </div>
      </div>
      </NoriFormLoading>

      <div class="nr-form-actions">
        <NuxtLink class="btn nr-btn-cancel" :to="backHref">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_save_settings" :disabled="loadingMe || savingSettings" @click="saveSettings">
          <Loader2 v-if="savingSettings" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingSettings ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu thay đổi', '変更を保存', 'Save Changes') }}</span>
        </button>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { ArrowLeft, Loader2, Mail, Save, X } from 'lucide-vue-next'
import type { NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'

const route = useRoute()
const {
  authAccount,
  lang,
  seniorMode,
  setLang,
  setSeniorMode,
  bi,
  tri,
  msgText,
  toast,
  isValidPassword,
  fetchMeApi,
  updateSettingsApi,
  requestOtpApi,
  resetPasswordApi
} = useNori()

const accountEmail = ref('')
const otpCode = ref('')
const newPassword = ref('')
const otpHintText = ref('')
const sendingOtp = ref(false)
const loadingMe = ref(false)
const savingSettings = ref(false)

const currentAdminName = computed(() => authAccount.value?.full_name || 'Admin NORI')
const currentAdminCode = computed(() => authAccount.value?.login_id || 'ADMIN-01')
const currentAdminDept = computed(() =>
  (authAccount.value ? tri(authAccount.value, 'dept') : '')
  || bi('Quản trị viên hệ thống', 'システム管理者', 'System Administrator')
)

const { touch, err, resetValidation, validateAll } = useFormValidation<'accountEmail' | 'otpCode' | 'newPassword'>(() => {
  const em = accountEmail.value.trim()
  const otp = otpCode.value.trim()
  const pw = newPassword.value
  return {
    accountEmail: !em
      ? msgText('MSG-COM-E02', ['Email nội bộ', '登録メールアドレス', 'Registered Admin Email'])
      : !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(em)
        ? msgText('MSG-COM-E03')
        : '',
    newPassword: pw && !isValidPassword(pw)
      ? msgText('MSG-AUTH-E05')
      : '',
    otpCode: pw
      ? (!otp
          ? msgText('MSG-COM-E02', ['Mã xác thực (6 số)', '認証コード（6桁）', 'Verification Code (6 digits)'])
          : !/^\d{6}$/.test(otp)
            ? bi('Mã OTP phải gồm đúng 6 chữ số.', '認証コードは6桁の数字で入力してください。', 'OTP code must be 6 digits.')
            : '')
      : ''
  }
})

const backHref = computed(() => {
  const from = String(route.query.from || '').trim()
  if (from.startsWith('/') && !from.startsWith('/settings') && !from.startsWith('/login')) {
    return from
  }
  return '/dispatch'
})

onMounted(async () => {
  loadingMe.value = true
  try {
    const me = await fetchMeApi()
    accountEmail.value = me?.email || authAccount.value?.email || ''
  } finally {
    loadingMe.value = false
  }
})

function onLangChange(e: Event): void {
  const target = e.target as HTMLSelectElement
  const next = target.value as NoriLang
  setLang(next)
}

async function sendOtp(): Promise<void> {
  if (sendingOtp.value) return
  touch('accountEmail')
  const email = accountEmail.value.trim()
  if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return
  sendingOtp.value = true
  const res = await requestOtpApi(email, 'CHANGE_PW')
  sendingOtp.value = false
  if (!res.ok) {
    toast(res.errorMsg || 'MSG-AUTH-E01', 'Error')
    return
  }
  otpCode.value = res.otpPreview || ''
  otpHintText.value = bi(
    `📧 Đã gửi mã xác thực tới ${email}${otpCode.value ? ` (Mã: ${otpCode.value})` : ''}`,
    `📧 ${email} 宛に認証コードを送信しました${otpCode.value ? ` (OTP: ${otpCode.value})` : ''}`,
    `📧 Verification code sent to ${email}${otpCode.value ? ` (Code: ${otpCode.value})` : ''}`
  )
  toast('MSG-AUTH-S01', 'Success')
}

async function saveSettings(): Promise<void> {
  if (savingSettings.value) return
  if (!validateAll()) return
  const email = accountEmail.value.trim()
  savingSettings.value = true
  try {
    const setRes = await updateSettingsApi({
      email,
      ui_lang: lang.value,
      senior_ui_mode: seniorMode.value
    })
    if (!setRes.ok) {
      toast(setRes.errorMsg || 'MSG-WEB-E06', 'Error')
      return
    }

    if (newPassword.value) {
      const res = await resetPasswordApi({
        email,
        otpCode: otpCode.value.trim(),
        newPassword: newPassword.value,
        confirmPassword: newPassword.value,
        purpose: 'CHANGE_PW'
      })
      if (!res.ok) {
        toast(res.errorMsg || 'MSG-AUTH-E04', 'Error')
        return
      }
    }

    newPassword.value = ''
    otpCode.value = ''
    resetValidation()
    toast('MSG-COM-S01', 'Success')
  } finally {
    savingSettings.value = false
  }
}
</script>
