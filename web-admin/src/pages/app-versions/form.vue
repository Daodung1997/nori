<template>
  <main class="nr-page max-w-[1460px] !py-3.5 !pb-8" data-testid="dlg_app_version_form">
    <!-- Sticky Top Workspace Bar (Synced with /contracts/form & /customers/form) -->
    <div class="sticky top-[54px] z-30 mb-3.5 rounded-xl border border-[var(--nr-border)] bg-white/95 backdrop-blur px-4 py-2.5 shadow-xs flex flex-wrap items-center justify-between gap-3">
      <div class="flex flex-wrap items-center gap-2.5 min-w-0">
        <h1 class="text-[18px] font-extrabold text-slate-900 leading-tight" data-testid="lbl_app_version_form_title">
          {{ curVerId
            ? bi(`✏️ Cập nhật Phiên bản App: v${form.version_name} (#${form.build_number})`, `✏️ アプリバージョン編集: v${form.version_name}`, `✏️ Edit App Release: v${form.version_name}`)
            : bi('＋ Phát hành Phiên bản App mới (.APK / .IPA)', '＋ 新規アプリバージョン登録 (.APK / .IPA)', '+ Publish New Mobile App Version (.APK / .IPA)')
          }}
        </h1>
        <div class="hidden md:flex flex-wrap items-center gap-1.5 text-[11.5px]">
          <span class="inline-flex items-center gap-1 rounded-full border border-blue-200 bg-blue-50 px-2.5 py-0.5 font-bold text-blue-800">
            {{ form.app_code === 'DRIVER' ? '🚘 NORI Partner' : '📱 NORI Booking' }}
          </span>
          <span class="inline-flex items-center gap-1 rounded-full border border-teal-200 bg-teal-50 px-2.5 py-0.5 font-bold text-teal-800">
            {{ form.platform === 'IOS' ? '🍎 iOS · IPA' : '🤖 Android · APK' }}
          </span>
          <span v-if="form.force_update" class="inline-flex items-center gap-1 rounded-full border border-rose-200 bg-rose-50 px-2.5 py-0.5 font-bold text-rose-800">
            🔴 Force Update
          </span>
        </div>
      </div>

      <div class="flex items-center gap-2 shrink-0 ml-auto">
        <NuxtLink class="btn !h-9 !px-3.5" data-testid="lnk_back_app_versions" :to="backUrl">
          <ArrowLeft class="w-4 h-4 shrink-0" />
          <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary !h-9 !px-5 font-bold shadow-xs"
          data-testid="btn_save_app_version_top"
          :disabled="loadingVer || uploading || savingVersion"
          @click="saveVersion"
        >
          <Loader2 v-if="savingVersion || uploading" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingVersion ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu Phiên bản', 'バージョンを保存', 'Save Release') }}</span>
        </button>
      </div>
    </div>

    <NoriFormLoading :loading="loadingVer" :submitting="savingVersion || uploading" :rows="5">
      <div class="grid grid-cols-1 xl:grid-cols-12 gap-4 items-start [&_.input]:!h-[38px] [&_textarea.input]:!h-auto">
        <!-- LEFT PANEL: Version Metadata, SemVer & Update Policy -->
        <section class="card nr-form-card p-4 space-y-3.5 xl:col-span-6">
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14.5px] text-[#1E3A8A]">
              📱 {{ bi(
                '1. Ứng dụng, Nền tảng, Phiên bản & Chính sách Cập nhật',
                '1. 対象アプリ・OS・バージョン番号・更新ポリシー',
                '1. Target App, Platform, SemVer & Update Policy'
              ) }}
            </div>
            <span v-if="curVerId" class="badge info text-[11px]">ID: {{ curVerId }}</span>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-3.5 gap-y-3">
            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ứng dụng', '対象アプリ', 'Application') }}</label>
              <select v-model="form.app_code" class="input" data-testid="sel_form_app_code" @change="onAppOrOsChange">
                <option value="CUSTOMER">NORI Booking ({{ bi('App Khách hàng', '顧客アプリ', 'Customer App') }})</option>
                <option value="DRIVER">NORI Partner ({{ bi('App Tài xế', '運転手アプリ', 'Driver App') }})</option>
              </select>
            </div>

            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Hệ điều hành & Định dạng', 'OS・パッケージ形式', 'OS & Package Format') }}</label>
              <select v-model="form.platform" class="input" data-testid="sel_form_platform" @change="onAppOrOsChange">
                <option value="ANDROID">🤖 Android (.apk / .aab)</option>
                <option value="IOS">🍎 iOS (.ipa + OTA Manifest)</option>
              </select>
            </div>

            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Số phiên bản (SemVer)', 'バージョン番号 (X.Y.Z)', 'Version Name (X.Y.Z)') }}</label>
              <input
                v-model="form.version_name"
                class="input"
                :class="{ invalid: Boolean(err('version_name')) }"
                data-testid="inp_form_version_name"
                placeholder="1.0.12"
                maxlength="20"
                @input="touch('version_name')"
                @blur="touch('version_name')"
              >
              <div v-if="err('version_name')" class="field-error">{{ err('version_name') }}</div>
            </div>

            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Mã Build (Build Number)', 'ビルド番号', 'Build Number') }}</label>
              <NoriNumberInput
                v-model="form.build_number"
                :thousand-grouping="false"
                :max-integer-digits="6"
                class="input"
                :class="{ invalid: Boolean(err('build_number')) }"
                data-testid="inp_form_build_number"
                @input="touch('build_number')"
                @blur="touch('build_number')"
              />
              <div v-if="err('build_number')" class="field-error">{{ err('build_number') }}</div>
            </div>

            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Phiên bản tối thiểu hỗ trợ', '最低サポート版数', 'Min Supported Version') }}</label>
              <input
                v-model="form.min_supported_version"
                class="input"
                :class="{ invalid: Boolean(err('min_supported_version')) }"
                data-testid="inp_form_min_version"
                placeholder="1.0.0"
                maxlength="20"
                @input="touch('min_supported_version')"
                @blur="touch('min_supported_version')"
              >
              <div v-if="err('min_supported_version')" class="field-error">{{ err('min_supported_version') }}</div>
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Trạng thái phát hành', '公開ステータス', 'Release Status') }}</label>
              <select v-model="form.status" class="input" data-testid="sel_form_status">
                <option value="ACTIVE">🟢 {{ bi('Phát hành ngay (Active)', '公開中 (Active)', 'Active') }}</option>
                <option value="DRAFT">📝 {{ bi('Lưu nháp (Draft)', '下書き (Draft)', 'Draft') }}</option>
                <option value="DEPRECATED">⏸️ {{ bi('Thu hồi (Deprecated)', '公開停止 (Deprecated)', 'Deprecated') }}</option>
              </select>
            </div>

            <div class="field sm:col-span-2">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">Bundle ID / Application ID</label>
              <input
                v-model="form.bundle_id"
                class="input"
                :class="{ invalid: Boolean(err('bundle_id')) }"
                data-testid="inp_form_bundle_id"
                placeholder="vn.nori.booking.customer"
                maxlength="120"
                @input="touch('bundle_id')"
                @blur="touch('bundle_id')"
              >
              <div v-if="err('bundle_id')" class="field-error">{{ err('bundle_id') }}</div>
            </div>

            <div class="field sm:col-span-2">
              <label class="flex items-center gap-2 cursor-pointer text-[13px] font-bold text-[#B91C1C] bg-[#FEF2F2] border border-[#FECACA] px-3 py-2 rounded-lg">
                <input v-model="form.force_update" type="checkbox" data-testid="chk_form_force_update" class="w-4 h-4 accent-[#DC2626]">
                <span>{{ bi('🔴 Bắt buộc người dùng cập nhật (Force Update)', '🔴 ユーザーに強制アップデートさせる', '🔴 Require Mandatory Force Update') }}</span>
              </label>
            </div>
          </div>
        </section>

        <!-- RIGHT PANEL: Binary Package Upload, URLs & Trilingual Release Notes -->
        <section class="card nr-form-card p-4 space-y-3.5 xl:col-span-6">
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14.5px] text-[#1E3A8A]">
              📦 {{ bi(
                '2. Gói cài đặt (.APK / .IPA), Liên kết & Nội dung Cập nhật',
                '2. 配布バイナリ・配信URL・多言語リリースノート',
                '2. Release Binary (.APK / .IPA), URLs & Trilingual Notes'
              ) }}
            </div>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-3.5 gap-y-3">
            <div class="field sm:col-span-2">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Tải lên gói cài đặt (.apk cho Android / .ipa cho iOS)', '配布バイナリアップロード（Android: .apk / iOS: .ipa）', 'Upload Installable Package (.apk for Android / .ipa for iOS)') }}</label>
              <div class="p-3 bg-[#F8FAFC] border border-dashed border-[#94A3B8] rounded-lg flex flex-col gap-2">
                <div class="flex items-center gap-2.5 flex-wrap">
                  <input
                    ref="fileInputRef"
                    type="file"
                    accept=".apk,.aab,.ipa,.zip"
                    class="text-xs"
                    data-testid="inp_upload_binary"
                    @change="onBinaryFileSelected"
                  >
                  <span v-if="uploading" class="badge warn">
                    ⏳ {{ bi('Đang tải lên & tính mã băm SHA-256...', 'アップロード・SHA-256計算中...', 'Uploading & computing SHA-256...') }}
                  </span>
                </div>
                <div v-if="form.file_name" class="text-xs bg-white border border-[var(--nr-border)] rounded px-2.5 py-2 flex flex-col gap-0.5">
                  <div><b>📦 {{ form.file_name }}</b> ({{ formatBytes(form.file_size_bytes) }}) · <span class="badge gray">{{ form.package_type }}</span></div>
                  <div v-if="form.checksum_sha256" class="font-mono text-[11px] muted break-all">SHA-256: {{ form.checksum_sha256 }}</div>
                  <div class="text-[11px] text-[#1E3A8A] break-all">URL: {{ form.download_url }}</div>
                  <div v-if="form.ota_manifest_url" class="text-[11px] text-[#0F766E] break-all">iOS OTA Manifest: {{ form.ota_manifest_url }}</div>
                </div>
              </div>
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Đường dẫn tải trực tiếp', '直接ダウンロードURL', 'Direct Download URL') }}</label>
              <input
                v-model="form.download_url"
                class="input"
                data-testid="inp_form_download_url"
                placeholder="/releases/android/nori-booking-customer-v1.0.12.apk"
                maxlength="300"
              >
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Store URL / DeployGate Link', 'ストア / DeployGate URL', 'App Store / Play Store / DeployGate URL') }}</label>
              <input
                v-model="form.store_url"
                class="input"
                data-testid="inp_form_store_url"
                placeholder="https://play.google.com/store/apps/..."
                maxlength="300"
              >
            </div>

            <div class="field sm:col-span-2">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Nội dung cập nhật / Ghi chú phát hành (VI)', 'リリースノート（ベトナム語）', 'Release Notes (Vietnamese)') }}</label>
              <textarea
                v-model="form.release_notes_vi"
                rows="2"
                class="input"
                :class="{ invalid: Boolean(err('release_notes_vi')) }"
                data-testid="txa_form_notes_vi"
                :placeholder="bi('Mô tả tính năng mới, sửa lỗi trong phiên bản này...', 'このバージョンの新機能や修正内容を入力...', 'Describe new features and fixes in this release...')"
                maxlength="500"
                @input="touch('release_notes_vi')"
                @blur="touch('release_notes_vi')"
              />
              <div v-if="err('release_notes_vi')" class="field-error">{{ err('release_notes_vi') }}</div>
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ghi chú phát hành (JA)', 'リリースノート（日本語）', 'Release Notes (Japanese)') }}</label>
              <textarea
                v-model="form.release_notes_ja"
                rows="2"
                class="input"
                data-testid="txa_form_notes_ja"
                maxlength="500"
              />
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ghi chú phát hành (EN)', 'リリースノート（英語）', 'Release Notes (English)') }}</label>
              <textarea
                v-model="form.release_notes_en"
                rows="2"
                class="input"
                data-testid="txa_form_notes_en"
                maxlength="500"
              />
            </div>
          </div>
        </section>
      </div>

      <div class="nr-form-actions mt-4">
        <NuxtLink class="btn nr-btn-cancel" data-testid="btn_cancel_app_version" :to="backUrl">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary nr-btn-submit"
          data-testid="btn_save_app_version"
          :disabled="loadingVer || uploading || savingVersion"
          @click="saveVersion"
        >
          <Loader2 v-if="savingVersion || uploading" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingVersion ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu Phiên bản', 'バージョンを保存', 'Save Release') }}</span>
        </button>
      </div>
    </NoriFormLoading>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Loader2, Save, X } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import { useFormValidation } from '~/composables/useFormValidation'
