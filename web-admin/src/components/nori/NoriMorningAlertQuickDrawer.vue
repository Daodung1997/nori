<template>
  <Teleport to="body">
    <div
      v-if="morningDrawerOpenRef"
      class="fixed inset-0 z-[10020] bg-slate-950/45 backdrop-blur-[1.5px] flex justify-end"
      data-testid="drw_morning_alert_triage"
      @click.self="closeMorningAlertDrawer"
    >
      <aside class="w-full max-w-[540px] h-full bg-white shadow-2xl border-l border-slate-200 flex flex-col overflow-hidden">
        <!-- Drawer Header -->
        <div class="px-4 py-3 bg-gradient-to-r from-rose-600 to-rose-700 text-white flex items-start justify-between gap-3 shrink-0">
          <div class="min-w-0">
            <div class="flex items-center gap-2 flex-wrap">
              <span class="text-[15px] font-extrabold">
                🚨 {{ bi('Xử lý Nhanh Cảnh báo Sáng', '朝未出発アラート迅速対応', 'Morning Alerts Quick Triage') }}
              </span>
              <span class="px-2 py-0.5 rounded-full bg-white/20 text-[11px] font-extrabold">
                {{ summary.pending_call_count }} {{ bi('cần gọi', '要架電', 'pending') }}
              </span>
            </div>
            <div class="text-[11.5px] text-rose-100 mt-0.5">
              {{ bi(
                `Ngày ${morningDrawerDateRef} · Gọi kiểm tra tài xế & chốt trạng thái ngay không cần rời màn hình`,
                `${morningDrawerDateRef} · 現在の画面を離れずに電話確認・ステータス確定が可能`,
                `${morningDrawerDateRef} · Call driver & resolve inline without leaving your current page`
              ) }}
            </div>
          </div>

          <button
            type="button"
            data-testid="btn_close_morning_drawer"
            class="w-8 h-8 rounded-lg bg-white/15 hover:bg-white/25 border-0 text-white inline-flex items-center justify-center cursor-pointer shrink-0"
            aria-label="Close"
            @click="closeMorningAlertDrawer"
          >
            <X class="w-4 h-4" />
          </button>
        </div>

        <!-- Quick Batch Toolbar: Filter + Mark All Read + Snooze Popups + Open Full Page -->
        <div class="px-3.5 py-2.5 bg-slate-50 border-b border-slate-200 flex flex-col gap-2 shrink-0">
          <div class="flex items-center justify-between gap-1.5 flex-wrap">
            <div class="inline-flex rounded-lg bg-slate-200/80 p-0.5 text-[11.5px] font-bold">
              <button
                type="button"
                class="px-2.5 py-1 rounded-md border-0 cursor-pointer transition-colors"
                :class="drawerFilter === 'pending_call' ? 'bg-white text-rose-700 shadow-xs' : 'bg-transparent text-slate-600'"
                @click="setDrawerFilter('pending_call')"
              >
                📞 {{ bi('Chờ gọi', '要架電', 'Pending') }} ({{ summary.pending_call_count }})
              </button>
              <button
                type="button"
                class="px-2.5 py-1 rounded-md border-0 cursor-pointer transition-colors"
                :class="drawerFilter === 'unread' ? 'bg-white text-rose-700 shadow-xs' : 'bg-transparent text-slate-600'"
                @click="setDrawerFilter('unread')"
              >
                🔴 {{ bi('Chưa đọc', '未読', 'Unread') }} ({{ summary.unread_count }})
              </button>
              <button
                type="button"
                class="px-2.5 py-1 rounded-md border-0 cursor-pointer transition-colors"
                :class="drawerFilter === 'all' ? 'bg-white text-blue-700 shadow-xs' : 'bg-transparent text-slate-600'"
                @click="setDrawerFilter('all')"
              >
                {{ bi('Tất cả', 'すべて', 'All') }} ({{ summary.alert_total }})
              </button>
            </div>

            <NuxtLink
              :to="{ path: '/morning-alerts', query: { date: morningDrawerDateRef, ...(morningDrawerFocusIdRef ? { focus: morningDrawerFocusIdRef } : {}) } }"
              data-testid="lnk_drawer_open_full_morning_alerts"
              class="btn btn-sm !h-7 !px-2.5 !text-[11.5px] !no-underline"
              @click="closeMorningAlertDrawer"
            >
              <span>{{ bi('Mở toàn trang', '一覧ページへ', 'Full Page') }}</span>
              <ExternalLink class="w-3 h-3 shrink-0" />
            </NuxtLink>
          </div>

          <div class="flex items-center justify-between gap-2 flex-wrap">
            <button
              v-if="summary.unread_count > 0"
              type="button"
              data-testid="btn_drawer_mark_all_read"
              class="btn btn-sm !h-7 !px-2.5 !text-[11.5px] !bg-white !border-emerald-300 !text-emerald-800"
              :disabled="batchMarking"
              @click="markAllReadInDrawer"
            >
              <CheckCheck class="w-3.5 h-3.5 shrink-0" />
              <span>{{ bi(`Đánh dấu Đã đọc tất cả (${summary.unread_count})`, `すべて既読にする (${summary.unread_count})`, `Mark All Read (${summary.unread_count})`) }}</span>
            </button>
            <span v-else class="text-[11.5px] font-semibold text-emerald-700">
              ✓ {{ bi('Đã đọc hết thông báo mới', '未読アラートはありません', 'All alerts read') }}
            </span>

            <button
              type="button"
              data-testid="btn_drawer_toggle_snooze"
              class="btn btn-sm !h-7 !px-2.5 !text-[11px]"
              :class="isSnoozed ? '!bg-amber-100 !border-amber-300 !text-amber-900' : '!bg-white'"
              @click="togglePopupSnooze"
            >
              <BellOff v-if="!isSnoozed" class="w-3.5 h-3.5 shrink-0" />
              <BellRing v-else class="w-3.5 h-3.5 shrink-0" />
              <span>
                {{ isSnoozed
                  ? bi('Đang tạm ẩn popup (Bật lại)', 'ポップアップ一時停止中（再開）', 'Popups Snoozed (Resume)')
                  : bi('Tạm ẩn popup 30 phút', 'ポップアップを30分停止', 'Snooze Popups 30m') }}
              </span>
            </button>
          </div>
        </div>

        <!-- Scrollable Alert Cards -->
        <div class="flex-1 min-h-0 overflow-y-auto p-3.5 space-y-2.5 bg-slate-50/50">
          <div v-if="loading && !orderedAlerts.length" class="py-10 text-center text-[12.5px] text-slate-500 font-semibold">
            ⏳ {{ bi('Đang tải danh sách cảnh báo...', 'アラートを読み込み中...', 'Loading morning alerts...') }}
          </div>

          <div
            v-else-if="!orderedAlerts.length"
            class="p-6 rounded-xl bg-emerald-50 border border-emerald-200 text-center space-y-1"
          >
            <div class="font-extrabold text-[13.5px] text-emerald-900">
              ✅ {{ bi('Không còn cảnh báo nào cần xử lý ở bộ lọc này!', '対応待ちのアラートはありません！', 'No pending alerts in this view!') }}
            </div>
            <div class="text-[12px] text-emerald-700">
              {{ bi('Tất cả các tài xế trong danh sách đã được gọi xác nhận hoặc đã di chuyển.', '対象車両はすべて確認済みまたは移動開始しています。', 'All drivers in this list have been verified or started moving.') }}
            </div>
          </div>

          <div
            v-for="al in orderedAlerts"
            :key="al.id"
            :data-testid="`drw_card_alert_${al.id}`"
            class="rounded-xl border p-3 bg-white shadow-xs space-y-2 transition-all"
            :class="[
              al.id === morningDrawerFocusIdRef ? 'ring-2 ring-blue-600 border-blue-400' : (!al.is_read ? 'border-rose-300 bg-rose-50/40' : 'border-slate-200')
            ]"
          >
            <!-- Top Row: Vehicle, Driver, Pickup Time & Severity -->
            <div class="flex items-start justify-between gap-2">
              <div class="min-w-0">
                <div class="flex items-center gap-1.5 flex-wrap">
                  <span
                    v-if="!al.is_read"
                    class="px-1.5 py-0.5 rounded bg-rose-600 text-white text-[10px] font-extrabold"
                  >
                    {{ bi('MỚI', '未読', 'NEW') }}
                  </span>
                  <b class="text-[13.5px] text-slate-900">👤 {{ al.driver_name || '—' }}</b>
                  <span class="badge info text-[11px]">🚘 {{ al.plate_no }}</span>
                  <span class="badge text-[10.5px]">#{{ al.booking_no }}</span>
                </div>
                <div class="text-[11.5px] text-slate-600 mt-0.5">
                  🧑‍💼 {{ al.passenger_name }}
                  <template v-if="al.customer_name"> · {{ al.customer_name }}</template>
                </div>
              </div>

              <span class="px-2 py-0.5 rounded-lg bg-blue-600 text-white text-[11px] font-extrabold shrink-0">
                🕐 {{ al.pickup_time }}
              </span>
            </div>

            <!-- Route, ETA Comparison & Check-In Info -->
            <div class="rounded-lg bg-slate-50 border border-slate-200/90 p-2.5 text-[11.5px] space-y-1">
              <div class="text-slate-800">
                📍 <b>{{ bi('Điểm hẹn:', '迎車:', 'Pickup:') }}</b> {{ al.pickup_address }}
              </div>
              <div class="flex items-center justify-between gap-2 flex-wrap">
                <span class="text-slate-600">
                  🕛 00:00: <b>{{ al.baseline_distance_km }}km · {{ al.baseline_eta_minutes }}p</b>
                  ➔ ⏰ {{ al.last_check_slot }}: <b class="text-rose-700">{{ al.current_distance_km }}km · {{ al.current_eta_minutes }}p</b>
                </span>
                <a
                  :href="buildDirectionsUrl(al)"
                  target="_blank"
                  rel="noopener noreferrer"
                  class="font-bold text-blue-700 hover:underline"
                >
                  🗺️ Maps ↗
                </a>
              </div>
              <div class="flex items-center justify-between gap-2 flex-wrap pt-0.5">
                <span
                  v-if="!al.driver_checked_in"
                  class="text-[10.5px] font-extrabold text-rose-700"
                >
                  🚨 {{ bi('Chưa Check-in App Tài xế', 'アプリ未チェックイン', 'Not Checked In on App') }}
                </span>
                <span v-else class="text-[10.5px] font-bold text-emerald-700">
                  ✅ {{ bi(`Đã Check-in ${al.driver_checkin_time}`, `出勤済 ${al.driver_checkin_time}`, `CI ${al.driver_checkin_time}`) }}
                </span>
                <span class="text-[11px] font-bold text-slate-500">
                  {{ bi(`Quét ${al.check_count} lần`, `${al.check_count}回検知`, `Checked ${al.check_count}x`) }}
                </span>
              </div>
            </div>

            <!-- Operator Quick Note + 1-Click Resolution Actions -->
            <input
              v-model="noteInputs[al.id]"
              type="text"
              class="input !h-8 !text-[12px]"
              :placeholder="bi('Ghi chú nhanh sau khi gọi kiểm tra...', '電話確認メモ...', 'Quick call verification note...')"
            >

            <div class="flex items-center justify-between gap-1.5 flex-wrap">
              <div class="flex items-center gap-1.5">
                <a
                  v-if="al.driver_phone"
                  :href="`tel:${cleanPhone(al.driver_phone)}`"
                  class="btn btn-sm btn-primary !h-8 !px-2.5 !text-[11.5px] !no-underline"
                  @click="onCallDriver(al)"
                >
                  <PhoneCall class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ al.driver_phone }}</span>
                </a>
                <button
                  v-if="!al.is_read"
                  type="button"
                  class="btn btn-sm !h-8 !px-2 !text-[11px]"
                  :disabled="actingId === al.id"
                  @click="markSingleRead(al)"
                >
                  ✓ {{ bi('Đã đọc', '既読', 'Read') }}
                </button>
              </div>

              <div v-if="al.call_status === 'PENDING'" class="flex items-center gap-1.5">
                <button
                  type="button"
                  :data-testid="`btn_drw_confirm_${al.id}`"
                  class="btn btn-sm btn-teal !h-8 !px-2.5 !text-[11.5px]"
                  :disabled="actingId === al.id"
                  @click="resolveAlert(al, 'CALLED_CONFIRMED')"
                >
                  ✅ {{ bi('TX đang đi', '出発確認', 'En Route') }}
                </button>
                <button
                  type="button"
                  :data-testid="`btn_drw_need_bu_${al.id}`"
                  class="btn btn-sm btn-warn !h-8 !px-2.5 !text-[11.5px]"
                  :disabled="actingId === al.id"
                  @click="resolveAlert(al, 'NO_ANSWER_NEED_SUB')"
                >
                  🔄 {{ bi('Đổi xe BU', '代替BU', 'Need BU') }}
                </button>
              </div>
              <span v-else class="badge ok text-[11px]">
                ✓ {{ al.call_status === 'NO_ANSWER_NEED_SUB' ? bi('Đã chuyển BU', 'BU手配済', 'Flagged BU') : bi('Đã xác nhận', '確認済', 'Verified') }}
              </span>
            </div>
          </div>
        </div>
      </aside>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { BellOff, BellRing, CheckCheck, ExternalLink, PhoneCall, X } from 'lucide-vue-next'
