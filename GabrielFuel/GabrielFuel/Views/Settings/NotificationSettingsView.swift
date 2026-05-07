import SwiftUI
import SwiftData
import UserNotifications

/// Settings sheet for notification preferences. Toggles + time picker for daily reminder
/// and Sunday adaptive check-in reminder. Wires through NotificationScheduler on change.
struct NotificationSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var settings: UserSettings
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var showPermissionPrompt: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                if notificationStatus == .denied {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Benachrichtigungen blockiert", systemImage: "bell.slash.fill")
                                .foregroundStyle(.orange)
                            Text("Du hast die Berechtigung in den iOS-Einstellungen abgelehnt. Aktiviere sie dort um Erinnerungen zu erhalten.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("iOS-Einstellungen öffnen") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                } else if notificationStatus == .notDetermined {
                    Section {
                        Button("Benachrichtigungen erlauben") {
                            Task { await requestPermission() }
                        }
                    }
                }

                Section("Tägliche Erinnerung") {
                    Toggle("Aktiviert", isOn: Binding(
                        get: { settings.wantsLoggingReminder },
                        set: { newValue in
                            settings.wantsLoggingReminder = newValue
                            applySchedule()
                        }
                    ))
                    .disabled(notificationStatus != .authorized)

                    if settings.wantsLoggingReminder {
                        Picker("Uhrzeit", selection: Binding(
                            get: { settings.loggingReminderHour ?? 19 },
                            set: { newValue in
                                settings.loggingReminderHour = newValue
                                applySchedule()
                            }
                        )) {
                            ForEach(6...23, id: \.self) { h in
                                Text(String(format: "%02d:00", h)).tag(h)
                            }
                        }
                    }
                }

                Section("Wöchentlicher Check-in") {
                    Toggle("Sonntag 10:00 erinnern", isOn: Binding(
                        get: { settings.wantsCheckinReminder },
                        set: { newValue in
                            settings.wantsCheckinReminder = newValue
                            applySchedule()
                        }
                    ))
                    .disabled(notificationStatus != .authorized || !settings.adaptiveModeEnabled)

                    if !settings.adaptiveModeEnabled {
                        Text("Nur verfügbar wenn der adaptive Modus aktiv ist.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .navigationTitle("Benachrichtigungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .task { await refreshStatus() }
        }
    }

    private func refreshStatus() async {
        let center = UNUserNotificationCenter.current()
        let s = await center.notificationSettings()
        await MainActor.run {
            notificationStatus = s.authorizationStatus
        }
    }

    private func requestPermission() async {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            await MainActor.run {
                notificationStatus = granted ? .authorized : .denied
                if granted && settings.wantsLoggingReminder {
                    applySchedule()
                }
            }
        } catch {
            await refreshStatus()
        }
    }

    private func applySchedule() {
        let want = settings.wantsLoggingReminder
        let hour = settings.loggingReminderHour
        let wantCheckin = settings.wantsCheckinReminder
        let adaptive = settings.adaptiveModeEnabled
        Task {
            await NotificationScheduler.applyCurrentSettings(
                wantsLoggingReminder: want,
                loggingHour: hour,
                wantsCheckinReminder: wantCheckin,
                adaptiveModeEnabled: adaptive
            )
        }
    }
}
