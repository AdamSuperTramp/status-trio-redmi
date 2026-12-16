import Foundation
import Testing
@testable import StatusTrioCore

@MainActor
struct PanelBluetoothVisibilityTests {
    @Test func connectedAndPinnedRowsRespectPanelExclusion() {
        let id = "AA:BB:CC:DD:EE:FF"
        let key = BluetoothDeviceIdentity.preferenceKey(id)
        let connected = BluetoothDevice(id: id, name: "Headset", kind: .audio, isConnected: true)
        let row = BluetoothDisplayRow(device: connected, sourceIDs: [id])
        #expect(BluetoothDeviceListPresentation.isQuickAccessRow(row, alwaysShownIDs: []))
        #expect(!BluetoothDeviceListPresentation.isQuickAccessRow(row, alwaysShownIDs: [key], hiddenIDs: [key]))
        let disconnected = BluetoothDevice(id: id, name: "Headset", kind: .audio, isConnected: false)
        let pinned = BluetoothDisplayRow(device: disconnected, sourceIDs: [id])
        #expect(BluetoothDeviceListPresentation.isQuickAccessRow(pinned, alwaysShownIDs: [key]))
        #expect(!BluetoothDeviceListPresentation.isQuickAccessRow(pinned, alwaysShownIDs: []))
    }
    @Test func visibilityCyclesAndPersistsWithoutChangingBackgroundHide() throws {
        let name = "PanelBluetoothVisibilityTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = SettingsStore(defaults: defaults, systemChargeLimit: { nil })
        let id = "AA:BB:CC:DD:EE:FF"
        let key = BluetoothDeviceIdentity.preferenceKey(id)
        store.cyclePanelBluetoothVisibility([id])
        #expect(store.alwaysShownBluetoothDeviceIDs?.contains(key) == true)
        store.cyclePanelBluetoothVisibility([id])
        #expect(store.alwaysShownBluetoothDeviceIDs?.contains(key) == false)
        #expect(store.panelHiddenBluetoothDeviceIDs.contains(key))
        #expect(!store.hiddenBluetoothDeviceAddresses.contains(key))
        #expect(SettingsStore(defaults: defaults, systemChargeLimit: { nil }).panelHiddenBluetoothDeviceIDs.contains(key))
        store.cyclePanelBluetoothVisibility([id])
        #expect(!store.panelHiddenBluetoothDeviceIDs.contains(key))
        #expect(store.alwaysShownBluetoothDeviceIDs?.contains(key) == false)
    }
}
