import AppKit
import Combine
import SwiftUI

/// Settings for how the battery indicator is drawn in the status icon.
struct BatterySectionView: View {
    @ObservedObject var store: SettingsStore
    let statusStore: SystemStatusStore
    @Binding var previewIsDark: Bool
    var chargeToFullNow: ChargeToFullNowController? = nil
    /// When non-`nil` the pane shows only that leaf subtopic beneath the Battery
    /// category; `nil` keeps the original full-pane layout (used by tests and
    /// by any caller that does not drive the two-level sidebar).
    var subtopic: SettingsSubtopic? = nil
    @EnvironmentObject private var localization: Localization
    @State private var showsCancelEnableConfirmation = false
    /// Only the battery value is read directly; folding its subscription in
    /// keeps volume and Wi-Fi publishes from re-rendering the whole pane.
    @State private var batterySlice: BatteryStatus?


    var body: some View {
        // Battery is a single pane now: icon appearance lives under App Icon,
        // and the behaviour controls are grouped by card on one page. The live
        // status-icon preview stays pinned at the top like the other icon pages.
        SettingsPage(pinnedHeader: {
            StatusIconPreviewCard(
                store: store,
                statusStore: statusStore,
                isDarkBackground: $previewIsDark
            )
        }) {
            fullBatteryContent
        }
        .onReceive(statusStore.$snapshot.map { $0.battery }.removeDuplicates()) {
            batterySlice = $0
        }
    }

    private var battery: BatteryStatus {
        batterySlice ?? statusStore.snapshot.battery
    }

    @ViewBuilder
    private var fullBatteryContent: some View {
        // Any notice comes first, then the panel show/hide group.
        if !battery.isPresent {
            noBatteryNoticeGroup
        }
        panelVisibilityGroup
        if ChargeLimitSystemVersionGate.prefersSystemBatteryOptimization(),
           battery.isPresent {
            chargeManagementGroup
        }
        if battery.isPresent { detailGroup }
        powerFlowGroup
        BatteryStatusColorsGroup(
            store: store,
            hasBattery: battery.isPresent && !store.isNoBatterySimulationActive
        )
        // #362: the top-marker choices mirror the App Icon page's group. Both
        // bind the same SettingsStore fields, so editing either updates both.
        BatteryTopMarkersGroup(
            store: store,
            hasBattery: battery.isPresent && !store.isNoBatterySimulationActive
        )
    }

