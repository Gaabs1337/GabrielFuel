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

// `PendingWaterLog` and `WaterOutboxStore` live in `SharedContracts.swift`.

struct LogWaterIntent: AppIntent {
    static var title: LocalizedStringResource = "Wasser loggen"
    static var description = IntentDescription("Fügt 250 ml zum heutigen Wasserstand hinzu.")
    /// Widget-only button action; the user-facing Shortcuts/Siri action is `LogWaterShortcut`.
    static var isDiscoverable: Bool = false

    func perform() async throws -> some IntentResult {
        WaterOutboxStore.shared.append(ml: 250)
        // Optimistic snapshot bump: the ring row updates immediately, the app
        // reconciles the outbox into SwiftData when it next comes to foreground.
        WaterOutboxStore.shared.bumpFuelSnapshot(addingMl: 250)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
