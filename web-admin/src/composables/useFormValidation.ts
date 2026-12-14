import { reactive, ref } from 'vue'
import {
  validateUniqueRemote,
  type UniqueCheckPayload
} from '~/lib/noriApi'

/**
 * Reusable Realtime Form Validation Composable for Web Admin:
 * - Validates fields immediately as the user types or blurs (`touch('field')`).
 * - Displays all errors on submit (`markSubmitted()`).
 * - Supports debounced live SQL uniqueness checks (`POST /api/v1/validate/unique`).
 */
export function useFormValidation<F extends string>(
  computeLocalErrors: () => Partial<Record<F, string>>
) {
  const touched = reactive<Record<string, boolean>>({})
  const submitted = ref(false)
  const remoteErrors = reactive<Record<string, string>>({})
  let debounceTimer: ReturnType<typeof setTimeout> | null = null

  function touch(field: F): void {
    touched[field] = true
  }

  function resetValidation(): void {
    submitted.value = false
    for (const k of Object.keys(touched)) {
      touched[k] = false
    }
    for (const k of Object.keys(remoteErrors)) {
      delete remoteErrors[k]
    }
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
    mapMsgId: (fieldKey: string, msgId: string) => { field: F, text: string } | null
  ): void {
    if (debounceTimer) clearTimeout(debounceTimer)
    debounceTimer = setTimeout(async () => {
      const payload = payloadBuilder()
      const errs = await validateUniqueRemote(payload)
      for (const k of Object.keys(remoteErrors)) {
        delete remoteErrors[k]
      }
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
    resetValidation,
    validateAll,
    hasAnyError,
    scheduleRemoteUniqueCheck
  }
}
