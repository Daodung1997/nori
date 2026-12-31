<template>
  <main class="nr-page narrow">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_cus_form_title">
          {{ existingProfile ? bi(`✏️ Sửa Khách hàng: ${existingProfile.name}`, `✏️ 顧客編集: ${existingProfile.name}`, `✏️ Edit Customer: ${existingProfile.name}`) : bi('＋ Tạo Khách hàng mới', '＋ 新規顧客登録', '+ New Customer') }}
        </h1>
      </div>
      <div class="spacer" />
      <NuxtLink class="btn" data-testid="lnk_back_cus_prev" :to="backUrl">
        <ArrowLeft class="w-4 h-4 shrink-0" />
        <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
      </NuxtLink>
    </div>

    <div class="card card-pad nr-form-card">
      <div class="font-extrabold text-[15px] text-[#1E3A8A] border-b border-[var(--nr-border)] pb-2.5 mb-3.5">
        {{ bi('Thông tin Hồ sơ Khách hàng', '顧客プロフィール情報', 'Customer Profile Details') }}
      </div>

      <NoriFormLoading :loading="loadingProfile" :submitting="savingProfile" :rows="5">
      <div class="form-grid">
        <div class="field">
          <label class="req">{{ bi('Loại khách hàng', '顧客種別', 'Customer Type') }}</label>
          <select v-model="form.type" class="input" data-testid="sel_profile_type" :disabled="isEditMode">
            <option value="corp">{{ bi('🏢 Doanh nghiệp', '🏢 法人', '🏢 Corporate') }}</option>
            <option value="individual">{{ bi('👤 Cá nhân', '👤 個人', '👤 Individual') }}</option>
          </select>
        </div>

        <div v-if="form.type === 'corp'" class="field">
          <label class="req">{{ bi('Mã doanh nghiệp', '企業コード', 'Company Code') }}</label>
          <input
            v-model="form.code"
            name="nori_prof_company_code"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('code')) }"
            data-testid="inp_profile_code"
            :readonly="isEditMode"
            placeholder="VD: HONDA-VN"
            maxlength="30"
            @input="onCorpCodeInput"
            @blur="touch('code')"
          >
          <div v-if="err('code')" class="field-error">{{ err('code') }}</div>
        </div>

        <div class="field full">
          <label class="req">
            {{ form.type === 'individual' ? bi('Họ tên', '氏名', 'Full Name') : bi('Tên doanh nghiệp', '法人名', 'Company Name') }}
          </label>
          <input
            v-model="form.name"
            name="nori_prof_display_name"
            autocomplete="off"
            data-lpignore="true"
            data-1p-ignore="true"
            data-form-type="other"
            class="input"
            :class="{ invalid: Boolean(err('name')) }"
            data-testid="inp_profile_name"
            :placeholder="form.type === 'individual' ? bi('Nhập họ tên', '氏名を入力', 'Enter full name') : bi('Nhập tên doanh nghiệp', '法人名を入力', 'Enter company name')"
            maxlength="100"
            @input="touch('name')"
            @blur="touch('name')"
          >
          <div v-if="err('name')" class="field-error">{{ err('name') }}</div>
        </div>

        <div v-if="form.type === 'individual' && !isEditMode" class="field full">
          <label class="flex items-center gap-2 cursor-pointer text-[13px] font-bold text-[#0F766E] bg-[#F0FDFA] border border-[#99F6E4] px-3 py-2 rounded-lg">
            <input v-model="form.autoUser" type="checkbox" data-testid="chk_auto_user" class="w-4 h-4 accent-[#0D9488]">
            <span>{{ bi('🪪 Tạo kèm tài khoản ứng dụng', '🪪 アプリアカウントを同時作成', '🪪 Also create app account') }}</span>
          </label>
        </div>

        <template v-if="form.type === 'individual'">
          <div class="field">
            <label class="req">{{ bi('Số điện thoại', '電話番号', 'Phone Number') }}</label>
            <input
              v-model="form.phone"
              name="nori_ind_contact_phone"
              autocomplete="off"
              data-lpignore="true"
              data-1p-ignore="true"
              data-form-type="other"
              class="input"
              :class="{ invalid: Boolean(err('phone')) }"
              data-testid="inp_ind_phone"
              placeholder="090xxxxxxx"
              maxlength="11"
              @input="onIndContactInput('phone')"
              @blur="touch('phone')"
            >
            <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
          </div>
          <div class="field">
            <label class="req">{{ bi('Email', 'メールアドレス', 'Email') }}</label>
            <input
              v-model="form.email"
              type="email"
              name="nori_ind_contact_email"
              autocomplete="off"
              data-lpignore="true"
              data-1p-ignore="true"
              data-form-type="other"
              class="input"
              :class="{ invalid: Boolean(err('email')) }"
              data-testid="inp_ind_email"
              placeholder="name@gmail.com"
              maxlength="100"
              @input="onIndContactInput('email')"
              @blur="touch('email')"
            >
            <div v-if="err('email')" class="field-error">{{ err('email') }}</div>
          </div>
          <div v-if="!isEditMode && (form.autoUser || form.autoContract)" class="field full">
            <div class="flex items-center justify-between gap-2">
              <label>{{ bi('Mật khẩu khởi tạo ứng dụng', 'アプリ初期パスワード', 'Initial App Password') }}</label>
              <button
                type="button"
                class="text-[11.5px] font-bold text-[#1D4ED8] hover:underline bg-transparent border-0 p-0 cursor-pointer"
                data-testid="btn_gen_ind_pw"
                @click="fillRandomIndPassword"
              >
                🎲 {{ bi('Tự sinh mật khẩu', '自動生成', 'Auto-generate') }}
              </button>
            </div>
            <div class="nr-pw-wrap">
              <input
                v-model="form.initialPassword"
                :type="resolveSafeManagementSecretInputType(showIndPw, indPwFocused, form.initialPassword)"
                name="nori_ind_initial_secret"
                autocomplete="new-password"
                data-lpignore="true"
                data-1p-ignore="true"
                data-form-type="other"
                class="input !pr-10"
                :class="{ invalid: Boolean(err('initialPassword')) }"
                data-testid="inp_ind_initial_password"
                :placeholder="bi('Để trống hệ thống tự sinh & gửi qua Email', '空欄の場合は自動生成してメール送信', 'Leave blank to auto-generate & email')"
                maxlength="64"
                @mousedown="indPwFocused = true"
                @focus="indPwFocused = true"
                @input="touch('initialPassword')"
                @blur="indPwFocused = false; touch('initialPassword')"
              >
              <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showIndPw = !showIndPw">
                {{ showIndPw ? '🙈' : '👁' }}
              </button>
            </div>
            <div v-if="err('initialPassword')" class="field-error">{{ err('initialPassword') }}</div>
            <div v-else class="text-[11.5px] text-[#0F766E] font-medium">
              📧 {{ bi('Hệ thống tự động gửi tài khoản (SĐT/Email) kèm mật khẩu lần đầu về Email khách hàng.', '登録メールアドレス宛にログイン情報と初期パスワードが自動送信されます。', 'Login credentials and initial password will be emailed automatically.') }}
            </div>
          </div>
        </template>

        <div v-if="form.type === 'corp'" class="field full">
          <label>{{ bi('Đầu mối liên hệ', '連絡先・担当者', 'Contact Person') }}</label>
          <input
            v-model="form.contact"
            class="input"
            data-testid="inp_corp_contact"
            :placeholder="bi('VD: Nguyễn Văn A · 0901234567', '例: グエン・バン・A · 0901234567', 'e.g. Nguyen Van A · 0901234567')"
            maxlength="100"
          >
        </div>

        <!-- Auto-Provisioned Initial Corporate Manager Account (Role R03) for New Corporate Customers -->
        <div
          v-if="form.type === 'corp' && !isEditMode"
          class="field full rounded-xl border border-[#99F6E4] bg-[#F0FDFA] p-3.5"
          data-testid="sec_corp_initial_manager"
        >
          <div class="flex flex-wrap items-center justify-between gap-2 pb-2.5 mb-3 border-b border-[#99F6E4]">
            <div>
              <div class="text-[13.5px] font-extrabold text-[#0F766E]">
                🔑 {{ bi('Tài khoản Quản lý Doanh nghiệp khởi tạo (Vai trò R03 · Đang hoạt động)', '初期法人管理者アカウント自動作成（ロールR03・有効）', 'Initial Corporate Manager Account (Role R03 · Active)') }}
              </div>
              <div class="text-[11.5px] text-[#115E59] mt-0.5">
                {{ bi(
                  'Tự động tạo kèm 01 tài khoản quyền Quản lý (R03) gắn với doanh nghiệp để có thể đăng ký Hợp đồng ngay. Để trống hệ thống sẽ tự cấp thông tin mặc định theo Mã DN.',
                  '保存時に法人管理者(R03)アカウントを1件自動作成し、すぐに契約登録できるようにします。空欄の場合は企業コードから初期値を自動採番します。',
                  'Automatically provisions 1 active R03 Manager account linked to this company so contracts can be created right away. Leave blank to auto-generate defaults.'
                ) }}
              </div>
            </div>
            <button
              type="button"
              class="btn btn-sm !h-7 !px-2.5 !text-[11.5px] !bg-white !border-[#14B8A6] !text-[#0F766E]"
              data-testid="btn_autofill_corp_mgr"
              @click="fillSuggestedCorpManager"
            >
              ⚡ {{ bi('Gợi ý nhanh theo Mã DN', '企業コードから自動入力', 'Quick-fill from Code') }}
            </button>
          </div>

          <div class="form-grid">
            <div class="field">
              <label>{{ bi('Họ tên Người quản lý (R03)', '管理者氏名 (R03)', 'Manager Full Name (R03)') }}</label>
              <input
                v-model="form.managerName"
                class="input !bg-white"
                data-testid="inp_corp_mgr_name"
                :placeholder="bi(`VD: Quản lý ${form.name.trim() || 'Doanh nghiệp'}`, '例: 総務部 管理者', 'e.g. Admin Manager')"
                maxlength="100"
              >
            </div>
            <div class="field">
              <label>{{ bi('Phòng ban / Chức vụ', '部署・役職', 'Department / Title') }}</label>
              <input
                v-model="form.managerDept"
                class="input !bg-white"
                data-testid="inp_corp_mgr_dept"
                :placeholder="bi('Phòng Hành chính - Quản lý', '総務・車両管理担当', 'Admin & Fleet Manager')"
                maxlength="100"
              >
            </div>
            <div class="field">
              <label>{{ bi('SĐT đăng nhập App Quản lý', '管理者電話番号', 'Manager Login Phone') }}</label>
              <input
                v-model="form.phone"
                name="nori_corp_mgr_phone"
                autocomplete="off"
                data-lpignore="true"
                data-1p-ignore="true"
                data-form-type="other"
                class="input !bg-white"
                :class="{ invalid: Boolean(err('phone')) }"
                data-testid="inp_corp_mgr_phone"
                :placeholder="bi('090xxxxxxx (Để trống tự cấp SĐT)', '090xxxxxxx（空欄で自動採番）', '090xxxxxxx (Blank = auto-assign)')"
                maxlength="11"
                @input="onIndContactInput('phone')"
                @blur="touch('phone')"
              >
              <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
            </div>
            <div class="field">
              <label>{{ bi('Email nhận thông tin tài khoản', '管理者メールアドレス', 'Manager Email') }}</label>
              <input
                v-model="form.email"
                type="email"
                name="nori_corp_mgr_email"
                autocomplete="off"
                data-lpignore="true"
                data-1p-ignore="true"
                data-form-type="other"
                class="input !bg-white"
                :class="{ invalid: Boolean(err('email')) }"
                data-testid="inp_corp_mgr_email"
                :placeholder="bi('manager@company.vn (Để trống tự cấp)', 'manager@company.vn（空欄で自動生成）', 'manager@company.vn (Blank = auto)')"
                maxlength="100"
                @input="onIndContactInput('email')"
                @blur="touch('email')"
              >
              <div v-if="err('email')" class="field-error">{{ err('email') }}</div>
            </div>
            <div class="field full">
              <div class="flex items-center justify-between gap-2">
                <label>{{ bi('Mật khẩu khởi tạo TK Quản lý', '初期パスワード', 'Initial Manager Password') }}</label>
                <button
                  type="button"
                  class="text-[11.5px] font-bold text-[#0F766E] hover:underline bg-transparent border-0 p-0 cursor-pointer"
                  data-testid="btn_gen_corp_pw"
                  @click="fillRandomIndPassword"
                >
                  🎲 {{ bi('Tự sinh mật khẩu', '自動生成', 'Auto-generate') }}
                </button>
              </div>
              <div class="nr-pw-wrap">
                <input
                  v-model="form.initialPassword"
                  :type="resolveSafeManagementSecretInputType(showIndPw, indPwFocused, form.initialPassword)"
                  name="nori_corp_initial_secret"
                  autocomplete="new-password"
                  data-lpignore="true"
                  data-1p-ignore="true"
                  data-form-type="other"
                  class="input !bg-white !pr-10"
                  :class="{ invalid: Boolean(err('initialPassword')) }"
                  data-testid="inp_corp_initial_password"
                  :placeholder="bi('Để trống hệ thống tự sinh mật khẩu chuẩn bảo mật', '空欄の場合は自動生成', 'Leave blank to auto-generate secure password')"
                  maxlength="64"
                  @mousedown="indPwFocused = true"
                  @focus="indPwFocused = true"
                  @input="touch('initialPassword')"
                  @blur="indPwFocused = false; touch('initialPassword')"
                >
                <button type="button" class="nr-pw-eye" aria-label="Toggle password" @click="showIndPw = !showIndPw">
                  {{ showIndPw ? '🙈' : '👁' }}
                </button>
              </div>
              <div v-if="err('initialPassword')" class="field-error">{{ err('initialPassword') }}</div>
            </div>
          </div>
        </div>

        <div class="field full">
          <label>{{ bi('Địa chỉ', '住所', 'Address') }}</label>
          <input
            v-model="form.address"
            class="input"
            data-testid="inp_profile_address"
            :placeholder="bi('VD: KCN Thăng Long, Hà Nội', '例: ハノイ・タンロン工業団地', 'e.g. Thang Long IP, Hanoi')"
            maxlength="255"
          >
        </div>

        <div class="field full">
          <label>{{ bi('Ghi chú', '備考', 'Notes') }}</label>
          <textarea
            v-model="form.note"
            class="input"
            data-testid="txa_profile_note"
            rows="2"
            :placeholder="bi('Nhập ghi chú về khách hàng (nếu có)...', '顧客に関する備考を入力（任意）...', 'Enter customer notes (optional)...')"
            maxlength="500"
          />
        </div>

        <div class="field full">
          <label>{{ bi('📌 Ghi chú phục vụ cho tài xế', '📌 運転手向け注意事項', '📌 Service Notes for Driver') }}</label>
          <textarea
            v-model="form.driverNotes"
            class="input"
            data-testid="txa_profile_driver_notes"
            rows="3"
            :placeholder="bi('VD: Không mở nhạc, điều hòa 25°C, đón cổng B...', '例: 音楽オフ・エアコン25℃・Bゲート迎え...', 'e.g. No music, AC 25°C, Gate B pickup...')"
            maxlength="500"
          />
        </div>
      </div>

      <!-- Optional Initial Rental Contract for New Individual -->
      <div v-if="form.type === 'individual' && !isEditMode" class="mt-4 pt-3.5 border-t border-dashed border-[var(--nr-border)]">
        <label class="flex items-center gap-2 cursor-pointer text-[13.5px] font-extrabold text-[#1E3A8A] bg-[#EFF6FF] border border-[#BFDBFE] px-3 py-2.5 rounded-lg">
          <input v-model="form.autoContract" type="checkbox" data-testid="chk_auto_contract" class="w-4 h-4 accent-[var(--nr-primary)]">
          <span>{{ bi('📄 Tạo kèm Hợp đồng thuê xe', '📄 初回契約を同時作成', '📄 Also create Rental Contract') }}</span>
        </label>

        <div v-if="form.autoContract" class="form-grid mt-3 bg-[#F8FAFC] border border-[var(--nr-border)] rounded-[10px] p-3.5">
          <div class="field">
            <label class="req">{{ bi('Mô hình thuê', '契約形態', 'Rental Model') }}</label>
            <select v-model="form.conModel" class="input" data-testid="sel_init_con_model">
              <option value="fixed">{{ bi('Thuê tháng · Xe riêng cố định', '月極・専属固定', 'Monthly · Dedicated Car') }}</option>
              <option value="spot">{{ bi('Thuê theo chuyến', 'スポット利用', 'Per-Trip Rental') }}</option>
            </select>
          </div>
          <div class="field">
            <label>{{ bi('Định mức Km / ngày', '基本距離上限 (km)', 'Daily Km Limit') }}</label>
            <NoriNumberInput
              v-model="form.conLimit"
              class="input"
              :class="{ invalid: Boolean(err('conLimit')) }"
              data-testid="inp_init_con_limit"
              @input="touch('conLimit')"
              @blur="touch('conLimit')"
            />
            <div v-if="err('conLimit')" class="field-error">{{ err('conLimit') }}</div>
          </div>
          <template v-if="form.conModel !== 'spot'">
            <div class="field">
              <label class="req">{{ bi('Ngày bắt đầu HĐ', '契約開始日', 'Contract Start Date') }}</label>
              <NoriDatePicker
                v-model="form.conStart"
                :invalid="Boolean(err('conStart'))"
                test-id="inp_init_con_start"
                @input="touch('conStart'); touch('conEnd')"
                @blur="touch('conStart')"
              />
              <div v-if="err('conStart')" class="field-error">{{ err('conStart') }}</div>
            </div>
            <div class="field">
              <label class="req">{{ bi('Ngày kết thúc HĐ', '契約終了日', 'Contract End Date') }}</label>
              <NoriDatePicker
                v-model="form.conEnd"
                :invalid="Boolean(err('conEnd'))"
                test-id="inp_init_con_end"
                @input="touch('conEnd')"
                @blur="touch('conEnd')"
              />
              <div v-if="err('conEnd')" class="field-error">{{ err('conEnd') }}</div>
            </div>
            <div class="field">
              <label class="req">{{ bi('Giờ đón cố định', '固定開始時刻', 'Fixed Start Time') }}</label>
              <NoriTimePicker
                v-model="form.conFixedStart"
                :invalid="Boolean(err('conFixedStart'))"
                test-id="inp_init_fixed_start"
                @input="touch('conFixedStart'); touch('conFixedEnd')"
                @blur="touch('conFixedStart')"
              />
              <div v-if="err('conFixedStart')" class="field-error">{{ err('conFixedStart') }}</div>
            </div>
            <div class="field">
              <label class="req">{{ bi('Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time') }}</label>
              <NoriTimePicker
                v-model="form.conFixedEnd"
                :invalid="Boolean(err('conFixedEnd'))"
                test-id="inp_init_fixed_end"
                @input="touch('conFixedEnd')"
                @blur="touch('conFixedEnd')"
              />
              <div v-if="err('conFixedEnd')" class="field-error">{{ err('conFixedEnd') }}</div>
            </div>
            <div class="field full">
              <label class="req">{{ bi('Các ngày chạy cố định trong tuần', '運行曜日（複数選択可）', 'Operating Weekdays (Select Days)') }}</label>
              <div class="flex gap-1.5 flex-wrap p-2 bg-white border border-[var(--nr-border)] rounded-lg" data-testid="grp_init_weekdays">
                <label
                  v-for="wd in WEEKDAYS_META"
                  :key="wd.key"
                  class="inline-flex items-center gap-1 px-2.5 py-1 border border-[#CBD5E1] rounded-full bg-white cursor-pointer text-xs font-bold"
                >
                  <input v-model="form.conWeekdays" type="checkbox" :value="wd.key" class="accent-[var(--nr-primary)]" @change="touch('conWeekdays')">
                  <span>{{ bi(wd.vi, wd.ja, wd.en) }}</span>
                </label>
              </div>
              <div v-if="err('conWeekdays')" class="field-error">{{ err('conWeekdays') }}</div>
            </div>
          </template>
        </div>
      </div>
      </NoriFormLoading>

      <div class="nr-form-actions mt-4">
        <NuxtLink class="btn nr-btn-cancel" data-testid="btn_cancel_profile" :to="backUrl">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button type="button" class="btn btn-primary nr-btn-submit" data-testid="btn_save_profile" :disabled="loadingProfile || savingProfile" @click="saveProfile">
          <Loader2 v-if="savingProfile" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingProfile ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu thông tin Khách hàng', '顧客情報を保存', 'Save Customer Profile') }}</span>
        </button>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Loader2, Save, X } from 'lucide-vue-next'
