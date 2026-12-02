import SwiftUI

/// Today in one list: overdue and due-today tasks, then calendar events, timed tasks and the
/// free time between them. A free slot can take a task, which gives it that due time, and
/// "Add event" puts a new event on the calendar.
struct TodayPlanCard: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var calendar: CalendarModel
    @EnvironmentObject private var reminders: TaskReminders
    @State private var isAddingEvent = false
    /// A short confirmation shown for a few seconds after an event is added.
    @State private var addedSummary: String?

    /// How many tasks a free slot offers to schedule.
    private let slotMenuLimit = 8
    private let confirmationSeconds: UInt64 = 5

    var body: some View {
        // Re-evaluated each minute so "Now", overdue marks and free slots stay current.
        TimelineView(.everyMinute) { context in
            let snapshot = ProgressSnapshot(store: store, now: context.date)
            let timeline = TodayTimeline(
                events: calendar.events,
                tasks: snapshot.openTasks,
                now: context.date,
                showFreeSlots: calendar.hasAccess
            )
            Card("Today's plan", systemImage: "calendar.day.timeline.left") {
                if timeline.isEmpty {
                    Text("Nothing scheduled for the rest of today.")
                        .font(.subheadline)
                        .foregroundStyle(CloudTheme.textSecondary)
                }
                ForEach(timeline.anytime) { taskRow($0) }
                ForEach(timeline.items) { item in
                    switch item {
                    case .event(let event): EventRow(event: event, now: context.date)
                    case .task(let task): taskRow(task)
                    case .freeSlot(let start, let end): freeSlotRow(start: start, end: end, tasks: schedulable(in: snapshot))
                    }
                }
                footer(now: context.date)
            }
        }
        .sheet(isPresented: $isAddingEvent) {
            EventEditor { added in
                withAnimation { addedSummary = added.summary() }
            }
        }
        .task(id: addedSummary) {
            guard addedSummary != nil else { return }
            try? await Task.sleep(nanoseconds: confirmationSeconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation { addedSummary = nil }
        }
    }

    // MARK: Rows

    private func taskRow(_ row: ProgressSnapshot.TaskRow) -> some View {
        HStack(spacing: 12) {
            CheckCircle(isOn: false) {
                guard let todo = store.todos.first(where: { $0.id == row.id }) else { return }
                withAnimation(CloudTheme.springAnimation) { store.toggleTodo(todo) }
            }
            if let hex = row.colorHex {
                Circle().fill(Color(hex: hex)).frame(width: 8, height: 8)
            }
            Text(row.title)
                .foregroundStyle(CloudTheme.textPrimary)
                .lineLimit(2)
            if row.repeats {
                Image(systemName: "repeat")
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
                    .accessibilityLabel("Repeats")
            }
            Spacer(minLength: 4)
            if let label = row.dueLabel, row.hasDueTime || row.isOverdue {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(row.isOverdue ? CloudTheme.dangerRed : CloudTheme.textSecondary)
            }
        }
    }

    private func freeSlotRow(start: Date, end: Date, tasks: [ProgressSnapshot.TaskRow]) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "circle.dotted")
                .font(.title3)
                .foregroundStyle(CloudTheme.borderBlue)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Free")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(CloudTheme.textSecondary)
                Text((start..<end).formatted(.interval.hour().minute()))
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            Spacer(minLength: 4)
            if !tasks.isEmpty {
                Menu {
                    Section("Do at \(start.formatted(date: .omitted, time: .shortened))") {
                        ForEach(tasks) { task in
                            Button(task.title) { schedule(task, at: start) }
                        }
                    }
                } label: {
                    Label("Plan a task", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(CloudTheme.accentBlue.opacity(0.12), in: Capsule())
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func footer(now: Date) -> some View {
        switch calendar.status {
        case .fullAccess:
            // With nothing on today, show what's coming so the card isn't a dead end.
            if let next = calendar.events.first(where: { !Calendar.current.isDate($0.start, inSameDayAs: now) && $0.start > now }),
               !calendar.events.contains(where: { Calendar.current.isDate($0.start, inSameDayAs: now) && $0.end > now }) {
                Text("Next event: \(DueLabel.day(next.start)) \(next.start.formatted(date: .omitted, time: .shortened)) · \(next.title)")
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
                    .lineLimit(1)
            }
            addEventRow
        case .notDetermined:
            Button {
                Task { await calendar.requestAccess() }
            } label: {
                Label("Connect Calendar to see events and free time", systemImage: "calendar.badge.plus")
                    .font(.subheadline.weight(.semibold))
            }
        default:
            Button("Calendar access is off. Open Settings") { calendar.openSettings() }
                .font(.subheadline.weight(.semibold))
        }
    }

    private var addEventRow: some View {
        HStack(spacing: 10) {
            Button {
                isAddingEvent = true
            } label: {
                Label("Add event", systemImage: "calendar.badge.plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(CloudTheme.accentBlue.opacity(0.12), in: Capsule())
            }
            .foregroundStyle(CloudTheme.accentBlue)
            if let addedSummary {
                Label("Added \(addedSummary)", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(CloudTheme.checkGreen)
                    .lineLimit(2)
                    .transition(.opacity)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Actions

    /// Open tasks without a time yet: the ones it makes sense to drop into a free slot.
    private func schedulable(in snapshot: ProgressSnapshot) -> [ProgressSnapshot.TaskRow] {
        Array(snapshot.openTasks.filter { !$0.hasDueTime }.prefix(slotMenuLimit))
    }

    private func schedule(_ row: ProgressSnapshot.TaskRow, at start: Date) {
        guard let todo = store.todos.first(where: { $0.id == row.id }) else { return }
        withAnimation(CloudTheme.springAnimation) {
            store.setTaskDueDate(todo, date: start, hasTime: true, calendarManager: nil)
        }
        Task { await reminders.requestAuthorization() }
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
                .padding(.horizontal, 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(2)
                Text(event.timeRange + (event.location.map { " · \($0)" } ?? ""))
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

    private var badge: String {
        if event.isHappening(at: now) { return "Now" }
        let minutes = Int(event.start.timeIntervalSince(now) / 60)
        if minutes < 1 { return "Starting" }
        if minutes < 60 { return "in \(minutes) min" }
        return event.start.formatted(date: .omitted, time: .shortened)
    }
}
