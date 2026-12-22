<template>
  <div
    class="chat-row"
    :class="ownMsg ? 'me' : 'other'"
  >
    <div
      class="chat-bubble"
      :class="[
        ownMsg ? '!bg-[#3730A3] !text-white' : (message.sender_role === 'DRV' ? '!bg-[#F0FDFA] !border !border-[#99F6E4] !text-[#134E4A]' : '!bg-[#F1F5F9] !text-[#0F172A]'),
        framelessPhoto ? '!p-1.5' : ''
      ]"
    >
      <!-- Modern Zalo / Messenger / Slack Chat Attachment Card -->
      <div v-if="message.attachment" :class="showCaption ? 'mb-1.5' : ''" :data-testid="`chat_att_${message.attachment.id}`">
        <div
          v-if="message.attachment.is_expired_deleted"
          class="px-3 py-2 rounded-lg border text-[11.5px] font-semibold"
          :class="ownMsg ? 'bg-white/15 border-white/25 text-white/85' : 'bg-slate-100 border-slate-300 text-slate-600'"
        >
          🗑️ {{ bi('Tệp đính kèm đã tự động xóa khỏi S3 sau 2 tháng lưu trữ.', '添付ファイルは2ヶ月の保存期間経過後にS3から自動削除されました。', 'Attachment automatically purged from S3 after 2-month retention.') }}
        </div>

        <!-- 1. In-App Lightbox Previewable Photo Card -->
        <template v-else-if="message.attachment.category === 'IMAGE' && !isPreviewFailed && (message.attachment.preview_path || !message.attachment.is_heic)">
          <button
            type="button"
            :data-testid="`btn_preview_img_${message.attachment.id}`"
            class="group relative block overflow-hidden rounded-xl border-0 p-0 bg-slate-900/10 cursor-zoom-in text-left"
            @click="emit('open-lightbox', message.attachment.id)"
          >
            <img
              :src="buildAttachmentUrl(message.attachment.preview_path || message.attachment.download_path)"
              :alt="message.attachment.file_name"
              class="max-w-[268px] max-h-[210px] min-w-[140px] min-h-[100px] object-cover block transition-transform duration-200 group-hover:scale-[1.02]"
              @error="emit('preview-error', message.attachment.id)"
            >
            <span
              v-if="message.attachment.is_heic"
              class="absolute top-2 left-2 px-1.5 py-0.5 rounded-md bg-black/65 text-white text-[9.5px] font-extrabold tracking-wide"
            >
              HEIC
            </span>
            <span class="absolute top-2 right-2 w-7 h-7 rounded-full bg-black/50 text-white inline-flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity">
              <Maximize2 class="w-3.5 h-3.5" />
            </span>
            <div class="absolute inset-x-0 bottom-0 px-2.5 pt-4 pb-1.5 bg-gradient-to-t from-black/75 via-black/35 to-transparent flex items-center justify-between gap-2 text-white">
              <span class="text-[11px] font-semibold truncate max-w-[175px]">{{ message.attachment.file_name }}</span>
              <span class="px-1.5 py-0.5 rounded bg-white/20 text-[10px] font-bold shrink-0">
                {{ formatFileSize(message.attachment.size_bytes) }}
              </span>
            </div>
          </button>
        </template>

        <!-- 2. Modern Colored Document Card (Excel, Word, PDF, or raw HEIC) — Direct Download -->
        <a
          v-else
          :href="buildAttachmentDownloadUrl(message.attachment.download_path)"
          :download="message.attachment.file_name"
          class="flex items-center gap-2.5 px-3 py-2.5 rounded-xl border !no-underline transition-all hover:opacity-95 max-w-[300px]"
          :class="ownMsg ? 'bg-white/16 border-white/30 !text-white' : 'bg-white border-slate-200 shadow-xs !text-slate-900'"
        >
          <div
            class="w-10 h-10 rounded-xl flex items-center justify-center text-white shrink-0 shadow-xs"
            :class="attachmentBadgeColor(message.attachment.category)"
          >
            <FileSpreadsheet v-if="message.attachment.category === 'EXCEL'" class="w-5 h-5" />
            <FileText v-else-if="message.attachment.category === 'WORD' || message.attachment.category === 'PDF'" class="w-5 h-5" />
            <ImageIcon v-else class="w-5 h-5" />
          </div>
          <div class="min-w-0 flex-1">
            <div class="font-bold text-[12.5px] leading-snug line-clamp-2 break-all">{{ message.attachment.file_name }}</div>
            <div class="mt-0.5 flex items-center gap-1.5 text-[10.5px] opacity-85">
              <span
                class="px-1.5 py-0.5 rounded text-[9.5px] font-extrabold"
                :class="ownMsg ? 'bg-white/20 text-white' : 'bg-slate-100 text-slate-700'"
              >
                {{ message.attachment.is_heic ? 'iPhone HEIC' : message.attachment.category }}
              </span>
              <span class="truncate">{{ formatFileSize(message.attachment.size_bytes) }} · S3</span>
            </div>
          </div>
          <span
            class="w-8 h-8 rounded-full inline-flex items-center justify-center shrink-0"
            :class="ownMsg ? 'bg-white/20 text-white' : 'bg-blue-50 text-blue-600'"
          >
            <Download class="w-4 h-4" />
          </span>
        </a>
      </div>

      <div v-if="showCaption" class="whitespace-pre-wrap break-words">{{ displayText }}</div>
      <a
        v-if="showCaption && gpsInfo"
        :href="gpsInfo.url"
        target="_blank"
        rel="noopener noreferrer"
        class="mt-1.5 inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg text-[11.5px] font-bold !no-underline transition-opacity hover:opacity-90"
        :class="ownMsg ? 'bg-white/20 !text-white border border-white/35' : 'bg-[#EFF6FF] !text-[#1D4ED8] border border-[#BFDBFE]'"
      >
        <MapPin class="w-3.5 h-3.5 shrink-0" />
        <span>{{ bi('Mở vị trí GPS trên Bản đồ', 'マップでGPS位置を開く', 'Open GPS Location on Map') }}</span>
        <span v-if="gpsInfo.coords" class="opacity-85">
          ({{ gpsInfo.coords }})
        </span>
        <span>↗</span>
      </a>
      <div v-if="showCaption && !ownMsg && origLang !== lang && displayText !== message.orig_text" class="chat-orig">
        🌐 ({{ origLang.toUpperCase() }}) {{ message.orig_text }}
      </div>
    </div>

    <div class="chat-meta flex flex-wrap items-center gap-x-2 gap-y-0.5" :class="ownMsg ? 'justify-end' : 'justify-start'">
      <span>
        {{ senderLabelText }} · {{ message.time }}<template v-if="!ownMsg && origLang !== lang && displayText !== message.orig_text">{{ bi(' · Tự động dịch', ' · 自動翻訳', ' · Auto-translated') }}</template>
      </span>
      <span
        class="inline-flex items-center gap-0.5 font-bold"
        :class="receipt.isRead ? 'text-[#059669]' : 'text-[#64748B]'"
        data-testid="lbl_msg_read_receipt"
      >
        <CheckCheck v-if="receipt.isRead" class="w-3.5 h-3.5 shrink-0" />
        <Check v-else class="w-3.5 h-3.5 shrink-0" />
        <span>{{ receipt.label }}</span>
      </span>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import {
  Check,
  CheckCheck,
  Download,
  FileSpreadsheet,
  FileText,
  Image as ImageIcon,
  MapPin,
  Maximize2
} from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import type { ChatLangCode } from '~/lib/chatTranslation'
import {
  attachmentBadgeColor,
  buildAttachmentDownloadUrl,
  buildAttachmentUrl,
  extractGpsInfo,
  formatFileSize,
  isAdminMsg,
  normRoomType,
  shouldShowBubbleCaption,
  type ChatMessageDto,
  type ChatRoomDto
} from '~/types/chat'

