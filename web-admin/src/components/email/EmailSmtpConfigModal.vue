<template>
  <div
    v-if="open"
    class="nr-modal-backdrop"
    data-testid="dlg_smtp_settings"
    @click.self="!savingSmtp && emit('close')"
  >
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
        <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingSmtp" @click="emit('close')">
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
                  name="nori_smtp_server_host"
                  autocomplete="off"
                  data-lpignore="true"
                  data-1p-ignore="true"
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
                <NoriNumberInput
                  v-model="smtpForm.smtp_port"
                  :thousand-grouping="false"
                  :max-integer-digits="5"
                  class="input"
                  :class="{ invalid: smtpVal.err('smtp_port') }"
                  :disabled="!smtpForm.enabled"
                  placeholder="1029 / 2525 / 587 / 465"
                  @input="smtpVal.touch('smtp_port')"
                  @blur="smtpVal.touch('smtp_port')"
                />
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
                  name="nori_smtp_auth_user"
                  autocomplete="off"
                  data-lpignore="true"
                  data-1p-ignore="true"
                  data-form-type="other"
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
                  :type="resolveSafeManagementSecretInputType(false, smtpPwFocused, smtpForm.smtp_password)"
                  name="nori_smtp_auth_secret"
                  autocomplete="new-password"
                  data-lpignore="true"
                  data-1p-ignore="true"
                  data-form-type="other"
                  class="input"
                  :class="{ invalid: smtpVal.err('smtp_password') }"
                  :disabled="!smtpForm.enabled"
                  :placeholder="(smtpConfig.has_password && smtpConfig.provider_preset === smtpForm.provider_preset)
                    ? '••••••••••••'
                    : smtpForm.provider_preset === 'MAILTRAP'
                      ? bi('Nhập Password của Mailtrap Inbox', 'MailtrapのPasswordを入力', 'Enter Mailtrap Inbox Password')
                      : 'abcd efgh ijkl mnop'"
                  @mousedown="smtpPwFocused = true"
                  @focus="smtpPwFocused = true"
                  @input="smtpVal.touch('smtp_password')"
                  @blur="smtpPwFocused = false; smtpVal.touch('smtp_password')"
                >
                <div v-if="smtpVal.err('smtp_password')" class="field-error">{{ smtpVal.err('smtp_password') }}</div>
              </div>

              <div class="field">
                <label>{{ bi('Tên hiển thị Người gửi *', '送信者表示名 *', 'Sender Display Name *') }}</label>
                <input
                  v-model="smtpForm.from_name"
                  autocomplete="off"
                  class="input"
                  placeholder="NORI Control"
                >
              </div>

              <div class="field">
                <label>{{ bi('Địa chỉ Email Người gửi (From) *', '送信元メールアドレス *', 'Sender Email Address *') }}</label>
                <input
                  v-model="smtpForm.from_email"
                  type="email"
                  name="nori_smtp_sender_from_email"
                  autocomplete="off"
                  data-lpignore="true"
                  data-1p-ignore="true"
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
        <button type="button" class="btn nr-btn-cancel" :disabled="savingSmtp" @click="emit('close')">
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
</template>

<script setup lang="ts">
import { computed, nextTick, reactive, ref, watch } from 'vue'
import { Loader2, RotateCcw, Save, Settings, X } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import {
  resolveSafeManagementSecretInputType,
  useFormValidation
} from '~/composables/useFormValidation'
import { useNori } from '~/composables/useNori'
import { apiRequest } from '~/lib/noriApi'
import {
  EMAIL_RE,
  type SmtpPresetCode,
  type SmtpSettingsDto,
  type SmtpTlsMode
} from '~/types/emailSettings'

const props = defineProps<{
  open: boolean
  smtpConfig: SmtpSettingsDto
}>()

const emit = defineEmits<{
  'close': []
  'saved': [dto: SmtpSettingsDto]
}>()

const { bi, toast } = useNori()

const savingSmtp = ref(false)
const smtpHydrating = ref(false)
const smtpPwFocused = ref(false)
const smtpForm = reactive({
  enabled: true,
  provider_preset: 'MAILPIT',
  smtp_host: '127.0.0.1',
  smtp_port: 1029,
  tls_mode: 'none' as SmtpTlsMode,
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
  const hasSavedPwForSamePreset = props.smtpConfig.has_password && props.smtpConfig.provider_preset === smtpForm.provider_preset
  if (requiresSmtpAuth.value && !hasSavedPwForSamePreset && !smtpForm.smtp_password.trim()) {
    errs.smtp_password = smtpForm.provider_preset === 'MAILTRAP'
      ? bi('Mailtrap bắt buộc nhập Password của Inbox.', 'MailtrapのInbox Passwordを入力してください。', 'Mailtrap Inbox Password is required.')
      : bi('Vui lòng nhập Mật khẩu SMTP / App Password.', 'SMTPパスワードを入力してください。', 'SMTP password is required.')
  }
  if (!smtpForm.from_email.trim() || !EMAIL_RE.test(smtpForm.from_email.trim())) {
    errs.from_email = bi('Email người gửi không đúng định dạng.', '送信元メール形式が不正です。', 'Invalid sender email format.')
  }
  return errs
}, {
  isHydrating: () => smtpHydrating.value
})

watch(
  () => props.open,
  async (isOpen) => {
    if (!isOpen) return
    smtpHydrating.value = true
    smtpVal.resetValidation()
    smtpForm.enabled = props.smtpConfig.enabled
    smtpForm.provider_preset = props.smtpConfig.provider_preset
    smtpForm.smtp_host = props.smtpConfig.smtp_host || '127.0.0.1'
    smtpForm.smtp_port = props.smtpConfig.smtp_port || 1029
    smtpForm.tls_mode = props.smtpConfig.tls_mode || 'none'
    smtpForm.smtp_username = props.smtpConfig.smtp_username
    smtpForm.smtp_password = ''
    smtpForm.from_name = props.smtpConfig.from_name || 'NORI Control'
    smtpForm.from_email = props.smtpConfig.from_email || 'no-reply@nori-car.vn'
    smtpForm.mailpit_web_url = props.smtpConfig.mailpit_web_url
    await nextTick()
    smtpForm.smtp_password = ''
    smtpHydrating.value = false
    smtpVal.resetValidation()
  },
  { immediate: true }
)

function applyPreset(preset: SmtpPresetCode): void {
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
    emit('saved', envelope.data)
    emit('close')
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
    emit('saved', envelope.data)
    emit('close')
    toast('MSG-COM-S01', 'Success')
  }
}
</script>
