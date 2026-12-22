import { computed, ref, type Ref } from 'vue'

export function useBulkSelection<T>(
  rows: Ref<T[]>,
  getId: (row: T) => string
) {
  const selectedIds = ref<string[]>([])

  const selectedSet = computed(() => new Set(selectedIds.value))
  const selectedCount = computed(() => selectedIds.value.length)

  const pageIds = computed(() =>
    rows.value.map(getId).filter((id): id is string => Boolean(id))
  )

  const allOnPageSelected = computed(() =>
    pageIds.value.length > 0 && pageIds.value.every(id => selectedSet.value.has(id))
  )

  const someOnPageSelected = computed(() =>
    !allOnPageSelected.value && pageIds.value.some(id => selectedSet.value.has(id))
  )

  function isSelected(id: string): boolean {
    return selectedSet.value.has(id)
  }

  function toggleOne(id: string): void {
    if (!id) return
    if (selectedSet.value.has(id)) {
      selectedIds.value = selectedIds.value.filter(x => x !== id)
    } else {
      selectedIds.value = [...selectedIds.value, id]
    }
  }

  function toggleAllOnPage(): void {
    const idsOnPage = pageIds.value
    if (!idsOnPage.length) return
    if (allOnPageSelected.value) {
      const pageSet = new Set(idsOnPage)
      selectedIds.value = selectedIds.value.filter(id => !pageSet.has(id))
    } else {
      const merged = new Set(selectedIds.value)
      for (const id of idsOnPage) merged.add(id)
      selectedIds.value = Array.from(merged)
    }
  }

  function removeIds(idsToRemove: string[]): void {
    if (!idsToRemove.length) return
    const drop = new Set(idsToRemove)
    selectedIds.value = selectedIds.value.filter(id => !drop.has(id))
  }

  function clearSelection(): void {
    selectedIds.value = []
  }

  return {
    selectedIds,
    selectedCount,
    allOnPageSelected,
    someOnPageSelected,
    isSelected,
    toggleOne,
    toggleAllOnPage,
    removeIds,
    clearSelection
  }
}
