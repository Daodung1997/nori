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
              :class="[
                isAdminMsg(m) ? '!bg-[#3730A3] !text-white' : (m.sender_role === 'DRV' ? '!bg-[#F0FDFA] !border !border-[#99F6E4] !text-[#134E4A]' : '!bg-[#F1F5F9] !text-[#0F172A]'),
                isFramelessPhotoBubble(m) ? '!p-1.5' : ''
              ]"
            >
              <!-- Modern Zalo / Messenger / Slack Chat Attachment Card -->
              <div v-if="m.attachment" :class="shouldShowBubbleCaption(m) ? 'mb-1.5' : ''" :data-testid="`chat_att_${m.attachment.id}`">
                <div
                  v-if="m.attachment.is_expired_deleted"
                  class="px-3 py-2 rounded-lg border text-[11.5px] font-semibold"
                  :class="isAdminMsg(m) ? 'bg-white/15 border-white/25 text-white/85' : 'bg-slate-100 border-slate-300 text-slate-600'"
                >
                  🗑️ {{ bi('Tệp đính kèm đã tự động xóa khỏi S3 sau 2 tháng lưu trữ.', '添付ファイルは2ヶ月の保存期間経過後にS3から自動削除されました。', 'Attachment automatically purged from S3 after 2-month retention.') }}
                </div>

                <!-- 1. In-App Lightbox Previewable Photo Card -->
                <template v-else-if="m.attachment.category === 'IMAGE' && !failedPreviewIds.has(m.attachment.id) && (m.attachment.preview_path || !m.attachment.is_heic)">
                  <button
                    type="button"
                    :data-testid="`btn_preview_img_${m.attachment.id}`"
                    class="group relative block overflow-hidden rounded-xl border-0 p-0 bg-slate-900/10 cursor-zoom-in text-left"
                    @click="openImageLightbox(m.attachment.id)"
                  >
                    <img
                      :src="buildAttachmentUrl(m.attachment.preview_path || m.attachment.download_path)"
                      :alt="m.attachment.file_name"
                      class="max-w-[268px] max-h-[210px] min-w-[140px] min-h-[100px] object-cover block transition-transform duration-200 group-hover:scale-[1.02]"
                      @error="onImgPreviewError(m.attachment.id)"
                    >
                    <span
                      v-if="m.attachment.is_heic"
                      class="absolute top-2 left-2 px-1.5 py-0.5 rounded-md bg-black/65 text-white text-[9.5px] font-extrabold tracking-wide"
                    >
                      HEIC
                    </span>
                    <span class="absolute top-2 right-2 w-7 h-7 rounded-full bg-black/50 text-white inline-flex items-center justify-center opacity-0 group-hover:opacity-100 transition-opacity">
                      <Maximize2 class="w-3.5 h-3.5" />
                    </span>
                    <div class="absolute inset-x-0 bottom-0 px-2.5 pt-4 pb-1.5 bg-gradient-to-t from-black/75 via-black/35 to-transparent flex items-center justify-between gap-2 text-white">
                      <span class="text-[11px] font-semibold truncate max-w-[175px]">{{ m.attachment.file_name }}</span>
                      <span class="px-1.5 py-0.5 rounded bg-white/20 text-[10px] font-bold shrink-0">
                        {{ formatFileSize(m.attachment.size_bytes) }}
                      </span>
                    </div>
                  </button>
                </template>

                <!-- 2. Modern Colored Document Card (Excel, Word, PDF, or raw HEIC) — Direct Download -->
                <a
                  v-else
                  :href="buildAttachmentDownloadUrl(m.attachment.download_path)"
                  :download="m.attachment.file_name"
                  class="flex items-center gap-2.5 px-3 py-2.5 rounded-xl border !no-underline transition-all hover:opacity-95 max-w-[300px]"
                  :class="isAdminMsg(m) ? 'bg-white/16 border-white/30 !text-white' : 'bg-white border-slate-200 shadow-xs !text-slate-900'"
                >
                  <div
                    class="w-10 h-10 rounded-xl flex items-center justify-center text-white shrink-0 shadow-xs"
                    :class="attachmentBadgeColor(m.attachment.category)"
                  >
                    <FileSpreadsheet v-if="m.attachment.category === 'EXCEL'" class="w-5 h-5" />
                    <FileText v-else-if="m.attachment.category === 'WORD' || m.attachment.category === 'PDF'" class="w-5 h-5" />
                    <ImageIcon v-else class="w-5 h-5" />
                  </div>
                  <div class="min-w-0 flex-1">
                    <div class="font-bold text-[12.5px] leading-snug line-clamp-2 break-all">{{ m.attachment.file_name }}</div>
                    <div class="mt-0.5 flex items-center gap-1.5 text-[10.5px] opacity-85">
                      <span
                        class="px-1.5 py-0.5 rounded text-[9.5px] font-extrabold"
                        :class="isAdminMsg(m) ? 'bg-white/20 text-white' : 'bg-slate-100 text-slate-700'"
                      >
                        {{ m.attachment.is_heic ? 'iPhone HEIC' : m.attachment.category }}
                      </span>
                      <span class="truncate">{{ formatFileSize(m.attachment.size_bytes) }} · S3</span>
                    </div>
                  </div>
                  <span
                    class="w-8 h-8 rounded-full inline-flex items-center justify-center shrink-0"
                    :class="isAdminMsg(m) ? 'bg-white/20 text-white' : 'bg-blue-50 text-blue-600'"
                  >
                    <Download class="w-4 h-4" />
                  </span>
                </a>
              </div>

              <div v-if="shouldShowBubbleCaption(m)" class="whitespace-pre-wrap break-words">{{ displayBubbleText(m) }}</div>
              <a
                v-if="shouldShowBubbleCaption(m) && extractGpsInfo(displayBubbleText(m))"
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
              <div v-if="shouldShowBubbleCaption(m) && !isAdminMsg(m) && effectiveOrigLang(m) !== lang && displayBubbleText(m) !== m.orig_text" class="chat-orig">
                🌐 ({{ effectiveOrigLang(m).toUpperCase() }}) {{ m.orig_text }}
              </div>
            </div>
            <div class="chat-meta flex flex-wrap items-center gap-x-2 gap-y-0.5" :class="isAdminMsg(m) ? 'justify-end' : 'justify-start'">
              <span>
                {{ senderLabel(m) }} · {{ m.time }}<template v-if="!isAdminMsg(m) && effectiveOrigLang(m) !== lang && displayBubbleText(m) !== m.orig_text">{{ bi(' · Tự động dịch', ' · 自動翻訳', ' · Auto-translated') }}</template>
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

                <!-- Floating Searchable Quick-Prompt Dropdown Popover -->
                <div
                  v-if="promptMenuOpen"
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
                      @click="pickQuickPrompt(item.text)"
                    >
                      <span class="px-1.5 py-0.5 rounded bg-[#F1F5F9] text-[#475569] text-[10px] font-bold shrink-0 mt-0.5">
                        {{ item.badge }}
                      </span>
                      <span class="flex-1">{{ item.text }}</span>
                    </button>
                  </div>
                </div>
              </div>

              <!-- Hidden Multi-File Input (Excel, Word, PDF, Multiple Images incl. iPhone HEIC/HEIF) -->
              <input
                ref="fileInputRef"
                type="file"
                multiple
                class="hidden"
                data-testid="inp_admin_chat_file"
                accept=".xlsx,.xls,.csv,.docx,.doc,.pdf,.jpg,.jpeg,.png,.webp,.gif,.heic,.heif,image/*,application/pdf"
                @change="onChatFileChosen"
              >
              <button
                type="button"
                data-testid="btn_admin_attach_file"
                class="h-8 px-2 rounded-lg inline-flex items-center justify-center gap-1 border-0 bg-transparent text-[#64748B] hover:bg-[#EFF6FF] hover:text-[#1D4ED8] cursor-pointer transition-colors disabled:opacity-50"
                :disabled="uploadingFile || !activeRoom"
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
      </div>
    </div>

    <!-- In-App Fullscreen Photo Gallery Lightbox (Zalo / Messenger style) -->
    <Teleport to="body">
      <div
        v-if="curLightboxItem"
        data-testid="dlg_admin_chat_lightbox"
        class="fixed inset-0 z-[1200] bg-slate-950/92 backdrop-blur-xs flex flex-col select-none"
        @click.self="closeImageLightbox"
      >
        <!-- Lightbox Top Bar -->
        <div class="flex items-center justify-between gap-3 px-4 py-3 bg-gradient-to-b from-black/80 to-transparent text-white shrink-0">
          <div class="flex items-center gap-2.5 min-w-0">
            <span
              v-if="roomLightboxImages.length > 1"
              class="px-2.5 py-1 rounded-full bg-white/15 text-[11.5px] font-extrabold shrink-0"
            >
              {{ curLightboxIndex + 1 }} / {{ roomLightboxImages.length }}
            </span>
            <div class="min-w-0">
              <div class="text-[13.5px] font-bold truncate">{{ curLightboxItem.fileName }}</div>
              <div class="text-[11px] text-white/70">
                {{ formatFileSize(curLightboxItem.sizeBytes) }}<template v-if="curLightboxItem.isHeic"> · iPhone HEIC</template> · S3
              </div>
            </div>
          </div>

          <div class="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              class="w-9 h-9 rounded-lg bg-white/15 hover:bg-white/25 text-white border-0 inline-flex items-center justify-center cursor-pointer transition-colors disabled:opacity-40"
              :disabled="lightboxZoomStep === 0"
              :title="bi('Thu nhỏ', '縮小', 'Zoom out')"
              @click="stepLightboxZoom(-1)"
            >
              <ZoomOut class="w-4 h-4" />
            </button>
            <button
              type="button"
              class="w-9 h-9 rounded-lg bg-white/15 hover:bg-white/25 text-white border-0 inline-flex items-center justify-center cursor-pointer transition-colors disabled:opacity-40"
              :disabled="lightboxZoomStep === 3"
              :title="bi('Phóng to', '拡大', 'Zoom in')"
              @click="stepLightboxZoom(1)"
            >
              <ZoomIn class="w-4 h-4" />
            </button>
            <a
              :href="curLightboxItem.downloadUrl"
              :download="curLightboxItem.fileName"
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
              @click="closeImageLightbox"
            >
              <X class="w-5 h-5" />
            </button>
          </div>
        </div>

        <!-- Lightbox Main Image Canvas -->
        <div
          class="relative flex-1 min-h-0 flex items-center justify-center overflow-auto p-4"
          @click.self="closeImageLightbox"
        >
          <button
            v-if="roomLightboxImages.length > 1 && curLightboxIndex > 0"
            type="button"
            data-testid="btn_admin_lightbox_prev"
            class="absolute left-4 z-10 w-11 h-11 rounded-full bg-black/60 hover:bg-black/80 text-white border border-white/20 inline-flex items-center justify-center cursor-pointer transition-colors"
            @click.stop="navigateLightbox(-1)"
          >
            <ChevronLeft class="w-6 h-6" />
          </button>

          <img
            :src="curLightboxItem.previewUrl"
            :alt="curLightboxItem.fileName"
            class="max-w-full max-h-full object-contain rounded-lg shadow-2xl transition-transform duration-200"
            :class="[
              lightboxScaleClass,
              lightboxZoomStep < 3 ? 'cursor-zoom-in' : 'cursor-zoom-out'
            ]"
            @dblclick="toggleLightboxDoubleClickZoom"
          >

          <button
            v-if="roomLightboxImages.length > 1 && curLightboxIndex < roomLightboxImages.length - 1"
            type="button"
            data-testid="btn_admin_lightbox_next"
            class="absolute right-4 z-10 w-11 h-11 rounded-full bg-black/60 hover:bg-black/80 text-white border border-white/20 inline-flex items-center justify-center cursor-pointer transition-colors"
            @click.stop="navigateLightbox(1)"
          >
            <ChevronRight class="w-6 h-6" />
          </button>
        </div>
      </div>
    </Teleport>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import {
  Check,
  CheckCheck,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Download,
  FileSpreadsheet,
  FileText,
  Image as ImageIcon,
  Loader2,
  MapPin,
  Maximize2,
  MessageSquarePlus,
  Paperclip,
  Search,
  SendHorizontal,
  X,
  ZoomIn,
  ZoomOut
} from 'lucide-vue-next'
import type { ChatRoomType } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, getAuthToken, markLocalSyncActivity, resolveApiBase, wsConnectedRef } from '~/lib/noriApi'
import { soundEnabledRef, toggleNoriAlertSound } from '~/lib/noriSound'
import {
  detectChatSourceLang,
  fetchLiveChatTranslation,
  isPlaceholderTranslation,
  stripPlaceholderTranslation,
  type ChatLangCode
} from '~/lib/chatTranslation'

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

