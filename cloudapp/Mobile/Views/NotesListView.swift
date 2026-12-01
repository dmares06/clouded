import SwiftUI

/// Navigation value for opening a note, distinct from project IDs.
struct NoteRoute: Hashable {
    let id: UUID
}

/// Notes, newest first, with search. New notes open straight into the editor.
struct NotesListView: View {
    @EnvironmentObject private var store: DataStore
    @Binding var path: [NoteRoute]
    @State private var query = ""

    private var filteredNotes: [NoteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return store.notes }
        return store.notes.filter { $0.content.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        List {
            if store.notes.isEmpty {
                ContentUnavailableView {
                    Label("No notes yet", systemImage: "note.text")
                } description: {
                    Text("Tap the pencil to write one. Notes sync with your Mac.")
                }
                .listRowBackground(Color.clear)
            } else if filteredNotes.isEmpty {
                ContentUnavailableView.search(text: query)
                    .listRowBackground(Color.clear)
            }

            ForEach(filteredNotes) { note in
                NavigationLink(value: NoteRoute(id: note.id)) {
                    NoteRow(note: note)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        withAnimation { store.deleteNote(note) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .searchable(text: $query, prompt: "Search notes")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Note", systemImage: "square.and.pencil", action: newNote)
            }
        }
        .navigationDestination(for: NoteRoute.self) { NoteEditorView(noteID: $0.id) }
    }

    private func newNote() {
        let note = store.addNote()
        path.append(NoteRoute(id: note.id))
    }
}

private struct NoteRow: View {
    let note: NoteItem

    private var lines: [Substring] {
        note.content.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lines.first.map(String.init) ?? "New note")
                .font(.headline)
                .foregroundStyle(lines.isEmpty ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(note.updatedAt.formatted(.relative(presentation: .named)))
                if lines.count > 1 {
                    Text(lines.dropFirst().joined(separator: " "))
                        .lineLimit(1)
                }
            }
            .font(.subheadline)
            .foregroundStyle(CloudTheme.textSecondary)
        }
        .padding(.vertical, 2)
    }
}

/// Full-screen note editor. Saves shortly after typing pauses and when leaving;
/// a note left empty is removed.
struct NoteEditorView: View {
    let noteID: UUID
    @EnvironmentObject private var store: DataStore
    @State private var text = ""
    @State private var pendingSave: Task<Void, Never>?
    @State private var hasLoaded = false
    @FocusState private var isFocused: Bool

    private static let saveDelay: Duration = .milliseconds(600)

    var body: some View {
        TextEditor(text: $text)
            .focused($isFocused)
            .font(.body)
            .foregroundStyle(CloudTheme.textPrimary)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 12)
            .background(CloudTheme.cloudWhite)
            .navigationTitle(text.split(whereSeparator: \.isNewline).first.map(String.init) ?? "New Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !text.isEmpty {
                        ShareLink(item: text)
                    }
                    if isFocused {
                        Button("Done") { isFocused = false }
                    }
                }
            }
            .onAppear(perform: load)
            .onChange(of: text) { _, _ in scheduleSave() }
            .onDisappear(perform: finish)
    }

    private func load() {
        guard !hasLoaded, let note = store.notes.first(where: { $0.id == noteID }) else { return }
        hasLoaded = true
        text = note.content
        if note.content.isEmpty {
            isFocused = true
        }
    }

    private func scheduleSave() {
        guard hasLoaded else { return }
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            save()
        }
    }

    private func save() {
        guard let note = store.notes.first(where: { $0.id == noteID }), note.content != text else { return }
        store.updateNote(note, content: text)
    }

    private func finish() {
        pendingSave?.cancel()
        guard let note = store.notes.first(where: { $0.id == noteID }) else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            store.deleteNote(note)
        } else {
            save()
        }
    }
}
