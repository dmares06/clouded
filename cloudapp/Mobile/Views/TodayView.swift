import SwiftUI

/// Dashboard: today's progress rings, quick add, what's next, projects and goals.
struct TodayView: View {
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var focusTimer: FocusTimer

    var body: some View {
        let snapshot = ProgressSnapshot(store: store)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ringsCard(snapshot)
                    QuickAddField(placeholder: "Add a task…") { store.addTodo(title: $0) }
                    CalendarCard()
                    upNextCard(snapshot)
                    if !snapshot.projects.isEmpty {
                        projectsCard(snapshot)
                    }
                    if !snapshot.activeGoals.isEmpty {
                        goalsCard(snapshot)
                    }
                }
                .padding()
            }
            .cloudBackground()
            .navigationTitle(Date().formatted(.dateTime.weekday(.wide).month().day()))
            .toolbar { SyncMenu() }
        }
    }

    private func ringsCard(_ snapshot: ProgressSnapshot) -> some View {
        Card {
            HStack(alignment: .top) {
                RingStat(
                    title: "Today",
                    value: "\(snapshot.completedToday)",
                    detail: snapshot.dueTodayOpen == 0 ? "done" : "\(snapshot.dueTodayOpen) still due",
                    fraction: snapshot.todayFraction
                )
                RingStat(
                    title: "Goals",
                    value: "\(snapshot.goalsCompleted)/\(snapshot.goalsTotal)",
                    detail: "completed",
                    fraction: snapshot.goalFraction
                )
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    RingStat(
                        title: "Focus",
                        value: "\(snapshot.month.focusMinutes)",
                        detail: focusTimer.phase == .idle ? "min this month" : "session running",
                        fraction: focusTimer.phase == .idle ? 0 : focusTimer.progress(at: context.date)
                    )
                }
            }
        }
    }

    private func upNextCard(_ snapshot: ProgressSnapshot) -> some View {
        Card("Up next", systemImage: "list.bullet") {
            if snapshot.openTasks.isEmpty {
                Text("Nothing open. Enjoy the clear sky.")
                    .font(.subheadline)
                    .foregroundStyle(CloudTheme.textSecondary)
            } else {
                ForEach(snapshot.openTasks.prefix(6)) { row in
                    HStack(spacing: 12) {
                        CheckCircle(isOn: false) { toggleTask(row.id) }
                        if let hex = row.colorHex {
                            Circle().fill(Color(hex: hex)).frame(width: 8, height: 8)
                        }
                        Text(row.title)
                            .foregroundStyle(CloudTheme.textPrimary)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        if let due = row.dueDate {
                            Text(due.shortDueLabel)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(row.isOverdue ? CloudTheme.dangerRed : CloudTheme.textSecondary)
                        }
                    }
                }
                if snapshot.openTaskCount > 6 {
                    Text("+\(snapshot.openTaskCount - 6) more in Tasks")
                        .font(.caption)
                        .foregroundStyle(CloudTheme.textSecondary)
                }
            }
        }
    }

    private func projectsCard(_ snapshot: ProgressSnapshot) -> some View {
        Card("Projects", systemImage: "folder") {
            ForEach(snapshot.projects.prefix(3)) { project in
                ProgressBarRow(title: project.name, completed: project.completed, total: project.total)
            }
        }
    }

    private func goalsCard(_ snapshot: ProgressSnapshot) -> some View {
        Card("Goals", systemImage: "target") {
            ForEach(snapshot.activeGoals.prefix(4)) { goal in
                HStack(spacing: 12) {
                    CheckCircle(isOn: false) {
                        if let item = store.goals.first(where: { $0.id == goal.id }) {
                            withAnimation(CloudTheme.springAnimation) { store.toggleGoal(item) }
                        }
                    }
                    Text(goal.title).foregroundStyle(CloudTheme.textPrimary)
                    Spacer()
                }
            }
        }
    }

    private func toggleTask(_ id: UUID) {
        guard let todo = store.todos.first(where: { $0.id == id }) else { return }
        withAnimation(CloudTheme.springAnimation) { store.toggleTodo(todo) }
    }
}
