<template>
  <div
    :id="`morning-alert-${alert.id}`"
    :data-testid="`card_morning_alert_${alert.id}`"
    class="rounded-xl border p-4 transition-all shadow-xs space-y-3"
    :class="[
      alertCardClass,
      focused ? 'ring-2 ring-blue-600 !border-blue-500' : ''
    ]"
  >
    <!-- Card Header Strip -->
    <div class="flex flex-wrap items-center justify-between gap-2 pb-2.5 border-b border-slate-200/80">
      <div class="flex flex-wrap items-center gap-2">
        <span
          v-if="!alert.is_read"
          class="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-rose-600 text-white text-[11.5px] font-extrabold animate-pulse"
        >
          🔴 {{ bi('THÔNG BÁO MỚI · CHƯA ĐỌC', '新着アラート・未読', 'NEW UNREAD ALERT') }}
        </span>
        <span
          v-else
          class="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-slate-100 text-slate-700 border border-slate-300 text-[11.5px] font-bold"
        >
          ✓ {{ bi(`Đã đọc lúc ${formatShortTs(alert.read_at)} (${alert.read_by_name || 'Operator'})`, `既読 ${formatShortTs(alert.read_at)}`, `Read ${formatShortTs(alert.read_at)}`) }}
        </span>

        <span
          class="badge"
          :class="alert.severity === 'CRITICAL' ? 'danger' : 'warn'"
        >
          {{ alert.severity === 'CRITICAL'
            ? bi('🚨 Khẩn cấp · Nguy cơ trễ giờ hẹn', '🚨 緊急・遅刻リスク高', '🚨 Critical · Late Risk')
            : bi('⚠️ Cảnh báo xe chưa di chuyển', '⚠️ 車両未移動', '⚠️ Vehicle Unmoved') }}
        </span>

        <span class="badge info">#{{ alert.booking_no }}</span>
        <span class="badge">{{ alert.branch }}</span>
      </div>

      <div class="flex flex-wrap items-center gap-2 text-[12px] font-bold">
        <span class="px-2.5 py-1 rounded-lg bg-amber-100/80 text-amber-950 border border-amber-300">
          ⏰ {{ bi(
            `Check 15p: từ ${alert.first_triggered_slot} → ${alert.last_check_slot} (${alert.check_count} lần)`,
            `15分監視: ${alert.first_triggered_slot} → ${alert.last_check_slot} (${alert.check_count}回)`,
            `15m Checks: ${alert.first_triggered_slot} → ${alert.last_check_slot} (${alert.check_count}x)`
          ) }}
        </span>
        <span class="px-2.5 py-1 rounded-lg bg-blue-600 text-white font-extrabold">
          🕐 {{ bi(`Giờ hẹn đầu tiên: ${alert.pickup_time}`, `初回迎車時刻: ${alert.pickup_time}`, `First Pickup: ${alert.pickup_time}`) }}
        </span>
      </div>
    </div>

    <!-- 3-Column Operational Detail Grid -->
    <div class="grid grid-cols-1 lg:grid-cols-3 gap-3">
      <!-- Column 1: Driver, Check-in Status & Phone -->
      <div class="p-3 rounded-xl bg-white border border-slate-200 space-y-2">
        <div class="text-[11px] font-extrabold uppercase tracking-wide text-slate-500">
          1. {{ bi('Lái xe & Trạng thái Check-in App', '担当運転手・アプリ出勤状況', 'Assigned Driver & App Check-In') }}
        </div>
        <div class="flex flex-wrap items-center justify-between gap-2">
          <div class="font-extrabold text-[15px] text-slate-900">
            👤 {{ alert.driver_name || bi('Chưa gán tài xế', '未割当', 'Unassigned') }}
          </div>
          <span class="badge info">🚘 {{ alert.plate_no }}</span>
        </div>

        <div>
          <span
            v-if="!alert.driver_checked_in"
            class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-rose-100 text-rose-800 border border-rose-300 text-[12px] font-extrabold"
          >
            🚨 {{ bi('CHƯA CHECK-IN TRÊN APP TÀI XẾ', 'アプリ未チェックイン', 'NOT CHECKED IN ON APP') }}
          </span>
          <span
            v-else
            class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-emerald-100 text-emerald-800 border border-emerald-300 text-[12px] font-bold"
          >
            ✅ {{ bi(`Đã Check-in lúc ${alert.driver_checkin_time}`, `${alert.driver_checkin_time} チェックイン済`, `Checked in at ${alert.driver_checkin_time}`) }}
          </span>
        </div>

        <div class="pt-1 flex items-center justify-between gap-2">
          <div class="text-[13.5px] font-extrabold text-blue-800">
            📞 {{ alert.driver_phone || '—' }}
          </div>
          <button
            v-if="alert.driver_phone"
            type="button"
            class="btn btn-sm !h-7 !text-[11.5px]"
            @click="emit('copyPhone', alert.driver_phone)"
          >
            <Copy class="w-3.5 h-3.5 shrink-0" />
            <span>{{ bi('Copy SĐT', '番号コピー', 'Copy') }}</span>
          </button>
        </div>
      </div>

      <!-- Column 2: Nearest / First Appointment Info -->
      <div class="p-3 rounded-xl bg-white border border-slate-200 space-y-1.5">
        <div class="text-[11px] font-extrabold uppercase tracking-wide text-slate-500">
          2. {{ bi('Điểm hẹn đầu tiên cần đón', '最初の迎車地点・乗客', 'First Appointment & Passenger') }}
        </div>
        <div class="font-bold text-[13.5px] text-slate-900">
          🧑‍💼 {{ alert.passenger_name }}
          <span v-if="alert.customer_name" class="text-[12px] font-semibold text-slate-500">· {{ alert.customer_name }}</span>
        </div>
        <div class="text-[12.5px] text-slate-700 leading-snug">
          📍 <b>{{ bi('Điểm hẹn:', '迎車場所:', 'Pickup:') }}</b> {{ alert.pickup_address }}
        </div>
        <div class="pt-1">
          <a
            :href="buildDirectionsUrl(alert)"
            target="_blank"
            rel="noopener noreferrer"
            class="inline-flex items-center gap-1 text-[12px] font-bold text-blue-700 hover:underline"
          >
            🗺️ {{ bi('Mở lộ trình từ vị trí xe tới điểm hẹn ↗', '車両位置から迎車地点へのルートを見る ↗', 'Open route from vehicle to pickup ↗') }}
          </a>
        </div>
      </div>

      <!-- Column 3: 00:00 Baseline vs 05:00+ 15-Min Check Comparison -->
      <div class="p-3 rounded-xl bg-rose-50/70 border border-rose-200 space-y-1.5">
        <div class="text-[11px] font-extrabold uppercase tracking-wide text-rose-800">
          3. {{ bi('Đối chiếu Quét 00:00 vs Kiểm tra 15 phút', '0:00計測値 vs 現在の距離・到着時間', '00:00 Baseline vs Latest 15m Check') }}
        </div>
        <div class="grid grid-cols-2 gap-2 text-[12px]">
          <div class="p-2 rounded-lg bg-white border border-slate-200">
            <div class="text-[10.5px] font-bold text-slate-500">🕛 {{ bi('Lúc 00:00', '0:00 時点', 'At 00:00') }}</div>
            <div class="font-extrabold text-[14px] text-slate-900">
              {{ alert.baseline_distance_km }} km · {{ alert.baseline_eta_minutes }} {{ bi('phút', '分', 'min') }}
            </div>
          </div>
          <div class="p-2 rounded-lg bg-white border border-rose-300">
            <div class="text-[10.5px] font-bold text-rose-700">⏰ {{ bi(`Lúc ${alert.last_check_slot}`, `${alert.last_check_slot} 時点`, `At ${alert.last_check_slot}`) }}</div>
            <div class="font-extrabold text-[14px] text-rose-700">
              {{ alert.current_distance_km }} km · {{ alert.current_eta_minutes }} {{ bi('phút', '分', 'min') }}
            </div>
          </div>
        </div>
        <div class="text-[11.5px] text-slate-700 truncate" :title="alert.current_vehicle_address">
          🚘 {{ bi('Vị trí xe hiện tại:', '現在位置:', 'Vehicle GPS:') }} <b>{{ alert.current_vehicle_address }}</b>
        </div>
        <div class="text-[11.5px] font-extrabold text-rose-700">
          ⚠️ {{ bi(
            'Thời gian từ vị trí xe đến điểm đến đầu tiên CHƯA THAY ĐỔI!',
            '車両位置から最初の迎車地点までの所要時間が変化していません！',
            'Driving time from vehicle to first pickup has NOT changed!'
          ) }}
        </div>
      </div>
    </div>

    <!-- Operator Workflow Footer: 1. Mark Read -> 2. Call Driver -> 3. Confirm Outcome -->
    <div class="pt-2 border-t border-slate-200/80 flex flex-col xl:flex-row xl:items-center justify-between gap-2.5">
      <div class="flex-1 flex flex-col sm:flex-row sm:items-center gap-2">
        <span
          v-if="alert.call_status === 'CALLED_CONFIRMED' || alert.call_status === 'CALLED'"
          class="badge ok !h-7 !px-3 !text-[12px]"
        >
          ✅ {{ alert.call_status === 'CALLED'
            ? bi('Tài xế đã xuất phát trên App · Tự động đóng cảnh báo', '運転手アプリ出発検知 · 自動クローズ済', 'Driver started trip in App · Auto-closed')
            : bi(`Đã gọi xác nhận lúc ${formatShortTs(alert.called_at)} · TX đang di chuyển`, `架電確認済 (${formatShortTs(alert.called_at)}) · 出発確認`, `Called (${formatShortTs(alert.called_at)}) · Driver En Route`) }}
        </span>
        <span
          v-else-if="alert.call_status === 'NO_ANSWER_NEED_SUB'"
          class="badge danger !h-7 !px-3 !text-[12px]"
        >
          🔄 {{ bi(`Không nghe máy (${formatShortTs(alert.called_at)}) · Đã chuyển chờ xe BU`, `応答なし (${formatShortTs(alert.called_at)}) · 代替車手配へ`, `No Answer (${formatShortTs(alert.called_at)}) · Flagged Need BU`) }}
        </span>
        <input
          v-model="noteModel"
          type="text"
          class="input !h-9 flex-1 min-w-[210px] !text-[12.5px]"
          :placeholder="bi('Ghi chú của Operator khi gọi kiểm tra lái xe...', '架電確認メモ（例：起床確認、5分後に出発など）...', 'Operator call verification note...')"
        >
      </div>

      <div class="flex flex-wrap items-center gap-2 shrink-0">
        <button
          v-if="!alert.is_read"
          type="button"
          class="btn btn-sm !h-9 !px-3 !bg-white !border-slate-300"
          :data-testid="`btn_mark_read_${alert.id}`"
          :disabled="acting"
          @click="emit('markRead', alert)"
        >
          <Eye class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('1. Đánh dấu Đã đọc', '1. 既読にする', '1. Mark Read') }}</span>
        </button>

        <a
          v-if="alert.driver_phone"
          :href="`tel:${cleanPhone(alert.driver_phone)}`"
          class="btn btn-sm btn-primary !h-9 !px-3.5"
          :data-testid="`btn_call_driver_${alert.id}`"
          @click="emit('callDriver', alert)"
        >
          <PhoneCall class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi(`Gọi điện cho Lái xe (${alert.driver_phone})`, `運転手へ電話 (${alert.driver_phone})`, `Call Driver (${alert.driver_phone})`) }}</span>
        </a>

        <button
          type="button"
          class="btn btn-sm btn-teal !h-9 !px-3"
          :data-testid="`btn_confirm_called_${alert.id}`"
          :disabled="acting"
          @click="emit('submitOutcome', alert, 'CALLED_CONFIRMED')"
        >
          <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Đã gọi · TX đang đi', '電話済・出発確認', 'Called · Driver Moving') }}</span>
        </button>

        <button
          type="button"
          class="btn btn-sm btn-warn !h-9 !px-3"
          :data-testid="`btn_need_sub_${alert.id}`"
          :disabled="acting"
          @click="emit('submitOutcome', alert, 'NO_ANSWER_NEED_SUB')"
        >
          <RefreshCw class="w-3.5 h-3.5 shrink-0" />
          <span>{{ bi('Không nghe máy · Đổi xe BU', '応答なし・代替車手配', 'No Answer · Need BU') }}</span>
        </button>

        <NuxtLink
          :to="{ path: '/dispatch', query: { date: alert.alert_date } }"
          class="btn btn-sm !h-9 !px-3 !bg-white !border-slate-300 !no-underline"
          :data-testid="`lnk_morning_to_dispatch_${alert.id}`"
        >
          <span>📅 {{ bi('Bảng Điều phối', '配車表へ', 'Dispatch Board') }}</span>
        </NuxtLink>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { CheckCircle2, Copy, Eye, PhoneCall, RefreshCw } from 'lucide-vue-next'
import {
  buildDirectionsUrl,
  cleanPhone,
  formatShortTs,
  type MorningAlertDto
} from '~/composables/useMorningAlertTriage'
import { useNori } from '~/composables/useNori'

const props = defineProps<{
  alert: MorningAlertDto
  focused: boolean
  acting: boolean
}>()

const noteModel = defineModel<string>('note', { default: '' })

const emit = defineEmits<{
  markRead: [alert: MorningAlertDto]
  callDriver: [alert: MorningAlertDto]
  submitOutcome: [alert: MorningAlertDto, callStatus: 'CALLED_CONFIRMED' | 'NO_ANSWER_NEED_SUB']
  copyPhone: [phone: string]
}>()

const { bi } = useNori()

const alertCardClass = computed(() => {
  if (props.alert.call_status === 'CALLED_CONFIRMED') {
    return 'bg-emerald-50/40 border-emerald-300'
  }
  if (props.alert.call_status === 'NO_ANSWER_NEED_SUB') {
    return 'bg-amber-50/50 border-amber-300'
  }
  if (!props.alert.is_read) {
    return 'bg-rose-50/65 border-rose-400 ring-1 ring-rose-200'
  }
  return 'bg-white border-amber-300'
})
</script>
