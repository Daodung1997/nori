<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_drv_mgmt_title">
          {{ bi('👤 Quản lý Tài xế', '👤 運転手管理', '👤 Driver Management') }}
        </h1>
      </div>
      <div class="spacer" />
      <button
        type="button"
        class="btn btn-primary"
        data-testid="btn_add_driver"
        @click="openDrv(null)"
      >
        <Plus class="w-4 h-4 shrink-0" />
        <span>{{ bi('Thêm Tài xế mới', '運転手を登録', 'Add Driver') }}</span>
      </button>
    </div>

    <div class="card">
      <div class="tabs bg-[#F8FAFC] px-3" data-testid="tab_drv_view">
        <button type="button" :class="{ active: curTab === 'list' }" @click="switchTab('list')">
          {{ bi('👤 Danh sách Tài xế', '👤 運転手一覧', '👤 Driver List') }}
        </button>
        <button type="button" :class="{ active: curTab === 'leave' }" @click="switchTab('leave')">
          {{ bi('📅 Lịch nghỉ trong tháng', '📅 月間休暇スケジュール', '📅 Monthly Leave Schedule') }}
        </button>
      </div>

      <div class="filter-bar border-b border-[var(--nr-border)]">
        <div v-if="curTab === 'leave'" class="field w-[170px]">
          <label>{{ bi('Tháng xem lịch nghỉ', '対象月', 'Leave Month') }}</label>
          <input v-model="leaveMonth" type="month" class="input" data-testid="inp_leave_month" @change="onFilterChange">
        </div>
        <div class="field w-[235px]">
          <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
          <NoriMasterSelect
            ref="drvBranchFilterRef"
            v-model="filterBranch"
            :fetch-page="branchFilterLoader.fetchPage"
            :resolve-selected="branchFilterLoader.resolveSelected"
            :placeholder="bi('Tất cả chi nhánh', '全拠点', 'All Branches')"
            :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称・地域で検索...', 'Search branch code, name, region...')"
            test-id="sel_drv_branch"
            @change="onFilterChange"
          />
        </div>
        <div v-if="curTab === 'list'" class="field w-[185px]">
          <label>{{ bi('Ngoại ngữ tài xế', '語学スキル', 'Driver Languages') }}</label>
          <select v-model="filterLang" class="input" data-testid="sel_drv_lang_skill" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="VI">{{ bi('Tiếng Việt', 'ベトナム語', 'Vietnamese') }}</option>
            <option value="JA">{{ bi('Tiếng Nhật', '日本語', 'Japanese') }}</option>
            <option value="EN">{{ bi('Tiếng Anh', '英語', 'English') }}</option>
          </select>
        </div>
        <div v-if="curTab === 'list'" class="field w-[225px]">
          <label>{{ bi('Trạng thái làm việc', '稼働状態', 'Working Status') }}</label>
          <select v-model="filterStatus" class="input" data-testid="sel_drv_status" @change="onFilterChange">
            <option value="">{{ bi('Tất cả', 'すべて', 'All') }}</option>
            <option value="on">{{ bi('Đang làm việc', '稼働中', 'Active') }}</option>
            <option value="off">{{ bi('Đang nghỉ phép', '休暇中', 'On Leave') }}</option>
            <option value="pool">{{ bi('Tài xế dự phòng', '予備運転手', 'Relief Driver') }}</option>
          </select>
        </div>
        <div class="field flex-1 min-w-[200px]">
          <label>{{ bi('Tìm Tên / SĐT / Email', '氏名・電話・メール検索', 'Search Name / Phone / Email') }}</label>
          <input
            v-model="searchKw"
            class="input"
            data-testid="inp_search_drv"
            :placeholder="bi('Nhập tên tài xế, SĐT 091...', '氏名・電話番号を入力...', 'Enter driver name, phone 091...')"
            maxlength="100"
            @input="onSearchInput"
          >
        </div>
      </div>

      <!-- TAB 1: DRIVER LIST -->
      <div v-if="curTab === 'list'" class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_drivers">
          <thead>
            <tr>
              <th>{{ bi('Mã tài xế', '運転手ID', 'Driver ID') }}</th>
              <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
              <th>{{ bi('Họ tên tài xế', '運転手氏名', 'Driver Name') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Email', 'メールアドレス', 'Email') }}</th>
              <th>{{ bi('Hạng bằng lái', '免許区分', 'License Class') }}</th>
              <th>{{ bi('Ngoại ngữ', '対応言語', 'Languages') }}</th>
              <th>{{ bi('Ngôn ngữ App', 'アプリ言語', 'App Language') }}</th>
              <th>{{ bi('Xe mặc định', '担当車両', 'Default Vehicle') }}</th>
              <th>{{ bi('Xe chạy hôm nay', '本日割当車両', 'Today Assigned Vehicle') }}</th>
              <th>{{ bi('Lịch nghỉ phép', '休暇スケジュール', 'Leave Schedule') }}</th>
              <th>{{ bi('Trạng thái', 'ステータス', 'Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!driverRows.length">
              <td colspan="13" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="d in driverRows"
              :key="d.id"
              :class="d.active_leave ? 'row-warn' : ''"
            >
              <td class="min-w-[95px] whitespace-nowrap"><b>{{ d.id }}</b></td>
              <td><span class="badge">{{ branchName(d.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap"><b>{{ d.name }}</b></td>
              <td class="whitespace-nowrap">{{ d.phone }}</td>
              <td class="whitespace-nowrap">{{ d.email || '—' }}</td>
              <td><span class="badge info">{{ d.license }}</span></td>
              <td>
                <div class="flex flex-nowrap gap-1">
                  <span v-for="lg in d.langs" :key="lg" class="badge teal text-[10.5px]">
                    {{ langFlag(lg) }} {{ lg }}
                  </span>
                </div>
              </td>
              <td>
                <span class="badge">
                  {{ d.appLang === 'ja' ? '🇯🇵 JA' : d.appLang === 'en' ? '🇬🇧 EN' : '🇻🇳 VI' }}
                </span>
              </td>
              <td class="whitespace-nowrap">
                <b v-if="d.default_vehicle_plate">{{ d.default_vehicle_plate }}</b>
                <span v-else class="badge teal">{{ bi('Dự phòng', '予備', 'Backup') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <template v-if="d.today_vehicle_plate || d.default_vehicle_plate">
                  <b>{{ d.today_vehicle_plate || d.default_vehicle_plate }}</b>
                  <span
                    v-if="d.defaultVeh && d.today_vehicle_id && d.today_vehicle_id !== d.defaultVeh"
                    class="badge warn ml-1"
                  >
                    {{ bi('Tạm', '一時', 'Temp') }}
                  </span>
                </template>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="d.active_leave" class="text-[#9A3412] font-bold">
                  {{ shortDate(d.active_leave.from) }} → {{ shortDate(d.active_leave.to) }}
                </span>
                <span v-else-if="d.upcoming_leaves.length" class="muted">
                  {{ shortDate(d.upcoming_leaves[0]?.from) }} → {{ shortDate(d.upcoming_leaves[0]?.to) }}
                </span>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="d.active_leave" class="badge orange">
                  🟠 {{ leaveTypeLabel(d.active_leave.type) }}
                </span>
                <span v-else class="badge ok">
                  ● {{ bi('Đang làm việc', '稼働中', 'Active') }}
                </span>
              </td>
              <td>
                <div class="flex gap-1.5 flex-nowrap">
                  <button type="button" class="btn btn-sm" @click="openDrv(d.id)">
                    ✏️ {{ bi('Sửa', '編集', 'Edit') }}
                  </button>
                  <button
                    type="button"
                    class="btn btn-sm"
                    :class="d.active_leave ? 'btn-warn' : 'btn-teal'"
                    @click="openLeaveModal(d.id)"
                  >
                    📅 {{ bi('Nghỉ', '休暇', 'Leave') }} ({{ (d.leaves || []).length }})
                  </button>
                  <button type="button" class="btn btn-sm btn-danger" @click="deleteDrv(d.id)">
                    🗑️ {{ bi('Xóa', '削除', 'Delete') }}
                  </button>
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>

      <!-- TAB 2: MONTHLY LEAVE SCHEDULE -->
      <div v-else class="table-wrap">
        <table class="tbl tbl-sticky-action" data-testid="tbl_drivers">
          <thead>
            <tr>
              <th>{{ bi('Mã tài xế', '運転手ID', 'Driver ID') }}</th>
              <th>{{ bi('Chi nhánh', '拠点', 'Branch') }}</th>
              <th>{{ bi('Họ tên tài xế', '運転手氏名', 'Driver Name') }}</th>
              <th>{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</th>
              <th>{{ bi('Từ ngày', '開始日', 'From Date') }}</th>
              <th>{{ bi('Đến ngày', '終了日', 'To Date') }}</th>
              <th>{{ bi('Số ngày', '日数', 'Days') }}</th>
              <th>{{ bi('Buổi nghỉ', '時間帯', 'Session') }}</th>
              <th>{{ bi('Loại nghỉ phép', '休暇種別', 'Leave Type') }}</th>
              <th>{{ bi('Lý do / Ghi chú', '理由・備考', 'Reason / Note') }}</th>
              <th>{{ bi('Trạng thái cảnh báo', 'アラート状態', 'Alert Status') }}</th>
              <th>{{ bi('Thao tác', '操作', 'Actions') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr v-if="!leaveRows.length">
              <td colspan="12" class="text-center py-7 muted">{{ msgText('MSG-COM-I01') }}</td>
            </tr>
            <tr
              v-for="row in leaveRows"
              :key="`${row.driver_id}-${row.id}`"
              :class="row.is_now || row.is_alert_3d ? 'row-warn' : ''"
            >
              <td><b>{{ row.driver_id }}</b></td>
              <td><span class="badge">{{ branchName(row.branch, branchList) }}</span></td>
              <td class="whitespace-nowrap"><b>{{ row.driver_name }}</b></td>
              <td class="whitespace-nowrap">{{ row.driver_phone }}</td>
              <td class="whitespace-nowrap"><b>{{ row.from }}</b></td>
              <td class="whitespace-nowrap"><b>{{ row.to }}</b></td>
              <td class="whitespace-nowrap">{{ row.days_count }} {{ bi('ngày', '日', 'd') }}</td>
              <td class="whitespace-nowrap">{{ leaveSessionLabel(row.session) }}</td>
              <td class="whitespace-nowrap"><span class="badge teal">{{ leaveTypeLabel(row.type) }}</span></td>
              <td class="min-w-[150px]">
                <span v-if="row.note">{{ row.note }}</span>
                <span v-else class="muted">—</span>
              </td>
              <td class="whitespace-nowrap">
                <span v-if="row.is_now" class="badge orange">🟠 {{ bi('Có lịch nghỉ', '休暇予定あり', 'Scheduled Leave') }}</span>
                <span v-else-if="row.is_alert_3d" class="badge warn">🔔 {{ bi(`Sắp nghỉ (còn ${row.diff_days} ngày)`, `あと${row.diff_days}日で休暇`, `Starts in ${row.diff_days}d`) }}</span>
                <span v-else-if="row.is_past" class="badge">✔ {{ bi('Đã kết thúc', '終了済', 'Ended') }}</span>
                <span v-else class="badge info">📅 {{ bi('Trong tháng', '当月予定', 'Scheduled') }}</span>
              </td>
              <td class="whitespace-nowrap">
                <button type="button" class="btn btn-sm btn-teal" @click="openLeaveModal(row.driver_id)">
                  📅 {{ bi('Quản lý nghỉ', '休暇管理', 'Manage Leave') }}
                </button>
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

    <!-- Modal Add / Edit Driver -->
    <div v-if="drvModalOpen" class="nr-modal-backdrop" data-testid="dlg_driver_form" @click.self="!savingDrv && (drvModalOpen = false)">
      <div class="nr-modal nr-modal-lg">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon">
              <UserCheck class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ curDrvId ? bi('Chỉnh sửa Hồ sơ Tài xế', '運転手情報の編集', 'Edit Driver Profile') : bi('Thêm Tài xế mới', '新規運転手の登録', 'Add New Driver') }}</div>
              <div class="nr-modal-sub">{{ bi('Cấp tài khoản đăng nhập Driver App, hạng bằng lái và xe mặc định', '運転手アプリ認証・免許区分・標準車両を設定', 'Configure Driver App login, license class, and paired vehicle') }}</div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingDrv" @click="drvModalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>
        <div class="nr-modal-body">
          <NoriFormLoading :loading="drvModalLoading" :submitting="savingDrv" :rows="5">
            <div class="form-grid">
              <div class="field">
                <label class="req">{{ bi('Họ tên Tài xế', '運転手氏名', 'Driver Full Name') }}</label>
                <input
                  v-model="drvForm.name"
                  class="input"
                  :class="{ invalid: Boolean(err('name')) }"
                  data-testid="inp_drv_name"
                  :disabled="savingDrv"
                  placeholder="VD: Nguyễn Văn Hùng"
                  maxlength="100"
                  @input="touch('name')"
                  @blur="touch('name')"
                >
                <div v-if="err('name')" class="field-error">{{ err('name') }}</div>
              </div>
              <div class="field">
                <label class="req">{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</label>
                <input
                  v-model="drvForm.phone"
                  class="input"
                  :class="{ invalid: Boolean(err('phone')) }"
                  data-testid="inp_drv_phone"
                  :disabled="savingDrv"
                  placeholder="0912345001"
                  maxlength="11"
                  @input="onDrvContactInput('phone')"
                  @blur="touch('phone')"
                >
                <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
              </div>
              <div class="field">
                <label class="req">{{ bi('Email', 'メールアドレス', 'Email') }}</label>
                <input
                  v-model="drvForm.email"
                  type="email"
                  class="input"
                  :class="{ invalid: Boolean(err('email')) }"
                  data-testid="inp_drv_email"
                  :disabled="savingDrv"
                  placeholder="driver@nori-car.vn"
                  maxlength="100"
                  @input="onDrvContactInput('email')"
                  @blur="touch('email')"
                >
                <div v-if="err('email')" class="field-error">{{ err('email') }}</div>
              </div>
              <div class="field">
                <div class="flex items-center justify-between gap-2">
                  <label>{{ curDrvId ? bi('Đổi mật khẩu (Tùy chọn)', 'パスワード変更（任意）', 'Change Password (Optional)') : bi('Mật khẩu khởi tạo lần đầu', '初期パスワード', 'Initial Password') }}</label>
                  <button
                    type="button"
                    class="text-[11.5px] font-bold text-[#1D4ED8] hover:underline bg-transparent border-0 p-0 cursor-pointer"
                    data-testid="btn_gen_drv_pw"
                    :disabled="savingDrv"
                    @click="fillRandomDrvPassword"
                  >
                    🎲 {{ bi('Tự sinh', '自動生成', 'Auto-gen') }}
                  </button>
                </div>
                <div class="nr-pw-wrap">
                  <input
                    v-model="drvForm.password"
                    :type="showDrvPw ? 'text' : 'password'"
                    class="input !pr-10"
                    :class="{ invalid: Boolean(err('password')) }"
                    data-testid="inp_drv_password"
                    :disabled="savingDrv"
                    :placeholder="curDrvId ? bi('Để trống nếu giữ nguyên mật khẩu', '変更しない場合は空欄', 'Leave blank to keep current password') : bi('Để trống tự sinh & gửi qua Email', '空欄で自動生成・メール送信', 'Leave blank to auto-generate & email')"
                    maxlength="64"
                    @input="touch('password')"
                    @blur="touch('password')"
                  >
                  <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showDrvPw = !showDrvPw">
                    {{ showDrvPw ? '🙈' : '👁' }}
                  </button>
                </div>
                <div v-if="err('password')" class="field-error">{{ err('password') }}</div>
                <div v-else-if="!curDrvId" class="text-[11px] text-[#0F766E] font-medium">
                  📧 {{ bi('Tự động gửi SĐT/Email & mật khẩu lần đầu tới Email tài xế.', 'メールアドレス宛にログイン情報と初期パスワードを送信します。', 'Credentials & initial password will be emailed automatically.') }}
                </div>
              </div>
              <div class="field">
                <label>{{ bi('Chi nhánh / Đội xe', '拠点・チーム', 'Branch / Fleet Team') }}</label>
                <NoriMasterSelect
                  v-model="drvForm.branch"
                  :fetch-page="activeBranchLoader.fetchPage"
                  :resolve-selected="activeBranchLoader.resolveSelected"
                  :disabled="savingDrv"
                  :clearable="false"
                  :placeholder="bi('-- Chọn chi nhánh --', '-- 拠点を選択 --', '-- Select branch --')"
                  :search-placeholder="bi('Tìm mã, tên chi nhánh, khu vực...', '拠点コード・名称で検索...', 'Search branch code, name...')"
                  test-id="sel_drv_form_branch"
                />
              </div>
              <div class="field">
                <label>{{ bi('Hạng bằng lái', '免許区分', 'License Class') }}</label>
                <select v-model="drvForm.license" class="input" data-testid="sel_drv_license" :disabled="savingDrv" @change="touch('defaultVeh')">
                  <option value="B2">{{ bi('Hạng B2', '免許 B2', 'Class B2') }}</option>
                  <option value="C">{{ bi('Hạng C', '免許 C', 'Class C') }}</option>
                  <option value="D">{{ bi('Hạng D', '免許 D', 'Class D') }}</option>
                  <option value="D2">{{ bi('Hạng D2', '免許 D2', 'Class D2') }}</option>
                  <option value="E">{{ bi('Hạng E', '免許 E', 'Class E') }}</option>
                </select>
              </div>
              <div class="field">
                <label>{{ bi('Xe mặc định', '標準車両', 'Default Vehicle') }}</label>
                <NoriMasterSelect
                  v-model="drvForm.defaultVeh"
                  :fetch-page="vehicleMasterLoader.fetchPage"
                  :resolve-selected="vehicleMasterLoader.resolveSelected"
                  :invalid="Boolean(err('defaultVeh'))"
                  :disabled="savingDrv"
                  :placeholder="`— ${bi('Chưa gán xe cố định', '担当車両なし', 'No Default Vehicle')} —`"
                  :search-placeholder="bi('Tìm biển số, dòng xe, mã xe...', '車両番号・車種・IDで検索...', 'Search plate, model, vehicle ID...')"
                  test-id="sel_drv_def_veh"
                  @change="onDefaultVehMasterChange"
                  @blur="touch('defaultVeh')"
                />
                <div v-if="err('defaultVeh')" class="field-error">{{ err('defaultVeh') }}</div>
              </div>
              <div class="field">
                <label>{{ bi('Ngôn ngữ App', 'アプリ言語', 'App Language') }}</label>
                <select v-model="drvForm.appLang" class="input" data-testid="sel_drv_app_lang" :disabled="savingDrv">
                  <option value="vi">🇻🇳 Tiếng Việt</option>
                  <option value="ja">🇯🇵 日本語</option>
                  <option value="en">🇬🇧 English</option>
                </select>
              </div>
              <div class="field full">
                <label>{{ bi('Ngoại ngữ giao tiếp', '対応言語', 'Spoken Languages') }}</label>
                <div class="flex gap-2.5 flex-wrap p-3 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-lg" data-testid="chk_drv_langs">
                  <label
                    v-for="sk in LANG_SKILLS"
                    :key="sk.code"
                    class="inline-flex items-center gap-1.5 px-3 py-1.5 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-[12.5px] font-semibold"
                  >
                    <input v-model="drvForm.langs" type="checkbox" :value="sk.code" :disabled="savingDrv" class="accent-[var(--nr-primary)]">
                    <span>{{ sk.flag }} {{ bi(sk.vi, sk.ja, sk.en) }} ({{ sk.code }})</span>
                  </label>
                </div>
              </div>
            </div>
          </NoriFormLoading>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" data-testid="btn_drv_cancel" :disabled="savingDrv" @click="drvModalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng', '閉じる', 'Close') }}</span>
          </button>
          <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_drv_save" :disabled="drvModalLoading || savingDrv" @click="saveDrv">
            <Loader2 v-if="savingDrv" class="w-4 h-4 animate-spin shrink-0" />
            <Save v-else class="w-4 h-4 shrink-0" />
            <span>{{ savingDrv ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu hồ sơ Tài xế', '運転手を保存', 'Save Driver') }}</span>
          </button>
        </div>
      </div>
    </div>

    <!-- Modal Manage Leave Schedule -->
    <div v-if="leaveModalOpen" class="nr-modal-backdrop" data-testid="dlg_leave_schedule" @click.self="!savingLeave && (leaveModalOpen = false)">
      <div class="nr-modal nr-modal-lg">
        <div class="nr-modal-head">
          <div class="nr-modal-title">
            <span class="nr-modal-icon teal">
              <CalendarDays class="w-5 h-5" />
            </span>
            <div class="min-w-0">
              <div>{{ bi('Quản lý Lịch Nghỉ phép Tài xế', '運転手休暇スケジュール管理', 'Driver Leave Schedule') }}</div>
              <div v-if="activeLeaveDriver" class="nr-modal-sub">
                {{ activeLeaveDriver.name }} · {{ activeLeaveDriver.id }} · {{ branchName(activeLeaveDriver.branch, branchList) }}
              </div>
            </div>
          </div>
          <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingLeave" @click="leaveModalOpen = false">
            <X class="w-4 h-4" />
          </button>
        </div>
        <div class="nr-modal-body">
          <NoriFormLoading :loading="leaveModalLoading" :submitting="savingLeave" :rows="3">
            <template v-if="activeLeaveDriver">
              <div class="alert info text-[13px]" data-testid="lbl_leave_driver_info">
                👤 <b>{{ activeLeaveDriver.name }}</b> ({{ activeLeaveDriver.id }} · {{ branchName(activeLeaveDriver.branch, branchList) }})
              </div>

              <div class="bg-[#F8FAFC] border border-[var(--nr-border)] rounded-[12px] p-4 flex flex-col gap-3">
                <div class="font-bold text-[13.5px] text-[#1E3A8A]">
                  {{ bi('Thêm kỳ nghỉ phép mới', '休暇期間を追加', 'Add New Leave Period') }}
                </div>
                <div class="form-grid">
                  <div class="field">
                    <label class="req">{{ bi('Từ ngày', '開始日', 'From Date') }}</label>
                    <input
                      v-model="leaveForm.from"
                      type="date"
                      class="input"
                      :class="{ invalid: Boolean(lvErr('from')) }"
                      data-testid="inp_leave_from"
                      :disabled="savingLeave"
                      @input="lvTouch('from'); lvTouch('to')"
                      @blur="lvTouch('from')"
                    >
                    <div v-if="lvErr('from')" class="field-error">{{ lvErr('from') }}</div>
                  </div>
                  <div class="field">
                    <label class="req">{{ bi('Đến ngày', '終了日', 'To Date') }}</label>
                    <input
                      v-model="leaveForm.to"
                      type="date"
                      class="input"
                      :class="{ invalid: Boolean(lvErr('to')) }"
                      data-testid="inp_leave_to"
                      :disabled="savingLeave"
                      @input="lvTouch('to')"
                      @blur="lvTouch('to')"
                    >
                    <div v-if="lvErr('to')" class="field-error">{{ lvErr('to') }}</div>
                  </div>
                  <div class="field">
                    <label>{{ bi('Buổi nghỉ', '時間帯', 'Session') }}</label>
                    <select v-model="leaveForm.session" class="input" data-testid="sel_leave_session" :disabled="savingLeave">
                      <option value="all">{{ bi('Cả ngày', '終日', 'Full Day') }}</option>
                      <option value="am">{{ bi('Buổi sáng', '午前', 'Morning') }}</option>
                      <option value="pm">{{ bi('Buổi chiều', '午後', 'Afternoon') }}</option>
                    </select>
                  </div>
                  <div class="field">
                    <label>{{ bi('Loại nghỉ phép', '休暇種別', 'Leave Type') }}</label>
                    <select v-model="leaveForm.type" class="input" data-testid="sel_leave_type" :disabled="savingLeave">
                      <option value="annual">{{ bi('Nghỉ phép năm', '有給休暇', 'Annual Leave') }}</option>
                      <option value="sick">{{ bi('Nghỉ ốm', '病欠', 'Sick Leave') }}</option>
                      <option value="personal">{{ bi('Việc riêng', '私用休暇', 'Personal Leave') }}</option>
                      <option value="comp">{{ bi('Nghỉ bù', '代休', 'Compensatory Off') }}</option>
                    </select>
                  </div>
                  <div class="field full">
                    <label>{{ bi('Lý do / Ghi chú', '理由・備考', 'Reason / Note') }}</label>
                    <input
                      v-model="leaveForm.note"
                      class="input"
                      data-testid="inp_leave_note"
                      :disabled="savingLeave"
                      :placeholder="bi('VD: Nghỉ phép về quê 3 ngày...', '例：帰省のため3日間休暇...', 'e.g. 3-day family trip...')"
                      maxlength="200"
                    >
                  </div>
                </div>
                <div class="flex justify-end pt-1">
                  <button type="button" class="btn btn-primary nr-btn-secondary" data-testid="btn_leave_add" :disabled="savingLeave" @click="addLeave">
                    <Loader2 v-if="savingLeave" class="w-4 h-4 animate-spin shrink-0" />
                    <Plus v-else class="w-4 h-4 shrink-0" />
                    <span>{{ bi('Thêm lịch nghỉ phép', '休暇期間を追加', 'Add Leave Period') }}</span>
                  </button>
                </div>
              </div>

              <div>
                <div class="font-bold text-[13.5px] mb-2">
                  {{ bi('Các kỳ nghỉ phép đã đăng ký:', '登録済み休暇スケジュール一覧：', 'Registered Leave Periods:') }}
                </div>
                <div v-if="!sortedActiveLeaves.length" class="muted p-4 text-center border border-dashed border-[var(--nr-border)] rounded-lg">
                  {{ bi('Chưa có lịch nghỉ phép nào được đăng ký.', '登録された休暇スケジュールはありません。', 'No leave periods registered yet.') }}
                </div>
                <div v-else class="flex flex-col gap-2" data-testid="lst_leave_periods">
                  <div
                    v-for="lv in sortedActiveLeaves"
                    :key="lv.id"
                    class="flex items-center justify-between gap-3 px-3.5 py-2.5 border border-[var(--nr-border)] rounded-lg"
                    :class="TODAY >= lv.from && TODAY <= (lv.to || lv.from) ? 'bg-[#FFF7ED]' : 'bg-white'"
                  >
                    <div class="min-w-0 flex-1">
                      <div class="flex items-center gap-1.5 flex-wrap">
                        <span v-if="TODAY >= lv.from && TODAY <= (lv.to || lv.from)" class="badge orange">
                          🟠 {{ bi('Đang nghỉ', '休暇中', 'Active Now') }}
                        </span>
                        <span v-else-if="(lv.to || lv.from) < TODAY" class="badge">
                          ✔ {{ bi('Đã kết thúc', '終了済', 'Ended') }}
                        </span>
                        <span v-else class="badge info">
                          📅 {{ bi('Sắp tới', '予定', 'Upcoming') }}
                        </span>
                        <b>{{ lv.from }} → {{ lv.to }}</b>
                        <span class="badge">{{ lv.days_count || countDays(lv.from, lv.to) }} {{ bi('ngày', '日間', 'day(s)') }} · {{ leaveSessionLabel(lv.session) }}</span>
                        <span class="badge teal">{{ leaveTypeLabel(lv.type) }}</span>
                      </div>
                      <div v-if="lv.note" class="muted text-xs mt-1 break-words">📝 {{ lv.note }}</div>
                    </div>
                    <button type="button" class="btn btn-sm btn-danger shrink-0 !min-w-[84px]" :disabled="savingLeave" @click="deleteLeave(lv.id)">
                      <Trash2 class="w-3.5 h-3.5 shrink-0" />
                      <span>{{ bi('Xóa', '削除', 'Delete') }}</span>
                    </button>
                  </div>
                </div>
              </div>
            </template>
          </NoriFormLoading>
        </div>
        <div class="nr-modal-foot">
          <button type="button" class="btn nr-btn-cancel" data-testid="btn_leave_close" :disabled="savingLeave" @click="leaveModalOpen = false">
            <X class="w-4 h-4 shrink-0" />
            <span>{{ bi('Đóng cửa sổ', '閉じる', 'Close') }}</span>
          </button>
        </div>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { useRoute } from 'vue-router'
import { CalendarDays, Loader2, Plus, Save, Trash2, UserCheck, X } from 'lucide-vue-next'
import type { LeaveSession, LeaveType, LicenseClass, NoriLang } from '~/types/nori'
import { onNoriRealtime, useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import { createBranchMasterLoader, createVehicleMasterLoader } from '~/composables/useMasterSelectLoaders'
import { apiRequest, buildQuery, markLocalSyncActivity } from '~/lib/noriApi'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect, { type MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import NoriPagination from '~/components/nori/NoriPagination.vue'

interface BranchRow {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  status: string
}

interface DriverLeaveDto {
  id: string
  driver_id: string
  driver_name: string
  driver_phone: string
  branch: string
  from: string
  to: string
  session: string
  type: string
  note: string
  days_count: number
  is_now: boolean
  is_past: boolean
  diff_days: number
  is_alert_3d: boolean
}

interface DriverRowDto {
  id: string
  account_id: string
  name: string
  phone: string
  email: string
  branch: string
  license: LicenseClass
  langs: string[]
  appLang: NoriLang
  defaultVeh: string
  default_vehicle_plate?: string | null
  today_vehicle_id?: string | null
  today_vehicle_plate?: string | null
  active_leave?: DriverLeaveDto | null
  upcoming_leaves: DriverLeaveDto[]
  leaves: DriverLeaveDto[]
}

const route = useRoute()
const {
  TODAY,
  addDaysIso,
  LANG_SKILLS,
  bi,
  tri,
  shortDate,
  msgText,
  toast,
  branchName,
  leaveTypeLabel,
  leaveSessionLabel,
  canDrive,
  generateInitialPassword,
  toastAccountEmailNotice
} = useNori()

const branchList = ref<BranchRow[]>([])
const driverRows = ref<DriverRowDto[]>([])
const leaveRows = ref<DriverLeaveDto[]>([])
const totalCount = ref(0)

const drvBranchFilterRef = ref<InstanceType<typeof NoriMasterSelect> | null>(null)
const branchFilterLoader = createBranchMasterLoader({ activeOnly: false, valueField: 'code' })
const activeBranchLoader = createBranchMasterLoader({ activeOnly: true, valueField: 'code' })
const vehicleMasterLoader = createVehicleMasterLoader()
const selectedDefaultVehMinLic = ref<LicenseClass | null>(null)

const curTab = ref<'list' | 'leave'>('list')
const leaveMonth = ref(TODAY.slice(0, 7))
const filterBranch = ref('')
const filterLang = ref('')
const filterStatus = ref('')
const searchKw = ref('')
const page = ref(1)
const pageSize = ref(10)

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

async function loadActiveTab(): Promise<void> {
  try {
    if (curTab.value === 'list') {
      const qs = buildQuery({
        branch: filterBranch.value,
        lang: filterLang.value,
        status: filterStatus.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        items: DriverRowDto[]
        total: number
      }>(`/drivers${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        driverRows.value = envelope.data.items
        totalCount.value = envelope.data.total
      }
    } else {
      const qs = buildQuery({
        year_month: leaveMonth.value || TODAY.slice(0, 7),
        branch: filterBranch.value,
        q: searchKw.value.trim(),
        page: page.value,
        per_page: pageSize.value
      })
      const { status, envelope } = await apiRequest<{
        items: DriverLeaveDto[]
        total: number
      }>(`/drivers/leaves${qs}`)
      if (status === 200 && envelope.ok && envelope.data) {
        leaveRows.value = envelope.data.items
        totalCount.value = envelope.data.total
      }
    }
  } catch {
    // handled by apiRequest
  }
}

function switchTab(t: 'list' | 'leave'): void {
  curTab.value = t
  page.value = 1
  void loadActiveTab()
}

function onFilterChange(): void {
  page.value = 1
  void loadActiveTab()
}

function onSearchInput(): void {
  page.value = 1
  if (searchTimer) clearTimeout(searchTimer)
  searchTimer = setTimeout(() => {
    void loadActiveTab()
  }, 250)
}

watch([page, pageSize], () => {
  void loadActiveTab()
})

onMounted(() => {
  if (route.query.tab === 'leave') {
    curTab.value = 'leave'
  }
  void loadBranches()
  void loadActiveTab()
})

onNoriRealtime(['drivers', 'vehicles', 'bookings', 'branches'], () => {
  void loadBranches()
  void loadActiveTab()
  void drvBranchFilterRef.value?.reload()
})

function langFlag(code: string): string {
  return LANG_SKILLS.find(s => s.code === code)?.flag || '🌐'
}

function countDays(fromIso: string, toIso: string): number {
  const a = new Date(fromIso + 'T00:00:00')
  const b = new Date((toIso || fromIso) + 'T00:00:00')
  return Math.max(1, Math.round((b.getTime() - a.getTime()) / 86400000) + 1)
}

// Driver Form Modal
const drvModalOpen = ref(false)
const curDrvId = ref<string | null>(null)
const showDrvPw = ref(false)
const drvForm = reactive({
  name: '',
  phone: '',
  email: '',
  password: '',
  branch: 'HN',
  license: 'B2' as LicenseClass,
  defaultVeh: '',
  appLang: 'vi' as NoriLang,
  langs: ['VI'] as string[]
})

type DrvField = 'name' | 'phone' | 'email' | 'password' | 'defaultVeh'

const { touch, err, setRemoteError, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<DrvField>(() => {
  const name = drvForm.name.trim()
  const phone = drvForm.phone.trim()
  const cleanPhone = phone.replace(/[-\s]/g, '')
  const email = drvForm.email.trim()
  const pw = drvForm.password
  const selVehMinLic = drvForm.defaultVeh ? selectedDefaultVehMinLic.value : null

  return {
    name: !name
      ? msgText('MSG-COM-E02', ['Họ tên tài xế', '運転手氏名', 'Driver Name'])
      : '',
    phone: !phone
      ? msgText('MSG-COM-E02', ['Số điện thoại tài xế', '運転手電話番号', 'Driver Phone'])
      : !/^[0-9]{9,11}$/.test(cleanPhone)
        ? msgText('MSG-COM-E04')
        : '',
    email: !email
      ? msgText('MSG-COM-E02', ['Email tài xế', '運転手メールアドレス', 'Driver Email'])
      : !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
        ? msgText('MSG-COM-E03')
        : '',
    password: pw && !/^(?=.*[A-Za-z])(?=.*\d)\S{8,64}$/.test(pw)
      ? msgText('MSG-AUTH-E05')
      : '',
    defaultVeh: selVehMinLic && !canDrive(drvForm.license, selVehMinLic)
      ? `${msgText('MSG-WEB-E02')} (${drvForm.license} < ≥${selVehMinLic})`
      : ''
  }
})

function fillRandomDrvPassword(): void {
  drvForm.password = generateInitialPassword()
  showDrvPw.value = true
  touch('password')
}

function onDefaultVehMasterChange(val: string, opt: MasterSelectOption | null): void {
  if (!val) {
    selectedDefaultVehMinLic.value = null
  } else {
    const rawLic = opt?.meta?.minLicense
    selectedDefaultVehMinLic.value = typeof rawLic === 'string' && rawLic ? (rawLic as LicenseClass) : null
  }
  touch('defaultVeh')
}

function onDrvContactInput(f: 'phone' | 'email'): void {
  touch(f)
  scheduleRemoteUniqueCheck(
    () => ({
      phone: drvForm.phone.trim() || undefined,
      email: drvForm.email.trim() || undefined,
      exclude_driver_id: curDrvId.value
    }),
    (key, msgId) => {
      if (key === 'phone') return { field: 'phone', text: msgText(msgId) }
      if (key === 'email') return { field: 'email', text: msgText(msgId) }
      return null
    }
  )
}

const drvModalLoading = ref(false)

async function openDrv(id: string | null): Promise<void> {
  resetValidation()
  curDrvId.value = id
  showDrvPw.value = false
  drvForm.password = ''
  drvModalOpen.value = true
  drvModalLoading.value = true
  try {
    const activeBr = activeBranches.value[0]?.code || 'HN'
    if (id) {
      let d = driverRows.value.find(x => x.id === id) || null
      try {
        const { status, envelope } = await apiRequest<DriverRowDto>(`/drivers/${encodeURIComponent(id)}`)
        if (status === 200 && envelope.ok && envelope.data) {
          d = envelope.data
        }
      } catch {
        // use cached row
      }
      if (!d) {
        drvModalOpen.value = false
        return
      }
      drvForm.name = d.name
      drvForm.phone = d.phone
      drvForm.email = d.email || ''
      drvForm.branch = d.branch || activeBr
      drvForm.license = d.license
      drvForm.defaultVeh = d.defaultVeh || ''
      drvForm.appLang = d.appLang || 'vi'
      drvForm.langs = [...(d.langs || ['VI'])]
      if (d.defaultVeh) {
        const vehOpt = await vehicleMasterLoader.resolveSelected(d.defaultVeh)
        const rawLic = vehOpt?.meta?.minLicense
        selectedDefaultVehMinLic.value = typeof rawLic === 'string' && rawLic ? (rawLic as LicenseClass) : null
      } else {
        selectedDefaultVehMinLic.value = null
      }
    } else {
      drvForm.name = ''
      drvForm.phone = ''
      drvForm.email = ''
      drvForm.branch = activeBr
      drvForm.license = 'B2'
      drvForm.defaultVeh = ''
      drvForm.appLang = 'vi'
      drvForm.langs = ['VI']
      selectedDefaultVehMinLic.value = null
    }
  } finally {
    drvModalLoading.value = false
  }
}

const savingDrv = ref(false)

async function saveDrv(): Promise<void> {
  if (savingDrv.value) return
  if (!validateAll()) return
  const name = drvForm.name.trim()
  const phone = drvForm.phone.trim()
  const email = drvForm.email.trim()
  const pw = drvForm.password
  const langs = drvForm.langs.length ? [...drvForm.langs] : ['VI']
  savingDrv.value = true
  try {
    markLocalSyncActivity()
    const isCreating = !curDrvId.value
    const path = curDrvId.value ? `/drivers/${encodeURIComponent(curDrvId.value)}` : '/drivers'
    const method = curDrvId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest<{
      driver_id?: string
      account_id?: string
      email_delivery_status?: string | null
    }>(path, {
      method,
      body: {
        full_name: name,
        phone,
        email,
        password: pw || undefined,
        branch_id: drvForm.branch,
        license_class: drvForm.license,
        spoken_langs: langs,
        default_vehicle_id: drvForm.defaultVeh || undefined,
        ui_lang: drvForm.appLang
      }
    })
    if (status !== 200 || !envelope.ok) {
      if (envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
      if (envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : (envelope.code || 'MSG-WEB-E04'),
        'Error'
      )
      return
    }
    drvModalOpen.value = false
    await loadActiveTab()
    if (isCreating) {
      toastAccountEmailNotice(email, envelope.data?.email_delivery_status)
    } else {
      toast('MSG-WEB-S10', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingDrv.value = false
  }
}

async function deleteDrv(id: string): Promise<void> {
  if (import.meta.client && !window.confirm(msgText('MSG-COM-C01'))) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/drivers/${encodeURIComponent(id)}`, {
      method: 'DELETE'
    })
    if (status === 200 && envelope.ok) {
      await loadActiveTab()
      toast('MSG-WEB-S10', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingDrv.value = false
  }
}

// Leave Modal
const leaveModalOpen = ref(false)
const leaveModalLoading = ref(false)
const savingLeave = ref(false)
const activeLeaveDriver = ref<DriverRowDto | null>(null)
const leaveForm = reactive({
  from: addDaysIso(TODAY, 1),
  to: addDaysIso(TODAY, 3),
  session: 'all' as LeaveSession,
  type: 'annual' as LeaveType,
  note: ''
})

const sortedActiveLeaves = computed(() =>
  [...(activeLeaveDriver.value?.leaves || [])]
)

const {
  touch: lvTouch,
  err: lvErr,
  resetValidation: resetLeaveValidation,
  validateAll: validateLeaveAll
} = useFormValidation<'from' | 'to'>(() => ({
  from: !leaveForm.from
    ? msgText('MSG-COM-E02', ['Ngày bắt đầu nghỉ', '休暇開始日', 'Leave Start Date'])
    : '',
  to: leaveForm.to && leaveForm.from && leaveForm.to < leaveForm.from
    ? bi('Ngày kết thúc nghỉ phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
    : ''
}))

async function fetchDriverDetailForLeave(id: string): Promise<void> {
  try {
    const { status, envelope } = await apiRequest<DriverRowDto>(`/drivers/${encodeURIComponent(id)}`)
    if (status === 200 && envelope.ok && envelope.data) {
      activeLeaveDriver.value = envelope.data
    }
  } catch {
    // handled by apiRequest
  }
}

async function openLeaveModal(id: string): Promise<void> {
  resetLeaveValidation()
  activeLeaveDriver.value = driverRows.value.find(d => d.id === id) || null
  leaveForm.from = addDaysIso(TODAY, 1)
  leaveForm.to = addDaysIso(TODAY, 3)
  leaveForm.session = 'all'
  leaveForm.type = 'annual'
  leaveForm.note = ''
  leaveModalOpen.value = true
  leaveModalLoading.value = true
  try {
    await fetchDriverDetailForLeave(id)
    if (!activeLeaveDriver.value) {
      leaveModalOpen.value = false
    }
  } finally {
    leaveModalLoading.value = false
  }
}

async function addLeave(): Promise<void> {
  if (savingLeave.value) return
  if (!validateLeaveAll()) return
  const d = activeLeaveDriver.value
  if (!d) return
  const to = leaveForm.to || leaveForm.from
  savingLeave.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(`/drivers/${encodeURIComponent(d.id)}/leaves`, {
      method: 'POST',
      body: {
        from_date: leaveForm.from,
        to_date: to,
        session: leaveForm.session.toUpperCase(),
        leave_type: leaveForm.type.toUpperCase(),
        note: leaveForm.note.trim()
      }
    })
    if (status !== 200 || !envelope.ok) {
      toast(envelope.code || 'MSG-COM-E01', 'Error')
      return
    }
    leaveForm.note = ''
    await fetchDriverDetailForLeave(d.id)
    await loadActiveTab()
    toast('MSG-WEB-S07', 'Success')
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingLeave.value = false
  }
}

async function deleteLeave(lvId: string): Promise<void> {
  if (savingLeave.value) return
  const d = activeLeaveDriver.value
  if (!d) return
  savingLeave.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(
      `/drivers/${encodeURIComponent(d.id)}/leaves/${encodeURIComponent(lvId)}`,
      { method: 'DELETE' }
    )
    if (status === 200 && envelope.ok) {
      await fetchDriverDetailForLeave(d.id)
      await loadActiveTab()
      toast('MSG-WEB-S07', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingLeave.value = false
  }
}
</script>
