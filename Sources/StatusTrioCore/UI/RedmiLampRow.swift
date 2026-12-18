import Combine
import SwiftUI

struct RedmiLampRow: View {
    @Environment(\.statusPanelVisibility) private var panelVisibility
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: RedmiLampModel
    let targets: PopoverScrollTargets
    let tint: Color
    @EnvironmentObject private var localization: Localization
    private var chinese: Bool { localization.resolvedLanguage == .simplifiedChinese }
    private var lampName: String { localization.string(.lampName) }
    @AppStorage(LampPalette.key) private var data = Data()
    @ObservedObject private var preview = LampPreview.shared
    private var palette: LampPalette { LampPalette.decode(data) }
    private var modes: [String] { LampPalette.modeNames(chinese: chinese) }

    private func select(_ mode: Int) {
        let p = palette
        model.edit(independent: p.independent) { lamp in
            let next = mode == 4 || p.enabledModes.contains(mode) ? mode : (p.visibleModes.first ?? 0)
            lamp.select(next)
            if next == 2, !p.enabled.contains(lamp.color) { lamp.color = p.colors.first ?? 0 }
        }
    }

    var body: some View {
        VStack(spacing: 1) {
            HStack(spacing: PanelLayout.gap) {
                let on = model.state?.enabled == true
                Button {
                    if let state = model.state { select(state.enabled ? 4 : state.last) }
                } label: {
                    PanelActionGlyph(systemName: on ? "lightbulb.fill" : "lightbulb",
                                     font: .system(size: 15, weight: .medium))
                        .foregroundStyle(on ? tint : Color.secondary)
                        .frame(width: PanelSummaryActionMetrics.leadingGlyphSlot, height: 22)
                        .background {
                            Circle()
                                .fill(on ? tint.opacity(0.22) : Color.primary.opacity(0.10))
                                .background {
                                    Circle()
                                        .fill(tint)
                                        .blur(radius: 5)
                                        .opacity(on ? 0.32 : 0)
                                }
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: on)
                                .allowsHitTesting(false)
                        }
                        .contentShape(Rectangle())
                }
                .panelGlyphFeedback()
                .disabled(model.state == nil)
                .accessibilityLabel(chinese ? (on ? "关闭屏下灯" : "开启屏下灯") : (on ? "Turn off lamp" : "Turn on lamp"))

                Button(action: { disclose() }) {
                    PanelLevelLabel(.lamp, detail: summary)
                        .frame(height: PanelSummaryActionMetrics.actionSlot)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PanelRowStyle(compact: true))
                .disabled(model.state == nil && !model.failed)
                .accessibilityValue(summary)
                .contextMenu { refreshButton }

                if let state = model.state, state.manual {
                    PanelLevelSlider(
                        value: Binding(get: { state.scalar }, set: { value in
                            guard state.manual else { return }
                            model.edit(coalesce: true) { $0.level = Int((min(1, max(0, value)) * 14).rounded()) }
                        }),
                        isEnabled: true,
                        tint: tint,
                        accessibilityLabel: lampName,
                        accessibilityValue: "\(state.level + 1)/15",
                        onEditingChanged: { editing in if !editing { model.flush() } },
                        height: PanelLevelSliderMetrics.compactSlotHeight
                    )
                    .background(LevelSliderScrollTarget(targets: targets, target: .lamp))
                } else {
                    Text(summary)
                        .panelText(.note)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                Button(action: { disclose() }) {
                    PanelActionGlyph(systemName: model.failed ? "arrow.clockwise" :
                        (model.expanded ? "chevron.up" : "chevron.down"),
                        size: PanelSummaryActionMetrics.actionSlot)
                        .foregroundStyle(.secondary)
                        .frame(width: PanelLayout.valueWidth)
                        .contentShape(Rectangle())
                }
                .panelGlyphFeedback()
                .disabled(model.state == nil && !model.failed)
                .accessibilityLabel(model.failed ? summary : lampName)
                .contextMenu { refreshButton }
            }
            if model.expanded, let state = model.state {
                VStack(spacing: 8) {
                    Picker(chinese ? "模式" : "Mode", selection: Binding<Int?>(get: { palette.enabledModes.contains(state.mode) ? state.mode : nil }, set: { mode in
                        if let mode { select(mode) }
                    })) {
                        ForEach(palette.visibleModes, id: \.self) { index in Text(modes[index]).tag(Optional(index)) }
                    }.labelsHidden().pickerStyle(.segmented)
                    if state.mode == 0, palette.enabledModes.contains(0) {
                        Picker(chinese ? "色温" : "Temperature", selection: Binding(get: { state.temperature }, set: { temp in
                            model.edit { $0.temperature = temp }
                        })) {
                            Text("2700K").tag(0)
                            Text("4000K").tag(1)
                            Text("6500K").tag(2)
                        }.labelsHidden().pickerStyle(.segmented)
                    } else if state.mode == 2, palette.enabledModes.contains(2) {
                        LampColorGrid(palette: palette, chinese: chinese, selected: state.color) { id in
                            model.edit(independent: palette.independent) { $0.color = id }
                        }
                    }
                }.padding(.top, 6).padding(.leading, PanelSummaryActionMetrics.leadingGlyphSlot + 10)
            }
        }
        .disabled(preview.color != nil)
        .onReceive(panelVisibility) { visible in
            if visible { model.openPanel() } else { model.closePanel() }
        }
        .onDisappear { model.closePanel() }
    }

    private var refreshButton: some View {
        Button(chinese ? "刷新屏下灯" : "Refresh Lamp") { model.refresh() }
    }

    private var summary: String {
        if let state = model.state {
            if state.mode == 2 {
                let name = palette.name(state.color, chinese: chinese)
                return state.color < 5 ? name : name + (chinese ? "（记忆）" : " (saved)")
            }
            return modes[state.mode]
        }
        if model.failed { return chinese ? "点按重试" : "Retry" }
        return chinese ? "读取中…" : "Loading…"
    }

    private func disclose() {
        if model.failed { model.refresh() } else { model.expanded.toggle() }
    }
}
