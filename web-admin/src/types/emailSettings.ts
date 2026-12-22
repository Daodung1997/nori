export type SmtpTlsMode = 'none' | 'starttls' | 'tls'

export type SmtpPresetCode = 'MAILPIT' | 'MAILTRAP' | 'GMAIL' | 'RESEND' | 'AWS_SES' | 'LOG_ONLY'

export interface SmtpSettingsDto {
  enabled: boolean
  provider_preset: string
  smtp_host: string
  smtp_port: number
  tls_mode: SmtpTlsMode
  smtp_username: string
  has_password: boolean
  smtp_password_masked: string
  from_name: string
  from_email: string
  mailpit_web_url: string
  config_source: string
  updated_at: string
}

export interface EmailOutboxRow {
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

export interface EmailOutboxSummary {
  total_all: number
  sent_smtp_count: number
  failed_smtp_count: number
  logged_only_count: number
}

export interface EmailOutboxPagedRes {
  total: number
  page: number
  per_page: number
  summary: EmailOutboxSummary
  items: EmailOutboxRow[]
}

export interface TestEmailResultDto {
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

export const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

export function extractOtpCode(row: EmailOutboxRow): string {
  const m = row.subject.match(/OTP:\s*(\d{6})/) || row.body.match(/\b(\d{6})\b/)
  return m ? (m[1] || '') : ''
}

export function deliveryBadgeClass(st: string): string {
  if (st === 'SENT_SMTP') return 'success'
  if (st === 'FAILED_SMTP') return 'danger'
  return 'neutral'
}
