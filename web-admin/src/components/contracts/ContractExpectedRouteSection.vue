<template>
  <div
    class="sm:col-span-2 rounded-xl border border-blue-200/85 bg-blue-50/35 p-3 space-y-2.5"
    data-testid="sec_contract_expected_route"
  >
    <div class="flex flex-wrap items-center justify-between gap-1.5 border-b border-blue-200/70 pb-1.5">
      <div class="font-extrabold text-[13px] text-[#1E3A8A]">
        🧭 {{ bi(
          'Lộ trình Đón → Trả Dự kiến & Link Google Maps',
          '予定乗降ルート・Googleマップ経路リンク',
          'Expected Pickup → Drop-off Route & Google Maps Link'
        ) }}
      </div>
      <span class="badge info !text-[10.5px]">
        {{ bi(
          'Tự động gắn vào Lịch điều phối',
          '生成される配車予定に自動反映',
          'Auto-applied to generated trips'
        ) }}
      </span>
    </div>

    <NoriMultiStopRouteInput
      :route-value="routeValue"
      :maps-url-value="mapsUrlValue"
      :required="false"
      test-id-prefix="ct"
      :route-label="bi(
        'Lộ trình đón → trả dự kiến (Tùy chọn — Vẫn có thể vận hành ngay)',
        '予定乗降ルート（任意 — そのまま配車運行に利用可能）',
        'Expected Pickup → Drop-off Route (Optional — Ready for live dispatch)'
      )"
      :maps-label="bi(
        '🗺️ Link Google Maps lộ trình dự kiến',
        '🗺️ 予定ルートのGoogleマップURL',
        '🗺️ Expected Google Maps Route Link'
      )"
      :maps-url-error="mapsUrlError"
      :bi="bi"
      @update:route-value="emit('update:routeValue', $event)"
      @update:maps-url-value="emit('update:mapsUrlValue', $event)"
      @touch-maps-url="emit('touchMapsUrl')"
    />

    <div class="text-[11.2px] text-slate-600 leading-snug">
      💡 {{ bi(
        'Khi điền sẵn lộ trình dự kiến (hoặc chọn trên bản đồ), các chuyến điều phối sinh từ Hợp đồng sẽ có ngay điểm đón trả & chỉ đường Google Maps cho Tài xế và Khách hàng; vẫn có thể sửa riêng trên từng chuyến khi cần.',
        '予定ルートを設定すると、契約から自動生成される配車予定に乗降場所とGoogleマップ経路URLが即座に反映され、運転手・顧客アプリでそのまま運行できます（個別便での変更も可能）。',
        'Setting an expected route populates pickup/drop-off stops and Google Maps directions on all generated contract trips immediately, while allowing per-trip edits anytime.'
      ) }}
    </div>
  </div>
</template>

<script setup lang="ts">
import NoriMultiStopRouteInput from '~/components/nori/NoriMultiStopRouteInput.vue'
import { useNori } from '~/composables/useNori'

defineProps<{
  routeValue: string
  mapsUrlValue: string
  mapsUrlError?: string
}>()

const emit = defineEmits<{
  'update:routeValue': [val: string]
  'update:mapsUrlValue': [val: string]
  'touchMapsUrl': []
}>()

const { bi } = useNori()
</script>
