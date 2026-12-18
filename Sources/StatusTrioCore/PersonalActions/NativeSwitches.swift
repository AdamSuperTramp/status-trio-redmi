import AppKit
import ApplicationServices

@MainActor
enum NativeSwitches {
    private static let keyboard = KeyboardLight()

    private static var finderState = FinderVisibility()

    static func refreshFinder() async {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return }
        let pid = finder.processIdentifier
        let snapshot = await Task.detached(priority: .userInitiated) {
            FinderVisibility.snapshot(pid: pid)
        }.value
        guard !Task.isCancelled, !finder.isTerminated else { return }
        finderState.update(snapshot)
    }

    static func read(_ action: QuickActionID) -> Bool? {
        switch action {
        case .keyboardLight: return keyboard?.level.map { $0 > 0 }
        case .showHiddenFiles: return finderState.isOn
        default: return nil
        }
    }

    static func change(_ action: QuickActionID, to target: Bool) async -> LocalizationKey? {
        switch action {
        case .keyboardLight:
            guard keyboard?.set(target) == true else { return .personalSwitchFailed }
            return await verify(action, target)
        case .showHiddenFiles:
            guard AXIsProcessTrusted() else { return .personalAccessRequired }
            await refreshFinder()
            let expected = !finderState.isOn
            guard toggleFinderFiles() else { return .personalUnavailable }
            return await verify(action, expected)
        default: return .personalUnavailable
        }
    }

    private static func verify(_ action: QuickActionID, _ expected: Bool) async -> LocalizationKey? {
        // One command only. Allow the system to publish the resulting preference.
        for delay in [120, 300, 700, 1000] {
            try? await Task.sleep(for: .milliseconds(delay))
            if action == .showHiddenFiles { await refreshFinder() }
            if read(action) == expected { return nil }
        }
        return .personalSwitchFailed
    }

    private static func toggleFinderFiles() -> Bool {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: 47, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: 47, keyDown: false) else { return false }
        down.flags = [.maskCommand, .maskShift]
        up.flags = down.flags
        down.postToPid(finder.processIdentifier)
        up.postToPid(finder.processIdentifier)
        return true
    }
}

/// Finder can toggle hidden items without writing AppleShowAllFiles.
/// Inspect only a bounded sample of the current view. Never enumerate the disk.
struct FinderVisibility: Sendable {
    struct Snapshot: Sendable {
        let pid: pid_t
        let preference: Bool?
        var folder: Int?
        var count = 0
        var hasDotItem = false
    }

    private var previous: Snapshot?
    private(set) var isOn = false

    mutating func update(_ current: Snapshot) {
        if previous?.pid != current.pid {
            previous = nil
            isOn = current.preference ?? false
        }
        if current.hasDotItem {
            isOn = true
        } else if let previous, previous.hasDotItem, current.folder != nil,
                  previous.folder == current.folder, current.count < previous.count {
            isOn = false
        } else if let value = current.preference, value != previous?.preference {
            isOn = value
        }
        // A missing preference or an unavailable window is not evidence of "off".
        if current.folder != nil || previous == nil || current.preference != previous?.preference {
            previous = current
        }
    }

    static func snapshot(pid: pid_t) -> Snapshot {
        let domain = "com.apple.finder" as CFString
        let value = CFPreferencesAppSynchronize(domain)
            ? CFPreferencesCopyAppValue("AppleShowAllFiles" as CFString, domain) : nil
        let preference = (value as? NSString)?.boolValue ?? (value as? NSNumber)?.boolValue
        var result = Snapshot(pid: pid, preference: preference)
        guard AXIsProcessTrusted() else { return result }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
            return value
        }
        func children(_ item: AXUIElement, limit: Int) -> [AXUIElement] {
            var values: CFArray?
            guard AXUIElementCopyAttributeValues(item, kAXChildrenAttribute as CFString, 0, limit, &values) == .success
                else { return [] }
            return values as? [AXUIElement] ?? []
        }
        guard let window = attribute(app, kAXFocusedWindowAttribute),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return result }
        let root = window as! AXUIElement
        guard let split = children(root, limit: 6).first(where: {
            attribute($0, kAXRoleAttribute) as? String == kAXSplitGroupRole
        }) else { return result }
        let views = children(split, limit: 6).reversed().flatMap { children($0, limit: 3) }
        for view in views {
            guard let id = attribute(view, kAXIdentifierAttribute) as? String,
                  id == "ListView" || id == "IconView" else { continue }
            var count = 0
            guard AXUIElementGetAttributeValueCount(view, kAXChildrenAttribute as CFString, &count) == .success else { continue }
            result.count = count
            for row in children(view, limit: 24) {
                let items: [AXUIElement]
                if id == "ListView" {
                    guard let cell = children(row, limit: 1).first else { continue }
                    items = children(cell, limit: 3)
                } else {
                    items = [row] + children(row, limit: 3)
                }
                for item in items {
                    guard let url = attribute(item, kAXURLAttribute) as? URL, url.isFileURL else { continue }
                    if result.folder == nil {
                        result.folder = url.deletingLastPathComponent().standardizedFileURL.path.hashValue
                    }
                    if url.lastPathComponent.hasPrefix(".") {
                        result.hasDotItem = true
                        return result
                    }
                    break
                }
            }
            break
        }
        return result
    }
}
