import AppKit
import SwiftUI

struct PopoverSectionView: View {
    @ObservedObject var store: SettingsStore
    let statusStore: SystemStatusStore
    @EnvironmentObject private var localization: Localization

    var body: some View {
        SettingsPage {
            // The two controls users come here for: how the panel is drawn and
            // what it shows. Everything else is secondary and follows below.
            backgroundStyleGroup
            openAnimationGroup
            popupOrderGroup
            levelSliderGroup
            scrollDirectionGroup
            ScrollWheelOverridesView(store: store, statusStore: statusStore)
            openBehaviorGroup
        }
        .onAppear {
            statusStore.refreshAll()
            statusStore.setBrightnessSettingsVisible(true)
        }
        .onDisappear { statusStore.setBrightnessSettingsVisible(false) }
    }

    private var openAnimationGroup: some View {
        SettingsGroup(localization.string(.settingsPanelOpenAnimationTitle)) {
            SettingsMenuRow(
                symbol: "sparkles",
                tint: .purple,
                title: localization.string(.settingsPanelOpenAnimationTitle),
                subtitle: localization.string(.settingsPanelOpenAnimationDescription),
                selection: $store.panelOpenAnimation,
                options: PanelOpenAnimation.allCases,
                label: { animation in
                    switch animation {
                    case .fade:
                        return localization.string(.settingsPanelOpenAnimationFade)
                    case .drop:
                        return localization.string(.settingsPanelOpenAnimationDrop)
                    case .slide:
                        return localization.string(.settingsPanelOpenAnimationSlide)
                    case .quick:
                        return localization.string(.settingsPanelOpenAnimationQuick)
                    case .none:
                        return localization.string(.settingsPanelOpenAnimationNone)
                    }
                }
            )
        }
    }

    private var scrollDirectionGroup: some View {
        SettingsGroup(
            localization.string(.settingsPopupVolumeScrollGroup),
            footnote: localization.string(.settingsPopupVolumeScrollDirectionDescription)
        ) {
            SettingsToggleRow(
                symbol: "computermouse",
                tint: .indigo,
                title: localization.string(.settingsPopupWheelAdjustsSliders),
                subtitle: localization.string(.settingsPopupWheelAdjustsSlidersDescription),
                isOn: $store.popupPanelScrollWheelAdjustsSliders
            )
            SettingsToggleRow(
                symbol: "arrow.up.arrow.down",
                tint: .indigo,
                title: localization.string(.settingsPopupVolumeScrollNatural),
                subtitle: localization.string(.settingsPopupVolumeScrollNaturalDescription),
                isOn: $store.popupVolumeNaturalScrolling
            )
            SettingsRow(
                "dial.low", tint: .indigo,
                title: localization.string(.settingsPopupScrollWheelStep),
                subtitle: localization.string(.settingsPopupScrollWheelStepDescription)
            ) {
                HStack(spacing: 8) {
                    Slider(
                        value: Binding(
                            get: { store.popupScrollWheelStepPercent },
                            set: { store.popupScrollWheelStepPercent = ($0 * 2).rounded() / 2 }
                        ),
                        in: SettingsStore.popupScrollWheelStepPercentRange
                    )
                        .frame(width: 130)
                        .controlSize(.small)
                        .accessibilityLabel(localization.string(.settingsPopupScrollWheelStep))
                        .accessibilityValue(wheelStepLabel)
                    Text(wheelStepLabel)
                        .monospacedDigit()
                        .frame(minWidth: 48, alignment: .trailing)
                }
            }
        }
    }

    private var wheelStepLabel: String {
        (store.popupScrollWheelStepPercent / 100).formatted(
            .percent.precision(.fractionLength(0...1)).locale(localization.resolvedLanguage.locale)
        )
    }

