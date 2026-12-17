import SwiftUI

enum Outlet: String, CaseIterable, Codable {
    case s1, s2, s3, s4, s5, s6, usb

    var preset: (LocalizationKey, String, DeviceTint) {
        switch self {
        case .s1: (.reefPurple, "lightbulb.fill", .purple)
        case .s2: (.reefWhite, "lightbulb.fill", .orange)
        case .s3: (.terminalSkimmer, "bubbles.and.sparkles.fill", .teal)
        case .s4: (.terminalFan, "fanblades.fill", .green)
        case .s5: (.terminalFilter, "water.waves", .blue)
        case .s6: (.terminalPump, "drop.fill", .blue)
        case .usb: (.terminalTopup, "drop.fill", .teal)
        }
    }
}

enum DeviceTint: String, Codable, CaseIterable {
    case purple, orange, teal, green, blue, pink
    var color: Color {
        switch self {
        case .purple: .purple
        case .orange: .orange
        case .teal: .teal
        case .green: .green
        case .blue: .blue
        case .pink: .pink
        }
    }
}

struct TerminalDevice: Codable, Identifiable, Equatable {
    let did: String
    var outlet: Outlet
    var id: String { did + "/" + outlet.rawValue }
    var source = ""
    var alias = ""
    var icon = "power"
    var tint = DeviceTint.teal
    var enabled = false
    var confirm = true
    var available = true
    var port: String { outlet.rawValue.uppercased() }
    var detail: String { "\(source) · …\(did.suffix(4)) · \(port)" }

    @MainActor func name(_ l: Localization) -> String {
        if !alias.isEmpty { return alias }
        return (source.isEmpty ? l.string(.terminalStrip) : source) + " " + port
    }
}

struct DiscoveredDevice: Decodable, Identifiable {
    let did: String
    let name: String?
    let model: String?
    let isOnline: Bool?
    var id: String { did }
    var supported: Bool { model == StripClient.model && StripClient.valid(did) }
}

enum StripClient {
    static let model = "iot.plug.pw6u1"
    static func valid(_ id: String) -> Bool {
        (1...20).contains(id.count) && id.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func decode(_ data: Data) -> [Outlet: Bool]? {
        struct Response: Decodable {
            struct Properties: Decodable {
                let main, s1, s2, s3, s4, s5, s6, usb: Bool
            }
            let model: String
            let properties: Properties
        }
        guard let result = try? JSONDecoder().decode(Response.self, from: data),
              result.model == model, result.properties.main else { return nil }
        let p = result.properties
        return [.s1: p.s1, .s2: p.s2, .s3: p.s3, .s4: p.s4, .s5: p.s5, .s6: p.s6, .usb: p.usb]
    }

    static func confirmed(_ data: Data, outlet: Outlet, desired: Bool) -> Bool {
        struct Result: Decodable { let channel: String; let on: Bool }
        guard let result = try? JSONDecoder().decode(Result.self, from: data) else { return false }
        return result.channel == outlet.rawValue && result.on == desired
    }

    static func run(_ args: [String]) async -> Data? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Projects/mac-control/devices/mijia/mijia")
        guard case .exited(let data) = await BoundedProcessInvocation.run(
            executableURL: url, arguments: args, timeout: .seconds(15), outputLimit: 131072
        ) else { return nil }
        return data
    }
}

