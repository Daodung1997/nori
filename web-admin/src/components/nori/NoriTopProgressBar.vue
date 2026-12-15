<template>
  <Transition name="nr-fade">
    <div
      v-if="visible"
      class="nr-top-loading-track"
      role="progressbar"
      aria-label="API Request Loading"
      data-testid="bar_global_api_loading"
    >
      <div class="nr-top-loading-bar" />
    </div>
  </Transition>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { pendingApiCountRef } from '~/lib/noriApi'

const visible = computed(() => pendingApiCountRef.value > 0)
</script>
