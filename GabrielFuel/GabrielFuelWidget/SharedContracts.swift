//
//  SharedContracts.swift
//  Shared between GabrielFuel (app) and GabrielFuelWidgetExtension (widget).
//
//  Single source of truth for App Group keys, widget snapshots, Live Activity
//  attributes, and the atomic file-based water outbox.
//

import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - App Group configuration

enum AppGroupConfig {
    static let identifier = "group.com.gabrielfuel.app"
    static let fuelSnapshotKey = "fuelWidgetSnapshot"
    static let stepsSnapshotKey = "fuelStepsSnapshot"
    static let stepsEnabledKey = "fuelStepsEnabled"
    static let fastingStateKey = "fastingState"
    static let fastingWidgetKey = "fastingWidgetSnapshot"
    static let legacyWaterOutboxKey = "fuelWaterOutbox"
    static let waterOutboxFolderName = "WaterOutbox"

    static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: identifier)
    }

    static var waterOutboxDirectory: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: identifier)?
            .appendingPathComponent(waterOutboxFolderName, isDirectory: true)
    }
}

// MARK: - Widget & Live Activity snapshots

/// Snapshot of today's nutrition written to the shared App Group container and
/// read by the home-screen + lock-screen calorie widget.
struct FuelWidgetSnapshot: Codable, Equatable {
    var dayStart: Double   // startOfDay(today) as timeIntervalSince1970
    var consumed: Double   // kcal consumed today
    var goal: Double       // daily kcal goal
    var protein: Double
    var carbs: Double
    var fat: Double
    // Optional so snapshots written by pre-water builds still decode.
    var waterMl: Int? = nil
    var waterGoalMl: Int? = nil
    // Optional macro goals so the widget can draw progress bars.
    var proteinGoal: Double? = nil
    var carbsGoal: Double? = nil
    var fatGoal: Double? = nil
    // Energy stays in kcal; this only says how to show it.
    var usesKilojoules: Bool? = nil

    /// Rounded like the ring in the app, so both show the same number.
    func shown(_ kcal: Double) -> Double { usesKilojoules == true ? (kcal.rounded() * 4.184).rounded() : kcal }
    var energyUnit: String { usesKilojoules == true ? "kJ" : "kcal" }
}

/// Snapshot of today's Apple Health step count for the steps widget.
struct StepsWidgetSnapshot: Codable, Equatable {
    let dayStart: Double
    let count: Int
    let updatedAt: Double
}

/// Snapshot of the active fasting session for the static fasting widget.
struct FastingWidgetSnapshot: Codable, Equatable {
    var start: Date?
    var goalEnd: Date?
    var planLabel: String
}

#if canImport(ActivityKit)
/// Live Activity attributes shared by the app and the widget extension.
struct FastingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var start: Date
        var goalEnd: Date
    }
    var planLabel: String
}
#endif

// MARK: - Atomic cross-process Water Outbox

/// One pending water tap queued from the interactive widget or Siri shortcut.
struct PendingWaterLog: Codable, Equatable, Identifiable {
    let id: UUID
    let timestamp: Double  // timeIntervalSince1970 of the tap
    let ml: Int

    init(id: UUID = UUID(), timestamp: Double, ml: Int) {
        self.id = id
        self.timestamp = timestamp
        self.ml = ml
    }

    private enum CodingKeys: String, CodingKey {
        case id, timestamp, ml
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Legacy UserDefaults entries had no `id` field; synthesize one on decode.
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.timestamp = try container.decode(Double.self, forKey: .timestamp)
        self.ml = try container.decode(Int.self, forKey: .ml)
    }
}

/// Cross-process water outbox using one atomic JSON file per tap inside the
/// shared App Group container (`WaterOutbox/<UUID>.json`).
///
/// Why files instead of a shared UserDefaults array:
/// Appending a unique file is atomic across processes (Widget Extension, Siri
/// AppIntent, Main App), completely eliminating Read-Modify-Write races that
/// could drop or duplicate concurrent taps. Legacy `UserDefaults` entries from
/// earlier builds are still drained seamlessly during upgrade.
struct WaterOutboxStore {
    let directoryURL: URL?
    let defaults: UserDefaults?

    static let shared = WaterOutboxStore(
        directoryURL: AppGroupConfig.waterOutboxDirectory,
        defaults: AppGroupConfig.sharedDefaults
    )

    struct PendingBatch {
        let entries: [PendingWaterLog]
        let fileURLs: [UUID: URL]
        let legacyEntries: [PendingWaterLog]
    }

