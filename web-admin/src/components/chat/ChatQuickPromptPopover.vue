<template>
  <div class="relative">
    <button
      type="button"
      data-testid="sel_admin_quick_prompt"
      class="w-8 h-8 rounded-lg inline-flex items-center justify-center gap-0.5 border-0 cursor-pointer transition-colors"
      :class="open ? 'bg-[#EFF6FF] text-[#1D4ED8]' : 'bg-transparent text-[#64748B] hover:bg-[#E2E8F0]/70 hover:text-[#0F172A]'"
      :title="bi('Câu nhắc thường dùng (chọn để sửa trực tiếp)', '定型文を選択して編集', 'Quick prompts (click to insert & edit)')"
      :aria-expanded="open"
      @click.stop="emit('update:open', !open)"
    >
      <MessageSquarePlus class="w-4 h-4 shrink-0" />
      <ChevronDown class="w-3 h-3 shrink-0 opacity-75" />
    </button>

    <!-- Floating Searchable Quick-Prompt Dropdown Popover -->
    <div
      v-if="open"
      data-testid="menu_admin_quick_prompt"
      class="absolute bottom-full right-0 mb-2 w-[310px] sm:w-[400px] rounded-xl bg-white border border-[#E2E8F0] shadow-[0_14px_36px_-4px_rgba(15,23,42,0.18)] z-30 flex flex-col overflow-hidden"
      @click.stop
    >
      <div class="px-3 py-2 text-[11px] font-bold uppercase tracking-wide text-[#64748B] border-b border-[#F1F5F9] flex items-center justify-between bg-[#F8FAFC]">
        <span>⚡ {{ bi(`Câu chat nhanh (${filteredQuickPrompts.length})`, `定型文 (${filteredQuickPrompts.length})`, `Quick Prompts (${filteredQuickPrompts.length})`) }}</span>
        <span class="font-medium normal-case text-[10.5px] text-[#94A3B8]">{{ bi('Chọn để sửa trực tiếp', '選択して編集', 'Click to edit') }}</span>
      </div>

      <!-- Search Input + Category Chips -->
      <div class="p-2 border-b border-[#F1F5F9] bg-white flex flex-col gap-1.5">
        <div class="relative flex items-center">
          <Search class="w-3.5 h-3.5 text-[#94A3B8] absolute left-2.5 pointer-events-none" />
          <input
            ref="promptSearchRef"
            v-model="promptSearchKw"
            type="text"
            data-testid="inp_admin_quick_prompt_search"
            class="w-full h-8 pl-8 pr-7 rounded-lg border border-[#CBD5E1] bg-[#F8FAFC] focus:bg-white focus:border-[#2563EB] outline-none text-[12px] text-[#0F172A] placeholder:text-[#94A3B8]"
            :placeholder="bi('Tìm điểm đón, giờ, vị trí, điểm trả, ETA...', '迎車・時間・位置・降車・到着時刻で検索...', 'Search pickup, time, location, drop-off, ETA...')"
            @keydown.stop
          >
          <button
            v-if="promptSearchKw"
            type="button"
            class="absolute right-1.5 w-5 h-5 rounded-full inline-flex items-center justify-center border-0 bg-transparent text-[#94A3B8] hover:text-[#334155] hover:bg-[#E2E8F0] cursor-pointer"
            :title="bi('Xóa tìm kiếm', 'クリア', 'Clear')"
            @click.stop="promptSearchKw = ''"
          >
            <X class="w-3 h-3" />
          </button>
        </div>
        <div class="flex items-center gap-1 overflow-x-auto pb-0.5">
          <button
            v-for="cat in promptCategories"
            :key="cat.key"
            type="button"
            class="px-2 py-0.5 rounded-full text-[11px] font-semibold whitespace-nowrap border cursor-pointer transition-colors shrink-0"
            :class="promptCat === cat.key ? 'bg-[#EFF6FF] border-[#93C5FD] text-[#1D4ED8]' : 'bg-[#F8FAFC] border-[#E2E8F0] text-[#64748B] hover:bg-[#F1F5F9]'"
            @click.stop="promptCat = cat.key"
          >
            {{ cat.label }}
          </button>
        </div>
      </div>

      <!-- Scrollable Prompt Items -->
      <div class="max-h-[260px] overflow-y-auto py-1">
        <div
          v-if="!filteredQuickPrompts.length"
          class="px-3 py-5 text-center text-[12px] text-[#94A3B8]"
        >
          {{ bi('Không tìm thấy câu chat nhanh phù hợp.', '一致する定型文が見つかりません。', 'No matching quick prompts found.') }}
        </div>
        <button
          v-for="(item, idx) in filteredQuickPrompts"
          :key="idx"
          type="button"
          class="w-full text-left px-3 py-2 text-[12.5px] leading-snug text-[#1E293B] hover:bg-[#EFF6FF] hover:text-[#1D4ED8] border-0 bg-transparent cursor-pointer transition-colors flex items-start gap-2"
          @click="emit('pick', item.text)"
        >
          <span class="px-1.5 py-0.5 rounded bg-[#F1F5F9] text-[#475569] text-[10px] font-bold shrink-0 mt-0.5">
            {{ item.badge }}
          </span>
          <span class="flex-1">{{ item.text }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { nextTick, ref, watch } from 'vue'
import { ChevronDown, MessageSquarePlus, Search, X } from 'lucide-vue-next'
import { useAdminChatPrompts } from '~/composables/useAdminChatPrompts'
import { useNori } from '~/composables/useNori'

const props = defineProps<{
  open: boolean
  roomType: string
}>()

const emit = defineEmits<{
  'update:open': [value: boolean]
  'pick': [phrase: string]
}>()

const { bi } = useNori()
const promptSearchRef = ref<HTMLInputElement | null>(null)

const {
  promptSearchKw,
  promptCat,
  promptCategories,
  filteredQuickPrompts,
  resetPromptFilter
} = useAdminChatPrompts(() => props.roomType)

watch(
  () => props.open,
  async (isOpen) => {
    if (isOpen) {
      await nextTick()
      promptSearchRef.value?.focus()
    } else {
      resetPromptFilter()
    }
  }
)
</script>
