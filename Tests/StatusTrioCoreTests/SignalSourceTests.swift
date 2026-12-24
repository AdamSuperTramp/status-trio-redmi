import Foundation
import Testing
@testable import StatusTrioCore

@MainActor
struct SignalSourceTests {
    @Test func sleepRejectsLateSnapshotAndWakeReadsOnce() async {
        var pending: CheckedContinuation<SignalReading, Never>?
        var reads = 0
        let monitor = SignalMonitor(read: {
            reads += 1
            if reads == 1 { return await withCheckedContinuation { pending = $0 } }
            return .connected(.hdmi1)
        })
        monitor.present(true)
        monitor.present(false)
        monitor.present(true)
        while pending == nil { await Task.yield() }
        monitor.invalidateConnection(sleeping: true)
        #expect(!monitor.canSwitch)
        monitor.resumeIfNeeded()
        monitor.resumeIfNeeded()
        while monitor.readingNow { await Task.yield() }
        pending?.resume(returning: .connected(.usb))
        await Task.yield()
        #expect(reads == 2)
        #expect(monitor.reading.current == .hdmi1)
    }

    @Test func detachedBeforeDispatchDropsWrite() async {
        var writes = 0
        let monitor = SignalMonitor(read: { .connected(.usb) }, write: { _ in writes += 1; return true })
        monitor.present(true)
        while monitor.readingNow { await Task.yield() }
        monitor.select(.hdmi1)
        monitor.invalidateConnection(sleeping: true)
        while monitor.switching != nil { await Task.yield() }
        #expect(writes == 0)
        #expect(monitor.reading == .offline)
    }

    @Test func foregroundTakesPriorityOverLastInput() {
        let player = "topResumedActivity=ActivityRecord{a u0 com.xiaomi.mitv.tvplayer/.ExternalSourceActivity t3}"
        let home = "topResumedActivity=ActivityRecord{b u0 com.thunderstone.idun.dev/com.gathin.tvhome.MainActivity t2}"
        let stockHome = "topResumedActivity=ActivityRecord{c u0 com.mitv.tvhome/.MainActivityUserMode t4}"
        #expect(SignalSource.parse(home + "\n23") == .home)
        #expect(SignalSource.parse(stockHome + "\n23") == .home)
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

    @Test func onlyRecentLANSelectionCanSupersedeAnOpeningRead() async {
        for (lan, age, ready) in [(true, 6, true), (true, 60, false), (false, 6, false)] {
            var instant = ContinuousClock.now
            var reads = 0
            var writes = 0
            var pending: CheckedContinuation<SignalReading, Never>?
            let monitor = SignalMonitor(allowsLANSelection: lan, now: { instant }, read: {
                reads += 1
                if reads == 2 { return await withCheckedContinuation { pending = $0 } }
                return .connected(reads == 1 ? .usb : .hdmi1)
            }, write: { _ in writes += 1; return true })
            monitor.present(true)
            while monitor.readingNow { await Task.yield() }
            monitor.present(false)
            instant = instant.advanced(by: .seconds(age))
            monitor.present(true)
            while pending == nil { await Task.yield() }
            #expect(monitor.canSwitch == ready)
            monitor.select(.hdmi1)
            monitor.select(.hdmi2)
            while monitor.switching != nil { await Task.yield() }
            pending?.resume(returning: .connected(.usb))
            await Task.yield()
            #expect(writes == (ready ? 1 : 0))
            #expect(monitor.reading.current == (ready ? .hdmi1 : .usb))
        }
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

    @Test func screenSnapshotRequiresConfirmedPowerAndSpeakerInput() {
        let player = "topResumedActivity=a com.xiaomi.mitv.tvplayer/.ExternalSourceActivity t3"
        #expect(SignalReading.screenSnapshot("  mWakefulness=Awake\n" + player + "\n30") == .connected(.usb, screenOn: true))
        #expect(SignalReading.screenSnapshot("mWakefulness=Asleep\n34") == .connected(nil, screenOn: false))
        #expect(SignalReading.screenSnapshot("mWakefulness=Asleep\n30") == .unavailable)
        #expect(SignalReading.screenSnapshot("mWakefulness=Dozing\n34") == .unavailable)
    }

    @Test func settingsAndPanelShareConfirmedScreenState() async {
        var on = true
        var writes: [Bool] = []
        let monitor = SignalMonitor(read: { .connected(on ? .usb : nil, screenOn: on) },
            setScreen: { writes.append($0); on = $0; return true },
            write: { _ in Issue.record("Unexpected source change"); return false })
        monitor.presentSettings(true)
        while monitor.busy { await Task.yield() }
        monitor.toggleScreen()
        monitor.toggleScreen()
        monitor.select(.home)
        while monitor.busy { await Task.yield() }
        #expect(!monitor.canSwitch)
        #expect(monitor.reading.screenOn == false)
        monitor.present(true)
        monitor.presentSettings(false)
        while monitor.busy { await Task.yield() }
        monitor.toggleScreen()
        while monitor.busy { await Task.yield() }
        #expect(writes == [false, true])
        #expect(monitor.canSwitch && !monitor.failed)
    }

    @Test func unpluggedScreenNeverReplays() async {
        var state = SignalReading.offline
        var writes = 0
        let monitor = SignalMonitor(read: { state }, setScreen: { _ in
            writes += 1
            state = .offline
            return false
        })
        monitor.present(true)
        for next in [SignalReading.offline, .unavailable, .connected(.usb), .connected(.usb, screenOn: true)] {
            state = next
            monitor.refresh()
            while monitor.busy { await Task.yield() }
            monitor.toggleScreen()
            while monitor.busy { await Task.yield() }
        }
        #expect(monitor.failed && monitor.reading == .offline)
        state = .connected(.usb, screenOn: true)
        monitor.refresh()
        while monitor.busy { await Task.yield() }
        #expect(writes == 1)
    }

    @Test func tvLauncherParseAndToggle() async {
        #expect(TVLauncherMode.parse("launcher=clean\n") == .clean)
        #expect(TVLauncherMode.parse("launcher=stock") == .stock)
        #expect(TVLauncherMode.parse("launcher=unknown") == .unknown)
        #expect(TVLauncherMode.parse("error") == .offline)

        var calls: [String] = []
        let monitor = TVLauncherMonitor { cmd in
            calls.append(cmd)
            if cmd == "launcher-get" { return "launcher=clean" }
            if cmd == "launcher-stock" { return "launcher=stock" }
            return "launcher=clean"
        }
        monitor.refresh()
        while monitor.busy { await Task.yield() }
        #expect(monitor.mode == .clean)
        monitor.toggle()
        while monitor.busy { await Task.yield() }
        #expect(monitor.mode == .stock && !monitor.failed)
        monitor.toggle()
        while monitor.busy { await Task.yield() }
        #expect(monitor.mode == .clean && !monitor.failed)
        #expect(calls == ["launcher-get", "launcher-stock", "launcher-clean"])
    }
}
