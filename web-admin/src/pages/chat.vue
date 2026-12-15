<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_admin_chat_title">
          {{ bi(`💬 Trung tâm Tin nhắn (${roomsTotal})`, `💬 メッセージセンター (${roomsTotal})`, `💬 Message Center (${roomsTotal})`) }}
        </h1>
      </div>
    </div>

    <div class="grid grid-cols-1 lg:grid-cols-[360px_1fr] xl:grid-cols-[400px_1fr] gap-4 items-stretch lg:min-h-[620px]">
      <!-- Left Column: Room List -->
      <div
        class="card flex-col overflow-hidden min-h-[480px] lg:min-h-[620px]"
        :class="mobileShowThread ? 'hidden lg:flex' : 'flex'"
      >
        <div class="p-3 border-b border-[var(--nr-border)] flex flex-col gap-2">
          <div class="seg !grid grid-cols-2 sm:grid-cols-4 text-[11.5px]" data-testid="tab_admin_chat_filter">
            <button type="button" :class="{ active: curFilter === 'all' }" @click="setFilter('all')">
              {{ bi('Tất cả', 'すべて', 'All') }}
            </button>
            <button type="button" :class="{ active: curFilter === 'trip_group' }" @click="setFilter('trip_group')">
              {{ bi('Theo chuyến', '便グループ', 'Trips') }}
            </button>
            <button type="button" :class="{ active: curFilter === 'cus_admin' }" @click="setFilter('cus_admin')">
              {{ bi('Khách hàng', '顧客', 'Customers') }}
            </button>
            <button type="button" :class="{ active: curFilter === 'drv_admin' }" @click="setFilter('drv_admin')">
              {{ bi('Tài xế', '運転手', 'Drivers') }}
            </button>
          </div>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_chat"
            :placeholder="bi('Tìm mã chuyến, khách hàng, tài xế...', '予約番号・顧客・運転手で検索...', 'Search trip, customer, driver...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>

        <div class="flex-1 overflow-y-auto p-2 flex flex-col gap-1.5" data-testid="lst_admin_chat_rooms">
          <div v-if="!rooms.length" class="muted text-center py-6 text-[12.5px]">
            {{ msgText('MSG-COM-I01') }}
          </div>
          <button
            v-for="r in rooms"
            :key="r.id"
            type="button"
            class="text-left px-3 py-2.5 rounded-[10px] border cursor-pointer flex flex-col gap-1 transition-colors"
            :class="r.id === activeRoom?.id ? 'border-[#1D4ED8] bg-[#EFF6FF]' : 'border-[#E2E8F0] bg-white hover:bg-[#F8FAFC]'"
            @click="selectRoom(r.id)"
          >
            <div class="flex items-center justify-between gap-1.5">
              <span v-if="normRoomType(r.room_type) === 'trip_group'" class="badge info">👥 {{ bi('Nhóm chuyến đi', '運行グループ', 'Trip Group') }}</span>
              <span v-else-if="normRoomType(r.room_type) === 'cus_admin'" class="badge !bg-[#EEF2FF] !text-[#3730A3]">👤 {{ bi('Khách hàng', '顧客', 'Customer') }}</span>
              <span v-else class="badge teal">🚘 {{ bi('Tài xế', '運転手', 'Driver') }}</span>
              <div class="flex items-center gap-1.5">
                <span class="muted text-[11px]">{{ r.last_message_time || '' }}</span>
                <span
                  v-if="(r.unread_count || 0) > 0 && r.id !== activeRoom?.id"
                  class="px-1.5 py-0.2 rounded-full bg-red-500 text-white text-[10.5px] font-extrabold leading-tight"
                >
                  {{ r.unread_count }}
                </span>
              </div>
            </div>
            <div class="font-bold text-[13px] text-[#0F172A]">{{ tri(r, 'title') || r.perspective_title }}</div>
            <div class="muted text-[11.5px] truncate">{{ lastMessageText(r) }}</div>
          </button>
        </div>
      </div>

      <!-- Right Column: Active Conversation -->
      <div
        class="card flex-col overflow-hidden min-h-[500px] lg:min-h-[620px]"
        :class="mobileShowThread ? 'flex' : 'hidden lg:flex'"
      >
        <div class="px-3 sm:px-4 py-3 border-b border-[var(--nr-border)] flex items-center justify-between gap-2 flex-wrap bg-[#F8FAFC]">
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
                <span v-if="normRoomType(activeRoom.room_type) === 'trip_group'" class="badge info">👥 {{ bi('Nhóm chuyến đi', '運行グループ', 'Trip Group') }}</span>
                <span v-else-if="normRoomType(activeRoom.room_type) === 'cus_admin'" class="badge !bg-[#EEF2FF] !text-[#3730A3]">👤 {{ bi('Khách hàng', '顧客', 'Customer') }}</span>
                <span v-else class="badge teal">🚘 {{ bi('Tài xế', '運転手', 'Driver') }}</span>
                <b class="text-[14px] sm:text-[15px] truncate">{{ tri(activeRoom, 'title') || activeRoom.perspective_title }}</b>
              </div>
              <div class="muted text-xs mt-0.5 truncate">{{ tri(activeRoom, 'sub') }}</div>
            </div>
          </div>
          <NuxtLink class="btn btn-sm shrink-0" to="/dispatch" :title="bi('Mở Lịch điều phối', '配車表を開く', 'Dispatch Board')">
            <span>📅</span>
            <span class="hidden sm:inline">{{ bi('Mở Lịch điều phối', '配車表を開く', 'Dispatch Board') }}</span>
          </NuxtLink>
        </div>

        <div ref="msgListRef" class="chat-list flex-1 overflow-y-auto !p-3 sm:!p-4 min-h-[300px] max-h-[52dvh] lg:max-h-[460px]" data-testid="lst_admin_chat_msgs">
          <div
            v-for="m in activeMessages"
            :key="m.id"
            class="chat-row"
            :class="isAdminMsg(m) ? 'me' : 'other'"
          >
            <div
              class="chat-bubble"
              :class="isAdminMsg(m) ? '!bg-[#3730A3] !text-white' : (m.sender_role === 'DRV' ? '!bg-[#F0FDFA] !border !border-[#99F6E4] !text-[#134E4A]' : '!bg-[#F1F5F9] !text-[#0F172A]')"
            >
              <div>{{ displayBubbleText(m) }}</div>
              <div v-if="!isAdminMsg(m) && m.orig_lang !== lang" class="chat-orig">
                🌐 ({{ m.orig_lang.toUpperCase() }}) {{ m.orig_text }}
              </div>
            </div>
            <div class="chat-meta">
              {{ senderLabel(m) }} · {{ m.time }}<template v-if="!isAdminMsg(m) && m.orig_lang !== lang">{{ bi(' · Tự động dịch', ' · 自動翻訳', ' · Auto-translated') }}</template>
            </div>
          </div>
        </div>

        <!-- Quick Replies -->
        <div class="px-3 sm:px-4 pt-2 pb-1 border-t border-[var(--nr-border)] flex gap-1.5 overflow-x-auto flex-nowrap sm:flex-wrap [scrollbar-width:none] [&::-webkit-scrollbar]:hidden" data-testid="bar_admin_quick">
          <button
            v-for="q in quickReplies"
            :key="q"
            type="button"
            class="btn btn-sm !text-[11.5px]"
            @click="sendMsg(q)"
          >
            ⚡ {{ q }}
          </button>
        </div>

        <form class="px-4 pt-2.5 pb-3.5 flex gap-2" @submit.prevent="sendMsg(draftText)">
          <input
            v-model="draftText"
            class="input flex-1 !h-10"
            data-testid="inp_admin_chat_text"
            :placeholder="bi('Nhập tin nhắn...', 'メッセージを入力...', 'Type a message...')"
            maxlength="500"
          >
          <button
            type="submit"
            class="btn btn-primary !h-10 !px-[18px]"
            data-testid="btn_admin_send_chat"
          >
            {{ bi('Gửi', '送信', 'Send') }}
          </button>
        </form>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import type { ChatRoomType } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'

