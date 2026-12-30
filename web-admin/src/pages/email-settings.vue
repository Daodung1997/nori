<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_email_settings_title">
          {{ bi('📧 Cấu hình Email / SMTP & Nhật ký Hộp thư đi', '📧 メール・SMTP設定および送信ログ', '📧 Email / SMTP Settings & Outbox Logs') }}
        </h1>
      </div>
      <div class="spacer" />
      <a
        v-if="smtpConfig.mailpit_web_url"
        :href="smtpConfig.mailpit_web_url"
        target="_blank"
        rel="noopener noreferrer"
        class="btn"
        data-testid="lnk_open_mailpit"
      >
        📬 {{ smtpConfig.mailpit_web_url.includes('mailtrap.io')
          ? bi('Mở hộp thư Mailtrap', 'Mailtrap受信箱を開く', 'Open Mailtrap Inbox')
          : bi('Mở hộp thư Mailpit', 'Mailpit受信箱を開く', 'Open Mailpit Inbox')
        }} ↗
      </a>
      <button type="button" class="btn" data-testid="btn_open_test_email" @click="testModalOpen = true">
        <Send class="w-4 h-4 shrink-0" />
        <span>{{ bi('Gửi Email / OTP Test', 'テストメール送信', 'Send Test Email / OTP') }}</span>
      </button>
      <button type="button" class="btn btn-primary" data-testid="btn_open_smtp_config" @click="smtpModalOpen = true">
        <Settings class="w-4 h-4 shrink-0" />
        <span>{{ bi('Cấu hình Máy chủ SMTP', 'SMTPサーバー設定', 'Configure SMTP Server') }}</span>
      </button>
    </div>

    <!-- Summary KPI Cards -->
    <div class="nr-stat-grid cols-4" data-testid="grid_email_kpis">
      <div
        role="button"
        tabindex="0"
        class="nr-stat-card clickable"
        :class="smtpConfig.enabled ? 'tone-emerald' : 'tone-slate'"
        @click="smtpModalOpen = true"
        @keydown.enter.prevent="smtpModalOpen = true"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Trạng thái Kết nối SMTP', 'SMTP接続ステータス', 'SMTP Transport Status') }}</div>
          <span
            class="nr-stat-icon"
            :class="smtpConfig.enabled
              ? 'bg-emerald-50 text-emerald-600 border-emerald-200/80'
              : 'bg-slate-100 text-slate-500 border-slate-200'"
          >
            <Server class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div
            class="text-[14px] font-extrabold leading-snug truncate max-w-full"
            :class="smtpConfig.enabled ? 'text-emerald-700' : 'text-slate-600'"
            data-testid="kpi_smtp_status"
          >
            {{ smtpConfig.enabled
              ? `🟢 ${smtpConfig.provider_preset} (${smtpConfig.smtp_host}:${smtpConfig.smtp_port})`
              : bi('⚪ Tắt SMTP (Chỉ ghi DB Log)', '⚪ SMTP無効 (DBログのみ)', '⚪ Disabled (DB Log Only)')
            }}
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="truncate text-slate-500 max-w-[74%]">
              {{ smtpConfig.from_name }} &lt;{{ smtpConfig.from_email }}&gt;
            </span>
            <span class="nr-stat-pill bg-slate-100 text-slate-700 border-slate-200">
              {{ smtpConfig.tls_mode.toUpperCase() }}
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-primary clickable"
        :class="{ 'is-active': filterStatus === '' }"
        @click="quickFilterEmailStatus('')"
        @keydown.enter.prevent="quickFilterEmailStatus('')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Tổng Email đã tạo', '総メール件数', 'Total Dispatched Emails') }}</div>
          <span class="nr-stat-icon bg-blue-50 text-blue-600 border-blue-200/80">
            <Mail class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-[var(--nr-primary-dark)]" data-testid="kpi_email_total">{{ summary.total_all }}</span>
            <span class="nr-stat-unit">{{ bi('email', '通', 'emails') }}</span>
          </div>
          <span class="nr-stat-pill bg-blue-50 text-blue-700 border-blue-200">
            {{ bi('7 mẫu', '7種', '7 templates') }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-blue-700">
              <span class="nr-stat-dot bg-blue-500" />
              SMTP: <b>{{ summary.sent_smtp_count + summary.failed_smtp_count }}</b>
            </span>
            <span class="nr-stat-chip text-slate-500">
              {{ bi('Log DB:', 'DBログ:', 'DB log:') }} <b class="text-slate-700">{{ summary.logged_only_count }}</b>
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card tone-emerald clickable"
        :class="{ 'is-active': filterStatus === 'SENT_SMTP' }"
        @click="quickFilterEmailStatus(filterStatus === 'SENT_SMTP' ? '' : 'SENT_SMTP')"
        @keydown.enter.prevent="quickFilterEmailStatus(filterStatus === 'SENT_SMTP' ? '' : 'SENT_SMTP')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Đã gửi qua SMTP thực tế', 'SMTP送信成功', 'Delivered via SMTP') }}</div>
          <span class="nr-stat-icon bg-emerald-50 text-emerald-600 border-emerald-200/80">
            <CheckCircle2 class="w-4 h-4" />
          </span>
        </div>
        <div class="flex flex-col gap-1.5">
          <div class="nr-stat-main">
            <div class="nr-stat-val-wrap">
              <span class="nr-stat-val text-emerald-700" data-testid="kpi_email_sent">{{ summary.sent_smtp_count }}</span>
              <span class="nr-stat-unit">{{ bi('email', '通', 'sent') }}</span>
            </div>
            <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
              {{ smtpSuccessRatePct }}%
            </span>
          </div>
          <div class="grid grid-cols-10 gap-0.5 h-1.5" :title="bi('Tỷ lệ gửi thành công qua SMTP', 'SMTP送信成功率', 'SMTP delivery success rate')">
            <span
              v-for="seg in 10"
              :key="seg"
              class="rounded-full transition-colors"
              :class="seg <= smtpSuccessSegs ? 'bg-emerald-500' : 'bg-slate-200'"
            />
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-emerald-700">
              <span class="nr-stat-dot bg-emerald-500" />
              SENT_SMTP
            </span>
            <span class="text-slate-500">
              {{ filterStatus === 'SENT_SMTP' ? bi('Đang lọc', '絞込中', 'Filtered') : bi('Bấm để lọc', 'クリックで絞込', 'Click to filter') }}
            </span>
          </div>
        </div>
      </div>

      <div
        role="button"
        tabindex="0"
        class="nr-stat-card clickable"
        :class="[
          summary.failed_smtp_count > 0 ? 'tone-rose' : 'tone-emerald',
          { 'is-active': filterStatus === 'FAILED_SMTP' }
        ]"
        @click="quickFilterEmailStatus(filterStatus === 'FAILED_SMTP' ? '' : 'FAILED_SMTP')"
        @keydown.enter.prevent="quickFilterEmailStatus(filterStatus === 'FAILED_SMTP' ? '' : 'FAILED_SMTP')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Lỗi kết nối SMTP', 'SMTP送信失敗', 'Failed SMTP Deliveries') }}</div>
          <span
            class="nr-stat-icon"
            :class="summary.failed_smtp_count > 0
              ? 'bg-rose-50 text-rose-600 border-rose-200/80'
              : 'bg-emerald-50 text-emerald-600 border-emerald-200/80'"
          >
            <AlertCircle class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span
              class="nr-stat-val"
              :class="summary.failed_smtp_count > 0 ? 'text-rose-600' : 'text-emerald-700'"
              data-testid="kpi_email_failed"
            >{{ summary.failed_smtp_count }}</span>
            <span class="nr-stat-unit">{{ bi('lỗi', '件', 'failed') }}</span>
          </div>
          <span
            class="nr-stat-pill"
            :class="summary.failed_smtp_count > 0
              ? 'bg-rose-50 text-rose-700 border-rose-200'
              : 'bg-emerald-50 text-emerald-700 border-emerald-200'"
          >
            {{ summary.failed_smtp_count > 0
              ? bi('Cần kiểm tra', '要確認', 'Check SMTP')
              : bi('✔ Ổn định', '✔ 正常', '✔ Healthy')
            }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="nr-stat-chip text-slate-600">
              <span class="nr-stat-dot bg-slate-400" />
              {{ summary.logged_only_count }} {{ bi('chỉ lưu log', 'ログのみ', 'log-only') }}
            </span>
            <span class="text-slate-500">
              {{ filterStatus === 'FAILED_SMTP' ? bi('Đang lọc', '絞込中', 'Filtered') : bi('Bấm để lọc', 'クリックで絞込', 'Click to filter') }}
            </span>
          </div>
        </div>
      </div>
    </div>

    <!-- Active SMTP Banner -->
    <div class="card mb-3.5 p-3.5 bg-[#F8FAFC] border border-[#CBD5E1]">
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div class="min-w-0">
          <div class="flex flex-wrap items-center gap-2 text-[13px] font-bold text-[#0F172A]">
            <span>📡 {{ bi('Kênh gửi Email hiện hành:', '現在のメール配信経路:', 'Active Email Delivery Channel:') }}</span>
            <span class="badge" :class="smtpConfig.enabled ? 'success' : 'neutral'">
              {{ smtpConfig.enabled ? smtpConfig.provider_preset : 'LOG_ONLY' }}
            </span>
            <span class="badge info">
              {{ smtpConfig.config_source === 'ADMIN_UI'
                ? bi('Cấu hình trên Web Admin', 'Web管理画面で設定済', 'Configured via Admin UI')
                : bi('Đồng bộ từ file .env', '.envから同期', 'Synced from .env')
              }}
            </span>
          </div>
          <div class="text-[12.5px] text-[#475569] mt-1">
            <template v-if="smtpConfig.enabled && smtpConfig.provider_preset === 'MAILPIT'">
              {{ bi(
                `Tất cả Email OTP, đăng ký và xác nhận lịch chạy đang gửi qua SMTP chuẩn tới Mailpit (${smtpConfig.smtp_host}:${smtpConfig.smtp_port}). Khi lên Production chỉ cần đổi sang Gmail / Resend / AWS SES.`,
                `すべてのOTP・通知メールは標準SMTP経由でMailpit (${smtpConfig.smtp_host}:${smtpConfig.smtp_port}) に送信されます。本番環境ではGmail / SES / Resendへ切替可能です。`,
                `All OTP & dispatch emails are delivered via real RFC-5322 SMTP to Mailpit (${smtpConfig.smtp_host}:${smtpConfig.smtp_port}). Switch to Gmail / SES / Resend anytime without code changes.`
              ) }}
            </template>
            <template v-else-if="smtpConfig.enabled">
              {{ bi(
                `Đang gửi Email thực tế qua máy chủ ${smtpConfig.smtp_host}:${smtpConfig.smtp_port} (${smtpConfig.tls_mode.toUpperCase()}) từ địa chỉ ${smtpConfig.from_email}.`,
                `外部SMTPサーバー ${smtpConfig.smtp_host}:${smtpConfig.smtp_port} (${smtpConfig.tls_mode.toUpperCase()}) から実メール配信中です。`,
                `Sending live production emails via ${smtpConfig.smtp_host}:${smtpConfig.smtp_port} (${smtpConfig.tls_mode.toUpperCase()}) as ${smtpConfig.from_email}.`
              ) }}
            </template>
            <template v-else>
              {{ bi(
                'Chế độ gửi SMTP đang tắt — hệ thống chỉ lưu nội dung vào bảng email_outbox_logs. Bấm "Cấu hình Máy chủ SMTP" để bật Mailpit hoặc Gmail.',
                'SMTP送信は無効です（DBログ記録のみ）。MailpitまたはGmailを有効にするには「SMTPサーバー設定」を開いてください。',
                'SMTP delivery is currently disabled (DB audit logging only). Click "Configure SMTP Server" to enable Mailpit or Gmail.'
              ) }}
            </template>
          </div>
        </div>

        <div class="flex flex-wrap items-center gap-2">
          <a
            v-if="smtpConfig.mailpit_web_url"
            :href="smtpConfig.mailpit_web_url"
            target="_blank"
            rel="noopener noreferrer"
            class="btn btn-sm btn-primary"
          >
            📬 {{ smtpConfig.mailpit_web_url }} ↗
          </a>
          <button type="button" class="btn btn-sm" @click="reloadAll">
            ↻ {{ bi('Làm mới', '更新', 'Refresh') }}
          </button>
        </div>
      </div>
    </div>

    <!-- Outbox Filter & Table -->
    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field flex-1 min-w-[220px]">
          <label>{{ bi('Tìm kiếm Email', 'メール検索', 'Search Outbox') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_email"
            :placeholder="bi('Email người nhận, tiêu đề, mã OTP, mã chuyến...', '宛先メール・件名・予約番号で検索...', 'Recipient email, subject, booking ref...')"
            maxlength="120"
            v-on="searchInputEvents"
          >
        </div>

        <div class="field w-[225px]">
          <label>{{ bi('Mẫu Email (Template)', 'テンプレート', 'Email Template') }}</label>
          <select v-model="filterTemplate" class="input" data-testid="sel_email_template" @change="onFilterChange">
            <option value="">{{ bi('Tất cả 7 mẫu Email', 'すべてのテンプレート', 'All 7 Templates') }}</option>
            <option value="EML_AUTH_001">EML_AUTH_001 · {{ bi('Mã xác thực OTP', 'OTP認証コード', 'OTP Verification') }}</option>
            <option value="EML_AUTH_002">EML_AUTH_002 · {{ bi('Đăng ký khách lẻ', '個人アカウント登録', 'Account Welcome') }}</option>
            <option value="EML_AUTH_003">EML_AUTH_003 · {{ bi('Cấp tài khoản mới', 'アカウント発行', 'Issued Credentials') }}</option>
            <option value="EML_CORP_001">EML_CORP_001 · {{ bi('Duyệt thành viên DN', '企業メンバー審査', 'Corp Member Result') }}</option>
            <option value="EML_CORP_002">EML_CORP_002 · {{ bi('Duyệt đặt xe DN', '社内配車審査', 'Corp Booking Result') }}</option>
            <option value="EML_DISP_001">EML_DISP_001 · {{ bi('Xác nhận điều phối [M]', '配車確定通知 [M]', 'Dispatch Confirm [M]') }}</option>
            <option value="EML_DISP_002">EML_DISP_002 · {{ bi('Thông báo xe thay thế BU', '代車・BU手配通知', 'Substitute BU Notice') }}</option>
          </select>
        </div>

        <div class="field w-[195px]">
          <label>{{ bi('Trạng thái gửi SMTP', '配信ステータス', 'Delivery Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_email_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả trạng thái', 'すべて', 'All Statuses') }}</option>
            <option value="SENT_SMTP">🟢 SENT_SMTP ({{ bi('Đã gửi SMTP', 'SMTP送信済', 'Sent via SMTP') }})</option>
            <option value="FAILED_SMTP">🔴 FAILED_SMTP ({{ bi('Lỗi SMTP', 'SMTP失敗', 'SMTP Failed') }})</option>
            <option value="LOGGED_ONLY">⚪ LOGGED_ONLY ({{ bi('Chỉ lưu DB', 'DBログのみ', 'Logged Only') }})</option>
          </select>
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_email_outbox">
          <thead>
            <tr>
              <th>{{ bi('Thời gian (UTC)', '送信日時 (UTC)', 'Timestamp (UTC)') }}</th>
              <th>{{ bi('Mẫu Email', 'テンプレート', 'Template') }}</th>
              <th>{{ bi('Người nhận', '宛先メール', 'Recipient') }}</th>
              <th>{{ bi('Ngôn ngữ', '言語', 'Lang') }}</th>
              <th>{{ bi('Tiêu đề Email', '件名', 'Subject') }}</th>
              <th>{{ bi('Trạng thái SMTP', 'SMTP配信状態', 'SMTP Delivery') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!items.length">
              <td colspan="7" class="text-center py-8 text-[var(--nr-text-muted)]">
                {{ loading
                  ? bi('Đang tải nhật ký hộp thư...', '送信ログを読み込み中...', 'Loading email outbox...')
                  : bi('Chưa có email nào khớp bộ lọc. Hãy bấm "Gửi Email / OTP Test" để kiểm tra.', '該当するメール履歴がありません。「テストメール送信」からお試しください。', 'No matching emails found. Click "Send Test Email / OTP" to test.')
                }}
              </td>
            </tr>
            <tr v-for="row in items" :key="row.id">
              <td class="font-mono text-xs text-[#475569]">{{ row.created_at }}</td>
              <td>
                <div class="font-mono text-xs font-bold text-[#1E3A8A]">{{ row.template_id }}</div>
                <div class="text-[11.5px] text-[var(--nr-text-muted)]">{{ templateLabel(row.template_id) }}</div>
              </td>
              <td>
                <div class="font-semibold text-[#0F172A]">{{ row.recipient_email }}</div>
                <div v-if="row.related_entity_id" class="text-[11px] font-mono text-[#64748B]">
                  Ref: {{ row.related_entity_id }}
                </div>
              </td>
              <td>
                <span class="badge info uppercase">{{ row.lang }}</span>
              </td>
              <td class="cell-wrap min-w-[240px] max-w-[380px]">
                <div class="font-semibold text-[#0F172A] line-clamp-2">{{ row.subject }}</div>
              </td>
              <td>
                <span class="badge" :class="deliveryBadgeClass(row.delivery_status)">
                  {{ deliveryBadgeText(row.delivery_status) }}
                </span>
                <div v-if="row.smtp_target" class="text-[11px] font-mono text-[#64748B] mt-0.5">
                  {{ row.smtp_target }}
                </div>
                <div v-if="row.delivery_error" class="text-[11px] text-[#DC2626] mt-0.5 max-w-[220px] truncate" :title="row.delivery_error">
                  {{ row.delivery_error }}
                </div>
              </td>
              <td>
                <div class="flex items-center gap-1.5">
                  <button type="button" class="btn btn-sm" @click="viewRow = row">
                    👁 {{ bi('Xem', '詳細', 'View') }}
                  </button>
                  <button
                    v-if="smtpConfig.enabled"
                    type="button"
                    class="btn btn-sm"
                    :disabled="resendingId === row.id"
                    @click="onResendRow(row)"
                  >
                    {{ resendingId === row.id ? '...' : `↻ ${bi('Gửi lại', '再送', 'Resend')}` }}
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
        :total="total"
      />
    </div>

    <EmailSmtpConfigModal
      :open="smtpModalOpen"
      :smtp-config="smtpConfig"
      @close="smtpModalOpen = false"
      @saved="applySmtpDto"
    />

    <EmailTestAndPreviewModals
      :test-open="testModalOpen"
      :smtp-config="smtpConfig"
      :view-row="viewRow"
      :resending-id="resendingId"
      @close-test="testModalOpen = false"
      @test-dispatched="loadOutbox"
      @close-view="viewRow = null"
      @resend="onResendRow"
    />
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { AlertCircle, CheckCircle2, Mail, Send, Server, Settings } from 'lucide-vue-next'
import EmailSmtpConfigModal from '~/components/email/EmailSmtpConfigModal.vue'
import EmailTestAndPreviewModals from '~/components/email/EmailTestAndPreviewModals.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { useNori } from '~/composables/useNori'
import { apiRequest, buildQuery } from '~/lib/noriApi'
import {
  deliveryBadgeClass,
  type EmailOutboxPagedRes,
  type EmailOutboxRow,
  type EmailOutboxSummary,
  type SmtpSettingsDto
} from '~/types/emailSettings'
import { isCallerAbortError, useSmartFilterSearch } from '~/composables/useSmartFilterSearch'

const { bi, toast } = useNori()

const loading = ref(false)
const items = ref<EmailOutboxRow[]>([])
const total = ref(0)
const page = ref(1)
const pageSize = ref(10)
const searchKw = ref('')
const filterTemplate = ref('')
const filterStatus = ref('')

const summary = reactive<EmailOutboxSummary>({
  total_all: 0,
  sent_smtp_count: 0,
  failed_smtp_count: 0,
  logged_only_count: 0
})

const smtpSuccessRatePct = computed(() => {
  const attempted = summary.sent_smtp_count + summary.failed_smtp_count
  if (attempted <= 0) return summary.total_all > 0 ? 0 : 100
  return Math.round((summary.sent_smtp_count / attempted) * 100)
})

const smtpSuccessSegs = computed(() => Math.round((smtpSuccessRatePct.value / 100) * 10))

function quickFilterEmailStatus(next: string): void {
  filterStatus.value = next
  onFilterChange()
}

const smtpConfig = reactive<SmtpSettingsDto>({
  enabled: true,
  provider_preset: 'MAILPIT',
  smtp_host: '127.0.0.1',
  smtp_port: 1029,
  tls_mode: 'none',
  smtp_username: '',
  has_password: false,
  smtp_password_masked: '',
  from_name: 'NORI Control',
  from_email: 'no-reply@nori-car.vn',
  mailpit_web_url: 'http://localhost:8029',
  config_source: 'ENV',
  updated_at: ''
})

const smtpModalOpen = ref(false)
const testModalOpen = ref(false)
const viewRow = ref<EmailOutboxRow | null>(null)
const resendingId = ref<string | null>(null)
const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  page,
  pageSize,
  onCommit: ({ signal }) => loadOutbox(signal)
})

function applySmtpDto(dto: SmtpSettingsDto): void {
  Object.assign(smtpConfig, dto)
}

async function loadSmtpSettings(): Promise<void> {
  const { envelope } = await apiRequest<SmtpSettingsDto>('/emails/smtp-settings')
  if (envelope.ok && envelope.data) {
    applySmtpDto(envelope.data)
  }
}

async function loadOutbox(signal?: AbortSignal): Promise<void> {
  const activeSignal = signal ?? nextAbortSignal()
  loading.value = true
  try {
    const qs = buildQuery({
      q: searchKw.value.trim() || undefined,
      template_id: filterTemplate.value || undefined,
      delivery_status: filterStatus.value || undefined,
      page: page.value,
      per_page: pageSize.value
    })
    const { envelope } = await apiRequest<EmailOutboxPagedRes>(`/emails/outbox/paged${qs}`, {
      signal: activeSignal
    })
    if (envelope.ok && envelope.data) {
      items.value = envelope.data.items
      total.value = envelope.data.total
      Object.assign(summary, envelope.data.summary)
    }
  } catch (err) {
    if (!isCallerAbortError(err, activeSignal)) {
      throw err
    }
  } finally {
    if (!activeSignal.aborted) {
      loading.value = false
    }
  }
}

async function reloadAll(): Promise<void> {
  await Promise.all([loadSmtpSettings(), loadOutbox()])
}

function onFilterChange(): void {
  triggerFilterReload()
}

async function onResendRow(row: EmailOutboxRow): Promise<void> {
  resendingId.value = row.id
  const { envelope } = await apiRequest<{ delivery_status: string, smtp_target: string, delivery_error: string }>(
    `/emails/outbox/${encodeURIComponent(row.id)}/resend`,
    { method: 'POST' }
  )
  resendingId.value = null
  if (envelope.ok && envelope.data) {
    const result = envelope.data
    await loadOutbox()
    if (viewRow.value && viewRow.value.id === row.id) {
      viewRow.value = items.value.find(i => i.id === row.id) || null
    }
    if (result.delivery_status === 'SENT_SMTP') {
      toast(
        bi(
          `Đã gửi lại thành công tới ${row.recipient_email} (${result.smtp_target})`,
          `${row.recipient_email} へのSMTP再送が完了しました`,
          `Successfully resent to ${row.recipient_email} (${result.smtp_target})`
        ),
        'Success'
      )
    } else {
      toast(result.delivery_error || 'SMTP Error', 'Error')
    }
  } else {
    toast(envelope.code || 'MSG-COM-E01', 'Error')
  }
}

function deliveryBadgeText(st: string): string {
  if (st === 'SENT_SMTP') return bi('Đã gửi SMTP', 'SMTP送信済', 'Sent SMTP')
  if (st === 'FAILED_SMTP') return bi('Lỗi SMTP', 'SMTP失敗', 'Failed SMTP')
  return bi('Chỉ lưu DB', 'DBログのみ', 'Logged Only')
}

function templateLabel(tpl: string): string {
  switch (tpl) {
    case 'EML_AUTH_001':
      return bi('Mã xác thực OTP', 'OTP認証コード', 'OTP Verification')
    case 'EML_AUTH_002':
      return bi('Đăng ký khách lẻ', '個人登録完了', 'Welcome Individual')
    case 'EML_AUTH_003':
      return bi('Cấp tài khoản mới', 'アカウント発行', 'Issued Credentials')
    case 'EML_CORP_001':
      return bi('Duyệt thành viên DN', '企業メンバー結果', 'Corp Member Result')
    case 'EML_CORP_002':
      return bi('Duyệt đặt xe DN', '社内配車審査結果', 'Corp Booking Result')
    case 'EML_DISP_001':
      return bi('Xác nhận điều phối [M]', '配車確定通知 [M]', 'Dispatch Confirm [M]')
    case 'EML_DISP_002':
      return bi('Xe / Tài xế thay thế BU', '代車・BU手配通知', 'Substitute BU Notice')
    default:
      return tpl
  }
}

onMounted(() => {
  void reloadAll()
})
</script>
