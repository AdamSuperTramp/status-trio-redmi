import Foundation
import Testing
@testable import StatusTrioCore

@MainActor
struct PanelLevelScrollStepTests {
    @Test func deviceOverridesPersistAndFallBack() throws {
        let name = "PanelLevelScrollStepTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        #expect(store.scrollWheelStep(kind: .brightness, deviceID: "air") == 5)
        #expect(store.scrollWheelOverrides.isEmpty)
        store.popupScrollWheelStepPercent = 8
        store.scrollWheelOverrides = [ScrollWheelOverride(kind: .output, deviceID: "monitor", deviceName: "Monitor", percent: 2)]
        #expect(store.scrollWheelStep(kind: .output, deviceID: "monitor") == 2)
        #expect(store.scrollWheelStep(kind: .brightness, deviceID: "monitor") == 8)
        #expect(store.scrollWheelStep(kind: .output, deviceID: "other") == 8)
        var adjustment = PopupVolumeScrollAdjustment()
        let wheel = adjustment.levelDelta(deltaY: 1, isPrecise: false, isDirectionInverted: false,
                                          timestamp: 1, target: .volume, settings: store, deviceID: "monitor")
        #expect(wheel == 0.02)
        let trackpad = adjustment.levelDelta(deltaY: 2.5, isPrecise: true, isDirectionInverted: false,
                                             timestamp: 2, target: .volume, settings: store, deviceID: "monitor")
        #expect(trackpad == 0.005)
        #expect(SettingsStore(defaults: defaults, systemChargeLimit: { nil }).scrollWheelStep(kind: .output, deviceID: "monitor") == 2)
        store.setBrightnessWheelStep(5, displayID: "monitor", name: "Monitor")
        store.setBrightnessWheelStep(3.5, displayID: "monitor", name: "Monitor")
        #expect(store.scrollWheelOverrides.count == 2)
        #expect(store.scrollWheelStep(kind: .output, deviceID: "monitor") == 2)
        #expect(store.scrollWheelStep(kind: .brightness, deviceID: "air") == 8)
        let restored = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        #expect(restored.scrollWheelStep(kind: .brightness, deviceID: "monitor") == 3.5)
        store.scrollWheelOverrides.removeAll()
        #expect(store.scrollWheelStep(kind: .output, deviceID: "monitor") == 8)
    }
    @Test(arguments: [1.0, 2.5, 5.0, 10.0, 20.0])
    func allSlidersReadTheLiveStepAndKeepTrackpadContinuous(_ percent: Double) throws {
        let name = "PanelLevelScrollStepTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        var adjustment = PopupVolumeScrollAdjustment()
        let targets: [PanelLevelScrollTarget] = [.volume, .brightness(displayID: "external"), .audioInput]
        // Change after creating the adjustment: settings take effect immediately.
        store.popupScrollWheelStepPercent = percent
        for target in targets {
            for lines in [1.0, 3.0, -1.0, -3.0] {
                let result = adjustment.levelDelta(
                    deltaY: lines, isPrecise: false, isDirectionInverted: false,
                    timestamp: 1, target: target, settings: store
                )
                let value = try #require(result)
                #expect(abs(value - (lines > 0 ? percent / 100 : -percent / 100)) < 0.000_001)
            }
            let result = adjustment.levelDelta(
                deltaY: 2.5, isPrecise: true, isDirectionInverted: false,
                timestamp: 1, target: target, settings: store
            )
            let precise = try #require(result)
            #expect(abs(precise - 0.005) < 0.000_001)
        }
    }

    @Test func differentDisplaysDoNotSharePartialWheelPackets() throws {
        let name = "PanelLevelScrollStepTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        var adjustment = PopupVolumeScrollAdjustment()
        for display in ["first", "second"] {
            let result = adjustment.levelDelta(
                deltaY: 0.5, isPrecise: false, isDirectionInverted: false,
                timestamp: 1, target: .brightness(displayID: display), settings: store
            )
            #expect(result == nil)
        }
    }
}