interface ChatRoomDto {
  id: string
  room_type: string
  booking_id?: string | null
  booking_no: string
  perspective_title: string
  title_vi: string
  title_ja: string
  title_en: string
  sub_vi: string
  sub_ja: string
  sub_en: string
  customer_label: string
  driver_label: string
  unread_count?: number
  last_message_vi: string
  last_message_ja: string
  last_message_en: string
  last_message_time: string
}

interface ChatMessageDto {
  id: string
  room_id: string
  sender_role: 'ADMIN' | 'DRV' | 'CUS' | string
  sender_name: string
  is_own_message: boolean
  orig_lang: string
  orig_text: string
  display_text: string
  translations: Record<string, string>
  time: string
}

const route = useRoute()
const { lang, bi, tri, msgText, toast } = useNori()

const rooms = ref<ChatRoomDto[]>([])
const roomsTotal = ref(0)
const activeMessages = ref<ChatMessageDto[]>([])

const curFilter = ref<'all' | ChatRoomType>('all')
const searchKw = ref('')
const curRoomId = ref('')
const draftText = ref('')
const mobileShowThread = ref(false)
const msgListRef = ref<HTMLElement | null>(null)

let searchTimer: ReturnType<typeof setTimeout> | null = null
let chatPollTimer: ReturnType<typeof setInterval> | null = null

