<template>
  <header ref="headerRef" class="nr-web-header">
    <div class="nr-web-header-inner">
      <!-- Hamburger Menu Trigger (Tablet & Mobile < 1180px) -->
      <button
        type="button"
        class="nr-burger-btn"
        data-testid="btn_mobile_menu"
        :aria-expanded="mobileMenuOpen"
        :aria-label="bi('Mở menu điều hướng', 'メニューを開く', 'Toggle navigation menu')"
        @click.stop="toggleMobileMenu"
      >
        <svg v-if="!mobileMenuOpen" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round">
          <line x1="3" y1="6" x2="21" y2="6" />
          <line x1="3" y1="12" x2="21" y2="12" />
          <line x1="3" y1="18" x2="21" y2="18" />
        </svg>
        <svg v-else width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round">
          <line x1="18" y1="6" x2="6" y2="18" />
          <line x1="6" y1="6" x2="18" y2="18" />
        </svg>
      </button>

      <NuxtLink class="nr-logo" to="/dispatch" @click="closeAll">
        <img :src="adminLogoUrl" alt="NORI Control" class="nr-logo-img">
        <span>NORI Control</span>
      </NuxtLink>

      <!-- Active Section Pill on Mobile/Tablet -->
      <span class="nr-mobile-section-pill">
        {{ currentSectionLabel }}
      </span>

      <!-- Desktop Inline Navigation (>= 1180px) -->
      <nav class="nr-web-nav">
        <NuxtLink to="/dispatch" :class="{ active: activeSection === 'dispatch' }">
          <span>{{ bi('📅 Điều phối', '📅 配車・30日表', '📅 Dispatch') }}</span>
        </NuxtLink>

        <NuxtLink
          to="/morning-alerts"
          data-testid="nav_morning_alerts"
          :class="{ active: activeSection === 'morning-alerts' }"
        >
          <span>{{ bi('🚨 Cảnh báo sáng', '🚨 朝未出発アラート', '🚨 Morning Alerts') }}</span>
          <span
            v-if="morningAlertBadgeCount > 0"
            data-testid="badge_header_morning_alerts"
            class="ml-1 px-1.5 py-0.2 rounded-full bg-rose-600 text-white text-[10.5px] font-extrabold leading-tight shadow-xs animate-pulse"
          >
            {{ morningAlertBadgeCount > 99 ? '99+' : morningAlertBadgeCount }}
          </span>
        </NuxtLink>

        <NuxtLink to="/vehicles" :class="{ active: activeSection === 'vehicles' }">
          <span>{{ bi('🚘 Quản lý Xe', '🚘 車両管理', '🚘 Vehicle Mgmt') }}</span>
          <span
            v-if="inspectionDueCount > 0"
            data-testid="badge_header_inspection_due"
            class="ml-1 px-1.5 py-0.2 rounded-full bg-rose-600 text-white text-[10.5px] font-extrabold leading-tight"
            :title="bi('Số xe đã đến/quá hạn đăng kiểm', '車検期限到来・超過台数', 'Vehicles with due/overdue inspection')"
          >
            {{ inspectionDueCount }}
          </span>
          <span
            v-else-if="inspectionSoonCount > 0"
            data-testid="badge_header_inspection_soon"
            class="ml-1 px-1.5 py-0.2 rounded-full bg-amber-500 text-white text-[10.5px] font-extrabold leading-tight"
            :title="bi('Số xe sắp hết hạn đăng kiểm trong 30 ngày', '車検満了30日以内の車両数', 'Vehicles expiring within 30 days')"
          >
            {{ inspectionSoonCount }}
          </span>
        </NuxtLink>

        <NuxtLink to="/drivers" :class="{ active: activeSection === 'drivers' }">
          <span>{{ bi('👤 Quản lý Tài xế', '👤 運転手管理', '👤 Driver Mgmt') }}</span>
        </NuxtLink>

        <div class="nr-nav-dropdown" :class="{ open: openDrop === 'customer' }">
          <button
            type="button"
            class="nr-nav-trigger"
            :class="{ active: ['customers', 'contracts', 'customer-accounts'].includes(activeSection) }"
            @click.stop="toggleDrop('customer')"
          >
            <span>{{ bi('🏢 Quản lý Khách hàng', '🏢 顧客管理', '🏢 Customer Mgmt') }}</span>
            <span class="nr-nav-caret">▾</span>
          </button>
          <div v-if="openDrop === 'customer'" class="nr-nav-menu" role="menu">
            <NuxtLink to="/customers" :class="{ active: activeSection === 'customers' }" @click="closeAll">
              {{ bi('🏢 Quản lý khách hàng', '🏢 顧客管理', '🏢 Customer Management') }}
            </NuxtLink>
            <NuxtLink to="/contracts" :class="{ active: activeSection === 'contracts' }" @click="closeAll">
              {{ bi('📄 Quản lý hợp đồng', '📄 契約管理', '📄 Contract Management') }}
            </NuxtLink>
            <NuxtLink to="/customer-accounts" :class="{ active: activeSection === 'customer-accounts' }" @click="closeAll">
              {{ bi('🪪 Quản lý tài khoản khách hàng', '🪪 顧客アカウント管理', '🪪 Customer Account Mgmt') }}
            </NuxtLink>
          </div>
        </div>

        <div class="nr-nav-dropdown" :class="{ open: openDrop === 'admin' }">
          <button
            type="button"
            class="nr-nav-trigger"
            :class="{ active: ['branches', 'admin-accounts', 'app-versions', 'email-settings', 'map-settings'].includes(activeSection) }"
            @click.stop="toggleDrop('admin')"
          >
            <span>{{ bi('⚙️ Quản trị', '⚙️ 管理', '⚙️ Admin') }}</span>
            <span class="nr-nav-caret">▾</span>
          </button>
          <div v-if="openDrop === 'admin'" class="nr-nav-menu" role="menu">
            <NuxtLink to="/branches" :class="{ active: activeSection === 'branches' }" @click="closeAll">
              {{ bi('🗺️ Quản lý Chi nhánh', '🗺️ 拠点・チーム管理', '🗺️ Branch Management') }}
            </NuxtLink>
            <NuxtLink to="/admin-accounts" :class="{ active: activeSection === 'admin-accounts' }" @click="closeAll">
              {{ bi('👥 Quản lý Tài khoản Admin', '👥 管理者アカウント管理', '👥 Admin Accounts') }}
            </NuxtLink>
            <NuxtLink to="/app-versions" :class="{ active: activeSection === 'app-versions' }" @click="closeAll">
              {{ bi('📱 Quản lý Phiên bản App', '📱 アプリバージョン管理', '📱 App Version Master') }}
            </NuxtLink>
            <NuxtLink to="/email-settings" :class="{ active: activeSection === 'email-settings' }" @click="closeAll">
              {{ bi('📧 Cấu hình Email & SMTP', '📧 メール・SMTP設定', '📧 Email & SMTP Settings') }}
            </NuxtLink>
            <NuxtLink to="/map-settings" data-testid="nav_map_settings" :class="{ active: activeSection === 'map-settings' }" @click="closeAll">
              {{ bi('🧭 Cấu hình Bản đồ, GPS & Giao thông', '🧭 地図・GPS・渋滞設定', '🧭 Map, GPS & Traffic Engine') }}
            </NuxtLink>
          </div>
        </div>

        <NuxtLink to="/mileage" :class="{ active: activeSection === 'mileage' }">
          <span>{{ bi('📏 Đối soát Km', '📏 距離精算', '📏 Excess Km') }}</span>
        </NuxtLink>

        <NuxtLink
          to="/billing-reports"
          data-testid="nav_billing_reports"
          :class="{ active: activeSection === 'billing-reports' }"
        >
          <span>{{ bi('🧾 Báo cáo & Thanh toán', '🧾 稼働報告・請求書', '🧾 Activity & Billing') }}</span>
        </NuxtLink>

        <NuxtLink to="/chat" :class="{ active: activeSection === 'chat' }">
          <span>{{ bi('💬 Chat', '💬 チャット', '💬 Chat') }}</span>
          <span
            v-if="chatUnreadCount > 0"
            data-testid="badge_header_chat_unread"
            class="ml-1 px-1.5 py-0.2 rounded-full bg-red-500 text-white text-[10.5px] font-extrabold leading-tight"
          >
            {{ chatUnreadCount > 99 ? '99+' : chatUnreadCount }}
          </span>
        </NuxtLink>
      </nav>

      <div class="nr-web-right">
        <div class="nr-notif-wrap">
          <button
            type="button"
            class="nr-notif-btn"
            data-testid="btn_notif_bell"
            :title="bi('Thông báo', 'お知らせ', 'Notifications')"
            @click.stop="toggleNotif"
          >
            <span>🔔</span>
            <span v-if="unreadCount > 0" class="nr-notif-badge">{{ unreadCount }}</span>
          </button>

          <div v-if="notifOpen" class="nr-notif-panel" data-testid="pnl_notifications" @click.stop>
            <div class="nr-notif-head">
              <span>{{ bi('Thông báo', 'お知らせ', 'Notifications') }}</span>
              <div class="flex items-center gap-1.5">
                <button
                  type="button"
                  data-testid="btn_toggle_alert_sound"
                  class="px-2 py-0.5 rounded-md border border-[#CBD5E1] bg-white text-[#334155] text-[11px] font-bold cursor-pointer hover:bg-[#F8FAFC]"
                  :title="bi('Bật / Tắt âm thanh thông báo', '通知音のオン/オフ', 'Toggle alert sound')"
                  @click="toggleNoriAlertSound()"
                >
                  {{ soundEnabledRef ? '🔊' : '🔇' }}
                </button>
                <span class="badge" :class="unreadCount > 0 ? 'danger' : 'info'">
                  {{ unreadCount > 0 ? bi(`${unreadCount} chưa đọc`, `未読 ${unreadCount}件`, `${unreadCount} unread`) : bi('Đã đọc hết', 'すべて既読', 'All read') }}
                </span>
                <button
                  type="button"
                  class="sm:hidden w-6 h-6 rounded-md border border-[#CBD5E1] bg-white text-[#475569] text-xs font-bold grid place-items-center cursor-pointer"
                  aria-label="Close notifications"
                  @click="notifOpen = false"
                >
                  ✕
                </button>
              </div>
            </div>
            <div class="nr-notif-tabs">
              <button type="button" class="nr-notif-tab" :class="{ active: notifTab === 'all' }" @click="setNotifTab('all')">
                {{ bi('Tất cả', 'すべて', 'All') }} ({{ totalAllCount }})
              </button>
              <button type="button" class="nr-notif-tab" :class="{ active: notifTab === 'unread' }" @click="setNotifTab('unread')">
                {{ bi('Chưa đọc', '未読', 'Unread') }} ({{ unreadCount }})
              </button>
              <button type="button" class="nr-notif-tab" :class="{ active: notifTab === 'read' }" @click="setNotifTab('read')">
                {{ bi('Đã đọc', '既読', 'Read') }} ({{ readCount }})
              </button>
              <button v-if="unreadCount > 0" type="button" class="nr-notif-markall" @click="markAllRead">
                ✓ {{ bi('Đọc tất cả', 'すべて既読', 'Mark all read') }}
              </button>
            </div>
            <div class="nr-notif-list">
              <div v-if="!notifItems.length" class="nr-notif-empty">
                {{ bi('Không có thông báo nào.', 'お知らせはありません。', 'No notifications.') }}
              </div>
              <NuxtLink
                v-for="item in notifItems"
                :key="item.id"
                :to="item.target_route || '/dispatch'"
                class="nr-notif-item"
                :class="item.is_read ? 'read' : 'unread'"
                @click="onClickNotif(item.id)"
              >
                <span class="ico">{{ notifIcon(item.notif_type) }}</span>
                <div class="flex-1 min-w-0">
                  <div class="ttl">
                    <span>{{ tri(item, 'title') }}</span>
                    <span class="badge" :class="notifBadgeClass(item.notif_type)">{{ notifBadgeLabel(item.notif_type) }}</span>
                  </div>
                  <div class="dsc">{{ tri(item, 'desc') }}</div>
                  <div class="mt-1 flex items-center gap-1.5 text-[10.5px] font-bold">
                    <span v-if="!item.is_read" class="text-[#1D4ED8]">
                      ● {{ bi('Chưa đọc', '未読', 'Unread') }}
                    </span>
                    <span v-else class="text-[#059669]">
                      ✓✓ {{ item.read_time_vn
                        ? bi(`Đã đọc lúc ${item.read_time_vn}`, `${item.read_time_vn} に既読`, `Read at ${item.read_time_vn}`)
                        : bi('Đã đọc', '既読', 'Read') }}
                    </span>
                  </div>
                </div>
                <span v-if="!item.is_read" class="nr-notif-dot" />
              </NuxtLink>
            </div>
            <div class="nr-notif-foot flex flex-col gap-1.5">
              <button
                v-if="morningAlertBadgeCount > 0"
                type="button"
                data-testid="btn_notif_open_morning_drawer"
                class="w-full px-2.5 py-1.5 rounded-lg bg-rose-50 hover:bg-rose-100 border border-rose-200 text-rose-800 text-[12px] font-extrabold cursor-pointer text-left transition-colors"
                @click="closeAll(); openMorningAlertDrawer()"
              >
                🚨 {{ bi(`Xử lý nhanh Cảnh báo sáng (${morningAlertBadgeCount}) ➔`, `朝アラート迅速対応 (${morningAlertBadgeCount}件) ➔`, `Quick Triage Morning Alerts (${morningAlertBadgeCount}) ➔`) }}
              </button>
              <NuxtLink to="/drivers?tab=leave" @click="closeAll">
                📅 {{ bi('Xem toàn bộ Lịch nghỉ trong tháng ➔', '月間休暇スケジュール一覧を見る ➔', 'View Full Monthly Leave Schedule ➔') }}
              </NuxtLink>
            </div>
          </div>
        </div>

        <select
          class="nr-lang-select"
          aria-label="Language"
          :value="lang"
          @change="onLangSelect"
        >
          <option value="vi">🇻🇳 Tiếng Việt</option>
          <option value="ja">🇯🇵 日本語</option>
          <option value="en">🇬🇧 English</option>
        </select>

        <NuxtLink
          :to="settingsLink"
          class="btn btn-sm nr-header-action-desktop"
          :class="activeSection === 'settings' ? '!bg-white !text-[#1E3A8A] !border-white/30' : '!bg-white/16 !text-white !border-white/30'"
        >
          {{ bi('⚙️ Ngôn ngữ & MK', '⚙️ 言語・設定', '⚙️ Language & PW') }}
        </NuxtLink>

        <button
          type="button"
          class="btn btn-sm !bg-transparent !border-white/45 !text-white nr-header-action-desktop"
          @click="onLogout"
        >
          {{ bi('Đăng xuất', 'ログアウト', 'Sign Out') }}
        </button>
      </div>
    </div>

    <!-- Mobile & Tablet Slide-Over Navigation Drawer (< 1180px) -->
    <div
      v-if="mobileMenuOpen"
      class="nr-drawer-backdrop"
      data-testid="dlg_mobile_drawer"
      @click.self="closeAll"
    >
      <aside class="nr-drawer" role="dialog" aria-modal="true" @click.stop>
        <div class="nr-drawer-head">
          <div class="flex items-center gap-2.5 min-w-0">
            <img :src="adminLogoUrl" alt="NORI Control" class="nr-logo-img">
            <div class="min-w-0">
              <div class="font-extrabold text-[15px] text-white leading-tight">
                NORI Control
              </div>
              <div class="text-[11.5px] text-blue-100 truncate">
                {{ adminDisplayName }}
              </div>
            </div>
          </div>
          <button
            type="button"
            class="nr-drawer-close"
            aria-label="Close navigation"
            @click="closeAll"
          >
            ✕
          </button>
        </div>

        <div class="nr-drawer-body">
          <div class="nr-drawer-group">
            <div class="nr-drawer-group-title">
              {{ bi('Điều hành & Vận tải', '配車・運行オペレーション', 'Dispatch & Operations') }}
            </div>
            <NuxtLink to="/dispatch" class="nr-drawer-link" :class="{ active: activeSection === 'dispatch' }" @click="closeAll">
              <span>📅</span>
              <span>{{ bi('Điều phối Lịch chạy', '配車・30日表', 'Dispatch Schedule') }}</span>
            </NuxtLink>
            <NuxtLink to="/morning-alerts" class="nr-drawer-link" :class="{ active: activeSection === 'morning-alerts' }" @click="closeAll">
              <span>🚨</span>
              <span class="flex-1">{{ bi('Cảnh báo Buổi sáng (5:00 · 15p)', '朝未出発アラート（5:00〜）', 'Morning No-Show Alerts') }}</span>
              <span
                v-if="morningAlertBadgeCount > 0"
                class="px-1.5 py-0.5 rounded-full bg-rose-600 text-white text-[10.5px] font-extrabold"
              >
                {{ morningAlertBadgeCount > 99 ? '99+' : morningAlertBadgeCount }}
              </span>
            </NuxtLink>
            <NuxtLink to="/vehicles" class="nr-drawer-link" :class="{ active: activeSection === 'vehicles' }" @click="closeAll">
              <span>🚘</span>
              <span>{{ bi('Quản lý Xe', '車両管理', 'Vehicle Management') }}</span>
            </NuxtLink>
            <NuxtLink to="/drivers" class="nr-drawer-link" :class="{ active: activeSection === 'drivers' }" @click="closeAll">
              <span>👤</span>
              <span>{{ bi('Quản lý Tài xế', '運転手管理', 'Driver Management') }}</span>
            </NuxtLink>
            <NuxtLink to="/mileage" class="nr-drawer-link" :class="{ active: activeSection === 'mileage' }" @click="closeAll">
              <span>📏</span>
              <span>{{ bi('Đối soát Km GPS', '距離精算', 'Excess Km Settlement') }}</span>
            </NuxtLink>
            <NuxtLink to="/billing-reports" class="nr-drawer-link" :class="{ active: activeSection === 'billing-reports' }" @click="closeAll">
              <span>🧾</span>
              <span>{{ bi('Báo cáo Hoạt động Xe & Thanh toán', '車両稼働報告・請求書出力', 'Vehicle Activity & Billing Reports') }}</span>
            </NuxtLink>
            <NuxtLink to="/chat" class="nr-drawer-link" :class="{ active: activeSection === 'chat' }" @click="closeAll">
              <span>💬</span>
              <span class="flex-1">{{ bi('Trung tâm Tin nhắn', 'チャット', 'Message Center') }}</span>
              <span
                v-if="chatUnreadCount > 0"
                class="px-1.5 py-0.5 rounded-full bg-red-500 text-white text-[10.5px] font-extrabold"
              >
                {{ chatUnreadCount > 99 ? '99+' : chatUnreadCount }}
              </span>
            </NuxtLink>
          </div>

          <div class="nr-drawer-group">
            <div class="nr-drawer-group-title">
              {{ bi('Khách hàng & Hợp đồng', '顧客・契約管理', 'Customers & Contracts') }}
            </div>
            <NuxtLink to="/customers" class="nr-drawer-link" :class="{ active: activeSection === 'customers' }" @click="closeAll">
              <span>🏢</span>
              <span>{{ bi('Quản lý Khách hàng', '顧客管理', 'Customer Management') }}</span>
            </NuxtLink>
            <NuxtLink to="/contracts" class="nr-drawer-link" :class="{ active: activeSection === 'contracts' }" @click="closeAll">
              <span>📄</span>
              <span>{{ bi('Quản lý Hợp đồng', '契約管理', 'Contract Management') }}</span>
            </NuxtLink>
            <NuxtLink to="/customer-accounts" class="nr-drawer-link" :class="{ active: activeSection === 'customer-accounts' }" @click="closeAll">
              <span>🪪</span>
              <span>{{ bi('Tài khoản Khách hàng', '顧客アカウント管理', 'Customer Accounts') }}</span>
            </NuxtLink>
          </div>

          <div class="nr-drawer-group">
            <div class="nr-drawer-group-title">
              {{ bi('Quản trị Hệ thống', 'システム管理', 'System Administration') }}
            </div>
            <NuxtLink to="/branches" class="nr-drawer-link" :class="{ active: activeSection === 'branches' }" @click="closeAll">
              <span>🗺️</span>
              <span>{{ bi('Quản lý Chi nhánh', '拠点・チーム管理', 'Branch Management') }}</span>
            </NuxtLink>
            <NuxtLink to="/admin-accounts" class="nr-drawer-link" :class="{ active: activeSection === 'admin-accounts' }" @click="closeAll">
              <span>👥</span>
              <span>{{ bi('Tài khoản Admin', '管理者アカウント管理', 'Admin Accounts') }}</span>
            </NuxtLink>
            <NuxtLink to="/app-versions" class="nr-drawer-link" :class="{ active: activeSection === 'app-versions' }" @click="closeAll">
              <span>📱</span>
              <span>{{ bi('Quản lý Phiên bản App', 'アプリバージョン管理', 'App Version Master') }}</span>
            </NuxtLink>
            <NuxtLink to="/email-settings" class="nr-drawer-link" :class="{ active: activeSection === 'email-settings' }" @click="closeAll">
              <span>📧</span>
              <span>{{ bi('Cấu hình Email & SMTP', 'メール・SMTP設定', 'Email & SMTP Settings') }}</span>
            </NuxtLink>
            <NuxtLink to="/map-settings" class="nr-drawer-link" :class="{ active: activeSection === 'map-settings' }" @click="closeAll">
              <span>🧭</span>
              <span>{{ bi('Cấu hình Bản đồ, GPS & Giao thông', '地図・GPS・渋滞設定', 'Map, GPS & Traffic Engine') }}</span>
            </NuxtLink>
          </div>
        </div>

        <div class="nr-drawer-foot">
          <NuxtLink
            :to="settingsLink"
            class="btn btn-sm flex-1"
            :class="activeSection === 'settings' ? 'btn-primary' : ''"
            @click="closeAll"
          >
            {{ bi('⚙️ Cài đặt & MK', '⚙️ 言語・設定', '⚙️ Settings & PW') }}
          </NuxtLink>
          <button
            type="button"
            class="btn btn-sm btn-danger"
            @click="onLogout"
          >
            {{ bi('Đăng xuất', 'ログアウト', 'Sign Out') }}
          </button>
        </div>
      </aside>
    </div>
  </header>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import type { NoriLang } from '~/types/nori'
