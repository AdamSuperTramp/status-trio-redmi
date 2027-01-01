import CoreAudio
import Foundation

@MainActor
enum AudioPanelMapper {
    static func volume(
        _ status: VolumeStatus,
        controllerAvailable: Bool,
        externalVolumeConfiguration: ExternalVolumeConfiguration = .default,
        deviceList: AudioOutputListPreferences = .default,
        lockPreferences: AudioRouteLockPreferences = .unlocked,
        listeningModes: BluetoothListeningModeController? = nil,
        listeningModeTaskID: String = "",
        previewDevices: [AudioOutputDevice] = [],
        previewLanguageCode: String = "",
        previewLocalization: Localization? = nil,
        deviceListPlaceholder: PanelListLayoutSnapshot? = nil,
        showsAirPodsSystemControls: Bool = true,
        showsSpatialAudioControls: Bool = true,
        showsConversationAwarenessControls: Bool = true,
        audioCenterIcons: AudioCenterIcons = .init(),
        localization: Localization
    ) -> VolumePanelState {
        let scalar = readableScalar(status.scalar)
        let percentageText = percentage(scalar, locale: localization.resolvedLanguage.locale)
        let currentDevice = status.outputDevices.first(where: \.isCurrent)
        let currentOutput = status.currentDevice ?? currentDevice
        let aliasesByUID = deviceList.aliasesByUID
        let outputIdentity = currentOutput.map {
            PanelAudioDeviceID(id: $0.id, uid: $0.uid)
        }
        let interactionIdentity = VolumeControlInteractionIdentity(
            output: outputIdentity,
            configuration: externalVolumeConfiguration.sanitized() ?? .default,
            transitionGeneration: status.externalVolumeTransitionGeneration
        )
        let canMute = controllerAvailable
            && status.canMute
            && status.muteState != .unknown
        let hasNameMismatch: Bool
        if let currentDevice,
           let liveName = status.deviceName,
           let cachedName = currentDevice.name,
           liveName != cachedName {
            hasNameMismatch = true
        } else {
            hasNameMismatch = false
        }
        let summaryIconDevice: AudioOutputDevice? = hasNameMismatch ? nil : currentDevice
        let currentAliasUID: String? = hasNameMismatch ? nil : currentOutput?.uid
        let systemName = cleanedName(status.deviceName) ?? cleanedName(currentDevice?.name)
        let name = AudioDeviceAlias.displayName(
            systemName: systemName,
            uid: currentAliasUID,
            aliases: aliasesByUID,
            unknownName: localization.string(.volumeNoDefaultDevice)
        )
        let accessibleName: String
        if let systemName,
           AudioDeviceAlias.alias(for: currentAliasUID, in: aliasesByUID) != nil,
           systemName != name {
            accessibleName = localization.format(.commonParenthetical, name, systemName)
        } else {
            accessibleName = name
        }
        let subtitle: String
        if status.isMuted {
            subtitle = localization.string(.volumeMuted)
        } else if let scalar {
            let value = Int((scalar * 100).rounded())
            subtitle = localization.format(.volumeTitle, value)
        } else {
            subtitle = localization.string(.volumeTitleUnavailable)
        }
        let summary = PanelSummaryState(
            title: name,
            subtitle: subtitle,
            measurements: nil,
            symbol: summaryIconDevice.map { iconSource(for: $0, audioCenterIcons: audioCenterIcons) }
                ?? .symbol(name: "speaker.wave.2.fill", variableValue: nil, fallback: nil),
            tint: .secondary,
            accessibilityLabel: localization.format(.commonLabelValue, accessibleName, subtitle),
            accessibilityValue: subtitle,
            showsSettings: true,
            intent: .none
        )

        let orderedDevices = OutputDeviceListPresentation.panelDevices(
            status.outputDevices,
            order: deviceList.order,
            hiddenUIDs: deviceList.hiddenUIDs,
            keepingUID: lockPreferences.target?.uid
        )
        let lockTargetAvailable = lockPreferences.target.map { target in
            status.outputDevices.contains { $0.uid == target.uid }
        } ?? false
        let lockTargetName = lockPreferences.target.map { target in
            let liveName = orderedDevices.first { $0.uid == target.uid }?.name
            return AudioDeviceAlias.displayName(
                systemName: liveName ?? target.name,
                uid: target.uid,
                aliases: aliasesByUID,
                unknownName: localization.string(.volumeOutputUnknownDevice)
            )
        }
        let outputLockUnavailableText: String? = {
            guard lockPreferences.target != nil, !lockTargetAvailable else { return nil }
            return localization.format(
                .volumeOutputLockedUnavailable,
                lockTargetName ?? localization.string(.volumeOutputUnknownDevice)
            )
        }()
        let outputLockUnavailableHelp: String? = {
            guard lockPreferences.target != nil, !lockTargetAvailable else { return nil }
            return localization.format(
                .volumeOutputLockedUnavailableHelp,
                lockTargetName ?? localization.string(.volumeOutputUnknownDevice)
            )
        }()
        let rows = outputRows(
            orderedDevices,
            listeningModes: listeningModes,
            showsAirPodsSystemControls: showsAirPodsSystemControls,
            showsSpatialAudioControls: showsSpatialAudioControls,
            showsConversationAwarenessControls: showsConversationAwarenessControls,
            aliasesByUID: aliasesByUID,
            lockPreferences: lockPreferences,
            lockTargetAvailable: lockTargetAvailable,
            lockTargetName: lockTargetName ?? localization.string(.volumeOutputUnknownDevice),
            audioCenterIcons: audioCenterIcons,
            localization: localization
        )
        // A lone row is not a choice, unless the panel kept it because it is the active
        // output: hiding every device must never hide what is playing right now.
        let keepsHiddenActiveDevice = orderedDevices.count == 1
            && OutputDeviceListPresentation.isHidden(orderedDevices[0], in: deviceList.hiddenUIDs)
        let mappedPreviewRows = outputRows(
            previewDevices,
            listeningModes: listeningModes,
            isPreview: true,
            audioCenterIcons: audioCenterIcons,
            localization: previewLocalization ?? localization
        )
        let previewRows = ListeningModePreview.usesLayoutShowcase
            ? ListeningModePreview.applyingLayoutVariants(to: mappedPreviewRows)
            : mappedPreviewRows
        // A lone output still owns its controls and any unavailable explanation.
        // Turning off listening mode must not hide the other AirPods groups.
        let hasAudioControls = rows.contains { row in
            row.listeningMode?.isControllable == true
                || row.listeningModeUnavailableText != nil
                || (row.supportsAirPodsSystemControls
                    && (row.airPodsSpatialSupported || row.airPodsConversationSupported))
        }

        return VolumePanelState(
            summary: summary,
            scalar: scalar,
            percentageText: percentageText,
            outputIdentity: outputIdentity,
            interactionIdentity: interactionIdentity,
            muted: status.isMuted,
            isAutoMuted: status.isAutoMuted,
            muteState: status.muteState,
            canAdjust: controllerAvailable && status.canSetVolume && scalar != nil,
            canMute: canMute,
            muteSymbol: volumeSymbol(scalar: scalar, muted: status.isMuted),
            muteHelp: localization.string(
                canMute
                    ? (status.isMuted ? .volumeUnmuted : .volumeMuted)
                    : .volumeMuteUnavailable
            ),
            sliderLabel: localization.string(.volumeAccessibilityLabel),
            showsDeviceList: orderedDevices.count > 1 || keepsHiddenActiveDevice
                || hasAudioControls || !previewRows.isEmpty
                || (deviceListPlaceholder?.showsDeviceList == true),
            deviceListPlaceholder: deviceListPlaceholder,
            rows: rows,
            previewRows: previewRows,
            visibleLimit: deviceList.visibleLimit,
            expandLabel: localization.string(.volumeOutputExpand),
            collapseLabel: localization.string(.volumeOutputCollapse),
            listeningModeTaskID: listeningModeTaskID,
            previewLanguageCode: previewLanguageCode,
            outputLockUnavailableText: outputLockUnavailableText,
            outputLockUnavailableHelp: outputLockUnavailableHelp
        )
    }

