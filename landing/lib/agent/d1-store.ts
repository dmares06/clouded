/** The agent server's data in Cloudflare D1. The tables are in `migrations/`. */
import type { KeyValueStore } from "./store"

/** The parts of Cloudflare's D1 binding this store uses. */
export interface Database {
  prepare(sql: string): Statement
  batch(statements: Statement[]): Promise<unknown>
}

interface Statement {
  bind(...values: (string | number | null)[]): Statement
  first<T>(): Promise<T | null>
  all<T>(): Promise<{ results: T[] }>
  run(): Promise<unknown>
}

/** D1 takes at most 2 MB in one value, so large uploads are split well below that. */
const maxBatchCharacters = 500_000

/** Splits fields into groups that each fit in one statement. */
export function inBatches(fields: Record<string, string>, limit = maxBatchCharacters): Record<string, string>[] {
  const batches: [string, string][][] = []
  let size = Infinity
  for (const entry of Object.entries(fields)) {
    const length = entry[0].length + entry[1].length
    if (size + length > limit) {
      batches.push([])
      size = 0
    }
    batches[batches.length - 1].push(entry)
    size += length
  }
  return batches.map((batch) => Object.fromEntries(batch))
}

export class D1Store implements KeyValueStore {
  constructor(
    private readonly database: Database,
    private readonly now: () => number = Date.now,
  ) {}

  async get(key: string) {
    const row = await this.database
      .prepare("SELECT value FROM entries WHERE key = ?1 AND (expires_at IS NULL OR expires_at > ?2)")
      .bind(key, this.now())
      .first<{ value: string }>()
    return row?.value ?? null
  }

  async set(key: string, value: string, ttlSeconds?: number) {
    const now = this.now()
    const expiresAt = ttlSeconds === undefined ? null : now + ttlSeconds * 1000
    const save = this.database
      .prepare("INSERT OR REPLACE INTO entries (key, value, expires_at) VALUES (?1, ?2, ?3)")
      .bind(key, value, expiresAt)
    if (expiresAt === null) {
      await save.run()
      return
    }
    // D1 doesn't drop expired rows itself, so saving something short-lived clears out the old ones.
    await this.database.batch([this.database.prepare("DELETE FROM entries WHERE expires_at <= ?1").bind(now), save])
  }

  async del(keys: string[]) {
    if (keys.length === 0) return
    const list = JSON.stringify(keys)
    await this.database.batch([
      this.database.prepare("DELETE FROM entries WHERE key IN (SELECT value FROM json_each(?1))").bind(list),
      this.database.prepare("DELETE FROM hash_fields WHERE key IN (SELECT value FROM json_each(?1))").bind(list),
    ])
  }

  async hgetall(key: string) {
    const { results } = await this.database
      .prepare("SELECT field, value FROM hash_fields WHERE key = ?1")
      .bind(key)
      .all<{ field: string; value: string }>()
    return Object.fromEntries(results.map((row) => [row.field, row.value]))
  }

  async hset(key: string, fields: Record<string, string>) {
    const statements = inBatches(fields).map((batch) =>
      this.database
        .prepare("INSERT OR REPLACE INTO hash_fields (key, field, value) SELECT ?1, key, value FROM json_each(?2)")
        .bind(key, JSON.stringify(batch)),
    )
    if (statements.length > 0) await this.database.batch(statements)
  }

  async hdel(key: string, fields: string[]) {
    if (fields.length === 0) return
    await this.database
      .prepare("DELETE FROM hash_fields WHERE key = ?1 AND field IN (SELECT value FROM json_each(?2))")
      .bind(key, JSON.stringify(fields))
      .run()
  }

  async incrby(key: string, amount: number) {
    // One statement, so two requests at once can't both read the same number.
    const row = await this.database
      .prepare(
        `INSERT INTO entries (key, value, expires_at) VALUES (?1, CAST(?2 AS INTEGER), NULL)
         ON CONFLICT (key) DO UPDATE SET
           value = CASE WHEN entries.expires_at <= ?3 THEN CAST(?2 AS INTEGER) ELSE CAST(entries.value AS INTEGER) + CAST(?2 AS INTEGER) END,
           expires_at = CASE WHEN entries.expires_at <= ?3 THEN NULL ELSE entries.expires_at END
         RETURNING value`,
      )
      .bind(key, amount, this.now())
      .first<{ value: string }>()
    if (!row) throw new Error("D1 didn't return the counter's new value.")
    return Number(row.value)
  }

  async expire(key: string, seconds: number) {
    const now = this.now()
    await this.database
      .prepare("UPDATE entries SET expires_at = ?2 WHERE key = ?1 AND (expires_at IS NULL OR expires_at > ?3)")
      .bind(key, now + seconds * 1000, now)
      .run()
  }
}
