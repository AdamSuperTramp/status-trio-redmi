import AppKit
import Combine
import SwiftUI

struct StatusPopoverView: View {
    /// Which window hosts this view. The primary window keeps the summary while
    /// a detail is shown beside it; the detail window renders only the page.
    enum Host {
        case primary
        case detail
    }

    @AppStorage("local.panel.width") private var localWidth = 0
    @AppStorage("local.panel.gap") private var localGap = 0
    @AppStorage("local.panel.quickTitle") private var quickTitle = true
    @AppStorage("local.panel.terminalTitle") private var terminalTitle = true
    @ObservedObject var panel: StatusPanelViewModel
    /// Legacy charge limit for the battery details page; nil in previews/tests.
    let scrollTargets: PopoverScrollTargets
    /// The panel window's current height budget (#237). The content caps and
    /// scrolls itself at the same number the window uses, so the two never
    /// disagree about how tall the panel may get.
    @ObservedObject var layoutMetrics: StatusPanelLayoutMetrics
    @EnvironmentObject private var localization: Localization
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    let requestWiFiNameAccess: () -> Void
    let requestBluetoothAuthorization: () -> Void
    let openBatterySettings: () -> Void
    let openWiFiSettings: () -> Void
    let openNetworkSettings: () -> Void
    let openSharingSettings: () -> Void
    let openLocationSettings: () -> Void
    let openBluetoothSettings: () -> Void
    let openBluetoothPermissionSettings: () -> Void
    let openSettings: () -> Void
    let openSoundSettings: () -> Void
    let openSoundInputSettings: () -> Void
    let openKeyboardSettings: () -> Void
    let quit: () -> Void
    /// The footer's Actions menu closes the panel before opening another window.
    var dismissPanel: () -> Void = {}
    /// Reject measurements from a retained tree after its hosting controller is replaced.
    var contentMeasurementID: UUID? = nil
    var host: Host = .primary

    /// Bluetooth, output and input carry separate role colours. The badge and
    /// its slider read the same resolved fill, including a custom colour.
    private var audioRoleColors: PanelAudioRoleResolvedColors {
        .resolve(
            panel.panelAudioRoleColors,
            dark: colorScheme == .dark,
            increasedContrast: colorSchemeContrast == .increased
        )
    }

    var body: some View {
        // One scroll surface for every route (#237). The area measures the page
        // at its natural height and only scrolls once the screen budget cannot
        // hold it, so a short page still hugs its content.
        StatusPanelScrollArea(
            maximumHeight: layoutMetrics.maximumPanelHeight,
            fillsWindow: layoutMetrics.fillsWindow,
            onNaturalHeight: {
                layoutMetrics.measure(contentHeight: $0, from: contentMeasurementID)
            }
        ) {
            routeContent
                .buttonStyle(PanelRowStyle())
                // Inside the panel there must be exactly one scroller. The
                // detail pages and Bluetooth lists keep their own scroll views
                // for other hosts, but disable them here.
                .environment(\.statusPanelManagesScrolling, true)
                .environment(\.airPodsConversationCache, panel.store.airPodsConversationCache)
                .environment(\.statusPanelVisibility, layoutMetrics.visibilityPublisher)
        } footer: { EmptyView() }
        .environment(\.panelCardSurfaceStyle, PanelCardSurfaceStyle.resolve(panel.effectivePanelBackgroundStyle))
        .environment(\.statusPanelDetailHost, host == .detail)
        .environment(\.statusPanelInstanceDetailOnly, host == .primary && panel.isInstanceDetailOnly)
        .frame(width: PanelLayout.resolvedWidth(localWidth))
        .environment(\.statusPanelBoldTextEnabled, panel.statusPanelBoldTextEnabled)
        .environment(\.statusPanelMediumTextEnabled, panel.statusPanelMediumTextEnabled)
    }

