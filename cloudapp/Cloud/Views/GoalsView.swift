import SwiftUI
import UniformTypeIdentifiers

struct GoalsView: View {
    @ObservedObject var dataStore: DataStore
    @State private var newGoalText = ""
    @State private var editingGoalID: UUID?
    @State private var editGoalText = ""
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "target")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CloudTheme.gradient)
                Text("Goals")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)

                let activeCount = dataStore.goals.filter { !$0.isCompleted }.count
                if activeCount > 0 {
                    Text("\(activeCount)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(CloudTheme.textOnAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(CloudTheme.gradient)
                        .clipShape(Capsule())
                }

                Spacer()

                if dataStore.goals.contains(where: { $0.isCompleted }) {
                    Text("Clear done")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(CloudTheme.accentBlue)
                        .onTapGesture {
                            withAnimation(CloudTheme.springAnimation) {
                                dataStore.clearCompletedGoals()
                            }
                        }
                }
            }

            // Add goal input
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(CloudTheme.gradient)

                TextField("Add a goal...", text: $newGoalText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(1...4)
                    .focused($isInputFocused)
                    .onSubmit { addGoal() }
            }
            .padding(9)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isInputFocused ? CloudTheme.accentBlue : CloudTheme.borderBlue, lineWidth: 1)
            )

            // Goals list
            if dataStore.goals.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 24))
                        .foregroundStyle(CloudTheme.gradient)
                    Text("Set your goals!")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(CloudTheme.textPrimary)
                }
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        let active = dataStore.goals.filter { !$0.isCompleted }
                        let completed = dataStore.goals.filter { $0.isCompleted }

                        ForEach(active) { goal in
                            goalRow(goal, dimmed: false)
                        }

                        if !completed.isEmpty {
                            Divider().padding(.vertical, 4)
                            ForEach(completed) { goal in
                                goalRow(goal, dimmed: true)
                            }
                        }
                    }
                }
            }

            if !dataStore.goals.isEmpty {
                let active = dataStore.goals.filter { !$0.isCompleted }.count
                Text("\(active) remaining")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
            CloudDragPayload.load(from: providers) { payload in
                addDroppedGoal(payload)
            }
        }
    }

    // MARK: - Goal Row

    private func goalRow(_ goal: GoalItem, dimmed: Bool) -> some View {
        let isEditing = editingGoalID == goal.id

        return HStack(spacing: 8) {
            // Checkbox
            Image(systemName: goal.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 15))
                .foregroundStyle(goal.isCompleted ? CloudTheme.checkGreen : CloudTheme.accentBlue.opacity(0.5))
                .onTapGesture {
                    withAnimation(CloudTheme.springAnimation) {
                        dataStore.toggleGoal(goal)
                    }
                }

            if isEditing {
                TextField("Edit goal...", text: $editGoalText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(1...8)
                    .onSubmit {
                        dataStore.updateGoal(goal, title: editGoalText)
                        editingGoalID = nil
                    }

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(CloudTheme.checkGreen)
                    .onTapGesture {
                        dataStore.updateGoal(goal, title: editGoalText)
                        editingGoalID = nil
                    }
            } else {
                Text(goal.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(dimmed ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                    .strikethrough(goal.isCompleted, color: CloudTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "pencil")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(CloudTheme.accentBlue.opacity(0.6))
                    .onTapGesture {
                        editingGoalID = goal.id
                        editGoalText = goal.title
                    }

                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue.opacity(0.4))
                    .onTapGesture {
                        withAnimation(CloudTheme.springAnimation) {
                            dataStore.deleteGoal(goal)
                        }
                    }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color.white.opacity(dimmed ? 0.4 : 0.7))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            isEditing ? RoundedRectangle(cornerRadius: 6)
                .stroke(CloudTheme.accentBlue.opacity(0.3), lineWidth: 1) : nil
        )
        .opacity(dimmed ? 0.6 : 1)
        .onDrag {
            CloudDragPayload(kind: .goal, id: goal.id, text: goal.title).itemProvider
        }
    }

    private func addGoal() {
        withAnimation(CloudTheme.springAnimation) {
            dataStore.addGoal(title: newGoalText)
            newGoalText = ""
        }
    }

    private func addDroppedGoal(_ payload: CloudDragPayload) {
        let title = payload.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, payload.kind != .goal else { return }
        withAnimation(CloudTheme.springAnimation) {
            dataStore.addGoal(title: title)
            dataStore.deleteDraggedPayload(payload)
        }
    }
}
