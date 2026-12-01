import Combine
import EventKit
import os
import UIKit
import WidgetKit

/// The iPhone's calendar connection: asks for access, keeps the next events current,
/// and refreshes the Next Event widget the moment the calendar changes.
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
