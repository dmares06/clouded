import SwiftUI

/// Opens one goal's page.
struct GoalRoute: Hashable {
    let id: UUID
}

/// Goals with an overall completion ring. Tap a goal to see its steps.
struct GoalsView: View {
    @EnvironmentObject private var store: DataStore

    var body: some View {
        let active = store.goals.filter { !$0.isCompleted }
        let done = store.goals.filter(\.isCompleted)
        let fraction = store.goals.isEmpty ? 0 : Double(done.count) / Double(store.goals.count)

        Group {
            List {
                Section {
                    HStack(spacing: 20) {
                        ZStack {
                            ProgressRing(fraction: fraction, lineWidth: 12)
                            Text("\(Int((fraction * 100).rounded()))%")
                                .font(.title3.weight(.bold))
                                .fontDesign(.rounded)
                        }
                        .frame(width: 92, height: 92)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(done.count) of \(store.goals.count) goals done")
                                .font(.headline)
                            Text("\(store.currentMonthStats.goalsCompleted) completed this month")
                                .font(.subheadline)
                                .foregroundStyle(CloudTheme.textSecondary)
                        }
                    }
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)

                    QuickAddField(placeholder: "Add a goal") { title in
                        withAnimation { store.addGoal(title: title) }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section("In progress · \(active.count)") {
                    if active.isEmpty {
                        Text("No open goals").foregroundStyle(CloudTheme.textSecondary)
                    }
                    ForEach(active) { goalRow($0) }
                }

                if !done.isEmpty {
                    Section("Achieved · \(done.count)") {
                        ForEach(done) { goalRow($0) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .cloudBackground()
            .navigationDestination(for: GoalRoute.self) { GoalDetailView(goalID: $0.id) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if !done.isEmpty {
                        Button("Clear done") { withAnimation { store.clearCompletedGoals() } }
                    }
                }
            }
        }
    }

    private func goalRow(_ goal: GoalItem) -> some View {
        let progress = store.progress(for: goal.id)
        let stepsLeft = progress.total - progress.done
        return HStack(spacing: 12) {
            CheckCircle(isOn: goal.isCompleted) {
                withAnimation(CloudTheme.springAnimation) { store.toggleGoal(goal) }
            }
            NavigationLink(value: GoalRoute(id: goal.id)) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(goal.title)
                            .strikethrough(goal.isCompleted)
                            .foregroundStyle(goal.isCompleted ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                        Spacer(minLength: 4)
                        if !goal.isCompleted {
                            GoalStepsBadge(count: stepsLeft)
                        }
                    }
                    if progress.total > 0 {
                        GoalProgressBar(progress: progress)
                    }
                    if let completedAt = goal.completedAt {
                        Text("Achieved \(completedAt.shortDueLabel)")
                            .font(.caption)
                            .foregroundStyle(CloudTheme.checkGreen)
                    } else if goal.targetDate != nil {
                        GoalTargetLabel(goal: goal)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) {
                withAnimation { store.deleteGoal(goal) }
            }
        }
    }
}

/// A slim bar with "3 of 8 steps" beside it.
struct GoalProgressBar: View {
    let progress: GoalProgress

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(CloudTheme.borderBlue.opacity(0.6))
                    Capsule()
                        .fill(CloudTheme.gradient)
                        .frame(width: proxy.size.width * progress.fraction)
                }
            }
            .frame(height: 6)
            Text("\(progress.done) of \(progress.total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(CloudTheme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(progress.done) of \(progress.total) steps done")
    }
}

/// A red flag with "2 to do" when a goal has steps left. Its steps stay off the task lists,
/// so this is how you know there is work waiting inside the goal.
struct GoalStepsBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Label("\(count) to do", systemImage: "flag.fill")
                .labelStyle(CompactLabelStyle())
                .font(.caption.weight(.semibold))
                .foregroundStyle(CloudTheme.dangerRed)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(CloudTheme.dangerRed.opacity(0.12), in: Capsule())
                .fixedSize()
                .accessibilityLabel(count == 1 ? "1 task to do" : "\(count) tasks to do")
        }
    }
}

/// "By Mar 1 · 83 days left", turning red once the day has passed.
struct GoalTargetLabel: View {
    let goal: GoalItem

    var body: some View {
        if let target = goal.targetDate, let days = goal.daysLeft() {
            Label("By \(target.formatted(.dateTime.month(.abbreviated).day().year())) · \(Self.countdown(days))", systemImage: "flag")
                .labelStyle(CompactLabelStyle())
                .font(.caption)
                .foregroundStyle(days < 0 && !goal.isCompleted ? CloudTheme.dangerRed : CloudTheme.textSecondary)
        }
    }

