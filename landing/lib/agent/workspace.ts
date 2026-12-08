/**
 * One person's Clouded data on the server: the items their phone uploaded, kept encrypted, plus
 * what agents have changed since. The phone and the server trade changes through `sync`.
 */
import { fingerprint, newDataKey, newId, newSecret, unwrapDataKey, Vault, wrapDataKey } from "./crypto"
import type { CalendarEvent, EventRequest, Kind, MonthlyStats, Payloads } from "./model"
import { isKind, kinds, recordName } from "./model"
import type { KeyValueStore } from "./store"
import { isValidTimeZone } from "./time"

/** What the server knows about a connection without being able to read its data. */
export interface ConnectionMeta {
  id: string
  createdAt: string
  /** The data key, wrapped under each secret. */
  keyForDevice: string
  keyForAgent: string
  deviceFingerprint: string
  agentFingerprint: string
  /** `false` lets agents read but not change anything. */
  allowsChanges: boolean
  timeZone: string
  lastSyncAt?: string
  lastAgentAt?: string
}

/** Things that aren't synced item by item. */
export interface Extras {
  /** Upcoming calendar events, as of the phone's last sync. */
  events: CalendarEvent[]
  /** `false` when Clouded has no calendar access on the phone. */
  calendarAvailable: boolean
  stats: MonthlyStats[]
  eventRequests: EventRequest[]
}

interface StoredRecord {
  kind: Kind
  id: string
  /** `null` once deleted; kept until the phone has heard about it. */
  payload: Record<string, unknown> | null
  rev: number
}

export type Role = "device" | "agent"

const keys = {
  meta: (id: string) => `clouded:conn:${id}`,
  items: (id: string) => `clouded:items:${id}`,
  rev: (id: string) => `clouded:rev:${id}`,
  extras: (id: string) => `clouded:extras:${id}`,
  secret: (print: string) => `clouded:secret:${print}`,
}

const emptyExtras = (): Extras => ({ events: [], calendarAvailable: false, stats: [], eventRequests: [] })

export interface NewConnection {
  connectionId: string
  deviceSecret: string
  agentSecret: string
}

/** Sets up a new connection and returns its two secrets. This is the only time they exist in the clear here. */
export async function createConnection(store: KeyValueStore, now: Date, timeZone?: string): Promise<NewConnection> {
  const id = newId()
  const deviceSecret = newSecret("cld")
  const agentSecret = newSecret("cla")
  const dataKey = await newDataKey()

  const meta: ConnectionMeta = {
    id,
    createdAt: now.toISOString(),
    keyForDevice: await wrapDataKey(dataKey, deviceSecret),
    keyForAgent: await wrapDataKey(dataKey, agentSecret),
    deviceFingerprint: await fingerprint(deviceSecret),
    agentFingerprint: await fingerprint(agentSecret),
    allowsChanges: true,
    timeZone: timeZone && isValidTimeZone(timeZone) ? timeZone : "UTC",
  }
  await store.set(keys.meta(id), JSON.stringify(meta))
  await store.set(keys.secret(meta.deviceFingerprint), JSON.stringify({ id, role: "device" }))
  await store.set(keys.secret(meta.agentFingerprint), JSON.stringify({ id, role: "agent" }))
  return { connectionId: id, deviceSecret, agentSecret }
}

/** Opens the connection a secret belongs to, or returns `null` when the secret is unknown or has the wrong role. */
export async function openWorkspace(store: KeyValueStore, secret: string, role: Role): Promise<Workspace | null> {
  if (!secret) return null
  const found = await store.get(keys.secret(await fingerprint(secret)))
  if (!found) return null
  const pointer = JSON.parse(found) as { id: string; role: Role }
  if (pointer.role !== role) return null

  const rawMeta = await store.get(keys.meta(pointer.id))
  if (!rawMeta) return null
  const meta = JSON.parse(rawMeta) as ConnectionMeta
  try {
    const dataKey = await unwrapDataKey(role === "device" ? meta.keyForDevice : meta.keyForAgent, secret)
    return new Workspace(store, meta, await Vault.open(dataKey))
  } catch {
    return null
  }
}

export interface SyncChange {
  kind: Kind
  id: string
  /** The item's JSON, or `null` when it was deleted. */
  payload: Record<string, unknown> | null
}

