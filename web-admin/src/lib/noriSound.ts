import { ref } from 'vue'

const SOUND_PREF_KEY = 'nori_v02_sound_enabled'

export const soundEnabledRef = ref<boolean>(true)

let sharedAudioCtx: AudioContext | null = null
let unlockBound = false
let lastChatChimeAt = 0
let lastNotifChimeAt = 0

function isBrowserAudioSupported(): boolean {
  return (
    Boolean(import.meta.client)
    && typeof window !== 'undefined'
    && (typeof window.AudioContext !== 'undefined' || typeof (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext !== 'undefined')
  )
}

function ensureAudioContext(): AudioContext | null {
  if (!isBrowserAudioSupported()) return null
  if (!sharedAudioCtx) {
    try {
      const Ctor = window.AudioContext || (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext
      sharedAudioCtx = new Ctor()
    } catch {
      return null
    }
  }
  if (sharedAudioCtx.state === 'suspended') {
    void sharedAudioCtx.resume().catch(() => {})
  }
  return sharedAudioCtx
}

export function initNoriAlertSound(): void {
  if (!import.meta.client || typeof window === 'undefined') return
  try {
    const saved = window.localStorage.getItem(SOUND_PREF_KEY)
    if (saved === '0') {
      soundEnabledRef.value = false
    } else if (saved === '1') {
      soundEnabledRef.value = true
    }
  } catch {
    // ignore storage restriction
  }

  if (!unlockBound && isBrowserAudioSupported()) {
    unlockBound = true
    const unlock = () => {
      const ctx = ensureAudioContext()
      if (ctx && ctx.state === 'running') {
        window.removeEventListener('pointerdown', unlock)
        window.removeEventListener('keydown', unlock)
      }
    }
    window.addEventListener('pointerdown', unlock, { passive: true })
    window.addEventListener('keydown', unlock, { passive: true })
  }
}

export function toggleNoriAlertSound(): boolean {
  soundEnabledRef.value = !soundEnabledRef.value
  if (import.meta.client && typeof window !== 'undefined') {
    try {
      window.localStorage.setItem(SOUND_PREF_KEY, soundEnabledRef.value ? '1' : '0')
    } catch {
      // ignore
    }
  }
  if (soundEnabledRef.value) {
    playChatChime(true)
  }
  return soundEnabledRef.value
}

function scheduleTone(
  ctx: AudioContext,
  freqHz: number,
  startOffsetSec: number,
  durationSec: number,
  peakGain: number,
  wave: OscillatorType = 'sine'
): void {
  const now = ctx.currentTime + startOffsetSec
  const osc = ctx.createOscillator()
  const gain = ctx.createGain()
  osc.type = wave
  osc.frequency.setValueAtTime(freqHz, now)
  gain.gain.setValueAtTime(0.0001, now)
  gain.gain.exponentialRampToValueAtTime(peakGain, now + 0.015)
  gain.gain.exponentialRampToValueAtTime(0.0001, now + durationSec)
  osc.connect(gain)
  gain.connect(ctx.destination)
  osc.start(now)
  osc.stop(now + durationSec + 0.02)
}

/** Crisp 2-note message chime (D5 -> A5) when a new chat message arrives */
export function playChatChime(force = false): void {
  if (!force && !soundEnabledRef.value) return
  const nowMs = Date.now()
  if (!force && nowMs - lastChatChimeAt < 350) return
  lastChatChimeAt = nowMs

  const ctx = ensureAudioContext()
  if (!ctx) return
  try {
    scheduleTone(ctx, 587.33, 0, 0.14, 0.14, 'triangle')
    scheduleTone(ctx, 880.0, 0.09, 0.22, 0.16, 'sine')
  } catch {
    // ignore autoplay restriction prior to first gesture
  }
}

/** Distinct 3-note ascending chime (C5 -> E5 -> C6) for incoming system/trip notifications */
export function playSystemAlertChime(force = false): void {
  if (!force && !soundEnabledRef.value) return
  const nowMs = Date.now()
  if (!force && nowMs - lastNotifChimeAt < 500) return
  lastNotifChimeAt = nowMs

  const ctx = ensureAudioContext()
  if (!ctx) return
  try {
    scheduleTone(ctx, 523.25, 0, 0.12, 0.14, 'triangle')
    scheduleTone(ctx, 659.25, 0.09, 0.13, 0.15, 'triangle')
    scheduleTone(ctx, 1046.5, 0.18, 0.26, 0.17, 'sine')
  } catch {
    // ignore autoplay restriction prior to first gesture
  }
}
