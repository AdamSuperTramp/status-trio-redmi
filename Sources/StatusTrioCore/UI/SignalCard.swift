import SwiftUI

struct SignalCard: View {
    @ObservedObject var monitor: SignalMonitor
    let items: [SignalItem]
    @EnvironmentObject private var l: Localization
    @AppStorage("signal.columns") private var columns = QuickActionColumns.four
    @AppStorage("signal.height") private var height = QuickActionTileHeight.standard
    @AppStorage("signal.highlight") private var highlight = true

    private var canSwitch: Bool {
        guard case .connected = monitor.reading else { return false }
        return monitor.switching == nil && !monitor.readingNow
    }

    private var message: LocalizationKey? {
        if monitor.failed { return .signalFailed }
        if monitor.readingNow || monitor.switching != nil { return nil }
        if monitor.reading == .offline { return .signalOffline }
        return monitor.reading.current == nil ? .signalUnknown : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label(l.string(.signalSources), systemImage: PopupSection.signalSources.systemImage)
                Spacer()
                if monitor.readingNow { ProgressView().controlSize(.mini) }
                Button { monitor.refresh() } label: {
                    PanelActionGlyph(systemName: "arrow.clockwise", font: .caption,
                                     size: PanelSummaryActionMetrics.hitTarget)
                }
                    .panelGlyphFeedback().help(l.string(.signalRefresh))
                    .disabled(monitor.readingNow || monitor.switching != nil)
            }.panelText(.heading).foregroundStyle(.secondary)
            QuickActionGridLayout(columns: columns, tileHeight: height) {
                ForEach(items) { item in
                    let active = monitor.reading.current == item.id
                    let switching = monitor.switching == item.id
                    let detail = item.id.detail + (active ? " · " + l.string(.signalActive) : "")
                    ActionTile(presentation: DeviceTile(
                        symbol: item.icon, title: item.name(l),
                        subtitle: switching ? l.string(.quickActionsTileApplying) : detail,
                        isOn: highlight && active, isEnabled: canSwitch,
                        isApplying: switching, blocked: false
                    ), effectiveTint: item.tint.color, isCompact: columns.usesCompactTile || height.usesCompactMetrics) {
                        monitor.select(item.id)
                    }
                }
            }
            if let message { Text(l.string(message)).panelText(.note).foregroundStyle(.secondary) }
        }
        .contextMenu {
            Button(l.string(.signalRefresh)) { monitor.refresh() }
        }
    }
}
