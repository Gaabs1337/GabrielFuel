import Foundation

/// Maps a daily step count to an activity multiplier applied to BMR for Tier 3 TDEE estimation.
/// Boundaries are inclusive on the lower bound (e.g. exactly 5000 → 1.40 not 1.30).
enum StepMultiplier {
    static func multiplier(for steps: Int) -> Double {
        switch steps {
        case ..<5000: return 1.30
        case 5000..<7500: return 1.40
        case 7500..<10000: return 1.50
        case 10000..<12500: return 1.65
        default: return 1.80
        }
    }
}
