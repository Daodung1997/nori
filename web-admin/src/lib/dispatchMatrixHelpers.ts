import type { NoriLang } from '~/types/nori'
import { getDayOffVisualMeta } from '~/lib/vnHolidays'
import type {
  DispatchPrefillPayload,
  MatrixCell,
  MatrixEntityKind,
  MatrixRowDto,
  MatrixScopeOption,
  MatrixTripCell
} from '~/types/dispatch'

export type BiTextFn = (vi: string, ja: string, en: string) => string

export function resolveMatrixHeaderClass(iso: string, filterDate: string, lang: NoriLang): string {
  if (iso === filterDate) return 'nr-mat-th-focus'
  const m = getDayOffVisualMeta(iso, lang)
  if (m.isHoliday) return 'nr-mat-th-holiday'
  if (m.isSunday) return 'nr-mat-th-sunday'
  return ''
}

export function resolveMatrixScopeHeaderTitle(scope: MatrixScopeOption, bi: BiTextFn): string {
  if (scope === 'mat_veh') return bi('🚘 Lưới 30 ngày · Theo Xe', '🚘 30日表 · 車両別', '🚘 30-Day Grid · By Vehicle')
  if (scope === 'mat_drv') return bi('👤 Lưới 30 ngày · Theo Tài xế', '👤 30日表 · 運転手別', '👤 30-Day Grid · By Driver')
  if (scope === 'mat_cus') return bi('🏢 Lưới 30 ngày · Theo Khách hàng', '🏢 30日表 · 顧客別', '🏢 30-Day Grid · By Customer')
  if (scope === 'mat_acc') return bi('👥 Lưới 30 ngày · Theo Tài khoản Khách hàng (Gom nhóm theo Khách hàng)', '👥 30日表 · 顧客アカウント別（顧客単位グループ）', '👥 30-Day Grid · By Customer Account (Grouped by Customer)')
  return bi('🌐 Lưới 30 ngày · Tất cả (Xe · Tài xế · Khách hàng)', '🌐 30日表 · すべて（車両・運転手・顧客）', '🌐 30-Day Grid · All (Vehicles · Drivers · Customers)')
}

export function resolveMatrixStickyColumnHeader(scope: MatrixScopeOption, bi: BiTextFn): string {
  if (scope === 'mat_veh') return bi('🚘 Xe', '🚘 車両', '🚘 Vehicle')
  if (scope === 'mat_drv') return bi('👤 Tài xế', '👤 運転手', '👤 Driver')
  if (scope === 'mat_cus') return bi('🏢 Khách hàng', '🏢 顧客', '🏢 Customer')
  if (scope === 'mat_acc') return bi('👥 Tài khoản KH (Theo KH)', '👥 顧客アカウント（顧客順）', '👥 Customer Account (Grouped)')
  return bi('🌐 Đối tượng (Xe / TX / KH)', '🌐 対象（車両・運転手・顧客）', '🌐 Entity (Veh / Drv / Cus)')
}

export function isDeletableDispatchedTrip(bk: MatrixTripCell): boolean {
  const st = (bk.status || '').trim().toLowerCase()
  const step = (bk.tripStep || 'waiting').trim().toLowerCase()
  return st !== 'completed' && st !== 'cancelled' && st !== 'rejected' && step !== 'done' && step !== 'onboard'
}

export function rowKindOfMatrixRow(row: MatrixRowDto, fallbackScope: MatrixScopeOption): MatrixEntityKind {
  return row.rowKind || fallbackScope
}

export function rowUidOfMatrixRow(row: MatrixRowDto, fallbackScope: MatrixScopeOption): string {
  return `${rowKindOfMatrixRow(row, fallbackScope)}:${row.id}`
}

export function customerGroupKey(row: MatrixRowDto): string {
  return row.groupKey || row.customerProfileId || row.customer_id || row.customerCode || `ACC:${row.id}`
}

export function isNewCustomerAccountGroup(
  rows: MatrixRowDto[],
  fallbackScope: MatrixScopeOption,
  idx: number,
  row: MatrixRowDto
): boolean {
  if (rowKindOfMatrixRow(row, fallbackScope) !== 'mat_acc') return false
  if (idx === 0) return true
  const prev = rows[idx - 1]
  if (!prev || rowKindOfMatrixRow(prev, fallbackScope) !== 'mat_acc') return true
  return customerGroupKey(prev) !== customerGroupKey(row)
}

export function isLastInCustomerAccountGroup(
  rows: MatrixRowDto[],
  fallbackScope: MatrixScopeOption,
  idx: number,
  row: MatrixRowDto
): boolean {
  if (rowKindOfMatrixRow(row, fallbackScope) !== 'mat_acc') return false
  const next = rows[idx + 1]
  if (!next || rowKindOfMatrixRow(next, fallbackScope) !== 'mat_acc') return true
  return customerGroupKey(next) !== customerGroupKey(row)
}

