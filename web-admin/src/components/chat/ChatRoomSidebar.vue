<template>
  <div
    class="card h-full min-h-0 flex-col overflow-hidden"
    :class="mobileShowThread ? 'hidden lg:flex' : 'flex'"
  >
    <div class="p-3 border-b border-[var(--nr-border)] flex flex-col gap-2 shrink-0">
      <div class="seg !grid grid-cols-2 sm:grid-cols-4 text-[11.5px]" data-testid="tab_admin_chat_filter">
        <button type="button" :class="{ active: curFilter === 'all' }" @click="emit('set-filter', 'all')">
          {{ bi('Tất cả', 'すべて', 'All') }}
        </button>
        <button type="button" :class="{ active: curFilter === 'trip_group' }" @click="emit('set-filter', 'trip_group')">
          {{ bi('3 bên (KH·TX)', '3者グループ', '3-Party') }}
        </button>
        <button type="button" :class="{ active: curFilter === 'cus_admin' }" @click="emit('set-filter', 'cus_admin')">
          {{ bi('Admin · KH', '管理者・顧客', 'Admin · Cus') }}
        </button>
        <button type="button" :class="{ active: curFilter === 'drv_admin' }" @click="emit('set-filter', 'drv_admin')">
          {{ bi('Admin · TX', '管理者・運転手', 'Admin · Drv') }}
        </button>
      </div>
      <input
        :value="searchKw"
        class="input"
        data-testid="inp_search_chat"
        :placeholder="bi('Tìm tài khoản khách hàng, tài xế, biển số...', '顧客アカウント・運転手・車番で検索...', 'Search customer account, driver, plate...')"
        maxlength="100"
        @compositionstart="searchInputEvents?.compositionstart()"
        @compositionend="onSearchCompositionEnd"
        @input="onSearchChange"
        @keydown="searchInputEvents?.keydown($event)"
        @blur="searchInputEvents?.blur()"
        @search="searchInputEvents?.search()"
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
        :class="r.id === activeRoomId ? 'border-[#1D4ED8] bg-[#EFF6FF]' : 'border-[#E2E8F0] bg-white hover:bg-[#F8FAFC]'"
        @click="emit('select-room', r.id)"
      >
        <div class="flex items-center justify-between gap-1.5">
          <span v-if="normRoomType(r.room_type) === 'trip_group'" class="badge info">👥 {{ bi('Lái xe · Admin · KH', '運転手・管理者・顧客', 'Driver · Admin · Cus') }}</span>
          <span v-else-if="normRoomType(r.room_type) === 'cus_admin'" class="badge !bg-[#EEF2FF] !text-[#3730A3]">👤 {{ bi('Admin · Khách hàng', '管理者・顧客', 'Admin · Customer') }}</span>
          <span v-else class="badge teal">🚘 {{ bi('Admin · Lái xe', '管理者・運転手', 'Admin · Driver') }}</span>
          <div class="flex items-center gap-1.5">
            <span class="muted text-[11px]">{{ r.last_message_time || '' }}</span>
            <span
              v-if="(r.unread_count || 0) > 0 && r.id !== activeRoomId"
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
</template>

<script setup lang="ts">
import type { ChatRoomType } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import type { SmartSearchInputEventHandlers } from '~/composables/useSmartFilterSearch'
import { stripPlaceholderTranslation } from '~/lib/chatTranslation'
import { normRoomType, type ChatRoomDto } from '~/types/chat'

const props = defineProps<{
  rooms: ChatRoomDto[]
  activeRoomId: string
  curFilter: 'all' | ChatRoomType
  searchKw: string
  mobileShowThread: boolean
  searchInputEvents?: SmartSearchInputEventHandlers
}>()

const emit = defineEmits<{
  'set-filter': [filter: 'all' | ChatRoomType]
  'update:searchKw': [value: string]
  'search-input': []
  'select-room': [roomId: string]
}>()

const { lang, bi, tri, msgText } = useNori()

function onSearchChange(e: Event): void {
  const target = e.target as HTMLInputElement
  emit('update:searchKw', target.value)
  if (props.searchInputEvents) {
    props.searchInputEvents.input(e)
  } else {
    emit('search-input')
  }
}

function onSearchCompositionEnd(e: Event): void {
  const target = e.target as HTMLInputElement
  emit('update:searchKw', target.value)
  props.searchInputEvents?.compositionend()
}

function lastMessageText(r: ChatRoomDto): string {
  const raw = lang.value === 'ja'
    ? (r.last_message_ja || r.last_message_vi || '—')
    : lang.value === 'en'
      ? (r.last_message_en || r.last_message_vi || '—')
      : (r.last_message_vi || '—')
  return stripPlaceholderTranslation(raw) || '—'
}
</script>