interface ChatAttachmentDto {
  id: string
  file_name: string
  file_ext: string
  content_type: string
  category: 'IMAGE' | 'EXCEL' | 'WORD' | 'PDF' | string
  size_bytes: number
  storage_backend: string
  s3_bucket?: string
  s3_key: string
  download_path: string
  preview_path?: string | null
  is_heic: boolean
  is_expired_deleted: boolean
  expires_at: string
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
  attachment?: ChatAttachmentDto | null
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
const promptSearchKw = ref('')
const promptCat = ref<'all' | 'pickup' | 'time' | 'location' | 'dropoff' | 'eta'>('all')
const sharingGps = ref(false)
const uploadingFile = ref(false)
const uploadProgressText = ref('')
const failedPreviewIds = ref<Set<string>>(new Set())
const lightboxAttId = ref<string | null>(null)
const lightboxZoomStep = ref<0 | 1 | 2 | 3>(0)
const mobileShowThread = ref(false)
const msgListRef = ref<HTMLElement | null>(null)
const chatInputRef = ref<HTMLInputElement | null>(null)
const fileInputRef = ref<HTMLInputElement | null>(null)
const promptSearchRef = ref<HTMLInputElement | null>(null)
const composerWrapRef = ref<HTMLElement | null>(null)

interface AdminLightboxImageItem {
  id: string
  fileName: string
  sizeBytes: number
  isHeic: boolean
  previewUrl: string
  downloadUrl: string
}

const AUTO_ATTACHMENT_PREFIXES = [
  '📎 Đã gửi tệp:',
  '📎 ファイルを送信:',
  '📎 Sent file:',
  '📷 Đã gửi ảnh:',
  '📷 画像を送信:',
  '📷 Sent image:',
  '📊 Đã gửi file Excel:',
  '📊 Excelファイルを送信:',
  '📊 Sent Excel file:',
  '📝 Đã gửi file Word:',
  '📝 Wordファイルを送信:',
  '📝 Sent Word file:',
  '📕 Đã gửi file PDF:',
  '📕 PDFファイルを送信:',
  '📕 Sent PDF file:'
]

function isAutoAttachmentText(raw?: string): boolean {
  const t = String(raw || '').trim()
  if (!t) return true
  return AUTO_ATTACHMENT_PREFIXES.some(p => t.startsWith(p))
}

function shouldShowBubbleCaption(m: ChatMessageDto): boolean {
  if (!m.attachment) return true
  return !isAutoAttachmentText(m.orig_text)
}

function isFramelessPhotoBubble(m: ChatMessageDto): boolean {
  if (!m.attachment || shouldShowBubbleCaption(m)) return false
  if (m.attachment.is_expired_deleted || m.attachment.category !== 'IMAGE') return false
  if (failedPreviewIds.value.has(m.attachment.id)) return false
  return Boolean(m.attachment.preview_path || !m.attachment.is_heic)
}

function formatFileSize(bytes: number): string {
  const b = Number(bytes || 0)
  if (b < 1024) return `${b} B`
  if (b < 1024 * 1024) return `${(b / 1024).toFixed(1)} KB`
  return `${(b / (1024 * 1024)).toFixed(2)} MB`
}

function attachmentBadgeColor(category: string): string {
  switch (String(category || '').toUpperCase()) {
    case 'EXCEL': return 'bg-emerald-600'
    case 'WORD': return 'bg-blue-600'
    case 'PDF': return 'bg-rose-600'
    default: return 'bg-violet-600'
  }
}

function buildAttachmentUrl(relPath: string): string {
  const base = resolveApiBase()
  const tok = getAuthToken() || ''
  const sep = relPath.includes('?') ? '&' : '?'
  return `${base}${relPath}${tok ? `${sep}token=${encodeURIComponent(tok)}` : ''}`
}

function buildAttachmentDownloadUrl(relPath: string): string {
  const url = buildAttachmentUrl(relPath)
  const sep = url.includes('?') ? '&' : '?'
  return `${url}${sep}download=1`
}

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

const curLightboxItem = computed<AdminLightboxImageItem | null>(() => {
  const idx = curLightboxIndex.value
  return idx >= 0 ? (roomLightboxImages.value[idx] || null) : null
})

const lightboxScaleClass = computed<string>(() => {
  switch (lightboxZoomStep.value) {
    case 1: return 'scale-125'
    case 2: return 'scale-150'
    case 3: return 'scale-200'
    default: return 'scale-100'
  }
})

function openImageLightbox(attId: string): void {
  lightboxAttId.value = attId
  lightboxZoomStep.value = 0
}

function closeImageLightbox(): void {
  lightboxAttId.value = null
  lightboxZoomStep.value = 0
}

function stepLightboxZoom(delta: -1 | 1): void {
  const next = Math.max(0, Math.min(3, lightboxZoomStep.value + delta)) as 0 | 1 | 2 | 3
  lightboxZoomStep.value = next
}

function toggleLightboxDoubleClickZoom(): void {
  lightboxZoomStep.value = lightboxZoomStep.value > 0 ? 0 : 2
}

function navigateLightbox(delta: -1 | 1): void {
  const nextIdx = curLightboxIndex.value + delta
  const target = roomLightboxImages.value[nextIdx]
  if (target) {
    lightboxAttId.value = target.id
    lightboxZoomStep.value = 0
  }
}

function onImgPreviewError(attId: string): void {
  const next = new Set(failedPreviewIds.value)
  next.add(attId)
  failedPreviewIds.value = next
}

function triggerFilePicker(): void {
  if (uploadingFile.value || !activeRoom.value) return
  fileInputRef.value?.click()
}

function readFileAsBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader()
    reader.onload = () => {
      const res = String(reader.result || '')
      const commaIdx = res.indexOf(',')
      resolve(commaIdx >= 0 ? res.slice(commaIdx + 1) : res)
    }
    reader.onerror = () => reject(new Error('read_failed'))
    reader.readAsDataURL(file)
  })
}

