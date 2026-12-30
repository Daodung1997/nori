import { nextTick, onBeforeUnmount, watch, type Ref } from 'vue'

export interface SmartSearchCommitContext {
  signal: AbortSignal
  query: string
}

export interface UseSmartFilterSearchOptions {
  searchKw: Ref<string>
  page?: Ref<number>
  pageSize?: Ref<number>
  /** Idle typing debounce window in milliseconds (default: 450ms) */
  debounceMs?: number
  onCommit: (ctx: SmartSearchCommitContext) => void | Promise<void>
}

export interface SmartSearchInputEventHandlers {
  compositionstart: () => void
  compositionend: () => void
  input: (ev?: Event) => void
  keydown: (ev: KeyboardEvent) => void
  blur: () => void
  search: () => void
}

export function isCallerAbortError(err: unknown, signal?: AbortSignal): boolean {
  if (signal?.aborted) return true
  if (err && typeof err === 'object' && 'name' in err) {
    return (err as { name?: string }).name === 'AbortError'
  }
  return false
}

/**
 * Unified 5-layer filter & search input controller for Web Admin tables:
 * 1. IME Composition Guard (`compositionstart` / `compositionend` + `InputEvent.isComposing`)
 *    so Vietnamese Telex/VNI and Japanese Kana-Kanji never fire mid-syllable API calls.
 * 2. Idle-typing debounce (`450ms` default) + instant `0ms` commit on `Enter`, `blur`, or `type="search"` clear.
 * 3. Trimmed keyword deduplication (`lastCommittedQuery`) so trailing spaces or typing & backspacing
 *    back to the already-loaded keyword fires `0` redundant API calls.
 * 4. Guarded `page = 1` reset that suppresses `watch([page, pageSize])` so searching or filtering
 *    from page 2+ never triggers double API requests.
 * 5. Automatic `AbortController` cancellation of superseded in-flight filter/search requests.
 */
export function useSmartFilterSearch(options: UseSmartFilterSearchOptions) {
  const debounceMs = options.debounceMs ?? 450
  let debounceTimer: ReturnType<typeof setTimeout> | null = null
  let isComposing = false
  let suppressPageWatch = false
  let activeAbortController: AbortController | null = null
  let lastCommittedQuery = options.searchKw.value.trim()

  function clearPendingTimer(): void {
    if (debounceTimer !== null) {
      clearTimeout(debounceTimer)
      debounceTimer = null
    }
  }

  function nextAbortSignal(): AbortSignal {
    if (activeAbortController) {
      activeAbortController.abort()
    }
    activeAbortController = new AbortController()
    lastCommittedQuery = options.searchKw.value.trim()
    return activeAbortController.signal
  }

  function executeCommit(resetPage: boolean): void {
    clearPendingTimer()
    if (resetPage && options.page && options.page.value !== 1) {
      suppressPageWatch = true
      options.page.value = 1
      void nextTick(() => {
        suppressPageWatch = false
      })
    }
    const signal = nextAbortSignal()
    const query = lastCommittedQuery
    void Promise.resolve(options.onCommit({ signal, query })).catch((err: unknown) => {
      if (!isCallerAbortError(err, signal)) {
        // Non-abort errors are handled by apiRequest / caller
      }
    })
  }

  function scheduleDebouncedSearch(): void {
    clearPendingTimer()
    const nextTrimmed = options.searchKw.value.trim()
    if (nextTrimmed === lastCommittedQuery) {
      return
    }
    debounceTimer = setTimeout(() => {
      debounceTimer = null
      if (options.searchKw.value.trim() === lastCommittedQuery) {
        return
      }
      executeCommit(true)
    }, debounceMs)
  }

  function flushSearchNow(): void {
    isComposing = false
    clearPendingTimer()
    const nextTrimmed = options.searchKw.value.trim()
    if (nextTrimmed === lastCommittedQuery) {
      return
    }
    executeCommit(true)
  }

  function triggerFilterReload(): void {
    isComposing = false
    executeCommit(true)
  }

  const searchInputEvents: SmartSearchInputEventHandlers = {
    compositionstart() {
      isComposing = true
      clearPendingTimer()
    },
    compositionend() {
      isComposing = false
      scheduleDebouncedSearch()
    },
    input(ev?: Event) {
      const nativeComposing = Boolean(
        ev && typeof ev === 'object' && 'isComposing' in ev && (ev as InputEvent).isComposing
      )
      if (isComposing || nativeComposing) {
        clearPendingTimer()
        return
      }
      scheduleDebouncedSearch()
    },
    keydown(ev: KeyboardEvent) {
      if (ev.key === 'Enter' && !isComposing && !ev.isComposing) {
        ev.preventDefault()
        flushSearchNow()
      }
    },
    blur() {
      flushSearchNow()
    },
    search() {
      flushSearchNow()
    }
  }

  if (options.page) {
    const watchedRefs = options.pageSize ? [options.page, options.pageSize] : [options.page]
    watch(watchedRefs, () => {
      if (suppressPageWatch) return
      clearPendingTimer()
      executeCommit(false)
    })
  }

  onBeforeUnmount(() => {
    clearPendingTimer()
    if (activeAbortController) {
      activeAbortController.abort()
      activeAbortController = null
    }
  })

  return {
    searchInputEvents,
    flushSearchNow,
    triggerFilterReload,
    nextAbortSignal
  }
}
