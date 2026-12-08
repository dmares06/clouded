import { createHash } from "node:crypto"
import { beforeEach, describe, expect, it } from "vitest"

import { DELETE as disconnectRoute, POST as connectRoute } from "@/app/api/agent/connections/route"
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
  const { deviceSecret, agentSecret } = await createConnection(store, now, newYork)
  return { store, deviceSecret, agentSecret }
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
    expect(Object.keys(byName)).toHaveLength(29)
    expect(new Set(Object.keys(byName)).size).toBe(29)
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
    const { deviceSecret, agentSecret, agentUrl } = (await created.json()) as Record<string, string>
    expect(agentUrl).toBe(`https://clouded.example/api/mcp/${agentSecret}`)

    const synced = await syncRoute(post("https://clouded.example/api/agent/sync", { cursor: 0, changes: [goalFromPhone] }, deviceSecret))
    expect(synced.status).toBe(200)

    const listCall = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_goals", arguments: {} } }
    const viaLink = await mcpRoute(post(agentUrl, listCall), withSecret(agentSecret))
    expect(viaLink.status).toBe(200)
    expect(JSON.stringify(await viaLink.json())).toContain("Dunk a basketball")

    const viaBearer = await mcpBearerRoute(post("https://clouded.example/api/mcp", listCall, agentSecret))
    expect(viaBearer.status).toBe(200)

    const notification = await mcpRoute(post(agentUrl, { jsonrpc: "2.0", method: "notifications/initialized" }), withSecret(agentSecret))
    expect(notification.status).toBe(202)

    expect((await mcpRoute(post(agentUrl, listCall), withSecret("cla_wrong"))).status).toBe(401)
    expect((await mcpRoute(post(agentUrl, listCall), withSecret(deviceSecret))).status).toBe(401)
    expect((await syncRoute(post("https://clouded.example/api/agent/sync", { cursor: 0, changes: [] }, agentSecret))).status).toBe(401)
    expect((await syncRoute(post("https://clouded.example/api/agent/sync", { changes: "x" }, deviceSecret))).status).toBe(400)
    expect(mcpGet().status).toBe(405)

    const gone = await disconnectRoute(
      new Request("https://clouded.example/api/agent/connections", { method: "DELETE", headers: { Authorization: `Bearer ${deviceSecret}` } }),
    )
    expect(gone.status).toBe(200)
    expect((await mcpRoute(post(agentUrl, listCall), withSecret(agentSecret))).status).toBe(401)
  })
})
