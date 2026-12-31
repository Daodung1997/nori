import { flushPromises, mount } from '@vue/test-utils'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { reactive } from 'vue'
import DispatchBookingFormModal from '~/components/dispatch/DispatchBookingFormModal.vue'
import AdminAccountFormPage from '~/pages/admin-accounts/form.vue'
import DriverFormPage from '~/pages/drivers/form.vue'

const mockRouteState = reactive<{
  path: string
  fullPath: string
  query: Record<string, string>
}>({
  path: '/drivers/form',
  fullPath: '/drivers/form?id=D-FD3D77',
  query: { id: 'D-FD3D77' }
})

const mockRouterPush = vi.fn(async () => {})

vi.mock('vue-router', () => ({
  useRoute: () => mockRouteState,
  useRouter: () => ({
    push: mockRouterPush,
    replace: vi.fn(async () => {})
  })
}))

const nuxtLinkStub = {
  NuxtLink: {
    props: ['to'],
    template: '<a :href="typeof to === \'string\' ? to : \'#\'"><slot /></a>'
  }
}

describe('Edit pages & Edit modals: zero premature validation or browser credential autofill contamination', () => {
  const originalFetch = globalThis.fetch

  afterEach(() => {
    globalThis.fetch = originalFetch
    vi.restoreAllMocks()
  })

  it('keeps /drivers/form?id=D-FD3D77 completely error-free and password-clean even when browser autofill fires during load', async () => {
    const driverResolvers: Array<(resp: Response) => void> = []

    globalThis.fetch = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === 'string' ? input : input.toString()
      if (url.includes('/branches')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: { items: [{ id: 'HN', code: 'HN', name_vi: 'Chi nhánh Hà Nội', status: 'active' }] }
          }),
          { status: 200 }
        )
      }
      if (url.includes('/drivers/D-FD3D77')) {
        return await new Promise<Response>((resolve) => {
          driverResolvers.push(resolve)
        })
      }
      if (url.includes('/vehicles/V-999')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              id: 'V-999',
              plate: '30K-999.81',
              model: 'Toyota Innova Cross (2026)',
              seats: 7,
              minLicense: 'B2',
              branch: 'HN'
            }
          }),
          { status: 200 }
        )
      }
      if (url.includes('/validate/unique')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: { valid: false, errors: { email: 'MSG-COM-E03' } }
          }),
          { status: 200 }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: { items: [], total: 0 } }), { status: 200 })
    })

    mockRouteState.path = '/drivers/form'
    mockRouteState.query = { id: 'D-FD3D77' }
    mockRouteState.fullPath = '/drivers/form?id=D-FD3D77'

    const wrapper = mount(DriverFormPage, { global: { stubs: nuxtLinkStub } })
    await Promise.resolve()

    const emailInp = wrapper.find('[data-testid="inp_drv_email"]')
    const pwInp = wrapper.find('[data-testid="inp_drv_password"]')

    // Unfocused empty password field stays type="text" so Chrome Password Manager does not treat form as login
    expect(pwInp.attributes('type')).toBe('text')
    expect(pwInp.attributes('autocomplete')).toBe('new-password')
    expect(emailInp.attributes('autocomplete')).toBe('off')

    // Simulate aggressive browser autofill injecting ADMIN-01 + Nori@2026 while GET /drivers/D-FD3D77 is still loading
    await emailInp.setValue('ADMIN-01')
    await emailInp.trigger('blur')
    await pwInp.setValue('Nori@2026')
    await pwInp.trigger('blur')

    // Resolve GET /drivers/D-FD3D77 with valid email drv.qa1@nori.vn
    driverResolvers[0]?.(
      new Response(
        JSON.stringify({
          ok: true,
          data: {
            id: 'D-FD3D77',
            name: 'Tài xế QA',
            phone: '0919888771',
            email: 'drv.qa1@nori.vn',
            branch: 'HN',
            license: 'B2',
            defaultVeh: 'V-999',
            appLang: 'vi',
            langs: ['VI'],
            avatar_url: ''
          }
        }),
        { status: 200 }
      )
    )
    await flushPromises()
    await new Promise(r => setTimeout(r, 280))
    await flushPromises()

    // Valid loaded email must have ZERO validation errors and password must be wiped back to empty ''
    expect((emailInp.element as HTMLInputElement).value).toBe('drv.qa1@nori.vn')
    expect((pwInp.element as HTMLInputElement).value).toBe('')
    expect(emailInp.classes()).not.toContain('invalid')
    expect(pwInp.classes()).not.toContain('invalid')
    expect(wrapper.findAll('.field-error').length).toBe(0)

    // Focusing password immediately activates masking (type="password"), and real user edits still validate live
    await pwInp.trigger('focus')
    expect(pwInp.attributes('type')).toBe('password')
    await pwInp.setValue('short')
    expect(wrapper.find('.field-error').exists()).toBe(true)

    wrapper.unmount()
  })

  it('keeps /admin-accounts/form?id=ADM-02 free of premature errors and clears autofilled password after hydration', async () => {
    const adminResolvers: Array<(resp: Response) => void> = []
    globalThis.fetch = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === 'string' ? input : input.toString()
      if (url.includes('/accounts/admins/ADM-02')) {
        return await new Promise<Response>((resolve) => {
          adminResolvers.push(resolve)
        })
      }
      return new Response(JSON.stringify({ ok: true, data: { valid: true, errors: {} } }), { status: 200 })
    })

    mockRouteState.path = '/admin-accounts/form'
    mockRouteState.query = { id: 'ADM-02' }
    mockRouteState.fullPath = '/admin-accounts/form?id=ADM-02'

    const wrapper = mount(AdminAccountFormPage, { global: { stubs: nuxtLinkStub } })
    await Promise.resolve()

    await wrapper.find('[data-testid="inp_admin_email"]').setValue('ADMIN-01')
    await wrapper.find('[data-testid="inp_admin_password"]').setValue('Nori@2026')

    adminResolvers[0]?.(
      new Response(
        JSON.stringify({
          ok: true,
          data: {
            id: 'ADM-02',
            login_id: 'DISP-002',
            full_name: 'Điều phối viên 2',
            phone: '0901234567',
            email: 'disp2@nori.vn',
            dept_vi: 'Điều hành'
          }
        }),
        { status: 200 }
      )
    )
    await flushPromises()

    expect((wrapper.find('[data-testid="inp_admin_email"]').element as HTMLInputElement).value).toBe('disp2@nori.vn')
    expect((wrapper.find('[data-testid="inp_admin_password"]').element as HTMLInputElement).value).toBe('')
    expect(wrapper.findAll('.field-error').length).toBe(0)
    wrapper.unmount()
  })

  it('opens DispatchBookingFormModal in Edit mode without touching driver/vehicle/passenger fields prematurely', async () => {
    globalThis.fetch = vi.fn(async (input: RequestInfo | URL) => {
      const url = typeof input === 'string' ? input : input.toString()
      if (url.includes('/bookings/BK-901')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              id: 'BK-901',
              booking_no: 'CT-2701-0901',
              branch: 'HN',
              type: 'fixed',
              status: 'confirmed',
              contract_id: 'C01',
              contract_code: 'C01',
              contract_model: 'FIXED',
              contract_start: '2026-12-01',
              contract_end: '2027-12-31',
              customer_profile_id: 'CUS_SAKURA',
              customer_name: 'SAKURA-VN',
              requester_account_id: 'U_KENJI',
              is_walk_in: false,
              passenger_name: 'Tanaka Kenji',
              start_date: '2027-01-04',
              end_date: '2027-01-04',
              start_time: '08:00',
              end_time: '17:00',
              driver_id: 'D01',
              vehicle_id: 'V01',
              fixed_driver_id: 'D01',
              fixed_driver_name: 'Nguyễn Văn Hùng',
              fixed_vehicle_id: 'V01',
              fixed_vehicle_plate: '29LD-321.10',
              color_state: 'green',
              payment_type: 'invoice',
              cash_amount_vnd: 0,
              route_vi: 'Đào Tấn -> KCN Thăng Long',
              route_ja: 'Đào Tấn -> KCN Thăng Long',
              route_en: 'Đào Tấn -> KCN Thăng Long',
              maps_url: ''
            }
          }),
          { status: 200 }
        )
      }
      if (url.includes('/dispatch/form-options')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              corp_profiles: [{ id: 'CUS_SAKURA', code: 'SAKURA-VN', name: 'SAKURA-VN', type: 'corp', primaryUserId: 'U_KENJI' }],
              ind_profiles: [],
              corp_members: [{ id: 'U_KENJI', name: 'Tanaka Kenji', phone: '0901112222', customerProfileId: 'CUS_SAKURA', companyCode: 'SAKURA-VN' }],
              available_drivers: [
                {
                  id: 'D01',
                  name: 'Nguyễn Văn Hùng',
                  phone: '0912345001',
                  license: 'B2',
                  defaultVeh: 'V01',
                  branch: 'HN',
                  langs: ['VI'],
                  hasLeave: true,
                  hasConflict: true,
                  conflictReason: 'Trùng lịch nghỉ phép'
                }
              ],
              available_vehicles: [
                {
                  id: 'V01',
                  plate: '29LD-321.10',
                  model: 'Innova',
                  seats: 7,
                  minLicense: 'B2',
                  branch: 'HN',
                  hasMonthlyOff: false,
                  hasConflict: false
                }
              ],
              passenger_conflict: {
                booking_no: 'CAL-999',
                passenger_name: 'Tanaka Kenji',
                date: '2027-01-04',
                start_time: '08:00',
                end_time: '17:00'
              }
            }
          }),
          { status: 200 }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: { items: [], total: 0 } }), { status: 200 })
    })

    const wrapper = mount(DispatchBookingFormModal, {
      props: {
        defaultDate: '2027-01-04',
        filterBranch: 'HN'
      }
    })

    const vm = wrapper.vm as unknown as { openForBooking: (id: string | null) => Promise<void> }
    await vm.openForBooking('BK-901')
    await flushPromises()

    // Immediately after opening Edit popup (before user touches anything): ZERO premature red errors!
    expect(wrapper.findAll('.field-error').length).toBe(0)
    expect(wrapper.find('[data-testid="btn_disp_save"]').attributes('disabled')).toBeUndefined()

    // Once user clicks Save, validateAll() runs and properly reveals the conflict errors
    await wrapper.find('[data-testid="btn_disp_save"]').trigger('click')
    await flushPromises()
    expect(wrapper.findAll('.field-error').length).toBeGreaterThan(0)

    wrapper.unmount()
  })
})
