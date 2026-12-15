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

        <!-- Quick Demo Credentials -->
        <div class="flex flex-wrap items-center gap-1.5 text-[11.5px]">
          <span class="muted font-semibold">{{ bi('Demo nhanh:', 'デモ入力:', 'Quick Demo:') }}</span>
          <button
            type="button"
            class="btn btn-sm !h-6 !px-2 !text-[11px]"
            @click="fillDemo('ADMIN-01')"
          >
            ADMIN-01
          </button>
          <button
            type="button"
            class="btn btn-sm !h-6 !px-2 !text-[11px]"
            @click="fillDemo('DISP-001')"
          >
            DISP-001
          </button>
          <button
            type="button"
            class="btn btn-sm !h-6 !px-2 !text-[11px]"
            @click="fillDemo('ADMIN-HP')"
          >
            ADMIN-HP
          </button>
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
import { ref } from 'vue'
import { useRouter } from 'vue-router'
import { Loader2, LogIn } from 'lucide-vue-next'
import { definePageMeta } from '#imports'
import type { NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'

definePageMeta({ layout: 'auth' })

const router = useRouter()
const { bi, lang, setLang, loginWebApi, msgText } = useNori()

const staffId = ref('')
const password = ref('')
const showPw = ref(false)
const errorMsg = ref('')
const loggingIn = ref(false)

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
    await router.push('/dispatch')
  } finally {
    loggingIn.value = false
  }
}
</script>
