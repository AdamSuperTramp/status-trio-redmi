import CoreGraphics
import Foundation

protocol BuiltInBrightnessAccessing: Sendable {
    func read() -> Double?
    func write(_ scalar: Double)
}

struct DisplayServicesBuiltInBrightness: BuiltInBrightnessAccessing {
    private static func builtInDisplayID() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    func read() -> Double? {
        guard DisplayServicesAPI.shared.isAvailable,
              let displayID = Self.builtInDisplayID() else { return nil }
        var value: Float = 0
        guard DisplayServicesAPI.shared.getBrightness(displayID, &value) == 0,
              value.isFinite else { return nil }
        return Double(min(1, max(0, value)))
    }

    func write(_ scalar: Double) {
        guard scalar.isFinite,
              DisplayServicesAPI.shared.isAvailable,
              let displayID = Self.builtInDisplayID() else { return }
        _ = DisplayServicesAPI.shared.setBrightness(displayID, Float(min(1, max(0, scalar))))
    }
}

/// Remembers the built-in brightness before entering Low Power Mode so exiting
/// can bypass macOS capping the restored brightness (e.g. around 64%).
final class LowPowerBrightnessMemory: @unchecked Sendable {
    static let tolerance = 0.02

    private let lock = NSLock()
    private let brightness: any BuiltInBrightnessAccessing
    private let settleDelaysNanoseconds: [UInt64]
    private var savedScalar: Double?

    init(
        brightness: any BuiltInBrightnessAccessing = DisplayServicesBuiltInBrightness(),
        settleDelaysNanoseconds: [UInt64] = [350_000_000, 500_000_000]
    ) {
        self.brightness = brightness
        self.settleDelaysNanoseconds = settleDelaysNanoseconds
    }

    func captureBeforeEnable() {
        guard let current = brightness.read() else { return }
        lock.withLock { savedScalar = current }
    }

    func clear() {
        lock.withLock { savedScalar = nil }
    }

    func restoreAfterDisable() async {
        guard let target = lock.withLock({ () -> Double? in
            defer { savedScalar = nil }
            return savedScalar
        }) else { return }

        for delay in settleDelaysNanoseconds {
            if delay > 0 {
                try? await Task.sleep(nanoseconds: delay)
            }
            guard let current = brightness.read(), current + Self.tolerance < target else {
                continue
            }
            brightness.write(target)
        }
    }
}

/// Read without privileges. Writes use the approved, signed service only.
struct PanelLowPowerClient: LowPowerModeClienting {
    // Both panel windows must observe the same in-flight write.
    @MainActor static let controller = LowPowerModeController(client: PanelLowPowerClient())

    private let brightnessMemory: LowPowerBrightnessMemory
    private let requestPower: @Sendable (Bool) async -> Bool
    private let readMode: @Sendable () async throws -> (key: String, enabled: Bool)

    init(
        brightnessMemory: LowPowerBrightnessMemory = LowPowerBrightnessMemory(),
        requestPower: @escaping @Sendable (Bool) async -> Bool = { await PanelPowerService.request($0) },
        readMode: (@Sendable () async throws -> (key: String, enabled: Bool))? = nil
    ) {
        self.brightnessMemory = brightnessMemory
        self.requestPower = requestPower
        self.readMode = readMode ?? { try await Self.readSystemMode() }
    }

    static func mode(in output: String) -> (key: String, enabled: Bool)? {
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 2, fields[0] == "lowpowermode" || fields[0] == "powermode",
                  fields[1] == "0" || fields[1] == "1" else { continue }
            return (fields[0] == "lowpowermode" ? "lowpowermode" : "powermode", fields[1] == "1")
        }
        return nil
    }

    private static func read(_ option: String) async throws -> String {
        guard case .exited(let data) = await BoundedProcessInvocation.run(
            executableURL: URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["-g"] + (option.isEmpty ? [] : [option]),
            timeout: .seconds(3), outputLimit: 65536
        ) else { throw LowPowerModeClientError.helperUnavailable }
        return String(decoding: data, as: UTF8.self)
    }

    private static func readSystemMode() async throws -> (key: String, enabled: Bool) {
        guard let mode = Self.mode(in: try await read("")) else { throw LowPowerModeClientError.helperUnavailable }
        return mode
    }

    func readLowPowerMode() async throws -> Bool { try await readMode().enabled }

    func setLowPowerMode(_ enabled: Bool) async throws -> Bool {
        let mode = try await readMode()
        if mode.enabled == enabled { return enabled }
        if enabled {
            brightnessMemory.captureBeforeEnable()
        }
        guard mode.key == "lowpowermode", await requestPower(enabled),
              try await readLowPowerMode() == enabled else {
            if enabled { brightnessMemory.clear() }
            throw LowPowerModeClientError.helperUnavailable
        }
        if !enabled {
            await brightnessMemory.restoreAfterDisable()
        }
        return enabled
    }
}
