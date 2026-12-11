import Darwin
import XCTest
@testable import device_root_signals

final class IOSRootProbeTests: XCTestCase {
    private func check(
        uid: uid_t = 501,
        paths: [String: AccessResult] = [:]
    ) -> IOSRootReport {
        checkIOS(effectiveUid: { uid }, accessPath: { path, mode in
            XCTAssertEqual(mode, path == "/private/var/root" ? R_OK | X_OK : F_OK)
            return paths[path] ?? .unavailable
        })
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
        let report = checkIOS(effectiveUid: { 501 }, accessPath: { path, _ in
            switch path {
            case "/var/jb": return .available
            case "/private/var/root": return .unavailable
            default:
                XCTFail("Unexpected probe for a legacy request: \(path)")
                return .failed
            }
        }, includeExtended: false)
        XCTAssertEqual(report.status, "complete")
        XCTAssertEqual(report.signals, ["ios.bootstrap_visible"])
    }
}
