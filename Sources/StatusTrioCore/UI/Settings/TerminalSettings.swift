import SwiftUI

struct TerminalSettings: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject private var devices = TerminalStore.shared
    @EnvironmentObject private var l: Localization
    @AppStorage("reefColumns") private var columns = QuickActionColumns.four
    @AppStorage("reefHeight") private var height = QuickActionTileHeight.standard
    @State private var editing: TerminalDevice?
    @State private var showIgnored = false
    @State private var showInventory = false

    var body: some View {
        SettingsPage {
            SettingsGroup(l.string(.mijia)) {
                SettingsToggleRow(symbol: "house.fill", tint: .teal,
                    title: l.string(.hardwareMonitorSettingsShowInPanel), subtitle: l.string(.reefHint),
                    isOn: Binding(get: { store.enabledPopupSections.contains(.mijia) },
                                  set: { store.setPopupSection(.mijia, enabled: $0) }))
                SettingsDivider()
                ActionLayoutSettings(columns: $columns, height: $height, prefix: "mijia")
            }
            SettingsGroup(l.string(.reefList), titleHint: l.string(.settingsReorderHint),
                          footnote: l.string(.terminalPort)) {
                SettingsCustomRow {
                    toolbar
                    if devices.failed { Text(l.string(.terminalFailed)).foregroundStyle(.orange) }
                    if showInventory, let found = devices.inventory { inventory(found) }
                    if !devices.items.isEmpty {
                        List {
                            ForEach(devices.items) { item in row(item) }
                                .onMove { offsets, index in
                                    var next = devices.items
                                    next.move(fromOffsets: offsets, toOffset: index)
                                    devices.save(next)
                                }
                        }
                        .listStyle(.inset)
                        .frame(height: min(330, CGFloat(devices.items.count) * 39 + 16))
                    }
                }
                .disabled(devices.busy)
            }
        }
        .task { await devices.readNames() }
        .sheet(item: $editing) { item in
            DeviceEditor(devices: devices, original: item, item: item).environmentObject(l)
        }
    }

    private var toolbar: some View {
        HStack {
            Button {
                showInventory.toggle()
                if showInventory && devices.inventory == nil { Task { await devices.discover() } }
            } label: {
                Label(l.string(.terminalAdd), systemImage: showInventory ? "chevron.up" : "plus")
            }
            Spacer()
            Button {
                showInventory = true
                Task { await devices.discover() }
            } label: {
                Label(l.string(devices.discovering ? .terminalLoading : .terminalRefresh),
                      systemImage: "arrow.clockwise")
            }
        }
    }

    private func row(_ item: TerminalDevice) -> some View {
        HStack {
            ActionChoiceRow(title: item.name(l), symbol: item.icon, tint: item.tint.color,
                            enabled: Binding(get: { item.enabled }, set: { value in
                var next = item
                next.enabled = value
                devices.update(next)
            }))
            Text(item.available ? item.detail : l.string(.terminalOffline) + " · " + item.detail)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Button { editing = item } label: { Image(systemName: "pencil") }
                .buttonStyle(.borderless).help(l.string(.terminalEdit))
        }
    }

    private func inventory(_ found: [DiscoveredDevice]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if found.contains(where: { devices.ignored.contains($0.did) }) {
                Toggle(l.string(.terminalShowIgnored), isOn: $showIgnored)
            }
            ForEach(found.filter { showIgnored || !devices.ignored.contains($0.did) }) { source in
                HStack {
                    Text((source.name ?? source.model ?? "") + " · …" + source.did.suffix(4))
                    Spacer()
                    if devices.ignored.contains(source.did) {
                        Button(l.string(.terminalRestore)) { devices.ignore(source.did, hidden: false) }
                    } else if !source.supported {
                        Text(l.string(.terminalUnsupported)).foregroundStyle(.secondary)
                    } else if source.isOnline != true {
                        Text(l.string(.terminalOffline))
                    } else {
                        let free = source.ports.filter { port in
                            !devices.items.contains { $0.did == source.did && $0.outlet == port }
                        }
                        if free.isEmpty {
                            Text(l.string(.terminalEmpty)).foregroundStyle(.secondary)
                        } else {
                            Menu(l.string(.terminalAdd)) {
                                ForEach(free, id: \.self) { port in
                                    Button(port == .plug ? l.string(.terminalPlug) : port.rawValue.uppercased()) {
                                        editing = TerminalDevice(did: source.did, outlet: port, model: source.model,
                                            source: source.name ?? "", alias: source.aliases?[source.did + "/" + port.rawValue] ?? "")
                                    }
                                }
                            }.fixedSize()
                        }
                    }
                    if !devices.ignored.contains(source.did) {
                        Button(l.string(.terminalIgnore)) { devices.ignore(source.did, hidden: true) }
                    }
                }
            }
            Divider()
        }.font(.callout)
    }
}