async function onChatFileChosen(e: Event): Promise<void> {
  const input = e.target as HTMLInputElement | null
  const chosenFiles = Array.from(input?.files || []).slice(0, 10)
  if (input) input.value = ''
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

let searchTimer: ReturnType<typeof setTimeout> | null = null
let chatPollTimer: ReturnType<typeof setInterval> | null = null
const recentSentCache = new Map<string, { msg: ChatMessageDto, expiresAt: number }>()
const liveTranslations = ref<Record<string, string>>({})
const attemptedLiveKeys = new Set<string>()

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

type PromptCategory = 'pickup' | 'time' | 'location' | 'dropoff' | 'eta'

interface AdminQuickPromptDef {
  cat: PromptCategory
  rooms: Array<'trip_group' | 'cus_admin' | 'drv_admin'>
  vi: string
  ja: string
  en: string
}

const ADMIN_QUICK_PROMPTS: AdminQuickPromptDef[] = [
  // 1. Điểm đón (Pickup Point)
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách xác nhận lại giờ đón và điểm đón cụ thể giúp Điều phối ạ.',
    ja: 'お迎え時刻および迎車場所のご確認をお願いできますでしょうか。',
    en: 'Could you please confirm your exact pickup time and pickup location for Dispatch?'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Điều phối đã cập nhật điểm đón mới cho tài xế trên hệ thống.',
    ja: '新しい迎車場所をシステム上で運転手へ共有いたしました。',
    en: 'Dispatch has updated the new pickup location for the driver.'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng di chuyển tới đúng sảnh/cổng chính để đón khách nhé.',
    ja: '運転手さんは指定のロビー・正門前でのお迎えをお願いします。',
    en: 'Driver, please proceed directly to the designated lobby/main gate for pickup.'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Xe đã tới điểm đón và đang chờ quý khách tại sảnh chính ạ.',
    ja: '車両が迎車場所に到着し、正面ロビーでお待ちしております。',
    en: 'The vehicle has arrived at the pickup point and is waiting at the main lobby.'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Điểm đón hạn chế đỗ lâu, nhờ quý khách chuẩn bị ra sảnh giúp tài xế nhé.',
    ja: '迎車場所は駐停車制限があるため、お早めにロビーへお越しいただけますでしょうか。',
    en: 'Stopping is restricted at the pickup zone; please head to the lobby when ready.'
  },
  // 2. Thời gian (Schedule & Waiting Time)
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Admin đã tiếp nhận yêu cầu và đang xử lý ngay ạ.',
    ja: '管理者にて承りました。直ちに対応いたします。',
    en: 'Admin has received your request and is handling it right away.'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách xác nhận lại giờ đón mong muốn giúp Điều phối nhé.',
    ja: 'ご希望のお迎え時刻をご確認いただけますでしょうか。',
    en: 'Could you please confirm your preferred pickup time for Dispatch?'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Điều phối đã báo tài xế điều chỉnh giờ đón theo yêu cầu của quý khách.',
    ja: 'ご要望通りお迎え時刻の変更を運転手へ伝達いたしました。',
    en: 'Dispatch has instructed the driver to adjust the pickup time as requested.'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Admin đã cập nhật lịch trình & xe thay thế trên hệ thống.',
    ja: '管理者よりスケジュール・代替車両をシステムへ更新いたしました。',
    en: 'Admin has updated the schedule and substitute vehicle on the system.'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng xuất phát sớm 10 phút để đảm bảo đúng giờ đón khách nhé.',
    ja: '定刻通りお迎えできるよう、10分早めの出発をお願いします。',
    en: 'Driver, please depart 10 minutes early to ensure an on-time pickup.'
  },
  // 3. Vị trí (Live GPS & Vehicle Position)
  {
    cat: 'location',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng kiểm tra vị trí GPS khách vừa chia sẻ nhé.',
    ja: '運転手さんは共有されたGPS位置情報を確認してください。',
    en: 'Driver, please check the shared GPS location from the passenger.'
  },
  {
    cat: 'location',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng gửi vị trí GPS hiện tại vào nhóm để khách tiện theo dõi nhé.',
    ja: 'お客様が確認できるよう、現在地のGPSをグループに共有してください。',
    en: 'Driver, please share your live GPS location in the group for the passenger.'
  },
  {
    cat: 'location',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách bấm nút chia sẻ vị trí GPS để tài xế tới đón chính xác ạ.',
    ja: '正確な迎車のため、GPS位置情報の共有ボタンを押していただけますでしょうか。',
    en: 'Could you tap the GPS share icon so the driver can locate you accurately?'
  },
  {
    cat: 'location',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Điều phối đang theo dõi GPS, xe hiện cách điểm đón khoảng 1,5 km ạ.',
    ja: 'GPSで確認したところ、車両は現在迎車場所から約1.5kmの地点にいます。',
    en: 'Dispatch checked GPS: the vehicle is currently about 1.5 km from the pickup point.'
  },
  // 4. Điểm trả (Drop-off Point & Route)
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách xác nhận lại điểm trả khách hôm nay có thay đổi gì không ạ?',
    ja: '本日の降車場所に変更がないかご確認いただけますでしょうか。',
    en: "Could you confirm if there are any changes to today's drop-off location?"
  },
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Điều phối đã cập nhật điểm trả mới và thông báo cho tài xế rồi ạ.',
    ja: '新しい降車場所を更新し、運転手へ連絡いたしました。',
    en: 'Dispatch has updated the new drop-off location and notified the driver.'
  },
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế lưu ý trả khách đúng cổng khu công nghiệp / tòa nhà theo lộ trình nhé.',
    ja: '指定ルート通り、工業団地・ビルの指定ゲートでの降車をお願いします。',
    en: 'Driver, please drop the passenger off at the designated building/IP gate per route.'
  },
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nếu cần ghé thêm điểm dừng trên đường về, quý khách cứ nhắn vào nhóm nhé.',
    ja: '途中の立ち寄り先がございましたら、こちらのグループへお知らせください。',
    en: 'If you need an extra stop along the way, please feel free to message here.'
  },
  // 5. Thời gian đến nơi (ETA & Completion)
  {
    cat: 'eta',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Xe đang di chuyển tới điểm đón, dự kiến khoảng 5 phút nữa sẽ tới.',
    ja: '現在車両が迎車場所へ向かっており、約5分で到着予定です。',
    en: 'The vehicle is heading to the pickup point and will arrive in about 5 minutes.'
  },
  {
    cat: 'eta',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế báo giúp Điều phối dự kiến mấy giờ xe sẽ tới nơi nhé.',
    ja: '到着予定時刻（ETA）を配車デスクまでお知らせください。',
    en: 'Driver, please update Dispatch with your estimated time of arrival (ETA).'
  },
  {
    cat: 'eta',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Tuyến đường đang hơi đông xe, thời gian đến nơi dự kiến chậm thêm khoảng 10 phút ạ.',
    ja: '道路がやや混雑しており、到着予定時刻が約10分遅れる見込みです。',
    en: 'Traffic is slightly heavy; estimated arrival time is delayed by about 10 minutes.'
  },
  {
    cat: 'eta',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Cảm ơn anh/chị, chúc một ngày làm việc tốt lành!',
    ja: 'ありがとうございます。本日もよろしくお願いいたします！',
    en: 'Thank you, have a great day!'
  }
]

