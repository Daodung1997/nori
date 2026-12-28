import { buildGatewayTileUrl, mapEngineClientState } from '~/composables/useMapEngineClient'
import type { CarDrivingRouteResult } from '~/lib/multiStopRoute'

export type MapPickerMode = 'pin' | 'sat' | 'gmap'

export interface MapCameraState {
  lat: number
  lng: number
  zoom: number
}

export interface ResolvedRoutePin {
  index: number
  label: string
  coord: { lat: number, lng: number } | null
}

export interface PaintMapPickerCanvasParams {
  canvas: HTMLCanvasElement
  logicalWidth: number
  logicalHeight: number
  camera: MapCameraState
  mapMode: MapPickerMode
  carRoute: CarDrivingRouteResult
  routingLoading: boolean
  effectiveRoutingWaypoints: Array<{ lat: number, lng: number }>
  resolvedRoutePins: ResolvedRoutePin[]
  activeEditingIndex: number
  pickedPoint: { lat: number, lng: number }
  activePinColor: string
  displayPickedLabel: string
}

export function latLngToWorld(lat: number, lng: number, zoom: number): { wx: number, wy: number } {
  const scale = 256 * Math.pow(2, zoom)
  const clampedLat = Math.max(-85.0511, Math.min(85.0511, lat))
  const sinLat = Math.sin((clampedLat * Math.PI) / 180)
  const wx = ((lng + 180) / 360) * scale
  const wy = (0.5 - Math.log((1 + sinLat) / (1 - sinLat)) / (4 * Math.PI)) * scale
  return { wx, wy }
}

export function worldToLatLng(wx: number, wy: number, zoom: number): { lat: number, lng: number } {
  const scale = 256 * Math.pow(2, zoom)
  const lng = (wx / scale) * 360 - 180
  const n = Math.PI - (2 * Math.PI * wy) / scale
  const lat = (180 / Math.PI) * Math.atan(0.5 * (Math.exp(n) - Math.exp(-n)))
  return { lat, lng }
}

export function latLngToScreen(
  camera: MapCameraState,
  lat: number,
  lng: number,
  vw: number,
  vh: number
): { x: number, y: number } {
  const centerW = latLngToWorld(camera.lat, camera.lng, camera.zoom)
  const ptW = latLngToWorld(lat, lng, camera.zoom)
  return {
    x: ptW.wx - (centerW.wx - vw / 2),
    y: ptW.wy - (centerW.wy - vh / 2)
  }
}

export function screenToLatLng(
  camera: MapCameraState,
  sx: number,
  sy: number,
  vw: number,
  vh: number
): { lat: number, lng: number } {
  const centerW = latLngToWorld(camera.lat, camera.lng, camera.zoom)
  const wx = centerW.wx - vw / 2 + sx
  const wy = centerW.wy - vh / 2 + sy
  return worldToLatLng(wx, wy, camera.zoom)
}

export function computeBestFitCamera(
  pts: Array<{ lat: number, lng: number }>,
  logicalWidth: number,
  logicalHeight: number
): MapCameraState | null {
  if (pts.length === 0) return null
  if (pts.length === 1) {
    return {
      lat: pts[0]!.lat,
      lng: pts[0]!.lng,
      zoom: 14
    }
  }

  let minLat = pts[0]!.lat
  let maxLat = pts[0]!.lat
  let minLng = pts[0]!.lng
  let maxLng = pts[0]!.lng
  for (const p of pts) {
    if (p.lat < minLat) minLat = p.lat
    if (p.lat > maxLat) maxLat = p.lat
    if (p.lng < minLng) minLng = p.lng
    if (p.lng > maxLng) maxLng = p.lng
  }

  const usableW = Math.max(140, logicalWidth - 120)
  const usableH = Math.max(120, logicalHeight - 110)
  let bestZoom = 9
  for (let z = 15; z >= 8; z--) {
    const p1 = latLngToWorld(maxLat, minLng, z)
    const p2 = latLngToWorld(minLat, maxLng, z)
    if (Math.abs(p2.wx - p1.wx) <= usableW && Math.abs(p2.wy - p1.wy) <= usableH) {
      bestZoom = z
      break
    }
  }
  const tl = latLngToWorld(maxLat, minLng, bestZoom)
  const br = latLngToWorld(minLat, maxLng, bestZoom)
  const center = worldToLatLng((tl.wx + br.wx) / 2, (tl.wy + br.wy) / 2, bestZoom)
  return {
    lat: center.lat,
    lng: center.lng,
    zoom: bestZoom
  }
}

function tileUrlsFor(style: 'pin' | 'sat', z: number, x: number, y: number): string[] {
  if (style === 'sat') {
    return [
      `https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z}/${y}/${x}`,
      `https://tile.openstreetmap.de/${z}/${x}/${y}.png`
    ]
  }
  const sub = ['a', 'b', 'c'][(x + y) % 3] || 'a'
  const urls = [
    `https://tile.openstreetmap.de/${z}/${x}/${y}.png`,
    `https://${sub}.tile.openstreetmap.fr/hot/${z}/${x}/${y}.png`,
    `https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/${z}/${y}/${x}`
  ]
  if (mapEngineClientState.use_vietmap_tiles) {
    urls.unshift(buildGatewayTileUrl(z, x, y))
  }
  return urls
}

