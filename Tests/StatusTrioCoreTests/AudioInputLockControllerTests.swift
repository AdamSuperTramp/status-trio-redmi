import AudioToolbox
import XCTest
@testable import StatusTrioCore

@MainActor
final class AudioInputLockControllerTests: XCTestCase {
    private let builtIn = AudioInputDevice(
        id: AudioDeviceID(1),
        uid: "built-in",
        name: "MacBook Pro Microphone"
    )
    private let bluetooth = AudioInputDevice(
        id: AudioDeviceID(2),
        uid: "bluetooth",
        name: "Headset"
    )

    func testLockSwitchesToTheTargetAndItsOwnNotificationIsIdempotent() async {
        let hardware = LockFakeAudioInputHardware(
            devices: [builtIn, bluetooth],
            defaultDeviceID: bluetooth.id
        )
        let controller = AudioInputLockController(hardware: hardware)
        defer { controller.stop() }

        controller.setLockTarget("built-in")
        XCTAssertEqual(hardware.defaultDeviceID, builtIn.id)
        XCTAssertEqual(hardware.selectTargets, [builtIn.id])
        XCTAssertEqual(hardware.observationCount, 1)

        hardware.emit(.defaultChanged)
        await settle()

        XCTAssertEqual(hardware.selectTargets, [builtIn.id], "the echo from our own write must not write again")
    }

    func testTargetArrivingLaterIsAppliedWhenTheDeviceListChanges() async {
        let hardware = LockFakeAudioInputHardware(
            devices: [bluetooth],
            defaultDeviceID: bluetooth.id
        )
        let controller = AudioInputLockController(hardware: hardware)
        defer { controller.stop() }

        controller.setLockTarget("built-in")
        XCTAssertTrue(hardware.selectTargets.isEmpty, "an absent target must not write to another device")
        XCTAssertEqual(hardware.observationCount, 1)

        hardware.setDevices([builtIn, bluetooth], defaultDeviceID: bluetooth.id)
        hardware.emit(.devicesChanged)
        await settle()

        XCTAssertEqual(hardware.defaultDeviceID, builtIn.id)
        XCTAssertEqual(hardware.selectTargets, [builtIn.id])
    }

    func testSystemSwitchIsRestoredWhileLockedAndUnlockDoesNotRestoreOldState() async {
        let hardware = LockFakeAudioInputHardware(
            devices: [builtIn, bluetooth],
            defaultDeviceID: builtIn.id
        )
        let controller = AudioInputLockController(hardware: hardware)
        defer { controller.stop() }

        controller.setLockTarget("built-in")
        hardware.setDefaultDeviceID(bluetooth.id)
        hardware.emit(.defaultChanged)
        await settle()
        XCTAssertEqual(hardware.defaultDeviceID, builtIn.id)
        XCTAssertEqual(hardware.selectTargets, [builtIn.id])

        hardware.setDefaultDeviceID(bluetooth.id)
        controller.setLockTarget(nil)
        hardware.emit(.defaultChanged)
        await settle()

        XCTAssertEqual(hardware.defaultDeviceID, bluetooth.id, "unlocking hands control back to the system")
        XCTAssertEqual(hardware.selectTargets, [builtIn.id])
        XCTAssertTrue(hardware.observationStopped)
    }

    func testAudioServiceRestartReappliesTheLock() async {
        let hardware = LockFakeAudioInputHardware(
            devices: [builtIn, bluetooth],
            defaultDeviceID: builtIn.id
        )
        let controller = AudioInputLockController(hardware: hardware)
        defer { controller.stop() }

        controller.setLockTarget("built-in")
        hardware.setDefaultDeviceID(bluetooth.id)
        hardware.emit(.serviceRestarted)
        await settle()

        XCTAssertEqual(hardware.defaultDeviceID, builtIn.id)
        XCTAssertEqual(hardware.selectTargets, [builtIn.id])
    }

    func testFailedSelectIsRetriedAndStopsAfterTheBudget() async {
        let hardware = LockFakeAudioInputHardware(
            devices: [builtIn, bluetooth],
            defaultDeviceID: bluetooth.id
        )
        hardware.failNextSelects(1)
        let controller = AudioInputLockController(
            hardware: hardware,
            retryDelay: .milliseconds(1),
            maxRetryAttempts: 3
        )
        defer { controller.stop() }

        controller.setLockTarget("built-in")
        XCTAssertEqual(hardware.selectTargets.count, 1)

        await waitUntil { hardware.defaultDeviceID == self.builtIn.id }
        XCTAssertEqual(hardware.selectTargets.count, 2)
        XCTAssertEqual(hardware.defaultDeviceID, builtIn.id)

        let failing = LockFakeAudioInputHardware(
            devices: [builtIn, bluetooth],
            defaultDeviceID: bluetooth.id
        )
        failing.failNextSelects(100)
        let failingController = AudioInputLockController(
            hardware: failing,
            maxRetryAttempts: 2,
            sleep: { _ in await Task.yield() }
        )
        defer { failingController.stop() }

        failingController.setLockTarget("built-in")
        await settle()
        XCTAssertEqual(
            failing.selectTargets.count,
            3,
            "the initial attempt plus two retries; the next external event starts a new budget"
        )

        failing.emit(.devicesChanged)
        await settle()
        XCTAssertGreaterThan(failing.selectTargets.count, 3)
    }