import {
  isMorningPopupSnoozed,
  morningDrawerOpenRef,
  openMorningAlertDrawer,
  snoozeMorningAlertPopups
} from '~/composables/useMorningAlertTriage'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, authAccountRef, buildQuery, markLocalSyncActivity, wsConnectedRef } from '~/lib/noriApi'
import {
  initNoriAlertSound,
  playChatChime,
  playSystemAlertChime,
  soundEnabledRef,
  toggleNoriAlertSound
} from '~/lib/noriSound'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'

interface WebNotifDto {
  id: string
  notif_type: string
  title_vi: string
  title_ja: string
  title_en: string
  desc_vi: string
  desc_ja: string
  desc_en: string
  target_route: string
  is_read: boolean
  read_at?: string | null
  read_time_vn?: string | null
}

const route = useRoute()
const router = useRouter()
const { bi, tri, lang, setLang, logoutWeb, toast } = useNori()

const headerRef = ref<HTMLElement | null>(null)
const openDrop = ref<'customer' | 'admin' | null>(null)
const notifOpen = ref(false)
const mobileMenuOpen = ref(false)
const notifTab = ref<'all' | 'unread' | 'read'>('all')
const chatUnreadCount = ref(0)
const morningAlertBadgeCount = ref(0)
const inspectionDueCount = ref(0)
const inspectionSoonCount = ref(0)

