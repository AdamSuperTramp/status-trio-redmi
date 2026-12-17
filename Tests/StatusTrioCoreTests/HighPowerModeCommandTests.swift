import XCTest
@testable import StatusTrioCore

final class HighPowerModeCommandTests: XCTestCase {
    func testCapabilityProbeReadsTheCapabilityList() {
        let output = """
        Capabilities for AC Power:
         displaysleep
         lowpowermode
         highpowermode
        """
        XCTAssertTrue(HighPowerModeCommand.isSupported(fromCapabilitiesOutput: output))
    }

    func testCapabilityProbeIsFalseWhenTheKeyIsMissing() {
        // A Mac without High Power Mode support simply does not list the key.
        // That has to be "unsupported", not "unknown", so the control is hidden.
        let output = """
        Capabilities for AC Power:
         displaysleep
         lowpowermode
        """
        XCTAssertFalse(HighPowerModeCommand.isSupported(fromCapabilitiesOutput: output))
        XCTAssertFalse(HighPowerModeCommand.isSupported(fromCapabilitiesOutput: ""))
    }

    func testParserReadsTheUnifiedHighPowerValue() {
        // macOS 26+ prints the unified `powermode` key: 2 is High Power.
        let output = """
        Battery Power:
         powermode            2
        AC Power:
         powermode            2
        """
        XCTAssertEqual(HighPowerModeCommand.parseEnabled(fromPmsetOutput: output), true)
    }

    func testParserTreatsAutomaticAndLowPowerAsHighPowerOff() {
        // 0 is Automatic and 1 is Low Power; neither means High Power.
        XCTAssertEqual(
            HighPowerModeCommand.parseEnabled(fromPmsetOutput: " powermode            0"),
            false
        )
        XCTAssertEqual(
            HighPowerModeCommand.parseEnabled(fromPmsetOutput: " powermode            1"),
            false
        )
    }

    func testParserReadsTheLegacyHighPowerKey() {
        XCTAssertEqual(
            HighPowerModeCommand.parseEnabled(fromPmsetOutput: " highpowermode        1"),
            true
        )
    }

    func testParserReturnsNilWithoutAnyPowerModeKey() {
        // Unknown must stay unknown: reporting "off" would let the app write
        // over a mode it never observed.
        XCTAssertNil(
            HighPowerModeCommand.parseEnabled(
                fromPmsetOutput: """
                 displaysleep         2
                 sleep                1
                """
            )
        )
    }
}
