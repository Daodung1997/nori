<template>
  <div class="space-y-3.5">
    <!-- 1. Km Quotas, Overtime Window & Billing Rates (Exact 3x4 Aligned Matrix) -->
    <div class="rounded-xl border border-blue-200/90 bg-slate-50/90 p-3.5 space-y-3" data-testid="sec_contract_billing_rules">
      <div class="flex flex-wrap items-center justify-between gap-2 border-b border-slate-200 pb-2">
        <div class="font-extrabold text-[13.2px] text-[#1E3A8A]">
          🧾 {{ bi(
            'Định mức Km, Quy tắc Overtime & Đơn giá Thanh toán (Áp dụng cho Giấy YCTT)',
            '距離枠・残業計算・請求精算ルール（ROP請求書へ自動連携）',
            'Km Quotas, Overtime Window & Billing Rates (ROP Statements)'
          ) }}
        </div>
        <span class="badge info text-[11px]">
          ⏱️ OT: {{ fixedStart }}–{{ fixedEnd }} · {{ (form.overtimeHourlyRate || 0).toLocaleString() }} ₫/h
        </span>
      </div>

      <div class="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 gap-x-3.5 gap-y-3">
        <!-- Row 1: Daily Km | Monthly Km | Excess Km Rate -->
        <slot name="daily-km-field" />

        <div class="field">
          <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
            <label class="truncate">{{ bi('Định mức Km/tháng', '月間距離上限 (km)', 'Monthly Km Quota') }}</label>
            <button
              type="button"
              class="nr-field-tag border border-blue-200 bg-blue-50 text-blue-700 hover:bg-blue-100"
              @click="emit('syncMonthlyFromDaily')"
            >
              ={{ limitKm }}×{{ standardWorkingDays }}d
            </button>
          </div>
          <input
            v-model.number="form.monthlyLimitKm"
            type="number"
            min="1"
            class="input font-bold !bg-white"
            data-testid="inp_monthly_limit_km"
            @input="emit('monthlyKmEdited')"
          >
        </div>

        <slot name="over-rate-field" />

        <!-- Row 2: Base Monthly Fee | Overtime Rate | VAT -->
        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Giá thuê cố định / tháng (₫)', '月極基本料金 (VND)', 'Base Monthly Fee (VND)') }}
          </label>
          <input
            v-model.number="form.baseMonthlyFee"
            type="number"
            min="0"
            step="100000"
            class="input font-bold !bg-white"
            data-testid="inp_base_monthly_fee"
          >
        </div>

        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Đơn giá Overtime (₫/giờ)', '残業単価 (VND/時間)', 'Overtime Rate (VND/hr)') }}
          </label>
          <input
            v-model.number="form.overtimeHourlyRate"
            type="number"
            min="0"
            step="1000"
            class="input font-bold !bg-white"
            data-testid="inp_overtime_hourly_rate"
          >
        </div>

        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Thuế suất VAT (%)', 'VAT税率 (%)', 'VAT Rate (%)') }}
          </label>
          <select v-model.number="form.vatPercent" class="input !bg-white" data-testid="sel_contract_vat">
            <option :value="8">8%</option>
            <option :value="10">10%</option>
            <option :value="0">0% (EPE)</option>
          </select>
        </div>

        <!-- Row 3: CCA No | Cutoff Start->End | Sunday/Holiday Hours -->
        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Số HĐ / Số CCA (Giấy YCTT)', '契約番号 / CCA番号', 'Contract / CCA No.') }}
          </label>
          <input
            v-model="form.ccaNo"
            class="input font-mono !bg-white"
            data-testid="inp_contract_cca_no"
            :placeholder="bi('VD: M30-25', '例: M30-25', 'e.g. M30-25')"
            maxlength="40"
          >
        </div>

        <div class="field">
          <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
            <label class="truncate">{{ bi('Kỳ chốt (Từ→Đến)', '締め日 (開始→終了)', 'Cutoff (From→To)') }}</label>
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
            <input v-model.number="form.cutoffStartDay" type="number" min="1" max="28" class="input !bg-white" data-testid="inp_cutoff_start_day">
            <input v-model.number="form.cutoffEndDay" type="number" min="1" max="31" class="input !bg-white" data-testid="inp_cutoff_end_day">
          </div>
        </div>

        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Giờ chuẩn CN & Lễ (Từ – Đến)', '日曜・祝日の標準時間', 'Sun & Holiday Hours') }}
          </label>
          <div class="grid grid-cols-2 gap-2">
            <input v-model="form.weekendStart" class="input font-mono !bg-white" placeholder="08:00" data-testid="inp_weekend_start">
            <input v-model="form.weekendEnd" class="input font-mono !bg-white" placeholder="17:00" data-testid="inp_weekend_end">
          </div>
        </div>

        <!-- Row 4: Sunday Surcharge | National Holiday Surcharge | Overnight Surcharge -->
        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Phụ phí Chủ nhật / Bù (₫)', '日曜運行単価 (VND/日)', 'Sunday / Sub Rate (VND)') }}
          </label>
          <input v-model.number="form.sundayRate" type="number" min="0" step="10000" class="input !bg-white">
        </div>

        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Phụ phí Ngày Lễ QG (₫)', '祝日運行単価 (VND/日)', 'National Holiday Rate') }}
          </label>
          <input v-model.number="form.nationalHolidayRate" type="number" min="0" step="10000" class="input !bg-white">
        </div>

        <div class="field">
          <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Phụ phí Lưu đêm (₫/đêm)', '宿泊手当単価 (VND/泊)', 'Overnight Rate (VND)') }}
          </label>
          <input v-model.number="form.overnightRate" type="number" min="0" step="10000" class="input !bg-white">
        </div>
      </div>
    </div>

    <!-- 2. Tier 2 Contract Fuel Norm, Pricing Mode & Effective-Month History (Same 3-Col Track!) -->
    <div class="rounded-xl border border-amber-300/90 bg-amber-50/40 p-3.5 space-y-3" data-testid="sec_contract_fuel_terms">
      <div class="flex flex-wrap items-center justify-between gap-2 border-b border-amber-200/80 pb-2">
        <div class="font-extrabold text-[13.2px] text-amber-950">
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

      <div class="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 gap-x-3.5 gap-y-3">
        <!-- Row 1: Norm (Col 1) | Effective Month (Col 2) | Pricing Mechanism (Col 3) — 1:1 Aligned with 3 Columns Above -->
        <div class="field">
          <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
            <label class="req truncate">{{ bi('Norm HĐ (L/100km)', '契約燃費 (L/100km)', 'Norm (L/100km)') }}</label>
            <button
              v-if="pairedVehicleSuggestedNorm > 0"
              type="button"
              class="nr-field-tag border border-amber-300 bg-white text-amber-900 hover:bg-amber-100"
              data-testid="btn_apply_vehicle_suggested_norm"
              @click="applySuggestedNorm"
            >
              {{ bi(`Gợi ý: ${pairedVehicleSuggestedNorm}L`, `参考: ${pairedVehicleSuggestedNorm}L`, `Sug: ${pairedVehicleSuggestedNorm}L`) }}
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
          <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Hiệu lực từ (YYYY-MM)', '適用開始月 (YYYY-MM)', 'Effective Month') }}
          </label>
          <NoriMonthPicker
            v-model="form.effectiveFromMonth"
            test-id="inp_contract_fuel_effective_month"
          />
        </div>

        <div class="field sm:col-span-2 md:col-span-1">
          <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">
            {{ bi('Cơ chế giá Xăng/Dầu', '燃料単価の適用方式', 'Fuel Price Mode') }}
          </label>
          <select
            v-model="form.fuelPriceMode"
            class="input font-semibold !bg-white"
            data-testid="sel_contract_fuel_price_mode"
          >
            <option value="MONTHLY_TABLE">
              {{ bi(
                `📅 Bảng giá tháng (${latestMonthlyPrice.billing_month}: Xăng ${latestMonthlyPrice.gasoline_price_ex_vat_vnd.toLocaleString()} · Dầu ${latestMonthlyPrice.diesel_price_ex_vat_vnd.toLocaleString()} ₫/L)`,
                `📅 月次単価テーブル（${latestMonthlyPrice.billing_month}: ガソリン ${latestMonthlyPrice.gasoline_price_ex_vat_vnd.toLocaleString()}・軽油 ${latestMonthlyPrice.diesel_price_ex_vat_vnd.toLocaleString()} ₫/L）`,
                `📅 Auto Monthly Table (${latestMonthlyPrice.billing_month}: Gas ${latestMonthlyPrice.gasoline_price_ex_vat_vnd.toLocaleString()} / Diesel ${latestMonthlyPrice.diesel_price_ex_vat_vnd.toLocaleString()})`
              ) }}
            </option>
            <option value="CONTRACT_FIXED">
              {{ bi(
                '📌 Cố định đơn giá riêng trên Hợp đồng / Phụ lục này',
                '📌 この契約・覚書で合意した固定燃料単価を適用',
                '📌 Fixed Contract-Specific Fuel Unit Price'
              ) }}
            </option>
          </select>
        </div>

        <template v-if="form.fuelPriceMode === 'CONTRACT_FIXED'">
          <div class="field">
            <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">
              {{ bi('Đơn giá trước VAT (₫/L)', '契約固定 税抜単価 (₫/L)', 'Fixed Price Ex-VAT') }}
            </label>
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

          <div class="field sm:col-span-2">
            <label class="!h-[22px] !min-h-[22px] flex items-center truncate">
              {{ bi('Quy đổi nhanh từ Giá bán lẻ gồm VAT', '税込価格から税抜へ逆算', 'Quick Strip-VAT from Retail Price') }}
            </label>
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

        <div class="field sm:col-span-2 md:col-span-3">
          <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
            <label class="truncate">{{ bi('Ghi chú điều khoản nhiên liệu / Phụ lục gia hạn HĐ', '燃料条件メモ・契約更新覚書備考', 'Fuel Clause / Renewal Addendum Note') }}</label>
            <span class="hidden lg:inline text-[11px] text-amber-900/80 font-medium truncate">
              🔒 {{ bi(
                'Đổi «Hiệu lực từ» khi gia hạn sẽ giữ nguyên 100% số liệu các kỳ tháng cũ.',
                '新「適用開始月」を指定すると過去請求月は変更されません。',
                'Setting a new Effective Month preserves all prior billing periods 100%.'
              ) }}
            </span>
          </div>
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

      <!-- Saved Effective-Month Revision Timeline -->
      <div
        v-if="revisions.length > 0"
        class="pt-2 border-t border-amber-200/80 space-y-1.5"
        data-testid="sec_contract_fuel_revisions"
      >
        <div class="text-[11.8px] font-bold text-slate-800">
          📜 {{ bi(
            `Lịch sử các mốc hiệu lực Norm & Giá nhiên liệu (${revisions.length} mốc):`,
            `燃費基準・単価発効履歴 (${revisions.length}件):`,
            `Saved Fuel Norm & Pricing Revisions (${revisions.length}):`
          ) }}
        </div>
        <div class="overflow-x-auto max-h-[126px] overflow-y-auto bg-white rounded-lg border border-slate-300">
          <table class="w-full border-collapse text-[11.8px]" data-testid="tbl_contract_fuel_revisions">
            <thead class="sticky top-0 z-10">
              <tr class="bg-slate-50 text-slate-700 border-b border-slate-200">
                <th class="px-2.5 py-1 text-left font-semibold w-[105px]">
                  {{ bi('Hiệu lực từ', '適用開始月', 'Effective From') }}
                </th>
                <th class="px-2.5 py-1 text-center font-semibold w-[110px]">
                  Norm (L/100km)
                </th>
                <th class="px-2.5 py-1 text-left font-semibold">
                  {{ bi('Cơ chế giá nhiên liệu', '単価適用方式', 'Fuel Price Mode') }}
                </th>
                <th class="px-2.5 py-1 text-left font-semibold">
                  {{ bi('Ghi chú phụ lục', '備考', 'Note') }}
                </th>
                <th class="px-2.5 py-1 text-right font-semibold w-[120px]">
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
                <td class="px-2.5 py-1 font-mono font-bold text-slate-900">
                  {{ rev.effective_month }}
                </td>
                <td class="px-2.5 py-1 text-center tabular-nums font-bold">
                  {{ rev.fuel_norm_l_per_100km }} L/100km
                </td>
                <td class="px-2.5 py-1">
                  <span v-if="rev.fuel_price_mode === 'CONTRACT_FIXED'">
                    📌 {{ bi('Cố định HĐ:', '契約固定:', 'Fixed:') }}
                    <b>{{ (rev.fixed_fuel_price_ex_vat_vnd || 0).toLocaleString() }} ₫/L</b>
                  </span>
                  <span v-else>
                    📅 {{ bi('Theo Bảng giá tháng', '月次単価テーブル', 'Monthly Price Table') }}
                  </span>
                </td>
                <td class="px-2.5 py-1 text-slate-600">
                  {{ rev.note || '—' }}
                </td>
                <td class="px-2.5 py-1 text-right whitespace-nowrap">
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
