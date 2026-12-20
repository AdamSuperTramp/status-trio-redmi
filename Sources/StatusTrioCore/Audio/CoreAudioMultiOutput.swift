import CoreAudio
import Foundation

/// Volume and mute state of one Core Audio output device, read through the
/// same rules for a normal device and for a member of a multi-output device.
enum CoreAudioDeviceVolume {
    nonisolated static func scalar(
        for deviceID: AudioDeviceID,
        client: any CoreAudioClient
    ) -> Float32? {
        let mainVolume = client.readFloat32(
            objectID: deviceID,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )
        if let mainVolume, isValid(mainVolume),
           client.isPropertySettable(
               objectID: deviceID,
               selector: kAudioDevicePropertyVolumeScalar,
               scope: kAudioObjectPropertyScopeOutput,
               element: kAudioObjectPropertyElementMain
           ) {
            return mainVolume
        }

        let channelVolumes: [Float32] = client.outputChannelElements(deviceID: deviceID).compactMap { element -> Float32? in
            guard client.isPropertySettable(
                objectID: deviceID,
                selector: kAudioDevicePropertyVolumeScalar,
                scope: kAudioObjectPropertyScopeOutput,
                element: element
            ) else { return nil }
            guard let value = client.readFloat32(
                objectID: deviceID,
                selector: kAudioDevicePropertyVolumeScalar,
                scope: kAudioObjectPropertyScopeOutput,
                element: element
            ), isValid(value) else { return nil }
            return value
        }

        guard !channelVolumes.isEmpty else { return nil }
        return channelVolumes.reduce(Float32(0), +) / Float32(channelVolumes.count)
    }

    nonisolated static func canSetVolume(
        for deviceID: AudioDeviceID,
        client: any CoreAudioClient
    ) -> Bool {
        let elements = [kAudioObjectPropertyElementMain]
            + client.outputChannelElements(deviceID: deviceID)
        return elements.contains {
            client.isPropertySettable(
                objectID: deviceID,
                selector: kAudioDevicePropertyVolumeScalar,
                scope: kAudioObjectPropertyScopeOutput,
                element: $0
            )
        }
    }

    nonisolated static func canMute(
        for deviceID: AudioDeviceID,
        client: any CoreAudioClient
    ) -> Bool {
        let elements = [kAudioObjectPropertyElementMain]
            + client.outputChannelElements(deviceID: deviceID)
        return elements.contains {
            client.isPropertySettable(
                objectID: deviceID,
                selector: kAudioDevicePropertyMute,
                scope: kAudioObjectPropertyScopeOutput,
                element: $0
            )
        }
    }

    nonisolated static func isMuted(
        for deviceID: AudioDeviceID,
        client: any CoreAudioClient
    ) -> Bool {
        let elements = [kAudioObjectPropertyElementMain]
            + client.outputChannelElements(deviceID: deviceID)
        for element in elements {
            if let value = client.readUInt32(
                objectID: deviceID,
                selector: kAudioDevicePropertyMute,
                scope: kAudioObjectPropertyScopeOutput,
                element: element
            ) {
                return value != 0
            }
        }
        return false
    }

    nonisolated static func isValid(_ value: Float32) -> Bool {
        value.isFinite && (0...1).contains(value)
    }
}

struct MultiOutputAdjustment: Equatable, Sendable {
    let aggregate: AudioDeviceID
    let primary: AudioDeviceID
    let follower: AudioDeviceID
    let target: Float32
    let previous: Float32
}

struct CoreAudioMultiOutputReading: Equatable, Sendable {
    let adjustment: MultiOutputAdjustment?
    let scalar: Double?
    let canSetVolume: Bool
    let canMute: Bool
    let isMuted: Bool
}

/// macOS Multi-Output Devices are stacked aggregate devices. Core Audio gives
/// the aggregate no volume or mute property, so the system disables its volume
/// slider; the member output devices still expose their own properties.
enum CoreAudioMultiOutput {
    /// The member device IDs when `deviceID` is a stacked aggregate (a macOS
    /// Multi-Output Device); `nil` for every other device.
    nonisolated static func memberDeviceIDs(
        for deviceID: AudioDeviceID,
        client: any CoreAudioClient
    ) -> [AudioDeviceID]? {
        guard let uids = client.stackedAggregateSubDeviceUIDs(deviceID: deviceID) else {
            return nil
        }
        guard !uids.isEmpty else { return [] }

        var idsByUID: [String: AudioDeviceID] = [:]
        for id in client.audioDeviceIDs() {
            guard let uid = client.readString(
                objectID: id,
                selector: kAudioDevicePropertyDeviceUID,
                scope: kAudioObjectPropertyScopeGlobal,
                element: kAudioObjectPropertyElementMain
            ) else { continue }
            idsByUID[uid] = id
        }
        return uids.compactMap { idsByUID[$0] }
    }

    nonisolated static func primaryID(
        for deviceID: AudioDeviceID, members: [AudioDeviceID], client: any CoreAudioClient
    ) -> AudioDeviceID? {
        guard let uid = client.readString(
            objectID: deviceID, selector: kAudioAggregateDevicePropertyMainSubDevice,
            scope: kAudioObjectPropertyScopeGlobal, element: kAudioObjectPropertyElementMain
        ), !uid.isEmpty else { return nil }
        return members.first {
            client.readString(
                objectID: $0, selector: kAudioDevicePropertyDeviceUID,
                scope: kAudioObjectPropertyScopeGlobal, element: kAudioObjectPropertyElementMain
            ) == uid
        }
    }

    nonisolated static func reading(
        deviceID: AudioDeviceID,
        client: any CoreAudioClient
    ) -> CoreAudioMultiOutputReading? {
        guard let memberIDs = memberDeviceIDs(for: deviceID, client: client) else {
            return nil
        }

        let primary = primaryID(for: deviceID, members: memberIDs, client: client)
        var volumes: [AudioDeviceID: Float32] = [:]
        for id in memberIDs where client.isDeviceAlive(id) {
            volumes[id] = CoreAudioDeviceVolume.scalar(for: id, client: client)
        }
        let canSetVolume = memberIDs.contains { CoreAudioDeviceVolume.canSetVolume(for: $0, client: client) }
        let mainVolume = primary.flatMap { volumes[$0] }
        // Keep the legacy display fallback, but never use an average as a command.
        let scalar = mainVolume.map(Double.init) ?? (volumes.isEmpty ? nil :
            Double(volumes.values.reduce(0, +)) / Double(volumes.count))
        var adjustment: MultiOutputAdjustment?
        if let primary, let target = mainVolume, memberIDs.count == 2,
           let follower = memberIDs.first(where: { $0 != primary }),
           let previous = volumes[follower],
           (Double(target) * 100).rounded() != (Double(previous) * 100).rounded() {
            adjustment = MultiOutputAdjustment(
                aggregate: deviceID, primary: primary, follower: follower, target: target, previous: previous
            )
        }

        var canMute = false
        var muteCapableCount = 0
        var mutedCount = 0
        for memberID in memberIDs where CoreAudioDeviceVolume.canMute(for: memberID, client: client) {
            canMute = true
            muteCapableCount += 1
            if CoreAudioDeviceVolume.isMuted(for: memberID, client: client) {
                mutedCount += 1
            }
        }

        return CoreAudioMultiOutputReading(
            adjustment: adjustment,
            scalar: scalar,
            canSetVolume: canSetVolume,
            canMute: canMute,
            isMuted: muteCapableCount > 0 && mutedCount == muteCapableCount
        )
    }
}
