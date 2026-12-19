import AudioToolbox
import XCTest
@testable import StatusTrioCore

@MainActor
final class AudioPanelMapperTests: XCTestCase {
    func testRedmiRowUsesOnlyConfirmedVolumeWhenInactive() {
        let suite = "RedmiVolume." + UUID().uuidString
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let memory = RedmiVolumeMemory(defaults: UserDefaults(suiteName: suite)!)
        func text(_ uid: String = RedmiVolumeReader.uid, current: Bool = false,
                  volume: Double? = nil, preview: Bool = false) -> String? {
            let device = AudioOutputDevice(id: 99, name: "Mi Monitor", uid: uid, isCurrent: current, volume: volume)
            return AudioPanelMapper.outputVolumeText(
                device, isPreview: preview, locale: Locale(identifier: "en_US"),
                memory: RedmiVolumeMemory(defaults: UserDefaults(suiteName: suite)!)
            )
        }
        XCTAssertEqual(text(), "—")
        memory.save(0)
        XCTAssertEqual(text(), "0%")
        memory.save(0.24)
        memory.save(.nan)
        XCTAssertEqual(text(volume: 1), "24%")
        XCTAssertEqual(text(current: true), "24%")
        XCTAssertEqual(text(current: true, volume: 0.52), "52%")
        XCTAssertNil(text("other"))
        XCTAssertNil(text(preview: true))
    }

    func testInputRowsKeepStableIdentityAndDisambiguateDuplicateNames() {
        let localization = makeLocalization(.english)
        let first = AudioInputDevice(id: AudioDeviceID(1), uid: "first", name: "Studio Mic")
        let second = AudioInputDevice(id: AudioDeviceID(2), uid: "second", name: "Studio Mic")
        let status = makeInputStatus(devices: [first, second], defaultDeviceID: second.id)

        let state = AudioPanelMapper.input(status, localization: localization)

        XCTAssertEqual(state.rows.map(\.key.id), [2, 1])
        XCTAssertEqual(Set(state.rows.map(\.key)).count, 2)
        XCTAssertEqual(state.rows.map(\.name), ["Studio Mic", "Studio Mic"])
        XCTAssertTrue(state.rows.allSatisfy { $0.accessibilityLabel.contains("Studio Mic") })
        XCTAssertTrue(state.rows[0].selected)
        XCTAssertFalse(state.rows[1].selected)
    }

    func testInputRowsUseDeviceIconsRatherThanDirectionalMicrophones() {
        let localization = makeLocalization(.english)
        let builtInInput = AudioInputDevice(
            id: AudioDeviceID(1),
            uid: "built-in",
            name: "MacBook Pro Microphone",
            transport: .builtIn
        )
        let clipInput = AudioInputDevice(
            id: AudioDeviceID(2),
            uid: "clip",
            name: "HUAWEI FreeClip 2",
            transport: .bluetooth
        )
        let status = makeInputStatus(
            devices: [clipInput, builtInInput],
            defaultDeviceID: builtInInput.id
        )

        let state = AudioPanelMapper.input(status, localization: localization)
        let builtInOutput = AudioOutputDevice(
            id: AudioDeviceID(11),
            name: "MacBook Pro Speakers",
            uid: "built-in",
            isCurrent: true,
            transport: .builtIn,
            dataSource: .internalSpeaker
        )
        let clipOutput = AudioOutputDevice(
            id: AudioDeviceID(12),
            name: "HUAWEI FreeClip 2",
            uid: "clip",
            isCurrent: false,
            transport: .bluetooth
        )
        let builtInRow = state.rows.first { $0.key.uid == "built-in" }
        let clipRow = state.rows.first { $0.key.uid == "clip" }

        XCTAssertEqual(builtInRow?.symbol, AudioPanelMapper.iconSource(for: builtInOutput))
        XCTAssertEqual(clipRow?.symbol, AudioPanelMapper.iconSource(for: clipOutput))
        XCTAssertEqual(clipRow?.symbol, .primitive(.earClip))
        XCTAssertNotEqual(
            builtInRow?.symbol,
            .symbol(name: "mic.fill", variableValue: nil, fallback: nil)
        )
        XCTAssertNotEqual(
            clipRow?.symbol,
            .symbol(name: "mic", variableValue: nil, fallback: nil)
        )
    }

    func testOutputAliasChangesVisibleNamesWithoutReplacingTheSystemName() throws {
        let localization = makeLocalization(.english)
        let airPods = AudioOutputDevice(
            id: 42,
            name: "AirPods Pro",
            uid: "pods-output",
            isCurrent: true,
            transport: .bluetooth,
            modelUID: "2024 4c"
        )
        let status = VolumeStatus(
            scalar: 0.4,
            isMuted: false,
            deviceName: "AirPods Pro",
            currentDevice: airPods,
            outputDevices: [airPods],
            canSetVolume: true,
            canMute: true
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(aliasesByUID: ["pods-output": "My AirPods"]),
            localization: localization
        )

        let row = try XCTUnwrap(state.rows.first)
        XCTAssertEqual(row.name, "AirPods Pro")
        XCTAssertEqual(row.alias, "My AirPods")
        XCTAssertEqual(row.displayName, "My AirPods")
        XCTAssertEqual(state.summary.title, "My AirPods")
        XCTAssertTrue(row.accessibilityLabel.contains("My AirPods"))
        XCTAssertTrue(row.accessibilityLabel.contains("AirPods Pro"))
        XCTAssertTrue(row.helpText.contains("My AirPods"))
        XCTAssertTrue(row.helpText.contains("AirPods Pro"))
        XCTAssertEqual(row.key.uid, "pods-output")
        XCTAssertTrue(row.supportsAirPodsSystemControls)
    }

    func testInputAliasAppliesToSummaryAndRowsWithoutChangingTheSortOrder() throws {
        let localization = makeLocalization(.english)
        let alpha = AudioInputDevice(id: AudioDeviceID(1), uid: "alpha-uid", name: "Alpha Mic")
        let zeta = AudioInputDevice(id: AudioDeviceID(2), uid: "zeta-uid", name: "Zeta Mic")
        let preferences = AudioInputListPreferences(aliasesByUID: ["zeta-uid": "AAA"])

        let state = AudioPanelMapper.input(
            makeInputStatus(devices: [zeta, alpha], defaultDeviceID: zeta.id),
            deviceList: preferences,
            localization: localization
        )

        let row = try XCTUnwrap(state.rows.first)
        XCTAssertEqual(row.name, "Zeta Mic")
        XCTAssertEqual(row.alias, "AAA")
        XCTAssertEqual(row.displayName, "AAA")
        XCTAssertEqual(state.summary.subtitle, "AAA")
        XCTAssertTrue(row.accessibilityLabel.contains("AAA"))
        XCTAssertTrue(row.accessibilityLabel.contains("Zeta Mic"))
        XCTAssertTrue(row.helpText.contains("Zeta Mic"))
        XCTAssertEqual(state.rows.map(\.key.id), [2, 1])

        let alphabetical = AudioPanelMapper.input(
            makeInputStatus(devices: [zeta, alpha], defaultDeviceID: nil),
            deviceList: preferences,
            localization: localization
        )
        XCTAssertEqual(
            alphabetical.rows.map(\.key.id),
            [1, 2],
            "a display alias must not reorder the list; the system-name order stays"
        )
    }

