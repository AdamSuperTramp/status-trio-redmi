import SwiftUI

enum Outlet: String, CaseIterable, Codable {
    case s1, s2, s3, s4, s5, s6, usb, plug
    static let stripPorts = allCases.filter { $0 != .plug }

    var preset: (LocalizationKey, String, DeviceTint) {
        switch self {
        case .plug: (.terminalPlug, "lightbulb.fill", .teal)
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
    var model: String?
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
        if outlet == .plug { return source }
        return (source.isEmpty ? l.string(.terminalStrip) : source) + " " + port
    }
}

struct DiscoveredDevice: Decodable, Identifiable {
    let did: String
    let name: String?
    let model: String?
    let isOnline: Bool?
    var id: String { did }
    let aliases: [String: String]?
    var ports: [Outlet] {
        if model == StripClient.model { return Outlet.stripPorts }
        return StripClient.singleModels.contains(model ?? "") ? [.plug] : []
    }
    var supported: Bool { !ports.isEmpty && StripClient.valid(did) }
}

enum StripClient {
    static let singleModels = ["iot.plug.socn1", "cuco.plug.cp1d"]
    static let model = "iot.plug.pw6u1"
    static func valid(_ id: String) -> Bool {
        (1...20).contains(id.count) && id.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func decode(_ data: Data, expected: String = model) -> [Outlet: Bool]? {
        if singleModels.contains(expected) {
            struct Single: Decodable { let model: String; let properties: [String: Bool] }
            guard let response = try? JSONDecoder().decode(Single.self, from: data),
                  response.model == expected, let value = response.properties["plug"] else { return nil }
            return [.plug: value]
        }
        guard expected == model else { return nil }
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
    private let defaults: UserDefaults
    @Published private(set) var ignored: Set<String>
    func ignore(_ did: String, hidden: Bool) {
        if hidden { ignored.insert(did) } else { ignored.remove(did) }
        defaults.set(Array(ignored), forKey: "ignoredTerminalIDs")
    }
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
        self.defaults = defaults
        ignored = Set(defaults.stringArray(forKey: "ignoredTerminalIDs") ?? [])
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
        save((order + Outlet.stripPorts.dropFirst(2)).map { port in
            let (key, icon, tint) = port.preset
            return TerminalDevice(did: did, outlet: port, alias: l.string(key), icon: icon, tint: tint,
                                  enabled: order.contains(port) && !hidden.contains(port.rawValue),
                                  confirm: !order.contains(port))
        })
    }

    static func valid(_ list: [TerminalDevice]) -> Bool {
        Set(list.map(\.id)).count == list.count && list.allSatisfy {
            StripClient.valid($0.did) && ($0.outlet == .plug
                ? StripClient.singleModels.contains($0.model ?? "")
                : ($0.model ?? StripClient.model) == StripClient.model)
        }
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
    func reassigned(_ item: TerminalDevice, to port: Outlet) -> [TerminalDevice] {
        guard port != .plug, item.outlet != .plug, port != item.outlet, let index = items.firstIndex(where: { $0.id == item.id }) else { return items }
        var next = items
        if let other = items.firstIndex(where: { $0.did == item.did && $0.outlet == port }) {
            next[other].outlet = item.outlet
            next[other].confirm = true
        }
        next[index] = item
        next[index].outlet = port
        next[index].confirm = true
        return next
    }

    private struct Shared: Decodable { let aliases: [String: String] }
    private struct Change: Encodable { let key, old, name: String }

    func applyNames(_ aliases: [String: String]) {
        let next = items.map { item in
            var updated = item
            updated.alias = aliases[item.id] ?? ""
            return updated
        }
        if next != items { save(next) }
    }

    func readNames() async {
        guard !busy else { return }
        discovering = true
        let data = await run(["names"])
        discovering = false
        guard let data, let shared = try? JSONDecoder().decode(Shared.self, from: data) else {
            failed = true
            return
        }
        applyNames(shared.aliases)
    }

    func commit(_ item: TerminalDevice, original: TerminalDevice, destination: Outlet?) async -> Bool {
        guard !busy, !invalidFile else { return false }
        var next = items
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            guard items[index] == original else { return false }
            if let destination, destination != item.outlet {
                next = reassigned(item, to: destination)
            } else { next[index] = item }
        } else { next.append(item) }
        guard Self.valid(next) else { return false }
        var changes = [Change]()
        for entry in next {
            let old = items.first(where: { $0.id == entry.id })?.alias ?? (entry.id == original.id ? original.alias : "")
            if old != entry.alias { changes.append(Change(key: entry.id, old: old, name: entry.alias)) }
        }
        if !changes.isEmpty {
            guard let data = try? JSONEncoder().encode(changes) else { return false }
            let hex = data.map { String(format: "%02x", $0) }.joined()
            discovering = true
            let response = await run(["rename", hex])
            discovering = false
            guard let response, let shared = try? JSONDecoder().decode(Shared.self, from: response),
                  changes.allSatisfy({ (shared.aliases[$0.key] ?? "") == $0.name }) else {
                failed = true
                return false
            }
        }
        states = [:]
        save(next)
        return !failed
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
            next.available = byID[item.did]?.isOnline == true && byID[item.did]?.model == (item.model ?? StripClient.model)
            if let aliases = byID[item.did]?.aliases { next.alias = aliases[item.id] ?? "" }
            if let name = byID[item.did]?.name { next.source = name }
            return next
        })
    }

    func refresh() async {
        guard !busy else { return }
        reading = true
        var names: [String: String]?
        defer { reading = false; if let names { applyNames(names) } }
        states = [:]
        let groups = Dictionary(grouping: visible.filter(\.available), by: \.did)
        for (did, group) in groups {
            guard let data = await run(["status", did]), let values = StripClient.decode(data, expected: group.first?.model ?? StripClient.model) else { continue }
            names = (try? JSONDecoder().decode(Shared.self, from: data))?.aliases ?? names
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
        var args = ["set", item.did, item.outlet.rawValue, desired ? "on" : "off"]
        if item.outlet == .plug, let model = item.model { args.append(model) }
        if let data = await run(args),
           StripClient.confirmed(data, outlet: item.outlet, desired: desired) {
            states[item.id] = desired
        } else {
            states[item.id] = nil
            uncertain = item.id
        }
    }
}
