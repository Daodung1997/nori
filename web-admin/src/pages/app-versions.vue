<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_app_version_title">
          {{ bi('📱 Quản lý Phiên bản App (Android APK & iOS IPA)', '📱 モバイルアプリ版数・配布管理 (APK / IPA)', '📱 Mobile App Version Master (Android APK & iOS IPA)') }}
        </h1>
      </div>
      <div class="spacer" />
      <button type="button" class="btn btn-primary" data-testid="btn_add_app_version" @click="openModal(null)">
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Phát hành Phiên bản mới', '新規バージョン登録', 'New App Release') }}</span>
      </button>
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
            @input="onSearchInput"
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

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_app_versions">
          <thead>
            <tr>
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
              <td colspan="8" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="v in items"
              :key="v.id"
              :class="v.status === 'deprecated' ? 'row-muted' : ''"
            >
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
                  <button type="button" class="btn btn-sm" @click="openModal(v)">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="v.status !== 'active' ? 'btn-teal' : ''"
                    @click="toggleStatus(v)"
                  >
                    {{ v.status === 'active' ? bi('⏸️ Thu hồi', '⏸️ 停止', '⏸️ Deprecate') : bi('▶️ Phát hành', '▶️ 公開', '▶️ Publish') }}
                  </button>
                  <button type="button" class="btn btn-sm btn-danger" @click="deleteVer(v)">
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

    <!-- Modal Add / Edit App Version & Upload APK / IPA -->
    <div v-if="modalOpen" class="nr-modal-backdrop" data-testid="dlg_app_version_form" @click.self="!(savingVersion || uploading) && (modalOpen = false)">
      <div class="nr-modal nr-modal-lg">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <Smartphone class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>
                {{ curId ? bi('Cập nhật Phiên bản App', 'アプリバージョン編集', 'Edit App Release') : bi('Phát hành Phiên bản App mới (.APK / .IPA)', '新規アプリバージョン登録 (.APK / .IPA)', 'Publish New Mobile App Version (.APK / .IPA)') }}
              </div>
              <div class="nr-modal-sub">{{ bi('Quản lý gói phân phối trực tiếp PostgreSQL Chunk Storage & Apple OTA Manifest', 'PostgreSQLバイナリ配信・iOS OTAマニフェスト管理', 'Manage persistent binary packages & iOS OTA Manifest') }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingVersion || uploading" @click="modalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>

        <div class="nr-modal-body">
          <NoriFormLoading :submitting="savingVersion || uploading" :rows="5">
          <div class="form-grid">
            <div class="field">
              <label class="req">{{ bi('Ứng dụng', '対象アプリ', 'Application') }}</label>
              <select v-model="form.app_code" class="input" data-testid="sel_form_app_code" @change="onAppOrOsChange">
                <option value="CUSTOMER">NORI Booking ({{ bi('App Khách hàng', '顧客アプリ', 'Customer App') }})</option>
                <option value="DRIVER">NORI Partner ({{ bi('App Tài xế', '運転手アプリ', 'Driver App') }})</option>
              </select>
            </div>

            <div class="field">
              <label class="req">{{ bi('Hệ điều hành & Định dạng', 'OS・パッケージ形式', 'OS & Package Format') }}</label>
              <select v-model="form.platform" class="input" data-testid="sel_form_platform" @change="onAppOrOsChange">
                <option value="ANDROID">🤖 Android (.apk / .aab)</option>
                <option value="IOS">🍎 iOS (.ipa + OTA Manifest)</option>
              </select>
            </div>

            <div class="field">
              <label class="req">{{ bi('Số phiên bản (SemVer)', 'バージョン番号 (X.Y.Z)', 'Version Name (X.Y.Z)') }}</label>
              <input
                v-model="form.version_name"
                class="input"
                :class="{ invalid: Boolean(err('version_name')) }"
                data-testid="inp_form_version_name"
                placeholder="1.0.1"
                maxlength="20"
                @input="touch('version_name')"
                @blur="touch('version_name')"
              >
              <div v-if="err('version_name')" class="field-error">{{ err('version_name') }}</div>
            </div>

            <div class="field">
              <label class="req">{{ bi('Mã Build (Build Number)', 'ビルド番号', 'Build Number') }}</label>
              <input
                v-model.number="form.build_number"
                type="number"
                min="1"
                class="input"
                :class="{ invalid: Boolean(err('build_number')) }"
                data-testid="inp_form_build_number"
                @input="touch('build_number')"
                @blur="touch('build_number')"
              >
              <div v-if="err('build_number')" class="field-error">{{ err('build_number') }}</div>
            </div>

            <div class="field">
              <label class="req">{{ bi('Phiên bản tối thiểu hỗ trợ', '最低サポート版数', 'Min Supported Version') }}</label>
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
              <label>{{ bi('Trạng thái phát hành', '公開ステータス', 'Release Status') }}</label>
              <select v-model="form.status" class="input" data-testid="sel_form_status">
                <option value="ACTIVE">🟢 {{ bi('Phát hành ngay (Active)', '公開中 (Active)', 'Active') }}</option>
                <option value="DRAFT">📝 {{ bi('Lưu nháp (Draft)', '下書き (Draft)', 'Draft') }}</option>
                <option value="DEPRECATED">⏸️ {{ bi('Thu hồi (Deprecated)', '公開停止 (Deprecated)', 'Deprecated') }}</option>
              </select>
            </div>

            <div class="field">
              <label class="req">Bundle ID / Application ID</label>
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

            <div class="field flex justify-end flex-col">
              <label class="flex items-center gap-2 cursor-pointer text-[13px] font-bold text-[#B91C1C] bg-[#FEF2F2] border border-[#FECACA] px-3 py-2 rounded-lg">
                <input v-model="form.force_update" type="checkbox" data-testid="chk_form_force_update" class="w-4 h-4 accent-[#DC2626]">
                <span>{{ bi('🔴 Bắt buộc người dùng cập nhật (Force)', '🔴 ユーザーに強制アップデートさせる', '🔴 Require Mandatory Force Update') }}</span>
              </label>
            </div>

            <!-- Binary Package Upload (.apk / .ipa) -->
            <div class="field full">
              <label>{{ bi('Tải lên gói cài đặt (.apk cho Android / .ipa cho iOS)', '配布バイナリアップロード（Android: .apk / iOS: .ipa）', 'Upload Installable Package (.apk for Android / .ipa for iOS)') }}</label>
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

            <div class="field full">
              <label>{{ bi('Đường dẫn tải trực tiếp hoặc Store URL', 'ダウンロードURL / ストアURL', 'Direct Download URL or App Store / Play Store URL') }}</label>
              <div class="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                <input
                  v-model="form.download_url"
                  class="input"
                  data-testid="inp_form_download_url"
                  placeholder="/releases/android/nori-booking-customer-v1.0.0.apk"
                  maxlength="300"
                >
                <input
                  v-model="form.store_url"
                  class="input"
                  data-testid="inp_form_store_url"
                  placeholder="https://play.google.com/store/apps/..."
                  maxlength="300"
                >
              </div>
            </div>

            <div class="field full">
              <label class="req">{{ bi('Nội dung cập nhật / Ghi chú phát hành (VI)', 'リリースノート（ベトナム語）', 'Release Notes (Vietnamese)') }}</label>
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
              <label>{{ bi('Ghi chú phát hành (JA)', 'リリースノート（日本語）', 'Release Notes (Japanese)') }}</label>
              <textarea
                v-model="form.release_notes_ja"
                rows="2"
                class="input"
                data-testid="txa_form_notes_ja"
                maxlength="500"
              />
            </div>

            <div class="field">
              <label>{{ bi('Ghi chú phát hành (EN)', 'リリースノート（英語）', 'Release Notes (English)') }}</label>
              <textarea
                v-model="form.release_notes_en"
                rows="2"
                class="input"
                data-testid="txa_form_notes_en"
                maxlength="500"
              />
            </div>
          </div>
          </NoriFormLoading>
        </div>

        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" :disabled="savingVersion || uploading" @click="modalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
          </button>
          <button
            type="button"
            class="btn btn-primary nr-btn-submit"
            data-testid="btn_save_app_version"
            :disabled="uploading || savingVersion"
            @click="saveVersion"
          >
            <Loader2 v-if="savingVersion || uploading" class="w-4 h-4 animate-spin shrink-0" />
            <Save v-else class="w-4 h-4 shrink-0" />
            <span>{{ savingVersion ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu Phiên bản', 'バージョンを保存', 'Save Release') }}</span>
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { Loader2, Package, Plus, Save, ShieldAlert, Smartphone, X } from 'lucide-vue-next'
import customerLogoUrl from '~/assets/images/nori-customer-logo.png'
import driverLogoUrl from '~/assets/images/nori-driver-logo.png'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import {
  apiRequest,
  buildQuery,
  getAuthToken,
  getRefreshToken,
  markLocalSyncActivity,
  resolveApiBase,
  tryRefreshAccessToken
} from '~/lib/noriApi'

interface AppVersionRow {
  id: string
  app_code: 'CUSTOMER' | 'DRIVER'
  platform: 'ANDROID' | 'IOS'
  version_name: string
  build_number: number
  min_supported_version: string
  force_update: boolean
  status: 'active' | 'draft' | 'deprecated'
  package_type: string
  bundle_id: string
  file_name: string
  file_size_bytes: number
  checksum_sha256: string
  download_url: string
  ota_manifest_url: string
  store_url: string
  release_notes_vi: string
  release_notes_ja: string
  release_notes_en: string
  released_by: string
  released_at: string
}

interface VersionSummary {
  total_releases: number
  active_count: number
  force_update_count: number
  customer_latest_android: string
  customer_latest_ios: string
  driver_latest_android: string
  driver_latest_ios: string
}

const { bi, tri, msgText, toast } = useNori()

const items = ref<AppVersionRow[]>([])
const totalCount = ref(0)
const page = ref(1)
const pageSize = ref(10)

const searchKw = ref('')
const filterApp = ref('')
const filterPlatform = ref('')
const filterStatus = ref('')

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

const modalOpen = ref(false)
const curId = ref<string | null>(null)
const uploading = ref(false)
const fileInputRef = ref<HTMLInputElement | null>(null)

const form = reactive({
  app_code: 'CUSTOMER' as 'CUSTOMER' | 'DRIVER',
  platform: 'ANDROID' as 'ANDROID' | 'IOS',
  version_name: '1.0.1',
  build_number: 2,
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
        ? bi('Định dạng phiên bản phải là X.Y.Z (VD: 1.0.1).', 'バージョンは X.Y.Z 形式で入力してください（例: 1.0.1）。', 'Version must follow X.Y.Z SemVer (e.g. 1.0.1).')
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
})

function resolveServerOrigin(): string {
  return resolveApiBase().replace(/\/api\/v1\/?$/, '')
}

function resolveDownloadHref(url: string): string {
  if (!url) return '#'
  if (url.startsWith('http://') || url.startsWith('https://')) return url
  return `${resolveServerOrigin()}${url.startsWith('/') ? '' : '/'}${url}`
}

function formatBytes(bytes: number): string {
  if (!bytes || bytes <= 0) return bi('Chưa gắn tệp', '未添付', 'No binary')
  const mb = bytes / (1024 * 1024)
  if (mb >= 1) return `${mb.toFixed(1)} MB`
  const kb = bytes / 1024
  return `${kb.toFixed(1)} KB`
}

async function loadVersions(): Promise<void> {
  try {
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
    }>(`/app-versions${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      items.value = envelope.data.items
      totalCount.value = envelope.data.total
      Object.assign(summary, envelope.data.summary)
    }
  } catch {
    // handled by apiRequest
  }
}

let searchTimer: ReturnType<typeof setTimeout> | null = null
function onSearchInput(): void {
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    page.value = 1
    void loadVersions()
  }, 240)
}

function onFilterChange(): void {
  page.value = 1
  void loadVersions()
}

watch([page, pageSize], () => {
  void loadVersions()
})

onMounted(() => {
  void loadVersions()
})

onNoriRealtime(['appVersions'], () => {
  void loadVersions()
})

function onAppOrOsChange(): void {
  if (!curId.value) {
    form.bundle_id = form.app_code === 'DRIVER'
      ? 'vn.nori.partner.driver'
      : 'vn.nori.booking.customer'
    form.package_type = form.platform === 'IOS' ? 'IPA' : 'APK'
  }
}

function openModal(row: AppVersionRow | null): void {
  resetValidation()
  if (fileInputRef.value) fileInputRef.value.value = ''
  if (row) {
    curId.value = row.id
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
  } else {
    curId.value = null
    form.app_code = 'CUSTOMER'
    form.platform = 'ANDROID'
    form.version_name = '1.0.1'
    form.build_number = 2
    form.min_supported_version = '1.0.0'
    form.force_update = false
    form.status = 'ACTIVE'
    form.package_type = 'APK'
    form.bundle_id = 'vn.nori.booking.customer'
    form.file_name = ''
    form.file_size_bytes = 0
    form.checksum_sha256 = ''
    form.download_url = ''
    form.ota_manifest_url = ''
    form.store_url = ''
    form.release_notes_vi = ''
    form.release_notes_ja = ''
    form.release_notes_en = ''
  }
  modalOpen.value = true
}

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

const savingVersion = ref(false)

async function saveVersion(): Promise<void> {
  if (savingVersion.value || uploading.value) return
  if (!validateAll()) return
  savingVersion.value = true
  try {
    markLocalSyncActivity()
    const path = curId.value ? `/app-versions/${encodeURIComponent(curId.value)}` : '/app-versions'
    const method = curId.value ? 'PUT' : 'POST'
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
    modalOpen.value = false
    await loadVersions()
    toast('MSG-COM-S01', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVersion.value = false
  }
}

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
  } finally {
    savingVersion.value = false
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
  } finally {
    savingVersion.value = false
  }
}

async function deleteVer(v: AppVersionRow): Promise<void> {
  if (import.meta.client && !window.confirm(msgText('MSG-COM-C01'))) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/app-versions/${encodeURIComponent(v.id)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      await loadVersions()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVersion.value = false
  }
}

async function copyIosOtaLink(v: AppVersionRow): Promise<void> {
  if (!import.meta.client || !v.ota_manifest_url) return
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
  } finally {
    savingVersion.value = false
  }
}
</script>
