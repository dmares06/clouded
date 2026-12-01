import SwiftUI

/// Focus timer (with Live Activity) and this month's stats across all devices.
struct FocusView: View {
    @EnvironmentObject private var timer: FocusTimer
    @EnvironmentObject private var store: DataStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    timerCard
                    statsCard
                }
                .padding()
            }
            .cloudBackground()
            .navigationTitle("Focus")
            .toolbar { SyncMenu() }
        }
    }

    private var timerCard: some View {
        Card {
            VStack(spacing: 18) {
                Picker("Mode", selection: Binding(get: { timer.isBreak }, set: { if $0 != timer.isBreak { timer.switchMode() } })) {
                    Text("Focus").tag(false)
                    Text("Break").tag(true)
                }
                .pickerStyle(.segmented)
                .disabled(timer.phase == .running)

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    ZStack {
                        ProgressRing(fraction: timer.progress(at: context.date), lineWidth: 16)
                        VStack(spacing: 4) {
                            Text(Duration.seconds(timer.remaining(at: context.date)), format: .time(pattern: .minuteSecond))
                                .font(.system(size: 48, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText(countsDown: true))
                            Text(statusText)
                                .font(.subheadline)
                                .foregroundStyle(CloudTheme.textSecondary)
                        }
                    }
                    .frame(width: 230, height: 230)
                    .accessibilityElement(children: .combine)
                }

                if !timer.isBreak {
                    TextField("What are you focusing on?", text: focusTitle)
                        .multilineTextAlignment(.center)
                        .disabled(timer.phase == .running)
                    taskPicker
                    Stepper("\(timer.focusMinutes) minute sessions", value: $timer.focusMinutes, in: 5...90, step: 5)
                        .disabled(timer.phase != .idle)
                }

                controls
            }
        }
    }

    /// Typing a custom title detaches the session from any task.
    private var focusTitle: Binding<String> {
        Binding(
            get: { timer.focusTitle },
            set: { newValue in
                if newValue != timer.focusTitle { timer.focusTaskID = nil }
                timer.focusTitle = newValue
            }
        )
    }

    private var focusTask: TodoItem? {
        store.todos.first { $0.id == timer.focusTaskID && !$0.isCompleted }
    }

    private var taskPicker: some View {
        let openTasks = ProgressSnapshot(store: store).openTasks.prefix(taskMenuLimit)
        return Menu {
            if focusTask != nil {
                Button("No task", systemImage: "xmark") { timer.selectTask(nil) }
            }
            ForEach(openTasks) { row in
                Button(row.title) { timer.selectTask(store.todos.first { $0.id == row.id }) }
            }
        } label: {
            Label(
                focusTask == nil ? "Pick a task to log time against" : "Logging time to this task",
                systemImage: focusTask == nil ? "checklist" : "checkmark.circle.fill"
            )
            .font(.caption.weight(.semibold))
        }
        .disabled(timer.phase == .running || openTasks.isEmpty)
    }

    private let taskMenuLimit = 12

    private var controls: some View {
        HStack(spacing: 14) {
            if timer.phase != .idle {
                Button("Reset", systemImage: "arrow.counterclockwise") { timer.reset() }
                    .buttonStyle(.bordered)
            }
            Button {
                timer.phase == .running ? timer.pause() : timer.start()
            } label: {
                Label(primaryTitle, systemImage: timer.phase == .running ? "pause.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .sensoryFeedback(.impact, trigger: timer.phase)
    }

    private var statsCard: some View {
        let month = store.currentMonthStats
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return Card(month.displayMonth, systemImage: "chart.bar") {
            LazyVGrid(columns: columns, spacing: 12) {
                StatTile(title: "Focus minutes", value: "\(month.focusMinutes)", systemImage: "timer")
                StatTile(title: "Focus sessions", value: "\(month.focusSessionsCompleted)", systemImage: "flame")
                StatTile(title: "Tasks completed", value: "\(month.tasksCompleted)", systemImage: "checkmark.circle")
                StatTile(title: "Goals achieved", value: "\(month.goalsCompleted)", systemImage: "target")
                StatTile(title: "Notes written", value: "\(month.notesCreated)", systemImage: "note.text")
                StatTile(title: "Brain dumps", value: "\(month.brainDumpsRecorded)", systemImage: "brain")
            }
            Text("Totals include your Mac and iPhone.")
                .font(.caption)
                .foregroundStyle(CloudTheme.textSecondary)
        }
    }

    private var primaryTitle: String {
        switch timer.phase {
        case .idle: return timer.isBreak ? "Start break" : "Start focus"
        case .running: return "Pause"
        case .paused: return "Resume"
        }
    }

    private var statusText: String {
        switch timer.phase {
        case .idle: return timer.isBreak ? "Break ready" : "Ready"
        case .running: return timer.isBreak ? "On a break" : "Focusing"
        case .paused: return "Paused"
        }
    }
}
