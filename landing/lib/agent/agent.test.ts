import { createHash } from "node:crypto"
import { beforeEach, describe, expect, it, vi } from "vitest"

import { GET as authorizationServerRoute } from "@/app/.well-known/oauth-authorization-server/[[...path]]/route"
import { GET as protectedResourceRoute } from "@/app/.well-known/oauth-protected-resource/[[...path]]/route"
import { DELETE as disconnectRoute, POST as connectRoute } from "@/app/api/agent/connections/route"
import { DELETE as removeLinkRoute, POST as linkRoute } from "@/app/api/agent/link/route"
import { POST as pairingRoute } from "@/app/api/agent/pairing/route"
import { GET as authorizePage, POST as authorizeSubmit } from "@/app/api/oauth/authorize/route"
import { POST as registerRoute } from "@/app/api/oauth/register/route"
import { POST as tokenRoute } from "@/app/api/oauth/token/route"
import { POST as syncRoute } from "@/app/api/agent/sync/route"
import { GET as mcpGet, POST as mcpRoute } from "@/app/api/mcp/[secret]/route"
import { POST as mcpBearerRoute } from "@/app/api/mcp/route"

import { handleMcp } from "./mcp"
import type { Todo } from "./model"
import { derivedId, structureBrainDump } from "./model"
import { MemoryStore } from "./store"
import { addMonths, dayText, momentText, nextRepeatDate, parseAgentDate, storedDate } from "./time"
import type { SyncChange, Workspace } from "./workspace"
import { createConnection, openWorkspace, parseSyncRequest } from "./workspace"

const newYork = "America/New_York"
/** Wednesday 2 December 2026, 10:00 in New York. */
const now = new Date("2026-12-02T15:00:00Z")

describe("dates in the person's time zone", () => {
  it("reads a day as the start of that day where the person is", () => {
    expect(parseAgentDate("2026-12-10", newYork)).toEqual({ date: new Date("2026-12-10T05:00:00Z"), hasTime: false })
  })

  it("reads a clock time without an offset as local time", () => {
    expect(parseAgentDate("2026-12-10T15:30", newYork)).toEqual({ date: new Date("2026-12-10T20:30:00Z"), hasTime: true })
    expect(parseAgentDate("2026-07-10 09:00", newYork)?.date).toEqual(new Date("2026-07-10T13:00:00Z"))
  })

  it("reads a full ISO moment as given", () => {
    expect(parseAgentDate("2026-12-10T15:30:00+01:00", newYork)?.date).toEqual(new Date("2026-12-10T14:30:00Z"))
    expect(parseAgentDate("2026-12-10T15:30:00Z", newYork)?.hasTime).toBe(true)
  })

  it("rejects text that isn't a date, and days that don't exist", () => {
    expect(parseAgentDate("next friday", newYork)).toBeNull()
    expect(parseAgentDate("2026-02-30", newYork)).toBeNull()
    expect(parseAgentDate("2026-12-10T25:00", newYork)).toBeNull()
  })

  it("writes days and moments in the person's zone", () => {
    const date = new Date("2026-12-11T03:30:00Z")
    expect(dayText(newYork, date)).toBe("2026-12-10")
    expect(momentText(newYork, date)).toBe("2026-12-10T22:30:00-05:00")
    expect(momentText("UTC", date)).toBe("2026-12-11T03:30:00Z")
    expect(momentText("Asia/Kolkata", date)).toBe("2026-12-11T09:00:00+05:30")
  })

  it("stores dates the way the app does, without fractions of a second", () => {
    expect(storedDate(new Date("2026-12-10T20:30:00.123Z"))).toBe("2026-12-10T20:30:00Z")
  })

  it("keeps the clock time across a daylight saving change", () => {
    // 9:00 the day before clocks go forward in New York, repeated daily.
    const before = new Date("2026-03-07T14:00:00Z")
    const next = nextRepeatDate("daily", newYork, before, before)
    expect(momentText(newYork, next)).toBe("2026-03-08T09:00:00-04:00")
  })

  it("moves an overdue repeating task to its next upcoming date", () => {
    const longAgo = new Date("2026-11-02T14:00:00Z")
    expect(dayText(newYork, nextRepeatDate("weekly", newYork, longAgo, now))).toBe("2026-12-07")
    expect(dayText(newYork, nextRepeatDate("daily", newYork, longAgo, now))).toBe("2026-12-03")
  })

  it("skips weekends for weekday repeats", () => {
    const friday = new Date("2026-12-04T14:00:00Z")
    expect(dayText(newYork, nextRepeatDate("weekdays", newYork, friday, friday))).toBe("2026-12-07")
  })

  it("lands the 31st on the last day of a shorter month", () => {
    expect(dayText(newYork, addMonths(newYork, new Date("2026-01-31T15:00:00Z"), 1))).toBe("2026-02-28")
  })
})

describe("matching the app", () => {
  it("derives the same id the app derives for a repeating task's next occurrence", () => {
    const name = "6F9619FF-8B86-D011-B42D-00C04FC964FF|next|1796835600"
    const bytes = createHash("sha256").update(name).digest()
    const id = derivedId(name)
    expect(id).toMatch(/^[0-9A-F]{8}-[0-9A-F]{4}-5[0-9A-F]{3}-[89AB][0-9A-F]{3}-[0-9A-F]{12}$/)
    expect(id.slice(0, 8)).toBe(bytes.subarray(0, 4).toString("hex").toUpperCase())
    expect(derivedId(name)).toBe(id)
  })

  it("splits a brain dump into items like the app", () => {
    expect(structureBrainDump("Call the gym. also renew passport and then book flights\n- buy shoes")).toEqual([
      "Call the gym",
      "Renew passport",
      "Book flights",
      "Buy shoes",
    ])
  })
})

// MARK: A connected phone and agent

interface Connected {
  store: MemoryStore
  deviceSecret: string
  agentSecret: string
}

async function connect(): Promise<Connected> {
  const store = new MemoryStore()
  const { deviceSecret } = await createConnection(store, now, newYork)
  const phone = await openWorkspace(store, deviceSecret, "device")
  if (!phone) throw new Error("the phone could not open its connection")
  return { store, deviceSecret, agentSecret: await phone.createLink() }
}