    func testInputKeepsBusyAndCapabilitiesAsSeparateControlRules() {
        let localization = makeLocalization(.english)
        let busyButCapable = AudioPanelMapper.input(
            makeInputStatus(
                defaultDeviceID: AudioDeviceID(1),
                scalar: 0.4,
                canSetVolume: true,
                muteState: .unmuted,
                canSetMute: true,
                isBusy: true
            ),
            localization: localization
        )
        let readOnlyGain = AudioPanelMapper.input(
            makeInputStatus(
                defaultDeviceID: AudioDeviceID(1),
                scalar: 0.4,
                canSetVolume: false,
                muteState: .unmuted,
                canSetMute: true
            ),
            localization: localization
        )
        let muteUnavailable = AudioPanelMapper.input(
            makeInputStatus(
                defaultDeviceID: AudioDeviceID(1),
                scalar: 0.4,
                canSetVolume: true,
                muteState: .unmuted,
                canSetMute: false
            ),
            localization: localization
        )

        XCTAssertTrue(busyButCapable.isBusy)
        XCTAssertFalse(busyButCapable.canAdjust)
        XCTAssertFalse(busyButCapable.canMute)
        XCTAssertFalse(readOnlyGain.canAdjust)
        XCTAssertTrue(readOnlyGain.canMute)
        XCTAssertTrue(muteUnavailable.canAdjust)
        XCTAssertFalse(muteUnavailable.canMute)
    }

    func testInputPartialMuteAndUnavailableVolumeRemainVisibleWithoutInventedZero() {
        let localization = makeLocalization(.english)
        let partial = AudioPanelMapper.input(
            makeInputStatus(
                devices: [AudioInputDevice(id: AudioDeviceID(1), uid: "mic", name: "Mic")],
                defaultDeviceID: AudioDeviceID(1),
                scalar: nil,
                canSetVolume: true,
                muteState: .partial,
                canSetMute: true,
                isDefaultInputInUse: nil,
                error: .volumeFailed
            ),
            localization: localization
        )

        XCTAssertEqual(partial.scalar, nil)
        XCTAssertEqual(partial.percentageText, "—")
        XCTAssertFalse(partial.canAdjust)
        XCTAssertTrue(partial.canMute)
        XCTAssertEqual(partial.muteSymbol, "mic.fill")
        XCTAssertEqual(partial.muteTint, .secondary)
        XCTAssertEqual(partial.errorText, localization.string(.audioInputVolumeFailed))
        XCTAssertTrue(partial.showsDeviceList)
        XCTAssertEqual(partial.rows.map(\.name), ["Mic"])
    }

    func testInputErrorIsLocalizedWithoutAnInUseMarker() {
        let english = makeLocalization(.english)
        let chinese = makeLocalization(.simplifiedChinese)
        let status = makeInputStatus(
            devices: [AudioInputDevice(id: AudioDeviceID(1), uid: "mic", name: "Mic")],
            defaultDeviceID: AudioDeviceID(1),
            isDefaultInputInUse: true,
            error: .switchFailed
        )

        let englishState = AudioPanelMapper.input(status, localization: english)
        let chineseState = AudioPanelMapper.input(status, localization: chinese)

        XCTAssertEqual(englishState.errorText, "Could not switch input device.")
        XCTAssertEqual(chineseState.errorText, "无法切换输入设备。")
        for state in [englishState, chineseState] {
            XCTAssertNil(state.summary.measurements)
            XCTAssertEqual(state.summary.accessibilityValue, "")
        }
    }

    func testVolumeUnavailableScalarStaysUnavailableAndControlsRespectCapabilities() {
        let localization = makeLocalization(.english)
        let status = VolumeStatus(
            scalar: nil,
            isMuted: false,
            deviceName: nil,
            canSetVolume: true,
            canMute: false
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            localization: localization
        )

        XCTAssertNil(state.scalar)
        XCTAssertEqual(state.percentageText, "—")
        XCTAssertFalse(state.canAdjust)
        XCTAssertFalse(state.canMute)
        XCTAssertEqual(state.summary.title, "No default output device")
    }

    func testOutputSummaryRejectsCachedIconWhenLiveDeviceNameHasChanged() {
        let localization = makeLocalization(.english)
        let cachedDevice = AudioOutputDevice(
            id: AudioDeviceID(42),
            name: "Cached headphones",
            uid: "headphones",
            isCurrent: true,
            transport: .bluetooth
        )
        let state = AudioPanelMapper.volume(
            VolumeStatus(
                scalar: 0.5,
                isMuted: false,
                deviceName: "Renamed output",
                outputDevices: [cachedDevice],
                canSetVolume: true,
                canMute: true
            ),
            controllerAvailable: true,
            localization: localization
        )

        XCTAssertEqual(state.summary.title, "Renamed output")
        XCTAssertEqual(
            state.summary.symbol,
            .symbol(name: "speaker.wave.2.fill", variableValue: nil, fallback: nil)
        )
    }

    func testOutputSummaryUsesStaticSpeakerFallbackWithoutDeviceMetadata() {
        let localization = makeLocalization(.english)
        let state = AudioPanelMapper.volume(
            VolumeStatus(
                scalar: 0.2,
                isMuted: true,
                deviceName: "Live output",
                outputDevices: [],
                canSetVolume: true,
                canMute: true
            ),
            controllerAvailable: true,
            localization: localization
        )

        XCTAssertEqual(
            state.summary.symbol,
            .symbol(name: "speaker.wave.2.fill", variableValue: nil, fallback: nil)
        )
        XCTAssertEqual(state.muteSymbol, "speaker.slash.fill")
    }

    func testOutputSummaryUsesMatchingCurrentDeviceIcon() {
        let localization = makeLocalization(.english)
        let device = AudioOutputDevice(
            id: AudioDeviceID(43),
            name: "Bluetooth Headphones",
            uid: "headphones",
            isCurrent: true,
            transport: .bluetooth
        )
        let state = AudioPanelMapper.volume(
            VolumeStatus(
                scalar: 0.5,
                isMuted: false,
                deviceName: device.name,
                outputDevices: [device],
                canSetVolume: true,
                canMute: true
            ),
            controllerAvailable: true,
            localization: localization
        )

        XCTAssertNotEqual(
            state.summary.symbol,
            .symbol(name: "speaker.wave.2.fill", variableValue: nil, fallback: nil)
        )
    }

