import SwiftUI
import WidgetKit

struct NextEventEntry: TimelineEntry {
    let date: Date
    /// Events that haven't ended at `date`, soonest first.
    let events: [UpcomingEvent]
    let hasAccess: Bool
}

/// Builds one entry for every moment an event starts or ends, so the widget flips to the next
/// event right on time instead of waiting for its next refresh. The app also reloads it whenever
/// the calendar changes while it's running.
struct NextEventProvider: TimelineProvider {
    private let maxEntries = 30
    private let refreshInterval: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> NextEventEntry {
        NextEventEntry(date: Date(), events: UpcomingEvent.placeholders, hasAccess: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (NextEventEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
        } else {
            let now = Date()
            let (events, hasAccess) = loadEvents(now: now)
            completion(NextEventEntry(date: now, events: events, hasAccess: hasAccess))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextEventEntry>) -> Void) {
        let now = Date()
        let (events, hasAccess) = loadEvents(now: now)
        let moments = [now] + CalendarReader.changeTimes(for: events, after: now).prefix(maxEntries - 1)
        let entries = moments.map { moment in
            NextEventEntry(date: moment, events: events.filter { $0.end > moment }, hasAccess: hasAccess)
        }
        // Reload periodically too, to pick up events added while Clouded wasn't running.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(refreshInterval))))
    }

    /// Reads the calendar directly; falls back to the list the app last saved.
    private func loadEvents(now: Date) -> ([UpcomingEvent], Bool) {
        if CalendarReader.hasAccess {
            return (CalendarReader.upcoming(from: now), true)
        }
        let cached = CalendarReader.loadCache(from: now)
        return (cached, !cached.isEmpty)
    }
}

/// Your next calendar event on the Lock Screen and Home Screen.
struct NextEventWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.nextEvent, provider: NextEventProvider()) { entry in
            NextEventWidgetView(entry: entry)
                .widgetURL(AppDestination.today.url)
        }
        .configurationDisplayName("Next Event")
        .description("What's on your calendar now and next. Updates the minute an event starts or ends.")
        .supportedFamilies([.accessoryRectangular, .accessoryInline, .accessoryCircular, .systemSmall, .systemMedium])
    }
}

struct NextEventWidgetView: View {
    let entry: NextEventEntry
    @Environment(\.widgetFamily) private var family

    private var next: UpcomingEvent? { entry.events.first }
    private var isNow: Bool { next?.isHappening(at: entry.date) ?? false }

    var body: some View {
        content.containerBackground(for: .widget) {
            if isAccessory { Color.clear } else { WidgetStyle.background }
        }
    }

    private var isAccessory: Bool {
        [.accessoryRectangular, .accessoryInline, .accessoryCircular].contains(family)
    }

    @ViewBuilder
    private var content: some View {
        if !entry.hasAccess {
            noAccess
        } else {
            switch family {
            case .accessoryRectangular: rectangular
            case .accessoryInline: inline
            case .accessoryCircular: circular
            case .systemMedium: medium
            default: small
            }
        }
    }

    // MARK: Lock Screen

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let next {
                Label(isNow ? "Now" : relativeStart(next), systemImage: "calendar")
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
                Text(next.title)
                    .font(.headline)
                    .lineLimit(1)
                Text(next.timeRange + (next.location.map { " · \($0)" } ?? ""))
                    .font(.caption)
                    .lineLimit(1)
            } else {
                Label("Calendar", systemImage: "calendar")
                    .font(.headline)
                    .widgetAccentable()
                Text("Nothing else this week").font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var inline: some View {
        if let next {
            Label("\(timeLabel(next)) \(next.title)", systemImage: "calendar")
        } else {
            Label("No upcoming events", systemImage: "calendar")
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "calendar").font(.caption2)
                if let next {
                    Text(isNow ? "Now" : next.start.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()))
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.7)
                        .widgetAccentable()
                } else {
                    Text("–").font(.headline)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            if let next {
                Spacer(minLength: 0)
                eventBlock(next, titleFont: .headline, lines: 3)
            } else {
                emptyMessage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if entry.events.isEmpty {
                emptyMessage
            } else {
                ForEach(entry.events.prefix(3)) { event in
                    HStack(spacing: 8) {
                        colorBar(event)
                        Text(event.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(CloudTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(timeLabel(event))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(event.isHappening(at: entry.date) ? WidgetStyle.accent : CloudTheme.textSecondary)
                    }
                    .frame(height: 22)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        Label(isNow ? "Now" : "Up next", systemImage: "calendar")
            .font(.caption.weight(.bold))
            .foregroundStyle(WidgetStyle.accent)
            .widgetAccentable()
    }

    private func eventBlock(_ event: UpcomingEvent, titleFont: Font, lines: Int) -> some View {
        HStack(alignment: .top, spacing: 8) {
            colorBar(event)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(titleFont)
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(lines)
                Text(dayPrefix(event) + event.timeRange)
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let location = event.location {
                    Text(location)
                        .font(.caption2)
                        .foregroundStyle(CloudTheme.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func colorBar(_ event: UpcomingEvent) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(event.colorHex.map { Color(hex: $0) } ?? WidgetStyle.accent)
            .frame(width: 4)
    }

    private var emptyMessage: some View {
        VStack {
            Spacer()
            Text("Nothing else this week ☁︎")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CloudTheme.textSecondary)
                .frame(maxWidth: .infinity)
            Spacer()
        }
    }

    @ViewBuilder
    private var noAccess: some View {
        if isAccessory {
            if family == .accessoryInline {
                Label("Open Clouded to connect", systemImage: "calendar")
            } else {
                VStack(alignment: .leading) {
                    Label("Calendar", systemImage: "calendar").font(.headline)
                    Text("Open Clouded to connect").font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                header
                Spacer()
                Text("Open Clouded and tap Connect Calendar.")
                    .font(.subheadline)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    // MARK: Labels

    /// "Now", "2:30 PM", or "Tue 9:00 AM" for later days.
    private func timeLabel(_ event: UpcomingEvent) -> String {
        if event.isHappening(at: entry.date) { return "Now" }
        let time = event.start.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDateInToday(event.start)
            ? time
            : "\(event.start.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }

    /// "Next · 2:30 PM" today, "Tomorrow" or a weekday later.
    private func relativeStart(_ event: UpcomingEvent) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(event.start) { return "Next · \(event.start.formatted(date: .omitted, time: .shortened))" }
        if calendar.isDateInTomorrow(event.start) { return "Tomorrow" }
        return event.start.formatted(.dateTime.weekday(.wide))
    }

    private func dayPrefix(_ event: UpcomingEvent) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(event.start) { return "" }
        if calendar.isDateInTomorrow(event.start) { return "Tomorrow · " }
        return "\(event.start.formatted(.dateTime.weekday(.abbreviated))) · "
    }
}

#Preview(as: .accessoryRectangular) {
    NextEventWidget()
} timeline: {
    NextEventEntry(date: .now, events: UpcomingEvent.placeholders, hasAccess: true)
    NextEventEntry(date: .now.addingTimeInterval(1_800), events: Array(UpcomingEvent.placeholders.dropFirst()), hasAccess: true)
}

#Preview(as: .systemMedium) {
    NextEventWidget()
} timeline: {
    NextEventEntry(date: .now, events: UpcomingEvent.placeholders, hasAccess: true)
}
