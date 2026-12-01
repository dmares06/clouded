import SwiftUI

/// Five tabs, the most an iPhone tab bar shows before collapsing into "More".
/// Related screens share a tab via a segmented control (see `PairedTabs.swift`).
struct RootView: View {
    @SceneStorage("selectedTab") private var selectedTab = Tab.today

    enum Tab: String {
        case today, tasks, goals, notes, focus
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(Tab.today)
            TasksView()
                .tabItem { Label("Tasks", systemImage: "checklist") }
                .tag(Tab.tasks)
            GoalsTab()
                .tabItem { Label("Goals", systemImage: "target") }
                .tag(Tab.goals)
            NotesTab()
                .tabItem { Label("Notes", systemImage: "note.text") }
                .tag(Tab.notes)
            FocusView()
                .tabItem { Label("Focus", systemImage: "timer") }
                .tag(Tab.focus)
        }
    }
}