    private var openBehaviorGroup: some View {
        SettingsGroup(localization.string(.settingsPanelOpenBehaviorTitle)) {
            SettingsToggleRow(
                symbol: "cursorarrow.motionlines",
                tint: .purple,
                title: localization.string(.settingsPanelShowsPanelOnHover),
                subtitle: localization.string(.settingsPanelShowsPanelOnHoverDescription),
                isOn: $store.showsPanelOnHover
            )
            SettingsDivider()
            SettingsToggleRow(
                symbol: "rectangle.split.2x1",
                tint: .purple,
                title: localization.string(.settingsPanelShowsDetailsAlongside),
                subtitle: localization.string(.settingsPanelShowsDetailsAlongsideDescription),
                isOn: $store.showsPanelDetailsAlongside
            )
            SettingsDivider()
            SettingsToggleRow(
                symbol: "arrow.uturn.backward",
                tint: .purple,
                title: localization.string(.settingsPanelReturnsToSummaryOnOpen),
                subtitle: localization.string(.settingsPanelReturnsToSummaryOnOpenDescription),
                isOn: Binding(
                    get: { store.restoresPanelDetailsOnOpen },
                    set: { store.restoresPanelDetailsOnOpen = $0 }
                )
            )
            SettingsDivider()
            SettingsToggleRow(
                symbol: "macwindow.on.rectangle",
                tint: .purple,
                title: localization.string(.settingsPanelKeepOpenForComparison),
                subtitle: localization.string(.settingsPanelKeepOpenForComparisonDescription),
                isOn: $store.keepsPanelOpenWhenOpeningSettings
            )
        }
    }

    private var backgroundStyleGroup: some View {
        SettingsGroup(
            localization.string(.settingsPanelBackgroundTitle),
            footnote: PanelBackgroundStyle.isLiquidGlassAvailable
                ? nil
                : localization.string(.settingsPanelBackgroundStyleLiquidGlassUnavailable)
        ) {
            SettingsPictureRow(
                "square.on.square",
                tint: .purple,
                title: localization.string(.settingsPanelBackgroundStyle),
                subtitle: localization.string(.settingsPanelBackgroundStyleDescription),
                selection: $store.panelBackgroundStyle,
                options: PanelBackgroundStyle.availableStyles,
                previewSize: CGSize(width: 72, height: 48),
                caption: { style in
                    switch style {
                    case .liquidGlass:
                        return localization.string(.settingsPanelBackgroundStyleLiquidGlass)
                    case .classicMaterial:
                        return localization.string(.settingsPanelBackgroundStyleClassicMaterial)
                    case .solid:
                        return localization.string(.settingsPanelBackgroundStyleSolid)
                    }
                },
                preview: { style in
                    PanelBackgroundStylePreview(style: style)
                }
            )
            SettingsDivider()
            // Issue #406: the appearance of the app's own windows. It lives
            // beside the panel background because both decide how the panel is
            // drawn; the subtitles say the menu bar and Dock icons are not
            // affected, and the windows controller only touches window.appearance.
            SettingsMenuRow(
                symbol: "circle.lefthalf.filled",
                tint: .purple,
                title: localization.string(.settingsPageAppearance),
                subtitle: localization.string(.settingsAppearanceDescription),
                selection: $store.statusTrioAppearance,
                options: StatusTrioAppearance.allCases,
                label: { appearanceLabel($0) }
            )
            SettingsDivider()
            // A single switch drives both weight tiers: on restores the old,
            // heavier look (semibold titles/values plus medium-weight
            // captions); off keeps today's regular weight. That is why setting
            // it also flips `statusPanelMediumTextEnabled` — do not split it
            // into a second row or drop the medium flag, or the panel will no
            // longer match the classic appearance.
            SettingsToggleRow(
                symbol: "bold",
                tint: .purple,
                title: localization.string(.settingsPanelBoldText),
                subtitle: localization.string(.settingsPanelBoldTextDescription),
                isOn: Binding(
                    get: { store.statusPanelBoldTextEnabled },
                    set: { store.applyPanelBoldTextToggle($0) }
                )
            )
        }
    }

    /// "Follow System" reuses the shipped language option string, so both
    /// menus read the same in every language (#406).
    private func appearanceLabel(_ appearance: StatusTrioAppearance) -> String {
        switch appearance {
        case .system: return localization.string(.settingsLanguageFollowSystem)
        case .light: return localization.string(.settingsAppearanceLight)
        case .dark: return localization.string(.settingsAppearanceDark)
        }
    }

