import SwiftUI
import Combine

struct DeviceTile: ActionTileContent, Equatable {
    let symbol: String
    let title: String
    let subtitle: String
    let isOn: Bool
    let isEnabled: Bool
    let isApplying: Bool
    let blocked: Bool
    var shortTitle: String { title }
    var help: String { title + " · " + subtitle }
    var accessibilityValue: String { subtitle }
}

// The action captures the device, including its confirmation policy.
private struct TerminalButton: View, Equatable {
    let item: TerminalDevice
    let tile: DeviceTile
    let compact: Bool
    let activate: () -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item && lhs.tile == rhs.tile && lhs.compact == rhs.compact
    }

    var body: some View {
        let tint = item.tint.color
        ActionTile(presentation: tile, effectiveTint: tint, isCompact: compact, onActivate: activate)
    }
}

struct TerminalCard: View {
    @ObservedObject var devices: TerminalStore
    @EnvironmentObject private var l: Localization
    @AppStorage("reefColumns") private var columns = QuickActionColumns.four
    @AppStorage("reefHeight") private var height = QuickActionTileHeight.standard
    @Environment(\.statusPanelVisibility) private var visibility
    @State private var presented = false
    @State private var pending: TerminalDevice?
    @State private var desired = false

    private func status(_ item: TerminalDevice) -> LocalizationKey {
        if !item.available { return .terminalOffline }
        if devices.reading.contains(item.did) { return .reefRead }
        if devices.writing[item.did] == item.id { return .quickActionsTileApplying }
        guard let on = devices.states[item.id] else {
            return devices.uncertain.contains(item.id) ? .reefUnconfirmed : .reefUnknown
        }
        return on ? .quickActionsTileOn : .quickActionsStatusOff
    }

    private func activate(_ item: TerminalDevice) {
        guard let on = devices.states[item.id] else {
            Task { await devices.refresh(only: item.did) }
            return
        }
        if item.confirm {
            desired = !on
            pending = item
        } else {
            Task { await devices.switchPower(item, to: !on) }
        }
    }

    var body: some View {
        QuickActionGridLayout(columns: columns, tileHeight: height) {
            ForEach(devices.visible) { item in
                TerminalButton(item: item, tile: DeviceTile(
                    symbol: item.icon, title: item.name(l), subtitle: l.string(status(item)),
                    isOn: devices.states[item.id] == true, isEnabled: item.available && !devices.busy(item.did),
                    isApplying: devices.reading.contains(item.did) || devices.writing[item.did] == item.id, blocked: !item.available || devices.states[item.id] == nil
                ), compact: columns.usesCompactTile || height.usesCompactMetrics) {
                    activate(item)
                }.equatable()
            }
        }
        .onReceive(visibility) { visible in
            guard presented != visible else { return }
            presented = visible
            if visible { Task { await devices.refresh(reuseRecent: true) } }
            else { pending = nil }
        }
        .onDisappear { presented = false }
        .alert(item: $pending) { item in
            let label = l.string(desired ? .terminalOn : .terminalOff)
            let target = desired
            return Alert(title: Text(label + " · " + item.name(l)),
                         message: Text(item.detail + "\n" + l.string(item.outlet == .plug ? .terminalCheck : .terminalPort)),
                         primaryButton: .destructive(Text(label)) {
                             Task { await devices.switchPower(item, to: target, confirmed: true) }
                         }, secondaryButton: .cancel(Text(l.string(.commonCancel))))
        }
    }
}