const notifItems = ref<WebNotifDto[]>([])
const unreadCount = ref(0)
const totalAllCount = ref(0)
const readCount = ref(0)
let hasLoadedInitialNotifs = false

const activeSection = computed(() => {
  const seg = route.path.split('/').filter(Boolean)[0] || 'dispatch'
  return seg.toLowerCase()
})

const adminDisplayName = computed(() => {
  const acc = authAccountRef.value
  if (!acc) return 'ADMIN-01'
  return acc.login_id ? `${acc.full_name} · ${acc.login_id}` : acc.full_name
})

const currentSectionLabel = computed(() => {
  switch (activeSection.value) {
    case 'dispatch':
      return bi('📅 Điều phối', '📅 配車表', '📅 Dispatch')
    case 'morning-alerts':
      return bi('🚨 Cảnh báo sáng', '🚨 朝アラート', '🚨 Morning Alerts')
    case 'vehicles':
      return bi('🚘 Quản lý Xe', '🚘 車両管理', '🚘 Vehicles')
    case 'drivers':
      return bi('👤 Tài xế', '👤 運転手', '👤 Drivers')
    case 'customers':
      return bi('🏢 Khách hàng', '🏢 顧客管理', '🏢 Customers')
    case 'contracts':
      return bi('📄 Hợp đồng', '📄 契約管理', '📄 Contracts')
    case 'customer-accounts':
      return bi('🪪 TK Khách hàng', '🪪 顧客アカウント', '🪪 Customer Accts')
    case 'branches':
      return bi('🗺️ Chi nhánh', '🗺️ 拠点管理', '🗺️ Branches')
    case 'admin-accounts':
      return bi('👥 TK Admin', '👥 管理者', '👥 Admins')
    case 'app-versions':
      return bi('📱 Phiên bản App', '📱 アプリ版管理', '📱 App Versions')
    case 'map-settings':
      return bi('🧭 Cấu hình Bản đồ & GPS', '🧭 地図・GPS設定', '🧭 Map & GPS Engine')
    case 'email-settings':
      return bi('📧 Email & SMTP', '📧 メール・SMTP', '📧 Email & SMTP')
    case 'mileage':
      return bi('📏 Đối soát Km', '📏 距離精算', '📏 Mileage')
    case 'billing-reports':
      return bi('🧾 Báo cáo & Thanh toán', '🧾 稼働報告・請求書', '🧾 Activity & Billing')
    case 'chat':
      return bi('💬 Tin nhắn', '💬 チャット', '💬 Chat')
    case 'settings':
      return bi('⚙️ Cài đặt', '⚙️ 設定', '⚙️ Settings')
    default:
      return bi('📅 Điều phối', '📅 配車表', '📅 Dispatch')
  }
})

