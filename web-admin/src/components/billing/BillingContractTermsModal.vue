<template>
  <Teleport to="body">
    <div
      v-if="open"
      class="nr-modal-backdrop"
      data-testid="dlg_contract_billing_terms"
      @click.self="emit('close')"
    >
      <div class="nr-modal !max-w-[760px]">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span>⚙️ {{ bi('Cấu hình Đơn giá & Quy tắc Tính tiền Hợp đồng', '契約単価・請求計算ルール設定', 'Contract Billing Rates & Cutoff Rules') }}</span>
          </div>
          <button type="button" class="nr-modal-close" @click="emit('close')">✕</button>
        </div>

        <div class="nr-modal-body">
          <div class="form-grid">
            <div class="field">
              <label>{{ bi('Số Hợp đồng / Số CCA', '契約番号 (CCA)', 'Contract / CCA No.') }}</label>
              <input v-model="form.cca_no" class="input" data-testid="inp_terms_cca">
            </div>
            <div class="field">
              <label>{{ bi('Lộ trình ghi trên Giấy YCTT', '請求書記載ルート', 'Schedule Label') }}</label>
              <input v-model="form.schedule_label" class="input">
            </div>

            <div class="field">
              <label>{{ bi('Ngày bắt đầu chốt kỳ (tháng trước)', '締め開始日 (前月)', 'Cutoff Start Day (Prev Month)') }}</label>
              <input v-model.number="form.cutoff_start_day" type="number" min="1" max="28" class="input">
            </div>
            <div class="field">
              <label>{{ bi('Ngày kết thúc chốt kỳ (tháng này)', '締め終了日 (当月)', 'Cutoff End Day (Billing Month)') }}</label>
              <input v-model.number="form.cutoff_end_day" type="number" min="1" max="31" class="input">
            </div>

            <div class="field">
              <label>{{ bi('Giá thuê cố định tháng (VND)', '月極基本料金 (VND)', 'Base Monthly Fee (VND)') }}</label>
              <input v-model.number="form.base_monthly_fee_vnd" type="number" min="0" step="100000" class="input" data-testid="inp_terms_base_fee">
            </div>
            <div class="field">
              <label>{{ bi('Định mức Km hợp đồng / tháng', '月間基本距離上限 (km)', 'Monthly Km Quota') }}</label>
              <input v-model.number="form.monthly_km_quota" type="number" min="0" class="input">
            </div>

            <div class="field">
              <label>{{ bi('Định mức tiêu hao nhiên liệu (L/100km)', '燃費基準 (L/100km)', 'Fuel Norm (L/100km)') }}</label>
              <input v-model.number="form.fuel_norm_l_per_100km" type="number" min="0" step="0.5" class="input">
            </div>
            <div class="field">
              <label>{{ bi('Đơn giá nhiên liệu trước thuế (VND/L)', '税抜燃料単価 (VND/L)', 'Fuel Price Ex-VAT (VND/L)') }}</label>
              <input v-model.number="form.fuel_price_ex_vat_vnd" type="number" min="0" class="input">
            </div>

            <div class="field">
              <label>{{ bi('Khung giờ chuẩn Ngày thường (Từ - Đến)', '平日標準時間', 'Weekday Standard Hours') }}</label>
              <div class="grid grid-cols-2 gap-2">
                <input v-model="form.weekday_start_time" class="input" placeholder="08:00">
                <input v-model="form.weekday_end_time" class="input" placeholder="20:00">
              </div>
            </div>
            <div class="field">
              <label>{{ bi('Khung giờ chuẩn CN & Lễ (Từ - Đến)', '日曜・祝日標準時間', 'Sun/Holiday Standard Hours') }}</label>
              <div class="grid grid-cols-2 gap-2">
                <input v-model="form.weekend_start_time" class="input" placeholder="08:00">
                <input v-model="form.weekend_end_time" class="input" placeholder="17:00">
              </div>
            </div>

            <div class="field">
              <label>{{ bi('Đơn giá Overtime / giờ (VND)', '残業単価 / 時間 (VND)', 'Overtime Hourly Rate (VND)') }}</label>
              <input v-model.number="form.overtime_hourly_rate_vnd" type="number" min="0" class="input">
            </div>
            <div class="field">
              <label>{{ bi('Đơn giá Vượt định mức Km (VND/km)', '超過距離単価 (VND/km)', 'Excess Km Rate (VND/km)') }}</label>
              <input v-model.number="form.excess_km_rate_vnd" type="number" min="0" class="input">
            </div>

            <div class="field">
              <label>{{ bi('Đơn giá Chủ nhật / ngày (VND)', '日曜運行単価 (VND/日)', 'Sunday Rate (VND/day)') }}</label>
              <input v-model.number="form.sunday_sub_day_rate_vnd" type="number" min="0" class="input">
            </div>
            <div class="field">
              <label>{{ bi('Đơn giá Ngày Lễ / ngày (VND)', '祝日運行単価 (VND/日)', 'National Holiday Rate (VND/day)') }}</label>
              <input v-model.number="form.national_holiday_rate_vnd" type="number" min="0" class="input">
            </div>

            <div class="field">
              <label>{{ bi('Đơn giá Lưu đêm công tác (VND/đêm)', '宿泊手当単価 (VND/泊)', 'Overnight Rate (VND/night)') }}</label>
              <input v-model.number="form.overnight_rate_vnd" type="number" min="0" class="input">
            </div>
            <div class="field">
              <label>{{ bi('Thuế suất VAT (%)', 'VAT税率 (%)', 'VAT Rate (%)') }}</label>
              <select v-model.number="form.vat_percent" class="input">
                <option :value="8">8% (Nghị định giảm thuế GTGT)</option>
                <option :value="10">10% (Thuế suất tiêu chuẩn)</option>
                <option :value="0">0% (Doanh nghiệp chế xuất / EPE)</option>
              </select>
            </div>

            <div class="field">
              <label>{{ bi('Kế toán trưởng ký tên', '会計責任者名', 'Chief Accountant Name') }}</label>
              <input v-model="form.chief_accountant_name" class="input">
            </div>
            <div class="field">
              <label>{{ bi('Người lập biểu ký tên', '作成担当者名', 'Author Name') }}</label>
              <input v-model="form.author_name" class="input">
            </div>
          </div>
        </div>

        <div class="nr-modal-foot">
          <button type="button" class="btn" @click="emit('close')">
            {{ bi('Hủy', 'キャンセル', 'Cancel') }}
          </button>
          <button
            type="button"
            class="btn btn-primary"
            :disabled="saving"
            data-testid="btn_save_contract_billing_terms"
            @click="emit('save', { ...form })"
          >
            💾 {{ bi('Lưu Điều khoản Tính tiền', '請求条件を保存', 'Save Billing Terms') }}
          </button>
        </div>
      </div>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
