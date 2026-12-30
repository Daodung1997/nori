<template>
  <div class="nr-auth-wrap">
    <div class="nr-auth-card">
      <div class="flex justify-between items-center mb-[22px] gap-2">
        <div class="flex items-center gap-2">
          <img :src="adminLogoUrl" alt="NORI Control" class="nr-auth-logo-sm">
          <span class="font-extrabold text-[15px] text-[#0F172A] tracking-tight">NORI Control</span>
          <span class="badge info text-[10.5px]">{{ bi('Web Quản trị', '管理Web', 'Admin Web') }}</span>
        </div>
        <select
          class="nr-lang-select light"
          data-testid="sel_lang_switch"
          aria-label="Language"
          :value="lang"
          @change="onLangSelect"
        >
          <option value="vi">🇻🇳 Tiếng Việt</option>
          <option value="ja">🇯🇵 日本語</option>
          <option value="en">🇬🇧 English</option>
        </select>
      </div>

      <div class="text-center mb-5">
        <div class="nr-auth-icon" aria-hidden="true">
          <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            <path d="M21 2l-2 2m-7.61 7.61a5.5 5.5 0 1 1-7.778 7.778 5.5 5.5 0 0 1 7.777-7.777zm0 0L15.5 7.5m0 0l3 3L22 7l-3-3m-3.5 3.5L19 4" />
          </svg>
        </div>
        <h1 data-testid="lbl_reset_title" class="text-[21px] text-[#0F172A] tracking-tight font-bold">
          {{ bi('Đặt lại mật khẩu', '新しいパスワード設定', 'Reset Password') }}
        </h1>
      </div>

      <div class="nr-auth-stepper">
        <div class="nr-step-item done">
          <span class="nr-step-dot">✓</span>
          <span>{{ bi('Xác thực Email', 'メール認証', 'Verify Email') }}</span>
        </div>
        <div class="nr-step-line done" />
        <div class="nr-step-item" :class="done ? 'done' : 'active'">
          <span class="nr-step-dot">{{ done ? '✓' : '2' }}</span>
          <span>{{ bi('Đặt lại mật khẩu', '新パスワード', 'Reset Password') }}</span>
        </div>
      </div>

      <div v-if="alertText" class="alert mb-4" :class="alertClass" data-testid="lbl_reset_msg">
        {{ alertText }}
      </div>

      <NoriFormLoading v-if="!done" :submitting="submittingReset || resendingOtp" :rows="3" single-column>
      <form class="flex flex-col gap-3.5" novalidate @submit.prevent="onSubmit">
        <div class="nr-email-chip">
          <span class="min-w-0 overflow-hidden text-ellipsis whitespace-nowrap">
            ✉️ <b data-testid="lbl_target_email">{{ targetEmail || bi('Chưa chọn Email', 'メール未指定', 'No email selected') }}</b>
          </span>
          <div class="flex gap-2.5 shrink-0">
            <button
              type="button"
              data-testid="lnk_resend_otp"
              class="text-xs font-bold text-[var(--nr-primary)] bg-transparent border-none cursor-pointer p-0 disabled:opacity-50"
              :disabled="resendingOtp"
              @click="resendOtp"
            >
              {{ resendingOtp ? '...' : bi('Gửi lại', '再送', 'Resend') }}
            </button>
            <NuxtLink
              :to="targetEmail ? `/forgot-password?email=${encodeURIComponent(targetEmail)}` : '/forgot-password'"
              data-testid="lnk_change_email"
              class="text-xs font-bold !text-[#475569]"
            >
              {{ bi('Đổi Email', '変更', 'Change') }}
            </NuxtLink>
          </div>
        </div>

        <div class="field">
          <div class="flex items-center justify-between">
            <label class="req">{{ bi('Mã xác thực (6 số)', '認証コード（6桁）', 'Verification Code (6 digits)') }}</label>
            <button
              v-if="demoOtpCode"
              type="button"
              class="text-[11px] font-bold text-[var(--nr-primary)] bg-transparent border-none cursor-pointer"
              @click="fillDemoOtp"
            >
              Demo OTP: {{ demoOtpCode }}
            </button>
          </div>
          <input
            v-model="otp"
            class="input nr-otp-input"
            :class="{ invalid: Boolean(err('otp')) }"
            type="text"
            inputmode="numeric"
            maxlength="6"
            data-testid="inp_reset_otp"
            placeholder="• • • • • •"
            autocomplete="one-time-code"
            @keydown="e => { if (!e.ctrlKey && !e.metaKey && !e.altKey && e.key.length === 1 && (e.key < '0' || e.key > '9')) e.preventDefault() }"
            @input="otp = otp.replace(/\D+/g, '').slice(0, 6); touch('otp')"
            @blur="touch('otp')"
          >
          <div v-if="err('otp')" class="field-error">{{ err('otp') }}</div>
        </div>

        <div class="field">
          <label class="req">{{ bi('Mật khẩu mới', '新しいパスワード', 'New Password') }}</label>
          <div class="nr-pw-wrap">
            <input
              v-model="newPw"
              class="input"
              :class="{ invalid: Boolean(err('newPw')) }"
              :type="showNew ? 'text' : 'password'"
              data-testid="inp_reset_new_pw"
              :placeholder="bi('Nhập mật khẩu mới', '新しいパスワードを入力', 'Enter new password')"
              autocomplete="new-password"
              maxlength="64"
              @input="touch('newPw')"
              @blur="touch('newPw')"
            >
            <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showNew = !showNew">
              👁
            </button>
          </div>
          <div v-if="err('newPw')" class="field-error">{{ err('newPw') }}</div>
          <div class="nr-pw-rules">
            <span class="nr-pw-pill" :class="{ ok: ruleLen }">{{ bi('8–64 ký tự', '8〜64文字', '8–64 chars') }}</span>
            <span class="nr-pw-pill" :class="{ ok: ruleAlpha }">{{ bi('Chữ cái', '英字', 'Letter') }}</span>
            <span class="nr-pw-pill" :class="{ ok: ruleNum }">{{ bi('Chữ số', '数字', 'Number') }}</span>
            <span class="nr-pw-pill" :class="{ ok: ruleNoSp }">{{ bi('Không khoảng trắng', '空白不可', 'No spaces') }}</span>
          </div>
        </div>

        <div class="field">
          <label class="req">{{ bi('Xác nhận mật khẩu mới', '新しいパスワード（確認）', 'Confirm New Password') }}</label>
          <div class="nr-pw-wrap">
            <input
              v-model="confirmPw"
              class="input"
              :class="{ invalid: Boolean(err('confirmPw')) }"
              :type="showCfm ? 'text' : 'password'"
              data-testid="inp_reset_confirm_pw"
              :placeholder="bi('Nhập lại mật khẩu mới', 'パスワードを再入力', 'Re-enter new password')"
              autocomplete="new-password"
              maxlength="64"
              @input="touch('confirmPw')"
              @blur="touch('confirmPw')"
            >
            <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showCfm = !showCfm">
              👁
            </button>
          </div>
          <div v-if="err('confirmPw')" class="field-error">{{ err('confirmPw') }}</div>
        </div>

        <button
          type="submit"
          class="btn btn-primary btn-lg btn-block nr-btn-submit"
          data-testid="btn_confirm_reset_pw"
          :disabled="submittingReset"
        >
          <Loader2 v-if="submittingReset" class="w-4 h-4 animate-spin shrink-0" />
          <KeyRound v-else class="w-4 h-4 shrink-0" />
          <span>{{ submittingReset ? bi('Đang cập nhật...', '更新中...', 'Resetting...') : bi('Đặt lại mật khẩu', 'パスワードを再設定', 'Reset Password') }}</span>
        </button>
      </form>
      </NoriFormLoading>

      <div v-else class="text-center pt-2 pb-1">
        <div class="w-14 h-14 rounded-full bg-[#DCFCE7] text-[#16A34A] inline-grid place-items-center mb-3">
          <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">
            <polyline points="20 6 9 17 4 12" />
          </svg>
        </div>
        <div class="text-base font-bold text-[#0F172A] mb-4">
          {{ bi('Đặt lại mật khẩu thành công', 'パスワードの再設定が完了しました', 'Password Reset Complete') }}
        </div>
        <NuxtLink class="btn btn-primary btn-lg btn-block" to="/login">
          {{ bi('Đăng nhập ngay', 'ログイン画面へ', 'Sign In Now') }}
        </NuxtLink>
      </div>

      <div v-if="!done" class="mt-5 pt-4 border-t border-[#EEF2F6] text-center">
        <NuxtLink
          data-testid="lnk_back_login"
          to="/login"
          class="text-[13px] font-semibold !text-[#475569]"
        >
          {{ bi('← Quay lại đăng nhập', '← ログイン画面へ戻る', '← Back to Sign In') }}
        </NuxtLink>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { KeyRound, Loader2 } from 'lucide-vue-next'
