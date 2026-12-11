import Darwin
import Dispatch
import Foundation
import XCTest

@testable import device_root_signals

final class IOSRootProbeTests: XCTestCase {
    private func check(
        uid: uid_t = 501,
        paths: [String: AccessResult] = [:]
    ) -> IOSRootReport {
        let calls = ProbeCalls()
        let report = checkIOS(
            effectiveUid: { uid },
            accessPath: { path, mode in
                calls.record(path, mode)
                return paths[path] ?? .unavailable
            })
        for (path, mode) in calls.snapshot {
            XCTAssertEqual(mode, path == "/private/var/root" ? R_OK | X_OK : F_OK)
        }
        return report
    }

    func testUnavailableProbesCompleteWithoutEvidence() {
        let report = check()
        XCTAssertEqual(report.status, "complete")
        XCTAssertEqual(report.signals, [])
    }

    func testCredentialsBootstrapAndRestrictedAccessAreIndependent() {
        XCTAssertEqual(check(uid: 0).signals, ["ios.effective_root"])
        XCTAssertEqual(check(paths: ["/var/jb": .available]).signals, ["ios.bootstrap_visible"])
        XCTAssertEqual(
            check(paths: ["/private/var/root": .available]).signals,
            ["ios.restricted_directory_accessible"]
        )
    }

    func testRootlessManagerAndToolCorroborateWithRootHomeUnavailable() {
        for manager in ["Sileo.app", "Zebra.app"] {
            let report = check(paths: [
                "/var/jb": .available,
                "/var/jb/Applications/\(manager)": .available,
                "/var/jb/usr/bin/dpkg": .available,
            ])
            XCTAssertEqual(report.status, "complete")
            XCTAssertEqual(report.signals, ["ios.bootstrap_visible", "ios.rootless_bootstrap_pair"])
        }
        let allCompanions = check(paths: [
            "/var/jb/Library/LaunchDaemons": .available,
            "/var/jb/Applications/Sileo.app": .available,
            "/var/jb/Applications/Zebra.app": .available,
            "/var/jb/usr/bin/dpkg": .available,
        ])
        XCTAssertEqual(allCompanions.signals, ["ios.rootless_bootstrap_pair"])
    }

    func testRootlessDaemonDirectoryAndDpkgCorroborateWithoutAManager() {
        let report = check(paths: [
            "/var/jb/usr/bin/dpkg": .available,
            "/var/jb/Library/LaunchDaemons": .available,
            "/var/jb/Applications/Sileo.app": .unavailable,
            "/private/var/root": .unavailable,
        ])
        XCTAssertEqual(report.status, "complete")
        XCTAssertEqual(report.signals, ["ios.rootless_bootstrap_pair"])
    }

    func testLegacyManagerAndToolCorroborateWithRootHomeUnavailable() {
        for tool in ["/usr/bin/apt", "/usr/bin/apt-get", "/usr/bin/dpkg"] {
            let report = check(paths: [
                "/Applications/Cydia.app": .available,
                "/private/var/root": .unavailable,
                tool: .available,
            ])
            XCTAssertEqual(report.status, "complete", tool)
            XCTAssertEqual(report.signals, ["ios.bootstrap_visible", "ios.legacy_bootstrap_pair"], tool)
        }
        let allTools = check(paths: [
            "/Applications/Cydia.app": .available,
            "/usr/bin/apt": .available,
            "/usr/bin/apt-get": .available,
            "/usr/bin/dpkg": .available,
        ])
        XCTAssertEqual(allTools.signals, ["ios.bootstrap_visible", "ios.legacy_bootstrap_pair"])
    }

