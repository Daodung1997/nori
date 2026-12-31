<template>
  <main class="nr-page max-w-[1260px] !py-3.5 !pb-8" data-testid="dlg_branch_form">
    <!-- Sticky Top Workspace Bar (Synced with /contracts/form & /customers/form) -->
    <div class="sticky top-[54px] z-30 mb-3.5 rounded-xl border border-[var(--nr-border)] bg-white/95 backdrop-blur px-4 py-2.5 shadow-xs flex flex-wrap items-center justify-between gap-3">
      <div class="flex flex-wrap items-center gap-2.5 min-w-0">
        <h1 class="text-[18px] font-extrabold text-slate-900 leading-tight" data-testid="lbl_branch_form_title">
          {{ curBrId
            ? bi(`✏️ Chỉnh sửa Chi nhánh: ${form.code || curBrId}`, `✏️ 拠点の編集: ${form.code || curBrId}`, `✏️ Edit Branch: ${form.code || curBrId}`)
            : bi('＋ Thêm Chi nhánh mới', '＋ 新規拠点の登録', '+ Add New Branch')
          }}
        </h1>
        <div class="hidden md:flex flex-wrap items-center gap-1.5 text-[11.5px]">
          <span v-if="form.code" class="inline-flex items-center gap-1 rounded-full border border-blue-200 bg-blue-50 px-2.5 py-0.5 font-bold text-blue-800">
            🗺️ {{ form.code.trim().toUpperCase() }}
          </span>
          <span
            class="inline-flex items-center gap-1 rounded-full border px-2.5 py-0.5 font-bold"
            :class="form.status === 'active' ? 'border-emerald-200 bg-emerald-50 text-emerald-800' : 'border-amber-200 bg-amber-50 text-amber-800'"
          >
            {{ form.status === 'active' ? bi('🟢 Đang hoạt động', '🟢 稼働中', '🟢 Active') : bi('⏸️ Tạm ngưng', '⏸️ 停止中', '⏸️ Inactive') }}
          </span>
        </div>
      </div>

      <div class="flex items-center gap-2 shrink-0 ml-auto">
        <NuxtLink class="btn !h-9 !px-3.5" data-testid="lnk_back_branches" :to="backUrl">
          <ArrowLeft class="w-4 h-4 shrink-0" />
          <span>{{ bi('Quay lại', '戻る', 'Back') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary !h-9 !px-5 font-bold shadow-xs"
          data-testid="btn_br_save_top"
          :disabled="loadingBr || savingBr"
          @click="saveBr"
        >
          <Loader2 v-if="savingBr" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingBr ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu chi nhánh', '拠点を保存', 'Save Branch') }}</span>
        </button>
      </div>
    </div>

    <NoriFormLoading :loading="loadingBr" :submitting="savingBr" :rows="5">
      <div class="grid grid-cols-1 xl:grid-cols-12 gap-4 items-start [&_.input]:!h-[38px]">
        <!-- LEFT PANEL: Branch Identity & Trilingual Naming -->
        <section class="card nr-form-card p-4 space-y-3.5 xl:col-span-6">
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14.5px] text-[#1E3A8A]">
              🗺️ {{ bi(
                '1. Thông tin Định danh & Tên Chi nhánh Đa ngôn ngữ',
                '1. 拠点コード・ステータス・多言語拠点名',
                '1. Branch Code, Status & Trilingual Names'
              ) }}
            </div>
            <span v-if="curBrId" class="badge info text-[11px]">ID: {{ curBrId }}</span>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-3.5 gap-y-3">
            <div class="field">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Mã chi nhánh', '拠点コード', 'Branch Code') }}</label>
              <input
                v-model="form.code"
                autocomplete="off"
                class="input"
                :class="{ invalid: Boolean(err('code')) }"
                data-testid="inp_br_code"
                :disabled="Boolean(curBrId) || savingBr"
                placeholder="DN / HCM / BN"
                maxlength="15"
                @input="onBranchCodeInput"
                @blur="touch('code')"
              >
              <div v-if="err('code')" class="field-error">{{ err('code') }}</div>
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Trạng thái', 'ステータス', 'Status') }}</label>
              <select v-model="form.status" class="input" data-testid="sel_br_form_status" :disabled="savingBr">
                <option value="active">{{ bi('Đang hoạt động', '稼働中', 'Active') }}</option>
                <option value="inactive">{{ bi('Tạm ngưng', '停止中', 'Inactive') }}</option>
              </select>
            </div>

            <div class="field sm:col-span-2">
              <label class="req !h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Tên chi nhánh (VI)', '拠点名（越）', 'Branch Name (VI)') }}</label>
              <input
                v-model="form.name_vi"
                class="input"
                :class="{ invalid: Boolean(err('name_vi')) }"
                data-testid="inp_br_name_vi"
                :disabled="savingBr"
                placeholder="Chi nhánh Đà Nẵng"
                maxlength="100"
                @input="touch('name_vi')"
                @blur="touch('name_vi')"
              >
              <div v-if="err('name_vi')" class="field-error">{{ err('name_vi') }}</div>
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Tên chi nhánh (JA)', '拠点名（日）', 'Branch Name (JA)') }}</label>
              <input
                v-model="form.name_ja"
                class="input"
                data-testid="inp_br_name_ja"
                :disabled="savingBr"
                placeholder="ダナン拠点"
                maxlength="100"
              >
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Tên chi nhánh (EN)', '拠点名（英）', 'Branch Name (EN)') }}</label>
              <input
                v-model="form.name_en"
                class="input"
                data-testid="inp_br_name_en"
                :disabled="savingBr"
                placeholder="Da Nang Branch"
                maxlength="100"
              >
            </div>
          </div>
        </section>

        <!-- RIGHT PANEL: Operating Region, Manager & Depot Address -->
        <section class="card nr-form-card p-4 space-y-3.5 xl:col-span-6">
          <div class="flex flex-wrap items-center justify-between gap-2 border-b border-[var(--nr-border)] pb-2">
            <div class="font-extrabold text-[14.5px] text-[#1E3A8A]">
              🏢 {{ bi(
                '2. Khu vực Điều hành, Người phụ trách & Bãi xe',
                '2. 担当エリア・責任者連絡先・車庫所在地',
                '2. Operating Region, Branch Manager & Depot Address'
              ) }}
            </div>
          </div>

          <div class="grid grid-cols-1 sm:grid-cols-2 gap-x-3.5 gap-y-3">
            <div class="field sm:col-span-2">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Khu vực hoạt động', '担当エリア', 'Operating Region') }}</label>
              <input
                v-model="form.region"
                class="input"
                data-testid="inp_br_region"
                :disabled="savingBr"
                placeholder="Đà Nẵng & Miền Trung"
                maxlength="100"
              >
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Người phụ trách', '拠点責任者', 'Branch Manager') }}</label>
              <input
                v-model="form.manager"
                class="input"
                data-testid="inp_br_manager"
                :disabled="savingBr"
                placeholder="Nguyễn Văn A"
                maxlength="100"
              >
            </div>

            <div class="field">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Số điện thoại', '電話番号', 'Phone') }}</label>
              <input
                v-model="form.phone"
                autocomplete="off"
                class="input"
                :class="{ invalid: Boolean(err('phone')) }"
                data-testid="inp_br_phone"
                :disabled="savingBr"
                placeholder="0236-3888-9999"
                maxlength="20"
                @input="touch('phone')"
                @blur="touch('phone')"
              >
              <div v-if="err('phone')" class="field-error">{{ err('phone') }}</div>
            </div>

            <div class="field sm:col-span-2">
              <label class="!h-[22px] !min-h-[22px] flex items-center truncate">{{ bi('Địa chỉ văn phòng / bãi xe', '所在地・車庫住所', 'Office / Depot Address') }}</label>
              <input
                v-model="form.address"
                class="input"
                data-testid="inp_br_address"
                :disabled="savingBr"
                placeholder="Hải Châu, Đà Nẵng"
                maxlength="255"
              >
            </div>
          </div>
        </section>
      </div>

      <div class="nr-form-actions mt-4">
        <NuxtLink class="btn nr-btn-cancel" data-testid="btn_br_cancel" :to="backUrl">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Hủy bỏ', 'キャンセル', 'Cancel') }}</span>
        </NuxtLink>
        <button
          type="button"
          class="btn btn-primary nr-btn-submit"
          data-testid="btn_br_save"
          :disabled="loadingBr || savingBr"
          @click="saveBr"
        >
          <Loader2 v-if="savingBr" class="w-4 h-4 animate-spin shrink-0" />
          <Save v-else class="w-4 h-4 shrink-0" />
          <span>{{ savingBr ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu chi nhánh', '拠点を保存', 'Save Branch') }}</span>
        </button>
      </div>
    </NoriFormLoading>
  </main>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ArrowLeft, Loader2, Save, X } from 'lucide-vue-next'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import { normalizeCleanPhone, useFormValidation } from '~/composables/useFormValidation'
import { useNori } from '~/composables/useNori'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'

interface BranchDetailDto {
  id: string
  code: string
  name_vi: string
  name_ja: string
  name_en: string
  region_vi: string
  region_ja: string
  region_en: string
  address: string
  manager: string
  phone: string
  status: 'active' | 'inactive'
}

const route = useRoute()
const router = useRouter()
const { bi, tri, msgText, toast } = useNori()

const curBrId = computed(() => {
  const raw = String(route.query?.id || '').trim()
  return raw || null
})

const backUrl = computed(() => {
  const rawFrom = String(route.query?.from || '').trim()
  if (rawFrom.startsWith('/') && !rawFrom.startsWith('//')) return rawFrom
  return '/branches'
})

const loadingBr = ref(false)
const savingBr = ref(false)

const form = reactive({
  code: '',
  status: 'active' as 'active' | 'inactive',
  name_vi: '',
  name_ja: '',
  name_en: '',
  region: '',
  manager: '',
  phone: '',
  address: ''
})

const { touch, err, resetValidation, validateAll, scheduleRemoteUniqueCheck } = useFormValidation<'code' | 'name_vi' | 'phone'>(() => {
  const code = form.code.trim().toUpperCase().replace(/\s+/g, '_')
  const nameVi = form.name_vi.trim()
  const cleanPhone = normalizeCleanPhone(form.phone)
  return {
    code: !code
      ? msgText('MSG-COM-E02', ['Mã chi nhánh', '拠点コード', 'Branch Code'])
      : '',
    name_vi: !nameVi
      ? msgText('MSG-COM-E02', ['Tên chi nhánh tiếng Việt', '拠点名（ベトナム語）', 'Branch Name (VI)'])
      : '',
    phone: cleanPhone && !/^\d{8,12}$/.test(cleanPhone)
      ? msgText('MSG-COM-E04')
      : ''
  }
}, {
  isHydrating: () => loadingBr.value
})

function onBranchCodeInput(): void {
  touch('code')
  const normalizedCode = form.code.trim().toUpperCase().replace(/\s+/g, '_')
  scheduleRemoteUniqueCheck(
    () => ({ branch_code: normalizedCode || undefined, exclude_branch_id: curBrId.value }),
    key => key === 'branch_code'
      ? { field: 'code', text: bi('Mã chi nhánh đã tồn tại trên CSDL.', 'この拠点コードは既に登録されています。', 'Branch code already exists in database.') }
      : null,
    ['code']
  )
}

async function initBranchForm(): Promise<void> {
  resetValidation()
  const id = curBrId.value
  if (!id) return
  loadingBr.value = true
  try {
    const { status, envelope } = await apiRequest<BranchDetailDto>(`/branches/${encodeURIComponent(id)}`)
    if (status !== 200 || !envelope.ok || !envelope.data) {
      toast('MSG-COM-E01', 'Error')
      await router.push(backUrl.value)
      return
    }
    const b = envelope.data
    form.code = b.code
    form.status = b.status === 'inactive' ? 'inactive' : 'active'
    form.name_vi = b.name_vi || ''
    form.name_ja = b.name_ja || ''
    form.name_en = b.name_en || ''
    form.region = tri(b, 'region') || ''
    form.manager = b.manager || ''
    form.phone = b.phone || ''
    form.address = b.address || ''
  } finally {
    loadingBr.value = false
    await nextTick()
    resetValidation()
  }
}

onMounted(() => {
  void initBranchForm()
})

async function saveBr(): Promise<void> {
  if (savingBr.value || loadingBr.value) return
  if (!validateAll()) return
  const code = form.code.trim().toUpperCase().replace(/\s+/g, '_')
  const nameVi = form.name_vi.trim()
  const region = form.region.trim()
  savingBr.value = true
  try {
    markLocalSyncActivity()
    const path = curBrId.value ? `/branches/${encodeURIComponent(curBrId.value)}` : '/branches'
    const method = curBrId.value ? 'PUT' : 'POST'
    const { status, envelope } = await apiRequest(path, {
      method,
      body: {
        code,
        name_vi: nameVi,
        name_ja: form.name_ja.trim() || nameVi,
        name_en: form.name_en.trim() || nameVi,
        region_vi: region,
        manager_name: form.manager.trim(),
        phone: form.phone.trim(),
        address: form.address.trim(),
        status: form.status === 'inactive' ? 'INACTIVE' : 'ACTIVE'
      }
    })
    if (status !== 200 || !envelope.ok) {
      toast(
        envelope.message
          ? bi(envelope.message.vi, envelope.message.ja, envelope.message.en)
          : (envelope.code || 'MSG-COM-E01'),
        'Error'
      )
      return
    }
    toast('MSG-WEB-S11', 'Success')
    await router.push(backUrl.value)
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingBr.value = false
  }
}
</script>
