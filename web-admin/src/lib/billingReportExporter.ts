import {
  buildXlsxWorkbookBytes,
  type XlsxCellInput,
  type XlsxSheetInput
} from '~/lib/xlsxWorkbookBuilder'
import {
  BILLING_CHECKLIST_16_PAIRS,
  type BillingStatementBundleDto,
  type ContractBillingTermsDto,
  type DailyActivityRowDto
} from '~/types/billingReports'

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
