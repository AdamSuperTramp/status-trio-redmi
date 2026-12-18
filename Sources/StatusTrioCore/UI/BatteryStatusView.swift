import SwiftUI

struct BatteryStatusView: View {
    @Environment(\.pairedSection) private var paired
    @EnvironmentObject private var localization: Localization
    let state: PanelSummaryState
    var cautionColor: Color = .yellow
    let onOpenBatteryDetails: () -> Void
    let onOpenBatterySettings: () -> Void
    /// The Low Power Mode write path for the row's quick button. Nil in
    /// previews and layout tests, where the row stays read-only.
    var lowPowerMode: LowPowerModeController?
    /// Whether the row draws the Low/High Power quick buttons. The same
    /// actions remain available in the Quick Actions grid either way.
    var showsLowPowerToggle: Bool = false
    /// Shows the High Power Mode state on the battery row. Nil in previews and
    /// layout tests, where the row stays on the plain read-only summary.
    var highPowerMode: HighPowerModeController?
    /// High Power Mode only takes effect on a power adapter.
    var isConnectedToPower: Bool = true

    private var hasDetails: Bool { state.intent == .batteryDetails }
    /// Low Power Mode colors the battery glyph as caution; the compact runtime
    /// subtitle uses that same color instead of the usual secondary text.
    private var subtitleColor: Color {
        state.tint == .caution ? state.tint.color(caution: cautionColor) : .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            summaryRow

            if !paired, let infoBar = state.powerInfoBar, !infoBar.isEmpty {
                PowerInfoBarView(state: infoBar)
            }
        }
    }

    private var summaryRow: some View {
        HStack(alignment: .center, spacing: PanelSummaryActionMetrics.actionSpacing) {
            Button(action: onOpenBatteryDetails) {
                if paired {
                    PairedBatteryLabel(state: state, controller: highPowerMode, caution: cautionColor)
                } else {
                    HStack(spacing: 10) {
                        PanelSummarySymbol(state: state)
                            .foregroundStyle(state.tint.color(caution: cautionColor))
                            .frame(
                                width: PanelSummaryActionMetrics.hitTarget,
                                height: PanelSummaryActionMetrics.hitTarget
                            )
                            .accessibilityHidden(true)

                        if let highPowerMode {
                            BatterySummaryLabel(
                                controller: highPowerMode,
                                title: state.title,
                                subtitle: state.subtitle,
                                subtitleColor: subtitleColor
                            )
                        } else {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(state.title)
                                    .panelText(.name)
                                    .monospacedDigit()
                                Text(state.subtitle)
                                    .panelText(.note)
                                    .foregroundStyle(subtitleColor)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .panelDestination(hasDetails && !(showsLowPowerToggle && lowPowerMode != nil))
                }
            }
            .buttonStyle(PanelRowStyle())
            .disabled(!hasDetails)
            .accessibilityLabel(state.accessibilityLabel)
            .accessibilityValue(state.accessibilityValue)

            if showsLowPowerToggle, let lowPowerMode {
                PowerModeQuickButtons(
                    lowController: lowPowerMode,
                    highController: highPowerMode,
                    showsHighPower: highPowerMode.map {
                        $0.isSupported || $0.needsHelperUpdate
                    } ?? false,
                    isConnectedToPower: isConnectedToPower,
                    localization: localization
                )
            }

            if hasDetails && showsLowPowerToggle && lowPowerMode != nil {
                Button(action: onOpenBatteryDetails) {
                    PanelActionGlyph(
                        systemName: "chevron.right",
                        font: .caption.weight(.semibold),
                        size: PanelSummaryActionMetrics.actionSlot
                    )
                    .contentShape(Rectangle())
                }
                .panelGlyphFeedback()
                .foregroundStyle(.tertiary)
                .accessibilityLabel(localization.string(.batteryDetailsTitle))
                .help(localization.string(.batteryDetailsTitle))
            }

            if !hasDetails && state.showsSettings {
                Button(action: onOpenBatterySettings) {
                    PanelActionGlyph(
                        systemName: "gearshape",
                        size: PanelSummaryActionMetrics.actionSlot
                    )
                    .contentShape(Rectangle())
                }
                .labelStyle(.iconOnly)
                .panelGlyphFeedback()
                .foregroundStyle(.secondary)
                .help(localization.string(.batteryActionOpenSettings))
                .accessibilityLabel(localization.string(.batteryActionOpenSettings))
            }
        }
    }

    var showsDetailAffordance: Bool { hasDetails }
}

/// The battery row's title and subtitle, with the High Power Mode state folded
/// into the subtitle. Observed through the controller so a state that arrives
/// after the row was built (the helper answers asynchronously) still redraws it.
private struct BatterySummaryLabel: View {
    @EnvironmentObject private var localization: Localization
    @ObservedObject var controller: HighPowerModeController
    let title: String
    let subtitle: String
    let subtitleColor: Color

    var body: some View {
        let showsHighPowerMode = controller.isHighPowerMode
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .panelText(.name)
                .monospacedDigit()
            Text(
                showsHighPowerMode
                    ? localization.string(.highPowerModeToggle)
                    : subtitle
            )
            .panelText(.note)
            .foregroundStyle(showsHighPowerMode ? Color.secondary : subtitleColor)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}


/// The summary row's two mode shortcuts: High Power on the left, Low Power on
/// the right. They are mutually exclusive states of one system switch, so
/// enabling one clears the other's highlight immediately instead of waiting for
/// the next helper read; the delayed refresh then reconciles both controllers.
private struct PowerModeQuickButtons: View {
    let lowController: LowPowerModeController
    let highController: HighPowerModeController?
    let showsHighPower: Bool
    let isConnectedToPower: Bool
    let localization: Localization

    /// The mode the user just replaced. It keeps the stale controller value
    /// from drawing the replaced mode as still on while the daemon catches up.
    @State private var suppressed: PowerModeSelection?

    var body: some View {
        HStack(spacing: PanelSummaryActionMetrics.actionSpacing) {
            if showsHighPower, let highController {
                HighPowerQuickButton(
                    controller: highController,
                    suppressed: suppressed,
                    isEnabled: isConnectedToPower,
                    localization: localization,
                    action: { toggleHigh(highController) }
                )
            }
            LowPowerQuickButton(
                controller: lowController,
                suppressed: suppressed,
                localization: localization,
                action: { toggleLow() }
            )
        }
    }

    private func toggleHigh(_ controller: HighPowerModeController) {
        if controller.isHighPowerMode {
            controller.setHighPowerMode(false)
            return
        }
        suppressed = .low
        controller.setHighPowerMode(true)
        refreshAfterWrite()
    }

    private func toggleLow() {
        if lowController.isLowPowerMode {
            lowController.setLowPowerMode(false)
            return
        }
        suppressed = .high
        lowController.setLowPowerMode(true)
        refreshAfterWrite()
    }

    private func refreshAfterWrite() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            lowController.refresh()
            highController?.refresh()
            try? await Task.sleep(for: .milliseconds(300))
            suppressed = nil
        }
    }
}

