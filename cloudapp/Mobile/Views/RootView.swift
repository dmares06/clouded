import SwiftUI

/// Five tabs, the most an iPhone tab bar shows before collapsing into "More".
/// Related screens share a tab via a segmented control (see `PairedTabs.swift`).
/// Widgets, notifications and Siri steer the app through `AppRouter`.
struct RootView: View {
    @EnvironmentObject private var router: AppRouter
    @SceneStorage("selectedTab") private var selectedTab = AppDestination.today
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var isOnboarding = false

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
        .onOpenURL { router.open($0) }
        .onChange(of: router.destination) { _, destination in
            guard let destination else { return }
            selectedTab = destination
            router.destination = nil
        }
        .sheet(isPresented: $router.isCapturing) { QuickCaptureView() }
        .fullScreenCover(isPresented: $isOnboarding, onDismiss: { hasSeenOnboarding = true }) {
            OnboardingView()
        }
        .onAppear {
            if let destination = router.destination {
                selectedTab = destination
                router.destination = nil
            }
            isOnboarding = !hasSeenOnboarding
        }
    }
}