private struct DeviceEditor: View {
    @ObservedObject var devices: TerminalStore
    let original: TerminalDevice
    @State private var saveFailed = false
    @State var item: TerminalDevice
    @EnvironmentObject private var l: Localization
    @Environment(\.dismiss) private var dismiss
    @State private var destination: Outlet?
    @State private var removing = false
    private let symbols = ["power", "lightbulb.fill", "fanblades.fill", "water.waves",
                           "drop.fill", "bubbles.and.sparkles.fill", "bolt.fill", "sun.max.fill"]

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(l.string(.terminalEdit)).font(.headline)
            Text(item.detail).foregroundStyle(.secondary)
            if item.outlet != .plug && devices.items.contains(where: { $0.id == item.id }) {
                Picker(l.string(.terminalOutlet), selection: Binding(
                    get: { destination ?? item.outlet }, set: { destination = $0 }
                )) {
                    ForEach(Outlet.stripPorts, id: \.self) { port in
                        Text(port.rawValue.uppercased()).tag(port)
                    }
                }.pickerStyle(.segmented)
                if let port = destination, port != item.outlet {
                    if let other = devices.items.first(where: { $0.did == item.did && $0.outlet == port }) {
                        Text(l.string(.terminalSwap) + " · " + other.name(l) + " → " + item.port)
                            .foregroundStyle(.orange)
                    }
                    Text(l.string(.terminalRewire)).font(.caption)
                }
            }
            TextField(l.string(.terminalAlias), text: $item.alias)
            DeviceAppearancePicker(icon: $item.icon, tint: $item.tint, symbols: symbols)
            Toggle(l.string(.hardwareMonitorSettingsShowInPanel), isOn: $item.enabled)
            if destination == nil || destination == item.outlet {
                Toggle(l.string(.terminalConfirm), isOn: $item.confirm)
            }
            if saveFailed { Text(l.string(.terminalSyncError)).foregroundStyle(.orange) }
            Text(l.string(item.outlet == .plug ? .terminalCheck : .terminalPort)).font(.caption).foregroundStyle(.secondary)
            HStack {
                if devices.items.contains(where: { $0.id == item.id }) {
                    Button(l.string(.terminalRemove), role: .destructive) { removing = true }
                        .disabled(devices.busy)
                }
                Spacer()
                Button(l.string(.commonCancel)) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(l.string(.terminalSave)) {
                    item.alias = item.alias.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task {
                        if await devices.commit(item, original: original, destination: destination) { dismiss() }
                        else { saveFailed = true }
                    }
                }.keyboardShortcut(.defaultAction).disabled(devices.busy)
            }
        }.disabled(devices.busy).interactiveDismissDisabled(devices.busy).padding(22).frame(width: 440)
        .alert(l.string(.terminalRemove) + " · " + item.name(l), isPresented: $removing) {
            Button(l.string(.terminalRemove), role: .destructive) {
                devices.save(devices.items.filter { $0.id != item.id })
                dismiss()
            }
            Button(l.string(.commonCancel), role: .cancel) {}
        }
    }
}

struct DeviceAppearancePicker: View {
    @Binding var icon: String
    @Binding var tint: DeviceTint
    let symbols: [String]
    @EnvironmentObject private var l: Localization

    var body: some View {
        Picker(l.string(.terminalIcon), selection: $icon) {
            ForEach(symbols, id: \.self) { icon in Image(systemName: icon).tag(icon) }
        }.pickerStyle(.segmented)
        HStack {
            Text(l.string(.terminalColor))
            ForEach(DeviceTint.allCases, id: \.self) { choice in
                Button { tint = choice } label: {
                    Circle().fill(choice.color).frame(width: 22, height: 22)
                        .overlay { if tint == choice { Image(systemName: "checkmark").foregroundStyle(.white) } }
                }.buttonStyle(.plain).accessibilityLabel(choice.rawValue)
            }
        }
    }
}
