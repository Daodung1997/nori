<template>
  <!-- VIEW 8: DEDICATED DRIVER CHECK-IN ROSTER & AUDIT HISTORY -->
  <div v-if="mode === 'checkins'" class="p-4 space-y-4" data-testid="section_driver_checkins">
    <div class="grid grid-cols-2 lg:grid-cols-4 gap-3">
      <div class="p-3 rounded-xl bg-rose-50 border border-rose-300">
        <div class="text-[11.5px] font-bold text-rose-800">
          🚨 {{ bi('Có chuyến ngày xem · CHƯA Check-in', '当日運行あり・未チェックイン', 'Scheduled · NOT Checked In') }}
        </div>
        <div class="text-[22px] font-extrabold text-rose-700 mt-0.5" data-testid="kpi_checkin_sched_missing">
          {{ checkinSummary.scheduled_not_checked_in_count }}
        </div>
      </div>
      <div class="p-3 rounded-xl bg-amber-50 border border-amber-300">
        <div class="text-[11.5px] font-bold text-amber-900">
          ⚠️ {{ bi('Tổng nhân viên CHƯA Check-in', '未チェックイン運転手合計', 'Total Not Checked In') }}
        </div>
        <div class="text-[22px] font-extrabold text-amber-800 mt-0.5">
          {{ checkinSummary.not_checked_in_count }} / {{ checkinSummary.total_drivers }}
        </div>
      </div>
      <div class="p-3 rounded-xl bg-emerald-50 border border-emerald-300">
        <div class="text-[11.5px] font-bold text-emerald-900">
          ✅ {{ bi('Nhân viên ĐÃ Check-in trong ngày', '当日チェックイン済み', 'Checked In Today') }}
        </div>
        <div class="text-[22px] font-extrabold text-emerald-700 mt-0.5" data-testid="kpi_checkin_done_count">
          {{ checkinSummary.checked_in_count }}
        </div>
      </div>
      <div class="p-3 rounded-xl bg-blue-50 border border-blue-200">
        <div class="text-[11.5px] font-bold text-blue-900">
          📜 {{ bi('Tổng bản ghi lịch sử Check-in', 'チェックイン履歴総件数', 'Total Check-In History Logs') }}
        </div>
        <div class="text-[22px] font-extrabold text-blue-800 mt-0.5">
          {{ totalCount }}
        </div>
      </div>
    </div>

    <div class="rounded-xl border border-slate-200 overflow-hidden">
      <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 font-extrabold text-[13.5px] text-slate-900 flex flex-wrap items-center justify-between gap-2">
        <span>
          📋 {{ bi(
            `Bảng Theo dõi Trạng thái Check-in Nhân viên Lái xe (${filterDate})`,
            `運転手チェックイン状況一覧 (${filterDate})`,
            `Driver Check-In Status Roster (${filterDate})`
          ) }}
        </span>
        <span class="text-[11.5px] font-semibold text-rose-700">
          {{ bi('Các tài xế chưa check-in được tô đỏ nổi bật lên đầu bảng để dễ kiểm soát', '未チェックインの運転手を赤色で最上部に強調表示しています', 'Un-checked-in drivers are highlighted in red at the top') }}
        </span>
      </div>
      <NoriDispatchTableScroll>
        <table class="tbl" data-testid="tbl_checkin_roster">
          <thead>
            <tr>
              <th>{{ bi('Trạng thái Check-in', '出勤状態', 'Check-In Status') }}</th>
              <th>{{ bi('Nhân viên Lái xe', '運転手名', 'Driver Staff') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone') }}</th>
              <th>{{ bi('Lịch xe xếp trong ngày', '当日の配車予定', 'Scheduled Trips Today') }}</th>
              <th>{{ bi('Ngày & Giờ Check-in', 'チェックイン日時', 'Date & Exact Time') }}</th>
              <th>{{ bi('Vị trí App Check-in', 'アプリGPS位置', 'App Check-In Location') }}</th>
              <th>{{ bi('Vị trí Xe khi Check-in', '車両GPS位置', 'Vehicle Location at Check-In') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!checkinRoster.length">
              <td colspan="7" class="text-center py-6 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="r in checkinRoster"
              :key="r.driver_id"
              :class="!r.checked_in && r.has_trip_today
                ? 'row-danger'
                : !r.checked_in
                  ? 'row-warn'
                  : ''"
            >
              <td class="whitespace-nowrap">
                <span
                  v-if="!r.checked_in && r.has_trip_today"
                  class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-rose-600 text-white text-[11.5px] font-extrabold shadow-xs animate-pulse"
                >
                  🚨 {{ bi('CHƯA CHECK-IN (CÓ LỊCH)', '未チェックイン（運行有）', 'NOT CHECKED IN (HAS TRIP)') }}
                </span>
                <span v-else-if="!r.checked_in && r.on_leave" class="badge orange">
                  🟠 {{ bi('Đang nghỉ phép', '休暇中', 'On Leave') }}
                </span>
                <span
                  v-else-if="!r.checked_in"
                  class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-amber-500 text-white text-[11.5px] font-extrabold"
                >
                  ⚠️ {{ bi('CHƯA CHECK-IN', '未チェックイン', 'NOT CHECKED IN') }}
                </span>
                <span
                  v-else
                  class="inline-flex items-center gap-1 px-2.5 py-1 rounded-md bg-emerald-100 text-emerald-900 border border-emerald-300 text-[11.5px] font-extrabold"
                >
                  ✅ {{ bi('ĐÃ CHECK-IN', 'チェックイン済', 'CHECKED IN') }}
                </span>
              </td>
              <td>
                <div class="font-extrabold text-slate-900">{{ r.driver_name }}</div>
                <div class="text-[11px] text-slate-500">{{ r.driver_id }} · {{ r.branch }} · {{ r.license_class }}</div>
              </td>
              <td class="whitespace-nowrap">
                <a
                  :href="`tel:${cleanTel(r.driver_phone)}`"
                  class="inline-flex items-center gap-1 font-extrabold text-blue-700 hover:underline"
                >
                  📞 {{ r.driver_phone }}
                </a>
              </td>
              <td class="max-w-[230px]">
                <template v-if="r.has_trip_today">
                  <div class="font-bold text-[12px] text-slate-900">
                    🕐 {{ r.first_trip_time }} · <span class="badge info">#{{ r.first_booking_no }}</span>
                    <span v-if="r.trip_count_today > 1" class="badge teal ml-1">+{{ r.trip_count_today - 1 }}</span>
                  </div>
                  <div class="text-[11px] text-slate-600 truncate">{{ r.first_route }}</div>
                </template>
                <span v-else class="badge ok">🟢 {{ bi('Đang trống lịch', '本日予定なし（空き）', 'Free Today') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <template v-if="r.checkin">
                  <div class="font-extrabold text-emerald-800">{{ r.checkin.checkin_date }}</div>
                  <div class="text-[12px] font-bold text-slate-800">⏰ {{ r.checkin.checkin_time }}</div>
                </template>
                <span v-else class="text-rose-600 font-bold text-[12px]">— {{ bi('Chưa ghi nhận', '未記録', 'None') }}</span>
              </td>
              <td class="max-w-[220px] text-[12px]">
                <template v-if="r.checkin">
                  <div class="font-medium text-slate-800">{{ r.checkin.app_address }}</div>
                  <a
                    :href="`https://www.google.com/maps?q=${r.checkin.app_lat},${r.checkin.app_lng}`"
                    target="_blank"
                    rel="noopener noreferrer"
                    class="text-[11px] font-bold text-blue-700 hover:underline"
                  >
                    📍 {{ r.checkin.app_lat.toFixed(5) }}, {{ r.checkin.app_lng.toFixed(5) }} ↗
                  </a>
                </template>
                <span v-else class="muted">—</span>
              </td>
              <td class="max-w-[230px] text-[12px]">
                <template v-if="r.checkin">
                  <div class="flex items-center gap-1.5 flex-wrap">
                    <span class="font-bold text-slate-900">🚘 {{ r.checkin.plate_no }}</span>
                    <span
                      class="px-1.5 py-0.2 rounded text-[10.5px] font-extrabold border"
                      :class="checkinDistanceBadgeClass(r.checkin.distance_app_to_vehicle_m)"
                    >
                      {{ formatCheckinDistanceBadge(r.checkin.distance_app_to_vehicle_m) }}
                    </span>
                  </div>
                  <div class="text-slate-700 truncate" :title="r.checkin.vehicle_address">{{ r.checkin.vehicle_address }}</div>
                  <a
                    :href="`https://www.google.com/maps?q=${r.checkin.vehicle_lat},${r.checkin.vehicle_lng}`"
                    target="_blank"
                    rel="noopener noreferrer"
                    class="text-[11px] font-bold text-blue-700 hover:underline"
                  >
                    📍 {{ r.checkin.vehicle_lat.toFixed(5) }}, {{ r.checkin.vehicle_lng.toFixed(5) }} ↗
                  </a>
                </template>
                <template v-else>
                  <div class="text-[11.5px] text-slate-600">🚘 {{ r.default_plate || '—' }}</div>
                </template>
              </td>
            </tr>
          </tbody>
        </table>
      </NoriDispatchTableScroll>
    </div>

    <div class="rounded-xl border border-slate-200 overflow-hidden">
      <div class="px-4 py-2.5 bg-slate-50 border-b border-slate-200 font-extrabold text-[13.5px] text-slate-900">
        📜 {{ bi(
          'Lịch sử Check-in Đã lưu (Nhân viên · Ngày tháng năm · Giờ phút giây · Vị trí App · Vị trí Xe)',
          '保存済みチェックイン履歴（社員・年月日・時分秒・アプリ位置・車両位置）',
          'Saved Check-In Audit History (Staff · YYYY-MM-DD · HH:MM:SS · App GPS · Vehicle GPS)'
        ) }}
      </div>
      <NoriDispatchTableScroll>
        <table class="tbl" data-testid="tbl_checkin_history">
          <thead>
            <tr>
              <th>{{ bi('Mã Check-in', '記録ID', 'Check-In ID') }}</th>
              <th>{{ bi('Nhân viên đã Check-in', 'チェックイン社員', 'Checked-In Employee') }}</th>
              <th>{{ bi('Ngày tháng năm', '年月日', 'Date (YYYY-MM-DD)') }}</th>
              <th>{{ bi('Giờ phút giây', '時・分・秒', 'Time (HH:MM:SS)') }}</th>
              <th>{{ bi('Vị trí của App đã Check-in', 'チェックイン時のアプリ位置', 'App Location at Check-In') }}</th>
              <th>{{ bi('Vị trí của Xe khi Check-in', 'チェックイン時の車両位置', 'Vehicle Location at Check-In') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!checkinHistoryRows.length">
              <td colspan="6" class="text-center py-6 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr v-for="ci in checkinHistoryRows" :key="ci.id">
              <td class="whitespace-nowrap"><span class="badge info">{{ ci.id }}</span></td>
              <td>
                <div class="font-extrabold text-slate-900">👤 {{ ci.driver_name }}</div>
                <div class="text-[11px] text-slate-600">{{ ci.driver_id }} · 📞 {{ ci.driver_phone }} · {{ ci.branch }}</div>
              </td>
              <td class="whitespace-nowrap font-bold text-slate-900">📅 {{ ci.checkin_date }}</td>
              <td class="whitespace-nowrap">
                <span class="badge ok !text-[12px]">⏰ {{ ci.checkin_time }}</span>
              </td>
              <td class="max-w-[250px] text-[12px]">
                <div class="font-semibold text-slate-800">{{ ci.app_address }}</div>
                <a
                  :href="`https://www.google.com/maps?q=${ci.app_lat},${ci.app_lng}`"
                  target="_blank"
                  rel="noopener noreferrer"
                  class="text-[11px] font-bold text-blue-700 hover:underline"
                >
                  📍 App GPS: {{ ci.app_lat.toFixed(5) }}, {{ ci.app_lng.toFixed(5) }} ↗
                </a>
              </td>
              <td class="max-w-[260px] text-[12px]">
                <div class="flex items-center gap-1.5 flex-wrap">
                  <span class="font-bold text-slate-900">🚘 {{ ci.plate_no }}</span>
                  <span
                    class="px-1.5 py-0.2 rounded text-[10.5px] font-extrabold border"
                    :class="checkinDistanceBadgeClass(ci.distance_app_to_vehicle_m)"
                  >
                    {{ formatCheckinDistanceBadge(ci.distance_app_to_vehicle_m) }}
                  </span>
                </div>
                <div class="text-slate-700">{{ ci.vehicle_address }}</div>
                <a
                  :href="`https://www.google.com/maps?q=${ci.vehicle_lat},${ci.vehicle_lng}`"
                  target="_blank"
                  rel="noopener noreferrer"
                  class="text-[11px] font-bold text-blue-700 hover:underline"
                >
                  📍 Xe GPS: {{ ci.vehicle_lat.toFixed(5) }}, {{ ci.vehicle_lng.toFixed(5) }} ↗
                </a>
              </td>
            </tr>
          </tbody>
        </table>
      </NoriDispatchTableScroll>
    </div>
  </div>

  <!-- VIEW 9: CUSTOMER PRE-PLANNED GOOGLE CALENDAR SCHEDULES -->
  <div v-else class="p-4 space-y-3.5" data-testid="section_customer_calendars">
    <div class="p-3.5 rounded-xl bg-blue-50/80 border border-blue-200 flex flex-wrap items-center justify-between gap-2.5 text-[12.5px]">
      <div class="space-y-0.5">
        <div class="font-extrabold text-blue-950">
          📅 {{ bi(
            'Lịch di chuyển khách hàng đã lên trước trên App (Google Calendar · 14 ngày từ ngày xem)',
            '顧客アプリで事前登録された移動予定カレンダー（対象日から14日間）',
            'Customer Pre-Planned Trip Calendar Schedules (14 days from view date)'
          ) }}
        </div>
        <div class="text-[11.5px] text-blue-800">
          {{ bi(
            'Quyền riêng tư được bảo vệ nghiêm ngặt: người dùng cùng công ty chỉ nhìn thấy lịch cá nhân của chính họ, còn Tài xế đảm nhận & Điều phối viên nhìn thấy để chuẩn bị xe.',
            '同一企業内でも他社員の予定は非公開です。担当運転手と配車オペレーターのみ確認・配車変換が可能です。',
            'Strict per-user privacy: same-company colleagues only see their own plans; assigned drivers and dispatchers view & convert plans here.'
          ) }}
        </div>
      </div>
      <span class="badge info !text-[12px]">
        {{ customerCalendarRows.length }} {{ bi('lịch dự kiến', '件の予定', 'planned items') }}
      </span>
    </div>

    <NoriDispatchTableScroll>
      <table class="tbl tbl-sticky-action" data-testid="tbl_customer_calendars">
        <thead>
          <tr>
            <th>{{ bi('Ngày & Giờ đi', '日付・時間帯', 'Date & Time') }}</th>
            <th>{{ bi('Tiêu đề lịch (Google Calendar)', '予定タイトル', 'Schedule Title') }}</th>
            <th>{{ bi('Khách hàng / Công ty', '顧客・企業', 'Customer / Company') }}</th>
            <th>{{ bi('Lộ trình đi những đâu', '移動ルート', 'Planned Route') }}</th>
            <th>{{ bi('Tài xế & Xe đảm nhận', '担当運転手・車両', 'Assigned Driver & Vehicle') }}</th>
            <th>{{ bi('Trạng thái Lịch', 'ステータス', 'Status') }}</th>
            <th>{{ bi('Thao tác Điều phối', '配車操作', 'Dispatch Action') }}</th>
          </tr>
        </thead>
        <tbody>
          <tr v-if="!customerCalendarRows.length">
            <td colspan="7" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
          </tr>
          <tr v-for="cal in customerCalendarRows" :key="cal.id">
            <td class="whitespace-nowrap">
              <div class="font-extrabold text-slate-900">📅 {{ cal.schedule_date }}</div>
              <div class="text-[12px] font-bold text-blue-700">🕐 {{ cal.start_time }} – {{ cal.end_time }}</div>
            </td>
            <td class="max-w-[230px]">
              <div class="flex items-center gap-1.5">
                <span class="w-2.5 h-2.5 rounded-full shrink-0" :class="calendarColorDotClass(cal.color_tag)" />
                <b class="text-slate-900">{{ cal.title }}</b>
              </div>
              <div v-if="cal.note" class="text-[11.5px] text-slate-600 mt-0.5">{{ cal.note }}</div>
            </td>
            <td>
              <div class="font-extrabold text-slate-900">👤 {{ cal.passenger_name }}</div>
              <div class="text-[11.5px] text-slate-600">
                <template v-if="cal.company_name">🏢 {{ cal.company_name }} · </template>
                <template v-if="cal.dept_name">{{ cal.dept_name }} · </template>
                <a v-if="cal.passenger_phone" :href="`tel:${cleanTel(cal.passenger_phone)}`" class="font-bold text-blue-700 hover:underline">
                  📞 {{ cal.passenger_phone }}
                </a>
              </div>
            </td>
            <td class="max-w-[280px] text-[12px]">
              <div class="font-semibold text-slate-800">📍 {{ cal.route_text }}</div>
              <a
                v-if="cal.maps_url"
                :href="cal.maps_url"
                target="_blank"
                rel="noopener noreferrer"
                class="text-[11px] font-bold text-blue-700 hover:underline"
              >
                🗺️ {{ bi('Mở lộ trình Google Maps ↗', 'Googleマップで開く ↗', 'Open in Google Maps ↗') }}
              </a>
            </td>
            <td class="whitespace-nowrap text-[12px]">
              <template v-if="cal.assigned_driver_name">
                <div class="font-bold text-slate-900">🧑‍✈️ {{ cal.assigned_driver_name }}</div>
                <div class="text-[11px] text-slate-600">
                  🚘 {{ cal.plate_no || '—' }}
                  <template v-if="cal.assigned_driver_phone"> · 📞 {{ cal.assigned_driver_phone }}</template>
                </div>
              </template>
              <span v-else class="badge warn">{{ bi('Chưa gán TX cố định', '担当未定', 'Unassigned') }}</span>
            </td>
            <td class="whitespace-nowrap text-[12px]">
              <span class="badge" :class="calendarStatusBadgeClass(cal.status)">
                {{ calendarStatusLabel(cal.status) }}
              </span>
              <div v-if="cal.linked_booking_no" class="text-[11px] font-bold text-slate-700 mt-0.5">
                #{{ cal.linked_booking_no }}
              </div>
            </td>
            <td class="whitespace-nowrap">
              <button
                type="button"
                class="btn btn-sm"
                :class="cal.linked_booking_id ? 'btn-ghost' : 'btn-primary'"
                :data-testid="`btn_convert_cal_${cal.id}`"
                @click="emit('convertCalendar', cal)"
              >
                <CalendarPlus class="w-3.5 h-3.5 shrink-0" />
                <span>{{ cal.linked_booking_id
                  ? (cal.status === 'AWAITING_DISPATCH' || cal.status === 'NEED_SUB'
                    ? bi(`🚘 Gán xe ngay (#${cal.linked_booking_no || 'Đơn'})`, `🚘 車両割当 (#${cal.linked_booking_no || '予約'})`, `🚘 Assign Vehicle (#${cal.linked_booking_no || 'Trip'})`)
                    : bi(`✏️ Xem / Đổi xe (#${cal.linked_booking_no || 'Đơn'})`, `✏️ 配車確認・変更 (#${cal.linked_booking_no || '予約'})`, `✏️ View / Reassign (#${cal.linked_booking_no || 'Trip'})`))
                  : bi('＋ Tạo lệnh điều phối', '＋ 配車登録へ反映', '＋ Convert to Dispatch')
                }}</span>
              </button>
            </td>
          </tr>
        </tbody>
      </table>
    </NoriDispatchTableScroll>
  </div>
</template>

<script setup lang="ts">
import { CalendarPlus } from 'lucide-vue-next'
import NoriDispatchTableScroll from '~/components/nori/NoriDispatchTableScroll.vue'
import { useNori } from '~/composables/useNori'
import {
  cleanTel,
  type CheckinSummaryDto,
  type CustomerCalendarPlanDto,
  type DriverCheckInHistoryDto,
  type DriverCheckInRosterDto
} from '~/types/dispatch'

defineProps<{
  mode: 'checkins' | 'cus_calendar'
  filterDate: string
  totalCount: number
  checkinSummary: CheckinSummaryDto
  checkinRoster: DriverCheckInRosterDto[]
  checkinHistoryRows: DriverCheckInHistoryDto[]
  customerCalendarRows: CustomerCalendarPlanDto[]
}>()

const emit = defineEmits<{
  convertCalendar: [cal: CustomerCalendarPlanDto]
}>()

const { bi, msgText } = useNori()

function formatCheckinDistanceBadge(distM?: number | null): string {
  const d = Math.max(0, Math.round(Number(distM) || 0))
  if (d <= 300) return bi(`✅ Cạnh xe (${d}m)`, `✅ 車両付近 (${d}m)`, `✅ Near Car (${d}m)`)
  if (d <= 500) return bi(`🟡 Gần xe (${d}m)`, `🟡 車庫圏内 (${d}m)`, `🟡 Within ${d}m`)
  const kmLabel = d >= 1000 ? `${(d / 1000).toFixed(1)} km` : `${d}m`
  return bi(`⚠️ Cách xe ${kmLabel}`, `⚠️ 車両から ${kmLabel}`, `⚠️ ${kmLabel} away`)
}

function checkinDistanceBadgeClass(distM?: number | null): string {
  const d = Math.max(0, Math.round(Number(distM) || 0))
  if (d <= 300) return 'bg-emerald-50 text-emerald-800 border-emerald-300'
  if (d <= 500) return 'bg-amber-50 text-amber-800 border-amber-300'
  return 'bg-rose-50 text-rose-800 border-rose-300'
}

function calendarColorDotClass(tag?: string): string {
  switch ((tag || '').toUpperCase()) {
    case 'EMERALD':
      return 'bg-emerald-500'
    case 'AMBER':
      return 'bg-amber-500'
    case 'VIOLET':
      return 'bg-violet-500'
    case 'ROSE':
      return 'bg-rose-500'
    default:
      return 'bg-blue-600'
  }
}

function calendarStatusBadgeClass(st?: string): string {
  switch ((st || '').toUpperCase()) {
    case 'COMPLETED':
    case 'DISPATCHED':
      return 'ok'
    case 'IN_PROGRESS':
    case 'DRIVER_SYNCED':
      return 'info'
    case 'NEED_SUB':
    case 'AWAITING_DISPATCH':
      return 'warn'
    default:
      return 'info'
  }
}

function calendarStatusLabel(st?: string): string {
  switch ((st || '').toUpperCase()) {
    case 'COMPLETED':
      return bi('✅ Đã hoàn thành', '✅ 運行完了', '✅ Completed')
    case 'IN_PROGRESS':
      return bi('🚘 Đang phục vụ', '🚘 運行中', '🚘 In Progress')
    case 'NEED_SUB':
      return bi('⚠️ Chờ đổi xe', '⚠️ 代車手配中', '⚠️ Need Sub')
    case 'DISPATCHED':
      return bi('✅ Đã điều phối xe', '✅ 配車確定', '✅ Dispatched')
    case 'AWAITING_DISPATCH':
      return bi('⏳ Chờ điều phối xe', '⏳ 配車手配待ち', '⏳ Awaiting Dispatch')
    case 'DRIVER_SYNCED':
    default:
      return bi('📲 Đã đồng bộ TX', '📲 運転手連携済', '📲 Synced to Driver')
  }
}
</script>