import type { CustomerType } from '~/types/nori'
import { useNori } from '~/composables/useNori'
import {
  isValidEmailFormat,
  isValidPhoneFormat,
  resolveSafeManagementSecretInputType,
  sanitizeUniqueEmail,
  sanitizeUniquePhone,
  useFormValidation
} from '~/composables/useFormValidation'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import NoriNumberInput from '~/components/nori/NoriNumberInput.vue'
import NoriTimePicker from '~/components/nori/NoriTimePicker.vue'

interface LoadedProfileDto {
  id: string
  type: CustomerType
  code: string
  name: string
  contact_info: string
  phone: string
  email: string
  address: string
  general_note: string
  driver_notes_vi: string
  driver_notes_ja: string
  driver_notes_en: string
  primary_user_id?: string | null
}

const route = useRoute()
const router = useRouter()
const {
  TODAY,
  addMonthsIso,
  WEEKDAYS_META,
  lang,
  bi,
  tri,
  msgText,
  toast,
  isValidPassword,
  generateInitialPassword,
  toastAccountEmailNotice
} = useNori()

const editCode = computed(() => String(route.query.code || '').trim().toUpperCase())
const isEditMode = computed(() => Boolean(editCode.value))
const existingProfile = ref<LoadedProfileDto | null>(null)
const dupCorpCodeMsg = ref('')

