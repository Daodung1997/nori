<template>
  <div class="mt-3 pt-2.5 border-t border-slate-100" data-testid="box_disp_weekday_presets">
    <div class="flex items-center justify-between gap-2 flex-wrap mb-1.5">
      <label class="req text-[12px] font-bold text-slate-700">{{ bi('Các ngày chạy trong dải lịch (Tạo nhanh theo Thứ như Hợp đồng)', '運行曜日（契約と同様の一括スケジュール作成）', 'Operating Weekdays (Fast Batch Schedule Like Contract)') }}</label>
      <div class="flex gap-1 flex-wrap">
        <button
          type="button"
          class="nr-field-tag border transition-colors"
          :class="isPresetActive(['mon', 'tue', 'wed', 'thu', 'fri']) ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
          data-testid="btn_disp_wd_mon_fri"
          @click="emit('applyPreset', ['mon', 'tue', 'wed', 'thu', 'fri'])"
        >
          {{ bi('T2 – T6', '月〜金', 'Mon – Fri') }}
        </button>
        <button
          type="button"
          class="nr-field-tag border transition-colors"
          :class="isPresetActive(['mon', 'tue', 'wed', 'thu', 'fri', 'sat']) ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
          data-testid="btn_disp_wd_mon_sat"
          @click="emit('applyPreset', ['mon', 'tue', 'wed', 'thu', 'fri', 'sat'])"
        >
          {{ bi('T2 – T7', '月〜土', 'Mon – Sat') }}
        </button>
        <button
          type="button"
          class="nr-field-tag border transition-colors"
          :class="isPresetActive(['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']) ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
          data-testid="btn_disp_wd_all"
          @click="emit('applyPreset', ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'])"
        >
          {{ bi('Cả tuần', '毎日', 'All Week') }}
        </button>
        <button
          type="button"
          class="nr-field-tag border border-teal-300 bg-teal-50 text-teal-800 hover:bg-teal-100"
          data-testid="btn_disp_wd_eom_combo"
          @click="emit('applyEndOfMonth')"
        >
          📅 {{ bi('Đến cuối tháng', '月末まで適用', 'To End of Month') }}
        </button>
      </div>
    </div>

    <div class="flex items-center justify-between gap-2 flex-wrap p-2.5 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-lg" data-testid="grp_disp_weekdays">
      <div class="flex gap-1.5 flex-wrap items-center">
        <label
          v-for="wd in WEEKDAYS_META"
          :key="wd.key"
          class="inline-flex items-center gap-1 px-2.5 py-1 border rounded-full cursor-pointer text-xs font-bold transition-colors"
          :class="weekdays.includes(wd.key)
            ? (wd.key === 'sun' ? 'border-red-300 bg-red-50 text-red-700' : 'border-blue-300 bg-blue-50/70 text-slate-900')
            : 'border-[#CBD5E1] bg-white text-slate-500'"
        >
          <input
            type="checkbox"
            :checked="weekdays.includes(wd.key)"
            :value="wd.key"
            class="accent-[var(--nr-primary)]"
            @change="toggleWeekday(wd.key)"
          >
          <span>{{ bi(wd.vi, wd.ja, wd.en) }}</span>
        </label>
      </div>

      <label class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full border border-rose-200 bg-rose-50/80 text-[#9F1239] text-[11.5px] font-extrabold cursor-pointer">
        <input
          type="checkbox"
          :checked="skipVnHolidays"
          data-testid="chk_disp_skip_holidays"
          class="accent-[#BE123C]"
          @change="emit('update:skipVnHolidays', !skipVnHolidays)"
        >
        <span>🇻🇳 {{ bi('Trừ ngày nghỉ lễ VN', 'ベトナム祝日を除外', 'Skip VN Holidays') }}</span>
      </label>
    </div>

    <div v-if="errorMsg" class="field-error">{{ errorMsg }}</div>
    <div
      v-else-if="matchedDates.length > 0"
      data-testid="lbl_disp_batch_preview"
      class="mt-1.5 rounded-lg border border-[#99F6E4] bg-[#F0FDFA] px-3 py-1.5 text-[11.5px] text-[#0F766E] font-semibold flex flex-wrap items-center justify-between gap-1"
    >
      <span>
        📅 {{ matchedDates.length === 1
          ? bi(`Tạo 1 lịch điều phối ngày ${matchedDates[0]}`, `${matchedDates[0]} の1件を作成`, `Creates 1 schedule on ${matchedDates[0]}`)
          : bi(
            `Sẽ tạo tự động ${matchedDates.length} ô lịch theo ngày (${matchedDates[0]} → ${matchedDates[matchedDates.length - 1]}) · Mỗi ô ngày trên Lưới 30 ngày có thể sửa hoặc xóa (🗑️) độc lập`,
            `対象曜日の ${matchedDates.length} 日分 (${matchedDates[0]}〜${matchedDates[matchedDates.length - 1]}) を個別作成 · 30日表から日単位で編集・削除可`,
            `Auto-creates ${matchedDates.length} daily schedule cells (${matchedDates[0]} → ${matchedDates[matchedDates.length - 1]}) · Each cell can be edited or deleted independently`
          )
        }}
      </span>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useNori, WEEKDAYS_META } from '~/composables/useNori'

const props = defineProps<{
  weekdays: string[]
  skipVnHolidays: boolean
  matchedDates: string[]
  errorMsg: string
}>()

const emit = defineEmits<{
  'update:weekdays': [days: string[]]
  'update:skipVnHolidays': [skip: boolean]
  applyPreset: [days: string[]]
  applyEndOfMonth: []
}>()

const { bi } = useNori()

function isPresetActive(preset: string[]): boolean {
  if (props.weekdays.length !== preset.length) return false
  return preset.every(k => props.weekdays.includes(k))
}

function toggleWeekday(key: string): void {
  const next = props.weekdays.includes(key)
    ? props.weekdays.filter(k => k !== key)
    : [...props.weekdays, key]
  emit('update:weekdays', next)
}
</script>
