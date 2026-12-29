import CoreGraphics
import Foundation

protocol BuiltInBrightnessAccessing: Sendable {
    func read() -> Double?
    func write(_ scalar: Double)
}

struct DisplayServicesBuiltInBrightness: BuiltInBrightnessAccessing {
    static func builtInDisplayID() -> CGDirectDisplayID? {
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
/// can bypass macOS capping the restored brightness (e.g. around 64%) whether
/// Low Power Mode was toggled by the panel or natively by macOS.
final class LowPowerBrightnessMemory: @unchecked Sendable {
    static let shared = LowPowerBrightnessMemory()
    static let tolerance = 0.02
    static let recentDropWindow: TimeInterval = 1.5

    private struct Sample {
        let date: Date
        let scalar: Double
    }

    private let lock = NSLock()
    private let brightness: any BuiltInBrightnessAccessing
    private let settleDelaysNanoseconds: [UInt64]
    private var samples: [Sample] = []
    private var savedScalar: Double?
    private var lastKnownLowPower: Bool?

    init(
        brightness: any BuiltInBrightnessAccessing = DisplayServicesBuiltInBrightness(),
        settleDelaysNanoseconds: [UInt64] = [350_000_000, 500_000_000]
    ) {
        self.brightness = brightness
        self.settleDelaysNanoseconds = settleDelaysNanoseconds
    }

    func seedPowerState(_ isLowPowerMode: Bool, at now: Date = Date()) {
        let shouldSample = lock.withLock { () -> Bool in
            lastKnownLowPower = isLowPowerMode
            return !isLowPowerMode
        }
        if shouldSample {
            recordNonLowPowerSample(at: now)
        }
    }

    func recordNonLowPowerSample(at now: Date = Date()) {
        guard let current = brightness.read() else { return }
        lock.withLock {
            if let last = samples.last, abs(last.scalar - current) <= 0.001 {
                samples[samples.count - 1] = Sample(date: now, scalar: current)
            } else {
                samples.append(Sample(date: now, scalar: current))
                if samples.count > 2 {
                    samples.removeFirst(samples.count - 2)
                }
            }
        }
    }

    func captureBeforeEnable() {
        guard let current = brightness.read() else { return }
        lock.withLock {
            savedScalar = current
            lastKnownLowPower = false
        }
    }

    func clear() {
        lock.withLock { savedScalar = nil }
    }

    /// Updates tracked power state and returns true when the caller should
    /// run `restoreAfterDisable()` for a `true -> false` transition.
    func handlePowerStateChanged(isLowPowerMode: Bool, at now: Date = Date()) -> Bool {
        enum Action {
            case none
            case captureFromHistoryOrRead
            case restore
        }

        let action = lock.withLock { () -> Action in
            guard let previous = lastKnownLowPower else {
                lastKnownLowPower = isLowPowerMode
                return .none
            }
            guard previous != isLowPowerMode else { return .none }
            lastKnownLowPower = isLowPowerMode
            if isLowPowerMode {
                return savedScalar == nil ? .captureFromHistoryOrRead : .none
            }
            return savedScalar != nil ? .restore : .none
        }

        switch action {
        case .none:
            return false
        case .captureFromHistoryOrRead:
            let picked = lock.withLock { () -> Double? in
                if samples.count == 2 {
                    let older = samples[0]
                    let latest = samples[1]
                    if now.timeIntervalSince(latest.date) <= Self.recentDropWindow,
                       latest.scalar + Self.tolerance < older.scalar {
                        return older.scalar
                    }
                }
                return samples.last?.scalar
            } ?? brightness.read()
            if let picked {
                lock.withLock {
                    if savedScalar == nil {
                        savedScalar = picked
                    }
                }
            }
            return false
        case .restore:
            return true
        }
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

/// Event-driven observer that tracks built-in display brightness outside Low
/// Power Mode and restores it when macOS exits Low Power Mode from any entry
/// point (Control Center, System Settings, `pmset`, or the panel).
@MainActor
final class LowPowerBrightnessObserver {
    private let memory: LowPowerBrightnessMemory
    private var displayID: CGDirectDisplayID = 0
    private var observerID: UInt32 = 0
    private var notificationObserver: NSObjectProtocol?
    private var isStarted = false
    private static var nextObserverID: UInt32 = 0x8000_0000

    init(memory: LowPowerBrightnessMemory = .shared) {
        self.memory = memory
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        memory.seedPowerState(ProcessInfo.processInfo.isLowPowerModeEnabled)
        guard DisplayServicesAPI.shared.isAvailable,
              let builtIn = DisplayServicesBuiltInBrightness.builtInDisplayID() else { return }
        Self.nextObserverID &+= 1
        if Self.nextObserverID < 0x8000_0000 { Self.nextObserverID = 0x8000_0001 }
        let id = Self.nextObserverID
        let observer = NotificationCenter.default.addObserver(
            forName: .displayServicesBrightnessDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard (notification.object as? NSNumber)?.uint32Value == id else { return }
            Task { @MainActor [weak self] in
                guard let self, self.isStarted,
                      !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
                self.memory.recordNonLowPowerSample()
            }
        }
        guard DisplayServicesAPI.shared.startBrightnessChangeNotifications(
            for: builtIn, observerID: id
        ) else {
            NotificationCenter.default.removeObserver(observer)
            return
        }
        displayID = builtIn
        observerID = id
        notificationObserver = observer
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        if let notificationObserver {
            NotificationCenter.default.removeObserver(notificationObserver)
            self.notificationObserver = nil
        }
        if displayID != 0, observerID != 0 {
            DisplayServicesAPI.shared.stopBrightnessChangeNotifications(
                for: displayID, observerID: observerID
            )
            displayID = 0
            observerID = 0
        }
    }

    func handlePowerStateChanged(_ isLowPowerMode: Bool) {
        guard isStarted else { return }
        if memory.handlePowerStateChanged(isLowPowerMode: isLowPowerMode) {
            let memory = self.memory
            Task {
                await memory.restoreAfterDisable()
            }
        } else if !isLowPowerMode {
            memory.recordNonLowPowerSample()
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
        brightnessMemory: LowPowerBrightnessMemory = .shared,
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