const backUrl = computed(() =>
  isEditMode.value ? `/customers/detail?code=${encodeURIComponent(editCode.value)}` : '/customers'
)

const showIndPw = ref(false)
const indPwFocused = ref(false)

const form = reactive({
  type: 'corp' as CustomerType,
  code: '',
  name: '',
  phone: '',
  email: '',
  managerName: '',
  managerDept: 'Phòng Hành chính - Quản lý',
  initialPassword: '',
  contact: '',
  address: '',
  note: '',
  driverNotes: '',
  autoUser: true,
  autoContract: false,
  conModel: 'fixed' as 'fixed' | 'spot',
  conLimit: 100,
  conStart: TODAY,
  conEnd: addMonthsIso(TODAY, 12),
  conFixedStart: '07:30',
  conFixedEnd: '17:30',
  conWeekdays: ['mon', 'tue', 'wed', 'thu', 'fri'] as string[]
})

let codeCheckTimer: ReturnType<typeof setTimeout> | null = null

const loadingProfile = ref(false)

async function loadExistingProfile(): Promise<void> {
  resetValidation()
  dupCorpCodeMsg.value = ''
  form.initialPassword = ''
  if (!editCode.value) return
  loadingProfile.value = true
  try {
    const { status, envelope } = await apiRequest<{ profile: LoadedProfileDto }>(
      `/customers/${encodeURIComponent(editCode.value)}?contracts_per_page=1&accounts_per_page=1`
    )
    if (status === 200 && envelope.ok && envelope.data) {
      const p = envelope.data.profile
      existingProfile.value = p
      form.type = p.type
      form.code = p.code
      form.name = p.name
      form.contact = p.contact_info || ''
      form.phone = p.phone || ''
      form.email = p.email || ''
      form.address = p.address || ''
      form.note = p.general_note || ''
      form.driverNotes = tri(p, 'driver_notes')
    }
  } catch {
    // handled by apiRequest
  } finally {
    dupCorpCodeMsg.value = ''
    form.initialPassword = ''
    loadingProfile.value = false
    await nextTick()
    resetValidation()
  }
}

