import SwiftUI
import SwiftData
import UserNotifications

/// Settings sheet for notification preferences. Toggles + time picker for daily reminder
/// and Sunday adaptive check-in reminder. Wires through NotificationScheduler on change.
struct NotificationSettingsView: View {
    @AppStorage(WeeklyRecap.enabledKey) private var weeklyRecapEnabled = true
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var settings: UserSettings
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var showHourPicker: Bool = false

    var body: some View {
        Form {
            // Hero header
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Erinnerungen")
                        .font(.appHero)
                        .foregroundStyle(Color.textPrimary)
                    Text("Wann GabrielFuel dich unterstützen darf")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
                .padding(.horizontal, 16)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if notificationStatus == .denied {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Benachrichtigungen blockiert", systemImage: "bell.slash.fill")
                            .font(.appHeadline)
                            .foregroundStyle(Color.warningRed)
                        Text("Du hast die Berechtigung in den iOS-Einstellungen abgelehnt. Aktiviere sie dort um Erinnerungen zu erhalten.")
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                        Button("iOS-Einstellungen öffnen") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.appCaption)
                        .foregroundStyle(Color.seaGlass)
                    }
                }
            } else if notificationStatus == .notDetermined {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("GabrielFuel sendet dir nur die Erinnerungen, die du hier aktivierst – z. B. Log-Reminder, Wochenrückblick oder Check-in. Keine Werbung, kein Spam.")
                            .font(.appBody)
                            .foregroundStyle(Color.textSecondary)
                        Button {
                            Task { await requestPermission() }
                        } label: {
                            Text("Benachrichtigungen erlauben")
                                .primaryCTAStyle()
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("Tägliche Erinnerung") {
                Toggle("Aktiviert", isOn: Binding(
                    get: { settings.wantsLoggingReminder },
                    set: { newValue in
                        settings.wantsLoggingReminder = newValue
                        if newValue && settings.loggingReminderHour == nil {
                            settings.loggingReminderHour = 19
                        }
                        applySchedule()
                    }
                ))
                .font(.appHeadline)
                .disabled(notificationStatus != .authorized)

                if settings.wantsLoggingReminder {
                    Button {
                        showHourPicker = true
                    } label: {
                        HStack {
                            Text("Uhrzeit")
                                .font(.appHeadline)
                                .foregroundStyle(Color.textPrimary)
                            Spacer()
                            Text(String(format: "%02d:00", settings.loggingReminderHour ?? 19))
                                .font(.appBody)
                                .foregroundStyle(Color.textSecondary)
                                .monospacedDigit()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(notificationStatus != .authorized)
                }
            }

            Section {
                Toggle("Sonntag 19:00", isOn: $weeklyRecapEnabled)
                    .font(.appHeadline)
                    .disabled(notificationStatus != .authorized)
                    .onChange(of: weeklyRecapEnabled) { _, on in
                        if on {
                            NotificationCenter.default.post(name: .gfRefreshWeeklyRecap, object: nil)
                        } else {
                            Task { await WeeklyRecap.reschedule(content: nil) }
                        }
                    }
            } header: {
                Text("Wochenrückblick")
            } footer: {
                Text("Tage geloggt, Tage im Ziel, Ø Kalorien und Gewichtstrend der Woche.")
            }

            Section("Wöchentlicher Check-in") {
                Toggle("Sonntag 10:00 erinnern", isOn: Binding(
                    get: { settings.wantsCheckinReminder },
                    set: { newValue in
                        settings.wantsCheckinReminder = newValue
                        applySchedule()
                    }
                ))
                .font(.appHeadline)
                .disabled(notificationStatus != .authorized || !settings.adaptiveModeEnabled)

                if !settings.adaptiveModeEnabled {
                    Text("Nur verfügbar wenn der adaptive Modus aktiv ist.")
                        .font(.appCaption)
                        .foregroundStyle(Color.textTertiary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.bgPrimary)
        .contentMargins(.bottom, 108, for: .scrollContent)
        .tint(Color.seaGlass)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refreshStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await refreshStatus()
                    if notificationStatus == .authorized {
                        applySchedule()
                        NotificationCenter.default.post(name: .gfRefreshWeeklyRecap, object: nil)
                    }
                }
            }
        }
        .sheet(isPresented: $showHourPicker) {
            SelectionSheet(
                overline: "ERINNERUNG",
                title: "Uhrzeit",
                options: (6...23).map { h in (h, String(format: "%02d:00", h)) },
                selected: Binding(
                    get: { settings.loggingReminderHour ?? 19 },
                    set: { newValue in
                        settings.loggingReminderHour = newValue
                        applySchedule()
                    }
                )
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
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
                if granted {
                    applySchedule()
                    NotificationCenter.default.post(name: .gfRefreshWeeklyRecap, object: nil)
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
