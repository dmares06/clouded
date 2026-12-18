import Foundation

/// The focus timer as the app last saved it. The app writes it to the App Group's defaults and the
/// Up Next widget reads it back to show a countdown.
struct FocusTimerState: Equatable {
    enum Phase: String, Codable {
        case idle, running, paused
    }

    var phase: Phase
    var isBreak: Bool
    /// When a running session ends.
    var endDate: Date?
    /// Seconds left while paused.
    var pausedRemaining: Int?
    /// Full length of the current session, so a ring can show how much of it is left.
    var sessionSeconds: Int
    var title: String

    enum Keys {
        static let phase = "focus_phase"
        static let isBreak = "focus_is_break"
        static let endDate = "focus_end_date"
        static let paused = "focus_paused_remaining"
        static let sessionSeconds = "focus_session_seconds"
        static let title = "focus_title"
        static let minutes = "focus_minutes"
        static let taskID = "focus_task_id"
    }

    static let idle = FocusTimerState(phase: .idle, isBreak: false, endDate: nil, pausedRemaining: nil, sessionSeconds: 0, title: "")

    static func load(from defaults: UserDefaults) -> FocusTimerState {
        let end = defaults.double(forKey: Keys.endDate)
        let paused = defaults.integer(forKey: Keys.paused)
        return FocusTimerState(
            phase: defaults.string(forKey: Keys.phase).flatMap(Phase.init(rawValue:)) ?? .idle,
            isBreak: defaults.bool(forKey: Keys.isBreak),
            endDate: end > 0 ? Date(timeIntervalSince1970: end) : nil,
            pausedRemaining: paused > 0 ? paused : nil,
            sessionSeconds: defaults.integer(forKey: Keys.sessionSeconds),
            title: defaults.string(forKey: Keys.title) ?? ""
        )
    }

    func save(to defaults: UserDefaults) {
        defaults.set(phase.rawValue, forKey: Keys.phase)
        defaults.set(isBreak, forKey: Keys.isBreak)
        defaults.set(endDate?.timeIntervalSince1970, forKey: Keys.endDate)
        defaults.set(pausedRemaining, forKey: Keys.paused)
        defaults.set(sessionSeconds, forKey: Keys.sessionSeconds)
        defaults.set(title, forKey: Keys.title)
    }

    /// Counting down or paused at `date`. A run whose end has passed is over, even before the app
    /// has been opened to record it.
    func isActive(at date: Date) -> Bool {
        switch phase {
        case .idle: return false
        case .paused: return true
        case .running: return (endDate ?? .distantPast) > date
        }
    }

    /// Seconds left at `date`.
    func remaining(at date: Date) -> Int {
        switch phase {
        case .idle: return 0
        case .paused: return pausedRemaining ?? 0
        case .running: return max(0, Int((endDate ?? date).timeIntervalSince(date).rounded(.up)))
        }
    }

    /// Share of the session still to go, from 1 at the start to 0 at the end.
    func fractionRemaining(at date: Date) -> Double {
        guard sessionSeconds > 0 else { return 0 }
        return min(1, max(0, Double(remaining(at: date)) / Double(sessionSeconds)))
    }

    /// Whole minutes left at `date`, rounded down to match an "mm:ss" countdown.
    func minutesRemaining(at date: Date) -> Int {
        remaining(at: date) / 60
    }

    var displayTitle: String {
        if isBreak { return "Break" }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Focus" : trimmed
    }
}
