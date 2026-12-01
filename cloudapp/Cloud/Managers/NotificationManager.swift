import Foundation
import UserNotifications

// MARK: - Notification Item

struct NotificationItem: Identifiable, Codable {
    let id: UUID
    var title: String
    var body: String
    var scheduledDate: Date
    var isRecurring: Bool
    var recurrenceType: RecurrenceType?
    var isEnabled: Bool
    var createdAt: Date
    var categoryID: UUID?
    
    enum RecurrenceType: String, Codable, CaseIterable {
        case daily = "Daily"
        case weekly = "Weekly"
        case monthly = "Monthly"
        case weekdays = "Weekdays"
        
        var description: String { rawValue }
    }
    
    init(
        id: UUID = UUID(),
        title: String,
        body: String = "",
        scheduledDate: Date,
        isRecurring: Bool = false,
        recurrenceType: RecurrenceType? = nil,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        categoryID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.scheduledDate = scheduledDate
        self.isRecurring = isRecurring
        self.recurrenceType = recurrenceType
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.categoryID = categoryID
    }
    
    var nextFireDate: Date? {
        guard isEnabled else { return nil }
        
        let now = Date()
        if scheduledDate > now {
            return scheduledDate
        }
        
        guard isRecurring, let type = recurrenceType else {
            return nil // One-time notification that has passed
        }
        
        let calendar = Calendar.current
        var nextDate = scheduledDate
        
        switch type {
        case .daily:
            while nextDate <= now {
                nextDate = calendar.date(byAdding: .day, value: 1, to: nextDate) ?? nextDate
            }
        case .weekly:
            while nextDate <= now {
                nextDate = calendar.date(byAdding: .weekOfYear, value: 1, to: nextDate) ?? nextDate
            }
        case .monthly:
            while nextDate <= now {
                nextDate = calendar.date(byAdding: .month, value: 1, to: nextDate) ?? nextDate
            }
        case .weekdays:
            while nextDate <= now {
                nextDate = calendar.date(byAdding: .day, value: 1, to: nextDate) ?? nextDate
                let weekday = calendar.component(.weekday, from: nextDate)
                // Skip weekends (1 = Sunday, 7 = Saturday)
                if weekday == 1 || weekday == 7 {
                    continue
                }
                break
            }
        }
        
        return nextDate
    }
    
    var timeUntilFire: TimeInterval? {
        guard let nextDate = nextFireDate else { return nil }
        return nextDate.timeIntervalSinceNow
    }
    
    var formattedTimeUntil: String {
        guard let interval = timeUntilFire, interval > 0 else { return "Passed" }
        
        let hours = Int(interval) / 3600
        let minutes = (Int(interval) % 3600) / 60
        
        if hours > 24 {
            let days = hours / 24
            return "in \(days)d"
        } else if hours > 0 {
            return "in \(hours)h \(minutes)m"
        } else if minutes > 0 {
            return "in \(minutes)m"
        } else {
            return "soon"
        }
    }
}

// MARK: - Notification Manager

@MainActor
final class NotificationManager: NSObject, ObservableObject {
    @Published var notifications: [NotificationItem] = []
    @Published var authorizationStatus: UNAuthorizationStatus = .notDetermined
    
    private let center = UNUserNotificationCenter.current()
    private var checkTimer: Timer?
    
    override init() {
        super.init()
        center.delegate = self
        loadNotifications()
        checkAuthorizationStatus()
        startCheckingTimer()
    }
    
    // MARK: - Authorization
    
    func requestAuthorization() async throws {
        let granted: Bool
        do {
            granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            throw normalizedSchedulingError(error)
        }

        let status = await refreshAuthorizationStatus()
        if !granted && !isAuthorized(status) {
            throw NotificationError.authorizationDenied
        }
    }
    
    func checkAuthorizationStatus() {
        Task {
            _ = await refreshAuthorizationStatus()
        }
    }

    @discardableResult
    private func refreshAuthorizationStatus() async -> UNAuthorizationStatus {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
        return settings.authorizationStatus
    }

