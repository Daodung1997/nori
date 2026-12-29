/**
 * OpenXML (.docx) Report Template Builders for the 2 Image-Based Reference Templates:
 * 1. `REQUEST OF PAYMENT / GIẤY YÊU CẦU THANH TOÁN` (`IMG_20261228_110004.jpg` — A4 Portrait)
 * 2. `DAILY WORKING REPORT / BÁO CÁO CÔNG VIỆC HÀNG NGÀY` (`IMG_20261228_110042.jpg` — A4 Landscape)
 *
 * Strictly calibrated to A4 printable bounds:
 * - Portrait printable area: `10,506 × 15,838` dxa (`fullW = 10,460` dxa)
 * - Landscape printable area: `15,838 × 11,106` dxa (`fullW = 15,760` dxa)
 */

import {
  companyLogoDrawingXml,
  packDocxArchive,
  pXml,
  tblXml,
  triggerDocxDownload,
  type DocxBorderSet,
  type DocxParaSpec,
  type DocxRowSpec,
  type DocxTabStopSpec
} from '~/lib/docxCoreXml'
import {
  BILLING_CHECKLIST_16_PAIRS,
  type BillingStatementBundleDto,
  type ContractBillingTermsDto,
  type DailyActivityRowDto
} from '~/types/billingReports'

export { triggerDocxDownload }

const DEFAULT_VENDOR_ADDRESS =
  'Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam'
const DEFAULT_VENDOR_TEL_FAX =
  'Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133'

function fmtNum(val: number): string {
  return Math.round(val || 0).toLocaleString('en-US')
}

