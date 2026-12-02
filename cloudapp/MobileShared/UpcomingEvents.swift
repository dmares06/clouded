import CoreGraphics
import EventKit
import Foundation
import os

/// A calendar event as the Today screen and widgets show it.
struct UpcomingEvent: Identifiable, Equatable, Codable {
    /// Unique per occurrence: repeating events share an event identifier, so the start time is part of it.
    let id: String
    let title: String
    let start: Date
    let end: Date
    let location: String?
    let colorHex: String?

    func isHappening(at date: Date) -> Bool { start <= date && date < end }

    /// "2:30 – 3:15 PM"
    var timeRange: String {
        (start..<end).formatted(.interval.hour().minute())
    }
}

/// Reads upcoming events from the calendars on this iPhone (iCloud, Google, Exchange, …).
/// The widget extension shares the app's calendar permission, so both sides use this.
enum CalendarReader {
    private static let logger = Logger(subsystem: "com.kimberlymares.Cloud", category: "Calendar")
    private static let cacheFileName = "upcoming-events.json"

    static var authorizationStatus: EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
    }

    static var hasAccess: Bool { authorizationStatus == .fullAccess }

    /// Timed events that haven't ended yet and start within `days`, soonest first.
    /// All-day events are left out: they're usually holidays, birthdays or the due-date
    /// placeholders the Mac app creates for tasks, which already appear as tasks.
    static func upcoming(
        from now: Date = Date(),
        days: Int = 7,
        limit: Int = 20,
        store: EKEventStore = EKEventStore()
    ) -> [UpcomingEvent] {
        guard hasAccess else { return [] }
        let windowEnd = Calendar.current.date(byAdding: .day, value: days, to: now) ?? now
        // Start the search a day back so events already in progress are included.
        let searchStart = now.addingTimeInterval(-86_400)
        let predicate = store.predicateForEvents(withStart: searchStart, end: windowEnd, calendars: nil)

        return store.events(matching: predicate)
            .filter { isShown($0) && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(limit)
            .map(UpcomingEvent.init(event:))
    }

    /// Timed events that overlap one day, earliest first. Past ones are included.
    static func events(
        on day: Date,
        calendar: Calendar = .current,
        store: EKEventStore = EKEventStore()
    ) -> [UpcomingEvent] {
        guard hasAccess else { return [] }
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        let predicate = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)

        return store.events(matching: predicate)
            .filter(isShown)
            .sorted { $0.startDate < $1.startDate }
            .map(UpcomingEvent.init(event:))
    }

    /// Times at which the "next event" changes: every start and end after `now`, in order.
    static func changeTimes(for events: [UpcomingEvent], after now: Date) -> [Date] {
        let times = events.flatMap { [$0.start, $0.end] }.filter { $0 > now }
        return Array(Set(times)).sorted()
    }

    // MARK: Cache

    /// Saves events where the widget can read them if it can't reach the calendar itself.
    static func saveCache(_ events: [UpcomingEvent]) {
        do {
            let data = try JSONEncoder().encode(events)
            try data.write(to: cacheURL, options: .atomic)
        } catch {
            logger.error("Couldn't save upcoming events: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func loadCache(from now: Date = Date()) -> [UpcomingEvent] {
        guard let data = try? Data(contentsOf: cacheURL) else { return [] }
        do {
            return try JSONDecoder().decode([UpcomingEvent].self, from: data).filter { $0.end > now }
        } catch {
            logger.error("Couldn't read cached events: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    private static var cacheURL: URL {
        StorageLocation.dataDirectory().appendingPathComponent(cacheFileName)
    }

    private static func isShown(_ event: EKEvent) -> Bool {
        !event.isAllDay && event.status != .canceled && !isDeclined(event)
    }

    private static func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.first(where: \.isCurrentUser)?.participantStatus == .declined
    }
}

private extension UpcomingEvent {
    init(event: EKEvent) {
        let identifier = event.eventIdentifier ?? event.calendarItemIdentifier
        self.init(
            id: "\(identifier)@\(Int(event.startDate.timeIntervalSince1970))",
            title: event.title?.isEmpty == false ? event.title : "Untitled event",
            start: event.startDate,
            end: event.endDate,
            location: event.location?.isEmpty == false ? event.location : nil,
            colorHex: Self.hex(event.calendar?.cgColor)
        )
    }

    static func hex(_ color: CGColor?) -> String? {
        guard let color,
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = color.converted(to: sRGB, intent: .defaultIntent, options: nil),
              let parts = converted.components, parts.count >= 3 else { return nil }
        let channel = { (value: CGFloat) in Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channel(parts[0]), channel(parts[1]), channel(parts[2]))
    }
}

extension UpcomingEvent {
    /// Sample events for widget previews and the widget gallery.
    static var placeholders: [UpcomingEvent] {
        let now = Date()
        return [
            UpcomingEvent(id: "a", title: "Design review", start: now.addingTimeInterval(-600),
                          end: now.addingTimeInterval(1_800), location: "Zoom", colorHex: "#5C6BC0"),
            UpcomingEvent(id: "b", title: "Lunch with Sam", start: now.addingTimeInterval(5_400),
                          end: now.addingTimeInterval(9_000), location: nil, colorHex: "#66BB6A"),
            UpcomingEvent(id: "c", title: "Gym", start: now.addingTimeInterval(18_000),
                          end: now.addingTimeInterval(21_600), location: nil, colorHex: "#EC407A"),
        ]
    }
}
