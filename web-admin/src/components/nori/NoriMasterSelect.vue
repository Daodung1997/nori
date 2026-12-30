<template>
  <div ref="rootRef" class="relative w-full min-w-0">
    <div
      ref="triggerRef"
      role="combobox"
      tabindex="0"
      :aria-expanded="isOpen"
      :aria-disabled="disabled"
      :data-testid="testId"
      :class="cn(
        'input flex items-center justify-between gap-1.5 select-none transition-colors',
        disabled ? 'bg-[#F1F5F9] text-[#94A3B8] cursor-not-allowed' : 'cursor-pointer hover:border-[#94A3B8]',
        isOpen && !disabled && !invalid ? 'border-[var(--nr-primary)] ring-3 ring-[#1D4ED8]/15' : '',
        invalid ? 'invalid' : ''
      )"
      @click="toggleDropdown"
      @keydown="onTriggerKeydown"
    >
      <div class="flex items-center gap-1.5 min-w-0 flex-1 overflow-hidden">
        <Loader2
          v-if="resolvingSelected && !selectedDisplayOption"
          class="w-3.5 h-3.5 animate-spin text-[var(--nr-primary)] shrink-0"
        />
        <span
          :class="cn(
            'truncate text-[13.5px]',
            hasActiveSelection ? 'text-[var(--nr-text)] font-medium' : 'text-[#64748B]'
          )"
          :title="displayLabel"
        >
          {{ displayLabel }}
        </span>
        <span
          v-if="selectedDisplayOption?.badge"
          :class="cn(
            'badge shrink-0 text-[10.5px] px-1.5 py-0',
            selectedDisplayOption.badgeTone || 'info'
          )"
        >
          {{ selectedDisplayOption.badge }}
        </span>
      </div>

      <div class="flex items-center gap-1 shrink-0">
        <button
          v-if="showClearButton"
          type="button"
          class="w-5 h-5 rounded-full inline-flex items-center justify-center text-[#64748B] hover:text-[#DC2626] hover:bg-[#FEE2E2] transition-colors cursor-pointer border-0 bg-transparent p-0"
          :data-testid="testId ? `${testId}_clear` : undefined"
          :title="bi('Xóa lựa chọn', '選択をクリア', 'Clear selection')"
          @click.stop="handleClear"
        >
          <X class="w-3.5 h-3.5" />
        </button>
        <ChevronDown
          :class="cn(
            'w-4 h-4 text-[#64748B] transition-transform duration-150 shrink-0',
            isOpen ? 'rotate-180 text-[var(--nr-primary)]' : ''
          )"
        />
      </div>
    </div>

    <div
      v-if="isOpen && !disabled"
      :class="cn(
        'absolute left-0 right-0 z-[95] bg-white border border-[#CBD5E1] rounded-[10px] shadow-[0_14px_34px_rgba(15,23,42,0.18)] flex flex-col overflow-hidden min-w-0',
        openUpward ? 'bottom-[calc(100%+4px)]' : 'top-[calc(100%+4px)]'
      )"
    >
      <div class="p-2 border-b border-[#E2E8F0] bg-[#F8FAFC]">
        <div class="relative flex items-center">
          <Search class="w-3.5 h-3.5 text-[#64748B] absolute left-2.5 pointer-events-none" />
          <input
            ref="searchInputRef"
            v-model="searchQuery"
            type="text"
            class="w-full h-8 pl-8 pr-7 text-[13px] bg-white border border-[#CBD5E1] rounded-[7px] text-[var(--nr-text)] focus:outline-none focus:border-[var(--nr-primary)]"
            :data-testid="testId ? `${testId}_search` : undefined"
            :placeholder="effectiveSearchPlaceholder"
            @compositionstart="onSearchCompositionStart"
            @compositionend="onSearchCompositionEnd"
            @input="onSearchInput"
            @keydown="onSearchKeydown"
          >
          <button
            v-if="searchQuery"
            type="button"
            class="w-5 h-5 rounded-full inline-flex items-center justify-center text-[#64748B] hover:text-[#0F172A] absolute right-1.5 cursor-pointer border-0 bg-transparent p-0"
            @click.stop="clearSearch"
          >
            <X class="w-3 h-3" />
          </button>
        </div>
      </div>

      <div
        ref="listRef"
        class="max-h-[252px] overflow-y-auto overflow-x-hidden divide-y divide-[#F1F5F9]"
        @scroll="onListScroll"
      >
        <div
          v-if="loadingInitial"
          class="px-3 py-5 flex items-center justify-center gap-2 text-[12.5px] text-[#64748B]"
        >
          <Loader2 class="w-4 h-4 animate-spin text-[var(--nr-primary)]" />
          <span>{{ bi('Đang tải dữ liệu Master...', 'マスタ読込中...', 'Loading master records...') }}</span>
        </div>

        <template v-else>
          <button
            v-for="(opt, idx) in renderedOptions"
            :key="opt.value"
            type="button"
            :data-testid="testId ? `${testId}_opt_${opt.value}` : undefined"
            :disabled="opt.disabled && opt.value !== modelValue"
            :class="cn(
              'w-full text-left px-3 py-2 flex items-start justify-between gap-2 transition-colors border-0 bg-transparent',
              opt.disabled && opt.value !== modelValue
                ? 'opacity-55 cursor-not-allowed bg-[#F8FAFC]'
                : 'cursor-pointer hover:bg-[#EFF6FF]',
              opt.value === modelValue ? 'bg-[#EFF6FF]/80' : '',
              highlightedIndex === idx && !(opt.disabled && opt.value !== modelValue) ? 'bg-[#EFF6FF]' : ''
            )"
            @mouseenter="highlightedIndex = idx"
            @click.stop="selectOption(opt)"
          >
            <div class="min-w-0 flex-1">
              <div class="flex items-center gap-1.5 flex-wrap">
                <span
                  :class="cn(
                    'text-[13px] leading-snug break-words',
                    opt.value === modelValue ? 'font-bold text-[#1D4ED8]' : 'font-semibold text-[#0F172A]'
                  )"
                >
                  {{ opt.label }}
                </span>
                <span
                  v-if="opt.badge"
                  :class="cn('badge text-[10.5px] px-1.5 py-0', opt.badgeTone || 'info')"
                >
                  {{ opt.badge }}
                </span>
              </div>
              <div
                v-if="opt.sublabel"
                class="text-[11.5px] text-[#64748B] mt-0.5 truncate"
                :title="opt.sublabel"
              >
                {{ opt.sublabel }}
              </div>
            </div>
            <Check
              v-if="opt.value === modelValue"
              class="w-4 h-4 text-[#1D4ED8] shrink-0 mt-0.5"
            />
          </button>

          <div
            v-if="!renderedOptions.length"
            class="px-3 py-5 text-center text-[12.5px] text-[#64748B]"
          >
            {{ bi('Không tìm thấy dữ liệu phù hợp.', '該当するデータがありません。', 'No matching records found.') }}
          </div>

          <div
            v-if="loadingMore"
            class="px-3 py-2.5 flex items-center justify-center gap-1.5 text-[12px] text-[var(--nr-primary)] bg-[#F8FAFC]"
          >
            <Loader2 class="w-3.5 h-3.5 animate-spin" />
            <span>{{ bi(`Đang tải thêm ${pageSize} bản ghi...`, `さらに${pageSize}件を読込中...`, `Loading ${pageSize} more...`) }}</span>
          </div>
        </template>
      </div>

      <div
        v-if="!loadingInitial && (totalCount > 0 || renderedOptions.length > 0)"
        class="px-3 py-1.5 bg-[#F8FAFC] border-t border-[#E2E8F0] flex items-center justify-between text-[11px] text-[#64748B]"
      >
        <span>
          {{ bi(
            `Hiển thị ${loadedDynamicCount}/${Math.max(totalCount, loadedDynamicCount)}`,
            `${loadedDynamicCount}/${Math.max(totalCount, loadedDynamicCount)} 件表示`,
            `Showing ${loadedDynamicCount}/${Math.max(totalCount, loadedDynamicCount)}`
          ) }}
        </span>
        <span v-if="hasMore" class="text-[#1D4ED8] font-semibold">
          {{ bi('Cuộn xuống tải thêm ↓', 'スクロールで追加読込 ↓', 'Scroll for more ↓') }}
        </span>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { Check, ChevronDown, Loader2, Search, X } from 'lucide-vue-next'
