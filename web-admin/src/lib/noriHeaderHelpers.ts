export interface WebNotifDto {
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

type BiFn = (vi: string, ja: string, en: string) => string

export function resolveHeaderSectionLabel(section: string, bi: BiFn): string {
  switch (section) {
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
}

export function notifIcon(type: string): string {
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

export function notifBadgeClass(type: string): string {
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

export function notifBadgeLabel(type: string, bi: BiFn): string {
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
