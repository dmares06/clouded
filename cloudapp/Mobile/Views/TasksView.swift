import SwiftUI

/// All loose tasks: add with a category, check off, set due dates, swipe to delete.
struct TasksView: View {
    @EnvironmentObject private var store: DataStore
    @State private var selectedCategory: UUID?
    @State private var showCompleted = false
    @State private var editingTask: TodoItem?

    var body: some View {
        let snapshot = ProgressSnapshot(store: store)
        let completed = store.todos.filter(\.isCompleted)

        NavigationStack {
            List {
                Section {
                    QuickAddField(placeholder: "New task") { title in
                        withAnimation { _ = store.addTodo(title: title, categoryID: selectedCategory) }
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
                chip(title: "No category", colorHex: nil, id: nil)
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
                HStack(spacing: 8) {
                    if let category = store.category(for: todo.categoryID) {
                        Label(category.name, systemImage: "circle.fill")
                            .labelStyle(CategoryLabelStyle(color: category.color))
                    }
                    if let due = todo.dueDate {
                        Label(due.shortDueLabel, systemImage: "calendar")
                            .labelStyle(CompactLabelStyle())
                            .foregroundStyle(isOverdue ? CloudTheme.dangerRed : CloudTheme.textSecondary)
                    }
                }
                .font(.caption)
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
            Button("Today", systemImage: "sun.max") {
                store.setTaskDueDate(todo, date: Date(), calendarManager: nil)
            }
            .tint(CloudTheme.accentBlue)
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
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

/// Edit a task's title and due date.
struct TaskEditor: View {
    let task: TodoItem
    @EnvironmentObject private var store: DataStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var hasDueDate = false
    @State private var dueDate = Date()

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title, axis: .vertical)
                Toggle("Due date", isOn: $hasDueDate.animation())
                if hasDueDate {
                    DatePicker("Date", selection: $dueDate, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
            }
            .navigationTitle("Edit Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                title = task.title
                hasDueDate = task.dueDate != nil
                dueDate = task.dueDate ?? Date()
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.light)
    }

    private func save() {
        if title != task.title {
            store.updateTodo(task, title: title)
        }
        let newDate = hasDueDate ? dueDate : nil
        if newDate != task.dueDate, let current = store.todos.first(where: { $0.id == task.id }) {
            store.setTaskDueDate(current, date: newDate, calendarManager: nil)
        }
        dismiss()
    }
}
