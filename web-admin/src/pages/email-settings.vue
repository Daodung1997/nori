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
      <button type="button" class="btn" data-testid="btn_open_test_email" @click="openTestModal">
        <Send class="w-4 h-4 shrink-0" />
        <span>{{ bi('Gửi Email / OTP Test', 'テストメール送信', 'Send Test Email / OTP') }}</span>
      </button>
      <button type="button" class="btn btn-primary" data-testid="btn_open_smtp_config" @click="openSmtpModal">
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
        @click="openSmtpModal"
        @keydown.enter.prevent="openSmtpModal"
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
            @input="onSearchInput"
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

    <!-- Modal 1: Configure SMTP Server (Mailpit / Gmail / Resend / AWS SES) -->
    <div v-if="smtpModalOpen" class="nr-modal-backdrop" data-testid="dlg_smtp_settings" @click.self="!savingSmtp && (smtpModalOpen = false)">
      <div class="nr-modal nr-modal-lg">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <Settings class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ bi('Cấu hình Máy chủ Gửi Email (SMTP)', 'SMTPメールサーバー設定', 'SMTP Mail Server Configuration') }}</div>
              <div class="nr-modal-sub">{{ bi('Hỗ trợ Mailpit Local, Mailtrap Cloud, Gmail App Password, Resend và AWS SES', 'Mailpit・Mailtrap・Gmail・Resend・AWS SES対応', 'Supports Mailpit, Mailtrap, Gmail App Password, Resend, and AWS SES') }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingSmtp" @click="smtpModalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>

        <div class="nr-modal-body">
          <NoriFormLoading :submitting="savingSmtp" :rows="4">
          <div class="space-y-4">
          <!-- 1-Click Presets -->
          <div>
            <div class="text-xs font-bold text-[#334155] mb-1.5">
              {{ bi('Chọn nhanh Cấu hình mẫu (1-Click Preset):', 'プリセットをワンクリック適用:', 'Quick Configuration Presets:') }}
            </div>
            <div class="flex flex-wrap gap-1.5">
              <button
                type="button"
                class="btn btn-sm"
                :class="smtpForm.provider_preset === 'MAILPIT' && smtpForm.enabled ? 'btn-primary' : ''"
                data-testid="btn_preset_mailpit"
                @click="applyPreset('MAILPIT')"
              >
                🧪 Mailpit Local (:1029)
              </button>
              <button
                type="button"
                class="btn btn-sm"
                :class="smtpForm.provider_preset === 'MAILTRAP' && smtpForm.enabled ? 'btn-primary' : ''"
                @click="applyPreset('MAILTRAP')"
              >
                🌐 Mailtrap Cloud (:2525)
              </button>
              <button
                type="button"
                class="btn btn-sm"
                :class="smtpForm.provider_preset === 'GMAIL' && smtpForm.enabled ? 'btn-primary' : ''"
                data-testid="btn_preset_gmail"
                @click="applyPreset('GMAIL')"
              >
                📮 Gmail SMTP (:587 App Password)
              </button>
              <button
                type="button"
                class="btn btn-sm"
                :class="smtpForm.provider_preset === 'RESEND' && smtpForm.enabled ? 'btn-primary' : ''"
                @click="applyPreset('RESEND')"
              >
                ⚡ Resend SMTP (:465)
              </button>
              <button
                type="button"
                class="btn btn-sm"
                :class="smtpForm.provider_preset === 'AWS_SES' && smtpForm.enabled ? 'btn-primary' : ''"
                @click="applyPreset('AWS_SES')"
              >
                ☁️ AWS SES (:587)
              </button>
              <button
                type="button"
                class="btn btn-sm"
                :class="!smtpForm.enabled ? 'btn-primary' : ''"
                @click="applyPreset('LOG_ONLY')"
              >
                📝 {{ bi('Chỉ ghi DB Log (Tắt SMTP)', 'DBログのみ (SMTP無効)', 'DB Log Only (Disable SMTP)') }}
              </button>
            </div>
          </div>

          <!-- Mailtrap Cloud Helpful Notice -->
          <div
            v-if="smtpForm.provider_preset === 'MAILTRAP' && smtpForm.enabled"
            class="rounded-lg border border-[#A7F3D0] bg-[#ECFDF5] p-3 text-[12.5px] text-[#065F46] leading-relaxed"
          >
            <strong>🌐 {{ bi('Hướng dẫn lấy Username & Password miễn phí của Mailtrap (30 giây):', 'Mailtrap無料アカウントの認証情報取得手順:', 'How to get your free Mailtrap Sandbox Username & Password:') }}</strong>
            <div class="mt-1">
              1. {{ bi('Đăng nhập miễn phí bằng Google/GitHub tại:', 'Google/GitHubで無料ログイン:', 'Sign in for free at:') }}
              <a href="https://mailtrap.io/inboxes" target="_blank" rel="noopener noreferrer" class="font-bold underline text-[#047857]">
                https://mailtrap.io/inboxes ↗
              </a>
            </div>
            <div>
              {{ bi(
                '2. Chọn "Sandbox → Inboxes → My Inbox" → bấm tab "Integration / Show Credentials (SMTP)".',
                '2. 「Sandbox → Inboxes → My Inbox」を開き、「SMTP Credentials」を表示します。',
                '2. Open "Sandbox → Inboxes → My Inbox" → click "Show Credentials (SMTP)".'
              ) }}
            </div>
            <div>
              {{ bi(
                '3. Copy "Username" (chuỗi 14 ký tự) và "Password" dán vào 2 ô Tài khoản & Mật khẩu bên dưới rồi bấm Lưu Cấu hình SMTP.',
                '3. 「Username」と「Password」を下の2項目に貼り付けて保存してください。',
                '3. Paste your Mailtrap "Username" and "Password" into the two fields below and click Save.'
              ) }}
            </div>
          </div>

          <!-- Gmail Helpful Notice -->
          <div
            v-if="smtpForm.provider_preset === 'GMAIL' && smtpForm.enabled"
            class="rounded-lg border border-[#BFDBFE] bg-[#EFF6FF] p-3 text-[12.5px] text-[#1E3A8A] leading-relaxed"
          >
            <strong>💡 {{ bi('Hướng dẫn gửi Email thật bằng Gmail:', 'Gmail実メール送信の手順:', 'How to use Real Gmail SMTP:') }}</strong>
            <div class="mt-1">
              {{ bi(
                '1. Bật Xác minh 2 bước trong Google Account → mục "Mật khẩu ứng dụng (App Passwords)" → tạo mã 16 ký tự.',
                '1. Googleアカウントで2段階認証を有効化し、「アプリパスワード」から16桁のコードを発行します。',
                '1. Enable 2-Step Verification in your Google Account → "App Passwords" → generate a 16-character code.'
              ) }}
            </div>
            <div>
              {{ bi(
                '2. Điền địa chỉ Gmail của bạn vào cả 2 ô "Tài khoản SMTP" và "Email người gửi", dán mã 16 ký tự vào ô "Mật khẩu SMTP / App Password" (hệ thống tự loại bỏ khoảng trắng).',
                '2. 「SMTPユーザー名」と「送信元メールアドレス」にGmailアドレスを入力し、16桁のアプリパスワードを入力してください。',
                '2. Enter your Gmail address in both "SMTP Username" and "Sender Email", and paste the 16-char App Password into "SMTP Password" (spaces are stripped automatically).'
              ) }}
            </div>
          </div>

          <label class="flex items-center gap-2.5 p-2.5 rounded-lg border border-[#CBD5E1] bg-[#F8FAFC] cursor-pointer">
            <input v-model="smtpForm.enabled" type="checkbox" class="w-4 h-4 accent-[#1E3A8A]">
            <span class="text-[13px] font-bold text-[#0F172A]">
              {{ bi('Kích hoạt gửi Email thực tế qua giao thức SMTP', '標準SMTPプロトコルによる実メール送信を有効にする', 'Enable Real RFC-5322 SMTP Email Delivery') }}
            </span>
          </label>

          <div class="form-grid">
            <div class="field">
              <label>{{ bi('Máy chủ SMTP (Host) *', 'SMTPホスト *', 'SMTP Host *') }}</label>
              <input
                v-model="smtpForm.smtp_host"
                class="input"
                :class="{ invalid: smtpVal.err('smtp_host') }"
                :disabled="!smtpForm.enabled"
                placeholder="127.0.0.1 / smtp.gmail.com"
                @input="smtpVal.touch('smtp_host')"
                @blur="smtpVal.touch('smtp_host')"
              >
              <div v-if="smtpVal.err('smtp_host')" class="field-error">{{ smtpVal.err('smtp_host') }}</div>
            </div>

            <div class="field">
              <label>{{ bi('Cổng SMTP (Port) *', 'SMTPポート *', 'SMTP Port *') }}</label>
              <input
                v-model.number="smtpForm.smtp_port"
                type="number"
                min="1"
                max="65535"
                class="input"
                :class="{ invalid: smtpVal.err('smtp_port') }"
                :disabled="!smtpForm.enabled"
                placeholder="1029 / 2525 / 587 / 465"
                @input="smtpVal.touch('smtp_port')"
                @blur="smtpVal.touch('smtp_port')"
              >
              <div v-if="smtpVal.err('smtp_port')" class="field-error">{{ smtpVal.err('smtp_port') }}</div>
            </div>

            <div class="field">
              <label>{{ bi('Chế độ Bảo mật TLS', '暗号化モード (TLS)', 'TLS Encryption Mode') }}</label>
              <select v-model="smtpForm.tls_mode" class="input" :disabled="!smtpForm.enabled">
                <option value="none">NONE ({{ bi('Mailpit Local / Nội bộ', 'Mailpitローカル用', 'Local Mailpit / Plain') }})</option>
                <option value="starttls">STARTTLS ({{ bi('Chuẩn cổng 587 — Gmail / AWS SES', 'ポート587標準 — Gmail / SES', 'Port 587 — Gmail / AWS SES') }})</option>
                <option value="tls">TLS / SSL ({{ bi('Chuẩn cổng 465 — Resend / SMTPS', 'ポート465標準 — Resend / SMTPS', 'Port 465 — Resend / SMTPS') }})</option>
              </select>
            </div>

            <div class="field">
              <label>{{ bi('URL Web UI Mailpit (Tùy chọn)', 'Mailpit Web UI URL (任意)', 'Mailpit Web UI URL (Optional)') }}</label>
              <input
                v-model="smtpForm.mailpit_web_url"
                class="input"
                placeholder="http://localhost:8029"
              >
            </div>

            <div class="field">
              <label>
                {{ bi('Tài khoản đăng nhập SMTP (Username)', 'SMTPユーザー名', 'SMTP Username') }}
                <span v-if="requiresSmtpAuth" class="text-[#DC2626] font-bold">*</span>
              </label>
              <input
                v-model="smtpForm.smtp_username"
                class="input"
                :class="{ invalid: smtpVal.err('smtp_username') }"
                :disabled="!smtpForm.enabled"
                :placeholder="smtpForm.provider_preset === 'MAILPIT'
                  ? bi('Để trống với Mailpit', 'Mailpitは空欄可', 'Leave empty for Mailpit')
                  : smtpForm.provider_preset === 'MAILTRAP'
                    ? bi('VD: a1b2c3d4e5f6g7 (lấy từ Mailtrap Inbox)', '例: a1b2c3d4e5f6g7', 'e.g. a1b2c3d4e5f6g7')
                    : 'your-email@gmail.com'"
                @input="smtpVal.touch('smtp_username')"
                @blur="smtpVal.touch('smtp_username')"
              >
              <div v-if="smtpVal.err('smtp_username')" class="field-error">{{ smtpVal.err('smtp_username') }}</div>
            </div>

            <div class="field">
              <label>
                {{ bi('Mật khẩu SMTP / App Password', 'SMTPパスワード / アプリPW', 'SMTP Password / App Password') }}
                <span v-if="requiresSmtpAuth && !(smtpConfig.has_password && smtpConfig.provider_preset === smtpForm.provider_preset)" class="text-[#DC2626] font-bold">*</span>
                <span v-if="smtpConfig.has_password && smtpConfig.provider_preset === smtpForm.provider_preset" class="text-[11px] text-[#15803D] font-normal">
                  ({{ bi('Đã lưu — để trống nếu giữ nguyên', '保存済 — 変更しない場合は空欄', 'Saved — leave blank to keep') }})
                </span>
              </label>
              <input
                v-model="smtpForm.smtp_password"
                type="password"
                autocomplete="new-password"
                class="input"
                :class="{ invalid: smtpVal.err('smtp_password') }"
                :disabled="!smtpForm.enabled"
                :placeholder="(smtpConfig.has_password && smtpConfig.provider_preset === smtpForm.provider_preset)
                  ? '••••••••••••'
                  : smtpForm.provider_preset === 'MAILTRAP'
                    ? bi('Nhập Password của Mailtrap Inbox', 'MailtrapのPasswordを入力', 'Enter Mailtrap Inbox Password')
                    : 'abcd efgh ijkl mnop'"
                @input="smtpVal.touch('smtp_password')"
                @blur="smtpVal.touch('smtp_password')"
              >
              <div v-if="smtpVal.err('smtp_password')" class="field-error">{{ smtpVal.err('smtp_password') }}</div>
            </div>

            <div class="field">
              <label>{{ bi('Tên hiển thị Người gửi *', '送信者表示名 *', 'Sender Display Name *') }}</label>
              <input
                v-model="smtpForm.from_name"
                class="input"
                placeholder="NORI Control"
              >
            </div>

            <div class="field">
              <label>{{ bi('Địa chỉ Email Người gửi (From) *', '送信元メールアドレス *', 'Sender Email Address *') }}</label>
              <input
                v-model="smtpForm.from_email"
                type="email"
                class="input"
                :class="{ invalid: smtpVal.err('from_email') }"
                placeholder="no-reply@nori-car.vn"
                @input="smtpVal.touch('from_email')"
                @blur="smtpVal.touch('from_email')"
              >
              <div v-if="smtpVal.err('from_email')" class="field-error">{{ smtpVal.err('from_email') }}</div>
            </div>
          </div>
          </div>
          </NoriFormLoading>
        </div>

        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-secondary" :disabled="savingSmtp" @click="onResetToEnv">
            <RotateCcw class="w-4 h-4 shrink-0" />
            <span>{{ bi('Khôi phục theo file .env', '.env設定に戻す', 'Reset to .env Defaults') }}</span>
          </button>
          <div class="spacer" />
          <button type="button" class="btn nr-btn-cancel" :disabled="savingSmtp" @click="smtpModalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng', '閉じる', 'Cancel') }}</span>
          </button>
          <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_save_smtp" :disabled="savingSmtp" @click="onSaveSmtp">
            <Loader2 v-if="savingSmtp" class="w-4 h-4 animate-spin shrink-0" />
            <Save v-else class="w-4 h-4 shrink-0" />
            <span>{{ savingSmtp ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu Cấu hình SMTP', 'SMTP設定を保存', 'Save SMTP Settings') }}</span>
          </button>
        </div>
      </div>
    </div>

    <!-- Modal 2: Send Live Test Email / OTP -->
    <div v-if="testModalOpen" class="nr-modal-backdrop" data-testid="dlg_test_email" @click.self="!sendingTest && (testModalOpen = false)">
      <div class="nr-modal nr-modal-md">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon teal">
              <Mail class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ bi('Gửi Email / Mã OTP Kiểm thử', 'テストメール・OTP送信', 'Send Test Email / Sample OTP') }}</div>
              <div class="nr-modal-sub">{{ bi('Kiểm tra trực tiếp kết nối SMTP và giao diện mẫu Email đơn ngữ', 'SMTP接続とメールテンプレートの即時送信テスト', 'Verify live SMTP transport and single-language email template') }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="sendingTest" @click="testModalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>

        <div class="nr-modal-body">
          <NoriFormLoading :submitting="sendingTest" :rows="3">
          <div class="space-y-3.5">
          <div class="rounded-lg border border-[#CBD5E1] bg-[#F8FAFC] p-3 text-xs text-[#334155]">
            <div>
              <strong>{{ bi('Máy chủ hiện tại:', '現在の送信先サーバー:', 'Active Transport:') }}</strong>
              {{ smtpConfig.enabled ? `${smtpConfig.provider_preset} · ${smtpConfig.smtp_host}:${smtpConfig.smtp_port} (${smtpConfig.tls_mode.toUpperCase()})` : 'LOG_ONLY (DB)' }}
            </div>
            <div class="mt-0.5">
              <strong>From:</strong> {{ smtpConfig.from_name }} &lt;{{ smtpConfig.from_email }}&gt;
            </div>
          </div>

          <div class="field">
            <label>{{ bi('Email người nhận kiểm thử *', 'テスト送信先メールアドレス *', 'Recipient Email Address *') }}</label>
            <input
              v-model="testForm.recipient_email"
              type="email"
              class="input"
              :class="{ invalid: testVal.err('recipient_email') }"
              data-testid="inp_test_recipient"
              placeholder="admin@nori-car.vn / your-email@gmail.com"
              @input="testVal.touch('recipient_email')"
              @blur="testVal.touch('recipient_email')"
            >
            <div v-if="testVal.err('recipient_email')" class="field-error">{{ testVal.err('recipient_email') }}</div>
          </div>

          <div class="form-grid">
            <div class="field">
              <label>{{ bi('Mẫu Email kiểm thử', 'テスト用テンプレート', 'Email Template') }}</label>
              <select v-model="testForm.template_id" class="input">
                <option value="EML_AUTH_001">EML_AUTH_001 · {{ bi('Mã xác thực OTP (6 số)', 'OTP認証コード (6桁)', '6-Digit OTP Verification') }}</option>
                <option value="EML_DISP_001">EML_DISP_001 · {{ bi('Xác nhận Lịch xe [M]', '配車確定通知 [M]', 'Dispatch Confirmation [M]') }}</option>
                <option value="EML_DISP_002">EML_DISP_002 · {{ bi('Thông báo Xe thay thế BU', '代車・BU手配通知', 'Substitute BU Notice') }}</option>
                <option value="EML_AUTH_002">EML_AUTH_002 · {{ bi('Chào mừng Đăng ký mới', 'アカウント登録完了', 'Welcome Registration') }}</option>
                <option value="EML_AUTH_003">EML_AUTH_003 · {{ bi('Cấp tài khoản hệ thống', 'アカウント発行通知', 'Account Credentials') }}</option>
              </select>
            </div>

            <div class="field">
              <label>{{ bi('Ngôn ngữ Email (Đơn ngữ)', 'メール言語 (単一言語)', 'Email Language (Single-Lang)') }}</label>
              <select v-model="testForm.lang" class="input">
                <option value="vi">🇻🇳 Tiếng Việt (vi)</option>
                <option value="ja">🇯🇵 日本語 (ja)</option>
                <option value="en">🇬🇧 English (en)</option>
              </select>
            </div>
          </div>

          <!-- Test Delivery Result Box -->
          <div
            v-if="lastTestResult"
            class="rounded-lg border p-3 text-xs space-y-1"
            :class="lastTestResult.delivery_status === 'SENT_SMTP'
              ? 'border-[#86EFAC] bg-[#F0FDF4] text-[#14532D]'
              : lastTestResult.delivery_status === 'FAILED_SMTP'
                ? 'border-[#FCA5A5] bg-[#FEF2F2] text-[#7F1D1D]'
                : 'border-[#CBD5E1] bg-[#F8FAFC] text-[#334155]'"
            data-testid="box_test_result"
          >
            <div class="font-extrabold text-[13px]">
              {{ lastTestResult.delivery_status === 'SENT_SMTP'
                ? `✅ ${bi('Đã gửi SMTP thành công!', 'SMTP送信に成功しました！', 'SMTP Email Delivered Successfully!')}`
                : lastTestResult.delivery_status === 'FAILED_SMTP'
                  ? `❌ ${bi('Gửi SMTP thất bại (đã ghi log lỗi)', 'SMTP送信に失敗しました', 'SMTP Delivery Failed')}`
                  : `ℹ️ ${bi('Đã ghi vào DB Outbox (chế độ tắt SMTP)', 'DBログに記録しました', 'Logged to DB Outbox')}`
              }}
            </div>
            <div><strong>Subject:</strong> {{ lastTestResult.subject }}</div>
            <div><strong>Target:</strong> {{ lastTestResult.smtp_target }}</div>
            <div v-if="lastTestResult.otp_sample">
              <strong>{{ bi('Mã OTP mẫu vừa gửi:', '送信されたサンプルOTP:', 'Dispatched Sample OTP:') }}</strong>
              <span class="font-mono font-extrabold text-[14px] ml-1 px-2 py-0.5 rounded bg-white border border-[#93C5FD] text-[#1E3A8A]">
                {{ lastTestResult.otp_sample }}
              </span>
            </div>
            <div v-if="lastTestResult.delivery_error" class="text-[#DC2626] font-semibold">
              <strong>Error:</strong> {{ lastTestResult.delivery_error }}
            </div>
            <div v-if="smtpConfig.mailpit_web_url && lastTestResult.delivery_status === 'SENT_SMTP'" class="pt-1">
              <a
                :href="smtpConfig.mailpit_web_url"
                target="_blank"
                rel="noopener noreferrer"
                class="font-bold text-[#1D4ED8] underline"
              >
                📬 {{ bi('Mở Mailpit ngay để xem Email & OTP vừa nhận ↗', 'Mailpitを開いて受信メールを確認 ↗', 'Open Mailpit Inbox to view received Email & OTP ↗') }}
              </a>
            </div>
          </div>
          </div>
          </NoriFormLoading>
        </div>

        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" :disabled="sendingTest" @click="testModalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
          </button>
          <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_send_test_now" :disabled="sendingTest" @click="onSendTestEmail">
            <Loader2 v-if="sendingTest" class="w-4 h-4 animate-spin shrink-0" />
            <Send v-else class="w-4 h-4 shrink-0" />
            <span>{{ sendingTest ? bi('Đang gửi...', '送信中...', 'Sending...') : bi('Gửi Kiểm thử ngay', '今すぐテスト送信', 'Send Test Now') }}</span>
          </button>
        </div>
      </div>
    </div>

    <!-- Modal 3: View Full Dispatched Email Body (Built-in Cloud Inbox Preview like Mailpit) -->
    <div v-if="viewRow" class="nr-modal-backdrop" data-testid="dlg_view_email" @click.self="!resendingId && (viewRow = null)">
      <div class="nr-modal nr-modal-lg">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <Mail class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ viewRow.template_id }} · {{ viewRow.recipient_email }}</div>
              <div class="nr-modal-sub">{{ viewRow.subject }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" @click="viewRow = null">
            <X class="w-4 h-4" />
          </button>
        </div>
        <div class="nr-modal-body">
          <NoriFormLoading :submitting="resendingId === viewRow.id" :rows="3">
          <div class="space-y-3">
          <div class="grid grid-cols-2 gap-2 text-xs bg-[#F8FAFC] p-3 rounded-lg border border-[#E2E8F0]">
            <div><strong>{{ bi('Thời gian:', '送信日時:', 'Time:') }}</strong> {{ viewRow.created_at }}</div>
            <div><strong>{{ bi('Ngôn ngữ:', '言語:', 'Language:') }}</strong> {{ viewRow.lang.toUpperCase() }}</div>
            <div>
              <strong>{{ bi('Trạng thái:', '状態:', 'Status:') }}</strong>
              <span class="badge ml-1" :class="deliveryBadgeClass(viewRow.delivery_status)">{{ viewRow.delivery_status }}</span>
            </div>
            <div><strong>SMTP:</strong> {{ viewRow.smtp_target || '—' }}</div>
          </div>

          <div v-if="viewRow.delivery_error" class="rounded-lg border border-[#FCA5A5] bg-[#FEF2F2] p-2.5 text-xs text-[#991B1B]">
            <strong>SMTP Error:</strong> {{ viewRow.delivery_error }}
          </div>

          <div class="flex items-center justify-between gap-2">
            <div class="flex items-center gap-1.5">
              <button
                type="button"
                class="btn btn-sm"
                :class="previewTab === 'html' ? 'btn-primary' : ''"
                @click="previewTab = 'html'"
              >
                🎨 {{ bi('Giao diện Hộp thư HTML (như Mailpit)', 'HTMLプレビュー (Mailpit風)', 'HTML Inbox Preview') }}
              </button>
              <button
                type="button"
                class="btn btn-sm"
                :class="previewTab === 'text' ? 'btn-primary' : ''"
                @click="previewTab = 'text'"
              >
                📄 {{ bi('Bản Text gốc', 'プレーンテキスト', 'Plain Text') }}
              </button>
            </div>
            <button
              v-if="extractOtpCode(viewRow)"
              type="button"
              class="btn btn-sm"
              @click="copyOtp(extractOtpCode(viewRow))"
            >
              📋 {{ bi(`Copy OTP: ${extractOtpCode(viewRow)}`, `OTPコピー: ${extractOtpCode(viewRow)}`, `Copy OTP: ${extractOtpCode(viewRow)}`) }}
            </button>
          </div>

          <!-- Styled HTML Email Preview (Works on Render/Vercel Cloud without needing external Mailpit) -->
          <div v-if="previewTab === 'html'" class="p-4 rounded-xl bg-[#F1F5F9] border border-[#CBD5E1]">
            <div class="max-w-[560px] mx-auto bg-white border border-[#E2E8F0] rounded-xl overflow-hidden shadow-sm">
              <div class="bg-gradient-to-br from-[#1E3A8A] to-[#1D4ED8] px-5 py-4 text-white">
                <div class="text-[11.5px] font-bold opacity-90 tracking-wide">
                  {{ viewRow.lang === 'ja'
                    ? 'NORI Control 配車・運行管理'
                    : viewRow.lang === 'en'
                      ? 'NORI Control Vehicle Dispatch'
                      : 'NORI Control · Điều hành & Đặt xe'
                  }}
                </div>
                <div class="text-[16px] font-extrabold mt-1">
                  {{ viewRow.subject }}
                </div>
              </div>
              <div class="p-5 space-y-2.5">
                <div
                  v-if="extractOtpCode(viewRow)"
                  class="my-2 py-3.5 px-4 bg-[#EFF6FF] border border-dashed border-[#3B82F6] rounded-xl text-center"
                >
                  <div class="text-[11.5px] font-bold uppercase tracking-wider text-[#1D4ED8] mb-1">
                    {{ viewRow.lang === 'ja'
                      ? 'ワンタイム認証コード（OTP）'
                      : viewRow.lang === 'en'
                        ? 'One-Time Verification Code (OTP)'
                        : 'Mã xác thực một lần (OTP)'
                    }}
                  </div>
                  <div class="font-mono text-[28px] font-extrabold tracking-[8px] text-[#1E3A8A]">
                    {{ extractOtpCode(viewRow) }}
                  </div>
                </div>
                <p
                  v-for="(line, idx) in viewRow.body.split('\n')"
                  :key="idx"
                  class="text-[14px] leading-relaxed text-[#1E293B] m-0 min-h-[10px]"
                >
                  {{ line }}
                </p>
              </div>
              <div class="px-5 py-3 bg-[#F8FAFC] border-t border-[#E2E8F0] text-[11.5px] text-[#64748B]">
                {{ viewRow.lang === 'ja'
                  ? '本メールは NORI Control システムより自動送信されています。返信は不要です。'
                  : viewRow.lang === 'en'
                    ? 'This is an automated message from NORI Control System. Please do not reply directly.'
                    : 'Email được gửi tự động từ hệ thống NORI Control. Vui lòng không trả lời trực tiếp email này.'
                }}
              </div>
            </div>
          </div>

          <div v-else class="space-y-2.5">
            <div>
              <div class="text-xs font-bold text-[#475569] mb-1">{{ bi('Tiêu đề (Subject):', '件名:', 'Subject:') }}</div>
              <div class="p-2.5 rounded-lg border border-[#CBD5E1] bg-white font-bold text-[13.5px] text-[#0F172A]">
                {{ viewRow.subject }}
              </div>
            </div>
            <div>
              <div class="text-xs font-bold text-[#475569] mb-1">{{ bi('Nội dung Email (Đơn ngữ chuẩn Spec):', '本文 (単一言語):', 'Email Body (Single-Language):') }}</div>
              <pre class="p-3 rounded-lg border border-[#CBD5E1] bg-[#F8FAFC] text-[13px] text-[#1E293B] whitespace-pre-wrap font-sans leading-relaxed m-0">{{ viewRow.body }}</pre>
            </div>
          </div>
          </div>
          </NoriFormLoading>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" @click="viewRow = null">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
          </button>
          <button
            v-if="smtpConfig.enabled"
            type="button"
            class="btn btn-primary nr-btn-submit"
            :disabled="resendingId === viewRow.id"
            @click="onResendRow(viewRow)"
          >
            <Loader2 v-if="resendingId === viewRow.id" class="w-4 h-4 animate-spin shrink-0" />
            <RotateCcw v-else class="w-4 h-4 shrink-0" />
            <span>{{ bi('Gửi lại Email này qua SMTP', 'このメールをSMTPで再送', 'Resend via SMTP') }}</span>
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { AlertCircle, CheckCircle2, Loader2, Mail, RotateCcw, Save, Send, Server, Settings, X } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'
import { useFormValidation } from '~/composables/useFormValidation'
import { useNori } from '~/composables/useNori'
import { apiRequest, authAccountRef, buildQuery } from '~/lib/noriApi'
import type { NoriLang } from '~/types/nori'

interface SmtpSettingsDto {
  enabled: boolean
  provider_preset: string
  smtp_host: string
  smtp_port: number
  tls_mode: 'none' | 'starttls' | 'tls'
  smtp_username: string
  has_password: boolean
  smtp_password_masked: string
  from_name: string
  from_email: string
  mailpit_web_url: string
  config_source: string
  updated_at: string
}

interface EmailOutboxRow {
  id: string
  template_id: string
  recipient_email: string
  lang: string
  subject: string
  body: string
  related_entity_id: string
  delivery_status: string
  smtp_target: string
  delivery_error: string
  created_at: string
}

interface EmailOutboxSummary {
  total_all: number
  sent_smtp_count: number
  failed_smtp_count: number
  logged_only_count: number
}

interface EmailOutboxPagedRes {
  total: number
  page: number
  per_page: number
  summary: EmailOutboxSummary
  items: EmailOutboxRow[]
}

interface TestEmailResultDto {
  log_id: string | null
  template_id: string
  recipient_email: string
  lang: string
  subject: string
  otp_sample: string | null
  delivery_status: string
  smtp_target: string
  delivery_error: string
}

const { bi, lang, toast } = useNori()

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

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
const savingSmtp = ref(false)
const smtpForm = reactive({
  enabled: true,
  provider_preset: 'MAILPIT',
  smtp_host: '127.0.0.1',
  smtp_port: 1029,
  tls_mode: 'none' as 'none' | 'starttls' | 'tls',
  smtp_username: '',
  smtp_password: '',
  from_name: 'NORI Control',
  from_email: 'no-reply@nori-car.vn',
  mailpit_web_url: 'http://localhost:8029'
})

const requiresSmtpAuth = computed(() =>
  smtpForm.enabled && ['MAILTRAP', 'GMAIL', 'RESEND', 'AWS_SES'].includes(smtpForm.provider_preset)
)

type SmtpField = 'smtp_host' | 'smtp_port' | 'smtp_username' | 'smtp_password' | 'from_email'
const smtpVal = useFormValidation<SmtpField>(() => {
  const errs: Partial<Record<SmtpField, string>> = {}
  if (smtpForm.enabled && !smtpForm.smtp_host.trim()) {
    errs.smtp_host = bi('Vui lòng nhập địa chỉ máy chủ SMTP.', 'SMTPホストを入力してください。', 'SMTP host is required.')
  }
  if (smtpForm.enabled && (!smtpForm.smtp_port || smtpForm.smtp_port < 1 || smtpForm.smtp_port > 65535)) {
    errs.smtp_port = bi('Cổng SMTP phải từ 1 đến 65535.', 'ポートは1〜65535の範囲で指定してください。', 'Port must be between 1 and 65535.')
  }
  if (requiresSmtpAuth.value && !smtpForm.smtp_username.trim()) {
    errs.smtp_username = smtpForm.provider_preset === 'MAILTRAP'
      ? bi('Mailtrap bắt buộc nhập Username của Inbox (lấy tại Mailtrap → My Inbox → SMTP Credentials).', 'MailtrapのInbox Usernameを入力してください。', 'Mailtrap Inbox Username is required.')
      : bi('Vui lòng nhập Tài khoản đăng nhập SMTP (Username).', 'SMTPユーザー名を入力してください。', 'SMTP username is required.')
  }
  const hasSavedPwForSamePreset = smtpConfig.has_password && smtpConfig.provider_preset === smtpForm.provider_preset
  if (requiresSmtpAuth.value && !hasSavedPwForSamePreset && !smtpForm.smtp_password.trim()) {
    errs.smtp_password = smtpForm.provider_preset === 'MAILTRAP'
      ? bi('Mailtrap bắt buộc nhập Password của Inbox.', 'MailtrapのInbox Passwordを入力してください。', 'Mailtrap Inbox Password is required.')
      : bi('Vui lòng nhập Mật khẩu SMTP / App Password.', 'SMTPパスワードを入力してください。', 'SMTP password is required.')
  }
  if (!smtpForm.from_email.trim() || !EMAIL_RE.test(smtpForm.from_email.trim())) {
    errs.from_email = bi('Email người gửi không đúng định dạng.', '送信元メール形式が不正です。', 'Invalid sender email format.')
  }
  return errs
})

const testModalOpen = ref(false)
const sendingTest = ref(false)
const lastTestResult = ref<TestEmailResultDto | null>(null)
const testForm = reactive({
  recipient_email: '',
  template_id: 'EML_AUTH_001',
  lang: 'vi' as NoriLang
})

type TestField = 'recipient_email'
const testVal = useFormValidation<TestField>(() => {
  const errs: Partial<Record<TestField, string>> = {}
  if (!testForm.recipient_email.trim() || !EMAIL_RE.test(testForm.recipient_email.trim())) {
    errs.recipient_email = bi('Vui lòng nhập địa chỉ Email nhận hợp lệ.', '有効な宛先メールアドレスを入力してください。', 'Please enter a valid recipient email.')
  }
  return errs
})

const viewRow = ref<EmailOutboxRow | null>(null)
const previewTab = ref<'html' | 'text'>('html')
const resendingId = ref<string | null>(null)
let searchTimer: ReturnType<typeof setTimeout> | null = null

function extractOtpCode(row: EmailOutboxRow): string {
  const m = row.subject.match(/OTP:\s*(\d{6})/) || row.body.match(/\b(\d{6})\b/)
  return m ? (m[1] || '') : ''
}

async function copyOtp(code: string): Promise<void> {
  if (!code || !import.meta.client || !navigator.clipboard) return
  try {
    await navigator.clipboard.writeText(code)
    toast(
      bi(`Đã sao chép mã OTP: ${code}`, `OTPコードをコピーしました: ${code}`, `Copied OTP code: ${code}`),
      'Success'
    )
  } catch {
    // ignore clipboard restrictions
  }
}

function applySmtpDto(dto: SmtpSettingsDto): void {
  Object.assign(smtpConfig, dto)
}

async function loadSmtpSettings(): Promise<void> {
  const { envelope } = await apiRequest<SmtpSettingsDto>('/emails/smtp-settings')
  if (envelope.ok && envelope.data) {
    applySmtpDto(envelope.data)
  }
}

async function loadOutbox(): Promise<void> {
  loading.value = true
  const qs = buildQuery({
    q: searchKw.value.trim() || undefined,
    template_id: filterTemplate.value || undefined,
    delivery_status: filterStatus.value || undefined,
    page: page.value,
    per_page: pageSize.value
  })
  const { envelope } = await apiRequest<EmailOutboxPagedRes>(`/emails/outbox/paged${qs}`)
  loading.value = false
  if (envelope.ok && envelope.data) {
    items.value = envelope.data.items
    total.value = envelope.data.total
    Object.assign(summary, envelope.data.summary)
  }
}

async function reloadAll(): Promise<void> {
  await Promise.all([loadSmtpSettings(), loadOutbox()])
}

function onSearchInput(): void {
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    page.value = 1
    loadOutbox()
  }, 260)
}