const props = defineProps<{
  message: ChatMessageDto
  activeRoom: ChatRoomDto | null
  displayText: string
  origLang: ChatLangCode
  isPreviewFailed: boolean
}>()

const emit = defineEmits<{
  'open-lightbox': [attachmentId: string]
  'preview-error': [attachmentId: string]
}>()

const { lang, bi } = useNori()

const ownMsg = computed(() => isAdminMsg(props.message))
const showCaption = computed(() => shouldShowBubbleCaption(props.message))
const gpsInfo = computed(() => extractGpsInfo(props.displayText))

const framelessPhoto = computed<boolean>(() => {
  const att = props.message.attachment
  if (!att || showCaption.value) return false
  if (att.is_expired_deleted || att.category !== 'IMAGE') return false
  if (props.isPreviewFailed) return false
  return Boolean(att.preview_path || !att.is_heic)
})

const senderLabelText = computed<string>(() => {
  if (ownMsg.value) return bi('🛡️ Bạn (Admin NORI)', '🛡️ あなた（管理者）', '🛡️ You (NORI Admin)')
  if (props.message.sender_role === 'DRV') {
    const dName = props.message.sender_name || props.activeRoom?.driver_label || 'Driver'
    return bi(`🚘 Tài xế ${dName}`, `🚘 運転手 ${dName}`, `🚘 Driver ${dName}`)
  }
  const cName = props.message.sender_name || props.activeRoom?.customer_label || 'Customer'
  return bi(`👤 Khách ${cName}`, `👤 顧客 ${cName}`, `👤 Customer ${cName}`)
})

const receipt = computed<{ isRead: boolean, label: string }>(() => {
  const m = props.message
  const rtype = normRoomType(props.activeRoom?.room_type || 'trip_group')
  if (ownMsg.value) {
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
})
</script>
