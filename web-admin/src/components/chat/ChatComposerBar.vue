<template>
  <form
    ref="composerWrapRef"
    class="px-3.5 sm:px-4 py-3 border-t border-[var(--nr-border)] bg-white shrink-0"
    @submit.prevent="emit('send', draftText)"
  >
    <div class="relative flex items-center rounded-xl border border-[#CBD5E1] bg-[#F8FAFC] focus-within:bg-white focus-within:border-[#2563EB] focus-within:shadow-[0_0_0_3px_rgba(37,99,235,0.12)] transition-all">
      <input
        ref="chatInputRef"
        :value="draftText"
        class="flex-1 min-w-0 h-10 pl-3.5 pr-2 bg-transparent border-0 outline-none text-[13.5px] text-[#0F172A] placeholder:text-[#94A3B8]"
        data-testid="inp_admin_chat_text"
        :placeholder="bi('Nhập tin nhắn...', 'メッセージを入力...', 'Type a message...')"
        maxlength="500"
        @input="onDraftInput"
      >

      <!-- Fixed Minimalist Right-Side Action Icons -->
      <div class="flex items-center gap-0.5 pr-1.5 shrink-0">
        <ChatQuickPromptPopover
          v-model:open="promptMenuOpen"
          :room-type="roomType"
          @pick="pickQuickPrompt"
        />

        <!-- Hidden Multi-File Input (Excel, Word, PDF, Multiple Images incl. iPhone HEIC/HEIF) -->
        <input
          ref="fileInputRef"
          type="file"
          multiple
          class="hidden"
          data-testid="inp_admin_chat_file"
          accept=".xlsx,.xls,.csv,.docx,.doc,.pdf,.jpg,.jpeg,.png,.webp,.gif,.heic,.heif,image/*,application/pdf"
          @change="onFileChange"
        >
        <button
          type="button"
          data-testid="btn_admin_attach_file"
          class="h-8 px-2 rounded-lg inline-flex items-center justify-center gap-1 border-0 bg-transparent text-[#64748B] hover:bg-[#EFF6FF] hover:text-[#1D4ED8] cursor-pointer transition-colors disabled:opacity-50"
          :disabled="uploadingFile || !hasActiveRoom"
          :title="bi('Gửi nhiều ảnh hoặc file Excel, Word, PDF, HEIC iPhone (Lưu S3 · Tự xóa sau 2 tháng)', '複数の画像・Excel・Word・PDF・HEICを送信（S3保存・2ヶ月自動削除）', 'Send multiple photos or Excel, Word, PDF, iPhone HEIC (S3 · 2-month auto-cleanup)')"
          @click="triggerFilePicker"
        >
          <template v-if="uploadingFile">
            <Loader2 class="w-4 h-4 animate-spin shrink-0 text-[#2563EB]" />
            <span v-if="uploadProgressText" class="text-[10.5px] font-extrabold text-[#2563EB]">{{ uploadProgressText }}</span>
          </template>
          <Paperclip v-else class="w-4 h-4 shrink-0" />
        </button>

        <!-- Compact GPS Location Share Icon -->
        <button
          type="button"
          data-testid="btn_admin_share_gps"
          class="w-8 h-8 rounded-lg inline-flex items-center justify-center border-0 bg-transparent text-[#64748B] hover:bg-[#EFF6FF] hover:text-[#1D4ED8] cursor-pointer transition-colors disabled:opacity-50"
          :disabled="sharingGps"
          :title="bi('Chia sẻ vị trí GPS', '現在地GPSを共有', 'Share GPS Location')"
          @click="insertGpsLocation"
        >
          <Loader2 v-if="sharingGps" class="w-4 h-4 animate-spin shrink-0 text-[#2563EB]" />
          <MapPin v-else class="w-4 h-4 shrink-0" />
        </button>

        <span class="w-px h-5 bg-[#E2E8F0] mx-0.5" />

        <!-- Compact Send Button -->
        <button
          type="submit"
          data-testid="btn_admin_send_chat"
          class="h-8 px-3 rounded-lg border-0 inline-flex items-center justify-center gap-1.5 text-[12.5px] font-bold cursor-pointer transition-colors"
          :class="draftText.trim() ? 'bg-[#2563EB] text-white hover:bg-[#1D4ED8]' : 'bg-[#E2E8F0] text-[#64748B] hover:bg-[#CBD5E1]'"
          :title="bi('Gửi tin nhắn', '送信', 'Send message')"
        >
          <SendHorizontal class="w-3.5 h-3.5 shrink-0" />
          <span class="hidden sm:inline">{{ bi('Gửi', '送信', 'Send') }}</span>
        </button>
      </div>
    </div>
  </form>
