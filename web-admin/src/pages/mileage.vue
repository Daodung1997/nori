<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_page_title">
          {{ bi('📏 Đối soát Km GPS & Phí vượt', '📏 GPS走行距離・超過料金精算', '📏 GPS Mileage & Excess Km') }}
        </h1>
      </div>
      <div class="spacer" />
      <button type="button" class="btn btn-primary" data-testid="btn_export_csv" @click="exportCsv">
        <Download class="w-4 h-4 shrink-0" />
        <span>{{ bi('Xuất bảng kê CSV', '精算明細CSV出力', 'Export CSV') }}</span>
      </button>
    </div>

    <div class="nr-stat-grid cols-3" data-testid="grid_mileage_kpis">
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-emerald clickable"
        :class="{ 'is-active': filterMode === '' }"
        @click="quickFilterMileage('')"
        @keydown.enter.prevent="quickFilterMileage('')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Tổng Km phục vụ (GPS)', 'GPSサービス走行距離 合計', 'Total GPS Service Distance') }}</div>
          <span class="nr-stat-icon bg-emerald-50 text-emerald-600 border-emerald-200/80">
            <Gauge class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-slate-900" data-testid="kpi_total_km">{{ totalKmText }}</span>
          </div>
          <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
            {{ totalCount }} {{ bi('lượt chốt', '件', 'records') }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-emerald-700">
              <span class="nr-stat-dot bg-emerald-500" />
              {{ bi('Trong định mức:', '上限内:', 'Within limit:') }} <b>{{ withinLimitKmText }}</b>
            </span>
            <span class="text-slate-500">{{ filterDate || bi('Tất cả ngày', '全期間', 'All dates') }}</span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-amber clickable"
        :class="{ 'is-active': filterMode === 'over' }"
        @click="quickFilterMileage(filterMode === 'over' ? '' : 'over')"
        @keydown.enter.prevent="quickFilterMileage(filterMode === 'over' ? '' : 'over')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Tổng số Km vượt định mức', '超過走行距離 合計', 'Total Excess Km') }}</div>
          <span
            class="nr-stat-icon"
            :class="summary.total_excess_km > 0
              ? 'bg-amber-100 text-amber-700 border-amber-300'
              : 'bg-slate-50 text-slate-500 border-slate-200'"
          >
            <AlertTriangle class="w-4 h-4" />
          </span>
        </div>
        <div class="flex flex-col gap-1.5">
          <div class="nr-stat-main">
            <div class="nr-stat-val-wrap">
              <span
                class="nr-stat-val"
                :class="summary.total_excess_km > 0 ? 'text-amber-700' : 'text-slate-800'"
                data-testid="kpi_over_km_sum"
              >{{ totalOverKmText }}</span>
            </div>
            <span
              class="nr-stat-pill"
              :class="summary.total_excess_km > 0
                ? 'bg-amber-100 text-amber-800 border-amber-300'
                : 'bg-emerald-50 text-emerald-700 border-emerald-200'"
            >
              {{ summary.total_excess_km > 0
                ? `${excessRatioPct}% ${bi('tổng Km', '全体比', 'of total')}`
                : bi('✔ Ổn định', '✔ 上限内', '✔ On limit')
              }}
            </span>
          </div>
          <div class="grid grid-cols-10 gap-0.5 h-1.5" :title="bi('Tỷ lệ Km vượt định mức trên tổng Km', '超過距離比率', 'Excess distance ratio')">
            <span
              v-for="seg in 10"
              :key="seg"
              class="rounded-full transition-colors"
              :class="seg <= excessRatioSegs ? 'bg-amber-500' : 'bg-slate-200'"
            />
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-amber-700">
              <span class="nr-stat-dot" :class="summary.total_excess_km > 0 ? 'bg-amber-500' : 'bg-slate-300'" />
              {{ bi('Cảnh báo vượt định mức', '上限超過アラート', 'Excess Km monitor') }}
            </span>
            <span class="text-slate-500">
              {{ filterMode === 'over' ? bi('Đang lọc xe vượt', '超過のみ表示中', 'Over only') : bi('Bấm để lọc', 'クリックで絞込', 'Click to filter') }}
            </span>
          </div>
        </div>
      </div>

      <div class="nr-stat-card" :class="summary.total_excess_fee_vnd > 0 ? 'tone-rose' : 'tone-slate'">
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Tổng tiền phụ thu vượt Km', '超過追加料金 合計', 'Total Excess Fee') }}</div>
          <span
            class="nr-stat-icon"
            :class="summary.total_excess_fee_vnd > 0
              ? 'bg-rose-50 text-rose-600 border-rose-200/80'
              : 'bg-slate-100 text-slate-500 border-slate-200'"
          >
            <Banknote class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="summary.total_excess_fee_vnd > 0 ? 'text-rose-700' : 'text-slate-800'"
              data-testid="kpi_over_fee_sum"
            >{{ vnd(summary.total_excess_fee_vnd) }}</span>
          </div>
          <span
            class="nr-stat-pill"
            :class="summary.total_excess_fee_vnd > 0
              ? 'bg-rose-50 text-rose-700 border-rose-200'
              : 'bg-slate-100 text-slate-600 border-slate-200'"
          >
            {{ summary.total_excess_fee_vnd > 0
              ? bi('Phụ thu đối soát', '超過精算額', 'Billable excess')
              : bi('Không phát sinh', '発生なし', 'No surcharge')
            }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip" :class="summary.total_excess_fee_vnd > 0 ? 'text-rose-700' : 'text-slate-500'">
              <span class="nr-stat-dot" :class="summary.total_excess_fee_vnd > 0 ? 'bg-rose-500' : 'bg-slate-300'" />
              {{ avgExcessRateText }}
            </span>
            <span class="text-slate-500 font-semibold">VND</span>
          </div>
        </div>
      </div>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[248px]">
          <label>{{ bi('Ngày đối soát', '精算日', 'Service Date') }}</label>
          <div class="flex gap-1.5 items-center">
            <div class="flex-1 min-w-0">
              <NoriDatePicker
                v-model="filterDate"
                :clearable="true"
                :placeholder="bi('Tất cả ngày', '全期間', 'All Dates')"
                test-id="inp_mileage_date"
                @change="onFilterChange"
              />
            </div>
            <button
              type="button"
              class="btn btn-sm !h-[36px] !px-2.5 shrink-0 font-bold"
              :class="filterDate === liveToday ? '!bg-blue-50 !border-blue-300 !text-blue-700' : '!bg-white'"
              @click="filterDate = filterDate === liveToday ? '' : liveToday; onFilterChange()"
            >
              {{ bi('Hôm nay', '今日', 'Today') }}
            </button>
          </div>
        </div>
        <div class="field w-[230px]">
          <label>{{ bi('Lọc các chuyến vượt số Km', '超過ステータス絞り込み', 'Filter Excess Km Status') }}</label>
          <select v-model="filterMode" class="input" data-testid="sel_km_filter" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="over">{{ bi('Chỉ xe vượt định mức', '超過ありのみ', 'Over Limit Only') }}</option>
            <option value="ok">{{ bi('Trong định mức', '上限以内', 'Within Limit') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[220px]">
          <label>{{ bi('Tìm Biển số / Tài xế / Khách hàng', 'ナンバー・運転手・顧客検索', 'Search Plate / Driver / Customer') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_mileage"
            :placeholder="bi('Nhập biển số 29LD, tên tài xế, khách hàng...', '車両番号・運転手名・顧客名を入力...', 'Search plate, driver, customer...')"
            maxlength="100"
            v-on="searchInputEvents"
          >
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_mileage_settlement">
          <thead>
            <tr>
              <th>{{ bi('Ngày', '日付', 'Date') }}</th>
              <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
              <th>{{ bi('Tài xế', '運転手', 'Driver') }}</th>
              <th>{{ bi('Khách hàng', '顧客', 'Customer') }}</th>
              <th>{{ bi('Km phục vụ (GPS)', 'サービス走行距離(GPS)', 'Service Km (GPS)') }}</th>
              <th>{{ bi('Định mức ngày', '上限', 'Limit') }}</th>
              <th>{{ bi('Km vượt', '超過km', 'Excess Km') }}</th>
              <th>{{ bi('Thành tiền vượt Km', '超過料金', 'Excess Fee') }}</th>
              <th>{{ bi('Trạng thái đối soát', '精算状態', 'Settlement Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!rows.length">
              <td colspan="10" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="x in rows"
              :key="x.id"
              :class="x.excess_km > 0 ? 'row-danger' : ''"
            >
              <td class="whitespace-nowrap"><b>{{ x.service_date }}</b></td>
              <td class="whitespace-nowrap"><b>{{ x.plate_no || x.vehicle_id }}</b></td>
              <td class="whitespace-nowrap">{{ x.driver_name || x.driver_id }}</td>
              <td class="whitespace-nowrap">{{ x.customer_name }}</td>
              <td class="whitespace-nowrap">
                <b>📡 {{ roundKm(x.effective_km).toLocaleString() }} km</b>
                <div v-if="x.adjust_reason" class="muted text-[11px]">✎ {{ x.adjust_reason }}</div>
              </td>
              <td class="whitespace-nowrap">{{ x.daily_limit_km }} km</td>
              <td class="whitespace-nowrap">
                <b v-if="x.excess_km > 0" class="text-[var(--nr-danger)]">+{{ roundKm(x.excess_km) }} km</b>
                <span v-else class="muted">0 km</span>
              </td>
              <td class="whitespace-nowrap">
                <b v-if="x.excess_km > 0" class="text-[var(--nr-danger)]">{{ vnd(x.excess_fee_vnd) }}</b>
                <span v-else class="badge ok">0 ₫</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="x.is_settled" class="badge ok">✔ {{ bi('Đã chốt', '精算確定済', 'Settled') }}</span>
                <span v-else class="badge warn">{{ bi('Chờ chốt', '未確定', 'Pending') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="x.is_settled" class="muted">—</span>
                <div v-else class="flex gap-1.5">
                  <button type="button" class="btn btn-sm" @click="openEditKm(x)">
                    ✏️ {{ bi('Sửa Km', '距離修正', 'Edit Km') }}
                  </button>
                  <button type="button" class="btn btn-sm btn-primary" @click="settleRow(x.id)">
                    {{ bi('Chốt phí', '確定', 'Settle') }}
                  </button>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <NoriPagination
        v-model:page="page"
        v-model:page-size="pageSize"
        :total="totalCount"
      />
    </div>

    <!-- Modal Edit GPS Km -->
    <div v-if="editModalOpen" class="nr-modal-backdrop" data-testid="dlg_edit_km" @click.self="!savingKm && (editModalOpen = false)">
      <div class="nr-modal nr-modal-md">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <Gauge class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ bi('Điều chỉnh Km phục vụ (GPS)', 'GPS走行距離の調整', 'Adjust Service Distance (GPS)') }}</div>
              <div class="nr-modal-sub">{{ editInfoLabel }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingKm" @click="editModalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>
        <div class="nr-modal-body">
          <NoriFormLoading :submitting="savingKm" :rows="2" single-column>
            <div class="flex flex-col gap-3.5">
              <div class="field">
                <label class="req">{{ bi('Km phục vụ thực tế (Đón → Trả)', '実走行距離（乗車→降車）', 'Actual Service Distance (km)') }}</label>
                <NoriNumberInput
                  v-model="editGpsKm"
                  allow-decimal
                  :max-decimals="1"
                  empty-as="empty"
                  :show-zero-when-cleared-on-blur="false"
                  class="input"
                  :class="{ invalid: Boolean(err('gpsKm')) }"
                  :disabled="savingKm"
                  data-testid="inp_edit_gps_km"
                  @input="touch('gpsKm')"
                  @blur="touch('gpsKm')"
                />
                <div v-if="err('gpsKm')" class="field-error">{{ err('gpsKm') }}</div>
              </div>
              <div class="field">
                <label class="req">{{ bi('Lý do điều chỉnh', '調整理由', 'Adjustment Reason') }}</label>
                <input
                  v-model="editKmNote"
                  autocomplete="off"
                  class="input"
                  :class="{ invalid: Boolean(err('note')) }"
                  type="text"
                  maxlength="200"
                  :disabled="savingKm"
                  data-testid="inp_edit_km_note"
                  :placeholder="bi('VD: Mất sóng GPS đoạn hầm / cao tốc', '例：トンネル内でGPS信号ロスト', 'e.g. Lost GPS signal in tunnel / expressway')"
                  @input="touch('note')"
                  @blur="touch('note')"
                >
                <div v-if="err('note')" class="field-error">{{ err('note') }}</div>
              </div>
            </div>
          </NoriFormLoading>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" data-testid="btn_cancel_km" :disabled="savingKm" @click="editModalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
          </button>
          <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_save_km" :disabled="savingKm" @click="saveEditedKm">
            <Loader2 v-if="savingKm" class="w-4 h-4 animate-spin shrink-0" />
            <Save v-else class="w-4 h-4 shrink-0" />
            <span>{{ savingKm ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu Km điều chỉnh', '調整距離を保存', 'Save Adjusted Km') }}</span>
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { AlertTriangle, Banknote, Download, Gauge, Loader2, Save, X } from 'lucide-vue-next'
import { getRealTodayIso, onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiDownloadText, apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface MileageRowDto {
  id: string
  service_date: string
  vehicle_id: string
  plate_no: string
  driver_id: string
  driver_name: string
  customer_name: string
  gps_km: number
  adjusted_km?: number | null
  effective_km: number
  adjust_reason: string
  daily_limit_km: number
  over_rate_vnd: number
  excess_km: number
  excess_fee_vnd: number
  is_settled: boolean
}

const { bi, vnd, msgText, toast } = useNori()

const rows = ref<MileageRowDto[]>([])
const totalCount = ref(0)
const summary = reactive({
  total_effective_km: 0,
  total_excess_km: 0,
  total_excess_fee_vnd: 0
})

const liveToday = ref(getRealTodayIso())
const filterDate = ref('')
const filterMode = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadSettlements(signal)
})

function roundKm(n: number): number {
  return Math.round((Number(n) || 0) * 10) / 10
}

const totalKmText = computed(() => `${roundKm(summary.total_effective_km).toLocaleString()} km`)
const totalOverKmText = computed(() => `+${roundKm(summary.total_excess_km).toLocaleString()} km`)
const withinLimitKmText = computed(() => {
  const within = Math.max(0, roundKm(summary.total_effective_km - summary.total_excess_km))
  return `${within.toLocaleString()} km`
})
const excessRatioPct = computed(() => {
  if (!summary.total_effective_km || summary.total_excess_km <= 0) return 0
  return Math.min(100, Math.round((summary.total_excess_km / summary.total_effective_km) * 100))
})
const excessRatioSegs = computed(() => {
  if (summary.total_excess_km <= 0) return 0
  return Math.max(1, Math.round((excessRatioPct.value / 100) * 10))
})
const avgExcessRateText = computed(() => {
  if (summary.total_excess_km <= 0 || summary.total_excess_fee_vnd <= 0) {
    return bi('Chưa phát sinh phụ thu', '超過料金なし', 'No excess fee yet')
  }
  const rate = Math.round(summary.total_excess_fee_vnd / summary.total_excess_km)
  return `${bi('Đơn giá TB:', '平均単価:', 'Avg rate:')} ${vnd(rate)}/km`
})

function quickFilterMileage(nextMode: string): void {
  filterMode.value = nextMode
  onFilterChange()
}

async function loadSettlements(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
    const qs = buildQuery({
      date: filterDate.value,
      filter: filterMode.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      summary: {
        total_effective_km: number
        total_excess_km: number
        total_excess_fee_vnd: number
      }
      items: MileageRowDto[]
      total: number
    }>(`/mileage/settlements${qs}`, { signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      summary.total_effective_km = envelope.data.summary.total_effective_km
      summary.total_excess_km = envelope.data.summary.total_excess_km
      summary.total_excess_fee_vnd = envelope.data.summary.total_excess_fee_vnd
      rows.value = envelope.data.items
      totalCount.value = envelope.data.total
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  triggerFilterReload()
}

onMounted(() => {
  liveToday.value = getRealTodayIso()
  void loadSettlements()
})

onNoriRealtime(['mileageLogs', 'bookings'], () => {
  void loadSettlements()
})

const editModalOpen = ref(false)
const hydratingKmModal = ref(false)
const editingLogId = ref<string | null>(null)
const editInfoLabel = ref('')
const editGpsKm = ref<number | string>('')
const editKmNote = ref('')

const { touch, err, resetValidation, validateAll } = useFormValidation<'gpsKm' | 'note'>(() => {
  const raw = String(editGpsKm.value).trim()
  const val = Number(raw)
  return {
    gpsKm: raw === '' || Number.isNaN(val) || val < 0
      ? bi('Vui lòng nhập số Km hợp lệ (>= 0).', '0以上の有効な走行距離(km)を入力してください。', 'Please enter a valid distance (>= 0 km).')
      : '',
    note: !editKmNote.value.trim()
      ? msgText('MSG-COM-E02', ['Lý do điều chỉnh', '調整理由', 'Adjustment Reason'])
      : ''
  }
}, {
  isHydrating: () => hydratingKmModal.value
})

function openEditKm(row: MileageRowDto): void {
  if (row.is_settled) return
  hydratingKmModal.value = true
  resetValidation()
  editingLogId.value = row.id
  editInfoLabel.value = `${row.service_date} · ${row.plate_no || row.vehicle_id} · ${row.driver_name || row.driver_id}`
  editGpsKm.value = roundKm(row.effective_km)
  editKmNote.value = row.adjust_reason || ''
  editModalOpen.value = true
  void nextTick(() => {
    hydratingKmModal.value = false
    resetValidation()
  })
}

const savingKm = ref(false)

async function saveEditedKm(): Promise<void> {
  if (savingKm.value) return
  if (!validateAll() || !editingLogId.value) return
  const val = Math.round(Number(String(editGpsKm.value).trim()) * 10) / 10
  const reason = editKmNote.value.trim()
  savingKm.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(
      `/mileage/settlements/${encodeURIComponent(editingLogId.value)}/adjust`,
      {
        method: 'PATCH',
        body: { adjusted_km: val, adjust_reason: reason }
      }
    )
    if (status === 200 && envelope.ok) {
      editModalOpen.value = false
      await loadSettlements()
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingKm.value = false
  }
}

async function settleRow(id: string): Promise<void> {
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/mileage/settlements/${encodeURIComponent(id)}/settle`, {
      method: 'POST'
    })
    if (status === 200 && envelope.ok) {
      await loadSettlements()
      toast('MSG-WEB-S03', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingKm.value = false
  }
}

async function exportCsv(): Promise<void> {
  if (!import.meta.client) return
  const qs = buildQuery({
    filter: filterMode.value,
    q: searchKw.value.trim()
  })
  const csv = await apiDownloadText(`/mileage/export.csv${qs}`)
  if (!csv) {
    toast('MSG-COM-E01', 'Error')
    return
  }
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' })
  const a = document.createElement('a')
  a.href = URL.createObjectURL(blob)
  a.download = 'NORI_Mileage_Settlement.csv'
  a.click()
  toast('MSG-COM-S01', 'Success')
}
</script>
