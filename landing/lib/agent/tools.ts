/**
 * Everything a personal agent can do in Clouded. Each tool reads or changes the person's items
 * the same way the app's own screens do, so what an agent adds looks like anything else they wrote.
 */
import type { BrainDump, CalendarEvent, Category, EventRequest, Goal, MonthlyStats, Note, Project, Todo } from "./model"
import { brainDumpTitle, categoryColor, derivedId, newItemId, structureBrainDump } from "./model"
import type { ParsedDate, RepeatRule } from "./time"
import { addDays, dayText, momentText, nextRepeatDate, parseAgentDate, repeatRules, startOfDay, storedDate } from "./time"
import type { Extras, Workspace } from "./workspace"

type Json = Record<string, unknown>
type Args = Record<string, unknown>

/** A problem the agent can act on: a missing field, an unknown id. The message is sent back to it as is. */
export class ToolError extends Error {}

export interface ToolContext {
  workspace: Workspace
  extras: Extras
  now: Date
}

interface Parameter {
  name: string
  schema: Json
  required?: boolean
}

export interface Tool {
  name: string
  title: string
  description: string
  parameters: Parameter[]
  /** `true` for tools that add, change or delete. They are hidden while access is read-only. */
  changesData?: boolean
  /** `true` for tools that remove something the person wrote. */
  destructive?: boolean
  run(context: ToolContext, args: Args): Json | Promise<Json>
}

/** The tool as listed to an agent over MCP. */
export function toolDefinition(tool: Tool): Json {
  const required = tool.parameters.filter((parameter) => parameter.required).map((parameter) => parameter.name)
  return {
    name: tool.name,
    title: tool.title,
    description: tool.description,
    inputSchema: {
      type: "object",
      properties: Object.fromEntries(tool.parameters.map((parameter) => [parameter.name, parameter.schema])),
      ...(required.length > 0 ? { required } : {}),
    },
    annotations: {
      title: tool.title,
      readOnlyHint: !tool.changesData,
      destructiveHint: tool.destructive ?? false,
      openWorldHint: false,
    },
  }
}

// MARK: Parameters

const text = (name: string, description: string, required = false): Parameter => ({
  name,
  schema: { type: "string", description },
  required,
})
const clearableText = (name: string, description: string): Parameter => ({
  name,
  schema: { type: ["string", "null"], description },
})
const flag = (name: string, description: string): Parameter => ({ name, schema: { type: "boolean", description } })
const count = (name: string, description: string): Parameter => ({ name, schema: { type: "integer", description } })
const choice = (name: string, description: string, options: string[]): Parameter => ({
  name,
  schema: { type: "string", description, enum: options },
})
const textList = (name: string, description: string): Parameter => ({
  name,
  schema: { type: "array", description, items: { type: "string" } },
})

const stepList = (name: string, description: string): Parameter => ({
  name,
  schema: {
    type: "array",
    description,
    items: {
      type: "object",
      properties: {
        title: { type: "string", description: "What needs doing." },
        due: { type: "string", description: "When this step is due: 2026-12-10, or 2026-12-10T15:00 for a time." },
        repeat: { type: "string", description: "For a routine: how often the step comes back after it's completed.", enum: [...repeatRules] },
      },
      required: ["title"],
    },
  },
})

const dateHelp = "Use 2026-12-10 for a day, or 2026-12-10T15:00 for a time in the person's time zone."
const statusOptions = ["open", "completed", "all"]
const repeatOptions = ["none", ...repeatRules]

// MARK: Reading arguments

/** Trimmed text, or `undefined` when the key is missing, null or blank. */
function optionalText(args: Args, key: string): string | undefined {
  const value = args[key]
  if (value === undefined || value === null) return undefined
  if (typeof value !== "string") throw new ToolError(`"${key}" must be text.`)
  const trimmed = value.trim()
  return trimmed === "" ? undefined : trimmed
}

function requiredText(args: Args, key: string): string {
  const value = optionalText(args, key)
  if (value === undefined) throw new ToolError(`"${key}" is required.`)
  return value
}

function optionalFlag(args: Args, key: string): boolean | undefined {
  const value = args[key]
  if (value === undefined || value === null) return undefined
  if (typeof value !== "boolean") throw new ToolError(`"${key}" must be true or false.`)
  return value
}

function optionalCount(args: Args, key: string, fallback: number): number {
  const value = args[key]
  if (value === undefined || value === null) return fallback
  if (typeof value !== "number" || !Number.isInteger(value)) throw new ToolError(`"${key}" must be a whole number.`)
  return Math.max(1, value)
}

function optionalChoice(args: Args, key: string, options: string[]): string | undefined {
  const value = optionalText(args, key)
  if (value !== undefined && !options.includes(value)) {
    throw new ToolError(`"${key}" must be one of: ${options.join(", ")}.`)
  }
  return value
}

function textItems(args: Args, key: string): string[] {
  const value = args[key]
  if (value === undefined || value === null) return []
  if (!Array.isArray(value) || value.some((item) => typeof item !== "string")) {
    throw new ToolError(`"${key}" must be a list of text.`)
  }
  return (value as string[]).map((item) => item.trim()).filter(Boolean)
}

function optionalDate(context: ToolContext, args: Args, key: string): ParsedDate | undefined {
  const value = optionalText(args, key)
  if (value === undefined) return undefined
  const parsed = parseAgentDate(value, context.workspace.timeZone)
  if (!parsed) {
    throw new ToolError(`"${key}" is not a date Clouded can read. ${dateHelp}`)
  }
  return parsed
}