const settingsLink = computed(() => {
  if (activeSection.value === 'settings') {
    return { path: '/settings', query: route.query }
  }
  return { path: '/settings', query: { from: route.fullPath } }
})

function syncBodyScrollLock(locked: boolean): void {
  if (!import.meta.client) return
  document.body.style.overflow = locked ? 'hidden' : ''
}

watch(mobileMenuOpen, (open) => {
  syncBodyScrollLock(open)
})

watch(
  () => route.fullPath,
  () => {
    closeAll()
  }
)

function notifIcon(type: string): string {
  switch (type.toUpperCase()) {
    case 'MORNING_ALERT':
      return '🚨'
    case 'INSPECTION_EXPIRY':
      return '🪪'
    case 'SUB_REMINDER':
    case 'OVER_KM':
      return '⚠️'
    case 'NEW_BOOKING':
      return '📨'
    case 'CORP_PENDING':
      return '🏢'
    case 'TRIP_STATUS':
      return '🚘'
    case 'DRIVER_LEAVE':
      return '🟠'
    case 'VEHICLE_MAINT':
      return '🔴'
    case 'MONTHLY_OFF':
      return '🏖️'
    case 'CUSTOMER_CALENDAR':
      return '📅'
    default:
      return '🔔'
  }
}

function notifBadgeClass(type: string): string {
  switch (type.toUpperCase()) {
    case 'MORNING_ALERT':
    case 'INSPECTION_EXPIRY':
    case 'SUB_REMINDER':
    case 'VEHICLE_MAINT':
    case 'OVER_KM':
      return 'danger'
    case 'DRIVER_LEAVE':
    case 'CORP_PENDING':
      return 'orange'
    case 'MONTHLY_OFF':
    case 'TRIP_STATUS':
      return 'teal'
    default:
      return 'info'
  }
}

