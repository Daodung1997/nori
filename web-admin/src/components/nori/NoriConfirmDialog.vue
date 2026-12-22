<template>
  <Teleport to="body">
    <Transition name="nr-fade">
      <div
        v-if="noriConfirmState.open"
        class="fixed inset-0 z-[10050] bg-slate-900/40 backdrop-blur-[1.5px] grid place-items-center p-4 overflow-y-auto"
        data-testid="dlg_nori_confirm"
        role="alertdialog"
        aria-modal="true"
        @click.self="resolveNoriConfirm(false)"
      >
        <div
          class="w-full max-w-[440px] rounded-xl bg-white border border-slate-200 shadow-xl overflow-hidden animate-[nrModalPopIn_.15s_ease-out]"
          @click.stop
        >
          <!-- Minimal, Clean Header -->
          <div class="px-5 pt-4 pb-3 flex items-center justify-between gap-3 border-b border-slate-100">
            <div class="flex items-center gap-2.5 min-w-0">
              <div
                class="w-9 h-9 rounded-lg border grid place-items-center shrink-0"
                :class="toneIconBoxClass"
              >
                <Trash2 v-if="noriConfirmState.tone === 'danger'" class="w-4 h-4" />
                <AlertTriangle v-else-if="noriConfirmState.tone === 'warn'" class="w-4 h-4" />
                <CheckCircle2 v-else class="w-4 h-4" />
              </div>
              <h3 class="text-[15.5px] font-bold text-slate-900 leading-snug truncate" data-testid="lbl_nori_confirm_title">
                {{ resolvedTitle }}
              </h3>
            </div>

            <button
              type="button"
              class="w-7 h-7 rounded-md hover:bg-slate-100 border-0 bg-transparent text-slate-400 hover:text-slate-600 grid place-items-center cursor-pointer shrink-0 transition-colors"
              aria-label="Close"
              @click="resolveNoriConfirm(false)"
            >
              <X class="w-4 h-4" />
            </button>
          </div>

          <!-- Clean Body -->
          <div class="px-5 py-3.5 space-y-3 text-[13.5px] text-slate-600">
            <p class="leading-relaxed whitespace-pre-line" data-testid="lbl_nori_confirm_desc">
              {{ resolvedDescription }}
            </p>

            <!-- Simple Selected Items List -->
            <div
              v-if="noriConfirmState.items.length > 0"
              data-testid="box_nori_confirm_items"
              class="rounded-lg border border-slate-200 bg-slate-50 px-3 py-2 space-y-1.5"
            >
              <div v-if="hasMaskableData" class="flex items-center justify-between text-[11.5px] text-slate-500">
                <span>{{ bi(`Đã chọn ${noriConfirmState.items.length} mục`, `${noriConfirmState.items.length}件を選択`, `${noriConfirmState.items.length} item(s)`) }}</span>
                <button
                  type="button"
                  data-testid="btn_nori_confirm_privacy_toggle"
                  class="border-0 bg-transparent p-0 text-[11.5px] font-semibold text-blue-600 hover:underline cursor-pointer"
                  @click="toggleNoriConfirmPrivacyMask"
                >
                  {{ noriConfirmState.privacyMasked
                    ? bi('Hiện SĐT/Email', '詳細表示', 'Show full')
                    : bi('Ẩn bớt', 'マスク表示', 'Hide') }}
                </button>
              </div>

              <ul class="m-0 pl-4 space-y-0.5 max-h-[120px] overflow-y-auto text-[12.5px] text-slate-700">
                <li
                  v-for="(item, idx) in previewItems"
                  :key="`${idx}-${item}`"
                  class="truncate"
                >
                  {{ formatItemText(item) }}
                </li>
                <li v-if="remainingItemsCount > 0" class="text-slate-500 font-medium list-none -ml-4 pt-0.5">
                  + {{ remainingItemsCount }} {{ bi('bản ghi khác...', '件のレコード...', 'more...') }}
                </li>
              </ul>
            </div>

            <div
              class="text-[11.5px] text-slate-400 flex items-center justify-between"
              data-testid="bar_nori_confirm_privacy_audit"
            >
              <span>{{ bi('Thực hiện bởi:', '実行者:', 'By:') }} {{ operatorIdentity }}</span>
            </div>
          </div>

          <!-- Clean Footer -->
          <div class="px-5 py-3 bg-slate-50/70 border-t border-slate-100 flex items-center justify-end gap-2">
            <button
              type="button"
              data-testid="btn_nori_confirm_cancel"
              class="btn !h-9 !px-4 !text-[13px]"
              @click="resolveNoriConfirm(false)"
            >
              {{ resolvedCancelText }}
            </button>

            <button
              ref="confirmBtnRef"
              type="button"
              data-testid="btn_nori_confirm_accept"
              class="btn !h-9 !px-4 !text-[13px]"
              :class="toneConfirmBtnClass"
              @click="resolveNoriConfirm(true)"
            >
              {{ resolvedConfirmText }}
            </button>
          </div>
        </div>
      </div>
    </Transition>
  </Teleport>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { AlertTriangle, CheckCircle2, Trash2, X } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import {
  maskPrivateText,
  noriConfirmState,
  resolveNoriConfirm,
  toggleNoriConfirmPrivacyMask
} from '~/composables/useNoriConfirm'
import { authAccountRef } from '~/lib/noriApi'

