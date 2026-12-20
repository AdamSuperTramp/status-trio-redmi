import AppKit
import SwiftUI

struct AudioCenterSettings: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var statusStore: SystemStatusStore
    @EnvironmentObject private var localization: Localization

    private struct Row: Identifiable {
        let id: String
        let name: String
        /// System name kept in the saved icon entry as an offline fallback.
        let storedName: String
        let device: AudioOutputDevice?
    }

    private var rows: [Row] {
        let volume = statusStore.liveVolume
        var seen = Set<String>()
        var rows: [Row] = []
        for device in volume.outputDevices + [volume.currentDevice].compactMap({ $0 }) {
            let key = AudioCenterIcons.key(device)
            guard seen.insert(key).inserted else { continue }
            let unknownName = localization.string(.audioCenterTitle)
            rows.append(Row(
                id: key,
                name: store.outputDeviceDisplayName(for: device, unknownName: unknownName),
                storedName: device.name ?? unknownName,
                device: device
            ))
        }
        for key in store.audioCenterIcons.devices.keys.sorted() where !seen.contains(key) {
            if let entry = store.audioCenterIcons.devices[key] {
                rows.append(Row(
                    id: key,
                    name: store.outputDeviceAlias(for: AudioCenterIcons.deviceUID(forKey: key)) ?? entry.name,
                    storedName: entry.name,
                    device: nil
                ))
            }
        }
        return rows
    }

    private func binding(for row: Row) -> Binding<AudioCenterStyle> {
        Binding {
            store.audioCenterIcons.devices[row.id]?.style
                ?? row.device.map { store.audioCenterIcons.style(for: $0) } ?? .init()
        } set: { style in
            store.audioCenterIcons.devices[row.id] = .init(name: row.storedName, style: style)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow("speaker.wave.2", tint: .blue, title: localization.string(.audioCenterTitle),
                        subtitle: localization.string(.audioCenterHint)) {
                Button(localization.string(.audioCenterReset)) { store.audioCenterIcons = .init() }
                    .controlSize(.small)
            }
            ForEach(rows) { row in
                SettingsDivider()
                let current = statusStore.liveVolume.currentDevice.map { AudioCenterIcons.key($0) == row.id }
                    ?? (row.device?.isCurrent == true)
                let saved = store.audioCenterIcons.devices[row.id] != nil
                AudioCenterRow(store: store, name: row.name,
                               subtitle: row.device == nil ? localization.string(.audioCenterOffline)
                                   : current ? localization.string(.audioCenterActive) : nil,
                               device: row.device, style: binding(for: row),
                               actionTitle: localization.string(saved ? .audioCenterForget : .audioCenterAdd),
                               actionIcon: saved ? "arrow.counterclockwise" : "plus") {
                    if saved {
                        store.audioCenterIcons.devices.removeValue(forKey: row.id)
                    } else if let device = row.device {
                        let style = store.audioCenterIcons.style(for: device)
                        store.audioCenterIcons.devices[row.id] = .init(name: row.storedName, style: style)
                    }
                }
            }
            SettingsDivider()
            AudioCenterRow(
                store: store,
                name: localization.string(.audioCenterMuteTitle),
                subtitle: nil,
                device: nil,
                style: Binding(
                    get: { store.audioCenterIcons.mute },
                    set: { store.audioCenterIcons.mute = $0 }
                ),
                actionTitle: localization.string(.audioCenterReset),
                actionIcon: "arrow.counterclockwise",
                previewsMutedStyle: true
            ) {
                store.audioCenterIcons.mute = AudioCenterStyle(glyph: .mute)
            }
            SettingsDivider()
            AudioCenterRow(store: store, name: localization.string(.audioCenterOther), subtitle: nil, device: nil,
                           style: $store.audioCenterIcons.other,
                           actionTitle: localization.string(.audioCenterReset), actionIcon: "arrow.counterclockwise") {
                store.audioCenterIcons.other = .init()
            }
        }
    }
}

