import Foundation
import CryptoKit

enum RedmiVolumeReader {
    // A locally provisioned HDMI endpoint opts into the LAN transport.
    // Never fall back to LAN on USB pairing errors.
    static let lanUID: String? = {
        let path = NSHomeDirectory() + "/Projects/mac-control/.state/redmi-lan-uid"
        guard let text = try? String(contentsOfFile: path, encoding: .utf8),
              let id = UUID(uuidString: text.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        return id.uuidString
    }()
    static let transportArguments = lanUID == nil ? [] : ["--lan"]
    static let uid = lanUID ?? "61A90A30-0000-0000-1B24-0104B5462778"
    struct Reading: Sendable {
        let scalar: Double
        let muted: Bool
    }

    static func parse(_ text: String) -> Reading? {
        let fields = text.split(whereSeparator: \.isWhitespace)
        guard fields.count == 2, let level = Int(fields[0]), (0...100).contains(level),
              let muted = Bool(String(fields[1])) else { return nil }
        return Reading(scalar: Double(level) / 100, muted: muted)
    }

    private static let volumeQuery = #"dumpsys audio | awk '/^[ -]*STREAM_MUSIC:/{music=1; next} music && /^- STREAM_/{music=0} music && $1=="Muted:"{mute=$2} music && /^[ ]*streamVolume:/{sub(/^[ ]*streamVolume:[ ]*/, ""); print $0, mute; music=0}'"#

    private static let panelQuery = "settings list global | grep -E '^(atmosphere_light_|(xiaomi_)?picture_backlight=)'"

    private static let sourceQuery = "{ dumpsys activity activities | grep 'topResumedActivity='; settings get system current_source_for_tvplayer; }"

    static func read(target: Int? = nil, toggleMute: Bool = false) async -> Reading? {
        if let target, !(0...100).contains(target) { return nil }
        if lanUID != nil, target == nil, !toggleMute {
            return await LANReads.shared.request(.volume).flatMap(parse)
        }
        // Transaction 12 is setStreamVolume on the verified firmware. Flag 1 (FLAG_SHOW_UI) requests the TV volume overlay.
        guard let data = await pairedQuery(
                (target.map { "service call audio 12 i32 3 i32 \($0) i32 1 s16 android >/dev/null && " } ?? "") +
                (toggleMute ? "input keyevent KEYCODE_VOLUME_MUTE && " : "") +
                volumeQuery) else { return nil }
        return parse(data)
    }

    static func panelSettings() async -> String? {
        if lanUID != nil { return await LANReads.shared.request(.panel) }
        return await pairedQuery(panelQuery)
    }

    private static func pairedUSBSerial() async -> String? {
        guard case .exited(let usb) = await BoundedProcessInvocation.run(
                executableURL: URL(fileURLWithPath: "/usr/sbin/ioreg"), arguments: ["-a","-p","IOUSB","-n","MiTV-MFFU1","-r","-d","1"],
                timeout: .seconds(1), outputLimit: 65536),
              let list = try? PropertyListSerialization.propertyList(from: usb, format: nil) as? [[String:Any]],
              list.count == 1, let device = list.first,
              device["USB Product Name"] as? String == "MiTV-MFFU1",
              device["idVendor"] as? Int == 0x18D1, device["idProduct"] as? Int == 0x4EE7,
              let serial = device["USB Serial Number"] as? String,
              serial.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
              let pin = try? String(contentsOfFile: NSHomeDirectory() + "/Projects/mac-control/.state/redmi-usb.sha256", encoding: .utf8),
              SHA256.hash(data: Data(serial.utf8)).map({ String(format:"%02x", $0) }).joined() == pin.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        return serial
    }

    static func signalReading() async -> SignalReading {
        let query = sourceQuery
        if lanUID != nil {
            guard let result = await LANReads.shared.request(.signal) else { return .offline }
            return SignalReading.screenSnapshot(result)
        }
        guard let serial = await pairedUSBSerial() else { return .offline }
        let snapshot = "{ dumpsys power | grep '^ *mWakefulness='; " + query + "; }"
        guard let result = await pairedQuery(snapshot, verifiedSerial: serial) else { return .unavailable }
        return SignalReading.screenSnapshot(result)
    }

    static func signalReady() async -> Bool {
        guard lanUID == nil else { return false }
        return await pairedQuery("echo ready")?.trimmingCharacters(in: .whitespacesAndNewlines) == "ready"
    }

    // Collect only simultaneous reads. Once dispatched, the result cannot be
    // joined by a later refresh or post-write confirmation.
    private actor LANReads {
        static let shared = LANReads()
        enum Field: String, Sendable { case panel, signal, volume }
        private var waiting: [Field: [CheckedContinuation<String?, Never>]] = [:]

        func request(_ field: Field) async -> String? {
            await withCheckedContinuation { continuation in
                let first = waiting.isEmpty
                waiting[field, default: []].append(continuation)
                if first {
                    Task {
                        try? await Task.sleep(for: .milliseconds(field == .signal ? 8 : 25))
                        await flush()
                    }
                }
            }
        }

        private func flush() async {
            let batch = waiting
            waiting.removeAll()
            let keys = batch.keys.map(\.rawValue).sorted()
            let result: [String: String]
            if keys.count == 1, let field = batch.keys.first {
                let command: String
                switch field {
                case .panel: command = panelQuery
                case .signal: command = "screen-snapshot"
                case .volume: command = volumeQuery
                }
                result = await pairedQuery(command, timeout: field == .signal ? .seconds(8) : .seconds(4))
                    .map { [field.rawValue: $0] } ?? [:]
            } else {
                let text = await pairedQuery("snapshot:" + keys.joined(separator: ","), timeout: batch[.signal] == nil ? .seconds(4) : .seconds(8))
                result = text.flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
            }
            for (key, requests) in batch {
                for request in requests { request.resume(returning: result[key.rawValue]) }
            }
        }
    }

    private static func pairedQuery(
        _ command: String, verifiedSerial: String? = nil, timeout: Duration? = nil
    ) async -> String? {
        let deadline = ContinuousClock.now.advanced(by: timeout ?? (lanUID == nil ? .milliseconds(1100) : .seconds(4)))
        func run(_ path: String, _ args: [String]) async -> Data? {
            let left = ContinuousClock.now.duration(to: deadline)
            guard !Task.isCancelled, left > .zero,
                  case .exited(let data) = await BoundedProcessInvocation.run(
                    executableURL: URL(fileURLWithPath: path), arguments: args,
                    timeout: left, outputLimit: 65536) else { return nil }
            return data
        }
        if lanUID != nil {
            let helper = NSHomeDirectory() + "/Projects/mac-control/devices/redmi-g-pro-32u/lan_panel.py"
            guard let output = await run("/opt/homebrew/bin/python3", ["-B", helper, command]) else { return nil }
            return String(decoding: output, as: UTF8.self)
        }
        let serial: String
        if let verifiedSerial { serial = verifiedSerial }
        else if let paired = await pairedUSBSerial() { serial = paired }
        else { return nil }
        guard let data = await run("/opt/homebrew/bin/adb", ["-s", serial, "shell",
                #"test "$(getprop ro.product.model)" = MiTV-MFFU1 && test "$(getprop ro.build.version.incremental)" = OS3.0.120.0.UFFMAMN && "# +
                command])
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}