async function asPhone(connection: Connected): Promise<Workspace> {
  const workspace = await openWorkspace(connection.store, connection.deviceSecret, "device")
  if (!workspace) throw new Error("the phone could not open its connection")
  return workspace
}

async function asAgent(connection: Connected): Promise<Workspace> {
  const workspace = await openWorkspace(connection.store, connection.agentSecret, "agent")
  if (!workspace) throw new Error("the agent could not open its connection")
  return workspace
}

async function phoneSync(connection: Connected, cursor: number, changes: SyncChange[] = [], more = {}) {
  return (await asPhone(connection)).sync({ cursor, changes, ...more }, now)
}

let requestId = 0

/** Calls a tool the way an agent does and returns what it got back. */
async function call(connection: Connected, name: string, args: Record<string, unknown> = {}, at: Date = now) {
  const body = JSON.stringify({ jsonrpc: "2.0", id: ++requestId, method: "tools/call", params: { name, arguments: args } })
  const reply = (await handleMcp(await asAgent(connection), body, at)) as {
    result?: { content: { text: string }[]; isError: boolean }
    error?: { code: number; message: string }
  }
  if (!reply.result) throw new Error(reply.error?.message ?? "no result")
  const text = reply.result.content[0].text
  return { isError: reply.result.isError, text, value: reply.result.isError ? undefined : JSON.parse(text) }
}

const goalFromPhone: SyncChange = {
  kind: "Goal",
  id: "11111111-1111-4111-8111-111111111111",
  payload: {
    id: "11111111-1111-4111-8111-111111111111",
    title: "Dunk a basketball",
    isCompleted: false,
    createdAt: "2026-12-01T12:00:00Z",
  },
}

const taskFromPhone = (id: string, title: string, extra: Partial<Todo> = {}): SyncChange => ({
  kind: "Todo",
  id,
  payload: { id, title, isCompleted: false, createdAt: "2026-12-01T12:00:00Z", hasDueTime: false, focusMinutes: 0, ...extra },
})

describe("who can read a connection", () => {
  it("keeps the two secrets to their own roles", async () => {
    const connection = await connect()
    expect(await openWorkspace(connection.store, connection.agentSecret, "device")).toBeNull()
    expect(await openWorkspace(connection.store, connection.deviceSecret, "agent")).toBeNull()
    expect(await openWorkspace(connection.store, "cla_wrong", "agent")).toBeNull()
    expect(await openWorkspace(connection.store, "", "agent")).toBeNull()
  })

  it("stores nothing readable without a secret", async () => {
    const connection = await connect()
    await phoneSync(connection, 0, [goalFromPhone])
    await call(connection, "create_note", { content: "Plyometrics three times a week" })

    const everything = JSON.stringify([...(connection.store as never as { strings: Map<string, string> }).strings.entries()])
      + JSON.stringify([...(connection.store as never as { hashes: Map<string, Map<string, string>> }).hashes.values()].map((hash) => [...hash.entries()]))
    expect(everything).not.toContain("Dunk")
    expect(everything).not.toContain("Plyometrics")
    expect(everything).not.toContain(connection.agentSecret)
    expect(everything).not.toContain(connection.deviceSecret)
  })
})

