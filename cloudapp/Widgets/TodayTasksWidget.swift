import SwiftUI
import WidgetKit

/// Lock Screen widget listing what's due today. Tapping it opens the Tasks tab.
struct TodayTasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.todayTasks, provider: ProgressProvider()) { entry in
            TodayTasksWidgetView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { Color.clear }
                .widgetURL(AppDestination.tasks.url)
        }
        .configurationDisplayName("Due Today")
        .description("Tasks due today and overdue, right on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

/// Lock Screen widgets are drawn in the system's vibrant style, so these views avoid fixed colors.
struct TodayTasksWidgetView: View {
    let snapshot: ProgressSnapshot
    @Environment(\.widgetFamily) private var family

    private var due: [ProgressSnapshot.TaskRow] { snapshot.dueTodayTasks }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryInline: inline
        default: rectangular
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(headerText, systemImage: due.isEmpty ? "checkmark.circle" : "calendar")
                .font(.subheadline.weight(.semibold))
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(LockScreenCardMetrics.headerScale)

            if due.isEmpty {
                // Nothing dated for today: show what's next instead of an empty widget.
                ForEach(snapshot.openTasks.prefix(2)) { row in
                    taskLine(row.title, overdue: false)
                }
                if snapshot.openTasks.isEmpty {
                    Text("Nothing on your plate").font(.caption)
                }
            } else {
                ForEach(due.prefix(2)) { row in
                    taskLine(lineText(row), overdue: row.isOverdue)
                }
            }
        }
        .lockScreenCard()
    }

    private func taskLine(_ title: String, overdue: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: overdue ? "exclamationmark.circle.fill" : "circle")
                .font(.caption2)
                .accessibilityLabel("Overdue")
                .accessibilityHidden(!overdue)
            Text(title)
                .font(.caption)
                .lineLimit(1)
        }
    }

    /// Timed tasks lead with their time: "3:00 PM Call the bank".
    private func lineText(_ row: ProgressSnapshot.TaskRow) -> String {
        guard row.hasDueTime, let due = row.dueDate, Calendar.current.isDateInToday(due) else { return row.title }
        return "\(due.formatted(date: .omitted, time: .shortened)) \(row.title)"
    }

    private var headerText: String {
        if due.isEmpty { return "All clear today" }
        let extra = due.count > 2 ? " · +\(due.count - 2)" : ""
        return "\(due.count) due\(extra)"
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -2) {
                Text("\(due.count)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .widgetAccentable()
                Text("due")
                    .font(.caption2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var inline: some View {
        if let first = due.first {
            Text("\(due.count) due · \(first.title)")
        } else {
            Text("All clear today")
        }
    }
}

#Preview(as: .accessoryRectangular) {
    TodayTasksWidget()
} timeline: {
    ProgressEntry(date: .now, snapshot: .placeholder)
}

#Preview(as: .accessoryCircular) {
    TodayTasksWidget()
} timeline: {
    ProgressEntry(date: .now, snapshot: .placeholder)
}
