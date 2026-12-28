import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import NoriMasterSelect, {
  type MasterSelectFetchParams,
  type MasterSelectOption,
  type MasterSelectPageResult
} from '~/components/nori/NoriMasterSelect.vue'
import { useNori } from '~/composables/useNori'

function buildDataset(count: number): MasterSelectOption[] {
  return Array.from({ length: count }, (_, idx) => {
    const num = String(idx + 1).padStart(2, '0')
    return {
      value: `CP-${num}`,
      label: `CORP-${num} - Công ty Mẫu ${num}`,
      sublabel: `09010000${num} · Hà Nội`
    }
  })
}

describe('NoriMasterSelect (30-item pagination, infinite scroll, search, clear, edit detail hydration)', () => {
  beforeEach(() => {
    const nori = useNori()
    nori.setLang('vi', true)
  })

  it('loads default 30 items on open and appends +30 cumulatively on scroll until all records are loaded', async () => {
    const dataset = buildDataset(75)
    const fetchPage = vi.fn(async ({ page, perPage, q }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
      const filtered = q
        ? dataset.filter(it => it.label.toLowerCase().includes(q.toLowerCase()) || it.sublabel?.toLowerCase().includes(q.toLowerCase()))
        : dataset
      const start = (page - 1) * perPage
      return {
        items: filtered.slice(start, start + perPage),
        total: filtered.length
      }
    })

    const wrapper = mount(NoriMasterSelect, {
      props: {
        modelValue: '',
        fetchPage,
        placeholder: '-- Chọn công ty --',
        testId: 'sel_test_master'
      }
    })

    // Initially closed
    expect(wrapper.text()).toContain('-- Chọn công ty --')
    expect(wrapper.find('[data-testid="sel_test_master_clear"]').exists()).toBe(false)

    // Open dropdown -> loads page 1 with perPage = 30
    await wrapper.find('[data-testid="sel_test_master"]').trigger('click')
    await flushPromises()

    expect(fetchPage).toHaveBeenCalledTimes(1)
    expect(fetchPage).toHaveBeenLastCalledWith(expect.objectContaining({
      page: 1,
      perPage: 30,
      q: '',
      currentValue: ''
    }))
    expect(wrapper.findAll('[data-testid^="sel_test_master_opt_"]').length).toBe(30)
    expect(wrapper.text()).toContain('Hiển thị 30/75')

    // Scroll near bottom -> loads page 2 (+30 -> 60 cumulative items)
    const listEl = wrapper.find('.max-h-\\[252px\\]')
    Object.defineProperty(listEl.element, 'scrollHeight', { value: 1000, configurable: true })
    Object.defineProperty(listEl.element, 'clientHeight', { value: 250, configurable: true })
    Object.defineProperty(listEl.element, 'scrollTop', { value: 730, configurable: true, writable: true })

    await listEl.trigger('scroll')
    await flushPromises()

    expect(fetchPage).toHaveBeenCalledTimes(2)
    expect(fetchPage).toHaveBeenLastCalledWith(expect.objectContaining({
      page: 2,
      perPage: 30,
      q: '',
      currentValue: ''
    }))
    expect(wrapper.findAll('[data-testid^="sel_test_master_opt_"]').length).toBe(60)
    expect(wrapper.text()).toContain('Hiển thị 60/75')

    // Scroll near bottom again -> loads page 3 (+15 remaining -> 75/75)
    await listEl.trigger('scroll')
    await flushPromises()

    expect(fetchPage).toHaveBeenCalledTimes(3)
    expect(wrapper.findAll('[data-testid^="sel_test_master_opt_"]').length).toBe(75)
    expect(wrapper.text()).toContain('Hiển thị 75/75')

    // Scrolling further when all 75 are loaded does NOT trigger redundant requests
    await listEl.trigger('scroll')
    await flushPromises()
    expect(fetchPage).toHaveBeenCalledTimes(3)
  })

  it('supports debounced multi-field search and clear (X) button', async () => {
    vi.useFakeTimers()
    try {
      const dataset = buildDataset(45)
      const fetchPage = vi.fn(async ({ page, perPage, q }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
        const filtered = q
          ? dataset.filter(it => it.label.toLowerCase().includes(q.toLowerCase()) || (it.sublabel || '').toLowerCase().includes(q.toLowerCase()))
          : dataset
        const start = (page - 1) * perPage
        return {
          items: filtered.slice(start, start + perPage),
          total: filtered.length
        }
      })

      const wrapper = mount(NoriMasterSelect, {
        props: {
          modelValue: '',
          fetchPage,
          testId: 'sel_search_master'
        }
      })

      await wrapper.find('[data-testid="sel_search_master"]').trigger('click')
      await flushPromises()
      expect(wrapper.findAll('[data-testid^="sel_search_master_opt_"]').length).toBe(30)

      // Type search keyword matching item #42 (beyond page 1!)
      const searchInput = wrapper.find('[data-testid="sel_search_master_search"]')
      await searchInput.setValue('CORP-42')
      vi.advanceTimersByTime(250)
      await flushPromises()

      expect(fetchPage).toHaveBeenLastCalledWith(expect.objectContaining({
        page: 1,
        perPage: 30,
        q: 'CORP-42',
        currentValue: ''
      }))
      expect(wrapper.findAll('[data-testid^="sel_search_master_opt_"]').length).toBe(1)

      // Select item #42
      await wrapper.find('[data-testid="sel_search_master_opt_CP-42"]').trigger('click')
      expect(wrapper.emitted('update:modelValue')?.[0]).toEqual(['CP-42'])

      // Simulate parent v-model update -> Clear (X) icon button is rendered
      await wrapper.setProps({ modelValue: 'CP-42' })
      await flushPromises()
      expect(wrapper.text()).toContain('CORP-42 - Công ty Mẫu 42')
      const clearBtn = wrapper.find('[data-testid="sel_search_master_clear"]')
      expect(clearBtn.exists()).toBe(true)

      // Click Clear (X) -> resets to empty clearValue
      await clearBtn.trigger('click')
      expect(wrapper.emitted('update:modelValue')?.[1]).toEqual([''])
    } finally {
      vi.useRealTimers()
    }
  })

  it('hydrates and pins Edit-screen detail record even when selected ID is beyond page 1 top 30', async () => {
    const dataset = buildDataset(70)
    const fetchPage = vi.fn(async ({ page, perPage }: MasterSelectFetchParams): Promise<MasterSelectPageResult> => {
      const start = (page - 1) * perPage
      return {
        items: dataset.slice(start, start + perPage),
        total: dataset.length
      }
    })
    const resolveSelected = vi.fn(async (val: string): Promise<MasterSelectOption | null> => {
      return dataset.find(it => it.value === val) || null
    })

    // Mount in Edit mode with record CP-68 (which is on page 3, outside top 30)
    const wrapper = mount(NoriMasterSelect, {
      props: {
        modelValue: 'CP-68',
        fetchPage,
        resolveSelected,
        testId: 'sel_edit_master'
      }
    })

    await flushPromises()

    // Immediately resolves and displays full label without waiting to scroll to page 3
    expect(resolveSelected).toHaveBeenCalledWith('CP-68')
    expect(wrapper.text()).toContain('CORP-68 - Công ty Mẫu 68')
    expect(wrapper.find('[data-testid="sel_edit_master_clear"]').exists()).toBe(true)

    // Opening dropdown pins CP-68 at the top alongside the first 30 records (31 rendered options)
    await wrapper.find('[data-testid="sel_edit_master"]').trigger('click')
    await flushPromises()
    const opts = wrapper.findAll('[data-testid^="sel_edit_master_opt_"]')
    expect(opts.length).toBe(31)
    expect(opts[0]!.attributes('data-testid')).toBe('sel_edit_master_opt_CP-68')
  })
})
