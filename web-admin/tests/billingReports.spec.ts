import { mkdirSync, writeFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { inflateSync } from 'node:zlib'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { flushPromises, mount } from '@vue/test-utils'
import VehicleFormPage from '../src/pages/vehicles/form.vue'
import ContractBillingAndFuelSection from '../src/components/contracts/ContractBillingAndFuelSection.vue'

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/vehicles/form', query: {}, fullPath: '/vehicles/form' }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() })
}))
import BillingMonthlyFuelPriceModal from '../src/components/billing/BillingMonthlyFuelPriceModal.vue'
import BillingPaymentRequestTab from '../src/components/billing/BillingPaymentRequestTab.vue'
import BillingDailyWorkingReportTab from '../src/components/billing/BillingDailyWorkingReportTab.vue'
import BillingReportsPage from '../src/pages/billing-reports.vue'
import {
  buildDriverActivityXlsxBytes,
  buildMonthlyBillingXlsxBytes,
  buildPrintWindowHtmlDocument
} from '../src/lib/billingReportExporter'
import { getCompanyLogoPngBytes } from '../src/lib/docxCoreXml'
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
    vendor_address: 'Tầng 4, tòa nhà CT4 Vimeco, đường Nguyễn Chánh, P. Yên Hòa, TP. Hà Nội, Việt Nam',
    vendor_tel_fax: 'Tel: 024. 3558 2131/ 024. 3558 2132   Fax: 024. 3558 2133',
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
    work_end_time: '20:00',
    overtime_minutes: 0,
    overtime_hms: '0:00:00',
    overtime_hours_decimal: 0,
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
    note: '',
    legs: [
      {
        leg_seq: 1,
        from_place: '96 Tô Ngọc Vân',
        to_place: '23 Phan Chu Trinh',
        start_time: '08:00',
        end_time: '09:00',
        odo_start_km: 19930,
        odo_end_km: 19943,
        distance_km: 13,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 2,
        from_place: '23 Phan Chu Trinh',
        to_place: '10 Trần Nhật Duật',
        start_time: '09:30',
        end_time: '10:00',
        odo_start_km: 19943,
        odo_end_km: 19946,
        distance_km: 3,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 3,
        from_place: '10 Trần Nhật Duật',
        to_place: '23 Phan Chu Trinh',
        start_time: '10:30',
        end_time: '11:00',
        odo_start_km: 19946,
        odo_end_km: 19949,
        distance_km: 3,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 4,
        from_place: '23 Phan Chu Trinh',
        to_place: '96 Tô Ngọc Vân',
        start_time: '11:30',
        end_time: '12:15',
        odo_start_km: 19949,
        odo_end_km: 19957,
        distance_km: 8,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 5,
        from_place: '96 Tô Ngọc Vân',
        to_place: '23 Phan Chu Trinh',
        start_time: '15:10',
        end_time: '15:45',
        odo_start_km: 19957,
        odo_end_km: 19970,
        distance_km: 13,
        parking_toll_fee_vnd: 0,
        passenger_signature: 'Ms. Thắng',
        note: ''
      },
      {
        leg_seq: 6,
        from_place: '23 Phan Chu Trinh',
        to_place: 'T6 Thụy Khuê',
        start_time: '16:30',
        end_time: '20:00',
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

describe('BillingReportsPage (/billing-reports) Read-Only 1:1 Templates, Master Vehicle Fuel/Norm, DOCX & XLSX Exporters', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
  })

  it('renders strict read-only 1:1 monochrome report layouts across all 3 tabs with PDF, DOCX, and XLSX export controls', async () => {
    const sampleBundle = createSampleStatementBundle()

    const fetchMock = vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input)
      if (url.includes('/billing-reports/recent-submissions')) {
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
                work_end_time: '20:00',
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
      if (url.includes('/billing-reports/contracts')) {
        return new Response(JSON.stringify({ ok: true, data: [sampleBundle.terms] }), {
          status: 200,
          headers: { 'Content-Type': 'application/json' }
        })
      }
      if (url.includes('/billing-reports/statement')) {
        return new Response(JSON.stringify({ ok: true, data: sampleBundle }), {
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

    // 1. Verify Read-Only indicator & Master Linked Rules strip
    expect(wrapper.find('[data-testid="lbl_readonly_mode"]').exists()).toBe(true)
    const masterStrip = wrapper.find('[data-testid="strip_master_linked_rules"]').text()
    expect(masterStrip).toContain('08:00–20:00')
    expect(masterStrip).toContain('100 km/ngày')
    expect(masterStrip).toContain('2,200 km/tháng')
    expect(masterStrip).toContain('13 L/100km')
    expect(masterStrip).toContain('20,843')

    // 2. Tab 1: Request of Payment (IMG_20261228_110004.jpg) — 100% read-only (zero inputs inside paper)
    expect(wrapper.find('[data-testid="btn_print_payment_request"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="btn_export_payment_request_docx"]').exists()).toBe(true)
    const ropPaper = wrapper.find('[data-testid="paper_request_of_payment"]')
    expect(ropPaper.findAll('input').length).toBe(0)
    const paperText = ropPaper.text()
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

    // 3. Tab 2: Details of Car Activity (Details 24-23 & Sheet E) — 100% read-only (no Edit buttons, no inputs)
    await wrapper.find('[data-testid="tab_btn_car_activity"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="btn_export_car_activity_xlsx"]').exists()).toBe(true)
    const activityTab = wrapper.find('[data-testid="tab_billing_car_activity"]')
    expect(activityTab.findAll('input').length).toBe(0)
    expect(activityTab.find('[data-testid^="btn_edit_activity_"]').exists()).toBe(false)
    const activityText = activityTab.text()
    expect(activityText).toContain('Details of Car Activity')
    expect(activityText).toContain('Daily time')
    expect(activityText).toContain('Sunday & National day')
    expect(activityText).toContain('Over distance')
    expect(activityText).toContain('Over time')
    expect(activityText).toContain('16.10')
    expect(activityText).toContain('3061956987')

    // 4. Tab 3: Daily Working Report (IMG_20261228_110042.jpg) — 100% read-only (zero <input> fields, zero Add/Save/Delete buttons)
    await wrapper.find('[data-testid="tab_btn_daily_working"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="btn_print_daily_working_report"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="btn_export_daily_docx"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="btn_add_daily_leg"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="btn_save_daily_working_report"]').exists()).toBe(false)
    const dailyPaper = wrapper.find('[data-testid="paper_daily_working_report"]')
    expect(dailyPaper.findAll('input').length).toBe(0)
    expect(dailyPaper.findAll('tbody tr').length).toBeGreaterThanOrEqual(13)
    const dailyText = dailyPaper.text()
    expect(dailyText).toContain('DAILY WORKING REPORT')
    expect(dailyText).toContain('For Logitem Use (Phần nội bộ Cty)')
    expect(dailyText).toContain('96 Tô Ngọc Vân')
    expect(dailyText).toContain('19930')
    expect(dailyText).toContain('19975')
    expect(dailyText).toContain('Dầu máy')
    expect(dailyText).toContain('Nước rửa kính')
    expect(dailyText).toContain('Mr. Ohno (Tel: 0909 867 725)')
  })

  it('keeps only Physical Fuel Type and Suggested Technical Norm on VehicleFormPage (/vehicles/form, Tier 1) without fuel unit price', async () => {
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

    const formPage = mount(VehicleFormPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    // Verify fuel price inputs were cleanly removed from Master Vehicle UI
    expect(formPage.find('[data-testid="inp_veh_fuel_price_ex_vat"]').exists()).toBe(false)
    expect(formPage.find('[data-testid="inp_veh_retail_fuel_helper"]').exists()).toBe(false)

    await formPage.find('[data-testid="inp_veh_plate"]').setValue('29E-440.32')
    await formPage.find('[data-testid="inp_veh_model"]').setValue('MITSUBISHI XPANDER')
    await formPage.find('[data-testid="inp_veh_fuel_norm"]').setValue('13')

    await formPage.find('[data-testid="btn_veh_save"]').trigger('click')
    await flushPromises()

    expect(savedBodies.length).toBe(1)
    expect(savedBodies[0]?.fuel_type).toBe('GASOLINE')
    expect(savedBodies[0]?.fuel_norm_l_per_100km).toBe(13)
    expect(savedBodies[0]?.fuel_price_ex_vat_vnd).toBeUndefined()
  })

  it('supports Contract Committed Norm, Effective-Month Revisions (Tier 2), and Monthly Fuel Price Table (Tier 3)', async () => {
    // 1. Tier 2: ContractBillingAndFuelSection
    const contractForm = {
      monthlyLimitKm: 2200,
      baseMonthlyFee: 34500000,
      overtimeHourlyRate: 94000,
      ccaNo: 'M30-25',
      cutoffStartDay: 24,
      cutoffEndDay: 23,
      weekendStart: '08:00',
      weekendEnd: '17:00',
      sundayRate: 1470000,
      nationalHolidayRate: 1920000,
      overnightRate: 520000,
      vatPercent: 8,
      fuelNorm: 13,
      fuelPriceMode: 'MONTHLY_TABLE' as 'MONTHLY_TABLE' | 'CONTRACT_FIXED',
      fixedFuelPriceExVat: 20843,
      fuelTermsNote: 'Chốt giá Petrolimex Vùng 1 chia VAT 8%',
      effectiveFromMonth: '2027-01'
    }

    const ctSec = mount(ContractBillingAndFuelSection, {
      props: {
        form: contractForm,
        fixedStart: '08:00',
        fixedEnd: '20:00',
        limitKm: 100,
        standardWorkingDays: 22,
        pairedVehiclePlate: '29E-440.32',
        pairedVehicleFuelType: 'GASOLINE',
        pairedVehicleSuggestedNorm: 12.5,
        latestMonthlyPrice: {
          billing_month: '2026-12',
          gasoline_price_ex_vat_vnd: 20843,
          diesel_price_ex_vat_vnd: 17850
        },
        revisions: [
          {
            id: 'CFR-C-M30-25-202511',
            contract_id: 'C-M30-25',
            effective_month: '2025-11',
            fuel_norm_l_per_100km: 13,
            fuel_price_mode: 'MONTHLY_TABLE',
            fixed_fuel_price_ex_vat_vnd: 0,
            note: 'HĐ gốc 2025-2026',
            updated_at: '2026-12-01 00:00:00'
          }
        ]
      }
    })

    expect(ctSec.find('[data-testid="tbl_contract_fuel_revisions"]').text()).toContain('2025-11')
    expect(ctSec.find('[data-testid="tbl_contract_fuel_revisions"]').text()).toContain('13 L/100km')
    await ctSec.find('[data-testid="btn_apply_vehicle_suggested_norm"]').trigger('click')
    expect(contractForm.fuelNorm).toBe(12.5)

    // 2. Tier 3: BillingMonthlyFuelPriceModal
    const putFuelPayloads: Array<Record<string, unknown>> = []
    vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const method = (init?.method || 'GET').toUpperCase()
      if (url.includes('/billing-reports/fuel-prices') && method === 'PUT') {
        const body = JSON.parse(String(init?.body || '{}')) as Record<string, unknown>
        putFuelPayloads.push(body)
        return new Response(
          JSON.stringify({
            ok: true,
            data: [
              {
                billing_month: String(body.billing_month || '2027-01'),
                gasoline_price_ex_vat_vnd: Number(body.gasoline_price_ex_vat_vnd || 21296),
                diesel_price_ex_vat_vnd: Number(body.diesel_price_ex_vat_vnd || 18056),
                retail_gasoline_inc_vat_vnd: Number(body.retail_gasoline_inc_vat_vnd || 23000),
                retail_diesel_inc_vat_vnd: Number(body.retail_diesel_inc_vat_vnd || 19500),
                vat_percent: 8,
                note: String(body.note || ''),
                updated_at: '2026-12-29 10:00:00'
              },
              {
                billing_month: '2026-12',
                gasoline_price_ex_vat_vnd: 20843,
                diesel_price_ex_vat_vnd: 17850,
                retail_gasoline_inc_vat_vnd: 22510,
                retail_diesel_inc_vat_vnd: 19278,
                vat_percent: 8,
                note: 'Kỳ 12/2026',
                updated_at: '2026-12-23 10:00:00'
              }
            ]
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      return new Response(
        JSON.stringify({
          ok: true,
          data: [
            {
              billing_month: '2026-12',
              gasoline_price_ex_vat_vnd: 20843,
              diesel_price_ex_vat_vnd: 17850,
              retail_gasoline_inc_vat_vnd: 22510,
              retail_diesel_inc_vat_vnd: 19278,
              vat_percent: 8,
              note: 'Kỳ 12/2026',
              updated_at: '2026-12-23 10:00:00'
            }
          ]
        }),
        { status: 200, headers: { 'Content-Type': 'application/json' } }
      )
    }))

    const mfpModal = mount(BillingMonthlyFuelPriceModal, {
      props: {
        open: false,
        activeBillingMonth: '2027-01',
        initialPrices: []
      }
    })
    await mfpModal.setProps({ open: true })
    await flushPromises()

    await mfpModal.find('[data-testid="inp_mfp_retail_gasoline"]').setValue('23000')
    await mfpModal.find('[data-testid="btn_mfp_gas_strip_8"]').trigger('click')
    await mfpModal.find('[data-testid="inp_mfp_retail_diesel"]').setValue('19500')
    await mfpModal.find('[data-testid="btn_mfp_diesel_strip_8"]').trigger('click')
    await mfpModal.find('[data-testid="inp_mfp_note"]').setValue('Giá Petrolimex kỳ 01/2027')
    await mfpModal.find('[data-testid="btn_mfp_save"]').trigger('click')
    await flushPromises()

    expect(putFuelPayloads.length).toBe(1)
    expect(putFuelPayloads[0]?.billing_month).toBe('2027-01')
    expect(putFuelPayloads[0]?.gasoline_price_ex_vat_vnd).toBe(21296)
    expect(putFuelPayloads[0]?.diesel_price_ex_vat_vnd).toBe(18056)
    expect(mfpModal.find('[data-testid="tbl_monthly_fuel_prices"]').text()).toContain('2026-12')
    expect(mfpModal.find('[data-testid="tbl_monthly_fuel_prices"]').text()).toContain('20,843')
  })

  it('generates valid monochrome OpenXML (.docx) Word documents (Portrait & Landscape) and 3-Sheet OpenXML (.xlsx) workbooks', () => {
    const bundle = createSampleStatementBundle()
    const monthlyXlsxBytes = buildMonthlyBillingXlsxBytes(bundle)
    const ropDocxBytes = buildPaymentRequestDocxBytes(bundle)
    const dwrDocxBytes = buildDailyWorkingReportDocxBytes(bundle.terms, bundle.activity_days[0]!)

    for (const archive of [monthlyXlsxBytes, ropDocxBytes, dwrDocxBytes]) {
      expect(archive[0]).toBe(0x50)
      expect(archive[1]).toBe(0x4b)
      expect(archive[2]).toBe(0x03)
      expect(archive[3]).toBe(0x04)
      expect(archive.byteLength).toBeGreaterThan(3500)
    }

    const rawMonthlyXml = new TextDecoder().decode(monthlyXlsxBytes)
    expect(rawMonthlyXml).toContain('<sheet name="Request " sheetId="1"')
    expect(rawMonthlyXml).toContain('<sheet name="Details 24-23" sheetId="2"')
    expect(rawMonthlyXml).toContain('<sheet name="E" sheetId="3"')
    expect(rawMonthlyXml).toContain('<f>SUM(I24:I35)</f>')
    expect(rawMonthlyXml).toContain('<f>ROUND(I37*0.08,0)</f>')
    expect(rawMonthlyXml).toContain('<f>SUM(I39:I40)</f>')
    expect(rawMonthlyXml).toContain('45428458')

    const rawRopDocx = new TextDecoder().decode(ropDocxBytes)
    expect(rawRopDocx).toContain('word/document.xml')
    expect(rawRopDocx).toContain('w:orient="portrait"')
    expect(rawRopDocx).toContain('REQUEST OF PAYMENT')
    expect(rawRopDocx).toContain('45,428,458')
    expect(rawRopDocx).not.toContain('EFF6FF')

    const rawDwrDocx = new TextDecoder().decode(dwrDocxBytes)
    expect(rawDwrDocx).toContain('word/document.xml')
    expect(rawDwrDocx).toContain('w:orient="landscape"')
    expect(rawDwrDocx).toContain('DAILY WORKING REPORT')
    expect(rawDwrDocx).toContain('For Logitem Use')

    const scratchDir = resolve(
      '/home/dungdao/.gemini/antigravity/brain/67eb62be-197a-42bf-aad0-fd2d4c7d63a6/scratch'
    )
    mkdirSync(scratchDir, { recursive: true })
    writeFileSync(resolve(scratchDir, 'verify_yomiuri_billing.xlsx'), monthlyXlsxBytes)
    writeFileSync(resolve(scratchDir, 'verify_request_of_payment.docx'), ropDocxBytes)
    writeFileSync(resolve(scratchDir, 'verify_daily_working_report.docx'), dwrDocxBytes)

    // Verify Driver-dedicated Excel export omits Sheet 1 (`Request `) and includes ONLY `Details 24-23` + `E`
    const driverXlsxBytes = buildDriverActivityXlsxBytes(bundle)
    const rawDriverXml = new TextDecoder().decode(driverXlsxBytes)
    expect(rawDriverXml).not.toContain('<sheet name="Request "')
    expect(rawDriverXml).toContain('<sheet name="Details 24-23" sheetId="1"')
    expect(rawDriverXml).toContain('<sheet name="E" sheetId="2"')
    expect(rawDriverXml).toContain('Driver&apos;s name : Nguyễn Phong Phú')
    writeFileSync(resolve(scratchDir, 'verify_driver_activity.xlsx'), driverXlsxBytes)
  })

  it('switches cleanly between Customer & Sub-Account view (Templates 1, 2, 3) and Driver view (Templates 2, 3 only)', async () => {
    const requestedUrls: string[] = []
    const baseBundle = createSampleStatementBundle()
    const sakuraBundle: BillingStatementBundleDto = {
      ...baseBundle,
      view_mode: 'customer',
      selected_customer_id: 'CP-01',
      customer_grand_total_vnd: 89785124,
      customer_contract_summaries: [
        {
          contract_id: 'C01',
          cca_no: 'CCA-C01',
          contract_name: 'Sakura — Tanaka Kenji',
          rental_model: 'FIXED',
          vehicle_id: 'V01',
          plate_no: '29LD-321.10',
          vehicle_model: 'Toyota Camry 2.5Q',
          driver_name: 'Nguyễn Văn Hùng',
          active_working_days: 16,
          total_actual_km: 1125,
          total_overtime_hours: 5.03,
          base_monthly_fee_vnd: 34500000,
          fuel_charge_vnd: 3200032,
          trip_surcharges_ex_vat_vnd: 3445227,
          vat_amount_vnd: 3291621,
          bridge_parking_acv_reimburse_vnd: 80000,
          grand_total_vnd: 44516880
        },
        {
          contract_id: 'C02',
          cca_no: 'CCA-C02',
          contract_name: 'Sakura — Xe chung VP',
          rental_model: 'SHARED',
          vehicle_id: 'V02',
          plate_no: '29E-897.27',
          vehicle_model: 'Toyota Innova Cross',
          driver_name: 'Phó Đức Trung',
          active_working_days: 4,
          total_actual_km: 313,
          total_overtime_hours: 1.75,
          base_monthly_fee_vnd: 34500000,
          fuel_charge_vnd: 7153318,
          trip_surcharges_ex_vat_vnd: 229315,
          vat_amount_vnd: 3350611,
          bridge_parking_acv_reimburse_vnd: 35000,
          grand_total_vnd: 45268244
        }
      ],
      sub_account_summaries: [
        {
          account_id: 'U-C01',
          full_name: 'Tanaka Kenji',
          role: 'R04',
          dept_vi: 'Ban Giám đốc',
          primary_contract_id: 'C01',
          primary_cca_no: 'CCA-C01',
          active_days: 8,
          leg_count: 18,
          total_km: 486,
          overtime_minutes: 15,
          overtime_hms: '0:15:00',
          overtime_hours: 0.25,
          toll_parking_acv_vetc_vnd: 97407
        },
        {
          account_id: 'U-TRANG01',
          full_name: 'Lê Thu Trang',
          role: 'R04',
          dept_vi: 'Phòng Kỹ thuật',
          primary_contract_id: 'C02',
          primary_cca_no: 'CCA-C02',
          active_days: 3,
          leg_count: 4,
          total_km: 133,
          overtime_minutes: 60,
          overtime_hms: '1:00:00',
          overtime_hours: 1,
          toll_parking_acv_vetc_vnd: 67408
        }
      ],
      terms: {
        ...baseBundle.terms,
        contract_id: 'C01',
        cca_no: 'CCA-C01',
        customer_profile_id: 'CP-01',
        customer_name: 'Sakura Electronics VN',
        plate_no: '29LD-321.10',
        driver_id: 'D01',
        driver_name: 'Nguyễn Văn Hùng'
      }
    }

    vi.stubGlobal('fetch', vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input)
      requestedUrls.push(url)
      if (url.includes('/billing-reports/catalog')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              customers: [
                {
                  customer_id: 'CP-01',
                  customer_code: 'SAKURA-VN',
                  customer_name: 'Sakura Electronics VN',
                  profile_type: 'CORP',
                  contracts: [
                    {
                      contract_id: 'C01',
                      cca_no: 'CCA-C01',
                      contract_name: 'Sakura — Tanaka Kenji',
                      rental_model: 'FIXED',
                      vehicle_id: 'V01',
                      plate_no: '29LD-321.10',
                      vehicle_model: 'Toyota Camry 2.5Q',
                      driver_id: 'D01',
                      driver_name: 'Nguyễn Văn Hùng',
                      cutoff_start_day: 1,
                      cutoff_end_day: 31
                    },
                    {
                      contract_id: 'C02',
                      cca_no: 'CCA-C02',
                      contract_name: 'Sakura — Xe chung VP',
                      rental_model: 'SHARED',
                      vehicle_id: 'V02',
                      plate_no: '29E-897.27',
                      vehicle_model: 'Toyota Innova Cross',
                      driver_id: 'D02',
                      driver_name: 'Phó Đức Trung',
                      cutoff_start_day: 1,
                      cutoff_end_day: 31
                    }
                  ],
                  sub_accounts: [
                    {
                      account_id: 'U-C01',
                      full_name: 'Tanaka Kenji',
                      role: 'R04',
                      dept_vi: 'Ban Giám đốc',
                      email: 'tanaka@sakura-vn.co.jp',
                      phone: '0901234567'
                    },
                    {
                      account_id: 'U-TRANG01',
                      full_name: 'Lê Thu Trang',
                      role: 'R04',
                      dept_vi: 'Phòng Kỹ thuật',
                      email: 'trang.le@sakura-vn.co.jp',
                      phone: '0905112233'
                    }
                  ]
                }
              ],
              drivers: [
                {
                  driver_id: 'D01',
                  driver_name: 'Nguyễn Văn Hùng',
                  phone: '0912345678',
                  license_class: 'B2',
                  branch_code: 'HN',
                  default_vehicle_id: 'V01',
                  default_plate_no: '29LD-321.10',
                  default_vehicle_model: 'Toyota Camry 2.5Q',
                  report_count: 8,
                  vehicles: [
                    {
                      vehicle_id: 'V01',
                      plate_no: '29LD-321.10',
                      vehicle_model: 'Toyota Camry 2.5Q',
                      contract_id: 'C01',
                      customer_name: 'Sakura Electronics VN'
                    }
                  ]
                }
              ],
              contracts: [sakuraBundle.terms]
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      if (url.includes('/billing-reports/statement')) {
        const isDrv = url.includes('view_mode=driver')
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              ...sakuraBundle,
              view_mode: isDrv ? 'driver' : 'customer'
            }
          }),
          { status: 200, headers: { 'Content-Type': 'application/json' } }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: [] }), {
        status: 200,
        headers: { 'Content-Type': 'application/json' }
      })
    }))

    const wrapper = mount(BillingReportsPage, {
      global: {
        stubs: {
          NuxtLink: { template: '<a><slot /></a>' }
        }
      }
    })
    await flushPromises()

    // 1. Customer Mode: All 3 Document Tabs (1, 2, 3) & Sub-Account Reconciliation Table are visible
    expect(wrapper.find('[data-testid="tab_btn_payment_request"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="tab_btn_car_activity"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="tab_btn_daily_working"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sel_billing_customer"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sel_billing_sub_account"]').exists()).toBe(true)

    const reconTbl = wrapper.find('[data-testid="tbl_sub_account_reconciliation"]')
    expect(reconTbl.exists()).toBe(true)
    expect(reconTbl.text()).toContain('Tanaka Kenji')
    expect(reconTbl.text()).toContain('Lê Thu Trang')
    expect(reconTbl.text()).toContain('133 km')

    // Customer Account Summary table shows per-contract totals + grand total across contracts (no merged fake ROP!)
    const cusSummaryTbl = wrapper.find('[data-testid="tbl_customer_contracts_summary"]')
    expect(cusSummaryTbl.exists()).toBe(true)
    expect(cusSummaryTbl.text()).toContain('CCA-C01')
    expect(cusSummaryTbl.text()).toContain('CCA-C02')
    expect(cusSummaryTbl.text()).toContain('89,785,124')

    // Click Lê Thu Trang row to auto-switch to her contract C02 & filter trips by sub_account_id=U-TRANG01
    await wrapper.find('[data-testid="row_sub_acc_U-TRANG01"]').trigger('click')
    await flushPromises()
    expect(requestedUrls.some(u => u.includes('contract_id=C02') && u.includes('sub_account_id=U-TRANG01'))).toBe(true)

    // 2. Switch to Driver Mode: Document Tab 1 disappears; ONLY Document Tabs 2 & 3 remain!
    await wrapper.find('[data-testid="mode_tab_driver"]').trigger('click')
    await flushPromises()

    expect(wrapper.find('[data-testid="tab_btn_payment_request"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="tab_btn_car_activity"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="tab_btn_daily_working"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="tab_billing_car_activity"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sel_billing_driver"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="sel_billing_driver_vehicle"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="strip_driver_control_summary"]').exists()).toBe(true)
    expect(requestedUrls.some(u => u.includes('view_mode=driver') && u.includes('driver_id=D01'))).toBe(true)
  })

  it('locks company logo dimensions and multi-column headers in both PDF print HTML and Word (.docx) exports without layout distortion', () => {
    const bundle = createSampleStatementBundle()

    // 1. Validate lossless 96x72 RGBA PNG company logo bytes & real zlib IDAT decompression
    const png = getCompanyLogoPngBytes()
    expect(Array.from(png.slice(0, 8))).toEqual([137, 80, 78, 71, 13, 10, 26, 10])
    const dv = new DataView(png.buffer, png.byteOffset, png.byteLength)
    expect(dv.getUint32(16, false)).toBe(96)
    expect(dv.getUint32(20, false)).toBe(72)
    const idatLen = dv.getUint32(33, false)
    const inflated = inflateSync(Buffer.from(png.subarray(41, 41 + idatLen)))
    expect(inflated.length).toBe(72 * (1 + 96 * 4))

    // 2. Validate both .docx archives embed word/media/company_logo.png + locked wp:inline drawing in fixed-width header cell
    const ropDocx = buildPaymentRequestDocxBytes(bundle)
    const dwrDocx = buildDailyWorkingReportDocxBytes(bundle.terms, bundle.activity_days[1]!)
    const ropAscii = new TextDecoder('latin1').decode(ropDocx)
    const dwrAscii = new TextDecoder('latin1').decode(dwrDocx)
    for (const raw of [ropAscii, dwrAscii]) {
      expect(raw).toContain('word/media/company_logo.png')
      expect(raw).toContain('Target="media/company_logo.png"')
      expect(raw).toContain('Extension="png" ContentType="image/png"')
      expect(raw).toContain('<wp:inline')
      expect(raw).toContain('noChangeAspect="1"')
    }

    // 3. Validate PDF Print HTML for both reports locks SVG width/height attributes & A4 multi-column header CSS
    const ropTab = mount(BillingPaymentRequestTab, {
      props: {
        bundle: {
          ...bundle,
          bank_accounts: [
            { bank_line: 'A/C No at MIZUHO BANK, LTD - Hanoi Branch (SWIFT code: MHCBVNVX)', account_line: 'VND: H15-795-019072' },
            { bank_line: 'A/C No at VIETCOMBANK-Hoan Kiem Branch (SWIFT code: BFTVVNVX)', account_line: 'VND: 0301000393968' },
            { bank_line: 'A/C No at MUFG, LTD - Hanoi Branch (SWIFT code: BOTKVNV5)', account_line: 'VND: 541125' },
            { bank_line: 'A/C No at SUMITOMO MITSUI BANKING CORPORATION - Hanoi Branch (SWIFT code: SMBCVNVX)', account_line: 'VND: 10085201' },
            { bank_line: 'A/C No at BIDV So giao dich 1 Branch (SWIFT code: BIDVVNVX)', account_line: 'VND: 8600426686' }
          ]
        }
      }
    })
    const dwrTab = mount(BillingDailyWorkingReportTab, {
      props: { bundle, selectedDateIso: '2026-11-25' }
    })

    const ropLogo = ropTab.find('svg.report-company-logo')
    expect(ropLogo.exists()).toBe(true)
    expect(ropLogo.attributes('width')).toBe('44')
    expect(ropLogo.attributes('height')).toBe('32')

    const dwrLogo = dwrTab.find('svg.report-company-logo')
    expect(dwrLogo.exists()).toBe(true)
    expect(dwrLogo.attributes('width')).toBe('36')
    expect(dwrLogo.attributes('height')).toBe('26')

    const ropPrintDoc = buildPrintWindowHtmlDocument(
      'Request_of_Payment_M30-25_Dec-2026',
      ropTab.find('[data-testid="paper_request_of_payment"]').element.innerHTML,
      false
    )
    const dwrPrintDoc = buildPrintWindowHtmlDocument(
      'Daily_Working_Report_29E-440.32_2026-11-25',
      dwrTab.find('[data-testid="paper_daily_working_report"]').element.innerHTML,
      true
    )
    expect(ropPrintDoc).toContain('svg.report-company-logo')
    expect(ropPrintDoc).toContain('max-width: 44px !important;')
    expect(ropPrintDoc).toContain('.rop-header-grid')
    expect(ropPrintDoc).toContain('grid-template-columns: 66% 32% !important;')
    expect(ropPrintDoc).toContain('margin: 0mm !important;')
    expect(ropPrintDoc).toContain('grid-column: auto !important;')
    expect(ropPrintDoc).toContain('overflow: visible !important;')
    expect(ropPrintDoc).toContain('table-layout: fixed !important;')

    expect(dwrPrintDoc).toContain('margin: 0mm !important;')
    expect(dwrPrintDoc).toContain('svg.report-company-logo.report-company-logo--sm')
    expect(dwrPrintDoc).toContain('max-width: 36px !important;')
    expect(dwrPrintDoc).toContain('.dwr-header-grid')
    expect(dwrPrintDoc).toContain('grid-template-columns: 42% 29% 28% !important;')

    const scratchDir = resolve(
      '/home/dungdao/.gemini/antigravity/brain/67eb62be-197a-42bf-aad0-fd2d4c7d63a6/scratch'
    )
    mkdirSync(scratchDir, { recursive: true })
    writeFileSync(resolve(scratchDir, 'verify_print_rop_raw.html'), ropPrintDoc)
    writeFileSync(resolve(scratchDir, 'verify_print_dwr_raw.html'), dwrPrintDoc)
  })

  it('guarantees zero horizontal/vertical overflow in DOCX XML and exact Km contract + Fuel charge parity across UI, DOCX, and XLSX', () => {
    const base = createSampleStatementBundle()
    // Stress-test decimal Norm (8.6 L/100km on Camry C01: 2,200 / 100 * 8.6 = 189.2 L * 20,843 = 3,943,495.6 -> 3,943,496 VND)
    // AND all 4 optional surcharges + 5 bank accounts simultaneously
    const fiveBanks = [
      { bank_line: 'A/C No at MIZUHO BANK, LTD - Hanoi Branch (SWIFT code: MHCBVNVX)', account_line: 'VND: H15-795-019072' },
      { bank_line: 'A/C No at VIETCOMBANK - Thang Long Branch (SWIFT code: BFTVVNVX)', account_line: 'VND: 0491-000-198822' },
      { bank_line: 'A/C No at MUFG BANK, LTD - Hanoi Branch (SWIFT code: BOTKVNVX)', account_line: 'VND: 100-029384-001' },
      { bank_line: 'A/C No at SUMITOMO MITSUI BANKING CORP - Hanoi Branch (SMBC)', account_line: 'VND: 3001-098712-004' },
      { bank_line: 'A/C No at BIDV - Cau Giay Branch (SWIFT code: BIDVVNVX)', account_line: 'VND: 2151-000-3847561' }
    ]
    const extremeBundle: BillingStatementBundleDto = {
      ...base,
      bank_accounts: fiveBanks,
      terms: {
        ...base.terms,
        contract_id: 'C01',
        cca_no: 'CCA-C01',
        customer_name: 'SAKURA ELECTRONICS VIETNAM CO., LTD',
        plate_no: '29LD-321.10',
        vehicle_model: 'TOYOTA CAMRY 2.5Q',
        monthly_km_quota: 2200,
        fuel_norm_l_per_100km: 8.6,
        fuel_price_ex_vat_vnd: 20843
      },
      calculation: {
        ...base.calculation,
        monthly_km_quota: 2200,
        effective_km_quota: 2400,
        total_actual_km: 2650,
        excess_km: 250,
        excess_km_rate_vnd: 9400,
        excess_km_charge_vnd: 2350000,
        fuel_norm_l_per_100km: 8.6,
        fuel_consumption_liters: 189.2,
        fuel_price_ex_vat_vnd: 20843,
        fuel_charge_vnd: 3943496,
        total_sunday_sub_days: 1,
        sunday_sub_charge_vnd: 1470000,
        total_national_holiday_days: 1,
        national_holiday_charge_vnd: 1920000,
        total_overnight_nights: 2,
        overnight_charge_vnd: 1040000
      }
    }

    const ropTab = mount(BillingPaymentRequestTab, { props: { bundle: extremeBundle } })
    const uiText = ropTab.text()
    expect(uiText).toContain('Km contract')
    expect(uiText).toContain('2,200')
    expect(uiText).toContain('8.6')
    expect(uiText).toContain('189.2')
    expect(uiText).toContain('3,943,496')

    const extremeRopDocx = buildPaymentRequestDocxBytes(extremeBundle)
    const extremeRopXml = new TextDecoder().decode(extremeRopDocx)
    expect(extremeRopXml).toContain('Km contract')
    expect(extremeRopXml).toContain('[(2,200 km x 8.6/100) x 20,843 ')
    expect(extremeRopXml).toContain('3,943,496')
    expect(extremeRopXml).toContain('o. Over distance :')
    expect(extremeRopXml).toContain('o. Sunday &amp; substitute :')
    expect(extremeRopXml).toContain('o. National days :')
    expect(extremeRopXml).toContain('o. Over night :')

    // Every table width in Portrait DOCX must fit inside 10,506 dxa printable width
    const portraitWidths = Array.from(extremeRopXml.matchAll(/<w:tblW w:w="(\d+)" w:type="dxa"\/>/g)).map(m => Number(m[1]))
    expect(portraitWidths.length).toBeGreaterThanOrEqual(3)
    for (const w of portraitWidths) {
      expect(w).toBeLessThanOrEqual(10506)
    }

    // SPOT contract (monthly_km_quota = 0) falls back cleanly to "Km actual trips" & actual trip distance
    const spotBundle: BillingStatementBundleDto = {
      ...extremeBundle,
      terms: { ...extremeBundle.terms, rental_model: 'SPOT', monthly_km_quota: 0 },
      calculation: {
        ...extremeBundle.calculation,
        monthly_km_quota: 0,
        total_actual_km: 410,
        fuel_norm_l_per_100km: 8.6,
        fuel_consumption_liters: 35.26,
        fuel_charge_vnd: 734924
      }
    }
    const spotRopXml = new TextDecoder().decode(buildPaymentRequestDocxBytes(spotBundle))
    expect(spotRopXml).toContain('Km actual trips')
    expect(spotRopXml).toContain('[(410 km x 8.6/100) x 20,843 ')
    expect(spotRopXml).toContain('734,924')

    // Excel formula parity check (ROUND(C26/100*C27,2) and ROUND(C28*ROUND(C29,0),0))
    const extremeXlsxXml = new TextDecoder().decode(buildMonthlyBillingXlsxBytes(extremeBundle))
    expect(extremeXlsxXml).toContain('<f>ROUND(C26/100*C27,2)</f><v>189.2</v>')
    expect(extremeXlsxXml).toContain('<f>ROUND(C28*ROUND(C29,0),0)</f><v>3943496</v>')

    // Landscape DOCX check: zero-padding outer wrapper & every table width <= 15,838 dxa printable width
    const buDay: DailyActivityRowDto = {
      ...base.activity_days[0]!,
      plate_no: '30K-778.99',
      vehicle_model: 'Toyota Camry 2.0G',
      is_substitute_vehicle: true,
      driver_name: 'Đỗ Văn Sơn (Lái thay)'
    }
    const buDwrDocx = buildDailyWorkingReportDocxBytes(extremeBundle.terms, buDay)
    const buDwrXml = new TextDecoder().decode(buDwrDocx)
    expect(buDwrXml).toContain('30K-778.99 (BU thay 29LD-321.10)')
    expect(buDwrXml).toContain('<w:tcMar><w:top w:w="0" w:type="dxa"/><w:left w:w="0" w:type="dxa"/><w:bottom w:w="0" w:type="dxa"/><w:right w:w="0" w:type="dxa"/></w:tcMar>')
    const landscapeWidths = Array.from(buDwrXml.matchAll(/<w:tblW w:w="(\d+)" w:type="dxa"\/>/g)).map(m => Number(m[1]))
    expect(landscapeWidths.length).toBeGreaterThanOrEqual(4)
    for (const w of landscapeWidths) {
      expect(w).toBeLessThanOrEqual(15838)
    }

    const scratchDir = resolve(
      '/home/dungdao/.gemini/antigravity/brain/67eb62be-197a-42bf-aad0-fd2d4c7d63a6/scratch'
    )
    mkdirSync(scratchDir, { recursive: true })
    writeFileSync(resolve(scratchDir, 'verify_request_of_payment_extreme.docx'), extremeRopDocx)
    writeFileSync(resolve(scratchDir, 'verify_daily_working_report_bu.docx'), buDwrDocx)
  })
})
