<template>
  <div ref="rootRef" class="relative inline-flex items-center shrink-0">
    <button
      type="button"
      data-testid="btn_dispatch_status_legend"
      class="inline-flex items-center justify-center w-7 h-7 rounded-lg border transition-colors cursor-pointer shadow-2xs"
      :class="isOpen
        ? 'bg-blue-600 border-blue-600 text-white'
        : 'bg-white border-blue-200 text-blue-700 hover:bg-blue-50 hover:border-blue-400'"
      :title="bi(
        'Xem chú giải màu sắc & trạng thái lịch điều phối',
        '配車ステータス・色分け凡例を表示',
        'View dispatch status & color legend'
      )"
      :aria-label="bi(
        'Chú giải màu sắc & trạng thái lịch điều phối',
        '配車ステータス・色分け凡例',
        'Dispatch status & color legend'
      )"
      :aria-expanded="isOpen"
      @click.stop="toggleOpen"
    >
      <Info class="w-4 h-4 shrink-0" />
    </button>

    <div
      v-show="isOpen"
      data-testid="popover_dispatch_status_legend"
      role="dialog"
      class="max-sm:fixed max-sm:inset-x-3 max-sm:top-20 sm:absolute sm:right-0 sm:top-[calc(100%+8px)] sm:w-[620px] max-h-[80vh] overflow-y-auto z-50 rounded-xl bg-white border border-slate-200 shadow-xl text-left text-slate-800 font-normal"
      @click.stop
    >
      <!-- Header -->
      <div class="px-3.5 py-2.5 bg-slate-50 border-b border-slate-200 flex items-center justify-between gap-2 sticky top-0 z-10">
        <div class="flex items-center gap-1.5 font-extrabold text-[12.5px] text-slate-900">
          <Info class="w-4 h-4 text-blue-600 shrink-0" />
          <span>
            {{ bi(
              'Chú giải Màu sắc & Trạng thái Điều phối',
              '配車ステータス・色分け凡例',
              'Dispatch Status & Color Legend'
            ) }}
          </span>
        </div>
        <button
          type="button"
          data-testid="btn_close_dispatch_status_legend"
          class="inline-flex items-center justify-center w-6 h-6 rounded-md border border-slate-200 bg-white text-slate-500 hover:text-slate-800 hover:bg-slate-100 cursor-pointer transition-colors"
          :title="bi('Đóng', '閉じる', 'Close')"
          @click="closePopover"
        >
          <X class="w-3.5 h-3.5" />
        </button>
      </div>

      <!-- Body -->
      <div class="p-3.5 space-y-3 text-[11.5px]">
        <!-- Group 1: Trip & Dispatch Statuses -->
        <div class="space-y-1.5">
          <div class="text-[10.5px] font-extrabold uppercase tracking-wide text-slate-500">
            {{ bi(
              '1. Trạng thái Chuyến đi & Điều phối',
              '1. 配車・運行ステータス',
              '1. Trip & Dispatch Statuses'
            ) }}
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
            <div
              v-for="item in tripStatusItems"
              :key="item.testId"
              class="p-2 rounded-lg bg-slate-50/80 border border-slate-200/80 space-y-1"
            >
              <div>
                <span :data-testid="item.testId" :class="item.badgeClass">
                  {{ item.label }}
                </span>
              </div>
              <div class="text-[11px] text-slate-600 leading-snug">
                {{ item.desc }}
              </div>
            </div>
          </div>
        </div>

        <!-- Group 2: Special States, Maintenance & Holidays -->
        <div class="space-y-1.5">
          <div class="text-[10.5px] font-extrabold uppercase tracking-wide text-slate-500">
            {{ bi(
              '2. Trạng thái Đặc biệt, Bảo dưỡng & Lịch nghỉ',
              '2. 特別状態・整備・休日',
              '2. Special States, Maintenance & Holidays'
            ) }}
          </div>
          <div class="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
            <div
              v-for="item in specialStateItems"
              :key="item.testId"
              class="p-2 rounded-lg bg-slate-50/80 border border-slate-200/80 space-y-1"
            >
              <div>
                <span :data-testid="item.testId" :class="item.badgeClass">
                  {{ item.label }}
                </span>
              </div>
              <div class="text-[11px] text-slate-600 leading-snug">
                {{ item.desc }}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { Info, X } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'

interface LegendEntry {
  testId: string
  badgeClass: string
  label: string
  desc: string
}

const { bi } = useNori()
const isOpen = ref(false)
const rootRef = ref<HTMLElement | null>(null)

const PILL_BASE = 'inline-flex items-center gap-1 px-2 py-0.5 rounded-md border text-[10.5px] font-extrabold'

