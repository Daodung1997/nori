<template>
  <main class="nr-page !pt-3.5 !pb-3.5 sm:!pt-4 sm:!pb-4 flex flex-col h-[calc(100dvh-54px)] min-h-[520px]">
    <div class="page-head !mb-3 shrink-0">
      <div class="flex items-center gap-2.5 flex-wrap">
        <h1 data-testid="lbl_admin_chat_title">
          {{ bi(`💬 Trung tâm Tin nhắn (${roomsTotal})`, `💬 メッセージセンター (${roomsTotal})`, `💬 Message Center (${roomsTotal})`) }}
        </h1>
        <span class="badge teal text-[11px]">
          🌐 {{ bi('Tự động dịch 3 ngôn ngữ VI ⇄ JA ⇄ EN', '3言語自動翻訳 VI ⇄ JA ⇄ EN', '3-Way Auto-Translation VI ⇄ JA ⇄ EN') }}
        </span>
      </div>
    </div>

    <div class="flex-1 min-h-0 grid grid-cols-1 lg:grid-cols-[360px_1fr] xl:grid-cols-[400px_1fr] gap-3.5">
      <!-- Left Column: Room List -->
      <ChatRoomSidebar
        v-model:search-kw="searchKw"
        :rooms="rooms"
        :active-room-id="activeRoom?.id || ''"
        :cur-filter="curFilter"
        :mobile-show-thread="mobileShowThread"
        :search-input-events="searchInputEvents"
        @set-filter="setFilter"
        @select-room="selectRoom"
      />

      <!-- Right Column: Active Conversation -->
      <div
        class="card h-full min-h-0 flex-col overflow-hidden"
        :class="mobileShowThread ? 'flex' : 'hidden lg:flex'"
      >
        <div class="px-3.5 sm:px-4 py-2.5 border-b border-[var(--nr-border)] flex items-center justify-between gap-2 flex-wrap bg-[#F8FAFC] shrink-0">
          <div class="flex items-center gap-2 min-w-0 flex-1">
            <button
              type="button"
              class="btn btn-sm lg:!hidden shrink-0"
              data-testid="btn_chat_back_rooms"
              @click="mobileShowThread = false"
            >
              ← {{ bi('Phòng chat', '一覧', 'Rooms') }}
            </button>
            <div v-if="activeRoom" class="min-w-0" data-testid="lbl_admin_chat_head">
              <div class="flex items-center gap-2 flex-wrap">
                <span v-if="normRoomType(activeRoom.room_type) === 'trip_group'" class="badge info">👥 {{ bi('Lái xe · Admin · KH (3 bên)', '運転手・管理者・顧客 (3者)', 'Driver · Admin · Customer (3-Party)') }}</span>
                <span v-else-if="normRoomType(activeRoom.room_type) === 'cus_admin'" class="badge !bg-[#EEF2FF] !text-[#3730A3]">👤 {{ bi('Admin · Khách hàng (1-1)', '管理者・顧客 (1-1)', 'Admin · Customer (1-1)') }}</span>
                <span v-else class="badge teal">🚘 {{ bi('Admin · Lái xe (1-1)', '管理者・運転手 (1-1)', 'Admin · Driver (1-1)') }}</span>
                <b class="text-[14px] sm:text-[15px] truncate">{{ tri(activeRoom, 'title') || activeRoom.perspective_title }}</b>
              </div>
              <div class="muted text-xs mt-0.5 truncate">{{ tri(activeRoom, 'sub') }}</div>
            </div>
          </div>
          <div class="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              class="btn btn-sm"
              data-testid="btn_chat_toggle_sound"
              :title="bi('Bật / Tắt âm thanh tin nhắn & thông báo', '通知音のオン/オフ', 'Toggle chat & alert sound')"
              @click="toggleNoriAlertSound()"
            >
              <span>{{ soundEnabledRef ? '🔊' : '🔇' }}</span>
              <span class="hidden sm:inline">{{ soundEnabledRef ? bi('Âm báo: Bật', '通知音: ON', 'Sound: ON') : bi('Âm báo: Tắt', '通知音: OFF', 'Sound: OFF') }}</span>
            </button>
            <NuxtLink class="btn btn-sm shrink-0" to="/dispatch" :title="bi('Mở Lịch điều phối', '配車表を開く', 'Dispatch Board')">
              <span>📅</span>
              <span class="hidden sm:inline">{{ bi('Mở Lịch điều phối', '配車表を開く', 'Dispatch Board') }}</span>
            </NuxtLink>
          </div>
        </div>

        <div
          ref="msgListRef"
          class="chat-list flex-1 min-h-0 overflow-y-auto !p-3.5 sm:!p-5 bg-[#F8FAFC]/55"
          data-testid="lst_admin_chat_msgs"
        >
          <div
            v-if="!activeMessages.length"
            class="m-auto text-center py-10 px-4 max-w-[380px] text-[#64748B]"
          >
            <div class="text-3xl mb-2">💬</div>
            <div class="font-bold text-[13.5px] text-[#334155] mb-1">
              {{ bi('Chưa có tin nhắn trong hội thoại này', 'このルームにはまだメッセージがありません', 'No messages in this conversation yet') }}
            </div>
            <div class="text-[12px] leading-relaxed">
              {{ bi(
                'Nhập tin nhắn hoặc chọn câu nhắc thường dùng bên dưới để bắt đầu trao đổi trực tiếp (tự động dịch VI ⇄ JA ⇄ EN).',
                '下の入力欄または定型文からメッセージを送信するとリアルタイムで自動翻訳されます。',
                'Type a message or pick a quick prompt below to start chatting with instant translation.'
              ) }}
            </div>
          </div>

          <ChatMessageBubble
            v-for="m in activeMessages"
            :key="m.id"
            :message="m"
            :active-room="activeRoom"
            :display-text="displayBubbleText(m)"
            :orig-lang="effectiveOrigLang(m)"
            :is-preview-failed="Boolean(m.attachment && failedPreviewIds.has(m.attachment.id))"
            @open-lightbox="openImageLightbox"
            @preview-error="onImgPreviewError"
          />
        </div>

        <!-- Minimalist Unified Composer (Slack / Intercom / Messenger style) -->
        <ChatComposerBar
          v-model:draft-text="draftText"
          :room-type="activeRoom?.room_type || 'trip_group'"
          :has-active-room="Boolean(activeRoom)"
          :uploading-file="uploadingFile"
          :upload-progress-text="uploadProgressText"
          :lightbox-open="Boolean(lightboxAttId)"
          @send="sendMsg"
          @choose-files="onChatFilesChosen"
        />
      </div>
    </div>

    <!-- In-App Fullscreen Photo Gallery Lightbox (Zalo / Messenger style) -->
    <ChatImageLightboxModal
      :images="roomLightboxImages"
      :active-id="lightboxAttId"
      @close="closeImageLightbox"
      @navigate="navigateLightbox"
    />
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import ChatComposerBar from '~/components/chat/ChatComposerBar.vue'
import ChatImageLightboxModal from '~/components/chat/ChatImageLightboxModal.vue'
import ChatMessageBubble from '~/components/chat/ChatMessageBubble.vue'
import ChatRoomSidebar from '~/components/chat/ChatRoomSidebar.vue'
import type { ChatRoomType } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { useSmartFilterSearch } from '~/composables/useSmartFilterSearch'
import { apiRequest, buildQuery, markLocalSyncActivity, wsConnectedRef } from '~/lib/noriApi'
import { soundEnabledRef, toggleNoriAlertSound } from '~/lib/noriSound'
import {
  detectChatSourceLang,
  fetchLiveChatTranslation,
  isPlaceholderTranslation,
  stripPlaceholderTranslation,
  type ChatLangCode
} from '~/lib/chatTranslation'
import {
  buildAttachmentDownloadUrl,
  buildAttachmentUrl,
  formatNowVnHhMm,
  isAdminMsg,
  normRoomType,
  readFileAsBase64,
  sortChatMessages,
  type AdminLightboxImageItem,
  type ChatAttachmentDto,
  type ChatMessageDto,
  type ChatRoomDto
} from '~/types/chat'

