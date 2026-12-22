<template>
  <div
    class="nr-dispatch-scroll-root"
    :class="{
      'is-locked-height': lockViewportHeight,
      'is-compact-cols': compactCols,
      'is-pan-mode': panMode,
      'is-panning': isPanning
    }"
    data-testid="wrap_dispatch_scroll"
  >
    <!-- Top Sticky Horizontal Navigation & Scrubber Bar (ONLY horizontal scrollbar — bottom scrollbar hidden!) -->
    <div
      v-if="hasHorizontalOverflow || alwaysShowBar"
      data-testid="bar_dispatch_hscroll"
      class="nr-top-hscroll-bar px-3 py-1.5 bg-slate-100/95 border-b border-slate-200 flex items-center gap-2 flex-wrap sm:flex-nowrap text-[11.5px]"
    >
      <!-- Left Quick Pan Buttons -->
      <div class="inline-flex items-center gap-1 shrink-0">
        <button
          type="button"
          data-testid="btn_hscroll_start"
          class="nr-hscroll-btn"
          :disabled="atStart"
          :title="bi('Cuộn về đầu bảng', '左端へ移動', 'Scroll to start')"
          @click="scrollToEdge('start')"
        >
          <ChevronsLeft class="w-3.5 h-3.5" />
        </button>
        <button
          type="button"
          data-testid="btn_hscroll_left"
          class="nr-hscroll-btn !px-2"
          :disabled="atStart"
          :title="bi('Trượt sang trái (Shift + Lăn chuột)', '左へスクロール', 'Pan left')"
          @click="scrollByStep(-1)"
        >
          <ChevronLeft class="w-3.5 h-3.5" />
          <span class="hidden md:inline">{{ bi('Trái', '左', 'Left') }}</span>
        </button>
        <button
          v-if="hasFocusTarget"
          type="button"
          data-testid="btn_hscroll_focus"
          class="nr-hscroll-btn !px-2 !bg-blue-50 !border-blue-200 !text-blue-700 hover:!bg-blue-100"
          :title="bi('Nhảy tới cột ngày/giờ tiêu điểm đang chọn (★)', '選択中の基準日・時間帯（★）へ移動', 'Jump to focused date/hour column (★)')"
          @click="scrollToFocusedColumn(true)"
        >
          <Crosshair class="w-3.5 h-3.5 shrink-0" />
          <span>{{ focusLabel || bi('Cột ★', '基準★', 'Focus ★') }}</span>
        </button>
      </div>

      <!-- Synchronized Always-Visible Top Horizontal Scrubber (click or drag anywhere, 0%..100%) -->
      <div class="flex items-center gap-2 flex-1 min-w-[120px]">
        <input
          type="range"
          min="0"
          :max="Math.max(1, maxScrollLeft)"
          :value="Math.round(scrollLeftVal)"
          :disabled="!hasHorizontalOverflow"
          data-testid="track_top_hscroll"
          class="nr-top-hscroll-range flex-1 disabled:opacity-45 disabled:cursor-not-allowed"
          :aria-label="bi('Thanh trượt ngang nhanh', '上部横スクロールバー', 'Top horizontal scroll bar')"
          @input="onTopRangeInput"
        >
        <span class="text-[10.5px] font-extrabold text-slate-600 tabular-nums w-9 text-right shrink-0">
          {{ scrollPercent }}%
        </span>
      </div>

      <!-- Right Quick Pan & Ergonomic View Mode Toggles -->
      <div class="inline-flex items-center gap-1 shrink-0">
        <button
          type="button"
          data-testid="btn_hscroll_right"
          class="nr-hscroll-btn !px-2"
          :disabled="atEnd"
          :title="bi('Trượt sang phải (Shift + Lăn chuột)', '右へスクロール', 'Pan right')"
          @click="scrollByStep(1)"
        >
          <span class="hidden md:inline">{{ bi('Phải', '右', 'Right') }}</span>
          <ChevronRight class="w-3.5 h-3.5" />
        </button>
        <button
          type="button"
          data-testid="btn_hscroll_end"
          class="nr-hscroll-btn"
          :disabled="atEnd"
          :title="bi('Cuộn tới cuối bảng', '右端へ移動', 'Scroll to end')"
          @click="scrollToEdge('end')"
        >
          <ChevronsRight class="w-3.5 h-3.5" />
        </button>

        <span class="hidden lg:inline-block w-px h-4 bg-slate-300 mx-0.5" />

        <!-- Hand-Pan Mode Toggle (Drag anywhere to pan X & Y) -->
        <button
          type="button"
          data-testid="btn_hscroll_pan_mode"
          class="nr-hscroll-btn !px-2"
          :class="panMode ? '!bg-amber-100 !border-amber-400 !text-amber-900' : ''"
          :title="bi(
            'Bật chế độ Kéo giữ chuột để trượt ngang/dọc toàn bảng (hoặc giữ Alt + kéo / kéo trên thanh tiêu đề cột)',
            'ドラッグスクロールモード切替（見出し行のドラッグや Shift+ホイールでも横スクロール可能）',
            'Toggle Hand-Pan drag scrolling (or drag table header / Shift+Wheel)'
          )"
          @click="panMode = !panMode"
        >
          <Hand class="w-3.5 h-3.5 shrink-0" />
          <span class="hidden xl:inline">{{ bi('Kéo bảng', 'ドラッグ移動', 'Grab Pan') }}</span>
        </button>

        <!-- Compact Column Width Toggle for Wide Matrices -->
        <button
          v-if="allowCompact"
          type="button"
          data-testid="btn_hscroll_compact"
          class="nr-hscroll-btn !px-2"
          :class="compactCols ? '!bg-indigo-100 !border-indigo-300 !text-indigo-900' : ''"
          :title="bi('Thu gọn bề rộng cột để xem được nhiều ngày/giờ hơn trên 1 màn hình', '列幅をコンパクトにして一覧性を高める', 'Compact columns to fit more days/hours on screen')"
          @click="toggleCompactCols"
        >
          <Minimize2 class="w-3.5 h-3.5 shrink-0" />
          <span class="hidden xl:inline">{{ bi('Cột gọn', '狭幅', 'Compact') }}</span>
        </button>

        <!-- Lock Viewport Height Toggle (keeps sticky header + bottom scrollbar always visible!) -->
        <button
          type="button"
          data-testid="btn_hscroll_height_lock"
          class="nr-hscroll-btn !px-2"
          :class="lockViewportHeight ? '!bg-emerald-50 !border-emerald-300 !text-emerald-900' : ''"
          :title="bi(
            'Khóa khung cuộn dọc để cố định dòng tiêu đề trên cùng và luôn hiển thị thanh cuộn ngang mà không cần cuộn xuống cuối trang',
            '縦スクロール枠を固定し、見出し行と横スクロールバーを常に画面内に表示',
            'Lock table viewport height so column headers & horizontal scrollbars stay visible on screen'
          )"
          @click="lockViewportHeight = !lockViewportHeight"
        >
          <Maximize2 v-if="!lockViewportHeight" class="w-3.5 h-3.5 shrink-0" />
          <Rows3 v-else class="w-3.5 h-3.5 shrink-0" />
          <span class="hidden xl:inline">
            {{ lockViewportHeight ? bi('Cố định khung', '枠固定ON', 'Pinned Frame') : bi('Mở rộng dọc', '全高表示', 'Full Height') }}
          </span>
        </button>
      </div>
    </div>

    <!-- Main Scrollable Table Viewport (Sticky Header + Sticky Left/Right Columns + Shift/Alt Wheel + Grab Pan) -->
    <div
      ref="viewportRef"
      class="table-wrap nr-dispatch-scroll-viewport"
      :class="{
        'has-scrolled-left': scrollLeftVal > 2,
        'has-more-right': !atEnd && hasHorizontalOverflow
      }"
      @scroll.passive="onViewportScroll"
      @wheel="onViewportWheel"
      @mousedown.capture="onViewportMouseDownCapture"
    >
      <slot />
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import {
  ChevronLeft,
  ChevronRight,
  ChevronsLeft,
  ChevronsRight,
  Crosshair,
  Hand,
  Maximize2,
  Minimize2,
  Rows3
} from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'

