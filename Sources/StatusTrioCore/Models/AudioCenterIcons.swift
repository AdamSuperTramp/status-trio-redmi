import Foundation

enum AudioCenterGlyph: String, Codable, CaseIterable, Sendable {
    case automatic, laptop, display, speaker, headphones, earbuds, earClip

    var symbol: String {
        switch self {
        case .automatic: "arrow.clockwise"
        case .laptop: "laptopcomputer"
        case .display: "display"
        case .speaker: "speaker.wave.2.fill"
        case .headphones: "headphones"
        case .earbuds: "airpods"
        case .earClip: "ear"
        }
    }

    var title: LocalizationKey {
        switch self {
        case .automatic: .audioCenterAuto
        case .laptop: .audioCenterLaptop
        case .display: .audioCenterDisplay
        case .speaker: .audioCenterSpeaker
        case .headphones: .audioCenterHeadphones
        case .earbuds: .audioCenterEarbuds
        case .earClip: .audioCenterClip
        }
    }
}

struct AudioCenterStyle: Codable, Hashable, Sendable {
    var glyph: AudioCenterGlyph = .automatic
    // nil follows the foreground of the menu bar, including light backgrounds.
    var rgb: UInt32?

    var color: IconColorRole {
        guard let rgb else { return .primary }
        return .custom(IconRGBA(red: Double((rgb >> 16) & 255) / 255,
                                green: Double((rgb >> 8) & 255) / 255,
                                blue: Double(rgb & 255) / 255, alpha: 1))
    }
}

/// Machine-local. Never include device names or UIDs in portable preferences.
struct AudioCenterIcons: Codable, Hashable, Sendable {
    struct Entry: Codable, Hashable, Sendable {
        var name: String
        var style: AudioCenterStyle
    }

    var devices: [String: Entry] = [:]
    var other = AudioCenterStyle()

    static func key(_ device: AudioOutputDevice) -> String {
        let jack = device.transport == .builtIn && device.dataSource == .headphones
        let prefix = jack ? "jack:" : "output:"
        if let uid = device.uid, !uid.isEmpty { return prefix + uid }
        return prefix + "name:" + (device.name ?? "")
    }

    func style(for device: AudioOutputDevice) -> AudioCenterStyle {
        if let saved = devices[Self.key(device)] { return saved.style }
        let name = (device.name ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
        if name == "mimonitor" { return .init(glyph: .display, rgb: 0xFF9F0A) }
        if name.contains("freeclip2") { return .init(glyph: .earClip, rgb: 0x0A84FF) }
        if AudioOutputDeviceIcon.kind(for: device) == .builtInSpeaker { return .init() }
        return other
    }

    func state(for volume: VolumeStatus, scale: Double) -> CenterState {
        let device = volume.currentDevice ?? volume.outputDevices.first(where: \.isCurrent)
        let style = device.map { self.style(for: $0) } ?? AudioCenterStyle()
        let source: IconSymbolSource
        if style.glyph == .earClip {
            source = .primitive(.earClip)
        } else {
            let name = style.glyph == .automatic
                ? device.map { AudioOutputDeviceIcon.symbolName(for: $0) } ?? "speaker.slash"
                : style.glyph.symbol
            source = .symbol(name: name, variableValue: nil, fallback: "speaker.wave.2.fill")
        }
        return .symbol(IconSymbolState(source: source, color: style.color, scale: scale))
    }
}