    static func input(
        _ status: AudioInputStatus,
        deviceList: AudioInputListPreferences = .default,
        lockPreferences: AudioRouteLockPreferences = .unlocked,
        audioCenterIcons: AudioCenterIcons = .init(),
        localization: Localization
    ) -> AudioInputPanelState {
        let presentation = AudioInputPresentation(
            status: status,
            locale: localization.resolvedLanguage.locale
        )
        let unknownName = localization.string(.audioInputUnknownDevice)
        let aliasesByUID = deviceList.aliasesByUID
        let orderedDevices = AudioInputPresentation.panelDevices(
            status.devices,
            currentID: status.defaultDeviceID,
            preferences: deviceList,
            locale: presentation.locale,
            unknownName: unknownName,
            keepingUID: lockPreferences.target?.uid
        )
        let lockTargetAvailable = lockPreferences.target.map { target in
            status.devices.contains { $0.uid == target.uid }
        } ?? false
        let lockTargetName = lockPreferences.target.map { target in
            let liveName = orderedDevices.first { $0.uid == target.uid }?.name
            return AudioDeviceAlias.displayName(
                systemName: liveName ?? target.name,
                uid: target.uid,
                aliases: aliasesByUID,
                unknownName: unknownName
            )
        }
        let inputLockUnavailableText: String? = {
            guard lockPreferences.target != nil, !lockTargetAvailable else { return nil }
            return localization.format(
                .audioInputLockedUnavailable,
                lockTargetName ?? unknownName
            )
        }()
        let inputLockUnavailableHelp: String? = {
            guard lockPreferences.target != nil, !lockTargetAvailable else { return nil }
            return localization.format(
                .audioInputLockedUnavailableHelp,
                lockTargetName ?? unknownName
            )
        }()
        let rows = inputRows(
            orderedDevices,
            currentID: status.defaultDeviceID,
            isBusy: presentation.blocksControls,
            unknownName: unknownName,
            locale: presentation.locale,
            aliasesByUID: aliasesByUID,
            lockPreferences: lockPreferences,
            lockTargetAvailable: lockTargetAvailable,
            lockTargetName: lockTargetName ?? unknownName,
            audioCenterIcons: audioCenterIcons,
            localization: localization
        )
        let name = inputDefaultName(
            status,
            unknownName: unknownName,
            aliasesByUID: aliasesByUID,
            localization: localization
        )
        let summary = PanelSummaryState(
            title: localization.string(.audioInputTitle),
            subtitle: name,
            measurements: nil,
            symbol: .symbol(name: "mic.fill", variableValue: nil, fallback: nil),
            tint: .secondary,
            accessibilityLabel: localization.format(
                .commonLabelValue,
                localization.string(.audioInputTitle),
                name
            ),
            accessibilityValue: "",
            showsSettings: true,
            intent: .none
        )

        let muteSymbol: String
        switch status.muteState {
        case .muted:
            muteSymbol = "mic.slash.fill"
        case .partial, .unmuted, .none:
            muteSymbol = "mic.fill"
        }

        let errorText = status.error.map {
            localization.string(AudioInputPresentation.errorLocalizationKey(for: $0))
        }
        let muteHelp = presentation.muteEnabled
            ? localization.string(presentation.nextMuteValue ? .audioInputMute : .audioInputUnmute)
            : localization.string(.audioInputMuteUnavailable)

        return AudioInputPanelState(
            summary: summary,
            selectedDeviceIdentity: status.defaultDeviceID.map {
                PanelAudioInputIdentity(rawValue: $0)
            },
            scalar: presentation.hasReadableVolume ? status.scalar : nil,
            percentageText: presentation.visibleVolumeValue,
            muteSymbol: muteSymbol,
            muteTint: status.muteState == .muted ? .critical : .secondary,
            muteHelp: muteHelp,
            muteState: status.muteState,
            canAdjust: presentation.volumeEnabled,
            canMute: presentation.muteEnabled,
            isBusy: presentation.blocksControls,
            errorText: errorText,
            showsDeviceList: !orderedDevices.isEmpty,
            rows: rows,
            visibleLimit: deviceList.visibleLimit,
            expandLabel: localization.string(.audioInputExpand),
            collapseLabel: localization.string(.audioInputCollapse),
            sliderLabel: localization.string(.audioInputVolume),
            completedScalarRequestID: status.completedScalarRequestID,
            inputLockUnavailableText: inputLockUnavailableText,
            inputLockUnavailableHelp: inputLockUnavailableHelp
        )
    }