export function groupRowsOnPage(
  rows: MatrixRowDto[],
  fallbackScope: MatrixScopeOption,
  groupKey: string
): MatrixRowDto[] {
  return rows.filter(r => rowKindOfMatrixRow(r, fallbackScope) === 'mat_acc' && customerGroupKey(r) === groupKey)
}

export function groupDayTripCount(
  rows: MatrixRowDto[],
  fallbackScope: MatrixScopeOption,
  groupKey: string,
  dayIdx: number
): number {
  const seen = new Set<string>()
  for (const r of rows) {
    if (rowKindOfMatrixRow(r, fallbackScope) !== 'mat_acc' || customerGroupKey(r) !== groupKey) continue
    const trips = r.cells[dayIdx]?.trips || []
    for (const bk of trips) {
      seen.add(bk.id || `${r.id}:${bk.bookingNo}`)
    }
  }
  return seen.size
}

export function formatMatrixAccountRoleLabel(role: string | undefined, bi: BiTextFn): string {
  const r = (role || '').toUpperCase()
  if (r === 'R03') return bi('👔 Quản lý', '👔 管理者', '👔 Manager')
  if (r === 'R04') return bi('👤 Nhân viên', '👤 社員', '👤 Staff')
  if (r === 'R05') return bi('👤 Cá nhân', '👤 個人', '👤 Indiv')
  return r || 'KH'
}

export function formatMatrixRowDisplayLabel(row: MatrixRowDto, fallbackScope: MatrixScopeOption): string {
  const kind = rowKindOfMatrixRow(row, fallbackScope)
  if (kind === 'mat_veh') return `🚘 ${row.plate || row.id}`
  if (kind === 'mat_drv') return `👤 ${row.name || row.id}`
  if (kind === 'mat_acc') return `👤 ${row.name || row.id}${row.customerCode ? ` (${row.customerCode})` : ''}`
  return `🏢 ${row.customer_name || row.name || row.id}`
}

export function buildMatrixPrefillForRow(
  row: MatrixRowDto,
  fallbackScope: MatrixScopeOption,
  startDate: string,
  endDate: string
): DispatchPrefillPayload {
  const kind = rowKindOfMatrixRow(row, fallbackScope)
  let startTime = '08:00'
  let endTime = '17:00'

  if (kind === 'mat_drv' && startDate === endDate) {
    const targetCell = row.cells.find(c => c.date === startDate)
    const lvSess = (targetCell?.leave?.session || '').toLowerCase()
    if (lvSess === 'am') {
      startTime = '13:00'
      endTime = '17:30'
    } else if (lvSess === 'pm') {
      startTime = '07:30'
      endTime = '11:30'
    }
  }

  if (kind === 'mat_veh') {
    return {
      startDate,
      endDate,
      startTime,
      endTime,
      vehicleId: row.id,
      driverId: row.pairedDriverId || row.paired_driver_id || ''
    }
  }
  if (kind === 'mat_drv') {
    return {
      startDate,
      endDate,
      startTime,
      endTime,
      driverId: row.id,
      vehicleId: row.defaultVehicleId || row.default_vehicle_id || ''
    }
  }
  if (kind === 'mat_acc') {
    const cpid = row.customerProfileId || row.customer_id || ''
    return {
      startDate,
      endDate,
      startTime,
      endTime,
      cusSelect: cpid ? `PROF:${cpid}` : 'WALKIN',
      userId: row.id,
      passenger: row.name || '',
      guestPhone: row.phone || '',
      vehicleId: row.pairedVehicleId || '',
      driverId: row.pairedDriverId || ''
    }
  }
  return {
    startDate,
    endDate,
    startTime,
    endTime,
    cusSelect: `PROF:${row.id}`,
    passenger: row.customer_name || row.name || '',
    vehicleId: row.pairedVehicleId || '',
    driverId: row.pairedDriverId || ''
  }
}

export function isMatrixDaySelectable(row: MatrixRowDto, fallbackScope: MatrixScopeOption, idx: number): boolean {
  const cell = row.cells[idx]
  if (!cell) return false
  const kind = rowKindOfMatrixRow(row, fallbackScope)
  if (kind === 'mat_veh' && (cell.maint || cell.inspectionExpired)) return false
  if (kind === 'mat_drv' && cell.leave) {
    const sess = (cell.leave.session || 'all').toLowerCase()
    if (sess === 'all') return false
  }
  if ((kind === 'mat_cus' || kind === 'mat_acc') && cell.monthlyOff) return false
  return true
}

