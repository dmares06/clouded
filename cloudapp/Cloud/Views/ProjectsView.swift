import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ProjectsView: View {
    @ObservedObject var dataStore: DataStore
    var calendarManager: CalendarManager?
    var notificationManager: NotificationManager?
    @State private var openProjectID: UUID?
    @State private var newProjectName = ""
    @State private var newTaskText = ""
    @State private var expandedTaskIDs: Set<UUID> = []
    @State private var editingTaskID: UUID?
    @State private var editTaskText = ""
    @State private var editingProjectID: UUID?
    @State private var editProjectName = ""
    @State private var schedulingTarget: ProjectTaskScheduleTarget?
    @State private var scheduleDate = Date().addingTimeInterval(3600)
    @State private var projectTaskErrorMessage: String?
    @FocusState private var projectInputFocused: Bool
    @FocusState private var taskInputFocused: Bool

    var body: some View {
        VStack(spacing: 8) {
            // Header
            HStack {
                if let projectID = openProjectID,
                   let project = dataStore.projects.first(where: { $0.id == projectID }) {
                    Button {
                        withAnimation(CloudTheme.springAnimation) {
                            openProjectID = nil
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 9, weight: .bold))
                            Text("Projects")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundStyle(CloudTheme.accentBlue)
                    }
                    .buttonStyle(.plain)

                    Text("/")
                        .font(.system(size: 10))
                        .foregroundStyle(CloudTheme.textSecondary)

                    if editingProjectID == project.id {
                        SubmitTextField(
                            placeholder: "Project name...",
                            text: $editProjectName,
                            font: .systemFont(ofSize: 10, weight: .bold),
                            textColor: .labelColor,
                            placeholderColor: .secondaryLabelColor,
                            minHeight: 18,
                            onSubmit: {
                                dataStore.renameProject(project, to: editProjectName)
                                editingProjectID = nil
                            }
                        )
                        .frame(maxWidth: .infinity)

                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(CloudTheme.checkGreen)
                            .onTapGesture {
                                dataStore.renameProject(project, to: editProjectName)
                                editingProjectID = nil
                            }
                    } else {
                        Text(project.name)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(CloudTheme.textPrimary)
                            .lineLimit(1)
                            .onTapGesture {
                                editingProjectID = project.id
                                editProjectName = project.name
                            }
                    }
                } else {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(CloudTheme.accentBlue)
                    Text("Projects")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(CloudTheme.accentBlue)
                }
                Spacer()
            }

            if let projectID = openProjectID,
               let project = dataStore.projects.first(where: { $0.id == projectID }) {
                projectDetailView(project)
            } else {
                projectListView
            }

            if let projectTaskErrorMessage {
                Text(projectTaskErrorMessage)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onTapGesture {
                        self.projectTaskErrorMessage = nil
                    }
            }
        }
        .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
            CloudDragPayload.load(from: providers) { payload in
                addDroppedProjectItem(payload)
            }
        }
    }

    // MARK: - Project List

    private var projectListView: some View {
        VStack(spacing: 6) {
            // Add project input
            HStack(spacing: 6) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 15))
                    .foregroundStyle(CloudTheme.gradient)

                TextField("Add a folder...", text: $newProjectName, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(1...4)
                    .focused($projectInputFocused)
                    .onSubmit { addProject() }

                if !newProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(CloudTheme.accentBlue)
                        .onTapGesture { addProject() }
                }
            }
            .padding(9)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(projectInputFocused ? CloudTheme.accentBlue : CloudTheme.borderBlue, lineWidth: 1)
            )
            .onTapGesture {
                projectInputFocused = true
            }

            if dataStore.projects.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 22))
                        .foregroundStyle(CloudTheme.gradient)
                    Text("No projects yet")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(CloudTheme.textPrimary)
                    Text("Add a folder above, then open it to type inside.")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(CloudTheme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(dataStore.projects) { project in
                            projectRow(project)
                        }
                    }
                }
            }
        }
    }

    private func projectRow(_ project: Project) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .font(.system(size: 14))
                .foregroundStyle(CloudTheme.accentBlue)

            VStack(alignment: .leading, spacing: 1) {
                Text(project.name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if project.activeCount > 0 {
                        Text("\(project.activeCount) active")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(CloudTheme.accentBlue)
                    }
                    if project.completedCount > 0 {
                        Text("\(project.completedCount) done")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(CloudTheme.checkGreen)
                    }
                    if project.totalCount == 0 {
                        Text("Empty")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(CloudTheme.textSecondary)
                    }
                }
            }

            Spacer()

            // Progress indicator
            if project.totalCount > 0 {
                let progress = CGFloat(project.completedCount) / CGFloat(project.totalCount)
                ZStack {
                    Circle()
                        .stroke(CloudTheme.surfaceBlue, lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(CloudTheme.checkGreen, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(CloudTheme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(CloudTheme.borderBlue, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(CloudTheme.springAnimation) {
                openProjectID = project.id
                newTaskText = ""
            }
        }
        .onDrag {
            CloudDragPayload(kind: .project, id: project.id, text: project.name).itemProvider
        }
    }

    // MARK: - Project Detail (tasks inside a project)

    private func projectDetailView(_ project: Project) -> some View {
        VStack(spacing: 6) {
            // Add task input
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(CloudTheme.gradient)

                TextField("Type inside \(project.name)...", text: $newTaskText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(1...4)
                    .focused($taskInputFocused)
                    .onSubmit { addTask(to: project) }

                if !newTaskText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(CloudTheme.accentBlue)
                        .onTapGesture { addTask(to: project) }
                }
            }
            .padding(9)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(taskInputFocused ? CloudTheme.accentBlue : CloudTheme.borderBlue, lineWidth: 1)
            )
            .onTapGesture {
                taskInputFocused = true
            }

            if project.tasks.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checklist")
                        .font(.system(size: 20))
                        .foregroundStyle(CloudTheme.gradient)
                    Text("No tasks yet")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CloudTheme.textPrimary)
                    Text("Type above or capture with @\(project.name).")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(CloudTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        let active = project.tasks.filter { !$0.isCompleted }
                        let completed = project.tasks.filter { $0.isCompleted }

                        ForEach(active) { task in
                            projectTaskRow(project: project, task: task, dimmed: false)
                        }

                        if !completed.isEmpty {
                            HStack {
                                Text("Completed")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(CloudTheme.textSecondary)
                                Spacer()
                            }
                            .padding(.top, 4)

                            ForEach(completed) { task in
                                projectTaskRow(project: project, task: task, dimmed: true)
                            }
                        }
                    }
                }

                // Summary
                HStack {
                    Text("\(project.activeCount) remaining")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(CloudTheme.textSecondary)
                    Spacer()
                }
            }
        }
    }

    private func projectTaskRow(project: Project, task: TodoItem, dimmed: Bool) -> some View {
        let isExpanded = expandedTaskIDs.contains(task.id)
        let isEditing = editingTaskID == task.id
        let bullets = parseBullets(from: task.title)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                // Checkbox
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(task.isCompleted ? CloudTheme.checkGreen : CloudTheme.accentBlue.opacity(0.5))
                    .onTapGesture {
                        withAnimation(CloudTheme.springAnimation) {
                            dataStore.toggleProjectTask(project.id, taskID: task.id)
                        }
                    }

                if isEditing {
                    SubmitTextField(
                        placeholder: "Edit task...",
                        text: $editTaskText,
                        font: .systemFont(ofSize: 13, weight: .medium),
                        textColor: .labelColor,
                        placeholderColor: .secondaryLabelColor,
                        minHeight: 22,
                        onSubmit: {
                            dataStore.updateProjectTask(project.id, taskID: task.id, title: editTaskText)
                            editingTaskID = nil
                        }
                    )
                    .frame(maxWidth: .infinity)

                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(CloudTheme.checkGreen)
                        .onTapGesture {
                            dataStore.updateProjectTask(project.id, taskID: task.id, title: editTaskText)
                            editingTaskID = nil
                        }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        if isExpanded {
                            Text(bullets.isEmpty ? task.title : bullets[0])
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(dimmed ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                                .strikethrough(task.isCompleted, color: CloudTheme.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(task.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(dimmed ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                                .strikethrough(task.isCompleted, color: CloudTheme.textSecondary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if isExpanded {
                            HStack(spacing: 4) {
                                Image(systemName: "pencil")
                                    .font(.system(size: 9, weight: .medium))
                                Text("Edit")
                                    .font(.system(size: 9, weight: .semibold))
                            }
                            .foregroundStyle(CloudTheme.accentBlue)
                            .padding(.top, 4)
                            .onTapGesture {
                                editingTaskID = task.id
                                editTaskText = task.title
                            }
                        }

                        if let dueDate = task.dueDate {
                            HStack(spacing: 3) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 7, weight: .bold))
                                Text("Check in \(shortDateString(dueDate))")
                                    .font(.system(size: 8, weight: .bold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(CloudTheme.accentBlue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(CloudTheme.accentBlue.opacity(0.1))
                            .clipShape(Capsule())
                        }
                    }

                    HStack(spacing: 5) {
                        if calendarManager != nil {
                            Button {
                                toggleScheduleTarget(project: project, task: task, mode: .calendar)
                            } label: {
                                Image(systemName: task.dueDate == nil ? "calendar.badge.plus" : "calendar")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(CloudTheme.accentBlue.opacity(0.7))
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help("Add project check-in date")
                        }

                        if notificationManager != nil {
                            Button {
                                toggleScheduleTarget(project: project, task: task, mode: .notification)
                            } label: {
                                Image(systemName: "bell.badge")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(CloudTheme.accentBlue.opacity(0.7))
                                    .frame(width: 18, height: 18)
                            }
                            .buttonStyle(.plain)
                            .help("Schedule project task notification")
                        }
                    }

                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(CloudTheme.accentBlue.opacity(0.4))
                        .onTapGesture {
                            withAnimation(CloudTheme.springAnimation) {
                                dataStore.deleteProjectTask(project.id, taskID: task.id, calendarManager: calendarManager)
                            }
                        }
                }
            }

            if schedulingTarget?.projectID == project.id && schedulingTarget?.taskID == task.id {
                scheduleControls(project: project, task: task)
                    .padding(.leading, 23)
                    .padding(.top, 5)
            }

            // Expanded bullet breakdown
            if isExpanded && !isEditing && bullets.count > 1 {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(bullets.dropFirst().enumerated()), id: \.offset) { _, bullet in
                        HStack(alignment: .top, spacing: 6) {
                            Circle()
                                .fill(CloudTheme.accentBlue)
                                .frame(width: 4, height: 4)
                                .padding(.top, 5)

                            Text(bullet)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(dimmed ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.leading, 23)
                .padding(.top, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Expanded full text (when no bullets parsed)
            if isExpanded && !isEditing && bullets.count <= 1 && task.title.count > 40 {
                Text(task.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(dimmed ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 23)
                    .padding(.top, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background((isExpanded || isEditing) ? Color.white : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            (isExpanded || isEditing) ? RoundedRectangle(cornerRadius: 6)
                .stroke(CloudTheme.accentBlue.opacity(0.3), lineWidth: 1) : nil
        )
        .opacity(dimmed ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isEditing else { return }
            withAnimation(CloudTheme.springAnimation) {
                if isExpanded {
                    expandedTaskIDs.remove(task.id)
                } else {
                    expandedTaskIDs.insert(task.id)
                }
            }
        }
        .onDrag {
            CloudDragPayload(kind: .projectTask, id: task.id, projectID: project.id, text: task.title).itemProvider
        }
    }

    // MARK: - Bullet Parsing

    /// Parses a long task string into bullet points by splitting on:
    /// newlines, numbered lists (1. 2. 3.), dashes/bullets (- *), and semicolons
    private func parseBullets(from text: String) -> [String] {
        // Split on newlines first
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if lines.count > 1 {
            return lines
        }

        // Try splitting on numbered patterns: "1." "2." etc.
        let numberedPattern = try? NSRegularExpression(pattern: #"(?:^|\s)(\d+[\.\)]\s)"#)
        if let regex = numberedPattern {
            let range = NSRange(text.startIndex..., in: text)
            let matches = regex.matches(in: text, range: range)
            if matches.count >= 2 {
                var parts: [String] = []
                var lastEnd = text.startIndex
                for match in matches {
                    if let r = Range(match.range, in: text) {
                        let before = String(text[lastEnd..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                        if !before.isEmpty { parts.append(before) }
                        lastEnd = r.lowerBound
                    }
                }
                let remaining = String(text[lastEnd...]).trimmingCharacters(in: .whitespaces)
                if !remaining.isEmpty { parts.append(remaining) }
                if parts.count > 1 { return parts }
            }
        }

        // Try splitting on semicolons
        let semiParts = text.components(separatedBy: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if semiParts.count >= 2 {
            return semiParts
        }

        // Try splitting on " - " (dash separated items)
        let dashParts = text.components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if dashParts.count >= 2 {
            return dashParts
        }

        return [text]
    }

    // MARK: - Actions

    private func toggleScheduleTarget(project: Project, task: TodoItem, mode: ProjectTaskScheduleMode) {
        let target = ProjectTaskScheduleTarget(projectID: project.id, taskID: task.id, mode: mode)
        withAnimation(CloudTheme.springAnimation) {
            if schedulingTarget == target {
                schedulingTarget = nil
            } else {
                schedulingTarget = target
                scheduleDate = mode == .calendar
                    ? (task.dueDate ?? Date())
                    : Date().addingTimeInterval(3600)
                projectTaskErrorMessage = nil
            }
        }
    }

    private func scheduleControls(project: Project, task: TodoItem) -> some View {
        guard let schedulingTarget else {
            return AnyView(EmptyView())
        }

        let isCalendar = schedulingTarget.mode == .calendar
        return AnyView(
            HStack(spacing: 6) {
                DatePicker(
                    "",
                    selection: $scheduleDate,
                    in: Date()...,
                    displayedComponents: isCalendar ? [.date] : [.date, .hourAndMinute]
                )
                .datePickerStyle(.compact)
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    saveScheduleTarget(project: project, task: task, target: schedulingTarget)
                } label: {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(CloudTheme.checkGreen)
                }
                .buttonStyle(.plain)
                .help(isCalendar ? "Save check-in date" : "Schedule notification")

                Button {
                    withAnimation(CloudTheme.springAnimation) {
                        self.schedulingTarget = nil
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(CloudTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .help("Cancel")
            }
            .padding(6)
            .background(CloudTheme.surfaceBlue.opacity(0.7))
            .clipShape(RoundedRectangle(cornerRadius: 7))
        )
    }

    private func saveScheduleTarget(project: Project, task: TodoItem, target: ProjectTaskScheduleTarget) {
        switch target.mode {
        case .calendar:
            guard let calendarManager else { return }
            dataStore.setProjectTaskDueDate(project.id, taskID: task.id, date: scheduleDate, calendarManager: calendarManager)
            withAnimation(CloudTheme.springAnimation) {
                schedulingTarget = nil
            }
        case .notification:
            guard let notificationManager else { return }
            Task { @MainActor in
                do {
                    try await notificationManager.addNotification(
                        title: task.title,
                        body: "Project task in \(project.name)",
                        scheduledDate: scheduleDate
                    )
                    projectTaskErrorMessage = nil
                    withAnimation(CloudTheme.springAnimation) {
                        schedulingTarget = nil
                    }
                } catch {
                    projectTaskErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func shortDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private func addProject() {
        withAnimation(CloudTheme.springAnimation) {
            if let project = dataStore.addProject(name: newProjectName) {
                openProjectID = project.id
                taskInputFocused = true
            }
            newProjectName = ""
        }
    }

    private func addTask(to project: Project) {
        withAnimation(CloudTheme.springAnimation) {
            dataStore.addTaskToProject(project.id, title: newTaskText)
            newTaskText = ""
        }
    }

    private func addDroppedProjectItem(_ payload: CloudDragPayload) {
        let title = payload.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }

        if let projectID = openProjectID,
           dataStore.projects.contains(where: { $0.id == projectID }) {
            guard !(payload.kind == .projectTask && payload.projectID == projectID) else { return }
            withAnimation(CloudTheme.springAnimation) {
                dataStore.addTaskToProject(projectID, title: title)
                dataStore.deleteDraggedPayload(payload, calendarManager: calendarManager)
            }
            return
        }

        guard payload.kind != .project else { return }
        withAnimation(CloudTheme.springAnimation) {
            if let project = dataStore.addProject(name: title) {
                openProjectID = project.id
            }
            dataStore.deleteDraggedPayload(payload, calendarManager: calendarManager)
        }
    }
}

private enum ProjectTaskScheduleMode: Equatable {
    case calendar
    case notification
}

private struct ProjectTaskScheduleTarget: Equatable {
    let projectID: UUID
    let taskID: UUID
    let mode: ProjectTaskScheduleMode
}