    private static func outputRows(
        _ devices: [AudioOutputDevice],
        listeningModes: BluetoothListeningModeController?,
        isPreview: Bool = false,
        showsAirPodsSystemControls: Bool = true,
        showsSpatialAudioControls: Bool = true,
        showsConversationAwarenessControls: Bool = true,
        aliasesByUID: [String: String] = [:],
        lockPreferences: AudioRouteLockPreferences = .unlocked,
        lockTargetAvailable: Bool = false,
        lockTargetName: String = "",
        audioCenterIcons: AudioCenterIcons = .init(),
        localization: Localization
    ) -> [PanelAudioDeviceRow] {
        let unknownName = localization.string(.volumeOutputUnknownDevice)
        let displayNames = devices.map {
            AudioDeviceAlias.displayName(
                systemName: $0.name,
                uid: $0.uid,
                aliases: aliasesByUID,
                unknownName: unknownName
            )
        }
        let resolvedNames: [String?] = devices.map { device in
            AudioDeviceAlias.alias(for: device.uid, in: aliasesByUID) ?? cleanedName(device.name)
        }
        return devices.enumerated().map { index, device in
            let name = cleanedName(device.name) ?? unknownName
            let displayName = displayNames[index]
            let alias = AudioDeviceAlias.alias(for: device.uid, in: aliasesByUID)
            let accessibleName = alias != nil && name != displayName
                ? localization.format(.commonParenthetical, displayName, name)
                : displayName
            let needsPosition = AudioInputPresentation.needsDevicePosition(
                name: resolvedNames[index],
                id: device.id,
                among: devices.indices.map { (id: devices[$0].id, name: resolvedNames[$0]) },
                unknownName: unknownName,
                locale: localization.resolvedLanguage.locale
            )
            let position = needsPosition ? String(index + 1) : nil
            let current = device.isCurrent ? localization.string(.volumeOutputCurrent) : nil
            let routeLocked = lockPreferences.isTarget(device.uid)
            let selectionBlocked = lockPreferences.isLocked && lockTargetAvailable && !routeLocked
            let showsRouteLock = lockPreferences.showsLockButton(for: device.uid)
            let label = AudioInputPresentation.deviceAccessibilityLabel(
                name: accessibleName,
                position: position,
                current: current
            ) { first, second in
                localization.format(.commonParenthetical, first, second)
            }
            let supportsSystemControls = showsAirPodsSystemControls
                && device.isCurrent && device.isBluetoothAudio
                && AirPodsModel(modelUID: device.modelUID) != nil && device.uid != nil
                && (!isPreview || ListeningModePreview.isSyntheticPreviewUID(device.uid))
            let featureSupport = AirPodsFeatureSupport(modelUID: device.modelUID)
            let control = listeningModes?.control(forEndpoint: device.id)
            let mayHaveListeningModes: Bool
            switch AirPodsModel(modelUID: device.modelUID) {
            case .airPods, .airPodsGen3:
                mayHaveListeningModes = false // No active noise control hardware.
            case .airPodsGen4:
                let product = (device.modelUID ?? "").split(separator: " ").first
                    .flatMap { BluetoothHexIdentifier.value(from: String($0)) }
                mayHaveListeningModes = product != 0x2019 // 0x2019 is AirPods 4 without ANC.
            case .airPodsPro, .airPodsProGen1, .airPodsProGen3, .airPodsMax, .airPodsGen5:
                mayHaveListeningModes = true
            case .none:
                mayHaveListeningModes = false
            }
            let expectsListeningControl = listeningModes != nil
                && device.isCurrent && device.isBluetoothAudio
                && (control != nil || mayHaveListeningModes) && !isPreview
            // Discovery is "in flight" until the controller's bounded attempt
            // settles. Holding the row in this state makes the first frame use
            // the post-discovery layout instead of the taller unavailable
            // fallback (#354). An untried controller (.idle) counts as in
            // flight so a freshly opened panel never flashes the fallback.
            // Preview rows resolve their synthetic control synchronously on the
            // next refresh, so hold their final layout too instead of flashing
            // the inline fallback for one frame on panel open.
            let previewControlPending = isPreview
                && listeningModes != nil
                && supportsSystemControls
                && mayHaveListeningModes
                && control == nil
                && listeningModes?.airPodsDiscoveryPhase != .settled
            let listeningModeIsBeingDiscovered = control == nil
                && mayHaveListeningModes
                && (previewControlPending
                    || (expectsListeningControl
                        && listeningModes?.airPodsDiscoveryPhase != .settled))
            // Groups behind/beside the listening row: Spatial Audio and
            // Conversation Awareness. When either is present the row falls back
            // to that inline layout instead of an "unavailable" line (#354).
            let spatialSupported = supportsSystemControls
                && showsSpatialAudioControls && (featureSupport.spatial ?? true)
            let conversationSupported = supportsSystemControls
                && showsConversationAwarenessControls && (featureSupport.conversation ?? true)
            let listeningModeHasExtraGroups = spatialSupported || conversationSupported
            let listeningUnavailable = expectsListeningControl
                && control == nil
                && !listeningModeIsBeingDiscovered
                && !listeningModeHasExtraGroups
            // Vendor headsets (HUAWEI / Redmi / OPPO) publish their control from
            // an asynchronous read. Hold a one-line capsule placeholder while it
            // is in flight instead of growing a row when it settles.
            let expectsVendorListeningControl = control == nil
                && !supportsSystemControls
                && (listeningModes?.expectsVendorControl(forEndpoint: device.id) ?? false)
            return PanelAudioDeviceRow(
                key: PanelAudioDeviceID(id: device.id, uid: device.uid),
                name: name,
                alias: alias,
                symbol: iconSource(for: device, audioCenterIcons: audioCenterIcons),
                selected: device.isCurrent,
                enabled: true,
                accessibilityLabel: label,
                helpText: selectionBlocked
                    ? localization.format(.volumeOutputLockedSwitchBlocked, lockTargetName)
                    : (device.isCurrent
                        ? localization.format(.commonLabelValue, accessibleName, localization.string(.volumeOutputCurrent))
                        : localization.format(.volumeOutputSwitchTo, accessibleName)),
                volumeText: outputVolumeText(device, isPreview: isPreview, locale: localization.resolvedLanguage.locale),
                listeningModeAddress: control?.address,
                listeningMode: control?.presentation,
                listeningModeUnavailableText: listeningUnavailable ? localization.format(
                    .commonLabelValue, localization.string(.bluetoothListeningModeGroup),
                    localization.string(.airPodsNotAvailable)
                ) : nil,
                isPreview: isPreview,
                supportsAirPodsSystemControls: supportsSystemControls,
                // Unknown models never reach here: supportsSystemControls requires
                // AirPodsModel to resolve. A nil capability on a known model means
                // "runtime reported", so it starts supported until the read settles.
                airPodsSpatialSupported: spatialSupported,
                airPodsConversationSupported: conversationSupported,
                listeningModeIsBeingDiscovered: listeningModeIsBeingDiscovered,
                expectsAirPodsListeningControl: expectsListeningControl,
                expectsBluetoothListeningControl: expectsVendorListeningControl,
                showsRouteLock: showsRouteLock,
                isRouteLocked: showsRouteLock && routeLocked,
                canToggleRouteLock: !isPreview,
                routeLockHelp: (device.isCurrent || showsRouteLock)
                    ? (routeLocked
                        ? localization.string(.volumeOutputUnlock)
                        : localization.format(.volumeOutputLockTo, displayName))
                    : "",
                requiresRouteUnlock: selectionBlocked
            )
        }
    }