export function buildPaymentRequestDocxBytes(bundle: BillingStatementBundleDto): Uint8Array {
  const terms = bundle.contract_rop_terms || bundle.terms
  const banks = bundle.bank_accounts || []
  const calc = bundle.contract_rop_calculation || bundle.calculation
  const fuelBasisKm = calc.monthly_km_quota > 0 ? calc.monthly_km_quota : calc.total_actual_km
  const fullW = 10460

  const vendorAddr = terms.vendor_address?.trim() || DEFAULT_VENDOR_ADDRESS
  const vendorTel = terms.vendor_tel_fax?.trim() || DEFAULT_VENDOR_TEL_FAX

  const leftAddressAndBanksParas: DocxParaSpec[] = [
    { spaceAfterTwip: 6, lineTwip: 206, runs: [{ text: vendorAddr, sizeHalfPt: 17 }] },
    { spaceAfterTwip: 14, lineTwip: 206, runs: [{ text: vendorTel, sizeHalfPt: 17 }] }
  ]
  for (const bk of banks) {
    leftAddressAndBanksParas.push(
      { spaceAfterTwip: 2, lineTwip: 198, runs: [{ text: bk.bank_line, bold: true, sizeHalfPt: 16 }] },
      { spaceAfterTwip: 8, lineTwip: 198, indentLeftTwip: 100, runs: [{ text: bk.account_line, sizeHalfPt: 16 }] }
    )
  }

  const headerTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [700, 6260, 3500],
    defaultBorders: 'none',
    defaultCellPad: { top: 6, bottom: 6, left: 10, right: 25 },
    rows: [
      {
        cells: [
          {
            widthDxa: 700,
            vAlign: 'center',
            padLeftTwip: 0,
            padRightTwip: 30,
            padTopTwip: 4,
            padBottomTwip: 10,
            paragraphs: [
              {
                spaceAfterTwip: 0,
                lineTwip: 220,
                runs: [{ rawXml: companyLogoDrawingXml(38, 28, 101) }]
              }
            ]
          },
          {
            widthDxa: 6260,
            vAlign: 'center',
            padLeftTwip: 10,
            padTopTwip: 4,
            padBottomTwip: 10,
            paragraphs: [
              {
                spaceAfterTwip: 8,
                lineTwip: 220,
                runs: [{ text: terms.vendor_company_en, bold: true, sizeHalfPt: 20 }]
              },
              {
                spaceAfterTwip: 0,
                lineTwip: 210,
                runs: [{ text: terms.vendor_company_vi, bold: true, sizeHalfPt: 18 }]
              }
            ]
          },
          {
            widthDxa: 3500,
            vMerge: 'restart',
            vAlign: 'top',
            padLeftTwip: 60,
            padRightTwip: 0,
            paragraphs: [
              {
                spaceAfterTwip: 24,
                lineTwip: 224,
                runs: [
                  { text: 'No/ Số CCA:  ', sizeHalfPt: 19 },
                  { text: terms.cca_no || terms.contract_id, bold: true, sizeHalfPt: 20 }
                ]
              },
              {
                spaceAfterTwip: 36,
                lineTwip: 224,
                runs: [
                  { text: 'Date/NT:       ', sizeHalfPt: 19 },
                  { text: calc.billing_month_display, bold: true, sizeHalfPt: 20 }
                ]
              },
              { spaceAfterTwip: 12, lineTwip: 220, runs: [{ text: 'To/ Gửi:', sizeHalfPt: 19 }] },
              {
                spaceAfterTwip: 18,
                lineTwip: 240,
                indentLeftTwip: 60,
                runs: [{ text: terms.customer_name, bold: true, sizeHalfPt: 22 }]
              }
            ]
          }
        ]
      },
      {
        cells: [
          {
            widthDxa: 6960,
            gridSpan: 2,
            vAlign: 'top',
            padLeftTwip: 0,
            padTopTwip: 4,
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
      keepNext: true,
      spaceBeforeTwip: 76,
      spaceAfterTwip: 12,
      lineTwip: 260,
      runs: [{ text: 'REQUEST OF PAYMENT', bold: true, sizeHalfPt: 29 }]
    }),
    pXml({
      align: 'center',
      keepNext: true,
      spaceAfterTwip: 80,
      lineTwip: 236,
      runs: [{ text: 'GIẤY YÊU CẦU THANH TOÁN', bold: true, sizeHalfPt: 24 }]
    })
  ].join('')

  const c1 = 1260
  const c2 = 6700
  const c3 = 600
  const c4 = 1900
  const vndLeftBorders: DocxBorderSet = { top: 'none', bottom: 'none', left: 'single', right: 'none' }
  const amtRightBorders: DocxBorderSet = { top: 'none', bottom: 'none', left: 'none', right: 'single' }

  const hdrBorders: DocxBorderSet = { top: 'single', bottom: 'single', left: 'single', right: 'single' }
  const specRows: DocxRowSpec[] = [
    {
      isHeader: true,
      cells: [
        {
          widthDxa: c1,
          vAlign: 'center',
          borders: hdrBorders,
          paragraphs: [
            { align: 'center', spaceAfterTwip: 4, lineTwip: 216, runs: [{ text: 'Date', sizeHalfPt: 20 }] },
            { align: 'center', spaceAfterTwip: 4, lineTwip: 210, runs: [{ text: 'Ngày, tháng', sizeHalfPt: 18 }] }
          ]
        },
        {
          widthDxa: c2,
          vAlign: 'center',
          borders: hdrBorders,
          paragraphs: [
            { align: 'center', spaceAfterTwip: 4, lineTwip: 216, runs: [{ text: 'Specifications', sizeHalfPt: 20 }] },
            { align: 'center', spaceAfterTwip: 4, lineTwip: 210, runs: [{ text: 'Nội dung chi tiết', sizeHalfPt: 18 }] }
          ]
        },
        {
          widthDxa: c3 + c4,
          gridSpan: 2,
          vAlign: 'center',
          borders: hdrBorders,
          paragraphs: [
            { align: 'center', spaceAfterTwip: 4, lineTwip: 216, runs: [{ text: 'Amount', sizeHalfPt: 20 }] },
            { align: 'center', spaceAfterTwip: 4, lineTwip: 210, runs: [{ text: 'Tổng cộng', sizeHalfPt: 18 }] }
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
    rowHeightTwip?: number
  ): void {
    const tEdge: 'none' | 'single' = topSingle ? 'single' : 'none'
    const bEdge: 'none' | 'single' | 'double' = bottomDouble ? 'double' : 'none'
    const normalizedSpecPara: DocxParaSpec = {
      spaceAfterTwip: 6,
      lineTwip: 220,
      ...specPara
    }
    specRows.push({
      heightTwip: rowHeightTwip,
      cells: [
        {
          widthDxa: c1,
          noWrap: true,
          borders: { top: tEdge, bottom: bEdge, left: 'single', right: 'single' },
          paragraphs: [
            {
              align: 'center',
              spaceAfterTwip: 6,
              lineTwip: 220,
              runs: dateTxt ? [{ text: dateTxt, sizeHalfPt: 19 }] : []
            }
          ]
        },
        {
          widthDxa: c2,
          borders: { top: tEdge, bottom: bEdge, left: 'single', right: 'single' },
          paragraphs: [normalizedSpecPara]
        },
        {
          widthDxa: c3,
          noWrap: true,
          padRightTwip: 20,
          borders: amountVal === null
            ? { ...vndLeftBorders, top: tEdge, bottom: bEdge }
            : { top: tEdge, bottom: bEdge, left: 'single', right: 'none' },
          paragraphs: [
            {
              align: 'left',
              spaceAfterTwip: 6,
              lineTwip: 220,
              runs: amountVal === null ? [] : [{ text: 'VND', sizeHalfPt: 19 }]
            }
          ]
        },
        {
          widthDxa: c4,
          noWrap: true,
          padLeftTwip: 20,
          borders: amountVal === null
            ? { ...amtRightBorders, top: tEdge, bottom: bEdge }
            : { top: tEdge, bottom: bEdge, left: 'none', right: 'single' },
          paragraphs: [
            {
              align: 'right',
              spaceAfterTwip: 6,
              lineTwip: 220,
              runs: amountVal === null
                ? []
                : [{ text: fmtNum(amountVal), bold: boldAmt, sizeHalfPt: bottomDouble ? 21 : 19 }]
            }
          ]
        }
      ]
    })
  }

  pushBodyRow(
    '',
    {
      align: 'center',
      spaceBeforeTwip: 24,
      spaceAfterTwip: 80,
      runs: [{ text: 'CAR RENTAL CHARGE', bold: true, underline: true, sizeHalfPt: 21 }]
    },
    null,
    false,
    true
  )
  pushBodyRow(
    '',
    {
      align: 'center',
      spaceAfterTwip: 14,
      runs: [{ text: `${terms.vehicle_model}  ${terms.plate_no}`.trim(), bold: true, underline: true, sizeHalfPt: 21 }]
    },
    null
  )
  pushBodyRow(
    calc.billing_month_display,
    { runs: [{ text: `schedule : ${terms.schedule_label}`, sizeHalfPt: 19 }] },
    null
  )
  pushBodyRow(
    '',
    { runs: [{ text: 'o. Payment as contract per day', sizeHalfPt: 19 }] },
    calc.base_monthly_fee_vnd
  )

  // Right-aligned formula bracket inside Specifications column (`6700 - 130 = 6570` inner dxa)
  pushBodyRow(
    '',
    {
      tabStops: [{ posTwip: 6520, val: 'right' }],
      runs: [
        { text: 'o. Fuel charge', sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        {
          text: `[(${fmtNum(fuelBasisKm)} km x ${calc.fuel_norm_l_per_100km}/100) x ${fmtNum(calc.fuel_price_ex_vat_vnd)} `,
          sizeHalfPt: 19
        },
        { text: 'VND', italic: true, sizeHalfPt: 19 },
        { text: ']', sizeHalfPt: 19 }
      ]
    },
    calc.fuel_charge_vnd
  )

  const fuelLabel = calc.fuel_type.toUpperCase() === 'DIESEL' ? 'diesel' : 'gasoline'
  const fuelSubTabs: DocxTabStopSpec[] = [
    { posTwip: 3500, val: 'right' },
    { posTwip: 3680, val: 'left' }
  ]

  pushBodyRow(
    '',
    {
      indentLeftTwip: 380,
      spaceAfterTwip: 4,
      tabStops: fuelSubTabs,
      runs: [
        { text: calc.monthly_km_quota > 0 ? 'Km contract' : 'Km actual trips', italic: true, sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: fmtNum(fuelBasisKm), sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: 'km', sizeHalfPt: 19 }
      ]
    },
    null
  )
  pushBodyRow(
    '',
    {
      indentLeftTwip: 380,
      spaceAfterTwip: 4,
      tabStops: fuelSubTabs,
      runs: [
        { text: 'Norm', italic: true, sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: String(calc.fuel_norm_l_per_100km), sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: 'L/100km', sizeHalfPt: 19 }
      ]
    },
    null
  )
  pushBodyRow(
    '',
    {
      indentLeftTwip: 380,
      spaceAfterTwip: 4,
      tabStops: fuelSubTabs,
      runs: [
        { text: 'Consumtion fuel', italic: true, sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: String(calc.fuel_consumption_liters), sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: 'L/month', sizeHalfPt: 19 }
      ]
    },
    null
  )
  pushBodyRow(
    '',
    {
      indentLeftTwip: 80,
      spaceAfterTwip: 10,
      tabStops: fuelSubTabs,
      runs: [
        { text: `Fuel price on ${calc.billing_month_display.replace('-', '.')}`, sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: fmtNum(calc.fuel_price_ex_vat_vnd), sizeHalfPt: 19 },
        { tab: true, sizeHalfPt: 19 },
        { text: `VND/L (${fuelLabel})`, sizeHalfPt: 19 }
      ]
    },
    null
  )

  const rateTabs: DocxTabStopSpec[] = [
    { posTwip: 3650, val: 'right' },
    { posTwip: 3960, val: 'center' },
    { posTwip: 4720, val: 'right' },
    { posTwip: 4880, val: 'left' }
  ]

  function pushRateRow(
    label: string,
    rateVnd: number,
    qtyStr: string,
    unitStr: string,
    amountVnd: number,
    boldQty = false
  ): void {
    pushBodyRow(
      '',
      {
        tabStops: rateTabs,
        runs: [
          { text: label, sizeHalfPt: 19 },
          { tab: true, sizeHalfPt: 19 },
          { text: `${fmtNum(rateVnd)} VND`, sizeHalfPt: 19 },
          { tab: true, sizeHalfPt: 19 },
          { text: 'x', sizeHalfPt: 19 },
          { tab: true, sizeHalfPt: 19 },
          { text: qtyStr, bold: boldQty, sizeHalfPt: 19 },
          { tab: true, sizeHalfPt: 19 },
          { text: unitStr, sizeHalfPt: 19 }
        ]
      },
      amountVnd
    )
  }

  pushRateRow(
    'o. Over time :',
    calc.overtime_hourly_rate_vnd,
    calc.total_overtime_hours.toFixed(2),
    'h',
    calc.overtime_charge_vnd,
    true
  )

  if (calc.excess_km > 0) {
    pushRateRow(
      'o. Over distance :',
      calc.excess_km_rate_vnd,
      fmtNum(calc.excess_km),
      'km',
      calc.excess_km_charge_vnd
    )
  }
  if (calc.total_sunday_sub_days > 0) {
    pushRateRow(
      'o. Sunday & substitute :',
      calc.sunday_sub_day_rate_vnd,
      calc.total_sunday_sub_days.toFixed(1),
      'day',
      calc.sunday_sub_charge_vnd
    )
  }
  if (calc.total_national_holiday_days > 0) {
    pushRateRow(
      'o. National days :',
      calc.national_holiday_rate_vnd,
      calc.total_national_holiday_days.toFixed(1),
      'day',
      calc.national_holiday_charge_vnd
    )
  }
  if (calc.total_overnight_nights > 0) {
    pushRateRow(
      'o. Over night :',
      calc.overnight_rate_vnd,
      String(calc.total_overnight_nights),
      'night',
      calc.overnight_charge_vnd
    )
  }

  pushBodyRow('', { spaceAfterTwip: 14, runs: [{ text: 'o. VETC ticket', sizeHalfPt: 19 }] }, calc.total_vetc_ex_vat_vnd)

  // Adaptive open white space before Subtotal A (matches printed paper while guaranteeing 1-page Portrait A4 fit)
  const extraSurchargeCount = [
    calc.excess_km > 0,
    calc.total_sunday_sub_days > 0,
    calc.total_national_holiday_days > 0,
    calc.total_overnight_nights > 0
  ].filter(Boolean).length
  const extraBankCount = Math.max(0, banks.length - 3)
  const spacerHeightTwip = Math.max(240, 960 - extraSurchargeCount * 190 - extraBankCount * 90)

  pushBodyRow(
    '',
    { spaceAfterTwip: 0, lineTwip: 120, runs: [{ text: '' }] },
    null,
    false,
    false,
    false,
    spacerHeightTwip
  )
  pushBodyRow(
    '',
    { runs: [{ text: 'o. Subtotal A:', bold: true, underline: true, sizeHalfPt: 19 }] },
    calc.subtotal_a_vnd,
    true,
    false
  )
  pushBodyRow(
    '',
    { runs: [{ text: `o. VAT ( ${calc.vat_percent}% )`, sizeHalfPt: 19 }] },
    calc.vat_amount_vnd
  )
  pushBodyRow(
    '',
    { runs: [{ text: 'o. Subtotal B:', bold: true, underline: true, sizeHalfPt: 19 }] },
    calc.subtotal_b_vnd,
    true
  )
  pushBodyRow(
    '',
    { spaceAfterTwip: 14, runs: [{ text: 'o. Bridge toll and car parking fee :', sizeHalfPt: 19 }] },
    calc.bridge_parking_acv_reimburse_vnd
  )
  pushBodyRow(
    '',
    { align: 'right', spaceAfterTwip: 12, runs: [{ text: 'TOTAL:', bold: true, underline: true, sizeHalfPt: 21 }] },
    calc.grand_total_vnd,
    true,
    false,
    true
  )

  const mainTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [c1, c2, c3, c4],
    defaultBorders: 'allSingle',
    defaultCellPad: { top: 14, bottom: 14, left: 65, right: 65 },
    rows: specRows
  })

  const sigCol = Math.floor(fullW / 4) // 2615 * 4 = 10460
  const sigGapTwip = extraSurchargeCount >= 3 ? 520 : 660
  const sigTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [sigCol, sigCol, sigCol, fullW - sigCol * 3],
    defaultBorders: 'none',
    defaultCellPad: { top: 8, bottom: 4, left: 20, right: 20 },
    rows: [
      {
        cells: [
          {
            widthDxa: sigCol,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 140, spaceAfterTwip: 6, lineTwip: 216, runs: [{ text: "Customer's Signature", bold: true, sizeHalfPt: 19 }] },
              { align: 'center', spaceAfterTwip: sigGapTwip, lineTwip: 210, runs: [{ text: 'Chữ ký của khách hàng', sizeHalfPt: 18 }] }
            ]
          },
          {
            widthDxa: sigCol,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 140, spaceAfterTwip: 6, lineTwip: 216, runs: [{ text: 'Manager', bold: true, sizeHalfPt: 19 }] },
              { align: 'center', spaceAfterTwip: sigGapTwip, lineTwip: 210, runs: [{ text: 'Giám đốc', sizeHalfPt: 18 }] }
            ]
          },
          {
            widthDxa: sigCol,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 140, spaceAfterTwip: 6, lineTwip: 216, runs: [{ text: 'Chief Accountant', bold: true, sizeHalfPt: 19 }] },
              { align: 'center', spaceAfterTwip: sigGapTwip, lineTwip: 210, runs: [{ text: 'Kế toán trưởng', sizeHalfPt: 18 }] },
              { align: 'center', spaceAfterTwip: 0, lineTwip: 216, runs: [{ text: terms.chief_accountant_name, bold: true, sizeHalfPt: 19 }] }
            ]
          },
          {
            widthDxa: fullW - sigCol * 3,
            paragraphs: [
              { align: 'center', spaceBeforeTwip: 140, spaceAfterTwip: 6, lineTwip: 216, runs: [{ text: 'Author', bold: true, sizeHalfPt: 19 }] },
              { align: 'center', spaceAfterTwip: sigGapTwip, lineTwip: 210, runs: [{ text: 'Người lập', sizeHalfPt: 18 }] },
              { align: 'center', spaceAfterTwip: 0, lineTwip: 216, runs: [{ text: terms.author_name, bold: true, sizeHalfPt: 19 }] }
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
  const lw = [1740, 1740, 820, 820, 960, 960, 760, 1320, 1000, 1040] // sum = 11,160 dxa
  const leftWidth = lw.reduce((a, b) => a + b, 0)
  const gapWidth = 160
  const rw = [2340, 2100] // sum = 4,440 dxa
  const rightWidth = rw[0]! + rw[1]!
  const fullW = leftWidth + gapWidth + rightWidth // 15,760 dxa (inside 15,838 dxa Landscape printable width)

  const dmyParts = day.date_dmy.split('/')
  const dd = dmyParts[0] || ''
  const mm = dmyParts[1] || ''
  const yyyy = dmyParts[2] || ''

  const topHeaderTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [580, 6520, 4060, gapWidth, rightWidth],
    defaultBorders: 'none',
    defaultCellPad: { top: 4, bottom: 4, left: 10, right: 20 },
    rows: [
      {
        cells: [
          {
            widthDxa: 580,
            vAlign: 'center',
            padLeftTwip: 0,
            padRightTwip: 24,
            padTopTwip: 2,
            padBottomTwip: 8,
            paragraphs: [{ spaceAfterTwip: 0, lineTwip: 208, runs: [{ rawXml: companyLogoDrawingXml(32, 24, 202) }] }]
          },
          {
            widthDxa: 6520,
            vAlign: 'center',
            padLeftTwip: 8,
            padTopTwip: 2,
            padBottomTwip: 8,
            paragraphs: [{ spaceAfterTwip: 0, lineTwip: 210, runs: [{ text: terms.vendor_company_en, bold: true, sizeHalfPt: 19 }] }]
          },
          {
            widthDxa: 4060,
            vMerge: 'restart',
            vAlign: 'bottom',
            padBottomTwip: 10,
            paragraphs: [
              { spaceAfterTwip: 14, lineTwip: 210, runs: [{ text: 'Contract No. (Số hợp đồng):  ', sizeHalfPt: 18 }, { text: terms.cca_no || terms.contract_id, bold: true, sizeHalfPt: 19 }] },
              { spaceAfterTwip: 6, lineTwip: 210, runs: [{ text: "Driver's name (Họ và tên lái xe):  ", sizeHalfPt: 18 }, { text: day.driver_name || terms.driver_name, bold: true, sizeHalfPt: 19 }] }
            ]
          },
          { widthDxa: gapWidth, vMerge: 'restart', paragraphs: [] },
          {
            widthDxa: rightWidth,
            vMerge: 'restart',
            vAlign: 'bottom',
            padLeftTwip: 0,
            padRightTwip: 0,
            padBottomTwip: 8,
            paragraphs: [
              { align: 'center', spaceAfterTwip: 6, lineTwip: 224, runs: [{ text: 'DAILY WORKING REPORT', bold: true, sizeHalfPt: 23 }] },
              { align: 'center', spaceAfterTwip: 6, lineTwip: 208, runs: [{ text: 'BÁO CÁO CÔNG VIỆC HÀNG NGÀY', bold: true, sizeHalfPt: 19 }] },
              { align: 'center', spaceAfterTwip: 4, lineTwip: 190, runs: [{ text: '*************************', bold: true, sizeHalfPt: 16 }] },
              { align: 'center', spaceAfterTwip: 4, lineTwip: 202, runs: [{ text: 'For Logitem Use (Phần nội bộ Cty)', bold: true, italic: true, sizeHalfPt: 18 }] }
            ]
          }
        ]
      },
      {
        cells: [
          {
            widthDxa: 7100,
            gridSpan: 2,
            vAlign: 'top',
            padLeftTwip: 0,
            padTopTwip: 2,
            padBottomTwip: 10,
            paragraphs: [
              { spaceAfterTwip: 10, lineTwip: 208, runs: [{ text: 'Date:   ', sizeHalfPt: 18 }, { text: `${dd} / ${mm} / ${yyyy}`, bold: true, underline: true, sizeHalfPt: 19 }] },
              { spaceAfterTwip: 10, lineTwip: 208, runs: [{ text: "Company's name (Tên công ty):  ", sizeHalfPt: 18 }, { text: terms.customer_name, bold: true, sizeHalfPt: 19 }] },
              { spaceAfterTwip: 10, lineTwip: 208, runs: [{ text: 'Type of car (Loại xe) :  ', sizeHalfPt: 18 }, { text: day.vehicle_model || terms.vehicle_model, bold: true, sizeHalfPt: 19 }] },
              {
                spaceAfterTwip: 6,
                lineTwip: 208,
                runs: [
                  { text: 'Registered number (Biển đăng ký):  ', sizeHalfPt: 18 },
                  {
                    text: day.is_substitute_vehicle && day.plate_no && terms.plate_no && day.plate_no !== terms.plate_no
                      ? `${day.plate_no} (BU thay ${terms.plate_no})`
                      : (day.plate_no || terms.plate_no),
                    bold: true,
                    sizeHalfPt: 19
                  }
                ]
              }
            ]
          },
          { widthDxa: 4060, vMerge: 'continue', paragraphs: [] },
          { widthDxa: gapWidth, vMerge: 'continue', paragraphs: [] },
          { widthDxa: rightWidth, vMerge: 'continue', paragraphs: [] }
        ]
      }
    ]
  })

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
        { widthDxa: lw[0]! + lw[1]!, gridSpan: 2, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 2, lineTwip: 198, runs: [{ text: 'Route', bold: true, sizeHalfPt: 17 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 192, runs: [{ text: 'Nơi đi', sizeHalfPt: 16 }] }] },
        { widthDxa: lw[2]! + lw[3]!, gridSpan: 2, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 2, lineTwip: 198, runs: [{ text: 'Working time', bold: true, sizeHalfPt: 17 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 192, runs: [{ text: 'Thời gian làm việc', sizeHalfPt: 15 }] }] },
        { widthDxa: lw[4]! + lw[5]!, gridSpan: 2, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 2, lineTwip: 198, runs: [{ text: 'Indicator', bold: true, sizeHalfPt: 17 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 192, runs: [{ text: 'Chỉ số KM', sizeHalfPt: 16 }] }] },
        { widthDxa: lw[6]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 2, lineTwip: 196, runs: [{ text: 'Total Km', bold: true, sizeHalfPt: 16 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 192, runs: [{ text: 'Cự ly', sizeHalfPt: 16 }] }] },
        { widthDxa: lw[7]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 2, lineTwip: 192, runs: [{ text: 'Car parking, bridge toll fee, over night', bold: true, sizeHalfPt: 15 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 190, runs: [{ text: 'Cầu phà, bến bãi,qua đêm', sizeHalfPt: 15 }] }] },
        { widthDxa: lw[8]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 2, lineTwip: 196, runs: [{ text: 'Note', bold: true, sizeHalfPt: 16 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 192, runs: [{ text: 'Ghi chú', sizeHalfPt: 16 }] }] },
        { widthDxa: lw[9]!, vMerge: 'restart', vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 2, lineTwip: 196, runs: [{ text: 'Signature', bold: true, sizeHalfPt: 16 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 192, runs: [{ text: 'Chữ ký', sizeHalfPt: 16 }] }] }
      ]
    },
    {
      isHeader: true,
      cells: [
        { widthDxa: lw[0]!, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 196, runs: [{ text: 'From (Từ)', bold: true, sizeHalfPt: 16 }] }] },
        { widthDxa: lw[1]!, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 196, runs: [{ text: 'To (Đến)', bold: true, sizeHalfPt: 16 }] }] },
        { widthDxa: lw[2]!, vAlign: 'center', padLeftTwip: 20, padRightTwip: 20, paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 194, runs: [{ text: 'From (Từ)', bold: true, sizeHalfPt: 15 }] }] },
        { widthDxa: lw[3]!, vAlign: 'center', padLeftTwip: 20, padRightTwip: 20, paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 194, runs: [{ text: 'To (Đến)', bold: true, sizeHalfPt: 15 }] }] },
        { widthDxa: lw[4]!, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 190, runs: [{ text: 'Start', bold: true, sizeHalfPt: 15 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 186, runs: [{ text: 'Bắt đầu', sizeHalfPt: 14 }] }] },
        { widthDxa: lw[5]!, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 190, runs: [{ text: 'End', bold: true, sizeHalfPt: 15 }] }, { align: 'center', spaceAfterTwip: 0, lineTwip: 186, runs: [{ text: 'Kết thúc', sizeHalfPt: 14 }] }] },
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
        heightTwip: 265,
        cells: [
          { widthDxa: lw[0]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: leg.from_place, sizeHalfPt: 16 }] }] },
          { widthDxa: lw[1]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: leg.to_place, sizeHalfPt: 16 }] }] },
          { widthDxa: lw[2]!, vAlign: 'center', noWrap: true, padLeftTwip: 20, padRightTwip: 20, paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: leg.start_time || ':', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[3]!, vAlign: 'center', noWrap: true, padLeftTwip: 20, padRightTwip: 20, paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: leg.end_time || ':', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[4]!, vAlign: 'center', noWrap: true, paragraphs: [{ align: 'right', spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: leg.odo_start_km ? fmtNum(leg.odo_start_km) : '', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[5]!, vAlign: 'center', noWrap: true, paragraphs: [{ align: 'right', spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: leg.odo_end_km ? fmtNum(leg.odo_end_km) : '', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[6]!, vAlign: 'center', noWrap: true, paragraphs: [{ align: 'right', spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: dist > 0 ? String(dist) : '', bold: true, sizeHalfPt: 16 }] }] },
          { widthDxa: lw[7]!, vAlign: 'center', noWrap: true, paragraphs: [{ align: 'right', spaceAfterTwip: 0, lineTwip: 202, runs: [{ text: feeSum > 0 ? fmtNum(feeSum) : '', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[8]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: leg.note || '', sizeHalfPt: 15 }] }] },
          { widthDxa: lw[9]!, vAlign: 'center', paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: leg.passenger_signature || '', italic: true, sizeHalfPt: 15 }] }] }
        ]
      })
    } else {
      leftRows.push({
        heightTwip: 255,
        cells: [
          { widthDxa: lw[0]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] },
          { widthDxa: lw[1]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] },
          { widthDxa: lw[2]!, padLeftTwip: 20, padRightTwip: 20, paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: ':', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[3]!, padLeftTwip: 20, padRightTwip: 20, paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: ':', sizeHalfPt: 16 }] }] },
          { widthDxa: lw[4]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] },
          { widthDxa: lw[5]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] },
          { widthDxa: lw[6]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] },
          { widthDxa: lw[7]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] },
          { widthDxa: lw[8]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] },
          { widthDxa: lw[9]!, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: '' }] }] }
        ]
      })
    }
  }

  const leftTblXml = tblXml({
    widthDxa: leftWidth,
    colWidthsDxa: lw,
    defaultBorders: 'allSingle',
    defaultCellPad: { top: 10, bottom: 10, left: 40, right: 40 },
    rows: leftRows
  })

  const isMonthly = !day.rental_pay_mode || day.rental_pay_mode.includes('MONTH')
  const isSpot = day.rental_pay_mode === 'SPOT'
  const isPayNow = day.rental_pay_mode === 'PAY_NOW'
  const isPayLater = day.rental_pay_mode === 'PAY_LATER'

  function rightKvRow(leftTxt: string, rightTxt: string, boldLeft = false, boldRight = false): DocxRowSpec {
    return {
      heightTwip: 232,
      cells: [
        {
          widthDxa: rw[0]!,
          vAlign: 'center',
          paragraphs: [{ spaceAfterTwip: 0, lineTwip: 198, runs: [{ text: leftTxt, bold: boldLeft, sizeHalfPt: 16 }] }]
        },
        {
          widthDxa: rw[1]!,
          vAlign: 'center',
          paragraphs: [{ align: 'right', spaceAfterTwip: 0, lineTwip: 198, runs: [{ text: rightTxt, bold: boldRight, sizeHalfPt: 16 }] }]
        }
      ]
    }
  }

  const rightBoxRows: DocxRowSpec[] = [
    {
      heightTwip: 232,
      cells: [
        { widthDxa: rw[0]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 198, runs: [{ text: `Thuê tháng   ${isMonthly ? '☑' : '☐'}`, bold: true, sizeHalfPt: 16 }] }] },
        { widthDxa: rw[1]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 198, runs: [{ text: `TT ngay   ${isPayNow ? '☑' : '☐'}`, bold: true, sizeHalfPt: 16 }] }] }
      ]
    },
    {
      heightTwip: 232,
      cells: [
        { widthDxa: rw[0]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 198, runs: [{ text: `Thuê lẻ         ${isSpot ? '☑' : '☐'}`, bold: true, sizeHalfPt: 16 }] }] },
        { widthDxa: rw[1]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 198, runs: [{ text: `TT sau     ${isPayLater ? '☑' : '☐'}`, bold: true, sizeHalfPt: 16 }] }] }
      ]
    },
    rightKvRow('Ghi Km · Bắt đầu', `${day.odo_start_km ? fmtNum(day.odo_start_km) : ''}  km`, false, true),
    rightKvRow('Ghi Km · Kết thúc', `${day.odo_end_km ? fmtNum(day.odo_end_km) : ''}  km`, false, true),
    rightKvRow('KM hoạt động (Tổng)', `${day.distance_km ? fmtNum(day.distance_km) : '0'}  km`, true, true),
    rightKvRow('Km lúc mua Nhiên liệu', `${day.refuel_odo_km ? fmtNum(day.refuel_odo_km) : ''}  km`),
    {
      heightTwip: 232,
      cells: [
        { widthDxa: rw[0]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 198, runs: [{ text: 'Nơi mua nhiên liệu', sizeHalfPt: 16 }] }] },
        { widthDxa: rw[1]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 196, runs: [{ text: day.refuel_station || '', sizeHalfPt: 15 }] }] }
      ]
    },
    rightKvRow('Xăng', `${day.fuel_gasoline_liters > 0 ? day.fuel_gasoline_liters : ''}  lít`, false, day.fuel_gasoline_liters > 0),
    rightKvRow('Dầu', `${day.fuel_diesel_liters > 0 ? day.fuel_diesel_liters : ''}  lít`, false, day.fuel_diesel_liters > 0),
    {
      heightTwip: 240,
      cells: [
        {
          widthDxa: rightWidth,
          gridSpan: 2,
          vAlign: 'center',
          paragraphs: [{ align: 'center', spaceAfterTwip: 0, lineTwip: 200, runs: [{ text: 'Kiểm tra hàng ngày', bold: true, sizeHalfPt: 17 }] }]
        }
      ]
    }
  ]

  for (const [leftItem, rightItem] of BILLING_CHECKLIST_16_PAIRS) {
    const lOk = day.checklist?.[leftItem.key] !== false
    const rOk = day.checklist?.[rightItem.key] !== false
    rightBoxRows.push({
      heightTwip: 226,
      cells: [
        { widthDxa: rw[0]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 194, runs: [{ text: `${lOk ? '☑' : '☐'}  ${leftItem.vi}`, sizeHalfPt: 15 }] }] },
        { widthDxa: rw[1]!, vAlign: 'center', paragraphs: [{ spaceAfterTwip: 0, lineTwip: 194, runs: [{ text: `${rOk ? '☑' : '☐'}  ${rightItem.vi}`, sizeHalfPt: 15 }] }] }
      ]
    })
  }

  const rightTblXml = tblXml({
    widthDxa: rightWidth,
    colWidthsDxa: rw,
    defaultBorders: 'allSingle',
    defaultCellPad: { top: 8, bottom: 8, left: 40, right: 40 },
    rows: rightBoxRows
  })

  // Zero-padding outer layout table prevents the 216-dxa Word default cell margin overflow on nested tables
  const splitWrapperXml = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [leftWidth, gapWidth, rightWidth],
    defaultBorders: 'none',
    defaultCellPad: { top: 0, bottom: 0, left: 0, right: 0 },
    rows: [
      {
        cantSplit: false,
        cells: [
          { widthDxa: leftWidth, vAlign: 'top', rawInnerXml: leftTblXml },
          { widthDxa: gapWidth, paragraphs: [{ spaceAfterTwip: 0, lineTwip: 20, lineRule: 'exact', runs: [] }] },
          { widthDxa: rightWidth, vAlign: 'top', rawInnerXml: rightTblXml }
        ]
      }
    ]
  })

  const supportParas = [
    pXml({
      keepNext: true,
      spaceBeforeTwip: 36,
      spaceAfterTwip: 4,
      lineTwip: 200,
      runs: [{ text: 'For any queries or complaints, please kindly call Japanese customer support   Mr. Ohno (Tel: 0909 867 725)   Ms. Trang (Tel: 0915 006 689)', italic: true, sizeHalfPt: 16 }]
    }),
    pXml({
      keepNext: true,
      spaceAfterTwip: 36,
      lineTwip: 200,
      runs: [{ text: 'Ms. Iwasaki (Tel: 0913 186 955) or our Operator: 0915 809 188 (Ha noi), Tel: 0913 021 239 (Hai Phong) .', italic: true, sizeHalfPt: 16 }]
    })
  ].join('')

  const halfW = Math.floor(fullW / 2) // 7880 * 2 = 15760
  const sigTbl = tblXml({
    widthDxa: fullW,
    colWidthsDxa: [halfW, fullW - halfW],
    defaultBorders: 'none',
    defaultCellPad: { top: 6, bottom: 4, left: 20, right: 20 },
    rows: [
      {
        cells: [
          {
            widthDxa: halfW,
            paragraphs: [
              { align: 'center', spaceAfterTwip: 340, lineTwip: 210, runs: [{ text: "Driver's Signature (Lái xe ký)", bold: true, sizeHalfPt: 19 }] },
              { align: 'center', spaceAfterTwip: 0, lineTwip: 206, runs: [{ text: day.driver_signed ? (day.driver_name || terms.driver_name) : '', italic: true, sizeHalfPt: 18 }] }
            ]
          },
          {
            widthDxa: fullW - halfW,
            paragraphs: [
              { align: 'center', spaceAfterTwip: 340, lineTwip: 210, runs: [{ text: "Operator's signature (Điều hành ký)", bold: true, sizeHalfPt: 19 }] },
              { align: 'center', spaceAfterTwip: 0, lineTwip: 206, runs: [{ text: day.operator_signed ? '✓ Điều hành đã kiểm tra' : '', italic: true, sizeHalfPt: 18 }] }
            ]
          }
        ]
      }
    ]
  })

  return packDocxArchive(`${topHeaderTbl}${splitWrapperXml}${supportParas}${sigTbl}`, true)
}
