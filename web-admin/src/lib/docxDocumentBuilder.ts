/**
 * OpenXML (.docx) Report Template Builders for the 2 Image-Based Reference Templates:
 * 1. `REQUEST OF PAYMENT / GIẤY YÊU CẦU THANH TOÁN` (`IMG_20261228_110004.jpg` — A4 Portrait)
 * 2. `DAILY WORKING REPORT / BÁO CÁO CÔNG VIỆC HÀNG NGÀY` (`IMG_20261228_110042.jpg` — A4 Landscape)
 */

import {
  companyLogoDrawingXml,
  packDocxArchive,
  pXml,
  tblXml,
  triggerDocxDownload,
  type DocxBorderSet,
  type DocxParaSpec,
  type DocxRowSpec
} from '~/lib/docxCoreXml'
import {
  BILLING_CHECKLIST_16_PAIRS,
  type BillingStatementBundleDto,
  type ContractBillingTermsDto,
  type DailyActivityRowDto
} from '~/types/billingReports'

export { triggerDocxDownload }

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}

export function buildPaymentRequestDocxBytes(bundle: BillingStatementBundleDto): Uint8Array {
  const terms = bundle.contract_rop_terms || bundle.terms
  const banks = bundle.bank_accounts
  const calc = bundle.contract_rop_calculation || bundle.calculation
  const fuelBasisKm = calc.monthly_km_quota > 0 ? calc.monthly_km_quota : calc.total_actual_km
  const fullW = 10540

  const leftAddressAndBanksParas: DocxParaSpec[] = [
    { spaceAfterTwip: 16, runs: [{ text: terms.vendor_address, sizeHalfPt: 18 }] },
    { spaceAfterTwip: 36, runs: [{ text: terms.vendor_tel_fax, sizeHalfPt: 18 }] }
  ]
  for (const bk of banks) {
    leftAddressAndBanksParas.push(
      { spaceAfterTwip: 10, runs: [{ text: bk.bank_line, bold: true, sizeHalfPt: 18 }] },
      { spaceAfterTwip: 20, indentLeftTwip: 120, runs: [{ text: bk.account_line, sizeHalfPt: 18 }] }
    )
  }

  const headerTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [760, 6280, 3500],
    defaultBorders: 'none',
    rows: [
      {
        cells: [
          {
            widthDxa: 760,
            vAlign: 'center',
            padLeftTwip: 0,
            padRightTwip: 60,
            padTopTwip: 10,
            padBottomTwip: 20,
            paragraphs: [
              {
                spaceAfterTwip: 0,
                runs: [{ rawXml: companyLogoDrawingXml(42, 31, 101) }]
              }
            ]
          },
          {
            widthDxa: 6280,
            vAlign: 'center',
            padLeftTwip: 20,
            padTopTwip: 10,
            padBottomTwip: 20,
            paragraphs: [
              {
                spaceAfterTwip: 14,
                runs: [{ text: terms.vendor_company_en, bold: true, sizeHalfPt: 21 }]
              },
              {
                spaceAfterTwip: 0,
                runs: [{ text: terms.vendor_company_vi, bold: true, sizeHalfPt: 19 }]
              }
            ]
          },
          {
            widthDxa: 3500,
            vMerge: 'restart',
            vAlign: 'top',
            paragraphs: [
              {
                spaceAfterTwip: 40,
                runs: [
                  { text: 'No/ Số CCA:   ', sizeHalfPt: 21 },
                  { text: terms.cca_no || terms.contract_id, bold: true, sizeHalfPt: 22 }
                ]
              },
              {
                spaceAfterTwip: 60,
                runs: [
                  { text: 'Date/NT:        ', sizeHalfPt: 21 },
                  { text: calc.billing_month_display, bold: true, sizeHalfPt: 22 }
                ]
              },
              { spaceAfterTwip: 20, runs: [{ text: 'To/ Gửi:', sizeHalfPt: 21 }] },
              {
                spaceAfterTwip: 30,
                indentLeftTwip: 100,
                runs: [{ text: terms.customer_name, bold: true, sizeHalfPt: 25 }]
              }
            ]
          }
        ]
      },
      {
        cells: [
          {
            widthDxa: 7040,
            gridSpan: 2,
            vAlign: 'top',
            padLeftTwip: 0,
            padTopTwip: 10,
            paragraphs: leftAddressAndBanksParas
          },
          {
            widthDxa: 3500,
            vMerge: 'continue',
            paragraphs: []
          }
        ]
      }
    ]
  })

  const titleParas = [
    pXml({
      align: 'center',
      spaceBeforeTwip: 120,
      spaceAfterTwip: 20,
      runs: [{ text: 'REQUEST OF PAYMENT', bold: true, sizeHalfPt: 32 }]
    }),
    pXml({
      align: 'center',
      spaceAfterTwip: 120,
      runs: [{ text: 'GIẤY YÊU CẦU THANH TOÁN', bold: true, sizeHalfPt: 27 }]
    })
  ].join('')

  const c1 = 1340
  const c2 = 6700
  const c3 = 700
  const c4 = 1800
  const vndLeftBorders: DocxBorderSet = { top: 'none', bottom: 'none', left: 'single', right: 'none' }
  const amtRightBorders: DocxBorderSet = { top: 'none', bottom: 'none', left: 'none', right: 'single' }

  const specRows: DocxRowSpec[] = [
    {
      isHeader: true,
      cells: [
        {
          widthDxa: c1,
          vAlign: 'center',
          paragraphs: [
            { align: 'center', spaceAfterTwip: 10, runs: [{ text: 'Date', sizeHalfPt: 21 }] },
            { align: 'center', spaceAfterTwip: 10, runs: [{ text: 'Ngày, tháng', sizeHalfPt: 19 }] }
          ]
        },
        {
          widthDxa: c2,
          vAlign: 'center',
          paragraphs: [
            { align: 'center', spaceAfterTwip: 10, runs: [{ text: 'Specifications', sizeHalfPt: 21 }] },
            { align: 'center', spaceAfterTwip: 10, runs: [{ text: 'Nội dung chi tiết', sizeHalfPt: 19 }] }
          ]
        },
        {
          widthDxa: c3 + c4,
          gridSpan: 2,
          vAlign: 'center',
          paragraphs: [
            { align: 'center', spaceAfterTwip: 10, runs: [{ text: 'Amount', sizeHalfPt: 21 }] },
            { align: 'center', spaceAfterTwip: 10, runs: [{ text: 'Tổng cộng', sizeHalfPt: 19 }] }
          ]
        }
      ]
    }
  ]

  function pushBodyRow(
    dateTxt: string,
    specPara: DocxParaSpec,
    amountVal: number | null,
    boldAmt = false,
    topSingle = false,
    bottomDouble = false,
    fillHex?: string
  ): void {
    const tEdge: 'none' | 'single' = topSingle ? 'single' : 'none'
    const bEdge: 'none' | 'single' | 'double' = bottomDouble ? 'double' : 'none'
    specRows.push({
      cells: [
        {
          widthDxa: c1,
          fillHex,
          borders: { top: tEdge, bottom: bEdge, left: 'single', right: 'single' },
          paragraphs: [{ align: 'center', spaceAfterTwip: 16, runs: dateTxt ? [{ text: dateTxt, bold: true }] : [] }]
        },
        {
          widthDxa: c2,
          fillHex,
          borders: { top: tEdge, bottom: bEdge, left: 'single', right: 'single' },
          paragraphs: [specPara]
        },
        {
          widthDxa: c3,
          fillHex,
          borders: amountVal === null
            ? { ...vndLeftBorders, top: tEdge, bottom: bEdge }
            : { top: tEdge, bottom: bEdge, left: 'single', right: 'none' },
          paragraphs: [
            {
              align: 'left',
              spaceAfterTwip: 16,
              runs: amountVal === null ? [] : [{ text: 'VND', bold: boldAmt }]
            }
          ]
        },
        {
          widthDxa: c4,
          fillHex,
          borders: amountVal === null
            ? { ...amtRightBorders, top: tEdge, bottom: bEdge }
            : { top: tEdge, bottom: bEdge, left: 'none', right: 'single' },
          paragraphs: [
            {
              align: 'right',
              spaceAfterTwip: 16,
              runs: amountVal === null ? [] : [{ text: fmtNum(amountVal), bold: boldAmt }]
            }
          ]
        }
      ]
    })
  }

  pushBodyRow(
    '',
    { align: 'center', spaceAfterTwip: 180, runs: [{ text: 'CAR RENTAL CHARGE', bold: true, underline: true, sizeHalfPt: 22 }] },
    null
  )
  pushBodyRow(
    '',
    {
      align: 'center',
      spaceAfterTwip: 24,
      runs: [{ text: `${terms.vehicle_model}  ${terms.plate_no}`.trim(), bold: true, underline: true, sizeHalfPt: 22 }]
    },
    null
  )
  pushBodyRow(calc.billing_month_display, { spaceAfterTwip: 20, runs: [{ text: `schedule : ${terms.schedule_label}` }] }, null)
  pushBodyRow('', { spaceAfterTwip: 20, runs: [{ text: 'o. Payment as contract per day' }] }, calc.base_monthly_fee_vnd)
  pushBodyRow(
    '',
    {
      spaceAfterTwip: 14,
      runs: [
        { text: 'o. Fuel charge    ' },
        { text: `[(${fmtNum(fuelBasisKm)} km x ${calc.fuel_norm_l_per_100km}/100) x ${fmtNum(calc.fuel_price_ex_vat_vnd)} VND]` }
      ]
    },
    calc.fuel_charge_vnd
  )

  const fuelLabel = calc.fuel_type.toUpperCase() === 'DIESEL' ? 'diesel' : 'gasoline'
  pushBodyRow('', { indentLeftTwip: 420, spaceAfterTwip: 10, runs: [{ text: calc.monthly_km_quota > 0 ? 'Km contract                    ' : 'Km actual trips                ', italic: true }, { text: `${fmtNum(fuelBasisKm)}   km` }] }, null)
  pushBodyRow('', { indentLeftTwip: 420, spaceAfterTwip: 10, runs: [{ text: 'Norm                               ', italic: true }, { text: `${calc.fuel_norm_l_per_100km}   L/100km` }] }, null)
  pushBodyRow('', { indentLeftTwip: 420, spaceAfterTwip: 10, runs: [{ text: 'Consumtion fuel             ', italic: true }, { text: `${calc.fuel_consumption_liters}   L/month` }] }, null)
  pushBodyRow(
    '',
    {
      indentLeftTwip: 420,
      spaceAfterTwip: 20,
      runs: [
        { text: `Fuel price on ${calc.billing_month_display}       ` },
        { text: `${fmtNum(calc.fuel_price_ex_vat_vnd)}   VND/L (${fuelLabel})` }
      ]
    },
    null
  )

  pushBodyRow(
    '',
    {
      spaceAfterTwip: 18,
      runs: [
        { text: 'o. Over time :          ' },
        { text: `${fmtNum(calc.overtime_hourly_rate_vnd)} VND   x   ` },
        { text: `${calc.total_overtime_hours.toFixed(2)}`, bold: true },
        { text: '   h' }
      ]
    },
    calc.overtime_charge_vnd
  )

  if (calc.excess_km > 0) {
    pushBodyRow(
      '',
      {
        spaceAfterTwip: 18,
        runs: [
          { text: `o. Over distance (${fmtNum(calc.total_actual_km)} - ${fmtNum(calc.effective_km_quota)} km) :   ` },
          { text: `${fmtNum(calc.excess_km_rate_vnd)} VND x ${fmtNum(calc.excess_km)} km` }
        ]
      },
      calc.excess_km_charge_vnd
    )
  }
  if (calc.total_sunday_sub_days > 0) {
    pushBodyRow(
      '',
      {
        spaceAfterTwip: 18,
        runs: [
          { text: 'o. Sunday & substitute :   ' },
          { text: `${fmtNum(calc.sunday_sub_day_rate_vnd)} VND x ${calc.total_sunday_sub_days.toFixed(1)} day` }
        ]
      },
      calc.sunday_sub_charge_vnd
    )
  }
  if (calc.total_national_holiday_days > 0) {
    pushBodyRow(
      '',
      {
        spaceAfterTwip: 18,
        runs: [
          { text: 'o. National days :   ' },
          { text: `${fmtNum(calc.national_holiday_rate_vnd)} VND x ${calc.total_national_holiday_days.toFixed(1)} day` }
        ]
      },
      calc.national_holiday_charge_vnd
    )
  }
  if (calc.total_overnight_nights > 0) {
    pushBodyRow(
      '',
      {
        spaceAfterTwip: 18,
        runs: [
          { text: 'o. Over night :   ' },
          { text: `${fmtNum(calc.overnight_rate_vnd)} VND x ${calc.total_overnight_nights} night` }
        ]
      },
      calc.overnight_charge_vnd
    )
  }

  pushBodyRow('', { spaceAfterTwip: 36, runs: [{ text: 'o. VETC ticket' }] }, calc.total_vetc_ex_vat_vnd)
  // Open white space before Subtotal A (matching printed paper without horizontal divider)
  pushBodyRow('', { spaceAfterTwip: 920, runs: [{ text: '' }] }, null)
  pushBodyRow('', { spaceAfterTwip: 16, runs: [{ text: 'o. Subtotal A:', bold: true, underline: true }] }, calc.subtotal_a_vnd, true, false)
  pushBodyRow('', { spaceAfterTwip: 16, runs: [{ text: `o. VAT ( ${calc.vat_percent}% )` }] }, calc.vat_amount_vnd)
  pushBodyRow('', { spaceAfterTwip: 16, runs: [{ text: 'o. Subtotal B:', bold: true, underline: true }] }, calc.subtotal_b_vnd, true)
  pushBodyRow('', { spaceAfterTwip: 24, runs: [{ text: 'o. Bridge toll and car parking fee :' }] }, calc.bridge_parking_acv_reimburse_vnd)
  pushBodyRow(
    '',
    { align: 'right', spaceAfterTwip: 20, runs: [{ text: 'TOTAL:', bold: true, underline: true, sizeHalfPt: 23 }] },
    calc.grand_total_vnd,
    true,
    false,
    true
  )

  const mainTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [c1, c2, c3, c4],
    defaultBorders: 'allSingle',
    rows: specRows
  })

  const sigCol = Math.floor(fullW / 4)
  const sigTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [sigCol, sigCol, sigCol, fullW - sigCol * 3],
    defaultBorders: 'none',
    rows: [
      {
        cells: [
          {
            widthDxa: sigCol,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 180, spaceAfterTwip: 10, runs: [{ text: "Customer's Signature", bold: true }] },
              { align: 'center', spaceAfterTwip: 760, runs: [{ text: 'Chữ ký của khách hàng', sizeHalfPt: 19 }] }
            ]
          },
          {
            widthDxa: sigCol,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 180, spaceAfterTwip: 10, runs: [{ text: 'Manager', bold: true }] },
              { align: 'center', spaceAfterTwip: 760, runs: [{ text: 'Giám đốc', sizeHalfPt: 19 }] }
            ]
          },
          {
            widthDxa: sigCol,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 180, spaceAfterTwip: 10, runs: [{ text: 'Chief Accountant', bold: true }] },
              { align: 'center', spaceAfterTwip: 700, runs: [{ text: 'Kế toán trưởng', sizeHalfPt: 19 }] },
              { align: 'center', runs: [{ text: terms.chief_accountant_name, bold: true }] }
            ]
          },
          {
            widthDxa: fullW - sigCol * 3,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 180, spaceAfterTwip: 10, runs: [{ text: 'Author', bold: true }] },
              { align: 'center', spaceAfterTwip: 700, runs: [{ text: 'Người lập', sizeHalfPt: 19 }] },
              { align: 'center', runs: [{ text: terms.author_name, bold: true }] }
            ]
          }
        ]
      }
    ]
  })

  return packDocxArchive(`${headerTbl}${titleParas}${mainTbl}${sigTbl}`, false)
}