    /// Appends one water log entry atomically.
    @discardableResult
    func append(ml: Int, at date: Date = Date()) -> PendingWaterLog? {
        let clampedMl = max(1, min(ml, 5000))
        let entry = PendingWaterLog(timestamp: date.timeIntervalSince1970, ml: clampedMl)
        guard let data = try? JSONEncoder().encode(entry) else { return nil }

        if let dir = directoryURL {
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                let fileURL = dir.appendingPathComponent("\(entry.id.uuidString).json")
                try data.write(to: fileURL, options: .atomic)
                return entry
            } catch {
                // Fall through to legacy UserDefaults fallback if directory write failed.
            }
        }

        guard let defaults else { return nil }
        var pending: [PendingWaterLog] = []
        if let existingData = defaults.data(forKey: AppGroupConfig.legacyWaterOutboxKey) {
            // Never overwrite unreadable data that may hold undrained taps.
            guard let decoded = try? JSONDecoder().decode([PendingWaterLog].self, from: existingData) else {
                return nil
            }
            pending = decoded
        }
        pending.append(entry)
        if let encoded = try? JSONEncoder().encode(pending) {
            defaults.set(encoded, forKey: AppGroupConfig.legacyWaterOutboxKey)
            return entry
        }
        return nil
    }

    /// Reads all queued water taps (atomic files + any legacy UserDefaults array).
    func readPending() -> PendingBatch {
        var fileEntries: [PendingWaterLog] = []
        var fileURLs: [UUID: URL] = [:]

        if let dir = directoryURL,
           let urls = try? FileManager.default.contentsOfDirectory(
               at: dir,
               includingPropertiesForKeys: nil,
               options: [.skipsHiddenFiles]
           ) {
            let decoder = JSONDecoder()
            for url in urls where url.pathExtension == "json" {
                guard let data = try? Data(contentsOf: url),
                      let entry = try? decoder.decode(PendingWaterLog.self, from: data) else {
                    continue
                }
                fileEntries.append(entry)
                fileURLs[entry.id] = url
            }
        }

        var legacyEntries: [PendingWaterLog] = []
        if let defaults,
           let data = defaults.data(forKey: AppGroupConfig.legacyWaterOutboxKey),
           let decoded = try? JSONDecoder().decode([PendingWaterLog].self, from: data) {
            legacyEntries = decoded
        }

        let combined = (legacyEntries + fileEntries).sorted { $0.timestamp < $1.timestamp }
        return PendingBatch(entries: combined, fileURLs: fileURLs, legacyEntries: legacyEntries)
    }

    /// Removes only the entries that have been safely persisted to SwiftData.
    func removeCommitted(_ batch: PendingBatch) {
        let fm = FileManager.default
        for url in batch.fileURLs.values {
            try? fm.removeItem(at: url)
        }

        guard !batch.legacyEntries.isEmpty,
              let defaults,
              let latestData = defaults.data(forKey: AppGroupConfig.legacyWaterOutboxKey),
              var latest = try? JSONDecoder().decode([PendingWaterLog].self, from: latestData) else {
            return
        }
        // Match by (timestamp, ml) prefix because legacy entries synthesize UUIDs on decode.
        let count = batch.legacyEntries.count
        if latest.count >= count &&
            zip(latest.prefix(count), batch.legacyEntries).allSatisfy({ $0.timestamp == $1.timestamp && $0.ml == $1.ml }) {
            latest.removeFirst(count)
            if latest.isEmpty {
                defaults.removeObject(forKey: AppGroupConfig.legacyWaterOutboxKey)
            } else if let remaining = try? JSONEncoder().encode(latest) {
                defaults.set(remaining, forKey: AppGroupConfig.legacyWaterOutboxKey)
            }
        }
    }

    /// Removes all queued taps (used on full data wipe or backup restore).
    func clearAll() {
        if let dir = directoryURL,
           let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for url in urls {
                try? FileManager.default.removeItem(at: url)
            }
        }
        defaults?.removeObject(forKey: AppGroupConfig.legacyWaterOutboxKey)
    }

    /// Optimistically bumps today's calorie/water widget snapshot so interactive
    /// widget taps and background Siri shortcuts reflect immediately.
    func bumpFuelSnapshot(addingMl ml: Int, at now: Date = Date()) {
        guard let defaults,
              let data = defaults.data(forKey: AppGroupConfig.fuelSnapshotKey),
              var snap = try? JSONDecoder().decode(FuelWidgetSnapshot.self, from: data) else {
            return
        }
        let todayStart = Calendar.current.startOfDay(for: now).timeIntervalSince1970
        if !Calendar.current.isDate(Date(timeIntervalSince1970: snap.dayStart), inSameDayAs: now) {
            snap.dayStart = todayStart
            snap.consumed = 0
            snap.protein = 0
            snap.carbs = 0
            snap.fat = 0
            snap.waterMl = 0
        }
        snap.waterMl = (snap.waterMl ?? 0) + max(1, min(ml, 5000))
        if let out = try? JSONEncoder().encode(snap) {
            defaults.set(out, forKey: AppGroupConfig.fuelSnapshotKey)
        }
    }
}
