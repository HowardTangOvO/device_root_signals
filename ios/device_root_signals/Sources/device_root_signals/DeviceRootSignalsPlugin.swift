import Flutter
import Foundation

public final class DeviceRootSignalsPlugin: NSObject, FlutterPlugin {
    private static let worker = DispatchQueue(label: "device_root_signals.probes",
                                             qos: .userInitiated)

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "device_root_signals", binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(DeviceRootSignalsPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "check" else {
            result(FlutterMethodNotImplemented)
            return
        }
        #if !os(iOS) || targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        result(["status": "unsupported", "signals": [String]()])
        #else
        guard !ProcessInfo.processInfo.isiOSAppOnMac else {
            result(["status": "unsupported", "signals": [String]()])
            return
        }
        #if compiler(>=6.3)
        // Older SDKs do not declare the visionOS compatibility-host query.
        if #available(iOS 26.1, *), ProcessInfo.processInfo.isiOSAppOnVision {
            result(["status": "unsupported", "signals": [String]()])
            return
        }
        #endif
        // Older Dart clients reject unfamiliar signal IDs.
        let includeExtended = call.arguments as? Bool == true
        Self.worker.async {
            let report = checkIOS(includeExtended: includeExtended)
            DispatchQueue.main.async {
                result(["status": report.status, "signals": report.signals])
            }
        }
        #endif
    }
}
