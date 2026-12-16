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
      <div
        class="card h-full min-h-0 flex-col overflow-hidden"
        :class="mobileShowThread ? 'hidden lg:flex' : 'flex'"
      >
        <div class="p-3 border-b border-[var(--nr-border)] flex flex-col gap-2 shrink-0">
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

        <div class="flex-1 min-h-0 overflow-y-auto p-2 flex flex-col gap-1.5" data-testid="lst_admin_chat_rooms">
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
                  ● {{ r.unread_count }} {{ bi('chưa đọc', '未読', 'unread') }}
                </span>
                <span
                  v-else-if="lastMessageText(r) !== '—'"
                  class="text-[10.5px] font-bold text-[#059669]"
                  :title="bi('Đã xem', '既読', 'Read')"
                >
                  ✓✓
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
                <span v-if="normRoomType(activeRoom.room_type) === 'trip_group'" class="badge info">👥 {{ bi('Nhóm chuyến đi', '運行グループ', 'Trip Group') }}</span>
                <span v-else-if="normRoomType(activeRoom.room_type) === 'cus_admin'" class="badge !bg-[#EEF2FF] !text-[#3730A3]">👤 {{ bi('Khách hàng', '顧客', 'Customer') }}</span>
                <span v-else class="badge teal">🚘 {{ bi('Tài xế', '運転手', 'Driver') }}</span>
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
              <div class="whitespace-pre-wrap break-words">{{ displayBubbleText(m) }}</div>
              <a
                v-if="extractGpsInfo(displayBubbleText(m))"
                :href="extractGpsInfo(displayBubbleText(m))!.url"
                target="_blank"
                rel="noopener noreferrer"
                class="mt-1.5 inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-[11.5px] font-bold !no-underline transition-opacity hover:opacity-90"
                :class="isAdminMsg(m) ? 'bg-white/20 !text-white border border-white/35' : 'bg-[#EFF6FF] !text-[#1D4ED8] border border-[#BFDBFE]'"
              >
                <MapPin class="w-3.5 h-3.5 shrink-0" />
                <span>{{ bi('Mở vị trí GPS trên Bản đồ', 'マップでGPS位置を開く', 'Open GPS Location on Map') }}</span>
                <span v-if="extractGpsInfo(displayBubbleText(m))!.coords" class="opacity-85">
                  ({{ extractGpsInfo(displayBubbleText(m))!.coords }})
                </span>
                <span>↗</span>
              </a>
              <div v-if="!isAdminMsg(m) && m.orig_lang !== lang" class="chat-orig">
                🌐 ({{ m.orig_lang.toUpperCase() }}) {{ m.orig_text }}
              </div>
            </div>
            <div class="chat-meta flex flex-wrap items-center gap-x-2 gap-y-0.5" :class="isAdminMsg(m) ? 'justify-end' : 'justify-start'">
              <span>
                {{ senderLabel(m) }} · {{ m.time }}<template v-if="!isAdminMsg(m) && m.orig_lang !== lang">{{ bi(' · Tự động dịch', ' · 自動翻訳', ' · Auto-translated') }}</template>
              </span>
              <span
                class="inline-flex items-center gap-0.5 font-bold"
                :class="readReceiptInfo(m).isRead ? 'text-[#059669]' : 'text-[#64748B]'"
                data-testid="lbl_msg_read_receipt"
              >
                <CheckCheck v-if="readReceiptInfo(m).isRead" class="w-3.5 h-3.5 shrink-0" />
                <Check v-else class="w-3.5 h-3.5 shrink-0" />
                <span>{{ readReceiptInfo(m).label }}</span>
              </span>
            </div>
          </div>
        </div>

        <!-- Minimalist Unified Composer (Slack / Intercom / Messenger style) -->
        <form
          ref="composerWrapRef"
          class="px-3.5 sm:px-4 py-3 border-t border-[var(--nr-border)] bg-white shrink-0"
          @submit.prevent="sendMsg(draftText)"
        >
          <div class="relative flex items-center rounded-xl border border-[#CBD5E1] bg-[#F8FAFC] focus-within:bg-white focus-within:border-[#2563EB] focus-within:shadow-[0_0_0_3px_rgba(37,99,235,0.12)] transition-all">
            <input
              ref="chatInputRef"
              v-model="draftText"
              class="flex-1 min-w-0 h-10 pl-3.5 pr-2 bg-transparent border-0 outline-none text-[13.5px] text-[#0F172A] placeholder:text-[#94A3B8]"
              data-testid="inp_admin_chat_text"
              :placeholder="bi('Nhập tin nhắn...', 'メッセージを入力...', 'Type a message...')"
              maxlength="500"
            >

            <!-- Fixed Minimalist Right-Side Action Icons -->
            <div class="flex items-center gap-0.5 pr-1.5 shrink-0">
              <!-- Compact Quick-Prompt Dropdown Trigger -->
              <div class="relative">
                <button
                  type="button"
                  data-testid="sel_admin_quick_prompt"
                  class="w-8 h-8 rounded-lg inline-flex items-center justify-center gap-0.5 border-0 cursor-pointer transition-colors"
                  :class="promptMenuOpen ? 'bg-[#EFF6FF] text-[#1D4ED8]' : 'bg-transparent text-[#64748B] hover:bg-[#E2E8F0]/70 hover:text-[#0F172A]'"
                  :title="bi('Câu nhắc thường dùng (chọn để sửa trực tiếp)', '定型文を選択して編集', 'Quick prompts (click to insert & edit)')"
                  :aria-expanded="promptMenuOpen"
                  @click.stop="promptMenuOpen = !promptMenuOpen"
                >
                  <MessageSquarePlus class="w-4 h-4 shrink-0" />
                  <ChevronDown class="w-3 h-3 shrink-0 opacity-75" />
                </button>

                <!-- Floating Select Dropdown Popover -->
                <div
                  v-if="promptMenuOpen"
                  data-testid="menu_admin_quick_prompt"
                  class="absolute bottom-full right-0 mb-2 w-[285px] sm:w-[345px] max-h-[260px] overflow-y-auto rounded-xl bg-white border border-[#E2E8F0] shadow-[0_12px_32px_-4px_rgba(15,23,42,0.16)] py-1.5 z-30"
                  @click.stop
                >
                  <div class="px-3 py-1.5 text-[11px] font-bold uppercase tracking-wide text-[#64748B] border-b border-[#F1F5F9] flex items-center justify-between">
                    <span>⚡ {{ bi('Câu nhắc thường dùng', 'よく使う定型文', 'Quick Prompts') }}</span>
                    <span class="font-medium normal-case text-[10.5px] text-[#94A3B8]">{{ bi('Chọn để sửa', '選択して編集', 'Click to edit') }}</span>
                  </div>
                  <button
                    v-for="(q, idx) in quickReplies"
                    :key="idx"
                    type="button"
                    class="w-full text-left px-3 py-2 text-[12.5px] leading-snug text-[#1E293B] hover:bg-[#EFF6FF] hover:text-[#1D4ED8] border-0 bg-transparent cursor-pointer transition-colors flex items-start gap-2"
                    @click="pickQuickPrompt(q)"
                  >
                    <span class="text-[#2563EB] font-bold shrink-0 mt-0.5">›</span>
                    <span>{{ q }}</span>
                  </button>
                </div>
              </div>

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
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { Check, CheckCheck, ChevronDown, Loader2, MapPin, MessageSquarePlus, SendHorizontal } from 'lucide-vue-next'
import type { ChatRoomType } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, markLocalSyncActivity, wsConnectedRef } from '~/lib/noriApi'
import { soundEnabledRef, toggleNoriAlertSound } from '~/lib/noriSound'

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
  created_at?: string
  read_by_admin_at?: string | null
  read_by_admin_time?: string | null
  read_by_cus_at?: string | null
  read_by_cus_time?: string | null
  read_by_drv_at?: string | null
  read_by_drv_time?: string | null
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
const promptMenuOpen = ref(false)
const sharingGps = ref(false)
const mobileShowThread = ref(false)
const msgListRef = ref<HTMLElement | null>(null)
const chatInputRef = ref<HTMLInputElement | null>(null)
const composerWrapRef = ref<HTMLElement | null>(null)