/** The repeat rule in `repeat`, or `undefined` for "none" or when it wasn't sent. */
function repeatRule(args: Args): RepeatRule | undefined {
  const value = optionalChoice(args, "repeat", repeatOptions)
  return value === undefined || value === "none" ? undefined : (value as RepeatRule)
}

const has = (args: Args, key: string) => args[key] !== undefined

interface StepInput {
  title: string
  due?: ParsedDate
  recurrence?: RepeatRule
}

/** The steps in `key`: a list of { title, due, repeat }. Plain text is accepted as a title. */
function stepInputs(context: ToolContext, args: Args, key: string): StepInput[] {
  const value = args[key]
  if (value === undefined || value === null) return []
  if (!Array.isArray(value)) throw new ToolError(`"${key}" must be a list of steps.`)
  return value.map((entry, index) => {
    const fields: Args = typeof entry === "string" ? { title: entry } : (entry as Args)
    if (typeof fields !== "object" || fields === null || Array.isArray(fields)) {
      throw new ToolError(`Step ${index + 1} in "${key}" must be an object with a title.`)
    }
    return { title: requiredText(fields, "title"), due: optionalDate(context, fields, "due"), recurrence: repeatRule(fields) }
  })
}

// MARK: Lookups

function findOrThrow<T>(found: T | undefined, what: string, id: string, listTool: string): T {
  if (!found) throw new ToolError(`No ${what} has the id ${id}. Use ${listTool} to find it.`)
  return found
}

const findTask = (context: ToolContext, args: Args) => {
  const id = requiredText(args, "id")
  return findOrThrow(context.workspace.find("Todo", id), "task", id, "list_tasks")
}

const findGoal = (context: ToolContext, args: Args) => {
  const id = requiredText(args, "id")
  return findOrThrow(context.workspace.find("Goal", id), "goal", id, "list_goals")
}

const findNote = (context: ToolContext, args: Args) => {
  const id = requiredText(args, "id")
  return findOrThrow(context.workspace.find("Note", id), "note", id, "list_notes")
}

const findProject = (context: ToolContext, args: Args, key: string) => {
  const id = requiredText(args, key)
  return findOrThrow(context.workspace.find("Project", id), "project", id, "list_projects")
}

function findProjectTask(project: Project, args: Args): Todo {
  const id = requiredText(args, "task_id").toUpperCase()
  const task = project.tasks.find((candidate) => candidate.id.toUpperCase() === id)
  if (!task) throw new ToolError(`The project "${project.name}" has no task with the id ${id}.`)
  return task
}

const sameName = (first: string, second: string) => first.localeCompare(second, undefined, { sensitivity: "accent" }) === 0

const contains = (haystack: string, needle: string) =>
  haystack.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase().includes(needle.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase())

/** The id of the category with this name, created if there isn't one yet. */
function categoryId(context: ToolContext, name: string | undefined): string | undefined {
  if (name === undefined) return undefined
  const existing = context.workspace.all("Category").find((category) => sameName(category.name, name))
  if (existing) return existing.id
  const created: Category = { id: newItemId(), name, colorHex: categoryColor(name) }
  context.workspace.put("Category", created)
  return created.id
}

// MARK: JSON for each item

const time = (value: string) => new Date(value)

function isOverdue(context: ToolContext, task: Todo): boolean {
  if (task.isCompleted || !task.dueDate) return false
  const due = time(task.dueDate).getTime()
  const limit = task.hasDueTime ? context.now : startOfDay(context.workspace.timeZone, context.now)
  return due < limit.getTime()
}

/** Leaves out fields that have no value, so results stay short. */
function compact(fields: Json): Json {
  return Object.fromEntries(Object.entries(fields).filter(([, value]) => value !== undefined))
}

function taskJson(context: ToolContext, task: Todo): Json {
  const zone = context.workspace.timeZone
  const category = task.categoryID ? context.workspace.find("Category", task.categoryID) : undefined
  return compact({
    id: task.id,
    title: task.title,
    completed: task.isCompleted,
    due: task.dueDate ? (task.hasDueTime ? momentText(zone, time(task.dueDate)) : dayText(zone, time(task.dueDate))) : undefined,
    due_has_time: task.dueDate ? task.hasDueTime : undefined,
    overdue: isOverdue(context, task) ? true : undefined,
    repeat: task.recurrence,
    category: category?.name,
    completed_at: task.completedAt ? momentText(zone, time(task.completedAt)) : undefined,
    focus_minutes: task.focusMinutes > 0 ? task.focusMinutes : undefined,
    goal_id: task.goalID,
    created_at: momentText(zone, time(task.createdAt)),
  })
}

/** The tasks that are steps toward a goal, soonest due first. */
const stepsOf = (context: ToolContext, goalId: string) =>
  sortedByDue(context.workspace.all("Todo").filter((task) => task.goalID === goalId))

function goalJson(context: ToolContext, goal: Goal, includeSteps = false): Json {
  const zone = context.workspace.timeZone
  const steps = stepsOf(context, goal.id)
  const target = goal.targetDate ? time(goal.targetDate) : undefined
  return compact({
    id: goal.id,
    title: goal.title,
    completed: goal.isCompleted,
    target_date: target ? dayText(zone, target) : undefined,
    past_target: target && !goal.isCompleted && target.getTime() < startOfDay(zone, context.now).getTime() ? true : undefined,
    steps_done: steps.filter((step) => step.isCompleted).length,
    steps_total: steps.length,
    steps: includeSteps ? steps.map((step) => taskJson(context, step)) : undefined,
    created_at: momentText(zone, time(goal.createdAt)),
    completed_at: goal.completedAt ? momentText(zone, time(goal.completedAt)) : undefined,
  })
}

