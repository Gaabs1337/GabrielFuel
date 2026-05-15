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
            // Subtle vertical gradient on bgPrimary so the hero stays editorial,
            // not the orange wash of the legacy flow.
            LinearGradient(
                colors: [Color.bgPrimary, Color.bgSecondary],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar: skip + progress
                HStack {
                    if pageIndex < totalPages - 1 {
                        Button("Überspringen") { complete() }
                            .font(.appCaption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    Spacer()
                    Text("\(pageIndex + 1) / \(totalPages)")
                        .font(.appCaption.monospacedDigit())
                        .foregroundStyle(Color.textTertiary)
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
                                .font(.system(size: 17, weight: .heavy))
                                .foregroundStyle(Color.textPrimary)
                                .frame(width: 44, height: 44)
                                .background(Color.bgSecondary)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    Button(action: nextOrComplete) {
                        Text(pageIndex == totalPages - 1 ? "Los geht's" : "Weiter")
                            .font(.appHeadline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.seaGlass)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .shadow(color: Color.seaGlass.opacity(0.25), radius: 14, y: 6)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
    }

    // MARK: Pages

    private var welcomePage: some View {
        VStack(spacing: 24) {
            // Letter-tile style hero glyph using seaGlass instead of orange.
            ZStack {
                LinearGradient(
                    colors: [Color.seaGlass.opacity(0.20), Color.seaGlass.opacity(0.10)],
                    startPoint: .top, endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                Image(systemName: "fork.knife.circle.fill")
                    .font(.system(size: 64, weight: .heavy))
                    .foregroundStyle(Color.seaGlass)
            }
            .frame(width: 112, height: 112)
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            )

            VStack(spacing: 8) {
                Text("WILLKOMMEN")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("GabrielFuel")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                Text("Werbefrei. Privat. Mit echtem adaptivem Algorithmus.")
                    .font(.appBody)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 24)
        }
    }

    private var loggingPage: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("FUNKTION")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Mahlzeiten loggen")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
            }
            .padding(.horizontal, 24)

            Text("Tippe auf der Startseite auf eine Mahlzeit (Frühstück, Mittag, Abend, Snacks) oder den + Button.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 24)

            VStack(spacing: 14) {
                bulletRow(icon: "magnifyingglass", color: .seaGlass,
                          title: "Suche",
                          text: "Lokale Datenbank + OpenFoodFacts (DACH-Raum bevorzugt)")
                bulletRow(icon: "barcode.viewfinder", color: .seaGlass,
                          title: "Barcode-Scan",
                          text: "Kamera scannt EAN/UPC, ruft Nährwerte ab")
                bulletRow(icon: "plus.circle", color: .seaGlass,
                          title: "Quick-Add",
                          text: "Nur Kalorien eingeben, in 5 Sekunden geloggt")
                bulletRow(icon: "book.closed", color: .seaGlass,
                          title: "Rezept",
                          text: "Wiederkehrende Mahlzeiten als Template speichern und mit einem Tap loggen")
            }
            .padding(.horizontal, 24)
            Spacer()
        }
    }

    private var adaptivePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("KERN-FEATURE")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Adaptiver Modus")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
            }
            .padding(.horizontal, 24)

            Text("Statt eines starren Kalorienziels passt sich dein Plan wöchentlich an deinen echten Verlauf an.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .padding(.horizontal, 24)

            VStack(spacing: 12) {
                bulletRow(icon: "chart.line.uptrend.xyaxis", color: .seaGlass,
                          title: "EWMA-Trend-Gewicht",
                          text: "Glättet Wasser-Schwankungen — du siehst die echte Entwicklung")
                bulletRow(icon: "calendar.badge.clock", color: .seaGlass,
                          title: "Wöchentlicher Check-in",
                          text: "Sonntag: Empfehlung mit Forecast. Du übernimmst, editierst oder skippst.")
                bulletRow(icon: "shield.fill", color: .warningRed,
                          title: "Sanft & ehrlich",
                          text: "Maximal ±150 kcal/Woche. Bei zu wenig Daten: keine Empfehlung.")
            }
            .padding(.horizontal, 24)

            Text("Aktivierst du später unter Einstellungen → Tagesziel.")
                .font(.appCaption)
                .foregroundStyle(Color.textTertiary)
                .padding(.horizontal, 24)
            Spacer()
        }
    }

    @State private var hkRequested = false
    @State private var hkGranted = false

    /// Apple-Health rationale screen. Shows WHY we want access BEFORE calling
    /// `requestAuthorization` — soft-permission pattern per Stage 4 spec.
    private var healthKitPage: some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                Text("APPLE HEALTH")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Kalorien & Aktivität synchronisieren?")
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
            }

            Image(systemName: "heart.text.square.fill")
                .font(.system(size: 72, weight: .heavy))
                .foregroundStyle(Color.healthKitRed)

            Text("Wir lesen Schritte und Energieumsatz und schreiben deine Kalorien zurück. Verbessert die TDEE-Schätzung des adaptiven Modus erheblich. Funktioniert auch ohne — du kannst es jederzeit später aktivieren.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if hkGranted {
                Label("Verbunden", systemImage: "checkmark.circle.fill")
                    .font(.appHeadline)
                    .foregroundStyle(Color.seaGlass)
            } else if !hkRequested {
                Button {
                    Task { await requestHealthKit() }
                } label: {
                    Text("Apple Health-Zugriff erlauben")
                        .font(.appHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.seaGlass)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: Color.seaGlass.opacity(0.25), radius: 14, y: 6)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
            } else {
                Text("OK — wir machen ohne weiter.")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    @State private var pushRequested = false
    @State private var pushGranted = false
    @State private var reminderHour: Int = 19

    /// Notifications rationale screen — same soft-permission pattern.
    private var pushPage: some View {
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text("ERINNERUNGEN")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Sanfte Reminder?")
                    .font(.appTitle)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
            }

            Image(systemName: "bell.badge.fill")
                .font(.system(size: 64, weight: .heavy))
                .foregroundStyle(Color.seaGlass)

            Text("Optional — täglicher Logging-Reminder + Sonntag-Check-in (nur wenn adaptiver Modus aktiv). Kein Werbe-Push, kein Spam.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if pushGranted {
                Label("Erlaubt", systemImage: "checkmark.circle.fill")
                    .font(.appHeadline)
                    .foregroundStyle(Color.seaGlass)
                VStack(spacing: 8) {
                    Text("Tägliche Erinnerung um")
                        .font(.appBody)
                        .foregroundStyle(Color.textSecondary)
                    Picker("Stunde", selection: $reminderHour) {
                        ForEach(6...23, id: \.self) { h in
                            Text(String(format: "%02d:00", h)).tag(h)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(height: 120)
                }
            } else if !pushRequested {
                Button {
                    Task { await requestPush() }
                } label: {
                    Text("Erinnerungen erlauben")
                        .font(.appHeadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.seaGlass)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: Color.seaGlass.opacity(0.25), radius: 14, y: 6)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
            } else {
                Text("OK — wir machen ohne weiter.")
                    .font(.appCaption)
                    .foregroundStyle(Color.textTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    private var goalPage: some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                Text("KALORIENZIEL")
                    .font(.appPill).tracking(1.5)
                    .foregroundStyle(Color.seaGlass)
                Text("Tägliches Ziel")
                    .font(.appHero)
                    .foregroundStyle(Color.textPrimary)
            }

            Image(systemName: "target")
                .font(.system(size: 64, weight: .heavy))
                .foregroundStyle(Color.seaGlass)

            Text("Kannst du jederzeit ändern. Wenn du den adaptiven Modus später aktivierst, übernimmt der Algorithmus die Anpassung für dich.")
                .font(.appBody)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            HStack {
                TextField("2000", value: $initialGoal, format: .number)
                    .font(.system(size: 44, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.center)
                    .keyboardType(.numberPad)
                    .frame(width: 160)
                Text("kcal")
                    .font(.appTitle)
                    .foregroundStyle(Color.textSecondary)
            }
            .padding()
            .premiumCard()

            Spacer()
        }
        .padding(.horizontal, 24)
    }

    // MARK: Helpers

    private func bulletRow(icon: String, color: Color, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            // Letter-tile glyph for parity with the rest of the app
            ZStack {
                LinearGradient(
                    colors: [color.opacity(0.20), color.opacity(0.10)],
                    startPoint: .top, endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(color)
            }
            .frame(width: 32, height: 32)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.appHeadline).foregroundStyle(Color.textPrimary)
                Text(text).font(.appBody).foregroundStyle(Color.textSecondary)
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