const props = withDefaults(defineProps<{
  allowCompact?: boolean
  alwaysShowBar?: boolean
  defaultCompact?: boolean
  defaultLockHeight?: boolean
  focusLabel?: string
}>(), {
  allowCompact: false,
  alwaysShowBar: false,
  defaultCompact: false,
  defaultLockHeight: true,
  focusLabel: ''
})

const { bi } = useNori()

const viewportRef = ref<HTMLElement | null>(null)

const lockViewportHeight = ref(props.defaultLockHeight)
const compactCols = ref(props.defaultCompact)
const panMode = ref(false)
const isPanning = ref(false)

const maxScrollLeft = ref(0)
const hasHorizontalOverflow = ref(false)
const hasFocusTarget = ref(false)
const scrollLeftVal = ref(0)
const atStart = ref(true)
const atEnd = ref(false)

const scrollPercent = computed(() => {
  if (maxScrollLeft.value <= 0) return 0
  return Math.min(100, Math.max(0, Math.round((scrollLeftVal.value / maxScrollLeft.value) * 100)))
})

let resizeObs: ResizeObserver | null = null
let mutObs: MutationObserver | null = null
let observedTableEl: Element | null = null
let rafId: number | null = null

let panStartX = 0
let panStartY = 0
let panOriginLeft = 0
let panOriginTop = 0