    func testContentionBacksOffThenRetriesAfterTheBackoff() async {
        let hardware = LockFakeAudioInputHardware(
            devices: [builtIn, bluetooth],
            defaultDeviceID: bluetooth.id
        )
        let controller = AudioInputLockController(
            hardware: hardware,
            contentionLimit: 2,
            contentionBackoff: .milliseconds(60)
        )
        defer { controller.stop() }

        controller.setLockTarget("built-in")
        XCTAssertEqual(hardware.selectTargets.count, 1)

        hardware.setDefaultDeviceID(bluetooth.id)
        hardware.emit(.defaultChanged)
        await settle()
        XCTAssertEqual(hardware.selectTargets.count, 2)

        hardware.setDefaultDeviceID(bluetooth.id)
        hardware.emit(.defaultChanged)
        await settle()
        XCTAssertEqual(hardware.selectTargets.count, 2, "the contention limit backs off instead of fighting")
        XCTAssertEqual(hardware.defaultDeviceID, bluetooth.id)

        hardware.emit(.defaultChanged)
        await settle()
        XCTAssertEqual(hardware.selectTargets.count, 2, "events during backoff must not write")

        await waitUntil(timeout: .milliseconds(500)) {
            hardware.defaultDeviceID == self.builtIn.id
        }
        XCTAssertEqual(hardware.defaultDeviceID, builtIn.id)
        XCTAssertEqual(hardware.selectTargets.count, 3)
    }

    private func settle() async {
        for _ in 0..<30 { await Task.yield() }
    }

    private func waitUntil(
        timeout: Duration = .milliseconds(500),
        _ predicate: @escaping () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !predicate(), clock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

private final class LockFakeAudioInputHardware: AudioInputHardware, @unchecked Sendable {
    private let stateLock = NSLock()
    private var devices: [AudioInputDevice]
    private var defaultID: AudioDeviceID?
    private var selectIDs: [AudioDeviceID] = []
    private var remainingSelectFailures = 0
    private var observations: [LockFakeAudioInputObservation] = []

    init(devices: [AudioInputDevice], defaultDeviceID: AudioDeviceID?) {
        self.devices = devices
        self.defaultID = defaultDeviceID
    }

    var defaultDeviceID: AudioDeviceID? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return defaultID
    }

    var selectTargets: [AudioDeviceID] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return selectIDs
    }

    var observationCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return observations.count
    }

    var observationStopped: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return observations.first?.isStopped ?? false
    }

    func setDevices(_ devices: [AudioInputDevice], defaultDeviceID: AudioDeviceID?) {
        stateLock.lock()
        self.devices = devices
        self.defaultID = defaultDeviceID
        stateLock.unlock()
    }

    func setDefaultDeviceID(_ id: AudioDeviceID) {
        stateLock.lock()
        defaultID = id
        stateLock.unlock()
    }

    func failNextSelects(_ count: Int) {
        stateLock.lock()
        remainingSelectFailures = count
        stateLock.unlock()
    }

    func emit(_ event: AudioInputEvent) {
        stateLock.lock()
        let current = observations
        stateLock.unlock()
        current.forEach { $0.emit(event) }
    }

    func read(includeDevices: Bool) throws -> AudioInputReading {
        stateLock.lock()
        let devices = includeDevices ? self.devices : nil
        let defaultID = self.defaultID
        let defaultName = self.devices.first { $0.id == defaultID }?.name
        stateLock.unlock()
        return AudioInputReading(
            devices: devices,
            defaultDeviceID: defaultID,
            deviceName: defaultName,
            scalar: 0.5,
            canSetVolume: true,
            muteState: .unmuted,
            canSetMute: true
        )
    }

    func readDefaultInputUsage() throws -> AudioInputUsageReading {
        AudioInputUsageReading(defaultDeviceID: defaultDeviceID, isDefaultInputInUse: false)
    }

    func selectDefault(_ id: AudioDeviceID) throws {
        stateLock.lock()
        selectIDs.append(id)
        if remainingSelectFailures > 0 {
            remainingSelectFailures -= 1
            stateLock.unlock()
            throw AudioInputHardwareError.unavailable
        }
        defaultID = id
        stateLock.unlock()
    }

    func setScalar(_ scalar: Double, on id: AudioDeviceID) throws {}
    func setMuted(_ muted: Bool, on id: AudioDeviceID) throws {}

    func observe(_ notify: @escaping @Sendable (AudioInputEvent) -> Void) throws
        -> any AudioInputObservation
    {
        let observation = LockFakeAudioInputObservation(notify: notify)
        stateLock.lock()
        observations.append(observation)
        stateLock.unlock()
        return observation
    }
}

private final class LockFakeAudioInputObservation: AudioInputObservation, @unchecked Sendable {
    private let stateLock = NSLock()
    private let notify: @Sendable (AudioInputEvent) -> Void
    private var stopped = false

    init(notify: @escaping @Sendable (AudioInputEvent) -> Void) {
        self.notify = notify
    }

    var isStopped: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stopped
    }

    func setCurrentDevice(_ id: AudioDeviceID?) throws {}

    func stop() {
        stateLock.lock()
        stopped = true
        stateLock.unlock()
    }

    func emit(_ event: AudioInputEvent) {
        stateLock.lock()
        let shouldNotify = !stopped
        stateLock.unlock()
        if shouldNotify { notify(event) }
    }
}
