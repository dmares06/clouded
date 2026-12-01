import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct NotesView: View {
    @ObservedObject var dataStore: DataStore
    var notificationManager: NotificationManager?
    var calendarManager: CalendarManager?
    @State private var editingID: UUID?
    @State private var editText = ""
    @State private var expandedNoteIDs: Set<UUID> = []
    @State private var showingNotificationSheet: UUID?
    @State private var notificationDate = Date().addingTimeInterval(3600) // Default 1 hour from now
    @State private var notificationErrorMessage: String?
    private let reminderPrefix = "[Reminder] "

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Header
            HStack {
                Image(systemName: "note.text")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CloudTheme.accentBlue)
                Text("Notes")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)
                Spacer()

                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(CloudTheme.gradient)
                    .onTapGesture {
                        withAnimation(CloudTheme.springAnimation) {
                            let note = dataStore.addNote()
                            editingID = note.id
                            editText = ""
                        }
                    }
            }

            if let notificationErrorMessage {
                Text(notificationErrorMessage)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(6)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onTapGesture {
                        self.notificationErrorMessage = nil
                    }
            }

            if dataStore.notes.isEmpty {
                Text("Tap + to jot something down")
                    .font(.system(size: 11))
                    .foregroundStyle(CloudTheme.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(dataStore.notes) { note in
                            noteRow(note)
                        }
                    }
                }
            }
        }
        .sheet(item: Binding(
            get: { showingNotificationSheet.flatMap { id in dataStore.notes.first(where: { $0.id == id }) } },
            set: { showingNotificationSheet = $0?.id }
        )) { note in
            NotificationSheetView(
                note: note,
                notificationDate: $notificationDate,
                onSave: {
                    createNotification(for: note)
                    showingNotificationSheet = nil
                },
                onCancel: {
                    showingNotificationSheet = nil
                }
            )
        }
        .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
            CloudDragPayload.load(from: providers) { payload in
                addDroppedNote(payload)
            }
        }
    }
    
    private func createNotification(for note: NoteItem) {
        guard let notificationManager = notificationManager else { return }
        let trimmedContent = strippedReminderPrefix(from: note.content).trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmedContent
            .components(separatedBy: .newlines)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let notificationTitle = (title?.isEmpty == false) ? title! : "Note Reminder"
        
        Task { @MainActor in
            do {
                try await notificationManager.addNotification(
                    title: notificationTitle,
                    body: trimmedContent,
                    scheduledDate: notificationDate
                )
                if !isReminderNote(note) {
                    dataStore.updateNote(note, content: "\(reminderPrefix)\(trimmedContent)")
                }
                notificationErrorMessage = nil
            } catch {
                notificationErrorMessage = error.localizedDescription
            }
        }
    }

    private func noteRow(_ note: NoteItem) -> some View {
        let isExpanded = expandedNoteIDs.contains(note.id)
        let isEditing = editingID == note.id

        return VStack(alignment: .leading, spacing: 0) {
            if isEditing {
                HStack(spacing: 6) {
                    SubmitTextField(
                        placeholder: "Type a note...",
                        text: $editText,
                        font: .systemFont(ofSize: 13, weight: .medium),
                        textColor: NSColor(red: 0.07, green: 0.09, blue: 0.15, alpha: 1.0),
                        placeholderColor: NSColor(red: 0.30, green: 0.36, blue: 0.46, alpha: 1.0),
                        minHeight: 22,
                        onSubmit: { saveNote(note) }
                    )
                    .frame(maxWidth: .infinity)

                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(CloudTheme.checkGreen)
                        .onTapGesture {
                            saveNote(note)
                        }
                }
            } else {
                HStack(alignment: .top, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayContent(for: note))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(note.content.isEmpty ? CloudTheme.textSecondary : CloudTheme.textPrimary)
                            .lineLimit(isExpanded ? nil : 1)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if let reminderText = reminderText(for: note) {
                            HStack(spacing: 3) {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 7, weight: .bold))
                                Text(reminderText)
                                    .font(.system(size: 8, weight: .bold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(CloudTheme.accentBlue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(CloudTheme.accentBlue.opacity(0.1))
                            .clipShape(Capsule())
                            .help("This note has a scheduled notification")
                        }

                        if isExpanded {
                            Text(note.updatedAt, style: .relative)
                                .font(.system(size: 9))
                                .foregroundStyle(CloudTheme.textSecondary)
                                .padding(.top, 2)

                            HStack(spacing: 8) {
                                HStack(spacing: 4) {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 9, weight: .medium))
                                    Text("Edit")
                                        .font(.system(size: 9, weight: .semibold))
                                }
                                .foregroundStyle(CloudTheme.accentBlue)
                                .onTapGesture {
                                    editingID = note.id
                                    editText = strippedReminderPrefix(from: note.content)
                                }
                                
                                if notificationManager != nil {
                                    HStack(spacing: 4) {
                                        Image(systemName: "bell")
                                            .font(.system(size: 9, weight: .medium))
                                        Text("Remind")
                                            .font(.system(size: 9, weight: .semibold))
                                    }
                                    .foregroundStyle(CloudTheme.accentBlue)
                                    .onTapGesture {
                                        showingNotificationSheet = note.id
                                        notificationDate = Date().addingTimeInterval(3600)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }

                    // Bell icon for quick notification creation
                    if notificationManager != nil && !isExpanded {
                        Button {
                            showingNotificationSheet = note.id
                            notificationDate = Date().addingTimeInterval(3600)
                        } label: {
                            Image(systemName: "bell.badge")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(CloudTheme.accentBlue.opacity(0.6))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("Set reminder")
                    }

                    Button {
                        withAnimation(CloudTheme.springAnimation) {
                            dataStore.deleteNote(note)
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(CloudTheme.accentBlue.opacity(0.4))
                            .frame(width: 16, height: 18)
                    }
                    .buttonStyle(.plain)
                    .help("Delete note")
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(CloudTheme.springAnimation) {
                        if isExpanded {
                            expandedNoteIDs.remove(note.id)
                        } else {
                            expandedNoteIDs.insert(note.id)
                        }
                    }
                }
            }
        }
        .padding(7)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke((isExpanded || isEditing) ? CloudTheme.accentBlue.opacity(0.3) : CloudTheme.borderBlue, lineWidth: 1)
        )
        .onDrag {
            CloudDragPayload(kind: .note, id: note.id, text: note.content).itemProvider
        }
    }

    private func saveNote(_ note: NoteItem) {
        let content = isReminderNote(note) && !editText.hasPrefix(reminderPrefix)
            ? "\(reminderPrefix)\(editText)"
            : editText
        dataStore.updateNote(note, content: content)
        editingID = nil
    }

    private func addDroppedNote(_ payload: CloudDragPayload) {
        let content = payload.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, payload.kind != .note else { return }
        withAnimation(CloudTheme.springAnimation) {
            _ = dataStore.addNote(content: content)
            dataStore.deleteDraggedPayload(payload, calendarManager: calendarManager)
        }
    }

    private func displayContent(for note: NoteItem) -> String {
        let content = strippedReminderPrefix(from: note.content)
        return content.isEmpty ? "Empty note" : content
    }

    private func strippedReminderPrefix(from content: String) -> String {
        if content.hasPrefix(reminderPrefix) {
            return String(content.dropFirst(reminderPrefix.count))
        }
        return content
    }

    private func isReminderNote(_ note: NoteItem) -> Bool {
        note.content.hasPrefix(reminderPrefix)
    }

    private func reminderText(for note: NoteItem) -> String? {
        let content = strippedReminderPrefix(from: note.content).trimmingCharacters(in: .whitespacesAndNewlines)
        guard isReminderNote(note) || matchingNotification(for: content) != nil else { return nil }

        if let notification = matchingNotification(for: content), let fireDate = notification.nextFireDate {
            return "Reminder \(Self.shortDateString(fireDate))"
        }
        return "Reminder"
    }

    private func matchingNotification(for content: String) -> NotificationItem? {
        guard let notificationManager = notificationManager else { return nil }
        let firstLine = content
            .components(separatedBy: .newlines)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? content

        return notificationManager.notifications.first { notification in
            notification.isEnabled &&
            (notification.title.localizedCaseInsensitiveCompare(firstLine) == .orderedSame ||
             notification.title.localizedCaseInsensitiveCompare(content) == .orderedSame ||
             notification.body.localizedCaseInsensitiveContains(content))
        }
    }

    private static func shortDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d h:mm a"
        return formatter.string(from: date)
    }
}

// MARK: - Multiline Submit Field

struct SubmitTextField: View {
    let placeholder: String
    @Binding var text: String
    var font: NSFont
    var textColor: NSColor
    var placeholderColor: NSColor
    var minHeight: CGFloat
    var onSubmit: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(Font(font))
                    .foregroundStyle(Color(nsColor: placeholderColor))
                    .padding(.top, 2)
                    .allowsHitTesting(false)
            }

            SubmitTextView(
                text: $text,
                font: font,
                textColor: textColor,
                onSubmit: onSubmit
            )
        }
        .frame(minHeight: minHeight)
    }
}