onMounted(() => {
  void loadExistingProfile()
})

type CusProfField = 'code' | 'name' | 'phone' | 'email' | 'initialPassword' | 'conLimit' | 'conStart' | 'conEnd' | 'conFixedStart' | 'conFixedEnd' | 'conWeekdays'

const { touch, err, setRemoteError, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<CusProfField>(() => {
  const isCorp = form.type === 'corp'
  const isInd = form.type === 'individual'
  const code = form.code.trim().toUpperCase()
  const name = form.name.trim()
  const phone = form.phone.trim()
  const email = form.email.trim()
  const initPw = form.initialPassword
  const autoCon = isInd && !isEditMode.value && form.autoContract && form.conModel !== 'spot'

  return {
    code: isCorp
      ? (!code
          ? msgText('MSG-COM-E02', ['Mã doanh nghiệp', '企業コード', 'Company Code'])
          : dupCorpCodeMsg.value)
      : '',
    name: !name
      ? msgText('MSG-COM-E02', isInd ? ['Họ tên', '氏名', 'Full Name'] : ['Tên doanh nghiệp', '法人名', 'Company Name'])
      : '',
    phone: isInd
      ? (!phone
          ? msgText('MSG-COM-E02', ['Số điện thoại', '電話番号', 'Phone Number'])
          : !isValidPhoneFormat(phone)
            ? msgText('MSG-COM-E04')
            : '')
      : (isCorp && !isEditMode.value && phone && !isValidPhoneFormat(phone)
          ? msgText('MSG-COM-E04')
          : ''),
    email: isInd
      ? (!email
          ? msgText('MSG-COM-E02', ['Email', 'メールアドレス', 'Email'])
          : !isValidEmailFormat(email)
            ? msgText('MSG-COM-E03')
            : '')
      : (isCorp && !isEditMode.value && email && !isValidEmailFormat(email)
          ? msgText('MSG-COM-E03')
          : ''),
    initialPassword: !isEditMode.value && (isCorp || form.autoUser || form.autoContract) && initPw && !isValidPassword(initPw)
      ? msgText('MSG-AUTH-E05')
      : '',
    conLimit: isInd && !isEditMode.value && form.autoContract && (Number(form.conLimit) || 0) <= 0
      ? bi('Định mức Km phải lớn hơn 0.', '距離上限は1以上で入力してください。', 'Daily Km limit must be greater than 0.')
      : '',
    conStart: autoCon && !form.conStart
      ? msgText('MSG-COM-E02', ['Ngày bắt đầu hợp đồng', '契約開始日', 'Contract Start Date'])
      : '',
    conEnd: autoCon
      ? (!form.conEnd
          ? msgText('MSG-COM-E02', ['Ngày kết thúc hợp đồng', '契約終了日', 'Contract End Date'])
          : (form.conStart && form.conEnd < form.conStart
              ? bi('Ngày kết thúc phải lớn hơn hoặc bằng ngày bắt đầu.', '終了日は開始日以降の日付を指定してください。', 'End date must be on or after start date.')
              : ''))
      : '',
    conFixedStart: autoCon && !form.conFixedStart
      ? msgText('MSG-COM-E02', ['Giờ đón cố định', '固定開始時刻', 'Fixed Start Time'])
      : '',
    conFixedEnd: autoCon
      ? (!form.conFixedEnd
          ? msgText('MSG-COM-E02', ['Giờ kết thúc cố định', '固定終了時刻', 'Fixed End Time'])
          : (form.conFixedStart && form.conFixedEnd <= form.conFixedStart
              ? bi('Giờ kết thúc phải lớn hơn giờ bắt đầu.', '終了時刻は開始時刻より後にしてください。', 'End time must be after start time.')
              : ''))
      : '',
    conWeekdays: autoCon && !form.conWeekdays.length
      ? msgText('MSG-COM-E02', ['Ngày chạy trong tuần', '運行曜日', 'Operating Weekdays'])
      : ''
  }
}, {
  isHydrating: () => loadingProfile.value
})

function onCorpCodeInput(): void {
  dupCorpCodeMsg.value = ''
  touch('code')
  if (isEditMode.value) return
  const code = form.code.trim().toUpperCase()
  if (!code) return
  if (codeCheckTimer) clearTimeout(codeCheckTimer)
  codeCheckTimer = setTimeout(async () => {
    try {
      const { status, envelope } = await apiRequest<{ items: Array<{ code: string }> }>(
        `/customers?profile_type=corp&q=${encodeURIComponent(code)}&per_page=10`
      )
      if (status === 200 && envelope.ok && envelope.data) {
        const dup = envelope.data.items.some(x => x.code.toUpperCase() === code)
        dupCorpCodeMsg.value = dup ? msgText('MSG-WEB-E08') : ''
      }
    } catch {
      // ignore
    }
  }, 250)
}

function fillRandomIndPassword(): void {
  form.initialPassword = generateInitialPassword()
  showIndPw.value = true
  touch('initialPassword')
}

function fillSuggestedCorpManager(): void {
  const rawCode = (form.code.trim() || 'corp').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '') || 'corp'
  const compLabel = form.name.trim() || form.code.trim().toUpperCase() || 'Doanh nghiệp'
  if (!form.managerName.trim()) {
    form.managerName = `Quản lý ${compLabel}`
  }
  if (!form.managerDept.trim()) {
    form.managerDept = 'Phòng Hành chính - Quản lý'
  }
  if (!form.email.trim()) {
    form.email = `manager.${rawCode}@corp.nori-car.vn`
    onIndContactInput('email')
  }
  if (!form.initialPassword) {
    fillRandomIndPassword()
  }
}

