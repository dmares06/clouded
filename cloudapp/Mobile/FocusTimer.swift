import ActivityKit
import Foundation
import os.log
import UserNotifications

private let logger = Logger(subsystem: "com.clouded.app", category: "FocusTimer")

/// Pomodoro-style focus timer. The end time is stored rather than counted down, so the timer keeps
/// running while the app is closed; a Live Activity and a local notification show it outside the app.
@MainActor
final class FocusTimer: ObservableObject {
    enum Phase: String, Codable {
        case idle, running, paused
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isBreak = false
    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: Int?
    @Published var focusTitle: String {
        didSet { defaults.set(focusTitle, forKey: Keys.title) }
    }
    @Published var focusMinutes: Int {
        didSet { defaults.set(focusMinutes, forKey: Keys.minutes) }
    }
    /// The task this session is for. Its finished minutes are logged against that task.
    @Published var focusTaskID: UUID? {
        didSet { defaults.set(focusTaskID?.uuidString, forKey: Keys.taskID) }
    }

    let breakMinutes = 5

    private let dataStore: DataStore
    private let defaults = StorageLocation.sharedDefaults
    private var completionTimer: Timer?
    private static let notificationID = "clouded.focus.finished"

    private enum Keys {
        static let phase = "focus_phase"
        static let isBreak = "focus_is_break"
        static let endDate = "focus_end_date"
        static let paused = "focus_paused_remaining"
        static let title = "focus_title"
        static let minutes = "focus_minutes"
        static let taskID = "focus_task_id"
    }

    init(dataStore: DataStore) {
        self.dataStore = dataStore
        focusTitle = defaults.string(forKey: Keys.title) ?? ""
        let savedMinutes = defaults.integer(forKey: Keys.minutes)
        focusMinutes = savedMinutes > 0 ? savedMinutes : 25
        focusTaskID = defaults.string(forKey: Keys.taskID).flatMap(UUID.init(uuidString:))
        restore()
    }

    var sessionMinutes: Int { isBreak ? breakMinutes : focusMinutes }

    /// Seconds left at `date`.
    func remaining(at date: Date = Date()) -> Int {
        switch phase {
        case .idle: return sessionMinutes * 60
        case .paused: return pausedRemaining ?? sessionMinutes * 60
        case .running: return max(0, Int((endDate ?? date).timeIntervalSince(date).rounded(.up)))
        }
    }

    func progress(at date: Date = Date()) -> Double {
        let total = Double(sessionMinutes * 60)
        return total == 0 ? 0 : 1 - Double(remaining(at: date)) / total
    }

    // MARK: - Controls

    func start() {
        begin(replacingLiveActivity: false)
    }

    /// Starts a fresh focus session on `task`, replacing whatever was running.
    func start(task: TodoItem) {
        cancelCompletion()
        isBreak = false
        phase = .idle
        pausedRemaining = nil
        focusTitle = task.title
        focusTaskID = task.id
        begin(replacingLiveActivity: true)
    }

    /// Points the next session at `task`, or at nothing in particular.
    func selectTask(_ task: TodoItem?) {
        focusTaskID = task?.id
        if let task { focusTitle = task.title }
    }

    private func begin(replacingLiveActivity: Bool) {
        // Don't keep logging time to a task that has since been finished or deleted.
        if let focusTaskID, !dataStore.todos.contains(where: { $0.id == focusTaskID && !$0.isCompleted }) {
            self.focusTaskID = nil
        }
        let seconds = phase == .paused ? (pausedRemaining ?? sessionMinutes * 60) : sessionMinutes * 60
        let end = Date().addingTimeInterval(TimeInterval(seconds))
        phase = .running
        endDate = end
        pausedRemaining = nil
        persist()
        scheduleCompletion(at: end)
        Task {
            // A Live Activity's title is fixed when it starts, so a new task needs a new activity.
            if replacingLiveActivity { await endLiveActivity() }
            await updateLiveActivity()
        }
    }

