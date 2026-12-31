<template>
  <main class="nr-page max-w-[1380px] !py-3.5 !pb-8" data-testid="dlg_driver_form">
    <!-- Sticky Top Workspace Bar (Synced with /contracts/form & /customers/form) -->
    <div class="sticky top-[54px] z-30 mb-3.5 rounded-xl border border-[var(--nr-border)] bg-white/95 backdrop-blur px-4 py-2.5 shadow-xs flex flex-wrap items-center justify-between gap-3">
      <div class="flex flex-wrap items-center gap-2.5 min-w-0">
        <h1 class="text-[18px] font-extrabold text-slate-900 leading-tight" data-testid="lbl_drv_form_title">
          {{ driverId
            ? bi(`✏️ Chỉnh sửa Hồ sơ Tài xế: ${drvForm.name || driverId}`, `✏️ 運転手情報の編集: ${drvForm.name || driverId}`, `✏️ Edit Driver Profile: ${drvForm.name || driverId}`)
            : bi('＋ Thêm Tài xế mới', '＋ 新規運転手の登録', '+ Add New Driver')
          }}
        </h1>
        <div class="hidden md:flex flex-wrap items-center gap-1.5 text-[11.5px]">
          <span class="inline-flex items-center gap-1 rounded-full border border-blue-200 bg-blue-50 px-2.5 py-0.5 font-bold text-blue-800">
            🗺️ {{ drvForm.branch || 'HN' }}
          </span>
          <span class="inline-flex items-center gap-1 rounded-full border border-teal-200 bg-teal-50 px-2.5 py-0.5 font-bold text-teal-800">
            🪪 {{ bi('Hạng', '免許', 'Class') }} {{ drvForm.license }}
          </span>
          <span v-if="drvForm.langs.length" class="inline-flex items-center gap-1 rounded-full border border-slate-200 bg-slate-100 px-2.5 py-0.5 font-semibold text-slate-700">
            🌐 {{ drvForm.langs.join(' · ') }}
          </span>
        </div>
      </div>

      <div class="flex items-center gap-2 shrink-0 ml-auto">
        <NuxtLink
          v-if="driverId"
          class="btn btn-teal !h-9 !px-3.5"
          data-testid="lnk_drv_manage_leaves"
          :to="`/drivers/leaves?id=${encodeURIComponent(driverId)}&from=${encodeURIComponent(route.fullPath || `/drivers/form?id=${driverId}`)}`"
        >
          <CalendarDays class="w-4 h-4 shrink-0" />
          <span>{{ bi('Lịch nghỉ phép', '休暇管理', 'Leave Schedule') }}</span>
        </NuxtLink>
        <NuxtLink class="btn !h-9 !px-3.5" data-testid="lnk_back_drivers" :to="backUrl">
          <ArrowLeft class="w-4 h-4 shrink-0" />
          <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary !h-9 !px-5 font-bold shadow-xs"
          data-testid="btn_drv_save_top"
          :disabled="drvLoading || savingDrv"
          @click="saveDrv"
        >
          <Loader2 v-if="savingDrv" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingDrv ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu hồ sơ Tài xế', '運転手を保存', 'Save Driver') }}</span>
        </button>
      </div>
    </div>

    <NoriFormLoading :loading="drvLoading" :submitting="savingDrv" :rows="5">
      <div class="grid grid-cols-1 xl:grid-cols-12 gap-4 items-start [&_.input]:!h-[38px] [&_textarea.input]:!h-auto">
        <!-- LEFT PANEL: Personal Identity & Driver App Login Account -->
        <section class="card nr-form-card p-4 space-y-3.5 xl:col-span-6">
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14.5px] text-[#1E3A8A]">
              👤 {{ bi(
                '1. Thông tin Cá nhân, Ảnh thẻ Nhận diện & Tài khoản App',
                '1. 運転手顔写真・個人情報・運転手アプリ認証設定',
                '1. ID Card Photo, Personal Details & App Login Credentials'
              ) }}
            </div>
            <span v-if="driverId" class="badge info text-[11px]">ID: {{ driverId }}</span>
          </div>

          <!-- Driver 3x4 ID Card Photo Upload & Preview (Displayed on Customer App) -->
          <div
            class="rounded-xl border border-blue-200/85 bg-slate-50/90 p-3 flex flex-wrap sm:flex-nowrap items-center gap-3.5"
            data-testid="box_drv_avatar_upload"
          >
            <div
              class="w-[78px] h-[104px] rounded-lg border-2 overflow-hidden shrink-0 flex flex-col items-center justify-center relative shadow-xs"
              :class="drvForm.avatarUrl ? 'border-blue-500 bg-white' : 'border-dashed border-slate-300 bg-white'"
              data-testid="preview_drv_avatar"
            >
              <img
                v-if="resolvedFormAvatarSrc && !avatarPreviewLoadError"
                :src="resolvedFormAvatarSrc"
                :alt="drvForm.name || 'Driver ID Photo'"
                class="w-full h-full object-cover"
                @error="avatarPreviewLoadError = true"
              >
              <template v-else>
                <span class="text-[18px] font-extrabold text-blue-800 leading-none">
                  {{ extractDriverInitials(drvForm.name) }}
                </span>
                <span class="mt-1 text-[10px] font-bold text-slate-400">3×4 ID</span>
              </template>
            </div>

            <div class="min-w-0 flex-1 space-y-1.5">
              <div class="flex flex-wrap items-center gap-1.5">
                <span class="text-[13px] font-extrabold text-slate-900">
                  🪪 {{ bi('Ảnh thẻ Nhận diện Tài xế (3×4)', '運転手識別用の顔写真（3×4証明写真）', 'Driver Identification Portrait (3×4 ID)') }}
                </span>
                <span class="badge teal text-[10.5px]">
                  {{ bi('Hiển thị ở App Khách hàng', '顧客アプリに表示', 'Shown in Customer App') }}
                </span>
              </div>
              <div class="text-[11.5px] text-slate-600 leading-snug">
                {{ bi(
                  'Tải lên ảnh chân dung / ảnh thẻ tài xế (JPG, PNG, WEBP). Hệ thống tự căn khung chuẩn thẻ 3×4 sắc nét để khách hàng dễ nhận diện khi đón xe.',
                  'JPG / PNG / WEBP形式の顔写真をアップロードすると3×4証明写真サイズに自動最適化され、顧客アプリの配車画面に表示されます。',
                  'Upload a portrait photo (JPG, PNG, WEBP). Automatically framed to a crisp 3×4 ID badge so passengers can recognize their driver at pickup.'
                ) }}
              </div>
              <div class="flex flex-wrap items-center gap-2 pt-0.5">
                <input
                  ref="avatarFileInputRef"
                  type="file"
                  accept="image/jpeg,image/png,image/webp"
                  class="hidden"
                  data-testid="inp_drv_avatar_file"
                  :disabled="savingDrv || processingAvatar"
                  @change="onAvatarFileChange"
                >
                <button
                  type="button"
                  class="btn btn-sm !h-8 !px-3 !bg-white !border-blue-300 !text-blue-800 hover:!bg-blue-50 font-bold"
                  data-testid="btn_upload_drv_avatar"
                  :disabled="savingDrv || processingAvatar"
                  @click="triggerAvatarFilePicker"
                >
                  <Camera class="w-3.5 h-3.5 shrink-0" />
                  <span>
                    {{ processingAvatar
                      ? bi('Đang tải lên S3...', 'S3へアップロード中...', 'Uploading to S3...')
                      : (drvForm.avatarUrl
                        ? bi('Đổi ảnh thẻ (S3)', '写真を変更 (S3)', 'Change Photo (S3)')
                        : bi('Tải ảnh thẻ lên S3', '写真をS3へアップロード', 'Upload ID Photo to S3'))
                    }}
                  </span>
                </button>
                <button
                  v-if="drvForm.avatarUrl"
                  type="button"
                  class="btn btn-sm !h-8 !px-2.5 btn-danger"
                  data-testid="btn_clear_drv_avatar"
                  :disabled="savingDrv || processingAvatar"
                  @click="clearDriverAvatar"
                >
                  <Trash2 class="w-3.5 h-3.5 shrink-0" />
                  <span>{{ bi('Xóa ảnh', '削除', 'Remove') }}</span>
                </button>
              </div>
              <div
                v-if="drvForm.avatarUrl && isS3BackedDriverAvatarUrl(drvForm.avatarUrl)"
                class="text-[11px] text-emerald-700 font-semibold truncate pt-0.5"
                data-testid="lbl_drv_avatar_s3_link"
                :title="resolvedFormAvatarSrc"
              >
                ☁️ {{ bi('Đã lưu trên S3:', 'S3保存リンク:', 'Saved on S3:') }} {{ resolvedFormAvatarSrc }}
              </div>
            </div>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-3.5 gap-y-3">
            <div class="field sm:col-span-2">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Họ tên Tài xế', '運転手氏名', 'Driver Full Name') }}</label>
              <input
                v-model="drvForm.name"
                name="nori_drv_full_name"
                autocomplete="off"
                data-lpignore="true"
                data-1p-ignore="true"
                data-form-type="other"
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
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</label>
              <input
                v-model="drvForm.phone"
                name="nori_drv_contact_phone"
                autocomplete="off"
                data-lpignore="true"
                data-1p-ignore="true"
                data-form-type="other"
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
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Email', 'メールアドレス', 'Email') }}</label>
              <input
                v-model="drvForm.email"
                type="email"
                name="nori_drv_contact_email"
                autocomplete="off"
                data-lpignore="true"
                data-1p-ignore="true"
                data-form-type="other"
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

            <div class="field sm:col-span-2">
              <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
                <label class="truncate">{{ driverId ? bi('Đổi mật khẩu (Tùy chọn)', 'パスワード変更（任意）', 'Change Password (Optional)') : bi('Mật khẩu khởi tạo lần đầu', '初期パスワード', 'Initial Password') }}</label>
                <button
                  type="button"
                  class="nr-field-tag shrink-0 border border-blue-200 bg-blue-50 text-blue-700 hover:bg-blue-100"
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
                  :type="resolveSafeManagementSecretInputType(showDrvPw, drvPwFocused, drvForm.password)"
                  name="nori_drv_optional_secret"
                  autocomplete="new-password"
                  data-lpignore="true"
                  data-1p-ignore="true"
                  data-form-type="other"
                  class="input !pr-10"
                  :class="{ invalid: Boolean(err('password')) }"
                  data-testid="inp_drv_password"
                  :disabled="savingDrv"
                  :placeholder="driverId ? bi('Để trống nếu giữ nguyên mật khẩu', '変更しない場合は空欄', 'Leave blank to keep current password') : bi('Để trống tự sinh & gửi qua Email', '空欄で自動生成・メール送信', 'Leave blank to auto-generate & email')"
                  maxlength="64"
                  @mousedown="drvPwFocused = true"
                  @focus="drvPwFocused = true"
                  @input="touch('password')"
                  @blur="drvPwFocused = false; touch('password')"
                >
                <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showDrvPw = !showDrvPw">
                  {{ showDrvPw ? '🙈' : '👁' }}
                </button>
              </div>
              <div v-if="err('password')" class="field-error">{{ err('password') }}</div>
              <div v-else-if="!driverId" class="text-[11.5px] text-[#0F766E] font-medium mt-1">
                📧 {{ bi('Tự động gửi SĐT/Email & mật khẩu lần đầu tới Email tài xế.', 'メールアドレス宛にログイン情報と初期パスワードを送信します。', 'Credentials & initial password will be emailed automatically.') }}
              </div>
            </div>
          </div>
        </section>

        <!-- RIGHT PANEL: Fleet Assignment, License Class & Language Capabilities -->
        <section class="card nr-form-card p-4 space-y-3.5 xl:col-span-6">
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14.5px] text-[#1E3A8A]">
              🚘 {{ bi(
                '2. Phân công Đội xe, Hạng bằng lái & Ngoại ngữ',
                '2. 所属拠点・免許区分・担当車両・語学スキル',
                '2. Branch Assignment, License Class, Vehicle & Languages'
              ) }}
            </div>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-3.5 gap-y-3">
            <div class="field">
              <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
                <label class="truncate">{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
                <NuxtLink
                  :to="branchCreateHref"
                  class="text-[11.5px] font-bold leading-none whitespace-nowrap shrink-0"
                >
                  {{ bi('＋ Thêm Chi nhánh', '＋ 新規拠点', '+ New Branch') }}
                </NuxtLink>
              </div>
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
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Hạng bằng lái', '免許区分', 'License Class') }}</label>
              <select v-model="drvForm.license" class="input" data-testid="sel_drv_license" :disabled="savingDrv" @change="touch('defaultVeh')">
                <option value="B2">{{ bi('Hạng B2', '免許 B2', 'Class B2') }}</option>
                <option value="C">{{ bi('Hạng C', '免許 C', 'Class C') }}</option>
                <option value="D">{{ bi('Hạng D', '免許 D', 'Class D') }}</option>
                <option value="D2">{{ bi('Hạng D2', '免許 D2', 'Class D2') }}</option>
                <option value="E">{{ bi('Hạng E', '免許 E', 'Class E') }}</option>
              </select>
            </div>

            <div class="field">
              <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
                <label class="truncate">{{ bi('Xe mặc định', '標準車両', 'Default Vehicle') }}</label>
                <NuxtLink
                  :to="vehicleCreateHref"
                  class="text-[11.5px] font-bold leading-none whitespace-nowrap shrink-0"
                >
                  {{ bi('＋ Thêm Xe mới', '＋ 新規車両', '+ New Vehicle') }}
                </NuxtLink>
              </div>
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
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ngôn ngữ App', 'アプリ言語', 'App Language') }}</label>
              <select v-model="drvForm.appLang" class="input" data-testid="sel_drv_app_lang" :disabled="savingDrv">
                <option value="vi">🇻🇳 Tiếng Việt</option>
                <option value="ja">🇯🇵 日本語</option>
                <option value="en">🇬🇧 English</option>
              </select>
            </div>

            <div class="field sm:col-span-2">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ngoại ngữ giao tiếp', '対応言語', 'Spoken Languages') }}</label>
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
        </section>
      </div>

      <div class="nr-form-actions mt-4">
        <NuxtLink class="btn nr-btn-cancel" data-testid="btn_drv_cancel" :to="backUrl">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary nr-btn-submit"
          data-testid="btn_drv_save"
          :disabled="drvLoading || savingDrv"
          @click="saveDrv"
        >
          <Loader2 v-if="savingDrv" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingDrv ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu hồ sơ Tài xế', '運転手を保存', 'Save Driver') }}</span>
        </button>
      </div>
    </NoriFormLoading>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, CalendarDays, Camera, Loader2, Save, Trash2, X } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect, { type MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import {
  isValidEmailFormat,
  isValidPhoneFormat,
  resolveSafeManagementSecretInputType,
  sanitizeUniqueEmail,
  sanitizeUniquePhone,
  useFormValidation
} from '~/composables/useFormValidation'
import { createBranchMasterLoader, createVehicleMasterLoader } from '~/composables/useMasterSelectLoaders'
import { useNori } from '~/composables/useNori'
import {
  extractDriverInitials,
  isS3BackedDriverAvatarUrl,
  resolveDriverAvatarSrc,
  uploadDriverIdPhotoToS3
} from '~/lib/driverAvatarHelper'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import type { BranchRow, DriverRowDto } from '~/types/drivers'
import type { LicenseClass, NoriLang } from '~/types/nori'

const route = useRoute()
const router = useRouter()
const {
  LANG_SKILLS,
  bi,
  msgText,
  toast,
  canDrive,
  generateInitialPassword,
  toastAccountEmailNotice
} = useNori()

const driverId = computed(() => {
  const raw = String(route.query?.id || '').trim()
  return raw || null
})

const backUrl = computed(() => {
  const rawFrom = String(route.query?.from || '').trim()
  if (rawFrom.startsWith('/') && !rawFrom.startsWith('//')) return rawFrom
  return '/drivers'
})

const branchCreateHref = computed(() => {
  const returnTo = route.fullPath || '/drivers/form'
  return `/branches/form?from=${encodeURIComponent(returnTo)}`
})

const vehicleCreateHref = computed(() => {
  const returnTo = route.fullPath || '/drivers/form'
  return `/vehicles/form?from=${encodeURIComponent(returnTo)}`
})

const activeBranchLoader = createBranchMasterLoader({ activeOnly: true, valueField: 'code' })
const vehicleMasterLoader = createVehicleMasterLoader()
const selectedDefaultVehMinLic = ref<LicenseClass | null>(null)

const drvLoading = ref(false)
const savingDrv = ref(false)
const showDrvPw = ref(false)
const drvPwFocused = ref(false)
const processingAvatar = ref(false)
const avatarPreviewLoadError = ref(false)
const avatarFileInputRef = ref<HTMLInputElement | null>(null)

const drvForm = reactive({
  name: '',
  phone: '',
  email: '',
  password: '',
  branch: 'HN',
  license: 'B2' as LicenseClass,
  defaultVeh: '',
  appLang: 'vi' as NoriLang,
  langs: ['VI'] as string[],
  avatarUrl: ''
})

type DrvField = 'name' | 'phone' | 'email' | 'password' | 'defaultVeh'

const { touch, err, setRemoteError, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<DrvField>(() => {
  const name = drvForm.name.trim()
  const phone = drvForm.phone.trim()
  const email = drvForm.email.trim()
  const pw = drvForm.password
  const selVehMinLic = drvForm.defaultVeh ? selectedDefaultVehMinLic.value : null

  return {
    name: !name
      ? msgText('MSG-COM-E02', ['Họ tên tài xế', '運転手氏名', 'Driver Name'])
      : '',
    phone: !phone
      ? msgText('MSG-COM-E02', ['Số điện thoại tài xế', '運転手電話番号', 'Driver Phone'])
      : !isValidPhoneFormat(phone)
        ? msgText('MSG-COM-E04')
        : '',
    email: !email
      ? msgText('MSG-COM-E02', ['Email tài xế', '運転手メールアドレス', 'Driver Email'])
      : !isValidEmailFormat(email)
        ? msgText('MSG-COM-E03')
        : '',
    password: pw && !/^(?=.*[A-Za-z])(?=.*\d)\S{8,64}$/.test(pw)
      ? msgText('MSG-AUTH-E05')
      : '',
    defaultVeh: selVehMinLic && !canDrive(drvForm.license, selVehMinLic)
      ? `${msgText('MSG-WEB-E02')} (${drvForm.license} < ≥${selVehMinLic})`
      : ''
  }
}, {
  isHydrating: () => drvLoading.value
})

function fillRandomDrvPassword(): void {
  drvForm.password = generateInitialPassword()
  showDrvPw.value = true
  touch('password')
}

const resolvedFormAvatarSrc = computed(() => resolveDriverAvatarSrc(drvForm.avatarUrl))

function triggerAvatarFilePicker(): void {
  avatarFileInputRef.value?.click()
}

function clearDriverAvatar(): void {
  drvForm.avatarUrl = ''
  avatarPreviewLoadError.value = false
  if (avatarFileInputRef.value) {
    avatarFileInputRef.value.value = ''
  }
}

async function onAvatarFileChange(e: Event): Promise<void> {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  if (!file) return
  processingAvatar.value = true
  try {
    markLocalSyncActivity()
    const uploaded = await uploadDriverIdPhotoToS3(file, driverId.value)
    avatarPreviewLoadError.value = false
    drvForm.avatarUrl = uploaded.avatar_url
    toast(
      driverId.value
        ? bi('Đã tải ảnh thẻ lên S3 & cập nhật hồ sơ tài xế.', '顔写真をS3にアップロードし保存しました。', 'Uploaded ID photo to S3 & updated driver profile.')
        : bi('Đã tải ảnh thẻ lên S3 thành công.', '顔写真をS3にアップロードしました。', 'Uploaded ID photo to S3.'),
      'Success'
    )
  } catch (errObj) {
    const code = errObj instanceof Error ? errObj.message : ''
    if (code === 'INVALID_FORMAT') {
      toast(
        bi('Chỉ chấp nhận ảnh thẻ định dạng JPG, PNG hoặc WEBP.', 'JPG・PNG・WEBP形式の画像のみ対応しています。', 'Only JPG, PNG, or WEBP images are supported.'),
        'Error'
      )
    } else if (code === 'FILE_TOO_LARGE') {
      toast(
        bi('Tệp ảnh gốc vượt quá 12 MB, vui lòng chọn ảnh nhỏ hơn.', '画像サイズが12MBを超えています。', 'Image exceeds 12 MB limit.'),
        'Error'
      )
    } else {
      toast(code && code !== 'UPLOAD_FAILED' ? code : 'MSG-COM-E01', 'Error')
    }
  } finally {
    processingAvatar.value = false
    if (avatarFileInputRef.value) {
      avatarFileInputRef.value.value = ''
    }
  }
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
      phone: sanitizeUniquePhone(drvForm.phone),
      email: sanitizeUniqueEmail(drvForm.email),
      exclude_driver_id: driverId.value
    }),
    (key, msgId) => {
      if (key === 'phone') return { field: 'phone', text: msgText(msgId) }
      if (key === 'email') return { field: 'email', text: msgText(msgId) }
      return null
    },
    ['phone', 'email']
  )
}

