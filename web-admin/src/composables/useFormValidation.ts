import { reactive, ref } from 'vue'
import {
  validateUniqueRemote,
  type UniqueCheckPayload
} from '~/lib/noriApi'

export interface UseFormValidationOptions {
  /**
   * Returns true while initial edit record / form options are being fetched & hydrated.
   * While true, premature `touch()` and `scheduleRemoteUniqueCheck()` calls (e.g. from
   * initial input watchers or browser credential autofill) are ignored.
   */
  isHydrating?: () => boolean
}

export function normalizeCleanPhone(raw: string): string {
  return raw.trim().replace(/[-\s.()]/g, '').replace(/^\+84/, '0')
}

export function isValidPhoneFormat(raw: string): boolean {
  return /^[0-9]{9,11}$/.test(normalizeCleanPhone(raw))
}

export function isValidEmailFormat(raw: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(raw.trim())
}

export function sanitizeUniquePhone(raw: string): string | undefined {
  const trimmed = raw.trim()
  return isValidPhoneFormat(trimmed) ? trimmed : undefined
}

export function sanitizeUniqueEmail(raw: string): string | undefined {
  const trimmed = raw.trim()
  return isValidEmailFormat(trimmed) ? trimmed : undefined
}

/**
 * Prevents browser password managers (Chrome/Edge/Safari) from classifying non-login
 * admin management / edit forms as login forms and auto-filling saved admin credentials
 * into unrelated user email/password inputs on page load, while masking characters the
 * instant the field is focused or receives any value.
 */
export function resolveSafeManagementSecretInputType(
  revealed: boolean,
  focused: boolean,
  currentValue: string
): 'text' | 'password' {
  if (revealed) return 'text'
  return focused || Boolean(currentValue) ? 'password' : 'text'
}

function hasAnyUniqueCheckField(payload: UniqueCheckPayload): boolean {
  return Boolean(
    payload.login_id
    || payload.phone
    || payload.email
    || payload.company_code
    || payload.plate_no
    || payload.branch_code
    || payload.gps_device_id
  )
}

/**
 * Reusable Realtime Form Validation Composable for Web Admin:
 * - Validates fields immediately as the user types or blurs (`touch('field')`).
 * - Displays all errors on submit (`validateAll()`).
 * - Supports debounced, race-safe live SQL uniqueness checks (`POST /api/v1/validate/unique`).
 */
export function useFormValidation<F extends string>(
  computeLocalErrors: () => Partial<Record<F, string>>,
  options?: UseFormValidationOptions
) {
  const touched = reactive<Record<string, boolean>>({})
  const submitted = ref(false)
  const remoteErrors = reactive<Record<string, string>>({})
  let debounceTimer: ReturnType<typeof setTimeout> | null = null
  let remoteCheckEpoch = 0

  function isHydratingNow(): boolean {
    return Boolean(options?.isHydrating?.())
  }

  function cancelPendingRemoteCheck(): void {
    remoteCheckEpoch += 1
    if (debounceTimer) {
      clearTimeout(debounceTimer)
      debounceTimer = null
    }
  }

  function touch(field: F): void {
    if (isHydratingNow()) return
    touched[field] = true
  }

  function clearRemoteErrors(fields?: F[]): void {
    if (fields && fields.length > 0) {
      for (const f of fields) {
        delete remoteErrors[f]
      }
      return
    }
    for (const k of Object.keys(remoteErrors)) {
      delete remoteErrors[k]
    }
  }

  function resetValidation(): void {
    cancelPendingRemoteCheck()
    submitted.value = false
    for (const k of Object.keys(touched)) {
      touched[k] = false
    }
    clearRemoteErrors()
  }

  function setRemoteError(field: F, msg: string | null): void {
    if (msg) remoteErrors[field] = msg
    else delete remoteErrors[field]
  }

  function err(field: F): string {
    if (!submitted.value && !touched[field]) return ''
    const local = computeLocalErrors()[field]
    if (local) return local
    return remoteErrors[field] || ''
  }

  function hasAnyError(): boolean {
    const locals = computeLocalErrors()
    for (const val of Object.values(locals)) {
      if (val) return true
    }
    for (const val of Object.values(remoteErrors)) {
      if (val) return true
    }
    return false
  }

  function validateAll(): boolean {
    submitted.value = true
    return !hasAnyError()
  }

  function scheduleRemoteUniqueCheck(
    payloadBuilder: () => UniqueCheckPayload,
    mapMsgId: (fieldKey: string, msgId: string) => { field: F, text: string } | null,
    targetFields?: F[]
  ): void {
    if (isHydratingNow()) return
    // Immediately clear stale remote errors on the edited field(s) so an outdated
    // uniqueness/format response never lingers after the user enters a new value.
    clearRemoteErrors(targetFields)
    cancelPendingRemoteCheck()
    const scheduledEpoch = remoteCheckEpoch

    debounceTimer = setTimeout(async () => {
      debounceTimer = null
      if (scheduledEpoch !== remoteCheckEpoch || isHydratingNow()) return

      const payload = payloadBuilder()
      if (!hasAnyUniqueCheckField(payload)) {
        clearRemoteErrors(targetFields)
        return
      }
      const payloadSnapshot = JSON.stringify(payload)
      const errs = await validateUniqueRemote(payload)

      // Discard stale responses if resetValidation() ran, hydration started, or form values changed while in flight.
      if (scheduledEpoch !== remoteCheckEpoch || isHydratingNow()) return
      if (JSON.stringify(payloadBuilder()) !== payloadSnapshot) return

      clearRemoteErrors(targetFields)
      if (errs) {
        for (const [k, msgId] of Object.entries(errs)) {
          const mapped = mapMsgId(k, msgId)
          if (mapped) {
            remoteErrors[mapped.field] = mapped.text
          }
        }
      }
    }, 240)
  }

  return {
    touched,
    submitted,
    remoteErrors,
    touch,
    err,
    setRemoteError,
    clearRemoteErrors,
    resetValidation,
    validateAll,
    hasAnyError,
    scheduleRemoteUniqueCheck
  }
}
