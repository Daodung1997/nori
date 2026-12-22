<template>
  <Teleport to="body">
    <div
      v-if="curItem"
      data-testid="dlg_admin_chat_lightbox"
      class="fixed inset-0 z-[1200] bg-slate-950/92 backdrop-blur-xs flex flex-col select-none"
      @click.self="emit('close')"
    >
      <!-- Lightbox Top Bar -->
      <div class="flex items-center justify-between gap-3 px-4 py-3 bg-gradient-to-b from-black/80 to-transparent text-white shrink-0">
        <div class="flex items-center gap-2.5 min-w-0">
          <span
            v-if="images.length > 1"
            class="px-2.5 py-1 rounded-full bg-white/15 text-[11.5px] font-extrabold shrink-0"
          >
            {{ curIndex + 1 }} / {{ images.length }}
          </span>
          <div class="min-w-0">
            <div class="text-[13.5px] font-bold truncate">{{ curItem.fileName }}</div>
            <div class="text-[11px] text-white/70">
              {{ formatFileSize(curItem.sizeBytes) }}<template v-if="curItem.isHeic"> · iPhone HEIC</template> · S3
            </div>
          </div>
        </div>

        <div class="flex items-center gap-1.5 shrink-0">
          <button
            type="button"
            class="w-9 h-9 rounded-lg bg-white/15 hover:bg-white/25 text-white border-0 inline-flex items-center justify-center cursor-pointer transition-colors disabled:opacity-40"
            :disabled="zoomStep === 0"
            :title="bi('Thu nhỏ', '縮小', 'Zoom out')"
            @click="stepZoom(-1)"
          >
            <ZoomOut class="w-4 h-4" />
          </button>
          <button
            type="button"
            class="w-9 h-9 rounded-lg bg-white/15 hover:bg-white/25 text-white border-0 inline-flex items-center justify-center cursor-pointer transition-colors disabled:opacity-40"
            :disabled="zoomStep === 3"
            :title="bi('Phóng to', '拡大', 'Zoom in')"
            @click="stepZoom(1)"
          >
            <ZoomIn class="w-4 h-4" />
          </button>
          <a
            :href="curItem.downloadUrl"
            :download="curItem.fileName"
            data-testid="btn_admin_lightbox_download"
            class="h-9 px-3 rounded-lg bg-blue-600 hover:bg-blue-500 !text-white !no-underline text-[12.5px] font-bold inline-flex items-center gap-1.5 transition-colors"
          >
            <Download class="w-4 h-4" />
            <span>{{ bi('Tải về', '保存', 'Download') }}</span>
          </a>
          <button
            type="button"
            data-testid="btn_admin_lightbox_close"
            class="w-9 h-9 rounded-lg bg-white/15 hover:bg-rose-600 text-white border-0 inline-flex items-center justify-center cursor-pointer transition-colors"
            :title="bi('Đóng (Esc)', '閉じる (Esc)', 'Close (Esc)')"
            @click="emit('close')"
          >
            <X class="w-5 h-5" />
          </button>
        </div>
      </div>

      <!-- Lightbox Main Image Canvas -->
      <div
        class="relative flex-1 min-h-0 flex items-center justify-center overflow-auto p-4"
        @click.self="emit('close')"
      >
        <button
          v-if="images.length > 1 && curIndex > 0"
          type="button"
          data-testid="btn_admin_lightbox_prev"
          class="absolute left-4 z-10 w-11 h-11 rounded-full bg-black/60 hover:bg-black/80 text-white border border-white/20 inline-flex items-center justify-center cursor-pointer transition-colors"
          @click.stop="emit('navigate', -1)"
        >
          <ChevronLeft class="w-6 h-6" />
        </button>

        <img
          :src="curItem.previewUrl"
          :alt="curItem.fileName"
          class="max-w-full max-h-full object-contain rounded-lg shadow-2xl transition-transform duration-200"
          :class="[
            scaleClass,
            zoomStep < 3 ? 'cursor-zoom-in' : 'cursor-zoom-out'
          ]"
          @dblclick="toggleDoubleClickZoom"
        >

        <button
          v-if="images.length > 1 && curIndex < images.length - 1"
          type="button"
          data-testid="btn_admin_lightbox_next"
          class="absolute right-4 z-10 w-11 h-11 rounded-full bg-black/60 hover:bg-black/80 text-white border border-white/20 inline-flex items-center justify-center cursor-pointer transition-colors"
          @click.stop="emit('navigate', 1)"
        >
          <ChevronRight class="w-6 h-6" />
        </button>
      </div>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { ChevronLeft, ChevronRight, Download, X, ZoomIn, ZoomOut } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import { formatFileSize, type AdminLightboxImageItem } from '~/types/chat'

const props = defineProps<{
  images: AdminLightboxImageItem[]
  activeId: string | null
}>()

const emit = defineEmits<{
  'close': []
  'navigate': [delta: -1 | 1]
}>()

const { bi } = useNori()
const zoomStep = ref<0 | 1 | 2 | 3>(0)

watch(
  () => props.activeId,
  () => {
    zoomStep.value = 0
  }
)

const curIndex = computed<number>(() => {
  if (!props.activeId) return -1
  return props.images.findIndex(item => item.id === props.activeId)
})

const curItem = computed<AdminLightboxImageItem | null>(() => {
  const idx = curIndex.value
  return idx >= 0 ? (props.images[idx] || null) : null
})

const scaleClass = computed<string>(() => {
  switch (zoomStep.value) {
    case 1: return 'scale-125'
    case 2: return 'scale-150'
    case 3: return 'scale-200'
    default: return 'scale-100'
  }
})

function stepZoom(delta: -1 | 1): void {
  zoomStep.value = Math.max(0, Math.min(3, zoomStep.value + delta)) as 0 | 1 | 2 | 3
}

function toggleDoubleClickZoom(): void {
  zoomStep.value = zoomStep.value > 0 ? 0 : 2
}
</script>
