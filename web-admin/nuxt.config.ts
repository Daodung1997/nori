import tailwindcss from '@tailwindcss/vite'

export default defineNuxtConfig({
  compatibilityDate: '2026-07-01',
  srcDir: 'src/',
  ssr: false,
  devtools: { enabled: true },

  experimental: {
    viteEnvironmentApi: true
  },

  runtimeConfig: {
    public: {
      apiBase: process.env.NUXT_PUBLIC_API_BASE || 'https://nori-api-server.onrender.com/api/v1'
    }
  },

  app: {
    head: {
      title: 'NORI (ノリ) v0.2 — Hệ thống Cho thuê & Điều phối Xe',
      meta: [
        { charset: 'utf-8' },
        { name: 'viewport', content: 'width=device-width, initial-scale=1' },
        {
          name: 'description',
          content: 'NORI v0.2 — Hệ thống Cho thuê & Điều phối Xe đa ngôn ngữ (VI / JA / EN) — Web Quản trị & Điều phối'
        }
      ],
      link: [
        { rel: 'preconnect', href: 'https://fonts.googleapis.com' },
        { rel: 'preconnect', href: 'https://fonts.gstatic.com', crossorigin: '' },
        {
          rel: 'stylesheet',
          href: 'https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700;800;900&family=Noto+Sans+JP:wght@400;500;700;800&display=swap'
        }
      ]
    }
  },

  css: [
    '~/assets/css/globals.css'
  ],

  vite: {
    plugins: [
      tailwindcss()
    ]
  }
})
