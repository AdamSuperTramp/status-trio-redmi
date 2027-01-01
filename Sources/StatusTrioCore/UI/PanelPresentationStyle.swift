import AppKit
import SwiftUI

enum PanelSummaryActionMetrics {
    static var hitTarget: CGFloat { RuntimeUIOverrides.shared.metric("panelAction.hitTarget", fallback: 24) }
    /// Named brightness rows add a fixed label column after this icon.
    static var leadingGlyphSlot: CGFloat { RuntimeUIOverrides.shared.metric("panelAction.leadingGlyphSlot", fallback: 24) }
    /// One fixed square slot for every *trailing* action glyph in a summary row.
    ///
    /// Sizing each action to a fixed slot — instead of its SF Symbol's natural
    /// ink width — is what keeps one row's action columns on the same vertical
    /// lines as another row's. A caption-weight `chevron.right` and a
    /// body-weight `arrow.clockwise` have very different natural widths; without
    /// a shared slot the middle button shifts the whole cluster, so the gear
    /// lands in a different column on the Wi-Fi and Bluetooth rows.
    ///
    /// 30 equals the widest trailing glyph (the gear's ink) plus the two
    /// `iconInset` paddings the natural-width path used to add, so switching to
    /// fixed slots keeps every row's previous edge-to-edge rhythm and leaves the
    /// same width for its text and sliders. A tighter slot would widen those
    /// columns and re-wrap the battery runtime subtitle; a wider one would drift
    /// from the established spacing budget.
    static var actionSlot: CGFloat { RuntimeUIOverrides.shared.metric("panelAction.actionSlot", fallback: 30) }
    /// The one gap between trailing action slots. Every summary row uses it, so
    /// a two-icon row and the four-icon battery row share a single rhythm.
    static var actionSpacing: CGFloat { RuntimeUIOverrides.shared.metric("panelAction.actionSpacing", fallback: 2) }
    /// Horizontal padding around a natural-width glyph. Only the non-summary
    /// glyph path uses it (disclosure rows, section headers); summary rows size
    /// their trailing actions with `actionSlot` instead.
    static var iconInset: CGFloat { RuntimeUIOverrides.shared.metric("panelAction.iconInset", fallback: 6) }
}

/// One optical and hit-target container for every trailing status-panel action.
/// Keeping the image centered inside a square target prevents SF Symbols with
/// different intrinsic bounds from drifting vertically between rows.
struct PanelActionGlyph: View {
    let systemName: String
    var font: Font = .body
    /// An explicit square slot for callers that align on a fixed size. Every
    /// summary-row trailing action passes `actionSlot` so its column matches the
    /// other rows; `nil` keeps the natural-glyph sizing used outside the summary
    /// rows (disclosure rows, section headers).
    var size: CGFloat? = nil
    /// A row may pin the symbol to its measured centre when a taller neighbouring
    /// text block makes the default optical correction unnecessary.
    var verticalOpticalOffset: CGFloat? = nil

    var body: some View {
        Group {
            if let size {
                Image(systemName: systemName)
                    .font(font)
                    .frame(width: size, height: size, alignment: .center)
            } else {
                // Natural glyph width with one shared inset: a narrow chevron
                // and a wide gear then read the same distance apart.
                Image(systemName: systemName)
                    .font(font)
                    .padding(.horizontal, PanelSummaryActionMetrics.iconInset)
                    .frame(height: PanelSummaryActionMetrics.hitTarget)
            }
        }
        .offset(y: verticalOpticalOffset ?? defaultOpticalOffsetY)
    }

    /// SF Symbols keep their own ink bounds inside an equal frame. The gear's
    /// lower optical center differs from chevrons and switches by half a point.
    /// A quarter-point correction lands between the two raster centres without
    /// introducing a compensating drift in the opposite direction.
    private var defaultOpticalOffsetY: CGFloat {
        systemName == "gearshape" ? -0.25 : 0
    }
}

extension PanelTint {
    func color(caution: Color = .orange) -> Color {
        switch self {
        case .primary: .primary
        case .secondary: .secondary
        case .positive: .green
        case .caution: caution
        case .critical: .red
        }
    }
}

