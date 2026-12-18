import SwiftUI

private enum PairedSectionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var pairedSection: Bool {
        get { self[PairedSectionKey.self] }
        set { self[PairedSectionKey.self] = newValue }
    }
}

/// Measure both cells at their allocated widths so multiline content still
/// contributes its real height to the popover's scroll and resize logic.
struct PanelColumnsLayout: Layout {
    let percent: Int

    private func widths(_ width: CGFloat) -> [CGFloat] {
        let left = (width * CGFloat(percent) / 100).rounded()
        return [max(0, left - 6), 12, max(0, width - left - 6)]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 300
        let sizes = widths(width)
        let height = [0, 2].map {
            subviews[$0].sizeThatFits(.init(width: sizes[$0], height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(bounds.width)) {
            view.place(at: CGPoint(x: x + width / 2, y: bounds.midY), anchor: .center,
                       proposal: .init(width: width, height: bounds.height))
            x += width
        }
    }
}

struct PairedSectionLabel: View {
    let state: PanelSummaryState
    let subtitle: String
    let chevron: Bool
    let caution: Color
    var subtitleColor: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            PanelSummarySymbol(state: state, size: 13)
                .foregroundStyle(state.tint.color(caution: caution))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title)
                    .panelText(.name)
                    .monospacedDigit()
                    .minimumScaleFactor(state.intent == .batteryDetails ? 0.75 : 1)
                if !subtitle.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(subtitle).panelText(.note).foregroundStyle(subtitleColor)
                        .minimumScaleFactor(0.8)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron {
                PairedNavigationChevron().font(.caption.weight(.semibold))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 32, maxHeight: .infinity)
        .contentShape(Rectangle())
        .help([state.title, state.subtitle].filter { !$0.isEmpty }.joined(separator: "\n"))
    }
}
