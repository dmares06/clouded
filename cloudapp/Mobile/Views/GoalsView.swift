import SwiftUI

/// Goals with an overall completion ring.
struct GoalsView: View {
    @EnvironmentObject private var store: DataStore

    var body: some View {
        let active = store.goals.filter { !$0.isCompleted }
        let done = store.goals.filter(\.isCompleted)
        let fraction = store.goals.isEmpty ? 0 : Double(done.count) / Double(store.goals.count)

        NavigationStack {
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
            .navigationTitle("Goals")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SyncMenu() }
                ToolbarItem(placement: .topBarTrailing) {
                    if !done.isEmpty {
                        Button("Clear done") { withAnimation { store.clearCompletedGoals() } }
                    }
                }
            }
        }
    }

    private func goalRow(_ goal: GoalItem) -> some View {
        HStack(spacing: 12) {
            CheckCircle(isOn: goal.isCompleted) {
                withAnimation(CloudTheme.springAnimation) { store.toggleGoal(goal) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(goal.title)
                    .strikethrough(goal.isCompleted)
                    .foregroundStyle(goal.isCompleted ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                if let completedAt = goal.completedAt {
                    Text("Achieved \(completedAt.shortDueLabel)")
                        .font(.caption)
                        .foregroundStyle(CloudTheme.checkGreen)
                }
            }
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) {
                withAnimation { store.deleteGoal(goal) }
            }
        }
    }
}
