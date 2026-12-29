<template>
  <div
    v-if="open"
    class="nr-modal-backdrop"
    data-testid="dlg_monthly_fuel_prices"
    @click.self="!saving && close()"
  >
    <div class="nr-modal nr-modal-lg">
      <div class="nr-modal-head">
        <div class="nr-modal-title">
          <span class="nr-modal-icon !bg-slate-900 !text-white">
            <Fuel class="w-5 h-5" />
          </span>
          <div class="min-w-0">
            <div class="text-slate-900">
              {{ bi('Bảng giá Xăng / Dầu trước thuế theo Kỳ tháng', '月次燃料単価テーブル（税抜ガソリン・軽油）', 'Monthly Ex-VAT Fuel Price Table') }}
            </div>
            <div class="nr-modal-sub">
              {{ bi(
                'Chốt 1 lần mỗi tháng cho toàn bộ Hợp đồng — Giữ nguyên 100% lịch sử Giấy Yêu cầu Thanh toán các tháng cũ',
                '月ごとに一括設定 — 過去月の請求書（Request of Payment）の金額履歴は100%保持されます',
                'Set once per month for all contracts — 100% preserves historical closed billing months'
              ) }}
            </div>
          </div>
        </div>
        <button
          type="button"
          class="nr-modal-close"
          aria-label="Close"
          :disabled="saving"
          @click="close"
        >
          <X class="w-4 h-4" />
        </button>
      </div>

      <div class="nr-modal-body space-y-4">
        <!-- Upsert Form for Target Month -->
        <div class="rounded-lg border border-slate-300 bg-slate-50/75 p-3.5 space-y-3">
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-slate-200 pb-2">
            <div class="font-bold text-[13px] text-slate-900">
              {{ bi(
                `Cập nhật / Chốt Đơn giá Nhiên liệu Kỳ ${form.billingMonth}`,
                `対象月 ${form.billingMonth} の税抜燃料単価を設定`,
                `Set Ex-VAT Fuel Unit Prices for ${form.billingMonth}`
              ) }}
            </div>
            <span class="text-[11.5px] font-mono text-slate-600">
              ⛽ {{ (form.gasolineExVat || 0).toLocaleString() }} VND/L · 🛢️ {{ (form.dieselExVat || 0).toLocaleString() }} VND/L
            </span>
          </div>

          <div class="form-grid">
            <div class="field">
              <label class="req">{{ bi('Kỳ báo cáo áp dụng (YYYY-MM)', '対象請求月 (YYYY-MM)', 'Billing Month (YYYY-MM)') }}</label>
              <NoriMonthPicker
                v-model="form.billingMonth"
                test-id="inp_mfp_month"
                @update:model-value="onSelectMonth"
              />
            </div>

            <div class="field">
              <label>{{ bi('Thuế suất VAT nhiên liệu tham chiếu (%)', '燃料VAT税率 (%)', 'Fuel Reference VAT (%)') }}</label>
              <select v-model.number="form.vatPercent" class="input !bg-white" data-testid="sel_mfp_vat">
                <option :value="8">8%</option>
                <option :value="10">10%</option>
              </select>
            </div>

            <!-- Gasoline -->
            <div class="field">
              <label class="req">{{ bi('⛽ Đơn giá Xăng trước thuế (VND / Lít)', '⛽ 税抜ガソリン単価 (VND / L)', '⛽ Gasoline Ex-VAT (VND / L)') }}</label>
              <input
                v-model.number="form.gasolineExVat"
                type="number"
                min="1"
                step="1"
                class="input font-bold !bg-white"
                data-testid="inp_mfp_gasoline_ex_vat"
                :disabled="saving"
              >
            </div>

            <div class="field">
              <label>{{ bi('Giá bán lẻ Xăng gồm VAT (Tách VAT nhanh)', '税込ガソリン小売価格（逆算用）', 'Retail Gasoline Inc-VAT (Quick Strip)') }}</label>
              <div class="flex items-center gap-1.5">
                <input
                  v-model.number="form.retailGasoline"
                  type="number"
                  min="0"
                  step="10"
                  class="input flex-1 !bg-white"
                  data-testid="inp_mfp_retail_gasoline"
                  :disabled="saving"
                  placeholder="VD: 22510"
                >
                <button
                  type="button"
                  class="btn btn-sm !h-[38px] shrink-0"
                  data-testid="btn_mfp_gas_strip_8"
                  :disabled="saving || !form.retailGasoline"
                  @click="stripGasVat(8)"
                >
                  ÷1.08
                </button>
                <button
                  type="button"
                  class="btn btn-sm !h-[38px] shrink-0"
                  data-testid="btn_mfp_gas_strip_10"
                  :disabled="saving || !form.retailGasoline"
                  @click="stripGasVat(10)"
                >
                  ÷1.10
                </button>
              </div>
            </div>

            <!-- Diesel -->
            <div class="field">
              <label class="req">{{ bi('🛢️ Đơn giá Dầu DO trước thuế (VND / Lít)', '🛢️ 税抜軽油単価 (VND / L)', '🛢️ Diesel Ex-VAT (VND / L)') }}</label>
              <input
                v-model.number="form.dieselExVat"
                type="number"
                min="1"
                step="1"
                class="input font-bold !bg-white"
                data-testid="inp_mfp_diesel_ex_vat"
                :disabled="saving"
              >
            </div>

            <div class="field">
              <label>{{ bi('Giá bán lẻ Dầu DO gồm VAT (Tách VAT nhanh)', '税込軽油小売価格（逆算用）', 'Retail Diesel Inc-VAT (Quick Strip)') }}</label>
              <div class="flex items-center gap-1.5">
                <input
                  v-model.number="form.retailDiesel"
                  type="number"
                  min="0"
                  step="10"
                  class="input flex-1 !bg-white"
                  data-testid="inp_mfp_retail_diesel"
                  :disabled="saving"
                  placeholder="VD: 19278"
                >
                <button
                  type="button"
                  class="btn btn-sm !h-[38px] shrink-0"
                  data-testid="btn_mfp_diesel_strip_8"
                  :disabled="saving || !form.retailDiesel"
                  @click="stripDieselVat(8)"
                >
                  ÷1.08
                </button>
                <button
                  type="button"
                  class="btn btn-sm !h-[38px] shrink-0"
                  data-testid="btn_mfp_diesel_strip_10"
                  :disabled="saving || !form.retailDiesel"
                  @click="stripDieselVat(10)"
                >
                  ÷1.10
                </button>
              </div>
            </div>

            <div class="field full">
              <label>{{ bi('Ghi chú kỳ chốt giá (Nguồn thông cáo Petrolimex / Ngày chốt)', '単価根拠メモ（Petrolimex公表日など）', 'Price Reference Note (Petrolimex Bulletin / Cutoff Date)') }}</label>
              <input
                v-model="form.note"
                class="input !bg-white"
                data-testid="inp_mfp_note"
                :disabled="saving"
                :placeholder="bi('VD: Giá bán lẻ Petrolimex Vùng 1 chốt ngày 23/12/2026 (trước VAT 8%)', '例: 2026/12/23時点 Petrolimex第1地域価格（税抜8%）', 'e.g. Petrolimex Zone 1 retail price as of 23/12/2026 ex-VAT 8%')"
                maxlength="200"
              >
            </div>
          </div>

          <div class="flex justify-end">
            <button
              type="button"
              class="btn !bg-slate-900 !text-white !border-slate-900 hover:!bg-slate-800"
              data-testid="btn_mfp_save"
              :disabled="saving || form.gasolineExVat <= 0 || form.dieselExVat <= 0"
              @click="saveMonthPrice"
            >
              <Loader2 v-if="saving" class="w-4 h-4 animate-spin shrink-0" />
              <Save v-else class="w-4 h-4 shrink-0" />
              <span>{{ bi(`Lưu Bảng giá kỳ ${form.billingMonth}`, `${form.billingMonth} の単価を保存`, `Save ${form.billingMonth} Prices`) }}</span>
            </button>
          </div>
        </div>

        <!-- Historical Monthly Prices Table -->
        <div class="space-y-1.5">
          <div class="text-[12.5px] font-bold text-slate-900">
            {{ bi(
              `Danh mục Bảng giá Xăng / Dầu đã chốt theo các tháng (${items.length} kỳ):`,
              `登録済みの月次燃料単価履歴 (${items.length}ヶ月):`,
              `Saved Monthly Fuel Price History (${items.length} periods):`
            ) }}
          </div>

          <div class="overflow-x-auto border border-slate-300 rounded-lg bg-white">
            <table class="w-full border-collapse text-[12px]" data-testid="tbl_monthly_fuel_prices">
              <thead>
                <tr class="bg-slate-50 text-slate-800 border-b border-slate-300">
                  <th class="px-2.5 py-1.5 text-left font-semibold w-[100px]">
                    {{ bi('Kỳ tháng', '対象月', 'Month') }}
                  </th>
                  <th class="px-2.5 py-1.5 text-right font-semibold w-[135px]">
                    {{ bi('⛽ Xăng (trước thuế)', '⛽ ガソリン(税抜)', '⛽ Gas (ex-VAT)') }}
                  </th>
                  <th class="px-2.5 py-1.5 text-right font-semibold w-[135px]">
                    {{ bi('🛢️ Dầu DO (trước thuế)', '🛢️ 軽油(税抜)', '🛢️ Diesel (ex-VAT)') }}
                  </th>
                  <th class="px-2.5 py-1.5 text-left font-semibold">
                    {{ bi('Ghi chú chốt giá', '備考', 'Reference Note') }}
                  </th>
                  <th class="px-2.5 py-1.5 text-right font-semibold w-[125px]">
                    {{ bi('Thao tác', '操作', 'Actions') }}
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr
                  v-for="row in items"
                  :key="row.billing_month"
                  class="border-b last:border-b-0 border-slate-200"
                  :class="row.billing_month === form.billingMonth ? 'bg-slate-100 font-semibold' : ''"
                  :data-testid="`row_mfp_${row.billing_month}`"
                >
                  <td class="px-2.5 py-1.5 font-mono font-bold text-slate-900">
                    {{ row.billing_month }}
                  </td>
                  <td class="px-2.5 py-1.5 text-right tabular-nums font-bold">
                    {{ row.gasoline_price_ex_vat_vnd.toLocaleString() }} VND/L
                  </td>
                  <td class="px-2.5 py-1.5 text-right tabular-nums font-bold">
                    {{ row.diesel_price_ex_vat_vnd.toLocaleString() }} VND/L
                  </td>
                  <td class="px-2.5 py-1.5 text-slate-600">
                    {{ row.note || '—' }}
                  </td>
                  <td class="px-2.5 py-1.5 text-right whitespace-nowrap">
                    <button
                      type="button"
                      class="text-[11.5px] font-semibold text-slate-900 underline cursor-pointer mr-2.5"
                      :data-testid="`btn_mfp_pick_${row.billing_month}`"
                      @click="populateFromRow(row)"
                    >
                      {{ bi('Chọn sửa', '編集', 'Edit') }}
                    </button>
                    <button
                      v-if="items.length > 1 && row.billing_month !== '2026-12'"
                      type="button"
                      class="text-[11.5px] font-semibold text-rose-700 underline cursor-pointer"
                      :data-testid="`btn_mfp_del_${row.billing_month}`"
                      :disabled="saving"
                      @click="deleteMonthRow(row.billing_month)"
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

      <div class="nr-modal-foot">
        <button type="button" class="btn nr-btn-cancel" data-testid="btn_mfp_close" :disabled="saving" @click="close">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { reactive, ref, watch } from 'vue'
