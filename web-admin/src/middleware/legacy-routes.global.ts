import { defineNuxtRouteMiddleware, navigateTo } from '#app'

const LEGACY_ROUTE_MAP: Record<string, string> = {
  '/scr_web_001': '/login',
  '/scr_web_002': '/forgot-password',
  '/scr_web_003': '/reset-password',
  '/scr_web_004': '/dispatch',
  '/scr_web_005': '/dispatch',
  '/scr_web_006': '/vehicles',
  '/scr_web_007': '/drivers',
  '/scr_web_008': '/customers',
  '/scr_web_009': '/customers',
  '/scr_web_009-1': '/customers/detail',
  '/scr_web_009-2': '/customers/form',
  '/scr_web_010': '/contracts',
  '/scr_web_011': '/contracts/form',
  '/scr_web_012': '/customer-accounts',
  '/scr_web_013': '/customer-accounts/form',
  '/scr_web_014': '/branches',
  '/scr_web_015': '/admin-accounts',
  '/scr_web_016': '/admin-accounts/form',
  '/scr_web_017': '/mileage',
  '/scr_web_018': '/chat',
  '/scr_web_019': '/settings'
}

export default defineNuxtRouteMiddleware((to) => {
  const path = to.path
  if (path === '/index.html' || path === '/INDEX.HTML') {
    return navigateTo({ path: '/', query: to.query }, { replace: true })
  }

  const cleaned = path.replace(/\.html$/i, '').toLowerCase()
  const mapped = LEGACY_ROUTE_MAP[cleaned]
  if (mapped) {
    return navigateTo({ path: mapped, query: to.query }, { replace: true })
  }
})
