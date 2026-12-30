import {
  buildXlsxWorkbookBytes,
  type XlsxCellInput,
  type XlsxSheetInput
} from '~/lib/xlsxWorkbookBuilder'
import type { BillingStatementBundleDto } from '~/types/billingReports'

export {
  buildDailyWorkingReportXlsxBytes,
  buildPrintWindowHtmlDocument,
  openPrintWindowA4
} from './billingReportPrintHtml'

/**
 * Generates the complete 3-Sheet OpenXML `.xlsx` workbook matching the customer's
 * real template (`YOMIURI SHIMBUN ( Innova 29E 440.32)new.xls`):
 * - Sheet 1: `Request ` (REQUEST OF PAYMENT / GIẤY YÊU CẦU THANH TOÁN)
 * - Sheet 2: `Details 24-23` (Details of Car Activity — daily hours, OT, ODO, tolls, overnight ODO gap)
 * - Sheet 3: `E` (Electronic VETC Toll Transactions)
 */
export interface BillingXlsxExportOptions {
  includePaymentRequestSheet?: boolean
}

export function buildMonthlyBillingXlsxBytes(
  bundle: BillingStatementBundleDto,
  options?: BillingXlsxExportOptions
): Uint8Array {
  const includePaymentRequest = options?.includePaymentRequestSheet !== false
  const { terms, bank_accounts: banks, calculation: calc, activity_days: days, vetc_transactions: vetc } = bundle
  const ropTerms = bundle.contract_rop_terms || terms
  const ropCalc = bundle.contract_rop_calculation || calc
  const ropFuelBasisKm = ropCalc.monthly_km_quota > 0 ? ropCalc.monthly_km_quota : ropCalc.total_actual_km

  // ---------------- SHEET 2: `Details 24-23` ----------------
  const s2Cells: XlsxCellInput[] = [
    { row: 1, col: 5, value: 'Details of Car Activity', style: 'title' },
    { row: 1, col: 16, value: `Kỳ chốt ROP: ${terms.cutoff_start_day} -> ${terms.cutoff_end_day} hàng tháng`, style: 'bold' },
    { row: 3, col: 1, value: `Customer's name : ${terms.customer_name}`, style: 'bold' },
    { row: 3, col: 5, value: 'Car No', style: 'bold' },
    { row: 3, col: 6, value: `${terms.vehicle_model}  ${terms.plate_no}`, style: 'bold' },
    ...(terms.driver_name
      ? [{ row: 4, col: 1, value: `Driver's name : ${terms.driver_name}`, style: 'bold' as const }]
      : []),
    { row: 4, col: 8, value: 'Contract No', style: 'bold' },
    { row: 4, col: 11, value: terms.cca_no || terms.contract_id, style: 'bold' },
    { row: 5, col: 1, value: 'Daily time', style: 'bold' },
    { row: 5, col: 5, value: 'Sunday & National day', style: 'bold' },
    { row: 5, col: 8, value: 'Km / month', style: 'bold' },
    { row: 5, col: 9, value: calc.monthly_km_quota, style: 'yellowCurrency' },
    { row: 5, col: 11, value: 'km' },
    { row: 6, col: 1, value: 'Start time' },
    { row: 6, col: 2, value: terms.weekday_start_time, style: 'bold' },
    { row: 6, col: 3, value: 'h' },
    { row: 6, col: 5, value: 'Start time' },
    { row: 6, col: 6, value: terms.weekend_start_time, style: 'bold' },
    { row: 6, col: 7, value: 'h' },
    { row: 6, col: 8, value: `Sun, Nat(${terms.sunday_holiday_extra_km})` },
    { row: 7, col: 1, value: 'Endtime' },
    { row: 7, col: 2, value: terms.weekday_end_time, style: 'bold' },
    { row: 7, col: 3, value: 'h' },
    { row: 7, col: 5, value: 'Endtime' },
    { row: 7, col: 6, value: terms.weekend_end_time, style: 'bold' },
    { row: 7, col: 7, value: 'h' },
    { row: 7, col: 8, value: 'Total km', style: 'bold' },

    // Table Headers (Rows 11-12: 2-tier merged headers matching `Details 24-23`)
    { row: 11, col: 1, value: 'Ngày / Tháng\nDate', style: 'tableHeader' },
    { row: 12, col: 1, value: '', style: 'tableHeader' },
    { row: 11, col: 2, value: 'Thứ\nDay', style: 'tableHeader' },
    { row: 12, col: 2, value: '', style: 'tableHeader' },
    { row: 11, col: 3, value: 'T.gian làm việc - Working time', style: 'tableHeader' },
    { row: 11, col: 4, value: '', style: 'tableHeader' },
    { row: 11, col: 5, value: '', style: 'tableHeader' },
    { row: 12, col: 3, value: 'Bắt đầu\nBeginning', style: 'tableHeader' },
    { row: 12, col: 4, value: 'Kết thúc\nEnding', style: 'tableHeader' },
    { row: 12, col: 5, value: 'Giờ OT (Phút)\nOver Time', style: 'tableHeader' },
    { row: 11, col: 6, value: 'Cây số xe chạy - Number of KM', style: 'tableHeader' },
    { row: 11, col: 7, value: '', style: 'tableHeader' },
    { row: 11, col: 8, value: '', style: 'tableHeader' },
    { row: 12, col: 6, value: 'Bắt đầu\nAt departure', style: 'tableHeader' },
    { row: 12, col: 7, value: 'Kết thúc\nAt destination', style: 'tableHeader' },
    { row: 12, col: 8, value: 'Cự ly\nDistance', style: 'tableHeader' },
    { row: 11, col: 9, value: 'Cầu phà bến bãi', style: 'tableHeader' },
    { row: 11, col: 10, value: '', style: 'tableHeader' },
    { row: 11, col: 11, value: '', style: 'tableHeader' },
    { row: 12, col: 9, value: 'Car parking fee,\nbridge toll fee', style: 'tableHeader' },
    { row: 12, col: 10, value: 'ACV', style: 'tableHeader' },
    { row: 12, col: 11, value: 'VETC', style: 'tableHeader' },
    { row: 11, col: 12, value: 'Over night', style: 'tableHeader' },
    { row: 12, col: 12, value: '', style: 'tableHeader' },
    { row: 11, col: 13, value: 'Air conditional\n(hr)', style: 'tableHeader' },
    { row: 12, col: 13, value: '', style: 'tableHeader' },
    { row: 11, col: 14, value: 'National day', style: 'tableHeader' },
    { row: 12, col: 14, value: '', style: 'tableHeader' },
    { row: 11, col: 15, value: 'Note & Sunday', style: 'tableHeader' },
    { row: 12, col: 15, value: '', style: 'tableHeader' },
    { row: 11, col: 16, value: 'Chênh ODO đêm\nDeadhead Km', style: 'tableHeader' },
    { row: 12, col: 16, value: '', style: 'tableHeader' },
    { row: 11, col: 17, value: 'Lái xe / Ghi chú\nDriver & Note', style: 'tableHeader' },
    { row: 12, col: 17, value: '', style: 'tableHeader' }
  ]

  const firstDataRow = 13
  days.forEach((d, idx) => {
    const r = firstDataRow + idx
    const hasRun = Boolean(d.work_start_time) || d.odo_end_km > 0
    const sunRow = d.is_sunday_calendar && !hasRun
    s2Cells.push(
      { row: r, col: 1, value: d.date_dmy, style: 'borderCenter' },
      { row: r, col: 2, value: d.weekday_short, style: d.is_sunday_calendar ? 'sundayGreenCenter' : 'borderCenter' },
      { row: r, col: 3, value: d.work_start_time || '', style: 'borderCenter' },
      { row: r, col: 4, value: d.work_end_time || '', style: 'borderCenter' },
      { row: r, col: 5, value: hasRun ? d.overtime_minutes : (sunRow ? null : 0), style: 'borderCurrency' },
      { row: r, col: 6, value: d.odo_start_km > 0 ? d.odo_start_km : null, style: 'borderCurrency' },
      { row: r, col: 7, value: d.odo_end_km > 0 ? d.odo_end_km : null, style: 'borderCurrency' },
      {
        row: r,
        col: 8,
        formula: d.odo_end_km > 0 ? `G${r}-F${r}` : undefined,
        value: sunRow ? null : d.distance_km,
        style: 'borderCurrencyBold'
      },
      { row: r, col: 9, value: d.parking_bridge_fee_vnd || null, style: 'borderCurrency' },
      { row: r, col: 10, value: d.acv_airport_fee_vnd || null, style: 'acvCreamCurrency' },
      { row: r, col: 11, value: d.vetc_ex_vat_vnd || null, style: 'borderCurrency' },
      { row: r, col: 12, value: d.overnight_count || null, style: 'borderDecimal2' },
      { row: r, col: 13, value: d.ac_extra_hours || null, style: 'borderDecimal2' },
      { row: r, col: 14, value: d.holiday_day_count || null, style: 'borderDecimal2' },
      { row: r, col: 15, value: d.sunday_sub_day_count || null, style: 'borderDecimal2' },
      {
        row: r,
        col: 16,
        value: d.next_day_deadhead_gap_km,
        style: 'borderCurrency'
      },
      {
        row: r,
        col: 17,
        value: [
          d.is_substitute_vehicle && d.plate_no ? `BU: ${d.plate_no}` : '',
          d.driver_name,
          d.note,
          d.odo_gap_warning
        ].filter(Boolean).join(' · '),
        style: 'borderText'
      }
    )
  })

  const lastDataRow = Math.max(firstDataRow, firstDataRow + days.length - 1)
  const totalRow = lastDataRow + 1
  const overDistRow = totalRow + 2
  const overTimeRow = totalRow + 4

  // Header quota formulas referencing totals row
  s2Cells.push(
    {
      row: 6,
      col: 9,
      formula: `(N${totalRow}+O${totalRow})*${terms.sunday_holiday_extra_km}`,
      value: calc.extra_holiday_sunday_km,
      style: 'borderCurrency'
    },
    { row: 6, col: 11, value: 'km' },
    {
      row: 7,
      col: 9,
      formula: 'SUM(I5:I6)',
      value: calc.effective_km_quota,
      style: 'borderCurrencyBold'
    },
    { row: 7, col: 11, value: 'km' }
  )

  // Totals row
  s2Cells.push(
    { row: totalRow, col: 1, value: 'Total', style: 'borderBold' },
    { row: totalRow, col: 2, value: `${calc.active_working_days}d`, style: 'borderCenter' },
    { row: totalRow, col: 3, value: '', style: 'borderCenter' },
    { row: totalRow, col: 4, value: calc.total_overtime_hms, style: 'borderCenter' },
    {
      row: totalRow,
      col: 5,
      formula: `SUM(E${firstDataRow}:E${lastDataRow})`,
      value: calc.total_overtime_minutes,
      style: 'totalHighlight'
    },
    { row: totalRow, col: 6, value: '', style: 'borderCenter' },
    { row: totalRow, col: 7, value: '', style: 'borderCenter' },
    {
      row: totalRow,
      col: 8,
      formula: `SUM(H${firstDataRow}:H${lastDataRow})`,
      value: calc.total_actual_km,
      style: 'totalHighlight'
    },
    {
      row: totalRow,
      col: 9,
      formula: `SUM(I${firstDataRow}:I${lastDataRow})`,
      value: calc.total_parking_bridge_vnd,
      style: 'totalHighlight'
    },
    {
      row: totalRow,
      col: 10,
      formula: `SUM(J${firstDataRow}:J${lastDataRow})`,
      value: calc.total_acv_airport_vnd,
      style: 'totalHighlight'
    },
    {
      row: totalRow,
      col: 11,
      formula: `SUM(K${firstDataRow}:K${lastDataRow})`,
      value: calc.total_vetc_ex_vat_vnd,
      style: 'totalHighlight'
    },
    {
      row: totalRow,
      col: 12,
      formula: `SUM(L${firstDataRow}:L${lastDataRow})`,
      value: calc.total_overnight_nights,
      style: 'borderDecimal2'
    },
    {
      row: totalRow,
      col: 13,
      formula: `SUM(M${firstDataRow}:M${lastDataRow})`,
      value: 0,
      style: 'borderDecimal2'
    },
    {
      row: totalRow,
      col: 14,
      formula: `SUM(N${firstDataRow}:N${lastDataRow})`,
      value: calc.total_national_holiday_days,
      style: 'borderDecimal2'
    },
    {
      row: totalRow,
      col: 15,
      formula: `SUM(O${firstDataRow}:O${lastDataRow})`,
      value: calc.total_sunday_sub_days,
      style: 'borderDecimal2'
    },
    { row: totalRow, col: 16, value: '', style: 'borderCenter' },
    { row: totalRow, col: 17, value: '', style: 'borderText' }
  )

  // Summary block below totals (`Over distance`, `Overnight`, `Over time`, `Bridge toll`)
  s2Cells.push(
    { row: overDistRow, col: 1, value: 'Over distance', style: 'bold' },
    {
      row: overDistRow,
      col: 3,
      formula: `IF(H${totalRow}-M${totalRow}>I7,H${totalRow}-M${totalRow}-I7,0)`,
      value: calc.excess_km,
      style: 'borderCurrencyBold'
    },
    { row: overDistRow, col: 4, value: 'km' },
    { row: overDistRow, col: 6, value: 'Overnight', style: 'bold' },
    {
      row: overDistRow,
      col: 7,
      formula: `L${totalRow}`,
      value: calc.total_overnight_nights,
      style: 'borderDecimal2'
    },

    { row: overTimeRow, col: 1, value: 'Over time', style: 'bold' },
    {
      row: overTimeRow,
      col: 3,
      formula: `ROUND(E${totalRow}/60,2)`,
      value: calc.total_overtime_hours,
      style: 'borderDecimal2'
    },
    { row: overTimeRow, col: 4, value: 'h' },
    { row: overTimeRow, col: 6, value: 'Bridge toll', style: 'bold' },
    {
      row: overTimeRow,
      col: 7,
      formula: `I${totalRow}`,
      value: calc.total_parking_bridge_vnd,
      style: 'borderCurrencyBold'
    },
    { row: overTimeRow, col: 9, value: 'VND' }
  )

  const sheet2: XlsxSheetInput = {
    name: 'Details 24-23',
    landscape: true,
    colWidths: [13, 8, 10, 10, 12, 11, 11, 10, 15, 11, 13, 10, 10, 10, 10, 13, 28],
    merges: [
      'A11:A12',
      'B11:B12',
      'C11:E11',
      'F11:H11',
      'I11:K11',
      'L11:L12',
      'M11:M12',
      'N11:N12',
      'O11:O12',
      'P11:P12',
      'Q11:Q12'
    ],
    cells: s2Cells
  }

  // ---------------- SHEET 1: `Request ` (REQUEST OF PAYMENT — Always per Contract!) ----------------
  const isSubAccountFiltered = Boolean(bundle.selected_sub_account_id && bundle.selected_sub_account_id !== 'ALL')
  const s1Cells: XlsxCellInput[] = [
    { row: 2, col: 1, value: ropTerms.vendor_company_en, style: 'bold' },
    { row: 2, col: 7, value: 'No/ Số:', style: 'bold' },
    { row: 2, col: 8, value: `CCA: ${ropTerms.cca_no || ropTerms.contract_id}`, style: 'bold' },

    { row: 3, col: 1, value: ropTerms.vendor_company_vi, style: 'bold' },
    { row: 3, col: 7, value: 'Date/NT:', style: 'bold' },
    { row: 3, col: 8, value: ropCalc.billing_month_display, style: 'bold' },

    { row: 4, col: 1, value: ropTerms.vendor_address },
    { row: 4, col: 7, value: 'To/ Gửi:', style: 'bold' },
    { row: 5, col: 1, value: ropTerms.vendor_tel_fax },
    { row: 5, col: 7, value: ropTerms.customer_name.toUpperCase(), style: 'bold' }
  ]

  let bankRow = 6
  for (const b of banks) {
    s1Cells.push(
      { row: bankRow, col: 1, value: b.bank_line },
      { row: bankRow + 1, col: 1, value: b.account_line, style: 'bold' }
    )
    bankRow += 2
  }

  s1Cells.push(
    { row: 16, col: 2, value: 'REQUEST OF PAYMENT', style: 'title' },
    { row: 17, col: 2, value: 'GIẤY YÊU CẦU THANH TOÁN', style: 'title' },

    { row: 18, col: 1, value: 'Date\nNgày, tháng', style: 'tableHeader' },
    { row: 18, col: 2, value: 'Specifications\nNội dung chi tiết', style: 'tableHeader' },
    { row: 18, col: 8, value: 'Amount\nTổng cộng', style: 'tableHeader' },
    { row: 18, col: 9, value: '', style: 'tableHeader' },

    { row: 20, col: 2, value: 'CAR RENTAL CHARGE', style: 'subtitle' },
    { row: 22, col: 2, value: `${ropTerms.vehicle_model}  ${ropTerms.plate_no}`, style: 'subtitle' },
    { row: 23, col: 1, value: ropCalc.billing_month_display, style: 'borderCenter' },
    { row: 23, col: 2, value: `schedule : ${ropTerms.schedule_label}` },

    // Line 1: Base monthly fee
    { row: 24, col: 2, value: 'o. Payment as contract per day', style: 'bold' },
    { row: 24, col: 8, value: 'VND', style: 'bold' },
    { row: 24, col: 9, value: ropCalc.base_monthly_fee_vnd, style: 'currencyBold' },

    // Line 2: Fuel charge
    {
      row: 25,
      col: 2,
      value: `o. Fuel charge   [(${ropFuelBasisKm.toLocaleString('en-US')} km x ${ropCalc.fuel_norm_l_per_100km}/100) x ${ropCalc.fuel_price_ex_vat_vnd.toLocaleString('en-US')} VND]`
    },
    { row: 25, col: 8, value: 'VND' },
    {
      row: 25,
      col: 9,
      formula: 'ROUND(C28*ROUND(C29,0),0)',
      value: ropCalc.fuel_charge_vnd,
      style: 'currencyBold'
    },
    { row: 26, col: 2, value: ropCalc.monthly_km_quota > 0 ? '    Km contract' : '    Km actual trips' },
    { row: 26, col: 3, value: ropFuelBasisKm, style: 'currency' },
    { row: 26, col: 4, value: 'km' },
    { row: 27, col: 2, value: '    Norm' },
    { row: 27, col: 3, value: ropCalc.fuel_norm_l_per_100km, style: 'currency' },
    { row: 27, col: 4, value: 'L/100km' },
    { row: 28, col: 2, value: '    Consumption fuel' },
    { row: 28, col: 3, formula: 'ROUND(C26/100*C27,2)', value: ropCalc.fuel_consumption_liters, style: 'borderDecimal2' },
    { row: 28, col: 4, value: 'L/month' },
    { row: 29, col: 2, value: `Fuel price on ${ropCalc.billing_month_display}` },
    { row: 29, col: 3, value: ropCalc.fuel_price_ex_vat_vnd, style: 'yellowCurrency' },
    { row: 29, col: 4, value: `VND/L (${ropCalc.fuel_type.toLowerCase()})` },

    // Line 3: Over time
    { row: 30, col: 2, value: 'o. Over time :' },
    { row: 30, col: 3, value: ropCalc.overtime_hourly_rate_vnd, style: 'currency' },
    { row: 30, col: 4, value: 'VND' },
    { row: 30, col: 5, value: 'x' },
    {
      row: 30,
      col: 6,
      formula: isSubAccountFiltered ? undefined : `'Details 24-23'!C${overTimeRow}`,
      value: ropCalc.total_overtime_hours,
      style: 'borderDecimal2'
    },
    { row: 30, col: 7, value: 'h' },
    { row: 30, col: 8, value: 'VND' },
    {
      row: 30,
      col: 9,
      formula: 'ROUND(C30*F30,0)',
      value: ropCalc.overtime_charge_vnd,
      style: 'currencyBold'
    },

    // Line 4: Over distance
    { row: 31, col: 2, value: 'o. Over distance :' },
    { row: 31, col: 3, value: ropCalc.excess_km_rate_vnd, style: 'currency' },
    { row: 31, col: 4, value: 'VND' },
    { row: 31, col: 5, value: 'x' },
    {
      row: 31,
      col: 6,
      formula: isSubAccountFiltered ? undefined : `'Details 24-23'!C${overDistRow}`,
      value: ropCalc.excess_km,
      style: 'currency'
    },
    { row: 31, col: 7, value: 'km' },
    { row: 31, col: 8, value: 'VND' },
    {
      row: 31,
      col: 9,
      formula: 'ROUND(C31*F31,0)',
      value: ropCalc.excess_km_charge_vnd,
      style: 'currency'
    },

    // Line 5: Sunday & substitute days
    { row: 32, col: 2, value: 'o. Sunday & substitute days charge :' },
    { row: 32, col: 3, value: ropCalc.sunday_sub_day_rate_vnd, style: 'currency' },
    { row: 32, col: 4, value: 'VND' },
    { row: 32, col: 5, value: 'x' },
    {
      row: 32,
      col: 6,
      formula: isSubAccountFiltered ? undefined : `'Details 24-23'!O${totalRow}`,
      value: ropCalc.total_sunday_sub_days,
      style: 'borderDecimal2'
    },
    { row: 32, col: 7, value: 'day' },
    { row: 32, col: 8, value: 'VND' },
    {
      row: 32,
      col: 9,
      formula: 'ROUND(C32*F32,0)',
      value: ropCalc.sunday_sub_charge_vnd,
      style: 'currency'
    },

    // Line 6: National holidays
    { row: 33, col: 2, value: 'o. National days :' },
    { row: 33, col: 3, value: ropCalc.national_holiday_rate_vnd, style: 'currency' },
    { row: 33, col: 4, value: 'VND' },
    { row: 33, col: 5, value: 'x' },
    {
      row: 33,
      col: 6,
      formula: isSubAccountFiltered ? undefined : `'Details 24-23'!N${totalRow}`,
      value: ropCalc.total_national_holiday_days,
      style: 'borderDecimal2'
    },
    { row: 33, col: 7, value: 'day' },
    { row: 33, col: 8, value: 'VND' },
    {
      row: 33,
      col: 9,
      formula: 'ROUND(C33*F33,0)',
      value: ropCalc.national_holiday_charge_vnd,
      style: 'currency'
    },

    // Line 7: Overnight
    { row: 34, col: 2, value: 'o. Over night :' },
    { row: 34, col: 3, value: ropCalc.overnight_rate_vnd, style: 'currency' },
    { row: 34, col: 4, value: 'VND' },
    { row: 34, col: 5, value: 'x' },
    {
      row: 34,
      col: 6,
      formula: isSubAccountFiltered ? undefined : `'Details 24-23'!G${overDistRow}`,
      value: ropCalc.total_overnight_nights,
      style: 'borderDecimal2'
    },
    { row: 34, col: 7, value: 'night' },
    { row: 34, col: 8, value: 'VND' },
    {
      row: 34,
      col: 9,
      formula: 'ROUND(C34*F34,0)',
      value: ropCalc.overnight_charge_vnd,
      style: 'currency'
    },

    // Line 8: VETC ticket (ex-VAT)
    { row: 35, col: 2, value: 'o. VETC ticket' },
    { row: 35, col: 8, value: 'VND' },
    {
      row: 35,
      col: 9,
      formula: isSubAccountFiltered ? undefined : `'Details 24-23'!K${totalRow}`,
      value: ropCalc.total_vetc_ex_vat_vnd,
      style: 'currencyBold'
    },

    // Subtotal A, VAT, Subtotal B, Bridge/ACV, TOTAL
    { row: 37, col: 2, value: 'o. Subtotal A:', style: 'bold' },
    { row: 37, col: 8, value: 'VND', style: 'bold' },
    {
      row: 37,
      col: 9,
      formula: 'SUM(I24:I35)',
      value: ropCalc.subtotal_a_vnd,
      style: 'borderCurrencyBold'
    },

    { row: 38, col: 2, value: `o. VAT ( ${ropCalc.vat_percent}% )` },
    { row: 38, col: 8, value: 'VND' },
    {
      row: 38,
      col: 9,
      formula: `ROUND(I37*${ropCalc.vat_percent / 100},0)`,
      value: ropCalc.vat_amount_vnd,
      style: 'borderCurrency'
    },

    { row: 39, col: 2, value: 'o. Subtotal B:', style: 'bold' },
    { row: 39, col: 8, value: 'VND', style: 'bold' },
    {
      row: 39,
      col: 9,
      formula: 'SUM(I37:I38)',
      value: ropCalc.subtotal_b_vnd,
      style: 'borderCurrencyBold'
    },

    { row: 40, col: 2, value: 'o. Bridge toll and car parking fee :' },
    { row: 40, col: 8, value: 'VND' },
    {
      row: 40,
      col: 9,
      formula: isSubAccountFiltered ? undefined : `'Details 24-23'!G${overTimeRow}+'Details 24-23'!J${totalRow}`,
      value: ropCalc.bridge_parking_acv_reimburse_vnd,
      style: 'borderCurrency'
    },

    { row: 41, col: 7, value: 'TOTAL:', style: 'bold' },
    { row: 41, col: 8, value: 'VND', style: 'bold' },
    {
      row: 41,
      col: 9,
      formula: 'SUM(I39:I40)',
      value: ropCalc.grand_total_vnd,
      style: 'totalHighlight'
    },

    // Signatures
    { row: 44, col: 1, value: "Customer's Signature", style: 'bold' },
    { row: 44, col: 3, value: 'Manager', style: 'bold' },
    { row: 44, col: 5, value: 'Chief Accountant', style: 'bold' },
    { row: 44, col: 9, value: 'Author', style: 'bold' },
    { row: 45, col: 1, value: 'Chữ ký của khách hàng' },
    { row: 45, col: 3, value: 'Giám đốc' },
    { row: 45, col: 5, value: 'Kế toán trưởng' },
    { row: 45, col: 9, value: 'Người lập' },
    { row: 49, col: 5, value: ropTerms.chief_accountant_name, style: 'bold' },
    { row: 49, col: 9, value: ropTerms.author_name, style: 'bold' }
  )

  const sheet1: XlsxSheetInput = {
    name: 'Request ',
    landscape: false,
    colWidths: [16, 36, 13, 12, 6, 11, 9, 8, 17],
    merges: ['B16:G16', 'B17:G17', 'B18:G18', 'H18:I18', 'B20:G20', 'B22:G22'],
    cells: s1Cells
  }

  // ---------------- SHEET 3: `E` (VETC Electronic Toll Reconciliation) ----------------
  const s3Cells: XlsxCellInput[] = [
    { row: 1, col: 1, value: 'Thời gian qua trạm / Datetime', style: 'tableHeader' },
    { row: 1, col: 2, value: 'Mã vé / Ticket ID', style: 'tableHeader' },
    { row: 1, col: 3, value: 'Thẻ biển số / Plate Tag', style: 'tableHeader' },
    { row: 1, col: 4, value: 'Trạm thu phí / Station', style: 'tableHeader' },
    { row: 1, col: 5, value: 'Trước thuế / Ex-VAT', style: 'tableHeader' },
    { row: 1, col: 6, value: 'VAT', style: 'tableHeader' },
    { row: 1, col: 7, value: 'Sau thuế / Inc-VAT', style: 'tableHeader' }
  ]

  vetc.forEach((tx, idx) => {
    const r = idx + 2
    s3Cells.push(
      { row: r, col: 1, value: tx.tx_datetime, style: 'borderCenter' },
      { row: r, col: 2, value: tx.ticket_code, style: 'borderCenter' },
      { row: r, col: 3, value: tx.plate_tag, style: 'borderCenter' },
      { row: r, col: 4, value: tx.station_name, style: 'borderText' },
      { row: r, col: 5, value: tx.amount_ex_vat_vnd, style: 'borderCurrency' },
      { row: r, col: 6, value: tx.vat_vnd, style: 'borderCurrency' },
      { row: r, col: 7, value: tx.amount_inc_vat_vnd, style: 'borderCurrencyBold' }
    )
  })

  if (vetc.length > 0) {
    const sumR = vetc.length + 2
    s3Cells.push(
      { row: sumR, col: 4, value: 'CỘNG VETC / TOTAL', style: 'borderBold' },
      {
        row: sumR,
        col: 5,
        formula: `SUM(E2:E${sumR - 1})`,
        value: vetc.reduce((s, x) => s + x.amount_ex_vat_vnd, 0),
        style: 'totalHighlight'
      },
      {
        row: sumR,
        col: 6,
        formula: `SUM(F2:F${sumR - 1})`,
        value: vetc.reduce((s, x) => s + x.vat_vnd, 0),
        style: 'totalHighlight'
      },
      {
        row: sumR,
        col: 7,
        formula: `SUM(G2:G${sumR - 1})`,
        value: vetc.reduce((s, x) => s + x.amount_inc_vat_vnd, 0),
        style: 'totalHighlight'
      }
    )
  }

  const sheet3: XlsxSheetInput = {
    name: 'E',
    colWidths: [22, 16, 15, 36, 15, 13, 15],
    cells: s3Cells
  }

  return buildXlsxWorkbookBytes(
    includePaymentRequest ? [sheet1, sheet2, sheet3] : [sheet2, sheet3]
  )
}

/**
 * Driver-dedicated Excel export containing ONLY Mẫu 2 (`Details 24-23`) and `Sheet E` (VETC),
 * omitting the commercial Customer `Request of Payment` invoice sheet.
 */
export function buildDriverActivityXlsxBytes(bundle: BillingStatementBundleDto): Uint8Array {
  return buildMonthlyBillingXlsxBytes(bundle, { includePaymentRequestSheet: false })
}
