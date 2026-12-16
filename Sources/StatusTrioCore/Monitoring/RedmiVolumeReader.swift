import Foundation
import CryptoKit

enum RedmiVolumeReader {
    static let uid = "61A90A30-0000-0000-1B24-0104B5462778"
    static func scalar(_ text: String) -> Double? {
        let values = text.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("[V] volume is ") }
        guard values.count == 1, let row = values.first,
              let value = Int(row.split(separator: " ").dropFirst(3).first ?? ""),
              (0...100).contains(value), row == "[V] volume is \(value) in range [0..100]" else { return nil }
        return Double(value) / 100
    }

    static func read(target: Int? = nil) async -> Double? {
        guard target == nil || (0...100).contains(target!) else { return nil }
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(1100))
        func run(_ path: String, _ args: [String]) async -> Data? {
            let left = ContinuousClock.now.duration(to: deadline)
            guard !Task.isCancelled, left > .zero,
                  case .exited(let data) = await BoundedProcessInvocation.run(
                    executableURL: URL(fileURLWithPath: path), arguments: args,
                    timeout: left, outputLimit: 65536) else { return nil }
            return data
        }
        guard let usb = await run("/usr/sbin/ioreg", ["-a","-p","IOUSB","-n","MiTV-MFFU1","-r","-d","1"]),
              let list = try? PropertyListSerialization.propertyList(from: usb, format: nil) as? [[String:Any]],
              list.count == 1, let device = list.first,
              device["USB Product Name"] as? String == "MiTV-MFFU1",
              device["idVendor"] as? Int == 0x18D1, device["idProduct"] as? Int == 0x4EE7,
              let serial = device["USB Serial Number"] as? String,
              serial.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil,
              let pin = try? String(contentsOfFile: NSHomeDirectory() + "/Projects/mac-control/.state/redmi-usb.sha256", encoding: .utf8),
              SHA256.hash(data: Data(serial.utf8)).map({ String(format:"%02x", $0) }).joined() == pin.trimmingCharacters(in: .whitespacesAndNewlines),
              let data = await run("/opt/homebrew/bin/adb", ["-s", serial, "shell",
                #"test "$(getprop ro.product.model)" = MiTV-MFFU1 && test "$(getprop ro.build.version.incremental)" = OS3.0.120.0.UFFMAMN && "# +
                (target.map { "service call audio 12 i32 3 i32 \($0) i32 1 s16 android >/dev/null && " } ?? "") +
                "cmd media_session volume --stream 3 --get"])
        else { return nil }
        return scalar(String(decoding: data, as: UTF8.self))
    }
}
