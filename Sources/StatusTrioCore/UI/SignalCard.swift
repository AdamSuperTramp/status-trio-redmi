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
                if showScreen {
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
    private var title: LocalizationKey {
        guard let on = monitor.reading.screenOn else { return .signalScreen }
        return on ? .signalScreenOff : .signalScreenOn
    }

    var body: some View {
        Button { monitor.toggleScreen() } label: {
            Text(l.string(title))
                .font(.system(.caption, weight: .medium))
                .lineLimit(1)
                .fixedSize()
        }
        .buttonStyle(ScreenActionStyle(bordered: bordered, wake: monitor.reading.screenOn == false))
        .disabled(monitor.busy || monitor.reading.screenOn == nil)
        .help(l.string(.signalScreenHint))
    }
}

private struct ScreenActionStyle: ButtonStyle {
    let bordered: Bool
    let wake: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let metrics = RuntimeUIOverrides.shared
        let active = enabled && (hovered || configuration.isPressed)
        let color: Color = wake && enabled ? .accentColor : .primary
        let shape = RoundedRectangle(cornerRadius: metrics.metric("panel.screenRadius", fallback: 6), style: .continuous)
        let fill = metrics.metric(active ? "panel.screenHover" : "panel.screenTint", fallback: active ? 0.11 : 0.055)
        return configuration.label
            .foregroundStyle(enabled ? color.opacity(0.82) : Color.secondary)
            .padding(.horizontal, metrics.metric("panel.screenPadding", fallback: 10))
            .frame(minHeight: PanelSummaryActionMetrics.hitTarget)
            .background(shape.fill(color.opacity(bordered || active ? Double(fill) : 0)))
            .overlay(shape.strokeBorder(color.opacity(bordered
                ? Double(metrics.metric("panel.screenBorder", fallback: 0.12)) : 0)))
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.68 : 1)
            .onHover { hovered = $0 }
    }
}
