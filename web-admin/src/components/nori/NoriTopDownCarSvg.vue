<template>
  <svg
    :width="width"
    :height="height"
    viewBox="0 0 44 76"
    fill="none"
    xmlns="http://www.w3.org/2000/svg"
    class="block select-none pointer-events-none drop-shadow-[0_2px_4px_rgba(15,23,42,0.38)]"
  >
    <!-- Forward Directional Beam for Moving Vehicles -->
    <path
      v-if="moving"
      d="M 15 14 L 5 0 L 39 0 L 29 14 Z"
      :fill="palette.beam"
      opacity="0.45"
    />

    <!-- Crisp White Die-Cut Outer Chassis + Side Mirrors -->
    <path
      d="M 14 15.5 C 16.5 11.2 27.5 11.2 30 15.5 L 32.8 25.5 L 38.2 26.8 C 39.2 27.1 39.2 29.8 38 30 L 33.8 30.4 L 34 59.5 C 34 65.2 30.6 68.5 25.5 68.8 L 18.5 68.8 C 13.4 68.5 10 65.2 10 59.5 L 10.2 30.4 L 6 30 C 4.8 29.8 4.8 27.1 5.8 26.8 L 11.2 25.5 Z"
      fill="#FFFFFF"
    />

    <!-- Painted Aerodynamic Car Body -->
    <path
      d="M 15.6 17.2 C 17.8 13.6 26.2 13.6 28.4 17.2 L 31 26.4 L 36.2 27.6 L 36.2 29 L 31.6 29.3 L 31.8 59 C 31.8 63.6 29.1 66.4 25 66.6 L 19 66.6 C 14.9 66.4 12.2 63.6 12.2 59 L 12.4 29.3 L 7.8 29 L 7.8 27.6 L 13 26.4 Z"
      :fill="palette.body"
    />

    <!-- Hood Contour Lines -->
    <path
      d="M 16.5 18.5 L 15.2 25.5 M 27.5 18.5 L 28.8 25.5"
      stroke="#FFFFFF"
      stroke-opacity="0.32"
      stroke-width="1"
      stroke-linecap="round"
    />

    <!-- Dark Tinted Front Windshield (Wider curved glass toward front hood) -->
    <path
      d="M 14.2 34.2 L 15.8 26.5 C 19.2 24.6 24.8 24.6 28.2 26.5 L 29.8 34.2 C 25.2 32.8 18.8 32.8 14.2 34.2 Z"
      fill="#0F172A"
    />
    <!-- Front Windshield Reflection Highlight -->
    <path
      d="M 16.5 27.4 C 19.5 26.2 23 26.1 25.5 26.8 L 23.8 32.4 C 20.5 32.2 17.8 32.5 15.5 33.1 Z"
      fill="#FFFFFF"
      fill-opacity="0.22"
    />

    <!-- Glossy Roof Cabin Panel -->
    <rect
      x="14.6"
      y="35"
      width="14.8"
      height="16.2"
      rx="3.2"
      :fill="palette.roof"
    />

    <!-- Dark Tinted Rear Window (Narrower toward trunk) -->
    <path
      d="M 15 52.4 C 19.2 53.4 24.8 53.4 29 52.4 L 27.6 58.8 C 24.2 59.8 19.8 59.8 16.4 58.8 Z"
      fill="#0F172A"
    />

    <!-- Front LED Headlights (Indicates Front Nose of Car) -->
    <ellipse
      cx="16.4"
      cy="16.2"
      rx="2.1"
      ry="1.2"
      fill="#FEF9C3"
    />
    <ellipse
      cx="27.6"
      cy="16.2"
      rx="2.1"
      ry="1.2"
      fill="#FEF9C3"
    />

    <!-- Rear Ruby Taillights -->
    <rect
      x="13.8"
      y="64.6"
      width="4.5"
      height="1.6"
      rx="0.8"
      fill="#FCA5A5"
    />
    <rect
      x="25.7"
      y="64.6"
      width="4.5"
      height="1.6"
      rx="0.8"
      fill="#FCA5A5"
    />
  </svg>
</template>

<script setup lang="ts">
import { computed } from 'vue'

const props = withDefaults(
  defineProps<{
    state: string
    moving?: boolean
    width?: number
    height?: number
  }>(),
  {
    moving: false,
    width: 26,
    height: 44
  }
)

const palette = computed(() => {
  switch (props.state) {
    case 'on_trip':
      return { body: '#2563EB', roof: '#3B82F6', beam: '#60A5FA' }
    case 'pickup':
      return { body: '#7C3AED', roof: '#8B5CF6', beam: '#C4B5FD' }
    case 'waiting':
    case 'completed_today':
      return { body: '#059669', roof: '#10B981', beam: '#6EE7B7' }
    case 'monthly_off':
      return { body: '#0891B2', roof: '#06B6D4', beam: '#67E8F9' }
    case 'overdue':
    case 'need_sub':
      return { body: '#D97706', roof: '#F59E0B', beam: '#FCD34D' }
    case 'maintenance':
      return { body: '#DC2626', roof: '#EF4444', beam: '#FCA5A5' }
    default:
      return { body: '#475569', roof: '#64748B', beam: '#CBD5E1' }
  }
})
</script>
