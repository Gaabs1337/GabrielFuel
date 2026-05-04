import Foundation

/// Mifflin-St. Jeor BMR estimation. Used as the floor for Tier 3/4 TDEE calculations.
/// Note: We store `birthYear` (Int) rather than full birth date — age advances on January 1.
enum MifflinStJeor {
    /// Returns Basal Metabolic Rate in kcal/day.
    static func bmr(sex: Sex, weightKg: Double, heightCm: Double, ageYears: Int) -> Double {
        let base = 10 * weightKg + 6.25 * heightCm - 5 * Double(ageYears)
        switch sex {
        case .male: return base + 5
        case .female: return base - 161
        }
    }

    /// Year-only age calculation. `today` injectable for testing.
    static func ageInYears(birthYear: Int, today: Date = Date()) -> Int {
        let cal = Calendar(identifier: .gregorian)
        let currentYear = cal.component(.year, from: today)
        return currentYear - birthYear
    }
}
