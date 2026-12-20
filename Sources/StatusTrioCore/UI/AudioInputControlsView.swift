import SwiftUI

/// Holds an edit until the readback acknowledges that exact scalar request.
struct AudioInputVolumeDraft {
    private(set) var value = 0.0
    private(set) var isEditing = false
    private var latestSystemScalar: Double?
    private var lastSubmittedValue: Double?
    private var pendingRequestID: UUID?
    private var selectedDeviceIdentity: PanelAudioInputIdentity?

    mutating func receiveSystemScalar(_ scalar: Double?) {
        latestSystemScalar = scalar
        pendingRequestID = nil
        guard !isEditing else { return }
        value = Self.displayValue(for: scalar)
    }

    mutating func setEditing(_ editing: Bool) {
        isEditing = editing
        if !editing, pendingRequestID == nil {
            value = Self.displayValue(for: latestSystemScalar)
        }
    }

    mutating func setSliderValue(
        _ newValue: Double,
        systemScalar: Double?,
        onScalarChange: (Double, UUID) -> Void
    ) {
        guard isEditing, newValue.isFinite,
              let systemScalar, systemScalar.isFinite,
              (0...1).contains(systemScalar) else { return }
        value = min(1, max(0, newValue))
        let previousValue = pendingRequestID != nil ? lastSubmittedValue ?? systemScalar : systemScalar
        guard abs(value - previousValue) >= 0.0005 else { return }
        lastSubmittedValue = value
        let requestID = UUID()
        pendingRequestID = requestID
        onScalarChange(value, requestID)
    }

    mutating func resetForDevice(_ scalar: Double?) {
        isEditing = false
        receiveSystemScalar(scalar)
    }

    mutating func receiveSystemState(
        deviceIdentity: PanelAudioInputIdentity?,
        scalar: Double?,
        canAdjust: Bool = true,
        isBusy: Bool = false,
        hasError: Bool = false,
        completedScalarRequestID: UUID? = nil
    ) {
        let deviceChanged = selectedDeviceIdentity != deviceIdentity
        let hasReadableScalar = scalar.map { $0.isFinite && (0...1).contains($0) } ?? false
        selectedDeviceIdentity = deviceIdentity
        if deviceChanged || hasError || !hasReadableScalar || (!isBusy && !canAdjust) {
            resetForDevice(scalar)
        } else if pendingRequestID == nil || pendingRequestID == completedScalarRequestID {
            receiveSystemScalar(scalar)
        }
    }

    func accessibilityValue(systemScalar: Double?, locale: Locale) -> String {
        guard let systemScalar, systemScalar.isFinite, (0...1).contains(systemScalar) else {
            return "—"
        }
        let displayedValue = isEditing || pendingRequestID != nil ? value : systemScalar
        return displayedValue.formatted(
            .percent.precision(.fractionLength(0)).locale(locale)
        )
    }

    private static func displayValue(for scalar: Double?) -> Double {
        guard let scalar, scalar.isFinite, (0...1).contains(scalar) else { return 0 }
        return scalar
    }
}

struct AudioInputControlsView: View {
    @AppStorage("local.panel.feedback") private var feedback = true
    @EnvironmentObject private var localization: Localization

    let state: AudioInputPanelState
    let actions: StatusPanelActions
    let scrollTargets: PopoverScrollTargets
    let onOpenSoundSettings: () -> Void
    var fillColor: Color = .primary
    var matchesBrightnessThickness: Bool = false
    var selectionStyle: PanelAudioRoleColorStyle = .accent

    @AppStorage("local.panel.compactInput") private var compactInput = true
    private var lockedInput: PanelAudioDeviceRow? {
        guard compactInput, state.inputLockUnavailableText == nil, state.errorText == nil,
              state.muteState != .partial else { return nil }
        return state.rows.first { $0.selected && $0.isRouteLocked && $0.showsRouteLock }
    }

    @State private var volumeDraft = AudioInputVolumeDraft()
    @State private var isDeviceListExpanded = false
    @State private var pendingRouteUnlockSwitch: PendingRouteUnlockSwitch?

