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

      <div class="text-center mb-[22px]">
        <img :src="adminLogoUrl" alt="NORI Control" class="nr-auth-logo-hero">
        <h1 data-testid="lbl_system_name" class="text-[20px] sm:text-[21px] text-[#0F172A] tracking-tight font-bold">
          {{ bi('NORI Control — Điều phối & Quản trị Xe', 'NORI Control — 配車・フリート管理', 'NORI Control — Fleet & Dispatch Admin') }}
        </h1>
      </div>

      <div v-if="dailyNoticeMsg && !errorMsg" class="alert info mb-4" data-testid="lbl_daily_relogin_notice">
        {{ dailyNoticeMsg }}
      </div>

      <div v-if="errorMsg" class="alert error mb-4" data-testid="lbl_auth_error">
        {{ errorMsg }}
      </div>

      <NoriFormLoading :submitting="loggingIn" :rows="2" single-column>
      <form class="flex flex-col gap-3.5" novalidate @submit.prevent="onSubmit">
        <div class="field">
          <label class="req">{{ bi('Mã đăng nhập', 'ログインID', 'Staff ID') }}</label>
          <input
            v-model="staffId"
            class="input"
            :class="{ invalid: Boolean(err('staffId')) }"
            type="text"
            data-testid="inp_staff_id"
            placeholder="ADMIN-01 / DISP-001"
            autocomplete="username"
            maxlength="50"
            @input="touch('staffId')"
            @blur="touch('staffId')"
          >
          <div v-if="err('staffId')" class="field-error">{{ err('staffId') }}</div>
        </div>

        <div class="field">
          <label class="req">{{ bi('Mật khẩu', 'パスワード', 'Password') }}</label>
          <div class="nr-pw-wrap">
            <input
              v-model="password"
              class="input"
              :class="{ invalid: Boolean(err('password')) }"
              :type="showPw ? 'text' : 'password'"
              data-testid="inp_password"
              placeholder="••••••••"
              autocomplete="current-password"
              maxlength="64"
              @input="touch('password')"
              @blur="touch('password')"
            >
            <button
              type="button"
              class="nr-pw-eye"
              aria-label="Toggle password"
              @click="showPw = !showPw"
            >
              👁
            </button>
          </div>
          <div v-if="err('password')" class="field-error">{{ err('password') }}</div>
        </div>

        <!-- 2 Fixed Test Accounts with 2 Distinct Operational Rules -->
        <div class="rounded-xl border border-slate-200 bg-slate-50/90 p-2.5 space-y-2" data-testid="box_web_demo_accounts">
          <div class="text-[11.2px] font-bold text-slate-600">
            🧪 {{ bi('Tài khoản Test chuẩn (Chạm để điền nhanh — 2 vai trò vận hành):', 'テスト用アカウント（2種類の運用ロール・クリックで自動入力）:', 'Standard Test Accounts (Tap to fill — 2 operational roles):') }}
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-2">
            <button
              type="button"
              class="text-left rounded-lg border border-blue-200 bg-white hover:bg-blue-50/70 px-2.5 py-2 transition-colors cursor-pointer"
              data-testid="btn_demo_web_admin_01"
              @click="fillDemo('ADMIN-01')"
            >
              <div class="flex items-center justify-between gap-1">
                <span class="font-extrabold text-[12px] text-[#1E3A8A]">ADMIN-01 · Lê Hải Nam</span>
                <span class="badge info !text-[10px] !px-1.5 !py-0">{{ bi('Quản trị', '管理者', 'SysAdmin') }}</span>
              </div>
              <div class="text-[10.8px] text-slate-500 truncate mt-0.5">
                {{ bi('Toàn quyền Master, HĐ & Báo cáo ROP', '全マスタ・契約・ROP精算レポート', 'Full Master, Contracts & Billing ROP') }}
              </div>
            </button>

            <button
              type="button"
              class="text-left rounded-lg border border-emerald-200 bg-white hover:bg-emerald-50/70 px-2.5 py-2 transition-colors cursor-pointer"
              data-testid="btn_demo_web_disp_01"
              @click="fillDemo('DISP-001')"
            >
              <div class="flex items-center justify-between gap-1">
                <span class="font-extrabold text-[12px] text-emerald-900">DISP-001 · Trần Minh Quân</span>
                <span class="badge ok !text-[10px] !px-1.5 !py-0">{{ bi('Điều phối', '配車担当', 'Dispatch') }}</span>
              </div>
              <div class="text-[10.8px] text-slate-500 truncate mt-0.5">
                {{ bi('Lưới lịch 30 ngày, Gán BU & Cảnh báo sáng', '30日配車表・代車BU・朝礼アラート', '30-Day Matrix, BU Swap & Morning Alerts') }}
              </div>
            </button>
          </div>
        </div>

        <button
          class="btn btn-primary btn-lg btn-block nr-btn-submit"
          type="submit"
          data-testid="btn_login_web"
          :disabled="loggingIn"
        >
          <Loader2 v-if="loggingIn" class="w-4 h-4 animate-spin shrink-0" />
          <LogIn v-else class="w-4 h-4 shrink-0" />
          <span>{{ loggingIn ? bi('Đang xác thực...', '認証中...', 'Signing in...') : bi('Đăng nhập', 'ログイン', 'Sign In') }}</span>
        </button>
      </form>
      </NoriFormLoading>

      <div class="mt-[18px] pt-4 border-t border-[#EEF2F6] text-center">
        <NuxtLink
          data-testid="lnk_forgot_pw"
          to="/forgot-password"
          class="text-[13px] font-semibold"
        >
          {{ bi('Quên mật khẩu?', 'パスワードをお忘れの方', 'Forgot password?') }}
        </NuxtLink>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { Loader2, LogIn } from 'lucide-vue-next'
