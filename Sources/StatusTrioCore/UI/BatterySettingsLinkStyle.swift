import SwiftUI

/// Full-width settings links shared by panel detail pages.
struct BatterySettingsLinkButtonStyle: ButtonStyle {
    /// Owned by the row, so hovering one action never highlights the other.
    let isHovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0))
            }
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The padded native button supplies the same area for hover and clicks. The
/// outer negative padding restores the original row height and text position,
/// keeping the text aligned with the rest of the panel.
struct BatterySettingsLinkRow: View {
    let title: String
    let isHovered: Bool
    let onHover: (Bool) -> Void
    let action: () -> Void

    init(
        _ title: String,
        isHovered: Bool,
        onHover: @escaping (Bool) -> Void = { _ in },
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isHovered = isHovered
        self.onHover = onHover
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Text(title)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(BatterySettingsLinkButtonStyle(isHovered: isHovered))
        .onHover(perform: onHover)
        .padding(.horizontal, -8)
        .padding(.vertical, -5)
    }
}