    static func outputVolumeText(
        _ device: AudioOutputDevice, isPreview: Bool, locale: Locale,
        memory: RedmiVolumeMemory = RedmiVolumeMemory()
    ) -> String? {
        if !isPreview, device.uid == RedmiVolumeReader.uid {
            let live = device.isCurrent ? readableScalar(device.volume) : nil
            return percentage(live ?? memory.scalar, locale: locale)
        }
        guard let value = device.volume, value.isFinite else { return nil }
        return percentage(value, locale: locale)
    }

    private static func inputRows(
        _ devices: [AudioInputDevice],
        currentID: AudioDeviceID?,
        isBusy: Bool,
        unknownName: String,
        locale: Locale,
        aliasesByUID: [String: String] = [:],
        lockPreferences: AudioRouteLockPreferences = .unlocked,
        lockTargetAvailable: Bool = false,
        lockTargetName: String = "",
        audioCenterIcons: AudioCenterIcons = .init(),
        localization: Localization
    ) -> [PanelAudioDeviceRow] {
        devices.enumerated().map { index, device in
            let name = cleanedName(device.name) ?? unknownName
            let alias = AudioDeviceAlias.alias(for: device.uid, in: aliasesByUID)
            let displayName = AudioDeviceAlias.displayName(
                systemName: device.name,
                uid: device.uid,
                aliases: aliasesByUID,
                unknownName: unknownName
            )
            let accessibleName = alias != nil && name != displayName
                ? localization.format(.commonParenthetical, displayName, name)
                : displayName
            let needsPosition = AudioInputPresentation.needsDevicePosition(
                for: device,
                among: devices,
                unknownName: unknownName,
                locale: locale,
                aliasesByUID: aliasesByUID
            )
            let position = needsPosition
                ? localization.format(.audioInputDevicePosition, index + 1)
                : nil
            let selected = device.id == currentID
            let inputLocked = lockPreferences.isTarget(device.uid)
            let selectionBlocked = lockPreferences.isLocked && lockTargetAvailable && !inputLocked
            let showsRouteLock = lockPreferences.showsLockButton(for: device.uid)
            let current = selected ? localization.string(.audioInputCurrent) : nil
            let label = AudioInputPresentation.deviceAccessibilityLabel(
                name: accessibleName,
                position: position,
                current: current
            ) { first, second in
                localization.format(.commonParenthetical, first, second)
            }
            return PanelAudioDeviceRow(
                key: PanelAudioDeviceID(id: device.id, uid: device.uid),
                name: name,
                alias: alias,
                symbol: iconSource(for: device, audioCenterIcons: audioCenterIcons),
                selected: selected,
                enabled: !isBusy,
                accessibilityLabel: label,
                helpText: selectionBlocked
                    ? localization.format(.audioInputLockedSwitchBlocked, lockTargetName)
                    : (selected
                        ? localization.format(.commonLabelValue, accessibleName, localization.string(.audioInputCurrent))
                        : localization.format(.audioInputSwitchTo, accessibleName)),
                showsRouteLock: showsRouteLock,
                isRouteLocked: showsRouteLock && inputLocked,
                canToggleRouteLock: !isBusy,
                routeLockHelp: showsRouteLock
                    ? (inputLocked
                        ? localization.string(.audioInputUnlock)
                        : localization.format(.audioInputLockTo, displayName))
                    : "",
                requiresRouteUnlock: selectionBlocked
            )
        }
    }

