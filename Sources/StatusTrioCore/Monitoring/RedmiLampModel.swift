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

    init?(_ fields: [Int]) {
        guard fields.count == 5,
              zip(fields, [4,14,2,4,3]).allSatisfy({ (0...$1).contains($0) }) else { return nil }
        (mode, level, temperature, color, last) = (fields[0], fields[1], fields[2], fields[3], fields[4])
    }

    mutating func select(_ next: Int) {
        if next == 4 && enabled { last = mode }
        mode = next
    }
}

@MainActor
final class RedmiLampModel: ObservableObject {
    @Published private(set) var state: LampState?
    @Published private(set) var failed = false
    @Published var expanded = false
    private var visible = false
    private var busy = false
    private var pending: LampState?
    private var remainder = 0.0
    private var lastScroll = 0.0
    private let request: @Sendable (LampState?) async -> LampState?

    init(request: @escaping @Sendable (LampState?) async -> LampState? = perform) {
        self.request = request
    }

    func openPanel() {
        guard !visible else { return }
        visible = true
        refresh()
    }
    func closePanel() { visible = false; expanded = false }

    func refresh() {
        guard visible, !busy else { return }
        failed = false
        send(nil)
    }

    func edit(_ change: (inout LampState) -> Void) {
        guard visible, !failed, var next = state else { return }
        change(&next)
        guard next != state else { return }
        state = next
        if busy { pending = next } else { send(next) }
    }

    func scroll(_ delta: Double, at time: Double) {
        guard state?.manual == true, delta.isFinite else { return }
        if time - lastScroll > 0.35 || delta * remainder < 0 { remainder = 0 }
        lastScroll = time
        remainder += delta * 14
        let steps = Int(remainder.rounded(.towardZero))
        remainder -= Double(steps)
        edit { $0.level = min(14, max(0, $0.level + steps)) }
    }

    // One in-flight operation. A late reply must never replace a newer drag.
    private func send(_ target: LampState?) {
        busy = true
        Task { [weak self, request] in
            let result = await request(target)
            guard let self else { return }
            self.busy = false
            if let next = self.pending, result != nil {
                self.pending = nil
                if next != target { self.send(next); return }
            }
            self.pending = nil
            self.failed = result == nil
            self.state = result
        }
    }

    nonisolated static func perform(_ target: LampState?) async -> LampState? {
        let path = NSHomeDirectory() + "/Projects/mac-control/devices/redmi-g-pro-32u/usb_lamp.py"
        guard case .exited(let output) = await BoundedProcessInvocation.run(
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/python3"),
            arguments: ["-B", path] + (target?.values.map(String.init) ?? []),
            timeout: .seconds(6), outputLimit: 256
        ) else { return nil }
        let fields = String(decoding: output, as: UTF8.self).split(whereSeparator: { $0.isWhitespace })
        guard fields.count == 5 else { return nil }
        return LampState(fields.compactMap { Int($0) })
    }
}
