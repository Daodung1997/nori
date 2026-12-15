<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_page_title">
          {{ bi('🚘 Quản lý Xe', '🚘 車両管理', '🚘 Vehicle Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <button
        type="button"
        class="btn btn-primary"
        data-testid="btn_add_vehicle"
        @click="openVeh(null)"
      >
        {{ bi('＋ Thêm Xe mới', '＋ 車両を登録', '＋ Add Vehicle') }}
      </button>
    </div>

    <!-- Idle Engine Warm-Up Alert Banner -->
    <div
      v-if="idleVehicles.length"
      class="alert warn mb-3.5 flex items-center gap-3 flex-wrap"
      data-testid="bnr_idle_engine"
    >
      <div class="flex-1">
        <b>🔑 {{ bi('Xe đỗ bãi nhiều ngày cần nổ máy kiểm tra:', '長期未稼働車両のエンジン始動点検アラート：', 'Idle vehicles needing warm-up check:') }}</b>
        <span
          v-for="iv in idleVehicles"
          :key="iv.id"
          class="badge warn mx-1 my-0.5"
        >
          {{ iv.plate }} ({{ iv.model }}) — {{ iv.idleDays }} {{ bi('ngày', '日', 'days') }}
        </span>
      </div>
      <button
        type="button"
        class="btn btn-sm btn-warn"
        @click="scheduleEngineStart(idleVehicles[0]!.id)"
      >
        🔑 {{ bi('Lên lịch kiểm tra', '始動点検を登録', 'Schedule Check') }}
      </button>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[195px]">
          <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
          <select v-model="filterBranch" class="input" data-testid="sel_veh_branch" @change="onFilterChange">
            <option value="">{{ bi('Tất cả chi nhánh', '全拠点', 'All Branches') }}</option>
            <option v-for="b in branchList" :key="b.id" :value="b.code">
              {{ tri(b, 'name') }}
            </option>
          </select>
        </div>
        <div class="field w-[230px]">
          <label>{{ bi('Trạng thái', '車両状態', 'Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_veh_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="ready">{{ bi('Sẵn sàng hoạt động', '稼働可能', 'Available') }}</option>
            <option value="maint">{{ bi('Bảo dưỡng / Đăng kiểm', '整備・車検中', 'Maintenance & Inspection') }}</option>
            <option value="idle">{{ bi('Cần nổ máy kiểm tra', '要エンジン始動点検', 'Warm-up Check Needed') }}</option>
            <option value="spare">{{ bi('Xe dự phòng', '予備車両', 'Spare Vehicle') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[210px]">
          <label>{{ bi('Tìm Biển số / Dòng xe', 'ナンバー・車種検索', 'Search Plate / Model') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_veh"
            :placeholder="bi('Nhập biển số 29LD, Innova, THACO...', 'ナンバープレート・車種を入力...', 'Enter plate 29LD, Innova, THACO...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_vehicles">
          <thead>
            <tr>
              <th>{{ bi('Mã xe', '車両ID', 'Vehicle ID') }}</th>
              <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
              <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
              <th>{{ bi('Dòng xe', '車種', 'Vehicle Model') }}</th>
              <th>{{ bi('Màu sắc', '車体色', 'Color') }}</th>
              <th>{{ bi('Số chỗ', '乗車定員', 'Seats') }}</th>
              <th>{{ bi('Bằng lái tối thiểu', '必要免許', 'Min License') }}</th>
              <th>{{ bi('Tài xế phụ trách', '担当運転手', 'Assigned Driver') }}</th>
              <th>{{ bi('ODO hiện tại', '現在ODO', 'Current ODO') }}</th>
              <th>{{ bi('Số ngày đỗ', '未稼働日数', 'Idle Days') }}</th>
              <th>{{ bi('Trạng thái kỹ thuật', '車両状態', 'Vehicle Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!vehicles.length">
              <td colspan="12" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="v in vehicles"
              :key="v.id"
              :class="v.active_maint ? 'row-danger' : (v.idleDays >= 5 ? 'row-warn' : '')"
            >
              <td><b>{{ v.id }}</b></td>
              <td><span class="badge">{{ branchName(v.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap"><b>🚘 {{ v.plate }}</b></td>
              <td class="whitespace-nowrap">{{ v.model }}</td>
              <td>{{ tri(v, 'color') }}</td>
              <td class="whitespace-nowrap"><b>{{ v.seats }} {{ bi('chỗ', '席', 'seats') }}</b></td>
              <td><span class="badge info">≥{{ v.minLicense }}</span></td>
              <td class="whitespace-nowrap">
                <b v-if="v.paired_driver_name">{{ v.paired_driver_name }}</b>
                <span v-else class="badge teal">{{ bi('Xe dự phòng', '予備車両', 'Spare Pool') }}</span>
              </td>
              <td class="whitespace-nowrap"><b>{{ (v.odo || 0).toLocaleString() }} km</b></td>
              <td
                class="whitespace-nowrap"
                :class="v.idleDays >= 5 ? 'text-[#B45309] font-bold' : 'text-[#475569]'"
              >
                {{ v.idleDays >= 5 ? `⚠️ ${v.idleDays}d` : `${v.idleDays || 0}d` }}
              </td>
              <td class="whitespace-nowrap">
                <template v-if="v.active_maint">
                  <span class="badge danger">🔴 {{ maintTypeLabel(v.active_maint.type) }}</span>
                  <div class="text-[11px] text-[#991B1B] font-semibold mt-0.5">
                    📅 {{ shortDate(v.active_maint.from) }} → {{ shortDate(v.active_maint.to) }}
                  </div>
                </template>
                <template v-else>
                  <span class="badge ok">● {{ bi('Sẵn sàng', '稼働可', 'Ready') }}</span>
                  <div v-if="v.next_maint" class="text-[11px] text-[#B45309] mt-0.5">
                    📅 {{ bi('Sắp tới:', '予定:', 'Next:') }} {{ maintTypeLabel(v.next_maint.type) }} ({{ shortDate(v.next_maint.from) }})
                  </div>
                </template>
              </td>
              <td>
                <div class="flex gap-1.5 flex-nowrap">
                  <button type="button" class="btn btn-sm" @click="openVeh(v.id)">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="v.active_maint ? 'btn-teal' : 'btn-danger'"
                    @click="toggleMaint(v)"
                  >
                    {{ v.active_maint ? bi('✔ Hoàn tất', '✔ 完了', '✔ Complete') : `🔧 ${bi('Bảo dưỡng', '整備', 'Maintain')}` }}
                  </button>
                  <button
                    v-if="v.idleDays >= 5"
                    type="button"
                    class="btn btn-sm btn-warn"
                    @click="scheduleEngineStart(v.id)"
                  >
                    🔑 {{ bi('Nổ máy', '始動', 'Warm-up') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm btn-danger"
                    @click="deleteVeh(v.id)"
                  >
                    🗑️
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

    <!-- Modal Add / Edit Vehicle -->
    <div v-if="modalOpen" class="nr-modal-backdrop" data-testid="dlg_vehicle_form" @click.self="modalOpen = false">
      <div class="nr-modal">
        <div class="nr-modal-head">
          <span>{{ bi('Thêm / Sửa Thông tin Xe & Bảo dưỡng', '車両登録・編集・整備設定', 'Add / Edit Vehicle & Maintenance') }}</span>
          <button type="button" class="btn btn-sm" @click="modalOpen = false">✕</button>
        </div>
        <div class="nr-modal-body">
          <div class="form-grid">
            <div class="field">
              <label class="req">{{ bi('Biển số xe', 'ナンバープレート', 'License Plate') }}</label>
              <input
                v-model="form.plate"
                class="input"
                :class="{ invalid: Boolean(err('plate')) }"
                data-testid="inp_veh_plate"
                placeholder="VD: 29K-111.22"
                maxlength="20"
                @input="onPlateInput"
                @blur="touch('plate')"
              >
              <div v-if="err('plate')" class="field-error">{{ err('plate') }}</div>
            </div>
            <div class="field">
              <label class="req">{{ bi('Dòng xe & Năm SX', '車種・年式', 'Vehicle Model & Year') }}</label>
              <input
                v-model="form.model"
                class="input"
                :class="{ invalid: Boolean(err('model')) }"
                data-testid="inp_veh_model"
                placeholder="VD: Toyota Innova Cross (2026)"
                maxlength="100"
                @input="touch('model')"
                @blur="touch('model')"
              >
              <div v-if="err('model')" class="field-error">{{ err('model') }}</div>
            </div>
            <div class="field">
              <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
              <select v-model="form.branch" class="input" data-testid="sel_veh_form_branch">
                <option v-for="b in activeBranches" :key="b.id" :value="b.code">
                  {{ tri(b, 'name') }}
                </option>
              </select>
            </div>
            <div class="field">
              <label>{{ bi('Màu xe', '車体色', 'Color') }}</label>
              <input v-model="form.color" class="input" data-testid="inp_veh_color" placeholder="VD: Trắng" maxlength="30">
            </div>
            <div class="field">
              <label>{{ bi('Số chỗ ngồi', '乗車定員', 'Seating Capacity') }}</label>
              <input
                v-model.number="form.seats"
                type="number"
                class="input"
                :class="{ invalid: Boolean(err('seats')) }"
                data-testid="inp_veh_seats"
                @input="onSeatsInput(); touch('seats')"
                @blur="touch('seats')"
              >
              <div v-if="err('seats')" class="field-error">{{ err('seats') }}</div>
            </div>
            <div class="field">
              <label>{{ bi('Bằng lái tối thiểu yêu cầu', '必要最低免許区分', 'Minimum License Class') }}</label>
              <select v-model="form.minLicense" class="input" data-testid="sel_veh_min_license">
                <option value="B2">{{ bi('Hạng B2', '免許 B2', 'Class B2') }}</option>
                <option value="C">{{ bi('Hạng C', '免許 C', 'Class C') }}</option>
                <option value="D">{{ bi('Hạng D', '免許 D', 'Class D') }}</option>
                <option value="D2">{{ bi('Hạng D2', '免許 D2', 'Class D2') }}</option>
                <option value="E">{{ bi('Hạng E', '免許 E', 'Class E') }}</option>
              </select>
            </div>
            <div class="field">
              <label>{{ bi('Chỉ số ODO hiện tại (km)', '現在ODOメーター (km)', 'Current ODO (km)') }}</label>
              <input
                v-model.number="form.odo"
                type="number"
                class="input"
                :class="{ invalid: Boolean(err('odo')) }"
                data-testid="inp_veh_odo"
                @input="touch('odo')"
                @blur="touch('odo')"
              >
              <div v-if="err('odo')" class="field-error">{{ err('odo') }}</div>
            </div>
            <div class="field">
              <label>{{ bi('Trạng thái Bảo dưỡng / Đăng kiểm', '整備・車検状態', 'Maintenance / Inspection Status') }}</label>
              <select v-model="form.maintType" class="input" data-testid="sel_veh_maint_type">
                <option value="">{{ bi('Sẵn sàng hoạt động', '稼働可能', 'Available') }}</option>
                <option value="Repair">{{ bi('Đang sửa chữa', '修理中', 'Under Repair') }}</option>
                <option value="Registry">{{ bi('Đi đăng kiểm', '車検中', 'Inspection') }}</option>
                <option value="Repaint">{{ bi('Đồng sơn / Bảo dưỡng', '塗装・定期整備', 'Bodywork & Maintenance') }}</option>
              </select>
            </div>
            <template v-if="form.maintType">
              <div class="field">
                <label class="req">{{ bi('Bảo dưỡng Từ ngày', '整備・車検 開始日', 'Maintenance From') }}</label>
                <input
                  v-model="form.maintFrom"
                  type="date"
                  class="input"
                  :class="{ invalid: Boolean(err('maintFrom')) }"
                  data-testid="inp_veh_maint_from"
                  @input="touch('maintFrom'); touch('maintTo')"
                  @blur="touch('maintFrom')"
                >
                <div v-if="err('maintFrom')" class="field-error">{{ err('maintFrom') }}</div>
              </div>
              <div class="field">
                <label class="req">{{ bi('Bảo dưỡng Đến ngày', '整備・車検 終了日', 'Maintenance To') }}</label>
                <input
                  v-model="form.maintTo"
                  type="date"
                  class="input"
                  :class="{ invalid: Boolean(err('maintTo')) }"
                  data-testid="inp_veh_maint_to"
                  @input="touch('maintTo')"
                  @blur="touch('maintTo')"
                >
                <div v-if="err('maintTo')" class="field-error">{{ err('maintTo') }}</div>
              </div>
            </template>
          </div>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn" data-testid="btn_veh_cancel" @click="modalOpen = false">
            {{ bi('Đóng', '閉じる', 'Close') }}
          </button>
          <button type="button" class="btn btn-primary" data-testid="btn_veh_save" @click="saveVeh">
            {{ bi('💾 Lưu thông tin Xe', '💾 車両を保存', '💾 Save Vehicle') }}
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import type { LicenseClass, MaintType } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface BranchRow {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  status: string
}

interface MaintPeriodDto {
  id: string
  type: MaintType
  from: string
  to: string
  note: string
}

interface VehicleRowDto {
  id: string
  branch: string
  branch_id: string
  plate: string
  model: string
  seats: number
  minLicense: LicenseClass
  color_vi: string
  color_ja: string
  color_en: string
  odo: number
  idleDays: number
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  active_maint?: MaintPeriodDto | null
  next_maint?: MaintPeriodDto | null
  maintPeriods: MaintPeriodDto[]
}

interface IdleVehicleDto {
  id: string
  plate: string
  model: string
  idleDays: number
}

const {
  TODAY,
  bi,
  tri,
  shortDate,
  msgText,
  toast,
  branchName,
  maintTypeLabel
} = useNori()

const branchList = ref<BranchRow[]>([])
const vehicles = ref<VehicleRowDto[]>([])
const idleVehicles = ref<IdleVehicleDto[]>([])
const totalCount = ref(0)

const filterBranch = ref('')
const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

let searchTimer: ReturnType<typeof setTimeout> | null = null

const activeBranches = computed(() => branchList.value.filter(b => b.status !== 'inactive'))

async function loadBranches(): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{ items: BranchRow[] }>('/branches?per_page=100')
    if (status === 200 && envelope.ok && envelope.data) {
      branchList.value = envelope.data.items
    }
  } catch {
    // handled by apiRequest
  }
}

async function loadVehicles(): Promise<void> {
  try {
    const qs = buildQuery({
      branch: filterBranch.value,
      status: filterStatus.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: VehicleRowDto[]
      idle_vehicles: IdleVehicleDto[]
      total: number
    }>(`/vehicles${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      vehicles.value = envelope.data.items
      idleVehicles.value = envelope.data.idle_vehicles || []
      totalCount.value = envelope.data.total
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  page.value = 1
  void loadVehicles()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadVehicles()
  }, 250)
}

watch([page, pageSize], () => {
  void loadVehicles()
})

onMounted(() => {
  void loadBranches()
  void loadVehicles()
})

onNoriRealtime(['vehicles', 'drivers', 'branches'], () => {
  void loadVehicles()
})

async function toggleMaint(v: VehicleRowDto): Promise<void> {
  try {
    markLocalSyncActivity()
    if (v.active_maint) {
      const { status, envelope } = await apiRequest(
        `/vehicles/${encodeURIComponent(v.id)}/maintenance/${encodeURIComponent(v.active_maint.id)}`,
        { method: 'DELETE' }
      )
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-COM-E01', 'Error')
        return
      }
    } else {
      const { status, envelope } = await apiRequest(
        `/vehicles/${encodeURIComponent(v.id)}/maintenance`,
        {
          method: 'POST',
          body: {
            maint_type: 'REPAIR',
            from_date: TODAY,
            to_date: TODAY,
            note: ''
          }
        }
      )
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-COM-E01', 'Error')
        return
      }
    }
    await loadVehicles()
    toast('MSG-WEB-S05', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function scheduleEngineStart(vehId: string): Promise<void> {
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/vehicles/${encodeURIComponent(vehId)}/warmup`, {
      method: 'POST',
      body: {
        scheduled_date: TODAY,
        note: 'Nổ máy bảo quản ắc-quy 20 phút tại bãi'
      }
    })
    if (status === 200 && envelope.ok) {
      await loadVehicles()
      toast('MSG-WEB-S13', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function deleteVeh(vehId: string): Promise<void> {
  if (import.meta.client && !window.confirm(msgText('MSG-COM-C01'))) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/vehicles/${encodeURIComponent(vehId)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      await loadVehicles()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

const modalOpen = ref(false)
const curVehId = ref<string | null>(null)
const editingMaintPeriods = ref<MaintPeriodDto[]>([])
const form = reactive({
  plate: '',
  model: '',
  branch: 'HN',
  color: 'Trắng',
  seats: 7,
  minLicense: 'B2' as LicenseClass,
  odo: 0,
  maintType: '' as MaintType,
  maintFrom: TODAY,
  maintTo: TODAY
})

type VehField = 'plate' | 'model' | 'seats' | 'odo' | 'maintFrom' | 'maintTo'

const { touch, err, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<VehField>(() => {
  const plate = form.plate.trim()
  const model = form.model.trim()
  const seatsNum = Number(form.seats)
  const odoNum = Number(form.odo)
  return {
    plate: !plate
      ? msgText('MSG-COM-E02', ['Biển số xe', '車両番号', 'License Plate'])
      : '',
    model: !model
      ? msgText('MSG-COM-E02', ['Dòng xe', '車種', 'Vehicle Model'])
      : '',
    seats: !Number.isFinite(seatsNum) || seatsNum < 2 || seatsNum > 60
      ? bi('Số chỗ ngồi phải từ 2 đến 60 chỗ.', '乗車定員は2〜60席の範囲で入力してください。', 'Seats must be between 2 and 60.')
      : '',
    odo: Number.isNaN(odoNum) || odoNum < 0
      ? bi('Chỉ số ODO không được âm.', 'ODOメーターは0以上で入力してください。', 'ODO cannot be negative.')
      : '',
    maintFrom: form.maintType && !form.maintFrom
      ? msgText('MSG-COM-E02', ['Bảo dưỡng Từ ngày', '整備・車検 開始日', 'Maintenance From'])
      : '',
    maintTo: form.maintType
      ? (!form.maintTo
          ? msgText('MSG-COM-E02', ['Bảo dưỡng Đến ngày', '整備・車検 終了日', 'Maintenance To'])
          : (form.maintFrom && form.maintTo < form.maintFrom
              ? bi('Ngày kết thúc bảo dưỡng phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
              : ''))
      : ''
  }
})

function onPlateInput(): void {
  touch('plate')
  scheduleRemoteUniqueCheck(
    () => ({ plate_no: form.plate.trim(), exclude_vehicle_id: curVehId.value }),
    key => key === 'plate_no'
      ? {
          field: 'plate',
          text: bi('Biển số xe này đã tồn tại trên CSDL.', 'この車両番号は既に登録されています。', 'License plate already exists in database.')
        }
      : null
  )
}

function onSeatsInput(): void {
  const s = Number(form.seats) || 7
  form.minLicense = s >= 29 ? 'E' : s >= 10 ? 'D' : 'B2'
}

async function openVeh(id: string | null): Promise<void> {
  resetValidation()
  curVehId.value = id
  const activeBr = activeBranches.value[0]?.code || 'HN'
  if (id) {
    let v = vehicles.value.find(x => x.id === id) || null
    try {
      const { status, envelope } = await apiRequest<VehicleRowDto>(`/vehicles/${encodeURIComponent(id)}`)
      if (status === 200 && envelope.ok && envelope.data) {
        v = envelope.data
      }
    } catch {
      // use table row if available
    }
    if (!v) return
    const curM = v.active_maint || v.next_maint || null
    editingMaintPeriods.value = curM ? [curM] : []
    form.plate = v.plate
    form.model = v.model
    form.branch = v.branch || activeBr
    form.color = tri(v, 'color')
    form.seats = v.seats
    form.minLicense = v.minLicense
    form.odo = v.odo
    form.maintType = curM ? curM.type : ''
    form.maintFrom = curM ? curM.from : TODAY
    form.maintTo = curM ? curM.to : '2026-12-09'
  } else {
    editingMaintPeriods.value = []
    form.plate = ''
    form.model = ''
    form.branch = activeBr
    form.color = 'Trắng'
    form.seats = 7
    form.minLicense = 'B2'
    form.odo = 0
    form.maintType = ''
    form.maintFrom = TODAY
    form.maintTo = TODAY
  }
  modalOpen.value = true
}

async function saveVeh(): Promise<void> {
  if (!validateAll()) return
  const plate = form.plate.trim()
  const model = form.model.trim()
  const colorVal = form.color.trim() || 'Trắng'
  try {
    markLocalSyncActivity()
    const path = curVehId.value ? `/vehicles/${encodeURIComponent(curVehId.value)}` : '/vehicles'
    const method = curVehId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest<{ id: string }>(path, {
      method,
      body: {
        branch_id: form.branch,
        plate_no: plate,
        model_name: model,
        seats: Number(form.seats) || 7,
        min_license: form.minLicense,
        color_vi: colorVal,
        current_odo_km: Number(form.odo) || 0
      }
    })
    if (status !== 200 || !envelope.ok || !envelope.data) {
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : (envelope.code || 'MSG-WEB-E03'),
        'Error'
      )
      return
    }
    const vid = curVehId.value || envelope.data.id
    const prevMaint = editingMaintPeriods.value[0] || null
    const maintChanged = !prevMaint
      || prevMaint.type !== form.maintType
      || prevMaint.from !== form.maintFrom
      || prevMaint.to !== form.maintTo
    if (prevMaint && (!form.maintType || maintChanged)) {
      await apiRequest(`/vehicles/${encodeURIComponent(vid)}/maintenance/${encodeURIComponent(prevMaint.id)}`, {
        method: 'DELETE'
      }).catch(() => {})
    }
    if (form.maintType && form.maintFrom && form.maintTo && maintChanged) {
      await apiRequest(`/vehicles/${encodeURIComponent(vid)}/maintenance`, {
        method: 'POST',
        body: {
          maint_type: form.maintType.toUpperCase(),
          from_date: form.maintFrom,
          to_date: form.maintTo,
          note: prevMaint?.note || ''
        }
      }).catch(() => {})
    }
    modalOpen.value = false
    await loadVehicles()
    toast('MSG-WEB-S09', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
