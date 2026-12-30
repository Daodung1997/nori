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
                  @input="onModelInput(); touch('model')"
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
              <NoriNumberInput
                v-model="form.seats"
                :thousand-grouping="false"
                :max-integer-digits="3"
                class="input"
                :class="{ invalid: Boolean(err('seats')) }"
                data-testid="inp_veh_seats"
                :disabled="savingVeh"
                @input="onSeatsInput(); touch('seats')"
                @blur="touch('seats')"
              />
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
              <NoriNumberInput
                v-model="form.odo"
                class="input"
                :class="{ invalid: Boolean(err('odo')) }"
                data-testid="inp_veh_odo"
                :disabled="savingVeh"
                @input="touch('odo')"
                @blur="touch('odo')"
              />
              <div v-if="err('odo')" class="field-error">{{ err('odo') }}</div>
            </div>
            <div class="field">
              <div class="field-head">
                <label>{{ bi('Thời hạn đăng kiểm (Đến ngày)', '車検満了日', 'Inspection Expiry Date') }}</label>
                <div class="flex items-center gap-1 shrink-0">
                  <button
                    type="button"
                    class="nr-field-tag border border-blue-200 bg-blue-50 text-blue-700 hover:bg-blue-100"
                    :disabled="savingVeh"
                    @click="applyInspectionPresetMonths(6)"
                  >
                    +6T
                  </button>
                  <button
                    type="button"
                    class="nr-field-tag border border-blue-200 bg-blue-50 text-blue-700 hover:bg-blue-100"
                    :disabled="savingVeh"
                    @click="applyInspectionPresetMonths(12)"
                  >
                    +1N
                  </button>
                  <button
                    type="button"
                    class="nr-field-tag border border-blue-200 bg-blue-50 text-blue-700 hover:bg-blue-100"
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

          <!-- Tier 1: Physical Vehicle Fuel Type & Technical Suggested Default Norm (L/100km) -->
          <div class="mt-4 rounded-xl border border-amber-200/90 bg-amber-50/45 p-3.5 space-y-2.5" data-testid="sec_veh_fuel_norm">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <div class="font-extrabold text-[13.5px] text-amber-950">
                ⛽ {{ bi(
                  'Loại Nhiên liệu Vật lý & Định mức Tiêu hao Kỹ thuật Gợi ý',
                  '使用燃料種別・技術参考燃費基準（契約作成時の初期提案値）',
                  'Physical Fuel Type & Suggested Technical Consumption Norm'
                ) }}
              </div>
              <span class="badge warn text-[11px]">
                {{ form.fuelType === 'DIESEL'
                  ? bi(`🛢️ Dầu DO · Gợi ý ${form.fuelNorm} L/100km`, `🛢️ 軽油 · 参考 ${form.fuelNorm} L/100km`, `🛢️ Diesel · Suggested ${form.fuelNorm} L/100km`)
                  : bi(`⛽ Xăng · Gợi ý ${form.fuelNorm} L/100km`, `⛽ ガソリン · 参考 ${form.fuelNorm} L/100km`, `⛽ Gasoline · Suggested ${form.fuelNorm} L/100km`)
                }}
              </span>
            </div>

            <div class="form-grid">
              <div class="field">
                <label class="req">{{ bi('Loại nhiên liệu vật lý của xe', '車両の使用燃料種別', 'Vehicle Physical Fuel Type') }}</label>
                <select
                  v-model="form.fuelType"
                  class="input"
                  data-testid="sel_veh_fuel_type"
                  :disabled="savingVeh"
                >
                  <option value="GASOLINE">{{ bi('⛽ Xăng (Gasoline — RON 95)', '⛽ ガソリン (Gasoline)', '⛽ Gasoline (RON 95)') }}</option>
                  <option value="DIESEL">{{ bi('🛢️ Dầu DO (Diesel)', '🛢️ 軽油 (Diesel)', '🛢️ Diesel (DO)') }}</option>
                </select>
              </div>

              <div class="field">
                <label class="req">{{ bi('Định mức tiêu hao kỹ thuật gợi ý (L / 100km)', '技術参考燃費 (L / 100km)', 'Suggested Technical Norm (L / 100km)') }}</label>
                <NoriNumberInput
                  v-model="form.fuelNorm"
                  allow-decimal
                  class="input font-bold"
                  :class="{ invalid: Boolean(err('fuelNorm')) }"
                  data-testid="inp_veh_fuel_norm"
                  :disabled="savingVeh"
                  placeholder="VD: 13"
                  @input="fuelNormManuallyEdited = true; touch('fuelNorm')"
                  @blur="touch('fuelNorm')"
                />
                <div v-if="err('fuelNorm')" class="field-error">{{ err('fuelNorm') }}</div>
              </div>
            </div>

            <div class="text-[11.5px] text-slate-600 leading-relaxed">
              💡 {{ bi(
                'Master Xe chỉ lưu Loại nhiên liệu và Định mức kỹ thuật gợi ý ban đầu. Định mức tính tiền cam kết (Norm) được chốt độc lập trên từng Hợp đồng và Đơn giá Xăng/Dầu được quản lý theo Bảng giá từng tháng tại màn Báo cáo Thanh toán.',
                '車両マスタは燃料種別と初期参考燃費のみを保持します。請求用の契約燃費基準 (Norm) は各契約ごとに管理され、燃料単価は月次燃料単価テーブルで月別に管理されます。',
                'Vehicle Master stores only the physical fuel type and suggested technical norm. Committed billing Norm is locked per Contract, and fuel unit prices are managed per month in the Monthly Fuel Price Table.'
              ) }}
            </div>
          </div>

          <!-- Option 2 GPS Blackbox Linkage & Car Chassis Routing Profile Section -->
          <div class="mt-4 rounded-xl border border-blue-200/90 bg-slate-50/90 p-3.5 space-y-3" data-testid="sec_veh_option2_gps">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <div class="font-extrabold text-[13.5px] text-[#1E3A8A]">
                📡 {{ bi(
                  'Liên kết Định vị GPS & Cấu hình Dẫn đường Ô tô (Hỗ trợ Option 2)',
                  'GPS端末連携・車体ルートプロファイル設定（Option 2対応）',
                  'GPS Tracker Linkage & Car Chassis Routing Profile (Option 2 Ready)'
                ) }}
              </div>
              <span class="badge info text-[11px]">
                {{ form.gpsProvider === 'APP_ONLY'
                  ? bi('📱 Đang dùng GPS App Tài xế (0đ)', '📱 運転手アプリGPS（無料）', '📱 Driver App GPS (Free)')
                  : bi('📡 Đấu nối Hộp đen Hợp chuẩn', '📡 車載OBDブラックボックス連携', '📡 OBD Blackbox Linked')
                }}
              </span>
            </div>

            <div class="form-grid">
              <div class="field">
                <label>{{ bi('Nguồn / Hãng thiết bị GPS trên xe', '車両GPS取得元・車載器メーカー', 'Vehicle GPS Source / Tracker Vendor') }}</label>
                <select
                  v-model="form.gpsProvider"
                  class="input"
                  data-testid="sel_veh_gps_provider"
                  :disabled="savingVeh"
                  @change="onGpsProviderChange"
                >
                  <option value="APP_ONLY">{{ bi('📱 Chỉ dùng GPS App Tài xế (Mặc định Option 1)', '📱 運転手アプリGPSのみ（Option 1標準）', '📱 Driver App GPS Only (Option 1 Default)') }}</option>
                  <option value="VIETMAP_MOTRAK">{{ bi('📡 Hộp đen Vietmap Motrak / Vietmap GPS', '📡 Vietmap Motrak 車載GPS', '📡 Vietmap Motrak OBD GPS') }}</option>
                  <option value="BINH_ANH_BAGPS">{{ bi('📡 Hộp đen Bình Anh (BA GPS Hợp chuẩn)', '📡 Binh Anh (BA GPS) 車載器', '📡 Binh Anh (BA GPS) Blackbox') }}</option>
                  <option value="VIETTEL_VTRACKING">{{ bi('📡 Hộp đen Viettel vTracking', '📡 Viettel vTracking 車載器', '📡 Viettel vTracking Blackbox') }}</option>
                  <option value="OTHER_OBD">{{ bi('📡 Thiết bị OBD-II / Hộp đen hợp chuẩn khác', '📡 その他OBD-II車載GPS', '📡 Other Standard OBD-II Tracker') }}</option>
                </select>
              </div>

              <div class="field">
                <label>{{ bi('Nhóm thân xe dẫn đường & Độ cao gầm', '車体区分・最低地上高（冠水/通行規制判定）', 'Routing Chassis & Flood Clearance Profile') }}</label>
                <select
                  v-model="form.routingProfile"
                  class="input"
                  data-testid="sel_veh_routing_profile"
                  :disabled="savingVeh"
                  @change="routingProfileManuallyEdited = true"
                >
                  <option value="CAR_LOW_SEDAN">{{ bi('🚗 Sedan 4–5 chỗ gầm thấp (Ưu tiên né ngập cao nhất)', '🚗 セダン 4〜5席・低車高（冠水回避最優先）', '🚗 4–5 Seat Low Sedan (Strict Flood Avoidance)') }}</option>
                  <option value="CAR_SUV_MPV">{{ bi('🚙 SUV / MPV 7–9 chỗ gầm cao', '🚙 SUV / MPV 7〜9席・高車高', '🚙 7–9 Seat High-Clearance SUV / MPV') }}</option>
                  <option value="MINIBUS_16">{{ bi('🚐 Minibus 16 chỗ (Giới hạn chiều cao cầu/hầm 2.2m)', '🚐 ミニバス16席（高さ制限2.2m考慮）', '🚐 16-Seat Minibus (2.2m Overpass Limit)') }}</option>
                  <option value="COACH_29_45">{{ bi('🚌 Xe khách 29–45 chỗ (Luật cấm xe khách & tải cầu)', '🚌 大型バス29〜45席（バス通行止め規制適用）', '🚌 29–45 Seat Coach (Bus Hour/Weight Rules)') }}</option>
                </select>
              </div>

              <template v-if="form.gpsProvider !== 'APP_ONLY'">
                <div class="field">
                  <label class="req">{{ bi('Mã thiết bị Hộp đen / Số IMEI GPS', '車載GPS端末ID / IMEI番号', 'OBD Tracker Device ID / IMEI') }}</label>
                  <input
                    v-model="form.gpsDeviceId"
                    class="input font-mono"
                    :class="{ invalid: Boolean(err('gpsDeviceId')) }"
                    data-testid="inp_veh_gps_device_id"
                    :disabled="savingVeh"
                    placeholder="VD: 867123059912345"
                    maxlength="40"
                    @input="onGpsDeviceIdInput"
                    @blur="touch('gpsDeviceId')"
                  >
                  <div v-if="err('gpsDeviceId')" class="field-error">{{ err('gpsDeviceId') }}</div>
                </div>

                <div class="field">
                  <label>{{ bi('Số SIM 4G / Hạn cước Hộp đen (Tùy chọn)', '車載4G SIM番号・通信期限メモ（任意）', 'Tracker 4G SIM / Subscription Note (Optional)') }}</label>
                  <input
                    v-model="form.gpsSimNote"
                    class="input"
                    data-testid="inp_veh_gps_sim_note"
                    :disabled="savingVeh"
                    :placeholder="bi('VD: 0981234567 · Hạn cước 12/2027', '例: 0981234567 · 期限 2027/12', 'e.g. 0981234567 · Valid thru 12/2027')"
                    maxlength="80"
                  >
                </div>
              </template>
            </div>

            <label class="inline-flex items-center gap-2 text-[12.5px] font-semibold text-slate-700 cursor-pointer select-none pt-0.5">
              <input
                v-model="form.allowTollHighway"
                type="checkbox"
                class="w-4 h-4 accent-blue-600"
                data-testid="chk_veh_allow_toll"
                :disabled="savingVeh"
              >
              <span>{{ bi(
                'Cho phép dẫn đường qua Cao tốc thu phí / Xe đã dán thẻ ETC (VETC / ePass) — Bỏ tích để tự động tránh trạm thu phí trên Google Routes & Vietmap.',
                '有料高速道路・ETC（VETC/ePass）ルートを許可（オフにするとGoogle Routes / Vietmapで有料道路を自動回避）。',
                'Allow toll highways / ETC tag installed (VETC / ePass) — uncheck to pass avoidTolls to Google Routes & Vietmap.'
              ) }}</span>
            </label>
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
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import { useFormValidation } from '~/composables/useFormValidation'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { useNori } from '~/composables/useNori'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import type { LicenseClass, MaintType } from '~/types/nori'
import type {
  GpsProviderCode,
  MaintPeriodDto,
  VehicleRoutingProfile,
  VehicleRowDto
} from '~/types/vehicles'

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
const routingProfileManuallyEdited = ref(false)
const fuelNormManuallyEdited = ref(false)

