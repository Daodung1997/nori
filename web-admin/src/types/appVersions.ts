import { resolveApiBase } from '~/lib/noriApi'

export interface AppVersionRow {
  id: string
  app_code: 'CUSTOMER' | 'DRIVER'
  platform: 'ANDROID' | 'IOS'
  version_name: string
  build_number: number
  min_supported_version: string
  force_update: boolean
  status: 'active' | 'draft' | 'deprecated'
  package_type: string
  bundle_id: string
  file_name: string
  file_size_bytes: number
  checksum_sha256: string
  download_url: string
  ota_manifest_url: string
  store_url: string
  release_notes_vi: string
  release_notes_ja: string
  release_notes_en: string
  released_by: string
  released_at: string
}

export interface VersionSummary {
  total_releases: number
  active_count: number
  force_update_count: number
  customer_latest_android: string
  customer_latest_ios: string
  driver_latest_android: string
  driver_latest_ios: string
}

export function resolveServerOrigin(): string {
  return resolveApiBase().replace(/\/api\/v1\/?$/, '')
}

export function resolveDownloadHref(url: string): string {
  if (!url) return '#'
  if (url.startsWith('http://') || url.startsWith('https://')) return url
  return `${resolveServerOrigin()}${url.startsWith('/') ? '' : '/'}${url}`
}
