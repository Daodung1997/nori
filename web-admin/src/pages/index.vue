<template>
  <div class="nr-auth-wrap">
    <div class="flex flex-col items-center gap-3">
      <img :src="adminLogoUrl" alt="NORI Control" class="w-14 h-14 rounded-2xl shadow-lg border border-white/30">
      <div class="text-white/90 text-sm font-semibold tracking-wide">NORI Control...</div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { onMounted } from 'vue'
import { definePageMeta, navigateTo } from '#imports'
import { getAuthToken } from '~/lib/noriApi'
import adminLogoUrl from '~/assets/images/nori-admin-logo.png'

definePageMeta({ layout: 'auth' })

onMounted(() => {
  const target = getAuthToken() ? '/dispatch' : '/login'
  void navigateTo(target, { replace: true })
})
</script>
