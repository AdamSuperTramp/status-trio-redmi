import Foundation

@MainActor
final class RedmiBrightness {
    static let changed = Notification.Name("com.lingsmbp.StatusTrio.dev.redmiair.brightnessChanged")
    private let publish: (Double?) -> Void
    // Owned by the monitor across short-lived coordinators. The displayed
    // value stays in cachedStates; this never confirms or authorizes a write.
    final class PreviewWindow {
        var expiry: ContinuousClock.Instant?
        func isFresh(at instant: ContinuousClock.Instant = .now) -> Bool {
            guard let expiry else { return false }
            return instant < expiry
        }
    }
    private let previewWindow: PreviewWindow
    private var pending: Int?
    private var pendingSilentOSD = false
    private var refreshAfterKey = false
    private var active: Task<Void, Never>?
    private var observer: NSObjectProtocol?
    private var confirmation: Task<Void, Never>?
    private var writing: Int?
    private var nextRead = ContinuousClock.now

    init(previewWindow: PreviewWindow = PreviewWindow(), publish: @escaping (Double?) -> Void) {
        self.previewWindow = previewWindow
        self.publish = publish
    }

    func start() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.changed, object: "org.hammerspoon.Hammerspoon", queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.observer != nil else { return }
                self.previewWindow.expiry = nil
                self.pending = nil
                self.refreshAfterKey = true
                if self.active == nil { self.confirmAfterPause() }
            }
        }
        nextRead = .now
        if RedmiVolumeReader.lanUID != nil, previewWindow.isFresh() {
            confirmAfterPause(delay: .milliseconds(1250))
        } else {
            refresh()
        }
    }

    func stop() {
        if let observer { DistributedNotificationCenter.default().removeObserver(observer) }
        observer = nil
        confirmation?.cancel()
        confirmation = nil
        writing = nil
        active?.cancel()
        active = nil
        pending = nil
        pendingSilentOSD = false
        refreshAfterKey = false
    }

    func refresh() {
        if confirmation == nil, ContinuousClock.now >= nextRead { drain(preview: true) }
    }

    func setBrightness(_ value: Double, silentOSD: Bool = false) {
        guard value.isFinite, observer != nil else { return }
        previewWindow.expiry = nil
        let level = max(1, Int((min(1, max(0, value)) * 100).rounded()))
        confirmation?.cancel()
        confirmation = nil
        refreshAfterKey = false
        if level == writing {
            pending = nil
            pendingSilentOSD = false
        } else {
            pending = level
            pendingSilentOSD = silentOSD
        }
        drain()
    }

    // Only the last target needs a full MediaTek read. Keep it out of the
    // shared control lock during a drag or a burst of keyboard events.
    private func confirmAfterPause(delay: Duration = .milliseconds(350)) {
        confirmation?.cancel()
        confirmation = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.confirmation = nil
            // A source switch owns the display. Defer only the speculative
            // on-open verification, never the confirmation of a brightness write.
            if delay == .milliseconds(1250), SignalMonitor.shared.switching != nil {
                self.confirmAfterPause(delay: .milliseconds(1500))
                return
            }
            self.drain()
        }
    }

    private func drain(preview: Bool = false) {
        guard observer != nil, active == nil else { return }
        let target = pending
        let silentOSD = pendingSilentOSD
        writing = target
        pending = nil
        pendingSilentOSD = false
        refreshAfterKey = false
        active = Task { [weak self] in
            // Keep the one-second MediaTek read off the initial interaction path.
            // The paired settings are provisional. A visible panel still verifies
            // the hardware, and writes and keyboard changes never use the preview.
            if preview, target == nil, let value = await RedmiPanelSnapshot.read()?.backlight {
                guard let self, !Task.isCancelled else { return }
                self.active = nil
                if self.pending != nil { self.drain() }
                else if self.refreshAfterKey { self.confirmAfterPause() }
                else {
                    self.confirmAfterPause(delay: .milliseconds(1250))
                    self.previewWindow.expiry = ContinuousClock.now.advanced(by: .seconds(5))
                    self.publish(value)
                }
                return
            }
            guard !Task.isCancelled else { return }
            let result = await Self.perform(target, fast: target != nil, silentOSD: silentOSD)
            guard let self, !Task.isCancelled else { return }
            self.active = nil
            self.writing = nil
            self.nextRead = ContinuousClock.now.advanced(by: .milliseconds(result == nil ? 2000 : 350))
            if result == nil { self.pending = nil }
            if self.pending != nil {
                self.drain()
            } else if self.refreshAfterKey || (target != nil && result != nil) {
                self.confirmAfterPause()
            } else {
                self.previewWindow.expiry = result == nil ? nil : ContinuousClock.now.advanced(by: .seconds(5))
                self.publish(result)
            }
        }
    }

    nonisolated static func perform(_ target: Int?, fast: Bool = false, silentOSD: Bool = false) async -> Double? {
        let helper = NSHomeDirectory() + "/Projects/mac-control/devices/redmi-g-pro-32u/usb_brightness.py"
        guard !Task.isCancelled, case .exited(let output) = await BoundedProcessInvocation.run(
            executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/python3"),
            arguments: [helper] + RedmiVolumeReader.transportArguments + (silentOSD ? ["--silent-osd"] : []) + (fast ? ["--write"] : []) + (target.map { [String($0)] } ?? []),
            timeout: .seconds(6), outputLimit: 4096
        ), let level = Int(String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)),
           (0...100).contains(level) else { return nil }
        return Double(level) / 100
    }
}
