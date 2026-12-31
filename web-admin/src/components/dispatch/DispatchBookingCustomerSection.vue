<template>
  <section class="nr-disp-sec" data-testid="sec_disp_customer">
    <div class="nr-disp-sec-head">
      <div class="nr-disp-sec-title">
        <span class="nr-disp-sec-step">1</span>
        <span>{{ bi('Khách hàng & Hành khách sử dụng xe', '顧客・乗車情報', 'Customer & Passenger Details') }}</span>
      </div>
      <div
        v-if="form.lockedContract"
        data-testid="lbl_disp_contract_ro"
        class="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-md bg-slate-100 border border-slate-300 text-slate-700 text-[11.5px] font-bold"
      >
        🔒 {{ form.contractRoLabel }}
      </div>
    </div>

    <div class="grid grid-cols-1 gap-3.5" :class="isSelectedCustomerCorp ? 'md:grid-cols-3' : 'md:grid-cols-2'">
      <div class="field">
        <label class="nr-disp-label req">{{ bi('Khách hàng', '顧客', 'Customer') }}</label>
        <NoriMasterSelect
          v-model="form.cusSelect"
          :static-top-options="walkInTopOptions"
          clear-value="WALKIN"
          :disabled="form.lockedContract"
          :fetch-page="fetchDispatchCustomerPage"
          :resolve-selected="resolveDispatchCustomerOption"
          :placeholder="bi('-- Chọn khách hàng --', '-- 顧客を選択 --', '-- Select customer --')"
          :search-placeholder="bi('Tìm mã KH, tên công ty/cá nhân, SĐT...', '顧客コード・社名・氏名・電話で検索...', 'Search code, company/name, phone...')"
          test-id="sel_disp_cus"
          @change="(val, opt) => emit('customerChange', val, opt)"
        />
      </div>

      <div v-if="isSelectedCustomerCorp" class="field">
        <label class="nr-disp-label">{{ bi('Người sử dụng (Tài khoản trực thuộc)', '利用アカウント（任意）', 'Affiliated Account (Optional)') }}</label>
        <NoriMasterSelect
          v-model="form.userId"
          :disabled="form.lockedContract"
          :invalid="Boolean(err('passenger') && passengerConflictMsg && form.userId)"
          :fetch-key="activeDispatchCusProfileId"
          :fetch-page="fetchDispatchMemberPage"
          :resolve-selected="resolveDispatchMemberOption"
          :placeholder="`— ${bi('Chọn người sử dụng', '利用者を選択', 'Select user')} —`"
          :search-placeholder="bi('Tìm mã TK, họ tên, SĐT, phòng ban...', 'アカウントID・氏名・電話・部署で検索...', 'Search account ID, name, phone, dept...')"
          test-id="sel_disp_user"
          @change="(val, opt) => emit('userSelect', val, opt)"
        />
        <div v-if="err('passenger') && passengerConflictMsg && form.userId" class="field-error">{{ passengerConflictMsg }}</div>
      </div>

      <div class="field">
        <label class="nr-disp-label req">{{ bi('Tên hành khách / Đoàn', '乗客名・団体名', 'Passenger / Group Name') }}</label>
        <input
          v-model="form.passenger"
          autocomplete="off"
          class="input"
          :class="{ invalid: Boolean(err('passenger')) }"
          data-testid="inp_disp_passenger"
          :placeholder="bi('VD: Mr. Morita (OMORI)', '例: Mr. Morita (OMORI)', 'e.g. Mr. Morita (OMORI)')"
          maxlength="120"
          @input="emit('subjectChange', 'passenger')"
          @blur="touch('passenger')"
        >
        <div v-if="err('passenger')" class="field-error">{{ err('passenger') }}</div>
      </div>
    </div>

    <div
      v-if="form.cusSelect === 'WALKIN'"
      class="grid grid-cols-1 md:grid-cols-3 gap-3.5 mt-3 pt-3 border-t border-slate-100"
    >
      <div class="field">
        <label class="nr-disp-label req">{{ bi('Số điện thoại khách', '顧客電話番号', 'Guest Phone Number') }}</label>
        <input
          v-model="form.guestPhone"
          autocomplete="off"
          class="input"
          :class="{ invalid: Boolean(err('guestPhone')) }"
          data-testid="inp_disp_guest_phone"
          placeholder="090xxxxxxx"
          maxlength="11"
          @input="emit('subjectChange', 'guestPhone')"
          @blur="touch('guestPhone')"
        >
        <div v-if="err('guestPhone')" class="field-error">{{ err('guestPhone') }}</div>
      </div>
      <div class="field">
        <label class="nr-disp-label">{{ bi('Email nhận xác nhận', '確認メール宛先', 'Confirmation Email') }}</label>
        <input
          v-model="form.guestEmail"
          autocomplete="off"
          class="input"
          :class="{ invalid: Boolean(err('guestEmail')) }"
          type="email"
          data-testid="inp_disp_guest_email"
          placeholder="guest@email.com"
          maxlength="100"
          @input="touch('guestEmail')"
          @blur="touch('guestEmail')"
        >
        <div v-if="err('guestEmail')" class="field-error">{{ err('guestEmail') }}</div>
      </div>
      <div class="field">
        <label class="nr-disp-label">{{ bi('Ngôn ngữ gửi Email xác nhận', '確認メール送信言語', 'Confirmation Email Language') }}</label>
        <select v-model="form.guestLang" class="input" data-testid="sel_disp_guest_lang">
          <option value="vi">🇻🇳 Tiếng Việt (VI)</option>
          <option value="ja">🇯🇵 日本語 (JA)</option>
          <option value="en">🇬🇧 English (EN)</option>
        </select>
      </div>
    </div>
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

defineProps<{
  form: DispatchBookingFormModel
  isSelectedCustomerCorp: boolean
  activeDispatchCusProfileId: string
  passengerConflictMsg: string
  walkInTopOptions: MasterSelectOption[]
  fetchDispatchCustomerPage: (params: MasterSelectFetchParams) => Promise<MasterSelectPageResult>
  resolveDispatchCustomerOption: (val: string) => Promise<MasterSelectOption | null>
  fetchDispatchMemberPage: (params: MasterSelectFetchParams) => Promise<MasterSelectPageResult>
  resolveDispatchMemberOption: (val: string) => Promise<MasterSelectOption | null>
  err: (field: DispValidationField) => string
  touch: (field: DispValidationField) => void
}>()

const emit = defineEmits<{
  customerChange: [val: string, opt: MasterSelectOption | null]
  userSelect: [val: string, opt: MasterSelectOption | null]
  subjectChange: [field: 'passenger' | 'guestPhone']
}>()

const { bi } = useNori()
</script>
