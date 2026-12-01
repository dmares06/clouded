import SwiftUI

/// Type or dictate everything on your mind; Clouded splits it into separate items you can turn
/// into tasks. Dates in an item ("call mom Friday") become the task's due date.
struct BrainDumpListView: View {
    @EnvironmentObject private var store: DataStore
    @State private var draft = ""
    @State private var expanded: Set<UUID> = []
    @StateObject private var speech = SpeechCapture()
    /// What was typed before dictation started, so spoken words are appended to it.
    @State private var draftBeforeDictation = ""
    @FocusState private var isComposing: Bool

    var body: some View {
        List {
            Section {
                composer
            } footer: {
                Text("Tap Dictate to talk it out. Each sentence becomes an item, and dates like “Friday at 3pm” become due dates.")
            }

            if store.brainDumps.isEmpty {
                ContentUnavailableView {
                    Label("Clear head", systemImage: "brain")
                } description: {
                    Text("Your brain dumps from iPhone and Mac show up here.")
                }
                .listRowBackground(Color.clear)
            }

            ForEach(store.brainDumps) { dump in
                Section {
                    DisclosureGroup(isExpanded: expansion(for: dump.id)) {
                        ForEach(Array(dump.structuredItems.enumerated()), id: \.offset) { _, item in
                            itemRow(item)
                        }
                        if dump.structuredItems.count > 1 {
                            Button("Add all as tasks", systemImage: "checklist") { addAll(dump) }
                                .font(.subheadline.weight(.semibold))
                        }
                    } label: {
                        dumpHeader(dump)
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            withAnimation { store.deleteBrainDump(dump) }
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .onChange(of: speech.transcript) { _, spoken in
            guard !spoken.isEmpty else { return }
            draft = [draftBeforeDictation, spoken].filter { !$0.isEmpty }.joined(separator: " ")
        }
        .onDisappear { speech.stop() }
        .toolbar {
            ToolbarItem(placement: .keyboard) {
                HStack {
                    Spacer()
                    Button("Done") { isComposing = false }
                }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("What's on your mind?", text: $draft, axis: .vertical)
                .lineLimit(3...10)
                .focused($isComposing)
            if let message = speech.errorMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(CloudTheme.dangerRed)
            }
            HStack {
                DictationButton(speech: speech) { draftBeforeDictation = draft }
                Spacer()
                Button(action: capture) {
                    Label("Capture", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.vertical, 4)
    }

    private func dumpHeader(_ dump: BrainDump) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(dump.title)
                .font(.headline)
                .foregroundStyle(CloudTheme.textPrimary)
                .lineLimit(1)
            Text("\(dump.createdAt.formatted(.relative(presentation: .named))) · \(dump.structuredItems.count) items")
                .font(.caption)
                .foregroundStyle(CloudTheme.textSecondary)
        }
    }

    private func itemRow(_ item: String) -> some View {
        let isTask = hasTask(titled: item)
        let parsed = SmartCapture.parse(item)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item)
                    .foregroundStyle(CloudTheme.textPrimary)
                if let due = parsed.dueDate {
                    Label(DueLabel.text(for: due, hasTime: parsed.hasDueTime), systemImage: "calendar")
                        .labelStyle(CompactLabelStyle())
                        .font(.caption)
                        .foregroundStyle(CloudTheme.textSecondary)
                }
            }
            Spacer(minLength: 8)
            Button {
                withAnimation(CloudTheme.springAnimation) { store.convertDumpItemToTask(item) }
            } label: {
                Image(systemName: isTask ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundStyle(isTask ? AnyShapeStyle(CloudTheme.checkGreen) : AnyShapeStyle(CloudTheme.accentBlue))
            }
            .buttonStyle(.plain)
            .disabled(isTask)
            .accessibilityLabel(isTask ? "Already a task" : "Add as task")
        }
    }

    private func capture() {
        speech.stop()
        guard let dump = store.addBrainDump(rawText: draft) else { return }
        draft = ""
        isComposing = false
        withAnimation { _ = expanded.insert(dump.id) }
    }

    private func addAll(_ dump: BrainDump) {
        withAnimation(CloudTheme.springAnimation) {
            dump.structuredItems
                .filter { !hasTask(titled: $0) }
                .forEach { store.convertDumpItemToTask($0) }
        }
    }

    private func hasTask(titled title: String) -> Bool {
        // Tasks are saved without the date words, so compare against the parsed title.
        let taskTitle = SmartCapture.parse(title).title
        return store.todos.contains { $0.title.caseInsensitiveCompare(taskTitle) == .orderedSame }
    }

    private func expansion(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { expanded.contains(id) },
            set: { isOpen in
                if isOpen { expanded.insert(id) } else { expanded.remove(id) }
            }
        )
    }
}
