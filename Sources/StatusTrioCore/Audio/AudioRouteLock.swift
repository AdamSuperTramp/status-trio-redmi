import CoreAudio
import Foundation

/// The audio device a lock holds the system default on. The UID is the
/// identity; the saved name only labels an unavailable target in the panel.
struct AudioRouteLockTarget: Codable, Equatable, Sendable {
    let uid: String
    let name: String?

    init(uid: String, name: String? = nil) {
        self.uid = uid
        self.name = name.flatMap { AudioDeviceAlias.normalized($0) }
    }
}

/// Display and selection policy for a direction's lock UI. This is separate
/// from the target's enforcement, which lives in `AudioRouteLockController`.
struct AudioRouteLockPreferences: Equatable, Sendable {
    let target: AudioRouteLockTarget?
    /// Sources that opted in to showing a lock button in the status panel.
    let showsLockButtonsForUIDs: Set<String>

    init(
        target: AudioRouteLockTarget? = nil,
        showsLockButtonsForUIDs: Set<String> = []
    ) {
        self.target = target
        self.showsLockButtonsForUIDs = showsLockButtonsForUIDs
    }

    static let unlocked = Self()

    var isLocked: Bool { target != nil }

    func isTarget(_ uid: String?) -> Bool {
        guard let uid, let target else { return false }
        return target.uid == uid
    }

    /// A locked target always keeps its unlock button visible, even when its
    /// per-source display switch is turned off after locking.
    func showsLockButton(for uid: String?) -> Bool {
        guard let uid, !uid.isEmpty else { return false }
        return isTarget(uid) || showsLockButtonsForUIDs.contains(uid)
    }
}

struct AudioRouteLockDevice: Equatable, Sendable {
    let id: AudioDeviceID
    let uid: String
}

/// One read of the devices in a direction. `defaultDeviceIDs` contains every
/// system default route that must point at the target: one for input, and
/// both the normal output and system-alert output for output. A nil entry
/// means that route could not be resolved and counts as not yet on target.
struct AudioRouteLockSnapshot: Equatable, Sendable {
    let devices: [AudioRouteLockDevice]
    let defaultDeviceIDs: [AudioDeviceID?]
}

struct AudioRouteLockDiagnostic: Equatable, Sendable {
    let status: String
    let correctionCount: Int
    let lastEvent: String?
}

enum AudioRouteLockEvent: Sendable {
    case defaultChanged
    case devicesChanged
    case serviceRestarted
}
