import Foundation
#if canImport(UIKit)
import UIKit
#endif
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
    /// Calories were missing on the label and computed from the macros.
    var caloriesEstimated = false
    /// Calories and macros disagree by more than 35 % (likely a misread).
    var looksInconsistent = false

    var foundCount: Int {
        [calories, protein, carbs, fat, sugar, fiber, salt].compactMap { $0 }.count
    }

    /// German names of the values that were not found, in label order.
    var missingNames: [String] {
        [("Kalorien", calories), ("Fett", fat), ("Kohlenhydrate", carbs), ("Zucker", sugar),
         ("Ballaststoffe", fiber), ("Eiweiß", protein), ("Salz", salt)]
            .filter { $0.1 == nil }.map(\.0)
    }
}

/// Turns OCR text from a nutrition table (German or English) into numbers.
/// Pure and synchronous so it can be unit-tested without images.
///
/// Real photos bring three problems the parser handles explicitly:
/// - Tables are cells, so "Fett" and "9,5 g" arrive as separate pieces; pieces on
///   the same line are joined, with the tolerance following the photo's tilt.
/// - Many labels print "pro Portion" before "pro 100 g". The x position of the
///   "100 g" header picks the right column.
/// - The ingredient list on the same photo names "Zucker", "Salz", "Fett"; only
///   values with a gram unit (or bare numbers in comma-free rows) count.
enum NutritionLabelParser {
    /// One recognised text piece with its position (Vision coordinates: 0…1,
    /// origin bottom-left).
    struct Fragment {
        var text: String
        var midY: Double
        var minX: Double
        var maxX: Double
        /// Line height (not the box height, which a tilted line inflates).
        var height: Double
        /// Baseline slope dy/dx from the text's corner points; nil when unknown.
        var slope: Double?

        var midX: Double { (minX + maxX) / 2 }

        init(text: String, midY: Double, minX: Double, maxX: Double? = nil, height: Double, slope: Double? = nil) {
            self.text = text
            self.midY = midY
            self.minX = minX
            self.maxX = maxX ?? minX + Double(text.count) * height * 0.5
            self.height = height
            self.slope = slope
        }
    }

    struct Row {
        var fragments: [Fragment]
        var text: String { fragments.map(\.text).joined(separator: " ") }
    }

    private struct Token {
        var value: Double
        var unit: String   // "", "g", "mg", "kcal", "kj"
        var x: Double
        var offset: Int    // character offset in the lowercased row text
    }

    // MARK: Rows

    static func rows(from fragments: [Fragment]) -> [String] {
        groupedRows(from: fragments).map(\.text)
    }

    /// Groups pieces into lines. A tilted photo makes a line drift in y as x grows,
    /// so the tilt is removed first (see `estimatedSlope`).
    static func groupedRows(from fragments: [Fragment]) -> [Row] {
        group(fragments, slope: estimatedSlope(fragments)).rows
    }

