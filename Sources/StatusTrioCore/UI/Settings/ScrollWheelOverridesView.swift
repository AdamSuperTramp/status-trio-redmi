import SwiftUI

struct ScrollWheelOverridesView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var statusStore: SystemStatusStore
    @EnvironmentObject private var localization: Localization

    private struct Device: Identifiable {
        let id: String
        let name: String
        let storedName: String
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
                .panelGlyphFeedback()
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
                        item.deviceName = devices(for: item.kind).first(where: { $0.id == value })?.storedName
                    } }
                )) {
                    Text(localization.string(.scrollOverridesDevice)).tag(nil as String?)
                    if let id = entry.deviceID, !devices(for: entry.kind).contains(where: { $0.id == id }) {
                        Text(displayName(for: entry) ?? entry.deviceName ?? id).tag(Optional(id))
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
                .panelGlyphFeedback()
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
                let systemName = device.name ?? uid
                return Device(
                    id: uid,
                    name: store.outputDeviceDisplayName(for: device, unknownName: systemName),
                    storedName: systemName
                )
            }
        case .brightness:
            return statusStore.liveBrightness.displays.map {
                Device(id: $0.id, name: $0.name, storedName: $0.name)
            }
        case .input:
            return statusStore.liveInput.devices.compactMap { device in
                guard let uid = device.uid, !uid.isEmpty else { return nil }
                let systemName = device.name ?? uid
                return Device(
                    id: uid,
                    name: store.inputDeviceDisplayName(for: device, unknownName: systemName),
                    storedName: systemName
                )
            }
        case nil: return []
        }
    }

    private func displayName(for entry: ScrollWheelOverride) -> String? {
        switch entry.kind {
        case .output:
            return store.outputDeviceAlias(for: entry.deviceID)
        case .input:
            return store.inputDeviceAlias(for: entry.deviceID)
        case .brightness, .none:
            return nil
        }
    }
}
