import Foundation

/// A task pulled out of free text such as "call mom Friday at 3pm" or "water plants every day".
struct ParsedTask: Equatable {
    let title: String
    let dueDate: Date?
    let hasDueTime: Bool
    let recurrence: Recurrence?
}

/// Reads dates, times and repeat rules out of typed or dictated text, and suggests a category.
/// Deliberately conservative: a phrase is only treated as a date when it clearly is one.
enum SmartCapture {
    // MARK: - Parsing

    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedTask {
        let original = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var rest = original

        let (recurrence, repeatWeekday) = takeRecurrence(from: &rest)
        var day = takeDay(from: &rest, now: now, calendar: calendar)
        let time = takeTime(from: &rest)

        if day == nil, let repeatWeekday {
            day = next(weekday: repeatWeekday, after: now, calendar: calendar)
        }
        if day == nil, let time {
            // A bare time means today, or tomorrow once that time has passed.
            let today = calendar.startOfDay(for: now)
            let candidate = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: today) ?? today
            day = candidate > now ? today : calendar.date(byAdding: .day, value: 1, to: today)
        }
        if day == nil, let recurrence {
            day = firstDay(for: recurrence, now: now, calendar: calendar)
        }

        var dueDate = day
        if let day, let time {
            dueDate = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) ?? day
        }

        let cleaned = tidy(rest)
        return ParsedTask(
            title: cleaned.isEmpty ? original : cleaned,
            dueDate: dueDate,
            hasDueTime: dueDate != nil && time != nil,
            recurrence: recurrence
        )
    }

    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let weekdayPattern = weekdays.joined(separator: "|")
    private static let shortWeekdays: [String: Int] = [
        "sun": 1, "mon": 2, "tue": 3, "tues": 3, "wed": 4, "thu": 5, "thur": 5, "thurs": 5, "fri": 6, "sat": 7,
    ]
    private static let months = [
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
        "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12,
    ]

    /// Not followed by a possessive: "Monday's meeting" is about Monday, not due on it.
    private static let notPossessive = #"(?!['’])"#

    private static func takeRecurrence(from text: inout String) -> (Recurrence?, weekday: Int?) {
        let weekday = take(#"\bevery (\#(weekdayPattern))s?\b\#(notPossessive)"#, from: &text) { groups in
            groups[0].flatMap { weekdays.firstIndex(of: $0.lowercased()) }.map { $0 + 1 }
        }
        if let weekday { return (.weekly, weekday) }

        // "every day" must be two words ("everyday essentials" is an adjective), and the
        // one-word forms only count at the end ("pay rent monthly", not "monthly report").
        let rules: [(String, Recurrence)] = [
            (#"\b(?:every weekday|on weekdays)\b"#, .weekdays),
            (#"\b(?:every day|each day)\b|\bdaily\s*$"#, .daily),
            (#"\b(?:every week|each week)\b|\bweekly\s*$"#, .weekly),
            (#"\b(?:every month|each month)\b|\bmonthly\s*$"#, .monthly),
            (#"\b(?:every year|each year)\b|\b(?:yearly|annually)\s*$"#, .yearly),
        ]
        for (pattern, recurrence) in rules where take(pattern, from: &text, { _ in true }) != nil {
            return (recurrence, nil)
        }
        return (nil, nil)
    }

    /// Start of the day the text names, if any.
    private static func takeDay(from text: inout String, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        let lead = #"(?:(?:on|by|due|before) )?"#
        let monthNames = #"jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?"#

        let relative = take(#"\b\#(lead)(today|tonight|tomorrow|tmrw)\b\#(notPossessive)"#, from: &text) { groups -> Date? in
            guard let word = groups[0]?.lowercased() else { return nil }
            return ["today", "tonight"].contains(word) ? today : calendar.date(byAdding: .day, value: 1, to: today)
        }
        if let relative { return relative }

        let named = take(#"\b(?:(?:on|by|due|before|this|next) )?(\#(weekdayPattern))\b\#(notPossessive)"#, from: &text) { groups in
            groups[0]
                .flatMap { weekdays.firstIndex(of: $0.lowercased()) }
                .flatMap { next(weekday: $0 + 1, after: now, calendar: calendar) }
        }
        if let named { return named }

        // Short names double as ordinary words ("sun", "sat", "wed"), so they need a lead-in.
        let short = take(#"\b(?:on|by|due|before|this|next) (mon|tues?|wed|thu(?:rs?)?|fri|sat|sun)\b\#(notPossessive)"#, from: &text) { groups in
            groups[0]
                .flatMap { shortWeekdays[$0.lowercased()] }
                .flatMap { next(weekday: $0, after: now, calendar: calendar) }
        }
        if let short { return short }

        let nextWeek = take(#"\bnext week\b\#(notPossessive)"#, from: &text) { _ in
            calendar.date(byAdding: .day, value: 7, to: today)
        }
        if let nextWeek { return nextWeek }

        let offset = take(#"\bin (\d{1,2}) (day|week)s?\b"#, from: &text) { groups -> Date? in
            guard let count = groups[0].flatMap({ Int($0) }), let unit = groups[1] else { return nil }
            return calendar.date(byAdding: .day, value: unit.lowercased() == "week" ? count * 7 : count, to: today)
        }
        if let offset { return offset }

        // An impossible date ("Feb 30") is left in the title rather than silently dropped.
        return take(#"\b\#(lead)(\#(monthNames))\.? (\d{1,2})(?:st|nd|rd|th)?\b"#, from: &text) { groups -> Date? in
            guard let name = groups[0], let month = months[String(name.lowercased().prefix(3))],
                  let day = groups[1].flatMap({ Int($0) }) else { return nil }
            return upcoming(month: month, day: day, from: today, calendar: calendar)
        }
    }

    private static func takeTime(from text: inout String) -> (hour: Int, minute: Int)? {
        if take(#"\b(?:(?:at|by) )?noon\b"#, from: &text, { _ in true }) != nil { return (12, 0) }

        // "3pm", "at 3:30 pm", "@ 9 a.m."
        let meridiem = take(#"(?:\b(?:at|by) |@ ?|\b)(\d{1,2})(?::(\d{2}))? ?(a\.?m\.?|p\.?m\.?)(?![a-z])"#, from: &text) { groups -> (hour: Int, minute: Int)? in
            guard let hour = groups[0].flatMap({ Int($0) }), (1...12).contains(hour) else { return nil }
            let minute = groups[1].flatMap { Int($0) } ?? 0
            guard (0...59).contains(minute) else { return nil }
            let isPM = groups[2]?.lowercased().hasPrefix("p") ?? false
            return (hour % 12 + (isPM ? 12 : 0), minute)
        }
        if let meridiem { return meridiem }

        // "at 15:00", "by 9:15". A bare "3:16" could be a verse, a ratio or a score, so it needs a lead-in.
        let clock = take(#"(?:\b(?:at|by) |@ ?)(\d{1,2}):(\d{2})\b"#, from: &text) { groups -> (hour: Int, minute: Int)? in
            guard let hour = groups[0].flatMap({ Int($0) }), let minute = groups[1].flatMap({ Int($0) }),
                  (0...23).contains(hour), (0...59).contains(minute) else { return nil }
            return (hour, minute)
        }
        if let clock { return clock }

        // "at 3": assume the afternoon for 1–7, the morning otherwise.
        return take(#"(?:\bat |@ ?)(\d{1,2})\b(?! ?(?:%|percent|[a-z]))"#, from: &text) { groups -> (hour: Int, minute: Int)? in
            guard let hour = groups[0].flatMap({ Int($0) }), (1...12).contains(hour) else { return nil }
            return ((1...7).contains(hour) ? hour + 12 : hour, 0)
        }
    }

    private static func firstDay(for recurrence: Recurrence, now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        guard recurrence == .weekdays, calendar.isDateInWeekend(today) else { return today }
        return recurrence.nextDate(after: today, now: now, calendar: calendar)
    }

    /// The next date with this weekday (1 = Sunday) strictly after today.
    private static func next(weekday: Int, after now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        let current = calendar.component(.weekday, from: today)
        let ahead = (weekday - current + 7) % 7
        return calendar.date(byAdding: .day, value: ahead == 0 ? 7 : ahead, to: today)
    }

    private static func upcoming(month: Int, day: Int, from today: Date, calendar: Calendar) -> Date? {
        let year = calendar.component(.year, from: today)
        for candidateYear in [year, year + 1] {
            let components = DateComponents(year: candidateYear, month: month, day: day)
            if let date = calendar.date(from: components),
               calendar.component(.month, from: date) == month, date >= today {
                return date
            }
        }
        return nil
    }

    /// Finds the first match of `pattern` and hands its capture groups to `value`. The match is only
    /// removed from `text` when `value` accepts it, so a look-alike that isn't a real date stays put.
    private static func take<T>(_ pattern: String, from text: inout String, _ value: ([String?]) -> T?) -> T? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let whole = Range(match.range, in: text) else { return nil }
        let groups: [String?] = (1..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
        guard let result = value(groups) else { return nil }
        text.replaceSubrange(whole, with: " ")
        return result
    }

    private static func tidy(_ text: String) -> String {
        var cleaned = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let danglers = #"(?:^[\s,;:\-–]+)|(?:[\s,;:\-–]+$)|(?:\s+(?:on|at|by|due|before|@)$)"#
        var previous: String
        repeat {
            previous = cleaned
            cleaned = cleaned.replacingOccurrences(of: danglers, with: "", options: [.regularExpression, .caseInsensitive])
        } while cleaned != previous
        return cleaned
    }

    // MARK: - Category suggestion

    /// Words that hint at one of the built-in categories, keyed by lowercased category name.
    private static let hints: [String: Set<String>] = [
        "health": ["doctor", "dentist", "gym", "workout", "run", "medicine", "pharmacy", "appointment", "checkup", "therapy", "vitamins"],
        "errands": ["buy", "pick", "pickup", "groceries", "grocery", "store", "return", "drop", "mail", "post", "bank", "laundry"],
        "work": ["meeting", "client", "email", "report", "deck", "review", "deploy", "standup", "presentation", "interview"],
        "business": ["invoice", "proposal", "contract", "taxes", "payroll", "client", "quote", "budget"],
        "kids school": ["school", "homework", "teacher", "pta", "recital", "practice", "permission", "lunchbox"],
        "social": ["dinner", "party", "birthday", "call", "text", "brunch", "wedding", "gift", "visit"],
        "urgent": ["urgent", "asap", "immediately", "overdue"],
    ]

    private static let stopWords: Set<String> = [
        "the", "and", "for", "with", "from", "this", "that", "about", "into", "have", "need", "get", "make", "your", "our",
    ]

    /// Picks the category whose name, hint words or past tasks best match `title`, or `nil` when nothing fits.
    static func suggestCategory(for title: String, categories: [TaskCategory], todos: [TodoItem]) -> UUID? {
        let words = tokens(in: title)
        guard !words.isEmpty else { return nil }

        let scored = categories.map { category -> (TaskCategory, Int) in
            let name = category.name.lowercased()
            let nameWords = tokens(in: name)
            let nameHit = !nameWords.isEmpty && nameWords.isSubset(of: words) ? 4 : 0
            let hintHit = words.intersection(hints[name] ?? []).count * 2
            let history = todos.lazy
                .filter { $0.categoryID == category.id }
                .reduce(into: Set<String>()) { $0.formUnion(tokens(in: $1.title)) }
            return (category, nameHit + hintHit + words.intersection(history).count)
        }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= minimumScore else { return nil }
        // A tie means the title doesn't point clearly at one category.
        return scored.filter { $0.1 == best.1 }.count == 1 ? best.0.id : nil
    }

    private static let minimumScore = 2

    private static func tokens(in text: String) -> Set<String> {
        let words = text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        return Set(words.filter { $0.count > 2 && !stopWords.contains($0) })
    }
}