import { reactive, watch } from 'vue'
import { useNori } from '~/composables/useNori'
import type { ContractBillingTermsDto } from '~/types/billingReports'

const props = defineProps<{
  open: boolean
  terms: ContractBillingTermsDto | null
  saving?: boolean
}>()

const emit = defineEmits<{
  close: []
  save: [payload: Record<string, unknown>]
}>()

const { bi } = useNori()

const form = reactive({
  cca_no: '',
  schedule_label: 'Hà Nội - Hà Nội',
  cutoff_start_day: 24,
  cutoff_end_day: 23,
  base_monthly_fee_vnd: 34500000,
  monthly_km_quota: 2200,
  sunday_holiday_extra_km: 100,
  fuel_type: 'GASOLINE',
  fuel_norm_l_per_100km: 13,
  fuel_price_ex_vat_vnd: 20843,
  weekday_start_time: '08:00',
  weekday_end_time: '20:00',
  weekend_start_time: '08:00',
  weekend_end_time: '17:00',
  overtime_hourly_rate_vnd: 94000,
  excess_km_rate_vnd: 9400,
  sunday_sub_day_rate_vnd: 1470000,
  national_holiday_rate_vnd: 1920000,
  overnight_rate_vnd: 520000,
  vat_percent: 8,
  chief_accountant_name: 'N.P.Mai',
  author_name: 'N.D.Linh'
})

watch(
  () => props.terms,
  (t) => {
    if (!t) return
    Object.assign(form, {
      cca_no: t.cca_no,
      schedule_label: t.schedule_label,
      cutoff_start_day: t.cutoff_start_day,
      cutoff_end_day: t.cutoff_end_day,
      base_monthly_fee_vnd: t.base_monthly_fee_vnd,
      monthly_km_quota: t.monthly_km_quota,
      sunday_holiday_extra_km: t.sunday_holiday_extra_km,
      fuel_type: t.fuel_type,
      fuel_norm_l_per_100km: t.fuel_norm_l_per_100km,
      fuel_price_ex_vat_vnd: t.fuel_price_ex_vat_vnd,
      weekday_start_time: t.weekday_start_time,
      weekday_end_time: t.weekday_end_time,
      weekend_start_time: t.weekend_start_time,
      weekend_end_time: t.weekend_end_time,
      overtime_hourly_rate_vnd: t.overtime_hourly_rate_vnd,
      excess_km_rate_vnd: t.excess_km_rate_vnd,
      sunday_sub_day_rate_vnd: t.sunday_sub_day_rate_vnd,
      national_holiday_rate_vnd: t.national_holiday_rate_vnd,
      overnight_rate_vnd: t.overnight_rate_vnd,
      vat_percent: t.vat_percent,
      chief_accountant_name: t.chief_accountant_name,
      author_name: t.author_name
    })
  },
  { immediate: true }
)
</script>
