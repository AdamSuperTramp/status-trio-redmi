import AudioToolbox
import CoreAudio
import Darwin
import Foundation

@MainActor
final class CoreAudioOutputController: AudioOutputControlling {
    nonisolated private let systemObjectID = AudioObjectID(kAudioObjectSystemObject)

    nonisolated init() {}

    /// Runtime-only ownership of the mute this app set because the user drove
    /// the output volume to exactly zero. Never persisted; bound to the current
    /// output device and dropped on a device change.
    private var mutePolicy = VolumeMutePolicy()
    private var multiOutputMutePolicy = MultiOutputMutePolicy()

    // Read-only helpers use local storage and immutable device identifiers, so
    // the background snapshot reader never accesses command-side actor state.
    nonisolated func outputDevices() -> [AudioOutputDevice] {
        guard let deviceIDs = audioObjectIDs(
            objectID: systemObjectID,
            selector: kAudioHardwarePropertyDevices
        ) else {
            return []
        }

        let currentDeviceID = defaultOutputDeviceID()
        return deviceIDs
            .filter(isOutputDevice)
            .compactMap { deviceID -> AudioOutputDevice? in
                guard !isHidden(deviceID) else { return nil }

                return AudioOutputDevice(
                    id: deviceID,
                    name: deviceName(for: deviceID),
                    uid: deviceUID(for: deviceID),
                    isCurrent: deviceID == currentDeviceID,
                    volume: volume(for: deviceID),
                    transport: transport(for: deviceID),
                    dataSource: dataSource(for: deviceID),
                    iconURL: iconURL(for: deviceID),
                    modelUID: stringProperty(
                        for: deviceID,
                        selector: kAudioDevicePropertyModelUID
                    )
                )
            }
            .sorted { lhs, rhs in
                if lhs.isCurrent != rhs.isCurrent {
                    return lhs.isCurrent
                }
                return (lhs.name ?? "").localizedStandardCompare(rhs.name ?? "") == .orderedAscending
            }
    }

