import SwiftUI

struct UniversalCaptureView: View {
    @ObservedObject var dataStore: DataStore
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var notificationManager: NotificationManager
    @ObservedObject var pomodoroTimer: PomodoroTimer
    @StateObject private var speechManager = SpeechManager()

    @State private var text = ""
    @State private var feedback = "Capture anything"
    @State private var selectedKind: QuickCaptureIntent.Kind?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CloudTheme.gradient)
                    .frame(width: 28, height: 28)
                    .background(CloudTheme.surfaceBlue)
                    .clipShape(Circle())

                Button {
                    handleMicTap()
                } label: {
                    Image(systemName: speechManager.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(speechManager.isRecording ? Color.red : CloudTheme.accentBlue)
                        .frame(width: 24, height: 24)
                        .background(speechManager.isRecording ? Color.red.opacity(0.12) : CloudTheme.surfaceBlue)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help(speechManager.isRecording ? "Stop voice capture" : "Speak a capture")

                TextField(capturePlaceholder, text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .focused($isFocused)
                    .onSubmit(runCapture)

                Text(feedback)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .lineLimit(1)
                    .frame(width: 112, alignment: .trailing)

                Button(action: runCapture) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? CloudTheme.textSecondary : CloudTheme.accentBlue)
                }
                .buttonStyle(.plain)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            captureChips
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isFocused ? CloudTheme.accentBlue.opacity(0.45) : CloudTheme.borderBlue, lineWidth: 1)
        )
        .onAppear {
            speechManager.onTranscriptReady = { spokenText in
                runCapture(spokenText)
            }
        }
    }

    private var capturePlaceholder: String {
        switch selectedKind {
        case .task:
            return "Type the task..."
        case .note:
            return "Type the note..."
        case .project:
            return "Name the project..."
        case .goal:
            return "Type the goal..."
        case .reminder:
            return "Type what to remind you about..."
        default:
            return "Task, note, reminder, project, goal, or focus..."
        }
    }

    private var captureChips: some View {
        HStack(spacing: 5) {
            captureChip("Task", icon: "checkmark.circle", kind: .task)
            captureChip("Note", icon: "note.text", kind: .note)
            captureChip("Project", icon: "folder.fill", kind: .project)
            captureChip("Goal", icon: "target", kind: .goal)
            captureChip("Reminder", icon: "bell", kind: .reminder)
            if selectedKind != nil {
                Button {
                    selectedKind = nil
                    feedback = "Capture anything"
                    isFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(CloudTheme.textSecondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .help("Clear capture tag")
            }
        }
        .padding(.leading, 36)
    }

    private func captureChip(_ label: String, icon: String, kind: QuickCaptureIntent.Kind) -> some View {
        let isSelected = selectedKind == kind
        return Button {
            selectedKind = kind
            feedback = "\(label) mode"
            isFocused = true
        } label: {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 8, weight: .semibold))
                Text(label)
                    .font(.system(size: 8, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? CloudTheme.textOnAccent : CloudTheme.accentBlue)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(isSelected ? CloudTheme.accentBlue : CloudTheme.surfaceBlue.opacity(0.8))
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Capture as \(label.lowercased())")
    }

    private func handleMicTap() {
        if !speechManager.isAuthorized {
            speechManager.requestPermission(startRecordingAfterAuthorization: true)
        } else {
            speechManager.toggleRecording()
            feedback = speechManager.isRecording ? "Listening..." : feedback
        }
    }

    private func runCapture() {
        runCapture(text)
    }

    private func runCapture(_ rawText: String) {
        text = rawText
        let parsedIntent = QuickCaptureParser.parse(rawText)
        let intent = selectedKind.map { parsedIntent.withKind($0) } ?? parsedIntent
        guard !intent.title.isEmpty else { return }

        switch intent.kind {
        case .task:
            if let project = projectTarget(for: intent) {
                if let projectTask = dataStore.addTaskToProject(project.id, title: intent.title),
                   let date = intent.scheduledDate {
                    dataStore.setProjectTaskDueDate(project.id, taskID: projectTask.id, date: date, calendarManager: calendarManager)
                }
                if intent.wantsNotification {
                    scheduleNotification(for: intent, body: "Project task in \(project.name)", success: "Added + reminder", failure: "Added, needs permission")
                } else {
                    finish(intent.scheduledDate == nil ? "Added to \(project.name)" : "\(project.name) check-in")
                }
                return
            }

            let categoryID = intent.tags.first.flatMap { dataStore.categoryID(forTag: $0) }
            if let task = dataStore.addTodo(title: intent.title, categoryID: categoryID), let date = intent.scheduledDate {
                dataStore.setTaskDueDate(task, date: date, calendarManager: calendarManager)
            }
            if intent.wantsNotification {
                scheduleNotification(for: intent, body: "Captured from Clouded task", success: "Task + reminder", failure: "Task saved, needs permission")
            } else {
                finish(intent.tags.isEmpty ? "Task added" : "#\(intent.tags[0]) added")
            }
        case .note:
            dataStore.addNote(content: noteContent(for: intent))
            if intent.wantsNotification {
                scheduleNotification(for: intent, body: "Captured from Clouded note", success: "Note + reminder", failure: "Note saved, needs permission")
            } else {
                finish(intent.projectReference == nil ? "Note saved" : "Project note")
            }
        case .project:
            dataStore.addProject(name: intent.title)
            if intent.wantsNotification {
                scheduleNotification(for: intent, body: "Captured from Clouded project", success: "Project + reminder", failure: "Project saved, needs permission")
            } else {
                finish("Project added")
            }
        case .goal:
            dataStore.addGoal(title: intent.title)
            if intent.wantsNotification {
                scheduleNotification(for: intent, body: "Captured from Clouded goal", success: "Goal + reminder", failure: "Goal saved, needs permission")
            } else {
                finish("Goal added")
            }
        case .brainDump:
            dataStore.addBrainDump(rawText: intent.title)
            finish("Dump saved")
        case .focus:
            pomodoroTimer.startFocus(on: intent.title)
            finish("Focus started")
        case .reminder:
            dataStore.addNote(content: reminderNoteContent(for: intent))
            scheduleNotification(for: intent, body: "Captured from Clouded reminder", success: "Reminder saved", failure: "Saved, needs permission") {
                if let project = projectTarget(for: intent) {
                    dataStore.addTaskToProject(project.id, title: intent.title)
                }
            }
        }
    }

    private func projectTarget(for intent: QuickCaptureIntent) -> Project? {
        guard let reference = intent.projectReference else { return nil }
        return dataStore.project(matching: reference)
    }

    private func noteContent(for intent: QuickCaptureIntent) -> String {
        var parts: [String] = []
        if let projectReference = intent.projectReference {
            parts.append("@\(projectReference)")
        }
        parts.append(contentsOf: intent.tags.map { "#\($0)" })
        parts.append(intent.title)
        return parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func reminderNoteContent(for intent: QuickCaptureIntent) -> String {
        "[Reminder] \(noteContent(for: intent))"
    }

    private func scheduleNotification(
        for intent: QuickCaptureIntent,
        body: String,
        success: String,
        failure: String,
        beforeFinish: (() -> Void)? = nil
    ) {
        let date = intent.scheduledDate ?? Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date().addingTimeInterval(3600)
        Task { @MainActor in
            do {
                try await notificationManager.addNotification(title: intent.title, body: body, scheduledDate: date)
                beforeFinish?()
                finish(success)
            } catch {
                beforeFinish?()
                finish(failure)
            }
        }
    }

    private func finish(_ message: String) {
        feedback = message
        text = ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if text.isEmpty {
                feedback = "Capture anything"
            }
        }
    }
}

private struct QuickCaptureIntent {
    enum Kind {
        case task
        case note
        case project
        case goal
        case brainDump
        case focus
        case reminder
    }

    let kind: Kind
    let title: String
    let scheduledDate: Date?
    let projectReference: String?
    let tags: [String]
    let wantsNotification: Bool

    func withKind(_ newKind: Kind) -> QuickCaptureIntent {
        QuickCaptureIntent(
            kind: newKind,
            title: title,
            scheduledDate: scheduledDate,
            projectReference: projectReference,
            tags: tags,
            wantsNotification: wantsNotification || newKind == .reminder
        )
    }
}

private enum QuickCaptureParser {
    static func parse(_ raw: String) -> QuickCaptureIntent {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let routing = routingTokens(from: trimmed)
        let routedText = routing.cleanedText
        let lower = routedText.lowercased()
        let date = inferredDate(from: lower)
        let wantsNotification = notificationRequested(in: lower)

        if let title = value(afterAnyPrefix: ["note:", "n:"], in: routedText) {
            return intent(.note, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyPrefix: ["project:", "folder:", "p:"], in: routedText) {
            return intent(.project, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyPrefix: ["goal:", "g:"], in: routedText) {
            return intent(.goal, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyPrefix: ["brain:", "dump:", "braindump:"], in: routedText) {
            return intent(.brainDump, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyPrefix: ["focus:", "focus on:"], in: routedText) {
            return intent(.focus, title: cleanCaptureWords(title), date: nil, routing: routing, wantsNotification: false)
        }

        if let title = value(afterAnyCommand: ["add a note", "add note", "create a note", "create note", "new note", "notes", "note"], in: routedText) {
            return intent(.note, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyCommand: ["add a folder", "add folder", "create a folder", "create folder", "new folder", "folder", "add a project", "add project", "create a project", "create project", "new project", "project"], in: routedText) {
            return intent(.project, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyCommand: ["add a goal", "add goal", "create a goal", "create goal", "new goal", "goal"], in: routedText) {
            return intent(.goal, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyCommand: ["add a task", "add task", "create a task", "create task", "new task", "todo", "task"], in: routedText) {
            return intent(.task, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }
        if let title = value(afterAnyCommand: ["brain dump", "dump"], in: routedText) {
            return intent(.brainDump, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: wantsNotification)
        }

        if lower.hasPrefix("remind me to ") {
            return intent(.reminder, title: cleanCaptureWords(String(routedText.dropFirst(13))), date: date, routing: routing, wantsNotification: true)
        }
        if lower.hasPrefix("remind me ") {
            return intent(.reminder, title: cleanCaptureWords(String(routedText.dropFirst(10))), date: date, routing: routing, wantsNotification: true)
        }
        if lower.hasPrefix("reminder ") {
            return intent(.reminder, title: cleanCaptureWords(String(routedText.dropFirst(9))), date: date, routing: routing, wantsNotification: true)
        }
        if lower.hasPrefix("notification ") {
            return intent(.reminder, title: cleanCaptureWords(String(routedText.dropFirst(13))), date: date, routing: routing, wantsNotification: true)
        }
        if let title = value(afterAnyCommand: ["notify me to", "notify me", "remind me to", "remind me", "send notification", "set notification", "create notification", "add notification", "notification", "reminder"], in: routedText) {
            return intent(.reminder, title: cleanCaptureWords(title), date: date, routing: routing, wantsNotification: true)
        }
        if lower.hasPrefix("focus ") {
            return intent(.focus, title: cleanCaptureWords(String(routedText.dropFirst(6))), date: nil, routing: routing, wantsNotification: false)
        }

        return intent(.task, title: cleanCaptureWords(routedText), date: date, routing: routing, wantsNotification: wantsNotification)
    }

    private struct RoutingTokens {
        let cleanedText: String
        let projectReference: String?
        let tags: [String]
    }

    private static func intent(
        _ kind: QuickCaptureIntent.Kind,
        title: String,
        date: Date?,
        routing: RoutingTokens,
        wantsNotification: Bool
    ) -> QuickCaptureIntent {
        QuickCaptureIntent(
            kind: kind,
            title: title,
            scheduledDate: date,
            projectReference: routing.projectReference,
            tags: routing.tags,
            wantsNotification: kind == .reminder || wantsNotification
        )
    }

    private static func routingTokens(from text: String) -> RoutingTokens {
        var cleaned = text
        let project = firstMatch(#"@([A-Za-z0-9][A-Za-z0-9 _-]{0,32})"#, in: text)
        let tags = allMatches(#"#([A-Za-z0-9][A-Za-z0-9_-]{0,24})"#, in: text)

        if let project {
            cleaned = cleaned.replacingOccurrences(of: "@\(project)", with: "")
        }
        for tag in tags {
            cleaned = cleaned.replacingOccurrences(of: "#\(tag)", with: "")
        }

        return RoutingTokens(
            cleanedText: cleaned.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines),
            projectReference: project.map { cleanCaptureWords($0) },
            tags: tags
        )
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else {
            return nil
        }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func allMatches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range(at: 1), in: text) else { return nil }
            return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func value(afterAnyPrefix prefixes: [String], in text: String) -> String? {
        let lower = text.lowercased()
        for prefix in prefixes where lower.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    private static func value(afterAnyCommand commands: [String], in text: String) -> String? {
        let lower = text.lowercased()
        for command in commands.sorted(by: { $0.count > $1.count }) {
            if lower == command {
                return ""
            }
            for separator in [" ", ":", " - ", "-"] {
                let prefix = command + separator
                if lower.hasPrefix(prefix) {
                    return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        return nil
    }

    private static func cleanCaptureWords(_ text: String) -> String {
        var cleaned = cleanDateWords(text)
        let patterns = [
            #"(?i)\b(and\s+)?(send|set|create|add)?\s*(me\s+)?(a\s+)?(notification|reminder)\b"#,
            #"(?i)\bnotify\s+me(\s+to)?\b"#,
            #"(?i)\bremind\s+me(\s+to)?\b"#,
            #"(?i)^\s*(to|for)\s+"#,
            #"(?i)\s+\b(and|to|for)\b\s*$"#
        ]
        for pattern in patterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        return normalizedSpaces(cleaned)
    }

    private static func cleanDateWords(_ text: String) -> String {
        var cleaned = text
        let patterns = [
            #"(?i)\b(today|tomorrow|tonight|this afternoon|this evening|next week)\b"#,
            #"(?i)\bat\s+\d{1,2}(:\d{2})?\s*(am|pm)?\b"#,
            #"(?i)\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b"#
        ]
        for pattern in patterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return normalizedSpaces(cleaned)
    }

    private static func normalizedSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func notificationRequested(in text: String) -> Bool {
        text.range(of: #"\b(notification|reminder|notify|notify me|remind me)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func inferredDate(from text: String) -> Date? {
        let calendar = Calendar.current
        let now = Date()
        let base: Date
        let explicitTime = timeTarget(in: text)

        if text.contains("tomorrow") {
            base = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        } else if text.contains("next week") {
            base = calendar.date(byAdding: .day, value: 7, to: now) ?? now
        } else if let weekday = weekdayTarget(in: text) {
            base = nextDate(for: weekday, from: now)
        } else if text.contains("today") || text.contains("tonight") || text.contains("this afternoon") || text.contains("this evening") {
            base = now
        } else if explicitTime != nil {
            base = now
        } else {
            return nil
        }

        let hourMinute = explicitTime ?? defaultTime(for: text)
        guard let candidate = calendar.date(
            bySettingHour: hourMinute.hour,
            minute: hourMinute.minute,
            second: 0,
            of: base
        ) else {
            return nil
        }

        if explicitTime != nil && candidate <= now && !text.contains("today") {
            return calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return candidate
    }

    private static func defaultTime(for text: String) -> (hour: Int, minute: Int) {
        if text.contains("tonight") || text.contains("evening") {
            return (20, 0)
        }
        if text.contains("afternoon") {
            return (14, 0)
        }
        return (9, 0)
    }

    private static func timeTarget(in text: String) -> (hour: Int, minute: Int)? {
        let pattern = #"(?i)\bat\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let hourRange = Range(match.range(at: 1), in: text),
              var hour = Int(text[hourRange])
        else {
            return nil
        }

        var minute = 0
        if let minuteRange = Range(match.range(at: 2), in: text) {
            minute = Int(text[minuteRange]) ?? 0
        }
        if let markerRange = Range(match.range(at: 3), in: text) {
            let marker = text[markerRange].lowercased()
            if marker == "pm" && hour < 12 { hour += 12 }
            if marker == "am" && hour == 12 { hour = 0 }
        }
        return (min(max(hour, 0), 23), min(max(minute, 0), 59))
    }

    private static func weekdayTarget(in text: String) -> Int? {
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        for (index, name) in names.enumerated() where text.contains(name) {
            return index + 1
        }
        return nil
    }

    private static func nextDate(for weekday: Int, from date: Date) -> Date {
        let calendar = Calendar.current
        let today = calendar.component(.weekday, from: date)
        let daysAhead = (weekday - today + 7) % 7
        return calendar.date(byAdding: .day, value: daysAhead == 0 ? 7 : daysAhead, to: date) ?? date
    }
}