const route = useRoute()
const { lang, bi, tri, toast } = useNori()

const rooms = ref<ChatRoomDto[]>([])
const roomsTotal = ref(0)
const activeMessages = ref<ChatMessageDto[]>([])

const curFilter = ref<'all' | ChatRoomType>('all')
const searchKw = ref('')
const curRoomId = ref('')
const draftText = ref('')
const uploadingFile = ref(false)
const uploadProgressText = ref('')
const failedPreviewIds = ref<Set<string>>(new Set())
const lightboxAttId = ref<string | null>(null)
const mobileShowThread = ref(false)
const msgListRef = ref<HTMLElement | null>(null)

let chatPollTimer: ReturnType<typeof setInterval> | null = null
const {
  searchInputEvents,
  triggerFilterReload,
  nextAbortSignal
} = useSmartFilterSearch({
  searchKw,
  onCommit: ({ signal }) => loadRooms(true, false, signal)
})
const recentSentCache = new Map<string, { msg: ChatMessageDto, expiresAt: number }>()
const liveTranslations = ref<Record<string, string>>({})
const attemptedLiveKeys = new Set<string>()

const activeRoom = computed<ChatRoomDto | null>(() =>
  rooms.value.find(r => r.id === curRoomId.value) || rooms.value[0] || null
)

