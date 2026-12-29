<template>
  <main class="nr-page max-w-[1860px] !py-3.5 !pb-8">
    <!-- Sticky Top Workspace Bar: Title, Live Summary Badges & Immediate Back / Save Actions -->
    <div class="sticky top-[54px] z-30 mb-3.5 rounded-xl border border-[var(--nr-border)] bg-white/95 backdrop-blur px-4 py-2.5 shadow-xs flex flex-wrap items-center justify-between gap-3">
      <div class="flex flex-wrap items-center gap-2.5 min-w-0">
        <h1 class="text-[18px] font-extrabold text-slate-900 leading-tight" data-testid="lbl_contract_form_title">
          {{ pageTitle }}
        </h1>
        <div class="hidden md:flex flex-wrap items-center gap-1.5 text-[11.5px]">
          <span v-if="form.profileCode" class="inline-flex items-center gap-1 rounded-full border border-blue-200 bg-blue-50 px-2.5 py-0.5 font-bold text-blue-800">
            {{ form.cusType === 'individual' ? '👤' : '🏢' }} {{ form.profileCode }}
          </span>
          <span v-if="!isSpot && pairedDriverVehicleMeta.plate" class="inline-flex items-center gap-1 rounded-full border border-teal-200 bg-teal-50 px-2.5 py-0.5 font-bold text-teal-800">
            🚘 {{ pairedDriverVehicleMeta.plate }} · Norm {{ form.fuelNorm }}L
          </span>
          <span v-if="!isSpot" class="inline-flex items-center gap-1 rounded-full border border-slate-200 bg-slate-100 px-2.5 py-0.5 font-semibold text-slate-700">
            {{ (form.baseMonthlyFee || 0).toLocaleString() }} ₫/{{ bi('tháng', '月', 'mo') }}
          </span>
        </div>
      </div>

      <div class="flex items-center gap-2 shrink-0 ml-auto">
        <NuxtLink class="btn !h-9 !px-3.5" data-testid="lnk_back_contracts" :to="backUrl">
          <ArrowLeft class="w-4 h-4 shrink-0" />
          <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary !h-9 !px-5 font-bold shadow-xs"
          data-testid="btn_save_contract"
          :disabled="loadingContract || savingContract"
          @click="saveContract"
        >
          <Loader2 v-if="savingContract" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ saveButtonLabel }}</span>
        </button>
      </div>
    </div>

    <NoriFormLoading :loading="loadingContract" :submitting="savingContract" :rows="5">
      <!-- Wide 2-Column Workspace Grid with strict 22px label baselines so every row & column aligns 1:1 -->
      <div class="grid grid-cols-1 xl:grid-cols-12 gap-4 items-start [&_.input]:!h-[38px] [&_textarea.input]:!h-auto">
        <!-- LEFT PANEL (Strict Uniform 2-Column Grid): Customer, Contract Scope, Schedule & Resource Pairing -->
        <section
          class="card nr-form-card p-4 space-y-3"
          :class="isSpot ? 'xl:col-span-7' : 'xl:col-span-5'"
        >
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14px] text-[#1E3A8A]">
              📋 {{ bi(
                '1. Thông tin Khách hàng, Lịch chạy & Nguồn lực',
                '1. 顧客・契約期間・運行曜日・担当割当',
                '1. Customer, Operating Schedule & Resource Pairing'
              ) }}
            </div>
            <span class="text-[11px] font-bold text-slate-500">
              {{ isSpot ? bi('Mô hình theo chuyến', 'スポット契約', 'Per-Trip Model') : `${standardWorkingDays} ${bi('ngày chuẩn/tháng', '標準稼働日/月', 'std days/mo')}` }}
            </span>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-3.5 gap-y-3">
            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Loại khách hàng', '顧客種別', 'Customer Type') }}</label>
              <select v-model="form.cusType" class="input" data-testid="sel_cus_type" @change="onCusTypeChange">
                <option value="corp">{{ bi('🏢 Doanh nghiệp', '🏢 法人', '🏢 Corporate') }}</option>
                <option value="individual">{{ bi('👤 Cá nhân', '👤 個人', '👤 Individual') }}</option>
              </select>
            </div>

            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Mô hình thuê', '契約形態', 'Rental Model') }}</label>
              <select v-model="form.model" class="input" data-testid="sel_cus_model" @change="autoFillTitle">
                <option value="fixed">{{ bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Monthly · Dedicated Car') }}</option>
                <option v-if="form.cusType !== 'individual'" value="shared">
                  {{ bi('Thuê tháng · Xe chung phòng ban', '月極・部署共有', 'Monthly · Shared Car') }}
                </option>
                <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
              </select>
            </div>

            <div class="field sm:col-span-2">
              <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
                <label class="req truncate">{{ bi('Chọn Khách hàng / Công ty', '顧客・法人を選択', 'Select Customer / Company') }}</label>
                <NuxtLink to="/customers/form" class="text-[11.5px] font-bold leading-none whitespace-nowrap shrink-0">
                  {{ bi('＋ Tạo Khách hàng mới', '＋ 新規顧客を作成', '+ New Customer') }}
                </NuxtLink>
              </div>
              <NoriMasterSelect
                v-model="form.profileCode"
                :fetch-page="cusProfileMasterLoader.fetchPage"
                :resolve-selected="cusProfileMasterLoader.resolveSelected"
                :fetch-key="form.cusType"
                :placeholder="bi('-- Chọn mã - tên khách hàng / công ty --', '-- 顧客・法人コードを選択 --', '-- Select customer / company --')"
                :search-placeholder="bi('Tìm theo mã, tên khách hàng, SĐT, email...', 'コード・名称・電話・メールで検索...', 'Search code, name, phone, email...')"
                test-id="sel_cus_profile"
                @change="onProfileMasterChange"
              />
            </div>

            <div class="field" :class="isShared ? 'sm:col-span-1' : 'sm:col-span-2'">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Tên gói Hợp đồng / Mô tả', '契約名称・パッケージ名', 'Contract Title / Package Name') }}</label>
              <input
                v-model="form.name"
                class="input"
                :class="{ invalid: Boolean(err('name')) }"
                data-testid="inp_cus_name"
                maxlength="150"
                @input="touch('name')"
                @blur="touch('name')"
              >
              <div v-if="err('name')" class="field-error">{{ err('name') }}</div>
            </div>

            <div v-if="isShared" class="field sm:col-span-1">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Phòng ban áp dụng', '対象部署', 'Department') }}</label>
              <input
                v-model="form.sharedDept"
                class="input"
                data-testid="inp_shared_dept"
                :placeholder="bi('VD: Phòng Kinh doanh, Kỹ thuật', '例: 営業部・技術部', 'e.g. Sales, Engineering')"
                maxlength="100"
              >
            </div>

            <!-- Dates (Row 4) & Fixed Hours (Row 5) on the exact same 2-column grid so labels never wrap -->
            <template v-if="!isSpot">
              <div class="field">
                <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ngày bắt đầu HĐ', '契約開始日', 'Contract Start Date') }}</label>
                <NoriDatePicker
                  v-model="form.contractStart"
                  :invalid="Boolean(err('contractStart'))"
                  test-id="inp_contract_start"
                  @input="onContractStartInput(); touch('contractStart'); touch('contractEnd')"
                  @blur="touch('contractStart')"
                />
                <div v-if="err('contractStart')" class="field-error">{{ err('contractStart') }}</div>
              </div>

              <div class="field">
                <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ngày kết thúc HĐ', '契約終了日', 'Contract End Date') }}</label>
                <NoriDatePicker
                  v-model="form.contractEnd"
                  :invalid="Boolean(err('contractEnd'))"
                  test-id="inp_contract_end"
                  @input="touch('contractEnd')"
                  @blur="touch('contractEnd')"
                />
                <div v-if="err('contractEnd')" class="field-error">{{ err('contractEnd') }}</div>
              </div>

              <div class="field">
                <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Giờ đón cố định', '固定開始時刻', 'Fixed Start Time') }}</label>
                <NoriTimePicker
                  v-model="form.fixedStart"
                  :invalid="Boolean(err('fixedStart'))"
                  test-id="inp_fixed_start"
                  @input="touch('fixedStart'); touch('fixedEnd')"
                  @blur="touch('fixedStart')"
                />
                <div v-if="err('fixedStart')" class="field-error">{{ err('fixedStart') }}</div>
              </div>

              <div class="field">
                <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time') }}</label>
                <NoriTimePicker
                  v-model="form.fixedEnd"
                  :invalid="Boolean(err('fixedEnd'))"
                  test-id="inp_fixed_end"
                  @input="touch('fixedEnd')"
                  @blur="touch('fixedEnd')"
                />
                <div v-if="err('fixedEnd')" class="field-error">{{ err('fixedEnd') }}</div>
              </div>

              <div class="field sm:col-span-2">
                <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
                  <label class="req truncate">{{ bi('Các ngày chạy cố định trong tuần', '運行曜日（複数選択可）', 'Operating Weekdays') }}</label>
                  <div class="flex gap-1 shrink-0">
                    <button type="button" class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100" @click="form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri']; touch('weekdays')">
                      {{ bi('T2 – T6', '月〜金', 'Mon – Fri') }}
                    </button>
                    <button type="button" class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100" @click="form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat']; touch('weekdays')">
                      {{ bi('T2 – T7', '月〜土', 'Mon – Sat') }}
                    </button>
                    <button type="button" class="nr-field-tag border border-slate-300 bg-white text-slate-700 hover:bg-slate-100" @click="form.weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']; touch('weekdays')">
                      {{ bi('Cả tuần', '毎日', 'All Week') }}
                    </button>
                  </div>
                </div>
                <div class="flex gap-1.5 flex-wrap px-2.5 py-2 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-lg" data-testid="grp_weekdays">
                  <label
                    v-for="wd in WEEKDAYS_META"
                    :key="wd.key"
                    class="inline-flex items-center gap-1 px-2.5 py-0.5 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-[11.8px] font-bold"
                  >
                    <input v-model="form.weekdays" type="checkbox" :value="wd.key" class="accent-[var(--nr-primary)]" @change="touch('weekdays')">
                    <span>{{ bi(wd.vi, wd.ja, wd.en) }}</span>
                  </label>
                </div>
                <div v-if="err('weekdays')" class="field-error">{{ err('weekdays') }}</div>
              </div>

              <div
                v-if="!editId && form.model === 'fixed'"
                class="sm:col-span-2 rounded-lg border border-[#99F6E4] bg-[#F0FDFA] px-2.5 py-1.5 text-[11.5px] text-[#0F766E] font-medium leading-snug"
                data-testid="msg_auto_gen_monthly"
              >
                📅 {{ bi(
                  'Tạo mới HĐ cố định sẽ tự động sinh lịch chạy cuốn chiếu theo thứ & khung giờ đã chọn.',
                  '新規固定契約を作成すると、選択した曜日・時間帯で月間配車スケジュールが自動生成されます。',
                  'Creating a dedicated contract automatically generates monthly trips for the selected schedule.'
                ) }}
              </div>
            </template>

            <!-- Pairing & Accounts -->
            <div v-if="!isSpot" class="field sm:col-span-2">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Tài xế – Xe mặc định', '担当運転手・車両', 'Default Driver & Vehicle') }}</label>
              <NoriMasterSelect
                v-model="form.pairDriver"
                :fetch-page="pairDriverMasterLoader.fetchPage"
                :resolve-selected="pairDriverMasterLoader.resolveSelected"
                :fetch-key="`${form.contractStart}|${form.contractEnd}|${form.fixedStart}|${form.fixedEnd}|${form.weekdays.join(',')}|${form.model}`"
                :invalid="Boolean(err('pairDriver'))"
                :placeholder="bi('— Chưa gán tài xế —', '— 運転手未設定 —', '— No Driver Assigned —')"
                :search-placeholder="bi('Tìm mã, họ tên tài xế, SĐT, biển số xe...', 'ID・氏名・電話・ナンバーで検索...', 'Search driver ID, name, phone, plate...')"
                test-id="sel_pair_driver"
                @change="onPairDriverChange(); touch('pairDriver')"
                @blur="touch('pairDriver')"
              />
              <div v-if="err('pairDriver')" class="field-error">{{ err('pairDriver') }}</div>
            </div>

            <div v-if="isShared" class="field sm:col-span-2">
              <div class="field-head !h-[22px] !min-h-[22px] !flex-nowrap">
                <label class="req truncate">{{ bi('Người phê duyệt (R03)', '承認担当者 (R03)', 'Approver (R03)') }}</label>
                <span class="text-[11px] text-slate-500 font-medium truncate">
                  🏢 {{ bi(
                    `Áp dụng cho ${activeCorpMemberCount} TK của ${selectedProfileObj?.name || form.profileCode}`,
                    `${activeCorpMemberCount}名の社員に自動適用`,
                    `Applied to ${activeCorpMemberCount} active accounts`
                  ) }}
                </span>
              </div>
              <NoriMasterSelect
                v-model="form.approverId"
                :fetch-page="approverMasterLoader.fetchPage"
                :resolve-selected="approverMasterLoader.resolveSelected"
                :fetch-key="form.profileCode"
                :invalid="Boolean(err('approverId'))"
                :placeholder="bi('— Chọn người phê duyệt —', '— 承認担当者を選択 —', '— Select Approver —')"
                :search-placeholder="bi('Tìm họ tên, mã TK, SĐT, phòng ban...', '氏名・ID・電話・部署で検索...', 'Search name, ID, phone, dept...')"
                test-id="sel_cus_approver"
                @change="touch('approverId')"
                @blur="touch('approverId')"
              />
              <div v-if="err('approverId')" class="field-error">{{ err('approverId') }}</div>
            </div>

            <div v-if="!isShared" class="field sm:col-span-2">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate" :class="{ req: form.model === 'fixed' }">
                {{ isSpot ? bi('Tài khoản đại diện', '代表アカウント', 'Representative Account') : bi('Tài khoản sử dụng', '利用アカウント', 'Assigned Accounts') }}
              </label>
              <div class="flex gap-1.5 flex-wrap p-2 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-lg max-h-[88px] overflow-y-auto" data-testid="grp_linked_users">
                <label
                  v-for="u in matchingCustomerUsers"
                  :key="u.id"
                  class="inline-flex items-center gap-1.5 px-2.5 py-0.5 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-[11.5px] font-semibold"
                >
                  <input v-model="form.assignedUserIds" type="checkbox" :value="u.id" class="accent-[var(--nr-primary)]" @change="touch('assignedUserIds')">
                  <span>👤 {{ u.name }} ({{ u.phone }})</span>
                </label>
              </div>
              <div v-if="err('assignedUserIds')" class="field-error">{{ err('assignedUserIds') }}</div>
            </div>

            <div v-if="!isSpot" class="field sm:col-span-2">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ghi chú hợp đồng', '契約備考', 'Contract Notes') }}</label>
              <textarea
                v-model="form.contractNote"
                class="input !min-h-[56px]"
                data-testid="txa_contract_note"
                rows="2"
                :placeholder="bi('Nhập ghi chú về hợp đồng (điều khoản, thanh toán, phụ phí...)...', '契約に関する備考を入力...', 'Enter contract notes (terms, billing, surcharges...)...')"
                maxlength="500"
              />
            </div>
          </div>
        </section>

        <!-- RIGHT PANEL (Strict Uniform 3-Column Grid): Km Quota, Billing Terms & Tier-2 Fuel Norm History -->
        <section
          class="card nr-form-card p-4 space-y-3.5"
          :class="isSpot ? 'xl:col-span-5' : 'xl:col-span-7'"
        >
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14px] text-[#1E3A8A]">
              💰 {{ bi(
                '2. Định mức Km, Điều khoản Thanh toán & Nhiên liệu',
                '2. 距離上限・請求条件・燃料燃費基準',
                '2. Km Quota, Billing Rules & Fuel Terms'
              ) }}
            </div>
            <NuxtLink v-if="editId" :to="`/billing-reports`" class="text-[11.5px] font-bold text-blue-700 hover:underline">
              {{ bi('↗ Mở Báo cáo & Giấy YCTT', '↗ 請求レポートを開く', '↗ Open Billing Reports') }}
            </NuxtLink>
          </div>

          <!-- FIXED / SHARED: All 12 Km + Billing fields sit inside ONE unified 3x4 matrix aligned 1:1 with the 3-col Fuel section below -->
          <ContractBillingAndFuelSection
            v-if="!isSpot"
            :form="form"
            :fixed-start="form.fixedStart"
            :fixed-end="form.fixedEnd"
            :limit-km="form.limitKm"
            :standard-working-days="standardWorkingDays"
            :paired-vehicle-plate="pairedDriverVehicleMeta.plate"
            :paired-vehicle-fuel-type="pairedDriverVehicleMeta.fuelType"
            :paired-vehicle-suggested-norm="pairedDriverVehicleMeta.suggestedNorm"
            :latest-monthly-price="latestMonthlyFuelPrice"
            :revisions="fuelRevisions"
            @sync-monthly-from-daily="syncMonthlyFromDaily"
            @monthly-km-edited="monthlyKmManuallyEdited = true"
            @fuel-norm-edited="fuelNormManuallyEdited = true"
            @delete-revision="deleteFuelRevision"
          >
            <template #daily-km-field>
              <div class="field">
                <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Định mức Km / ngày', '1日基本距離上限 (km)', 'Daily Km Limit') }}</label>
                <input
                  v-model.number="form.limitKm"
                  type="number"
                  class="input font-bold !bg-white"
                  :class="{ invalid: Boolean(err('limitKm')) }"
                  data-testid="inp_limit_km"
                  @input="onDailyLimitInput(); touch('limitKm')"
                  @blur="touch('limitKm')"
                >
                <div v-if="err('limitKm')" class="field-error">{{ err('limitKm') }}</div>
              </div>
            </template>

            <template #over-rate-field>
              <div class="field">
                <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Đơn giá vượt Km (₫/km)', '超過距離単価 (₫/km)', 'Excess Km Rate (VND/km)') }}</label>
                <input
                  v-model.number="form.overRate"
                  type="number"
                  class="input font-bold !bg-white"
                  :class="{ invalid: Boolean(err('overRate')) }"
                  data-testid="inp_over_rate"
                  @input="touch('overRate')"
                  @blur="touch('overRate')"
                >
                <div v-if="err('overRate')" class="field-error">{{ err('overRate') }}</div>
              </div>
            </template>
          </ContractBillingAndFuelSection>

          <!-- SPOT Model: Compact 2-Column Km + Excess Rate + Notes -->
          <template v-else>
            <div class="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
              <div class="field">
                <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Định mức Km / ngày', '1日基本距離上限 (km)', 'Daily Km Limit') }}</label>
                <input
                  v-model.number="form.limitKm"
                  type="number"
                  class="input font-bold"
                  :class="{ invalid: Boolean(err('limitKm')) }"
                  data-testid="inp_limit_km"
                  @input="onDailyLimitInput(); touch('limitKm')"
                  @blur="touch('limitKm')"
                >
                <div v-if="err('limitKm')" class="field-error">{{ err('limitKm') }}</div>
              </div>
              <div class="field">
                <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Đơn giá vượt Km (₫/km)', '超過距離単価 (₫/km)', 'Excess Km Rate (VND/km)') }}</label>
                <input
                  v-model.number="form.overRate"
                  type="number"
                  class="input font-bold"
                  :class="{ invalid: Boolean(err('overRate')) }"
                  data-testid="inp_over_rate"
                  @input="touch('overRate')"
                  @blur="touch('overRate')"
                >
                <div v-if="err('overRate')" class="field-error">{{ err('overRate') }}</div>
              </div>
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Ghi chú hợp đồng', '契約備考', 'Contract Notes') }}</label>
              <textarea
                v-model="form.contractNote"
                class="input !min-h-[84px]"
                data-testid="txa_contract_note"
                rows="3"
                :placeholder="bi('Nhập ghi chú về hợp đồng thuê theo chuyến...', 'スポット契約に関する備考を入力...', 'Enter per-trip contract notes...')"
                maxlength="500"
              />
            </div>
          </template>

          <!-- Secondary Bottom Action Strip inside Right Panel for natural reading-order completion -->
          <div class="flex items-center justify-end gap-2.5 pt-2.5 border-t border-[var(--nr-border)]">
            <NuxtLink class="btn !h-9 !px-4" :to="backUrl">
              <X class="w-4 h-4 shrink-0" />
              <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
            </NuxtLink>
            <button
              type="button"
              class="btn btn-primary !h-9 !px-5 font-bold"
              :disabled="loadingContract || savingContract"
              @click="saveContract"
            >
              <Loader2 v-if="savingContract" class="w-4 h-4 animate-spin shrink-0" />
              <Save v-else class="w-4 h-4 shrink-0" />
              <span>{{ saveButtonLabel }}</span>
            </button>
          </div>
        </section>
      </div>
    </NoriFormLoading>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Loader2, Save, X } from 'lucide-vue-next'
import type { CustomerType, RentalModel } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import { useFormValidation } from '~/composables/useFormValidation'
import {
  createCustomerAccountMasterLoader,
  createCustomerMasterLoader,
  createDriverMasterLoader
} from '~/composables/useMasterSelectLoaders'
import {
  buildContractApiPayload,
  detectFixedPairConflict,
  hydrateContractFormFromDto,
  type DriverOptionDto,
  type FixedContractSlotDto,
  type LoadedContractDto,
  type ProfileOptionDto,
  type UserOptionDto
} from '~/lib/contractFormHelpers'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import ContractBillingAndFuelSection, {
  type LatestMonthlyFuelSnapshot
} from '~/components/contracts/ContractBillingAndFuelSection.vue'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriMasterSelect, { type MasterSelectOption } from '~/components/nori/NoriMasterSelect.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'
import type { ContractFuelPriceMode, ContractFuelRevisionDto } from '~/types/billingReports'

const route = useRoute()
const router = useRouter()
const {
  TODAY,
  WEEKDAYS_META,
  bi,
  msgText,
  toast,
  addMonthsIso
} = useNori()

const editId = computed(() => String(route.query.id || '').trim() || null)
const cloneId = computed(() => String(route.query.clone || '').trim() || null)
const presetCode = computed(() => String(route.query.code || '').trim().toUpperCase())
const backMode = computed(() => String(route.query.back || ''))

const profileList = ref<ProfileOptionDto[]>([])
const driverList = ref<DriverOptionDto[]>([])
const userList = ref<UserOptionDto[]>([])
const fixedContractList = ref<FixedContractSlotDto[]>([])

const form = reactive({
  cusType: 'corp' as CustomerType,
  model: 'fixed' as RentalModel,
  profileCode: 'SAKURA-VN',
  sharedDept: '',
  name: '',
  contractStart: TODAY,
  contractEnd: addMonthsIso(TODAY, 12),
  weekdays: ['mon', 'tue', 'wed', 'thu', 'fri'] as string[],
  fixedStart: '07:30',
  fixedEnd: '17:30',
  approverId: '',
  pairDriver: '',
  assignedUserIds: [] as string[],
  limitKm: 100,
  monthlyLimitKm: 2200,
  overRate: 15000,
  ccaNo: '',
  cutoffStartDay: 1,
  cutoffEndDay: 31,
  baseMonthlyFee: 34500000,
  overtimeHourlyRate: 94000,
  weekendStart: '08:00',
  weekendEnd: '17:00',
  sundayRate: 1470000,
  nationalHolidayRate: 1920000,
  overnightRate: 520000,
  vatPercent: 8,
  fuelNorm: 13,
  fuelPriceMode: 'MONTHLY_TABLE' as ContractFuelPriceMode,
  fixedFuelPriceExVat: 20843,
  fuelTermsNote: '',
  effectiveFromMonth: TODAY.slice(0, 7),
  contractNote: ''
})

const monthlyKmManuallyEdited = ref(false)
const fuelNormManuallyEdited = ref(false)
const fuelRevisions = ref<ContractFuelRevisionDto[]>([])
const loadedPairedDriverId = ref('')
const loadedPairedVehicleId = ref('')
const loadedPairedVehiclePlate = ref('')
const loadedPairedVehicleFuelType = ref<'GASOLINE' | 'DIESEL'>('GASOLINE')
const loadedPairedVehicleSuggestedNorm = ref(13)
const loadedScheduleKey = ref('')
const latestMonthlyFuelPrice = ref<LatestMonthlyFuelSnapshot>({
  billing_month: '2026-12',
  gasoline_price_ex_vat_vnd: 20843,
  diesel_price_ex_vat_vnd: 17850
})

const pairedDriverVehicleMeta = computed(() => {
  if (
    editId.value
    && form.pairDriver === loadedPairedDriverId.value
    && (loadedPairedVehicleId.value || loadedPairedVehiclePlate.value)
  ) {
    return {
      plate: loadedPairedVehiclePlate.value,
      fuelType: loadedPairedVehicleFuelType.value,
      suggestedNorm: loadedPairedVehicleSuggestedNorm.value
    }
  }
  const drv = driverList.value.find(d => d.id === form.pairDriver)
  return {
    plate: drv?.plate || '',
    fuelType: String(drv?.vehicleFuelType || 'GASOLINE').toUpperCase() === 'DIESEL' ? 'DIESEL' : 'GASOLINE',
    suggestedNorm: Number(drv?.vehicleSuggestedNorm) > 0 ? Number(drv?.vehicleSuggestedNorm) : 13
  }
})

function onPairDriverChange(): void {
  if (!editId.value && !fuelNormManuallyEdited.value) {
    form.fuelNorm = pairedDriverVehicleMeta.value.suggestedNorm
  }
}

function onContractStartInput(): void {
  if (!editId.value && form.contractStart && form.contractStart.length >= 7) {
    form.effectiveFromMonth = form.contractStart.slice(0, 7)
  }
}

const standardWorkingDays = computed(() => {
  if (form.weekdays.includes('sun')) return 30
  if (form.weekdays.includes('sat')) return 26
  return 22
})

function onDailyLimitInput(): void {
  if (!monthlyKmManuallyEdited.value) {
    form.monthlyLimitKm = Math.max(1, (Number(form.limitKm) || 100) * standardWorkingDays.value)
  }
}

function syncMonthlyFromDaily(): void {
  form.monthlyLimitKm = Math.max(1, (Number(form.limitKm) || 100) * standardWorkingDays.value)
  monthlyKmManuallyEdited.value = false
}

const pageTitle = computed(() => {
  if (editId.value) {
    return bi(`✏️ Chỉnh sửa Hợp đồng: ${editId.value}`, `✏️ 顧客契約を編集: ${editId.value}`, `✏️ Edit Customer Contract: ${editId.value}`)
  }
  if (cloneId.value) {
    return bi(`📋 Nhân bản Hợp đồng ${cloneId.value}`, `📋 契約 ${cloneId.value} を複製`, `📋 Clone Contract ${cloneId.value}`)
  }
  return bi('📝 Tạo Hợp đồng mới', '📝 新規契約を登録', '📝 New Contract')
})

const saveButtonLabel = computed(() => {
  if (savingContract.value) return bi('Đang lưu...', '保存中...', 'Saving...')
  if (!editId.value && form.model === 'fixed') {
    return bi('Lưu & Sinh lịch tháng', '保存して月間配車生成', 'Save & Gen Monthly')
  }
  return bi('Lưu Hợp đồng', '契約を保存', 'Save Contract')
})

const backUrl = computed(() => {
  if (backMode.value === 'detail') {
    const cc = form.profileCode || presetCode.value || 'SAKURA-VN'
    return `/customers/detail?code=${encodeURIComponent(cc)}`
  }
  return '/contracts'
})

const isSpot = computed(() => form.model === 'spot')
const isShared = computed(() => form.model === 'shared' && form.cusType !== 'individual')

const matchingProfiles = computed(() => profileList.value.filter(p => p.type === form.cusType))
const selectedProfileObj = computed(() =>
  profileList.value.find(p => p.code.toUpperCase() === form.profileCode.toUpperCase()) || null
)

const activeCorpMemberCount = computed(() =>
  userList.value.filter(u => u.companyCode.toUpperCase() === form.profileCode.toUpperCase()).length
)

const matchingApprovers = computed(() => {
  const all = userList.value.filter(u => u.role === 'R03')
  return form.profileCode
    ? all.filter(a => a.companyCode.toUpperCase() === form.profileCode.toUpperCase())
    : all
})

const matchingCustomerUsers = computed(() => {
  const p = selectedProfileObj.value
  if (!p) return []
  return userList.value.filter(
    u => u.companyCode.toUpperCase() === p.code.toUpperCase() || u.id === p.primaryUserId
  )
})

function autoFillTitle(): void {
  if (editId.value) return
  const p = selectedProfileObj.value
  if (!p) return
  const suffix = form.model === 'shared'
    ? bi('Xe chung phòng ban', '部署共有車両', 'Shared Car')
    : form.model === 'fixed'
      ? bi('Thuê tháng cố định', '月極専属車両', 'Dedicated Monthly')
      : bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental')
  form.name = `${p.name} — ${suffix}`
}

function onCusTypeChange(): void {
  if (form.cusType === 'individual' && form.model === 'shared') {
    form.model = 'fixed'
  }
  const first = matchingProfiles.value[0]
  form.profileCode = first ? first.code : ''
  onProfileChange()
}

function onProfileChange(): void {
  const p = selectedProfileObj.value
  form.approverId = matchingApprovers.value.length === 1 ? matchingApprovers.value[0]!.id : ''
  form.assignedUserIds = p && p.type === 'individual' && p.primaryUserId
    ? [p.primaryUserId]
    : (matchingCustomerUsers.value.length === 1 ? [matchingCustomerUsers.value[0]!.id] : [])
  autoFillTitle()
}

function onProfileMasterChange(code: string, opt: MasterSelectOption | null): void {
  if (opt && opt.meta) {
    const exists = profileList.value.some(p => p.code.toUpperCase() === code.toUpperCase())
    if (!exists) {
      profileList.value.unshift({
        id: String(opt.meta.id || ''),
        code,
        name: String(opt.meta.name || opt.label),
        type: (opt.meta.type === 'individual' ? 'individual' : 'corp') as CustomerType,
        primaryUserId: String(opt.meta.primaryUserId || '')
      })
    }
  }
  onProfileChange()
}

const cusProfileMasterLoader = createCustomerMasterLoader({
  profileType: () => form.cusType,
  valueField: 'code',
  showTypeIcon: true
})

const approverMasterLoader = createCustomerAccountMasterLoader({
  role: () => 'R03',
  companyCode: () => form.profileCode,
  status: () => 'active'
})

function findFixedPairConflict(driverId: string): FixedContractSlotDto | null {
  return detectFixedPairConflict({
    driverId,
    model: form.model,
    editId: editId.value,
    loadedPairedDriverId: loadedPairedDriverId.value,
    loadedScheduleKey: loadedScheduleKey.value,
    contractStart: form.contractStart,
    contractEnd: form.contractEnd,
    fixedStart: form.fixedStart,
    fixedEnd: form.fixedEnd,
    weekdays: form.weekdays,
    todayIso: TODAY,
    drivers: driverList.value,
    fixedContracts: fixedContractList.value
  })
}

function driverFixedConflictLabel(driverId: string): string {
  const hit = findFixedPairConflict(driverId)
  if (!hit) return ''
  return ` [⛔ ${bi(`Đang gắn HĐ cố định ${hit.id}`, `固定契約 ${hit.id} 割当済`, `Bound to Fixed ${hit.id}`)}]`
}

const pairDriverMasterLoader = createDriverMasterLoader({
  decorateOption: (d, base) => {
    const conflictNote = driverFixedConflictLabel(d.id)
    if (!conflictNote) return base
    return {
      ...base,
      badge: bi('Trùng khung giờ HĐ', '固定契約重複', 'Contract Overlap'),
      badgeTone: 'warn',
      sublabel: `${base.sublabel || ''}${conflictNote}`
    }
  }
})

const loadingContract = ref(false)
const savingContract = ref(false)

async function initForm(): Promise<void> {
  loadingContract.value = true
  try {
    const { status, envelope } = await apiRequest<{
      today?: string
      profiles: ProfileOptionDto[]
      drivers: DriverOptionDto[]
      users: UserOptionDto[]
      fixed_contracts?: FixedContractSlotDto[]
      latest_monthly_fuel_price?: LatestMonthlyFuelSnapshot
    }>('/contracts/form-options')
    if (status === 200 && envelope.ok && envelope.data) {
      profileList.value = envelope.data.profiles
      driverList.value = envelope.data.drivers
      userList.value = envelope.data.users
      fixedContractList.value = envelope.data.fixed_contracts || []
      if (envelope.data.latest_monthly_fuel_price) {
        latestMonthlyFuelPrice.value = envelope.data.latest_monthly_fuel_price
      }
    }

    const srcId = editId.value || cloneId.value
    if (srcId) {
      const res = await apiRequest<LoadedContractDto>(`/contracts/${encodeURIComponent(srcId)}`)
      if (res.status === 200 && res.envelope.ok && res.envelope.data) {
        const hydrated = hydrateContractFormFromDto({
          form,
          dto: res.envelope.data,
          isClone: Boolean(cloneId.value),
          todayIso: TODAY,
          nextYearIso: addMonthsIso(TODAY, 12),
          extraVehicleLabel: bi('Xe bổ sung', '追加車両', 'Extra Vehicle')
        })
        monthlyKmManuallyEdited.value = true
        fuelNormManuallyEdited.value = true
        fuelRevisions.value = hydrated.fuelRevisions
        loadedPairedDriverId.value = hydrated.pairedDriverId
        loadedPairedVehicleId.value = hydrated.pairedVehicleId
        loadedPairedVehiclePlate.value = hydrated.pairedVehiclePlate
        loadedPairedVehicleFuelType.value = hydrated.pairedVehicleFuelType
        loadedPairedVehicleSuggestedNorm.value = hydrated.pairedVehicleSuggestedNorm
        loadedScheduleKey.value = hydrated.scheduleKey
        return
      }
    }

    const presetProf = presetCode.value
      ? profileList.value.find(p => p.code.toUpperCase() === presetCode.value) || null
      : null
    form.cusType = presetProf ? presetProf.type : 'corp'
    form.profileCode = presetProf ? presetProf.code : (matchingProfiles.value[0]?.code || 'SAKURA-VN')
    onProfileChange()
    const freeDrv = driverList.value.find(d => Boolean(d.defaultVeh) && !findFixedPairConflict(d.id))
      || driverList.value.find(d => !findFixedPairConflict(d.id))
    form.pairDriver = freeDrv ? freeDrv.id : ''
    form.fuelNorm = pairedDriverVehicleMeta.value.suggestedNorm
    form.effectiveFromMonth = (form.contractStart || TODAY).slice(0, 7)
  } catch {
    // handled by apiRequest
  } finally {
    loadingContract.value = false
  }
}

onMounted(() => {
  void initForm()
})

type ContractField = 'name' | 'contractStart' | 'contractEnd' | 'weekdays' | 'fixedStart' | 'fixedEnd' | 'approverId' | 'pairDriver' | 'assignedUserIds' | 'limitKm' | 'overRate'

const { touch, err, validateAll } = useFormValidation<ContractField>(() => {
  const nonSpot = form.model !== 'spot'
  const lim = Number(form.limitKm)
  const rate = Number(form.overRate)
  const pairHit = findFixedPairConflict(form.pairDriver)
  return {
    name: !form.name.trim()
      ? msgText('MSG-COM-E02', ['Tên gói hợp đồng', '契約プラン名', 'Contract Package Name'])
      : '',
    contractStart: nonSpot && !form.contractStart
      ? msgText('MSG-COM-E02', ['Ngày bắt đầu hợp đồng', '契約開始日', 'Contract Start Date'])
      : '',
    contractEnd: nonSpot
      ? (!form.contractEnd
          ? msgText('MSG-COM-E02', ['Ngày kết thúc hợp đồng', '契約終了日', 'Contract End Date'])
          : (form.contractStart && form.contractEnd < form.contractStart
              ? bi('Ngày kết thúc phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
              : ''))
      : '',
    weekdays: nonSpot && !form.weekdays.length
      ? msgText('MSG-COM-E02', ['Ngày chạy trong tuần', '運行曜日', 'Operating Weekdays'])
      : '',
    fixedStart: nonSpot && !form.fixedStart
      ? msgText('MSG-COM-E02', ['Giờ đón cố định', '固定開始時刻', 'Fixed Start Time'])
      : '',
    fixedEnd: nonSpot
      ? (!form.fixedEnd
          ? msgText('MSG-COM-E02', ['Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time'])
          : (form.fixedStart && form.fixedEnd <= form.fixedStart
              ? bi('Giờ kết thúc phải lớn hơn giờ bắt đầu.', '終了時刻は開始時刻より後にしてください。', 'End time must be after start time.')
              : ''))
      : '',
    approverId: form.model === 'shared' && !form.approverId
      ? msgText('MSG-COM-E02', ['Người phê duyệt xe dùng chung', '共用車承認者', 'Shared-Car Approver'])
      : '',
    pairDriver: pairHit
      ? bi(
          `Tài xế / Xe này đã gắn cố định cho hợp đồng ${pairHit.id} (${pairHit.name}) khung giờ ${pairHit.fixed_start_time}–${pairHit.fixed_end_time}.`,
          `この運転手・車両は固定契約 ${pairHit.id}（${pairHit.fixed_start_time}–${pairHit.fixed_end_time}）に既に割り当てられています。`,
          `This driver/vehicle is already bound to fixed contract ${pairHit.id} (${pairHit.fixed_start_time}–${pairHit.fixed_end_time}).`
        )
      : '',
    assignedUserIds: form.model === 'fixed' && !form.assignedUserIds.length
      ? msgText('MSG-COM-E02', ['Người sử dụng xe cố định', '固定車利用者', 'Assigned User(s)'])
      : '',
    limitKm: Number.isNaN(lim) || lim <= 0
      ? bi('Định mức Km phải lớn hơn 0.', '距離上限は1以上で入力してください。', 'Daily Km limit must be greater than 0.')
      : '',
    overRate: Number.isNaN(rate) || rate < 0
      ? bi('Đơn giá vượt Km không được âm.', '超過単価は0以上で入力してください。', 'Excess Km rate cannot be negative.')
      : ''
  }
})

async function saveContract(): Promise<void> {
  if (savingContract.value || loadingContract.value) return
  if (!validateAll()) return
  const p = selectedProfileObj.value
  if (!p) return
  const pairedDrvObj = form.model !== 'spot' && form.pairDriver
    ? driverList.value.find(d => d.id === form.pairDriver) || null
    : null
  const pairedVehId = (
    editId.value
    && form.pairDriver === loadedPairedDriverId.value
    && loadedPairedVehicleId.value
  )
    ? loadedPairedVehicleId.value
    : (pairedDrvObj ? pairedDrvObj.defaultVeh : '')

  savingContract.value = true
  try {
    markLocalSyncActivity()
    const isCreatingNew = !editId.value
    const path = editId.value ? `/contracts/${encodeURIComponent(editId.value)}` : '/contracts'
    const method = editId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest<{
      contract_id?: string
      generated_count?: number
      generated_month?: string
    }>(path, {
      method,
      body: buildContractApiPayload({
        form,
        customerProfileId: p.id,
        pairedVehicleId: pairedVehId,
        standardWorkingDays: standardWorkingDays.value,
        todayIso: TODAY,
        nextYearIso: addMonthsIso(TODAY, 12)
      })
    })
    if (status !== 200 || !envelope.ok) {
      touch('pairDriver')
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
      return
    }

    let generatedCount = typeof envelope.data?.generated_count === 'number' ? envelope.data.generated_count : undefined
    const targetYm = (form.contractStart && form.contractStart > TODAY ? form.contractStart : TODAY).slice(0, 7)
    let generatedYm = envelope.data?.generated_month || targetYm

    if (isCreatingNew && form.model === 'fixed' && generatedCount === undefined && envelope.data?.contract_id) {
      try {
        const genRes = await apiRequest<{ generated_count: number }>(
          `/contracts/${encodeURIComponent(envelope.data.contract_id)}/generate-monthly-bookings`,
          { method: 'POST', body: { year_month: targetYm } }
        )
        if (genRes.status === 200 && genRes.envelope.ok && genRes.envelope.data) {
          generatedCount = genRes.envelope.data.generated_count
          generatedYm = targetYm
        }
      } catch { /* Ignore fallback generation outside month */ }
    }

    const extraQuery: Record<string, string> = { saved_contract: '1' }
    if (isCreatingNew && typeof generatedCount === 'number' && generatedCount > 0) {
      extraQuery.generated = String(generatedCount)
      extraQuery.ym = generatedYm
    }

    if (backMode.value === 'detail') {
      await router.push({ path: '/customers/detail', query: { code: p.code, ...extraQuery } })
    } else {
      await router.push({ path: '/contracts', query: extraQuery })
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingContract.value = false
  }
}

async function deleteFuelRevision(effectiveMonth: string): Promise<void> {
  if (!editId.value || fuelRevisions.value.length <= 1) return
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(
      `/contracts/${encodeURIComponent(editId.value)}/fuel-revisions/${encodeURIComponent(effectiveMonth)}`,
      { method: 'DELETE' }
    )
    if (status === 200 && envelope.ok) {
      fuelRevisions.value = fuelRevisions.value.filter(r => r.effective_month !== effectiveMonth)
      if (fuelRevisions.value[0]) {
        const latest = fuelRevisions.value[0]
        form.effectiveFromMonth = latest.effective_month
        form.fuelNorm = latest.fuel_norm_l_per_100km
        form.fuelPriceMode = latest.fuel_price_mode === 'CONTRACT_FIXED' ? 'CONTRACT_FIXED' : 'MONTHLY_TABLE'
        form.fixedFuelPriceExVat = latest.fixed_fuel_price_ex_vat_vnd || 0
        form.fuelTermsNote = latest.note || ''
      }
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.detail || envelope.code || 'MSG-COM-E01', 'Error')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  }
}
</script>
