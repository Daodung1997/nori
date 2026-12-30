import { readdirSync, readFileSync, statSync } from 'node:fs'
import { join, relative, resolve } from 'node:path'
import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import NoriConfirmDialog from '~/components/nori/NoriConfirmDialog.vue'
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useNori } from '~/composables/useNori'
import { confirmNori, maskPrivateText, resolveNoriConfirm } from '~/composables/useNoriConfirm'
import { authAccountRef } from '~/lib/noriApi'
import CustomersIndexPage from '~/pages/customers/index.vue'
import VehiclesPage from '~/pages/vehicles/index.vue'

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/vehicles', query: {}, fullPath: '/vehicles' }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() })
}))

function collectSourceFiles(dir: string): string[] {
  const results: string[] = []
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry)
    const st = statSync(full)
    if (st.isDirectory()) {
      results.push(...collectSourceFiles(full))
    } else if (/\.(vue|ts)$/.test(entry)) {
      results.push(full)
    }
  }
  return results
}

function jsonOk(data: unknown): Response {
  return new Response(JSON.stringify({ ok: true, data }), {
    status: 200,
    headers: { 'Content-Type': 'application/json' }
  })
}

describe('Branded ConfirmBox, Multi-Select Batch Delete & Dispatch Dual Scroll Viewport', () => {
  beforeEach(() => {
    const nori = useNori()
    nori.setLang('vi', true)
    nori.toasts.value = []
    resolveNoriConfirm(false)
    authAccountRef.value = {
      id: 'U-ADM01',
      role: 'R01',
      login_id: 'ADMIN-01',
      phone: '0901112222',
      email: 'admin@nori.vn',
      full_name: 'Lê Hải Nam',
      ui_lang: 'vi'
    }
  })

  it('enforces zero browser window.confirm() calls across the entire web-admin src tree', () => {
    const srcRoot = resolve(__dirname, '../src')
    const files = collectSourceFiles(srcRoot)
    const offenders: string[] = []
    for (const f of files) {
      const text = readFileSync(f, 'utf8')
      if (text.includes('window.confirm(')) {
        offenders.push(relative(srcRoot, f))
      }
    }
    expect(offenders).toEqual([])
  })

  it('NoriConfirmDialog masks private phone/email by default, reveals on toggle, shows operator audit badge, and resolves promise', async () => {
    expect(maskPrivateText('DRV-01 · Phùng Văn Đạt · 0985181903 · dat@nori-car.vn')).toBe(
      'DRV-01 · Phùng Văn Đạt · 098***903 · da***@nori-car.vn'
    )

    const dlg = mount(NoriConfirmDialog, { attachTo: document.body })
    const promise = confirmNori({
      tone: 'danger',
      title: 'Xác nhận xóa tài xế?',
      items: ['DRV-01 · Phùng Văn Đạt · 0985181903 · dat@nori-car.vn']
    })
    await flushPromises()

    const dialogEl = document.body.querySelector('[data-testid="dlg_nori_confirm"]')
    expect(dialogEl).not.toBeNull()
    expect(dialogEl?.textContent).toContain('098***903')
    expect(dialogEl?.textContent).toContain('da***@nori-car.vn')
    expect(dialogEl?.textContent).toContain('ADMIN-01 · Lê Hải Nam')

    // Reveal private info
    const toggleBtn = document.body.querySelector<HTMLButtonElement>('[data-testid="btn_nori_confirm_privacy_toggle"]')
    expect(toggleBtn).not.toBeNull()
    toggleBtn!.click()
    await flushPromises()
    expect(dialogEl?.textContent).toContain('0985181903')
    expect(dialogEl?.textContent).toContain('dat@nori-car.vn')

    // Accept confirmation
    const acceptBtn = document.body.querySelector<HTMLButtonElement>('[data-testid="btn_nori_confirm_accept"]')
    acceptBtn!.click()
    await flushPromises()
    expect(await promise).toBe(true)
    expect(document.body.querySelector('[data-testid="dlg_nori_confirm"]')).toBeNull()

    dlg.unmount()
  })

  it('supports multi-checkbox selection, NoriBulkActionBar, and batch-delete API on VehiclesPage and CustomersIndexPage', async () => {
    const batchCalls: Array<{ url: string, ids: string[] }> = []

    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input, init) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()
      if (method === 'POST' && url.includes('/batch-delete')) {
        const parsed = JSON.parse(String(init?.body || '{}')) as { ids: string[] }
        batchCalls.push({ url, ids: parsed.ids })
        return jsonOk({ deleted_count: parsed.ids.length, deleted_ids: parsed.ids })
      }
      if (url.includes('/branches')) {
        return jsonOk({ items: [{ id: 'BR-01', code: 'HN', name_vi: 'Hà Nội', name_ja: 'ハノイ', name_en: 'Hanoi', status: 'active' }] })
      }
      if (url.includes('/vehicles')) {
        return jsonOk({
          total: 2,
          idle_vehicles: [],
          inspection_alerts: [],
          items: [
            { id: 'V01', branch: 'HN', branch_id: 'BR-01', plate: '30K-111.11', model: 'Toyota Sedona', seats: 7, minLicense: 'B2', color_vi: 'Đen', color_ja: '黒', color_en: 'Black', odo: 12000, idleDays: 0, maintPeriods: [] },
            { id: 'V02', branch: 'HN', branch_id: 'BR-01', plate: '29LD-222.22', model: 'Hyundai Solati', seats: 16, minLicense: 'D', color_vi: 'Trắng', color_ja: '白', color_en: 'White', odo: 35000, idleDays: 0, maintPeriods: [] }
          ]
        })
      }
      if (url.includes('/customers')) {
        return jsonOk({
          total: 2,
          items: [
            { id: 'CUS-01', type: 'corp', code: 'SAKURA', name: 'Sakura VN', phone: '0901234567', email: 'ga@sakura.vn', driver_notes_vi: '', driver_notes_ja: '', driver_notes_en: '', contract_count: 1, account_count: 2, has_expiring: false, has_expired: false },
            { id: 'CUS-02', type: 'individual', code: 'IND-02', name: 'Mr. Morita', phone: '0987654321', email: 'morita@jp.co', driver_notes_vi: '', driver_notes_ja: '', driver_notes_en: '', contract_count: 0, account_count: 1, has_expiring: false, has_expired: false }
          ]
        })
      }
      return jsonOk({})
    })

    const dlg = mount(NoriConfirmDialog, { attachTo: document.body })

    // 1. Vehicles batch select-all & batch delete
    const vehWrapper = mount(VehiclesPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    expect(vehWrapper.find('[data-testid="bar_bulk_selection"]').exists()).toBe(false)
    await vehWrapper.find('[data-testid="chk_select_all_vehicles"]').setValue(true)
    await flushPromises()
    expect(vehWrapper.find('[data-testid="bar_bulk_selection"]').exists()).toBe(true)
    expect(vehWrapper.find('[data-testid="badge_bulk_selected_count"]').text()).toContain('2')

    await vehWrapper.find('[data-testid="btn_bulk_delete"]').trigger('click')
    await flushPromises()
    const acceptVehBtn = document.body.querySelector<HTMLButtonElement>('[data-testid="btn_nori_confirm_accept"]')
    expect(acceptVehBtn).not.toBeNull()
    acceptVehBtn!.click()
    await flushPromises()

    expect(batchCalls.length).toBe(1)
    expect(batchCalls[0]!.url).toContain('/vehicles/batch-delete')
    expect(batchCalls[0]!.ids).toEqual(['V01', 'V02'])
    expect(vehWrapper.find('[data-testid="bar_bulk_selection"]').exists()).toBe(false)
    vehWrapper.unmount()

    // 2. Customers individual checkbox select & batch delete
    const cusWrapper = mount(CustomersIndexPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()
    await cusWrapper.find('[data-testid="chk_customer_CUS-02"]').setValue(true)
    await flushPromises()
    expect(cusWrapper.find('[data-testid="badge_bulk_selected_count"]').text()).toContain('1')

    await cusWrapper.find('[data-testid="btn_bulk_delete"]').trigger('click')
    await flushPromises()
    document.body.querySelector<HTMLButtonElement>('[data-testid="btn_nori_confirm_accept"]')!.click()
    await flushPromises()

    expect(batchCalls.length).toBe(2)
    expect(batchCalls[1]!.url).toContain('/customers/batch-delete')
    expect(batchCalls[1]!.ids).toEqual(['CUS-02'])

    cusWrapper.unmount()
    dlg.unmount()
  })

  it('NoriDispatchTableScroll locks viewport height by default and translates Shift+Wheel into horizontal scroll', async () => {
    const wrapper = mount(NoriDispatchTableScroll, {
      props: { allowCompact: true },
      slots: {
        default: '<table class="tbl tbl-matrix"><thead><tr><th>Veh</th><th data-scroll-focus="true">22/12</th></tr></thead><tbody><tr><td>30K</td><td>OK</td></tr></tbody></table>'
      }
    })
    await flushPromises()

    const root = wrapper.find('[data-testid="wrap_dispatch_scroll"]')
    expect(root.classes()).toContain('is-locked-height')

    // Simulate horizontal overflow on viewport element so top scroll toolbar renders
    const vpEl = wrapper.find('.nr-dispatch-scroll-viewport').element as HTMLElement
    Object.defineProperty(vpEl, 'scrollWidth', { value: 2400, configurable: true })
    Object.defineProperty(vpEl, 'clientWidth', { value: 800, configurable: true })
    window.dispatchEvent(new Event('resize'))
    await flushPromises()

    expect(wrapper.find('[data-testid="bar_dispatch_hscroll"]').exists()).toBe(true)

    // Toggle compact columns & hand-pan mode & height lock
    await wrapper.find('[data-testid="btn_hscroll_compact"]').trigger('click')
    expect(root.classes()).toContain('is-compact-cols')

    await wrapper.find('[data-testid="btn_hscroll_pan_mode"]').trigger('click')
    expect(root.classes()).toContain('is-pan-mode')

    await wrapper.find('[data-testid="btn_hscroll_height_lock"]').trigger('click')
    expect(root.classes()).not.toContain('is-locked-height')

    // Shift + vertical wheel translates into scrollLeft delta
    expect(vpEl.scrollLeft).toBe(0)
    await wrapper.find('.nr-dispatch-scroll-viewport').trigger('wheel', {
      deltaY: 180,
      deltaX: 0,
      shiftKey: true
    })
    expect(vpEl.scrollLeft).toBe(180)

    wrapper.unmount()
  })
})
