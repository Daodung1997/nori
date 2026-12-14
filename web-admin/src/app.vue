<template>
  <div>
    <NuxtLayout>
      <NuxtPage />
    </NuxtLayout>
  </div>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useHead } from '#imports'
import { useNori } from '~/composables/useNori'

const { bi } = useNori()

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
</script>