function formatNowVnHhMm(isoTs?: string): string {
  try {
    const dt = isoTs ? new Date(isoTs) : new Date()
    return new Intl.DateTimeFormat('en-GB', {
      timeZone: 'Asia/Ho_Chi_Minh',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false
    }).format(dt)
  } catch {
    return ''
  }
}

const QUICK_ADMIN = {
  vi: [
    'Admin đã tiếp nhận yêu cầu và đang xử lý ngay ạ.',
    'Admin đã cập nhật lịch trình & xe thay thế trên hệ thống.',
    'Cảm ơn anh/chị, chúc một ngày làm việc tốt lành!'
  ],
  ja: [
    '管理者にて承りました。直ちに対応いたします。',
    '管理者よりスケジュール・代替車両をシステムへ更新いたしました。',
    'ありがとうございます。本日もよろしくお願いいたします！'
  ],
  en: [
    'Admin has received your request and is handling it right away.',
    'Admin has updated the schedule and substitute vehicle on the system.',
    'Thank you, have a great day!'
  ]
} as const

const quickReplies = computed(() => QUICK_ADMIN[lang.value] || QUICK_ADMIN.vi)

const activeRoom = computed<ChatRoomDto | null>(() =>
  rooms.value.find(r => r.id === curRoomId.value) || rooms.value[0] || null
)

function normRoomType(rt: string): ChatRoomType {
  const u = (rt || '').toUpperCase()
  if (u === 'CUS_ADMIN') return 'cus_admin'
  if (u === 'DRV_ADMIN') return 'drv_admin'
  return 'trip_group'
}

function isAdminMsg(m: ChatMessageDto): boolean {
  return m.sender_role === 'ADMIN' || m.is_own_message
}

function lastMessageText(r: ChatRoomDto): string {
  if (lang.value === 'ja') return r.last_message_ja || r.last_message_vi || '—'
  if (lang.value === 'en') return r.last_message_en || r.last_message_vi || '—'
  return r.last_message_vi || '—'
}

function displayBubbleText(m: ChatMessageDto): string {
  if (isAdminMsg(m)) return m.orig_text
  return m.translations?.[lang.value] || m.display_text || m.orig_text
}

function senderLabel(m: ChatMessageDto): string {
  if (isAdminMsg(m)) return bi('🛡️ Bạn (Admin NORI)', '🛡️ あなた（管理者）', '🛡️ You (NORI Admin)')
  if (m.sender_role === 'DRV') {
    const dName = m.sender_name || activeRoom.value?.driver_label || 'Driver'
    return bi(`🚘 Tài xế ${dName}`, `🚘 運転手 ${dName}`, `🚘 Driver ${dName}`)
  }
  const cName = m.sender_name || activeRoom.value?.customer_label || 'Customer'
  return bi(`👤 Khách ${cName}`, `👤 顧客 ${cName}`, `👤 Customer ${cName}`)
}

