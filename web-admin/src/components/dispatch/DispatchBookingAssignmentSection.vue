<template>
  <!-- SECTION 3: DRIVER & VEHICLE ASSIGNMENT + STATUS & PAYMENT -->
  <section class="nr-disp-sec" data-testid="sec_disp_assignment">
    <div class="nr-disp-sec-head">
      <div class="nr-disp-sec-title">
        <span class="nr-disp-sec-step">3</span>
        <span>{{ bi('Phân công Tài xế – Xe & Trạng thái Thanh toán', '運転手・車両割当と精算区分', 'Driver, Vehicle Assignment & Payment') }}</span>
      </div>
    </div>

    <div class="grid grid-cols-1 md:grid-cols-2 gap-3.5">
      <div class="field">
        <label class="nr-disp-label req">{{ bi('Tài xế – Xe mặc định', '運転手・担当車両', 'Driver & Paired Vehicle') }}</label>
        <NoriMasterSelect
          v-model="form.driverId"
          :invalid="Boolean(err('driverId'))"
          :fetch-key="dispatchWindowKey"
          :fetch-page="fetchDispatchDriverPage"
          :resolve-selected="resolveDispatchDriverOption"
          :placeholder="`— ${bi('Chưa chọn (Có thể lưu nháp)', '未選択（下書き保存可）', 'Not Selected (Draft OK)')} —`"
          :search-placeholder="bi('Tìm mã TX, họ tên, SĐT, bằng lái, biển số...', '運転手ID・氏名・電話・免許・車番で検索...', 'Search driver ID, name, phone, license, plate...')"
          test-id="sel_disp_driver"
          @change="(val, opt) => emit('driverChange', val, opt)"
          @blur="touch('driverId')"
        />
        <div v-if="err('driverId')" class="field-error">{{ err('driverId') }}</div>
      </div>

      <div class="field">
        <label class="nr-disp-label req">{{ bi('Xe sử dụng (Mặc định theo TX / Đổi xe BU)', '使用車両（標準車／代替車へ変更可）', 'Vehicle (Paired Default / Override for BU)') }}</label>
        <NoriMasterSelect
          v-model="form.vehicleId"
          :invalid="Boolean(err('vehicleId'))"
          :fetch-key="dispatchWindowKey"
          :fetch-page="fetchDispatchVehiclePage"
          :resolve-selected="resolveDispatchVehicleOption"
          :placeholder="`— ${bi('Chưa chọn (Có thể lưu nháp)', '未選択（下書き保存可）', 'Not Selected (Draft OK)')} —`"
          :search-placeholder="bi('Tìm biển số, dòng xe, mã xe, chi nhánh...', '車両番号・車種・車両ID・拠点で検索...', 'Search plate, model, vehicle ID, branch...')"
          test-id="sel_disp_vehicle"
          @change="emit('vehicleChange')"
          @blur="touch('vehicleId')"
        />
        <div v-if="err('vehicleId')" class="field-error">{{ err('vehicleId') }}</div>
      </div>
    </div>

    <div
      class="grid grid-cols-1 gap-3.5 mt-3"
      :class="form.paymentType === 'cash' ? 'md:grid-cols-3' : 'md:grid-cols-2'"
    >
      <div class="field">
        <label class="nr-disp-label">{{ bi('Trạng thái điều phối', 'ステータス', 'Dispatch Status') }}</label>
        <select v-model="form.colorState" class="input" data-testid="sel_disp_color_state">
          <option value="green">{{ bi('🟢 Đủ thông tin', '🟢 手配完了', '🟢 Confirmed') }}</option>
          <option value="yellow">{{ bi('🟡 Chờ bổ sung', '🟡 情報未確定', '🟡 Pending Info') }}</option>
          <option value="keep">{{ bi('⚪ Giữ chỗ tạm', '⚪ 仮予約', '⚪ Tentative Hold') }}</option>
        </select>
      </div>

      <div class="field">
        <label class="nr-disp-label">{{ bi('Thanh toán / Thu tiền', '決済方法', 'Payment') }}</label>
        <select v-model="form.paymentType" class="input" data-testid="sel_disp_payment">
          <option value="invoice">{{ bi('Công nợ', '請求書払い', 'Corporate Invoice') }}</option>
          <option value="cash">{{ bi('Thu tiền mặt', '現金精算', 'Cash Payment') }}</option>
        </select>
      </div>

      <div v-if="form.paymentType === 'cash'" class="field">
        <label class="nr-disp-label req">{{ bi('Số tiền cần thu (VND)', '回収金額 (VND)', 'Cash Amount to Collect (VND)') }}</label>
        <NoriNumberInput
          v-model="form.cashAmount"
          string-model
          empty-as="empty"
          :show-zero-when-cleared-on-blur="false"
          class="input"
          :class="{ invalid: Boolean(err('cashAmount')) }"
          data-testid="inp_disp_cash_amount"
          placeholder="VD: 2,500,000"
          @input="touch('cashAmount')"
          @blur="touch('cashAmount')"
        />
        <div v-if="err('cashAmount')" class="field-error">{{ err('cashAmount') }}</div>
      </div>
    </div>
  </section>

  <!-- SECTION 4: PICKUP -> DROP-OFF ROUTE & GOOGLE MAPS -->
  <section class="nr-disp-sec" data-testid="sec_disp_route">
    <div class="nr-disp-sec-head">
      <div class="nr-disp-sec-title">
        <span class="nr-disp-sec-step">4</span>
        <span>{{ bi('Lộ trình Đón → Trả & Link Google Maps', '乗降ルート・GoogleマップURL', 'Pickup → Drop-off Route & Google Maps') }}</span>
      </div>
    </div>
    <NoriMultiStopRouteInput
      v-model:route-value="form.route"
      v-model:maps-url-value="form.mapsUrl"
      :route-error="err('route')"
      :maps-url-error="err('mapsUrl')"
      :bi="bi"
      @touch-route="touch('route')"
      @touch-maps-url="touch('mapsUrl')"
    />
  </section>
</template>

<script setup lang="ts">
import { useNori } from '~/composables/useNori'
import type { DispValidationField, DispatchBookingFormModel } from '~/lib/dispatchSeriesHelpers'
import NoriMasterSelect, {
  type MasterSelectFetchParams,
  type MasterSelectOption,
  type MasterSelectPageResult
} from '~/components/nori/NoriMasterSelect.vue'
import NoriMultiStopRouteInput from '~/components/nori/NoriMultiStopRouteInput.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'

defineProps<{
  form: DispatchBookingFormModel
  dispatchWindowKey: string
  fetchDispatchDriverPage: (params: MasterSelectFetchParams) => Promise<MasterSelectPageResult>
  resolveDispatchDriverOption: (val: string) => Promise<MasterSelectOption | null>
  fetchDispatchVehiclePage: (params: MasterSelectFetchParams) => Promise<MasterSelectPageResult>
  resolveDispatchVehicleOption: (val: string) => Promise<MasterSelectOption | null>
  err: (field: DispValidationField) => string
  touch: (field: DispValidationField) => void
}>()

const emit = defineEmits<{
  driverChange: [val: string, opt: MasterSelectOption | null]
  vehicleChange: []
}>()

const { bi } = useNori()
</script>