    func testOutputRowsUseStableUIDKeysOrderingAndLocalExpansionProjection() {
        let localization = makeLocalization(.english)
        let first = AudioOutputDevice(
            id: AudioDeviceID(1),
            name: "Studio Speaker",
            uid: "first",
            isCurrent: false
        )
        let second = AudioOutputDevice(
            id: AudioDeviceID(2),
            name: "Studio Speaker",
            uid: "second",
            isCurrent: true
        )
        let third = AudioOutputDevice(
            id: AudioDeviceID(3),
            name: nil,
            uid: nil,
            isCurrent: false
        )
        let status = VolumeStatus(
            scalar: 0.5,
            isMuted: false,
            deviceName: nil,
            currentDevice: second,
            outputDevices: [first, second, third],
            canSetVolume: true,
            canMute: true
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(order: ["second"], visibleLimit: 1),
            localization: localization
        )

        XCTAssertEqual(state.rows.map(\.key), [
            PanelAudioDeviceID(id: 2, uid: "second"),
            PanelAudioDeviceID(id: 1, uid: "first"),
            PanelAudioDeviceID(id: 3, uid: nil)
        ])
        XCTAssertEqual(Set(state.rows.map(\.key)).count, 3)
        XCTAssertEqual(state.visibleRows(expanded: false).map(\.key.id), [2])
        XCTAssertEqual(state.visibleRows(expanded: true).map(\.key.id), [2, 1, 3])
        XCTAssertTrue(state.hasHiddenRows)
        XCTAssertTrue(state.rows[0].selected)
        XCTAssertNotEqual(state.rows[0].accessibilityLabel, state.rows[1].accessibilityLabel)
        XCTAssertEqual(state.rows[2].name, "Unknown output device")
    }

    func testHiddenOutputRowsAreDroppedExceptTheActiveOutput() {
        let localization = makeLocalization(.english)
        let speakers = AudioOutputDevice(id: 1, name: "Speakers", uid: "speakers", isCurrent: false)
        let display = AudioOutputDevice(id: 2, name: "Display", uid: "display", isCurrent: true)
        let airPods = AudioOutputDevice(id: 3, name: "AirPods", uid: "airpods", isCurrent: false)
        let status = VolumeStatus(
            scalar: 0.5,
            isMuted: false,
            deviceName: nil,
            currentDevice: display,
            outputDevices: [speakers, display, airPods],
            canSetVolume: true,
            canMute: true
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(hiddenUIDs: ["speakers", "display"]),
            localization: localization
        )

        XCTAssertEqual(state.rows.map(\.key.uid), ["display", "airpods"])
        XCTAssertTrue(state.showsDeviceList)

        let single = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(hiddenUIDs: ["speakers", "airpods"]),
            localization: localization
        )