export function clampMatrixSelectableIdx(
  row: MatrixRowDto,
  fallbackScope: MatrixScopeOption,
  anchor: number,
  target: number
): number {
  if (target === anchor) return anchor
  const step = target > anchor ? 1 : -1
  let lastValid = anchor
  for (let cur = anchor + step; step > 0 ? cur <= target : cur >= target; cur += step) {
    if (!isMatrixDaySelectable(row, fallbackScope, cur)) break
    lastValid = cur
  }
  return lastValid
}

export function isMatrixSubTrip(bk: MatrixTripCell): boolean {
  return (bk.status || '').toLowerCase() === 'sub_assigned' || Boolean(bk.isSubstituteBu)
}

export function formatMatrixSubShortLabel(bk: MatrixTripCell, bi: BiTextFn): string {
  switch ((bk.substituteKind || '').toUpperCase()) {
    case 'BOTH':
      return bi('🔄 Đổi Xe+TX', '🔄 車+運変更', '🔄 Sub V+D')
    case 'VEHICLE':
      return bi('🔄 Đổi Xe', '🔄 車両変更', '🔄 Sub Veh')
    case 'DRIVER':
      return bi('🔄 Lái thay', '🔄 運転手変更', '🔄 Sub Drv')
    default:
      return '🔄 BU'
  }
}

export interface MatrixTripCustomerSummary {
  accountLabel: string
  roleBadge: string
  distinctPassenger: string
  companyDeptLine: string
  contactLine: string
}

export function formatMatrixTripExpectedTime(bk: MatrixTripCell): string {
  const s = (bk.start || '').trim()
  const e = (bk.end || '').trim()
  if (s && e) return `${s} – ${e}`
  return s || e || ''
}

export function formatMatrixTripRoleShortBadge(role: string | undefined, bi: BiTextFn): string {
  const r = (role || '').trim().toUpperCase()
  if (r === 'R03') return bi('QL', '管理', 'Mgr')
  if (r === 'R04') return bi('NV', '社員', 'Staff')
  if (r === 'R05') return bi('CN', '個人', 'Indiv')
  return r
}

export function resolveMatrixTripCustomerSummary(
  bk: MatrixTripCell,
  bi: BiTextFn
): MatrixTripCustomerSummary {
  const accName = (bk.accountName || '').trim()
  const paxName = (bk.passenger || '').trim()
  const accId = (bk.accountId || '').trim()
  const accLabel = accName || paxName || accId || bi('Chưa rõ KH', '顧客未設定', 'Unknown')
  const roleShort = formatMatrixTripRoleShortBadge(bk.accountRole, bi)
  const roleBadge = roleShort
    || (bk.isWalkIn && !accName ? bi('Khách lẻ', 'ビジター', 'Walk-in') : '')

  const distinctPassenger =
    accName && paxName && accName.toLowerCase() !== paxName.toLowerCase()
      ? paxName
      : ''

  const cCode = (bk.customerCode || '').trim()
  const cName = (bk.customerName || '').trim()
  const dept = (bk.accountDept || '').trim()
  let companyLabel = cCode || cName
  if (
    cCode
    && cName
    && cName.toLowerCase() !== cCode.toLowerCase()
    && cName.toLowerCase() !== accLabel.toLowerCase()
  ) {
    companyLabel = `${cCode} · ${cName}`
  } else if (cName && cName.toLowerCase() === accLabel.toLowerCase() && !cCode) {
    companyLabel = ''
  }
  const companyDeptLine = [companyLabel, dept].filter(Boolean).join(' · ')

  const phone = (bk.accountPhone || '').trim()
  const email = (bk.accountEmail || '').trim()
  const contactLine = phone
    ? `📞 ${phone}`
    : email
      ? `✉️ ${email}`
      : (accId && accName ? `ID: ${accId}` : '')

  return {
    accountLabel: accLabel,
    roleBadge,
    distinctPassenger,
    companyDeptLine,
    contactLine
  }
}

