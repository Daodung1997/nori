import { computed, ref } from 'vue'
import { useNori } from '~/composables/useNori'
import { normRoomType, type AdminQuickPromptDef, type PromptCategory } from '~/types/chat'

export const ADMIN_QUICK_PROMPTS: AdminQuickPromptDef[] = [
  // 1. Điểm đón (Pickup Point)
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách xác nhận lại giờ đón và điểm đón cụ thể giúp Điều phối ạ.',
    ja: 'お迎え時刻および迎車場所のご確認をお願いできますでしょうか。',
    en: 'Could you please confirm your exact pickup time and pickup location for Dispatch?'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Điều phối đã cập nhật điểm đón mới cho tài xế trên hệ thống.',
    ja: '新しい迎車場所をシステム上で運転手へ共有いたしました。',
    en: 'Dispatch has updated the new pickup location for the driver.'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng di chuyển tới đúng sảnh/cổng chính để đón khách nhé.',
    ja: '運転手さんは指定のロビー・正門前でのお迎えをお願いします。',
    en: 'Driver, please proceed directly to the designated lobby/main gate for pickup.'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Xe đã tới điểm đón và đang chờ quý khách tại sảnh chính ạ.',
    ja: '車両が迎車場所に到着し、正面ロビーでお待ちしております。',
    en: 'The vehicle has arrived at the pickup point and is waiting at the main lobby.'
  },
  {
    cat: 'pickup',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Điểm đón hạn chế đỗ lâu, nhờ quý khách chuẩn bị ra sảnh giúp tài xế nhé.',
    ja: '迎車場所は駐停車制限があるため、お早めにロビーへお越しいただけますでしょうか。',
    en: 'Stopping is restricted at the pickup zone; please head to the lobby when ready.'
  },
  // 2. Thời gian (Schedule & Waiting Time)
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Admin đã tiếp nhận yêu cầu và đang xử lý ngay ạ.',
    ja: '管理者にて承りました。直ちに対応いたします。',
    en: 'Admin has received your request and is handling it right away.'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách xác nhận lại giờ đón mong muốn giúp Điều phối nhé.',
    ja: 'ご希望のお迎え時刻をご確認いただけますでしょうか。',
    en: 'Could you please confirm your preferred pickup time for Dispatch?'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Điều phối đã báo tài xế điều chỉnh giờ đón theo yêu cầu của quý khách.',
    ja: 'ご要望通りお迎え時刻の変更を運転手へ伝達いたしました。',
    en: 'Dispatch has instructed the driver to adjust the pickup time as requested.'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Admin đã cập nhật lịch trình & xe thay thế trên hệ thống.',
    ja: '管理者よりスケジュール・代替車両をシステムへ更新いたしました。',
    en: 'Admin has updated the schedule and substitute vehicle on the system.'
  },
  {
    cat: 'time',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng xuất phát sớm 10 phút để đảm bảo đúng giờ đón khách nhé.',
    ja: '定刻通りお迎えできるよう、10分早めの出発をお願いします。',
    en: 'Driver, please depart 10 minutes early to ensure an on-time pickup.'
  },
  // 3. Vị trí (Live GPS & Vehicle Position)
  {
    cat: 'location',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng kiểm tra vị trí GPS khách vừa chia sẻ nhé.',
    ja: '運転手さんは共有されたGPS位置情報を確認してください。',
    en: 'Driver, please check the shared GPS location from the passenger.'
  },
  {
    cat: 'location',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế vui lòng gửi vị trí GPS hiện tại vào nhóm để khách tiện theo dõi nhé.',
    ja: 'お客様が確認できるよう、現在地のGPSをグループに共有してください。',
    en: 'Driver, please share your live GPS location in the group for the passenger.'
  },
  {
    cat: 'location',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách bấm nút chia sẻ vị trí GPS để tài xế tới đón chính xác ạ.',
    ja: '正確な迎車のため、GPS位置情報の共有ボタンを押していただけますでしょうか。',
    en: 'Could you tap the GPS share icon so the driver can locate you accurately?'
  },
  {
    cat: 'location',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Điều phối đang theo dõi GPS, xe hiện cách điểm đón khoảng 1,5 km ạ.',
    ja: 'GPSで確認したところ、車両は現在迎車場所から約1.5kmの地点にいます。',
    en: 'Dispatch checked GPS: the vehicle is currently about 1.5 km from the pickup point.'
  },
  // 4. Điểm trả (Drop-off Point & Route)
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nhờ quý khách xác nhận lại điểm trả khách hôm nay có thay đổi gì không ạ?',
    ja: '本日の降車場所に変更がないかご確認いただけますでしょうか。',
    en: "Could you confirm if there are any changes to today's drop-off location?"
  },
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Điều phối đã cập nhật điểm trả mới và thông báo cho tài xế rồi ạ.',
    ja: '新しい降車場所を更新し、運転手へ連絡いたしました。',
    en: 'Dispatch has updated the new drop-off location and notified the driver.'
  },
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế lưu ý trả khách đúng cổng khu công nghiệp / tòa nhà theo lộ trình nhé.',
    ja: '指定ルート通り、工業団地・ビルの指定ゲートでの降車をお願いします。',
    en: 'Driver, please drop the passenger off at the designated building/IP gate per route.'
  },
  {
    cat: 'dropoff',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Nếu cần ghé thêm điểm dừng trên đường về, quý khách cứ nhắn vào nhóm nhé.',
    ja: '途中の立ち寄り先がございましたら、こちらのグループへお知らせください。',
    en: 'If you need an extra stop along the way, please feel free to message here.'
  },
  // 5. Thời gian đến nơi (ETA & Completion)
  {
    cat: 'eta',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Xe đang di chuyển tới điểm đón, dự kiến khoảng 5 phút nữa sẽ tới.',
    ja: '現在車両が迎車場所へ向かっており、約5分で到着予定です。',
    en: 'The vehicle is heading to the pickup point and will arrive in about 5 minutes.'
  },
  {
    cat: 'eta',
    rooms: ['trip_group', 'drv_admin'],
    vi: 'Tài xế báo giúp Điều phối dự kiến mấy giờ xe sẽ tới nơi nhé.',
    ja: '到着予定時刻（ETA）を配車デスクまでお知らせください。',
    en: 'Driver, please update Dispatch with your estimated time of arrival (ETA).'
  },
  {
    cat: 'eta',
    rooms: ['trip_group', 'cus_admin'],
    vi: 'Tuyến đường đang hơi đông xe, thời gian đến nơi dự kiến chậm thêm khoảng 10 phút ạ.',
    ja: '道路がやや混雑しており、到着予定時刻が約10分遅れる見込みです。',
    en: 'Traffic is slightly heavy; estimated arrival time is delayed by about 10 minutes.'
  },
  {
    cat: 'eta',
    rooms: ['trip_group', 'cus_admin', 'drv_admin'],
    vi: 'Cảm ơn anh/chị, chúc một ngày làm việc tốt lành!',
    ja: 'ありがとうございます。本日もよろしくお願いいたします！',
    en: 'Thank you, have a great day!'
  }
]