@MainActor
final class TerminalStore: ObservableObject {
    static let shared = TerminalStore()
    private var invalidFile = false
    private let file: URL
    private let run: @Sendable ([String]) async -> Data?
    @Published private(set) var items: [TerminalDevice] = []
    @Published private(set) var inventory: [DiscoveredDevice]?
    @Published private(set) var states: [String: Bool] = [:]
    @Published private(set) var reading = false
    @Published private(set) var discovering = false
    @Published private(set) var writing: String?
    @Published private(set) var uncertain: String?
    @Published private(set) var failed = false
    var busy: Bool { reading || discovering || writing != nil }
    var visible: [TerminalDevice] { items.filter(\.enabled) }

    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Projects/mac-control/.state")
    }

    init(directory: URL = TerminalStore.directory, defaults: UserDefaults = .standard,
         run: @escaping @Sendable ([String]) async -> Data? = { await StripClient.run($0) }) {
        self.run = run
        file = directory.appendingPathComponent("terminal-devices.json")
        if FileManager.default.fileExists(atPath: file.path) {
            guard let saved = try? JSONDecoder().decode([TerminalDevice].self, from: Data(contentsOf: file)),
                  Self.valid(saved) else { invalidFile = true; failed = true; return }
            items = saved
            return
        }
        guard let raw = try? String(contentsOf: directory.appendingPathComponent("reef-strip-id"), encoding: .utf8)
        else { return }
        let did = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard StripClient.valid(did) else { failed = true; return }
        let old = defaults.stringArray(forKey: "reefOrder") ?? []
        let hidden = defaults.stringArray(forKey: "reefHidden") ?? []
        let order = old == ["s2", "s1"] ? [Outlet.s2, .s1] : [.s1, .s2]
        let l = Localization(defaults: defaults)
        save((order + Outlet.allCases.dropFirst(2)).map { port in
            let (key, icon, tint) = port.preset
            return TerminalDevice(did: did, outlet: port, alias: l.string(key), icon: icon, tint: tint,
                                  enabled: order.contains(port) && !hidden.contains(port.rawValue),
                                  confirm: !order.contains(port))
        })
    }

    static func valid(_ list: [TerminalDevice]) -> Bool {
        Set(list.map(\.id)).count == list.count && list.allSatisfy { StripClient.valid($0.did) }
    }

    func save(_ list: [TerminalDevice]) {
        guard !invalidFile, Self.valid(list), !busy else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(list).write(to: file, options: .atomic)
            items = list
            failed = false
        } catch { failed = true }
    }

    func update(_ item: TerminalDevice) {
        var next = items
        if let index = next.firstIndex(where: { $0.id == item.id }) { next[index] = item }
        else { next.append(item) }
        save(next)
    }

    // A wiring change moves the load's label and preferences together.
    func reassign(_ item: TerminalDevice, to port: Outlet) {
        guard port != item.outlet, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var next = items
        if let other = items.firstIndex(where: { $0.did == item.did && $0.outlet == port }) {
            next[other].outlet = item.outlet
            next[other].confirm = true
        }
        next[index] = item
        next[index].outlet = port
        next[index].confirm = true
        states = [:]
        save(next)
    }

    func discover() async {
        guard !busy else { return }
        discovering = true
        let data = await run(["list"])
        discovering = false
        guard let data, let found = try? JSONDecoder().decode([DiscoveredDevice].self, from: data),
              Set(found.map(\.did)).count == found.count else { failed = true; inventory = nil; return }
        inventory = found
        states = [:]
        let byID = Dictionary(uniqueKeysWithValues: found.filter(\.supported).map { ($0.did, $0) })
        save(items.map { item in
            var next = item
            next.available = byID[item.did]?.isOnline == true
            if let name = byID[item.did]?.name { next.source = name }
            return next
        })
    }

    func refresh() async {
        guard !busy else { return }
        reading = true
        defer { reading = false }
        states = [:]
        let groups = Dictionary(grouping: visible.filter(\.available), by: \.did)
        for (did, group) in groups {
            guard let data = await run(["status", did]), let values = StripClient.decode(data) else { continue }
            for device in group {
                states[device.id] = values[device.outlet]
                if uncertain == device.id { uncertain = nil }
            }
        }
    }

    func switchPower(_ item: TerminalDevice, to desired: Bool, confirmed: Bool = false) async {
        guard !busy, visible.contains(item), item.available, states[item.id] == !desired,
              !item.confirm || confirmed else { return }
        writing = item.id
        defer { writing = nil }
        if let data = await run(["set", item.did, item.outlet.rawValue, desired ? "on" : "off"]),
           StripClient.confirmed(data, outlet: item.outlet, desired: desired) {
            states[item.id] = desired
        } else {
            states[item.id] = nil
            uncertain = item.id
        }
    }
}