const { bi, msgText } = useNori()
const confirmBtnRef = ref<HTMLButtonElement | null>(null)

const MAX_PREVIEW_ITEMS = 6

const previewItems = computed(() => noriConfirmState.items.slice(0, MAX_PREVIEW_ITEMS))
const remainingItemsCount = computed(() => Math.max(0, noriConfirmState.items.length - MAX_PREVIEW_ITEMS))

const hasMaskableData = computed(() =>
  noriConfirmState.maskSensitive && noriConfirmState.items.some(it => maskPrivateText(it) !== it)
)

function formatItemText(item: string): string {
  if (noriConfirmState.maskSensitive && noriConfirmState.privacyMasked) {
    return maskPrivateText(item)
  }
  return item
}

const operatorIdentity = computed(() => {
  const acc = authAccountRef.value
  if (!acc) return 'NORI Admin'
  const code = acc.login_id || acc.id
  return acc.full_name ? `${code} · ${acc.full_name}` : code
})

const resolvedTitle = computed(() => {
  if (noriConfirmState.title) return noriConfirmState.title
  if (noriConfirmState.tone === 'danger') {
    const cnt = noriConfirmState.items.length
    return cnt > 1
      ? bi(`Xóa ${cnt} bản ghi đã chọn?`, `選択した ${cnt} 件を削除しますか？`, `Delete ${cnt} selected records?`)
      : bi('Xác nhận xóa bản ghi?', 'このレコードを削除しますか？', 'Delete record?')
  }
  return bi('Xác nhận thao tác', '操作の確認', 'Confirm Action')
})

const resolvedDescription = computed(() => {
  if (noriConfirmState.description) return noriConfirmState.description
  return msgText('MSG-COM-C01')
})

const resolvedConfirmText = computed(() => {
  if (noriConfirmState.confirmText) return noriConfirmState.confirmText
  if (noriConfirmState.tone === 'danger') {
    const cnt = noriConfirmState.items.length
    return cnt > 1
      ? bi(`Xóa (${cnt})`, `削除 (${cnt})`, `Delete (${cnt})`)
      : bi('Xóa', '削除', 'Delete')
  }
  return bi('Xác nhận', '確定', 'Confirm')
})

const resolvedCancelText = computed(() =>
  noriConfirmState.cancelText || bi('Hủy', 'キャンセル', 'Cancel')
)

const toneIconBoxClass = computed(() => {
  switch (noriConfirmState.tone) {
    case 'danger':
      return 'bg-rose-50 border-rose-100 text-rose-600'
    case 'warn':
      return 'bg-amber-50 border-amber-100 text-amber-600'
    case 'teal':
      return 'bg-teal-50 border-teal-100 text-teal-600'
    default:
      return 'bg-blue-50 border-blue-100 text-blue-600'
  }
})

const toneConfirmBtnClass = computed(() => {
  switch (noriConfirmState.tone) {
    case 'danger':
      return 'btn-danger'
    case 'warn':
      return 'btn-warn'
    case 'teal':
      return 'btn-teal'
    default:
      return 'btn-primary'
  }
})

function onGlobalKeyDown(e: KeyboardEvent): void {
  if (!noriConfirmState.open) return
  if (e.key === 'Escape') {
    e.preventDefault()
    resolveNoriConfirm(false)
  }
}

watch(
  () => noriConfirmState.open,
  async (isOpen) => {
    if (isOpen) {
      await nextTick()
      confirmBtnRef.value?.focus()
    }
  }
)

onMounted(() => {
  if (typeof window !== 'undefined') {
    window.addEventListener('keydown', onGlobalKeyDown)
  }
})

onBeforeUnmount(() => {
  if (typeof window !== 'undefined') {
    window.removeEventListener('keydown', onGlobalKeyDown)
  }
})
</script>