function notifBadgeLabel(type: string): string {
  switch (type.toUpperCase()) {
    case 'MORNING_ALERT':
      return bi('Cảnh báo sáng', '朝アラート', 'Morning Alert')
    case 'INSPECTION_EXPIRY':
      return bi('Hạn đăng kiểm', '車検期限', 'Inspection')
    case 'SUB_REMINDER':
      return bi('Nhắc xe BU', '代替車催促', 'BU Reminder')
    case 'NEW_BOOKING':
      return bi('Yêu cầu mới', '新規依頼', 'New Request')
    case 'CORP_PENDING':
      return bi('Chờ KH duyệt', '企業承認待', 'Corp Approval')
    case 'TRIP_STATUS':
      return bi('Tiến độ chuyến', '運行状況', 'Trip Progress')
    case 'OVER_KM':
      return bi('Vượt Km', '距離超過', 'Over Km')
    case 'DRIVER_LEAVE':
      return bi('Lịch nghỉ TX', '運転手休暇', 'Driver Leave')
    case 'VEHICLE_MAINT':
      return bi('Bảo dưỡng xe', '車両整備', 'Maintenance')
    case 'MONTHLY_OFF':
      return bi('Xe tháng nghỉ', '月極運休', 'Monthly Off')
    case 'CUSTOMER_CALENDAR':
      return bi('Lịch KH', '顧客予定', 'Customer Plan')
    default:
      return bi('Hệ thống', 'システム', 'System')
  }
}