    /// The current route, inset for the panel's fixed width.
    private var routeContent: some View {
        Group {
            switch host {
            case .detail:
                if panel.route != .summary { pageContent }
            case .primary:
                if panel.isShowingDetailPage && panel.detailPresentation == .alongside {
                    summary
                } else {
                    pageContent
                }
            }
        }
        .padding(.top, host == .detail ? 8 : PanelLayout.end)
        .padding(.horizontal, PanelLayout.side)
        .padding(.bottom, PanelLayout.end)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Direct instance opens have no summary behind them, so the shared header
    /// closes the panel instead of navigating back.
    private var detailBackAction: () -> Void {
        panel.isInstanceDetailOnly ? dismissPanel : { panel.showSummaryPage() }
    }

    @ViewBuilder
    private var pageContent: some View {
        switch panel.route {
            case .summary:
                summary
            case .battery:
                BatteryDetailsView(
                    state: panel.batteryDetails,
                    onBack: detailBackAction,
                    onOpenBatterySettings: openBatterySettings,
                    onCopyValue: { copyValue($0) },
                    onAppear: { panel.actions.batteryDetailsAppeared() },
                    layout: panel.batteryLayout,
                    percentage: panel.store.popupSnapshot.battery.rawPercentage,
                    showsLowPowerControl: panel.batteryLayout.showsSwitch && panel.store.popupSnapshot.battery.isPresent,
                    isConnectedToPower:
                        panel.store.popupSnapshot.battery.isConnectedToPower,
                    chargeToFullNow: panel.displayedChargeToFullNowPresentation,
                    onChargeToFullNow: { panel.actions.requestChargeToFullNow() }
                )
                .background {
                    if panel.batteryLayout.showsSwitch && panel.store.popupSnapshot.battery.isPresent {
                        PanelLowPowerRefresh(store: panel.store)
                    }
                }
            case .bluetooth:
                BluetoothDetailsView(
                    controller: panel.store.bluetoothDevices,
                    radioPower: panel.store.bluetoothPower,
                    showsBatteryLevels: panel.settings.showsBluetoothBatteryLevels,
                    onBack: detailBackAction,
                    onOpenSettings: openBluetoothSettings,
                    onRequestAuthorization: requestBluetoothAuthorization,
                    onSetPower: { panel.actions.setBluetoothPower($0) },
                    onOpenPermissionSettings: openBluetoothPermissionSettings
                )
            case .wifi:
                WiFiNetworkListView(
                    state: panel.wifiDetails,
                    onBack: detailBackAction,
                    onRequestNameAccess: requestWiFiNameAccess,
                    onOpenWiFiSettings: openWiFiSettings,
                    onOpenLocationSettings: openLocationSettings,
                    onSetPower: { panel.actions.setWiFiPower($0) },
                    wifiPowerRequiresConfirmation: WiFiPowerTogglePolicy.requiresConfirmation(
                        for: panel.store.popupSnapshot.wifi.state,
                        confirmsPowerOff: panel.settings.confirmsWiFiPowerOff
                    ),
                    onRefresh: { panel.actions.refreshWiFi() },
                    onOpenSharingSettings: openSharingSettings,
                    onCopyValue: { copyValue($0) },
                    showsDetails: panel.wifiDisclosure.showsDetails,
                    showsMore: panel.wifiDisclosure.showsMore,
                    onSetShowsDetails: { panel.setWiFiShowsDetails($0) },
                    onSetShowsMore: { panel.setWiFiShowsMore($0) }
                )
            case .ethernet:
                EthernetLinkView(
                    state: panel.wiredDetails,
                    onBack: detailBackAction,
                    onOpenNetworkSettings: openNetworkSettings,
                    onOpenSharingSettings: openSharingSettings,
                    onCopyValue: { copyValue($0) }
                )
            case .inputSource:
                InputSourceListView(
                    state: panel.inputSource,
                    onBack: detailBackAction,
                    onSelect: { panel.actions.selectInputSource($0) },
                    onOpenKeyboardSettings: openKeyboardSettings
                )
            case let .hardwareDetail(kind):
                HardwareDetailView(kind: kind,
                                   hardware: panel.hardwareMonitor,
                                   onBack: detailBackAction,
                                   metricColors: panel.hardwareMonitorMetricColors,
                                   diskRingColor: panel.hardwareDiskRingColor,
                                   topApps: panel.showsHardwareTopApps ? panel.topApps : nil,
                                   downloadCapMbps: panel.settings.hardwareDownloadCapMbps,
                                   uploadCapMbps: panel.settings.hardwareUploadCapMbps,
                                   networkChartFixedScale: panel.settings.hardwareNetworkChartFixedScale,
                                   historyWindowSeconds: panel.settings.hardwareHistoryWindowSeconds,
                                   showsHeader: true)
                    // Key the detail page by its kind. The detail window is a
                    // long-lived host that only swaps `kind` when the user picks
                    // another metric card in alongside mode, so without a fresh
                    // identity SwiftUI reuses the previous page's
                    // `HardwareDetailHistoryStore` (its points, provider and
                    // series count), painting the other metric's values onto the
                    // new 0–100% axis. A distinct id forces a clean rebuild.
                    .id(kind)
        }
    }

    private var summary: some View {
        let rows = panel.settings.panelColumns.rows(panel.settings.popupSectionOrder,
                                                   visible: Set(displayedSections))
        return VStack(alignment: .leading, spacing: PanelLayout.resolvedGap(localGap)) {
            if pocket.isVisible {
                PocketCard(monitor: pocket)
                if !rows.isEmpty {
                    Divider()
                }
            }
            ForEach(rows) { row in
                let section = row.left
                if let right = row.right {
                    PanelColumnsLayout(percent: row.percent) {
                        popupSection(section).frame(maxWidth: .infinity)
                        Color.clear.allowsHitTesting(false)
                        popupSection(right).frame(maxWidth: .infinity)
                    }
                    .environment(\.pairedSection, true)
                    if row.sections.contains(.battery), let bar = panel.battery.powerInfoBar, !bar.isEmpty {
                        PowerInfoBarView(state: bar)
                    }
                } else if section == .quickActions || section == .mijia {
                    VStack(alignment: .leading, spacing: 7) {
                        if section == .quickActions ? quickTitle : terminalTitle {
                            Label(localization.string(section.titleKey), systemImage: section.systemImage)
                                .panelText(.heading)
                                .foregroundStyle(.secondary)
                        }
                        popupSection(section)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    popupSection(section)
                }

                if row != rows.last {
                    Divider()
                }
            }
        }
        // The volume device list is summary-only: keep its lifecycle tied to
        // this page so leaving for a detail route stops it, while scrolling a
        // long summary does not.
        .task(id: [
            panel.listeningModeTaskID,
            String(panel.visiblePopupSections.contains(.bluetooth)),
            String(panel.visiblePopupSections.contains(.volume))
        ]) {
            if panel.store.isPopoverVisible,
               panel.visiblePopupSections.contains(.bluetooth) || panel.visiblePopupSections.contains(.volume) {
                panel.actions.volumeListChanged()
            } else {
                panel.actions.volumeListDisappeared()
            }
        }
        .onReceive(devices.$items.map { $0.contains(where: \.enabled) }.removeDuplicates()) {
            hasTerminalDevices = $0
        }
        .onReceive(layoutMetrics.visibilityPublisher) { visible in
            signalPanelVisible = visible
            signals.present(visible && wantsSignals)
            pocket.present(visible)
        }
        .onChange(of: wantsSignals) { enabled in signals.present(enabled && signalPanelVisible) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            if RedmiVolumeReader.lanUID == nil { signals.invalidateConnection() }
            else { signals.refresh() }
        }
        .onReceive(DistributedNotificationCenter.default().publisher(
            for: Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.signalChanged"),
            object: "org.hammerspoon.Hammerspoon" as NSString
        ).debounce(for: .milliseconds(350), scheduler: RunLoop.main)) { _ in
            signals.refresh()
        }
        .onReceive(DistributedNotificationCenter.default().publisher(
            for: Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.pocketChanged"),
            object: "org.hammerspoon.Hammerspoon" as NSString
        ).debounce(for: .milliseconds(250), scheduler: RunLoop.main)) { _ in
            pocket.refresh()
        }
        .onDisappear {
            signals.present(false)
            pocket.present(false)
            panel.actions.volumeListDisappeared()
        }
    }

    @ObservedObject private var signals = SignalMonitor.shared
    @ObservedObject private var pocket = PocketMonitor.shared
    @AppStorage("signal.showScreen") private var showScreen = true
    @State private var signalPanelVisible = false
    @AppStorage("signal.items") private var signalData = Data()
    @AppStorage("signal.hide") private var hideDisconnected = true
    private final class SignalRows {
        private var source: Data?
        private var rows: [SignalItem] = []
        func read(_ data: Data) -> [SignalItem] {
            if source != data {
                source = data
                rows = SignalItem.decode(data).filter(\.enabled)
            }
            return rows
        }
    }
    @State private var signalRows = SignalRows()
    private var signalItems: [SignalItem] { signalRows.read(signalData) }
    private var wantsSignals: Bool {
        panel.displayedSummarySections.contains(.signalSources) && (!signalItems.isEmpty || showScreen)
    }

    private let devices = TerminalStore.shared
    @State private var hasTerminalDevices = !TerminalStore.shared.visible.isEmpty
    private var panelQuickActions: [QuickActionID] {
        panel.settings.quickActionIDs.filter {
            $0.availableInPanel(hasBattery: panel.store.popupSnapshot.battery.isPresent)
        }
    }

    private var displayedSections: [PopupSection] {
        panel.displayedSummarySections.filter { section in
            if section == .signalSources {
                return wantsSignals && (!hideDisconnected || signals.reading != .offline || signals.failed)
            }
            if section == .mijia { return hasTerminalDevices }
            guard section == .quickActions else { return true }
            // Drop the whole grid when the user turned every action off, or
            // when the only enabled actions cannot be backed by this Mac.
            return QuickActionTilePresentation.hasVisibleAction(
                actions: panelQuickActions,
                control: panel.store.sleepControl,
                lowPowerMode: PanelLowPowerClient.controller,
                highPowerMode: panel.store.highPowerMode,
                controlsLowPowerMode: panelQuickActions.contains(.lowPowerMode)
            )
        }
    }

    @ViewBuilder
    private func popupSection(_ section: PopupSection) -> some View {
        switch section {
        case .battery:
            BatteryStatusView(
                state: panel.battery,
                cautionColor: .yellow,
                onOpenBatteryDetails: { panel.showBatteryPage() },
                onOpenBatterySettings: openBatterySettings,
                lowPowerMode: panel.store.lowPowerMode,
                showsLowPowerToggle: false,
                highPowerMode: panel.store.highPowerMode,
                isConnectedToPower: panel.store.popupSnapshot.battery.isConnectedToPower
            )
        case .signalSources:
            SignalCard(monitor: signals, items: signalItems)
        case .mijia:
            TerminalCard(devices: devices)
        case .quickActions:
            QuickActionsCardView(
                control: panel.store.sleepControl,
                lowPowerMode: PanelLowPowerClient.controller,
                highPowerMode: panel.store.highPowerMode,
                appearance: panel.store.appearance,
                nightShift: panel.store.nightShift,
                sessionActions: panel.store.sessionActions,
                actions: panelQuickActions,
                columns: panel.settings.quickActionColumns,
                tileHeight: panel.settings.quickActionTileHeight,
                controlsLowPowerMode: panelQuickActions.contains(.lowPowerMode),
                helperIsReady: PanelPowerService.available,
                isConnectedToPower: panel.store.popupSnapshot.battery.isConnectedToPower
            )
            .background {
                if panelQuickActions.contains(.lowPowerMode) {
                    PanelLowPowerRefresh(store: panel.store)
                }
            }
        case .network:
            WiFiPowerSummaryView(panel: panel,
                state: panel.network,
                onOpenWiFiDetails: { panel.showWiFiPage(showsDetailsInitially: $0) },
                onOpenWiredDetails: { panel.showWiredPage() },
                onRequestNameAccess: requestWiFiNameAccess,
                onOpenWiFiSettings: openWiFiSettings,
                onOpenNetworkSettings: openNetworkSettings,
                onOpenLocationSettings: openLocationSettings
            )
        case .vpn:
            VPNStatusView(state: panel.vpn) { enabled in
                panel.actions.setVPNPower(enabled)
            }
        case .bluetooth:
            BluetoothStatusView(
                controller: panel.store.bluetoothDevices,
                radioPower: panel.store.bluetoothPower,
                mobileBatteryController: panel.store.mobileBattery,
                showsBatteryLevels: panel.settings.showsBluetoothBatteryLevels,
                showsAppleDevicesAndBattery: panel.settings.showsAppleDevicesAndBattery,
                nearbyBLESelections: panel.settings.nearbyBLESelections,
                trustedAppleDeviceMetadata: panel.settings.trustedAppleDeviceMetadata,
                currentTrustedAppleCandidates: panel.store.trustedAppleDeviceCandidates,
                appleDeviceLastSuccessfulIDs: panel.store.appleDeviceLastSuccessfulIDs,
                trustedDiscoveryGeneration: panel.store.trustedAppleDeviceDiscoveryGeneration,
                listOptions: panel.settings.bluetoothDeviceListOptions,
                alwaysShownDeviceIDs: panel.settings.alwaysShownBluetoothDeviceIDs ?? [],
                panelHiddenDeviceIDs: panel.settings.panelHiddenBluetoothDeviceIDs,
                showsRadioPowerControl: panel.settings.showsBluetoothPowerControl,
                showsBluetoothInStatusPanel: panel.settings.enabledPopupSections.contains(.bluetooth),
                listeningModePresentations: panel.settings.showsBluetoothListeningMode
                    ? panel.store.bluetoothListeningModes.huaweiBluetoothRowPresentations
                    : [:],
                onSelectListeningMode: { panel.actions.setListeningMode(address: $0, mode: $1) },
                onRequestAuthorization: requestBluetoothAuthorization,
                onOpenBluetoothSettings: openBluetoothSettings,
                onOpenBluetoothPermissionSettings: openBluetoothPermissionSettings,
                onSetRadioPower: { enabled in
                    panel.actions.setBluetoothPower(enabled)
                },
                onOpenDetails: { panel.showBluetoothPage() },
                layoutSnapshots: panel.layoutSnapshots,
                connectedBadgeStyle: audioRoleColors.bluetooth
            )
            .defaultAppStorage(panel.settings.defaults)
        case .volume:
            VolumeControlsSection(
                model: panel.volumeControl,
                actions: panel.actions,
                scrollTargets: scrollTargets,
                onOpenSoundSettings: openSoundSettings,
                fillColor: audioRoleColors.output.fill,
                matchesBrightnessThickness: panel.panelLevelSliderMatchesBrightnessThickness,
                selectionStyle: audioRoleColors.output
            )
        case .brightness:
            BrightnessControlsView(
                state: panel.brightness,
                actions: panel.actions,
                scrollTargets: scrollTargets
            )
            .defaultAppStorage(panel.settings.defaults)
        case .audioInput:
            AudioInputControlsView(
                state: panel.audioInput,
                actions: panel.actions,
                scrollTargets: scrollTargets,
                onOpenSoundSettings: openSoundInputSettings,
                fillColor: audioRoleColors.input.fill,
                matchesBrightnessThickness: panel.panelLevelSliderMatchesBrightnessThickness,
                selectionStyle: audioRoleColors.input
            )
        case .inputSource:
            InputSourceStatusView(
                state: panel.inputSource,
                onOpen: { panel.showInputSourcePage() },
                onOpenKeyboardSettings: openKeyboardSettings
            )
        case .hardwareMonitor:
            // Fixed compact summary: the existing four rings plus one aligned
            // four-column data row. Card metric order/colour settings still feed
            // the ring colours; the summary no longer depends on card metrics.
            HardwareMonitorSummaryView(model: panel.hardwareMonitor,
                                       metricColors: panel.hardwareMonitorMetricColors,
                                       diskColor: panel.hardwareDiskRingColor,
                                       showsRings: panel.showsHardwareRings,
                                       showsSummaryRow: panel.showsHardwareSummaryRow,
                                       onOpenHardwareDetail: { panel.showHardwareDetail($0) },
                                       ringSlots: HardwareRingSlot.allCases.filter {
                                           panel.enabledHardwareRingSlots.contains($0)
                                       },
                                       memoryRingDisplayMode: panel.memoryRingDisplayMode,
                                       ssdRingDisplayMode: panel.ssdRingDisplayMode,
                                       ssdIncludeExternalInPercent: panel.hardwareSSDIncludeExternalInPercent,
                                       ssdSelectedExternalPaths: panel.hardwareSSDExternalVolumePaths,
                                       cpuRingCenterContent: panel.cpuRingCenterContent,
                                       gpuRingCenterContent: panel.gpuRingCenterContent,
                                       hardwareTemperatureMonitoringEnabled: panel.hardwareTemperatureMonitoringEnabled,
                                       hardwareRingSplitGapProgress: panel.hardwareRingSplitGapProgress,
                                       summaryMetrics: panel.enabledHardwareSummaryMetrics,
                                       speedUnitStyle: panel.hardwareSpeedUnitStyle)
        }
    }

    private func copyValue(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }
}

private struct WiFiPowerSummaryView: View {
    private struct Controls: Equatable {
        let radio: WiFiState
        let changing, failed, enabled, confirm: Bool
    }

    private let store: SystemStatusStore
    private let settings: SettingsStore
    @State private var controls: Controls
    let state: PanelSummaryState
    let onOpenWiFiDetails: (Bool) -> Void
    let onOpenWiredDetails: () -> Void
    let onRequestNameAccess: () -> Void
    let onOpenWiFiSettings: () -> Void
    let onOpenNetworkSettings: () -> Void
    let onOpenLocationSettings: () -> Void

    init(panel: StatusPanelViewModel, state: PanelSummaryState, onOpenWiFiDetails: @escaping (Bool) -> Void, onOpenWiredDetails: @escaping () -> Void, onRequestNameAccess: @escaping () -> Void, onOpenWiFiSettings: @escaping () -> Void, onOpenNetworkSettings: @escaping () -> Void, onOpenLocationSettings: @escaping () -> Void) {
        self.settings = panel.settings
        _controls = State(initialValue: Controls(
            radio: panel.store.popupSnapshot.wifi.state, changing: panel.store.wifiPowerIsChanging,
            failed: panel.store.wifiPowerFailed, enabled: panel.settings.showsWiFiPowerControl,
            confirm: panel.settings.confirmsWiFiPowerOff))
        self.store = panel.store
        self.state = state
        self.onOpenWiFiDetails = onOpenWiFiDetails
        self.onOpenWiredDetails = onOpenWiredDetails
        self.onRequestNameAccess = onRequestNameAccess
        self.onOpenWiFiSettings = onOpenWiFiSettings
        self.onOpenNetworkSettings = onOpenNetworkSettings
        self.onOpenLocationSettings = onOpenLocationSettings
    }

    var body: some View {
        NetworkStatusView(
            showsWiFiPowerControl: WiFiPowerControlVisibility.showsSummaryToggle(
                state: controls.radio,
                isEnabled: controls.enabled
            ),
            wifiPowerIsOn: WiFiPowerControlVisibility.isRadioOn(state: controls.radio),
            wifiPowerCanSet: !controls.changing,
            wifiPowerRequiresConfirmation: WiFiPowerTogglePolicy.requiresConfirmation(
                for: controls.radio,
                confirmsPowerOff: controls.confirm
            ),
            wifiPowerFailed: controls.failed,
            onSetWiFiPower: { store.setWiFiPower($0) },
            state: state, onOpenWiFiDetails: onOpenWiFiDetails, onOpenWiredDetails: onOpenWiredDetails,
            onRequestNameAccess: onRequestNameAccess, onOpenWiFiSettings: onOpenWiFiSettings,
            onOpenNetworkSettings: onOpenNetworkSettings, onOpenLocationSettings: onOpenLocationSettings
        )
        .onReceive(Publishers.CombineLatest3(
            store.$popupSnapshot.map(\.wifi.state).removeDuplicates(),
            Publishers.CombineLatest(store.$wifiPowerIsChanging, store.$wifiPowerFailed),
            Publishers.CombineLatest(settings.$showsWiFiPowerControl, settings.$confirmsWiFiPowerOff)
        ).map { radio, operation, preferences in
            Controls(radio: radio, changing: operation.0, failed: operation.1,
                     enabled: preferences.0, confirm: preferences.1)
        }.removeDuplicates()) { next in
            if controls != next { controls = next }
        }
    }
}
