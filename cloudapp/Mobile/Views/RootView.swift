import SwiftUI

/// Five tabs, the most an iPhone tab bar shows before collapsing into "More".
/// Related screens share a tab via a segmented control (see `PairedTabs.swift`).
/// Widgets open a specific tab with `clouded://<tab>` links (see `AppDestination`).
struct RootView: View {
    @SceneStorage("selectedTab") private var selectedTab = AppDestination.today

    var body: some View {
        TabView(selection: $selectedTab) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max") }
                .tag(AppDestination.today)
            TasksView()
                .tabItem { Label("Tasks", systemImage: "checklist") }
                .tag(AppDestination.tasks)
            GoalsTab()
                .tabItem { Label("Goals", systemImage: "target") }
                .tag(AppDestination.goals)
            NotesTab()
                .tabItem { Label("Notes", systemImage: "note.text") }
                .tag(AppDestination.notes)
            FocusView()
                .tabItem { Label("Focus", systemImage: "timer") }
                .tag(AppDestination.focus)
        }
        .onOpenURL { url in
            if let destination = AppDestination(url: url) {
                selectedTab = destination
            }
        }
    }
}
