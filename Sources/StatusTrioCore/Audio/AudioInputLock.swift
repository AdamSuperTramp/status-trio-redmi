import Foundation

/// The input device a lock holds the system default on. The UID is the
/// identity; the saved name only labels an unavailable target in the panel.
struct AudioInputLockTarget: Codable, Equatable, Sendable {
    let uid: String
    let name: String?

    init(uid: String, name: String? = nil) {
        self.uid = uid
        self.name = name.flatMap { AudioDeviceAlias.normalized($0) }
    }
}

/// Display and selection policy for the input lock UI. This is separate from
/// the lock target's enforcement, which lives in `AudioInputLockController`.
struct AudioInputLockPreferences: Equatable, Sendable {
    let target: AudioInputLockTarget?
    /// Sources that opted in to showing a lock button in the status panel.
    let showsLockButtonsForUIDs: Set<String>

    init(
        target: AudioInputLockTarget? = nil,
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