    /// How the panel's level sliders are drawn. This is secondary to the
    /// background and the displayed items, so it sits below them.
    private var levelSliderGroup: some View {
        SettingsGroup(localization.string(.settingsPanelLevelSliderGroup)) {
            SettingsRow(
                "slider.horizontal.3",
                tint: .teal,
                title: localization.string(.settingsPanelLevelSliderColor),
                subtitle: localization.string(.settingsPanelLevelSliderColorDescription)
            ) {
                PanelLevelSliderColorRow(
                    store: store,
                    localization: localization
                )
            }
            SettingsDivider()
            SettingsToggleRow(
                symbol: "rectangle.portrait.arrowtriangle.2.outward",
                tint: .teal,
                title: localization.string(.settingsPanelLevelSliderThickness),
                subtitle: localization.string(.settingsPanelLevelSliderThicknessDescription),
                isOn: $store.panelLevelSliderMatchesBrightnessThickness
            )
        }
    }

    @State private var editingSection: PopupSection?
    private var chinese: Bool { localization.resolvedLanguage == .simplifiedChinese }
    private var rows: [PanelRow] { store.panelColumns.rows(store.popupSectionOrder) }

    private var popupOrderGroup: some View {
        SettingsGroup(
            chinese ? "模块布局" : "Module layout",
            titleHint: localization.string(.settingsReorderHint),
            footnote: chinese ? "拖动整行排序。点击齿轮设置并排显示，隐藏一侧时另一侧自动占满整行。"
                              : "Drag rows to reorder. Use the gear to pair modules. A single visible module fills its row."
        ) {
            SettingsCustomRow {
                List {
                    ForEach(rows) { row in
                        HStack(spacing: 6) {
                            ForEach(row.sections) { section in
                                if section == row.right { Divider() }
                                Toggle(isOn: visibilityBinding(for: section)) {
                                    HStack(spacing: 5) {
                                        popupSectionIcon(section)
                                            .foregroundStyle(.secondary)
                                            .frame(width: 18, height: 18)
                                        Text(localization.string(section.titleKey)).lineLimit(1)
                                    }
                                }
                                .toggleStyle(.checkbox)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if PanelColumns.eligible.contains(row.left) {
                                Button {
                                    editingSection = editingSection == row.left ? nil : row.left
                                } label: {
                                    Image(systemName: "gearshape")
                                        .foregroundStyle(editingSection == row.left ? Color.accentColor : Color.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help(chinese ? "编辑行布局" : "Edit row layout")
                            }
                            PanelActionGlyph(systemName: "line.3.horizontal", font: .caption, size: 18)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.vertical, 3)
                    }
                    .onMove { source, destination in
                        var moved = rows
                        moved.move(fromOffsets: source, toOffset: destination)
                        store.setPanelRows(moved)
                    }
                }
                .listStyle(.inset)
                .frame(height: popupOrderListHeight)
            }
            if let row = rows.first(where: { $0.left == editingSection }) {
                SettingsCustomRow { rowEditor(row) }
            }
            SettingsCustomRow {
                Button(chinese ? "恢复默认并排布局" : "Reset column layout") {
                    editingSection = nil
                    store.panelColumns = PanelColumns()
                }
                .help(chinese ? "恢复电池和网络 35:65 并排，保留模块顺序和显示开关。"
                              : "Pair battery and network at 35:65. Keep module order and visibility.")
            }
        }
    }

    private func replace(_ row: PanelRow, with replacement: PanelRow) {
        var updated = rows
        guard let index = updated.firstIndex(of: row) else { return }
        let released = row.sections.filter { !replacement.sections.contains($0) }
        updated.replaceSubrange(index...index, with: [replacement] + released.map { PanelRow(left: $0) })
        updated.removeAll { $0 != replacement && replacement.sections.contains($0.left) }
        store.setPanelRows(updated)
        editingSection = replacement.left
    }

    private func rowEditor(_ row: PanelRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let right = row.right {
                HStack {
                    moduleMenu(row, left: true, current: row.left)
                    Button {
                        replace(row, with: PanelRow(left: right, right: row.left, percent: 100 - row.percent))
                    } label: { Image(systemName: "arrow.left.arrow.right") }
                    .help(chinese ? "交换左右" : "Swap sides")
                    moduleMenu(row, left: false, current: right)
                }
                PanelColumnsLayout(percent: row.percent) {
                    previewCell(row.left, percent: row.percent)
                    Rectangle().fill(Color.primary.opacity(0.14)).frame(width: 1).padding(.vertical, 2)
                    previewCell(right, percent: 100 - row.percent)
                }
                Slider(value: Binding(get: { Double(row.percent) }, set: { value in
                    guard let current = rows.first(where: { $0.left == row.left && $0.right == right }) else { return }
                    replace(current, with: PanelRow(left: row.left, right: right, percent: Int(value.rounded())))
                }), in: 30...70, step: 1)
                .accessibilityLabel(chinese ? "左侧宽度百分比" : "Left width percentage")
                HStack {
                    ForEach([30, 35, 40, 50], id: \.self) { percent in
                        Button("\(percent):\(100 - percent)") {
                            replace(row, with: PanelRow(left: row.left, right: right, percent: percent))
                        }
                    }
                    Spacer()
                    Button(chinese ? "拆分为两行" : "Split rows") {
                        replace(row, with: PanelRow(left: row.left))
                    }
                }
                .controlSize(.small)
            } else {
                let choices = store.panelColumns.available.filter { $0 != row.left }
                HStack {
                    Text(localization.string(row.left.titleKey))
                    if choices.isEmpty {
                        Text(chinese ? "请先拆分其他并排行" : "Split another pair first")
                    } else {
                        Menu(chinese ? "选择右侧模块" : "Choose right module") {
                            ForEach(choices) { section in
                                Button(localization.string(section.titleKey)) {
                                    replace(row, with: PanelRow(left: row.left, right: section))
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func moduleMenu(_ row: PanelRow, left: Bool, current: PopupSection) -> some View {
        Menu(localization.string(current.titleKey)) {
            ForEach([current] + store.panelColumns.available) { section in
                Button(localization.string(section.titleKey)) {
                    replace(row, with: PanelRow(left: left ? section : row.left,
                                                right: left ? row.right : section, percent: row.percent))
                }
                .disabled(section == current)
            }
        }
    }

    private func previewCell(_ section: PopupSection, percent: Int) -> some View {
        Text("\(localization.string(section.titleKey)) \(percent)%")
            .font(.caption).lineLimit(1).minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 6))
    }

    private func visibilityBinding(for section: PopupSection) -> Binding<Bool> {
        Binding(
            get: { store.enabledPopupSections.contains(section) },
            set: { enabled in
                let wasEnabled = store.enabledPopupSections.contains(section)
                store.setPopupSection(section, enabled: enabled)

                guard section == .bluetooth, enabled != wasEnabled else { return }
                if enabled {
                    NSApp.activate(ignoringOtherApps: true)
                    statusStore.requestBluetoothAuthorization()
                }
            }
        )
    }

    @ViewBuilder
    private func popupSectionIcon(_ section: PopupSection) -> some View {
        if section == .bluetooth {
            BluetoothIcon(size: 16)
        } else {
            Image(systemName: section.systemImage)
                .font(.system(size: 13))
        }
    }

    private var popupOrderListHeight: CGFloat {
        min(max(CGFloat(rows.count) * 32 + 12, 48), 180)
    }
}

/// A miniature status panel used as the background-style preview card. It shows
/// the panel background *and* the card surface that goes with it, so the three
/// choices cannot look interchangeable: a translucent wash on Liquid Glass, a
/// material wash on the frosted style, and an opaque system-surface card on
/// Solid. The real window uses `NSGlassEffectView`, which SwiftUI cannot host in
/// a settings swatch, so the glass entry is an honest visual approximation.
private struct PanelBackgroundStylePreview: View {
    let style: PanelBackgroundStyle

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            cardSwatch.padding(7)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }

    /// The miniature power card. Its surface follows the panel style the same way
    /// the live cards do, so the preview communicates the card treatment, not just
    /// the window fill.
    private var cardSwatch: some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule()
                .fill(Color.primary.opacity(0.55))
                .frame(width: 30, height: 4)
            Capsule()
                .fill(Color.primary.opacity(0.28))
                .frame(width: 22, height: 3)
            Capsule()
                .fill(Color.primary.opacity(0.28))
                .frame(width: 26, height: 3)
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { cardSurface }
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var cardSurface: some View {
        switch style {
        case .liquidGlass:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.10))
        case .classicMaterial:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(.ultraThinMaterial)
        case .solid:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        }
    }

    @ViewBuilder
    private var background: some View {
        switch style {
        case .liquidGlass:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.35), .clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
        case .classicMaterial:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.regularMaterial)
        case .solid:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
        }
    }
}