import { cn } from '~/lib/utils'
import { useNori } from '~/composables/useNori'

export interface MasterSelectOption {
  value: string
  label: string
  sublabel?: string
  badge?: string
  badgeTone?: 'info' | 'teal' | 'warn' | 'danger' | 'ok'
  disabled?: boolean
  meta?: Record<string, unknown>
}

export interface MasterSelectPageResult {
  items: MasterSelectOption[]
  total: number
  pinned?: MasterSelectOption | null
}

export interface MasterSelectFetchParams {
  page: number
  perPage: number
  q: string
  currentValue: string
  signal?: AbortSignal
}

const props = withDefaults(defineProps<{
  modelValue: string
  fetchPage: (params: MasterSelectFetchParams) => Promise<MasterSelectPageResult>
  resolveSelected?: (value: string) => Promise<MasterSelectOption | null>
  initialOption?: MasterSelectOption | null
  staticTopOptions?: MasterSelectOption[]
  placeholder?: string
  searchPlaceholder?: string
  pageSize?: number
  clearable?: boolean
  clearValue?: string
  disabled?: boolean
  invalid?: boolean
  testId?: string
  fetchKey?: string | number
}>(), {
  resolveSelected: undefined,
  initialOption: null,
  staticTopOptions: () => [],
  placeholder: '',
  searchPlaceholder: '',
  pageSize: 30,
  clearable: true,
  clearValue: '',
  disabled: false,
  invalid: false,
  testId: undefined,
  fetchKey: ''
})

