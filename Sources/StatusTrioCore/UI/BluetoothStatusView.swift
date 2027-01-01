import AppKit
import SwiftUI

enum BluetoothSummaryAction: CaseIterable, Equatable {
    case refresh
    case settings
}

enum BluetoothSummaryActionAvailability {
    static func isRefreshEnabled(
        availability: BluetoothAvailability,
        radioPowerIsChanging: Bool
    ) -> Bool {
        availability == .available && !radioPowerIsChanging
    }

    static func refreshAction(
        refreshDevices: @escaping () -> Void,
        refreshMobileBatteries: @escaping () -> Void
    ) -> () -> Void {
        {
            refreshDevices()
            refreshMobileBatteries()
        }
    }
}

/// The Bluetooth summary row. It reports live device state — a permission
/// request while the grant is undecided, then the states only the row can
/// explain — and lists available device readings under it. A connected device is marked
/// the way the volume output list marks the device in use, and a device the
/// report carries a level for shows it.
///
struct BluetoothStatusView: View {
    @ObservedObject var controller: BluetoothDeviceController
    @ObservedObject var radioPower: BluetoothRadioPowerController
    @ObservedObject var mobileBatteryController: MobileBatteryController
    @EnvironmentObject private var localization: Localization
    @AppStorage(AudioCenterIcons.storageKey) private var audioCenterIconsData: Data?
    let showsBatteryLevels: Bool
    var showsAppleDevicesAndBattery = false
    var nearbyBLESelections: [NearbyBLEDeviceSelection] = []
    var trustedAppleDeviceMetadata: [AppleDeviceCandidate] = []
    var currentTrustedAppleCandidates: [AppleDeviceCandidate] = []
    var appleDeviceLastSuccessfulIDs: Set<AppleDeviceID>? = nil
    var trustedDiscoveryGeneration: UInt64 = 0
    var listOptions: BluetoothDeviceListOptions = .standard
    var alwaysShownDeviceIDs: Set<String> = []
    var panelHiddenDeviceIDs: Set<String> = []
    var showsRadioPowerControl = true
    var showsBluetoothInStatusPanel = true
    var listeningModePresentations: [String: BluetoothListeningModePresentation] = [:]
    var onSelectListeningMode: (String, BluetoothListeningMode) -> Void = { _, _ in }
    let onRequestAuthorization: () -> Void
    let onOpenBluetoothSettings: () -> Void
    let onOpenBluetoothPermissionSettings: () -> Void
    let onSetRadioPower: (Bool) -> Void
    /// Layout snapshots let the section draw a cache-sized skeleton while the
    /// controller re-reads its devices after the panel reopens.
    var onOpenDetails: (() -> Void)? = nil
    @AppStorage(BluetoothPinnedDevice.secondPreference) private var secondPin = ""
    @AppStorage("local.panel.pinAlias1") private var firstAlias = ""
    @AppStorage("local.panel.pinAlias2") private var secondAlias = ""
    @AppStorage(BluetoothPinnedDevice.preference) private var pinnedDeviceRaw = ""
    var layoutSnapshots: PanelListLayoutSnapshotStore = PanelListLayoutSnapshotStore()
    var connectedBadgeStyle: PanelAudioRoleColorStyle? = nil

    @State private var visibleTrustedAppleIDs = Set<AppleDeviceID>()
    @State private var visibleNearbyBLEIDs = Set<UUID>()
    @State private var confirmingPowerOff = false

    private var unhiddenListOptions: BluetoothDeviceListOptions {
        BluetoothDeviceListOptions(
            showsList: listOptions.showsList,
            maxVisibleDevices: listOptions.maxVisibleDevices,
            order: listOptions.order,
            hidesGhostDevices: listOptions.hidesGhostDevices,
            revealedGhostDeviceAddresses: listOptions.revealedGhostDeviceAddresses
        )
    }