function syncObservedTable(): void {
  const vp = viewportRef.value
  if (!vp || !resizeObs) return
  const tbl = vp.querySelector('table')
  if (tbl !== observedTableEl) {
    if (observedTableEl) resizeObs.unobserve(observedTableEl)
    observedTableEl = tbl
    if (tbl) resizeObs.observe(tbl)
  }
}

function measureMetrics(): void {
  const vp = viewportRef.value
  if (!vp) return
  syncObservedTable()
  const sw = vp.scrollWidth
  const cw = vp.clientWidth
  const sl = vp.scrollLeft
  const maxLeft = Math.max(0, sw - cw)
  maxScrollLeft.value = maxLeft
  hasHorizontalOverflow.value = maxLeft > 4
  scrollLeftVal.value = sl
  atStart.value = sl <= 2 || !hasHorizontalOverflow.value
  atEnd.value = sl >= maxLeft - 3 || !hasHorizontalOverflow.value
  hasFocusTarget.value = Boolean(vp.querySelector('[data-scroll-focus="true"]'))
}

function scheduleMeasure(): void {
  measureMetrics()
  if (typeof window !== 'undefined' && typeof window.requestAnimationFrame === 'function') {
    if (rafId !== null) window.cancelAnimationFrame(rafId)
    rafId = window.requestAnimationFrame(() => {
      rafId = null
      measureMetrics()
    })
  }
}

function onViewportScroll(): void {
  const vp = viewportRef.value
  if (!vp) return
  const maxLeft = Math.max(0, vp.scrollWidth - vp.clientWidth)
  maxScrollLeft.value = maxLeft
  scrollLeftVal.value = vp.scrollLeft
  atStart.value = vp.scrollLeft <= 2
  atEnd.value = vp.scrollLeft >= maxLeft - 3
}

function onTopRangeInput(e: Event): void {
  const vp = viewportRef.value
  if (!vp) return
  const nextLeft = Number((e.target as HTMLInputElement).value) || 0
  vp.scrollLeft = nextLeft
  scrollLeftVal.value = nextLeft
}

function scrollByStep(dir: -1 | 1): void {
  const vp = viewportRef.value
  if (!vp) return
  const step = Math.max(280, Math.round(vp.clientWidth * 0.52))
  vp.scrollBy({ left: dir * step, behavior: 'smooth' })
}