import {
  buildDirectionsUrl,
  cleanPhone,
  closeMorningAlertDrawer,
  isMorningPopupSnoozedComputed,
  morningDrawerDateRef,
  morningDrawerFocusIdRef,
  morningDrawerOpenRef,
  snoozeMorningAlertPopups,
  unsnoozeMorningAlertPopups,
  type MorningAlertDto,
  type MorningSummaryDto
} from '~/composables/useMorningAlertTriage'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'

const { TODAY, bi, toast } = useNori()

const loading = ref(false)
const batchMarking = ref(false)
const actingId = ref<string | null>(null)
const drawerFilter = ref<'pending_call' | 'unread' | 'all'>('pending_call')
const alerts = ref<MorningAlertDto[]>([])
const noteInputs = reactive<Record<string, string>>({})
const summary = reactive<MorningSummaryDto>({
  baseline_total: 0,
  moved_on_time_count: 0,
  alert_total: 0,
  unread_count: 0,
  pending_call_count: 0,
  called_confirmed_count: 0,
  need_sub_count: 0
})

const isSnoozed = isMorningPopupSnoozedComputed

const orderedAlerts = computed<MorningAlertDto[]>(() => {
  const focusId = morningDrawerFocusIdRef.value
  if (!focusId) return alerts.value
  const hit = alerts.value.find(a => a.id === focusId)
  if (!hit) return alerts.value
  return [hit, ...alerts.value.filter(a => a.id !== focusId)]
})

