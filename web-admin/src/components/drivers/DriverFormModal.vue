<template>
  <div
    v-if="open"
    class="nr-modal-backdrop"
    data-testid="dlg_driver_form"
    @click.self="!savingDrv && emit('close')"
  >
    <div class="nr-modal nr-modal-lg">
      <div class="nr-modal-head">
        <div class="nr-modal-title">
          <span class="nr-modal-icon">
            <UserCheck class="w-5 h-5" />
          </span>
          <div class="min-w-0">
            <div>{{ driverId ? bi('Chỉnh sửa Hồ sơ Tài xế', '運転手情報の編集', 'Edit Driver Profile') : bi('Thêm Tài xế mới', '新規運転手の登録', 'Add New Driver') }}</div>
            <div class="nr-modal-sub">{{ bi('Cấp tài khoản đăng nhập Driver App, hạng bằng lái và xe mặc định', '運転手アプリ認証・免許区分・標準車両を設定', 'Configure Driver App login, license class, and paired vehicle') }}</div>
          </div>
        </div>
        <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingDrv" @click="emit('close')">
          <X class="w-4 h-4" />
        </button>
      </div>
      <div class="nr-modal-body">
        <NoriFormLoading :loading="drvModalLoading" :submitting="savingDrv" :rows="5">
          <div class="form-grid">
            <div class="field">
              <label class="req">{{ bi('Họ tên Tài xế', '運転手氏名', 'Driver Full Name') }}</label>
              <input
                v-model="drvForm.name"
                class="input"
                :class="{ invalid: Boolean(err('name')) }"
                data-testid="inp_drv_name"
                :disabled="savingDrv"
                placeholder="VD: Nguyễn Văn Hùng"
                maxlength="100"
                @input="touch('name')"
                @blur="touch('name')"
              >
              <div v-if="err('name')" class="field-error">{{ err('name') }}</div>
            </div>
            <div class="field">
              <label class="req">{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</label>
              <input
                v-model="drvForm.phone"
                class="input"
                :class="{ invalid: Boolean(err('phone')) }"
                data-testid="inp_drv_phone"
                :disabled="savingDrv"
                placeholder="0912345001"
                maxlength="11"
                @input="onDrvContactInput('phone')"
                @blur="touch('phone')"
              >
              <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
            </div>
            <div class="field">
              <label class="req">{{ bi('Email', 'メールアドレス', 'Email') }}</label>
              <input
                v-model="drvForm.email"
                type="email"
                class="input"
                :class="{ invalid: Boolean(err('email')) }"
                data-testid="inp_drv_email"
                :disabled="savingDrv"
                placeholder="driver@nori-car.vn"
                maxlength="100"
                @input="onDrvContactInput('email')"
                @blur="touch('email')"
              >
              <div v-if="err('email')" class="field-error">{{ err('email') }}</div>
            </div>
            <div class="field">
              <div class="flex items-center justify-between gap-2">
                <label>{{ driverId ? bi('Đổi mật khẩu (Tùy chọn)', 'パスワード変更（任意）', 'Change Password (Optional)') : bi('Mật khẩu khởi tạo lần đầu', '初期パスワード', 'Initial Password') }}</label>
                <button
                  type="button"
                  class="text-[11.5px] font-bold text-[#1D4ED8] hover:underline bg-transparent border-0 p-0 cursor-pointer"
                  data-testid="btn_gen_drv_pw"
                  :disabled="savingDrv"
                  @click="fillRandomDrvPassword"
                >
                  🎲 {{ bi('Tự sinh', '自動生成', 'Auto-gen') }}
                </button>
              </div>
              <div class="nr-pw-wrap">
                <input
                  v-model="drvForm.password"
                  :type="showDrvPw ? 'text' : 'password'"
                  class="input !pr-10"
                  :class="{ invalid: Boolean(err('password')) }"
                  data-testid="inp_drv_password"
                  :disabled="savingDrv"
                  :placeholder="driverId ? bi('Để trống nếu giữ nguyên mật khẩu', '変更しない場合は空欄', 'Leave blank to keep current password') : bi('Để trống tự sinh & gửi qua Email', '空欄で自動生成・メール送信', 'Leave blank to auto-generate & email')"
                  maxlength="64"
                  @input="touch('password')"
                  @blur="touch('password')"
                >
                <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showDrvPw = !showDrvPw">
                  {{ showDrvPw ? '🙈' : '👁' }}
                </button>
              </div>
              <div v-if="err('password')" class="field-error">{{ err('password') }}</div>
              <div v-else-if="!driverId" class="text-[11px] text-[#0F766E] font-medium">
                📧 {{ bi('Tự động gửi SĐT/Email & mật khẩu lần đầu tới Email tài xế.', 'メールアドレス宛にログイン情報と初期パスワードを送信します。', 'Credentials & initial password will be emailed automatically.') }}
              </div>
            </div>
            <div class="field">
              <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
              <NoriMasterSelect
                v-model="drvForm.branch"
                :fetch-page="activeBranchLoader.fetchPage"
                :resolve-selected="activeBranchLoader.resolveSelected"
                :disabled="savingDrv"
                :clearable="false"
                :placeholder="bi('-- Chọn chi nhánh --', '-- 拠点を選択 --', '-- Select branch --')"
                :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称で検索...', 'Search branch code, name...')"
                test-id="sel_drv_form_branch"
              />
            </div>
            <div class="field">
              <label>{{ bi('Hạng bằng lái', '免許区分', 'License Class') }}</label>
              <select v-model="drvForm.license" class="input" data-testid="sel_drv_license" :disabled="savingDrv" @change="touch('defaultVeh')">
                <option value="B2">{{ bi('Hạng B2', '免許 B2', 'Class B2') }}</option>
                <option value="C">{{ bi('Hạng C', '免許 C', 'Class C') }}</option>
                <option value="D">{{ bi('Hạng D', '免許 D', 'Class D') }}</option>
                <option value="D2">{{ bi('Hạng D2', '免許 D2', 'Class D2') }}</option>
                <option value="E">{{ bi('Hạng E', '免許 E', 'Class E') }}</option>
              </select>
            </div>
            <div class="field">
              <label>{{ bi('Xe mặc định', '標準車両', 'Default Vehicle') }}</label>
              <NoriMasterSelect
                v-model="drvForm.defaultVeh"
                :fetch-page="vehicleMasterLoader.fetchPage"
                :resolve-selected="vehicleMasterLoader.resolveSelected"
                :invalid="Boolean(err('defaultVeh'))"
                :disabled="savingDrv"
                :placeholder="`— ${bi('Chưa gán xe cố định', '担当車両なし', 'No Default Vehicle')} —`"
                :search-placeholder="bi('Tìm biển số, dòng xe, mã xe...', '車両番号・車種・IDで検索...', 'Search plate, model, vehicle ID...')"
                test-id="sel_drv_def_veh"
                @change="onDefaultVehMasterChange"
                @blur="touch('defaultVeh')"
              />
              <div v-if="err('defaultVeh')" class="field-error">{{ err('defaultVeh') }}</div>
            </div>
            <div class="field">
              <label>{{ bi('Ngôn ngữ App', 'アプリ言語', 'App Language') }}</label>
              <select v-model="drvForm.appLang" class="input" data-testid="sel_drv_app_lang" :disabled="savingDrv">
                <option value="vi">🇻🇳 Tiếng Việt</option>
                <option value="ja">🇯🇵 日本語</option>
                <option value="en">🇬🇧 English</option>
              </select>
            </div>
            <div class="field full">
              <label>{{ bi('Ngoại ngữ giao tiếp', '対応言語', 'Spoken Languages') }}</label>
              <div class="flex gap-2.5 flex-wrap p-3 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-lg" data-testid="chk_drv_langs">
                <label
                  v-for="sk in LANG_SKILLS"
                  :key="sk.code"
                  class="inline-flex items-center gap-1.5 px-3 py-1.5 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-[12.5px] font-semibold"
                >
                  <input v-model="drvForm.langs" type="checkbox" :value="sk.code" :disabled="savingDrv" class="accent-[var(--nr-primary)]">
                  <span>{{ sk.flag }} {{ bi(sk.vi, sk.ja, sk.en) }} ({{ sk.code }})</span>
                </label>
              </div>
            </div>
          </div>
        </NoriFormLoading>
      </div>
      <div class="nr-modal-foot">
        <button type="button" class="btn nr-btn-cancel" data-testid="btn_drv_cancel" :disabled="savingDrv" @click="emit('close')">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
        </button>
        <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_drv_save" :disabled="drvModalLoading || savingDrv" @click="saveDrv">
          <Loader2 v-if="savingDrv" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingDrv ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu hồ sơ Tài xế', '運転手を保存', 'Save Driver') }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { reactive, ref, watch } from 'vue'
import { Loader2, Save, UserCheck, X } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect, { type MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import { useFormValidation } from '~/composables/useFormValidation'
import { createBranchMasterLoader, createVehicleMasterLoader } from '~/composables/useMasterSelectLoaders'
import { useNori } from '~/composables/useNori'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import type { DriverRowDto } from '~/types/drivers'
import type { LicenseClass, NoriLang } from '~/types/nori'

const props = defineProps<{
  open: boolean
  driverId: string | null
  cachedDriver: DriverRowDto | null
  defaultBranchCode: string
}>()

const emit = defineEmits<{
  'close': []
  'saved': []
}>()

const {
  LANG_SKILLS,
  bi,
  msgText,
  toast,
  canDrive,
  generateInitialPassword,
  toastAccountEmailNotice
} = useNori()

const activeBranchLoader = createBranchMasterLoader({ activeOnly: true, valueField: 'code' })
const vehicleMasterLoader = createVehicleMasterLoader()
const selectedDefaultVehMinLic = ref<LicenseClass | null>(null)

const drvModalLoading = ref(false)
const savingDrv = ref(false)
const showDrvPw = ref(false)

const drvForm = reactive({
  name: '',
  phone: '',
  email: '',
  password: '',
  branch: 'HN',
  license: 'B2' as LicenseClass,
  defaultVeh: '',
  appLang: 'vi' as NoriLang,
  langs: ['VI'] as string[]
})

type DrvField = 'name' | 'phone' | 'email' | 'password' | 'defaultVeh'

const { touch, err, setRemoteError, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<DrvField>(() => {
  const name = drvForm.name.trim()
  const phone = drvForm.phone.trim()
  const cleanPhone = phone.replace(/[-\s]/g, '')
  const email = drvForm.email.trim()
  const pw = drvForm.password
  const selVehMinLic = drvForm.defaultVeh ? selectedDefaultVehMinLic.value : null

  return {
    name: !name
      ? msgText('MSG-COM-E02', ['Họ tên tài xế', '運転手氏名', 'Driver Name'])
      : '',
    phone: !phone
      ? msgText('MSG-COM-E02', ['Số điện thoại tài xế', '運転手電話番号', 'Driver Phone'])
      : !/^[0-9]{9,11}$/.test(cleanPhone)
        ? msgText('MSG-COM-E04')
        : '',
    email: !email
      ? msgText('MSG-COM-E02', ['Email tài xế', '運転手メールアドレス', 'Driver Email'])
      : !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
        ? msgText('MSG-COM-E03')
        : '',
    password: pw && !/^(?=.*[A-Za-z])(?=.*\d)\S{8,64}$/.test(pw)
      ? msgText('MSG-AUTH-E05')
      : '',
    defaultVeh: selVehMinLic && !canDrive(drvForm.license, selVehMinLic)
      ? `${msgText('MSG-WEB-E02')} (${drvForm.license} < ≥${selVehMinLic})`
      : ''
  }
})

function fillRandomDrvPassword(): void {
  drvForm.password = generateInitialPassword()
  showDrvPw.value = true
  touch('password')
}

function onDefaultVehMasterChange(val: string, opt: MasterSelectOption | null): void {
  if (!val) {
    selectedDefaultVehMinLic.value = null
  } else {
    const rawLic = opt?.meta?.minLicense
    selectedDefaultVehMinLic.value = typeof rawLic === 'string' && rawLic ? (rawLic as LicenseClass) : null
  }
  touch('defaultVeh')
}

function onDrvContactInput(f: 'phone' | 'email'): void {
  touch(f)
  scheduleRemoteUniqueCheck(
    () => ({
      phone: drvForm.phone.trim() || undefined,
      email: drvForm.email.trim() || undefined,
      exclude_driver_id: props.driverId
    }),
    (key, msgId) => {
      if (key === 'phone') return { field: 'phone', text: msgText(msgId) }
      if (key === 'email') return { field: 'email', text: msgText(msgId) }
      return null
    }
  )
}

async function initDriverModal(id: string | null): Promise<void> {
  resetValidation()
  showDrvPw.value = false
  drvForm.password = ''
  drvModalLoading.value = true
  try {
    const activeBr = props.defaultBranchCode || 'HN'
    if (id) {
      let d: DriverRowDto | null = props.cachedDriver
      try {
        const { status, envelope } = await apiRequest<DriverRowDto>(`/drivers/${encodeURIComponent(id)}`)
        if (status === 200 && envelope.ok && envelope.data) {
          d = envelope.data
        }
      } catch {
        // use cached row
      }
      if (!d) {
        emit('close')
        return
      }
      drvForm.name = d.name
      drvForm.phone = d.phone
      drvForm.email = d.email || ''
      drvForm.branch = d.branch || activeBr
      drvForm.license = d.license
      drvForm.defaultVeh = d.defaultVeh || ''
      drvForm.appLang = d.appLang || 'vi'
      drvForm.langs = [...(d.langs || ['VI'])]
      if (d.defaultVeh) {
        const vehOpt = await vehicleMasterLoader.resolveSelected(d.defaultVeh)
        const rawLic = vehOpt?.meta?.minLicense
        selectedDefaultVehMinLic.value = typeof rawLic === 'string' && rawLic ? (rawLic as LicenseClass) : null
      } else {
        selectedDefaultVehMinLic.value = null
      }
    } else {
      drvForm.name = ''
      drvForm.phone = ''
      drvForm.email = ''
      drvForm.branch = activeBr
      drvForm.license = 'B2'
      drvForm.defaultVeh = ''
      drvForm.appLang = 'vi'
      drvForm.langs = ['VI']
      selectedDefaultVehMinLic.value = null
    }
  } finally {
    drvModalLoading.value = false
  }
}

watch(
  () => [props.open, props.driverId] as const,
  ([isOpen, id]) => {
    if (isOpen) {
      void initDriverModal(id)
    }
  },
  { immediate: true }
)

async function saveDrv(): Promise<void> {
  if (savingDrv.value) return
  if (!validateAll()) return
  const name = drvForm.name.trim()
  const phone = drvForm.phone.trim()
  const email = drvForm.email.trim()
  const pw = drvForm.password
  const langs = drvForm.langs.length ? [...drvForm.langs] : ['VI']
  savingDrv.value = true
  try {
    markLocalSyncActivity()
    const isCreating = !props.driverId
    const path = props.driverId ? `/drivers/${encodeURIComponent(props.driverId)}` : '/drivers'
    const method = props.driverId ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest<{
      driver_id?: string
      account_id?: string
      email_delivery_status?: string | null
    }>(path, {
      method,
      body: {
        full_name: name,
        phone,
        email,
        password: pw || undefined,
        branch_id: drvForm.branch,
        license_class: drvForm.license,
        spoken_langs: langs,
        default_vehicle_id: drvForm.defaultVeh || undefined,
        ui_lang: drvForm.appLang
      }
    })
    if (status !== 200 || !envelope.ok) {
      if (envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
      if (envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : (envelope.code || 'MSG-WEB-E04'),
        'Error'
      )
      return
    }
    emit('close')
    emit('saved')
    if (isCreating) {
      toastAccountEmailNotice(email, envelope.data?.email_delivery_status)
    } else {
      toast('MSG-WEB-S10', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingDrv.value = false
  }
}
</script>
