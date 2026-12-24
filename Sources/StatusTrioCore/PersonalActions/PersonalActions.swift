import AppKit

/// The panel releases its view when closed. Keep an active cleaning overlay
/// alive independently of that view.
@MainActor
final class PersonalActions: NSObject, ObservableObject {
    static let shared = PersonalActions()
    @Published private(set) var active: Set<QuickActionID> = []
    @Published private(set) var message: LocalizationKey?
    @Published private(set) var pending: Set<QuickActionID> = []
    @Published private var unavailable: Set<QuickActionID> = []
    private let presentation = DesktopPresentation()
    private var presentationTask: Task<Void, Never>?
    var needsPresentationCleanup: Bool { presentation.isActive || presentationTask != nil }

    private var restoreRequested = false

    private func changePresentation(restoreOnly: Bool) {
        if presentationTask != nil {
            if restoreOnly { restoreRequested = true }
            return
        }
        pending.insert(.demoMode)
        presentationTask = Task {
            let ok: Bool
            if restoreOnly {
                ok = await presentation.restore()
            } else {
                ok = await presentation.toggle()
            }
            var success = ok
            if restoreRequested, !restoreOnly, presentation.isActive {
                success = await presentation.restore()
            }
            restoreRequested = false
            if !success { message = .personalPresentationFailed }
            refresh([.demoMode])
            pending.remove(.demoMode)
            presentationTask = nil
        }
    }

    func finishPresentation() async {
        if presentationTask != nil {
            restoreRequested = true
            await presentationTask?.value
        } else if presentation.isActive {
            _ = await presentation.restore()
        }
    }