let searchTimer: ReturnType<typeof setTimeout> | null = null
let chatPollTimer: ReturnType<typeof setInterval> | null = null
const recentSentCache = new Map<string, { msg: ChatMessageDto, expiresAt: number }>()

function parseMsgEpochMs(rawTs?: string): number | null {
  const s = String(rawTs || '').trim()
  if (!s) return null
  const normalized = /^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(s)
    ? `${s.replace(' ', 'T')}Z`
    : s
  const ms = Date.parse(normalized)
  return Number.isFinite(ms) ? ms : null
}

function sortChatMessages(list: ChatMessageDto[]): ChatMessageDto[] {
  return list
    .map((m, idx) => ({ m, idx, ts: parseMsgEpochMs(m.created_at) }))
    .sort((a, b) => {
      if (a.ts !== null && b.ts !== null && a.ts !== b.ts) {
        return a.ts - b.ts
      }
      return a.idx - b.idx
    })
    .map(item => item.m)
}

function formatNowVnHhMm(isoTs?: string): string {
  try {
    const dt = isoTs ? new Date(isoTs) : new Date()
    const vnFmt = new Intl.DateTimeFormat('en-GB', {
      timeZone: 'Asia/Ho_Chi_Minh',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false
    })
    const todayParts = vnFmt.formatToParts(new Date())
    const msgParts = vnFmt.formatToParts(dt)
    const getPart = (parts: Intl.DateTimeFormatPart[], type: string) =>
      parts.find(p => p.type === type)?.value || ''
    const sameDay =
      getPart(todayParts, 'year') === getPart(msgParts, 'year')
      && getPart(todayParts, 'month') === getPart(msgParts, 'month')
      && getPart(todayParts, 'day') === getPart(msgParts, 'day')
    const hhmm = `${getPart(msgParts, 'hour')}:${getPart(msgParts, 'minute')}`
    return sameDay
      ? hhmm
      : `${getPart(msgParts, 'day')}/${getPart(msgParts, 'month')} ${hhmm}`
  } catch {
    return ''
  }
}

