import SwiftUI

/// Edits the display-only name of one audio device. The system device name stays
/// visible above the field so an alias never hides which hardware it describes.
struct AudioDeviceAliasEditor: View {
    @EnvironmentObject private var localization: Localization
    @Environment(\.dismiss) private var dismiss

    let systemName: String
    let save: (String) -> Void
    @State private var alias: String

    init(systemName: String, alias: String, save: @escaping (String) -> Void) {
        self.systemName = systemName
        self.save = save
        _alias = State(initialValue: alias)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(localization.string(.settingsAudioAliasEdit)).font(.headline)
            Text(localization.format(.settingsAudioAliasSystemName, systemName))
                .foregroundStyle(.secondary)
            TextField(localization.string(.settingsAudioAlias), text: $alias)
            HStack {
                Spacer()
                Button(localization.string(.commonCancel)) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(localization.string(.terminalSave)) {
                    alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                    save(alias)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 440)
    }
}