export function buildDailyWorkingReportDocxBytes(
  terms: ContractBillingTermsDto,
  day: DailyActivityRowDto
): Uint8Array {
  const fullW = 15700
  const dmyParts = day.date_dmy.split('/')
  const dd = dmyParts[0] || ''
  const mm = dmyParts[1] || ''
  const yyyy = dmyParts[2] || ''

  const topHeaderTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [640, 5460, 4900, 4700],
    defaultBorders: 'none',
    rows: [
      {
        cells: [
          {
            widthDxa: 640,
            vAlign: 'center',
            padLeftTwip: 0,
            padRightTwip: 40,
            padTopTwip: 6,
            padBottomTwip: 14,
            paragraphs: [
              {
                spaceAfterTwip: 0,
                runs: [{ rawXml: companyLogoDrawingXml(34, 25, 202) }]
              }
            ]
          },
          {
            widthDxa: 5460,
            vAlign: 'center',
            padLeftTwip: 20,
            padTopTwip: 6,
            padBottomTwip: 14,
            paragraphs: [
              {
                spaceAfterTwip: 0,
                runs: [{ text: terms.vendor_company_en, bold: true, sizeHalfPt: 20 }]
              }
            ]
          },
          {
            widthDxa: 4900,
            vMerge: 'restart',
            vAlign: 'bottom',
            paragraphs: [
              { spaceAfterTwip: 24, runs: [{ text: 'Contract No. (Số hợp đồng):  ', sizeHalfPt: 19 }, { text: terms.cca_no || terms.contract_id, bold: true, sizeHalfPt: 20 }] },
              { spaceAfterTwip: 18, runs: [{ text: "Driver's name (Họ và tên lái xe):  ", sizeHalfPt: 19 }, { text: day.driver_name || terms.driver_name, bold: true, sizeHalfPt: 20 }] }
            ]
          },
          {
            widthDxa: 4700,
            vMerge: 'restart',
            vAlign: 'bottom',
            paragraphs: [
              { align: 'center', spaceAfterTwip: 12, runs: [{ text: 'DAILY WORKING REPORT', bold: true, sizeHalfPt: 25 }] },
              { align: 'center', spaceAfterTwip: 10, runs: [{ text: 'BÁO CÁO CÔNG VIỆC HÀNG NGÀY', bold: true, sizeHalfPt: 21 }] },
              { align: 'center', spaceAfterTwip: 10, runs: [{ text: '*************************', bold: true, sizeHalfPt: 18 }] },
              { align: 'center', spaceAfterTwip: 12, runs: [{ text: 'For Logitem Use (Phần nội bộ Cty)', bold: true, italic: true, sizeHalfPt: 19 }] }
            ]
          }
        ]
      },
      {
        cells: [
          {
            widthDxa: 6100,
            gridSpan: 2,
            vAlign: 'top',
            padLeftTwip: 0,
            padTopTwip: 6,
            paragraphs: [
              { spaceAfterTwip: 20, runs: [{ text: 'Date:   ', sizeHalfPt: 19 }, { text: `${dd} / ${mm} / ${yyyy}`, bold: true, underline: true, sizeHalfPt: 20 }] },
              { spaceAfterTwip: 18, runs: [{ text: "Company's name (Tên công ty):  ", sizeHalfPt: 19 }, { text: terms.customer_name, bold: true, sizeHalfPt: 20 }] },
              { spaceAfterTwip: 18, runs: [{ text: 'Type of car (Loại xe) :  ', sizeHalfPt: 19 }, { text: day.vehicle_model || terms.vehicle_model, bold: true, sizeHalfPt: 20 }] },
              {
                spaceAfterTwip: 18,
                runs: [
                  { text: 'Registered number (Biển đăng ký):  ', sizeHalfPt: 19 },
                  {
                    text: day.is_substitute_vehicle && day.plate_no && terms.plate_no && day.plate_no !== terms.plate_no
                      ? `${day.plate_no} (BU thay ${terms.plate_no})`
                      : (day.plate_no || terms.plate_no),
                    bold: true,
                    sizeHalfPt: 21
                  }
                ]
              }
            ]
          },
          {
            widthDxa: 4900,
            vMerge: 'continue',
            paragraphs: []
          },
          {
            widthDxa: 4700,
            vMerge: 'continue',
            paragraphs: []
          }
        ]
      }
    ]
  })

  const lw = [1750, 1750, 740, 740, 960, 960, 760, 1340, 1020, 1040]
  const leftWidth = lw.reduce((a, b) => a + b, 0)
  const effectiveLegs = day.legs.length
    ? day.legs
    : (day.distance_km > 0 || day.work_start_time
        ? [{
            leg_seq: 1,
            from_place: terms.schedule_label.split('-')[0]?.trim() || 'Hà Nội',
            to_place: terms.schedule_label.split('-').slice(-1)[0]?.trim() || 'Hà Nội',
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
          }]
        : [])

  const totalRowTarget = Math.max(13, effectiveLegs.length)
  const leftRows: DocxRowSpec[] = [
    {
      isHeader: true,
      cells: [
        { widthDxa: lw[0]! + lw[1]!, gridSpan: 2, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Route', bold: true, sizeHalfPt: 18 }] }, { align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Nơi đi', sizeHalfPt: 17 }] }] },
        { widthDxa: lw[2]! + lw[3]!, gridSpan: 2, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Working time', bold: true, sizeHalfPt: 18 }] }, { align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Thời gian làm việc', sizeHalfPt: 17 }] }] },
        { widthDxa: lw[4]! + lw[5]!, gridSpan: 2, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Indicator', bold: true, sizeHalfPt: 18 }] }, { align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Chỉ số KM', sizeHalfPt: 17 }] }] },
        { widthDxa: lw[6]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Total Km', bold: true, sizeHalfPt: 17 }] }, { align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Cự ly', sizeHalfPt: 17 }] }] },
        { widthDxa: lw[7]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Car parking, bridge toll fee, over night', bold: true, sizeHalfPt: 16 }] }, { align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Cầu phà, bến bãi,qua đêm', sizeHalfPt: 16 }] }] },
        { widthDxa: lw[8]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Note', bold: true, sizeHalfPt: 17 }] }, { align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Ghi chú', sizeHalfPt: 17 }] }] },
        { widthDxa: lw[9]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Signature', bold: true, sizeHalfPt: 17 }] }, { align: 'center', spaceAfterTwip: 4, runs: [{ text: 'Chữ ký', sizeHalfPt: 17 }] }] }
      ]
    },
    {
      isHeader: true,
      cells: [
        { widthDxa: lw[0]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'From(Từ)', bold: true, sizeHalfPt: 17 }] }] },
        { widthDxa: lw[1]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'To(Đến)', bold: true, sizeHalfPt: 17 }] }] },
        { widthDxa: lw[2]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'From (Từ)', bold: true, sizeHalfPt: 16 }] }] },
        { widthDxa: lw[3]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: 'To (Đến)', bold: true, sizeHalfPt: 16 }] }] },
        { widthDxa: lw[4]!, paragraphs: [{ align: 'center', spaceAfterTwip: 2, runs: [{ text: 'Start', bold: true, sizeHalfPt: 16 }] }, { align: 'center', spaceAfterTwip: 2, runs: [{ text: 'Bắt đầu', sizeHalfPt: 15 }] }] },
        { widthDxa: lw[5]!, paragraphs: [{ align: 'center', spaceAfterTwip: 2, runs: [{ text: 'End', bold: true, sizeHalfPt: 16 }] }, { align: 'center', spaceAfterTwip: 2, runs: [{ text: 'Kết thúc', sizeHalfPt: 15 }] }] },
        { widthDxa: lw[6]!, vMerge: 'continue', paragraphs: [] },
        { widthDxa: lw[7]!, vMerge: 'continue', paragraphs: [] },
        { widthDxa: lw[8]!, vMerge: 'continue', paragraphs: [] },
        { widthDxa: lw[9]!, vMerge: 'continue', paragraphs: [] }
      ]
    }
  ]

  for (let i = 0; i < totalRowTarget; i++) {
    const leg = effectiveLegs[i]
    if (leg) {
      const feeSum = (leg.parking_toll_fee_vnd || 0) + (leg.acv_airport_fee_vnd || 0) + (leg.vetc_ex_vat_vnd || 0)
      const dist = Math.max(0, (leg.odo_end_km || 0) - (leg.odo_start_km || 0))
      leftRows.push({
        heightTwip: 300,
        cells: [
          { widthDxa: lw[0]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: leg.from_place, sizeHalfPt: 17 }] }] },
          { widthDxa: lw[1]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: leg.to_place, sizeHalfPt: 17 }] }] },
          { widthDxa: lw[2]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: leg.start_time || ':', sizeHalfPt: 17 }] }] },
          { widthDxa: lw[3]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: leg.end_time || ':', sizeHalfPt: 17 }] }] },
          { widthDxa: lw[4]!, paragraphs: [{ align: 'right', spaceAfterTwip: 4, runs: [{ text: leg.odo_start_km ? fmtNum(leg.odo_start_km) : '', sizeHalfPt: 17 }] }] },
          { widthDxa: lw[5]!, paragraphs: [{ align: 'right', spaceAfterTwip: 4, runs: [{ text: leg.odo_end_km ? fmtNum(leg.odo_end_km) : '', sizeHalfPt: 17 }] }] },
          { widthDxa: lw[6]!, paragraphs: [{ align: 'right', spaceAfterTwip: 4, runs: [{ text: dist > 0 ? String(dist) : '', bold: true, sizeHalfPt: 17 }] }] },
          { widthDxa: lw[7]!, paragraphs: [{ align: 'right', spaceAfterTwip: 4, runs: [{ text: feeSum > 0 ? fmtNum(feeSum) : '', sizeHalfPt: 17 }] }] },
          { widthDxa: lw[8]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: leg.note || '', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[9]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: leg.passenger_signature || '', italic: true, sizeHalfPt: 16 }] }] }
        ]
      })
    } else {
      leftRows.push({
        heightTwip: 280,
        cells: [
          { widthDxa: lw[0]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] },
          { widthDxa: lw[1]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] },
          { widthDxa: lw[2]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: ':', sizeHalfPt: 17 }] }] },
          { widthDxa: lw[3]!, paragraphs: [{ align: 'center', spaceAfterTwip: 4, runs: [{ text: ':', sizeHalfPt: 17 }] }] },
          { widthDxa: lw[4]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] },
          { widthDxa: lw[5]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] },
          { widthDxa: lw[6]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] },
          { widthDxa: lw[7]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] },
          { widthDxa: lw[8]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] },
          { widthDxa: lw[9]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: '' }] }] }
        ]
      })
    }
  }

  const leftTblXml = tblXml({
    widthDxa: leftWidth,
    colWidthsDxa: lw,
    defaultBorders: 'allSingle',
    rows: leftRows
  })

  const rw = [2220, 2220]
  const isMonthly = !day.rental_pay_mode || day.rental_pay_mode.includes('MONTH')
  const isSpot = day.rental_pay_mode === 'SPOT'
  const isPayNow = day.rental_pay_mode === 'PAY_NOW'
  const isPayLater = day.rental_pay_mode === 'PAY_LATER'

  const rightBoxRows: DocxRowSpec[] = [
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: `Thuê tháng   ${isMonthly ? '☑' : '☐'}`, bold: true, sizeHalfPt: 17 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: `TT ngay   ${isPayNow ? '☑' : '☐'}`, bold: true, sizeHalfPt: 17 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: `Thuê lẻ         ${isSpot ? '☑' : '☐'}`, bold: true, sizeHalfPt: 17 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: `TT sau     ${isPayLater ? '☑' : '☐'}`, bold: true, sizeHalfPt: 17 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: 'Ghi Km · Bắt đầu', sizeHalfPt: 17 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ align: 'right', spaceAfterTwip: 6, runs: [{ text: `${day.odo_start_km ? fmtNum(day.odo_start_km) : ''}  km`, bold: true, sizeHalfPt: 17 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: 'Ghi Km · Kết thúc', sizeHalfPt: 17 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ align: 'right', spaceAfterTwip: 6, runs: [{ text: `${day.odo_end_km ? fmtNum(day.odo_end_km) : ''}  km`, bold: true, sizeHalfPt: 17 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: 'KM hoạt động (Tổng)', bold: true, sizeHalfPt: 17 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ align: 'right', spaceAfterTwip: 6, runs: [{ text: `${day.distance_km ? fmtNum(day.distance_km) : '0'}  km`, bold: true, sizeHalfPt: 18 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: 'Km lúc mua Nhiên liệu', sizeHalfPt: 16 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ align: 'right', spaceAfterTwip: 6, runs: [{ text: `${day.refuel_odo_km ? fmtNum(day.refuel_odo_km) : ''}  km`, sizeHalfPt: 17 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: 'Nơi mua nhiên liệu', sizeHalfPt: 16 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: day.refuel_station || '', sizeHalfPt: 16 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: 'Xăng', sizeHalfPt: 17 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ align: 'right', spaceAfterTwip: 6, runs: [{ text: `${day.fuel_gasoline_liters > 0 ? day.fuel_gasoline_liters : ''}  lít`, bold: day.fuel_gasoline_liters > 0, sizeHalfPt: 17 }] }] }] },
    { cells: [{ widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 6, runs: [{ text: 'Dầu', sizeHalfPt: 17 }] }] }, { widthDxa: rw[1]!, paragraphs: [{ align: 'right', spaceAfterTwip: 6, runs: [{ text: `${day.fuel_diesel_liters > 0 ? day.fuel_diesel_liters : ''}  lít`, bold: day.fuel_diesel_liters > 0, sizeHalfPt: 17 }] }] }] },
    { cells: [{ widthDxa: rw[0]! + rw[1]!, gridSpan: 2, paragraphs: [{ align: 'center', spaceAfterTwip: 6, runs: [{ text: 'Kiểm tra hàng ngày', bold: true, sizeHalfPt: 18 }] }] }] }
  ]

  for (const [leftItem, rightItem] of BILLING_CHECKLIST_16_PAIRS) {
    const lOk = day.checklist?.[leftItem.key] !== false
    const rOk = day.checklist?.[rightItem.key] !== false
    rightBoxRows.push({
      cells: [
        { widthDxa: rw[0]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: `${lOk ? '☑' : '☐'}  ${leftItem.vi}`, sizeHalfPt: 16 }] }] },
        { widthDxa: rw[1]!, paragraphs: [{ spaceAfterTwip: 4, runs: [{ text: `${rOk ? '☑' : '☐'}  ${rightItem.vi}`, sizeHalfPt: 16 }] }] }
      ]
    })
  }

  const rightTblXml = tblXml({
    widthDxa: 4440,
    colWidthsDxa: rw,
    defaultBorders: 'allSingle',
    rows: rightBoxRows
  })

  const splitWrapperXml = `<w:tbl>
    <w:tblPr>
      <w:tblW w:w="${fullW}" w:type="dxa"/>
      <w:tblLayout w:type="fixed"/>
      <w:tblBorders>
        <w:top w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:bottom w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>
        <w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>
      </w:tblBorders>
    </w:tblPr>
    <w:tblGrid>
      <w:gridCol w:w="${leftWidth}"/>
      <w:gridCol w:w="200"/>
      <w:gridCol w:w="4440"/>
    </w:tblGrid>
    <w:tr>
      <w:tc><w:tcPr><w:tcW w:w="${leftWidth}" w:type="dxa"/></w:tcPr>${leftTblXml}<w:p/></w:tc>
      <w:tc><w:tcPr><w:tcW w:w="200" w:type="dxa"/></w:tcPr><w:p/></w:tc>
      <w:tc><w:tcPr><w:tcW w:w="4440" w:type="dxa"/></w:tcPr>${rightTblXml}<w:p/></w:tc>
    </w:tr>
  </w:tbl>`

  const supportParas = [
    pXml({
      spaceBeforeTwip: 40,
      spaceAfterTwip: 12,
      runs: [{ text: 'For any queries or complaints, please kindly call Japanese customer support   Mr. Ohno (Tel: 0909 867 725)   Ms. Trang (Tel: 0915 006 689)', italic: true, sizeHalfPt: 17 }]
    }),
    pXml({
      spaceAfterTwip: 60,
      runs: [{ text: 'Ms. Iwasaki (Tel: 0913 186 955) or our Operator: 0915 809 188 (Ha noi), Tel: 0913 021 239 (Hai Phong) .', italic: true, sizeHalfPt: 17 }]
    })
  ].join('')

  const sigTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [7850, 7850],
    defaultBorders: 'none',
    rows: [
      {
        cells: [
          {
            widthDxa: 7850,
            paragraphs: [
              { align: 'center', spaceAfterTwip: 420, runs: [{ text: "Driver's Signature (Lái xe ký)", bold: true, sizeHalfPt: 20 }] },
              { align: 'center', runs: [{ text: day.driver_signed ? (day.driver_name || terms.driver_name) : '', italic: true, sizeHalfPt: 19 }] }
            ]
          },
          {
            widthDxa: 7850,
            paragraphs: [
              { align: 'center', spaceAfterTwip: 420, runs: [{ text: "Operator's signature (Điều hành ký)", bold: true, sizeHalfPt: 20 }] },
              { align: 'center', runs: [{ text: day.operator_signed ? '✓ Điều hành đã kiểm tra' : '', italic: true, sizeHalfPt: 19 }] }
            ]
          }
        ]
      }
    ]
  })

  return packDocxArchive(`${topHeaderTbl}${splitWrapperXml}${supportParas}${sigTbl}`, true)
}
