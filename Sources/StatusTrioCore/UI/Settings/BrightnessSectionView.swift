import Combine
import SwiftUI

struct BrightnessSectionView: View {
    @ObservedObject var store: SettingsStore
    let statusStore: SystemStatusStore
    @EnvironmentObject private var localization: Localization
    @State private var liveBrightnessSlice: BrightnessStatus?

    private var displays: [DisplayBrightness] {
        (liveBrightnessSlice ?? statusStore.liveBrightness).displays
    }

    var body: some View {
        SettingsPage {
            panelVisibilityGroup
            displaysGroup
            if !displays.isEmpty {
                appearanceBrightnessGroup
            }
            if displays.contains(where: { $0.isPairedRedmi }) {
                lampGroup
                if store.showsRedmiLamp {
                    LampPaletteSettings().defaultAppStorage(store.defaults)
                }
            }
        }
        .onAppear { statusStore.setBrightnessSettingsVisible(true) }
        .onDisappear { statusStore.setBrightnessSettingsVisible(false) }
        .onReceive(statusStore.$liveBrightness.removeDuplicates()) {
            liveBrightnessSlice = $0
        }
    }

    private var panelVisibilityGroup: some View {
        SettingsGroup(localization.string(.settingsNetworkPanelGroup)) {
            SettingsToggleRow(
                symbol: PopupSection.brightness.systemImage,
                tint: .orange,
                title: localization.string(.settingsPanelShowBrightness),
                isOn: Binding(
                    get: { store.enabledPopupSections.contains(.brightness) },
                    set: { store.setPopupSection(.brightness, enabled: $0) }
                )
            )
        }
    }

    private var displaysGroup: some View {
        SettingsGroup(localization.string(.settingsBrightnessGroupTitle)) {
            if displays.isEmpty {
                SettingsHintRow(text: localization.string(.settingsBrightnessEmpty))
            }
            ForEach(Array(displays.enumerated()), id: \.element.id) { index, display in
                if index > 0 { SettingsDivider() }
                let visible = Binding(
                    get: { !store.hiddenBrightnessDisplayIDs.contains(display.id) },
                    set: { store.setBrightnessDisplayHidden(display.id, hidden: !$0) }
                )
                SettingsToggleRow(
                    symbol: display.isBuiltin ? "laptopcomputer" : "display",
                    tint: display.isBuiltin ? .cyan : .orange,
                    title: localization.format(.displayBrightnessTitle, display.panelName(localization)),
                    isOn: visible
                )
                .accessibilityIdentifier("settings.brightness.display.\(display.id)")
                if visible.wrappedValue {
                    PanelLevelNameSetting(.display(
                        id: display.id, builtin: display.isBuiltin, name: display.name
                    ))
                        .defaultAppStorage(store.defaults)
                    stepRow(for: display)
                }
            }
        }
    }

    private func stepRow(for display: DisplayBrightness) -> some View {
        let step = Binding(
            get: { store.scrollWheelStep(kind: .brightness, deviceID: display.id) },
            set: { store.setBrightnessWheelStep($0, displayID: display.id, name: display.name) }
        )
        return SettingsRow("computermouse", tint: .orange, title: localization.string(.lampStep)) {
            HStack {
                Slider(value: step, in: SettingsStore.popupScrollWheelStepPercentRange, step: 0.5)
                    .frame(width: 130)
                    .accessibilityLabel(Text(display.panelName(localization) + " " + localization.string(.lampStep)))
                Text("\(step.wrappedValue.formatted())%")
                    .font(PanelText.value.font()).foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }

    private var appearanceBrightnessGroup: some View {
        SettingsGroup(localization.string(.settingsBrightnessAppearanceGroup)) {
            SettingsToggleRow(
                symbol: "circle.lefthalf.filled",
                tint: .indigo,
                title: localization.string(.settingsBrightnessAppearanceToggle),
                isOn: $store.appearanceBrightnessEnabled
            )
            if store.appearanceBrightnessEnabled {
                ForEach(displays) { display in
                    SettingsDivider()
                    SettingsHintRow(text: display.panelName(localization))
                    appearancePresetSlider(for: display, isDark: false)
                    appearancePresetSlider(for: display, isDark: true)
                }
                SettingsDivider()
                SettingsHintRow(text: localization.string(.settingsBrightnessAppearanceHint))
            }
        }
    }

    private func appearancePresetSlider(for display: DisplayBrightness, isDark: Bool) -> some View {
        let value = Binding<Double>(
            get: { Double(store.appearanceBrightnessPreset(for: display.id).value(isDark: isDark)) },
            set: { store.setAppearanceBrightness(Int($0.rounded()), isDark: isDark, for: display.id) }
        )
        let title = localization.string(isDark ? .settingsBrightnessAppearanceDark : .settingsBrightnessAppearanceLight)
        return SettingsRow(
            isDark ? "moon.fill" : "sun.max.fill",
            tint: isDark ? .indigo : .orange,
            title: title
        ) {
            HStack {
                Slider(value: value, in: 1...100, step: 1)
                    .frame(width: 130)
                    .accessibilityLabel(Text(display.panelName(localization) + " " + title))
                Text("\(Int(value.wrappedValue.rounded()))%")
                    .font(PanelText.value.font()).foregroundStyle(.secondary)
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }

    private var lampGroup: some View {
        SettingsGroup(localization.string(.lampName)) {
            SettingsToggleRow(
                symbol: "lightbulb.fill", tint: .orange,
                title: localization.string(.lampShow), isOn: $store.showsRedmiLamp
            )
            if store.showsRedmiLamp {
                SettingsDivider()
                PanelLevelNameSetting(.lamp).defaultAppStorage(store.defaults)
                SettingsRow("computermouse", tint: .orange, title: localization.string(.lampStep)) {
                    Picker(localization.string(.lampStep), selection: $store.redmiLampWheelStep) {
                        ForEach(1...5, id: \.self) { step in
                            Text(localization.format(.lampStepValue, step)).tag(step)
                        }
                    }
                    .labelsHidden()
                    .settingsMenuPickerWidth()
                }
            }
        }
    }
}
