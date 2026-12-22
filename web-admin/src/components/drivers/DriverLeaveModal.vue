<template>
  <div
    v-if="open"
    class="nr-modal-backdrop"
    data-testid="dlg_leave_schedule"
    @click.self="!savingLeave && emit('close')"
  >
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
        <button type="button" class="nr-modal-close" aria-label="Close" :disabled="savingLeave" @click="emit('close')">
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
                  <NoriDatePicker
                    v-model="leaveForm.from"
                    :invalid="Boolean(lvErr('from'))"
                    test-id="inp_leave_from"
                    :disabled="savingLeave"
                    @input="lvTouch('from'); lvTouch('to')"
                    @blur="lvTouch('from')"
                  />
                  <div v-if="lvErr('from')" class="field-error">{{ lvErr('from') }}</div>
                </div>
                <div class="field">
                  <label class="req">{{ bi('Đến ngày', '終了日', 'To Date') }}</label>
                  <NoriDatePicker
                    v-model="leaveForm.to"
                    :invalid="Boolean(lvErr('to'))"
                    test-id="inp_leave_to"
                    :disabled="savingLeave"
                    @input="lvTouch('to')"
                    @blur="lvTouch('to')"
                  />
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
              <div class="flex items-center justify-between gap-2 flex-wrap mb-2">
                <div class="font-bold text-[13.5px]">
                  {{ bi('Các kỳ nghỉ phép đã đăng ký:', '登録済み休暇スケジュール一覧：', 'Registered Leave Periods:') }}
                </div>
                <div v-if="sortedActiveLeaves.length" class="flex items-center gap-2">
                  <label class="inline-flex items-center gap-1.5 text-[12px] font-bold text-slate-700 cursor-pointer">
                    <input
                      type="checkbox"
                      class="nr-row-chk"
                      data-testid="chk_select_all_modal_leaves"
                      :checked="leaveBulk.allOnPageSelected.value"
                      :indeterminate.prop="leaveBulk.someOnPageSelected.value"
                      @change="leaveBulk.toggleAllOnPage"
                    >
                    <span>{{ bi('Chọn tất cả', 'すべて選択', 'Select All') }}</span>
                  </label>
                  <button
                    v-if="leaveBulk.selectedCount.value > 0"
                    type="button"
                    data-testid="btn_batch_delete_modal_leaves"
                    class="btn btn-sm btn-danger"
                    :disabled="savingLeave"
                    @click="batchDeleteLeaves"
                  >
                    <Trash2 class="w-3.5 h-3.5 shrink-0" />
                    <span>{{ bi(`Xóa đã chọn (${leaveBulk.selectedCount.value})`, `選択した${leaveBulk.selectedCount.value}件を削除`, `Delete (${leaveBulk.selectedCount.value})`) }}</span>
                  </button>
                </div>
              </div>
              <div v-if="!sortedActiveLeaves.length" class="muted p-4 text-center border border-dashed border-[var(--nr-border)] rounded-lg">
                {{ bi('Chưa có lịch nghỉ phép nào được đăng ký.', '登録された休暇スケジュールはありません。', 'No leave periods registered yet.') }}
              </div>
              <div v-else class="flex flex-col gap-2" data-testid="lst_leave_periods">
                <div
                  v-for="lv in sortedActiveLeaves"
                  :key="lv.id"
                  class="flex items-center justify-between gap-3 px-3.5 py-2.5 border border-[var(--nr-border)] rounded-lg"
                  :class="leaveBulk.isSelected(lv.id)
                    ? 'bg-blue-50/90 border-blue-300'
                    : (TODAY >= lv.from && TODAY <= (lv.to || lv.from) ? 'bg-[#FFF7ED]' : 'bg-white')"
                >
                  <input
                    type="checkbox"
                    class="nr-row-chk shrink-0"
                    :data-testid="`chk_modal_leave_${lv.id}`"
                    :checked="leaveBulk.isSelected(lv.id)"
                    @change="leaveBulk.toggleOne(lv.id)"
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
                      <span class="badge">{{ lv.days_count || countLeaveDays(lv.from, lv.to) }} {{ bi('ngày', '日間', 'day(s)') }} · {{ leaveSessionLabel(lv.session) }}</span>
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
        <button type="button" class="btn nr-btn-cancel" data-testid="btn_leave_close" :disabled="savingLeave" @click="emit('close')">
          <X class="w-4 h-4 shrink-0" />
          <span>{{ bi('Đóng cửa sổ', '閉じる', 'Close') }}</span>
        </button>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { CalendarDays, Loader2, Plus, Trash2, X } from 'lucide-vue-next'
