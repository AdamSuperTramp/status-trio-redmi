import Foundation
import Combine

struct LampState: Equatable, Sendable {
    var mode: Int
    var level: Int
    var temperature: Int
    var color: Int
    var last: Int

    var values: [Int] { [mode, level, temperature, color, last] }
    var manual: Bool { mode == 0 || mode == 2 }
    var enabled: Bool { mode != 4 }
    var scalar: Double { Double(level) / 14 }

    init?(_ fields: [Int], extended: Bool = false) {
        guard fields.count == 5,
              zip(fields, [4,14,2,extended ? 16 : 4,3]).allSatisfy({ (0...$1).contains($0) }) else { return nil }
        (mode, level, temperature, color, last) = (fields[0], fields[1], fields[2], fields[3], fields[4])
    }

    mutating func select(_ next: Int) {
        if next == 4 && enabled { last = mode }
        mode = next
    }
}

/// The TV has only one level and five color slots. Keep the extra state
/// locally and discard an extended selection if any native field changes.
struct LampMemory: Codable, Equatable {
    var fixed: [Int]?
    var light: Int?
    var solid: Int?

    mutating func reconcile(_ raw: LampState) -> LampState {
        if let fixed, let saved = LampState(fixed, extended: true), saved.color >= 5 {
            var projected = saved
            projected.color = 0
            if projected == raw { return saved }
        }
        fixed = nil
        return raw
    }

    mutating func remember(_ state: LampState) {
        fixed = state.color >= 5 ? state.values : nil
        if state.mode == 0 { light = state.level }
        if state.mode == 2 && state.manual { solid = state.level }
    }

    func level(for state: LampState) -> Int {
        let saved = state.mode == 0 ? light : solid
        guard state.manual, let saved, (0...14).contains(saved) else { return state.level }
        return saved
    }

    private static var key: String { "redmiLamp.memory." + RedmiVolumeReader.uid }
    static var current: Self {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
            return saved
        }
        set {
            if newValue != current, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: key)
            }
        }
    }
}

@MainActor
final class LampPreview: ObservableObject {
    static let shared = LampPreview()
    @Published private(set) var color: Int?
    @Published private(set) var failed = false
    private var writes = 0

    func beginWrite() { writes += 1 }
    func endWrite() { writes -= 1 }

    func start(_ id: Int) {
        guard color == nil, (0...16).contains(id) else { return }
        guard writes == 0 else { failed = true; return }
        color = id
        failed = false
        Task {
            defer { color = nil }
            guard let raw = await RedmiLampModel.invoke([], timeout: 4) else { failed = true; return }
            var memory = LampMemory.current
            let previous = memory.reconcile(raw)
            LampMemory.current = memory
            let result = await RedmiLampModel.invoke(["--preview", String(id)] + previous.values.map(String.init),
                                                     timeout: 11)
            failed = result != previous
        }
    }
}

// Only simultaneous hardware reads share an operation. The lamp's display
// cache does not affect backlight reads or device checks on writes.
struct RedmiPanelSnapshot: Sendable {
    let lamp: LampState?
    let backlight: Double?

    init(_ output: String) {
        var fields = [String: Int]()
        for line in output.split(whereSeparator: { $0.isNewline }) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2, let number = Int(parts[1]) else { continue }
            fields[String(parts[0])] = number
        }
        let keys = ["switcher_pm2", "illumination", "color_temp", "color_value", "last_before_off"]
        lamp = LampState(keys.compactMap { fields["atmosphere_light_" + $0] })
        if let value = fields["picture_backlight"], value == fields["xiaomi_picture_backlight"],
           (1...100).contains(value) {
            backlight = Double(value) / 100
        } else {
            backlight = nil
        }
    }

    @MainActor private static var active: Task<RedmiPanelSnapshot?, Never>?

    @MainActor static func read() async -> RedmiPanelSnapshot? {
        if let active { return await active.value }
        let task = Task { await RedmiVolumeReader.panelSettings().map { RedmiPanelSnapshot($0) } }
        active = task
        defer { active = nil }
        return await task.value
    }
}

@MainActor
final class RedmiLampModel: ObservableObject {
    @Published private(set) var state: LampState?
    @Published private(set) var failed = false
    @Published var expanded = false
    private var visible = false
    private var busy = false
    private var pending: LampState? {
        didSet {
            if oldValue == nil, pending != nil { LampPreview.shared.beginWrite() }
            if oldValue != nil, pending == nil { LampPreview.shared.endWrite() }
        }
    }
    private var settling: Task<Void, Never>?
    private var levels = LampMemory.current
    private var remainder = 0.0
    private var lastScroll = 0.0
    private let now: () -> ContinuousClock.Instant
    private var lastConfirmed: ContinuousClock.Instant?
    private var reuseCheck: Task<Void, Never>?
    private let request: @Sendable (LampState?) async -> LampState?

