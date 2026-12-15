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
            <rect x="3" y="11" width="18" height="11" rx="2" ry="2" />
            <path d="M7 11V7a5 5 0 0 1 10 0v4" />
          </svg>
        </div>
        <h1 data-testid="lbl_forgot_title" class="text-[21px] text-[#0F172A] tracking-tight font-bold">
          {{ bi('Quên mật khẩu', 'パスワードをお忘れの方', 'Forgot Password') }}
        </h1>
      </div>

      <div class="nr-auth-stepper">
        <div class="nr-step-item active">
          <span class="nr-step-dot">1</span>
          <span>{{ bi('Xác thực Email', 'メール認証', 'Verify Email') }}</span>
        </div>
        <div class="nr-step-line" />
        <div class="nr-step-item">
          <span class="nr-step-dot">2</span>
          <span>{{ bi('Đặt lại mật khẩu', '新パスワード', 'Reset Password') }}</span>
        </div>
      </div>

      <div v-if="alertMsg" class="alert error mb-4" data-testid="lbl_forgot_msg">
        {{ alertMsg }}
      </div>

      <NoriFormLoading :submitting="sendingOtp" :rows="2" single-column>
      <form class="flex flex-col gap-3.5" novalidate @submit.prevent="onSubmit">
        <div class="field">
          <label class="req">{{ bi('Email đã đăng ký', '登録メールアドレス', 'Registered Email') }}</label>
          <input
            v-model="email"
            class="input"
            :class="{ invalid: Boolean(err('email')) }"
            type="email"
            data-testid="inp_reset_email"
            placeholder="admin@nori-car.vn"
            autocomplete="email"
            maxlength="100"
            :disabled="sendingOtp"
            @input="touch('email')"
            @blur="touch('email')"
          >
          <div v-if="err('email')" class="field-error">{{ err('email') }}</div>
        </div>
        <button
          type="submit"
          class="btn btn-primary btn-lg btn-block nr-btn-submit"
          data-testid="btn_send_reset_otp"
          :disabled="sendingOtp"
        >
          <Loader2 v-if="sendingOtp" class="w-4 h-4 animate-spin shrink-0" />
          <Send v-else class="w-4 h-4 shrink-0" />
          <span>{{ sendingOtp ? bi('Đang gửi mã OTP...', '認証コード送信中...', 'Sending OTP...') : bi('Gửi mã xác thực', '認証コードを送信', 'Send Verification Code') }}</span>
        </button>
      </form>
      </NoriFormLoading>

      <div class="mt-5 pt-4 border-t border-[#EEF2F6] text-center">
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
import { onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { Loader2, Send } from 'lucide-vue-next'
import { definePageMeta } from '#imports'
import type { NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'

definePageMeta({ layout: 'auth' })

const route = useRoute()
const router = useRouter()
const { bi, lang, setLang, msgText, toast, requestOtpApi } = useNori()

const email = ref('')
const alertMsg = ref('')
const sendingOtp = ref(false)

const { touch, err, validateAll } = useFormValidation<'email'>(() => {
  const clean = email.value.trim()
  return {
    email: !clean
      ? msgText('MSG-COM-E02', ['Email đã đăng ký', '登録メールアドレス', 'Registered Email'])
      : !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(clean)
        ? msgText('MSG-COM-E03')
        : ''
  }
})

onMounted(() => {
  const qEmail = String(route.query.email || '').trim()
  if (qEmail) email.value = qEmail
})

function onLangSelect(e: Event) {
  const target = e.target as HTMLSelectElement
  setLang(target.value as NoriLang)
}

async function onSubmit() {
  if (sendingOtp.value) return
  alertMsg.value = ''
  if (!validateAll()) return
  const clean = email.value.trim()
  sendingOtp.value = true
  const res = await requestOtpApi(clean, 'RESET_PW')
  sendingOtp.value = false
  if (!res.ok) {
    alertMsg.value = res.errorMsg || msgText('MSG-AUTH-E01')
    return
  }
  if (import.meta.client) {
    try {
      window.sessionStorage.setItem('nori_web_reset_email', clean)
      if (res.otpPreview) {
        window.sessionStorage.setItem('nori_web_otp_preview', res.otpPreview)
      }
    } catch {
      // ignore
    }
  }
  toast('MSG-AUTH-S01', 'Success')
  await router.push({ path: '/reset-password', query: { email: clean, sent: '1', otp: res.otpPreview || '' } })
}
</script>
