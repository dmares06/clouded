import SwiftUI

struct NotificationsView: View {
    @ObservedObject var notificationManager: NotificationManager
    @ObservedObject var dataStore: DataStore
    @State private var showingAddSheet = false
    @State private var newTitle = ""
    @State private var newBody = ""
    @State private var newDate = Date().addingTimeInterval(3600) // 1 hour from now
    @State private var isRecurring = false
    @State private var recurrenceType: NotificationItem.RecurrenceType = .daily
    @State private var selectedCategoryID: UUID?
    @State private var errorMessage: String?
    
    var body: some View {
        VStack(spacing: 8) {
            // Header
            HStack {
                Image(systemName: "bell.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CloudTheme.accentBlue)
                Text("Notifications")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(CloudTheme.accentBlue)
                
                let activeCount = notificationManager.notifications.filter { $0.isEnabled }.count
                if activeCount > 0 {
                    Text("\(activeCount)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(CloudTheme.textOnAccent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(CloudTheme.accentBlue)
                        .clipShape(Capsule())
                }
                
                Spacer()
                
                // Add button
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(CloudTheme.gradient)
                    .onTapGesture {
                        showingAddSheet = true
                    }
            }
            
            // Authorization status
            if notificationManager.authorizationStatus == .denied {
                Text("Notifications disabled in System Settings")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(6)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            
            // Error message
            if let error = errorMessage {
                Text(error)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.red)
                    .padding(6)
                    .background(Color.red.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .onTapGesture { errorMessage = nil }
            }
            
            // Notifications list
            if notificationManager.notifications.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "bell.slash")
                        .font(.system(size: 24))
                        .foregroundStyle(CloudTheme.gradient)
                    Text("No notifications scheduled")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(CloudTheme.textPrimary)
                }
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 3) {
                        let active = notificationManager.notifications.filter { $0.isEnabled }.sorted { $0.scheduledDate < $1.scheduledDate }
                        let disabled = notificationManager.notifications.filter { !$0.isEnabled }
                        
                        ForEach(active) { notification in
                            notificationRow(notification)
                        }
                        
                        if !disabled.isEmpty {
                            Divider().padding(.vertical, 4)
                            ForEach(disabled) { notification in
                                notificationRow(notification)
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            addNotificationSheet
        }
    }
    
    // MARK: - Notification Row
    
    private func notificationRow(_ notification: NotificationItem) -> some View {
        HStack(spacing: 8) {
            // Bell icon / toggle
            Image(systemName: notification.isEnabled ? "bell.fill" : "bell.slash.fill")
                .font(.system(size: 13))
                .foregroundStyle(notification.isEnabled ? CloudTheme.accentBlue : CloudTheme.textSecondary)
                .onTapGesture {
                    Task {
                        do {
                            try await notificationManager.toggleNotification(notification)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                }
            
            VStack(alignment: .leading, spacing: 2) {
                Text(notification.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(notification.isEnabled ? CloudTheme.textPrimary : CloudTheme.textSecondary)
                    .lineLimit(1)
                
                HStack(spacing: 4) {
                    // Time info
                    if let nextDate = notification.nextFireDate {
                        Text(formatDate(nextDate))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(CloudTheme.accentBlue)
                        
                        Text("•")
                            .font(.system(size: 8))
                            .foregroundStyle(CloudTheme.textSecondary)
                        
                        Text(notification.formattedTimeUntil)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(CloudTheme.textSecondary)
                    } else {
                        Text("Passed")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(CloudTheme.textSecondary)
                    }
                    
                    // Recurrence badge
                    if notification.isRecurring, let type = notification.recurrenceType {
                        Text(type.description)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(CloudTheme.accentBlue)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(CloudTheme.accentBlue.opacity(0.1))
                            .clipShape(Capsule())
                    }
                    
                    // Category
                    if let cat = dataStore.category(for: notification.categoryID) {
                        Text(cat.name)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(cat.color)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(cat.color.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            // Delete button
            Image(systemName: "xmark")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(CloudTheme.accentBlue.opacity(0.4))
                .onTapGesture {
                    withAnimation(CloudTheme.springAnimation) {
                        notificationManager.deleteNotification(notification)
                    }
                }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(Color.white.opacity(notification.isEnabled ? 0.7 : 0.4))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .opacity(notification.isEnabled ? 1 : 0.6)
    }
    
    // MARK: - Add Notification Sheet
    
    private var addNotificationSheet: some View {
        VStack(spacing: 12) {
            HStack {
                Text("New Notification")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(CloudTheme.textPrimary)
                Spacer()
                Button("Cancel") {
                    showingAddSheet = false
                    resetForm()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CloudTheme.accentBlue)
            }
            
            // Title
            TextField("Notification title", text: $newTitle, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(CloudTheme.textPrimary)
                .lineLimit(1...3)
                .padding(8)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(CloudTheme.borderBlue, lineWidth: 1)
                )
            
            // Body (optional)
            TextField("Message (optional)", text: $newBody, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CloudTheme.textPrimary)
                .lineLimit(1...5)
                .padding(8)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(CloudTheme.borderBlue, lineWidth: 1)
                )
            
            // Date picker
            DatePicker("When", selection: $newDate, in: Date()...)
                .datePickerStyle(.compact)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CloudTheme.textPrimary)
                .padding(8)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(CloudTheme.borderBlue, lineWidth: 1)
                )
            
            // Recurring toggle
            Toggle("Repeat", isOn: $isRecurring)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(CloudTheme.textPrimary)
                .padding(8)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(CloudTheme.borderBlue, lineWidth: 1)
                )
            
            // Recurrence type picker
            if isRecurring {
                Picker("Repeat", selection: $recurrenceType) {
                    ForEach(NotificationItem.RecurrenceType.allCases, id: \.self) { type in
                        Text(type.description).tag(type)
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 11, weight: .medium))
                .padding(8)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(CloudTheme.borderBlue, lineWidth: 1)
                )
            }
            
            // Category picker
            if !dataStore.categories.isEmpty {
                Picker("Category", selection: $selectedCategoryID) {
                    Text("None").tag(nil as UUID?)
                    ForEach(dataStore.categories) { cat in
                        HStack {
                            Circle()
                                .fill(cat.color)
                                .frame(width: 8, height: 8)
                            Text(cat.name)
                        }
                        .tag(cat.id as UUID?)
                    }
                }
                .pickerStyle(.menu)
                .font(.system(size: 11, weight: .medium))
                .padding(8)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(CloudTheme.borderBlue, lineWidth: 1)
                )
            }
            
            // Create button
            Button {
                Task {
                    do {
                        try await notificationManager.addNotification(
                            title: newTitle,
                            body: newBody,
                            scheduledDate: newDate,
                            isRecurring: isRecurring,
                            recurrenceType: isRecurring ? recurrenceType : nil,
                            categoryID: selectedCategoryID
                        )
                        showingAddSheet = false
                        resetForm()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            } label: {
                Text("Schedule Notification")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(newTitle.isEmpty ? Color.gray : CloudTheme.accentBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(newTitle.isEmpty)
        }
        .padding(16)
        .frame(width: 300)
        .background(CloudTheme.surfaceBlue)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
    
    // MARK: - Helpers
    
    private func resetForm() {
        newTitle = ""
        newBody = ""
        newDate = Date().addingTimeInterval(3600)
        isRecurring = false
        recurrenceType = .daily
        selectedCategoryID = nil
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        let calendar = Calendar.current
        
        if calendar.isDateInToday(date) {
            formatter.dateFormat = "h:mm a"
            return "Today at " + formatter.string(from: date)
        } else if calendar.isDateInTomorrow(date) {
            formatter.dateFormat = "h:mm a"
            return "Tomorrow at " + formatter.string(from: date)
        } else {
            formatter.dateFormat = "MMM d, h:mm a"
            return formatter.string(from: date)
        }
    }
}
