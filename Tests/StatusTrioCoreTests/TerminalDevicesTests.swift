import Foundation
import Testing
@testable import StatusTrioCore

private actor FakeStrip {
    var calls: [[String]] = []
    func run(_ args: [String]) -> Data? {
        calls.append(args)
        switch args.first {
        case "rename":
            let hex = Array(args[1])
            let data = Data(stride(from: 0, to: hex.count, by: 2).compactMap {
                UInt8(String(hex[$0...($0 + 1)]), radix: 16)
            })
            guard let changes = try? JSONDecoder().decode([[String: String]].self, from: data) else { return nil }
            var names = [String: String]()
            for change in changes { names[change["key"] ?? ""] = change["name"] }
            return try? JSONEncoder().encode(["aliases": names])
        case "list": return Data(#"[{"did":"42","name":"Desk","model":"iot.plug.pw6u1","isOnline":true},{"did":"9","model":"other"}]"#.utf8)
        case "status": return Data(#"{"model":"iot.plug.pw6u1","properties":{"main":true,"s1":true,"s2":false,"s3":true,"s4":true,"s5":true,"s6":true,"usb":true}}"#.utf8)
        default: return nil
        }
    }
}

struct TerminalDevicesTests {
    @Test func validatesChannelAndIdentity() {
        #expect(!StripClient.valid(""))
        #expect(!StripClient.valid("1 2"))
        #expect(Outlet(rawValue: "main") == nil)
        #expect(StripClient.decode(Data("{}".utf8)) == nil)
        let data = Data(#"{"channel":"s1","on":true}"#.utf8)
        #expect(StripClient.confirmed(data, outlet: .s1, desired: true))
        #expect(!StripClient.confirmed(data, outlet: .s2, desired: true))
        #expect(!StripClient.confirmed(data, outlet: .s1, desired: false))
    }

    @MainActor @Test func migrationDiscoveryAndControls() async throws {
        let name = UUID().uuidString
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: dir)
        }
        try Data("42".utf8).write(to: dir.appendingPathComponent("reef-strip-id"))
        defaults.set(["s2", "s1"], forKey: "reefOrder")
        defaults.set(["s1"], forKey: "reefHidden")
        let fake = FakeStrip()
        let store = TerminalStore(directory: dir, defaults: defaults) { await fake.run($0) }
        #expect(store.items.count == 7)
        #expect(store.visible.map(\.outlet) == [.s2])
        #expect(store.items.dropFirst(2).allSatisfy { $0.confirm && !$0.enabled })
        var pump = store.items[4]
        pump.enabled = true
        pump.alias = "Filter"
        store.update(pump)
        await store.discover()
        #expect(store.inventory?.filter(\.supported).count == 1)
        pump = store.items[4]
        #expect(pump.alias == "Filter" && pump.source == "Desk")
        await store.refresh()
        #expect(store.states.count == 2)
        #expect(store.states[pump.id] == true)
        await store.switchPower(pump, to: false)
        #expect(await fake.calls == [["list"], ["status", "42"]])
        await store.switchPower(pump, to: false, confirmed: true)
        #expect(store.uncertain == pump.id)
        await store.switchPower(pump, to: false, confirmed: true)
        #expect(await fake.calls.count == 3)
        let saved = await store.commit(pump, original: pump, destination: .s2)
        #expect(saved)
        #expect(store.items.first?.outlet == .s5)
        #expect(store.items.first?.confirm == true)
        #expect(store.items[4].outlet == .s2)
        #expect(store.states.isEmpty)
        store.save(Array(store.items.dropFirst()))
        let restored = TerminalStore(directory: dir, defaults: defaults) { _ in nil }
        #expect(restored.items == store.items && restored.items.count == 6)
        await restored.discover()
        #expect(restored.failed && restored.items == store.items)
    }
}

extension TerminalDevicesTests {
    @MainActor @Test func plugsAndSharedNames() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = UserDefaults(suiteName: dir.lastPathComponent)!
        defer { defaults.removePersistentDomain(forName: dir.lastPathComponent) }
        let store = TerminalStore(directory: dir, defaults: defaults) { args in
            switch args.first {
            case "rename":
                return Data(#"{"aliases":{"42/plug":"Desk"}}"#.utf8)
            case "status":
                return Data(#"{"model":"cuco.plug.cp1d","properties":{"plug":false},"aliases":{"42/plug":"Lamp"}}"#.utf8)
            default: return nil
            }
        }
        store.ignore("9", hidden: true)
        #expect(store.ignored.contains("9"))
        store.ignore("9", hidden: false)
        #expect(store.ignored.isEmpty)
        var plug = TerminalDevice(did: "42", outlet: .plug, model: "cuco.plug.cp1d", enabled: true)
        let original = plug
        plug.alias = "Desk"
        #expect(await store.commit(plug, original: original, destination: nil))
        await store.refresh()
        #expect(store.states["42/plug"] == false)
        #expect(store.items.first?.alias == "Lamp")
        #expect(!TerminalStore.valid([TerminalDevice(did: "42", outlet: .s1, model: "cuco.plug.cp1d")]))
        let payload = Data(#"{"model":"iot.plug.socn1","properties":{"plug":true}}"#.utf8)
        #expect(StripClient.decode(payload, expected: "iot.plug.socn1")?[.plug] == true)
        #expect(StripClient.decode(payload, expected: "cuco.plug.cp1d") == nil)
    }
}