private struct HighPowerQuickButton: View {
    @ObservedObject var controller: HighPowerModeController
    /// The mode the container just replaced; it keeps the stale read from
    /// drawing the replaced mode as still on.
    let suppressed: PowerModeSelection?
    let isEnabled: Bool
    let localization: Localization
    let action: () -> Void

    /// Derived here, not passed in: this view observes the controller, so a
    /// write redraws it immediately. A value computed by the parent would stay
    /// stale until the parent itself re-rendered (the popover reopening).
    private var isSelected: Bool {
        controller.isHighPowerMode && suppressed != .high
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "bolt.batteryblock.fill")
                .foregroundStyle(isSelected ? Color.blue : Color.secondary)
                .frame(
                    width: PanelSummaryActionMetrics.actionSlot,
                    height: PanelSummaryActionMetrics.hitTarget
                )
        }
        .labelStyle(.iconOnly)
        .panelGlyphFeedback()
        .foregroundStyle(isSelected ? Color.blue : Color.secondary)
        .help(
            localization.string(
                isEnabled ? .highPowerModeToggle : .powerModeHighRequiresPower
            )
        )
        .disabled(controller.isApplying || controller.needsHelperUpdate || !isEnabled)
        .accessibilityLabel(localization.string(.highPowerModeToggle))
        .accessibilityValue(
            localization.string(isSelected ? .batteryDetailsOn : .batteryDetailsOff)
        )
        .frame(height: PanelSummaryActionMetrics.hitTarget)
        .contentShape(Rectangle())
    }
}

private struct LowPowerQuickButton: View {
    @ObservedObject var controller: LowPowerModeController
    let suppressed: PowerModeSelection?
    let localization: Localization
    let action: () -> Void

    /// Derived here for the same reason as the High Power button.
    private var isSelected: Bool {
        controller.isLowPowerMode && suppressed != .low
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: isSelected ? "leaf.fill" : "leaf")
                .foregroundStyle(isSelected ? Color.green : Color.secondary)
                .frame(
                    width: PanelSummaryActionMetrics.actionSlot,
                    height: PanelSummaryActionMetrics.hitTarget
                )
        }
        .labelStyle(.iconOnly)
        .panelGlyphFeedback()
        .foregroundStyle(isSelected ? Color.green : Color.secondary)
        .help(localization.string(.lowPowerModeToggle))
        .disabled(controller.isApplying)
        .accessibilityLabel(localization.string(.lowPowerModeToggle))
        .accessibilityValue(
            localization.string(isSelected ? .batteryDetailsOn : .batteryDetailsOff)
        )
        .frame(height: PanelSummaryActionMetrics.hitTarget)
        .contentShape(Rectangle())
    }
}

private struct PairedBatteryLabel: View {
    @EnvironmentObject private var localization: Localization
    let state: PanelSummaryState
    let controller: HighPowerModeController?
    let caution: Color

    var body: some View {
        let connected = localization.string(.batteryStateConnectedToPower)
        let short = localization.resolvedLanguage == .simplifiedChinese ? "已接电源" : "Plugged in"
        let subtitle = state.subtitle == connected ? short : state.subtitle
        let subtitleColor = state.tint == .caution
            ? state.tint.color(caution: caution)
            : Color.secondary
        if let controller {
            PairedPowerState(
                controller: controller,
                state: state,
                subtitle: subtitle,
                caution: caution,
                subtitleColor: subtitleColor
            )
        } else {
            PairedSectionLabel(
                state: state,
                subtitle: subtitle,
                chevron: state.intent == .batteryDetails,
                caution: caution,
                subtitleColor: subtitleColor
            )
        }
    }
}

private struct PairedPowerState: View {
    @EnvironmentObject private var localization: Localization
    @ObservedObject var controller: HighPowerModeController
    let state: PanelSummaryState
    let subtitle: String
    let caution: Color
    let subtitleColor: Color

    var body: some View {
        let showsHighPowerMode = controller.isHighPowerMode
        PairedSectionLabel(state: state,
            subtitle: showsHighPowerMode ? localization.string(.highPowerModeToggle) : subtitle,
            chevron: state.intent == .batteryDetails, caution: caution,
            subtitleColor: showsHighPowerMode ? Color.secondary : subtitleColor)
    }
}