function drawPinMarker(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  color: string,
  badgeText: string,
  isPrimary: boolean
): void {
  ctx.save()
  ctx.beginPath()
  ctx.ellipse(x, y + 2, isPrimary ? 8 : 5, isPrimary ? 3.5 : 2.5, 0, 0, Math.PI * 2)
  ctx.fillStyle = 'rgba(15, 23, 42, 0.28)'
  ctx.fill()

  const r = isPrimary ? 13 : 9.5
  const cy = y - (isPrimary ? 24 : 17)

  ctx.beginPath()
  ctx.moveTo(x, y)
  ctx.bezierCurveTo(x - r, cy + r * 0.65, x - r, cy - r * 0.85, x, cy - r)
  ctx.bezierCurveTo(x + r, cy - r * 0.85, x + r, cy + r * 0.65, x, y)
  ctx.closePath()
  ctx.fillStyle = color
  ctx.fill()
  ctx.lineWidth = isPrimary ? 2.4 : 1.8
  ctx.strokeStyle = '#FFFFFF'
  ctx.stroke()

  ctx.beginPath()
  ctx.arc(x, cy - 1, isPrimary ? 5 : 3.5, 0, Math.PI * 2)
  ctx.fillStyle = '#FFFFFF'
  ctx.fill()

  if (badgeText) {
    ctx.font = isPrimary ? '700 11px Inter, sans-serif' : '700 10px Inter, sans-serif'
    const padX = 7
    const textW = Math.min(185, ctx.measureText(badgeText).width)
    const boxW = textW + padX * 2
    const boxH = isPrimary ? 21 : 18
    const bx = x - boxW / 2
    const by = cy - r - boxH - 5

    ctx.beginPath()
    ctx.roundRect(bx, by, boxW, boxH, 6)
    ctx.fillStyle = isPrimary ? '#0F172A' : 'rgba(255,255,255,0.94)'
    ctx.fill()
    ctx.lineWidth = 1.2
    ctx.strokeStyle = isPrimary ? '#FFFFFF' : color
    ctx.stroke()

    ctx.fillStyle = isPrimary ? '#FFFFFF' : '#0F172A'
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    const clipped = badgeText.length > 26 ? `${badgeText.slice(0, 24)}…` : badgeText
    ctx.fillText(clipped, x, by + boxH / 2)
  }
  ctx.restore()
}

