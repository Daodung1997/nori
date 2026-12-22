<template>
  <div
    v-if="toasts.length"
    class="nr-toast-wrap"
    data-testid="box_toast_stack"
    @mouseenter="pauseToasts"
    @mouseleave="resumeToasts"
  >
    <!-- Single-click Clear All bar whenever 2+ notifications are active -->
    <div
      v-if="toasts.length >= 2"
      class="flex justify-end"
    >
      <button
        type="button"
        data-testid="btn_clear_all_toasts"
        class="px-2.5 py-1 rounded-full bg-slate-900/85 hover:bg-slate-900 text-white text-[11px] font-extrabold border border-white/15 shadow-md cursor-pointer transition-colors"
        @click="clearAllToasts"
      >
        ✕ {{ bi(`Đóng tất cả (${toasts.length})`, `すべて閉じる (${toasts.length})`, `Dismiss all (${toasts.length})`) }}
      </button>
    </div>

    <div
      v-for="item in toasts"
      :key="item.id"
      class="nr-toast flex-col !gap-2"
      :class="item.type"
      :data-testid="item.groupKey ? `toast_group_${item.groupKey}` : undefined"
    >
      <!-- Top Row: Icon + Title / Message + Coalesced Counter + Close Button -->
      <div class="flex items-start gap-2 w-full min-w-0">
        <div class="flex-1 min-w-0">
          <div
            v-if="item.title"
            class="flex items-center gap-1.5 flex-wrap mb-0.5"
          >
            <b class="text-[13px] text-slate-900 leading-snug">
              {{ typeIcon(item.type) }}{{ item.title }}
            </b>
            <span
              v-if="(item.totalUnique || item.count || 1) > 1"
              data-testid="badge_toast_coalesced_count"
              class="px-1.5 py-0.2 rounded-full text-[10.5px] font-extrabold bg-rose-600 text-white"
            >
              {{ item.totalUnique || item.count }}
            </span>
          </div>
          <div class="text-[12.5px] text-slate-700 leading-snug">
            <b v-if="!item.title">{{ typeIcon(item.type) }}</b>{{ item.text }}
            <span
              v-if="!item.title && (item.count || 1) > 1"
              class="ml-1 px-1.5 py-0.2 rounded-full text-[10.5px] font-extrabold bg-slate-200 text-slate-700"
            >
              ×{{ item.count }}
            </span>
          </div>
        </div>

        <button
          type="button"
          data-testid="btn_close_toast"
          class="w-6 h-6 rounded-md border-none bg-transparent hover:bg-slate-100 cursor-pointer text-[#64748B] hover:text-slate-900 font-bold shrink-0 grid place-items-center"
          :aria-label="bi('Đóng', '閉じる', 'Close')"
          @click="removeToast(item.id)"
        >
          ✕
        </button>
      </div>

      <!-- Compact Coalesced Sub-Items Digest (max 3 shown + "+K more") -->
      <div
        v-if="item.subItems && item.subItems.length"
        class="w-full rounded-lg bg-slate-50 border border-slate-200/90 px-2.5 py-1.5 space-y-1 text-[11.5px]"
      >
        <div
          v-for="sub in item.subItems"
          :key="sub.id"
          class="flex items-center justify-between gap-2 min-w-0"
        >
          <span class="font-bold text-slate-800 truncate">{{ sub.label }}</span>
          <span
            v-if="sub.meta"
            class="text-[10.5px] font-semibold text-rose-700 whitespace-nowrap shrink-0"
          >
            {{ sub.meta }}
          </span>
        </div>
        <div
          v-if="(item.totalUnique || 0) > item.subItems.length"
          class="text-[11px] font-extrabold text-blue-700 pt-0.5 border-t border-slate-200/70"
        >
          {{ bi(
            `+ ${(item.totalUnique || 0) - item.subItems.length} cảnh báo khác đang chờ kiểm tra...`,
            `+ 他 ${(item.totalUnique || 0) - item.subItems.length} 件の未確認アラート...`,
            `+ ${(item.totalUnique || 0) - item.subItems.length} more pending alert(s)...`
          ) }}
        </div>
      </div>

      <!-- Action Footer: 1-Click Detail & Triage / Snooze -->
      <div
        v-if="item.actionLabel || item.secondaryActionLabel"
        class="w-full flex items-center justify-end gap-1.5 pt-0.5"
      >
        <button
          v-if="item.secondaryActionLabel"
          type="button"
          data-testid="btn_toast_secondary_action"
          class="h-7 px-2.5 rounded-lg border border-slate-200 bg-slate-50 hover:bg-slate-100 text-slate-600 text-[11.5px] font-bold cursor-pointer transition-colors"
          @click="onSecondaryClick(item)"
        >
          {{ item.secondaryActionLabel }}
        </button>
        <button
          v-if="item.actionLabel"
          type="button"
          data-testid="btn_toast_detail_action"
          class="h-7 px-3 rounded-lg border-0 bg-[#1D4ED8] hover:bg-[#1E40AF] text-white text-[11.5px] font-extrabold cursor-pointer transition-colors shadow-xs"
          @click="onPrimaryClick(item)"
        >
          {{ item.actionLabel }}
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import type { ToastItem, ToastType } from '~/types/nori'
import { useNori } from '~/composables/useNori'

const { toasts, bi, removeToast, clearAllToasts, pauseToasts, resumeToasts } = useNori()

function typeIcon(t: ToastType): string {
  if (t === 'Error') return '⚠️ '
  if (t === 'Warning') return '🔔 '
  return '✅ '
}

function onPrimaryClick(item: ToastItem): void {
  const fn = item.onAction
  removeToast(item.id)
  if (fn) fn()
}

function onSecondaryClick(item: ToastItem): void {
  const fn = item.onSecondaryAction
  removeToast(item.id)
  if (fn) fn()
}
</script>
