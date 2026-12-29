<template>
  <main class="nr-page narrow">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_contract_form_title">
          {{ pageTitle }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn" data-testid="lnk_back_contracts" :to="backUrl">
        <ArrowLeft class="w-4 h-4 shrink-0" />
        <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
      </NuxtLink>
    </div>

    <div class="card card-pad nr-form-card flex flex-col gap-4">
      <div class="font-extrabold text-[15px] text-[#1E3A8A] border-b border-[var(--nr-border)] pb-2.5">
        {{ bi('Thông tin & Điều khoản Hợp đồng Thuê xe', '契約条件・配車設定', 'Rental Contract Terms & Pairing') }}
      </div>

      <NoriFormLoading :loading="loadingContract" :submitting="savingContract" :rows="5">
      <div class="form-grid">
        <div class="field">
          <label class="req">{{ bi('Loại khách hàng', '顧客種別', 'Customer Type') }}</label>
          <select v-model="form.cusType" class="input" data-testid="sel_cus_type" @change="onCusTypeChange">
            <option value="corp">{{ bi('🏢 Doanh nghiệp', '🏢 法人', '🏢 Corporate') }}</option>
            <option value="individual">{{ bi('👤 Cá nhân', '👤 個人', '👤 Individual') }}</option>
          </select>
        </div>

        <div class="field">
          <label class="req">{{ bi('Mô hình thuê', '契約形態', 'Rental Model') }}</label>
          <select v-model="form.model" class="input" data-testid="sel_cus_model" @change="autoFillTitle">
            <option value="fixed">{{ bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Monthly · Dedicated Car') }}</option>
            <option v-if="form.cusType !== 'individual'" value="shared">
              {{ bi('Thuê tháng · Xe chung phòng ban', '月極・部署共有', 'Monthly · Shared Car') }}
            </option>
            <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
          </select>
        </div>

        <div class="field full">
          <div class="field-head">
            <label class="req">{{ bi('Chọn Khách hàng / Công ty', '顧客・法人を選択', 'Select Customer / Company') }}</label>
            <NuxtLink to="/customers/form" class="text-[11.5px] font-bold leading-none">
              {{ bi('＋ Tạo Khách hàng mới', '＋ 新規顧客を作成', '+ New Customer') }}
            </NuxtLink>
          </div>
          <NoriMasterSelect
            v-model="form.profileCode"
            :fetch-page="cusProfileMasterLoader.fetchPage"
            :resolve-selected="cusProfileMasterLoader.resolveSelected"
            :fetch-key="form.cusType"
            :placeholder="bi('-- Chọn mã - tên khách hàng / công ty --', '-- 顧客・法人コードを選択 --', '-- Select customer / company --')"
            :search-placeholder="bi('Tìm theo mã, tên khách hàng, SĐT, email...', 'コード・名称・電話・メールで検索...', 'Search code, name, phone, email...')"
            test-id="sel_cus_profile"
            @change="onProfileMasterChange"
          />
        </div>

        <div v-if="isShared" class="field full">
          <label>{{ bi('Phòng ban áp dụng', '対象部署', 'Department') }}</label>
          <input
            v-model="form.sharedDept"
            class="input"
            data-testid="inp_shared_dept"
            :placeholder="bi('VD: Phòng Kinh doanh, Phòng Kỹ thuật', '例: 営業部・技術部', 'e.g. Sales Dept, Engineering Dept')"
            maxlength="100"
          >
        </div>

        <div class="field full">
          <label class="req">{{ bi('Tên gói Hợp đồng / Mô tả', '契約名称・パッケージ名', 'Contract Title / Package Name') }}</label>
          <input
            v-model="form.name"
            class="input"
            :class="{ invalid: Boolean(err('name')) }"
            data-testid="inp_cus_name"
            maxlength="150"
            @input="touch('name')"
            @blur="touch('name')"
          >
          <div v-if="err('name')" class="field-error">{{ err('name') }}</div>
        </div>

        <template v-if="!isSpot">
          <div class="field">
            <label class="req">{{ bi('Ngày bắt đầu HĐ', '契約開始日', 'Contract Start Date') }}</label>
            <NoriDatePicker
              v-model="form.contractStart"
              :invalid="Boolean(err('contractStart'))"
              test-id="inp_contract_start"
              @input="onContractStartInput(); touch('contractStart'); touch('contractEnd')"
              @blur="touch('contractStart')"
            />
            <div v-if="err('contractStart')" class="field-error">{{ err('contractStart') }}</div>
          </div>
          <div class="field">
            <label class="req">{{ bi('Ngày kết thúc HĐ', '契約終了日', 'Contract End Date') }}</label>
            <NoriDatePicker
              v-model="form.contractEnd"
              :invalid="Boolean(err('contractEnd'))"
              test-id="inp_contract_end"
              @input="touch('contractEnd')"
              @blur="touch('contractEnd')"
            />
            <div v-if="err('contractEnd')" class="field-error">{{ err('contractEnd') }}</div>
          </div>

          <div class="field full">
            <div class="field-head flex-wrap">
              <label class="req">{{ bi('Các ngày chạy cố định trong tuần', '運行曜日（複数選択可）', 'Operating Weekdays (Select Days)') }}</label>
              <div class="flex gap-1">
                <button type="button" class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100" @click="form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri']; touch('weekdays')">
                  {{ bi('T2 – T6', '月〜金', 'Mon – Fri') }}
                </button>
                <button type="button" class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100" @click="form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat']; touch('weekdays')">
                  {{ bi('T2 – T7', '月〜土', 'Mon – Sat') }}
                </button>
                <button type="button" class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100" @click="form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']; touch('weekdays')">
                  {{ bi('Cả tuần', '毎日', 'All Week') }}
                </button>
              </div>
            </div>
            <div class="flex gap-1.5 flex-wrap p-2.5 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-lg" data-testid="grp_weekdays">
              <label
                v-for="wd in WEEKDAYS_META"
                :key="wd.key"
                class="inline-flex items-center gap-1 px-2.5 py-1 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-xs font-bold"
              >
                <input v-model="form.weekdays" type="checkbox" :value="wd.key" class="accent-[var(--nr-primary)]" @change="touch('weekdays')">
                <span>{{ bi(wd.vi, wd.ja, wd.en) }}</span>
              </label>
            </div>
            <div v-if="err('weekdays')" class="field-error">{{ err('weekdays') }}</div>
          </div>

          <div class="field">
            <label class="req">{{ bi('Giờ đón cố định', '固定開始時刻', 'Fixed Start Time') }}</label>
            <NoriTimePicker
              v-model="form.fixedStart"
              :invalid="Boolean(err('fixedStart'))"
              test-id="inp_fixed_start"
              @input="touch('fixedStart'); touch('fixedEnd')"
              @blur="touch('fixedStart')"
            />
            <div v-if="err('fixedStart')" class="field-error">{{ err('fixedStart') }}</div>
          </div>
          <div class="field">
            <label class="req">{{ bi('Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time') }}</label>
            <NoriTimePicker
              v-model="form.fixedEnd"
              :invalid="Boolean(err('fixedEnd'))"
              test-id="inp_fixed_end"
              @input="touch('fixedEnd')"
              @blur="touch('fixedEnd')"
            />
            <div v-if="err('fixedEnd')" class="field-error">{{ err('fixedEnd') }}</div>
          </div>

          <div
            v-if="!editId && form.model === 'fixed'"
            class="field full rounded-lg border border-[#99F6E4] bg-[#F0FDFA] px-3 py-2 text-xs text-[#0F766E] font-medium"
            data-testid="msg_auto_gen_monthly"
          >
            📅 {{ bi(
              'Khi tạo mới hợp đồng cố định, hệ thống sẽ tự động sinh lịch chạy tháng theo các ngày và khung giờ đã chọn.',
              '新規固定契約を作成すると、選択した運行曜日・時間帯に基づいて月間配車スケジュールが自動生成されます。',
              'When creating a new dedicated contract, the monthly trip schedule is automatically generated for the selected weekdays and time slot.'
            ) }}
          </div>
        </template>

        <div v-if="isShared" class="field full">
          <label class="req">{{ bi('Người phê duyệt', '承認担当者', 'Approver') }}</label>
          <NoriMasterSelect
            v-model="form.approverId"
            :fetch-page="approverMasterLoader.fetchPage"
            :resolve-selected="approverMasterLoader.resolveSelected"
            :fetch-key="form.profileCode"
            :invalid="Boolean(err('approverId'))"
            :placeholder="bi('— Chọn người phê duyệt —', '— 承認担当者を選択 —', '— Select Approver —')"
            :search-placeholder="bi('Tìm họ tên, mã TK, SĐT, phòng ban...', '氏名・ID・電話・部署で検索...', 'Search name, ID, phone, dept...')"
            test-id="sel_cus_approver"
            @change="touch('approverId')"
            @blur="touch('approverId')"
          />
          <div v-if="err('approverId')" class="field-error">{{ err('approverId') }}</div>
          <div class="muted text-[11.5px] mt-1">
            🏢 {{ bi(
              `Áp dụng tự động cho ${activeCorpMemberCount} tài khoản nhân viên đang hoạt động của ${selectedProfileObj?.name || form.profileCode}.`,
              `法人 ${selectedProfileObj?.name || form.profileCode} の有効な社員アカウント ${activeCorpMemberCount}名 に自動適用されます。`,
              `Auto-applied to ${activeCorpMemberCount} active employee accounts of ${selectedProfileObj?.name || form.profileCode}.`
            ) }}
          </div>
        </div>

        <div v-if="!isSpot" class="field full">
          <label>{{ bi('Tài xế – Xe mặc định', '担当運転手・車両', 'Default Driver & Vehicle') }}</label>
          <NoriMasterSelect
            v-model="form.pairDriver"
            :fetch-page="pairDriverMasterLoader.fetchPage"
            :resolve-selected="pairDriverMasterLoader.resolveSelected"
            :fetch-key="`${form.contractStart}|${form.contractEnd}|${form.fixedStart}|${form.fixedEnd}|${form.weekdays.join(',')}|${form.model}`"
            :invalid="Boolean(err('pairDriver'))"
            :placeholder="bi('— Chưa gán tài xế —', '— 運転手未設定 —', '— No Driver Assigned —')"
            :search-placeholder="bi('Tìm mã, họ tên tài xế, SĐT, biển số xe...', 'ID・氏名・電話・ナンバーで検索...', 'Search driver ID, name, phone, plate...')"
            test-id="sel_pair_driver"
            @change="onPairDriverChange(); touch('pairDriver')"
            @blur="touch('pairDriver')"
          />
          <div v-if="err('pairDriver')" class="field-error">{{ err('pairDriver') }}</div>
        </div>

        <div v-if="!isShared" class="field full">
          <label :class="{ req: form.model === 'fixed' }">{{ isSpot ? bi('Tài khoản đại diện', '代表アカウント', 'Representative Account') : bi('Tài khoản sử dụng', '利用アカウント', 'Assigned Accounts') }}</label>
          <div class="flex gap-1.5 flex-wrap p-2.5 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-lg max-h-[170px] overflow-y-auto" data-testid="grp_linked_users">
            <label
              v-for="u in matchingCustomerUsers"
              :key="u.id"
              class="inline-flex items-center gap-1.5 px-2.5 py-1 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-[11.5px] font-semibold"
            >
              <input v-model="form.assignedUserIds" type="checkbox" :value="u.id" class="accent-[var(--nr-primary)]" @change="touch('assignedUserIds')">
              <span>👤 {{ u.name }} ({{ u.phone }})</span>
            </label>
          </div>
          <div v-if="err('assignedUserIds')" class="field-error">{{ err('assignedUserIds') }}</div>
        </div>

        <div class="field">
          <label>{{ bi('Định mức Km / ngày', '1日あたり基本距離上限 (km)', 'Daily Km Limit') }}</label>
          <input
            v-model.number="form.limitKm"
            type="number"
            class="input"
            :class="{ invalid: Boolean(err('limitKm')) }"
            data-testid="inp_limit_km"
            @input="onDailyLimitInput(); touch('limitKm')"
            @blur="touch('limitKm')"
          >
          <div v-if="err('limitKm')" class="field-error">{{ err('limitKm') }}</div>
        </div>
        <div class="field">
          <label>{{ bi('Đơn giá vượt Km (₫/km)', '超過距離単価 (₫/km)', 'Excess Km Rate (VND/km)') }}</label>
          <input
            v-model.number="form.overRate"
            type="number"
            class="input"
            :class="{ invalid: Boolean(err('overRate')) }"
            data-testid="inp_over_rate"
            @input="touch('overRate')"
            @blur="touch('overRate')"
          >
          <div v-if="err('overRate')" class="field-error">{{ err('overRate') }}</div>
        </div>

        <ContractBillingAndFuelSection
          v-if="!isSpot"
          :form="form"
          :fixed-start="form.fixedStart"
          :fixed-end="form.fixedEnd"
          :limit-km="form.limitKm"
          :standard-working-days="standardWorkingDays"
          :paired-vehicle-plate="pairedDriverVehicleMeta.plate"
          :paired-vehicle-fuel-type="pairedDriverVehicleMeta.fuelType"
          :paired-vehicle-suggested-norm="pairedDriverVehicleMeta.suggestedNorm"
          :latest-monthly-price="latestMonthlyFuelPrice"
          :revisions="fuelRevisions"
          @sync-monthly-from-daily="syncMonthlyFromDaily"
          @monthly-km-edited="monthlyKmManuallyEdited = true"
          @fuel-norm-edited="fuelNormManuallyEdited = true"
          @delete-revision="deleteFuelRevision"
        />

        <div class="field full">
          <label>{{ bi('Ghi chú hợp đồng', '契約備考', 'Contract Notes') }}</label>
          <textarea
            v-model="form.contractNote"
            class="input"
            data-testid="txa_contract_note"
            rows="3"
            :placeholder="bi('Nhập ghi chú về hợp đồng (điều khoản, thanh toán, phụ phí...)...', '契約に関する備考を入力（条件・請求・追加料金など）...', 'Enter contract notes (terms, billing, surcharges...)...')"
            maxlength="500"
          />
        </div>
      </div>
      </NoriFormLoading>

      <div class="nr-form-actions">
        <NuxtLink class="btn nr-btn-cancel" :to="backUrl">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_save_contract" :disabled="loadingContract || savingContract" @click="saveContract">
          <Loader2 v-if="savingContract" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{
            savingContract
              ? bi('Đang lưu...', '保存中...', 'Saving...')
              : (!editId && form.model === 'fixed'
                  ? bi('Lưu & Sinh lịch tháng', '保存して月間配車生成', 'Save & Gen Monthly')
                  : bi('Lưu Hợp đồng', '契約を保存', 'Save Contract'))
          }}</span>
        </button>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Loader2, Save, X } from 'lucide-vue-next'
import type { CustomerType, RentalModel } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import {
  createCustomerAccountMasterLoader,
  createCustomerMasterLoader,
  createDriverMasterLoader
} from '~/composables/useMasterSelectLoaders'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import ContractBillingAndFuelSection, {
  type LatestMonthlyFuelSnapshot
} from '~/components/contracts/ContractBillingAndFuelSection.vue'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect, { type MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'
import type { ContractFuelPriceMode, ContractFuelRevisionDto } from '~/types/billingReports'

interface ProfileOptionDto {
  id: string
  code: string
  name: string
  type: CustomerType
  primaryUserId: string
}

interface DriverOptionDto {
  id: string
  name: string
  license: string
  defaultVeh: string
  plate: string
  vehicleModel: string
  vehicleSeats?: number
  vehicleFuelType?: 'GASOLINE' | 'DIESEL' | string
  vehicleSuggestedNorm?: number
}

interface FixedContractSlotDto {
  id: string
  name: string
  start_date: string
  end_date: string
  weekdays: string[]
  fixed_start_time: string
  fixed_end_time: string
  paired_driver_id: string
  eff_vehicle_id: string
}

interface UserOptionDto {
  id: string
  role: string
  name: string
  phone: string
  dept_vi: string
  dept_ja: string
  dept_en: string
  companyCode: string
}

interface LoadedContractDto {
  id: string
  customer_code: string
  customer_type: CustomerType
  name: string
  model: RentalModel
  start_date: string
  end_date: string
  operating_weekdays: string[]
  fixed_start_time: string
  fixed_end_time: string
  target_dept: string
  approver_account_id?: string | null
  paired_driver_id?: string | null
  daily_km_limit: number
  monthly_km_limit?: number
  excess_km_rate_vnd: number
  cca_no?: string
  cutoff_start_day?: number
  cutoff_end_day?: number
  base_monthly_fee_vnd?: number
  overtime_hourly_rate_vnd?: number
  weekend_start_time?: string
  weekend_end_time?: string
  sunday_holiday_extra_km?: number
  sunday_sub_day_rate_vnd?: number
  national_holiday_rate_vnd?: number
  overnight_rate_vnd?: number
  vat_percent?: number
  paired_vehicle_id?: string | null
  paired_vehicle_plate?: string | null
  paired_vehicle_fuel_type?: string
  paired_vehicle_suggested_norm?: number
  fuel_norm_l_per_100km?: number
  fuel_price_mode?: ContractFuelPriceMode | string
  fixed_fuel_price_ex_vat_vnd?: number
  fuel_terms_note?: string
  fuel_revisions?: ContractFuelRevisionDto[]
  contract_note: string
  assigned_account_ids: string[]
}

const route = useRoute()
const router = useRouter()
const {
  TODAY,
  WEEKDAYS_META,
  bi,
  tri,
  msgText,
  toast,
  addMonthsIso
} = useNori()

const editId = computed(() => String(route.query.id || '').trim() || null)
const cloneId = computed(() => String(route.query.clone || '').trim() || null)
const presetCode = computed(() => String(route.query.code || '').trim().toUpperCase())
const backMode = computed(() => String(route.query.back || ''))

const profileList = ref<ProfileOptionDto[]>([])
const driverList = ref<DriverOptionDto[]>([])
const userList = ref<UserOptionDto[]>([])

const form = reactive({
  cusType: 'corp' as CustomerType,
  model: 'fixed' as RentalModel,
  profileCode: 'SAKURA-VN',
  sharedDept: '',
  name: '',
  contractStart: TODAY,
  contractEnd: addMonthsIso(TODAY, 12),
  weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'] as string[],
  fixedStart: '07:30',
  fixedEnd: '17:30',
  approverId: '',
  pairDriver: '',
  assignedUserIds: [] as string[],
  limitKm: 100,
  monthlyLimitKm: 2200,
  overRate: 15000,
  ccaNo: '',
  cutoffStartDay: 1,
  cutoffEndDay: 31,
  baseMonthlyFee: 34500000,
  overtimeHourlyRate: 94000,
  weekendStart: '08:00',
  weekendEnd: '17:00',
  sundayRate: 1470000,
  nationalHolidayRate: 1920000,
  overnightRate: 520000,
  vatPercent: 8,
  fuelNorm: 13,
  fuelPriceMode: 'MONTHLY_TABLE' as ContractFuelPriceMode,
  fixedFuelPriceExVat: 20843,
  fuelTermsNote: '',
  effectiveFromMonth: TODAY.slice(0, 7),
  contractNote: ''
})

const monthlyKmManuallyEdited = ref(false)
const fuelNormManuallyEdited = ref(false)
const fuelRevisions = ref<ContractFuelRevisionDto[]>([])
const loadedPairedDriverId = ref('')
const loadedPairedVehicleId = ref('')
const loadedPairedVehiclePlate = ref('')
const loadedPairedVehicleFuelType = ref<'GASOLINE' | 'DIESEL'>('GASOLINE')
const loadedPairedVehicleSuggestedNorm = ref(13)
const loadedScheduleKey = ref('')
const latestMonthlyFuelPrice = ref<LatestMonthlyFuelSnapshot>({
  billing_month: '2026-12',
  gasoline_price_ex_vat_vnd: 20843,
  diesel_price_ex_vat_vnd: 17850
})

const pairedDriverVehicleMeta = computed(() => {
  if (
    editId.value
    && form.pairDriver === loadedPairedDriverId.value
    && (loadedPairedVehicleId.value || loadedPairedVehiclePlate.value)
  ) {
    return {
      plate: loadedPairedVehiclePlate.value,
      fuelType: loadedPairedVehicleFuelType.value,
      suggestedNorm: loadedPairedVehicleSuggestedNorm.value
    }
  }
  const drv = driverList.value.find(d => d.id === form.pairDriver)
  return {
    plate: drv?.plate || '',
    fuelType: String(drv?.vehicleFuelType || 'GASOLINE').toUpperCase() === 'DIESEL' ? 'DIESEL' : 'GASOLINE',
    suggestedNorm: Number(drv?.vehicleSuggestedNorm) > 0 ? Number(drv?.vehicleSuggestedNorm) : 13
  }
})

function onPairDriverChange(): void {
  if (!editId.value && !fuelNormManuallyEdited.value) {
    form.fuelNorm = pairedDriverVehicleMeta.value.suggestedNorm
  }
}

function onContractStartInput(): void {
  if (!editId.value && form.contractStart && form.contractStart.length >= 7) {
    form.effectiveFromMonth = form.contractStart.slice(0, 7)
  }
}
const standardWorkingDays = computed(() => {
  if (form.weekdays.includes('sun')) return 30
  if (form.weekdays.includes('sat')) return 26
  return 22
})

function onDailyLimitInput(): void {
  if (!monthlyKmManuallyEdited.value) {
    form.monthlyLimitKm = Math.max(1, (Number(form.limitKm) || 100) * standardWorkingDays.value)
  }
}

function syncMonthlyFromDaily(): void {
  form.monthlyLimitKm = Math.max(1, (Number(form.limitKm) || 100) * standardWorkingDays.value)
  monthlyKmManuallyEdited.value = false
}

const pageTitle = computed(() => {
  if (editId.value) {
    return bi(`✏️ Chỉnh sửa Hợp đồng: ${editId.value}`, `✏️ 顧客契約を編集: ${editId.value}`, `✏️ Edit Customer Contract: ${editId.value}`)
  }
  if (cloneId.value) {
    return bi(`📋 Nhân bản Hợp đồng ${cloneId.value}`, `📋 契約 ${cloneId.value} を複製`, `📋 Clone Contract ${cloneId.value}`)
  }
  return bi('📝 Tạo Hợp đồng mới', '📝 新規契約を登録', '📝 New Contract')
})

const backUrl = computed(() => {
  if (backMode.value === 'detail') {
    const cc = form.profileCode || presetCode.value || 'SAKURA-VN'
    return `/customers/detail?code=${encodeURIComponent(cc)}`
  }
  return '/contracts'
})

const isSpot = computed(() => form.model === 'spot')
const isShared = computed(() => form.model === 'shared' && form.cusType !== 'individual')

const matchingProfiles = computed(() => profileList.value.filter(p => p.type === form.cusType))
const selectedProfileObj = computed(() =>
  profileList.value.find(p => p.code.toUpperCase() === form.profileCode.toUpperCase()) || null
)

const activeCorpMemberCount = computed(() =>
  userList.value.filter(u => u.companyCode.toUpperCase() === form.profileCode.toUpperCase()).length
)

const matchingApprovers = computed(() => {
  const all = userList.value.filter(u => u.role === 'R03')
  return form.profileCode
    ? all.filter(a => a.companyCode.toUpperCase() === form.profileCode.toUpperCase())
    : all
})

const matchingCustomerUsers = computed(() => {
  const p = selectedProfileObj.value
  if (!p) return []
  return userList.value.filter(
    u => u.companyCode.toUpperCase() === p.code.toUpperCase() || u.id === p.primaryUserId
  )
})

function autoFillTitle(): void {
  if (editId.value) return
  const p = selectedProfileObj.value
  if (!p) return
  const suffix = form.model === 'shared'
    ? bi('Xe chung phòng ban', '部署共有車両', 'Shared Car')
    : form.model === 'fixed'
      ? bi('Thuê tháng cố định', '月極専属車両', 'Dedicated Monthly')
      : bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental')
  form.name = `${p.name} — ${suffix}`
}

function onCusTypeChange(): void {
  if (form.cusType === 'individual' && form.model === 'shared') {
    form.model = 'fixed'
  }
  const first = matchingProfiles.value[0]
  form.profileCode = first ? first.code : ''
  onProfileChange()
}

function onProfileChange(): void {
  const p = selectedProfileObj.value
  form.approverId = matchingApprovers.value.length === 1 ? matchingApprovers.value[0]!.id : ''
  form.assignedUserIds = p && p.type === 'individual' && p.primaryUserId
    ? [p.primaryUserId]
    : (matchingCustomerUsers.value.length === 1 ? [matchingCustomerUsers.value[0]!.id] : [])
  autoFillTitle()
}

function onProfileMasterChange(code: string, opt: MasterSelectOption | null): void {
  if (opt && opt.meta) {
    const exists = profileList.value.some(p => p.code.toUpperCase() === code.toUpperCase())
    if (!exists) {
      profileList.value.unshift({
        id: String(opt.meta.id || ''),
        code,
        name: String(opt.meta.name || opt.label),
        type: (opt.meta.type === 'individual' ? 'individual' : 'corp') as CustomerType,
        primaryUserId: String(opt.meta.primaryUserId || '')
      })
    }
  }
  onProfileChange()
}

const cusProfileMasterLoader = createCustomerMasterLoader({
  profileType: () => form.cusType,
  valueField: 'code',
  showTypeIcon: true
})

const approverMasterLoader = createCustomerAccountMasterLoader({
  role: () => 'R03',
  companyCode: () => form.profileCode,
  status: () => 'active'
})

const pairDriverMasterLoader = createDriverMasterLoader({
  decorateOption: (d, base) => {
    const conflictNote = driverFixedConflictLabel(d.id)
    if (!conflictNote) return base
    return {
      ...base,
      badge: bi('Trùng khung giờ HĐ', '固定契約重複', 'Contract Overlap'),
      badgeTone: 'warn',
      sublabel: `${base.sublabel || ''}${conflictNote}`
    }
  }
})

const loadingContract = ref(false)
const savingContract = ref(false)

async function initForm(): Promise<void> {
  loadingContract.value = true
  try {
    const { status, envelope } = await apiRequest<{
      today?: string
      profiles: ProfileOptionDto[]
      drivers: DriverOptionDto[]
      users: UserOptionDto[]
      fixed_contracts?: FixedContractSlotDto[]
      latest_monthly_fuel_price?: LatestMonthlyFuelSnapshot
    }>('/contracts/form-options')
    if (status === 200 && envelope.ok && envelope.data) {
      profileList.value = envelope.data.profiles
      driverList.value = envelope.data.drivers
      userList.value = envelope.data.users
      fixedContractList.value = envelope.data.fixed_contracts || []
      if (envelope.data.latest_monthly_fuel_price) {
        latestMonthlyFuelPrice.value = envelope.data.latest_monthly_fuel_price
      }
    }

    const srcId = editId.value || cloneId.value
    if (srcId) {
      const res = await apiRequest<LoadedContractDto>(`/contracts/${encodeURIComponent(srcId)}`)
      if (res.status === 200 && res.envelope.ok && res.envelope.data) {
        const c = res.envelope.data
        form.cusType = c.customer_type || 'corp'
        form.profileCode = c.customer_code
        form.name = cloneId.value ? `${c.name} (${bi('Xe bổ sung', '追加車両', 'Extra Vehicle')})` : c.name
        form.model = c.model
        form.sharedDept = c.target_dept || ''
        form.limitKm = c.daily_km_limit
        form.monthlyLimitKm = c.monthly_km_limit && c.monthly_km_limit > 0
          ? c.monthly_km_limit
          : (c.daily_km_limit * (c.operating_weekdays?.includes('sat') ? 26 : 22))
        monthlyKmManuallyEdited.value = true
        form.overRate = c.excess_km_rate_vnd
        form.ccaNo = cloneId.value ? '' : (c.cca_no || '')
        form.cutoffStartDay = c.cutoff_start_day || 1
        form.cutoffEndDay = c.cutoff_end_day || 31
        form.baseMonthlyFee = c.base_monthly_fee_vnd ?? 34500000
        form.overtimeHourlyRate = c.overtime_hourly_rate_vnd ?? 94000
        form.weekendStart = c.weekend_start_time || '08:00'
        form.weekendEnd = c.weekend_end_time || '17:00'
        form.sundayRate = c.sunday_sub_day_rate_vnd ?? 1470000
        form.nationalHolidayRate = c.national_holiday_rate_vnd ?? 1920000
        form.overnightRate = c.overnight_rate_vnd ?? 520000
        form.vatPercent = c.vat_percent ?? 8
        form.fuelNorm = Number(c.fuel_norm_l_per_100km) > 0
          ? Number(c.fuel_norm_l_per_100km)
          : (Number(c.paired_vehicle_suggested_norm) > 0 ? Number(c.paired_vehicle_suggested_norm) : 13)
        fuelNormManuallyEdited.value = true
        form.fuelPriceMode = c.fuel_price_mode === 'CONTRACT_FIXED' ? 'CONTRACT_FIXED' : 'MONTHLY_TABLE'
        form.fixedFuelPriceExVat = Number(c.fixed_fuel_price_ex_vat_vnd) > 0
          ? Number(c.fixed_fuel_price_ex_vat_vnd)
          : 20843
        form.fuelTermsNote = c.fuel_terms_note || ''
        fuelRevisions.value = cloneId.value ? [] : (c.fuel_revisions || [])
        form.effectiveFromMonth = cloneId.value
          ? TODAY.slice(0, 7)
          : (fuelRevisions.value[0]?.effective_month || TODAY.slice(0, 7))
        form.approverId = c.approver_account_id || ''
        form.pairDriver = c.paired_driver_id || ''
        loadedPairedDriverId.value = cloneId.value ? '' : (c.paired_driver_id || '')
        loadedPairedVehicleId.value = cloneId.value ? '' : (c.paired_vehicle_id || '')
        loadedPairedVehiclePlate.value = cloneId.value ? '' : (c.paired_vehicle_plate || '')
        loadedPairedVehicleFuelType.value = String(c.paired_vehicle_fuel_type || 'GASOLINE').toUpperCase() === 'DIESEL'
          ? 'DIESEL'
          : 'GASOLINE'
        loadedPairedVehicleSuggestedNorm.value = Number(c.paired_vehicle_suggested_norm) > 0
          ? Number(c.paired_vehicle_suggested_norm)
          : 13
        form.assignedUserIds = [...(c.assigned_account_ids || [])]
        form.contractStart = cloneId.value ? TODAY : (c.start_date || TODAY)
        form.contractEnd = cloneId.value ? addMonthsIso(TODAY, 12) : (c.end_date || '2027-06-30')
        form.weekdays = c.operating_weekdays?.length ? [...c.operating_weekdays] : ['mon', 'tue', 'wed', 'thu', 'fri']
        form.fixedStart = c.fixed_start_time || '07:30'
        form.fixedEnd = c.fixed_end_time || '17:30'
        loadedScheduleKey.value = cloneId.value
          ? ''
          : `${form.model}|${form.contractStart}|${form.contractEnd}|${form.fixedStart}|${form.fixedEnd}|${[...form.weekdays].sort().join(',')}`
        form.contractNote = c.contract_note || ''
        return
      }
    }

    const presetProf = presetCode.value
      ? profileList.value.find(p => p.code.toUpperCase() === presetCode.value) || null
      : null
    form.cusType = presetProf ? presetProf.type : 'corp'
    form.profileCode = presetProf ? presetProf.code : (matchingProfiles.value[0]?.code || 'SAKURA-VN')
    onProfileChange()
    const freeDrv = driverList.value.find(d => Boolean(d.defaultVeh) && !findFixedPairConflict(d.id))
      || driverList.value.find(d => !findFixedPairConflict(d.id))
    form.pairDriver = freeDrv ? freeDrv.id : ''
    form.fuelNorm = pairedDriverVehicleMeta.value.suggestedNorm
    form.effectiveFromMonth = (form.contractStart || TODAY).slice(0, 7)
  } catch {
    // handled by apiRequest
  } finally {
    loadingContract.value = false
  }
}

onMounted(() => {
  void initForm()
})

const fixedContractList = ref<FixedContractSlotDto[]>([])

function findFixedPairConflict(driverId: string): FixedContractSlotDto | null {
  if (!driverId || form.model !== 'fixed') return null
  if (editId.value && driverId === loadedPairedDriverId.value) {
    const curKey = `${form.model}|${form.contractStart}|${form.contractEnd}|${form.fixedStart}|${form.fixedEnd}|${[...form.weekdays].sort().join(',')}`
    if (curKey === loadedScheduleKey.value) return null
  }
  const drv = driverList.value.find(d => d.id === driverId)
  const vehId = drv?.defaultVeh || ''
  const sd = form.contractStart || TODAY
  const ed = form.contractEnd || sd
  const fst = form.fixedStart || '07:30'
  const fet = form.fixedEnd || '17:30'
  if (ed < sd || fet <= fst) return null

  for (const ct of fixedContractList.value) {
    if (editId.value && ct.id === editId.value) continue
    const sameDrv = ct.paired_driver_id === driverId
    const sameVeh = Boolean(vehId && ct.eff_vehicle_id && ct.eff_vehicle_id === vehId)
    if (!sameDrv && !sameVeh) continue
    if (ct.end_date < sd || ct.start_date > ed) continue
    if (!(fst < ct.fixed_end_time && fet > ct.fixed_start_time)) continue
    const sharedDay = !form.weekdays.length
      || !ct.weekdays.length
      || form.weekdays.some(w => ct.weekdays.includes(w))
    if (!sharedDay) continue
    return ct
  }
  return null
}

function driverFixedConflictLabel(driverId: string): string {
  const hit = findFixedPairConflict(driverId)
  if (!hit) return ''
  return ` [⛔ ${bi(`Đang gắn HĐ cố định ${hit.id}`, `固定契約 ${hit.id} 割当済`, `Bound to Fixed ${hit.id}`)}]`
}

type ContractField = 'name' | 'contractStart' | 'contractEnd' | 'weekdays' | 'fixedStart' | 'fixedEnd' | 'approverId' | 'pairDriver' | 'assignedUserIds' | 'limitKm' | 'overRate'

const { touch, err, validateAll } = useFormValidation<ContractField>(() => {
  const nonSpot = form.model !== 'spot'
  const lim = Number(form.limitKm)
  const rate = Number(form.overRate)
  const pairHit = findFixedPairConflict(form.pairDriver)
  return {
    name: !form.name.trim()
      ? msgText('MSG-COM-E02', ['Tên gói hợp đồng', '契約プラン名', 'Contract Package Name'])
      : '',
    contractStart: nonSpot && !form.contractStart
      ? msgText('MSG-COM-E02', ['Ngày bắt đầu hợp đồng', '契約開始日', 'Contract Start Date'])
      : '',
    contractEnd: nonSpot
      ? (!form.contractEnd
          ? msgText('MSG-COM-E02', ['Ngày kết thúc hợp đồng', '契約終了日', 'Contract End Date'])
          : (form.contractStart && form.contractEnd < form.contractStart
              ? bi('Ngày kết thúc phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
              : ''))
      : '',
    weekdays: nonSpot && !form.weekdays.length
      ? msgText('MSG-COM-E02', ['Ngày chạy trong tuần', '運行曜日', 'Operating Weekdays'])
      : '',
    fixedStart: nonSpot && !form.fixedStart
      ? msgText('MSG-COM-E02', ['Giờ đón cố định', '固定開始時刻', 'Fixed Start Time'])
      : '',
    fixedEnd: nonSpot
      ? (!form.fixedEnd
          ? msgText('MSG-COM-E02', ['Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time'])
          : (form.fixedStart && form.fixedEnd <= form.fixedStart
              ? bi('Giờ kết thúc phải lớn hơn giờ bắt đầu.', '終了時刻は開始時刻より後にしてください。', 'End time must be after start time.')
              : ''))
      : '',
    approverId: form.model === 'shared' && !form.approverId
      ? msgText('MSG-COM-E02', ['Người phê duyệt xe dùng chung', '共用車承認者', 'Shared-Car Approver'])
      : '',
    pairDriver: pairHit
      ? bi(
          `Tài xế / Xe này đã gắn cố định cho hợp đồng ${pairHit.id} (${pairHit.name}) khung giờ ${pairHit.fixed_start_time}–${pairHit.fixed_end_time}.`,
          `この運転手・車両は固定契約 ${pairHit.id}（${pairHit.fixed_start_time}–${pairHit.fixed_end_time}）に既に割り当てられています。`,
          `This driver/vehicle is already bound to fixed contract ${pairHit.id} (${pairHit.fixed_start_time}–${pairHit.fixed_end_time}).`
        )
      : '',
    assignedUserIds: form.model === 'fixed' && !form.assignedUserIds.length
      ? msgText('MSG-COM-E02', ['Người sử dụng xe cố định', '固定車利用者', 'Assigned User(s)'])
      : '',
    limitKm: Number.isNaN(lim) || lim <= 0
      ? bi('Định mức Km phải lớn hơn 0.', '距離上限は1以上で入力してください。', 'Daily Km limit must be greater than 0.')
      : '',
    overRate: Number.isNaN(rate) || rate < 0
      ? bi('Đơn giá vượt Km không được âm.', '超過単価は0以上で入力してください。', 'Excess Km rate cannot be negative.')
      : ''
  }
})

async function saveContract(): Promise<void> {
  if (savingContract.value || loadingContract.value) return
  if (!validateAll()) return
  const p = selectedProfileObj.value
  if (!p) return
  const name = form.name.trim()
  const pairedDrvObj = form.model !== 'spot' && form.pairDriver
    ? driverList.value.find(d => d.id === form.pairDriver) || null
    : null
  const pairedVehId = (
    editId.value
    && form.pairDriver === loadedPairedDriverId.value
    && loadedPairedVehicleId.value
  )
    ? loadedPairedVehicleId.value
    : (pairedDrvObj ? pairedDrvObj.defaultVeh : '')

  savingContract.value = true
  try {
    markLocalSyncActivity()
    const isCreatingNew = !editId.value
    const path = editId.value ? `/contracts/${encodeURIComponent(editId.value)}` : '/contracts'
    const method = editId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest<{
      contract_id?: string
      generated_count?: number
      generated_month?: string
    }>(path, {
      method,
      body: {
        customer_profile_id: p.id,
        name,
        rental_model: form.model.toUpperCase(),
        start_date: form.model === 'spot' ? TODAY : form.contractStart,
        end_date: form.model === 'spot' ? addMonthsIso(TODAY, 12) : form.contractEnd,
        operating_weekdays: form.model === 'spot' ? [] : [...form.weekdays],
        fixed_start_time: form.model === 'spot' ? '07:30' : form.fixedStart,
        fixed_end_time: form.model === 'spot' ? '17:30' : form.fixedEnd,
        target_dept: form.model === 'shared' ? form.sharedDept.trim() : '',
        approver_account_id: form.model === 'shared' ? (form.approverId || undefined) : undefined,
        paired_driver_id: form.model === 'spot' ? undefined : (form.pairDriver || undefined),
        paired_vehicle_id: pairedVehId || undefined,
        km_calc_mode: form.model === 'spot' ? 'DAILY' : 'MONTHLY_POOL',
        daily_km_limit: Number(form.limitKm) || 100,
        monthly_km_limit: form.model === 'spot' ? 0 : (Number(form.monthlyLimitKm) || ((Number(form.limitKm) || 100) * standardWorkingDays.value)),
        excess_km_rate_vnd: Number(form.overRate) || 15000,
        cca_no: form.ccaNo.trim() || undefined,
        cutoff_start_day: Number(form.cutoffStartDay) || 1,
        cutoff_end_day: Number(form.cutoffEndDay) || 31,
        base_monthly_fee_vnd: Math.max(0, Number(form.baseMonthlyFee) || 0),
        overtime_hourly_rate_vnd: Math.max(0, Number(form.overtimeHourlyRate) || 0),
        weekend_start_time: form.weekendStart || '08:00',
        weekend_end_time: form.weekendEnd || '17:00',
        sunday_sub_day_rate_vnd: Math.max(0, Number(form.sundayRate) || 0),
        national_holiday_rate_vnd: Math.max(0, Number(form.nationalHolidayRate) || 0),
        overnight_rate_vnd: Math.max(0, Number(form.overnightRate) || 0),
        vat_percent: Number(form.vatPercent) >= 0 ? Number(form.vatPercent) : 8,
        fuel_norm_l_per_100km: Number(form.fuelNorm) > 0 ? Number(form.fuelNorm) : 13,
        fuel_price_mode: form.fuelPriceMode,
        fixed_fuel_price_ex_vat_vnd: form.fuelPriceMode === 'CONTRACT_FIXED' ? Math.max(0, Math.round(Number(form.fixedFuelPriceExVat) || 0)) : 0,
        fuel_terms_note: form.fuelTermsNote.trim(),
        effective_from_month: form.effectiveFromMonth || TODAY.slice(0, 7),
        contract_note: form.contractNote.trim(),
        assigned_account_ids: form.model === 'shared' ? [] : [...form.assignedUserIds]
      }
    })
    if (status !== 200 || !envelope.ok) {
      touch('pairDriver')
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
      return
    }

    let generatedCount = typeof envelope.data?.generated_count === 'number' ? envelope.data.generated_count : undefined
    const targetYm = (form.contractStart && form.contractStart > TODAY ? form.contractStart : TODAY).slice(0, 7)
    let generatedYm = envelope.data?.generated_month || targetYm

    if (isCreatingNew && form.model === 'fixed' && generatedCount === undefined && envelope.data?.contract_id) {
      try {
        const genRes = await apiRequest<{ generated_count: number }>(
          `/contracts/${encodeURIComponent(envelope.data.contract_id)}/generate-monthly-bookings`,
          { method: 'POST', body: { year_month: targetYm } }
        )
        if (genRes.status === 200 && genRes.envelope.ok && genRes.envelope.data) {
          generatedCount = genRes.envelope.data.generated_count
          generatedYm = targetYm
        }
      } catch { /* Ignore fallback generation outside month */ }
    }

    const extraQuery: Record<string, string> = { saved_contract: '1' }
    if (isCreatingNew && typeof generatedCount === 'number' && generatedCount > 0) {
      extraQuery.generated = String(generatedCount)
      extraQuery.ym = generatedYm
    }

    if (backMode.value === 'detail') {
      await router.push({ path: '/customers/detail', query: { code: p.code, ...extraQuery } })
    } else {
      await router.push({ path: '/contracts', query: extraQuery })
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingContract.value = false
  }
}

async function deleteFuelRevision(effectiveMonth: string): Promise<void> {
  if (!editId.value || fuelRevisions.value.length <= 1) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(
      `/contracts/${encodeURIComponent(editId.value)}/fuel-revisions/${encodeURIComponent(effectiveMonth)}`,
      { method: 'DELETE' }
    )
    if (status === 200 && envelope.ok) {
      fuelRevisions.value = fuelRevisions.value.filter(r => r.effective_month !== effectiveMonth)
      if (fuelRevisions.value[0]) {
        const latest = fuelRevisions.value[0]
        form.effectiveFromMonth = latest.effective_month
        form.fuelNorm = latest.fuel_norm_l_per_100km
        form.fuelPriceMode = latest.fuel_price_mode === 'CONTRACT_FIXED' ? 'CONTRACT_FIXED' : 'MONTHLY_TABLE'
        form.fixedFuelPriceExVat = latest.fixed_fuel_price_ex_vat_vnd || 0
        form.fuelTermsNote = latest.note || ''
      }
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