export interface SyncRequest {
  /** The cursor from the previous sync; 0 the first time. */
  cursor: number
  changes: SyncChange[]
  timeZone?: string
  allowsChanges?: boolean
  events?: CalendarEvent[]
  calendarAvailable?: boolean
  stats?: MonthlyStats[]
  /** Ids of event requests the phone has added to the calendar, or given up on. */
  handledEventRequests?: string[]
}

export interface SyncResponse {
  cursor: number
  /** What agents changed since `cursor`. */
  changes: SyncChange[]
  eventRequests: EventRequest[]
}

export class Workspace {
  private records = new Map<string, StoredRecord>()
  private dirty = new Set<string>()
  private loaded = false
  private extrasCache: Extras | null = null

  constructor(
    private readonly store: KeyValueStore,
    readonly meta: ConnectionMeta,
    private readonly vault: Vault,
  ) {}

  get timeZone(): string {
    return this.meta.timeZone
  }

  // MARK: Items

  async load(): Promise<void> {
    if (this.loaded) return
    const stored = await this.store.hgetall(keys.items(this.meta.id))
    for (const [name, sealed] of Object.entries(stored)) {
      this.records.set(name, await this.vault.decrypt<StoredRecord>(sealed))
    }
    this.loaded = true
  }

  /** Every item of one kind that hasn't been deleted. */
  all<K extends Kind>(kind: K): Payloads[K][] {
    const result: Payloads[K][] = []
    for (const record of this.records.values()) {
      if (record.kind === kind && record.payload) result.push(record.payload as unknown as Payloads[K])
    }
    return result
  }

  find<K extends Kind>(kind: K, id: string): Payloads[K] | undefined {
    const record = this.records.get(recordName(kind, id.toUpperCase()))
    return record?.payload ? (record.payload as unknown as Payloads[K]) : undefined
  }

  /** Adds or replaces an item. Nothing is stored until `commit`. */
  put<K extends Kind>(kind: K, item: Payloads[K]): void {
    const name = recordName(kind, item.id)
    this.records.set(name, { kind, id: item.id, payload: item as unknown as Record<string, unknown>, rev: 0 })
    this.dirty.add(name)
  }

  remove(kind: Kind, id: string): void {
    const name = recordName(kind, id)
    if (!this.records.has(name)) return
    this.records.set(name, { kind, id, payload: null, rev: 0 })
    this.dirty.add(name)
  }

  /** Saves everything changed since the last commit, stamping each change so the phone picks it up. */
  async commit(): Promise<void> {
    if (this.dirty.size === 0) return
    const names = [...this.dirty]
    const last = await this.store.incrby(keys.rev(this.meta.id), names.length)
    const fields: Record<string, string> = {}
    let rev = last - names.length
    for (const name of names) {
      const record = this.records.get(name)
      if (!record) continue
      rev += 1
      record.rev = rev
      fields[name] = await this.vault.encrypt(record)
    }
    await this.store.hset(keys.items(this.meta.id), fields)
    this.dirty.clear()
  }

  // MARK: Extras

  async extras(): Promise<Extras> {
    if (!this.extrasCache) {
      const sealed = await this.store.get(keys.extras(this.meta.id))
      this.extrasCache = sealed ? { ...emptyExtras(), ...(await this.vault.decrypt<Partial<Extras>>(sealed)) } : emptyExtras()
    }
    return this.extrasCache
  }

  async saveExtras(extras: Extras): Promise<void> {
    this.extrasCache = extras
    await this.store.set(keys.extras(this.meta.id), await this.vault.encrypt(extras))
  }

  async saveMeta(changes: Partial<ConnectionMeta>): Promise<void> {
    Object.assign(this.meta, changes)
    await this.store.set(keys.meta(this.meta.id), JSON.stringify(this.meta))
  }

  // MARK: Phone sync

