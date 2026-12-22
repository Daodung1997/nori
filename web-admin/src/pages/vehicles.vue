<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_page_title">
          {{ bi('🚘 Quản lý Xe', '🚘 車両管理', '🚘 Vehicle Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <button
        type="button"
        class="btn btn-primary"
        data-testid="btn_add_vehicle"
        @click="openVeh(null)"
      >
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Thêm Xe mới', '車両を登録', 'Add Vehicle') }}</span>
      </button>
    </div>

    <!-- Inspection Expiry Alert Banner (Due / Overdue in Red + Expiring within 1 Month / 30 Days) -->
    <div
      v-if="inspectionAlerts.length"
      class="mb-3.5 rounded-xl border p-3.5 flex flex-col gap-2.5"
      :class="inspectionDueCount > 0 ? 'border-rose-300 bg-rose-50/90 text-rose-950' : 'border-amber-300 bg-amber-50/90 text-amber-950'"
      data-testid="bnr_inspection_expiry"
    >
      <div class="flex flex-wrap items-center justify-between gap-2">
        <div class="font-extrabold text-[13.5px] flex items-center gap-1.5">
          <span>{{ inspectionDueCount > 0 ? '🚨' : '⚠️' }}</span>
          <span>
            {{ bi(
              `Cảnh báo hạn đăng kiểm xe (trước 1 tháng): ${inspectionDueCount} xe đã đến hạn · ${inspectionSoonCount} xe sắp hết hạn trong ≤ 30 ngày`,
              `車検満了アラート（1ヶ月前通知）: 期限到来 ${inspectionDueCount}台 · 30日以内満了 ${inspectionSoonCount}台`,
              `Vehicle Inspection Alerts (1-month advance notice): ${inspectionDueCount} due/overdue · ${inspectionSoonCount} expiring within 30 days`
            ) }}
          </span>
        </div>
        <div class="flex items-center gap-1.5 flex-wrap">
          <button
            v-if="inspectionDueCount > 0"
            type="button"
            class="btn btn-sm btn-danger"
            data-testid="btn_filter_inspection_due"
            @click="filterStatus = filterStatus === 'inspection_due' ? '' : 'inspection_due'; onFilterChange()"
          >
            {{ filterStatus === 'inspection_due'
              ? bi('Hiện tất cả xe', 'すべて表示', 'Show All')
              : bi(`Lọc xe đến hạn (${inspectionDueCount})`, `期限到来 (${inspectionDueCount})`, `Filter Due (${inspectionDueCount})`) }}
          </button>
          <button
            v-if="inspectionSoonCount > 0"
            type="button"
            class="btn btn-sm btn-warn"
            data-testid="btn_filter_inspection_soon"
            @click="filterStatus = filterStatus === 'inspection_soon' ? '' : 'inspection_soon'; onFilterChange()"
          >
            {{ filterStatus === 'inspection_soon'
              ? bi('Hiện tất cả xe', 'すべて表示', 'Show All')
              : bi(`Sắp đến hạn ≤ 1 tháng (${inspectionSoonCount})`, `1ヶ月以内 (${inspectionSoonCount})`, `Expiring ≤ 1 Month (${inspectionSoonCount})`) }}
          </button>
        </div>
      </div>
      <div class="flex flex-wrap items-center gap-1.5">
        <button
          v-for="ia in inspectionAlerts"
          :key="ia.id"
          type="button"
          class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-lg border text-[11.5px] font-bold cursor-pointer transition-opacity hover:opacity-90"
          :class="ia.inspection_status === 'DUE' ? 'bg-rose-600 text-white border-rose-700' : 'bg-white text-amber-900 border-amber-300'"
          :data-testid="`pill_inspection_alert_${ia.id}`"
          @click="openVeh(ia.id)"
        >
          <span>{{ ia.inspection_status === 'DUE' ? '🚨' : '⚠️' }}</span>
          <span>{{ ia.plate }} ({{ ia.model }})</span>
          <span>· {{ formatInspectionDaysLabel(ia.inspection_days_left, ia.inspection_status) }}</span>
          <span class="opacity-85">[{{ ia.inspection_expiry_date }}]</span>
        </button>
      </div>
    </div>

    <!-- Idle Engine Warm-Up Alert Banner -->
    <div
      v-if="idleVehicles.length"
      class="alert warn mb-3.5 flex items-center gap-3 flex-wrap"
      data-testid="bnr_idle_engine"
    >
      <div class="flex-1">
        <b>🔑 {{ bi('Xe đỗ bãi nhiều ngày cần nổ máy kiểm tra:', '長期未稼働車両のエンジン始動点検アラート：', 'Idle vehicles needing warm-up check:') }}</b>
        <span
          v-for="iv in idleVehicles"
          :key="iv.id"
          class="badge warn mx-1 my-0.5"
        >
          {{ iv.plate }} ({{ iv.model }}) — {{ iv.idleDays }} {{ bi('ngày', '日', 'days') }}
        </span>
      </div>
      <button
        type="button"
        class="btn btn-sm btn-warn"
        @click="scheduleEngineStart(idleVehicles[0]!.id)"
      >
        🔑 {{ bi('Lên lịch kiểm tra', '始動点検を登録', 'Schedule Check') }}
      </button>
    </div>

    <div class="card">
      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div class="field w-[240px]">
          <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
          <NoriMasterSelect
            ref="vehBranchFilterRef"
            v-model="filterBranch"
            :fetch-page="branchFilterLoader.fetchPage"
            :resolve-selected="branchFilterLoader.resolveSelected"
            :placeholder="bi('Tất cả chi nhánh', '全拠点', 'All Branches')"
            :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称・地域で検索...', 'Search branch code, name, region...')"
            test-id="sel_veh_branch"
            @change="onFilterChange"
          />
        </div>
        <div class="field w-[250px]">
          <label>{{ bi('Trạng thái', '車両状態', 'Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_veh_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="ready">{{ bi('Sẵn sàng hoạt động', '稼働可能', 'Available') }}</option>
            <option value="inspection_due">{{ bi('🚨 Đến hạn / Quá hạn đăng kiểm', '🚨 車検期限到来・超過', '🚨 Inspection Due / Overdue') }}</option>
            <option value="inspection_soon">{{ bi('⚠️ Gần đến hạn đăng kiểm (≤ 1 tháng)', '⚠️ 車検満了1ヶ月以内', '⚠️ Inspection Expiring (≤ 1 Month)') }}</option>
            <option value="maint">{{ bi('Bảo dưỡng / Đăng kiểm', '整備・車検中', 'Maintenance & Inspection') }}</option>
            <option value="idle">{{ bi('Cần nổ máy kiểm tra', '要エンジン始動点検', 'Warm-up Check Needed') }}</option>
            <option value="spare">{{ bi('Xe dự phòng', '予備車両', 'Spare Vehicle') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[210px]">
          <label>{{ bi('Tìm Biển số / Dòng xe', 'ナンバー・車種検索', 'Search Plate / Model') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_veh"
            :placeholder="bi('Nhập biển số 29LD, Innova, THACO...', 'ナンバープレート・車種を入力...', 'Enter plate 29LD, Innova, THACO...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>
      </div>

      <div class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_vehicles">
          <thead>
            <tr>
              <th>{{ bi('Mã xe', '車両ID', 'Vehicle ID') }}</th>
              <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
              <th>{{ bi('Biển số xe', '車両番号', 'License Plate') }}</th>
              <th>{{ bi('Dòng xe', '車種', 'Vehicle Model') }}</th>
              <th>{{ bi('Màu sắc', '車体色', 'Color') }}</th>
              <th>{{ bi('Số chỗ', '乗車定員', 'Seats') }}</th>
              <th>{{ bi('Bằng lái tối thiểu', '必要免許', 'Min License') }}</th>
              <th>{{ bi('Tài xế phụ trách', '担当運転手', 'Assigned Driver') }}</th>
              <th>{{ bi('ODO hiện tại', '現在ODO', 'Current ODO') }}</th>
              <th>{{ bi('Hạn đăng kiểm', '車検満了日', 'Inspection Expiry') }}</th>
              <th>{{ bi('Số ngày đỗ', '未稼働日数', 'Idle Days') }}</th>
              <th>{{ bi('Trạng thái kỹ thuật', '車両状態', 'Vehicle Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!vehicles.length">
              <td colspan="13" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="v in vehicles"
              :key="v.id"
              :data-testid="`row_vehicle_${v.id}`"
              :data-inspection-status="v.inspection_status || 'UNSET'"
              :class="vehicleRowClass(v)"
            >
              <td><b>{{ v.id }}</b></td>
              <td><span class="badge">{{ branchName(v.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap">
                <b :class="v.inspection_status === 'DUE' ? 'text-rose-800' : ''">🚘 {{ v.plate }}</b>
              </td>
              <td class="whitespace-nowrap">{{ v.model }}</td>
              <td>{{ tri(v, 'color') }}</td>
              <td class="whitespace-nowrap"><b>{{ v.seats }} {{ bi('chỗ', '席', 'seats') }}</b></td>
              <td><span class="badge info">≥{{ v.minLicense }}</span></td>
              <td class="whitespace-nowrap">
                <b v-if="v.paired_driver_name">{{ v.paired_driver_name }}</b>
                <span v-else class="badge teal">{{ bi('Xe dự phòng', '予備車両', 'Spare Pool') }}</span>
              </td>
              <td class="whitespace-nowrap"><b>{{ (v.odo || 0).toLocaleString() }} km</b></td>
              <td class="whitespace-nowrap">
                <template v-if="v.inspection_expiry_date">
                  <div
                    class="font-extrabold text-[12.5px]"
                    :class="v.inspection_status === 'DUE' ? 'text-rose-700' : (v.inspection_status === 'EXPIRING_SOON' ? 'text-amber-700' : 'text-slate-800')"
                  >
                    {{ v.inspection_expiry_date }}
                  </div>
                  <span
                    class="badge mt-0.5"
                    :class="v.inspection_status === 'DUE' ? 'danger' : (v.inspection_status === 'EXPIRING_SOON' ? 'warn' : 'ok')"
                  >
                    {{ formatInspectionDaysLabel(v.inspection_days_left, v.inspection_status) }}
                  </span>
                </template>
                <span v-else class="muted text-[12px]">—</span>
              </td>
              <td
                class="whitespace-nowrap"
                :class="v.idleDays >= 5 ? 'text-[#B45309] font-bold' : 'text-[#475569]'"
              >
                {{ v.idleDays >= 5 ? `⚠️ ${v.idleDays}d` : `${v.idleDays || 0}d` }}
              </td>
              <td class="whitespace-nowrap">
                <template v-if="v.active_maint">
                  <span class="badge danger">🔴 {{ maintTypeLabel(v.active_maint.type) }}</span>
                  <div class="text-[11px] text-[#991B1B] font-semibold mt-0.5">
                    📅 {{ shortDate(v.active_maint.from) }} → {{ shortDate(v.active_maint.to) }}
                  </div>
                </template>
                <template v-else>
                  <span class="badge ok">● {{ bi('Sẵn sàng', '稼働可', 'Ready') }}</span>
                  <div v-if="v.next_maint" class="text-[11px] text-[#B45309] mt-0.5">
                    📅 {{ bi('Sắp tới:', '予定:', 'Next:') }} {{ maintTypeLabel(v.next_maint.type) }} ({{ shortDate(v.next_maint.from) }})
                  </div>
                </template>
              </td>
              <td>
                <div class="flex gap-1.5 flex-nowrap">
                  <button
                    v-if="v.inspection_status === 'DUE' || v.inspection_status === 'EXPIRING_SOON'"
                    type="button"
                    class="btn btn-sm btn-teal"
                    :data-testid="`btn_renew_inspection_${v.id}`"
                    :disabled="renewingVehId === v.id"
                    :title="bi('Gia hạn đăng kiểm nhanh thêm 12 tháng', '車検満了日を12ヶ月延長', 'Quick renew inspection +12 months')"
                    @click="quickRenewInspection(v)"
                  >
                    🪪 {{ bi('Gia hạn ĐK', '車検更新', 'Renew') }}
                  </button>
                  <button type="button" class="btn btn-sm" @click="openVeh(v.id)">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="v.active_maint ? 'btn-teal' : 'btn-danger'"
                    @click="toggleMaint(v)"
                  >
                    {{ v.active_maint ? bi('✔ Hoàn tất', '✔ 完了', '✔ Complete') : `🔧 ${bi('Bảo dưỡng', '整備', 'Maintain')}` }}
                  </button>
                  <button
                    v-if="v.idleDays >= 5"
                    type="button"
                    class="btn btn-sm btn-warn"
                    @click="scheduleEngineStart(v.id)"
                  >
                    🔑 {{ bi('Nổ máy', '始動', 'Warm-up') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm btn-danger"
                    @click="deleteVeh(v.id)"
                  >
                    🗑️
                  </button>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <NoriPagination
        v-model:page="page"
        v-model:page-size="pageSize"
        :total="totalCount"
      />
    </div>

    <!-- Modal Add / Edit Vehicle -->
    <div v-if="modalOpen" class="nr-modal-backdrop" data-testid="dlg_vehicle_form" @click.self="!savingVeh && (modalOpen = false)">
      <div class="nr-modal nr-modal-lg">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <Car class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ curVehId ? bi('Chỉnh sửa Phương tiện & Bảo dưỡng', '車両情報・整備設定の編集', 'Edit Vehicle & Maintenance') : bi('Thêm Phương tiện mới', '新規車両の登録', 'Register New Vehicle') }}</div>
              <div class="nr-modal-sub">{{ bi('Cấu hình thông số xe, hạng bằng lái tối thiểu và lịch khóa kỹ thuật', 'ナンバー・定員・必要免許・整備期間を設定', 'Configure plate, seating, license requirement, and maintenance schedule') }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingVeh" @click="modalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>
        <div class="nr-modal-body">
          <NoriFormLoading :loading="vehModalLoading" :submitting="savingVeh" :rows="4">
            <div class="form-grid">
              <div class="field">
                <label class="req">{{ bi('Biển số xe', 'ナンバープレート', 'License Plate') }}</label>
                <input
                  v-model="form.plate"
                  class="input"
                  :class="{ invalid: Boolean(err('plate')) }"
                  data-testid="inp_veh_plate"
                  :disabled="savingVeh"
                  placeholder="VD: 29K-111.22"
                  maxlength="20"
                  @input="onPlateInput"
                  @blur="touch('plate')"
                >
                <div v-if="err('plate')" class="field-error">{{ err('plate') }}</div>
              </div>
              <div class="field">
                <label class="req">{{ bi('Dòng xe & Năm SX', '車種・年式', 'Vehicle Model & Year') }}</label>
                <input
                  v-model="form.model"
                  class="input"
                  :class="{ invalid: Boolean(err('model')) }"
                  data-testid="inp_veh_model"
                  :disabled="savingVeh"
                  placeholder="VD: Toyota Innova Cross (2026)"
                  maxlength="100"
                  @input="touch('model')"
                  @blur="touch('model')"
                >
                <div v-if="err('model')" class="field-error">{{ err('model') }}</div>
              </div>
              <div class="field">
                <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
                <NoriMasterSelect
                  v-model="form.branch"
                  :fetch-page="activeBranchLoader.fetchPage"
                  :resolve-selected="activeBranchLoader.resolveSelected"
                  :disabled="savingVeh"
                  :clearable="false"
                  :placeholder="bi('-- Chọn chi nhánh --', '-- 拠点を選択 --', '-- Select branch --')"
                  :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称で検索...', 'Search branch code, name...')"
                  test-id="sel_veh_form_branch"
                />
              </div>
              <div class="field">
                <label>{{ bi('Màu xe', '車体色', 'Color') }}</label>
                <input v-model="form.color" class="input" data-testid="inp_veh_color" :disabled="savingVeh" placeholder="VD: Trắng" maxlength="30">
              </div>
              <div class="field">
                <label>{{ bi('Số chỗ ngồi', '乗車定員', 'Seating Capacity') }}</label>
                <input
                  v-model.number="form.seats"
                  type="number"
                  class="input"
                  :class="{ invalid: Boolean(err('seats')) }"
                  data-testid="inp_veh_seats"
                  :disabled="savingVeh"
                  @input="onSeatsInput(); touch('seats')"
                  @blur="touch('seats')"
                >
                <div v-if="err('seats')" class="field-error">{{ err('seats') }}</div>
              </div>
              <div class="field">
                <label>{{ bi('Bằng lái tối thiểu yêu cầu', '必要最低免許区分', 'Minimum License Class') }}</label>
                <select v-model="form.minLicense" class="input" data-testid="sel_veh_min_license" :disabled="savingVeh">
                  <option value="B2">{{ bi('Hạng B2', '免許 B2', 'Class B2') }}</option>
                  <option value="C">{{ bi('Hạng C', '免許 C', 'Class C') }}</option>
                  <option value="D">{{ bi('Hạng D', '免許 D', 'Class D') }}</option>
                  <option value="D2">{{ bi('Hạng D2', '免許 D2', 'Class D2') }}</option>
                  <option value="E">{{ bi('Hạng E', '免許 E', 'Class E') }}</option>
                </select>
              </div>
              <div class="field">
                <label>{{ bi('Chỉ số ODO hiện tại (km)', '現在ODOメーター (km)', 'Current ODO (km)') }}</label>
                <input
                  v-model.number="form.odo"
                  type="number"
                  class="input"
                  :class="{ invalid: Boolean(err('odo')) }"
                  data-testid="inp_veh_odo"
                  :disabled="savingVeh"
                  @input="touch('odo')"
                  @blur="touch('odo')"
                >
                <div v-if="err('odo')" class="field-error">{{ err('odo') }}</div>
              </div>
              <div class="field">
                <div class="flex items-center justify-between gap-1.5 mb-1">
                  <label class="!mb-0">{{ bi('Thời hạn đăng kiểm (Đến ngày)', '車検満了日', 'Inspection Expiry Date') }}</label>
                  <div class="flex items-center gap-1">
                    <button
                      type="button"
                      class="px-1.5 py-0.5 rounded border border-blue-200 bg-blue-50 text-blue-700 text-[10.5px] font-bold cursor-pointer hover:bg-blue-100"
                      :disabled="savingVeh"
                      @click="applyInspectionPresetMonths(6)"
                    >
                      +6T
                    </button>
                    <button
                      type="button"
                      class="px-1.5 py-0.5 rounded border border-blue-200 bg-blue-50 text-blue-700 text-[10.5px] font-bold cursor-pointer hover:bg-blue-100"
                      :disabled="savingVeh"
                      @click="applyInspectionPresetMonths(12)"
                    >
                      +1N
                    </button>
                    <button
                      type="button"
                      class="px-1.5 py-0.5 rounded border border-blue-200 bg-blue-50 text-blue-700 text-[10.5px] font-bold cursor-pointer hover:bg-blue-100"
                      :disabled="savingVeh"
                      @click="applyInspectionPresetMonths(24)"
                    >
                      +2N
                    </button>
                  </div>
                </div>
                <NoriDatePicker
                  v-model="form.inspectionExpiry"
                  test-id="inp_veh_inspection_expiry"
                  :disabled="savingVeh"
                />
              </div>
              <div class="field">
                <label>{{ bi('Trạng thái Bảo dưỡng / Đăng kiểm', '整備・車検状態', 'Maintenance / Inspection Status') }}</label>
                <select v-model="form.maintType" class="input" data-testid="sel_veh_maint_type" :disabled="savingVeh">
                  <option value="">{{ bi('Sẵn sàng hoạt động', '稼働可能', 'Available') }}</option>
                  <option value="Repair">{{ bi('Đang sửa chữa', '修理中', 'Under Repair') }}</option>
                  <option value="Registry">{{ bi('Đi đăng kiểm', '車検中', 'Inspection') }}</option>
                  <option value="Repaint">{{ bi('Đồng sơn / Bảo dưỡng', '塗装・定期整備', 'Bodywork & Maintenance') }}</option>
                </select>
              </div>
              <template v-if="form.maintType">
                <div class="field">
                  <label class="req">{{ bi('Bảo dưỡng Từ ngày', '整備・車検 開始日', 'Maintenance From') }}</label>
                  <NoriDatePicker
                    v-model="form.maintFrom"
                    :invalid="Boolean(err('maintFrom'))"
                    test-id="inp_veh_maint_from"
                    :disabled="savingVeh"
                    @input="touch('maintFrom'); touch('maintTo')"
                    @blur="touch('maintFrom')"
                  />
                  <div v-if="err('maintFrom')" class="field-error">{{ err('maintFrom') }}</div>
                </div>
                <div class="field">
                  <label class="req">{{ bi('Bảo dưỡng Đến ngày', '整備・車検 終了日', 'Maintenance To') }}</label>
                  <NoriDatePicker
                    v-model="form.maintTo"
                    :invalid="Boolean(err('maintTo'))"
                    test-id="inp_veh_maint_to"
                    :disabled="savingVeh"
                    @input="touch('maintTo')"
                    @blur="touch('maintTo')"
                  />
                  <div v-if="err('maintTo')" class="field-error">{{ err('maintTo') }}</div>
                </div>
              </template>
            </div>
          </NoriFormLoading>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" data-testid="btn_veh_cancel" :disabled="savingVeh" @click="modalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
          </button>
          <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_veh_save" :disabled="vehModalLoading || savingVeh" @click="saveVeh">
            <Loader2 v-if="savingVeh" class="w-4 h-4 animate-spin shrink-0" />
            <Save v-else class="w-4 h-4 shrink-0" />
            <span>{{ savingVeh ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu thông tin Xe', '車両を保存', 'Save Vehicle') }}</span>
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { Car, Loader2, Plus, Save, X } from 'lucide-vue-next'
import type { LicenseClass, MaintType } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { createBranchMasterLoader } from '~/composables/useMasterSelectLoaders'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect from '~/components/nori/NoriMasterSelect.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface BranchRow {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  status: string
}

interface MaintPeriodDto {
  id: string
  type: MaintType
  from: string
  to: string
  note: string
}

interface VehicleRowDto {
  id: string
  branch: string
  branch_id: string
  plate: string
  model: string
  seats: number
  minLicense: LicenseClass
  color_vi: string
  color_ja: string
  color_en: string
  odo: number
  idleDays: number
  inspection_expiry_date?: string
  inspection_days_left?: number | null
  inspection_status?: 'DUE' | 'EXPIRING_SOON' | 'VALID' | 'UNSET' | string
  paired_driver_id?: string | null
  paired_driver_name?: string | null
  active_maint?: MaintPeriodDto | null
  next_maint?: MaintPeriodDto | null
  maintPeriods: MaintPeriodDto[]
}

interface IdleVehicleDto {
  id: string
  plate: string
  model: string
  idleDays: number
}

interface InspectionAlertDto {
  id: string
  plate: string
  model: string
  branch: string
  inspection_expiry_date: string
  inspection_days_left: number
  inspection_status: 'DUE' | 'EXPIRING_SOON' | string
}

const {
  TODAY,
  addDaysIso,
  bi,
  tri,
  shortDate,
  msgText,
  toast,
  branchName,
  maintTypeLabel
} = useNori()

const branchList = ref<BranchRow[]>([])
const vehicles = ref<VehicleRowDto[]>([])
const idleVehicles = ref<IdleVehicleDto[]>([])
const inspectionAlerts = ref<InspectionAlertDto[]>([])
const inspectionDueCount = ref(0)
const inspectionSoonCount = ref(0)
const totalCount = ref(0)

const filterBranch = ref('')
const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

const vehBranchFilterRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const branchFilterLoader = createBranchMasterLoader({ activeOnly: false, valueField: 'code' })
const activeBranchLoader = createBranchMasterLoader({ activeOnly: true, valueField: 'code' })

let searchTimer: ReturnType<typeof setTimeout> | null = null

const activeBranches = computed(() => branchList.value.filter(b => b.status !== 'inactive'))

async function loadBranches(): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<{ items: BranchRow[] }>('/branches?per_page=100')
    if (status === 200 && envelope.ok && envelope.data) {
      branchList.value = envelope.data.items
    }
  } catch {
    // handled by apiRequest
  }
}

async function loadVehicles(): Promise<void> {
  try {
    const qs = buildQuery({
      branch: filterBranch.value,
      status: filterStatus.value,
      q: searchKw.value.trim(),
      page: page.value,
      per_page: pageSize.value
    })
    const { status, envelope } = await apiRequest<{
      items: VehicleRowDto[]
      idle_vehicles: IdleVehicleDto[]
      inspection_alerts?: InspectionAlertDto[]
      inspection_due_count?: number
      inspection_soon_count?: number
      total: number
    }>(`/vehicles${qs}`)
    if (status === 200 && envelope.ok && envelope.data) {
      vehicles.value = envelope.data.items
      idleVehicles.value = envelope.data.idle_vehicles || []
      inspectionAlerts.value = envelope.data.inspection_alerts || []
      inspectionDueCount.value = envelope.data.inspection_due_count || 0
      inspectionSoonCount.value = envelope.data.inspection_soon_count || 0
      totalCount.value = envelope.data.total
    }
  } catch {
    // handled by apiRequest
  }
}

function onFilterChange(): void {
  page.value = 1
  void loadVehicles()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadVehicles()
  }, 250)
}

watch([page, pageSize], () => {
  void loadVehicles()
})

onMounted(() => {
  void loadBranches()
  void loadVehicles()
})

onNoriRealtime(['vehicles', 'drivers', 'branches'], () => {
  void loadBranches()
  void loadVehicles()
  void vehBranchFilterRef.value?.reload()
})

async function toggleMaint(v: VehicleRowDto): Promise<void> {
  try {
    markLocalSyncActivity()
    if (v.active_maint) {
      const { status, envelope } = await apiRequest(
        `/vehicles/${encodeURIComponent(v.id)}/maintenance/${encodeURIComponent(v.active_maint.id)}`,
        { method: 'DELETE' }
      )
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-COM-E01', 'Error')
        return
      }
    } else {
      const { status, envelope } = await apiRequest(
        `/vehicles/${encodeURIComponent(v.id)}/maintenance`,
        {
          method: 'POST',
          body: {
            maint_type: 'REPAIR',
            from_date: TODAY,
            to_date: TODAY,
            note: ''
          }
        }
      )
      if (status !== 200 || !envelope.ok) {
        toast(envelope.code || 'MSG-COM-E01', 'Error')
        return
      }
    }
    await loadVehicles()
    toast('MSG-WEB-S05', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVeh.value = false
  }
}

async function scheduleEngineStart(vehId: string): Promise<void> {
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/vehicles/${encodeURIComponent(vehId)}/warmup`, {
      method: 'POST',
      body: {
        scheduled_date: TODAY,
        note: 'Nổ máy bảo quản ắc-quy 20 phút tại bãi'
      }
    })
    if (status === 200 && envelope.ok) {
      await loadVehicles()
      toast('MSG-WEB-S13', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVeh.value = false
  }
}

async function deleteVeh(vehId: string): Promise<void> {
  if (import.meta.client && !window.confirm(msgText('MSG-COM-C01'))) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/vehicles/${encodeURIComponent(vehId)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      await loadVehicles()
      toast('MSG-COM-S01', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVeh.value = false
  }
}

function vehicleRowClass(v: VehicleRowDto): string {
  if (v.inspection_status === 'DUE') {
    return 'row-danger !bg-rose-50/90 text-rose-950'
  }
  if (v.active_maint) {
    return 'row-danger'
  }
  if (v.inspection_status === 'EXPIRING_SOON' || v.idleDays >= 5) {
    return 'row-warn'
  }
  return ''
}

function formatInspectionDaysLabel(daysLeft?: number | null, st?: string): string {
  const d = Number(daysLeft ?? 0)
  if (st === 'DUE' || d <= 0) {
    return d === 0
      ? bi('🚨 Đến hạn hôm nay', '🚨 本日満了', '🚨 Due today')
      : bi(`🚨 Quá hạn ${Math.abs(d)} ngày`, `🚨 ${Math.abs(d)}日超過`, `🚨 Overdue ${Math.abs(d)}d`)
  }
  if (st === 'EXPIRING_SOON' || d <= 30) {
    return bi(`⚠️ Còn ${d} ngày`, `⚠️ 残り${d}日`, `⚠️ ${d}d left`)
  }
  return bi(`✅ Còn ${d} ngày`, `✅ 残り${d}日`, `✅ ${d}d left`)
}

function applyInspectionPresetMonths(months: number): void {
  form.inspectionExpiry = addDaysIso(TODAY, months * 30)
}

const modalOpen = ref(false)
const curVehId = ref<string | null>(null)
const editingMaintPeriods = ref<MaintPeriodDto[]>([])
const form = reactive({
  plate: '',
  model: '',
  branch: 'HN',
  color: 'Trắng',
  seats: 7,
  minLicense: 'B2' as LicenseClass,
  odo: 0,
  inspectionExpiry: addDaysIso(TODAY, 365),
  maintType: '' as MaintType,
  maintFrom: TODAY,
  maintTo: TODAY
})

type VehField = 'plate' | 'model' | 'seats' | 'odo' | 'maintFrom' | 'maintTo'

const { touch, err, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<VehField>(() => {
  const plate = form.plate.trim()
  const model = form.model.trim()
  const seatsNum = Number(form.seats)
  const odoNum = Number(form.odo)
  return {
    plate: !plate
      ? msgText('MSG-COM-E02', ['Biển số xe', '車両番号', 'License Plate'])
      : '',
    model: !model
      ? msgText('MSG-COM-E02', ['Dòng xe', '車種', 'Vehicle Model'])
      : '',
    seats: !Number.isFinite(seatsNum) || seatsNum < 2 || seatsNum > 60
      ? bi('Số chỗ ngồi phải từ 2 đến 60 chỗ.', '乗車定員は2〜60席の範囲で入力してください。', 'Seats must be between 2 and 60.')
      : '',
    odo: Number.isNaN(odoNum) || odoNum < 0
      ? bi('Chỉ số ODO không được âm.', 'ODOメーターは0以上で入力してください。', 'ODO cannot be negative.')
      : '',
    maintFrom: form.maintType && !form.maintFrom
      ? msgText('MSG-COM-E02', ['Bảo dưỡng Từ ngày', '整備・車検 開始日', 'Maintenance From'])
      : '',
    maintTo: form.maintType
      ? (!form.maintTo
          ? msgText('MSG-COM-E02', ['Bảo dưỡng Đến ngày', '整備・車検 終了日', 'Maintenance To'])
          : (form.maintFrom && form.maintTo < form.maintFrom
              ? bi('Ngày kết thúc bảo dưỡng phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
              : ''))
      : ''
  }
})

function onPlateInput(): void {
  touch('plate')
  scheduleRemoteUniqueCheck(
    () => ({ plate_no: form.plate.trim(), exclude_vehicle_id: curVehId.value }),
    key => key === 'plate_no'
      ? {
          field: 'plate',
          text: bi('Biển số xe này đã tồn tại trên CSDL.', 'この車両番号は既に登録されています。', 'License plate already exists in database.')
        }
      : null
  )
}

function onSeatsInput(): void {
  const s = Number(form.seats) || 7
  form.minLicense = s >= 29 ? 'E' : s >= 10 ? 'D' : 'B2'
}

const vehModalLoading = ref(false)
const savingVeh = ref(false)

async function openVeh(id: string | null): Promise<void> {
  resetValidation()
  curVehId.value = id
  const activeBr = activeBranches.value[0]?.code || 'HN'
  modalOpen.value = true
  if (id) {
    let v = vehicles.value.find(x => x.id === id) || null
    vehModalLoading.value = true
    try {
      const { status, envelope } = await apiRequest<VehicleRowDto>(`/vehicles/${encodeURIComponent(id)}`)
      if (status === 200 && envelope.ok && envelope.data) {
        v = envelope.data
      }
    } catch {
      // use table row if available
    } finally {
      vehModalLoading.value = false
    }
    if (!v) {
      modalOpen.value = false
      return
    }
    const curM = v.active_maint || v.next_maint || null
    editingMaintPeriods.value = curM ? [curM] : []
    form.plate = v.plate
    form.model = v.model
    form.branch = v.branch || activeBr
    form.color = tri(v, 'color')
    form.seats = v.seats
    form.minLicense = v.minLicense
    form.odo = v.odo
    form.inspectionExpiry = v.inspection_expiry_date || addDaysIso(TODAY, 365)
    form.maintType = curM ? curM.type : ''
    form.maintFrom = curM ? curM.from : TODAY
    form.maintTo = curM ? curM.to : addDaysIso(TODAY, 2)
  } else {
    vehModalLoading.value = false
    editingMaintPeriods.value = []
    form.plate = ''
    form.model = ''
    form.branch = activeBr
    form.color = 'Trắng'
    form.seats = 7
    form.minLicense = 'B2'
    form.odo = 0
    form.inspectionExpiry = addDaysIso(TODAY, 365)
    form.maintType = ''
    form.maintFrom = TODAY
    form.maintTo = TODAY
  }
}

async function saveVeh(): Promise<void> {
  if (savingVeh.value || vehModalLoading.value) return
  if (!validateAll()) return
  const plate = form.plate.trim()
  const model = form.model.trim()
  const colorVal = form.color.trim() || 'Trắng'
  savingVeh.value = true
  try {
    markLocalSyncActivity()
    const path = curVehId.value ? `/vehicles/${encodeURIComponent(curVehId.value)}` : '/vehicles'
    const method = curVehId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest<{ id: string }>(path, {
      method,
      body: {
        branch_id: form.branch,
        plate_no: plate,
        model_name: model,
        seats: Number(form.seats) || 7,
        min_license: form.minLicense,
        color_vi: colorVal,
        current_odo_km: Number(form.odo) || 0,
        inspection_expiry_date: form.inspectionExpiry || ''
      }
    })
    if (status !== 200 || !envelope.ok || !envelope.data) {
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : (envelope.code || 'MSG-WEB-E03'),
        'Error'
      )
      return
    }
    const vid = curVehId.value || envelope.data.id
    const prevMaint = editingMaintPeriods.value[0] || null
    const maintChanged = !prevMaint
      || prevMaint.type !== form.maintType
      || prevMaint.from !== form.maintFrom
      || prevMaint.to !== form.maintTo
    if (prevMaint && (!form.maintType || maintChanged)) {
      await apiRequest(`/vehicles/${encodeURIComponent(vid)}/maintenance/${encodeURIComponent(prevMaint.id)}`, {
        method: 'DELETE'
      }).catch(() => {})
    }
    if (form.maintType && form.maintFrom && form.maintTo && maintChanged) {
      await apiRequest(`/vehicles/${encodeURIComponent(vid)}/maintenance`, {
        method: 'POST',
        body: {
          maint_type: form.maintType.toUpperCase(),
          from_date: form.maintFrom,
          to_date: form.maintTo,
          note: prevMaint?.note || ''
        }
      }).catch(() => {})
    }
    modalOpen.value = false
    await loadVehicles()
    toast('MSG-WEB-S09', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingVeh.value = false
  }
}

const renewingVehId = ref<string | null>(null)

async function quickRenewInspection(v: VehicleRowDto): Promise<void> {
  if (renewingVehId.value) return
  if (
    import.meta.client
    && !window.confirm(
      bi(
        `Xác nhận gia hạn đăng kiểm thêm 12 tháng cho xe ${v.plate}?`,
        `車両 ${v.plate} の車検満了日を12ヶ月更新しますか？`,
        `Confirm renewing inspection by +12 months for vehicle ${v.plate}?`
      )
    )
  ) {
    return
  }
  renewingVehId.value = v.id
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest<{
      inspection_expiry_date: string
    }>(`/vehicles/${encodeURIComponent(v.id)}/renew-inspection`, {
      method: 'POST',
      body: { add_months: 12 }
    })
    if (status === 200 && envelope.ok && envelope.data) {
      await loadVehicles()
      toast(
        bi(
          `✅ Đã gia hạn đăng kiểm xe ${v.plate} tới ngày ${envelope.data.inspection_expiry_date}`,
          `✅ 車両 ${v.plate} の車検を ${envelope.data.inspection_expiry_date} まで更新しました`,
          `✅ Renewed ${v.plate} inspection until ${envelope.data.inspection_expiry_date}`
        ),
        'Success'
      )
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    renewingVehId.value = null
  }
}
</script>