async function initDriverForm(): Promise<void> {
  resetValidation()
  showDrvPw.value = false
  drvForm.password = ''
  drvLoading.value = true
  try {
    let activeBr = 'HN'
    try {
      const brRes = await apiRequest<{ items?: BranchRow[] }>('/branches?per_page=100')
      if (brRes.status === 200 && brRes.envelope.ok && Array.isArray(brRes.envelope.data?.items)) {
        activeBr = brRes.envelope.data.items.find(b => b.status !== 'inactive')?.code || 'HN'
      }
    } catch {
      // keep HN default
    }

    const id = driverId.value
    if (id) {
      const { status, envelope } = await apiRequest<DriverRowDto>(`/drivers/${encodeURIComponent(id)}`)
      if (status !== 200 || !envelope.ok || !envelope.data) {
        toast('MSG-COM-E01', 'Error')
        await router.push(backUrl.value)
        return
      }
      const d = envelope.data
      drvForm.name = d.name
      drvForm.phone = d.phone
      drvForm.email = d.email || ''
      drvForm.branch = d.branch || activeBr
      drvForm.license = d.license
      drvForm.defaultVeh = d.defaultVeh || ''
      drvForm.appLang = d.appLang || 'vi'
      drvForm.langs = [...(d.langs || ['VI'])]
      avatarPreviewLoadError.value = false
      drvForm.avatarUrl = d.avatar_url || d.avatarUrl || ''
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
      drvForm.avatarUrl = ''
      selectedDefaultVehMinLic.value = null
    }
  } finally {
    if (driverId.value) {
      drvForm.password = ''
    }
    drvLoading.value = false
    await nextTick()
    if (driverId.value) {
      drvForm.password = ''
    }
    resetValidation()
  }
}

onMounted(() => {
  void initDriverForm()
})

async function saveDrv(): Promise<void> {
  if (savingDrv.value || drvLoading.value) return
  if (!validateAll()) return
  const name = drvForm.name.trim()
  const phone = drvForm.phone.trim()
  const email = drvForm.email.trim()
  const pw = drvForm.password
  const langs = drvForm.langs.length ? [...drvForm.langs] : ['VI']
  savingDrv.value = true
  try {
    markLocalSyncActivity()
    const isCreating = !driverId.value
    const path = driverId.value ? `/drivers/${encodeURIComponent(driverId.value)}` : '/drivers'
    const method = driverId.value ? 'PUT' : 'POST'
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
        ui_lang: drvForm.appLang,
        avatar_url: drvForm.avatarUrl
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
    if (isCreating) {
      toastAccountEmailNotice(email, envelope.data?.email_delivery_status)
    } else {
      toast('MSG-WEB-S10', 'Success')
    }
    await router.push(backUrl.value)
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingDrv.value = false
  }
}
</script>