const QUICK_ADMIN = {
  vi: [
    'Admin đã tiếp nhận yêu cầu và đang xử lý ngay ạ.',
    'Admin đã cập nhật lịch trình & xe thay thế trên hệ thống.',
    'Tài xế vui lòng kiểm tra vị trí GPS khách vừa chia sẻ nhé.',
    'Xe đang di chuyển tới điểm đón, dự kiến khoảng 5 phút nữa sẽ tới.',
    'Nhờ quý khách xác nhận lại giờ đón và điểm đón cụ thể giúp Điều phối ạ.',
    'Cảm ơn anh/chị, chúc một ngày làm việc tốt lành!'
  ],
  ja: [
    '管理者にて承りました。直ちに対応いたします。',
    '管理者よりスケジュール・代替車両をシステムへ更新いたしました。',
    '運転手さんは共有されたGPS位置情報を確認してください。',
    '現在車両が迎車場所へ向かっており、約5分で到着予定です。',
    'お迎え時刻および迎車場所のご確認をお願いできますでしょうか。',
    'ありがとうございます。本日もよろしくお願いいたします！'
  ],
  en: [
    'Admin has received your request and is handling it right away.',
    'Admin has updated the schedule and substitute vehicle on the system.',
    'Driver, please check the shared GPS location from the passenger.',
    'The vehicle is heading to the pickup point and will arrive in about 5 minutes.',
    'Could you please confirm your exact pickup time and pickup location for Dispatch?',
    'Thank you, have a great day!'
  ]
} as const

const quickReplies = computed(() => QUICK_ADMIN[lang.value] || QUICK_ADMIN.vi)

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
  draftText.value = phrase
  promptMenuOpen.value = false
  void focusChatInputAtEnd()
}

function handleOutsidePromptClick(e: MouseEvent): void {
  if (!promptMenuOpen.value) return
  if (composerWrapRef.value && !composerWrapRef.value.contains(e.target as Node)) {
    promptMenuOpen.value = false
  }
}

function handlePromptEsc(e: KeyboardEvent): void {
  if (e.key === 'Escape' && promptMenuOpen.value) {
    promptMenuOpen.value = false
  }
}

function resolveBrowserGps(): Promise<{ lat: number, lng: number }> {
  return new Promise((resolve) => {
    if (!import.meta.client || typeof navigator === 'undefined' || !navigator.geolocation) {
      resolve({ lat: 21.0285, lng: 105.8542 })
      return
    }
    let settled = false
    const timer = setTimeout(() => {
      if (!settled) {
        settled = true
        resolve({ lat: 21.0285, lng: 105.8542 })
      }
    }, 3500)
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        if (!settled) {
          settled = true
          clearTimeout(timer)
          resolve({
            lat: pos.coords.latitude,
            lng: pos.coords.longitude
          })
        }
      },
      () => {
        if (!settled) {
          settled = true
          clearTimeout(timer)
          resolve({ lat: 21.0285, lng: 105.8542 })
        }
      },
      { enableHighAccuracy: true, timeout: 3200, maximumAge: 30000 }
    )
  })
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
    draftText.value = draftText.value.trim()
      ? `${draftText.value.trim()} ${url} `
      : snippet
    await focusChatInputAtEnd()
  } finally {
    sharingGps.value = false
  }
}

function extractGpsInfo(text: string): { url: string, coords: string } | null {
  const m = String(text || '').match(/https?:\/\/(?:www\.)?maps\.google\.com\/\?q=([-0-9.]+),([-0-9.]+)\S*|https?:\/\/(?:www\.)?google\.com\/maps\S*/i)
  if (!m) return null
  const coords = m[1] && m[2] ? `${m[1]}, ${m[2]}` : ''
  return { url: m[0], coords }
}

