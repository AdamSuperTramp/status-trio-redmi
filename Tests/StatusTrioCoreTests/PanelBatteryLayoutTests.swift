import XCTest
@testable import StatusTrioCore

@MainActor
final class PanelBatteryLayoutTests: XCTestCase {
    func testQuickActionsOfferOnlyLowPowerOnBatteryHosts() {
        let actions: [QuickActionID] = [.lockScreen, .lowPowerMode, .lidSleepOff, .highPowerMode, .cleanScreen]
        XCTAssertEqual(actions.filter { $0.availableInPanel(hasBattery: true) },
                       [.lockScreen, .lowPowerMode, .cleanScreen])
        XCTAssertEqual(actions.filter { $0.availableInPanel(hasBattery: false) }, [.lockScreen, .cleanScreen])
    }

    func testVisibilityAndOrderRoundTrip() throws {
        let suite = "PanelLayout.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        XCTAssertTrue(settings.returnsToSummaryOnOpen)
        XCTAssertEqual(settings.batteryLayout.visible.count, 6)
        settings.batteryLayout.visible.remove(.capacity)
        settings.batteryLayout.visible.insert(.voltage)
        settings.batteryLayout.showsSwitch = false
        settings.batteryLayout.order.swapAt(0, 2)
        let restored = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        XCTAssertEqual(restored.batteryLayout, settings.batteryLayout)
        XCTAssertNil(BatteryDetailLayout("on,+power,+power"))
        XCTAssertNil(BatteryDetailLayout("off,+unknown"))
    }

    func testPortDisplayedWithoutPowerSensors() throws {
        let suite = "PortDemand.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        settings.showsBatteryPowerFlow = false
        settings.batteryLayout.visible = [.port, .temperature, .uptime]
        XCTAssertFalse(settings.batteryPowerDisplayOptions.showsAnyPower)
        var details = BatteryDetails()
        details.inputPortType = "MagSafe 3"
        let status = BatteryStatus(rawPercentage: 80, isPresent: true, isCharging: true,
                                   isLowPowerMode: false, isConnectedToPower: true)
        let localization = Localization(defaults: defaults, preferredLanguages: ["en"])
        func hasPort() -> Bool {
            PanelDetailMapper.battery(status: status, details: details, localization: localization,
                powerOptions: settings.batteryPowerDisplayOptions).rows.contains { $0.value == "MagSafe 3" }
        }
        XCTAssertTrue(hasPort())
        settings.batteryLayout.visible.remove(.port)
        XCTAssertFalse(hasPort())
        settings.batteryLayout.visible.insert(.current)
        XCTAssertTrue(settings.batteryPowerDisplayOptions.showsCharging)
        settings.showsBatteryPowerFlow = true
        XCTAssertTrue(settings.batteryPowerDisplayOptions.showsBreakdown)
    }

    func testLowPowerParsingRejectsUnsupportedModes() {
        XCTAssertEqual(PanelLowPowerClient.mode(in: " lowpowermode 1")?.enabled, true)
        XCTAssertEqual(PanelLowPowerClient.mode(in: " powermode 0")?.enabled, false)
        XCTAssertNil(PanelLowPowerClient.mode(in: "powermode 2"))
        XCTAssertNil(PanelLowPowerClient.mode(in: "highpowermode 1"))
    }

    func testLowPowerRestoresBuiltInBrightnessCappedOnExit() async throws {
        final class FakeBrightness: BuiltInBrightnessAccessing, @unchecked Sendable {
            private let lock = NSLock()
            var value: Double?
            var writes: [Double] = []
            init(_ initial: Double) { self.value = initial }
            func read() -> Double? { lock.withLock { value } }
            func write(_ scalar: Double) {
                lock.withLock {
                    writes.append(scalar)
                    value = scalar
                }
            }
        }
        final class FakeMode: @unchecked Sendable {
            private let lock = NSLock()
            var enabled = false
            func read() -> (key: String, enabled: Bool) {
                lock.withLock { ("lowpowermode", enabled) }
            }
            func set(_ next: Bool) -> Bool {
                lock.withLock { enabled = next }
                return true
            }
        }

        let brightness = FakeBrightness(0.85)
        let mode = FakeMode()
        let memory = LowPowerBrightnessMemory(brightness: brightness, settleDelaysNanoseconds: [0])
        let client = PanelLowPowerClient(
            brightnessMemory: memory,
            requestPower: { mode.set($0) },
            readMode: { mode.read() }
        )

        let enabled = try await client.setLowPowerMode(true)
        XCTAssertTrue(enabled)
        // Simulate macOS dimming in Low Power Mode and capping restore at 64%.
        brightness.value = 0.64

        let disabled = try await client.setLowPowerMode(false)
        XCTAssertFalse(disabled)
        XCTAssertEqual(brightness.writes, [0.85])
        XCTAssertEqual(brightness.read(), 0.85)
    }

