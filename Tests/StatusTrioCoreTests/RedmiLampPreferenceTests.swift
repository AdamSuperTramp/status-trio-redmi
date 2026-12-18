import XCTest
@testable import StatusTrioCore

@MainActor
final class RedmiLampPreferenceTests: XCTestCase {
    func testLampDefaultsAndRestoredWheelStep() throws {
        let suite = "RedmiLampPreferences.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removeTestSuite(named: suite) }
        let settings = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        XCTAssertTrue(settings.showsRedmiLamp)
        XCTAssertEqual(settings.redmiLampWheelStep, 1)
        settings.showsRedmiLamp = false
        settings.redmiLampWheelStep = 3

        let restored = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        XCTAssertFalse(restored.showsRedmiLamp)
        XCTAssertEqual(restored.redmiLampWheelStep, 3)
        var wheel = PopupVolumeScrollAdjustment()
        for direction in [-1.0, 1.0] {
            let delta = try XCTUnwrap(wheel.levelDelta(
                deltaY: direction, isPrecise: false, isDirectionInverted: false,
                timestamp: 2 + direction, target: .lamp, settings: restored
            ))
            XCTAssertEqual(delta * 14, direction * 3, accuracy: 1e-9)
        }
    }
}