async function scrollToBottom(): Promise<void> {
  await nextTick()
  if (msgListRef.value) {
    msgListRef.value.scrollTop = msgListRef.value.scrollHeight
  }
}

async function loadRoomMessages(roomId: string): Promise<void> {
  if (!roomId) {
    activeMessages.value = []
    return
  }
  try {
    const qs = buildQuery({ lang: lang.value, limit: 50 })
    const { status, envelope } = await apiRequest<ChatMessageDto[]>(
      `/chat/rooms/${encodeURIComponent(roomId)}/messages${qs}`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      activeMessages.value = envelope.data
      await scrollToBottom()
    }
  } catch {
    // handled by apiRequest
  }
}

async function loadRooms(reloadActiveMsgs = true): Promise<void> {
  try {
    const qs = buildQuery({
      room_type: curFilter.value,
      q: searchKw.value.trim(),
      page: 1,
      per_page: 30
    })
    const { status, envelope } = await apiRequest<{
      items: ChatRoomDto[]
      total: number
    }>(`/chat/rooms${qs}`)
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
        await loadRoomMessages(curRoomId.value)
      }
    }
  } catch {
    // handled by apiRequest
  }
}

function setFilter(f: 'all' | ChatRoomType): void {
  curFilter.value = f
  void loadRooms(true)
}

function onSearchInput(): void {
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadRooms(true)
  }, 250)
}

function selectRoom(roomId: string): void {
  curRoomId.value = roomId
  mobileShowThread.value = true
  const idx = rooms.value.findIndex(r => r.id === roomId)
  if (idx >= 0 && rooms.value[idx]) {
    rooms.value[idx] = { ...rooms.value[idx], unread_count: 0 }
  }
  void loadRoomMessages(roomId)
}

watch(lang, () => {
  if (activeRoom.value) {
    void loadRoomMessages(activeRoom.value.id)
  }
})

onMounted(() => {
  void loadRooms(true)
  chatPollTimer = setInterval(() => {
    void loadRooms(false)
    if (activeRoom.value) {
      void loadRoomMessages(activeRoom.value.id)
    }
  }, 5000)
})

onBeforeUnmount(() => {
  if (searchTimer) clearTimeout(searchTimer)
  if (chatPollTimer) clearInterval(chatPollTimer)
})

onNoriRealtime(['chat', 'bookings'], (evt) => {
  if (evt.event === 'ChatMessage' && evt.message_id && evt.room_id) {
    if (activeRoom.value && evt.room_id === activeRoom.value.id) {
      if (!activeMessages.value.some(m => m.id === evt.message_id)) {
        const trMap = evt.translations || {}
        const origText = String(evt.orig_text || '')
        const origLang = String(evt.orig_lang || 'vi')
        const isOwn = evt.sender_role === 'ADMIN'
        activeMessages.value.push({
          id: evt.message_id,
          room_id: evt.room_id,
          sender_role: String(evt.sender_role || 'CUS'),
          sender_name: String(evt.sender_name || ''),
          is_own_message: isOwn,
          orig_lang: origLang,
          orig_text: origText,
          display_text: isOwn ? origText : (trMap[lang.value] || origText),
          translations: trMap,
          time: formatNowVnHhMm(evt.created_at)
        })
        void scrollToBottom()
      }
      void apiRequest(`/chat/rooms/${encodeURIComponent(evt.room_id)}/read`, { method: 'POST' }).catch(() => {})
      void loadRooms(false)
      return
    }
  }
  void loadRooms(false)
  if (activeRoom.value && (!evt.room_id || evt.room_id === activeRoom.value.id)) {
    void loadRoomMessages(activeRoom.value.id)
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
        body: { text: clean, orig_lang: lang.value }
      }
    )
    if (status === 200 && envelope.ok && envelope.data) {
      draftText.value = ''
      if (!activeMessages.value.some(m => m.id === envelope.data!.id)) {
        activeMessages.value.push(envelope.data)
      }
      toast('MSG-CHT-S01', 'Info')
      await scrollToBottom()
      await loadRooms(false)
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