/// Shared by the single-column battery row and paired section labels.
struct PanelSummarySymbol: View {
    let state: PanelSummaryState
    var size: CGFloat = 15

    var body: some View {
        if let gauge = state.batteryGauge {
            battery(gauge)
        } else {
            PanelSymbolView(source: state.symbol, size: size)
        }
    }

    private func battery(_ gauge: PanelBatteryGauge) -> some View {
        let width = size * 1.32
        let height = size * 0.71
        let fill = width * CGFloat(gauge.progress)
        let shell = RoundedRectangle(cornerRadius: height * 0.24, style: .continuous)
        return HStack(spacing: size * 0.05) {
            ZStack(alignment: .leading) {
                shell.strokeBorder(lineWidth: 1).opacity(0.65)
                Rectangle().frame(width: fill)
            }
            .frame(width: width, height: height, alignment: .leading)
            .clipShape(shell)
            // Cut the marker out of the fill and tint it over the empty part.
            .overlay { marker(gauge.marker).blendMode(.destinationOut) }
            .compositingGroup()
            .overlay {
                marker(gauge.marker)
                    .frame(width: width, height: height)
                    .mask(alignment: .trailing) { Rectangle().frame(width: width - fill) }
            }
            Capsule().frame(width: size * 0.09, height: height * 0.4)
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder
    private func marker(_ marker: PanelBatteryGauge.Marker) -> some View {
        if marker != .none {
            Image(systemName: marker == .bolt ? "bolt.fill" : StatusIconGeometry.batteryPlugSymbolName)
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.58, height: size * 0.55)
        }
    }
}

struct PanelSymbolView: View {
    let source: IconSymbolSource
    var size: CGFloat = 15
    var weight: Font.Weight = .medium

    var body: some View {
        switch source {
        case let .symbol(name, variableValue, fallback):
            Image(systemName: resolvedSymbolName(name, fallback: fallback), variableValue: variableValue)
                .font(.system(size: size, weight: weight))
        case let .image(url, fallbackSymbol):
            if let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFit().frame(width: size, height: size)
            } else {
                Image(systemName: resolvedSymbolName(fallbackSymbol, fallback: nil))
                    .font(.system(size: size, weight: weight))
            }
        case let .primitive(primitive):
            if primitive == .flip6 {
                Image(nsImage: AudioArtwork.flip6).resizable().frame(width: size, height: size)
            } else if primitive == .earClip {
                Image(nsImage: AudioArtwork.earClip).resizable().frame(width: size, height: size)
            } else if primitive == .dedaoOwl {
                Image(nsImage: AudioArtwork.dedaoOwl).resizable().frame(width: size, height: size)
            } else {
                Image(systemName: symbolName(for: primitive)).font(.system(size: size, weight: weight))
            }
        }
    }

    private func resolvedSymbolName(_ name: String, fallback: String?) -> String {
        SymbolFallback.name(name, [fallback ?? "questionmark.circle", "questionmark.circle"])
    }

    private func symbolName(for primitive: IconPrimitive) -> String {
        switch primitive {
        case .earClip: "ear"
        case .dedaoOwl: "bird"
        case .flip6: "hifispeaker.fill"
        case .wiredPort: "cable.connector"
        case .screenWedge: "display"
        case .arrowWedge: "arrow.left.and.right"
        case .bolt: "bolt.fill"
        case .plug: "powerplug.fill"
        }
    }
}

struct PanelDetailRowsView: View {
    @EnvironmentObject private var localization: Localization
    let detailRows: [PanelDetailRow]
    var leadingInset: CGFloat = 0
    var onCopyValue: (String) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 5) {
            ForEach(detailRows, id: \.id) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.label).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if row.isCopyable {
                        Button {
                            onCopyValue(row.value)
                        } label: {
                            Text(row.value)
                                .multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .buttonStyle(PanelRowStyle())
                        .textSelection(.enabled)
                        .accessibilityLabel("\(row.label): \(row.accessibilityValue)")
                    } else {
                        Text(row.value)
                            .multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                            // Let a long value take the height it needs and
                            // wrap onto a second line instead of truncating.
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .foregroundStyle(row.tint.color())
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.leading, leadingInset)
    }
}