    /// Whether the section is in the window between reopening and its first
    /// completed device read. Only then is a cached skeleton shown; a genuinely
    /// empty or unavailable radio must not keep a stale skeleton on screen.
    private var isWaitingForFirstDeviceRead: Bool {
        guard !controller.hasLoadedDevices else { return false }
        switch controller.availability {
        case .idle, .initializing, .available:
            return true
        case .authorizationNotDetermined, .authorizationDenied, .authorizationRestricted,
             .poweredOff, .unavailable, .failed:
            return false
        }
    }

    /// Whether the Bluetooth radio is confirmed off. When it is, the cached
    /// device rows no longer represent anything live — monitoring is suspended
    /// and no read will overwrite them until the radio turns back on — so the
    /// list must not draw last-known devices (with their stale connected
    /// markers) as if the radio were available.
    private var isRadioOff: Bool {
        radioPower.power == .off
    }

    /// Whether the previous read's devices are standing in for the incoming one.
    /// This shows real names at once while the OS read runs; the list keeps the
    /// cached rows until the fresh result lands. The decision lives in
    /// `BluetoothDeviceListPresentation` so it can be unit-tested, including the
    /// rule that a failed read must not paint stale rows as live (#330).
    private var isShowingCachedDevices: Bool {
        BluetoothDeviceListPresentation.showsCachedDevices(
            availability: controller.availability,
            isRadioOff: isRadioOff,
            showsList: listOptions.showsList,
            hasLoadedDevices: controller.hasLoadedDevices,
            devices: controller.devices,
            cachedDevices: controller.cachedDevices
        )
    }

    private var displayedDevices: [BluetoothDevice] {
        // With the radio off the in-memory cache is the last list we actually
        // read. It stays on screen, dimmed and read-only, so the devices are
        // still recognisable without being mistaken for live connections.
        if isRadioOff { return controller.cachedDevices }
        return isShowingCachedDevices ? controller.cachedDevices : controller.devices
    }

    /// Cached rows only need to read as a normal available list while loading;
    /// the real availability still decides any explained state once a read lands.
    private var effectiveAvailability: BluetoothAvailability {
        if isRadioOff { return .poweredOff }
        return isShowingCachedDevices ? .available : controller.availability
    }

    /// Connected AirPods keep their two-line height while the battery is read.
    /// Connected AirPods keep their two-line height from the first cached paint
    /// until the first real battery read lands, so the row never collapses to a
    /// single line and grows back when the level arrives.
    private var batteryPlaceholderAddresses: Set<String> {
        guard !isRadioOff else { return [] }
        guard showsBatteryLevels else { return [] }
        guard isShowingCachedDevices || !controller.hasCompletedBatteryRead else { return [] }
        return Set(
            displayedDevices
                .filter { device in
                    guard device.isConnected,
                          device.airPodsModel != nil
                            || device.name.localizedCaseInsensitiveContains("airpods")
                    else { return false }
                    return controller.displayableBatteryLevels[
                        BluetoothBatteryReader.normalizedAddress(device.id)
                    ] == nil
                }
                .map { BluetoothBatteryReader.normalizedAddress($0.id) }
        )
    }

    private var bluetoothListIsLoading: Bool {
        guard !isRadioOff else { return false }
        return listOptions.showsList && !isShowingCachedDevices && isWaitingForFirstDeviceRead
    }

    /// The nearby rows are persisted readings, kept across scans so a missed
    /// scan does not flicker a row away. That retention only applies while the
    /// app can still read Bluetooth: under an authorization prompt or with
    /// Bluetooth off, a cached level would claim a live status the app cannot
    /// corroborate.
    private var visibleNearbyBLESelections: [NearbyBLEDeviceSelection] {
        NearbyBLEDeviceCatalog.revealedSelections(
            nearbyBLESelections,
            enabled: showsAppleDevicesAndBattery,
            availability: controller.availability
        )
    }