    private var sliderAccessibilityValue: String {
        volumeDraft.accessibilityValue(
            systemScalar: state.scalar,
            locale: localization.resolvedLanguage.locale
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            controls
            if lockedInput == nil { deviceList }

            if let unavailableText = state.inputLockUnavailableText {
                PanelRouteLockNotice(
                    text: unavailableText,
                    help: state.inputLockUnavailableHelp,
                    unlockLabel: localization.string(.audioInputUnlock),
                    onUnlock: { actions.clearInputLock() }
                )
            }

            if let error = state.errorText {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .panelText(.note)
                    .foregroundStyle(feedback ? Color.orange : Color.secondary)
                    .accessibilityElement(children: .combine)
            }
        }
        .onAppear {
            volumeDraft.resetForDevice(state.scalar)
            synchronizeDraft(state)
        }
        .onChange(of: state) { newState in
            synchronizeDraft(newState)
        }
        .alert(
            localization.string(.audioInputSwitchUnlockTitle),
            isPresented: Binding(
                get: { pendingRouteUnlockSwitch != nil },
                set: { if !$0 { pendingRouteUnlockSwitch = nil } }
            ),
            presenting: pendingRouteUnlockSwitch
        ) { pending in
            Button(localization.string(.audioInputSwitchUnlockAction)) {
                actions.clearInputLock()
                actions.selectInput(pending.device)
                pendingRouteUnlockSwitch = nil
            }
            Button(localization.string(.commonCancel), role: .cancel) {}
        } message: { pending in
            Text(localization.format(
                .audioInputSwitchUnlockMessage,
                pending.lockedTargetName,
                pending.deviceName
            ))
        }
    }

    private func requestInputSelection(_ row: PanelAudioDeviceRow) {
        guard !row.selected else { return }
        guard row.requiresRouteUnlock else {
            actions.selectInput(row.key)
            return
        }
        pendingRouteUnlockSwitch = PendingRouteUnlockSwitch(
            device: row.key,
            deviceName: row.displayName,
            lockedTargetName: state.rows.first(where: \.isRouteLocked)?.displayName
                ?? localization.string(.audioInputUnknownDevice)
        )
    }

    private func synchronizeDraft(_ state: AudioInputPanelState) {
        volumeDraft.receiveSystemState(
            deviceIdentity: state.selectedDeviceIdentity,
            scalar: state.scalar,
            canAdjust: state.canAdjust,
            isBusy: state.isBusy,
            hasError: state.errorText != nil,
            completedScalarRequestID: state.completedScalarRequestID
        )
    }

