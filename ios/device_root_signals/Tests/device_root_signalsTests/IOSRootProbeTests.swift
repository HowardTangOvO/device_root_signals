import XCTest
@testable import device_root_signals

final class IOSRootProbeTests: XCTestCase {
    func testUnavailableProbesCompleteWithoutEvidence() {
        let report = checkIOS(
            effectiveUid: { 501 }, bootstrap: { .unavailable },
            restrictedDirectory: { .unavailable }
        )
        XCTAssertEqual(report.status, "complete")
        XCTAssertEqual(report.signals, [])
    }

    func testCredentialsBootstrapAndRestrictedAccessAreIndependent() {
        let unavailable: () -> AccessResult = { .unavailable }
        let available: () -> AccessResult = { .available }

        XCTAssertEqual(
            checkIOS(effectiveUid: { 0 }, bootstrap: unavailable,
                     restrictedDirectory: unavailable).signals,
            ["ios.effective_root"]
        )
        XCTAssertEqual(
            checkIOS(effectiveUid: { 501 }, bootstrap: available,
                     restrictedDirectory: unavailable).signals,
            ["ios.bootstrap_visible"]
        )
        XCTAssertEqual(
            checkIOS(effectiveUid: { 501 }, bootstrap: unavailable,
                     restrictedDirectory: available).signals,
            ["ios.restricted_directory_accessible"]
        )
    }

    func testFailurePreservesEvidenceFromOtherProbes() {
        let report = checkIOS(
            effectiveUid: { 501 }, bootstrap: { .failed },
            restrictedDirectory: { .available }
        )
        XCTAssertEqual(report.status, "probe_failed")
        XCTAssertEqual(report.signals, ["ios.restricted_directory_accessible"])
    }
}