import { useNori } from '~/composables/useNori'
import {
  apiRequest,
  buildQuery,
  getAuthToken,
  getRefreshToken,
  markLocalSyncActivity,
  resolveApiBase,
  tryRefreshAccessToken
} from '~/lib/noriApi'
import type { AppVersionRow } from '~/types/appVersions'

const route = useRoute()
const router = useRouter()
const { bi, msgText, toast } = useNori()

const curVerId = computed(() => {
  const raw = String(route.query?.id || '').trim()
  return raw || null
})

const backUrl = computed(() => {
  const rawFrom = String(route.query?.from || '').trim()
  if (rawFrom.startsWith('/') && !rawFrom.startsWith('//')) return rawFrom
  return '/app-versions'
})

const loadingVer = ref(false)
const uploading = ref(false)
const savingVersion = ref(false)
const fileInputRef = ref<HTMLInputElement | null>(null)

const form = reactive({
  app_code: 'CUSTOMER' as 'CUSTOMER' | 'DRIVER',
  platform: 'ANDROID' as 'ANDROID' | 'IOS',
  version_name: '1.0.12',
  build_number: 15,
  min_supported_version: '1.0.0',
  force_update: false,
  status: 'ACTIVE' as 'ACTIVE' | 'DRAFT' | 'DEPRECATED',
  package_type: 'APK',
  bundle_id: 'vn.nori.booking.customer',
  file_name: '',
  file_size_bytes: 0,
  checksum_sha256: '',
  download_url: '',
  ota_manifest_url: '',
  store_url: '',
  release_notes_vi: '',
  release_notes_ja: '',
  release_notes_en: ''
})

