import SwiftUI
import Testing
@testable import StatusTrioCore

@MainActor
struct RoundTwoTests {
    @Test func localDimensions() {
        #expect(PanelLayout.resolvedWidth(300) == 300)
        #expect(PanelLayout.resolvedWidth(400) == 400)
        #expect(PanelLayout.resolvedWidth(401) == PanelLayout.resolvedWidth(0))
        #expect(PanelLayout.resolvedGap(4) == 4)
        #expect(PanelLayout.resolvedGap(16) == 16)
        #expect(PanelLayout.resolvedGap(17) == PanelLayout.dividerGap)
    }

    @Test func lowBattery() {
        #expect(BluetoothBatteryLevelText.tint(10, enabled: true) == Color.red)
        #expect(BluetoothBatteryLevelText.tint(11, enabled: true) == Color.orange)
        #expect(BluetoothBatteryLevelText.tint(20, enabled: true) == Color.orange)
        #expect(BluetoothBatteryLevelText.tint(21, enabled: true) == nil)
        #expect(BluetoothBatteryLevelText.tint(0, enabled: false) == nil)
    }

    @Test func pinsPreserveOrderAndNeverInventBattery() {
        let l = Localization()
        let first = ("a\nMouse", "  M ")
        let second = ("b\nKeyboard", "")
        func names(_ slots: [(String, String)]) -> [String] {
            BluetoothPanelPin.resolve(slots, devices: [], levels: [:], live: false, localization: l).map(\.name)
        }
        #expect(names([first, second]) == ["M", "Keyboard"])
        #expect(names([second, first]) == ["Keyboard", "M"])
        #expect(names([first, first]) == ["M"])
        #expect(names([("", ""), second]) == ["Keyboard"])
        let pins = BluetoothPanelPin.resolve([first, second], devices: [], levels: [:], live: true, localization: l)
        #expect(pins.allSatisfy { !$0.connected && $0.level == nil })
    }
}
