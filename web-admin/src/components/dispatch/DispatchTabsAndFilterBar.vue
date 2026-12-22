<template>
  <div>
    <!-- 9 Synchronized View Tabs -->
    <div class="tabs bg-[#F8FAFC] px-3" data-testid="tab_board_view">
      <button type="button" :class="{ active: curView === 'day' }" @click="switchView('day')">
        {{ bi('📋 Lịch trong ngày', '📋 日次スケジュール', '📋 Daily Schedule') }}
      </button>
      <button type="button" :class="{ active: curView === 'draft' }" @click="switchView('draft')">
        📝 {{ bi('Đơn nháp', '下書き', 'Drafts') }} ({{ draftCount }})
      </button>
      <button type="button" :class="{ active: curView === 'mat_veh' }" @click="switchView('mat_veh')">
        {{ bi('🚘 Lưới 30 ngày · Theo Xe', '🚘 30日表 · 車両別', '🚘 30-Day · By Vehicle') }}
      </button>
      <button type="button" :class="{ active: curView === 'mat_drv' }" @click="switchView('mat_drv')">
        {{ bi('👤 Lưới 30 ngày · Theo Tài xế', '👤 30日表 · 運転手別', '👤 30-Day · By Driver') }}
      </button>
      <button
        type="button"
        data-testid="tab_matrix_customer"
        :class="{ active: curView === 'mat_cus' }"
        @click="switchView('mat_cus')"
      >
        {{ bi('🏢 Lưới 30 ngày · Theo Khách hàng', '🏢 30日表 · 顧客別', '🏢 30-Day · By Customer') }}
      </button>
      <button
        type="button"
        data-testid="tab_avail_vehicles"
        :class="{ active: curView === 'avail' }"
        @click="switchView('avail')"
      >
        {{ bi('🟢 Xe trống (Giờ / 30 ngày)', '🟢 空き車両（時間・30日表）', '🟢 Available Vehicles (Day / 30d)') }}
      </button>
      <button
        type="button"
        data-testid="tab_avail_drivers_30d"
        :class="{ active: curView === 'avail_drv' }"
        @click="switchView('avail_drv')"
      >
        {{ bi('🧑‍✈️ Lái xe trống (Giờ / 30 ngày)', '🧑‍✈️ 空き運転手（時間・30日表）', '🧑‍✈️ Free Drivers (Day / 30d)') }}
      </button>
      <button
        type="button"
        data-testid="tab_driver_checkins"
        :class="{ active: curView === 'checkins' }"
        @click="switchView('checkins')"
      >
        <span>{{ bi('📍 Lịch & Lịch sử Check-in', '📍 出勤チェックイン・履歴', '📍 Check-In & History') }}</span>
        <span
          v-if="unCheckedInTripCount > 0"
          class="ml-1 px-1.5 py-0.2 rounded-full bg-rose-600 text-white text-[10.5px] font-extrabold"
        >
          {{ unCheckedInTripCount }}
        </span>
      </button>
      <button
        type="button"
        data-testid="tab_customer_calendars"
        :class="{ active: curView === 'cus_calendar' }"
        @click="switchView('cus_calendar')"
      >
        <span>{{ bi('📅 Lịch KH lên trước', '📅 顧客予定カレンダー', '📅 Customer Plans') }}</span>
      </button>
    </div>

    <!-- Filter Bar -->
    <div class="filter-bar border-b border-[var(--nr-border)]">
      <div v-if="curView !== 'avail' && curView !== 'avail_drv'" class="field w-[258px]">
        <label>{{ bi('Ngày xem', '対象日', 'View Date') }}</label>
        <div class="flex items-center gap-1.5">
          <div class="flex-1 min-w-0">
            <NoriDatePicker
              :model-value="filterDate"
              test-id="inp_filter_date"
              @update:model-value="emit('update:filterDate', $event)"
              @change="emit('filterChange')"
            />
          </div>
          <button
            type="button"
            data-testid="btn_filter_today"
            class="btn btn-sm shrink-0 !min-w-[82px] !px-2.5"
            :class="filterDate === TODAY ? '!bg-blue-50 !border-blue-300 !text-blue-700' : '!bg-white'"
            :title="bi('Về ngày hôm nay', '本日に戻る', 'Jump to Today')"
            @click="emit('update:filterDate', TODAY); emit('filterChange')"
          >
            <span>📅 {{ bi('Hôm nay', '本日', 'Today') }}</span>
          </button>
        </div>
      </div>

      <div class="field w-[240px]">
        <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
        <NoriMasterSelect
          ref="dispBranchFilterRef"
          :model-value="filterBranch"
          :fetch-page="branchFilterLoader.fetchPage"
          :resolve-selected="branchFilterLoader.resolveSelected"
          :placeholder="bi('Tất cả chi nhánh', '全拠点', 'All Branches')"
          :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称・地域で検索...', 'Search branch code, name, region...')"
          test-id="sel_branch_filter"
          @update:model-value="emit('update:filterBranch', $event)"
          @change="emit('filterChange')"
        />
      </div>

      <div v-if="curView === 'day' || curView === 'draft'" class="field w-[220px]">
        <label>{{ bi('Loại thuê / Trạng thái', '契約区分・ステータス', 'Rental Type / Status') }}</label>
        <select
          :value="filterType"
          class="input"
          data-testid="sel_filter_type"
          @change="emit('update:filterType', ($event.target as HTMLSelectElement).value); emit('filterChange')"
        >
          <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
          <option value="fixed">{{ bi('Xe riêng cố định', '月極・専属固定', 'Dedicated Monthly') }}</option>
          <option value="shared">{{ bi('Xe chung phòng ban', '月極・部署共有', 'Shared Monthly') }}</option>
          <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
          <option value="c_green">{{ bi('🟢 Đủ thông tin', '🟢 手配完了', '🟢 Confirmed') }}</option>
          <option value="c_yellow">{{ bi('🟡 Chờ bổ sung', '🟡 情報未確定', '🟡 Pending Info') }}</option>
          <option value="c_keep">{{ bi('⚪ Giữ chỗ tạm', '⚪ 仮予約', '⚪ Tentative Hold') }}</option>
          <option v-if="curView === 'day'" value="not_checked_in">
            🚨 {{ bi('Tài xế CHƯA Check-in', 'アプリ未チェックイン', 'Driver NOT Checked In') }}
          </option>
          <option v-if="curView === 'day'" value="checked_in">
            ✅ {{ bi('Tài xế ĐÃ Check-in', 'チェックイン済み', 'Driver Checked In') }}
          </option>
          <option v-if="curView === 'day'" value="overdue">
            ⏰ {{ bi('Ca quá hạn chưa chốt cuối ngày', '期限超過・未完了便', 'Overdue Unfinished Trips') }} ({{ overdueCount }})
          </option>
        </select>
      </div>

      <div v-if="curView === 'checkins'" class="field w-[265px]">
        <label>{{ bi('Trạng thái Check-in', 'チェックイン状態', 'Check-In Status') }}</label>
        <select
          :value="checkinFilterStatus"
          class="input"
          data-testid="sel_checkin_status"
          @change="emit('update:checkinFilterStatus', ($event.target as HTMLSelectElement).value); emit('filterChange')"
        >
          <option value="all">{{ bi('Tất cả nhân viên lái xe', 'すべての運転手', 'All Drivers') }}</option>
          <option value="scheduled_not_checked_in">🚨 {{ bi('Có chuyến hôm nay · Chưa Check-in', '本日運行あり・未チェックイン', 'Has Trip · Not Checked In') }}</option>
          <option value="not_checked_in">⚠️ {{ bi('Toàn bộ Chưa Check-in', '未チェックイン全員', 'All Not Checked In') }}</option>
          <option value="checked_in">✅ {{ bi('Đã Check-in trong ngày', 'チェックイン済み', 'Checked In') }}</option>
          <option value="far_from_vehicle">📍 {{ bi(`Check-in xa xe > 500m (${farFromVehicleCount})`, `車両から500m超 (${farFromVehicleCount})`, `>500m from Vehicle (${farFromVehicleCount})`) }}</option>
        </select>
      </div>

      <div v-if="curView !== 'avail' && curView !== 'avail_drv'" class="field w-[340px]">
        <label>{{ bi('Tìm kiếm', '検索', 'Search') }}</label>
        <input
          :value="searchKw"
          type="search"
          class="input"
          data-testid="inp_search_disp"
          :placeholder="curView === 'mat_cus'
            ? bi('Mã KH, tên công ty/khách, mã booking, biển số...', '顧客コード・社名・予約番号・車両番号...', 'Customer code/name, booking ID, plate...')
            : bi('Mã booking, tên khách, tên tài xế...', '予約番号・顧客名・運転手名...', 'Booking ID, customer, driver...')"
          maxlength="100"
          @input="emit('update:searchKw', ($event.target as HTMLInputElement).value); emit('searchInput')"
        >
      </div>

      <!-- Unified Availability Filter Bar (Shared 1:1 between Available Vehicles & Available Drivers) -->
      <div
        v-if="curView === 'avail' || curView === 'avail_drv'"
        data-testid="filter_unified_availability"
        class="flex gap-2.5 flex-wrap items-end"
      >
        <div class="field w-[244px]">
          <label class="req">
            {{ availViewScale === 'day'
              ? bi('Ngày xem khung giờ', '対象日（時間割）', 'Selected Day (Hourly)')
              : bi('Từ ngày (Lưới 30 ngày)', '開始日（30日間）', 'Start Date (30-Day Grid)')
            }}
          </label>
          <div class="flex items-center gap-1.5">
            <div class="flex-1 min-w-0">
              <NoriDatePicker
                :model-value="availFrom"
                test-id="inp_avail_from"
                @update:model-value="emit('update:availFrom', $event)"
                @change="emit('filterChange')"
              />
            </div>
            <button
              type="button"
              data-testid="btn_avail_today"
              class="btn btn-sm shrink-0 !min-w-[78px] !px-2"
              :class="availFrom === TODAY ? '!bg-blue-50 !border-blue-300 !text-blue-700' : '!bg-white'"
              :title="bi('Về ngày hôm nay', '本日に戻る', 'Jump to Today')"
              @click="emit('update:availFrom', TODAY); emit('filterChange')"
            >
              <span>📅 {{ bi('Hôm nay', '本日', 'Today') }}</span>
            </button>
          </div>
        </div>

        <div class="field w-[124px]">
          <label class="req">{{ bi('Khung giờ từ', '開始時刻', 'From Time') }}</label>
          <NoriTimePicker
            :model-value="availStart"
            test-id="inp_avail_start"
            @update:model-value="emit('update:availStart', $event)"
            @change="emit('filterChange')"
          />
        </div>

        <div class="field w-[124px]">
          <label class="req">{{ bi('Đến giờ', '終了時刻', 'To Time') }}</label>
          <NoriTimePicker
            :model-value="availEnd"
            test-id="inp_avail_end"
            @update:model-value="emit('update:availEnd', $event)"
            @change="emit('filterChange')"
          />
        </div>

        <div class="field w-[156px]">
          <label>{{ bi('Số chỗ tối thiểu', '最低定員', 'Min Seats') }}</label>
          <select
            :value="availMinSeats"
            class="input"
            data-testid="sel_avail_seats"
            @change="emit('update:availMinSeats', Number(($event.target as HTMLSelectElement).value)); emit('filterChange')"
          >
            <option :value="0">{{ bi('Tất cả dòng xe', 'すべての車種', 'All Vehicle Sizes') }}</option>
            <option :value="4">{{ bi('Từ 4–7 chỗ', '4〜7人乗り以上', '4–7 Seats+') }}</option>
            <option :value="10">{{ bi('Từ 10–16 chỗ', '10〜16人乗り以上', '10–16 Seats+') }}</option>
            <option :value="29">{{ bi('Từ 29–34 chỗ', '29〜34人乗り', '29–34 Seats') }}</option>
          </select>
        </div>

        <div class="field w-[132px]">
          <label>{{ bi('Hạng bằng lái', '免許区分', 'License Class') }}</label>
          <select
            :value="availDrvLicense"
            class="input"
            data-testid="sel_avail_drv_license"
            @change="emit('update:availDrvLicense', ($event.target as HTMLSelectElement).value); emit('filterChange')"
          >
            <option value="">{{ bi('Tất cả bằng', '全免許', 'All Classes') }}</option>
            <option value="B2">B2</option>
            <option value="C">C</option>
            <option value="D">D</option>
            <option value="D2">D2</option>
            <option value="E">E</option>
          </select>
        </div>

        <div class="field w-[172px]">
          <label>{{ bi('Trạng thái Check-in', '出勤チェックイン', 'Check-In Status') }}</label>
          <select
            :value="availDrvCheckinFilter"
            class="input"
            data-testid="sel_avail_drv_checkin"
            @change="emit('update:availDrvCheckinFilter', ($event.target as HTMLSelectElement).value); emit('filterChange')"
          >
            <option value="all">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="checked_in">✅ {{ bi('Đã Check-in', 'チェックイン済', 'Checked In') }}</option>
            <option value="not_checked_in">🚨 {{ bi('Chưa Check-in', '未チェックイン', 'Not Checked In') }}</option>
          </select>
        </div>

        <div class="field w-[235px]">
          <label>{{ bi('Tìm biển số / dòng xe / tài xế / SĐT', '車両番号・車種・運転手・電話', 'Search plate / model / driver / phone') }}</label>
          <input
            :value="searchKw"
            type="search"
            class="input"
            data-testid="inp_search_avail_unified"
            :placeholder="bi('Biển số, dòng xe, tên TX, SĐT...', '車両番号・車種・名前・電話...', 'Plate, model, driver, phone...')"
            @input="emit('update:searchKw', ($event.target as HTMLInputElement).value); emit('searchInput')"
          >
        </div>
      </div>

      <!-- Status Legend (Daily / Draft / Matrix views) -->
      <div v-if="curView !== 'avail' && curView !== 'avail_drv' && curView !== 'checkins'" class="flex gap-1.5 items-center text-[11px] flex-wrap ml-auto">
        <span class="badge ok">{{ bi('🟢 Đủ thông tin', '🟢 手配完了', '🟢 Confirmed') }}</span>
        <span class="badge warn">{{ bi('🟡 Chờ bổ sung', '🟡 要確認', '🟡 Pending') }}</span>
        <span class="badge">{{ bi('⚪ Giữ chỗ tạm', '⚪ 仮予約', '⚪ Tentative') }}</span>
        <span class="badge danger">{{ bi('🔴 Bảo dưỡng / Đăng kiểm', '🔴 整備・車検', '🔴 Maintenance') }}</span>
        <span class="badge orange">{{ bi('🟠 Nghỉ phép', '🟠 休暇', '🟠 On Leave') }}</span>
        <span class="badge teal">{{ bi('+ Chạy nối chuyến (Nhiều chuyến/ngày)', '+ 同日複数便（連続運行）', '+ Multi-leg trips same day') }}</span>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { ref } from 'vue'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { useNori } from '~/composables/useNori'
