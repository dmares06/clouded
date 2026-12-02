import Combine
import EventKit
import os
import SwiftUI
import UIKit
import WidgetKit

/// A calendar on this iPhone that new events can be saved into.
struct EventCalendar: Identifiable, Equatable {
    let id: String
    let title: String
    let color: Color
}

/// Why an event couldn't be added, in words the Add Event screen can show.
enum AddEventError: LocalizedError {
    case noAccess
    case noCalendar
    case incomplete
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .noAccess: return "Clouded needs calendar access to add events. You can turn it on in Settings."
        case .noCalendar: return "There's no calendar on this iPhone that new events can be saved to."
        case .incomplete: return "Give the event a title and an end time after its start."
        case .saveFailed: return "The event couldn't be saved. Please try again."
        }
    }
}

/// The iPhone's calendar connection: asks for access, keeps the next events current, adds new
/// events, and refreshes the Next Event widget the moment the calendar changes.
@MainActor
final class CalendarModel: ObservableObject {
    @Published private(set) var status: EKAuthorizationStatus
    @Published private(set) var events: [UpcomingEvent] = []

    private let store = EKEventStore()
    private let logger = Logger(subsystem: "com.kimberlymares.Cloud", category: "Calendar")
    private var storeChanges: AnyCancellable?
    private var nextChange: Timer?

    init() {
        status = CalendarReader.authorizationStatus
        // Fires when events change on this phone or arrive from iCloud, Google, etc.
        storeChanges = NotificationCenter.default
            .publisher(for: .EKEventStoreChanged, object: store)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    var hasAccess: Bool { status == .fullAccess }

    /// The event happening now, or else the next one.
    var nextEvent: UpcomingEvent? { events.first }

    func requestAccess() async {
        do {
            _ = try await store.requestFullAccessToEvents()
        } catch {
            logger.error("Calendar access request failed: \(error.localizedDescription, privacy: .public)")
        }
        status = CalendarReader.authorizationStatus
        refresh()
    }

    /// Opens Clouded's page in Settings, where calendar access can be turned back on.
    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func refresh() {
        status = CalendarReader.authorizationStatus
        let latest = hasAccess ? CalendarReader.upcoming(store: store) : []
        if latest != events {
            events = latest
            CalendarReader.saveCache(latest)
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.nextEvent)
        }
        scheduleNextChange()
    }

    // MARK: Adding events

    /// Calendars that accept new events, in name order.
    var writableCalendars: [EventCalendar] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event)
            .filter(\.allowsContentModifications)
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { EventCalendar(id: $0.calendarIdentifier, title: $0.title, color: Color(cgColor: $0.cgColor)) }
    }

    /// The calendar the phone's own Calendar app would pick for a new event.
    var defaultCalendarID: String? {
        guard hasAccess else { return nil }
        return store.defaultCalendarForNewEvents?.calendarIdentifier
    }

    /// Timed events already on a day, so a new one can be placed around them.
    func events(on day: Date) -> [UpcomingEvent] {
        CalendarReader.events(on: day, store: store)
    }

    /// Saves a new event to the iPhone's calendar, from where it syncs to iCloud, Google, etc.
    func add(_ draft: EventDraft) throws {
        guard hasAccess else { throw AddEventError.noAccess }
        guard draft.problem == nil else { throw AddEventError.incomplete }
        let chosen = draft.calendarID.flatMap { store.calendar(withIdentifier: $0) }
        if draft.calendarID != nil, chosen == nil {
            logger.notice("The chosen calendar is gone; saving the new event to the default calendar instead.")
        }
        guard let calendar = chosen ?? store.defaultCalendarForNewEvents, calendar.allowsContentModifications else {
            logger.error("No calendar on this iPhone accepts new events.")
            throw AddEventError.noCalendar
        }

        let span = draft.span()
        let event = EKEvent(eventStore: store)
        event.title = draft.trimmedTitle
        event.location = draft.trimmedLocation
        event.startDate = span.start
        event.endDate = span.end
        event.isAllDay = draft.isAllDay
        event.calendar = calendar
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            logger.error("Couldn't save a new event: \(error.localizedDescription, privacy: .public)")
            throw AddEventError.saveFailed
        }
        refresh()
    }

    /// Drops an event from the list as soon as it ends, while the app is open.
    private func scheduleNextChange() {
        nextChange?.invalidate()
        guard let end = events.map(\.end).min() else { return }
        let timer = Timer(fire: end.addingTimeInterval(1), interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        nextChange = timer
    }
}
