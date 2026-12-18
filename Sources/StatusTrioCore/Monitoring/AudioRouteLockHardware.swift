import CoreAudio
import Foundation

protocol AudioRouteLockObservation: AnyObject, Sendable {
    func stop()
}

/// The small direction-specific half of a route lock. The shared controller
/// owns the policy: UID resolution, reassertion, retry and contention backoff.
@MainActor
protocol AudioRouteLockHardware: AnyObject {
    func read() throws -> AudioRouteLockSnapshot
    func selectDefault(_ id: AudioDeviceID) throws
    func observe(
        _ notify: @escaping @Sendable (AudioRouteLockEvent) -> Void
    ) throws -> any AudioRouteLockObservation
}

@MainActor
final class CoreAudioInputRouteLockHardware: AudioRouteLockHardware {
    private let hardware: any AudioInputHardware

    init(hardware: any AudioInputHardware = CoreAudioInputHardware()) {
        self.hardware = hardware
    }

    func read() throws -> AudioRouteLockSnapshot {
        let reading = try hardware.read(includeDevices: true)
        let devices = (reading.devices ?? []).compactMap { device -> AudioRouteLockDevice? in
            guard let uid = device.uid, !uid.isEmpty else { return nil }
            return AudioRouteLockDevice(id: device.id, uid: uid)
        }
        return AudioRouteLockSnapshot(
            devices: devices,
            defaultDeviceIDs: [reading.defaultDeviceID]
        )
    }

    func selectDefault(_ id: AudioDeviceID) throws {
        try hardware.selectDefault(id)
    }

    func observe(
        _ notify: @escaping @Sendable (AudioRouteLockEvent) -> Void
    ) throws -> any AudioRouteLockObservation {
        let observation = try hardware.observe { event in
            switch event {
            case .defaultChanged:
                notify(.defaultChanged)
            case .devicesChanged:
                notify(.devicesChanged)
            case .serviceRestarted:
                notify(.serviceRestarted)
            case .controlsChanged:
                break
            }
        }
        return InputRouteLockObservation(observation)
    }
}

private final class InputRouteLockObservation: AudioRouteLockObservation, @unchecked Sendable {
    private let observation: any AudioInputObservation

    init(_ observation: any AudioInputObservation) {
        self.observation = observation
    }

    func stop() {
        observation.stop()
    }
}

/// Output locks follow both routes the existing output picker writes: the
/// normal default output and the system-alert output. Using the same
/// `CoreAudioOutputController` selection path keeps the macOS 15 API and the
/// legacy property fallback consistent with an ordinary panel selection.
@MainActor
final class CoreAudioOutputRouteLockHardware: AudioRouteLockHardware {
    private let outputController: CoreAudioOutputController

    init(outputController: CoreAudioOutputController = CoreAudioOutputController()) {
        self.outputController = outputController
    }

    func read() throws -> AudioRouteLockSnapshot {
        let devices = outputController.outputDevices().compactMap { device -> AudioRouteLockDevice? in
            guard let uid = device.uid, !uid.isEmpty else { return nil }
            return AudioRouteLockDevice(id: device.id, uid: uid)
        }
        return AudioRouteLockSnapshot(
            devices: devices,
            defaultDeviceIDs: outputController.defaultOutputRouteDeviceIDs()
        )
    }

    func selectDefault(_ id: AudioDeviceID) throws {
        guard outputController.selectOutputDevice(id) else {
            throw AudioInputHardwareError.unavailable
        }
    }

    func observe(
        _ notify: @escaping @Sendable (AudioRouteLockEvent) -> Void
    ) throws -> any AudioRouteLockObservation {
        let observation = CoreAudioOutputLockObservation()
        try observation.start(notify: notify)
        return observation
    }
}

private final class CoreAudioOutputLockObservation: AudioRouteLockObservation, @unchecked Sendable {
    private struct Registration {
        let objectID: AudioObjectID
        let address: AudioObjectPropertyAddress
        let queue: DispatchQueue
        let block: AudioObjectPropertyListenerBlock
    }

    private let stateLock = NSLock()
    private let queue = DispatchQueue(
        label: "com.status-trio.audio-output-lock-listeners",
        qos: .utility
    )
    private let systemObject = AudioObjectID(kAudioObjectSystemObject)
    private var registrations: [Registration] = []
    private var stopped = false

    func start(notify: @escaping @Sendable (AudioRouteLockEvent) -> Void) throws {
        let essential: [(AudioObjectPropertySelector, AudioRouteLockEvent)] = [
            (kAudioHardwarePropertyDefaultOutputDevice, .defaultChanged),
            (kAudioHardwarePropertyDefaultSystemOutputDevice, .defaultChanged),
            (kAudioHardwarePropertyDevices, .devicesChanged),
        ]
        for (selector, event) in essential {
            let status = addListener(selector: selector, event: event, notify: notify)
            guard status == noErr else {
                stop()
                throw AudioInputHardwareError.osStatus(status)
            }
        }
        // Recovery cue only; older/restricted HALs must not disable the two
        // route observers that make the lock work at all.
        _ = addListener(
            selector: kAudioHardwarePropertyServiceRestarted,
            event: .serviceRestarted,
            notify: notify
        )
    }

    private func addListener(
        selector: AudioObjectPropertySelector,
        event: AudioRouteLockEvent,
        notify: @escaping @Sendable (AudioRouteLockEvent) -> Void
    ) -> OSStatus {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            self.stateLock.lock()
            let active = !self.stopped
            self.stateLock.unlock()
            if active { notify(event) }
        }
        let status = AudioObjectAddPropertyListenerBlock(systemObject, &address, queue, block)
        guard status == noErr else { return status }
        stateLock.lock()
        registrations.append(Registration(
            objectID: systemObject,
            address: address,
            queue: queue,
            block: block
        ))
        stateLock.unlock()
        return noErr
    }

    func stop() {
        stateLock.lock()
        guard !stopped else {
            stateLock.unlock()
            return
        }
        stopped = true
        let pending = registrations
        registrations.removeAll()
        stateLock.unlock()

        for registration in pending {
            var address = registration.address
            AudioObjectRemovePropertyListenerBlock(
                registration.objectID,
                &address,
                registration.queue,
                registration.block
            )
        }
    }
}