import { Fuel, Loader2, Save, X } from 'lucide-vue-next'
import NoriMonthPicker from '~/components/nori/NoriMonthPicker.vue'
import { useNori } from '~/composables/useNori'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import type { MonthlyFuelPriceDto } from '~/types/billingReports'

const props = defineProps<{
  open: boolean
  activeBillingMonth: string
  initialPrices: MonthlyFuelPriceDto[]
}>()

const emit = defineEmits<{
  'update:open': [val: boolean]
  saved: [items: MonthlyFuelPriceDto[]]
}>()

const { bi, toast } = useNori()

const items = ref<MonthlyFuelPriceDto[]>([])
const saving = ref(false)

const form = reactive({
  billingMonth: '2026-12',
  gasolineExVat: 20843,
  dieselExVat: 17850,
  retailGasoline: 22510,
  retailDiesel: 19278,
  vatPercent: 8,
  note: ''
})

function populateFromRow(row: MonthlyFuelPriceDto): void {
  form.billingMonth = row.billing_month
  form.gasolineExVat = row.gasoline_price_ex_vat_vnd
  form.dieselExVat = row.diesel_price_ex_vat_vnd
  form.retailGasoline = row.retail_gasoline_inc_vat_vnd || Math.round(row.gasoline_price_ex_vat_vnd * 1.08)
  form.retailDiesel = row.retail_diesel_inc_vat_vnd || Math.round(row.diesel_price_ex_vat_vnd * 1.08)
  form.vatPercent = row.vat_percent || 8
  form.note = row.note || ''
}