function onIndContactInput(f: 'phone' | 'email'): void {
  touch(f)
  scheduleRemoteUniqueCheck(
    () => ({
      phone: sanitizeUniquePhone(form.phone),
      email: sanitizeUniqueEmail(form.email),
      exclude_account_id: existingProfile.value?.primary_user_id || null
    }),
    (key, msgId) => {
      if (key === 'phone') return { field: 'phone', text: msgText(msgId) }
      if (key === 'email') return { field: 'email', text: msgText(msgId) }
      return null
    },
    ['phone', 'email']
  )
}

const savingProfile = ref(false)

async function saveProfile(): Promise<void> {
  if (savingProfile.value) return
  if (!validateAll()) return
  savingProfile.value = true
  const type = form.type
  const existing = existingProfile.value
  const code = type === 'corp'
    ? form.code.trim().toUpperCase()
    : (existing ? existing.code : `IND-${String(Date.now()).slice(-5)}`)
  const name = form.name.trim()
  const phone = form.phone.trim()
  const email = form.email.trim()
  const autoUser = type === 'individual' && !isEditMode.value && form.autoUser
  const autoContract = type === 'individual' && !isEditMode.value && form.autoContract
  const contact = type === 'individual' ? `${phone} · ${email}` : form.contact.trim()
  const driverNotes = form.driverNotes.trim()

  try {
    markLocalSyncActivity()
    const path = existing ? `/customers/${encodeURIComponent(existing.id)}` : '/customers'
    const method = existing ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest<{
      customer_profile_id?: string
      created_account_id?: string | null
      created_account_role?: string | null
      created_account_name?: string | null
      created_account_phone?: string | null
      recipient_email?: string | null
      email_delivery_status?: string | null
      id?: string
    }>(path, {
      method,
      body: {
        profile_type: type === 'individual' ? 'INDIVIDUAL' : 'CORP',
        code,
        name,
        contact_info: contact,
        phone: (!isEditMode.value || type === 'individual') ? (phone || undefined) : undefined,
        email: (!isEditMode.value || type === 'individual') ? (email || undefined) : undefined,
        manager_full_name: type === 'corp' && !isEditMode.value ? (form.managerName.trim() || undefined) : undefined,
        manager_dept_vi: type === 'corp' && !isEditMode.value ? (form.managerDept.trim() || undefined) : undefined,
        address: form.address.trim(),
        general_note: form.note.trim(),
        driver_notes_vi: driverNotes,
        driver_notes_ja: driverNotes,
        driver_notes_en: driverNotes,
        create_individual_account: Boolean(autoUser || (type === 'individual' && autoContract)),
        initial_password: !isEditMode.value ? (form.initialPassword.trim() || undefined) : undefined,
        ui_lang: lang.value
      }
    })

    if (status !== 200 || !envelope.ok || !envelope.data) {
      if (envelope.code === 'MSG-WEB-E04') setRemoteError('phone', msgText('MSG-WEB-E04'))
      if (envelope.code === 'MSG-WEB-E06') setRemoteError('email', msgText('MSG-WEB-E06'))
      if (envelope.code === 'MSG-WEB-E08') setRemoteError('code', msgText('MSG-WEB-E08'))
      toast(envelope.message?.[lang.value] || envelope.code || 'MSG-WEB-E08', 'Error')
      return
    }

    const profileId = envelope.data.customer_profile_id || envelope.data.id || existing?.id
    const accountId = envelope.data.created_account_id
    if (!isEditMode.value && accountId) {
      if (type === 'corp') {
        const mgrLabel = envelope.data.created_account_name || form.managerName.trim() || name
        const mgrPhone = envelope.data.created_account_phone || phone
        const mgrEmail = envelope.data.recipient_email || email
        if (email && envelope.data.email_delivery_status) {
          toastAccountEmailNotice(mgrEmail, envelope.data.email_delivery_status)
        } else {
          toast(
            bi(
              `✅ Đã tạo KH Doanh nghiệp kèm TK Quản lý (R03): ${mgrLabel} (${mgrPhone} · ${mgrEmail})`,
              `✅ 法人顧客と管理者(R03)アカウントを作成しました: ${mgrLabel} (${mgrPhone})`,
              `✅ Created Corporate Customer & R03 Manager Account: ${mgrLabel} (${mgrPhone})`
            ),
            'Success'
          )
        }
      } else {
        toastAccountEmailNotice(email, envelope.data.email_delivery_status)
      }
    }

    if (autoContract && profileId) {
      const conRes = await apiRequest('/contracts', {
        method: 'POST',
        body: {
          customer_profile_id: profileId,
          name: `${name} — ${form.conModel === 'fixed' ? 'Thuê tháng cố định' : 'Thuê theo chuyến'}`,
          rental_model: form.conModel.toUpperCase(),
          start_date: form.conModel === 'spot' ? TODAY : form.conStart,
          end_date: form.conModel === 'spot' ? '2027-12-31' : form.conEnd,
          operating_weekdays: form.conModel === 'spot' ? [] : [...form.conWeekdays],
          fixed_start_time: form.conModel === 'spot' ? '07:30' : form.conFixedStart,
          fixed_end_time: form.conModel === 'spot' ? '17:30' : form.conFixedEnd,
          daily_km_limit: Number(form.conLimit) || 100,
          excess_km_rate_vnd: 15000,
          contract_note: '',
          assigned_account_ids: accountId ? [accountId] : []
        }
      })
      if (conRes.status !== 200 || !conRes.envelope.ok) {
        toast(conRes.envelope.message?.[lang.value] || conRes.envelope.code || 'MSG-COM-E01', 'Error')
        return
      }
    }

    await router.push({ path: '/customers/detail', query: { code, saved: '1' } })
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingProfile.value = false
  }
}
</script>
