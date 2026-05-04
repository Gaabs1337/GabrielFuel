import Foundation

/// Pure-functional namespace. No instances, no state, no SwiftData access. All inputs
/// arrive as primitives or value snapshots; all outputs are value types. This keeps
/// the algorithm fully unit-testable and deterministic.
enum AdaptiveAlgorithmService {

    /// Energy density assumption for both TDEE backout and target-forward (consistent: §7.3 of spec).
    static let kcalPerKg: Double = 7700

    // MARK: - TDEE Estimation

    /// Tier 1 (best): rolling 14d TDEE from user's own data.
    /// Returns nil if logs are empty (signals: fall back to lower tier).
    static func tdeeFromUserData(logs14d: [LogEntry], trendChange14d: Double) -> Double? {
        guard !logs14d.isEmpty else { return nil }
        let avgCal = logs14d.reduce(0.0) { $0 + $1.calories } / Double(logs14d.count)
        return avgCal - (trendChange14d * kcalPerKg) / 14.0
    }
}