const emit = defineEmits<{
  'update:modelValue': [value: string]
  change: [value: string, option: MasterSelectOption | null]
  blur: []
}>()

const { bi } = useNori()

const rootRef = ref<HTMLElement | null>(null)
const triggerRef = ref<HTMLElement | null>(null)
const searchInputRef = ref<HTMLInputElement | null>(null)
const listRef = ref<HTMLElement | null>(null)

const isOpen = ref(false)
const openUpward = ref(false)
const searchQuery = ref('')
const items = ref<MasterSelectOption[]>([])
const totalCount = ref(0)
const currentPage = ref(1)
const loadingInitial = ref(false)
const loadingMore = ref(false)
const resolvingSelected = ref(false)
const highlightedIndex = ref(0)
const hasLoadedOnce = ref(false)

const optionCache = ref<Record<string, MasterSelectOption>>({})

let searchDebounceTimer: ReturnType<typeof setTimeout> | null = null
let fetchKeyDebounceTimer: ReturnType<typeof setTimeout> | null = null
let pageAbortController: AbortController | null = null
let activeRequestSeq = 0

function cacheOption(opt: MasterSelectOption | null | undefined): void {
  if (!opt || !opt.value) return
  optionCache.value = {
    ...optionCache.value,
    [opt.value]: opt
  }
}

function cacheOptions(list: MasterSelectOption[]): void {
  if (!list.length) return
  const next = { ...optionCache.value }
  for (const opt of list) {
    if (opt.value) {
      next[opt.value] = opt
    }
  }
  optionCache.value = next
}

