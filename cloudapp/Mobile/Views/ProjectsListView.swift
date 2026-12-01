import SwiftUI

/// Projects with their progress; tap one to manage its tasks.
struct ProjectsListView: View {
    @EnvironmentObject private var store: DataStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    QuickAddField(placeholder: "New project") { name in
                        withAnimation { _ = store.addProject(name: name) }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section {
                    if store.projects.isEmpty {
                        Text("No projects yet").foregroundStyle(CloudTheme.textSecondary)
                    }
                    ForEach(store.projects) { project in
                        NavigationLink(value: project.id) {
                            ProgressBarRow(title: project.name, completed: project.completedCount, total: project.totalCount)
                                .padding(.vertical, 4)
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                withAnimation { store.deleteProject(project) }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .cloudBackground()
            .navigationTitle("Projects")
            .toolbar { SyncMenu() }
            .navigationDestination(for: UUID.self) { ProjectDetailView(projectID: $0) }
        }
    }
}

struct ProjectDetailView: View {
    let projectID: UUID
    @EnvironmentObject private var store: DataStore
    @State private var isRenaming = false
    @State private var newName = ""

    private var project: Project? { store.projects.first { $0.id == projectID } }

    var body: some View {
        Group {
            if let project {
                List {
                    Section {
                        ProgressBarRow(title: "Progress", completed: project.completedCount, total: project.totalCount)
                        QuickAddField(placeholder: "Add a task to \(project.name)") { title in
                            withAnimation { _ = store.addTaskToProject(project.id, title: title) }
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                    }
                    Section("Tasks") {
                        if project.tasks.isEmpty {
                            Text("No tasks yet").foregroundStyle(CloudTheme.textSecondary)
                        }
                        ForEach(project.tasks.sorted { !$0.isCompleted && $1.isCompleted }) { task in
                            HStack(spacing: 12) {
                                CheckCircle(isOn: task.isCompleted) {
                                    withAnimation(CloudTheme.springAnimation) { store.toggleProjectTask(project.id, taskID: task.id) }
                                }
                                Text(task.title)
                                    .strikethrough(task.isCompleted)
                                    .foregroundStyle(task.isCompleted ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                                Spacer()
                                if let due = task.dueDate {
                                    Text(due.shortDueLabel).font(.caption).foregroundStyle(CloudTheme.textSecondary)
                                }
                            }
                            .swipeActions {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    withAnimation { store.deleteProjectTask(project.id, taskID: task.id) }
                                }
                            }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .cloudBackground()
                .navigationTitle(project.name)
                .toolbar {
                    Button("Rename") {
                        newName = project.name
                        isRenaming = true
                    }
                }
                .alert("Rename Project", isPresented: $isRenaming) {
                    TextField("Name", text: $newName)
                    Button("Cancel", role: .cancel) {}
                    Button("Save") {
                        let trimmed = newName.trimmingCharacters(in: .whitespaces)
                        if !trimmed.isEmpty { store.renameProject(project, to: trimmed) }
                    }
                }
            } else {
                ContentUnavailableView("Project removed", systemImage: "folder.badge.minus")
            }
        }
    }
}
