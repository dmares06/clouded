import SwiftUI

/// First-launch tour: what Clouded does, then the three things worth turning on.
struct OnboardingView: View {
    @EnvironmentObject private var calendar: CalendarModel
    @EnvironmentObject private var reminders: TaskReminders
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0

    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                welcome.tag(0)
                calendarPage.tag(1)
                remindersPage.tag(2)
                widgetsPage.tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))

            Button(action: advance) {
                Text(page == pageCount - 1 ? "Get started" : "Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding([.horizontal, .bottom], 24)
            .padding(.top, 8)
        }
        .cloudBackground()
        .interactiveDismissDisabled()
    }

    private var welcome: some View {
        OnboardingPage(
            systemImage: "cloud.fill",
            title: "Welcome to Clouded",
            message: "Tasks, calendar and focus time in one place, and on your Lock Screen so you don't have to open anything to see what's next."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                bullet("text.badge.plus", "Type “Call mom Friday 3pm” and the date is set for you.")
                bullet("brain", "Brain dump by voice, then turn items into tasks.")
                bullet("arrow.triangle.2.circlepath.icloud", "Everything syncs with Clouded on your Mac.")
            }
        }
    }

    private var calendarPage: some View {
        OnboardingPage(
            systemImage: "calendar",
            title: "See your day in one list",
            message: "Connect your calendar and Today shows your events, your tasks and the free time between them."
        ) {
            if calendar.hasAccess {
                doneLabel("Calendar connected")
            } else {
                Button("Connect Calendar", systemImage: "calendar.badge.plus") {
                    Task { await calendar.requestAccess() }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var remindersPage: some View {
        OnboardingPage(
            systemImage: "bell.badge",
            title: "Never miss a due task",
            message: "Clouded reminds you at a task's due time, or at \(ReminderPlan.morningHour) AM on its due day. You can check it off right from the notification."
        ) {
            if reminders.isAuthorized {
                doneLabel("Reminders are on")
            } else {
                Button("Turn On Reminders", systemImage: "bell") {
                    Task { await reminders.requestAuthorization() }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var widgetsPage: some View {
        OnboardingPage(
            systemImage: "lock.iphone",
            title: "Put it on your Lock Screen",
            message: "Widgets are how Clouded stays in view."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                bullet("1.circle", "Long-press your Lock Screen and tap Customize.")
                bullet("2.circle", "Tap the widget area under the clock and choose Clouded.")
                bullet("3.circle", "Add Due Today, Next Event or Quick Capture.")
                bullet("mic", "Or just say “Add a task to Clouded” to Siri.")
            }
        }
    }

    private func bullet(_ systemImage: String, _ text: String) -> some View {
        Label {
            Text(text).foregroundStyle(CloudTheme.textPrimary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(CloudTheme.accentBlue)
        }
        .font(.subheadline)
    }

    private func doneLabel(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CloudTheme.checkGreen)
    }

    private func advance() {
        if page < pageCount - 1 {
            withAnimation { page += 1 }
        } else {
            dismiss()
        }
    }
}

private struct OnboardingPage<Content: View>: View {
    let systemImage: String
    let title: String
    let message: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: systemImage)
                    .font(.system(size: 60))
                    .foregroundStyle(CloudTheme.gradient)
                    .padding(.top, 48)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.title.weight(.bold))
                    .foregroundStyle(CloudTheme.textPrimary)
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.body)
                    .foregroundStyle(CloudTheme.textSecondary)
                    .multilineTextAlignment(.center)
                content
                    .padding(.top, 6)
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity)
        }
    }
}
