import XCTest
import HealthKit
@testable import OpenWearablesHealthSDK

/// A sample a person typed in carries `HKMetadataKeyWasUserEntered`, sent as the "manual" recording method.
final class RecordingMethodTests: XCTestCase {

    private func recordingMethod(metadata: [String: Any]?) -> Any? {
        let sample = HKQuantitySample(
            type: HKQuantityType.quantityType(forIdentifier: .bodyMass)!,
            quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: 80),
            start: Date(),
            end: Date(),
            metadata: metadata
        )
        let payload = OpenWearablesHealthSDK.shared.buildCombinedPayload(samples: [sample])
        let data = payload["data"] as? [String: Any]
        let record = (data?["records"] as? [[String: Any]])?.first
        return (record?["source"] as? [String: Any])?["recordingMethod"]
    }

    func testAUserEnteredSampleIsSentAsManual() {
        XCTAssertEqual(recordingMethod(metadata: [HKMetadataKeyWasUserEntered: true]) as? String, "manual")
    }

    func testASampleNotMarkedUserEnteredSendsNoRecordingMethod() {
        XCTAssertTrue(recordingMethod(metadata: nil) is NSNull)
        XCTAssertTrue(recordingMethod(metadata: [HKMetadataKeyWasUserEntered: false]) is NSNull)
    }
}
