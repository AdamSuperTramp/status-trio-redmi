import SwiftUI

enum ReefLamp: String, CaseIterable, Identifiable {
    case purple = "s1", white = "s2"
    var id: String { rawValue }
    var title: LocalizationKey { self == .purple ? .reefPurple : .reefWhite }
    var tint: Color { self == .purple ? .purple : .orange }
}

struct ReefStrip {
    let device: String

    init?(_ id: String) {
        guard (1...20).contains(id.count), id.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        device = id
    }

    static func decode(_ data: Data) -> [ReefLamp: Bool]? {
        struct Status: Decodable {
            struct Properties: Decodable { let main, s1, s2: Bool }
            let model: String
            let properties: Properties
        }
        guard let status = try? JSONDecoder().decode(Status.self, from: data),
              status.model == "iot.plug.pw6u1", status.properties.main else { return nil }
        return [.purple: status.properties.s1, .white: status.properties.s2]
    }

    static func confirmed(_ data: Data, lamp: ReefLamp, desired: Bool) -> Bool {
        struct Result: Decodable { let channel: String; let on: Bool }
        guard let result = try? JSONDecoder().decode(Result.self, from: data) else { return false }
        return result.channel == lamp.rawValue && result.on == desired
    }

    func run(_ args: [String]) async -> Data? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Projects/mac-control/devices/mijia/mijia")
        guard case .exited(let data) = await BoundedProcessInvocation.run(
            executableURL: url, arguments: args, timeout: .seconds(15), outputLimit: 16384
        ) else { return nil }
        return data
    }
}

// Keep the pairing local and independent of imported panel preferences.
@MainActor
final class ReefLights: ObservableObject {
    static let shared = ReefLights()
    private let strip: ReefStrip?
    private let defaults: UserDefaults
    @Published var order: [ReefLamp] {
        didSet { defaults.set(order.map(\.rawValue), forKey: "reefOrder") }
    }
    @Published var hidden: Set<ReefLamp> {
        didSet { defaults.set(hidden.map(\.rawValue), forKey: "reefHidden") }
    }
    var visible: [ReefLamp] { order.filter { !hidden.contains($0) } }
    @Published private(set) var states: [ReefLamp: Bool] = [:]
    @Published private(set) var reading = false
    @Published private(set) var writing: ReefLamp?
    @Published private(set) var uncertain = false
    var busy: Bool { reading || writing != nil }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let id = try? String(contentsOf: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Projects/mac-control/.state/reef-strip-id"), encoding: .utf8)
        strip = ReefStrip(id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
        let saved = defaults.stringArray(forKey: "reefOrder")?.compactMap(ReefLamp.init(rawValue:)) ?? []
        order = saved.count == ReefLamp.allCases.count && Set(saved) == Set(ReefLamp.allCases)
            ? saved : ReefLamp.allCases
        hidden = Set(defaults.stringArray(forKey: "reefHidden")?.compactMap(ReefLamp.init(rawValue:)) ?? [])
    }

    func refresh() {
        guard !busy else { return }
        states = [:]
        guard let strip else { return }
        reading = true
        Task {
            defer { reading = false }
            if let data = await strip.run(["status", strip.device]), let result = ReefStrip.decode(data) {
                states = result
                uncertain = false
            }
        }
    }

    func activate(_ lamp: ReefLamp) {
        guard !busy, visible.contains(lamp) else { return }
        guard let strip, let current = states[lamp] else { refresh(); return }
        writing = lamp
        Task {
            defer { writing = nil }
            if let data = await strip.run(["set", strip.device, lamp.rawValue, current ? "off" : "on"]),
               ReefStrip.confirmed(data, lamp: lamp, desired: !current) {
                states[lamp] = !current
            } else {
                states = [:]
                uncertain = true
            }
        }
    }
}

private struct LampTile: ActionTileContent {
    let title: String
    let subtitle: String
    let isOn: Bool
    let isEnabled: Bool
    let isApplying: Bool
    let blocked: Bool
    let showsMenuHint = false
    var symbol: String { isOn ? "lightbulb.fill" : "lightbulb" }
    var shortTitle: String { title }
    var help: String { title + " · " + subtitle }
    var accessibilityValue: String { subtitle }
}

struct MijiaCard: View {
    @ObservedObject var lights: ReefLights
    @EnvironmentObject private var localization: Localization
    @AppStorage("reefColumns") private var columns = QuickActionColumns.four
    @AppStorage("reefHeight") private var height = QuickActionTileHeight.standard

    private func status(_ lamp: ReefLamp) -> LocalizationKey {
        if lights.reading { return .reefRead }
        if lights.writing == lamp { return .quickActionsTileApplying }
        guard let on = lights.states[lamp] else { return lights.uncertain ? .reefUnconfirmed : .reefUnknown }
        return on ? .quickActionsTileOn : .quickActionsStatusOff
    }

    var body: some View {
        QuickActionGridLayout(columns: columns, tileHeight: height) {
            ForEach(lights.visible) { lamp in
                ActionTile(presentation: LampTile(
                    title: localization.string(lamp.title), subtitle: localization.string(status(lamp)),
                    isOn: lights.states[lamp] == true, isEnabled: !lights.busy,
                    isApplying: lights.busy, blocked: lights.states[lamp] == nil
                ), effectiveTint: lamp.tint, isCompact: columns.usesCompactTile || height.usesCompactMetrics) {
                    lights.activate(lamp)
                }
            }
        }
        .onAppear { lights.refresh() }
    }
}

struct MijiaSettings: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject private var lights = ReefLights.shared
    @EnvironmentObject private var localization: Localization
    @AppStorage("reefColumns") private var columns = QuickActionColumns.four
    @AppStorage("reefHeight") private var height = QuickActionTileHeight.standard

    var body: some View {
        SettingsPage {
            SettingsGroup(localization.string(.mijia)) {
                SettingsToggleRow(symbol: "house.fill", tint: .teal,
                    title: localization.string(.hardwareMonitorSettingsShowInPanel),
                    subtitle: localization.string(.reefHint),
                    isOn: Binding(get: { store.enabledPopupSections.contains(.mijia) },
                                  set: { store.setPopupSection(.mijia, enabled: $0) }))
                SettingsDivider()
                ActionLayoutSettings(columns: $columns, height: $height, prefix: "mijia")
            }
            SettingsGroup(localization.string(.reefList),
                          titleHint: localization.string(.settingsReorderHint)) {
                SettingsCustomRow {
                    List {
                        ForEach(lights.order) { lamp in
                            ActionChoiceRow(title: localization.string(lamp.title), symbol: "lightbulb.fill",
                                            tint: lamp.tint, enabled: Binding(
                                get: { !lights.hidden.contains(lamp) },
                                set: { enabled in
                                    if enabled { lights.hidden.remove(lamp) } else { lights.hidden.insert(lamp) }
                                }))
                        }
                        .onMove { lights.order.move(fromOffsets: $0, toOffset: $1) }
                    }
                    .listStyle(.inset)
                    .frame(height: CGFloat(lights.order.count) * 32 + 12)
                }
            }
        }
    }
}
