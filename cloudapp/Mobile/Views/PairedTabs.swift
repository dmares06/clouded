import SwiftUI

/// Goals tab: switches between goals and projects, the two progress trackers.
struct GoalsTab: View {
    enum Section: String, CaseIterable, Identifiable {
        case goals = "Goals"
        case projects = "Projects"
        var id: Self { self }
    }

    @SceneStorage("goalsTabSection") private var section = Section.goals

    var body: some View {
        NavigationStack {
            Group {
                switch section {
                case .goals: GoalsView()
                case .projects: ProjectsListView()
                }
            }
            .navigationTitle(section.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { SectionPicker(selection: $section) }
                ToolbarItem(placement: .topBarLeading) { SyncMenu() }
            }
        }
    }
}

/// Notes tab: switches between free-form notes and brain dumps.
struct NotesTab: View {
    enum Section: String, CaseIterable, Identifiable {
        case notes = "Notes"
        case brainDump = "Brain Dump"
        var id: Self { self }
    }

    @SceneStorage("notesTabSection") private var section = Section.notes
    @State private var path: [NoteRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch section {
                case .notes: NotesListView(path: $path)
                case .brainDump: BrainDumpListView()
                }
            }
            .cloudBackground()
            .navigationTitle(section.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { SectionPicker(selection: $section) }
                ToolbarItem(placement: .topBarLeading) { SyncMenu() }
            }
        }
    }
}

/// Segmented control shown in the navigation bar's title area.
private struct SectionPicker<Option: RawRepresentable & CaseIterable & Identifiable & Hashable>: View
where Option.RawValue == String, Option.AllCases: RandomAccessCollection {
    @Binding var selection: Option

    var body: some View {
        Picker("Section", selection: $selection.animation(CloudTheme.quickAnimation)) {
            ForEach(Option.allCases) { option in
                Text(option.rawValue).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 260)
    }
}
