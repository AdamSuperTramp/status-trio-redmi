import AppKit

/// Store the original settings before changing any setting, including across a crash.
struct DesktopPresentation {
    static let factorKey = "quickActions.presentationPointerFactor"
    static let factors = [1.0, 1.5, 2.0, 2.5, 3.0, 4.0]

    struct State: Codable, Equatable {
        var iconsHidden: Bool
        var dockAutoHides: Bool
        var pointer: Double? = nil
        static let presenting = State(iconsHidden: true, dockAutoHides: true)
    }

    var defaults: UserDefaults = .standard
    var read: () -> State? = { DesktopPreferences.read() }
    var setIconsHidden: (Bool) -> Bool = DesktopPreferences.setIconsHidden
    var setDockAutoHide: (Bool) -> Bool = DesktopPreferences.setDockAutoHide
    var setPointer: @MainActor (Double) async -> Bool = AccessibilitySwitches.setPointer
    private let key = "personalActions.desktopBeforePresentation"

    private var saved: State? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    var isActive: Bool { saved != nil }

    @MainActor
    func toggle() async -> Bool {
        if isActive { return await restore() }
        guard let before = read(), let data = try? JSONEncoder().encode(before) else { return false }
        defaults.set(data, forKey: key)
        var target = State.presenting
        let configured = defaults.double(forKey: Self.factorKey)
        let factor = Self.factors.contains(configured) ? configured : 2
        target.pointer = before.pointer.map { min(4, $0 * factor) }
        guard saved == before, await write(target) else {
            _ = await restore()
            return false
        }
        // Dock and WindowManager publish asynchronously. Never reapply after
        // the user has removed the tile or the application has begun restoring.
        for attempt in 1...2 {
            try? await Task.sleep(for: .milliseconds(500))
            guard saved == before else { return false }
            guard !Task.isCancelled else { break }
            guard let state = read() else { continue }
            if attempt == 1, let scale = target.pointer, scale != before.pointer,
               state.pointer == before.pointer {
                // Correct a single reset to the original size, never an arbitrary user change.
                guard await setPointer(scale) else { break }
                continue
            }
            if matches(state, target) { return true }
        }
        _ = await restore()
        return false
    }

    @MainActor
    func restore() async -> Bool {
        guard let before = saved else { return true }
        guard await write(before) else { return false }
        for delay in [0, 150, 350] {
            if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
            if let current = read(), matches(current, before) {
                defaults.removeObject(forKey: key)
                return true
            }
        }
        return false
    }

    @MainActor
    private func write(_ target: State) async -> Bool {
        guard let current = read() else { return false }
        let iconsOK = current.iconsHidden == target.iconsHidden || setIconsHidden(target.iconsHidden)
        let dockOK = current.dockAutoHides == target.dockAutoHides || setDockAutoHide(target.dockAutoHides)
        if let scale = target.pointer, current.pointer != scale, !(await setPointer(scale)) { return false }
        return iconsOK && dockOK
    }

    private func matches(_ after: State, _ target: State) -> Bool {
        guard after.iconsHidden == target.iconsHidden,
              after.dockAutoHides == target.dockAutoHides else { return false }
        guard let scale = target.pointer else { return true }
        return after.pointer.map { abs($0 - scale) < 0.01 } ?? false
    }
}

private enum DesktopPreferences {
    private static var domain: CFString { "com.apple.WindowManager" as CFString }
    private static var key: CFString { "HideDesktop" as CFString }
    private typealias ReadDock = @convention(c) () -> Bool
    private typealias WriteDock = @convention(c) (Bool) -> Void

    static func read() -> DesktopPresentation.State? {
        guard let getter = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockGetAutoHideEnabled"),
              CFPreferencesAppSynchronize(domain) else { return nil }
        let hidden = CFPreferencesGetAppBooleanValue(key, domain, nil)
        guard let pointer = AccessibilitySwitches.pointer else { return nil }
        return .init(iconsHidden: hidden, dockAutoHides: unsafeBitCast(getter, to: ReadDock.self)(), pointer: pointer)
    }

    static func setIconsHidden(_ hidden: Bool) -> Bool {
        CFPreferencesSetAppValue(key, hidden ? kCFBooleanTrue : kCFBooleanFalse, domain)
        return CFPreferencesAppSynchronize(domain)
    }

    static func setDockAutoHide(_ enabled: Bool) -> Bool {
        guard let setter = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSetAutoHideEnabled") else { return false }
        unsafeBitCast(setter, to: WriteDock.self)(enabled)
        return true
    }
}
