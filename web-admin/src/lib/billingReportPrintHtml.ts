import {
  buildXlsxWorkbookBytes,
  type XlsxCellInput
} from '~/lib/xlsxWorkbookBuilder'
import {
  BILLING_CHECKLIST_16_PAIRS,
  type ContractBillingTermsDto,
  type DailyActivityRowDto
} from '~/types/billingReports'

/**
 * Generates a dedicated `.xlsx` file for a single day's
 * `DAILY WORKING REPORT / BÁO CÁO CÔNG VIỆC HÀNG NGÀY` (`IMG_20261228_110042.jpg`),
 * including multi-leg odometer entries, fuel record, and the 16-point vehicle checklist.
 */
export function buildDailyWorkingReportXlsxBytes(
  terms: ContractBillingTermsDto,
  day: DailyActivityRowDto
): Uint8Array {
  const cells: XlsxCellInput[] = [
    { row: 1, col: 1, value: terms.vendor_company_en, style: 'bold' },
    { row: 1, col: 9, value: 'DAILY WORKING REPORT / BÁO CÁO CÔNG VIỆC HÀNG NGÀY', style: 'title' },
    { row: 3, col: 1, value: `Date (Ngày): ${day.date_dmy}`, style: 'bold' },
    { row: 3, col: 4, value: `Contract No. (Số HĐ): ${terms.cca_no || terms.contract_id}`, style: 'bold' },
    { row: 3, col: 8, value: `Driver's name (Họ tên lái xe): ${day.driver_name || terms.driver_name}`, style: 'bold' },
    { row: 4, col: 1, value: `Company's name (Tên công ty): ${terms.customer_name}`, style: 'bold' },
    { row: 4, col: 4, value: `Type of car (Loại xe): ${terms.vehicle_model}` },
    { row: 4, col: 8, value: `Registered number (Biển đăng ký): ${terms.plate_no}`, style: 'bold' },

    // Trip-by-trip table header (with 3 per-leg fee columns: Parking/Toll, ACV Airport, VETC ex-VAT)
    { row: 6, col: 1, value: 'Chặng\n#', style: 'tableHeader' },
    { row: 6, col: 2, value: 'Nơi đi - From (Từ)', style: 'tableHeader' },
    { row: 6, col: 3, value: 'Nơi đến - To (Đến)', style: 'tableHeader' },
    { row: 6, col: 4, value: 'Giờ Từ\nFrom', style: 'tableHeader' },
    { row: 6, col: 5, value: 'Giờ Đến\nTo', style: 'tableHeader' },
    { row: 6, col: 6, value: 'Chỉ số KM Bắt đầu\nStart KM', style: 'tableHeader' },
    { row: 6, col: 7, value: 'Chỉ số KM Kết thúc\nEnd KM', style: 'tableHeader' },
    { row: 6, col: 8, value: 'Cự ly\nTotal Km', style: 'tableHeader' },
    { row: 6, col: 9, value: 'Đỗ xe, Cầu phà\nParking & Toll', style: 'tableHeader' },
    { row: 6, col: 10, value: 'Vé sân bay ACV\nACV Airport', style: 'tableHeader' },
    { row: 6, col: 11, value: 'Vé VETC (trước thuế)\nVETC Ex-VAT', style: 'tableHeader' },
    { row: 6, col: 12, value: 'Ghi chú\nNote', style: 'tableHeader' },
    { row: 6, col: 13, value: 'Chữ ký KH\nSignature', style: 'tableHeader' }
  ]

  const effectiveLegs = day.legs.length
    ? day.legs.map((l, idx) => ({
        ...l,
        parking_toll_fee_vnd:
          (l.parking_toll_fee_vnd || 0)
          || (idx === 0 && day.legs.every(x => !x.parking_toll_fee_vnd) ? day.parking_bridge_fee_vnd : 0),
        acv_airport_fee_vnd:
          (l.acv_airport_fee_vnd || 0)
          || (idx === 0 && day.legs.every(x => !x.acv_airport_fee_vnd) ? day.acv_airport_fee_vnd : 0),
        vetc_ex_vat_vnd:
          (l.vetc_ex_vat_vnd || 0)
          || (idx === 0 && day.legs.every(x => !x.vetc_ex_vat_vnd) ? day.vetc_ex_vat_vnd : 0)
      }))
    : [
        {
          leg_seq: 1,
          from_place: 'Theo lịch trình ngày',
          to_place: terms.schedule_label,
          start_time: day.work_start_time,
          end_time: day.work_end_time,
          odo_start_km: day.odo_start_km,
          odo_end_km: day.odo_end_km,
          distance_km: day.distance_km,
          parking_toll_fee_vnd: day.parking_bridge_fee_vnd,
          acv_airport_fee_vnd: day.acv_airport_fee_vnd,
          vetc_ex_vat_vnd: day.vetc_ex_vat_vnd,
          passenger_signature: day.passenger_signed_name,
          note: day.note
        }
      ]

  effectiveLegs.forEach((leg, idx) => {
    const r = 7 + idx
    cells.push(
      { row: r, col: 1, value: idx + 1, style: 'borderCenter' },
      { row: r, col: 2, value: leg.from_place, style: 'borderText' },
      { row: r, col: 3, value: leg.to_place, style: 'borderText' },
      { row: r, col: 4, value: leg.start_time, style: 'borderCenter' },
      { row: r, col: 5, value: leg.end_time, style: 'borderCenter' },
      { row: r, col: 6, value: leg.odo_start_km, style: 'borderCurrency' },
      { row: r, col: 7, value: leg.odo_end_km, style: 'borderCurrency' },
      { row: r, col: 8, formula: `G${r}-F${r}`, value: leg.distance_km, style: 'borderCurrencyBold' },
      { row: r, col: 9, value: leg.parking_toll_fee_vnd || 0, style: 'borderCurrency' },
      { row: r, col: 10, value: leg.acv_airport_fee_vnd || 0, style: 'borderCurrency' },
      { row: r, col: 11, value: leg.vetc_ex_vat_vnd || 0, style: 'borderCurrency' },
      { row: r, col: 12, value: leg.note, style: 'borderText' },
      { row: r, col: 13, value: leg.passenger_signature || day.passenger_signed_name, style: 'borderCenter' }
    )
  })

  const sumR = 7 + effectiveLegs.length
  cells.push(
    { row: sumR, col: 2, value: 'TỔNG CỘNG CA / DAILY SUMMARY', style: 'borderBold' },
    { row: sumR, col: 4, value: day.work_start_time, style: 'borderCenter' },
    { row: sumR, col: 5, value: day.work_end_time, style: 'borderCenter' },
    { row: sumR, col: 6, value: day.odo_start_km, style: 'borderCurrencyBold' },
    { row: sumR, col: 7, value: day.odo_end_km, style: 'borderCurrencyBold' },
    {
      row: sumR,
      col: 8,
      formula: `SUM(H7:H${sumR - 1})`,
      value: day.distance_km,
      style: 'totalHighlight'
    },
    {
      row: sumR,
      col: 9,
      formula: `SUM(I7:I${sumR - 1})`,
      value: day.parking_bridge_fee_vnd,
      style: 'totalHighlight'
    },
    {
      row: sumR,
      col: 10,
      formula: `SUM(J7:J${sumR - 1})`,
      value: day.acv_airport_fee_vnd,
      style: 'totalHighlight'
    },
    {
      row: sumR,
      col: 11,
      formula: `SUM(K7:K${sumR - 1})`,
      value: day.vetc_ex_vat_vnd,
      style: 'totalHighlight'
    }
  )

  const chkHeaderRow = sumR + 2
  cells.push(
    { row: chkHeaderRow, col: 1, value: 'KIỂM TRA XE HÀNG NGÀY (16 HẠNG MỤC) / DAILY VEHICLE INSPECTION', style: 'tableHeader' },
    { row: chkHeaderRow, col: 7, value: 'THÔNG TIN NỘI BỘ & NHIÊN LIỆU / FUEL & INTERNAL INFO', style: 'tableHeader' }
  )

  BILLING_CHECKLIST_16_PAIRS.forEach(([leftItem, rightItem], idx) => {
    const r = chkHeaderRow + 1 + idx
    const lOk = day.checklist[leftItem.key] !== false
    const rOk = day.checklist[rightItem.key] !== false
    cells.push(
      { row: r, col: 1, value: lOk ? '☑' : '☐', style: lOk ? 'borderCenter' : 'warnCenter' },
      { row: r, col: 2, value: leftItem.vi, style: 'borderText' },
      { row: r, col: 4, value: rOk ? '☑' : '☐', style: rOk ? 'borderCenter' : 'warnCenter' },
      { row: r, col: 5, value: rightItem.vi, style: 'borderText' }
    )
  })

  cells.push(
    { row: chkHeaderRow + 1, col: 7, value: 'Hình thức thanh toán', style: 'borderText' },
    { row: chkHeaderRow + 1, col: 9, value: day.rental_pay_mode, style: 'borderBold' },
    { row: chkHeaderRow + 2, col: 7, value: 'Giờ làm thêm (Overtime)', style: 'borderText' },
    { row: chkHeaderRow + 2, col: 9, value: `${day.overtime_hms} (${day.overtime_hours_decimal} h)`, style: 'borderBold' },
    { row: chkHeaderRow + 3, col: 7, value: 'Tổng Đỗ xe & Sân bay ACV (VND)', style: 'borderText' },
    { row: chkHeaderRow + 3, col: 9, formula: `I${sumR}+J${sumR}`, value: day.parking_bridge_fee_vnd + day.acv_airport_fee_vnd, style: 'borderCurrency' },
    { row: chkHeaderRow + 4, col: 7, value: 'Tổng Vé VETC trước thuế (VND)', style: 'borderText' },
    { row: chkHeaderRow + 4, col: 9, formula: `K${sumR}`, value: day.vetc_ex_vat_vnd, style: 'borderCurrency' },
    { row: chkHeaderRow + 5, col: 7, value: 'KM lúc mua nhiên liệu', style: 'borderText' },
    { row: chkHeaderRow + 5, col: 9, value: day.refuel_odo_km || 0, style: 'borderCurrency' },
    { row: chkHeaderRow + 6, col: 7, value: 'Nơi mua nhiên liệu', style: 'borderText' },
    { row: chkHeaderRow + 6, col: 9, value: day.refuel_station || '—', style: 'borderText' },
    {
      row: chkHeaderRow + 7,
      col: 7,
      value: (day.fuel_diesel_liters || 0) > 0
        ? '🛢️ Dầu DO đã đổ (Diesel - Lít)'
        : '⛽ Xăng đã đổ (Gasoline - Lít)',
      style: 'borderBold'
    },
    {
      row: chkHeaderRow + 7,
      col: 9,
      value: (day.fuel_diesel_liters || 0) > 0
        ? day.fuel_diesel_liters
        : (day.fuel_gasoline_liters || 0),
      style: 'borderDecimal2'
    },
    { row: chkHeaderRow + 8, col: 7, value: 'Lái xe ký / Điều hành ký', style: 'borderText' },
    {
      row: chkHeaderRow + 8,
      col: 9,
      value: `${day.driver_signed ? '✓ Lái xe đã ký' : 'Chưa ký'} · ${day.operator_signed ? '✓ Điều hành đã duyệt' : 'Chờ duyệt'}`,
      style: 'borderBold'
    }
  )

  return buildXlsxWorkbookBytes([
    {
      name: `Daily_${day.date_iso}`,
      landscape: true,
      colWidths: [8, 23, 23, 9, 9, 13, 13, 10, 14, 14, 15, 16, 16],
      merges: [
        'I1:M1',
        `A${chkHeaderRow}:E${chkHeaderRow}`,
        `G${chkHeaderRow}:M${chkHeaderRow}`
      ],
      cells
    }
  ])
}

