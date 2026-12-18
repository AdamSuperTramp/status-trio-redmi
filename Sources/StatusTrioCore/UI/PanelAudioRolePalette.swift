import SwiftUI

struct PanelAudioRoleColorStyle {
    let fill: Color
    let foreground: Color

    static let accent = Self(fill: .accentColor, foreground: .white)
}

/// The visual shared by every device-identity badge while its whole path is
/// switched off (output muted, input muted, or Bluetooth radio off).
enum PanelDeviceBadgeDimming {
    /// Dimmed, not disabled: the row keeps its hit target and the fill keeps
    /// its role hue, so the currently selected device stays distinguishable
    /// from an unselected one.
    static let opacity: Double = 0.45

    /// Dim for the closed path only. A busy/unavailable row already gets the
    /// disabled appearance; the two states must not be conflated or stacked.
    static func applies(pathClosed: Bool, rowEnabled: Bool) -> Bool {
        pathClosed && rowEnabled
    }
}

struct PanelAudioRoleResolvedColors {
    let bluetooth: PanelAudioRoleColorStyle
    let output: PanelAudioRoleColorStyle
    let input: PanelAudioRoleColorStyle

    subscript(role: PanelAudioRole) -> PanelAudioRoleColorStyle {
        switch role {
        case .bluetooth: bluetooth
        case .output: output
        case .input: input
        }
    }

    static func resolve(
        _ colors: PanelAudioRoleColors,
        dark: Bool,
        increasedContrast: Bool
    ) -> Self {
        Self(
            bluetooth: style(for: .bluetooth, selection: colors.bluetooth,
                             dark: dark, increasedContrast: increasedContrast),
            output: style(for: .output, selection: colors.output,
                          dark: dark, increasedContrast: increasedContrast),
            input: style(for: .input, selection: colors.input,
                         dark: dark, increasedContrast: increasedContrast)
        )
    }

    private static func style(
        for role: PanelAudioRole,
        selection: PanelAudioRoleColorSelection,
        dark: Bool,
        increasedContrast: Bool
    ) -> PanelAudioRoleColorStyle {
        let rgba = PanelAudioRolePalette.resolved(
            selection,
            role: role,
            dark: dark,
            increasedContrast: increasedContrast
        )
        return PanelAudioRolePalette.style(for: rgba)
    }
}

/// Appearance-aware defaults and the one place that turns a selected role
/// colour into the solid fill used by both a badge and its slider.
enum PanelAudioRolePalette {
    static func defaultColor(
        for role: PanelAudioRole,
        dark: Bool,
        increasedContrast: Bool
    ) -> IconRGBA {
        let components: (r: Double, g: Double, b: Double)
        switch (role, dark, increasedContrast) {
        case (.bluetooth, false, false): components = (0, 122, 255)
        case (.bluetooth, true, false): components = (10, 132, 255)
        case (.bluetooth, false, true): components = (0, 87, 217)
        case (.bluetooth, true, true): components = (102, 184, 255)
        case (.output, false, false): components = (26, 143, 120)
        case (.output, true, false): components = (52, 184, 154)
        case (.output, false, true): components = (11, 111, 92)
        case (.output, true, true): components = (105, 215, 185)
        case (.input, false, false): components = (123, 92, 230)
        case (.input, true, false): components = (165, 139, 250)
        case (.input, false, true): components = (91, 61, 201)
        case (.input, true, true): components = (199, 179, 255)
        }
        return IconRGBA(
            red: components.r / 255,
            green: components.g / 255,
            blue: components.b / 255,
            alpha: 1
        )
    }

    static func resolved(
        _ selection: PanelAudioRoleColorSelection,
        role: PanelAudioRole,
        dark: Bool,
        increasedContrast: Bool
    ) -> IconRGBA {
        switch selection {
        case .roleDefault:
            return defaultColor(for: role, dark: dark, increasedContrast: increasedContrast)
        case let .custom(color):
            let normalized = color.normalized()
            return IconRGBA(
                red: normalized.red,
                green: normalized.green,
                blue: normalized.blue,
                alpha: 1
            )
        }
    }

    static func style(for color: IconRGBA) -> PanelAudioRoleColorStyle {
        let normalized = color.normalized()
        let luminance = relativeLuminance(of: normalized)
        let whiteContrast = 1.05 / (luminance + 0.05)
        let blackContrast = (luminance + 0.05) / 0.05
        let foreground: Color = whiteContrast >= blackContrast ? .white : .black
        return PanelAudioRoleColorStyle(
            fill: IconAppearanceColorConversion.color(from: normalized),
            foreground: foreground
        )
    }

    private static func relativeLuminance(of color: IconRGBA) -> Double {
        func linear(_ channel: Double) -> Double {
            let normalized = min(1, max(0, channel))
            return normalized <= 0.04045
                ? normalized / 12.92
                : pow((normalized + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red)
            + 0.7152 * linear(color.green)
            + 0.0722 * linear(color.blue)
    }
}
