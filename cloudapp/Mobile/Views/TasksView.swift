import SwiftUI

/// All loose tasks: add with a category, check off, set due dates, swipe to delete.
struct TasksView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var focusTimer: FocusTimer
    @EnvironmentObject private var router: AppRouter
    @State private var selectedCategory: UUID?
    @State private var showCompleted = false
    @State private var editingTask: TodoItem?

    var body: some View {
        let snapshot = ProgressSnapshot(store: store)
        let completed = store.todos.filter { $0.isCompleted && $0.goalID == nil }

        NavigationStack {
            List {
                Section {
                    QuickAddField(placeholder: "New task, e.g. “Call mom Friday 3pm”") { text in
                        withAnimation { _ = model.captureTask(text, categoryID: selectedCategory) }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                    categoryPicker
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section("Open · \(snapshot.openTaskCount)") {
                    if snapshot.openTasks.isEmpty {
                        Text("No open tasks").foregroundStyle(CloudTheme.textSecondary)
                    }
                    ForEach(snapshot.openTasks) { row in
                        if let todo = store.todos.first(where: { $0.id == row.id }) {
                            taskRow(todo, isOverdue: row.isOverdue)
                        }
                    }
                }

                if !completed.isEmpty {
                    Section(isExpanded: $showCompleted) {
                        ForEach(completed) { taskRow($0, isOverdue: false) }
                    } header: {
                        Text("Completed · \(completed.count)")
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .cloudBackground()
            .navigationTitle("Tasks")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SyncMenu() }
                ToolbarItem(placement: .topBarTrailing) {
                    if !completed.isEmpty {
                        Button("Clear done") { withAnimation { store.clearCompleted() } }
                    }
                }
            }
            .sheet(item: $editingTask) { TaskEditor(task: $0) }
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "Auto", colorHex: nil, id: nil)
                ForEach(store.categories) { chip(title: $0.name, colorHex: $0.colorHex, id: $0.id) }
            }
            .padding(.vertical, 4)
        }
    }

    private func chip(title: String, colorHex: String?, id: UUID?) -> some View {
        let isSelected = selectedCategory == id
        return Button {
            selectedCategory = id
        } label: {
            HStack(spacing: 6) {
                if let colorHex { Circle().fill(Color(hex: colorHex)).frame(width: 8, height: 8) }
                Text(title).font(.caption.weight(.semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(isSelected ? AnyShapeStyle(CloudTheme.gradient) : AnyShapeStyle(CloudTheme.cloudWhite), in: Capsule())
            .foregroundStyle(isSelected ? CloudTheme.textOnAccent : CloudTheme.textPrimary)
            .overlay(Capsule().stroke(CloudTheme.borderBlue, lineWidth: isSelected ? 0 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(id == nil ? "Choose a category automatically" : title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func taskRow(_ todo: TodoItem, isOverdue: Bool) -> some View {
        HStack(spacing: 12) {
            CheckCircle(isOn: todo.isCompleted) {
                withAnimation(CloudTheme.springAnimation) { store.toggleTodo(todo) }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(todo.title)
                    .strikethrough(todo.isCompleted)
                    .foregroundStyle(todo.isCompleted ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                TaskDetailLine(todo: todo, category: store.category(for: todo.categoryID), isOverdue: isOverdue)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { editingTask = todo }
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) {
                withAnimation { store.deleteTodo(todo) }
            }
        }
        .swipeActions(edge: .leading) {
            if !todo.isCompleted {
                Button("Focus", systemImage: "timer") { startFocus(on: todo) }
                    .tint(CloudTheme.checkGreen)
                Button("Today", systemImage: "sun.max") {
                    store.setTaskDueDate(todo, date: Calendar.current.startOfDay(for: Date()), calendarManager: nil)
                }
                .tint(CloudTheme.accentBlue)
            }
        }
    }

    private func startFocus(on todo: TodoItem) {
        focusTimer.start(task: todo)
        router.destination = .focus
    }
}

/// Category, due date, repeat and focus time under a task's title.
struct TaskDetailLine: View {
    let todo: TodoItem
    let category: TaskCategory?
    let isOverdue: Bool

    var body: some View {
        if category != nil || todo.dueDate != nil || todo.focusMinutes > 0 {
            HStack(spacing: 8) {
                if let category {
                    Label(category.name, systemImage: "circle.fill")
                        .labelStyle(CategoryLabelStyle(color: category.color))
                }
                if let due = todo.dueDate {
                    Label(DueLabel.text(for: due, hasTime: todo.hasDueTime), systemImage: todo.hasDueTime ? "clock" : "calendar")
                        .labelStyle(CompactLabelStyle())
                        .foregroundStyle(isOverdue ? CloudTheme.dangerRed : CloudTheme.textSecondary)
                }
                if let recurrence = todo.recurrence {
                    Image(systemName: "repeat")
                        .foregroundStyle(CloudTheme.textSecondary)
                        .accessibilityLabel(recurrence.label)
                }
                if todo.focusMinutes > 0 {
                    Label("\(todo.focusMinutes) min", systemImage: "timer")
                        .labelStyle(CompactLabelStyle())
                        .foregroundStyle(CloudTheme.textSecondary)
                        .accessibilityLabel("\(todo.focusMinutes) minutes focused")
                }
            }
            .font(.caption)
            .lineLimit(1)
        }
    }
}

private struct CategoryLabelStyle: LabelStyle {
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            configuration.title.foregroundStyle(CloudTheme.textSecondary)
        }
    }
}

/// Icon and title side by side. Lists otherwise give a Label's icon a wide, fixed column.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}
