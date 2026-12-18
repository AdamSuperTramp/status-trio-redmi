import CoreGraphics
import Combine
import XCTest
@testable import StatusTrioCore

@MainActor
final class AudioCenterIconTests: XCTestCase {
    private let monitor = AudioOutputDevice(id: 1, name: "Mi Monitor", uid: "test-screen",
                                            isCurrent: true, volume: nil, transport: .displayPort)
    private let clip = AudioOutputDevice(id: 2, name: "HUAWEI FreeClip 2", uid: "test-clip",
                                         isCurrent: false, volume: nil, transport: .bluetooth)

    func testSavedKeyResolvesDeviceUIDOnlyForStableKeys() {
        XCTAssertEqual(AudioCenterIcons.deviceUID(forKey: AudioCenterIcons.key(monitor)), "test-screen")
        XCTAssertEqual(AudioCenterIcons.deviceUID(forKey: "jack:test-jack"), "test-jack")
        XCTAssertNil(AudioCenterIcons.deviceUID(forKey: "output:name:Studio Speaker"))
        XCTAssertNil(AudioCenterIcons.deviceUID(forKey: "unrelated"))
    }

    func testLegacyStyleInheritsAndResetOnlyClearsSize() throws {
        let legacy = Data(#"{"glyph":"automatic","rgb":123}"#.utf8)
        var style = try JSONDecoder().decode(AudioCenterStyle.self, from: legacy)
        func preview(_ global: Double) throws -> IconSymbolState {
            let center = style.audioCenterState(device: nil, name: "JBL Flip 6", globalScale: global)
            guard case let .symbol(symbol) = center else { throw CocoaError(.coderInvalidValue) }
            XCTAssertEqual(symbol.source, .primitive(.flip6))
            return symbol
        }
        XCTAssertNil(style.scale)
        XCTAssertEqual(try preview(1.35).scale, 1.35)
        style.scale = 0.8
        XCTAssertEqual(try preview(2.2).scale, 0.8)
        XCTAssertEqual(try preview(1.35).scale, 0.8)
        style.scale = 3.0
        XCTAssertEqual(try preview(1.35).scale, 2.8)
        style.scale = nil
        XCTAssertEqual(try preview(2.2).scale, 2.2)
        XCTAssertEqual(try preview(2.8).scale, 2.8)
        XCTAssertEqual(style, AudioCenterStyle(glyph: .automatic, rgb: 123))
    }

    func testColorFavoritesSurviveDeviceResetAndStayLocal() {
        let suite = "AudioFavorites.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else { return XCTFail() }
        addTeardownBlock { TestUserDefaults.removeSuite(named: suite) }
        let store = SettingsStore(defaults: defaults)
        XCTAssertTrue(store.audioColorFavorites.isEmpty)
        store.audioCenterIcons.other.rgb = 0x123456
        XCTAssertTrue(store.audioColorFavorites.isEmpty)
        store.toggleAudioColorFavorite(0x123456)
        store.toggleAudioColorFavorite(0x000000)
        store.audioCenterIcons = .init()
        let restored = SettingsStore(defaults: defaults)
        XCTAssertEqual(restored.audioColorFavorites, [0x123456, 0])
        XCTAssertNil(SettingsPreferenceCatalog.snapshot(restored)["local.audioColorFavorites.v1"])
        restored.audioCenterIcons.other.rgb = 0x123456
        restored.toggleAudioColorFavorite(0x123456)
        XCTAssertEqual(restored.audioCenterIcons.other.rgb, 0x123456)
        XCTAssertEqual(SettingsStore(defaults: defaults).audioColorFavorites, [0])
        restored.toggleAudioColorFavorite(0)
        XCTAssertNil(defaults.object(forKey: "local.audioColorFavorites.v1"))
    }

    func testEarClipUsesBothDiagonalBuds() throws {
        XCTAssertNotNil(FreeClipArtwork.mask)
        let context = try XCTUnwrap(CGContext(data: nil, width: 36, height: 36, bitsPerComponent: 8,
                                              bytesPerRow: 36, space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.translateBy(x: 0, y: 36)
        context.scaleBy(x: 1, y: -1)
        StatusIconRenderer.drawEarClip(in: context, center: CGPoint(x: 18, y: 18), height: 36, tint: .white)
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertGreaterThan(pixels[6 * 36 + 27], 200)
        XCTAssertGreaterThan(pixels[20 * 36 + 6], 200)
        XCTAssertLessThan(pixels[6 * 36 + 6], 20)
        XCTAssertLessThan(pixels[29 * 36 + 27], 20)
    }

    func testFlip6RecognitionAndManualSelection() throws {
        let flip = AudioOutputDevice(id: 3, name: "JBL Flip 6", uid: "test-flip",
                                     isCurrent: true, volume: nil, transport: .bluetooth)
        let volume = VolumeStatus(scalar: nil, isMuted: false, deviceName: flip.name, currentDevice: flip)
        var icons = AudioCenterIcons()
        XCTAssertEqual(icons.style(for: flip).glyph, .flip6)
        XCTAssertEqual(AudioCenterGlyph.automaticArtwork(for: "jbl flip-6"), .flip6)
        XCTAssertNil(AudioCenterGlyph.automaticArtwork(for: "JBL Flip 60"))
        XCTAssertNil(AudioCenterGlyph.automaticArtwork(for: "JBL Tune 6"))
        for glyph in [AudioCenterGlyph.flip6, .earClip] {
            XCTAssertTrue(try XCTUnwrap(glyph.artwork).isTemplate)
        }
        let key = AudioCenterIcons.key(flip)
        icons.devices[key] = .init(name: "JBL Flip 6", style: .init(glyph: .automatic, rgb: 0x123456))
        guard case let .symbol(auto) = icons.state(for: volume, scale: 1) else { return XCTFail() }
        XCTAssertEqual(auto.source, .primitive(.flip6))
        icons.devices[key]?.style.glyph = .headphones
        guard case let .symbol(manual) = icons.state(for: volume, scale: 1) else { return XCTFail() }
        XCTAssertEqual(manual.source, AudioCenterGlyph.headphones.source)
        XCTAssertEqual(manual.color, auto.color)
    }

    func testMutedOutputUsesItsOwnCentreInsteadOfTheDeviceGlyph() {
        let icons = AudioCenterIcons()
        let volume = VolumeStatus(scalar: nil, isMuted: true, deviceName: monitor.name,
                                  currentDevice: monitor, outputDevices: [clip, monitor])
        let orange = AudioCenterStyle(glyph: .display, rgb: 0xFF9F0A)
        XCTAssertEqual(icons.style(for: monitor), orange)
        guard case let .symbol(symbol) = icons.state(for: volume, scale: 1.4) else { return XCTFail() }
        XCTAssertEqual(symbol.color, .primary)
        XCTAssertEqual(symbol.scale, 1.4)
        XCTAssertEqual(symbol.source, AudioCenterGlyph.mute.source)
        XCTAssertEqual(icons.style(for: clip), .init(glyph: .earClip, rgb: 0x0A84FF))
    }

    func testMutedCentreUsesItsOwnGlyphColorAndSize() {
        var icons = AudioCenterIcons()
        icons.mute = AudioCenterStyle(glyph: .headphones, rgb: 0x123456, scale: 2.2)
        let volume = VolumeStatus(scalar: 0.4, isMuted: true, deviceName: monitor.name,
                                  currentDevice: monitor, outputDevices: [monitor])
        guard case let .symbol(symbol) = icons.state(for: volume, scale: 0.8) else { return XCTFail() }
        XCTAssertEqual(symbol.source, AudioCenterGlyph.headphones.source)
        XCTAssertEqual(symbol.color, IconColorRole.custom(IconRGBA(
            red: 0x12 / 255.0, green: 0x34 / 255.0, blue: 0x56 / 255.0, alpha: 1
        )))
        XCTAssertEqual(symbol.scale, 2.2)

        let unmuted = VolumeStatus(scalar: 0.4, isMuted: false, deviceName: monitor.name,
                                   currentDevice: monitor, outputDevices: [monitor])
        guard case let .symbol(restored) = icons.state(for: unmuted, scale: 0.8) else { return XCTFail() }
        XCTAssertEqual(restored.source, .symbol(name: "display", variableValue: nil,
                                                fallback: "speaker.wave.2.fill"))
    }

    func testMuteStyleDefaultsWhenDecodingValuesSavedBeforeItExisted() throws {
        let legacy = Data(#"{"devices":{},"other":{"glyph":"automatic"}}"#.utf8)
        var decoded = try JSONDecoder().decode(AudioCenterIcons.self, from: legacy)
        XCTAssertEqual(decoded.mute, AudioCenterStyle(glyph: .mute))
        XCTAssertEqual(decoded.mute.glyph, .mute)

        // The new field is persisted with the rest of the local audio-centre
        // styles, while an untouched default still equals the reset value.
        decoded.mute.scale = 1.8
        let roundTrip = try JSONDecoder().decode(
            AudioCenterIcons.self, from: JSONEncoder().encode(decoded)
        )
        XCTAssertEqual(roundTrip.mute.scale, 1.8)
        XCTAssertNotEqual(decoded, AudioCenterIcons())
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
        let custom = AudioCenterStyle(glyph: .earClip, rgb: 0x123456, scale: 2.8)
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
        XCTAssertEqual(symbol.scale, 2.8)
        XCTAssertEqual(symbol.normalizedSizePercentage, 2.8)
    }
}