    private var detailGroup: some View {
        SettingsGroup(localization.string(.batteryDetailLayout),
                      titleHint: localization.string(.settingsReorderHint),
                      footnote: localization.string(.batteryDetailsExplanation)) {
            SettingsToggleRow(symbol: "leaf", tint: .panelConnection,
                              title: localization.string(.batteryDetailSwitch), isOn: $store.batteryLayout.showsSwitch)
            if PanelPowerService.available {
                SettingsDivider()
                PanelPowerAccessRow()
            }
            SettingsDivider()
            SettingsCustomRow {
                List {
                    ForEach(store.batteryLayout.order, id: \.self) { field in
                        HStack {
                            Toggle(localization.string(field.key), isOn: Binding(
                                get: { store.batteryLayout.visible.contains(field) },
                                set: { enabled in
                                    if enabled { store.batteryLayout.visible.insert(field) }
                                    else { store.batteryLayout.visible.remove(field) }
                                }
                            )).toggleStyle(.checkbox)
                            Spacer()
                            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        }
                    }
                    .onMove { store.batteryLayout.order.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.inset).frame(height: 328)
            }
            SettingsCustomRow {
                Button(localization.string(.batteryDetailReset)) { store.batteryLayout = BatteryDetailLayout() }
                    .disabled(store.batteryLayout == BatteryDetailLayout())
            }
        }
    }

    /// Confirming an off->on transition keeps the system-limit write explicit.
    private var chargeCancelToggle: Binding<Bool> {
        Binding(
            get: { store.enablesChargeToFullCancel },
            set: { newValue in
                if newValue, !store.enablesChargeToFullCancel {
                    showsCancelEnableConfirmation = true
                } else {
                    store.enablesChargeToFullCancel = newValue
                }
            }
        )
    }

    private var chargeManagementGroup: some View {
        SettingsGroup(localization.string(.settingsBatteryGroupCharging)) {
            chargeManagementContent
        }
    }

    @ViewBuilder
    private var chargeManagementContent: some View {
        SettingsToggleRow(
            symbol: "bolt.badge.clock.fill",
            tint: .green,
            title: localization.string(.settingsBatteryShowChargeToFullNow),
            subtitle: localization.string(.settingsBatteryShowChargeToFullNowDescription)
                + "\n"
                + localization.string(.settingsBatteryChargeToFullNowOptimizedNote),
            isOn: $store.showsChargeToFullNowButton
        )

        if let chargeToFullNow {
            ChargeToFullNowDiagnosticsView(
                controller: chargeToFullNow,
                battery: battery,
                batterySectionVisible: store.enabledPopupSections.contains(.battery)
                    && store.popupSectionOrder.contains(.battery),
                enabled: store.showsChargeToFullNowButton
            )
        } else if store.showsChargeToFullNowButton {
            Text(localization.string(.settingsBatteryChargeHiddenControllerUnavailable))
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, SettingsMetrics.rowPaddingH)
                .padding(.bottom, 8)
        }

        SettingsDivider()

        SettingsToggleRow(
            symbol: "arrow.uturn.backward.circle.fill",
            tint: .green,
            title: localization.string(.settingsBatteryEnableChargeToFullCancel),
            subtitle: localization.string(
                .settingsBatteryEnableChargeToFullCancelDescription
            ),
            isOn: chargeCancelToggle
        )
        .alert(
            localization.string(
                .settingsBatteryEnableChargeToFullCancelConfirmTitle
            ),
            isPresented: $showsCancelEnableConfirmation
        ) {
            Button(
                localization.string(
                    .settingsBatteryEnableChargeToFullCancelConfirmAction
                )
            ) {
                store.enablesChargeToFullCancel = true
            }
            Button(
                localization.string(
                    .settingsBatteryEnableChargeToFullCancelConfirmDecline
                ),
                role: .cancel
            ) {}
        } message: {
            Text(
                localization.string(
                    .settingsBatteryEnableChargeToFullCancelConfirmMessage
                )
            )
        }

        if store.enablesChargeToFullCancel {
            SettingsDivider()

            SettingsRow(
                "arrow.uturn.backward.circle",
                tint: .green,
                title: localization.string(.settingsBatteryRestoreLimit),
                subtitle: localization.string(
                    .settingsBatteryRestoreLimitDescription
                ),
                trailing: {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { store.chargeToFullRestoreLimit },
                                set: {
                                    store.chargeToFullRestoreLimit =
                                        $0.rounded()
                                }
                            ),
                            in: SettingsStore.chargeToFullRestoreLimitRange,
                            step: 5
                        )
                        .controlSize(.small)
                        .frame(width: 90)
                        .accessibilityLabel(
                            localization.string(.settingsBatteryRestoreLimit)
                        )
                        .accessibilityValue(
                            "\(Int(store.chargeToFullRestoreLimit))%"
                        )

                        Text("\(Int(store.chargeToFullRestoreLimit))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            )
        }
    }

    /// Quick show/hide of the battery module in the status panel.
    private var panelVisibilityGroup: some View {
        SettingsGroup(localization.string(.settingsNetworkPanelGroup)) {
            SettingsToggleRow(
                symbol: PopupSection.battery.systemImage,
                tint: .green,
                title: localization.string(.settingsPanelShowBattery),
                subtitle: localization.string(.settingsPanelShowItemDescription),
                isOn: popupSectionBinding(.battery)
            )
        }
    }

    private func popupSectionBinding(_ section: PopupSection) -> Binding<Bool> {
        Binding(
            get: { store.enabledPopupSections.contains(section) },
            set: { store.setPopupSection(section, enabled: $0) }
        )
    }

    /// Explain why a Mac without a battery does not display a battery percentage.
    private var noBatteryNoticeGroup: some View {
        SettingsGroup {
            SettingsHintRow(text: localization.string(.settingsBatteryNoBatteryNotice))
        }
    }

    private var powerFlowGroup: some View {
        SettingsGroup(localization.string(.settingsBatteryGroupPower)) {
            powerFlowContent
        }
    }

    @ViewBuilder
    private var powerFlowContent: some View {
        SettingsToggleRow(
            symbol: "chart.bar.fill",
            tint: .teal,
            title: localization.string(.settingsBatteryPowerInfoBar),
            subtitle: localization.string(.settingsBatteryPowerInfoBarDescription),
            isOn: $store.showsBatteryPowerInfoBar
        )

            SettingsDivider()

            SettingsToggleRow(symbol: "arrow.triangle.branch", tint: .orange,
                title: localization.string(.settingsBatteryPowerFlowDiagram),
                subtitle: localization.string(.settingsBatteryPowerFlowDiagramDescription),
                isOn: $store.showsBatteryPowerFlow)
            SettingsDivider()
            SettingsToggleRow(symbol: "app", tint: .purple,
                title: localization.string(.batteryHighEnergyApps),
                subtitle: localization.string(.batteryEnergyMonitoringDescription),
                isOn: $store.showsHighEnergyApps)
            SettingsDivider()
            SettingsHintRow(text: localization.string(.collectionNoteAppEnergy))
            SettingsDivider()
            Text(localization.string(.settingsBatteryPowerFlowDescription))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Give the trailing note its own row padding so it is never
                // clipped by the card's bottom edge.
                .padding(.horizontal, SettingsMetrics.rowPaddingH)
                .padding(.vertical, SettingsMetrics.rowPaddingV)
    }

}
