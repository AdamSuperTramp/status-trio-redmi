import Foundation

enum AudioCenterGlyph: String, Codable, CaseIterable, Sendable {
    case automatic, laptop, display, speaker, mute, flip6, headphones, earbuds, earClip, dedaoOwl

    static func automaticArtwork(for name: String) -> AudioCenterGlyph? {
        if BluetoothDevice.matchesFreeClip2(name) { return .earClip }
        if name.range(of: #"\bjbl[\s-]*flip[\s-]*6\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return .flip6
        }
        return nil
    }

    var source: IconSymbolSource {
        switch self {
        case .earClip: return .primitive(.earClip)
        case .dedaoOwl: return .primitive(.dedaoOwl)
        case .flip6: return .primitive(.flip6)
        default: return .symbol(name: symbol, variableValue: nil, fallback: "speaker.wave.2.fill")
        }
    }

    var symbol: String {
        switch self {
        case .automatic: "arrow.clockwise"
        case .laptop: "laptopcomputer"
        case .display: "display"
        case .speaker: "speaker.wave.2.fill"
        case .mute: "speaker.slash.fill"
        case .headphones: "headphones"
        case .earbuds: "airpods"
        case .earClip: "ear"
        case .dedaoOwl: "bird"
        case .flip6: "hifispeaker.fill"
        }
    }

    var title: LocalizationKey {
        switch self {
        case .automatic: .audioCenterAuto
        case .laptop: .audioCenterLaptop
        case .display: .audioCenterDisplay
        case .speaker: .audioCenterSpeaker
        case .mute: .audioCenterMute
        case .headphones: .audioCenterHeadphones
        case .earbuds: .audioCenterEarbuds
        case .earClip: .audioCenterClip
        case .dedaoOwl: .audioCenterDedaoOwl
        case .flip6: .audioCenterFlip
        }
    }
}

struct AudioCenterStyle: Codable, Hashable, Sendable {
    var glyph: AudioCenterGlyph = .automatic
    // nil follows the foreground of the menu bar, including light backgrounds.
    var rgb: UInt32?
    // Absent in existing entries. An explicit value is absolute, even if it
    // happens to match the current global size.
    var scale: Double?

    var color: IconColorRole {
        guard let rgb else { return .primary }
        return .custom(IconRGBA(red: Double((rgb >> 16) & 255) / 255,
                                green: Double((rgb >> 8) & 255) / 255,
                                blue: Double(rgb & 255) / 255, alpha: 1))
    }
}

/// Machine-local. Never include device names or UIDs in portable preferences.
struct AudioCenterIcons: Codable, Hashable, Sendable {
    static let storageKey = "local.audioCenterIcons.v1"

    struct Entry: Codable, Hashable, Sendable {
        var name: String
        var style: AudioCenterStyle
    }

    static func decode(from data: Data?) -> AudioCenterIcons {
        guard let data else { return .init() }
        return (try? JSONDecoder().decode(AudioCenterIcons.self, from: data)) ?? .init()
    }

    var devices: [String: Entry] = [:]
    var other = AudioCenterStyle()
    /// The centre shown while the output is muted. Missing from older saved
    /// values; the decoder falls back to the speaker-slash default.
    var mute = AudioCenterStyle(glyph: .mute)

    init(
        devices: [String: Entry] = [:],
        other: AudioCenterStyle = AudioCenterStyle(),
        mute: AudioCenterStyle = AudioCenterStyle(glyph: .mute)
    ) {
        self.devices = devices
        self.other = other
        self.mute = mute
    }

    private enum CodingKeys: String, CodingKey {
        case devices, other, mute
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        devices = try container.decodeIfPresent([String: Entry].self, forKey: .devices) ?? [:]
        other = try container.decodeIfPresent(AudioCenterStyle.self, forKey: .other)
            ?? AudioCenterStyle()
        mute = try container.decodeIfPresent(AudioCenterStyle.self, forKey: .mute)
            ?? AudioCenterStyle(glyph: .mute)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(devices, forKey: .devices)
        try container.encode(other, forKey: .other)
        try container.encode(mute, forKey: .mute)
    }

    static func key(_ device: AudioOutputDevice) -> String {
        let jack = device.transport == .builtIn && device.dataSource == .headphones
        let prefix = jack ? "jack:" : "output:"
        if let uid = device.uid, !uid.isEmpty { return prefix + uid }
        return prefix + "name:" + (device.name ?? "")
    }

    /// The UID embedded in a saved key. Name-keyed fallbacks have no stable UID
    /// and therefore cannot resolve a device alias.
    static func deviceUID(forKey key: String) -> String? {
        for prefix in ["jack:", "output:"] where key.hasPrefix(prefix) {
            let suffix = String(key.dropFirst(prefix.count))
            guard !suffix.isEmpty, !suffix.hasPrefix("name:") else { return nil }
            return suffix
        }
        return nil
    }

