import Foundation

public enum HighPowerModeCommand {
    /// `pmset -g cap` lists the settings this Mac reports support for. A Mac
    /// that can switch to High Power Mode lists `highpowermode`. Probing the
    /// capabilities list follows whatever the running macOS reports instead of
    /// hard-coding a model list that a new machine would fall outside of.
    public static let capabilitiesArguments = ["-g", "cap"]

    /// Whether `pmset -g cap` output advertises High Power Mode support.
    ///
    /// The capability list is one key per line (no values), so the key is the
    /// first field. Output without the key means the Mac cannot enter High Power
    /// Mode; the caller hides the control instead of exposing a switch that can
    /// only fail.
    public static func isSupported(fromCapabilitiesOutput output: String) -> Bool {
        output.split(whereSeparator: \.isNewline).contains { line in
            line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                .first == "highpowermode"
        }
    }

    /// Parses High Power Mode out of `pmset -g` / `pmset -g custom` output.
    ///
    /// macOS 26+ reports the unified `powermode` key, where `1` is Low Power and
    /// `2` is High Power (`0` is Automatic). The per-setting `highpowermode` key
    /// is also accepted for outputs that still print it. Returns `nil` when
    /// neither key is present, so "unknown" is never mistaken for "off". A single
    /// high value on any profile is enough: the switch is system-wide.
    public static func parseEnabled(fromPmsetOutput output: String) -> Bool? {
        var sawPowerModeKey = false
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard fields.count >= 2 else { continue }
            switch fields[0] {
            case "highpowermode":
                sawPowerModeKey = true
                if fields[1] == "1" { return true }
            case "powermode":
                sawPowerModeKey = true
                // 0 = Automatic, 1 = Low Power, 2 = High Power.
                if fields[1] == "2" { return true }
            default:
                continue
            }
        }
        return sawPowerModeKey ? false : nil
    }

    /// Whether `pmset -g` reports the unified `powermode` key. Present on
    /// macOS 26+ and on later 15.x firmware (e.g. 15.8) — the accepted write key
    /// follows the running system, not the marketing version alone. Detected
    /// live so the write never guesses wrong on back-ported firmware.
    public static func usesUnifiedPowerModeKey(fromPmsetOutput output: String) -> Bool {
        output.split(whereSeparator: \.isNewline).contains { line in
            line.split(whereSeparator: { $0 == " " || $0 == "\t" }).first == "powermode"
        }
    }
}
