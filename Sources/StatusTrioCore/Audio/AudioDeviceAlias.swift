import Foundation

/// Display-only custom names for Core Audio input and output devices.
///
/// The Core Audio device UID is the stable key. An alias never replaces the
/// system device name for matching, selection, volume control, hardware icons
/// or settings transfer.
enum AudioDeviceAlias {
    static func normalized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func alias(for uid: String?, in aliases: [String: String]) -> String? {
        guard let uid = uid?.trimmingCharacters(in: .whitespacesAndNewlines),
              !uid.isEmpty,
              let raw = aliases[uid] else { return nil }
        return normalized(raw)
    }

    static func displayName(
        systemName: String?,
        uid: String?,
        aliases: [String: String],
        unknownName: String
    ) -> String {
        if let alias = alias(for: uid, in: aliases) { return alias }
        if let systemName = systemName.flatMap(normalized) { return systemName }
        return unknownName
    }

    static func sanitized(_ aliases: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (rawUID, rawAlias) in aliases {
            let uid = rawUID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !uid.isEmpty, let alias = normalized(rawAlias) else { continue }
            result[uid] = alias
        }
        return result
    }
}
