<template>
  <div class="min-h-screen flex flex-col">
    <NoriTopProgressBar />
    <div class="flex-1">
      <slot />
    </div>
    <NoriToastContainer />
  </div>
</template>

<script setup lang="ts">
import NoriTopProgressBar from '~/components/nori/NoriTopProgressBar.vue'
import NoriToastContainer from '~/components/nori/NoriToastContainer.vue'
</script>
