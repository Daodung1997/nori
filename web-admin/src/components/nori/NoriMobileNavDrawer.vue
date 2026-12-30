<template>
  <div
    v-if="open"
    class="nr-drawer-backdrop"
    data-testid="dlg_mobile_drawer"
    @click.self="emit('close')"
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
          @click="emit('close')"
        >
          ✕
        </button>
      </div>

      <div class="nr-drawer-body">
        <div class="nr-drawer-group">
          <div class="nr-drawer-group-title">
            {{ bi('Điều hành & Vận tải', '配車・運行オペレーション', 'Dispatch & Operations') }}
          </div>
          <NuxtLink to="/dispatch" class="nr-drawer-link" :class="{ active: activeSection === 'dispatch' }" @click="emit('close')">
            <span>📅</span>
            <span>{{ bi('Điều phối Lịch chạy', '配車・30日表', 'Dispatch Schedule') }}</span>
          </NuxtLink>
          <NuxtLink to="/morning-alerts" class="nr-drawer-link" :class="{ active: activeSection === 'morning-alerts' }" @click="emit('close')">
            <span>🚨</span>
            <span class="flex-1">{{ bi('Cảnh báo Buổi sáng (5:00 · 15p)', '朝未出発アラート（5:00〜）', 'Morning No-Show Alerts') }}</span>
            <span
              v-if="morningAlertBadgeCount > 0"
              class="px-1.5 py-0.5 rounded-full bg-rose-600 text-white text-[10.5px] font-extrabold"
            >
              {{ morningAlertBadgeCount > 99 ? '99+' : morningAlertBadgeCount }}
            </span>
          </NuxtLink>
          <NuxtLink to="/vehicles" class="nr-drawer-link" :class="{ active: activeSection === 'vehicles' }" @click="emit('close')">
            <span>🚘</span>
            <span>{{ bi('Quản lý Xe', '車両管理', 'Vehicle Management') }}</span>
          </NuxtLink>
          <NuxtLink to="/drivers" class="nr-drawer-link" :class="{ active: activeSection === 'drivers' }" @click="emit('close')">
            <span>👤</span>
            <span>{{ bi('Quản lý Tài xế', '運転手管理', 'Driver Management') }}</span>
          </NuxtLink>
          <NuxtLink to="/mileage" class="nr-drawer-link" :class="{ active: activeSection === 'mileage' }" @click="emit('close')">
            <span>📏</span>
            <span>{{ bi('Đối soát Km GPS', '距離精算', 'Excess Km Settlement') }}</span>
          </NuxtLink>
          <NuxtLink to="/billing-reports" class="nr-drawer-link" :class="{ active: activeSection === 'billing-reports' }" @click="emit('close')">
            <span>🧾</span>
            <span>{{ bi('Báo cáo Hoạt động Xe & Thanh toán', '車両稼働報告・請求書出力', 'Vehicle Activity & Billing Reports') }}</span>
          </NuxtLink>
          <NuxtLink to="/chat" class="nr-drawer-link" :class="{ active: activeSection === 'chat' }" @click="emit('close')">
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
          <NuxtLink to="/customers" class="nr-drawer-link" :class="{ active: activeSection === 'customers' }" @click="emit('close')">
            <span>🏢</span>
            <span>{{ bi('Quản lý Khách hàng', '顧客管理', 'Customer Management') }}</span>
          </NuxtLink>
          <NuxtLink to="/contracts" class="nr-drawer-link" :class="{ active: activeSection === 'contracts' }" @click="emit('close')">
            <span>📄</span>
            <span>{{ bi('Quản lý Hợp đồng', '契約管理', 'Contract Management') }}</span>
          </NuxtLink>
          <NuxtLink to="/customer-accounts" class="nr-drawer-link" :class="{ active: activeSection === 'customer-accounts' }" @click="emit('close')">
            <span>🪪</span>
            <span>{{ bi('Tài khoản Khách hàng', '顧客アカウント管理', 'Customer Accounts') }}</span>
          </NuxtLink>
        </div>

        <div class="nr-drawer-group">
          <div class="nr-drawer-group-title">
            {{ bi('Quản trị Hệ thống', 'システム管理', 'System Administration') }}
          </div>
          <NuxtLink to="/branches" class="nr-drawer-link" :class="{ active: activeSection === 'branches' }" @click="emit('close')">
            <span>🗺️</span>
            <span>{{ bi('Quản lý Chi nhánh', '拠点・チーム管理', 'Branch Management') }}</span>
          </NuxtLink>
          <NuxtLink to="/admin-accounts" class="nr-drawer-link" :class="{ active: activeSection === 'admin-accounts' }" @click="emit('close')">
            <span>👥</span>
            <span>{{ bi('Tài khoản Admin', '管理者アカウント管理', 'Admin Accounts') }}</span>
          </NuxtLink>
          <NuxtLink to="/app-versions" class="nr-drawer-link" :class="{ active: activeSection === 'app-versions' }" @click="emit('close')">
            <span>📱</span>
            <span>{{ bi('Quản lý Phiên bản App', 'アプリバージョン管理', 'App Version Master') }}</span>
          </NuxtLink>
          <NuxtLink to="/email-settings" class="nr-drawer-link" :class="{ active: activeSection === 'email-settings' }" @click="emit('close')">
            <span>📧</span>
            <span>{{ bi('Cấu hình Email & SMTP', 'メール・SMTP設定', 'Email & SMTP Settings') }}</span>
          </NuxtLink>
          <NuxtLink to="/map-settings" class="nr-drawer-link" :class="{ active: activeSection === 'map-settings' }" @click="emit('close')">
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
          @click="emit('close')"
        >
          {{ bi('⚙️ Cài đặt & MK', '⚙️ 言語・設定', '⚙️ Settings & PW') }}
        </NuxtLink>
        <button
          type="button"
          class="btn btn-sm btn-danger"
          @click="emit('logout')"
        >
          {{ bi('Đăng xuất', 'ログアウト', 'Sign Out') }}
        </button>
      </div>
    </aside>
  </div>
</template>

<script setup lang="ts">
import type { RouteLocationRaw } from 'vue-router'
import { useNori } from '~/composables/useNori'

defineProps<{
  open: boolean
  adminLogoUrl: string
  adminDisplayName: string
  activeSection: string
  morningAlertBadgeCount: number
  chatUnreadCount: number
  settingsLink: RouteLocationRaw
}>()

const emit = defineEmits<{
  close: []
  logout: []
}>()

const { bi } = useNori()
</script>
