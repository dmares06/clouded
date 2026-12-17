/**
 * Where the agent server keeps its data: a small key-value interface, so the same code runs
 * against Cloudflare D1 in production and against memory in tests and local development.
 */
import { getCloudflareContext } from "@opennextjs/cloudflare"

import type { Database } from "./d1-store"
import { D1Store } from "./d1-store"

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
  /** Makes a stored value disappear after `seconds`. */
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

/** Thrown when the server has nowhere to keep data. The routes answer it with a 503. */
export class StoreNotConfigured extends Error {
  constructor() {
    super("Agent access isn't set up on this server yet: no database is connected.")
  }
}

const globalForStore = globalThis as { cloudedAgentMemoryStore?: MemoryStore }

/** The D1 database bound to this Worker as `DB`, or `undefined` when not running on Cloudflare. */
function boundDatabase(): Database | undefined {
  try {
    return (getCloudflareContext().env as { DB?: Database }).DB
  } catch {
    // Outside a Worker (tests, `next dev`, `next build`) there is no Cloudflare context to read.
    return undefined
  }
}

/**
 * The store for this deployment. Production needs a database; without it nothing is saved, so the
 * server refuses instead of pretending. Local development falls back to memory.
 */
export function getStore(
  env: Record<string, string | undefined> = process.env,
  database: Database | undefined = boundDatabase(),
): KeyValueStore {
  if (database) return new D1Store(database)
  if (env.NODE_ENV === "production") throw new StoreNotConfigured()
  globalForStore.cloudedAgentMemoryStore ??= new MemoryStore()
  return globalForStore.cloudedAgentMemoryStore
}
