import Foundation

struct MonthlyStats: Codable, Equatable {
    let monthKey: String // "2026-03"
    var tasksCompleted: Int
    var tasksCreated: Int
    var notesCreated: Int
    var projectsCreated: Int
    var brainDumpsRecorded: Int
    var focusSessionsCompleted: Int
    var focusMinutes: Int
    var goalsCreated: Int
    var goalsCompleted: Int

    init(monthKey: String) {
        self.monthKey = monthKey
        self.tasksCompleted = 0
        self.tasksCreated = 0
        self.notesCreated = 0
        self.projectsCreated = 0
        self.brainDumpsRecorded = 0
        self.focusSessionsCompleted = 0
        self.focusMinutes = 0
        self.goalsCreated = 0
        self.goalsCompleted = 0
    }

    // Custom decoding for backward compatibility
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        monthKey = try container.decode(String.self, forKey: .monthKey)
        tasksCompleted = try container.decode(Int.self, forKey: .tasksCompleted)
        tasksCreated = try container.decode(Int.self, forKey: .tasksCreated)
        notesCreated = try container.decode(Int.self, forKey: .notesCreated)
        projectsCreated = try container.decode(Int.self, forKey: .projectsCreated)
        brainDumpsRecorded = try container.decode(Int.self, forKey: .brainDumpsRecorded)
        focusSessionsCompleted = try container.decode(Int.self, forKey: .focusSessionsCompleted)
        focusMinutes = try container.decode(Int.self, forKey: .focusMinutes)
        goalsCreated = try container.decodeIfPresent(Int.self, forKey: .goalsCreated) ?? 0
        goalsCompleted = try container.decodeIfPresent(Int.self, forKey: .goalsCompleted) ?? 0
    }

    static var currentMonthKey: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: Date())
    }

    var displayMonth: String {
        let parts = monthKey.split(separator: "-")
        guard parts.count == 2,
              let monthNum = Int(parts[1]) else { return monthKey }
        let months = ["", "January", "February", "March", "April", "May", "June",
                      "July", "August", "September", "October", "November", "December"]
        let year = String(parts[0])
        return monthNum >= 1 && monthNum <= 12 ? "\(months[monthNum]) \(year)" : monthKey
    }

    /// Field-by-field sum, used to combine the same month from several devices.
    func adding(_ other: MonthlyStats) -> MonthlyStats {
        var sum = self
        sum.tasksCompleted += other.tasksCompleted
        sum.tasksCreated += other.tasksCreated
        sum.notesCreated += other.notesCreated
        sum.projectsCreated += other.projectsCreated
        sum.brainDumpsRecorded += other.brainDumpsRecorded
        sum.focusSessionsCompleted += other.focusSessionsCompleted
        sum.focusMinutes += other.focusMinutes
        sum.goalsCreated += other.goalsCreated
        sum.goalsCompleted += other.goalsCompleted
        return sum
    }

    var totalActions: Int {
        tasksCompleted + notesCreated + projectsCreated + brainDumpsRecorded + focusSessionsCompleted + goalsCompleted
    }
}