struct AudioSizePreviewKey: PreferenceKey {
    static let defaultValue: CenterState? = nil

    static func reduce(value: inout CenterState?, nextValue: () -> CenterState?) {
        value = nextValue() ?? value
    }
}

private struct AudioCenterRow: View {
    let store: SettingsStore
    let name: String
    let subtitle: String?
    let device: AudioOutputDevice?
    @Binding var style: AudioCenterStyle
    let actionTitle: String
    let actionIcon: String
    /// The mute row previews the muted centre instead of a device glyph.
    var previewsMutedStyle = false
    let action: () -> Void
    @EnvironmentObject private var localization: Localization
    @State private var hex = ""
    @FocusState private var editing: Bool
    @State private var editingSize = false

    private var sizeButton: some View {
        let inherited = style.scale == nil
        let size = Binding<Double>(
            get: { style.scale ?? store.wifiSymbolScale },
            set: { style.scale = $0 }
        )
        let percent = CenterSizeSlider.label(size.wrappedValue)
        let label = inherited ? localization.string(.audioCenterDefaultSize) + " " + percent : percent
        return Button {
            editingSize = true
        } label: {
            Text(label)
                .monospacedDigit()
                .foregroundStyle(inherited ? Color.secondary : Color.accentColor)
                .frame(minWidth: 38)
                .fixedSize()
        }
        .help(localization.string(.settingsMiddleIconSize))
        .accessibilityLabel(localization.string(.settingsMiddleIconSize))
        .accessibilityValue(label)
        .popover(isPresented: $editingSize) {
            VStack(alignment: .leading, spacing: 10) {
                Text(name).font(PanelText.name.font()).lineLimit(1).truncationMode(.middle)
                CenterSizeSlider(value: size)
                Button(localization.string(.audioCenterFollowSize)) { style.scale = nil }
                    .disabled(inherited)
            }
            .frame(width: 190)
            .padding(SettingsMetrics.rowPaddingH)
        }
        .preference(key: AudioSizePreviewKey.self, value: editingSize ? previewState : nil)
    }

    private var previewState: CenterState {
        if previewsMutedStyle {
            return AudioCenterIcons.mutedState(style: style, globalScale: store.wifiSymbolScale)
        }
        return style.audioCenterState(device: device, name: name, globalScale: store.wifiSymbolScale)
    }

