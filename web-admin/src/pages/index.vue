<template>
  <div class="nr-auth-wrap">
    <div class="text-white/80 text-sm font-medium">NORI...</div>
  </div>
</template>

<script setup lang="ts">
import { onMounted } from 'vue'
import { definePageMeta, navigateTo } from '#imports'
import { getAuthToken } from '~/lib/noriApi'

definePageMeta({ layout: 'auth' })

onMounted(() => {
  const target = getAuthToken() ? '/dispatch' : '/login'
  void navigateTo(target, { replace: true })
})
</script>
