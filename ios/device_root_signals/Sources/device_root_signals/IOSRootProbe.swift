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
    accessPath: (String, Int32) -> AccessResult = checkAccess,
    includeExtended: Bool = true
) -> IOSRootReport {
    var signals: [String] = []
    var probeFailed = false

    func observe(_ path: String, _ mode: Int32 = F_OK) -> Bool {
        switch accessPath(path, mode) {
        case .available: return true
        case .unavailable: return false
        case .failed:
            probeFailed = true
            return false
        }
    }

    if effectiveUid() == 0 {
        signals.append("ios.effective_root")
    }
    let rootlessPrefix = accessPath("/var/jb", F_OK)
    let cydia = includeExtended || rootlessPrefix != .available
        ? accessPath("/Applications/Cydia.app", F_OK) : .unavailable
    if rootlessPrefix == .available || cydia == .available {
        signals.append("ios.bootstrap_visible")
    } else if rootlessPrefix == .failed || cydia == .failed {
        probeFailed = true
    }
    if observe("/private/var/root", R_OK | X_OK) {
        signals.append("ios.restricted_directory_accessible")
    }

    if includeExtended {
        if rootlessPrefix == .failed || cydia == .failed { probeFailed = true }
        // The prefix alone does not corroborate the bootstrap's package tools.
        let rootlessTool = observe("/var/jb/usr/bin/dpkg")
        let rootlessCompanion = [
            "/var/jb/Library/LaunchDaemons", "/var/jb/Applications/Sileo.app", "/var/jb/Applications/Zebra.app",
        ].map { observe($0) }.contains(true)
        if rootlessTool && rootlessCompanion {
            signals.append("ios.rootless_bootstrap_pair")
        }
        let legacyTool = ["/usr/bin/apt", "/usr/bin/apt-get", "/usr/bin/dpkg"].map { observe($0) }.contains(true)
        if cydia == .available && legacyTool {
            signals.append("ios.legacy_bootstrap_pair")
        }
    }
    return IOSRootReport(status: probeFailed ? "probe_failed" : "complete", signals: signals)
}

private func checkAccess(_ path: String, _ mode: Int32) -> AccessResult {
    if access(path, mode) == 0 { return .available }
    switch errno {
    case ENOENT, ENOTDIR, EACCES, EPERM: return .unavailable
    default: return .failed
    }
}