function readReceiptInfo(m: ChatMessageDto): { isRead: boolean, label: string } {
  const rtype = normRoomType(activeRoom.value?.room_type || 'trip_group')
  if (isAdminMsg(m)) {
    if (rtype === 'cus_admin') {
      return m.read_by_cus_time
        ? {
            isRead: true,
            label: bi(`Khách đã đọc lúc ${m.read_by_cus_time}`, `顧客既読 ${m.read_by_cus_time}`, `Customer read ${m.read_by_cus_time}`)
          }
        : { isRead: false, label: bi('Chưa đọc', '未読', 'Unread') }
    }
    if (rtype === 'drv_admin') {
      return m.read_by_drv_time
        ? {
            isRead: true,
            label: bi(`Tài xế đã đọc lúc ${m.read_by_drv_time}`, `運転手既読 ${m.read_by_drv_time}`, `Driver read ${m.read_by_drv_time}`)
          }
        : { isRead: false, label: bi('Chưa đọc', '未読', 'Unread') }
    }
    const cusRead = m.read_by_cus_time
    const drvRead = m.read_by_drv_time
    if (cusRead && drvRead) {
      return {
        isRead: true,
        label: bi(`Đã đọc · KH ${cusRead} · TX ${drvRead}`, `既読 · 顧客 ${cusRead} · 運転手 ${drvRead}`, `Read · Cus ${cusRead} · Drv ${drvRead}`)
      }
    }
    if (cusRead) {
      return {
        isRead: true,
        label: bi(`KH đã đọc ${cusRead} · TX chưa đọc`, `顧客既読 ${cusRead} · 運転手未読`, `Cus read ${cusRead} · Drv unread`)
      }
    }
    if (drvRead) {
      return {
        isRead: true,
        label: bi(`TX đã đọc ${drvRead} · KH chưa đọc`, `運転手既読 ${drvRead} · 顧客未読`, `Drv read ${drvRead} · Cus unread`)
      }
    }
    return { isRead: false, label: bi('Chưa đọc', '未読', 'Unread') }
  }

  // Incoming message from CUS or DRV viewed by Admin
  const admTime = m.read_by_admin_time || m.time
  if (rtype === 'trip_group') {
    if (m.sender_role === 'CUS') {
      const drvTag = m.read_by_drv_time
        ? bi(`TX đã đọc ${m.read_by_drv_time}`, `運転手既読 ${m.read_by_drv_time}`, `Drv read ${m.read_by_drv_time}`)
        : bi('TX chưa đọc', '運転手未読', 'Drv unread')
      return {
        isRead: Boolean(m.read_by_drv_time),
        label: `${bi(`Đã xem ${admTime}`, `確認済 ${admTime}`, `Seen ${admTime}`)} · ${drvTag}`
      }
    }
    if (m.sender_role === 'DRV') {
      const cusTag = m.read_by_cus_time
        ? bi(`KH đã đọc ${m.read_by_cus_time}`, `顧客既読 ${m.read_by_cus_time}`, `Cus read ${m.read_by_cus_time}`)
        : bi('KH chưa đọc', '顧客未読', 'Cus unread')
      return {
        isRead: Boolean(m.read_by_cus_time),
        label: `${bi(`Đã xem ${admTime}`, `確認済 ${admTime}`, `Seen ${admTime}`)} · ${cusTag}`
      }
    }
  }
  return {
    isRead: true,
    label: bi(`Đã đọc lúc ${admTime}`, `${admTime} に既読`, `Read at ${admTime}`)
  }
}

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

async function loadRooms(reloadActiveMsgs = true, silent = false): Promise<void> {
  try {
    const qs = buildQuery({
      room_type: curFilter.value,
      q: searchKw.value.trim(),
      page: 1,
      per_page: 60
    })
    const { status, envelope } = await apiRequest<{
      items: ChatRoomDto[]
      total: number
    }>(`/chat/rooms${qs}`, { silent })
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
  void loadRoomMessages(roomId, true)
}

watch(lang, () => {
  if (activeRoom.value) {
    void loadRoomMessages(activeRoom.value.id, false)
  }
})

onMounted(() => {
  document.addEventListener('click', handleOutsidePromptClick)
  document.addEventListener('keydown', handlePromptEsc)
  void loadRooms(true)
  // Fallback polling runs ONLY when WebSocket is temporarily disconnected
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
  document.removeEventListener('click', handleOutsidePromptClick)
  document.removeEventListener('keydown', handlePromptEsc)
  if (searchTimer) clearTimeout(searchTimer)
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
        body: { text: clean, orig_lang: lang.value }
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
