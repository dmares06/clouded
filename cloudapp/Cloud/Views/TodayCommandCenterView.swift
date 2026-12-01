import SwiftUI

struct TodayCommandCenterView: View {
    @ObservedObject var dataStore: DataStore
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var notificationManager: NotificationManager
    @ObservedObject var pomodoroTimer: PomodoroTimer
    @Binding var datePickerTaskID: UUID?
    @State private var expandedRowIDs: Set<String> = []

    private var activeTasks: [TodoItem] {
        dataStore.todos.filter { !$0.isCompleted }
    }

    private var dueTodayTasks: [TodoItem] {
        activeTasks.filter { task in
            guard let date = task.dueDate else { return false }
            return Calendar.current.isDateInToday(date)
        }
    }

    private var overdueTasks: [TodoItem] {
        let startOfToday = Calendar.current.startOfDay(for: Date())
        return activeTasks.filter { task in
            guard let date = task.dueDate else { return false }
            return date < startOfToday
        }
    }

    private var dueProjectTaskRows: [ProjectTaskRow] {
        let startOfTomorrow = Calendar.current.date(
            byAdding: .day,
            value: 1,
            to: Calendar.current.startOfDay(for: Date())
        ) ?? Date()

        return dataStore.projects.flatMap { project in
            project.tasks
                .filter { task in
                    guard !task.isCompleted, let dueDate = task.dueDate else { return false }
                    return dueDate < startOfTomorrow
                }
                .map { ProjectTaskRow(project: project, task: $0) }
        }
        .sorted {
            ($0.task.dueDate ?? .distantFuture) < ($1.task.dueDate ?? .distantFuture)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 6) {
                    if let event = calendarManager.upcomingEvents.first {
                        commandRow(
                            icon: "calendar",
                            title: event.title,
                            meta: "\(event.relativeTimeString) · \(event.timeString)",
                            color: CloudTheme.accentBlue,
                            rowID: "event-\(event.id)"
                        )
                    }

                    if overdueTasks.isEmpty && dueTodayTasks.isEmpty && activeTasks.isEmpty && dueProjectTaskRows.isEmpty {
                        emptyState
                    } else {
                        ForEach(overdueTasks.prefix(2)) { task in
                            taskRow(task, meta: "Overdue", color: CloudTheme.dangerRed)
                        }
                        ForEach(dueTodayTasks.prefix(3)) { task in
                            taskRow(task, meta: "Due today", color: CloudTheme.accentBlue)
                        }
                        ForEach(activeTasks.filter { $0.dueDate == nil }.prefix(2)) { task in
                            taskRow(task, meta: "Next task", color: CloudTheme.checkGreen)
                        }
                        ForEach(dueProjectTaskRows.prefix(3)) { row in
                            projectTaskRow(row)
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Today")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(CloudTheme.textPrimary)
                Text(summaryText)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CloudTheme.textSecondary)
            }

            Spacer()

            Image(systemName: "bolt.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(CloudTheme.gradient)
        }
    }

    private func taskRow(_ task: TodoItem, meta: String, color: Color) -> some View {
        commandRow(icon: "checkmark.circle", title: task.title, meta: meta, color: color, rowID: "task-\(task.id.uuidString)") {
            Button {
                dataStore.toggleTodo(task)
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(CloudTheme.checkGreen)
            }
            .buttonStyle(.plain)
            .help("Mark task complete")

            Button {
                withAnimation(CloudTheme.springAnimation) {
                    datePickerTaskID = datePickerTaskID == task.id ? nil : task.id
                }
            } label: {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .help("Add to calendar")

            Button {
                pomodoroTimer.startFocus(on: task.title)
            } label: {
                Image(systemName: "timer")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)
            }
            .buttonStyle(.plain)
            .help("Start focus timer")

            Button {
                withAnimation(CloudTheme.springAnimation) {
                    dataStore.deleteTodo(task, calendarManager: calendarManager)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue.opacity(0.45))
            }
            .buttonStyle(.plain)
            .help("Delete task")
        }
        .onDrag {
            CloudDragPayload(kind: .task, id: task.id, text: task.title).itemProvider
        }
    }

    private func projectTaskRow(_ row: ProjectTaskRow) -> some View {
        let meta = projectTaskMeta(for: row)

        return commandRow(icon: "folder.fill", title: row.task.title, meta: meta, color: CloudTheme.primaryBlue, rowID: "project-task-\(row.id)") {
            Button {
                dataStore.toggleProjectTask(row.project.id, taskID: row.task.id)
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(CloudTheme.checkGreen)
            }
            .buttonStyle(.plain)
            .help("Mark project task complete")

            Button {
                pomodoroTimer.startFocus(on: row.task.title)
            } label: {
                Image(systemName: "timer")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)
            }
            .buttonStyle(.plain)
            .help("Start focus timer")

            Button {
                withAnimation(CloudTheme.springAnimation) {
                    dataStore.deleteProjectTask(row.project.id, taskID: row.task.id, calendarManager: calendarManager)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue.opacity(0.45))
            }
            .buttonStyle(.plain)
            .help("Delete project task")
        }
        .onDrag {
            CloudDragPayload(
                kind: .projectTask,
                id: row.task.id,
                projectID: row.project.id,
                text: row.task.title
            ).itemProvider
        }
    }

    private func projectTaskMeta(for row: ProjectTaskRow) -> String {
        guard let dueDate = row.task.dueDate else { return row.project.name }
        let calendar = Calendar.current
        if dueDate < calendar.startOfDay(for: Date()) {
            return "\(row.project.name) · Overdue"
        }
        if calendar.isDateInToday(dueDate) {
            return "\(row.project.name) · Check in today"
        }
        return row.project.name
    }

    private func commandRow<Trailing: View>(
        icon: String,
        title: String,
        meta: String,
        color: Color,
        rowID: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let isExpanded = expandedRowIDs.contains(rowID)

        return HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 16)
                .help(icon == "folder.fill" ? "Project task" : "Task")

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(isExpanded ? nil : 1)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(CloudTheme.quickAnimation) {
                            toggleExpandedRow(rowID)
                        }
                    }
                    .help("Click to \(isExpanded ? "collapse" : "show full title")")
                Text(meta)
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()
            HStack(spacing: 7) {
                trailing()
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(CloudTheme.borderBlue, lineWidth: 1)
        )
    }

    private func commandRow(icon: String, title: String, meta: String, color: Color, rowID: String) -> some View {
        commandRow(icon: icon, title: title, meta: meta, color: color, rowID: rowID) {
            EmptyView()
        }
    }

    private func toggleExpandedRow(_ id: String) {
        if expandedRowIDs.contains(id) {
            expandedRowIDs.remove(id)
        } else {
            expandedRowIDs.insert(id)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 5) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(CloudTheme.gradient)
            Text("Nothing urgent")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(CloudTheme.textPrimary)
            Text("Use capture above to add the next thing.")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(CloudTheme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private var summaryText: String {
        let count = overdueTasks.count + dueTodayTasks.count + activeTasks.filter { $0.dueDate == nil }.count + dueProjectTaskRows.count
        if count == 0 { return "Clear" }
        return "\(count) active"
    }

}

private struct ProjectTaskRow: Identifiable {
    let project: Project
    let task: TodoItem

    var id: String {
        "\(project.id.uuidString)-\(task.id.uuidString)"
    }
}
