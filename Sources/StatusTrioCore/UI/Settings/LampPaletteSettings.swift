import SwiftUI

extension LampPalette {
    static func swatch(_ id: Int) -> Color {
        // Nominal firmware RGB at full output, not a colorimetric calibration.
        let rgb = [0x11E3FF, 0xFF6E00, 0x28FA50, 0xB4E600, 0xBE320F,
                   0x0000FF, 0x4664FF, 0x00F0F0, 0x00FF00, 0xBAFF00, 0xFDC800,
                   0xFF6C00, 0xFF0000, 0xFF00FF, 0x6400B4, 0x6B2BB4, 0x6101FB][id]
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}

struct LampColorGrid: View {
    let palette: LampPalette
    let chinese: Bool
    var selected: Int?
    var choose: ((Int) -> Void)?

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2),
                                 count: palette.columns), spacing: 4) {
            ForEach(palette.colors, id: \.self) { id in
                let name = palette.name(id, chinese: chinese)
                let dot = Circle().fill(LampPalette.swatch(id))
                    .overlay(Circle().stroke(.primary.opacity(0.18)))
                    .frame(width: palette.columns > 8 ? 15 : 18, height: palette.columns > 8 ? 15 : 18)
                    .overlay {
                        if selected == id { Circle().stroke(Color.accentColor, lineWidth: 2).padding(-2) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 25)
                    .contentShape(Rectangle())
                if let choose {
                    Button { choose(id) } label: { dot }
                        .buttonStyle(PanelRowStyle(compact: true))
                        .accessibilityLabel(name).help(name)
                        .accessibilityAddTraits(selected == id ? .isSelected : [])
                } else {
                    dot.accessibilityLabel(name).help(name)
                }
            }
        }
    }
}

struct LampPaletteSettings: View {
    @EnvironmentObject private var localization: Localization
    @AppStorage(LampPalette.key) private var data = Data()
    @ObservedObject private var preview = LampPreview.shared
    @State private var editing: Int?
    @State private var draft = ""
    private var chinese: Bool { localization.resolvedLanguage == .simplifiedChinese }
    private var palette: LampPalette { LampPalette.decode(data) }

    private func update(_ change: (inout LampPalette) -> Void) {
        var next = palette
        change(&next)
        guard !next.enabled.isEmpty, !next.enabledModes.isEmpty,
              let encoded = try? JSONEncoder().encode(next) else { return }
        data = encoded
    }

    private func check(_ id: Int, modes: Bool) -> Binding<Bool> {
        Binding(get: { (modes ? palette.enabledModes : palette.enabled).contains(id) }, set: { on in
            update { p in
                if modes {
                    if on { p.enabledModes.insert(id) } else { p.enabledModes.remove(id) }
                } else {
                    if on { p.enabled.insert(id) } else { p.enabled.remove(id) }
                }
            }
        })
    }

    var body: some View {
        let p = palette
        SettingsGroup((chinese ? "灯光模式" : "Lamp modes") + " · \(p.enabledModes.count)/4",
                      titleHint: localization.string(.settingsReorderHint)) {
            SettingsToggleRow(symbol: "sun.max", tint: .orange,
                title: chinese ? "照明和纯色独立记忆亮度" : "Remember light and solid brightness separately",
                isOn: Binding(get: { palette.independent }, set: { value in update { $0.independent = value } }))
            ChoiceList(items: p.modeOrder, height: 150, move: { offsets, index in
                update { $0.modeOrder.move(fromOffsets: offsets, toOffset: index) }
            }) { id in
                ActionChoiceRow(title: LampPalette.modeNames(chinese: chinese)[id],
                                symbol: ["sun.max.fill", "display", "paintpalette.fill", "sparkles"][id],
                                tint: .orange, enabled: check(id, modes: true))
                    .disabled(p.enabledModes == Set([id]))
            }
        }
        if p.enabledModes.contains(2) {
            colorGroup(p)
        }
    }

    private func colorGroup(_ p: LampPalette) -> some View {
        SettingsGroup((chinese ? "纯色管理 · 已选择 " : "Solid colors · Selected ") + "\(p.enabled.count)/17",
                      titleHint: localization.string(.settingsReorderHint),
                      footnote: chinese ? "双击名称可修改。点击预览会点亮实灯，3 秒后恢复。"
                                        : "Double-click a name to edit. Preview lights the lamp for 3 seconds.") {
            SettingsRow("square.grid.3x3.fill", tint: .orange, title: chinese ? "每行颜色数量" : "Colors per row") {
                Picker("", selection: Binding(get: { palette.columns }, set: { value in update { $0.columns = value } })) {
                    ForEach(4...10, id: \.self) { n in Text(String(n)).tag(n) }
                }.labelsHidden().settingsMenuPickerWidth()
            }
            SettingsRow("circle.grid.2x2.fill", tint: .orange, title: chinese ? "布局预览" : "Layout preview") {
                LampColorGrid(palette: p, chinese: chinese).frame(width: 230)
            }
            ChoiceList(items: p.order, height: 266, move: { offsets, index in
                update { $0.order.move(fromOffsets: offsets, toOffset: index) }
            }) { id in
                colorRow(id, p)
            }
            SettingsCustomRow {
                HStack {
                    Button(chinese ? "全选" : "Select all") { update { $0.enabled = Set(0...16) } }
                    Button(chinese ? "仅原厂五色" : "Original five") { update { $0.enabled = Set(0...4) } }
                    Spacer()
                    Button(chinese ? "恢复默认" : "Reset colors") { editing = nil; update { $0.resetColors() } }
                }
                if preview.failed {
                    Text(chinese ? "预览或恢复未确认，请刷新屏下灯。" : "Preview or restore unconfirmed. Refresh the lamp.")
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private func colorRow(_ id: Int, _ p: LampPalette) -> some View {
        let name = p.name(id, chinese: chinese)
        return HStack(spacing: 8) {
            Toggle("", isOn: check(id, modes: false)).labelsHidden().toggleStyle(.checkbox)
                .accessibilityLabel(name).disabled(p.enabled == Set([id]))
            Circle().fill(LampPalette.swatch(id)).frame(width: 15, height: 15)
            if editing == id {
                TextField(name, text: $draft).onSubmit { save(id) }.onExitCommand { editing = nil }
                Button(chinese ? "保存" : "Save") { save(id) }.buttonStyle(.borderless).panelLinkFeedback()
            } else {
                Text(name).lineLimit(1).panelLinkFeedback().onTapGesture(count: 2) { draft = name; editing = id }
                Spacer()
                Text(chinese ? "可调亮度" : "Dimmable")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button(preview.color == id ? "…" : (chinese ? "预览" : "Preview")) { preview.start(id) }
                .buttonStyle(.borderless).panelLinkFeedback().disabled(preview.color != nil)
            PanelActionGlyph(systemName: "line.3.horizontal", font: .caption, size: 18).foregroundStyle(.tertiary)
        }.padding(.vertical, 3)
    }

    private func save(_ id: Int) {
        let name = String(draft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        update { $0.aliases[id] = name.isEmpty ? nil : name }
        editing = nil
    }
}
