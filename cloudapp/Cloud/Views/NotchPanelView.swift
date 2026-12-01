import SwiftUI
import UniformTypeIdentifiers

struct NotchPanelView: View {
    @ObservedObject var dataStore: DataStore
    @ObservedObject var calendarManager: CalendarManager
    @ObservedObject var pomodoroTimer: PomodoroTimer
    @ObservedObject var panelManager: PanelManager
    @ObservedObject var notificationManager: NotificationManager
    var onClose: () -> Void

    @State private var brainDumpOpen = false
    @State private var activeTab: PanelTab = .home
    @State private var datePickerTaskID: UUID?
    @State private var showNewTaskDatePicker = false
    @State private var newTaskDueDate: Date?
    @State private var showWidgetPicker = false
    @State private var showProjectsPanel = false
    @AppStorage("projects_side_panel_enabled") private var projectsPanelEnabled = true
    @AppStorage("brain_dump_side_panel_enabled") private var brainDumpPanelEnabled = true

    enum PanelTab {
        case home, projects, goals, stats
    }

    private let brainDumpWidth: CGFloat = 230
    private let brainDumpTabWidth: CGFloat = 26
    private let projectsPanelWidth: CGFloat = 280
    private let miniCalendarPanelWidth: CGFloat = 176

    private var showingMiniCalendar: Bool {
        datePickerTaskID != nil || showNewTaskDatePicker
    }

    private var totalWidth: CGFloat {
        let miniCalendarWidth = showingMiniCalendar ? miniCalendarPanelWidth + 6 : 0
        let projectsWidth = projectsPanelEnabled && showProjectsPanel ? projectsPanelWidth + 6 : 0
        let brainDumpSidebarWidth: CGFloat
        if brainDumpPanelEnabled {
            brainDumpSidebarWidth = brainDumpOpen ? brainDumpWidth + 1 : brainDumpTabWidth + 6
        } else {
            brainDumpSidebarWidth = 0
        }
        return CloudTheme.panelWidth + miniCalendarWidth + projectsWidth + brainDumpSidebarWidth
    }

    private var mainContentWidth: CGFloat {
        CloudTheme.panelWidth
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            HStack(spacing: 0) {
                if showingMiniCalendar {
                    miniCalendarSidePanel
                    Spacer().frame(width: 6)
                }

                // Main content
                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 12)
                        .padding(.top, 16)
                        .padding(.bottom, 8)
                        .zIndex(20)

                    Divider().overlay(CloudTheme.borderBlue.opacity(0.4))

                    if activeTab == .stats {
                        StatsView(dataStore: dataStore, pomodoroTimer: pomodoroTimer)
                            .padding(12)
                            .transition(.opacity)
                    } else if activeTab == .projects {
                        ProjectsView(
                            dataStore: dataStore,
                            calendarManager: calendarManager,
                            notificationManager: notificationManager
                        )
                            .padding(12)
                            .transition(.opacity)
                    } else if activeTab == .goals {
                        GoalsView(dataStore: dataStore)
                            .padding(12)
                            .transition(.opacity)
                    } else {
                        homeContent
                            .zIndex(0)
                    } // end home tab
                }
                .frame(width: mainContentWidth)
                .clipped()

                if projectsPanelEnabled && showProjectsPanel {
                    Spacer().frame(width: 6)
                    projectsSidePanel
                }

