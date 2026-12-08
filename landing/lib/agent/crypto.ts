/**
 * Secrets and encryption for agent access.
 *
 * Each connection's data is encrypted with its own key. That key is stored only in wrapped form:
 * once under the phone's secret and once under the agent's. The server holds neither secret, so
 * the database on its own can't be read.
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
