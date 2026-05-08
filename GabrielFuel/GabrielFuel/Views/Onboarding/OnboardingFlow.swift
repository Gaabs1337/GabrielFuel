import SwiftUI
import SwiftData
import UserNotifications

/// Multi-step first-launch onboarding. Presented as a full-screen cover when
/// `UserSettings.hasSeenOnboarding == false`. User can skip at any time via the
/// "Überspringen" button. Last step writes `hasSeenOnboarding = true`.
struct OnboardingFlow: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var healthKitService: HealthKitService
    @Bindable var settings: UserSettings

    @State private var pageIndex: Int = 0
    @State private var initialGoal: Double = 2000

    private let totalPages = 6  // Welcome, Logging, Adaptive, HK, Push, Goal

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#FFF5E8"), Color(hex: "#FFFFFF")],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar: skip + progress
                HStack {
                    if pageIndex < totalPages - 1 {
                        Button("Überspringen") { complete() }
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(pageIndex + 1) / \(totalPages)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)

                Spacer(minLength: 0)

                // Pages
                TabView(selection: $pageIndex) {
                    welcomePage.tag(0)
                    loggingPage.tag(1)
                    adaptivePage.tag(2)
                    healthKitPage.tag(3)
                    pushPage.tag(4)
                    goalPage.tag(5)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .indexViewStyle(.page(backgroundDisplayMode: .never))

                // Bottom navigation
                HStack(spacing: 12) {
                    if pageIndex > 0 {
                        Button {
                            withAnimation { pageIndex -= 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                    Button(action: nextOrComplete) {
                        Text(pageIndex == totalPages - 1 ? "Los geht's" : "Weiter")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
    }

    // MARK: Pages

    private var welcomePage: some View {
        VStack(spacing: 24) {
            Image(systemName: "fork.knife.circle.fill")
                .font(.system(size: 80))
                .foregroundStyle(LinearGradient(
                    colors: [Color(hex: "#FF9A00"), Color(hex: "#FF6B00")],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
            VStack(spacing: 12) {
                Text("Willkommen bei GabrielFuel")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                Text("Werbefrei. Privat. Mit echtem adaptivem Algorithmus.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
        }
    }

    private var loggingPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Mahlzeiten loggen")
                .font(.title.bold())
                .padding(.horizontal, 24)
            Text("Tippe auf der Startseite auf eine Mahlzeit (Frühstück, Mittag, Abend, Snacks) oder den orangen Button.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
            VStack(spacing: 14) {
                bulletRow(icon: "magnifyingglass", color: .blue,
                          title: "Suche",
                          text: "Lokale Datenbank + OpenFoodFacts (DACH-Raum bevorzugt)")
                bulletRow(icon: "barcode.viewfinder", color: .purple,
                          title: "Barcode-Scan",
                          text: "Kamera scannt EAN/UPC, ruft Nährwerte ab")
                bulletRow(icon: "plus.circle", color: .orange,
                          title: "Quick-Add",
                          text: "Nur Kalorien eingeben, in 5 Sekunden geloggt")
                bulletRow(icon: "book.closed", color: .green,
                          title: "Rezept",
                          text: "Wiederkehrende Mahlzeiten als Template speichern und mit einem Tap loggen")
            }
            .padding(.horizontal, 24)
            Spacer()
        }
    }

    private var adaptivePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Adaptiver Modus")
                .font(.title.bold())
                .padding(.horizontal, 24)
            Text("Statt eines starren Kalorienziels passt sich dein Plan wöchentlich an deinen echten Verlauf an.")
                .font(.body)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 24)
            VStack(spacing: 12) {
                bulletRow(icon: "chart.line.uptrend.xyaxis", color: .blue,
                          title: "EWMA-Trend-Gewicht",
                          text: "Glättet Wasser-Schwankungen — du siehst die echte Entwicklung")
                bulletRow(icon: "calendar.badge.clock", color: .green,
                          title: "Wöchentlicher Check-in",
                          text: "Sonntag: Empfehlung mit Forecast. Du übernimmst, editierst oder skippst.")
                bulletRow(icon: "shield.fill", color: .red,
                          title: "Sanft & ehrlich",
                          text: "Maximal ±150 kcal/Woche. Bei zu wenig Daten: keine Empfehlung.")
            }
            .padding(.horizontal, 24)
            Text("Aktivierst du später unter Einstellungen → Tagesziel.")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 24)
            Spacer()
        }
    }

    @State private var hkRequested = false
    @State private var hkGranted = false

    private var healthKitPage: some View {
        VStack(spacing: 24) {
            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 80))
                .foregroundStyle(.red)
            Text("Apple Health verbinden")
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text("Optional — verbessert die TDEE-Schätzung des adaptiven Modus erheblich. Du kannst es jederzeit in den Einstellungen wechseln.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if hkGranted {
                Label("Verbunden", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
            } else if !hkRequested {
                Button("Apple Health-Zugriff erlauben") {
                    Task { await requestHealthKit() }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("OK — wir machen ohne weiter.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    @State private var pushRequested = false
    @State private var pushGranted = false
    @State private var reminderHour: Int = 19

    private var pushPage: some View {
        VStack(spacing: 20) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 72))
                .foregroundStyle(.blue)
            Text("Erinnerungen")
                .font(.title.bold())
            Text("Optional — täglicher Logging-Reminder + Sonntag-Check-in (nur wenn adaptiver Modus aktiv).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if pushGranted {
                Label("Erlaubt", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
                VStack(spacing: 8) {
                    Text("Tägliche Erinnerung um")
                        .font(.subheadline)
                    Picker("Stunde", selection: $reminderHour) {
                        ForEach(6...23, id: \.self) { h in
                            Text(String(format: "%02d:00", h)).tag(h)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 120)
                }
            } else if !pushRequested {
                Button("Erinnerungen erlauben") {
                    Task { await requestPush() }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("OK — wir machen ohne weiter.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private var goalPage: some View {
        VStack(spacing: 24) {
            Image(systemName: "target")
                .font(.system(size: 72))
                .foregroundStyle(.orange)
            Text("Tägliches Kalorienziel")
                .font(.title.bold())
            Text("Kannst du jederzeit ändern. Wenn du den adaptiven Modus später aktivierst, übernimmt der Algorithmus die Anpassung für dich.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            HStack {
                TextField("2000", value: $initialGoal, format: .number)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .keyboardType(.numberPad)
                    .frame(width: 160)
                Text("kcal").font(.title2).foregroundStyle(.secondary)
            }
            .padding()
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))

            Spacer()
        }
        .padding(.horizontal, 24)
    }

    // MARK: Helpers

    private func bulletRow(icon: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 32, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func nextOrComplete() {
        if pageIndex < totalPages - 1 {
            withAnimation { pageIndex += 1 }
        } else {
            complete()
        }
    }

    private func requestHealthKit() async {
        hkRequested = true
        do {
            try await healthKitService.requestAuthorization()
            await MainActor.run {
                hkGranted = true
                settings.healthKitSyncEnabled = true
            }
        } catch {
            // Permission denied — user can opt in later in Settings
        }
    }

    private func requestPush() async {
        pushRequested = true
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .badge, .sound])
            await MainActor.run {
                pushGranted = granted
                if granted {
                    settings.wantsLoggingReminder = true
                    settings.loggingReminderHour = reminderHour
                    // Sunday check-in reminder defaults to enabled when adaptive mode activates;
                    // not turned on here yet because adaptive isn't activated during onboarding.
                }
            }
        } catch {
            // Permission denied — user can opt in later
        }
    }

    private func complete() {
        // Persist any remaining state
        if pushGranted {
            settings.loggingReminderHour = reminderHour
        }
        settings.dailyCalorieGoal = initialGoal
        settings.hasSeenOnboarding = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        // Schedule notifications now that user prefs are written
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
