<template>
  <div class="min-h-screen flex flex-col">
    <NoriTopProgressBar />
    <NoriWebHeader v-if="authReady" />
    <div v-if="authReady" class="flex-1">
      <slot />
    </div>
    <NoriMorningAlertQuickDrawer v-if="authReady" />
    <NoriConfirmDialog />
    <NoriToastContainer />
  </div>
</template>

<script setup lang="ts">
import { onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import NoriTopProgressBar from '~/components/nori/NoriTopProgressBar.vue'
import NoriWebHeader from '~/components/nori/NoriWebHeader.vue'
import NoriMorningAlertQuickDrawer from '~/components/nori/NoriMorningAlertQuickDrawer.vue'
import NoriConfirmDialog from '~/components/nori/NoriConfirmDialog.vue'
import NoriToastContainer from '~/components/nori/NoriToastContainer.vue'
import { getAuthToken, restoreAuthSession } from '~/lib/noriApi'

const route = useRoute()
const router = useRouter()
const authReady = ref(false)

function checkGuard(): void {
  if (!import.meta.client) return
  restoreAuthSession()
  if (!getAuthToken()) {
    authReady.value = false
    void router.replace('/login')
    return
  }
  authReady.value = true
}

onMounted(() => {
  checkGuard()
})

watch(
  () => route.fullPath,
  () => {
    checkGuard()
  }
)
</script>