    func style(for device: AudioOutputDevice) -> AudioCenterStyle {
        if let saved = devices[Self.key(device)] { return saved.style }
        let name = (device.name ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
        if name == "mimonitor" { return .init(glyph: .display, rgb: 0xFF9F0A) }
        if let artwork = AudioCenterGlyph.automaticArtwork(for: device.name ?? "") {
            return .init(glyph: artwork, rgb: artwork == .earClip ? 0x0A84FF : nil)
        }
        if AudioOutputDeviceIcon.kind(for: device) == .builtInSpeaker { return .init() }
        return other
    }

    /// Returns the user-selected non-automatic glyph for an output device, if any.
    func customGlyph(for device: AudioOutputDevice) -> AudioCenterGlyph? {
        if let saved = devices[Self.key(device)] {
            return saved.style.glyph == .automatic ? nil : saved.style.glyph
        }
        return customGlyph(matchingName: device.name)
    }

    /// Returns the user-selected non-automatic glyph for an input device by matching
    /// its UID (including CoreAudio `:input` -> `:output` pairing) or device name.
    func customGlyph(for device: AudioInputDevice) -> AudioCenterGlyph? {
        if let uid = device.uid, !uid.isEmpty {
            var candidateUIDs = [uid]
            if let range = uid.range(of: ":input", options: [.backwards, .caseInsensitive]) {
                let outputUID = uid.replacingCharacters(in: range, with: ":output")
                candidateUIDs.append(outputUID)
            }
            for candidate in candidateUIDs {
                for prefix in ["output:", "jack:"] {
                    if let saved = devices[prefix + candidate] {
                        return saved.style.glyph == .automatic ? nil : saved.style.glyph
                    }
                }
            }
        }
        return customGlyph(matchingName: device.name)
    }

    /// Returns the user-selected non-automatic glyph for a Bluetooth audio device
    /// by matching its normalized MAC address against saved CoreAudio UIDs, or by name.
    func customGlyph(for device: BluetoothDevice) -> AudioCenterGlyph? {
        guard case .audio = device.kind else { return nil }
        let normalizedAddress = Self.normalizedIdentifier(device.id)
        if !normalizedAddress.isEmpty {
            for (key, entry) in devices where entry.style.glyph != .automatic {
                guard let uid = Self.deviceUID(forKey: key) else { continue }
                let normalizedUID = Self.normalizedIdentifier(uid)
                if normalizedUID == normalizedAddress
                    || normalizedUID.hasPrefix(normalizedAddress) {
                    return entry.style.glyph
                }
            }
        }
        return customGlyph(matchingName: device.name)
    }

    private func customGlyph(matchingName rawName: String?) -> AudioCenterGlyph? {
        guard let target = Self.normalizedName(rawName) else { return nil }
        for entry in devices.values where entry.style.glyph != .automatic {
            if Self.normalizedName(entry.name) == target {
                return entry.style.glyph
            }
        }
        return nil
    }

    private static func normalizedName(_ name: String?) -> String? {
        guard let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    private static func normalizedIdentifier(_ value: String) -> String {
        value.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    func state(for volume: VolumeStatus, scale: Double) -> CenterState {
        if volume.isMuted {
            return Self.mutedState(style: mute, globalScale: scale)
        }
        let device = volume.currentDevice ?? volume.outputDevices.first(where: \.isCurrent)
        let style = device.map { self.style(for: $0) } ?? AudioCenterStyle()
        return style.audioCenterState(device: device, name: device?.name ?? "", globalScale: scale)
    }

    /// A muted centre never borrows the device's auto artwork: "automatic"
    /// here means the default speaker-slash glyph.
    static func mutedState(style: AudioCenterStyle, globalScale: Double) -> CenterState {
        var resolved = style
        if resolved.glyph == .automatic {
            resolved.glyph = .mute
        }
        return resolved.audioCenterState(device: nil, name: "", globalScale: globalScale)
    }
}

extension AudioCenterStyle {
    func audioCenterState(device: AudioOutputDevice?, name: String, globalScale: Double) -> CenterState {
        let source: IconSymbolSource
        if glyph != .automatic {
            source = glyph.source
        } else if let artwork = AudioCenterGlyph.automaticArtwork(for: name) {
            source = artwork.source
        } else {
            let symbol = device.map { AudioOutputDeviceIcon.symbolName(for: $0) }
                ?? (name.isEmpty ? "speaker.slash" : "speaker.wave.2.fill")
            source = .symbol(name: symbol, variableValue: nil, fallback: "speaker.wave.2.fill")
        }
        let absolute = scale.map { IconCenterSizingPolicy.normalizedPercentage($0) }
        return .symbol(IconSymbolState(source: source, color: color, scale: absolute ?? globalScale,
                                       normalizedSizePercentage: absolute))
    }
}
