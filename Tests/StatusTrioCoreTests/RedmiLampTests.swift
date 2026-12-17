import Testing
@testable import StatusTrioCore

@MainActor
struct RedmiLampTests {
    @Test func boundsAndRestore() throws {
        #expect(LampState([0,15,0,0,1]) == nil)
        #expect(LampState([2,0,1,5,0]) == nil)
        #expect(LampState([4,1,2,3,4]) == nil)
        var state = try #require(LampState([2,14,1,3,0]))
        #expect(state.scalar == 1 && state.manual)
        state.select(4)
        #expect(!state.enabled && state.last == 2)
        state.select(state.last)
        #expect(state.values == [2,14,1,3,2])
    }

    @Test func coalescesAndRefreshes() async throws {
        let initial = try #require(LampState([0,5,1,0,1]))
        let model = RedmiLampModel { target in target ?? initial }
        model.openPanel()
        for _ in 0..<100 where model.state == nil { await Task.yield() }
        #expect(model.state == initial)
        model.scroll(1.0 / 14, at: 1)
        #expect(model.state?.level == 6)
        model.edit { $0.level = 8 }
        model.edit { $0.level = 13 }
        for _ in 0..<30 { await Task.yield() }
        #expect(model.state?.level == 13)
        model.closePanel()
        model.edit { $0.level = 1 }
        #expect(model.state?.level == 13)
        model.openPanel()
        for _ in 0..<100 where model.state != initial { await Task.yield() }
        #expect(model.state == initial)
    }
}

extension RedmiLampTests {
    @Test func snapshotValidatesBothChannelsIndependently() {
        let lamp = """
        atmosphere_light_switcher_pm2=3
        atmosphere_light_illumination=6
        atmosphere_light_color_temp=1
        atmosphere_light_color_value=2
        atmosphere_light_last_before_off=0
        """
        let both = RedmiPanelSnapshot(lamp + "\npicture_backlight=34\nxiaomi_picture_backlight=34")
        #expect(both.lamp?.values == [3,6,1,2,0])
        #expect(both.backlight == 0.34)
        #expect(RedmiPanelSnapshot(lamp + "\npicture_backlight=34\nxiaomi_picture_backlight=35").backlight == nil)
        #expect(RedmiPanelSnapshot("picture_backlight=35").lamp == nil)
        #expect(RedmiPanelSnapshot("picture_backlight=0\nxiaomi_picture_backlight=0").backlight == nil)
    }

    @Test func burstCommitsOnlyLastLevelOnRelease() async throws {
        let initial = try #require(LampState([0,5,1,0,1]))
        let log = LampWriteLog()
        let model = RedmiLampModel { target in
            if let target { await log.append(target.level) }
            return target ?? initial
        }
        model.openPanel()
        for _ in 0..<100 where model.state == nil { await Task.yield() }
        for value in 6...13 { model.edit(coalesce: true) { $0.level = value } }
        #expect(model.state?.level == 13)
        model.flush()
        // Wait for the asynchronous request to reach the log, then watch
        // beyond the debounce interval for an accidental second write.
        let deadline = ContinuousClock.now + .seconds(2)
        while await log.levels.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(150))
        let levels = await log.levels
        #expect(levels == [13])
    }
}

private actor LampWriteLog {
    var levels: [Int] = []
    func append(_ value: Int) { levels.append(value) }
}
