import Combine
import SwiftUI

struct RedmiLampRow: View {
    @Environment(\.statusPanelVisibility) private var panelVisibility
    @ObservedObject var model: RedmiLampModel
    let targets: PopoverScrollTargets
    let tint: Color
    private let modes = ["照明", "同色", "纯色", "七彩", "关闭"]
    private let colors: [Color] = [.blue, .yellow, .cyan, .green, .orange]
    private let names = ["冰蓝", "流金", "天青", "草地", "日落"]

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    model.edit { $0.select($0.enabled ? 4 : $0.last) }
                } label: {
                    let on = model.state?.enabled == true
                    PanelActionGlyph(systemName: on ? "lightbulb.fill" : "lightbulb",
                                     font: .system(size: 15, weight: .medium))
                        .foregroundStyle(on ? tint : Color.secondary)
                        .frame(width: PanelSummaryActionMetrics.leadingGlyphSlot, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.state == nil)
                .help(model.state?.enabled == true ? "关闭屏下灯" : "开启屏下灯")

                if let state = model.state, state.manual {
                    PanelLevelSlider(
                        value: Binding(get: { state.scalar }, set: { value in
                            model.edit(coalesce: true) { $0.level = Int((min(1, max(0, value)) * 14).rounded()) }
                        }),
                        label: "屏下灯 · " + modes[state.mode], tint: tint,
                        accessibilityLabel: "屏下灯亮度", accessibilityValue: "\(state.level + 1)/15",
                        onEditingChanged: { editing in if !editing { model.flush() } }
                    )
                    .frame(height: PanelLevelSliderMetrics.controlHeight)
                    .background(LevelSliderScrollTarget(targets: targets, target: .lamp))
                    Text("\(state.level + 1)/15")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(minWidth: 34, alignment: .trailing)
                } else {
                    Button(action: { disclose() }) {
                        HStack {
                            Text("屏下灯")
                            Spacer()
                            Text(summary).foregroundStyle(.secondary)
                        }.font(.callout).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Button(action: { disclose() }) {
                    PanelActionGlyph(systemName: model.failed ? "arrow.clockwise" :
                        (model.expanded ? "chevron.up" : "chevron.down"),
                        size: PanelSummaryActionMetrics.actionSlot)
                        .foregroundStyle(.secondary).contentShape(Rectangle())
                }.buttonStyle(.plain).help(model.failed ? "重新读取屏下灯" : "屏下灯模式")
            }
            if model.expanded, let state = model.state {
                VStack(spacing: 8) {
                    Picker("模式", selection: Binding<Int?>(get: { state.enabled ? state.mode : nil }, set: { mode in
                        if let mode { model.edit { $0.select(mode) } }
                    })) {
                        ForEach([0,2,1,3], id: \.self) { index in Text(modes[index]).tag(Optional(index)) }
                    }.labelsHidden().pickerStyle(.segmented)
                    if state.mode == 0 {
                        Picker("色温", selection: Binding(get: { state.temperature }, set: { temp in
                            model.edit { $0.temperature = temp }
                        })) {
                            Text("2700K").tag(0)
                            Text("4000K").tag(1)
                            Text("6500K").tag(2)
                        }.labelsHidden().pickerStyle(.segmented)
                    } else if state.mode == 2 {
                        HStack(spacing: 4) {
                            ForEach(names.indices, id: \.self) { i in
                                Button {
                                    model.edit { $0.color = i }
                                } label: {
                                    VStack(spacing: 4) {
                                        Circle().fill(colors[i]).frame(width: 16, height: 16)
                                            .overlay {
                                                if i == state.color {
                                                    Circle().stroke(Color.accentColor, lineWidth: 2).padding(-3)
                                                }
                                            }
                                        Text(names[i]).font(.caption2)
                                    }.frame(maxWidth: .infinity).padding(.vertical, 4).contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityAddTraits(i == state.color ? .isSelected : [])
                            }
                        }
                    }
                }.padding(.leading, PanelSummaryActionMetrics.leadingGlyphSlot + 10)
            }
        }
        .onReceive(panelVisibility) { visible in
            if visible { model.openPanel() } else { model.closePanel() }
        }
        .onDisappear { model.closePanel() }
    }

    private var summary: String {
        guard let state = model.state else { return model.failed ? "未确认，点按刷新" : "读取中…" }
        return state.mode == 1 ? "屏幕同色" : state.mode == 3 ? "七彩梦境" : "已关闭"
    }

    private func disclose() {
        if model.failed { model.refresh() } else { model.expanded.toggle() }
    }
}