const roomLightboxImages = computed<AdminLightboxImageItem[]>(() => {
  const list: AdminLightboxImageItem[] = []
  for (const m of activeMessages.value) {
    const att = m.attachment
    if (!att || att.is_expired_deleted || att.category !== 'IMAGE') continue
    if (failedPreviewIds.value.has(att.id)) continue
    if (!att.preview_path && att.is_heic) continue
    list.push({
      id: att.id,
      fileName: att.file_name,
      sizeBytes: att.size_bytes,
      isHeic: att.is_heic,
      previewUrl: buildAttachmentUrl(att.preview_path || att.download_path),
      downloadUrl: buildAttachmentDownloadUrl(att.download_path)
    })
  }
  return list
})

const curLightboxIndex = computed<number>(() => {
  if (!lightboxAttId.value) return -1
  return roomLightboxImages.value.findIndex(item => item.id === lightboxAttId.value)
})

function openImageLightbox(attId: string): void {
  lightboxAttId.value = attId
}

function closeImageLightbox(): void {
  lightboxAttId.value = null
}

function navigateLightbox(delta: -1 | 1): void {
  const nextIdx = curLightboxIndex.value + delta
  const target = roomLightboxImages.value[nextIdx]
  if (target) {
    lightboxAttId.value = target.id
  }
}

function onImgPreviewError(attId: string): void {
  const next = new Set(failedPreviewIds.value)
  next.add(attId)
  failedPreviewIds.value = next
}