                if brainDumpPanelEnabled {
                    Spacer().frame(width: 6)

                    if brainDumpOpen {
                        brainDumpPanel
                    } else {
                        brainDumpTab
                    }
                }
            }
            .frame(width: totalWidth, height: CloudTheme.panelHeight)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: CloudTheme.cornerRadius))
            .shadow(color: CloudTheme.panelShadow, radius: 20, x: 0, y: 10)

            Group {
                if showWidgetPicker {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(CloudTheme.quickAnimation) {
                                showWidgetPicker = false
                            }
                        }
                }
            }
            .frame(width: totalWidth, height: CloudTheme.panelHeight)
            .zIndex(40)

            if showWidgetPicker {
                widgetPickerDropdown
                    .padding(.top, 46)
                    .padding(.trailing, widgetDropdownTrailingPadding)
                    .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .topTrailing)))
                    .zIndex(50)
            }
        }
        .animation(CloudTheme.springAnimation, value: brainDumpOpen)
        .onAppear { calendarManager.requestAccess() }
    }

    // MARK: - Brain Dump Panel

    private var miniCalendarSidePanel: some View {
        MiniCalendarView(
            onSelectDate: { date in
                if let taskID = datePickerTaskID,
                   let task = dataStore.todos.first(where: { $0.id == taskID }) {
                    dataStore.setTaskDueDate(task, date: date, calendarManager: calendarManager)
                } else if showNewTaskDatePicker {
                    newTaskDueDate = date
                }
                withAnimation(CloudTheme.springAnimation) {
                    datePickerTaskID = nil
                    showNewTaskDatePicker = false
                }
            },
            onDismiss: {
                withAnimation(CloudTheme.springAnimation) {
                    datePickerTaskID = nil
                    showNewTaskDatePicker = false
                }
            }
        )
        .frame(width: miniCalendarPanelWidth)
        .padding(.vertical, 10)
        .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
        .transition(.move(edge: .leading).combined(with: .opacity))
    }

    private var brainDumpPanel: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(CloudTheme.gradient)
                Text("Brain Dump")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)
                Spacer()
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .onTapGesture {
                        withAnimation(CloudTheme.springAnimation) {
                            brainDumpOpen = false
                        }
                    }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 4)

            BrainDumpView(dataStore: dataStore, notificationManager: notificationManager)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
        }
        .frame(width: brainDumpWidth)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(CloudTheme.borderBlue, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.vertical, 6)
        .padding(.trailing, 4)
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    // MARK: - Home Content

    private var homeContent: some View {
        VStack(spacing: 7) {
            UniversalCaptureView(
                dataStore: dataStore,
                calendarManager: calendarManager,
                notificationManager: notificationManager,
                pomodoroTimer: pomodoroTimer
            )

            HStack(spacing: 6) {
                sectionCard {
                    TodayCommandCenterView(
                        dataStore: dataStore,
                        calendarManager: calendarManager,
                        notificationManager: notificationManager,
                        pomodoroTimer: pomodoroTimer,
                        datePickerTaskID: $datePickerTaskID
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
                    CloudDragPayload.load(from: providers) { payload in
                        addDroppedHomeTask(payload)
                    }
                }

                sectionCard {
                    NotesView(
                        dataStore: dataStore,
                        notificationManager: notificationManager,
                        calendarManager: calendarManager
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
                    CloudDragPayload.load(from: providers) { payload in
                        addDroppedHomeNote(payload)
                    }
                }

                sectionCard {
                    CompactUpNextView(calendarManager: calendarManager)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(8)
    }

    // MARK: - Brain Dump Tab

    private var brainDumpTab: some View {
        VStack(spacing: 4) {
            Spacer()
            Image(systemName: "brain.head.profile")
                .font(.system(size: 12))
                .foregroundStyle(CloudTheme.gradient)
            Text("B").font(.system(size: 8, weight: .bold)).foregroundStyle(CloudTheme.accentBlue)
            Text("R").font(.system(size: 8, weight: .bold)).foregroundStyle(CloudTheme.accentBlue)
            Text("A").font(.system(size: 8, weight: .bold)).foregroundStyle(CloudTheme.accentBlue)
            Text("I").font(.system(size: 8, weight: .bold)).foregroundStyle(CloudTheme.accentBlue)
            Text("N").font(.system(size: 8, weight: .bold)).foregroundStyle(CloudTheme.accentBlue)
            Image(systemName: "mic.fill")
                .font(.system(size: 9))
                .foregroundStyle(CloudTheme.accentBlue)
            Spacer()
        }
        .frame(width: brainDumpTabWidth)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(CloudTheme.borderBlue, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .padding(.vertical, 6)
        .padding(.trailing, 3)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(CloudTheme.springAnimation) { brainDumpOpen = true }
        }
        .onHover { hovering in
            if hovering && !brainDumpOpen {
                withAnimation(CloudTheme.springAnimation) { brainDumpOpen = true }
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                tabPill("Home", icon: "house.fill", tab: .home)
                tabPill("Projects", icon: "folder.fill", tab: .projects)
                tabPill("Goals", icon: "target", tab: .goals)
                tabPill("Stats", icon: "chart.bar.fill", tab: .stats)
            }
            .padding(2)
            .background(CloudTheme.surfaceBlue.opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(3)

            Spacer()

            navPomodoro

            Spacer(minLength: 0)

            let activeCount = dataStore.todos.filter { !$0.isCompleted }.count
            let projectTaskCount = dataStore.projects.reduce(0) { $0 + $1.activeCount }
            let goalsCount = dataStore.goals.filter { !$0.isCompleted }.count
            let totalCount = activeCount + projectTaskCount + goalsCount
            if totalCount > 0 {
                Text("\(totalCount) \(totalCount == 1 ? "item" : "items")")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(CloudTheme.textSecondary)
            }

            // Desktop widgets picker
            widgetsButton

            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(CloudTheme.textSecondary)
                .onTapGesture { onClose() }
        }
    }

    private func tabPill(_ label: String, icon: String, tab: PanelTab) -> some View {
        let isActive = activeTab == tab
        return HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(isActive ? CloudTheme.textOnAccent : CloudTheme.textSecondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(isActive ? CloudTheme.accentBlue : Color.clear)
        .clipShape(Capsule())
        .contentShape(Capsule())
        .fixedSize(horizontal: true, vertical: false)
        .onTapGesture {
            withAnimation(CloudTheme.quickAnimation) {
                activeTab = tab
            }
        }
    }

    private var projectsPill: some View {
        HStack(spacing: 3) {
            Image(systemName: "folder.fill")
                .font(.system(size: 9, weight: .semibold))
            Text("Projects")
                .font(.system(size: 9, weight: .bold))
            Image(systemName: showProjectsPanel ? "chevron.right.circle.fill" : "chevron.left.circle")
                .font(.system(size: 7, weight: .bold))
        }
        .foregroundStyle(showProjectsPanel ? CloudTheme.textOnAccent : CloudTheme.textSecondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(showProjectsPanel ? CloudTheme.accentBlue : Color.clear)
        .clipShape(Capsule())
        .contentShape(Capsule())
        .onTapGesture {
            withAnimation(CloudTheme.quickAnimation) {
                showWidgetPicker = false
                showProjectsPanel.toggle()
            }
        }
    }

    private var navPomodoro: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(CloudTheme.borderBlue, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: pomodoroTimer.progress)
                    .stroke(CloudTheme.gradient, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: pomodoroTimer.progress)
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 0) {
                Text(pomodoroTimer.timeString)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .monospacedDigit()
                Text(pomodoroTimer.isBreak ? "Break" : pomodoroTimer.focusLabel)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(pomodoroTimer.isBreak ? CloudTheme.checkGreen : CloudTheme.accentBlue)
                    .lineLimit(1)
            }

            HStack(spacing: 4) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(CloudTheme.accentBlue)
                    .frame(width: 20, height: 20)
                    .background(Color.white)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(CloudTheme.borderBlue, lineWidth: 1))
                    .onTapGesture { pomodoroTimer.reset() }

                Image(systemName: pomodoroTimer.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(CloudTheme.textOnAccent)
                    .frame(width: 22, height: 22)
                    .background(CloudTheme.gradient)
                    .clipShape(Circle())
                    .onTapGesture { pomodoroTimer.toggleRunning() }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(CloudTheme.surfaceBlue.opacity(0.75))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var widgetDropdownTrailingPadding: CGFloat {
        if brainDumpPanelEnabled {
            return brainDumpOpen ? brainDumpWidth + 18 : brainDumpTabWidth + 16
        }
        return 16
    }

    private var widgetsButton: some View {
        HStack(spacing: 3) {
            Image(systemName: "sidebar.squares.left")
                .font(.system(size: 10, weight: .medium))
            Text("Widgets")
                .font(.system(size: 9, weight: .semibold))
            Image(systemName: showWidgetPicker ? "chevron.up" : "chevron.down")
                .font(.system(size: 7, weight: .bold))
        }
        .foregroundStyle(panelManager.widgetsVisible ? CloudTheme.accentBlue : CloudTheme.textSecondary)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(panelManager.widgetsVisible ? CloudTheme.accentBlue.opacity(0.12) : CloudTheme.borderBlue.opacity(0.3))
        .clipShape(Capsule())
        .onTapGesture {
            withAnimation(CloudTheme.quickAnimation) {
                showWidgetPicker.toggle()
            }
        }
    }

    // MARK: - Widget Picker Dropdown

    private static let sidePanelLabels: [(key: String, label: String, icon: String)] = [
        ("projects", "Projects", "folder.fill"),
        ("brainDump", "Brain Dump", "brain.head.profile")
    ]

    private static let desktopWidgetLabels: [(key: String, label: String, icon: String)] = [
        ("tasks", "Tasks", "checklist"),
        ("calendar", "Calendar", "calendar"),
        ("notes", "Notes", "note.text"),
        ("notifications", "Notifications", "bell.fill")
    ]

    private var widgetPickerDropdown: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                Text("SIDE PANELS")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .padding(.top, 6)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)

                ForEach(Self.sidePanelLabels, id: \.key) { item in
                    let enabled = isSidePanelEnabled(item.key)
                    HStack(spacing: 6) {
                        Image(systemName: item.icon)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(enabled ? CloudTheme.accentBlue : CloudTheme.textSecondary)
                            .frame(width: 14)
                        Text(item.label)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(enabled ? CloudTheme.textPrimary : CloudTheme.textSecondary)
                        Spacer()
                        Image(systemName: enabled ? "checkmark.square.fill" : "square")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(enabled ? CloudTheme.accentBlue : CloudTheme.textSecondary)
                            .frame(width: 16)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(enabled ? CloudTheme.accentBlue.opacity(0.06) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(CloudTheme.springAnimation) {
                            toggleSidePanelEnabled(item.key)
                        }
                    }
                }

                Divider()
                    .overlay(CloudTheme.borderBlue.opacity(0.4))
                    .padding(.vertical, 6)

                // DESKTOP WIDGETS section
                Text("DESKTOP WIDGETS")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)

                ForEach(Self.desktopWidgetLabels, id: \.key) { item in
                    let enabled = panelManager.isWidgetEnabled(item.key)
                    HStack(spacing: 6) {
                        Image(systemName: item.icon)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(enabled ? CloudTheme.accentBlue : CloudTheme.textSecondary)
                            .frame(width: 14)
                        Text(item.label)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(enabled ? CloudTheme.textPrimary : CloudTheme.textSecondary)
                        Spacer()
                        Image(systemName: enabled ? "checkmark.square.fill" : "square")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(enabled ? CloudTheme.accentBlue : CloudTheme.textSecondary)
                            .frame(width: 16)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(enabled ? CloudTheme.accentBlue.opacity(0.06) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        panelManager.toggleWidget(item.key)
                    }
                }
            }
            .padding(6)
        }
        .frame(width: 170)
        .frame(maxHeight: 320)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white)
                .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(CloudTheme.borderBlue, lineWidth: 1)
        )
    }

    private var projectsSidePanel: some View {
        ProjectsView(
            dataStore: dataStore,
            calendarManager: calendarManager,
            notificationManager: notificationManager
        )
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(width: projectsPanelWidth)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(CloudTheme.borderBlue, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .padding(.vertical, 6)
        .overlay(alignment: .topTrailing) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(CloudTheme.textSecondary)
                .contentShape(Rectangle())
                .padding(.top, 10)
                .padding(.trailing, 10)
                .onTapGesture {
                    withAnimation(CloudTheme.springAnimation) {
                        showProjectsPanel = false
                    }
                }
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    private func isSidePanelEnabled(_ key: String) -> Bool {
        switch key {
        case "projects":
            projectsPanelEnabled
        case "brainDump":
            brainDumpPanelEnabled
        default:
            false
        }
    }

    private func toggleSidePanelEnabled(_ key: String) {
        switch key {
        case "projects":
            projectsPanelEnabled.toggle()
            syncDesktopWidget(key: key, enabled: projectsPanelEnabled)
            if !projectsPanelEnabled {
                showProjectsPanel = false
            }
        case "brainDump":
            brainDumpPanelEnabled.toggle()
            syncDesktopWidget(key: key, enabled: brainDumpPanelEnabled)
            if !brainDumpPanelEnabled {
                brainDumpOpen = false
            }
        default:
            break
        }
    }

    private func syncDesktopWidget(key: String, enabled: Bool) {
        let isEnabled = panelManager.isWidgetEnabled(key)
        if enabled != isEnabled {
            panelManager.toggleWidget(key)
        }
    }

    private func addDroppedHomeNote(_ payload: CloudDragPayload) {
        guard payload.kind != .note else { return }
        if dataStore.addNote(content: payload.text) != nil {
            dataStore.deleteDraggedPayload(payload, calendarManager: calendarManager)
        }
    }

    private func addDroppedHomeTask(_ payload: CloudDragPayload) {
        guard payload.kind != .task else { return }
        if dataStore.addTodo(title: payload.text) != nil {
            dataStore.deleteDraggedPayload(payload, calendarManager: calendarManager)
        }
    }

    // MARK: - Section Card (light blue tinted)

    private func sectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: CloudTheme.smallCorner)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: CloudTheme.smallCorner)
                    .stroke(CloudTheme.borderBlue, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: CloudTheme.smallCorner))
    }
}

