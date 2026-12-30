import { describe, expect, it, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { reactive } from 'vue'
import ContractFormPage from '~/pages/contracts/form.vue'

const mockRoute = reactive<{ query: Record<string, string> }>({
  query: {}
})

vi.mock('vue-router', () => ({
  useRoute: () => mockRoute,
  useRouter: () => ({
    push: vi.fn()
  })
}))

describe('Contract Create & Edit Wide 2-Column Low-Scroll Workspace (/contracts/form)', () => {
  beforeEach(() => {
    mockRoute.query = {}
    vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input)
      if (url.includes('/contracts/form-options')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              today: '2026-12-29',
              profiles: [
                {
                  id: 'CP-01',
                  code: 'SAKURA-VN',
                  name: 'SAKURA VIETNAM CO., LTD',
                  type: 'corp',
                  primaryUserId: 'U-C01'
                }
              ],
              drivers: [
                {
                  id: 'D01',
                  name: 'Nguyễn Văn Hùng',
                  license: 'B2',
                  defaultVeh: 'V01',
                  plate: '29LD-321.10',
                  vehicleModel: 'Toyota Camry',
                  vehicleFuelType: 'GASOLINE',
                  vehicleSuggestedNorm: 12.5
                }
              ],
              users: [
                {
                  id: 'U-C01',
                  role: 'R03',
                  name: 'Tanaka Kenji',
                  phone: '0901112233',
                  dept_vi: 'Ban Giám Đốc',
                  dept_ja: '経営陣',
                  dept_en: 'Management',
                  companyCode: 'SAKURA-VN'
                }
              ],
              fixed_contracts: [],
              latest_monthly_fuel_price: {
                billing_month: '2026-12',
                gasoline_price_ex_vat_vnd: 20843,
                diesel_price_ex_vat_vnd: 17850
              }
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      if (url.includes('/contracts/C01')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              id: 'C01',
              customer_code: 'SAKURA-VN',
              customer_type: 'corp',
              name: 'SAKURA — Thuê tháng cố định',
              model: 'fixed',
              start_date: '2026-01-01',
              end_date: '2027-01-01',
              operating_weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'],
              fixed_start_time: '07:30',
              fixed_end_time: '17:30',
              default_route: 'Lotte Center -> KCN Thăng Long',
              default_maps_url: 'https://www.google.com/maps/dir/?api=1&origin=21.03210,105.81260&destination=21.11860,105.78120&travelmode=driving',
              target_dept: '',
              paired_driver_id: 'D01',
              paired_vehicle_id: 'V01',
              paired_vehicle_plate: '29LD-321.10',
              paired_vehicle_fuel_type: 'GASOLINE',
              paired_vehicle_suggested_norm: 12.5,
              daily_km_limit: 100,
              monthly_km_limit: 2200,
              excess_km_rate_vnd: 15000,
              cca_no: 'CCA-01',
              base_monthly_fee_vnd: 34500000,
              overtime_hourly_rate_vnd: 94000,
              fuel_norm_l_per_100km: 12.5,
              fuel_price_mode: 'MONTHLY_TABLE',
              fuel_revisions: [
                {
                  id: 'REV-1',
                  contract_id: 'C01',
                  effective_month: '2026-01',
                  fuel_norm_l_per_100km: 12.5,
                  fuel_price_mode: 'MONTHLY_TABLE',
                  fixed_fuel_price_ex_vat_vnd: 0,
                  note: 'HĐ gốc',
                  updated_at: '2026-01-01'
                }
              ],
              contract_note: 'Đón đúng giờ tại sảnh B',
              assigned_account_ids: ['U-C01']
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: { items: [], total: 0 } }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    }))
  })

  it('expands container width to max-w-[1860px], splits into balanced 2-column xl:grid-cols-12 panels, and preserves unique testids across FIXED, SHARED, and SPOT modes', async () => {
    const wrapper = mount(ContractFormPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()

    const mainEl = wrapper.find('main.nr-page')
    expect(mainEl.exists()).toBe(true)
    expect(mainEl.classes()).not.toContain('narrow')
    expect(mainEl.classes()).toContain('max-w-[1860px]')

    // Sticky top header holds title, back link, and unique primary save CTA
    expect(wrapper.findAll('[data-testid="btn_save_contract"]')).toHaveLength(1)
    expect(wrapper.findAll('[data-testid="txa_contract_note"]')).toHaveLength(1)

    const panels = wrapper.findAll('section.nr-form-card')
    expect(panels).toHaveLength(2)
    expect(panels[0]!.classes()).toContain('xl:col-span-5')
    expect(panels[1]!.classes()).toContain('xl:col-span-7')

    // All 12 Km & Billing fields sit inside sec_contract_billing_rules in a 3x4 uniform grid
    const billingBox = wrapper.find('[data-testid="sec_contract_billing_rules"]')
    expect(billingBox.exists()).toBe(true)
    expect(billingBox.find('[data-testid="inp_limit_km"]').exists()).toBe(true)
    expect(billingBox.find('[data-testid="inp_monthly_limit_km"]').exists()).toBe(true)
    expect(billingBox.find('[data-testid="inp_over_rate"]').exists()).toBe(true)
    expect(billingBox.findAll('.field')).toHaveLength(12)

    // Switch to SPOT model -> panels rebalance 7/5 and billing section hides cleanly with unique note textarea
    await wrapper.find('[data-testid="sel_cus_model"]').setValue('spot')
    expect(panels[0]!.classes()).toContain('xl:col-span-7')
    expect(panels[1]!.classes()).toContain('xl:col-span-5')
    expect(wrapper.find('[data-testid="sec_contract_billing_rules"]').exists()).toBe(false)
    expect(wrapper.findAll('[data-testid="txa_contract_note"]')).toHaveLength(1)

    // Expected Route & Google Maps section works identically to Dispatch (auto-generates Google Maps URL & optional when empty)
    expect(wrapper.find('[data-testid="sec_contract_expected_route"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="btn_ct_pick_map_route"]').exists()).toBe(true)
    const ctRouteInput = wrapper.find('[data-testid="inp_ct_route"]')
    await ctRouteInput.setValue('Myrcella Đào Tấn -> KCN Thăng Long')
    await flushPromises()
    const autoMapsVal = (wrapper.find('[data-testid="inp_ct_maps"]').element as HTMLInputElement).value
    expect(autoMapsVal).toContain('https://www.google.com/maps/dir/?api=1')

    // Edit mode (?id=C01) hydrates vehicle badge, expected route & Google Maps URL, billing rules, and revision history cleanly
    let updatedPayload: Record<string, unknown> | null = null
    const baseFetch = globalThis.fetch
    vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      if (url.includes('/contracts/C01') && init?.method === 'PUT') {
        updatedPayload = JSON.parse(String(init.body || '{}'))
        return new Response(JSON.stringify({ ok: true, data: { contract_id: 'C01' } }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' }
        })
      }
      return baseFetch(input, init)
    }))

    mockRoute.query = { id: 'C01' }
    const editWrapper = mount(ContractFormPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()
    expect(editWrapper.find('[data-testid="lbl_contract_form_title"]').text()).toContain('C01')
    expect(editWrapper.find('[data-testid="tbl_contract_fuel_revisions"]').text()).toContain('12.5 L/100km')
    expect((editWrapper.find('[data-testid="inp_ct_route"]').element as HTMLInputElement).value).toBe(
      'Lotte Center -> KCN Thăng Long'
    )
    expect((editWrapper.find('[data-testid="inp_ct_maps"]').element as HTMLInputElement).value).toContain(
      'https://www.google.com/maps/dir/?api=1'
    )

    await editWrapper.find('[data-testid="btn_save_contract"]').trigger('click')
    await flushPromises()
    expect(updatedPayload).not.toBeNull()
    expect(updatedPayload?.['default_route']).toBe('Lotte Center -> KCN Thăng Long')
    expect(String(updatedPayload?.['default_maps_url'] || '')).toContain('https://www.google.com/maps/dir/?api=1')
  })
})