    func testLowPowerSkipsBrightnessWriteWhenAlreadyRestored() async throws {
        final class FakeBrightness: BuiltInBrightnessAccessing, @unchecked Sendable {
            private let lock = NSLock()
            var value: Double?
            var writes: [Double] = []
            init(_ initial: Double) { self.value = initial }
            func read() -> Double? { lock.withLock { value } }
            func write(_ scalar: Double) {
                lock.withLock {
                    writes.append(scalar)
                    value = scalar
                }
            }
        }
        final class FakeMode: @unchecked Sendable {
            private let lock = NSLock()
            var enabled = false
            func read() -> (key: String, enabled: Bool) {
                lock.withLock { ("lowpowermode", enabled) }
            }
            func set(_ next: Bool) -> Bool {
                lock.withLock { enabled = next }
                return true
            }
        }

        let brightness = FakeBrightness(0.85)
        let mode = FakeMode()
        let memory = LowPowerBrightnessMemory(brightness: brightness, settleDelaysNanoseconds: [0])
        let client = PanelLowPowerClient(
            brightnessMemory: memory,
            requestPower: { mode.set($0) },
            readMode: { mode.read() }
        )

        _ = try await client.setLowPowerMode(true)
        brightness.value = 0.84
        _ = try await client.setLowPowerMode(false)
        XCTAssertTrue(brightness.writes.isEmpty)
    }

    func testLowPowerNativeTransitionRestoresPreDropSample() async {
        final class FakeBrightness: BuiltInBrightnessAccessing, @unchecked Sendable {
            private let lock = NSLock()
            var value: Double?
            var writes: [Double] = []
            init(_ initial: Double) { self.value = initial }
            func read() -> Double? { lock.withLock { value } }
            func write(_ scalar: Double) {
                lock.withLock {
                    writes.append(scalar)
                    value = scalar
                }
            }
        }

        let brightness = FakeBrightness(0.85)
        let memory = LowPowerBrightnessMemory(brightness: brightness, settleDelaysNanoseconds: [0])
        let base = Date(timeIntervalSince1970: 1_000)
        memory.seedPowerState(false, at: base)

        // Simulate macOS dropping brightness to 0.64 shortly before posting power state change.
        brightness.value = 0.64
        memory.recordNonLowPowerSample(at: base.addingTimeInterval(0.3))
        XCTAssertFalse(memory.handlePowerStateChanged(isLowPowerMode: true, at: base.addingTimeInterval(0.6)))

        // Exiting Low Power Mode leaves brightness capped at 0.64.
        XCTAssertTrue(memory.handlePowerStateChanged(isLowPowerMode: false, at: base.addingTimeInterval(10)))
        await memory.restoreAfterDisable()
        XCTAssertEqual(brightness.writes, [0.85])
        XCTAssertEqual(brightness.read(), 0.85)
    }

    func testLowPowerNativeTransitionUsesLatestSampleWhenNoSuddenDrop() async {
        final class FakeBrightness: BuiltInBrightnessAccessing, @unchecked Sendable {
            private let lock = NSLock()
            var value: Double?
            var writes: [Double] = []
            init(_ initial: Double) { self.value = initial }
            func read() -> Double? { lock.withLock { value } }
            func write(_ scalar: Double) {
                lock.withLock {
                    writes.append(scalar)
                    value = scalar
                }
            }
        }

        let brightness = FakeBrightness(0.85)
        let memory = LowPowerBrightnessMemory(brightness: brightness, settleDelaysNanoseconds: [0])
        let base = Date(timeIntervalSince1970: 1_000)
        memory.seedPowerState(false, at: base)

        // User intentionally lowered brightness well before entering Low Power Mode.
        brightness.value = 0.72
        memory.recordNonLowPowerSample(at: base.addingTimeInterval(20))
        XCTAssertFalse(memory.handlePowerStateChanged(isLowPowerMode: true, at: base.addingTimeInterval(25)))

        brightness.value = 0.64
        XCTAssertTrue(memory.handlePowerStateChanged(isLowPowerMode: false, at: base.addingTimeInterval(35)))
        await memory.restoreAfterDisable()
        XCTAssertEqual(brightness.writes, [0.72])
        XCTAssertEqual(brightness.read(), 0.72)
    }
}
