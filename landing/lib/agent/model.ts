/**
 * The items Clouded keeps, in the exact JSON shape the app stores and syncs them in.
 * Dates are ISO 8601 strings in UTC without fractional seconds; ids are upper-case UUIDs.
 */
import { createHash, randomUUID } from "node:crypto"

import type { RepeatRule } from "./time"

export interface Todo {
  id: string
  title: string
  isCompleted: boolean
  createdAt: string
  categoryID?: string
  dueDate?: string
  calendarEventID?: string
  completedAt?: string
  hasDueTime: boolean
  recurrence?: RepeatRule
  focusMinutes: number
  /** The goal this task is a step toward. */
  goalID?: string
}

export interface Goal {
  id: string
  title: string
  isCompleted: boolean
  createdAt: string
  completedAt?: string
  /** The day the person wants to have achieved it by. */
  targetDate?: string
}

export interface Note {
  id: string
  content: string
  updatedAt: string
}

export interface Project {
  id: string
  name: string
  tasks: Todo[]
  createdAt: string
}

export interface BrainDump {
  id: string
  title: string
  rawText: string
  structuredItems: string[]
  createdAt: string
}

export interface Category {
  id: string
  name: string
  colorHex: string
}

export interface MonthlyStats {
  monthKey: string
  tasksCompleted: number
  tasksCreated: number
  notesCreated: number
  projectsCreated: number
  brainDumpsRecorded: number
  focusSessionsCompleted: number
  focusMinutes: number
  goalsCreated: number
  goalsCompleted: number
}

/** A calendar event on the person's phone, as of its last sync. */
export interface CalendarEvent {
  id: string
  title: string
  start: string
  end: string
  location?: string
}

/** An event an agent asked for. The phone adds it to the calendar the next time it syncs. */
export interface EventRequest {
  id: string
  title: string
  start: string
  end: string
  isAllDay: boolean
  location?: string
  createdAt: string
}

export interface Payloads {
  Todo: Todo
  Goal: Goal
  Note: Note
  Project: Project
  BrainDump: BrainDump
  Category: Category
}

export type Kind = keyof Payloads
export const kinds: Kind[] = ["Todo", "Goal", "Note", "Project", "BrainDump", "Category"]

export function isKind(value: unknown): value is Kind {
  return typeof value === "string" && (kinds as string[]).includes(value)
}

/** The name an item is stored under, the same one the app uses in iCloud. */
export function recordName(kind: Kind, id: string): string {
  return `${kind}_${id}`
}

/** A new id in the form the app writes: an upper-case UUID. */
export function newItemId(): string {
  return randomUUID().toUpperCase()
}

/**
 * A stable id computed from `name`: the same name always gives the same id. Byte for byte the
 * app's `UUID.derived(from:)`, so the phone and the server create the same next occurrence of a
 * repeating task instead of two copies.
 */
export function derivedId(name: string): string {
  const bytes = createHash("sha256").update(name, "utf8").digest().subarray(0, 16)
  bytes[6] = (bytes[6] & 0x0f) | 0x50
  bytes[8] = (bytes[8] & 0x3f) | 0x80
  const hex = Buffer.from(bytes).toString("hex").toUpperCase()
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`
}

// MARK: Brain dumps

/** A short title from the first few words, as the app generates it. */
export function brainDumpTitle(text: string): string {
  const words = text.trim().split(/\s+/).filter(Boolean)
  const title = words.slice(0, 5).join(" ") + (words.length > 5 ? "..." : "")
  return title || "Untitled"
}

/** Splits free text into separate items, as the app does. */
export function structureBrainDump(text: string): string[] {
  const splitter = /(?<=\.)\s+|(?<=!)\s+|\s+and then\s+|\s+also\s+|\s+plus\s+/i
  return text
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
    .flatMap((line) => line.split(splitter))
    .map(cleanBrainDumpItem)
    .filter(Boolean)
}

function cleanBrainDumpItem(text: string): string {
  let cleaned = text.trim()
  cleaned = cleaned.replace(/^[-•*\d+.]\s*/, "")
  cleaned = cleaned.replace(/^(?:and then|also|and|then|plus)\s+/i, "")
  if (cleaned.length > 0) cleaned = cleaned[0].toUpperCase() + cleaned.slice(1)
  if (cleaned.endsWith(".")) cleaned = cleaned.slice(0, -1)
  return cleaned
}

// MARK: Categories

const categoryColors = ["#4FC3F7", "#AB47BC", "#FFA726", "#66BB6A", "#EC407A", "#26C6DA", "#5C6BC0"]

/** The color the app would pick for a new category with this name. */
export function categoryColor(name: string): string {
  let seed = 0
  for (const character of name) seed += character.codePointAt(0) ?? 0
  return categoryColors[seed % categoryColors.length]
}
