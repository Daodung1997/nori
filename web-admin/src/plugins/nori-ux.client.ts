import { defineNuxtPlugin } from '#app'

function normSearch(str: string): string {
  return String(str || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/đ/g, 'd')
    .trim()
}

function getActiveUiLang(): 'vi' | 'ja' | 'en' {
  try {
    const raw = window.localStorage.getItem('nori_v02_lang')
    if (raw) {
      const parsed = JSON.parse(raw) as string
      if (parsed === 'ja' || parsed === 'en' || parsed === 'vi') {
        return parsed
      }
    }
  } catch {
    // Fallback to document lang
  }
  const htmlLang = document.documentElement.lang
  if (htmlLang === 'ja' || htmlLang === 'en') return htmlLang
  return 'vi'
}

function triText(vi: string, ja: string, en: string): string {
  const lang = getActiveUiLang()
  if (lang === 'ja') return ja
  if (lang === 'en') return en
  return vi
}

export default defineNuxtPlugin(() => {
  if (typeof window === 'undefined' || typeof document === 'undefined') return

  // 1. Strict maxlength & key guard for <input type="number"> (matches nr.js lines 2016-2054)
  const blockedNumberKeys = new Set(['e', 'E', '+', '-'])

  document.addEventListener('keydown', (e: KeyboardEvent) => {
    const target = e.target
    if (target instanceof HTMLInputElement && target.type === 'number') {
      if (blockedNumberKeys.has(e.key)) {
        e.preventDefault()
      }
    }
  })

  document.addEventListener('input', (e: Event) => {
    const target = e.target
    if (!(target instanceof HTMLInputElement) || target.type !== 'number') return
    const maxAttr = target.getAttribute('maxlength')
    const maxLen = maxAttr ? parseInt(maxAttr, 10) : 0
    if (maxLen > 0 && target.value.length > maxLen) {
      target.value = target.value.slice(0, maxLen)
    }
  })

  // 2. Non-destructive Global Searchable Selectbox Portal (COMMON-SELECT-SEARCH)
  // Leaves Vue's <select> & <option> VNodes untouched while providing full accent-insensitive search.
  let activeSelect: HTMLSelectElement | null = null
  let panelEl: HTMLDivElement | null = null
  let searchInputEl: HTMLInputElement | null = null
  let listEl: HTMLDivElement | null = null
  let activeOptIdx = -1

  function closeSelectPanel(restoreFocus = false) {
    const prev = activeSelect
    if (prev) {
      prev.classList.remove('nr-ss-open')
    }
    activeSelect = null
    activeOptIdx = -1
    if (panelEl && panelEl.parentNode) {
      panelEl.parentNode.removeChild(panelEl)
    }
    panelEl = null
    searchInputEl = null
    listEl = null
    if (restoreFocus && prev) {
      prev.focus()
    }
  }

  function positionPanel() {
    if (!activeSelect || !panelEl) return
    const rect = activeSelect.getBoundingClientRect()
    if (rect.width === 0 && rect.height === 0) {
      closeSelectPanel(false)
      return
    }
    const minWidth = Math.max(rect.width, 220)
    const maxAllowedWidth = Math.max(220, window.innerWidth - 16)
    const width = Math.min(minWidth, maxAllowedWidth)
    let left = rect.left
    if (left + width > window.innerWidth - 8) {
      left = Math.max(8, window.innerWidth - width - 8)
    }

    panelEl.style.width = `${Math.round(width)}px`
    panelEl.style.left = `${Math.round(left)}px`

    const panelHeight = panelEl.offsetHeight || 270
    const spaceBelow = window.innerHeight - rect.bottom
    if (spaceBelow < panelHeight + 12 && rect.top > panelHeight + 12) {
      panelEl.style.top = `${Math.max(8, Math.round(rect.top - panelHeight - 4))}px`
    } else {
      panelEl.style.top = `${Math.round(rect.bottom + 4)}px`
    }
  }

  function selectOptionValue(val: string) {
    if (!activeSelect) return
    const sel = activeSelect
    if (sel.value !== val) {
      sel.value = val
      sel.dispatchEvent(new Event('input', { bubbles: true }))
      sel.dispatchEvent(new Event('change', { bubbles: true }))
    }
    closeSelectPanel(true)
  }

  function getVisibleEnabledOptions(): HTMLDivElement[] {
    if (!listEl) return []
    return Array.from(listEl.querySelectorAll<HTMLDivElement>('.nr-ss-opt:not(.is-disabled)'))
  }

  function highlightActiveOption(items: HTMLDivElement[]) {
    items.forEach((el, idx) => {
      el.classList.toggle('active', idx === activeOptIdx)
    })
    const activeItem = items[activeOptIdx]
    if (activeItem) {
      activeItem.scrollIntoView({ block: 'nearest' })
    }
  }

  function renderOptionList() {
    if (!activeSelect || !listEl || !searchInputEl) return
    const kw = normSearch(searchInputEl.value)
    listEl.innerHTML = ''
    activeOptIdx = -1
    let matchCount = 0

    const appendOptionItem = (opt: HTMLOptionElement) => {
      const text = (opt.textContent || '').trim()
      if (kw && !normSearch(`${text} ${opt.value}`).includes(kw)) return
      matchCount += 1

      const item = document.createElement('div')
      item.className = 'nr-ss-opt'
      if (opt.value === activeSelect?.value) item.classList.add('selected')
      if (opt.disabled) item.classList.add('is-disabled')
      item.dataset.val = opt.value

      const labelSpan = document.createElement('span')
      labelSpan.textContent = text
      item.appendChild(labelSpan)

      if (opt.value === activeSelect?.value) {
        const checkSpan = document.createElement('span')
        checkSpan.className = 'text-xs shrink-0'
        checkSpan.textContent = '✓'
        item.appendChild(checkSpan)
      }

      if (!opt.disabled) {
        item.addEventListener('mousedown', (ev) => {
          ev.preventDefault()
          ev.stopPropagation()
          selectOptionValue(opt.value)
        })
      }
      listEl?.appendChild(item)
    }

    Array.from(activeSelect.children).forEach((child) => {
      if (child instanceof HTMLOptGroupElement) {
        const groupMatches: HTMLOptionElement[] = []
        Array.from(child.children).forEach((sub) => {
          if (sub instanceof HTMLOptionElement) {
            const txt = (sub.textContent || '').trim()
            if (!kw || normSearch(`${txt} ${sub.value} ${child.label}`).includes(kw)) {
              groupMatches.push(sub)
            }
          }
        })
        if (groupMatches.length > 0) {
          const grpHeader = document.createElement('div')
          grpHeader.className = 'nr-ss-grp'
          grpHeader.textContent = child.label
          listEl?.appendChild(grpHeader)
          groupMatches.forEach((opt) => {
            matchCount += 1
            const item = document.createElement('div')
            item.className = 'nr-ss-opt'
            if (opt.value === activeSelect?.value) item.classList.add('selected')
            if (opt.disabled) item.classList.add('is-disabled')
            item.dataset.val = opt.value

            const labelSpan = document.createElement('span')
            labelSpan.textContent = (opt.textContent || '').trim()
            item.appendChild(labelSpan)

            if (opt.value === activeSelect?.value) {
              const checkSpan = document.createElement('span')
              checkSpan.className = 'text-xs shrink-0'
              checkSpan.textContent = '✓'
              item.appendChild(checkSpan)
            }

            if (!opt.disabled) {
              item.addEventListener('mousedown', (ev) => {
                ev.preventDefault()
                ev.stopPropagation()
                selectOptionValue(opt.value)
              })
            }
            listEl?.appendChild(item)
          })
        }
      } else if (child instanceof HTMLOptionElement) {
        appendOptionItem(child)
      }
    })

    if (matchCount === 0) {
      const emptyEl = document.createElement('div')
      emptyEl.className = 'nr-ss-empty'
      emptyEl.textContent = triText('Không tìm thấy kết quả phù hợp', '該当する項目がありません', 'No matching options')
      listEl.appendChild(emptyEl)
    }
  }

  function openSelectPanel(sel: HTMLSelectElement) {
    if (sel.disabled || sel.multiple || sel.dataset.noSearch === '1') return
    if (activeSelect === sel) {
      closeSelectPanel(true)
      return
    }
    closeSelectPanel(false)

    activeSelect = sel
    sel.classList.add('nr-ss-open')

    panelEl = document.createElement('div')
    panelEl.className = 'nr-ss-floating-panel'
    panelEl.setAttribute('role', 'listbox')

    searchInputEl = document.createElement('input')
    searchInputEl.type = 'text'
    searchInputEl.className = 'nr-ss-search'
    searchInputEl.autocomplete = 'off'
    searchInputEl.placeholder = triText('Nhập để tìm kiếm...', '入力して検索...', 'Type to search...')

    listEl = document.createElement('div')
    listEl.className = 'nr-ss-list'

    searchInputEl.addEventListener('input', () => {
      renderOptionList()
      positionPanel()
    })

    searchInputEl.addEventListener('keydown', (ev: KeyboardEvent) => {
      const items = getVisibleEnabledOptions()
      if (ev.key === 'ArrowDown') {
        ev.preventDefault()
        if (!items.length) return
        activeOptIdx = (activeOptIdx + 1) % items.length
        highlightActiveOption(items)
      } else if (ev.key === 'ArrowUp') {
        ev.preventDefault()
        if (!items.length) return
        activeOptIdx = (activeOptIdx - 1 + items.length) % items.length
        highlightActiveOption(items)
      } else if (ev.key === 'Enter') {
        ev.preventDefault()
        const chosen = items[activeOptIdx >= 0 ? activeOptIdx : 0]
        if (chosen && chosen.dataset.val !== undefined) {
          selectOptionValue(chosen.dataset.val)
        }
      } else if (ev.key === 'Escape') {
        ev.preventDefault()
        ev.stopPropagation()
        closeSelectPanel(true)
      }
    })

    panelEl.appendChild(searchInputEl)
    panelEl.appendChild(listEl)
    document.body.appendChild(panelEl)

    renderOptionList()
    positionPanel()

    window.requestAnimationFrame(() => {
      searchInputEl?.focus()
      const selectedItem = listEl?.querySelector<HTMLElement>('.nr-ss-opt.selected')
      selectedItem?.scrollIntoView({ block: 'nearest' })
    })
  }

  document.addEventListener('mousedown', (e: MouseEvent) => {
    if (e.button !== 0) return
    const target = e.target
    if (!(target instanceof Element)) return

    if (panelEl && panelEl.contains(target)) {
      return
    }

    const sel = target.closest('select')
    if (sel instanceof HTMLSelectElement && !sel.multiple && !sel.disabled && sel.dataset.noSearch !== '1') {
      e.preventDefault()
      openSelectPanel(sel)
      return
    }

    if (activeSelect) {
      closeSelectPanel(false)
    }
  })

  document.addEventListener('keydown', (e: KeyboardEvent) => {
    // Keyboard trigger on focused <select>
    if (e.target instanceof HTMLSelectElement) {
      const sel = e.target
      if (!sel.multiple && !sel.disabled && sel.dataset.noSearch !== '1') {
        if (e.key === 'Enter' || e.key === ' ' || (e.key === 'ArrowDown' && e.altKey)) {
          e.preventDefault()
          openSelectPanel(sel)
          return
        }
      }
    }

    // Global Escape key: close open select dropdown first, otherwise close topmost open modal
    if (e.key === 'Escape') {
      if (activeSelect) {
        e.preventDefault()
        closeSelectPanel(true)
        return
      }
      const backdrops = document.querySelectorAll<HTMLElement>('.nr-modal-backdrop')
      const topBackdrop = backdrops[backdrops.length - 1]
      if (topBackdrop) {
        const closeBtn = topBackdrop.querySelector<HTMLButtonElement>('.nr-modal-head button')
        if (closeBtn) {
          closeBtn.click()
        } else {
          topBackdrop.click()
        }
      }
    }
  })

  window.addEventListener('resize', () => {
    if (activeSelect) positionPanel()
  })

  window.addEventListener(
    'scroll',
    (e: Event) => {
      if (!activeSelect || !panelEl) return
      if (e.target instanceof Node && panelEl.contains(e.target)) return
      positionPanel()
    },
    true
  )
})