function foldSearchText(raw: string): string {
  return String(raw || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[đĐ]/g, 'd')
    .toLowerCase()
    .trim()
}

const promptCategories = computed(() => [
  { key: 'all' as const, label: bi('Tất cả', 'すべて', 'All') },
  { key: 'pickup' as const, label: bi('📍 Điểm đón', '📍 迎車', '📍 Pickup') },
  { key: 'time' as const, label: bi('⏰ Thời gian', '⏰ 時間', '⏰ Time') },
  { key: 'location' as const, label: bi('📡 Vị trí', '📡 位置', '📡 Location') },
  { key: 'dropoff' as const, label: bi('🏁 Điểm trả', '🏁 降車', '🏁 Drop-off') },
  { key: 'eta' as const, label: bi('⏱️ Đến nơi', '⏱️ 到着', '⏱️ ETA') }
])

function promptCatBadge(cat: PromptCategory): string {
  switch (cat) {
    case 'pickup': return bi('Điểm đón', '迎車', 'Pickup')
    case 'time': return bi('Thời gian', '時間', 'Time')
    case 'location': return bi('Vị trí', '位置', 'Location')
    case 'dropoff': return bi('Điểm trả', '降車', 'Drop-off')
    case 'eta': return bi('Đến nơi', '到着', 'ETA')
  }
}

