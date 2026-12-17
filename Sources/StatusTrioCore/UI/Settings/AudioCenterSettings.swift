import AppKit
import SwiftUI

struct AudioCenterSettings: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var statusStore: SystemStatusStore
    @EnvironmentObject private var localization: Localization

    private struct Row: Identifiable {
        let id: String
        let name: String
        let device: AudioOutputDevice?
    }

    private var rows: [Row] {
        let volume = statusStore.liveVolume
        var seen = Set<String>()
        var rows: [Row] = []
        for device in volume.outputDevices + [volume.currentDevice].compactMap({ $0 }) {
            let key = AudioCenterIcons.key(device)
            guard seen.insert(key).inserted else { continue }
            rows.append(Row(id: key, name: device.name ?? localization.string(.audioCenterTitle), device: device))
        }
        for key in store.audioCenterIcons.devices.keys.sorted() where !seen.contains(key) {
            if let entry = store.audioCenterIcons.devices[key] {
                rows.append(Row(id: key, name: entry.name, device: nil))
            }
        }
        return rows
    }

    private func binding(for row: Row) -> Binding<AudioCenterStyle> {
        Binding {
            store.audioCenterIcons.devices[row.id]?.style
                ?? row.device.map { store.audioCenterIcons.style(for: $0) } ?? .init()
        } set: { style in
            store.audioCenterIcons.devices[row.id] = .init(name: row.name, style: style)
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
                AudioCenterRow(name: row.name,
                               subtitle: row.device == nil ? localization.string(.audioCenterOffline)
                                   : current ? localization.string(.audioCenterActive) : nil,
                               device: row.device, style: binding(for: row),
                               actionTitle: localization.string(saved ? .audioCenterForget : .audioCenterAdd),
                               actionIcon: saved ? "arrow.counterclockwise" : "plus") {
                    if saved {
                        store.audioCenterIcons.devices.removeValue(forKey: row.id)
                    } else if let device = row.device {
                        let style = store.audioCenterIcons.style(for: device)
                        store.audioCenterIcons.devices[row.id] = .init(name: row.name, style: style)
                    }
                }
            }
            SettingsDivider()
            AudioCenterRow(name: localization.string(.audioCenterOther), subtitle: nil, device: nil,
                           style: $store.audioCenterIcons.other,
                           actionTitle: localization.string(.audioCenterReset), actionIcon: "arrow.counterclockwise") {
                store.audioCenterIcons.other = .init()
            }
        }
    }
}

private struct AudioCenterRow: View {
    let name: String
    let subtitle: String?
    let device: AudioOutputDevice?
    @Binding var style: AudioCenterStyle
    let actionTitle: String
    let actionIcon: String
    let action: () -> Void
    @EnvironmentObject private var localization: Localization
    @State private var hex = ""
    @FocusState private var editing: Bool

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

    var body: some View {
        SettingsRow(title: name, subtitle: subtitle, leading: {
            if style.glyph == .earClip {
                Canvas { context, size in
                    let color = NSColor(tint).cgColor
                    context.withCGContext { cg in
                        StatusIconRenderer.drawEarClip(in: cg, center: CGPoint(x: size.width / 2, y: size.height / 2),
                                                       height: 18, tint: color)
                    }
                }
            } else {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(tint)
            }
        }) {
            HStack(spacing: 6) {
                Picker(localization.string(.audioCenterGlyph), selection: $style.glyph) {
                    ForEach(AudioCenterGlyph.allCases, id: \.self) { glyph in
                        Label(localization.string(glyph.title), systemImage: glyph.symbol).tag(glyph)
                    }
                }.labelsHidden().frame(width: 116)
                Menu {
                    Button(localization.string(.audioCenterFollow)) { style.rgb = nil }
                    Divider()
                    ForEach([0x0A84FF, 0xFF9F0A, 0x30D158, 0xBF5AF2, 0xFF453A] as [UInt32], id: \.self) { rgb in
                        Button(String(format: "#%06X", rgb)) { style.rgb = rgb }
                    }
                } label: {
                    Image(systemName: "circle.lefthalf.filled")
                }.fixedSize().help(localization.string(.audioCenterFollow))
                ColorPicker(localization.string(.audioCenterColor), selection: color, supportsOpacity: false)
                    .labelsHidden()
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
