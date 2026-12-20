import SwiftUI

struct BluetoothPinSettings: View {
    @EnvironmentObject private var l: Localization
    let devices: [BluetoothDevice]
    @AppStorage(BluetoothPinnedDevice.preference) private var first = ""
    @AppStorage(BluetoothPinnedDevice.secondPreference) private var second = ""
    @AppStorage("local.panel.pinAlias1") private var firstAlias = ""
    @AppStorage("local.panel.pinAlias2") private var secondAlias = ""
    @AppStorage("local.panel.batteryColor") private var batteryColor = true

    var body: some View {
        SettingsGroup(BluetoothPanelStrings.fixedDevice(l)) {
            VStack(alignment: .leading, spacing: SettingsMetrics.rowPaddingV) {
                choice(BluetoothPanelStrings.fixedDevice(l), $first, $firstAlias, excluding: second)
                choice(l.string(.localPanelSecond), $second, $secondAlias, excluding: first)
                HStack {
                    Button(l.string(.localPanelSwap)) {
                        let old = (first, firstAlias)
                        first = second
                        firstAlias = secondAlias
                        second = old.0
                        secondAlias = old.1
                    }.disabled(first.isEmpty && second.isEmpty)
                    Spacer()
                    Button(l.string(.localPanelReset)) {
                        first = ""
                        second = ""
                        firstAlias = ""
                        secondAlias = ""
                        batteryColor = true
                    }
                }
                Divider()
                Toggle(l.string(.localPanelBattery), isOn: $batteryColor)
            }.padding(SettingsMetrics.rowPaddingH)
        }
    }

    private func choice(_ title: String, _ raw: Binding<String>, _ alias: Binding<String>,
                        excluding other: String) -> some View {
        let selected = BluetoothPinnedDevice(rawValue: raw.wrappedValue)
        let excluded = BluetoothPinnedDevice(rawValue: other)?.id
        let selection = Binding<String>(get: { raw.wrappedValue }, set: { value in
            if value != raw.wrappedValue {
                alias.wrappedValue = ""
                raw.wrappedValue = value
            }
        })
        return HStack {
            Picker(title, selection: selection) {
                Text(BluetoothPanelStrings.noFixedDevice(l)).tag("")
                ForEach(devices.filter { $0.id != excluded }) { device in
                    Text(device.name).tag(selected?.id == device.id ? raw.wrappedValue : BluetoothPinnedDevice.encode(device))
                }
                if let selected, !devices.contains(where: { $0.id == selected.id }) {
                    Text(selected.name).tag(raw.wrappedValue)
                }
            }
            TextField(l.string(.localPanelAlias), text: alias)
                .disabled(selected == nil)
                .frame(width: SettingsMetrics.menuPickerWidth)
        }
    }
}