function noteJson(context: ToolContext, note: Note): Json {
  return { id: note.id, content: note.content, updated_at: momentText(context.workspace.timeZone, time(note.updatedAt)) }
}

function projectTaskJson(context: ToolContext, task: Todo): Json {
  return compact({
    id: task.id,
    title: task.title,
    completed: task.isCompleted,
    due: task.dueDate ? dayText(context.workspace.timeZone, time(task.dueDate)) : undefined,
  })
}

function projectJson(context: ToolContext, project: Project, includeTasks = true): Json {
  return compact({
    id: project.id,
    name: project.name,
    open_tasks: project.tasks.filter((task) => !task.isCompleted).length,
    completed_tasks: project.tasks.filter((task) => task.isCompleted).length,
    created_at: momentText(context.workspace.timeZone, time(project.createdAt)),
    tasks: includeTasks ? project.tasks.map((task) => projectTaskJson(context, task)) : undefined,
  })
}

function brainDumpJson(context: ToolContext, dump: BrainDump): Json {
  return {
    id: dump.id,
    title: dump.title,
    text: dump.rawText,
    items: dump.structuredItems,
    created_at: momentText(context.workspace.timeZone, time(dump.createdAt)),
  }
}

const categoryJson = (category: Category): Json => ({ id: category.id, name: category.name, color: category.colorHex })

function statsJson(stats: MonthlyStats): Json {
  return {
    month: stats.monthKey,
    tasks_created: stats.tasksCreated,
    tasks_completed: stats.tasksCompleted,
    goals_created: stats.goalsCreated,
    goals_completed: stats.goalsCompleted,
    notes_created: stats.notesCreated,
    projects_created: stats.projectsCreated,
    brain_dumps_recorded: stats.brainDumpsRecorded,
    focus_sessions_completed: stats.focusSessionsCompleted,
    focus_minutes: stats.focusMinutes,
  }
}

function eventJson(context: ToolContext, event: CalendarEvent): Json {
  const zone = context.workspace.timeZone
  return compact({
    id: event.id,
    title: event.title,
    start: momentText(zone, time(event.start)),
    end: momentText(zone, time(event.end)),
    location: event.location,
  })
}

const deleted = (id: string, name: string): Json => ({ deleted: true, id, name })

// MARK: Ordering

const newestFirst = <T extends { createdAt: string }>(items: T[]) =>
  [...items].sort((first, second) => second.createdAt.localeCompare(first.createdAt))

/** Dated tasks first, soonest at the top, then undated ones from newest to oldest. */
function sortedByDue(tasks: Todo[]): Todo[] {
  return [...tasks].sort((first, second) => {
    if (first.dueDate && second.dueDate) return time(first.dueDate).getTime() - time(second.dueDate).getTime()
    if (first.dueDate) return -1
    if (second.dueDate) return 1
    return second.createdAt.localeCompare(first.createdAt)
  })
}

function currentMonthKey(context: ToolContext): string {
  return dayText(context.workspace.timeZone, context.now).slice(0, 7)
}

const emptyStats = (monthKey: string): MonthlyStats => ({
  monthKey,
  tasksCompleted: 0,
  tasksCreated: 0,
  notesCreated: 0,
  projectsCreated: 0,
  brainDumpsRecorded: 0,
  focusSessionsCompleted: 0,
  focusMinutes: 0,
  goalsCreated: 0,
  goalsCompleted: 0,
})

const statsFor = (context: ToolContext, monthKey: string) =>
  context.extras.stats.find((stats) => stats.monthKey === monthKey) ?? emptyStats(monthKey)

// MARK: Tasks that repeat

/**
 * The task that follows a repeating one when it's completed. Its id is derived from the task and
 * the next date, so the phone and the server never create two copies of the same occurrence.
 */
function nextOccurrence(context: ToolContext, task: Todo, after: Date): Todo | undefined {
  if (!task.recurrence) return undefined
  const zone = context.workspace.timeZone
  const base = task.dueDate ? time(task.dueDate) : startOfDay(zone, after)
  const nextDue = nextRepeatDate(task.recurrence, zone, base, after)
  return compact({
    id: derivedId(`${task.id}|next|${Math.floor(nextDue.getTime() / 1000)}`),
    title: task.title,
    isCompleted: false,
    createdAt: storedDate(after),
    categoryID: task.categoryID,
    dueDate: storedDate(nextDue),
    hasDueTime: task.hasDueTime,
    recurrence: task.recurrence,
    focusMinutes: 0,
    goalID: task.goalID,
  }) as unknown as Todo
}

/** Checks a task off or back on, adding or taking away a repeating task's next occurrence as the app does. */
function setTaskCompleted(context: ToolContext, task: Todo, completed: boolean): Todo {
  if (task.isCompleted === completed) return task
  const workspace = context.workspace

  if (completed) {
    const next = nextOccurrence(context, task, context.now)
    if (next && !workspace.find("Todo", next.id)) workspace.put("Todo", next)
    const done: Todo = { ...task, isCompleted: true, completedAt: storedDate(context.now) }
    workspace.put("Todo", done)
    return done
  }

  // Reopening takes the next occurrence away again, as long as nobody has touched it.
  const spawned = nextOccurrence(context, task, task.completedAt ? time(task.completedAt) : context.now)
  const existing = spawned ? workspace.find("Todo", spawned.id) : undefined
  if (spawned && existing && !existing.isCompleted && existing.dueDate === spawned.dueDate && existing.title === spawned.title) {
    workspace.remove("Todo", existing.id)
  }
  const reopened: Todo = { ...task, isCompleted: false }
  delete reopened.completedAt
  workspace.put("Todo", reopened)
  return reopened
}

