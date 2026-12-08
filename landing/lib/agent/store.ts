/**
 * Where the agent server keeps its data: a small key-value interface, so the same code runs
 * against Redis in production and against memory in tests and local development.
 */
export interface KeyValueStore {
  get(key: string): Promise<string | null>
  /** Stores a value. With `ttlSeconds` it disappears on its own after that long. */
  set(key: string, value: string, ttlSeconds?: number): Promise<void>
  del(keys: string[]): Promise<void>
  hgetall(key: string): Promise<Record<string, string>>
  hset(key: string, fields: Record<string, string>): Promise<void>
  hdel(key: string, fields: string[]): Promise<void>
  /** Adds `amount` to a counter and returns its new value. */
  incrby(key: string, amount: number): Promise<number>
  /** Makes a key disappear after `seconds`. */
  expire(key: string, seconds: number): Promise<void>
}

export class MemoryStore implements KeyValueStore {
  private strings = new Map<string, string>()
  private hashes = new Map<string, Map<string, string>>()
  private expiries = new Map<string, number>()

  /** Drops the key if its time is up. */
  private checkExpiry(key: string) {
    const expiry = this.expiries.get(key)
    if (expiry !== undefined && expiry <= Date.now()) {
      this.strings.delete(key)
      this.hashes.delete(key)
      this.expiries.delete(key)
    }
  }

  async get(key: string) {
    this.checkExpiry(key)
    return this.strings.get(key) ?? null
  }

  async set(key: string, value: string, ttlSeconds?: number) {
    this.strings.set(key, value)
    if (ttlSeconds === undefined) this.expiries.delete(key)
    else this.expiries.set(key, Date.now() + ttlSeconds * 1000)
  }

  async del(keys: string[]) {
    for (const key of keys) {
      this.strings.delete(key)
      this.hashes.delete(key)
      this.expiries.delete(key)
    }
  }

  async expire(key: string, seconds: number) {
    if (this.strings.has(key) || this.hashes.has(key)) this.expiries.set(key, Date.now() + seconds * 1000)
  }

  async hgetall(key: string) {
    return Object.fromEntries(this.hashes.get(key) ?? [])
  }

  async hset(key: string, fields: Record<string, string>) {
    const hash = this.hashes.get(key) ?? new Map<string, string>()
    for (const [field, value] of Object.entries(fields)) hash.set(field, value)
    this.hashes.set(key, hash)
  }

  async hdel(key: string, fields: string[]) {
    const hash = this.hashes.get(key)
    for (const field of fields) hash?.delete(field)
  }

  async incrby(key: string, amount: number) {
    this.checkExpiry(key)
    const next = Number(this.strings.get(key) ?? "0") + amount
    this.strings.set(key, String(next))
    return next
  }
}

/** Redis over HTTPS, as offered by Upstash and Vercel's Redis integration. */
export class RedisRestStore implements KeyValueStore {
  constructor(
    private readonly url: string,
    private readonly token: string,
  ) {}

  private async command<T>(...parts: (string | number)[]): Promise<T> {
    const response = await fetch(this.url, {
      method: "POST",
      headers: { Authorization: `Bearer ${this.token}`, "Content-Type": "application/json" },
      body: JSON.stringify(parts),
      cache: "no-store",
    })
    const body = (await response.json()) as { result?: T; error?: string }
    if (!response.ok || body.error) {
      throw new Error(`Redis ${parts[0]} failed: ${body.error ?? response.status}`)
    }
    return body.result as T
  }

  get(key: string) {
    return this.command<string | null>("GET", key)
  }

  async set(key: string, value: string, ttlSeconds?: number) {
    if (ttlSeconds === undefined) await this.command("SET", key, value)
    else await this.command("SET", key, value, "EX", Math.max(1, Math.ceil(ttlSeconds)))
  }

  async expire(key: string, seconds: number) {
    await this.command("EXPIRE", key, Math.max(1, Math.ceil(seconds)))
  }

  async del(keys: string[]) {
    if (keys.length > 0) await this.command("DEL", ...keys)
  }

  async hgetall(key: string) {
    const flat = (await this.command<string[] | null>("HGETALL", key)) ?? []
    const result: Record<string, string> = {}
    for (let index = 0; index + 1 < flat.length; index += 2) {
      result[flat[index]] = flat[index + 1]
    }
    return result
  }

  async hset(key: string, fields: Record<string, string>) {
    const pairs = Object.entries(fields).flat()
    if (pairs.length > 0) await this.command("HSET", key, ...pairs)
  }

  async hdel(key: string, fields: string[]) {
    if (fields.length > 0) await this.command("HDEL", key, ...fields)
  }

  incrby(key: string, amount: number) {
    return this.command<number>("INCRBY", key, amount)
  }
}

/** Thrown when the server has nowhere to keep data. The routes answer it with a 503. */
export class StoreNotConfigured extends Error {
  constructor() {
    super("Agent access isn't set up on this server yet: no Redis database is connected.")
  }
}

const globalForStore = globalThis as { cloudedAgentMemoryStore?: MemoryStore }

/**
 * The store for this deployment. Production needs Redis; without it nothing is saved, so the
 * server refuses instead of pretending. Local development falls back to memory.
 */
export function getStore(env: Record<string, string | undefined> = process.env): KeyValueStore {
  const url = env.KV_REST_API_URL ?? env.UPSTASH_REDIS_REST_URL
  const token = env.KV_REST_API_TOKEN ?? env.UPSTASH_REDIS_REST_TOKEN
  if (url && token) return new RedisRestStore(url, token)
  if (env.NODE_ENV === "production") throw new StoreNotConfigured()
  globalForStore.cloudedAgentMemoryStore ??= new MemoryStore()
  return globalForStore.cloudedAgentMemoryStore
}