    private static func group(_ fragments: [Fragment], slope: Double) -> (rows: [Row], spread: Double, overlaps: Int) {
        func adjustedY(_ f: Fragment) -> Double { f.midY - slope * f.midX }
        let sorted = fragments.sorted { adjustedY($0) > adjustedY($1) }
        var rows: [[Fragment]] = []
        var spread = 0.0
        for fragment in sorted {
            if let last = rows.last,
               let anchor = last.min(by: { abs(adjustedY($0) - adjustedY(fragment)) < abs(adjustedY($1) - adjustedY(fragment)) }),
               abs(adjustedY(anchor) - adjustedY(fragment)) < min(anchor.height, fragment.height) * 0.6 {
                spread += abs(adjustedY(anchor) - adjustedY(fragment))
                rows[rows.count - 1].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        let sortedRows = rows.map { $0.sorted { $0.minX < $1.minX } }
        // Two pieces that overlap horizontally can't sit on one line (they'd be
        // two cells of the same column), so each overlap marks a wrong tilt.
        var overlaps = 0
        for row in sortedRows where row.count > 1 {
            for (a, b) in zip(row, row.dropFirst()) where b.minX < a.maxX - 0.01 { overlaps += 1 }
        }
        return (sortedRows.map { Row(fragments: $0) }, spread, overlaps)
    }

    /// The tilt at which the pieces collapse into the fewest, tightest lines. Vision's
    /// own corner points report 0 for small angles, so the slope is searched instead:
    /// at the right tilt each value sits on its label's line; at a wrong one values
    /// drift between lines and form extra rows.
    static func estimatedSlope(_ fragments: [Fragment]) -> Double {
        guard fragments.count >= 4 else { return 0 }
        // Vision's corners are coarse but not wrong by much; searching only near
        // them rules out the "shifted by exactly one line" tilt, which collapses
        // the table just as neatly.
        let measured = fragments.filter { $0.maxX - $0.minX > 0.08 }.compactMap(\.slope)
        let prior = measured.isEmpty ? 0 : measured.sorted()[measured.count / 2]
        var best = (slope: prior, score: Int.max, spread: Double.infinity)
        // From the prior outwards, so it wins a tie.
        for step in 0...28 {
            for sign in step == 0 ? [1.0] : [1.0, -1.0] {
                let slope = prior + sign * Double(step) * 0.0025
                let (rows, spread, overlaps) = group(fragments, slope: slope)
                let score = rows.count + overlaps * 3
                if score < best.score || (score == best.score && spread < best.spread - 1e-6) {
                    best = (slope, score, spread)
                }
            }
        }
        return best.slope
    }

    // MARK: Parsing

    static func parse(rows texts: [String]) -> ScannedNutrition {
        // Text-only input (tests, simple labels): one fragment per row, x by position.
        let rows = texts.enumerated().map { index, text in
            Row(fragments: [Fragment(text: text, midY: 1 - Double(index) * 0.05,
                                     minX: 0, maxX: 1, height: 0.03)])
        }
        return parse(rows: rows)
    }

    static func parse(fragments: [Fragment]) -> ScannedNutrition {
        parse(rows: groupedRows(from: fragments))
    }

    static func parse(rows: [Row]) -> ScannedNutrition {
        var result = ScannedNutrition()
        let texts = rows.map { $0.text.lowercased() }
        result.isLiquid = texts.contains { $0.range(of: #"100\s*ml"#, options: .regularExpression) != nil }
            && !texts.contains { $0.range(of: #"100\s*g\b"#, options: .regularExpression) != nil }

        let per100X = per100ColumnX(rows: rows)
        let skip = ["zutat", "ingredient", "spuren", "allergen", "hergestellt", "mindestens haltbar"]

        var kilojoules: Double?
        var kcalX: Double?
        var kilojouleX: Double?
        var sodium: Double?
        for (row, text) in zip(rows, texts) where !skip.contains(where: text.contains) {
            let tokens = Self.tokens(in: row)
            if result.calories == nil, let token = pick(tokens.filter { $0.unit == "kcal" }, near: per100X) {
                result.calories = token.value
                kcalX = token.x
            }
            if kilojoules == nil, let token = pick(tokens.filter { $0.unit == "kj" }, near: per100X) {
                kilojoules = token.value
                kilojouleX = token.x
            }
            // Sub-rows ("davon gesättigte Fettsäuren", "of which saturates") must not
            // be read as total fat; "davon Zucker" is handled by its own keyword.
            let isSaturates = ["gesättigt", "gesattigt", "fettsäure", "fettsaure", "saturate"].contains(where: text.contains)
            let allowsBare = !text.contains(",") || text.range(of: #"\d,\d"#, options: .regularExpression) != nil
            func grams(_ keywords: [String]) -> Double? {
                guard let end = keywordEnd(keywords, in: text) else { return nil }
                let candidates = tokens.filter {
                    $0.offset >= end && ($0.unit == "g" || $0.unit == "mg" || ($0.unit.isEmpty && allowsBare))
                }
                guard let token = pick(candidates, near: per100X) else { return nil }
                return token.unit == "mg" ? token.value / 1000 : token.value
            }
            if result.fat == nil, !isSaturates { result.fat = grams(["fett", "fat"]) }
            if result.carbs == nil { result.carbs = grams(["kohlenhydrat", "kohlenhyd", "carbohydrate"]) }
            if result.sugar == nil { result.sugar = grams(["zucker", "sugar"]) }
            if result.fiber == nil { result.fiber = grams(["ballaststoff", "fibre", "fiber"]) }
            if result.protein == nil { result.protein = grams(["eiweiß", "eiweiss", "eiweis", "protein"]) }
            if result.salt == nil { result.salt = grams(["salz", "salt"]) }
            if sodium == nil { sodium = grams(["natrium", "sodium"]) }
        }
        // If the 100 g column's kcal was unreadable, the kcal found belongs to the
        // portion column while kJ still sits in the right one: convert that.
        if let per100X, let kcalX, let kilojouleX, let kj = kilojoules,
           abs(kcalX - per100X) > abs(kilojouleX - per100X) + 0.15 {
            result.calories = (kj / 4.184).rounded()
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
        if let kcal = result.calories, kcal > 950 || kcal < 0 { result.calories = nil }
        // Sugar is part of the carbs; more sugar than carbs means one was misread,
        // and the form would refuse to save.
        if let sugar = result.sugar, let carbs = result.carbs, sugar > carbs { result.sugar = nil }

        if let p = result.protein, let c = result.carbs, let f = result.fat {
            let fromMacros = 4 * p + 4 * c + 9 * f + 2 * (result.fiber ?? 0)
            if let kcal = result.calories {
                result.looksInconsistent = kcal > 40 && abs(fromMacros - kcal) / kcal > 0.35
            } else if fromMacros > 0 {
                result.calories = fromMacros.rounded()
                result.caloriesEstimated = true
            }
        }
        return result
    }

    // MARK: Helpers

    /// x of the "100 g" / "100 ml" column header, if the label has several columns.
    private static func per100ColumnX(rows: [Row]) -> Double? {
        for row in rows {
            let tokens = Self.tokens(in: row)
            let lowered = row.text.lowercased()
            guard lowered.contains("portion") || lowered.contains("serving") || lowered.contains("stück")
                    || lowered.contains("100") else { continue }
            if let header = tokens.first(where: { $0.value == 100 && ($0.unit == "g" || $0.unit.isEmpty) }),
               lowered.range(of: #"100\s*(g|ml)"#, options: .regularExpression) != nil {
                return header.x
            }
        }
        return nil
    }

    private static func pick(_ tokens: [Token], near x: Double?) -> Token? {
        guard let x else { return tokens.first }
        return tokens.min { abs($0.x - x) < abs($1.x - x) }
    }

    private static func keywordEnd(_ keywords: [String], in text: String) -> Int? {
        for keyword in keywords {
            if let range = text.range(of: keyword) {
                return text.distance(from: text.startIndex, to: range.upperBound)
            }
        }
        return nil
    }

    private static let tokenRegex = try! NSRegularExpression(
        pattern: #"(\d+(?:[.,]\d+)?)\s*(kcal|kc[a-z0-9]l|kca|kj|mg|g(?![a-zäöü])|%)?"#
    )

    /// Numbers with their unit and estimated x position (interpolated inside a piece).
    private static func tokens(in row: Row) -> [Token] {
        var result: [Token] = []
        let rowHasGramUnit = row.text.lowercased().range(of: #"\d\s*g(?![a-zäöü])"#, options: .regularExpression) != nil
        var offset = 0
        for fragment in row.fragments {
            let text = fragment.text.lowercased()
            let ns = text as NSString
            for match in tokenRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let unitRange = match.range(at: 2)
                var unit = unitRange.location == NSNotFound ? "" : ns.substring(with: unitRange)
                // Last letter cut off at the photo edge, or one letter misread ("kc8l").
                if unit == "kca" || (unit.count == 4 && unit.hasPrefix("kc")) { unit = "kcal" }
                if unit == "%" { continue }
                // "1046kJ/250kcal" style runs are fine; a digit glued to letters
                // before it (e.g. "E120") is not a nutrient value.
                if match.range.location > 0 {
                    let before = ns.substring(with: NSRange(location: match.range.location - 1, length: 1))
                    if before.rangeOfCharacter(from: .letters) != nil { continue }
                }
                var digits = ns.substring(with: match.range(at: 1))
                // OCR often reads the "g" of "12 g" / "1,6 g" as a 9 ("129", "1,69").
                // Restrict to implausible per-100g integers (>100 like "129") or
                // 2-decimal readings ending in 9 ("1,69") so legitimate values like
                // "49", "19", or "1,9" are never truncated.
                if unit.isEmpty, digits.count >= 3, digits.hasSuffix("9"), rowHasGramUnit {
                    let normalizedDigits = digits.replacingOccurrences(of: ",", with: ".")
                    let isOverHundredInt = !normalizedDigits.contains(".")
                        && (Double(normalizedDigits) ?? 0) > 100
                    let hasTwoDecimalPlaces: Bool = {
                        guard let dot = normalizedDigits.firstIndex(of: ".") else { return false }
                        return normalizedDigits.distance(from: normalizedDigits.index(after: dot), to: normalizedDigits.endIndex) >= 2
                    }()
                    if isOverHundredInt || hasTwoDecimalPlaces {
                        digits.removeLast()
                        if digits.hasSuffix(",") || digits.hasSuffix(".") { digits.removeLast() }
                        unit = "g"
                    }
                }
                guard let value = Double(digits.replacingOccurrences(of: ",", with: "."))
                else { continue }
                let share = ns.length > 0 ? Double(match.range.location) / Double(ns.length) : 0
                let x = fragment.minX + (fragment.maxX - fragment.minX) * share
                result.append(Token(value: value, unit: unit, x: x, offset: offset + match.range.location))
            }
            offset += ns.length + 1
        }
        return result
    }
}

extension NutritionLabelParser.Fragment {
    /// Uses the observation's corner points: they follow a tilted line, while the
    /// bounding box is axis-aligned and grows taller the more the photo is rotated.
    init(observation: VNRecognizedTextObservation, text: String) {
        let box = observation.boundingBox
        let dx = observation.bottomRight.x - observation.bottomLeft.x
        let dy = observation.bottomRight.y - observation.bottomLeft.y
        let lineHeight = hypot(observation.topLeft.x - observation.bottomLeft.x,
                               observation.topLeft.y - observation.bottomLeft.y)
        self.init(text: text, midY: box.midY, minX: box.minX, maxX: box.maxX,
                  height: lineHeight > 0 ? lineHeight : box.height,
                  slope: dx > 0.0001 ? dy / dx : nil)
    }
}

#if canImport(UIKit)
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
                return NutritionLabelParser.Fragment(observation: observation, text: text)
            }
            return NutritionLabelParser.parse(fragments: fragments)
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
#endif
