import { afterEach, describe, expect, it, vi } from 'vitest'
import { ref } from 'vue'
import { useFormValidation } from '~/composables/useFormValidation'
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
})
