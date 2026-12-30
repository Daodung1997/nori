<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_app_version_title">
          {{ bi('📱 Quản lý Phiên bản App (Android APK & iOS IPA)', '📱 モバイルアプリ版数・配布管理 (APK / IPA)', '📱 Mobile App Version Master (Android APK & iOS IPA)') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink to="/app-versions/form" class="btn btn-primary" data-testid="btn_add_app_version">
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Phát hành Phiên bản mới', '新規バージョン登録', 'New App Release') }}</span>
      </NuxtLink>
    </div>

    <!-- Summary KPI Cards -->
    <div class="nr-stat-grid cols-4" data-testid="grid_app_version_kpis">
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-primary clickable"
        :class="{ 'is-active': filterApp === '' }"
        @click="quickFilterApp('')"
        @keydown.enter.prevent="quickFilterApp('')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Tổng bản phát hành', '総リリース数', 'Total Releases') }}</div>
          <span class="nr-stat-icon bg-blue-50 text-blue-600 border-blue-200/80">
            <Package class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-[var(--nr-primary-dark)]" data-testid="kpi_ver_total">{{ summary.total_releases }}</span>
            <span class="nr-stat-unit">{{ bi('bản', '件', 'builds') }}</span>
          </div>
          <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
            {{ summary.active_count }} {{ bi('đang mở', '公開中', 'active') }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-blue-700">
              <span class="nr-stat-dot bg-blue-500" />
              {{ bi('Nháp / Thu hồi:', '下書/停止:', 'Other:') }} <b>{{ inactiveReleaseCount }}</b>
            </span>
            <span class="text-slate-500 font-semibold">APK · IPA</span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-sky clickable"
        :class="{ 'is-active': filterApp === 'CUSTOMER' }"
        @click="quickFilterApp(filterApp === 'CUSTOMER' ? '' : 'CUSTOMER')"
        @keydown.enter.prevent="quickFilterApp(filterApp === 'CUSTOMER' ? '' : 'CUSTOMER')"
      >
        <div class="nr-stat-head">
          <div class="min-w-0">
            <div class="nr-stat-title truncate">NORI Booking</div>
            <div class="nr-stat-sub">{{ bi('Ứng dụng Khách hàng', '顧客アプリ', 'Customer App') }}</div>
          </div>
          <img
            :src="customerLogoUrl"
            alt="NORI Booking"
            class="w-9 h-9 rounded-lg object-cover border border-sky-200 shadow-xs shrink-0"
          >
        </div>
        <div class="nr-stat-main">
          <div class="text-[13.5px] font-extrabold text-sky-900 truncate tabular-nums" data-testid="kpi_ver_cus">
            🤖 {{ summary.customer_latest_android }} · 🍎 {{ summary.customer_latest_ios }}
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-sky-700">
              <span class="nr-stat-dot bg-sky-500" />
              {{ bi('Bản mới nhất', '最新バージョン', 'Latest release') }}
            </span>
            <span class="text-slate-500">
              {{ filterApp === 'CUSTOMER' ? bi('Đang lọc', '絞込中', 'Filtered') : bi('Bấm để lọc', 'クリックで絞込', 'Click to filter') }}
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-teal clickable"
        :class="{ 'is-active': filterApp === 'DRIVER' }"
        @click="quickFilterApp(filterApp === 'DRIVER' ? '' : 'DRIVER')"
        @keydown.enter.prevent="quickFilterApp(filterApp === 'DRIVER' ? '' : 'DRIVER')"
      >
        <div class="nr-stat-head">
          <div class="min-w-0">
            <div class="nr-stat-title truncate">NORI Partner</div>
            <div class="nr-stat-sub">{{ bi('Ứng dụng Tài xế', '運転手アプリ', 'Driver App') }}</div>
          </div>
          <img
            :src="driverLogoUrl"
            alt="NORI Partner"
            class="w-9 h-9 rounded-lg object-cover border border-teal-200 shadow-xs shrink-0"
          >
        </div>
        <div class="nr-stat-main">
          <div class="text-[13.5px] font-extrabold text-teal-900 truncate tabular-nums" data-testid="kpi_ver_drv">
            🤖 {{ summary.driver_latest_android }} · 🍎 {{ summary.driver_latest_ios }}
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-teal-700">
              <span class="nr-stat-dot bg-teal-500" />
              {{ bi('Bản mới nhất', '最新バージョン', 'Latest release') }}
            </span>
            <span class="text-slate-500">
              {{ filterApp === 'DRIVER' ? bi('Đang lọc', '絞込中', 'Filtered') : bi('Bấm để lọc', 'クリックで絞込', 'Click to filter') }}
            </span>
          </div>
        </div>
      </div>

      <div class="nr-stat-card" :class="summary.force_update_count > 0 ? 'tone-rose' : 'tone-emerald'">
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Bắt buộc cập nhật (Force)', '強制アップデート有効', 'Mandatory Force Update') }}</div>
          <span
            class="nr-stat-icon"
            :class="summary.force_update_count > 0
              ? 'bg-rose-50 text-rose-600 border-rose-200/80'
              : 'bg-emerald-50 text-emerald-600 border-emerald-200/80'"
          >
            <ShieldAlert class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="summary.force_update_count > 0 ? 'text-rose-600' : 'text-emerald-700'"
              data-testid="kpi_ver_force"
            >{{ summary.force_update_count }}</span>
            <span class="nr-stat-unit">{{ bi('chính sách', '件', 'rules') }}</span>
          </div>
          <span
            class="nr-stat-pill"
            :class="summary.force_update_count > 0
              ? 'bg-rose-50 text-rose-700 border-rose-200'
              : 'bg-emerald-50 text-emerald-700 border-emerald-200'"
          >
            {{ summary.force_update_count > 0
              ? bi('Đang ép buộc', '強制有効', 'Enforced')
              : bi('Tùy chọn', '任意更新', 'Optional')
            }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip" :class="summary.force_update_count > 0 ? 'text-rose-700' : 'text-emerald-700'">
              <span class="nr-stat-dot" :class="summary.force_update_count > 0 ? 'bg-rose-500' : 'bg-emerald-500'" />
              {{ summary.force_update_count > 0
                ? bi('Chặn bản cũ tự động', '旧バージョン利用制限', 'Blocks outdated apps')
                : bi('Cho phép cập nhật mềm', '任意アップデート運用', 'Soft update prompt')
              }}
            </span>
          </div>
        </div>
      </div>
    </div>

    <!-- Filter & Table Card -->
    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field flex-1 min-w-[210px]">
          <label>{{ bi('Tìm kiếm', '検索', 'Search') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_version"
            :placeholder="bi('Số phiên bản, tên file .apk/.ipa, bundle ID, ghi chú...', 'バージョン・APK/IPAファイル名・備考で検索...', 'Version, .apk/.ipa filename, bundle ID, notes...')"
            maxlength="100"
            v-on="searchInputEvents"
          >
        </div>

        <div class="field w-[195px]">
          <label>{{ bi('Ứng dụng', '対象アプリ', 'Application') }}</label>
          <select v-model="filterApp" class="input" data-testid="sel_ver_app" @change="onFilterChange">
            <option value="">{{ bi('Tất cả ứng dụng', 'すべてのアプリ', 'All Apps') }}</option>
            <option value="CUSTOMER">NORI Booking ({{ bi('Khách', '顧客', 'Customer') }})</option>
            <option value="DRIVER">NORI Partner ({{ bi('Tài xế', '運転手', 'Driver') }})</option>
          </select>
        </div>

        <div class="field w-[170px]">
          <label>{{ bi('Hệ điều hành', 'OS / プラットフォーム', 'Platform') }}</label>
          <select v-model="filterPlatform" class="input" data-testid="sel_ver_platform" @change="onFilterChange">
            <option value="">{{ bi('Tất cả OS', 'すべて', 'All OS') }}</option>
            <option value="ANDROID">🤖 Android (.apk)</option>
            <option value="IOS">🍎 iOS (.ipa)</option>
          </select>
        </div>

        <div class="field w-[175px]">
          <label>{{ bi('Trạng thái', 'ステータス', 'Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_ver_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="ACTIVE">{{ bi('Đang phát hành', '公開中', 'Active') }}</option>
            <option value="DRAFT">{{ bi('Bản nháp', '下書き', 'Draft') }}</option>
            <option value="DEPRECATED">{{ bi('Đã thu hồi', '公開停止', 'Deprecated') }}</option>
          </select>
        </div>
      </div>

      <NoriBulkActionBar
        :count="bulk.selectedCount.value"
        :busy="deletingVersions"
        :label="bi('Bản phát hành ứng dụng đã chọn để xóa hàng loạt', '一括削除するアプリバージョンを選択中', 'App versions selected for batch deletion')"
        :delete-label="bi(`Xóa ${bulk.selectedCount.value} phiên bản`, `${bulk.selectedCount.value}件のバージョンを削除`, `Delete ${bulk.selectedCount.value} Version(s)`)"
        @clear="bulk.clearSelection"
        @delete-selected="batchDeleteVersions"
      />

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_app_versions">
          <thead>
            <tr>
              <th class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  data-testid="chk_select_all_app_versions"
                  :checked="bulk.allOnPageSelected.value"
                  :indeterminate.prop="bulk.someOnPageSelected.value"
                  :disabled="!items.length"
                  @change="bulk.toggleAllOnPage"
                >
              </th>
              <th>{{ bi('Ứng dụng', 'アプリ', 'Application') }}</th>
              <th>{{ bi('Nền tảng', 'OS・形式', 'Platform') }}</th>
              <th>{{ bi('Phiên bản', 'バージョン', 'Version') }}</th>
              <th>{{ bi('Chính sách', '更新ポリシー', 'Update Policy') }}</th>
              <th>{{ bi('Gói cài đặt (.apk / .ipa)', '配布パッケージ (.apk / .ipa)', 'Release Binary (.apk / .ipa)') }}</th>
              <th>{{ bi('Nội dung cập nhật', 'リリースノート', 'Release Notes') }}</th>
              <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!items.length">
              <td colspan="9" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="v in items"
              :key="v.id"
              :class="bulk.isSelected(v.id) ? 'is-row-selected' : (v.status === 'deprecated' ? 'row-muted' : '')"
            >
              <td class="nr-chk-cell">
                <input
                  type="checkbox"
                  class="nr-row-chk"
                  :data-testid="`chk_app_version_${v.id}`"
                  :checked="bulk.isSelected(v.id)"
                  @change="bulk.toggleOne(v.id)"
                >
              </td>
              <td class="whitespace-nowrap">
                <div class="flex items-center gap-2">
                  <img
                    :src="v.app_code === 'DRIVER' ? driverLogoUrl : customerLogoUrl"
                    :alt="v.app_code"
                    class="w-7 h-7 rounded-md object-cover border border-[#CBD5E1]"
                  >
                  <div>
                    <div class="font-extrabold text-[13px] text-[#0F172A]">
                      {{ v.app_code === 'DRIVER' ? 'NORI Partner' : 'NORI Booking' }}
                    </div>
                    <div class="muted text-[11px]">{{ v.bundle_id }}</div>
                  </div>
                </div>
              </td>

              <td class="whitespace-nowrap">
                <span v-if="v.platform === 'ANDROID'" class="badge ok !font-extrabold">
                  🤖 Android · {{ v.package_type || 'APK' }}
                </span>
                <span v-else class="badge info !font-extrabold">
                  🍎 iOS · {{ v.package_type || 'IPA' }}
                </span>
              </td>

              <td class="whitespace-nowrap">
                <div class="font-extrabold text-[13.5px] text-[#1E3A8A]">
                  v{{ v.version_name }}
                  <span class="badge gray ml-1">#{{ v.build_number }}</span>
                </div>
                <div class="muted text-[11px]">
                  Min: v{{ v.min_supported_version }}
                </div>
              </td>

              <td class="whitespace-nowrap">
                <button
                  type="button"
                  class="badge cursor-pointer border-0"
                  :class="v.force_update ? 'danger' : 'teal'"
                  :title="bi('Bấm để đổi chính sách Bắt buộc cập nhật', 'クリックして強制更新を切替', 'Click to toggle Force Update')"
                  @click="toggleForceUpdate(v)"
                >
                  {{ v.force_update ? bi('🔴 Bắt buộc nâng cấp', '🔴 強制更新', '🔴 Force Update') : bi('🔵 Tùy chọn nâng cấp', '🔵 任意更新', '🔵 Optional') }}
                </button>
              </td>

              <td class="min-w-[210px]">
                <div v-if="v.file_name" class="flex flex-col gap-1">
                  <div class="font-bold text-[12px] text-[#0F172A] break-all">
                    📦 {{ v.file_name }}
                  </div>
                  <div class="flex items-center gap-2 flex-wrap text-[11px] muted">
                    <span>{{ formatBytes(v.file_size_bytes) }}</span>
                    <span v-if="v.checksum_sha256" :title="`SHA-256: ${v.checksum_sha256}`" class="font-mono bg-[#F1F5F9] px-1.5 py-0.5 rounded">
                      SHA256: {{ v.checksum_sha256.slice(0, 10) }}…
                    </span>
                  </div>
                  <div class="flex items-center gap-1.5 mt-0.5 flex-wrap">
                    <a
                      v-if="v.download_url"
                      :href="resolveDownloadHref(v.download_url)"
                      target="_blank"
                      rel="noopener"
                      class="btn btn-sm !h-[24px] !px-2 !text-[11px] btn-primary !no-underline"
                      :data-testid="`lnk_dl_${v.id}`"
                    >
                      ⬇️ {{ v.platform === 'IOS' ? bi('Tải .IPA', '.IPA取得', 'Download .IPA') : bi('Tải .APK', '.APK取得', 'Download .APK') }}
                    </a>
                    <button
                      v-if="v.platform === 'IOS' && v.ota_manifest_url"
                      type="button"
                      class="btn btn-sm !h-[24px] !px-2 !text-[11px]"
                      @click="copyIosOtaLink(v)"
                    >
                      📲 {{ bi('Copy OTA iOS', 'iOS OTAコピー', 'Copy iOS OTA') }}
                    </button>
                  </div>
                </div>
                <span v-else class="muted text-xs">—</span>
              </td>

              <td class="min-w-[220px] max-w-[440px]">
                <div class="text-[12.5px] line-clamp-2">{{ tri(v, 'release_notes') || '—' }}</div>
                <div class="muted text-[11px] mt-0.5">{{ v.released_by }} · {{ v.released_at.slice(0, 16) }}</div>
              </td>

              <td class="whitespace-nowrap">
                <span v-if="v.status === 'active'" class="badge ok">🟢 {{ bi('Đang phát hành', '公開中', 'Active') }}</span>
                <span v-else-if="v.status === 'draft'" class="badge warn">📝 {{ bi('Bản nháp', '下書き', 'Draft') }}</span>
                <span v-else class="badge gray">⏸️ {{ bi('Đã thu hồi', '公開停止', 'Deprecated') }}</span>
              </td>

              <td class="whitespace-nowrap">
                <div class="flex gap-1.5 flex-nowrap">
                  <NuxtLink
                    class="btn btn-sm"
                    :data-testid="`btn_edit_app_version_${v.id}`"
                    :to="`/app-versions/form?id=${encodeURIComponent(v.id)}`"
                  >
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </NuxtLink>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="v.status !== 'active' ? 'btn-teal' : ''"
                    @click="toggleStatus(v)"
                  >
                    {{ v.status === 'active' ? bi('⏸️ Thu hồi', '⏸️ 停止', '⏸️ Deprecate') : bi('▶️ Phát hành', '▶️ 公開', '▶️ Publish') }}
                  </button>
                  <button type="button" class="btn btn-sm btn-danger" :disabled="deletingVersions" @click="deleteVer(v)">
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
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { Package, Plus, ShieldAlert } from 'lucide-vue-next'
import customerLogoUrl from '~/assets/images/nori-customer-logo.png'
import driverLogoUrl from '~/assets/images/nori-driver-logo.png'
import NoriBulkActionBar from '~/components/nori/NoriBulkActionBar.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { useBulkSelection } from '~/composables/useBulkSelection'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { confirmNori } from '~/composables/useNoriConfirm'
import {
  persistedIntField,
  persistedStringField,
  usePersistedListState
} from '~/composables/usePersistedListState'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import {
  resolveDownloadHref,
  type AppVersionRow,
  type VersionSummary
} from '~/types/appVersions'

const { bi, tri, msgText, toast } = useNori()

const items = ref<AppVersionRow[]>([])
const totalCount = ref(0)
const deletingVersions = ref(false)
const verLabelCache = ref<Record<string, string>>({})
const bulk = useBulkSelection(items, v => v.id)
const page = ref(1)
const pageSize = ref(10)

const searchKw = ref('')
const filterApp = ref('')
const filterPlatform = ref('')
const filterStatus = ref('')

usePersistedListState(
  'app-versions',
  {
    q: persistedStringField(searchKw, ''),
    app: persistedStringField(filterApp, '', { allowed: ['', 'CUSTOMER', 'DRIVER'] }),
    platform: persistedStringField(filterPlatform, '', { allowed: ['', 'ANDROID', 'IOS'] }),
    status: persistedStringField(filterStatus, '', { allowed: ['', 'ACTIVE', 'DRAFT', 'DEPRECATED'] }),
    page: persistedIntField(page, 1, { min: 1 }),
    per_page: persistedIntField(pageSize, 10, { min: 1, max: 200 })
  },
  { basePath: '/app-versions' }
)

const summary = reactive<VersionSummary>({
  total_releases: 0,
  active_count: 0,
  force_update_count: 0,
  customer_latest_android: '—',
  customer_latest_ios: '—',
  driver_latest_android: '—',
  driver_latest_ios: '—'
})

const inactiveReleaseCount = computed(() => Math.max(0, summary.total_releases - summary.active_count))

function quickFilterApp(nextApp: string): void {
  filterApp.value = nextApp
  onFilterChange()
}

function formatBytes(bytes: number): string {
  if (!bytes || bytes <= 0) return bi('Chưa gắn tệp', '未添付', 'No binary')
  const mb = bytes / (1024 * 1024)
  if (mb >= 1) return `${mb.toFixed(1)} MB`
  const kb = bytes / 1024
  return `${kb.toFixed(1)} KB`
}

const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadVersions(signal)
})

async function loadVersions(signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
    const qs = buildQuery({
      app_code: filterApp.value || undefined,
      platform: filterPlatform.value || undefined,
      status: filterStatus.value || undefined,
      q: searchKw.value.trim() || undefined,
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: AppVersionRow[]
      total: number
      summary: VersionSummary
    }>(`/app-versions${qs}`, { signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      items.value = envelope.data.items
      totalCount.value = envelope.data.total
      Object.assign(summary, envelope.data.summary)
      const next = { ...verLabelCache.value }
      for (const v of envelope.data.items) {
        const appName = v.app_code === 'DRIVER' ? 'NORI Partner' : 'NORI Booking'
        next[v.id] = `${appName} · ${v.platform} · v${v.version_name} (#${v.build_number})`
      }
      verLabelCache.value = next
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  bulk.clearSelection()
  triggerFilterReload()
}

onMounted(() => {
  void loadVersions()
})

onNoriRealtime(['appVersions'], () => {
  void loadVersions()
})

async function toggleStatus(v: AppVersionRow): Promise<void> {
  const next = v.status === 'active' ? 'DEPRECATED' : 'ACTIVE'
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/app-versions/${encodeURIComponent(v.id)}/status`, {
      method: 'PATCH',
      body: { status: next }
    })
    if (status === 200 && envelope.ok) {
      await loadVersions()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function toggleForceUpdate(v: AppVersionRow): Promise<void> {
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/app-versions/${encodeURIComponent(v.id)}/status`, {
      method: 'PATCH',
      body: { force_update: !v.force_update }
    })
    if (status === 200 && envelope.ok) {
      await loadVersions()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}

async function deleteVer(v: AppVersionRow): Promise<void> {
  if (deletingVersions.value) return
  const appName = v.app_code === 'DRIVER' ? 'NORI Partner' : 'NORI Booking'
  const label = `${appName} · ${v.platform} · v${v.version_name} (#${v.build_number})`
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(`Xác nhận xóa bản phát hành v${v.version_name}?`, `リリース v${v.version_name} を削除しますか？`, `Delete release v${v.version_name}?`),
    description: msgText('MSG-COM-C01'),
    items: [label],
    impactNote: bi(
      'Thông tin phiên bản & liên kết tải xuống sẽ bị gỡ khỏi danh sách phát hành ứng dụng.',
      'バージョン情報と配布リンクがリリース一覧から削除されます。',
      'Version metadata and download link will be removed from the release registry.'
    )
  })
  if (!ok) return
  deletingVersions.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/app-versions/${encodeURIComponent(v.id)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      bulk.removeIds([v.id])
      await loadVersions()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingVersions.value = false
  }
}

async function batchDeleteVersions(): Promise<void> {
  const ids = [...bulk.selectedIds.value]
  if (!ids.length || deletingVersions.value) return
  const labels = ids.map(id => verLabelCache.value[id] || id)
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(
      `Xác nhận xóa ${ids.length} phiên bản ứng dụng đã chọn?`,
      `選択した ${ids.length} 件のアプリバージョンを削除しますか？`,
      `Delete ${ids.length} selected app versions?`
    ),
    description: msgText('MSG-COM-C01'),
    items: labels
  })
  if (!ok) return
  deletingVersions.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest('/app-versions/batch-delete', {
      method: 'POST',
      body: { ids }
    })
    if (status === 200 && envelope.ok) {
      bulk.clearSelection()
      await loadVersions()
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    deletingVersions.value = false
  }
}

async function copyIosOtaLink(v: AppVersionRow): Promise<void> {
  if (typeof window === 'undefined' || !v.ota_manifest_url) return
  const manifestFull = resolveDownloadHref(v.ota_manifest_url)
  const otaUri = `itms-services://?action=download-manifest&url=${encodeURIComponent(manifestFull)}`
  try {
    await navigator.clipboard.writeText(otaUri)
    toast(
      bi(
        '📲 Đã sao chép đường dẫn cài đặt OTA iOS (itms-services://).',
        '📲 iOS OTAインストールURL（itms-services://）をコピーしました。',
        '📲 Copied iOS OTA install link (itms-services://).'
      ),
      'Success'
    )
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
