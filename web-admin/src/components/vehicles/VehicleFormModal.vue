<template>
  <div v-if="modalOpen" class="nr-modal-backdrop" data-testid="dlg_vehicle_form" @click.self="!savingVeh && closeModal()">
    <div class="nr-modal nr-modal-lg">
      <div class="nr-modal-head">
        <div class="nr-modal-title">
          <span class="nr-modal-icon">
            <Car class="w-5 h-5" />
          </span>
          <div class="min-w-0">
            <div>{{ curVehId ? bi('Chỉnh sửa Phương tiện & Bảo dưỡng', '車両情報・整備設定の編集', 'Edit Vehicle & Maintenance') : bi('Thêm Phương tiện mới', '新規車両の登録', 'Register New Vehicle') }}</div>
            <div class="nr-modal-sub">{{ bi('Cấu hình thông số xe, hạng bằng lái tối thiểu và lịch khóa kỹ thuật', 'ナンバー・定員・必要免許・整備期間を設定', 'Configure plate, seating, license requirement, and maintenance schedule') }}</div>
          </div>
        </div>
        <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingVeh" @click="closeModal">
          <X class="w-4 h-4" />
        </button>
      </div>
      <div class="nr-modal-body">
        <NoriFormLoading :loading="vehModalLoading" :submitting="savingVeh" :rows="4">
          <div class="form-grid">
            <div class="field">
              <label class="req">{{ bi('Biển số xe', 'ナンバープレート', 'License Plate') }}</label>
              <input
                v-model="form.plate"
                class="input"
                :class="{ invalid: Boolean(err('plate')) }"
                data-testid="inp_veh_plate"
                :disabled="savingVeh"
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
                :disabled="savingVeh"
                placeholder="VD: Toyota Innova Cross (2026)"
                maxlength="100"
                @input="touch('model')"
                @blur="touch('model')"
              >
              <div v-if="err('model')" class="field-error">{{ err('model') }}</div>
            </div>
            <div class="field">
              <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
              <NoriMasterSelect
                v-model="form.branch"
                :fetch-page="activeBranchLoader.fetchPage"
                :resolve-selected="activeBranchLoader.resolveSelected"
                :disabled="savingVeh"
                :clearable="false"
                :placeholder="bi('-- Chọn chi nhánh --', '-- 拠点を選択 --', '-- Select branch --')"
                :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称で検索...', 'Search branch code, name...')"
                test-id="sel_veh_form_branch"
              />
            </div>
            <div class="field">
              <label>{{ bi('Màu xe', '車体色', 'Color') }}</label>
              <input v-model="form.color" class="input" data-testid="inp_veh_color" :disabled="savingVeh" placeholder="VD: Trắng" maxlength="30">
            </div>
            <div class="field">
              <label>{{ bi('Số chỗ ngồi', '乗車定員', 'Seating Capacity') }}</label>
              <input
                v-model.number="form.seats"
                type="number"
                class="input"
                :class="{ invalid: Boolean(err('seats')) }"
                data-testid="inp_veh_seats"
                :disabled="savingVeh"
                @input="onSeatsInput(); touch('seats')"
                @blur="touch('seats')"
              >
              <div v-if="err('seats')" class="field-error">{{ err('seats') }}</div>
            </div>
            <div class="field">
              <label>{{ bi('Bằng lái tối thiểu yêu cầu', '必要最低免許区分', 'Minimum License Class') }}</label>
              <select v-model="form.minLicense" class="input" data-testid="sel_veh_min_license" :disabled="savingVeh">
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
                :disabled="savingVeh"
                @input="touch('odo')"
                @blur="touch('odo')"
              >
              <div v-if="err('odo')" class="field-error">{{ err('odo') }}</div>
            </div>
            <div class="field">
              <div class="flex items-center justify-between gap-1.5 mb-1">
                <label class="!mb-0">{{ bi('Thời hạn đăng kiểm (Đến ngày)', '車検満了日', 'Inspection Expiry Date') }}</label>
                <div class="flex items-center gap-1">
                  <button
                    type="button"
                    class="px-1.5 py-0.5 rounded border border-blue-200 bg-blue-50 text-blue-700 text-[10.5px] font-bold cursor-pointer hover:bg-blue-100"
                    :disabled="savingVeh"
                    @click="applyInspectionPresetMonths(6)"
                  >
                    +6T
                  </button>
                  <button
                    type="button"
                    class="px-1.5 py-0.5 rounded border border-blue-200 bg-blue-50 text-blue-700 text-[10.5px] font-bold cursor-pointer hover:bg-blue-100"
                    :disabled="savingVeh"
                    @click="applyInspectionPresetMonths(12)"
                  >
                    +1N
                  </button>
                  <button
                    type="button"
                    class="px-1.5 py-0.5 rounded border border-blue-200 bg-blue-50 text-blue-700 text-[10.5px] font-bold cursor-pointer hover:bg-blue-100"
                    :disabled="savingVeh"
                    @click="applyInspectionPresetMonths(24)"
                  >
                    +2N
                  </button>
                </div>
              </div>
              <NoriDatePicker
                v-model="form.inspectionExpiry"
                test-id="inp_veh_inspection_expiry"
                :disabled="savingVeh"
              />
            </div>
            <div class="field">
              <label>{{ bi('Trạng thái Bảo dưỡng / Đăng kiểm', '整備・車検状態', 'Maintenance / Inspection Status') }}</label>
              <select v-model="form.maintType" class="input" data-testid="sel_veh_maint_type" :disabled="savingVeh">
                <option value="">{{ bi('Sẵn sàng hoạt động', '稼働可能', 'Available') }}</option>
                <option value="Repair">{{ bi('Đang sửa chữa', '修理中', 'Under Repair') }}</option>
                <option value="Registry">{{ bi('Đi đăng kiểm', '車検中', 'Inspection') }}</option>
                <option value="Repaint">{{ bi('Đồng sơn / Bảo dưỡng', '塗装・定期整備', 'Bodywork & Maintenance') }}</option>
              </select>
            </div>
            <template v-if="form.maintType">
              <div class="field">
                <label class="req">{{ bi('Bảo dưỡng Từ ngày', '整備・車検 開始日', 'Maintenance From') }}</label>
                <NoriDatePicker
                  v-model="form.maintFrom"
                  :invalid="Boolean(err('maintFrom'))"
                  test-id="inp_veh_maint_from"
                  :disabled="savingVeh"
                  @input="touch('maintFrom'); touch('maintTo')"
                  @blur="touch('maintFrom')"
                />
                <div v-if="err('maintFrom')" class="field-error">{{ err('maintFrom') }}</div>
              </div>
              <div class="field">
                <label class="req">{{ bi('Bảo dưỡng Đến ngày', '整備・車検 終了日', 'Maintenance To') }}</label>
                <NoriDatePicker
                  v-model="form.maintTo"
                  :invalid="Boolean(err('maintTo'))"
                  test-id="inp_veh_maint_to"
                  :disabled="savingVeh"
                  @input="touch('maintTo')"
                  @blur="touch('maintTo')"
                />
                <div v-if="err('maintTo')" class="field-error">{{ err('maintTo') }}</div>
              </div>
            </template>
          </div>
        </NoriFormLoading>
      </div>
      <div class="nr-modal-foot">
        <button type="button" class="btn nr-btn-cancel" data-testid="btn_veh_cancel" :disabled="savingVeh" @click="closeModal">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </button>
        <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_veh_save" :disabled="vehModalLoading || savingVeh" @click="saveVeh">
          <Loader2 v-if="savingVeh" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingVeh ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu thông tin Xe', '車両を保存', 'Save Vehicle') }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { reactive, ref } from 'vue'
