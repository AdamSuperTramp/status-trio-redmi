import SwiftUI

struct BrightnessControlsView: View {
    @EnvironmentObject private var localization: Localization
    let state: BrightnessPanelState
    let actions: StatusPanelActions
    let scrollTargets: PopoverScrollTargets
    @AppStorage("local.panel.brightnessTitle") private var showTitle = true
    private let gold = Color(red: 246.0 / 255, green: 195.0 / 255, blue: 84.0 / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if showTitle {
                Label(localization.string(.settingsPopupOrderBrightness), systemImage: "sun.max.fill")
                    .panelText(.heading)
                    .foregroundStyle(.secondary)
            }

            ForEach(state.rows) { row in
                BrightnessRowView(row: row, actions: actions, scrollTargets: scrollTargets, fillColor: gold)
            }
            if state.showsLamp {
                RedmiLampRow(model: scrollTargets.lamp, targets: scrollTargets, tint: gold)
            }
        }
    }
}

private struct BrightnessRowView: View {
    let row: BrightnessRowState
    let actions: StatusPanelActions
    let scrollTargets: PopoverScrollTargets
    let fillColor: Color
    @State private var draft: Double = 0
    @State private var isEditing = false

    private var isAdjustable: Bool { row.canAdjust && row.scalar != nil }
    private var readout: String {
        guard isAdjustable else { return row.unavailableText ?? "—" }
        return isEditing ? "\(Int((draft * 100).rounded()))%" : row.percentageText
    }

    var body: some View {
        HStack(alignment: .center, spacing: PanelLayout.gap) {
            PanelActionGlyph(systemName: row.symbolName, font: .system(size: 15, weight: .medium))
                .frame(width: PanelSummaryActionMetrics.leadingGlyphSlot)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            PanelLevelLabel(.display(id: row.id, builtin: row.isBuiltin, name: row.name), detail: row.name)
                .accessibilityHidden(true)
            PanelLevelSlider(
                value: sliderBinding,
                isEnabled: isAdjustable,
                tint: isAdjustable ? fillColor : .secondary,
                accessibilityLabel: row.accessibilityLabel,
                accessibilityValue: readout,
                onEditingChanged: { editing in
                    isEditing = editing
                    if editing {
                        actions.beginBrightnessAdjustment(displayID: row.id)
                    } else {
                        actions.finishBrightnessAdjustment(displayID: row.id)
                    }
                },
                height: PanelLevelSliderMetrics.compactSlotHeight
            )
            .background(LevelSliderScrollTarget(targets: scrollTargets, target: .brightness(displayID: row.id)))
            Text(isAdjustable ? readout : "—")
                .panelText(.value)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: PanelLayout.valueWidth, alignment: .trailing)
                .help(readout)
                .accessibilityHidden(true)
        }
        .frame(minHeight: PanelSummaryActionMetrics.actionSlot)
        .onAppear { if !isEditing { draft = row.scalar ?? 0 } }
        .onChange(of: row.scalar) { newValue in
            if !isEditing { draft = newValue ?? 0 }
        }
        .onDisappear {
            if isEditing {
                isEditing = false
                actions.finishBrightnessAdjustment(displayID: row.id)
            }
        }
    }

    private var sliderBinding: Binding<Double> {
        Binding(
            get: { draft },
            set: { newValue in
                draft = newValue
                actions.setBrightness(newValue, forDisplayID: row.id)
            }
        )
    }
}