        XCTAssertEqual(single.rows.map(\.key.uid), ["display"])
        XCTAssertFalse(single.showsDeviceList, "one remaining row is not a choice")
    }

    func testHiddenActiveOutputKeepsTheListEvenWhenItIsTheOnlyRow() {
        let localization = makeLocalization(.english)
        let speakers = AudioOutputDevice(id: 1, name: "Speakers", uid: "speakers", isCurrent: false)
        let display = AudioOutputDevice(id: 2, name: "Display", uid: "display", isCurrent: true)
        let airPods = AudioOutputDevice(id: 3, name: "AirPods", uid: "airpods", isCurrent: false)
        let status = VolumeStatus(
            scalar: 0.5,
            isMuted: false,
            deviceName: nil,
            currentDevice: display,
            outputDevices: [speakers, display, airPods],
            canSetVolume: true,
            canMute: true
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(hiddenUIDs: ["speakers", "display", "airpods"]),
            localization: localization
        )

        XCTAssertEqual(state.rows.map(\.key.uid), ["display"])
        XCTAssertTrue(
            state.showsDeviceList,
            "hiding every device must still show the active output the panel keeps"
        )
    }

    func testInputRowsFollowTheSavedOrderAndDropHiddenDevicesExceptTheCurrentInput() {
        let localization = makeLocalization(.english)
        let builtIn = AudioInputDevice(id: AudioDeviceID(1), uid: "built-in", name: "MacBook Pro Microphone")
        let airPods = AudioInputDevice(id: AudioDeviceID(2), uid: "airpods", name: "AirPods")
        let usb = AudioInputDevice(id: AudioDeviceID(3), uid: "usb", name: "USB Mic")
        let camera = AudioInputDevice(id: AudioDeviceID(4), uid: "camera", name: "Camera Mic")
        let status = makeInputStatus(
            devices: [builtIn, airPods, usb, camera],
            defaultDeviceID: builtIn.id
        )

        let unordered = AudioPanelMapper.input(status, localization: localization)
        XCTAssertEqual(
            unordered.rows.map(\.key.uid),
            ["built-in", "airpods", "camera", "usb"],
            "without a saved order the current input leads, then names sort"
        )

        let state = AudioPanelMapper.input(
            status,
            deviceList: AudioInputListPreferences(
                order: ["usb", "airpods"],
                hiddenUIDs: ["airpods", "built-in"]
            ),
            localization: localization
        )

        // built-in is hidden but stays as the current input; camera is not in
        // the saved order, so it follows the ordered devices.
        XCTAssertEqual(state.rows.map(\.key.uid), ["usb", "built-in", "camera"])
        XCTAssertEqual(state.rows.filter(\.selected).map(\.key.uid), ["built-in"])
    }

    func testOutputLockKeepsHiddenTargetVisibleAndOffersUnlockConfirmationForOtherRows() throws {
        let localization = makeLocalization(.english)
        let builtIn = AudioOutputDevice(
            id: AudioDeviceID(1),
            name: "MacBook Pro Speakers",
            uid: "built-in",
            isCurrent: false
        )
        let airPods = AudioOutputDevice(
            id: AudioDeviceID(2),
            name: "AirPods",
            uid: "airpods",
            isCurrent: true
        )
        let usb = AudioOutputDevice(
            id: AudioDeviceID(3),
            name: "USB Speaker",
            uid: "usb",
            isCurrent: false
        )
        let status = VolumeStatus(
            scalar: 0.4,
            isMuted: false,
            deviceName: "AirPods",
            currentDevice: airPods,
            outputDevices: [builtIn, airPods, usb],
            canSetVolume: true,
            canMute: true
        )
        let lock = AudioRouteLockPreferences(
            target: AudioRouteLockTarget(uid: "built-in", name: builtIn.name),
            showsLockButtonsForUIDs: ["usb"]
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(hiddenUIDs: ["built-in"]),
            lockPreferences: lock,
            localization: localization
        )
        let targetRow = try XCTUnwrap(state.rows.first { $0.key.uid == "built-in" })
        let selectedRow = try XCTUnwrap(state.rows.first { $0.key.uid == "airpods" })
        let composedRow = try XCTUnwrap(state.rows.first { $0.key.uid == "usb" })

        XCTAssertTrue(targetRow.showsRouteLock)
        XCTAssertTrue(targetRow.isRouteLocked)
        XCTAssertTrue(targetRow.enabled)
        XCTAssertEqual(targetRow.routeLockHelp, "Unlock")
        XCTAssertFalse(targetRow.requiresRouteUnlock)

        XCTAssertTrue(selectedRow.selected)
        XCTAssertTrue(selectedRow.enabled)
        XCTAssertTrue(selectedRow.requiresRouteUnlock)
        XCTAssertTrue(selectedRow.helpText.contains("Locked to MacBook Pro Speakers"))
        XCTAssertFalse(selectedRow.showsRouteLock)

        XCTAssertTrue(composedRow.showsRouteLock)
        XCTAssertFalse(composedRow.isRouteLocked)
        XCTAssertTrue(composedRow.enabled)
        XCTAssertTrue(composedRow.requiresRouteUnlock)
        XCTAssertTrue(composedRow.canToggleRouteLock)
        XCTAssertEqual(composedRow.routeLockHelp, "Change lock to USB Speaker")
        XCTAssertNil(state.outputLockUnavailableText)
        XCTAssertNil(state.outputLockUnavailableHelp)
    }

    func testMissingOutputLockTargetShowsNoticeWithoutBlockingOtherSelections() {
        let localization = makeLocalization(.english)
        let airPods = AudioOutputDevice(
            id: AudioDeviceID(1),
            name: "AirPods",
            uid: "airpods",
            isCurrent: true
        )
        let usb = AudioOutputDevice(
            id: AudioDeviceID(2),
            name: "USB Speaker",
            uid: "usb",
            isCurrent: false
        )
        let status = VolumeStatus(
            scalar: 0.4,
            isMuted: false,
            deviceName: "AirPods",
            currentDevice: airPods,
            outputDevices: [airPods, usb],
            canSetVolume: true,
            canMute: true
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            lockPreferences: AudioRouteLockPreferences(
                target: AudioRouteLockTarget(uid: "built-in", name: "Desk Speakers")
            ),
            localization: localization
        )

        XCTAssertEqual(
            state.outputLockUnavailableText,
            "Locked: Desk Speakers"
        )
        XCTAssertEqual(
            state.outputLockUnavailableHelp,
            "Locked to Desk Speakers. The device is not in the output device list right now and will switch back when it reconnects."
        )
        XCTAssertTrue(state.rows.allSatisfy(\.enabled))
        XCTAssertFalse(state.rows.contains(where: \.isRouteLocked))
        XCTAssertTrue(state.rows.allSatisfy { !$0.requiresRouteUnlock })
    }

    func testInputHidesTheDeviceListWhenNoDefaultExistsAndEveryDeviceIsHidden() {
        let localization = makeLocalization(.english)
        let devices = [
            AudioInputDevice(id: AudioDeviceID(1), uid: "built-in", name: "MacBook Pro Microphone"),
            AudioInputDevice(id: AudioDeviceID(2), uid: "usb", name: "USB Mic")
        ]
        let status = makeInputStatus(devices: devices, defaultDeviceID: nil)

        let state = AudioPanelMapper.input(
            status,
            deviceList: AudioInputListPreferences(hiddenUIDs: ["built-in", "usb"]),
            localization: localization
        )

        XCTAssertTrue(state.rows.isEmpty)
        XCTAssertFalse(state.showsDeviceList, "an empty list has nothing to show")
    }

    func testInputKeepsTheDeviceListWhenOneUnhiddenRowRemains() {
        let localization = makeLocalization(.english)
        let devices = [
            AudioInputDevice(id: AudioDeviceID(1), uid: "built-in", name: "MacBook Pro Microphone"),
            AudioInputDevice(id: AudioDeviceID(2), uid: "usb", name: "USB Mic")
        ]
        let status = makeInputStatus(devices: devices, defaultDeviceID: nil)

        let state = AudioPanelMapper.input(
            status,
            deviceList: AudioInputListPreferences(hiddenUIDs: ["usb"]),
            localization: localization
        )

        XCTAssertEqual(state.rows.map(\.key.uid), ["built-in"])
        XCTAssertTrue(state.showsDeviceList, "input keeps the list for a single row")
    }

    func testInputLockKeepsHiddenTargetVisibleAndOffersUnlockConfirmationForOtherRows() throws {
        let localization = makeLocalization(.english)
        let builtIn = AudioInputDevice(
            id: AudioDeviceID(1),
            uid: "built-in",
            name: "MacBook Pro Microphone"
        )
        let airPods = AudioInputDevice(id: AudioDeviceID(2), uid: "airpods", name: "AirPods")
        let usb = AudioInputDevice(id: AudioDeviceID(3), uid: "usb", name: "USB Mic")
        let status = makeInputStatus(
            devices: [builtIn, airPods, usb],
            defaultDeviceID: airPods.id
        )
        let lock = AudioRouteLockPreferences(
            target: AudioRouteLockTarget(uid: "built-in", name: builtIn.name),
            showsLockButtonsForUIDs: ["usb"]
        )

        let state = AudioPanelMapper.input(
            status,
            deviceList: AudioInputListPreferences(hiddenUIDs: ["built-in"]),
            lockPreferences: lock,
            localization: localization
        )
        let targetRow = try XCTUnwrap(state.rows.first { $0.key.uid == "built-in" })
        let selectedRow = try XCTUnwrap(state.rows.first { $0.key.uid == "airpods" })
        let composedRow = try XCTUnwrap(state.rows.first { $0.key.uid == "usb" })

        XCTAssertTrue(targetRow.showsRouteLock)
        XCTAssertTrue(targetRow.isRouteLocked)
        XCTAssertTrue(targetRow.enabled, "the locked target remains selectable in its own row")
        XCTAssertEqual(targetRow.routeLockHelp, "Unlock")
        XCTAssertFalse(targetRow.requiresRouteUnlock)

        XCTAssertTrue(selectedRow.selected)
        XCTAssertTrue(selectedRow.enabled, "another input can be selected after confirming the lock release")
        XCTAssertTrue(selectedRow.requiresRouteUnlock)
        XCTAssertTrue(selectedRow.helpText.contains("Locked to MacBook Pro Microphone"))
        XCTAssertFalse(selectedRow.showsRouteLock)

        XCTAssertTrue(composedRow.showsRouteLock, "the per-source display opt-in still exposes its lock")
        XCTAssertFalse(composedRow.isRouteLocked)
        XCTAssertTrue(composedRow.enabled)
        XCTAssertTrue(composedRow.requiresRouteUnlock)
        XCTAssertTrue(composedRow.canToggleRouteLock, "changing the locked target stays available")
        XCTAssertEqual(composedRow.routeLockHelp, "Change lock to USB Mic")
        XCTAssertNil(state.inputLockUnavailableText)
        XCTAssertNil(state.inputLockUnavailableHelp)
    }

    func testMissingInputLockTargetShowsNoticeWithoutBlockingOtherSelections() {
        let localization = makeLocalization(.english)
        let devices = [
            AudioInputDevice(id: AudioDeviceID(1), uid: "airpods", name: "AirPods"),
            AudioInputDevice(id: AudioDeviceID(2), uid: "usb", name: "USB Mic")
        ]
        let status = makeInputStatus(devices: devices, defaultDeviceID: devices[0].id)
        let lock = AudioRouteLockPreferences(
            target: AudioRouteLockTarget(uid: "built-in", name: "Air Mic")
        )

        let state = AudioPanelMapper.input(
            status,
            lockPreferences: lock,
            localization: localization
        )

        XCTAssertEqual(
            state.inputLockUnavailableText,
            "Locked: Air Mic"
        )
        XCTAssertEqual(
            state.inputLockUnavailableHelp,
            "Locked to Air Mic. The device is not in the input device list right now and will switch back when it reconnects."
        )
        XCTAssertTrue(state.rows.allSatisfy(\.enabled))
        XCTAssertFalse(state.rows.contains(where: \.isRouteLocked))
        XCTAssertTrue(state.rows.allSatisfy { !$0.requiresRouteUnlock })
    }

    func testUnlockedInputShowsLockButtonOnlyForOptedInSources() throws {
        let localization = makeLocalization(.english)
        let devices = [
            AudioInputDevice(id: AudioDeviceID(1), uid: "built-in", name: "Built-in Mic"),
            AudioInputDevice(id: AudioDeviceID(2), uid: "usb", name: "USB Mic")
        ]
        let status = makeInputStatus(devices: devices, defaultDeviceID: devices[0].id)

        let state = AudioPanelMapper.input(
            status,
            lockPreferences: AudioRouteLockPreferences(showsLockButtonsForUIDs: ["usb"]),
            localization: localization
        )
        let builtInRow = try XCTUnwrap(state.rows.first { $0.key.uid == "built-in" })
        let usbRow = try XCTUnwrap(state.rows.first { $0.key.uid == "usb" })

        XCTAssertFalse(builtInRow.showsRouteLock)
        XCTAssertFalse(builtInRow.isRouteLocked)
        XCTAssertEqual(builtInRow.routeLockHelp, "")
        XCTAssertTrue(usbRow.showsRouteLock)
        XCTAssertFalse(usbRow.isRouteLocked)
        XCTAssertEqual(usbRow.routeLockHelp, "Change lock to USB Mic")
        XCTAssertTrue(state.rows.allSatisfy(\.enabled))
        XCTAssertNil(state.inputLockUnavailableText)
        XCTAssertNil(state.inputLockUnavailableHelp)
    }

    func testInputRowsHonorTheVisibleLimitWithLocalExpansion() {
        let localization = makeLocalization(.english)
        let devices = (1...4).map {
            AudioInputDevice(id: AudioDeviceID($0), uid: "mic-\($0)", name: "Mic \($0)")
        }
        let status = makeInputStatus(devices: devices, defaultDeviceID: devices[0].id)

        let limited = AudioPanelMapper.input(
            status,
            deviceList: AudioInputListPreferences(visibleLimit: 2),
            localization: localization
        )

        XCTAssertEqual(limited.rows.count, 4, "rows stay complete; only the view collapses them")
        XCTAssertTrue(limited.hasHiddenRows)
        XCTAssertEqual(limited.visibleRows(expanded: false).map(\.key.uid), ["mic-1", "mic-2"])
        XCTAssertEqual(limited.visibleRows(expanded: true).count, 4)
        XCTAssertEqual(limited.expandLabel, "Expand")
        XCTAssertEqual(limited.collapseLabel, "Collapse")

        let unlimited = AudioPanelMapper.input(
            status,
            deviceList: AudioInputListPreferences(visibleLimit: nil),
            localization: localization
        )

        XCTAssertFalse(unlimited.hasHiddenRows)
        XCTAssertEqual(unlimited.visibleRows(expanded: false).count, 4)
    }

    func testInputSettingsListKeepsTheSavedOrderForHiddenDevices() {
        let devices = [
            AudioInputDevice(id: AudioDeviceID(1), uid: "a", name: "A"),
            AudioInputDevice(id: AudioDeviceID(2), uid: "b", name: "B"),
            AudioInputDevice(id: AudioDeviceID(3), uid: nil, name: "C")
        ]

        let listed = AudioInputPresentation.ordered(
            devices,
            currentID: AudioDeviceID(1),
            order: ["b", "a"],
            locale: Locale(identifier: "en_US"),
            unknownName: "Unknown"
        )

        XCTAssertEqual(
            listed.map(\.id),
            [2, 1, 3],
            "the Settings list follows the saved order whether or not a device is hidden"
        )
    }

    func testOnlyTheClosedPathDimsDeviceBadges() {
        let localization = makeLocalization(.english)
        let device = AudioOutputDevice(
            id: 10, name: "Speakers", uid: "speakers", isCurrent: true,
            volume: 0.5, transport: .builtIn
        )
        let mutedVolume = VolumeStatus(
            scalar: 0.5, isMuted: true, deviceName: device.name,
            currentDevice: device, outputDevices: [device]
        )
        let liveVolume = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: device.name,
            currentDevice: device, outputDevices: [device]
        )
        XCTAssertTrue(AudioPanelMapper.volume(
            mutedVolume, controllerAvailable: true, localization: localization
        ).dimsDeviceBadges)
        XCTAssertFalse(AudioPanelMapper.volume(
            liveVolume, controllerAvailable: true, localization: localization
        ).dimsDeviceBadges)

        let input = AudioInputDevice(id: 11, uid: "mic", name: "Studio Mic")
        func inputState(_ mute: AudioInputMuteState?) -> AudioInputPanelState {
            AudioPanelMapper.input(
                makeInputStatus(devices: [input], defaultDeviceID: input.id, muteState: mute),
                localization: localization
            )
        }
        XCTAssertTrue(inputState(.muted).dimsDeviceBadges)
        XCTAssertFalse(inputState(.partial).dimsDeviceBadges)
        XCTAssertFalse(inputState(.unmuted).dimsDeviceBadges)
        XCTAssertFalse(inputState(nil).dimsDeviceBadges)

        XCTAssertTrue(PanelDeviceBadgeDimming.applies(pathClosed: true, rowEnabled: true))
        XCTAssertFalse(PanelDeviceBadgeDimming.applies(pathClosed: false, rowEnabled: true))
        XCTAssertFalse(
            PanelDeviceBadgeDimming.applies(pathClosed: true, rowEnabled: false),
            "a disabled row already has its own appearance; the closure dim must not stack on it"
        )
        XCTAssertGreaterThan(PanelDeviceBadgeDimming.opacity, 0)
        XCTAssertLessThan(PanelDeviceBadgeDimming.opacity, 1)
    }

    private func makeLocalization(_ language: AppLanguage) -> Localization {
        let suiteName = "AudioPanelMapperTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock { TestUserDefaults.removeSuite(named: suiteName) }
        let localization = Localization(defaults: defaults, preferredLanguages: ["en"])
        localization.setPreference(.language(language))
        return localization
    }

    private func makeInputStatus(
        devices: [AudioInputDevice] = [],
        defaultDeviceID: AudioDeviceID? = nil,
        scalar: Double? = 0.4,
        canSetVolume: Bool = true,
        muteState: AudioInputMuteState? = .unmuted,
        canSetMute: Bool = true,
        isBusy: Bool = false,
        isDefaultInputInUse: Bool? = false,
        error: AudioInputError? = nil
    ) -> AudioInputStatus {
        AudioInputStatus(
            devices: devices,
            defaultDeviceID: defaultDeviceID,
            deviceName: nil,
            scalar: scalar,
            canSetVolume: canSetVolume,
            muteState: muteState,
            canSetMute: canSetMute,
            isRefreshing: false,
            isBusy: isBusy,
            error: error,
            isDefaultInputInUse: isDefaultInputInUse
        )
    }
}

