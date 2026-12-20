import XCTest
@testable import StatusTrioCore

@MainActor
final class ChargeToFullNowPanelIntegrationTests: XCTestCase {
    func testActionOnlyAppearsOnBatteryDetailsAndHonorsSettingAndClose() async {
        let backend = PanelChargeBackend(state: .activeLimit)
        let chargeToFullNow = ChargeToFullNowController(backend: backend)
        let fixture = PanelStoreFixture()
        fixture.settings.showsChargeToFullNowButton = true
        let panel = fixture.makePanel(chargeToFullNow: chargeToFullNow)

        panel.start()
        fixture.store.start()
        defer {
            panel.stop()
            fixture.store.setPopoverVisible(false)
            fixture.store.stop()
        }

        fixture.store.setPopoverVisible(true)
        fixture.battery.send(connectedBattery(percentage: 80))
        let debounceStarted = await fixture.popupSleeper.waitForCallCount(1, timeout: .seconds(1))
        XCTAssertTrue(debounceStarted)
        fixture.popupSleeper.releaseAll()

        // The summary page never requests PowerUI and shows no action.
        XCTAssertEqual(panel.chargeToFullNowPresentation, .hidden)
        XCTAssertEqual(panel.displayedChargeToFullNowPresentation, .hidden)
        XCTAssertEqual(backend.readCount, 0)

        panel.showBatteryPage()
        let becameAvailable = await waitUntil {
            panel.displayedChargeToFullNowPresentation == .available
        }
        XCTAssertTrue(becameAvailable)
        XCTAssertGreaterThan(backend.readCount, 0)

        fixture.settings.showsChargeToFullNowButton = false
        XCTAssertEqual(panel.displayedChargeToFullNowPresentation, .hidden)
        fixture.settings.showsChargeToFullNowButton = true
        XCTAssertEqual(panel.displayedChargeToFullNowPresentation, .available)

        panel.showSummaryPage()
        XCTAssertEqual(panel.chargeToFullNowPresentation, .hidden)
        XCTAssertEqual(panel.displayedChargeToFullNowPresentation, .hidden)
    }

    func testStopClearsTheDemandWithoutAnotherPowerUIRead() {
        let backend = PanelChargeBackend(state: .activeLimit)
        let chargeToFullNow = ChargeToFullNowController(backend: backend)
        let fixture = PanelStoreFixture()
        fixture.settings.showsChargeToFullNowButton = true
        let panel = fixture.makePanel(chargeToFullNow: chargeToFullNow)

        panel.start()
        fixture.store.setPopoverVisible(true)
        panel.showBatteryPage()
        let readsBeforeStop = backend.readCount

        panel.stop()

        XCTAssertEqual(panel.chargeToFullNowPresentation, .hidden)
        XCTAssertEqual(panel.displayedChargeToFullNowPresentation, .hidden)
        XCTAssertEqual(backend.readCount, readsBeforeStop)
    }

    func testFullBatteryHidesTheActionWhileKeepingTheReadableCapability() async {
        let backend = PanelChargeBackend(state: .activeLimit)
        let chargeToFullNow = ChargeToFullNowController(backend: backend)
        let fixture = PanelStoreFixture()
        fixture.settings.showsChargeToFullNowButton = true
        let panel = fixture.makePanel(chargeToFullNow: chargeToFullNow)

        panel.start()
        fixture.store.start()
        defer {
            panel.stop()
            fixture.store.setPopoverVisible(false)
            fixture.store.stop()
        }
        fixture.store.setPopoverVisible(true)
        fixture.battery.send(connectedBattery(percentage: 100, isCharging: true))
        _ = await fixture.popupSleeper.waitForCallCount(1, timeout: .seconds(1))
        fixture.popupSleeper.releaseAll()
        panel.showBatteryPage()
        await Task.yield()

        XCTAssertEqual(panel.displayedChargeToFullNowPresentation, .hidden)
    }

    private func connectedBattery(
        percentage: Int,
        isCharging: Bool = false
    ) -> BatteryStatus {
        BatteryStatus(
            rawPercentage: percentage,
            isPresent: true,
            isCharging: isCharging,
            isLowPowerMode: false,
            isConnectedToPower: true
        )
    }

    private func waitUntil(
        timeout: Duration = .seconds(1),
        condition: @escaping @MainActor () -> Bool
    ) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }
}

@MainActor
private final class PanelChargeBackend: BatteryChargeControlling {
    let capability: ChargeToFullNowCapability = .available
    var state: ChargeToFullNowDeviceState
    private(set) var readCount = 0

    init(state: ChargeToFullNowDeviceState) {
        self.state = state
    }

    func readState() -> ChargeToFullNowDeviceState {
        readCount += 1
        return state
    }

    func chargeToFullNow() async -> ChargeToFullNowWriteResult {
        .success
    }
}

private extension ChargeToFullNowDeviceState {
    static let activeLimit = ChargeToFullNowDeviceState(
        mclEnabledRawValue: 1,
        mclLimit: 80,
        chargingOverrideAllowed: false
    )
}