    private static func inputDefaultName(
        _ status: AudioInputStatus,
        unknownName: String,
        aliasesByUID: [String: String],
        localization: Localization
    ) -> String {
        guard let defaultDeviceID = status.defaultDeviceID else {
            return localization.string(.audioInputNoDefault)
        }
        let device = status.devices.first(where: { $0.id == defaultDeviceID })
        let systemName = cleanedName(status.deviceName) ?? cleanedName(device?.name)
        return AudioDeviceAlias.displayName(
            systemName: systemName,
            uid: device?.uid,
            aliases: aliasesByUID,
            unknownName: unknownName
        )
    }

    private static func volumeSymbol(scalar: Double?, muted: Bool) -> String {
        if muted { return "speaker.slash.fill" }
        guard let scalar, scalar > 0 else { return "speaker.fill" }
        if scalar < 0.33 { return "speaker.wave.1.fill" }
        if scalar < 0.66 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    static func iconSource(
        for device: AudioOutputDevice,
        audioCenterIcons: AudioCenterIcons = .init()
    ) -> IconSymbolSource {
        AudioDeviceIconSourceResolver.source(for: device, audioCenterIcons: audioCenterIcons)
    }

    static func iconSource(
        for device: AudioInputDevice,
        audioCenterIcons: AudioCenterIcons = .init()
    ) -> IconSymbolSource {
        AudioDeviceIconSourceResolver.source(for: device, audioCenterIcons: audioCenterIcons)
    }

    private static func percentage(_ scalar: Double?, locale: Locale) -> String {
        guard let scalar else { return "—" }
        return scalar.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    private static func readableScalar(_ scalar: Double?) -> Double? {
        guard let scalar, scalar.isFinite, (0...1).contains(scalar) else { return nil }
        return scalar
    }

    private static func cleanedName(_ name: String?) -> String? {
        guard let name else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Stable localized input-device presentation shared by the view adapter and panel mapper.
struct AudioInputPresentation {
    let status: AudioInputStatus
    let locale: Locale

    init(status: AudioInputStatus, locale: Locale = .current) {
        self.status = status
        self.locale = locale
    }

    static func ordered(
        _ devices: [AudioInputDevice],
        currentID: AudioDeviceID?,
        locale: Locale,
        unknownName: String
    ) -> [AudioInputDevice] {
        devices.sorted { lhs, rhs in
            let lhsIsCurrent = lhs.id == currentID
            let rhsIsCurrent = rhs.id == currentID
            if lhsIsCurrent != rhsIsCurrent { return lhsIsCurrent }

            let comparison = displayName(for: lhs, unknownName: unknownName)
                .compare(
                    displayName(for: rhs, unknownName: unknownName),
                    options: [.caseInsensitive, .diacriticInsensitive, .numeric],
                    range: nil,
                    locale: locale
                )
            if comparison == .orderedSame { return lhs.id < rhs.id }
            return comparison == .orderedAscending
        }
    }

    /// The saved order first. Devices it doesn't name follow in the default
    /// order: the current input, then by name.
    static func ordered(
        _ devices: [AudioInputDevice],
        currentID: AudioDeviceID?,
        order: [String],
        locale: Locale,
        unknownName: String
    ) -> [AudioInputDevice] {
        AudioDeviceOrder.ordered(
            ordered(devices, currentID: currentID, locale: locale, unknownName: unknownName),
            using: order,
            uid: \.uid
        )
    }

    /// The status-panel list. The current input stays even when it is hidden,
    /// so the list never loses its selected row.
    static func panelDevices(
        _ devices: [AudioInputDevice],
        currentID: AudioDeviceID?,
        preferences: AudioInputListPreferences,
        locale: Locale,
        unknownName: String,
        keepingUID: String? = nil
    ) -> [AudioInputDevice] {
        ordered(
            devices,
            currentID: currentID,
            order: preferences.order,
            locale: locale,
            unknownName: unknownName
        )
        .filter {
            $0.id == currentID
                || $0.uid == keepingUID
                || !AudioDeviceOrder.isHidden(uid: $0.uid, in: preferences.hiddenUIDs)
        }
    }

    static func displayName(for device: AudioInputDevice, unknownName: String) -> String {
        guard let name = device.name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return unknownName }
        return name
    }

    static func needsDevicePosition(
        for device: AudioInputDevice,
        among devices: [AudioInputDevice],
        unknownName: String,
        locale: Locale,
        aliasesByUID: [String: String] = [:]
    ) -> Bool {
        let name = AudioDeviceAlias.alias(for: device.uid, in: aliasesByUID)
            ?? device.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let name, !name.isEmpty else { return true }
        return devices.contains { candidate in
            guard candidate.id != device.id else { return false }
            let candidateName = AudioDeviceAlias.alias(for: candidate.uid, in: aliasesByUID)
                ?? candidate.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedCandidateName = candidateName.flatMap { $0.isEmpty ? nil : $0 } ?? unknownName
            return resolvedCandidateName.compare(
                name,
                options: [.caseInsensitive, .diacriticInsensitive, .numeric],
                range: nil,
                locale: locale
            ) == .orderedSame
        }
    }

    static func needsDevicePosition(
        name: String?,
        id: AudioDeviceID,
        among devices: [(id: AudioDeviceID, name: String?)],
        unknownName: String,
        locale: Locale
    ) -> Bool {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty else { return true }
        return devices.contains { candidate in
            guard candidate.id != id else { return false }
            let candidateName = candidate.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedCandidateName = candidateName.flatMap { $0.isEmpty ? nil : $0 } ?? unknownName
            return resolvedCandidateName.compare(
                name,
                options: [.caseInsensitive, .diacriticInsensitive, .numeric],
                range: nil,
                locale: locale
            ) == .orderedSame
        }
    }

    static func deviceAccessibilityLabel(
        name: String,
        position: String?,
        current: String?,
        combine: (String, String) -> String
    ) -> String {
        var label = name
        if let position, !position.isEmpty { label = combine(label, position) }
        if let current, !current.isEmpty { label = combine(label, current) }
        return label
    }

    static func errorLocalizationKey(for error: AudioInputError) -> LocalizationKey {
        switch error {
        case .refreshFailed: .audioInputRefreshFailed
        case .switchFailed: .audioInputSwitchFailed
        case .volumeFailed: .audioInputVolumeFailed
        case .muteFailed: .audioInputMuteFailed
        case .timedOut: .audioInputTimedOut
        }
    }

    var blocksControls: Bool { status.isBusy && !status.isAdjustingScalar }

    var volumeEnabled: Bool {
        status.defaultDeviceID != nil
            && status.canSetVolume
            && hasReadableVolume
            && !blocksControls
    }

    var hasReadableVolume: Bool {
        guard let scalar = status.scalar else { return false }
        return scalar.isFinite && (0...1).contains(scalar)
    }

    var muteEnabled: Bool {
        status.defaultDeviceID != nil
            && status.canSetMute
            && status.muteState != nil
            && !blocksControls
    }

    var nextMuteValue: Bool { status.muteState != .muted }
    var isDefaultInputInUse: Bool { status.isDefaultInputInUse == true }

    var visibleVolumeValue: String {
        guard hasReadableVolume, let scalar = status.scalar else { return "—" }
        return scalar.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    var volumeAccessibilityValue: String { visibleVolumeValue }
}