    private var sourceRowsForAliasHiding: [BluetoothDevice] {
        let options = unhiddenListOptions
        let trustedCandidates = showsAppleDevicesAndBattery
            ? AppleDeviceCatalog.candidates(trusted: trustedAppleDeviceMetadata)
            : []
        let trustedRows = AppleDeviceCatalog.projection(
            candidates: trustedCandidates,
            trustedSnapshots: showsAppleDevicesAndBattery && showsMobileBatteryFeature
                ? mobileBatteryController.snapshots
                : [],
            options: options
        ).rows.map(\.device)
        let nearbyRows = NearbyBLEDeviceCatalog.panelRows(
            selections: visibleNearbyBLESelections,
            readings: controller.nearbyBatteryDevices,
            failures: controller.nearbyBLEReadFailures,
            options: options,
            now: Date(),
            batteryLevelsEnabled: showsBatteryLevels
        ).map(\.device)
        return trustedRows + nearbyRows
    }

    private var effectiveListOptions: BluetoothDeviceListOptions {
        BluetoothDeviceListPresentation.expandingHiddenAliases(
            in: listOptions,
            among: sourceRowsForAliasHiding
        )
    }

    private var resolvesRadioPowerControl: Bool {
        BluetoothPowerControlVisibility.showsPanelControl(
            authorization: controller.authorization,
            showsInStatusPanel: showsBluetoothInStatusPanel,
            isEnabled: showsRadioPowerControl
        )
    }

    private var appleProjection: AppleDeviceCatalog.Projection {
        let candidates = showsAppleDevicesAndBattery
            ? AppleDeviceCatalog.currentCandidates(
                history: trustedAppleDeviceMetadata,
                discovered: currentTrustedAppleCandidates,
                lastSuccessfulIDs: appleDeviceLastSuccessfulIDs,
                trustedSnapshots: showsMobileBatteryFeature ? mobileBatteryController.snapshots : [],
                now: Date()
            )
            : []
        let knownIDs = Set(candidates.map(\.id))
        let failures = Set(mobileBatteryController.failures.compactMap { failure -> AppleDeviceID? in
            guard let deviceID = failure.deviceID else { return nil }
            let match = candidates.first { candidate in
                switch candidate.id {
                case let .trustedDevice(id): id == deviceID
                case let .trustedWatch(_, id): id == deviceID
                case .ble: false
                }
            }?.id
            return match.flatMap { knownIDs.contains($0) ? $0 : nil }
        })
        return AppleDeviceCatalog.projection(
            candidates: candidates,
            trustedSnapshots: showsAppleDevicesAndBattery && showsMobileBatteryFeature ? mobileBatteryController.snapshots : [],
            failures: showsMobileBatteryFeature ? failures : [],
            options: effectiveListOptions
        )
    }

    @AppStorage("local.panel.batteryColor") private var colorLevels = true
    var body: some View {
        let appleProjection = appleProjection
        let appleRows = appleProjection.rows.filter {
            let key = BluetoothDeviceIdentity.preferenceKey($0.device.id)
            return !panelHiddenDeviceIDs.contains(key) && ($0.device.isConnected || alwaysShownDeviceIDs.contains(key))
        }
        let nearbyRows = NearbyBLEDeviceCatalog.panelRows(
            selections: visibleNearbyBLESelections,
            readings: controller.nearbyBatteryDevices,
            failures: controller.nearbyBLEReadFailures, options: effectiveListOptions, now: Date(),
            batteryLevelsEnabled: showsBatteryLevels
        ).filter {
            let key = BluetoothDeviceIdentity.preferenceKey($0.device.id)
            return !panelHiddenDeviceIDs.contains(key) && ($0.device.isConnected || alwaysShownDeviceIDs.contains(key))
        }
        let quickDevices = displayedDevices
        let hasQuickDevices = BluetoothDeviceListPresentation.sharedDisplayRows(
            quickDevices.filter { !$0.isUnpairedGhost }
        ).contains {
            BluetoothDeviceListPresentation.isQuickAccessRow($0, alwaysShownIDs: alwaysShownDeviceIDs, hiddenIDs: panelHiddenDeviceIDs)
        }
        let bluetoothPlaceholder = bluetoothListIsLoading
            ? layoutSnapshots.snapshot(for: .bluetooth)
            : nil
        let showsBluetoothSkeleton = !isShowingCachedDevices && (bluetoothPlaceholder?.rowCount ?? 0) > 0

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: PanelSummaryActionMetrics.actionSpacing) {
                let powerPresentation = BluetoothRadioPowerPresentation.make(
                    power: radioPower.power,
                    isChanging: radioPower.isChanging,
                    failure: radioPower.failure,
                    localization: localization
                )
                let showsPowerToggle = resolvesRadioPowerControl && powerPresentation.showsToggle
                let inlineArrow = onOpenDetails != nil && summaryPresentation.rowAction == nil
                HStack(alignment: .center, spacing: BluetoothPanelMetrics.iconTextSpacing) {
                    if showsPowerToggle {
                        radioPowerToggle(presentation: powerPresentation)
                    } else {
                        BluetoothIcon(size: BluetoothPanelMetrics.iconColumnWidth)
                            .foregroundStyle(titleIconColor)
                            .accessibilityHidden(true)
                    }
                    titleBlock(inlineArrow: inlineArrow)
                }
                ForEach(BluetoothSummaryAction.allCases, id: \.self) { action in
                    switch action {
                    case .refresh:
                        if let onOpenDetails {
                            if !inlineArrow {
                                Button(action: onOpenDetails) {
                                    PanelActionGlyph(systemName: "chevron.right", font: .caption.weight(.semibold),
                                                     size: PanelSummaryActionMetrics.actionSlot)
                                }
                                .panelGlyphFeedback()
                                .foregroundStyle(.tertiary)
                                .accessibilityLabel(localization.string(.bluetoothTitle))
                            }
                        } else {
                            refreshButton
                        }
                    case .settings:
                        if onOpenDetails == nil { settingsButton }
                    }
                }
            }

