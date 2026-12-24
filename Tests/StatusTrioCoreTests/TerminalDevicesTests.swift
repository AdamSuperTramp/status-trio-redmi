import Foundation
import Testing
@testable import StatusTrioCore

private actor FakeStrip {
    var power: Bool? = true
    func changeStatus(_ value: Bool?) { power = value }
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
        case "checked-set":
            guard args[2] == "s1", let power, power == (args[3] == "on") else { return nil }
            return Data(#"{"channel":"s1","on":\#(power),"written":false,"model":"iot.plug.pw6u1","properties":{"main":true,"s1":\#(power),"s2":false,"s3":true,"s4":true,"s5":true,"s6":true,"usb":true}}"#.utf8)
        case "status":
            guard let power else { return nil }
            return Data(#"{"model":"iot.plug.pw6u1","properties":{"main":true,"s1":\#(power),"s2":false,"s3":true,"s4":true,"s5":true,"s6":true,"usb":true}}"#.utf8)
        default: return nil
        }
    }
}

private actor WriteGate {
    private var released = false
    private var waiter: CheckedContinuation<Void, Never>?
    func wait() async {
        guard !released else { return }
        await withCheckedContinuation { waiter = $0 }
    }
    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }
}

struct TerminalDevicesTests {
    @MainActor @Test func closingStopsQueuedReadsAndAllowsReopening() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeStrip()
        let store = TerminalStore(directory: dir, run: { await fake.run($0) })
        store.save((41...44).map { TerminalDevice(did: String($0), outlet: .s1, enabled: true) })
        var checks = 0
        await store.refresh(reuseRecent: true, whilePresented: {
            checks += 1
            return checks == 1
        })
        #expect(await fake.calls.count == 2)
        #expect(!store.busy)
        await store.refresh(reuseRecent: true)
        #expect(await fake.calls.count == 4)
        #expect(!store.busy)
    }

    @MainActor @Test func panelRequestsOnlySwitchesAndExpiresOnSleep() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeStrip()
        let store = TerminalStore(directory: dir, panelStatus: true, run: { args in
            #expect(args == ["panel-status", "42", "iot.plug.pw6u1"])
            return await fake.run(["status", "42"])
        })
        store.save([TerminalDevice(did: "42", outlet: .s1, enabled: true)])
        await store.refresh(reuseRecent: true)
        store.expirePanelReads()
        await store.refresh(reuseRecent: true)
        #expect(await fake.calls.count == 2)
    }

    @Test func brightnessPreviewDoesNotExtendItsOwnLifetime() {
        let window = RedmiBrightness.PreviewWindow()
        let start = ContinuousClock.now
        #expect(!window.isFresh(at: start))
        window.expiry = start.advanced(by: .seconds(5))
        #expect(window.isFresh(at: start.advanced(by: .seconds(4))))
        #expect(!window.isFresh(at: start.advanced(by: .seconds(5))))
    }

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
        let store = TerminalStore(directory: dir, defaults: defaults, run: { await fake.run($0) })
        #expect(store.items.count == 7)
        #expect(store.visible.map(\.outlet) == [.s2])
        #expect(store.items.dropFirst(2).allSatisfy { !$0.enabled })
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
        #expect(store.uncertain.contains(pump.id))
        let calls = await fake.calls
        #expect(calls == [["list"], ["status", "42"], ["checked-set", "42", "s5", "off"]])
        let saved = await store.commit(pump, original: pump, destination: .s2)
        #expect(saved)
        #expect(store.items.first?.outlet == .s5)
        #expect(store.items[4].alias == "Filter")
        #expect(store.items[4].outlet == .s2)
        #expect(store.states.isEmpty)
        store.save(Array(store.items.dropFirst()))
        let restored = TerminalStore(directory: dir, defaults: defaults, run: { _ in nil })
        #expect(restored.items == store.items && restored.items.count == 6)
        await restored.discover()
        #expect(restored.failed && restored.items == store.items)
    }
}