const tripStatusItems = computed<LegendEntry[]>(() => [
  {
    testId: 'legend_matrix_confirmed',
    badgeClass: `${PILL_BASE} bg-[#DCFCE7] text-[#065F46] border-[#86EFAC]`,
    label: `🟢 ${bi('Đã điều phối / Đủ thông tin', '手配確定・完了', 'Confirmed / Complete')}`,
    desc: bi(
      'Đã gán đủ Xe & Tài xế hợp lệ, sẵn sàng vận hành.',
      '車両・運転手が確定し運行準備が完了しています。',
      'Valid vehicle & driver assigned and ready for operation.'
    )
  },
  {
    testId: 'legend_matrix_sub_bu',
    badgeClass: `${PILL_BASE} bg-[#FEF9C3] text-[#854D0E] border-[#FDE047]`,
    label: `🔄 ${bi('Đổi Xe / Tài xế (BU)', '車両・運転手変更 (BU)', 'Changed Vehicle / Driver (BU)')}`,
    desc: bi(
      'Chuyến hợp đồng cố định đang chạy bằng Xe hoặc Tài xế thay thế (Backup).',
      '月極固定契約で代替車両または代替運転手（BU）が運行中です。',
      'Fixed-contract trip operating with a backup substitute vehicle or driver.'
    )
  },
  {
    testId: 'legend_matrix_need_sub',
    badgeClass: `${PILL_BASE} bg-[#FFE4E6] text-[#881337] border-[#FB7185] border-l-[3px] border-l-[#E11D48]`,
    label: `🚨 ${bi('Cần đổi Xe/TX khẩn', '代替手配要', 'Needs Urgent Sub')}`,
    desc: bi(
      'Xe bảo dưỡng/quá hạn đăng kiểm hoặc Tài xế nghỉ phép trùng lịch — cần gán BU.',
      '車両整備・車検切れ・運転手休暇と重複しており代替手配が必要です。',
      'Vehicle maintenance/expired inspection or driver leave conflicts with trip.'
    )
  },
  {
    testId: 'legend_dispatch_pending',
    badgeClass: `${PILL_BASE} bg-[#FEF3C7] text-[#92400E] border-[#FCD34D]`,
    label: `🟡 ${bi('Chờ bổ sung / Chờ duyệt', '要確認・承認待ち', 'Pending Info / Approval')}`,
    desc: bi(
      'Đơn thiếu Xe/Tài xế hoặc đang chờ Quản lý doanh nghiệp phê duyệt.',
      '車両・運転手未割当、または企業管理者の承認待ちです。',
      'Awaiting vehicle/driver assignment or corporate manager approval.'
    )
  },
  {
    testId: 'legend_dispatch_tentative',
    badgeClass: `${PILL_BASE} bg-slate-100 text-slate-700 border-slate-300`,
    label: `⚪ ${bi('Giữ chỗ tạm', '仮予約・下書き', 'Tentative / Draft')}`,
    desc: bi(
      'Đơn nháp hoặc lịch giữ chỗ tạm chưa chốt điều phối chính thức.',
      '正式確定前の仮予約または下書きデータです。',
      'Draft booking or tentative slot hold not yet finalized.'
    )
  },
  {
    testId: 'legend_dispatch_multileg',
    badgeClass: `${PILL_BASE} bg-[#CCFBF1] text-[#0F766E] border-[#5EEAD4]`,
    label: `+ ${bi('Chạy nối chuyến (Nhiều chuyến/ngày)', '同日複数便（連続運行）', 'Multi-leg trips same day')}`,
    desc: bi(
      'Xe hoặc Tài xế thực hiện nhiều chuyến nối tiếp nhau trong cùng ngày.',
      '同一車両または運転手が同日に複数便を連続運行します。',
      'Vehicle or driver runs multiple consecutive trips on the same day.'
    )
  }
])

