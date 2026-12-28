import { mkdirSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { flushPromises, mount } from '@vue/test-utils'
import VehicleFormModal from '../src/components/vehicles/VehicleFormModal.vue'
import BillingReportsPage from '../src/pages/billing-reports.vue'
import { buildMonthlyBillingXlsxBytes } from '../src/lib/billingReportExporter'
import {
  buildDailyWorkingReportDocxBytes,
  buildPaymentRequestDocxBytes
} from '../src/lib/docxDocumentBuilder'
import type {
  BillingStatementBundleDto,
  ContractBillingTermsDto,
  DailyActivityRowDto
} from '../src/types/billingReports'

function createSampleTerms(): ContractBillingTermsDto {
  return {
    contract_id: 'C-M30-25',
    contract_name: 'Hợp đồng Yomiuri Shimbun (29E-440.32)',
    customer_name: 'YOMIURI SHIMBUN',
    rental_model: 'FIXED',
    vehicle_id: 'V-29E44032',
    plate_no: '29E-440.32',
    vehicle_model: 'MITSUBISHI XPANDER',
    driver_id: 'D05',
    driver_name: 'Nguyễn Phong Phú',
    cca_no: 'M30-25',
    cutoff_start_day: 24,
    cutoff_end_day: 23,
    schedule_label: 'Hà Nội - Hà Nội',
    base_monthly_fee_vnd: 34500000,
    daily_km_limit: 100,
    monthly_km_quota: 2200,
    sunday_holiday_extra_km: 100,
    fuel_type: 'GASOLINE',
    fuel_norm_l_per_100km: 13,
    fuel_price_ex_vat_vnd: 20843,
    weekday_start_time: '08:00',
    weekday_end_time: '20:00',
    weekend_start_time: '08:00',
    weekend_end_time: '17:00',
    overtime_hourly_rate_vnd: 94000,
    excess_km_rate_vnd: 9400,
    sunday_sub_day_rate_vnd: 1470000,
    national_holiday_rate_vnd: 1920000,
    overnight_rate_vnd: 520000,
    vat_percent: 8,
    vendor_company_en: 'LOGITEM VIETNAM NORTH SERVICE CO., LTD',
    vendor_company_vi: 'CÔNG TY TNHH DỊCH VỤ LOGITEM VIỆT NAM MIỀN BẮC',
    vendor_address: 'No 10 - Street 2B, Vsip Bac Ninh Integrated Township and Industrial Park, Dai Dong Commune, Bac Ninh Province, Vietnam',
    vendor_tel_fax: 'TEL : ( 0222 ) 3 765 591        FAX : ( 0222 ) 3 765 594',
    chief_accountant_name: 'N.P.Mai',
    author_name: 'N.D.Linh'
  }
}

function createSampleStatementBundle(): BillingStatementBundleDto {
  const terms = createSampleTerms()
  const all16Checked: Record<string, boolean> = {
    engine_oil: true,
    brakes: true,
    brake_fluid: true,
    lights_system: true,
    ac_system: true,
    battery: true,
    power_steering_oil: true,
    engine_coolant: true,
    transport_contract: true,
    rental_contract: true,
    vehicle_papers: true,
    tires_and_tools: true,
    clean_and_neat: true,
    seatbelts: true,
    wipers: true,
    washer_fluid: true
  }

  const day29Sun: DailyActivityRowDto = {
    report_id: null,
    date_iso: '2026-11-29',
    date_dmy: '29/11/2026',
    weekday_short: 'Sun',
    is_sunday_calendar: true,
    day_kind: 'SUNDAY',
    rental_pay_mode: 'MONTHLY',
    driver_id: 'D05',
    driver_name: 'Nguyễn Phong Phú',
    work_start_time: '',
    work_end_time: '',
    overtime_minutes: 0,
    overtime_hms: '0:00:00',
    overtime_hours_decimal: 0,
    odo_start_km: 0,
    odo_end_km: 0,
    distance_km: 0,
    next_day_deadhead_gap_km: null,
    odo_gap_warning: null,
    parking_bridge_fee_vnd: 0,
    acv_airport_fee_vnd: 0,
    vetc_ex_vat_vnd: 0,
    overnight_count: 0,
    ac_extra_hours: 0,
    holiday_day_count: 0,
    sunday_sub_day_count: 0,
    refuel_odo_km: 0,
    refuel_station: '',
    fuel_gasoline_liters: 0,
    fuel_diesel_liters: 0,
    checklist: all16Checked,
    checklist_passed_count: 16,
    driver_signed: false,
    operator_signed: false,
    passenger_signed_name: '',
    status: 'EMPTY',
    note: '',
    legs: []
  }

  const day25: DailyActivityRowDto = {
    report_id: 'DWR-C-M30-25-20261125',
    date_iso: '2026-11-25',
    date_dmy: '25/11/2026',
    weekday_short: 'Wed',
    is_sunday_calendar: false,
    day_kind: 'WEEKDAY',
    rental_pay_mode: 'MONTHLY',
    driver_id: 'D05',
    driver_name: 'Nguyễn Phong Phú',
    work_start_time: '08:00',
    work_end_time: '21:15',
    overtime_minutes: 75,
    overtime_hms: '1:15:00',
    overtime_hours_decimal: 1.25,
    odo_start_km: 19930,
    odo_end_km: 19975,
    distance_km: 45,
    next_day_deadhead_gap_km: 10,
    odo_gap_warning: null,
    parking_bridge_fee_vnd: 0,
    acv_airport_fee_vnd: 9000,
    vetc_ex_vat_vnd: 32407,
    overnight_count: 0,
    ac_extra_hours: 0,
    holiday_day_count: 0,
    sunday_sub_day_count: 0,
    refuel_odo_km: 19950,
    refuel_station: 'Petrolimex Trần Hưng Đạo',
    fuel_gasoline_liters: 38.5,
    fuel_diesel_liters: 0,
    checklist: all16Checked,
    checklist_passed_count: 16,
    driver_signed: true,
    operator_signed: true,
    passenger_signed_name: 'Ms. Thắng',
    status: 'APPROVED',
    note: 'Đón trả phóng viên Yomiuri 6 chặng nội thành',
    legs: [
      {
        leg_seq: 1,
        from_place: '96 Tô Ngọc Vân',
        to_place: '23 Phan Chu Trinh',
        start_time: '08:00',
        end_time: '08:40',
        odo_start_km: 19930,
        odo_end_km: 19940,
        distance_km: 10,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 2,
        from_place: '23 Phan Chu Trinh',
        to_place: '12 Đào Tấn',
        start_time: '11:30',
        end_time: '12:00',
        odo_start_km: 19940,
        odo_end_km: 19948,
        distance_km: 8,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 3,
        from_place: '12 Đào Tấn',
        to_place: '23 Phan Chu Trinh',
        start_time: '13:15',
        end_time: '13:45',
        odo_start_km: 19948,
        odo_end_km: 19956,
        distance_km: 8,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 4,
        from_place: '23 Phan Chu Trinh',
        to_place: '54 Liễu Giai',
        start_time: '16:30',
        end_time: '17:00',
        odo_start_km: 19956,
        odo_end_km: 19963,
        distance_km: 7,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 5,
        from_place: '54 Liễu Giai',
        to_place: '23 Phan Chu Trinh',
        start_time: '18:30',
        end_time: '19:00',
        odo_start_km: 19963,
        odo_end_km: 19970,
        distance_km: 7,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 6,
        from_place: '23 Phan Chu Trinh',
        to_place: 'T6 Thụy Khuê',
        start_time: '20:45',
        end_time: '21:15',
        odo_start_km: 19970,
        odo_end_km: 19975,
        distance_km: 5,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      }
    ]
  }

  return {
    terms,
    bank_accounts: [
      {
        bank_line: 'A/C No at MIZUHO BANK, LTD - Hanoi Branch (SWIFT code: MHCBVNVX)',
        account_line: 'VND: H15-795-019072'
      }
    ],
    calculation: {
      billing_month: '2026-12',
      billing_month_display: 'Dec-2026',
      period_start_iso: '2026-11-24',
      period_end_iso: '2026-12-23',
      active_working_days: 25,
      submitted_daily_reports_count: 25,
      odo_anomaly_count: 0,
      base_monthly_fee_vnd: 34500000,
      monthly_km_quota: 2200,
      extra_holiday_sunday_km: 0,
      effective_km_quota: 2200,
      total_actual_km: 1245,
      excess_km: 0,
      excess_km_rate_vnd: 9400,
      excess_km_charge_vnd: 0,
      fuel_norm_l_per_100km: 13,
      fuel_consumption_liters: 286,
      fuel_price_ex_vat_vnd: 20843,
      fuel_type: 'GASOLINE',
      fuel_charge_vnd: 5961098,
      total_overtime_minutes: 966,
      total_overtime_hms: '16:06:00',
      total_overtime_hours: 16.1,
      overtime_hourly_rate_vnd: 94000,
      overtime_charge_vnd: 1513400,
      total_sunday_sub_days: 0,
      sunday_sub_day_rate_vnd: 1470000,
      sunday_sub_charge_vnd: 0,
      total_national_holiday_days: 0,
      national_holiday_rate_vnd: 1920000,
      national_holiday_charge_vnd: 0,
      total_overnight_nights: 0,
      overnight_rate_vnd: 520000,
      overnight_charge_vnd: 0,
      total_vetc_ex_vat_vnd: 64815,
      subtotal_a_vnd: 42039313,
      vat_percent: 8,
      vat_amount_vnd: 3363145,
      subtotal_b_vnd: 45402458,
      total_parking_bridge_vnd: 0,
      total_acv_airport_vnd: 26000,
      bridge_parking_acv_reimburse_vnd: 26000,
      grand_total_vnd: 45428458
    },
    activity_days: [day25, day29Sun],
    vetc_transactions: [
      {
        id: 'VETC-1',
        vehicle_id: 'V-29E44032',
        tx_date: '2026-12-19',
        tx_datetime: '19/12/2026 08:42:15',
        ticket_code: '3061956987',
        plate_tag: '29E44032V',
        station_name: 'Trạm thu phí Cao tốc Pháp Vân - Cầu Giẽ',
        amount_ex_vat_vnd: 32407,
        vat_vnd: 2593,
        amount_inc_vat_vnd: 35000
      },
      {
        id: 'VETC-2',
        vehicle_id: 'V-29E44032',
        tx_date: '2026-12-19',
        tx_datetime: '19/12/2026 17:18:40',
        ticket_code: '3062467837',
        plate_tag: '29E44032V',
        station_name: 'Trạm thu phí Cao tốc Cầu Giẽ - Pháp Vân',
        amount_ex_vat_vnd: 32408,
        vat_vnd: 2592,
        amount_inc_vat_vnd: 35000
      }
    ]
  }
}

describe('BillingReportsPage (/billing-reports), Master Vehicle Fuel/Norm, DOCX & XLSX Exporters', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
  })

  it('renders Master Contract & Vehicle linked rules, authentic 3-file layouts, and PDF/DOCX/XLSX controls', async () => {
    const sampleBundle = createSampleStatementBundle()
    const putCalls: Array<{ url: string, body: Record<string, unknown> }> = []

    const fetchMock = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()

      if (url.includes('/billing-reports/recent-submissions') && method === 'GET') {
        return new Response(
          JSON.stringify({
            ok: true,
            data: [
              {
                report_id: 'DWR-C-M30-25-20261125',
                report_date: '2026-11-25',
                billing_month: '2026-12',
                contract_id: 'C-M30-25',
                customer_name: 'YOMIURI SHIMBUN',
                vehicle_id: 'V-29E44032',
                plate_no: '29E-440.32',
                driver_name: 'Nguyễn Phong Phú',
                work_start_time: '08:00',
                work_end_time: '21:15',
                odo_start_km: 19930,
                odo_end_km: 19975,
                distance_km: 45,
                leg_count: 6,
                parking_bridge_fee_vnd: 0,
                acv_airport_fee_vnd: 9000,
                vetc_ex_vat_vnd: 32407,
                refuel_odo_km: 19950,
                refuel_station: 'Petrolimex Trần Hưng Đạo',
                fuel_gasoline_liters: 38.5,
                fuel_diesel_liters: 0,
                operator_signed: true,
                status: 'APPROVED'
              }
            ]
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      if (url.includes('/billing-reports/contracts') && method === 'GET') {
        return new Response(JSON.stringify({ ok: true, data: [sampleBundle.terms] }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' }
        })
      }
      if (url.includes('/billing-reports/statement') && method === 'GET') {
        return new Response(JSON.stringify({ ok: true, data: sampleBundle }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' }
        })
      }
      if (url.includes('/billing-reports/daily-activity') && method === 'PUT') {
        const body = JSON.parse(String(init?.body || '{}')) as Record<string, unknown>
        putCalls.push({ url, body })
        return new Response(JSON.stringify({ ok: true, data: { saved: true } }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' }
        })
      }
      return new Response(JSON.stringify({ ok: true, data: {} }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    })
    vi.stubGlobal('fetch', fetchMock)

    const wrapper = mount(BillingReportsPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()

    // 1. Verify Master Linked Rules strip (OT hours & Km quota from Contract Master + Fuel Norm & Ex-VAT Price from Vehicle Master)
    const masterStrip = wrapper.find('[data-testid="strip_master_linked_rules"]').text()
    expect(masterStrip).toContain('08:00–20:00')
    expect(masterStrip).toContain('100 km/ngày')
    expect(masterStrip).toContain('2,200 km/tháng')
    expect(masterStrip).toContain('9,400')
    expect(masterStrip).toContain('13 L/100km')
    expect(masterStrip).toContain('20,843')

    // 2. Tab 1: Request of Payment (IMG_20261228_110004.jpg) — PDF & Word (.docx) buttons + exact VND amounts
    expect(wrapper.find('[data-testid="btn_print_payment_request"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="btn_export_payment_request_docx"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="kpi_billing_grand_total"]').text()).toContain('45,428,458')
    const paperText = wrapper.find('[data-testid="paper_request_of_payment"]').text()
    expect(paperText).toContain('LOGITEM VIETNAM NORTH SERVICE CO., LTD')
    expect(paperText).toContain('YOMIURI SHIMBUN')
    expect(paperText).toContain('29E-440.32')
    expect(paperText).toContain('34,500,000')
    expect(paperText).toContain('5,961,098')
    expect(paperText).toContain('Consumtion fuel')
    expect(paperText).toContain('1,513,400')
    expect(paperText).toContain('64,815')
    expect(paperText).toContain('42,039,313')
    expect(paperText).toContain('3,363,145')
    expect(paperText).toContain('45,402,458')
    expect(paperText).toContain('26,000')
    expect(paperText).toContain('45,428,458')

    // 3. Tab 2: Details of Car Activity (Details 24-23 & Sheet E) — Excel (.xlsx) button + exact Excel layout blocks
    await wrapper.find('[data-testid="tab_btn_car_activity"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="btn_export_car_activity_xlsx"]').exists()).toBe(true)
    const activityTabText = wrapper.find('[data-testid="tab_billing_car_activity"]').text()
    expect(activityTabText).toContain('Details of Car Activity')
    expect(activityTabText).toContain('Daily time')
    expect(activityTabText).toContain('Sunday & National day')
    expect(activityTabText).toContain('Over distance')
    expect(activityTabText).toContain('Over time')
    expect(activityTabText).toContain('16.10')
    expect(activityTabText).toContain('3061956987') // Sheet E VETC ticket

    // 4. Tab 3: Daily Working Report (IMG_20261228_110042.jpg) — PDF & Word (.docx) buttons + padded ':' rows + Japanese customer support footer
    await wrapper.find('[data-testid="tab_btn_daily_working"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="btn_print_daily_working_report"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="btn_export_daily_docx"]').exists()).toBe(true)
    const dailyText = wrapper.find('[data-testid="paper_daily_working_report"]').text()
    expect(dailyText).toContain('DAILY WORKING REPORT')
    expect(dailyText).toContain('For Logitem Use (Phần nội bộ Cty)')
    expect(dailyText).toContain('Dầu máy')
    expect(dailyText).toContain('Nước rửa kính')
    expect(dailyText).toContain('Mr. Ohno (Tel: 0909 867 725)')

    // Add a chained trip leg (#7 chains ODO from 19975), enter per-leg 3 fees, switch fuel to Diesel, and save
    await wrapper.find('[data-testid="btn_add_daily_leg"]').trigger('click')
    await wrapper.find('[data-testid="inp_dwr_leg_parking_6"]').setValue('20000')
    await wrapper.find('[data-testid="inp_dwr_leg_acv_6"]').setValue('17000')
    await wrapper.find('[data-testid="inp_dwr_leg_vetc_6"]').setValue('32408')
    await flushPromises()

    const summedBox = wrapper.find('[data-testid="lbl_dwr_summed_leg_fees"]').text()
    expect(summedBox).toContain('20,000')
    expect(summedBox).toContain('26,000')
    expect(summedBox).toContain('64,815')

    await wrapper.find('[data-testid="btn_dwr_fuel_diesel"]').trigger('click')
    await wrapper.find('[data-testid="inp_dwr_fuel_liters"]').setValue('45.5')
    await flushPromises()

    await wrapper.find('[data-testid="btn_save_daily_working_report"]').trigger('click')
    await flushPromises()

    const savedDaily = putCalls.find(c => c.url.includes('/daily-activity'))
    expect(savedDaily).toBeDefined()
    expect(savedDaily?.body.fuel_diesel_liters).toBe(45.5)
    expect(savedDaily?.body.fuel_gasoline_liters).toBe(0)
    expect(savedDaily?.body.parking_bridge_fee_vnd).toBe(20000)
    expect(savedDaily?.body.acv_airport_fee_vnd).toBe(26000)
    expect(savedDaily?.body.vetc_ex_vat_vnd).toBe(64815)
  })

  it('supports Fuel Type, Consumption Norm (L/100km), Ex-VAT Price, and Reverse-VAT helper in VehicleFormModal', async () => {
    const savedBodies: Array<Record<string, unknown>> = []
    vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()
      if (url.includes('/vehicles') && method === 'POST') {
        const body = JSON.parse(String(init?.body || '{}')) as Record<string, unknown>
        savedBodies.push(body)
        return new Response(JSON.stringify({ ok: true, data: { id: 'V99' } }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' }
        })
      }
      return new Response(JSON.stringify({ ok: true, data: { items: [], total: 0 } }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    }))

    const modal = mount(VehicleFormModal, {
      props: { defaultBranchCode: 'HN' }
    })
    await (modal.vm as unknown as { openForVehicle: (id: string | null) => Promise<void> }).openForVehicle(null)
    await flushPromises()

    await modal.find('[data-testid="inp_veh_plate"]').setValue('29E-440.32')
    await modal.find('[data-testid="inp_veh_model"]').setValue('MITSUBISHI XPANDER')
    await modal.find('[data-testid="inp_veh_fuel_norm"]').setValue('13')
    await modal.find('[data-testid="inp_veh_retail_fuel_helper"]').setValue('22510')
    await modal.find('[data-testid="btn_veh_strip_vat_8"]').trigger('click')

    const exVatEl = modal.find('[data-testid="inp_veh_fuel_price_ex_vat"]').element as HTMLInputElement
    expect(Number(exVatEl.value)).toBe(20843)

    await modal.find('[data-testid="btn_veh_save"]').trigger('click')
    await flushPromises()

    expect(savedBodies.length).toBe(1)
    expect(savedBodies[0]?.fuel_type).toBe('GASOLINE')
    expect(savedBodies[0]?.fuel_norm_l_per_100km).toBe(13)
    expect(savedBodies[0]?.fuel_price_ex_vat_vnd).toBe(20843)
  })

  it('generates valid OpenXML (.docx) Word documents (Portrait & Landscape) and 3-Sheet OpenXML (.xlsx) Excel workbooks', () => {
    const bundle = createSampleStatementBundle()
    const monthlyXlsxBytes = buildMonthlyBillingXlsxBytes(bundle)
    const ropDocxBytes = buildPaymentRequestDocxBytes(bundle)
    const dwrDocxBytes = buildDailyWorkingReportDocxBytes(bundle.terms, bundle.activity_days[0]!)

    // 1. Verify ZIP local file header magic: PK\x03\x04 on all 3 binary archives
    for (const archive of [monthlyXlsxBytes, ropDocxBytes, dwrDocxBytes]) {
      expect(archive[0]).toBe(0x50)
      expect(archive[1]).toBe(0x4b)
      expect(archive[2]).toBe(0x03)
      expect(archive[3]).toBe(0x04)
      expect(archive.byteLength).toBeGreaterThan(3500)
    }

    // 2. Inspect stored XML inside .xlsx workbook
    const rawMonthlyXml = new TextDecoder().decode(monthlyXlsxBytes)
    expect(rawMonthlyXml).toContain('<sheet name="Request " sheetId="1"')
    expect(rawMonthlyXml).toContain('<sheet name="Details 24-23" sheetId="2"')
    expect(rawMonthlyXml).toContain('<sheet name="E" sheetId="3"')
    expect(rawMonthlyXml).toContain('<f>SUM(I24:I35)</f>')
    expect(rawMonthlyXml).toContain('<f>ROUND(I37*0.08,0)</f>')
    expect(rawMonthlyXml).toContain('<f>SUM(I39:I40)</f>')
    expect(rawMonthlyXml).toContain('45428458')

    // 3. Inspect stored XML inside Request of Payment .docx (A4 Portrait)
    const rawRopDocx = new TextDecoder().decode(ropDocxBytes)
    expect(rawRopDocx).toContain('word/document.xml')
    expect(rawRopDocx).toContain('w:orient="portrait"')
    expect(rawRopDocx).toContain('REQUEST OF PAYMENT')
    expect(rawRopDocx).toContain('45,428,458')
    expect(rawRopDocx).toContain('Consumtion fuel')

    // 4. Inspect stored XML inside Daily Working Report .docx (A4 Landscape)
    const rawDwrDocx = new TextDecoder().decode(dwrDocxBytes)
    expect(rawDwrDocx).toContain('word/document.xml')
    expect(rawDwrDocx).toContain('w:orient="landscape"')
    expect(rawDwrDocx).toContain('DAILY WORKING REPORT')
    expect(rawDwrDocx).toContain('For Logitem Use')
    expect(rawDwrDocx).toContain('Mr. Ohno (Tel: 0909 867 725)')

    // Persist sample .xlsx & .docx files to scratch directory for XML/ZIP integrity verification
    const scratchDir = resolve(
      '/home/dungdao/.gemini/antigravity/brain/67eb62be-197a-42bf-aad0-fd2d4c7d63a6/scratch'
    )
    mkdirSync(scratchDir, { recursive: true })
    writeFileSync(resolve(scratchDir, 'verify_yomiuri_billing.xlsx'), monthlyXlsxBytes)
    writeFileSync(resolve(scratchDir, 'verify_request_of_payment.docx'), ropDocxBytes)
    writeFileSync(resolve(scratchDir, 'verify_daily_working_report.docx'), dwrDocxBytes)
  })
})