extension TerminalDevicesTests {
    @MainActor @Test func independentDevicesCanWriteWhileSiblingPortsAreLocked() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = FakeStrip()
        let gate = WriteGate()
        let store = TerminalStore(directory: dir, run: { args in
            if args.first == "checked-set" {
                if args[1] == "42" && args[2] == "s1" { await gate.wait() }
                return Data(#"{"channel":"s1","on":false,"written":true,"model":"iot.plug.pw6u1","properties":{"main":true,"s1":false,"s2":false,"s3":true,"s4":true,"s5":true,"s6":true,"usb":true}}"#.utf8)
            }
            return await fake.run(args)
        })
        let first = TerminalDevice(did: "42", outlet: .s1, enabled: true)
        let sibling = TerminalDevice(did: "42", outlet: .s2, enabled: true)
        let other = TerminalDevice(did: "43", outlet: .s1, enabled: true)
        store.save([first, sibling, other])
        await store.refresh()
        let task = Task { await store.switchPower(first, to: false) }
        for _ in 0..<100 where !store.busy(first.did) { await Task.yield() }
        #expect(store.busy(sibling.did))
        #expect(!store.busy(other.did))
        await store.switchPower(sibling, to: true)
        await store.switchPower(other, to: false)
        #expect(store.states[other.id] == false)
        #expect(store.states[sibling.id] == false)
        #expect(store.busy(first.did))
        await gate.release()
        await task.value
        #expect(store.states[first.id] == false)
        #expect(!store.busy)
    }

    @MainActor @Test func checkedWriteSupersedesAnOlderPanelRead() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var instant = ContinuousClock.now
        let fake = FakeStrip()
        let gate = WriteGate()
        let store = TerminalStore(directory: dir, now: { instant }) { args in
            let reply = await fake.run(args)
            if args.first == "status", await fake.calls.count == 2 { await gate.wait() }
            return reply
        }
        let item = TerminalDevice(did: "42", outlet: .s1, enabled: true)
        store.save([item])
        await store.refresh()
        instant = instant.advanced(by: .seconds(6))
        let read = Task { await store.refresh(reuseRecent: true) }
        while await fake.calls.count < 2 { await Task.yield() }
        #expect(store.canActivate(item))
        await fake.changeStatus(false)
        await store.switchPower(item, to: false)
        #expect(!store.canActivate(item))
        await gate.release()
        await read.value
        #expect(store.states[item.id] == false)
        #expect(!store.busy)
    }

    @MainActor @Test func recentReadsAreForDisplayOnly() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var instant = ContinuousClock.now
        let fake = FakeStrip()
        let store = TerminalStore(directory: dir, now: { instant }) { await fake.run($0) }
        let item = TerminalDevice(did: "42", outlet: .s1, enabled: true)
        store.save([item])
        await store.refresh(reuseRecent: true)
        instant = instant.advanced(by: .seconds(4))
        await store.refresh(reuseRecent: true)
        #expect(await fake.calls.count == 1)
        instant = instant.advanced(by: .seconds(1))
        await store.refresh(reuseRecent: true)
        #expect(await fake.calls.count == 2)
        await fake.changeStatus(false)
        await store.switchPower(item, to: false)
        #expect(store.states[item.id] == false)
        await fake.changeStatus(nil)
        await store.switchPower(item, to: true)
        #expect(store.states[item.id] == nil)
        await store.refresh(reuseRecent: true)
        #expect(await fake.calls == [
            ["status", "42"], ["status", "42"], ["checked-set", "42", "s1", "off"],
            ["checked-set", "42", "s1", "on"], ["status", "42"]
        ])
    }

    @MainActor @Test func plugsAndSharedNames() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = UserDefaults(suiteName: dir.lastPathComponent)!
        defer { defaults.removePersistentDomain(forName: dir.lastPathComponent) }
        let store = TerminalStore(directory: dir, defaults: defaults, run: { args in
            switch args.first {
            case "rename":
                return Data(#"{"aliases":{"42/plug":"Desk"}}"#.utf8)
            case "status":
                return Data(#"{"model":"cuco.plug.cp1d","properties":{"plug":false},"aliases":{"42/plug":"Lamp"}}"#.utf8)
            default: return nil
            }
        })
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
