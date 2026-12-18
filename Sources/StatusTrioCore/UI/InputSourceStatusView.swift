import SwiftUI

/// The status panel's input-source row.
///
/// The row reports the current source and opens the switching list, the same
/// shape as the battery and network rows: the panel stays a list of rows, and
/// the input sources only appear once the user asks for them.
struct InputSourceStatusView: View {
    @Environment(\.pairedSection) private var paired
    @EnvironmentObject private var localization: Localization

    let state: InputSourcePanelState
    let onOpen: () -> Void
    let onOpenKeyboardSettings: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: PanelSummaryActionMetrics.actionSpacing) {
            Button(action: onOpen) {
                HStack(alignment: .center, spacing: paired ? 3 : 10) {
                    if !paired {
                        PanelSymbolView(
                            source: .symbol(name: "keyboard", variableValue: nil, fallback: nil)
                        )
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(state.title)
                            .panelText(.name)
                            .lineLimit(1)
                        subtitle
                    }

                    Spacer(minLength: 0)
                    if paired {
                        PairedNavigationChevron().panelText(.note)
                    }
                }
                .contentShape(Rectangle())
                .panelDestination(!paired)
            }
            .buttonStyle(PanelRowStyle())
            .accessibilityLabel(state.title)
            .accessibilityValue(state.currentName ?? "")

            Button(action: onOpenKeyboardSettings) {
                PanelActionGlyph(systemName: "gearshape", size: PanelSummaryActionMetrics.actionSlot)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .panelGlyphFeedback()
            .help(state.openSettingsLabel)
            .accessibilityLabel(state.openSettingsLabel)
        }
    }

    @ViewBuilder
    private var subtitle: some View {
        if let currentName = state.currentName {
            Text(currentName)
                .panelText(.note)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(currentName)
        } else {
            Text(verbatim: " ")
                .panelText(.note)
                .accessibilityHidden(true)
        }
    }
}
