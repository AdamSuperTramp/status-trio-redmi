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
    case offline, unavailable, connected(SignalSource?, screenOn: Bool? = nil)

    static func screenSnapshot(_ output: String) -> Self {
        let lines = output.split(whereSeparator: \.isNewline)
        guard lines.count >= 2 else { return .unavailable }
        switch lines[0].trimmingCharacters(in: .whitespaces) {
        case "mWakefulness=Awake":
            return .connected(SignalSource.parse(lines.dropFirst().joined(separator: "\n")), screenOn: true)
        case "mWakefulness=Asleep" where lines.last == "34":
            return .connected(nil, screenOn: false)
        default: return .unavailable
        }
    }

    var screenOn: Bool? {
        if case .connected(_, let value) = self { return value }
        return nil
    }

    var current: SignalSource? {
        if case .connected(let source, _) = self { return source }
        return nil
    }
}

@MainActor
final class SignalMonitor: ObservableObject {
    static let shared = SignalMonitor(allowsLANSelection: RedmiVolumeReader.lanUID != nil)
    @Published private(set) var changingScreen = false
    @Published private(set) var reading = SignalReading.offline
    @Published private(set) var switching: SignalSource?
    @Published private(set) var failed = false
    @Published private(set) var readingNow = false
    private var panelVisible = false
    private var settingsVisible = false
    private var presented: Bool { panelVisible || settingsVisible }
    var busy: Bool { readingNow || switching != nil || changingScreen }
    var canSwitch: Bool {
        guard case .connected = reading else { return false }
        guard reading.screenOn != false, !changingScreen, switching == nil else { return false }
        // LAN writes recheck the paired endpoint and send an absolute source.
        // Never grant the USB path or a failed/unknown read this exception.
        return !readingNow || (allowsLANSelection && !failed && reading.current != nil
            && lastConfirmed.map { $0.duration(to: now()) < .seconds(60) } == true)
    }
    private let allowsLANSelection: Bool
    private var lastConfirmed: ContinuousClock.Instant?
    private var readGeneration: UInt = 0
    private var invalidated = false
    private let now: () -> ContinuousClock.Instant
    private var expires: ContinuousClock.Instant
    private let read: () async -> SignalReading
    private let write: (SignalSource) async -> Bool
    private let setScreen: (Bool) async -> Bool

    private static func requestScreen(_ on: Bool) async -> Bool {
        let file = RedmiVolumeReader.lanUID == nil ? "usb_source.py" : "lan_panel.py"
        let helper = NSHomeDirectory() + "/Projects/mac-control/devices/redmi-g-pro-32u/" + file
        guard case .exited(let data) = await BoundedProcessInvocation.run(
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/python3"),
            arguments: ["-B", helper, on ? "screen-on" : "screen-off"],
            timeout: .seconds(8), outputLimit: 1024
        ) else { return false }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "screen=requested"
    }

    init(allowsLANSelection: Bool = false,
         now: @escaping () -> ContinuousClock.Instant = { .now },
         read: @escaping () async -> SignalReading = { await RedmiVolumeReader.signalReading() },
         setScreen: @escaping (Bool) async -> Bool = { await SignalMonitor.requestScreen($0) },
         write: @escaping (SignalSource) async -> Bool = { await $0.requestSwitch() }) {
        self.allowsLANSelection = allowsLANSelection
        self.now = now
        self.expires = now()
        self.read = read
        self.write = write
        self.setScreen = setScreen
    }

    func present(_ visible: Bool) {
        guard visible != panelVisible else { return }
        panelVisible = visible
        if visible { refresh(force: false) }
    }

    func presentSettings(_ visible: Bool) {
        settingsVisible = visible
        if visible { refresh() }
    }

    func refresh(force: Bool = true) {
        if force { expires = now() }
        guard presented, force || now() >= expires else { return }
        guard !busy else { invalidated = true; return }
        readingNow = true
        let generation = readGeneration
        Task {
            let result = await read()
            guard generation == readGeneration else { return }
            readingNow = false
            finish(result, failed: false)
        }
    }

    func toggleScreen() {
        guard presented, !busy, let on = reading.screenOn else { return }
        changingScreen = true
        failed = false
        Task {
            let accepted = await setScreen(!on)
            let result = await readback(accepted) { $0.screenOn == !on }
            changingScreen = false
            finish(result, failed: result.screenOn != !on)
        }
    }

    func select(_ source: SignalSource) {
        guard presented, canSwitch else { return }
        if readingNow {
            readGeneration &+= 1
            readingNow = false
        }
        switching = source
        failed = false
        Task {
            let accepted = await write(source)
            let result = await readback(accepted) { $0.current == source }
            switching = nil
            finish(result, failed: result.current != source)
        }
    }

    // Never replay an ambiguous write. Only the readback can be repeated.
    private func readback(_ accepted: Bool, matches: (SignalReading) -> Bool) async -> SignalReading {
        if accepted { try? await Task.sleep(for: .milliseconds(300)) }
        var result = await read()
        for delay in [550, 1000] {
            guard accepted, !matches(result), result != .offline else { break }
            try? await Task.sleep(for: .milliseconds(delay))
            result = await read()
        }
        return result
    }

    private func finish(_ result: SignalReading, failed: Bool) {
        reading = result
        self.failed = failed
        lastConfirmed = !failed && result.current != nil ? now() : nil
        expires = lastConfirmed?.advanced(by: .seconds(5)) ?? now()
        if invalidated {
            invalidated = false
            expires = now()
            if presented { refresh() }
        }
    }
}