struct SubmitTextView: NSViewRepresentable {
    @Binding var text: String
    var font: NSFont
    var textColor: NSColor
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.font = font
        textView.textColor = textColor
        textView.insertionPointColor = textColor
        textView.string = text
        textView.textContainerInset = NSSize(width: 0, height: 0)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        scrollView.documentView = textView

        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
        }
        textView.font = font
        textView.textColor = textColor
        textView.insertionPointColor = textColor
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SubmitTextView

        init(_ parent: SubmitTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)) else {
                return false
            }

            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertText("\n", replacementRange: textView.selectedRange())
                parent.text = textView.string
            } else {
                parent.onSubmit()
            }
            return true
        }
    }
}
// MARK: - Notification Sheet

struct NotificationSheetView: View {
    let note: NoteItem
    @Binding var notificationDate: Date
    let onSave: () -> Void
    let onCancel: () -> Void
    
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("New Notification")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(CloudTheme.textPrimary)
                
                Spacer()
                
                Button("Cancel") {
                    onCancel()
                }
                .buttonStyle(.plain)
                .foregroundStyle(CloudTheme.accentBlue)
                .font(.system(size: 12, weight: .medium))
            }
            
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Title")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CloudTheme.textSecondary)
                    
                    Text(note.content)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(CloudTheme.textPrimary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(CloudTheme.borderBlue, lineWidth: 1)
                        )
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text("Date and time")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(CloudTheme.textSecondary)
                    
                    DatePicker("", selection: $notificationDate, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.compact)
                        .labelsHidden()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            
            Button(action: {
                onSave()
            }) {
                Text("Schedule Notification")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(CloudTheme.accentBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(width: 300)
        .background(CloudTheme.surfaceBlue)
    }
}