const specialStateItems = computed<LegendEntry[]>(() => [
  {
    testId: 'legend_matrix_moff',
    badgeClass: `${PILL_BASE} bg-[#CCFBF1] text-[#115E59] border-[#2DD4BF] border-l-[3px] border-l-[#0D9488]`,
    label: `🏖️ ${bi('Khách báo nghỉ (Mở Pool)', '月極運休 (プール開放)', 'Customer Off (Pool Open)')}`,
    desc: bi(
      'Khách thuê tháng báo nghỉ ngày này — xe cố định được mở vào Pool xe trống.',
      '月極顧客の運休日。専属車両は空き車両プールに開放されます。',
      'Monthly customer off-day; dedicated vehicle is released into the free pool.'
    )
  },
  {
    testId: 'legend_matrix_leave',
    badgeClass: `${PILL_BASE} bg-[#FFEDD5] text-[#9A3412] border-[#FB923C] border-l-[3px] border-l-[#EA580C]`,
    label: `🟠 ${bi('Tài xế nghỉ phép', '運転手休暇', 'Driver Leave')}`,
    desc: bi(
      'Nghỉ cả ngày (khóa ô) hoặc nghỉ Ca sáng / Ca chiều (điều được ca còn lại).',
      '終日休暇（セルロック）または午前・午後半休（空き時間帯は配車可）。',
      'Full-day leave (locked) or AM/PM half-day leave (other shift bookable).'
    )
  },
  {
    testId: 'legend_matrix_maint',
    badgeClass: `${PILL_BASE} bg-[#FEE2E2] text-[#991B1B] border-[#F87171] border-l-[3px] border-l-[#DC2626]`,
    label: `🔧 ${bi('Xe bảo dưỡng / Sửa chữa', '車両整備・修理', 'Vehicle Maintenance')}`,
    desc: bi(
      'Xe đang trong kỳ bảo dưỡng định kỳ hoặc sửa chữa (khóa điều phối mới).',
      '定期点検または修理期間中のため新規配車はブロックされます。',
      'Vehicle is under scheduled maintenance or repair (new dispatch blocked).'
    )
  },
  {
    testId: 'legend_matrix_insp',
    badgeClass: `${PILL_BASE} bg-[#F3E8FF] text-[#6B21A8] border-[#C084FC] border-l-[3px] border-l-[#9333EA]`,
    label: `🛡️ ${bi('Quá hạn đăng kiểm', '車検期限切れ', 'Inspection Expired')}`,
    desc: bi(
      'Hạn đăng kiểm đã hết tại ngày xem (chặn gán chuyến cho tới khi gia hạn).',
      '対象日時点で車検期限切れのため更新まで配車不可です。',
      'Vehicle inspection expired on this date (blocked until renewed).'
    )
  },
  {
    testId: 'legend_matrix_warmup',
    badgeClass: `${PILL_BASE} bg-[#E0F2FE] text-[#075985] border-[#7DD3FC] border-l-[3px] border-l-[#0284C7]`,
    label: `🔑 ${bi('Nổ máy (≥5d)', '始動点検 (≥5日)', 'Warm-up Check (≥5d)')}`,
    desc: bi(
      'Nhắc nổ máy kiểm tra ắc-quy đối với xe đỗ liên tục từ 5 ngày trở lên.',
      '5日以上連続待機中の車両に対するバッテリー始動点検リマインダー。',
      'Engine & battery warm-up reminder for vehicles idle 5+ consecutive days.'
    )
  },
  {
    testId: 'legend_matrix_holiday',
    badgeClass: `${PILL_BASE} bg-[#FFE4E6] text-[#9F1239] border-[#FDA4AF]`,
    label: `🇻🇳 ${bi('Ngày lễ VN', 'ベトナム祝日', 'VN Public Holiday')}`,
    desc: bi(
      'Ngày nghỉ lễ chính thức theo lịch Nhà nước Việt Nam.',
      'ベトナムの法定祝日コラムです。',
      'Official Vietnam public holiday column.'
    )
  },
  {
    testId: 'legend_matrix_sunday',
    badgeClass: `${PILL_BASE} bg-[#FEF2F2] text-[#DC2626] border-[#FECACA]`,
    label: `🔴 ${bi('Chủ nhật (CN)', '日曜日', 'Sunday')}`,
    desc: bi(
      'Cột ngày nghỉ Chủ nhật hàng tuần trên lưới lịch.',
      'スケジュール表の日曜日コラムです。',
      'Weekly Sunday column on the schedule grid.'
    )
  }
])

function toggleOpen(): void {
  isOpen.value = !isOpen.value
}

function closePopover(): void {
  isOpen.value = false
}

function handleDocumentPointerDown(event: MouseEvent): void {
  if (!isOpen.value) return
  const target = event.target as Node | null
  if (rootRef.value && target && !rootRef.value.contains(target)) {
    isOpen.value = false
  }
}

function handleDocumentKeyDown(event: KeyboardEvent): void {
  if (isOpen.value && event.key === 'Escape') {
    isOpen.value = false
  }
}

onMounted(() => {
  if (typeof document !== 'undefined') {
    document.addEventListener('mousedown', handleDocumentPointerDown)
    document.addEventListener('keydown', handleDocumentKeyDown)
  }
})

onBeforeUnmount(() => {
  if (typeof document !== 'undefined') {
    document.removeEventListener('mousedown', handleDocumentPointerDown)
    document.removeEventListener('keydown', handleDocumentKeyDown)
  }
})
</script>
