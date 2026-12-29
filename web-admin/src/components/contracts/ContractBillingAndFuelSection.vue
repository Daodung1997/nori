<template>
  <div class="field full space-y-3.5">
    <!-- 1. Overtime Window, Monthly Km Quota & Billing Rates -->
    <div class="rounded-xl border border-blue-200/90 bg-slate-50/90 p-3.5 space-y-3" data-testid="sec_contract_billing_rules">
      <div class="flex flex-wrap items-center justify-between gap-2 border-b border-slate-200 pb-2">
        <div class="font-extrabold text-[13.5px] text-[#1E3A8A]">
          🧾 {{ bi(
            'Quy tắc Tính Overtime, Định mức Km Tháng & Đơn giá Thanh toán (Áp dụng cho Giấy YCTT)',
            '残業計算・月間距離枠・請求精算ルール（ROP請求書へ自動連携）',
            'Overtime Window, Monthly Km Quota & Billing Rates (Auto-applied to ROP Statements)'
          ) }}
        </div>
        <span class="badge info text-[11px]">
          ⏱️ OT: {{ fixedStart }}–{{ fixedEnd }} · {{ (form.overtimeHourlyRate || 0).toLocaleString() }} ₫/h
        </span>
      </div>

      <div class="form-grid">
        <div class="field">
          <div class="field-head">
            <label>{{ bi('Định mức Km / tháng (Tính bảng kê & NL)', '月間基本距離上限 (km)', 'Monthly Km Quota (ROP & Fuel)') }}</label>
            <button
              type="button"
              class="nr-field-tag border border-blue-200 bg-blue-50 text-blue-700 hover:bg-blue-100"
              @click="emit('syncMonthlyFromDaily')"
            >
              = {{ limitKm }} × {{ standardWorkingDays }}d
            </button>
          </div>
          <input
            v-model.number="form.monthlyLimitKm"
            type="number"
            min="1"
            class="input font-bold"
            data-testid="inp_monthly_limit_km"
            @input="emit('monthlyKmEdited')"
          >
        </div>

        <div class="field">
          <label>{{ bi('Giá thuê xe cố định / tháng (₫)', '月極基本料金 (VND)', 'Base Monthly Rental Fee (VND)') }}</label>
          <input
            v-model.number="form.baseMonthlyFee"
            type="number"
            min="0"
            step="100000"
            class="input font-bold"
            data-testid="inp_base_monthly_fee"
          >
        </div>

        <div class="field">
          <label>{{ bi('Đơn giá Overtime ngoài giờ cố định (₫/giờ)', '残業単価 (VND/時間)', 'Overtime Hourly Rate (VND/hr)') }}</label>
          <input
            v-model.number="form.overtimeHourlyRate"
            type="number"
            min="0"
            step="1000"
            class="input font-bold"
            data-testid="inp_overtime_hourly_rate"
          >
        </div>

        <div class="field">
          <label>{{ bi('Số Hợp đồng / Số CCA trên Giấy YCTT', '契約番号 / CCA番号', 'Contract / CCA No. on Payment Request') }}</label>
          <input
            v-model="form.ccaNo"
            class="input font-mono"
            data-testid="inp_contract_cca_no"
            :placeholder="bi('VD: M30-25', '例: M30-25', 'e.g. M30-25')"
            maxlength="40"
          >
        </div>

        <div class="field">
          <div class="field-head">
            <label>{{ bi('Kỳ chốt bảng kê tháng (Từ → Đến ngày)', '月次締め期間 (開始日 → 終了日)', 'Monthly Cutoff Period (Start → End Day)') }}</label>
            <div class="flex items-center gap-1 shrink-0">
              <button
                type="button"
                class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100"
                @click="form.cutoffStartDay = 1; form.cutoffEndDay = 31"
              >
                01→31
              </button>
              <button
                type="button"
                class="nr-field-tag border border-blue-200 bg-blue-50 text-blue-800 hover:bg-blue-100"
                @click="form.cutoffStartDay = 24; form.cutoffEndDay = 23"
              >
                24→23
              </button>
            </div>
          </div>
          <div class="grid grid-cols-2 gap-2">
            <input v-model.number="form.cutoffStartDay" type="number" min="1" max="28" class="input" data-testid="inp_cutoff_start_day">
            <input v-model.number="form.cutoffEndDay" type="number" min="1" max="31" class="input" data-testid="inp_cutoff_end_day">
          </div>
        </div>

        <div class="field">
          <label>{{ bi('Khung giờ chuẩn Chủ nhật & Ngày lễ (Từ – Đến)', '日曜・祝日の標準時間', 'Sunday & Holiday Standard Hours') }}</label>
          <div class="grid grid-cols-2 gap-2">
            <input v-model="form.weekendStart" class="input font-mono" placeholder="08:00" data-testid="inp_weekend_start">
            <input v-model="form.weekendEnd" class="input font-mono" placeholder="17:00" data-testid="inp_weekend_end">
          </div>
        </div>

        <div class="field">
          <label>{{ bi('Phụ phí chạy Chủ nhật / Chạy bù (₫/ngày)', '日曜運行単価 (VND/日)', 'Sunday / Sub Day Rate (VND/day)') }}</label>
          <input v-model.number="form.sundayRate" type="number" min="0" step="10000" class="input">
        </div>

        <div class="field">
          <label>{{ bi('Phụ phí chạy Ngày Lễ Quốc gia (₫/ngày)', '祝日運行単価 (VND/日)', 'National Holiday Rate (VND/day)') }}</label>
          <input v-model.number="form.nationalHolidayRate" type="number" min="0" step="10000" class="input">
        </div>

        <div class="field">
          <label>{{ bi('Phụ phí Lưu đêm công tác (₫/đêm)', '宿泊手当単価 (VND/泊)', 'Overnight Allowance (VND/night)') }}</label>
          <input v-model.number="form.overnightRate" type="number" min="0" step="10000" class="input">
        </div>

        <div class="field">
          <label>{{ bi('Thuế suất VAT (%)', 'VAT税率 (%)', 'VAT Rate (%)') }}</label>
          <select v-model.number="form.vatPercent" class="input" data-testid="sel_contract_vat">
            <option :value="8">8%</option>
            <option :value="10">10%</option>
            <option :value="0">0% (EPE)</option>
          </select>
        </div>
      </div>
    </div>

    <!-- 2. Tier 2 Contract Fuel Norm, Pricing Mode & Effective-Month Revision History -->
    <div class="rounded-xl border border-amber-300/90 bg-amber-50/40 p-3.5 space-y-3" data-testid="sec_contract_fuel_terms">
      <div class="flex flex-wrap items-center justify-between gap-2 border-b border-amber-200/80 pb-2">
        <div class="font-extrabold text-[13.5px] text-amber-950">
          ⛽ {{ bi(
            'Định mức Tiêu hao Cam kết trên Hợp đồng (Norm) & Cơ chế Áp giá Nhiên liệu theo Kỳ',
            '契約燃費基準 (Norm L/100km)・燃料単価適用方式・発効月履歴',
            'Contract Committed Fuel Norm, Pricing Mechanism & Effective-Month History'
          ) }}
        </div>
        <span class="badge warn text-[11px]" data-testid="bdg_contract_paired_vehicle_fuel">
          {{ pairedVehicleFuelType === 'DIESEL' ? '🛢️ Dầu DO' : '⛽ Xăng' }}
          <template v-if="pairedVehiclePlate">
            · 🚘 {{ pairedVehiclePlate }}
          </template>
          · Norm HĐ: {{ form.fuelNorm }} L/100km
        </span>
      </div>

      <div class="form-grid">
        <div class="field">
          <div class="field-head">
            <label class="req">{{ bi('Định mức tiêu hao HĐ — Norm (L / 100km)', '契約燃費基準 Norm (L / 100km)', 'Committed Contract Norm (L / 100km)') }}</label>
            <button
              v-if="pairedVehicleSuggestedNorm > 0"
              type="button"
              class="nr-field-tag border border-amber-300 bg-white text-amber-900 hover:bg-amber-100"
              data-testid="btn_apply_vehicle_suggested_norm"
              @click="applySuggestedNorm"
            >
              {{ bi(`Gợi ý xe: ${pairedVehicleSuggestedNorm}L`, `車両参考: ${pairedVehicleSuggestedNorm}L`, `Suggested: ${pairedVehicleSuggestedNorm}L`) }}
            </button>
          </div>
          <input
            v-model.number="form.fuelNorm"
            type="number"
            min="1"
            max="60"
            step="0.5"
            class="input font-bold !bg-white"
            data-testid="inp_contract_fuel_norm"
            @input="emit('fuelNormEdited')"
          >
        </div>

        <div class="field">
          <label class="req">{{ bi('Tháng bắt đầu áp dụng mốc Norm / Giá này (YYYY-MM)', 'この条件の適用開始月 (YYYY-MM)', 'Effective From Billing Month (YYYY-MM)') }}</label>
          <NoriMonthPicker
            v-model="form.effectiveFromMonth"
            test-id="inp_contract_fuel_effective_month"
          />
        </div>

        <div class="field full">
          <label class="req">{{ bi('Cơ chế áp Đơn giá Xăng/Dầu trên Giấy Yêu cầu Thanh toán', '請求書における燃料単価の適用方式', 'Fuel Unit Price Mechanism on Request of Payment') }}</label>
          <select
            v-model="form.fuelPriceMode"
            class="input font-semibold !bg-white"
            data-testid="sel_contract_fuel_price_mode"
          >
            <option value="MONTHLY_TABLE">
              {{ bi(
                `📅 Tự động theo Bảng giá Xăng/Dầu từng tháng (Chuẩn HĐ B2B — Kỳ ${latestMonthlyPrice.billing_month}: Xăng ${latestMonthlyPrice.gasoline_price_ex_vat_vnd.toLocaleString()} ₫/L · Dầu ${latestMonthlyPrice.diesel_price_ex_vat_vnd.toLocaleString()} ₫/L)`,
                `📅 月次燃料単価テーブルから自動適用（標準B2B契約 — ${latestMonthlyPrice.billing_month}: ガソリン ${latestMonthlyPrice.gasoline_price_ex_vat_vnd.toLocaleString()} ₫/L・軽油 ${latestMonthlyPrice.diesel_price_ex_vat_vnd.toLocaleString()} ₫/L）`,
                `📅 Auto from Monthly Fuel Price Table (Standard B2B — ${latestMonthlyPrice.billing_month}: Gas ${latestMonthlyPrice.gasoline_price_ex_vat_vnd.toLocaleString()} / Diesel ${latestMonthlyPrice.diesel_price_ex_vat_vnd.toLocaleString()} VND/L)`
              ) }}
            </option>
            <option value="CONTRACT_FIXED">
              {{ bi(
                '📌 Cố định 1 đơn giá nhiên liệu riêng thỏa thuận trên Hợp đồng / Phụ lục này',
                '📌 この契約・覚書で合意した固定燃料単価を適用',
                '📌 Fixed Contract-Specific Fuel Unit Price (Locked per Contract Addendum)'
              ) }}
            </option>
          </select>
        </div>

        <template v-if="form.fuelPriceMode === 'CONTRACT_FIXED'">
          <div class="field">
            <label class="req">{{ bi('Đơn giá nhiên liệu cố định trước VAT (VND / Lít)', '契約固定 税抜燃料単価 (VND / L)', 'Fixed Contract Fuel Price Ex-VAT (VND / L)') }}</label>
            <input
              v-model.number="form.fixedFuelPriceExVat"
              type="number"
              min="1"
              step="1"
              class="input font-bold !bg-white"
              data-testid="inp_contract_fixed_fuel_price"
              placeholder="VD: 20843"
            >
          </div>

          <div class="field">
            <label>{{ bi('Quy đổi nhanh từ Giá bán lẻ gồm VAT', '税込価格から税抜へ逆算', 'Quick Strip-VAT from Retail Price') }}</label>
            <div class="flex items-center gap-1.5">
              <input
                v-model.number="retailHelper"
                type="number"
                min="0"
                step="10"
                class="input flex-1 !bg-white"
                data-testid="inp_contract_retail_fuel_helper"
                :placeholder="bi('Giá bán lẻ (VD: 22510)', '税込単価 (例: 22510)', 'Retail price (e.g. 22510)')"
              >
              <button
                type="button"
                class="btn btn-sm !h-[38px] shrink-0"
                data-testid="btn_contract_strip_vat_8"
                :disabled="!retailHelper"
                @click="stripFixedVat(8)"
              >
                ÷1.08
              </button>
              <button
                type="button"
                class="btn btn-sm !h-[38px] shrink-0"
                data-testid="btn_contract_strip_vat_10"
                :disabled="!retailHelper"
                @click="stripFixedVat(10)"
              >
                ÷1.10
              </button>
            </div>
          </div>
        </template>

        <div class="field full">
          <label>{{ bi('Ghi chú điều khoản nhiên liệu / Phụ lục gia hạn HĐ', '燃料条件メモ・契約更新覚書備考', 'Fuel Clause / Renewal Addendum Note') }}</label>
          <input
            v-model="form.fuelTermsNote"
            class="input !bg-white"
            data-testid="inp_contract_fuel_terms_note"
            :placeholder="bi(
              'VD: Chốt theo giá Petrolimex Vùng 1 ngày 23 hàng tháng chia VAT 8%; Phụ lục 01/2027 điều chỉnh Norm...',
              '例: 毎月23日時点のPetrolimex第1地域小売価格（税抜8%）を適用...',
              'e.g. Indexed to Petrolimex Zone 1 retail price on the 23rd ex-VAT 8%; Addendum 2027...'
            )"
            maxlength="240"
          >
        </div>
      </div>

      <div class="text-[11.5px] text-amber-950/85 leading-relaxed">
        🔒 {{ bi(
          'Bảo toàn lịch sử các tháng cũ: Khi gia hạn hợp đồng năm mới hoặc ký phụ lục thay đổi Norm, chỉ cần chọn «Tháng bắt đầu áp dụng» mới (VD: 2027-01). Toàn bộ Giấy Yêu cầu Thanh toán các tháng trước đó (VD: 2026-12) được giữ nguyên 100% không bị nhảy lại số.',
          '過去請求月の完全保護: 契約更新等でNormを変更する際、「適用開始月」（例: 2027-01）を指定して保存すると、それ以前の月（例: 2026-12）の請求書金額は一切変更されません。',
          'Historical Period Safety: When renewing or amending Norm, set the new "Effective From Month" (e.g. 2027-01). All prior closed billing months (e.g. 2026-12) remain 100% untouched.'
        ) }}
      </div>

      <!-- Saved Effective-Month Revision Timeline -->
      <div
        v-if="revisions.length > 0"
        class="pt-2 border-t border-amber-200/80 space-y-1.5"
        data-testid="sec_contract_fuel_revisions"
      >
        <div class="text-[12px] font-bold text-slate-800">
          📜 {{ bi(
            `Lịch sử các mốc hiệu lực Norm & Giá nhiên liệu của Hợp đồng (${revisions.length} mốc):`,
            `この契約の燃費基準・単価発効履歴 (${revisions.length}件):`,
            `Saved Fuel Norm & Pricing Effective-Month Revisions (${revisions.length}):`
          ) }}
        </div>
        <div class="overflow-x-auto bg-white rounded-lg border border-slate-300">
          <table class="w-full border-collapse text-[12px]" data-testid="tbl_contract_fuel_revisions">
            <thead>
              <tr class="bg-slate-50 text-slate-700 border-b border-slate-200">
                <th class="px-2.5 py-1.5 text-left font-semibold w-[115px]">
                  {{ bi('Hiệu lực từ', '適用開始月', 'Effective From') }}
                </th>
                <th class="px-2.5 py-1.5 text-center font-semibold w-[115px]">
                  Norm (L/100km)
                </th>
                <th class="px-2.5 py-1.5 text-left font-semibold">
                  {{ bi('Cơ chế giá nhiên liệu', '単価適用方式', 'Fuel Price Mode') }}
                </th>
                <th class="px-2.5 py-1.5 text-left font-semibold">
                  {{ bi('Ghi chú phụ lục', '備考', 'Note') }}
                </th>
                <th class="px-2.5 py-1.5 text-right font-semibold w-[125px]">
                  {{ bi('Thao tác', '操作', 'Actions') }}
                </th>
              </tr>
            </thead>
            <tbody>
              <tr
                v-for="rev in revisions"
                :key="rev.id || rev.effective_month"
                class="border-b last:border-b-0 border-slate-200"
                :class="form.effectiveFromMonth === rev.effective_month ? 'bg-amber-50/70 font-semibold' : ''"
                :data-testid="`row_contract_fuel_rev_${rev.effective_month}`"
              >
                <td class="px-2.5 py-1.5 font-mono font-bold text-slate-900">
                  {{ rev.effective_month }}
                </td>
                <td class="px-2.5 py-1.5 text-center tabular-nums font-bold">
                  {{ rev.fuel_norm_l_per_100km }} L/100km
                </td>
                <td class="px-2.5 py-1.5">
                  <span v-if="rev.fuel_price_mode === 'CONTRACT_FIXED'">
                    📌 {{ bi('Cố định HĐ:', '契約固定:', 'Fixed:') }}
                    <b>{{ (rev.fixed_fuel_price_ex_vat_vnd || 0).toLocaleString() }} ₫/L</b>
                  </span>
                  <span v-else>
                    📅 {{ bi('Theo Bảng giá tháng', '月次単価テーブル', 'Monthly Price Table') }}
                  </span>
                </td>
                <td class="px-2.5 py-1.5 text-slate-600">
                  {{ rev.note || '—' }}
                </td>
                <td class="px-2.5 py-1.5 text-right whitespace-nowrap">
                  <button
                    type="button"
                    class="text-[11.5px] font-semibold text-blue-700 underline cursor-pointer mr-2"
                    :data-testid="`btn_load_fuel_rev_${rev.effective_month}`"
                    @click="loadRevisionIntoForm(rev)"
                  >
                    {{ bi('Sửa mốc này', '編集', 'Load') }}
                  </button>
                  <button
                    v-if="revisions.length > 1"
                    type="button"
                    class="text-[11.5px] font-semibold text-rose-700 underline cursor-pointer"
                    :data-testid="`btn_del_fuel_rev_${rev.effective_month}`"
                    @click="emit('deleteRevision', rev.effective_month)"
                  >
                    {{ bi('Xóa', '削除', 'Delete') }}
                  </button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { ref } from 'vue'