function scrollToEdge(edge: 'start' | 'end'): void {
  const vp = viewportRef.value
  if (!vp) return
  vp.scrollTo({
    left: edge === 'start' ? 0 : vp.scrollWidth,
    behavior: 'smooth'
  })
}

function scrollToFocusedColumn(smooth = true): void {
  const vp = viewportRef.value
  if (!vp) return
  const target = vp.querySelector<HTMLElement>('[data-scroll-focus="true"]')
  if (!target) return
  const stickyFirst = vp.querySelector<HTMLElement>('thead th:first-child')
  const stickyOffset = stickyFirst ? stickyFirst.offsetWidth : 220
  const desiredLeft = Math.max(0, target.offsetLeft - stickyOffset - 36)
  vp.scrollTo({
    left: desiredLeft,
    behavior: smooth ? 'smooth' : 'auto'
  })
}

function toggleCompactCols(): void {
  compactCols.value = !compactCols.value
  void nextTick(() => measureMetrics())
}

function onViewportWheel(e: WheelEvent): void {
  const vp = viewportRef.value
  if (!vp || !hasHorizontalOverflow.value) return
  const horizDelta = Math.abs(e.deltaX) > Math.abs(e.deltaY)
    ? e.deltaX
    : ((e.shiftKey || e.altKey) ? e.deltaY : 0)
  if (horizDelta !== 0) {
    e.preventDefault()
    vp.scrollLeft += horizDelta
    onViewportScroll()
  }
}

function onViewportMouseDownCapture(e: MouseEvent): void {
  const vp = viewportRef.value
  if (!vp) return
  const target = e.target as HTMLElement | null
  if (!target) return
  const isInteractive = Boolean(target.closest('button, a, input, select, textarea'))
  if (isInteractive && !panMode.value) return

  const onTableHeader = Boolean(target.closest('thead')) && e.button === 0
  const shouldPan = (panMode.value && e.button === 0)
    || e.button === 1
    || (e.altKey && e.button === 0)
    || onTableHeader

  if (!shouldPan) return

  e.preventDefault()
  e.stopPropagation()
  isPanning.value = true
  panStartX = e.clientX
  panStartY = e.clientY
  panOriginLeft = vp.scrollLeft
  panOriginTop = vp.scrollTop
}

function onWindowMouseMove(e: MouseEvent): void {
  if (!isPanning.value || !viewportRef.value) return
  const dx = e.clientX - panStartX
  const dy = e.clientY - panStartY
  viewportRef.value.scrollLeft = panOriginLeft - dx
  if (lockViewportHeight.value) {
    viewportRef.value.scrollTop = panOriginTop - dy
  }
  onViewportScroll()
}

function onWindowMouseUp(): void {
  if (isPanning.value) {
    isPanning.value = false
  }
}

onMounted(() => {
  void nextTick(() => {
    scheduleMeasure()
  })
  if (typeof window !== 'undefined') {
    window.addEventListener('mousemove', onWindowMouseMove, { passive: true })
    window.addEventListener('mouseup', onWindowMouseUp)
    window.addEventListener('resize', scheduleMeasure)

    if (typeof ResizeObserver !== 'undefined' && viewportRef.value) {
      resizeObs = new ResizeObserver(() => scheduleMeasure())
      resizeObs.observe(viewportRef.value)
      syncObservedTable()
    }

    if (typeof MutationObserver !== 'undefined' && viewportRef.value) {
      mutObs = new MutationObserver(() => {
        scheduleMeasure()
      })
      mutObs.observe(viewportRef.value, { childList: true, subtree: true })
    }
  }
})

onBeforeUnmount(() => {
  if (typeof window !== 'undefined' && rafId !== null) {
    window.cancelAnimationFrame(rafId)
    rafId = null
  }
  resizeObs?.disconnect()
  mutObs?.disconnect()
  observedTableEl = null
  if (typeof window !== 'undefined') {
    window.removeEventListener('mousemove', onWindowMouseMove)
    window.removeEventListener('mouseup', onWindowMouseUp)
    window.removeEventListener('resize', scheduleMeasure)
  }
})
</script>