function suggestFuelNormBySeats(seats: number): number {
  if (seats >= 29) return 22
  if (seats >= 12) return 14.5
  if (seats <= 5) return 9.5
  return 13
}

function suggestRoutingProfile(seats: number, modelName: string): VehicleRoutingProfile {
  if (seats >= 29) return 'COACH_29_45'
  if (seats >= 12) return 'MINIBUS_16'
  const up = modelName.toUpperCase()
  const isHighClearance = [
    'SUV', 'CROSS', 'CX-5', 'CX5', 'CX-8', 'CR-V', 'CRV', 'TUCSON', 'SANTAFE',
    'FORTUNER', 'EVEREST', 'INNOVA', 'CARNIVAL', 'XPANDER', 'VELOZ', 'LAND CRUISER'
  ].some(kw => up.includes(kw))
  return seats <= 5 && !isHighClearance ? 'CAR_LOW_SEDAN' : 'CAR_SUV_MPV'
}

const form = reactive({
  plate: '',
  model: '',
  branch: 'HN',
  color: 'Trắng',
  seats: 7,
  minLicense: 'B2' as LicenseClass,
  odo: 0,
  inspectionExpiry: addDaysIso(TODAY, 365),
  gpsProvider: 'APP_ONLY' as GpsProviderCode,
  gpsDeviceId: '',
  gpsSimNote: '',
  routingProfile: 'CAR_SUV_MPV' as VehicleRoutingProfile,
  allowTollHighway: true,
  fuelType: 'GASOLINE' as 'GASOLINE' | 'DIESEL',
  fuelNorm: 13,
  maintType: '' as MaintType,
  maintFrom: TODAY,
  maintTo: TODAY
})

