<template>
  <div class="nr-auth-wrap">
    <div class="nr-auth-card">
      <div class="flex justify-between items-center mb-[22px]">
        <div class="flex items-center gap-2">
          <span class="w-7 h-7 rounded-lg bg-[var(--nr-primary)] text-white inline-grid place-items-center font-black text-sm">N</span>
          <span class="font-extrabold text-[15px] text-[#0F172A] tracking-tight">NORI</span>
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
        <div class="nr-auth-icon" aria-hidden="true">
          <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
            <rect x="2" y="3" width="20" height="14" rx="2" ry="2" />
            <line x1="8" y1="21" x2="16" y2="21" />
            <line x1="12" y1="17" x2="12" y2="21" />
          </svg>
        </div>
        <h1 data-testid="lbl_system_name" class="text-[21px] text-[#0F172A] tracking-tight font-bold">
          {{ bi('NORI — Điều phối & Quản trị Xe', 'NORI — 配車・車両管理Web', 'NORI — Dispatch & Fleet Admin') }}
        </h1>
      </div>

      <div v-if="errorMsg" class="alert error mb-4" data-testid="lbl_auth_error">
        {{ errorMsg }}
      </div>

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
          class="btn btn-primary btn-lg btn-block"
          type="submit"
          data-testid="btn_login_web"
        >
          {{ bi('🔐 Đăng nhập', '🔐 ログイン', '🔐 Sign In') }}
        </button>
      </form>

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
import { definePageMeta } from '#imports'
import type { NoriLang } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'

definePageMeta({ layout: 'auth' })

const router = useRouter()
const { bi, lang, setLang, loginWebApi, msgText } = useNori()

const staffId = ref('')
const password = ref('')
const showPw = ref(false)
const errorMsg = ref('')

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
  errorMsg.value = ''
  if (!validateAll()) return
  const id = staffId.value.trim().toUpperCase()
  const pw = password.value.trim()
  const res = await loginWebApi(id, pw)
  if (!res.ok) {
    errorMsg.value = res.errorMsg || msgText('MSG-AUTH-E01')
    return
  }
  await router.push('/dispatch')
}
</script>