  /**
   * Takes the phone's changes and hands back what agents changed since the phone's last sync.
   * When both sides changed the same item, the phone's version is kept: it is what the person did.
   */
  async sync(request: SyncRequest, now: Date): Promise<SyncResponse> {
    await this.load()
    const cursor = Number.isInteger(request.cursor) && request.cursor > 0 ? request.cursor : 0

    // Deletions the phone has already heard about don't need to be kept any longer.
    const settled = [...this.records.entries()]
      .filter(([, record]) => record.payload === null && record.rev <= cursor)
      .map(([name]) => name)
    for (const name of settled) this.records.delete(name)
    await this.store.hdel(keys.items(this.meta.id), settled)

    const pushed = new Set<string>()
    const gone: string[] = []
    for (const change of request.changes) {
      const name = recordName(change.kind, change.id)
      pushed.add(name)
      if (change.payload === null) {
        // The phone deleted it and already knows, so no marker is needed.
        this.records.delete(name)
        this.dirty.delete(name)
        gone.push(name)
      } else {
        this.records.set(name, { kind: change.kind, id: change.id, payload: change.payload, rev: 0 })
        this.dirty.add(name)
      }
    }
    await this.store.hdel(keys.items(this.meta.id), gone)
    await this.commit()

    const changes: SyncChange[] = []
    let newest = cursor
    for (const [name, record] of this.records) {
      newest = Math.max(newest, record.rev)
      if (record.rev > cursor && !pushed.has(name)) {
        changes.push({ kind: record.kind, id: record.id, payload: record.payload })
      }
    }

    const extras = await this.extras()
    const handled = new Set(request.handledEventRequests ?? [])
    await this.saveExtras({
      events: request.events ?? extras.events,
      calendarAvailable: request.calendarAvailable ?? extras.calendarAvailable,
      stats: request.stats ?? extras.stats,
      eventRequests: extras.eventRequests.filter((eventRequest) => !handled.has(eventRequest.id)),
    })
    await this.saveMeta({
      lastSyncAt: now.toISOString(),
      timeZone: request.timeZone && isValidTimeZone(request.timeZone) ? request.timeZone : this.meta.timeZone,
      allowsChanges: request.allowsChanges ?? this.meta.allowsChanges,
    })

    return { cursor: newest, changes, eventRequests: (await this.extras()).eventRequests }
  }

  /** Erases the connection and everything stored for it. */
  async destroy(): Promise<void> {
    const id = this.meta.id
    await this.store.del([
      keys.meta(id),
      keys.items(id),
      keys.rev(id),
      keys.extras(id),
      keys.secret(this.meta.deviceFingerprint),
      keys.secret(this.meta.agentFingerprint),
    ])
  }
}

/** Checks a sync request from the phone. Returns a description of what's wrong, or the request. */
export function parseSyncRequest(body: unknown): SyncRequest | string {
  if (typeof body !== "object" || body === null) return "The request body must be a JSON object."
  const input = body as Record<string, unknown>
  if (!Array.isArray(input.changes)) return "\"changes\" must be a list."

  const changes: SyncChange[] = []
  for (const entry of input.changes as unknown[]) {
    const change = entry as Record<string, unknown> | null
    if (typeof change !== "object" || change === null) return "Each change must be an object."
    if (!isKind(change.kind)) return `Unknown kind. Expected one of: ${kinds.join(", ")}.`
    if (typeof change.id !== "string" || change.id.length === 0 || change.id.length > 100) return "Each change needs an id."
    const payload = change.payload ?? null
    if (payload !== null && (typeof payload !== "object" || Array.isArray(payload))) {
      return "A change's payload must be an object or null."
    }
    if (payload !== null && (payload as Record<string, unknown>).id !== change.id) {
      return "A change's payload must carry the same id as the change."
    }
    changes.push({ kind: change.kind, id: change.id, payload: payload as Record<string, unknown> | null })
  }

  const list = <T>(value: unknown): T[] | undefined => (Array.isArray(value) ? (value as T[]) : undefined)
  return {
    cursor: typeof input.cursor === "number" ? input.cursor : 0,
    changes,
    timeZone: typeof input.timeZone === "string" ? input.timeZone : undefined,
    allowsChanges: typeof input.allowsChanges === "boolean" ? input.allowsChanges : undefined,
    events: list<CalendarEvent>(input.events),
    calendarAvailable: typeof input.calendarAvailable === "boolean" ? input.calendarAvailable : undefined,
    stats: list<MonthlyStats>(input.stats),
    handledEventRequests: list<unknown>(input.handledEventRequests)?.filter((id): id is string => typeof id === "string"),
  }
}