</template>

<script setup lang="ts">
import { nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import { Loader2, MapPin, Paperclip, SendHorizontal } from 'lucide-vue-next'
import ChatQuickPromptPopover from '~/components/chat/ChatQuickPromptPopover.vue'
import { useNori } from '~/composables/useNori'
import { resolveBrowserGps } from '~/types/chat'

const props = defineProps<{
  draftText: string
  roomType: string
  hasActiveRoom: boolean
  uploadingFile: boolean
  uploadProgressText: string
  lightboxOpen: boolean
}>()

const emit = defineEmits<{
  'update:draftText': [value: string]
  'send': [text: string]
  'choose-files': [files: File[]]
}>()

const { bi } = useNori()

const promptMenuOpen = ref(false)
const sharingGps = ref(false)
const composerWrapRef = ref<HTMLElement | null>(null)
const chatInputRef = ref<HTMLInputElement | null>(null)
const fileInputRef = ref<HTMLInputElement | null>(null)

function onDraftInput(e: Event): void {
  const target = e.target as HTMLInputElement
  emit('update:draftText', target.value)
}

function triggerFilePicker(): void {
  if (props.uploadingFile || !props.hasActiveRoom) return
  fileInputRef.value?.click()
}

function onFileChange(e: Event): void {
  const input = e.target as HTMLInputElement | null
  const chosenFiles = Array.from(input?.files || []).slice(0, 10)
  if (input) input.value = ''
  if (chosenFiles.length) {
    emit('choose-files', chosenFiles)
  }
}

async function focusChatInputAtEnd(): Promise<void> {
  await nextTick()
  const el = chatInputRef.value
  if (el) {
    el.focus()
    const len = el.value.length
    try {
      el.setSelectionRange(len, len)
    } catch {
      // ignore if unsupported
    }
  }
}

function pickQuickPrompt(phrase: string): void {
  emit('update:draftText', phrase)
  promptMenuOpen.value = false
  void focusChatInputAtEnd()
}

async function insertGpsLocation(): Promise<void> {
  if (sharingGps.value) return
  sharingGps.value = true
  try {
    const { lat, lng } = await resolveBrowserGps()
    const latStr = lat.toFixed(5)
    const lngStr = lng.toFixed(5)
    const url = `https://maps.google.com/?q=${latStr},${lngStr}`
    const prefix = bi(
      `📍 Vị trí GPS chia sẻ (${latStr}, ${lngStr}):`,
      `📍 共有されたGPS現在地 (${latStr}, ${lngStr}):`,
      `📍 Shared GPS Location (${latStr}, ${lngStr}):`
    )
    const snippet = `${prefix} ${url} `
    const nextVal = props.draftText.trim()
      ? `${props.draftText.trim()} ${url} `
      : snippet
    emit('update:draftText', nextVal)
    await focusChatInputAtEnd()
  } finally {
    sharingGps.value = false
  }
}

function handleOutsidePromptClick(e: MouseEvent): void {
  if (!promptMenuOpen.value) return
  if (composerWrapRef.value && !composerWrapRef.value.contains(e.target as Node)) {
    promptMenuOpen.value = false
  }
}

function handlePromptEsc(e: KeyboardEvent): void {
  if (props.lightboxOpen) return
  if (e.key === 'Escape' && promptMenuOpen.value) {
    promptMenuOpen.value = false
  }
}

onMounted(() => {
  if (typeof document !== 'undefined') {
    document.addEventListener('click', handleOutsidePromptClick)
    document.addEventListener('keydown', handlePromptEsc)
  }
})

onBeforeUnmount(() => {
  if (typeof document !== 'undefined') {
    document.removeEventListener('click', handleOutsidePromptClick)
    document.removeEventListener('keydown', handlePromptEsc)
  }
})
</script>