import { definePageMeta } from '#imports'
import type { NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'

definePageMeta({ layout: 'auth' })

const route = useRoute()
const router = useRouter()
const { bi, lang, setLang, isValidPassword, msgText, toast, requestOtpApi, resetPasswordApi } = useNori()

const targetEmail = ref('')
const demoOtpCode = ref('')
const otp = ref('')
const newPw = ref('')
const confirmPw = ref('')
const showNew = ref(false)
const showCfm = ref(false)
const alertText = ref('')
const alertClass = ref<'info' | 'error'>('info')
const done = ref(false)
const resendingOtp = ref(false)

const ruleLen = computed(() => newPw.value.length >= 8 && newPw.value.length <= 64)
const ruleAlpha = computed(() => /[A-Za-z]/.test(newPw.value))
const ruleNum = computed(() => /\d/.test(newPw.value))
const ruleNoSp = computed(() => newPw.value.length > 0 && !/\s/.test(newPw.value))

const { touch, err, validateAll } = useFormValidation<'otp' | 'newPw' | 'confirmPw'>(() => {
  const cleanOtp = otp.value.trim()
  return {
    otp: !cleanOtp
      ? msgText('MSG-COM-E02', ['Mã xác thực (6 số)', '認証コード（6桁）', 'Verification Code (6 digits)'])
      : !/^\d{6}$/.test(cleanOtp)
        ? bi('Mã OTP phải gồm đúng 6 chữ số.', '認証コードは6桁の数字で入力してください。', 'OTP code must be exactly 6 digits.')
        : '',
    newPw: !newPw.value
      ? msgText('MSG-COM-E02', ['Mật khẩu mới', '新しいパスワード', 'New Password'])
      : !isValidPassword(newPw.value)
        ? msgText('MSG-AUTH-E05')
        : '',
    confirmPw: !confirmPw.value
      ? msgText('MSG-COM-E02', ['Xác nhận mật khẩu mới', '新しいパスワード（確認）', 'Confirm New Password'])
      : newPw.value !== confirmPw.value
        ? msgText('MSG-AUTH-E06')
        : ''
  }
})

function fillDemoOtp() {
  otp.value = demoOtpCode.value
  touch('otp')
}

onMounted(() => {
  let saved = ''
  let savedOtp = ''
  if (import.meta.client) {
    try {
      saved = window.sessionStorage.getItem('nori_web_reset_email') || ''
      savedOtp = window.sessionStorage.getItem('nori_web_otp_preview') || ''
    } catch {
      // ignore
    }
  }
  const qOtp = String(route.query.otp || savedOtp || '').trim()
  if (/^\d{6}$/.test(qOtp)) {
    demoOtpCode.value = qOtp
  }
  targetEmail.value = String(route.query.email || saved || '').trim()
  if (route.query.sent === '1' && targetEmail.value) {
    alertClass.value = 'info'
    alertText.value = bi(
      `📧 Đã gửi mã xác thực tới ${targetEmail.value}`,
      `📧 ${targetEmail.value} 宛に認証コードを送信しました`,
      `📧 Verification code sent to ${targetEmail.value}`
    )
  }
})

function onLangSelect(e: Event) {
  const target = e.target as HTMLSelectElement
  setLang(target.value as NoriLang)
}

async function resendOtp() {
  if (resendingOtp.value) return
  if (!targetEmail.value) {
    await router.push('/forgot-password')
    return
  }
  resendingOtp.value = true
  const res = await requestOtpApi(targetEmail.value, 'RESET_PW')
  resendingOtp.value = false
  if (!res.ok) {
    alertClass.value = 'error'
    alertText.value = res.errorMsg || msgText('MSG-AUTH-E04')
    toast(res.errorMsg || 'MSG-AUTH-E04', 'Error')
    return
  }
  if (res.otpPreview) {
    demoOtpCode.value = res.otpPreview
  }
  alertClass.value = 'info'
  alertText.value = bi(
    `📧 Đã gửi lại mã xác thực tới ${targetEmail.value}`,
    `📧 ${targetEmail.value} 宛に認証コードを再送信しました`,
    `📧 Verification code resent to ${targetEmail.value}`
  )
  toast('MSG-AUTH-S01', 'Success')
}

const submittingReset = ref(false)

async function onSubmit() {
  if (submittingReset.value) return
  alertText.value = ''
  if (!validateAll()) return
  const cleanOtp = otp.value.trim()

  submittingReset.value = true
  try {
    const apiRes = await resetPasswordApi({
      email: targetEmail.value || 'admin@nori-car.vn',
      otpCode: cleanOtp,
      newPassword: newPw.value,
      confirmPassword: confirmPw.value,
      purpose: 'RESET_PW'
    })
    if (!apiRes.ok) {
      alertClass.value = 'error'
      alertText.value = apiRes.errorMsg || msgText('MSG-AUTH-E04')
      return
    }

    if (import.meta.client) {
      try {
        window.sessionStorage.removeItem('nori_web_reset_email')
        window.sessionStorage.removeItem('nori_web_otp_preview')
      } catch {
        // ignore
      }
    }
    done.value = true
    toast('MSG-COM-S01', 'Success')
  } finally {
    submittingReset.value = false
  }
}
</script>
