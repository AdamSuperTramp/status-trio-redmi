import SwiftUI

struct SignalItem: Identifiable, Codable, Equatable {
    let id: SignalSource
    var alias: String
    var icon: String
    var tint: DeviceTint
    var enabled = true

    static let defaults = [
        SignalItem(id: .usb, alias: "Air", icon: "laptopcomputer", tint: .blue),
        SignalItem(id: .hdmi1, alias: "mini", icon: "macmini", tint: .teal),
        SignalItem(id: .hdmi2, alias: "AdamPC", icon: "desktopcomputer", tint: .purple),
        SignalItem(id: .home, alias: "", icon: "tv", tint: .orange)
    ]

    @MainActor func name(_ l: Localization) -> String {
        if !alias.isEmpty { return alias }
        return id == .home ? l.string(.signalHome) : id.port
    }

    static func decode(_ data: Data) -> [Self] {
        guard let items = try? JSONDecoder().decode([Self].self, from: data),
              items.count == defaults.count, Set(items.map(\.id)) == Set(SignalSource.allCases)
        else { return defaults }
        return items
    }
}

struct SignalSettings: View {
    @ObservedObject var store: SettingsStore
    @EnvironmentObject private var l: Localization
    @AppStorage("signal.items") private var data = Data()
    @AppStorage("signal.columns") private var columns = QuickActionColumns.four
    @AppStorage("signal.height") private var height = QuickActionTileHeight.standard
    @AppStorage("signal.hide") private var hide = true
    @AppStorage("signal.highlight") private var highlight = true
    @State private var editing: SignalItem?

    private func update(_ item: SignalItem) {
        let items = SignalItem.decode(data).map { $0.id == item.id ? item : $0 }
        if let encoded = try? JSONEncoder().encode(items) { data = encoded }
    }

    var body: some View {
        SettingsPage {
            SettingsGroup(l.string(.signalSources)) {
                SettingsToggleRow(symbol: "display.2", tint: .blue,
                    title: l.string(.hardwareMonitorSettingsShowInPanel),
                    isOn: Binding(get: { store.enabledPopupSections.contains(.signalSources) },
                                  set: { store.setPopupSection(.signalSources, enabled: $0) }))
                SettingsDivider()
                SettingsToggleRow(symbol: "cable.connector", title: l.string(.signalHide), isOn: $hide)
                SettingsDivider()
                SettingsToggleRow(symbol: "circle.inset.filled", title: l.string(.signalHighlight), isOn: $highlight)
                SettingsDivider()
                ActionLayoutSettings(columns: $columns, height: $height, prefix: "signal")
            }
            SettingsGroup(l.string(.signalList), titleHint: l.string(.settingsReorderHint)) {
                SettingsCustomRow {
                    List {
                        ForEach(SignalItem.decode(data)) { item in
                            HStack {
                                ActionChoiceRow(title: item.name(l), symbol: item.icon, tint: item.tint.color,
                                    enabled: Binding(get: { item.enabled }, set: { value in
                                        var next = item
                                        next.enabled = value
                                        update(next)
                                    }))
                                Text(item.id.detail).font(.caption).foregroundStyle(.secondary)
                                Button { editing = item } label: { Image(systemName: "pencil") }
                                    .buttonStyle(.borderless).help(l.string(.signalEdit))
                            }
                        }.onMove { offsets, index in
                            var next = SignalItem.decode(data)
                            next.move(fromOffsets: offsets, toOffset: index)
                            if let encoded = try? JSONEncoder().encode(next) { data = encoded }
                        }
                    }.listStyle(.inset).frame(height: 172)
                }
            }
        }.sheet(item: $editing) { item in
            SignalEditor(item: item, save: { update($0) }).environmentObject(l)
        }
    }
}

private struct SignalEditor: View {
    @State var item: SignalItem
    let save: (SignalItem) -> Void
    @EnvironmentObject private var l: Localization
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(l.string(.signalEdit)).font(.headline)
            Text(item.id.detail).foregroundStyle(.secondary)
            TextField(l.string(.signalAlias), text: $item.alias)
            DeviceAppearancePicker(icon: $item.icon, tint: $item.tint,
                symbols: ["laptopcomputer", "macmini", "desktopcomputer", "tv", "display", "gamecontroller.fill", "house.fill", "cable.connector"])
            Toggle(l.string(.hardwareMonitorSettingsShowInPanel), isOn: $item.enabled)
            HStack {
                Spacer()
                Button(l.string(.commonCancel)) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l.string(.terminalSave)) {
                    item.alias = item.alias.trimmingCharacters(in: .whitespacesAndNewlines)
                    save(item)
                    dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 440)
    }
}