import { Car, Loader2, Save, X } from 'lucide-vue-next'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'
import { useFormValidation } from '~/composables/useFormValidation'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { useNori } from '~/composables/useNori'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import type { LicenseClass, MaintType } from '~/types/nori'
import type { MaintPeriodDto, VehicleRowDto } from '~/types/vehicles'

const props = defineProps<{
  defaultBranchCode: string
}>()

const emit = defineEmits<{
  saved: []
}>()

const { TODAY, addDaysIso, bi, tri, msgText, toast } = useNori()
const activeBranchLoader = createBranchMasterLoader({ activeOnly: true, valueField: 'code' })

const modalOpen = ref(false)
const curVehId = ref<string | null>(null)
const vehModalLoading = ref(false)
const savingVeh = ref(false)
const editingMaintPeriods = ref<MaintPeriodDto[]>([])

const form = reactive({
  plate: '',
  model: '',
  branch: 'HN',
  color: 'Trắng',
  seats: 7,
  minLicense: 'B2' as LicenseClass,
  odo: 0,
  inspectionExpiry: addDaysIso(TODAY, 365),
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

function applyInspectionPresetMonths(months: number): void {
  form.inspectionExpiry = addDaysIso(TODAY, months * 30)
}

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

function closeModal(): void {
  if (savingVeh.value) return
  modalOpen.value = false
}

async function openForVehicle(id: string | null, cached: VehicleRowDto | null = null): Promise<void> {
  resetValidation()
  curVehId.value = id
  const activeBr = props.defaultBranchCode || 'HN'
  modalOpen.value = true
  if (id) {
    let v = cached
    vehModalLoading.value = true
    try {
      const { status, envelope } = await apiRequest<VehicleRowDto>(`/vehicles/${encodeURIComponent(id)}`)
      if (status === 200 && envelope.ok && envelope.data) {
        v = envelope.data
      }
    } catch {
      // fallback to cached row
    } finally {
      vehModalLoading.value = false
    }
    if (!v) {
      modalOpen.value = false
      return
    }
    const curM = v.active_maint || v.next_maint || null
    editingMaintPeriods.value = curM ? [curM] : []
    form.plate = v.plate
    form.model = v.model
    form.branch = v.branch || activeBr
    form.color = tri(v, 'color')
    form.seats = v.seats
    form.minLicense = v.minLicense
    form.odo = v.odo
    form.inspectionExpiry = v.inspection_expiry_date || addDaysIso(TODAY, 365)
    form.maintType = curM ? curM.type : ''
    form.maintFrom = curM ? curM.from : TODAY
    form.maintTo = curM ? curM.to : addDaysIso(TODAY, 2)
  } else {
    vehModalLoading.value = false
    editingMaintPeriods.value = []
    form.plate = ''
    form.model = ''
    form.branch = activeBr
    form.color = 'Trắng'
    form.seats = 7
    form.minLicense = 'B2'
    form.odo = 0
    form.inspectionExpiry = addDaysIso(TODAY, 365)
    form.maintType = ''
    form.maintFrom = TODAY
    form.maintTo = TODAY
  }
}

async function saveVeh(): Promise<void> {
  if (savingVeh.value || vehModalLoading.value) return
  if (!validateAll()) return
  const plate = form.plate.trim()
  const model = form.model.trim()
  const colorVal = form.color.trim() || 'Trắng'
  savingVeh.value = true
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
        current_odo_km: Number(form.odo) || 0,
        inspection_expiry_date: form.inspectionExpiry || ''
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
    emit('saved')
    toast('MSG-WEB-S09', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVeh.value = false
  }
}

defineExpose({
  openForVehicle
})
</script>
