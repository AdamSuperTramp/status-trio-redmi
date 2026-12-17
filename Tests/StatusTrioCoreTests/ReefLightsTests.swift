import Foundation
import Testing
@testable import StatusTrioCore

struct ReefLightsTests {
    @Test func pairingAndStatus() {
        #expect(ReefStrip("") == nil)
        #expect(ReefStrip("1 2") == nil)
        #expect(ReefLamp.allCases.map(\.rawValue) == ["s1", "s2"])
        let sample = #"{"model":"iot.plug.pw6u1","properties":{"main":true,"s1":true,"s2":false}}"#
        #expect(ReefStrip.decode(Data(sample.utf8)) == [.purple: true, .white: false])
        for token in ["pw6u1", "s2", "main"] {
            #expect(ReefStrip.decode(Data(sample.replacingOccurrences(of: token, with: "wrong").utf8)) == nil)
        }
    }

    @Test func requiresMatchingConfirmation() {
        let data = Data(#"{"channel":"s1","on":true}"#.utf8)
        #expect(ReefStrip.confirmed(data, lamp: .purple, desired: true))
        #expect(!ReefStrip.confirmed(data, lamp: .white, desired: true))
        #expect(!ReefStrip.confirmed(data, lamp: .purple, desired: false))
    }

    @MainActor @Test func localPreferences() {
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let lights = ReefLights(defaults: defaults)
        lights.order.reverse()
        lights.hidden.insert(.purple)
        let restored = ReefLights(defaults: defaults)
        #expect(restored.visible == [.white])
        #expect(restored.order == [.white, .purple])
    }
}
