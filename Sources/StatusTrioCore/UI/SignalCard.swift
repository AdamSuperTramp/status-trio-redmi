import SwiftUI

struct SignalCard: View {
    @ObservedObject var monitor: SignalMonitor
    let items: [SignalItem]
    @EnvironmentObject private var l: Localization
    @AppStorage("signal.columns") private var columns = QuickActionColumns.four
    @AppStorage("signal.height") private var height = QuickActionTileHeight.standard
    @AppStorage("signal.highlight") private var highlight = true

    @AppStorage("signal.showScreen") private var showScreen = true

    @AppStorage("local.panel.signalTitle") private var showTitle = true
    @AppStorage("local.panel.feedback") private var feedback = true
    @State private var slowRead = false

    private var message: LocalizationKey? {
        if monitor.failed { return .signalFailed }
        if monitor.busy { return nil }
        if monitor.reading == .offline { return .signalOffline }
        if monitor.reading.screenOn == false { return .signalSpeaker }
        return monitor.reading.current == nil ? .signalUnknown : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                if showTitle {
                    Label(l.string(.signalSources), systemImage: PopupSection.signalSources.systemImage)
                }
                if let message {
                    Text(l.string(message)).panelText(.note).lineLimit(1)
                        .foregroundStyle(feedback && message != .signalSpeaker ? Color.orange : Color.secondary)
                        .help(l.string(message))
                }
                Spacer()
                if slowRead || monitor.changingScreen {
                    ProgressView().controlSize(.mini).accessibilityLabel(l.string(.localPanelUpdating))
                }
                if showScreen && RedmiVolumeReader.lanUID == nil {
                    SignalScreenButton(monitor: monitor)
                }
                Button { monitor.refresh() } label: {
                    PanelActionGlyph(systemName: "arrow.clockwise", font: .caption,
                                     size: PanelSummaryActionMetrics.hitTarget)
                }
                    .panelGlyphFeedback().help(l.string(.signalRefresh))
                    .disabled(monitor.busy)
            }.panelText(.heading).foregroundStyle(.secondary)
            if !items.isEmpty {
                QuickActionGridLayout(columns: columns, tileHeight: height) {
                    ForEach(items) { item in
                        let active = monitor.reading.current == item.id
                        let switching = monitor.switching == item.id
                        let detail = item.id.detail + (active ? " · " + l.string(.signalActive) : "")
                        ActionTile(presentation: DeviceTile(
                            symbol: item.icon, title: item.name(l),
                            subtitle: switching ? l.string(.quickActionsTileApplying) : detail,
                            isOn: highlight && active, isEnabled: monitor.canSwitch,
                            isApplying: switching, blocked: false
                        ), effectiveTint: item.tint.color, isCompact: columns.usesCompactTile || height.usesCompactMetrics) {
                            monitor.select(item.id)
                        }
                    }
                }
            }
        }
        .task(id: monitor.readingNow) {
            slowRead = false
            guard monitor.readingNow else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            if !Task.isCancelled && monitor.readingNow { slowRead = true }
        }
        .contextMenu {
            Button(l.string(.signalRefresh)) { monitor.refresh() }
        }
    }
}

struct SignalScreenButton: View {
    @ObservedObject var monitor: SignalMonitor
    @EnvironmentObject private var l: Localization

    @AppStorage("local.panel.screenButton") private var bordered = true
    @State private var hovering = false
    private var title: LocalizationKey {
        guard let on = monitor.reading.screenOn else { return .signalScreen }
        return on ? .signalScreenOff : .signalScreenOn
    }

    var body: some View {
        let metrics = RuntimeUIOverrides.shared
        let active = monitor.reading.screenOn == false || hovering
        let tint = active ? Color.accentColor : Color.primary
        let fill = active ? metrics.metric("panel.screenHover", fallback: 0.18)
                          : metrics.metric("panel.screenTint", fallback: 0.08)
        return Button { monitor.toggleScreen() } label: {
            Text(l.string(title)).panelText(.heading)
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .padding(.horizontal, metrics.metric("panel.screenPadding", fallback: 9))
                .frame(minHeight: PanelSummaryActionMetrics.hitTarget)
                .background(Capsule().fill(tint.opacity(bordered ? Double(fill) : 0)))
                .overlay(Capsule().strokeBorder(tint.opacity(bordered
                    ? Double(metrics.metric("panel.screenBorder", fallback: 0.26)) : 0)))
                .contentShape(Capsule())
        }
            .buttonStyle(PanelRowStyle())
            .onHover { hovering = $0 }
            .disabled(monitor.busy || monitor.reading.screenOn == nil)
            .help(l.string(.signalScreenHint))
    }
}