function newTask(context: ToolContext, title: string, due?: ParsedDate): Todo {
  return compact({
    id: newItemId(),
    title,
    isCompleted: false,
    createdAt: storedDate(context.now),
    dueDate: due ? storedDate(due.date) : undefined,
    hasDueTime: due?.hasTime ?? false,
    focusMinutes: 0,
  }) as unknown as Todo
}

/** Adds tasks that are steps toward a goal. */
function addSteps(context: ToolContext, goal: Goal, steps: StepInput[]): void {
  for (const step of steps) {
    const task = newTask(context, step.title, step.due)
    if (step.recurrence) task.recurrence = step.recurrence
    task.goalID = goal.id
    context.workspace.put("Todo", task)
  }
}

/** Sets or clears a due date in place. */
function applyDue(task: Todo, due: ParsedDate | undefined, allowTime: boolean): void {
  if (due) {
    task.dueDate = storedDate(due.date)
    task.hasDueTime = allowTime && due.hasTime
  } else {
    delete task.dueDate
    task.hasDueTime = false
  }
}

// MARK: The tools

const overviewTools: Tool[] = [
  {
    name: "get_overview",
    title: "Get overview",
    description:
      "Everything at a glance: the current date, open goals, open tasks with due dates, projects, categories and this month's progress. Call this first.",
    parameters: [],
    run(context) {
      const workspace = context.workspace
      const openTasks = sortedByDue(workspace.all("Todo").filter((task) => !task.isCompleted))
      return compact({
        now: momentText(workspace.timeZone, context.now),
        time_zone: workspace.timeZone,
        phone_last_synced: workspace.meta.lastSyncAt ? momentText(workspace.timeZone, time(workspace.meta.lastSyncAt)) : undefined,
        open_goals: newestFirst(workspace.all("Goal").filter((goal) => !goal.isCompleted)).map((goal) => goalJson(context, goal)),
        open_tasks: openTasks.slice(0, 100).map((task) => taskJson(context, task)),
        open_task_count: openTasks.length,
        projects: workspace.all("Project").map((project) => projectJson(context, project, false)),
        categories: workspace.all("Category").map((category) => category.name),
        note_count: workspace.all("Note").length,
        this_month: statsJson(statsFor(context, currentMonthKey(context))),
      })
    },
  },
  {
    name: "get_stats",
    title: "Get monthly stats",
    description: "How much the person got done in a month: tasks and goals created and completed, notes, focus time.",
    parameters: [text("month", "The month as YYYY-MM. Leave out for the current month.")],
    run(context, args) {
      const month = optionalText(args, "month") ?? currentMonthKey(context)
      if (!/^\d{4}-\d{2}$/.test(month)) throw new ToolError('"month" must look like 2026-12.')
      return statsJson(statsFor(context, month))
    },
  },
]

const goalTools: Tool[] = [
  {
    name: "list_goals",
    title: "List goals",
    description:
      "The person's goals, each with its target date, progress and steps. A goal's steps are tasks linked to it; the person sees them as a checklist with a progress bar when they open the goal.",
    parameters: [choice("status", "Which goals to return. Defaults to open.", statusOptions)],
    run(context, args) {
      const status = optionalChoice(args, "status", statusOptions) ?? "open"
      const goals = newestFirst(context.workspace.all("Goal")).filter(
        (goal) => status === "all" || goal.isCompleted === (status === "completed"),
      )
      return { goals: goals.map((goal) => goalJson(context, goal, true)) }
    },
  },
  {
    name: "create_goal",
    title: "Create goal",
    description:
      "Adds a goal, optionally with a target date and the steps to reach it. Each step becomes a task on the goal's checklist; give steps due dates so the plan has a timeline, and a repeat rule for routines.",
    parameters: [
      text("title", "The goal, in the person's words.", true),
      text("target_date", "The day to achieve it by, such as 2027-03-01."),
      stepList("steps", "The steps toward the goal, in the order they should be done."),
    ],
    changesData: true,
    run(context, args) {
      const title = requiredText(args, "title")
      const target = optionalDate(context, args, "target_date")
      const steps = stepInputs(context, args, "steps")
      const goal = compact({
        id: newItemId(),
        title,
        isCompleted: false,
        createdAt: storedDate(context.now),
        targetDate: target ? storedDate(startOfDay(context.workspace.timeZone, target.date)) : undefined,
      }) as unknown as Goal
      context.workspace.put("Goal", goal)
      addSteps(context, goal, steps)
      return goalJson(context, goal, true)
    },
  },
  {
    name: "add_goal_steps",
    title: "Add steps to a goal",
    description:
      "Adds steps to an existing goal's checklist. Each step is a task linked to the goal, with an optional due date and repeat rule.",
    parameters: [text("goal_id", "The goal's id.", true), stepList("steps", "The steps to add, in the order they should be done.")],
    changesData: true,
    run(context, args) {
      const id = requiredText(args, "goal_id")
      const goal = findOrThrow(context.workspace.find("Goal", id), "goal", id, "list_goals")
      const steps = stepInputs(context, args, "steps")
      if (steps.length === 0) throw new ToolError('"steps" needs at least one step.')
      addSteps(context, goal, steps)
      return goalJson(context, goal, true)
    },
  },
  {
    name: "update_goal",
    title: "Update goal",
    description: "Rewords a goal, changes its target date, or marks it achieved or open again. Change its steps with update_task.",
    parameters: [
      text("id", "The goal's id.", true),
      text("title", "New wording for the goal."),
      clearableText("target_date", "The new day to achieve it by, or null to remove it."),
      flag("completed", "true once the goal is achieved, false to reopen it."),
    ],
    changesData: true,
    run(context, args) {
      const goal = { ...findGoal(context, args) }
      const title = optionalText(args, "title")
      const target = optionalDate(context, args, "target_date")
      const completed = optionalFlag(args, "completed")
      if (title !== undefined) goal.title = title
      if (has(args, "target_date")) {
        if (target) goal.targetDate = storedDate(startOfDay(context.workspace.timeZone, target.date))
        else delete goal.targetDate
      }
      if (completed !== undefined && completed !== goal.isCompleted) {
        goal.isCompleted = completed
        if (completed) goal.completedAt = storedDate(context.now)
        else delete goal.completedAt
      }
      context.workspace.put("Goal", goal)
      return goalJson(context, goal, true)
    },
  },
  {
    name: "delete_goal",
    title: "Delete goal",
    description:
      "Deletes a goal for good. Only when the person asked. Its steps stay as ordinary tasks unless delete_steps is true.",
    parameters: [text("id", "The goal's id.", true), flag("delete_steps", "true to delete the goal's steps as well.")],
    changesData: true,
    destructive: true,
    run(context, args) {
      const goal = findGoal(context, args)
      const deleteSteps = optionalFlag(args, "delete_steps") ?? false
      for (const step of stepsOf(context, goal.id)) {
        if (deleteSteps) {
          context.workspace.remove("Todo", step.id)
        } else {
          const kept = { ...step }
          delete kept.goalID
          context.workspace.put("Todo", kept)
        }
      }
      context.workspace.remove("Goal", goal.id)
      return deleted(goal.id, goal.title)
    },
  },
]

