import AppKit
import Combine

enum SignalSource: String, Codable, CaseIterable, Sendable {
    case usb = "source-usbc", hdmi1 = "source-hdmi1", hdmi2 = "source-hdmi2", home

    var port: String {
        switch self {
        case .usb: "USB-C"
        case .hdmi1: "HDMI 1"
        case .hdmi2: "HDMI 2"
        case .home: "Home"
        }
    }

    var detail: String {
        if RedmiVolumeReader.lanUID != nil, let index = Self.allCases.firstIndex(of: self) {
            return port + " · ⌃" + String(1 + index)
        }
        let prefs = CFPreferencesCopyAppValue("airCenter.v1" as CFString, "org.hammerspoon.Hammerspoon" as CFString) as? [String: Any]
        guard prefs?["sources"] as? Bool != false, let index = Self.allCases.firstIndex(of: self) else { return port }
        let first = prefs?["firstKey"] as? Int == 5 ? 5 : 1
        return port + " · ⌃" + String(first + index)
    }

    static func parse(_ output: String) -> Self? {
        let lines = output.split(whereSeparator: \.isNewline)
        guard lines.count == 2, lines[0].contains("topResumedActivity=") else { return nil }
        if lines[0].contains(" com.thunderstone.idun.dev/com.gathin.tvhome.MainActivity ") { return .home }
        guard lines[0].contains(" com.xiaomi.mitv.tvplayer/.ExternalSourceActivity ") else { return nil }
        switch lines[1] {
        case "30": return .usb
        case "23": return .hdmi1
        case "24": return .hdmi2
        default: return nil
        }
    }

    @MainActor
    func requestSwitch() async -> Bool {
        let base = NSHomeDirectory() + "/Projects/mac-control/devices/redmi-g-pro-32u/"
        let usesLAN = RedmiVolumeReader.lanUID != nil
        if self == .home && !usesLAN {
            guard await RedmiVolumeReader.signalReady(),
                  NSScreen.screens.contains(where: { $0.localizedName == "Mi Monitor" }) else { return false }
        }
        let executable = "/opt/homebrew/bin/python3"
        let helper = usesLAN ? "lan_panel.py" : "usb_source.py"
        let arguments = ["-B", base + helper, rawValue]
        guard case .exited(let data) = await BoundedProcessInvocation.run(
            executableURL: URL(fileURLWithPath: executable), arguments: arguments,
            timeout: .seconds(usesLAN || self == .home ? 14 : 8), outputLimit: 1024
        ) else { return false }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            == (self == .home ? "home=requested" : "source=" + port)
    }
}

enum SignalReading: Equatable, Sendable {
    case offline, unavailable, connected(SignalSource?)
    var current: SignalSource? {
        if case .connected(let source) = self { return source }
        return nil
    }
}

@MainActor
final class SignalMonitor: ObservableObject {
    @Published private(set) var reading = SignalReading.offline
    @Published private(set) var switching: SignalSource?
    @Published private(set) var failed = false
    @Published private(set) var readingNow = false
    private var presented = false
    private var invalidated = false
    private let now: () -> ContinuousClock.Instant
    private var expires: ContinuousClock.Instant
    private let read: () async -> SignalReading
    private let write: (SignalSource) async -> Bool

    init(now: @escaping () -> ContinuousClock.Instant = { .now },
         read: @escaping () async -> SignalReading = { await RedmiVolumeReader.signalReading() },
         write: @escaping (SignalSource) async -> Bool = { await $0.requestSwitch() }) {
        self.now = now
        self.expires = now()
        self.read = read
        self.write = write
    }

    func present(_ visible: Bool) {
        guard visible != presented else { return }
        presented = visible
        if visible { refresh(force: false) }
    }

    func refresh(force: Bool = true) {
        if force { expires = now() }
        guard presented, force || now() >= expires else { return }
        guard !readingNow, switching == nil else { invalidated = true; return }
        readingNow = true
        Task {
            let result = await read()
            readingNow = false
            finish(result, failed: false)
        }
    }

    func select(_ source: SignalSource) {
        guard presented, switching == nil, !readingNow, case .connected = reading else { return }
        switching = source
        failed = false
        Task {
            // Never replay an ambiguous write. Only the readback can be repeated.
            let accepted = await write(source)
            if accepted { try? await Task.sleep(for: .milliseconds(300)) }
            var result = await read()
            for delay in [550, 1000] {
                guard accepted, result.current != source, result != .offline else { break }
                try? await Task.sleep(for: .milliseconds(delay))
                result = await read()
            }
            switching = nil
            finish(result, failed: result.current != source)
        }
    }

    private func finish(_ result: SignalReading, failed: Bool) {
        reading = result
        self.failed = failed
        expires = !failed && result.current != nil ? now().advanced(by: .seconds(5)) : now()
        if invalidated {
            invalidated = false
            expires = now()
            if presented { refresh() }
        }
    }
}
