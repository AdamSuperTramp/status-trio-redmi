import Combine
import XCTest
@testable import StatusTrioCore

@MainActor
final class AudioCenterIconTests: XCTestCase {
    private let monitor = AudioOutputDevice(id: 1, name: "Mi Monitor", uid: "test-screen",
                                            isCurrent: true, volume: nil, transport: .displayPort)
    private let clip = AudioOutputDevice(id: 2, name: "HUAWEI FreeClip 2", uid: "test-clip",
                                         isCurrent: false, volume: nil, transport: .bluetooth)

    func testOnlyDefaultOutputControlsCenterEvenWhenMuted() {
        let icons = AudioCenterIcons()
        let volume = VolumeStatus(scalar: nil, isMuted: true, deviceName: monitor.name,
                                  currentDevice: monitor, outputDevices: [clip, monitor])
        let orange = AudioCenterStyle(glyph: .display, rgb: 0xFF9F0A)
        XCTAssertEqual(icons.style(for: monitor), orange)
        guard case let .symbol(symbol) = icons.state(for: volume, scale: 1.4) else { return XCTFail() }
        XCTAssertEqual(symbol.color, orange.color)
        XCTAssertEqual(symbol.scale, 1.4)
        XCTAssertEqual(symbol.source, .symbol(name: "display", variableValue: nil, fallback: "speaker.wave.2.fill"))
        XCTAssertEqual(icons.style(for: clip), .init(glyph: .earClip, rgb: 0x0A84FF))
    }

    func testDeviceOverrideSurvivesReconnectAndStaysLocal() throws {
        let suite = "AudioCenter.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { TestUserDefaults.removeSuite(named: suite) }
        let store = SettingsStore(defaults: defaults)
        store.connectionCenterSource = .audioOutput
        var latest: IconPresentationSettings?
        let subscription = store.iconPresentationPublisher.sink { latest = $0 }
        defer { subscription.cancel() }
        let custom = AudioCenterStyle(glyph: .earClip, rgb: 0x123456)
        store.audioCenterIcons.devices[AudioCenterIcons.key(clip)] = .init(name: "Test", style: custom)
        XCTAssertEqual(latest?.runtimeOptions?.audioCenterIcons.style(for: clip), custom)
        let restored = SettingsStore(defaults: defaults)
        XCTAssertEqual(restored.connectionCenterSource, .audioOutput)
        let snapshot = SettingsPreferenceCatalog.snapshot(restored)
        XCTAssertEqual(snapshot["connectionCenterSource"], .string("audioOutput"))
        XCTAssertNil(snapshot["local.audioCenterIcons.v1"])

        let current = AudioOutputDevice(id: 3, name: "Renamed", uid: clip.uid, isCurrent: true,
                                        volume: nil, transport: .bluetooth)
        let sample = StatusSnapshot.placeholder
        let status = StatusSnapshot(battery: sample.battery, wifi: WiFiStatus(state: .connected, rssi: -55), connection: .wifi,
                                    volume: VolumeStatus(scalar: nil, isMuted: false, deviceName: current.name,
                                                         currentDevice: current))
        let result = IconCompositionResolver.resolve(
            inputs: IconResolutionInputs(
                system: IconPresentationResourceResolver.inputs(snapshot: status,
                                                               runtimeOptions: restored.iconRuntimePresentationOptions),
                sources: IconPresentationResourceResolver.sourceSnapshot(snapshot: status)),
            configuration: restored.derivedIconConfigurationFromSettings())
        guard case let .symbol(symbol)? = result.scene.center else { return XCTFail() }
        XCTAssertEqual(symbol.source, .primitive(.earClip))
        XCTAssertEqual(symbol.color, custom.color)
    }
}