const taskTools: Tool[] = [
  {
    name: "list_tasks",
    title: "List tasks",
    description: "The person's tasks, soonest due first. Tasks inside projects are listed by list_projects instead.",
    parameters: [
      choice("status", "Which tasks to return. Defaults to open.", statusOptions),
      text("due_before", `Only tasks due on or before this day or time. ${dateHelp}`),
      text("due_after", `Only tasks due on or after this day or time. ${dateHelp}`),
      text("category", "Only tasks in the category with this name."),
      text("query", "Only tasks whose title contains this text."),
      text("goal_id", "Only the steps of the goal with this id."),
      count("limit", "The most tasks to return. Defaults to 100."),
    ],
    run(context, args) {
      const zone = context.workspace.timeZone
      const status = optionalChoice(args, "status", statusOptions) ?? "open"
      const dueBefore = optionalDate(context, args, "due_before")
      const dueAfter = optionalDate(context, args, "due_after")
      const categoryName = optionalText(args, "category")
      const query = optionalText(args, "query")
      const limit = optionalCount(args, "limit", 100)

      let tasks = context.workspace.all("Todo")
      if (status !== "all") tasks = tasks.filter((task) => task.isCompleted === (status === "completed"))
      if (dueBefore) {
        // A day on its own includes everything due that day.
        const latest = dueBefore.hasTime ? dueBefore.date.getTime() : addDays(zone, dueBefore.date, 1).getTime() - 1000
        tasks = tasks.filter((task) => task.dueDate !== undefined && time(task.dueDate).getTime() <= latest)
      }
      if (dueAfter) {
        tasks = tasks.filter((task) => task.dueDate !== undefined && time(task.dueDate).getTime() >= dueAfter.date.getTime())
      }
      if (categoryName !== undefined) {
        const category = context.workspace.all("Category").find((candidate) => sameName(candidate.name, categoryName))
        if (!category) throw new ToolError(`There is no category named "${categoryName}". Use list_categories to see them.`)
        tasks = tasks.filter((task) => task.categoryID === category.id)
      }
      if (query !== undefined) tasks = tasks.filter((task) => contains(task.title, query))
      const goalId = optionalText(args, "goal_id")?.toUpperCase()
      if (goalId !== undefined) tasks = tasks.filter((task) => task.goalID === goalId)

      const sorted = sortedByDue(tasks)
      return { tasks: sorted.slice(0, limit).map((task) => taskJson(context, task)), total: sorted.length }
    },
  },
  {
    name: "create_task",
    title: "Create task",
    description:
      "Adds a task. It appears in Clouded on the person's iPhone, where a due time also sets a reminder. A repeat rule makes it a routine. A goal_id makes it a step on that goal's checklist.",
    parameters: [
      text("title", "What needs doing.", true),
      text("due", `When it's due. ${dateHelp}`),
      choice("repeat", "How often the task comes back after it's completed.", repeatOptions),
      text("category", "The name of a category to file it under. A new name creates the category."),
      text("goal_id", "The id of the goal this task is a step toward."),
    ],
    changesData: true,
    run(context, args) {
      const title = requiredText(args, "title")
      const due = optionalDate(context, args, "due")
      const recurrence = repeatRule(args)
      const categoryName = optionalText(args, "category")

      const goalId = optionalText(args, "goal_id")
      const goal = goalId === undefined ? undefined : findOrThrow(context.workspace.find("Goal", goalId), "goal", goalId, "list_goals")

      const task = newTask(context, title, due)
      if (recurrence) task.recurrence = recurrence
      if (goal) task.goalID = goal.id
      const category = categoryId(context, categoryName)
      if (category) task.categoryID = category
      context.workspace.put("Todo", task)
      return taskJson(context, task)
    },
  },
  {
    name: "update_task",
    title: "Update task",
    description:
      "Changes a task: its wording, due date, repeat rule or category, or whether it's done. Send only the fields that change. Completing a repeating task adds its next occurrence.",
    parameters: [
      text("id", "The task's id.", true),
      text("title", "New wording."),
      flag("completed", "true to check the task off, false to reopen it."),
      clearableText("due", `The new due date, or null to remove it. ${dateHelp}`),
      choice("repeat", 'The new repeat rule; "none" stops it repeating.', repeatOptions),
      clearableText("category", "The name of the category to move it to, or null for no category."),
      clearableText("goal_id", "The id of the goal to make it a step of, or null to take it off its goal."),
    ],
    changesData: true,
    run(context, args) {
      let task = { ...findTask(context, args) }
      // Everything is read before anything changes, so a bad field leaves the task untouched.
      const title = optionalText(args, "title")
      const completed = optionalFlag(args, "completed")
      const due = optionalDate(context, args, "due")
      const recurrence = repeatRule(args)
      const categoryName = optionalText(args, "category")
      const goalId = optionalText(args, "goal_id")
      const goal = goalId === undefined ? undefined : findOrThrow(context.workspace.find("Goal", goalId), "goal", goalId, "list_goals")

      if (title !== undefined) task.title = title
      if (has(args, "goal_id")) {
        if (goal) task.goalID = goal.id
        else delete task.goalID
      }
      if (has(args, "due")) applyDue(task, due, true)
      if (has(args, "repeat")) {
        if (recurrence) task.recurrence = recurrence
        else delete task.recurrence
      }
      if (has(args, "category")) {
        const category = categoryId(context, categoryName)
        if (category) task.categoryID = category
        else delete task.categoryID
      }
      context.workspace.put("Todo", task)
      if (completed !== undefined) task = setTaskCompleted(context, task, completed)
      return taskJson(context, task)
    },
  },
  {
    name: "delete_task",
    title: "Delete task",
    description: "Deletes a task for good. Prefer completing or rescheduling; delete only when the person asked.",
    parameters: [text("id", "The task's id.", true)],
    changesData: true,
    destructive: true,
    run(context, args) {
      const task = findTask(context, args)
      context.workspace.remove("Todo", task.id)
      return deleted(task.id, task.title)
    },
  },
]