export function createSlippyCanvasPainter(onTileReady: () => void) {
  const tileImageCache = new Map<string, HTMLImageElement>()
  const failedTileKeys = new Set<string>()

  function getOrLoadTile(style: 'pin' | 'sat', z: number, x: number, y: number, tier = 0): HTMLImageElement | null {
    if (typeof window === 'undefined' || typeof Image === 'undefined') return null
    const urls = tileUrlsFor(style, z, x, y)
    if (tier >= urls.length) return null
    const key = `${style}:${z}/${x}/${y}@${tier}`
    const existing = tileImageCache.get(key)
    if (existing) {
      return existing.complete && existing.naturalWidth > 0 ? existing : null
    }
    if (failedTileKeys.has(key)) {
      return getOrLoadTile(style, z, x, y, tier + 1)
    }

    const img = new Image()
    img.decoding = 'async'
    img.onload = () => {
      onTileReady()
    }
    img.onerror = () => {
      tileImageCache.delete(key)
      failedTileKeys.add(key)
      getOrLoadTile(style, z, x, y, tier + 1)
      onTileReady()
    }
    img.src = urls[tier]!
    tileImageCache.set(key, img)
    return null
  }

  function paint(params: PaintMapPickerCanvasParams): void {
    const ctx = params.canvas.getContext('2d')
    if (!ctx) return

    const dpr = Math.min((typeof window !== 'undefined' && window.devicePixelRatio) || 1, 2)
    const vw = params.logicalWidth
    const vh = params.logicalHeight
    const { camera } = params

    ctx.save()
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0)

    // 1. Subtle grid background while tiles stream in
    ctx.fillStyle = '#E2E8F0'
    ctx.fillRect(0, 0, vw, vh)
    ctx.strokeStyle = '#CBD5E1'
    ctx.lineWidth = 1
    for (let gx = 0; gx <= vw; gx += 32) {
      ctx.beginPath()
      ctx.moveTo(gx, 0)
      ctx.lineTo(gx, vh)
      ctx.stroke()
    }
    for (let gy = 0; gy <= vh; gy += 32) {
      ctx.beginPath()
      ctx.moveTo(0, gy)
      ctx.lineTo(vw, gy)
      ctx.stroke()
    }

    // 2. Slippy OSM street / satellite tiles
    const z = camera.zoom
    const maxTile = (1 << z) - 1
    const centerW = latLngToWorld(camera.lat, camera.lng, z)
    const topLeftWx = centerW.wx - vw / 2
    const topLeftWy = centerW.wy - vh / 2

    const minTx = Math.floor(topLeftWx / 256)
    const maxTx = Math.floor((topLeftWx + vw) / 256)
    const minTy = Math.max(0, Math.floor(topLeftWy / 256))
    const maxTy = Math.min(maxTile, Math.floor((topLeftWy + vh) / 256))

    const activeStyle: 'pin' | 'sat' = params.mapMode === 'sat' ? 'sat' : 'pin'
    for (let tx = minTx; tx <= maxTx; tx++) {
      const wrappedTx = ((tx % (maxTile + 1)) + (maxTile + 1)) % (maxTile + 1)
      for (let ty = minTy; ty <= maxTy; ty++) {
        const dx = tx * 256 - topLeftWx
        const dy = ty * 256 - topLeftWy
        const img = getOrLoadTile(activeStyle, z, wrappedTx, ty)
        if (img) {
          ctx.drawImage(img, dx, dy, 256.5, 256.5)
        }
      }
    }

    // 3. Draw Car Driving Road Polyline (OSRM / Valhalla real road geometry + direction arrows)
    const roadLatLngs = params.carRoute.points.length >= 2
      ? params.carRoute.points
      : params.effectiveRoutingWaypoints
    const roadScreenPts = roadLatLngs.map(pt => latLngToScreen(camera, pt.lat, pt.lng, vw, vh))

    if (roadScreenPts.length >= 2) {
      ctx.save()
      if (!params.carRoute.isRealRoad && params.routingLoading) {
        ctx.beginPath()
        ctx.moveTo(roadScreenPts[0]!.x, roadScreenPts[0]!.y)
        for (let i = 1; i < roadScreenPts.length; i++) {
          ctx.lineTo(roadScreenPts[i]!.x, roadScreenPts[i]!.y)
        }
        ctx.strokeStyle = 'rgba(37, 99, 235, 0.75)'
        ctx.lineWidth = 4
        ctx.lineCap = 'round'
        ctx.lineJoin = 'round'
        ctx.setLineDash([8, 6])
        ctx.stroke()
      } else {
        ctx.beginPath()
        ctx.moveTo(roadScreenPts[0]!.x, roadScreenPts[0]!.y)
        for (let i = 1; i < roadScreenPts.length; i++) {
          ctx.lineTo(roadScreenPts[i]!.x, roadScreenPts[i]!.y)
        }
        ctx.lineCap = 'round'
        ctx.lineJoin = 'round'
        ctx.strokeStyle = 'rgba(255, 255, 255, 0.9)'
        ctx.lineWidth = 9
        ctx.stroke()

        ctx.strokeStyle = '#1E3A8A'
        ctx.lineWidth = 6.8
        ctx.stroke()

        ctx.strokeStyle = '#2563EB'
        ctx.lineWidth = 4.4
        ctx.stroke()

        ctx.strokeStyle = 'rgba(255, 255, 255, 0.94)'
        ctx.lineWidth = 1.8
        let distSinceArrow = 24
        for (let i = 0; i < roadScreenPts.length - 1; i++) {
          const a = roadScreenPts[i]!
          const b = roadScreenPts[i + 1]!
          const segLen = Math.hypot(b.x - a.x, b.y - a.y)
          if (segLen < 2) continue
          const angle = Math.atan2(b.y - a.y, b.x - a.x)
          let cursor = 56 - distSinceArrow
          while (cursor <= segLen) {
            if (cursor >= 0) {
              const t = cursor / segLen
              const cx = a.x + (b.x - a.x) * t
              const cy = a.y + (b.y - a.y) * t
              const wing = 3.8
              ctx.beginPath()
              ctx.moveTo(cx - wing * Math.cos(angle - 0.65), cy - wing * Math.sin(angle - 0.65))
              ctx.lineTo(cx, cy)
              ctx.lineTo(cx - wing * Math.cos(angle + 0.65), cy - wing * Math.sin(angle + 0.65))
              ctx.stroke()
            }
            cursor += 56
          }
          distSinceArrow = (distSinceArrow + segLen) % 56
        }
      }
      ctx.restore()
    }

    // 4. Draw non-active existing route stop pins
    const existingPins = params.resolvedRoutePins
    const editingIdx = params.activeEditingIndex
    for (const p of existingPins) {
      if (!p.coord || p.index === editingIdx) continue
      const scr = latLngToScreen(camera, p.coord.lat, p.coord.lng, vw, vh)
      const color = p.index === 0
        ? '#059669'
        : p.index === existingPins.length - 1 && existingPins.length > 1
          ? '#E11D48'
          : '#D97706'
      const prefix = p.index === 0
        ? 'Đón: '
        : p.index === existingPins.length - 1 && existingPins.length > 1
          ? 'Trả: '
          : `#${p.index}: `
      drawPinMarker(ctx, scr.x, scr.y, color, `${prefix}${p.label}`, false)
    }

    // 5. Active draggable pin
    const activeScr = latLngToScreen(camera, params.pickedPoint.lat, params.pickedPoint.lng, vw, vh)
    drawPinMarker(ctx, activeScr.x, activeScr.y, params.activePinColor, params.displayPickedLabel, true)

    ctx.restore()
  }

  return {
    paint
  }
}