let lastRealtimeChimeAt = 0
let headerPollTimer: ReturnType<typeof setInterval> | null = null

async function loadNotifications(silent = false): Promise<void> {
  try {
    const qs = buildQuery({
      filter: notifTab.value,
      page: 1,
      per_page: 20
    })
    const { status, envelope } = await apiRequest<{
      unread_count: number
      total_all: number
      read_count: number
      items: WebNotifDto[]
    }>(`/notifications${qs}`, { silent })
    if (status === 200 && envelope.ok && envelope.data) {
      const prevUnread = unreadCount.value
      unreadCount.value = envelope.data.unread_count
      totalAllCount.value = envelope.data.total_all
      readCount.value = envelope.data.read_count
      notifItems.value = envelope.data.items
      if (
        hasLoadedInitialNotifs
        && envelope.data.unread_count > prevUnread
        && Date.now() - lastRealtimeChimeAt > 2500
      ) {
        lastRealtimeChimeAt = Date.now()
        playSystemAlertChime()
      }
      hasLoadedInitialNotifs = true
    }
  } catch {
    // handled by apiRequest
  }
}

function setNotifTab(tab: 'all' | 'unread' | 'read'): void {
  notifTab.value = tab
  void loadNotifications()
}

function closeAll(): void {
  openDrop.value = null
  notifOpen.value = false
  mobileMenuOpen.value = false
}