export function buildPrintWindowHtmlDocument(
  title: string,
  htmlContent: string,
  landscape = false,
  headStylesHtml = ''
): string {
  const safeTitle = title
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
  return `<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8" />
  <title>${safeTitle}</title>
  ${headStylesHtml}
  <style>
    /* margin: 0mm on @page forces Chrome, Edge, Safari, and Firefox to suppress all browser paper headers (date/title) and footers (URL/about:blank/page x/y) */
    @page {
      size: A4 ${landscape ? 'landscape' : 'portrait'};
      margin: 0mm !important;
    }
    * { box-sizing: border-box; }
    html, body {
      background: #ffffff !important;
      color: #000000 !important;
      margin: 0;
      padding: 0;
      -webkit-print-color-adjust: exact;
      print-color-adjust: exact;
    }
    body {
      font-family: ${landscape ? '"Times New Roman", Times, serif' : 'Arial, "Helvetica Neue", Helvetica, sans-serif'};
      padding: 6px;
      font-size: ${landscape ? '11px' : '12px'};
      line-height: 1.34;
    }
    .print-sheet-root {
      width: 100%;
      max-width: ${landscape ? '100%' : '794px'};
      margin: 0 auto;
      padding: ${landscape ? '7mm 8.5mm' : '9mm 11mm'} !important;
      color: #000000;
      overflow: visible !important;
    }
    /* Prevent overflow-x-auto scroll wrappers from clipping the outer 1px collapsed right border in Chromium PDF */
    .overflow-x-auto,
    .rop-table-wrap,
    .dwr-left-panel,
    .dwr-right-panel {
      overflow: visible !important;
      min-width: 0 !important;
    }
    /* Reset any Tailwind col-span-* rules inside explicit print grids so items never spill into implicit columns */
    .rop-header-grid > *,
    .dwr-header-grid > *,
    .split-grid > *,
    .rop-fuel-subgrid > *,
    .rop-fuel-price-grid > *,
    .rop-rate-grid > *,
    .sig-grid-4 > *,
    .sig-grid-2 > * {
      grid-column: auto !important;
      min-width: 0 !important;
    }
    /* Lock company logo dimensions strictly so inline SVG can NEVER expand to 100% page width */
    svg.report-company-logo {
      width: 44px !important;
      height: 32px !important;
      min-width: 44px !important;
      max-width: 44px !important;
      min-height: 32px !important;
      max-height: 32px !important;
      flex: 0 0 44px !important;
      display: block !important;
      overflow: hidden !important;
      color: #000000 !important;
    }
    svg.report-company-logo.report-company-logo--sm {
      width: 36px !important;
      height: 26px !important;
      min-width: 36px !important;
      max-width: 36px !important;
      min-height: 26px !important;
      max-height: 26px !important;
      flex: 0 0 36px !important;
    }
    .rop-brand-row,
    .dwr-brand-row {
      display: flex !important;
      flex-direction: row !important;
      align-items: center !important;
      flex-wrap: nowrap !important;
      gap: 9px !important;
      margin-bottom: 3px !important;
    }
    .rop-brand-titles {
      min-width: 0;
      line-height: 1.28;
    }
    /* Force multi-column paper headers on A4 (A4 portrait ~718px < Tailwind md:768px; A4 landscape ~1062px < xl:1280px) */
    .rop-header-grid {
      display: grid !important;
      grid-template-columns: 66% 32% !important;
      gap: 2% !important;
      align-items: start !important;
    }
    .dwr-header-grid {
      display: grid !important;
      grid-template-columns: 42% 29% 28% !important;
      gap: 0.5% !important;
      align-items: end !important;
      margin-bottom: 6px !important;
    }
    .split-grid {
      display: grid !important;
      grid-template-columns: 71% 28% !important;
      gap: 1% !important;
      align-items: start !important;
      width: 100% !important;
    }
    .dwr-paymode-grid {
      display: grid !important;
      grid-template-columns: 1fr 1fr !important;
      gap: 3px 10px !important;
      padding: 0 2px 5px 2px !important;
    }
    .dwr-paymode-item,
    .dwr-unit-row,
    .flex-between,
    .rop-fuel-line {
      display: flex !important;
      justify-content: space-between !important;
      align-items: center !important;
      gap: 6px !important;
      flex-wrap: nowrap !important;
    }
    .report-chk-box {
      display: inline-flex !important;
      align-items: center !important;
      justify-content: center !important;
      width: 13px !important;
      height: 13px !important;
      min-width: 13px !important;
      border: 1px solid #000000 !important;
      font-family: Arial, sans-serif !important;
      font-size: 10px !important;
      line-height: 1 !important;
    }
    .rop-fuel-subgrid {
      display: grid !important;
      grid-template-columns: 185px 82px 1fr !important;
      max-width: 420px !important;
      align-items: baseline !important;
    }
    .rop-fuel-subgrid > span:first-child {
      padding-left: 20px !important;
    }
    .rop-fuel-price-grid {
      display: grid !important;
      grid-template-columns: 185px 82px 1fr !important;
      max-width: 420px !important;
      align-items: baseline !important;
    }
    .rop-rate-grid {
      display: grid !important;
      grid-template-columns: 185px 1fr !important;
      align-items: baseline !important;
      max-width: 435px !important;
    }
    .rop-rate-rhs {
      display: flex !important;
      justify-content: space-between !important;
      align-items: baseline !important;
      gap: 6px !important;
    }
    table {
      width: 100% !important;
      table-layout: fixed !important;
      border-collapse: collapse !important;
    }
    th, td {
      padding: 2.5px 5px;
      vertical-align: middle;
      overflow-wrap: break-word;
    }
    .rop-table,
    .dwr-table {
      border: 1.2px solid #000000 !important;
    }
    .rop-table th,
    .dwr-table th {
      border: 1px solid #000000 !important;
      background: #ffffff !important;
      text-align: center;
    }
    .rop-table td {
      border-left: 1px solid #000000 !important;
      border-right: 1px solid #000000 !important;
    }
    .rop-table th:last-child,
    .rop-table td:last-child,
    .dwr-table th:last-child,
    .dwr-table td:last-child {
      border-right: 1.2px solid #000000 !important;
    }
    .rop-total-row td { border-bottom: 1.2px solid #000000 !important; }
    .dwr-table td { border: 1px solid #000000 !important; }
    .dwr-chk-table {
      margin-top: -1px !important;
      font-size: 10.2px !important;
    }
    .dwr-chk-table td {
      padding: 2px 3px !important;
    }
    .dwr-data-row { height: 24px; }
    .rop-spacer-cell { height: 88px !important; }
    .rop-title-block { text-align: center; padding: 14px 0 10px 0; }
    .sig-grid-4 { display: grid !important; grid-template-columns: repeat(4, 1fr) !important; gap: 12px !important; text-align: center; margin-top: 20px; }
    .sig-grid-2 { display: grid !important; grid-template-columns: repeat(2, 1fr) !important; gap: 20px !important; margin-top: 10px; }
    .rop-sig-space { height: 54px; }
    .dwr-sig-space { height: 34px; }
    .text-right { text-align: right !important; }
    .text-center { text-align: center !important; }
    .font-bold { font-weight: 700 !important; }
    .font-normal { font-weight: 400 !important; }
    .underline { text-decoration: underline !important; }
    .uppercase { text-transform: uppercase !important; }
    .italic { font-style: italic !important; }
    input[type="text"], input[type="number"], input:not([type]) {
      border: none !important;
      background: transparent !important;
      font-family: inherit;
      font-size: inherit;
      width: 100%;
      padding: 0;
    }
    @media print {
      body { padding: 0; }
      .no-print { display: none !important; }
    }
  </style>
</head>
<body>
  <div class="no-print" style="margin-bottom:10px;padding:8px 12px;background:#eff6ff;border:1px solid #bfdbfe;border-radius:8px;display:flex;justify-content:space-between;align-items:center;font-family:sans-serif;">
    <span style="font-weight:700;color:#1e3a8a;">🖨️ ${safeTitle} — Chọn "Save as PDF / Lưu dưới dạng PDF" trong hộp thoại In</span>
    <button onclick="window.print()" style="padding:6px 14px;background:#1d4ed8;color:#fff;border:none;border-radius:6px;font-weight:700;cursor:pointer;">Xuất PDF / In (Ctrl+P)</button>
  </div>
  <div class="print-sheet-root">${htmlContent}</div>
</body>
</html>`
}

function collectParentHeadStylesHtml(): string {
  if (typeof document === 'undefined' || !document.head) return ''
  const parts: string[] = []
  const nodes = document.head.querySelectorAll('link[rel="stylesheet"], style')
  nodes.forEach((node) => {
    if (node.tagName.toLowerCase() === 'link') {
      const href = (node as HTMLLinkElement).href
      if (href) {
        parts.push(`<link rel="stylesheet" href="${href.replace(/"/g, '&quot;')}" />`)
      }
    } else if (node.tagName.toLowerCase() === 'style') {
      parts.push(`<style>${node.textContent || ''}</style>`)
    }
  })
  return parts.join('\n')
}

export function openPrintWindowA4(title: string, htmlContent: string, landscape = false): void {
  if (typeof window === 'undefined') return
  const win = window.open('', '_blank', 'width=1140,height=860')
  if (!win) return
  const headStyles = collectParentHeadStylesHtml()
  win.document.open()
  win.document.write(buildPrintWindowHtmlDocument(title, htmlContent, landscape, headStyles))
  win.document.close()
}
