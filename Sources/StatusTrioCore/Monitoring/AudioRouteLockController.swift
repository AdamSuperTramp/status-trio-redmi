import CoreAudio
import Foundation
import os

private let audioRouteLockLogger = Logger(
    subsystem: "com.lingsmbp.StatusTrio",
    category: "AudioRouteLock"
)

@MainActor
protocol AudioRouteLockControlling: AnyObject {
    var diagnostic: AudioRouteLockDiagnostic { get }
    func setLockTarget(_ uid: String?)
    func recover()
    func stop()
}

extension AudioRouteLockControlling {
    var diagnostic: AudioRouteLockDiagnostic {
        AudioRouteLockDiagnostic(status: "unknown", correctionCount: 0, lastEvent: nil)
    }
}

/// Keeps every system default route in one direction on the locked device.
///
/// This is deliberately event-driven: the only timers are bounded retries for
/// a failed HAL read/write and a contention backoff. Reasserting when the
/// target is already current is a no-op, because changing a default route
/// fires the same property notification we are observing.
@MainActor
final class AudioRouteLockController: AudioRouteLockControlling {
    private let hardware: any AudioRouteLockHardware
    private let retryDelay: Duration
    private let maxRetryAttempts: Int
    private let contentionWindow: TimeInterval
    private let contentionLimit: Int
    private let contentionBackoff: Duration
    private let sleep: @Sendable (Duration) async throws -> Void
    private let now: () -> Date

    private var targetUID: String?
    private var observation: (any AudioRouteLockObservation)?
    private var retryTask: Task<Void, Never>?
    private var retryAttempts = 0
    private var backoffTask: Task<Void, Never>?
    private var isBackingOff = false
    private var recentCorrectionAttempts: [Date] = []
    private var isStopped = false
    private(set) var diagnosticState = AudioRouteLockDiagnostic(status: "unlocked", correctionCount: 0, lastEvent: nil)
    var diagnostic: AudioRouteLockDiagnostic { diagnosticState }

    init(
        hardware: any AudioRouteLockHardware,
        retryDelay: Duration = .milliseconds(500),
        maxRetryAttempts: Int = 3,
        contentionWindow: TimeInterval = 10,
        contentionLimit: Int = 8,
        contentionBackoff: Duration = .seconds(60),
        now: @escaping () -> Date = Date.init,
        sleep: @escaping @Sendable (Duration) async throws -> Void = {
            try await Task.sleep(for: $0)
        }
    ) {
        self.hardware = hardware
        self.retryDelay = retryDelay
        self.maxRetryAttempts = max(0, maxRetryAttempts)
        self.contentionWindow = max(0, contentionWindow)
        self.contentionLimit = max(1, contentionLimit)
        self.contentionBackoff = contentionBackoff
        self.now = now
        self.sleep = sleep
    }

    func setLockTarget(_ uid: String?) {
        guard !isStopped else { return }
        let normalized = uid?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextUID = normalized?.isEmpty == false ? normalized : nil
        guard nextUID != targetUID else { return }

        targetUID = nextUID
        retryAttempts = 0
        diagnosticState = AudioRouteLockDiagnostic(status: nextUID == nil ? "unlocked" : "waiting", correctionCount: 0, lastEvent: nil)
        cancelRetry()
        cancelBackoff()
        recentCorrectionAttempts.removeAll()

        guard nextUID != nil else {
            stopObservation()
            return
        }
        reconcile()
    }

    func recover() {
        guard !isStopped, targetUID != nil else { return }
        retryAttempts = 0
        cancelRetry()
        cancelBackoff()
        recentCorrectionAttempts.removeAll()
        reconcile()
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        targetUID = nil
        cancelRetry()
        cancelBackoff()
        stopObservation()
    }

