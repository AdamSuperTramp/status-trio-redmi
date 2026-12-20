import SwiftUI

extension Color {
    static let panelConnection = Color(red: 52.0 / 255, green: 184.0 / 255, blue: 154.0 / 255)
}

/// Draw within the existing hit area. Swatches keep their true color.
struct PanelSurfaceButtonStyle: ButtonStyle {
    enum Surface { case charge, swatch }
    enum Phase: Equatable {
        case idle, hovered, pressed

        static func resolve(enabled: Bool, hovered: Bool, pressed: Bool) -> Self {
            guard enabled else { return .idle }
            if pressed { return .pressed }
            return hovered ? .hovered : .idle
        }
    }

    let surface: Surface

    init(_ surface: Surface) { self.surface = surface }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(SurfaceFeedback(surface: surface, pressed: configuration.isPressed))
    }

    private struct SurfaceFeedback: ViewModifier {
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovered = false
        let surface: Surface
        let pressed: Bool

        func body(content: Content) -> some View {
            let phase = Phase.resolve(enabled: enabled, hovered: hovered, pressed: pressed)
            return content
                .overlay {
                    highlight(phase).allowsHitTesting(false).accessibilityHidden(true)
                }
                .opacity(enabled ? 1 : 0.65)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: phase)
                .onHover { hovered = $0 }
        }

        @ViewBuilder
        private func highlight(_ phase: Phase) -> some View {
            let metrics = RuntimeUIOverrides.shared
            let rim = metrics.metric("panel.actionHoverRim", fallback: 0.55)
            let strength = phase == .idle ? 0.0 : (phase == .pressed ? 1.0 : Double(rim))
            switch surface {
            case .charge:
                let shape = RoundedRectangle(cornerRadius: ChargeToFullNowActionMetrics.cornerRadius,
                                             style: .continuous)
                let fill = metrics.metric("panel.actionHoverFill", fallback: 0.14)
                shape.fill(Color.accentColor.opacity(phase == .idle ? 0 : Double(fill) * (phase == .pressed ? 2 : 1)))
                    .overlay(shape.strokeBorder(Color.accentColor.opacity(strength)))
            case .swatch:
                Circle().strokeBorder(Color.primary.opacity(strength))
            }
        }
    }
}

/// A shared indicator and hit target. Each owner validates its own command.
struct PanelPowerButton: View {
    let isOn: Bool?
    let canSet: Bool
    var size: CGFloat = PanelSummaryActionMetrics.actionSlot
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PanelActionGlyph(systemName: "power", size: size)
        }
        .panelGlyphFeedback()
        .foregroundStyle(isOn == true ? Color.accentColor : Color.secondary)
        .disabled(!canSet || isOn == nil)
    }
}

struct PanelPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

private struct PanelGlyphHover: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func body(content: Content) -> some View {
        content.background(Circle().fill(Color.primary.opacity(hovered && enabled ? 0.10 : 0)))
            .opacity(enabled ? 1 : 0.65)
            .onHover { hovered = $0 }
    }
}

/// Default for both routes, including user-configured modules. Put independent
/// controls beside the button; only its label participates in the highlight.
struct PanelRowStyle: ButtonStyle {
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PanelRowFeedback(pressed: configuration.isPressed, compact: compact))
    }
}

private struct PanelRowActive: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var panelRowActive: Bool {
        get { self[PanelRowActive.self] }
        set { self[PanelRowActive.self] = newValue }
    }
}

private struct PanelRowFeedback: ViewModifier {
    @Environment(\.pairedSection) private var paired
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    let pressed: Bool
    let compact: Bool

    func body(content: Content) -> some View {
        let active = enabled && (hovered || pressed)
        return content
            .environment(\.panelRowActive, active)
            .opacity(enabled ? 1 : 0.65)
            .contentShape(Rectangle())
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(active ? (pressed ? 0.16 : 0.09) : 0))
                    .padding(.horizontal, compact ? 0 : (paired ? -3 : -5))
                    .padding(.vertical, compact ? 0 : -2)
                    .allowsHitTesting(false)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: paired ? 0.12 : 0.10), value: active)
            .onHover { hovered = $0 }
    }
}

struct PairedNavigationChevron: View {
    @Environment(\.panelRowActive) private var active

    var body: some View {
        Image(systemName: "chevron.right")
            .foregroundStyle(Color.primary.opacity(active ? 0.85 : 0.32))
            .accessibilityHidden(true)
    }
}

struct PanelNavigationChevron: View {
    @Environment(\.panelRowActive) private var active
    var verticalOffset: CGFloat? = nil

    var body: some View {
        PanelActionGlyph(systemName: "chevron.right", font: .caption.weight(.semibold),
                         size: PanelSummaryActionMetrics.actionSlot, verticalOpticalOffset: verticalOffset)
            .foregroundStyle(Color.primary.opacity(active ? 0.85 : 0.32))
            .accessibilityHidden(true)
    }
}

extension View {
    @ViewBuilder
    func panelLinkFeedback(enabled: Bool = true) -> some View {
        if enabled {
            modifier(PanelRowFeedback(pressed: false, compact: true))
        } else {
            self
        }
    }

    func panelGlyphFeedback() -> some View {
        buttonStyle(PanelPressStyle(scale: 0.91)).modifier(PanelGlyphHover())
    }

    func panelSwitch() -> some View {
        toggleStyle(.switch).controlSize(.small).tint(.panelConnection)
    }
    /// Include the arrow in the same hit target as the label.
    @ViewBuilder
    func panelDestination(_ shown: Bool = true, verticalOffset: CGFloat? = nil) -> some View {
        if shown {
            HStack(spacing: PanelSummaryActionMetrics.actionSpacing) {
                self.frame(maxWidth: .infinity, alignment: .leading)
                PanelNavigationChevron(verticalOffset: verticalOffset)
            }.contentShape(Rectangle())
        } else {
            self
        }
    }
}

struct PanelDisclosure: View {
    let title: String
    let expanded: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
            }
            .panelText(.heading).foregroundStyle(.secondary)
            .frame(minHeight: 22).contentShape(Rectangle())
        }
        .buttonStyle(PanelRowStyle())
        .accessibilityValue(Text(expanded ? "−" : "+"))
    }
}

struct PanelSettingsLink: View {
    let title: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        BatterySettingsLinkRow(title, isHovered: hovered, onHover: { hovered = $0 }, action: action)
    }
}