function onFilterChange(): void {
  page.value = 1
  loadOutbox()
}

function openSmtpModal(): void {
  smtpForm.enabled = smtpConfig.enabled
  smtpForm.provider_preset = smtpConfig.provider_preset
  smtpForm.smtp_host = smtpConfig.smtp_host || '127.0.0.1'
  smtpForm.smtp_port = smtpConfig.smtp_port || 1029
  smtpForm.tls_mode = smtpConfig.tls_mode || 'none'
  smtpForm.smtp_username = smtpConfig.smtp_username
  smtpForm.smtp_password = ''
  smtpForm.from_name = smtpConfig.from_name || 'NORI Control'
  smtpForm.from_email = smtpConfig.from_email || 'no-reply@nori-car.vn'
  smtpForm.mailpit_web_url = smtpConfig.mailpit_web_url
  smtpVal.resetValidation()
  smtpModalOpen.value = true
}

function applyPreset(preset: 'MAILPIT' | 'MAILTRAP' | 'GMAIL' | 'RESEND' | 'AWS_SES' | 'LOG_ONLY'): void {
  smtpVal.resetValidation()
  if (preset === 'MAILPIT') {
    smtpForm.enabled = true
    smtpForm.provider_preset = 'MAILPIT'
    smtpForm.smtp_host = '127.0.0.1'
    smtpForm.smtp_port = 1029
    smtpForm.tls_mode = 'none'
    smtpForm.smtp_username = ''
    smtpForm.smtp_password = ''
    smtpForm.from_name = 'NORI Control'
    smtpForm.from_email = 'no-reply@nori-car.vn'
    smtpForm.mailpit_web_url = 'http://localhost:8029'
  } else if (preset === 'MAILTRAP') {
    smtpForm.enabled = true
    smtpForm.provider_preset = 'MAILTRAP'
    smtpForm.smtp_host = 'sandbox.smtp.mailtrap.io'
    smtpForm.smtp_port = 2525
    smtpForm.tls_mode = 'starttls'
    smtpForm.from_name = 'NORI Control'
    smtpForm.from_email = 'no-reply@nori-car.vn'
    smtpForm.mailpit_web_url = 'https://mailtrap.io/inboxes'
  } else if (preset === 'GMAIL') {
    smtpForm.enabled = true
    smtpForm.provider_preset = 'GMAIL'
    smtpForm.smtp_host = 'smtp.gmail.com'
    smtpForm.smtp_port = 587
    smtpForm.tls_mode = 'starttls'
    smtpForm.from_name = 'NORI Control'
    if (smtpForm.from_email === 'no-reply@nori-car.vn' && smtpForm.smtp_username.includes('@')) {
      smtpForm.from_email = smtpForm.smtp_username
    }
    smtpForm.mailpit_web_url = ''
  } else if (preset === 'RESEND') {
    smtpForm.enabled = true
    smtpForm.provider_preset = 'RESEND'
    smtpForm.smtp_host = 'smtp.resend.com'
    smtpForm.smtp_port = 465
    smtpForm.tls_mode = 'tls'
    smtpForm.smtp_username = 'resend'
    smtpForm.from_name = 'NORI Control'
    smtpForm.mailpit_web_url = ''
  } else if (preset === 'AWS_SES') {
    smtpForm.enabled = true
    smtpForm.provider_preset = 'AWS_SES'
    smtpForm.smtp_host = 'email-smtp.ap-southeast-1.amazonaws.com'
    smtpForm.smtp_port = 587
    smtpForm.tls_mode = 'starttls'
    smtpForm.from_name = 'NORI Control'
    smtpForm.mailpit_web_url = ''
  } else {
    smtpForm.enabled = false
    smtpForm.provider_preset = 'LOG_ONLY'
  }
}