import NoriMonthPicker from '~/components/nori/NoriMonthPicker.vue'
import { useNori } from '~/composables/useNori'
import type { ContractFuelPriceMode, ContractFuelRevisionDto } from '~/types/billingReports'

export interface ContractBillingFuelFormSlice {
  monthlyLimitKm: number
  baseMonthlyFee: number
  overtimeHourlyRate: number
  ccaNo: string
  cutoffStartDay: number
  cutoffEndDay: number
  weekendStart: string
  weekendEnd: string
  sundayRate: number
  nationalHolidayRate: number
  overnightRate: number
  vatPercent: number
  fuelNorm: number
  fuelPriceMode: ContractFuelPriceMode
  fixedFuelPriceExVat: number
  fuelTermsNote: string
  effectiveFromMonth: string
}

export interface LatestMonthlyFuelSnapshot {
  billing_month: string
  gasoline_price_ex_vat_vnd: number
  diesel_price_ex_vat_vnd: number
}

const props = defineProps<{
  form: ContractBillingFuelFormSlice
  fixedStart: string
  fixedEnd: string
  limitKm: number
  standardWorkingDays: number
  pairedVehiclePlate: string
  pairedVehicleFuelType: 'GASOLINE' | 'DIESEL' | string
  pairedVehicleSuggestedNorm: number
  latestMonthlyPrice: LatestMonthlyFuelSnapshot
  revisions: ContractFuelRevisionDto[]
}>()