// MARK: - Compact Pomodoro (shared timer)

struct CompactPomodoroView: View {
    @ObservedObject var timer: PomodoroTimer

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                ZStack {
                    Circle().stroke(CloudTheme.borderBlue, lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: timer.progress)
                        .stroke(CloudTheme.gradient, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: timer.progress)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 0) {
                    Text(timer.timeString)
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(CloudTheme.textPrimary)
                        .monospacedDigit()
                    Text(timer.isBreak ? "Break" : "Focus")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(timer.isBreak ? CloudTheme.checkGreen : CloudTheme.accentBlue)
                }

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(CloudTheme.accentBlue)
                        .frame(width: 22, height: 22)
                        .background(Color.white)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(CloudTheme.borderBlue, lineWidth: 1))
                        .onTapGesture { timer.reset() }

                    Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(CloudTheme.textOnAccent)
                        .frame(width: 26, height: 26)
                        .background(CloudTheme.gradient)
                        .clipShape(Circle())
                        .onTapGesture { timer.toggleRunning() }

                    Image(systemName: "forward.fill")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(CloudTheme.accentBlue)
                        .frame(width: 22, height: 22)
                        .background(Color.white)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(CloudTheme.borderBlue, lineWidth: 1))
                        .onTapGesture { timer.skip() }
                }
            }
        }
    }
}