function toggleMobileMenu(): void {
  openDrop.value = null
  notifOpen.value = false
  mobileMenuOpen.value = !mobileMenuOpen.value
}

function toggleDrop(which: 'customer' | 'admin'): void {
  notifOpen.value = false
  mobileMenuOpen.value = false
  openDrop.value = openDrop.value === which ? null : which
}

function toggleNotif(): void {
  openDrop.value = null
  mobileMenuOpen.value = false
  notifOpen.value = !notifOpen.value
  if (notifOpen.value) {
    void loadNotifications()
  }
}

async function onClickNotif(id: string): Promise<void> {
  closeAll()
  try {
    markLocalSyncActivity()
    await apiRequest(`/notifications/${encodeURIComponent(id)}/read`, { method: 'PATCH' })
    await loadNotifications()
  } catch {
    // ignore
  }
}

async function markAllRead(): Promise<void> {
  try {
    markLocalSyncActivity()
    await apiRequest('/notifications/read-all', { method: 'POST' })
    await loadNotifications()
  } catch {
    // ignore
  }
}

function onLangSelect(e: Event): void {
  const target = e.target as HTMLSelectElement
  setLang(target.value as NoriLang)
}

function onLogout(): void {
  closeAll()
  logoutWeb()
  void router.push('/login')
}

function handleDocClick(e: MouseEvent): void {
  if (headerRef.value && !headerRef.value.contains(e.target as Node)) {
    closeAll()
  }
}

function handleEsc(e: KeyboardEvent): void {
  if (e.key === 'Escape') closeAll()
}

async function loadChatUnreadCount(silent = true): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{
      unread_count: number
      unread_rooms?: number
    }>('/chat/unread-count', { silent })
    if (status === 200 && envelope.ok && envelope.data) {
      chatUnreadCount.value = Number(envelope.data.unread_count) || 0
    }
  } catch {
    // ignore
  }
}

async function loadMorningAlertBadgeCount(silent = true): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{
      unread_total_today?: number
      pending_call_today?: number
    }>('/morning-alerts', { silent })
    if (status === 200 && envelope.ok && envelope.data) {
      const unread = Number(envelope.data.unread_total_today) || 0
      const pending = Number(envelope.data.pending_call_today) || 0
      morningAlertBadgeCount.value = Math.max(unread, pending)
    }
  } catch {
    // ignore
  }
}

async function loadVehicleInspectionBadgeCount(silent = true): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{
      inspection_due_count?: number
      inspection_soon_count?: number
    }>('/vehicles?page=1&per_page=1', { silent })
    if (status === 200 && envelope.ok && envelope.data) {
      inspectionDueCount.value = Number(envelope.data.inspection_due_count) || 0
      inspectionSoonCount.value = Number(envelope.data.inspection_soon_count) || 0
    }
  } catch {
    // ignore
  }
}

watch(
  () => route.path,
  () => {
    void loadChatUnreadCount(true)
    void loadMorningAlertBadgeCount(true)
    void loadVehicleInspectionBadgeCount(true)
  }
)

onMounted(() => {
  initNoriAlertSound()
  document.addEventListener('click', handleDocClick)
  document.addEventListener('keydown', handleEsc)
  void loadNotifications(true)
  void loadChatUnreadCount(true)
  void loadMorningAlertBadgeCount(true)
  void loadVehicleInspectionBadgeCount(true)
  // Fallback polling runs ONLY when WebSocket is temporarily disconnected
  headerPollTimer = setInterval(() => {
    if (
      !wsConnectedRef.value
      && typeof document !== 'undefined'
      && document.visibilityState === 'visible'
    ) {
      void loadNotifications(true)
      void loadChatUnreadCount(true)
      void loadMorningAlertBadgeCount(true)
      void loadVehicleInspectionBadgeCount(true)
    }
  }, 45000)
})

