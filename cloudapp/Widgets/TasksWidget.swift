import AppIntents
import SwiftUI
import WidgetKit

/// Your next tasks with tappable checkboxes.
struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.tasks, provider: ProgressProvider()) { entry in
            TasksWidgetView(snapshot: entry.snapshot)
                .containerBackground(for: .widget) { WidgetStyle.background }
                .widgetURL(AppDestination.tasks.url)
        }
        .configurationDisplayName("Up Next")
        .description("Check off your next tasks right from the Home Screen.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct TasksWidgetView: View {
    let snapshot: ProgressSnapshot
    @Environment(\.widgetFamily) private var family

    private var limit: Int { family == .systemLarge ? 8 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemLarge ? 10 : 7) {
            header
            if snapshot.openTasks.isEmpty {
                Spacer()
                Text("All clear ☁︎")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(snapshot.openTasks.prefix(limit)) { row in
                    taskRow(row)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(spacing: 8) {
            ZStack {
                WidgetRing(fraction: snapshot.todayFraction, lineWidth: 4)
            }
            .frame(width: 20, height: 20)
            Text("Up Next")
                .font(.headline)
                .foregroundStyle(CloudTheme.textPrimary)
            Spacer()
            Text("\(snapshot.completedToday) done today")
                .font(.caption.weight(.medium))
                .foregroundStyle(CloudTheme.textSecondary)
        }
    }

    private func taskRow(_ row: ProgressSnapshot.TaskRow) -> some View {
        HStack(spacing: 10) {
            Button(intent: ToggleTodoIntent(taskID: row.id)) {
                WidgetCheckbox()
            }
            .buttonStyle(.plain)
            if let hex = row.colorHex {
                Circle().fill(Color(hex: hex)).frame(width: 6, height: 6)
            }
            Text(row.title)
                .font(.subheadline)
                .foregroundStyle(CloudTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let due = row.dueDate {
                Text(dueLabel(due))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(row.isOverdue ? CloudTheme.dangerRed : CloudTheme.textSecondary)
            }
        }
    }

    private func dueLabel(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

#Preview(as: .systemMedium) {
    TasksWidget()
} timeline: {
    ProgressEntry(date: .now, snapshot: .placeholder)
}