async function onSaveSmtp(): Promise<void> {
  if (!smtpVal.validateAll()) return
  savingSmtp.value = true
  const { envelope } = await apiRequest<SmtpSettingsDto>('/emails/smtp-settings', {
    method: 'PUT',
    body: {
      enabled: smtpForm.enabled,
      provider_preset: smtpForm.provider_preset,
      smtp_host: smtpForm.smtp_host.trim(),
      smtp_port: Number(smtpForm.smtp_port),
      tls_mode: smtpForm.tls_mode,
      smtp_username: smtpForm.smtp_username.trim(),
      smtp_password: smtpForm.smtp_password,
      keep_existing_password: smtpForm.provider_preset !== 'MAILPIT',
      from_name: smtpForm.from_name.trim() || 'NORI Control',
      from_email: smtpForm.from_email.trim(),
      mailpit_web_url: smtpForm.mailpit_web_url.trim()
    }
  })
  savingSmtp.value = false
  if (envelope.ok && envelope.data) {
    applySmtpDto(envelope.data)
    smtpModalOpen.value = false
    toast('MSG-COM-S01', 'Success')
  } else {
    toast(envelope.code || 'MSG-COM-E01', 'Error')
  }
}

async function onResetToEnv(): Promise<void> {
  savingSmtp.value = true
  const { envelope } = await apiRequest<SmtpSettingsDto>('/emails/smtp-settings/reset-env', {
    method: 'POST'
  })
  savingSmtp.value = false
  if (envelope.ok && envelope.data) {
    applySmtpDto(envelope.data)
    smtpModalOpen.value = false
    toast('MSG-COM-S01', 'Success')
  }
}

