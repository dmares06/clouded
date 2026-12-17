import { readFileSync } from "node:fs"
import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest"
import { getPlatformProxy } from "wrangler"

import type { Database } from "./d1-store"
import { D1Store, inBatches } from "./d1-store"
import { getStore, MemoryStore, StoreNotConfigured } from "./store"
import { createConnection, openWorkspace, parseSyncRequest } from "./workspace"

/** Runs against a real local D1, the same database engine Cloudflare runs. */
describe("D1 store", () => {
  let proxy: Awaited<ReturnType<typeof getPlatformProxy<{ DB: Database }>>>
  let store: D1Store
  let clock: number

  beforeAll(async () => {
    proxy = await getPlatformProxy<{ DB: Database }>({ persist: false })
    const sql = readFileSync(new URL("../../migrations/0001_agent_store.sql", import.meta.url), "utf8").replace(/--.*$/gm, "")
    for (const statement of sql.split(";").filter((part) => part.trim())) await proxy.env.DB.prepare(statement).run()
  }, 60_000)
  afterAll(() => proxy?.dispose())

  beforeEach(async () => {
    clock = Date.parse("2026-12-02T15:00:00Z")
    store = new D1Store(proxy.env.DB, () => clock)
    await proxy.env.DB.batch([proxy.env.DB.prepare("DELETE FROM entries"), proxy.env.DB.prepare("DELETE FROM hash_fields")])
  })

  it("keeps, replaces and deletes values", async () => {
    expect(await store.get("a")).toBeNull()
    await store.set("a", "1")
    await store.set("a", "it's \"2\" ☁︎")
    expect(await store.get("a")).toBe("it's \"2\" ☁︎")
    await store.set("b", "3")
    await store.del(["a", "missing"])
    expect([await store.get("a"), await store.get("b")]).toEqual([null, "3"])
    await store.del([])
  })

  it("forgets a value once its time is up, and removes the row later", async () => {
    await store.set("code", "x", 60)
    clock += 59_000
    expect(await store.get("code")).toBe("x")
    clock += 1_000
    expect(await store.get("code")).toBeNull()
    await store.set("other", "y", 60)
    const left = await proxy.env.DB.prepare("SELECT key FROM entries").bind().all<{ key: string }>()
    expect(left.results).toEqual([{ key: "other" }])
  })

  it("extends a value's life, but doesn't bring back an expired one", async () => {
    await store.set("client", "x", 60)
    clock += 30_000
    await store.expire("client", 60)
    clock += 45_000
    expect(await store.get("client")).toBe("x")
    clock += 60_000
    await store.expire("client", 60)
    expect(await store.get("client")).toBeNull()
  })

  it("makes a value permanent when it is saved again without a lifetime", async () => {
    await store.set("a", "1", 1)
    await store.set("a", "2")
    clock += 3_600_000
    expect(await store.get("a")).toBe("2")
  })

  it("counts without losing any, and starts over after expiring", async () => {
    const counts = await Promise.all(Array.from({ length: 20 }, () => store.incrby("n", 1)))
    expect([...counts].sort((a, b) => a - b)).toEqual(Array.from({ length: 20 }, (_, index) => index + 1))
    expect(await store.incrby("n", 5)).toBe(25)
    await store.expire("n", 10)
    expect(await store.incrby("n", 1)).toBe(26)
    clock += 10_000
    expect(await store.incrby("n", 1)).toBe(1)
    clock += 3_600_000
    expect(await store.get("n")).toBe("1")
  })

  it("keeps hashes apart, and deletes them by field or whole", async () => {
    await store.hset("h", { a: "1", b: "2", "c'\"": "3" })
    await store.hset("h", { b: "two" })
    await store.hset("other", { a: "9" })
    await store.hset("h", {})
    expect(await store.hgetall("h")).toEqual({ a: "1", b: "two", "c'\"": "3" })
    await store.hdel("h", ["a", "missing"])
    await store.hdel("h", [])
    expect(await store.hgetall("h")).toEqual({ b: "two", "c'\"": "3" })
    await store.del(["h"])
    expect([await store.hgetall("h"), await store.hgetall("other")]).toEqual([{}, { a: "9" }])
  })

  it("saves more than fits in one statement", async () => {
    const fields = Object.fromEntries(Array.from({ length: 3_000 }, (_, index) => [`item-${index}`, "x".repeat(1_000)]))
    await store.hset("big", fields)
    expect(await store.hgetall("big")).toEqual(fields)
  })

  it("splits fields by size and keeps an oversized one on its own", () => {
    expect(inBatches({}, 10)).toEqual([])
    expect(inBatches({ a: "1234", b: "1234", c: "1" }, 10)).toEqual([{ a: "1234", b: "1234" }, { c: "1" }])
    expect(inBatches({ a: "x".repeat(50), b: "1" }, 10)).toEqual([{ a: "x".repeat(50) }, { b: "1" }])
  })

  it("holds a connection from first sync to disconnect", async () => {
    const now = new Date(clock)
    const { deviceSecret } = await createConnection(store, now, "America/New_York")
    const phone = (await openWorkspace(store, deviceSecret, "device"))!
    const goal = { id: "11111111-1111-4111-8111-111111111111", title: "Run a 5k", isCompleted: false, createdAt: "2026-12-02T15:00:00Z" }
    const request = parseSyncRequest({ cursor: 0, changes: [{ kind: "Goal", id: goal.id, payload: goal }] })
    if (typeof request === "string") throw new Error(request)
    await phone.sync(request, now)

    const agent = (await openWorkspace(store, await phone.createLink(), "agent"))!
    await agent.load()
    expect(agent.all("Goal").map((item) => item.title)).toEqual(["Run a 5k"])

    await phone.destroy()
    expect(await openWorkspace(store, deviceSecret, "device")).toBeNull()
    const left = await proxy.env.DB.prepare("SELECT (SELECT COUNT(*) FROM entries) + (SELECT COUNT(*) FROM hash_fields) AS n").bind().first<{ n: number }>()
    expect(left?.n).toBe(0)
  })
})

describe("choosing a store", () => {
  const database = {} as Database

  it("uses D1 whenever the Worker has it", () => {
    expect(getStore({ NODE_ENV: "production" }, database)).toBeInstanceOf(D1Store)
    expect(getStore({ NODE_ENV: "development" }, database)).toBeInstanceOf(D1Store)
  })

  it("refuses in production without a database, and uses memory in development", () => {
    expect(() => getStore({ NODE_ENV: "production" })).toThrow(StoreNotConfigured)
    expect(getStore({ NODE_ENV: "development" })).toBeInstanceOf(MemoryStore)
  })
})
