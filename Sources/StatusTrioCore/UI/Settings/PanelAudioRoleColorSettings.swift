import SwiftUI

struct PanelAudioRoleColorSettings: View {
    @ObservedObject var store: SettingsStore
    @EnvironmentObject private var localization: Localization
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    var body: some View {
        SettingsGroup(
            localization.string(.settingsAudioRoleColorsTitle),
            footnote: localization.string(.settingsAudioRoleColorsFootnote)
        ) {
            ForEach(PanelAudioRole.allCases, id: \.self) { role in
                SettingsRow(
                    title: localization.string(role.titleKey),
                    subtitle: localization.string(role.descriptionKey),
                    leading: {
                        SettingsIcon(
                            glyph: role.settingsGlyph,
                            tint: role.settingsTint
                        )
                    },
                    trailing: { controls(for: role) }
                )
                SettingsDivider()
            }
            SettingsRow(
                "arrow.counterclockwise",
                tint: .secondary,
                title: localization.string(.settingsAudioRoleColorsResetAll)
            ) {
                Button(localization.string(.settingsBatteryColorsReset)) {
                    store.panelAudioRoleColors.resetAll()
                }
                .controlSize(.small)
                .disabled(!store.panelAudioRoleColors.hasCustomColor)
            }
        }
    }

    private func controls(for role: PanelAudioRole) -> some View {
        HStack(spacing: 8) {
            ColorPicker(
                localization.string(.settingsAudioRoleColor),
                selection: colorBinding(for: role),
                supportsOpacity: false
            )
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel(
                localization.format(
                    .commonLabelValue,
                    localization.string(role.titleKey),
                    localization.string(.settingsAudioRoleColor)
                )
            )

            Button {
                store.panelAudioRoleColors.reset(role)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .panelGlyphFeedback()
            .help(localization.string(.settingsBatteryColorsReset))
            .accessibilityLabel(
                localization.format(
                    .commonLabelValue,
                    localization.string(role.titleKey),
                    localization.string(.settingsBatteryColorsReset)
                )
            )
            .disabled(store.panelAudioRoleColors[role] == .default)
        }
    }

    private func colorBinding(for role: PanelAudioRole) -> Binding<Color> {
        Binding(
            get: {
                let rgba = PanelAudioRolePalette.resolved(
                    store.panelAudioRoleColors[role],
                    role: role,
                    dark: colorScheme == .dark,
                    increasedContrast: colorSchemeContrast == .increased
                )
                return IconAppearanceColorConversion.color(from: rgba)
            },
            set: { color in
                store.panelAudioRoleColors[role] = .opaqueCustom(
                    IconAppearanceColorConversion.iconRGBA(from: color)
                )
            }
        )
    }
}

private extension PanelAudioRole {
    var titleKey: LocalizationKey {
        switch self {
        case .bluetooth: .settingsAudioRoleBluetoothTitle
        case .output: .settingsAudioRoleOutputTitle
        case .input: .settingsAudioRoleInputTitle
        }
    }

    var descriptionKey: LocalizationKey {
        switch self {
        case .bluetooth: .settingsAudioRoleBluetoothDescription
        case .output: .settingsAudioRoleOutputDescription
        case .input: .settingsAudioRoleInputDescription
        }
    }

    var settingsGlyph: SettingsGlyph {
        switch self {
        case .bluetooth: .bluetoothRune
        case .output: .symbol("speaker.wave.2.fill")
        case .input: .symbol("mic.fill")
        }
    }

    var settingsTint: Color {
        switch self {
        case .bluetooth: .blue
        case .output: .green
        case .input: .purple
        }
    }
}
