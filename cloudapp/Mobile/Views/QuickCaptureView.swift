import SwiftUI

/// A small sheet for getting something out of your head fast: type or dictate, then save it as a
/// task or a brain dump. Opened from the Lock Screen button, the Today toolbar and `clouded://capture`.
struct QuickCaptureView: View {
    private enum Kind: String, CaseIterable, Identifiable {
        case task = "Task"
        case brainDump = "Brain dump"
        var id: String { rawValue }
    }

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: DataStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var speech = SpeechCapture()
    @State private var text = ""
    @State private var kind = Kind.task
    /// What was typed before dictation started, so spoken words are appended to it.
    @State private var textBeforeDictation = ""
    @FocusState private var isTyping: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Save as", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                TextField(kind == .task ? "Call mom Friday at 3pm" : "Everything on your mind…", text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($isTyping)
                    .padding(12)
                    .background(CloudTheme.cloudWhite, in: RoundedRectangle(cornerRadius: CloudTheme.smallCorner))
                    .overlay(RoundedRectangle(cornerRadius: CloudTheme.smallCorner).stroke(CloudTheme.borderBlue, lineWidth: 1))

                if kind == .task, let preview = taskPreview {
                    Label(preview, systemImage: "sparkles")
                        .font(.caption)
                        .foregroundStyle(CloudTheme.textSecondary)
                }
                if let message = speech.errorMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(CloudTheme.dangerRed)
                }

                HStack {
                    DictationButton(speech: speech) { textBeforeDictation = text }
                    Spacer()
                    Button(action: save) {
                        Label("Save", systemImage: "arrow.up.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmed.isEmpty)
                }
                Spacer(minLength: 0)
            }
            .padding()
            .cloudBackground()
            .navigationTitle("Quick capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { isTyping = true }
            .onChange(of: speech.transcript) { _, spoken in
                guard !spoken.isEmpty else { return }
                text = [textBeforeDictation, spoken].filter { !$0.isEmpty }.joined(separator: " ")
            }
            .onDisappear { speech.stop() }
        }
        .presentationDetents([.medium, .large])
    }

    /// Shows what Clouded understood, e.g. "Due Tomorrow 3:00 PM · repeats every week".
    private var taskPreview: String? {
        guard !trimmed.isEmpty else { return nil }
        let parsed = SmartCapture.parse(trimmed)
        var parts: [String] = []
        if let due = parsed.dueDate { parts.append("Due \(DueLabel.text(for: due, hasTime: parsed.hasDueTime))") }
        if let recurrence = parsed.recurrence { parts.append(recurrence.label.lowercased()) }
        if let id = SmartCapture.suggestCategory(for: parsed.title, categories: store.categories, todos: store.todos),
           let category = store.category(for: id) {
            parts.append(category.name)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func save() {
        speech.stop()
        switch kind {
        case .task: model.captureTask(trimmed)
        case .brainDump: store.addBrainDump(rawText: trimmed)
        }
        dismiss()
    }
}

/// Mic button that starts and stops live dictation.
struct DictationButton: View {
    @ObservedObject var speech: SpeechCapture
    /// Called just before listening starts.
    var onStart: () -> Void = {}

    var body: some View {
        Button {
            if !speech.isRecording { onStart() }
            speech.toggle()
        } label: {
            Label(speech.isRecording ? "Stop" : "Dictate", systemImage: speech.isRecording ? "stop.circle.fill" : "mic.fill")
                .symbolEffect(.pulse, isActive: speech.isRecording)
        }
        .buttonStyle(.bordered)
        .tint(speech.isRecording ? CloudTheme.dangerRed : CloudTheme.accentBlue)
        .sensoryFeedback(.impact, trigger: speech.isRecording)
    }
}
