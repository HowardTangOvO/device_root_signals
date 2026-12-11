import Darwin
import Dispatch
import Foundation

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
    accessPath: @escaping @Sendable (String, Int32) -> AccessResult = { checkAccess($0, $1) },
    includeExtended: Bool = true
) -> IOSRootReport {
    let queue = DispatchQueue.global(qos: .userInitiated)
    let bootstrapLock = NSLock()
    var bootstrapResult = (prefix: AccessResult.unavailable, cydia: AccessResult.unavailable, tools: [AccessResult]())
    let bootstrapWork = DispatchWorkItem {
        let prefix = accessPath("/var/jb", F_OK)
        let cydia =
            includeExtended || prefix != .available
            ? accessPath("/Applications/Cydia.app", F_OK) : .unavailable
        let tools =
            includeExtended
            ? ["/usr/bin/apt", "/usr/bin/apt-get", "/usr/bin/dpkg"].map { accessPath($0, F_OK) } : []
        bootstrapLock.withLock { bootstrapResult = (prefix, cydia, tools) }
    }
    queue.async(execute: bootstrapWork)

    let rootlessLock = NSLock()
    var rootlessResult = (tool: AccessResult.unavailable, companions: [AccessResult]())
    let rootlessWork = DispatchWorkItem {
        let tool = accessPath("/var/jb/usr/bin/dpkg", F_OK)
        // The prefix alone does not corroborate the bootstrap's package tools.
        let companions = [
            "/var/jb/Library/LaunchDaemons", "/var/jb/Applications/Sileo.app", "/var/jb/Applications/Zebra.app",
        ].map { accessPath($0, F_OK) }
        rootlessLock.withLock { rootlessResult = (tool, companions) }
    }
    if includeExtended { queue.async(execute: rootlessWork) }

    let effectiveRoot = effectiveUid() == 0
    let restrictedDirectory = accessPath("/private/var/root", R_OK | X_OK)

    // Each work item owns its result until the background caller joins it.
    bootstrapWork.wait()
    let bootstrap = bootstrapLock.withLock { bootstrapResult }

    var signals: [String] = []
    var probeFailed = restrictedDirectory == .failed
    if effectiveRoot {
        signals.append("ios.effective_root")
    }
    let bootstrapVisible = bootstrap.prefix == .available || bootstrap.cydia == .available
    if bootstrapVisible {
        signals.append("ios.bootstrap_visible")
    }
    if (includeExtended || !bootstrapVisible) && (bootstrap.prefix == .failed || bootstrap.cydia == .failed) {
        probeFailed = true
    }
    if restrictedDirectory == .available {
        signals.append("ios.restricted_directory_accessible")
    }

    if includeExtended {
        rootlessWork.wait()
        let rootless = rootlessLock.withLock { rootlessResult }
        if rootless.tool == .available && rootless.companions.contains(.available) {
            signals.append("ios.rootless_bootstrap_pair")
        }
        if bootstrap.cydia == .available && bootstrap.tools.contains(.available) {
            signals.append("ios.legacy_bootstrap_pair")
        }
        if rootless.tool == .failed || rootless.companions.contains(.failed) || bootstrap.tools.contains(.failed) {
            probeFailed = true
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
