import Foundation

/// Generates CSV strings from SwiftData records for the Settings export feature.
/// Output is UTF-8 and uses double-quoted fields to handle commas in food names.
/// Shared via `ShareLink` — no file is written to disk.
enum CSVExporter {
    static func exportLogEntries(_ entries: [LogEntry]) -> String {
        var csv = "Datum,Mahlzeit,Lebensmittel,Portionen,Kalorien,Protein (g),Kohlenhydrate (g),Fett (g)\n"
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy"
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            let proteinStr = entry.protein.map { String(format: "%.1f", $0) } ?? ""
            let carbsStr = entry.carbs.map { String(format: "%.1f", $0) } ?? ""
            let fatStr = entry.fat.map { String(format: "%.1f", $0) } ?? ""
            let fields = [
                formatter.string(from: entry.date),
                entry.mealType.rawValue,
                entry.foodName,
                String(format: "%.2f", entry.servings),
                String(format: "%.0f", entry.calories),
                proteinStr,
                carbsStr,
                fatStr
            ]
            let row = fields.map { "\"\($0)\"" }.joined(separator: ",")
            csv += row + "\n"
        }
        return csv
    }

    static func exportWeightEntries(_ entries: [WeightEntry]) -> String {
        var csv = "Datum,Gewicht (kg),Notiz\n"
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy"
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            let row = [
                formatter.string(from: entry.date),
                String(format: "%.1f", entry.weight),
                entry.note ?? ""
            ].map { "\"\($0)\"" }.joined(separator: ",")
            csv += row + "\n"
        }
        return csv
    }
}
