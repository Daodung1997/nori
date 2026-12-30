<template>
  <div>
    <!-- 6 Consolidated & Streamlined View Tabs -->
    <div class="tabs bg-[#F8FAFC] px-3" data-testid="tab_board_view">
      <button type="button" :class="{ active: curView === 'day' }" @click="switchView('day')">
        {{ bi('📋 Lịch trong ngày', '📋 日次スケジュール', '📋 Daily Schedule') }}
      </button>
      <button type="button" :class="{ active: curView === 'draft' }" @click="switchView('draft')">
        📝 {{ bi('Đơn nháp', '下書き', 'Drafts') }} ({{ draftCount }})
      </button>
      <button
        type="button"
        data-testid="tab_matrix_30d"
        :class="{ active: curView === 'matrix' }"
        @click="switchView('matrix')"
      >
        {{ bi('🗓️ Lưới lịch 30 ngày', '🗓️ 30日スケジュール表', '🗓️ 30-Day Schedule Grid') }}
      </button>
      <button
        type="button"
        data-testid="tab_avail_vehicles"
        :class="{ active: curView === 'avail' }"
        @click="switchView('avail')"
      >
        {{ bi('🟢 Xe & Lái xe trống', '🟢 空き車両・運転手', '🟢 Free Vehicles & Drivers') }}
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
      <!-- 30-Day Matrix Entity Scope Select (By Vehicle / By Driver / By Customer / By Customer Account) -->
      <div v-if="curView === 'matrix'" class="field w-[260px]">
        <label class="req">{{ bi('Đối tượng xem Lưới 30 ngày', '30日表の表示対象', '30-Day Grid Scope') }}</label>
        <select
          :value="matrixScope"
          class="input font-bold text-slate-900"
          data-testid="sel_matrix_scope"
          @change="emit('update:matrixScope', ($event.target as HTMLSelectElement).value as MatrixScopeOption); emit('filterChange')"
        >
          <option value="mat_veh">🚘 {{ bi('Theo Xe', '車両別', 'By Vehicle') }}</option>
          <option value="mat_drv">👤 {{ bi('Theo Tài xế', '運転手別', 'By Driver') }}</option>
          <option value="mat_cus">🏢 {{ bi('Theo Khách hàng', '顧客別', 'By Customer') }}</option>
          <option value="mat_acc">👥 {{ bi('Theo Tài khoản khách hàng', '顧客アカウント別（顧客順）', 'By Customer Account') }}</option>
        </select>
      </div>

      <!-- Availability Mode Select placed first on the left (consistent with 30-Day Matrix Scope) -->
      <div v-if="curView === 'avail'" class="field w-[195px]">
        <label class="req">{{ bi('Chế độ xem', '表示対象', 'View Option') }}</label>
        <select
          :value="availTarget"
          class="input font-bold text-slate-900"
          data-testid="sel_avail_target"
          @change="emit('update:availTarget', ($event.target as HTMLSelectElement).value as AvailTargetOption); emit('filterChange')"
        >
          <option value="veh">🚘 {{ bi('Xe trống', '空き車両', 'Free Vehicles') }}</option>
          <option value="drv">🧑‍✈️ {{ bi('Lái xe trống', '空き運転手', 'Free Drivers') }}</option>
        </select>
      </div>

      <div v-if="curView !== 'avail'" class="field w-[252px]">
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

      <div class="field w-[230px]">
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

      <div v-if="curView !== 'avail'" class="field w-[320px]">
        <label>{{ bi('Tìm kiếm', '検索', 'Search') }}</label>
        <input
          :value="searchKw"
          type="search"
          class="input"
          data-testid="inp_search_disp"
          :placeholder="curView === 'matrix'
            ? (matrixScope === 'mat_acc'
              ? bi('Tên tài khoản, SĐT, phòng ban, mã/tên KH, mã booking...', 'アカウント名・電話・部署・顧客名・予約番号...', 'Account name, phone, dept, customer, booking ID...')
              : bi('Biển số, tài xế, mã/tên khách hàng, mã booking...', '車番・運転手・顧客名・予約番号...', 'Plate, driver, customer, booking ID...'))
            : bi('Mã booking, tên khách, tên tài xế...', '予約番号・顧客名・運転手名...', 'Booking ID, customer, driver...')"
          maxlength="100"
          @compositionstart="searchInputEvents?.compositionstart()"
          @compositionend="onSearchCompEnd"
          @input="onSearchBoxInput"
          @keydown="searchInputEvents?.keydown($event)"
          @blur="searchInputEvents?.blur()"
          @search="onSearchBoxClear"
        >
      </div>

      <!-- Unified Availability Filter Bar: Conditionally displays fields by Target (Vehicle vs Driver) & Scale (Day Hourly vs Month 30-Day) -->
      <div
        v-if="curView === 'avail'"
        data-testid="filter_unified_availability"
        class="flex gap-2.5 flex-wrap items-end"
      >
        <div class="field w-[238px]">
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

        <!-- Hourly Time Window: ONLY shown when viewing By Day (Hourly Slots) -->
        <template v-if="availViewScale === 'day'">
          <div class="field w-[120px]">
            <label class="req">{{ bi('Khung giờ từ', '開始時刻', 'From Time') }}</label>
            <NoriTimePicker
              :model-value="availStart"
              test-id="inp_avail_start"
              @update:model-value="emit('update:availStart', $event)"
              @change="emit('filterChange')"
            />
          </div>

          <div class="field w-[120px]">
            <label class="req">{{ bi('Đến giờ', '終了時刻', 'To Time') }}</label>
            <NoriTimePicker
              :model-value="availEnd"
              test-id="inp_avail_end"
              @update:model-value="emit('update:availEnd', $event)"
              @change="emit('filterChange')"
            />
          </div>
        </template>

        <!-- Vehicle-Specific Filter: Min Seats (ONLY shown when viewing Free Vehicles) -->
        <div v-if="availTarget === 'veh'" class="field w-[155px]">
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

        <!-- Driver-Specific Filters: License Class & Check-In Status (ONLY shown when viewing Free Drivers) -->
        <template v-if="availTarget === 'drv'">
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

          <div class="field w-[170px]">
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
        </template>

        <!-- Context-Aware Search Input -->
        <div class="field w-[235px]">
          <label>
            {{ availTarget === 'veh'
              ? bi('Tìm Biển số / Dòng xe', '車両番号・車種検索', 'Search Plate / Model')
              : bi('Tìm Lái xe / Mã TX / SĐT', '運転手名・ID・電話検索', 'Search Driver / ID / Phone')
            }}
          </label>
          <input
            :value="searchKw"
            type="search"
            class="input"
            data-testid="inp_search_avail_unified"
            :placeholder="availTarget === 'veh'
              ? bi('Biển số 30K..., Innova, Sedona...', '車両番号・車種を入力...', 'Plate 30K..., Innova, Sedona...')
              : bi('Tên lái xe, mã DRV, SĐT 09...', '氏名・運転手ID・電話番号...', 'Driver name, DRV ID, phone...')"
            @compositionstart="searchInputEvents?.compositionstart()"
            @compositionend="onSearchCompEnd"
            @input="onSearchBoxInput"
            @keydown="searchInputEvents?.keydown($event)"
            @blur="searchInputEvents?.blur()"
            @search="onSearchBoxClear"
          >
        </div>
      </div>

      <!-- Status Legend (Daily / Draft / Matrix views) -->
      <div v-if="curView !== 'avail' && curView !== 'checkins'" class="flex gap-1.5 items-center text-[11px] flex-wrap ml-auto">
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
import type { SmartSearchInputEventHandlers } from '~/composables/useSmartFilterSearch'
import type { AvailTargetOption, BoardView, MatrixScopeOption } from '~/types/dispatch'

const props = defineProps<{
  curView: BoardView
  matrixScope: MatrixScopeOption
  availTarget: AvailTargetOption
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
  searchInputEvents?: SmartSearchInputEventHandlers
}>()

const emit = defineEmits<{
  'switchView': [view: BoardView]
  'filterChange': []
  'searchInput': []
  'update:matrixScope': [val: MatrixScopeOption]
  'update:availTarget': [val: AvailTargetOption]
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

function onSearchBoxInput(e: Event): void {
  const val = (e.target as HTMLInputElement).value
  emit('update:searchKw', val)
  if (props.searchInputEvents) {
    props.searchInputEvents.input(e)
  } else {
    emit('searchInput')
  }
}

function onSearchCompEnd(e: Event): void {
  const val = (e.target as HTMLInputElement).value
  emit('update:searchKw', val)
  props.searchInputEvents?.compositionend()
}

function onSearchBoxClear(e: Event): void {
  const val = (e.target as HTMLInputElement).value
  emit('update:searchKw', val)
  props.searchInputEvents?.search()
}

defineExpose({
  reloadBranchOptions: () => dispBranchFilterRef.value?.reload()
})
</script>