const matchingStaticOptions = computed<MasterSelectOption[]>(() => {
  const kw = searchQuery.value.trim().toLowerCase()
  if (!kw) return props.staticTopOptions
  return props.staticTopOptions.filter(opt =>
    opt.label.toLowerCase().includes(kw)
    || (opt.sublabel || '').toLowerCase().includes(kw)
    || opt.value.toLowerCase().includes(kw)
  )
})

const selectedDisplayOption = computed<MasterSelectOption | null>(() => {
  const val = props.modelValue
  if (val === '' && props.clearValue === '') {
    const emptyStatic = props.staticTopOptions.find(o => o.value === '')
    return emptyStatic || null
  }
  const fromStatic = props.staticTopOptions.find(o => o.value === val)
  if (fromStatic) return fromStatic
  if (props.initialOption && props.initialOption.value === val) {
    return props.initialOption
  }
  const fromItems = items.value.find(o => o.value === val)
  if (fromItems) return fromItems
  return optionCache.value[val] || null
})

const hasActiveSelection = computed(() =>
  props.modelValue !== '' && props.modelValue !== props.clearValue
)

const displayLabel = computed(() => {
  if (selectedDisplayOption.value) {
    return selectedDisplayOption.value.label
  }
  if (hasActiveSelection.value) {
    return props.modelValue
  }
  return props.placeholder || bi('-- Chọn từ danh mục --', '-- 選択してください --', '-- Select option --')
})

const effectiveSearchPlaceholder = computed(() =>
  props.searchPlaceholder || bi('Tìm theo mã, tên, SĐT...', 'コード・名称・電話で検索...', 'Search code, name, phone...')
)

const showClearButton = computed(() =>
  !props.disabled
  && props.clearable
  && props.modelValue !== props.clearValue
  && props.modelValue !== ''
)

const renderedOptions = computed<MasterSelectOption[]>(() => {
  const out: MasterSelectOption[] = []
  const seen = new Set<string>()

  for (const st of matchingStaticOptions.value) {
    if (!seen.has(st.value)) {
      seen.add(st.value)
      out.push(st)
    }
  }

  // Pin active selection at top when not searching so Edit forms always highlight current choice
  if (!searchQuery.value.trim() && hasActiveSelection.value && selectedDisplayOption.value) {
    const cur = selectedDisplayOption.value
    if (!seen.has(cur.value) && !items.value.some(x => x.value === cur.value)) {
      seen.add(cur.value)
      out.push(cur)
    }
  }

  for (const it of items.value) {
    if (!seen.has(it.value)) {
      seen.add(it.value)
      out.push(it)
    }
  }
  return out
})

const loadedDynamicCount = computed(() => items.value.length)

const hasMore = computed(() => items.value.length < totalCount.value)

async function loadPage(page: number, append: boolean): Promise<void> {
  const seq = ++activeRequestSeq
  if (!append && pageAbortController) {
    pageAbortController.abort()
  }
  const controller = new AbortController()
  if (!append) {
    pageAbortController = controller
  }
  if (append) {
    loadingMore.value = true
  } else {
    loadingInitial.value = true
  }

  try {
    const res = await props.fetchPage({
      page,
      perPage: props.pageSize,
      q: searchQuery.value.trim(),
      currentValue: props.modelValue,
      signal: controller.signal
    })
    if (seq !== activeRequestSeq) return

    cacheOptions(res.items)
    if (res.pinned) {
      cacheOption(res.pinned)
    }

    if (append) {
      const existing = new Set(items.value.map(i => i.value))
      const merged = [...items.value]
      for (const item of res.items) {
        if (!existing.has(item.value)) {
          existing.add(item.value)
          merged.push(item)
        }
      }
      items.value = merged
    } else {
      items.value = res.items
      highlightedIndex.value = 0
      if (listRef.value) {
        listRef.value.scrollTop = 0
      }
    }

    currentPage.value = page
    totalCount.value = Math.max(res.total, items.value.length)
    hasLoadedOnce.value = true
  } catch {
    if (seq !== activeRequestSeq || controller.signal.aborted) {
      return
    }
    if (!append) {
      items.value = []
      totalCount.value = 0
    }
  } finally {
    if (seq === activeRequestSeq) {
      loadingInitial.value = false
      loadingMore.value = false
    }
  }
}

