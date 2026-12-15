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
        {{ bi('📥 Xuất bảng kê CSV', '📥 精算明細CSV出力', '📥 Export CSV') }}
      </button>
    </div>

    <div class="kpi-grid cols-3">
      <div class="kpi-card ok">
        <div class="k">{{ bi('Tổng Km phục vụ (GPS)', 'GPSサービス走行距離 合計', 'Total GPS Service Distance') }}</div>
        <div class="v" data-testid="kpi_total_km">{{ totalKmText }}</div>
      </div>
      <div class="kpi-card warn">
        <div class="k">{{ bi('Tổng số Km vượt định mức', '超過走行距離 合計', 'Total Excess Km') }}</div>
        <div class="v" data-testid="kpi_over_km_sum">{{ totalOverKmText }}</div>
      </div>
      <div class="kpi-card danger">
        <div class="k">{{ bi('Tổng tiền phụ thu vượt Km', '超過追加料金 合計', 'Total Excess Fee') }}</div>
        <div class="v" data-testid="kpi_over_fee_sum">{{ vnd(summary.total_excess_fee_vnd) }}</div>
      </div>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[250px]">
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
            @input="onSearchInput"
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
    <div v-if="editModalOpen" class="nr-modal-backdrop" data-testid="dlg_edit_km" @click.self="editModalOpen = false">
      <div class="nr-modal !max-w-[460px]">
        <div class="nr-modal-head">
          <span>{{ bi('✏️ Điều chỉnh Km phục vụ (GPS)', '✏️ GPS走行距離の調整', '✏️ Adjust Service Distance (GPS)') }}</span>
          <button type="button" class="btn btn-sm" @click="editModalOpen = false">✕</button>
        </div>
        <div class="nr-modal-body">
          <div class="muted text-[12.5px]">{{ editInfoLabel }}</div>
          <div class="field">
            <label class="req">{{ bi('Km phục vụ thực tế (Đón → Trả)', '実走行距離（乗車→降車）', 'Actual Service Distance (km)') }}</label>
            <input
              v-model="editGpsKm"
              class="input"
              :class="{ invalid: Boolean(err('gpsKm')) }"
              type="number"
              min="0"
              step="0.1"
              data-testid="inp_edit_gps_km"
              @input="touch('gpsKm')"
              @blur="touch('gpsKm')"
            >
            <div v-if="err('gpsKm')" class="field-error">{{ err('gpsKm') }}</div>
          </div>
          <div class="field">
            <label class="req">{{ bi('Lý do điều chỉnh', '調整理由', 'Adjustment Reason') }}</label>
            <input
              v-model="editKmNote"
              class="input"
              :class="{ invalid: Boolean(err('note')) }"
              type="text"
              maxlength="200"
              data-testid="inp_edit_km_note"
              :placeholder="bi('VD: Mất sóng GPS đoạn hầm / cao tốc', '例：トンネル内でGPS信号ロスト', 'e.g. Lost GPS signal in tunnel / expressway')"
              @input="touch('note')"
              @blur="touch('note')"
            >
            <div v-if="err('note')" class="field-error">{{ err('note') }}</div>
          </div>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn" data-testid="btn_cancel_km" @click="editModalOpen = false">
            {{ bi('Hủy', 'キャンセル', 'Cancel') }}
          </button>
          <button type="button" class="btn btn-primary" data-testid="btn_save_km" @click="saveEditedKm">
            {{ bi('💾 Lưu Km điều chỉnh', '💾 調整距離を保存', '💾 Save Adjusted Km') }}
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { apiDownloadText, apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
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

const filterMode = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

let searchTimer: ReturnType<typeof setTimeout> | null = null

function roundKm(n: number): number {
  return Math.round((Number(n) || 0) * 10) / 10
}

const totalKmText = computed(() => `${roundKm(summary.total_effective_km).toLocaleString()} km`)
const totalOverKmText = computed(() => `+${roundKm(summary.total_excess_km).toLocaleString()} km`)

async function loadSettlements(): Promise<void> {
  try {
    const qs = buildQuery({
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
    }>(`/mileage/settlements${qs}`)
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
  page.value = 1
  void loadSettlements()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadSettlements()
  }, 250)
}

watch([page, pageSize], () => {
  void loadSettlements()
})

onMounted(() => {
  void loadSettlements()
})

onNoriRealtime(['mileageLogs', 'bookings'], () => {
  void loadSettlements()
})

const editModalOpen = ref(false)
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
})

function openEditKm(row: MileageRowDto): void {
  if (row.is_settled) return
  resetValidation()
  editingLogId.value = row.id
  editInfoLabel.value = `${row.service_date} · ${row.plate_no || row.vehicle_id} · ${row.driver_name || row.driver_id}`
  editGpsKm.value = roundKm(row.effective_km)
  editKmNote.value = row.adjust_reason || ''
  editModalOpen.value = true
}

async function saveEditedKm(): Promise<void> {
  if (!validateAll() || !editingLogId.value) return
  const val = Math.round(Number(String(editGpsKm.value).trim()) * 10) / 10
  const reason = editKmNote.value.trim()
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
