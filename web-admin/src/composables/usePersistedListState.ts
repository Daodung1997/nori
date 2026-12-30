import { computed, nextTick, onBeforeUnmount, onMounted, watch, type ComputedRef, type Ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import {
  readPersistedListRecord,
  writePersistedListRecord
} from '~/lib/noriNavigationHistory'

export interface PersistedFieldBinding {
  readonly ref: Ref<unknown>
  readonly aliasQueryKeys: readonly string[]
  applyRaw(raw: string | undefined): void
  serializeNonDefault(): string | null
  resetToDefault(): void
}

export interface PersistedStringOptions<T extends string> {
  allowed?: readonly T[]
  normalize?: (raw: string) => string
  aliasQueryKeys?: readonly string[]
}

export function persistedStringField<T extends string = string>(
  target: Ref<T>,
  defaultValue: T,
  options: PersistedStringOptions<T> = {}
): PersistedFieldBinding {
  const parseValue = (raw: string | undefined): T => {
    if (raw === undefined) return defaultValue
    const normalized = options.normalize ? options.normalize(raw) : raw
    if (options.allowed && !options.allowed.includes(normalized as T)) {
      return defaultValue
    }
    return normalized as T
  }

  return {
    ref: target,
    aliasQueryKeys: options.aliasQueryKeys ?? [],
    applyRaw(raw: string | undefined) {
      const next = parseValue(raw)
      if (target.value !== next) {
        target.value = next
      }
    },
    serializeNonDefault() {
      const cur = options.normalize ? (options.normalize(target.value) as T) : target.value
      return cur !== defaultValue ? String(cur) : null
    },
    resetToDefault() {
      if (target.value !== defaultValue) {
        target.value = defaultValue
      }
    }
  }
}

export interface PersistedIntOptions {
  min?: number
  max?: number
  aliasQueryKeys?: readonly string[]
}

export function persistedIntField(
  target: Ref<number>,
  defaultValue: number,
  options: PersistedIntOptions = {}
): PersistedFieldBinding {
  const minVal = options.min ?? 1
  const maxVal = options.max ?? 500
  const parseValue = (raw: string | undefined): number => {
    if (raw === undefined || raw.trim() === '') return defaultValue
    const parsed = Number.parseInt(raw.trim(), 10)
    if (!Number.isFinite(parsed) || parsed < minVal || parsed > maxVal) {
      return defaultValue
    }
    return parsed
  }

  return {
    ref: target,
    aliasQueryKeys: options.aliasQueryKeys ?? [],
    applyRaw(raw: string | undefined) {
      const next = parseValue(raw)
      if (target.value !== next) {
        target.value = next
      }
    },
    serializeNonDefault() {
      return target.value !== defaultValue ? String(target.value) : null
    },
    resetToDefault() {
      if (target.value !== defaultValue) {
        target.value = defaultValue
      }
    }
  }
}

const FLASH_TOAST_QUERY_KEYS = new Set<string>([
  'saved',
  'saved_contract',
  'saved_acc',
  'generated'
])

function extractQueryStringValue(
  queryObj: Record<string, unknown> | undefined,
  primaryKey: string,
  aliases: readonly string[]
): string | undefined {
  if (!queryObj) return undefined
  const candidates = [primaryKey, ...aliases]
  for (const key of candidates) {
    if (!(key in queryObj)) continue
    const raw = queryObj[key]
    if (typeof raw === 'string') return raw
    if (Array.isArray(raw) && typeof raw[0] === 'string') return raw[0]
    if (typeof raw === 'number') return String(raw)
  }
  return undefined
}

/**
 * Synchronizes a management list screen's search keyword, filters, active tab, and pagination
 * with `sessionStorage` and URL query parameters so returning from Detail / Create / Edit pages
 * (via Back, Cancel, Save, or browser Back) always restores the exact search state.
 */
export function usePersistedListState(
  listKey: string,
  fields: Record<string, PersistedFieldBinding>,
  options: { basePath?: string, extraFlashQueryKeys?: readonly string[] } = {}
): {
  currentListPath: ComputedRef<string>
  resetPersistedFilters: () => void
} {
  let route: ReturnType<typeof useRoute> | undefined
  let router: ReturnType<typeof useRouter> | undefined
  try {
    route = useRoute()
    router = useRouter()
  } catch {
    route = undefined
    router = undefined
  }

  const fieldEntries = Object.entries(fields)
  const managedQueryKeys = new Set<string>()
  for (const [key, binding] of fieldEntries) {
    managedQueryKeys.add(key)
    for (const alias of binding.aliasQueryKeys) {
      managedQueryKeys.add(alias)
    }
  }
  const flashKeys = new Set<string>(FLASH_TOAST_QUERY_KEYS)
  for (const fk of options.extraFlashQueryKeys ?? []) {
    flashKeys.add(fk)
  }

  const collectSnapshotRecord = (): Record<string, string> => {
    const out: Record<string, string> = {}
    for (const [key, binding] of fieldEntries) {
      const val = binding.serializeNonDefault()
      if (val !== null) {
        out[key] = val
      }
    }
    return out
  }

  // Hydrate synchronously during `<script setup>` BEFORE `watch([page, pageSize])` and `onMounted` run.
  const rawQuery = (route?.query ?? undefined) as Record<string, unknown> | undefined
  let hasExplicitFilterInUrl = false
  if (rawQuery) {
    for (const qk of Object.keys(rawQuery)) {
      if (managedQueryKeys.has(qk)) {
        const v = rawQuery[qk]
        if (v !== undefined && v !== null && String(v) !== '') {
          hasExplicitFilterInUrl = true
          break
        }
      }
    }
  }

  if (hasExplicitFilterInUrl) {
    for (const [key, binding] of fieldEntries) {
      const qVal = extractQueryStringValue(rawQuery, key, binding.aliasQueryKeys)
      binding.applyRaw(qVal)
    }
    writePersistedListRecord(listKey, collectSnapshotRecord())
  } else {
    const saved = readPersistedListRecord(listKey)
    if (saved) {
      for (const [key, binding] of fieldEntries) {
        binding.applyRaw(saved[key])
      }
    }
  }

  const syncUrlQuery = (): void => {
    if (!router || !route || typeof router.replace !== 'function') return
    const targetPath = options.basePath || route.path
    if (!targetPath) return
    if (route.path && options.basePath && route.path !== options.basePath) return

    const snapshot = collectSnapshotRecord()
    const currentQuery = (route.query ?? {}) as Record<string, unknown>
    const nextQuery: Record<string, string> = {}

    // Preserve any unrelated query keys while dropping one-time flash toast flags and old managed keys
    for (const [k, v] of Object.entries(currentQuery)) {
      if (managedQueryKeys.has(k) || flashKeys.has(k)) continue
      if (typeof v === 'string' && v !== '') {
        nextQuery[k] = v
      }
    }
    for (const [k, v] of Object.entries(snapshot)) {
      nextQuery[k] = v
    }

    const curEntries = Object.entries(currentQuery)
      .filter(([, v]) => v !== undefined && v !== null && String(v) !== '')
      .map(([k, v]) => [k, Array.isArray(v) ? String(v[0] ?? '') : String(v)] as const)
    const nextEntries = Object.entries(nextQuery)

    const sameLength = curEntries.length === nextEntries.length
    const isIdentical = sameLength && nextEntries.every(([k, v]) => {
      const hit = curEntries.find(([ck]) => ck === k)
      return Boolean(hit && hit[1] === v)
    })

    if (!isIdentical) {
      void Promise.resolve(router.replace({ path: targetPath, query: nextQuery })).catch(() => {})
    }
  }

  let urlSyncTimer: ReturnType<typeof setTimeout> | null = null

  function scheduleUrlSync(): void {
    if (urlSyncTimer !== null) clearTimeout(urlSyncTimer)
    urlSyncTimer = setTimeout(() => {
      urlSyncTimer = null
      syncUrlQuery()
    }, 320)
  }

  watch(
    fieldEntries.map(([, b]) => b.ref),
    () => {
      writePersistedListRecord(listKey, collectSnapshotRecord())
      scheduleUrlSync()
    },
    { flush: 'post' }
  )

  onMounted(() => {
    void nextTick(() => {
      syncUrlQuery()
    })
  })

  onBeforeUnmount(() => {
    if (urlSyncTimer !== null) {
      clearTimeout(urlSyncTimer)
      urlSyncTimer = null
    }
  })

  const currentListPath = computed(() => {
    const base = options.basePath || route?.path || `/${listKey}`
    const snapshot = collectSnapshotRecord()
    const usp = new URLSearchParams(snapshot)
    const qs = usp.toString()
    return qs ? `${base}?${qs}` : base
  })

  const resetPersistedFilters = (): void => {
    for (const [, binding] of fieldEntries) {
      binding.resetToDefault()
    }
    writePersistedListRecord(listKey, {})
    syncUrlQuery()
  }

  return {
    currentListPath,
    resetPersistedFilters
  }
}
