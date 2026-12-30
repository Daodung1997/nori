<template>
  <div
    v-if="open"
    class="nr-modal-backdrop"
    data-testid="dlg_overdue_reconcile"
    @click.self="!submitting && emit('close')"
  >
    <div class="nr-modal nr-modal-xl">
      <div class="nr-modal-head">
        <div class="nr-modal-title">
          <span class="nr-modal-icon !bg-amber-100 !text-amber-700">
            <ClockAlert class="w-5 h-5" />
          </span>
          <div class="min-w-0">
            <div>{{ bi('Xử lý Trạng thái Ca chạy Quá hạn Cuối ngày', '終了日超過・未完了運行便のステータス精算', 'End-of-Day Overdue & Unpicked Trip Reconciliation') }}</div>
            <div class="nr-modal-sub">
              {{ bi(
                'Quy chuẩn xử lý các xe hết ngày nhưng chưa bấm Hoàn thành hoặc chưa đón khách để đóng ca và quyết toán Km chính xác',
                '未完了便の完了確定（距離精算）・未乗車便のNo-Show取消・翌日への延長を処理します',
                'Close uncompleted onboard trips (with Km settlement), cancel unpicked No-Show bookings, or extend overnight trips'
              ) }}
            </div>
          </div>
        </div>
        <button type="button" class="nr-modal-close" aria-label="Close" :disabled="submitting" @click="emit('close')">
          <X class="w-4 h-4" />
        </button>
      </div>

      <div class="nr-modal-body space-y-3.5">
        <div class="grid grid-cols-1 md:grid-cols-2 gap-3 text-[12px]">
          <div class="p-3 rounded-xl bg-blue-50/80 border border-blue-200 text-slate-800">
            <div class="font-extrabold text-blue-900 mb-1">
              🔵 {{ bi('Trường hợp 1: Đã đón khách / Đang chạy nhưng hết ngày chưa bấm Hoàn thành', 'ケース1：乗車中・迎車中のまま日次未完了', 'Case 1: Boarded / In-Progress but Unclosed at EOD') }}
            </div>
            <div class="text-slate-600 leading-relaxed">
              {{ bi(
                '• Bấm «Chốt hoàn thành & Quyết toán Km» nếu tài xế đã trả khách nhưng quên thao tác trên App (hệ thống tự cộng Km vào Đối soát Km).\n• Bấm «Gia hạn sang ngày xem» nếu đoàn đi công tác kéo dài qua đêm.',
                '・運転手がアプリ完了押し忘れの場合は「完了確定・距離精算」を実行（走行距離精算へ自動反映）。\n・宿泊出張等で翌日継続の場合は「日付延長」を選択。',
                '• Choose "Force Complete & Settle Km" if driver finished but forgot to close in app.\n• Choose "Extend Date" if an overnight business trip continues today.'
              ) }}
            </div>
          </div>
          <div class="p-3 rounded-xl bg-amber-50/80 border border-amber-200 text-slate-800">
            <div class="font-extrabold text-amber-900 mb-1">
              ⚠️ {{ bi('Trường hợp 2: Hết ngày nhưng xe CHƯA đón khách (Trạng thái Chờ đón)', 'ケース2：未乗車（待機中）のまま終了日超過', 'Case 2: Day Ended Without Passenger Pickup (Waiting)') }}
            </div>
            <div class="text-slate-600 leading-relaxed">
              {{ bi(
                '• Bấm «Hủy (Chưa đón / No-Show)» nếu khách báo hủy phút chót hoặc không xuất hiện (giải phóng xe, không ghi Km ảo).\n• Hoặc nhập số Km thực tế và bấm «Chốt hoàn thành» nếu xe có chạy nhưng tài xế quên bấm cả 3 bước.',
                '・直前キャンセルや不現（No-Show）の場合は「未乗車取消」でクローズ（架空距離を防止）。\n・実運行済で全ステップ押し忘れの場合は実距離を入力して「完了確定」。',
                '• Choose "Cancel (No-Show)" if passenger never boarded (prevents phantom Km).\n• Or enter actual Km and "Force Complete" if trip ran offline.'
              ) }}
            </div>
          </div>
        </div>

        <NoriFormLoading :loading="loading" :submitting="submitting" :rows="4">
          <div v-if="!rows.length" class="p-8 text-center rounded-xl bg-emerald-50 border border-emerald-200 text-emerald-800 font-bold">
            ✅ {{ bi('Tất cả các chuyến xe từ ngày trước đã được đóng ca và đối soát đầy đủ!', '前日までの全運行便が完了・精算済みです！', 'All past-day trips have been cleanly closed and reconciled!') }}
          </div>

          <div v-else class="space-y-2.5">
            <div
              v-for="item in rows"
              :key="item.id"
              class="p-3.5 rounded-xl border flex flex-col lg:flex-row lg:items-center justify-between gap-3"
              :class="item.overdue_kind === 'UNFINISHED_ONBOARD' || item.overdue_kind === 'UNFINISHED_PICKUP' ? 'bg-blue-50/40 border-blue-200' : 'bg-amber-50/40 border-amber-200'"
            >
              <div class="min-w-0 space-y-1">
                <div class="flex flex-wrap items-center gap-1.5">
                  <span class="badge info">{{ item.bookingNo }}</span>
                  <span class="font-extrabold text-[13.5px] text-slate-900">{{ item.passenger }}</span>
                  <span class="badge" :class="item.overdue_kind === 'UNFINISHED_ONBOARD' || item.overdue_kind === 'UNFINISHED_PICKUP' ? 'warn' : 'danger'">
                    {{ item.overdue_kind === 'UNFINISHED_ONBOARD' ? bi('🔵 Đang chở khách chưa chốt', '🔵 乗車中・未完了', '🔵 Onboard Unclosed')
                      : item.overdue_kind === 'UNFINISHED_PICKUP' ? bi('🟣 Đang đón chưa chốt', '🟣 迎車中・未完了', '🟣 Pickup Unclosed')
                        : bi('⚠️ Hết ngày chưa đón khách', '⚠️ 未乗車のまま終了', '⚠️ Unpicked at EOD') }}
                  </span>
                </div>
                <div class="text-[12px] text-slate-700 font-medium">
                  📅 <b>{{ item.date }}</b> ({{ item.start }}–{{ item.end }}) · 🚘 <b>{{ item.plate_no || '—' }}</b> · 👤 {{ item.driver_name || '—' }}
                </div>
                <div class="text-[12px] text-slate-600">
                  📍 {{ tri(item, 'route') }}
                </div>
              </div>

              <div class="flex flex-wrap items-center gap-2 shrink-0">
                <div class="flex items-center gap-1 bg-white px-2 py-1 rounded-lg border border-slate-200">
                  <span class="text-[11px] font-bold text-slate-500">Km:</span>
                  <NoriNumberInput
                    v-model="kmInputs[item.id]"
                    allow-decimal
                    :max-decimals="1"
                    class="w-[74px] text-[12px] font-bold text-slate-900 focus:outline-none"
                  />
                </div>
                <button
                  type="button"
                  class="btn btn-sm btn-primary !min-w-[138px]"
                  :disabled="submitting"
                  @click="emit('quickResolve', { id: item.id, action: 'COMPLETE', km: kmInputs[item.id] ?? item.gps_service_km })"
                >
                  <CheckCircle2 class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Chốt hoàn thành', '完了確定', 'Complete') }}</span>
                </button>
                <button
                  type="button"
                  class="btn btn-sm btn-danger !min-w-[132px]"
                  :disabled="submitting"
                  @click="emit('quickResolve', { id: item.id, action: 'NO_SHOW_CANCEL' })"
                >
                  <XCircle class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Hủy (Chưa đón)', '未乗車取消', 'No-Show Cancel') }}</span>
                </button>
                <button
                  type="button"
                  class="btn btn-sm !min-w-[125px]"
                  :disabled="submitting"
                  @click="emit('quickResolve', { id: item.id, action: 'EXTEND_DATE' })"
                >
                  <CalendarClock class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi(`Gia hạn → ${targetDate}`, `${targetDate}へ延長`, `Extend → ${targetDate}`) }}</span>
                </button>
              </div>
            </div>
          </div>
        </NoriFormLoading>
      </div>

      <div class="nr-modal-foot">
        <button type="button" class="btn nr-btn-cancel" :disabled="submitting" @click="emit('close')">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
        </button>
        <button
          v-if="rows.length > 0"
          type="button"
          class="btn btn-primary nr-btn-submit"
          data-testid="btn_batch_reconcile_eod"
          :disabled="submitting"
          @click="emit('batchReconcile')"
        >
          <Loader2 v-if="submitting" class="w-4 h-4 animate-spin shrink-0" />
          <CheckCheck v-else class="w-4 h-4 shrink-0" />
          <span>{{ bi('⚡ Chốt ca cuối ngày thông minh tất cả', '⚡ 未完了便をスマート一括精算', '⚡ Smart Batch Reconcile All') }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { reactive, watch } from 'vue'
import { CalendarClock, CheckCheck, CheckCircle2, ClockAlert, Loader2, X, XCircle } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import { useNori } from '~/composables/useNori'
import type { BookingRowDto, QuickResolvePayload } from '~/types/dispatch'

const props = defineProps<{
  open: boolean
  loading: boolean
  submitting: boolean
  rows: BookingRowDto[]
  targetDate: string
}>()

const emit = defineEmits<{
  close: []
  quickResolve: [payload: QuickResolvePayload]
  batchReconcile: []
}>()

const { bi, tri } = useNori()
const kmInputs = reactive<Record<string, number>>({})

watch(
  () => props.rows,
  (list) => {
    for (const row of list) {
      kmInputs[row.id] = row.gps_service_km && row.gps_service_km > 0 ? row.gps_service_km : 0
    }
  },
  { immediate: true }
)
</script>