const semverRegex = /^\d+\.\d+\.\d+$/

type VerField = 'version_name' | 'build_number' | 'min_supported_version' | 'bundle_id' | 'release_notes_vi'

const { touch, err, resetValidation, validateAll } = useFormValidation<VerField>(() => {
  const vn = form.version_name.trim().replace(/^[vV]/, '')
  const mv = form.min_supported_version.trim().replace(/^[vV]/, '')
  const bn = Number(form.build_number)
  return {
    version_name: !vn
      ? msgText('MSG-COM-E02', ['Số phiên bản', 'バージョン番号', 'Version Name'])
      : !semverRegex.test(vn)
        ? bi('Định dạng phiên bản phải là X.Y.Z (VD: 1.0.12).', 'バージョンは X.Y.Z 形式で入力してください（例: 1.0.12）。', 'Version must follow X.Y.Z SemVer (e.g. 1.0.12).')
        : '',
    build_number: Number.isNaN(bn) || bn < 1 || !Number.isInteger(bn)
      ? bi('Mã Build phải là số nguyên >= 1.', 'ビルド番号は1以上の整数を入力してください。', 'Build number must be an integer >= 1.')
      : '',
    min_supported_version: !mv || !semverRegex.test(mv)
      ? bi('Phiên bản tối thiểu phải theo chuẩn X.Y.Z (VD: 1.0.0).', '最低サポート版数は X.Y.Z 形式で入力してください。', 'Min supported version must follow X.Y.Z.')
      : '',
    bundle_id: !form.bundle_id.trim()
      ? msgText('MSG-COM-E02', ['Bundle ID', 'Bundle ID', 'Bundle ID'])
      : '',
    release_notes_vi: !form.release_notes_vi.trim()
      ? msgText('MSG-COM-E02', ['Nội dung cập nhật', 'リリースノート', 'Release Notes'])
      : ''
  }
}, {
  isHydrating: () => loadingVer.value
})

