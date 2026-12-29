import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import CustomerFormPage from '~/pages/customers/form.vue'

const pushMock = vi.fn()

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/customers/form', query: {}, fullPath: '/customers/form' }),
  useRouter: () => ({ push: pushMock, replace: vi.fn() })
}))

describe('Corporate Customer Creation Auto-Provisions Initial R03 Manager Account', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
    pushMock.mockReset()
  })

  it('renders Initial R03 Manager Account section for new Corporate customers, supports quick-fill, and posts R03 manager fields', async () => {
    const postPayloads: Array<Record<string, unknown>> = []
    vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()
      if (url.includes('/customers') && method === 'POST') {
        const body = JSON.parse(String(init?.body || '{}')) as Record<string, unknown>
        postPayloads.push(body)
        return new Response(
          JSON.stringify({
            ok: true,
            code: 'MSG-COM-S01',
            data: {
              customer_profile_id: 'CP-99',
              code: 'TOYOTA-VN',
              created_account_id: 'U-M09',
              created_account_role: 'R03',
              created_account_name: String(body.manager_full_name || 'Quản lý Toyota Việt Nam'),
              created_account_phone: String(body.phone || '0981000145'),
              recipient_email: String(body.email || 'manager.toyota-vn@corp.nori-car.vn'),
              email_delivery_status: body.email ? 'LOGGED_ONLY' : null
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: { items: [], unique: true } }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    }))

    const wrapper = mount(CustomerFormPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()

    expect(wrapper.find('[data-testid="sec_corp_initial_manager"]').exists()).toBe(true)

    await wrapper.find('[data-testid="inp_profile_code"]').setValue('toyota-vn')
    await wrapper.find('[data-testid="inp_profile_name"]').setValue('Toyota Việt Nam')
    await wrapper.find('[data-testid="btn_autofill_corp_mgr"]').trigger('click')

    const mgrNameInput = wrapper.find('[data-testid="inp_corp_mgr_name"]').element as HTMLInputElement
    const mgrEmailInput = wrapper.find('[data-testid="inp_corp_mgr_email"]').element as HTMLInputElement
    expect(mgrNameInput.value).toBe('Quản lý Toyota Việt Nam')
    expect(mgrEmailInput.value).toBe('manager.toyota-vn@corp.nori-car.vn')

    await wrapper.find('[data-testid="inp_corp_mgr_phone"]').setValue('0909888777')
    await wrapper.find('[data-testid="btn_save_profile"]').trigger('click')
    await flushPromises()

    expect(postPayloads.length).toBe(1)
    expect(postPayloads[0]?.profile_type).toBe('CORP')
    expect(postPayloads[0]?.code).toBe('TOYOTA-VN')
    expect(postPayloads[0]?.manager_full_name).toBe('Quản lý Toyota Việt Nam')
    expect(postPayloads[0]?.manager_dept_vi).toBe('Phòng Hành chính - Quản lý')
    expect(postPayloads[0]?.phone).toBe('0909888777')
    expect(postPayloads[0]?.email).toBe('manager.toyota-vn@corp.nori-car.vn')
    expect(pushMock).toHaveBeenCalledWith({
      path: '/customers/detail',
      query: { code: 'TOYOTA-VN', saved: '1' }
    })
  })

  it('allows creating a new Corporate customer with blank manager inputs so backend auto-provisions default R03 manager account', async () => {
    const postPayloads: Array<Record<string, unknown>> = []
    vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()
      if (url.includes('/customers') && method === 'POST') {
        const body = JSON.parse(String(init?.body || '{}')) as Record<string, unknown>
        postPayloads.push(body)
        return new Response(
          JSON.stringify({
            ok: true,
            code: 'MSG-COM-S01',
            data: {
              customer_profile_id: 'CP-100',
              code: 'DENSO-VN',
              created_account_id: 'U-M10',
              created_account_role: 'R03',
              created_account_name: 'Quản lý Denso Việt Nam',
              created_account_phone: '0981000146',
              recipient_email: 'manager.denso-vn@corp.nori-car.vn',
              email_delivery_status: null
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: { items: [], unique: true } }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    }))

    const wrapper = mount(CustomerFormPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()

    await wrapper.find('[data-testid="inp_profile_code"]').setValue('DENSO-VN')
    await wrapper.find('[data-testid="inp_profile_name"]').setValue('Denso Việt Nam')
    await wrapper.find('[data-testid="btn_save_profile"]').trigger('click')
    await flushPromises()

    expect(postPayloads.length).toBe(1)
    expect(postPayloads[0]?.profile_type).toBe('CORP')
    expect(postPayloads[0]?.code).toBe('DENSO-VN')
    expect(pushMock).toHaveBeenCalledWith({
      path: '/customers/detail',
      query: { code: 'DENSO-VN', saved: '1' }
    })
  })
})
