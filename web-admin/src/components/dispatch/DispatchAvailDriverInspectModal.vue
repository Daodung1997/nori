<template>
  <div
    v-if="inspectedDrv"
    class="nr-modal-backdrop"
    data-testid="dlg_avail_driver_phone"
    @click.self="emit('close')"
  >
    <div class="nr-modal max-w-[540px]">
      <div class="nr-modal-head">
        <div class="nr-modal-title">
          <span class="nr-modal-icon !bg-blue-100 !text-blue-700">
            <CarFront class="w-5 h-5" />
          </span>
          <div class="min-w-0">
            <div>{{ bi('Thông tin Liên hệ & Vị trí GPS Lái xe trống', '空き運転手の連絡先・GPS位置・出勤状況', 'Available Driver Phone, GPS & Check-In') }}</div>
            <div class="nr-modal-sub">
              {{ inspectedDrv.driver.name }} · {{ inspectedDrv.driver.driver_id }} ({{ inspectedDrv.driver.branch }})
            </div>
          </div>
        </div>
        <button type="button" class="nr-modal-close" aria-label="Close" @click="emit('close')">
          <X class="w-4 h-4" />
        </button>
      </div>

      <div class="nr-modal-body space-y-3">
        <div class="p-3.5 rounded-xl bg-blue-50 border border-blue-300 flex flex-wrap items-center justify-between gap-2.5">
          <div>
            <div class="text-[11px] font-extrabold uppercase tracking-wide text-blue-700">
              {{ bi('Số điện thoại nhân viên lái xe', '運転手社員の電話番号', 'Employee Phone Number') }}
            </div>
            <div class="text-[20px] font-extrabold text-blue-950 tracking-tight" data-testid="lbl_inspected_driver_phone">
              📞 {{ inspectedDrv.driver.phone || '—' }}
            </div>
          </div>
          <div class="flex items-center gap-2">
            <a
              v-if="inspectedDrv.driver.phone"
              :href="`tel:${cleanTel(inspectedDrv.driver.phone)}`"
              class="btn btn-sm btn-primary !h-9 !px-3.5"
              data-testid="btn_call_inspected_driver"
            >
              📞 {{ bi('Gọi ngay', '電話する', 'Call Now') }}
            </a>
            <button
              v-if="inspectedDrv.driver.phone"
              type="button"
              class="btn btn-sm !h-9 !px-3 !bg-white"
              @click="emit('copyPhone', inspectedDrv.driver.phone)"
            >
              📋 {{ bi('Copy SĐT', 'コピー', 'Copy') }}
            </button>
          </div>
        </div>

        <div class="grid grid-cols-1 sm:grid-cols-2 gap-2.5 text-[12.5px]">
          <div class="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
            <div class="text-[11px] font-bold text-slate-500">{{ bi('Trạng thái Check-in App', 'アプリ出勤状況', 'App Check-In Status') }}</div>
            <div v-if="inspectedDrv.driver.checked_in" class="font-extrabold text-emerald-700">
              ✅ {{ bi(`Đã Check-in lúc ${inspectedDrv.driver.checkin_time}`, `${inspectedDrv.driver.checkin_time} チェックイン済`, `Checked in at ${inspectedDrv.driver.checkin_time}`) }}
            </div>
            <div v-else class="font-extrabold text-rose-600">
              🚨 {{ bi('Chưa Check-in hôm nay', '本日未チェックイン', 'Not Checked In Today') }}
            </div>
            <div class="text-[11.5px] text-slate-600">
              {{ bi('Bằng lái:', '免許:', 'License:') }} <b>{{ inspectedDrv.driver.license_class }}</b>
              · {{ (inspectedDrv.driver.langs || []).join(', ') }}
            </div>
          </div>

          <div class="p-3 rounded-xl bg-slate-50 border border-slate-200 space-y-1">
            <div class="text-[11px] font-bold text-slate-500">{{ bi('Xe gắn kèm & Ngày chọn', '担当車両・選択日', 'Paired Vehicle & Selected Date') }}</div>
            <div class="font-extrabold text-slate-900">
              🚘 {{ inspectedDrv.driver.default_plate || bi('Chưa gán xe', '車両未割当', 'Unassigned') }}
            </div>
            <div class="text-[11.5px] text-slate-600">
              📅 {{ inspectedDrv.selectedDate }} ·
              <b :class="inspectedDrv.cell?.is_free !== false ? 'text-emerald-700' : 'text-amber-700'">
                {{ inspectedDrv.cell?.is_free !== false ? bi('Đang trống lịch', '空き可能', 'Available') : bi('Đã có lịch chạy', '予定あり', 'Has Schedule') }}
              </b>
            </div>
            <div
              v-if="inspectedDrv.cell?.busy_slots && inspectedDrv.cell.busy_slots.length"
              class="text-[11px] text-slate-600 pt-0.5"
            >
              {{ bi('Khung bận:', '既存予定:', 'Busy slots:') }} {{ inspectedDrv.cell.busy_slots.join(', ') }}
            </div>
          </div>
        </div>

        <div class="p-3 rounded-xl bg-white border border-slate-200 space-y-1 text-[12.5px]">
          <div class="text-[11px] font-bold text-slate-500">{{ bi('Vị trí GPS hiện tại của Lái xe / Xe', '現在のGPS位置情報', 'Live GPS Location') }}</div>
          <div class="font-semibold text-slate-900">📍 {{ inspectedDrv.driver.gps_address }}</div>
          <div class="flex flex-wrap items-center justify-between gap-2 text-[11.5px] text-slate-500">
            <span>GPS: {{ inspectedDrv.driver.gps_lat.toFixed(5) }}, {{ inspectedDrv.driver.gps_lng.toFixed(5) }}</span>
            <a
              :href="`https://www.google.com/maps?q=${inspectedDrv.driver.gps_lat},${inspectedDrv.driver.gps_lng}`"
              target="_blank"
              rel="noopener noreferrer"
              class="font-bold text-blue-700 hover:underline"
            >
              🗺️ {{ bi('Xem trên Google Maps ↗', 'Googleマップで見る ↗', 'Open in Google Maps ↗') }}
            </a>
          </div>
        </div>
      </div>

      <div class="nr-modal-foot">
        <button type="button" class="btn nr-btn-cancel" @click="emit('close')">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
        </button>
        <button
          v-if="inspectedDrv.cell?.is_free !== false"
          type="button"
          class="btn btn-primary nr-btn-submit"
          data-testid="btn_dispatch_inspected_driver"
          @click="emit('dispatch')"
        >
          <CalendarPlus class="w-4 h-4 shrink-0" />
          <span>{{ bi(`＋ Điều phối lái xe ngày ${inspectedDrv.selectedDate}`, `＋ ${inspectedDrv.selectedDate} にこの運転手で配車`, `＋ Dispatch on ${inspectedDrv.selectedDate}`) }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { CalendarPlus, CarFront, X } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import {
  cleanTel,
  type AvailDriverCellDto,
  type AvailDriverRowDto
} from '~/types/dispatch'

export interface InspectedAvailDriverState {
  driver: AvailDriverRowDto
  cell: AvailDriverCellDto | null
  selectedDate: string
}

defineProps<{
  inspectedDrv: InspectedAvailDriverState | null
}>()

const emit = defineEmits<{
  close: []
  dispatch: []
  copyPhone: [phone: string]
}>()

const { bi } = useNori()
</script>
