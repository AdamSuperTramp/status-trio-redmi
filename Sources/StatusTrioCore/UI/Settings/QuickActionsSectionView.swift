import AppKit
import SwiftUI

/// Settings → 快捷操作 (#395).
///
/// The page is the single management surface for the status panel's grid: the
/// panel section master switch and one checkable, reorderable list of every
/// action. The actual behaviour still belongs to `SleepControlController` and
/// the two power-mode controllers, so this page only writes the user's
/// arrangement.
struct QuickActionsSectionView: View {
    @ObservedObject var store: SettingsStore
    @EnvironmentObject private var localization: Localization

    private var sectionEnabled: Bool {
        store.enabledPopupSections.contains(.quickActions)
    }

    var body: some View {
        SettingsPage {
            panelGroup
            actionsGroup
        }
    }

    // MARK: - Panel section

    private var panelGroup: some View {
        SettingsGroup(localization.string(.settingsPopupOrderQuickActions)) {
            SettingsToggleRow(
                symbol: "square.grid.2x2",
                tint: .indigo,
                title: localization.string(.settingsKeepAwakeShowInPanel),
                subtitle: localization.string(.settingsQuickActionsCaption),
                isOn: Binding(
                    get: { sectionEnabled },
                    set: { store.setPopupSection(.quickActions, enabled: $0) }
                )
            )

            SettingsDivider()

            ActionLayoutSettings(columns: $store.quickActionColumns, height: $store.quickActionTileHeight, prefix: "quickActions")
        }
    }

    // MARK: - The single action list

    /// One list of every quick action: the checkbox decides whether the panel
    /// shows it, dragging rearranges the list. There is no separate "library"
    /// and no second list to keep in sync.
    private var actionsGroup: some View {
        SettingsGroup(
            localization.string(.settingsQuickActionsList),
            titleHint: localization.string(.settingsReorderHint),
            footnote: localization.string(.settingsQuickActionsListHint)
        ) {
            SettingsCustomRow {
                List {
                    ForEach(visibleOrder) { action in
                        actionRow(action)
                    }
                    .onMove { source, destination in
                        let order = store.quickActionOrder
                        let indices = order.indices.filter { order[$0].availableWithoutHelper }
                        let offsets = IndexSet(source.map { indices[$0] })
                        let target = destination == indices.count ? order.count : indices[destination]
                        store.moveQuickActions(fromOffsets: offsets, toOffset: target)
                    }
                }
                .listStyle(.inset)
                .frame(height: actionListHeight)
            }
        }
    }

    private func actionRow(_ action: QuickActionID) -> some View {
        ActionChoiceRow(title: localization.string(action.titleKey), symbol: action.symbolName,
                        tint: action.tintColor, enabled: Binding(
                            get: { store.isQuickActionEnabled(action) },
                            set: { store.setQuickAction(action, enabled: $0) }
                        ))
    }

    private var visibleOrder: [QuickActionID] {
        store.quickActionOrder.filter { $0.availableWithoutHelper }
    }

    private var actionListHeight: CGFloat {
        min(max(CGFloat(visibleOrder.count) * 32 + 12, 48), 280)
    }

}

struct ActionLayoutSettings: View {
    @Binding var columns: QuickActionColumns
    @Binding var height: QuickActionTileHeight
    let prefix: String
    @EnvironmentObject private var localization: Localization

    var body: some View {
        Group {
            SettingsRow(
                "square.grid.3x2",
                tint: .indigo,
                title: localization.string(.settingsQuickActionsColumns),
                subtitle: localization.string(.settingsQuickActionsColumnsDescription)
            ) {
                Picker("", selection: $columns) {
                    ForEach(QuickActionColumns.allCases) { columns in
                        Text(localization.string(columns.titleKey)).tag(columns)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .settingsMenuPickerWidth()
                .accessibilityIdentifier("\(prefix).columns")
            }

            SettingsDivider()

            SettingsRow(
                "rectangle.split.1x2",
                tint: .indigo,
                title: localization.string(.settingsQuickActionsHeight),
                subtitle: localization.string(.settingsQuickActionsHeightDescription)
            ) {
                Picker("", selection: $height) {
                    ForEach(QuickActionTileHeight.allCases) { height in
                        Text(localization.string(height.titleKey)).tag(height)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .settingsMenuPickerWidth()
                .accessibilityIdentifier("\(prefix).tileHeight")
            }
        }
    }
}

struct ActionChoiceRow: View {
    let title: String
    let symbol: String
    let tint: Color
    @Binding var enabled: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Toggle(
                "",
                isOn: $enabled
            )
            .labelsHidden()
            .toggleStyle(.checkbox)
            .accessibilityLabel(title)

            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 18, height: 18, alignment: .center)
                .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 13))
                .frame(maxWidth: .infinity, alignment: .leading)

            PanelActionGlyph(
                systemName: "line.3.horizontal",
                font: .caption,
                size: 18
            )
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 3)
    }

}