const emit = defineEmits<{
  syncMonthlyFromDaily: []
  monthlyKmEdited: []
  fuelNormEdited: []
  deleteRevision: [effectiveMonth: string]
}>()

const { bi } = useNori()
const retailHelper = ref<number>(0)

function applySuggestedNorm(): void {
  if (props.pairedVehicleSuggestedNorm > 0) {
    props.form.fuelNorm = props.pairedVehicleSuggestedNorm
    emit('fuelNormEdited')
  }
}

function stripFixedVat(vatPct: number): void {
  const r = Number(retailHelper.value) || 0
  if (r > 0) {
    props.form.fixedFuelPriceExVat = Math.round(r / (1 + vatPct / 100))
  }
}

function loadRevisionIntoForm(rev: ContractFuelRevisionDto): void {
  props.form.effectiveFromMonth = rev.effective_month
  props.form.fuelNorm = rev.fuel_norm_l_per_100km
  props.form.fuelPriceMode = rev.fuel_price_mode === 'CONTRACT_FIXED' ? 'CONTRACT_FIXED' : 'MONTHLY_TABLE'
  props.form.fixedFuelPriceExVat = rev.fixed_fuel_price_ex_vat_vnd || 0
  props.form.fuelTermsNote = rev.note || ''
  emit('fuelNormEdited')
}
</script>