const projectTools: Tool[] = [
  {
    name: "list_projects",
    title: "List projects",
    description: "The person's projects. Each project has its own ordered list of tasks.",
    parameters: [flag("include_tasks", "false to leave out each project's tasks. Defaults to true.")],
    run(context, args) {
      const includeTasks = optionalFlag(args, "include_tasks") ?? true
      const projects = [...context.workspace.all("Project")].sort((first, second) => first.createdAt.localeCompare(second.createdAt))
      return { projects: projects.map((project) => projectJson(context, project, includeTasks)) }
    },
  },
  {
    name: "create_project",
    title: "Create project",
    description: "Adds a project, optionally with its tasks. A good home for the steps of a plan toward a goal.",
    parameters: [text("name", "The project's name.", true), textList("tasks", "The project's tasks, in the order they should be done.")],
    changesData: true,
    run(context, args) {
      const project: Project = {
        id: newItemId(),
        name: requiredText(args, "name"),
        tasks: textItems(args, "tasks").map((title) => newTask(context, title)),
        createdAt: storedDate(context.now),
      }
      context.workspace.put("Project", project)
      return projectJson(context, project)
    },
  },
  {
    name: "update_project",
    title: "Rename project",
    description: "Renames a project.",
    parameters: [text("id", "The project's id.", true), text("name", "The new name.", true)],
    changesData: true,
    run(context, args) {
      const project = { ...findProject(context, args, "id"), name: requiredText(args, "name") }
      context.workspace.put("Project", project)
      return projectJson(context, project)
    },
  },
  {
    name: "delete_project",
    title: "Delete project",
    description: "Deletes a project and every task in it for good. Only when the person asked.",
    parameters: [text("id", "The project's id.", true)],
    changesData: true,
    destructive: true,
    run(context, args) {
      const project = findProject(context, args, "id")
      context.workspace.remove("Project", project.id)
      return deleted(project.id, project.name)
    },
  },
  {
    name: "add_project_task",
    title: "Add project task",
    description: "Adds a task to the top of a project's list.",
    parameters: [
      text("project_id", "The project's id.", true),
      text("title", "What needs doing.", true),
      text("due", "The day it's due, as 2026-12-10."),
    ],
    changesData: true,
    run(context, args) {
      const project = findProject(context, args, "project_id")
      const task = newTask(context, requiredText(args, "title"))
      applyDue(task, optionalDate(context, args, "due"), false)
      context.workspace.put("Project", { ...project, tasks: [task, ...project.tasks] })
      return projectTaskJson(context, task)
    },
  },
  {
    name: "update_project_task",
    title: "Update project task",
    description: "Changes a task inside a project: its wording, due day, or whether it's done. Send only the fields that change.",
    parameters: [
      text("project_id", "The project's id.", true),
      text("task_id", "The task's id.", true),
      text("title", "New wording."),
      flag("completed", "true to check the task off, false to reopen it."),
      clearableText("due", "The new due day as 2026-12-10, or null to remove it."),
    ],
    changesData: true,
    run(context, args) {
      const project = findProject(context, args, "project_id")
      const task = { ...findProjectTask(project, args) }
      const title = optionalText(args, "title")
      const completed = optionalFlag(args, "completed")
      const due = optionalDate(context, args, "due")

      if (title !== undefined) task.title = title
      if (has(args, "due")) applyDue(task, due, false)
      if (completed !== undefined && completed !== task.isCompleted) {
        task.isCompleted = completed
        if (completed) task.completedAt = storedDate(context.now)
        else delete task.completedAt
      }
      const tasks = project.tasks.map((candidate) => (candidate.id === task.id ? task : candidate))
      context.workspace.put("Project", { ...project, tasks })
      return projectTaskJson(context, task)
    },
  },
  {
    name: "delete_project_task",
    title: "Delete project task",
    description: "Deletes a task from a project for good. Only when the person asked.",
    parameters: [text("project_id", "The project's id.", true), text("task_id", "The task's id.", true)],
    changesData: true,
    destructive: true,
    run(context, args) {
      const project = findProject(context, args, "project_id")
      const task = findProjectTask(project, args)
      context.workspace.put("Project", { ...project, tasks: project.tasks.filter((candidate) => candidate.id !== task.id) })
      return deleted(task.id, task.title)
    },
  },
]

