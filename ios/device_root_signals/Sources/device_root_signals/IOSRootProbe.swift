import Darwin

enum AccessResult {
    case available
    case unavailable
    case failed
}

struct IOSRootReport {
    let status: String
    let signals: [String]
}

func checkIOS(
    effectiveUid: () -> uid_t = { geteuid() },
    bootstrap: () -> AccessResult = iosBootstrapAccess,
    restrictedDirectory: () -> AccessResult = {
        checkAccess("/private/var/root", R_OK | X_OK)
    }
) -> IOSRootReport {
    var signals: [String] = []
    var probeFailed = false

    if effectiveUid() == 0 {
        signals.append("ios.effective_root")
    }
    for (result, signal) in [
        (bootstrap(), "ios.bootstrap_visible"),
        (restrictedDirectory(), "ios.restricted_directory_accessible"),
    ] {
        switch result {
        case .available: signals.append(signal)
        case .unavailable: break
        case .failed: probeFailed = true
        }
    }
    return IOSRootReport(status: probeFailed ? "probe_failed" : "complete", signals: signals)
}

private func iosBootstrapAccess() -> AccessResult {
    // A fixed rootless location and one legacy marker share a single signal.
    let rootless = checkAccess("/var/jb", F_OK)
    if rootless == .available { return .available }
    let legacy = checkAccess("/Applications/Cydia.app", F_OK)
    if legacy == .available { return .available }
    return rootless == .failed || legacy == .failed ? .failed : .unavailable
}

private func checkAccess(_ path: String, _ mode: Int32) -> AccessResult {
    if access(path, mode) == 0 { return .available }
    switch errno {
    case ENOENT, ENOTDIR, EACCES, EPERM: return .unavailable
    default: return .failed
    }
}
