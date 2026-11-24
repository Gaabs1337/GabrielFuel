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
        WaterShortcutOutbox.append(ml: milliliters)
        await MainActor.run {
            NotificationCenter.default.post(name: .gfDrainWaterOutbox, object: nil)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "\(milliliters) ml Wasser eingetragen 💧")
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
        let reached = session.reachedGoal ? " Ziel erreicht 🎉" : ""
        return .result(dialog: "\(FastingFormat.long(session.elapsed())) gefastet.\(reached)")
    }
}

/// Opens the app straight into the log sheet.
struct LogFoodShortcut: AppIntent {
    static var title: LocalizedStringResource = "Essen loggen"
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
            intent: LogFoodShortcut(),
            phrases: [
                "Essen loggen in \(.applicationName)",
                "\(.applicationName) Essen eintragen",
            ],
            shortTitle: "Essen loggen",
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

/// App-side writer for the shared water outbox. KEEP IN SYNC with
/// `PendingWaterLog` in ContentView and WaterIntent.swift (widget target).
enum WaterShortcutOutbox {
    private struct PendingWaterLog: Codable {
        let timestamp: Double
        let ml: Int
    }

    static func append(ml: Int, at date: Date = Date()) {
        guard let defaults = UserDefaults(suiteName: WidgetSnapshotWriter.appGroup) else { return }
        var pending: [PendingWaterLog] = []
        if let data = defaults.data(forKey: "fuelWaterOutbox") {
            // Unreadable data may still hold water the app has not filed yet:
            // dropping this one log beats silently wiping all of them.
            guard let decoded = try? JSONDecoder().decode([PendingWaterLog].self, from: data) else { return }
            pending = decoded
        }
        pending.append(PendingWaterLog(timestamp: date.timeIntervalSince1970, ml: ml))
        if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: "fuelWaterOutbox")
        }
    }
}

extension Notification.Name {
    static let gfDrainWaterOutbox = Notification.Name("gfDrainWaterOutbox")
}