function formatBytes(bytes: number): string {
  if (!bytes || bytes <= 0) return bi('Chưa gắn tệp', '未添付', 'No binary')
  const mb = bytes / (1024 * 1024)
  if (mb >= 1) return `${mb.toFixed(1)} MB`
  const kb = bytes / 1024
  return `${kb.toFixed(1)} KB`
}

function onAppOrOsChange(): void {
  if (!curVerId.value) {
    form.bundle_id = form.app_code === 'DRIVER'
      ? 'vn.nori.partner.driver'
      : 'vn.nori.booking.customer'
    form.package_type = form.platform === 'IOS' ? 'IPA' : 'APK'
  }
}

async function initAppVersionForm(): Promise<void> {
  resetValidation()
  if (fileInputRef.value) fileInputRef.value.value = ''
  const id = curVerId.value
  if (!id) return
  loadingVer.value = true
  try {
    const { status, envelope } = await apiRequest<AppVersionRow>(`/app-versions/${encodeURIComponent(id)}`)
    if (status !== 200 || !envelope.ok || !envelope.data) {
      toast('MSG-COM-E01', 'Error')
      await router.push(backUrl.value)
      return
    }
    const row = envelope.data
    form.app_code = row.app_code
    form.platform = row.platform
    form.version_name = row.version_name
    form.build_number = row.build_number
    form.min_supported_version = row.min_supported_version
    form.force_update = row.force_update
    form.status = row.status.toUpperCase() as 'ACTIVE' | 'DRAFT' | 'DEPRECATED'
    form.package_type = row.package_type
    form.bundle_id = row.bundle_id
    form.file_name = row.file_name
    form.file_size_bytes = row.file_size_bytes
    form.checksum_sha256 = row.checksum_sha256
    form.download_url = row.download_url
    form.ota_manifest_url = row.ota_manifest_url
    form.store_url = row.store_url
    form.release_notes_vi = row.release_notes_vi
    form.release_notes_ja = row.release_notes_ja
    form.release_notes_en = row.release_notes_en
  } finally {
    loadingVer.value = false
    await nextTick()
    resetValidation()
  }
}