const noteTools: Tool[] = [
  {
    name: "list_notes",
    title: "List notes",
    description: "The person's notes, most recent first.",
    parameters: [text("query", "Only notes containing this text."), count("limit", "The most notes to return. Defaults to 50.")],
    run(context, args) {
      const query = optionalText(args, "query")
      const limit = optionalCount(args, "limit", 50)
      let notes = [...context.workspace.all("Note")].sort((first, second) => second.updatedAt.localeCompare(first.updatedAt))
      if (query !== undefined) notes = notes.filter((note) => contains(note.content, query))
      return { notes: notes.slice(0, limit).map((note) => noteJson(context, note)), total: notes.length }
    },
  },
  {
    name: "create_note",
    title: "Create note",
    description: "Adds a note. Use it for anything longer than a task: a strategy, a training plan, a summary.",
    parameters: [text("content", "The note's text.", true)],
    changesData: true,
    run(context, args) {
      const note: Note = { id: newItemId(), content: requiredText(args, "content"), updatedAt: storedDate(context.now) }
      context.workspace.put("Note", note)
      return noteJson(context, note)
    },
  },
  {
    name: "update_note",
    title: "Update note",
    description: "Replaces a note's text. Read the note first and keep what the person wrote unless asked to change it.",
    parameters: [text("id", "The note's id.", true), text("content", "The note's full new text.", true)],
    changesData: true,
    run(context, args) {
      const note: Note = { ...findNote(context, args), content: requiredText(args, "content"), updatedAt: storedDate(context.now) }
      context.workspace.put("Note", note)
      return noteJson(context, note)
    },
  },
  {
    name: "delete_note",
    title: "Delete note",
    description: "Deletes a note for good. Only when the person asked.",
    parameters: [text("id", "The note's id.", true)],
    changesData: true,
    destructive: true,
    run(context, args) {
      const note = findNote(context, args)
      context.workspace.remove("Note", note.id)
      return deleted(note.id, note.content.slice(0, 60))
    },
  },
]

const brainDumpTools: Tool[] = [
  {
    name: "list_brain_dumps",
    title: "List brain dumps",
    description: "The person's brain dumps: unsorted thoughts they spoke or typed, each split into separate items.",
    parameters: [count("limit", "The most brain dumps to return. Defaults to 20.")],
    run(context, args) {
      const limit = optionalCount(args, "limit", 20)
      const dumps = newestFirst(context.workspace.all("BrainDump"))
      return { brain_dumps: dumps.slice(0, limit).map((dump) => brainDumpJson(context, dump)), total: dumps.length }
    },
  },
  {
    name: "create_brain_dump",
    title: "Create brain dump",
    description: "Saves a block of unsorted thoughts. Clouded splits it into separate items.",
    parameters: [text("text", "The thoughts, as said or written.", true)],
    changesData: true,
    run(context, args) {
      const rawText = requiredText(args, "text")
      const dump: BrainDump = {
        id: newItemId(),
        title: brainDumpTitle(rawText),
        rawText,
        structuredItems: structureBrainDump(rawText),
        createdAt: storedDate(context.now),
      }
      context.workspace.put("BrainDump", dump)
      return brainDumpJson(context, dump)
    },
  },
  {
    name: "delete_brain_dump",
    title: "Delete brain dump",
    description: "Deletes a brain dump for good. Only when the person asked.",
    parameters: [text("id", "The brain dump's id.", true)],
    changesData: true,
    destructive: true,
    run(context, args) {
      const id = requiredText(args, "id")
      const dump = findOrThrow(context.workspace.find("BrainDump", id), "brain dump", id, "list_brain_dumps")
      context.workspace.remove("BrainDump", dump.id)
      return deleted(dump.id, dump.title)
    },
  },
]