function onSelectMonth(ym: string): void {
  form.billingMonth = ym
  const exact = items.value.find(x => x.billing_month === ym)
  if (exact) {
    populateFromRow(exact)
    return
  }
  const fallback = items.value.find(x => x.billing_month <= ym) || items.value[0]
  if (fallback) {
    form.gasolineExVat = fallback.gasoline_price_ex_vat_vnd
    form.dieselExVat = fallback.diesel_price_ex_vat_vnd
    form.retailGasoline = fallback.retail_gasoline_inc_vat_vnd || Math.round(fallback.gasoline_price_ex_vat_vnd * 1.08)
    form.retailDiesel = fallback.retail_diesel_inc_vat_vnd || Math.round(fallback.diesel_price_ex_vat_vnd * 1.08)
    form.vatPercent = fallback.vat_percent || 8
    form.note = ''
  }
}

async function fetchPrices(): Promise<void> {
  const { status, envelope } = await apiRequest<MonthlyFuelPriceDto[]>('/billing-reports/fuel-prices')
  if (status === 200 && envelope.ok && Array.isArray(envelope.data)) {
    items.value = envelope.data
  } else if (props.initialPrices.length > 0) {
    items.value = [...props.initialPrices]
  }
  onSelectMonth(props.activeBillingMonth || '2026-12')
}