async function ensureSelectedHydrated(val: string): Promise<void> {
  if (!val || val === props.clearValue) return
  if (props.staticTopOptions.some(o => o.value === val)) return
  if (props.initialOption?.value === val) {
    cacheOption(props.initialOption)
    return
  }
  if (optionCache.value[val]) return

  resolvingSelected.value = true
  try {
    if (props.resolveSelected) {
      const hit = await props.resolveSelected(val)
      if (hit) {
        cacheOption(hit)
        return
      }
    }
    // Fallback: load page 1 with currentValue so backend `pinned` or top-30 hydrates it
    await loadPage(1, false)
  } catch {
    // keep raw value fallback
  } finally {
    resolvingSelected.value = false
  }
}

function computeDropdownPlacement(): void {
  if (typeof window === 'undefined' || !triggerRef.value) {
    openUpward.value = false
    return
  }
  const rect = triggerRef.value.getBoundingClientRect()
  const spaceBelow = window.innerHeight - rect.bottom
  openUpward.value = spaceBelow < 300 && rect.top > 310
}

async function openDropdown(): Promise<void> {
  if (props.disabled || isOpen.value) return
  computeDropdownPlacement()
  isOpen.value = true
  isSearchComposing = false
  searchQuery.value = ''
  lastCommittedMasterQuery = ''
  await loadPage(1, false)
  await nextTick()
  searchInputRef.value?.focus()
}

function closeDropdown(emitBlur = true): void {
  if (!isOpen.value) return
  isOpen.value = false
  if (searchDebounceTimer) {
    clearTimeout(searchDebounceTimer)
    searchDebounceTimer = null
  }
  if (emitBlur) {
    emit('blur')
  }
}

function toggleDropdown(): void {
  if (props.disabled) return
  if (isOpen.value) {
    closeDropdown(true)
  } else {
    void openDropdown()
  }
}

function selectOption(opt: MasterSelectOption): void {
  if (opt.disabled && opt.value !== props.modelValue) return
  cacheOption(opt)
  emit('update:modelValue', opt.value)
  emit('change', opt.value, opt)
  closeDropdown(true)
}

function handleClear(): void {
  if (props.disabled) return
  const clearedOpt = props.staticTopOptions.find(o => o.value === props.clearValue) || null
  emit('update:modelValue', props.clearValue)
  emit('change', props.clearValue, clearedOpt)
}

let isSearchComposing = false
let lastCommittedMasterQuery = ''

function onSearchCompositionStart(): void {
  isSearchComposing = true
  if (searchDebounceTimer) {
    clearTimeout(searchDebounceTimer)
    searchDebounceTimer = null
  }
}

function onSearchCompositionEnd(): void {
  isSearchComposing = false
  onSearchInput()
}

function onSearchInput(ev?: Event): void {
  const nativeComposing = Boolean(
    ev && typeof ev === 'object' && 'isComposing' in ev && (ev as InputEvent).isComposing
  )
  if (isSearchComposing || nativeComposing) {
    if (searchDebounceTimer) {
      clearTimeout(searchDebounceTimer)
      searchDebounceTimer = null
    }
    return
  }
  if (searchDebounceTimer) clearTimeout(searchDebounceTimer)
  const nextTrimmed = searchQuery.value.trim()
  if (nextTrimmed === lastCommittedMasterQuery) {
    return
  }
  searchDebounceTimer = setTimeout(() => {
    searchDebounceTimer = null
    const committed = searchQuery.value.trim()
    if (committed === lastCommittedMasterQuery) return
    lastCommittedMasterQuery = committed
    void loadPage(1, false)
  }, 220)
}

