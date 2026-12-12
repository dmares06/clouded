/**
 * Secrets and encryption for agent access.
 *
 * Each connection's data is encrypted with its own key. That key is stored only in wrapped form:
 * once under the phone's secret and once under each secret an agent holds (a link, or the tokens
 * it got by signing in). The server holds none of those secrets, so the database on its own
 * can't be read.
 */

const encoder = new TextEncoder()
const decoder = new TextDecoder()

function toBase64Url(bytes: Uint8Array): string {
  return Buffer.from(bytes).toString("base64url")
}

function fromBase64Url(text: string): Uint8Array {
  return new Uint8Array(Buffer.from(text, "base64url"))
}

/** A new secret: a readable prefix and 32 random bytes. */
export function newSecret(prefix: string): string {
  return `${prefix}_${toBase64Url(crypto.getRandomValues(new Uint8Array(32)))}`
}

const codeAlphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"

/** A short code a person can read off one screen and type into another, such as "K7QM-2XRD". */
export function newPairingCode(): string {
  let code = ""
  while (code.length < 8) {
    // Bytes past the last full run of the alphabet are skipped, so every letter is equally likely.
    const [byte] = crypto.getRandomValues(new Uint8Array(1))
    if (byte < 256 - (256 % codeAlphabet.length)) code += codeAlphabet[byte % codeAlphabet.length]
  }
  return `${code.slice(0, 4)}-${code.slice(4)}`
}

/** A pairing code as typed: any case, with or without the dash or spaces. */
export function normalizePairingCode(typed: string): string {
  const letters = typed.toUpperCase().replace(/[^A-Z0-9]/g, "")
  return letters.length === 8 ? `${letters.slice(0, 4)}-${letters.slice(4)}` : ""
}

/** The PKCE challenge for a verifier: its SHA-256 hash in base64url. */
export async function pkceChallenge(verifier: string): Promise<string> {
  return toBase64Url(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(verifier))))
}

export function newId(): string {
  return toBase64Url(crypto.getRandomValues(new Uint8Array(12)))
}

/** What a secret is looked up by, so the secret itself is never stored. */
export async function fingerprint(secret: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(secret))
  return Buffer.from(digest).toString("hex")
}

export async function newDataKey(): Promise<Uint8Array> {
  return crypto.getRandomValues(new Uint8Array(32))
}

async function aesKey(raw: Uint8Array): Promise<CryptoKey> {
  return crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"])
}

/** The key a secret unlocks. Secrets are random, so a plain key derivation is enough. */
async function keyFromSecret(secret: string): Promise<CryptoKey> {
  const material = await crypto.subtle.importKey("raw", encoder.encode(secret), "HKDF", false, ["deriveKey"])
  return crypto.subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt: encoder.encode("clouded-agent-access"), info: encoder.encode("key-wrap") },
    material,
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt", "decrypt"],
  )
}

async function seal(key: CryptoKey, plain: Uint8Array): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12))
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv }, key, plain))
  const combined = new Uint8Array(iv.length + sealed.length)
  combined.set(iv)
  combined.set(sealed, iv.length)
  return toBase64Url(combined)
}

async function open(key: CryptoKey, sealed: string): Promise<Uint8Array> {
  const combined = fromBase64Url(sealed)
  const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: combined.slice(0, 12) }, key, combined.slice(12))
  return new Uint8Array(plain)
}

export async function wrapDataKey(dataKey: Uint8Array, secret: string): Promise<string> {
  return seal(await keyFromSecret(secret), dataKey)
}

export async function unwrapDataKey(wrapped: string, secret: string): Promise<Uint8Array> {
  return open(await keyFromSecret(secret), wrapped)
}

/** Encrypts and decrypts one connection's data. */
export class Vault {
  private constructor(private readonly key: CryptoKey) {}

  static async open(dataKey: Uint8Array): Promise<Vault> {
    return new Vault(await aesKey(dataKey))
  }

  async encrypt(value: unknown): Promise<string> {
    return seal(this.key, encoder.encode(JSON.stringify(value)))
  }

  async decrypt<T>(sealed: string): Promise<T> {
    return JSON.parse(decoder.decode(await open(this.key, sealed))) as T
  }
}