    func pause() {
        guard phase == .running else { return }
        pausedRemaining = remaining()
        phase = .paused
        endDate = nil
        persist()
        cancelCompletion()
        Task { await updateLiveActivity() }
    }

    /// Stops the current session without recording it.
    func reset() {
        phase = .idle
        endDate = nil
        pausedRemaining = nil
        persist()
        cancelCompletion()
        Task { await endLiveActivity() }
    }

    /// Switches between focus and break without recording anything.
    func switchMode() {
        reset()
        isBreak.toggle()
        persist()
    }

    /// Finishes the session if its end time has passed, e.g. after the app comes back to the foreground.
    func refresh() {
        guard phase == .running, let endDate, endDate <= Date() else { return }
        complete()
    }

    // MARK: - Completion

    private func complete() {
        if !isBreak {
            dataStore.recordFocusSession(minutes: focusMinutes)
            if let focusTaskID {
                dataStore.addFocusMinutes(focusMinutes, toTask: focusTaskID)
            }
        }
        cancelCompletion()
        phase = .idle
        endDate = nil
        pausedRemaining = nil
        isBreak.toggle()
        persist()
        Task { await endLiveActivity() }
    }

    private func scheduleCompletion(at end: Date) {
        completionTimer?.invalidate()
        completionTimer = Timer.scheduledTimer(withTimeInterval: max(0, end.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        Task { await scheduleNotification(at: end) }
    }

    private func cancelCompletion() {
        completionTimer?.invalidate()
        completionTimer = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.notificationID])
    }

    private func scheduleNotification(at end: Date) async {
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
            let content = UNMutableNotificationContent()
            content.title = isBreak ? "Break's over" : "Focus session done"
            content.body = isBreak ? "Ready for the next focus session?" : "Nice work. Time for a \(breakMinutes)-minute break."
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
            try await center.add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: trigger))
        } catch {
            logger.error("Could not schedule focus notification: \(error.localizedDescription)")
        }
    }

    // MARK: - Live Activity

    private var currentActivity: Activity<FocusActivityAttributes>? {
        Activity<FocusActivityAttributes>.activities.first
    }

    private func updateLiveActivity() async {
        let state = FocusActivityAttributes.ContentState(
            endDate: endDate ?? Date().addingTimeInterval(TimeInterval(pausedRemaining ?? 0)),
            isBreak: isBreak,
            pausedRemaining: phase == .paused ? pausedRemaining : nil
        )
        let content = ActivityContent(state: state, staleDate: endDate)

        if let activity = currentActivity {
            await activity.update(content)
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let title = focusTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let attributes = FocusActivityAttributes(
            focusTitle: isBreak ? "Break" : (title.isEmpty ? "Focus" : title),
            sessionMinutes: sessionMinutes
        )
        do {
            _ = try Activity.request(attributes: attributes, content: content)
        } catch {
            logger.error("Could not start Live Activity: \(error.localizedDescription)")
        }
    }

    private func endLiveActivity() async {
        for activity in Activity<FocusActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    // MARK: - Persistence

    private func persist() {
        defaults.set(phase.rawValue, forKey: Keys.phase)
        defaults.set(isBreak, forKey: Keys.isBreak)
        defaults.set(endDate?.timeIntervalSince1970, forKey: Keys.endDate)
        defaults.set(pausedRemaining, forKey: Keys.paused)
    }

    private func restore() {
        phase = defaults.string(forKey: Keys.phase).flatMap(Phase.init(rawValue:)) ?? .idle
        isBreak = defaults.bool(forKey: Keys.isBreak)
        let end = defaults.double(forKey: Keys.endDate)
        endDate = end > 0 ? Date(timeIntervalSince1970: end) : nil
        let paused = defaults.integer(forKey: Keys.paused)
        pausedRemaining = paused > 0 ? paused : nil

        if phase == .running, let endDate {
            if endDate <= Date() {
                complete()
            } else {
                completionTimer = Timer.scheduledTimer(withTimeInterval: endDate.timeIntervalSinceNow, repeats: false) { [weak self] _ in
                    Task { @MainActor in self?.refresh() }
                }
            }
        }
    }
}