import { definePageMeta } from '#imports'
import type { NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { consumeDailyReLoginNotice } from '~/lib/noriApi'
import {
  consumePostLoginRedirect,
  rememberPostLoginRedirect
} from '~/lib/noriNavigationHistory'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'

definePageMeta({ layout: 'auth' })

let route: ReturnType<typeof useRoute> | undefined
try {
  route = useRoute()
} catch {
  route = undefined
}
const router = useRouter()
const { bi, lang, setLang, loginWebApi, msgText } = useNori()

const staffId = ref('')
const password = ref('')
const showPw = ref(false)
const errorMsg = ref('')
const dailyNoticeMsg = ref('')
const loggingIn = ref(false)

onMounted(() => {
  const rawRedirect = route?.query?.redirect
  if (typeof rawRedirect === 'string' && rawRedirect.trim()) {
    rememberPostLoginRedirect(rawRedirect)
  }
  if (consumeDailyReLoginNotice()) {
    dailyNoticeMsg.value = bi(
      '🔒 Phiên đăng nhập ngày trước đã kết thúc (bảo mật đăng nhập lại 1 lần/ngày). Vui lòng đăng nhập cho ngày làm việc hôm nay.',
      '🔒 前日のセッションが終了しました（1日1回再ログイン保護）。本日の業務のためログインしてください。',
      '🔒 Previous day session ended (once-per-day re-login security). Please sign in for today.'
    )
  }
})

const { touch, err, resetValidation, validateAll } = useFormValidation<'staffId' | 'password'>(() => {
  const id = staffId.value.trim()
  const pw = password.value.trim()
  return {
    staffId: !id
      ? msgText('MSG-COM-E02', ['Mã đăng nhập', 'ログインID', 'Staff ID'])
      : /\s/.test(id)
        ? bi('Mã đăng nhập không được chứa khoảng trắng.', 'ログインIDに空白は使用できません。', 'Login ID cannot contain spaces.')
        : '',
    password: !pw
      ? msgText('MSG-COM-E02', ['Mật khẩu', 'パスワード', 'Password'])
      : ''
  }
})

function fillDemo(id: string) {
  staffId.value = id
  password.value = 'Nori@2026'
  errorMsg.value = ''
  resetValidation()
}

function onLangSelect(e: Event) {
  const target = e.target as HTMLSelectElement
  setLang(target.value as NoriLang)
}

async function onSubmit() {
  if (loggingIn.value) return
  errorMsg.value = ''
  if (!validateAll()) return
  const id = staffId.value.trim().toUpperCase()
  const pw = password.value.trim()
  loggingIn.value = true
  try {
    const res = await loginWebApi(id, pw)
    if (!res.ok) {
      errorMsg.value = res.errorMsg || msgText('MSG-AUTH-E01')
      return
    }
    const rawRedirect = typeof route?.query?.redirect === 'string' ? route.query.redirect : null
    const destination = consumePostLoginRedirect(rawRedirect) || '/dispatch'
    await router.push(destination)
  } finally {
    loggingIn.value = false
  }
}
</script>
