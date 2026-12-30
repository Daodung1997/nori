const MASTER_SEED_STORAGE_KEY = '_nori_v02_kv_master_v1'
const VAULT_PREFIX = 'nkv:v1:'
const DOMAIN_PEPPER = 'nori:web-admin:local-kv:v1:'

const PROTECTED_KEYS = new Set<string>([
  'nori_v02_jwt_token',
  'nori_v02_refresh_token',
  'nori_v02_auth_account',
  'nori_v02_login_day'
])

export function isProtectedLocalStorageKey(key: string): boolean {
  return PROTECTED_KEYS.has(key)
}

function randomBytes(length: number): Uint8Array {
  const out = new Uint8Array(length)
  if (typeof globalThis.crypto !== 'undefined' && typeof globalThis.crypto.getRandomValues === 'function') {
    globalThis.crypto.getRandomValues(out)
    return out
  }
  for (let i = 0; i < length; i++) {
    out[i] = Math.floor(Math.random() * 256)
  }
  return out
}

function bytesToBase64Url(bytes: Uint8Array): string {
  let binary = ''
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]!)
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

function base64UrlToBytes(b64Url: string): Uint8Array | null {
  try {
    const padded = b64Url.replace(/-/g, '+').replace(/_/g, '/')
      + '='.repeat((4 - (b64Url.length % 4)) % 4)
    const binary = atob(padded)
    const out = new Uint8Array(binary.length)
    for (let i = 0; i < binary.length; i++) {
      out[i] = binary.charCodeAt(i)
    }
    return out
  } catch {
    return null
  }
}

function rotl32(v: number, shift: number): number {
  return ((v << shift) | (v >>> (32 - shift))) >>> 0
}

function quarterRound(s: Uint32Array, a: number, b: number, c: number, d: number): void {
  s[a] = (s[a]! + s[b]!) >>> 0
  s[d] = rotl32(s[d]! ^ s[a]!, 16)
  s[c] = (s[c]! + s[d]!) >>> 0
  s[b] = rotl32(s[b]! ^ s[c]!, 12)
  s[a] = (s[a]! + s[b]!) >>> 0
  s[d] = rotl32(s[d]! ^ s[a]!, 8)
  s[c] = (s[c]! + s[d]!) >>> 0
  s[b] = rotl32(s[b]! ^ s[c]!, 7)
}

function readLe32(buf: Uint8Array, offset: number): number {
  return (
    (buf[offset] ?? 0)
    | ((buf[offset + 1] ?? 0) << 8)
    | ((buf[offset + 2] ?? 0) << 16)
    | ((buf[offset + 3] ?? 0) << 24)
  ) >>> 0
}

function writeLe32(out: Uint8Array, offset: number, word: number): void {
  out[offset] = word & 0xff
  out[offset + 1] = (word >>> 8) & 0xff
  out[offset + 2] = (word >>> 16) & 0xff
  out[offset + 3] = (word >>> 24) & 0xff
}

const SIGMA_BYTES = new TextEncoder().encode('expand 32-byte k')

function chacha20Block(key32: Uint8Array, counter: number, nonce12: Uint8Array): Uint8Array {
  const init = new Uint32Array(16)
  init[0] = readLe32(SIGMA_BYTES, 0)
  init[1] = readLe32(SIGMA_BYTES, 4)
  init[2] = readLe32(SIGMA_BYTES, 8)
  init[3] = readLe32(SIGMA_BYTES, 12)
  for (let i = 0; i < 8; i++) {
    init[4 + i] = readLe32(key32, i * 4)
  }
  init[12] = counter >>> 0
  init[13] = readLe32(nonce12, 0)
  init[14] = readLe32(nonce12, 4)
  init[15] = readLe32(nonce12, 8)

  const work = new Uint32Array(init)
  for (let round = 0; round < 10; round++) {
    quarterRound(work, 0, 4, 8, 12)
    quarterRound(work, 1, 5, 9, 13)
    quarterRound(work, 2, 6, 10, 14)
    quarterRound(work, 3, 7, 11, 15)
    quarterRound(work, 0, 5, 10, 15)
    quarterRound(work, 1, 6, 11, 12)
    quarterRound(work, 2, 7, 8, 13)
    quarterRound(work, 3, 4, 9, 14)
  }

  const out = new Uint8Array(64)
  for (let i = 0; i < 16; i++) {
    writeLe32(out, i * 4, (work[i]! + init[i]!) >>> 0)
  }
  return out
}

function deriveKey32FromSeed(seedText: string): Uint8Array {
  const raw = new TextEncoder().encode(DOMAIN_PEPPER + seedText)
  const acc = new Uint8Array(32)
  const zeroNonce = new Uint8Array(12)
  for (let offset = 0; offset < raw.length; offset += 12) {
    zeroNonce.fill(0)
    for (let j = 0; j < 12 && offset + j < raw.length; j++) {
      zeroNonce[j] = raw[offset + j]!
    }
    const blk = chacha20Block(acc, (offset / 12 + 1) >>> 0, zeroNonce)
    for (let i = 0; i < 32; i++) {
      acc[i] = acc[i]! ^ blk[i]! ^ blk[32 + i]!
    }
  }
  return acc
}

