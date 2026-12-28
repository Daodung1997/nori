import tailwindcss from '@tailwindcss/vite'

export default defineNuxtConfig({
  compatibilityDate: '2026-07-01',
  srcDir: 'src/',
  serverDir: 'src/server',
  ssr: false,
  devtools: { enabled: process.env.NODE_ENV !== 'production' },

  routeRules: {
    '/**': {
      headers: {
        'X-Content-Type-Options': 'nosniff',
        'X-Frame-Options': 'DENY',
        'Referrer-Policy': 'strict-origin-when-cross-origin',
        'Permissions-Policy': 'camera=(), microphone=(), payment=()',
        'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
        'X-Permitted-Cross-Domain-Policies': 'none',
        'Cross-Origin-Opener-Policy': 'same-origin'
      }
    }
  },

  experimental: {
    viteEnvironmentApi: true
  },

  runtimeConfig: {
    public: {
      // Leave blank unless explicitly overridden so resolveApiBase() connects
      // localhost / 127.0.0.1 -> http://localhost:8088/api/v1 (Local Rust BE)
      // and deployed production sites -> https://nori-api-server.onrender.com/api/v1 (Render BE)
      apiBase: process.env.NUXT_PUBLIC_API_BASE || ''
    }
  },

  app: {
    head: {
      title: 'NORI Control — Quản trị & Điều phối Đội xe',
      meta: [
        { charset: 'utf-8' },
        { name: 'viewport', content: 'width=device-width, initial-scale=1' },
        { name: 'theme-color', content: '#1E3A8A' },
        { name: 'apple-mobile-web-app-title', content: 'NORI Control' },
        {
          name: 'description',
          content: 'NORI Control — Trung tâm Điều phối & Quản trị Đội xe đa ngôn ngữ (VI / JA / EN)'
        }
      ],
      link: [
        { rel: 'icon', type: 'image/x-icon', href: '/favicon.ico' },
        { rel: 'icon', type: 'image/png', sizes: '32x32', href: '/favicon-32x32.png' },
        { rel: 'icon', type: 'image/png', sizes: '16x16', href: '/favicon-16x16.png' },
        { rel: 'apple-touch-icon', sizes: '180x180', href: '/apple-touch-icon.png' },
        { rel: 'manifest', href: '/site.webmanifest' },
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