// MARK: - Compact Up Next

struct CompactUpNextView: View {
    @ObservedObject var calendarManager: CalendarManager
    @State private var isScheduling = false
    @State private var showDatePicker = false
    @State private var newEventTitle = ""
    @State private var selectedDate = Date()
    @State private var expandedEventIDs: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Up Next")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)
                Spacer()
                if isAuthorized {
                    Button {
                        withAnimation(CloudTheme.springAnimation) {
                            showDatePicker.toggle()
                        }
                    } label: {
                        Image(systemName: "calendar")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(CloudTheme.accentBlue)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help("Pick a day")
                    .popover(isPresented: $showDatePicker, arrowEdge: .bottom) {
                        MiniCalendarView(
                            onSelectDate: { date in
                                selectedDate = date
                                isScheduling = true
                                showDatePicker = false
                            },
                            onDismiss: {
                                showDatePicker = false
                            }
                        )
                        .padding(8)
                    }
                } else {
                    Text("Allow")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(CloudTheme.accentBlue)
                        .onTapGesture { calendarManager.requestAccess() }
                }
            }
            if isAuthorized {
                if isScheduling {
                    schedulerView
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else if calendarManager.upcomingEvents.isEmpty {
                    Text("No upcoming events")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(CloudTheme.textSecondary)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 3) {
                            ForEach(calendarManager.upcomingEvents.prefix(5)) { event in
                                eventRow(event, showRelativeTime: true)
                            }
                        }
                    }
                }
            }
        }
    }

    private var schedulerView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Self.longDateString(selectedDate))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)
                    .lineLimit(1)

                Spacer()

                Button {
                    resetScheduler()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(CloudTheme.accentBlue.opacity(0.45))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
                .help("Close day view")
            }

            HStack(spacing: 5) {
                TextField("Add to this day...", text: $newEventTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .onSubmit { saveEvent() }

                Button {
                    saveEvent()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(CloudTheme.checkGreen)
                        .frame(width: 16, height: 18)
                }
                .buttonStyle(.plain)
                .help("Save to Calendar")
            }
            .padding(7)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(CloudTheme.borderBlue, lineWidth: 1)
            )

            let events = calendarManager.events(on: selectedDate)
            if events.isEmpty {
                Text("Nothing scheduled")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(CloudTheme.textSecondary)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        ForEach(events) { event in
                            eventRow(event, showRelativeTime: false)
                        }
                    }
                }
            }
        }
    }

    private func eventRow(_ event: CalendarManager.CalendarEvent, showRelativeTime: Bool) -> some View {
        let isExpanded = expandedEventIDs.contains(event.id)

        return HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(nsColor: event.calendarColor))
                .frame(width: 3, height: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .lineLimit(isExpanded ? nil : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(CloudTheme.quickAnimation) {
                            toggleExpandedEvent(event.id)
                        }
                    }
                    .help("Click to \(isExpanded ? "collapse" : "show full title")")
                Text(event.timeString)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(CloudTheme.textSecondary)
            }
            Spacer()
            if showRelativeTime {
                Text(event.relativeTimeString)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(CloudTheme.accentBlue)
            }

            Button {
                withAnimation(CloudTheme.quickAnimation) {
                    calendarManager.deleteEvent(identifier: event.id)
                    expandedEventIDs.remove(event.id)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue.opacity(0.45))
                    .frame(width: 14, height: 18)
            }
            .buttonStyle(.plain)
            .help("Delete calendar event")
        }
    }

    private func toggleExpandedEvent(_ id: String) {
        if expandedEventIDs.contains(id) {
            expandedEventIDs.remove(id)
        } else {
            expandedEventIDs.insert(id)
        }
    }

    private func saveEvent() {
        let title = newEventTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        if calendarManager.createAllDayEvent(title: title, date: selectedDate) != nil {
            newEventTitle = ""
        }
    }

    private func resetScheduler() {
        withAnimation(CloudTheme.quickAnimation) {
            newEventTitle = ""
            selectedDate = Date()
            showDatePicker = false
            isScheduling = false
        }
    }

    private static func longDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private var isAuthorized: Bool {
        calendarManager.authorizationStatus == .fullAccess
    }
}

// MARK: - Visual Effect Background

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