type VehField = 'plate' | 'model' | 'seats' | 'odo' | 'fuelNorm' | 'gpsDeviceId' | 'maintFrom' | 'maintTo'

const { touch, err, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<VehField>(() => {
  const plate = form.plate.trim()
  const model = form.model.trim()
  const seatsNum = Number(form.seats)
  const odoNum = Number(form.odo)
  const normNum = Number(form.fuelNorm)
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
    fuelNorm: !Number.isFinite(normNum) || normNum <= 0 || normNum > 60
      ? bi('Định mức gợi ý phải trong khoảng 1–60 L/100km.', '参考燃費は1〜60 L/100kmで入力してください。', 'Suggested norm must be 1–60 L/100km.')
      : '',
    gpsDeviceId: form.gpsProvider !== 'APP_ONLY' && !form.gpsDeviceId.trim()
      ? msgText('MSG-COM-E02', ['Mã thiết bị Hộp đen / Số IMEI GPS', '車載GPS端末ID / IMEI', 'OBD Device ID / IMEI'])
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
  if (!routingProfileManuallyEdited.value) {
    form.routingProfile = suggestRoutingProfile(s, form.model)
  }
  if (!fuelNormManuallyEdited.value) {
    form.fuelNorm = suggestFuelNormBySeats(s)
  }
}

function onModelInput(): void {
  if (!routingProfileManuallyEdited.value) {
    form.routingProfile = suggestRoutingProfile(Number(form.seats) || 7, form.model)
  }
}

function onGpsProviderChange(): void {
  if (form.gpsProvider === 'APP_ONLY') {
    form.gpsDeviceId = ''
    form.gpsSimNote = ''
  } else {
    touch('gpsDeviceId')
  }
}

function onGpsDeviceIdInput(): void {
  touch('gpsDeviceId')
  const trimmed = form.gpsDeviceId.trim()
  if (!trimmed) return
  scheduleRemoteUniqueCheck(
    () => ({ gps_device_id: trimmed, exclude_vehicle_id: curVehId.value }),
    key => key === 'gps_device_id'
      ? {
          field: 'gpsDeviceId',
          text: bi(
            'Mã thiết bị Hộp đen / IMEI GPS này đã gắn cho một xe khác.',
            'この車載GPS端末ID（IMEI）は既に他の車両に登録されています。',
            'This OBD Device ID / IMEI is already linked to another vehicle.'
          )
        }
      : null
  )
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
    form.gpsProvider = (v.gps_provider as GpsProviderCode) || 'APP_ONLY'
    form.gpsDeviceId = v.gps_device_id || ''
    form.gpsSimNote = v.gps_sim_note || ''
    form.routingProfile = (v.routing_profile as VehicleRoutingProfile) || suggestRoutingProfile(v.seats, v.model)
    form.allowTollHighway = v.allow_toll_highway !== false
    form.fuelType = String(v.fuel_type || 'GASOLINE').toUpperCase() === 'DIESEL' ? 'DIESEL' : 'GASOLINE'
    form.fuelNorm = Number(v.fuel_norm_l_per_100km) > 0 ? Number(v.fuel_norm_l_per_100km) : suggestFuelNormBySeats(v.seats)
    routingProfileManuallyEdited.value = true
    fuelNormManuallyEdited.value = true
    form.maintType = curM ? curM.type : ''
    form.maintFrom = curM ? curM.from : TODAY
    form.maintTo = curM ? curM.to : addDaysIso(TODAY, 2)
  } else {
    vehModalLoading.value = false
    editingMaintPeriods.value = []
    routingProfileManuallyEdited.value = false
    fuelNormManuallyEdited.value = false
    form.plate = ''
    form.model = ''
    form.branch = activeBr
    form.color = 'Trắng'
    form.seats = 7
    form.minLicense = 'B2'
    form.odo = 0
    form.inspectionExpiry = addDaysIso(TODAY, 365)
    form.gpsProvider = 'APP_ONLY'
    form.gpsDeviceId = ''
    form.gpsSimNote = ''
    form.routingProfile = 'CAR_SUV_MPV'
    form.allowTollHighway = true
    form.fuelType = 'GASOLINE'
    form.fuelNorm = 13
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
        inspection_expiry_date: form.inspectionExpiry || '',
        gps_provider: form.gpsProvider,
        gps_device_id: form.gpsProvider === 'APP_ONLY' ? '' : form.gpsDeviceId.trim(),
        gps_sim_note: form.gpsProvider === 'APP_ONLY' ? '' : form.gpsSimNote.trim(),
        routing_profile: form.routingProfile,
        allow_toll_highway: form.allowTollHighway,
        fuel_type: form.fuelType,
        fuel_norm_l_per_100km: Number(form.fuelNorm) || 13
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
