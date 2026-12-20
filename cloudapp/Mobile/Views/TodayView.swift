import SwiftUI

/// Dashboard: today's progress rings, quick add, what's next, projects and goals.
struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var focusTimer: FocusTimer
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        let snapshot = ProgressSnapshot(store: store)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ringsCard(snapshot)
                    QuickAddField(placeholder: "Add a task, e.g. “Gym tomorrow 7am”") { model.captureTask($0) }
                    TodayPlanCard()
                    if !laterTasks(snapshot).isEmpty {
                        upNextCard(laterTasks(snapshot))
                    }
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
            .navigationDestination(for: GoalRoute.self) { GoalDetailView(goalID: $0.id) }
            .navigationTitle(Date().formatted(.dateTime.weekday(.wide).month().day()))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SyncMenu() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Quick capture", systemImage: "mic.badge.plus") { router.isCapturing = true }
                }
            }
        }
    }

    /// Open tasks that aren't in today's plan: undated ones and those due later.
    private func laterTasks(_ snapshot: ProgressSnapshot) -> [ProgressSnapshot.TaskRow] {
        let dueByToday = Set(snapshot.dueTodayTasks.map(\.id))
        return snapshot.openTasks.filter { !dueByToday.contains($0.id) }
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

    private func upNextCard(_ tasks: [ProgressSnapshot.TaskRow]) -> some View {
        Card("Up next", systemImage: "list.bullet") {
            ForEach(tasks.prefix(upNextLimit)) { row in
                HStack(spacing: 12) {
                    CheckCircle(isOn: false) { toggleTask(row.id) }
                    if let hex = row.colorHex {
                        Circle().fill(Color(hex: hex)).frame(width: 8, height: 8)
                    }
                    Text(row.title)
                        .foregroundStyle(CloudTheme.textPrimary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if let label = row.dueLabel {
                        Text(label)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(CloudTheme.textSecondary)
                    }
                }
            }
            if tasks.count > upNextLimit {
                Text("+\(tasks.count - upNextLimit) more in Tasks")
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
        }
    }

    private let upNextLimit = 5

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
                    NavigationLink(value: GoalRoute(id: goal.id)) {
                        HStack(spacing: 8) {
                            Text(goal.title)
                                .foregroundStyle(CloudTheme.textPrimary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            GoalStepsBadge(count: goal.openSteps)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CloudTheme.textSecondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func toggleTask(_ id: UUID) {
        guard let todo = store.todos.first(where: { $0.id == id }) else { return }
        withAnimation(CloudTheme.springAnimation) { store.toggleTodo(todo) }
    }
}
