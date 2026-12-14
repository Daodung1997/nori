<template>
  <div class="min-h-screen flex flex-col">
    <div class="flex-1">
      <slot />
    </div>
    <NoriToastContainer />
  </div>
</template>

<script setup lang="ts">
import NoriToastContainer from '~/components/nori/NoriToastContainer.vue'
</script>