const filteredQuickPrompts = computed(() => {
  const curType = normRoomType(activeRoom.value?.room_type || 'trip_group')
  const kw = foldSearchText(promptSearchKw.value)
  const list = ADMIN_QUICK_PROMPTS.filter((item) => {
    if (promptCat.value !== 'all' && item.cat !== promptCat.value) return false
    if (!kw) return true
    const haystack = foldSearchText(`${item.vi} ${item.ja} ${item.en} ${promptCatBadge(item.cat)}`)
    return haystack.includes(kw)
  })
  // Sort room-relevant prompts first while still keeping all 22 prompts searchable
  return [...list]
    .sort((a, b) => {
      const aMatch = a.rooms.includes(curType) ? 0 : 1
      const bMatch = b.rooms.includes(curType) ? 0 : 1
      return aMatch - bMatch
    })
    .map(item => ({
      cat: item.cat,
      badge: promptCatBadge(item.cat),
      text: lang.value === 'ja' ? item.ja : (lang.value === 'en' ? item.en : item.vi)
    }))
})

watch(promptMenuOpen, async (open) => {
  if (open) {
    await nextTick()
    promptSearchRef.value?.focus()
  } else {
    promptSearchKw.value = ''
    promptCat.value = 'all'
  }
})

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
  if (lightboxAttId.value) {
    if (e.key === 'Escape') {
      closeImageLightbox()
      return
    }
    if (e.key === 'ArrowLeft') {
      navigateLightbox(-1)
      return
    }
    if (e.key === 'ArrowRight') {
      navigateLightbox(1)
      return
    }
  }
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

function lastMessageText(r: ChatRoomDto): string {
  const raw = lang.value === 'ja'
    ? (r.last_message_ja || r.last_message_vi || '—')
    : lang.value === 'en'
      ? (r.last_message_en || r.last_message_vi || '—')
      : (r.last_message_vi || '—')
  return stripPlaceholderTranslation(raw) || '—'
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
