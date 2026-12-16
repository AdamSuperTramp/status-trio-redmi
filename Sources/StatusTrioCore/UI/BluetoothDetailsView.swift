import Combine
import CoreBluetooth
import IOBluetooth
import SwiftUI

@MainActor
enum BluetoothPanelStrings {
    static func text(_ zh: String, _ en: String, _ localization: Localization) -> String {
        localization.resolvedLanguage == .simplifiedChinese ? zh : en
    }

    static func fixedDevice(_ localization: Localization) -> String {
        text("固定显示设备", "Pinned Device", localization)
    }

    static func noFixedDevice(_ localization: Localization) -> String {
        text("不固定", "None", localization)
    }
}

struct BluetoothPinnedDevice {
    static let preference = "redmi.panel.pinnedBluetoothDevice"

    let id: String
    let name: String

    init?(rawValue: String) {
        let fields = rawValue.split(separator: "\n", maxSplits: 1)
        guard fields.count == 2 else { return nil }
        id = String(fields[0])
        name = String(fields[1])
    }

    static func encode(_ device: BluetoothDevice) -> String {
        device.id + "\n" + device.name
    }

    @MainActor
    func summary(devices: [BluetoothDevice], levels: [String: BluetoothBatteryLevel],
                 hasLiveStatus: Bool, localization: Localization) -> String {
        let device = devices.first { $0.id == id }
        let label = device?.name ?? name
        guard hasLiveStatus, device?.isConnected == true else {
            return label + " · " + localization.string(.bluetoothNotConnected)
        }
        guard let level = levels[BluetoothBatteryReader.normalizedAddress(id)],
              let battery = level.main ?? level.left ?? level.right else { return label }
        return label + " · " + (Double(battery) / 100).formatted(.percent.locale(localization.resolvedLanguage.locale))
    }
}

/// A single discovery window. This performs no pairing, GATT connections or polling.
@MainActor
private final class BluetoothPanelDiscovery: NSObject, ObservableObject,
    @preconcurrency CBCentralManagerDelegate, @preconcurrency IOBluetoothDeviceInquiryDelegate {
    @Published private(set) var names: [String: String] = [:]
    @Published private(set) var isScanning = false
    private var central: CBCentralManager?
    private var inquiry: IOBluetoothDeviceInquiry?
    private var deadline: Task<Void, Never>?

    func start() {
        stop()
        names = [:]
        isScanning = true
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        if let scan = IOBluetoothDeviceInquiry(delegate: self) {
            inquiry = scan
            scan.inquiryLength = 6
            scan.updateNewDeviceNames = false
            if scan.start() != kIOReturnSuccess { inquiry = nil }
        }
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            self?.stop()
        }
    }

    func stop() {
        deadline?.cancel()
        deadline = nil
        central?.stopScan()
        central?.delegate = nil
        central = nil
        let scan = inquiry
        inquiry = nil
        scan?.delegate = nil
        _ = scan?.stop()
        if isScanning { isScanning = false }
    }

    func centralManagerDidUpdateState(_ manager: CBCentralManager) {
        guard manager === central, isScanning else { return }
        if manager.state == .poweredOn {
            manager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        } else {
            manager.stopScan()
        }
    }

    func centralManager(_ manager: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        guard manager === central, isScanning,
              advertisementData[CBAdvertisementDataIsConnectable] as? Bool == true,
              let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        names[peripheral.identifier.uuidString] = name
    }

    func deviceInquiryDeviceFound(_ sender: IOBluetoothDeviceInquiry, device: IOBluetoothDevice) {
        guard sender === inquiry, isScanning, !device.isPaired(),
              let address = device.addressString, let name = device.name, !name.isEmpty else { return }
        names[address] = name
    }
}

struct BluetoothDetailsView: View {
    @ObservedObject var controller: BluetoothDeviceController
    @ObservedObject var radioPower: BluetoothRadioPowerController
    let showsBatteryLevels: Bool
    let onBack: () -> Void
    let onOpenSettings: () -> Void
    let onRequestAuthorization: () -> Void
    let onOpenPermissionSettings: () -> Void

    @EnvironmentObject private var localization: Localization
    @Environment(\.statusPanelVisibility) private var panelVisibility
    @State private var isPanelVisible = false
    @StateObject private var nearby = BluetoothPanelDiscovery()
    private let batteryToken = "redmi.bluetooth.details"

    private var isPoweredOff: Bool {
        controller.availability == .poweredOff
            || (controller.availability != .available && radioPower.power == .off)
    }

