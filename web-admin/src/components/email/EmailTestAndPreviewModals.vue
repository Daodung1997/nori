<template>
  <!-- Modal 2: Send Live Test Email / OTP -->
  <div
    v-if="testOpen"
    class="nr-modal-backdrop"
    data-testid="dlg_test_email"
    @click.self="!sendingTest && emit('close-test')"
  >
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
        <button type="button" class="nr-modal-close" aria-label="Close" :disabled="sendingTest" @click="emit('close-test')">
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
                autocomplete="off"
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
        <button type="button" class="btn nr-btn-cancel" :disabled="sendingTest" @click="emit('close-test')">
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
  <div
    v-if="viewRow"
    class="nr-modal-backdrop"
    data-testid="dlg_view_email"
    @click.self="!resendingId && emit('close-view')"
  >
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
        <button type="button" class="nr-modal-close" aria-label="Close" @click="emit('close-view')">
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
        <button type="button" class="btn nr-btn-cancel" @click="emit('close-view')">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
        </button>
        <button
          v-if="smtpConfig.enabled"
          type="button"
          class="btn btn-primary nr-btn-submit"
          :disabled="resendingId === viewRow.id"
          @click="emit('resend', viewRow)"
        >
          <Loader2 v-if="resendingId === viewRow.id" class="w-4 h-4 animate-spin shrink-0" />
          <RotateCcw v-else class="w-4 h-4 shrink-0" />
          <span>{{ bi('Gửi lại Email này qua SMTP', 'このメールをSMTPで再送', 'Resend via SMTP') }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { nextTick, reactive, ref, watch } from 'vue'
import { Loader2, Mail, RotateCcw, Send, X } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import { useFormValidation } from '~/composables/useFormValidation'
import { useNori } from '~/composables/useNori'
import { apiRequest, authAccountRef } from '~/lib/noriApi'
import type { NoriLang } from '~/types/nori'
import {
  deliveryBadgeClass,
  EMAIL_RE,
  extractOtpCode,
  type EmailOutboxRow,
  type SmtpSettingsDto,
  type TestEmailResultDto
} from '~/types/emailSettings'

const props = defineProps<{
  testOpen: boolean
  smtpConfig: SmtpSettingsDto
  viewRow: EmailOutboxRow | null
  resendingId: string | null
}>()

const emit = defineEmits<{
  'close-test': []
  'test-dispatched': []
  'close-view': []
  'resend': [row: EmailOutboxRow]
}>()

const { bi, lang, toast } = useNori()

const sendingTest = ref(false)
const lastTestResult = ref<TestEmailResultDto | null>(null)
const previewTab = ref<'html' | 'text'>('html')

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

watch(
  () => props.testOpen,
  async (isOpen) => {
    if (!isOpen) return
    testVal.resetValidation()
    lastTestResult.value = null
    testForm.recipient_email = authAccountRef.value?.email || 'admin@nori-car.vn'
    testForm.lang = lang.value
    await nextTick()
    testVal.resetValidation()
  },
  { immediate: true }
)

async function copyOtp(code: string): Promise<void> {
  if (!code || typeof window === 'undefined' || !navigator.clipboard) return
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
    emit('test-dispatched')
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
</script>