    func testSingleAndCrossBootstrapMarkersDoNotCorroborate() {
        XCTAssertEqual(check(paths: ["/Applications/Cydia.app": .available]).signals, ["ios.bootstrap_visible"])
        XCTAssertEqual(check(paths: ["/var/jb/Applications/Sileo.app": .available]).signals, [])
        XCTAssertEqual(check(paths: ["/var/jb/usr/bin/dpkg": .available]).signals, [])
        XCTAssertEqual(check(paths: ["/usr/bin/dpkg": .available]).signals, [])
        XCTAssertEqual(check(paths: ["/usr/bin/apt": .available, "/usr/bin/apt-get": .available]).signals, [])
        XCTAssertEqual(check(paths: [
            "/Applications/Cydia.app": .unavailable,
            "/usr/bin/apt": .available,
        ]).signals, [])
        XCTAssertEqual(check(paths: [
            "/var/jb/usr/bin/dpkg": .available,
            "/Library/LaunchDaemons": .available,
            "/var/jb/Library/LaunchDaemons": .unavailable,
        ]).signals, [])
        XCTAssertEqual(check(paths: [
            "/var/jb/usr/bin/dpkg": .unavailable,
            "/var/jb/Library/LaunchDaemons": .available,
            "/usr/bin/dpkg": .available,
        ]).signals, [])
        XCTAssertEqual(check(paths: [
            "/Applications/Cydia.app": .available,
            "/var/jb/usr/bin/dpkg": .available,
        ]).signals, ["ios.bootstrap_visible"])
        XCTAssertEqual(check(paths: [
            "/var/jb/Applications/Sileo.app": .available,
            "/usr/bin/dpkg": .available,
        ]).signals, [])
        XCTAssertEqual(check(paths: [
            "/Applications/Cydia.app": .available,
            "/usr/bin/apt": .unavailable,
            "/var/jb/usr/bin/apt-get": .available,
        ]).signals, ["ios.bootstrap_visible"])
    }

    func testFailurePreservesEvidenceFromOtherProbes() {
        let report = check(paths: [
            "/var/jb": .available,
            "/var/jb/usr/bin/dpkg": .failed,
            "/var/jb/Applications/Sileo.app": .available,
            "/Applications/Cydia.app": .available,
            "/usr/bin/apt": .available,
            "/usr/bin/apt-get": .failed,
            "/private/var/root": .failed,
        ])
        XCTAssertEqual(report.status, "probe_failed")
        XCTAssertEqual(report.signals, ["ios.bootstrap_visible", "ios.legacy_bootstrap_pair"])
    }

    func testLegacyClientRetainsOriginalBootstrapFallback() {
        let calls = ProbeCalls()
        let report = checkIOS(
            effectiveUid: { 501 },
            accessPath: { path, mode in
                calls.record(path, mode)
                return path == "/var/jb" ? .available : .unavailable
            }, includeExtended: false)
        XCTAssertEqual(report.status, "complete")
        XCTAssertEqual(report.signals, ["ios.bootstrap_visible"])
        XCTAssertEqual(calls.snapshot.map(\.0).sorted(), ["/private/var/root", "/var/jb"])
    }

    func testIndependentGroupsOverlapAndReturnAllEvidenceInOrder() {
        let arrivals = DispatchGroup()
        for _ in 0..<3 { arrivals.enter() }
        let firstPaths: Set<String> = ["/var/jb", "/var/jb/usr/bin/dpkg", "/private/var/root"]
        let otherEvidence: Set<String> = ["/Applications/Cydia.app", "/usr/bin/apt", "/var/jb/Library/LaunchDaemons"]
        let report = checkIOS(
            effectiveUid: { 0 },
            accessPath: { path, _ in
                if firstPaths.contains(path) {
                    arrivals.leave()
                    // The timeout only releases a broken implementation from the barrier.
                    return arrivals.wait(timeout: .now() + 5) == .success ? .available : .failed
                }
                return otherEvidence.contains(path) ? .available : .unavailable
            })
        XCTAssertEqual(report.status, "complete")
        XCTAssertEqual(
            report.signals,
            [
                "ios.effective_root", "ios.bootstrap_visible", "ios.restricted_directory_accessible",
                "ios.rootless_bootstrap_pair", "ios.legacy_bootstrap_pair",
            ])
    }

    func testRepeatedChecksPreserveOrderedEvidenceWithPartialFailure() {
        for _ in 0..<50 {
            let report = check(
                uid: 0,
                paths: [
                    "/var/jb": .available,
                    "/private/var/root": .available,
                    "/var/jb/usr/bin/dpkg": .available,
                    "/var/jb/Library/LaunchDaemons": .available,
                    "/Applications/Cydia.app": .available,
                    "/usr/bin/apt-get": .available,
                    "/usr/bin/dpkg": .failed,
                ])
            XCTAssertEqual(report.status, "probe_failed")
            XCTAssertEqual(
                report.signals,
                [
                    "ios.effective_root", "ios.bootstrap_visible", "ios.restricted_directory_accessible",
                    "ios.rootless_bootstrap_pair", "ios.legacy_bootstrap_pair",
                ])
        }
    }

    private final class ProbeCalls: @unchecked Sendable {
        private let lock = NSLock()
        private var calls: [(String, Int32)] = []

        func record(_ path: String, _ mode: Int32) {
            lock.withLock { calls.append((path, mode)) }
        }

        var snapshot: [(String, Int32)] {
            lock.withLock { calls }
        }
    }
}