            if listOptions.showsList && (
                ((effectiveAvailability == .available || isRadioOff) && hasQuickDevices)
                    || !appleRows.isEmpty || !nearbyRows.isEmpty || showsBluetoothSkeleton
            ) {
                if showsBluetoothSkeleton, let bluetoothPlaceholder {
                    VStack(spacing: 2) {
                        PanelListSkeleton(
                            rowHeights: bluetoothPlaceholder.rowHeights.map { CGFloat($0) },
                            twoLineThreshold: 30
                        )
                        // Match the real list's scroll bound so a long list cannot
                        // reserve more height than the real, scrollable one draws.
                        .frame(maxHeight: BluetoothDeviceList.maximumRowsHeight, alignment: .top)
                        .clipped()
                        if bluetoothPlaceholder.hasExpansionButton {
                            PanelDeviceListExpansionPlaceholder(
                                expandLabel: localization.string(.bluetoothListExpand),
                                collapseLabel: localization.string(.bluetoothListCollapse)
                            )
                        }
                    }
                } else {
                    BluetoothDeviceList(
                        devices: quickDevices,
                        batteryLevels: rowBatteryLevels,
                        orderingBatteryLevels: controller.orderingBatteryLevels,
                        nearbyReadingsByID: Dictionary(controller.nearbyBatteryDevices.map { ($0.id, $0) }, uniquingKeysWith: { old, new in
                            new.lastUpdated >= old.lastUpdated ? new : old
                        }),
                        mobileMetadataByDeviceID: appleProjection.mobileMetadataByDeviceID,
                        nearbyRows: nearbyRows,
                        onVisibleNearbyIDsChanged: { ids in
                            visibleNearbyBLEIDs = ids
                            updateReadAuthorization(readAuthorizationSnapshot)
                        },
                        appleRows: appleRows,
                        onVisibleAppleIDsChanged: { ids in
                            visibleTrustedAppleIDs = ids
                            updateReadAuthorization(readAuthorizationSnapshot)
                        },
                        actionStates: controller.deviceActionStates,
                        confirmingAddress: controller.pendingDisconnectConfirmation,
                        options: unhiddenListOptions,
                        alwaysShownDeviceIDs: alwaysShownDeviceIDs,
                        panelHiddenDeviceIDs: panelHiddenDeviceIDs,
                        listeningModePresentations: listeningModePresentations,
                        onSelectListeningMode: onSelectListeningMode,
                        onPerformAction: { controller.performDeviceAction(for: $0) },
                        onRequestDisconnect: { controller.requestDisconnectConfirmation(for: $0) },
                        onCancelDisconnect: { controller.cancelDisconnectConfirmation() },
                        layoutSnapshots: layoutSnapshots,
                        recordsLayoutSnapshot: controller.hasLoadedDevices,
                        batteryPlaceholderAddresses: batteryPlaceholderAddresses,
                        connectedBadgeStyle: connectedBadgeStyle,
                        isDimmed: isRadioOff
                    )

                    if controller.batteryLevelsReadFailed {
                        // The list is where the levels are, so this is where a report
                        // that could not be read is reported: one line for the whole
                        // list, never a placeholder on every row.
                        Text(localization.string(.bluetoothBatteryUnavailable))
                            .panelText(.note)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let message = mobileFailureMessage {
                Text(localization.string(message))
                    .panelText(.note)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            controller.holdVisibleSurface(BluetoothDeviceController.bluetoothSummarySurfaceToken)
        }
        .task(id: batteryReadTaskID) {
            // Reading levels launches system_profiler, so the claim is held only
            // while the summary actually wants them. The row stays on screen
            // while the setting changes, so the release has to happen here and
            // not only in `onDisappear`: otherwise switching the setting off
            // leaves the read running and the level it published on screen until
            // the row disappears and comes back. A claim rather than a toggle
            guard showsBatteryLevels, summaryPresentation.hasConnectedDevices else {
                controller.releaseBatteryLevels(Self.summaryBatteryLevelsToken)
                return
            }
            controller.requestBatteryLevels(Self.summaryBatteryLevelsToken)
        }
        .task(id: resolvesRadioPowerControl) {
            guard resolvesRadioPowerControl else { return }
            radioPower.refresh()
        }
        .task(id: mobileBatteryClaimTaskID) {
            guard showsMobileBatteryFeature else {
                mobileBatteryController.release(Self.mobileBatteryToken)
                return
            }
            mobileBatteryController.request(Self.mobileBatteryToken)
        }
        .task(id: currentTrustedAppleGeneration) {
            mobileBatteryController.setAuthorizedDeviceIDs([])
        }
        .onChange(of: readAuthorizationSnapshot) { snapshot in
            updateReadAuthorization(snapshot)
        }
        .onDisappear {
            controller.setVisibleNearbyBLEDevices([], for: "bluetooth.summary.ble")
            controller.releaseVisibleSurface(BluetoothDeviceController.bluetoothSummarySurfaceToken)
            controller.releaseBatteryLevels(Self.summaryBatteryLevelsToken)
            mobileBatteryController.release(
                Self.mobileBatteryToken,
                keepingResults: showsMobileBatteryFeature
            )
            mobileBatteryController.setAuthorizedDeviceIDs([])
        }
        .alert(
            localization.string(.bluetoothPowerOffConfirmTitle),
            isPresented: $confirmingPowerOff
        ) {
            Button(localization.string(.commonCancel), role: .cancel) {}
            Button(localization.string(.bluetoothPowerOffConfirmAction), role: .destructive) {
                onSetRadioPower(false)
            }
        } message: {
            Text(localization.string(.bluetoothPowerOffConfirmMessage))
        }
    }

    private var refreshButton: some View {
        Button(action: BluetoothSummaryActionAvailability.refreshAction(
            refreshDevices: { controller.refreshFromUser() },
            refreshMobileBatteries: { mobileBatteryController.refresh() }
        )) {
            PanelActionGlyph(systemName: "arrow.clockwise", size: PanelSummaryActionMetrics.actionSlot)
        }
        .panelGlyphFeedback()
        .foregroundStyle(.secondary)
        .disabled(!BluetoothSummaryActionAvailability.isRefreshEnabled(
            availability: controller.availability,
            radioPowerIsChanging: radioPower.isChanging
        ))
        .help(localization.string(.bluetoothRefresh))
        .accessibilityLabel(localization.string(.bluetoothRefresh))
    }

    private var settingsButton: some View {
        Button(action: onOpenBluetoothSettings) {
            PanelActionGlyph(systemName: "gearshape", size: PanelSummaryActionMetrics.actionSlot)
        }
        .labelStyle(.iconOnly)
        .panelGlyphFeedback()
        .foregroundStyle(.secondary)
        .help(localization.string(.bluetoothActionOpenSettings))
        .accessibilityLabel(localization.string(.bluetoothActionOpenSettings))
    }

    private func radioPowerToggle(
        presentation: BluetoothRadioPowerPresentation
    ) -> some View {
        Button {
            let enabled = !presentation.isOn
            if !enabled && BluetoothRadioPowerPolicy.requiresConfirmation(
                beforeTurningOff: controller.devices
            ) {
                confirmingPowerOff = true
            } else {
                onSetRadioPower(enabled)
            }
        } label: {
            BluetoothIcon(size: BluetoothPanelMetrics.iconColumnWidth)
                .foregroundStyle(powerIconColor(for: presentation.iconState))
        }
        .panelGlyphFeedback()
        .foregroundStyle(powerIconColor(for: presentation.iconState))
        .disabled(!presentation.toggleEnabled)
        .help(
            localization.string(
                presentation.isOn ? .bluetoothPowerTurnOff : .bluetoothPowerTurnOn
            )
        )
        .accessibilityLabel(
            localization.string(
                presentation.isOn ? .bluetoothPowerTurnOff : .bluetoothPowerTurnOn
            )
        )
        .accessibilityValue(presentation.accessibilityValue)
    }

    private func powerIconColor(for state: BluetoothRadioPowerIconState) -> Color {
        switch state {
        case .on:
            .accentColor
        case .off:
            .secondary
        case .unknown, .unavailable:
            .secondary.opacity(0.65)
        }
    }

    /// Permission actions take priority over opening the details page.
    @ViewBuilder
    private func titleBlock(inlineArrow: Bool) -> some View {
        if let action = summaryPresentation.rowAction {
            Button(action: { perform(action) }) { titleContent }
                .buttonStyle(PanelRowStyle())
                .accessibilityLabel(rowAccessibilityLabel)
        } else if let onOpenDetails {
            Button(action: onOpenDetails) { titleContent.panelDestination(inlineArrow) }
                .buttonStyle(PanelRowStyle())
                .accessibilityLabel(rowAccessibilityLabel)
        } else {
            titleContent
                .accessibilityElement(children: .combine)
                .accessibilityLabel(rowAccessibilityLabel)
        }
    }

    private var titleContent: some View {
        HStack(spacing: BluetoothPanelMetrics.iconTextSpacing) {
            if summaryPresentation.rowAction != nil || isRadioOff || effectiveAvailability == .failed
                || effectiveAvailability == .authorizationRestricted || effectiveAvailability == .unavailable {
                subtitle
            } else if pins.isEmpty {
                Text(localization.string(.bluetoothTitle)).panelText(.name)
            } else {
                ForEach(pins, id: \.id) { pin in
                    HStack(spacing: PanelLayout.gap / 2) {
                        if let device = pin.device {
                            AudioOutputDeviceIconView(
                                source: AudioDeviceIconSourceResolver.source(
                                    for: device,
                                    audioCenterIcons: AudioCenterIcons.decode(from: audioCenterIconsData)
                                )
                            )
                                .frame(width: BluetoothPanelMetrics.iconColumnWidth, height: BluetoothPanelMetrics.iconColumnWidth)
                                .foregroundStyle(pin.connected ? Color.accentColor : Color.secondary)
                        }
                        Text(pin.name).lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(pin.connected ? Color.primary : Color.secondary)
                        if let level = pin.level {
                            BluetoothBatteryLevelText.percentage(level, enabled: colorLevels)
                                .foregroundStyle(.secondary).fixedSize()
                        } else if !pin.connected {
                            Text(pin.status).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                        }
                    }
                    .panelText(.note)
                    .help(pin.description)
                }
            }
            Spacer()
        }
        .frame(minHeight: PanelSummaryActionMetrics.hitTarget)
        .contentShape(Rectangle())
    }

    /// The title glyph follows the Wi-Fi row's tint (#352): system ink while
    /// the radio is on, secondary ink when it is off or its state is unknown.
    private var titleIconColor: Color {
        BluetoothTitleTintResolver.tint(for: radioPower.power).color()
    }

    private func perform(_ action: BluetoothSummaryRowAction) {
        switch action {
        case .requestAuthorization:
            onRequestAuthorization()
        case .openPermissionSettings:
            onOpenBluetoothPermissionSettings()
        }
    }

    private static let summaryBatteryLevelsToken = "bluetooth.summary"
    private static let mobileBatteryToken = "bluetooth.summary.mobileBatteryDevices"

    private var mobileBatteryClaimTaskID: String {
        "\(showsBatteryLevels)-\(showsAppleDevicesAndBattery)-\(listOptions.showsList)"
    }

    private var currentTrustedAppleGeneration: UInt64 {
        showsAppleDevicesAndBattery ? trustedDiscoveryGeneration : 0
    }

    private var readAuthorizationSnapshot: BluetoothSummaryReadAuthorizationSnapshot {
        BluetoothSummaryReadAuthorizationSnapshot(
            showsBatteryLevels: showsBatteryLevels,
            showsAppleDevicesAndBattery: showsAppleDevicesAndBattery,
            showsList: listOptions.showsList,
            currentTrustedAppleCandidates: currentTrustedAppleCandidates
        )
    }

    private func updateReadAuthorization(_ snapshot: BluetoothSummaryReadAuthorizationSnapshot) {
        mobileBatteryController.setAuthorizedDeviceIDs(
            snapshot.showsMobileBatteryFeature
                ? BluetoothVisibilityAuthorization.trustedIDs(
                    visibleIDs: visibleTrustedAppleIDs,
                    currentCandidates: snapshot.currentTrustedAppleCandidates
                )
                : []
        )
        controller.setVisibleNearbyBLEDevices(
            BluetoothVisibilityAuthorization.nearbyIDs(
                visibleIDs: visibleNearbyBLEIDs,
                showsBatteryLevels: snapshot.showsBatteryLevels,
                showsAppleDevicesAndBattery: snapshot.showsAppleDevicesAndBattery,
                showsList: snapshot.showsList
            ),
            for: "bluetooth.summary.ble"
        )
    }

    private var showsMobileBatteryFeature: Bool {
        showsBatteryLevels && showsAppleDevicesAndBattery && listOptions.showsList
    }

    private var mobileFailureMessage: LocalizationKey? {
        MobileBatteryFailurePresentation.message(
            isEnabled: showsMobileBatteryFeature,
            snapshots: mobileBatteryController.snapshots,
            failures: mobileBatteryController.failures,
            isRefreshing: mobileBatteryController.isRefreshing
        )
    }

    private var hidesSubtitle: Bool {
        // Bluetooth off: let the row explain "powered off" instead of hiding the
        // subtitle (and never treat the suspended, reset controller as "loading").
        if isRadioOff { return false }
        // Until the first device read completes, say nothing: claiming "no
        // connected devices" while the list is still loading is a wrong, taller
        // line that disappears once the real rows arrive, which jitters the panel.
        if isWaitingForFirstDeviceRead { return true }
        return BluetoothPanelListVisibility.hidesRowSubtitle(
            availability: effectiveAvailability,
            devices: displayedDevices,
            options: unhiddenListOptions
        )
    }

    /// The task re-runs when the level setting or one of the device names
    /// changes. The name also covers an AirPods swapping to another device at
    /// the same address.
    private var batteryReadTaskID: String {
        let names = BluetoothDevicePresentation.grouped(displayedDevices).connected
            .map(\.name)
            .joined(separator: "、")
        // Include the load/availability so the claim is (re)issued once the fresh
        // read lands. Cached rows can request it earlier while the radio is still
        // initializing, when the read is skipped; without this the name-only id
        // would not change on the real result and the levels would never load.
        return "\(showsBatteryLevels)-\(controller.hasLoadedDevices)-\(controller.availability)-\(names)"
    }

    /// The levels the rows draw. The setting is a display policy, not a data
    /// policy: the controller keeps the last reading in memory so a reopen does
    /// not wait on a read, and switching it off empties the rows here.
    private var rowBatteryLevels: [String: BluetoothBatteryLevel] {
        // With the radio off these are the last-known rows: their levels would
        // be stale, so the dimmed snapshot lists names and badges only.
        guard showsBatteryLevels, !isRadioOff else { return [:] }
        return controller.displayableBatteryLevels.merging(
            appleProjection.batteryLevels,
            uniquingKeysWith: { _, apple in apple }
        )
    }

    private var summaryPresentation: BluetoothSummary {
        BluetoothSummary.presentation(
            availability: effectiveAvailability,
            devices: displayedDevices,
            batteryLevels: rowBatteryLevels
        )
    }

    /// The list carries the connected names, so the label that would repeat them
    /// is dropped for the same reason the visible subtitle is: every row below is
    /// already its own combined accessibility element, and announcing the names
    /// twice makes VoiceOver read each device twice. The decision stays inside
    /// the one tested rule.
    private var pins: [BluetoothPanelPin] {
        BluetoothPanelPin.resolve([(pinnedDeviceRaw, firstAlias), (secondPin, secondAlias)],
            devices: controller.devices, levels: rowBatteryLevels,
            live: controller.hasLoadedDevices && effectiveAvailability == .available,
            localization: localization)
    }

    private var rowAccessibilityLabel: String {
        if !pins.isEmpty, summaryPresentation.rowAction == nil, !isRadioOff, effectiveAvailability == .available {
            return pins.map(\.description).joined(separator: ", ")
        }
        guard !hidesSubtitle else { return localization.string(.bluetoothTitle) }
        return "\(localization.string(.bluetoothTitle)), \(accessibilitySummary)"
    }

    private var accessibilitySummary: String {
        switch summaryPresentation {
        case .requestAuthorization:
            return localization.string(.bluetoothAuthorizationNotDetermined)
        default:
            return summaryText
        }
    }

    @ViewBuilder
    private var subtitle: some View {
        if case .requestAuthorization = summaryPresentation {
            actionLabel(.bluetoothActionRequestAuthorization, action: onRequestAuthorization)
        } else if case .authorizationDenied = summaryPresentation {
            // The row itself performs this, the way the Wi-Fi row's subtitle does
            // for location; the line reads as what tapping does rather than as a
            // statement of fact, and a refused grant is the one state the user can
            // act on from here.
            actionLabel(
                .bluetoothActionOpenPermissionSettings,
                action: onOpenBluetoothPermissionSettings
            )
        } else if hidesSubtitle {
            EmptyView()
        } else if let segments = summaryPresentation.deviceSegments {
            // The same pieces the device rows draw, so the charging case is one
            // glyph on both surfaces rather than a glyph here and a word there.
            // Every other state is one sentence of localized text.
            BluetoothBatteryLevelText.drawn(segments, colorLevels: colorLevels)
                .panelText(.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        } else {
            Text(summaryText)
                .panelText(.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func actionLabel(
        _ key: LocalizationKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(localization.string(key), action: action)
            .buttonStyle(PanelRowStyle())
            .panelText(.note)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var summaryText: String {
        let radioPresentation = BluetoothRadioPowerPresentation.make(
            power: radioPower.power,
            isChanging: radioPower.isChanging,
            failure: radioPower.failure,
            localization: localization
        )
        if let failureText = radioPresentation.subtitle {
            return failureText
        }
        switch summaryPresentation {
        case .requestAuthorization:
            return localization.string(.bluetoothAuthorizationNotDetermined)
        case .initializing:
            return localization.string(.bluetoothInitializing)
        case .authorizationDenied:
            return localization.string(.bluetoothActionOpenPermissionSettings)
        case .authorizationRestricted:
            return localization.string(.bluetoothAuthorizationRestricted)
        case .poweredOff:
            return localization.string(.bluetoothOff)
        case .unavailable:
            return localization.string(.bluetoothUnavailable)
        case .readFailed:
            return localization.string(.bluetoothReadFailed)
        case .noConnectedDevices:
            return localization.string(.bluetoothNoConnectedDevices)
        case .devices:
            // The device line is drawn from its pieces; this is its text form,
            // which is what the accessibility label above reads.
            return summaryPresentation.deviceNames ?? ""
        }
    }
}