@MainActor
final class AudioPanelMapperListeningControlTests: XCTestCase {
    private final class EndpointProvider: CoreAudioBluetoothEndpointProviding {
        let endpoints: [BluetoothListeningModeEndpoint]
        init(_ endpoints: [BluetoothListeningModeEndpoint]) { self.endpoints = endpoints }
        func discoverEndpoints(using hal: BluetoothListeningModeHAL) -> [BluetoothListeningModeEndpoint] { endpoints }
    }

    private func makeLocalization() -> Localization {
        let suiteName = "AudioPanelMapperListeningControlTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock { TestUserDefaults.removeSuite(named: suiteName) }
        return Localization(defaults: defaults, preferredLanguages: ["en"])
    }

    func testHidingOtherOutputsKeepsCurrentAirPodsListeningControls() {
        let localization = makeLocalization()
        let endpoint = BluetoothListeningModeEndpoint(
            audioDeviceID: 42,
            capability: BluetoothListeningModeCapability(
                audioDeviceID: 42,
                availableModes: [.noiseCancellation, .transparency],
                currentMode: .noiseCancellation,
                canSet: true
            ),
            isDefaultOutput: true,
            bluetoothAddress: "aa:bb:cc:dd:ee:ff"
        )
        let controller = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(
                backend: FakeListeningModeBackend(),
                sleeper: ImmediateListeningModeSleeper(),
                retryAttempts: 1,
                retryDelay: .milliseconds(1)
            ),
            endpointProvider: EndpointProvider([endpoint]),
            listenerBackend: FakeListeningModeListenerBackend(),
            failureClearDelay: .milliseconds(1)
        )
        controller.refresh(devices: [BluetoothDevice(
            id: "AA:BB:CC:DD:EE:FF", name: "AirPods Pro", kind: .audio, isConnected: true
        )])
        defer { controller.stop() }

