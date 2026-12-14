<template>
  <header ref="headerRef" class="nr-web-header">
    <div class="nr-web-header-inner">
      <NuxtLink class="nr-logo" to="/dispatch">
        <span class="nr-logo-mark">N</span>
        <span>NORI</span>
      </NuxtLink>

      <nav class="nr-web-nav">
        <NuxtLink to="/dispatch" :class="{ active: activeSection === 'dispatch' }">
          <span>{{ bi('📅 Điều phối', '📅 配車・30日表', '📅 Dispatch') }}</span>
        </NuxtLink>

        <NuxtLink to="/vehicles" :class="{ active: activeSection === 'vehicles' }">
          <span>{{ bi('🚘 Quản lý Xe', '🚘 車両管理', '🚘 Vehicle Mgmt') }}</span>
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
            :class="{ active: ['branches', 'admin-accounts', 'app-versions'].includes(activeSection) }"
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
          </div>
        </div>

        <NuxtLink to="/mileage" :class="{ active: activeSection === 'mileage' }">
          <span>{{ bi('📏 Đối soát Km', '📏 距離精算', '📏 Excess Km') }}</span>
        </NuxtLink>

        <NuxtLink to="/chat" :class="{ active: activeSection === 'chat' }">
          <span>{{ bi('💬 Chat', '💬 チャット', '💬 Chat') }}</span>
        </NuxtLink>
      </nav>

      <div class="nr-web-right">
        <div class="nr-notif-wrap">
          <button
            type="button"
            class="nr-notif-btn"
            :title="bi('Thông báo', 'お知らせ', 'Notifications')"
            @click.stop="toggleNotif"
          >
            <span>🔔</span>
            <span v-if="unreadCount > 0" class="nr-notif-badge">{{ unreadCount }}</span>
          </button>

          <div v-if="notifOpen" class="nr-notif-panel" @click.stop>
            <div class="nr-notif-head">
              <span>{{ bi('Thông báo', 'お知らせ', 'Notifications') }}</span>
              <span class="badge" :class="unreadCount > 0 ? 'danger' : 'info'">
                {{ unreadCount > 0 ? bi(`${unreadCount} chưa đọc`, `未読 ${unreadCount}件`, `${unreadCount} unread`) : bi('Đã đọc hết', 'すべて既読', 'All read') }}
              </span>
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
                </div>
                <span v-if="!item.is_read" class="nr-notif-dot" />
              </NuxtLink>
            </div>
            <div class="nr-notif-foot">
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
          class="btn btn-sm"
          :class="activeSection === 'settings' ? '!bg-white !text-[#1E3A8A] !border-white/30' : '!bg-white/16 !text-white !border-white/30'"
        >
          {{ bi('⚙️ Ngôn ngữ & MK', '⚙️ 言語・設定', '⚙️ Language & PW') }}
        </NuxtLink>

        <button
          type="button"
          class="btn btn-sm !bg-transparent !border-white/45 !text-white"
          @click="onLogout"
        >
          {{ bi('Đăng xuất', 'ログアウト', 'Sign Out') }}
        </button>
      </div>
    </div>
  </header>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import type { NoriLang } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'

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
}

const route = useRoute()
const router = useRouter()
const { bi, tri, lang, setLang, logoutWeb } = useNori()

const headerRef = ref<HTMLElement | null>(null)
const openDrop = ref<'customer' | 'admin' | null>(null)
const notifOpen = ref(false)
const notifTab = ref<'all' | 'unread' | 'read'>('all')

const notifItems = ref<WebNotifDto[]>([])
const unreadCount = ref(0)
const totalAllCount = ref(0)
const readCount = ref(0)

const activeSection = computed(() => {
  const seg = route.path.split('/').filter(Boolean)[0] || 'dispatch'
  return seg.toLowerCase()
})

const settingsLink = computed(() => {
  if (activeSection.value === 'settings') {
    return { path: '/settings', query: route.query }
  }
  return { path: '/settings', query: { from: route.fullPath } }
})

function notifIcon(type: string): string {
  switch (type.toUpperCase()) {
    case 'SUB_REMINDER':
      return '⚠️'
    case 'NEW_BOOKING':
      return '📨'
    case 'DRIVER_LEAVE':
      return '🟠'
    case 'VEHICLE_MAINT':
      return '🔴'
    case 'MONTHLY_OFF':
      return '🏖️'
    default:
      return '🔔'
  }
}

function notifBadgeClass(type: string): string {
  switch (type.toUpperCase()) {
    case 'SUB_REMINDER':
    case 'VEHICLE_MAINT':
      return 'danger'
    case 'DRIVER_LEAVE':
      return 'orange'
    case 'MONTHLY_OFF':
      return 'teal'
    default:
      return 'info'
  }
}

function notifBadgeLabel(type: string): string {
  switch (type.toUpperCase()) {
    case 'SUB_REMINDER':
      return bi('Nhắc xe BU', '代替車催促', 'BU Reminder')
    case 'NEW_BOOKING':
      return bi('Yêu cầu mới', '新規依頼', 'New Request')
    case 'DRIVER_LEAVE':
      return bi('Lịch nghỉ TX', '運転手休暇', 'Driver Leave')
    case 'VEHICLE_MAINT':
      return bi('Bảo dưỡng xe', '車両整備', 'Maintenance')
    case 'MONTHLY_OFF':
      return bi('Xe tháng nghỉ', '月極運休', 'Monthly Off')
    default:
      return bi('Hệ thống', 'システム', 'System')
  }
}

async function loadNotifications(): Promise<void> {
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
    }>(`/notifications${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      unreadCount.value = envelope.data.unread_count
      totalAllCount.value = envelope.data.total_all
      readCount.value = envelope.data.read_count
      notifItems.value = envelope.data.items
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
}

function toggleDrop(which: 'customer' | 'admin'): void {
  notifOpen.value = false
  openDrop.value = openDrop.value === which ? null : which
}

function toggleNotif(): void {
  openDrop.value = null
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

onMounted(() => {
  document.addEventListener('click', handleDocClick)
  document.addEventListener('keydown', handleEsc)
  void loadNotifications()
})

onBeforeUnmount(() => {
  document.removeEventListener('click', handleDocClick)
  document.removeEventListener('keydown', handleEsc)
})

onNoriRealtime(
  ['notifications', 'notifReadIds', 'bookings', 'drivers', 'vehicles', 'monthlyOffPool', 'subReminders'],
  () => {
    void loadNotifications()
  }
)
</script>