    private var canScan: Bool {
        controller.authorization == .allowed && !isPoweredOff
            && (controller.availability == .available || radioPower.power == .on)
    }
    private var known: [BluetoothDevice] {
        guard !isPoweredOff, controller.availability == .available else { return [] }
        return BluetoothDeviceListPresentation.uniquelyIdentifiedDevices(controller.devices.filter {
            !$0.isUnpairedGhost && !$0.isReadOverTheAir
        })
    }

    private var nearbyNames: [String] {
        // CoreBluetooth does not expose hardware addresses. Compare advertised
        // names across transports so one dual-mode accessory is shown once.
        let knownNames = Set(known.map { $0.name.lowercased() })
        var seen = Set<String>()
        return nearby.names.values.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }.filter { !knownNames.contains($0.lowercased()) && seen.insert($0.lowercased()).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Button(action: onBack) { Image(systemName: "chevron.left") }
                    .accessibilityLabel(localization.string(.commonBack))
                Text(localization.string(.bluetoothTitle)).font(.headline)
                Spacer()
                Button(action: { refreshPage() }) { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel(localization.string(.bluetoothRefresh))
                    .disabled(controller.authorization != .allowed)
            }
            if controller.authorization == .notDetermined {
                Button(localization.string(.bluetoothActionRequestAuthorization), action: onRequestAuthorization)
            } else if controller.authorization != .allowed {
                Button(localization.string(.bluetoothActionOpenPermissionSettings), action: onOpenPermissionSettings)
            } else if isPoweredOff {
                Text(localization.string(.bluetoothOff)).foregroundStyle(.secondary)
            } else if canScan {
                group("已连接", "Connected", devices: known.filter(\.isConnected))
                group("已配对未连接", "Paired, Not Connected", devices: known.filter { !$0.isConnected })
                Text(BluetoothPanelStrings.text("附近可发现", "Nearby Discoverable", localization))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(nearbyNames, id: \.self) { name in Label(name, systemImage: "dot.radiowaves.left.and.right") }
                if nearby.isScanning {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(BluetoothPanelStrings.text("正在查找设备…", "Finding devices…", localization))
                            .foregroundStyle(.secondary)
                    }
                } else if nearbyNames.isEmpty {
                    Text(BluetoothPanelStrings.text("未发现附近设备", "No nearby devices found", localization))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if radioPower.power == .unknown {
                Text(localization.string(.bluetoothInitializing)).foregroundStyle(.secondary)
            } else {
                Text(localization.string(.bluetoothUnavailable)).foregroundStyle(.secondary)
            }
            Divider()
            Button(localization.string(.bluetoothActionOpenSettings), action: onOpenSettings)
        }
        .buttonStyle(.plain)
        .onReceive(panelVisibility) { visible in
            // The visibility publisher replays its value when SwiftUI resubscribes.
            // Ignore replays so discovery updates cannot start another discovery.
            guard isPanelVisible != visible else { return }
            isPanelVisible = visible
            if visible { refreshPage() } else { stop() }
        }
        .onChange(of: canScan) { enabled in
            if enabled { startDiscoveryIfNeeded() } else { stop() }
        }
        .onDisappear {
            isPanelVisible = false
            stop()
        }
    }

    private func stop() {
        nearby.stop()
        controller.releaseBatteryLevels(batteryToken)
    }

    private func refreshPage() {
        guard isPanelVisible, controller.authorization == .allowed else { return }
        nearby.stop()
        radioPower.refresh()
        startDiscoveryIfNeeded()
    }

    private func startDiscoveryIfNeeded() {
        guard isPanelVisible, canScan, !nearby.isScanning else { return }
        controller.refreshFromUser()
        if showsBatteryLevels { controller.requestBatteryLevels(batteryToken) }
        nearby.start()
    }

    @ViewBuilder
    private func group(_ zh: String, _ en: String, devices: [BluetoothDevice]) -> some View {
        if !devices.isEmpty {
            Text(BluetoothPanelStrings.text(zh, en, localization)).font(.caption).foregroundStyle(.secondary)
            ForEach(devices) { device in
                let address = BluetoothBatteryReader.normalizedAddress(device.id)
                BluetoothDeviceRow(
                    device: device,
                    batteryLevels: showsBatteryLevels && device.isConnected ? controller.displayableBatteryLevels : [:],
                    actionState: controller.deviceActionStates[address],
                    isConfirmingDisconnect: controller.pendingDisconnectConfirmation == address
                        && BluetoothDeviceActionPolicy.requiresConfirmation(for: device),
                    onPerformAction: { controller.performDeviceAction(for: device) },
                    onRequestDisconnect: { controller.requestDisconnectConfirmation(for: device) },
                    onCancelDisconnect: { controller.cancelDisconnectConfirmation() }
                )
            }
        }
    }
}
