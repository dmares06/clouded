import SwiftUI

/// Edit a task's title, category, due date and time, and how often it repeats.
/// Picking a day on the month calendar shows what's already on it, so a time can be chosen around it.
struct TaskEditor: View {
    let task: TodoItem
    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var reminders: TaskReminders
    @EnvironmentObject private var calendar: CalendarModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var categoryID: UUID?
    @State private var hasDueDate = false
    @State private var hasDueTime = false
    @State private var dueDate = Date()
    @State private var recurrence: Recurrence?
    @State private var dayEvents: [UpcomingEvent] = []

    /// How many of the day's items are listed before "+N more".
    private let agendaLimit = 6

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
                            .datePickerStyle(.graphical)
                            .tint(CloudTheme.accentBlue)
                        Toggle("Set a time", isOn: $hasDueTime.animation())
                        if hasDueTime {
                            DatePicker("Time", selection: $dueDate, displayedComponents: .hourAndMinute)
                            if let warning = conflictNote {
                                Label(warning, systemImage: "exclamationmark.circle")
                                    .font(.footnote)
                                    .foregroundStyle(CloudTheme.dangerRed)
                            }
                        }
                    }
                    Picker("Repeat", selection: $recurrence) {
                        Text("Never").tag(Recurrence?.none)
                        ForEach(Recurrence.allCases) { Text($0.label).tag(Recurrence?.some($0)) }
                    }
                } footer: {
                    Text(reminderNote)
                }

                if hasDueDate {
                    onThisDay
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
            .onChange(of: selectedDay, initial: true) { _, day in
                dayEvents = calendar.events(on: day)
            }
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

    // MARK: The picked day

    private var selectedDay: Date {
        Calendar.current.startOfDay(for: dueDate)
    }

    private var agenda: DayAgenda {
        DayAgenda(day: selectedDay, events: dayEvents, tasks: store.todos, excluding: task.id)
    }

    /// Names what the chosen time runs into, if anything.
    private var conflictNote: String? {
        guard hasDueDate, hasDueTime, let first = agenda.conflicts(at: dueDate).first else { return nil }
        return "Overlaps with \(first.title) at \(first.start.formatted(date: .omitted, time: .shortened))."
    }

    @ViewBuilder private var onThisDay: some View {
        let agenda = agenda
        Section {
            if agenda.isEmpty {
                Text("Nothing yet").foregroundStyle(CloudTheme.textSecondary)
            }
            ForEach(agenda.timed.prefix(agendaLimit)) { item in
                agendaRow(item)
            }
            if agenda.timed.count > agendaLimit {
                Text("+\(agenda.timed.count - agendaLimit) more")
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            if !agenda.anytime.isEmpty {
                Label(
                    agenda.anytime.count == 1 ? "1 other task due, no time set" : "\(agenda.anytime.count) other tasks due, no time set",
                    systemImage: "checklist"
                )
                .font(.footnote)
                .foregroundStyle(CloudTheme.textSecondary)
            }
        } header: {
            Text("On \(selectedDay.formatted(.dateTime.weekday(.wide).month().day()))")
        } footer: {
            if !calendar.hasAccess {
                Text("Turn on calendar access on the Today screen to see your events here.")
            }
        }
    }

    private func agendaRow(_ item: DayAgenda.Item) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(barColor(for: item))
                .frame(width: 4, height: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text(timeText(for: item))
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func barColor(for item: DayAgenda.Item) -> Color {
        switch item {
        case .event(let event): return event.colorHex.map { Color(hex: $0) } ?? CloudTheme.accentBlue
        case .task: return CloudTheme.checkGreen
        }
    }

    private func timeText(for item: DayAgenda.Item) -> String {
        switch item {
        case .event(let event): return event.timeRange
        case .task(let task): return "Task · \(item.start.formatted(date: .omitted, time: .shortened))" + (task.recurrence == nil ? "" : " · repeats")
        }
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
