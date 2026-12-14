<template>
  <div v-if="toasts.length" class="nr-toast-wrap">
    <div
      v-for="item in toasts"
      :key="item.id"
      class="nr-toast"
      :class="item.type"
    >
      <div class="flex-1">
        <b>{{ item.type === 'Error' ? '⚠️ ' : item.type === 'Warning' ? '🔔 ' : '✅ ' }}</b>{{ item.text }}
      </div>
      <button
        type="button"
        class="border-none bg-transparent cursor-pointer text-[#64748B] font-bold"
        @click="removeToast(item.id)"
      >
        ✕
      </button>
    </div>
  </div>
</template>

<script setup lang="ts">
import { useNori } from '~/composables/useNori'

const { toasts, removeToast } = useNori()
</script>
