import Foundation

/// Generates CSV strings from SwiftData records for the Settings export feature.
/// Output is UTF-8 and uses double-quoted fields to handle commas in food names.
/// Shared via `ShareLink` — no file is written to disk.
enum CSVExporter {
    // Audit fix I-5: cache the row-date formatter so we don't rebuild it once per
    // export and (more importantly) not once per row.
    private static let rowDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd.MM.yyyy"
        return f
    }()

    static func exportLogEntries(_ entries: [LogEntry]) -> String {
        var csv = "Datum,Mahlzeit,Lebensmittel,Portionen,Kalorien,Protein (g),Kohlenhydrate (g),Fett (g)\n"
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            let proteinStr = entry.protein.map { String(format: "%.1f", $0) } ?? ""
            let carbsStr = entry.carbs.map { String(format: "%.1f", $0) } ?? ""
            let fatStr = entry.fat.map { String(format: "%.1f", $0) } ?? ""
            let fields = [
                rowDateFormatter.string(from: entry.date),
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
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            let row = [
                rowDateFormatter.string(from: entry.date),
                String(format: "%.1f", entry.weight),
                entry.note ?? ""
            ].map { "\"\($0)\"" }.joined(separator: ",")
            csv += row + "\n"
        }
        return csv
    }
}