    static func countdown(_ days: Int) -> String {
        switch days {
        case 0: return "today"
        case 1: return "1 day left"
        case 2...: return "\(days) days left"
        case -1: return "1 day past"
        default: return "\(-days) days past"
        }
    }
}

/// One goal: its target date, progress, and the checklist of steps toward it.
struct GoalDetailView: View {
    let goalID: UUID
    @EnvironmentObject private var store: DataStore
    @Environment(\.dismiss) private var dismiss
    @State private var editingStep: TodoItem?
    @State private var isRenaming = false
    @State private var newTitle = ""

    private var goal: GoalItem? { store.goals.first { $0.id == goalID } }

    var body: some View {
        Group {
            if let goal {
                content(goal)
            } else {
                ContentUnavailableView("Goal deleted", systemImage: "target")
            }
        }
        .cloudBackground()
        .navigationTitle("Goal")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingStep) { TaskEditor(task: $0) }
    }

    private func content(_ goal: GoalItem) -> some View {
        let steps = store.steps(for: goal.id)
        let open = steps.filter { !$0.isCompleted }
        let done = steps.filter(\.isCompleted)
        let progress = GoalProgress(steps: steps)

        return List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(goal.title)
                        .font(.title3.weight(.semibold))
                        .strikethrough(goal.isCompleted)
                    if progress.total > 0 {
                        ProgressBarRow(title: "Progress", completed: progress.done, total: progress.total)
                    } else {
                        Text("Add the steps it takes to get there. Each one you check off fills the progress bar.")
                            .font(.subheadline)
                            .foregroundStyle(CloudTheme.textSecondary)
                    }
                }
                .padding(.vertical, 4)

                Toggle("Target date", isOn: hasTargetBinding(goal).animation())
                if goal.targetDate != nil {
                    DatePicker("Achieve by", selection: targetBinding(goal), displayedComponents: .date)
                    GoalTargetLabel(goal: goal)
                }
            }

            Section {
                QuickAddField(placeholder: "Add a step, e.g. \"Run 5k Friday\"") { text in
                    withAnimation { _ = store.addSmartTodo(text: text, goalID: goal.id) }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
            }

            Section("Steps · \(open.count)") {
                if open.isEmpty {
                    Text(done.isEmpty ? "No steps yet" : "Every step is done")
                        .foregroundStyle(CloudTheme.textSecondary)
                }
                ForEach(open) { stepRow($0) }
            }

            if !done.isEmpty {
                Section("Done · \(done.count)") {
                    ForEach(done) { stepRow($0) }
                }
            }

            Section {
                Button(goal.isCompleted ? "Reopen Goal" : "Mark Goal as Achieved") {
                    withAnimation(CloudTheme.springAnimation) { store.toggleGoal(goal) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Rename", systemImage: "pencil") {
                        newTitle = goal.title
                        isRenaming = true
                    }
                    Button("Delete Goal", systemImage: "trash", role: .destructive) {
                        store.deleteGoal(goal)
                        dismiss()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Goal options")
            }
        }
        .alert("Rename goal", isPresented: $isRenaming) {
            TextField("Goal", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Save") { store.updateGoal(goal, title: newTitle) }
        }
    }

    private func stepRow(_ step: TodoItem) -> some View {
        HStack(spacing: 12) {
            CheckCircle(isOn: step.isCompleted) {
                withAnimation(CloudTheme.springAnimation) { store.toggleTodo(step) }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(step.title)
                    .strikethrough(step.isCompleted)
                    .foregroundStyle(step.isCompleted ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                TaskDetailLine(todo: step, category: store.category(for: step.categoryID), isOverdue: step.isOverdue())
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { editingStep = step }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) {
                withAnimation { store.deleteTodo(step) }
            }
        }
    }

    // MARK: Target date

    private func hasTargetBinding(_ goal: GoalItem) -> Binding<Bool> {
        Binding(
            get: { goal.targetDate != nil },
            set: { isOn in
                // A month out is a reasonable first guess; the picker appears right below to change it.
                let suggestion = Calendar.current.date(byAdding: .month, value: 1, to: Calendar.current.startOfDay(for: Date()))
                store.setGoalTargetDate(goal, date: isOn ? suggestion : nil)
            }
        )
    }

    private func targetBinding(_ goal: GoalItem) -> Binding<Date> {
        Binding(
            get: { goal.targetDate ?? Date() },
            set: { store.setGoalTargetDate(goal, date: Calendar.current.startOfDay(for: $0)) }
        )
    }
}