    static let localSendBundleID = "org.localsend.localsendApp"
    private let keyboardCleaning = KeyboardCleaning()
    private let screen = CleaningScreen()
    private var localSendPendingTask: Task<Void, Never>?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(stopAll),
            name: NSApplication.willTerminateNotification, object: nil)
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(self, selector: #selector(workspaceAppLaunched(_:)),
            name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        wsCenter.addObserver(self, selector: #selector(workspaceAppTerminated(_:)),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil)
    }

    @objc private func workspaceAppLaunched(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == Self.localSendBundleID else { return }
        finishLocalSendPending()
        unavailable.remove(.localSend)
        active.insert(.localSend)
    }

    @objc private func workspaceAppTerminated(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == Self.localSendBundleID else { return }
        finishLocalSendPending()
        let stillRunning = NSRunningApplication.runningApplications(withBundleIdentifier: Self.localSendBundleID)
            .contains { $0 != app && !$0.isTerminated }
        if stillRunning {
            active.insert(.localSend)
        } else {
            active.remove(.localSend)
        }
    }

    private func finishLocalSendPending() {
        localSendPendingTask?.cancel()
        localSendPendingTask = nil
        pending.remove(.localSend)
    }

    private func scheduleLocalSendPendingReset() {
        localSendPendingTask?.cancel()
        localSendPendingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            self.localSendPendingTask = nil
            self.pending.remove(.localSend)
            self.updateStates([.localSend])
        }
    }

    private static func readLocalSendState() -> Bool? {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: localSendBundleID)
            .contains { !$0.isTerminated }
        if running { return true }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: localSendBundleID) != nil else {
            return nil
        }
        return false
    }

    @objc private func screenChanged() {
        screen.updateDisplay()
    }

    @objc private func stopAll() {
        if active.contains(.cleanKeyboard) { stop(.cleanKeyboard) }
        if active.contains(.cleanScreen) { stop(.cleanScreen) }
    }

    func isOn(_ action: QuickActionID) -> Bool { active.contains(action) }

    func supports(_ action: QuickActionID) -> Bool { !unavailable.contains(action) }

    private var finderRead: Task<Void, Never>?

    func refresh(_ actions: [QuickActionID]) {
        if actions.contains(.showHiddenFiles), !pending.contains(.showHiddenFiles) {
            finderRead?.cancel()
            finderRead = Task {
                await NativeSwitches.refreshFinder()
                guard !Task.isCancelled, !pending.contains(.showHiddenFiles) else { return }
                updateStates([.showHiddenFiles])
            }
        }
        updateStates(actions)
    }

    private func updateStates(_ actions: [QuickActionID]) {
        var next = active
        var missing = unavailable
        for action in actions {
            let value: Bool?
            switch action {
            case .demoMode: value = presentation.isActive
            case .showHiddenFiles, .keyboardLight: value = NativeSwitches.read(action)
            case .localSend: value = Self.readLocalSendState()
            default: continue
            }
            if let value {
                missing.remove(action)
                if value { next.insert(action) } else { next.remove(action) }
            } else {
                missing.insert(action)
                next.remove(action)
            }
        }
        if next != active { active = next }
        if missing != unavailable { unavailable = missing }
    }

    func clearMessage() {
        if message != nil { message = nil }
    }

    func stopHiddenActions(keeping visible: [QuickActionID]) {
        if !visible.contains(.demoMode), needsPresentationCleanup {
            changePresentation(restoreOnly: true)
        }
        if active.contains(.cleanKeyboard), !visible.contains(.cleanKeyboard) { stop(.cleanKeyboard) }
        if active.contains(.cleanScreen), !visible.contains(.cleanScreen) { stop(.cleanScreen) }
    }

    private func stop(_ action: QuickActionID) {
        switch action {
        case .cleanKeyboard: keyboardCleaning.stop()
        case .cleanScreen: screen.hide()
        default: return
        }
        active.remove(action)
    }

    func toggle(_ action: QuickActionID, localization: Localization) {
        clearMessage()
        if action == .cleanKeyboard {
            if isOn(action) { stop(action); return }
            guard AXIsProcessTrusted() else { message = .personalAccessRequired; return }
            guard keyboardCleaning.start(onExit: { [weak self] in self?.stop(.cleanKeyboard) }) else {
                message = .personalKeyboardLockFailed
                return
            }
            active.insert(action)
            return
        }
        if action == .demoMode {
            guard !pending.contains(action) else { return }
            if !presentation.isActive, !AXIsProcessTrusted() {
                let factor = UserDefaults.standard.double(forKey: DesktopPresentation.factorKey)
                if factor != 1 { message = .personalAccessRequired; return }
            }
            changePresentation(restoreOnly: false)
            return
        }
        if action == .localSend {
            guard !pending.contains(action) else { return }
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.localSendBundleID)
                .filter { !$0.isTerminated }
            if !running.isEmpty {
                pending.insert(action)
                let accepted = running.allSatisfy { $0.terminate() }
                if !accepted {
                    pending.remove(action)
                    message = .personalSwitchFailed
                    updateStates([action])
                    return
                }
                scheduleLocalSendPendingReset()
                return
            }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.localSendBundleID) else {
                unavailable.insert(action)
                active.remove(action)
                message = .personalUnavailable
                return
            }
            pending.insert(action)
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] _, error in
                Task { @MainActor in
                    guard let self else { return }
                    if error != nil {
                        self.finishLocalSendPending()
                        self.message = .personalSwitchFailed
                    }
                    self.updateStates([action])
                }
            }
            scheduleLocalSendPendingReset()
            return
        }
        if action != .cleanScreen {
            guard !pending.contains(action) else { return }
            guard let before = NativeSwitches.read(action) else {
                message = .personalUnavailable
                refresh([action])
                return
            }
            if action == .showHiddenFiles { finderRead?.cancel() }
            pending.insert(action)
            Task {
                if let error = await NativeSwitches.change(action, to: !before) { message = error }
                refresh([action])
                pending.remove(action)
            }
            return
        }
        if isOn(action) { stop(action); return }
        let started = screen.show(localization: localization) { [weak self] in
            self?.stop(.cleanScreen)
        }
        if started { active.insert(action) } else { message = .personalUnavailable }
    }
}
