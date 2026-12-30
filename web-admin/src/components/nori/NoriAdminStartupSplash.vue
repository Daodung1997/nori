<template>
  <div
    class="fixed inset-0 z-[120] flex flex-col justify-between overflow-y-auto bg-gradient-to-br from-[#06112B] via-[#10255E] to-[#1D4ED8] px-6 py-8 text-white select-none"
    data-testid="scr_admin_startup_splash"
  >
    <!-- Ambient Background Glow Orbs -->
    <div class="pointer-events-none fixed -top-24 -right-20 h-80 w-80 rounded-full bg-blue-400/20 blur-3xl" />
    <div class="pointer-events-none fixed -bottom-28 -left-20 h-96 w-96 rounded-full bg-sky-400/15 blur-3xl" />

    <!-- Top Enterprise Badge -->
    <div class="relative z-10 flex justify-center pt-1">
      <div class="inline-flex items-center gap-2 rounded-full border border-white/20 bg-white/10 px-4 py-1.5 text-[11px] font-extrabold tracking-wider text-blue-100 backdrop-blur-xs">
        <span>✦</span>
        <span>{{ bi('TRUNG TÂM ĐIỀU PHỐI & QUẢN TRỊ ĐỘI XE NORI', 'NORI フリート管理・配車コマンドセンター', 'NORI FLEET & DISPATCH COMMAND CENTER') }}</span>
      </div>
    </div>

    <!-- Center Logo Emblem & Welcome Message -->
    <div class="relative z-10 mx-auto my-8 flex max-w-lg flex-col items-center text-center">
      <div class="relative mb-6 flex items-center justify-center">
        <div class="absolute h-28 w-28 animate-ping rounded-3xl bg-blue-400/15 [animation-duration:2.4s]" />
        <div class="relative flex h-24 w-24 items-center justify-center rounded-3xl border border-white/30 bg-white p-3.5 shadow-2xl">
          <img
            :src="adminLogoUrl"
            alt="NORI Control"
            class="h-full w-full object-contain"
          >
        </div>
      </div>

      <div class="inline-flex items-center gap-2">
        <h1 class="text-3xl sm:text-[34px] font-black tracking-tight text-white">
          NORI Control
        </h1>
        <span class="rounded-md border border-sky-300/35 bg-sky-400/15 px-2 py-0.5 text-[11px] font-extrabold text-sky-100">
          ADMIN R01
        </span>
      </div>

      <p class="mt-2.5 text-[16px] sm:text-[17px] font-bold text-blue-50">
        {{ bi(
          'Chào mừng Quản trị viên & Điều phối viên trở lại',
          '管理者・配車オペレーターの皆様、ようこそ',
          'Welcome back, Fleet Operations & Dispatch Team'
        ) }}
      </p>

      <p class="mt-2 max-w-md text-[12.8px] leading-relaxed font-medium text-blue-100/80">
        {{ bi(
          'Lưới điều phối 30 ngày · Quản lý Hợp đồng, Khách hàng & Đội xe · Đối soát Báo cáo Thanh toán chuẩn xác',
          '30日配車マトリクス・契約/顧客/車両マスター管理・請求および運行日報の自動照合',
          '30-Day Dispatch Matrix · Contracts, Customers & Fleet Master · Automated Billing & Report Reconciliation'
        ) }}
      </p>
    </div>

    <!-- Bottom Session Verification Progress Box -->
    <div class="relative z-10 mx-auto w-full max-w-md pb-1">
      <div class="rounded-2xl border border-white/20 bg-white/10 px-4.5 py-3.5 backdrop-blur-md shadow-lg">
        <div class="flex items-center gap-3">
          <Loader2 class="h-4.5 w-4.5 shrink-0 animate-spin text-sky-300" />
          <span
            class="truncate text-[12.8px] font-bold text-white"
            data-testid="lbl_admin_splash_status"
          >
            {{ stageLabel }}
          </span>
        </div>

        <div class="mt-2.5 h-1.5 w-full overflow-hidden rounded-full bg-white/15">
          <div
            class="h-full rounded-full bg-gradient-to-r from-sky-300 via-blue-400 to-indigo-300 transition-all duration-300"
            :class="progressWidthClass"
          />
        </div>

        <div class="mt-2.5 flex items-center justify-center gap-1.5 text-[11px] font-semibold text-blue-100/75">
          <ShieldCheck class="h-3.5 w-3.5 shrink-0 text-sky-300" />
          <span class="truncate">
            {{ bi(
              'Bảo mật phiên theo ngày (UTC+7) · Mã hóa AES-256-GCM',
              '日次セッション保護 (UTC+7) · AES-256-GCM 暗号化通信',
              'Daily session guard (UTC+7) · AES-256-GCM encrypted'
            ) }}
          </span>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { Loader2, ShieldCheck } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import type { AdminBootStage } from '~/lib/noriApi'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'

const props = withDefaults(
  defineProps<{
    stage?: AdminBootStage
  }>(),
  {
    stage: 'checking'
  }
)

const { bi } = useNori()

const stageLabel = computed(() => {
  if (props.stage === 'verifying') {
    return bi(
      'Đang xác thực khóa phiên & quyền Quản trị viên (R01)...',
      'セッショントークンと管理者権限 (R01) を確認中...',
      'Verifying session token & Administrator (R01) privileges...'
    )
  }
  if (props.stage === 'routing') {
    return bi(
      'Phiên hợp lệ · Đang mở không gian làm việc của bạn...',
      '認証完了・ワークスペースを開いています...',
      'Session verified · Opening your workspace...'
    )
  }
  return bi(
    'Đang khởi tạo hệ thống & kiểm tra trạng thái đăng nhập...',
    'システムを初期化・ログイン状態を確認中...',
    'Initializing system & checking login session...'
  )
})

const progressWidthClass = computed(() => {
  if (props.stage === 'routing') return 'w-full'
  if (props.stage === 'verifying') return 'w-3/4'
  return 'w-2/5'
})
</script>