const categoryTools: Tool[] = [
  {
    name: "list_categories",
    title: "List categories",
    description: "The categories tasks can be filed under.",
    parameters: [],
    run(context) {
      return { categories: context.workspace.all("Category").map(categoryJson) }
    },
  },
  {
    name: "create_category",
    title: "Create category",
    description: "Adds a task category. Returns the existing one when the name is already taken.",
    parameters: [text("name", "The category's name.", true), text("color", "A color as #RRGGBB. Leave out and Clouded picks one.")],
    changesData: true,
    run(context, args) {
      const name = requiredText(args, "name")
      const color = optionalText(args, "color")
      if (color !== undefined && !/^#[0-9a-fA-F]{6}$/.test(color)) throw new ToolError('"color" must look like #4FC3F7.')

      const existing = context.workspace.all("Category").find((category) => sameName(category.name, name))
      if (existing) return categoryJson(existing)
      const category: Category = { id: newItemId(), name, colorHex: color?.toUpperCase() ?? categoryColor(name) }
      context.workspace.put("Category", category)
      return categoryJson(category)
    },
  },
  {
    name: "delete_category",
    title: "Delete category",
    description: "Deletes a category. Its tasks are kept, without a category. Only when the person asked.",
    parameters: [text("id", "The category's id.", true)],
    changesData: true,
    destructive: true,
    run(context, args) {
      const id = requiredText(args, "id")
      const category = findOrThrow(context.workspace.find("Category", id), "category", id, "list_categories")
      for (const task of context.workspace.all("Todo")) {
        if (task.categoryID !== category.id) continue
        const moved = { ...task }
        delete moved.categoryID
        context.workspace.put("Todo", moved)
      }
      context.workspace.remove("Category", category.id)
      return deleted(category.id, category.name)
    },
  },
]

const calendarTools: Tool[] = [
  {
    name: "list_calendar_events",
    title: "List calendar events",
    description:
      "Timed events on the person's calendar over the next week, as of the last time their phone synced. Use it to fit plans around what's already scheduled.",
    parameters: [
      text("start", `The start of the range. Defaults to now. ${dateHelp}`),
      text("end", `The end of the range. Defaults to seven days after the start. ${dateHelp}`),
    ],
    run(context, args) {
      const zone = context.workspace.timeZone
      if (!context.extras.calendarAvailable) {
        throw new ToolError("Clouded doesn't have access to the calendar on the person's phone. They can allow it in Clouded.")
      }
      const startInput = optionalDate(context, args, "start")
      const endInput = optionalDate(context, args, "end")
      const start = startInput?.date ?? context.now
      // A day on its own runs to the end of that day.
      const end = endInput ? (endInput.hasTime ? endInput.date : addDays(zone, endInput.date, 1)) : addDays(zone, start, 7)
      if (end.getTime() <= start.getTime()) throw new ToolError('"end" must be after "start".')

      const events = context.extras.events
        .filter((event) => time(event.end).getTime() > start.getTime() && time(event.start).getTime() < end.getTime())
        .sort((first, second) => time(first.start).getTime() - time(second.start).getTime())
      const pending = context.extras.eventRequests.map((eventRequest) => eventRequestJson(context, eventRequest))
      return compact({
        events: events.map((event) => eventJson(context, event)),
        waiting_to_be_added: pending.length > 0 ? pending : undefined,
        as_of: context.workspace.meta.lastSyncAt ? momentText(zone, time(context.workspace.meta.lastSyncAt)) : undefined,
      })
    },
  },
  {
    name: "create_calendar_event",
    title: "Create calendar event",
    description:
      "Adds an event to the person's calendar. The phone adds it the next time Clouded syncs, so it can take a little while to appear. A start with a time makes a timed event; a start that is only a day makes an all-day event.",
    parameters: [
      text("title", "The event's title.", true),
      text("start", `When it starts. ${dateHelp}`, true),
      text("end", "When it ends. Defaults to one hour after the start. Ignored for all-day events."),
      text("location", "Where it is."),
    ],
    changesData: true,
    run(context, args) {
      const title = requiredText(args, "title")
      const start = optionalDate(context, args, "start")
      if (!start) throw new ToolError('"start" is required.')
      const endInput = optionalDate(context, args, "end")
      const location = optionalText(args, "location")

      const isAllDay = !start.hasTime
      const end = isAllDay ? start.date : (endInput?.date ?? new Date(start.date.getTime() + 60 * 60 * 1000))
      if (!isAllDay && end.getTime() <= start.date.getTime()) throw new ToolError('"end" must be after "start".')

      const eventRequest = compact({
        id: newItemId(),
        title,
        start: storedDate(start.date),
        end: storedDate(end),
        isAllDay,
        location,
        createdAt: storedDate(context.now),
      }) as unknown as EventRequest
      context.extras.eventRequests = [...context.extras.eventRequests, eventRequest]
      return { ...eventRequestJson(context, eventRequest), status: "Will be added to the calendar the next time Clouded syncs on the phone." }
    },
  },
]

function eventRequestJson(context: ToolContext, eventRequest: EventRequest): Json {
  const zone = context.workspace.timeZone
  const start = time(eventRequest.start)
  return compact({
    title: eventRequest.title,
    all_day: eventRequest.isAllDay,
    start: eventRequest.isAllDay ? dayText(zone, start) : momentText(zone, start),
    end: eventRequest.isAllDay ? undefined : momentText(zone, time(eventRequest.end)),
    location: eventRequest.location,
  })
}

export const tools: Tool[] = [
  ...overviewTools,
  ...goalTools,
  ...taskTools,
  ...projectTools,
  ...noteTools,
  ...brainDumpTools,
  ...categoryTools,
  ...calendarTools,
]

/** Sent to an agent when it connects, so it knows how Clouded is meant to be used. */
export const instructions = `Clouded is the person's own planner: goals (each with a checklist of steps), tasks, projects (each with its own task list), notes, brain dumps and their calendar. Everything you read here was written by them, and everything you add shows up in Clouded on their iPhone the next time the app syncs.

Start with get_overview to see what they are working toward and what is due.

Turning a goal into a plan: give the goal a target date and steps (create_goal takes both; add_goal_steps adds to a goal that already exists). Each step is a task on the goal's checklist, and the person sees the goal's progress bar fill as steps are checked off. Give steps due dates that lead up to the target date, and a repeat rule for routines such as daily practice. Use create_calendar_event for things that happen at a set time, such as a training session. Put longer reasoning in a note. Leave the goal itself open until the person has achieved it.

Keeping them on track: check list_tasks for overdue and upcoming work, mark tasks done with update_task when they tell you they finished something, and reschedule rather than delete.

Dates are 2026-12-10 for a day, or 2026-12-10T15:00 for a clock time in the person's time zone. Ids come from the list tools. Only delete something when the person asked you to.`