    @discardableResult
    func setVolume(_ scalar: Double) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }

        let target = min(1, max(0, scalar))
        if let memberIDs = CoreAudioMultiOutput.memberDeviceIDs(
            for: deviceID,
            client: CoreAudioSystemClient()
        ) {
            return setMultiOutputVolume(target, aggregateID: deviceID, memberIDs: memberIDs)
        }

        let deviceUID = deviceUID(for: deviceID)
        mutePolicy.reconcileDevice(deviceUID)
        multiOutputMutePolicy.reconcileAggregate(nil)

        let result = writeVolume(target, to: deviceID)
        guard result.didWrite else { return false }

        // Precise-zero handling: mute the device itself so a 0% slider is truly
        // silent, while leaving a user's manual mute alone and only undoing the
        // mute this app applied automatically.
        let muteWrite = mutePolicy.muteActionAfterWritingVolume(
            target: target,
            deviceUID: deviceUID,
            currentlyMuted: isMuted(for: deviceID),
            canMute: canMute(for: deviceID)
        )
        if let muteWrite {
            _ = setMuted(muteWrite, for: deviceID)
        }

        return target == 0 ? result.fullyZeroed : true
    }

    func followPrimary(_ adjustment: MultiOutputAdjustment) -> Bool {
        let client = CoreAudioSystemClient()
        // A delayed snapshot must never change a former output or a newly selected primary.
        guard client.validDefaultOutputDevice() == adjustment.aggregate,
              CoreAudioMultiOutput.reading(deviceID: adjustment.aggregate, client: client)?.adjustment == adjustment,
              defaultOutputDeviceID() == adjustment.aggregate else { return false }
        return writeVolume(Double(adjustment.target), to: adjustment.follower).didWrite
    }

    @discardableResult
    func toggleMute() -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        if let memberIDs = CoreAudioMultiOutput.memberDeviceIDs(
            for: deviceID,
            client: CoreAudioSystemClient()
        ) {
            return toggleMultiOutputMute(memberIDs: memberIDs)
        }
        // A manual mute takes over from the app's automatic mute.
        mutePolicy.invalidate()
        multiOutputMutePolicy.invalidate()
        return setMuted(!isMuted(for: deviceID), for: deviceID)
    }

    /// Whether this app currently owns an automatic mute on the given device.
    func isAutoMuted(for deviceID: AudioDeviceID) -> Bool {
        let uid = deviceUID(for: deviceID)
        return mutePolicy.ownsAutoMute(deviceUID: uid)
            || multiOutputMutePolicy.ownsAutoMute(aggregateUID: uid)
    }

    /// Drops any automatic-mute ownership, e.g. after a topology change.
    func invalidateAutoMuteState() {
        mutePolicy.invalidate()
        multiOutputMutePolicy.invalidate()
    }

    private func writeVolume(
        _ target: Double,
        to deviceID: AudioDeviceID
    ) -> (didWrite: Bool, fullyZeroed: Bool) {
        let volume = Float32(target)
        var didSetVolume = setScalarProperty(
            volume,
            objectID: deviceID,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )
        let wroteMaster = didSetVolume
        var attemptedChannels: [AudioObjectPropertyElement] = []

        if !didSetVolume {
            for element in CoreAudioOutputChannelElements.channels(for: deviceID) {
                attemptedChannels.append(element)
                if setScalarProperty(
                    volume,
                    objectID: deviceID,
                    selector: kAudioDevicePropertyVolumeScalar,
                    scope: kAudioObjectPropertyScopeOutput,
                    element: element
                ) {
                    didSetVolume = true
                }
            }
        }

        guard didSetVolume else { return (false, false) }

        // A single successful channel write is not proof the whole device reached
        // exactly zero. For an exact 0, confirm the elements we touched read back
        // at 0 so a partial multichannel write is never reported as full success.
        let fullyZeroed: Bool
        if target == 0 {
            fullyZeroed = zeroReadBack(
                deviceID: deviceID,
                wroteMaster: wroteMaster,
                attemptedChannels: attemptedChannels
            )
        } else {
            fullyZeroed = true
        }
        return (true, fullyZeroed)
    }

    /// A multi-output device has no level of its own, so one slider write sets
    /// every controllable member device to the same level.
    private func setMultiOutputVolume(
        _ target: Double,
        aggregateID: AudioDeviceID,
        memberIDs: [AudioDeviceID]
    ) -> Bool {
        let aggregateUID = deviceUID(for: aggregateID)
        mutePolicy.reconcileDevice(nil)
        multiOutputMutePolicy.reconcileAggregate(aggregateUID)

        var didWriteAny = false
        var fullyZeroed = true
        var newlyMutedMemberUIDs: Set<String> = []

        for memberID in memberIDs {
            let result = writeVolume(target, to: memberID)
            guard result.didWrite else { continue }
            didWriteAny = true
            guard target == 0 else { continue }
            fullyZeroed = fullyZeroed && result.fullyZeroed
            guard canMute(for: memberID),
                  !isMuted(for: memberID),
                  let memberUID = deviceUID(for: memberID),
                  setMuted(true, for: memberID) else { continue }
            newlyMutedMemberUIDs.insert(memberUID)
        }

        guard didWriteAny else { return false }

        if target > 0 {
            guard let aggregateUID,
                  multiOutputMutePolicy.ownsAutoMute(aggregateUID: aggregateUID) else {
                return true
            }
            let ownedUIDs = multiOutputMutePolicy.releaseAutoMutedMembers(
                aggregateUID: aggregateUID
            )
            var memberIDByUID: [String: AudioDeviceID] = [:]
            for memberID in memberIDs {
                if let uid = deviceUID(for: memberID) { memberIDByUID[uid] = memberID }
            }
            for uid in ownedUIDs {
                guard let memberID = memberIDByUID[uid], isMuted(for: memberID) else { continue }
                _ = setMuted(false, for: memberID)
            }
            return true
        }

        if let aggregateUID, !newlyMutedMemberUIDs.isEmpty {
            multiOutputMutePolicy.claimAutoMute(
                aggregateUID: aggregateUID,
                memberUIDs: newlyMutedMemberUIDs
            )
        }
        return fullyZeroed
    }

    private func toggleMultiOutputMute(memberIDs: [AudioDeviceID]) -> Bool {
        mutePolicy.reconcileDevice(nil)
        multiOutputMutePolicy.invalidate()
        let muteCapableMembers = memberIDs.filter { canMute(for: $0) }
        guard !muteCapableMembers.isEmpty else { return false }
        let targetMuted = !muteCapableMembers.allSatisfy { isMuted(for: $0) }
        var didWriteAny = false
        for memberID in muteCapableMembers {
            if setMuted(targetMuted, for: memberID) {
                didWriteAny = true
            }
        }
        return didWriteAny
    }

    @discardableResult
    func selectOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        guard deviceID != kAudioObjectUnknown,
              canBeDefaultOutputDevice(deviceID) else {
            return false
        }

        let previousDeviceID = defaultOutputDeviceID()

        if #available(macOS 15.0, *) {
            let device = AudioHardwareDevice(id: deviceID)
            do {
                try AudioHardwareSystem.shared.setDefaultOutputDevice(device)
                try AudioHardwareSystem.shared.setDefaultSoundEffectsDevice(device)
                if deviceID != previousDeviceID {
                    mutePolicy.invalidate()
                    multiOutputMutePolicy.invalidate()
                }
                return true
            } catch {
                let didSelect = setLegacyDefaultOutputDevice(deviceID)
                if didSelect, deviceID != previousDeviceID {
                    mutePolicy.invalidate()
                    multiOutputMutePolicy.invalidate()
                }
                return didSelect
            }
        }

        let didSelect = setLegacyDefaultOutputDevice(deviceID)
        if didSelect, deviceID != previousDeviceID {
            mutePolicy.invalidate()
            multiOutputMutePolicy.invalidate()
        }
        return didSelect
    }

    private func setMuted(_ isMuted: Bool, for deviceID: AudioDeviceID) -> Bool {
        let value: UInt32 = isMuted ? 1 : 0
        var didSetMute = setUInt32Property(
            value,
            objectID: deviceID,
            selector: kAudioDevicePropertyMute,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )

        if !didSetMute {
            for element in CoreAudioOutputChannelElements.channels(for: deviceID) {
                if setUInt32Property(
                    value,
                    objectID: deviceID,
                    selector: kAudioDevicePropertyMute,
                    scope: kAudioObjectPropertyScopeOutput,
                    element: element
                ) {
                    didSetMute = true
                }
            }
        }

        return didSetMute
    }

    private func isMuted(for deviceID: AudioDeviceID) -> Bool {
        for element in CoreAudioOutputChannelElements.all(for: deviceID) {
            guard let value = readUInt32Property(
                objectID: deviceID,
                selector: kAudioDevicePropertyMute,
                scope: kAudioObjectPropertyScopeOutput,
                element: element
            ) else {
                continue
            }
            return value != 0
        }
        return false
    }

    private func canMute(for deviceID: AudioDeviceID) -> Bool {
        var master = propertyAddress(
            selector: kAudioDevicePropertyMute,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )
        if isSettable(objectID: deviceID, address: &master) {
            return true
        }
        for element in CoreAudioOutputChannelElements.channels(for: deviceID) {
            var address = propertyAddress(
                selector: kAudioDevicePropertyMute,
                scope: kAudioObjectPropertyScopeOutput,
                element: element
            )
            if isSettable(objectID: deviceID, address: &address) {
                return true
            }
        }
        return false
    }

    /// Reads back the elements a precise-zero write touched. Any readable element
    /// still above a small epsilon means the device did not fully reach zero.
    private func zeroReadBack(
        deviceID: AudioDeviceID,
        wroteMaster: Bool,
        attemptedChannels: [AudioObjectPropertyElement]
    ) -> Bool {
        let elements: [AudioObjectPropertyElement]
        if wroteMaster {
            elements = [kAudioObjectPropertyElementMain]
        } else if !attemptedChannels.isEmpty {
            elements = attemptedChannels
        } else {
            elements = CoreAudioOutputChannelElements.channels(for: deviceID)
        }

        let values = elements.map { element in
            readFloat32Property(
                objectID: deviceID,
                selector: kAudioDevicePropertyVolumeScalar,
                scope: kAudioObjectPropertyScopeOutput,
                element: element
            )
        }
        return ZeroVolumeVerification.allZero(values)
    }

    nonisolated private func isOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        hasOutputStreams(deviceID: deviceID) && canBeDefaultOutputDevice(deviceID)
    }

    nonisolated private func hasOutputStreams(deviceID: AudioDeviceID) -> Bool {
        var address = propertyAddress(
            selector: kAudioDevicePropertyStreams,
            scope: kAudioObjectPropertyScopeOutput
        )
        var dataSize: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize)
        return status == noErr && dataSize >= UInt32(MemoryLayout<AudioStreamID>.size)
    }

    nonisolated private func canBeDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        if #available(macOS 15.0, *) {
            let device = AudioHardwareDevice(id: deviceID)
            return (try? device.canBeDefaultOutputDevice) == true
        }

        return audioDeviceCanBeDefault(deviceID)
    }

    nonisolated private func defaultOutputDeviceID() -> AudioDeviceID? {
        defaultSystemDeviceID(selector: kAudioHardwarePropertyDefaultOutputDevice)
    }

    nonisolated private func defaultSystemOutputDeviceID() -> AudioDeviceID? {
        defaultSystemDeviceID(selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
    }

    /// Both routes an ordinary output selection writes. A locked output is in
    /// effect only while both resolve to its device.
    nonisolated func defaultOutputRouteDeviceIDs() -> [AudioDeviceID?] {
        [defaultOutputDeviceID(), defaultSystemOutputDeviceID()]
    }

    nonisolated private func defaultSystemDeviceID(
        selector: AudioObjectPropertySelector
    ) -> AudioDeviceID? {
        var address = propertyAddress(selector: selector)
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            systemObjectID,
            &address,
            0,
            nil,
            &dataSize,
            &deviceID
        )

        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    nonisolated private func isHidden(_ deviceID: AudioDeviceID) -> Bool {
        var address = propertyAddress(selector: kAudioDevicePropertyIsHidden)
        guard AudioObjectHasProperty(deviceID, &address) else { return false }

        var value = UInt32(0)
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &value)
        return status == noErr && value != 0
    }

    nonisolated private func deviceName(for deviceID: AudioDeviceID) -> String? {
        stringProperty(
            for: deviceID,
            selector: kAudioObjectPropertyName
        )
    }

    nonisolated private func deviceUID(for deviceID: AudioDeviceID) -> String? {
        stringProperty(
            for: deviceID,
            selector: kAudioDevicePropertyDeviceUID
        )
    }

    /// `kAudioDevicePropertyTransportType` is the public property that describes
    /// the hardware family of a device, which is what the system volume menu
    /// uses to tell headphones, displays and speakers apart.
    nonisolated private func transport(for deviceID: AudioDeviceID) -> AudioOutputTransport? {
        readUInt32Property(
            objectID: deviceID,
            selector: kAudioDevicePropertyTransportType,
            scope: kAudioObjectPropertyScopeGlobal,
            element: kAudioObjectPropertyElementMain
        )
        .map { AudioOutputTransport(coreAudioValue: $0) }
    }

    /// `kAudioDevicePropertyDataSource` reports the live source of a built-in
    /// output device, for example whether the headphone jack or the internal
    /// speakers are active.
    nonisolated private func dataSource(for deviceID: AudioDeviceID) -> AudioOutputDataSource? {
        readUInt32Property(
            objectID: deviceID,
            selector: kAudioDevicePropertyDataSource,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )
        .map { AudioOutputDataSource(coreAudioValue: $0) }
    }

    /// `kAudioDevicePropertyIcon` is an optional CFURLRef to an image file the
    /// driver ships for the device, for example the icon of a HAL plugin.
    nonisolated private func iconURL(for deviceID: AudioDeviceID) -> URL? {
        var address = propertyAddress(selector: kAudioDevicePropertyIcon)
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }

        var icon: Unmanaged<CFURL>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFURL>?>.size)
        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &dataSize,
            &icon
        )

        guard status == noErr, let icon else { return nil }
        return icon.takeRetainedValue() as URL
    }

    nonisolated private func stringProperty(
        for deviceID: AudioDeviceID,
        selector: AudioObjectPropertySelector
    ) -> String? {
        var address = propertyAddress(selector: selector)
        var name: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &dataSize,
            &name
        )

        guard status == noErr, let name else { return nil }
        let value = name.takeRetainedValue() as String
        return value.isEmpty ? nil : value
    }

    nonisolated private func audioObjectIDs(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) -> [AudioObjectID]? {
        var address = propertyAddress(selector: selector)
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &dataSize) == noErr else {
            return nil
        }

        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }

        var deviceIDs = Array(repeating: AudioObjectID(kAudioObjectUnknown), count: count)
        var mutableDataSize = dataSize
        let status = deviceIDs.withUnsafeMutableBytes { buffer in
            AudioObjectGetPropertyData(
                objectID,
                &address,
                0,
                nil,
                &mutableDataSize,
                buffer.baseAddress!
            )
        }

        guard status == noErr else { return nil }
        return deviceIDs.filter { $0 != kAudioObjectUnknown }
    }

    nonisolated private func volume(for deviceID: AudioDeviceID) -> Double? {
        if let direct = directVolume(for: deviceID) { return direct }
        return CoreAudioMultiOutput.reading(
            deviceID: deviceID,
            client: CoreAudioSystemClient()
        )?.scalar
    }

    nonisolated private func directVolume(for deviceID: AudioDeviceID) -> Double? {
        if let masterVolume = readFloat32Property(
            objectID: deviceID,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        ), isValidVolumeScalar(masterVolume) {
            return Double(masterVolume)
        }

        let channelVolumes = CoreAudioOutputChannelElements.channels(for: deviceID).compactMap { element -> Float32? in
            guard let value = readFloat32Property(
                objectID: deviceID,
                selector: kAudioDevicePropertyVolumeScalar,
                scope: kAudioObjectPropertyScopeOutput,
                element: element
            ), isValidVolumeScalar(value) else { return nil }
            return value
        }

        guard !channelVolumes.isEmpty else { return nil }
        let total = channelVolumes.reduce(Float32(0), +)
        return Double(total / Float32(channelVolumes.count))
    }

    nonisolated private func isValidVolumeScalar(_ value: Float32) -> Bool {
        value.isFinite && (0...1).contains(value)
    }

    nonisolated private func readFloat32Property(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement
    ) -> Float32? {
        var address = propertyAddress(selector: selector, scope: scope, element: element)
        guard AudioObjectHasProperty(objectID, &address) else { return nil }

        var value = Float32(0)
        var dataSize = UInt32(MemoryLayout<Float32>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &value)
        return status == noErr ? value : nil
    }

    nonisolated private func readUInt32Property(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement
    ) -> UInt32? {
        var address = propertyAddress(selector: selector, scope: scope, element: element)
        guard AudioObjectHasProperty(objectID, &address) else { return nil }

        var value = UInt32(0)
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(objectID, &address, 0, nil, &dataSize, &value)
        return status == noErr ? value : nil
    }

    private func setScalarProperty(
        _ value: Float32,
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement
    ) -> Bool {
        var address = propertyAddress(selector: selector, scope: scope, element: element)
        guard isSettable(objectID: objectID, address: &address) else { return false }

        var mutableValue = value
        return AudioObjectSetPropertyData(
            objectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Float32>.size),
            &mutableValue
        ) == noErr
    }

    private func setUInt32Property(
        _ value: UInt32,
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        element: AudioObjectPropertyElement
    ) -> Bool {
        var address = propertyAddress(selector: selector, scope: scope, element: element)
        guard isSettable(objectID: objectID, address: &address) else { return false }

        var mutableValue = value
        return AudioObjectSetPropertyData(
            objectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &mutableValue
        ) == noErr
    }

    private func isSettable(
        objectID: AudioObjectID,
        address: inout AudioObjectPropertyAddress
    ) -> Bool {
        guard AudioObjectHasProperty(objectID, &address) else { return false }

        var isSettable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(objectID, &address, &isSettable) == noErr
            && isSettable.boolValue
    }

    nonisolated private func audioDeviceCanBeDefault(_ deviceID: AudioDeviceID) -> Bool {
        var address = propertyAddress(
            selector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
            scope: kAudioObjectPropertyScopeOutput
        )
        var canBeDefault = UInt32(0)
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            &dataSize,
            &canBeDefault
        )
        return status == noErr && canBeDefault != 0
    }

    private func setLegacyDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        setDefaultAudioDevice(deviceID, selector: kAudioHardwarePropertyDefaultOutputDevice)
            && setDefaultAudioDevice(deviceID, selector: kAudioHardwarePropertyDefaultSystemOutputDevice)
    }

    private func setDefaultAudioDevice(
        _ deviceID: AudioDeviceID,
        selector: AudioObjectPropertySelector
    ) -> Bool {
        var address = propertyAddress(selector: selector)
        var mutableDeviceID = deviceID
        return AudioObjectSetPropertyData(
            systemObjectID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &mutableDeviceID
        ) == noErr
    }

    nonisolated private func propertyAddress(
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: element
        )
    }
}