import NoriDatePicker from '~/components/nori/NoriDatePicker.vue'
import NoriFormLoading from '~/components/nori/NoriFormLoading.vue'
import { useBulkSelection } from '~/composables/useBulkSelection'
import { useFormValidation } from '~/composables/useFormValidation'
import { useNori } from '~/composables/useNori'
import { confirmNori } from '~/composables/useNoriConfirm'
import { apiRequest, markLocalSyncActivity } from '~/lib/noriApi'
import { countLeaveDays, type BranchRow, type DriverRowDto } from '~/types/drivers'
import type { LeaveSession, LeaveType } from '~/types/nori'

const props = defineProps<{
  open: boolean
  driverId: string | null
  cachedDriver: DriverRowDto | null
  branchList: BranchRow[]
}>()

const emit = defineEmits<{
  'close': []
  'changed': []
}>()

const {
  TODAY,
  addDaysIso,
  bi,
  msgText,
  toast,
  branchName,
  leaveTypeLabel,
  leaveSessionLabel
} = useNori()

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

const leaveBulk = useBulkSelection(sortedActiveLeaves, lv => lv.id)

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

async function initLeaveModal(id: string): Promise<void> {
  resetLeaveValidation()
  leaveBulk.clearSelection()
  activeLeaveDriver.value = props.cachedDriver
  leaveForm.from = addDaysIso(TODAY, 1)
  leaveForm.to = addDaysIso(TODAY, 3)
  leaveForm.session = 'all'
  leaveForm.type = 'annual'
  leaveForm.note = ''
  leaveModalLoading.value = true
  try {
    await fetchDriverDetailForLeave(id)
    if (!activeLeaveDriver.value) {
      emit('close')
    }
  } finally {
    leaveModalLoading.value = false
  }
}

watch(
  () => [props.open, props.driverId] as const,
  ([isOpen, id]) => {
    if (isOpen && id) {
      void initLeaveModal(id)
    }
  },
  { immediate: true }
)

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
    emit('changed')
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
  const lv = sortedActiveLeaves.value.find(x => x.id === lvId)
  const ok = await confirmNori({
    tone: 'danger',
    title: bi('Xác nhận xóa kỳ nghỉ phép?', '休暇期間を削除しますか？', 'Delete leave period?'),
    description: msgText('MSG-COM-C01'),
    items: [lv ? `${d.name} · ${lv.from} → ${lv.to}` : lvId]
  })
  if (!ok) return
  savingLeave.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(
      `/drivers/${encodeURIComponent(d.id)}/leaves/${encodeURIComponent(lvId)}`,
      { method: 'DELETE' }
    )
    if (status === 200 && envelope.ok) {
      leaveBulk.removeIds([lvId])
      await fetchDriverDetailForLeave(d.id)
      emit('changed')
      toast('MSG-WEB-S07', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingLeave.value = false
  }
}

async function batchDeleteLeaves(): Promise<void> {
  const ids = [...leaveBulk.selectedIds.value]
  if (!ids.length || savingLeave.value) return
  const d = activeLeaveDriver.value
  if (!d) return
  const labels = ids.map((id) => {
    const lv = sortedActiveLeaves.value.find(x => x.id === id)
    return lv ? `${d.name} · ${lv.from} → ${lv.to}` : id
  })
  const ok = await confirmNori({
    tone: 'danger',
    title: bi(
      `Xác nhận xóa ${ids.length} kỳ nghỉ phép đã chọn?`,
      `選択した ${ids.length} 件の休暇期間を削除しますか？`,
      `Delete ${ids.length} selected leave periods?`
    ),
    description: msgText('MSG-COM-C01'),
    items: labels
  })
  if (!ok) return
  savingLeave.value = true
  try {
    markLocalSyncActivity()
    const { status, envelope } = await apiRequest(
      `/drivers/${encodeURIComponent(d.id)}/leaves/batch-delete`,
      {
        method: 'POST',
        body: { ids }
      }
    )
    if (status === 200 && envelope.ok) {
      leaveBulk.clearSelection()
      await fetchDriverDetailForLeave(d.id)
      emit('changed')
      toast('MSG-WEB-S07', 'Success')
    }
  } catch {
    toast('MSG-COM-E01', 'Error')
  } finally {
    savingLeave.value = false
  }
}
</script>
