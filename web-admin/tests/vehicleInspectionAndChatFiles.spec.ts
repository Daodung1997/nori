import { flushPromises, mount } from '@vue/test-utils'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import ChatPage from '~/pages/chat.vue'
import VehiclesPage from '~/pages/vehicles/index.vue'
import { useNori } from '~/composables/useNori'

vi.mock('vue-router', () => ({
  useRoute: () => ({ path: '/vehicles', query: {}, fullPath: '/vehicles' }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() })
}))

describe('Vehicle Inspection 1-Month Advance Alerts & Chat S3 File/HEIC Attachments', () => {
  beforeEach(() => {
    const nori = useNori()
    nori.setLang('vi', true)
    nori.toasts.value = []
  })

  it('displays 1-month advance inspection warning banner and highlights due/overdue vehicle rows in red', async () => {
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = String(input)
      if (url.includes('/branches')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: { items: [{ id: 'BR-01', code: 'HN', name_vi: 'Hà Nội', name_ja: 'ハノイ', name_en: 'Hanoi', status: 'active' }] }
          }),
          { status: 200 }
        )
      }
      if (url.includes('/vehicles')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              total: 2,
              idle_vehicles: [],
              inspection_due_count: 1,
              inspection_soon_count: 1,
              inspection_alerts: [
                {
                  id: 'V09',
                  plate: '29K-999.09',
                  model: 'Toyota Innova',
                  branch: 'HN',
                  inspection_expiry_date: '2026-12-17',
                  inspection_days_left: -4,
                  inspection_status: 'DUE'
                },
                {
                  id: 'V03',
                  plate: '30K-333.03',
                  model: 'Ford Everest',
                  branch: 'HN',
                  inspection_expiry_date: '2026-12-29',
                  inspection_days_left: 8,
                  inspection_status: 'EXPIRING_SOON'
                }
              ],
              items: [
                {
                  id: 'V09',
                  branch: 'HN',
                  branch_id: 'BR-01',
                  plate: '29K-999.09',
                  model: 'Toyota Innova',
                  seats: 7,
                  minLicense: 'B2',
                  color_vi: 'Bạc',
                  color_ja: 'シルバー',
                  color_en: 'Silver',
                  odo: 48200,
                  idleDays: 0,
                  inspection_expiry_date: '2026-12-17',
                  inspection_days_left: -4,
                  inspection_status: 'DUE',
                  maintPeriods: []
                },
                {
                  id: 'V03',
                  branch: 'HN',
                  branch_id: 'BR-01',
                  plate: '30K-333.03',
                  model: 'Ford Everest',
                  seats: 7,
                  minLicense: 'B2',
                  color_vi: 'Đen',
                  color_ja: 'ブラック',
                  color_en: 'Black',
                  odo: 21500,
                  idleDays: 0,
                  inspection_expiry_date: '2026-12-29',
                  inspection_days_left: 8,
                  inspection_status: 'EXPIRING_SOON',
                  maintPeriods: []
                }
              ]
            }
          }),
          { status: 200 }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: {} }), { status: 200 })
    })

    const wrapper = mount(VehiclesPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    const banner = wrapper.find('[data-testid="bnr_inspection_expiry"]')
    expect(banner.exists()).toBe(true)
    expect(banner.text()).toContain('1 xe đã đến hạn')
    expect(banner.text()).toContain('1 xe sắp hết hạn trong ≤ 30 ngày')

    const dueRow = wrapper.find('[data-testid="row_vehicle_V09"]')
    expect(dueRow.attributes('data-inspection-status')).toBe('DUE')
    expect(dueRow.classes()).toContain('row-danger')

    const soonRow = wrapper.find('[data-testid="row_vehicle_V03"]')
    expect(soonRow.attributes('data-inspection-status')).toBe('EXPIRING_SOON')
    expect(soonRow.classes()).toContain('row-warn')
  })

  it('renders Excel, PDF, iPhone HEIC attachments and 2-month auto-expired S3 notice in ChatPage', async () => {
    vi.spyOn(globalThis, 'fetch').mockImplementation(async (input) => {
      const url = String(input)
      if (url.includes('/chat/rooms/ROOM-TRIP-101/messages')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: [
              {
                id: 'MSG-HEIC-1',
                room_id: 'ROOM-TRIP-101',
                sender_role: 'CUS',
                sender_name: 'Tanaka Kenji',
                is_own_message: false,
                orig_lang: 'ja',
                orig_text: '📷 画像を送信: IMG_9012.HEIC',
                display_text: '📷 Đã gửi ảnh: IMG_9012.HEIC',
                translations: { vi: '📷 Đã gửi ảnh: IMG_9012.HEIC' },
                attachment: {
                  id: 'ATT-HEIC-1',
                  file_name: 'IMG_9012.HEIC',
                  file_ext: 'heic',
                  content_type: 'image/heic',
                  category: 'IMAGE',
                  size_bytes: 1843200,
                  storage_backend: 'S3',
                  s3_key: 'chat-attachments/2026/12/ROOM-TRIP-101/ATT-HEIC-1_IMG_9012.HEIC',
                  download_path: '/chat/attachments/ATT-HEIC-1/download',
                  preview_path: null,
                  is_heic: true,
                  is_expired_deleted: false,
                  expires_at: '2027-02-19T00:00:00Z'
                },
                time: '09:15',
                created_at: '2026-12-21T02:15:00Z'
              },
              {
                id: 'MSG-EXP-2',
                room_id: 'ROOM-TRIP-101',
                sender_role: 'ADMIN',
                sender_name: 'Admin NORI',
                is_own_message: true,
                orig_lang: 'vi',
                orig_text: '📊 Đã gửi file Excel: Doi_soat_T09.xlsx',
                display_text: '📊 Đã gửi file Excel: Doi_soat_T09.xlsx',
                translations: { vi: '📊 Đã gửi file Excel: Doi_soat_T09.xlsx' },
                attachment: {
                  id: 'ATT-OLD-2M',
                  file_name: 'Doi_soat_T09.xlsx',
                  file_ext: 'xlsx',
                  content_type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                  category: 'EXCEL',
                  size_bytes: 51200,
                  storage_backend: 'S3',
                  s3_key: 'chat-attachments/2026/09/ROOM-TRIP-101/ATT-OLD-2M.xlsx',
                  download_path: '/chat/attachments/ATT-OLD-2M/download',
                  preview_path: null,
                  is_heic: false,
                  is_expired_deleted: true,
                  expires_at: '2026-11-20T00:00:00Z'
                },
                time: '08:00',
                created_at: '2026-09-20T01:00:00Z'
              },
              {
                id: 'MSG-JPG-3',
                room_id: 'ROOM-TRIP-101',
                sender_role: 'DRV',
                sender_name: 'Phùng Văn Đạt',
                is_own_message: false,
                orig_lang: 'vi',
                orig_text: '📷 Đã gửi ảnh: lobby_pickup.jpg',
                display_text: '📷 Đã gửi ảnh: lobby_pickup.jpg',
                translations: { vi: '📷 Đã gửi ảnh: lobby_pickup.jpg' },
                attachment: {
                  id: 'ATT-JPG-3',
                  file_name: 'lobby_pickup.jpg',
                  file_ext: 'jpg',
                  content_type: 'image/jpeg',
                  category: 'IMAGE',
                  size_bytes: 245760,
                  storage_backend: 'S3',
                  s3_key: 'chat-attachments/2026/12/ROOM-TRIP-101/ATT-JPG-3_lobby_pickup.jpg',
                  download_path: '/chat/attachments/ATT-JPG-3/download',
                  preview_path: '/chat/attachments/ATT-JPG-3/preview',
                  is_heic: false,
                  is_expired_deleted: false,
                  expires_at: '2027-02-22T00:00:00Z'
                },
                time: '09:20',
                created_at: '2026-12-21T02:20:00Z'
              }
            ]
          }),
          { status: 200 }
        )
      }
      if (url.includes('/chat/rooms')) {
        return new Response(
          JSON.stringify({
            ok: true,
            data: {
              total: 1,
              items: [
                {
                  id: 'ROOM-TRIP-101',
                  room_type: 'TRIP_GROUP',
                  booking_no: 'CT-2612-0001',
                  perspective_title: 'Tanaka & Hùng',
                  title_vi: 'CT-2612-0001 · Tanaka & Hùng',
                  title_ja: 'CT-2612-0001 · Tanaka & Hùng',
                  title_en: 'CT-2612-0001 · Tanaka & Hùng',
                  sub_vi: '29LD-321.10',
                  sub_ja: '29LD-321.10',
                  sub_en: '29LD-321.10',
                  customer_label: 'Tanaka',
                  driver_label: 'Hùng',
                  unread_count: 0,
                  last_message_vi: 'IMG_9012.HEIC',
                  last_message_ja: 'IMG_9012.HEIC',
                  last_message_en: 'IMG_9012.HEIC',
                  last_message_time: '09:15'
                }
              ]
            }
          }),
          { status: 200 }
        )
      }
      return new Response(JSON.stringify({ ok: true, data: {} }), { status: 200 })
    })

    const wrapper = mount(ChatPage, {
      global: { stubs: { NuxtLink: { template: '<a><slot /></a>' } } }
    })
    await flushPromises()

    expect(wrapper.find('[data-testid="btn_admin_attach_file"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="inp_admin_chat_file"]').attributes('multiple')).toBeDefined()
    expect(wrapper.find('[data-testid="chat_att_ATT-HEIC-1"]').text()).toContain('iPhone HEIC')
    expect(wrapper.find('[data-testid="chat_att_ATT-HEIC-1"]').text()).toContain('IMG_9012.HEIC')
    expect(wrapper.find('[data-testid="chat_att_ATT-OLD-2M"]').text()).toContain('2 tháng')
    expect(wrapper.text()).not.toContain('📷 Đã gửi ảnh:')

    const previewBtn = wrapper.find('[data-testid="btn_preview_img_ATT-JPG-3"]')
    expect(previewBtn.exists()).toBe(true)
    await previewBtn.trigger('click')
    expect(document.body.querySelector('[data-testid="dlg_admin_chat_lightbox"]')).not.toBeNull()
    wrapper.unmount()
  })
})