watch(
  () => props.open,
  isOpen => {
    if (isOpen) {
      if (props.initialPrices.length > 0) {
        items.value = [...props.initialPrices]
      }
      onSelectMonth(props.activeBillingMonth || '2026-12')
      void fetchPrices()
    }
  }
)

function stripGasVat(vatPct: number): void {
  form.vatPercent = vatPct
  if (form.retailGasoline > 0) {
    form.gasolineExVat = Math.round(form.retailGasoline / (1 + vatPct / 100))
  }
}

function stripDieselVat(vatPct: number): void {
  form.vatPercent = vatPct
  if (form.retailDiesel > 0) {
    form.dieselExVat = Math.round(form.retailDiesel / (1 + vatPct / 100))
  }
}

async function saveMonthPrice(): Promise<void> {
  if (saving.value) return
  saving.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<MonthlyFuelPriceDto[]>('/billing-reports/fuel-prices', {
      method: 'PUT',
      body: {
        billing_month: form.billingMonth,
        gasoline_price_ex_vat_vnd: Math.round(Number(form.gasolineExVat) || 0),
        diesel_price_ex_vat_vnd: Math.round(Number(form.dieselExVat) || 0),
        retail_gasoline_inc_vat_vnd: Math.round(Number(form.retailGasoline) || 0),
        retail_diesel_inc_vat_vnd: Math.round(Number(form.retailDiesel) || 0),
        vat_percent: Number(form.vatPercent) || 8,
        note: form.note.trim()
      }
    })
    if (status === 200 && envelope.ok && Array.isArray(envelope.data)) {
      items.value = envelope.data
      emit('saved', envelope.data)
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    saving.value = false
  }
}

async function deleteMonthRow(ym: string): Promise<void> {
  if (saving.value) return
  saving.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<MonthlyFuelPriceDto[]>(
      `/billing-reports/fuel-prices/${encodeURIComponent(ym)}`,
      { method: 'DELETE' }
    )
    if (status === 200 && envelope.ok && Array.isArray(envelope.data)) {
      items.value = envelope.data
      emit('saved', envelope.data)
      toast('MSG-COM-S01', 'Success')
    }
  } finally {
    saving.value = false
  }
}

function close(): void {
  emit('update:open', false)
}
</script>
