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
    static let width: CGFloat = 330
    static let side: CGFloat = 14
    static let end: CGFloat = 12
    static let dividerGap: CGFloat = 8
    static let gap: CGFloat = 10
    static let nameWidth: CGFloat = 60
    static let valueWidth: CGFloat = 34
}

enum PanelText {
    case name, value, heading, note

    func font(bold: Bool = true, medium: Bool = true) -> Font {
        switch self {
        case .name: return .system(size: 13, weight: medium ? .medium : .regular)
        case .value: return .system(size: 11, weight: bold ? .semibold : .regular).monospacedDigit()
        case .heading: return .system(size: 12, weight: bold ? .semibold : .regular)
        case .note: return .system(size: 11)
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