    @ViewBuilder
    private var controls: some View {
        if hasNoInputDevices {
            HStack(alignment: .center, spacing: 10) {
                PanelAudioEmptyDevicesHint(
                    text: localization.string(.audioInputNoDevices),
                    systemImage: "mic.slash"
                )
                settingsButton
            }
            .frame(height: PanelSummaryActionMetrics.actionSlot)
        } else {
            HStack(alignment: .center, spacing: 10) {
                Button(action: { actions.toggleInputMute() }) {
                    HStack(alignment: .center, spacing: 6) {
                        muteIcon
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(state.muteTint.color())
                            .frame(
                                width: PanelSummaryActionMetrics.leadingGlyphSlot,
                                height: PanelSummaryActionMetrics.leadingGlyphSlot
                            )
                            .accessibilityHidden(true)

                        if state.muteState == .partial {
                            Text(localization.string(.audioInputPartial))
                                .panelText(.note)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PanelRowStyle())
                .disabled(!state.canMute)
                .help(state.muteHelp)
                .accessibilityLabel(state.muteHelp)
                .accessibilityValue(
                    state.muteState == .partial ? localization.string(.audioInputPartial) : ""
                )
                .accessibilityHint(
                    state.canMute ? "" : localization.string(.audioInputMuteUnavailable)
                )

                if let row = lockedInput {
                    Text(row.displayName)
                        .panelText(.name)
                        .lineLimit(1)
                        .frame(width: PanelLayout.nameWidth, alignment: .leading)
                        .help(row.displayName)
                }
                ZStack {
                    PanelLevelSlider(
                        value: sliderValue,
                        isEnabled: state.canAdjust,
                        tint: state.muteState == .muted ? Color.secondary : fillColor,
                        accessibilityLabel: state.sliderLabel,
                        accessibilityValue: sliderAccessibilityValue,
                        accessibilityHint: state.canAdjust
                            ? ""
                            : localization.string(.audioInputVolumeUnavailable),
                        onEditingChanged: { editing in
                            volumeDraft.setEditing(editing)
                        },
                        height: matchesBrightnessThickness
                            ? PanelLevelSliderMetrics.controlHeight
                            : PanelLevelSliderMetrics.compactSlotHeight,
                        barHeight: matchesBrightnessThickness
                            ? PanelLevelSliderMetrics.barHeight
                            : PanelLevelSliderMetrics.compactBarHeight
                    )
                    .help(state.canAdjust
                        ? localization.string(.audioInputVolume)
                        : localization.string(.audioInputVolumeUnavailable))

                    if state.scalar == nil {
                        Text("—")
                            .panelText(.value)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .background(.background, in: Capsule())
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity)
                .background(
                    LevelSliderScrollTarget(
                        targets: scrollTargets,
                        target: .audioInput
                    )
                )

                Text(sliderAccessibilityValue)
                    .panelText(.value)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 34, alignment: .trailing)
                    .accessibilityHidden(true)
                if let row = lockedInput { routeLock(row) }
            }
            .contentShape(Rectangle())
            .contextMenu {
                Button(localization.string(.audioInputOpenSettings), action: onOpenSoundSettings)
            }
            .accessibilityAction(named: Text(localization.string(.audioInputOpenSettings))) { onOpenSoundSettings() }
        }
    }

    /// Only an absent input means the slider has nothing to control. A real
    /// current input stays adjustable before the device list has loaded.
    private var hasNoInputDevices: Bool {
        !state.hasUsableInput && state.rows.isEmpty
    }

    private var settingsButton: some View {
        Button(action: onOpenSoundSettings) {
            PanelActionGlyph(systemName: "gearshape", size: PanelSummaryActionMetrics.actionSlot)
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
                .opacity(state.isBusy ? 0 : 1)
        }
        .panelGlyphFeedback()
        .overlay {
            if state.isBusy {
                ProgressView()
                    .controlSize(.small)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .help(localization.string(.audioInputOpenSettings))
        .accessibilityLabel(localization.string(.audioInputOpenSettings))
        .accessibilityValue(state.isBusy ? localization.string(.audioInputRefreshing) : "")
    }

    @ViewBuilder
    private var muteIcon: some View {
        if state.muteState == .muted {
            Image(systemName: "mic.slash.fill")
        } else if state.muteState == .partial {
            Image(systemName: "mic.fill")
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 9, weight: .regular))
                }
        } else {
            Image(systemName: state.muteSymbol)
        }
    }

    @ViewBuilder
    private var deviceList: some View {
        if state.showsDeviceList && !state.rows.isEmpty {
            VStack(spacing: 2) {
                ForEach(state.visibleRows(expanded: isDeviceListExpanded)) { row in
                    deviceRow(row)
                }

                if state.hasHiddenRows {
                    DeviceListExpansionButton(
                        isExpanded: $isDeviceListExpanded,
                        expandLabel: state.expandLabel,
                        collapseLabel: state.collapseLabel
                    )
                }
            }
        }
        // No devices: `controls` already shows the empty-device hint in the
        // slider's place, so the list must not repeat the same sentence (#378).
    }

    /// The select and lock actions are siblings, never nested buttons: the
    /// lock must remain clickable for a source whose selection is blocked by
    /// the active lock.
    private func deviceRow(_ row: PanelAudioDeviceRow) -> some View {
        HStack(spacing: 4) {
            Button {
                requestInputSelection(row)
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(
                                row.selected
                                    ? selectionStyle.fill
                                    : Color.secondary.opacity(0.14)
                            )
                        AudioOutputDeviceIconView(source: row.symbol)
                            .foregroundStyle(
                                row.selected
                                    ? selectionStyle.foreground
                                    : Color.secondary
                            )
                    }
                    .frame(width: 24, height: 24)
                    .opacity(
                        PanelDeviceBadgeDimming.applies(
                            pathClosed: state.dimsDeviceBadges, rowEnabled: row.enabled
                        )
                            ? PanelDeviceBadgeDimming.opacity : 1
                    )
                    .accessibilityHidden(true)

                    Text(row.displayName)
                        .panelText(.name)
                        .help(row.helpText.isEmpty ? row.displayName : row.helpText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PanelRowStyle())
            .disabled(!row.enabled)
            .help(row.helpText)
            .accessibilityLabel(row.accessibilityLabel)
            .accessibilityValue(
                state.dimsDeviceBadges ? localization.string(.volumeMuted) : ""
            )
            .accessibilityHint(row.selected ? "" : row.helpText)
            .frame(maxWidth: .infinity, alignment: .leading)

            if row.showsRouteLock {
                routeLock(row)
            }
        }
        // Same vertical insets as the Bluetooth device row
        // (top 0 / bottom 5): 8pt first-row gap, matching rhythm.
        .padding(.bottom, 5)
    }

    private func routeLock(_ row: PanelAudioDeviceRow) -> some View {
        Button {
            actions.toggleInputLock(row.key)
        } label: {
            PanelActionGlyph(
                systemName: row.isRouteLocked ? "lock.fill" : "lock",
                font: .system(size: 12, weight: .semibold),
                size: PanelSummaryActionMetrics.hitTarget
            )
            .foregroundStyle(
                row.isRouteLocked ? selectionStyle.fill : Color.secondary
            )
            .contentShape(Rectangle())
        }
        .panelGlyphFeedback()
        .disabled(!row.canToggleRouteLock)
        .help(row.routeLockHelp)
        .accessibilityLabel(row.routeLockHelp)
        .accessibilityValue(
            localization.string(row.isRouteLocked ? .audioInputLocked : .audioInputUnlocked)
        )
    }

    private var sliderValue: Binding<Double> {
        Binding(
            get: { state.scalar == nil ? 0.5 : volumeDraft.value },
            set: { newValue in
                volumeDraft.setSliderValue(newValue, systemScalar: state.scalar) { value, requestID in
                    actions.setInputScalar(value, requestID: requestID)
                }
            }
        )
    }
}
