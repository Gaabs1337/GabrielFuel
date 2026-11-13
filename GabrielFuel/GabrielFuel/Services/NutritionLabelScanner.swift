import Foundation
import UIKit
import Vision

/// Values read off a photographed nutrition table, per 100 g / 100 ml.
struct ScannedNutrition: Equatable {
    var calories: Double?
    var protein: Double?
    var carbs: Double?
    var fat: Double?
    var sugar: Double?
    var fiber: Double?
    var salt: Double?
    var isLiquid = false

    var foundCount: Int {
        [calories, protein, carbs, fat, sugar, fiber, salt].compactMap { $0 }.count
    }
}

/// Turns OCR text from a nutrition table (German or English) into numbers.
/// Pure and synchronous so it can be unit-tested without images.
enum NutritionLabelParser {
    /// One recognised text piece with its position (Vision coordinates: 0…1,
    /// origin bottom-left).
    struct Fragment {
        var text: String
        var midY: Double
        var minX: Double
        var height: Double
    }

    /// Tables are laid out in cells, so OCR returns "Fett" and "9,5 g" as separate
    /// pieces. Pieces whose vertical centres lie within half a line height are
    /// joined left to right into one row.
    static func rows(from fragments: [Fragment]) -> [String] {
        let sorted = fragments.sorted { $0.midY > $1.midY }
        var rows: [[Fragment]] = []
        for fragment in sorted {
            if let last = rows.last, let anchor = last.first,
               abs(anchor.midY - fragment.midY) < max(anchor.height, fragment.height) * 0.5 {
                rows[rows.count - 1].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        return rows.map { $0.sorted { $0.minX < $1.minX }.map(\.text).joined(separator: " ") }
    }

    static func parse(rows: [String]) -> ScannedNutrition {
        var result = ScannedNutrition()
        let lowered = rows.map { $0.lowercased() }
        result.isLiquid = lowered.contains { $0.range(of: #"100\s*ml"#, options: .regularExpression) != nil }

        var kilojoules: Double?
        var sodium: Double?
        for row in lowered {
            if result.calories == nil, let kcal = number(in: row, before: #"\s*kcal"#) {
                result.calories = kcal
            }
            if kilojoules == nil, let kj = number(in: row, before: #"\s*kj"#) {
                kilojoules = kj
            }
            // Sub-rows ("davon gesättigte Fettsäuren", "of which saturates") must not
            // be read as total fat; "davon Zucker" is handled by its own keyword.
            let isSaturates = row.contains("gesättigt") || row.contains("fettsäure")
                || row.contains("saturate") || row.contains("ungesättigt")
            if result.fat == nil, !isSaturates, matches(row, ["fett", "fat"]) {
                result.fat = grams(in: row, after: ["fett", "fat"])
            }
            if result.carbs == nil, matches(row, ["kohlenhydrat", "carbohydrate"]) {
                result.carbs = grams(in: row, after: ["kohlenhydrat", "carbohydrate"])
            }
            if result.sugar == nil, matches(row, ["zucker", "sugar"]) {
                result.sugar = grams(in: row, after: ["zucker", "sugar"])
            }
            if result.fiber == nil, matches(row, ["ballaststoff", "fibre", "fiber"]) {
                result.fiber = grams(in: row, after: ["ballaststoff", "fibre", "fiber"])
            }
            if result.protein == nil, matches(row, ["eiweiß", "eiweiss", "protein"]) {
                result.protein = grams(in: row, after: ["eiweiß", "eiweiss", "protein"])
            }
            if result.salt == nil, matches(row, ["salz", "salt"]) {
                result.salt = grams(in: row, after: ["salz", "salt"])
            }
            if sodium == nil, matches(row, ["natrium", "sodium"]) {
                sodium = grams(in: row, after: ["natrium", "sodium"])
            }
        }
        if result.calories == nil, let kj = kilojoules {
            result.calories = (kj / 4.184).rounded()
        }
        if result.salt == nil, let sodium {
            result.salt = (sodium * 2.5 * 100).rounded() / 100
        }
        // A per-100 g value above 100 g is an OCR misread (e.g. "9,5" read as "95").
        for keyPath in [\ScannedNutrition.protein, \.carbs, \.fat, \.sugar, \.fiber, \.salt] {
            if let value = result[keyPath: keyPath], value > 100 { result[keyPath: keyPath] = nil }
        }
        if let kcal = result.calories, kcal > 950 { result.calories = nil }
        return result
    }

    private static func matches(_ row: String, _ keywords: [String]) -> Bool {
        keywords.contains { row.contains($0) }
    }

    /// First number after the keyword: the per-100 column comes first on EU labels.
    private static func grams(in row: String, after keywords: [String]) -> Double? {
        guard let keyword = keywords.first(where: { row.contains($0) }),
              let range = row.range(of: keyword) else { return nil }
        return firstNumber(in: String(row[range.upperBound...]))
    }

    private static func number(in row: String, before unitPattern: String) -> Double? {
        let pattern = #"(\d+(?:[.,]\d+)?)"# + unitPattern
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: row, range: NSRange(row.startIndex..., in: row)),
              let range = Range(match.range(at: 1), in: row) else { return nil }
        return Double(row[range].replacingOccurrences(of: ",", with: "."))
    }

    private static func firstNumber(in text: String) -> Double? {
        guard let range = text.range(of: #"\d+(?:[.,]\d+)?"#, options: .regularExpression) else { return nil }
        return Double(text[range].replacingOccurrences(of: ",", with: "."))
    }
}

/// On-device text recognition (Vision) for a photo of a nutrition table.
enum NutritionLabelScanner {
    static func scan(_ image: UIImage) async -> ScannedNutrition {
        guard let cgImage = image.cgImage else { return ScannedNutrition() }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        // Read results after perform() instead of in a completion handler, so a
        // failing request can never resume the continuation twice.
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["de-DE", "en-US"]
            request.usesLanguageCorrection = false
            do {
                try VNImageRequestHandler(cgImage: cgImage, orientation: orientation).perform([request])
            } catch {
                return ScannedNutrition()
            }
            let fragments = (request.results ?? []).compactMap { observation -> NutritionLabelParser.Fragment? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let box = observation.boundingBox
                return .init(text: text, midY: box.midY, minX: box.minX, height: box.height)
            }
            return NutritionLabelParser.parse(rows: NutritionLabelParser.rows(from: fragments))
        }.value
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
