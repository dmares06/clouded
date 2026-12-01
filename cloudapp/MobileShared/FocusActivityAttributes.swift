import ActivityKit
import Foundation

/// Live Activity for the focus timer, shown on the Lock Screen and in the Dynamic Island.
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the current session ends. Views count down to it with `Text(timerInterval:)`, so it stays live.
        var endDate: Date
        var isBreak: Bool
        /// Remaining seconds while paused; `nil` while running.
        var pausedRemaining: Int?
    }

    var focusTitle: String
    var sessionMinutes: Int
}