onMounted(() => {
  void initAppVersionForm()
})

async function onBinaryFileSelected(e: Event): Promise<void> {
  const input = e.target as HTMLInputElement
  const file = input.files?.[0]
  if (!file) return

  const lower = file.name.toLowerCase()
  if (lower.endsWith('.ipa')) {
    form.platform = 'IOS'
    form.package_type = 'IPA'
  } else if (lower.endsWith('.apk') || lower.endsWith('.aab')) {
    form.platform = 'ANDROID'
    form.package_type = lower.endsWith('.aab') ? 'AAB' : 'APK'
  }

  uploading.value = true
  try {
    markLocalSyncActivity()
    const qs = buildQuery({
      app_code: form.app_code,
      platform: form.platform,
      version_name: form.version_name.trim() || '1.0.0',
      bundle_id: form.bundle_id.trim(),
      file_name: file.name
    })
    const uploadOnce = async () => {
      const token = getAuthToken()
      return fetch(`${resolveApiBase()}/app-versions/upload${qs}`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/octet-stream',
          ...(token ? { Authorization: `Bearer ${token}` } : {})
        },
        body: file
      })
    }
    let resp = await uploadOnce()
    if (resp.status === 401 && getRefreshToken()) {
      const refreshed = await tryRefreshAccessToken()
      if (refreshed) {
        resp = await uploadOnce()
      }
    }
    const json = await resp.json() as {
      ok: boolean
      data?: {
        file_name: string
        file_size_bytes: number
        checksum_sha256: string
        package_type: string
        download_url: string
        ota_manifest_url: string
      }
    }
    if (resp.ok && json.ok && json.data) {
      form.file_name = json.data.file_name
      form.file_size_bytes = json.data.file_size_bytes
      form.checksum_sha256 = json.data.checksum_sha256
      form.package_type = json.data.package_type
      form.download_url = json.data.download_url
      form.ota_manifest_url = json.data.ota_manifest_url
      toast(
        bi(
          `Đã tải lên ${json.data.file_name} (${formatBytes(json.data.file_size_bytes)}).`,
          `${json.data.file_name} をアップロードしました。`,
          `Uploaded ${json.data.file_name} (${formatBytes(json.data.file_size_bytes)}).`
        ),
        'Success'
      )
    } else {
      toast('MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    uploading.value = false
  }
}

async function saveVersion(): Promise<void> {
  if (savingVersion.value || uploading.value || loadingVer.value) return
  if (!validateAll()) return
  savingVersion.value = true
  try {
    markLocalSyncActivity()
    const path = curVerId.value ? `/app-versions/${encodeURIComponent(curVerId.value)}` : '/app-versions'
    const method = curVerId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest(path, {
      method,
      body: {
        app_code: form.app_code,
        platform: form.platform,
        version_name: form.version_name.trim().replace(/^[vV]/, ''),
        build_number: Number(form.build_number),
        min_supported_version: form.min_supported_version.trim().replace(/^[vV]/, ''),
        force_update: form.force_update,
        status: form.status,
        package_type: form.package_type,
        bundle_id: form.bundle_id.trim(),
        file_name: form.file_name,
        file_size_bytes: form.file_size_bytes,
        checksum_sha256: form.checksum_sha256,
        download_url: form.download_url.trim(),
        ota_manifest_url: form.ota_manifest_url.trim(),
        store_url: form.store_url.trim(),
        release_notes_vi: form.release_notes_vi.trim(),
        release_notes_ja: form.release_notes_ja.trim(),
        release_notes_en: form.release_notes_en.trim()
      }
    })
    if (status !== 200 || !envelope.ok) {
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : bi(
              'Phiên bản và Build Number này đã tồn tại trên cùng ứng dụng & hệ điều hành.',
              '同一アプリ・OSでこのバージョンとビルド番号は既に登録されています。',
              'This Version and Build Number already exists for this App & OS.'
            ),
        'Error'
      )
      return
    }
    toast('MSG-COM-S01', 'Success')
    await router.push(backUrl.value)
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVersion.value = false
  }
}
</script>
