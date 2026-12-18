import ServiceManagement
import CoreBluetooth
import CoreLocation
import Foundation

/// Only the updater supplies a nonce. Registration requires a separate opt-in flag.
@MainActor
enum UpdateCheck {
    static func scheduleIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "--update-check"), index + 1 < args.count,
              let nonce = UUID(uuidString: args[index + 1]) else { return }
        Task {
            try? await Task.sleep(for: .seconds(3))
            let location: String
            switch CLLocationManager().authorizationStatus {
            case .authorizedAlways, .authorizedWhenInUse: location = "allowed"
            case .denied: location = "denied"
            case .restricted: location = "restricted"
            case .notDetermined: location = "notDetermined"
            @unknown default: location = "unknown"
            }
            let bluetooth: String
            switch CBManager.authorization {
            case .allowedAlways: bluetooth = "allowed"
            case .denied: bluetooth = "denied"
            case .restricted: bluetooth = "restricted"
            case .notDetermined: bluetooth = "notDetermined"
            @unknown default: bluetooth = "unknown"
            }
            var result = [
                "location": location, "bluetooth": bluetooth,
                "login": String(describing: SystemLaunchAtLoginService().status),
                "pid": String(ProcessInfo.processInfo.processIdentifier)
            ]
            if args.contains("--enable-panel-low-power") {
                do {
                    try PanelPowerService.register()
                    result["lowPower"] = await PanelPowerService.request(nil) ? "verified" :
                        "status-\(PanelPowerService.service.status.rawValue)"
                } catch { result["lowPower"] = error.localizedDescription }
            }
            let url = URL.cachesDirectory.appendingPathComponent("StatusTrio-\(nonce.uuidString).json")
            try? JSONEncoder().encode(result).write(to: url, options: .atomic)
        }
    }
}