function clearSearch(): void {
  isSearchComposing = false
  if (searchDebounceTimer) {
    clearTimeout(searchDebounceTimer)
    searchDebounceTimer = null
  }
  searchQuery.value = ''
  lastCommittedMasterQuery = ''
  void loadPage(1, false)
  searchInputRef.value?.focus()
}

function onListScroll(ev: Event): void {
  const el = ev.target as HTMLElement | null
  if (!el || loadingInitial.value || loadingMore.value || !hasMore.value) return
  if (el.scrollTop + el.clientHeight >= el.scrollHeight - 40) {
    void loadPage(currentPage.value + 1, true)
  }
}

function onTriggerKeydown(ev: KeyboardEvent): void {
  if (props.disabled) return
  if (ev.key === 'Enter' || ev.key === ' ' || ev.key === 'ArrowDown') {
    ev.preventDefault()
    if (!isOpen.value) {
      void openDropdown()
    }
  } else if (ev.key === 'Escape' && isOpen.value) {
    ev.preventDefault()
    closeDropdown(true)
  }
}

function onSearchKeydown(ev: KeyboardEvent): void {
  const opts = renderedOptions.value
  if (ev.key === 'Escape') {
    ev.preventDefault()
    closeDropdown(true)
    triggerRef.value?.focus()
    return
  }
  if (!opts.length) return
  if (ev.key === 'ArrowDown') {
    ev.preventDefault()
    highlightedIndex.value = (highlightedIndex.value + 1) % opts.length
  } else if (ev.key === 'ArrowUp') {
    ev.preventDefault()
    highlightedIndex.value = (highlightedIndex.value - 1 + opts.length) % opts.length
  } else if (ev.key === 'Enter') {
    ev.preventDefault()
    const target = opts[highlightedIndex.value]
    if (target && !(target.disabled && target.value !== props.modelValue)) {
      selectOption(target)
    }
  }
}

function onDocumentPointerDown(ev: MouseEvent): void {
  if (!isOpen.value || !rootRef.value) return
  const target = ev.target as Node | null
  if (target && !rootRef.value.contains(target)) {
    closeDropdown(true)
  }
}

async function reload(): Promise<void> {
  optionCache.value = {}
  if (props.initialOption) {
    cacheOption(props.initialOption)
  }
  await loadPage(1, false)
  if (props.modelValue && props.modelValue !== props.clearValue) {
    await ensureSelectedHydrated(props.modelValue)
  }
}

watch(
  () => props.initialOption,
  (opt) => {
    if (opt) cacheOption(opt)
  },
  { immediate: true }
)

watch(
  () => props.modelValue,
  (val) => {
    if (val && val !== props.clearValue) {
      void ensureSelectedHydrated(val)
    }
  },
  { immediate: true }
)

watch(
  () => props.fetchKey,
  () => {
    hasLoadedOnce.value = false
    if (fetchKeyDebounceTimer) {
      clearTimeout(fetchKeyDebounceTimer)
    }
    fetchKeyDebounceTimer = setTimeout(() => {
      fetchKeyDebounceTimer = null
      if (isOpen.value) {
        void loadPage(1, false)
      } else if (props.modelValue && props.modelValue !== props.clearValue) {
        optionCache.value = {}
        if (props.initialOption) cacheOption(props.initialOption)
        void ensureSelectedHydrated(props.modelValue)
      }
    }, 150)
  }
)

onMounted(() => {
  if (typeof document !== 'undefined') {
    document.addEventListener('mousedown', onDocumentPointerDown)
  }
})

onBeforeUnmount(() => {
  if (typeof document !== 'undefined') {
    document.removeEventListener('mousedown', onDocumentPointerDown)
  }
  if (searchDebounceTimer) {
    clearTimeout(searchDebounceTimer)
  }
  if (fetchKeyDebounceTimer) {
    clearTimeout(fetchKeyDebounceTimer)
  }
  if (pageAbortController) {
    pageAbortController.abort()
  }
})

defineExpose({
  reload,
  openDropdown,
  closeDropdown
})
</script>
