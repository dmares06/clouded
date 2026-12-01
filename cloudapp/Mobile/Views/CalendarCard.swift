import SwiftUI

/// Today screen card: what's happening now and next on your calendar.
struct CalendarCard: View {
    @EnvironmentObject private var calendar: CalendarModel

    private let visibleCount = 3

    var body: some View {
        Card("Calendar", systemImage: "calendar") {
            switch calendar.status {
            case .fullAccess: eventList
            case .notDetermined: connectPrompt
            default: accessOffPrompt
            }
        }
    }

    @ViewBuilder
    private var eventList: some View {
        if calendar.events.isEmpty {
            Text("No events in the next 7 days.")
                .font(.subheadline)
                .foregroundStyle(CloudTheme.textSecondary)
        } else {
            // Re-render each minute so "in 12 min" and "Now" stay right.
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(calendar.events.prefix(visibleCount)) { event in
                        EventRow(event: event, now: context.date)
                    }
                }
            }
        }
    }

    private var connectPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("See your next meeting here and on your Lock Screen.")
                .font(.subheadline)
                .foregroundStyle(CloudTheme.textSecondary)
            Button {
                Task { await calendar.requestAccess() }
            } label: {
                Label("Connect Calendar", systemImage: "calendar.badge.plus")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var accessOffPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Calendar access is off. Turn on Full Access in Settings to see upcoming events.")
                .font(.subheadline)
                .foregroundStyle(CloudTheme.textSecondary)
            Button("Open Settings") { calendar.openSettings() }
                .font(.subheadline.weight(.semibold))
        }
    }
}

private struct EventRow: View {
    let event: UpcomingEvent
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(event.colorHex.map { Color(hex: $0) } ?? CloudTheme.accentBlue)
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(2)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(badge)
                .font(.caption.weight(.semibold))
                .foregroundStyle(event.isHappening(at: now) ? CloudTheme.textOnAccent : CloudTheme.accentBlue)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    event.isHappening(at: now) ? AnyShapeStyle(CloudTheme.gradient) : AnyShapeStyle(CloudTheme.accentBlue.opacity(0.12)),
                    in: Capsule()
                )
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        let day = Calendar.current.isDateInToday(event.start) ? "" : "\(event.start.shortDueLabel) · "
        let place = event.location.map { " · \($0)" } ?? ""
        return day + event.timeRange + place
    }

    private var badge: String {
        if event.isHappening(at: now) { return "Now" }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        if minutes < 1 { return "Starting" }
        if minutes < 60 { return "in \(minutes) min" }
        if Calendar.current.isDateInToday(event.start) {
            return event.start.formatted(date: .omitted, time: .shortened)
        }
        return event.start.formatted(.dateTime.weekday(.abbreviated))
    }
}
