import SwiftUI

/// Edit a task's title, category, due date and time, and how often it repeats.
struct TaskEditor: View {
    let task: TodoItem
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var reminders: TaskReminders
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var categoryID: UUID?
    @State private var hasDueDate = false
    @State private var hasDueTime = false
    @State private var dueDate = Date()
    @State private var recurrence: Recurrence?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title, axis: .vertical)
                    Picker("Category", selection: $categoryID) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.categories) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                }

                Section {
                    Toggle("Due date", isOn: $hasDueDate.animation())
                    if hasDueDate {
                        DatePicker("Date", selection: $dueDate, displayedComponents: .date)
                        Toggle("Add a time", isOn: $hasDueTime.animation())
                        if hasDueTime {
                            DatePicker("Time", selection: $dueDate, displayedComponents: .hourAndMinute)
                        }
                    }
                    Picker("Repeat", selection: $recurrence) {
                        Text("Never").tag(Recurrence?.none)
                        ForEach(Recurrence.allCases) { Text($0.label).tag(Recurrence?.some($0)) }
                    }
                } footer: {
                    Text(reminderNote)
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
            .onAppear(perform: load)
            // A repeating task needs a date to repeat from.
            .onChange(of: recurrence) { _, newValue in
                if newValue != nil, !hasDueDate {
                    withAnimation { hasDueDate = true }
                }
            }
            .onChange(of: hasDueDate) { _, isOn in
                if !isOn {
                    hasDueTime = false
                    recurrence = nil
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var reminderNote: String {
        guard hasDueDate else { return "Add a due date to get a reminder." }
        if !reminders.isAuthorized { return "Clouded will ask to send notifications so it can remind you." }
        let moment = hasDueTime ? "at the due time" : "at \(ReminderPlan.morningHour) AM that day"
        let repeatNote = recurrence == nil ? "" : " Checking it off creates the next one."
        return "You'll get a reminder \(moment).\(repeatNote)"
    }

    private func load() {
        title = task.title
        categoryID = task.categoryID
        hasDueDate = task.dueDate != nil
        hasDueTime = task.hasDueTime
        dueDate = task.dueDate ?? Self.nextHour()
        recurrence = task.recurrence
    }

    /// Writes only the fields the user changed since the editor opened, so a change that
    /// synced in from the Mac in the meantime isn't undone.
    private func save() {
        guard let current = store.todos.first(where: { $0.id == task.id }) else {
            dismiss()
            return
        }
        let newDate: Date? = hasDueDate ? (hasDueTime ? dueDate : Calendar.current.startOfDay(for: dueDate)) : nil
        let newHasTime = hasDueDate && hasDueTime
        let oldDate = task.dueDate.map { task.hasDueTime ? $0 : Calendar.current.startOfDay(for: $0) }

        if title != task.title {
            store.updateTodo(current, title: title)
        }
        if categoryID != task.categoryID {
            store.setTaskCategory(current, categoryID: categoryID)
        }
        if newDate != oldDate || newHasTime != task.hasDueTime {
            store.setTaskDueDate(current, date: newDate, hasTime: newHasTime, calendarManager: nil)
        }
        if recurrence != task.recurrence {
            store.setTaskRecurrence(current, recurrence: recurrence)
        }
        if newDate != nil {
            Task { await reminders.requestAuthorization() }
        }
        dismiss()
    }

    /// The top of the next hour: a sensible default when a time is first switched on.
    private static func nextHour() -> Date {
        let calendar = Calendar.current
        let hourStart = calendar.dateInterval(of: .hour, for: Date())?.start ?? Date()
        return calendar.date(byAdding: .hour, value: 1, to: hourStart) ?? Date()
    }
}
