import AppIntents
import SwiftUI
import WidgetKit

/// What the Up Next widget shows besides your tasks. Long-press the widget and choose Edit Widget.
struct TasksWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Up Next"
    static let description = IntentDescription("Choose what Up Next shows.")

    @Parameter(title: "Show Focus Timer", default: true)
    var showsFocusTimer: Bool

    init() {}
}

struct TasksEntry: TimelineEntry {
    let date: Date
    let snapshot: ProgressSnapshot
    /// The focus timer while it's running or paused and the widget is set to show it.
    let focus: FocusTimerState?
}

/// Like `ProgressProvider`, plus, while a focus session runs, an entry each minute so the ring
/// drains and one the moment the session ends so today's progress ring comes back on time.
/// The app reloads this widget whenever the timer changes.
struct TasksProvider: AppIntentTimelineProvider {
    private let maxTimerEntries = 120

    func placeholder(in context: Context) -> TasksEntry {
        TasksEntry(date: Date(), snapshot: .placeholder, focus: nil)
    }

    func snapshot(for configuration: TasksWidgetIntent, in context: Context) async -> TasksEntry {
        context.isPreview ? placeholder(in: context) : entries(for: configuration).first ?? placeholder(in: context)
    }

    func timeline(for configuration: TasksWidgetIntent, in context: Context) async -> Timeline<TasksEntry> {
        let entries = entries(for: configuration)
        let now = entries.first?.date ?? Date()
        let calendar = Calendar.current
        let halfHour = now.addingTimeInterval(30 * 60)
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? halfHour
        return Timeline(entries: entries, policy: .after(min(halfHour, midnight.addingTimeInterval(60))))
    }

    private func entries(for configuration: TasksWidgetIntent) -> [TasksEntry] {
        let now = Date()
        let snapshot = ProgressSnapshot(store: DataStore(seedDefaultCategories: false), includeGoalSteps: false)
        let timer = FocusTimerState.load(from: StorageLocation.sharedDefaults)
        guard configuration.showsFocusTimer, timer.isActive(at: now) else {
            return [TasksEntry(date: now, snapshot: snapshot, focus: nil)]
        }
        var entries = [TasksEntry(date: now, snapshot: snapshot, focus: timer)]
        if timer.phase == .running, let end = timer.endDate {
            // Each mark is just past a minute boundary (59, 119, … seconds left), where the minute shown changes.
            let minuteMarks = stride(from: end.addingTimeInterval(-59), to: now, by: -60).reversed()
            entries += minuteMarks.prefix(maxTimerEntries).map { TasksEntry(date: $0, snapshot: snapshot, focus: timer) }
            entries.append(TasksEntry(date: end, snapshot: snapshot, focus: nil))
        }
        return entries
    }
}

/// Your next tasks with tappable checkboxes, and the focus timer while one is running.
struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.tasks, intent: TasksWidgetIntent.self, provider: TasksProvider()) { entry in
            TasksWidgetView(snapshot: entry.snapshot, focus: entry.focus, date: entry.date)
                .cloudWidgetBackground()
                .widgetURL(AppDestination.tasks.url)
        }
        .configurationDisplayName("Up Next")
        .description("Check off your next tasks right from the Home Screen, with a countdown while a focus timer runs.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct TasksWidgetView: View {
    let snapshot: ProgressSnapshot
    var focus: FocusTimerState?
    var date = Date()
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
            if let focus {
                Link(destination: AppDestination.focus.url) {
                    FocusCountdownRing(state: focus, date: date)
                        .frame(width: 26, height: 26)
                }
            } else {
                WidgetRing(fraction: snapshot.todayFraction, lineWidth: 4)
                    .frame(width: 20, height: 20)
            }
            Text("Up Next")
                .font(.headline)
                .foregroundStyle(CloudTheme.textPrimary)
            Spacer()
            if let focus {
                Link(destination: AppDestination.focus.url) {
                    FocusCountdownLabel(state: focus, date: date)
                }
            } else {
                Text("\(snapshot.completedToday) done today")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CloudTheme.textSecondary)
            }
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
            if let label = row.dueLabel {
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(row.isOverdue ? WidgetStyle.danger : CloudTheme.textSecondary)
            }
        }
    }

}

/// The header ring while a focus session runs: it empties as the session goes, with the minutes
/// left in the middle. The timeline redraws it every minute.
private struct FocusCountdownRing: View {
    let state: FocusTimerState
    let date: Date

    var body: some View {
        let minutes = state.minutesRemaining(at: date)
        ZStack {
            WidgetRing(fraction: state.fractionRemaining(at: date), lineWidth: 3.5)
            Text(minutes > 0 ? "\(minutes)" : "<1")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .foregroundStyle(WidgetStyle.accent)
                .widgetAccentable()
                .padding(4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(state.displayTitle) timer, \(minutes > 0 ? "\(minutes) minutes" : "under a minute") left\(state.phase == .paused ? ", paused" : "")")
    }
}

/// "⏱ 18:42" counting down live, or "Paused 12:00".
private struct FocusCountdownLabel: View {
    let state: FocusTimerState
    let date: Date

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: state.isBreak ? "cup.and.saucer.fill" : "timer")
                .font(.caption2.weight(.semibold))
            if state.phase == .running, let end = state.endDate {
                // A timer text sizes itself for its longest value, so give it a fixed width.
                Text(timerInterval: min(date, end)...end, countsDown: true)
                    .multilineTextAlignment(.trailing)
                    .frame(width: end.timeIntervalSince(date) >= 3_600 ? 58 : 42, alignment: .trailing)
            } else {
                Text("Paused \(Duration.seconds(state.remaining(at: date)), format: .time(pattern: .minuteSecond))")
            }
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(WidgetStyle.accent)
        .widgetAccentable()
        .lineLimit(1)
    }
}

#Preview(as: .systemMedium) {
    TasksWidget()
} timeline: {
    TasksEntry(date: .now, snapshot: .placeholder, focus: nil)
    TasksEntry(date: .now, snapshot: .placeholder, focus: FocusTimerState(
        phase: .running, isBreak: false, endDate: .now.addingTimeInterval(18 * 60 + 42),
        pausedRemaining: nil, sessionSeconds: 25 * 60, title: "Write report"))
}
