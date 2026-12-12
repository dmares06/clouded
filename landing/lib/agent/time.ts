/**
 * Dates as the person sees them. The server runs in UTC, so every day boundary, clock time and
 * repeat rule is worked out in the time zone the person's phone reported.
 */

export type RepeatRule = "daily" | "weekdays" | "weekly" | "monthly" | "yearly"
export const repeatRules: RepeatRule[] = ["daily", "weekdays", "weekly", "monthly", "yearly"]

interface WallClock {
  year: number
  month: number
  day: number
  hour: number
  minute: number
  second: number
}

export function isValidTimeZone(timeZone: string): boolean {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone })
    return true
  } catch {
    return false
  }
}

const formatters = new Map<string, Intl.DateTimeFormat>()

function formatter(timeZone: string): Intl.DateTimeFormat {
  let found = formatters.get(timeZone)
  if (!found) {
    found = new Intl.DateTimeFormat("en-US", {
      timeZone,
      hourCycle: "h23",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
    })
    formatters.set(timeZone, found)
  }
  return found
}

/** The clock and calendar reading for `date` in `timeZone`. */
export function wallClock(timeZone: string, date: Date): WallClock {
  const parts: Record<string, number> = {}
  for (const part of formatter(timeZone).formatToParts(date)) {
    if (part.type !== "literal") parts[part.type] = Number(part.value)
  }
  return { year: parts.year, month: parts.month, day: parts.day, hour: parts.hour, minute: parts.minute, second: parts.second }
}

function asUtc(clock: WallClock): number {
  return Date.UTC(clock.year, clock.month - 1, clock.day, clock.hour, clock.minute, clock.second)
}

/** Minutes `timeZone` is ahead of UTC at `date`. */
export function offsetMinutes(timeZone: string, date: Date): number {
  const whole = Math.floor(date.getTime() / 1000) * 1000
  return Math.round((asUtc(wallClock(timeZone, new Date(whole))) - whole) / 60_000)
}

/** The moment a clock in `timeZone` shows the given reading. Out-of-range fields roll over, as in `Date.UTC`. */
export function fromWallClock(timeZone: string, clock: WallClock): Date {
  const target = asUtc(clock)
  let guess = target - offsetMinutes(timeZone, new Date(target)) * 60_000
  // The offset at the guess can differ from the one at the target around a clock change; settle once more.
  guess = target - offsetMinutes(timeZone, new Date(guess)) * 60_000
  return new Date(guess)
}

export function startOfDay(timeZone: string, date: Date): Date {
  const clock = wallClock(timeZone, date)
  return fromWallClock(timeZone, { ...clock, hour: 0, minute: 0, second: 0 })
}

/** The same clock time `days` later. */
export function addDays(timeZone: string, date: Date, days: number): Date {
  const clock = wallClock(timeZone, date)
  return fromWallClock(timeZone, { ...clock, day: clock.day + days })
}

function daysInMonth(year: number, month: number): number {
  return new Date(Date.UTC(year, month, 0)).getUTCDate()
}

/** The same day and time `months` later; the 31st becomes the last day of a shorter month. */
export function addMonths(timeZone: string, date: Date, months: number): Date {
  const clock = wallClock(timeZone, date)
  const index = clock.year * 12 + (clock.month - 1) + months
  const year = Math.floor(index / 12)
  const month = (index % 12) + 1
  return fromWallClock(timeZone, { ...clock, year, month, day: Math.min(clock.day, daysInMonth(year, month)) })
}

function isWeekend(timeZone: string, date: Date): boolean {
  const clock = wallClock(timeZone, date)
  const weekday = new Date(Date.UTC(clock.year, clock.month - 1, clock.day)).getUTCDay()
  return weekday === 0 || weekday === 6
}