    private var tint: Color {
        guard case let .custom(c) = style.color else { return .primary }
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue)
    }

    private var color: Binding<Color> {
        Binding {
            style.rgb == nil ? Color.accentColor : tint
        } set: { value in
            guard let c = NSColor(value).usingColorSpace(.sRGB) else { return }
            func byte(_ x: CGFloat) -> UInt32 { UInt32((min(1, max(0, x)) * 255).rounded()) }
            style.rgb = (byte(c.redComponent) << 16) | (byte(c.greenComponent) << 8) | byte(c.blueComponent)
        }
    }

    private var symbol: String {
        if style.glyph == .automatic, let device { return AudioOutputDeviceIcon.symbolName(for: device) }
        return style.glyph.symbol
    }

    private var formatted: String { style.rgb.map { String(format: "#%06X", $0) } ?? "" }

    private func commitHex() {
        guard hex != formatted else { return }
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        if digits.isEmpty { style.rgb = nil }
        else if digits.count == 6, digits.allSatisfy(\.isHexDigit), let rgb = UInt32(digits, radix: 16) {
            style.rgb = rgb
        }
        hex = formatted
    }

    @State private var showingColors = false

    private func colorChoice(_ rgb: UInt32?) -> some View {
        Button {
            style.rgb = rgb
            showingColors = false
        } label: {
            HStack {
                Image(systemName: "checkmark").opacity(style.rgb == rgb ? 1 : 0)
                if let rgb {
                    Circle()
                        .fill(Color(.sRGB, red: Double(rgb >> 16) / 255,
                                    green: Double((rgb >> 8) & 255) / 255,
                                    blue: Double(rgb & 255) / 255))
                        .overlay(Circle().strokeBorder(Color.secondary.opacity(0.5)))
                        .frame(width: 14, height: 14)
                    Text(verbatim: String(format: "#%06X", rgb)).monospacedDigit()
                } else {
                    Label(localization.string(.audioCenterFollow), systemImage: "circle.lefthalf.filled")
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelRowStyle(compact: true))
        .accessibilityValue(style.rgb == rgb ? localization.string(.settingsAudioInUse) : "")
    }

    private var colorMenu: some View {
        Button { showingColors.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: "circle.lefthalf.filled")
                Image(systemName: "chevron.down").font(.caption2)
            }
        }
        .fixedSize()
        .accessibilityLabel(localization.string(.audioCenterColorMenu))
        .help(localization.string(.audioCenterColorMenu))
        .popover(isPresented: $showingColors) {
            VStack(alignment: .leading, spacing: SettingsMetrics.rowPaddingV) {
                colorChoice(nil)
                if let rgb = style.rgb {
                    let saved = store.audioColorFavorites.contains(rgb)
                    Button { store.toggleAudioColorFavorite(rgb) } label: {
                        Label(localization.string(saved ? .audioCenterUnsaveColor : .audioCenterSaveColor),
                              systemImage: saved ? "star.fill" : "star")
                    }.buttonStyle(PanelRowStyle(compact: true))
                }
                if !store.audioColorFavorites.isEmpty {
                    Divider()
                    ViewThatFits(in: .vertical) {
                        favoritesList
                        ScrollView { favoritesList }
                    }.frame(maxHeight: RuntimeUIOverrides.shared.metric("panel.paletteHeight", fallback: 240))
                }
            }
            .padding(SettingsMetrics.rowPaddingH)
            .frame(width: RuntimeUIOverrides.shared.metric("panel.paletteWidth", fallback: 172))
        }
    }

    private var favoritesList: some View {
        VStack(spacing: SettingsMetrics.rowPaddingV) {
            ForEach(store.audioColorFavorites, id: \.self) { rgb in colorChoice(rgb) }
        }.fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        SettingsRow(title: name, subtitle: subtitle, leading: {
            let glyph = style.glyph == .automatic ? AudioCenterGlyph.automaticArtwork(for: name) : style.glyph
            if let image = glyph?.artwork {
                Image(nsImage: image).resizable().frame(width: 18, height: 18).foregroundStyle(tint)
            } else {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(tint)
            }
        }) {
            HStack(spacing: 6) {
                Picker(localization.string(.audioCenterGlyph), selection: $style.glyph) {
                    ForEach(AudioCenterGlyph.allCases, id: \.self) { glyph in
                        Label {
                            Text(localization.string(glyph.title))
                        } icon: {
                            if let image = glyph.artwork {
                                Image(nsImage: image)
                            } else {
                                Image(systemName: glyph.symbol)
                            }
                        }.tag(glyph)
                    }
                }.labelsHidden().frame(width: 116)
                sizeButton
                colorMenu
                ColorPicker(localization.string(.audioCenterColor), selection: color, supportsOpacity: false)
                    .labelsHidden()
                    .overlay {
                        if style.rgb == nil {
                            HStack(spacing: 0) { Color.black; Color.white }
                                .clipShape(Capsule())
                                .overlay(Capsule().strokeBorder(.gray, lineWidth: 1))
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                TextField(localization.string(.audioCenterFollow), text: $hex)
                    .font(.system(size: 11, design: .monospaced)).frame(width: 76)
                    .focused($editing).onSubmit { commitHex() }
                    .onAppear { hex = formatted }
                    .onChange(of: formatted) { hex = $0 }
                    .onChange(of: editing) { if !$0 { commitHex() } }
                    .accessibilityLabel("HEX")
                Button(action: action) { Image(systemName: actionIcon).frame(width: 14) }
                    .help(actionTitle).accessibilityLabel(actionTitle)
            }.controlSize(.small)
        }
    }
}
