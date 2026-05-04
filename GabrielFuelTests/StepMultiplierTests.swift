import XCTest
@testable import GabrielFuel

final class StepMultiplierTests: XCTestCase {
    func test_under_5000_returns_1_30() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 0), 1.30, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 4999), 1.30, accuracy: 0.001)
    }

    func test_5000_to_7500_returns_1_40() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 5000), 1.40, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 7499), 1.40, accuracy: 0.001)
    }

    func test_7500_to_10000_returns_1_50() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 7500), 1.50, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 9999), 1.50, accuracy: 0.001)
    }

    func test_10000_to_12500_returns_1_65() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 10000), 1.65, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 12499), 1.65, accuracy: 0.001)
    }

    func test_12500_and_above_returns_1_80() {
        XCTAssertEqual(StepMultiplier.multiplier(for: 12500), 1.80, accuracy: 0.001)
        XCTAssertEqual(StepMultiplier.multiplier(for: 30000), 1.80, accuracy: 0.001)
    }
}
