import Foundation
import CoreTransferable
import UniformTypeIdentifiers

/// Generates RFC 4180 CSV strings from SwiftData records for the Settings export feature.
/// Output is UTF-8, escapes embedded quotes, and neutralizes spreadsheet formula prefixes.
enum CSVExporter {
    private static let rowDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "dd.MM.yyyy"
        return f
    }()

    /// Escapes a single CSV cell per RFC 4180 and neutralizes leading formula triggers
    /// (`=`, `+`, `-`, `@`, tab, CR) so Excel/Numbers/Sheets don't evaluate notes as formulas.
    static func escapeCell(_ raw: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
        let safe: String
        if let first = cleaned.first, "=+-@\t".contains(first) {
            safe = "'" + cleaned
        } else {
            safe = cleaned
        }
        let escaped = safe.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    static func exportLogEntries(_ entries: [LogEntry]) -> String {
        var csv = "Datum,Mahlzeit,Lebensmittel,Menge,Einheit,Kalorien,Protein (g),Kohlenhydrate (g),Fett (g),Zucker (g),Ballaststoffe (g),Salz (g)\n"
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            let fmt: (Double?) -> String = { $0.map { String(format: "%.1f", $0) } ?? "" }
            let fields = [
                rowDateFormatter.string(from: entry.date),
                entry.mealType.rawValue,
                entry.foodName,
                String(format: "%.2f", entry.servings),
                entry.servingLabel ?? "Portion",
                String(format: "%.0f", entry.calories),
                fmt(entry.protein),
                fmt(entry.carbs),
                fmt(entry.fat),
                fmt(entry.sugar),
                fmt(entry.fiber),
                fmt(entry.salt)
            ]
            csv += fields.map(escapeCell).joined(separator: ",") + "\n"
        }
        return csv
    }

    static func exportWeightEntries(_ entries: [WeightEntry]) -> String {
        var csv = "Datum,Gewicht (kg),Notiz\n"
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            let fields = [
                rowDateFormatter.string(from: entry.date),
                String(format: "%.1f", entry.weight),
                entry.note ?? ""
            ]
            csv += fields.map(escapeCell).joined(separator: ",") + "\n"
        }
        return csv
    }
}

/// Lazy CSV export payload for `ShareLink`. Generates the CSV only when the user
/// actually taps Share (avoiding full-history serialization on every Settings redraw)
/// and shares it as a `.csv` file with UTF-8 encoding.
struct LazyCSVExport: Transferable {
    let fileName: String
    let generate: @Sendable () async -> String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { item in
            let csv = await item.generate()
            return Data(csv.utf8)
        }
        .suggestedFileName { $0.fileName }
    }
}