    private func reconcile() {
        guard !isStopped, let targetUID, !isBackingOff else { return }
        guard ensureObservation() else { return }

        do {
            let reading = try hardware.read()
            guard let target = reading.devices.first(where: { $0.uid == targetUID }) else {
                // Waiting for the locked device is intentional. Never retarget or
                // write to the system's temporary replacement.
                retryAttempts = 0
                cancelRetry()
                return
            }
            guard !isTargetActive(reading, id: target.id) else {
                diagnosticState = AudioRouteLockDiagnostic(status: "locked", correctionCount: diagnosticState.correctionCount, lastEvent: diagnosticState.lastEvent)
                retryAttempts = 0
                cancelRetry()
                return
            }

            guard recordCorrectionAttempt() else { return }
            do {
                try hardware.selectDefault(target.id)
                diagnosticState = AudioRouteLockDiagnostic(status: "corrected", correctionCount: diagnosticState.correctionCount + 1, lastEvent: "defaultChanged")
                retryAttempts = 0
                cancelRetry()
            } catch {
                audioRouteLockLogger.error(
                    "failed to restore the locked input: \(String(describing: error), privacy: .public)"
                )
                scheduleRetry()
            }
        } catch {
            audioRouteLockLogger.error(
                "failed to read input devices for the lock: \(String(describing: error), privacy: .public)"
            )
            scheduleRetry()
        }
    }

    private func ensureObservation() -> Bool {
        if observation != nil { return true }
        guard targetUID != nil, !isStopped else { return false }

        do {
            observation = try hardware.observe { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.receive(event)
                }
            }
            return true
        } catch {
            audioRouteLockLogger.error(
                "failed to observe the default routes: \(String(describing: error), privacy: .public)"
            )
            scheduleRetry()
            return false
        }
    }

    private func receive(_ event: AudioRouteLockEvent) {
        diagnosticState = AudioRouteLockDiagnostic(status: "event", correctionCount: diagnosticState.correctionCount, lastEvent: String(describing: event))
        guard !isStopped, targetUID != nil else { return }
        switch event {
        case .defaultChanged, .devicesChanged, .serviceRestarted:
            retryAttempts = 0
            reconcile()
        }
    }

    /// Input has one default route; output has the normal and system-alert
    /// outputs. Every route must resolve to the target, not just the main one.
    private func isTargetActive(_ reading: AudioRouteLockSnapshot, id: AudioDeviceID) -> Bool {
        guard !reading.defaultDeviceIDs.isEmpty else { return false }
        return reading.defaultDeviceIDs.allSatisfy { $0 == id }
    }

    /// Allows a bounded number of corrections in a short window. If another
    /// process keeps moving the input back, back off instead of fighting it.
    private func recordCorrectionAttempt() -> Bool {
        let timestamp = now()
        recentCorrectionAttempts.removeAll {
            timestamp.timeIntervalSince($0) > contentionWindow
        }
        guard recentCorrectionAttempts.count < contentionLimit else {
            recentCorrectionAttempts.removeAll()
            beginBackoff()
            return false
        }
        recentCorrectionAttempts.append(timestamp)
        return true
    }

    private func beginBackoff() {
        guard !isStopped else { return }
        isBackingOff = true
        diagnosticState = AudioRouteLockDiagnostic(status: "backingOff", correctionCount: diagnosticState.correctionCount, lastEvent: "contention")
        cancelRetry()
        backoffTask?.cancel()
        backoffTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.sleep(self.contentionBackoff)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self.backoffTask = nil
            self.isBackingOff = false
            self.retryAttempts = 0
            self.reconcile()
        }
    }

    private func scheduleRetry() {
        guard !isStopped, targetUID != nil, retryTask == nil,
              retryAttempts < maxRetryAttempts
        else { return }
        retryAttempts += 1
        retryTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.sleep(self.retryDelay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self.retryTask = nil
            self.reconcile()
        }
    }

    private func cancelRetry() {
        retryTask?.cancel()
        retryTask = nil
    }

    private func cancelBackoff() {
        backoffTask?.cancel()
        backoffTask = nil
        isBackingOff = false
    }

    private func stopObservation() {
        observation?.stop()
        observation = nil
    }
}