import type { BoardView } from '~/types/dispatch'

defineProps<{
  curView: BoardView
  draftCount: number
  overdueCount: number
  unCheckedInTripCount: number
  farFromVehicleCount: number
  filterDate: string
  filterBranch: string
  filterType: string
  checkinFilterStatus: string
  searchKw: string
  availViewScale: 'day' | 'month'
  availFrom: string
  availStart: string
  availEnd: string
  availMinSeats: number
  availDrvLicense: string
  availDrvCheckinFilter: string
}>()

const emit = defineEmits<{
  'switchView': [view: BoardView]
  'filterChange': []
  'searchInput': []
  'update:filterDate': [val: string]
  'update:filterBranch': [val: string]
  'update:filterType': [val: string]
  'update:checkinFilterStatus': [val: string]
  'update:searchKw': [val: string]
  'update:availFrom': [val: string]
  'update:availStart': [val: string]
  'update:availEnd': [val: string]
  'update:availMinSeats': [val: number]
  'update:availDrvLicense': [val: string]
  'update:availDrvCheckinFilter': [val: string]
}>()

const { TODAY, bi } = useNori()
const dispBranchFilterRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const branchFilterLoader = createBranchMasterLoader({ activeOnly: false, valueField: 'code' })

function switchView(view: BoardView): void {
  emit('switchView', view)
}

defineExpose({
  reloadBranchOptions: () => dispBranchFilterRef.value?.reload()
})
</script>
