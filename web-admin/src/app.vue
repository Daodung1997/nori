<template>
  <div>
    <Transition
      enter-active-class="transition-opacity duration-200"
      leave-active-class="transition-opacity duration-250"
      enter-from-class="opacity-0"
      leave-to-class="opacity-0"
    >
      <NoriAdminStartupSplash v-if="bootChecking" :stage="bootStage" />
    </Transition>

    <NuxtLayout v-if="!bootChecking">
      <NuxtPage />
    </NuxtLayout>
  </div>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useHead } from '#imports'
import NoriAdminStartupSplash from '~/components/nori/NoriAdminStartupSplash.vue'
import { useNori } from '~/composables/useNori'
import {
  verifyInitialAdminSessionRemote,
  type AdminBootStage
} from '~/lib/noriApi'
import {
  consumePostLoginRedirect,
  rememberPostLoginRedirect
} from '~/lib/noriNavigationHistory'

const route = useRoute()
const router = useRouter()
const { bi, setLang } = useNori()

const bootChecking = ref(true)
const bootStage = ref<AdminBootStage>('checking')

const dynamicTitle = computed(() =>
  bi(
    'NORI Control — Quản trị & Điều phối Đội xe',
    'NORI Control — 配車・フリート管理センター',
    'NORI Control — Fleet & Dispatch Command Center'
  )
)

useHead({
  title: dynamicTitle
})

onMounted(async () => {
  try {
    const result = await verifyInitialAdminSessionRemote({
      onStage: (stage) => {
        bootStage.value = stage
      }
    })
    const curPath = route.path || '/'
    const curFull = route.fullPath || curPath
    const isPublicAuthRoute =
      curPath === '/login'
      || curPath.startsWith('/forgot-password')
      || curPath.startsWith('/reset-password')

    if (result.authenticated) {
      if (result.account?.ui_lang) {
        setLang(result.account.ui_lang)
      }
      if (curPath === '/' || curPath === '/login') {
        const rawRedirect = typeof route.query?.redirect === 'string' ? route.query.redirect : null
        const destination = consumePostLoginRedirect(rawRedirect) || '/dispatch'
        await router.replace(destination)
      }
    } else if (!isPublicAuthRoute) {
      const redirectTarget = curPath !== '/' ? rememberPostLoginRedirect(curFull) : null
      await router.replace(
        redirectTarget
          ? { path: '/login', query: { redirect: redirectTarget } }
          : '/login'
      )
    }
  } finally {
    bootChecking.value = false
  }
})
</script>