describe("syncing with the phone", () => {
  it("lets the agent read what the phone uploaded", async () => {
    const connection = await connect()
    await phoneSync(connection, 0, [goalFromPhone])

    const goals = await call(connection, "list_goals")
    expect(goals.value.goals).toHaveLength(1)
    expect(goals.value.goals[0]).toMatchObject({ id: goalFromPhone.id, title: "Dunk a basketball", completed: false })
  })

  it("hands the phone what the agent changed, once", async () => {
    const connection = await connect()
    const first = await phoneSync(connection, 0, [goalFromPhone])
    expect(first.changes).toEqual([])

    const created = await call(connection, "create_task", { title: "Jump rope 10 minutes", due: "2026-12-03T07:00", repeat: "daily" })
    const second = await phoneSync(connection, first.cursor)

    expect(second.changes).toHaveLength(1)
    expect(second.changes[0]).toMatchObject({ kind: "Todo", id: created.value.id })
    expect(second.changes[0].payload).toEqual({
      id: created.value.id,
      title: "Jump rope 10 minutes",
      isCompleted: false,
      createdAt: "2026-12-02T15:00:00Z",
      dueDate: "2026-12-03T12:00:00Z",
      hasDueTime: true,
      recurrence: "daily",
      focusMinutes: 0,
    })
    expect(created.value.id).toMatch(/^[0-9A-F-]{36}$/)

    const third = await phoneSync(connection, second.cursor)
    expect(third.changes).toEqual([])
    expect(third.cursor).toBe(second.cursor)
  })

  it("tells the phone about deletions, then forgets them", async () => {
    const connection = await connect()
    const first = await phoneSync(connection, 0, [goalFromPhone])
    await call(connection, "delete_goal", { id: goalFromPhone.id })

    const second = await phoneSync(connection, first.cursor)
    expect(second.changes).toEqual([{ kind: "Goal", id: goalFromPhone.id, payload: null }])

    const third = await phoneSync(connection, second.cursor)
    expect(third.changes).toEqual([])
    expect((await call(connection, "list_goals", { status: "all" })).value.goals).toEqual([])
  })

  it("removes what the phone deleted", async () => {
    const connection = await connect()
    const first = await phoneSync(connection, 0, [goalFromPhone])
    await phoneSync(connection, first.cursor, [{ kind: "Goal", id: goalFromPhone.id, payload: null }])
    expect((await call(connection, "list_goals")).value.goals).toEqual([])
  })

  it("keeps the phone's version when both sides changed the same item", async () => {
    const connection = await connect()
    const id = "22222222-2222-4222-8222-222222222222"
    const first = await phoneSync(connection, 0, [taskFromPhone(id, "Stretch")])
    await call(connection, "update_task", { id, title: "Stretch (agent)" })

    const second = await phoneSync(connection, first.cursor, [taskFromPhone(id, "Stretch for 15 minutes")])
    expect(second.changes).toEqual([])
    expect((await call(connection, "list_tasks")).value.tasks[0].title).toBe("Stretch for 15 minutes")
  })

  it("picks up the phone's time zone and read-only switch", async () => {
    const connection = await connect()
    await phoneSync(connection, 0, [], { timeZone: "Europe/Paris", allowsChanges: false })

    const overview = await call(connection, "get_overview")
    expect(overview.value.time_zone).toBe("Europe/Paris")
    expect(overview.value.now).toBe("2026-12-02T16:00:00+01:00")

    const refused = await call(connection, "create_goal", { title: "Run a marathon" })
    expect(refused.isError).toBe(true)
    expect(refused.text).toContain("read-only")

    const list = (await handleMcp(await asAgent(connection), JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/list" }), now)) as {
      result: { tools: { name: string }[] }
    }
    const names = list.result.tools.map((tool) => tool.name)
    expect(names).toContain("list_goals")
    expect(names).not.toContain("create_goal")
  })

  it("rejects sync requests that don't make sense", () => {
    expect(parseSyncRequest(null)).toBeTypeOf("string")
    expect(parseSyncRequest({ changes: [{ kind: "Stats", id: "x", payload: null }] })).toBeTypeOf("string")
    expect(parseSyncRequest({ changes: [{ kind: "Goal", id: "a", payload: { id: "b" } }] })).toBeTypeOf("string")
    expect(parseSyncRequest({ cursor: 3, changes: [goalFromPhone] })).toMatchObject({ cursor: 3 })
  })
})

describe("what an agent can do", () => {
  let connection: Connected

  beforeEach(async () => {
    connection = await connect()
    await phoneSync(connection, 0, [goalFromPhone])
  })

  it("turns a goal into a plan: a project with ordered steps, dated tasks and a note", async () => {
    const overview = await call(connection, "get_overview")
    expect(overview.value.open_goals[0].title).toBe("Dunk a basketball")

    const project = await call(connection, "create_project", {
      name: "Dunk a basketball",
      tasks: ["Measure standing reach and vertical", "Start squat program", "Add depth jumps"],
    })
    expect(project.value.tasks.map((task: { title: string }) => task.title)).toEqual([
      "Measure standing reach and vertical",
      "Start squat program",
      "Add depth jumps",
    ])

    await call(connection, "create_task", { title: "Squats 3x8", due: "2026-12-03", repeat: "weekdays", category: "Training" })
    await call(connection, "create_note", { content: "Target: +8 inches of vertical in 16 weeks." })

    const second = await phoneSync(connection, 1)
    expect(second.changes.map((change) => change.kind).sort()).toEqual(["Category", "Note", "Project", "Todo"])
    const task = second.changes.find((change) => change.kind === "Todo")?.payload as unknown as Todo
    const category = second.changes.find((change) => change.kind === "Category")?.payload as { id: string; name: string; colorHex: string }
    expect(task.categoryID).toBe(category.id)
    expect(category).toMatchObject({ name: "Training" })
    expect(category.colorHex).toMatch(/^#[0-9A-F]{6}$/)
    expect(task).toMatchObject({ dueDate: "2026-12-03T05:00:00Z", hasDueTime: false, recurrence: "weekdays" })
  })

  it("adds the next occurrence when a repeating task is completed, and takes it back when reopened", async () => {
    const created = await call(connection, "create_task", { title: "Jump rope", due: "2026-12-02T07:00", repeat: "daily" })
    const done = await call(connection, "update_task", { id: created.value.id, completed: true })
    expect(done.value).toMatchObject({ completed: true, completed_at: "2026-12-02T10:00:00-05:00" })

    const open = await call(connection, "list_tasks")
    expect(open.value.tasks).toHaveLength(1)
    expect(open.value.tasks[0]).toMatchObject({ title: "Jump rope", due: "2026-12-03T07:00:00-05:00", repeat: "daily" })
    expect(open.value.tasks[0].id).not.toBe(created.value.id)

    // Completing again must not add a second copy.
    await call(connection, "update_task", { id: created.value.id, completed: true })
    expect((await call(connection, "list_tasks")).value.total).toBe(1)

    await call(connection, "update_task", { id: created.value.id, completed: false })
    const reopened = await call(connection, "list_tasks", { status: "all" })
    expect(reopened.value.tasks).toHaveLength(1)
    expect(reopened.value.tasks[0]).toMatchObject({ id: created.value.id, completed: false })
    expect(reopened.value.tasks[0].completed_at).toBeUndefined()
  })

  it("reschedules, clears and filters due dates", async () => {
    const a = await call(connection, "create_task", { title: "Overdue thing", due: "2026-12-01" })
    await call(connection, "create_task", { title: "Later thing", due: "2026-12-20T09:00" })
    await call(connection, "create_task", { title: "Someday" })

    expect(a.value).toMatchObject({ due: "2026-12-01", due_has_time: false, overdue: true })
    const soon = await call(connection, "list_tasks", { due_before: "2026-12-05" })
    expect(soon.value.tasks.map((task: { title: string }) => task.title)).toEqual(["Overdue thing"])
    const all = await call(connection, "list_tasks")
    expect(all.value.tasks.map((task: { title: string }) => task.title)).toEqual(["Overdue thing", "Later thing", "Someday"])

    const moved = await call(connection, "update_task", { id: a.value.id, due: "2026-12-05T18:30" })
    expect(moved.value).toMatchObject({ due: "2026-12-05T18:30:00-05:00", due_has_time: true })
    expect(moved.value.overdue).toBeUndefined()

    const cleared = await call(connection, "update_task", { id: a.value.id, due: null })
    expect(cleared.value.due).toBeUndefined()
  })

  it("leaves a task untouched when one field is bad", async () => {
    const created = await call(connection, "create_task", { title: "Book physio" })
    const bad = await call(connection, "update_task", { id: created.value.id, title: "Renamed", due: "whenever" })
    expect(bad.isError).toBe(true)
    expect((await call(connection, "list_tasks")).value.tasks[0].title).toBe("Book physio")
  })

  it("works on tasks inside a project", async () => {
    const project = await call(connection, "create_project", { name: "Vertical", tasks: ["Baseline test"] })
    const added = await call(connection, "add_project_task", { project_id: project.value.id, title: "Buy jump rope", due: "2026-12-04" })
    expect(added.value).toMatchObject({ title: "Buy jump rope", due: "2026-12-04" })

    await call(connection, "update_project_task", { project_id: project.value.id, task_id: added.value.id, completed: true })
    const listed = await call(connection, "list_projects")
    expect(listed.value.projects[0]).toMatchObject({ open_tasks: 1, completed_tasks: 1 })
    expect(listed.value.projects[0].tasks[0].title).toBe("Buy jump rope")

    await call(connection, "delete_project_task", { project_id: project.value.id, task_id: added.value.id })
    expect((await call(connection, "list_projects")).value.projects[0].tasks).toHaveLength(1)
  })

  it("keeps tasks when their category is deleted", async () => {
    const task = await call(connection, "create_task", { title: "Squats", category: "Training" })
    const categories = await call(connection, "list_categories")
    await call(connection, "delete_category", { id: categories.value.categories[0].id })
    const after = await call(connection, "list_tasks")
    expect(after.value.tasks[0].id).toBe(task.value.id)
    expect(after.value.tasks[0].category).toBeUndefined()
  })

  it("explains what's wrong instead of failing silently", async () => {
    expect((await call(connection, "create_task", {})).text).toBe('"title" is required.')
    expect((await call(connection, "update_goal", { id: "nope" })).text).toContain("No goal has the id")
    expect((await call(connection, "create_task", { title: "x", repeat: "hourly" })).text).toContain("must be one of")
    expect((await call(connection, "list_calendar_events")).text).toContain("calendar")
  })

  it("queues calendar events for the phone to add", async () => {
    await phoneSync(connection, 1, [], {
      calendarAvailable: true,
      events: [{ id: "e1", title: "Team practice", start: "2026-12-03T23:00:00Z", end: "2026-12-04T00:30:00Z", location: "Gym" }],
    })
    const listed = await call(connection, "list_calendar_events")
    expect(listed.value.events).toEqual([
      { id: "e1", title: "Team practice", start: "2026-12-03T18:00:00-05:00", end: "2026-12-03T19:30:00-05:00", location: "Gym" },
    ])

    await call(connection, "create_calendar_event", { title: "Vertical test", start: "2026-12-05T09:00", location: "Court 2" })
    const sync = await phoneSync(connection, 1)
    expect(sync.eventRequests).toHaveLength(1)
    expect(sync.eventRequests[0]).toMatchObject({
      title: "Vertical test",
      start: "2026-12-05T14:00:00Z",
      end: "2026-12-05T15:00:00Z",
      isAllDay: false,
      location: "Court 2",
    })

    const after = await phoneSync(connection, sync.cursor, [], { handledEventRequests: [sync.eventRequests[0].id] })
    expect(after.eventRequests).toEqual([])
  })

  it("reports the month's stats the phone uploaded", async () => {
    await phoneSync(connection, 1, [], {
      stats: [{ monthKey: "2026-12", tasksCompleted: 4, tasksCreated: 9, notesCreated: 1, projectsCreated: 0, brainDumpsRecorded: 0, focusSessionsCompleted: 2, focusMinutes: 50, goalsCreated: 1, goalsCompleted: 0 }],
    })
    expect((await call(connection, "get_stats")).value).toMatchObject({ month: "2026-12", tasks_completed: 4, focus_minutes: 50 })
    expect((await call(connection, "get_stats", { month: "2026-11" })).value.tasks_completed).toBe(0)
  })
})

describe("the MCP protocol", () => {
  const ask = async (connection: Connected, message: unknown) =>
    handleMcp(await asAgent(connection), typeof message === "string" ? message : JSON.stringify(message), now)

  it("introduces itself and negotiates a version", async () => {
    const connection = await connect()
    const reply = (await ask(connection, { jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-06-18" } })) as {
      result: { protocolVersion: string; capabilities: unknown; serverInfo: { name: string }; instructions: string }
    }
    expect(reply.result.protocolVersion).toBe("2025-06-18")
    expect(reply.result.capabilities).toEqual({ tools: { listChanged: false } })
    expect(reply.result.serverInfo.name).toBe("clouded")
    expect(reply.result.instructions).toContain("get_overview")

    const unknown = (await ask(connection, { jsonrpc: "2.0", id: 2, method: "initialize", params: { protocolVersion: "1999-01-01" } })) as {
      result: { protocolVersion: string }
    }
    expect(unknown.result.protocolVersion).toBe("2025-11-25")
  })

  it("lists every tool with a schema and hints", async () => {
    const connection = await connect()
    const reply = (await ask(connection, { jsonrpc: "2.0", id: "a", method: "tools/list" })) as {
      id: string
      result: { tools: { name: string; inputSchema: { type: string; required?: string[] }; annotations: { readOnlyHint: boolean; destructiveHint: boolean } }[] }
    }
    expect(reply.id).toBe("a")
    const byName = Object.fromEntries(reply.result.tools.map((tool) => [tool.name, tool]))
    expect(Object.keys(byName)).toHaveLength(30)
    expect(new Set(Object.keys(byName)).size).toBe(30)
    expect(byName.create_task.inputSchema.required).toEqual(["title"])
    expect(byName.list_tasks.annotations.readOnlyHint).toBe(true)
    expect(byName.delete_task.annotations).toMatchObject({ readOnlyHint: false, destructiveHint: true })
  })

  it("stays quiet for notifications and answers errors by the book", async () => {
    const connection = await connect()
    expect(await ask(connection, { jsonrpc: "2.0", method: "notifications/initialized" })).toBeNull()
    expect(await ask(connection, "{not json")).toMatchObject({ id: null, error: { code: -32700 } })
    expect(await ask(connection, { jsonrpc: "2.0", id: 1, method: "resources/list" })).toMatchObject({ error: { code: -32601 } })
    expect(await ask(connection, { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "nope" } })).toMatchObject({ error: { code: -32602 } })
    expect(await ask(connection, { jsonrpc: "2.0", id: 1, method: "ping" })).toEqual({ jsonrpc: "2.0", id: 1, result: {} })
    expect(await ask(connection, [])).toMatchObject({ error: { code: -32600 } })
    const batch = await ask(connection, [{ jsonrpc: "2.0", id: 1, method: "ping" }, { jsonrpc: "2.0", method: "notifications/initialized" }])
    expect(batch).toEqual([{ jsonrpc: "2.0", id: 1, result: {} }])
  })
})

describe("the web routes", () => {
  const post = (url: string, body: unknown, token?: string) =>
    new Request(url, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      body: JSON.stringify(body),
    })
  const withSecret = (secret: string) => ({ params: Promise.resolve({ secret }) })

  it("connects a phone, syncs it, serves an agent, and erases everything on disconnect", async () => {
    const created = await connectRoute(post("https://clouded.example/api/agent/connections", { timeZone: newYork }))
    expect(created.status).toBe(201)
    const { deviceSecret } = (await created.json()) as Record<string, string>
    const linked = await linkRoute(post("https://clouded.example/api/agent/link", {}, deviceSecret))
    expect(linked.status).toBe(201)
    const { agentUrl } = (await linked.json()) as Record<string, string>
    const agentSecret = agentUrl.split("/").pop() ?? ""
    expect(agentUrl).toBe(`https://clouded.example/api/mcp/${agentSecret}`)

    const synced = await syncRoute(post("https://clouded.example/api/agent/sync", { cursor: 0, changes: [goalFromPhone] }, deviceSecret))
    expect(synced.status).toBe(200)

    const listCall = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_goals", arguments: {} } }
    const viaLink = await mcpRoute(post(agentUrl, listCall), withSecret(agentSecret))
    expect(viaLink.status).toBe(200)
    expect(JSON.stringify(await viaLink.json())).toContain("Dunk a basketball")

    const viaBearer = await mcpBearerRoute(post("https://clouded.example/api/mcp", listCall, agentSecret))
    expect(viaBearer.status).toBe(200)

    // Asking for a link again replaces it: the old one stops working.
    const relinked = await linkRoute(post("https://clouded.example/api/agent/link", {}, deviceSecret))
    const newUrl = ((await relinked.json()) as Record<string, string>).agentUrl
    const newSecret = newUrl.split("/").pop() ?? ""
    expect(newSecret).not.toBe(agentSecret)
    expect((await mcpRoute(post(agentUrl, listCall), withSecret(agentSecret))).status).toBe(401)
    expect((await mcpRoute(post(newUrl, listCall), withSecret(newSecret))).status).toBe(200)

    const notification = await mcpRoute(post(newUrl, { jsonrpc: "2.0", method: "notifications/initialized" }), withSecret(newSecret))
    expect(notification.status).toBe(202)

    expect((await mcpRoute(post(newUrl, listCall), withSecret("cla_wrong"))).status).toBe(401)
    expect((await mcpRoute(post(newUrl, listCall), withSecret(deviceSecret))).status).toBe(401)
    expect((await syncRoute(post("https://clouded.example/api/agent/sync", { cursor: 0, changes: [] }, newSecret))).status).toBe(401)
    expect((await syncRoute(post("https://clouded.example/api/agent/sync", { changes: "x" }, deviceSecret))).status).toBe(400)
    expect(mcpGet().status).toBe(405)

    const gone = await disconnectRoute(
      new Request("https://clouded.example/api/agent/connections", { method: "DELETE", headers: { Authorization: `Bearer ${deviceSecret}` } }),
    )
    expect(gone.status).toBe(200)
    expect((await mcpRoute(post(newUrl, listCall), withSecret(newSecret))).status).toBe(401)
  })

  it("limits how many connections one network can create", async () => {
    const from = (address: string) => {
      const request = post("https://clouded.example/api/agent/connections", {})
      request.headers.set("cf-connecting-ip", address)
      return request
    }
    for (let attempt = 0; attempt < 10; attempt += 1) {
      expect((await connectRoute(from("198.51.100.7"))).status).toBe(201)
    }
    expect((await connectRoute(from("198.51.100.7"))).status).toBe(429)
    expect((await connectRoute(from("198.51.100.8"))).status).toBe(201)
  })

  it("turns the link off without disconnecting", async () => {
    const created = await connectRoute(post("https://clouded.example/api/agent/connections", {}))
    const { deviceSecret } = (await created.json()) as Record<string, string>
    const { agentUrl } = (await (await linkRoute(post("https://clouded.example/api/agent/link", {}, deviceSecret))).json()) as Record<string, string>
    const secret = agentUrl.split("/").pop() ?? ""
    const ping = { jsonrpc: "2.0", id: 1, method: "ping" }
    expect((await mcpRoute(post(agentUrl, ping), withSecret(secret))).status).toBe(200)

    const removed = await removeLinkRoute(
      new Request("https://clouded.example/api/agent/link", { method: "DELETE", headers: { Authorization: `Bearer ${deviceSecret}` } }),
    )
    expect(removed.status).toBe(200)
    expect((await mcpRoute(post(agentUrl, ping), withSecret(secret))).status).toBe(401)
    const synced = await syncRoute(post("https://clouded.example/api/agent/sync", { cursor: 0, changes: [] }, deviceSecret))
    expect(await synced.json()).toMatchObject({ hasLink: false, agents: [] })
  })
})

describe("goals with steps", () => {
  let connection: Connected

  beforeEach(async () => {
    connection = await connect()
  })

  it("creates a goal with a target date and a dated checklist in one call", async () => {
    const created = await call(connection, "create_goal", {
      title: "Dunk a basketball",
      target_date: "2027-04-01",
      steps: [
        { title: "Measure vertical jump", due: "2026-12-05" },
        { title: "Squats 3x8", due: "2026-12-07T07:00", repeat: "weekdays" },
        "Buy a jump rope",
      ],
    })
    expect(created.value).toMatchObject({ title: "Dunk a basketball", target_date: "2027-04-01", steps_done: 0, steps_total: 3 })
    expect(created.value.steps.map((step: { title: string }) => step.title)).toEqual(["Measure vertical jump", "Squats 3x8", "Buy a jump rope"])
    expect(created.value.steps[1]).toMatchObject({ due: "2026-12-07T07:00:00-05:00", repeat: "weekdays", goal_id: created.value.id })

    const synced = await phoneSync(connection, 0)
    const goal = synced.changes.find((change) => change.kind === "Goal")?.payload as { id: string; targetDate: string }
    expect(goal.targetDate).toBe("2027-04-01T04:00:00Z")
    const steps = synced.changes.filter((change) => change.kind === "Todo").map((change) => change.payload as unknown as Todo)
    expect(steps).toHaveLength(3)
    expect(steps.every((step) => step.goalID === goal.id)).toBe(true)
  })

  it("tracks progress as steps are completed, and keeps a routine on the goal", async () => {
    const goal = (await call(connection, "create_goal", { title: "Run a 10k", steps: [{ title: "Easy run", due: "2026-12-03", repeat: "daily" }, { title: "Buy shoes" }] })).value
    const run = goal.steps.find((step: { title: string }) => step.title === "Easy run")
    await call(connection, "update_task", { id: run.id, completed: true })

    const listed = (await call(connection, "list_goals")).value.goals[0]
    // The finished run plus its next occurrence, and the shoes.
    expect(listed).toMatchObject({ steps_done: 1, steps_total: 3 })
    expect(listed.steps.filter((step: { title: string }) => step.title === "Easy run")).toHaveLength(2)

    const onlySteps = (await call(connection, "list_tasks", { goal_id: goal.id.toLowerCase(), status: "all" })).value
    expect(onlySteps.total).toBe(3)
  })

  it("adds steps later, moves tasks on and off a goal, and changes the target date", async () => {
    const goal = (await call(connection, "create_goal", { title: "Learn Spanish" })).value
    const loose = (await call(connection, "create_task", { title: "Find a tutor" })).value
    expect(loose.goal_id).toBeUndefined()

    await call(connection, "add_goal_steps", { goal_id: goal.id, steps: [{ title: "Finish unit 1", due: "2026-12-20" }] })
    await call(connection, "update_task", { id: loose.id, goal_id: goal.id })
    await call(connection, "create_task", { title: "Daily flashcards", repeat: "daily", goal_id: goal.id })
    expect((await call(connection, "list_goals")).value.goals[0].steps_total).toBe(3)

    await call(connection, "update_task", { id: loose.id, goal_id: null })
    const updated = (await call(connection, "update_goal", { id: goal.id, target_date: "2027-06-01" })).value
    expect(updated).toMatchObject({ target_date: "2027-06-01", steps_total: 2 })
    expect((await call(connection, "update_goal", { id: goal.id, target_date: null })).value.target_date).toBeUndefined()

    expect((await call(connection, "create_task", { title: "x", goal_id: "nope" })).isError).toBe(true)
    expect((await call(connection, "add_goal_steps", { goal_id: goal.id, steps: [] })).isError).toBe(true)
    expect((await call(connection, "create_goal", { title: "Bad", steps: [{ due: "2026-12-20" }] })).isError).toBe(true)
  })

  it("flags a goal that is past its target date", async () => {
    await call(connection, "create_goal", { title: "Overdue", target_date: "2026-12-01" })
    expect((await call(connection, "list_goals")).value.goals[0].past_target).toBe(true)
  })

  it("keeps a deleted goal's steps as plain tasks unless asked to delete them", async () => {
    const kept = (await call(connection, "create_goal", { title: "Keep steps", steps: ["One", "Two"] })).value
    await call(connection, "delete_goal", { id: kept.id })
    const tasks = (await call(connection, "list_tasks")).value.tasks
    expect(tasks).toHaveLength(2)
    expect(tasks.every((task: { goal_id?: string }) => task.goal_id === undefined)).toBe(true)

    const dropped = (await call(connection, "create_goal", { title: "Drop steps", steps: ["Three"] })).value
    await call(connection, "delete_goal", { id: dropped.id, delete_steps: true })
    expect((await call(connection, "list_tasks")).value.total).toBe(2)
  })
})

describe("signing an agent in", () => {
  const site = "https://clouded.example"
  const callback = "https://agent.example/callback"
  const verifier = "a-verifier-that-is-long-enough-to-be-a-real-pkce-verifier"
  const challenge = createHash("sha256").update(verifier).digest("base64url")
  const jsonPost = (path: string, body: unknown, token?: string) =>
    new Request(site + path, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...(token ? { Authorization: `Bearer ${token}` } : {}) },
      body: JSON.stringify(body),
    })
  let network = 0
  beforeEach(() => {
    // Each test signs in from its own network, so the limit on code guesses doesn't count them together.
    network += 1
  })
  const formPost = (path: string, fields: Record<string, string>) =>
    new Request(site + path, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded", "cf-connecting-ip": `192.0.2.${network}` },
      body: new URLSearchParams(fields).toString(),
    })
  const listGoals = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_goals", arguments: {} } }

  let phones = 0

  async function phone() {
    // Each test's phone is on its own network, so the limit on new connections doesn't count them together.
    const request = jsonPost("/api/agent/connections", { timeZone: newYork })
    request.headers.set("cf-connecting-ip", `203.0.113.${++phones}`)
    const created = await connectRoute(request)
    const { deviceSecret } = (await created.json()) as Record<string, string>
    await syncRoute(jsonPost("/api/agent/sync", { cursor: 0, changes: [goalFromPhone] }, deviceSecret))
    return deviceSecret
  }

  async function register(redirectUris = [callback], name = "Claude") {
    const response = await registerRoute(jsonPost("/api/oauth/register", { client_name: name, redirect_uris: redirectUris }))
    return { status: response.status, body: (await response.json()) as Record<string, string> }
  }

  async function pairingCode(deviceSecret: string) {
    const response = await pairingRoute(jsonPost("/api/agent/pairing", {}, deviceSecret))
    const body = (await response.json()) as { code: string; serverUrl: string; expiresAt: string }
    expect(body.code).toMatch(/^[A-Z2-9]{4}-[A-Z2-9]{4}$/)
    expect(body.serverUrl).toBe(`${site}/api/mcp`)
    expect(body.expiresAt).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/)
    return body
  }

  const authorizeFields = (clientId: string, extra: Record<string, string> = {}) => ({
    response_type: "code",
    client_id: clientId,
    redirect_uri: callback,
    state: "xyz",
    code_challenge: challenge,
    code_challenge_method: "S256",
    ...extra,
  })

  /** Signs an agent in all the way and returns its tokens. */
  async function signIn(deviceSecret: string) {
    const client = (await register()).body
    const { code } = await pairingCode(deviceSecret)
    const approved = await authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { pairing_code: code.toLowerCase().replace("-", " "), decision: "allow" })))
    expect(approved.status).toBe(303)
    const back = new URL(approved.headers.get("location") ?? "")
    expect(back.origin + back.pathname).toBe(callback)
    expect(back.searchParams.get("state")).toBe("xyz")
    const authorizationCode = back.searchParams.get("code") ?? ""
    const tokens = await tokenRoute(
      formPost("/api/oauth/token", { grant_type: "authorization_code", code: authorizationCode, code_verifier: verifier, client_id: client.client_id, redirect_uri: callback }),
    )
    expect(tokens.status).toBe(200)
    return { client, authorizationCode, tokens: (await tokens.json()) as { access_token: string; refresh_token: string; expires_in: number; token_type: string } }
  }

  it("tells an agent without a token where to sign in", async () => {
    const refused = await mcpBearerRoute(jsonPost("/api/mcp", listGoals))
    expect(refused.status).toBe(401)
    expect(refused.headers.get("www-authenticate")).toBe(`Bearer resource_metadata="${site}/.well-known/oauth-protected-resource"`)

    const resource = (await protectedResourceRoute(new Request(`${site}/.well-known/oauth-protected-resource/api/mcp`)).json()) as Record<string, unknown>
    expect(resource).toMatchObject({ resource: `${site}/api/mcp`, authorization_servers: [site] })
    const server = (await authorizationServerRoute(new Request(`${site}/.well-known/oauth-authorization-server`)).json()) as Record<string, unknown>
    expect(server).toMatchObject({
      issuer: site,
      authorization_endpoint: `${site}/api/oauth/authorize`,
      token_endpoint: `${site}/api/oauth/token`,
      registration_endpoint: `${site}/api/oauth/register`,
      code_challenge_methods_supported: ["S256"],
    })
  })

  it("signs an agent in with a pairing code and lets it read the person's goals", async () => {
    const deviceSecret = await phone()
    const { tokens } = await signIn(deviceSecret)
    expect(tokens.token_type).toBe("Bearer")
    expect(tokens.expires_in).toBe(3600)

    const reply = await mcpBearerRoute(jsonPost("/api/mcp", listGoals, tokens.access_token))
    expect(reply.status).toBe(200)
    expect(JSON.stringify(await reply.json())).toContain("Dunk a basketball")

    // A refresh token gets tokens; it doesn't open the data.
    expect((await mcpBearerRoute(jsonPost("/api/mcp", listGoals, tokens.refresh_token))).status).toBe(401)

    const synced = (await (await syncRoute(jsonPost("/api/agent/sync", { cursor: 0, changes: [] }, deviceSecret))).json()) as { agents: { name: string }[] }
    expect(synced.agents.map((agent) => agent.name)).toEqual(["Claude"])
    // Dates the app reads never carry fractions of a second.
    expect((synced.agents[0] as unknown as { connectedAt: string }).connectedAt).toMatch(/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/)
  })

  it("shows a sign-in page that names the agent and escapes what it sends", async () => {
    await phone()
    const client = (await register([callback], "<script>alert(1)</script>")).body
    const page = await authorizePage(new Request(`${site}/api/oauth/authorize?${new URLSearchParams(authorizeFields(client.client_id, { state: '"><b>' }))}`))
    expect(page.status).toBe(200)
    expect(page.headers.get("content-security-policy")).toContain("frame-ancestors 'none'")
    const html = await page.text()
    expect(html).toContain("&lt;script&gt;alert(1)&lt;/script&gt;")
    expect(html).not.toContain("<script>alert(1)")
    expect(html).not.toContain('"><b>')
    expect(html).toContain("agent.example")
  })

  it("refuses wrong, reused and expired pairing codes", async () => {
    const deviceSecret = await phone()
    const client = (await register()).body
    const wrong = await authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { pairing_code: "AAAA-AAAA", decision: "allow" })))
    expect(wrong.status).toBe(400)
    expect(await wrong.text()).toContain("isn&#39;t right")

    const { code } = await pairingCode(deviceSecret)
    const first = await authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { pairing_code: code, decision: "allow" })))
    expect(first.status).toBe(303)
    const second = await authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { pairing_code: code, decision: "allow" })))
    expect(second.status).toBe(400)

    vi.useFakeTimers({ now: Date.now() })
    try {
      const later = await pairingCode(deviceSecret)
      vi.advanceTimersByTime(11 * 60 * 1000)
      const expired = await authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { pairing_code: later.code, decision: "allow" })))
      expect(expired.status).toBe(400)
    } finally {
      vi.useRealTimers()
    }
  })

  it("caps how many codes one network can try", async () => {
    await phone()
    const client = (await register()).body
    const guess = () => authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { pairing_code: "AAAA-AAAA", decision: "allow" })))
    for (let attempt = 0; attempt < 10; attempt += 1) expect((await guess()).status).toBe(400)
    expect((await guess()).status).toBe(429)
  })

  it("sends the person back with an error when they cancel", async () => {
    await phone()
    const client = (await register()).body
    const cancelled = await authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { decision: "deny" })))
    expect(cancelled.status).toBe(303)
    const back = new URL(cancelled.headers.get("location") ?? "")
    expect(back.searchParams.get("error")).toBe("access_denied")
    expect(back.searchParams.get("state")).toBe("xyz")
  })

  it("never sends the person to an address the agent didn't register", async () => {
    await phone()
    const client = (await register()).body
    const elsewhere = await authorizePage(
      new Request(`${site}/api/oauth/authorize?${new URLSearchParams(authorizeFields(client.client_id, { redirect_uri: "https://evil.example/callback" }))}`),
    )
    expect(elsewhere.status).toBe(400)
    expect(elsewhere.headers.get("location")).toBeNull()

    const unknown = await authorizePage(new Request(`${site}/api/oauth/authorize?${new URLSearchParams(authorizeFields("nobody"))}`))
    expect(unknown.status).toBe(400)
    const noPkce = await authorizePage(new Request(`${site}/api/oauth/authorize?${new URLSearchParams(authorizeFields(client.client_id, { code_challenge_method: "plain" }))}`))
    expect(noPkce.status).toBe(400)

    expect((await register(["javascript:alert(1)"])).status).toBe(400)
    expect((await register(["http://example.com/callback"])).status).toBe(400)
    expect((await register([])).status).toBe(400)
  })

  it("lets an app on the same computer come back on any port", async () => {
    const deviceSecret = await phone()
    const client = (await register(["http://127.0.0.1:3000/callback"], "Codex")).body
    const { code } = await pairingCode(deviceSecret)
    const approved = await authorizeSubmit(
      formPost("/api/oauth/authorize", authorizeFields(client.client_id, { redirect_uri: "http://127.0.0.1:51234/callback", pairing_code: code, decision: "allow" })),
    )
    expect(approved.status).toBe(303)
    expect(approved.headers.get("location")).toContain("http://127.0.0.1:51234/callback?code=")
  })

  it("accepts an authorization code once, and only with the right verifier", async () => {
    const deviceSecret = await phone()
    const { client, authorizationCode } = await signIn(deviceSecret)
    const again = await tokenRoute(
      formPost("/api/oauth/token", { grant_type: "authorization_code", code: authorizationCode, code_verifier: verifier, client_id: client.client_id }),
    )
    expect(again.status).toBe(400)
    expect(await again.json()).toMatchObject({ error: "invalid_grant" })

    const { code } = await pairingCode(deviceSecret)
    const approved = await authorizeSubmit(formPost("/api/oauth/authorize", authorizeFields(client.client_id, { pairing_code: code, decision: "allow" })))
    const fresh = new URL(approved.headers.get("location") ?? "").searchParams.get("code") ?? ""
    const wrongVerifier = await tokenRoute(
      formPost("/api/oauth/token", { grant_type: "authorization_code", code: fresh, code_verifier: "not-the-verifier", client_id: client.client_id }),
    )
    expect(wrongVerifier.status).toBe(400)
    expect((await tokenRoute(formPost("/api/oauth/token", { grant_type: "password" }))).status).toBe(400)
  })

  it("swaps tokens on refresh and retires the old ones", async () => {
    const deviceSecret = await phone()
    const { client, tokens } = await signIn(deviceSecret)
    const refreshed = await tokenRoute(formPost("/api/oauth/token", { grant_type: "refresh_token", refresh_token: tokens.refresh_token, client_id: client.client_id }))
    expect(refreshed.status).toBe(200)
    const next = (await refreshed.json()) as { access_token: string; refresh_token: string }
    expect(next.access_token).not.toBe(tokens.access_token)

    expect((await mcpBearerRoute(jsonPost("/api/mcp", listGoals, next.access_token))).status).toBe(200)
    expect((await mcpBearerRoute(jsonPost("/api/mcp", listGoals, tokens.access_token))).status).toBe(401)
    const reused = await tokenRoute(formPost("/api/oauth/token", { grant_type: "refresh_token", refresh_token: tokens.refresh_token, client_id: client.client_id }))
    expect(reused.status).toBe(400)

    // Still one agent in the person's list, not two.
    const synced = (await (await syncRoute(jsonPost("/api/agent/sync", { cursor: 0, changes: [] }, deviceSecret))).json()) as { agents: unknown[] }
    expect(synced.agents).toHaveLength(1)
  })

  it("makes an agent sign in again once its access token has expired", async () => {
    const deviceSecret = await phone()
    vi.useFakeTimers({ now: Date.now() })
    try {
      const { tokens } = await signIn(deviceSecret)
      vi.advanceTimersByTime(61 * 60 * 1000)
      expect((await mcpBearerRoute(jsonPost("/api/mcp", listGoals, tokens.access_token))).status).toBe(401)
    } finally {
      vi.useRealTimers()
    }
  })

  it("cuts an agent off when the person removes it, and all of them on disconnect", async () => {
    const deviceSecret = await phone()
    const first = await signIn(deviceSecret)
    const second = await signIn(deviceSecret)
    const listed = (await (await syncRoute(jsonPost("/api/agent/sync", { cursor: 0, changes: [] }, deviceSecret))).json()) as { agents: { id: string }[] }
    expect(listed.agents).toHaveLength(2)

    const after = (await (await syncRoute(jsonPost("/api/agent/sync", { cursor: 0, changes: [], revokedAgents: [listed.agents[0].id] }, deviceSecret))).json()) as { agents: unknown[] }
    expect(after.agents).toHaveLength(1)
    expect((await mcpBearerRoute(jsonPost("/api/mcp", listGoals, first.tokens.access_token))).status).toBe(401)
    expect((await tokenRoute(formPost("/api/oauth/token", { grant_type: "refresh_token", refresh_token: first.tokens.refresh_token }))).status).toBe(400)
    expect((await mcpBearerRoute(jsonPost("/api/mcp", listGoals, second.tokens.access_token))).status).toBe(200)

    await disconnectRoute(new Request(`${site}/api/agent/connections`, { method: "DELETE", headers: { Authorization: `Bearer ${deviceSecret}` } }))
    expect((await mcpBearerRoute(jsonPost("/api/mcp", listGoals, second.tokens.access_token))).status).toBe(401)
    expect((await tokenRoute(formPost("/api/oauth/token", { grant_type: "refresh_token", refresh_token: second.tokens.refresh_token }))).status).toBe(400)
  })
})