    init(now: @escaping () -> ContinuousClock.Instant = { ContinuousClock.now },
         request: @escaping @Sendable (LampState?) async -> LampState? = perform) {
        self.now = now
        self.request = request
    }

    func openPanel() {
        guard !visible else { return }
        visible = true
        if let stamp = lastConfirmed {
            let remaining = now().duration(to: stamp.advanced(by: .seconds(5)))
            if remaining > .zero {
                reuseCheck = Task { [weak self] in
                    do { try await Task.sleep(for: remaining) } catch { return }
                    guard let self, self.visible, self.lastConfirmed == stamp else { return }
                    self.refresh()
                }
                return
            }
        }
        refresh()
    }
    func closePanel() {
        reuseCheck?.cancel()
        reuseCheck = nil
        visible = false
        if expanded { expanded = false }
        flush()
    }

    func refresh() {
        guard visible, !busy, pending == nil else { return }
        if failed { failed = false }
        send(nil)
    }

    func edit(coalesce: Bool = false, independent: Bool = true, _ change: (inout LampState) -> Void) {
        guard visible, !failed, LampPreview.shared.color == nil, let old = state else { return }
        var next = old
        change(&next)
        if next.mode != old.mode || next.manual != old.manual {
            remainder = 0
            levels.remember(old)
            if independent { next.level = levels.level(for: next) }
        }
        guard next != state else { return }
        state = next
        pending = next
        settling?.cancel()
        settling = nil
        if coalesce {
            settling = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                self?.flush()
            }
        } else {
            flush()
        }
    }

    func flush() {
        settling?.cancel()
        settling = nil
        guard !busy, let next = pending else { return }
        pending = nil
        send(next)
    }

    func scroll(_ delta: Double, at time: Double) {
        guard state?.manual == true, delta.isFinite else { return }
        if time - lastScroll > 0.35 || delta * remainder < 0 { remainder = 0 }
        lastScroll = time
        remainder += delta * 14
        let steps = Int(remainder.rounded(.towardZero))
        remainder -= Double(steps)
        edit(coalesce: true) { $0.level = min(14, max(0, $0.level + steps)) }
    }

    // One in-flight operation. A late reply must never replace a newer drag.
    private func send(_ target: LampState?) {
        reuseCheck?.cancel()
        reuseCheck = nil
        busy = true
        if target != nil { LampPreview.shared.beginWrite() }
        Task { [weak self, request] in
            let result = await request(target)
            if target != nil { LampPreview.shared.endWrite() }
            guard let self else { return }
            self.busy = false
            if let next = self.pending, result != nil {
                if next != target {
                    if self.settling == nil { self.flush() }
                    return
                }
            }
            self.pending = nil
            self.lastConfirmed = result == nil ? nil : self.now()
            if self.failed != (result == nil) { self.failed = result == nil }
            if let result { self.levels.remember(result) }
            if self.state != result { self.state = result }
        }
    }

    nonisolated static func perform(_ target: LampState?) async -> LampState? {
        if let target {
            guard let confirmed = await invoke(["--palette"] + target.values.map(String.init), timeout: 6),
                  confirmed == target else { return nil }
            LampMemory.current.remember(confirmed)
            return confirmed
        }
        guard let raw = await RedmiPanelSnapshot.read()?.lamp else { return nil }
        var memory = LampMemory.current
        let result = memory.reconcile(raw)
        memory.remember(result)
        LampMemory.current = memory
        return result
    }

    nonisolated static func invoke(_ args: [String], timeout: Int) async -> LampState? {
        let path = NSHomeDirectory() + "/Projects/mac-control/devices/redmi-g-pro-32u/usb_lamp.py"
        guard case .exited(let output) = await BoundedProcessInvocation.run(
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/python3"),
            arguments: ["-B", path] + RedmiVolumeReader.transportArguments + args,
            timeout: .seconds(timeout), outputLimit: 256
        ) else { return nil }
        let fields = String(decoding: output, as: UTF8.self).split(whereSeparator: { $0.isWhitespace })
        guard fields.count == 5 else { return nil }
        return LampState(fields.compactMap { Int($0) }, extended: !args.isEmpty)
    }
}