async function loadDrawerAlerts(silent = false): Promise<void> {
  if (!morningDrawerOpenRef.value) return
  loading.value = !silent
  try {
    const qs = buildQuery({
      date: morningDrawerDateRef.value || TODAY,
      status: drawerFilter.value
    })
    const { status, envelope } = await apiRequest<{
      summary: MorningSummaryDto
      alerts: MorningAlertDto[]
    }>(`/morning-alerts${qs}`, { silent: true })
    if (status === 200 && envelope.ok && envelope.data) {
      Object.assign(summary, envelope.data.summary)
      alerts.value = envelope.data.alerts || []
      for (const item of alerts.value) {
        if (noteInputs[item.id] === undefined) {
          noteInputs[item.id] = item.operator_note || ''
        }
      }
    }
  } finally {
    loading.value = false
  }
}

function setDrawerFilter(next: 'pending_call' | 'unread' | 'all'): void {
  drawerFilter.value = next
  void loadDrawerAlerts()
}

function togglePopupSnooze(): void {
  if (isSnoozed.value) {
    unsnoozeMorningAlertPopups()
    toast(
      bi('🔔 Đã bật lại thông báo popup cảnh báo sáng.', '🔔 朝アラートのポップアップ通知を再開しました。', '🔔 Morning alert popups resumed.'),
      'Info'
    )
  } else {
    snoozeMorningAlertPopups(30)
    toast(
      bi('🔕 Đã tạm ẩn popup cảnh báo sáng trong 30 phút (số đếm trên menu vẫn cập nhật).', '🔕 朝アラートのポップアップを30分間一時停止しました。', '🔕 Morning alert popups snoozed for 30 minutes.'),
      'Success'
    )
  }
}

