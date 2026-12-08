import Foundation

/// Reads and writes the dates agents send and receive.
///
/// A plain day is `2026-12-10`. A moment is ISO 8601: `2026-12-10T15:00:00-05:00`, or without an
/// offset (`2026-12-10T15:00`) to mean that clock time where the person is.
enum AgentDate {
    struct Parsed: Equatable {
        let date: Date
        /// `false` when only a day was given.
        let hasTime: Bool
    }

    static func parse(_ text: String, calendar: Calendar = .current) -> Parsed? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.count == 10 {
            guard let day = localFormatter("yyyy-MM-dd", calendar: calendar).date(from: trimmed) else { return nil }
            return Parsed(date: calendar.startOfDay(for: day), hasTime: false)
        }

        let isoOptions: [ISO8601DateFormatter.Options] = [.withInternetDateTime, [.withInternetDateTime, .withFractionalSeconds]]
        for options in isoOptions {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let date = formatter.date(from: trimmed) {
                return Parsed(date: date, hasTime: true)
            }
        }

        // No offset: a clock time in the person's own time zone. Each format only fits text of its own length.
        let localFormats: [(format: String, length: Int)] = [
            ("yyyy-MM-dd'T'HH:mm:ss", 19), ("yyyy-MM-dd'T'HH:mm", 16), ("yyyy-MM-dd HH:mm", 16),
        ]
        for (format, length) in localFormats where trimmed.count == length {
            if let date = localFormatter(format, calendar: calendar).date(from: trimmed) {
                return Parsed(date: date, hasTime: true)
            }
        }
        return nil
    }

    /// `2026-12-10`, the day `date` falls on for the person.
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        localFormatter("yyyy-MM-dd", calendar: calendar).string(from: date)
    }

    /// `2026-12-10T15:00:00-05:00`, written in the person's time zone.
    static func moment(_ date: Date, calendar: Calendar = .current) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = .withInternetDateTime
        formatter.timeZone = calendar.timeZone
        return formatter.string(from: date)
    }

    private static func localFormatter(_ format: String, calendar: Calendar) -> DateFormatter {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let formatter = DateFormatter()
        formatter.calendar = gregorian
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }
}