export function buildMatrixTripTooltip(bk: MatrixTripCell, bi: BiTextFn): string {
  const lines: string[] = []
  const timeStr = formatMatrixTripExpectedTime(bk)
  lines.push(`${bk.bookingNo || bk.id}${timeStr ? ` · 🕒 ${timeStr}` : ''}`)
  if (bk.customerCode || bk.customerName) {
    lines.push(`🏢 ${[bk.customerCode, bk.customerName].filter(Boolean).join(' — ')}`)
  }
  if (bk.accountName || bk.accountId) {
    const roleTxt = bk.accountRole ? ` (${bk.accountRole})` : ''
    const deptTxt = bk.accountDept ? ` · ${bk.accountDept}` : ''
    lines.push(`🔑 ${bi('TK khách hàng', '顧客アカウント', 'Customer Account')}: ${bk.accountName || bk.accountId}${roleTxt}${deptTxt}`)
  }
  if (bk.passenger) {
    lines.push(`👤 ${bi('Hành khách', '乗客', 'Passenger')}: ${bk.passenger}`)
  }
  if (bk.accountPhone || bk.accountEmail) {
    lines.push([bk.accountPhone ? `📞 ${bk.accountPhone}` : '', bk.accountEmail ? `✉️ ${bk.accountEmail}` : ''].filter(Boolean).join(' · '))
  }
  if (bk.vehiclePlate || bk.driverName) {
    lines.push(`🚘 ${[bk.vehiclePlate, bk.driverName].filter(Boolean).join(' · ')}`)
  }
  const base = bi('Click để sửa chuyến này', 'クリックして予約を編集', 'Click to edit booking')
  if (isMatrixSubTrip(bk)) {
    const fixedPair = [bk.fixedVehiclePlate, bk.fixedDriverName].filter(Boolean).join(' · ')
    const curPair = [bk.vehiclePlate, bk.driverName].filter(Boolean).join(' · ')
    if (fixedPair) {
      lines.push(bi(
        `🔄 Đã đổi so với HĐ cố định (${fixedPair}${curPair ? ` → ${curPair}` : ''})`,
        `🔄 月極固定（${fixedPair}${curPair ? ` → ${curPair}` : ''}）から変更中`,
        `🔄 Changed from Fixed Contract (${fixedPair}${curPair ? ` → ${curPair}` : ''})`
      ))
    } else {
      lines.push(`🔄 ${bi('Xe/Tài xế thay thế (BU)', '代替配車 (BU)', 'Substitute (BU)')}`)
    }
  }
  lines.push(base)
  return lines.join('\n')
}

export function isMatrixNeedSubTrip(bk: MatrixTripCell): boolean {
  return (bk.status || '').toLowerCase() === 'need_sub'
}

export function resolveMatrixTripChipClass(bk: MatrixTripCell): string {
  const st = (bk.status || '').toLowerCase()
  const step = (bk.tripStep || '').toLowerCase()
  const col = (bk.colorState || '').toLowerCase()
  if (st === 'need_sub') return 'is-need-sub'
  if (st === 'pending_corp' || col === 'yellow') return 'is-yellow'
  if (isMatrixSubTrip(bk)) return 'is-sub'
  if (col === 'keep') return 'is-keep'
  if (step === 'done') return 'is-done'
  return 'is-green'
}

export function resolveMatrixCellClass(params: {
  row: MatrixRowDto
  cell: MatrixCell
  fallbackScope: MatrixScopeOption
  filterDate: string
  todayIso: string
  lang: NoriLang
}): string {
  const { row, cell, fallbackScope, filterDate, todayIso, lang } = params
  const kind = rowKindOfMatrixRow(row, fallbackScope)
  const meta = getDayOffVisualMeta(cell.date, lang)
  const offBorder = meta.isHoliday
    ? ' border-x! border-x-rose-200/90!'
    : meta.isSunday
      ? ' border-x! border-x-red-200/75!'
      : ''
  if (kind === 'mat_veh') {
    if (cell.maint) return `nr-mat-cell-maint${offBorder}`
    if (cell.inspectionExpired && !cell.trips.length) return `nr-mat-cell-insp-exp${offBorder}`
    if ((cell.warmup || ((row.idleDays || 0) >= 5 && cell.date === todayIso)) && !cell.trips.length) {
      return `nr-mat-cell-warmup${offBorder}`
    }
  } else if (kind === 'mat_drv') {
    if (cell.leave && (!cell.trips.length || (cell.leave.session || 'all').toLowerCase() === 'all')) {
      return `nr-mat-cell-leave${offBorder}`
    }
    if (cell.uncheckin_alert) return `bg-rose-50! ring-2 ring-inset ring-rose-500${offBorder}`
  }
  if (!cell.trips.length) {
    if (cell.monthlyOff) return `nr-mat-cell-moff${offBorder}`
    if (meta.isHoliday) return 'nr-mat-cell-holiday'
    if (meta.isSunday) return 'nr-mat-cell-sunday'
    if (cell.date === filterDate) return 'nr-mat-cell-focus'
    return ''
  }
  if (cell.trips.some(x => (x.status || '').toLowerCase() === 'need_sub')) {
    return `nr-mat-cell-need-sub${offBorder}`
  }
  if (cell.trips.some(x => x.colorState === 'yellow' || x.status === 'pending_corp')) {
    return `nr-mat-cell-yellow${offBorder}`
  }
  if (cell.trips.some(isMatrixSubTrip)) {
    return `nr-mat-cell-sub${offBorder}`
  }
  if (cell.monthlyOff) {
    return `nr-mat-cell-moff${offBorder}`
  }
  if (kind === 'mat_drv' && cell.leave) {
    return `nr-mat-cell-leave${offBorder}`
  }
  if (cell.trips.some(x => x.colorState === 'keep')) return `nr-mat-cell-keep${offBorder}`
  return `nr-mat-cell-green${offBorder}`
}
