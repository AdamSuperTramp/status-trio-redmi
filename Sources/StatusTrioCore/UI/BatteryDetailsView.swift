import SwiftUI
import Combine

struct BatteryDetailsView: View {
    @EnvironmentObject private var localization: Localization
    let state: PanelDetailState
    let onBack: () -> Void
    let onOpenBatterySettings: () -> Void
    let onCopyValue: (String) -> Void
    let onAppear: () -> Void
    private let layout: BatteryDetailLayout
    private let percentage: Int?
    private let showsLowPowerControl: Bool
    private let isConnectedToPower: Bool
    private let chargeToFullNow: ChargeToFullNowPresentation
    private let onChargeToFullNow: () -> Void

    init(
        state: PanelDetailState,
        onBack: @escaping () -> Void,
        onOpenBatterySettings: @escaping () -> Void,
        onCopyValue: @escaping (String) -> Void,
        onAppear: @escaping () -> Void,
        layout: BatteryDetailLayout = BatteryDetailLayout(),
        percentage: Int? = nil,
        showsLowPowerControl: Bool = false,
        isConnectedToPower: Bool = true,
        chargeToFullNow: ChargeToFullNowPresentation = .hidden,
        onChargeToFullNow: @escaping () -> Void = {}
    ) {
        self.state = state
        self.onBack = onBack
        self.onOpenBatterySettings = onOpenBatterySettings
        self.onCopyValue = onCopyValue
        self.onAppear = onAppear
        self.layout = layout
        self.percentage = percentage
        self.showsLowPowerControl = showsLowPowerControl
        self.isConnectedToPower = isConnectedToPower
        self.chargeToFullNow = chargeToFullNow
        self.onChargeToFullNow = onChargeToFullNow
    }

    private var detailRows: [PanelDetailRow] {
        guard percentage != nil else {
            return state.rows.filter { $0.id != LocalizationKey.batteryDetailsLowPower.rawValue &&
                $0.value != localization.string(.batteryDetailsHighPowerUnsupported) }
        }
        let source = localization.string(isConnectedToPower ? .batteryDetailAC : .settingsTabBattery)
        let sourceRow = PanelDetailRow(id: LocalizationKey.batteryDetailSource.rawValue,
            label: localization.string(.batteryDetailSource), value: source, accessibilityValue: source, tint: .primary)
        let rows = state.rows.filter { row in
            state.powerFlow == nil || ![LocalizationKey.batteryDetailsSystemPower.rawValue,
                                         LocalizationKey.batteryDetailsCharging.rawValue].contains(row.id)
        }
        return layout.order.filter { layout.visible.contains($0) }.flatMap { field in
            field == .source ? [sourceRow] : rows.filter { field.matches($0.id) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationBackRow(accessibilityLabel: localization.string(.commonBack),
                              title: percentage == nil ? state.title : localization.string(.settingsTabBattery),
                              action: onBack) {
                if let percentage {
                    Text("\(percentage)%").font(.headline.monospacedDigit())
                }
            }
            if chargeToFullNow.showsActionArea {
                ChargeToFullNowActionView(
                    presentation: chargeToFullNow,
                    onAction: onChargeToFullNow
                )
            }
            if showsLowPowerControl {
                PanelLowPowerSwitch()
            }
            VStack(alignment: .leading, spacing: 6) {
                if let powerFlow = state.powerFlow { BatteryPowerFlowView(state: powerFlow) }
                if state.isLoading && detailRows.isEmpty {
                    Text(localization.string(.batteryDetailsLoading)).foregroundStyle(.secondary)
                }
                PanelDetailRowsView(detailRows: detailRows, onCopyValue: onCopyValue)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.callout).monospacedDigit()
            if let ranking = state.energyApps { HighEnergyAppsView(ranking: ranking) }

            Divider()
            PanelSettingsLink(title: localization.string(.batteryActionOpenSettings),
                              action: onOpenBatterySettings)
        }
        .task(id: state.lifecycleIdentity) { onAppear() }
    }
}

private struct PanelLowPowerSwitch: View {
    @EnvironmentObject private var localization: Localization
    @ObservedObject private var controller = PanelLowPowerClient.controller

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(localization.string(.batteryDetailsLowPower)).panelText(.name)
                Spacer()
                Toggle(localization.string(.batteryDetailsLowPower), isOn: Binding(
                    get: { controller.isLowPowerMode },
                    set: { controller.setLowPowerMode($0) }
                )).labelsHidden().panelSwitch().disabled(controller.isApplying)
            }
            if controller.lastError != nil {
                Text(PanelLowPowerRefresh.errorText(localization)).panelText(.note).foregroundStyle(.secondary)
            }
        }
    }
}

struct PanelLowPowerRefresh: View {
    let store: SystemStatusStore
    @State private var lastSource: Bool?
    @State private var presented = false
    @Environment(\.statusPanelVisibility) private var visibility
    private let controller = PanelLowPowerClient.controller

    static func errorText(_ localization: Localization) -> String {
        let hint = localization.resolvedLanguage == .simplifiedChinese
            ? "请在应用设置 → 电池中授权" : "Grant access in app settings → Battery"
        return PanelPowerService.available && PanelPowerService.service.status != .enabled
             ? hint : localization.string(.batteryDetailError)
    }

    private func sync(_ battery: BatteryStatus) {
        guard presented, battery.isPresent else { return }
        let changed = lastSource.map { $0 != battery.isConnectedToPower } ?? false
        if lastSource != battery.isConnectedToPower { lastSource = battery.isConnectedToPower }
        controller.syncPanel(batteryMode: battery.isLowPowerMode,
                             systemMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                             powerSourceChanged: changed)
    }

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .onReceive(visibility) { visible in
                guard visible != presented else { return }
                presented = visible
                if visible { controller.setEnabled(true); sync(store.popupSnapshot.battery) }
            }
            .onReceive(store.$popupSnapshot.map(\.battery).removeDuplicates {
                $0.isPresent == $1.isPresent && $0.isConnectedToPower == $1.isConnectedToPower
                    && $0.isLowPowerMode == $1.isLowPowerMode
            }.dropFirst()) { sync($0) }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                sync(store.popupSnapshot.battery)
            }
    }
}
