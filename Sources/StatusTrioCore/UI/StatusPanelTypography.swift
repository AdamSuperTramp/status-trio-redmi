import SwiftUI

/// When false, the status panel drops every semibold/bold title and value so the
/// user can compare a "no bold" look. Defaults to true (current design).
private struct StatusPanelBoldTextEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

private struct StatusPanelMediumTextEnabledKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var statusPanelBoldTextEnabled: Bool {
        get { self[StatusPanelBoldTextEnabledKey.self] }
        set { self[StatusPanelBoldTextEnabledKey.self] = newValue }
    }

    /// When false, medium-weight text also drops to regular (on top of the bold
    /// switch). Lets the user compare a fully flat panel.
    var statusPanelMediumTextEnabled: Bool {
        get { self[StatusPanelMediumTextEnabledKey.self] }
        set { self[StatusPanelMediumTextEnabledKey.self] = newValue }
    }
}

enum PanelLayout {
    static var width: CGFloat { resolvedWidth(UserDefaults.standard.integer(forKey: "local.panel.width")) }
    static func resolvedWidth(_ width: Int) -> CGFloat {
        (300...400).contains(width) ? CGFloat(width) : RuntimeUIOverrides.shared.metric("panel.width", fallback: 330)
    }
    static func resolvedGap(_ gap: Int) -> CGFloat {
        (4...16).contains(gap) ? CGFloat(gap) : dividerGap
    }
    static var side: CGFloat { RuntimeUIOverrides.shared.metric("panel.side", fallback: 14) }
    static var end: CGFloat { RuntimeUIOverrides.shared.metric("panel.end", fallback: 12) }
    static var dividerGap: CGFloat { RuntimeUIOverrides.shared.metric("panel.dividerGap", fallback: 8) }
    static var gap: CGFloat { RuntimeUIOverrides.shared.metric("panel.gap", fallback: 10) }
    static var nameWidth: CGFloat { RuntimeUIOverrides.shared.metric("panel.nameWidth", fallback: 60) }
    static var valueWidth: CGFloat { RuntimeUIOverrides.shared.metric("panel.valueWidth", fallback: 34) }
}

enum PanelText {
    case name, value, heading, note

    func font(bold: Bool = true, medium: Bool = true) -> Font {
        switch self {
        case .name: return .system(size: RuntimeUIOverrides.shared.metric("panelText.nameSize", fallback: 13), weight: medium ? .medium : .regular)
        case .value: return .system(size: RuntimeUIOverrides.shared.metric("panelText.valueSize", fallback: 11), weight: bold ? .semibold : .regular).monospacedDigit()
        case .heading: return .system(size: RuntimeUIOverrides.shared.metric("panelText.headingSize", fallback: 12), weight: bold ? .semibold : .regular)
        case .note: return .system(size: RuntimeUIOverrides.shared.metric("panelText.noteSize", fallback: 11))
        }
    }
}

private struct PanelTextStyle: ViewModifier {
    @Environment(\.statusPanelBoldTextEnabled) private var bold
    @Environment(\.statusPanelMediumTextEnabled) private var medium
    let role: PanelText

    func body(content: Content) -> some View {
        content.font(role.font(bold: bold, medium: medium))
    }
}

extension View {
    func panelText(_ role: PanelText) -> some View {
        modifier(PanelTextStyle(role: role))
    }
}
