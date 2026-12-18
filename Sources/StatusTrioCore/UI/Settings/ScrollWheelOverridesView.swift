import SwiftUI

struct ScrollWheelOverridesView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var statusStore: SystemStatusStore
    @EnvironmentObject private var localization: Localization

    private struct Device: Identifiable {
        let id: String
        let name: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text(localization.string(.scrollOverridesTitle))
                    .font(PanelText.heading.font())
                    .foregroundStyle(.secondary)
                Button {
                    store.scrollWheelOverrides.append(ScrollWheelOverride(percent: store.popupScrollWheelStepPercent))
                } label: {
                    Image(systemName: "plus.circle")
                }
                .buttonStyle(.plain)
                .help(localization.string(.scrollOverridesAdd))
                Spacer()
            }.padding(.horizontal, 2)
            if !store.scrollWheelOverrides.isEmpty {
                SettingsGroup {
                    ForEach(store.scrollWheelOverrides) { entry in
                        row(entry)
                    }
                }
            }
        }
    }

    private func row(_ entry: ScrollWheelOverride) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker(localization.string(.scrollOverridesType), selection: Binding(
                    get: { entry.kind },
                    set: { value in update(entry.id) { $0.kind = value; $0.deviceID = nil; $0.deviceName = nil } }
                )) {
                    Text(localization.string(.scrollOverridesType)).tag(nil as ScrollWheelOverrideKind?)
                    ForEach(ScrollWheelOverrideKind.allCases) { kind in
                        Text(kindName(kind)).tag(Optional(kind))
                    }
                }.labelsHidden()
                Picker(localization.string(.scrollOverridesDevice), selection: Binding(
                    get: { entry.deviceID },
                    set: { value in update(entry.id) { item in
                        item.deviceID = value
                        item.deviceName = devices(for: item.kind).first(where: { $0.id == value })?.name
                    } }
                )) {
                    Text(localization.string(.scrollOverridesDevice)).tag(nil as String?)
                    if let id = entry.deviceID, !devices(for: entry.kind).contains(where: { $0.id == id }) {
                        Text(entry.deviceName ?? id).tag(Optional(id))
                    }
                    ForEach(devices(for: entry.kind).filter { device in
                        device.id == entry.deviceID || !store.scrollWheelOverrides.contains {
                            $0.id != entry.id && $0.kind == entry.kind && $0.deviceID == device.id
                        }
                    }) { device in
                        Text(device.name).tag(Optional(device.id))
                    }
                }.labelsHidden().disabled(entry.kind == nil)
                Button {
                    store.scrollWheelOverrides.removeAll { $0.id == entry.id }
                } label: { Image(systemName: "trash") }
                .buttonStyle(.plain)
                .help(localization.string(.scrollOverridesDelete))
            }
            HStack {
                Slider(value: Binding(
                    get: { entry.percent },
                    set: { value in update(entry.id) { $0.percent = (value * 2).rounded() / 2 } }
                ), in: SettingsStore.popupScrollWheelStepPercentRange)
                Text("\(entry.percent, specifier: "%.1f")%")
                    .font(PanelText.value.font()).foregroundStyle(.secondary)
                    .frame(width: 48, alignment: .trailing)
            }
        }
        .padding(.horizontal, SettingsMetrics.rowPaddingH)
        .padding(.vertical, SettingsMetrics.rowPaddingV)
    }

    private func update(_ id: UUID, _ change: (inout ScrollWheelOverride) -> Void) {
        guard let index = store.scrollWheelOverrides.firstIndex(where: { $0.id == id }) else { return }
        change(&store.scrollWheelOverrides[index])
    }

    private func kindName(_ kind: ScrollWheelOverrideKind) -> String {
        switch kind {
        case .output: localization.string(.scrollOverridesOutput)
        case .brightness: localization.string(.scrollOverridesBrightness)
        case .input: localization.string(.scrollOverridesInput)
        }
    }

    private func devices(for kind: ScrollWheelOverrideKind?) -> [Device] {
        switch kind {
        case .output:
            let devices = statusStore.liveVolume.outputDevices + [statusStore.liveVolume.currentDevice].compactMap { $0 }
            var seen = Set<String>()
            return devices.compactMap { device in
                guard let uid = device.uid, !uid.isEmpty, seen.insert(uid).inserted else { return nil }
                return Device(id: uid, name: device.name ?? uid)
            }
        case .brightness:
            return statusStore.liveBrightness.displays.map { Device(id: $0.id, name: $0.name) }
        case .input:
            return statusStore.liveInput.devices.compactMap { device in
                guard let uid = device.uid, !uid.isEmpty else { return nil }
                return Device(id: uid, name: device.name ?? uid)
            }
        case nil: return []
        }
    }
}
