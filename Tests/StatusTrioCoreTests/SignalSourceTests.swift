import Foundation
import Testing
@testable import StatusTrioCore

@MainActor
struct SignalSourceTests {
    @Test func foregroundTakesPriorityOverLastInput() {
        let player = "topResumedActivity=ActivityRecord{a u0 com.xiaomi.mitv.tvplayer/.ExternalSourceActivity t3}"
        let home = "topResumedActivity=ActivityRecord{b u0 com.thunderstone.idun.dev/com.gathin.tvhome.MainActivity t2}"
        #expect(SignalSource.parse(home + "\n23") == .home)
        #expect(SignalSource.parse(player + "\n30") == .usb)
        #expect(SignalSource.parse(player + "\n23") == .hdmi1)
        #expect(SignalSource.parse(player + "\n24") == .hdmi2)
        #expect(SignalSource.parse(player + "\n34") == nil)
        #expect(SignalSource.parse(home + "\n" + player + "\n30") == nil)
        #expect(SignalSource.parse("topResumedActivity=unknown\n30") == nil)
    }

    @Test func aliasesDoNotChangeCommands() throws {
        var items = Array(SignalItem.defaults.reversed())
        items[0].alias = "USB-C"
        items[1].enabled = false
        let restored = SignalItem.decode(try JSONEncoder().encode(items))
        #expect(restored == items)
        #expect(restored[0].id.rawValue == "home")
        items[0] = items[1]
        let duplicate = try JSONEncoder().encode(items)
        #expect(SignalItem.decode(duplicate) == SignalItem.defaults)
    }

    @Test func legacyGridMigratesOnlyOnce() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(["quickActions", "mijia"], forKey: SettingsStore.popupSectionOrderDefaultsKey)
        defaults.set(["quickActions"], forKey: SettingsStore.enabledPopupSectionsDefaultsKey)
        let store = SettingsStore(defaults: defaults)
        #expect(Array(store.popupSectionOrder.prefix(3)) == [.quickActions, .signalSources, .mijia])
        #expect(store.enabledPopupSections.contains(.signalSources))
        store.setPopupSection(.signalSources, enabled: false)
        let reopened = SettingsStore(defaults: defaults)
        #expect(!reopened.enabledPopupSections.contains(.signalSources))
    }

    @Test func delayedHDMIReadbackDoesNotReplaySwitch() async {
        var reads = 0
        var writes = 0
        let monitor = SignalMonitor(read: {
            reads += 1
            return .connected(reads < 4 ? .usb : .hdmi1)
        }, write: { _ in writes += 1; return true })
        monitor.present(true)
        while monitor.readingNow { await Task.yield() }
        monitor.select(.hdmi1)
        while monitor.switching != nil { await Task.yield() }
        #expect(writes == 1)
        #expect(monitor.reading.current == .hdmi1)
        #expect(!monitor.failed)
    }

    @Test func cacheAndFailedSwitchNeverReplayWrites() async {
        var reads = 0
        var writes = 0
        let instant = ContinuousClock.now
        let monitor = SignalMonitor(now: { instant }, read: { reads += 1; return .connected(.usb) },
                                    write: { _ in writes += 1; return false })
        monitor.present(true)
        while monitor.readingNow { await Task.yield() }
        monitor.present(false)
        monitor.present(true)
        #expect(reads == 1)
        monitor.select(.home)
        monitor.select(.hdmi1)
        while monitor.switching != nil { await Task.yield() }
        #expect(writes == 1)
        #expect(reads == 2)
        #expect(monitor.failed)
        #expect(monitor.reading.current == .usb)
    }
}