function openTestModal(): void {
  lastTestResult.value = null
  testForm.recipient_email = authAccountRef.value?.email || 'admin@nori-car.vn'
  testForm.lang = lang.value
  testVal.resetValidation()
  testModalOpen.value = true
}

async function onSendTestEmail(): Promise<void> {
  if (!testVal.validateAll()) return
  sendingTest.value = true
  const { envelope } = await apiRequest<TestEmailResultDto>('/emails/test', {
    method: 'POST',
    body: {
      recipient_email: testForm.recipient_email.trim(),
      template_id: testForm.template_id,
      lang: testForm.lang
    }
  })
  sendingTest.value = false
  if (envelope.ok && envelope.data) {
    const result = envelope.data
    lastTestResult.value = result
    await loadOutbox()
    if (result.delivery_status === 'SENT_SMTP') {
      toast(
        bi(
          `Đã gửi Email kiểm thử tới ${result.recipient_email} qua ${result.smtp_target}`,
          `${result.recipient_email} 宛にテストメールを送信しました`,
          `Test email delivered to ${result.recipient_email} via ${result.smtp_target}`
        ),
        'Success'
      )
    } else if (result.delivery_status === 'FAILED_SMTP') {
      toast(result.delivery_error || 'SMTP Error', 'Error')
    } else {
      toast('MSG-COM-S01', 'Info')
    }
  } else {
    toast(envelope.code || 'MSG-COM-E04', 'Error')
  }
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

function deliveryBadgeClass(st: string): string {
  if (st === 'SENT_SMTP') return 'success'
  if (st === 'FAILED_SMTP') return 'danger'
  return 'neutral'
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

watch([page, pageSize], () => {
  loadOutbox()
})

onMounted(() => {
  reloadAll()
})
</script>