        let airPods = AudioOutputDevice(id: 42, name: "AirPods Pro", uid: "pods", isCurrent: true, transport: .bluetooth)
        let speakers = AudioOutputDevice(id: 1, name: "Speakers", uid: "speaker", isCurrent: false)
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "AirPods Pro",
            currentDevice: airPods, outputDevices: [speakers, airPods],
            canSetVolume: true, canMute: true
        )

        let state = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            deviceList: AudioOutputListPreferences(hiddenUIDs: ["speaker"]),
            listeningModes: controller,
            localization: localization
        )

        XCTAssertEqual(state.rows.count, 1, "Only the current AirPods remain after hiding others")
        XCTAssertEqual(state.rows.first?.listeningMode?.isControllable, true)
        XCTAssertTrue(state.showsDeviceList,
                      "The list must stay visible so the surviving listening-mode control is reachable")
    }

    func testDisablingInlineAirPodsControlsHidesTheSystemControlSection() {
        let localization = makeLocalization()
        let airPods = AudioOutputDevice(
            id: AudioDeviceID(42),
            name: "AirPods",
            uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true,
            transport: .bluetooth,
            modelUID: "2024 4c"
        )
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "AirPods",
            currentDevice: airPods, outputDevices: [airPods],
            canSetVolume: true, canMute: true
        )

        let enabled = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            localization: localization
        )
        XCTAssertEqual(enabled.rows.first?.supportsAirPodsSystemControls, true)

        let disabled = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            showsAirPodsSystemControls: false,
            localization: localization
        )
        XCTAssertEqual(disabled.rows.first?.supportsAirPodsSystemControls, false,
                       "Turning the preference off must hide the inline AirPods controls")
    }

    /// With the listening-mode setting off the two other groups take that row's
    /// place directly: no listening row is reserved, so the row is never a lone
    /// disclosure arrow. Unknown hardware advertises neither group.
    func testListeningModeOffPromotesSpatialAndConversationInline() {
        let localization = makeLocalization()
        let airPods = AudioOutputDevice(
            id: AudioDeviceID(42), name: "AirPods", uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true, transport: .bluetooth, modelUID: "2024 4c"
        )
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "AirPods",
            currentDevice: airPods, outputDevices: [airPods], canSetVolume: true, canMute: true
        )
        let mapped = AudioPanelMapper.volume(
            status, controllerAvailable: true, listeningModes: nil, localization: localization
        )
        XCTAssertTrue(mapped.showsDeviceList, "A single output must retain its remaining AirPods controls")
        let row = mapped.rows.first
        XCTAssertNil(row?.listeningMode)
        XCTAssertNil(row?.listeningModeUnavailableText, "Disabling listening controls must not show an error")
        XCTAssertEqual(row?.airPodsSpatialSupported, true)
        XCTAssertEqual(row?.airPodsConversationSupported, true)
        XCTAssertFalse(OutputDeviceRow.disclosesExtraGroups(
            hasListeningMode: row?.listeningMode?.isControllable == true,
            spatial: row?.airPodsSpatialSupported ?? false,
            conversation: row?.airPodsConversationSupported ?? false
        ), "Groups must render inline, not behind an empty chevron")

        let unknown = AudioOutputDevice(
            id: AudioDeviceID(43), name: "Speaker", uid: "speaker",
            isCurrent: true, transport: .bluetooth, modelUID: "ffff 4c"
        )
        let unknownRow = AudioPanelMapper.volume(
            VolumeStatus(scalar: 0.5, isMuted: false, deviceName: "Speaker",
                         currentDevice: unknown, outputDevices: [unknown],
                         canSetVolume: true, canMute: true),
            controllerAvailable: true, localization: localization
        ).rows.first
        XCTAssertEqual(unknownRow?.airPodsSpatialSupported, false)
        XCTAssertEqual(unknownRow?.airPodsConversationSupported, false)
    }

    func testUnresolvedListeningModeExplainsUnavailableAndKeepsSingleOutputVisible() throws {
        let localization = makeLocalization()
        let controller = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(backend: FakeListeningModeBackend()),
            endpointProvider: EndpointProvider([]),
            listenerBackend: FakeListeningModeListenerBackend(),
            // No retry budget: one attempt settles discovery immediately, so the
            // row can reach the "unavailable" fallback in this synchronous test.
            airPodsDiscoveryRetryDelays: []
        )
        defer { controller.stop() }
        controller.refresh(devices: [
            BluetoothDevice(
                id: "AA:BB:CC:DD:EE:FF", name: "AirPods Pro 2",
                kind: .audio, isConnected: true
            )
        ])
        XCTAssertEqual(controller.airPodsDiscoveryPhase, .settled)
        let airPods = AudioOutputDevice(
            id: AudioDeviceID(42), name: "AirPods Pro 2", uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true, transport: .bluetooth, modelUID: "2024 4c"
        )
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "AirPods Pro 2",
            currentDevice: airPods, outputDevices: [airPods], canSetVolume: true, canMute: true
        )
        let mapped = AudioPanelMapper.volume(
            status, controllerAvailable: true, listeningModes: controller,
            showsSpatialAudioControls: false, showsConversationAwarenessControls: false,
            localization: localization
        )
        XCTAssertTrue(mapped.showsDeviceList, "The unavailable explanation must remain reachable")
        let row = try XCTUnwrap(mapped.rows.first)
        XCTAssertNil(row.listeningMode)
        XCTAssertFalse(row.listeningModeIsBeingDiscovered)
        XCTAssertFalse(try XCTUnwrap(row.listeningModeUnavailableText).isEmpty)
    }

    /// Once discovery settles without a control, a row whose hardware still
    /// expects one (AirPods with ANC) must hold the one-line capsule layout
    /// instead of falling back to the taller inline Spatial/Conversation
    /// groups. AirPods 5 publishes `lstm` after the readiness retries, so the
    /// old fallback flashed a four-line row and collapsed again (#354 follow-up).
    func testSettledWithoutControlHoldsOneLinePlaceholderForExpectedHardware() throws {
        let localization = makeLocalization()
        let controller = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(backend: FakeListeningModeBackend()),
            endpointProvider: EndpointProvider([]),
            listenerBackend: FakeListeningModeListenerBackend(),
            airPodsDiscoveryRetryDelays: []
        )
        defer { controller.stop() }
        controller.refresh(devices: [
            BluetoothDevice(
                id: "AA:BB:CC:DD:EE:FF", name: "AirPods Pro 2",
                kind: .audio, isConnected: true
            )
        ])
        XCTAssertEqual(controller.airPodsDiscoveryPhase, .settled)

        let airPods = AudioOutputDevice(
            id: AudioDeviceID(42), name: "AirPods Pro 2", uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true, transport: .bluetooth, modelUID: "2024 4c"
        )
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "AirPods Pro 2",
            currentDevice: airPods, outputDevices: [airPods], canSetVolume: true, canMute: true
        )
        let row = try XCTUnwrap(
            AudioPanelMapper.volume(
                status, controllerAvailable: true, listeningModes: controller,
                localization: localization
            ).rows.first
        )
        XCTAssertNil(row.listeningMode)
        XCTAssertFalse(row.listeningModeIsBeingDiscovered)
        XCTAssertTrue(row.expectsAirPodsListeningControl)
        XCTAssertTrue(row.airPodsSpatialSupported)
        XCTAssertTrue(row.airPodsConversationSupported)
        XCTAssertNil(row.listeningModeUnavailableText,
                     "The expected control is still pending; do not also claim it is unavailable")
        XCTAssertTrue(OutputDeviceRow.disclosesExtraGroups(for: row),
                      "Expected hardware keeps the one-line capsule layout, not the inline groups")
        XCTAssertEqual(
            VolumeDeviceRowMetrics.estimatedHeight(for: row),
            VolumeDeviceRowMetrics.singleLineHeight + VolumeDeviceRowMetrics.listeningModeExtraHeight
        )
    }

    /// AirPods 5 is the reported case: CoreAudio publishes its listening-mode
    /// control after the bounded readiness retries have settled. The placeholder
    /// row and the real capsule row must have the same height so the panel does
    /// not jump when the control finally arrives.
    func testAirPods5PlaceholderAndArrivedControlHaveEqualHeight() throws {
        let localization = makeLocalization()
        let device = BluetoothDevice(
            id: "AA:BB:CC:DD:EE:FF", name: "Taco", kind: .audio, isConnected: true,
            airPodsModel: .airPodsGen5
        )
        let airPods = AudioOutputDevice(
            id: AudioDeviceID(42), name: "Taco", uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true, transport: .bluetooth, modelUID: "2030 4c"
        )
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "Taco",
            currentDevice: airPods, outputDevices: [airPods], canSetVolume: true, canMute: true
        )

        let pendingController = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(backend: FakeListeningModeBackend()),
            endpointProvider: EndpointProvider([]),
            listenerBackend: FakeListeningModeListenerBackend(),
            airPodsDiscoveryRetryDelays: []
        )
        defer { pendingController.stop() }
        pendingController.refresh(devices: [device])
        XCTAssertEqual(pendingController.airPodsDiscoveryPhase, .settled)
        let pendingRow = try XCTUnwrap(
            AudioPanelMapper.volume(
                status, controllerAvailable: true, listeningModes: pendingController,
                localization: localization
            ).rows.first
        )
        XCTAssertNil(pendingRow.listeningMode)
        XCTAssertTrue(pendingRow.expectsAirPodsListeningControl)
        XCTAssertTrue(OutputDeviceRow.disclosesExtraGroups(for: pendingRow))

        let endpoint = BluetoothListeningModeEndpoint(
            audioDeviceID: 42,
            capability: BluetoothListeningModeCapability(
                audioDeviceID: 42,
                availableModes: [.noiseCancellation, .transparency, .adaptive],
                currentMode: .noiseCancellation,
                canSet: true
            ),
            isDefaultOutput: true,
            bluetoothAddress: "aa:bb:cc:dd:ee:ff"
        )
        let arrivedController = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(
                backend: FakeListeningModeBackend(),
                sleeper: ImmediateListeningModeSleeper(),
                retryAttempts: 1,
                retryDelay: .milliseconds(1)
            ),
            endpointProvider: EndpointProvider([endpoint]),
            listenerBackend: FakeListeningModeListenerBackend(),
            failureClearDelay: .milliseconds(1)
        )
        defer { arrivedController.stop() }
        arrivedController.refresh(devices: [device])
        let arrivedRow = try XCTUnwrap(
            AudioPanelMapper.volume(
                status, controllerAvailable: true, listeningModes: arrivedController,
                localization: localization
            ).rows.first
        )
        XCTAssertEqual(arrivedRow.listeningMode?.isControllable, true)
        XCTAssertTrue(OutputDeviceRow.disclosesExtraGroups(for: arrivedRow))
        XCTAssertEqual(
            VolumeDeviceRowMetrics.estimatedHeight(for: pendingRow),
            VolumeDeviceRowMetrics.estimatedHeight(for: arrivedRow),
            "The placeholder and the real capsule row must keep the same height"
        )
    }

    /// Hardware with no listening-mode control at all (AirPods 3) keeps the
    /// inline groups: there is no capsule row to hold, so the groups take its
    /// place and the row never consists of a lone chevron.
    func testSettledWithoutListeningHardwareKeepsInlineGroups() throws {
        let localization = makeLocalization()
        let controller = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(backend: FakeListeningModeBackend()),
            endpointProvider: EndpointProvider([]),
            listenerBackend: FakeListeningModeListenerBackend(),
            airPodsDiscoveryRetryDelays: []
        )
        defer { controller.stop() }
        controller.refresh(devices: [
            BluetoothDevice(
                id: "AA:BB:CC:DD:EE:FF", name: "AirPods 3",
                kind: .audio, isConnected: true
            )
        ])
        XCTAssertEqual(controller.airPodsDiscoveryPhase, .settled)

        let airPods = AudioOutputDevice(
            id: AudioDeviceID(42), name: "AirPods 3", uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true, transport: .bluetooth, modelUID: "2013 4c"
        )
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "AirPods 3",
            currentDevice: airPods, outputDevices: [airPods], canSetVolume: true, canMute: true
        )
        let row = try XCTUnwrap(
            AudioPanelMapper.volume(
                status, controllerAvailable: true, listeningModes: controller,
                localization: localization
            ).rows.first
        )
        XCTAssertNil(row.listeningMode)
        XCTAssertFalse(row.listeningModeIsBeingDiscovered)
        XCTAssertFalse(row.expectsAirPodsListeningControl)
        XCTAssertTrue(row.airPodsSpatialSupported)
        XCTAssertFalse(OutputDeviceRow.disclosesExtraGroups(for: row),
                       "No listening row means the Spatial group takes that place inline")
        XCTAssertNil(row.listeningModeUnavailableText)
    }

    /// Regression for #354: while AirPods endpoint discovery is still running the
    /// row must hold its final layout (listening row placeholder + chevron) and
    /// must NOT claim the listening mode is unavailable. Otherwise a freshly
    /// opened panel draws the taller inline fallback and collapses when the
    /// control arrives, flashing its height.
    func testDiscoveryInFlightHoldsFinalLayoutAndSuppressesUnavailableText() throws {
        let localization = makeLocalization()
        let controller = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(backend: FakeListeningModeBackend()),
            endpointProvider: EndpointProvider([]),
            listenerBackend: FakeListeningModeListenerBackend(),
            // Keep the readiness retry asleep for the whole test so the phase
            // stays `.discovering` while we assert the mapped row.
            airPodsDiscoverySleep: { _ in try await Task.sleep(for: .seconds(30)) }
        )
        defer { controller.stop() }
        controller.refresh(devices: [
            BluetoothDevice(
                id: "AA:BB:CC:DD:EE:FF", name: "AirPods Pro 2",
                kind: .audio, isConnected: true
            )
        ])
        XCTAssertEqual(controller.airPodsDiscoveryPhase, .discovering)

        let airPods = AudioOutputDevice(
            id: AudioDeviceID(42), name: "AirPods Pro 2", uid: "AA-BB-CC-DD-EE-FF:output",
            isCurrent: true, transport: .bluetooth, modelUID: "2024 4c"
        )
        let status = VolumeStatus(
            scalar: 0.5, isMuted: false, deviceName: "AirPods Pro 2",
            currentDevice: airPods, outputDevices: [airPods], canSetVolume: true, canMute: true
        )
        let mapped = AudioPanelMapper.volume(
            status, controllerAvailable: true, listeningModes: controller,
            localization: localization
        )
        let row = try XCTUnwrap(mapped.rows.first)
        XCTAssertNil(row.listeningMode)
        XCTAssertTrue(row.listeningModeIsBeingDiscovered)
        XCTAssertNil(row.listeningModeUnavailableText,
                     "Discovery in flight must not claim the mode is unavailable")
        XCTAssertTrue(OutputDeviceRow.disclosesExtraGroups(for: row),
                      "Discovery must hold the chevron layout instead of the inline fallback")
    }

    /// The Settings preview is the hardware-free way to exercise this row, so it
    /// must also hold its final layout while the synthetic control is still
    /// pending. Otherwise the simulated build would flash exactly like #354.
    func testPreviewRowHoldsHeightWhileSyntheticControlIsPending() throws {
        let localization = makeLocalization()
        let controller = BluetoothListeningModeController(
            hal: BluetoothListeningModeHAL(backend: FakeListeningModeBackend()),
            endpointProvider: EndpointProvider([]),
            listenerBackend: FakeListeningModeListenerBackend()
        )
        defer { controller.stop() }
        controller.previewMode = true
        let config = ListeningModePreview.Configuration(
            isEnabled: true, deviceName: "AirPods Pro", deviceCount: 1, languageCode: "en"
        )
        let previewDevices = ListeningModePreview.outputRows(for: config)
        let status = VolumeStatus(
            scalar: 0.4, isMuted: false, deviceName: "AirPods Pro",
            outputDevices: previewDevices, canSetVolume: true, canMute: true
        )
        func map() -> VolumePanelState {
            AudioPanelMapper.volume(
                status, controllerAvailable: true, listeningModes: controller,
                previewDevices: previewDevices, previewLocalization: localization,
                localization: localization
            )
        }

        // Before the synthetic presentation is published the row is pending.
        let pendingRow = try XCTUnwrap(map().previewRows.first)
        XCTAssertTrue(pendingRow.listeningModeIsBeingDiscovered)
        XCTAssertNil(pendingRow.listeningMode)
        let pendingHeight = VolumeDeviceRowMetrics.estimatedHeight(for: pendingRow)

        controller.refresh(devices: ListeningModePreview.devices(for: config))

        let resolvedRow = try XCTUnwrap(map().previewRows.first)
        XCTAssertFalse(resolvedRow.listeningModeIsBeingDiscovered)
        XCTAssertNotNil(resolvedRow.listeningMode)
        XCTAssertEqual(
            VolumeDeviceRowMetrics.estimatedHeight(for: resolvedRow), pendingHeight,
            "The preview row must not change height when the control arrives"
        )
    }

    func testAirPodsPreviewRowCarriesInlineControlsUnlessThePreferenceIsOff() {
        let localization = makeLocalization()
        let previewDevices = ListeningModePreview.outputRows(
            for: .init(isEnabled: true, deviceName: "AirPods Pro", deviceCount: 1, languageCode: "en")
        )
        XCTAssertEqual(previewDevices.count, 1)
        let status = VolumeStatus(
            scalar: 0.4, isMuted: false, deviceName: "AirPods Pro",
            outputDevices: previewDevices, canSetVolume: true, canMute: true
        )

        let enabled = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            previewDevices: previewDevices,
            localization: localization
        )
        XCTAssertEqual(enabled.rows.first?.supportsAirPodsSystemControls, true,
                       "The Settings preview must be able to show the inline controls without hardware")

        let disabled = AudioPanelMapper.volume(
            status,
            controllerAvailable: true,
            previewDevices: previewDevices,
            showsAirPodsSystemControls: false,
            localization: localization
        )
        XCTAssertEqual(disabled.rows.first?.supportsAirPodsSystemControls, false,
                       "The preference must also hide the preview's inline controls")
    }
}