function advanced(rule: RepeatRule, timeZone: string, date: Date, count: number): Date {
  switch (rule) {
    case "daily":
      return addDays(timeZone, date, count)
    case "weekdays": {
      let next = date
      for (let step = 0; step < count; step++) {
        do {
          next = addDays(timeZone, next, 1)
        } while (isWeekend(timeZone, next))
      }
      return next
    }
    case "weekly":
      return addDays(timeZone, date, 7 * count)
    case "monthly":
      return addMonths(timeZone, date, count)
    case "yearly":
      return addMonths(timeZone, date, 12 * count)
  }
}

/**
 * The next occurrence after `date` that falls on a later day than `now`, keeping the time of day.
 * Matches the app, so the phone and the server agree on when a repeating task comes back.
 */
export function nextRepeatDate(rule: RepeatRule, timeZone: string, date: Date, now: Date): Date {
  const today = startOfDay(timeZone, now).getTime()
  for (let count = 1; count <= 4000; count++) {
    const candidate = advanced(rule, timeZone, date, count)
    if (startOfDay(timeZone, candidate).getTime() > today) return candidate
  }
  return advanced(rule, timeZone, date, 1)
}

const pad = (value: number, width = 2) => String(value).padStart(width, "0")

/** `2026-12-10`: the day `date` falls on for the person. */
export function dayText(timeZone: string, date: Date): string {
  const clock = wallClock(timeZone, date)
  return `${pad(clock.year, 4)}-${pad(clock.month)}-${pad(clock.day)}`
}

/** `2026-12-10T15:00:00-05:00`: a moment written in the person's time zone. */
export function momentText(timeZone: string, date: Date): string {
  const clock = wallClock(timeZone, date)
  const offset = offsetMinutes(timeZone, date)
  const sign = offset < 0 ? "-" : "+"
  const zone = offset === 0 ? "Z" : `${sign}${pad(Math.floor(Math.abs(offset) / 60))}:${pad(Math.abs(offset) % 60)}`
  return `${dayText(timeZone, date)}T${pad(clock.hour)}:${pad(clock.minute)}:${pad(clock.second)}${zone}`
}

/** A date as the app stores it: ISO 8601 in UTC, without fractions of a second. */
export function storedDate(date: Date): string {
  return date.toISOString().replace(/\.\d{3}Z$/, "Z")
}

export interface ParsedDate {
  date: Date
  /** `false` when only a day was given. */
  hasTime: boolean
}

const dayOnly = /^(\d{4})-(\d{2})-(\d{2})$/
const localTime = /^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?$/
const withOffset = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})$/

/**
 * Reads a date an agent sent: `2026-12-10` for a day, `2026-12-10T15:00` for a clock time where
 * the person is, or a full ISO 8601 moment with an offset.
 */
export function parseAgentDate(text: string, timeZone: string): ParsedDate | null {
  const trimmed = text.trim()

  const day = dayOnly.exec(trimmed)
  if (day) {
    const clock = { year: Number(day[1]), month: Number(day[2]), day: Number(day[3]), hour: 0, minute: 0, second: 0 }
    const date = fromWallClock(timeZone, clock)
    // Reject days that don't exist, such as February 30th.
    return dayText(timeZone, date) === trimmed ? { date, hasTime: false } : null
  }

  const local = localTime.exec(trimmed)
  if (local) {
    const clock = {
      year: Number(local[1]),
      month: Number(local[2]),
      day: Number(local[3]),
      hour: Number(local[4]),
      minute: Number(local[5]),
      second: Number(local[6] ?? "0"),
    }
    if (clock.hour > 23 || clock.minute > 59 || clock.second > 59) return null
    const date = fromWallClock(timeZone, clock)
    return dayText(timeZone, date) === trimmed.slice(0, 10) ? { date, hasTime: true } : null
  }

  if (withOffset.test(trimmed)) {
    const date = new Date(trimmed)
    return Number.isNaN(date.getTime()) ? null : { date, hasTime: true }
  }
  return null
}