    private func isAuthorized(_ status: UNAuthorizationStatus) -> Bool {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined, .denied:
            return false
        @unknown default:
            return false
        }
    }

    private func ensureAuthorization() async throws {
        if authorizationStatus == .notDetermined {
            try await requestAuthorization()
        }

        let status = await refreshAuthorizationStatus()
        guard isAuthorized(status) else {
            throw NotificationError.authorizationDenied
        }
    }
    
    // MARK: - CRUD Operations
    
    @discardableResult
    func addNotification(
        title: String,
        body: String = "",
        scheduledDate: Date,
        isRecurring: Bool = false,
        recurrenceType: NotificationItem.RecurrenceType? = nil,
        categoryID: UUID? = nil
    ) async throws -> NotificationItem {
        try await ensureAuthorization()
        
        let notification = NotificationItem(
            title: title,
            body: body,
            scheduledDate: scheduledDate,
            isRecurring: isRecurring,
            recurrenceType: recurrenceType,
            categoryID: categoryID
        )
        
        try await scheduleNotification(notification)
        
        notifications.append(notification)
        saveNotifications()
        return notification
    }
    
    func updateNotification(_ notification: NotificationItem, title: String, body: String, scheduledDate: Date) async throws {
        guard let index = notifications.firstIndex(where: { $0.id == notification.id }) else { return }
        
        var updated = notifications[index]
        updated.title = title
        updated.body = body
        updated.scheduledDate = scheduledDate
        
        if updated.isEnabled {
            center.removePendingNotificationRequests(withIdentifiers: requestIdentifiers(for: notification))
            do {
                try await scheduleNotification(updated)
            } catch {
                try? await scheduleNotification(notification)
                throw error
            }
        }
        
        notifications[index] = updated
        saveNotifications()
    }
    
    func toggleNotification(_ notification: NotificationItem) async throws {
        guard let index = notifications.firstIndex(where: { $0.id == notification.id }) else { return }
        
        var updated = notifications[index]
        updated.isEnabled.toggle()
        
        if updated.isEnabled {
            try await scheduleNotification(updated)
        } else {
            center.removePendingNotificationRequests(withIdentifiers: requestIdentifiers(for: notification))
        }
        
        notifications[index] = updated
        saveNotifications()
    }
    
    func deleteNotification(_ notification: NotificationItem) {
        center.removePendingNotificationRequests(withIdentifiers: requestIdentifiers(for: notification))
        notifications.removeAll { $0.id == notification.id }
        saveNotifications()
    }
    
    func deleteAllNotifications() {
        center.removeAllPendingNotificationRequests()
        notifications.removeAll()
        saveNotifications()
    }
    
    // MARK: - Scheduling
    
    private func scheduleNotification(_ notification: NotificationItem) async throws {
        guard notification.isEnabled else { return }
        try await ensureAuthorization()
        
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.categoryIdentifier = "CLOUDED_NOTIFICATION"
        
        // Create trigger
        let trigger: UNNotificationTrigger
        
        if notification.isRecurring, let type = notification.recurrenceType {
            let calendar = Calendar.current
            var dateComponents = calendar.dateComponents([.hour, .minute], from: notification.scheduledDate)
            
            switch type {
            case .daily:
                // Trigger daily at the specified time
                trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
                
            case .weekly:
                dateComponents.weekday = calendar.component(.weekday, from: notification.scheduledDate)
                trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
                
            case .monthly:
                dateComponents.day = calendar.component(.day, from: notification.scheduledDate)
                trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
                
            case .weekdays:
                // Schedule for each weekday (Mon-Fri)
                // Note: We'll schedule 5 separate notifications
                for weekday in 2...6 { // 2 = Monday, 6 = Friday
                    var components = dateComponents
                    components.weekday = weekday
                    let weekdayTrigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
                    let request = UNNotificationRequest(
                        identifier: "\(notification.id.uuidString)_\(weekday)",
                        content: content,
                        trigger: weekdayTrigger
                    )
                    do {
                        try await center.add(request)
                    } catch {
                        throw normalizedSchedulingError(error)
                    }
                }
                return // Early return since we handled it specially
            }
        } else {
            // One-time notification
            let timeInterval = notification.scheduledDate.timeIntervalSinceNow
            guard timeInterval > 0 else {
                throw NotificationError.dateInPast
            }
            trigger = UNTimeIntervalNotificationTrigger(timeInterval: timeInterval, repeats: false)
        }
        
        let request = UNNotificationRequest(
            identifier: notification.id.uuidString,
            content: content,
            trigger: trigger
        )
        
        do {
            try await center.add(request)
        } catch {
            throw normalizedSchedulingError(error)
        }
    }

    private func requestIdentifiers(for notification: NotificationItem) -> [String] {
        if notification.isRecurring, notification.recurrenceType == .weekdays {
            return (2...6).map { "\(notification.id.uuidString)_\($0)" }
        }
        return [notification.id.uuidString]
    }

    private func normalizedSchedulingError(_ error: Error) -> NotificationError {
        let nsError = error as NSError
        if nsError.domain == UNErrorDomain, nsError.code == 1 {
            return .authorizationDenied
        }
        return .schedulingFailed(error.localizedDescription)
    }
    
    // MARK: - Persistence
    
    private func saveNotifications() {
        if let encoded = try? JSONEncoder().encode(notifications) {
            UserDefaults.standard.set(encoded, forKey: "clouded_notifications")
        }
    }
    
    private func loadNotifications() {
        guard let data = UserDefaults.standard.data(forKey: "clouded_notifications"),
              let decoded = try? JSONDecoder().decode([NotificationItem].self, from: data) else {
            return
        }
        notifications = decoded
        
        // Reschedule all enabled notifications
        Task { @MainActor in
            var changed = false
            for notification in notifications where notification.isEnabled {
                do {
                    try await scheduleNotification(notification)
                } catch NotificationError.dateInPast {
                    if let index = notifications.firstIndex(where: { $0.id == notification.id }) {
                        notifications[index].isEnabled = false
                        changed = true
                    }
                } catch {
                    // Keep the saved reminder visible; the create/update paths surface scheduling errors.
                }
            }
            if changed {
                saveNotifications()
            }
        }
    }
    
    // MARK: - Timer for UI updates
    
    private func startCheckingTimer() {
        // Update UI every minute to refresh "time until" labels
        checkTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.objectWillChange.send()
        }
    }
    
    // MARK: - Helpers
    
    func getPendingNotifications() async -> [UNNotificationRequest] {
        await center.pendingNotificationRequests()
    }
    
    enum NotificationError: Error, LocalizedError {
        case authorizationDenied
        case dateInPast
        case schedulingFailed(String)
        
        var errorDescription: String? {
            switch self {
            case .authorizationDenied:
                return "Notifications are blocked for Clouded. Enable them in System Settings > Notifications, then try again."
            case .dateInPast:
                return "Cannot schedule notification for a date in the past."
            case .schedulingFailed(let message):
                return "Could not schedule the notification: \(message)"
            }
        }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension NotificationManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        // Show notification even when app is in foreground
        completionHandler([.banner, .sound, .badge])
    }
    
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        // Handle notification tap
        let notificationID = response.notification.request.identifier
        
        Task { @MainActor in
            // You can add custom actions here, like opening the app to a specific view
            print("Notification tapped: \(notificationID)")
        }
        
        completionHandler()
    }
}