export function foldSearchText(raw: string): string {
  return String(raw || '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[đĐ]/g, 'd')
    .toLowerCase()
    .trim()
}

export function useAdminChatPrompts(getRoomType: () => string) {
  const { lang, bi } = useNori()

  const promptSearchKw = ref('')
  const promptCat = ref<'all' | PromptCategory>('all')

  const promptCategories = computed(() => [
    { key: 'all' as const, label: bi('Tất cả', 'すべて', 'All') },
    { key: 'pickup' as const, label: bi('📍 Điểm đón', '📍 迎車', '📍 Pickup') },
    { key: 'time' as const, label: bi('⏰ Thời gian', '⏰ 時間', '⏰ Time') },
    { key: 'location' as const, label: bi('📡 Vị trí', '📡 位置', '📡 Location') },
    { key: 'dropoff' as const, label: bi('🏁 Điểm trả', '🏁 降車', '🏁 Drop-off') },
    { key: 'eta' as const, label: bi('⏱️ Đến nơi', '⏱️ 到着', '⏱️ ETA') }
  ])

  function promptCatBadge(cat: PromptCategory): string {
    switch (cat) {
      case 'pickup': return bi('Điểm đón', '迎車', 'Pickup')
      case 'time': return bi('Thời gian', '時間', 'Time')
      case 'location': return bi('Vị trí', '位置', 'Location')
      case 'dropoff': return bi('Điểm trả', '降車', 'Drop-off')
      case 'eta': return bi('Đến nơi', '到着', 'ETA')
    }
  }

  const filteredQuickPrompts = computed(() => {
    const curType = normRoomType(getRoomType() || 'trip_group')
    const kw = foldSearchText(promptSearchKw.value)
    const list = ADMIN_QUICK_PROMPTS.filter((item) => {
      if (promptCat.value !== 'all' && item.cat !== promptCat.value) return false
      if (!kw) return true
      const haystack = foldSearchText(`${item.vi} ${item.ja} ${item.en} ${promptCatBadge(item.cat)}`)
      return haystack.includes(kw)
    })
    return [...list]
      .sort((a, b) => {
        const aMatch = a.rooms.includes(curType) ? 0 : 1
        const bMatch = b.rooms.includes(curType) ? 0 : 1
        return aMatch - bMatch
      })
      .map(item => ({
        cat: item.cat,
        badge: promptCatBadge(item.cat),
        text: lang.value === 'ja' ? item.ja : (lang.value === 'en' ? item.en : item.vi)
      }))
  })

  function resetPromptFilter(): void {
    promptSearchKw.value = ''
    promptCat.value = 'all'
  }

  return {
    promptSearchKw,
    promptCat,
    promptCategories,
    filteredQuickPrompts,
    resetPromptFilter
  }
}
