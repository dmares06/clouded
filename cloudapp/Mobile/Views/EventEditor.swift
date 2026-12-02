import SwiftUI

/// Add a calendar event: a title, a day picked on a month calendar, and start and end times.
struct EventEditor: View {
    /// Called with the event once it's saved, so the screen behind can confirm it.
    let onAdd: (EventDraft) -> Void

    @EnvironmentObject private var calendar: CalendarModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = EventDraft()
    @State private var calendars: [EventCalendar] = []
    @State private var dayEvents: [UpcomingEvent] = []
    @State private var saveError: String?

    /// How many of the day's existing events are listed before "+N more".
    private let dayEventLimit = 4

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Event title", text: binding(\.title) { $0.with(title: $1) })
                        .submitLabel(.done)
                    TextField("Location (optional)", text: binding(\.location) { $0.with(location: $1) })
                        .submitLabel(.done)
                }

                Section {
                    DatePicker("Day", selection: dayBinding, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .tint(CloudTheme.accentBlue)
                }

                Section {
                    Toggle("All day", isOn: binding(\.isAllDay) { $0.with(isAllDay: $1) }.animation())
                    if !draft.isAllDay {
                        DatePicker("Starts", selection: startBinding, displayedComponents: .hourAndMinute)
                        DatePicker("Ends", selection: endBinding, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if draft.endsOnALaterDay() {
                        Text("Ends the next day, \(draft.end.formatted(.dateTime.weekday(.wide).month().day())).")
                    }
                }

                alreadyOnThisDay

                if calendars.count > 1 {
                    Section {
                        Picker("Calendar", selection: binding(\.calendarID) { $0.with(calendarID: $1) }) {
                            ForEach(calendars) { item in
                                Label {
                                    Text(item.title)
                                } icon: {
                                    Image(systemName: "circle.fill").foregroundStyle(item.color)
                                }
                                .tag(String?.some(item.id))
                            }
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save).disabled(draft.problem != nil)
                }
            }
            .onAppear(perform: load)
            .onChange(of: selectedDay, initial: true) { _, day in
                dayEvents = calendar.events(on: day)
            }
            .alert("Couldn't add the event", isPresented: errorIsShown) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
        .presentationDetents([.large])
    }

    // MARK: Sections

    private var alreadyOnThisDay: some View {
        Section("Already on \(selectedDay.formatted(.dateTime.weekday(.wide).month().day()))") {
            if dayEvents.isEmpty {
                Text("Nothing yet").foregroundStyle(CloudTheme.textSecondary)
            }
            ForEach(dayEvents.prefix(dayEventLimit)) { event in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(event.colorHex.map { Color(hex: $0) } ?? CloudTheme.accentBlue)
                        .frame(width: 4, height: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title).lineLimit(1)
                        Text(event.timeRange)
                            .font(.caption)
                            .foregroundStyle(CloudTheme.textSecondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if dayEvents.count > dayEventLimit {
                Text("+\(dayEvents.count - dayEventLimit) more")
                    .font(.caption)
                    .foregroundStyle(CloudTheme.textSecondary)
            }
        }
    }

    // MARK: Bindings

    private var selectedDay: Date {
        Calendar.current.startOfDay(for: draft.start)
    }

    /// The month calendar moves the whole event to the tapped day.
    private var dayBinding: Binding<Date> {
        Binding(get: { draft.start }, set: { draft = draft.moved(toDay: $0) })
    }

    /// Changing the start keeps the event the same length.
    private var startBinding: Binding<Date> {
        Binding(get: { draft.start }, set: { draft = draft.starting(at: $0) })
    }

    /// The end picker only shows a time, so it's applied to the start's day.
    private var endBinding: Binding<Date> {
        Binding(get: { draft.end }, set: { draft = draft.ending(atTimeOf: $0) })
    }

    /// Reads one field of the draft and replaces the draft with an updated copy on change.
    private func binding<Value>(
        _ keyPath: KeyPath<EventDraft, Value>,
        _ update: @escaping (EventDraft, Value) -> EventDraft
    ) -> Binding<Value> {
        Binding(get: { draft[keyPath: keyPath] }, set: { draft = update(draft, $0) })
    }

    private var errorIsShown: Binding<Bool> {
        Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
    }

    // MARK: Actions

    private func load() {
        calendars = calendar.writableCalendars
        if draft.calendarID == nil {
            let preferred = calendar.defaultCalendarID
            let fallback = calendars.first?.id
            draft = draft.with(calendarID: calendars.contains { $0.id == preferred } ? preferred : fallback)
        }
    }

    private func save() {
        do {
            try calendar.add(draft)
            onAdd(draft)
            dismiss()
        } catch {
            saveError = (error as? LocalizedError)?.errorDescription ?? AddEventError.saveFailed.errorDescription
        }
    }
}
