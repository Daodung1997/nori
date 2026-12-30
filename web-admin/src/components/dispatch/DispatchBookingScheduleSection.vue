<template>
  <section class="nr-disp-sec" data-testid="sec_disp_schedule">
    <div class="nr-disp-sec-head">
      <div class="nr-disp-sec-title">
        <span class="nr-disp-sec-step">2</span>
        <span>{{ bi('Thời gian Chạy & Khung giờ Đón – Trả', '運行日程・時間帯', 'Schedule Dates & Time Window') }}</span>
      </div>
      <div v-if="!editId" class="flex items-center gap-1 flex-wrap">
        <button
          type="button"
          class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100"
          data-testid="btn_disp_preset_today"
          @click="emit('quickStartDate', TODAY)"
        >
          {{ bi('Hôm nay', '今日', 'Today') }}
        </button>
        <button
          type="button"
          class="nr-field-tag border transition-colors"
          :class="form.endDate === form.date ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
          data-testid="btn_disp_preset_1day"
          @click="emit('quickEndRange', 'single')"
        >
          {{ bi('1 ngày', '当日のみ', '1 Day') }}
        </button>
        <button
          type="button"
          class="nr-field-tag border transition-colors"
          :class="form.endDate === endOfWeekIso(form.date) && form.endDate !== form.date ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
          data-testid="btn_disp_preset_eow"
          @click="emit('quickEndRange', 'week')"
        >
          {{ bi('Hết tuần', '今週末まで', 'End of Week') }}
        </button>
        <button
          type="button"
          class="nr-field-tag border transition-colors"
          :class="form.endDate === endOfMonthIso(form.date) && form.endDate !== form.date ? 'border-blue-400 bg-blue-50 text-blue-700' : 'border-slate-300 bg-white text-slate-700 hover:bg-slate-100'"
          data-testid="btn_disp_preset_eom"
          @click="emit('quickEndRange', 'month')"
        >
          {{ bi('Đến cuối tháng', '月末まで', 'End of Month') }}
        </button>
      </div>
    </div>

    <div class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3.5">
      <div class="field">
        <label class="nr-disp-label req">{{ bi('Ngày bắt đầu', '開始日', 'Start Date') }}</label>
        <NoriDatePicker
          v-model="form.date"
          :disabled="Boolean(editId && seriesScope !== 'SINGLE')"
          :invalid="Boolean(err('date'))"
          test-id="inp_disp_start_date"
          @input="emit('windowChange', 'date')"
          @blur="touch('date')"
        />
        <div v-if="err('date')" class="field-error">{{ err('date') }}</div>
      </div>
      <div class="field">
        <label class="nr-disp-label req">{{ bi('Ngày kết thúc', '終了日', 'End Date') }}</label>
        <NoriDatePicker
          v-model="form.endDate"
          :disabled="Boolean(editId && seriesScope !== 'SINGLE')"
          :invalid="Boolean(err('endDate'))"
          test-id="inp_disp_end_date"
          @input="emit('windowChange', 'endDate')"
          @blur="touch('endDate')"
        />
        <div v-if="err('endDate')" class="field-error">{{ err('endDate') }}</div>
      </div>
      <div class="field">
        <label class="nr-disp-label req">{{ bi('Giờ đón', '開始時刻', 'Pickup Time') }}</label>
        <NoriTimePicker
          v-model="form.start"
          :invalid="Boolean(err('start'))"
          test-id="inp_disp_start_time"
          @input="emit('windowChange', 'start')"
          @blur="touch('start')"
        />
        <div v-if="err('start')" class="field-error">{{ err('start') }}</div>
      </div>
      <div class="field">
        <label class="nr-disp-label req">{{ bi('Giờ kết thúc', '終了時刻', 'End Time') }}</label>
        <NoriTimePicker
          v-model="form.end"
          :invalid="Boolean(err('end'))"
          test-id="inp_disp_end_time"
          @input="emit('windowChange', 'end')"
          @blur="touch('end')"
        />
        <div v-if="err('end')" class="field-error">{{ err('end') }}</div>
      </div>
    </div>

    <!-- Contract-Style Quick Operating Weekdays & End-of-Month Schedule Generator (Create Mode) -->
    <DispatchWeekdayPresetSection
      v-if="!editId"
      :weekdays="form.weekdays"
      :skip-vn-holidays="form.skipVnHolidays"
      :matched-dates="matchedTargetDates"
      :error-msg="err('weekdays')"
      @update:weekdays="form.weekdays = $event; emit('weekdayFilterChange')"
      @update:skip-vn-holidays="form.skipVnHolidays = $event; emit('weekdayFilterChange')"
      @apply-preset="emit('applyWeekdayPreset', $event)"
      @apply-end-of-month="emit('applyEndOfMonth')"
    />
  </section>
</template>

<script setup lang="ts">
import DispatchWeekdayPresetSection from '~/components/dispatch/DispatchWeekdayPresetSection.vue'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'
import { useNori } from '~/composables/useNori'
import { endOfMonthIso, endOfWeekIso } from '~/lib/dispatchSchedulePresets'
import type {
  DispatchBookingFormModel,
  DispValidationField,
  SeriesEditScope
} from '~/lib/dispatchSeriesHelpers'

defineProps<{
  form: DispatchBookingFormModel
  editId: string | null
  seriesScope: SeriesEditScope
  matchedTargetDates: string[]
  err: (field: DispValidationField) => string
  touch: (field: DispValidationField) => void
}>()

const emit = defineEmits<{
  windowChange: [field: 'date' | 'endDate' | 'start' | 'end']
  quickStartDate: [iso: string]
  quickEndRange: [mode: 'single' | 'week' | 'month']
  weekdayFilterChange: []
  applyWeekdayPreset: [days: string[]]
  applyEndOfMonth: []
}>()

const { TODAY, bi } = useNori()
</script>
