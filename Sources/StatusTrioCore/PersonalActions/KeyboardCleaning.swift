import AppKit
import IOKit.hidsystem

enum CleaningInput {
    static func coversKeyboard(_ mask: CGEventMask) -> Bool {
        mask & Self.mask == Self.mask
    }

    static let systemDefined = UInt32(NSEvent.EventType.systemDefined.rawValue)
    static let mask = [CGEventType.keyDown.rawValue, CGEventType.keyUp.rawValue,
                       CGEventType.flagsChanged.rawValue, systemDefined].reduce(CGEventMask(0)) {
        $0 | (CGEventMask(1) << $1)
    }

    // NX_SUBTYPE_AUX_CONTROL_BUTTONS. Other system events include mouse buttons.
    static func blockSystemEvent(subtype: Int16?) -> Bool { subtype == 8 }
}

/// No input reports or key contents are recorded.
@MainActor
final class KeyboardCleaning: NSObject {
    private var taps: [CFMachPort] = []
    private var initialCapsLock: Bool?

    // Caps Lock may latch before flagsChanged reaches the session tap.
    private func capsLock(restoring original: Bool? = nil) -> Bool? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var connection: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType),
                            &connection) == kIOReturnSuccess else { return nil }
        defer { IOServiceClose(connection) }
        let selector = Int32(kIOHIDCapsLockState)
        var current = false
        guard IOHIDGetModifierLockState(connection, selector, &current) == kIOReturnSuccess else { return nil }
        if let original, current != original {
            guard IOHIDSetModifierLockState(connection, selector, original) == kIOReturnSuccess else { return nil }
            return original
        }
        return current
    }

    private var deadline: Task<Void, Never>?
    private var finish: (() -> Void)?

    // Both ports run on the main run loop. Never read characters or post replacement events.
    private func install(_ location: CGEventTapLocation) -> Bool {
        guard let port = CGEvent.tapCreate(tap: location, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: CleaningInput.mask, callback: { _, type, event, context in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let context {
                        let owner = Unmanaged<KeyboardCleaning>.fromOpaque(context).takeUnretainedValue()
                        Task { @MainActor in owner.finish?() }
                    }
                    return Unmanaged.passUnretained(event)
                }
                if type == .flagsChanged, event.getIntegerValueField(.keyboardEventKeycode) == 57,
                   let context {
                    let owner = Unmanaged<KeyboardCleaning>.fromOpaque(context).takeUnretainedValue()
                    Task { @MainActor in
                        if let original = owner.initialCapsLock { _ = owner.capsLock(restoring: original) }
                    }
                }
                if type.rawValue == CleaningInput.systemDefined,
                   !CleaningInput.blockSystemEvent(subtype: NSEvent(cgEvent: event)?.subtype.rawValue) {
                    return Unmanaged.passUnretained(event)
                }
                return nil
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        guard CGEvent.tapIsEnabled(tap: port) else { CFMachPortInvalidate(port); return false }
        taps.append(port)
        return true
    }

    // macOS may silently remove individual event types from a requested mask.
    private func hasSessionFilter() -> Bool {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count > 0 else { return false }
        var list = Array(repeating: CGEventTapInformation(), count: Int(count))
        guard CGGetEventTapList(count, &list, &count) == .success else { return false }
        return list.contains {
            $0.tappingProcess == getpid() && $0.enabled && $0.options == .defaultTap &&
            $0.tapPoint == .cgSessionEventTap && CleaningInput.coversKeyboard($0.eventsOfInterest)
        }
    }

    func start(onExit: @escaping () -> Void) -> Bool {
        guard taps.isEmpty, AXIsProcessTrusted() else { return false }
        // Insert before existing session consumers (including media-key shortcuts).
        guard install(.cgSessionEventTap), hasSessionFilter() else { stop(); return false }
        // Earlier interception is optional. Never request elevation if the system declines it.
        _ = install(.cghidEventTap)
        initialCapsLock = capsLock()
        finish = onExit
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(interrupted), name: name, object: nil)
        }
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.finish?()
        }
        return true
    }

    @objc private func interrupted() { finish?() }

    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        deadline?.cancel()
        deadline = nil
        finish = nil
        if let initialCapsLock { _ = capsLock(restoring: initialCapsLock) }
        initialCapsLock = nil
        for port in taps { CFMachPortInvalidate(port) }
        taps.removeAll()
    }
}
