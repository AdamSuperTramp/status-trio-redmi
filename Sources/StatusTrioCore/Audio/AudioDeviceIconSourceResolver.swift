import Foundation

/// One device-glyph rule for the output list, input list and Bluetooth audio
/// rows. Direction selects the tint and the surrounding control, never the
/// device's silhouette.
enum AudioDeviceIconSourceResolver {
    static func source(
        for device: AudioOutputDevice,
        audioCenterIcons: AudioCenterIcons = .init()
    ) -> IconSymbolSource {
        if let glyph = audioCenterIcons.customGlyph(for: device) {
            return glyph.source
        }
        return resolvedSource(
            name: device.name,
            base: AudioOutputDeviceIcon.source(for: device),
            fallbackSymbol: AudioOutputDeviceIcon.symbolName(for: device)
        )
    }

    static func source(
        for device: AudioInputDevice,
        audioCenterIcons: AudioCenterIcons = .init()
    ) -> IconSymbolSource {
        if let glyph = audioCenterIcons.customGlyph(for: device) {
            return glyph.source
        }
        return resolvedSource(
            name: device.name,
            base: AudioOutputDeviceIcon.source(for: device),
            fallbackSymbol: AudioOutputDeviceIcon.symbolName(for: device)
        )
    }

    static func source(
        for device: BluetoothDevice,
        audioCenterIcons: AudioCenterIcons = .init()
    ) -> IconSymbolSource {
        if let glyph = audioCenterIcons.customGlyph(for: device) {
            return glyph.source
        }
        if case .audio = device.kind,
           let artwork = AudioCenterGlyph.automaticArtwork(for: device.name) {
            return artwork.source
        }
        return .symbol(
            name: BluetoothDeviceRowIcon.symbolName(for: device),
            variableValue: nil,
            fallback: nil
        )
    }

    private static func resolvedSource(
        name: String?,
        base: AudioOutputDeviceIconSource,
        fallbackSymbol: String
    ) -> IconSymbolSource {
        if let artwork = AudioCenterGlyph.automaticArtwork(for: name ?? "") {
            return artwork.source
        }
        switch base {
        case let .image(url):
            return .image(url: url, fallbackSymbol: fallbackSymbol)
        case let .symbol(name):
            return .symbol(name: name, variableValue: nil, fallback: nil)
        }
    }
}