async function markAllReadInDrawer(): Promise<void> {
  if (batchMarking.value) return
  batchMarking.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<{ marked_count: number }>('/morning-alerts/read-all', {
      method: 'POST',
      body: { date: morningDrawerDateRef.value || TODAY }
    })
    if (status === 200 && envelope.ok) {
      await loadDrawerAlerts(true)
    }
  } finally {
    batchMarking.value = false
  }
}

async function markSingleRead(al: MorningAlertDto): Promise<void> {
  if (al.is_read) return
  actingId.value = al.id
  try {
    markLocalSyncActivity()
    await apiRequest(`/morning-alerts/${encodeURIComponent(al.id)}/read`, { method: 'PATCH' })
    await loadDrawerAlerts(true)
  } finally {
    actingId.value = null
  }
}

function onCallDriver(al: MorningAlertDto): void {
  if (!al.is_read) void markSingleRead(al)
}

async function resolveAlert(
  al: MorningAlertDto,
  callStatus: 'CALLED_CONFIRMED' | 'NO_ANSWER_NEED_SUB'
): Promise<void> {
  actingId.value = al.id
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/morning-alerts/${encodeURIComponent(al.id)}/call-action`, {
      method: 'POST',
      body: {
        call_status: callStatus,
        operator_note: (noteInputs[al.id] || '').trim()
      }
    })
    if (status === 200 && envelope.ok) {
      await loadDrawerAlerts(true)
      toast(
        callStatus === 'CALLED_CONFIRMED'
          ? bi(`✅ Đã chốt: Tài xế ${al.driver_name} đang di chuyển.`, `✅ ${al.driver_name} の出発を確認しました。`, `✅ Verified: ${al.driver_name} is en route.`)
          : bi(`🔄 Đã chuyển chuyến #${al.booking_no} sang chờ xe thay thế BU.`, `🔄 #${al.booking_no} を代替車手配へ変更しました。`, `🔄 Flagged #${al.booking_no} for substitute BU.`),
        'Success'
      )
    }
  } finally {
    actingId.value = null
  }
}

watch(
  () => [morningDrawerOpenRef.value, morningDrawerFocusIdRef.value, morningDrawerDateRef.value],
  ([isOpen]) => {
    if (isOpen) {
      void loadDrawerAlerts()
    }
  }
)

onNoriRealtime(['morning_alerts', 'bookings'], () => {
  if (morningDrawerOpenRef.value) {
    void loadDrawerAlerts(true)
  }
})
</script>
