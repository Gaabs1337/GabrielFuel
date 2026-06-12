//
//  WaterIntent.swift
//  GabrielFuelWidget
//
//  Interactive-widget water logging. The widget process has no SwiftData
//  container, so taps land in an App-Group "outbox" the app drains into
//  SwiftData on its next foreground pass; the snapshot is bumped optimistically
//  so the widget reflects the tap instantly.
//

import AppIntents
import WidgetKit
import Foundation

/// One pending water tap. KEEP IN SYNC with the struct of the same name in
/// ContentView.swift (app target) — separate targets, shared JSON contract.
struct PendingWaterLog: Codable {
    let timestamp: Double  // timeIntervalSince1970 of the tap
    let ml: Int
}

enum WaterOutbox {
    static let key = "fuelWaterOutbox"

    static func append(ml: Int) {
        guard let defaults = UserDefaults(suiteName: FuelStore.appGroup) else { return }
        var pending: [PendingWaterLog] = []
        if let data = defaults.data(forKey: key),
           let existing = try? JSONDecoder().decode([PendingWaterLog].self, from: data) {
            pending = existing
        }
        pending.append(PendingWaterLog(timestamp: Date().timeIntervalSince1970, ml: ml))
        if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: key)
        }
    }
}

struct LogWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Wasser loggen"
    static var description = IntentDescription("Fügt 250 ml zum heutigen Wasserstand hinzu.")

    func perform() async throws -> some IntentResult {
        WaterOutbox.append(ml: 250)

        // Optimistic snapshot bump: the ring row updates immediately, the app
        // reconciles the outbox into SwiftData when it next comes to foreground.
        if let defaults = UserDefaults(suiteName: FuelStore.appGroup),
           let data = defaults.data(forKey: FuelStore.key),
           var snap = try? JSONDecoder().decode(FuelWidgetSnapshot.self, from: data) {
            let todayStart = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
            if snap.dayStart != todayStart {
                // Rolled-over snapshot: zero the day before adding to it.
                snap.dayStart = todayStart
                snap.consumed = 0
                snap.protein = 0
                snap.carbs = 0
                snap.fat = 0
                snap.waterMl = 0
            }
            snap.waterMl = (snap.waterMl ?? 0) + 250
            if let out = try? JSONEncoder().encode(snap) {
                defaults.set(out, forKey: FuelStore.key)
            }
        }

        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