onBeforeUnmount(() => {
  if (headerPollTimer) {
    clearInterval(headerPollTimer)
    headerPollTimer = null
  }
  syncBodyScrollLock(false)
  document.removeEventListener('click', handleDocClick)
  document.removeEventListener('keydown', handleEsc)
})

onNoriRealtime(
  ['notifications', 'notifReadIds', 'bookings', 'drivers', 'vehicles', 'monthlyOffPool', 'subReminders', 'mileageLogs'],
  (evt) => {
    if (evt.event === 'NotificationCreated') {
      const ntype = (evt.notif_type || 'SYSTEM').toUpperCase()
      // Morning alerts already have their own dedicated coalesced digest handler below
      if (ntype !== 'MORNING_ALERT') {
        if (Date.now() - lastRealtimeChimeAt > 10000) {
          lastRealtimeChimeAt = Date.now()
          playSystemAlertChime()
        }
        if (evt.title_vi) {
          const isWarn = ['SUB_REMINDER', 'VEHICLE_MAINT', 'INSPECTION_EXPIRY', 'DRIVER_LEAVE', 'OVER_KM', 'CORP_PENDING'].includes(ntype)
          const fallbackRoute = ntype === 'CUSTOMER_CALENDAR' ? '/dispatch?view=cus_calendar' : '/dispatch'
          const targetRoute = evt.target_route || fallbackRoute
          toast(`${notifIcon(ntype)} ${evt.title_vi}`, isWarn ? 'Warning' : 'Info', undefined, {
            groupKey: `notif:${ntype}`,
            actionLabel: bi('🔍 Xem chi tiết', '🔍 詳細へ', '🔍 View Details'),
            onAction: () => {
              void router.push(targetRoute)
            }
          })
        }
      }
    }
    void loadNotifications(true)
    void loadVehicleInspectionBadgeCount(true)
  }
)

onNoriRealtime(['morning_alerts'], (evt) => {
  void loadMorningAlertBadgeCount(true)
  if (evt.event === 'MorningAlertCreated') {
    if (
      route.path.startsWith('/morning-alerts')
      || morningDrawerOpenRef.value
      || isMorningPopupSnoozed()
    ) {
      return
    }
    if (Date.now() - lastRealtimeChimeAt > 15000) {
      lastRealtimeChimeAt = Date.now()
      playSystemAlertChime()
    }
    const slot = evt.check_slot || '05:00'
    const plate = evt.plate_no || '—'
    const drv = evt.driver_name || bi('Tài xế', '運転手', 'Driver')
    const ptime = evt.pickup_time || ''
    const alertId = evt.alert_id || `${plate}-${ptime}`
    const alertDate = evt.alert_date || undefined

    toast(
      bi(
        'Tài xế chưa thay đổi thời gian tới điểm hẹn — bấm Chi tiết để gọi & xử lý nhanh.',
        '初回迎車地点への到着予想時間が未変化です。詳細から架電・対応してください。',
        'Driver ETA to pickup unchanged — click Details to call & resolve.'
      ),
      'Warning',
      undefined,
      {
        groupKey: 'morning_alerts_digest',
        title: bi(
          `🚨 Cảnh báo sáng (${slot})`,
          `🚨 朝未出発アラート (${slot})`,
          `🚨 Morning Alert (${slot})`
        ),
        subItem: {
          id: alertId,
          label: `🚘 ${plate} · ${drv}`,
          meta: ptime ? bi(`Hẹn ${ptime}`, `迎車 ${ptime}`, `Pickup ${ptime}`) : undefined
        },
        actionLabel: bi('🔍 Chi tiết & Xử lý', '🔍 詳細・対応', '🔍 Details & Resolve'),
        onAction: () => {
          openMorningAlertDrawer({ alertId: evt.alert_id, date: alertDate })
        },
        secondaryActionLabel: bi('🔕 Tạm ẩn 30p', '🔕 30分停止', '🔕 Snooze 30m'),
        onSecondaryAction: () => {
          snoozeMorningAlertPopups(30)
        },
        durationMs: 9000
      }
    )
  }
})

onNoriRealtime(['chat'], (evt) => {
  void loadChatUnreadCount(true)
  if (
    evt.event === 'ChatMessage'
    && evt.sender_role
    && evt.sender_role !== 'ADMIN'
  ) {
    playChatChime()
    if (!route.path.startsWith('/chat')) {
      const sender = evt.sender_name || (evt.sender_role === 'DRV' ? 'Tài xế' : 'Khách hàng')
      const preview = evt.translations?.[lang.value] || evt.orig_text || ''
      const shortPreview = preview.length > 72 ? `${preview.slice(0, 72)}...` : preview
      const targetRoomId = evt.room_id || ''
      toast(`💬 ${sender}: ${shortPreview}`, 'Info', undefined, {
        groupKey: `chat:${targetRoomId || 'inbox'}`,
        actionLabel: bi('💬 Mở chat', '💬 開く', '💬 Open Chat'),
        onAction: () => {
          void router.push({
            path: '/chat',
            query: targetRoomId ? { room_id: targetRoomId } : {}
          })
        }
      })
    }
  }
})
</script>
