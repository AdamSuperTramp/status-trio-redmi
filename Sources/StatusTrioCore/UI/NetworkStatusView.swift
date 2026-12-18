import AppKit
import SwiftUI

struct NetworkStatusView: View {
    @Environment(\.pairedSection) private var paired
    @EnvironmentObject private var localization: Localization
    var showsWiFiPowerControl = false
    var wifiPowerIsOn = false
    var wifiPowerCanSet = false
    var wifiPowerRequiresConfirmation = false
    var wifiPowerFailed = false
    var onSetWiFiPower: (Bool) -> Void = { _ in }
    let state: PanelSummaryState
    let onOpenWiFiDetails: (Bool) -> Void
    let onOpenWiredDetails: () -> Void
    let onRequestNameAccess: () -> Void
    let onOpenWiFiSettings: () -> Void
    let onOpenNetworkSettings: () -> Void
    let onOpenLocationSettings: () -> Void

    @State private var confirmingPowerOff = false

    private var isWired: Bool { state.intent == .wiredDetails }
    /// The power control belongs to the Wi-Fi radio, not to the row's
    /// destination; the visibility rule lives in `WiFiPowerControlVisibility`
    /// so permission rows keep it too.
    private var showsPowerToggle: Bool {
        WiFiPowerControlVisibility.showsSummaryToggle(
            intent: state.intent,
            isEnabled: showsWiFiPowerControl
        )
    }
    /// The chevron promises a detail page. A permission row only raises the
    /// system prompt or opens Settings, so it must not advertise navigation.
    private var showsDisclosureChevron: Bool {
        state.intent == .wifiDetails || state.intent == .wiredDetails
    }

    var body: some View {
        HStack(alignment: .center, spacing: PanelSummaryActionMetrics.actionSpacing) {
            Button(action: { activateRow() }) {
                if paired {
                    PairedSectionLabel(state: state,
                        subtitle: showPowerFailure ? localization.string(.wifiPowerChangeFailed) : state.subtitle,
                        chevron: showsDisclosureChevron, caution: .orange)
                } else {
                    HStack(alignment: .center, spacing: 10) {
                        PanelSymbolView(source: state.symbol)
                            .foregroundStyle(state.tint.color(caution: .orange))
                            .frame(
                                width: PanelSummaryActionMetrics.hitTarget,
                                height: PanelSummaryActionMetrics.hitTarget
                            )
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.title)
                                .panelText(.name)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            subtitle
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                    .panelDestination(showsDisclosureChevron && !showsPowerToggle, verticalOffset: 0)
                }
            }
            .buttonStyle(PanelRowStyle())
            .disabled(!showsDisclosureChevron && state.intent != .requestWiFiNameAccess && state.intent != .locationSettings)
            .accessibilityLabel(state.accessibilityLabel)
            .accessibilityValue(state.accessibilityValue)

            if showsPowerToggle {
                powerToggle
            }

            // A separate power button must stay outside the navigation target.
            if !paired && showsDisclosureChevron && showsPowerToggle {
                Button(action: { activateRow() }) {
                    PanelActionGlyph(
                        systemName: "chevron.right",
                        font: .caption.weight(.semibold),
                        size: PanelSummaryActionMetrics.actionSlot,
                        verticalOpticalOffset: -1
                    )
                }
                .panelGlyphFeedback()
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            }

            if !showsDisclosureChevron && state.showsSettings {
                Button(action: isWired ? onOpenNetworkSettings : onOpenWiFiSettings) {
                    PanelActionGlyph(systemName: "gearshape", size: PanelSummaryActionMetrics.actionSlot)
                }
                .labelStyle(.iconOnly)
                .panelGlyphFeedback()
                .foregroundStyle(.secondary)
                .help(localization.string(isWired ? .ethernetActionOpenSettings : .wifiActionOpenSettings))
                .accessibilityLabel(
                    localization.string(isWired ? .ethernetActionOpenSettings : .wifiActionOpenSettings)
                )
            }
        }
        .alert(
            localization.string(.wifiPowerOffConfirmTitle),
            isPresented: $confirmingPowerOff
        ) {
            Button(localization.string(.wifiPowerOffConfirmAction), role: .destructive) {
                onSetWiFiPower(false)
            }
            Button(localization.string(.commonCancel), role: .cancel) {}
        } message: {
            Text(localization.string(.wifiPowerOffConfirmMessage))
        }
    }

    private var powerToggle: some View {
        Button {
            switch WiFiPowerTogglePolicy.decision(
                isOn: wifiPowerIsOn,
                requiresConfirmation: wifiPowerRequiresConfirmation
            ) {
            case let .set(enabled):
                onSetWiFiPower(enabled)
            case .confirmOff:
                confirmingPowerOff = true
            }
        } label: {
            PanelActionGlyph(systemName: "power", size: PanelSummaryActionMetrics.actionSlot)
        }
        .panelGlyphFeedback()
        .foregroundStyle(wifiPowerIsOn ? Color.accentColor : Color.secondary)
        .disabled(!wifiPowerCanSet)
        .help(
            WiFiPowerTogglePolicy.accessibilityLabel(isOn: wifiPowerIsOn, localization: localization)
        )
        .accessibilityLabel(
            WiFiPowerTogglePolicy.accessibilityLabel(isOn: wifiPowerIsOn, localization: localization)
        )
        .accessibilityValue(
            WiFiPowerTogglePolicy.accessibilityValue(isOn: wifiPowerIsOn, localization: localization)
        )
    }

    @ViewBuilder
    private var subtitle: some View {
        if showPowerFailure {
            Text(localization.string(.wifiPowerChangeFailed))
                .panelText(.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        } else if state.subtitle == " " {
            Text(verbatim: " ")
                .panelText(.note)
                .accessibilityHidden(true)
        } else if !state.subtitle.isEmpty {
            Text(state.subtitle)
                .panelText(.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(isWired ? .middle : .tail)
        }
    }

    private var showPowerFailure: Bool {
        WiFiPowerControlVisibility.showsFailureMessage(
            intent: state.intent,
            isEnabled: showsWiFiPowerControl,
            failed: wifiPowerFailed
        )
    }

    private func activateRow() {
        switch state.intent {
        case .wifiDetails:
            onOpenWiFiDetails(NSEvent.modifierFlags.contains(.option))
        case .wiredDetails:
            onOpenWiredDetails()
        case .requestWiFiNameAccess:
            onRequestNameAccess()
        case .locationSettings:
            onOpenLocationSettings()
        case .none, .batteryDetails,
             .requestBluetoothAuthorization, .openBluetoothPermissionSettings:
            break
        }
    }
}
