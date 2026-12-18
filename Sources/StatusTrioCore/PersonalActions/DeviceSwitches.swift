import AppKit

/// Resolve the system controls lazily. Missing symbols disable the affected switch.
enum AccessibilitySwitches {
    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        guard Bundle(path: "/System/Library/PrivateFrameworks/UniversalAccess.framework")?.load() == true else { return nil }
        return dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)
    }

    static var pointer: Double? {
        guard let get = symbol("UACursorGetScale") else { return nil }
        let scale = unsafeBitCast(get, to: (@convention(c) () -> Double).self)()
        return (1...4).contains(scale) ? scale : nil
    }

    // Let System Settings own the preference write. Direct writes from the
    // signed app are denied even when the cursor briefly changes size.
    @MainActor
    static func setPointer(_ scale: Double) async -> Bool {
        guard (1...4).contains(scale), AXIsProcessTrusted(),
              let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?AX_CURSOR_SIZE")
        else { return false }
        let bundle = "com.apple.systempreferences"
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        guard let settings = try? await NSWorkspace.shared.open(url, configuration: config),
              settings.bundleIdentifier == bundle else { return false }
        let app = AXUIElementCreateApplication(settings.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.15)
        let deadline = ContinuousClock.now + .seconds(3)
        var navigated = false
        while ContinuousClock.now < deadline, !settings.isTerminated {
            if let window = element(app, kAXMainWindowAttribute) ?? element(app, kAXFocusedWindowAttribute)
                ?? (attribute(app, kAXWindowsAttribute) as? [AXUIElement])?.first {
                if let slider = find(window, id: "AX_CURSOR_SIZE", role: kAXSliderRole) {
                    guard AXUIElementSetAttributeValue(slider, kAXValueAttribute as CFString,
                                                       NSNumber(value: scale)) == .success else { return false }
                    for _ in 0..<6 {
                        try? await Task.sleep(for: .milliseconds(100))
                        if let size = attribute(slider, kAXValueAttribute) as? NSNumber,
                           abs(size.doubleValue - scale) < 0.01 {
                            // Close only our own window, and only while it still shows the slider.
                            if !wasRunning, !settings.isActive,
                               let close = element(window, kAXCloseButtonAttribute) {
                                AXUIElementPerformAction(close, kAXPressAction as CFString)
                            }
                            return true
                        }
                    }
                    return false
                }
                if !navigated, let display = find(window, id: "AX_FEATURE_DISPLAY", role: kAXButtonRole) {
                    navigated = AXUIElementPerformAction(display, kAXPressAction as CFString) == .success
                }
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
        return false
    }

    private static func attribute(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func element(_ item: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = attribute(item, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func find(_ window: AXUIElement, id: String, role: String) -> AXUIElement? {
        var queue = [window]
        var index = 0
        while index < queue.count, index < 120 {
            let item = queue[index]
            index += 1
            guard let kind = attribute(item, kAXRoleAttribute) as? String else { continue }
            if kind == role, attribute(item, kAXIdentifierAttribute) as? String == id { return item }
            if [kAXTableRole, kAXOutlineRole, kAXToolbarRole, kAXListRole].contains(kind) { continue }
            if let children = attribute(item, kAXChildrenAttribute) as? [AXUIElement] {
                queue.append(contentsOf: children.prefix(60))
            }
        }
        return nil
    }
}

@MainActor
struct KeyboardLight {
    private let client: NSObject
    private let id: UInt64
    private let getter = NSSelectorFromString("brightnessForKeyboard:")
    private let setter = NSSelectorFromString("setBrightness:forKeyboard:")
    private static let key = "quickActions.keyboardLastLevel"

    init?() {
        guard Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework")?.load() == true,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let ids = NSSelectorFromString("copyKeyboardBacklightIDs")
        let builtIn = NSSelectorFromString("isKeyboardBuiltIn:")
        for (selector, expected) in [(ids, "@16@0:8"), (builtIn, "B24@0:8Q16"),
                                     (getter, "f24@0:8Q16"), (setter, "B28@0:8f16Q20")] {
            guard let method = class_getInstanceMethod(type, selector),
                  let encoding = method_getTypeEncoding(method), String(cString: encoding) == expected else { return nil }
        }
        let device = type.init()
        typealias Check = @convention(c) (AnyObject, Selector, UInt64) -> Bool
        let check = unsafeBitCast(device.method(for: builtIn), to: Check.self)
        guard let values = device.perform(ids)?.takeRetainedValue() as? [NSNumber],
              let keyboard = values.first(where: { check(device, builtIn, $0.uint64Value) }) else { return nil }
        client = device
        id = keyboard.uint64Value
    }

    var level: Float? {
        typealias Read = @convention(c) (AnyObject, Selector, UInt64) -> Float
        let value = unsafeBitCast(client.method(for: getter), to: Read.self)(client, getter, id)
        return (0...1).contains(value) ? value : nil
    }

    static func restoredLevel(_ saved: Float) -> Float {
        saved > 0 && saved <= 1 ? saved : 0.5
    }

    func set(_ enabled: Bool) -> Bool {
        guard let current = level else { return false }
        if (current > 0) == enabled { return true }
        let target = enabled ? Self.restoredLevel(UserDefaults.standard.float(forKey: Self.key)) : 0
        typealias Write = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
        guard unsafeBitCast(client.method(for: setter), to: Write.self)(client, setter, target, id) else { return false }
        if !enabled { UserDefaults.standard.set(current, forKey: Self.key) }
        return true
    }
}
