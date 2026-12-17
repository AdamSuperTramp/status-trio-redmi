import SwiftUI

private struct DeviceTile: ActionTileContent {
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

struct TerminalCard: View {
    @ObservedObject var devices: TerminalStore
    @EnvironmentObject private var l: Localization
    @AppStorage("reefColumns") private var columns = QuickActionColumns.four
    @AppStorage("reefHeight") private var height = QuickActionTileHeight.standard
    @State private var pending: TerminalDevice?
    @State private var desired = false

    private func status(_ item: TerminalDevice) -> LocalizationKey {
        if !item.available { return .terminalOffline }
        if devices.reading { return .reefRead }
        if devices.writing == item.id { return .quickActionsTileApplying }
        guard let on = devices.states[item.id] else {
            return devices.uncertain == item.id ? .reefUnconfirmed : .reefUnknown
        }
        return on ? .quickActionsTileOn : .quickActionsStatusOff
    }

    private func activate(_ item: TerminalDevice) {
        guard let on = devices.states[item.id] else {
            Task { await devices.refresh() }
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
                ActionTile(presentation: DeviceTile(
                    symbol: item.icon, title: item.name(l), subtitle: l.string(status(item)),
                    isOn: devices.states[item.id] == true, isEnabled: item.available && !devices.busy,
                    isApplying: devices.busy, blocked: devices.states[item.id] == nil
                ), effectiveTint: item.tint.color, isCompact: columns.usesCompactTile || height.usesCompactMetrics) {
                    activate(item)
                }
            }
        }
        .onAppear { Task { await devices.refresh() } }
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
