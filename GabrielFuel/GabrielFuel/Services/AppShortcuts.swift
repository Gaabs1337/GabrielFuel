import AppIntents
import Foundation
import WidgetKit

// Siri and Shortcuts: "Hey Siri, Wasser loggen in GabrielFuel", "Fasten
// starten mit GabrielFuel" … The phrases must contain the app name.

/// Adds water without opening the app. Uses the same App Group outbox as the
/// widget button; the app files it into SwiftData on its next foreground pass
/// (or right away when it is already running).
struct LogWaterShortcut: AppIntent {
    static var title: LocalizedStringResource = "Wasser loggen"
    static var description = IntentDescription("Trägt Wasser für heute ein.")

    @Parameter(title: "Menge (ml)", default: 250, inclusiveRange: (50, 2000))
    var milliliters: Int

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$milliliters) ml Wasser loggen")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let clampedMl = max(1, min(milliliters, 5000))
        WaterOutboxStore.shared.append(ml: clampedMl)
        WaterOutboxStore.shared.bumpFuelSnapshot(addingMl: clampedMl)
        await MainActor.run {
            NotificationCenter.default.post(name: .gfDrainWaterOutbox, object: nil)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "\(clampedMl) ml Wasser eingetragen 💧")
    }
}

struct StartFastingShortcut: AppIntent {
    static var title: LocalizedStringResource = "Fasten starten"
    static var description = IntentDescription("Startet dein Intervallfasten jetzt.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = FastingStore.shared
        if let active = store.active {
            return .result(dialog: "Du fastest schon seit \(FastingFormat.long(active.elapsed())).")
        }
        store.start()
        await store.syncSideEffectsAsync()
        return .result(dialog: "Fasten gestartet: \(store.plan.label). Viel Erfolg! 🔥")
    }
}

struct EndFastingShortcut: AppIntent {
    static var title: LocalizedStringResource = "Fasten beenden"
    static var description = IntentDescription("Beendet dein laufendes Fasten.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let session = FastingStore.shared.end() else {
            return .result(dialog: "Gerade läuft kein Fasten.")
        }
        await FastingStore.shared.syncSideEffectsAsync()
        if session.elapsed() < 15 * 60 {
            return .result(dialog: "\(FastingFormat.long(session.elapsed())) gefastet (unter 15 min, nicht gespeichert).")
        }
        let reached = session.reachedGoal ? " Ziel erreicht 🎉" : ""
        return .result(dialog: "\(FastingFormat.long(session.elapsed())) gefastet.\(reached)")
    }
}

/// Opens the app straight into the log sheet.
struct LogFoodShortcut: AppIntent {
    static var title: LocalizedStringResource = "Essens-Suche öffnen"
    static var description = IntentDescription("Öffnet GabrielFuel direkt in der Essens-Suche.")
    static var openAppWhenRun = true

    /// Set before the app's UI exists (Siri cold launch); ContentView consumes it.
    nonisolated static let pendingKey = "gfPendingOpenAddSheet"

    @MainActor
    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(true, forKey: Self.pendingKey)
        NotificationCenter.default.post(name: .gfOpenAddSheet, object: nil)
        return .result()
    }
}

struct GabrielFuelShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogWaterShortcut(),
            phrases: [
                "Wasser loggen in \(.applicationName)",
                "Wasser trinken mit \(.applicationName)",
                "\(.applicationName) Wasser",
            ],
            shortTitle: "Wasser loggen",
            systemImageName: "drop.fill"
        )
        AppShortcut(
            intent: LogMealShortcut(),
            phrases: [
                "Essen loggen in \(.applicationName)",
                "Essen loggen mit \(.applicationName)",
                "Mahlzeit loggen in \(.applicationName)",
                "\(.applicationName) Essen eintragen",
            ],
            shortTitle: "Mahlzeit ansagen",
            systemImageName: "text.bubble.fill"
        )
        AppShortcut(
            intent: LogFoodShortcut(),
            phrases: [
                "Essen suchen in \(.applicationName)",
                "\(.applicationName) Essens-Suche öffnen",
            ],
            shortTitle: "Essen suchen",
            systemImageName: "fork.knife"
        )
        AppShortcut(
            intent: StartFastingShortcut(),
            phrases: [
                "Fasten starten mit \(.applicationName)",
                "\(.applicationName) Fasten starten",
            ],
            shortTitle: "Fasten starten",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: EndFastingShortcut(),
            phrases: [
                "Fasten beenden mit \(.applicationName)",
                "\(.applicationName) Fasten beenden",
            ],
            shortTitle: "Fasten beenden",
            systemImageName: "stop.circle"
        )
    }
}

extension Notification.Name {
    static let gfDrainWaterOutbox = Notification.Name("gfDrainWaterOutbox")
}
