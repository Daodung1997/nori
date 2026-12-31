import { afterEach, describe, expect, it, vi } from 'vitest'
import { ref } from 'vue'
import {
  resolveSafeManagementSecretInputType,
  sanitizeUniqueEmail,
  sanitizeUniquePhone,
  useFormValidation
} from '~/composables/useFormValidation'
import * as noriApi from '~/lib/noriApi'

describe('useFormValidation realtime & debounced unique validation', () => {
  afterEach(() => {
    vi.useRealTimers()
    vi.restoreAllMocks()
  })

  it('hides errors on untouched fields and exposes them immediately upon touch() or validateAll()', () => {
    const email = ref('')
    const phone = ref('abc')

    const { touch, err, validateAll, hasAnyError, resetValidation } = useFormValidation<'email' | 'phone'>(() => {
      const e: Partial<Record<'email' | 'phone', string>> = {}
      if (!email.value.trim()) e.email = 'Email bắt buộc'
      if (!/^\d{9,11}$/.test(phone.value)) e.phone = 'SĐT phải gồm 9–11 chữ số'
      return e
    })

    // Before touching or submitting, inline messages remain hidden
    expect(err('email')).toBe('')
    expect(err('phone')).toBe('')
    expect(hasAnyError()).toBe(true)

    // Touching 'phone' immediately displays realtime inline error below phone input
    touch('phone')
    expect(err('phone')).toBe('SĐT phải gồm 9–11 chữ số')
    expect(err('email')).toBe('')

    // Fixing phone clears inline error in realtime
    phone.value = '0912345678'
    expect(err('phone')).toBe('')

    // validateAll() marks submitted and reveals remaining errors
    expect(validateAll()).toBe(false)
    expect(err('email')).toBe('Email bắt buộc')

    // Fixing email allows validateAll() to pass
    email.value = 'admin@nori-car.vn'
    expect(validateAll()).toBe(true)

    // resetValidation() clears touched & submitted flags
    email.value = ''
    resetValidation()
    expect(err('email')).toBe('')
  })

  it('supports manual remote errors and debounced live SQL uniqueness checks', async () => {
    vi.useFakeTimers()
    const uniqueSpy = vi.spyOn(noriApi, 'validateUniqueRemote').mockResolvedValue({
      plate_no: 'MSG-WEB-E03'
    })

    const plate = ref('29LD-321.10')
    const { touch, err, setRemoteError, scheduleRemoteUniqueCheck } = useFormValidation<'plate'>(() => ({
      plate: plate.value ? undefined : 'Biển số bắt buộc'
    }))

    touch('plate')
    expect(err('plate')).toBe('')

    scheduleRemoteUniqueCheck(
      () => ({ plate_no: plate.value }),
      (fieldKey, msgId) =>
        fieldKey === 'plate_no' ? { field: 'plate', text: `Trùng biển số (${msgId})` } : null
    )

    await vi.advanceTimersByTimeAsync(260)
    expect(uniqueSpy).toHaveBeenCalledWith({ plate_no: '29LD-321.10' })
    expect(err('plate')).toBe('Trùng biển số (MSG-WEB-E03)')

    setRemoteError('plate', null)
    expect(err('plate')).toBe('')
  })

  it('ignores touch/unique checks during isHydrating and discards stale out-of-order unique responses', async () => {
    vi.useFakeTimers()
    const resolvers: Array<(val: Record<string, string>) => void> = []
    const uniqueSpy = vi.spyOn(noriApi, 'validateUniqueRemote').mockImplementation(
      () =>
        new Promise((resolve) => {
          resolvers.push(resolve)
        })
    )

    const hydrating = ref(true)
    const email = ref('ADMIN-01')

    const { touch, err, resetValidation, scheduleRemoteUniqueCheck } = useFormValidation<'email'>(
      () => ({
        email: !email.value.includes('@') ? 'MSG-COM-E03' : ''
      }),
      { isHydrating: () => hydrating.value }
    )

    // 1. Browser autofill fires input/blur while Edit form is still loading API data
    touch('email')
    scheduleRemoteUniqueCheck(
      () => ({ email: email.value }),
      (k, m) => (k === 'email' ? { field: 'email', text: m } : null),
      ['email']
    )
    await vi.advanceTimersByTimeAsync(300)
    expect(uniqueSpy).not.toHaveBeenCalled()
    expect(err('email')).toBe('')

    // 2. Suppose hydration finished, an earlier value triggered a remote request, then value changed to valid drv.qa1@nori.vn
    hydrating.value = false
    touch('email')
    scheduleRemoteUniqueCheck(
      () => ({ email: email.value }),
      (k, m) => (k === 'email' ? { field: 'email', text: m } : null),
      ['email']
    )
    await vi.advanceTimersByTimeAsync(250)
    expect(uniqueSpy).toHaveBeenCalledTimes(1)

    // Form hydrates or user updates value to valid email BEFORE the old request resolves
    email.value = 'drv.qa1@nori.vn'
    resolvers[0]?.({ email: 'MSG-COM-E03' })
    await Promise.resolve()

    // Stale MSG-COM-E03 response from "ADMIN-01" MUST be discarded!
    expect(err('email')).toBe('')

    // Calling resetValidation() also cancels any pending timer
    scheduleRemoteUniqueCheck(
      () => ({ email: email.value }),
      (k, m) => (k === 'email' ? { field: 'email', text: m } : null),
      ['email']
    )
    resetValidation()
    await vi.advanceTimersByTimeAsync(300)
    expect(uniqueSpy).toHaveBeenCalledTimes(1)
  })

  it('sanitizes malformed email/phone from unique checks and guards management password input type', () => {
    expect(sanitizeUniqueEmail('ADMIN-01')).toBeUndefined()
    expect(sanitizeUniqueEmail('drv.qa1@nori.vn')).toBe('drv.qa1@nori.vn')
    expect(sanitizeUniquePhone('abc')).toBeUndefined()
    expect(sanitizeUniquePhone('0919888771')).toBe('0919888771')
    expect(sanitizeUniquePhone('+84 919.888.771')).toBe('+84 919.888.771')

    // Empty + unfocused -> 'text' so browser password manager never autofills saved login credentials
    expect(resolveSafeManagementSecretInputType(false, false, '')).toBe('text')
    // Focused while empty -> 'password' before first keystroke
    expect(resolveSafeManagementSecretInputType(false, true, '')).toBe('password')
    // Non-empty unfocused -> stays 'password'
    expect(resolveSafeManagementSecretInputType(false, false, 'Nori@2026')).toBe('password')
    // Eye toggle revealed -> 'text'
    expect(resolveSafeManagementSecretInputType(true, true, 'Nori@2026')).toBe('text')
  })
})