async function onChatFilesChosen(chosenFiles: File[]): Promise<void> {
  const room = activeRoom.value
  if (!chosenFiles.length || !room) return

  const validFiles: File[] = []
  for (const f of chosenFiles) {
    if (f.size > 25 * 1024 * 1024) {
      toast(
        bi(`Tệp "${f.name}" vượt quá 25 MB.`, `「${f.name}」が25MBを超えています。`, `File "${f.name}" exceeds 25 MB limit.`),
        'Error'
      )
      continue
    }
    validFiles.push(f)
  }
  if (!validFiles.length) return

  uploadingFile.value = true
  uploadProgressText.value = validFiles.length > 1 ? `1/${validFiles.length}` : ''
  const initialCaption = draftText.value.trim()
  let captionConsumed = false

  try {
    for (let i = 0; i < validFiles.length; i++) {
      const file = validFiles[i]!
      if (validFiles.length > 1) {
        uploadProgressText.value = `${i + 1}/${validFiles.length}`
      }
      const b64 = await readFileAsBase64(file)
      markLocalSyncActivity()
      const itemCaption = !captionConsumed && initialCaption ? initialCaption : ''
      const { status, envelope } = await apiRequest<ChatMessageDto>(
        `/chat/rooms/${encodeURIComponent(room.id)}/attachments`,
        {
          method: 'POST',
          body: {
            file_name: file.name,
            content_type: file.type || undefined,
            data_base64: b64,
            caption: itemCaption || undefined,
            orig_lang: itemCaption ? detectChatSourceLang(itemCaption, lang.value) : lang.value
          }
        }
      )
      if (status === 200 && envelope.ok && envelope.data) {
        if (itemCaption && !captionConsumed) {
          captionConsumed = true
          draftText.value = ''
        }
        recentSentCache.set(envelope.data.id, {
          msg: envelope.data,
          expiresAt: Date.now() + 15000
        })
        if (!activeMessages.value.some(m => m.id === envelope.data!.id)) {
          activeMessages.value = sortChatMessages([...activeMessages.value, envelope.data])
        }
        await scrollToBottom()
        applyRoomLastMessageInMemory(room.id, {
          origText: envelope.data.orig_text,
          translations: envelope.data.translations,
          timeLabel: envelope.data.time || formatNowVnHhMm(envelope.data.created_at),
          senderRole: 'ADMIN',
          isActiveRoom: true
        })
      } else {
        toast(
          envelope.detail || bi('Chỉ hỗ trợ Excel, Word, PDF và Ảnh (bao gồm HEIC).', 'Excel・Word・PDF・画像(HEIC)のみ対応しています。', 'Only Excel, Word, PDF, and Images (incl. HEIC) are supported.'),
          'Error'
        )
      }
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    uploadingFile.value = false
    uploadProgressText.value = ''
  }
}

function handleLightboxKeydown(e: KeyboardEvent): void {
  if (!lightboxAttId.value) return
  if (e.key === 'Escape') {
    closeImageLightbox()
  } else if (e.key === 'ArrowLeft') {
    navigateLightbox(-1)
  } else if (e.key === 'ArrowRight') {
    navigateLightbox(1)
  }
}

function effectiveOrigLang(m: ChatMessageDto): ChatLangCode {
  return detectChatSourceLang(m.orig_text, m.orig_lang)
}

function ensureLiveMessageTranslation(m: ChatMessageDto, targetLang: ChatLangCode): void {
  const srcLang = effectiveOrigLang(m)
  if (srcLang === targetLang) return
  const cacheKey = `${m.id}:${targetLang}`
  if (liveTranslations.value[cacheKey] || attemptedLiveKeys.has(cacheKey)) return
  attemptedLiveKeys.add(cacheKey)
  void fetchLiveChatTranslation(m.orig_text, srcLang, targetLang).then((translated) => {
    if (translated && translated !== stripPlaceholderTranslation(m.orig_text)) {
      liveTranslations.value = {
        ...liveTranslations.value,
        [cacheKey]: translated
      }
    }
  })
}

function displayBubbleText(m: ChatMessageDto): string {
  if (isAdminMsg(m)) return stripPlaceholderTranslation(m.orig_text) || m.orig_text
  const targetLang: ChatLangCode = lang.value === 'ja' ? 'ja' : lang.value === 'en' ? 'en' : 'vi'
  const srcLang = effectiveOrigLang(m)
  if (srcLang === targetLang) {
    return stripPlaceholderTranslation(m.orig_text) || m.orig_text
  }

  const liveHit = liveTranslations.value[`${m.id}:${targetLang}`]
  if (liveHit) return liveHit

  const serverCandidate = m.translations?.[targetLang] || m.display_text || ''
  if (
    serverCandidate
    && !isPlaceholderTranslation(serverCandidate)
    && serverCandidate.trim() !== m.orig_text.trim()
  ) {
    return serverCandidate
  }

  ensureLiveMessageTranslation(m, targetLang)
  return stripPlaceholderTranslation(serverCandidate) || m.orig_text
}

async function scrollToBottom(): Promise<void> {
  await nextTick()
  if (msgListRef.value) {
    msgListRef.value.scrollTop = msgListRef.value.scrollHeight
  }
}

async function loadRoomMessages(roomId: string, forceScroll = false, silent = false): Promise<void> {
  if (!roomId) {
    activeMessages.value = []
    return
  }
  const prevLastId = activeMessages.value[activeMessages.value.length - 1]?.id || ''
  const prevLen = activeMessages.value.length
  try {
    const qs = buildQuery({ lang: lang.value, limit: 80 })
    const { status, envelope } = await apiRequest<ChatMessageDto[]>(
      `/chat/rooms/${encodeURIComponent(roomId)}/messages${qs}`,
      { silent }
    )
    if (status === 200 && envelope.ok && envelope.data) {
      if (activeRoom.value && activeRoom.value.id !== roomId) return
      const nowMs = Date.now()
      const merged = [...envelope.data]
      for (const [mid, entry] of recentSentCache.entries()) {
        if (entry.expiresAt < nowMs) {
          recentSentCache.delete(mid)
          continue
        }
        if (entry.msg.room_id === roomId && !merged.some(m => m.id === mid)) {
          merged.push(entry.msg)
        }
      }
      const sorted = sortChatMessages(merged)
      activeMessages.value = sorted
      const nextLastId = sorted[sorted.length - 1]?.id || ''
      if (forceScroll || nextLastId !== prevLastId || sorted.length !== prevLen) {
        await scrollToBottom()
      }
    }
  } catch {
    // handled by apiRequest
  }
}

function applyRoomLastMessageInMemory(
  roomId: string,
  payload: {
    origText: string
    translations?: Record<string, string>
    timeLabel: string
    senderRole: string
    isActiveRoom: boolean
  }
): boolean {
  const idx = rooms.value.findIndex(r => r.id === roomId)
  if (idx < 0 || !rooms.value[idx]) return false
  const existing = rooms.value[idx]
  const tr = payload.translations || {}
  const nextUnread = payload.isActiveRoom
    ? 0
    : payload.senderRole === 'ADMIN'
      ? (existing.unread_count || 0)
      : (existing.unread_count || 0) + 1
  const updated: ChatRoomDto = {
    ...existing,
    last_message_vi: tr.vi || payload.origText || existing.last_message_vi,
    last_message_ja: tr.ja || payload.origText || existing.last_message_ja,
    last_message_en: tr.en || payload.origText || existing.last_message_en,
    last_message_time: payload.timeLabel || existing.last_message_time,
    unread_count: nextUnread
  }
  const rest = rooms.value.filter((_, i) => i !== idx)
  rooms.value = [updated, ...rest]
  return true
}

async function loadRooms(reloadActiveMsgs = true, silent = false, signal?: AbortSignal): Promise<void> {
  try {
    const activeSignal = signal ?? nextAbortSignal()
    const qs = buildQuery({
      room_type: curFilter.value,
      q: searchKw.value.trim(),
      page: 1,
      per_page: 60
    })
    const { status, envelope } = await apiRequest<{
      items: ChatRoomDto[]
      total: number
    }>(`/chat/rooms${qs}`, { silent, signal: activeSignal })
    if (status === 200 && envelope.ok && envelope.data) {
      rooms.value = envelope.data.items
      roomsTotal.value = envelope.data.total
      const qRoom = String(route.query.room_id || '').trim()
      const qBooking = String(route.query.booking_id || '').trim()
      if (!curRoomId.value && (qRoom || qBooking)) {
        const hit = rooms.value.find(
          r => (qRoom && r.id === qRoom) || (qBooking && r.booking_id === qBooking)
        )
        if (hit) curRoomId.value = hit.id
      }
      if (!rooms.value.some(r => r.id === curRoomId.value)) {
        curRoomId.value = rooms.value[0]?.id || ''
      }
      if (curRoomId.value) {
        const activeIdx = rooms.value.findIndex(r => r.id === curRoomId.value)
        if (activeIdx >= 0 && rooms.value[activeIdx]) {
          rooms.value[activeIdx] = { ...rooms.value[activeIdx], unread_count: 0 }
        }
      }
      if (reloadActiveMsgs && curRoomId.value) {
        await loadRoomMessages(curRoomId.value, true, silent)
      }
    }
  } catch {
    // handled by apiRequest
  }
}

function setFilter(f: 'all' | ChatRoomType): void {
  curFilter.value = f
  triggerFilterReload()
}

function selectRoom(roomId: string): void {
  curRoomId.value = roomId
  mobileShowThread.value = true
  const idx = rooms.value.findIndex(r => r.id === roomId)
  if (idx >= 0 && rooms.value[idx]) {
    rooms.value[idx] = { ...rooms.value[idx], unread_count: 0 }
  }
  void loadRoomMessages(roomId, true)
}

watch(lang, () => {
  if (activeRoom.value) {
    void loadRoomMessages(activeRoom.value.id, false)
  }
})

onMounted(() => {
  if (typeof document !== 'undefined') {
    document.addEventListener('keydown', handleLightboxKeydown)
  }
  void loadRooms(true)
  chatPollTimer = setInterval(() => {
    if (
      !wsConnectedRef.value
      && typeof document !== 'undefined'
      && document.visibilityState === 'visible'
    ) {
      void loadRooms(false, true)
      if (activeRoom.value) {
        void loadRoomMessages(activeRoom.value.id, false, true)
      }
    }
  }, 30000)
})

onBeforeUnmount(() => {
  if (typeof document !== 'undefined') {
    document.removeEventListener('keydown', handleLightboxKeydown)
  }
  if (chatPollTimer) clearInterval(chatPollTimer)
})

onNoriRealtime(['chat', 'bookings'], (evt) => {
  if (evt.event === 'ChatRoomRead' && evt.room_id) {
    const rRole = (evt.reader_role || '').toUpperCase()
    if (rRole === 'ADMIN') {
      const idx = rooms.value.findIndex(r => r.id === evt.room_id)
      if (idx >= 0 && rooms.value[idx] && (rooms.value[idx].unread_count || 0) > 0) {
        rooms.value[idx] = { ...rooms.value[idx], unread_count: 0 }
      }
    }
    if (activeRoom.value && evt.room_id === activeRoom.value.id) {
      const rTime = evt.read_time_vn || formatNowVnHhMm(evt.read_at)
      activeMessages.value = activeMessages.value.map((m) => {
        if (rRole === 'CUS' && m.sender_role !== 'CUS' && !m.read_by_cus_time) {
          return { ...m, read_by_cus_at: evt.read_at || null, read_by_cus_time: rTime }
        }
        if (rRole === 'DRV' && m.sender_role !== 'DRV' && !m.read_by_drv_time) {
          return { ...m, read_by_drv_at: evt.read_at || null, read_by_drv_time: rTime }
        }
        if (rRole === 'ADMIN' && m.sender_role !== 'ADMIN' && !m.read_by_admin_time) {
          return { ...m, read_by_admin_at: evt.read_at || null, read_by_admin_time: rTime }
        }
        return m
      })
    }
    return
  }
  if (evt.event === 'ChatMessage' && evt.message_id && evt.room_id) {
    const nowTime = formatNowVnHhMm(evt.created_at)
    const trMap = evt.translations || {}
    const origText = String(evt.orig_text || '')
    const origLang = String(evt.orig_lang || 'vi')
    const sRole = String(evt.sender_role || 'CUS')
    const isForActive = Boolean(activeRoom.value && evt.room_id === activeRoom.value.id)

    if (isForActive) {
      if (!activeMessages.value.some(m => m.id === evt.message_id)) {
        const isOwn = sRole === 'ADMIN'
        const incoming: ChatMessageDto = {
          id: evt.message_id,
          room_id: evt.room_id,
          sender_role: sRole,
          sender_name: String(evt.sender_name || ''),
          is_own_message: isOwn,
          orig_lang: origLang,
          orig_text: origText,
          display_text: isOwn ? origText : (trMap[lang.value] || origText),
          translations: trMap,
          attachment: (evt.attachment as unknown as ChatAttachmentDto | null) || null,
          time: nowTime,
          created_at: evt.created_at,
          read_by_admin_time: nowTime,
          read_by_cus_time: sRole === 'CUS' ? nowTime : null,
          read_by_drv_time: sRole === 'DRV' ? nowTime : null
        }
        activeMessages.value = sortChatMessages([...activeMessages.value, incoming])
        void scrollToBottom()
      }
      if (sRole !== 'ADMIN') {
        void apiRequest(`/chat/rooms/${encodeURIComponent(evt.room_id)}/read`, {
          method: 'POST',
          silent: true
        }).catch(() => {})
      }
    }

    const updatedInMem = applyRoomLastMessageInMemory(evt.room_id, {
      origText,
      translations: trMap,
      timeLabel: nowTime,
      senderRole: sRole,
      isActiveRoom: isForActive
    })
    if (!updatedInMem) {
      void loadRooms(false, true)
    }
    return
  }
  void loadRooms(false, true)
  if (activeRoom.value && (evt.event === 'WsReconnected' || !evt.room_id || evt.room_id === activeRoom.value.id)) {
    void loadRoomMessages(activeRoom.value.id, false, true)
  }
})

async function sendMsg(txt: string): Promise<void> {
  const room = activeRoom.value
  if (!room) return
  const clean = String(txt || '').trim()
  if (!clean) {
    toast('MSG-COM-E02', 'Error', ['Nội dung tin nhắn', 'メッセージ内容', 'Message'])
    return
  }
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<ChatMessageDto>(
      `/chat/rooms/${encodeURIComponent(room.id)}/messages`,
      {
        method: 'POST',
        body: { text: clean, orig_lang: detectChatSourceLang(clean, lang.value) }
      }
    )
    if (status === 200 && envelope.ok && envelope.data) {
      draftText.value = ''
      recentSentCache.set(envelope.data.id, {
        msg: envelope.data,
        expiresAt: Date.now() + 15000
      })
      if (!activeMessages.value.some(m => m.id === envelope.data!.id)) {
        activeMessages.value = sortChatMessages([...activeMessages.value, envelope.data])
      }
      await scrollToBottom()
      applyRoomLastMessageInMemory(room.id, {
        origText: envelope.data.orig_text,
        translations: envelope.data.translations,
        timeLabel: envelope.data.time || formatNowVnHhMm(envelope.data.created_at),
        senderRole: 'ADMIN',
        isActiveRoom: true
      })
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
