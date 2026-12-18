import SwiftUI

struct WiFiNetworkListView: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var localization: Localization
    let state: WiFiPanelState
    let onBack: () -> Void
    let onRequestNameAccess: () -> Void
    let onOpenWiFiSettings: () -> Void
    let onOpenLocationSettings: () -> Void
    let onSetPower: (Bool) -> Void
    /// Mirrors the "Confirm Before Turning Off Wi-Fi" setting (#305) so the
    /// detail page and the summary row behave the same. Defaults to false for
    /// previews and fixtures that do not exercise the confirmation.
    var wifiPowerRequiresConfirmation: Bool = false
    let onRefresh: () -> Void
    let onOpenSharingSettings: () -> Void
    let onCopyValue: (String) -> Void
    let showsDetails: Bool
    let showsMore: Bool
    let onSetShowsDetails: (Bool) -> Void
    let onSetShowsMore: (Bool) -> Void

    /// The panel owns one outer scroll surface (#237); this page must not add a
    /// second one on top of it.
    @Environment(\.statusPanelManagesScrolling) private var statusPanelManagesScrolling

    @State private var expanded = false
    @State private var confirmingPowerOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationBackRow(accessibilityLabel: localization.string(.commonBack),
                              title: localization.string(.wifiTitle),
                              action: onBack) {
                Toggle(
                    localization.string(.wifiPower),
                    isOn: Binding(
                        get: { state.powerIsOn },
                        set: { requested in
                            // Turning off while associated asks first, unless the
                            // user turned the confirmation setting off (#305).
                            if !requested && wifiPowerRequiresConfirmation {
                                confirmingPowerOff = true
                            } else {
                                onSetPower(requested)
                            }
                        }
                    )
                )
                .labelsHidden().panelSwitch()
                .disabled(!state.canSetPower)
            }
            .onChange(of: state.powerIsOn) { _ in expanded = false }
            .alert(
                localization.string(.wifiPowerOffConfirmTitle),
                isPresented: $confirmingPowerOff
            ) {
                Button(localization.string(.wifiPowerOffConfirmAction), role: .destructive) {
                    onSetPower(false)
                }
                Button(localization.string(.commonCancel), role: .cancel) {}
            } message: {
                Text(localization.string(.wifiPowerOffConfirmMessage))
            }

            if statusPanelManagesScrolling {
                networkSections
            } else {
                ScrollView {
                    networkSections
                }
                .frame(maxHeight: 330)
            }

            Divider()
            PanelSettingsLink(title: localization.string(.wifiActionOpenSettings),
                              action: onOpenWiFiSettings)
                .contextMenu { Button(localization.string(.networkActionShareInternet), action: onOpenSharingSettings) }
        }
    }

    private var networkSections: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.powerIsOn {
                personalHotspotSection
                knownNetworksSection
                otherNetworksSection
            }
            stateMessage
        }
    }

    @ViewBuilder
    private var personalHotspotSection: some View {
        if !state.personalHotspotRows.isEmpty {
            sectionTitle(localization.string(.wifiPersonalHotspot))
            ForEach(state.personalHotspotRows, id: \.key) { row in
                networkRow(row)
            }
            if state.personalHotspotRows.contains(where: \.selected), state.showsConnectionDetails {
                detailsToggle
            }
        }
    }

    @ViewBuilder
    private var knownNetworksSection: some View {
        if !state.knownRows.isEmpty || state.showsConnectionDetails {
            sectionTitle(localization.string(.wifiKnownNetworks))
            ForEach(state.knownRows, id: \.key) { row in
                networkRow(row)
            }
            if state.showsConnectionDetails && !state.personalHotspotRows.contains(where: \.selected) {
                if !state.knownRows.contains(where: \.selected) {
                    Button(state.detail.title) { showsDetailsBinding.wrappedValue.toggle() }.buttonStyle(PanelRowStyle())
                }
                detailsToggle
            }
        }
    }

    @ViewBuilder
    private var otherNetworksSection: some View {
        PanelDisclosure(title: localization.string(.wifiOtherNetworks), expanded: expanded) {
            expanded.toggle()
            if expanded { onRefresh() }
        }
        if expanded {
            ForEach(state.otherRows, id: \.key) { row in
                networkRow(row)
            }
        }
    }

    @ViewBuilder
    private var detailsToggle: some View {
        if showsDetails {
            WiFiDetailsView(
                state: state,
                showsMore: showsMoreBinding,
                onCopyValue: onCopyValue
            )
        }
    }

    private var showsDetailsBinding: Binding<Bool> {
        Binding(
            get: { showsDetails },
            set: { value in onSetShowsDetails(value) }
        )
    }

    private var showsMoreBinding: Binding<Bool> {
        Binding(
            get: { showsMore },
            set: { value in onSetShowsMore(value) }
        )
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .panelText(.heading)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var stateMessage: some View {
        if let message = state.message {
            switch state.messageIntent {
            case .requestWiFiNameAccess:
                WiFiPermissionActionButton(
                    icon: "location.fill",
                    title: message,
                    action: onRequestNameAccess
                )
            case .locationSettings:
                WiFiPermissionActionButton(
                    icon: "location.fill",
                    title: message,
                    action: onOpenLocationSettings
                )
            default:
                if expanded || message != localization.string(.wifiNoNetworks) {
                    HStack(spacing: 8) {
                        if state.isScanning { ProgressView().controlSize(.small) }
                        Text(message)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func networkRow(_ row: PanelWiFiNetworkRow) -> some View {
        Button {
            if row.selected && state.showsConnectionDetails { showsDetailsBinding.wrappedValue.toggle() }
            else if row.opensSettings { onOpenWiFiSettings() }
        } label: {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: row.signalSystemImage ?? "wifi")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(row.selected ? Color.white : Color.secondary)
                    .frame(width: 24, height: 24)
                    .background(row.selected ? WiFiConnectedMarkerPalette.resolved(dark: colorScheme == .dark).color : Color.secondary.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text(row.name)
                    .panelText(.name)
                    .help(row.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                if let marker = row.securityMarker {
                    Image(systemName: marker)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16, alignment: .center)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PanelRowStyle())
        .disabled(!row.opensSettings && !(row.selected && state.showsConnectionDetails))
        .accessibilityLabel(row.accessibilityLabel)
    }
}

private struct WiFiDetailsView: View {
    let state: WiFiPanelState
    @Binding var showsMore: Bool
    let onCopyValue: (String) -> Void

    var body: some View {
        VStack(spacing: 5) {
            PanelDetailRowsView(
                detailRows: state.visibleDetailRows(expanded: showsMore),
                onCopyValue: onCopyValue
            )
            Button(showsMore ? state.showLessTitle : state.showMoreTitle) {
                showsMore.toggle()
            }
            .buttonStyle(PanelRowStyle())
        }
        .padding(.leading, 26)
        .font(.caption)
    }
}
