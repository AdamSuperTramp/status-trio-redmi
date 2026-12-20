import SwiftUI

/// Local presentation choices deliberately travel neither with hardware IDs
/// nor with the shared settings export.
struct LocalPanelSettings: View {
    @EnvironmentObject private var l: Localization
    @AppStorage("local.panel.width") private var width = 0
    @AppStorage("local.panel.gap") private var gap = 0
    @AppStorage("local.panel.compactInput") private var compact = true
    @AppStorage("local.panel.hideDuplicate") private var hideDuplicate = true
    @AppStorage("local.panel.quickTitle") private var quick = true
    @AppStorage("local.panel.terminalTitle") private var terminal = true
    @AppStorage("local.panel.brightnessTitle") private var brightness = true
    @AppStorage("local.panel.signalTitle") private var signal = true
    @AppStorage("local.panel.feedback") private var feedback = true
    @AppStorage("local.panel.screenButton") private var screenButton = true

    var body: some View {
        SettingsGroup(l.string(.localPanelLayout)) {
            VStack(alignment: .leading, spacing: SettingsMetrics.rowPaddingV) {
                dimension(.localPanelWidth, value: $width, current: PanelLayout.resolvedWidth(width), range: 300...400)
                dimension(.localPanelGap, value: $gap, current: PanelLayout.resolvedGap(gap), range: 4...16)
                Divider()
                Text(l.string(.localPanelTitles)).panelText(.heading)
                HStack {
                    Toggle(l.string(PopupSection.brightness.titleKey), isOn: $brightness)
                    Toggle(l.string(PopupSection.quickActions.titleKey), isOn: $quick)
                    Toggle(l.string(PopupSection.signalSources.titleKey), isOn: $signal)
                    Toggle(l.string(PopupSection.mijia.titleKey), isOn: $terminal)
                }
                Divider()
                Toggle(l.string(.localPanelHideVolume), isOn: $hideDuplicate)
                Toggle(l.string(.localPanelCompact), isOn: $compact)
                Toggle(l.string(.localPanelFeedback), isOn: $feedback)
                if RedmiVolumeReader.lanUID == nil {
                    Toggle(l.string(.localPanelScreen), isOn: $screenButton)
                }
                Button(l.string(.localPanelReset)) {
                    width = 0
                    gap = 0
                    compact = true
                    hideDuplicate = true
                    brightness = true
                    quick = true
                    signal = true
                    terminal = true
                    feedback = true
                    screenButton = true
                }
            }
            .padding(SettingsMetrics.rowPaddingH)
        }
    }

    private func dimension(_ key: LocalizationKey, value: Binding<Int>, current: CGFloat,
                           range: ClosedRange<Int>) -> some View {
        let control = Binding<Int>(get: { min(range.upperBound, max(range.lowerBound, Int(current))) },
                                   set: { value.wrappedValue = $0 })
        return HStack {
            Text(l.string(key))
            Spacer()
            Text(verbatim: "\(Int(current)) pt").panelText(.value)
            Stepper(l.string(key), value: control, in: range).labelsHidden()
        }
    }
}