function chacha20Xor(key32: Uint8Array, nonce12: Uint8Array, input: Uint8Array): Uint8Array {
  const out = new Uint8Array(input.length)
  let counter = 1
  for (let offset = 0; offset < input.length; offset += 64) {
    const stream = chacha20Block(key32, counter, nonce12)
    counter += 1
    const end = Math.min(input.length, offset + 64)
    for (let i = offset; i < end; i++) {
      out[i] = input[i]! ^ stream[i - offset]!
    }
  }
  return out
}

function computeAuthTag16(
  macKey32: Uint8Array,
  storageKey: string,
  nonce12: Uint8Array,
  cipherBytes: Uint8Array
): Uint8Array {
  const keyBytes = new TextEncoder().encode(storageKey)
  const msg = new Uint8Array(keyBytes.length + 1 + nonce12.length + cipherBytes.length + 4)
  msg.set(keyBytes, 0)
  msg[keyBytes.length] = 0
  msg.set(nonce12, keyBytes.length + 1)
  msg.set(cipherBytes, keyBytes.length + 1 + nonce12.length)
  writeLe32(msg, msg.length - 4, cipherBytes.length >>> 0)

  const stateKey = new Uint8Array(macKey32)
  const chunkNonce = new Uint8Array(12)
  let blockIdx = 1
  for (let offset = 0; offset < msg.length; offset += 12) {
    chunkNonce.fill(0)
    for (let j = 0; j < 12 && offset + j < msg.length; j++) {
      chunkNonce[j] = msg[offset + j]!
    }
    const blk = chacha20Block(stateKey, blockIdx, chunkNonce)
    blockIdx += 1
    for (let i = 0; i < 32; i++) {
      stateKey[i] = stateKey[i]! ^ blk[i]!
    }
  }
  const finalBlock = chacha20Block(stateKey, 0xffffffff, nonce12)
  return finalBlock.slice(0, 16)
}

function constantTimeEquals(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false
  let diff = 0
  for (let i = 0; i < a.length; i++) {
    diff |= a[i]! ^ b[i]!
  }
  return diff === 0
}

function getOrCreateMasterKey32(storage: Storage): Uint8Array {
  let seed = storage.getItem(MASTER_SEED_STORAGE_KEY)
  if (!seed || seed.length < 24) {
    seed = bytesToBase64Url(randomBytes(32))
    storage.setItem(MASTER_SEED_STORAGE_KEY, seed)
  }
  return deriveKey32FromSeed(seed)
}

export function writeProtectedLocalStorage(storage: Storage, key: string, value: string): void {
  if (!isProtectedLocalStorageKey(key) || !value || value.startsWith(VAULT_PREFIX)) {
    storage.setItem(key, value)
    return
  }
  const masterKey = getOrCreateMasterKey32(storage)
  const nonce12 = randomBytes(12)
  const block0 = chacha20Block(masterKey, 0, nonce12)
  const macKey32 = block0.slice(0, 32)
  const plainBytes = new TextEncoder().encode(value)
  const cipherBytes = chacha20Xor(masterKey, nonce12, plainBytes)
  const tag16 = computeAuthTag16(macKey32, key, nonce12, cipherBytes)
  const encoded = `${VAULT_PREFIX}${bytesToBase64Url(nonce12)}:${bytesToBase64Url(cipherBytes)}:${bytesToBase64Url(tag16)}`
  storage.setItem(key, encoded)
}

export function readProtectedLocalStorage(storage: Storage, key: string): string | null {
  const raw = storage.getItem(key)
  if (raw === null || !raw.startsWith(VAULT_PREFIX)) {
    return raw
  }
  const parts = raw.slice(VAULT_PREFIX.length).split(':')
  if (parts.length !== 3) return null
  const nonce12 = base64UrlToBytes(parts[0]!)
  const cipherBytes = base64UrlToBytes(parts[1]!)
  const tag16 = base64UrlToBytes(parts[2]!)
  if (!nonce12 || !cipherBytes || !tag16 || nonce12.length !== 12 || tag16.length !== 16) {
    return null
  }
  const masterKey = getOrCreateMasterKey32(storage)
  const block0 = chacha20Block(masterKey, 0, nonce12)
  const macKey32 = block0.slice(0, 32)
  const expectedTag = computeAuthTag16(macKey32, key, nonce12, cipherBytes)
  if (!constantTimeEquals(tag16, expectedTag)) {
    return null
  }
  const plainBytes = chacha20Xor(masterKey, nonce12, cipherBytes)
  return new TextDecoder().decode(plainBytes)
}
